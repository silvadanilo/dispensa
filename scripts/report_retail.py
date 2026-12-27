"""Export separate queues from preview_catalog.exs --details. No product writes."""
import argparse
import csv
from contextlib import ExitStack
from itertools import groupby, zip_longest
import json
from pathlib import Path

from report_off import safe


def results(path):
    with path.open() as source:
        count = 0
        for line in source:
            row = json.loads(line)
            if "rows" in row:
                if row["rows"] != count or source.read().strip():
                    raise ValueError("Riepilogo incoerente")
                return
            count += 1
            yield row
        raise ValueError("Anteprima incompleta")


def paired(source, preview):
    # A mixed listing can yield two adjacent results. Keep the original row
    # check even for identical article references in neighbouring listings.
    indexed = ((row.get("input_index", i), row) for i, row in enumerate(results(preview)))
    groups = groupby(indexed, key=lambda entry: entry[0])
    mismatch = "L'anteprima non corrisponde alle righe del dataset"
    for i, (item, group) in enumerate(zip_longest(map(json.loads, source), groups)):
        if not item or not group or group[0] != i:
            raise ValueError(mismatch)
        variants = [row for _, row in group[1]]
        for row in variants:
            obs = row["observation"]
            if any(item.get(k) != obs.get(k) for k in ("dataset", "external_id", "source")):
                raise ValueError(mismatch)
            if "assortment" in row:
                split = row["assortment"]
                if (len(variants) != 2 or item.get("barcode") or split["original"] != item["name"]
                        or not obs.get("name") or item["store"] != obs.get("store")):
                    raise ValueError(mismatch)
                values = {key: split["values"].get(key)
                          for key in ("kcal", "protein", "carbs", "fat", "unit", "unit_inferred", "storage")}
                yield dict(item, **values, name=obs["name"], barcode=obs.get("barcode")), row
            elif len(variants) == 1 and all(item.get(k) == obs.get(k) for k in ("barcode", "name")):
                yield item, row
            else:
                raise ValueError(mismatch)


def report(snapshot, preview, dest):
    dest.mkdir(exist_ok=False)
    with ExitStack() as stack:
        writers = {}
        for name in ("esiti", "candidati", "associazioni"):
            out = stack.enter_context((dest / (name + ".csv")).open("x", encoding="utf-8-sig", newline=""))
            writers[name] = csv.writer(out, delimiter=";")
            writers[name].writerow(("negozio riferimento ean nome marca denominazione identità id_catalogo "
                                    "esito motivi tabella unità unità_presunta kcal proteine carboidrati grassi "
                                    "conservazione ruolo fonte pasto dose verifica_animale").split())
        seen = set()
        source = stack.enter_context(snapshot.open())
        for item, result in paired(source, preview):
            dish = result.get("dish") or {}
            ids = result["catalog_ids"]
            barcode = result.get("barcode", item.get("barcode"))
            cells = [item["store"], item["external_id"], barcode, item["name"],
                     item.get("brand"), item.get("sales_name"), result["identity"], " | ".join(ids),
                     result["status"], ", ".join(result["reasons"]), result.get("nutrition") or "letta",
                     item.get("unit"), "sì" if item.get("unit_inferred") else "no",
                     *[item.get(k) for k in ("kcal", "protein", "carbs", "fat", "storage")],
                     result.get("role"), item["source"], dish.get("name"), dish.get("amount"),
                     "verificare" if "animal" in result["reasons"] else ""]
            row = [safe(v) if v is not None else "" for v in cells]
            writers["esiti"].writerow(row)
            if result["status"] in ("untested", "passed"):
                writers["candidati"].writerow(row)
            if barcode and len(ids) == 1 and item["store"] not in result["existing_stores"] and item["source"]:
                pair = ids[0], item["store"]
                if pair not in seen:
                    writers["associazioni"].writerow(row)
                    seen.add(pair)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("snapshot", type=Path)
    cli.add_argument("preview", type=Path)
    cli.add_argument("dest", type=Path)
    args = cli.parse_args()
    report(args.snapshot, args.preview, args.dest)
