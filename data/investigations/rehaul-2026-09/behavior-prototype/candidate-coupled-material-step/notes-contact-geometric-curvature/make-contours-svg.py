#!/usr/bin/env python3
"""Draw the five recorded notes keyframes at a common world scale."""

import argparse
import json
from pathlib import Path
import xml.etree.ElementTree as ET


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("report", type=Path)
    parser.add_argument("mesh", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    report = json.loads(args.report.read_text())
    mesh = json.loads(args.mesh.read_text())
    frames = {item["frame"]: item for item in report["frames"] if item.get("positionsMeters") is not None}
    wanted = [(0, "initial"), (24, "drag end"), (264, "hold end"), (265, "release first"), (384, "release end")]
    selected = [(frame, label, frames[frame]) for frame, label in wanted if frame in frames]
    if report.get("failure") is not None:
        failure = report["failure"]
        last = dict(report["frames"][-1])
        last["positionsMeters"] = failure["failurePositionsMeters"]
        if last["frame"] not in {frame for frame, _, _ in selected}:
            selected.append((last["frame"], "first stop", last))
    if not selected:
        raise ValueError("Report contains no recorded contour positions")

    boundary_count = mesh["vertexCount"]
    all_points = [point for _, _, frame in selected for point in frame["positionsMeters"][:boundary_count]]
    all_points += [frame["targetMeters"] for _, _, frame in selected if frame.get("targetMeters") is not None]
    min_x = min(point[0] for point in all_points)
    max_x = max(point[0] for point in all_points)
    min_y = min(point[1] for point in all_points)
    max_y = max(point[1] for point in all_points)
    width, height, margin = 280, 300, 28
    scale = min((width - 2 * margin) / max(max_x - min_x, 1e-12), (height - 2 * margin) / max(max_y - min_y, 1e-12))

    ET.register_namespace("", "http://www.w3.org/2000/svg")
    svg = ET.Element("{http://www.w3.org/2000/svg}svg", {"width": str(width * len(selected)), "height": str(height + 48), "viewBox": f"0 0 {width * len(selected)} {height + 48}"})
    ET.SubElement(svg, "{http://www.w3.org/2000/svg}rect", {"width": "100%", "height": "100%", "fill": "#fff"})

    def locate(point, panel):
        return (panel * width + margin + (point[0] - min_x) * scale, margin + (max_y - point[1]) * scale)

    for panel, (frame_number, label, frame) in enumerate(selected):
        positions = frame["positionsMeters"]
        title = ET.SubElement(svg, "{http://www.w3.org/2000/svg}text", {"x": str(panel * width + 12), "y": "324", "font-size": "15", "fill": "#222"})
        title.text = f"frame {frame_number}: {label}"
        for loop in mesh["loops"]:
            indices = range(loop["start"], loop["start"] + loop["count"])
            path = " ".join(("M" if index == loop["start"] else "L") + "{:.2f},{:.2f}".format(*locate(positions[index], panel)) for index in indices) + " Z"
            ET.SubElement(svg, "{http://www.w3.org/2000/svg}path", {"d": path, "fill": "none", "stroke": "#2364aa", "stroke-width": "2"})
        for fixed in report["fixedSupportVertices"]:
            x, y = locate(positions[fixed], panel)
            ET.SubElement(svg, "{http://www.w3.org/2000/svg}rect", {"x": f"{x - 4:.2f}", "y": f"{y - 4:.2f}", "width": "8", "height": "8", "fill": "#202020"})
        x, y = locate(positions[report["grabVertex"]], panel)
        ET.SubElement(svg, "{http://www.w3.org/2000/svg}circle", {"cx": f"{x:.2f}", "cy": f"{y:.2f}", "r": "4", "fill": "#b51f74"})
        if frame.get("targetMeters") is not None:
            x, y = locate(frame["targetMeters"], panel)
            ET.SubElement(svg, "{http://www.w3.org/2000/svg}circle", {"cx": f"{x:.2f}", "cy": f"{y:.2f}", "r": "5", "fill": "none", "stroke": "#ec8b2c", "stroke-width": "2"})
    args.output.parent.mkdir(parents=True, exist_ok=True)
    ET.ElementTree(svg).write(args.output, encoding="unicode", xml_declaration=True)


if __name__ == "__main__":
    main()
