import sys
root = sys.argv[1]
p = root + '/Sources/BalloonCore/ContactSolver.swift'
s = open(p).read()
a = """            guard tests >= parallelNearestEdgeMinTests, workers > 1, candidates.count > 1, !PhysicsWorld.tempNoIntr else {"""
b = """            guard PhysicsWorld.parallelBodyStages, tests >= parallelNearestEdgeMinTests, workers > 1, candidates.count > 1,
                  !PhysicsWorld.tempNoIntr else {"""
assert s.count(a) == 1
s = s.replace(a, b)
a = """    /// workers in contiguous row ranges of about equal edge count with the same per-row result."""
b = """    /// workers (with `PhysicsWorld.parallelBodyStages`) in contiguous row ranges of about equal edge
    /// count, with the same per-row result."""
assert s.count(a) == 1
s = s.replace(a, b)
open(p, 'w').write(s)
print("ok")
