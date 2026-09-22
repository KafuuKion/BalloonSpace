#!/usr/bin/env python3
import argparse
import json
import math
from decimal import Decimal, localcontext
from pathlib import Path

ROOT = Path(__file__).resolve().parent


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


def decimal_reference(case):
    with localcontext() as context:
        context.prec = 50
        values = [[Decimal.from_float(component) for component in pair] for pair in [case["edge0"], case["edge1"], case["vertex"], case["edge0Direction"], case["edge1Direction"], case["vertexDirection"]]]
        edge0, edge1, vertex, edge0_direction, edge1_direction, vertex_direction = values
        edge = [edge1[0] - edge0[0], edge1[1] - edge0[1]]
        relative = [vertex[0] - edge0[0], vertex[1] - edge0[1]]
        edge_direction = [edge1_direction[0] - edge0_direction[0], edge1_direction[1] - edge0_direction[1]]
        relative_direction = [vertex_direction[0] - edge0_direction[0], vertex_direction[1] - edge0_direction[1]]
        edge_squared = edge[0] * edge[0] + edge[1] * edge[1]
        edge_length = edge_squared.sqrt()
        edge_parameter = (relative[0] * edge[0] + relative[1] * edge[1]) / edge_squared
        c0 = edge[0] * relative[1] - edge[1] * relative[0]
        c1 = edge_direction[0] * relative[1] - edge_direction[1] * relative[0] + edge[0] * relative_direction[1] - edge[1] * relative_direction[0]
        edge_dot_direction = edge[0] * edge_direction[0] + edge[1] * edge_direction[1]
        sign = Decimal(1) if c0 >= 0 else Decimal(-1)
        derivative = sign * (c1 / edge_length - c0 * edge_dot_direction / edge_length**3)
        return float(edge_parameter), float(abs(c0) / edge_length), float(derivative)


def evaluate(case, mode):
    edge = subtract(case["edge1"], case["edge0"])
    relative = subtract(case["vertex"], case["edge0"])
    edge_squared = dot(edge, edge)
    edge_length = math.sqrt(edge_squared)
    parameter = min(max(dot(relative, edge) / edge_squared, 0.0), 1.0)
    if mode == "old":
        closest = add(case["edge0"], scale(edge, parameter))
        delta = subtract(case["vertex"], closest)
        distance = length(delta)
        normal = scale(delta, 1.0 / distance)
    else:
        signed_twice_area = cross(edge, relative)
        sign = 1.0 if signed_twice_area >= 0.0 else -1.0
        distance = abs(signed_twice_area) / edge_length
        normal = scale([-edge[1], edge[0]], sign / edge_length)
    vertex_gradient = normal
    edge0_gradient = scale(normal, -(1.0 - parameter))
    edge1_gradient = scale(normal, -parameter)
    derivative = dot(vertex_gradient, case["vertexDirection"]) + dot(edge0_gradient, case["edge0Direction"]) + dot(edge1_gradient, case["edge1Direction"])
    reference_parameter, reference_distance, reference_derivative = decimal_reference(case)
    derivative_tolerance = max(1e-15, abs(reference_derivative) * 1e-8)
    checks = {
        "interiorProjection": 0.0 < parameter < 1.0,
        "parameterMatchesDecimal": abs(parameter - reference_parameter) <= 1e-14,
        "normalIsUnit": abs(length(normal) - 1.0) <= 1e-14,
        "normalIsPerpendicular": abs(dot(normal, scale(edge, 1.0 / edge_length))) <= 1e-14,
        "distanceMatchesDecimal": abs(distance - reference_distance) <= max(1e-18, reference_distance * 1e-6),
        "derivativeMatchesDecimal": abs(derivative - reference_derivative) <= derivative_tolerance,
    }
    return {
        "name": case["name"],
        "mode": mode,
        "parameter": parameter,
        "distanceMeters": distance,
        "normal": normal,
        "normalDotUnitEdge": dot(normal, scale(edge, 1.0 / edge_length)),
        "directionalDerivativeMeters": derivative,
        "decimalReferenceDirectionalDerivativeMeters": reference_derivative,
        "directionalDerivativeErrorMeters": derivative - reference_derivative,
        "checks": checks,
        "passed": all(checks.values()),
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mode", choices=["old", "new"], required=True)
    parser.add_argument("--output", required=True)
    arguments = parser.parse_args()
    cases = json.loads((ROOT / "fixtures.json").read_text())["cases"]
    results = [evaluate(case, arguments.mode) for case in cases]
    report = {
        "date": "2026-09-22",
        "taskID": "contact-distance-precision-2026-09-22",
        "mode": arguments.mode,
        "reference": "50-digit Decimal from exact binary64 fixture values",
        "passed": all(result["passed"] for result in results),
        "results": results,
    }
    Path(arguments.output).write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    for result in results:
        print(f"{arguments.mode} {result['name']} passed={result['passed']} normalDotEdge={result['normalDotUnitEdge']:.17g} derivative={result['directionalDerivativeMeters']:.17g} reference={result['decimalReferenceDirectionalDerivativeMeters']:.17g}")
    raise SystemExit(0 if report["passed"] else 1)


if __name__ == "__main__":
    main()
