#!/usr/bin/env python3
"""The F4 counter must name the largest final Newton correction."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
NEEDLE = "? exhaustedIsland.bodies[left.offset] > exhaustedIsland.bodies[right.offset]\n                            : left.element < right.element"
MUTANT = "? exhaustedIsland.bodies[left.offset] > exhaustedIsland.bodies[right.offset]\n                            : left.element > right.element"


def main() -> int:
    original = SOURCE.read_text()
    if original.count(NEEDLE) != 1:
        raise RuntimeError("expected exactly one F4 correction-order target")
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    log = Path(__file__).with_name("f4-outer-attribution-red-smallest.log")
    try:
        SOURCE.write_text(original.replace(NEEDLE, MUTANT, 1))
        with log.open("w") as output:
            result = subprocess.run(
                ["swift", "test", "--disable-sandbox", "--filter", "SeedDeferralRetryTests/testF4OuterBudgetNamesLargestFinalCorrectionAndBreaksTiesByBody"],
                cwd=ROOT, env=environment, stdout=output, stderr=subprocess.STDOUT, check=False,
            )
    finally:
        SOURCE.write_text(original)
    if result.returncode == 0 or "XCTAssert" not in log.read_text():
        print("F4 correction-order mutant did not fail its intended assertion", file=sys.stderr)
        return 1
    print("F4 correction-order mutant failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
