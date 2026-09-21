#!/usr/bin/env python3
"""Offline geometry checks and treble failure SVG from persisted positions."""

import json
import math
from pathlib import Path


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[4]
FILL = 0.5 / 60.0


def material_positions(asset, key):
    boundary = asset["keyframes"][key]
    positions = list(boundary)
    for entry in asset["interior"]["meanValueWeights"]:
        positions.append({
            "x": sum(boundary[index]["x"] * weight for index, weight in zip(entry["indices"], entry["weights"])),
            "y": sum(boundary[index]["y"] * weight for index, weight in zip(entry["indices"], entry["weights"])),
        })
    return positions


def signed_area(positions, indices):
    return 0.5 * sum(
        positions[indices[i]]["x"] * positions[indices[(i + 1) % len(indices)]]["y"]
        - positions[indices[(i + 1) % len(indices)]]["x"] * positions[indices[i]]["y"]
        for i in range(len(indices))
    )


def boundary_edges(asset):
    edges = []
    for ring_index, loop in enumerate(asset["loops"]):
        indices = list(range(loop["start"], loop["start"] + loop["count"]))
        for local, first in enumerate(indices):
            edges.append({
                "a": first,
                "b": indices[(local + 1) % len(indices)],
                "ring": ring_index,
                "local": local,
                "ringCount": len(indices),
            })
    return edges


def orientation(a, b, c):
    return (b["x"] - a["x"]) * (c["y"] - a["y"]) - (b["y"] - a["y"]) * (c["x"] - a["x"])


def crossings(asset, positions, epsilon=1e-10):
    edges = boundary_edges(asset)
    result = []
    for first in range(len(edges)):
        lhs = edges[first]
        for second in range(first + 1, len(edges)):
            rhs = edges[second]
            if len({lhs["a"], lhs["b"], rhs["a"], rhs["b"]}) < 4:
                continue
            if lhs["ring"] == rhs["ring"]:
                separation = abs(lhs["local"] - rhs["local"])
                if separation in (1, lhs["ringCount"] - 1):
                    continue
            a, b = positions[lhs["a"]], positions[lhs["b"]]
            c, d = positions[rhs["a"]], positions[rhs["b"]]
            ab_c, ab_d = orientation(a, b, c), orientation(a, b, d)
            cd_a, cd_b = orientation(c, d, a), orientation(c, d, b)
            if abs(ab_c) <= epsilon or abs(ab_d) <= epsilon or abs(cd_a) <= epsilon or abs(cd_b) <= epsilon:
                continue
            if (ab_c > 0) != (ab_d > 0) and (cd_a > 0) != (cd_b > 0):
                result.append({"edgeA": [lhs["a"], lhs["b"]], "edgeB": [rhs["a"], rhs["b"]]})
    return result


def interpolate(first, second, fraction):
    return [
        {"x": a["x"] + (b["x"] - a["x"]) * fraction, "y": a["y"] + (b["y"] - a["y"]) * fraction}
        for a, b in zip(first, second)
    ]


def triangle_stats(asset, positions, normal):
    values = []
    for triangle in asset["interior"]["triangles"]:
        current = signed_area(positions, triangle)
        reference = signed_area(normal, triangle)
        values.append((current, current / reference))
    minimum_area = min(enumerate(values), key=lambda item: item[1][0])
    minimum_ratio = min(enumerate(values), key=lambda item: item[1][1])
    return {
        "nonpositiveCount": sum(value[0] <= 0 for value in values),
        "minimumSignedAreaSquareMeters": minimum_area[1][0],
        "minimumSignedAreaTriangle": minimum_area[0],
        "minimumDeterminantF": minimum_ratio[1][1],
        "minimumDeterminantTriangle": minimum_ratio[0],
    }


def render_svg(asset, initial, final, final_crossings, residual, destination):
    panels = [("真实deflated初始", initial, []), ("首个失败step返回态", final, final_crossings)]
    all_positions = initial[: asset["vertexCount"]] + final[: asset["vertexCount"]]
    min_x = min(point["x"] for point in all_positions)
    max_x = max(point["x"] for point in all_positions)
    min_y = min(point["y"] for point in all_positions)
    max_y = max(point["y"] for point in all_positions)
    span = max(max_x - min_x, max_y - min_y)
    scale = 500.0 / span

    def screen(point, panel):
        return (
            70.0 + panel * 600.0 + (point["x"] - min_x) * scale,
            580.0 - (point["y"] - min_y) * scale,
        )

    parts = ['<svg xmlns="http://www.w3.org/2000/svg" width="1240" height="680" viewBox="0 0 1240 680">', '<rect width="1240" height="680" fill="#f8f9fa"/>']
    for panel, (title, positions, marked) in enumerate(panels):
        parts.append(f'<text x="{40 + panel * 600}" y="32" font-family="-apple-system,sans-serif" font-size="18" fill="#212529">{title}</text>')
        for triangle in asset["interior"]["triangles"]:
            points = " ".join(f"{screen(positions[index], panel)[0]:.3f},{screen(positions[index], panel)[1]:.3f}" for index in triangle)
            parts.append(f'<polygon points="{points}" fill="none" stroke="#adb5bd" stroke-width="0.35"/>')
        path = ""
        for loop in asset["loops"]:
            indices = list(range(loop["start"], loop["start"] + loop["count"]))
            for offset, index in enumerate(indices):
                x, y = screen(positions[index], panel)
                path += ("M" if offset == 0 else "L") + f" {x:.3f} {y:.3f} "
            path += "Z "
        parts.append(f'<path d="{path}" fill="#74c0fc" fill-opacity="0.18" fill-rule="evenodd" stroke="#1864ab" stroke-width="1.6"/>')
        marked_edges = {tuple(edge) for crossing in marked for edge in (crossing["edgeA"], crossing["edgeB"])}
        marked_vertices = set()
        for first, second in sorted(marked_edges):
            marked_vertices.update((first, second))
            x1, y1 = screen(positions[first], panel)
            x2, y2 = screen(positions[second], panel)
            parts.append(f'<line x1="{x1:.3f}" y1="{y1:.3f}" x2="{x2:.3f}" y2="{y2:.3f}" stroke="#e03131" stroke-width="4"/>')
            parts.append(f'<text x="{(x1+x2)/2:.3f}" y="{(y1+y2)/2-5:.3f}" font-family="Menlo,monospace" font-size="11" fill="#c92a2a">{first}-{second}</text>')
        for index in marked_vertices:
            x, y = screen(positions[index], panel)
            parts.append(f'<circle cx="{x:.3f}" cy="{y:.3f}" r="4" fill="#c92a2a"/>')
    parts.append(f'<text x="640" y="625" font-family="-apple-system,sans-serif" font-size="15" fill="#c92a2a">{len(final_crossings)}个非邻边界真交叉，面积残差={residual:.9g}m²</text>')
    parts.append('<text x="40" y="655" font-family="-apple-system,sans-serif" font-size="13" fill="#495057">红线为参与proper crossing的真实边界边；灰线为真实材料三角。两个面板使用同一坐标比例。</text>')
    parts.append('</svg>')
    destination.write_text("\n".join(parts) + "\n")


def main():
    reports = json.loads((HERE / "first-step.json").read_text())
    report = next(item for item in reports if item["shape"] == "treble")
    asset = json.loads((ROOT / "Resources/meshes/treble.balloonmesh").read_text())
    initial = report["initialPositions"]
    final = report["finalPositions"]
    deflated = material_positions(asset, "deflated")
    normal = material_positions(asset, "standard")
    direct = interpolate(deflated, normal, FILL / 0.5)
    initial_crossings = crossings(asset, initial)
    final_crossings = crossings(asset, final)
    direct_crossings = crossings(asset, direct)
    output = {
        "date": "2026-09-21",
        "method": "offline geometry from persisted first-step positions and direct three-state vertex interpolation; no solver rerun",
        "fill": FILL,
        "failedStep": {
            "failure": report.get("failure"),
            "boundaryProperCrossings": final_crossings,
            "triangleGeometry": triangle_stats(asset, final, normal),
            "areaResidualSquareMeters": report["areaResidualSquareMeters"],
        },
        "initialDeflated": {
            "boundaryProperCrossings": initial_crossings,
            "triangleGeometry": triangle_stats(asset, initial, normal),
        },
        "directAssetVertexInterpolation": {
            "fractionDeflatedToNormal": FILL / 0.5,
            "boundaryProperCrossings": direct_crossings,
            "triangleGeometry": triangle_stats(asset, direct, normal),
        },
    }
    (HERE / "offline-geometry.json").write_text(json.dumps(output, indent=2, sort_keys=True) + "\n")
    render_svg(asset, initial, final, final_crossings, report["areaResidualSquareMeters"], HERE / "treble-first-step-comparison.svg")
    print(f"failed crossings={len(final_crossings)} direct crossings={len(direct_crossings)} direct nonpositive={output['directAssetVertexInterpolation']['triangleGeometry']['nonpositiveCount']}")


if __name__ == "__main__":
    main()
