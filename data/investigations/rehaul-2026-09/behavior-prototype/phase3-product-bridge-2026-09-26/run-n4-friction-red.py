#!/usr/bin/env python3
"""Scoped friction loss and moving-window work must each respect island membership."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
TEST = "SeedDeferralRetryTests/testN4IslandLedgerPartitionsWindowFrictionWorkAndLoss"
CASES = [
    ("func frictionDissipation(_ frames: [WorldFrictionFrame]", "n4-friction-red-global-loss.log"),
    ("func frictionInputWork(_ frames: [WorldFrictionFrame]", "n4-friction-red-global-window-work.log"),
]
NEEDLE = "let selected = bodyIndices ?? Array(bodies.indices)"
MUTANT = "let selected = Array(bodies.indices)"


def main() -> int:
    original = SOURCE.read_text()
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    for marker, filename in CASES:
        start = original.index(marker)
        end = original.find("\n    func ", start + 1)
        block = original[start:end if end >= 0 else None]
        if block.count(NEEDLE) != 1:
            raise RuntimeError(f"expected one scoped selector in {marker}")
        mutant = original[:start] + block.replace(NEEDLE, MUTANT, 1) + original[start + len(block):]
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
            print(f"friction mutant did not fail its intended assertion: {filename}", file=sys.stderr)
            return 1
    print("friction island mutants failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
