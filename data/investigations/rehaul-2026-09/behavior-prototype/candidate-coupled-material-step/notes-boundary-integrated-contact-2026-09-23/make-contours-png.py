#!/usr/bin/env python3
"""Rasterize the five saved notes keyframes at a common physical scale."""

import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np


HERE = Path(__file__).resolve().parent
ROOT = Path(__file__).resolve().parents[6]
report = json.loads((HERE / "full-results.json").read_text())
mesh = json.loads((ROOT / "Resources/meshes/notes.balloonmesh").read_text())
frames = {f["frame"]: f for f in report["frames"] if f.get("positionsMeters") is not None}
wanted = [(0, "initial"), (24, "drag end"), (264, "hold end"), (265, "release first"), (384, "release end")]
assert all(number in frames for number, _ in wanted)
points = np.vstack([np.asarray(frames[number]["positionsMeters"][: mesh["vertexCount"]]) for number, _ in wanted]) * 1000.0
low, high = points.min(axis=0), points.max(axis=0)
center = (low + high) / 2.0
half = max(high - low) * 0.54
fig, axes = plt.subplots(1, 5, figsize=(22, 5), layout="constrained")
for ax, (number, title) in zip(axes, wanted):
    frame = frames[number]
    positions = np.asarray(frame["positionsMeters"]) * 1000.0
    for loop in mesh["loops"]:
        vertices = positions[loop["start"] : loop["start"] + loop["count"]]
        closed = np.vstack([vertices, vertices[0]])
        ax.plot(closed[:, 0], closed[:, 1], color="#2364aa", linewidth=2)
    for fixed in report["fixedSupportVertices"]:
        ax.scatter(*positions[fixed], marker="s", color="#202020", s=30)
    ax.scatter(*positions[report["grabVertex"]], color="#b51f74", s=35)
    if frame.get("targetMeters") is not None:
        ax.scatter(*np.asarray(frame["targetMeters"]) * 1000.0, facecolors="none", edgecolors="#ec8b2c", s=45)
    ax.set_xlim(center[0] - half, center[0] + half)
    ax.set_ylim(center[1] - half, center[1] + half)
    ax.set_aspect("equal", adjustable="box")
    ax.grid(color="#e9ecef", linewidth=0.7)
    ax.set_title(f"f{number}: {title}")
    ax.set_xlabel("x (mm)")
    if ax is axes[0]:
        ax.set_ylabel("y (mm)")
fig.suptitle("Boundary-integrated contact: saved notes contours | same millimeter scale", fontsize=15)
fig.savefig(HERE / "full-contours.png", dpi=180, facecolor="white")
