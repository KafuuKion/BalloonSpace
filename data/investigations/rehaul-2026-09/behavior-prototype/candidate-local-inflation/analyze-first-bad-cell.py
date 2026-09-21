#!/usr/bin/env python3
"""Describe the persisted treble first-bad cell without rerunning the solver."""

import json
import math
from pathlib import Path


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[4]
TOTAL_MASS_KG = 2.8e-3
FILL = 0.5 / 60.0


def material_positions(asset, key):
    boundary = asset["keyframes"][key]
    positions = list(boundary)
    for entry in asset["interior"]["meanValueWeights"]:
        positions.append({
            "x": sum(boundary[index]["x"] * weight for index, weight in zip(entry["indices"], entry["weights"])),
            "y": sum(boundary[index]["y"] * weight for index, weight in zip(entry["indices"], entry["weights"])),
        })
    return positions


def signed_area(positions, triangle):
    a, b, c = (positions[index] for index in triangle)
    return 0.5 * (
        (b["x"] - a["x"]) * (c["y"] - a["y"])
        - (b["y"] - a["y"]) * (c["x"] - a["x"])
    )


def distance(a, b):
    return math.hypot(a["x"] - b["x"], a["y"] - b["y"])


def classify(asset, index):
    if index >= asset["vertexCount"]:
        return "interior-material-node"
    loop = next(loop for loop in asset["loops"] if loop["start"] <= index < loop["start"] + loop["count"])
    if index in asset["nozzle"]["knot"]:
        return "outer-neck-knot"
    if index in asset["nozzle"]["vertices"]:
        return "outer-neck"
    return "hole-boundary" if loop["kind"] == "hole" else "outer-body-boundary"


def main():
    asset = json.loads((ROOT / "Resources/meshes/treble.balloonmesh").read_text())
    first_bad = json.loads((HERE / "treble-first-bad-stage.json").read_text())["trace"]
    triangles = asset["interior"]["triangles"]
    positions = {
        "deflated": material_positions(asset, "deflated"),
        "normal": material_positions(asset, "standard"),
        "max": material_positions(asset, "max"),
        "afterFirstBadRow": first_bad["positions"],
    }
    normal_areas = [signed_area(positions["normal"], triangle) for triangle in triangles]
    normal_area_sum = sum(normal_areas)
    masses = [0.0] * len(positions["normal"])
    for triangle, area in zip(triangles, normal_areas):
        contribution = TOTAL_MASS_KG * area / (3.0 * normal_area_sum)
        for index in triangle:
            masses[index] += contribution

    driving_index = first_bad["drivingAreaConstraint"]
    damaged_index = first_bad["minimumDeterminantTriangle"]
    driving = triangles[driving_index]
    damaged = triangles[damaged_index]
    state_areas = {
        key: signed_area(value, driving)
        for key, value in positions.items()
    }
    goal = state_areas["deflated"] + (state_areas["normal"] - state_areas["deflated"]) * (FILL / 0.5)
    shared = sorted(set(driving) & set(damaged))
    output = {
        "date": "2026-09-21",
        "method": "offline derivation from the asset and persisted first-bad positions; no solver rerun",
        "shape": "treble",
        "fill": FILL,
        "drivingAreaConstraint": {
            "index": driving_index,
            "vertices": driving,
            "vertexClassification": {str(index): classify(asset, index) for index in driving},
            "deflatedAreaSquareMeters": state_areas["deflated"],
            "normalAreaSquareMeters": state_areas["normal"],
            "maxAreaSquareMeters": state_areas["max"],
            "normalAreaWeight": state_areas["normal"] / normal_area_sum,
            "initialAreaSquareMeters": state_areas["deflated"],
            "goalAreaSquareMeters": goal,
            "exactPreProjectionAreaSquareMeters": None,
            "exactPreProjectionStatus": "unmeasured: positions immediately before area row 144 were not persisted",
            "afterProjectionAreaSquareMeters": state_areas["afterFirstBadRow"],
            "vertexMassKg": {str(index): masses[index] for index in driving},
            "vertexDisplacementFromInitialMeters": {
                str(index): distance(positions["deflated"][index], positions["afterFirstBadRow"][index])
                for index in driving
            },
        },
        "damagedShapeTriangle": {
            "index": damaged_index,
            "vertices": damaged,
            "vertexClassification": {str(index): classify(asset, index) for index in damaged},
            "initialAreaSquareMeters": signed_area(positions["deflated"], damaged),
            "afterProjectionAreaSquareMeters": signed_area(positions["afterFirstBadRow"], damaged),
            "minimumDeterminantF": first_bad["minimumDeterminantF"],
        },
        "adjacency": {
            "sharedVertices": shared,
            "sharedEdge": len(shared) == 2,
        },
    }
    destination = HERE / "first-bad-cell.json"
    destination.write_text(json.dumps(output, indent=2, sort_keys=True) + "\n")
    print(destination)


if __name__ == "__main__":
    main()
