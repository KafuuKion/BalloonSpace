#!/usr/bin/env python3
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parent
TOLERANCE = 1e-9


def cross(a, b, c):
    return (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])


def on_segment(point, start, end):
    return min(start[0], end[0]) - TOLERANCE <= point[0] <= max(start[0], end[0]) + TOLERANCE and min(start[1], end[1]) - TOLERANCE <= point[1] <= max(start[1], end[1]) + TOLERANCE


def intersection(a, b, c, d):
    values = [cross(a, b, c), cross(a, b, d), cross(c, d, a), cross(c, d, b)]
    strict = values[0] * values[1] < 0.0 and values[2] * values[3] < 0.0
    tolerant = strict or (abs(values[0]) <= TOLERANCE and on_segment(c, a, b)) or (abs(values[1]) <= TOLERANCE and on_segment(d, a, b)) or (abs(values[2]) <= TOLERANCE and on_segment(a, c, d)) or (abs(values[3]) <= TOLERANCE and on_segment(b, c, d))
    return strict, tolerant, values


def point_segment_distance(point, start, end):
    edge = (end[0] - start[0], end[1] - start[1])
    squared = edge[0] * edge[0] + edge[1] * edge[1]
    if squared == 0.0:
        return math.hypot(point[0] - start[0], point[1] - start[1])
    fraction = max(0.0, min(1.0, ((point[0] - start[0]) * edge[0] + (point[1] - start[1]) * edge[1]) / squared))
    closest = (start[0] + fraction * edge[0], start[1] + fraction * edge[1])
    return math.hypot(point[0] - closest[0], point[1] - closest[1])


def segment_distance(positions, first, second):
    a, b = positions[first[0]], positions[first[1]]
    c, d = positions[second[0]], positions[second[1]]
    strict, _, _ = intersection(a, b, c, d)
    if strict:
        return 0.0
    return min(point_segment_distance(a, c, d), point_segment_distance(b, c, d), point_segment_distance(c, a, b), point_segment_distance(d, a, b))


def edges(shape):
    counts = [96] if shape == "round" else [96, 48]
    result = []
    start = 0
    for ring, count in enumerate(counts):
        indices = list(range(start, start + count))
        kind = "outer" if ring == 0 else "hole"
        for edge, vertex in enumerate(indices):
            result.append({"ring": ring, "kind": kind, "edge": edge, "vertices": [vertex, indices[(edge + 1) % count]]})
        start += count
    return result


def analyze(shape):
    path = ROOT / f"{shape}-sharedCavity-barrier.json"
    report = json.loads(path.read_text())
    bracket = report["failureBracket"]
    previous = bracket["previousPositionsMeters"]
    failure = bracket["failurePositionsMeters"]
    boundary_edges = edges(shape)
    tolerant_hits = []
    minimum = {"distanceMeters": math.inf}
    for first_index, first in enumerate(boundary_edges):
        for second in boundary_edges[first_index + 1:]:
            if set(first["vertices"]) & set(second["vertices"]):
                continue
            strict, tolerant, crosses = intersection(
                failure[first["vertices"][0]], failure[first["vertices"][1]],
                failure[second["vertices"][0]], failure[second["vertices"][1]],
            )
            current_distance = segment_distance(failure, first["vertices"], second["vertices"])
            if current_distance < minimum["distanceMeters"]:
                minimum = {"first": first, "second": second, "distanceMeters": current_distance}
            if tolerant:
                tolerant_hits.append({
                    "first": first,
                    "second": second,
                    "strictProperCrossing": strict,
                    "orientedCrossProductsSquareMeters": crosses,
                    "previousDistanceMeters": segment_distance(previous, first["vertices"], second["vertices"]),
                    "failureDistanceMeters": current_distance,
                })
    return {
        "shape": shape,
        "previousFrame": bracket["previousFrame"],
        "failureFrame": bracket["failureFrame"],
        "kernelStaticIntersectionToleranceMixedUnits": TOLERANCE,
        "minimumNonAdjacentBoundaryGap": minimum,
        "toleranceIntersectionCount": len(tolerant_hits),
        "strictProperCrossingCount": sum(item["strictProperCrossing"] for item in tolerant_hits),
        "toleranceIntersections": tolerant_hits,
    }


output = {"date": "2026-09-21", "results": [analyze("round"), analyze("treble")]}
(ROOT / "failure-geometry.json").write_text(json.dumps(output, indent=2) + "\n")
for result in output["results"]:
    print(f"FAILURE-GEOMETRY shape={result['shape']} frame={result['failureFrame']} strict={result['strictProperCrossingCount']} tolerant={result['toleranceIntersectionCount']} minimumGap={result['minimumNonAdjacentBoundaryGap']['distanceMeters']}")
