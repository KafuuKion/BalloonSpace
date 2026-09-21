#!/usr/bin/env python3
import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
OUTPUT = HERE / "comparisons"
OUTPUT.mkdir(exist_ok=True)


def font(size):
    try:
        return ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", size)
    except OSError:
        return ImageFont.load_default(size=size)


def read_svg_world(path):
    text = path.read_text()
    match = re.search(r"world bounds x=\[([^,]+),([^\]]+)\]m y=\[([^,]+),([^\]]+)\]m", text)
    if not match:
        raise ValueError(f"missing world bounds: {path}")
    min_x, max_x, min_y, max_y = map(float, match.groups())
    scale = 760.0 / max(max_x - min_x, max_y - min_y, 1e-9)
    root = ET.fromstring(text)
    path_data = root.find("{http://www.w3.org/2000/svg}path").attrib["d"]
    loops = []
    for segment in path_data.split("Z"):
        coordinates = re.findall(r"[ML]\s+([^\s]+)\s+([^\s]+)", segment)
        if coordinates:
            loops.append([(min_x + (float(x) - 70.0) / scale, min_y + (830.0 - float(y)) / scale) for x, y in coordinates])
    return loops


def vertex(loops, index):
    for loop in loops:
        if index < len(loop):
            return loop[index]
        index -= len(loop)
    raise IndexError(index)


def shared_bounds(states):
    points = [point for loops in states for loop in loops for point in loop]
    xs = [point[0] for point in points]
    ys = [point[1] for point in points]
    span = max(max(xs) - min(xs), max(ys) - min(ys))
    margin = max(span * 0.04, 0.01)
    return min(xs) - margin, max(xs) + margin, min(ys) - margin, max(ys) + margin


def panel(draw, origin_x, loops, bounds, title, note, anchors=None, grab_index=None, target=None):
    left, top, size = origin_x + 55, 105, 440
    min_x, max_x, min_y, max_y = bounds
    scale = min(size / (max_x - min_x), size / (max_y - min_y))

    def screen(point):
        return left + (point[0] - min_x) * scale, top + size - (point[1] - min_y) * scale

    draw.rectangle((left, top, left + size, top + size), fill="#ffffff", outline="#adb5bd", width=1)
    for fraction in (0.25, 0.5, 0.75):
        x = left + size * fraction
        y = top + size * fraction
        draw.line((x, top, x, top + size), fill="#e9ecef", width=1)
        draw.line((left, y, left + size, y), fill="#e9ecef", width=1)
    for offset, loop in enumerate(loops):
        points = [screen(point) for point in loop]
        draw.polygon(points, fill="#cfe8fb" if offset == 0 else "#ffffff")
        draw.line(points + [points[0]], fill="#1864ab", width=3, joint="curve")
    if anchors:
        for point in anchors:
            x, y = screen(point)
            draw.rectangle((x - 6, y - 6, x + 6, y + 6), fill="#212529")
    if grab_index is not None:
        x, y = screen(vertex(loops, grab_index))
        draw.ellipse((x - 7, y - 7, x + 7, y + 7), fill="#c2255c")
    if target is not None:
        x, y = screen(target)
        draw.line((x - 8, y - 8, x + 8, y + 8), fill="#d9480f", width=3)
        draw.line((x - 8, y + 8, x + 8, y - 8), fill="#d9480f", width=3)
    draw.text((origin_x + 20, 54), title, fill="#212529", font=font(18))
    note_y = top + size + 14
    for line in note.split("\n"):
        draw.text((origin_x + 20, note_y), line, fill="#343a40", font=font(14))
        note_y += 20
    draw.text((origin_x + 20, 650), f"x=[{min_x:.3f},{max_x:.3f}]m y=[{min_y:.3f},{max_y:.3f}]m", fill="#495057", font=font(12))


def save_static(shape, end_frame):
    reference = read_svg_world(HERE / f"{shape}-static-max-f0.svg")
    end = read_svg_world(HERE / f"{shape}-static-max-f{end_frame}.svg")
    data = json.loads((HERE / f"{shape}-static-max.json").read_text())
    last = data["frames"][-1]
    bounds = shared_bounds([reference, end])
    image = Image.new("RGB", (1040, 700), "#f8f9fa")
    draw = ImageDraw.Draw(image)
    draw.text((20, 16), f"{shape} static-max: identical world scale", fill="#212529", font=font(24))
    panel(draw, 0, reference, bounds, "max reference(frame 0)", f"area residual={data['frames'][0]['areaResidualSquareMeters']:.3e}m2")
    note = f"area residual={data['summary']['finalAreaResidualSquareMeters']:.3e}m2\nboundary deformation={last['boundaryRigidRemovedDeformationMeters']*1000:.3f}mm"
    if shape == "treble":
        note += f"\nhole={last['holeAreaSquareMeters']:.6e}m2"
    panel(draw, 520, end, bounds, f"recorded end(frame {end_frame})", note)
    image.save(OUTPUT / f"{shape}-static-max-comparison.png")


def save_drag(shape, end_frame):
    reference = read_svg_world(HERE / f"{shape}-anchored-drag-release-f0.svg")
    held = read_svg_world(HERE / f"{shape}-anchored-drag-release-f45.svg")
    released = read_svg_world(HERE / f"{shape}-anchored-drag-release-f{end_frame}.svg")
    inputs = {row["shape"]: row for row in json.loads((HERE / "two-anchor-drag-inputs.json").read_text())}[shape]
    data = json.loads((HERE / f"{shape}-anchored-drag-release.json").read_text())
    frames = {frame["frame"]: frame for frame in data["frames"]}
    anchors = [tuple(point) for point in inputs["anchorPositionsMeters"]]
    target = tuple(inputs["finalTargetMeters"])
    bounds = shared_bounds([reference, held, released, [anchors + [target]]])
    image = Image.new("RGB", (1560, 700), "#f8f9fa")
    draw = ImageDraw.Draw(image)
    draw.text((20, 16), f"{shape} double-anchor drag: identical world scale", fill="#212529", font=font(24))
    panel(draw, 0, reference, bounds, "normal reference(frame 0)", "black squares=fixed anchors\nmagenta=grab vertex; orange x=target", anchors, inputs["grabVertex"], target)
    panel(draw, 520, held, bounds, "grab held end(frame 45)", f"follow error={frames[45]['grabFollowingErrorMeters']*1000:.4f}mm\ndeformation={frames[45]['boundaryRigidRemovedDeformationMeters']*1000:.3f}mm", anchors, inputs["grabVertex"], target)
    last = data["frames"][-1]
    panel(draw, 1040, released, bounds, f"release recorded end(frame {end_frame})", f"deformation={last['boundaryRigidRemovedDeformationMeters']*1000:.3f}mm\nspeed={last['boundaryResidualSpeedMetersPerSecond']:.3e}m/s", anchors, inputs["grabVertex"])
    image.save(OUTPUT / f"{shape}-double-anchor-drag-comparison.png")


save_static("round", 60)
save_static("treble", 41)
save_drag("round", 143)
save_drag("treble", 165)
print(f"wrote 4 PNG comparisons to {OUTPUT}")
