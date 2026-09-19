#!/usr/bin/env python3
"""Recompute hold displacement second-difference RMS from probe vertex CSV.

The CSV has no per-vertex masses, so this intentionally reports non-weighted
RMS. It must not be compared as the XCTest mass-weighted metric.
"""
import csv
import math
import sys
from pathlib import Path

if len(sys.argv) != 2:
    raise SystemExit(f"usage: {Path(sys.argv[0]).name} VERTICES.csv")
rows = []
with open(sys.argv[1], newline="") as f:
    for row in csv.DictReader(f):
        if row["phase"] == "hold":
            rows.append(row)
frames = {}
for row in rows:
    frames.setdefault(int(row["frame"]), {})[int(row["vertex"])] = (
        float(row["aligned_displacement_x_m"]),
        float(row["aligned_displacement_y_m"]),
    )
keys = sorted(frames)
values = []
for a, b, c in zip(keys, keys[1:], keys[2:]):
    if c != b + 1 or b != a + 1:
        continue
    vertices = set(frames[a]) & set(frames[b]) & set(frames[c])
    if not vertices:
        continue
    sq = 0.0
    for v in vertices:
        p0, p1, p2 = frames[a][v], frames[b][v], frames[c][v]
        dx = p2[0] - 2 * p1[0] + p0[0]
        dy = p2[1] - 2 * p1[1] + p0[1]
        sq += dx * dx + dy * dy
    values.append(math.sqrt(sq / len(vertices)))
print(f"frames={len(keys)} unweighted_second_difference_rms_max_m={max(values, default=0.0):.12g}")
