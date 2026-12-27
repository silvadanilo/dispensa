"""Generate review proposals from OFF package photos. Never writes catalogue data."""
import argparse
import csv
import json
import re
import subprocess
import time
from pathlib import Path
from nutrition_photos import cached_image, ocr, extract, text_rows, save_json, valid_code

START = re.compile(r"\bingredienti\s*[:：]", re.I)
END = re.compile(r"\b(?:conservare|modalità di conservazione|origine del prodotto|"
                 r"valori nutrizionali|preparazione|consigli (?:di|per)|da consumarsi|"
                 r"prodotto (?:da|per)|peso netto|lotto)\b", re.I)


def other_codes(lines, expected):
    # A checksum-valid number printed on the package can contradict the OFF card.
    # OCR cannot establish identity by itself, even when it reads the same code.
    found = set()
    for line in text_rows(lines):
        for token in re.findall(r"(?<!\d)(?:[0-9][ \t]*){11,13}[0-9](?!\d)", line):
            code = "".join(token.split())
            if valid_code(code) and code.lstrip("0") != expected.lstrip("0"):
                found.add(code)
    return sorted(found)


def panel(lines):
    text = " ".join(text_rows(lines))
    parts = START.split(text)
    if len(parts) != 2:
        return {"stato": "intestazione assente o ambigua"}
    body = END.split(parts[1], maxsplit=1)
    ingredients = body[0].strip()
    if not ingredients:
        return {"stato": "lista vuota"}
    unopened = re.split(r"\b(?:dopo (?:l.apertura|aver aperto)|una volta apert\w*|"
                        r"apert[oa] il|a confezione aperta)\b", text, maxsplit=1, flags=re.I)[0]
    return {"stato": "da verificare", "testo": ingredients, "fine_esplicita": len(body) == 2,
            "conservazione": "pantry" if re.search(
                r"\bconservare in luogo fresco (?:e|ed) asciutto\b", unopened, re.I) else None}


def jobs(index, rows, both=False):
    for p in sorted(index["prodotti"], key=lambda x: not rows.get(x["ean"], {}).get("negozi_off")):
        row = rows.get(p["ean"])
        if not row or row.get("esito") != "da verificare":
            continue
        detail = row["dettagli"]
        if any(s in detail for s in ("identità", "destinazione", "identity", "destination")):
            continue
        for kind, terms in [("ingredients", ("ingredienti", "ingredients")),
                            ("nutrition", ("tabella nutrizionale", "nutrition"))]:
            if not both and not any(t in detail for t in terms):
                continue
            refs = [r for r in p["foto"] if r["key"] in (kind + "_it", kind)]
            if refs:
                yield p, min(refs, key=lambda r: r["key"] != kind + "_it"), kind


def run(index, rows, cache, output, online=False, limit=None, both=False):
    if output.exists():
        raise FileExistsError(output)
    results = []
    attempts = 0
    for p, ref, kind in jobs(index, rows, both):
        item = dict(code=p["ean"], revision=p["ultima_modifica"], image=ref["image"],
                    url=ref["url"], tipo=kind, nome=p["nome"])
        try:
            try:
                path, _, _ = cached_image(p["ean"], ref, cache, offline=True, selected=True)
            except FileNotFoundError:
                if not online or limit is not None and attempts >= limit:
                    item["stato"] = "non scaricata"
                    results.append(item)
                    continue
                if attempts:
                    time.sleep(1)
                attempts += 1
                path, _, _ = cached_image(p["ean"], ref, cache, selected=True)
            lines, _ = ocr(path, cache)
            item["ocr"] = panel(lines) if kind == "ingredients" else extract(lines)
            item["altri_codici"] = other_codes(lines, p["ean"])
            item["stato"] = "codice discordante" if item["altri_codici"] else "da verificare"
        except (ValueError, OSError, subprocess.SubprocessError) as err:
            item["stato"] = type(err).__name__
        results.append(item)
    save_json(output, results)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("index", "report", "cache", "output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--online", action="store_true")
    parser.add_argument("--limit", type=int)
    parser.add_argument("--both", action="store_true", help="Controlla anche la foto complementare")
    args = parser.parse_args()
    with args.report.open(encoding="utf-8-sig", newline="") as stream:
        rows = {r["codice"]: r for r in csv.DictReader(stream, delimiter=";")}
    run(json.loads(args.index.read_text()), rows, args.cache, args.output, args.online, args.limit, args.both)
