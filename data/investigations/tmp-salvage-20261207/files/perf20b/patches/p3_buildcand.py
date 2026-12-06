import sys
root = sys.argv[1]
p = root + '/Sources/BalloonCore/ContactSolver.swift'
s = open(p).read()
old_head = """            precondition(stamps.count >= totalEdges && cellStart.count > cellCount && cellEdges.count >= insertions)
            stamps.withUnsafeMutableBufferPointer { stamps in
            cellStart.withUnsafeBufferPointer { cellStart in
            cellEdges.withUnsafeBufferPointer { cellEdges in
            offsets.withUnsafeBufferPointer { offsets in
            for bi in members {
                let n = counts[bi]"""
new_head = """            precondition(stamps.count >= totalEdges && cellStart.count > cellCount && cellEdges.count >= insertions)
            let capsuleRadius = self.capsuleRadius, selfCapsuleRadius = self.selfCapsuleRadius
            let marginEffective = self.marginEffective
            /// The rows of the querying body `bi`, in vertex order. `stamps`, `completeBoundaryStamps`,
            /// `stamp` and `hits` are the caller's scratch; each pair's exclusion is asked once and
            /// kept in `excludedPair`.
            func queryRows(_ bi: Int, _ stamps: UnsafeMutableBufferPointer<Int32>,
                           _ completeBoundaryStamps: UnsafeMutableBufferPointer<Int32>, _ stamp: inout Int32,
                           _ hits: inout [(balloon: Int, edge: Int)], _ excludedPair: UnsafeMutableBufferPointer<UInt8>,
                           _ cellStart: UnsafeBufferPointer<Int32>, _ cellEdges: UnsafeBufferPointer<Int32>,
                           _ offsets: UnsafeBufferPointer<Int>, _ out: inout [ContactCandidate]) {
                let n = counts[bi]"""
assert s.count(old_head) == 1
s = s.replace(old_head, new_head)
old_tail = """                    if hits.isEmpty { continue }
                    hits.sort { $0.balloon != $1.balloon ? $0.balloon < $1.balloon : $0.edge < $1.edge }
                    var runStart = 0
                    for k in 1...hits.count {
                        if k == hits.count || hits[k].balloon != hits[runStart].balloon {
                            out.append(ContactCandidate(vertexBalloon: bi, vertex: v, edgeBalloon: hits[runStart].balloon,
                                                        edges: hits[runStart..<k].map { $0.edge }))
                            runStart = k
                        }
                    }
                }
            }
            }}}}
        }"""
new_tail = """                    if hits.isEmpty { continue }
                    hits.sort { $0.balloon != $1.balloon ? $0.balloon < $1.balloon : $0.edge < $1.edge }
                    var runStart = 0
                    for k in 1...hits.count {
                        if k == hits.count || hits[k].balloon != hits[runStart].balloon {
                            out.append(ContactCandidate(vertexBalloon: bi, vertex: v, edgeBalloon: hits[runStart].balloon,
                                                        edges: hits[runStart..<k].map { $0.edge }))
                            runStart = k
                        }
                    }
                }
            }
            // Each querying body's rows depend only on the grid, the poses and the pair exclusions,
            // so with many bodies (`PhysicsWorld.parallelBodyStages`) every body is queried by a
            // worker with its own scratch, and the rows are joined in member order as before. The
            // exclusion of every member pair is asked first (the closures only read), so workers only
            // read that table. Self rows keep the serial query.
            if PhysicsWorld.parallelBodyStages && members.count >= Self.parallelCandidateQueryMinBodies
                && !members.contains(where: { selfRows[$0] }) && !PhysicsWorld.tempNoBuild {
                for bi in members {
                    for ob in members where ob != bi {
                        let pair = bi * bodyCount + ob
                        if excludedPair[pair] == 0 { excludedPair[pair] = excluded(bi, ob) ? 1 : 2 }
                    }
                }
                var rows = [[ContactCandidate]](repeating: [], count: members.count)
                let completeCount = completeBoundaryStamps.count
                rows.withUnsafeMutableBufferPointer { rowsBuffer in
                excludedPair.withUnsafeMutableBufferPointer { excludedBuffer in
                cellStart.withUnsafeBufferPointer { cellStart in
                cellEdges.withUnsafeBufferPointer { cellEdges in
                offsets.withUnsafeBufferPointer { offsets in
                    let rowsOut = rowsBuffer, excludedTable = excludedBuffer
                    DispatchQueue.concurrentPerform(iterations: members.count) { m in
                        var localStamps = [Int32](repeating: 0, count: totalEdges)
                        var localComplete = [Int32](repeating: 0, count: completeCount)
                        var localStamp: Int32 = 0
                        var localHits: [(balloon: Int, edge: Int)] = []
                        var bodyRows: [ContactCandidate] = []
                        localStamps.withUnsafeMutableBufferPointer { s in
                            localComplete.withUnsafeMutableBufferPointer { c in
                                queryRows(members[m], s, c, &localStamp, &localHits, excludedTable,
                                          cellStart, cellEdges, offsets, &bodyRows)
                            }
                        }
                        rowsOut[m] = bodyRows
                    }
                }}}}}
                for bodyRows in rows { out += bodyRows }
            } else {
                stamps.withUnsafeMutableBufferPointer { stamps in
                completeBoundaryStamps.withUnsafeMutableBufferPointer { completeBoundaryStamps in
                excludedPair.withUnsafeMutableBufferPointer { excludedPair in
                cellStart.withUnsafeBufferPointer { cellStart in
                cellEdges.withUnsafeBufferPointer { cellEdges in
                offsets.withUnsafeBufferPointer { offsets in
                    for bi in members {
                        queryRows(bi, stamps, completeBoundaryStamps, &stamp, &hits, excludedPair,
                                  cellStart, cellEdges, offsets, &out)
                    }
                }}}}}}
            }
        }"""
assert s.count(old_tail) == 1
s = s.replace(old_tail, new_tail)
# inside queryRows: the per-vertex 'continue' statements belong to the vertex loop; the outer 'for bi in members' is gone.
old_static = """    /// Fewest edge tests (summed over the inter-body rows) for which `interBodyNearestEdges` splits"""
new_static = """    /// Fewest bodies in one layer for which `buildCandidates` queries the bodies in parallel.
    static var parallelCandidateQueryMinBodies = 6

    /// Fewest edge tests (summed over the inter-body rows) for which `interBodyNearestEdges` splits"""
assert s.count(old_static) == 1
s = s.replace(old_static, new_static)
open(p, 'w').write(s)

p = root + '/Sources/BalloonCore/PhysicsWorld.swift'
s = open(p).read()
a = """    static let tempNoTail = ProcessInfo.processInfo.environment["BS_F_NOTAIL"] != nil
"""
b = """    static let tempNoTail = ProcessInfo.processInfo.environment["BS_F_NOTAIL"] != nil
    static let tempNoBuild = ProcessInfo.processInfo.environment["BS_F_NOBUILD"] != nil
    static let tempNoPeer = ProcessInfo.processInfo.environment["BS_F_NOPEER"] != nil
"""
assert s.count(a) == 1
s = s.replace(a, b)
open(p, 'w').write(s)
print("ok")
