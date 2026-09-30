#!/usr/bin/env python3
"""Reproduce the archived startup profile comparison using nearest-rank percentiles."""
import csv
import json
import math
from pathlib import Path

root = Path(__file__).resolve().parents[3]
directory = root / "data/investigations/startup-2026-09-30"
results = {}
for filename in ["profile-before-single-thread.csv", "profile-single-thread-existing-binary.csv"]:
    with (directory / filename).open() as handle:
        rows = list(csv.DictReader(handle))
    stats = {"frames": len(rows)}
    for field in ["wall_ms", "solver_ms"]:
        values = sorted(float(row[field]) for row in rows)
        stats[field] = {"p50": values[math.ceil(0.5 * len(values)) - 1],
                        "p95": values[math.ceil(0.95 * len(values)) - 1],
                        "maximum": max(values)}
    results[filename] = stats
output = directory / "profile-single-thread-existing-binary-summary.json"
output.write_text(json.dumps(results, indent=2) + "\n")
print(json.dumps(results))
