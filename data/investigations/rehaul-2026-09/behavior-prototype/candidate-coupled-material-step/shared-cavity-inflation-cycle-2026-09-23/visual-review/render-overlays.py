#!/usr/bin/env python3
"""Draw fixed-scale contour overlays from saved SVG states and mesh keyframes."""

import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np


HERE = Path(__file__).resolve().parent
CYCLE = HERE.parent
ASSETS = Path(__file__).resolve().parents[7] / "Resources" / "meshes"
FRAMES = (0, 90, 180, 270)
STATES = ("deflated", "standard", "max", "deflated")
SVG = "{http://www.w3.org/2000/svg}"
BOUNDS = re.compile(r"world bounds x=\[([^,]+),([^]]+)\]m y=\[([^,]+),([^]]+)\]m")
POINTS = re.compile(r"[ML] ([^ ]+) ([^ ]+)")


def actual_from_svg(shape, frame, vertex_count):
    root = ET.parse(CYCLE / f"{shape}-inflation-cycle-f{frame}.svg").getroot()
    path = root.find(f"{SVG}path")
    assert path is not None
    pixels = np.asarray([(float(x), float(y)) for x, y in POINTS.findall(path.attrib["d"])])
    assert len(pixels) == vertex_count, (shape, frame, len(pixels), vertex_count)
    bounds_text = next(text.text for text in root.iter(f"{SVG}text") if text.text and text.text.startswith("world bounds"))
    match = BOUNDS.fullmatch(bounds_text)
    assert match is not None, bounds_text
    min_x, max_x, min_y, max_y = map(float, match.groups())
    scale = 760.0 / max(max_x - min_x, max_y - min_y, 1e-9)
    world = np.empty_like(pixels)
    world[:, 0] = min_x + (pixels[:, 0] - 70.0) / scale
    world[:, 1] = min_y + (830.0 - pixels[:, 1]) / scale
    return world * 1000.0  # mm


def rigid_align(actual, reference):
    """Equal-vertex-weight, orientation-preserving least-squares rigid fit."""
    actual_center = actual.mean(axis=0)
    reference_center = reference.mean(axis=0)
    u, _, vt = np.linalg.svd((actual - actual_center).T @ (reference - reference_center))
    diagonal = np.diag([1.0, np.linalg.det(u @ vt)])
    rotation = u @ diagonal @ vt
    return (actual - actual_center) @ rotation + reference_center, rotation


def contour(ax, points, loops, *, color, linestyle, linewidth, zorder):
    for loop in loops:
        start, count = loop["start"], loop["count"]
        vertices = points[start : start + count]
        closed = np.vstack([vertices, vertices[0]])
        ax.plot(closed[:, 0], closed[:, 1], color=color, linestyle=linestyle, linewidth=linewidth, zorder=zorder)


def make_data():
    result = {}
    for shape in ("round", "treble"):
        mesh = json.loads((ASSETS / f"{shape}.balloonmesh").read_text())
        nozzle = next(throat for throat in mesh["throats"] if throat["isNozzle"] and throat["name"] == mesh["nozzle"]["regionName"])
        special = {
            "root": [nozzle["vertexIDs"][0], nozzle["vertexIDs"][-1]],
            "lip": mesh["nozzle"]["lips"],
            "knot": mesh["nozzle"]["knot"],
        }
        neck_indices = special["root"] + special["lip"]
        panels = []
        for frame, state in zip(FRAMES, STATES):
            reference = np.asarray([[p["x"], p["y"]] for p in mesh["keyframes"][state]]) * 1000.0
            actual = actual_from_svg(shape, frame, mesh["vertexCount"])
            aligned, rotation = rigid_align(actual, reference)
            panels.append({"frame": frame, "state": state, "reference": reference, "actual": aligned, "rotation": rotation})
        result[shape] = {"loops": mesh["loops"], "special": special, "neck_indices": neck_indices, "panels": panels}
    return result


def render(data, shapes, output):
    all_points = np.vstack([panel[k] for shape in shapes for panel in data[shape]["panels"] for k in ("actual", "reference")])
    minimum = all_points.min(axis=0)
    maximum = all_points.max(axis=0)
    center = (minimum + maximum) / 2.0
    span = maximum - minimum
    # The same physical x/y span is used in every panel. No per-frame scale or shape warping.
    half_span = max(span) * 0.57
    xlim = (center[0] - half_span, center[0] + half_span)
    ylim = (center[1] - half_span, center[1] + half_span)
    fig, axes = plt.subplots(len(shapes), len(FRAMES), figsize=(22, 5.7 * len(shapes)), squeeze=False, layout="constrained")
    for row, shape in enumerate(shapes):
        for column, panel in enumerate(data[shape]["panels"]):
            ax = axes[row, column]
            contour(ax, panel["reference"], data[shape]["loops"], color="#6c757d", linestyle="--", linewidth=2.0, zorder=2)
            contour(ax, panel["actual"], data[shape]["loops"], color="#1361a3" if shape == "round" else "#c54a1a", linestyle="-", linewidth=2.4, zorder=3)
            ax.set_title(f"{shape}  f{panel['frame']}  {panel['state']}", fontsize=13)
            ax.set_xlim(xlim)
            ax.set_ylim(ylim)
            ax.set_aspect("equal", adjustable="box")
            ax.grid(True, color="#e9ecef", linewidth=0.7)
            ax.set_xlabel("x (mm)")
            if column == 0:
                ax.set_ylabel("y (mm)")
            ax.tick_params(labelsize=9)
    fig.suptitle("Saved-cycle contours: actual solid, asset reference dashed | rigid alignment only | shared mm scale", fontsize=16)
    fig.savefig(output, dpi=180, facecolor="white")
    plt.close(fig)


def render_necks(data, output):
    shapes = ("round", "treble")
    fig, axes = plt.subplots(2, 4, figsize=(22, 10), layout="constrained")
    for row, shape in enumerate(shapes):
        for column, panel in enumerate(data[shape]["panels"]):
            ax = axes[row, column]
            contour(ax, panel["reference"], data[shape]["loops"], color="#6c757d", linestyle="--", linewidth=2.0, zorder=2)
            contour(ax, panel["actual"], data[shape]["loops"], color="#1361a3" if shape == "round" else "#c54a1a", linestyle="-", linewidth=2.4, zorder=3)
            colors = {"root": "#087f5b", "lip": "#1971c2", "knot": "#e8590c"}
            for points, style in ((panel["reference"], "reference"), (panel["actual"], "actual")):
                root_center = points[data[shape]["special"]["root"]].mean(axis=0)
                lip_center = points[data[shape]["special"]["lip"]].mean(axis=0)
                ends = np.vstack([root_center, lip_center])
                ax.plot(ends[:, 0], ends[:, 1], color="#7048a5", linestyle="--" if style == "reference" else "-", linewidth=2.0, zorder=4)
                for name, indices in data[shape]["special"].items():
                    xy = points[indices]
                    if style == "reference":
                        ax.scatter(xy[:, 0], xy[:, 1], s=68, facecolors="white", edgecolors=colors[name], linewidths=1.8, zorder=5)
                    else:
                        ax.scatter(xy[:, 0], xy[:, 1], s=25, facecolors=colors[name], edgecolors="white", linewidths=0.5, zorder=6)
            center = panel["reference"][data[shape]["neck_indices"]].mean(axis=0)
            ax.set_xlim(center[0] - 37.5, center[0] + 37.5)
            ax.set_ylim(center[1] - 37.5, center[1] + 37.5)
            ax.set_aspect("equal", adjustable="box")
            a_root = panel["actual"][data[shape]["special"]["root"]].mean(axis=0)
            a_lip = panel["actual"][data[shape]["special"]["lip"]].mean(axis=0)
            r_root = panel["reference"][data[shape]["special"]["root"]].mean(axis=0)
            r_lip = panel["reference"][data[shape]["special"]["lip"]].mean(axis=0)
            ax.set_title(f"{shape} f{panel['frame']} {panel['state']}\nroot-lip axis A/R: {np.linalg.norm(a_root-a_lip):.3f}/{np.linalg.norm(r_root-r_lip):.3f} mm", fontsize=11)
            ax.grid(True, color="#e9ecef", linewidth=0.7)
            ax.set_xlabel("x (mm)")
            if column == 0:
                ax.set_ylabel("y (mm)")
            ax.tick_params(labelsize=9)
    fig.suptitle("Nozzle detail: 75 x 75 mm each | root green, lip blue, knot orange | actual filled, reference open | axis purple", fontsize=15)
    fig.savefig(output, dpi=180, facecolor="white")
    plt.close(fig)


def main():
    data = make_data()
    render(data, ("round", "treble"), HERE / "round-treble-four-state-overlay.png")
    for shape in ("round", "treble"):
        render(data, (shape,), HERE / f"{shape}-four-state-overlay.png")
    render_necks(data, HERE / "round-treble-neck-detail.png")
    print("Rendered 4 PNG overlays from 8 saved SVGs and the mesh keyframes")


if __name__ == "__main__":
    main()
