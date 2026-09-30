# RN2 (Newton cap, design 5.3): the cap does not bind (the loop bound written as outerIterationCap * 8). Named NB4 (the FD5
# cycling solve runs past C).
FILE = "World.swift"
REPLACEMENTS = [(
    "        for outerIteration in 0..<configuration.outerIterationCap {\n",
    "        for outerIteration in 0..<configuration.outerIterationCap * 8 {\n")]
