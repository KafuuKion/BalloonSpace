#!/usr/bin/env python3
"""Compare the recorded Q82 finite-difference material sensitivities at two steps."""

from __future__ import annotations

import argparse
from pathlib import Path


def read(path: Path) -> tuple[dict[str, str], list[tuple[int, float, float, float]]]:
    rows = [line for line in path.read_text().splitlines()
            if line.startswith("Q82_INITIAL_EVENT_SENSITIVITY ")]
    if len(rows) != 1:
        raise ValueError(f"{path}: expected one sensitivity row, found {len(rows)}")
    fields = dict(part.split("=", 1) for part in rows[0].split()[1:] if "=" in part)
    top = [tuple((int(parts[0]), *map(float, parts[1:])))
           for item in fields["topAbsContributions"].split(",")
           if (parts := item.split(":"))]
    return fields, top


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("first", type=Path)
    parser.add_argument("second", type=Path)
    args = parser.parse_args()
    a, top_a = read(args.first)
    b, top_b = read(args.second)
    if a["anchor"] != b["anchor"] or [x[0] for x in top_a] != [x[0] for x in top_b]:
        raise ValueError("anchor or ranked region IDs changed")
    pressure_diff = max(abs(x[1] - y[1]) for x, y in zip(top_a, top_b))
    contribution_diff = max(abs(x[3] - y[3]) for x, y in zip(top_a, top_b))
    estimate_diff = abs(float(a["directionalLinearEstimate"]) - float(b["directionalLinearEstimate"]))
    print(f"SENSITIVITY_COMPARE steps={a.get('requestedStep', '1e-8')},{b['requestedStep']} "
          f"anchor={a['anchor']} rankedRegions={','.join(str(x[0]) for x in top_a)} "
          f"maxTopPressureDifference={pressure_diff:.12g} "
          f"maxTopContributionDifference={contribution_diff:.12g} "
          f"directionalEstimateDifference={estimate_diff:.12g}")


if __name__ == "__main__":
    main()
