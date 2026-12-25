# /// script
# requires-python = ">=3.10"
# dependencies = ["duckdb==1.4.5"]
# ///
"""SpesaVeg audit inputs. Offline by default. No model evaluation or user data."""
import csv
import json
import math
import re
import sys
import time
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

from off_valutati import clean, texts


def evidence(italy, excluded):
    # Only add classifications from the original Italian export to the same
    # EAN and name. No changes to the underlying transcription or verdict.
    rows = {}
    with italy.open(encoding="utf-8-sig", newline="") as src:
        for r in csv.DictReader(src):
            code = r["codice"]
            if code not in excluded or r["nome"] != excluded[code]:
                continue
            tags = r["categorie_off"].split(" | ")
            labels = r["etichette_off"].split(" | ")
            if not any(tags) and "en:vegan" not in labels:
                continue
            rows[code] = [r["nome"], "en:vegan" in labels, [t for t in tags if t]]
    return rows


def pages(folder, codes, fetch_missing=False):
    links = ET.parse(folder / "sitemap.xml").findall("{*}url/{*}loc")
    result = {}
    for link in links:
        match = re.fullmatch(r"https://spesaveg.com/prodotto/(\d+)", link.text)
        if not match:
            continue
        code = match[1]
        result[code] = None
        if code in codes:
            continue
        path = folder / "pages" / (code + ".html")
        if fetch_missing and not path.exists():
            path.parent.mkdir(exist_ok=True)
            time.sleep(1)
            with urllib.request.urlopen(link.text, timeout=20) as response:
                if response.url != link.text:
                    raise ValueError(f"Indirizzo cambiato per {code}")
                page = response.read().decode("utf-8")
        else:
            page = path.read_text()
        state = re.search(r'<script id="ng-state" type="application/json">(.*?)</script>', page)
        item = json.loads(state[1])["api:/products/" + code]
        if item["barcode"] != code:
            raise ValueError(f"Codice discordante per {code}")
        if fetch_missing and not path.exists():
            path.write_text(page)
        result[code] = {k: item.get(k) for k in ("name", "brand", "veganStatus", "chains", "quantity")}
    return result


def prepare(folder, italy, exclusions):
    with exclusions.open(encoding="utf-8-sig", newline="") as src:
        excluded = {r["ean"]: r["prodotto"] for r in csv.DictReader(src, delimiter=";") if r["ean"]}
    with (folder / "spesaveg.csv").open(encoding="utf-8-sig", newline="") as src:
        codes = {}
        for r in csv.DictReader(src):
            codes.setdefault(r["code"], []).append(r)
    site = pages(folder, codes, "--fetch-missing" in sys.argv)
    (folder / "site.json").write_text(json.dumps(site, ensure_ascii=False))
    with (folder / "extra.csv").open("w", newline="") as out:
        writer = csv.DictWriter(out, fieldnames=["code", "name", "brand", "chain", "verdict"])
        for code, page in site.items():
            if not page:
                continue
            codes[code] = []
            for chain in page["chains"] or [""]:
                row = dict(code=code, name=page["name"], brand=page["brand"],
                           chain=chain, verdict=page["veganStatus"])
                writer.writerow(row)
                codes[code].append(row)
    (folder / "codes.json").write_text(json.dumps(codes, ensure_ascii=False))
    rows = evidence(italy, excluded)
    evidence_path = folder / "menu_tags.json"
    evidence_path.write_text("{\n" + ",\n".join(
        json.dumps(k) + ":" + json.dumps(rows[k], ensure_ascii=False, separators=(",", ":"))
        for k in sorted(rows)) + "\n}\n")
    print(len(codes), len(site), sum(bool(p) for p in site.values()), len(rows))
    return codes.keys()


def extract(folder, codes):
    import duckdb

    db = duckdb.connect(config={"threads": 4, "memory_limit": "2GB"})
    db.read_parquet(str(folder / "food.parquet"), file_row_number=True).create_view("off_products")
    result = db.execute("""
        SELECT code, lang, product_name, brands, ingredients_text, labels_tags,
               ingredients_analysis_tags, allergens_tags, traces_tags, categories_tags,
               ingredients_n, unknown_ingredients_n, quantity, product_quantity,
               product_quantity_unit, serving_size, last_modified_t, data_quality_errors_tags,
               no_nutrition_data, nutriments
          FROM off_products
         WHERE obsolete IS NOT TRUE AND code IN (SELECT unnest(?))
         QUALIFY row_number() OVER (
           PARTITION BY code ORDER BY last_modified_t DESC, rev DESC, file_row_number
         ) = 1 ORDER BY code
    """, [sorted(codes)])
    fields = [f[0] for f in result.description]
    with (folder / "off.jsonl").open("w") as out:
        while batch := result.fetchmany(128):
            for record in batch:
                p = dict(zip(fields, record))
                for key in ["product_name", "ingredients_text"]:
                    words = texts(p.pop(key), p["lang"])
                    p[key] = (words or [""])[0]
                    if key == "ingredients_text":
                        p["panels"] = words
                p["brands"] = clean(p["brands"])
                nutrients = {}
                invalid = p.pop("no_nutrition_data")
                for n in p.pop("nutriments") or []:
                    val = n["100g"]
                    if val is not None and math.isfinite(val):
                        k = n["name"] + "_100g"
                        if k in nutrients and nutrients[k] != round(val, 9):
                            invalid = True
                        nutrients[k] = round(val, 9)
                p["nutriments"] = {} if invalid else nutrients
                out.write(json.dumps(p, ensure_ascii=False, allow_nan=False) + "\n")


if __name__ == "__main__":
    folder, italy, exclusions = map(Path, sys.argv[1:4])
    codes = prepare(folder, italy, exclusions)
    if "--tags-only" not in sys.argv:
        extract(folder, codes)
