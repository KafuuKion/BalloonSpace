#!/usr/bin/env python3
"""Summarize I1-D3/I1-D4 window-push NDJSON outputs into window-push-summary.json (one entry per run)."""
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
summary = {}
for run in ["corner-0", "corner-0.002", "resize-0.002"]:
    path = HERE / f"results-{run}.ndjson"
    if not path.exists():
        continue
    lines = [json.loads(line) for line in path.read_text().splitlines()]
    header, frames = lines[0], lines[1:]
    push_frames = round(header["pushSeconds"] / header["dt"])
    contact = [f for f in frames if f["externalRows"] > 0 or f["maxExternalRowsDuringSolve"] > 0]
    episodes = []
    for f in contact:
        if episodes and f["frame"] == episodes[-1][1] + 1:
            episodes[-1][1] = f["frame"]
        else:
            episodes.append([f["frame"], f["frame"]])
    last_contact = contact[-1]["frame"] if contact else None
    after = [f for f in frames if last_contact is not None and f["frame"] >= last_contact]
    gaps_after = [f["minimumExternalGapMeters"] for f in after]
    stop_frame = next(f for f in frames if f["frame"] == push_frames)
    end = frames[-1]
    direction = header["pushDirection"]
    along = lambda v: v[0] * direction[0] + v[1] * direction[1]
    summary[run] = {
        "taskID": header["taskID"],
        "sourceCommit": header["sourceCommit"],
        "startedAt": header["startedAt"],
        "mode": header["mode"],
        "cornerRadiusMeters": header["cornerRadiusMeters"],
        "quarterSegments": header["quarterSegments"],
        "targetEdge": header["targetEdge"] if header["mode"] == "corner" else None,
        "targetEdgeNormal": header["targetEdgeNormal"] if header["mode"] == "corner" else None,
        "targetEdgeLengthMeters": header["targetEdgeLengthMeters"] if header["mode"] == "corner" else None,
        "pushFrames": push_frames,
        "framesRun": end["frame"],
        "completed": end["frame"] == round((header["pushSeconds"] + header["observeSeconds"]) / header["dt"]),
        "substepStopReasonCounts": {r: sum(f["substepStopReasons"].count(r) for f in frames) for r in sorted({r for f in frames for r in f["substepStopReasons"]})},
        "splitsTotal": sum(f["splits"] for f in frames),
        "framesWithSplits": [f["frame"] for f in frames if f["splits"] > 0],
        "maxSeedRoundsPerSubstep": max(max(f["seedRounds"]) for f in frames),
        "maxSeedConstraintsPerSubstep": max(max(f["seedConstraints"]) for f in frames),
        "substepsWithSeedConstraints": sum(sum(1 for c in f["seedConstraints"] if c > 0) for f in frames),
        "maxOuterIterations": max(max(f["outerIterations"]) for f in frames),
        "maxRelativeLinearResidual": max(f["maxRelativeLinearResidual"] for f in frames),
        "contactEpisodes": episodes,
        "maxExternalRows": max(max(f["externalRows"], f["maxExternalRowsDuringSolve"]) for f in frames),
        "minimumExternalGapDuringContactMeters": min(f["minimumSubstepExternalGapMeters"] for f in contact) if contact else None,
        "minimumExternalGapFrame": min(contact, key=lambda f: f["minimumSubstepExternalGapMeters"])["frame"] if contact else None,
        "peakDentDepthMeters": max((f["dentDepthMeters"], f["frame"], f["dentVertex"]) for f in frames),
        "peakRigidRemovedDeformationRMSMeters": max((f["rigidRemovedDeformationMeters"], f["frame"]) for f in frames),
        "peakRigidRemovedDisplacementMeters": max((f["maxRigidRemovedDisplacementMeters"], f["frame"]) for f in frames),
        "finalRigidRemovedDeformationRMSMeters": end["rigidRemovedDeformationMeters"],
        "minimumTriangleAreaRatio": min(f["minimumTriangleAreaRatio"] for f in frames),
        "strictSelfCrossingsMax": max(f["strictSelfCrossings"] for f in frames),
        "windowCrossingsMax": max(f["windowCrossings"] for f in frames),
        "boundaryPointsInsideWindowMax": max(f["boundaryPointsInsideWindow"] for f in frames),
        "invertedTrianglesMax": max(f["invertedTriangles"] for f in frames),
        "peakCentroidVelocityAlongPush": max(along(f["centroidVelocity"]) for f in frames),
        "centroidVelocityAtWindowStop": stop_frame["centroidVelocity"],
        "centroidVelocityFinal": end["centroidVelocity"],
        "spinAngularVelocityFinal": end["spinAngularVelocity"],
        "gapAtWindowStopMeters": stop_frame["minimumExternalGapMeters"],
        "gapFinalMeters": end["minimumExternalGapMeters"],
        "gapStrictlyIncreasingAfterLastContact": all(a < b for a, b in zip(gaps_after, gaps_after[1:])),
        "gapStrictlyIncreasingAfterWindowStop": all(a["minimumExternalGapMeters"] < b["minimumExternalGapMeters"] for a, b in zip(frames[push_frames - 1:], frames[push_frames:])),
        "minimumGapAfterLastContactMeters": min(gaps_after[1:]) if len(gaps_after) > 1 else None,
        "windowIntervalSwitchFrames": [f["frame"] for f in frames if f["windowResplits"] > 0],
        "windowNodeCountChanges": [[f["frame"], g["windowNodeCount"], f["windowNodeCount"]] for g, f in zip(frames, frames[1:]) if f["windowNodeCount"] != g["windowNodeCount"]],
        "windowNodeCountFirstFrame": frames[0]["windowNodeCount"],
        "cumulativeResampleEnergyJ": end["cumulativeResampleEnergyJ"],
        "cumulativeExternalWorkJ": end["cumulativeExternalWorkJ"],
        "cumulativePathExternalWorkJ": end["cumulativePathExternalWorkJ"],
        "externalWorkAfterWindowStopJ": sum(f["externalWorkJ"] for f in frames if f["frame"] > push_frames),
        "cumulativeDragDissipationJ": end["cumulativeDragDissipationJ"],
        "cumulativeMaterialDissipationJ": end["cumulativeMaterialDissipationJ"],
        "finalKineticEnergyJ": end["kineticEnergyJ"],
        "finalTranslationalKineticEnergyJ": 0.5 * header["totalInertialMassKg"] * (end["centroidVelocity"][0] ** 2 + end["centroidVelocity"][1] ** 2),
        "impulseWorkAtWindowStopJ": header["speedMetersPerSecond"] * header["totalInertialMassKg"] * along(stop_frame["centroidVelocity"]),
        "finalStoredEnergyJ": end["storedEnergyJ"],
        "finalEnergyResidualJ": end["energyResidualJ"],
        "finalPathEnergyResidualJ": end["pathEnergyResidualJ"],
        "cpuTotalSeconds": sum(f["cpuSeconds"] for f in frames),
        "cpuMaxFrameSeconds": max(f["cpuSeconds"] for f in frames),
        "cpuContactFrameMeanSeconds": sum(f["cpuSeconds"] for f in contact) / len(contact) if contact else None,
        "ledgerCPUTotalSeconds": sum(f["ledgerCPUSeconds"] for f in frames),
        "solveCPUTotalSeconds": sum(f["cpuSeconds"] - f["ledgerCPUSeconds"] for f in frames),
        "solveCPUMaxFrameSeconds": max(f["cpuSeconds"] - f["ledgerCPUSeconds"] for f in frames),
    }
(HERE / "window-push-summary.json").write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n")
print(json.dumps(summary, indent=2, sort_keys=True))
