#!/usr/bin/env python3
"""Analytic boundary-only examples for a corrected 2D curve barrier."""

import json
import math


H = 1.0  # Example length unit; ratios are independent of this choice.


def barrier(distance):
    if distance >= H:
        return 0.0
    return -(distance - H) ** 2 * math.log(distance / H)


def barrier_prime(distance):
    return -2 * (distance - H) * math.log(distance / H) - (distance - H) ** 2 / distance


def distance(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def point_edge_projection(point, a, b):
    ux, uy = b[0] - a[0], b[1] - a[1]
    t = ((point[0] - a[0]) * ux + (point[1] - a[1]) * uy) / (ux * ux + uy * uy)
    t = max(0.0, min(1.0, t))
    return distance(point, (a[0] + t * ux, a[1] + t * uy)), t


def point_edge_distance(point, a, b):
    return point_edge_projection(point, a, b)[0]


def curve_density(point, loops):
    edge_sum = sum(
        barrier(point_edge_distance(point, loop[i], loop[(i + 1) % len(loop)]))
        for loop in loops for i in range(len(loop))
    )
    vertex_correction = sum(barrier(distance(point, vertex)) for loop in loops for vertex in loop)
    return edge_sum, vertex_correction, edge_sum - vertex_correction


def directed_nodal_integral(source_loop, target_loops):
    return sum(
        0.5 * (distance(source_loop[i], source_loop[i - 1]) + distance(source_loop[i], source_loop[(i + 1) % len(source_loop)]))
        * curve_density(point, target_loops)[2]
        for i, point in enumerate(source_loop)
    )


query = (0.0, 0.5)
flat = [(-2.0, 0.0), (2.0, 0.0), (2.0, -3.0), (-2.0, -3.0)]
flat_split = [(-2.0, 0.0), (0.0, 0.0), (2.0, 0.0), (2.0, -3.0), (-2.0, -3.0)]
concave = [(-1.0, 1.0), (0.0, 0.0), (1.0, 1.0), (1.0, -2.0), (-1.0, -2.0)]
upper = [(-2.0, 1.0), (2.0, 1.0), (2.0, 3.0), (-2.0, 3.0)]
source = [(-0.3, 0.5), (0.3, 0.7), (0.3, 3.0), (-0.3, 3.0)]
source_split = [source[0], (0.0, 0.6), *source[1:]]

unsplit = curve_density(query, [flat])
split = curve_density(query, [flat_split])
one_endpoint_query = (0.25, 0.5)
one_endpoint = curve_density(one_endpoint_query, [flat_split])
corner = curve_density(query, [concave])
two_sides = curve_density(query, [flat, upper])
source_unsplit = directed_nodal_integral(source, [flat])
source_split_value = directed_nodal_integral(source_split, [flat])

assert math.isclose(split[0], 2 * unsplit[0], rel_tol=1e-12)
assert math.isclose(split[2], unsplit[2], rel_tol=1e-12)
assert math.isclose(one_endpoint[2], barrier(0.5), rel_tol=1e-12)
assert math.isclose(-2 * barrier_prime(0.5) + barrier_prime(0.5), -barrier_prime(0.5), rel_tol=1e-12)
assert corner[2] > max(barrier(point_edge_distance(query, concave[0], concave[1])), barrier(point_edge_distance(query, concave[1], concave[2])))
assert math.isclose(two_sides[2], 2 * unsplit[2], rel_tol=1e-12)
assert not math.isclose(source_unsplit, source_split_value, rel_tol=1e-6)

print(json.dumps({
    "units": "H=1 geometry length unit; density has length squared; directed integral has length cubed; multiply by mu/H and 1/2 for joules",
    "fixedQueryFlatTarget": {
        "unsplitEdgeSum": unsplit[0], "unsplitCorrected": unsplit[2],
        "splitEdgeSum": split[0], "splitVertexCorrection": split[1], "splitCorrected": split[2],
        "unsplitAndSplitQueryNormalForcePerPositiveCoefficient": -barrier_prime(0.5),
    },
    "sharedVertexLocalGroups": {
        "bothEndpoint": {
            "edgeParameters": [point_edge_projection(query, flat_split[0], flat_split[1])[1], point_edge_projection(query, flat_split[1], flat_split[2])[1]],
            "corrected": split[2], "remainingPrimitive": "point-point",
        },
        "oneEndpointOneInterior": {
            "edgeParameters": [point_edge_projection(one_endpoint_query, flat_split[0], flat_split[1])[1], point_edge_projection(one_endpoint_query, flat_split[1], flat_split[2])[1]],
            "corrected": one_endpoint[2], "remainingPrimitive": "point-edge",
        },
        "bothInterior": {
            "edgeParameters": [point_edge_projection(query, concave[0], concave[1])[1], point_edge_projection(query, concave[1], concave[2])[1]],
            "corrected": corner[2], "remainingPrimitive": "two point-edge minus point-point",
        },
    },
    "concaveTarget": {"corrected": corner[2], "nearestEdgeBarrier": barrier(0.5 / math.sqrt(2))},
    "twoIndependentTargetLoops": {"corrected": two_sides[2], "oneLoopCorrected": unsplit[2]},
    "closedSourceLoopMidpointInsertion": {
        "unsplitDirectedNodeIntegral": source_unsplit,
        "splitDirectedNodeIntegral": source_split_value,
        "relativeDifference": (source_split_value - source_unsplit) / source_unsplit,
    },
}, indent=2))
