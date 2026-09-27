#!/usr/bin/env python3
"""A missing variable-mass row must break the paired plain-gas residual control."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
TEST = "SeedDeferralRetryTests/testN4GasMassResidualMatchesUnchangedGasAndPlainControls"
CASES = [
    ("islandEnergy[row].massAccretionLoss = group.reduce(0.0) { $0 + gasMass.byBody[$1].loss }",
     "islandEnergy[row].massAccretionLoss = 0.0", "n4-gas-residual-red-loss.log"),
    ("islandEnergy[row].massOutflowKinetic = group.reduce(0.0) { $0 + gasMass.byBody[$1].outflow }",
     "islandEnergy[row].massOutflowKinetic = 0.0", "n4-gas-residual-red-outflow.log"),
]


def main() -> int:
    original = SOURCE.read_text()
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    for needle, replacement, filename in CASES:
        if original.count(needle) != 1:
            raise RuntimeError(f"expected one variable-mass target: {needle}")
        log = Path(__file__).with_name(filename)
        try:
            SOURCE.write_text(original.replace(needle, replacement, 1))
            with log.open("w") as output:
                result = subprocess.run(["swift", "test", "--disable-sandbox", "--filter", TEST],
                                        cwd=ROOT, env=environment, stdout=output,
                                        stderr=subprocess.STDOUT, check=False)
        finally:
            SOURCE.write_text(original)
        if result.returncode == 0 or "XCTAssert" not in log.read_text():
            print(f"gas residual mutant did not fail its intended assertion: {filename}", file=sys.stderr)
            return 1
    print("gas residual mutants failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
