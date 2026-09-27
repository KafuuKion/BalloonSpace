#!/usr/bin/env python3
"""Compare committed per-second Q82 allocator and physical-World region states."""

import argparse
from pathlib import Path


def rows(path: Path, prefix: str):
    result = {}
    for line in path.read_text().splitlines():
        if not line.startswith(prefix + " phase="):
            continue
        fields = dict(token.split("=", 1) for token in line.split() if "=" in token)
        if "second" not in fields or "regionFills" not in fields:
            continue
        key = fields["phase"], int(fields["second"])
        result[key] = (float(fields["moles"]), [float(value) for value in fields["regionFills"].split(",")])
    return result


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--world", type=Path, required=True)
    parser.add_argument("--allocator", type=Path, required=True)
    parser.add_argument("--tolerance", type=float, default=1e-8)
    args = parser.parse_args()
    world = rows(args.world, "Q82_CYCLE")
    allocator = rows(args.allocator, "Q82_ALLOC_CYCLE")
    common = sorted(world.keys() & allocator.keys())
    assert common, "no matching committed seconds"
    max_moles = 0.0
    max_fill = 0.0
    for key in common:
        nw, fw = world[key]
        na, fa = allocator[key]
        assert len(fw) == len(fa), f"region count differs at {key}"
        max_moles = max(max_moles, abs(nw - na))
        max_fill = max(max_fill, *(abs(a - b) for a, b in zip(fw, fa)))
        print(f"phase={key[0]} second={key[1]} moleDelta={abs(nw - na):.17g} maxRegionFillDelta={max(abs(a - b) for a, b in zip(fw, fa)):.17g}")
    print(f"SUMMARY compared={len(common)} worldRows={len(world)} allocatorRows={len(allocator)} maxMoleDelta={max_moles:.17g} maxRegionFillDelta={max_fill:.17g}")
    if max_moles > args.tolerance or max_fill > args.tolerance:
        raise SystemExit(f"comparison exceeds tolerance {args.tolerance}")


if __name__ == "__main__":
    main()
