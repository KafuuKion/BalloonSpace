import Foundation

// Neumaier accumulation. Nonfinite intermediates are refused by callers.
private func stableSum(_ values: [Double]) -> Double {
    var sum = 0.0, correction = 0.0
    for x in values {
        let next = sum + x
        correction += abs(sum) >= abs(x) ? (sum-next)+x : (x-next)+sum
        sum = next
    }
    return sum + correction
}

// Isolated reference contract. Never imported by World2; no activation/commit API.
// Conservative forward-error accounting for represented binary64 inputs.
// Each rounding allowance uses a full ULP, and bound additions round upward.
private func boundAdd(_ a: Double, _ b: Double) -> Double { (a+b).nextUp }
private func boundedSum(_ values: [Double], _ errors: [Double]) -> (value: Double, error: Double) {
    var plain=0.0, bound=0.0
    for (x,error) in zip(values,errors) {
        plain += x
        bound = boundAdd(boundAdd(bound,error),abs(plain).ulp)
    }
    let value=stableSum(values)
    // Include the distance to the compensated result; the plain sum has the explicitly tracked bound.
    bound=boundAdd(bound,abs(value-plain).nextUp)
    return (value,bound)
}

/// Callers explicitly choose either connected-pool physics or the future 2D
/// single-inventory cavity approximation. The latter integrates every interval
/// under one reference head, without claiming independent trapped-pool dynamics.
/// Both retain stock, mass, capacity and geometric-validity checks.
public enum HydrostaticEvaluationContext: Sendable, Equatable {
    case physicalConnectedPools
    case uniformSharedCavityApproximation
}
public enum HydrostaticRefusal: Error, Equatable {
    case invalidGeometry, invalidParameters, ambiguousSeal, intersectingBoundary
    case disconnectedCavity, separatedWetPools, separatedDryPockets
    case capacityExceeded, noDryGasVolume, fullLiquidConstraintUnsupported
    case variableDepthUnsupported, numericalResolution
}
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
public enum CavityDepth: Equatable, Sendable {
    case fixed(Double)
    // Requires G grad(D) and a shared production cavity-volume derivative.
    case productionVariableDepth
}
public struct FixedDepthCavity: Sendable {
    public let positions: [HydroPoint]
    /// First loop is the outer boundary; remaining loops are holes, never reservoirs.
    public let loops: [[Int]]
    public let depth: Double
    public let area: Double
    public var volume: Double { area * depth }

    public init(positions: [HydroPoint], outer: [Int], holes: [[Int]] = [], depth: CavityDepth) throws {
        guard case let .fixed(d) = depth else { throw HydrostaticRefusal.variableDepthUnsupported }
        guard d.isFinite && d > 0 else { throw HydrostaticRefusal.invalidParameters }
        guard !positions.isEmpty, positions.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw HydrostaticRefusal.invalidGeometry }
        var normalized: [[Int]] = []
        var materialNormalized: [[Int]] = []
        var used = Set<Int>()
        for (n, ids) in ([outer] + holes).enumerated() {
            guard ids.count >= 3, Set(ids).count == ids.count,
                  ids.allSatisfy({ positions.indices.contains($0) && !used.contains($0) }) else { throw HydrostaticRefusal.invalidGeometry }
            used.formUnion(ids)
            let boundary=Self.integrationBoundary(positions,ids)
            let a = try Self.checkedArea(positions, boundary)
            guard a.isFinite && abs(a) > 1e-14 else { throw HydrostaticRefusal.invalidGeometry }
            normalized.append((n == 0 ? a > 0 : a < 0) ? boundary : boundary.reversed())
            materialNormalized.append((n == 0 ? a > 0 : a < 0) ? ids : ids.reversed())
        }
        // Conservative finite-scale simple polygon validation, including the new seal chord.
        if let refusal = Self.outlineRefusal(positions, normalized) { throw refusal }
        for hole in normalized.dropFirst() {
            guard Self.contains(positions[hole[0]], positions, normalized[0]) else { throw HydrostaticRefusal.invalidGeometry }
            for other in normalized.dropFirst() where other != hole {
                guard !Self.contains(positions[hole[0]], positions, other) else { throw HydrostaticRefusal.invalidGeometry }
            }
        }
        let signedAreas = normalized.map { Self.areaWithBound(positions,$0) }
        let aggregate=boundedSum(signedAreas.map{$0.value},signedAreas.map{$0.error})
        let a=aggregate.value
        guard a.isFinite, aggregate.error.isFinite, aggregate.error <= 1e-11 * abs(a) else { throw HydrostaticRefusal.numericalResolution }
        guard a > 0, (a*d).isFinite, a*d > 0 else { throw HydrostaticRefusal.invalidGeometry }
        self.positions = positions; self.loops = materialNormalized; self.depth = d; self.area = a
    }

    // Geometry is immutable and was fully checked by init/locallySealed.
    // Keep the existing normalized linear area evaluation order, but do not
    // repeat the quadratic boundary-crossing/containment proof for this same
    // immutable domain. Depth-dependent validity is still checked every time.
    func replacingDepth(_ value: CavityDepth) throws -> Self {
        guard case let .fixed(d)=value else {throw HydrostaticRefusal.variableDepthUnsupported}
        guard d.isFinite,d>0 else {throw HydrostaticRefusal.invalidParameters}
        var normalized:[[Int]]=[],materialNormalized:[[Int]]=[]
        for (n,ids) in loops.enumerated() {
            let boundary=Self.integrationBoundary(positions,ids)
            let a=try Self.checkedArea(positions,boundary)
            guard a.isFinite,abs(a)>1e-14 else {throw HydrostaticRefusal.invalidGeometry}
            normalized.append((n==0 ? a>0:a<0) ? boundary:Array(boundary.reversed()))
            materialNormalized.append((n==0 ? a>0:a<0) ? ids:Array(ids.reversed()))
        }
        let signedAreas=normalized.map{Self.areaWithBound(positions,$0)}
        let aggregate=boundedSum(signedAreas.map{$0.value},signedAreas.map{$0.error})
        let a=aggregate.value
        guard a.isFinite,aggregate.error.isFinite,aggregate.error<=1e-11*abs(a) else {
            throw HydrostaticRefusal.numericalResolution
        }
        guard a>0,(a*d).isFinite,a*d>0 else {throw HydrostaticRefusal.invalidGeometry}
        return Self(validatedGeometry:self,loops:materialNormalized,area:a,depth:d)
    }
    private init(validatedGeometry source:Self,loops:[[Int]],area:Double,depth:Double) {
        self.positions=source.positions;self.loops=loops
        self.area=area;self.depth=depth
    }

    /// The strict simple-outline test of `init` over its normalized loops: the refusal that the
    /// scan of every edge pair in edge order meets first, or nil. That scan takes edge i
    /// (invalidGeometry if it is degenerate), then each later edge j (intersectingBoundary at the
    /// first pair that crosses, or touches across a vertex). So the answer is invalidGeometry when
    /// the first degenerate edge comes no later than the earlier edge of every conflicting pair,
    /// otherwise intersectingBoundary if any pair conflicts.
    ///
    /// Only edges whose bounding boxes, widened by `pad`, overlap can conflict: `intersects`
    /// rejects boxes apart by more than its eps, and its eps is at most `pad` (the same factor of a
    /// coordinate no larger than the largest); a vertex touching an edge lies in both boxes. So
    /// the pairs come from a sweep over the boxes sorted by their left side, and each pair is
    /// tested with the scan's own predicate, earlier edge first: the same answer on every input
    /// without testing all pairs (the wet cavity is validated on every wet evaluation).
    static func outlineRefusal(_ positions: [HydroPoint], _ loops: [[Int]]) -> HydrostaticRefusal? {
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
        func conflict(_ e:(Int,Int),_ f:(Int,Int))->Bool {
            if e.0 == f.0 || e.0 == f.1 || e.1 == f.0 || e.1 == f.1 { return false }
            return Self.intersects(positions[e.0],positions[e.1],positions[f.0],positions[f.1]) || crossesAtVertex(e.0,f) || crossesAtVertex(e.1,f) || crossesAtVertex(f.0,e) || crossesAtVertex(f.1,e)
        }
        let firstDegenerate = edges.firstIndex { e in
            let a = positions[e.0], b = positions[e.1]
            return !(HydroPoint.dot(b-a,b-a) > 1e-24)
        } ?? edges.count
        // Every loop vertex starts one edge.
        var scale = 1.0
        for e in edges { scale = max(scale, abs(positions[e.0].x), abs(positions[e.0].y)) }
        let pad = 1e-12 * scale
        struct Box { let edge: Int, minX: Double, maxX: Double, minY: Double, maxY: Double }
        var boxes = edges.indices.map { k -> Box in
            let a = positions[edges[k].0], b = positions[edges[k].1]
            return Box(edge: k, minX: min(a.x,b.x), maxX: max(a.x,b.x), minY: min(a.y,b.y), maxY: max(a.y,b.y))
        }
        boxes.sort { $0.minX < $1.minX }
        // The earlier edge of the first conflicting pair; pairs from the first degenerate edge on
        // cannot change the answer.
        var first = firstDegenerate
        for i in boxes.indices {
            let s = boxes[i]
            var j = i+1
            while j < boxes.count, boxes[j].minX <= s.maxX+pad {
                let t = boxes[j]; j += 1
                guard t.minY <= s.maxY+pad, s.minY <= t.maxY+pad else { continue }
                let (k, l) = s.edge < t.edge ? (s.edge, t.edge) : (t.edge, s.edge)
                if k < first && conflict(edges[k], edges[l]) { first = k }
            }
        }
        if firstDegenerate < edges.count && first == firstDegenerate { return .invalidGeometry }
        return first < edges.count ? .intersectingBoundary : nil
    }

    /// A weakly-simple material boundary may contain exactly collinear
    /// zero-area backtracks at contact. Only the integration/topology boundary
    /// cancels them; original edge endpoints retain their pressure gradients.
    private static func integrationBoundary(_ positions:[HydroPoint],_ ids:[Int])->[Int] {
        var result=ids, changed=true
        while changed && result.count > 3 {
            changed=false
            for k in result.indices {
                let a=positions[result[(k+result.count-1)%result.count]], b=positions[result[k]], c=positions[result[(k+1)%result.count]]
                if HydroPoint.cross(b-a,c-b) == 0 {result.remove(at:k);changed=true;break}
            }
        }
        return result
    }
    fileprivate var integrationLoops:[[Int]] {loops.map{Self.integrationBoundary(positions,$0)}}

    /// Remove only the unique nozzle-owned outlet arc between two knots.
    /// No global half-plane clipping, material masks, or remote lobe deletion.
    public static func locallySealed(positions: [HydroPoint], outer: [Int], holes: [[Int]] = [],
                                     knots: [Int], lips: [Int], nozzleVertices: Set<Int>, depth: CavityDepth) throws -> Self {
        // Validate the entire supplied domain before dropping the outlet arc.
        let supplied = outer + holes.flatMap { $0 } + knots + lips + Array(nozzleVertices)
        guard !positions.isEmpty, positions.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              supplied.allSatisfy({ positions.indices.contains($0) }),
              outer.count >= 3, holes.allSatisfy({ $0.count >= 3 && Set($0).count == $0.count }),
              Set(outer + holes.flatMap { $0 }).count == outer.count + holes.reduce(0, { $0+$1.count }) else { throw HydrostaticRefusal.invalidGeometry }
        guard knots.count == 2, Set(knots).count == 2, lips.count == 2, Set(lips).count == 2,
              Set(outer).count == outer.count, Set(knots+lips).isSubset(of: Set(outer)) else { throw HydrostaticRefusal.ambiguousSeal }
        func arc(_ a: Int,_ b: Int) -> [Int] {
            var k = outer.firstIndex(of:a)!, result = [a]
            while result.last != b { k = (k+1)%outer.count; result.append(outer[k]) }
            return result
        }
        let retained = try knotSealedOuter(outer:outer,knots:knots,lips:lips,nozzleVertices:nozzleVertices)
        do { return try Self(positions:positions,outer:retained,holes:holes,depth:depth) }
        catch HydrostaticRefusal.intersectingBoundary {
            // A bent tied mouth can put the abstract knot-to-knot chord
            // outside an otherwise valid physical outline. Never waive a
            // physical crossing: validate the full original outline first.
            _ = try Self(positions:positions,outer:outer,holes:holes,depth:depth)
            let mouth = retained.filter { nozzleVertices.contains($0) }
            func visible(_ a:Int,_ b:Int)->Bool {
                let pa=positions[a],pb=positions[b],mid=(pa+pb)*0.5
                for loop in [outer]+holes {for k in loop.indices {
                    let u=loop[k],v=loop[(k+1)%loop.count]
                    if u==a || v==a || u==b || v==b {continue}
                    if Self.intersects(pa,pb,positions[u],positions[v]) {return false}
                }}
                guard Self.contains(mid,positions,outer),
                      !holes.contains(where:{Self.contains(mid,positions,$0)}) else {return false}
                return true
            }
            var best:Self?
            // At most the existing roots/knots: retain every non-nozzle
            // material vertex and every hole. No synthetic vertex, global
            // clipping, moved boundary, stock edit, or family whitelist.
            for a in mouth {for b in mouth where a != b {
                let ids=arc(a,b)
                let omitted=Set(outer).subtracting(ids)
                guard Set(lips).isSubset(of:omitted),omitted.isSubset(of:nozzleVertices),
                      ids.count>=3,visible(a,b),
                      let candidate=try? Self(positions:positions,outer:ids,holes:holes,depth:depth) else {continue}
                if best == nil || candidate.area > best!.area {best=candidate}
            }}
            guard let best else {throw HydrostaticRefusal.intersectingBoundary}
            return best
        }
    }
    /// The outer loop with the unique nozzle-owned outlet arc between the two
    /// knots replaced by the knot-to-knot seal. Callers have validated that the
    /// knots and lips lie on `outer` (locallySealed's guards).
    static func knotSealedOuter(outer: [Int], knots: [Int], lips: [Int], nozzleVertices: Set<Int>) throws -> [Int] {
        func arc(_ a: Int,_ b: Int) -> [Int] {
            var k = outer.firstIndex(of:a)!, result = [a]
            while result.last != b { k = (k+1)%outer.count; result.append(outer[k]) }
            return result
        }
        let candidates = [arc(knots[0],knots[1]),arc(knots[1],knots[0])].filter { Set(lips).isSubset(of:Set($0.dropFirst().dropLast())) }
        guard candidates.count == 1 else { throw HydrostaticRefusal.ambiguousSeal }
        let removed = Set(candidates[0].dropFirst().dropLast())
        guard removed.isSubset(of:nozzleVertices) else { throw HydrostaticRefusal.ambiguousSeal }
        return outer.filter { !removed.contains($0) }
    }
    static func checkedArea(_ p:[HydroPoint],_ ids:[Int]) throws -> Double {
        let result=areaWithBound(p,ids)
        guard result.value != 0 else { throw HydrostaticRefusal.invalidGeometry }
        guard result.value.isFinite, result.error.isFinite,
              result.error <= 1e-11 * abs(result.value) else { throw HydrostaticRefusal.numericalResolution }
        return result.value
    }
    static func areaWithBound(_ p:[HydroPoint],_ ids:[Int]) -> (value:Double,error:Double) {
        let origin=p[ids[0]]
        var terms:[Double]=[], errors:[Double]=[]
        // Bound both products BEFORE subtracting them: abs(det) alone misses near-parallel cancellation.
        func product(_ a:Double,_ b:Double) -> (value:Double,error:Double) {
            let value=a*b, ea=abs(a).ulp, eb=abs(b).ulp
            let propagated=boundAdd(boundAdd((abs(a)*eb).nextUp,(abs(b)*ea).nextUp),(ea*eb).nextUp)
            return (value,boundAdd(propagated,abs(value).ulp))
        }
        for k in ids.indices {
            // One-ULP allowances bound coordinate subtraction from the represented input vertices.
            let a=p[ids[k]]-origin,b=p[ids[(k+1)%ids.count]]-origin
            let left=product(a.x,b.y),right=product(a.y,b.x),det=left.value-right.value
            let detError=boundAdd(boundAdd(left.error,right.error),abs(det).ulp)
            let term=det*0.5,termError=boundAdd((detError*0.5).nextUp,abs(term).ulp)
            terms.append(term);errors.append(termError)
        }
        return boundedSum(terms,errors)
    }
    static func contains(_ q:HydroPoint,_ p:[HydroPoint],_ ids:[Int]) -> Bool {
        var inside = false
        for i in ids.indices {
            let a=p[ids[i]], b=p[ids[(i+1)%ids.count]]
            if (a.y > q.y) != (b.y > q.y), q.x < a.x+(q.y-a.y)*(b.x-a.x)/(b.y-a.y) { inside.toggle() }
        }
        return inside
    }
    static func intersects(_ a:HydroPoint,_ b:HydroPoint,_ c:HydroPoint,_ d:HydroPoint) -> Bool {
        let eps = 1e-12 * max(1,abs(a.x),abs(a.y),abs(b.x),abs(b.y),abs(c.x),abs(c.y),abs(d.x),abs(d.y))
        if max(a.x,b.x)+eps < min(c.x,d.x) || max(c.x,d.x)+eps < min(a.x,b.x) || max(a.y,b.y)+eps < min(c.y,d.y) || max(c.y,d.y)+eps < min(a.y,b.y) { return false }
        let ab=b-a, cd=d-c
        let u=HydroPoint.cross(ab,c-a), v=HydroPoint.cross(ab,d-a), s=HydroPoint.cross(cd,a-c), t=HydroPoint.cross(cd,b-c)
        // A boundary touching itself on a contact plane is weakly simple:
        // the existing winding sweep handles its zero-width contacts. Reject
        // genuine transverse crossings, not point-on-edge or collinear overlap.
        // No physical clearance or approximate crossing is waived here.
        return ((u < 0 && v > 0)||(v < 0 && u > 0)) && ((s < 0 && t > 0)||(t < 0 && s > 0))
    }
}

public struct HydrostaticEvaluation: Sendable {
    public let cavityVolume: Double
    public let liquidVolume: Double
    public let dryGasVolume: Double
    public let level: Double
    public let hydrostaticEnergy: Double
    /// Envelope derivative at fixed stock and geometry; rho*g*G, independent of world origin.
    public let hydrostaticDepthDerivative: Double
    public let gasAndAmbientEnergy: Double
    public let hydrostaticGradient: [HydroPoint]
    public let totalGradient: [HydroPoint]
    public let gasPressure: Double?
    public let wetComponents: Int
    public let dryComponents: Int
    /// Hydrostatic force already includes water weight. Do not add ordinary rho*V*g again.
    public var netWaterForce: HydroPoint { hydrostaticGradient.reduce(.zero,+) * -1 }
    public var energy: Double { hydrostaticEnergy + gasAndAmbientEnergy }
    // No World commit, transport certification, ordinary-weight or inertial-mass API.
}

public enum FixedDepthHydrostatic {
    public static func evaluate(proposal: LiquidInventoryProposal, cavity: FixedDepthCavity,
                                up: HydroPoint = HydroPoint(0,1), density: Double = 998.21,
                                gravity: Double = 9.80665, rt: Double = 2437.384716,
                                ambientPressure: Double = 0,
                                context:HydrostaticEvaluationContext = .physicalConnectedPools) throws -> HydrostaticEvaluation {
        try evaluateWithAreaGradient(proposal:proposal,cavity:cavity,up:up,density:density,
            gravity:gravity,rt:rt,ambientPressure:ambientPressure,context:context).evaluation
    }
    /// The area gradient is already required for the full fixed-depth result.
    /// Return it internally for callers with the same ordered material loops.
    static func evaluateWithAreaGradient(proposal: LiquidInventoryProposal, cavity: FixedDepthCavity,
                                up: HydroPoint, density: Double, gravity: Double, rt: Double,
                                ambientPressure: Double, context:HydrostaticEvaluationContext) throws
        -> (evaluation:HydrostaticEvaluation, areaGradient:[HydroPoint]) {
        guard [up.x,up.y,density,gravity,rt,ambientPressure].allSatisfy({$0.isFinite}),
              abs(HydroPoint.dot(up,up)-1) < 1e-12, density > 0, gravity >= 0, rt > 0, ambientPressure >= 0 else { throw HydrostaticRefusal.invalidParameters }
        // Recheck exact private stock expansion against this geometry, not the caller's ledger scalar.
        do { _ = try proposal.candidate.proposeBookkeepingPiece(pump:.zero,requestedOutput:.zero,unverifiedCavityCapacity:CubicMetres(cavity.volume)) }
        catch { throw HydrostaticRefusal.capacityExceeded }
        // A candidate retaining the empty target has already drained to zero in its proposal.
        let volume=proposal.candidate.volume.value, dry=cavity.volume-volume
        guard dry >= 0 else { throw HydrostaticRefusal.capacityExceeded }
        let n=proposal.candidate.gasSpeciesMoles.reduce(0.0) { $0+$1.moles.value }
        guard n.isFinite, (n*rt).isFinite else { throw HydrostaticRefusal.invalidParameters }
        if n > 0 && dry <= 0 { throw HydrostaticRefusal.noDryGasVolume }
        if volume > 0 && dry <= 0 { throw HydrostaticRefusal.fullLiquidConstraintUnsupported }
        let integrationLoops=cavity.integrationLoops
        // Rotate into a gravity-aligned right-handed frame for the topology sweep.
        let origin=cavity.positions[integrationLoops[0][0]], ids=integrationLoops.flatMap{$0}
        let relative=cavity.positions.map { $0-origin }
        let rotated=relative.map { HydroPoint(up.y*$0.x-up.x*$0.y,HydroPoint.dot(up,$0)) }
        let low=ids.map{rotated[$0].y}.min()!
        // Bottom-centered heights resolve thin liquid layers independently of world translation.
        let points=rotated.map { HydroPoint($0.x,$0.y-low) }
        let heightOrigin=HydroPoint.dot(up,origin)+low
        let bottom=0.0, top=ids.map{points[$0].y}.max()!
        let fullIntegral=wetArea(points,integrationLoops,top)
        guard heightOrigin.isFinite, fullIntegral.isFinite,
              abs(fullIntegral-cavity.area) <= 1e-11*cavity.area else { throw HydrostaticRefusal.numericalResolution }
        let target=volume/cavity.depth
        var lo=bottom, hi=top
        if volume > 0 {
            for _ in 0..<100 {
                let oldLo=lo, oldHi=hi
                let mid=lo+(hi-lo)*0.5
                if wetArea(points,integrationLoops,mid) < target {lo=mid} else {hi=mid}
                // Test after the original update: a rounded midpoint at hi may still move lo.
                // Once both endpoints are unchanged, every remaining pure integral is identical.
                if lo == oldLo && hi == oldHi {break}
            }
        }
        let h=volume == 0 ? bottom : lo+(hi-lo)*0.5
        let measured=wetArea(points,integrationLoops,h)*cavity.depth
        guard measured.isFinite, abs(measured-volume) <= 1e-11*volume,
              (volume == 0 || measured > 0) else { throw HydrostaticRefusal.numericalResolution }
        // The topology sweep merges heights at 64 ULPs. Do not label an unresolved layer a separated pool.
        if volume > 0 && h <= 64*max(1,abs(h)).ulp { throw HydrostaticRefusal.numericalResolution }
        if n > 0 && top-h <= 64*max(1,abs(top)).ulp { throw HydrostaticRefusal.numericalResolution }
        guard try components(points,integrationLoops,nil) == 1 else { throw HydrostaticRefusal.disconnectedCavity }
        let wet=try components(points,integrationLoops,h)
        if volume > 0 && wet == 0 { throw HydrostaticRefusal.numericalResolution }
        if volume > 0 && wet != 1 && context == .physicalConnectedPools { throw HydrostaticRefusal.separatedWetPools }
        let dryCount=try components(points.map{HydroPoint(-$0.x,-$0.y)},integrationLoops,-h)
        if n > 0 && dryCount == 0 { throw HydrostaticRefusal.numericalResolution }
        if n > 0 && dryCount != 1 && context == .physicalConnectedPools { throw HydrostaticRefusal.separatedDryPockets }
        let w=density*gravity*cavity.depth
        var g=0.0, gradient=Array(repeating:HydroPoint.zero,count:points.count), areaGradient=gradient
        for loop in cavity.loops { for k in loop.indices {
            let a=loop[k],b=loop[(k+1)%loop.count],e=cavity.positions[b]-cavity.positions[a], normal=HydroPoint(e.y,-e.x)
            let da=points[a].y-h, db=points[b].y-h
            g += HydroPoint.dot(up,normal)*edge(da,db,2)
            let (wa,wb)=weighted(da,db)
            gradient[a]=gradient[a]+normal*(w*wa); gradient[b]=gradient[b]+normal*(w*wb)
            areaGradient[a]=areaGradient[a]+normal*0.5; areaGradient[b]=areaGradient[b]+normal*0.5
        } }
        let pressure=n > 0 ? n*rt/dry : 0
        // 1 m³ reference affects only energy zero. Same V=D*A supplies EOS and its gradient.
        let gasEnergy=(n > 0 ? -n*rt*log(dry) : 0)+ambientPressure*cavity.volume
        let total=zip(gradient,areaGradient).map{$0+$1*(cavity.depth*(ambientPressure-pressure))}
        let weight=density*gravity*volume
        let energy=w*(g+h*target)+weight*heightOrigin
        let force=gradient.reduce(HydroPoint.zero,+) * -1
        let totalResultant=total.reduce(HydroPoint.zero,+)
        let absoluteLevel=h+heightOrigin
        guard [energy,gasEnergy,energy+gasEnergy,pressure,absoluteLevel,weight,force.x,force.y,totalResultant.x,totalResultant.y].allSatisfy({$0.isFinite}),
              gradient.allSatisfy({$0.x.isFinite && $0.y.isFinite}), total.allSatisfy({$0.x.isFinite && $0.y.isFinite}),
              (n == 0 || pressure > 0), (gravity == 0 || volume == 0 || weight > 0),
              abs(force.x+up.x*weight) <= 1e-10*weight,
              abs(force.y+up.y*weight) <= 1e-10*weight else { throw HydrostaticRefusal.numericalResolution }
        return (HydrostaticEvaluation(cavityVolume:cavity.volume,liquidVolume:volume,dryGasVolume:dry,level:absoluteLevel,hydrostaticEnergy:energy,hydrostaticDepthDerivative:density*gravity*g,gasAndAmbientEnergy:gasEnergy,hydrostaticGradient:gradient,totalGradient:total,gasPressure:n > 0 ? pressure:nil,wetComponents:wet,dryComponents:dryCount),areaGradient)
    }
    static func edge(_ a:Double,_ b:Double,_ power:Int) -> Double {
        if a >= 0 && b >= 0 {return 0}
        if a <= 0 && b <= 0 {return power == 1 ? (a+b)*0.5 : (a*a+a*b+b*b)/6}
        let d=min(a,b), s=d/(d-max(a,b))
        return power == 1 ? s*d/2 : s*d*d/6
    }
    static func weighted(_ a:Double,_ b:Double) -> (Double,Double) {
        if a >= 0 && b >= 0 {return (0,0)}
        if a <= 0 && b <= 0 {return (a/3+b/6,a/6+b/3)}
        if a < 0 {let s=a/(a-b);return (a*(s/2-s*s/6),a*s*s/6)}
        let t=b/(b-a);return (b*t*t/6,b*(t/2-t*t/6))
    }
    static func wetArea(_ p:[HydroPoint],_ loops:[[Int]],_ h:Double) -> Double {
        stableSum(loops.flatMap { loop in loop.indices.map { k in
            let a=p[loop[k]],b=p[loop[(k+1)%loop.count]]
            return -(b.x-a.x)*edge(a.y-h,b.y-h,1)
        } })
    }
    // Shared-reference cavity connectivity includes zero-width material contact.
    // Contact is not an implicit hydraulic seal. Clipped boundary chains may
    // join adjacent positive-area intervals, but never cross above the water
    // level; genuinely separated pools still remain separate. This changes
    // no integration area, material gradient, stock, or physical positions.
    static func components(_ p:[HydroPoint],_ loops:[[Int]],_ ceiling:Double?) throws -> Int {  // P3-TEMP
        guard P3XCheck.on else { return try componentsSweep(p, loops, ceiling) }  // P3-TEMP
        let got = P3XCheck.outcome { try componentsSweep(p, loops, ceiling) }, want = P3XCheck.outcome { try P3XCheck.reference(p, loops, ceiling) }  // P3-TEMP
        P3XCheck.record(want, got, ceiling == nil ? "whole" : (ceiling! >= 0 ? "wet" : "dry"), loops.reduce(0) { $0 + $1.count })  // P3-TEMP
        if case .refused(let r) = got { throw r }  // P3-TEMP
        if case .count(let n) = got { return n }  // P3-TEMP
        fatalError("P3XCheck: unexpected error")  // P3-TEMP
    }  // P3-TEMP
    static func componentsSweep(_ p:[HydroPoint],_ loops:[[Int]],_ ceiling:Double?) throws -> Int {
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

// MARK: - Material loop folds

/// What the wet cavity does with an outline the strict simple-outline seal
/// refuses for a crossing (FixedDepthCavity.resolvingLoopFolds).
public enum WetCrossingResolution: Sendable, Equatable {
    /// The strict simple-outline cavity only: every crossing refuses.
    case strictOutline
    /// Crossings of one material loop whose nearest endpoints are at most
    /// `ring` edges apart along that loop (the dry membrane's local ring,
    /// SoftBalloon.numericalSelfContactLocalRing) are resolved, shorter side
    /// first; farther crossings and crossings between loops refuse.
    case localRing(Int)
    /// Every crossing within one material loop is resolved, shorter side first,
    /// however far apart along the loop; crossings between loops still refuse.
    case withinLoop
}

/// A wet outline with the crossings of its material loops resolved.
///
/// The dry membrane solver keeps one self-crossing invariant: two edges of one
/// material loop may cross when they are at most a local ring apart
/// (`SoftBalloon.numericalSelfContactLocalRing`, measured along the material
/// loop, nozzle included); only remote pairs count. Local folds therefore
/// occur in accepted frames, and a body pressed flat under water can carry a
/// remote crossing of one loop for a substep. A crossing of one loop cuts it
/// into a fold loop and the rest. The fold loop's membrane has the same fluid
/// (an inward curl) or none (an outward twist) on both sides, so it holds no
/// cavity water and carries no cavity load. Each crossing the resolution
/// admits (WetCrossingResolution) is resolved by cutting the shorter side (in
/// edges) out at the crossing point, innermost first, until the outline is
/// simple; level, pressure and load then come from that current outline. A
/// crossing between different loops, or one the resolution does not admit,
/// still refuses.
///
/// The crossing point is stored twice, once per crossing edge, joined by a
/// zero-length edge, so its load returns to the endpoints of the edge it lies
/// on with that edge's linear shape functions. That is the exact derivative of
/// the resolved cavity's energy: the cut point slides along both edges, which
/// moves no boundary to first order.
struct LoopFoldResolution {
    /// Material positions, then the crossing points.
    let positions: [HydroPoint]
    let outer: [Int]
    let holes: [[Int]]
    let materialCount: Int
    /// positions[materialCount+k] lies on edge (a,b) at parameter t.
    let carriers: [(a: Int, b: Int, t: Double)]
    var folds: Int { carriers.count/2 }

    func materialGradient(_ g: [HydroPoint]) -> [HydroPoint] {
        var result = Array(g[0..<materialCount])
        for (k,c) in carriers.enumerated() {
            let value = g[materialCount+k]
            result[c.a] = result[c.a]+value*(1-c.t)
            result[c.b] = result[c.b]+value*c.t
        }
        return result
    }
    func materialEvaluation(_ e: HydrostaticEvaluation) -> HydrostaticEvaluation {
        HydrostaticEvaluation(cavityVolume:e.cavityVolume,liquidVolume:e.liquidVolume,dryGasVolume:e.dryGasVolume,
            level:e.level,hydrostaticEnergy:e.hydrostaticEnergy,hydrostaticDepthDerivative:e.hydrostaticDepthDerivative,
            gasAndAmbientEnergy:e.gasAndAmbientEnergy,hydrostaticGradient:materialGradient(e.hydrostaticGradient),
            totalGradient:materialGradient(e.totalGradient),gasPressure:e.gasPressure,
            wetComponents:e.wetComponents,dryComponents:e.dryComponents)
    }
}

/// Diagnostic counts of wet evaluations that resolved loop folds, and the
/// time spent resolving and validating their outlines.
enum LoopFoldStatistics {
    private static let lock = NSLock()
    private static var storedEvaluations = 0, storedFolds = 0
    private static var storedNanoseconds: UInt64 = 0
    static func record(folds: Int, nanoseconds: UInt64) {
        lock.lock(); storedEvaluations += 1; storedFolds += folds; storedNanoseconds &+= nanoseconds; lock.unlock()
    }
    static var snapshot: (evaluations: Int, folds: Int, nanoseconds: UInt64) {
        lock.lock(); defer { lock.unlock() }
        return (storedEvaluations, storedFolds, storedNanoseconds)
    }
}

extension FixedDepthCavity {
    /// `loops`: the sealed outer loop, then the holes (the seal is an edge
    /// between its two knots). `rings`: the material loops that define ring
    /// distance (full outer loop including the nozzle, then the holes). A
    /// crossing is resolved when both edges lie on one ring and `resolution`
    /// admits their ring distance (nearest endpoints, as the dry invariant
    /// measures it: SoftBalloon.isMaterialRemoteSelfIntersectionPair); it
    /// refuses with intersectingBoundary on any other crossing. A crossing is
    /// what the simple-outline validator refuses: transverse, or through a
    /// vertex that lies exactly on another edge with its neighbours on both
    /// sides (the cut point is that vertex). The caller validates the result as
    /// a simple outline.
    static func resolvingLoopFolds(positions: [HydroPoint], loops: [[Int]], rings: [[Int]],
                                   resolution: WetCrossingResolution) throws -> LoopFoldResolution {
        let maximumRing: Int
        switch resolution {
        case .strictOutline: throw HydrostaticRefusal.intersectingBoundary
        case .localRing(let ring):
            guard ring > 0 else { throw HydrostaticRefusal.intersectingBoundary }
            maximumRing = ring
        case .withinLoop: maximumRing = .max
        }
        var slot: [Int:(ring: Int, index: Int, count: Int)] = [:]
        for (r,ids) in rings.enumerated() { for (k,v) in ids.enumerated() { slot[v] = (r,k,ids.count) } }
        func admits(_ e: (Int,Int), _ f: (Int,Int)) -> Bool {
            var nearest = Int.max
            for u in [e.0,e.1] { for v in [f.0,f.1] {
                guard let a = slot[u], let b = slot[v], a.ring == b.ring else { return false }
                let d = abs(a.index-b.index)
                nearest = min(nearest,d,a.count-d)
            } }
            return nearest <= maximumRing
        }
        let materialCount = positions.count
        var points = positions
        var carriers: [(a: Int, b: Int, t: Double)] = []
        var ids = loops
        // The edge each segment ids[k] -> ids[k+1] lies on; nil for the zero-length joint at a cut.
        var on: [[(Int,Int)?]] = loops.map { l in l.indices.map { (l[$0],l[($0+1)%l.count]) } }
        func parameter(_ p: Int, _ e: (Int,Int)) -> Double {
            p == e.0 ? 0 : p == e.1 ? 1 : carriers[p-materialCount].t
        }
        let limit = loops.reduce(0) { $0+$1.count }
        struct Segment { let loop: Int, k: Int, p0: Int, p1: Int, minX: Double, maxX: Double, minY: Double, maxY: Double }
        // The start vertex of `s` lies on `t` and its neighbours are on both sides
        // (the validator's crossing through a vertex).
        func crossesThroughStart(_ s: Segment, _ t: Segment) -> Bool {
            let v = points[s.p0], c = points[t.p0], d = points[t.p1], cd = d-c
            guard HydroPoint.cross(cd,v-c) == 0, v.x >= min(c.x,d.x), v.x <= max(c.x,d.x),
                  v.y >= min(c.y,d.y), v.y <= max(c.y,d.y) else { return false }
            let loop = ids[s.loop]
            let x = HydroPoint.cross(cd,points[loop[(s.k+loop.count-1)%loop.count]]-c), y = HydroPoint.cross(cd,points[s.p1]-c)
            return (x < 0 && y > 0) || (x > 0 && y < 0)
        }
        while true {
            // Every transverse crossing, by a sweep over segments sorted by their
            // left end (a crossing point lies in both bounding boxes).
            var segments: [Segment] = []
            for (la,loop) in ids.enumerated() {
                let carried = on[la]
                for k in loop.indices where carried[k] != nil {
                    let p0 = loop[k], p1 = loop[(k+1)%loop.count], a = points[p0], b = points[p1]
                    segments.append(Segment(loop:la,k:k,p0:p0,p1:p1,minX:min(a.x,b.x),maxX:max(a.x,b.x),
                        minY:min(a.y,b.y),maxY:max(a.y,b.y)))
                }
            }
            segments.sort { $0.minX < $1.minX }
            let margin = 1e-9
            var cut: (loop: Int, k: Int, l: Int, span: Int, x: HydroPoint, tk: Double, tl: Double)?
            for i in segments.indices {
                let si = segments[i]
                var j = i+1
                while j < segments.count, segments[j].minX <= si.maxX+margin {
                    defer { j += 1 }
                    let sj = segments[j]
                    guard sj.minY <= si.maxY+margin, si.minY <= sj.maxY+margin else { continue }
                    // Order the pair along the loops: first (loop, index) first.
                    let (s,t) = (si.loop,si.k) < (sj.loop,sj.k) ? (si,sj) : (sj,si)
                    if s.p0 == t.p0 || s.p0 == t.p1 || s.p1 == t.p0 || s.p1 == t.p1 { continue }
                    let a = points[s.p0], b = points[s.p1], c = points[t.p0], d = points[t.p1]
                    let transverse = Self.intersects(a,b,c,d)
                    let throughS = !transverse && crossesThroughStart(s,t)
                    let throughT = !transverse && !throughS && crossesThroughStart(t,s)
                    guard transverse || throughS || throughT else { continue }
                    let e = on[s.loop][s.k]!, f = on[t.loop][t.k]!
                    guard s.loop == t.loop, admits(e,f) else { throw HydrostaticRefusal.intersectingBoundary }
                    let k = s.k, l = t.k, m = ids[s.loop].count, span = min(l-k-1, m-(l-k)-1)
                    if let best = cut, (best.span,best.loop,best.k) <= (span,s.loop,k) { continue }
                    let ab = b-a, cd = d-c
                    let u: Double, v: Double, x: HydroPoint
                    if throughS {
                        u = 0; v = min(max(HydroPoint.dot(a-c,cd)/HydroPoint.dot(cd,cd),0),1); x = a
                    } else if throughT {
                        v = 0; u = min(max(HydroPoint.dot(c-a,ab)/HydroPoint.dot(ab,ab),0),1); x = c
                    } else {
                        let den = HydroPoint.cross(ab,cd)
                        u = min(max(HydroPoint.cross(c-a,cd)/den,0),1)
                        v = min(max(HydroPoint.cross(c-a,ab)/den,0),1)
                        x = a+ab*u
                    }
                    let tk = parameter(s.p0,e)+u*(parameter(s.p1,e)-parameter(s.p0,e))
                    let tl = parameter(t.p0,f)+v*(parameter(t.p1,f)-parameter(t.p0,f))
                    cut = (s.loop,k,l,span,x,tk,tl)
                }
            }
            guard let c = cut else { break }
            guard carriers.count < 2*limit else { throw HydrostaticRefusal.intersectingBoundary }
            var loop = ids[c.loop], edges = on[c.loop]
            var k = c.k, l = c.l, tk = c.tk, tl = c.tl
            let m = loop.count
            if m-(l-k)-1 < l-k-1 {
                // The short side runs past the loop start: rotate it inside.
                loop = Array(loop[l...]+loop[..<l]); edges = Array(edges[l...]+edges[..<l])
                (k,l) = (0,k+m-l); (tk,tl) = (tl,tk)
            }
            let ek = edges[k]!, el = edges[l]!
            let enter = points.count, leave = enter+1
            points.append(c.x); points.append(c.x)
            carriers.append((ek.0,ek.1,tk)); carriers.append((el.0,el.1,tl))
            ids[c.loop] = Array(loop[...k])+[enter,leave]+Array(loop[(l+1)...])
            on[c.loop] = Array(edges[..<k])+[ek,nil,el]+Array(edges[(l+1)...])
        }
        return LoopFoldResolution(positions:points,outer:ids[0],holes:Array(ids.dropFirst()),
            materialCount:materialCount,carriers:carriers)
    }
}

// P3-INSTR-BEGIN (temporary, never committed): BS_P3_XCHECK=1 compares every components() call with the full scan.
enum P3XCheck {
    static let on = ProcessInfo.processInfo.environment["BS_P3_XCHECK"] == "1"
    static let lock = NSLock()
    nonisolated(unsafe) static var counts: [String: Int] = [:]
    nonisolated(unsafe) static var registered = false
    enum Outcome: Equatable { case count(Int), refused(HydrostaticRefusal), failed(String) }
    static func outcome(_ body: () throws -> Int) -> Outcome {
        do { return .count(try body()) } catch let r as HydrostaticRefusal { return .refused(r) } catch { return .failed("\(error)") }
    }
    static func record(_ want: Outcome, _ got: Outcome, _ kind: String, _ edges: Int) {
        lock.lock()
        if !registered { registered = true; atexit { P3XCheck.lock.lock(); FileHandle.standardError.write("[p3xcheck] \(P3XCheck.counts.sorted { $0.key < $1.key })\n".data(using: .utf8)!); P3XCheck.lock.unlock() } }
        let label: String
        switch want { case .count(let n): label = n >= 3 ? "3+" : "\(n)"; case .refused(let r): label = "\(r)"; case .failed: label = "error" }
        counts[want == got ? "same \(kind) \(label)" : "DIFF", default: 0] += 1
        counts["edges>=100", default: 0] += edges >= 100 ? 1 : 0
        lock.unlock()
        precondition(want == got, "P3XCheck mismatch: scan \(want) sweep \(got)")
    }

        static func reference(_ p:[HydroPoint],_ loops:[[Int]],_ ceiling:Double?) throws -> Int {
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
}
// P3-INSTR-END
