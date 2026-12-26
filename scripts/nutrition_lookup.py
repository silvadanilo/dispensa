"""Confronta per EAN tabelle pubbliche senza scrivere nel catalogo."""
import argparse
import csv
import json
import math
import re
from html.parser import HTMLParser
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import quote
from urllib.request import HTTPRedirectHandler, Request, build_opener

FIELDS = ("kcal", "proteine", "carboidrati", "grassi")
OFF = "https://world.openfoodfacts.org/api/v2/product/{}.json?fields=code,product_name,brands,quantity,nutriments,data_quality_errors_tags,selected_images"
FACTOR = "https://www.foodfactor.net/produits/{}/{}.php"


def barcode(code):
    if re.fullmatch(r"[0-9]{8}|[0-9]{12,14}", code):
        total = sum(int(d) * (1 if i % 2 == 0 else 3) for i, d in enumerate(reversed(code)))
        if total and total % 10 == 0:
            return code
    raise argparse.ArgumentTypeError("Verifica il codice, compresi gli zeri iniziali")


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def download(url):
    request = Request(url, headers={"User-Agent": "Dispensa/1.0 (catalogue nutrition lookup)"})
    with build_opener(NoRedirect).open(request, timeout=15) as response:
        raw = response.read(2_000_001)
        if len(raw) > 2_000_000:
            raise ValueError("Risposta troppo grande")
        return raw.decode("utf-8")


def number(value):
    if isinstance(value, bool):
        return None
    try:
        n = float(str(value).replace(",", "."))
        return n if math.isfinite(n) and n >= 0 else None
    except ValueError:
        return None


def check(values):
    kcal, protein, carbs, fat = (values[k] for k in FIELDS)
    if None in (kcal, protein, carbs, fat):
        return ["Tabella incompleta"]
    if (kcal > 950 or max(protein, carbs, fat) > 100 or protein + carbs + fat > 102
            or abs(kcal - 4 * (protein + carbs) - 9 * fat) > max(40, kcal * .25)):
        return ["Energia o macro incoerenti"]
    return []


def catalog(code, path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        for r in csv.DictReader(stream):
            if r["ean"] == code:
                limits = json.loads(r.get("limiti") or "{}")
                values = {k: number(r.get(k)) if k not in limits else None for k in FIELDS}
                notes = check(values)
                if r.get("qualita") != "ok" or not re.search(r"\b100\s*(g|ml)\b", r["base"], re.I):
                    notes.append("Verificare base e qualità")
                yield dict(fonte=r["url"], nome=r["nome"], base=r["base"], dati=values,
                           letto=r.get("letto"), limiti=limits, avvisi=notes)


def verified(code):
    """Report the dated local transcription separately from current OFF data."""
    folder = Path(__file__).resolve().parents[1] / "priv" / "discovery"
    photos = json.loads((folder / "spesaveg_photos.json").read_text(encoding="utf-8"))
    if code in photos:
        record = photos[code]
        digits = code.zfill(13)
        key = "/".join([digits[:3], digits[3:6], digits[6:9], digits[9:], record["image"]])
        source = "https://images.openfoodfacts.org/images/products/" + key
        table = record["values"]
        note = record.get("note")
    else:
        tables = json.loads((folder / "spesaveg_tables.json").read_text(encoding="utf-8"))
        record = next((r for r in tables if r["barcode"] == code), None)
        if not record:
            return None
        table, source, note = record, record["source"], record["nutrition_note"]
    values = {k: table[field] for k, field in zip(FIELDS, ("kcal", "protein", "carbs", "fat"))}
    return dict(fonte=source, base="100 " + record["unit"], dati=values,
                revisione_archivio=record.get("revision"), nota=note,
                avvisi=["Trascrizione locale del 25/12/2026. Controllare eventuali cambi di prodotto"])


def off(code, page):
    data = json.loads(page)
    if not isinstance(data, dict) or not isinstance(data.get("product"), dict):
        raise ValueError("Scheda OFF assente")
    product = data["product"]
    if data.get("status") != 1 or product.get("code") != code:
        raise ValueError("Scheda OFF assente o EAN discordante")
    nutrients = product.get("nutriments") or {}
    if not isinstance(nutrients, dict):
        raise ValueError("Tabella OFF non leggibile")
    keys = ("energy-kcal", "proteins", "carbohydrates", "fat")
    values = {k: number(nutrients.get(n + "_100g")) for k, n in zip(FIELDS, keys)}
    notes = check(values) + (product.get("data_quality_errors_tags") or [])
    if any(n + "_prepared_100g" in nutrients for n in keys):
        notes.append("Valori del preparato separati ed esclusi dal calcolo")
    images = (product.get("selected_images") or {}).get("nutrition") or {}
    return dict(fonte=OFF.format(code), nome=product.get("product_name"), marca=product.get("brands"),
                formato=product.get("quantity"), base="100 g o ml da confermare", dati=values,
                foto=images.get("display"), avvisi=notes)


class Text(HTMLParser):
    def __init__(self):
        super().__init__()
        self.parts = []
        self.skip = False

    def handle_starttag(self, tag, attrs):
        if tag in ("script", "style"):
            self.skip = True

    def handle_endtag(self, tag):
        if tag in ("script", "style"):
            self.skip = False

    def handle_data(self, data):
        if not self.skip:
            self.parts.append(data)


def factor_url(code, name):
    return FACTOR.format(code, quote("+".join(name.lower().split()), safe=""))


def foodfactor(code, html):
    parser = Text()
    parser.feed(html)
    text = " ".join(" ".join(parser.parts).split())
    header, _, panel = text.partition("Taille d'une portion")
    identity = re.search(r"Code EAN\s*:\s*([0-9]+)\b", header)
    if not identity or identity[1] != code:
        raise ValueError("EAN FoodFactor assente o discordante")
    panel, _, rest = panel.partition("Protéines")
    size = re.match(r"\s*([\d.,]+)\s*(g|ml)\b", panel)
    if not size or not number(size[1]) or number(size[1]) > 2000:
        raise ValueError("Porzione non leggibile")
    amount = number(size[1])
    panel += "Protéines" + rest[:20]

    def read(label, unit="g"):
        m = re.search(r"\b" + label + r"\s+([0-9]+(?:[.,][0-9]+)?)\s*" + unit + r"\b", panel)
        return number(m[1]) if m else None

    values = dict(kcal=read("Calories", ""), proteine=read("Protéines"),
                  carboidrati=read("Glucides"), grassi=read("Matières grasses"))
    estimates = {k: round(n * 100 / amount, 2) if n is not None else None
                 for k, n in values.items()}
    notes = check(estimates)
    notes.append("Fonte secondaria. Stime da porzione arrotondata, da confermare in etichetta")
    sugar = read("Sucres")
    other = re.search(r"\bSUCRE\s+([\d.,]+)\s*g\b", rest)
    if size[2] == "g" and other and number(other[1]) is not None and sugar is not None:
        if abs(number(other[1]) * amount / 100 - sugar) > .1:
            notes.append("Zuccheri discordanti fra porzione e 100 g")
    title = re.search(r"<h1[^>]*>([^<]+)</h1>", html, re.I)
    return dict(nome=title[1].strip() if title else None, base=f"{amount:g} {size[2]}",
                dati=values, **{"stima_100" + size[2]: estimates}, avvisi=notes)


def lookup(code, name=None, catalogs=(), fetch=download, index=None, offline=False):
    barcode(code)
    record = verified(code)
    results = [record] if record else []
    results.extend(r for path in catalogs for r in catalog(code, path))
    if index is not None:
        local = next((r for r in index["prodotti"] if r["ean"] == code), None)
        if local:
            results.append(dict(fonte=index["archivio"], **local))
            name = name or local.get("nome")
        else:
            results.append(dict(fonte=index["archivio"], errore="EAN non incluso nell’indice"))
    sources = () if offline else (("FoodFactor",) if index is not None else ("OFF", "FoodFactor"))
    for source in sources:
        if source == "FoodFactor" and not name:
            results.append(dict(fonte=source, errore="Manca il nome per costruire l’URL"))
            break
        url = OFF.format(code) if source == "OFF" else factor_url(code, name)
        try:
            page = fetch(url)
            if source == "OFF":
                record = off(code, page)
                name = name or record["nome"]
            else:
                record = dict(fonte=url, **foodfactor(code, page))
            results.append(record)
        except (OSError, ValueError) as error:
            message = f"HTTP {error.code}" if isinstance(error, HTTPError) else str(error)
            results.append(dict(fonte=url, errore=message))
    return dict(ean=code, fonti=results)


def lookup_queue(lines, catalogs=(), index=None):
    """Only address explicit nutrition gaps, once per EAN, with local sources."""
    seen = set()
    for line in lines:
        row = json.loads(line)
        if "nutrition" not in row["reasons"] or not row.get("code"):
            continue
        code = row["code"]
        if code in seen:
            continue
        seen.add(code)
        try:
            yield lookup(code, row.get("name"), catalogs, index=index, offline=True)
        except argparse.ArgumentTypeError as error:
            yield dict(ean=code, errore=str(error), fonti=[])


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    target = cli.add_mutually_exclusive_group(required=True)
    target.add_argument("ean", nargs="?", type=barcode)
    target.add_argument("--coda", type=Path, help="queue.jsonl del riesame gastronomico, solo fonti locali")
    cli.add_argument("--nome", help="Nome del prodotto se mancante o diverso in OFF")
    cli.add_argument("--catalogo", action="append", type=Path, default=[],
                     help="Export CSV del negozio, ripetibile")
    cli.add_argument("--indice", type=Path, help="Indice locale generato da nutrition_photos.py scan")
    cli.add_argument("--offline", action="store_true", help="Consulta esclusivamente i dati locali")
    args = cli.parse_args()
    index = json.loads(args.indice.read_text()) if args.indice else None
    if args.coda:
        with args.coda.open(encoding="utf-8") as lines:
            for result in lookup_queue(lines, args.catalogo, index):
                print(json.dumps(result, ensure_ascii=False))
    else:
        print(json.dumps(lookup(args.ean, args.nome, args.catalogo, index=index,
                                offline=args.offline), ensure_ascii=False, indent=2))
