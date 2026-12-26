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
import statistics
import subprocess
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
DETAIL_FIELDS = ("saturi", "zuccheri", "fibre", "sale")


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


def photo_refs(code, images, language, include_raw=False):
    refs = []
    for image in images or []:
        key = image["key"]
        if not key:
            continue
        is_nutr = bool(re.fullmatch(r"nutrition(?:_[a-z]{2,3})?", key))
        if not is_nutr and not (include_raw and (key.isdigit() or key.startswith(("ingredients", "packaging")))):
            continue
        revision = image.get("rev")
        sizes = image.get("sizes") or {}
        size = next((s for s in ("full", "400", "200", "100") if sizes.get(s)), None)
        if size is None:
            continue
        if is_nutr or not key.isdigit():
            if not revision:
                continue
            filename = f"{key}.{revision}.{size}.jpg"
            raw_id = image.get("imgid")
        else:
            filename = f"{key}.{size}.jpg" if size != "full" else f"{key}.jpg"
            raw_id = int(key)
        refs.append(dict(image=filename, url=image_url(code, filename), key=key,
                         revision=revision or 0, size=size, dimensions=sizes[size], raw_id=raw_id))
    return sorted(refs, key=lambda x: (
        not x["key"].startswith("nutrition"),
        x["key"] != "nutrition_it",
        x["key"] != f"nutrition_{language}",
        not x["key"].startswith("ingredients"),
        x["key"],
        -(x["revision"] or 0),
    ))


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


def classify_record(product, request, include_raw=False):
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
    photos = photo_refs(product["code"], product["images"], product["lang"], include_raw=include_raw)
    return dict(ean=product["code"], nome=next(iter(texts(product["product_name"], product["lang"])), request.get("nome")),
                marca=clean(product["brands"]), formato=product["quantity"],
                revisione=product["rev"], ultima_modifica=product["last_modified_t"],
                dati=values, avvisi=warnings, foto=photos,
                stato=("foto" if photos else "senza_foto") if warnings else "tabella_completa")


def scan(parquet, requests, include_raw=False):
    import duckdb

    valid = sorted(code for code in requests if valid_code(code))
    products = {}
    img_expr = "images" if include_raw else "list_filter(images, i -> starts_with(i.key, 'nutrition')) AS images"
    if valid:
        with duckdb.connect(config={"threads": 4, "memory_limit": "2GB"}) as db:
            db.execute("SET enable_progress_bar=false")
            db.read_parquet(str(parquet), file_row_number=True).create_view("off_products")
            result = db.execute(f"""
                SELECT code, lang, product_name, brands, quantity, rev, last_modified_t,
                       no_nutrition_data, nutriments, data_quality_errors_tags,
                       {img_expr}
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
                    products[p["code"]] = classify_record(p, requests[p["code"]], include_raw=include_raw)
    for code, request in requests.items():
        products.setdefault(code, dict(ean=code, nome=request.get("nome"),
                                       stato="assente" if valid_code(code) else "codice_non_valido",
                                       dati=dict.fromkeys(FIELDS), foto=[]))
    return dict(archivio=parquet.name, prodotti=[products[c] for c in sorted(products)])


# Rows are grouped by their vertical position even if OCR found the words
# and numbers as separate observations. Keep the original OCR for review.
def box_rows(lines):
    rows = []
    for line in sorted(lines, key=lambda box: box["y"]):
        if rows and abs(rows[-1][0]["y"] - line["y"]) <= min(rows[-1][0]["height"], line["height"]) * .60:
            rows[-1].append(line)
        else:
            rows.append([line])
    return [sorted(row, key=lambda box: box["x"]) for row in rows]


def text_rows(lines):
    return [" ".join(box["text"] for box in row) for row in box_rows(lines)]


def norm_unit(u):
    u = u.lower()
    return "g" if u.startswith("g") else "ml"


BASE = re.compile(
    r"(?:\b(?:p[eê]r|pour|pro|par|por|for|je|na|di|a|riferit[oi]\s+a)\s*[:.•-]?\s*|[øØ0Đ/]\s*/?\s*)100\s*(ml|gr?)\b",
    re.I,
)
ANY_100 = re.compile(r"(?:^|[\s/:•øØ0Đ(])100\s*(ml|gr?)\b", re.I)
NET_WEIGHT = re.compile(r"\b(?:peso|netto|poids|net\s+weight|confezione|formato|lotto|raccolta)\b", re.I)
NUTR_HEAD = re.compile(r"nutri[zt]ion|nutrition|n[aä]hrwert|nutritiv|hran[ij]l?v|valori\s+medi|medi\s+p[eê]r|dichiarazione", re.I)
PORTION_HEAD = re.compile(
    r"\b(?:porzion\w*|poczuie|portion|serving|per\s+(?:piadina|pezzo|biscotto|\d*\s*cracker|fetta)|"
    r"una\s+porzione|(?!100\s*(?:ml|gr?)\b)\d{1,3}(?:[.,]\d+)?\s*(?:ml|gr?)\*{0,2})\b",
    re.I,
)
PREPARED_HEAD = re.compile(
    r"\b(?:brodo\s+pronto|prodotto\s+preparato|prodotto\s+ricostituito|as\s+prepared|zubereitet|pr[eé]par[eé])\b",
    re.I,
)
DRAINED_HEAD = re.compile(r"\b(?:sgocciolat\w*|spocibat|drained|edibil\w*|parte\s+edibile)\b", re.I)
REF_INTAKE = re.compile(
    r"\(?\s*8400\s*k\s*[jJ/)1]\s*[/,-]?\s*2000\s*kcal\s*\)?|assunzioni\s+di\s+riferimento.*2000\s*kcal|reference\s+intake.*2000\s*kcal",
    re.I,
)
PERCENT = re.compile(r"[<>≤≥]?\s*\d+(?:[.,]\d+)?\s*%")

NUM = r"(?<![\w.,])([<>≤≥]?\s*\d+(?:[.,]\d+)?)\s*"
GRAM = re.compile(NUM + r"gr?\b|\bgr?\s+([<>≤≥]?\s*\d+(?:[.,]\d+)?)(?![\w.,])", re.I)
KCAL = re.compile(NUM + r"k\s*cal\b|\bk\s*cal\s+([<>≤≥]?\s*\d+(?:[.,]\d+)?)(?![\w.,])", re.I)
KJ = re.compile(
    r"(?<![\w.,])([1-3][.]\d{3}|\d+(?:[.,]\d+)?)\s*k\s*[jJ]\b|\bk\s*[jJ]\s+(\d+(?:[.,]\d+)?)(?![\w.,])",
    re.I,
)
BARE_NUM = re.compile(r"^\s*([<>≤≥]?\s*\d+(?:[.,]\d+)?)\s*$")
ENERGY_LABEL = re.compile(r"\b(?:energi[aej]\w*|wenergia|energa|energy|brennwert|valore?\s+energet\w*)\b", re.I)
LABELS = {
    "proteine": re.compile(r"\b(?:protein[es]?|prot[eé]ines?|eiwei[ßs]+|eiveiss|prote[ií]nas|[fp][uü]teine|b[ií]lkoviny)\b", re.I),
    "carboidrati": re.compile(r"\b(?:carboidr\w{2,6}|carbohydrates?|glucides?|kohlenhydrate|hidratos\s+de\s+carbono|sachari\w*)\b", re.I),
    "grassi": re.compile(r"\b(?:grass[i*]|grasi|fat|lipides|mati[eè]res\s+grasses|fett|grasas|gr[aă]simi|ma[sš][cč]obe|masti)\b", re.I),
}
SUB_CLAUSE = re.compile(r"\b(?:di\s+cui|of\s+which|dont|davon|de\s+los\s+cuales|din\s+care|z\s+toho|od\s+kojih)\b", re.I)
SUB = re.compile(
    r"\b(?:di\s+cui|of\s+which|dont|davon|de\s+los\s+cuales|din\s+care|acidi\s+grassi|fatty\s+acids|"
    r"satur\w*|ges[aä]ttigt\w*|zuccher\w*|sugars?|sucres?|zucker|zaharuri|monoinsatur\w*|polinsatur\w*)\b",
    re.I,
)
DETAIL_LABELS = {
    "saturi": re.compile(r"\b(?:satur\w*|ges[aä]ttigt\w*)\b", re.I),
    "zuccheri": re.compile(r"\b(?:zuccher\w*|sugars?|sucres?|zucker|zaharuri)\b", re.I),
    "fibre": re.compile(r"\b(?:fibr[ea]s?|ballaststoffe)\b", re.I),
    "sale": re.compile(r"\b(?:sale|salt|sel|salz|sal|sare|s[uů]l)\b", re.I),
}


def find_tokens(regex, text):
    clean = PERCENT.sub(" ", REF_INTAKE.sub(" ", text))
    out = []
    for m in regex.finditer(clean):
        tok = next((g.strip() for g in m.groups() if g is not None), None)
        if tok:
            out.append(tok)
    return out


def parse_kj_token(tok):
    tok = tok.strip()
    if tok.startswith(("<", ">", "≤", "≥")):
        return None
    if re.fullmatch(r"[1-3][.]\d{3}", tok):
        return float(tok.replace(".", ""))
    return number(tok)


def exact(tokens, is_kj=False):
    if len(tokens) != 1:
        return None
    tok = tokens[0].strip()
    if tok.startswith(("<", ">", "≤", "≥")):
        return None
    return parse_kj_token(tok) if is_kj else number(tok)


def limit_token(tokens):
    if len(tokens) == 1 and tokens[0].strip().startswith(("<", ">", "≤", "≥")):
        return re.sub(r"\s+", " ", tokens[0].strip())
    return None


def center_x(box):
    return box["x"] + box["width"] * 0.5


def detect_column_bounds(lines, grouped_rows):
    """If the table has distinct 100g/ml and serving/portion columns, return (left_x, right_x, col100_cx)."""
    if not lines:
        return None
    header_100 = [
        b for b in lines
        if ANY_100.search(b["text"]) and not NET_WEIGHT.search(b["text"]) and not REF_INTAKE.search(b["text"])
    ]
    if not header_100:
        return None
    # Prefer the topmost 100g/ml box in the upper two-thirds of the table.
    b100 = min(header_100, key=lambda b: (b["y"] > 0.75, b["y"]))
    cx100 = center_x(b100)
    cy100 = b100["y"]
    nutrient_ys = [
        row[0]["y"]
        for row in grouped_rows
        if any(
            ENERGY_LABEL.search(b["text"])
            or any(rx.search(b["text"]) for rx in LABELS.values())
            or find_tokens(KCAL, b["text"])
            for b in row
        )
        and row[0]["y"] > cy100 + b100["height"] * 0.4
    ]
    first_nutr_y = min(nutrient_ys) if nutrient_ys else 1.0
    band_h = max(0.14, b100["height"] * 3.8)
    other_centers = []
    for row in grouped_rows:
        row_txt = " ".join(b["text"] for b in row)
        is_nutr_row = bool(
            ENERGY_LABEL.search(row_txt)
            or any(rx.search(row_txt) for rx in LABELS.values())
            or any(rx.search(row_txt) for rx in DETAIL_LABELS.values())
            or find_tokens(KCAL, row_txt)
        )
        if is_nutr_row:
            continue
        for b in row:
            if b is b100 or abs(b["y"] - cy100) > band_h or b["y"] >= first_nutr_y:
                continue
            txt = b["text"]
            if ANY_100.search(txt):
                continue
            if PORTION_HEAD.search(txt):
                cx = center_x(b)
                if abs(cx - cx100) >= 0.10:
                    other_centers.append(cx)
    # Also check rows with two distinct kcal boxes at different x positions.
    for row in grouped_rows:
        if any(REF_INTAKE.search(b["text"]) for b in row):
            continue
        kcal_boxes = [b for b in row if find_tokens(KCAL, b["text"])]
        if len(kcal_boxes) >= 2:
            cxs = [center_x(b) for b in kcal_boxes]
            nearest = min(cxs, key=lambda c: abs(c - cx100))
            if abs(nearest - cx100) <= 0.16:
                for c in cxs:
                    if abs(c - nearest) >= 0.10:
                        other_centers.append(c)
    if not other_centers:
        return None
    rights = [c for c in other_centers if c > cx100]
    lefts = [c for c in other_centers if c < cx100]
    right_bound = (cx100 + min(rights)) * 0.5 if rights else 1.01
    left_bound = (cx100 + max(lefts)) * 0.5 if lefts else -0.01
    return (left_bound, right_bound, cx100)


def filter_row_for_100(row, bounds):
    """Keep nutrient label boxes on the left plus value boxes falling strictly inside the 100g/ml column."""
    if bounds is None:
        return row, False
    left_bound, right_bound, _ = bounds
    kept = []
    ambiguous = False
    for b in row:
        txt = b["text"]
        cx = center_x(b)
        has_label = bool(
            ENERGY_LABEL.search(txt)
            or any(rx.search(txt) for rx in LABELS.values())
            or any(rx.search(txt) for rx in DETAIL_LABELS.values())
            or SUB.search(txt)
        )
        # A wide merged box crossing right_bound with multiple nutrient measurements stays unsplit so we don't guess.
        if (
            b["x"] < right_bound < b["x"] + b["width"]
            and (len(find_tokens(GRAM, txt)) >= 2 or len(find_tokens(KCAL, txt)) >= 2)
        ):
            kept.append(b)
            ambiguous = True
            continue
        if has_label and not (find_tokens(GRAM, txt) or find_tokens(KCAL, txt) or find_tokens(KJ, txt)):
            kept.append(b)
        elif left_bound <= cx <= right_bound:
            kept.append(b)
        elif has_label and cx < left_bound:
            kept.append(b)
    return kept, ambiguous


def segments_for_primary(row_text, label_regex):
    """Split semicolon prose lines and isolate the primary nutrient clause before 'di cui'."""
    out = []
    for part in row_text.split(";"):
        m_label = label_regex.search(part)
        if not m_label:
            continue
        m_sub = SUB_CLAUSE.search(part, m_label.end())
        clause = part[:m_sub.start()] if m_sub else part
        if SUB.search(clause):
            continue
        out.append(clause.strip())
    return out


def extract(lines):
    grouped = box_rows(lines)
    rows = [" ".join(box["text"] for box in row) for row in grouped]
    clean_rows = [REF_INTAKE.sub(" ", r) for r in rows]

    units = {norm_unit(m) for row in clean_rows for m in BASE.findall(row) if not NET_WEIGHT.search(row)}
    has_nutr_head = any(NUTR_HEAD.search(row) for row in clean_rows)
    if not units and has_nutr_head:
        for row in clean_rows:
            if NET_WEIGHT.search(row):
                continue
            for m in ANY_100.findall(row):
                units.add(norm_unit(m))

    warnings = []
    if len(units) != 1:
        warnings.append("Base per 100 g/ml non univoca")

    base_peso = None
    for idx, row in enumerate(clean_rows):
        if ANY_100.search(row) or BASE.search(row):
            window = " ".join(clean_rows[max(0, idx - 1): min(len(clean_rows), idx + 2)])
            if PREPARED_HEAD.search(window):
                warnings.append("Valori riferiti al prodotto preparato")
            if DRAINED_HEAD.search(window):
                base_peso = "drained"

    bounds = detect_column_bounds(lines, grouped)
    multi_col_header = any(
        (BASE.search(row) or ANY_100.search(row))
        and re.search(r"porzion|portion|per\s+(?:piadina|pezzo|biscotto|cracker)", row, re.I)
        for row in clean_rows
    )
    if multi_col_header and bounds is None:
        warnings.append("Più colonne o preparato: controllare la base dei singoli valori")

    col_rows = []
    for row in grouped:
        raw_txt = " ".join(b["text"] for b in row)
        if REF_INTAKE.search(raw_txt) and not ENERGY_LABEL.search(REF_INTAKE.sub(" ", raw_txt)):
            continue
        kept, amb = filter_row_for_100(row, bounds)
        if amb:
            warnings.append("Più colonne unite nella stessa osservazione OCR")
        col_rows.append((kept, REF_INTAKE.sub(" ", " ".join(b["text"] for b in kept))))

    values = dict.fromkeys(FIELDS)
    details = dict.fromkeys(DETAIL_FIELDS)
    limits = {}
    evidence = {}

    # Establish x-anchor of numeric cells in the 100g/ml column for bare numbers lacking 'g' (e.g. 'Carboidrati 51').
    val_xs = [
        b["x"]
        for kept, _ in col_rows
        for b in kept
        if (
            find_tokens(GRAM, b["text"])
            or find_tokens(KCAL, b["text"])
            or (bounds is not None and b["x"] > 0.25 and BARE_NUM.match(PERCENT.sub("", b["text"])))
        )
        and not any(rx.search(b["text"]) for rx in LABELS.values())
    ]
    median_val_x = statistics.median(val_xs) if len(val_xs) >= 3 else None

    # 1. Extract kcal
    kcal_candidates = []
    for _, rtxt in col_rows:
        hits = find_tokens(KCAL, rtxt)
        if hits:
            kcal_candidates.append((exact(hits), rtxt, hits))
    if len(kcal_candidates) == 1 and kcal_candidates[0][0] is not None:
        values["kcal"], evidence["kcal"], _ = kcal_candidates[0]
    elif len(kcal_candidates) > 1:
        # Prefer the row explicitly labelled Energia if unique.
        labelled = [c for c in kcal_candidates if ENERGY_LABEL.search(c[1])]
        if len(labelled) == 1 and labelled[0][0] is not None:
            values["kcal"], evidence["kcal"], _ = labelled[0]

    # 2. Extract primary macros (proteine, carboidrati, grassi)
    for field, regex in LABELS.items():
        candidates = []
        limit_hits = []
        for kept, rtxt in col_rows:
            clauses = segments_for_primary(rtxt, regex)
            for clause in clauses:
                hits = find_tokens(GRAM, clause)
                if not hits and bounds is not None and len(units) == 1 and median_val_x is not None:
                    # Check for a single bare number box aligned with the 100g/ml value column.
                    bare = [
                        m[1]
                        for b in kept
                        if (m := BARE_NUM.match(PERCENT.sub("", b["text"])))
                        and abs(b["x"] - median_val_x) <= 0.08
                    ]
                    if len(bare) == 1:
                        hits = bare
                if hits:
                    lim = limit_token(hits)
                    if lim:
                        limit_hits.append((lim, clause))
                    candidates.append((exact(hits), clause))
        if len(candidates) == 1 and candidates[0][0] is not None:
            values[field], evidence[field] = candidates[0]
        elif len(limit_hits) == 1 and not any(c[0] is not None for c in candidates):
            limits[field] = limit_hits[0][0]
            evidence[field] = limit_hits[0][1]

    # 3. Extract optional details (saturi, zuccheri, fibre, sale)
    for field, regex in DETAIL_LABELS.items():
        candidates = []
        limit_hits = []
        for kept, rtxt in col_rows:
            for part in rtxt.split(";"):
                if not regex.search(part):
                    continue
                if field == "sale" and re.search(r"salat\w*|salamoia", part, re.I):
                    continue
                # If 'Grassi ... di cui saturi ...' is on one line, take the part from the detail keyword onwards.
                m_det = regex.search(part)
                tail = part[m_det.start():]
                hits = find_tokens(GRAM, tail)
                if not hits and bounds is not None and len(units) == 1 and median_val_x is not None:
                    bare = [
                        m[1]
                        for b in kept
                        if (m := BARE_NUM.match(PERCENT.sub("", b["text"])))
                        and abs(b["x"] - median_val_x) <= 0.08
                    ]
                    if len(bare) == 1:
                        hits = bare
                if hits:
                    lim = limit_token(hits)
                    if lim:
                        limit_hits.append(lim)
                    candidates.append(exact(hits))
        if len(candidates) == 1 and candidates[0] is not None:
            details[field] = candidates[0]
        elif len(limit_hits) == 1 and not any(c is not None for c in candidates):
            limits[field] = limit_hits[0]

    # 4. Extract kJ and cross-check against kcal
    kj_tokens = [m for _, rtxt in col_rows for m in find_tokens(KJ, rtxt)]
    kj = exact(kj_tokens, is_kj=True)
    if kj is None and len(kj_tokens) > 1:
        labelled_kj = [m for _, rtxt in col_rows if ENERGY_LABEL.search(rtxt) for m in find_tokens(KJ, rtxt)]
        kj = exact(labelled_kj, is_kj=True)
    if kj is None and values["kcal"] is not None and bounds is not None:
        # Check for a bare integer on the Energia row in the 100g/ml column (e.g. 'Energia 1361' above '323 kcal').
        for kept, rtxt in col_rows:
            if ENERGY_LABEL.search(rtxt) and not find_tokens(KCAL, rtxt):
                bare_kj = [
                    number(m[1])
                    for b in kept
                    if (m := BARE_NUM.match(b["text"])) and number(m[1]) is not None
                ]
                if len(bare_kj) == 1:
                    kj = bare_kj[0]
                    break

    if kj is None or values["kcal"] is None or abs(kj - values["kcal"] * 4.184) > max(10, kj * .05):
        warnings.append("Verificare concordanza tra kJ e kcal")
    if limits:
        for k in FIELDS:
            if k in limits:
                warnings.append(f"Valore espresso come limite ({k}: {limits[k]})")
    warnings.extend(check(values))
    if any(line["confidence"] < .5 for line in lines
           if any(line["text"] in row for row in evidence.values())):
        warnings.append("OCR a bassa confidenza")

    warnings = list(dict.fromkeys(warnings))
    result = dict(
        base="100 " + next(iter(units)) if len(units) == 1 else None,
        dati=values,
        kj=kj,
        righe=evidence,
        avvisi=warnings,
        stato="proposta" if not warnings else "da_rivedere",
        testo=rows,
    )
    if any(v is not None for v in details.values()):
        result["dettagli"] = {k: v for k, v in details.items() if v is not None}
    if limits:
        result["limiti"] = limits
    if base_peso:
        result["base_peso"] = base_peso
    return result


def cached_image(code, ref, cache, offline=False, fetch=None, selected=False):
    valid_name = (
        r"(?:nutrition|ingredients|packaging)(?:_[a-z]{2,3})?\.\d+\.(?:full|400|200|100)\.jpg"
        r"|\d+(?:\.(?:400|200|100))?\.jpg"
    )
    if not valid_code(code) or not re.fullmatch(valid_name, ref["image"]):
        raise ValueError("Riferimento foto non valido")
    url = image_url(code, ref["image"])
    if url != ref["url"]:
        raise ValueError("Indirizzo foto discordante")
    path = cache / "images" / code / ref["image"]

    def present(p):
        if not p.is_file():
            return False
        with p.open("rb") as stream:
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


def ocr(path, cache, rotation=None):
    source = Path(__file__).with_name("nutrition_ocr.swift")
    version = hashlib.sha256(source.read_bytes()).hexdigest()[:16]
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    suffix = f"-{rotation}" if rotation else ""
    result = cache / "ocr" / version / (digest + suffix + ".json")
    if result.is_file():
        return json.loads(result.read_text()), True
    executable = cache / "bin" / ("nutrition-ocr-" + version)
    if not executable.exists():
        executable.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["swiftc", "-module-cache-path", str(cache / "swift-modules"),
                        str(source), "-o", str(executable)], check=True, timeout=120)
    cmd = [str(executable.resolve()), str(path.resolve())]
    if rotation:
        cmd.append(rotation)
    output = subprocess.run(cmd, check=True, capture_output=True, timeout=90)
    lines = json.loads(output.stdout)
    save_json(result, lines)
    return lines, False


def needs_rotation(parsed):
    if parsed["stato"] == "proposta":
        return False
    for row in parsed["testo"]:
        if ";" in row:
            continue
        matched = sum(1 for rx in LABELS.values() if rx.search(row))
        if matched >= 2:
            return True
    known = sum(1 for v in parsed["dati"].values() if v is not None)
    return known < 2 and any(NUTR_HEAD.search(r) or ENERGY_LABEL.search(r) for r in parsed["testo"])


def parse_score(parsed):
    known = sum(1 for v in parsed["dati"].values() if v is not None)
    return (
        parsed["stato"] == "proposta",
        known + len(parsed.get("limiti") or {}),
        known,
        parsed["base"] is not None,
        parsed["kj"] is not None,
    )


def recognize(path, cache):
    lines, hit = ocr(path, cache)
    best_parsed = extract(lines)
    best_lines = lines
    all_hit = hit
    if needs_rotation(best_parsed):
        best_key = parse_score(best_parsed)
        for turn in ("right", "left", "down"):
            rot_lines, rot_hit = ocr(path, cache, rotation=turn)
            all_hit = all_hit and rot_hit
            rot_parsed = extract(rot_lines)
            rot_parsed["rotazione"] = turn
            key = parse_score(rot_parsed)
            if key > best_key:
                best_key = key
                best_parsed = rot_parsed
                best_lines = rot_lines
                if best_parsed["stato"] == "proposta":
                    break
    return best_lines, best_parsed, all_hit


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
                lines, parsed, recognized = recognize(path, cache)
                row["cache_ocr"] = recognized
                row.update(parsed)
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
    index.add_argument("--tutte-le-foto", action="store_true",
                       help="Include anche foto non classificate come nutrition")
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
        manifest = scan(args.parquet, rows, include_raw=args.tutte_le_foto)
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
