#!/usr/bin/env python3
"""Compare committed Q82 and ordinary physical boundaries after rigid alignment."""

import argparse
import json
import math
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt


def load(path: Path) -> dict[int, list[tuple[float, float]]]:
    data = json.loads(path.read_text())
    required_pieces = {0, 60, 120}
    return {
        frame["piece"]: [(point["x"], point["y"]) for point in frame["vertices"]]
        for frame in data["frames"]
        if frame["piece"] in required_pieces
    }


def align(points: list[tuple[float, float]], start: list[tuple[float, float]]) -> list[tuple[float, float]]:
    source_center = (sum(x for x, _ in points) / len(points), sum(y for _, y in points) / len(points))
    start_center = (sum(x for x, _ in start) / len(start), sum(y for _, y in start) / len(start))
    cosine = sum((x - source_center[0]) * (u - start_center[0])
                 + (y - source_center[1]) * (v - start_center[1])
                 for (x, y), (u, v) in zip(points, start))
    sine = sum((x - source_center[0]) * (v - start_center[1])
               - (y - source_center[1]) * (u - start_center[0])
               for (x, y), (u, v) in zip(points, start))
    angle = math.atan2(sine, cosine)
    cos_angle, sin_angle = math.cos(angle), math.sin(angle)
    return [
        (cos_angle * (x - source_center[0]) - sin_angle * (y - source_center[1]) + start_center[0],
         sin_angle * (x - source_center[0]) + cos_angle * (y - source_center[1]) + start_center[1])
        for x, y in points
    ]


def draw(axis, points: list[tuple[float, float]], color: str, label: str, fill: bool = False) -> None:
    xs = [point[0] for point in points]
    ys = [point[1] for point in points]
    if fill:
        axis.fill(xs, ys, color=color, alpha=0.15)
    axis.plot(xs + xs[:1], ys + ys[:1], color=color, linewidth=2, label=label)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("local", type=Path)
    parser.add_argument("ordinary", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--local-label", default="Q82 local")
    parser.add_argument("--ordinary-label", default="ordinary")
    parser.add_argument(
        "--title",
        default="Committed notes boundary: Q82 vs ordinary, rigid motion removed",
    )
    args = parser.parse_args()
    local = load(args.local)
    ordinary = load(args.ordinary)
    if sorted(local) != [0, 60, 120] or sorted(ordinary) != [0, 60, 120]:
        raise ValueError("expected matching committed frames 0, 60, 120")
    if local[0] != ordinary[0]:
        raise ValueError("initial physical vertices differ")
    figure, axes = plt.subplots(1, 2, figsize=(10, 6), constrained_layout=True)
    aligned_frames = []
    for axis, piece in zip(axes, [60, 120]):
        local_points = align(local[piece], local[0])
        ordinary_points = align(ordinary[piece], ordinary[0])
        aligned_frames.extend((local_points, ordinary_points))
        draw(axis, local_points, "#c98a22", args.local_label, fill=True)
        draw(axis, ordinary_points, "#417cae", args.ordinary_label, fill=True)
        axis.set_title(f"t = {piece / 240:.2f} s")
        axis.set_aspect("equal")
        axis.axis("off")
    xs = [x for points in aligned_frames + [local[0]] for x, _ in points]
    ys = [y for points in aligned_frames + [local[0]] for _, y in points]
    pad = max(max(xs) - min(xs), max(ys) - min(ys)) * 0.06
    for axis in axes:
        axis.set_xlim(min(xs) - pad, max(xs) + pad)
        axis.set_ylim(min(ys) - pad, max(ys) + pad)
    axes[0].legend(loc="upper left", frameon=False)
    figure.suptitle(args.title, fontsize=12)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    figure.savefig(args.output, dpi=180)
    plt.close(figure)


if __name__ == "__main__":
    main()
