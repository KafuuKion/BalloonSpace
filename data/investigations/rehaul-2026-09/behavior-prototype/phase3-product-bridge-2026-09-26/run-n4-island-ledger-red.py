#!/usr/bin/env python3
"""The nonzero grab work must be attributed to its own island only."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
NEEDLE = "bodyIndices: group)\n            let drag = group.reduce"
MUTANT = "bodyIndices: nil)\n            let drag = group.reduce"


def main() -> int:
    original = SOURCE.read_text()
    if original.count(NEEDLE) != 1:
        raise RuntimeError("expected exactly one island input-work target")
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    log = Path(__file__).with_name("n4-island-ledger-red-global-hand.log")
    try:
        SOURCE.write_text(original.replace(NEEDLE, MUTANT, 1))
        with log.open("w") as output:
            result = subprocess.run(
                ["swift", "test", "--disable-sandbox", "--filter", "SeedDeferralRetryTests/testN4IslandLedgerPartitionsNonzeroHandWork"],
                cwd=ROOT, env=environment, stdout=output, stderr=subprocess.STDOUT, check=False,
            )
    finally:
        SOURCE.write_text(original)
    if result.returncode == 0 or "XCTAssert" not in log.read_text():
        print("island hand-work mutant did not fail its intended assertion", file=sys.stderr)
        return 1
    print("island hand-work mutant failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
