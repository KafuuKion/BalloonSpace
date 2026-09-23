#!/usr/bin/env python3
"""Construct one connected normal-state shoulder domain for round and treble."""
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[5]
HERE = Path(__file__).resolve().parent


def xy(point):
    return (point["x"], point["y"])


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1]


def sub(a, b):
    return (a[0] - b[0], a[1] - b[1])


def lerp(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def polygon_area(points):
    return abs(sum(p[0] * q[1] - p[1] * q[0] for p, q in zip(points, points[1:] + points[:1]))) / 2


def on_segment(p, a, b):
    ab = sub(b, a)
    ap = sub(p, a)
    cross = ab[0] * ap[1] - ab[1] * ap[0]
    t = dot(ap, ab) / max(dot(ab, ab), 1e-30)
    return abs(cross) <= 1e-12 and -1e-10 <= t <= 1 + 1e-10


def in_polygon(p, polygon):
    inside = False
    for a, b in zip(polygon, polygon[1:] + polygon[:1]):
        if on_segment(p, a, b):
            return True
        if (a[1] > p[1]) != (b[1] > p[1]):
            x = a[0] + (p[1] - a[1]) * (b[0] - a[0]) / (b[1] - a[1])
            if x > p[0]:
                inside = not inside
    return inside


def build(shape):
    mesh = json.loads((ROOT / f"Resources/meshes/{shape}.balloonmesh").read_text())
    outer = next(loop for loop in mesh["loops"] if loop["kind"] == "outer")
    assert outer["start"] == 0
    n = outer["count"]
    root = next(throat for throat in mesh["throats"] if throat["isNozzle"] and throat["name"] == mesh["nozzle"]["regionName"])["vertexIDs"]
    root_left, root_right = root[0], root[-1]
    knot, lip = mesh["nozzle"]["knot"], mesh["nozzle"]["lips"]
    boundary = [xy(p) for p in mesh["keyframes"]["standard"]]
    material = boundary + [tuple(sum(boundary[i][axis] * weight for i, weight in zip(item["indices"], item["weights"])) for axis in (0, 1)) for item in mesh["interior"]["meanValueWeights"]]
    axis_raw = xy(mesh["nozzle"]["axis"])
    axis_length = math.hypot(*axis_raw)
    inward = (-axis_raw[0] / axis_length, -axis_raw[1] / axis_length)
    across = (-inward[1], inward[0])
    origin = lerp(boundary[root_left], boundary[root_right], 0.5)
    def s(point): return dot(sub(point, origin), inward)
    def t(point): return dot(sub(point, origin), across)
    left_arc = list(range(root_left, root_right, -1))
    right_arc = list(range(root_right, root_left))
    left_arc = [i for i in left_arc if i < n]
    right_arc = [i for i in right_arc if i < n]
    target_width = 2 * math.dist(boundary[root_left], boundary[root_right])
    i = j = 0
    level = max(s(boundary[left_arc[0]]), s(boundary[right_arc[0]]))
    def section(arc, idx, level):
        a, b = arc[idx], arc[idx + 1]
        sa, sb = s(boundary[a]), s(boundary[b])
        if sb <= sa + 1e-12:
            raise ValueError(f"{shape}: inward arc not monotone before shoulder at {a}->{b}")
        w = (level - sa) / (sb - sa)
        if not -1e-10 <= w <= 1 + 1e-10:
            raise ValueError(f"{shape}: section outside connected segment {a}->{b}, s={level}")
        return {"edge": [a, b], "weights": [1 - w, w], "pointMeters": list(lerp(boundary[a], boundary[b], w)), "sMeters": level}
    shoulder_s = None
    while i + 1 < len(left_arc) and j + 1 < len(right_arc):
        ceiling = min(s(boundary[left_arc[i + 1]]), s(boundary[right_arc[j + 1]]))
        if ceiling <= level + 1e-12:
            raise ValueError(f"{shape}: no positive common shoulder interval")
        def width(level):
            l = section(left_arc, i, level)["pointMeters"]
            r = section(right_arc, j, level)["pointMeters"]
            return abs(t(l) - t(r))
        w0, w1 = width(level), width(ceiling)
        if w0 < target_width <= w1:
            shoulder_s = level + (ceiling - level) * (target_width - w0) / (w1 - w0)
            break
        if w0 >= target_width:
            raise ValueError(f"{shape}: root width threshold already met at first common section")
        if ceiling == s(boundary[left_arc[i + 1]]): i += 1
        if ceiling == s(boundary[right_arc[j + 1]]): j += 1
        level = ceiling
    if shoulder_s is None:
        raise ValueError(f"{shape}: connected arcs did not reach twice root width")
    def cut(arc, level):
        for idx in range(len(arc) - 1):
            sa, sb = s(boundary[arc[idx]]), s(boundary[arc[idx + 1]])
            if sa - 1e-12 <= level <= sb + 1e-12:
                return section(arc, idx, level)
        raise ValueError(f"{shape}: no cut for s={level}")
    left_shoulder, right_shoulder = cut(left_arc, shoulder_s), cut(right_arc, shoulder_s)
    def poly_side(arc, endpoint):
        points = [boundary[arc[0]]]
        for vertex in arc[1:]:
            if s(boundary[vertex]) >= shoulder_s:
                break
            points.append(boundary[vertex])
        points.append(tuple(endpoint["pointMeters"]))
        return points
    left_points = poly_side(left_arc, left_shoulder)
    right_points = poly_side(right_arc, right_shoulder)
    polygon = left_points + list(reversed(right_points))
    if polygon_area(polygon) <= 1e-12:
        raise ValueError(f"{shape}: shoulder polygon empty")
    q = []
    for index, point in enumerate(material):
        if index in root[:1] + root[-1:]:
            value = 1.0
        elif index in knot + lip or not in_polygon(point, polygon):
            value = 0.0
        else:
            u = max(0.0, min(1.0, s(point) / shoulder_s))
            value = 1.0 - u * u * (3 - 2 * u)
        q.append(value)
    if not all(0 <= v <= 1 for v in q):
        raise ValueError(f"{shape}: q out of range")
    triangles = mesh["interior"]["triangles"]
    protected = set(knot + lip)
    triangle_q = [0.0 if any(v in protected for v in tri) else sum(q[v] for v in tri) / 3 for tri in triangles]
    touched_triangles = [index for index, v in enumerate(triangle_q) if v > 1e-12]
    edges = []
    for loop in mesh["loops"]:
        for offset in range(loop["count"]):
            a = loop["start"] + offset
            b = loop["start"] + (offset + 1) % loop["count"]
            neck = a in mesh["nozzle"]["vertices"] and b in mesh["nozzle"]["vertices"]
            edges.append({"edge": [a, b], "region": "neck" if neck else "membrane", "q": 0 if neck else (q[a] + q[b]) / 2})
    touched_edges = [index for index, edge in enumerate(edges) if edge["q"] > 1e-12]
    if not touched_triangles or not touched_edges:
        raise ValueError(f"{shape}: empty softened triangle or membrane-edge set")
    if any(any(v in protected for v in triangles[index]) for index in touched_triangles):
        raise ValueError(f"{shape}: knot/lip triangle softened")
    if any(not any(q[v] > 0 for v in triangles[index]) for index in touched_triangles):
        raise ValueError(f"{shape}: softened triangle outside q adjacency")
    area = sum((1 if loop["kind"] == "outer" else -1) * polygon_area([boundary[loop["start"] + k] for k in range(loop["count"])]) for loop in mesh["loops"])
    body_mu = 20.0 / math.sqrt(area)
    tri0q = triangle_q[0]
    tri0_candidate_mu = body_mu * (1 - 0.7 * tri0q)
    sections = {name: {"left": cut(left_arc, shoulder_s * fraction), "right": cut(right_arc, shoulder_s * fraction)} for name, fraction in [("q25", 0.25), ("q50", 0.5), ("q75", 0.75), ("shoulder", 1.0)]}
    sections["root"] = {"left": {"edge": [root_left, root_left], "weights": [1, 0], "pointMeters": list(boundary[root_left]), "sMeters": s(boundary[root_left])}, "right": {"edge": [root_right, root_right], "weights": [1, 0], "pointMeters": list(boundary[root_right]), "sMeters": s(boundary[root_right])}}
    sections["knot"] = {"left": {"edge": [knot[0], knot[0]], "weights": [1, 0], "pointMeters": list(boundary[knot[0]]), "sMeters": s(boundary[knot[0]])}, "right": {"edge": [knot[1], knot[1]], "weights": [1, 0], "pointMeters": list(boundary[knot[1]]), "sMeters": s(boundary[knot[1]])}}
    sections["lip"] = {"left": {"edge": [lip[0], lip[0]], "weights": [1, 0], "pointMeters": list(boundary[lip[0]]), "sMeters": s(boundary[lip[0]])}, "right": {"edge": [lip[1], lip[1]], "weights": [1, 0], "pointMeters": list(boundary[lip[1]]), "sMeters": s(boundary[lip[1]])}}
    return {"shape": shape, "asset": f"Resources/meshes/{shape}.balloonmesh", "rootPair": [root_left, root_right], "knotPair": knot, "lipPair": lip, "rootWidthMeters": target_width / 2, "shoulderWidthMeters": abs(t(left_shoulder["pointMeters"]) - t(right_shoulder["pointMeters"])), "shoulderSMeters": shoulder_s, "inwardAxis": inward, "rootMidpointMeters": origin, "leftArc": left_arc[:left_arc.index(left_shoulder["edge"][0]) + 2], "rightArc": right_arc[:right_arc.index(right_shoulder["edge"][0]) + 2], "polygonMeters": polygon, "sections": sections, "materialVertexQ": q, "triangleQ": triangle_q, "touchedTriangleIndices": touched_triangles, "touchedMembraneEdgeIndices": touched_edges, "triangle0": {"indices": triangles[0], "q": tri0q, "baselineMu": body_mu, "candidateMu": tri0_candidate_mu, "protectedByKnotLip": any(v in protected for v in triangles[0])}}


def main():
    for shape in ("round", "treble"):
        result = build(shape)
        (HERE / f"domain-{shape}.json").write_text(json.dumps(result, indent=2) + "\n")
        print(shape, "shoulder_mm", round(result["shoulderSMeters"] * 1000, 6), "width_mm", round(result["shoulderWidthMeters"] * 1000, 6), "triangles", len(result["touchedTriangleIndices"]), "edges", len(result["touchedMembraneEdgeIndices"]), "triangle0", result["triangle0"])


if __name__ == "__main__":
    main()
