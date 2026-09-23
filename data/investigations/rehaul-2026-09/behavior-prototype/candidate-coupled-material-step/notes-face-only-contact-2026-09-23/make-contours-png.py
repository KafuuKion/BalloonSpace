#!/usr/bin/env python3
"""Rasterize saved face-only notes keyframes at one physical scale."""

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
wanted = [(0, "initial"), (24, "drag end"), (264, "hold end"), (265, "release 1"), (266, "release 2"), (267, "release 3"), (384, "release end")]
assert all(number in frames for number, _ in wanted)
points = np.vstack([np.asarray(frames[number]["positionsMeters"][: mesh["vertexCount"]]) for number, _ in wanted]) * 1000.0
low, high = points.min(axis=0), points.max(axis=0)
center = (low + high) / 2.0
half = max(high - low) * 0.54
fig, panels = plt.subplots(2, 4, figsize=(19, 10), layout="constrained")
axes = panels.flat
for index, (ax, (number, title)) in enumerate(zip(axes, wanted)):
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
    if index % 4 == 0:
        ax.set_ylabel("y (mm)")
panels[1, 3].axis("off")
fig.suptitle("Face-only notes fixed-support gesture | black squares fixed, magenta grab | same millimeter scale", fontsize=15)
fig.savefig(HERE / "full-contours.png", dpi=180, facecolor="white")

old_report = json.loads((HERE.parent / "notes-boundary-integrated-contact-2026-09-23/full-results.json").read_text())
old_frames = {f["frame"]: f for f in old_report["frames"] if f.get("positionsMeters") is not None}
comparison = [(0, "initial"), (24, "drag end"), (264, "hold end"), (265, "release 1"), (384, "release end")]
both = np.vstack([
    np.asarray(source[number]["positionsMeters"][: mesh["vertexCount"]])
    for source in (frames, old_frames) for number, _ in comparison
]) * 1000.0
comparison_center = (both.min(axis=0) + both.max(axis=0)) / 2.0
comparison_half = max(both.max(axis=0) - both.min(axis=0)) * 0.54
comparison_fig, comparison_axes = plt.subplots(1, 5, figsize=(22, 5), layout="constrained")
for ax, (number, title) in zip(comparison_axes, comparison):
    for source, color, style, label in ((old_frames, "#8a929a", "--", "original distance edges"), (frames, "#2364aa", "-", "face-only")):
        positions = np.asarray(source[number]["positionsMeters"]) * 1000.0
        for loop_index, loop in enumerate(mesh["loops"]):
            vertices = positions[loop["start"] : loop["start"] + loop["count"]]
            closed = np.vstack([vertices, vertices[0]])
            ax.plot(closed[:, 0], closed[:, 1], color=color, linestyle=style, linewidth=1.5, label=label if loop_index == 0 else None)
    positions = np.asarray(frames[number]["positionsMeters"]) * 1000.0
    for fixed in report["fixedSupportVertices"]:
        ax.scatter(*positions[fixed], marker="s", color="#202020", s=25)
    ax.scatter(*positions[report["grabVertex"]], color="#b51f74", s=25)
    ax.set_xlim(comparison_center[0] - comparison_half, comparison_center[0] + comparison_half)
    ax.set_ylim(comparison_center[1] - comparison_half, comparison_center[1] + comparison_half)
    ax.set_aspect("equal", adjustable="box")
    ax.grid(color="#e9ecef", linewidth=0.7)
    ax.set_title(f"f{number}: {title}")
    ax.set_xlabel("x (mm)")
    if ax is comparison_axes[0]:
        ax.set_ylabel("y (mm)")
        ax.legend(fontsize=8)
comparison_fig.suptitle("Fixed-support notes | old distance edges dashed, face-only solid | shared world scale", fontsize=15)
comparison_fig.savefig(HERE / "comparison-contours.png", dpi=180, facecolor="white")
