#!/usr/bin/env python3
import html
import json
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent
data = json.loads((HERE / "separated-full-results.json").read_text())
frames = data["frames"]
by_frame = {frame["frame"]: frame for frame in frames}
stages = [("initial", 0), ("move end", 24), ("hold end", 264), ("release early", 294), ("release end", 384)]
width, height = 1280, 780
left, right = 82, 40
plot_width = width - left - right

def x(frame):
    return left + plot_width * frame / 384.0

def polyline(values, top, panel_height, maximum, color):
    points = []
    for frame, value in values:
        y = top + panel_height - panel_height * value / maximum
        points.append(f"{x(frame):.2f},{y:.2f}")
    return f'<polyline points="{" ".join(points)}" fill="none" stroke="{color}" stroke-width="2.2"/>'

parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">', '<rect width="100%" height="100%" fill="white"/>', '<style>text{font-family:Menlo,monospace;fill:#212529}.axis{stroke:#868e96;stroke-width:1}.guide{stroke:#dee2e6;stroke-width:1;stroke-dasharray:4 4}</style>', '<text x="40" y="34" font-size="18">notes contact-separated full gesture: deformation persists after release</text>']
panels = [
    (70, 190, "boundary rigid-removed deformation (mm)", [(f["frame"], 1000 * f["boundaryRigidRemovedDeformationMeters"]) for f in frames], 18.5, "#125ea8"),
    (300, 160, "grab following error (mm; release has no target)", [(f["frame"], 1000 * f["grabFollowingErrorMeters"]) for f in frames if f.get("grabFollowingErrorMeters") is not None], 155.0, "#d9480f"),
    (500, 140, "boundary residual speed during release (log10 m/s)", [(f["frame"], max(math.log10(max(f["boundaryResidualSpeedMetersPerSecond"], 1e-12)) + 12.0, 0.0)) for f in frames if f["frame"] >= 265], 7.0, "#2b8a3e"),
]
for top, panel_height, label, values, maximum, color in panels:
    parts.append(f'<line class="axis" x1="{left}" y1="{top + panel_height}" x2="{width - right}" y2="{top + panel_height}"/>')
    parts.append(f'<line class="axis" x1="{left}" y1="{top}" x2="{left}" y2="{top + panel_height}"/>')
    parts.append(f'<text x="{left}" y="{top - 10}" font-size="13">{html.escape(label)}</text>')
    parts.append(polyline(values, top, panel_height, maximum, color))
    for _, frame_number in stages:
        parts.append(f'<line class="guide" x1="{x(frame_number):.2f}" y1="{top}" x2="{x(frame_number):.2f}" y2="{top + panel_height}"/>')
parts.extend([
    f'<text x="{left - 10}" y="80" text-anchor="end" font-size="11">18.5</text>',
    f'<text x="{left - 10}" y="260" text-anchor="end" font-size="11">0</text>',
    f'<text x="{left - 10}" y="310" text-anchor="end" font-size="11">155</text>',
    f'<text x="{left - 10}" y="460" text-anchor="end" font-size="11">0</text>',
    f'<text x="{left - 10}" y="510" text-anchor="end" font-size="11">1e-5</text>',
    f'<text x="{left - 10}" y="640" text-anchor="end" font-size="11">1e-12</text>',
])
for index, (label, frame_number) in enumerate(stages):
    frame = by_frame[frame_number]
    deform = 1000 * frame["boundaryRigidRemovedDeformationMeters"]
    error = frame.get("grabFollowingErrorMeters")
    force = frame.get("grabReactionForceNewtons")
    summary = f"{label} f{frame_number}: deformation={deform:.4f}mm"
    if error is not None:
        summary += f", error={1000 * error:.4f}mm, force={force:.4f}N"
    else:
        summary += f", speed={frame['boundaryResidualSpeedMetersPerSecond']:.6g}m/s"
    parts.append(f'<text x="{40 + (index % 2) * 620}" y="{686 + (index // 2) * 24}" font-size="12">{html.escape(summary)}</text>')
    parts.append(f'<circle cx="{x(frame_number):.2f}" cy="{70 + 190 - 190 * deform / 18.5:.2f}" r="4" fill="#125ea8"/>')
parts.append(f'<text x="{left}" y="{height - 18}" font-size="12">frame: 0 initial, 24 move end, 264 hold end, 294 release early, 384 release end</text>')
parts.append('</svg>')
(HERE / "separated-gesture.svg").write_text("\n".join(parts))
print(HERE / "separated-gesture.svg")
