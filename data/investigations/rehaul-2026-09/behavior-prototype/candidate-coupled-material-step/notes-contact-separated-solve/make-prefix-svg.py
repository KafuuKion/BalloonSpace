#!/usr/bin/env python3
import html
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
data = json.loads((HERE / "prefix-results.json").read_text())
failure = data["failure"]
frames = {frame["frame"]: frame for frame in data["frames"]}
panels = [
    ("initial frame 0", frames[0]["positionsMeters"], frames[0]),
    (f"accepted frame {failure['previousAcceptedFrame']}", failure["previousAcceptedPositionsMeters"], frames[failure["previousAcceptedFrame"]]),
    (f"failed frame {failure['failureFrame']}", failure["failurePositionsMeters"], frames[failure["failureFrame"]]),
]
boundary_count = 96
all_points = [point for _, positions, _ in panels for point in positions[:boundary_count]]
xmin, xmax = min(p[0] for p in all_points), max(p[0] for p in all_points)
ymin, ymax = min(p[1] for p in all_points), max(p[1] for p in all_points)
span = max(xmax - xmin, ymax - ymin)
xmin, xmax, ymin, ymax = xmin - 0.08 * span, xmax + 0.08 * span, ymin - 0.08 * span, ymax + 0.08 * span
panel_width, height, plot_top, plot_height = 420, 430, 70, 295

def map_point(point, panel):
    scale = min((panel_width - 40) / (xmax - xmin), plot_height / (ymax - ymin))
    ox = panel * panel_width + 20 + ((panel_width - 40) - (xmax - xmin) * scale) / 2
    oy = plot_top + (plot_height - (ymax - ymin) * scale) / 2
    return ox + (point[0] - xmin) * scale, oy + (ymax - point[1]) * scale

parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{panel_width * len(panels)}" height="{height}" viewBox="0 0 {panel_width * len(panels)} {height}">', '<rect width="100%" height="100%" fill="white"/>']
for index, (title, positions, frame) in enumerate(panels):
    points = [map_point(point, index) for point in positions[:boundary_count]]
    path = " ".join(("M" if i == 0 else "L") + f"{x:.3f},{y:.3f}" for i, (x, y) in enumerate(points)) + " Z"
    parts.append(f'<path d="{path}" fill="#dcecff" fill-opacity="0.58" stroke="#125ea8" stroke-width="1.6"/>')
    for vertex in data["fixedSupportVertices"]:
        x, y = map_point(positions[vertex], index)
        parts.append(f'<rect x="{x - 4:.3f}" y="{y - 4:.3f}" width="8" height="8" fill="#111"/>')
    gx, gy = map_point(positions[data["grabVertex"]], index)
    parts.append(f'<circle cx="{gx:.3f}" cy="{gy:.3f}" r="5" fill="#d100a7"/>')
    if frame["targetMeters"] is not None:
        tx, ty = map_point(frame["targetMeters"], index)
        parts.append(f'<path d="M{tx - 5:.3f},{ty - 5:.3f} L{tx + 5:.3f},{ty + 5:.3f} M{tx - 5:.3f},{ty + 5:.3f} L{tx + 5:.3f},{ty - 5:.3f}" stroke="#e07000" stroke-width="2"/>')
    center = index * panel_width + panel_width / 2
    lines = [title, f"stop={frame['stopReason']}", f"force={frame.get('grabReactionForceNewtons') or 0:.6g} N", f"gap={frame['minimumNonAdjacentBoundaryGapMeters']:.6g} m", f"minJ={frame['minimumMaterialJacobian']:.6g}"]
    for row, line in enumerate(lines):
        y = 24 + row * 16 if row < 2 else 385 + (row - 2) * 16
        parts.append(f'<text x="{center:.1f}" y="{y}" text-anchor="middle" font-family="Menlo, monospace" font-size="12">{html.escape(line)}</text>')
parts.append('</svg>')
(HERE / "prefix-trajectory.svg").write_text("\n".join(parts))
print(HERE / "prefix-trajectory.svg")
