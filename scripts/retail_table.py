"""Read explicit nutrition columns and packaged quantities without assuming serving sizes."""
from collections import defaultdict
import json
import math
import re
import unicodedata
from urllib.parse import urlsplit, urlunsplit


NUTRIENTS = ("kcal", "protein", "carbs", "fat", "fiber", "salt", "sugars", "saturated")
MACROS = ("kcal", "protein", "carbs", "fat")
NUMBER = r"\d+(?:[.,]\d+)?"
BASIS = re.compile(r"(?<![\d.,])100\s*(ml|millilitri|g|gr|grammi)(?![a-z0-9])", re.I)
REVERSED_BASIS = re.compile(r"\b(ml|millilitri|g|gr|grammi)\s+100(?![\d.,])", re.I)
REFERENCE = re.compile(r"%|\b(?:vnr|nrv|gda|ar|ri|nvr)\b", re.I)
PREPARED = re.compile(
    r"\b(?:preparat\w*|cott\w*|fritt\w*|diluit\w*|reidrat\w*|ricostituit\w*|sciolt\w*)\b"
    r"|\bdopo (?:la )?(?:cottura|preparazione)\b|\b(?:infuso|tisana|tè|te)\b.*\bpront\w*\b",
    re.I,
)
LIMIT = re.compile(r"[<>≤≥~≈]|\b(?:tracce|trace|inferiore|superiore|meno di|più di|circa)\b", re.I)
UNITS = {"g": ("g", 1), "kg": ("g", 1000), "mg": ("g", 0.001),
         "ml": ("ml", 1), "cl": ("ml", 10), "l": ("ml", 1000)}


def clean_text(value):
    if not isinstance(value, str):
        return ""
    return " ".join(value.split())


def ingredient_panel(value):
    if isinstance(value, str) and value.lstrip().startswith(("[", "{")):
        try:
            value = json.loads(value)
        except json.JSONDecodeError:
            return "", False
    if isinstance(value, list):
        if not all(isinstance(item, str) for item in value):
            return "", False
        return ", ".join(filter(None, map(clean_text, value))), True
    if value is not None and not isinstance(value, str):
        return "", False
    return clean_text(value), True


def allergen_panel(value):
    decoded = value
    if isinstance(value, str) and value.lstrip().startswith(("[", "{")):
        try:
            decoded = json.loads(value)
        except json.JSONDecodeError:
            return clean_text(value)
    if isinstance(decoded, dict):
        clauses = []
        for key, items in decoded.items():
            panel, checked = ingredient_panel(items)
            if checked and clean_text(key) and panel:
                clauses.append(f"{clean_text(key)}: {panel}")
            elif not checked:
                return clean_text(value)
        return "; ".join(clauses)
    panel, checked = ingredient_panel(decoded)
    return panel if checked else clean_text(value)


def source_url(value):
    try:
        parts = urlsplit(clean_text(value))
        if parts.scheme not in ("http", "https") or not parts.hostname:
            return None
        if parts.username is not None or parts.password is not None:
            return None
        return urlunsplit((parts.scheme, parts.netloc, parts.path, "", ""))
    except ValueError:
        return None


def numeric(value):
    if isinstance(value, bool):
        return None
    if isinstance(value, (float, int)):
        return value if math.isfinite(value) and value >= 0 else None
    if isinstance(value, str) and re.fullmatch(NUMBER, value.strip()):
        result = float(value.strip().replace(",", "."))
        return result if math.isfinite(result) else None
    return None


def package_unit(row):
    return UNITS.get(clean_text(row["unit_of_measure"]).lower(), (None, None))[0]


def pack_size(row, unit, issue):
    if unit is None or row["variable_weight"] != 0:
        return None
    if issue in ("prepared_basis", "drained_basis", "unknown_basis", "ambiguous"):
        return None
    declared_unit, factor = UNITS.get(clean_text(row["unit_of_measure"]).lower(), (None, None))
    quantity = numeric(row["quantity"])
    if declared_unit == unit and quantity is not None and quantity > 0:
        return quantity * factor
    return None


def label_kind(label):
    label = unicodedata.normalize("NFKD", clean_text(label).casefold())
    label = "".join(char for char in label if not unicodedata.combining(char)).strip(" -:;•*.¿?")
    label = re.sub(r"[, ]+di cui$", "", label)
    label = re.sub(r"^di cui\s*:?\s*", "", label)
    label = re.sub(r"\s*\((?:g|mg|kcal|kj)\)$", "", label)
    if re.fullmatch(r"(?:energia|energie|energla|energy|calorie|valore energetico|valori energetico|valori energetici|valor energetico|valore energ|val\. ener|val\. energetico|vaolre energetico|energia o valore energetico)(?:\s*(?:in )?\(?(?:kcal|kj)(?:/kcal)?\)?)?", label):
        return "energy"
    return {
        "proteine": "protein",
        "protiene": "protein",
        "protein": "protein",
        "carboidrati": "carbs",
        "carboidrato": "carbs",
        "carboidrati totali": "carbs",
        "carboidrati tot": "carbs",
        "carboidtrati": "carbs",
        "carbohydrates": "carbs",
        "grassi": "fat",
        "grass": "fat",
        "grasasi": "fat",
        "grassi tot": "fat",
        "grassi totali": "fat",
        "lipidi": "fat",
        "fibre": "fiber",
        "fibra": "fiber",
        "fibre alimentari": "fiber",
        "fibra alimentare": "fiber",
        "sale": "salt",
        "zuccheri": "sugars",
        "acidi grassi saturi": "saturated",
        "grassi saturi": "saturated",
        "saturi": "saturated",
    }.get(label)


def gram_value(cell):
    value = clean_text(cell)
    if LIMIT.search(value):
        return None
    # The standard nutrition rows for these nutrients are grams; some labels
    # omit the suffix. An explicit milligram value is converted to grams.
    match = re.fullmatch(rf"({NUMBER})\s*(mg|g|gr)?\s*\**", value, re.I)
    if match is None:
        return None
    number = numeric(match[1])
    if number is None:
        return None
    return number / 1000 if (match[2] or "").lower() == "mg" else number


def energy_values(cell, label):
    value = clean_text(cell)
    if LIMIT.search(value):
        return []
    matches = re.findall(rf"(?<![\d.,])({NUMBER})\s*(kcal|kj)\b", value, re.I)
    if not matches:
        match = re.search(r"\b(kcal|kj)\b", label, re.I)
        if match and numeric(value) is not None:
            matches = [(value, match[1])]
    return [(kind.lower(), numeric(number)) for number, kind in matches if numeric(number) is not None]


def header_columns(header):
    columns = []
    for index, cell in enumerate(header[1:], 1):
        text = clean_text(cell)
        if REFERENCE.search(text):
            continue
        matches = BASIS.findall(text) or REVERSED_BASIS.findall(text)
        if len(matches) != 1 or re.search(r"\b(?:dose|pezzo|biscotto)\b.*100|\bporzione\b(?!\s+100\s*(?:g|ml)\b).*100", text, re.I):
            continue
        unit = "ml" if matches[0].lower() in ("ml", "millilitri") else "g"
        checked = re.sub(r"\bnon\s+preparat\w*\b", "", text, flags=re.I)
        if re.search(r"\bsgocciolat\w*\b", text, re.I):
            issue = "drained_basis"
        elif PREPARED.search(checked):
            issue = "prepared_basis"
        else:
            issue = None
        columns.append((index, unit, issue))
    return columns


def select_column(header, sold_unit):
    columns = header_columns(header)
    if not columns:
        return None, None, "unknown_basis"
    ready = [column for column in columns if column[2] is None]
    candidates = ready or columns
    # Two explicitly declared bases can be offered for ice cream, for example.
    # The pack unit decides only when it selects a unique column.
    if len(candidates) > 1:
        matching = [column for column in candidates if column[1] == sold_unit]
        if len(matching) != 1:
            return None, None, "ambiguous"
        candidates = matching
    index, unit, issue = candidates[0]
    # A mass-sold product labelled per volume often describes its reconstitution.
    # Preserve the table but do not assume equivalence to the pack weight.
    if issue is None and unit != sold_unit and sold_unit is not None:
        issue = "ambiguous"
    return index, unit, issue


def nutrition(raw, sold_unit):
    result = dict.fromkeys(NUTRIENTS)
    if raw is None or raw == "":
        return result, None, "missing_table"
    try:
        table = json.loads(raw) if isinstance(raw, str) else raw
    except json.JSONDecodeError:
        return result, None, "ambiguous"
    if not table:
        return result, None, "missing_table"
    if not isinstance(table, list) or not all(isinstance(row, list) and row for row in table):
        return result, None, "ambiguous"
    if any(not isinstance(cell, str) and cell is not None for row in table for cell in row):
        return result, None, "ambiguous"
    # Multi-flavour packs sometimes contain multiple independent label tables.
    # Never merge rows from different tables into a synthetic product.
    if any(header_columns(row) and re.search(r"informazioni nutrizionali|dichiarazione nutrizionale", clean_text(row[0]), re.I)
           for row in table[1:]):
        return result, None, "ambiguous"
    header = table[0]
    if not header_columns(header) and len(header) == 2 and clean_text(header[1]).casefold() in ("dichiarazione nutrizionale", "valori medi"):
        footnotes = [clean_text(row[0]).lstrip("* ") for row in table[1:] if all(not clean_text(cell) for cell in row[1:])]
        explicit = [note for note in footnotes if re.fullmatch(r"valori medi nutrizionali per 100\s*(?:g|ml)", note, re.I)]
        if len(explicit) == 1:
            header = [header[0], explicit[0]]
    index, unit, issue = select_column(header, sold_unit)
    if index is None:
        return result, unit, issue

    values = defaultdict(list)
    energy = defaultdict(list)
    previous_energy = False
    for row in table[1:]:
        label = clean_text(row[0])
        cell = row[index] if index < len(row) else ""
        kind = label_kind(label)
        if kind == "energy" or (not label and previous_energy):
            for energy_unit, value in energy_values(cell, label):
                energy[energy_unit].append(value)
            previous_energy = True
            continue
        previous_energy = False
        if kind in NUTRIENTS:
            value = gram_value(cell)
            if value is not None:
                values[kind].append(value)

    conflict = False
    for kind, amounts in values.items():
        if len(set(amounts)) == 1:
            result[kind] = amounts[0]
        else:
            conflict = True
    if len(set(energy["kcal"])) == 1:
        result["kcal"] = energy["kcal"][0]
    elif len(set(energy["kcal"])) > 1:
        conflict = True
    elif len(set(energy["kj"])) == 1:
        # Energy unit conversion, not an estimate from the macronutrients.
        result["kcal"] = round(energy["kj"][0] / 4.184, 2)
    elif len(set(energy["kj"])) > 1:
        conflict = True

    for component, total in (("saturated", "fat"), ("sugars", "carbs")):
        if result[component] is not None and result[total] is not None:
            if result[component] > result[total] + 0.5:
                conflict = True
    if issue is None:
        if conflict:
            issue = "ambiguous"
        elif any(result[key] is None for key in MACROS):
            issue = "missing_macros"
    return result, unit, issue


def record(row, menus):
    values, unit, issue = nutrition(row["nutrition"], package_unit(row))
    categories = list(dict.fromkeys(filter(None, (clean_text(row["category"]), clean_text(row["subcategory"])))))
    ingredients, checked = ingredient_panel(row["ingredients"])
    return {
        "external_id": str(row["product_id"]),
        "source": source_url(row["product_url"]),
        "barcode": clean_text(row["ean"]) or None,
        "name": clean_text(row["name"]),
        "brand": clean_text(row["brand"]),
        "ingredients": ingredients,
        **({"ingredients_checked": False} if not checked else {}),
        "category": " / ".join(categories),
        "menus": list(menus),
        "allergens": allergen_panel(row["allergens"]),
        "unit": unit,
        "pack": pack_size(row, unit, issue),
        **values,
        "nutrition_issue": issue,
    }
