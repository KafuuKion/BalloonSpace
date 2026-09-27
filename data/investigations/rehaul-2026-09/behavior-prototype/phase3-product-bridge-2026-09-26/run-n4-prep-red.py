#!/usr/bin/env python3
"""Require the grouped-seed and island-scoped acceptance gates to reject their own mutants."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
CASES = [
    (
        "var groupOutcomes: [SeedOutcome] = []\n            for group in groups {",
        "var groupOutcomes: [SeedOutcome] = []\n            for group in groups.prefix(1) {",
        "SeedDeferralRetryTests.testN4SeedPreGroupsKeepDistantBodyFeasibleWhenFirstFails",
        "n4-seed-red-skip-second.log",
    ),
    (
        "if let violation = endStateViolation(x, external: w1, bodyIndices: bodyIndices)",
        "if let violation = endStateViolation(x, external: w1)",
        "SeedDeferralRetryTests.testN4AcceptanceScopesAnInvalidDistantIsland",
        "n4-acceptance-red-global-check.log",
    ),
]


def main() -> int:
    original = SOURCE.read_text()
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    for needle, mutant, test, filename in CASES:
        if original.count(needle) != 1:
            raise RuntimeError(f"expected exactly one N4 target: {filename}")
        log = Path(__file__).with_name(filename)
        try:
            SOURCE.write_text(original.replace(needle, mutant, 1))
            with log.open("w") as output:
                result = subprocess.run(["swift", "test", "--disable-sandbox", "--filter", test],
                                        cwd=ROOT, env=environment, stdout=output,
                                        stderr=subprocess.STDOUT, check=False)
        finally:
            SOURCE.write_text(original)
        if result.returncode == 0 or "XCTAssert" not in log.read_text():
            print(f"N4 mutant did not fail its intended assertion: {filename}", file=sys.stderr)
            return 1
    print("N4 grouped-seed and island-acceptance mutants failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
