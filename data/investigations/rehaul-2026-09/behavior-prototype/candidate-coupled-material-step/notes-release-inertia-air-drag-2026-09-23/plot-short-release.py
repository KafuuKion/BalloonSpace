#!/usr/bin/env python3
"""Plot saved A-D release states and already archived old first-three-frame outlines."""
import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[5]
FRAMES = (264, 265, 266, 267, 284)
VARIANTS = "ABCD"
asset = json.loads((ROOT / "Resources/meshes/notes.balloonmesh").read_text())
old = json.loads((HERE / "input/old-short-frames.json").read_text())["frames"]
reports = {name: json.loads((HERE / f"{name}-substeps.json").read_text()) for name in VARIANTS}
states = {name: {frame["frame"]: frame for frame in report["frames"]} for name, report in reports.items()}
all_points = []
for state_by_frame in states.values():
    for number in FRAMES:
        all_points.append(np.asarray(state_by_frame[number]["positionsMeters"][:asset["vertexCount"]]) * 1000)
for value in old.values():
    all_points.append(np.asarray(value["positionsMeters"][:asset["vertexCount"]]) * 1000)
all_points = np.vstack(all_points)
center = (all_points.min(axis=0) + all_points.max(axis=0)) / 2
half = float(np.max(np.ptp(all_points, axis=0)) * 0.54)

def draw(selected, filename):
    fig, axes = plt.subplots(4, len(selected), figsize=(4.6 * len(selected), 18), layout="constrained")
    for row, name in enumerate(VARIANTS):
      for col, number in enumerate(selected):
        ax = axes[row, col]
        state = states[name][number]
        positions = np.asarray(state["positionsMeters"], dtype=float) * 1000
        for loop_index, loop in enumerate(asset["loops"]):
            ring = positions[loop["start"]:loop["start"] + loop["count"]]
            closed = np.vstack([ring, ring[0]])
            ax.plot(closed[:, 0], closed[:, 1], color="#17658a", linewidth=1.4, label=name if loop_index == 0 else None)
            if str(number) in old:
                previous = np.asarray(old[str(number)]["positionsMeters"], dtype=float) * 1000
                old_ring = previous[loop["start"]:loop["start"] + loop["count"]]
                old_closed = np.vstack([old_ring, old_ring[0]])
                ax.plot(old_closed[:, 0], old_closed[:, 1], color="#bb7130", linestyle="--", linewidth=1.0, label="old 2.8g, C=0" if loop_index == 0 else None)
        supports = positions[[83, 84]]
        ax.scatter(supports[:, 0], supports[:, 1], marker="s", s=14, color="black", label="fixed 83,84")
        former_grab = positions[41]
        ax.scatter([former_grab[0]], [former_grab[1]], marker="o", s=13, color="#9d3b74", label="released 41")
        ax.set_xlim(center[0] - half, center[0] + half)
        ax.set_ylim(center[1] - half, center[1] + half)
        ax.set_aspect("equal", adjustable="box")
        ax.grid(color="#e7ecef", linewidth=0.45)
        ax.set_title(f"{name} f{number} | max frame move={state['maximumFrameDisplacementMeters']*1000:.1f} mm")
        ax.set_xlabel("x (mm)")
        ax.set_ylabel("y (mm)")
    axes[0, 0].legend(loc="upper left", fontsize=7)
    fig.suptitle("Notes fixed-support release: actual boundary loops, common world-mm scale; archived old outline dashed through f267", fontsize=15)
    fig.savefig(HERE / filename, dpi=180, facecolor="white")
    plt.close(fig)
    print(f"saved {filename}")


draw(FRAMES, "release-contours.png")
draw((265, 267, 284), "release-three-frames.png")
