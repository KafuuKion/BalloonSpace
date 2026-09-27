#!/usr/bin/env python3
"""Remove the frozen-island x0 box recheck and require the approaching-body gate to fail."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
LOG = Path(__file__).with_name("n4-frozen-box-red-no-recheck.log")
ORIGINAL = "if Self.boxesOverlap(path, box, margin: margin) {"
MUTANT = "if false && Self.boxesOverlap(path, box, margin: margin) {"


def main() -> int:
    original = SOURCE.read_text()
    if original.count(ORIGINAL) != 1:
        raise RuntimeError("expected exactly one frozen-island box check")
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    try:
        SOURCE.write_text(original.replace(ORIGINAL, MUTANT, 1))
        with LOG.open("w") as output:
            result = subprocess.run(
                ["swift", "test", "--disable-sandbox", "--filter",
                 "SeedDeferralRetryTests.testN4PartialSolveRetainsDistantCandidateAndChecksFrozenBox"],
                cwd=ROOT, env=environment, stdout=output, stderr=subprocess.STDOUT, check=False,
            )
    finally:
        SOURCE.write_text(original)
    log = LOG.read_text()
    if result.returncode == 0 or "XCTAssertEqual failed" not in log:
        print("N4 box mutant did not fail the approaching-body assertion", file=sys.stderr)
        return 1
    print("N4 box mutant failed the approaching-body assertion; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
