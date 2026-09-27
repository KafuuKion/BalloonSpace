#!/usr/bin/env python3
"""A retreat hold on one body must not be assigned to another island."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
LOG = Path(__file__).with_name("n4-retreat-hold-red-global.log")
NEEDLE = "guard bodyIndices?.contains(term.body) ?? true else { return total }"
MUTANT = "guard true else { return total }"


def main() -> int:
    original = SOURCE.read_text()
    if original.count(NEEDLE) != 1:
        raise RuntimeError("expected one retreat hold island selector")
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    try:
        SOURCE.write_text(original.replace(NEEDLE, MUTANT, 1))
        with LOG.open("w") as output:
            result = subprocess.run([
                "swift", "test", "--disable-sandbox", "--filter",
                "SeedDeferralRetryTests/testN4IslandLedgerPartitionsRigidRetreatHoldDissipation"
            ], cwd=ROOT, env=environment, stdout=output, stderr=subprocess.STDOUT, check=False)
    finally:
        SOURCE.write_text(original)
    if result.returncode == 0 or "XCTAssert" not in LOG.read_text():
        print("retreat hold mutant did not fail its intended assertion", file=sys.stderr)
        return 1
    print("retreat hold island mutant failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
