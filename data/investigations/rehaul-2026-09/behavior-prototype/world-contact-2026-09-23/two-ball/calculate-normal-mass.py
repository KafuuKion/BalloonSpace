#!/usr/bin/env python3
"""Recompute the 1.x standard-state construction mass of one mesh asset (normal keyframe) and its 2.x material-area coverage.

Generalization of physics-1x-mass-drag-audit/calculate-notes-normal-mass.py (decision 270) to a shape argument; the
formulas are unchanged. Usage: calculate-normal-mass.py <shape>, writes <shape>-normal-asset-values.json next to itself.
"""
import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[6]
SHAPE = sys.argv[1] if len(sys.argv) > 1 else "round"
ASSET_PATH = ROOT / f"Resources/meshes/{SHAPE}.balloonmesh"
OUT_PATH = Path(__file__).with_name(f"{SHAPE}-normal-asset-values.json")
asset = json.loads(ASSET_PATH.read_text())
points = asset["keyframes"]["standard"]


def polygon_area(indices):
    return 0.5 * sum(
        points[i]["x"] * points[indices[(k + 1) % len(indices)]]["y"]
        - points[i]["y"] * points[indices[(k + 1) % len(indices)]]["x"]
        for k, i in enumerate(indices)
    )


def region_area(indices):
    return abs(polygon_area(indices))

outer_net_area = sum(
    abs(polygon_area(list(range(loop["start"], loop["start"] + loop["count"]))))
    * (-1.0 if loop["kind"] == "hole" else 1.0)
    for loop in asset["loops"]
)
contour_edges = set()
for loop in asset["loops"]:
    ids = list(range(loop["start"], loop["start"] + loop["count"]))
    for k, i in enumerate(ids):
        j = ids[(k + 1) % len(ids)]
        contour_edges.add(frozenset((i, j)))
chamber_results = []
all_region_volumes = []
for chamber in asset["chambers"]:
    area = region_area(chamber["vertexIDs"])
    lam = chamber["lambdaStd"]
    perimeter = sum(
        math.dist((points[i]["x"], points[i]["y"]), (points[j]["x"], points[j]["y"]))
        for k, i in enumerate(chamber["vertexIDs"])
        for j in [chamber["vertexIDs"][(k + 1) % len(chamber["vertexIDs"])]]
        if frozenset((i, j)) in contour_edges
    )
    volume = 4.0 / (3.0 * math.sqrt(math.pi)) * area ** 1.5
    all_region_volumes.append((chamber["name"], volume))
    chamber_results.append({
        "name": chamber["name"],
        "kind": chamber["kind"],
        "standard_area_m2": area,
        "lambda_std": lam,
        "normal_perimeter_m": perimeter,
        "standard_volume_m3": volume,
        "standard_volume_l": volume * 1000.0,
    })
throat_results = []
for throat in asset["throats"]:
    area = region_area(throat["vertexIDs"])
    volume = 4.0 / (3.0 * math.sqrt(math.pi)) * area ** 1.5
    all_region_volumes.append((throat["name"], volume))
    throat_results.append({
        "name": throat["name"],
        "standard_area_m2": area,
        "standard_volume_m3": volume,
        "standard_volume_l": volume * 1000.0,
    })

# Defaults copied from PhysicsConstants, BalloonCalibration, LatexLaw and GasEnvironment.
R = 8.314_462_618
T = 293.15
P = 101_325.0
M_AIR = 28.97e-3
RHO_WATER = 998.21
RHO_AIR = P * M_AIR / (R * T)
CA = 0.5
LATEX_MASS = 2.8e-3
FLAT_BODY_WIDTH = 0.070
FLAT_BODY_LENGTH = 0.075
FLAT_TOTAL_LENGTH = 0.135
FLAT_NECK_WIDTH = 0.024
LATEX_DENSITY = 930.0
C1 = 0.18e6
C2 = 0.018e6
HARDEN_EXPONENT = 4.0
LAMBDA_MAX = (16.0 * 0.0254) / FLAT_BODY_WIDTH

two_layer_area = 2.0 * (
    math.pi / 4.0 * FLAT_BODY_LENGTH * FLAT_BODY_WIDTH
    + (FLAT_TOTAL_LENGTH - FLAT_BODY_LENGTH) * FLAT_NECK_WIDTH
)
t0 = LATEX_MASS / (LATEX_DENSITY * two_layer_area)
for chamber in chamber_results:
    lam = chamber["lambda_std"]
    area = chamber["standard_area_m2"]
    tension_x = (lam * lam - 1.0) / (LAMBDA_MAX * LAMBDA_MAX - 1.0)
    tension_x = min(max(tension_x, 0.0), 0.999)
    hardening = 1.0 / (1.0 - tension_x ** HARDEN_EXPONENT)
    membrane_tension = (
        2.0 * t0 * (C1 + C2 * lam * lam) * (1.0 - lam ** -6.0) * hardening
    )
    overpressure = membrane_tension * chamber["normal_perimeter_m"] / area
    moles = (P + overpressure) * chamber["standard_volume_m3"] / (R * T)
    gas_mass = moles * M_AIR
    chamber.update({
        "standard_overpressure_pa": overpressure,
        "standard_air_moles_mol": moles,
        "standard_air_mass_kg": gas_mass,
        "ambient_added_mass_kg": CA * RHO_AIR * chamber["standard_volume_m3"],
    })

throat_added_mass = sum(v * CA * RHO_AIR for name, v in all_region_volumes if name in {t["name"] for t in throat_results})
chamber_gas_mass = sum(c["standard_air_mass_kg"] for c in chamber_results)
chamber_added_mass = sum(c["ambient_added_mass_kg"] for c in chamber_results)
total_added_mass = chamber_added_mass + throat_added_mass
total_inertial_mass = LATEX_MASS + chamber_gas_mass + total_added_mass

# Verify that the 2.x material triangulation covers the same normal net area.
material_positions = [(p["x"], p["y"]) for p in points]
for point, weights in zip(asset["interior"]["interiorPoints"], asset["interior"]["meanValueWeights"]):
    xy = [0.0, 0.0]
    for index, weight in zip(weights["indices"], weights["weights"]):
        xy[0] += points[index]["x"] * weight
        xy[1] += points[index]["y"] * weight
    material_positions.append(tuple(xy))

def triangle_area(triangle):
    a, b, c = (material_positions[i] for i in triangle)
    return abs((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])) * 0.5

triangle_area_sum = sum(triangle_area(t) for t in asset["interior"]["triangles"])
triangle_mass_total = sum(
    LATEX_MASS * triangle_area(t) / (3.0 * triangle_area_sum) * 3.0
    for t in asset["interior"]["triangles"]
)
result = {
    "asset": str(ASSET_PATH.relative_to(ROOT)),
    "source_units": asset["units"],
    "source_shape": asset["shape"],
    "size_scale": 1.0,
    "normal_net_area_m2": outer_net_area,
    "chambers": chamber_results,
    "throats": throat_results,
    "default_air_density_kg_m3": RHO_AIR,
    "default_air_molar_mass_kg_per_mol": M_AIR,
    "ambient_pressure_pa": P,
    "temperature_k": T,
    "latex_mass_kg": LATEX_MASS,
    "calibrated_latex_t0_m": t0,
    "ambient_added_mass_by_chamber_kg": chamber_added_mass,
    "ambient_added_mass_by_throat_kg": throat_added_mass,
    "ambient_added_mass_total_kg": total_added_mass,
    "standard_air_mass_total_kg": chamber_gas_mass,
    "standard_inertial_mass_total_kg": total_inertial_mass,
    "standard_inertial_mass_total_g": total_inertial_mass * 1000.0,
    "ratio_to_2x_prototype_2_8g": total_inertial_mass / LATEX_MASS,
    "liquid_water_mass_at_chamber_standard_volume_kg": RHO_WATER * sum(c["standard_volume_m3"] for c in chamber_results),
    "material_triangle_count": len(asset["interior"]["triangles"]),
    "normal_material_triangle_area_sum_m2": triangle_area_sum,
    "triangle_area_minus_normal_net_area_m2": triangle_area_sum - outer_net_area,
    "triangle_area_weighted_latex_mass_sum_kg": triangle_mass_total,
    "mass_allocation_interpretation": "Total latex mass is conserved by triangle area weighting; this does not specify a real 3D added-mass distribution.",
}
OUT_PATH.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n")
print(json.dumps(result, indent=2, sort_keys=True))
