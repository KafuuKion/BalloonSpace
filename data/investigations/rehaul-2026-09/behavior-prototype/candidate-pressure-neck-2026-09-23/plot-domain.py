#!/usr/bin/env python3
"""Show the connected normal-state material polygons and fixed cutpoints."""
import json
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[4]
fig, axes = plt.subplots(1, 2, figsize=(13, 7), layout="constrained")
for ax, shape in zip(axes, ("round", "treble")):
    domain = json.loads((HERE / f"domain-{shape}.json").read_text())
    mesh = json.loads((ROOT / f"Resources/meshes/{shape}.balloonmesh").read_text())
    normal = np.array([[p["x"], p["y"]] for p in mesh["keyframes"]["standard"]]) * 1000
    polygon = np.array(domain["polygonMeters"]) * 1000
    ax.plot(normal[:96, 0], normal[:96, 1], color="#bbb", lw=1.2)
    ax.fill(polygon[:, 0], polygon[:, 1], color="#d17b22", alpha=0.23)
    for key, color in [("leftArc", "#225f9c"), ("rightArc", "#18835b")]:
        idx = domain[key]
        ax.plot(normal[idx, 0], normal[idx, 1], color=color, lw=2)
        ax.scatter(normal[idx, 0], normal[idx, 1], color=color, s=15)
    for name, color in [("root", "#aa1b5e"), ("shoulder", "#d17b22"), ("knot", "#333"), ("lip", "#777")]:
        section = domain["sections"][name]
        p = np.array([section["left"]["pointMeters"], section["right"]["pointMeters"]]) * 1000
        ax.plot(p[:, 0], p[:, 1], color=color, marker="o", lw=1.5, ms=5, label=name)
    ax.set_title(f"{shape}: shoulder s={domain['shoulderSMeters']*1000:.3f} mm")
    ax.set_aspect("equal", adjustable="box")
    ax.set_xlim(polygon[:, 0].min() - 18, polygon[:, 0].max() + 18)
    ax.set_ylim(min(normal[domain["lipPair"], 1].min(), polygon[:, 1].min()) - 6, polygon[:, 1].max() + 12)
    ax.set_xlabel("x (mm)")
    ax.set_ylabel("y (mm)")
    ax.grid(color="#e8ecef")
    ax.legend(loc="upper left", fontsize=8)
fig.suptitle("Normal-state connected shoulder material domains; same 1:1 x/y scale, no physics", fontsize=13)
fig.savefig(HERE / "domains.png", dpi=180, facecolor="white")
