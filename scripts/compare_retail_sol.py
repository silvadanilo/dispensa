#!/usr/bin/env python3
"""Compare the independent Eurospin Sol benchmark with stores-only imports."""

import argparse
import base64
import csv
import hashlib
import json
from collections import Counter
from pathlib import Path

from retail_table import energy_values, gram_value, label_kind

FIELDS = (
    "negozio", "zona", "codice", "url", "nome", "marca", "ean", "peso",
    "ingredienti", "allergeni", "dichiarazione", "descrizione", "categorie", "tabella",
)
MACROS = ("kcal", "protein", "carbs", "fat")
STORAGE = {"R": "fridge", "F": "frozen", "D": "pantry", "?": "unknown"}
USES = {"A": "automatic", "L": "manual", "P": "pending", "X": "excluded"}
COUNT = 699


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_jsonl(path):
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines()]


def write_jsonl(path, rows):
    with path.open("w", encoding="utf-8") as output:
        for row in rows:
            output.write(json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n")


def unique_index(rows, key):
    result = {}
    for row in rows:
        value = key(row)
        require(value not in result, f"Duplicate key: {value}")
        result[value] = row
    return result


def source_rows(path):
    with path.open(encoding="utf-8-sig", newline="") as file:
        rows = list(csv.DictReader(file))
    require(len(rows) == COUNT, f"Expected {COUNT} CSV rows, got {len(rows)}")
    unique_index(rows, lambda row: row["codice"])
    require(all(row["negozio"] == "eurospin" and row["codice"] for row in rows),
            "Expected Eurospin articles with nonempty codes")
    return rows


def fingerprint(row):
    panel = {field: row[field] for field in FIELDS}
    data = json.dumps(panel, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return hashlib.sha256(data.encode("utf-8")).hexdigest()


def identity(row, number):
    return {"row": number, "code": row["codice"], "name": row["nome"],
            "fingerprint": fingerprint(row)}


def validate_judgment(judgment):
    number = judgment["row"]
    verdict, table, use, storage = (judgment[key] for key in
                                    ("verdict", "table", "use", "storage"))
    require(verdict in ("V", "N", "U", "X") and table in ("C", "M", "P", "D")
            and use in USES and storage in STORAGE, f"Invalid judgment at row {number}")
    require((verdict == "V") == (use != "X") == (judgment["role"] != "-"),
            f"Inconsistent judgment at row {number}")
    require(bool(judgment["reason"].strip()), f"Missing reason at row {number}")


def build_benchmark(csv_path, judgments, output):
    sources = source_rows(csv_path)
    parsed = []
    for path in judgments:
        for line in path.read_text(encoding="utf-8").splitlines():
            number, verdict, table, use, storage, role, reason = line.split(maxsplit=6)
            judgment = dict(row=int(number), verdict=verdict, table=table, use=use,
                            storage=storage, role=role, reason=reason)
            validate_judgment(judgment)
            parsed.append(judgment)
    by_number = unique_index(parsed, lambda row: row["row"])
    require(set(by_number) == set(range(1, COUNT + 1)), "Incomplete judgment coverage")
    rows = []
    for number, source in enumerate(sources, 1):
        rows.append({**identity(source, number), **by_number[number],
                     "model": "GPT-6.2-Sol", "date": "2026-12-27"})
    write_jsonl(output, rows)


def article_id(code):
    data = json.dumps(["eurospin", code], separators=(",", ":")).encode("utf-8")
    return "public-ref-" + base64.urlsafe_b64encode(data).decode("ascii").rstrip("=")


def audit_key(card):
    return card.get("barcode") or card["id"]


def source_details(row):
    # Eurospin's original rows give values directly. Record availability only,
    # without imputing an empty value, a limit, or a missing energy unit.
    table = json.loads(row["tabella"] or "[]")
    require(isinstance(table, list), f"Invalid source table for {row['codice']}")
    present = dict.fromkeys(MACROS, False)
    for line in table:
        if not line:
            continue
        label, *cells = line
        kind = label_kind(label)
        if kind == "energy":
            present["kcal"] |= any(
                unit == "kcal" for cell in cells for unit, _ in energy_values(cell, label)
            )
        elif kind in MACROS:
            present[kind] |= any(gram_value(cell) is not None for cell in cells)
    availability = "M" if not table else "C" if all(present.values()) else "P"
    return {
        "ingredients_present": bool(row["ingredienti"].strip()),
        "table_present": bool(table),
        "table_rows": len(table),
        "macros_readable": present,
        "table_availability": availability,
    }


def importer_verdict(status):
    if status in ("retail", "pending", "updates", "known"):
        return "V"
    if status in ("animal", "off_animal"):
        return "N"
    if status in ("destination", "alcohol"):
        return "X"
    return "U"


def importer_table(card):
    if card is None:
        return None
    issue = card.get("nutrition_issue")
    if issue == "missing_table":
        return "M"
    if issue == "missing_macros":
        return "P"
    if issue:
        return "D"
    if all(card.get(key) is not None for key in MACROS):
        return "C"
    # Without an explicit issue, missing values indicate incomplete card data.
    return "P"


def card_details(entry, card):
    status = entry["status"]
    if status in ("retail", "pending", "updates"):
        require(card is not None, f"Missing card for {entry['id']} ({status})")
    classification = "excluded"
    if status == "pending":
        classification = "pending"
    elif status in ("retail", "updates", "known"):
        require(card is not None, f"Missing accepted card for {entry['id']}")
        classification = "automatic" if card.get("roles") and not card.get("manual_only") else "manual"
    table = importer_table(card)
    if status == "pending" and table == "C":
        # An apparently complete panel can fail Dispensa's consistency checks.
        table = "D"
    card_available = card is not None
    card = card or {}
    return {
        "id": entry["id"], "catalog_id": card.get("id"), "name": entry["name"], "status": status,
        "classification": classification, "roles": card.get("roles", []),
        "verdict": importer_verdict(status), "table": table, "card_available": card_available,
        "storage": card.get("storage"), "storage_estimated": card.get("storage_estimated"),
        "evidence": card.get("evidence"), "nutrition_issue": card.get("nutrition_issue"),
        "nutrition_note": card.get("nutrition_note"), "estimated": card.get("estimated"),
        "ingredients_present": bool((card.get("ingredients") or "").strip()) if card_available else None,
        "macros_present": {key: card.get(key) is not None if card_available else None for key in MACROS},
        "macros": {key: card.get(key) for key in MACROS},
        "unit": card.get("unit"), "unit_inferred": card.get("unit_inferred"),
        "barcode": card.get("barcode"), "storage_source": card.get("storage_source"),
        "macro_upper_bounds": card.get("macro_upper_bounds"), "energy_correction": card.get("energy_correction"),
        "pack": card.get("pack"), "sale_pack": card.get("sale_pack"), "weight_basis": card.get("weight_basis"),
        "nutrition_source": card.get("nutrition_source"), "retail_reference": card.get("retail_reference"),
    }


def read_import(directory, sources):
    audit = unique_index(read_jsonl(directory / "audit.jsonl"), lambda row: row["id"])
    cards = []
    for filename in ("retail.json", "pending.json", "updates.json"):
        cards.extend(json.loads((directory / filename).read_text(encoding="utf-8")))
    cards = unique_index(cards, audit_key)
    require(set(cards) <= set(audit), "Cards absent from import audit")
    primary = {article_id(row["codice"]): row["codice"] for row in sources}
    require(set(primary) <= set(audit), "Missing primary article decisions")
    variants = {code: [] for code in primary.values()}
    for key, entry in audit.items():
        if key in primary:
            continue
        card = cards.get(key)
        require(not key.startswith("public-ref-") and key.isdigit() and card,
                f"Unrecognized additional audit identity {key}")
        codes = card.get("article_codes", [])
        require(len(codes) == 1 and codes[0] in variants,
                f"Cannot associate barcode variant {key} to one article")
        variants[codes[0]].append(card_details(entry, card))
    return {code: {"primary": card_details(audit[key], cards.get(key)),
                   "variants": sorted(variants[code], key=lambda row: row["id"])}
            for key, code in primary.items()}


def matches(expected, actual):
    return None if actual is None else expected == actual


def outcome_counts(rows, field):
    counts = Counter(row[field] for row in rows)
    return {"matches": counts[True], "differs": counts[False],
            "unavailable": counts[None], "compared": counts[True] + counts[False]}


def cross_tab(pairs):
    return dict(Counter(f"{expected} -> {actual if actual is not None else 'unavailable'}"
                        for expected, actual in pairs))


def attach_meals(rows, meals_path):
    """Only accept new strict-store trials of the matching catalog ID and role."""
    by_id = unique_index(read_jsonl(meals_path), lambda row: row["id"])
    checked = passed = 0
    for row in rows:
        current = row["after"]
        for card in [current["primary"], *current["variants"]]:
            if card["classification"] != "automatic":
                continue
            key = card["catalog_id"]
            trial = by_id.get(key)
            require(trial and trial["strict_store"] == "Eurospin" and trial["eligible"]
                    and not trial["manual"] and not trial["reused"]
                    and trial["role"] in {role for role, _ in card["roles"]},
                    f"Missing or incompatible Eurospin trial for {key}")
            dish = trial["dish"]
            if dish is not None:
                require(dish["amount"] > 0 and dish["items"].get(key) == dish["amount"]
                        and dish["steps"] and dish["unit"] == card["unit"],
                        f"Inconsistent meal for {key}")
                passed += 1
            card["trial"] = dish
            checked += 1
    return {"checked_including_variants": checked, "passed": passed}


def report(rows, path):
    use = {"automatic": "Automatico", "manual": "Manuale", "pending": "Da completare",
           "excluded": "Escluso"}
    verdict = {"V": "Compatibile", "U": "Incerto", "N": "Animale", "X": "Destinazione"}
    storage = {"R": "Frigo", "F": "Surgelato", "D": "Dispensa", "?": "?"}
    table = {"C": "Completa", "M": "Assente", "P": "Parziale", "D": "Dubbia"}
    lines = ["# Eurospin · confronto delle schede", "",
             "Il giudizio di GPT-6.2-Sol è indipendente dall’import. Le prime righe mostrano i disaccordi "
             "sull’impiego. Il numero identifica la riga dati del CSV originale. La tabella e la conservazione "
             "nella colonna Sol sono valutazioni del modello. La colonna Fonte indica se ci sono gli ingredienti "
             "e se la tabella è leggibile, prima delle verifiche di coerenza. "
             "Il simbolo ~ indica una stima di conservazione "
             "di Dispensa. I pasti sono prove singole con vincolo Eurospin. Il peso si riferisce al prodotto nella riga.", "",
             "| Riga | Prodotto | Fonte | Sol · verdetto, tabella, impiego, conservazione | Motivazione di Sol | Prima | Dopo | Conservazione | Pasto verificato |",
             "|---:|---|---|---|---|---|---|---|---|"]

    def line(number, name, judgment, reason, before, after, source="—"):
        dish = after.get("trial")
        example = f'{dish["name"]} ({dish["amount"]:g} {dish["unit"]})' if dish else "—"
        kind = next((storage[code] for code, value in STORAGE.items() if value == after["storage"]), "—")
        kind = ("~" if after["storage_estimated"] else "") + kind
        outcome = use[after["classification"]]
        if after["classification"] == "excluded":
            outcome += " · " + {"animal": "animale", "destination": "destinazione",
                               "alcohol": "alcol", "unknown": "dati insufficienti"}.get(after["status"], after["status"])
        elif after["classification"] == "pending":
            outcome += " · " + ("senza tabella" if after["table"] == "M" else "tabella da verificare")
        elif after["roles"]:
            outcome += " · " + after["roles"][0][1]
        cells = [number, name, source, judgment, reason, use[before["classification"]], outcome, kind, example]
        lines.append("| " + " | ".join(str(x).replace("|", r"\|").replace("\n", " ") for x in cells) + " |")

    for row in sorted(rows, key=lambda r: r["after_matches_use"]):
        s = row["sol"]
        judgment = ", ".join([verdict[s["verdict"]], table[s["table"]], use[USES[s["use"]]], storage[s["storage"]]])
        source = ("Ingredienti" if row["source"]["ingredients_present"] else "Senza lista")
        source += " · " + table[row["source"]["table_availability"]]
        line(s["row"], s["name"], judgment, s["reason"], row["before"]["primary"], row["after"]["primary"], source)
        for variant in row["after"]["variants"]:
            previous = next((v for v in row["before"]["variants"] if v["id"] == variant["id"]), None)
            line(f'{s["row"]} · variante', variant["name"], "—", "Scheda separata con EAN",
                 previous or {"classification": "excluded"}, variant)
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def compare(csv_path, benchmark_path, before_path, after_path, output, meals=None, markdown=None):
    sources = source_rows(csv_path)
    benchmark = unique_index(read_jsonl(benchmark_path), lambda row: row["row"])
    require(set(benchmark) == set(range(1, COUNT + 1)), "Incomplete benchmark coverage")
    unique_index(benchmark.values(), lambda row: row["code"])
    for number, source in enumerate(sources, 1):
        judgment = benchmark[number]
        validate_judgment(judgment)
        require(all(judgment[key] == value for key, value in identity(source, number).items()),
                f"Benchmark identity or fingerprint mismatch at row {number}")

    before, after = [read_import(path, sources) for path in (before_path, after_path)]
    rows = []
    for number in range(1, COUNT + 1):
        judgment = benchmark[number]
        code = judgment["code"]
        expected = USES[judgment["use"]]
        previous, current = before[code], after[code]
        source = source_details(sources[number - 1])
        row = {
            "sol": judgment, "source": source, "before": previous, "after": current,
            "changed": previous != current,
            # Availability cannot adjudicate a doubtful base or inconsistent values.
            "source_matches_table_availability": (
                None if judgment["table"] == "D"
                else matches(judgment["table"], source["table_availability"])
            ),
        }
        for phase, result in (("before", previous), ("after", current)):
            card = result["primary"]
            row[f"{phase}_matches_use"] = matches(expected, card["classification"])
            row[f"{phase}_matches_verdict"] = matches(judgment["verdict"], card["verdict"])
            row[f"{phase}_matches_storage"] = matches(STORAGE[judgment["storage"]], card["storage"])
            row[f"{phase}_matches_known_storage"] = (
                None if judgment["storage"] == "?" or card["storage"] in (None, "unknown")
                else row[f"{phase}_matches_storage"]
            )
            row[f"{phase}_matches_table"] = matches(judgment["table"], card["table"])
        rows.append(row)
    trials = attach_meals(rows, meals) if meals else None
    if markdown:
        report(rows, markdown)
    write_jsonl(output, rows)
    summary = {
        "trials": trials,
        "articles": len(rows), "changed": sum(row["changed"] for row in rows),
        "sol": dict(Counter(USES[row["sol"]["use"]] for row in rows)),
        "sol_verdict": dict(Counter(row["sol"]["verdict"] for row in rows)),
        "sol_table": dict(Counter(row["sol"]["table"] for row in rows)),
        "sol_storage": dict(Counter(STORAGE[row["sol"]["storage"]] for row in rows)),
        "source": {
            "ingredients_present": sum(row["source"]["ingredients_present"] for row in rows),
            "table_present": sum(row["source"]["table_present"] for row in rows),
            "table_availability": dict(Counter(row["source"]["table_availability"] for row in rows)),
            "macros_readable": {key: sum(row["source"]["macros_readable"][key] for row in rows)
                                for key in MACROS},
            "table_agreement": outcome_counts(rows, "source_matches_table_availability"),
            "table_cross_tab": cross_tab((row["sol"]["table"], row["source"]["table_availability"])
                                         for row in rows),
        },
    }
    for phase in ("before", "after"):
        primary = [row[phase]["primary"] for row in rows]
        summary[phase] = {
            "classification": dict(Counter(card["classification"] for card in primary)),
            "status": dict(Counter(card["status"] for card in primary)),
            "matches_use": sum(row[f"{phase}_matches_use"] for row in rows),
            "matches_storage": sum(row[f"{phase}_matches_storage"] is True for row in rows),
            "agreement": {criterion: outcome_counts(rows, f"{phase}_matches_{criterion}")
                          for criterion in ("use", "verdict", "storage", "known_storage", "table")},
            "cross_tab": cross_tab((USES[row["sol"]["use"]], card["classification"])
                                   for row, card in zip(rows, primary)),
            "verdict_cross_tab": cross_tab((row["sol"]["verdict"], card["verdict"])
                                           for row, card in zip(rows, primary)),
            "storage_cross_tab": cross_tab((STORAGE[row["sol"]["storage"]], card["storage"])
                                           for row, card in zip(rows, primary)),
            "table_cross_tab": cross_tab((row["sol"]["table"], card["table"])
                                         for row, card in zip(rows, primary)),
            "cards_available": sum(card["card_available"] for card in primary),
            "variants": [variant for row in rows for variant in row[phase]["variants"]],
        }
    print(json.dumps(summary, ensure_ascii=False, indent=2, sort_keys=True))
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    build = commands.add_parser("build", help="Archive the original independent judgments")
    build.add_argument("csv", type=Path)
    build.add_argument("output", type=Path)
    build.add_argument("judgments", type=Path, nargs="+")
    diff = commands.add_parser("compare", help="Compare two stores-only output folders")
    for name in ("csv", "benchmark", "before", "after", "output"):
        diff.add_argument(name, type=Path)
    diff.add_argument("--meals", type=Path, help="JSONL from verify_off.exs --strict-store")
    diff.add_argument("--markdown", type=Path, help="Human-readable table, disagreements first")
    args = parser.parse_args()
    if args.command == "build":
        build_benchmark(args.csv, args.judgments, args.output)
    else:
        compare(args.csv, args.benchmark, args.before, args.after, args.output, args.meals, args.markdown)


if __name__ == "__main__":
    main()
