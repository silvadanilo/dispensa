# /// script
# requires-python = ">=3.10"
# dependencies = ["duckdb==1.4.5"]
# ///
"""Recupero locale delle foto nutrizionali dal Parquet OFF e OCR macOS."""
import argparse
import csv
import hashlib
import json
import re
import subprocess
import sys
import tempfile
import time
from collections import Counter
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, build_opener

from nutrition_lookup import FIELDS, NoRedirect, barcode, check, number

HOST = "https://images.openfoodfacts.org/images/products/"
AWS = "https://openfoodfacts-images.s3.eu-west-3.amazonaws.com/data/"
MAX_IMAGE = 20 * 1024 * 1024
NUTRIENTS = dict(zip(("energy-kcal", "proteins", "carbohydrates", "fat"), FIELDS))


def atomic(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
        temporary = Path(out.name)
        try:
            out.write(content)
            out.close()
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


def save_json(path, value):
    atomic(path, (json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n").encode())


def image_url(code, filename):
    # OFF groups long barcodes by their first nine digits, preserving leading zeros.
    if len(code) <= 8:
        directory = code
    else:
        directory = "/".join((code[:3], code[3:6], code[6:9], code[9:]))
    return HOST + directory + "/" + filename


def photo_refs(code, images, language):
    refs = []
    for image in images or []:
        key = image["key"]
        revision = image["rev"]
        if not re.fullmatch(r"nutrition(?:_[a-z]{2,3})?", key or "") or not revision:
            continue
        sizes = image.get("sizes") or {}
        size = next((s for s in ("full", "400", "200", "100") if sizes.get(s)), None)
        if size is None:
            continue
        filename = f"{key}.{revision}.{size}.jpg"
        refs.append(dict(image=filename, url=image_url(code, filename), key=key,
                         revision=revision, size=size, dimensions=sizes[size], raw_id=image.get("imgid")))
    return sorted(refs, key=lambda x: (x["key"] != "nutrition_it",
                                      x["key"] != f"nutrition_{language}", x["key"], -x["revision"]))


def requested(files, codes, states):
    rows = {code: {} for code in codes}
    for path in files:
        with path.open(encoding="utf-8-sig", newline="") as stream:
            delimiter = ";" if ";" in stream.readline() else ","
            stream.seek(0)
            for row in csv.DictReader(stream, delimiter=delimiter):
                if states and row.get("esito") not in states:
                    continue
                code = row.get("ean") or row.get("codice") or row.get("code")
                if code:
                    rows.setdefault(code, dict(esito=row.get("esito"),
                                               motivo=row.get("motivo"), nome=row.get("prodotto") or row.get("nome")))
    return rows


def valid_code(code):
    try:
        return barcode(code) == code
    except argparse.ArgumentTypeError:
        return False


def classify_record(product, request):
    from off_valutati import clean, texts

    values = dict.fromkeys(FIELDS)
    conflicts = []
    for nutrient in product["nutriments"] or []:
        key = NUTRIENTS.get(nutrient["name"])
        if key and nutrient["100g"] is not None:
            value = number(nutrient["100g"])
            if values[key] is not None and value != values[key]:
                conflicts.append(key)
            values[key] = value
    if product["no_nutrition_data"]:
        values = dict.fromkeys(FIELDS)
    warnings = check(values)
    warnings.extend("Valore discordante: " + k for k in sorted(set(conflicts)))
    warnings.extend(tag for tag in product["data_quality_errors_tags"] or []
                    if tag.startswith("en:nutrition") and "-prepared-" not in tag and "-serving-" not in tag)
    if request.get("esito") == "Tabella":
        warnings.append("Tabella da riesaminare nel registro")
    photos = photo_refs(product["code"], product["images"], product["lang"])
    return dict(ean=product["code"], nome=next(iter(texts(product["product_name"], product["lang"])), request.get("nome")),
                marca=clean(product["brands"]), formato=product["quantity"],
                revisione=product["rev"], ultima_modifica=product["last_modified_t"],
                dati=values, avvisi=warnings, foto=photos,
                stato=("foto" if photos else "senza_foto") if warnings else "tabella_completa")


def scan(parquet, requests):
    import duckdb

    valid = sorted(code for code in requests if valid_code(code))
    products = {}
    if valid:
        with duckdb.connect(config={"threads": 4, "memory_limit": "2GB"}) as db:
            db.execute("SET enable_progress_bar=false")
            db.read_parquet(str(parquet), file_row_number=True).create_view("off_products")
            result = db.execute("""
                SELECT code, lang, product_name, brands, quantity, rev, last_modified_t,
                       no_nutrition_data, nutriments, data_quality_errors_tags,
                       list_filter(images, i -> starts_with(i.key, 'nutrition')) AS images
                  FROM off_products
                 WHERE obsolete IS NOT TRUE AND code IN (SELECT unnest(?))
                 QUALIFY row_number() OVER (
                   PARTITION BY code ORDER BY last_modified_t DESC NULLS LAST, rev DESC NULLS LAST, file_row_number
                 ) = 1 ORDER BY code
            """, [valid])
            fields = [f[0] for f in result.description]
            while batch := result.fetchmany(128):
                for record in batch:
                    p = dict(zip(fields, record))
                    products[p["code"]] = classify_record(p, requests[p["code"]])
    for code, request in requests.items():
        products.setdefault(code, dict(ean=code, nome=request.get("nome"),
                                       stato="assente" if valid_code(code) else "codice_non_valido",
                                       dati=dict.fromkeys(FIELDS), foto=[]))
    return dict(archivio=parquet.name, prodotti=[products[c] for c in sorted(products)])


# Rows are grouped by their vertical position even if OCR found the words
# and numbers as separate observations. Keep the original OCR for review.
def text_rows(lines):
    rows = []
    for line in sorted(lines, key=lambda box: box["y"]):
        if rows and abs(rows[-1][0]["y"] - line["y"]) <= min(rows[-1][0]["height"], line["height"]) * .60:
            rows[-1].append(line)
        else:
            rows.append([line])
    return [" ".join(box["text"] for box in sorted(row, key=lambda box: box["x"])) for row in rows]


BASE = re.compile(r"(?:\b(?:per|pour|pro|par|por|for|je)\s*[:.]?\s*|/\s*)100\s*(ml|g)\b", re.I)
NUM = r"(?<![\w.,])([<>≤≥]?\s*\d+(?:[.,]\d+)?)\s*"
GRAM = re.compile(NUM + r"g\b", re.I)
KCAL = re.compile(NUM + r"kcal\b", re.I)
KJ = re.compile(NUM + r"k[jJ]\b", re.I)
LABELS = {
    "proteine": re.compile(r"\b(?:proteine|protéines|proteins?|protein|eiwei[ßs]|proteínas)\b", re.I),
    "carboidrati": re.compile(r"\b(?:carboidrati|carbohydrates?|glucides|kohlenhydrate|hidratos de carbono)\b", re.I),
    "grassi": re.compile(r"\b(?:grassi|fat|lipides|matières grasses|fett|grasas)\b", re.I),
}
SUB = re.compile(r"\b(?:di cui|of which|dont|davon|de los cuales|acidi grassi|fatty acids|satur\w*|zuccher\w*|sugars?|sucres)\b", re.I)


def exact(match):
    if len(match) != 1 or match[0].strip().startswith(("<", ">", "≤", "≥")):
        return None
    return number(match[0].strip())


def extract(lines):
    rows = text_rows(lines)
    units = {m.lower() for row in rows for m in BASE.findall(row)}
    if not units and any(re.search(r"nutrizion|nutrition|nährwert|nutritiv", row, re.I) for row in rows):
        units = {m[1].lower() for row in rows
                 if (m := re.fullmatch(r"100\s*(ml|g)", row.strip(), re.I))}
    values = dict.fromkeys(FIELDS)
    evidence = {}
    warnings = []
    if len(units) != 1:
        warnings.append("Base per 100 g/ml non univoca")
    if any(BASE.search(row) and re.search(r"porzion|portion|per (?:piadina|pezzo|biscotto)|prepared|preparat", row, re.I)
           for row in rows):
        warnings.append("Più colonne o preparato: controllare la base dei singoli valori")
    # Use one explicit table with a single quantity per nutrient.
    for field, regex in (("kcal", None), *LABELS.items()):
        candidates = []
        for row in rows:
            if regex is not None and (not regex.search(row) or SUB.search(row)):
                continue
            hits = (KCAL if field == "kcal" else GRAM).findall(row)
            if hits:
                candidates.append((exact(hits), row))
        if len(candidates) == 1 and candidates[0][0] is not None:
            values[field], evidence[field] = candidates[0]
    kj = exact([m for row in rows for m in KJ.findall(row)])
    if kj is None or values["kcal"] is None or abs(kj - values["kcal"] * 4.184) > max(10, kj * .05):
        warnings.append("Verificare concordanza tra kJ e kcal")
    warnings.extend(check(values))
    if any(line["confidence"] < .5 for line in lines
           if any(line["text"] in row for row in evidence.values())):
        warnings.append("OCR a bassa confidenza")
    return dict(base="100 " + next(iter(units)) if len(units) == 1 else None,
                dati=values, kj=kj, righe=evidence, avvisi=warnings,
                stato="proposta" if not warnings else "da_rivedere", testo=rows)


def cached_image(code, ref, cache, offline=False, fetch=None, selected=False):
    if not valid_code(code) or not re.fullmatch(r"nutrition(?:_[a-z]{2,3})?\.\d+\.(?:full|400|200|100)\.jpg", ref["image"]):
        raise ValueError("Riferimento foto non valido")
    url = image_url(code, ref["image"])
    if url != ref["url"]:
        raise ValueError("Indirizzo foto discordante")
    path = cache / "images" / code / ref["image"]
    def present(path):
        if not path.is_file():
            return False
        with path.open("rb") as stream:
            return stream.read(3) == b"\xff\xd8\xff"
    if present(path):
        return path, True, url
    if not selected:
        raw = ref.get("raw_id")
        if not isinstance(raw, int) or raw < 1:
            raise ValueError("ID della foto originale assente")
        filename = f"{raw}.jpg"
        url = AWS + image_url(code.zfill(13), filename).removeprefix(HOST)
        path = cache / "images" / code / filename
        if present(path):
            return path, True, url
    if offline:
        raise FileNotFoundError("Foto non ancora in cache")
    if fetch is None:
        req = Request(url, headers={"User-Agent": "Dispensa/1.0 (catalogue nutrition lookup)"})
        with build_opener(NoRedirect).open(req, timeout=20) as response:
            data = response.read(MAX_IMAGE + 1)
    else:
        data = fetch(url)
    if len(data) > MAX_IMAGE or not data.startswith(b"\xff\xd8\xff") or not data.endswith(b"\xff\xd9"):
        raise ValueError("Risposta non JPEG o incompleta")
    atomic(path, data)
    return path, False, url


def ocr(path, cache):
    source = Path(__file__).with_name("nutrition_ocr.swift")
    version = hashlib.sha256(source.read_bytes()).hexdigest()[:16]
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    result = cache / "ocr" / version / (digest + ".json")
    if result.is_file():
        return json.loads(result.read_text()), True
    executable = cache / "bin" / ("nutrition-ocr-" + version)
    if not executable.exists():
        executable.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["swiftc", "-module-cache-path", str(cache / "swift-modules"),
                        str(source), "-o", str(executable)], check=True, timeout=120)
    output = subprocess.run([str(executable.resolve()), str(path.resolve())],
                            check=True, capture_output=True, timeout=90)
    lines = json.loads(output.stdout)
    save_json(result, lines)
    return lines, False


def read_manifest(manifest, cache, output, limit=None, offline=False, delay=1.0, selected=False):
    results = []
    attempted = 0
    stopped = False
    for product in manifest["prodotti"]:
        if product["stato"] != "foto":
            continue
        if limit is not None and attempted >= limit:
            break
        attempted += 1
        refs = product["foto"]
        for ref in refs:
            row = dict(ean=product["ean"], nome=product["nome"], fonte=ref["url"],
                       revisione=product["revisione"], ultima_modifica=product["ultima_modifica"])
            try:
                path, hit, url = cached_image(product["ean"], ref, cache, offline, selected=selected)
                row["foto_selezionata"] = row["fonte"]
                row["fonte"] = url
                row["cache_foto"] = hit
                if not hit:
                    time.sleep(delay)
                lines, recognized = ocr(path, cache)
                row["cache_ocr"] = recognized
                row.update(extract(lines))
                row["ocr"] = lines
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                row.update(stato="errore", errore=str(error))
                if isinstance(error, HTTPError) and error.code in (429, 503):
                    stopped = True
            results.append(row)
            save_json(output, dict(prodotti=results, interrotto=stopped))
            if stopped or row["stato"] == "proposta":
                break
        if stopped:
            break
    save_json(output, dict(prodotti=results, interrotto=stopped))
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    index = commands.add_parser("scan", help="Una sola lettura offline del Parquet")
    index.add_argument("--parquet", required=True, type=Path)
    index.add_argument("--registro", action="append", type=Path, default=[])
    index.add_argument("--ean", action="append", default=[])
    index.add_argument("--esito", action="append", default=[])
    index.add_argument("--output", required=True, type=Path)
    read = commands.add_parser("read", help="Download selettivo e OCR con cache")
    read.add_argument("--indice", required=True, type=Path)
    read.add_argument("--cache", required=True, type=Path)
    read.add_argument("--output", required=True, type=Path)
    read.add_argument("--limit", type=int)
    read.add_argument("--ean", action="append", default=[], help="Limita la lettura agli EAN indicati")
    read.add_argument("--offline", action="store_true")
    read.add_argument("--selezionate", action="store_true",
                      help="Scarica le foto ritagliate dal server OFF per piccoli campioni")
    args = parser.parse_args()
    if args.action == "scan":
        rows = requested(args.registro, args.ean, args.esito)
        if not rows:
            parser.error("Indicare almeno un EAN o un registro con prodotti")
        manifest = scan(args.parquet, rows)
        save_json(args.output, manifest)
        print(Counter(r["stato"] for r in manifest["prodotti"]))
    else:
        if args.limit is not None and args.limit < 1:
            parser.error("--limit deve essere positivo")
        manifest = json.loads(args.indice.read_text())
        if args.ean:
            manifest["prodotti"] = [p for p in manifest["prodotti"] if p["ean"] in args.ean]
        rows = read_manifest(manifest, args.cache, args.output, args.limit, args.offline, selected=args.selezionate)
        print(Counter(r["stato"] for r in rows))


if __name__ == "__main__":
    main()
