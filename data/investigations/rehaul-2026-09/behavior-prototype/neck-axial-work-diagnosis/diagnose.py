"""Static f120 virtual work from the saved pressure-neck states."""

import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "data/investigations/rehaul-2026-09/behavior-prototype/candidate-pressure-neck-2026-09-23"
HERE = Path(__file__).resolve().parent
AREA_COMPLIANCE = 5e-5
MEMBRANE_EA = 20.0
NECK_EA = 6.0
KNOT_EA = 100.0
CONTACT_H = 1e-5
SECTION_ORDER = ("root", "q25", "q50", "q75", "shoulder")


def add(a, b): return (a[0] + b[0], a[1] + b[1])
def sub(a, b): return (a[0] - b[0], a[1] - b[1])
def mul(a, t): return (a[0] * t, a[1] * t)
def dot(a, b): return a[0] * b[0] + a[1] * b[1]
def cross(a, b): return a[0] * b[1] - a[1] * b[0]
def length(a): return math.hypot(*a)
def unit(a): return mul(a, 1.0 / length(a))


def cut(section, positions):
    return add(mul(positions[section["edge"][0]], section["weights"][0]), mul(positions[section["edge"][1]], section["weights"][1]))


def sections(domain, positions, motion):
    mids, moving_mids, widths, width_derivatives = {}, {}, {}, {}
    for name, section in domain["sections"].items():
        left = cut(section["left"], positions)
        right = cut(section["right"], positions)
        dleft = cut(section["left"], motion)
        dright = cut(section["right"], motion)
        across = sub(right, left)
        dacross = sub(dright, dleft)
        mids[name] = mul(add(left, right), 0.5)
        moving_mids[name] = mul(add(dleft, dright), 0.5)
        widths[name] = length(across)
        width_derivatives[name] = dot(across, dacross) / widths[name]
    polyline = [mids[name] for name in SECTION_ORDER]
    moving_polyline = [moving_mids[name] for name in SECTION_ORDER]
    neck_length = sum(length(sub(b, a)) for a, b in zip(polyline, polyline[1:]))
    length_derivative = sum(dot(unit(sub(b, a)), sub(db, da)) for a, b, da, db in zip(polyline, polyline[1:], moving_polyline, moving_polyline[1:]))
    return neck_length, length_derivative, widths, width_derivatives


def material_normal(mesh):
    boundary = [(p["x"], p["y"]) for p in mesh["keyframes"]["standard"]]
    interiors = [
        (sum(boundary[i][0] * w for i, w in zip(entry["indices"], entry["weights"])),
         sum(boundary[i][1] * w for i, w in zip(entry["indices"], entry["weights"])))
        for entry in mesh["interior"]["meanValueWeights"]
    ]
    return boundary + interiors


def ring_area(positions, ring):
    ids = list(range(ring["start"], ring["start"] + ring["count"]))
    return 0.5 * sum(cross(positions[a], positions[b]) for a, b in zip(ids, ids[1:] + ids[:1]))


def net_area_and_derivative(mesh, normal, positions, motion):
    area = derivative = 0.0
    for ring in mesh["loops"]:
        normal_sign = 1.0 if ring_area(normal, ring) > 0 else -1.0
        role_sign = 1.0 if ring["kind"] == "outer" else -1.0
        factor = normal_sign * role_sign
        ids = list(range(ring["start"], ring["start"] + ring["count"]))
        area += factor * ring_area(positions, ring)
        derivative += factor * 0.5 * sum(
            cross(motion[a], positions[b]) + cross(positions[a], motion[b])
            for a, b in zip(ids, ids[1:] + ids[:1])
        )
    return area, derivative


def energy_and_directional(mesh, domain, normal, positions, motion, goal, candidate):
    area, darea = net_area_and_derivative(mesh, normal, positions, motion)
    components = {"pressure": {"energyJ": 0.5 * (area - goal) ** 2 / AREA_COMPLIANCE, "derivativeN": (area - goal) * darea / AREA_COMPLIANCE}}
    normal_area, _ = net_area_and_derivative(mesh, normal, normal, [(0.0, 0.0)] * len(normal))
    base_mu = MEMBRANE_EA / math.sqrt(normal_area)
    nozzle = set(mesh["nozzle"]["vertices"])
    edges = []
    for ring in mesh["loops"]:
        for offset in range(ring["count"]):
            i = ring["start"] + offset
            j = ring["start"] + (offset + 1) % ring["count"]
            edges.append((i, j, "neck" if i in nozzle and j in nozzle else "membrane"))
    knot = mesh["nozzle"]["knot"]
    edges.append((knot[0], knot[1], "knot"))
    for i, j, region in edges:
        reference_length = length(sub(normal[i], normal[j]))
        delta = sub(positions[i], positions[j])
        current_length = length(delta)
        residual = current_length - reference_length
        if region != "knot" and residual <= 0.0:
            continue
        q = (domain["materialVertexQ"][i] + domain["materialVertexQ"][j]) * 0.5 if region == "membrane" else 0.0
        ea = {"membrane": MEMBRANE_EA, "neck": NECK_EA, "knot": KNOT_EA}[region]
        if candidate and region == "membrane": ea *= 1.0 - 0.7 * q
        group = "edge_soft_domain" if region == "membrane" and q > 0 else "edge_other_" + region
        item = components.setdefault(group, {"energyJ": 0.0, "derivativeN": 0.0})
        coefficient = ea / reference_length
        item["energyJ"] += 0.5 * coefficient * residual * residual
        item["derivativeN"] += coefficient * residual * dot(delta, sub(motion[i], motion[j])) / current_length
    for index, (i, j, k) in enumerate(mesh["interior"]["triangles"]):
        r1, r2 = sub(normal[j], normal[i]), sub(normal[k], normal[i])
        determinant = cross(r1, r2)
        inv00, inv01, inv10, inv11 = r2[1] / determinant, -r2[0] / determinant, -r1[1] / determinant, r1[0] / determinant
        e1, e2 = sub(positions[j], positions[i]), sub(positions[k], positions[i])
        de1, de2 = sub(motion[j], motion[i]), sub(motion[k], motion[i])
        f1, f2 = add(mul(e1, inv00), mul(e2, inv10)), add(mul(e1, inv01), mul(e2, inv11))
        df1, df2 = add(mul(de1, inv00), mul(de2, inv10)), add(mul(de1, inv01), mul(de2, inv11))
        jacobian = cross(f1, f2)
        if jacobian <= 0.0: raise ValueError(f"triangle {index} has J={jacobian}")
        dj = cross(df1, f2) + cross(f1, df2)
        shear1, shear2 = f1[0] - f2[1], f2[0] + f1[1]
        dshear1, dshear2 = df1[0] - df2[1], df2[0] + df1[1]
        q = domain["triangleQ"][index]
        mu = base_mu * (1.0 - 0.7 * q) if candidate else base_mu
        coefficient = mu * 0.5 * abs(determinant)
        group = "triangle_soft_domain" if q > 0 else "triangle_other"
        item = components.setdefault(group, {"energyJ": 0.0, "derivativeN": 0.0})
        item["energyJ"] += coefficient * (0.5 * (shear1 * shear1 + shear2 * shear2) + jacobian - 1.0 - math.log(jacobian))
        item["derivativeN"] += coefficient * (shear1 * dshear1 + shear2 * dshear2 + (1.0 - 1.0 / jacobian) * dj)
    return components, area


def contact_distance(mesh, positions):
    rings = [list(range(ring["start"], ring["start"] + ring["count"])) for ring in mesh["loops"]]
    edges = [(a, b) for ids in rings for a, b in zip(ids, ids[1:] + ids[:1])]
    minimum = math.inf
    active = 0
    for ids in rings:
        for q in ids:
            for a, b in edges:
                if q == a or q == b: continue
                edge = sub(positions[b], positions[a])
                t = max(0.0, min(1.0, dot(sub(positions[q], positions[a]), edge) / dot(edge, edge)))
                distance = length(sub(positions[q], add(positions[a], mul(edge, t))))
                minimum = min(minimum, distance)
                if distance < CONTACT_H: active += 1
    return minimum, active


def hold_summary(frames):
    result = {}
    window = frames[91:121]
    assert all(frame["phase"] == "max-hold" and frame["strictCrossings"] == 0 and frame["invertedTriangles"] == 0 for frame in window)
    for name, getter in [
        ("neck_length_m", lambda frame: frame["neckLengthsMeters"]["shoulder"]),
        ("pressure_N_per_m", lambda frame: frame["pressureNewtonsPerMeter"]),
        *[(f"{section}_width_m", lambda frame, section=section: frame["sectionWidthsMeters"][section]) for section in ("root", "q25", "q50", "q75", "shoulder", "knot", "lip")],
    ]:
        values = [getter(frame) for frame in window]
        result[name] = {"f60": getter(frames[60]), "f91": values[0], "f120": values[-1], "f91_to_f120_change": values[-1] - values[0], "f91_to_f120_range": [min(values), max(values)]}
    return result


def diagnose(shape, variant):
    mesh = json.loads((ROOT / f"Resources/meshes/{shape}.balloonmesh").read_text())
    domain = json.loads((SOURCE / f"domain-{shape}.json").read_text())
    run = json.loads((SOURCE / f"{shape}-full-{variant}.json").read_text())
    frames = run["frames"]
    assert len(frames) == 241 and frames[120]["phase"] == "max-hold"
    frame = frames[120]
    positions = [tuple(point) for point in frame["positionsMeters"]]
    normal = material_normal(mesh)
    assert len(positions) == len(normal) == len(domain["materialVertexQ"])
    zero = [(0.0, 0.0)] * len(positions)
    root_mid = cut(domain["sections"]["root"]["left"], positions)
    root_mid = mul(add(root_mid, cut(domain["sections"]["root"]["right"], positions)), 0.5)
    shoulder_mid = mul(add(cut(domain["sections"]["shoulder"]["left"], positions), cut(domain["sections"]["shoulder"]["right"], positions)), 0.5)
    outward = unit(sub(root_mid, shoulder_mid))
    inward = tuple(domain["inwardAxis"])
    origin = tuple(domain["rootMidpointMeters"])
    motion = []
    nozzle = set(mesh["nozzle"]["vertices"])
    for index, point in enumerate(normal):
        s = dot(sub(point, origin), inward)
        weight = 1.0 if index in nozzle else (max(0.0, 1.0 - s / domain["shoulderSMeters"]) if domain["materialVertexQ"][index] > 0 else 0.0)
        motion.append(mul(outward, weight))
    neck_length, dlength, widths, dwidths = sections(domain, positions, motion)
    assert dlength > 0.0
    assert abs(neck_length - frame["neckLengthsMeters"]["shoulder"]) < 1e-12
    components, area = energy_and_directional(mesh, domain, normal, positions, motion, frame["goalAreaSquareMeters"], variant == "candidate")
    assert abs(area - frame["actualAreaSquareMeters"]) < 1e-10
    distance, active = contact_distance(mesh, positions)
    if active: raise ValueError(f"{shape}-{variant}: {active} active contact point-edge pairs")
    finite_difference = []
    for epsilon in (1e-6, 5e-7):
        checks = {}
        for sign in (-1, 1):
            shifted = [add(point, mul(direction, sign * epsilon)) for point, direction in zip(positions, motion)]
            minimum, active_shifted = contact_distance(mesh, shifted)
            if active_shifted: raise ValueError(f"{shape}-{variant}: perturbed active contact at {epsilon}")
            energy, _ = energy_and_directional(mesh, domain, normal, shifted, zero, frame["goalAreaSquareMeters"], variant == "candidate")
            shifted_length = sections(domain, shifted, zero)[0]
            checks[sign] = {"energy": energy, "length": shifted_length, "minimumPointEdgeDistanceMeters": minimum}
        slopes = {name: (checks[1]["energy"][name]["energyJ"] - checks[-1]["energy"][name]["energyJ"]) / (2 * epsilon) for name in components}
        length_slope = (checks[1]["length"] - checks[-1]["length"]) / (2 * epsilon)
        assert abs(length_slope - dlength) < 1e-8
        assert all(abs(slope - components[name]["derivativeN"]) < 1e-7 for name, slope in slopes.items())
        finite_difference.append({"epsilonMeters": epsilon, "lengthSlope": length_slope, "componentSlopesN": slopes, "minimumPointEdgeDistanceMeters": min(checks[-1]["minimumPointEdgeDistanceMeters"], checks[1]["minimumPointEdgeDistanceMeters"])})
    return {"shape": shape, "variant": variant, "sourceCommit": "d4f684a553faeac702faded0a69072b0cbbd525d", "hold": hold_summary(frames), "f120": {
        "neckLengthMeters": neck_length, "dLengthPerEpsilon": dlength, "virtualAxisOutward": outward,
        "widthMeters": widths, "dWidthPerEpsilon": dwidths,
        "components": components, "dEnergyPerLengthN": {name: value["derivativeN"] / dlength for name, value in components.items()},
        "totalDerivativeN": sum(value["derivativeN"] for value in components.values()),
        "totalDEnergyPerLengthN": sum(value["derivativeN"] for value in components.values()) / dlength,
        "minimumNonincidentPointEdgeDistanceMeters": distance, "activeContactPairs": active,
        "finiteDifference": finite_difference,
    }}


if __name__ == "__main__":
    result = {f"{shape}-{variant}": diagnose(shape, variant) for shape in ("round", "treble") for variant in ("baseline", "candidate")}
    (HERE / "diagnosis.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    for key, value in result.items():
        f = value["f120"]
        print(key, "dL/dε", f["dLengthPerEpsilon"], "dE/dL", f["dEnergyPerLengthN"], "contact", f["activeContactPairs"])
