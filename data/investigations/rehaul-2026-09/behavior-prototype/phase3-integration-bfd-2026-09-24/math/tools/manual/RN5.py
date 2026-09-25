# RN5 (Newton cap, design 5.3): `extendedOuterIterations` counts only the last island solve of the segment. Named NB4 (its
# P-STRUCT 3 fixture extends on islands other than the last).
FILE = "World.swift"
REPLACEMENTS = [(
    "        diagnostic.extendedOuterIterations = solution.islandSolves.reduce(0) { $0 + max(0, $1.outerIterations - configuration.outerIterationBudget) }\n",
    "        diagnostic.extendedOuterIterations = max(0, (solution.islandSolves.last?.outerIterations ?? 0) - configuration.outerIterationBudget)\n")]
