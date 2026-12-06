import sys
root = sys.argv[1]
p = root + '/Sources/BalloonCore/PhysicsWorld.swift'
s = open(p).read()
a = """    static func peerVertexInsidePairs(_ bodies: [SoftBalloon], among members: [Int], supported: [Bool]) -> [(Int, Int)] {
        var pairs: [(Int, Int)] = []
        if members.count < 2 { return pairs }
        let boxes = members.map { bodies[$0].solverBoundingBox }
        let order = members.indices.sorted { boxes[$0].minX < boxes[$1].minX }
        for k in order.indices {
            let a = order[k], boxA = boxes[a]
            for b in order[(k + 1)...] {
                let boxB = boxes[b]
                if boxB.minX > boxA.maxX { break }
                if boxB.maxY < boxA.minY || boxB.minY > boxA.maxY { continue }
                let i = members[a], j = members[b]
                if !(supported[i] || supported[j]) { continue }
                if vertexInside(bodies[i], boxA, peer: bodies[j], boxB) || vertexInside(bodies[j], boxB, peer: bodies[i], boxA) {
                    pairs.append((min(i, j), max(i, j)))
                }
            }
        }
        return pairs
    }"""
b = """    static func peerVertexInsidePairs(_ bodies: [SoftBalloon], among members: [Int], supported: [Bool]) -> [(Int, Int)] {
        var pairs: [(Int, Int)] = []
        if members.count < 2 { return pairs }
        let boxes = members.map { bodies[$0].solverBoundingBox }
        let order = members.indices.sorted { boxes[$0].minX < boxes[$1].minX }
        // Box-overlapping supported pairs in the original order; the inside tests only read the
        // poses, so with many pairs (`parallelBodyStages`) workers run them and the overlapping
        // pairs are kept in the same order.
        var tests: [(a: Int, b: Int)] = []
        for k in order.indices {
            let a = order[k], boxA = boxes[a]
            for b in order[(k + 1)...] {
                let boxB = boxes[b]
                if boxB.minX > boxA.maxX { break }
                if boxB.maxY < boxA.minY || boxB.minY > boxA.maxY { continue }
                let i = members[a], j = members[b]
                if !(supported[i] || supported[j]) { continue }
                tests.append((a, b))
            }
        }
        func overlaps(_ t: (a: Int, b: Int)) -> Bool {
            let i = members[t.a], j = members[t.b], boxA = boxes[t.a], boxB = boxes[t.b]
            return vertexInside(bodies[i], boxA, peer: bodies[j], boxB) || vertexInside(bodies[j], boxB, peer: bodies[i], boxA)
        }
        var hit = [Bool](repeating: false, count: tests.count)
        if parallelBodyStages && tests.count >= peerInsideParallelMinPairs && !tempNoPeer {
            hit.withUnsafeMutableBufferPointer { buffer in
                let out = buffer
                DispatchQueue.concurrentPerform(iterations: tests.count) { k in out[k] = overlaps(tests[k]) }
            }
        } else {
            for k in tests.indices { hit[k] = overlaps(tests[k]) }
        }
        for (k, t) in tests.enumerated() where hit[k] {
            let i = members[t.a], j = members[t.b]
            pairs.append((min(i, j), max(i, j)))
        }
        return pairs
    }
    /// Fewest box-overlapping pairs for which `peerVertexInsidePairs` tests them in parallel.
    static var peerInsideParallelMinPairs = 8"""
assert s.count(a) == 1
s = s.replace(a, b)
open(p, 'w').write(s)
print("ok")
