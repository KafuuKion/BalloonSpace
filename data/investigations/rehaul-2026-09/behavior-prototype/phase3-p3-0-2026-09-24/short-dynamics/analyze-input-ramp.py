#!/usr/bin/env python3
"""analyze-input-ramp.py: summarizes results-{drag,fill}-{hold,ramp}.ndjson (and the -R60 difference-rule runs) into
short-dynamics-summary.json.
Reading per piece: grab force magnitude (N) for drag, cavity residual A(x1) - A_goal(f1) (m^2) for fill. Windows: the
first frame, the command steady window (frames 11-60), the first frame without command (61) and the last frame."""
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
summary = {}
for mode, key in (("drag", "grabForceNewton"), ("fill", "areaResidualSquareMeters")):
    for schedule in ("hold", "ramp"):
        run = f"{mode}-{schedule}"
        lines = [json.loads(l) for l in (HERE / f"results-{run}.ndjson").read_text().splitlines()]
        header = lines[0]
        frames = [l for l in lines if l["kind"] == "frame"]
        tail = lines[-1]
        series = [[p[key] for p in f["pieces"]] for f in frames]
        steady = series[10:60]
        excess = [s[0] - s[1] for s in steady]
        work = sum(p["gasInputWorkJ"] + p["handWorkJ"] for f in frames for p in f["pieces"])
        summary[run] = {
            "sourceCommit": header["sourceCommit"], "taskID": header["taskID"], "frames": len(frames), "status": tail["status"],
            "splits": sum(f["splits"] for f in frames),
            "maxStrictSelfCrossings": max(f["strictSelfCrossings"] for f in frames),
            "maxInvertedTriangles": max(f["invertedTriangles"] for f in frames),
            "minimumTriangleAreaRatio": min(f["minimumTriangleAreaRatio"] for f in frames),
            "reading": key,
            "firstFramePieces": series[0],
            "steadyMeanPiece1": sum(s[0] for s in steady) / len(steady),
            "steadyMeanPiece2": sum(s[1] for s in steady) / len(steady),
            "steadyMeanAbsPiece1MinusPiece2": sum(abs(e) for e in excess) / len(excess),
            "steadyMaxAbsPiece1MinusPiece2": max(abs(e) for e in excess),
            "maxAbsReading": max(abs(x) for s in series for x in s),
            "frame61Pieces": series[60],
            "lastFramePieces": series[-1],
            "finalCentroid": frames[-1]["centroid"],
            "finalCentroidVelocity": frames[-1]["centroidVelocity"],
            "finalFill": frames[-1]["pieces"][-1]["fill"],
            "inputWorkJ": work,
            "finalEnergyResidualJ": frames[-1]["energyResidualJ"],
            "residualOverInput": frames[-1]["energyResidualJ"] / work if work else None,
            "meanFrameCPUSeconds": sum(f["cpuSeconds"] for f in frames) / len(frames),
        }
    hold, ramp = summary[f"{mode}-hold"], summary[f"{mode}-ramp"]
    summary[f"{mode}-holdMinusRamp"] = {
        "finalCentroidDifference": [a - b for a, b in zip(hold["finalCentroid"], ramp["finalCentroid"])],
    }
# The same runs with the design 0.4 difference rule (red control R60, run-input-ramp.sh with RED=R60): booked input and
# final residual only.
for run in ("drag-hold", "drag-ramp", "fill-hold", "fill-ramp"):
    lines = [json.loads(l) for l in (HERE / f"results-{run}-R60.ndjson").read_text().splitlines()]
    frames = [l for l in lines if l["kind"] == "frame"]
    summary[f"{run}-differenceRule"] = {
        "sourceCommit": lines[0]["sourceCommit"], "taskID": lines[0]["taskID"], "frames": len(frames), "status": lines[-1]["status"],
        "inputWorkJ": sum(p["gasInputWorkJ"] + p["handWorkJ"] for f in frames for p in f["pieces"]),
        "finalEnergyResidualJ": frames[-1]["energyResidualJ"],
    }
(HERE / "short-dynamics-summary.json").write_text(json.dumps(summary, indent=1, sort_keys=True) + "\n")
for run, value in summary.items():
    print(run, json.dumps(value, sort_keys=True))
