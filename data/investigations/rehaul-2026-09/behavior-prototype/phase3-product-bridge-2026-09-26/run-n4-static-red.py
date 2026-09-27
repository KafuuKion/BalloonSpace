#!/usr/bin/env python3
"""Let a supposedly frozen island move during static re-solve and require the approach gate to fail."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
LOG = Path(__file__).with_name("n4-static-red-moving-frozen.log")
ORIGINAL = "state.inverseMasses = Array(repeating: 0.0, count: state.inverseMasses.count)"
MUTANT = "state.inverseMasses = state.inverseMasses.map { $0 } // fixed DOFs removed by red mutation"


def main() -> int:
    original = SOURCE.read_text()
    if original.count(ORIGINAL) != 1:
        raise RuntimeError("expected exactly one frozen-island fixed-DOF assignment")
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    try:
        SOURCE.write_text(original.replace(ORIGINAL, MUTANT, 1))
        with LOG.open("w") as output:
            result = subprocess.run(
                ["swift", "test", "--disable-sandbox", "--filter",
                 "SeedDeferralRetryTests.testN4StaticFrozenGeometryBlocksApproachingGrab"],
                cwd=ROOT, env=environment, stdout=output, stderr=subprocess.STDOUT, check=False,
            )
    finally:
        SOURCE.write_text(original)
    log = LOG.read_text()
    if result.returncode == 0 or "the moving island did not re-solve against fixed frozen geometry" not in log:
        print("N4 static-contact mutant did not fail the approach assertion", file=sys.stderr)
        return 1
    print("N4 static-contact mutant failed the approach assertion; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
