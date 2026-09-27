#!/usr/bin/env python3
"""Window pending-energy rows must reach the owning island exactly once."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
CASES = [
    ("islandEnergy[row].resampleEnergy += externalEnergy(",
     "islandEnergy[row].resampleEnergy += 0.0 * externalEnergy(",
     "SeedDeferralRetryTests/testN4WindowIntervalResplitJumpBelongsToItsIsland",
     "n4-window-red-interval-resplit.log"),
    ("islandEnergy[row].resampleEnergy += pendingWindowResampleByBody.reduce(0.0) { $0 + $1[body] }",
     "islandEnergy[row].resampleEnergy += 0.0",
     "SeedDeferralRetryTests/testN4StreamedWindowResampleSourceBelongsToItsBody",
     "n4-window-red-stream-resample.log"),
    ("islandEnergy[row].releaseEnergy += pendingWindowReleaseByBody[body]",
     "islandEnergy[row].releaseEnergy += 0.0",
     "SeedDeferralRetryTests/testN4WindowRemovalReleaseBelongsToItsBodyAndIsland",
     "n4-window-red-removal-release.log"),
    ("islandEnergy[row].separationRelease += pendingWindowSeparationReleaseByBody[body]",
     "islandEnergy[row].separationRelease += 0.0",
     "SeedDeferralRetryTests/testN4RemovedDeferredWindowSeparationReleaseBelongsToOverlappedBody",
     "n4-window-red-separation-release.log"),
    ("islandEnergy[row].separationAdmission += windowSeparationEnergy(",
     "islandEnergy[row].separationAdmission += 0.0 * windowSeparationEnergy(",
     "SeedDeferralRetryTests/testN4InsertedWindowSeparationSourceBelongsToOverlappedBody",
     "n4-window-red-inserted-separation.log"),
]


def main() -> int:
    original = SOURCE.read_text()
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    selected = [case for case in CASES if not sys.argv[1:] or case[3] in sys.argv[1:]]
    for needle, replacement, test, filename in selected:
        if original.count(needle) != 1:
            raise RuntimeError(f"expected one window-ledger target: {needle}")
        log = Path(__file__).with_name(filename)
        try:
            SOURCE.write_text(original.replace(needle, replacement, 1))
            with log.open("w") as output:
                result = subprocess.run(["swift", "test", "--disable-sandbox", "--filter", test],
                                        cwd=ROOT, env=environment, stdout=output,
                                        stderr=subprocess.STDOUT, check=False)
        finally:
            SOURCE.write_text(original)
        if result.returncode == 0 or "XCTAssert" not in log.read_text():
            print(f"window-ledger mutant did not fail its intended assertion: {filename}", file=sys.stderr)
            return 1
    print("window-ledger mutants failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
