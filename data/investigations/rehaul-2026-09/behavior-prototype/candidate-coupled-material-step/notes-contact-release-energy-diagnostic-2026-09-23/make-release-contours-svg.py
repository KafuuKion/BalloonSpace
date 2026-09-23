#!/usr/bin/env python3
"""Draw recorded substep-end contours for frames 264 through 270."""

import argparse
import json
from pathlib import Path
import xml.etree.ElementTree as ET


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("substeps", type=Path)
    parser.add_argument("report", type=Path)
    parser.add_argument("mesh", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    rows = [json.loads(line) for line in args.substeps.read_text().splitlines()]
    report = json.loads(args.report.read_text())
    mesh = json.loads(args.mesh.read_text())
    frames = {row["frame"]: row for row in rows if row["substep"] == 1 and row["boundary"] == "end" and 264 <= row["frame"] <= 270}
    if sorted(frames) != list(range(264, 271)):
        raise ValueError("Missing recorded substep-end contour")
    boundary_count = mesh["vertexCount"]
    all_points = [point for row in frames.values() for point in row["positionsMeters"][:boundary_count]]
    all_points += [report["frames"][264]["targetMeters"]]
    min_x, max_x = min(p[0] for p in all_points), max(p[0] for p in all_points)
    min_y, max_y = min(p[1] for p in all_points), max(p[1] for p in all_points)
    width, height, margin = 270, 300, 25
    scale = min((width - 2 * margin) / (max_x - min_x), (height - 2 * margin) / (max_y - min_y))
    ET.register_namespace("", "http://www.w3.org/2000/svg")
    ns = "{http://www.w3.org/2000/svg}"
    svg = ET.Element(ns + "svg", {"width": str(width * 7), "height": str(height + 48), "viewBox": f"0 0 {width * 7} {height + 48}"})
    ET.SubElement(svg, ns + "rect", {"width": "100%", "height": "100%", "fill": "#fff"})

    def locate(point, panel):
        return panel * width + margin + (point[0] - min_x) * scale, margin + (max_y - point[1]) * scale

    for panel, frame in enumerate(range(264, 271)):
        positions = frames[frame]["positionsMeters"]
        label = ET.SubElement(svg, ns + "text", {"x": str(panel * width + 12), "y": "324", "font-size": "15", "fill": "#222"})
        label.text = f"frame {frame}: {'hold end' if frame == 264 else 'release'}"
        for loop in mesh["loops"]:
            indices = range(loop["start"], loop["start"] + loop["count"])
            path = " ".join(("M" if index == loop["start"] else "L") + "{:.2f},{:.2f}".format(*locate(positions[index], panel)) for index in indices) + " Z"
            ET.SubElement(svg, ns + "path", {"d": path, "fill": "none", "stroke": "#2364aa", "stroke-width": "2"})
        for fixed in report["fixedSupportVertices"]:
            x, y = locate(positions[fixed], panel)
            ET.SubElement(svg, ns + "rect", {"x": f"{x - 4:.2f}", "y": f"{y - 4:.2f}", "width": "8", "height": "8", "fill": "#202020"})
        x, y = locate(positions[report["grabVertex"]], panel)
        ET.SubElement(svg, ns + "circle", {"cx": f"{x:.2f}", "cy": f"{y:.2f}", "r": "4", "fill": "#b51f74"})
        if frame == 264:
            x, y = locate(report["frames"][264]["targetMeters"], panel)
            ET.SubElement(svg, ns + "circle", {"cx": f"{x:.2f}", "cy": f"{y:.2f}", "r": "5", "fill": "none", "stroke": "#ec8b2c", "stroke-width": "2"})
    args.output.parent.mkdir(parents=True, exist_ok=True)
    ET.ElementTree(svg).write(args.output, encoding="unicode", xml_declaration=True)


if __name__ == "__main__":
    main()
