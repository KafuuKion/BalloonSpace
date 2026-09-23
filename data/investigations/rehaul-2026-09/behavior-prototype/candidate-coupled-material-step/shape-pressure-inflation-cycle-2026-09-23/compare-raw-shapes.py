#!/usr/bin/env python3
"""Rigid-only comparison of saved states with original asset keyframes."""
import json
import math
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[5]
SHAPES = ("round", "treble")
FRAMES = ((90, "standard"), (180, "max"))


def align(source, target):
    """Best rigid least-squares transform, preserving all lengths and point correspondence."""
    source_center = source.mean(axis=0)
    target_center = target.mean(axis=0)
    u, _, vt = np.linalg.svd((source - source_center).T @ (target - target_center))
    correction = np.diag([1.0, np.linalg.det(u @ vt)])
    rotation = u @ correction @ vt
    aligned = (source - source_center) @ rotation + target_center
    distances = np.linalg.norm(aligned - target, axis=1)
    return aligned, float(np.sqrt(np.mean(distances**2))), float(distances.max()), float(math.atan2(rotation[0, 1], rotation[0, 0]))


payload = {"date": "2026-09-23", "method": "boundary vertex correspondence; least-squares translation and proper rotation only; no scale or nonrigid fit", "shapes": {}}
loaded = {}
all_points = []
for shape in SHAPES:
    mesh = json.loads((ROOT / f"Resources/meshes/{shape}.balloonmesh").read_text())
    run = json.loads((HERE / f"{shape}-full.json").read_text())
    count = mesh["vertexCount"]
    states = {}
    comparison = {}
    for frame, key in FRAMES:
        actual = np.asarray(run["frames"][frame]["positionsMeters"][:count], dtype=float)
        raw = np.asarray([[point["x"], point["y"]] for point in mesh["keyframes"][key]], dtype=float)
        assert len(raw) == count
        fitted, rms, maximum, angle = align(raw, actual)
        states[frame] = (actual * 1000, fitted * 1000)
        comparison[f"f{frame}"] = {"rawKeyframe": key, "rmsAfterRigidAlignmentMeters": rms, "maxAfterRigidAlignmentMeters": maximum, "rotationRadians": angle}
        all_points.extend((actual * 1000, fitted * 1000))
    raw_normal = np.asarray([[point["x"], point["y"]] for point in mesh["keyframes"]["standard"]], dtype=float)
    raw_max = np.asarray([[point["x"], point["y"]] for point in mesh["keyframes"]["max"]], dtype=float)
    _, rms, maximum, angle = align(raw_max, raw_normal)
    comparison["rawMaxAgainstRawNormal"] = {"rmsAfterRigidAlignmentMeters": rms, "maxAfterRigidAlignmentMeters": maximum, "rotationRadians": angle, "scaleApplied": 1.0}
    payload["shapes"][shape] = comparison
    loaded[shape] = (mesh, states)

all_points = np.vstack(all_points)
center = (all_points.min(axis=0) + all_points.max(axis=0)) / 2
half = float(np.max(np.ptp(all_points, axis=0)) * 0.56)
fig, axes = plt.subplots(2, 2, figsize=(12, 12), layout="constrained")
for row, shape in enumerate(SHAPES):
    mesh, states = loaded[shape]
    for col, (frame, key) in enumerate(FRAMES):
        ax = axes[row, col]
        actual, fitted = states[frame]
        for loop_index, loop in enumerate(mesh["loops"]):
            sl = slice(loop["start"], loop["start"] + loop["count"])
            for positions, style, color, label in ((actual, "-", "#17658a", "actual"), (fitted, "--", "#c87028", "raw asset, rigid aligned")):
                ring = positions[sl]
                closed = np.vstack([ring, ring[0]])
                ax.plot(closed[:, 0], closed[:, 1], linestyle=style, color=color, linewidth=1.4, label=label if loop_index == 0 else None)
        ax.set_xlim(center[0] - half, center[0] + half)
        ax.set_ylim(center[1] - half, center[1] + half)
        ax.set_aspect("equal", adjustable="box")
        ax.grid(color="#e9edf0", linewidth=0.5)
        ax.set_title(f"{shape} f{frame} vs raw {key} | RMS={payload['shapes'][shape][f'f{frame}']['rmsAfterRigidAlignmentMeters']*1000:.3f} mm")
        ax.set_xlabel("x (mm)")
        ax.set_ylabel("y (mm)")
        if row == 0 and col == 0:
            ax.legend(fontsize=8)
fig.suptitle("Actual vs original asset contours | rigid alignment only | common mm scale")
fig.savefig(HERE / "actual-vs-raw-rigid-aligned.png", dpi=180, facecolor="white")
(HERE / "raw-shape-comparison.json").write_text(json.dumps(payload, indent=2) + "\n")
print("saved actual-vs-raw-rigid-aligned.png and raw-shape-comparison.json")
