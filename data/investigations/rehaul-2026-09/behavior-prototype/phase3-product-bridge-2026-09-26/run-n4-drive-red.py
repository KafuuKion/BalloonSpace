#!/usr/bin/env python3
"""A distant deferred drive pair must prejoin and may never be split across committed islands."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
TEST = "SeedDeferralRetryTests/testN4DistantDeferredDrivePairPrejoinsOneIslandAndCannotBeSplit"
CASES = [
    ("func interactionGroups(boxes:", "if configuration.productIslandSeed {", "if false {",
     "n4-drive-red-no-prejoin.log"),
    ("static func separationDriveWorkByIslands", "$0.contains(term.a) && $0.contains(term.b)",
     "$0.contains(term.a)", "n4-drive-red-allow-split.log"),
]


def main() -> int:
    original = SOURCE.read_text()
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    for marker, needle, replacement, filename in CASES:
        start = original.index(marker)
        end = original.find("\n    func ", start + 1)
        block = original[start:end if end >= 0 else None]
        if block.count(needle) != 1:
            raise RuntimeError(f"expected one drive invariant target: {marker}")
        mutant = original[:start] + block.replace(needle, replacement, 1) + original[start + len(block):]
        log = Path(__file__).with_name(filename)
        try:
            SOURCE.write_text(mutant)
            with log.open("w") as output:
                result = subprocess.run(["swift", "test", "--disable-sandbox", "--filter", TEST],
                                        cwd=ROOT, env=environment, stdout=output,
                                        stderr=subprocess.STDOUT, check=False)
        finally:
            SOURCE.write_text(original)
        if result.returncode == 0 or "XCTAssert" not in log.read_text():
            print(f"drive mutant did not fail its intended assertion: {filename}", file=sys.stderr)
            return 1
    print("drive prejoin and split mutants failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
