#!/usr/bin/env python3
"""Summarize per-control compile and execution costs from red_runner.py TSV files."""

import csv
from collections import defaultdict
from pathlib import Path
import statistics
import sys


def percentile(values: list[float], p: float) -> float:
    sorted_values = sorted(values)
    if not sorted_values:
        return 0.0
    index = (len(sorted_values) - 1) * p
    lower = int(index)
    upper = min(lower + 1, len(sorted_values) - 1)
    return sorted_values[lower] + (sorted_values[upper] - sorted_values[lower]) * (index - lower)


def main() -> None:
    for filename in sys.argv[1:]:
        with Path(filename).open() as handle:
            rows = list(csv.DictReader(handle, delimiter="\t"))
        print(f"{filename}: {len(rows)} controls")
        groups = defaultdict(list)
        groups["all"] = rows
        for row in rows:
            groups[row["patch_target"]].append(row)
        for name, items in groups.items():
            print(f"  {name} n={len(items)}")
            for key in ("compile_s", "run_s", "total_s"):
                numbers = [float(item[key]) for item in items]
                print(f"    {key}: median={statistics.median(numbers):.3f} p90={percentile(numbers, 0.9):.3f} max={max(numbers):.3f} sum={sum(numbers):.3f}")


if __name__ == "__main__":
    main()
