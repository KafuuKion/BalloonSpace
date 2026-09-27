#!/usr/bin/env python3
"""Render committed Q82 boundary positions as a geometry diagnostic."""

import argparse
import json
import math
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("input", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--align-rigid", action="store_true",
                        help="remove the best-fit translation and rotation against frame zero")
    args = parser.parse_args()
    raw = json.loads(args.input.read_text())
    frames = raw["frames"]
    boundary_count = raw["boundaryCount"]
    if [frame["piece"] for frame in frames] != [0, 60, 120]:
        raise ValueError("expected committed frames 0, 60, 120")
    boundaries = []
    for frame in frames:
        vertices = frame["vertices"]
        if len(vertices) != boundary_count:
            raise ValueError("boundary count mismatch")
        boundaries.append(([point["x"] for point in vertices], [point["y"] for point in vertices]))
    rotations = [0.0] * len(boundaries)
    if args.align_rigid:
        start_x, start_y = boundaries[0]
        start_center = (sum(start_x) / len(start_x), sum(start_y) / len(start_y))
        aligned = [boundaries[0]]
        for index, (xs, ys) in enumerate(boundaries[1:], start=1):
            center = (sum(xs) / len(xs), sum(ys) / len(ys))
            cosine_sum = sum((x - center[0]) * (x0 - start_center[0])
                             + (y - center[1]) * (y0 - start_center[1])
                             for x, y, x0, y0 in zip(xs, ys, start_x, start_y))
            sine_sum = sum((x - center[0]) * (y0 - start_center[1])
                           - (y - center[1]) * (x0 - start_center[0])
                           for x, y, x0, y0 in zip(xs, ys, start_x, start_y))
            angle = math.atan2(sine_sum, cosine_sum)
            rotations[index] = angle * 180 / math.pi
            cos_angle, sin_angle = math.cos(angle), math.sin(angle)
            aligned.append((
                [cos_angle * (x - center[0]) - sin_angle * (y - center[1]) + start_center[0]
                 for x, y in zip(xs, ys)],
                [sin_angle * (x - center[0]) + cos_angle * (y - center[1]) + start_center[1]
                 for x, y in zip(xs, ys)],
            ))
        boundaries = aligned
    all_x = [x for frame in boundaries for x in frame[0]]
    all_y = [y for frame in boundaries for y in frame[1]]
    pad = max(max(all_x) - min(all_x), max(all_y) - min(all_y)) * 0.07
    xlim = (min(all_x) - pad, max(all_x) + pad)
    ylim = (min(all_y) - pad, max(all_y) + pad)
    figure, axes = plt.subplots(1, 3, figsize=(12, 6), constrained_layout=True)
    for index, (axis, (xs, ys)) in enumerate(zip(axes, boundaries)):
        axis.plot(boundaries[0][0] + boundaries[0][0][:1],
                  boundaries[0][1] + boundaries[0][1][:1],
                  color="#88909a", linestyle="--", linewidth=1.4, alpha=0.7)
        axis.fill(xs, ys, color="#ffda79", alpha=0.85)
        axis.plot(xs + xs[:1], ys + ys[:1], color="#b37a22", linewidth=1.6)
        title = f"t = {frames[index]['piece'] / 240:.2f} s"
        if args.align_rigid:
            title += f"  align {rotations[index]:+.1f}°"
        axis.set(xlim=xlim, ylim=ylim, aspect="equal", title=title)
        axis.axis("off")
    figure.suptitle("Q82 notes: committed physical boundary (dashed: initial)" +
                    ("  |  rigid motion removed" if args.align_rigid else ""), fontsize=13)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    figure.savefig(args.output, dpi=170)
    plt.close(figure)


if __name__ == "__main__":
    main()
