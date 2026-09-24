#!/usr/bin/env python3
"""newton-budget 2026-09-24 (task NB, review B1): per-frame increments of the P3-A runner's cumulative energyResidualJ.

energyResidualJ in a FrictionMain record is cumulative ((mechanical - E0) + (stored - stored0) + drag + material + friction
- work - hand - frictionInput). This script differences it frame by frame and reports, per run: frames with a positive
increment, the largest positive increment, the final cumulative residual, and the NB5 check of the design (cumulative
residual <= 0 and every positive per-frame increment <= NB5_JUMP, default 1e-4 J).

Usage: ledgerstep.py [--jump J] [--frames N] <label>/<run> ...   (paths relative to $TMPDIR/balloon-v2-newton-budget/results,
       or absolute .ndjson paths); --frames limits the check to the first N frames (NB1 uses 80).
"""
import json, os, sys

R = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-budget", "results")
args = sys.argv[1:]
jump, frames = 1e-4, None
while args and args[0].startswith("--"):
    if args[0] == "--jump": jump = float(args[1]); args = args[2:]
    elif args[0] == "--frames": frames = int(args[1]); args = args[2:]
    else: sys.exit(f"unknown option {args[0]}")

def load(spec):
    path = spec if spec.endswith(".ndjson") else os.path.join(R, spec + ".ndjson")
    rows = [json.loads(line) for line in open(path)]
    return [r for r in rows if r.get("kind") != "header"]

print(f"NB5 jump threshold {jump:g} J" + (f", first {frames} frames" if frames else ""))
for spec in args:
    records = load(spec)
    if frames: records = records[:frames]
    previous, increments = 0.0, []
    for r in records:
        increments.append((r["frame"], r["energyResidualJ"] - previous, r["storedEnergyJ"]))
        previous = r["energyResidualJ"]
    positive = [(f, d, s) for f, d, s in increments if d > 0.0]
    largest = max(positive, key=lambda x: x[1], default=(None, 0.0, 0.0))
    over = [f for f, d, _ in positive if d > jump]
    final = records[-1]["energyResidualJ"] if records else 0.0
    ok = final <= 0.0 and not over
    print(f"{spec}: frames {len(records)} last {records[-1]['frame'] if records else '-'} positive {len(positive)} "
          f"max +{largest[1]:.3g} J (frame {largest[0]}, stored {largest[2]:.3g} J) final {final:.4g} J "
          f"over-threshold {over} NB5 {'PASS' if ok else 'FAIL'}")
