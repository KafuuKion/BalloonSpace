#!/usr/bin/env python3
"""newton-budget 2026-09-24 (task NB, review B3): does the red control RN5 (extendedOuterIterations counts only the last
island solve of a segment) change the per-segment value on a fixture? Replayed on the census of a run: for every segment
(committed or failed) the correct value sum_i max(0, outers_i - B) over all island solves, and the RN5 value
max(0, outers_last - B). Reports the segments where they differ, the first one (t0), and the per-segment island counts.
Usage: rn5sim.py [--until T] <label>/<run> ...
"""
import json, os, sys

R = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-budget", "results")
B = 8
args = sys.argv[1:]
until = None
if args and args[0] == "--until": until = float(args[1]); args = args[2:]
for spec in args:
    segments = differ = 0
    first = None
    extended = 0
    for line in open(os.path.join(R, spec + ".census.ndjson")):
        s = json.loads(line)
        if s["kind"] not in ("commit", "fail"): continue
        if until is not None and s["t0"] >= until: break
        segments += 1
        outers = [x["outers"] for x in s["islands"]]
        correct = sum(max(0, k - B) for k in outers)
        rn5 = max(0, outers[-1] - B) if outers else 0
        extended += correct > 0
        if correct != rn5:
            differ += 1
            if first is None: first = (round(s["t0"], 5), s["kind"], outers, correct, rn5)
    print(f"{spec}{'' if until is None else f' (t0 < {until})'}: segments {segments}, with extensions {extended}, "
          f"RN5 differs in {differ}; first {first}")
