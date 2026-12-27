"""Cache public No Meat Reviews pages, one at a time, for offline analysis."""

import argparse
import json
import re
import sys
import time
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import Request, build_opener
from urllib.robotparser import RobotFileParser

from nomeatreviews import rows, sitemap_entries
from nutrition_lookup import NoRedirect

ROOT = "https://nomeatreviews.it/"
AGENT = "DispensaCatalog/1.0"
LIMIT = 4 * 1024 * 1024


PHOTO = re.compile(re.escape(ROOT) + r"wp-content/uploads/(?:[0-9]{4}/[0-9]{2}/)?[a-zA-Z0-9_-]+\.(?:webp|avif|png|jpe?g)", re.I)


def label_paths(folder):
    """Only product-specific back photos, never a gallery or a linked domain."""
    for row in rows(folder / "post.xml", folder / "pages"):
        url = row.get("label_photo")
        if row["status"] == "review" and url and PHOTO.fullmatch(url):
            yield url, folder / "photos" / (row["slug"] + Path(url).suffix), row["lastmod"]


def fetch(folder, limit=None, *, refresh=False, photos=False):
    pages = folder / "pages"
    pages.mkdir(parents=True, exist_ok=True)
    client = build_opener(NoRedirect())
    rules = RobotFileParser()
    last_request = 0
    pause = 1.5

    def read(url):
        nonlocal last_request
        if not url.startswith(ROOT) or (url != ROOT + "robots.txt" and
                                        not rules.can_fetch(AGENT, url)):
            raise ValueError(f"Percorso non consentito: {url}")
        time.sleep(max(0, last_request + pause - time.monotonic()))
        last_request = time.monotonic()
        with client.open(Request(url, headers={"User-Agent": AGENT}), timeout=25) as resp:
            data = resp.read(LIMIT + 1)
            if not 0 < len(data) <= LIMIT:
                raise ValueError("Risposta vuota o troppo grande")
            return data

    def save(path, data):
        tmp = path.with_suffix(path.suffix + ".part")
        tmp.write_bytes(data)
        tmp.replace(path)

    rules.parse(read(ROOT + "robots.txt").decode("utf-8").splitlines())
    pause = max(pause, rules.crawl_delay(AGENT) or 0)
    index = folder / "post.xml"
    if refresh or not index.exists():
        candidate = folder / "post.xml.part"
        candidate.write_bytes(read(ROOT + "post-sitemap.xml"))
        entries = list(sitemap_entries(candidate))
        if not entries:
            raise ValueError("Sitemap priva di articoli")
        candidate.replace(index)
    entries = list(sitemap_entries(index))
    if photos:
        (folder / "photos").mkdir(exist_ok=True)
        work = list(label_paths(folder))
    else:
        work = [(item["url"], pages / (item["slug"] + ".html"), item["lastmod"])
                for item in entries]
    meta = folder / "revisioni.json"
    seen = json.loads(meta.read_text()) if meta.exists() else {}
    downloaded = failures = 0
    for url, path, revision in work:
        if path.exists() and url in seen and seen[url] == revision:
            continue
        if limit is not None and downloaded >= limit:
            break
        try:
            content = read(url)
            if photos:
                if not (content.startswith((b"\xff\xd8\xff", b"\x89PNG")) or
                        content[8:12] == b"WEBP" or content[4:12] == b"ftypavif"):
                    raise ValueError("Formato foto inatteso")
            elif b"<html" not in content.lower() or b"</html>" not in content.lower():
                raise ValueError("Documento HTML incompleto")
            save(path, content)
            seen[url] = revision
            save(meta, json.dumps(seen, sort_keys=True, indent=2).encode())
            downloaded += 1
        except (URLError, TimeoutError, ValueError) as error:
            if isinstance(error, HTTPError) and error.code in (401, 403, 429, 503):
                raise
            failures += 1
            print(url, error, file=sys.stderr)
            if failures >= 3:
                break
    print(f"{len(work)} URL, {downloaded} file scaricati, {failures} errori")
    return failures


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("directory", type=Path)
    cli.add_argument("--refresh", action="store_true", help="Aggiorna l’indice prima delle pagine")
    cli.add_argument("--limit", type=int)
    cli.add_argument("--photos", action="store_true", help="Solo i retro segnalati nelle schede locali")
    opts = cli.parse_args()
    sys.exit(bool(fetch(opts.directory, opts.limit, refresh=opts.refresh, photos=opts.photos)))
