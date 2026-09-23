#!/usr/bin/env python3
"""Analytic and RK4 equivalent-annulus diagnostic for existing normal/max assets."""
import json
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[5]


def loop_area(points, loop):
    ring = points[loop["start"]:loop["start"] + loop["count"]]
    return abs(sum(
        ring[i]["x"] * ring[(i + 1) % len(ring)]["y"]
        - ring[(i + 1) % len(ring)]["x"] * ring[i]["y"]
        for i in range(len(ring))
    ) / 2)


def remaining_growth_to_closure(q):
    return -q * math.log(q) / (1 - q) - math.log1p(-q)


def radius_rates(outer, inner):
    c = (outer**2 - inner**2) / (4 * math.log(outer / inner))
    return outer / 2 - c / outer, inner / 2 - c / inner


def rk4_radii(outer, inner, h):
    k1 = radius_rates(outer, inner)
    k2 = radius_rates(outer + h * k1[0] / 2, inner + h * k1[1] / 2)
    k3 = radius_rates(outer + h * k2[0] / 2, inner + h * k2[1] / 2)
    k4 = radius_rates(outer + h * k3[0], inner + h * k3[1])
    return (outer + h * (k1[0] + 2 * k2[0] + 2 * k3[0] + k4[0]) / 6,
            inner + h * (k1[1] + 2 * k2[1] + 2 * k3[1] + k4[1]) / 6)


def equivalent_annulus(shape):
    asset = json.loads((ROOT / f"Resources/meshes/{shape}.balloonmesh").read_text())
    assert [loop["kind"] for loop in asset["loops"]] == ["outer", "hole"]
    normal_outer, normal_hole = [loop_area(asset["keyframes"]["standard"], loop) for loop in asset["loops"]]
    max_outer, max_hole = [loop_area(asset["keyframes"]["max"], loop) for loop in asset["loops"]]
    normal_net = normal_outer - normal_hole
    max_net = max_outer - max_hole
    radius_outer = math.sqrt(normal_outer / math.pi)
    radius_inner = math.sqrt(normal_hole / math.pi)
    q0 = normal_hole / normal_outer
    c0 = (radius_outer**2 - radius_inner**2) / (4 * math.log(radius_outer / radius_inner))
    outer_speed, inner_speed = radius_rates(radius_outer, radius_inner)
    target_s = math.log(max_net / normal_net)
    analytic_close_s = remaining_growth_to_closure(q0)
    hole_to_material_q0 = normal_hole / normal_net
    alternate_close_s = ((hole_to_material_q0 + 1) * math.log1p(hole_to_material_q0)
                         - hole_to_material_q0 * math.log(hole_to_material_q0))
    assert abs(alternate_close_s - analytic_close_s) < 1e-12

    # RK4 integrates the stated R,a ODE directly, not the asset mesh.
    # The exact q=a^2/R^2 remaining-growth formula locates the singular event without stepping through a=0.
    base_h = target_s / 5000
    s, outer, inner, q, steps = 0.0, radius_outer, radius_inner, q0, 0
    maximum_area_law_relative_error = 0.0
    samples = [{"s": s, "q": q, "outerRadiusMeters": radius_outer, "innerRadiusMeters": radius_inner}]
    marks = [0.25 * analytic_close_s, 0.5 * analytic_close_s, 0.75 * analytic_close_s, 0.9 * analytic_close_s]
    while s < target_s and remaining_growth_to_closure(q) > 1e-8:
        h = min(base_h, 0.2 * remaining_growth_to_closure(q), target_s - s)
        next_outer, next_inner = rk4_radii(outer, inner, h)
        next_q = (next_inner / next_outer)**2
        assert 0 < next_inner < inner and next_outer > outer and 0 < next_q < q
        s += h
        outer, inner = next_outer, next_inner
        q = next_q
        steps += 1
        area_ratio = math.pi * (outer**2 - inner**2) / (normal_net * math.exp(s))
        maximum_area_law_relative_error = max(maximum_area_law_relative_error, abs(area_ratio - 1))
        if marks and s >= marks[0]:
            samples.append({"s": s, "q": q, "outerRadiusMeters": outer, "innerRadiusMeters": inner})
            marks.pop(0)
    numeric_close_s = s + remaining_growth_to_closure(q)
    assert abs(numeric_close_s - analytic_close_s) < 1e-8
    assert analytic_close_s < target_s
    return {
        "shape": shape,
        "assetPath": f"Resources/meshes/{shape}.balloonmesh",
        "model": "equal-area circular annulus made from the raw standard outer and hole loop areas; this is not the original polygon or nozzle geometry",
        "normalOuterAreaSquareMeters": normal_outer,
        "normalHoleAreaSquareMeters": normal_hole,
        "normalNetAreaSquareMeters": normal_net,
        "rawMaxOuterAreaSquareMeters": max_outer,
        "rawMaxHoleAreaSquareMeters": max_hole,
        "rawMaxNetAreaSquareMeters": max_net,
        "equivalentOuterRadiusMeters": radius_outer,
        "equivalentInnerRadiusMeters": radius_inner,
        "initialHoleToOuterAreaRatioQ": q0,
        "initialHoleToMaterialAreaRatioQ": hole_to_material_q0,
        "initialC": c0,
        "initialOuterRadiusDerivativeMetersPerS": outer_speed,
        "initialInnerRadiusDerivativeMetersPerS": inner_speed,
        "targetNetAreaRatio": max_net / normal_net,
        "targetS": target_s,
        "analyticHoleClosureS": analytic_close_s,
        "alternateAnalyticHoleClosureS": alternate_close_s,
        "rk4HoleClosureS": numeric_close_s,
        "rk4ClosureAbsoluteDifference": abs(numeric_close_s - analytic_close_s),
        "closureFractionOfTargetS": analytic_close_s / target_s,
        "netAreaRatioAtHoleClosure": math.exp(analytic_close_s),
        "netAreaAtHoleClosureSquareMeters": normal_net * math.exp(analytic_close_s),
        "rawAssetHoleAreaChangeNormalToMaxSquareMeters": max_hole - normal_hole,
        "rk4StepsBeforeNearClosure": steps,
        "rk4LastQ": q,
        "rk4MaximumAreaLawRelativeError": maximum_area_law_relative_error,
        "rk4Samples": samples,
        "outcome": "hole-closes-before-asset-max-target; annulus boundary-value model becomes topologically singular",
    }


results = {
    "date": "2026-09-23",
    "sourceMainCommit": "f279595a99c611cf1d79fde4309cc6bd318db142",
    "equation": "-Delta(phi)=1; phi=0 on both circles; v=-grad(phi)",
    "analytic": "phi=-r^2/4+C log(r)+D, C=(R^2-a^2)/(4 log(R/a)), dR/ds=R/2-C/R, da/ds=a/2-C/a; q=a^2/R^2 obeys dq/ds=-(1-q)^2/log(1/q); S_close=-q log(q)/(1-q)-log(1-q). Equivalently Q=a^2/(R^2-a^2), Q'=-1/log(1+1/Q), S_close=(Q+1)log(Q+1)-Q log(Q)",
    "cases": [equivalent_annulus(shape) for shape in ("treble", "donut")],
}
(HERE / "equivalent-annuli.json").write_text(json.dumps(results, indent=2) + "\n")
for case in results["cases"]:
    print(case["shape"], "targetS", case["targetS"], "closureS", case["analyticHoleClosureS"], "numericS", case["rk4HoleClosureS"], "closure/target", case["closureFractionOfTargetS"])
