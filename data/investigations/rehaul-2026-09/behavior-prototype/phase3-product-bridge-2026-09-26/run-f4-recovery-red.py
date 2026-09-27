#!/usr/bin/env python3
"""F4 recovery must be wired to an accepted partial piece and defer existing body pairs."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
TEST = "SeedDeferralRetryTests/testF4ExperimentalBoundaryRecoveryIsSingleBodyAndBooksOneJump"
CASES = [
    ("let recovery = partialCandidate ? trial.applyRecoveryIfNeeded() : nil",
     "let recovery: RecoveryEvent? = nil", "f4-recovery-red-no-boundary-event.log"),
    ("candidate.pairFilter.bodyAdmitted[b][other] = false",
     "candidate.pairFilter.bodyAdmitted[b][other] = true", "f4-recovery-red-keep-body-pair.log"),
]


def main() -> int:
    original = SOURCE.read_text()
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    for needle, mutant, filename in CASES:
        if original.count(needle) != 1:
            raise RuntimeError(f"expected exactly one F4 target: {filename}")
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
            print(f"F4 mutant did not fail its intended assertion: {filename}", file=sys.stderr)
            return 1
    print("F4 recovery mutants failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
