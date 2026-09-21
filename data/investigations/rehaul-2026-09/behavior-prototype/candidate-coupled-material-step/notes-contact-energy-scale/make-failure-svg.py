#!/usr/bin/env python3
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
data = json.loads((HERE / "results.json").read_text())
fixed = data["fixedSupportVertices"]
grab = data["grabVertex"]

old = data["modes"][0]
new = data["modes"][1]
panels = [
    ("initial frame0", old["frames"][0]["keyframePositionsMeters"], old["frames"][0]),
    ("barrier accepted frame4", old["failureBracket"]["previousPositionsMeters"], old["frames"][-2]),
    ("barrier failed frame5", old["failureBracket"]["failurePositionsMeters"], old["frames"][-1]),
    ("area weighted accepted frame8", new["failureBracket"]["previousPositionsMeters"], new["frames"][-2]),
    ("area weighted failed frame9", new["failureBracket"]["failurePositionsMeters"], new["frames"][-1]),
]

boundary_count = 96
all_points = [point for _, positions, _ in panels for point in positions[:boundary_count]]
xmin = min(p[0] for p in all_points)
xmax = max(p[0] for p in all_points)
ymin = min(p[1] for p in all_points)
ymax = max(p[1] for p in all_points)
span = max(xmax - xmin, ymax - ymin)
pad = span * 0.08
xmin -= pad
xmax += pad
ymin -= pad
ymax += pad
panel_width = 330
panel_height = 360
plot_top = 55
plot_height = 260

def map_point(point, panel):
    scale = min((panel_width - 30) / (xmax - xmin), plot_height / (ymax - ymin))
    ox = panel * panel_width + 15 + ((panel_width - 30) - (xmax - xmin) * scale) / 2
    oy = plot_top + (plot_height - (ymax - ymin) * scale) / 2
    return ox + (point[0] - xmin) * scale, oy + (ymax - point[1]) * scale

parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{panel_width * len(panels)}" height="{panel_height}" viewBox="0 0 {panel_width * len(panels)} {panel_height}">', '<rect width="100%" height="100%" fill="white"/>']
for index, (title, positions, frame) in enumerate(panels):
    boundary = positions[:boundary_count]
    points = [map_point(p, index) for p in boundary]
    path = " ".join(("M" if i == 0 else "L") + f"{x:.3f},{y:.3f}" for i, (x, y) in enumerate(points)) + " Z"
    parts.append(f'<path d="{path}" fill="#dcecff" fill-opacity="0.55" stroke="#125ea8" stroke-width="1.5"/>')
    for vertex in fixed:
        x, y = map_point(positions[vertex], index)
        parts.append(f'<rect x="{x-4:.3f}" y="{y-4:.3f}" width="8" height="8" fill="#111"/>')
    gx, gy = map_point(positions[grab], index)
    parts.append(f'<circle cx="{gx:.3f}" cy="{gy:.3f}" r="4.5" fill="#d100a7"/>')
    if frame.get("targetMeters") is not None:
        tx, ty = map_point(frame["targetMeters"], index)
        parts.append(f'<path d="M{tx-5:.3f},{ty-5:.3f} L{tx+5:.3f},{ty+5:.3f} M{tx-5:.3f},{ty+5:.3f} L{tx+5:.3f},{ty-5:.3f}" stroke="#e07000" stroke-width="2"/>')
    center = index * panel_width + panel_width / 2
    force = frame.get("grabReactionForceNewtons") or 0.0
    gap = frame["minimumNonAdjacentBoundaryGapMeters"]
    stop = frame["stopReason"]
    parts.append(f'<text x="{center:.1f}" y="22" text-anchor="middle" font-family="Menlo, monospace" font-size="13">{title}</text>')
    parts.append(f'<text x="{center:.1f}" y="40" text-anchor="middle" font-family="Menlo, monospace" font-size="11">stop={stop}</text>')
    parts.append(f'<text x="{center:.1f}" y="334" text-anchor="middle" font-family="Menlo, monospace" font-size="11">force={force:.6g} N  gap={gap:.6g} m</text>')
parts.append('</svg>')
(HERE / "failure-comparison.svg").write_text("\n".join(parts))
print(HERE / "failure-comparison.svg")
