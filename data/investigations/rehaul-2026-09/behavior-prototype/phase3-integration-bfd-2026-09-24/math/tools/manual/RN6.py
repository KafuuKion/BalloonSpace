# RN6 (Newton cap, review N1): the default outer cap back to the design's 32 (orchestrator's ruling 16 took it to 64 because
# at 32 W72, beyond W23, W51 and W66, needs the exhausted cap split to depth 3). Named W23 (the fast segment exhausts the
# cap at depth 2) and W72 (its first piece splits).
FILE = "World.swift"
REPLACEMENTS = [("    var outerIterationCap: Int = 64\n", "    var outerIterationCap: Int = 32\n")]
