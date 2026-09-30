#!/usr/bin/env python3
"""Recompute the fixed 40-frame pressure summaries from original NDJSON records."""
import json
import math
import statistics
from pathlib import Path

HERE = Path(__file__).resolve().parent
REFERENCE = HERE / "bunny-ground-angle90-036-hold60.ndjson"
RUNS = {
    "release": HERE / "current-release-2026-09-30" / "bunny-ground-angle90-036-frame40.ndjson",
    "fullGradientRender": HERE / "current-full-gradient-render" / "bunny-ground-angle90-036-frame40.ndjson",
    "localCurvaturePrecision": HERE / "current-local-curvature-precision" / "bunny-ground-angle90-036-frame40.ndjson",
}

def rows(path):
    return [json.loads(line) for line in path.read_text().splitlines() if line.strip()]

reference = {row["frame"]: row for row in rows(REFERENCE) if row.get("kind") == "frame"}
result = {
    "method": "Recomputed from raw per-frame NDJSON; no summary values copied from prior reports",
    "timingMetric": "Date wall-clock interval around scene.step and per-frame metric extraction; file serialization/write is after timer; not CPU time or GUI FPS",
    "scenario": {"shape": "bunny", "speedMetersPerSecond": 0.36, "rotationDegrees": 90, "dtSeconds": 1 / 60, "ground": True, "requestedFrames": 40},
    "runs": {},
}
for label, path in RUNS.items():
    all_rows = rows(path)
    frames = [row for row in all_rows if row.get("kind") == "frame"]
    time_key = "dateWallSeconds" if "dateWallSeconds" in frames[0] else "cpuSeconds"
    times = [row[time_key] for row in frames]
    state_keys = ("splitCount", "frozenIslands", "deferrals", "windowPairReading", "worldTime")
    differences = {key: [] for key in state_keys}
    boundary_errors = []
    for frame in frames:
        old = reference[frame["frame"]]
        boundary_errors.append(max(math.dist(a, b) for a, b in zip(frame["boundary"], old["boundary"])))
        for key in state_keys:
            if frame[key] != old[key]:
                differences[key].append({"frame": frame["frame"], "reference": old[key], "candidate": frame[key]})
    result["runs"][label] = {
        "sourceFile": str(path.relative_to(HERE)),
        "completeRecord": all_rows[-1].get("kind") == "complete",
        "frames": len(frames),
        "wallTimeSumSeconds": sum(times),
        "wallTimeMedianSeconds": statistics.median(times),
        "wallTimeMaximumSeconds": max(times),
        "maximumFrameNumber": frames[times.index(max(times))]["frame"],
        "totalSplitCount": sum(row["splitCount"] for row in frames),
        "totalFrozenIslands": sum(row["frozenIslands"] for row in frames),
        "totalDeferrals": sum(row["deferrals"] for row in frames),
        "maximumBoundaryPointDifferenceToReleaseReferenceMeters": max(boundary_errors),
        "stateDifferencesToReleaseReference": differences,
        "lastFrameContactDetailsCount": len(frames[-1]["contactDetails"]),
    }
precision = result["runs"]["localCurvaturePrecision"]
for label in ("release", "fullGradientRender"):
    previous = result["runs"][label]
    precision["wallTimeSumChangeVs" + label[0].upper() + label[1:]] = precision["wallTimeSumSeconds"] - previous["wallTimeSumSeconds"]
    precision["wallTimeSumReductionPercentVs" + label[0].upper() + label[1:]] = 100 * (1 - precision["wallTimeSumSeconds"] / previous["wallTimeSumSeconds"])
precision_frames = [row for row in rows(RUNS["localCurvaturePrecision"]) if row.get("kind") == "frame"]
gradient_frames = [row for row in rows(RUNS["fullGradientRender"]) if row.get("kind") == "frame"]
precision["maximumBoundaryPointDifferenceToFullGradientCandidateMeters"] = max(
    max(math.dist(a, b) for a, b in zip(candidate["boundary"], previous["boundary"]))
    for candidate, previous in zip(precision_frames, gradient_frames)
)
precision["stateDifferencesToFullGradientCandidate"] = {
    key: [candidate["frame"] for candidate, previous in zip(precision_frames, gradient_frames) if candidate[key] != previous[key]]
    for key in ("splitCount", "frozenIslands", "deferrals", "windowPairReading", "worldTime")
}
out = HERE / "current-local-curvature-precision" / "comparison-summary.json"
out.write_text(json.dumps(result, indent=2) + "\n")
print(json.dumps(result, indent=2))
