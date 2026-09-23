#!/usr/bin/env python3
"""Summarize D1 wall-push NDJSON outputs into wall-push-summary.json (one entry per wall speed)."""
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
summary = {}
for speed in ["0.3", "1.0"]:
    lines = [json.loads(line) for line in (HERE / f"results-{speed}.ndjson").read_text().splitlines()]
    header, frames = lines[0], lines[1:]
    v = header["wallSpeedMetersPerSecond"]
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
    contact_side = [f for f in frames if f.get("contactSideVelocityX") is not None and f["frame"] <= push_frames]
    stop_frame = next(f for f in frames if f["frame"] == push_frames)
    longest = max(episodes, key=lambda e: e[1] - e[0]) if episodes else None
    long_window = [f for f in frames if longest and longest[0] + 5 <= f["frame"] <= longest[1]]
    end = frames[-1]
    summary[speed] = {
        "sourceCommit": header["sourceCommit"],
        "wallSpeedMetersPerSecond": v,
        "totalInertialMassKg": header["totalInertialMassKg"],
        "airDragCoefficient": header["airDragCoefficient"],
        "framesRun": end["frame"],
        "stopReasons": sorted({f["stopReason"] for f in frames}),
        "substepStopReasonCounts": {r: sum(f["substepStopReasons"].count(r) for f in frames) for r in sorted({r for f in frames for r in f["substepStopReasons"]})},
        "splitsTotal": sum(f["splits"] for f in frames),
        "maxSeedRoundsPerSubstep": max(max(f["seedRounds"]) for f in frames),
        "maxSeedConstraintsPerSubstep": max(max(f["seedConstraints"]) for f in frames),
        "substepsWithSeedConstraints": sum(sum(1 for c in f["seedConstraints"] if c > 0) for f in frames),
        "maxOuterIterations": max(max(f["outerIterations"]) for f in frames),
        "maxRelativeLinearResidual": max(f["maxRelativeLinearResidual"] for f in frames),
        "firstContactFrame": contact[0]["frame"] if contact else None,
        "lastContactFrame": last_contact,
        "contactEpisodes": episodes,
        "contactFrames": len(contact),
        "maxExternalRows": max(max(f["externalRows"], f["maxExternalRowsDuringSolve"]) for f in frames),
        "minimumExternalGapDuringContactMeters": min(f["minimumSubstepExternalGapMeters"] for f in contact) if contact else None,
        "centroidVelocityXBeforeContact": next(f for f in frames if f["frame"] == contact[0]["frame"] - 1)["centroidVelocity"][0] if contact else None,
        "peakCentroidVelocityX": max(f["centroidVelocity"][0] for f in frames),
        "peakCentroidVelocityXOverWallSpeed": max(f["centroidVelocity"][0] for f in frames) / v,
        "centroidVelocityXAtWallStop": stop_frame["centroidVelocity"][0],
        "centroidVelocityXFinal": end["centroidVelocity"][0],
        "longestContactEpisode": longest,
        "longestEpisodeCentroidVelocityXRangeAfter5Frames": [min(f["centroidVelocity"][0] for f in long_window), max(f["centroidVelocity"][0] for f in long_window)] if long_window else None,
        "contactSideVelocityFrames": len(contact_side),
        "contactSideVelocityMaxRelativeDeviation": max(abs(f["contactSideVelocityX"] - v) / v for f in contact_side) if contact_side else None,
        "contactSideVelocityMaxRelativeDeviationExcludingEpisodeFirstFrames": max((abs(f["contactSideVelocityX"] - v) / v for f in contact_side if f["frame"] not in [e[0] for e in episodes]), default=None),
        "contactSideVelocityAtEpisodeFirstFrames": [next((f.get("contactSideVelocityX") for f in frames if f["frame"] == e[0]), None) for e in episodes],
        "peakRigidRemovedDeformationRMSMeters": max((f["rigidRemovedDeformationMeters"], f["frame"]) for f in frames),
        "peakRigidRemovedDisplacementMeters": max((f["maxRigidRemovedDisplacementMeters"], f["frame"], f["maxDisplacementOnWallSide"]) for f in frames),
        "finalRigidRemovedDeformationRMSMeters": end["rigidRemovedDeformationMeters"],
        "minimumTriangleAreaRatio": min(f["minimumTriangleAreaRatio"] for f in frames),
        "strictSelfCrossingsMax": max(f["strictSelfCrossings"] for f in frames),
        "wallCrossingsMax": max(f["wallCrossings"] for f in frames),
        "invertedTrianglesMax": max(f["invertedTriangles"] for f in frames),
        "gapAtLastContactMeters": gaps_after[0] if gaps_after else None,
        "gapFinalMeters": end["minimumExternalGapMeters"],
        "gapStrictlyIncreasingAfterLastContact": all(a < b for a, b in zip(gaps_after, gaps_after[1:])),
        "gapAtWallStopMeters": stop_frame["minimumExternalGapMeters"],
        "gapStrictlyIncreasingAfterWallStop": all(a["minimumExternalGapMeters"] < b["minimumExternalGapMeters"] for a, b in zip(frames[push_frames - 1:], frames[push_frames:])),
        "minimumGapBetweenEpisodesMeters": [min(f["minimumExternalGapMeters"] for f in frames if e0[1] < f["frame"] < e1[0]) for e0, e1 in zip(episodes, episodes[1:])],
        "spinAngularVelocityFinal": end["spinAngularVelocity"],
        "cumulativeExternalWorkJ": end["cumulativeExternalWorkJ"],
        "externalWorkAfterWallStopJ": sum(f["externalWorkJ"] for f in frames if f["frame"] > push_frames),
        "cumulativeDragDissipationJ": end["cumulativeDragDissipationJ"],
        "cumulativeMaterialDissipationJ": end["cumulativeMaterialDissipationJ"],
        "finalKineticEnergyJ": end["kineticEnergyJ"],
        "finalStoredEnergyJ": end["storedEnergyJ"],
        "initialStoredEnergyJ": header["initialStoredEnergyJ"],
        "finalEnergyResidualJ": end["energyResidualJ"],
        "finalEnergyResidualOverExternalWork": end["energyResidualJ"] / end["cumulativeExternalWorkJ"] if end["cumulativeExternalWorkJ"] else None,
        "cpuSecondsTotal": sum(f["cpuSeconds"] for f in frames),
        "cpuSecondsMaxFrame": max(f["cpuSeconds"] for f in frames),
    }
(HERE / "wall-push-summary.json").write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n")
print(json.dumps(summary, indent=1, sort_keys=True))
