#!/usr/bin/env python3
import argparse
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parent
ACTIVATION_DISTANCE = 1e-5
NORMAL_AREA_SHARE_VERTEX_34 = 0.0002311313909900206
SHEAR_MODULUS = 73.94816028131501
KAPPA = SHEAR_MODULUS * NORMAL_AREA_SHARE_VERTEX_34 / ACTIVATION_DISTANCE**2


def add(a, b):
    return [a[0] + b[0], a[1] + b[1]]


def subtract(a, b):
    return [a[0] - b[0], a[1] - b[1]]


def scale(a, value):
    return [a[0] * value, a[1] * value]


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1]


def cross(a, b):
    return a[0] * b[1] - a[1] * b[0]


def length(a):
    return math.sqrt(dot(a, a))


def barrier_derivatives(distance):
    offset = distance - ACTIVATION_DISTANCE
    logarithm = math.log(distance / ACTIVATION_DISTANCE)
    first = KAPPA * (-2.0 * offset * logarithm - offset * offset / distance)
    second = KAPPA * (-2.0 * logarithm - 4.0 * offset / distance + offset * offset / distance**2)
    return first, second


def row_dot(row, direction):
    return sum(dot(value, direction[name]) for name, value in row.items())


def row_norm(row):
    return math.sqrt(sum(dot(value, value) for value in row.values()))


def evaluate(case, mode):
    edge0 = case["edge0"]
    edge1 = case["edge1"]
    vertex = case["vertex"]
    direction = {"a": case["edge0Direction"], "b": case["edge1Direction"], "v": case["vertexDirection"]}
    edge = subtract(edge1, edge0)
    relative = subtract(vertex, edge0)
    edge_direction = subtract(direction["b"], direction["a"])
    relative_direction = subtract(direction["v"], direction["a"])
    edge_length = length(edge)
    tangent = scale(edge, 1.0 / edge_length)
    c0 = cross(edge, relative)
    sign = 1.0 if c0 >= 0.0 else -1.0
    normal = scale([-edge[1], edge[0]], sign / edge_length)
    parameter = dot(relative, edge) / dot(edge, edge)
    distance = abs(c0) / edge_length
    a_row = {
        "v": tangent,
        "a": scale(tangent, -(1.0 - parameter)),
        "b": scale(tangent, -parameter),
    }
    b_row = {"a": scale(normal, -1.0), "b": normal}
    a_value = row_dot(a_row, direction)
    b_value = row_dot(b_row, direction)
    d_second_ab = -2.0 * a_value * b_value / edge_length - distance * b_value * b_value / edge_length**2
    c1 = cross(edge_direction, relative) + cross(edge, relative_direction)
    c2 = cross(edge_direction, relative_direction)
    edge_dot_direction = dot(edge, edge_direction)
    d_second_cross = sign * (
        2.0 * c2 / edge_length
        - 2.0 * c1 * edge_dot_direction / edge_length**3
        - c0 * dot(edge_direction, edge_direction) / edge_length**3
        + 3.0 * c0 * edge_dot_direction**2 / edge_length**5
    )
    first, second = barrier_derivatives(distance)
    a_norm = row_norm(a_row)
    b_norm = row_norm(b_row)
    u = (-first / edge_length) * a_norm * b_norm
    v_value = (-first * distance / edge_length**2) * b_norm * b_norm
    eigen_radius = math.hypot(v_value, 2.0 * u)
    lambda_plus = 0.5 * (v_value + eigen_radius)
    lambda_minus = 0.5 * (v_value - eigen_radius)
    eigen_norm = math.hypot(u, lambda_plus)
    a_weight = u / eigen_norm
    b_weight = lambda_plus / eigen_norm
    q_dot_direction = a_weight * a_value / a_norm + b_weight * b_value / b_norm
    psd_increment = 0.0 if mode == "omitted" else lambda_plus * q_dot_direction * q_dot_direction
    checks = {
        "interiorProjection": 0.0 < parameter < 1.0,
        "rowsOrthogonal": abs(sum(dot(a_row.get(name, [0.0, 0.0]), b_row.get(name, [0.0, 0.0])) for name in ["a", "b", "v"])) <= 1e-14,
        "secondDerivativeMatchesCross": abs(d_second_ab - d_second_cross) <= max(1e-15, abs(d_second_cross) * 1e-10),
        "positiveEigenvalue": lambda_plus > 0.0,
        "negativeEigenvalue": lambda_minus < 0.0,
        "psdIncrementPositive": psd_increment > 0.0,
    }
    return {
        "name": case["name"],
        "mode": mode,
        "distanceMeters": distance,
        "barrierFirstDerivativeNewtons": first,
        "barrierSecondDerivativeNewtonsPerMeter": second,
        "aValueMeters": a_value,
        "bValueMeters": b_value,
        "dSecondABMeters": d_second_ab,
        "dSecondCrossMeters": d_second_cross,
        "aRowNorm": a_norm,
        "bRowNorm": b_norm,
        "uJoules": u,
        "vJoules": v_value,
        "lambdaPlusJoules": lambda_plus,
        "lambdaMinusJoules": lambda_minus,
        "qDotDirectionMeters": q_dot_direction,
        "psdDirectionalIncrementJoules": psd_increment,
        "checks": checks,
        "passed": all(checks.values()),
    }


def fixed_edge_check():
    tangent = [0.6, 0.8]
    normal = [-0.8, 0.6]
    parameter = 0.3
    free_particles = {"v"}
    a_row = {name: value for name, value in {"v": tangent, "a": scale(tangent, -(1.0 - parameter)), "b": scale(tangent, -parameter)}.items() if name in free_particles}
    b_row = {name: value for name, value in {"a": scale(normal, -1.0), "b": normal}.items() if name in free_particles}
    return {
        "freeParticles": sorted(free_particles),
        "aRowNorm": row_norm(a_row),
        "bRowNorm": row_norm(b_row),
        "geometryRowAdded": row_norm(a_row) > 0.0 and row_norm(b_row) > 0.0,
        "passed": row_norm(a_row) == 1.0 and row_norm(b_row) == 0.0,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=["omitted", "candidate"], required=True)
    parser.add_argument("--output", required=True)
    arguments = parser.parse_args()
    source = Path(__file__).resolve().parents[1] / "contact-distance-precision" / "fixtures.json"
    cases = json.loads(source.read_text())["cases"]
    results = [evaluate(case, arguments.mode) for case in cases]
    fixed = fixed_edge_check()
    report = {
        "date": "2026-09-22",
        "taskID": "contact-geometric-curvature-freeze-2026-09-22",
        "mode": arguments.mode,
        "source": str(source),
        "fixedEdgeDegeneration": fixed,
        "passed": fixed["passed"] and all(result["passed"] for result in results),
        "results": results,
    }
    Path(arguments.output).write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    for result in results:
        print(f"{arguments.mode} {result['name']} passed={result['passed']} d2AB={result['dSecondABMeters']:.17g} d2Cross={result['dSecondCrossMeters']:.17g} lambdaPlus={result['lambdaPlusJoules']:.17g} psd={result['psdDirectionalIncrementJoules']:.17g}")
    print(f"fixed-edge passed={fixed['passed']} aNorm={fixed['aRowNorm']:.17g} bNorm={fixed['bRowNorm']:.17g} added={fixed['geometryRowAdded']}")
    raise SystemExit(0 if report["passed"] else 1)


if __name__ == "__main__":
    main()
