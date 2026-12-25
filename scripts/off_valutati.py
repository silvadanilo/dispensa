# /// script
# requires-python = ">=3.10"
# dependencies = ["duckdb==1.4.5"]
# ///
"""Ricongiunge le valutazioni offline alla stessa revisione italiana di OFF."""

import csv
import hashlib
import html
import json
import math
import re
import sys
from pathlib import Path

import duckdb
import off_shops

REVIEW = "f5cd612ab8126cf12a032f73369887c8f7f3ea049ce7d52797b8adb4ff767975"
CONTACT = re.compile(
    r"(?i)https?://\S+|www\.\S+|\b[\w.+-]{1,80}@[\w.-]+\.\w+|\b\d{9,}\b"
)


def clean(value):
    text = " ".join(html.unescape(re.sub("<[^>]*>", "", value or "")).split())
    return CONTACT.sub("[omesso]", text)


def texts(rows, lang):
    by_lang = {}
    for row in rows or []:
        if row and (row["text"] or "").strip():
            by_lang.setdefault(row["lang"], clean(row["text"]))
    return list(
        dict.fromkeys(
            by_lang[k] for k in ("it", "main", lang, *by_lang) if k in by_lang
        )
    )


def transform(p, r):
    names = texts(p.pop("product_name"), p["lang"])
    panels = texts(p.pop("ingredients_text"), p["lang"])
    if (names or [""])[0] != r["nome"] or not panels or panels[0] != r["ingredienti"]:
        return {"code": p["code"], "review": "discordante"}
    p.update(
        product_name=r["nome"],
        brands=clean(p["brands"]),
        ingredients_text=panels[0],
        panels=panels,
        names=names,
        shops=[
            off_shops.stores.get(off_shops.key(name), name)
            for name in r["negozi_off"].split(" | ")
            if name
        ],
        carrefour=r["url_carrefour"],
        notes=r["aromi_e_additivi_segnalati"],
        review=r["esito"],
        alerts=p.pop("categories_tags"),
    )
    nutrients = {}
    for nutrient in p.pop("nutriments") or []:
        value = nutrient["100g"]
        if value is not None and math.isfinite(value):
            key = nutrient["name"] + "_100g"
            if key in nutrients and nutrients[key] != round(value, 9):
                raise ValueError(f"Valori discordanti: {p['code']} {key}")
            nutrients[key] = round(value, 9)
    p["nutriments"] = {} if p.pop("no_nutrition_data") else nutrients
    return p


def extract(review, source, output):
    if hashlib.sha256(review.read_bytes()).hexdigest() != REVIEW:
        raise ValueError("CSV diverso dalla revisione verificata")
    with review.open(newline="") as f:
        rows = {
            r["codice"]: r for r in csv.DictReader(f) if r["esito"] == "compatibile"
        }
    db = duckdb.connect(config={"threads": 4})
    db.read_parquet(str(source), file_row_number=True).create_view("off_products")
    result = db.execute(
        """
        SELECT code, lang, product_name, brands, ingredients_text, labels_tags,
               ingredients_analysis_tags, allergens_tags, traces_tags, categories_tags,
               ingredients_n, unknown_ingredients_n, quantity, product_quantity,
               product_quantity_unit, serving_size, last_modified_t, data_quality_errors_tags,
               no_nutrition_data, nutriments
          FROM off_products
         WHERE obsolete IS NOT TRUE AND list_contains(countries_tags, 'en:italy')
           AND code IN (SELECT unnest(?))
         QUALIFY row_number() OVER (
           PARTITION BY code ORDER BY last_modified_t DESC, rev DESC, file_row_number
         ) = 1 ORDER BY code
    """,
        [list(rows)],
    )
    fields = [f[0] for f in result.description]
    with output.open("x") as f:
        while batch := result.fetchmany(128):
            for record in batch:
                row = transform(dict(zip(fields, record)), rows.pop(record[0]))
                f.write(json.dumps(row, ensure_ascii=False, allow_nan=False) + "\n")
    if rows:
        raise ValueError(f"Prodotti assenti: {len(rows)}")


if __name__ == "__main__":
    extract(*map(Path, sys.argv[1:]))
