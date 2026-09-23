"""Read the saved standard keyframes near the nozzle root; no asset regeneration."""

import json
import math
from pathlib import Path


def sample(point, center, inward):
    delta = (point["x"] - center[0], point["y"] - center[1])
    return {
        "x_mm": round(point["x"] * 1000, 3),
        "y_mm": round(point["y"] * 1000, 3),
        "inward_axis_mm": round((delta[0] * inward[0] + delta[1] * inward[1]) * 1000, 3),
    }


def section_side(positions, root, step, outer_count, center, inward, distance_m):
    perpendicular = (-inward[1], inward[0])

    def coordinates(vertex):
        point = positions[vertex]
        delta = (point["x"] - center[0], point["y"] - center[1])
        return (delta[0] * inward[0] + delta[1] * inward[1], delta[0] * perpendicular[0] + delta[1] * perpendicular[1])

    vertex = root
    for _ in range(outer_count):
        next_vertex = (vertex + step) % outer_count
        start_s, start_t = coordinates(vertex)
        end_s, end_t = coordinates(next_vertex)
        if end_s <= start_s:
            raise ValueError(f"axis is not monotone before {distance_m * 1000:g} mm at edge {vertex}:{next_vertex}")
        if start_s <= distance_m <= end_s:
            fraction = (distance_m - start_s) / (end_s - start_s)
            return start_t + fraction * (end_t - start_t)
        vertex = next_vertex
    raise ValueError(f"no connected outer-arc crossing at {distance_m * 1000:g} mm")


result = {}
for name in ("round", "treble"):
    path = Path("Resources/meshes") / f"{name}.balloonmesh"
    asset = json.loads(path.read_text())
    positions = asset["keyframes"]["standard"]
    root_a, root_b = asset["nozzle"]["vertices"][0], asset["nozzle"]["vertices"][-1]
    center = tuple((positions[root_a][axis] + positions[root_b][axis]) / 2 for axis in ("x", "y"))
    outward = asset["nozzle"]["axis"]
    inward = (-outward["x"], -outward["y"])
    outer_count = asset["loops"][0]["count"]
    pairs = [(root_a - offset, root_b + offset) for offset in range(7)]
    sections = []
    for distance_mm in (1, 5, 10, 15, 20, 25, 30, 35, 40, 44):
        left = section_side(positions, root_a, -1, outer_count, center, inward, distance_mm / 1000)
        right = section_side(positions, root_b, 1, outer_count, center, inward, distance_mm / 1000)
        sections.append({
            "inward_axis_mm": distance_mm,
            "left_transverse_mm": round(left * 1000, 3),
            "right_transverse_mm": round(right * 1000, 3),
            "width_mm": round(abs(left - right) * 1000, 3),
        })
    result[name] = {
        "asset": str(path),
        "sourceSVG": asset["sourceSVG"],
        "outerLoopCount": outer_count,
        "nozzleVertices": asset["nozzle"]["vertices"],
        "rootPair": [root_a, root_b],
        "knotPair": asset["nozzle"]["knot"],
        "lipPair": asset["nozzle"]["lips"],
        "rootMidpoint_mm": [round(value * 1000, 3) for value in center],
        "rootWidth_mm": round(math.dist((positions[root_a]["x"], positions[root_a]["y"]), (positions[root_b]["x"], positions[root_b]["y"])) * 1000, 3),
        "inwardAxis": list(inward),
        "opposingSamples": [
            {
                "leftVertex": left,
                "rightVertex": right,
                "left": sample(positions[left], center, inward),
                "right": sample(positions[right], center, inward),
            }
            for left, right in pairs
        ],
        "sections": sections,
    }

print(json.dumps(result, ensure_ascii=False, indent=2))
