#!/usr/bin/env python3
"""Read the seven checked-in mesh assets; do not modify them."""
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[5]
MESH_DIR = ROOT / "Resources/meshes"
OUT = Path(__file__).with_name("neck_material.json")
ASSETS = ["bunny", "donut", "heart", "notes", "rabbit-cookie", "round", "treble"]

def distance(points, pair):
    a, b = (points[pair[0]], points[pair[1]])
    return math.hypot(a["x"] - b["x"], a["y"] - b["y"])

def one_asset(name):
    data = json.loads((MESH_DIR / f"{name}.balloonmesh").read_text())
    nozzle = data["nozzle"]
    throat = next(t for t in data["throats"]
                  if t["name"] == nozzle["regionName"] and t["isNozzle"])
    vertices = throat["vertexIDs"]
    root = [vertices[0], vertices[-1]]
    knot = nozzle["knot"]
    lips = nozzle["lips"]
    raw_tip = nozzle.get("tipThickening")
    tip = raw_tip if raw_tip is not None else [2.0, 4.0]
    return {
        "asset": f"Resources/meshes/{name}.balloonmesh",
        "nozzleRegion": throat["name"],
        "vertexIDs": vertices,
        "pairs": {"root": root, "knot": knot, "lips": lips},
        "thicknessScale": {
            "assetOverride": throat.get("thicknessScale"),
            "effectiveForNozzle": throat.get("thicknessScale", 1.0),
        },
        "tipThickening": {
            "assetOverride": raw_tip,
            "effective": tip,
            "edgeThicknessFactorsByStartVertex": {
                str(vertices[1]): tip[0], str(vertices[3]): tip[0], str(vertices[2]): tip[1]
            },
        },
        "maxStretchRatio": {
            "assetOverride": nozzle.get("maxStretchRatio"),
            "effective": nozzle.get("maxStretchRatio", 2.0),
        },
        "widthsMeters": {
            frame: {
                "root": distance(points, root),
                "knot": distance(points, knot),
                "lips": distance(points, lips),
            }
            for frame, points in data["keyframes"].items()
        },
    }

report = {
    "purpose": "Checked-in asset material fields and existing direct nozzle-width measurements. No build, solver run, or parameter sweep.",
    "measurementDefinition": {
        "root": "distance(keyframe[throat.vertexIDs[0]], keyframe[throat.vertexIDs[-1]])",
        "knot": "distance(keyframe[nozzle.knot[0]], keyframe[nozzle.knot[1]])",
        "lips": "distance(keyframe[nozzle.lips[0]], keyframe[nozzle.lips[1]])",
        "source": "Sources/BalloonCore/MeshAsset.swift:307-330",
    },
    "runtimeDefaults": {
        "nozzleThicknessDefault": 1.0,
        "nozzleTipThickeningDefault": [2.0, 4.0],
        "nozzleMaxStretchRatio": 2.0,
        "source": "Sources/BalloonCore/MeshAsset.swift:281-301,349-357",
    },
    "assets": [one_asset(name) for name in ASSETS],
}
OUT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
print(OUT)
