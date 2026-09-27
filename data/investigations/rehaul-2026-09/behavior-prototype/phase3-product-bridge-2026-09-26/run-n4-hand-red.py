#!/usr/bin/env python3
"""Hand anchors and orientation holds must both respect island membership."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
CASES = [
    ("func handRecord(x0: [[Vec2]]", "for b in selected {", "for b in bodies.indices {",
     "SeedDeferralRetryTests/testN4IslandLedgerPartitionsHandDampingAndTargetWork",
     "n4-hand-red-global-anchor.log"),
    ("func orientationRecord(x0: [[Vec2]]", "for b in bodyIndices ?? Array(bodies.indices) {",
     "for b in bodies.indices {",
     "SeedDeferralRetryTests/testN4IslandLedgerPartitionsOrientationHoldWorkAndDamping",
     "n4-hand-red-global-orientation.log"),
]


def main() -> int:
    original = SOURCE.read_text()
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    for marker, needle, replacement, test, filename in CASES:
        start = original.index(marker)
        end = original.find("\n    func ", start + 1)
        block = original[start:end if end >= 0 else None]
        if block.count(needle) != 1:
            raise RuntimeError(f"expected exactly one island selector in {marker}")
        mutant = original[:start] + block.replace(needle, replacement, 1) + original[start + len(block):]
        log = Path(__file__).with_name(filename)
        try:
            SOURCE.write_text(mutant)
            with log.open("w") as output:
                result = subprocess.run(["swift", "test", "--disable-sandbox", "--filter", test],
                                        cwd=ROOT, env=environment, stdout=output,
                                        stderr=subprocess.STDOUT, check=False)
        finally:
            SOURCE.write_text(original)
        if result.returncode == 0 or "XCTAssert" not in log.read_text():
            print(f"hand mutant did not fail its intended assertion: {filename}", file=sys.stderr)
            return 1
    print("hand island mutants failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
