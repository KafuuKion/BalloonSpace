#!/usr/bin/env python3
import json
import math
from decimal import Decimal, localcontext
from pathlib import Path

ROOT = Path(__file__).resolve().parent
ACTIVATION_DISTANCE = 1e-5
NORMAL_MATERIAL_AREA_SHARE_VERTEX_34 = 0.0002311313909900206
SHEAR_MODULUS = 73.94816028131501
STIFFNESS_KAPPA_VERTEX_34 = SHEAR_MODULUS * NORMAL_MATERIAL_AREA_SHARE_VERTEX_34 / (ACTIVATION_DISTANCE * ACTIVATION_DISTANCE)


def add(a, b):
    return [a[0] + b[0], a[1] + b[1]]


def subtract(a, b):
    return [a[0] - b[0], a[1] - b[1]]


def scale(a, value):
    return [a[0] * value, a[1] * value]


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1]


def length(a):
    return math.sqrt(dot(a, a))


def point_edge(vertex, edge0, edge1, vertex_direction, edge0_direction, edge1_direction, reported_fraction):
    edge = subtract(edge1, edge0)
    length_squared = dot(edge, edge)
    parameter = min(max(dot(subtract(vertex, edge0), edge) / length_squared, 0.0), 1.0)
    closest = add(edge0, scale(edge, parameter))
    delta = subtract(vertex, closest)
    distance = length(delta)
    normal = scale(delta, 1.0 / distance)
    unit_edge = scale(edge, 1.0 / math.sqrt(length_squared))
    gradient_vertex = normal
    gradient_edge0 = scale(normal, -(1.0 - parameter))
    gradient_edge1 = scale(normal, -parameter)
    directional_derivative = (
        dot(gradient_vertex, vertex_direction)
        + dot(gradient_edge0, edge0_direction)
        + dot(gradient_edge1, edge1_direction)
    )
    reported_vertex = add(vertex, scale(vertex_direction, reported_fraction))
    reported_edge0 = add(edge0, scale(edge0_direction, reported_fraction))
    reported_edge1 = add(edge1, scale(edge1_direction, reported_fraction))
    reported_edge = subtract(reported_edge1, reported_edge0)
    reported_parameter = min(max(dot(subtract(reported_vertex, reported_edge0), reported_edge) / dot(reported_edge, reported_edge), 0.0), 1.0)
    reported_distance = length(subtract(reported_vertex, add(reported_edge0, scale(reported_edge, reported_parameter))))
    return {
        "distanceMeters": distance,
        "edgeParameter": parameter,
        "activeBarrierContact": distance < ACTIVATION_DISTANCE,
        "distanceGradientDotUnscaledNewtonDirectionMeters": directional_derivative,
        "direction": "closing" if directional_derivative < 0.0 else "opening-or-tangent",
        "kernelProjectionNormal": normal,
        "kernelProjectionNormalDotUnitEdge": dot(normal, unit_edge),
        "distanceAtCCDReportedFractionMeters": reported_distance,
        "edgeParameterAtCCDReportedFraction": reported_parameter,
    }


def decimal_from_float(value):
    return Decimal.from_float(value)


def decimal_subtract(a, b):
    return [a[0] - b[0], a[1] - b[1]]


def decimal_dot(a, b):
    return a[0] * b[0] + a[1] * b[1]


def decimal_cross(a, b):
    return a[0] * b[1] - a[1] * b[0]


def precise_cross_reference(edge0, edge1, vertex, edge0_direction, edge1_direction, vertex_direction):
    with localcontext() as context:
        context.prec = 50
        values = [[decimal_from_float(component) for component in pair] for pair in [edge0, edge1, vertex, edge0_direction, edge1_direction, vertex_direction]]
        edge0_d, edge1_d, vertex_d, edge0_direction_d, edge1_direction_d, vertex_direction_d = values
        edge = decimal_subtract(edge1_d, edge0_d)
        relative = decimal_subtract(vertex_d, edge0_d)
        edge_direction = decimal_subtract(edge1_direction_d, edge0_direction_d)
        relative_direction = decimal_subtract(vertex_direction_d, edge0_direction_d)
        c0 = decimal_cross(edge, relative)
        c1 = decimal_cross(edge_direction, relative) + decimal_cross(edge, relative_direction)
        c2 = decimal_cross(edge_direction, relative_direction)
        edge_length = decimal_dot(edge, edge).sqrt()
        edge_dot_direction = decimal_dot(edge, edge_direction)
        sign = Decimal(1) if c0 >= 0 else Decimal(-1)
        distance_first_derivative = sign * (c1 / edge_length - c0 * edge_dot_direction / edge_length**3)
        discriminant = c1 * c1 - Decimal(4) * c2 * c0
        square_root = discriminant.sqrt()
        roots = [(-c1 - square_root) / (Decimal(2) * c2), (-c1 + square_root) / (Decimal(2) * c2)]
        positive_roots = [value for value in roots if value >= 0 and value <= 1]
        return {
            "distanceFirstDerivativeMeters": str(distance_first_derivative),
            "ccdQuadraticRoot": str(min(positive_roots)),
        }


def blocking_curvature(first, second, first_direction, second_direction, outer):
    edge0, edge1 = first
    vertex = second[1]
    edge0_direction, edge1_direction = first_direction
    vertex_direction = second_direction[1]
    edge = subtract(edge1, edge0)
    relative = subtract(vertex, edge0)
    edge_direction = subtract(edge1_direction, edge0_direction)
    relative_direction = subtract(vertex_direction, edge0_direction)
    edge_length = length(edge)
    edge_dot_direction = dot(edge, edge_direction)
    c0 = edge[0] * relative[1] - edge[1] * relative[0]
    c1 = edge_direction[0] * relative[1] - edge_direction[1] * relative[0] + edge[0] * relative_direction[1] - edge[1] * relative_direction[0]
    c2 = edge_direction[0] * relative_direction[1] - edge_direction[1] * relative_direction[0]
    sign = 1.0 if c0 >= 0.0 else -1.0
    oriented_perpendicular_normal = scale([-edge[1], edge[0]], sign / edge_length)
    oriented_perpendicular_j_dot_direction = dot(
        oriented_perpendicular_normal,
        subtract(vertex_direction, add(edge0_direction, scale(edge_direction, dot(relative, edge) / dot(edge, edge)))),
    )
    analytic_distance_first_derivative = sign * (c1 / edge_length - c0 * edge_dot_direction / edge_length**3)
    distance_second_derivative = sign * (
        2.0 * c2 / edge_length
        - 2.0 * c1 * edge_dot_direction / edge_length**3
        - c0 * dot(edge_direction, edge_direction) / edge_length**3
        + 3.0 * c0 * edge_dot_direction**2 / edge_length**5
    )
    point_edge_value = point_edge(vertex, edge0, edge1, vertex_direction, edge0_direction, edge1_direction, 0.0)
    distance = point_edge_value["distanceMeters"]
    distance_first_derivative = point_edge_value["distanceGradientDotUnscaledNewtonDirectionMeters"]
    offset = distance - ACTIVATION_DISTANCE
    logarithm = math.log(distance / ACTIVATION_DISTANCE)
    first_derivative = STIFFNESS_KAPPA_VERTEX_34 * (-2.0 * offset * logarithm - offset * offset / distance)
    second_derivative = STIFFNESS_KAPPA_VERTEX_34 * (-2.0 * logarithm - 4.0 * offset / distance + offset * offset / (distance * distance))
    gauss_newton_curvature = second_derivative * distance_first_derivative * distance_first_derivative
    cross_reference_gauss_newton_curvature = second_derivative * analytic_distance_first_derivative * analytic_distance_first_derivative
    omitted_geometric_curvature = first_derivative * distance_second_derivative
    approximate_full_directional_curvature = -outer["gradientDotDirectionJoules"]
    precise = precise_cross_reference(edge0, edge1, vertex, edge0_direction, edge1_direction, vertex_direction)
    discriminant = c1 * c1 - 4.0 * c2 * c0
    roots = [(-c1 - math.sqrt(discriminant)) / (2.0 * c2), (-c1 + math.sqrt(discriminant)) / (2.0 * c2)]
    ccd_quadratic_root = min(value for value in roots if 0.0 <= value <= 1.0)
    return {
        "vertex": outer["ccdSecondEdgeVertices"][1],
        "edgeVertices": outer["ccdFirstEdgeVertices"],
        "edgeParameter": point_edge_value["edgeParameter"],
        "distanceMeters": distance,
        "distanceFirstDerivativeMeters": distance_first_derivative,
        "distanceFirstDerivativeDirection": "closing" if distance_first_derivative < 0.0 else "opening-or-tangent",
        "kernelProjectionNormal": point_edge_value["kernelProjectionNormal"],
        "kernelProjectionNormalDotUnitEdge": point_edge_value["kernelProjectionNormalDotUnitEdge"],
        "orientedPerpendicularUnitNormal": oriented_perpendicular_normal,
        "orientedPerpendicularNormalDotUnitEdge": dot(oriented_perpendicular_normal, scale(edge, 1.0 / edge_length)),
        "orientedPerpendicularJDotDirectionMeters": oriented_perpendicular_j_dot_direction,
        "analyticCrossJDotDirectionDoubleMeters": analytic_distance_first_derivative,
        "analyticCrossJDotDirectionDecimal50FromDoubleMeters": precise["distanceFirstDerivativeMeters"],
        "ccdQuadraticRootDouble": ccd_quadratic_root,
        "ccdQuadraticRootDecimal50FromDouble": precise["ccdQuadraticRoot"],
        "reportedCCDFraction": outer["ccdFractionAfterMaterialScale"],
        "c0SquareMeters": c0,
        "c1SquareMeters": c1,
        "c2SquareMeters": c2,
        "edgeLengthMeters": edge_length,
        "edgeDotDirectionSquareMeters": edge_dot_direction,
        "distanceSecondDerivativeMeters": distance_second_derivative,
        "barrierFirstDerivativeNewtons": first_derivative,
        "barrierSecondDerivativeNewtonsPerMeter": second_derivative,
        "existingGaussNewtonCurvatureJoules": gauss_newton_curvature,
        "crossReferenceGaussNewtonCurvatureJoules": cross_reference_gauss_newton_curvature,
        "omittedGeometricCurvatureJoules": omitted_geometric_curvature,
        "omittedToExistingCurvatureRatio": omitted_geometric_curvature / gauss_newton_curvature,
        "omittedToCrossReferenceGaussNewtonCurvatureRatio": omitted_geometric_curvature / cross_reference_gauss_newton_curvature,
        "approximateFullDirectionalCurvatureJoules": approximate_full_directional_curvature,
        "fullQuadraticMinimizerWithoutOmittedTerm": 1.0,
        "fullQuadraticMinimizerIncludingThisOmittedTermUsingKernelDirection": approximate_full_directional_curvature / (approximate_full_directional_curvature + omitted_geometric_curvature),
        "acceptedScale": outer["acceptedScale"],
    }


def derive_pair(outer):
    first = outer.get("ccdFirstEdgeStartMeters")
    second = outer.get("ccdSecondEdgeStartMeters")
    first_sweep = outer.get("ccdFirstEdgeSweptDisplacementsMeters")
    second_sweep = outer.get("ccdSecondEdgeSweptDisplacementsMeters")
    material_scale = outer["materialScale"]
    reported_fraction = outer["ccdFractionAfterMaterialScale"] * material_scale
    if first is None or second is None or first_sweep is None or second_sweep is None:
        return None
    first_direction = [scale(value, 1.0 / material_scale) for value in first_sweep]
    second_direction = [scale(value, 1.0 / material_scale) for value in second_sweep]
    queries = [
        ("first0-to-second-edge", first[0], second[0], second[1], first_direction[0], second_direction[0], second_direction[1]),
        ("first1-to-second-edge", first[1], second[0], second[1], first_direction[1], second_direction[0], second_direction[1]),
        ("second0-to-first-edge", second[0], first[0], first[1], second_direction[0], first_direction[0], first_direction[1]),
        ("second1-to-first-edge", second[1], first[0], first[1], second_direction[1], first_direction[0], first_direction[1]),
    ]
    return {
        "firstEdgeVertices": outer["ccdFirstEdgeVertices"],
        "secondEdgeVertices": outer["ccdSecondEdgeVertices"],
        "firstEdgeStartMeters": first,
        "secondEdgeStartMeters": second,
        "firstEdgeUnscaledNewtonDirectionsMeters": first_direction,
        "secondEdgeUnscaledNewtonDirectionsMeters": second_direction,
        "pointEdgeQueries": [dict(query=name, **point_edge(vertex, edge0, edge1, vertex_direction, edge0_direction, edge1_direction, reported_fraction)) for name, vertex, edge0, edge1, vertex_direction, edge0_direction, edge1_direction in queries],
        "blockingVertex34Edge11To12Curvature": blocking_curvature(first, second, first_direction, second_direction, outer),
    }


def main():
    raw = json.loads((ROOT / "results.json").read_text())
    frames = []
    for frame in raw["selectedFrames"]:
        outers = []
        for outer in frame["outerDiagnostics"]:
            pair = derive_pair(outer)
            outers.append({
                "substepIndex": outer["substepIndex"],
                "outerIteration": outer["outerIteration"],
                "materialScale": outer["materialScale"],
                "ccdFractionAfterMaterialScale": outer.get("ccdFractionAfterMaterialScale"),
                "feasibilityScaleBeforeLineSearch": outer["feasibilityScaleBeforeLineSearch"],
                "lineSearchHalvings": outer["lineSearchHalvings"],
                "acceptedScale": outer["acceptedScale"],
                "unscaledNewtonMaximumDisplacementMeters": outer["unscaledNewtonMaximumDisplacementMeters"],
                "gradientDotDirectionJoules": outer["gradientDotDirectionJoules"],
                "actualDecreaseJoules": outer["actualDecreaseJoules"],
                "blockingPairGeometry": pair,
            })
        frames.append({"frame": frame["frame"], "stopReason": frame["stopReason"], "outerDiagnostics": outers})
    output = {
        "date": "2026-09-22",
        "taskID": "contact-separated-recovery-diagnosis-2026-09-22",
        "source": "results.json",
        "activationDistanceMeters": ACTIVATION_DISTANCE,
        "normalMaterialAreaShareVertex34SquareMeters": NORMAL_MATERIAL_AREA_SHARE_VERTEX_34,
        "shearModulusNewtonsPerMeter": SHEAR_MODULUS,
        "stiffnessKappaVertex34": STIFFNESS_KAPPA_VERTEX_34,
        "method": "Apply both the Kernel projection-residual normal and the oriented-cross analytic distance derivative to the recorded blocking-edge endpoints. Convert each original binary64 value exactly to 50-digit Decimal for an independent analytic derivative and quadratic-root check. Divide recorded CCD swept displacement by materialScale to recover the unscaled Newton direction at those endpoints.",
        "frames": frames,
    }
    (ROOT / "analysis.json").write_text(json.dumps(output, indent=2, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
