#!/usr/bin/env python3
"""Compare committed Q82 checkpoints before the optional seed retry is used."""

from __future__ import annotations

import argparse
import math
from pathlib import Path


def fields(line: str) -> dict[str, str]:
    return dict(part.split("=", 1) for part in line.split() if "=" in part)


def checkpoints(path: Path) -> dict[tuple[str, int], dict[str, str]]:
    result: dict[tuple[str, int], dict[str, str]] = {}
    for line in path.read_text().splitlines():
        if not line.startswith("Q82_CYCLE phase="):
            continue
        row = fields(line)
        key = (row["phase"], int(row["second"]))
        if key in result:
            raise ValueError(f"{path}: duplicate checkpoint {key}")
        result[key] = row
    return result


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("baseline", type=Path)
    parser.add_argument("candidate", type=Path)
    args = parser.parse_args()
    baseline = checkpoints(args.baseline)
    candidate = checkpoints(args.candidate)
    common = [key for key in baseline if key in candidate]
    if not common:
        raise ValueError("no matching committed checkpoints")
    exact_fields = ("moles", "regionFills", "fillMin", "fillMax", "triangleDelta", "triangleResidual")
    numeric_fields = ("ledgerRatio", "ledgerResidual", "eventWork", "kineticPeak",
                      "cumulativeEvent", "cumulativeInput", "cumulativeDissipation")
    max_abs = {name: 0.0 for name in numeric_fields}
    max_rel = {name: 0.0 for name in numeric_fields}
    for key in common:
        old, new = baseline[key], candidate[key]
        for name in exact_fields:
            if old.get(name) != new.get(name):
                raise ValueError(f"{key}: {name} differs")
        if len(old["regionFills"].split(",")) != 44:
            raise ValueError(f"{key}: expected 44 regions")
        if int(new.get("cumulativeTriangleSeedRetries", "-1")) != 0:
            raise ValueError(f"{key}: retry already used")
        for name in numeric_fields:
            a, b = float(old[name]), float(new[name])
            if not (math.isfinite(a) and math.isfinite(b)):
                raise ValueError(f"{key}: nonfinite {name}")
            difference = abs(a - b)
            max_abs[name] = max(max_abs[name], difference)
            max_rel[name] = max(max_rel[name], difference / max(abs(a), abs(b), 1e-12))
    print(f"CHECKPOINTS count={len(common)} first={common[0]} last={common[-1]} "
          f"exact={','.join(exact_fields)} retryUsed=0")
    for name in numeric_fields:
        print(f"DRIFT field={name} maxAbs={max_abs[name]:.12g} maxRelative={max_rel[name]:.12g}")
    print(f"BASELINE_EXTRA count={len(baseline) - len(common)} CANDIDATE_EXTRA count={len(candidate) - len(common)}")


if __name__ == "__main__":
    main()
