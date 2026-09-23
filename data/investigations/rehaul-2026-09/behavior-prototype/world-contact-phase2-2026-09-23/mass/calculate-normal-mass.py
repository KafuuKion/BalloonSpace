#!/usr/bin/env python3
"""1.x standard-state construction masses of one body, split into inertial and weight mass (decision 272 phase 2 I2).

Extension of world-contact-2026-09-23/two-ball/calculate-normal-mass.py (itself the shape-parameterized decision 270
script). The formulas follow 1.x MeshInstantiation.makeRegions, SoftBalloon.init, GasNetwork.init, Region.volume and
SoftBalloon.updateMasses/beginSubstep:

- content: every chamber holds its 1.x standard moles n_std = (p_atm + dp_std) V_std / RT (fill 1, air); dp_std is the
  membrane pressure T(lambda_std) * thicknessScale * l_std / A_std. Several ring-sector (tube) chambers get the 1.x
  thickness alignment to the largest one (decision 69); a single blob chamber keeps the asset lambda_std. Several blob
  chambers (1.x lambda re-derivation, decision 55) are not implemented and raise. Non-nozzle throats keep the asset
  lambda_std (their decision-74 thickness alignment does not change volume or content).
- geometry: region areas are measured on the chosen keyframe (default standard = 2.x normal); a region's volume is the
  1.x model at that area (blob: V_std ((A - A_defl)/(A_std - A_defl))^1.5, tube: pi/2 (A - A_defl)^2 / l_std), with
  A_defl = A_std / lambda_std^2 and the nozzle lambda_std re-derived by 1.x bisection. Throats hold no content.
- inertial mass = latex + content + Ca rho V (every region, 1.x updateMasses);
  weight mass = latex + content - rho V (1.x gravity on latex and content, buoyancy on every region volume).

Usage: calculate-normal-mass.py <shape> [--keyframe standard|deflated|max]
       calculate-normal-mass.py disc --radius R --count N   (regular N-gon blob chamber, asset lambda_std, no throat)
Writes <shape>-<keyframe>-mass.json (or disc-<R>-<N>-mass.json) next to itself, or to --out.
"""
import argparse
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[6]

# Defaults copied from PhysicsConstants, BalloonCalibration, LatexLaw, GasEnvironment and MeshInstantiation.
R = 8.314_462_618
T = 293.15
P = 101_325.0
M_AIR = 28.97e-3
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
LAMBDA_STD = (12.0 * 0.0254) / FLAT_BODY_WIDTH
LAMBDA_MAX = (16.0 * 0.0254) / FLAT_BODY_WIDTH
NOZZLE_THICKNESS_DEFAULT = 1.0
BLOB_COEFFICIENT = 4.0 / (3.0 * math.sqrt(math.pi))
T0 = LATEX_MASS / (LATEX_DENSITY * 2.0 * (
    math.pi / 4.0 * FLAT_BODY_LENGTH * FLAT_BODY_WIDTH + (FLAT_TOTAL_LENGTH - FLAT_BODY_LENGTH) * FLAT_NECK_WIDTH
))


def tension(lam):
    if lam <= 1.0:
        return 0.0
    x = (lam * lam - 1.0) / (LAMBDA_MAX * LAMBDA_MAX - 1.0)
    hardening = 1.0 if x <= 0.0 else 1.0 / (1.0 - min(x, 0.999) ** HARDEN_EXPONENT)
    return 2.0 * T0 * (C1 + C2 * lam * lam) * (1.0 - lam ** -6.0) * hardening


def lambda_at_standard_pressure(dp, area_std, membrane_std, thickness):
    """1.x Region.lambdaAtStandardPressure: T(lambda) * thickness = dp * A_std / l_std by 48 bisection steps."""
    target = dp * area_std / (membrane_std * thickness)
    lo, hi = 1.0, LAMBDA_MAX * 0.98
    if tension(hi) <= target:
        return hi
    for _ in range(48):
        mid = 0.5 * (lo + hi)
        if tension(mid) < target:
            lo = mid
        else:
            hi = mid
    return 0.5 * (lo + hi)


def polygon_area(points, ids):
    return 0.5 * sum(
        points[i][0] * points[ids[(k + 1) % len(ids)]][1] - points[i][1] * points[ids[(k + 1) % len(ids)]][0]
        for k, i in enumerate(ids)
    )


def membrane_length(points, ids, contour_edges):
    """Sum of the region's own contour (membrane) edges; closing chords between region vertices are not membrane."""
    return sum(
        math.dist(points[i], points[j])
        for k, i in enumerate(ids)
        for j in [ids[(k + 1) % len(ids)]]
        if frozenset((i, j)) in contour_edges
    )


def build(asset_points, standard_points, loops, chambers, throats):
    """Regions of the 1.x standard construction; geometry of `asset_points` (the chosen keyframe)."""
    contour_edges = set()
    for start, count in loops:
        ids = list(range(start, start + count))
        for k, i in enumerate(ids):
            contour_edges.add(frozenset((i, ids[(k + 1) % count])))
    regions = []
    for c in chambers:
        area_std = abs(polygon_area(standard_points, c["vertexIDs"]))
        regions.append({
            "name": c["name"], "throat": False, "tube": c["kind"] == "ringSector",
            "lambda_std": c["lambdaStd"], "thickness_scale": c.get("thicknessScale") or 1.0,
            "area_std": area_std, "membrane_std": membrane_length(standard_points, c["vertexIDs"], contour_edges),
            "area": abs(polygon_area(asset_points, c["vertexIDs"])), "vertexIDs": c["vertexIDs"],
        })
    blobs = [r for r in regions if not r["tube"]]
    if len(blobs) > 1:
        raise NotImplementedError("several blob chambers: 1.x lambda_std re-derivation (decision 55) is not implemented")
    tubes = [r for r in regions if r["tube"]]
    if len(tubes) > 1:
        ref = max(tubes, key=lambda r: r["area_std"])
        p_ref = tension(ref["lambda_std"]) * ref["thickness_scale"] * ref["membrane_std"] / ref["area_std"]
        for r in tubes:
            if r is not ref and r["thickness_scale"] == 1.0:
                unit = tension(r["lambda_std"]) * r["membrane_std"] / r["area_std"]
                if unit > 0.0 and p_ref > 0.0:
                    r["thickness_scale"] = p_ref / unit
    for r in regions:
        r["overpressure_std"] = tension(r["lambda_std"]) * r["thickness_scale"] * r["membrane_std"] / r["area_std"]
    for th in throats:
        if not th.get("isNozzle"):
            # Ears, feet and necks between chambers: 1.x keeps the asset lambda_std and only aligns the membrane
            # thickness to the reference chamber pressure (decision 74), which changes neither volume nor content.
            regions.append({
                "name": th["name"], "throat": True, "tube": False, "lambda_std": th["lambdaStd"],
                "area_std": abs(polygon_area(standard_points, th["vertexIDs"])),
                "membrane_std": membrane_length(standard_points, th["vertexIDs"], contour_edges),
                "area": abs(polygon_area(asset_points, th["vertexIDs"])), "vertexIDs": th["vertexIDs"],
            })
            continue
        chamber = next(r for r in regions if r["name"] == th["neighbors"][0])
        area_std = abs(polygon_area(standard_points, th["vertexIDs"]))
        membrane = membrane_length(standard_points, th["vertexIDs"], contour_edges)
        lam = lambda_at_standard_pressure(chamber["overpressure_std"], area_std, membrane,
                                          th.get("thicknessScale") or NOZZLE_THICKNESS_DEFAULT)
        regions.append({
            "name": th["name"], "throat": True, "tube": False,
            "lambda_std": lam if lam >= 1.0 else th["lambdaStd"], "area_std": area_std, "membrane_std": membrane,
            "area": abs(polygon_area(asset_points, th["vertexIDs"])), "vertexIDs": th["vertexIDs"],
        })
    for r in regions:
        deflated = r["area_std"] / (r["lambda_std"] ** 2)
        volume_std = BLOB_COEFFICIENT * r["area_std"] ** 1.5
        rise = max(r["area"] - deflated, 0.0)
        if r["tube"]:
            r["volume_std"] = math.pi / 2.0 * (r["area_std"] - deflated) ** 2 / r["membrane_std"]
            r["volume"] = math.pi / 2.0 * rise ** 2 / r["membrane_std"]
        else:
            r["volume_std"] = volume_std
            r["volume"] = volume_std * (rise / (r["area_std"] - deflated)) ** 1.5
        r["deflated_area"] = deflated
        r["moles"] = 0.0 if r["throat"] else (P + r["overpressure_std"]) * r["volume_std"] / (R * T)
    return regions


def summarize(regions, source, keyframe, net_area, triangle_area_sum):
    content = sum(r["moles"] * M_AIR for r in regions)
    volume = sum(r["volume"] for r in regions)
    added = CA * RHO_AIR * volume
    displaced = RHO_AIR * volume
    inertial = LATEX_MASS + content + added
    weight = LATEX_MASS + content - displaced
    return {
        "source": source,
        "keyframe": keyframe,
        "normal_net_area_m2": net_area,
        "normal_material_triangle_area_sum_m2": triangle_area_sum,
        "default_air_density_kg_m3": RHO_AIR,
        "ambient_pressure_pa": P,
        "temperature_k": T,
        "added_mass_coefficient": CA,
        "calibrated_latex_t0_m": T0,
        "latex_mass_kg": LATEX_MASS,
        "content_mass_kg": content,
        "ambient_added_mass_kg": added,
        "displaced_ambient_mass_kg": displaced,
        "region_volume_total_m3": volume,
        "inertial_mass_kg": inertial,
        "weight_mass_kg": weight,
        "weight_to_inertia_ratio": weight / inertial,
        "regions": [
            {k: v for k, v in r.items() if k != "vertexIDs"} | {
                "gas_mass_kg": r["moles"] * M_AIR,
                "ambient_added_mass_kg": CA * RHO_AIR * r["volume"],
                "displaced_ambient_mass_kg": RHO_AIR * r["volume"],
            }
            for r in regions
        ],
        "mass_allocation": "The prototype scales the normal-triangle-area latex shares to the inertial mass; gravity on each body is g * weight / inertia.",
    }


def asset_mass(shape, keyframe):
    path = ROOT / f"Resources/meshes/{shape}.balloonmesh"
    asset = json.loads(path.read_text())
    frame = [(p["x"], p["y"]) for p in asset["keyframes"][keyframe]]
    standard = [(p["x"], p["y"]) for p in asset["keyframes"]["standard"]]
    loops = [(loop["start"], loop["count"]) for loop in asset["loops"]]
    regions = build(frame, standard, loops, asset["chambers"], asset["throats"])
    net_area = sum(
        abs(polygon_area(standard, list(range(start, start + count)))) * (-1.0 if loop["kind"] == "hole" else 1.0)
        for (start, count), loop in zip(loops, asset["loops"])
    )
    material = list(standard)
    for weights in asset["interior"]["meanValueWeights"]:
        material.append((
            sum(standard[i][0] * w for i, w in zip(weights["indices"], weights["weights"])),
            sum(standard[i][1] * w for i, w in zip(weights["indices"], weights["weights"])),
        ))
    triangle_area_sum = sum(abs(polygon_area(material, list(t))) for t in asset["interior"]["triangles"])
    return summarize(regions, str(path.relative_to(ROOT)), keyframe, net_area, triangle_area_sum)


def disc_mass(radius, count):
    points = [(radius * math.cos(2.0 * math.pi * k / count), radius * math.sin(2.0 * math.pi * k / count)) for k in range(count)]
    chamber = {"name": "c0", "kind": "blob", "lambdaStd": LAMBDA_STD, "vertexIDs": list(range(count))}
    regions = build(points, points, [(0, count)], [chamber], [])
    area = abs(polygon_area(points, list(range(count))))
    result = summarize(regions, f"regular {count}-gon disc, circumradius {radius} m", "standard", area, area)
    result["disc_radius_m"] = radius
    result["disc_vertex_count"] = count
    result["lambda_std"] = LAMBDA_STD
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("shape")
    parser.add_argument("--keyframe", default="standard", choices=["standard", "deflated", "max"])
    parser.add_argument("--radius", type=float)
    parser.add_argument("--count", type=int)
    parser.add_argument("--out")
    args = parser.parse_args()
    if args.shape == "disc":
        result = disc_mass(args.radius, args.count)
        out = Path(__file__).with_name(f"disc-{args.radius:g}-{args.count}-mass.json")
    else:
        result = asset_mass(args.shape, args.keyframe)
        out = Path(__file__).with_name(f"{args.shape}-{args.keyframe}-mass.json")
    out = Path(args.out) if args.out else out
    out.write_text(json.dumps(result, indent=2, sort_keys=True) + "\n")
    print(json.dumps({k: result[k] for k in ("source", "keyframe", "inertial_mass_kg", "weight_mass_kg", "weight_to_inertia_ratio")}))


if __name__ == "__main__":
    main()
