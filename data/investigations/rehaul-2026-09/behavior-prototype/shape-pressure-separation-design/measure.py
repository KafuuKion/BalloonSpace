"""Measure saved material cuts on original and area-normalized keyframes."""

import json
import math
from pathlib import Path


ROOT = Path(__file__).resolve().parents[5]
DOMAIN_DIR = ROOT / "data/investigations/rehaul-2026-09/behavior-prototype/candidate-pressure-neck-2026-09-23"
HERE = Path(__file__).resolve().parent
SECTION_NAMES = ("root", "q25", "q50", "q75", "shoulder", "knot", "lip")


def area(points, loops):
    result = 0.0
    for loop in loops:
        ids = range(loop["start"], loop["start"] + loop["count"])
        ids = list(ids)
        signed = 0.5 * sum(
            points[i][0] * points[j][1] - points[i][1] * points[j][0]
            for i, j in zip(ids, ids[1:] + ids[:1])
        )
        result += abs(signed) * (1 if loop["kind"] == "outer" else -1)
    return result


def point(p):
    return (p["x"], p["y"])


def cut(spec, points):
    a, b = spec["edge"]
    wa, wb = spec["weights"]
    return (wa * points[a][0] + wb * points[b][0], wa * points[a][1] + wb * points[b][1])


def distance(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def metrics(points, domain):
    widths = {}
    midpoints = {}
    for name in SECTION_NAMES:
        section = domain["sections"][name]
        left = cut(section["left"], points)
        right = cut(section["right"], points)
        widths[name] = distance(left, right) * 1000
        midpoints[name] = ((left[0] + right[0]) / 2, (left[1] + right[1]) / 2)
    chain = ("root", "q25", "q50", "q75", "shoulder")
    upper_length = sum(distance(midpoints[a], midpoints[b]) for a, b in zip(chain, chain[1:])) * 1000
    return {"upperNeckLengthMm": upper_length, "widthsMm": widths}


def measure(shape):
    asset = json.loads((ROOT / f"Resources/meshes/{shape}.balloonmesh").read_text())
    domain = json.loads((DOMAIN_DIR / f"domain-{shape}.json").read_text())
    normal = [point(p) for p in asset["keyframes"]["standard"]]
    maximum = [point(p) for p in asset["keyframes"]["max"]]
    normal_area = area(normal, asset["loops"])
    max_area = area(maximum, asset["loops"])
    scale = math.sqrt(normal_area / max_area)
    root = domain["sections"]["root"]
    left = cut(root["left"], normal)
    right = cut(root["right"], normal)
    center = ((left[0] + right[0]) / 2, (left[1] + right[1]) / 2)
    scaled = [(center[0] + scale * (p[0] - center[0]), center[1] + scale * (p[1] - center[1])) for p in maximum]
    scaled_area = area(scaled, asset["loops"])
    assert math.isclose(scaled_area, normal_area, rel_tol=1e-12)
    result = {
        "sourceAsset": f"Resources/meshes/{shape}.balloonmesh",
        "materialCuts": f"{DOMAIN_DIR.relative_to(ROOT)}/domain-{shape}.json",
        "centerNormalRootMidpointMeters": center,
        "normalNetAreaSquareMeters": normal_area,
        "rawMaxNetAreaSquareMeters": max_area,
        "scaleMaxToNormalArea": scale,
        "scaledMaxNetAreaSquareMeters": scaled_area,
        "normal": metrics(normal, domain),
        "rawMax": metrics(maximum, domain),
        "areaNormalizedMax": metrics(scaled, domain),
    }
    for key in ("upperNeckLengthMm",):
        assert math.isclose(result["areaNormalizedMax"][key], result["rawMax"][key] * scale, rel_tol=1e-12)
    return result


if __name__ == "__main__":
    output = {shape: measure(shape) for shape in ("round", "treble")}
    (HERE / "measurements.json").write_text(json.dumps(output, indent=2) + "\n")
    for shape, item in output.items():
        print(shape, "scale", item["scaleMaxToNormalArea"])
        for key in ("normal", "rawMax", "areaNormalizedMax"):
            m = item[key]
            print(key, "L/root/knot/lip mm", *[round(x, 6) for x in (m["upperNeckLengthMm"], *(m["widthsMm"][n] for n in ("root", "knot", "lip")))])
