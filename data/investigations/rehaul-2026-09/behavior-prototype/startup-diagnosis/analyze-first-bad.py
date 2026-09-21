#!/usr/bin/env python3
"""Derive boundary-node load diagnostics from already-recorded first-bad states."""

import json
import math
from pathlib import Path


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[4]
TOTAL_MASS_KG = 2.8e-3


def distance(a, b):
    return math.hypot(a["x"] - b["x"], a["y"] - b["y"])


def triangle_area(points, triangle):
    a, b, c = (points[index] for index in triangle)
    return abs(
        (b["x"] - a["x"]) * (c["y"] - a["y"])
        - (b["y"] - a["y"]) * (c["x"] - a["x"])
    ) * 0.5


def material_normal(asset):
    boundary = asset["keyframes"]["standard"]
    points = list(boundary)
    for entry in asset["interior"]["meanValueWeights"]:
        points.append({
            "x": sum(boundary[index]["x"] * weight for index, weight in zip(entry["indices"], entry["weights"])),
            "y": sum(boundary[index]["y"] * weight for index, weight in zip(entry["indices"], entry["weights"])),
        })
    return points


def area_gradients(asset, positions, reference_positions):
    gradients = [{"x": 0.0, "y": 0.0} for _ in positions]
    for loop in asset["loops"]:
        indices = list(range(loop["start"], loop["start"] + loop["count"]))
        reference_signed = sum(
            reference_positions[indices[i]]["x"] * reference_positions[indices[(i + 1) % len(indices)]]["y"]
            - reference_positions[indices[(i + 1) % len(indices)]]["x"] * reference_positions[indices[i]]["y"]
            for i in range(len(indices))
        ) * 0.5
        orientation = 1.0 if reference_signed >= 0.0 else -1.0
        role = 1.0 if loop["kind"] == "outer" else -1.0
        weight = orientation * role
        for offset, index in enumerate(indices):
            previous = positions[indices[(offset - 1) % len(indices)]]
            following = positions[indices[(offset + 1) % len(indices)]]
            gradients[index]["x"] += 0.5 * (following["y"] - previous["y"]) * weight
            gradients[index]["y"] += 0.5 * (previous["x"] - following["x"]) * weight
    return gradients


def magnitude(vector):
    return math.hypot(vector["x"], vector["y"])


def percentile_rank(values, value):
    return sum(candidate <= value for candidate in values) / len(values)


def analyze(shape):
    report_path = HERE / "results" / f"{shape}-baseline.json"
    asset_path = ROOT / "Resources" / "meshes" / f"{shape}.balloonmesh"
    report = json.loads(report_path.read_text())
    asset = json.loads(asset_path.read_text())
    boundary_count = asset["vertexCount"]
    initial = report["diagnostic"]["initialPositions"]
    first_bad = report["diagnostic"]["firstBadPositions"]
    displacements = [distance(initial[index], first_bad[index]) for index in range(boundary_count)]
    vertex = max(range(boundary_count), key=displacements.__getitem__)

    normal = material_normal(asset)
    triangles = asset["interior"]["triangles"]
    triangle_areas = [triangle_area(normal, triangle) for triangle in triangles]
    total_area = sum(triangle_areas)
    masses = [0.0] * len(normal)
    for triangle, area in zip(triangles, triangle_areas):
        contribution = TOTAL_MASS_KG * area / (3.0 * total_area)
        for index in triangle:
            masses[index] += contribution
    adjacent = [index for index, triangle in enumerate(triangles) if vertex in triangle]
    adjacent_areas = [triangle_areas[index] for index in adjacent]

    initial_gradients = area_gradients(asset, initial, normal)
    first_bad_gradients = area_gradients(asset, first_bad, normal)
    initial_lengths = [magnitude(initial_gradients[index]) for index in range(boundary_count)]
    initial_sensitivity = [initial_lengths[index] / masses[index] for index in range(boundary_count)]
    nozzle_vertices = set(asset["nozzle"]["vertices"])
    nozzle_throat = next(
        throat for throat in asset["throats"]
        if throat["isNozzle"] and throat["name"] == asset["nozzle"]["regionName"]
    )
    root = [nozzle_throat["vertexIDs"][0], nozzle_throat["vertexIDs"][-1]]

    return {
        "shape": shape,
        "sourceReport": str(report_path.relative_to(ROOT)),
        "sourceAsset": str(asset_path.relative_to(ROOT)),
        "firstBadStage": report["diagnostic"]["firstBadStage"],
        "maximumDisplacementBoundaryNode": {
            "index": vertex,
            "displacementMeters": displacements[vertex],
            "classification": {
                "neck": vertex in nozzle_vertices,
                "knot": vertex in asset["nozzle"]["knot"],
                "lip": vertex in asset["nozzle"]["lips"],
                "root": vertex in root,
            },
            "massKg": masses[vertex],
            "boundaryMassPercentileRank": percentile_rank(masses[:boundary_count], masses[vertex]),
            "adjacentNormalTriangles": {
                "indices": adjacent,
                "count": len(adjacent),
                "areasSquareMeters": adjacent_areas,
                "areaSumSquareMeters": sum(adjacent_areas),
                "minimumAreaSquareMeters": min(adjacent_areas),
                "maximumAreaSquareMeters": max(adjacent_areas),
            },
            "areaGradient": {
                "initialLengthMeters": initial_lengths[vertex],
                "postFirstBadLengthMeters": magnitude(first_bad_gradients[vertex]),
                "exactPreAreaLengthMeters": None,
                "exactPreAreaStatus": "unmeasured: positions immediately before the first area projection were not persisted",
                "initialGradientLengthPerMassMetersPerKg": initial_sensitivity[vertex],
                "initialGradientPerMassPercentileRank": percentile_rank(initial_sensitivity, initial_sensitivity[vertex]),
            },
        },
        "massCheck": {
            "particleCount": len(masses),
            "totalKg": sum(masses),
            "normalTriangleAreaSumSquareMeters": total_area,
        },
    }


def main():
    output = {
        "date": "2026-09-21",
        "method": "offline derivation from persisted baseline initialPositions and firstBadPositions; no simulation rerun",
        "shapes": [analyze("round"), analyze("treble")],
    }
    destination = HERE / "results" / "max-boundary-displacement-nodes.json"
    destination.write_text(json.dumps(output, indent=2, sort_keys=True) + "\n")
    print(destination)


if __name__ == "__main__":
    main()
