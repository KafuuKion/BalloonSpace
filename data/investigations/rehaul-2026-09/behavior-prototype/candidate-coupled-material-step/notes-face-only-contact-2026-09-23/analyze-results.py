#!/usr/bin/env python3
"""Compare the saved face-only notes gesture with the existing fixed-support run."""

import json
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent
OLD = HERE.parent / "notes-boundary-integrated-contact-2026-09-23/full-results.json"
NEW = HERE / "full-results.json"
FRAMES = (0, 12, 24, 264, 265, 266, 267, 384)


def summarize(path):
    report = json.loads(path.read_text())
    frames = report["frames"]
    start = frames[0]["grabPositionMeters"]
    drag_direction = report["dragDirection"]
    supports = report["fixedSupportVertices"]
    initial_positions = frames[0]["positionsMeters"]
    keyframes = {}
    for number in FRAMES:
        frame = frames[number]
        positions = frame.get("positionsMeters")
        keyframes[str(number)] = {
            "grabDisplacementFromInitialMeters": math.dist(frame["grabPositionMeters"], start),
            "grabProjectionAlongDragFromInitialMeters": sum((frame["grabPositionMeters"][axis] - start[axis]) * drag_direction[axis] for axis in (0, 1)),
            "grabReactionForceNewtons": frame.get("grabReactionForceNewtons"),
            "grabFollowingErrorMeters": frame.get("grabFollowingErrorMeters"),
            "boundaryRigidRemovedDeformationMeters": frame["boundaryRigidRemovedDeformationMeters"],
            "boundaryResidualSpeedMetersPerSecond": frame["boundaryResidualSpeedMetersPerSecond"],
            "boundarySpeedRMSMetersPerSecond": frame.get("boundarySpeedRMSMetersPerSecond"),
            "boundarySpeedMaxMetersPerSecond": frame.get("boundarySpeedMaxMetersPerSecond"),
            "grabSpeedMetersPerSecond": frame.get("grabSpeedMetersPerSecond"),
            "maximumParticleDisplacementFromFrameEntryMeters": frame["maximumParticleDisplacementFromFrameEntryMeters"],
            "minimumNonAdjacentBoundaryGapMeters": frame["minimumNonAdjacentBoundaryGapMeters"],
            "minimumMaterialJacobian": frame["minimumMaterialJacobian"],
            "fixedSupportDriftMeters": [math.dist(positions[v], initial_positions[v]) for v in supports] if positions is not None else None,
        }
    peak_force = max((f for f in frames if "grabReactionForceNewtons" in f), key=lambda f: f["grabReactionForceNewtons"])
    peak_deformation = max(frames, key=lambda f: f["boundaryRigidRemovedDeformationMeters"])
    min_gap = min(frames, key=lambda f: f["minimumNonAdjacentBoundaryGapMeters"])
    min_j = min(frames, key=lambda f: f["minimumMaterialJacobian"])
    max_move = max(frames, key=lambda f: f["maximumParticleDisplacementFromFrameEntryMeters"])
    return {
        "sourceCommit": report["sourceCommit"],
        "executionStatus": report["executionStatus"],
        "frameCount": len(frames),
        "fixedSupportVertices": supports,
        "grabVertex": report["grabVertex"],
        "peakGrabReactionForce": {"frame": peak_force["frame"], "newtons": peak_force["grabReactionForceNewtons"]},
        "peakRigidRemovedDeformation": {"frame": peak_deformation["frame"], "meters": peak_deformation["boundaryRigidRemovedDeformationMeters"]},
        "minimumBoundaryGap": {"frame": min_gap["frame"], "meters": min_gap["minimumNonAdjacentBoundaryGapMeters"]},
        "minimumMaterialJacobian": {"frame": min_j["frame"], "value": min_j["minimumMaterialJacobian"]},
        "maximumSingleFrameDisplacement": {"frame": max_move["frame"], "meters": max_move["maximumParticleDisplacementFromFrameEntryMeters"]},
        "peakStrictAllCrossings": report["peakStrictAllCrossings"],
        "peakInvertedTriangles": report["peakInvertedTriangles"],
        "releaseEarlyResidualSpeedMeanMetersPerSecond": report.get("releaseEarlyBoundarySpeedMetersPerSecond"),
        "releaseLateResidualSpeedMeanMetersPerSecond": report.get("releaseLateBoundarySpeedMetersPerSecond"),
        "keyframes": keyframes,
    }


result = {
    "date": "2026-09-23",
    "newSource": str(NEW.relative_to(HERE.parent)),
    "existingBaselineSource": str(OLD.relative_to(HERE.parent)),
    "newFaceOnly": summarize(NEW),
    "existingDistanceEdges": summarize(OLD),
}
(HERE / "comparison-summary.json").write_text(json.dumps(result, indent=2) + "\n")
print("wrote comparison-summary.json from two saved full-results.json files")
