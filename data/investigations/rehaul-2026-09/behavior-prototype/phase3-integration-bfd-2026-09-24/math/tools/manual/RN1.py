# RN1 (Newton cap, design 5.3): the old rule restored: the loop stops at the nominal budget B and a solve that has not
# converged by then returns `completed` and is committed as before. Named NB1 (FD5 frame 75 stops) and NB3.
FILE = "World.swift"
REPLACEMENTS = [
    ("        for outerIteration in 0..<configuration.outerIterationCap {\n",
     "        for outerIteration in 0..<configuration.outerIterationBudget {\n"),
    ("        if stopReason == .completed && !configuration.commitAtCap { stopReason = .outerBudgetExhausted }\n", ""),
]
