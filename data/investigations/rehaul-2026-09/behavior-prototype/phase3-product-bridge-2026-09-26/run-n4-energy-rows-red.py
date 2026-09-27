#!/usr/bin/env python3
"""Jet, variable mass and F4 reconstruction must close their N4 island rows."""

import os
from pathlib import Path
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[5]
SOURCE = ROOT / "Sources/BalloonWorld2/World.swift"
CASES = [
    ("""islandEnergy[row].jetWork = islandEnergy[row].jetAirWork + jetTerms.reduce(0.0) {
                $0 + (group.contains($1.body) ? $1.work(start: x0[$1.body], end: x[$1.body]) : 0.0)
            }""",
     "islandEnergy[row].jetWork = 0.0",
     "SeedDeferralRetryTests/testN4PartialPiecePartitionsRealNozzleJetWork",
     "n4-energy-red-jet.log"),
    ("islandEnergy[row].massAccretionLoss = group.reduce(0.0) { $0 + gasMass.byBody[$1].loss }",
     "islandEnergy[row].massAccretionLoss = 0.0",
     "SeedDeferralRetryTests/testN4PartialPiecePartitionsBothVariableMassRows",
     "n4-energy-red-mass-accretion.log"),
    ("islandEnergy[row].massOutflowKinetic = group.reduce(0.0) { $0 + gasMass.byBody[$1].outflow }",
     "islandEnergy[row].massOutflowKinetic = 0.0",
     "SeedDeferralRetryTests/testN4PartialPiecePartitionsBothVariableMassRows",
     "n4-energy-red-mass-outflow.log"),
    ("islandEnergy[row].recoveryEnergy = jump",
     "islandEnergy[row].recoveryEnergy = 0.0",
     "SeedDeferralRetryTests/testF4ExperimentalBoundaryRecoveryIsSingleBodyAndBooksOneJump",
     "n4-energy-red-recovery.log"),
    ("let committed = bodies[b].kernel.state",
     "let committed = trial.bodies[b].kernel.state",
     "SeedDeferralRetryTests/testN4PartialPiecePartitionsBothVariableMassRows",
     "n4-energy-red-kinetic-start.log"),
]


def main() -> int:
    original = SOURCE.read_text()
    environment = os.environ.copy()
    environment["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-clang-cache"
    environment["SWIFT_MODULE_CACHE_PATH"] = "/private/tmp/balloonspace-q79-swift-cache"
    selected = [case for case in CASES if not sys.argv[1:] or case[3] in sys.argv[1:]]
    for needle, replacement, test, filename in selected:
        if original.count(needle) != 1:
            raise RuntimeError(f"expected one energy-row target: {needle}")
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
            print(f"energy-row mutant did not fail its intended assertion: {filename}", file=sys.stderr)
            return 1
    print("energy-row mutants failed; source restored")
    return 0


if __name__ == "__main__":
    sys.exit(main())
