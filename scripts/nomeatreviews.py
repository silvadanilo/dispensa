"""Offline review queue for cached No Meat Reviews product cards.

Usage: python3 -B scripts/nomeatreviews.py post.xml --html-dir pages > review.jsonl
No network access, inferred EANs, vegan decisions or catalogue updates.
"""
import argparse
from collections import defaultdict
from html.parser import HTMLParser
import json
import math
from pathlib import Path
import re
import subprocess
from urllib.parse import urljoin, urlsplit
import xml.etree.ElementTree as ET

from nutrition_lookup import barcode
from nutrition_photos import recognize
from retail_sources import storage

SITE = "https://nomeatreviews.it"
POST = re.compile(re.escape(SITE) + r"/([a-zA-Z0-9_-]+)/?")
BACK = re.compile(r"(?<![a-z])retro(?![a-z])", re.I)
VOID = frozenset("area base br col embed hr img input link meta param source track wbr".split())
EXCLUDED = re.compile(r"(?:^|[-_ ])(?:comments?|related|wpr-grid|post-navigation)(?:$|[-_ ])")
FIELDS = {
    "store": r"(?:acquistat|avvistat)[oaie] (?:da|presso|su|in)|dove acquistarlo",
    "pack_text": r"unit[àa]|peso(?: netto)?|confezione|formato",
    "energy_text": r"(?:valore (?:energetico|calorico)|energia|calorie)\b[^:]{0,70}",
}


def sitemap_entries(path):
    """Yield only post locs, never nested image locs or arbitrary filenames."""
    root = ET.parse(path).getroot()
    if root.tag.split("}")[-1] != "urlset":
        raise ValueError("Expected a post sitemap (urlset)")
    seen = set()
    for node in root.findall("{*}url"):
        url = node.findtext("{*}loc", "").strip()
        match = POST.fullmatch(url)
        if not match or match[1] in seen:
            continue
        seen.add(match[1])
        yield {"url": url, "slug": match[1], "lastmod": node.findtext("{*}lastmod", "").strip() or None}


def empty(entry, status):
    return dict(entry, status=status, published_at=None, modified_at=None, title=None,
                store=None, pack_text=None, pack_g=None, piece_count=None, energy_text=None,
                kcal100=None, ingredients=None, storage_text=None, storage="unknown", label_photo=None,
                ingredient_panels=[])


def quantity(value, title=""):
    """Read a total and/or multiplier. Confirm both when both are printed."""
    text = (value or "").lower().strip(" .")
    pieces = r"(\d{1,4})\s*(?:pz|pezz[oi]|fette)\.?"
    weight = r"(\d{1,6}(?:[.,]\d+)?)\s*(kg|g|gr|grammi)\.?"
    mult = r"(?:(\d{1,4})\s*(?:[x×]|(?:pz\.?|pezz[oi]|cotolette|burger|fette)\s*(?:da|[x×]))\s*)?"
    text = text.replace("(a confezione)", "").replace(" a confezione)", ")").strip()
    if "(" in text:
        text = re.sub(r"(?<=\d)x x ", "x ", text)
    text = re.sub(r"\s*\((?:\d+\s+porzion[ei]|circa \d+\s*(?:pezzi|pz|polpette|fette))\)$", "", text)
    # A counted product name ("8 mini-burger") must be present in the title.
    named = re.search(r"\((\d{1,4}) ([a-z]+(?:-[a-z]+)*)\)$", text)
    if named and named[2] in (title or "").lower().split():
        text = text[:named.start()] + "(" + named[1] + " pz)"
    grams, counts = [], []
    for part in re.split(r"\s*[(–-]\s*", text.rstrip(")")):
        match = re.fullmatch(mult + weight, part)
        if match:
            n, amount, unit = match.groups()
            if n:
                counts.append(int(n))
            grams.append(float(amount.replace(",", ".")) * (1000 if unit == "kg" else 1) *
                         int(n or 1))
        elif count := re.fullmatch(pieces, part):
            counts.append(int(count[1]))
        else:
            return None, None
    if (len(set(counts)) > 1 or 0 in counts or 0 in grams
            or any(not math.isclose(g, grams[0]) for g in grams)):
        return None, None
    return grams[0] if grams else None, counts[0] if counts else None


def storage_kind(text):
    text = re.sub(r"\bfreezer\b", "congelatore", text or "", flags=re.I)
    text = re.sub(r"acquistat[oaie] come congelat[oaie]\b", "surgelato", text, flags=re.I)
    text = re.sub(r"^conservare\s+(?:a\s+)?\+?[0-6]\s*°\s*c\b",
                  "conservare in frigorifero", text, flags=re.I)
    text = re.sub(r"^conservare in (?:un )?luogo asciutto(?: e lontano da fonti di calore)?\.", "conservare in luogo fresco e asciutto.",
                  text, flags=re.I)
    text = re.sub(r"^in (frigorifero|frigo|congelatore)\b", r"conservare in \1",
                  text, flags=re.I)
    return storage(text)


def calories(text):
    match = re.fullmatch(
        r"(?:valore (?:energetico|calorico)|energia|calorie)\s*(?:per|su|/)?\s*100\s*(?:g|gr|grammi)\.?"
        r"\s*:\s*(?:\d+(?:[.,]\d+)?\s*kj\s*[/–-]?\s*)?(\d+(?:[.,]\d+)?)\s*kcal\.?",
        text or "", re.I)
    if match:
        value = float(match[1].replace(",", "."))
        if 0 <= value <= 950:
            return value


def label_image(href, title):
    """Use the unscaled photo linked from this post's gallery, not its thumbnail."""
    if not href:
        return None
    url = urlsplit(urljoin(SITE, href))
    if (url.scheme == "https" and url.netloc == "nomeatreviews.it"
            and re.fullmatch(r"/wp-content/uploads/[-a-zA-Z0-9_./]+\.(?:webp|jpe?g|png|avif)", url.path, re.I)
            and ".." not in url.path and BACK.search(url.path + " " + title)):
        return SITE + url.path


def ingredient_panels(label, text):
    """A comparison can use an emphasized paragraph heading for each flavour."""
    # Preserve paragraph and emphasis boundaries until the variants are split.
    chunks = re.split(r"\x00\s*\x01([^:\x00\x01]{1,70}):\s*", text)
    if len(chunks) >= 5 and not chunks[0].strip(" \x00"):
        return [{"label": heading.strip(), "ingredients": plain(panel)}
                for heading, panel in zip(chunks[1::2], chunks[2::2])]
    return [{"label": label, "ingredients": plain(text)}]


def plain(text):
    return " ".join(text.replace("\x00", " ").replace("\x01", "").split()).lstrip(": ")


class Card(HTMLParser):
    """Read Elementor's product fields only; never index free text or post links."""
    def __init__(self):
        super().__init__()
        self.meta = {}
        self.stack = []
        self.post = False
        self.finished = False
        self.skip = None
        self.capture = None
        self.parts = []
        self.values = defaultdict(set)
        self.photos = set()
        self.gallery = None
        self.panels = []
        self.in_details = False

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if self.finished:
            return
        if not self.post:
            if tag == "meta":
                self.meta[attrs.get("property")] = attrs.get("content")
            if tag == "link" and attrs.get("rel") == "canonical":
                self.meta["canonical"] = attrs.get("href")
            if attrs.get("data-elementor-type") != "wp-post":
                return
            self.post = True
        if tag not in VOID:
            self.stack.append(tag)
        depth = len(self.stack)
        if self.skip:
            return
        cls = attrs.get("class") or ""
        if tag not in VOID and (tag in {"script", "style", "aside", "footer", "nav", "form"}
                                or EXCLUDED.search(cls + " " + (attrs.get("id") or ""))):
            self.skip = depth
            return
        if self.capture:
            if self.capture[1] == "details" and tag in ("br", "p"):
                self.parts.append("\x00")
            elif self.capture[1] == "details" and (
                    tag in ("b", "strong", "u")
                    or (tag == "span" and "underline" in (attrs.get("style") or ""))):
                self.parts.append("\x01")
            elif tag in ("br", "p", "li", "summary"):
                self.parts.append(" ")
            return
        if tag in ("h2", "h3") and ("title" in self.values or self.in_details):
            self.finished = True
            return
        if tag == "details":
            self.in_details = True
        if tag == "div" and self.in_details and "elementor-widget-image-gallery" in cls.split():
            self.gallery = depth
        if self.gallery and tag == "a":
            image = label_image(attrs.get("href"), attrs.get("data-elementor-lightbox-title") or "")
            if image:
                self.photos.add(image)
        if tag in ("h1", "details") or (tag == "div" and not self.in_details
                                        and "elementor-widget-text-editor" in cls.split()):
            self.capture = (depth, tag)
            self.parts = []

    def handle_data(self, data):
        if self.capture and not self.skip:
            self.parts.append(data)

    def handle_endtag(self, tag):
        if self.finished or not self.post or tag not in self.stack:
            return
        depth = len(self.stack) - self.stack[::-1].index(tag)
        del self.stack[depth - 1:]
        if self.skip:
            if depth <= self.skip:
                self.skip = None
            return
        if self.capture and tag == "summary":
            self.parts.append(": ")
        if self.capture and depth == self.capture[0]:
            self.record(self.capture[1], " ".join("".join(self.parts).split()))
            self.capture = None
            self.parts = []
        if depth == self.gallery:
            self.gallery = None
        self.finished = depth == 1

    def record(self, tag, text):
        if not text:
            return
        if tag == "h1":
            self.values["title"].add(text)
            return
        label, _, value = text.partition(":")
        label, value = plain(label), value.strip(" :")
        if not plain(value):
            return
        if tag == "details":
            if re.fullmatch(r"ingredie?nti(?: .{1,60})?", label, re.I):
                self.panels.extend(ingredient_panels(label, value))
            elif label.lower() == "conservazione":
                self.values["storage_text"].add(plain(value))
        else:
            for key, pattern in FIELDS.items():
                if re.fullmatch(pattern, label, re.I):
                    self.values[key].add(text if key == "energy_text" else value)


def parse_page(html, entry):
    """Keep product facts separate from editorial commentary and adjacent products."""
    card = Card()
    card.feed(html)
    card.close()
    for key in ("canonical", "og:url"):
        actual = card.meta.get(key)
        if actual and actual.rstrip("/") != entry["url"].rstrip("/"):
            return empty(entry, "identity_conflict")
    result = empty(entry, "missing_card")
    result.update(published_at=card.meta.get("article:published_time"),
                  modified_at=card.meta.get("article:modified_time"),
                  title=card.meta.get("og:title"))
    if len(card.values.get("title", ())) == 1:
        result["title"] = next(iter(card.values["title"]))
    if not any(key in card.values for key in FIELDS):
        return result
    # Comparisons can contain several distinct panels. Never join them together.
    result["ingredient_panels"] = card.panels
    if any(len(values) > 1 for values in card.values.values()):
        result["status"] = "ambiguous_card"
        return result
    result.update({key: next(iter(values)) for key, values in card.values.items()})
    result["status"] = "review"
    if len(card.panels) > 1 or len(re.findall(r"(?<![a-z])kcal\b", result["energy_text"] or "", re.I)) > 1:
        result["status"] = "ambiguous_card"
    elif card.panels:
        result["ingredients"] = card.panels[0]["ingredients"]
        result["ingredient_panels"] = []
    result["pack_g"], result["piece_count"] = quantity(result["pack_text"], result["title"])
    if result["status"] == "review":
        result["kcal100"] = calories(result["energy_text"])
    result["storage"] = storage_kind(result["storage_text"])
    if len(card.photos) == 1 and result["status"] == "review":
        result["label_photo"] = next(iter(card.photos))
    return result


def rows(path, html_dir=None):
    for entry in sitemap_entries(path):
        cached = Path(html_dir) / (entry["slug"] + ".html") if html_dir else None
        if not cached or not cached.is_file() or cached.is_symlink():
            yield empty(entry, "missing_html")
        else:
            try:
                html = cached.read_text(encoding="utf-8-sig")
            except UnicodeDecodeError:
                yield empty(entry, "invalid_html")
            else:
                yield parse_page(html, entry)


def with_scans(records, path):
    """Link Vision output only to the corresponding back image for human review."""
    scans = {}
    with path.open(encoding="utf-8") as stream:
        for line in stream:
            scan = json.loads(line)
            if scan["file"] in scans:
                raise ValueError("Duplicate barcode scan")
            scans[scan["file"]] = scan

    for row in records:
        photo = row["label_photo"]
        if photo and row["status"] == "review":
            suffix = Path(urlsplit(photo).path).suffix
            scan = scans.get(row["slug"] + suffix)
            if scan:
                valid = set()
                for code in scan["candidates"]:
                    try:
                        valid.add(barcode(code))
                    except argparse.ArgumentTypeError:
                        pass
                yield dict(row, barcode_candidates=sorted(valid), scan_error=scan.get("error"))
                continue
        yield row


def with_nutrition(records, folder):
    """Attach local OCR proposals without changing any transcribed HTML fields."""
    for row in records:
        photo = row["label_photo"]
        if row["status"] != "review" or not photo:
            yield row
            continue
        image = folder / "photos" / (row["slug"] + Path(urlsplit(photo).path).suffix)
        if not image.is_file() or image.is_symlink():
            yield dict(row, nutrition_error="missing_photo")
            continue
        try:
            _, parsed, _ = recognize(image, folder)
        except (OSError, subprocess.SubprocessError) as error:
            yield dict(row, nutrition_error=type(error).__name__)
            continue
        # The full OCR, including the rest of the photo, stays in the cache.
        candidate = {k: v for k, v in parsed.items() if k not in ("testo", "righe")}
        energy = candidate["dati"]["kcal"]
        if candidate["base"] != "100 g" or candidate.get("base_peso"):
            candidate["avvisi"].append("Verificare la base della tabella fotografata")
        elif energy is not None and row["kcal100"] is not None and energy != row["kcal100"]:
            candidate["avvisi"].append("Le calorie della scheda e della foto non coincidono")
        if candidate["avvisi"]:
            candidate["stato"] = "da_rivedere"
        yield dict(row, nutrition_candidate=candidate)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sitemap", type=Path)
    parser.add_argument("--html-dir", type=Path, help="Read cached <slug>.html files here")
    parser.add_argument("--barcodes", type=Path, help="Candidate EANs scanned on the same snapshot")
    parser.add_argument("--ocr-dir", type=Path, help="Snapshot directory containing photos/ (macOS)")
    args = parser.parse_args()
    records = rows(args.sitemap, args.html_dir)
    if args.barcodes:
        records = with_scans(records, args.barcodes)
    if args.ocr_dir:
        records = with_nutrition(records, args.ocr_dir)
    for row in records:
        print(json.dumps(row, ensure_ascii=False, allow_nan=False))


if __name__ == "__main__":
    main()
