#!/usr/bin/env python3
"""newton-budget implementation NB-I1: per run the largest centroid distance (m) between two labels over the common
frames, the last frame's stop reason and the crossings (crossBodyCrossings + wallCrossings + strictSelfCrossings summed
over frames) of the candidate. Usage: centroiddiff.py <reference label> <candidate label>"""
import glob, json, math, os, statistics, sys
R = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-impl", "results")
ref, cand = sys.argv[1:3]
worst = []
for p in sorted(glob.glob(f"{R}/{ref}/*.ndjson")):
    if p.endswith(".census.ndjson"): continue
    run = os.path.basename(p)[:-7]
    a = [json.loads(l) for l in open(p)][1:]
    b = [json.loads(l) for l in open(f"{R}/{cand}/{run}.ndjson")][1:]
    d, crossings = 0.0, 0
    for x, y in zip(a, b):
        for bx, by in zip(x["bodies"], y["bodies"]):
            d = max(d, math.dist(bx["centroid"], by["centroid"]))
    for y in b:
        crossings += y.get("crossBodyCrossings", 0) + y.get("wallCrossings", 0) + sum(bb.get("strictSelfCrossings", 0) for bb in y["bodies"])
    worst.append(d)
    print(f"{run}: frames {len(a)}/{len(b)} maxCentroidDiff={d:.3g} m, candidate crossings {crossings}, last stop {b[-1]['stopReason'] if b else '-'}")
print(f"median over {len(worst)} runs {statistics.median(worst):.3g} m, max {max(worst):.3g} m")
