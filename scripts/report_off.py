"""One row per OFF review, with the meal result from verify_off --ids."""
import csv
import json
from itertools import zip_longest
import sys
from select_off import concern, label_concern

REASONS = {
    "known": "già presente",
    "invalid": "codice non valido",
    "name": "nome mancante",
    "category_conflict": "categoria animale senza lista ingredienti",
    "destination": "destinazione da verificare",
    "conflict": "allergene o tag OFF incompatibile",
    "no_evidence": "lista assente e nome non sufficiente",
    "animal": "segnale animale nel testo da verificare",
    "unrecognized": "forma culinaria da verificare",
    "review": "da verificare",
    "classified": "candidato",
}


def safe(value):
    text = str(value)
    return "'" + text if text.lstrip().startswith(("=", "+", "-", "@")) else text


def missing(row):
    fields = {"energy-kcal": "kcal", "proteins": "proteine", "carbohydrates": "carboidrati", "fat": "grassi"}
    return ", ".join(label for key, label in fields.items()
                     if row["nutriments"].get(key + "_100g") is None)


def report(audit, batch, meals, normalized, path, mode=None, strict_meals=None):
    with open(batch) as stream:
        foods = {f["barcode"]: f for f in json.load(stream)}
    with open(meals) as stream:
        trials = {r["code"]: r for r in map(json.loads, stream)}
    if trials.keys() != foods.keys():
        raise ValueError("Il lotto e le prove dei pasti non corrispondono")
    strict = {}
    if strict_meals:
        with open(strict_meals) as stream:
            for row in map(json.loads, stream):
                code = row["code"]
                if code not in foods or code in strict or not row.get("strict_store"):
                    raise ValueError(f"{code}: prova negozio incoerente")
                strict[code] = row
    with open(audit) as stream, open(normalized) as original, open(path, "x", encoding="utf-8-sig", newline="") as dest:
        writer = csv.writer(dest, delimiter=";")
        header = "codice nome negozi_off esito dettagli ruolo pasto dose unità conservazione fonte_conservazione mancanti_parquet".split()
        if mode == "--labels":
            header += ["negozio", "fonte", "foto_ingredienti", "foto_tabella", "foto_dicitura", "revisione_off"]
        if mode in ("--staples", "--panels"):
            header += ["marca", "tipo", "fonte", "revisione_off", "unità_presunta", "confezione",
                       "kcal", "proteine", "carboidrati", "grassi", "istruzioni", "base_peso", "confezione_vendita",
                       "conservazione_stimata", "nota_nutrizionale"]
        if mode == "--panels":
            header += ["denominazione", "ingredienti", "negozio", "allergeni_off",
                       "minuti_attivi", "minuti_totali", "negozio_vincolante", "pasto_con_vincolo"]
        writer.writerow(header)
        for row, raw in zip_longest(map(json.loads, stream), map(json.loads, original)):
            if not row or not raw or row["code"] != raw["code"]:
                raise ValueError("Il Parquet normalizzato e gli esiti non corrispondono")
            code = row["code"]
            if mode in ("--staples", "--panels") and code not in foods:
                continue
            status = REASONS.get(row["status"], row["status"])
            detail = ", ".join(row.get("reasons", []) + ([row["issue"]] if row.get("issue") else []))
            food = foods.get(code, {})
            trial = trials.get(code, {})
            dish = trial.get("dish") or {}
            if food:
                status = "pasto verificato" if dish else "senza pasto"
                detail = food["evidence"]
            elif "food" in row:
                status = concern(row["food"]) or (mode == "--labels" and label_concern(row["food"])) or "GTIN duplicato"
            cells = [
                code, row["name"], " | ".join(row["shops"]), status, detail,
                trial.get("role") or "", dish.get("name", ""), dish.get("amount", ""),
                food.get("unit", ""), food.get("storage", ""), food.get("storage_source", ""), missing(raw),
            ]
            if mode == "--labels":
                cells.extend([food.get("store", ""), food.get("source", ""),
                              food.get("ingredients_photo", ""), food.get("nutrition_photo", ""),
                              food.get("label_photo", ""), raw.get("last_modified_t") or ""])
            if mode in ("--staples", "--panels"):
                if not dish.get("steps") or dish.get("items", {}).get(food["id"], 0) <= 0:
                    raise ValueError(f"{code}: manca la prova del pasto")
                cells.extend([food["brand"], food.get("staple_type", food["evidence"]), food["source"], food["off_revision"],
                              "sì" if food.get("unit_inferred") else "no", food.get("pack") or "",
                              food["kcal"], food["protein"], food["carbs"], food["fat"],
                              " ".join(dish["steps"]), food.get("weight_basis", ""),
                              food.get("sale_pack") or food.get("pack") or "",
                              "sì" if food.get("storage_estimated") else "",
                              food.get("nutrition_note", "")])
            if mode == "--panels":
                store_trial = strict.get(code, {})
                cells.extend([food.get("sales_name", ""), food["ingredients"], food["store"],
                              food.get("allergens", ""), dish["active"], dish["minutes"],
                              store_trial.get("strict_store", ""),
                              (store_trial.get("dish") or {}).get("name", "")])
            writer.writerow(map(safe, cells))


if __name__ == "__main__":
    report(*sys.argv[1:])
