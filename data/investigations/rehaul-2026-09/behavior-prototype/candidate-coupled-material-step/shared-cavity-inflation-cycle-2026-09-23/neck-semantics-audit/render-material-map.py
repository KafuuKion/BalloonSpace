#!/usr/bin/env python3
"""Index and draw the existing standard-state edge classes; never run physics."""

import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np


HERE = Path(__file__).resolve().parent
ASSETS = Path(__file__).resolve().parents[7] / "Resources" / "meshes"
COLORS = {"bodyEA20": "#52677a", "neckEA6": "#00806b", "knotEA100": "#e8590c"}


def boundary_edges(mesh):
    nozzle = set(mesh["nozzle"]["vertices"])
    edges = []
    for loop in mesh["loops"]:
        for offset in range(loop["count"]):
            i = loop["start"] + offset
            j = loop["start"] + (offset + 1) % loop["count"]
            is_neck = i in nozzle and j in nozzle
            edges.append({"startVertex": i, "endVertex": j, "loopKind": loop["kind"], "class": "neckEA6" if is_neck else "bodyEA20"})
    return edges


def make_data():
    result = {}
    for shape in ("round", "treble"):
        asset_path = ASSETS / f"{shape}.balloonmesh"
        mesh = json.loads(asset_path.read_text())
        nozzle = next(x for x in mesh["throats"] if x["isNozzle"] and x["name"] == mesh["nozzle"]["regionName"])
        root = [nozzle["vertexIDs"][0], nozzle["vertexIDs"][-1]]
        lip = mesh["nozzle"]["lips"]
        knot = mesh["nozzle"]["knot"]
        edges = boundary_edges(mesh)
        neck_edges = [x for x in edges if x["class"] == "neckEA6"]
        assert [(x["startVertex"], x["endVertex"]) for x in neck_edges] == [(0, 1), (1, 2), (93, 94), (94, 95), (95, 0)]
        assert root == [93, 2] and lip == [95, 0] and knot == [94, 1]
        triangles = mesh["interior"]["triangles"]
        coordinates = np.asarray([[p["x"], p["y"]] for p in mesh["keyframes"]["standard"]]) * 1000.0
        result[shape] = {
            "mesh": mesh,
            "coordinates": coordinates,
            "edges": edges,
            "root": root,
            "lip": lip,
            "knot": knot,
            "index": {
                "shape": shape,
                "sourceAsset": str(asset_path.relative_to(ASSETS.parents[1])),
                "standardCoordinatesField": "keyframes.standard",
                "boundaryLoopField": "loops",
                "nozzleVertexField": "nozzle.vertices",
                "nozzleThroatField": "throats[isNozzle && name==nozzle.regionName].vertexIDs",
                "materialTriangleField": "interior.triangles",
                "nozzleVertices": mesh["nozzle"]["vertices"],
                "rootPair": root,
                "lipPair": lip,
                "knotPair": knot,
                "boundaryEdges": edges,
                "knotDistanceConstraint": {"i": knot[0], "j": knot[1], "class": "knotEA100", "fromBoundaryLoop": False},
                "bodyEdgesImmediatelyAboveRoot": [[92, 93], [2, 3]],
                "materialTriangleIndexRange": [0, len(triangles) - 1],
                "materialTriangleShapeModulusClass": "uniformMembraneMu2D",
                "neckTriangleTagInAsset": False,
                "trianglesTouchingNozzle": [{"index": i, "vertices": t} for i, t in enumerate(triangles) if set(t) & set(mesh["nozzle"]["vertices"])],
                "counts": {
                    "boundaryEdges": len(edges),
                    "bodyEA20": sum(x["class"] == "bodyEA20" for x in edges),
                    "neckEA6": len(neck_edges),
                    "knotEA100": 1,
                    "materialTrianglesUniformShapeModulus": len(triangles),
                },
            },
        }
    return result


def draw_edges(ax, data, *, closeup):
    points = data["coordinates"]
    for edge in data["edges"]:
        a, b = points[[edge["startVertex"], edge["endVertex"]]]
        ax.plot([a[0], b[0]], [a[1], b[1]], color=COLORS[edge["class"]], linewidth=3.2 if closeup and edge["class"] == "neckEA6" else 1.8, zorder=2 if edge["class"] == "bodyEA20" else 3)
    a, b = points[data["knot"]]
    ax.plot([a[0], b[0]], [a[1], b[1]], color=COLORS["knotEA100"], linewidth=3.5, zorder=4)
    for name, ids, color in (("root", data["root"], "#087f5b"), ("lip", data["lip"], "#1971c2"), ("knot", data["knot"], COLORS["knotEA100"])):
        pair = points[ids]
        ax.scatter(pair[:, 0], pair[:, 1], color="white", edgecolor=color, linewidth=1.6, s=40 if closeup else 18, zorder=5)
        if closeup:
            center = pair.mean(axis=0)
            ax.annotate(name, center, xytext=(6, 2), textcoords="offset points", fontsize=9, color=color)
    root_center = points[data["root"]].mean(axis=0)
    lip_center = points[data["lip"]].mean(axis=0)
    ax.plot([root_center[0], lip_center[0]], [root_center[1], lip_center[1]], color="#7048a5", linewidth=1.5, linestyle=":", zorder=4)
    ax.set_aspect("equal", adjustable="box")
    ax.grid(color="#e9ecef", linewidth=0.7)
    ax.set_xlabel("x (mm)")
    ax.set_ylabel("y (mm)")


def render(result):
    all_points = np.vstack([result[s]["coordinates"] for s in ("round", "treble")])
    low, high = all_points.min(axis=0), all_points.max(axis=0)
    center = (low + high) / 2.0
    extent = max(high - low) * 0.56
    fig, axes = plt.subplots(2, 2, figsize=(15, 15))
    fig.subplots_adjust(left=0.07, right=0.98, top=0.94, bottom=0.11, hspace=0.27, wspace=0.15)
    for col, shape in enumerate(("round", "treble")):
        data = result[shape]
        full, detail = axes[0, col], axes[1, col]
        draw_edges(full, data, closeup=False)
        full.set_xlim(center[0] - extent, center[0] + extent)
        full.set_ylim(center[1] - extent, center[1] + extent)
        full.set_title(f"{shape} standard: complete contour", fontsize=13)
        draw_edges(detail, data, closeup=True)
        root_center = data["coordinates"][data["root"]].mean(axis=0)
        detail.set_xlim(root_center[0] - 45, root_center[0] + 45)
        detail.set_ylim(root_center[1] - 45, root_center[1] + 45)
        detail.set_title(f"{shape} standard: fixed 90 x 90 mm root window", fontsize=13)
    from matplotlib.lines import Line2D

    handles = [Line2D([0], [0], color=COLORS[key], lw=3, label=label) for key, label in (("bodyEA20", "boundary EA20: body incl. upstream taper"), ("neckEA6", "boundary EA6: six-vertex nozzle"), ("knotEA100", "cross-edge EA100: knot pair"))]
    handles.append(Line2D([0], [0], color="#7048a5", lw=1.5, linestyle=":", label="measured root-lip axis"))
    fig.legend(handles=handles, loc="lower center", bbox_to_anchor=(0.5, 0.015), ncol=2, fontsize=11, frameon=False)
    fig.suptitle("Actual prototype edge classes on saved round/treble asset standard keyframes", fontsize=16, y=0.98)
    fig.savefig(HERE / "round-treble-standard-material-map.png", dpi=180, facecolor="white")
    plt.close(fig)


def main():
    result = make_data()
    for shape in ("round", "treble"):
        (HERE / f"{shape}-material-index.json").write_text(json.dumps(result[shape]["index"], ensure_ascii=False, indent=2) + "\n")
    render(result)
    for shape in ("round", "treble"):
        print(shape, result[shape]["index"]["counts"])


if __name__ == "__main__":
    main()
