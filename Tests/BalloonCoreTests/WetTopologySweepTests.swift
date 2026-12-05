import Testing
import Foundation
@testable import BalloonCore

/// `FixedDepthHydrostatic.components`, the wet topology count, as a y-sweep over the edges sorted
/// by their lower end, against the scan of every edge at every sample it replaced (kept below as the
/// reference): the same count, or the same refusal, on every input. Each case makes the three calls
/// of `evaluateWithAreaGradient`: the whole cavity, the wet part under a level, and the dry part
/// above it on the mirrored points. Seeded random outlines: stars, stars with moved or doubled
/// vertices, point soups, holes, integer grids, slivers, near-copies, combs whose teeth hold
/// separate pools, disjoint loops and loops in contact; levels at, near and between vertex heights;
/// relabelling, scales from 1e-3 to 1e6 with far offsets, and a few infinite coordinates (samples
/// that are not finite restart the sweep).
@Suite struct WetTopologySweepTests {
    /// FixedDepthHydrostatic.components as of ae66b163, verbatim.
    static func referenceComponents(_ p:[HydroPoint],_ loops:[[Int]],_ ceiling:Double?) throws -> Int {
        let used=loops.flatMap{$0}.map{p[$0]}
        var heights=Array(Set(used.map{$0.y}.filter{ceiling == nil || $0 < ceiling!} + (ceiling.map{[$0]} ?? []))).sorted()
        let resolution=64*max(1,heights.map{abs($0)}.max() ?? 1).ulp
        var merged:[Double]=[]
        for y in heights {if let last=merged.last, y-last <= resolution {merged[merged.count-1]=y} else {merged.append(y)}}
        heights=merged
        if heights.count < 2 {return 0}
        let edges=loops.flatMap { loop in loop.indices.map { (loop[$0],loop[($0+1)%loop.count]) } }
        var boundaryParent=Array(edges.indices)
        func boundaryRoot(_ i:Int)->Int {var j=i;while boundaryParent[j] != j {j=boundaryParent[j]};return j}
        var incident:[Int:Int]=[:]
        for (i,e) in edges.enumerated() { for v in [e.0,e.1] where ceiling == nil || p[v].y <= ceiling! {
            if let other=incident[v] {boundaryParent[boundaryRoot(i)]=boundaryRoot(other)} else {incident[v]=i}
        } }
        func intervals(_ y:Double) throws -> [(Double,Double,[Int])] {
            var events:[(Double,Int,Int)]=[]
            for (i,e) in edges.enumerated() {
                let a=p[e.0],b=p[e.1]
                if min(a.y,b.y)<y && y<max(a.y,b.y) {events.append((a.x+(y-a.y)*(b.x-a.x)/(b.y-a.y),b.y<a.y ? 1 : -1,i))}
            }
            events.sort{$0.0<$1.0}
            let eps=64*max(1,events.map{abs($0.0)}.max() ?? 1).ulp
            var groups:[(Double,Int,[Int])]=[]
            for e in events {if let last=groups.last, e.0-last.0<=eps {groups[groups.count-1]=(e.0,last.1+e.1,last.2+[e.2])} else {groups.append((e.0,e.1,[e.2]))}}
            var winding=0,start=0.0,result:[(Double,Double,[Int])]=[];var startEdges:[Int]=[]
            for (x,delta,ids) in groups {let old=winding;winding+=delta;if old<=0 && winding>0 {start=x;startEdges=ids} else if old>0 && winding<=0 && x>start {result.append((start,x,startEdges+ids))}}
            guard winding == 0 else {throw HydrostaticRefusal.invalidGeometry};return result
        }
        var parent:[Int]=[],previous:[(Int,(Double,Double))]=[];var boundaryOwner:[Int:Int]=[:]
        func root(_ i:Int)->Int {var j=i;while parent[j] != j {j=parent[j]};return j}
        for k in 0..<(heights.count-1) {
            let low=heights[k],high=heights[k+1],first=try intervals(low+(high-low)/3),second=try intervals(low+2*(high-low)/3)
            guard first.count == second.count else {throw HydrostaticRefusal.invalidGeometry}
            var current:[(Int,(Double,Double))]=[]
            for (a,b) in zip(first,second) {
                let bottom=(2*a.0-b.0,2*a.1-b.1),top=(2*b.0-a.0,2*b.1-a.1),index=parent.count
                parent.append(index)
                for edge in a.2+b.2 {
                    let chain=boundaryRoot(edge)
                    if let other=boundaryOwner[chain] {parent[root(index)]=root(other)} else {boundaryOwner[chain]=index}
                }
                for (old,t) in previous {let overlap=min(bottom.1,t.1)-max(bottom.0,t.0);if overlap>1e-12*max(1,abs(bottom.0),abs(bottom.1),abs(t.0),abs(t.1)) {parent[root(index)]=root(old)}}
                current.append((index,top))
            }
            previous=current
        }
        return Set(parent.indices.map{root($0)}).count
    }

    enum Outcome: Equatable, CustomStringConvertible {
        case count(Int), refused(HydrostaticRefusal), failed(String)
        var description: String {
            switch self {
            case .count(let n): return n >= 3 ? "3+" : "\(n)"
            case .refused(let r): return "\(r)"
            case .failed(let s): return "error \(s)"
            }
        }
    }
    static func outcome(_ body: () throws -> Int) -> Outcome {
        do { return .count(try body()) }
        catch let refusal as HydrostaticRefusal { return .refused(refusal) }
        catch { return .failed("\(error)") }
    }

    typealias Rng = WetOutlineValidatorTests.Rng

    /// A comb: flat top, toothed bottom (valleys hold separate pools below the tooth tips).
    static func comb(_ rng: inout Rng) -> [HydroPoint] {
        let teeth = 2 + rng.int(6), w = Double(teeth)
        var s = [HydroPoint(0, 2), HydroPoint(0, 0.5 + rng.unit())]
        for t in 0..<teeth {
            s.append(HydroPoint(Double(t) + 0.5, 0.3 * rng.unit()))
            s.append(HydroPoint(Double(t + 1), 0.5 + rng.unit()))
        }
        s.append(HydroPoint(w, 2))
        return s
    }

    static func randomCase(_ rng: inout Rng) -> (kind: Int, positions: [HydroPoint], loops: [[Int]]) {
        let kind = rng.int(13)
        if kind < 9 {
            var c = WetOutlineValidatorTests.randomCase(&rng)
            if c.loops.count == 1 && rng.chance(0.3) { c.loops = [c.loops[0].reversed()] }
            return (kind, c.positions, c.loops)
        }
        var p: [HydroPoint] = []
        var loops: [[Int]] = []
        func add(_ pts: [HydroPoint]) { loops.append(Array(p.count..<(p.count + pts.count))); p += pts }
        switch kind {
        case 9: // comb, sometimes upside down (dry pockets above the level), either orientation
            var s = comb(&rng)
            if rng.chance(0.5) { s = s.map { HydroPoint($0.x, 2 - $0.y) }.reversed() }
            if rng.chance(0.3) { s.reverse() }
            add(s)
        case 10: // disjoint loops side by side, sometimes a comb with them
            add(WetOutlineValidatorTests.star(3 + rng.int(20), HydroPoint(0, 0), 1, &rng))
            add(WetOutlineValidatorTests.star(3 + rng.int(20), HydroPoint(2.5 + rng.unit(), rng.unit() - 0.5), 1, &rng))
            if rng.chance(0.4) { add(comb(&rng).map { HydroPoint($0.x - 10, $0.y) }) }
        case 11: // integer squares in contact along an edge or at a corner, or a small gap
            let a = 1 + rng.int(4), b = 1 + rng.int(4), gap = [0, 0, 0, 1][rng.int(4)]
            let dy = rng.int(3) - 1 + (rng.chance(0.3) ? b : 0)
            func square(_ x0: Int, _ y0: Int, _ w: Int, _ h: Int) -> [HydroPoint] {
                var s: [HydroPoint] = []
                for x in x0..<(x0 + w) { s.append(HydroPoint(Double(x), Double(y0))) }
                for y in y0..<(y0 + h) { s.append(HydroPoint(Double(x0 + w), Double(y))) }
                for x in stride(from: x0 + w, to: x0, by: -1) { s.append(HydroPoint(Double(x), Double(y0 + h))) }
                for y in stride(from: y0 + h, to: y0, by: -1) { s.append(HydroPoint(Double(x0), Double(y))) }
                return s
            }
            add(square(0, 0, a, b))
            add(square(a + gap, dy, 1 + rng.int(4), 1 + rng.int(4)))
        default: // a comb with a hole in each of a few teeth' valleys
            let s = comb(&rng)
            add(s)
            for t in 0..<((s.count - 3) / 2) where rng.chance(0.5) {
                let v = s[2 + 2 * t]
                add(WetOutlineValidatorTests.star(3 + rng.int(6), HydroPoint(v.x, v.y + 0.25), 0.1, &rng).reversed())
            }
        }
        let scale = [1e-3, 1, 1024, 1e6][rng.int(4)], offset = [0, 3, 1e4][rng.int(3)] * scale
        if rng.chance(0.75) { p = p.map { HydroPoint($0.x * scale + offset, $0.y * scale - offset) } }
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

    /// A level for the wet and dry calls: inside the height range, at a vertex height, a few ULPs
    /// from one, halfway between two, or outside the range.
    static func level(_ ys: [Double], _ rng: inout Rng) -> Double {
        let lo = ys.min()!, hi = ys.max()!, y = ys[rng.int(ys.count)]
        switch rng.int(6) {
        case 0, 1: return lo + (hi - lo) * rng.unit()
        case 2: return y
        case 3:
            var v = y
            for _ in 0..<(1 + rng.int(100)) { v = rng.chance(0.5) ? v.nextUp : v.nextDown }
            return v
        case 4: return (y + ys[rng.int(ys.count)]) / 2
        default: return rng.chance(0.5) ? lo - (hi - lo) * rng.unit() : hi + (hi - lo) * rng.unit()
        }
    }

    @Test func sweepGivesTheFullScansCountOnRandomCavities() {
        var rng = Rng(state: 20261205_2)
        var tally: [String: Int] = [:]
        var mismatches = 0, nonFinite = 0
        for index in 0..<20000 {
            var c = Self.randomCase(&rng)
            // The evaluation centres heights on the lowest vertex; often do the same.
            let ids = c.loops.flatMap { $0 }
            if rng.chance(0.5) {
                let low = ids.map { c.positions[$0].y }.min()!
                c.positions = c.positions.map { HydroPoint($0.x, $0.y - low) }
            }
            let h = Self.level(ids.map { c.positions[$0].y }, &rng)
            if rng.chance(0.01) {
                let k = ids[rng.int(ids.count)], v = rng.chance(0.5) ? Double.infinity : -Double.infinity
                c.positions[k] = rng.chance(0.5) ? HydroPoint(c.positions[k].x, v) : HydroPoint(v, c.positions[k].y)
                nonFinite += 1
            }
            let mirrored = c.positions.map { HydroPoint(-$0.x, -$0.y) }
            let calls: [(String, [HydroPoint], Double?)] = [("whole", c.positions, nil), ("wet", c.positions, h), ("dry", mirrored, -h)]
            for (name, points, ceiling) in calls {
                let expected = Self.outcome { try Self.referenceComponents(points, c.loops, ceiling) }
                let actual = Self.outcome { try FixedDepthHydrostatic.components(points, c.loops, ceiling) }
                if expected != actual {
                    mismatches += 1
                    if mismatches <= 5 { Issue.record("case \(index) kind \(c.kind) \(name): scan \(expected), sweep \(actual)") }
                }
                tally["\(name) \(expected)", default: 0] += 1
            }
        }
        #expect(mismatches == 0)
        // Every answer occurs often enough to count: no pool, one, two, three or more, and the refusal.
        for name in ["whole", "wet", "dry"] {
            #expect(tally["\(name) 1", default: 0] >= 1000, "\(tally)")
            #expect(tally["\(name) invalidGeometry", default: 0] >= 300, "\(tally)")
        }
        for key in ["wet 0", "dry 0", "whole 2", "wet 2", "dry 2", "whole 3+", "wet 3+", "dry 3+"] {
            #expect(tally[key, default: 0] >= 100, "\(key): \(tally)")
        }
        #expect(nonFinite >= 100)
        print("[wet-topology] outcomes \(tally.sorted { $0.key < $1.key }) nonFinite \(nonFinite)")
    }
}
