import sys
p = sys.argv[1]
src = open(p).read()
begin = src.index("\n// P3-INSTR-BEGIN")
end = src.index("// P3-INSTR-END\n") + len("// P3-INSTR-END\n")
src = src[:begin] + "\n" + src[end:]
out = []
for line in src.split("\n"):
    if "P3." in line:
        continue
    out.append(line)
src = "\n".join(out)
src = src.replace(" && !ContactSolver.p3NoReject", "")
old = """            let square = (q - p).lengthSquared   // q.distance(to: p) is the root of this
            if !ContactSolver.p3NoRoot && square >= bestSquare { continue }
            let d = square.squareRoot()
            if d < bestDist { bestDist = d; bestSquare = square; bestEdge = e; bestT = t; bestQ = q }"""
new = """            let d = q.distance(to: p)
            if d < bestDist { bestDist = d; bestEdge = e; bestT = t; bestQ = q }"""
assert old in src
src = src.replace(old, new)
old2 = """        // The squared distance of the best edge: the root is monotone, so an edge whose square is
        // not below it cannot have a smaller distance and is passed over without taking the root.
        var bestSquare = Double.infinity
"""
assert old2 in src
src = src.replace(old2, "")
assert "p3" not in src and "P3" not in src, [l for l in src.split("\n") if "p3" in l or "P3" in l]
open(p, "w").write(src)
