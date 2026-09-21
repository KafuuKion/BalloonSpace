#!/usr/bin/env python3
"""Analytically verify triangle orientation over both asset interpolation segments."""

import json
from pathlib import Path


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[4]


def material_positions(asset, key):
    boundary = asset["keyframes"][key]
    positions = list(boundary)
    for entry in asset["interior"]["meanValueWeights"]:
        positions.append({
            "x": sum(boundary[index]["x"] * weight for index, weight in zip(entry["indices"], entry["weights"])),
            "y": sum(boundary[index]["y"] * weight for index, weight in zip(entry["indices"], entry["weights"])),
        })
    return positions


def subtract(a, b):
    return (a["x"] - b["x"], a["y"] - b["y"])


def cross(a, b):
    return a[0] * b[1] - a[1] * b[0]


def area_coefficients(start, end, triangle):
    p0, p1, p2 = (start[index] for index in triangle)
    q0, q1, q2 = (end[index] for index in triangle)
    edge1 = subtract(p1, p0)
    edge2 = subtract(p2, p0)
    delta1 = subtract({"x": q1["x"] - p1["x"], "y": q1["y"] - p1["y"]}, {"x": q0["x"] - p0["x"], "y": q0["y"] - p0["y"]})
    delta2 = subtract({"x": q2["x"] - p2["x"], "y": q2["y"] - p2["y"]}, {"x": q0["x"] - p0["x"], "y": q0["y"] - p0["y"]})
    return (
        0.5 * cross(edge1, edge2),
        0.5 * (cross(delta1, edge2) + cross(edge1, delta2)),
        0.5 * cross(delta1, delta2),
    )


def evaluate(coefficients, t):
    a, b, c = coefficients
    return a + b * t + c * t * t


def segment_report(asset, start, end, name):
    minimum = None
    nonpositive = 0
    for index, triangle in enumerate(asset["interior"]["triangles"]):
        coefficients = area_coefficients(start, end, triangle)
        candidates = [0.0, 1.0]
        if abs(coefficients[2]) > 1e-30:
            critical = -coefficients[1] / (2.0 * coefficients[2])
            if 0.0 < critical < 1.0:
                candidates.append(critical)
        local_t = min(candidates, key=lambda t: evaluate(coefficients, t))
        local_area = evaluate(coefficients, local_t)
        if local_area <= 0:
            nonpositive += 1
        if minimum is None or local_area < minimum["signedAreaSquareMeters"]:
            minimum = {
                "triangle": index,
                "vertices": triangle,
                "interpolationFraction": local_t,
                "signedAreaSquareMeters": local_area,
                "quadraticCoefficients": list(coefficients),
            }
    return {"segment": name, "nonpositiveTriangleCount": nonpositive, "minimum": minimum}


def main():
    shapes = []
    for shape in ("round", "treble"):
        asset = json.loads((ROOT / f"Resources/meshes/{shape}.balloonmesh").read_text())
        frames = {key: material_positions(asset, key) for key in ("deflated", "standard", "max")}
        shapes.append({
            "shape": shape,
            "particleCount": len(frames["standard"]),
            "triangleCount": len(asset["interior"]["triangles"]),
            "segments": [
                segment_report(asset, frames["deflated"], frames["standard"], "deflated-to-normal"),
                segment_report(asset, frames["standard"], frames["max"], "normal-to-max"),
            ],
        })
    output = {
        "date": "2026-09-21",
        "method": "analytic minimum of each triangle signed-area quadratic over both complete interpolation segments",
        "shapes": shapes,
    }
    destination = HERE / "reference-domain.json"
    destination.write_text(json.dumps(output, indent=2, sort_keys=True) + "\n")
    for shape in shapes:
        values = [(segment["segment"], segment["minimum"]["signedAreaSquareMeters"]) for segment in shape["segments"]]
        print(shape["shape"], values)


if __name__ == "__main__":
    main()
