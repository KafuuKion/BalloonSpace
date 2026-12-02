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
            guard HydroPoint.dot(b-a,b-a) > 1e-24 else { throw HydrostaticRefusal.invalidGeometry }
            for f in edges.dropFirst(i+1) {
                if e.0 == f.0 || e.0 == f.1 || e.1 == f.0 || e.1 == f.1 { continue }
                if Self.intersects(a,b,positions[f.0],positions[f.1]) || crossesAtVertex(e.0,f) || crossesAtVertex(e.1,f) || crossesAtVertex(f.0,e) || crossesAtVertex(f.1,e) {
                    throw HydrostaticRefusal.intersectingBoundary
                }
            }
        }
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
        let candidates = [arc(knots[0],knots[1]),arc(knots[1],knots[0])].filter { Set(lips).isSubset(of:Set($0.dropFirst().dropLast())) }
        guard candidates.count == 1 else { throw HydrostaticRefusal.ambiguousSeal }
        let removed = Set(candidates[0].dropFirst().dropLast())
        guard removed.isSubset(of:nozzleVertices) else { throw HydrostaticRefusal.ambiguousSeal }
        let retained = outer.filter { !removed.contains($0) }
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
