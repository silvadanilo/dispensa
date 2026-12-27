#!/usr/bin/env python3
"""Verifica offline priv/simple_foods.tsv con USAV V7.1 (XLSX italiano) e USDA SR Legacy 04/2018 (ZIP CSV).

https://valorinutritivi.ch/it/downloads/
https://fdc.nal.usda.gov/download-datasets/
"""

import argparse
import csv
import io
import re
import xml.etree.ElementTree as ET
from decimal import Decimal
from pathlib import Path
from tempfile import NamedTemporaryFile
from zipfile import BadZipFile, ZipFile


NUTRIENTS = ("kcal", "protein", "carbs", "fat", "fiber")
FIELDS = ("source", "form", "aliases", "density", *NUTRIENTS)
CH_COLUMNS = dict(zip(NUTRIENTS, ("L", "BB", "AP", "O", "AY")))
US_COLUMNS = dict(zip(("1008", "1003", "1005", "1004", "1079"), NUTRIENTS))
TABLE = Path(__file__).resolve().parents[1] / "priv" / "simple_foods.tsv"


def number(raw, location):
    if not isinstance(raw, str) or not re.fullmatch(r"[0-9]+(?:\.[0-9]+)?(?:[Ee][+-]?[0-9]+)?", raw):
        raise ValueError(f"{location}: valore numerico assente o non valido ({raw!r})")
    return Decimal(raw)


def load_table(path):
    rows = {}
    with path.open(encoding="utf-8", newline="") as file:
        reader = csv.reader(file, delimiter="\t", strict=True)
        if next(reader, []) != list(FIELDS):
            raise ValueError(f"{path}: intestazione TSV inattesa")
        for cells in reader:
            if len(cells) != len(FIELDS):
                raise ValueError(f"riga {reader.line_num}: attese {len(FIELDS)} colonne")
            row = dict(zip(FIELDS, cells))
            source = row["source"]
            if not re.fullmatch(r"(ch|us)-[1-9]\d*", source) or source in rows:
                raise ValueError(f"riga {reader.line_num}: source non valido o duplicato ({source!r})")
            if not row["aliases"].strip() or not row["form"].strip():
                raise ValueError(f"riga {reader.line_num}: aliases o form assente")
            if row["form"] == "oil" and source.startswith("us-"):
                raise ValueError(f"riga {reader.line_num} ({source}): olio senza densità USAV")
            rows[source] = (reader.line_num, row)
    if not rows:
        raise ValueError(f"{path}: tabella vuota")
    return rows


def swiss_values(path, requested):
    values = {}
    with ZipFile(path) as archive:
        strings = ET.fromstring(archive.read("xl/sharedStrings.xml"))
        strings = ["".join(t.text or "" for t in item.iterfind(".//{*}t")) for item in strings]
        with archive.open("xl/worksheets/sheet1.xml") as sheet:
            for _, row in ET.iterparse(sheet, events=("end",)):
                if not row.tag.endswith("}row"):
                    continue
                cells = {}
                for cell in row.findall("{*}c"):
                    col = cell.attrib["r"].rstrip("0123456789")
                    if col in ("A", "G", "H") or col in CH_COLUMNS.values():
                        raw = cell.findtext("{*}v", "")
                        cells[col] = strings[int(raw)] if cell.get("t") == "s" else raw
                source = "ch-" + cells.get("A", "")
                if source in requested:
                    line, entry = requested[source]
                    if source in values or cells.get("H") != "per 100 g di parte edibile":
                        raise ValueError(f"riga {line} ({source}): ID ripetuto o base diversa da 100 g")
                    values[source] = {key: cells.get(col) for key, col in CH_COLUMNS.items()}
                    if entry["form"] == "oil":
                        values[source]["density"] = cells.get("G")
                row.clear()
    return values


def us_values(path, requested):
    values = {}
    with ZipFile(path) as archive:
        member = "FoodData_Central_sr_legacy_food_csv_2018-04/food_nutrient.csv"
        with archive.open(member) as binary, io.TextIOWrapper(binary, encoding="utf-8-sig", newline="") as file:
            for row in csv.DictReader(file):
                source = "us-" + row["fdc_id"]
                field = US_COLUMNS.get(row["nutrient_id"])
                if source in requested and field:
                    nutrients = values.setdefault(source, {})
                    if field in nutrients:
                        raise ValueError(f"riga {requested[source][0]} ({source}): {field} ripetuto nella fonte")
                    nutrients[field] = row["amount"]
    return values


def verify(rows, official, update):
    errors = []
    for source, (line, row) in rows.items():
        location = f"riga {line} ({source})"
        if source not in official:
            errors.append(f"{location}: ID assente dalla fonte")
            continue
        try:
            fields = (*NUTRIENTS, "density") if row["form"] == "oil" else NUTRIENTS
            expected = {key: number(official[source].get(key), f"{location} {key} (fonte)") for key in fields}
            if source.startswith("us-"):
                expected["carbs"] -= expected["fiber"]
                if expected["carbs"] < 0:
                    raise ValueError(f"{location}: carboidrati disponibili negativi nella fonte")
            if "density" in expected and expected["density"] == 0:
                raise ValueError(f"{location}: densità nulla nella fonte")
            if "density" not in expected and row["density"]:
                raise ValueError(f"{location}: density presente per form {row['form']!r}")
            for key, value in expected.items():
                value = round(value, 2)
                if not update or row[key]:
                    given = number(row[key], f"{location} {key} (tabella)")
                    if not update and given != value:
                        errors.append(f"{location} {key}: tabella {given}, fonte {value}")
                if update:
                    row[key] = format(value, "f").rstrip("0").rstrip(".")
        except ValueError as error:
            errors.append(str(error))
    if errors:
        raise ValueError("\n".join(errors))


def write_table(path, rows):
    with NamedTemporaryFile(mode="w", encoding="utf-8", newline="", dir=path.parent, delete=False) as file:
        temp = Path(file.name)
    try:
        with temp.open("w", encoding="utf-8", newline="") as file:
            writer = csv.DictWriter(file, FIELDS, delimiter="\t", lineterminator="\n")
            writer.writeheader()
            writer.writerows(row for _, row in rows.values())
        temp.chmod(path.stat().st_mode)
        temp.replace(path)
    finally:
        temp.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("xlsx", type=Path)
    parser.add_argument("zip", type=Path)
    parser.add_argument("--table", type=Path, default=TABLE, help="percorso della tabella TSV")
    parser.add_argument("--update", action="store_true", help="rigenera i valori della tabella verificata")
    args = parser.parse_args()
    try:
        rows = load_table(args.table)
        values = swiss_values(args.xlsx, rows)
        values.update(us_values(args.zip, rows))
        verify(rows, values, args.update)
        if args.update:
            write_table(args.table, rows)
    except (OSError, ValueError, KeyError, BadZipFile, csv.Error, ET.ParseError) as error:
        parser.exit(1, f"{error}\n")
    print(f"{len(rows)} righe verificate.")


if __name__ == "__main__":
    main()
