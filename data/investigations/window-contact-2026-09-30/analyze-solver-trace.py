#!/usr/bin/env python3
"""Summarize per-solve row growth, Newton correction, accepted steps and rejected energy trials."""
import json
import sys
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent
name = sys.argv[1] if len(sys.argv) > 1 else "bunny-ground-angle90-036-first-slow-trace"
path = HERE / (name + "-outer.ndjson")
solves = []
current = None
for line in path.read_text().splitlines():
    row = json.loads(line)
    if row["kind"] == "outer-start" and row["outer"] == 0:
        current = {"solveIndex": len(solves), "worldTime": row["worldTime"], "h": row["h"], "bodies": row["bodies"], "startedUTC": row["utc"], "outerStarts": [], "linears": [], "outerEnds": [], "candidates": [], "trialCount": 0, "rejectedTrials": 0}
        solves.append(current)
    if current is None:
        continue
    if row["kind"] == "outer-start":
        current["outerStarts"].append(row)
    elif row["kind"] == "linear":
        current["linears"].append(row)
    elif row["kind"] == "outer-end":
        current["outerEnds"].append(row)
    elif row["kind"] == "candidate":
        current["candidates"].append(row)
    elif row["kind"] == "trial":
        current["trialCount"] += 1
        current["rejectedTrials"] += not row["accepted"]
    current["finishedUTC"] = row["utc"]
for solve in solves:
    solve["outerCount"] = len(solve["outerStarts"])
    solve["maximumLowRankRows"] = max(row["lowRankRows"] for row in solve["outerStarts"])
    solve["maximumExternalRows"] = max(row["externalRows"] for row in solve["outerStarts"])
    solve["maximumFrictionRows"] = max(row["frictionRows"] for row in solve["outerStarts"])
    solve["lastLinear"] = solve["linears"][-1] if solve["linears"] else None
    solve["lastEnd"] = solve["outerEnds"][-1] if solve["outerEnds"] else None
summary = {"source": path.name, "solveCount": len(solves), "solves": solves}
new = HERE / (name + ".ndjson")
old = HERE / "bunny-ground-angle90-036-hold60.ndjson"
if new.exists() and old.exists():
    before = [json.loads(line) for line in old.read_text().splitlines()]
    after = [json.loads(line) for line in new.read_text().splitlines()]
    before = {row["frame"]: row for row in before if row["kind"] == "frame"}
    after = {row["frame"]: row for row in after if row["kind"] == "frame"}
    changed = []
    maximumPointDelta = 0
    fields = ["boundary", "centroid", "worldTime", "splitCount", "frozenIslands", "deferrals", "windowPairReading"]
    for i, row in after.items():
        mismatched = [field for field in fields if row[field] != before[i][field]]
        maximumPointDelta = max(maximumPointDelta, max(math.dist(a, b) for a, b in zip(row["boundary"], before[i]["boundary"])))
        if mismatched:
            changed.append({"frame": i, "fields": mismatched})
    summary["observationOnlyDifferential"] = {"comparedFrames": len(after), "exactGeometryAndStateDifferences": changed, "maximumBoundaryPointDeltaMeters": maximumPointDelta}
(HERE / (name + "-summary.json")).write_text(json.dumps(summary, indent=2) + "\n")
for solve in solves[-8:]:
    print(solve["solveIndex"], solve["worldTime"], solve["outerCount"], "rows", solve["maximumLowRankRows"], "friction", solve["maximumFrictionRows"], "rejected", solve["rejectedTrials"], "last", solve["lastLinear"])
