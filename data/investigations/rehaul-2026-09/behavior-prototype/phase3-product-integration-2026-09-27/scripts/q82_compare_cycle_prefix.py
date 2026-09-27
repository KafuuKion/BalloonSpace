#!/usr/bin/env python3
"""Compare the first six charge seconds in two Q82 notes-cycle logs."""

from __future__ import annotations

import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
OLD_LOG = ROOT / "math/q82-notes-failure-replay-progress.log"
NEW_LOG = ROOT / "math/q82-notes-objective-full-cycle-progress.log"
METRICS = ("triangleDelta", "ledgerRatio", "kineticPeak", "eventWork")


def parse_fields(line: str) -> dict[str, str]:
    return dict(re.findall(r"([A-Za-z][A-Za-z0-9]*)=([^\s]+)", line))


def first_cycle_charge_prefix(path: Path) -> dict[int, dict[str, str]]:
    rows: dict[int, dict[str, str]] = {}
    in_first_cycle = False
    for line_number, line in enumerate(path.read_text().splitlines(), 1):
        if line.startswith("Q82_CYCLE_BEGIN"):
            if in_first_cycle:
                break
            in_first_cycle = True
            continue
        if not in_first_cycle or not line.startswith("Q82_CYCLE "):
            continue
        fields = parse_fields(line)
        if fields.get("phase") != "charge":
            continue
        try:
            second = int(fields["second"])
        except (KeyError, ValueError):
            continue
        if 1 <= second <= 6:
            if second in rows:
                raise ValueError(f"{path}:{line_number}: duplicate charge second {second} in first cycle")
            fields["_line"] = str(line_number)
            rows[second] = fields
    if set(rows) != set(range(1, 7)):
        raise ValueError(f"{path}: first cycle has charge seconds {sorted(rows)}, expected 1..6")
    return rows


def main() -> int:
    old = first_cycle_charge_prefix(OLD_LOG)
    new = first_cycle_charge_prefix(NEW_LOG)
    print("scope=first Q82 cycle; phase=charge; seconds=1..6")
    print("second\told_triangleDelta\tnew_triangleDelta\told_ledgerRatio\tnew_ledgerRatio\told_kineticPeak\tnew_kineticPeak\told_eventWork\tnew_eventWork\tmoles_exact\tregionFills_exact\tregionFills_count")
    exact = True
    for second in range(1, 7):
        a, b = old[second], new[second]
        counts = (len(a.get("regionFills", "").split(",")), len(b.get("regionFills", "").split(",")))
        moles_equal = a.get("moles") == b.get("moles")
        fills_equal = a.get("regionFills") == b.get("regionFills")
        exact &= moles_equal and fills_equal and counts == (44, 44)
        vals = [str(second)]
        for key in METRICS:
            if key not in a or key not in b:
                raise ValueError(f"second {second}: missing metric {key}")
            vals.extend((a[key], b[key]))
        vals.extend(("yes" if moles_equal else "no", "yes" if fills_equal else "no", f"{counts[0]}/{counts[1]}"))
        print("\t".join(vals))
    print(f"exact_moles_and_regionFills={str(exact).lower()} (raw numeric text; expected 44 values per row)")
    return 0 if exact else 1


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, ValueError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        raise SystemExit(2)
