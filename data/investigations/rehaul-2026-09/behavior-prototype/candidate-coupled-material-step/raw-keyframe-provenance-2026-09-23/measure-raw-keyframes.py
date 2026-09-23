#!/usr/bin/env python3
"""Read-only normal/max geometry measurement for two existing mesh assets."""
import json
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[5]


def points(values):
    return np.asarray([[point["x"], point["y"]] for point in values], dtype=float)


def loop_area(x, loop):
    ring = x[loop["start"]:loop["start"] + loop["count"]]
    return 0.5 * abs(float(np.sum(ring[:, 0] * np.roll(ring[:, 1], -1) - np.roll(ring[:, 0], -1) * ring[:, 1])))


def similarity(source, target):
    x = source - source.mean(axis=0)
    y = target - target.mean(axis=0)
    u, _, vt = np.linalg.svd(x.T @ y)
    rotation = u @ np.diag([1.0, np.linalg.det(u @ vt)]) @ vt
    rotated = x @ rotation
    scale = float(np.sum(rotated * y) / np.sum(x * x))
    residual = np.linalg.norm(scale * rotated - y, axis=1)
    return {"bestUniformLengthScale": scale, "rmsResidualMeters": float(np.sqrt(np.mean(residual**2))), "maxResidualMeters": float(residual.max())}


result = {"date": "2026-09-23", "method": "original asset keyframe boundary indices; separate loops; least-squares translation, proper rotation, and one uniform length scale for diagnostic only", "shapes": {}}
for shape in ("round", "treble"):
    asset = json.loads((ROOT / f"Resources/meshes/{shape}.balloonmesh").read_text())
    standard = points(asset["keyframes"]["standard"])
    maximum = points(asset["keyframes"]["max"])
    loops = asset["loops"]
    normal_areas = [loop_area(standard, loop) for loop in loops]
    max_areas = [loop_area(maximum, loop) for loop in loops]
    normal_net = normal_areas[0] - sum(normal_areas[1:])
    max_net = max_areas[0] - sum(max_areas[1:])
    outer = loops[0]
    outer_slice = slice(outer["start"], outer["start"] + outer["count"])
    holes = []
    for index, loop in enumerate(loops[1:], start=1):
        sl = slice(loop["start"], loop["start"] + loop["count"])
        hole_indices = set(range(loop["start"], loop["start"] + loop["count"]))
        holes.append({"loopIndex": index, "normalAreaSquareMeters": normal_areas[index], "maxAreaSquareMeters": max_areas[index],
                      "areaRatio": max_areas[index] / normal_areas[index], "holeAreaRatioOverNetAreaRatio": (max_areas[index] / normal_areas[index]) / (max_net / normal_net),
                      "chambersContainingAllHoleVertices": [chamber["name"] for chamber in asset["chambers"] if hole_indices.issubset(set(chamber["vertexIDs"]))],
                      "separateHoleSimilarity": similarity(standard[sl], maximum[sl])})
    result["shapes"][shape] = {
        "assetSourceSVG": asset["sourceSVG"],
        "outerVertexCount": outer["count"], "holeVertexCounts": [loop["count"] for loop in loops[1:]],
        "chambers": [{"name": chamber["name"], "kind": chamber["kind"], "vertexCountWithBridgeOccurrences": len(chamber["vertexIDs"]), "maxLambdaFraction": chamber.get("maxLambdaFraction")} for chamber in asset["chambers"]],
        "normalNetAreaSquareMeters": normal_net, "maxNetAreaSquareMeters": max_net, "maxToNormalNetAreaRatio": max_net / normal_net,
        "netAreaEquivalentLengthScale": float(np.sqrt(max_net / normal_net)),
        "allBoundarySimilarity": similarity(standard, maximum),
        "outerSimilarity": similarity(standard[outer_slice], maximum[outer_slice]),
        "holes": holes,
    }

(HERE / "raw-keyframe-measurement.json").write_text(json.dumps(result, indent=2) + "\n")
print("wrote raw-keyframe-measurement.json from existing assets")
