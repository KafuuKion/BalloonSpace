import Foundation

// Isolated port of the reviewed closed-dyadic cloud prototype.
// The owner authenticates bindings and owns atomic installation; this kernel is pure.
func reviewedCoveragePairCertifier() -> CoveragePairCertifier {
    { ContactProvenancePair.certify($0) }
}

enum ContactProvenancePair {
    typealias I = SoftBalloon.RestorationInterval
    typealias V = SoftBalloon.RestorationIntervalVector
    typealias P = SoftBalloon.RestorationBernstein
    struct Stop: Error { let reason: String }
    static func zero(_ p: P) -> Bool { p.c0.isExactZero && p.c1.isExactZero && p.c2.isExactZero }
    static func sign(_ x: I) -> Int { x.lo > 0 ? 1 : (x.hi < 0 ? -1 : 0) }
    static func weak(_ a: I, _ b: I, _ s: Int) -> Bool {
        s == 1 ? (a.lo >= 0 && b.lo >= 0) : (a.hi <= 0 && b.hi <= 0)
    }
    static func coordinate(_ v: V, _ c: Int) -> I { c == 0 ? v.x : v.y }
    static func constant(_ x: I) -> P { P(c0: x, c1: x, c2: x) }
    static func nondegenerate(_ a: [V], _ b: [V], _ edge: Int) throws -> Bool {
        let i = 2 * edge
        for c in 0..<2 {
            let x = try coordinate(a[i+1], c) - coordinate(a[i], c)
            let y = try coordinate(b[i+1], c) - coordinate(b[i], c)
            if (x.lo > 0 && y.lo > 0) || (x.hi < 0 && y.hi < 0) { return true }
        }
        return false
    }
    static func sourceChart(_ ps: [P], _ a: [V]) throws -> CoveragePairState? {
        for e in 0..<2 {
            let x = ps[2*e].c0, y = ps[2*e+1].c0
            var s = x.lo > 0 && y.lo > 0 ? 1 : (x.hi < 0 && y.hi < 0 ? -1 : 0)
            if s == 0 {
                if x.isExactZero { s = sign(y) }
                else if y.isExactZero { s = sign(x) }
            }
            if s != 0, try nondegenerate(a, a, e) { return .ordered(edge: e, sign: s) }
        }
        return nil
    }
    static func strictSeparation(_ a: [V], _ b: [V], _ ps: [P]) -> Bool {
        for c in 0..<2 {
            let one = [a[0],a[1],b[0],b[1]].map { coordinate($0,c) }
            let two = [a[2],a[3],b[2],b[3]].map { coordinate($0,c) }
            if one.map({ $0.hi }).max()! < two.map({ $0.lo }).min()! ||
                two.map({ $0.hi }).max()! < one.map({ $0.lo }).min()! { return true }
        }
        for k in [0,2] {
            let x = ps[k].bounds, y = ps[k+1].bounds
            if (x.lo > 0 && y.lo > 0) || (x.hi < 0 && y.hi < 0) { return true }
        }
        return false
    }
    static func endpointSeparated(_ b: [V], _ ps: [P]) -> Bool {
        strictSeparation(b, b, ps.map { constant($0.c2) })
    }
    static func persistentContact(_ a: [V], _ b: [V], _ ps: [P]) throws -> Bool {
        guard ps.allSatisfy({ zero($0) }) else { return false }
        for c in 0..<2 {
            var order: [(Int,Int)] = []
            for i in [0,2] {
                let x = try coordinate(a[i+1],c) - coordinate(a[i],c)
                let y = try coordinate(b[i+1],c) - coordinate(b[i],c)
                if x.lo > 0 && y.lo > 0 { order.append((i,i+1)) }
                else if x.hi < 0 && y.hi < 0 { order.append((i+1,i)) }
                else { break }
            }
            guard order.count == 2 else { continue }
            var overlaps = true
            for q in [a,b] {
                let x = try coordinate(q[order[0].1],c) - coordinate(q[order[1].0],c)
                let y = try coordinate(q[order[1].1],c) - coordinate(q[order[0].0],c)
                if x.lo < 0 || y.lo < 0 { overlaps = false }
            }
            if overlaps { return true }
        }
        return false
    }
    static func arrival(_ p: P) -> Int? {
        if sign(p.c2) != 0 { return sign(p.c2) }
        guard p.c2.isExactZero else { return nil }
        if sign(p.c1) != 0 { return sign(p.c1) }
        guard p.c1.isExactZero else { return nil }
        if sign(p.c0) != 0 { return sign(p.c0) }
        return p.c0.isExactZero ? 0 : nil
    }
    static func polynomials(_ a: [V], _ b: [V], start: [CoveragePoint], end: [CoveragePoint], structural: Bool) throws -> [P] {
        var result: [P] = []
        for e in [0,2] {
            for v in (e == 0 ? [2,3] : [0,1]) {
                if structural && ((start[v] == start[e] && end[v] == end[e]) ||
                    (start[v] == start[e+1] && end[v] == end[e+1])) {
                    result.append(constant(try I(0)))
                } else {
                    result.append(try SoftBalloon.restorationOrientationPolynomial(
                        a0:a[e],b0:a[e+1],c0:a[v],a1:b[e],b1:b[e+1],c1:b[v]))
                }
            }
        }
        return result
    }
    static func weakCertificate(_ ps: [P], depthLimit: Int, nodeLimit: Int, nodes: inout Int) throws -> Bool {
        let initial = ps.map { $0.c0 }
        if SoftBalloon.restorationOppositeSigns(initial[0],initial[1]) &&
            SoftBalloon.restorationOppositeSigns(initial[2],initial[3]) { throw Stop(reason:"input_crossed") }
        guard SoftBalloon.restorationCommonWeakSign((initial[0].lo,initial[0].hi),(initial[1].lo,initial[1].hi)) ||
            SoftBalloon.restorationCommonWeakSign((initial[2].lo,initial[2].hi),(initial[3].lo,initial[3].hi)) else {
            throw Stop(reason:"input_ambiguous")
        }
        var stack: [(Int,[P])] = [(0,ps)]
        while let (depth,p) = stack.popLast() {
            nodes += 1
            if nodes > nodeLimit { throw Stop(reason:"work_limit") }
            let b = p.map { $0.bounds }
            if SoftBalloon.restorationCommonWeakSign(b[0],b[1]) ||
                SoftBalloon.restorationCommonWeakSign(b[2],b[3]) { continue }
            if depth >= depthLimit { throw Stop(reason:"uncertain_interval") }
            let halves = try p.map { try $0.split() }
            stack.append((depth+1,halves.map { $0.right }))
            stack.append((depth+1,halves.map { $0.left }))
        }
        return true
    }
    static func ordered(_ a: [V], _ b: [V], _ ps: [P], incoming: CoveragePairState,
                        depth: Int, depthLimit: Int, nodeLimit: Int, nodes: inout Int) throws -> CoveragePairState {
        nodes += 1
        if nodes > nodeLimit { throw Stop(reason:"work_limit") }
        var state = incoming
        if state == .free {
            if strictSeparation(a,b,ps) { return .free }
            if let acquired = try sourceChart(ps,a) { state = acquired }
        }
        if case let .ordered(edge,s) = state, try nondegenerate(a,b,edge) {
            let x = ps[2*edge].bounds, y = ps[2*edge+1].bounds
            let stays = s == 1 ? (x.lo >= 0 && y.lo >= 0) : (x.hi <= 0 && y.hi <= 0)
            if stays {
                if endpointSeparated(b,ps) { return .free }
                let first = arrival(ps[2*edge]), second = arrival(ps[2*edge+1])
                if let f = first, let g = second, (f == 0 || f == s), (g == 0 || g == s), (f == s || g == s) {
                    return state
                }
                if case .ordered = incoming, try persistentContact(a,b,ps) { return state }
            }
        }
        if depth >= depthLimit { throw Stop(reason:"ordered_interval_unresolved") }
        let halves = try ps.map { try $0.split() }, half = try I(0.5)
        let middle = try zip(a,b).map { x,y -> V in
            let sx = try x.x + y.x, sy = try x.y + y.y
            return V(x: try sx * half, y: try sy * half)
        }
        // Speculative acquisition never overwrites the incoming state on subdivision.
        let left = try ordered(a,middle,halves.map{$0.left},incoming:incoming,depth:depth+1,
                               depthLimit:depthLimit,nodeLimit:nodeLimit,nodes:&nodes)
        return try ordered(middle,b,halves.map{$0.right},incoming:left,depth:depth+1,
                           depthLimit:depthLimit,nodeLimit:nodeLimit,nodes:&nodes)
    }
    static func certify(_ input: CoveragePairInput) -> CoveragePairOutput {
        let bind = input.binding
        var weakNodes = 0, orderedNodes = 0, weakPassed = false
        func fail(_ reason: String) -> CoveragePairOutput {
            CoveragePairOutput(state:nil,binding:nil,weakCertified:weakPassed,
                               weakNodes:weakNodes,orderedNodes:orderedNodes,rejection:reason)
        }
        do {
            guard SoftBalloon.restorationFloatingPointSupported(), input.start.count == 4, input.end.count == 4,
                  input.start.allSatisfy({$0.x.isFinite && $0.y.isFinite}), input.end.allSatisfy({$0.x.isFinite && $0.y.isFinite}),
                  bind.startBits == input.start.flatMap({[$0.x.bitPattern,$0.y.bitPattern]}),
                  bind.endBits == input.end.flatMap({[$0.x.bitPattern,$0.y.bitPattern]}),
                  bind.key.vertices.count == 4, Set(bind.key.vertices).count == 4,
                  bind.key.vertices.allSatisfy({$0 >= 0}), (0...36).contains(bind.maxDepth),
                  (1...1024).contains(bind.maxNodes), bind.state != nil || bind.initializing else { return fail("invalid_pair_binding") }
            let a = try input.start.map { try V(Vector2(x:$0.x,y:$0.y)) }, b = try input.end.map { try V(Vector2(x:$0.x,y:$0.y)) }
            let original = try polynomials(a,b,start:input.start,end:input.end,structural:false)
            var state: CoveragePairState
            if let old = bind.state {
                if case let .ordered(e,s) = old, !([0,1].contains(e) && [-1,1].contains(s)) { return fail("invalid_state") }
                state = old
            } else if strictSeparation(a,a,original.map{constant($0.c0)}) { state = .free }
            else if let chart = try sourceChart(original,a) { state = chart }
            else if original.allSatisfy({$0.c0.isExactZero}) { state = .unoriented }
            else { return fail("initial_contact_ambiguous") }
            if state == .free && !strictSeparation(a,a,original.map{constant($0.c0)}) { return fail("free_state_not_separated") }
            weakPassed = try weakCertificate(original,depthLimit:bind.maxDepth,nodeLimit:bind.maxNodes,nodes:&weakNodes)
            let separated = endpointSeparated(b,original)
            let output: CoveragePairState
            if state == .unoriented { output = separated ? .free : .unoriented }
            else if state == .free && original.allSatisfy({zero($0)}) { output = separated ? .free : .unoriented }
            else {
                let remaining = bind.maxNodes-weakNodes
                guard remaining > 0 else { return fail("combined_pair_work_limit") }
                let ps = try polynomials(a,b,start:input.start,end:input.end,structural:true)
                if bind.state == nil {
                    if strictSeparation(a,a,ps.map{constant($0.c0)}) { state = .free }
                    else if let chart = try sourceChart(ps,a) { state = chart }
                    else { return fail("cold_unoriented_contact") }
                }
                if case let .ordered(e,s) = state, !weak(ps[2*e].c0,ps[2*e+1].c0,s) { return fail("inherited_side_mismatch") }
                output = try ordered(a,b,ps,incoming:state,depth:0,depthLimit:bind.maxDepth,nodeLimit:remaining,nodes:&orderedNodes)
            }
            return CoveragePairOutput(state:output,binding:bind,weakCertified:true,weakNodes:weakNodes,orderedNodes:orderedNodes)
        } catch let stop as Stop { return fail(stop.reason) }
        catch { return fail("invalid_or_nonfinite_interval") }
    }

    /// Exact common translation of stored binary64 output, not the requested offset.
    /// Supported FP mode is checked by the same source kernel. No state is mutated.
    static func exactTranslation(from a: [CoveragePoint], to b: [CoveragePoint]) -> Bool {
        guard SoftBalloon.restorationFloatingPointSupported(), !a.isEmpty, a.count == b.count,
              a.allSatisfy({$0.x.isFinite && $0.y.isFinite}), b.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else { return false }
        for c in 0..<2 {
            var common: Double?
            for (p,q) in zip(a,b) {
                let x = c == 0 ? p.x : p.y, y = c == 0 ? q.x : q.y
                let d: Double
                if x == y { d = 0 }
                else {
                    guard (x > 0) == (y > 0), x != 0, y != 0 else { return false }
                    let low = min(abs(x),abs(y)), high = max(abs(x),abs(y))
                    guard high >= 2 * Double.leastNormalMagnitude, low >= Double.leastNormalMagnitude,
                          low >= high * 0.5 else { return false }
                    d = SoftBalloon.restorationRoundedSubtract(y,x)
                    guard d.isFinite, d != 0, abs(d) >= Double.leastNormalMagnitude else { return false }
                }
                if let old = common { guard old == d else { return false } } else { common = d }
            }
        }
        return true
    }
}
