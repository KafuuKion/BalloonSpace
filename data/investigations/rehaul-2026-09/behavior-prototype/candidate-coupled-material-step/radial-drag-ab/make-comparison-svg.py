#!/usr/bin/env python3
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
MODES = ["localCells-disabled", "sharedCavity-barrier"]
PANEL_WIDTH = 360
PANEL_HEIGHT = 420
MARGIN = 30


def frame_positions(scene, frame):
    record = next(item for item in scene["frames"] if item["frame"] == frame)
    return record["keyframePositionsMeters"]


def selected(scene):
    summary = scene["summary"]
    initial = frame_positions(scene, 0)
    hold = frame_positions(scene, 45)
    if summary["executionStatus"] == "ran-to-end":
        return [("normal input", initial), ("hold end", hold), ("release end", frame_positions(scene, 165))]
    bracket = scene["failureBracket"]
    return [("normal input", initial), ("hold end", hold), (f"stop f{bracket['failureFrame']}", bracket["failurePositionsMeters"])]


for shape in ["round", "treble"]:
    scenes = {mode: json.loads((HERE / f"{shape}-{mode}.json").read_text()) for mode in MODES}
    boundary_count = 96 if shape == "round" else 144
    all_points = [point for scene in scenes.values() for _, positions in selected(scene) for point in positions[:boundary_count]]
    minimum_x = min(point[0] for point in all_points)
    maximum_x = max(point[0] for point in all_points)
    minimum_y = min(point[1] for point in all_points)
    maximum_y = max(point[1] for point in all_points)
    scale = min((PANEL_WIDTH - 2 * MARGIN) / (maximum_x - minimum_x), (PANEL_HEIGHT - 2 * MARGIN) / (maximum_y - minimum_y))

    def project(point, panel):
        x = panel * PANEL_WIDTH + MARGIN + (point[0] - minimum_x) * scale
        y = MARGIN + (maximum_y - point[1]) * scale
        return x, y

    for mode, scene in scenes.items():
        summary = scene["summary"]
        anchors = summary["anchorVertices"]
        grab = summary["grabVertex"]
        target = summary["finalTargetMeters"]
        panels = selected(scene)
        lines = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{PANEL_WIDTH * 3}" height="{PANEL_HEIGHT + 52}" viewBox="0 0 {PANEL_WIDTH * 3} {PANEL_HEIGHT + 52}">', '<rect width="100%" height="100%" fill="white"/>']
        for panel, (label, positions) in enumerate(panels):
            loops = [list(range(96))]
            if shape == "treble":
                loops.append(list(range(96, 144)))
            for loop in loops:
                points = [project(positions[index], panel) for index in loop]
                points.append(points[0])
                encoded = " ".join(f"{x:.3f},{y:.3f}" for x, y in points)
                lines.append(f'<polyline points="{encoded}" fill="none" stroke="#1f2937" stroke-width="1.5"/>')
            for vertex in anchors:
                x, y = project(positions[vertex], panel)
                lines.append(f'<circle cx="{x:.3f}" cy="{y:.3f}" r="4" fill="#2563eb"/>')
            x, y = project(positions[grab], panel)
            lines.append(f'<circle cx="{x:.3f}" cy="{y:.3f}" r="4" fill="#dc2626"/>')
            tx, ty = project(target, panel)
            lines.append(f'<path d="M {tx-4:.3f} {ty-4:.3f} L {tx+4:.3f} {ty+4:.3f} M {tx-4:.3f} {ty+4:.3f} L {tx+4:.3f} {ty-4:.3f}" stroke="#dc2626" stroke-width="1.5"/>')
            lines.append(f'<text x="{panel * PANEL_WIDTH + 12}" y="{PANEL_HEIGHT + 22}" font-family="sans-serif" font-size="14">{label}</text>')
        lines.append(f'<text x="12" y="{PANEL_HEIGHT + 46}" font-family="sans-serif" font-size="13">{shape} {mode}; blue=fixed anchors, red=grab vertex, red cross=20mm radial target; common world scale</text>')
        lines.append('</svg>')
        (HERE / f"{shape}-{mode}-comparison.svg").write_text("\n".join(lines) + "\n")
