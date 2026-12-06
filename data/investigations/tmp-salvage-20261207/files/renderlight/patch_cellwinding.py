import sys
p=sys.argv[1]
s=open(p).read()
def rep(a,b):
    global s
    assert s.count(a)==1, a[:80]
    s=s.replace(a,b)
rep("""                var candidateCount = 0
                top = 1""","""                var candidateCount = 0
                var clear = true
                top = 1""")
rep("""                        if ux * ux + uy * uy <= cellBound { candidates[candidateCount] = k; candidateCount += 1 }""","""                        let reach = ux * ux + uy * uy
                        if reach <= cellBound {
                            candidates[candidateCount] = k; candidateCount += 1
                            if reach == 0 { clear = false }
                        }""")
rep("""                var previous = qEdge
                for j in cellVertices {
                    let i = order[j]
                    let px = positions[i].x, py = positions[i].y
                    var winding = 0
                    if bucketScale > 0, py >= bucketLow, py < bucketHigh {""","""                // Winding: in a clear cell (no edge box, grown by `margin`, meets the cell box) every
                // vertex has the winding number of `q`, so it is counted once.
                @inline(__always) func windingNumber(_ px: Double, _ py: Double) -> Int {
                    var winding = 0
                    if bucketScale > 0, py >= bucketLow, py < bucketHigh {
                        let b = min(bucketCount - 1, max(0, Int(((py - bucketLow) * bucketScale).rounded(.down))))
                        for e in bucketStart[b]..<bucketStart[b + 1] {
                            let edge = edges[bucketEdges[e]]
                            // Same operations as `p - edge.a`, `edge.a.y + edge.e.y` and `edge.e.cross(delta)`.
                            let dx = px - edge.ax, dy = py - edge.ay
                            let side = edge.ex * dy - edge.ey * dx
                            let up = edge.ay <= py && edge.by > py && side > 0
                            let down = edge.ay > py && edge.by <= py && side < 0
                            winding += (up ? 1 : 0) - (down ? 1 : 0)
                        }
                    }
                    return winding
                }
                let cellWinding = clear ? windingNumber(qx, qy) : 0
                var previous = qEdge
                for j in cellVertices {
                    let i = order[j]
                    let px = positions[i].x, py = positions[i].y
                    let winding = clear ? cellWinding : windingNumber(px, py)""")
# remove the old per-vertex winding block that followed
old_block_start = s.index("                    let winding = clear ? cellWinding : windingNumber(px, py)")
seg_start = old_block_start + len("                    let winding = clear ? cellWinding : windingNumber(px, py)")
# the old block: lines after it up to "// Evaluating the previous vertex's nearest edge first"
seg_end = s.index("                    // Evaluating the previous vertex's nearest edge first only tightens the bound early.")
old = s[seg_start:seg_end]
assert "let up = edge.ay <= py" in old and "winding +=" in old, old
s = s[:seg_start] + "\n" + s[seg_end:]
open(p,"w").write(s)
