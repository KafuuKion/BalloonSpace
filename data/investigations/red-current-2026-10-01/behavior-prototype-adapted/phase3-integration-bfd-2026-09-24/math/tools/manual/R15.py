# R15 (P3-B): the second half of a split piece runs with the whole h. The ACD diff's line pair, with the `failed: &failed`
# argument 808333c added to every `advancePiece` call (the changed lines differ from the ACD diff only by that argument).
FILE = "World.swift"
REPLACEMENTS = [(
    "            return advancePiece(h: 0.5 * h, gravity: gravity, splitDepth: splitDepth + 1, segments: &segments, splits: &splits, failed: &failed)\n",
    "            return advancePiece(h: h, gravity: gravity, splitDepth: splitDepth + 1, segments: &segments, splits: &splits, failed: &failed)\n")]
