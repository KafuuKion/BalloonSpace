#!/usr/bin/env python3
"""Draw face-only candidates from the four saved runs, closing each mesh loop separately."""
import json
import math
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[4]
SHAPES = ("round", "treble")
VARIANTS = ("uniform-face", "soft-neck-face")
STATES = ((0, "normal"), (120, "max hold end"), (240, "return hold end"))


def section_positions(section, positions):
    result = {}
    for side in ("left", "right"):
        cut = section[side]
        a, b = cut["edge"]
        w0, w1 = cut["weights"]
        result[side] = positions[a] * w0 + positions[b] * w1
    result["mid"] = (result["left"] + result["right"]) / 2
    result["width"] = float(np.linalg.norm(result["left"] - result["right"]))
    return result


analysis = {"date": "2026-09-23", "source": "four already saved full JSON runs; no physics rerun", "shortSegmentDefinition": "Euclidean distance of fixed material-section midpoints: root to knot, knot to lip, root to lip", "shapes": {}}
fig, axes = plt.subplots(2, 3, figsize=(17, 10), layout="constrained")
fig_neck, neck_axes = plt.subplots(2, 3, figsize=(17, 8), layout="constrained")
all_full_ranges = []
all_neck_ranges = []
for row, shape in enumerate(SHAPES):
    mesh = json.loads((ROOT / f"Resources/meshes/{shape}.balloonmesh").read_text())
    domain = json.loads((HERE / f"domain-{shape}.json").read_text())
    runs = {variant: json.loads((HERE / f"{shape}-full-{variant}.json").read_text()) for variant in VARIANTS}
    shape_data = analysis["shapes"].setdefault(shape, {})
    boundary_count = mesh["vertexCount"]
    for variant in VARIANTS:
        report = runs[variant]
        assert report["executionStatus"] == "ran-to-requested-end" and len(report["frames"]) == 241
        metrics = {}
        for frame_num, label in STATES:
            frame = report["frames"][frame_num]
            positions = np.asarray(frame["positionsMeters"], dtype=float)
            cut = {name: section_positions(section, positions) for name, section in domain["sections"].items()}
            short = {
                "rootToKnotMidpointMeters": float(np.linalg.norm(cut["knot"]["mid"] - cut["root"]["mid"])),
                "knotToLipMidpointMeters": float(np.linalg.norm(cut["lip"]["mid"] - cut["knot"]["mid"])),
                "rootToLipMidpointMeters": float(np.linalg.norm(cut["lip"]["mid"] - cut["root"]["mid"])),
            }
            metrics[f"f{frame_num}"] = {"state": label, "fill": frame["fill"], "pressureNewtonsPerMeter": frame["pressureNewtonsPerMeter"], "goalAreaSquareMeters": frame["goalAreaSquareMeters"], "actualAreaSquareMeters": frame["actualAreaSquareMeters"], "neckLengthsMeters": frame["neckLengthsMeters"], "sectionWidthsMeters": frame["sectionWidthsMeters"], "shortNozzleSegments": short, "rigidRemovedDeformationMeters": frame["rigidRemovedDeformationMeters"]}
            outline = positions[:boundary_count] * 1000
            all_full_ranges.append(outline)
            detail = np.vstack([np.array([part[side] for part in cut.values() for side in ("left", "right")]) * 1000])
            all_neck_ranges.append(detail)
            for panel_axes, detail_only in ((axes, False), (neck_axes, True)):
                ax = panel_axes[row, (0, 120, 240).index(frame_num)]
                color = "#567c9b" if variant == "uniform-face" else "#c76824"
                style = "--" if variant == "uniform-face" else "-"
                for loop_index, loop in enumerate(mesh["loops"]):
                    ring = outline[loop["start"]:loop["start"] + loop["count"]]
                    closed = np.vstack([ring, ring[0]])
                    ax.plot(closed[:, 0], closed[:, 1], color=color, linestyle=style, linewidth=1.5 if detail_only else 1.2, label=variant if loop_index == 0 else None)
                if variant == "soft-neck-face":
                    for name, marker in (("root", "o"), ("shoulder", "s")):
                        pair = np.array([cut[name]["left"], cut[name]["right"]]) * 1000
                        ax.plot(pair[:, 0], pair[:, 1], color="#9c1d63" if name == "root" else "#208363", marker=marker, linewidth=0.8, markersize=3)
        shape_data[variant] = metrics
    full = np.vstack([np.asarray(runs[v]["frames"][i]["positionsMeters"][:boundary_count]) * 1000 for v in VARIANTS for i, _ in STATES])
    center = (full.min(axis=0) + full.max(axis=0)) / 2
    shape_data["fullCenterMm"] = list(center)
    shape_data["fullSpanMm"] = list(np.ptp(full, axis=0))
    detail_all = np.vstack([np.array([section_positions(domain["sections"][name], np.asarray(runs[v]["frames"][i]["positionsMeters"]))[side] for name in ("root", "q25", "q50", "q75", "shoulder", "knot", "lip") for side in ("left", "right")]) * 1000 for v in VARIANTS for i, _ in STATES])
    shape_data["detailCenterMm"] = list((detail_all.min(axis=0) + detail_all.max(axis=0)) / 2)
    shape_data["detailSpanMm"] = list(np.ptp(detail_all, axis=0))

half_full = max(max(analysis["shapes"][shape]["fullSpanMm"]) for shape in SHAPES) * 0.56
half_neck = max(max(analysis["shapes"][shape]["detailSpanMm"]) for shape in SHAPES) * 0.58
for row, shape in enumerate(SHAPES):
    for col, (frame_num, label) in enumerate(STATES):
        for matrix, center, half, title in ((axes, analysis["shapes"][shape]["fullCenterMm"], half_full, "full outline"), (neck_axes, analysis["shapes"][shape]["detailCenterMm"], half_neck, "neck detail")):
            ax = matrix[row, col]
            ax.set_xlim(center[0] - half, center[0] + half)
            ax.set_ylim(center[1] - half, center[1] + half)
            ax.set_aspect("equal", adjustable="box")
            ax.grid(color="#e9edf0", linewidth=0.6)
            ax.set_title(f"{shape} f{frame_num}: {label}")
            ax.set_xlabel("x (mm)")
            if col == 0:
                ax.set_ylabel("y (mm)")
            if row == 0 and col == 0:
                ax.legend(fontsize=8)
fig.suptitle("Face-only actual loops in world coordinates | uniform dashed, soft-neck solid | common mm scale", fontsize=14)
fig_neck.suptitle("Face-only fixed material cuts in world coordinates | uniform dashed, soft-neck solid | common mm scale", fontsize=14)
fig.savefig(HERE / "face-only-contours.png", dpi=170, facecolor="white")
fig_neck.savefig(HERE / "face-only-neck-detail.png", dpi=170, facecolor="white")
(HERE / "keyframe-analysis.json").write_text(json.dumps(analysis, indent=2) + "\n")
print("wrote keyframe-analysis.json and 2 face-only contour PNGs")
