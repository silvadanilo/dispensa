#!/usr/bin/env python3
"""Freeze and audit an independent review of the Esselunga product listings."""

import argparse
import csv
from collections import Counter, defaultdict
from contextlib import closing
import hashlib
import json
from pathlib import Path
import sqlite3

from compare_retail_sol import (
    STORAGE, USES, importer_verdict, read_jsonl, require, unique_index, validate_judgment, write_jsonl,
)


def freeze(path):
    # Use one read-only snapshot. Extract the source fields without going through
    # the catalog's text, barcode, ingredient or nutrition normalization.
    with closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)) as db:
        db.row_factory = sqlite3.Row
        db.execute("BEGIN")
        menus = defaultdict(list)
        for code, menu in db.execute("SELECT product_id, menu FROM product_menus ORDER BY product_id, menu"):
            menus[code].append(menu)
        rows = []
        for i, r in enumerate(db.execute("""
            SELECT product_id, ean, name, brand, description, ingredients, allergens,
                   nutrition, quantity, unit_of_measure, product_url, category, subcategory
            FROM products ORDER BY product_id
        """), 1):
            d = dict(r)
            d["menus"] = menus[r["product_id"]]
            d["nutrition"] = json.loads(d["nutrition"] or "[]")
            packed = json.dumps(d, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
            rows.append(dict(d, row=i, fingerprint=hashlib.sha256(packed.encode()).hexdigest()))
        unique_index(rows, lambda r: r["product_id"])
        require(rows, "Archivio Esselunga vuoto")
        return rows



def validate_snapshot(sources, judgments):
    by_code = unique_index(judgments, lambda r: r["code"])
    require(len(sources) == len(by_code), "Numero di articoli diverso dal campione")
    for source in sources:
        code = str(source["product_id"])
        j = by_code.get(code)
        require(j and j["fingerprint"] == source["fingerprint"] and j["row"] == source["row"],
                f"Scheda modificata o mancante: {code}")
        validate_judgment(j)
    return by_code


def imports(path):
    result = {}
    for entry in read_jsonl(path / "audit.jsonl"):
        for item in entry["articles"]:
            if item["dataset"] != "esselunga":
                continue
            code = item["external_id"]
            require(code not in result, f"Articolo duplicato nel confronto: {code}")
            issue = item.get("nutrition_issue")
            table = {None: "C", "missing_table": "M", "missing_macros": "P"}.get(issue, "D")
            storage = entry.get("storage") or item.get("storage") or "unknown"
            # A curated recipe can reference a recipe_only item. On its own
            # this role cannot compose a menu. Keep it out of the automatic count.
            use = "manual" if entry.get("role") == "recipe_only" else entry["usage"]
            result[code] = dict(status=entry["status"], verdict=importer_verdict(entry["status"]),
                                use=use, role=entry.get("role"), table=table,
                                storage="pantry" if storage == "ambient" else storage,
                                issue=issue, catalog_id=entry.get("catalog_id"))
    return result


def build(database, before, dirs, output):
    sources = freeze(database)
    judgments = []
    for folder in dirs:
        rows = read_jsonl(folder / "results.jsonl")
        checks, reviewed = [json.loads((folder / f"{name}.json").read_text())
                            for name in ("check", "reviewed")]
        require(sorted(checks + reviewed) == sorted(j["row"] for j in rows),
                f"Controlli incompleti: {folder}")
        for row in rows:
            judgments.append(dict(row, detail=row["row"] in checks))
    by_code = validate_snapshot(sources, judgments)
    baseline = imports(before)
    require(baseline.keys() == by_code.keys(), "Copertura incompleta prima del confronto")
    write_jsonl(output, [dict(by_code[code], model="GPT-6.2-Sol", date="2026-12-28",
                              before={key: baseline[code][key] for key in ("status", "use", "storage", "table")})
                         for code in sorted(by_code, key=lambda k: by_code[k]["row"])])


def check_meal(trial):
    require(trial["strict_store"] == "Esselunga", "Negozio errato nella prova")
    dish = trial.get("dish")
    if dish:
        require(trial["eligible"] and dish.get("name") and dish.get("steps")
                and all(isinstance(step, str) and step.strip() for step in dish["steps"])
                and dish["items"].get(trial["id"], 0) > 0 and dish["amount"] == dish["items"][trial["id"]],
                f"Pasto non valido per {trial['id']}")


def meal_status(trial):
    if trial is None:
        return "assente_dal_negozio"
    if trial.get("dish"):
        return "pasto"
    if trial.get("role") == "recipe_only":
        return "solo_ricetta"
    return "senza_pasto" if trial["eligible"] else "manuale"


def compare(database, benchmark, after, output, meals=None, integrated=None):
    sources = freeze(database)
    by_code = validate_snapshot(sources, read_jsonl(benchmark))
    actual = imports(after)
    require(actual.keys() == by_code.keys(), "Copertura import diversa dal campione")
    combined = imports(integrated) if integrated else actual
    require(combined.keys() == actual.keys(), "Articoli mancanti nell'import congiunto")
    trials = unique_index(read_jsonl(meals), lambda r: r["id"]) if meals else {}
    for trial in trials.values():
        check_meal(trial)

    counts = defaultdict(Counter)
    with output.open("w", newline="", encoding="utf-8-sig") as f:
        writer = csv.writer(f, delimiter=";")
        writer.writerow(["riga", "codice", "nome", "ean", "verdetto_sol", "uso_sol", "ruolo_sol",
                         "tabella_sol", "conservazione_sol", "motivo_sol", "approfondita",
                         "prima", "uso_prima", "dopo", "uso_dopo", "ruolo_dopo", "tabella_dopo",
                         "conservazione_dopo", "problema_tabella", "differenze",
                         "decisione_congiunta", "uso_congiunto", "id_catalogo", "ruolo_congiunto",
                         "prova", "strumenti_confermati", "pasto_esselunga", "quantità", "unità"])
        for source in sources:
            code = str(source["product_id"])
            j, current = by_code[code], actual[code]
            old = j["before"]
            expected = dict(verdict=j["verdict"], use=USES[j["use"]], storage=STORAGE[j["storage"]],
                            table=j["table"])
            counts["Sol"][j["verdict"]] += 1
            counts["lettura"]["approfondita" if j["detail"] else "riepilogo"] += 1
            for stage, card in [("prima", old), ("dopo", current)]:
                counts[stage][card["use"]] += 1
                accepted = card["use"] != "excluded"
                if accepted and j["verdict"] != "V":
                    counts["ammessi_" + stage][j["verdict"]] += 1
                if not accepted and j["verdict"] == "V":
                    counts["esclusi_" + stage][card["status"]] += 1
                differences = [k for k, v in expected.items() if
                               (importer_verdict(card["status"]) if k == "verdict" else card[k]) != v]
                counts["differenze_" + stage].update(differences)
            counts["passaggi"][old["use"] + " > " + current["use"]] += 1
            # An in-store variable weight code can have a different identity
            # after cross-checking. Never use it as a key for a meal.
            effective = combined[code]
            counts["congiunto"][effective["use"]] += 1
            if j["verdict"] != "V" and effective["use"] != "excluded":
                counts["ammessi_congiunto"][j["verdict"]] += 1
            trial = trials.get(effective["catalog_id"])
            dish = (trial or {}).get("dish") or {}
            proof = meal_status(trial) if meals and effective["use"] in ("manual", "automatic") else ""
            if meals and dish:
                proof = "pasto"
            if proof:
                counts["verifica"][proof] += 1
                if effective["use"] == "automatic":
                    counts["automatici"][proof] += 1
                if dish and effective["use"] != "automatic":
                    counts["altri_con_pasto"][effective["use"]] += 1
            writer.writerow([j["row"], code, source["name"], source.get("ean"), j["verdict"],
                             expected["use"], j["role"], j["table"], expected["storage"], j["reason"], j["detail"],
                             old["status"], old["use"], current["status"], current["use"], current["role"],
                             current["table"], current["storage"], current["issue"], ", ".join(differences),
                             effective["status"], effective["use"], effective["catalog_id"], effective.get("role"),
                             proof, ", ".join((trial or {}).get("confirmed_tools", [])),
                             dish.get("name"), dish.get("amount"), dish.get("unit")])
    return counts


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    sub = cli.add_subparsers(dest="command", required=True)
    for cmd, names in [("freeze", "database output"), ("build", "database before output"),
                       ("compare", "database benchmark after output")]:
        parser = sub.add_parser(cmd)
        for name in names.split():
            parser.add_argument(name, type=Path)
        if cmd == "build":
            parser.add_argument("dirs", type=Path, nargs="+")
        if cmd == "compare":
            parser.add_argument("--meals", type=Path)
            parser.add_argument("--integrated", type=Path)
    args = vars(cli.parse_args())
    command = args.pop("command")
    if command == "freeze":
        write_jsonl(args["output"], freeze(args["database"]))
    elif command == "build":
        build(**args)
    else:
        print(json.dumps(compare(**args), ensure_ascii=False, indent=2, sort_keys=True))
