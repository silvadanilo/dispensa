# /// script
# requires-python = ">=3.10"
# dependencies = ["duckdb==1.4.5"]
# ///
"""All current Italian OFF records, independent of the historical CSV filters."""
import json
import math
import sys
from pathlib import Path

import duckdb
import off_shops
from off_valutati import clean, texts


def extract(source, output):
    if Path(output).exists():
        raise FileExistsError(output)
    db = duckdb.connect(config={"threads": 4, "memory_limit": "3GB"})
    db.read_parquet(source, file_row_number=True).create_view("products")
    db.sql("""
        SELECT code, lang, product_name, generic_name, brands, ingredients_text,
               ingredients_analysis_tags, unknown_ingredients_n, ingredients_n, allergens_tags, labels_tags,
               categories_tags, stores_tags, product_quantity, product_quantity_unit,
               quantity, serving_size, data_quality_errors_tags, last_modified_t,
               no_nutrition_data, nutriments
          FROM products
         WHERE obsolete IS NOT TRUE AND list_contains(countries_tags, 'en:italy')
         QUALIFY row_number() OVER (
            PARTITION BY code ORDER BY last_modified_t DESC, rev DESC, file_row_number
         ) = 1 ORDER BY code
    """).write_parquet(output)


def normalize(row):
    for key in ("product_name", "ingredients_text", "generic_name"):
        variants = texts(row[key], row["lang"])
        row[key] = next(iter(variants), "")
        row[key + "_all"] = variants
    row["brands"] = clean(row["brands"])
    row["shops"] = sorted({
        off_shops.stores[off_shops.key(s)]
        for s in row.pop("stores_tags") or []
        if s and off_shops.key(s) in off_shops.stores
    })
    values = {}
    for entry in row.pop("nutriments") or []:
        v = entry["100g"]
        if v is None or not math.isfinite(v) or row["no_nutrition_data"]:
            continue
        key = entry["name"] + "_100g"
        precision = 12 if 0 < abs(v) < 0.001 else 6
        if key in values and values[key] != round(v, precision):
            row["conflict"] = True
        values[key] = round(v, precision)
    row["nutriments"] = values
    return row


def convert(source, dest):
    db = duckdb.connect()
    query = db.read_parquet(source).order("code")
    with open(dest, "x") as f:
        while batch := query.fetchmany(512):
            for record in batch:
                row = normalize(dict(zip(query.columns, record)))
                print(json.dumps(row, ensure_ascii=False, allow_nan=False), file=f)


if __name__ == "__main__":
    source, intermediate, output = sys.argv[1:]
    extract(source, intermediate)
    convert(intermediate, output)
