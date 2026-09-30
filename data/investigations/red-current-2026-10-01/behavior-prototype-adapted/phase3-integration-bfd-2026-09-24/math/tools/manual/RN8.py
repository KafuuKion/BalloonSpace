# RN8 (Newton cap, review N2): the segment's extendedOuterIterations leaves out the island solves a merge replaced
# (superseded). Named NB4 (its merge chain extends on the superseded [0, 1] solve).
FILE = "World.swift"
REPLACEMENTS = [(
    "        diagnostic.extendedOuterIterations = solution.islandSolves.reduce(0) { $0 + max(0, $1.outerIterations - configuration.outerIterationBudget) }\n",
    "        diagnostic.extendedOuterIterations = solution.islandSolves.filter { !$0.superseded }.reduce(0) { $0 + max(0, $1.outerIterations - configuration.outerIterationBudget) }\n")]
