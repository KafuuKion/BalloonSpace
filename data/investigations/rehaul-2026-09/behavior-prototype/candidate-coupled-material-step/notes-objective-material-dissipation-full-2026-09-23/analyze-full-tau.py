#!/usr/bin/env python3
"""Analyze the saved full tau run against archived no-tau D without new physics."""
import json
import math
import statistics
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[5]
asset = json.loads((ROOT / "Resources/meshes/notes.balloonmesh").read_text())
report = json.loads((HERE / "full-results.json").read_text())
control = json.loads((HERE.parent / "notes-release-full-d-2026-09-23/full-results.json").read_text())
frames = {item["frame"]: item for item in report["frames"]}
old_frames = {item["frame"]: item for item in control["frames"]}
steps = report["substeps"]
angles = np.abs(np.asarray([angle for step in steps for angle in step["trianglePolarRotationAnglesDegrees"]], dtype=float))
assert report["executionStatus"] == "ran-to-requested-end" and len(steps) == 768
assert all(step["materialDissipationWorkJ"] <= 0 for step in steps)
assert all(abs(step["materialDissipationWorkJ"] + 2 * step["materialDissipationPotentialJ"]) < 1e-12 for step in steps)
selected = (0, 12, 24, 264, 265, 266, 267, 384)
n = asset["vertexCount"]
normal = np.asarray(frames[0]["positionsMeters"][:n], dtype=float)
edge = np.asarray(asset["unstretchedEdgeLength"], dtype=float)
previous = np.zeros(n, dtype=int)
for loop in asset["loops"]:
    for local in range(loop["count"]):
        vertex = loop["start"] + local
        previous[vertex] = loop["start"] + (local - 1) % loop["count"]
mass = (edge[previous] + edge) / (2 * edge.sum())
reference_center = np.average(normal, axis=0, weights=mass)


def fit(current):
    center = np.average(current, axis=0, weights=mass)
    q = normal - reference_center
    p = current - center
    dot = np.sum(mass * np.sum(q * p, axis=1))
    cross = np.sum(mass * (q[:, 0] * p[:, 1] - q[:, 1] * p[:, 0]))
    angle = math.atan2(cross, dot)
    rotation = np.asarray([[math.cos(angle), -math.sin(angle)], [math.sin(angle), math.cos(angle)]])
    aligned = p @ rotation + reference_center
    residual = aligned - normal
    rms = math.sqrt(float(np.sum(mass * np.sum(residual * residual, axis=1))))
    return aligned, math.degrees(angle), rms


keyframes = {}
for number in selected:
    item = frames[number]
    current = np.asarray(item["positionsMeters"][:n], dtype=float)
    aligned, angle, rms = fit(current)
    assert abs(rms - item["boundaryRigidRemovedDeformationMeters"]) < 1e-12
    keyframes[str(number)] = {
        "rigidAngleFromNormalDegrees": angle,
        "rigidRemovedRMSFromNormalMeters": rms,
        "grabWorldDisplacementFromNormalMeters": float(np.linalg.norm(current[41] - normal[41])),
        "grabNonrigidResidualFromNormalMeters": float(np.linalg.norm(aligned[41] - normal[41])),
    }


def window(first, last, source=frames):
    values = [source[index] for index in range(first, last + 1)]
    return {
        "frames": [first, last],
        "boundarySpeedRMSMeanMetersPerSecond": statistics.mean(item["boundarySpeedRMSMetersPerSecond"] for item in values),
        "boundarySingleVertexSpeedPeakMetersPerSecond": max(item["boundarySpeedMaxMetersPerSecond"] for item in values),
        "rigidRemovedRMSFromNormalStartMeters": values[0]["boundaryRigidRemovedDeformationMeters"],
        "rigidRemovedRMSFromNormalEndMeters": values[-1]["boundaryRigidRemovedDeformationMeters"],
    }


summary = {
    "source": "full-results.json",
    "kernelSourceCommit": report["kernelSourceCommit"],
    "executionStatus": report["executionStatus"],
    "firstFailureFrame": report.get("firstFailureFrame"),
    "totalInertialMassKg": report["totalInertialMassKg"],
    "airDragCoefficient": report["airDragCoefficient"],
    "dampingRatePerSecond": report["dampingRatePerSecond"],
    "materialRelaxationTimeSeconds": report["materialRelaxationTimeSeconds"],
    "materialDissipationWorkJ": sum(step["materialDissipationWorkJ"] for step in steps),
    "airDragWorkJ": sum(step["airDragWorkJ"] for step in steps),
    "largestMaterialWorkSubstepJ": max(step["materialDissipationWorkJ"] for step in steps),
    "trianglePolarRotationAbsoluteDegrees": {"count": int(angles.size), "median": float(np.percentile(angles, 50)), "p95": float(np.percentile(angles, 95)), "p99": float(np.percentile(angles, 99)), "maximum": float(angles.max())},
    "workByPhaseJ": {name: {"material": sum(step["materialDissipationWorkJ"] for step in steps if first <= step["frame"] <= last), "air": sum(step["airDragWorkJ"] for step in steps if first <= step["frame"] <= last)} for name, first, last in (("move", 1, 24), ("hold", 25, 264), ("release", 265, 384))},
    "peakGrabReactionForceNewtons": report["peakGrabReactionForceNewtons"],
    "peakGrabFollowingErrorMeters": report["peakGrabFollowingErrorMeters"],
    "maximumFrameDisplacementMeters": report["maximumSingleFrameParticleDisplacementMeters"],
    "maximumFrameDisplacementFrame": report["maximumSingleFrameDisplacementFrame"],
    "minimumBoundaryGapMeters": report["minimumBoundaryGapMeters"],
    "minimumMaterialJacobian": report["minimumMaterialJacobian"],
    "peakStrictAllCrossings": report["peakStrictAllCrossings"],
    "peakInvertedTriangles": report["peakInvertedTriangles"],
    "lateHold": window(235, 264),
    "earlyRelease": window(265, 294),
    "lateRelease": window(355, 384),
    "keyframes": keyframes,
    "noTauArchived": {"sourceCommit": "d183bc4928086bab0aed2925c93e3a7968ae56f1", "peakGrabReactionForceNewtons": control["peakGrabReactionForceNewtons"], "peakGrabFollowingErrorMeters": control["peakGrabFollowingErrorMeters"], "maximumFrameDisplacementMeters": control["maximumSingleFrameParticleDisplacementMeters"], "lateHold": window(235, 264, old_frames), "earlyRelease": window(265, 294, old_frames), "lateRelease": window(355, 384, old_frames), "selectedFrameData": {str(number): {key: old_frames[number].get(key) for key in ("boundaryRigidRemovedDeformationMeters", "boundarySpeedRMSMetersPerSecond", "maximumParticleDisplacementFromFrameEntryMeters", "grabReactionForceNewtons", "grabFollowingErrorMeters")} for number in selected}},
    "selectedFrameData": {str(number): {key: frames[number].get(key) for key in (
        "actualNetAreaSquareMeters", "areaGoalSquareMeters", "sharedCavityPressureNewtonsPerMeter",
        "boundaryRigidRemovedDeformationMeters", "boundarySpeedRMSMetersPerSecond", "boundarySpeedMaxMetersPerSecond",
        "grabReactionForceNewtons", "grabFollowingErrorMeters", "minimumNonAdjacentBoundaryGapMeters",
        "minimumMaterialJacobian", "maximumParticleDisplacementFromFrameEntryMeters",
    )} for number in selected},
    "f264CompleteStateSaved": all(key in frames[264] for key in ("entryState", "resultState")),
    "f384CompleteStateSaved": all(key in frames[384] for key in ("entryState", "resultState")),
}
(HERE / "analysis-summary.json").write_text(json.dumps(summary, indent=2) + "\n")

states = {number: np.asarray(frames[number]["positionsMeters"][:n], dtype=float) for number in selected}
aligned_states = {number: fit(states[number])[0] for number in selected}
old_states = {number: np.asarray(old_frames[number]["positionsMeters"][:n], dtype=float) for number in selected}
old_aligned_states = {number: fit(old_states[number])[0] for number in selected}
all_points = np.vstack([normal, *states.values(), *aligned_states.values(), *old_states.values(), *old_aligned_states.values()]) * 1000
center = (all_points.min(axis=0) + all_points.max(axis=0)) / 2
half = float(np.max(np.ptp(all_points, axis=0)) * 0.55)
for mode, collection in (("world", states), ("rigid-aligned", aligned_states)):
    fig, axes = plt.subplots(2, 4, figsize=(18, 9), layout="constrained")
    for ax, number in zip(axes.flat, selected):
        state = collection[number] * 1000
        for loop_index, loop in enumerate(asset["loops"]):
            start, stop = loop["start"], loop["start"] + loop["count"]
            actual_ring = state[start:stop]
            normal_ring = normal[start:stop] * 1000
            ax.plot(*np.vstack([normal_ring, normal_ring[0]]).T, color="#9da3aa", linestyle="--", linewidth=0.9, label="normal f0" if loop_index == 0 else None)
            ax.plot(*np.vstack([actual_ring, actual_ring[0]]).T, color="#17658a", linewidth=1.4, label="actual" if loop_index == 0 else None)
        ax.scatter(state[[83, 84], 0], state[[83, 84], 1], marker="s", s=14, color="black", label="support 83,84")
        ax.scatter(state[41, 0], state[41, 1], marker="o", s=15, color="#9d3b74", label="vertex 41")
        ax.set_xlim(center[0] - half, center[0] + half)
        ax.set_ylim(center[1] - half, center[1] + half)
        ax.set_aspect("equal", adjustable="box")
        ax.grid(color="#e7ecef", linewidth=0.4)
        ax.set_title(f"f{number} | RMS to normal={keyframes[str(number)]['rigidRemovedRMSFromNormalMeters']*1000:.1f} mm")
        ax.set_xlabel("x (mm)")
        ax.set_ylabel("y (mm)")
    axes[0, 0].legend(loc="upper left", fontsize=7)
    fig.suptitle(f"Notes tau=0.04 full gesture: {mode} coordinates, all panels same mm scale; dashed normal f0", fontsize=14)
    fig.savefig(HERE / f"full-tau-{mode}.png", dpi=180, facecolor="white")
    plt.close(fig)
print("saved analysis-summary.json and two common-scale plots")
