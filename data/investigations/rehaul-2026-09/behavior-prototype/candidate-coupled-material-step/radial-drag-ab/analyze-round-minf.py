#!/usr/bin/env python3
import json
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPOSITORY = next(parent for parent in HERE.parents if (parent / ".git").exists())
asset = json.loads((REPOSITORY / "Resources/meshes/round.balloonmesh").read_text())
scene = json.loads((HERE / "round-sharedCavity-barrier.json").read_text())
frame = scene["frames"][-1]
actual = scene["failureBracket"]["failurePositionsMeters"]
normal = [[point["x"], point["y"]] for point in asset["keyframes"]["standard"]]
normal += [[point["x"], point["y"]] for point in asset["interior"]["interiorPoints"]]
triangles = asset["interior"]["triangles"]


def subtract(a, b):
    return [a[0] - b[0], a[1] - b[1]]


def length(vector):
    return math.hypot(vector[0], vector[1])


def cross(a, b):
    return a[0] * b[1] - a[1] * b[0]


def evaluate(vertices):
    i0, i1, i2 = vertices
    r1 = subtract(normal[i1], normal[i0])
    r2 = subtract(normal[i2], normal[i0])
    determinant_reference = cross(r1, r2)
    inv00 = r2[1] / determinant_reference
    inv01 = -r2[0] / determinant_reference
    inv10 = -r1[1] / determinant_reference
    inv11 = r1[0] / determinant_reference
    a = subtract(actual[i1], actual[i0])
    b = subtract(actual[i2], actual[i0])
    f1 = [a[0] * inv00 + b[0] * inv10, a[1] * inv00 + b[1] * inv10]
    f2 = [a[0] * inv01 + b[0] * inv11, a[1] * inv01 + b[1] * inv11]
    determinant_f = cross(f1, f2)
    c1 = 0.5 * (length(f1) ** 2 - length(f2) ** 2)
    c2 = f1[0] * f2[0] + f1[1] * f2[1]
    reference_area = 0.5 * abs(determinant_reference)
    mu2d = 20.0 / math.sqrt(0.07353615975893806)
    shape_energy = 0.5 * mu2d * reference_area * (c1 * c1 + c2 * c2)
    actual_double_area = cross(a, b)
    reference_lengths = [length(r1), length(subtract(normal[i2], normal[i1])), length(r2)]
    actual_lengths = [length(a), length(subtract(actual[i2], actual[i1])), length(b)]
    return {
        "triangleVertices": vertices,
        "determinantF": determinant_f,
        "F": [[f1[0], f2[0]], [f1[1], f2[1]]],
        "columnLengths": [length(f1), length(f2)],
        "c1": c1,
        "c2": c2,
        "referenceAreaSquareMeters": reference_area,
        "actualSignedAreaSquareMeters": 0.5 * actual_double_area,
        "localAreaResidualSquareMeters": 0.5 * actual_double_area - 0.5 * determinant_reference,
        "referenceEdgeLengthsMeters": reference_lengths,
        "actualEdgeLengthsMeters": actual_lengths,
        "shapeEnergyJoules": shape_energy,
        "shearModulusMu2DNewtonsPerMeter": mu2d,
        "referencePositionsMeters": [normal[i0], normal[i1], normal[i2]],
        "actualPositionsMeters": [actual[i0], actual[i1], actual[i2]],
    }


evaluations = [evaluate(vertices) for vertices in triangles]
minimum_index = min(range(len(evaluations)), key=lambda index: evaluations[index]["determinantF"])
minimum = evaluations[minimum_index]
nozzle = set(asset["nozzle"]["vertices"])
knot = set(asset["nozzle"]["knot"])
vertices = set(minimum["triangleVertices"])
classification = "knot" if knot <= vertices else ("neck" if vertices & nozzle else "body")
output = {
    "date": "2026-09-21",
    "sourceScene": "round-sharedCavity-barrier radial drag release frame 51",
    "triangleIndex": minimum_index,
    "classification": classification,
    "fixedAnchorVerticesInTriangle": sorted(vertices & {92, 91}),
    "globalCavityAreaResidualSquareMeters": frame["areaResidualSquareMeters"],
    "minimum": minimum,
    "interpretationBoundary": "offline geometry and model-energy evaluation only; it does not identify a unique causal mechanism",
}
(HERE / "round-minf-triangle.json").write_text(json.dumps(output, indent=2) + "\n")
print(f"ROUND-MINF triangle={minimum_index} vertices={minimum['triangleVertices']} class={classification} detF={minimum['determinantF']} columns={minimum['columnLengths']} localAreaResidual={minimum['localAreaResidualSquareMeters']} shapeEnergy={minimum['shapeEnergyJoules']}")
