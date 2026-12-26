"""Read-only conversion of public retailer nutrition CSV exports to JSON."""
import argparse
import csv
import json
from pathlib import Path

FIELDS = """ean nome marca denominazione peso base kcal proteine carboidrati grassi zuccheri
saturi fibre sale vegano stile_di_vita ingredienti allergeni qualita letto negozio url limiti categorie""".split()


def read(paths):
    for path in paths:
        with path.open(encoding="utf-8-sig", newline="") as stream:
            for row in csv.DictReader(stream):
                if row.get("qualita") == "ok" and row.get("ean") and row.get("negozio") == "Carrefour":
                    yield {key: row.get(key) for key in FIELDS}


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("csv", type=Path, nargs="+")
    args = cli.parse_args()
    print(json.dumps(list(read(args.csv)), ensure_ascii=False))
