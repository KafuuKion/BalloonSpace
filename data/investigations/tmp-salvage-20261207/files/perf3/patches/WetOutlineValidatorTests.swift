import Testing
import Foundation
@testable import BalloonCore

/// `FixedDepthCavity.outlineRefusal`, the strict wet-outline test of `FixedDepthCavity.init` as a
/// sweep over padded edge boxes, against the scan of every edge pair it replaced (kept below as the
/// reference): the same refusal, or none, on every input. Seeded random outlines: simple stars,
/// stars with a moved or doubled vertex, point soups, holes inside, across or touching the outer
/// loop, integer grids (exact collinear touches and repeated points), slivers and near-copies at
/// the eps scale, index relabelling, and scales from 1e-3 to 1e6 with far offsets.
@Suite struct WetOutlineValidatorTests {
    /// FixedDepthCavity.init's boundary scan as of 2160cf31, verbatim, returning its refusal
    /// instead of throwing it.
    static func referenceRefusal(_ positions: [HydroPoint], _ normalized: [[Int]]) -> HydrostaticRefusal? {
        let edges = normalized.flatMap { ids in ids.indices.map { (ids[$0], ids[($0+1)%ids.count]) } }
        var neighbors:[Int:(Int,Int)]=[:]
        for ids in normalized {for k in ids.indices {neighbors[ids[k]]=(ids[(k+ids.count-1)%ids.count],ids[(k+1)%ids.count])}}
        func crossesAtVertex(_ v:Int,_ edge:(Int,Int))->Bool {
            let a=positions[edge.0],b=positions[edge.1],p=positions[v]
            guard HydroPoint.cross(b-a,p-a)==0,
                  p.x>=min(a.x,b.x),p.x<=max(a.x,b.x),p.y>=min(a.y,b.y),p.y<=max(a.y,b.y),
                  let adjacent=neighbors[v] else {return false}
            let u=HydroPoint.cross(b-a,positions[adjacent.0]-a),w=HydroPoint.cross(b-a,positions[adjacent.1]-a)
            return (u<0 && w>0)||(u>0 && w<0)
        }
        for (i,e) in edges.enumerated() {
            let a = positions[e.0], b = positions[e.1]
            guard HydroPoint.dot(b-a,b-a) > 1e-24 else { return .invalidGeometry }
            for f in edges.dropFirst(i+1) {
                if e.0 == f.0 || e.0 == f.1 || e.1 == f.0 || e.1 == f.1 { continue }
                if FixedDepthCavity.intersects(a,b,positions[f.0],positions[f.1]) || crossesAtVertex(e.0,f) || crossesAtVertex(e.1,f) || crossesAtVertex(f.0,e) || crossesAtVertex(f.1,e) {
                    return .intersectingBoundary
                }
            }
        }
        return nil
    }

    /// What the reference met, for coverage: refusal kinds, whether any refused pair was found
    /// only by the touch test (no transverse crossing), whether a degenerate edge and a
    /// conflicting pair both occur (and which comes first), and whether a conflicting pair's
    /// unpadded boxes are apart (found only through the eps margin).
    static func classify(_ positions: [HydroPoint], _ loops: [[Int]]) -> [String] {
        let edges = loops.flatMap { ids in ids.indices.map { (ids[$0], ids[($0+1)%ids.count]) } }
        var neighbors:[Int:(Int,Int)]=[:]
        for ids in loops {for k in ids.indices {neighbors[ids[k]]=(ids[(k+ids.count-1)%ids.count],ids[(k+1)%ids.count])}}
        func crossesAtVertex(_ v:Int,_ edge:(Int,Int))->Bool {
            let a=positions[edge.0],b=positions[edge.1],p=positions[v]
            guard HydroPoint.cross(b-a,p-a)==0,
                  p.x>=min(a.x,b.x),p.x<=max(a.x,b.x),p.y>=min(a.y,b.y),p.y<=max(a.y,b.y),
                  let adjacent=neighbors[v] else {return false}
            let u=HydroPoint.cross(b-a,positions[adjacent.0]-a),w=HydroPoint.cross(b-a,positions[adjacent.1]-a)
            return (u<0 && w>0)||(u>0 && w<0)
        }
        let degenerate = edges.firstIndex { e in
            let d = positions[e.1]-positions[e.0]; return !(HydroPoint.dot(d,d) > 1e-24)
        }
        var firstConflict: Int?, transverse = false, apart = false
        for i in edges.indices { for j in (i+1)..<max(i+1, edges.count) {
            let e = edges[i], f = edges[j]
            if e.0 == f.0 || e.0 == f.1 || e.1 == f.0 || e.1 == f.1 { continue }
            let a = positions[e.0], b = positions[e.1], c = positions[f.0], d = positions[f.1]
            let crossing = FixedDepthCavity.intersects(a,b,c,d)
            let touch = crossesAtVertex(e.0,f) || crossesAtVertex(e.1,f) || crossesAtVertex(f.0,e) || crossesAtVertex(f.1,e)
            if crossing || touch {
                if firstConflict == nil { firstConflict = i }
                if crossing { transverse = true }
                if max(a.x,b.x) < min(c.x,d.x) || max(c.x,d.x) < min(a.x,b.x)
                    || max(a.y,b.y) < min(c.y,d.y) || max(c.y,d.y) < min(a.y,b.y) { apart = true }
            }
        } }
        var tags: [String] = []
        if let k = degenerate, let c = firstConflict { tags.append(k <= c ? "degenerate-first" : "conflict-first") }
        if firstConflict != nil && !transverse { tags.append("touch-only") }
        if apart { tags.append("eps-margin") }
        return tags
    }

    struct Rng {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9e3779b97f4a7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
            z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
            return z ^ (z >> 31)
        }
        mutating func unit() -> Double { Double(next() >> 11) / Double(UInt64(1) << 53) }
        mutating func int(_ n: Int) -> Int { Int(next() % UInt64(n)) }
        mutating func chance(_ p: Double) -> Bool { unit() < p }
    }

    /// A star-shaped loop of `n` vertices around `c`, radii in [r/2, r].
    static func star(_ n: Int, _ c: HydroPoint, _ r: Double, _ rng: inout Rng) -> [HydroPoint] {
        let angles = (0..<n).map { _ in rng.unit() * 2 * Double.pi }.sorted()
        return angles.map { a in
            let rr = r * (0.5 + 0.5 * rng.unit())
            return HydroPoint(c.x + rr * cos(a), c.y + rr * sin(a))
        }
    }

    static func randomCase(_ rng: inout Rng) -> (kind: Int, positions: [HydroPoint], loops: [[Int]]) {
        let kind = rng.int(9)
        var p: [HydroPoint] = []
        var loops: [[Int]] = []
        func add(_ pts: [HydroPoint]) { loops.append(Array(p.count..<(p.count + pts.count))); p += pts }
        let n = 3 + rng.int(rng.chance(0.2) ? 150 : 30)
        switch kind {
        case 0: // simple star
            add(star(n, HydroPoint(0,0), 1, &rng))
        case 1: // a star with one or two vertices moved anywhere: a few crossings
            var s = star(n, HydroPoint(0,0), 1, &rng)
            for _ in 0..<(1 + rng.int(2)) { s[rng.int(n)] = HydroPoint(rng.unit()*2-1, rng.unit()*2-1) }
            add(s)
        case 2: // point soup: crossings everywhere
            add((0..<n).map { _ in HydroPoint(rng.unit(), rng.unit()) })
        case 3: // star or soup snapped to a small integer grid: exact collinear touches, repeated points
            let g = Double(2 + rng.int(6))
            let s = rng.chance(0.5) ? star(n, HydroPoint(0,0), 1, &rng)
                : (0..<n).map { _ in HydroPoint(rng.unit()*2-1, rng.unit()*2-1) }
            add(s.map { HydroPoint(($0.x * g).rounded(), ($0.y * g).rounded()) })
        case 4: // a star with a vertex doubled at a tiny offset (a degenerate edge), often also one moved
            var s = star(n, HydroPoint(0,0), 1, &rng)
            let k = rng.int(n), d = [0.0, 1e-13, 5e-13, 1e-12, 2e-12][rng.int(5)]
            s.insert(HydroPoint(s[k].x + d, s[k].y - d), at: k + 1)
            if rng.chance(0.6) { s[rng.int(s.count)] = HydroPoint(rng.unit()*2-1, rng.unit()*2-1) }
            add(s)
        case 5: // holes inside, across or outside the outer star
            add(star(n, HydroPoint(0,0), 1, &rng))
            for _ in 0..<(1 + rng.int(2)) {
                add(star(3 + rng.int(12), HydroPoint(rng.unit()*1.4-0.7, rng.unit()*1.4-0.7), 0.05 + 0.4 * rng.unit(), &rng))
            }
        case 6: // integer-grid outer loop with collinear edge vertices and a grid hole that may touch it
            let w = 4 + rng.int(8), h = 4 + rng.int(8)
            var outer: [HydroPoint] = []
            for x in 0..<w { outer.append(HydroPoint(Double(x), 0)) }
            for y in 0..<h { outer.append(HydroPoint(Double(w), Double(y))) }
            for x in stride(from: w, to: 0, by: -1) { outer.append(HydroPoint(Double(x), Double(h))) }
            for y in stride(from: h, to: 0, by: -1) { outer.append(HydroPoint(0, Double(y))) }
            add(outer)
            let c = HydroPoint(Double(w) / 2, Double(h) / 2)
            add(star(3 + rng.int(10), c, Double(min(w, h)) * (0.3 + 0.5 * rng.unit()), &rng)
                .map { HydroPoint($0.x.rounded(), $0.y.rounded()) })
        case 7: // sliver: out along a line and back with jitter near the eps scale
            let m = max(n / 2, 2), slope = rng.unit() * 2 - 1
            let jitter = [1e-14, 1e-13, 1e-12, 1e-11, 1e-9][rng.int(5)]
            var s: [HydroPoint] = []
            for k in 0..<m { let x = Double(k) / Double(m); s.append(HydroPoint(x, x * slope + jitter * (rng.unit() - 0.5))) }
            for k in stride(from: m - 1, through: 0, by: -1) {
                let x = (Double(k) + rng.unit() * 0.5) / Double(m); s.append(HydroPoint(x, x * slope + jitter * (rng.unit() - 0.5)))
            }
            add(s)
        default: // a hole that is a near-copy of the outer loop, a relative eps-scale step inside
            let s = star(n, HydroPoint(0,0), 1, &rng)
            add(s)
            let f = 1 - [1e-14, 1e-13, 1e-12, 1e-11, 1e-6][rng.int(5)]
            add(s.reversed().map { HydroPoint($0.x * f, $0.y * f) })
        }
        // Scale and offset: the eps of `intersects` and the sweep's margin follow the coordinates.
        let scale = [1e-3, 1, 1024, 1e6][rng.int(4)], offset = [0, 3, 1e4][rng.int(3)] * scale
        if rng.chance(0.75) { p = p.map { HydroPoint($0.x * scale + offset, $0.y * scale - offset) } }
        // Relabel the positions (shared-endpoint skips and neighbours use labels, not order).
        if rng.chance(0.5) {
            var order = Array(p.indices)
            for k in stride(from: order.count - 1, to: 0, by: -1) { order.swapAt(k, rng.int(k + 1)) }
            var moved = p
            for (old, new) in order.enumerated() { moved[new] = p[old] }
            p = moved
            loops = loops.map { $0.map { order[$0] } }
        }
        return (kind, p, loops)
    }

    @Test func sweepGivesTheAllPairsScansRefusalOnRandomOutlines() {
        var rng = Rng(state: 20261205)
        var outcomes: [String: Int] = [:], tags: [String: Int] = [:]
        var mismatches = 0
        for index in 0..<30000 {
            let c = Self.randomCase(&rng)
            let expected = Self.referenceRefusal(c.positions, c.loops)
            let actual = FixedDepthCavity.outlineRefusal(c.positions, c.loops)
            if expected != actual {
                mismatches += 1
                if mismatches <= 5 {
                    Issue.record("case \(index) kind \(c.kind): scan \(String(describing: expected)), sweep \(String(describing: actual))")
                }
            }
            outcomes[expected.map { "\($0)" } ?? "accepted", default: 0] += 1
            for tag in Self.classify(c.positions, c.loops) { tags[tag, default: 0] += 1 }
        }
        #expect(mismatches == 0)
        // Each answer, and the orderings that decide between them, occur often enough to count.
        #expect(outcomes["accepted", default: 0] >= 2000, "\(outcomes)")
        #expect(outcomes["intersectingBoundary", default: 0] >= 2000, "\(outcomes)")
        #expect(outcomes["invalidGeometry", default: 0] >= 300, "\(outcomes)")
        #expect(tags["degenerate-first", default: 0] >= 100, "\(tags)")
        #expect(tags["conflict-first", default: 0] >= 100, "\(tags)")
        #expect(tags["touch-only", default: 0] >= 100, "\(tags)")
        print("[wet-outline] outcomes \(outcomes.sorted { $0.key < $1.key }) tags \(tags.sorted { $0.key < $1.key })")
    }
}
