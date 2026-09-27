#!/usr/bin/env python3
"""Disable the opt-in deeper split and require its depth/budget gate to turn red."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
LOG = Path(__file__).with_name("f1-budget-red-no-deepening.log")
ORIGINAL = "let productSplit = configuration.maxSplitDepth == 3 && splitDepth >= 3 && splitDepth < 6"
MUTANT = "let productSplit = configuration.maxSplitDepth != 3 && splitDepth >= 3 && splitDepth < 6"


def main() -> int:
    original = SOURCE.read_text()
    if original.count(ORIGINAL) != 1:
        raise RuntimeError("expected exactly one F1 extension gate")
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    try:
        SOURCE.write_text(original.replace(ORIGINAL, MUTANT, 1))
        with LOG.open("w") as output:
            result = subprocess.run(
                ["swift", "test", "--disable-sandbox", "--filter",
                 "SeedDeferralRetryTests.testExplicitF1BudgetDeepensOnlyWithinItsCap"],
                cwd=ROOT, env=environment, stdout=output, stderr=subprocess.STDOUT, check=False,
            )
    finally:
        SOURCE.write_text(original)
    log = LOG.read_text()
    if result.returncode == 0 or "XCTAssertEqual failed" not in log:
        print("F1 budget mutant did not fail the depth assertion", file=sys.stderr)
        return 1
    print("F1 budget mutant failed the depth assertion; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
