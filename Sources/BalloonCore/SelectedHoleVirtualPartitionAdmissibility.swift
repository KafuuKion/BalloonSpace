#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// Numerical partition admissibility only. Virtual caps are not membrane edges,
/// collision surfaces, gas stocks or permanent material constraints.
struct SelectedHoleVirtualPartitionAdmissibility {
    enum Failure: String, Error {
        case capacity, topology, referenceBranch, adjacentVirtualConflict
        case degenerateEdge, nonfinite, unresolvedDomain, staleOwner, endpointBox
    }
    typealias Q = BoundedRational
    struct Triangle: Hashable {
        let a: Int, b: Int, p: Int, sign: Int
        var key: String { "\(a):\(b):\(p):\(sign)" }
        var vertices: [Int] { [a,b,p] }
        func determinant(_ q: [Vector2]) -> Double { Double(sign)*(q[b]-q[a]).cross(q[p]-q[a]) }
        func exact(_ q: [Vector2]) throws -> Q {
            let ax=try Q(exactly:q[a].x), ay=try Q(exactly:q[a].y)
            let bx=try Q(exactly:q[b].x).subtracting(ax), by=try Q(exactly:q[b].y).subtracting(ay)
            let px=try Q(exactly:q[p].x).subtracting(ax), py=try Q(exactly:q[p].y).subtracting(ay)
            let d=try bx.multiplied(by:py).subtracting(by.multiplied(by:px))
            return sign == 1 ? d : d.negated()
        }
        func strict(_ q: [Vector2]) -> Bool {
            let length=(q[b]-q[a]).length
            return length.isFinite && length>0 && determinant(q)>PreparedApprovedHoleGeometry.lengthTolerance*length
        }
    }
    struct Witness: Equatable {
        let domain: Int, representation: Int
        let first: OrientedBoundaryDomain.Edge, second: OrientedBoundaryDomain.Edge
    }
    let prepared: PreparedApprovedHoleGeometry
    let domains: [OrientedBoundaryDomain]
    let caps: [OrientedBoundaryDomain.Edge]
    let reference: [Vector2]
    let referenceFloat: [Vector2]
    private(set) var triangles: [Triangle] = []
    private(set) var witnesses: [Witness] = []
    private(set) var support = Set<Int>()
    private(set) var predicateChecks = 0
    private(set) var scans = 0
    private(set) var endpointEnvelope: EndpointEnvelope?
    private(set) var endpointBoxContained: Bool?
    private(set) var maximumRepresentationBound = 0.0
    private(set) var maximumStrictTarget = 0.0

    mutating func validateEndpointBox(_ q: [Vector2]) throws {
        guard let envelope=endpointEnvelope else {return}
        let contained=envelope.contains(q);endpointBoxContained=contained
        guard contained else {throw Failure.endpointBox}
    }

    init(prepared: PreparedApprovedHoleGeometry, reference: [Vector2], successors: [Int]) throws {
        let c=prepared.content, n=reference.count
        guard (3...512).contains(n), n==c.family.descriptor.boundaryCount,
              successors.count==n, c.frames.standard.count==n,
              c.bodyFluidCap.a==c.nozzleFluidCap.b, c.bodyFluidCap.b==c.nozzleFluidCap.a else { throw Failure.topology }
        let membrane=c.bodyMembrane+c.nozzleMembrane
        guard membrane.count==n, Set(membrane.map{$0.a}).count==n,
              membrane.allSatisfy({reference.indices.contains($0.a) && reference.indices.contains($0.b) && successors[$0.a]==$0.b}) else { throw Failure.topology }
        let loops=c.loops.map{Array($0.start..<($0.start+$0.count))}
        guard let outer=loops.first, loops.flatMap({$0}).sorted()==Array(reference.indices) else { throw Failure.topology }
        let physical=try OrientedBoundaryDomain(outer:outer,holes:Array(loops.dropFirst()))
        let body=try OrientedBoundaryDomain(outer:c.bodyOuter,holes:[c.bodyHole])
        let nozzle=try OrientedBoundaryDomain(outer:c.nozzleMembers)
        let caps=[OrientedBoundaryDomain.Edge(a:c.bodyFluidCap.a,b:c.bodyFluidCap.b,cycle:0),
                  OrientedBoundaryDomain.Edge(a:c.nozzleFluidCap.a,b:c.nozzleFluidCap.b,cycle:0)]
        for (domain,cap) in zip([body,nozzle],caps) {
            guard domain.edges.contains(cap), domain.edges.allSatisfy({$0==cap || successors[$0.a]==$0.b}) else { throw Failure.topology }
        }
        self.prepared=prepared; self.domains=[physical,body,nozzle]; self.caps=caps
        self.reference=reference; self.referenceFloat=try Self.centeredFloat(reference)
        // A valid accepted epoch is the only branch source.
        for q in [reference,referenceFloat] {for domain in domains {
            try domain.validate(in:q,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
        }}
    }
    static func centeredFloat(_ q: [Vector2]) throws -> [Vector2] {
        guard !q.isEmpty, q.count<=512, q.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else { throw Failure.nonfinite }
        // Retain exact RNE midpoint; share the realizer's RN64 then RN32 conversion.
        let ox=try Q(exactly:q.map{$0.x}.min()!).adding(Q(exactly:q.map{$0.x}.max()!)).divided(by:Q(2)).toDouble()
        let oy=try Q(exactly:q.map{$0.y}.min()!).adding(Q(exactly:q.map{$0.y}.max()!)).divided(by:Q(2)).toDouble()
        let converter=DirectDrawableNumerics.CoordinateConverter()
        return try q.map {p in
            let x=try converter.difference(p.x,ox)
            // Preserve rational overflow refusal before evaluating the next axis.
            guard x.isFinite else {throw Q.Refusal.rationalOverflow}
            let y=try converter.difference(p.y,oy)
            guard y.isFinite else {throw Q.Refusal.rationalOverflow}
            let f=Vector2(x:Double(Float(x)),y:Double(Float(y)))
            guard f.x.isFinite,f.y.isFinite else {throw Failure.nonfinite};return f
        }
    }
    /// Pure endpoint gate. Failure remains unresolved unless the existing solve
    /// can produce a candidate passing the same full domain checks.
    func domainsValid(_ q: [Vector2]) -> Bool {
        do {for ps in [q,try Self.centeredFloat(q)] {for domain in domains {
            try domain.validate(in:ps,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
        }};return true} catch {return false}
    }
    mutating func observe(_ q: [Vector2]) throws -> Bool {
        guard q.count==reference.count, scans<13 else {throw Failure.capacity}
        scans+=1
        let oldCount=triangles.count
        for (ri,ps) in [q,try Self.centeredFloat(q)].enumerated() {
            for di in 1...2 {
                let cap=caps[di-1]
                let found=try domains[di].constructionFiniteConflicts(in:ps,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,maximum:64)
                predicateChecks+=found.predicateChecks
                for conflict in found.conflicts {
                    switch conflict {
                    case let .adjacent(previous,current,next):
                        if (previous==cap.a && current==cap.b) || (current==cap.a && next==cap.b) {throw Failure.adjacentVirtualConflict}
                        // Physical-only defects stay owned by the existing solver.
                    case let .edges(first,second):
                        guard first==cap || second==cap else {continue}
                        let witness=Witness(domain:di,representation:ri,first:first,second:second)
                        let choices=first==cap ? [(first,second),(second,first)] : [(second,first),(first,second)]
                        var chosen:[Triangle]?
                        for (base,partner) in choices {
                            var ts:[Triangle]=[];var commonSign:Int?;var okay=true
                            for p in [partner.a,partner.b] {
                                let raw=try Triangle(a:base.a,b:base.b,p:p,sign:1).exact(reference),sign=raw.sign
                                if sign==0 || (commonSign != nil && commonSign != sign) {okay=false;break}
                                var a=base.a,b=base.b,s=sign;if a>b {swap(&a,&b);s = -s}
                                let t=Triangle(a:a,b:b,p:p,sign:s)
                                if try [reference,referenceFloat].contains(where:{try t.exact($0).sign<=0 || !t.strict($0)}) {okay=false;break}
                                commonSign=sign;ts.append(t)
                            }
                            if okay && ts.count==2 {chosen=ts;break}
                        }
                        guard let ts=chosen else {throw Failure.referenceBranch}
                        if !witnesses.contains(witness) {guard witnesses.count<64 else {throw Failure.capacity};witnesses.append(witness)}
                        support.formUnion([first.a,first.b,second.a,second.b])
                        for t in ts where !triangles.contains(t) {guard triangles.count<128 else {throw Failure.capacity};triangles.append(t)}
                    }
                }
            }
        }
        triangles.sort{$0.key<$1.key}
        return triangles.count != oldCount
    }
    func branchValid(_ q:[Vector2]) throws -> Bool {
        let f=try Self.centeredFloat(q)
        return try triangles.allSatisfy {try $0.exact(q).sign>0 && $0.exact(f).sign>0 && $0.strict(q) && $0.strict(f)}
    }
    mutating func rows(linearization l:[Vector2],anchor:[Vector2],correctionLimit:Double) throws -> [SoftBalloon.RestorationRow] {
        if endpointEnvelope == nil {endpointEnvelope=try EndpointEnvelope(anchor:anchor,correctionLimit:correctionLimit)}
        guard let envelope=endpointEnvelope,envelope.contains(l) else {throw Failure.endpointBox}
        // Endpoint-format bound only. The tangent row does not certify its own
        // nonlinear remainder, residual allowance or rounded reconstruction.
        // The original next-pass relinearization and final gates remain required.
        let f=try Self.centeredFloat(l)
        var result:[SoftBalloon.RestorationRow]=[]
        for t in triangles {
            let ll=(l[t.b]-l[t.a]).length,fl=(f[t.b]-f[t.a]).length
            guard ll.isFinite,ll>0,fl.isFinite,fl>0 else {throw Failure.degenerateEdge}
            let bound=try envelope.bound(t),margin=bound.strictTarget
            maximumRepresentationBound=max(maximumRepresentationBound,bound.representation)
            maximumStrictTarget=max(maximumStrictTarget,margin)
            let a=l[t.a],b=l[t.b],p=l[t.p],sign=Double(t.sign)
            var g=Array(repeating:Vector2.zero,count:l.count)
            g[t.a]=Vector2(x:b.y-p.y,y:p.x-b.x)*sign
            g[t.b]=Vector2(x:p.y-a.y,y:a.x-p.x)*sign
            g[t.p]=Vector2(x:a.y-b.y,y:b.x-a.x)*sign
            var rhs=margin-sign*(b-a).cross(p-a)
            for i in [t.a,t.b,t.p] {rhs+=g[i].dot(l[i]-anchor[i])}
            guard rhs.isFinite else {throw Failure.nonfinite}
            result.append(SoftBalloon.RestorationRow(coefficients:g,rhs:rhs,name:"virtual_partition_"+t.key))
        }
        return result
    }
    func diagnostic(_ q:[Vector2]) throws -> [String:Any] {
        let f=try Self.centeredFloat(q)
        return ["endpointEnvelopeActive":endpointEnvelope != nil,
            "endpointBoxContained":endpointBoxContained.map{$0 as Any} ?? NSNull(),
            "maximumRepresentationBound":maximumRepresentationBound,"maximumStrictTarget":maximumStrictTarget,
            "witnessCount":witnesses.count,"triangleCount":triangles.count,"predicateChecks":predicateChecks,"scans":scans,
            "support":support.sorted(),"rows":try triangles.map{t -> [String:Any] in
                let dl=t.determinant(q)/(q[t.b]-q[t.a]).length,df=t.determinant(f)/(f[t.b]-f[t.a]).length
                guard dl.isFinite,df.isFinite else {throw Failure.nonfinite}
                return ["vertices":t.vertices,"sign":t.sign,"literalGapM":dl,"centeredFloatGapM":df]
            }]
    }
}
#endif

#if BALLOON_DONUT_PRODUCT_PREPARATION
extension SelectedHoleVirtualPartitionAdmissibility {
    /// Numerical representation bound over a declared full-vertex candidate box.
    /// No geometry in the box is admitted, and degenerate members are allowed.
    /// All actual endpoint/domain/motion/material checks remain independent.
    struct EndpointEnvelope {
        typealias I = SoftBalloon.RestorationInterval
        struct Box { let x: I, y: I }
        struct Bound {
            let representation: Double, literalArithmetic: Double, floatArithmetic: Double
            let literalThreshold: Double, floatThreshold: Double, strictTarget: Double
        }
        let boxes: [Box]
        let roundingErrors: [Vector2]
        let center: Box

        private static func magnitude(_ x: I) -> Double { max(abs(x.lo),abs(x.hi)) }
        private static func add(_ a: Double,_ b: Double) throws -> Double {
            guard a>=0,b>=0 else {throw Failure.nonfinite}
            return try (I(a)+I(b)).hi
        }
        private static func mul(_ a: Double,_ b: Double) throws -> Double {
            guard a>=0,b>=0 else {throw Failure.nonfinite}
            return try (I(a)*I(b)).hi
        }
        private static func sum(_ xs: [Double]) throws -> Double {
            try xs.reduce(0) {try add($0,$1)}
        }
        private static func expanded(_ x: I,_ e: Double) throws -> I {
            guard e>=0 else {throw Failure.nonfinite}
            return try I((x-I(e)).lo,(x+I(e)).hi)
        }
        /// Full successor spacing at an outward magnitude bound. For every
        /// finite real x with |x|<=m, this bounds RN64(x)-x, including zero,
        /// subnormals, ties and a binade transition. No half-ULP underflow.
        private static func h64(_ m: Double) throws -> Double {
            guard m.isFinite,m>=0,m.nextUp.isFinite else {throw Failure.nonfinite}
            let e=m.nextUp-m
            guard e.isFinite,e>0 else {throw Failure.nonfinite};return e
        }
        @inline(never) private static func float32(_ x: Double) -> Float { Float(x) }
        /// Ceil to a finite Float first, then use its full successor spacing.
        /// This also covers RN32 intervals crossing an exact rounding-cell edge.
        private static func h32(_ m: Double) throws -> Double {
            guard m.isFinite,m>=0 else {throw Failure.nonfinite}
            var upper=float32(m)
            guard upper.isFinite else {throw Failure.nonfinite}
            if Double(upper)<m {upper=upper.nextUp}
            guard upper.isFinite,upper.nextUp.isFinite else {throw Failure.nonfinite}
            let e=Double(upper.nextUp)-Double(upper)
            guard e.isFinite,e>0 else {throw Failure.nonfinite};return e
        }
        init(anchor: [Vector2],correctionLimit: Double) throws {
            guard (3...512).contains(anchor.count),correctionLimit.isFinite,correctionLimit>0,
                  anchor.allSatisfy({$0.x.isFinite && $0.y.isFinite}),
                  SoftBalloon.restorationFloatingPointSupported(),
                  Self.float32(Double(Float.leastNonzeroMagnitude))==Float.leastNonzeroMagnitude,
                  Self.float32(1+Double(Float.ulpOfOne)*0.5)==1,
                  Self.float32(1+Double(Float.ulpOfOne)*1.5)==Float(1).nextUp.nextUp else {throw Failure.nonfinite}
            let radius=try I(2)*I(correctionLimit)
            let boxes=try anchor.map {p -> Box in
                let x=try I(p.x),y=try I(p.y)
                return try Box(x:I((x-radius).lo,(x+radius).hi),y:I((y-radius).lo,(y+radius).hi))
            }
            try self.init(boxes:boxes)
        }
        /// Same enclosure arithmetic; finite boxes may describe one moving
        /// vertex. No geometry, currentness or admission authority is supplied.
        init(boxes:[Box]) throws {
            guard (3...512).contains(boxes.count),SoftBalloon.restorationFloatingPointSupported(),
                  Self.float32(Double(Float.leastNonzeroMagnitude))==Float.leastNonzeroMagnitude,
                  Self.float32(1+Double(Float.ulpOfOne)*0.5)==1,
                  Self.float32(1+Double(Float.ulpOfOne)*1.5)==Float(1).nextUp.nextUp else {throw Failure.nonfinite}
            // One preparation traversal, the SAME eight ordered min/max
            // reductions, then one error traversal: ten named visits per vertex.
            var xl=[Double](),xh=[Double](),yl=[Double](),yh=[Double]()
            xl.reserveCapacity(boxes.count);xh.reserveCapacity(boxes.count)
            yl.reserveCapacity(boxes.count);yh.reserveCapacity(boxes.count)
            for box in boxes {xl.append(box.x.lo);xh.append(box.x.hi);yl.append(box.y.lo);yh.append(box.y.hi)}
            func origin(_ lows:[Double],_ highs:[Double]) throws -> I {
                let low=try I(lows.min()!,highs.min()!)
                let high=try I(lows.max()!,highs.max()!)
                let midpoint=try (low+high)/I(2)
                return try Self.expanded(midpoint,Self.h64(Self.magnitude(midpoint)))
            }
            let center=try Box(x:origin(xl,xh),y:origin(yl,yh))
            func error(_ box:I,_ origin:I) throws -> Double {
                let exact=try box-origin
                let first=try Self.h64(Self.magnitude(exact))
                let rounded=try Self.expanded(exact,first)
                return try Self.add(first,Self.h32(Self.magnitude(rounded)))
            }
            self.boxes=boxes;self.center=center
            self.roundingErrors=try boxes.map {try Vector2(x:error($0.x,center.x),y:error($0.y,center.y))}
        }
        /// All vertices matter: an unsupported extremum can change the center.
        func contains(_ q: [Vector2]) -> Bool {
            q.count==boxes.count && q.indices.allSatisfy {i in
                q[i].x.isFinite && q[i].y.isFinite && q[i].x>=boxes[i].x.lo && q[i].x<=boxes[i].x.hi
                && q[i].y>=boxes[i].y.lo && q[i].y<=boxes[i].y.hi
            }
        }
        private static func vectorSum(_ a: Vector2,_ b: Vector2) throws -> Vector2 {
            try Vector2(x:add(a.x,b.x),y:add(a.y,b.y))
        }
        /// Bound Vector2's two rounded differences, two products and subtraction.
        /// Bounds are magnitudes, so no positive edge-length lower bound is needed.
        private static func determinantRoundoff(_ u: Vector2,_ v: Vector2) throws -> Double {
            let du=try Vector2(x:h64(u.x),y:h64(u.y)),dv=try Vector2(x:h64(v.x),y:h64(v.y))
            let ru=try vectorSum(u,du),rv=try vectorSum(v,dv)
            let p1=try mul(ru.x,rv.y),p2=try mul(ru.y,rv.x)
            let hp1=try h64(p1),hp2=try h64(p2)
            let ep1=try sum([mul(u.x,dv.y),mul(v.y,du.x),mul(du.x,dv.y),hp1])
            let ep2=try sum([mul(u.y,dv.x),mul(v.x,du.y),mul(du.y,dv.x),hp2])
            let differenceMagnitude=try sum([p1,hp1,p2,hp2])
            return try sum([ep1,ep2,h64(differenceMagnitude)])
        }
        private static func threshold(_ u: Vector2) throws -> Double {
            let ux=try add(u.x,h64(u.x)),uy=try add(u.y,h64(u.y))
            let xx=try mul(ux,ux),yy=try mul(uy,uy)
            let ss=try sum([xx,h64(xx),yy,h64(yy)])
            let roundedSum=try add(ss,h64(ss))
            let root=SoftBalloon.restorationRoundedSquareRoot(roundedSum).nextUp
            guard root.isFinite,root>=0 else {throw Failure.nonfinite}
            let p=try mul(PreparedApprovedHoleGeometry.lengthTolerance,root)
            return try add(p,h64(p))
        }
        func bound(_ t: Triangle) throws -> Bound {
            guard [t.a,t.b,t.p].allSatisfy({boxes.indices.contains($0)}),Set(t.vertices).count==3,
                  t.sign == 1 || t.sign == -1 else {throw Failure.topology}
            func relative(_ j: Int) throws -> Vector2 {
                try Vector2(x:Self.magnitude(boxes[j].x-boxes[t.a].x),y:Self.magnitude(boxes[j].y-boxes[t.a].y))
            }
            let u=try relative(t.b),v=try relative(t.p)
            let eu=try Self.vectorSum(roundingErrors[t.b],roundingErrors[t.a])
            let ev=try Self.vectorSum(roundingErrors[t.p],roundingErrors[t.a])
            let e=try Self.sum([Self.mul(u.x,ev.y),Self.mul(u.y,ev.x),Self.mul(v.y,eu.x),Self.mul(v.x,eu.y),Self.mul(eu.x,ev.y),Self.mul(eu.y,ev.x)])
            let uf=try Self.vectorSum(u,eu),vf=try Self.vectorSum(v,ev)
            let ad=try Self.determinantRoundoff(u,v),af=try Self.determinantRoundoff(uf,vf)
            let td=try Self.threshold(u),tf=try Self.threshold(uf)
            let margin=try max(Self.add(td,ad),Self.sum([tf,ad,e,af])).nextUp
            guard margin.isFinite,margin>0 else {throw Failure.nonfinite}
            return Bound(representation:e,literalArithmetic:ad,floatArithmetic:af,
                literalThreshold:td,floatThreshold:tf,strictTarget:margin)
        }
    }
}
#endif
