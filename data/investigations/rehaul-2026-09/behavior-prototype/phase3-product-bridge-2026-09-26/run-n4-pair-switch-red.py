#!/usr/bin/env python3
"""Pair-switch energy must follow the owning island exactly once."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
CASES = [
    ("let row = owners.max()", "let row = owners.min()",
     "SeedDeferralRetryTests/testN4PairSwitchesBookBodyAndExternalOwnersOnce",
     "n4-pair-red-cross-to-earlier.log"),
    ("case let .external(body, _), let .ground(body), let .wall(body, _): bodies = [body]",
     "case let .external(body, _), let .ground(body), let .wall(body, _): bodies = [0]",
     "SeedDeferralRetryTests/testN4PartialPieceBooksNonzeroWindowReleaseOnItsIsland",
     "n4-pair-red-external-to-first.log"),
]


def main() -> int:
    original = SOURCE.read_text()
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    for needle, replacement, test, filename in CASES:
        if original.count(needle) != 1:
            raise RuntimeError(f"expected one pair-switch target: {needle}")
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
            print(f"pair-switch mutant did not fail its intended assertion: {filename}", file=sys.stderr)
            return 1
    print("pair-switch owner mutants failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
