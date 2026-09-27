#!/usr/bin/env python3
"""Invert the opt-in retry gate and require the real-window dynamic test to turn red."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World2FixedScene.swift"
LOG = Path(__file__).with_name("q79-retry-red-disabled-gate.log")
ORIGINAL = "        if enabled {\n            result = world.step"
MUTANT = "        if !enabled {\n            result = world.step"


def main() -> int:
    original = SOURCE.read_text()
    if original.count(ORIGINAL) != 1:
        raise RuntimeError("expected exactly one Q79 failed-segment enable gate")
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    try:
        SOURCE.write_text(original.replace(ORIGINAL, MUTANT, 1))
        with LOG.open("w") as output:
            result = subprocess.run(
                ["swift", "test", "--disable-sandbox", "--filter",
                 "SeedDeferralRetryTests.testRealWindowFailureSelectsAndCommitsOneDeferredPair"],
                cwd=ROOT, env=environment, stdout=output, stderr=subprocess.STDOUT, check=False,
            )
    finally:
        SOURCE.write_text(original)
    log = LOG.read_text()
    if result.returncode == 0 or "XCTAssertTrue failed" not in log:
        print("Q79 retry mutant did not fail the real-window assertion", file=sys.stderr)
        return 1
    print("Q79 retry mutant failed the real-window assertion; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
