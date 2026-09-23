#!/usr/bin/env python3
"""Compare saved fixed-support and free-drag notes states without new physics."""
import json
import math
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = Path(__file__).resolve().parents[6]
BASELINE = HERE.parent / "notes-boundary-integrated-contact-2026-09-23" / "full-results.json"
FREE = HERE / "full-results.json"
MESH = ROOT / "Resources/meshes/notes.balloonmesh"
FRAMES = [0, 24, 264, 265, 384]
LOCAL = [82, 83, 84, 85]

mesh = json.loads(MESH.read_text())
reports = {"fixed_support": json.loads(BASELINE.read_text()), "free_drag": json.loads(FREE.read_text())}
count = mesh["vertexCount"]
assert count == 96
lengths = np.asarray(mesh["unstretchedEdgeLength"], dtype=float)
weights = np.array([(lengths[(i - 1) % count] + lengths[i]) / 2 for i in range(count)])
weights /= weights.sum()
reference = np.asarray(reports["free_drag"]["frames"][0]["positionsMeters"][:count])


def register(positions):
    current = np.asarray(positions[:count])
    center_ref = (reference * weights[:, None]).sum(axis=0)
    center_now = (current * weights[:, None]).sum(axis=0)
    q = reference - center_ref
    p = current - center_now
    dot = (weights * (q * p).sum(axis=1)).sum()
    cross = (weights * (q[:, 0] * p[:, 1] - q[:, 1] * p[:, 0])).sum()
    angle = math.atan2(cross, dot)
    c, s = math.cos(angle), math.sin(angle)
    relative = current - center_now
    aligned = np.column_stack([c * relative[:, 0] + s * relative[:, 1], -s * relative[:, 0] + c * relative[:, 1]]) + center_ref
    return aligned, center_now - center_ref, math.degrees(angle)


def turn_degrees(points, index):
    a = points[index] - points[index - 1]
    b = points[index + 1] - points[index]
    return math.degrees(math.atan2(a[0] * b[1] - a[1] * b[0], float(a @ b)))

summary = {"date": "2026-09-23", "source": {"fixed_support": str(BASELINE), "free_drag": str(FREE)}, "registration": "boundary mass weighted translation and rotation fit to f0; no scaling or nonrigid matching", "keyframes": {}}
fig, axes = plt.subplots(2, 5, figsize=(19, 8.5), layout="constrained")
all_aligned = []
for row, (label, report) in enumerate(reports.items()):
    assert report["executionStatus"] == "ran-to-requested-end" and len(report["frames"]) == 385
    summary[label] = {key: report[key] for key in ["sourceCommit", "fixedSupportVertices", "peakGrabReactionForceNewtons", "peakGrabFollowingErrorMeters", "peakBoundaryRigidRemovedDeformationMeters", "maximumSingleFrameParticleDisplacementMeters", "maximumSingleFrameDisplacementFrame", "minimumBoundaryGapMeters", "minimumMaterialJacobian", "releaseEarlyBoundarySpeedMetersPerSecond", "releaseLateBoundarySpeedMetersPerSecond", "releaseEarlyDeformationPeakMeters", "releaseLateDeformationPeakMeters"]}
    for column, number in enumerate(FRAMES):
        frame = report["frames"][number]
        positions = np.asarray(frame["positionsMeters"])
        aligned, center_displacement, rotation_deg = register(positions)
        all_aligned.append(aligned)
        key = summary["keyframes"].setdefault(f"f{number}", {})
        key[label] = {"localPositionsMm": {str(i): list(np.round(positions[i] * 1000, 6)) for i in LOCAL}, "localTurnDegrees": {str(i): round(turn_degrees(positions, i), 6) for i in LOCAL}, "boundaryCenterDisplacementMm": list(np.round(center_displacement * 1000, 6)), "bestFitRotationDegrees": round(rotation_deg, 6), "rigidRemovedDeformationMm": round(frame["boundaryRigidRemovedDeformationMeters"] * 1000, 6), "grabFollowingErrorMm": None if frame.get("grabFollowingErrorMeters") is None else round(frame["grabFollowingErrorMeters"] * 1000, 6), "grabReactionForceN": frame.get("grabReactionForceNewtons"), "boundaryResidualSpeedMetersPerSecond": frame["boundaryResidualSpeedMetersPerSecond"]}
        ax = axes[row, column]
        if number:
            ax.plot(*(np.vstack([reference, reference[0]]) * 1000).T, color="#aaa", linestyle="--", linewidth=1, label="f0" if row == 0 and column == 1 else None)
        outline = np.vstack([aligned, aligned[0]]) * 1000
        ax.plot(outline[:, 0], outline[:, 1], color="#2364aa" if row == 0 else "#17835b", linewidth=1.8)
        ax.scatter(aligned[[83, 84], 0] * 1000, aligned[[83, 84], 1] * 1000, s=30, marker="s" if row == 0 else "o", facecolors="#222" if row == 0 else "white", edgecolors="#222", zorder=4)
        ax.scatter(aligned[41, 0] * 1000, aligned[41, 1] * 1000, s=27, color="#b51f74", zorder=4)
        ax.set_title(f"f{number}: {['initial', 'drag end', 'hold end', 'release first', 'release end'][column]}")
        ax.set_xlabel("x (mm)")
        if column == 0:
            ax.set_ylabel(("fixed 83/84" if row == 0 else "free 83/84") + "\ny (mm)")
        ax.grid(color="#eceff1", linewidth=0.6)
        ax.set_aspect("equal", adjustable="box")
        ax.tick_params(labelsize=8)

points = np.vstack(all_aligned) * 1000
low, high = points.min(axis=0), points.max(axis=0)
center = (low + high) / 2
half = max(high - low) * 0.55
for ax in axes.flat:
    ax.set_xlim(center[0] - half, center[0] + half)
    ax.set_ylim(center[1] - half, center[1] + half)
fig.suptitle("Notes drag: fixed support (top) vs free drag (bottom) | rigidly aligned to f0, identical mm scale\nSquares = fixed in baseline; open circles = same vertices free in new run; magenta = grab 41", fontsize=13)
fig.savefig(HERE / "contours-rigid-aligned.png", dpi=170, facecolor="white")
svg_path = HERE / "contours-rigid-aligned.svg"
fig.savefig(svg_path, facecolor="white")
svg_path.write_text("\n".join(line.rstrip() for line in svg_path.read_text().splitlines()) + "\n")
(HERE / "comparison-summary.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n")
print("wrote comparison-summary.json and contours-rigid-aligned.{png,svg}")
