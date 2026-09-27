#!/usr/bin/env python3
"""Measure rigid and nonrigid motion in committed notes boundary snapshots."""

import argparse
import json
import math
from itertools import combinations
from pathlib import Path


def load(path: Path) -> dict[int, list[tuple[float, float]]]:
    raw = json.loads(path.read_text())
    required_pieces = {0, 60, 120}
    frames = {
        row["piece"]: [(point["x"], point["y"]) for point in row["vertices"]]
        for row in raw["frames"]
        if row["piece"] in required_pieces
    }
    if not required_pieces.issubset(frames) or any(
        len(points) != raw["boundaryCount"] for points in frames.values()
    ):
        raise ValueError(f"invalid boundary snapshots: {path}")
    return frames


def center(points: list[tuple[float, float]]) -> tuple[float, float]:
    return (sum(x for x, _ in points) / len(points), sum(y for _, y in points) / len(points))


def align(points: list[tuple[float, float]], start: list[tuple[float, float]]) -> tuple[list[tuple[float, float]], float, float]:
    cx, cy = center(points)
    ox, oy = center(start)
    cosine = sum((x - cx) * (u - ox) + (y - cy) * (v - oy)
                 for (x, y), (u, v) in zip(points, start))
    sine = sum((x - cx) * (v - oy) - (y - cy) * (u - ox)
               for (x, y), (u, v) in zip(points, start))
    angle = math.atan2(sine, cosine)
    ca, sa = math.cos(angle), math.sin(angle)
    aligned = [(ca * (x - cx) - sa * (y - cy) + ox,
                sa * (x - cx) + ca * (y - cy) + oy) for x, y in points]
    return aligned, math.degrees(angle), math.hypot(cx - ox, cy - oy)


def difference(a: list[tuple[float, float]], b: list[tuple[float, float]]) -> tuple[float, float]:
    if len(a) != len(b):
        raise ValueError("boundary vertex counts differ")
    distances = [math.hypot(x - u, y - v) for (x, y), (u, v) in zip(a, b)]
    return math.sqrt(sum(value * value for value in distances) / len(distances)), max(distances)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("series", nargs="+", help="label=/absolute/path/to/boundary.json")
    arguments = parser.parse_args()
    series = {}
    for specification in arguments.series:
        label, separator, filename = specification.partition("=")
        if not separator or not label or not filename:
            raise ValueError(f"expected label=path: {specification}")
        series[label] = load(Path(filename))
    first = next(iter(series.values()))[0]
    if any(frames[0] != first for frames in series.values()):
        raise ValueError("initial snapshots differ")
    aligned = {}
    for label, frames in series.items():
        for piece in (60, 120):
            points, angle, translation = align(frames[piece], first)
            aligned[label, piece] = points
            rms, maximum = difference(points, first)
            print(f"MOTION label={label} piece={piece} fittedAngleDeg={angle:.9f} "
                  f"centroidShiftMM={translation * 1000:.9f} alignedRMSMM={rms * 1000:.9f} "
                  f"alignedMaxMM={maximum * 1000:.9f}")
    for first_label, second_label in combinations(series, 2):
        for piece in (60, 120):
            rms, maximum = difference(aligned[first_label, piece], aligned[second_label, piece])
            print(f"PAIR first={first_label} second={second_label} piece={piece} "
                  f"alignedRMSMM={rms * 1000:.9f} alignedMaxMM={maximum * 1000:.9f}")


if __name__ == "__main__":
    main()
