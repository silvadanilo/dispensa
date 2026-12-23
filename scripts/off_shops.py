"""Rebuild the 2026-12-22 OFF shop supplement from the local review JSONL.

Run from the repo root with `python3 scripts/off_shops.py examples.jsonl`.
Each input line provides barcode and raw.stores_tags. No raw tags, product
descriptions, contact information or personal data belong in the supplement.
"""
import collections
import gzip
import json
import pathlib
import re
import sys
import unicodedata


def key(text):
    plain = unicodedata.normalize("NFD", text.casefold())
    return re.sub(r"[\s'’\-]+", " ", re.sub(r"[\u0300-\u036f]", "", plain)).strip()


# Match whole labels only. "Netto MD", "Biocoop", "Franprix" and foreign
# storefronts like carrefour.fr are not evidence for the Italian chains.
retailers = (
    "Aldi Bennet Carrefour Conad Coop Crai Despar Esselunga Eurospin Famila "
    "In’s Iper Iperal KoRo Lidl MD NaturaSì Pam Penny Prix Tigros Unes"
).split()
stores = {key(shop): shop for shop in retailers}
for shop, aliases in {
    "Carrefour": ["Carrefour Market", "Carrefour Express"],
    "Coop": ["Ipercoop", "Coop Italia", "Coop Centro Italia", "coop.fi"],
    "Crai": ["Supermercato Crai"],
    "Eurospin": ["Eurospin Italia"],
    "In’s": ["In's Mercato"],
    "KoRo": ["KoRo Drogerie"],
    "MD": ["MD S.p.A", "MD Discount"],
    "NaturaSì": ["Natura Si"],
    "Penny": ["Penny Market"],
    "Prix": ["Prix Quality"],
}.items():
    stores.update({key(alias): shop for alias in aliases})

brands = stores.copy()
for shop, outlets in {
    "Conad": ["Conad Piazza Umbra", "Conad Piazza Umbra Trevi PG"],
    "Esselunga": ["Esselunga Castelletto Ticino"],
    "Eurospin": ["Eurospin di Alife"],
    "Famila": ["Famila Caorle"],
    "Pam": ["Pam Siena - Piazzale Rosselli"],
}.items():
    stores.update({key(outlet): shop for outlet in outlets})

for shop, aliases in {
    "Aldi": ["Regione che vai - Aldi", "Bio Natura Aldi"],
    "Carrefour": ["Carrefour Bio", "Carrefour Sensation"],
    "Coop": [
        "Fiorfiore Coop", "Vivi Verde Coop", "Origine Coop", "Solidal Coop",
        "Coop Viviverde", "Viviverde Bio Coop", "Coop Italia S. C.",
    ],
    "Despar": ["Despar Premium", "Despar Vital"],
    "Esselunga": ["Esselunga Bio"],
    "In’s": ["In's Mercato Bio"],
    "Lidl": ["Certossa Lidl"],
    "MD": ["Scelta Oro MD"],
    "Pam": ["Pam & Panorama", "Pam&Panorama", "Pam Panorama"],
    "Penny": ["Wellness by Penny"],
}.items():
    brands.update({key(alias): shop for alias in aliases})


def build(lines):
    with gzip.open("priv/discovery/off-20261222.json.gz") as source:
        items = {item["code"]: item for item in json.load(source)["items"]}
    if len(items) != 12563:
        raise ValueError("Unexpected archive")
    changes = collections.defaultdict(lambda: {"store": [], "brand": []})
    seen = set()
    for line in lines:
        row = json.loads(line)
        code = row["barcode"]
        if code not in items:
            continue
        if code in seen:
            raise ValueError(f"Duplicate code: {code}")
        seen.add(code)
        item = items[code]
        tags = row["raw"].get("stores_tags") or []
        found = {stores.get(key(tag)) for tag in tags} - {None} - set(item["shops"])
        hints = {brands.get(key(b)) for b in item.get("brand", "").split(",")}
        for shop in found:
            changes[shop]["store"].append(code)
        for shop in hints - {None} - found - set(item["shops"]):
            changes[shop]["brand"].append(code)
    if seen != items.keys():
        raise ValueError("Missing review records")
    for shop in sorted(changes):
        for codes in changes[shop].values():
            codes.sort()
        print(shop, len(changes[shop]["store"]), len(changes[shop]["brand"]))
    return changes


if __name__ == "__main__":
    with open(sys.argv[1], encoding="utf-8") as source:
        result = build(source)
    path = pathlib.Path("priv/discovery/off-shops-20261222.json")
    output = json.dumps(result, indent=2, sort_keys=True, ensure_ascii=False)
    path.write_text(output + "\n", encoding="utf-8")
