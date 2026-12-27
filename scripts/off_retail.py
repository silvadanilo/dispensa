"""Read-only join of missing OFF cards and public Italian retailer extracts."""
import html
import json
import re
import sqlite3
import sys
from pathlib import Path
from urllib.parse import urlparse

FIELDS = {"energia": "energy-kcal", "grassi": "fat", "carboidrati": "carbohydrates",
          "proteine": "proteins", "sale": "salt", "fibre": "fiber",
          "di cui zuccheri": "sugars", "di cui acidi grassi saturi": "saturated-fat"}


def clean(text):
    return " ".join(html.unescape(re.sub("<[^>]+>", " ", text or "")).split())


def nutrition(tables):
    options = [(table, i, match[1].lower()) for table in tables if table
               for i, header in enumerate(table[0]) if i
               if (match := re.fullmatch(r"(?:valori nutrizionali medi\s*[-:]?\s*)?(?:per )?100\s*(ml|g)(?: di prodotto)?", clean(header), re.I))]
    if len(options) != 1:
        return None
    table, i, unit = options[0]
    values = {}
    for entry in table[1:]:
        if len(entry) <= i:
            continue
        key = FIELDS.get(clean(entry[0]).lower().replace(":", ""))
        if not key:
            continue
        cell = clean(entry[i]).lower().replace(",", ".")
        if key == "energy-kcal":
            m = re.fullmatch(r"(?:\d+(?:\.\d+)?\s*kj\s*[-/]?\s*)?(\d+(?:\.\d+)?)\s*kcal", cell)
        else:
            m = re.fullmatch(r"(\d+(?:\.\d+)?)\s*g", cell)
        if not m:
            continue
        if key + "_100g" in values:
            return None
        values[key + "_100g"] = float(m[1])
    if all(k + "_100g" in values for k in ("proteins", "fat", "energy-kcal", "carbohydrates")):
        return unit, values


def tigros_fields(row):
    """Select one ingredient panel and its related fields from the same retailer card."""
    meta = row.get("metaData") or {}
    primary = meta.get("product_description") or {}
    if clean(primary.get("ingredients")):
        return primary

    # The two local formulations sometimes disagree. The override is a complete
    # label, not a set of amendments to the alternate ingredient list.
    for local in (meta.get("product_description_forced") or {}, primary):
        if clean(local.get("ingredienti_tigros")):
            fields = dict(primary)
            fields["ingredients"] = local["ingredienti_tigros"]
            for key, source in (("nutritional_values", "informazioni_nutrizionali_tigros"),
                                ("storage", "conservazione_tigros"),
                                ("sale_description", "caratteristiche_tigros"),
                                ("allergens", "allergeni_tigros")):
                value = local.get(key) or local.get(source)
                if not fields.get(key) and clean(value) not in ("", "."):
                    fields[key] = value
            return fields
    return primary


def tigros_text_rows(text):
    # Accept only the single, explicit, as-sold reference. Leave inequalities
    # intact for the nutrition parser, which never rewrites a limit as zero.
    header = re.match(r"valori nutrizionali medi per 100\s*(g|ml)(?: di prodotto)?[.:]\s*(?=energia\b)",
                      text, re.I)
    if not header or len(re.findall(r"\benergia\b", text, re.I)) != 1:
        return []
    if re.search(r"\b(?:porzione|dose|preparat\w*|sgocciolat\w*|cott[oaie])\b", text, re.I):
        return []
    labels = r"energia|grassi|di cui acidi grassi saturi|carboidrati|di cui zuccheri|fibre|proteine|sale"
    cells = re.split(rf"(?:^|[;,]\s*)({labels})(?![a-z])\s*:?\s*",
                     text[header.end():].rstrip("."), flags=re.I)
    rows = list(zip(cells[1::2], cells[2::2]))
    if len({k.lower() for k, _ in rows}) != len(rows):
        return []
    return [["", "100 " + header[1]]] + [[k, v] for k, v in rows]


def tigros(row):
    return tigros_label(tigros_fields(row))


def tigros_label(fields):
    table = fields.get("nutritional_values") or ""
    rows = [[clean(v) for v in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", tr, re.I | re.S)]
            for tr in re.findall(r"<tr[^>]*>(.*?)</tr>", table, re.I | re.S)]
    if not rows and table and "<table" not in table.lower():
        rows = tigros_text_rows(clean(table))
    panel = clean(re.sub(r"</li>", "; ", fields.get("ingredients") or "")).strip("; ")
    return [rows], panel, clean(fields.get("allergens")), clean(fields.get("storage"))


def carrefour(row):
    panel = allergens = storage = ""
    for s in row.get("sezioni", []):
        if s.get("parziale"):
            continue
        title = s["titolo"].lower()
        if title.startswith("ingredienti"):
            lines = re.split(r"(?im)^allergeni\s*$", s["testo"], maxsplit=1)
            panel = "; ".join(clean(x) for x in lines[0].splitlines()
                              if clean(x).lower() not in ("", "ingredienti"))
            if len(lines) > 1:
                allergens += lines[1]
        elif "allergen" in title:
            allergens += s["testo"]
        elif title.startswith("conservazione"):
            storage = clean(s["testo"])
    return row.get("tabelle", []), panel, allergens, storage


def candidates(path, shop, codes):
    tig = shop == "Tigros"
    column = "prodotto_json" if tig else "scheda"
    db = sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)
    try:
        for url, text in db.execute(f"SELECT url,{column} FROM schede WHERE {column} IS NOT NULL"):
            if not text:
                continue
            row = json.loads(text)
            code = row.get("barcode" if tig else "ean")
            if code not in codes:
                continue
            link = urlparse(url)
            if link.scheme != "https" or link.netloc != "www." + shop.lower() + ".it":
                continue
            if not (link.path == row.get("itemUrl") if tig else link.path.endswith("/" + code + ".html")):
                continue
            tables, panel, allergens, storage = (tigros if tig else carrefour)(row)
            data = nutrition(tables)
            if data and panel and len(panel) <= 1200 and not re.search(r"(@|https?:|www\.|\d{9})", panel):
                yield code, dict(shop=shop, url=link._replace(query="", fragment="").geturl(),
                                 name=clean(row.get("name" if tig else "nome")), ingredients=panel,
                                 allergens=allergens, storage=storage, unit=data[0], nutriments=data[1])
    finally:
        db.close()


def run(original, audit, carrefour_db, tigros_db, output):
    with open(audit) as stream:
        codes = {r["code"] for r in map(json.loads, stream)
                 if r["status"] in {"no_evidence", "unrecognized", "review"}}
    by_code = {}
    for db, shop in [(carrefour_db, "Carrefour"), (tigros_db, "Tigros")]:
        for code, product in candidates(db, shop, codes):
            by_code.setdefault(code, []).append(product)
    with open(original) as stream, open(output, "x") as dest:
        for p in map(json.loads, stream):
            if "en:vegan" in (p.get("labels_tags") or []):
                print(json.dumps(p, ensure_ascii=False), file=dest)
            elif p["code"] in by_code:
                p["retail"] = by_code[p["code"]]
                print(json.dumps(p, ensure_ascii=False), file=dest)


if __name__ == "__main__":
    run(*map(Path, sys.argv[1:]))
