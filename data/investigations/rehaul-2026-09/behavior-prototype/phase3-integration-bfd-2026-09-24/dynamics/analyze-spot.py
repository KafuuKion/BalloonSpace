#!/usr/bin/env python3
"""Spot-check summary (P3-INTEG-BFD) of results-ball-phi0.ndjson and results-ball.ndjson (GD7 with default friction at
phi_f = 0 and at the World default drag): completion, splits, crossings, inverted triangles, the one-ledger residual and
its rows (summary of the ACD analyze-integration.py), contact spans (pair distance below the barrier activation 1e-5 m),
A's displacement, B's rotation range and the minimum gaps. Writes spot-summary.json and prints it. Optional arguments
after the directory: the output file name and the runs (spot-attribution.sh: spot-attribution.json over the four runs)."""
import importlib.util, json, math, os, sys
here = sys.argv[1]
output = sys.argv[2] if len(sys.argv) > 2 else "spot-summary.json"
runs = tuple(sys.argv[3:]) or ("ball-phi0", "ball")
spec = importlib.util.spec_from_file_location("acd", os.path.join(here, "../../phase3-integration-acd-2026-09-24/dynamics/analyze-integration.py"))
source = open(spec.origin).read().split("\ndef combo(")[0]
acd = {}
exec(source, acd)
out = {}
for run in runs:
    header, rows = acd["load"](os.path.join(here, "results-%s.ndjson" % run))
    s = acd["summary"](header, rows)
    spans, previous = [], False
    for r in rows:
        inside = r.get("pairDistance") is not None and r["pairDistance"] < acd["BARRIER_ACTIVATION"]
        if inside and not previous: spans.append([r["time"], r["time"]])
        if inside: spans[-1][1] = r["time"]
        previous = inside
    s["contactSpans"] = spans
    a0, a1 = rows[0]["centroids"][0], rows[-1]["centroids"][0]
    s["aDisplacementMm"] = [1e3 * (a1[0] - a0[0]), 1e3 * (a1[1] - a0[1])]
    rot = [math.degrees(r["handledRotation"]) for r in rows if r.get("hands")]
    s["bRotationDegDuringDrag"] = [min(rot), max(rot)] if rot else None
    s["bEndMinusAxMm"] = 1e3 * (rows[-1]["centroids"][1][0] - rows[-1]["centroids"][0][0])
    for k in ("sourceCommit", "startedAt", "meanCPUms"): s.pop(k, None)
    out[run] = s
open(os.path.join(here, output), "w").write(json.dumps(out, indent=1, sort_keys=True) + "\n")
for run, s in out.items():
    print(run, json.dumps({k: s[k] for k in ("steps", "splits", "maxCrossings", "maxInverted", "residualJ", "rowsJ", "contactSpans", "aDisplacementMm", "bRotationDegDuringDrag", "minimumCrossGapMin", "minimumGroundGapMin", "bEndMinusAxMm") if k in s}))
