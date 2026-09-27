#!/usr/bin/env python3
"""Gas mole and ambient pressure work must respect the requested island body set."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
TEST = "FixedSceneFrameTests/testN4GasAndPressureInputWorkPartitionByBody"
CASES = [
    ("func gasInputWork(x1: [[Vec2]], h: Double, inputs: [WorldGasPieceInput?],\n                      bodyIndices: [Int]? = nil) -> Double {\n        var work = 0.0\n        for b in bodyIndices ?? Array(bodies.indices) {",
     "func gasInputWork(x1: [[Vec2]], h: Double, inputs: [WorldGasPieceInput?],\n                      bodyIndices: [Int]? = nil) -> Double {\n        var work = 0.0\n        for b in bodies.indices {",
     "n4-gas-red-ignore-body-set.log"),
    ("var gravityWork = ledger ? 0.0 : Double.nan\n        if ledger {\n            for b in bodyIndices ?? Array(bodies.indices) {",
     "var gravityWork = ledger ? 0.0 : Double.nan\n        if ledger {\n            for b in bodies.indices {",
     "n4-medium-red-ignore-body-set.log"),
]


def main() -> int:
    original = SOURCE.read_text()
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    for needle, mutant, filename in CASES:
        if original.count(needle) != 1:
            raise RuntimeError(f"expected exactly one island work target: {filename}")
        log = Path(__file__).with_name(filename)
        try:
            SOURCE.write_text(original.replace(needle, mutant, 1))
            with log.open("w") as output:
                result = subprocess.run(["swift", "test", "--disable-sandbox", "--filter", TEST],
                                        cwd=ROOT, env=environment, stdout=output,
                                        stderr=subprocess.STDOUT, check=False)
        finally:
            SOURCE.write_text(original)
        if result.returncode == 0 or "XCTAssert" not in log.read_text():
            print(f"island work mutant did not fail its intended assertion: {filename}", file=sys.stderr)
            return 1
    print("gas and medium island-work mutants failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
