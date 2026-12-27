#!/usr/bin/env python3
"""Download from Open Food Facts what says how products are kept.

    python3 -I scripts/storage.py fetch CODES.json DIR

CODES.json is a list of barcodes, in order of priority (list them with
`mix run --no-start scripts/storage.exs codes > CODES.json`: vegetables,
legumes and soups first). Each answer is added to DIR/one.jsonl as a line
{"asked": code, "product": {...} or null}; a new run skips the codes already
there. One request every 0.7 seconds. Then build priv/storage.json with
`mix run --no-start scripts/storage.exs build DIR`.
"""

import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

FIELDS = ",".join(
    "code categories_tags packaging_tags conservation_conditions conservation_conditions_it "
    "packaging_text_it product_name_it product_name rev".split()
)
URL = "https://world.openfoodfacts.org/api/v2/product/{}?fields={}"


def fetch(codes, folder):
    folder.mkdir(parents=True, exist_ok=True)
    out = folder / "one.jsonl"
    seen = set()
    if out.exists():
        seen = {json.loads(line)["asked"] for line in out.open()}
    failures = 0
    with out.open("a") as file:
        for code in codes:
            if code in seen or not code.isdigit():
                continue
            seen.add(code)
            start = time.time()
            request = urllib.request.Request(
                URL.format(code, FIELDS), headers={"User-Agent": "CatalogCheck/1.0"}
            )
            try:
                product = json.load(urllib.request.urlopen(request, timeout=30)).get("product")
                failures = 0
            except urllib.error.HTTPError as error:
                if error.code != 404:
                    failures += 1
                    if failures > 8:
                        sys.exit(f"Stopped after repeated errors ({error.code}). Run again later.")
                    time.sleep(min(30 * failures, 300))
                    continue
                product = None
            except (OSError, ValueError):
                time.sleep(10)
                continue
            file.write(json.dumps({"asked": code, "product": product}) + "\n")
            file.flush()
            time.sleep(max(0, 0.7 - (time.time() - start)))


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] != "fetch":
        sys.exit(__doc__)
    fetch(json.loads(Path(sys.argv[2]).read_text()), Path(sys.argv[3]))
