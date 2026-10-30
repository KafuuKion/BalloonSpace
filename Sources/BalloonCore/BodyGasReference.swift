#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
// ISOLATED CANDIDATE: exact final-domain topology/mesh validation remains an owner precondition.
import Foundation

/// Isolated prototype, not production identity admission. Build without fast-math.
/// Requires IEEE-754 binary64 operations and correctly rounded squareRoot().
public enum BodyReferenceError: Error { case refused(String) }

public struct BodyInterval: Equatable, Sendable {
    public let lo: Double
    public let hi: Double
    public init(_ value: Double) throws {
        guard value.isFinite else { throw BodyReferenceError.refused("nonfinite interval") }
        lo = value; hi = value
    }
    public init(lo: Double, hi: Double) throws {
        guard lo.isFinite, hi.isFinite, lo <= hi else { throw BodyReferenceError.refused("invalid interval") }
        self.lo = lo; self.hi = hi
    }
    fileprivate init(rawLo: Double, rawHi: Double) { lo = rawLo; hi = rawHi }
    fileprivate static func point(_ x: Double) -> Self { Self(rawLo: x, rawHi: x) }
    fileprivate static var invalid: Self { Self(rawLo: .nan, rawHi: .nan) }
    fileprivate var valid: Bool { lo.isFinite && hi.isFinite && lo <= hi }
    public var midpoint: Double { lo * 0.5 + hi * 0.5 }
    public var width: Double { hi - lo }
    public func contains(_ x: Double) -> Bool { lo <= x && x <= hi }
    fileprivate func checked() throws -> Self {
        guard valid else { throw BodyReferenceError.refused("nonfinite/unresolved interval operation") }
        return self
    }
    fileprivate static func + (a: Self, b: Self) -> Self {
        guard a.valid, b.valid else { return .invalid }
        return Self(rawLo: (a.lo + b.lo).nextDown, rawHi: (a.hi + b.hi).nextUp)
    }
    fileprivate static prefix func - (a: Self) -> Self { Self(rawLo: -a.hi, rawHi: -a.lo) }
    fileprivate static func - (a: Self, b: Self) -> Self { a + (-b) }
    fileprivate static func * (a: Self, b: Self) -> Self {
        guard a.valid, b.valid else { return .invalid }
        let v = [a.lo*b.lo, a.lo*b.hi, a.hi*b.lo, a.hi*b.hi]
        guard v.allSatisfy({ $0.isFinite }) else { return .invalid }
        return Self(rawLo: v.min()!.nextDown, rawHi: v.max()!.nextUp)
    }
    fileprivate static func / (a: Self, b: Self) -> Self {
        guard a.valid, b.valid, b.lo > 0 || b.hi < 0 else { return .invalid }
        return a * Self(rawLo: (1/b.hi).nextDown, rawHi: (1/b.lo).nextUp)
    }
    fileprivate func squared() -> Self {
        guard valid else { return .invalid }
        let a = lo*lo, b = hi*hi
        return Self(rawLo: lo <= 0 && hi >= 0 ? 0 : max(0, min(a,b).nextDown), rawHi: max(a,b).nextUp)
    }
    fileprivate func squareRoot() -> Self {
        guard valid, lo >= 0 else { return .invalid }
        return Self(rawLo: max(0, lo.squareRoot().nextDown), rawHi: hi.squareRoot().nextUp)
    }
    fileprivate func clipped(_ lower: Double, _ upper: Double) -> Self {
        guard valid else { return .invalid }
        return Self(rawLo: max(lower,min(upper,lo)), rawHi: max(lower,min(upper,hi)))
    }
    fileprivate func nonnegative() -> Self { clipped(0, .greatestFiniteMagnitude) }
}

public final class BodyGasReference: Sendable {
    public typealias Interval = BodyInterval
    public struct Point: Sendable { public let x: Double; public let y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }
    public struct Edge: Sendable {
        public let start: Int; public let end: Int; public let rest: Double; public let cap: Double; public let isBody: Bool
        public init(start: Int, end: Int, rest: Double, cap: Double, isBody: Bool) {
            self.start=start; self.end=end; self.rest=rest; self.cap=cap; self.isBody=isBody
        }
    }
    public struct Environment: Sendable, Equatable {
        public let pressure: Double; public let rt: Double
        public init(pressure: Double, rt: Double) throws {
            guard pressure.isFinite, rt.isFinite, pressure > 0, rt > 0 else { throw BodyReferenceError.refused("positive finite ambient and RT required") }
            self.pressure=pressure; self.rt=rt
        }
    }
    public struct Law: Sendable {
        public let c1: Double; public let c2: Double; public let t0: Double; public let limit: Double; public let hardenExponent: Double
        public init(c1: Double, c2: Double, t0: Double, limit: Double, hardenExponent: Double = 4) throws {
            guard [c1,c2,t0,limit].allSatisfy({$0.isFinite}), c1 >= 0, c2 >= 0, t0 > 0, limit > 1, hardenExponent.isFinite, hardenExponent > 0 else { throw BodyReferenceError.refused("invalid monotone law") }
            self.c1=c1; self.c2=c2; self.t0=t0; self.limit=limit; self.hardenExponent=hardenExponent
        }
        fileprivate func tension(_ lambda: Interval) -> Interval {
            func value(_ x: Double) -> Interval {
                if x <= 1 { return .point(0) }
                let l = Interval.point(x), l2 = l.squared(), l6 = l2*l2*l2
                let h = ((l2 - .point(1))/(Interval.point(limit).squared() - .point(1))).clipped(0,0.999)
                // Default exponent keeps the original arithmetic exactly. Other
                // positive exponents use outward-padded libm values, a numerical
                // approximation rather than a new formal interval certificate.
                return (.point(2) * .point(t0)*(.point(c1) + .point(c2)*l2)*(.point(1) - .point(1)/l6)/(.point(1) - (hardenExponent == 4 ? h.squared().squared() : Interval(rawLo: pow(h.lo,hardenExponent).nextDown, rawHi: pow(h.hi,hardenExponent).nextUp).clipped(0,1)))).nonnegative()
            }
            guard lambda.valid, lambda.lo >= 0 else { return .invalid }
            let a=value(lambda.lo), b=value(lambda.hi)
            guard a.valid, b.valid else { return .invalid }
            return Interval(rawLo:a.lo,rawHi:b.hi)
        }
    }
    public enum Endpoint: Int, Sendable { case deflated = -1, normal = 0, maximum = 1 }
    public struct State: Sendable {
        public let area: Interval; public let fullPerimeter: Interval; public let bodyLambda: Interval
        public let volume: Interval; public let pressure: Interval; public let stock: Interval
    }
    public struct CanonicalStock: Sendable {
        fileprivate let owner: UUID
        public let endpoint: Endpoint
        public let state: State
        public var enclosure: Interval { state.stock }
    }
    public struct Root: Sendable { public let lower: Double; public let upper: Double; public let iterations: Int }
    /// Finite, nondegenerate pose measurements only. This is neither a root
    /// domain certificate nor physical owner/cap acceptance.
    public struct FinitePoseMeasurement: Sendable {
        fileprivate let owner: UUID
        public let area: Interval; public let fullPerimeter: Interval; public let bodyLambda: Interval
    }
    public struct TrialSnapshot: Sendable {
        fileprivate let owner: UUID
        public let area: Interval; public let fullPerimeter: Interval; public let bodyLambda: Interval
        /// Conservative lower enclosure bound, not an enlarged physical cap.
        public let strictUpperArea: Double
    }
    /// Separate bulk-constitutive demand domain. Never a physical pose admission,
    /// and deliberately not convertible to an all-edge TrialSnapshot.
    public static let bulkDemandVersion = "dry-body-bulk-extended-demand-v2"
    public struct BulkDemandSnapshot: Sendable {
        fileprivate let owner: UUID
        fileprivate let edgeLengths: [Interval]
        public let domainVersion: String
        public let area: Interval; public let fullPerimeter: Interval; public let bodyLambda: Interval
        public let bulkLambdaCeiling: Interval
        /// Historical cap-derived area, retained for diagnostics only. Numerical
        /// bulk demand may extend beyond it; strict TrialSnapshot is unchanged.
        public let strictUpperArea: Double
    }
    public enum DemandCapStatus: String, Sendable {
        case strictlyBelowCap, atOrAboveCap, unresolved
    }
    public struct DemandEdgeDiagnostic: Sendable {
        public let edgeIndex: Int; public let start: Int; public let end: Int; public let isBody: Bool
        public let scaledLength: Interval; public let cap: Double; public let status: DemandCapStatus
    }
    public struct BulkDemandEvaluation: Sendable {
        public let state: State
        /// Homothetic demand conflicts only. Even all strictlyBelowCap never
        /// certifies contact, orientation, CCD, freshness or physical acceptance.
        public let capDiagnostics: [DemandEdgeDiagnostic]
    }
    private struct IP { let x: Interval; let y: Interval }
    private let owner = UUID()
    /// Explicit arithmetic policy selected by authenticated scaled-hole construction.
    /// Default keeps existing ordinary, diagnostic and neutral1x operation order.
    private let stablePoseArea: Bool
    private let poses: [[IP]]
    private let areaCycles: [[Int]]
    private let edges: [Edge]
    private let bodyRest: Interval
    public let normalVolume: Double
    public let law: Law
    public let canonicalEnvironment: Environment
    public let deflatedArea: Interval
    public let normalArea: Interval
    public let maximumArea: Interval
    public let monotonicityCertificates: [[Interval]]
    public static let version = "dry-body-perimeter-v1-swift-prototype"
    public static let holeTopologyVersion = "signed-disjoint-body-cycles/1"

    /// Inputs must already be authenticated by the installation/birth adapter.
    /// No liquid, rigid, vacuum, or legacy-reference migration API is provided.
    /// Compatibility entry point for the existing five disk families.
    public convenience init(poses points:[[Point]],areaIndices:[Int],edges:[Edge],normalVolume:Double,law:Law,canonicalEnvironment:Environment) throws {
        try self.init(poses:points,areaCycles:[areaIndices],edges:edges,normalVolume:normalVolume,law:law,canonicalEnvironment:canonicalEnvironment)
    }
    public convenience init(poses points: [[Point]], areaCycles: [[Int]], edges: [Edge], normalVolume: Double, law: Law, canonicalEnvironment: Environment,
                stablePoseArea: Bool = false) throws {
        try self.init(poses:points,areaCycles:areaCycles,edges:edges,normalVolume:normalVolume,
            law:law,canonicalEnvironment:canonicalEnvironment,stablePoseArea:stablePoseArea,requireAuthoredCaps:true)
    }
    /// Numerical authored targets may exceed old material caps. This does not
    /// enlarge immutable mechanical caps or certify an actual physical endpoint.
    public init(poses points: [[Point]], areaCycles: [[Int]], edges: [Edge], normalVolume: Double, law: Law, canonicalEnvironment: Environment,
                stablePoseArea: Bool, requireAuthoredCaps: Bool) throws {
        guard points.count == 3, let count=points.first?.count, (3...2048).contains(count), points.allSatisfy({$0.count == count && $0.allSatisfy({$0.x.isFinite && $0.y.isFinite})}), normalVolume.isFinite, normalVolume > 0 else { throw BodyReferenceError.refused("invalid bounded poses/volume") }
        guard (1...32).contains(areaCycles.count), areaCycles.allSatisfy({ ids in (3...count).contains(ids.count) && Set(ids).count == ids.count && ids.allSatisfy({ (0..<count).contains($0) }) }), Set(areaCycles.flatMap({$0})).count == areaCycles.flatMap({$0}).count, (1...2048).contains(edges.count), edges.contains(where:{$0.isBody}) else { throw BodyReferenceError.refused("invalid bounded topology") }
        var seen=Set<String>()
        for e in edges {
            guard (0..<count).contains(e.start), (0..<count).contains(e.end), e.start != e.end, e.rest.isFinite, e.cap.isFinite, e.rest > 0, e.cap > 0, seen.insert("\(e.start):\(e.end)").inserted else { throw BodyReferenceError.refused("invalid/duplicate edge") }
        }
        let poses=points.map{$0.map{IP(x:.point($0.x),y:.point($0.y))}}
        // Cycle direction is input formatting, not a shape constraint. Normalize
        // once from the first authored pose, then keep checking every state so a
        // later real inversion or crossing still fails at the geometry boundary.
        let normalizedAreaCycles = try areaCycles.enumerated().map { index, ids -> [Int] in
            let signed = Self.area(poses[0], [ids])
            guard signed.valid, signed.lo > 0 || signed.hi < 0 else {
                throw BodyReferenceError.refused("unresolved authored cycle winding")
            }
            let wantsPositive = index == 0
            let isPositive = signed.lo > 0
            guard wantsPositive == isPositive else { return [ids[0]] + Array(ids.dropFirst().reversed()) }
            return ids
        }
        let areas=poses.map{Self.tightAuthoredArea($0,normalizedAreaCycles)}
        guard areas.allSatisfy({$0.valid}), 0 < areas[0].lo, areas[0].hi < areas[1].lo, areas[1].hi < areas[2].lo, (Interval.point(3) / .point(5)*areas[1]-areas[0]).lo > 0 else { throw BodyReferenceError.refused("invalid endpoint area/slack span") }
        for p in poses { try Self.validate(p,normalizedAreaCycles,edges,requireCurrentCaps:requireAuthoredCaps) }
        let rest=edges.filter{$0.isBody}.reduce(Interval.point(0)){$0 + .point($1.rest)}
        guard rest.valid, rest.lo > 0 else { throw BodyReferenceError.refused("invalid body rest") }
        var proofs=[[Interval]]()
        for k in 0..<2 {
            let p=poses[k], q=poses[k+1], d=zip(p,q).map{IP(x:$1.x-$0.x,y:$1.y-$0.y)}
            let quadratic=Self.area(d,normalizedAreaCycles), linear=areas[k+1]-areas[k]-quadratic
            let areaDerivative=Interval(rawLo:min(linear.lo,(linear + .point(2)*quadratic).lo),rawHi:max(linear.hi,(linear + .point(2)*quadratic).hi))
            var full=Interval.point(0), body=Interval.point(0)
            for e in edges {
                let v=Self.vector(p,e), dv=Self.vector(d,e)
                let derivative=(v.x*dv.x+v.y*dv.y)/Self.lengthSquared(p,e).squareRoot()
                full=full+derivative
                if e.isBody { body=body+derivative }
            }
            guard [areaDerivative,full,body].allSatisfy({$0.valid && $0.lo > 0}) else { throw BodyReferenceError.refused("continuum monotonicity unresolved") }
            proofs.append([areaDerivative,full,body])
        }
        self.stablePoseArea=stablePoseArea
        self.poses=poses; self.areaCycles=normalizedAreaCycles; self.edges=edges; self.bodyRest=rest
        self.normalVolume=normalVolume; self.law=law; self.canonicalEnvironment=canonicalEnvironment
        deflatedArea=areas[0]; normalArea=areas[1]; maximumArea=areas[2]; monotonicityCertificates=proofs
    }
    /// Bounded floating expansion for a tight authored area anchor, also reused by
    /// explicitly opted-in finite-point pose snapshots. The guarded arithmetic and
    /// wider safe fallback are identical for both uses.
    /// Product guard guarantees exact FMA product residuals and error-free sums
    /// without under/overflow; unsupported magnitudes keep the wider safe path.
    /// Each exact product has at most 106 significant binary bits. With rounded
    /// product in [2^-900,2^900], its least possible bit is no smaller than 2^-1007 after
    /// division by two. At most 8192 terms remain far below overflow. Component
    /// and work caps are checked independently; nothing is trusted to that proof.
    private static func tightAuthoredArea(_ p: [IP], _ cycles: [[Int]]) -> Interval {
        var expansion=[Double](), work=0
        func add(_ value: Double) -> Bool {
            guard value.isFinite else { return false }
            if value == 0 { return true }
            var q=value, next=[Double]()
            for e in expansion {
                work += 1
                guard work <= 524288 else { return false }
                let sum=q+e, bb=sum-q
                let error=(q-(sum-bb))+(e-bb)
                guard sum.isFinite, bb.isFinite, error.isFinite else { return false }
                if error != 0 { next.append(error) }
                q=sum
            }
            if q != 0 || next.isEmpty { next.append(q) }
            guard next.count <= 64 else { return false }
            expansion=next
            return true
        }
        for ids in cycles { for k in ids.indices {
            let a=p[ids[k]], b=p[ids[(k+1)%ids.count]]
            guard a.x.lo == a.x.hi, a.y.lo == a.y.hi, b.x.lo == b.x.hi, b.y.lo == b.y.hi else { return area(p,cycles) }
            for (x,y,sign) in [(a.x.lo,b.y.lo,1.0),(a.y.lo,b.x.lo,-1.0)] {
                if x == 0 || y == 0 { continue }
                let product=x*y
                guard product.isFinite, abs(product) >= 0x1p-900, abs(product) <= 0x1p900 else { return area(p,cycles) }
                let residual=(-product).addingProduct(x,y)
                guard residual.isFinite, add(sign*product*0.5), add(sign*residual*0.5) else { return area(p,cycles) }
            }
        }
        }
        guard let high=expansion.last, high.isFinite else { return area(p,cycles) }
        if expansion.count == 1 { return .point(high) }
        var tail=Interval.point(0)
        for e in expansion.dropLast() { tail=tail + .point(e) }
        guard tail.valid else { return area(p,cycles) }
        if tail.lo >= 0, tail.hi <= high.nextUp-high { return Interval(rawLo:high,rawHi:high.nextUp) }
        if tail.hi <= 0, tail.lo >= high.nextDown-high { return Interval(rawLo:high.nextDown,rawHi:high) }
        return .point(high)+tail
    }
    private static func vector(_ p: [IP], _ e: Edge) -> IP { IP(x:p[e.end].x-p[e.start].x,y:p[e.end].y-p[e.start].y) }
    private static func lengthSquared(_ p: [IP], _ e: Edge) -> Interval { let v=vector(p,e); return (v.x.squared()+v.y.squared()).nonnegative() }
    private static func area(_ p: [IP], _ cycles: [[Int]]) -> Interval {
        var sum=Interval.point(0)
        for ids in cycles { for k in ids.indices { let a=p[ids[k]], b=p[ids[(k+1)%ids.count]]; sum=sum+a.x*b.y-a.y*b.x }}
        return sum / .point(2)
    }
    private static func validate(_ p: [IP], _ cycles: [[Int]], _ edges: [Edge], requireCurrentCaps: Bool = true, requirePositiveEdges: Bool = true) throws {
        guard area(p,cycles).lo > 0 else { throw BodyReferenceError.refused("nonpositive area") }
        for (index, ids) in cycles.enumerated() {
            let a=area(p,[ids])
            guard index == 0 ? a.lo > 0 : a.hi < 0 else { throw BodyReferenceError.refused("invalid outer/hole winding") }
        }
        for e in edges {
            let sq=lengthSquared(p,e), cap=Interval.point(e.cap).squared()
            guard sq.valid, cap.valid, (!requirePositiveEdges || sq.lo > 0), (!requireCurrentCaps || sq.hi < cap.lo) else { throw BodyReferenceError.refused("degenerate/capped actual edge") }
        }
    }
    private func measures(_ p: [IP]) -> (Interval,Interval) {
        var full=Interval.point(0), body=Interval.point(0)
        for e in edges { let l=Self.lengthSquared(p,e).squareRoot(); full=full+l; if e.isBody { body=body+l } }
        return (full,body/bodyRest)
    }
    private func pathPose(_ s: Double) throws -> [IP] {
        guard s.isFinite, (-1...1).contains(s) else { throw BodyReferenceError.refused("outside authored path") }
        if s == -1 { return poses[0] }; if s == 0 { return poses[1] }; if s == 1 { return poses[2] }
        let k=s < 0 ? 0 : 1, t=s < 0 ? Interval.point(s) + .point(1) : .point(s)
        return zip(poses[k],poses[k+1]).map{IP(x:$0.x+($1.x-$0.x)*t,y:$0.y+($1.y-$0.y)*t)}
    }
    public func volume(area: Interval) throws -> Interval {
        _ = try area.checked()
        if area.hi <= deflatedArea.lo { return .point(0) }
        let x=((area-deflatedArea).nonnegative()/(normalArea-deflatedArea)).nonnegative()
        return try (.point(normalVolume)*x*x.squareRoot()).nonnegative().checked()
    }
    public func volumeDerivative(area: Interval) throws -> Interval {
        _ = try area.checked()
        if area.hi <= deflatedArea.lo { return .point(0) }
        let span=normalArea-deflatedArea, x=((area-deflatedArea).nonnegative()/span).nonnegative()
        return try (.point(1.5) * .point(normalVolume)*x.squareRoot()/span).nonnegative().checked()
    }
    private func pressure(_ area: Interval, _ full: Interval, _ lambda: Interval, _ scale: Double, _ thickness: Double) throws -> Interval {
        guard scale.isFinite, scale >= 0, thickness.isFinite, thickness >= 0, area.valid, area.lo > 0 else { throw BodyReferenceError.refused("invalid runtime scale/area") }
        if scale == 0 || thickness == 0 { return .point(0) }
        let x=((area-deflatedArea)/(.point(3) / .point(5)*normalArea-deflatedArea)).clipped(0,1)
        func smooth(_ s: Double) -> Interval { let t=Interval.point(s); return (t.squared()*(.point(3) - .point(2)*t)).clipped(0,1) }
        let a=smooth(x.lo), b=smooth(x.hi), h=Interval(rawLo:a.lo,rawHi:b.hi)
        return try (.point(scale) * .point(thickness)*h*law.tension(lambda)*full/area).nonnegative().checked()
    }
    private func state(area: Interval, full: Interval, lambda: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double = 1, endpoint: Endpoint? = nil) throws -> State {
        _ = try area.checked(); _ = try full.checked(); _ = try lambda.checked()
        guard tensionScale.isFinite, tensionScale >= 0, thicknessScale.isFinite, thicknessScale >= 0 else { throw BodyReferenceError.refused("invalid tensionScale") }
        let v: Interval = endpoint == .deflated ? .point(0) : endpoint == .normal ? .point(normalVolume) : try volume(area:area)
        let p: Interval = endpoint == .deflated ? .point(0) : try pressure(area,full,lambda,tensionScale,thicknessScale)
        let n: Interval = endpoint == .deflated ? .point(0) : try ((.point(environment.pressure)+p)*v / .point(environment.rt)).nonnegative().checked()
        return State(area:area,fullPerimeter:full,bodyLambda:lambda,volume:v,pressure:p,stock:n)
    }
    public func evaluatePath(s: Double, environment: Environment, tensionScale: Double, thicknessScale: Double = 1) throws -> State {
        let p=try pathPose(s), (full,lambda)=measures(p)
        let endpoint: Endpoint? = s == -1 ? .deflated : s == 0 ? .normal : s == 1 ? .maximum : nil
        let a: Interval = endpoint == .deflated ? deflatedArea : endpoint == .normal ? normalArea : endpoint == .maximum ? maximumArea : Self.area(p,areaCycles)
        return try state(area:a,full:full,lambda:lambda,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale,endpoint:endpoint)
    }
    public func canonical(endpoint: Endpoint) throws -> CanonicalStock {
        CanonicalStock(owner:owner,endpoint:endpoint,state:try evaluatePath(s:Double(endpoint.rawValue),environment:canonicalEnvironment,tensionScale:1))
    }
    public func inverseCanonical(_ token: CanonicalStock) throws -> Root {
        guard token.owner == owner else { throw BodyReferenceError.refused("foreign canonical token") }
        let s=Double(token.endpoint.rawValue); return Root(lower:s,upper:s,iterations:0)
    }
    public func inversePathStock(target: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double = 1, tolerance: Double = 1e-9, budget: Int = 80) throws -> Root {
        guard tensionScale.isFinite, tensionScale >= 0, thicknessScale.isFinite, thicknessScale >= 0 else { throw BodyReferenceError.refused("invalid runtime scale") }
        try Self.validateInverse(target,-1,1,tolerance,budget)
        if target == .point(0) { return Root(lower:-1,upper:-1,iterations:0) }
        return try Self.invert({try self.evaluatePath(s:$0,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale).stock},target,-1,1,tolerance,budget)
    }
    public func inversePathArea(target: Interval, tolerance: Double = 1e-9, budget: Int = 80) throws -> Root {
        try Self.invert({Self.area(try self.pathPose($0),self.areaCycles)},target,-1,1,tolerance,budget)
    }
    public func inverseVolume(target: Interval, upperArea: Double, tolerance: Double = 1e-9, budget: Int = 80) throws -> Root {
        try Self.validateInverse(target,deflatedArea.hi,upperArea,tolerance,budget)
        if target == .point(0) { return Root(lower:deflatedArea.lo,upper:deflatedArea.hi,iterations:0) }
        // Start below D's rigorous lower bound, where volume is identically zero.
        return try Self.invert({try self.volume(area:.point($0))},target,deflatedArea.lo.nextDown,upperArea,tolerance,budget)
    }
    /// Provisional 2D numerical measurements, not interval enclosures or
    /// physical/cap/topology admission. Strict APIs and terminal owner checks
    /// remain separate. A collapsed individual edge contributes zero length;
    /// the aggregate body perimeter must still be positive.
    private func numericalPoseComponents(points: [Point], retainLengths: Bool = false) throws ->
        (measurement: FinitePoseMeasurement, edgeLengths: [Interval], bodyCapSum: Double) {
        guard points.count == poses[0].count,
              points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            throw BodyReferenceError.refused("invalid numerical pose")
        }
        var twiceArea = 0.0
        for ids in areaCycles {
            // Ordinary Double summation in a local origin reduces translation
            // cancellation; it carries no exact winding or enclosure claim.
            let origin = points[ids[0]]
            for k in ids.indices {
                let a = points[ids[k]], b = points[ids[(k + 1) % ids.count]]
                twiceArea += (a.x-origin.x)*(b.y-origin.y) - (a.y-origin.y)*(b.x-origin.x)
            }
        }
        let area = 0.5 * twiceArea
        guard area.isFinite, area > 0 else {
            throw BodyReferenceError.refused("nonpositive numerical area")
        }
        var lengths: [Interval] = []
        if retainLengths { lengths.reserveCapacity(edges.count) }
        var full = 0.0, body = 0.0, capSum = 0.0
        for edge in edges {
            let a = points[edge.start], b = points[edge.end]
            let dx = b.x-a.x, dy = b.y-a.y
            let length = (dx*dx + dy*dy).squareRoot()
            guard length.isFinite else {
                throw BodyReferenceError.refused("nonfinite numerical edge")
            }
            if retainLengths { lengths.append(.point(length)) }
            full += length
            if edge.isBody { body += length; capSum += edge.cap }
        }
        let rest = bodyRest.midpoint
        guard full.isFinite, body.isFinite, body > 0,
              rest.isFinite, rest > 0, capSum.isFinite, capSum > 0 else {
            throw BodyReferenceError.refused("invalid numerical body perimeter")
        }
        let lambda = body / rest
        guard lambda.isFinite, lambda > 0 else {
            throw BodyReferenceError.refused("invalid numerical body strain")
        }
        // point() stores representative Double values here, not rigorous bounds.
        let measurement = FinitePoseMeasurement(owner: owner, area: .point(area),
            fullPerimeter: .point(full), bodyLambda: .point(lambda))
        return (measurement, lengths, capSum)
    }
    public func measureNumericalFinitePose(points: [Point]) throws -> FinitePoseMeasurement {
        try numericalPoseComponents(points: points).measurement
    }
    /// Bulk demand from one numerical measurement and one edge-length pass.
    /// The snapshot field names are shared with the strict API; point intervals
    /// and the nextDown upper endpoint here are numerical representatives only.
    public func prepareNumericalBulkDemand(points: [Point]) throws -> BulkDemandSnapshot {
        let components = try numericalPoseComponents(points: points, retainLengths: true)
        let measured = components.measurement
        let ceiling = min(law.limit, components.bodyCapSum / bodyRest.midpoint)
        guard ceiling.isFinite, ceiling > 0 else {
            throw BodyReferenceError.refused("empty numerical bulk strain ceiling")
        }
        let ratio = ceiling / measured.bodyLambda.lo
        guard ratio.isFinite, ratio > 0 else {
            throw BodyReferenceError.refused("invalid numerical bulk demand ratio")
        }
        let upper = (measured.area.lo * ratio * ratio).nextDown
        guard upper.isFinite, upper > 0 else {
            throw BodyReferenceError.refused("invalid numerical bulk cap diagnostic")
        }
        return BulkDemandSnapshot(owner: owner, edgeLengths: components.edgeLengths,
            domainVersion: Self.bulkDemandVersion, area: measured.area,
            fullPerimeter: measured.fullPerimeter, bodyLambda: measured.bodyLambda,
            bulkLambdaCeiling: .point(ceiling), strictUpperArea: upper)
    }
    public func measureFinitePose(points: [Point], requireCurrentCaps: Bool = false) throws -> FinitePoseMeasurement {
        // A provisional demand needs representative geometry, not another
        // topology/cap proof. Explicit cap queries keep their strict path.
        if !requireCurrentCaps { return try measureNumericalFinitePose(points: points) }
        guard points.count == poses[0].count, points.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else { throw BodyReferenceError.refused("invalid measured pose") }
        let p=points.map{IP(x:.point($0.x),y:.point($0.y))}
        // Perimeter measurement is continuous at a collapsed edge: sqrt(0)=0.
        // No individual edge length is a divisor here. Keep strict trial/derivative
        // validation separate, and retain area/winding plus finite-value checks.
        try Self.validate(p,areaCycles,edges,requireCurrentCaps:requireCurrentCaps,
                          requirePositiveEdges:requireCurrentCaps)
        let a=Self.area(p,areaCycles), (full,lambda)=measures(p)
        return FinitePoseMeasurement(owner:owner,area:try a.checked(),fullPerimeter:try full.checked(),bodyLambda:try lambda.checked())
    }
    public func prepareTrial(points: [Point]) throws -> TrialSnapshot {
        try prepareSnapshot(points:points,requireCurrentCaps:true)
    }
    /// Demand-only snapshot of a finite nondegenerate provisional pose. Does not
    /// admit that pose for owner/contact/orientation/CCD acceptance. Its solved
    /// homothetic endpoint must still be strictly inside every actual edge cap.
    public func prepareProvisionalTrial(points: [Point]) throws -> TrialSnapshot {
        try prepareSnapshot(points:points,requireCurrentCaps:false)
    }
    private func prepareSnapshot(points: [Point], requireCurrentCaps: Bool) throws -> TrialSnapshot {
        guard points.count == poses[0].count, points.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else { throw BodyReferenceError.refused("invalid trial pose") }
        let p=points.map{IP(x:.point($0.x),y:.point($0.y))}
        try Self.validate(p,areaCycles,edges,requireCurrentCaps:requireCurrentCaps)
        let a=stablePoseArea ? Self.tightAuthoredArea(p,areaCycles) : Self.area(p,areaCycles)
        let (full,lambda)=measures(p)
        var limit=Double.greatestFiniteMagnitude
        for e in edges { let bound=try (a*Interval.point(e.cap).squared()/Self.lengthSquared(p,e)).checked(); limit=min(limit,bound.lo) }
        let upper=limit.nextDown
        guard upper.isFinite, upper > deflatedArea.hi else { throw BodyReferenceError.refused("no admissible trial domain") }
        return TrialSnapshot(owner:owner,area:try a.checked(),fullPerimeter:try full.checked(),bodyLambda:try lambda.checked(),strictUpperArea:upper)
    }
    public func evaluateTrial(_ snapshot: TrialSnapshot, area: Double, environment: Environment, tensionScale: Double, thicknessScale: Double = 1) throws -> State {
        guard snapshot.owner == owner, area.isFinite, area >= deflatedArea.hi, area <= snapshot.strictUpperArea else { throw BodyReferenceError.refused("outside actual-edge trial domain/foreign snapshot") }
        let ratio=(Interval.point(area)/snapshot.area).nonnegative().squareRoot()
        return try state(area:.point(area),full:snapshot.fullPerimeter*ratio,lambda:snapshot.bodyLambda*ratio,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale)
    }
    /// Enclose the full trial-root area bracket; no pressure monotonicity is assumed.
    /// The tiny outward D boundary admits enclosure uncertainty, not a physical cap change.
    public func encloseTrial(_ snapshot: TrialSnapshot, area: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double = 1) throws -> State {
        guard snapshot.owner == owner, area.valid, area.lo > 0,
              area.lo >= deflatedArea.lo.nextDown, area.hi >= deflatedArea.lo,
              area.hi <= snapshot.strictUpperArea else { throw BodyReferenceError.refused("outside trial enclosure domain/foreign snapshot") }
        let ratio=(area/snapshot.area).nonnegative().squareRoot()
        return try state(area:area,full:snapshot.fullPerimeter*ratio,lambda:snapshot.bodyLambda*ratio,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale)
    }
    public func inverseTrialStock(_ snapshot: TrialSnapshot, target: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double = 1, tolerance: Double = 1e-9, budget: Int = 80) throws -> Root {
        guard snapshot.owner == owner, tensionScale.isFinite, tensionScale >= 0, thicknessScale.isFinite, thicknessScale >= 0 else { throw BodyReferenceError.refused("foreign snapshot/invalid scale") }
        try Self.validateInverse(target,deflatedArea.lo,snapshot.strictUpperArea,tolerance,budget)
        if target == .point(0) { return Root(lower:deflatedArea.lo,upper:deflatedArea.hi,iterations:0) }
        // Lower endpoint is exactly zero by A <= D, without pretending D is binary64.
        let lower=deflatedArea.lo.nextDown
        return try Self.invert({ a in
            if a == lower { return .point(0) }
            let ratio=(Interval.point(a)/snapshot.area).nonnegative().squareRoot()
            return try self.state(area:.point(a),full:snapshot.fullPerimeter*ratio,lambda:snapshot.bodyLambda*ratio,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale).stock
        },target,lower,snapshot.strictUpperArea,tolerance,budget)
    }
    /// Free recovery uses a material/authored anchor, never the currently
    /// compressed contour. Stock, environment and material controls still enter
    /// the same extended bulk inverse on every query; this is not pose memory.
    public func prepareAuthoredNormalBulkDemand() throws -> BulkDemandSnapshot {
        try prepareBulkDemand(points: poses[1].map {
            Point(x: $0.x.midpoint, y: $0.y.midpoint)
        })
    }
    /// Numerical demand continues the finite constitutive law beyond authored
    /// caps. These are diagnostics, not bounds on a gas-inventory inverse.
    /// Actual target geometry and accepted motion retain their own checks.
    public func prepareBulkDemand(points: [Point]) throws -> BulkDemandSnapshot {
        try prepareNumericalBulkDemand(points: points)
    }
    private func bulkDemandState(_ snapshot: BulkDemandSnapshot, area: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double) throws -> State {
        guard snapshot.owner == owner, snapshot.domainVersion == Self.bulkDemandVersion,
              area.valid, area.lo > 0, area.lo >= deflatedArea.lo.nextDown,
              area.hi >= deflatedArea.lo else { throw BodyReferenceError.refused("outside bulk demand domain/foreign snapshot") }
        let ratio=(area/snapshot.area).nonnegative().squareRoot()
        return try state(area:area,full:snapshot.fullPerimeter*ratio,lambda:snapshot.bodyLambda*ratio,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale)
    }
    public func encloseBulkDemand(_ snapshot: BulkDemandSnapshot, area: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double = 1) throws -> BulkDemandEvaluation {
        let result=try bulkDemandState(snapshot,area:area,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale)
        let ratio=(area/snapshot.area).nonnegative().squareRoot()
        var diagnostics=[DemandEdgeDiagnostic](); diagnostics.reserveCapacity(edges.count)
        for (index,e) in edges.enumerated() {
            let length=try (snapshot.edgeLengths[index]*ratio).checked()
            let status: DemandCapStatus = length.hi < e.cap ? .strictlyBelowCap : length.lo >= e.cap ? .atOrAboveCap : .unresolved
            diagnostics.append(DemandEdgeDiagnostic(edgeIndex:index,start:e.start,end:e.end,isBody:e.isBody,scaledLength:length,cap:e.cap,status:status))
        }
        return BulkDemandEvaluation(state:result,capDiagnostics:diagnostics)
    }
    public func evaluateBulkDemand(_ snapshot: BulkDemandSnapshot, area: Double, environment: Environment, tensionScale: Double, thicknessScale: Double = 1) throws -> BulkDemandEvaluation {
        guard area.isFinite, area >= deflatedArea.hi else { throw BodyReferenceError.refused("invalid positive-stock demand area") }
        return try encloseBulkDemand(snapshot,area:.point(area),environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale)
    }
    public func inverseBulkDemandStock(_ snapshot: BulkDemandSnapshot, target: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double = 1, tolerance: Double = 1e-9, budget: Int = 80) throws -> Root {
        guard snapshot.owner == owner, snapshot.domainVersion == Self.bulkDemandVersion,
              target.valid, target.lo > 0, tensionScale.isFinite, tensionScale >= 0,
              thicknessScale.isFinite, thicknessScale >= 0 else { throw BodyReferenceError.refused("invalid positive-stock bulk demand request") }
        let lower=deflatedArea.lo.nextDown
        // P_elastic >= 0, so ambient pressure alone gives an analytic upper
        // area for this stock: D + (An-D)*(N*RT/(Pambient*Vn))^(2/3).
        // No doubling search, inventory clamp or material-cap rejection.
        let span=(normalArea.hi-deflatedArea.lo).nextUp
        guard span.isFinite,span>0 else {
            throw BodyReferenceError.refused("invalid numerical bulk volume scale")
        }
        // Log form avoids intermediate overflow for otherwise finite areas.
        let logIncrement=Foundation.log(span)+(2.0/3.0)*(
            Foundation.log(target.hi)+Foundation.log(environment.rt)
            - Foundation.log(environment.pressure)-Foundation.log(normalVolume))
        let increment=Foundation.exp(logIncrement)
        // Fixed roundoff margin for this representative (not certified) inverse.
        let upper=(deflatedArea.hi+increment*(1+64*Double.ulpOfOne)).nextUp
        guard increment.isFinite,increment>0,upper.isFinite,upper>lower else {
            throw BodyReferenceError.refused("nonfinite numerical bulk demand scale")
        }
        return try Self.invertApproximate({a in
            if a == lower { return .point(0) }
            return try self.bulkDemandState(snapshot,area:.point(a),environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale).stock
        },target,lower,upper,tolerance,budget)
    }
    /// The selected visual solver needs a stable representative, not a formal
    /// proof that an interval root can be separated below every binary64 ulp.
    /// Keep the outward enclosure for clear comparisons; when it overlaps the
    /// target, bisect by interval midpoints instead of refusing an ordinary
    /// floating-point root. Other inverse APIs keep their strict solver.
    private static func invertApproximate(_ fn: (Double) throws -> Interval, _ target: Interval,
        _ lower: Double, _ upper: Double, _ tolerance: Double, _ budget: Int) throws -> Root {
        try validateInverse(target,lower,upper,tolerance,budget)
        var lo=lower, hi=upper
        let fl=try fn(lo).checked(), fh=try fn(upper).checked()
        guard fl.midpoint <= target.midpoint,fh.midpoint >= target.midpoint else {
            throw BodyReferenceError.refused("target outside approximate bulk-demand bracket")
        }
        for count in 0..<budget {
            if certifiedRootWidthWithinTolerance(lower:lo,upper:hi,tolerance:tolerance) {
                return Root(lower:lo,upper:hi,iterations:count)
            }
            let m=lo*0.5+hi*0.5
            guard lo < m,m < hi else { return Root(lower:lo,upper:hi,iterations:count) }
            let fm=try fn(m).checked()
            if fm.hi < target.lo { lo=m }
            else if fm.lo > target.hi { hi=m }
            else if fm.midpoint < target.midpoint { lo=m }
            else { hi=m }
        }
        return Root(lower:lo,upper:hi,iterations:budget)
    }
    private static func validateInverse(_ target: Interval, _ lo: Double, _ hi: Double, _ tolerance: Double, _ budget: Int) throws {
        guard target.valid, target.lo >= 0, lo.isFinite, hi.isFinite, lo <= hi, tolerance.isFinite, tolerance > 0, (1...256).contains(budget) else { throw BodyReferenceError.refused("invalid inverse request") }
    }
    /// Certified upper bound for a binary64 bracket width. Keep outward rounding
    /// unless zero subtraction or the same-sign Sterbenz condition proves the
    /// subtraction exact (IEEE-754 gradual underflow; no fast-math).
    /// This admits exact tolerance equality without enlarging the tolerance.
    static func certifiedRootWidthWithinTolerance(lower lo: Double, upper hi: Double, tolerance: Double) -> Bool {
        guard lo.isFinite, hi.isFinite, lo <= hi, tolerance.isFinite, tolerance > 0 else { return false }
        let width = hi - lo
        guard width.isFinite else { return false }
        if width.nextUp <= tolerance { return true }
        let subtractionIsExact = lo == 0 || hi == 0
            || (lo > 0 && lo >= hi * 0.5)
            || (hi < 0 && -hi >= (-lo) * 0.5)
        return subtractionIsExact && width <= tolerance
    }
    private static func invert(_ fn: (Double) throws -> Interval, _ target: Interval, _ lower: Double, _ upper: Double, _ tolerance: Double, _ budget: Int) throws -> Root {
        try validateInverse(target,lower,upper,tolerance,budget)
        var lo=lower, hi=upper
        let fl=try fn(lo).checked(), fh=try fn(hi).checked()
        guard fl.hi <= target.lo, fh.lo >= target.hi else { throw BodyReferenceError.refused("target not certified bracketed") }
        for count in 0..<budget {
            if certifiedRootWidthWithinTolerance(lower: lo, upper: hi, tolerance: tolerance) { return Root(lower:lo,upper:hi,iterations:count) }
            let m=lo*0.5+hi*0.5
            guard lo < m, m < hi else { throw BodyReferenceError.refused("binary64 root resolution exhausted") }
            let fm=try fn(m).checked()
            if fm.hi < target.lo { lo=m }
            else if fm.lo > target.hi { hi=m }
            else {
                let a=lo*0.5+m*0.5, b=m*0.5+hi*0.5
                let fa=try fn(a).checked(), fb=try fn(b).checked()
                var moved=false
                if fa.hi < target.lo, a > lo { lo=a; moved=true }
                if fb.lo > target.hi, b < hi { hi=b; moved=true }
                guard moved else { throw BodyReferenceError.refused("numerically unresolved root") }
            }
        }
        throw BodyReferenceError.refused("root work budget exhausted")
    }
}
#else
import Foundation

/// Isolated prototype, not production identity admission. Build without fast-math.
/// Requires IEEE-754 binary64 operations and correctly rounded squareRoot().
public enum BodyReferenceError: Error { case refused(String) }

public struct BodyInterval: Equatable, Sendable {
    public let lo: Double
    public let hi: Double
    public init(_ value: Double) throws {
        guard value.isFinite else { throw BodyReferenceError.refused("nonfinite interval") }
        lo = value; hi = value
    }
    public init(lo: Double, hi: Double) throws {
        guard lo.isFinite, hi.isFinite, lo <= hi else { throw BodyReferenceError.refused("invalid interval") }
        self.lo = lo; self.hi = hi
    }
    fileprivate init(rawLo: Double, rawHi: Double) { lo = rawLo; hi = rawHi }
    fileprivate static func point(_ x: Double) -> Self { Self(rawLo: x, rawHi: x) }
    fileprivate static var invalid: Self { Self(rawLo: .nan, rawHi: .nan) }
    fileprivate var valid: Bool { lo.isFinite && hi.isFinite && lo <= hi }
    public var midpoint: Double { lo * 0.5 + hi * 0.5 }
    public var width: Double { hi - lo }
    public func contains(_ x: Double) -> Bool { lo <= x && x <= hi }
    fileprivate func checked() throws -> Self {
        guard valid else { throw BodyReferenceError.refused("nonfinite/unresolved interval operation") }
        return self
    }
    fileprivate static func + (a: Self, b: Self) -> Self {
        guard a.valid, b.valid else { return .invalid }
        return Self(rawLo: (a.lo + b.lo).nextDown, rawHi: (a.hi + b.hi).nextUp)
    }
    fileprivate static prefix func - (a: Self) -> Self { Self(rawLo: -a.hi, rawHi: -a.lo) }
    fileprivate static func - (a: Self, b: Self) -> Self { a + (-b) }
    fileprivate static func * (a: Self, b: Self) -> Self {
        guard a.valid, b.valid else { return .invalid }
        let v = [a.lo*b.lo, a.lo*b.hi, a.hi*b.lo, a.hi*b.hi]
        guard v.allSatisfy({ $0.isFinite }) else { return .invalid }
        return Self(rawLo: v.min()!.nextDown, rawHi: v.max()!.nextUp)
    }
    fileprivate static func / (a: Self, b: Self) -> Self {
        guard a.valid, b.valid, b.lo > 0 || b.hi < 0 else { return .invalid }
        return a * Self(rawLo: (1/b.hi).nextDown, rawHi: (1/b.lo).nextUp)
    }
    fileprivate func squared() -> Self {
        guard valid else { return .invalid }
        let a = lo*lo, b = hi*hi
        return Self(rawLo: lo <= 0 && hi >= 0 ? 0 : max(0, min(a,b).nextDown), rawHi: max(a,b).nextUp)
    }
    fileprivate func squareRoot() -> Self {
        guard valid, lo >= 0 else { return .invalid }
        return Self(rawLo: max(0, lo.squareRoot().nextDown), rawHi: hi.squareRoot().nextUp)
    }
    fileprivate func clipped(_ lower: Double, _ upper: Double) -> Self {
        guard valid else { return .invalid }
        return Self(rawLo: max(lower,min(upper,lo)), rawHi: max(lower,min(upper,hi)))
    }
    fileprivate func nonnegative() -> Self { clipped(0, .greatestFiniteMagnitude) }
}

public final class BodyGasReference: Sendable {
    public typealias Interval = BodyInterval
    public struct Point: Sendable { public let x: Double; public let y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }
    public struct Edge: Sendable {
        public let start: Int; public let end: Int; public let rest: Double; public let cap: Double; public let isBody: Bool
        public init(start: Int, end: Int, rest: Double, cap: Double, isBody: Bool) {
            self.start=start; self.end=end; self.rest=rest; self.cap=cap; self.isBody=isBody
        }
    }
    public struct Environment: Sendable, Equatable {
        public let pressure: Double; public let rt: Double
        public init(pressure: Double, rt: Double) throws {
            guard pressure.isFinite, rt.isFinite, pressure > 0, rt > 0 else { throw BodyReferenceError.refused("positive finite ambient and RT required") }
            self.pressure=pressure; self.rt=rt
        }
    }
    public struct Law: Sendable {
        public let c1: Double; public let c2: Double; public let t0: Double; public let limit: Double; public let hardenExponent: Double
        public init(c1: Double, c2: Double, t0: Double, limit: Double, hardenExponent: Double = 4) throws {
            guard [c1,c2,t0,limit].allSatisfy({$0.isFinite}), c1 >= 0, c2 >= 0, t0 > 0, limit > 1, hardenExponent.isFinite, hardenExponent > 0 else { throw BodyReferenceError.refused("invalid monotone law") }
            self.c1=c1; self.c2=c2; self.t0=t0; self.limit=limit; self.hardenExponent=hardenExponent
        }
        fileprivate func tension(_ lambda: Interval) -> Interval {
            func value(_ x: Double) -> Interval {
                if x <= 1 { return .point(0) }
                let l = Interval.point(x), l2 = l.squared(), l6 = l2*l2*l2
                let h = ((l2 - .point(1))/(Interval.point(limit).squared() - .point(1))).clipped(0,0.999)
                // Default exponent keeps the original arithmetic exactly. Other
                // positive exponents use outward-padded libm values, a numerical
                // approximation rather than a new formal interval certificate.
                return (.point(2) * .point(t0)*(.point(c1) + .point(c2)*l2)*(.point(1) - .point(1)/l6)/(.point(1) - (hardenExponent == 4 ? h.squared().squared() : Interval(rawLo: pow(h.lo,hardenExponent).nextDown, rawHi: pow(h.hi,hardenExponent).nextUp).clipped(0,1)))).nonnegative()
            }
            guard lambda.valid, lambda.lo >= 0 else { return .invalid }
            let a=value(lambda.lo), b=value(lambda.hi)
            guard a.valid, b.valid else { return .invalid }
            return Interval(rawLo:a.lo,rawHi:b.hi)
        }
    }
    public enum Endpoint: Int, Sendable { case deflated = -1, normal = 0, maximum = 1 }
    public struct State: Sendable {
        public let area: Interval; public let fullPerimeter: Interval; public let bodyLambda: Interval
        public let volume: Interval; public let pressure: Interval; public let stock: Interval
    }
    public struct CanonicalStock: Sendable {
        fileprivate let owner: UUID
        public let endpoint: Endpoint
        public let state: State
        public var enclosure: Interval { state.stock }
    }
    public struct Root: Sendable { public let lower: Double; public let upper: Double; public let iterations: Int }
    /// Finite, nondegenerate pose measurements only. This is neither a root
    /// domain certificate nor physical owner/cap acceptance.
    public struct FinitePoseMeasurement: Sendable {
        fileprivate let owner: UUID
        public let area: Interval; public let fullPerimeter: Interval; public let bodyLambda: Interval
    }
    public struct TrialSnapshot: Sendable {
        fileprivate let owner: UUID
        public let area: Interval; public let fullPerimeter: Interval; public let bodyLambda: Interval
        /// Conservative lower enclosure bound, not an enlarged physical cap.
        public let strictUpperArea: Double
    }
    /// Separate bulk-constitutive demand domain. Never a physical pose admission,
    /// and deliberately not convertible to an all-edge TrialSnapshot.
    public static let bulkDemandVersion = "dry-body-bulk-strain-demand-v1"
    public struct BulkDemandSnapshot: Sendable {
        fileprivate let owner: UUID
        fileprivate let edgeLengths: [Interval]
        public let domainVersion: String
        public let area: Interval; public let fullPerimeter: Interval; public let bodyLambda: Interval
        public let bulkLambdaCeiling: Interval
        public let strictUpperArea: Double
    }
    public enum DemandCapStatus: String, Sendable {
        case strictlyBelowCap, atOrAboveCap, unresolved
    }
    public struct DemandEdgeDiagnostic: Sendable {
        public let edgeIndex: Int; public let start: Int; public let end: Int; public let isBody: Bool
        public let scaledLength: Interval; public let cap: Double; public let status: DemandCapStatus
    }
    public struct BulkDemandEvaluation: Sendable {
        public let state: State
        /// Homothetic demand conflicts only. Even all strictlyBelowCap never
        /// certifies contact, orientation, CCD, freshness or physical acceptance.
        public let capDiagnostics: [DemandEdgeDiagnostic]
    }
    private struct IP { let x: Interval; let y: Interval }
    private let owner = UUID()
    private let poses: [[IP]]
    private let areaIndices: [Int]
    private let edges: [Edge]
    private let bodyRest: Interval
    public let normalVolume: Double
    public let law: Law
    public let canonicalEnvironment: Environment
    public let deflatedArea: Interval
    public let normalArea: Interval
    public let maximumArea: Interval
    public let monotonicityCertificates: [[Interval]]
    public static let version = "dry-body-perimeter-v1-swift-prototype"

    /// Inputs must already be authenticated by the installation/birth adapter.
    /// No liquid, rigid, vacuum, or legacy-reference migration API is provided.
    public init(poses points: [[Point]], areaIndices: [Int], edges: [Edge], normalVolume: Double, law: Law, canonicalEnvironment: Environment) throws {
        guard points.count == 3, let count=points.first?.count, (3...2048).contains(count), points.allSatisfy({$0.count == count && $0.allSatisfy({$0.x.isFinite && $0.y.isFinite})}), normalVolume.isFinite, normalVolume > 0 else { throw BodyReferenceError.refused("invalid bounded poses/volume") }
        guard (3...count).contains(areaIndices.count), Set(areaIndices).count == areaIndices.count, areaIndices.allSatisfy({ (0..<count).contains($0) }), (1...2048).contains(edges.count), edges.contains(where:{$0.isBody}) else { throw BodyReferenceError.refused("invalid bounded topology") }
        var seen=Set<String>()
        for e in edges {
            guard (0..<count).contains(e.start), (0..<count).contains(e.end), e.start != e.end, e.rest.isFinite, e.cap.isFinite, e.rest > 0, e.cap > 0, seen.insert("\(e.start):\(e.end)").inserted else { throw BodyReferenceError.refused("invalid/duplicate edge") }
        }
        let poses=points.map{$0.map{IP(x:.point($0.x),y:.point($0.y))}}
        let areas=poses.map{Self.tightAuthoredArea($0,areaIndices)}
        guard areas.allSatisfy({$0.valid}), 0 < areas[0].lo, areas[0].hi < areas[1].lo, areas[1].hi < areas[2].lo, (Interval.point(3) / .point(5)*areas[1]-areas[0]).lo > 0 else { throw BodyReferenceError.refused("invalid endpoint area/slack span") }
        for p in poses { try Self.validate(p,areaIndices,edges) }
        let rest=edges.filter{$0.isBody}.reduce(Interval.point(0)){$0 + .point($1.rest)}
        guard rest.valid, rest.lo > 0 else { throw BodyReferenceError.refused("invalid body rest") }
        var proofs=[[Interval]]()
        for k in 0..<2 {
            let p=poses[k], q=poses[k+1], d=zip(p,q).map{IP(x:$1.x-$0.x,y:$1.y-$0.y)}
            let quadratic=Self.area(d,areaIndices), linear=areas[k+1]-areas[k]-quadratic
            let areaDerivative=Interval(rawLo:min(linear.lo,(linear + .point(2)*quadratic).lo),rawHi:max(linear.hi,(linear + .point(2)*quadratic).hi))
            var full=Interval.point(0), body=Interval.point(0)
            for e in edges {
                let v=Self.vector(p,e), dv=Self.vector(d,e)
                let derivative=(v.x*dv.x+v.y*dv.y)/Self.lengthSquared(p,e).squareRoot()
                full=full+derivative
                if e.isBody { body=body+derivative }
            }
            guard [areaDerivative,full,body].allSatisfy({$0.valid && $0.lo > 0}) else { throw BodyReferenceError.refused("continuum monotonicity unresolved") }
            proofs.append([areaDerivative,full,body])
        }
        self.poses=poses; self.areaIndices=areaIndices; self.edges=edges; self.bodyRest=rest
        self.normalVolume=normalVolume; self.law=law; self.canonicalEnvironment=canonicalEnvironment
        deflatedArea=areas[0]; normalArea=areas[1]; maximumArea=areas[2]; monotonicityCertificates=proofs
    }
    /// Birth-only, bounded floating expansion for a tight authored area anchor.
    /// Product guard guarantees exact FMA product residuals and error-free sums
    /// without under/overflow; unsupported magnitudes keep the wider safe path.
    /// Each exact product has at most 106 significant binary bits. With rounded
    /// product in [2^-900,2^900], its least possible bit is no smaller than 2^-1007 after
    /// division by two. At most 8192 terms remain far below overflow. Component
    /// and work caps are checked independently; nothing is trusted to that proof.
    private static func tightAuthoredArea(_ p: [IP], _ ids: [Int]) -> Interval {
        var expansion=[Double](), work=0
        func add(_ value: Double) -> Bool {
            guard value.isFinite else { return false }
            if value == 0 { return true }
            var q=value, next=[Double]()
            for e in expansion {
                work += 1
                guard work <= 524288 else { return false }
                let sum=q+e, bb=sum-q
                let error=(q-(sum-bb))+(e-bb)
                guard sum.isFinite, bb.isFinite, error.isFinite else { return false }
                if error != 0 { next.append(error) }
                q=sum
            }
            if q != 0 || next.isEmpty { next.append(q) }
            guard next.count <= 64 else { return false }
            expansion=next
            return true
        }
        for k in ids.indices {
            let a=p[ids[k]], b=p[ids[(k+1)%ids.count]]
            guard a.x.lo == a.x.hi, a.y.lo == a.y.hi, b.x.lo == b.x.hi, b.y.lo == b.y.hi else { return area(p,ids) }
            for (x,y,sign) in [(a.x.lo,b.y.lo,1.0),(a.y.lo,b.x.lo,-1.0)] {
                if x == 0 || y == 0 { continue }
                let product=x*y
                guard product.isFinite, abs(product) >= 0x1p-900, abs(product) <= 0x1p900 else { return area(p,ids) }
                let residual=(-product).addingProduct(x,y)
                guard residual.isFinite, add(sign*product*0.5), add(sign*residual*0.5) else { return area(p,ids) }
            }
        }
        guard let high=expansion.last, high.isFinite else { return area(p,ids) }
        if expansion.count == 1 { return .point(high) }
        var tail=Interval.point(0)
        for e in expansion.dropLast() { tail=tail + .point(e) }
        guard tail.valid else { return area(p,ids) }
        if tail.lo >= 0, tail.hi <= high.nextUp-high { return Interval(rawLo:high,rawHi:high.nextUp) }
        if tail.hi <= 0, tail.lo >= high.nextDown-high { return Interval(rawLo:high.nextDown,rawHi:high) }
        return .point(high)+tail
    }
    private static func vector(_ p: [IP], _ e: Edge) -> IP { IP(x:p[e.end].x-p[e.start].x,y:p[e.end].y-p[e.start].y) }
    private static func lengthSquared(_ p: [IP], _ e: Edge) -> Interval { let v=vector(p,e); return (v.x.squared()+v.y.squared()).nonnegative() }
    private static func area(_ p: [IP], _ ids: [Int]) -> Interval {
        var sum=Interval.point(0)
        for k in ids.indices { let a=p[ids[k]], b=p[ids[(k+1)%ids.count]]; sum=sum+a.x*b.y-a.y*b.x }
        return sum / .point(2)
    }
    private static func validate(_ p: [IP], _ ids: [Int], _ edges: [Edge], requireCurrentCaps: Bool = true, requirePositiveEdges: Bool = true) throws {
        guard area(p,ids).lo > 0 else { throw BodyReferenceError.refused("nonpositive area") }
        for e in edges {
            let sq=lengthSquared(p,e), cap=Interval.point(e.cap).squared()
            guard sq.valid, cap.valid, (!requirePositiveEdges || sq.lo > 0), (!requireCurrentCaps || sq.hi < cap.lo) else { throw BodyReferenceError.refused("degenerate/capped actual edge") }
        }
    }
    private func measures(_ p: [IP]) -> (Interval,Interval) {
        var full=Interval.point(0), body=Interval.point(0)
        for e in edges { let l=Self.lengthSquared(p,e).squareRoot(); full=full+l; if e.isBody { body=body+l } }
        return (full,body/bodyRest)
    }
    private func pathPose(_ s: Double) throws -> [IP] {
        guard s.isFinite, (-1...1).contains(s) else { throw BodyReferenceError.refused("outside authored path") }
        if s == -1 { return poses[0] }; if s == 0 { return poses[1] }; if s == 1 { return poses[2] }
        let k=s < 0 ? 0 : 1, t=s < 0 ? Interval.point(s) + .point(1) : .point(s)
        return zip(poses[k],poses[k+1]).map{IP(x:$0.x+($1.x-$0.x)*t,y:$0.y+($1.y-$0.y)*t)}
    }
    public func volume(area: Interval) throws -> Interval {
        _ = try area.checked()
        if area.hi <= deflatedArea.lo { return .point(0) }
        let x=((area-deflatedArea).nonnegative()/(normalArea-deflatedArea)).nonnegative()
        return try (.point(normalVolume)*x*x.squareRoot()).nonnegative().checked()
    }
    public func volumeDerivative(area: Interval) throws -> Interval {
        _ = try area.checked()
        if area.hi <= deflatedArea.lo { return .point(0) }
        let span=normalArea-deflatedArea, x=((area-deflatedArea).nonnegative()/span).nonnegative()
        return try (.point(1.5) * .point(normalVolume)*x.squareRoot()/span).nonnegative().checked()
    }
    private func pressure(_ area: Interval, _ full: Interval, _ lambda: Interval, _ scale: Double, _ thickness: Double) throws -> Interval {
        guard scale.isFinite, scale >= 0, thickness.isFinite, thickness >= 0, area.valid, area.lo > 0 else { throw BodyReferenceError.refused("invalid runtime scale/area") }
        if scale == 0 || thickness == 0 { return .point(0) }
        let x=((area-deflatedArea)/(.point(3) / .point(5)*normalArea-deflatedArea)).clipped(0,1)
        func smooth(_ s: Double) -> Interval { let t=Interval.point(s); return (t.squared()*(.point(3) - .point(2)*t)).clipped(0,1) }
        let a=smooth(x.lo), b=smooth(x.hi), h=Interval(rawLo:a.lo,rawHi:b.hi)
        return try (.point(scale) * .point(thickness)*h*law.tension(lambda)*full/area).nonnegative().checked()
    }
    private func state(area: Interval, full: Interval, lambda: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double = 1, endpoint: Endpoint? = nil) throws -> State {
        _ = try area.checked(); _ = try full.checked(); _ = try lambda.checked()
        guard tensionScale.isFinite, tensionScale >= 0, thicknessScale.isFinite, thicknessScale >= 0 else { throw BodyReferenceError.refused("invalid tensionScale") }
        let v: Interval = endpoint == .deflated ? .point(0) : endpoint == .normal ? .point(normalVolume) : try volume(area:area)
        let p: Interval = endpoint == .deflated ? .point(0) : try pressure(area,full,lambda,tensionScale,thicknessScale)
        let n: Interval = endpoint == .deflated ? .point(0) : try ((.point(environment.pressure)+p)*v / .point(environment.rt)).nonnegative().checked()
        return State(area:area,fullPerimeter:full,bodyLambda:lambda,volume:v,pressure:p,stock:n)
    }
    public func evaluatePath(s: Double, environment: Environment, tensionScale: Double, thicknessScale: Double = 1) throws -> State {
        let p=try pathPose(s), (full,lambda)=measures(p)
        let endpoint: Endpoint? = s == -1 ? .deflated : s == 0 ? .normal : s == 1 ? .maximum : nil
        let a: Interval = endpoint == .deflated ? deflatedArea : endpoint == .normal ? normalArea : endpoint == .maximum ? maximumArea : Self.area(p,areaIndices)
        return try state(area:a,full:full,lambda:lambda,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale,endpoint:endpoint)
    }
    public func canonical(endpoint: Endpoint) throws -> CanonicalStock {
        CanonicalStock(owner:owner,endpoint:endpoint,state:try evaluatePath(s:Double(endpoint.rawValue),environment:canonicalEnvironment,tensionScale:1))
    }
    public func inverseCanonical(_ token: CanonicalStock) throws -> Root {
        guard token.owner == owner else { throw BodyReferenceError.refused("foreign canonical token") }
        let s=Double(token.endpoint.rawValue); return Root(lower:s,upper:s,iterations:0)
    }
    public func inversePathStock(target: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double = 1, tolerance: Double = 1e-9, budget: Int = 80) throws -> Root {
        guard tensionScale.isFinite, tensionScale >= 0, thicknessScale.isFinite, thicknessScale >= 0 else { throw BodyReferenceError.refused("invalid runtime scale") }
        try Self.validateInverse(target,-1,1,tolerance,budget)
        if target == .point(0) { return Root(lower:-1,upper:-1,iterations:0) }
        return try Self.invert({try self.evaluatePath(s:$0,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale).stock},target,-1,1,tolerance,budget)
    }
    public func inversePathArea(target: Interval, tolerance: Double = 1e-9, budget: Int = 80) throws -> Root {
        try Self.invert({Self.area(try self.pathPose($0),self.areaIndices)},target,-1,1,tolerance,budget)
    }
    public func inverseVolume(target: Interval, upperArea: Double, tolerance: Double = 1e-9, budget: Int = 80) throws -> Root {
        try Self.validateInverse(target,deflatedArea.hi,upperArea,tolerance,budget)
        if target == .point(0) { return Root(lower:deflatedArea.lo,upper:deflatedArea.hi,iterations:0) }
        // Start below D's rigorous lower bound, where volume is identically zero.
        return try Self.invert({try self.volume(area:.point($0))},target,deflatedArea.lo.nextDown,upperArea,tolerance,budget)
    }
    /// Provisional 2D numerical measurements, not interval enclosures or
    /// physical/cap/topology admission. Strict APIs and terminal owner checks
    /// remain separate. A collapsed individual edge contributes zero length;
    /// the aggregate body perimeter must still be positive.
    private func numericalPoseComponents(points: [Point], retainLengths: Bool = false) throws ->
        (measurement: FinitePoseMeasurement, edgeLengths: [Interval], bodyCapSum: Double) {
        guard points.count == poses[0].count,
              points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            throw BodyReferenceError.refused("invalid numerical pose")
        }
        var twiceArea = 0.0
        for ids in [areaIndices] {
            // Ordinary Double summation in a local origin reduces translation
            // cancellation; it carries no exact winding or enclosure claim.
            let origin = points[ids[0]]
            for k in ids.indices {
                let a = points[ids[k]], b = points[ids[(k + 1) % ids.count]]
                twiceArea += (a.x-origin.x)*(b.y-origin.y) - (a.y-origin.y)*(b.x-origin.x)
            }
        }
        let area = 0.5 * twiceArea
        guard area.isFinite, area > 0 else {
            throw BodyReferenceError.refused("nonpositive numerical area")
        }
        var lengths: [Interval] = []
        if retainLengths { lengths.reserveCapacity(edges.count) }
        var full = 0.0, body = 0.0, capSum = 0.0
        for edge in edges {
            let a = points[edge.start], b = points[edge.end]
            let dx = b.x-a.x, dy = b.y-a.y
            let length = (dx*dx + dy*dy).squareRoot()
            guard length.isFinite else {
                throw BodyReferenceError.refused("nonfinite numerical edge")
            }
            if retainLengths { lengths.append(.point(length)) }
            full += length
            if edge.isBody { body += length; capSum += edge.cap }
        }
        let rest = bodyRest.midpoint
        guard full.isFinite, body.isFinite, body > 0,
              rest.isFinite, rest > 0, capSum.isFinite, capSum > 0 else {
            throw BodyReferenceError.refused("invalid numerical body perimeter")
        }
        let lambda = body / rest
        guard lambda.isFinite, lambda > 0 else {
            throw BodyReferenceError.refused("invalid numerical body strain")
        }
        // point() stores representative Double values here, not rigorous bounds.
        let measurement = FinitePoseMeasurement(owner: owner, area: .point(area),
            fullPerimeter: .point(full), bodyLambda: .point(lambda))
        return (measurement, lengths, capSum)
    }
    public func measureNumericalFinitePose(points: [Point]) throws -> FinitePoseMeasurement {
        try numericalPoseComponents(points: points).measurement
    }
    /// Bulk demand from one numerical measurement and one edge-length pass.
    /// The snapshot field names are shared with the strict API; point intervals
    /// and the nextDown upper endpoint here are numerical representatives only.
    public func prepareNumericalBulkDemand(points: [Point]) throws -> BulkDemandSnapshot {
        let components = try numericalPoseComponents(points: points, retainLengths: true)
        let measured = components.measurement
        let ceiling = min(law.limit, components.bodyCapSum / bodyRest.midpoint)
        guard ceiling.isFinite, ceiling > 0 else {
            throw BodyReferenceError.refused("empty numerical bulk strain ceiling")
        }
        let ratio = ceiling / measured.bodyLambda.lo
        guard ratio.isFinite, ratio > 0 else {
            throw BodyReferenceError.refused("invalid numerical bulk demand ratio")
        }
        let upper = (measured.area.lo * ratio * ratio).nextDown
        guard upper.isFinite, upper > deflatedArea.hi else {
            throw BodyReferenceError.refused("no numerical bulk demand domain")
        }
        return BulkDemandSnapshot(owner: owner, edgeLengths: components.edgeLengths,
            domainVersion: Self.bulkDemandVersion, area: measured.area,
            fullPerimeter: measured.fullPerimeter, bodyLambda: measured.bodyLambda,
            bulkLambdaCeiling: .point(ceiling), strictUpperArea: upper)
    }
    public func measureFinitePose(points: [Point], requireCurrentCaps: Bool = false) throws -> FinitePoseMeasurement {
        // A provisional demand needs representative geometry, not another
        // topology/cap proof. Explicit cap queries keep their strict path.
        if !requireCurrentCaps { return try measureNumericalFinitePose(points: points) }
        guard points.count == poses[0].count, points.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else { throw BodyReferenceError.refused("invalid measured pose") }
        let p=points.map{IP(x:.point($0.x),y:.point($0.y))}
        // Perimeter measurement is continuous at a collapsed edge: sqrt(0)=0.
        // No individual edge length is a divisor here. Keep strict trial/derivative
        // validation separate, and retain area/winding plus finite-value checks.
        try Self.validate(p,areaIndices,edges,requireCurrentCaps:requireCurrentCaps,
                          requirePositiveEdges:requireCurrentCaps)
        let a=Self.area(p,areaIndices), (full,lambda)=measures(p)
        return FinitePoseMeasurement(owner:owner,area:try a.checked(),fullPerimeter:try full.checked(),bodyLambda:try lambda.checked())
    }
    public func prepareTrial(points: [Point]) throws -> TrialSnapshot {
        try prepareSnapshot(points:points,requireCurrentCaps:true)
    }
    /// Demand-only snapshot of a finite nondegenerate provisional pose. Does not
    /// admit that pose for owner/contact/orientation/CCD acceptance. Its solved
    /// homothetic endpoint must still be strictly inside every actual edge cap.
    public func prepareProvisionalTrial(points: [Point]) throws -> TrialSnapshot {
        try prepareSnapshot(points:points,requireCurrentCaps:false)
    }
    private func prepareSnapshot(points: [Point], requireCurrentCaps: Bool) throws -> TrialSnapshot {
        guard points.count == poses[0].count, points.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else { throw BodyReferenceError.refused("invalid trial pose") }
        let p=points.map{IP(x:.point($0.x),y:.point($0.y))}
        try Self.validate(p,areaIndices,edges,requireCurrentCaps:requireCurrentCaps)
        let a=Self.area(p,areaIndices), (full,lambda)=measures(p)
        var limit=Double.greatestFiniteMagnitude
        for e in edges { let bound=try (a*Interval.point(e.cap).squared()/Self.lengthSquared(p,e)).checked(); limit=min(limit,bound.lo) }
        let upper=limit.nextDown
        guard upper.isFinite, upper > deflatedArea.hi else { throw BodyReferenceError.refused("no admissible trial domain") }
        return TrialSnapshot(owner:owner,area:try a.checked(),fullPerimeter:try full.checked(),bodyLambda:try lambda.checked(),strictUpperArea:upper)
    }
    public func evaluateTrial(_ snapshot: TrialSnapshot, area: Double, environment: Environment, tensionScale: Double, thicknessScale: Double = 1) throws -> State {
        guard snapshot.owner == owner, area.isFinite, area >= deflatedArea.hi, area <= snapshot.strictUpperArea else { throw BodyReferenceError.refused("outside actual-edge trial domain/foreign snapshot") }
        let ratio=(Interval.point(area)/snapshot.area).nonnegative().squareRoot()
        return try state(area:.point(area),full:snapshot.fullPerimeter*ratio,lambda:snapshot.bodyLambda*ratio,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale)
    }
    /// Enclose the full trial-root area bracket; no pressure monotonicity is assumed.
    /// The tiny outward D boundary admits enclosure uncertainty, not a physical cap change.
    public func encloseTrial(_ snapshot: TrialSnapshot, area: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double = 1) throws -> State {
        guard snapshot.owner == owner, area.valid, area.lo > 0,
              area.lo >= deflatedArea.lo.nextDown, area.hi >= deflatedArea.lo,
              area.hi <= snapshot.strictUpperArea else { throw BodyReferenceError.refused("outside trial enclosure domain/foreign snapshot") }
        let ratio=(area/snapshot.area).nonnegative().squareRoot()
        return try state(area:area,full:snapshot.fullPerimeter*ratio,lambda:snapshot.bodyLambda*ratio,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale)
    }
    public func inverseTrialStock(_ snapshot: TrialSnapshot, target: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double = 1, tolerance: Double = 1e-9, budget: Int = 80) throws -> Root {
        guard snapshot.owner == owner, tensionScale.isFinite, tensionScale >= 0, thicknessScale.isFinite, thicknessScale >= 0 else { throw BodyReferenceError.refused("foreign snapshot/invalid scale") }
        try Self.validateInverse(target,deflatedArea.lo,snapshot.strictUpperArea,tolerance,budget)
        if target == .point(0) { return Root(lower:deflatedArea.lo,upper:deflatedArea.hi,iterations:0) }
        // Lower endpoint is exactly zero by A <= D, without pretending D is binary64.
        let lower=deflatedArea.lo.nextDown
        return try Self.invert({ a in
            if a == lower { return .point(0) }
            let ratio=(Interval.point(a)/snapshot.area).nonnegative().squareRoot()
            return try self.state(area:.point(a),full:snapshot.fullPerimeter*ratio,lambda:snapshot.bodyLambda*ratio,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale).stock
        },target,lower,snapshot.strictUpperArea,tolerance,budget)
    }
    /// Free recovery uses a material/authored anchor, never the currently
    /// compressed contour. Stock, environment and material controls still enter
    /// the same extended bulk inverse on every query; this is not pose memory.
    public func prepareAuthoredNormalBulkDemand() throws -> BulkDemandSnapshot {
        try prepareBulkDemand(points: poses[1].map {
            Point(x: $0.x.midpoint, y: $0.y.midpoint)
        })
    }
    /// Positive-stock demand uses the inherited aggregate body constitutive
    /// ceiling, not individual local-neck homothetic caps. The solver's actual
    /// authored target/accepted motion must still pass unchanged physical guards.
    public func prepareBulkDemand(points: [Point]) throws -> BulkDemandSnapshot {
        try prepareNumericalBulkDemand(points: points)
    }
    private func bulkDemandState(_ snapshot: BulkDemandSnapshot, area: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double) throws -> State {
        guard snapshot.owner == owner, snapshot.domainVersion == Self.bulkDemandVersion,
              area.valid, area.lo > 0, area.lo >= deflatedArea.lo.nextDown,
              area.hi >= deflatedArea.lo, area.hi <= snapshot.strictUpperArea else { throw BodyReferenceError.refused("outside bulk demand domain/foreign snapshot") }
        let ratio=(area/snapshot.area).nonnegative().squareRoot()
        return try state(area:area,full:snapshot.fullPerimeter*ratio,lambda:snapshot.bodyLambda*ratio,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale)
    }
    public func encloseBulkDemand(_ snapshot: BulkDemandSnapshot, area: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double = 1) throws -> BulkDemandEvaluation {
        let result=try bulkDemandState(snapshot,area:area,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale)
        let ratio=(area/snapshot.area).nonnegative().squareRoot()
        var diagnostics=[DemandEdgeDiagnostic](); diagnostics.reserveCapacity(edges.count)
        for (index,e) in edges.enumerated() {
            let length=try (snapshot.edgeLengths[index]*ratio).checked()
            let status: DemandCapStatus = length.hi < e.cap ? .strictlyBelowCap : length.lo >= e.cap ? .atOrAboveCap : .unresolved
            diagnostics.append(DemandEdgeDiagnostic(edgeIndex:index,start:e.start,end:e.end,isBody:e.isBody,scaledLength:length,cap:e.cap,status:status))
        }
        return BulkDemandEvaluation(state:result,capDiagnostics:diagnostics)
    }
    public func evaluateBulkDemand(_ snapshot: BulkDemandSnapshot, area: Double, environment: Environment, tensionScale: Double, thicknessScale: Double = 1) throws -> BulkDemandEvaluation {
        guard area.isFinite, area >= deflatedArea.hi else { throw BodyReferenceError.refused("invalid positive-stock demand area") }
        return try encloseBulkDemand(snapshot,area:.point(area),environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale)
    }
    public func inverseBulkDemandStock(_ snapshot: BulkDemandSnapshot, target: Interval, environment: Environment, tensionScale: Double, thicknessScale: Double = 1, tolerance: Double = 1e-9, budget: Int = 80) throws -> Root {
        guard snapshot.owner == owner, snapshot.domainVersion == Self.bulkDemandVersion,
              target.valid, target.lo > 0, tensionScale.isFinite, tensionScale >= 0,
              thicknessScale.isFinite, thicknessScale >= 0 else { throw BodyReferenceError.refused("invalid positive-stock bulk demand request") }
        let lower=deflatedArea.lo.nextDown
        return try Self.invertApproximate({a in
            if a == lower { return .point(0) }
            return try self.bulkDemandState(snapshot,area:.point(a),environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale).stock
        },target,lower,snapshot.strictUpperArea,tolerance,budget)
    }
    /// The selected visual solver needs a stable representative, not a formal
    /// proof that an interval root can be separated below every binary64 ulp.
    /// Keep the outward enclosure for clear comparisons; when it overlaps the
    /// target, bisect by interval midpoints instead of refusing an ordinary
    /// floating-point root. Other inverse APIs keep their strict solver.
    private static func invertApproximate(_ fn: (Double) throws -> Interval, _ target: Interval,
        _ lower: Double, _ upper: Double, _ tolerance: Double, _ budget: Int) throws -> Root {
        try validateInverse(target,lower,upper,tolerance,budget)
        var lo=lower, hi=upper
        let fl=try fn(lo).checked(), fh=try fn(upper).checked()
        guard fl.midpoint <= target.midpoint,fh.midpoint >= target.midpoint else {
            throw BodyReferenceError.refused("target outside approximate bulk-demand bracket")
        }
        for count in 0..<budget {
            if certifiedRootWidthWithinTolerance(lower:lo,upper:hi,tolerance:tolerance) {
                return Root(lower:lo,upper:hi,iterations:count)
            }
            let m=lo*0.5+hi*0.5
            guard lo < m,m < hi else { return Root(lower:lo,upper:hi,iterations:count) }
            let fm=try fn(m).checked()
            if fm.hi < target.lo { lo=m }
            else if fm.lo > target.hi { hi=m }
            else if fm.midpoint < target.midpoint { lo=m }
            else { hi=m }
        }
        return Root(lower:lo,upper:hi,iterations:budget)
    }
    private static func validateInverse(_ target: Interval, _ lo: Double, _ hi: Double, _ tolerance: Double, _ budget: Int) throws {
        guard target.valid, target.lo >= 0, lo.isFinite, hi.isFinite, lo <= hi, tolerance.isFinite, tolerance > 0, (1...256).contains(budget) else { throw BodyReferenceError.refused("invalid inverse request") }
    }
    /// Certified upper bound for a binary64 bracket width. Keep outward rounding
    /// unless zero subtraction or the same-sign Sterbenz condition proves the
    /// subtraction exact (IEEE-754 gradual underflow; no fast-math).
    /// This admits exact tolerance equality without enlarging the tolerance.
    static func certifiedRootWidthWithinTolerance(lower lo: Double, upper hi: Double, tolerance: Double) -> Bool {
        guard lo.isFinite, hi.isFinite, lo <= hi, tolerance.isFinite, tolerance > 0 else { return false }
        let width = hi - lo
        guard width.isFinite else { return false }
        if width.nextUp <= tolerance { return true }
        let subtractionIsExact = lo == 0 || hi == 0
            || (lo > 0 && lo >= hi * 0.5)
            || (hi < 0 && -hi >= (-lo) * 0.5)
        return subtractionIsExact && width <= tolerance
    }
    private static func invert(_ fn: (Double) throws -> Interval, _ target: Interval, _ lower: Double, _ upper: Double, _ tolerance: Double, _ budget: Int) throws -> Root {
        try validateInverse(target,lower,upper,tolerance,budget)
        var lo=lower, hi=upper
        let fl=try fn(lo).checked(), fh=try fn(hi).checked()
        guard fl.hi <= target.lo, fh.lo >= target.hi else { throw BodyReferenceError.refused("target not certified bracketed") }
        for count in 0..<budget {
            if certifiedRootWidthWithinTolerance(lower: lo, upper: hi, tolerance: tolerance) { return Root(lower:lo,upper:hi,iterations:count) }
            let m=lo*0.5+hi*0.5
            guard lo < m, m < hi else { throw BodyReferenceError.refused("binary64 root resolution exhausted") }
            let fm=try fn(m).checked()
            if fm.hi < target.lo { lo=m }
            else if fm.lo > target.hi { hi=m }
            else {
                let a=lo*0.5+m*0.5, b=m*0.5+hi*0.5
                let fa=try fn(a).checked(), fb=try fn(b).checked()
                var moved=false
                if fa.hi < target.lo, a > lo { lo=a; moved=true }
                if fb.lo > target.hi, b < hi { hi=b; moved=true }
                guard moved else { throw BodyReferenceError.refused("numerically unresolved root") }
            }
        }
        throw BodyReferenceError.refused("root work budget exhausted")
    }
}
#endif
