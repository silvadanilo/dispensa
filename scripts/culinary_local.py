#!/usr/bin/env python3
"""Produce review proposals from a locally installed Ollama model."""

import argparse
import fcntl
import json
import os
import re
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise ValueError("Redirect non consentito")


OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())
MAX_BYTES = 2 * 1024 * 1024
KEYS = {"id", "fingerprint", "roles", "state", "technique", "missing", "evidence", "confidence"}


def api(port, path, body=None, timeout=120):
    url = f"http://127.0.0.1:{port}{path}"
    data = None if body is None else json.dumps(body, ensure_ascii=False).encode()
    request = urllib.request.Request(url, data=data, headers={"Content-Type": "application/json"})
    with OPENER.open(request, timeout=timeout) as response:
        payload = response.read(MAX_BYTES + 1)
    if len(payload) > MAX_BYTES:
        raise ValueError("Risposta troppo grande")
    return json.loads(payload)


def check_model(port, model, timeout):
    if not re.fullmatch(r"[A-Za-z0-9._-]+(?::[A-Za-z0-9._-]+)?", model) or "cloud" in model.lower():
        raise ValueError("Indicare un modello locale non cloud")
    models = api(port, "/api/tags", timeout=timeout)["models"]
    names = {model, model + ":latest"} if ":" not in model else {model}
    installed = [m for m in models if m.get("name") in names or m.get("model") in names]
    if not installed or any(m.get("remote_model") or m.get("remote_host") for m in installed):
        raise ValueError("Modello non presente localmente")


def read_rows(path):
    rows = {}
    with path.open(encoding="utf-8") as source:
        for number, line in enumerate(source, 1):
            row = json.loads(line)
            if not isinstance(row, dict) or not isinstance(row.get("id"), str) or not re.fullmatch(
                r"[a-f0-9]{64}", row.get("fingerprint", "")
            ):
                raise ValueError(f"Riga {number} senza identità valida in {path}")
            key = row["id"]
            if key in rows:
                raise ValueError(f"ID duplicato in {path}: {key}")
            rows[key] = row
    return rows


def validate_identity(request, response):
    if not isinstance(response, dict) or set(response) != KEYS:
        raise ValueError("Schema di risposta non valido")
    if any(response[k] != request[k] for k in ("id", "fingerprint")):
        raise ValueError("Identità di risposta non valida")
    if not all(isinstance(response[k], list) and all(isinstance(v, str) for v in response[k])
               for k in ("roles", "missing", "evidence")):
        raise ValueError("Liste di risposta non valide")
    if response["state"] not in ("pronto", "cotto", "secco", "surgelato", "crudo", "da_cuocere", "ignoto"):
        raise ValueError("Stato non valido")
    if response["confidence"] not in ("low", "medium", "high"):
        raise ValueError("Confidenza non valida")
    if response["technique"] is not None and not isinstance(response["technique"], str):
        raise ValueError("Tecnica non valida")
    return response


def generate(port, model, prompt, request, timeout):
    output = api(port, "/api/generate", {
        "model": model,
        "system": prompt,
        "prompt": json.dumps(request, ensure_ascii=False),
        "format": "json",
        "stream": False,
        "options": {"temperature": 0},
    }, timeout)
    response = json.loads(output["response"])
    return validate_identity(request, response)


def checkpoint(path, rows):
    # Replace the complete file under the lock, so interrupted runs never
    # leave a partial JSON line. The completed rows can be replayed safely.
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as dest:
        temporary = Path(dest.name)
        try:
            for row in rows.values():
                dest.write(json.dumps(row, ensure_ascii=False, allow_nan=False) + "\n")
            dest.flush()
            os.fsync(dest.fileno())
        except BaseException:
            temporary.unlink(missing_ok=True)
            raise
    try:
        os.replace(temporary, path)
    finally:
        temporary.unlink(missing_ok=True)


def process(args, caller=generate, model_check=check_model):
    requests = read_rows(args.requests)
    prompt = args.prompt.read_text(encoding="utf-8")
    if args.requests.resolve() == args.responses.resolve():
        raise ValueError("I file di richiesta e risposta devono essere distinti")
    if args.prompt.resolve() == args.responses.resolve():
        raise ValueError("Il file del prompt deve essere distinto dalle risposte")
    args.responses.parent.mkdir(parents=True, exist_ok=True)
    lock_path = args.responses.with_name(args.responses.name + ".lock")
    with lock_path.open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        rows = read_rows(args.responses) if args.responses.exists() else {}
        for key, row in rows.items():
            if key not in requests or row["fingerprint"] != requests[key]["fingerprint"]:
                raise ValueError(f"Risposta obsoleta o estranea per {key}. Usare un nuovo file di risposte")
            validate_identity(requests[key], row)
        pending = [row for key, row in requests.items() if key not in rows]
        if not pending:
            return 0
        model_check(args.port, args.model, args.timeout)
        failures = 0
        for request in pending:
            for attempt in range(args.retries + 1):
                try:
                    response = validate_identity(request, caller(args.port, args.model, prompt, request, args.timeout))
                    break
                except (OSError, ValueError, KeyError, TypeError) as error:
                    print(f"{request['id']}, tentativo {attempt + 1}: {error.__class__.__name__}", file=sys.stderr)
                    if attempt < args.retries:
                        time.sleep(min(2 ** attempt, 10))
            else:
                failures += 1
                continue
            rows[request["id"]] = response
            checkpoint(args.responses, rows)
        print(f"Completate {len(rows)}/{len(requests)}, errori {failures}", file=sys.stderr)
        return int(failures > 0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("requests", type=Path)
    parser.add_argument("responses", type=Path)
    parser.add_argument("--prompt", type=Path, required=True)
    parser.add_argument("--model", required=True)
    parser.add_argument("--port", type=int, default=11434, choices=range(1, 65536), metavar="PORT")
    parser.add_argument("--timeout", type=int, default=120)
    parser.add_argument("--retries", type=int, choices=range(0, 6), default=2)
    args = parser.parse_args()
    if args.timeout <= 0:
        parser.error("--timeout deve essere positivo")
    try:
        return process(args)
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"Errore: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
