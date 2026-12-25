"""Archivio offline dei giudizi Sol. Solo file locali, nessuna inferenza."""
import hashlib
import json
import math
import os
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "priv/sol"
WORK = ROOT / "tmp/sol"
MODEL = "openai/gpt-6.2-sol"
PROMPT = Path(__file__).with_name("sol_v1.txt")
FIELDS = ("name brand ingredients unit kcal protein carbs fat saturated sugars fiber salt "
          "estimated requires_cooking weight_basis unit_inferred").split()
SCORES = ("invitante adatto praticita nutrizione salute potenziale versatilita "
          "intensita familiarita").split()
KEYS = SCORES + ("stato porzione minuti_attivi minuti_totali pianificazione pulizia "
                 "attrezzo consistenza confidenza nota").split()


def dump(data):
    return json.dumps(data, ensure_ascii=False, separators=(",", ":"), allow_nan=False)


def digest(data):
    return hashlib.sha256(data.encode()).hexdigest()


def catalog():
    files = [ROOT / "priv/catalog.json", *sorted((ROOT / "priv/products").glob("*.json"))]
    products = {p["id"]: p for path in files for p in json.loads(path.read_text())}
    for pid, p in sorted(products.items()):
        if (p.get("ingredients") or "").strip() and all(
            type(p.get(k)) in (int, float) and math.isfinite(p[k]) for k in FIELDS[4:8]
        ):
            yield pid, [p.get(k) for k in FIELDS]


def parse(line):
    idx, *cells = line.split(maxsplit=len(KEYS))
    if len(cells) != len(KEYS):
        raise ValueError(line)
    row = dict(zip(KEYS, cells))
    for k in SCORES + KEYS[10:15]:
        if row[k] == "?" and k not in SCORES:
            row[k] = None
            continue
        x = float(row[k]) if k in SCORES or k == "porzione" else int(row[k])
        limit = 10 if k in SCORES else 3 if k in ("pianificazione", "pulizia") else 10080
        if not 0 <= x <= limit or (k == "porzione" and x == 0):
            raise ValueError(line)
        row[k] = x
    active, total = row["minuti_attivi"], row["minuti_totali"]
    if (row["stato"] not in "pronto cotto secco surgelato crudo da_cuocere ignoto".split()
            or row["confidenza"] not in ("bassa", "media", "alta")
            or len(row["nota"]) < 8
            or (None not in (active, total) and active > total)):
        raise ValueError(line)
    return int(idx), row


def write_once(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False, mode="w") as f:
        f.write(text)
    try:
        os.link(f.name, path)
    except FileExistsError:
        if path.read_text() != text:
            raise ValueError(f"Conflitto: {path}")
    finally:
        os.unlink(f.name)


def input_text(group, items):
    return "".join(dump([i, *items[k]]) + "\n" for i, (k, _) in enumerate(group, 1))


def enrich(row, values):
    p = dict(zip(FIELDS, values))
    nutrients = {k: p[k] for k in FIELDS[4:12]}

    def scale(factor):
        if factor is None:
            return None
        return {k: None if v is None else round(v * factor, 4) for k, v in nutrients.items()}

    return {
        **row, "nota": row["nota"].strip(),
        "nome": p["name"], "marca": p["brand"], "unita": p["unit"],
        "unita_dedotta": p["unit_inferred"], "base_peso": p["weight_basis"],
        "dati_stimati": p["estimated"], "per_100": nutrients,
        "per_100_kcal": scale(100 / p["kcal"] if p["kcal"] > 0 else None),
        "per_porzione": scale(row["porzione"] / 100 if row["porzione"] else None),
        "totale_50_30_20": round(
            (5 * row["invitante"] + 3 * row["adatto"] + 2 * row["praticita"]) / 10, 3
        ),
    }


def main(cmd, number=None):
    prompt = digest(PROMPT.read_text())
    items = dict(catalog())
    hashes = {k: digest(dump([k, v])) for k, v in items.items()}
    if cmd == "save":
        name = f"{int(number):04d}"
        batch = json.loads((WORK / (name + ".json")).read_text())
        if (batch["prompt"] != prompt or any(hashes.get(k) != h for k, h in batch["items"])
                or (WORK / (name + ".txt")).read_text() != input_text(batch["items"], items)):
            raise ValueError("Input modificato")
        rows = [parse(line) for line in sys.stdin if line.strip()]
        if sorted(i for i, _ in rows) != list(range(1, len(batch["items"]) + 1)):
            raise ValueError("Indici mancanti o duplicati")
        data = [{"id": k, "input": h, **row}
                for (k, h), (_, row) in zip(batch["items"], sorted(rows))]
        write_once(OUT / (name + ".json"), dump({"model": MODEL, "prompt": prompt,
                                                "rows": data}) + "\n")
        print(name, len(data))
        return
    if cmd not in ("prepare", "check", "export"):
        raise ValueError("prepare | save N | check | export")
    current = {}
    for path in sorted(OUT.glob("*.json")):
        obj = json.loads(path.read_text())
        if obj["model"] != MODEL or obj["prompt"] != prompt:
            continue
        for r in obj["rows"]:
            key = r["id"]
            if hashes.get(key) != r["input"]:
                continue
            _, parsed = parse("1 " + " ".join("?" if r[k] is None else str(r[k]) for k in KEYS))
            if key in current or any(parsed[k] != r[k] for k in KEYS):
                raise ValueError(key)
            current[key] = r
    todo = [(k, h) for k, h in hashes.items() if k not in current]
    print(len(items), "idonei,", len(current), "salvati,", len(todo), "mancanti", file=sys.stderr)
    if cmd == "prepare":
        pending = dict(todo)
        # Parallel workers can finish out of order. Never renumber an outstanding batch.
        used = {p.stem for p in OUT.glob("*.json")}
        for path in sorted(WORK.glob("*.json")):
            if path.stem in used:
                continue
            batch = json.loads(path.read_text())
            used.add(path.stem)
            if batch["prompt"] != prompt or any(pending.get(k) != h for k, h in batch["items"]):
                continue
            write_once(path.with_suffix(".txt"), input_text(batch["items"], items))
            for k, _ in batch["items"]:
                del pending[k]
            print(path.stem)
        todo = list(pending.items())
        start = 1 + max(map(int, used), default=0)
        for n, pos in enumerate(range(0, len(todo), 50), start):
            group = todo[pos:pos + 50]
            name = f"{n:04d}"
            write_once(WORK / (name + ".json"), dump({"prompt": prompt, "items": group}))
            write_once(WORK / (name + ".txt"), input_text(group, items))
            print(name)
    elif todo:
        raise SystemExit(1)
    elif cmd == "export":
        print(dump({"model": MODEL, "prompt": prompt, "products": {
            k: enrich(current[k], items[k]) for k in items
        }}))


if __name__ == "__main__":
    main(*sys.argv[1:])
