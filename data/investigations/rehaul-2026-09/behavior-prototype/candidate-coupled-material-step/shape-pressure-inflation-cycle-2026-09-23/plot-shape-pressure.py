#!/usr/bin/env python3
"""Plot saved material-boundary positions only; no physics run or geometry refit."""
import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[5]
SHAPES = ("round", "treble")
FRAMES = (0, 30, 60, 90, 120, 150, 180, 240, 270)


def pair(section, positions):
    result = []
    for side in ("left", "right"):
        edge = section[side]["edge"]
        weights = section[side]["weights"]
        result.append(positions[edge[0]] * weights[0] + positions[edge[1]] * weights[1])
    return np.array(result) * 1000


loaded = {}
all_boundaries = []
for shape in SHAPES:
    mesh = json.loads((ROOT / f"Resources/meshes/{shape}.balloonmesh").read_text())
    domain = json.loads((HERE / f"domain-{shape}.json").read_text())
    report = json.loads((HERE / f"{shape}-full.json").read_text())
    assert report["executionStatus"] == "ran-to-requested-end" and len(report["frames"]) == 271
    states = {frame: np.asarray(report["frames"][frame]["positionsMeters"], dtype=float) for frame in FRAMES}
    assert all(len(x) >= mesh["vertexCount"] for x in states.values())
    loaded[shape] = (mesh, domain, report, states)
    all_boundaries.extend(x[:mesh["vertexCount"]] * 1000 for x in states.values())

all_points = np.vstack(all_boundaries)
center = (all_points.min(axis=0) + all_points.max(axis=0)) / 2
half = float(np.max(np.ptp(all_points, axis=0)) * 0.57)
for shape in SHAPES:
    mesh, domain, report, states = loaded[shape]
    fig, axes = plt.subplots(3, 3, figsize=(14, 13), layout="constrained")
    for ax, frame in zip(axes.flat, FRAMES):
        positions = states[frame]
        boundary = positions[:mesh["vertexCount"]] * 1000
        for loop in mesh["loops"]:
            ring = boundary[loop["start"]:loop["start"] + loop["count"]]
            closed = np.vstack([ring, ring[0]])
            ax.plot(closed[:, 0], closed[:, 1], color="#17658a", linewidth=1.5)
        for label, color in (("root", "#c03970"), ("shoulder", "#219563"), ("knot", "#a76b20"), ("lip", "#8956a8")):
            ends = pair(domain["sections"][label], positions)
            ax.scatter(ends[:, 0], ends[:, 1], s=10, color=color, label=label)
        metrics = report["frames"][frame]
        ax.set_title(f"f{frame} fill={metrics['fill']:.3f} p={metrics['actualPressureNewtonsPerMeter']:.2f} N/m")
        ax.set_xlim(center[0] - half, center[0] + half)
        ax.set_ylim(center[1] - half, center[1] + half)
        ax.set_aspect("equal", adjustable="box")
        ax.grid(color="#e9edf0", linewidth=0.5)
        ax.set_xlabel("x (mm)")
        ax.set_ylabel("y (mm)")
    axes.flat[0].legend(loc="lower left", fontsize=7)
    fig.suptitle(f"{shape}: actual material loops, world coordinates, common mm scale", fontsize=15)
    fig.savefig(HERE / f"{shape}-key-contours.png", dpi=170, facecolor="white")
    plt.close(fig)
print("saved round-key-contours.png and treble-key-contours.png")
