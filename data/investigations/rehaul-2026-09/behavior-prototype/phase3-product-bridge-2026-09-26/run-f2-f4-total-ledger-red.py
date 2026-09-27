#!/usr/bin/env python3
"""The F2 held kinetic loss and F4 recovery jump must enter the total ledger once."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
CASES = [
    ("return frozenIslands.isEmpty ? ordinary : ordinary + heldKineticLoss",
     "return ordinary", "SeedDeferralRetryTests/testN4OptInPartialPieceHoldsOnlyFailedIslandAndClosesKineticRows",
     "f2-ledger-red-drop-held-loss.log"),
    ("return recoveredBody != nil ? driven + recoveryEnergy : driven",
     "return driven", "SeedDeferralRetryTests/testF4ExperimentalBoundaryRecoveryIsSingleBodyAndBooksOneJump",
     "f4-ledger-red-drop-recovery-work.log"),
]


def main() -> int:
    original = SOURCE.read_text()
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    for needle, mutant, test, filename in CASES:
        if original.count(needle) != 1:
            raise RuntimeError(f"expected exactly one ledger target: {filename}")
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
            print(f"ledger mutant did not fail its intended assertion: {filename}", file=sys.stderr)
            return 1
    print("F2/F4 total-ledger mutants failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
