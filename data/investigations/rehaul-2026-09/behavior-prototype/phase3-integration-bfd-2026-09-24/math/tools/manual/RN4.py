# RN4 (Newton cap, design 5.3): `outerBudgetExhausted` stops the run instead of going to the split. Named NB1.
FILE = "World.swift"
REPLACEMENTS = [(
    "            guard splitDepth < configuration.maxSplitDepth else { return record }\n",
    "            guard splitDepth < configuration.maxSplitDepth && record.reason != .outerBudgetExhausted else { return record }\n")]
