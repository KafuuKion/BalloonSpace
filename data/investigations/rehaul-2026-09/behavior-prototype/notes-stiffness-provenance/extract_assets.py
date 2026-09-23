#!/usr/bin/env python3
"""Read seven committed balloonmesh blobs and summarize 2.x adapter inputs."""

import json
import math
import statistics
import subprocess

REVISION = "97f9d563790d4d943a9257b496f8cd54da1c6415"
SHAPES = ("round", "heart", "bunny", "donut", "treble", "notes", "rabbit-cookie")


def asset(shape):
    path = f"Resources/meshes/{shape}.balloonmesh"
    blob = subprocess.check_output(["git", "show", f"{REVISION}:{path}"])
    return json.loads(blob), path


def net_area(points, loops):
    total = 0.0
    for loop in loops:
        ids = range(loop["start"], loop["start"] + loop["count"])
        vertices = [points[i] for i in ids]
        twice_area = sum(
            a["x"] * b["y"] - a["y"] * b["x"]
            for a, b in zip(vertices, vertices[1:] + vertices[:1])
        )
        total += (1 if loop["kind"] == "outer" else -1) * abs(twice_area) / 2
    return total


def distance(a, b):
    return math.hypot(a["x"] - b["x"], a["y"] - b["y"])


rows = []
for shape in SHAPES:
    mesh, source = asset(shape)
    frames = mesh["keyframes"]
    areas = {name: net_area(frames[name], mesh["loops"]) for name in ("deflated", "standard", "max")}
    rest_lengths = mesh["unstretchedEdgeLength"]
    knot_a, knot_b = mesh["nozzle"]["knot"]
    effective_normal_edge_lengths = []
    for loop in mesh["loops"]:
        for local in range(loop["count"]):
            i = loop["start"] + local
            j = loop["start"] + (local + 1) % loop["count"]
            effective_normal_edge_lengths.append(distance(frames["standard"][i], frames["standard"][j]))
    material_normal = list(frames["standard"])
    for mapping in mesh["interior"]["meanValueWeights"]:
        material_normal.append({
            "x": sum(material_normal[i]["x"] * weight for i, weight in zip(mapping["indices"], mapping["weights"])),
            "y": sum(material_normal[i]["y"] * weight for i, weight in zip(mapping["indices"], mapping["weights"])),
        })
    normal_area_shares = [0.0] * len(material_normal)
    for triangle in mesh["interior"]["triangles"]:
        p, q, r = (material_normal[i] for i in triangle)
        area_share = abs((q["x"] - p["x"]) * (r["y"] - p["y"]) - (q["y"] - p["y"]) * (r["x"] - p["x"])) / 6
        for i in triangle:
            normal_area_shares[i] += area_share
    boundary_area_shares = normal_area_shares[:mesh["vertexCount"]]
    mu = 20.0 / math.sqrt(areas["standard"])
    rows.append({
        "shape": shape,
        "source": source,
        "boundaryVertices": mesh["vertexCount"],
        "interiorTriangles": len(mesh["interior"]["triangles"]),
        "normalNetAreaM2": areas["standard"],
        "deflatedToNormalArea": areas["deflated"] / areas["standard"],
        "maxToNormalArea": areas["max"] / areas["standard"],
        "shearModulusMu2DNPerM": mu,
        "assetRawRestEdgeLengthMinM": min(rest_lengths),
        "assetRawRestEdgeLengthMedianM": statistics.median(rest_lengths),
        "assetRawRestEdgeLengthMaxM": max(rest_lengths),
        "effectiveNormalEdgeRestLengthMinM": min(effective_normal_edge_lengths),
        "effectiveNormalEdgeRestLengthMedianM": statistics.median(effective_normal_edge_lengths),
        "effectiveNormalEdgeRestLengthMaxM": max(effective_normal_edge_lengths),
        "constructedDeflatedKnotRestLengthM": distance(frames["deflated"][knot_a], frames["deflated"][knot_b]),
        "effectiveNormalKnotRestLengthM": distance(frames["standard"][knot_a], frames["standard"][knot_b]),
        "boundaryNormalAreaShareMinM2": min(boundary_area_shares),
        "boundaryNormalAreaShareMedianM2": statistics.median(boundary_area_shares),
        "boundaryNormalAreaShareMaxM2": max(boundary_area_shares),
        **({
            "contactVertex34NormalAreaShareM2": normal_area_shares[34],
            "contactVertex34BarrierKappa": mu * normal_area_shares[34] / 1e-10,
        } if shape == "notes" else {}),
    })

print(json.dumps({"sourceRevision": REVISION, "rows": rows}, ensure_ascii=False, indent=2))
