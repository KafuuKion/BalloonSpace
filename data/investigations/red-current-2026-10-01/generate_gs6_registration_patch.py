#!/usr/bin/env python3
"""Generate a review-only unified diff from the frozen GS6 WorldTests source."""

from difflib import unified_diff
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SOURCE = ROOT / "data/investigations/red-current-2026-10-01/behavior-prototype/WorldTests.swift"
OUTPUT = ROOT / "data/investigations/red-current-2026-10-01/gs6-registration-harness-fix-v3.diff"

replacements = [
    (
        "    // area goal of the same asset on 5 fills (1e-12, the inflation reference interpolates the same keyframes); donut (six\n"
        "    // chambers) is refused.\n",
        "    // area goal of the same asset on 5 fills (1e-12, the inflation reference interpolates the same keyframes); donut's six\n"
        "    // legacy sector regions register as one shared World2 gas cell (Q63).\n",
    ),
    (
        "    var refused = false\n"
        "    do { _ = try WorldGasRegistration.load(url: assets.appendingPathComponent(\"donut.balloonmesh\")) } catch WorldGasRegistrationError.multipleChambers(let count) { refused = count == 6 }\n"
        "    try expect(refused, \"a six-chamber asset must be refused (P3-D2)\")\n",
        "    let donutURL = assets.appendingPathComponent(\"donut.balloonmesh\")\n"
        "    let donut = try WorldGasRegistration.load(url: donutURL)\n"
        "    try expect(donut.regions.filter { !$0.isThroat }.count == 6, \"donut must retain its six legacy sector regions\")\n"
        "    try expect(donut.chamberLoops?.count == 2, \"donut's six sectors must share the two-loop annulus gas response\")\n"
        "\n"
        "    // Negative control: preserve the six-chamber rejection boundary for a generic asset. Reuse the real donut geometry\n"
        "    // in memory, changing only its shape discriminator so the Q63 donut exception cannot match.\n"
        "    let donutJSON = try JSONSerialization.jsonObject(with: Data(contentsOf: donutURL))\n"
        "    guard var genericMultiChamberJSON = donutJSON as? [String: Any] else {\n"
        "        throw TestFailure.assertion(\"donut asset JSON must be an object for the generic multi-chamber negative control\")\n"
        "    }\n"
        "    genericMultiChamberJSON[\"shape\"] = \"six-chamber-negative-control\"\n"
        "    let genericMultiChamberData = try JSONSerialization.data(withJSONObject: genericMultiChamberJSON)\n"
        "    let genericMultiChamber = try JSONDecoder().decode(GasMeshFile.self, from: genericMultiChamberData)\n"
        "    var genericMultiChamberRejected = false\n"
        "    do {\n"
        "        _ = try WorldGasRegistration.make(file: genericMultiChamber)\n"
        "    } catch WorldGasRegistrationError.multipleChambers(let count) {\n"
        "        genericMultiChamberRejected = count == 6\n"
        "    }\n"
        "    try expect(genericMultiChamberRejected, \"a generic six-chamber asset must be refused\")\n",
    ),
    (
        '        print("\\(label) constantsRel=\\(worstConstant) inverse=\\(worstInverse) areaGoalRel=\\(worstGoal) donutRefused=\\(refused) stretchLowMaxAbs=\\(worstLowStretch) stretchHighMinRelBelowChamber=\\(minHighStretchDifference) lambda1Rel=\\(worstLambda1) lambda1Max=\\(maxLambda1) interiorKinks=\\(interiorKinks) INFO roundHermiteBandMaxRel=\\(bandDifference) roundKinkSlopeRel=\\(kinkSlope)")\n',
        '        print("\\(label) constantsRel=\\(worstConstant) inverse=\\(worstInverse) areaGoalRel=\\(worstGoal) donutSectors=\\(donut.regions.filter { !$0.isThroat }.count) donutLoops=\\(donut.chamberLoops?.count ?? 0) genericMultiChamberRejected=\\(genericMultiChamberRejected) stretchLowMaxAbs=\\(worstLowStretch) stretchHighMinRelBelowChamber=\\(minHighStretchDifference) lambda1Rel=\\(worstLambda1) lambda1Max=\\(maxLambda1) interiorKinks=\\(interiorKinks) INFO roundHermiteBandMaxRel=\\(bandDifference) roundKinkSlopeRel=\\(kinkSlope)")\n',
    ),
    (
        '        print("GS6 constantsRel=\\(worstConstant) inverse=\\(worstInverse) areaGoalRel=\\(worstGoal) donutRefused=\\(refused) INFO roundHermiteBandMaxRel=\\(bandDifference) roundKinkSlopeRel=\\(kinkSlope)")\n',
        '        print("GS6 constantsRel=\\(worstConstant) inverse=\\(worstInverse) areaGoalRel=\\(worstGoal) donutSectors=\\(donut.regions.filter { !$0.isThroat }.count) donutLoops=\\(donut.chamberLoops?.count ?? 0) genericMultiChamberRejected=\\(genericMultiChamberRejected) INFO roundHermiteBandMaxRel=\\(bandDifference) roundKinkSlopeRel=\\(kinkSlope)")\n',
    ),
]

original = SOURCE.read_text()
updated = original
for old, new in replacements:
    count = updated.count(old)
    if count != 1:
        raise SystemExit(f"Expected exactly one occurrence, found {count}: {old[:100]!r}")
    updated = updated.replace(old, new, 1)

diff = unified_diff(
    original.splitlines(keepends=True),
    updated.splitlines(keepends=True),
    fromfile="a/data/investigations/red-current-2026-10-01/behavior-prototype/WorldTests.swift",
    tofile="b/data/investigations/red-current-2026-10-01/behavior-prototype/WorldTests.swift",
    n=3,
)
OUTPUT.write_text("".join(diff))
print(f"wrote {OUTPUT}")
