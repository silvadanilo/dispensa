#!/usr/bin/env python3
"""Balance all ExUnit test files using durations from a complete serial run."""

import argparse
import json
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
TIMINGS = ROOT / "scripts/test_partition_times.json"


def test_files():
    return sorted(path.relative_to(ROOT).as_posix() for path in (ROOT / "test").rglob("*_test.exs"))


def category(path):
    # A file is the unit of assignment, even when it contains several modules.
    cases = re.findall(r"^\s*use ExUnit\.Case\b[^\n]*", (ROOT / path).read_text(), re.M)
    if not cases or not all(re.search(r"\basync:\s*true\b", case) for case in cases):
        return (0, "sync")
    names = {next(iter(re.findall(r"\bgroup:\s*:([a-zA-Z0-9_]+)", case)), None) for case in cases}
    if len(names) != 1:
        return (0, "sync")
    name = names.pop()
    return (1, name) if name else (2, "async")


def partitions(files, timings, count, first_capacity=1.0):
    capacities = [first_capacity] + [1.0] * (count - 1)
    groups = [[] for _ in range(count)]
    total_weights = [0.0] * count
    weights = {path: max(0.05, timings.get(path, 1.0)) for path in files}

    # Sync modules and members of the same ExUnit group have additive costs.
    # Balance those first, then use unrestricted asynchronous modules to
    # equalize the estimated work relative to each runner's capacity.
    categories = {}
    for path in files:
        categories.setdefault(category(path), []).append(path)

    for key in sorted(categories):
        category_weights = [0.0] * count
        primary_weights = total_weights if key == (2, "async") else category_weights
        for path in sorted(categories[key], key=lambda path: (-weights[path], path)):
            index = min(
                range(count),
                key=lambda i: (primary_weights[i] / capacities[i], total_weights[i] / capacities[i], i),
            )
            groups[index].append(path)
            category_weights[index] += weights[path]
            total_weights[index] += weights[path]

    return [sorted(group) for group in groups]


def record(trace, files):
    """Refresh estimates from `mix test --seed 0 --trace` with zero failures."""
    text = trace.read_text()
    summary = re.search(r"^([0-9]+) tests?, 0 failures\s*$", text, re.M)
    measured = re.findall(r"^PARTITION_TIMING (test/.+_test\.exs) (\d+) (\d+)$", text, re.M)

    if measured:
        if not re.search(r"^PARTITION_TIMINGS max_cases=1$", text, re.M):
            raise SystemExit("Expected module timings from a serial ExUnit run")
        totals = {file: int(microseconds) / 1_000_000 for file, _, microseconds in measured}
        completed = sum(int(tests) for _, tests, _ in measured)
        if len(totals) != len(measured):
            raise SystemExit("Duplicate file timings")
    else:
        # Older serial traces measure individual tests rather than module setup.
        totals = {}
        current = None
        completed = 0

        for line in text.splitlines():
            module = re.fullmatch(r"\S+ \[(test/.+_test\.exs)\]", line)
            if module:
                current = module[1]
                totals.setdefault(current, 0.0)

            test = re.fullmatch(r"\s*\* test .+ \(([\d.]+)ms\) \[L#\d+\]", line)
            if test and current:
                totals[current] += float(test[1]) / 1000
                completed += 1

    if not summary or completed != int(summary[1]) or set(totals) != set(files):
        raise SystemExit("Expected a complete successful serial ExUnit trace of all test files")

    timings = {path: round(totals[path], 3) for path in files}
    TIMINGS.write_text(json.dumps(timings, indent=2, sort_keys=True) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    split = commands.add_parser("split", help="Print the test paths assigned to one runner")
    split.add_argument("partition", type=int)
    split.add_argument("count", type=int)
    split.add_argument(
        "--first-capacity", type=float, default=1.0,
        help="Relative work capacity of the first runner (default: 1.0)",
    )
    update = commands.add_parser("record", help="Refresh the measured durations")
    update.add_argument("trace", type=Path)
    args = parser.parse_args()
    files = test_files()

    if args.command == "record":
        record(args.trace, files)
    else:
        if not 1 <= args.partition <= args.count <= len(files):
            parser.error("Require 1 <= partition <= count <= number of test files")
        if not 0 < args.first_capacity <= 1:
            parser.error("Require 0 < first-capacity <= 1")
        timings = json.loads(TIMINGS.read_text())
        group = partitions(files, timings, args.count, args.first_capacity)[args.partition - 1]
        if not group:
            parser.error("Empty partition")
        print("\n".join(group))


if __name__ == "__main__":
    main()
