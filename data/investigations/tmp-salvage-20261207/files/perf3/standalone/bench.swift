import Foundation
public struct HydroPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    static let zero = Self(0, 0)
    static func +(a: Self, b: Self) -> Self { Self(a.x+b.x,a.y+b.y) }
    static func -(a: Self, b: Self) -> Self { Self(a.x-b.x,a.y-b.y) }
    static func *(a: Self, b: Double) -> Self { Self(a.x*b,a.y*b) }
    static func dot(_ a: Self,_ b: Self) -> Double { a.x*b.x+a.y*b.y }
    static func cross(_ a: Self,_ b: Self) -> Double { a.x*b.y-a.y*b.x }
}
enum HydrostaticRefusal: Error, Equatable { case invalidGeometry, invalidParameters, ambiguousSeal, intersectingBoundary }
enum FixedDepthHydrostatic {
    static func components(_ p:[HydroPoint],_ loops:[[Int]],_ ceiling:Double?) throws -> Int {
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
        // First edge seen at each vertex (-1: none yet); vertex ids index p.
        var incident=[Int](repeating:-1,count:p.count)
        for (i,e) in edges.enumerated() { for v in [e.0,e.1] where ceiling == nil || p[v].y <= ceiling! {
            let other=incident[v]
            if other >= 0 {boundaryParent[boundaryRoot(i)]=boundaryRoot(other)} else {incident[v]=i}
        } }
        // A sample y crosses edge i exactly when spanLow[i] < y < spanHigh[i] (the same min/max and
        // strict comparisons as a scan of every edge). The samples rise, so the crossing set is kept
        // as a sweep over the edges sorted by spanLow; a sample below the previous one (or NaN)
        // restarts it. Crossings are then visited in edge order, as a full scan would visit them,
        // so the sorted events, groups, windings and intervals are the same values.
        var spanLow:[Double]=[],spanHigh:[Double]=[],byLow:[Int]=[]
        spanLow.reserveCapacity(edges.count);spanHigh.reserveCapacity(edges.count)
        for (i,e) in edges.enumerated() {
            let a=p[e.0],b=p[e.1],lo=min(a.y,b.y),hi=max(a.y,b.y)
            spanLow.append(lo);spanHigh.append(hi)
            if lo<hi {byLow.append(i)}
        }
        byLow.sort{spanLow[$0]<spanLow[$1]}
        var nextLow=0,sweepY = -Double.infinity
        var crossing:[Int]=[],events:[(Double,Int,Int)]=[],groups:[(Double,Int,Int,Int)]=[]
        // Writes this sample's positive-winding intervals as (start, end, first id, end id), where
        // ids[first..<end] lists the start group's edges, then the end group's edges.
        func intervals(_ y:Double,_ result:inout [(Double,Double,Int,Int)],_ ids:inout [Int]) throws {
            if !(y >= sweepY) {nextLow=0;crossing.removeAll(keepingCapacity:true)}
            sweepY=y
            while nextLow < byLow.count && spanLow[byLow[nextLow]]<y {crossing.append(byLow[nextLow]);nextLow+=1}
            crossing.removeAll{!(y<spanHigh[$0])}
            crossing.sort()
            events.removeAll(keepingCapacity:true)
            for i in crossing {
                let e=edges[i],a=p[e.0],b=p[e.1]
                events.append((a.x+(y-a.y)*(b.x-a.x)/(b.y-a.y),b.y<a.y ? 1 : -1,i))
            }
            events.sort{$0.0<$1.0}
            // Sequence.max(): the first element, replaced by each later one that is larger.
            var largest=1.0
            if !events.isEmpty {largest=abs(events[0].0);for k in 1..<events.count {let v=abs(events[k].0);if largest<v {largest=v}}}
            let eps=64*max(1,largest).ulp
            // A group is a run of events: (x of its last event, winding change, first event, end event).
            groups.removeAll(keepingCapacity:true)
            for (k,e) in events.enumerated() {if let last=groups.last, e.0-last.0<=eps {groups[groups.count-1]=(e.0,last.1+e.1,last.2,k+1)} else {groups.append((e.0,e.1,k,k+1))}}
            result.removeAll(keepingCapacity:true);ids.removeAll(keepingCapacity:true)
            var winding=0,start=0.0,startEvents=0..<0
            for (x,delta,from,to) in groups {
                let old=winding;winding+=delta
                if old<=0 && winding>0 {start=x;startEvents=from..<to}
                else if old>0 && winding<=0 && x>start {
                    let first=ids.count
                    for k in startEvents {ids.append(events[k].2)}
                    for k in from..<to {ids.append(events[k].2)}
                    result.append((start,x,first,ids.count))
                }
            }
            guard winding == 0 else {throw HydrostaticRefusal.invalidGeometry}
        }
        var parent:[Int]=[],previous:[(Int,(Double,Double))]=[],current:[(Int,(Double,Double))]=[]
        // Interval that first reached each boundary chain root (-1: none yet).
        var boundaryOwner=[Int](repeating:-1,count:edges.count)
        func root(_ i:Int)->Int {var j=i;while parent[j] != j {j=parent[j]};return j}
        func claim(_ edge:Int,_ index:Int) {
            let chain=boundaryRoot(edge),other=boundaryOwner[chain]
            if other >= 0 {parent[root(index)]=root(other)} else {boundaryOwner[chain]=index}
        }
        var first:[(Double,Double,Int,Int)]=[],second:[(Double,Double,Int,Int)]=[],firstIds:[Int]=[],secondIds:[Int]=[]
        for k in 0..<(heights.count-1) {
            let low=heights[k],high=heights[k+1]
            try intervals(low+(high-low)/3,&first,&firstIds)
            try intervals(low+2*(high-low)/3,&second,&secondIds)
            guard first.count == second.count else {throw HydrostaticRefusal.invalidGeometry}
            current.removeAll(keepingCapacity:true)
            for (a,b) in zip(first,second) {
                let bottom=(2*a.0-b.0,2*a.1-b.1),top=(2*b.0-a.0,2*b.1-a.1),index=parent.count
                parent.append(index)
                for edge in firstIds[a.2..<a.3] {claim(edge,index)}
                for edge in secondIds[b.2..<b.3] {claim(edge,index)}
                for (old,t) in previous {let overlap=min(bottom.1,t.1)-max(bottom.0,t.0);if overlap>1e-12*max(1,abs(bottom.0),abs(bottom.1),abs(t.0),abs(t.1)) {parent[root(index)]=root(old)}}
                current.append((index,top))
            }
            swap(&previous,&current)
        }
        // Each distinct root is the one index that is its own parent.
        var count=0
        for i in parent.indices where parent[i] == i {count+=1}
        return count
    }
}
enum WetOutlineValidatorTests {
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
}
struct Issue { static func record(_ s: String) { print("ISSUE", s) } }
func expect(_ b: Bool, _ m: @autoclosure () -> String = "") { if !b { print("EXPECT FAILED", m()) } else { print("expect ok") } }

/// `FixedDepthHydrostatic.components`, the wet topology count, as a y-sweep over the edges sorted
/// by their lower end, against the scan of every edge at every sample it replaced (kept below as the
/// reference): the same count, or the same refusal, on every input. Each case makes the three calls
/// of `evaluateWithAreaGradient`: the whole cavity, the wet part under a level, and the dry part
/// above it on the mirrored points. Seeded random outlines: stars, stars with moved or doubled
/// vertices, point soups, holes, integer grids, slivers, near-copies, combs whose teeth hold
/// separate pools, disjoint loops and loops in contact; levels at, near and between vertex heights;
/// relabelling, scales from 1e-3 to 1e6 with far offsets, and a few infinite coordinates (samples
/// that are not finite restart the sweep).
struct WetTopologySweepTests {
    /// FixedDepthHydrostatic.components as of dcec7678, verbatim.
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

    func sweepGivesTheFullScansCountOnRandomCavities() {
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
        expect(mismatches == 0)
        // Every answer occurs often enough to count: no pool, one, two, three or more, and the refusal.
        for name in ["whole", "wet", "dry"] {
            expect(tally["\(name) 1", default: 0] >= 1000, "\(tally)")
            expect(tally["\(name) invalidGeometry", default: 0] >= 300, "\(tally)")
        }
        for key in ["wet 0", "dry 0", "whole 2", "wet 2", "dry 2", "whole 3+", "wet 3+", "dry 3+"] {
            expect(tally[key, default: 0] >= 100, "\(key): \(tally)")
        }
        expect(nonFinite >= 100)
        print("[wet-topology] outcomes \(tally.sorted { $0.key < $1.key }) nonFinite \(nonFinite)")
    }
}
// micro-bench: stars of 60..300 vertices with a hole, three calls per case, old vs new
var rng = WetOutlineValidatorTests.Rng(state: 5)
var cases: [([HydroPoint], [[Int]], Double)] = []
for _ in 0..<400 {
    let n = 60 + rng.int(240)
    var p = WetOutlineValidatorTests.star(n, HydroPoint(0,0), 1, &rng)
    let hole = Array(WetOutlineValidatorTests.star(12, HydroPoint(0.1,0.1), 0.2, &rng).reversed())
    var loops = [Array(0..<n)]
    loops.append(Array(n..<(n+12))); p += hole
    let low = p.map{$0.y}.min()!
    p = p.map { HydroPoint($0.x, $0.y - low) }
    cases.append((p, loops, p.map{$0.y}.max()! * rng.unit()))
}
func run(_ f: ([HydroPoint], [[Int]], Double?) throws -> Int) -> (Double, Int) {
    let t = Date(); var s = 0
    for (p, l, h) in cases { let m = p.map { HydroPoint(-$0.x, -$0.y) }
        s &+= (try? f(p, l, nil)) ?? -1; s &+= (try? f(p, l, h)) ?? -1; s &+= (try? f(m, l, -h)) ?? -1 }
    return (Date().timeIntervalSince(t) * 1000 / Double(cases.count), s)
}
for round in 0..<3 {
    let a = run(WetTopologySweepTests.referenceComponents), b = run(FixedDepthHydrostatic.components)
    print(String(format: "round %d: full scan %.3f ms/case, sweep %.3f ms/case, ratio %.2f, checksums %d %d", round, a.0, b.0, a.0 / b.0, a.1, b.1))
}
