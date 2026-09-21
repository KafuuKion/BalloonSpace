#!/usr/bin/env python3
import json
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
REPLAY = json.loads((HERE / "replay.json").read_text())
ORIGINAL = json.loads((HERE.parent / "results.json").read_text())
FRAMES = {row["frame"]: row for row in REPLAY["frames"]}
ORIGINAL_FRAMES = {row["frame"]: row for row in ORIGINAL["rows"] if row["mode"] == "sharedCavity" and row["shape"] == "treble"}


def distance(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def point_segment_distance(p, a, b):
    dx, dy = b[0] - a[0], b[1] - a[1]
    denominator = dx * dx + dy * dy
    if denominator == 0:
        return distance(p, a)
    t = max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / denominator))
    return distance(p, (a[0] + t * dx, a[1] + t * dy))


def segment_distance(a, b, c, d):
    return min(point_segment_distance(a, c, d), point_segment_distance(b, c, d), point_segment_distance(c, a, b), point_segment_distance(d, a, b))


def oriented_cross(a, b, p):
    return (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])


outer = set(REPLAY["outerLoopIndices"])
hole = set(REPLAY["holeLoopIndices"])
nozzle = set(REPLAY["nozzleVertices"])
knot = set(REPLAY["knotVertices"])


def classify(edge):
    vertices = set(edge)
    if vertices <= hole:
        region = "hole"
    elif vertices <= nozzle:
        region = "outer-neck"
    elif vertices <= outer:
        region = "outer-body"
    else:
        region = "non-boundary"
    return {"region": region, "hasKnotVertex": bool(vertices & knot), "hasNozzleVertex": bool(vertices & nozzle)}


f1 = FRAMES[1]
f2 = FRAMES[2]
positions1 = f1["positionsMeters"]
positions2 = f2["positionsMeters"]
pairs = []
for pair_index, pair in enumerate(f2["trueCrossings"], 1):
    edge_a, edge_b = pair["edgeA"], pair["edgeB"]
    a0, a1 = positions1[edge_a[0]], positions1[edge_a[1]]
    b0, b1 = positions1[edge_b[0]], positions1[edge_b[1]]
    displacements_a = [distance(positions1[index], positions2[index]) for index in edge_a]
    displacements_b = [distance(positions1[index], positions2[index]) for index in edge_b]
    midpoint_a1 = ((a0[0] + a1[0]) / 2, (a0[1] + a1[1]) / 2)
    midpoint_b1 = ((b0[0] + b1[0]) / 2, (b0[1] + b1[1]) / 2)
    midpoint_a2 = tuple((positions2[edge_a[0]][axis] + positions2[edge_a[1]][axis]) / 2 for axis in (0, 1))
    midpoint_b2 = tuple((positions2[edge_b[0]][axis] + positions2[edge_b[1]][axis]) / 2 for axis in (0, 1))
    current_a0, current_a1 = positions2[edge_a[0]], positions2[edge_a[1]]
    current_b0, current_b1 = positions2[edge_b[0]], positions2[edge_b[1]]
    cross_values = [
        oriented_cross(current_a0, current_a1, current_b0),
        oriented_cross(current_a0, current_a1, current_b1),
        oriented_cross(current_b0, current_b1, current_a0),
        oriented_cross(current_b0, current_b1, current_a1),
    ]
    pairs.append({
        "pair": pair_index,
        "edgeA": edge_a,
        "edgeAClassification": classify(edge_a),
        "edgeB": edge_b,
        "edgeBClassification": classify(edge_b),
        "previousAcceptedFrameSegmentDistanceMeters": segment_distance(a0, a1, b0, b1),
        "edgeAEndpointDisplacementsMeters": displacements_a,
        "edgeBEndpointDisplacementsMeters": displacements_b,
        "edgeAMidpointDisplacementMeters": distance(midpoint_a1, midpoint_a2),
        "edgeBMidpointDisplacementMeters": distance(midpoint_b1, midpoint_b2),
        "currentFrameOrientedCrossProductsSquareMeters": cross_values,
        "strictOppositeSigns": cross_values[0] * cross_values[1] < 0 and cross_values[2] * cross_values[3] < 0,
    })

fields = [
    "fill", "stopReason", "failure", "completedSubsteps", "areaGoalSquareMeters", "actualNetAreaSquareMeters",
    "areaResidualSquareMeters", "constitutivePressureNewtonsPerMeter", "trueCrossings", "invertedTriangles",
    "minimumDeterminantFRelativeToCurrentX", "boundaryRigidRemovedDeformationFromCurrentXMeters",
    "neckRootWidthMeters", "neckAxialLengthMeters", "neckLipWidthMeters",
]
macro = []
for frame in (1, 2):
    original, replay = ORIGINAL_FRAMES[frame], FRAMES[frame]
    row = {"frame": frame, "originalElapsedSeconds": original["elapsedSeconds"], "replayElapsedSeconds": replay["elapsedSeconds"], "differences": {}}
    for field in fields:
        original_value = original.get(field)
        replay_value = replay.get(field)
        if field == "trueCrossings":
            original_value = original_value
            replay_value = len(replay_value)
        if isinstance(original_value, (int, float)) and not isinstance(original_value, bool):
            row["differences"][field] = replay_value - original_value
        elif original_value != replay_value:
            row["differences"][field] = {"original": original_value, "replay": replay_value}
    macro.append(row)

analysis = {
    "purpose": "offline analysis of the authorized replay; no additional physics run",
    "macroComparison": macro,
    "crossingPairs": pairs,
}
(HERE / "analysis.json").write_text(json.dumps(analysis, indent=2, sort_keys=True) + "\n")


def font(size):
    try:
        return ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", size)
    except OSError:
        return ImageFont.load_default(size=size)


all_highlighted = [index for pair in f2["trueCrossings"] for edge in (pair["edgeA"], pair["edgeB"]) for index in edge]
all_boundary = REPLAY["outerLoopIndices"] + REPLAY["holeLoopIndices"]


def bounds(indices, margin_fraction):
    points = [positions1[index] for index in indices] + [positions2[index] for index in indices]
    xs, ys = [p[0] for p in points], [p[1] for p in points]
    span = max(max(xs) - min(xs), max(ys) - min(ys), 1e-6)
    margin = span * margin_fraction
    return min(xs) - margin, max(xs) + margin, min(ys) - margin, max(ys) + margin


full_bounds = bounds(all_boundary, 0.04)
zoom_bounds = bounds(all_highlighted, 0.3)
colors = ["#d9480f", "#9c36b5"]
image = Image.new("RGB", (1500, 1320), "#f8f9fa")
draw = ImageDraw.Draw(image)
draw.text((24, 18), "treble sharedCavity crossing replay: same world scale per row", fill="#212529", font=font(26))


def make_panel(frame, plot_bounds, title):
    panel_image = Image.new("RGB", (700, 600), "#f8f9fa")
    panel_draw = ImageDraw.Draw(panel_image)
    left, top, size = 50, 50, 520
    min_x, max_x, min_y, max_y = plot_bounds
    scale = min(size / (max_x - min_x), size / (max_y - min_y))
    def point(value):
        return (value[0] - min_x) * scale, size - (value[1] - min_y) * scale
    plot_image = Image.new("RGB", (size, size), "white")
    plot_draw = ImageDraw.Draw(plot_image)
    positions = frame["positionsMeters"]
    for loop_indices in (REPLAY["outerLoopIndices"], REPLAY["holeLoopIndices"]):
        line = [point(positions[index]) for index in loop_indices]
        plot_draw.line(line + [line[0]], fill="#1864ab", width=3, joint="curve")
    for pair_index, pair in enumerate(f2["trueCrossings"]):
        for edge in (pair["edgeA"], pair["edgeB"]):
            plot_draw.line((point(positions[edge[0]]), point(positions[edge[1]])), fill=colors[pair_index], width=9)
    panel_image.paste(plot_image, (left, top))
    panel_draw.rectangle((left, top, left + size, top + size), outline="#adb5bd")
    panel_draw.text((15, 10), title, fill="#212529", font=font(20))
    panel_draw.text((580, 80), "P1", fill=colors[0], font=font(18))
    panel_draw.text((580, 105), "67-68", fill=colors[0], font=font(14))
    panel_draw.text((580, 125), "77-78", fill=colors[0], font=font(14))
    panel_draw.text((580, 170), "P2", fill=colors[1], font=font(18))
    panel_draw.text((580, 195), "68-69", fill=colors[1], font=font(14))
    panel_draw.text((580, 215), "76-77", fill=colors[1], font=font(14))
    return panel_image


image.paste(make_panel(f1, full_bounds, "frame 1: last accepted, 0 crossings"), (0, 60))
image.paste(make_panel(f2, full_bounds, "frame 2: invalidTopology, 2 crossings"), (750, 60))
image.paste(make_panel(f1, zoom_bounds, "frame 1 zoom"), (0, 690))
image.paste(make_panel(f2, zoom_bounds, "frame 2 zoom"), (750, 690))
image.save(HERE / "crossing-comparison.png")

for pair in pairs:
    print(f"PAIR {pair['pair']} A={pair['edgeA']} {pair['edgeAClassification']['region']} B={pair['edgeB']} {pair['edgeBClassification']['region']} previousGap={pair['previousAcceptedFrameSegmentDistanceMeters']:.12g} AendpointDelta={pair['edgeAEndpointDisplacementsMeters']} BendpointDelta={pair['edgeBEndpointDisplacementsMeters']} crosses={pair['currentFrameOrientedCrossProductsSquareMeters']} strictOpposite={pair['strictOppositeSigns']}")
print("wrote analysis.json and crossing-comparison.png")
