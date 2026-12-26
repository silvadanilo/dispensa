"""Reconcile the positive SpesaVeg backlog with reviewed cards and actual meals.

python3 scripts/spesaveg_followup.py meals.jsonl output.csv supplies1.csv supplies2.csv
Only the public EAN, URL and review category from retailer exports leave this script.
"""
import argparse
import csv
import json
import re
from collections import Counter
from pathlib import Path


def rows(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        header = stream.readline()
        stream.seek(0)
        yield from csv.DictReader(stream, delimiter=";" if ";" in header else ",")


def reason(row, retailer):
    if retailer:
        if retailer["qualita"] != "ok":
            return "Tabella", "Verificare base, energia, macro e valori espressi come limiti sulla confezione."
        if retailer["ingredienti"].startswith("Può contenere"):
            return "Ingredienti", "La scheda riporta solo le tracce. Verificare la composizione sulla confezione."
        if re.search(r"dal \d+° mese", retailer["nome"]):
            return "Uso specifico", "Prodotto per la prima infanzia. Verificare la destinazione d’uso."
        if re.search(r"energy drink", retailer["nome"], re.I):
            return "Uso specifico", "Verificare composizione e origine della taurina. Bevanda energetica."
        return "Revisione", "Confrontare nome, formato, ingredienti e tabella con la scheda del negozio."

    why = row["motivo"]
    if "Codice non valido" in why or "identità" in why or "denominazioni" in why:
        return "Identità", "Confrontare codice, variante e formato con la confezione ed escludere duplicati."
    if "Nessuna scheda attiva" in why:
        return "Assente da OFF", "Cercare l’EAN nei cataloghi segnalati o una foto con ingredienti e tabella."
    if re.search("Integratore|alcolica|incompatibile|Scarto esplicito", why):
        return "Uso specifico", "Controllare la destinazione d’uso e le esclusioni prima di procedere."
    if "infusione" in why:
        return "Resa", "Verificare dose, volume e valori della bevanda preparata."
    if re.search("[Ii]ngredient|vegano|Allergene|tag vegano", why):
        return "Ingredienti", "Rileggere la confezione, separare tracce e ingredienti, risolvere eventuali conflitti."
    if "Unità" in why:
        return "Unità", "Confermare g o ml e base della dichiarazione nutrizionale."
    return "Tabella", "Verificare energia, macro e base per 100 g/ml su una singola etichetta."


def safe(s):
    return "'" + s if re.match(r"\s*[=+@-]", s) else s


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("meals", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("supplies", type=Path, nargs="+")
    parser.add_argument("--through", default="2026-12-25T11:12:00Z",
                        help="UTC cutoff for the retailer exports, in ISO 8601 format")
    args = parser.parse_args()
    backlog = {
        r["codice"]: r for r in rows(Path("docs/spesaveg-mancanti.csv"))
        if r["esito"] == "manca" and r["verdetto"] in ("label", "ingredients")
    }
    reviewed = json.loads(Path("priv/products/carrefour_spesaveg.json").read_text())
    cards = {r["barcode"]: r for r in reviewed}
    with args.meals.open() as stream:
        meals = {r["id"]: r["dish"] for r in map(json.loads, stream)}
    sources = {}
    for path in args.supplies:
        for r in rows(path):
            code = r["ean"]
            if code not in backlog or r["negozio"] != "Carrefour" or r["letto"] > args.through:
                continue
            if re.fullmatch(r"https://www\.carrefour\.it/p/[\w.%-]+/" + re.escape(code) + r"\.html", r["url"]):
                sources[code] = r

    if len(cards) != len(reviewed) or not cards.keys() <= sources.keys():
        raise ValueError("Missing or duplicate public sources for the reviewed batch")
    output = []
    for code, row in sorted(backlog.items()):
        source = sources.get(code)
        dish = None
        if code in cards:
            card = cards[code]
            if card["source"] != source["url"] or source["qualita"] != "ok":
                raise ValueError(f"Check the retailer evidence for {code}")
            dish = meals[card["id"]]
            if dish and dish["items"][card["id"]] > 0:
                state, action = "Pasto", "Verificato dal motore."
            else:
                state, action = "Manuale", "Vedere motivazione e soluzione nel registro delle schede escluse."
        else:
            state, action = reason(row, source)
        output.append([code, row["nome"], row["marca"], row["verdetto"], row["fonte"],
                       row["catene_segnalate"], row["pagina"], row["motivo"],
                       row["id_pagina_gia_presente"], source["url"] if source else "",
                       state, action, dish["name"] if dish else "",
                       f'{dish["amount"]} {dish["unit"]}' if dish else ""])
    print(len(backlog), len(sources), Counter(r[10] for r in output))
    with args.output.open("w", newline="", encoding="utf-8-sig") as stream:
        writer = csv.writer(stream, delimiter=";", quoting=csv.QUOTE_ALL, lineterminator="\n")
        writer.writerow("ean prodotto marca verdetto indice negozi spesaveg motivo_iniziale id_off carrefour esito azione piatto dose".split())
        writer.writerows(map(safe, r) for r in output)


if __name__ == "__main__":
    main()
