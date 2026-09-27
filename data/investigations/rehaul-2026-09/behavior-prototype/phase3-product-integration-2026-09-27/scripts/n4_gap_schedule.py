#!/usr/bin/env python3
"""Reproduce the horizontal inner-face gap in N4RealRoundStressDiagnosticTests."""

import argparse
import json
from pathlib import Path


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--mesh", type=Path, required=True)
    parser.add_argument("--step-mm", type=float, required=True)
    parser.add_argument("--frames", type=int, required=True)
    args = parser.parse_args()
    asset = json.loads(args.mesh.read_text())
    outline = asset["keyframes"]["standard"][: asset["vertexCount"]]
    left = min(point["x"] for point in outline)
    right = max(point["x"] for point in outline)
    width = right - left
    # Test fixture: left window's right face is left - 2 mm, right window's left face is right + 2 mm.
    print(f"mesh={args.mesh} standard_width_m={width:.15f} initial_gap_m={width + 0.004:.15f}")
    for frame in range(1, args.frames + 1):
        gap = width + 0.004 - 2 * frame * args.step_mm / 1000
        print(f"frame={frame} gap_m={gap:.15f} gap_mm={gap * 1000:.9f} width_ratio={gap / width:.9f}")


if __name__ == "__main__":
    main()
