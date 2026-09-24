#!/usr/bin/env python3
"""perf-struct arm warmfb (apply after outer): with STRUCT_WARM=1, a piece whose warm seed search fails repeats the seed
search from the true inertial target y, so the warm start can only change where Newton starts, never make a piece fail
that the cold seed would pass (it still changes numbers)."""
import sys
from common import edit

d = sys.argv[1]
edit(f"{d}/World.swift", [
("fallback", """            let seed = trial.feasibleSeed(x0: x0, y: seedTarget, from: frames0, to: frames1)""",
 """            var seed = trial.feasibleSeed(x0: x0, y: seedTarget, from: frames0, to: frames1)
            if seed.z == nil && StructOuter.warm { seed = trial.feasibleSeed(x0: x0, y: y, from: frames0, to: frames1) }"""),
])
