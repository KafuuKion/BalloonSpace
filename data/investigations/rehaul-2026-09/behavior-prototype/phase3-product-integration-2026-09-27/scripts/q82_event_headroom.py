#!/usr/bin/env python3
"""Read committed Q82 cycle checkpoints and show conditional LF12 event-work headroom."""

import argparse
from pathlib import Path


def fields(line: str) -> dict[str, str]:
    return dict(part.split("=", 1) for part in line.split() if "=" in part)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("logs", nargs="+", type=Path)
    args = parser.parse_args()
    for path in args.logs:
        print(f"INPUT path={path}")
        checkpoints = [fields(line) for line in path.read_text().splitlines()
                       if line.startswith("Q82_CYCLE phase=")]
        transport_total = 0.0
        for row in checkpoints:
            transport_total += float(row.get("transportDissipation", "0"))
            event = float(row["cumulativeEvent"])
            basis = f"phase={row['phase']} second={row['second']} cumulativeEvent={event:.12g}"
            if "cumulativeRowMagnitude" not in row:
                print(f"PREFIX {basis} allowance=unavailable")
                continue
            magnitude = float(row["cumulativeRowMagnitude"])
            allocation = float(row["cumulativeAllocationDissipation"])
            allowance = allocation + 0.05 * magnitude
            excess = max(0.0, abs(event) - allowance)
            print(f"PREFIX {basis} rowMagnitude={magnitude:.12g} allocationDissipation={allocation:.12g} "
                  f"transportDissipationSum={transport_total:.12g} "
                  f"allowanceNow={allowance:.12g} excessNow={excess:.12g} "
                  f"hypotheticalExcessIncludingTransport={max(0.0, abs(event) - allowance - transport_total):.12g} "
                  f"negativeEventNeededIfAllowanceFrozen={excess:.12g} "
                  f"additionalRowNeededIfEventFrozen={excess / 0.05:.12g}")
        print(f"CHECKPOINTS count={len(checkpoints)} complete={any(line.startswith('Q82_CYCLE_END') for line in path.read_text().splitlines())}")


if __name__ == "__main__":
    main()
