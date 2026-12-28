"""Normalize local retailer snapshots for scripts/preview_catalog.exs, read only."""
import argparse
from collections import Counter, defaultdict
from contextlib import closing
import csv
import json
from pathlib import Path
import re
import sqlite3
import sys
from urllib.parse import urlsplit

from off_retail import tigros_fields, tigros_label, carrefour, clean
from retail_table import nutrition, record, source_url, UNITS, label_kind, gram_value, NUMBER

SOURCES = {
    "tigros": ("Tigros", "Downloads/dispensa/tigros-raw/archivio.sqlite", "www.tigros.it"),
    "esselunga": ("Esselunga", "sviluppo/private/esselunga/esselunga-product-intelligence/data/database/catalog.sqlite", "spesaonline.esselunga.it"),
    "carrefour": ("Carrefour", "Downloads/dispensa/carrefour-raw/raw.sqlite", "www.carrefour.it"),
    "eurospin": ("Eurospin", "sviluppo/private/dispensa/tmp/supermercati/eurospin-principale.csv", "www.eurospin.com"),
    "fresh": ("Amazon Fresh", "sviluppo/private/dispensa/tmp/supermercati/fresh-principale.csv", "www.amazon.it"),
}


def storage(text):
    parts = re.split(r"\b(?:dopo (?:l.apertura|aver aperto)|una volta apert\w*|a confezione aperta|"
                     r"apert[oa] (?:il|la)|dopo lo scongelamento|una volta scongelat\w*)\b",
                     text or "", maxsplit=1, flags=re.I)
    unopened = parts[0].lower()
    if len(parts) > 1:
        # In "conservare in frigo dopo l'apertura" the preceding instruction
        # belongs to the opened pack. Keep independent clauses and "prima e dopo".
        unopened = re.sub(r"\bconservare (?:in|nel) frigo(?:rifero)?(?: solo)?\s*,?\s*$", "", unopened)
    signals = {
        "pantry": r"luogo fresco (?:ed? )?asciutto|temperatura ambiente",
        "frozen": r"conservare (?:nel|in) congelatore|surgelat[oaie]\b|[-−]\s*18\s*°",
        "fridge": r"conservare (?:nel|in) frigorifero|conservare in frigo\b|conservare (?:tra|da) \+?[0-4]\s*°?c? (?:e|a) \+?[4-8]\s*°",
    }
    hits = [k for k, pattern in signals.items() if re.search(pattern, unopened)]
    return hits[0] if len(hits) == 1 else "unknown"


def package(text):
    m = re.fullmatch(r"(?:(\d+)\s*[x×]\s*)?(\d+(?:[,.]\d+)?)\s*(g|kg|ml|cl|l)",
                     (text or "").strip().lower())
    if not m:
        return None, None
    unit, factor = UNITS[m[3]]
    return unit, int(m[1] or 1) * float(m[2].replace(",", ".")) * factor or None


def title_weight(name):
    # A single trailing quantity or a complete multipack, never a price per kg.
    match = re.search(r"(?:^|\s)((?:\d+\s*[x×]\s*)?\d+(?:[,.]\d+)?\s*(?:kg|g|ml|cl|l))\s*$",
                      name or "", re.I)
    return match[1] if match else None


def unheaded_macro_bounds(table, data):
    bounds = {}
    for kind in ("protein", "carbs", "fat"):
        cells = [row[1] for row in table if label_kind(row[0]) == kind]
        if len(cells) != 1 or data[kind] is not None or not isinstance(cells[0], str):
            continue
        unit = "g?" if any(label_kind(r[0]) == kind and re.search(r"\(g\)$", r[0], re.I)
                           for r in table) else "g"
        match = re.fullmatch(rf"\s*<\s*({NUMBER})\s*{unit}\s*", cells[0], re.I)
        if match:
            bound = float(match[1].replace(",", "."))
            if 0 < bound <= 0.5:
                bounds[kind] = bound
    return bounds


def explicit_energies(table):
    energies = {}
    for label, cell in table:
        if label_kind(label) != "energy":
            continue
        match = re.fullmatch(rf"\s*({NUMBER})\s*(kj|kcal)\s*", cell or "", re.I)
        label_unit = re.search(r"\b(kj|kcal)\b", label, re.I)
        if not match or not label_unit:
            return None
        unit = match[2].lower()
        if unit != label_unit[1].lower() or unit in energies:
            return None
        energies[unit] = float(match[1].replace(",", "."))
    if set(energies) != {"kj", "kcal"}:
        return None
    return energies["kj"], energies["kcal"]


def reversed_energy(table, data):
    """Recognize a transposition on an otherwise coherent label."""
    pair = explicit_energies(table)
    if not pair:
        return None
    kj, kcal = pair
    if not 0 < kj <= 900 or abs(kcal / kj - 4.184) > 0.08:
        return None
    for kind in ("protein", "carbs", "fat"):
        cells = [row[1] for row in table if label_kind(row[0]) == kind]
        if len(cells) != 1 or gram_value(cells[0]) is None:
            return None
    protein, carbs, fat = (data[kind] for kind in ("protein", "carbs", "fat"))
    if any(value is None for value in (protein, carbs, fat)):
        return None
    fiber = data["fiber"] or 0
    if protein + carbs + fat + fiber + (data["salt"] or 0) > 105:
        return None
    expected = 4 * (protein + carbs) + 9 * fat + 2 * fiber
    if abs(kj - expected) > max(10, expected * 0.08):
        return None
    return {"original_kj": kj, "original_kcal": kcal, "corrected_kcal": kj,
            "corrected_kj": kcal, "reason": "explicit_kj_kcal_transposition"}


def table_fields(table, weight):
    sold, size = package(weight)
    # Some exports have only pairs of nutrient and value, no heading.
    assumed = bool(table and all(isinstance(r, list) and len(r) == 2 for r in table)
                   and re.fullmatch(r"(?:energia|valore energetico)(?:\s*\(k(?:j|cal)\))?",
                                    str(table[0][0]).strip(), re.I)
                   and not re.search(r"porzion|dose|preparat|sgocciolat|\b100\s*(?:g|ml)\b",
                                     " ".join(str(r[0]) for r in table), re.I))
    original_table = table
    if assumed:
        table = [["", "100 g"], *table]
    data, unit, issue = nutrition(table, None if assumed else sold)
    if assumed or not unit:
        data.update(unit_inferred=True, estimated=True,
                    nutrition_note="Base di 100 g presunta." if assumed else "Unità predefinita g. Tabella da verificare.")
    # Bounds describe the panel. A volume-only pack is never converted to
    # grams, and it cannot corroborate an energy transposition.
    if assumed and issue in (None, "missing_macros") and all(
            all(isinstance(cell, str) or cell is None for cell in row) for row in original_table):
        bounds = unheaded_macro_bounds(original_table, data)
        if bounds:
            data["macro_upper_bounds"] = bounds
        if issue is None and sold != "ml":
            correction = reversed_energy(original_table, data)
            if correction:
                data["energy_correction"] = correction
                data["kcal"] = correction["corrected_kcal"]
                data["nutrition_note"] += " Unità kJ/kcal invertite sulla fonte, corrette con verifica dei macronutrienti."
    data.update(unit=unit or "g", nutrition_issue=issue,
                pack=size if sold == (unit or "g") and issue in (None, "missing_table", "missing_macros") else None)
    return data


def csv_panel(text):
    """Recognize exported placeholders and formatting, without discarding food words."""
    text = re.sub(r"</?(?:b|strong|em|i|p|br)\s*/?>", " ", text, flags=re.I).strip()
    if re.fullmatch(r"#N/A|ottimo prodotto|alimenti;(?:prodotti alimentari;)?(?:snack;noci|snack;frutta;frutta secca|salsa;olive)", text, re.I):
        return ""
    # Common double-encoded Italian accents, including the start of trace notices.
    for bad, good in (("Ã²", "ò"), ("Ã¨", "è"), ("Ã¬", "ì"), ("Â°", "°"),
                      ("Ã€", "À"), ("Â®", "®")):
        text = text.replace(bad, good)
    text = re.sub(r"\b([Pp][Uu])�(?= contenere)", r"\1ò", text)
    return re.sub(r"(?<=it)[Ã�](?=[:\s])", "à", text)


def csv_nutrition(row, table):
    """Keep contradictory retailer panels for review, with their original values."""
    data = table_fields(table, row["peso"])
    if data.get("nutrition_issue") or not data.get("unit_inferred"):
        return data
    panel = csv_panel(row["ingredienti"])
    salt = data["salt"]
    conflict = None
    if " / " in row["nome"] and "/" in row["descrizione"]:
        conflict = "Unica tabella per varianti diverse."
    elif not data.get("energy_correction"):
        pair = explicit_energies(table)
        if pair and abs(pair[0] / 4.184 - pair[1]) > max(20, pair[1] * 0.06):
            conflict = "Energia incoerente tra kJ e kcal."
    # Compare only flat, fully enumerated lists. Percentages nested in a
    # compound ingredient refer to the compound, not the finished food.
    if salt is not None and data["unit"] == "g" and not re.search(r"[();]", panel):
        pct = re.fullmatch(rf"[\w\s]+,\s*sale\s*({NUMBER})\s*%", panel, re.I)
        if pct and float(pct[1].replace(",", ".")) - salt > 2:
            conflict = "Sale dichiarato inferiore alla percentuale negli ingredienti."
        parts = re.split(r",\s+(?=[^\d])", panel.strip())
        if len(parts) >= 2 and parts[-1].lower() == "sale":
            percentages = [re.fullmatch(rf"[\w\s*]+?\s+({NUMBER})\s*%", p) for p in parts[:-1]]
            if all(percentages) and sum(float(m[1].replace(",", ".")) for m in percentages) + salt > 105:
                conflict = "Sale e percentuali degli ingredienti incompatibili."
    if conflict:
        data.update(nutrition_issue="ambiguous", nutrition_note=data["nutrition_note"] + " " + conflict)
    return data


def csv_rows(path, key):
    with path.open(encoding="utf-8-sig", newline="") as src:
        for r in csv.DictReader(src):
            if r["negozio"] != key:
                raise ValueError(f"Fonte CSV diversa da {key}")
            table = json.loads(r["tabella"] or "[]")
            price = re.fullmatch(r"(\d+(?:[.,]\d+)?)\s*€", r["prezzo"].strip())
            yield dict(external_id=r["codice"], source=r["url"], barcode=r["ean"].strip() or None,
                       name=r["nome"], brand=r["marca"], ingredients=csv_panel(r["ingredienti"]),
                       allergens=r["allergeni"], description=r["descrizione"],
                       vegan_statement=("Adatto ai vegani" if "Vegano" in
                                        [x.strip() for x in r.get("dichiarazione", "").split(",")] else None),
                       category=" / ".join(json.loads(r["categorie"] or "[]")),
                       quantity=r["peso"], last_seen=r["rilevato"],
                       offers=[dict(price=price[1].replace(",", "."), currency="EUR",
                                    geographic_context=r["zona"], observed_at=r["rilevato"],
                                    promotion=r["offerta"])] if price else [],
                       **csv_nutrition(r, table))


def esselunga_label(item, description):
    """Read only structured sections. Preserve order and repeated headings."""
    sections = [line.split(" — ", 1) for line in (description or "").splitlines() if " — " in line]
    panels = [text.strip() for key, text in sections if re.fullmatch(r"Ingredienti(?:\s+.+)?", key, re.I)]
    if panels:
        # A trace notice in one flavour must end before the next ingredient list.
        # Keep the original text, including allergens, for every component.
        if not all(panels):
            item["ingredients_checked"] = False
        parts = [item["ingredients"], *panels]
        item["ingredients"] = "; ".join(dict.fromkeys(filter(None, parts)))
        item["ingredients_source"] = item["source"]

    claims = [value.strip().casefold() for key, text in sections if key == "Stile di vita"
              for value in re.split("[,;]", text)]
    if any(value in ("idoneo ai vegani", "adatto ai vegani", "vegano") for value in claims):
        if not any(re.search(r"\bnon\b.*\bvegan", value) for value in claims):
            item["vegan_statement"] = "Adatto ai vegani"
    # A vegan claim can also appear on a supplement or wine. Keep the
    # explicit product type separate from the dietary statement.
    for key, value in sections:
        if key == "Informazioni" and re.search(r"^(?:.{0,65}\bè (?:un )?)?integratore alimentare\b", value, re.I):
            item["category"] = "Integratore alimentare"
        if key == "Provenienza" and re.search(r"calice vino (?:rosso|bianco|rosato)(?=\b|temperatura)", value, re.I):
            item["category"] = "Bevande / Vini"
    return dict(sections)


def esselunga_photo(code, url):
    # A real public listing asset is a last-resort reference, never a made-up slug.
    photo = source_url(url)
    if photo and re.fullmatch(r"https://images\.services\.esselunga\.it/html/img_prodotti/esselunga/"
                              r"(?:big|medium|small)/" + re.escape(str(code)) + r"\.jpg", photo):
        return photo


def esselunga(db):
    menus = defaultdict(list)
    for ref, menu in db.execute("SELECT product_id, menu FROM product_menus ORDER BY product_id, menu"):
        menus[ref].append(menu)
    prices = defaultdict(list)
    for price in db.execute("""SELECT product_id, price, previous_price, unit_price, promotion,
            currency, collection_date, geographic_context, list_price, list_unit_price, price_unit
            FROM prices ORDER BY product_id, collection_date, id"""):
        prices[price["product_id"]].append({k: price[k] for k in price.keys() if k != "product_id"})
    for r in db.execute("""SELECT p.*, d.checked_at, d.out_of_stock FROM products p
            LEFT JOIN product_details d USING(product_id) ORDER BY p.product_id"""):
        ref = r["product_id"]
        item = record(r, menus[ref])
        if not item["source"] and "image_url" in r.keys():
            photo = esselunga_photo(ref, r["image_url"])
            if photo:
                item.update(source=photo, label_photo=photo)
        info = esselunga_label(item, r["description"])
        if not item["unit"] and item["nutrition_issue"] == "missing_table":
            item.update(table_fields([], None))
        offers = prices[ref]
        if r["out_of_stock"] is not None:
            offers.append(dict(checked_at=r["checked_at"], out_of_stock=bool(r["out_of_stock"])))
        yield dict(item, sales_name=info.get("Denominazione di Vendita"),
                   storage_text=info.get("Conservazione", ""), offers=offers,
                   **{k: r[k] for k in ("first_seen", "last_seen", "variable_weight", "quantity", "unit_of_measure")})


def cards(db, key):
    tig = key == "tigros"
    sql = ("SELECT url, prodotto_json, letto_utc, NULL FROM schede WHERE errore IS NULL AND prodotto_json IS NOT NULL"
           if tig else "SELECT url, scheda, acquisita_utc, codice FROM schede WHERE stato='ok' AND scheda IS NOT NULL")
    for url, payload, date, code in db.execute(sql + " ORDER BY url"):
        r = json.loads(payload)
        if tig:
            fields = tigros_fields(r)
            tables, ingredients, allergens, instructions = tigros_label(fields)
            weight = fields.get("description_3_tigros")
            item = dict(external_id=str(r["productId"]), barcode=r.get("barcode"), name=r.get("name"),
                        sales_name=clean(fields.get("sale_description")), brand=r.get("shortDescr"),
                        category=" / ".join(b["name"] for b in r.get("breadCrumbs") or [] if b.get("name")))
            if urlsplit(url).path != r.get("itemUrl"):
                raise ValueError("URL Tigros incoerente")
        else:
            tables, ingredients, allergens, instructions = carrefour(r)
            weight = title_weight(r.get("nome"))
            if r.get("ean") and r["ean"] != str(code):
                raise ValueError("EAN Carrefour incoerente")
            item = dict(external_id=str(code), barcode=r.get("ean"), name=r.get("nome"),
                        sales_name=r.get("denominazione"), brand=r.get("marca"),
                        category=" / ".join(r.get("categorie") or []))
            if any(s.get("parziale") and "ingredient" in s["titolo"].lower() for s in r["sezioni"]):
                item["ingredients_checked"] = False
        if tig:
            photo = source_url(r.get("mediaURL"))
            if photo and photo.startswith("https://www.tigros.it/photo2/"):
                item["label_photo"] = photo
        else:
            claims = r.get("dichiarazioni") or []
            if "Adatto ai vegani" in claims:
                item["vegan_statement"] = "Adatto ai vegani"
        data = table_fields(tables[0] if len(tables) == 1 else [], weight)
        if len(tables) > 1:
            data["nutrition_issue"] = "ambiguous"
        yield dict(item, source=url, ingredients=ingredients, allergens=allergens, quantity=weight,
                   last_seen=date, storage_text=instructions, **data)


def read(path, key):
    if key in ("fresh", "eurospin"):
        yield from csv_rows(path, key)
        return
    with closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)) as db:
        db.row_factory = sqlite3.Row
        db.execute("PRAGMA query_only=ON")
        db.execute("BEGIN")
        yield from (esselunga(db) if key == "esselunga" else cards(db, key))


def rows(path, key):
    store, _, host = SOURCES[key]
    for item in read(path, key):
        link = source_url(item["source"])
        photo = key == "esselunga" and link and link == esselunga_photo(item["external_id"], item.get("label_photo"))
        if link and not photo and (urlsplit(link).netloc != host or not link.startswith("https://")):
            raise ValueError(f"URL non valido per {store}, riferimento {item['external_id']}")
        item.update(dataset=key, store=store, source=link, nutrition_source=link,
                    storage=storage(item.get("storage_text")))
        if item.get("unit") and not item.get("nutrition_issue") and not item.get("unit_inferred"):
            item["nutrition_basis"] = "100" + item["unit"]
        if item["storage"] != "unknown" and link:
            item.update(storage_source=link, storage_estimated=False)
        elif not item.get("storage_text") and re.search(
                r"\bsurgelat[oaie]\b", " ".join(item.get(k) or "" for k in ("category", "sales_name", "name")), re.I):
            item.update(storage="frozen", storage_source="retail_category_or_name", storage_estimated=True)
        yield item


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("output", type=Path)
    cli.add_argument("--only", choices=SOURCES, action="append")
    for key, (_, path, _) in SOURCES.items():
        cli.add_argument("--" + key, type=Path, default=Path.home() / path)
    args = cli.parse_args()
    with args.output.open("x", encoding="utf-8") as out:
        for key in dict.fromkeys(args.only or SOURCES):
            counts = Counter()
            for item in rows(getattr(args, key).expanduser(), key):
                counts[item["nutrition_issue"] or "parsed"] += 1
                print(json.dumps(item, ensure_ascii=False, allow_nan=False), file=out)
            print(key, sum(counts.values()), dict(counts), file=sys.stderr)


if __name__ == "__main__":
    main()
