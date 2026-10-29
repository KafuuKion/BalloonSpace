#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// Direct numerical geometry for the owned backend. No CoverageRoot, binding,
/// stage, receipt, hash or serialized proof is constructed here.
struct OwnedRuntimeGeometry {
    enum Failure: Error { case input, topology, motion(Int, Int, String), adjacent(Int), endpoint }
    struct Pair: Hashable { let first: Int; let second: Int }
    struct Motion { let episodes: [Pair: CoveragePairState] }
    /// Provenance exists only for the actual physical Double/centered-Float calls.
    /// The hint retains authenticated original Double support bits, never a domain receipt.
    struct PhysicalEndpointConflict: Error {
        enum Representation: Equatable { case double, centeredFloat }
        private struct VertexBits {
            let id: Int
            let x: UInt64
            let y: UInt64
        }
        let representation: Representation
        let conflict: OrientedBoundaryDomain.ValidationConflict
        let supportVertexIDs: [Int]
        let collectionComplete: Bool
        private let candidateCount: Int
        private let vertexBits: [VertexBits]

        fileprivate init(representation: Representation,
                         conflict: OrientedBoundaryDomain.ValidationConflict,
                         candidate: [Vector2], completeSupport: [Int]? = nil) {
            self.representation = representation
            self.conflict = conflict
            supportVertexIDs = completeSupport ?? conflict.vertexIDs
            collectionComplete = completeSupport != nil
            candidateCount = candidate.count
            vertexBits = supportVertexIDs.map {
                VertexBits(id: $0, x: candidate[$0].x.bitPattern, y: candidate[$0].y.bitPattern)
            }
        }

        var failure: OrientedBoundaryDomain.Failure { conflict.failure }

        /// Local witness freshness only. The solver must separately retain/bind
        /// the complete candidate and its live owner, frame and state revision.
        /// Float-origin witnesses still compare the original Double input bits.
        func matches(_ points: [Vector2]) -> Bool {
            guard points.count == candidateCount else { return false }
            return vertexBits.allSatisfy {
                points.indices.contains($0.id) && points[$0.id].x.bitPattern == $0.x &&
                    points[$0.id].y.bitPattern == $0.y
            }
        }
    }
    struct PhysicalEndpointCollectionIncomplete: Error {
        struct ZeroEdgeObservation {
            let edge: OrientedBoundaryDomain.ZeroEdgeObservation
            let representedA: Vector2
            let representedB: Vector2
        }
        let failure: OrientedBoundaryDomain.Failure
        let reason: String
        // Detached first-conflict and later-obstruction provenance only. These
        // values cannot be consumed as complete or partial recovery support.
        let representation: PhysicalEndpointConflict.Representation
        let first: OrientedBoundaryDomain.ValidationConflict
        let zeroEdgeObservation: ZeroEdgeObservation?
    }
    let gasGeometryPolicy: OwnedGasGeometryPolicy
    let terminalScalarBinding: OwnedTerminalScalarBinding?
    let successors: [Int]
    let predecessors: [Int]
    let physical: OrientedBoundaryDomain
    let domains: [OrientedBoundaryDomain]
    private let eligible: Set<Pair>
    private let cycleOfVertex: [Int]

    init(successors: [Int], loops: [[Int]], domains: [OrientedBoundaryDomain],
         eligiblePairs: [(Int, Int)],
         gasGeometryPolicy: OwnedGasGeometryPolicy = .legacyEmbeddedPartitions,
         terminalScalarBinding: OwnedTerminalScalarBinding? = nil) throws {
        let n = successors.count
        guard n > 2, loops.flatMap({$0}).sorted() == Array(0..<n),
              loops.allSatisfy({ ids in ids.count > 2 && ids.indices.allSatisfy {
                  successors[ids[$0]] == ids[($0 + 1) % ids.count]
              } }) else { throw Failure.topology }
        var previous = Array(repeating: -1, count: n)
        for i in successors.indices { previous[successors[i]] = i }
        var pairs = Set<Pair>()
        for (i, j) in eligiblePairs {
            guard i >= 0, j > i, j < n,
                  Set([i,successors[i],j,successors[j]]).count == 4,
                  pairs.insert(Pair(first:i,second:j)).inserted else { throw Failure.topology }
        }
        if gasGeometryPolicy == .dryZeroStockTerminalScalarV2 {
            guard let terminalScalarBinding,
                  terminalScalarBinding.matches(successors:successors,loops:loops,domains:domains) else {throw Failure.topology}
        } else if terminalScalarBinding != nil {throw Failure.topology}
        self.terminalScalarBinding=terminalScalarBinding
        self.gasGeometryPolicy = gasGeometryPolicy
        self.successors = successors; predecessors = previous
        var cycleIDs = Array(repeating: -1, count: n)
        for (cycle, ids) in loops.enumerated() { for id in ids { cycleIDs[id] = cycle } }
        cycleOfVertex = cycleIDs
        physical = try OrientedBoundaryDomain(outer: loops[0], holes: Array(loops.dropFirst()))
        self.domains = domains; eligible = pairs
    }

    func validateEndpoint(_ points: [Vector2]) throws {
        do {
            try validateEndpointReportingPhysicalConflict(points)
        } catch let conflict as PhysicalEndpointConflict {
            throw conflict.failure
        }
    }

    /// Same endpoint sequence; only the two real physical checks can attach
    /// representation provenance. Artificial/numerical domains keep their errors.
    func validateEndpointReportingPhysicalConflict(_ points: [Vector2],
        collectionBudget: PhysicalConflictCollectionBudget? = nil) throws {
        guard points.count == successors.count, points.allSatisfy(HoleGeometryKernel.finite) else { throw Failure.input }
        // Actual physical boundary, including adjacent ordering and hole containment.
        try validatePhysicalEndpoint(points, original: points, representation: .double, collectionBudget: collectionBudget)
        switch gasGeometryPolicy {
        case .legacyEmbeddedPartitions:
            for domain in domains {
                try domain.validate(in:points,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,
                                    areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
            }
        case .dryRetainedBodyScalarV1, .dryZeroStockTerminalScalarV2:
            // Preserve the physical Float obligation formerly bundled with the
            // artificial partition; use the identical centered conversion.
            let floatPoints=try SelectedHoleVirtualPartitionAdmissibility.centeredFloat(points)
            try validatePhysicalEndpoint(floatPoints, original: points, representation: .centeredFloat, collectionBudget: collectionBudget)
            for representation in [points,floatPoints] {
                if gasGeometryPolicy == .dryZeroStockTerminalScalarV2 {
                    guard let terminalScalarBinding else {throw Failure.topology}
                    try terminalScalarBinding.validate(in:representation)
                } else {
                    for domain in domains {
                        try gasGeometryPolicy.validateScalarCycles(domain,in:representation)
                    }
                }
            }
        }
    }

    private func validatePhysicalEndpoint(_ representationPoints: [Vector2], original: [Vector2],
                                         representation: PhysicalEndpointConflict.Representation,
                                         collectionBudget: PhysicalConflictCollectionBudget?) throws {
        do {
            try physical.validateReportingConflict(in: representationPoints,
                lengthTolerance: PreparedApprovedHoleGeometry.lengthTolerance,
                areaTolerance: PreparedApprovedHoleGeometry.areaTolerance,
                collectionBudget: collectionBudget,
                allowBoundaryContact: gasGeometryPolicy != .legacyEmbeddedPartitions,
                // The numerical scalar path does not require a simple material
                // ring. Do not turn a screen-scale self-fold proxy into a fatal
                // interaction gate. Legacy partition geometry stays unchanged.
                contactTolerance: gasGeometryPolicy != .legacyEmbeddedPartitions ? OrientedBoundaryDomain.numericalSurfaceContactTolerance:0,
                allowSameCycleFolding: gasGeometryPolicy != .legacyEmbeddedPartitions)
        } catch let result as OrientedBoundaryDomain.IncompleteValidationConflict {
            throw PhysicalEndpointCollectionIncomplete(failure: result.failure, reason: result.reason,
                representation:representation,first:result.first,
                zeroEdgeObservation:result.zeroEdgeObservation.map {
                    .init(edge:$0,representedA:representationPoints[$0.a],representedB:representationPoints[$0.b])
                })
        } catch let result as OrientedBoundaryDomain.CompleteValidationConflict {
            guard let collectionBudget = collectionBudget else {
                throw PhysicalEndpointCollectionIncomplete(failure: result.failure,
                    reason: "missing_transaction_budget",representation:representation,first:result.first,
                    zeroEdgeObservation:nil)
            }
            do { try collectionBudget.reserveBindingExport(count: result.support.count) }
            catch {
                throw PhysicalEndpointCollectionIncomplete(failure: result.failure,
                    reason: "binding_export_budget",representation:representation,first:result.first,
                    zeroEdgeObservation:nil)
            }
            throw PhysicalEndpointConflict(representation: representation,
                conflict: result.first, candidate: original, completeSupport: result.support)
        } catch let conflict as OrientedBoundaryDomain.ValidationConflict {
            throw PhysicalEndpointConflict(representation: representation, conflict: conflict,
                                           candidate: original)
        }
    }

    private struct Box {
        let edge: Int, minX: Double, maxX: Double, minY: Double, maxY: Double
    }
    /// Closed affine-motion envelopes: strict separation alone excludes a pair.
    /// Every overlapping box pair is enumerated; dense input naturally becomes dense.
    private func candidates(_ a: [Vector2], _ b: [Vector2]) -> [Pair] {
        var boxes=[Box]()
        boxes.reserveCapacity(successors.count)
        for i in successors.indices {
            let j=successors[i]
            let minX=min(min(a[i].x,a[j].x),min(b[i].x,b[j].x))
            let maxX=max(max(a[i].x,a[j].x),max(b[i].x,b[j].x))
            let minY=min(min(a[i].y,a[j].y),min(b[i].y,b[j].y))
            let maxY=max(max(a[i].y,a[j].y),max(b[i].y,b[j].y))
            boxes.append(Box(edge:i,minX:minX,maxX:maxX,minY:minY,maxY:maxY))
        }
        boxes.sort {$0.minX == $1.minX ? $0.edge < $1.edge : $0.minX < $1.minX}
        var active = [Box](), result = [Pair]()
        for box in boxes {
            active.removeAll { $0.maxX < box.minX }
            for other in active where !(other.maxY < box.minY || box.maxY < other.minY) {
                let pair = Pair(first:min(box.edge,other.edge),second:max(box.edge,other.edge))
                if eligible.contains(pair) { result.append(pair) }
            }
            active.append(box)
        }
        return result.sorted { $0.first == $1.first ? $0.second < $1.second : $0.first < $1.first }
    }

    func endpointCrossings(_ points: [Vector2]) throws -> [(Int,Int)] {
        guard points.count==successors.count,points.allSatisfy(HoleGeometryKernel.finite) else {throw Failure.input}
        return candidates(points,points).compactMap {pair in
            let a=points[pair.first],b=points[successors[pair.first]],
                c=points[pair.second],d=points[successors[pair.second]]
            if gasGeometryPolicy != .legacyEmbeddedPartitions {
                // Match endpoint admission; same-ring folds remain the main
                // material response's responsibility, not a repair/reject loop.
                if cycleOfVertex[pair.first] == cycleOfVertex[pair.second] {return nil}
                let x=(b-a).cross(c-a),y=(b-a).cross(d-a),z=(d-c).cross(a-c),w=(d-c).cross(b-c)
                guard x*y<0 && z*w<0 else {return nil}
                let residual=min(a.distance(to:PolygonMath.closestPoint(on:c,d,to:a)),
                    b.distance(to:PolygonMath.closestPoint(on:c,d,to:b)),
                    c.distance(to:PolygonMath.closestPoint(on:a,b,to:c)),
                    d.distance(to:PolygonMath.closestPoint(on:a,b,to:d)))
                guard residual>OrientedBoundaryDomain.numericalSurfaceContactTolerance else {return nil}
            } else if !PolygonMath.segmentsIntersect(a,b,c,d) {return nil}
            return (pair.first,pair.second)
        }
    }

    /// Episode state belongs to accepted physical state. Provisional checks return
    /// replacement state without modifying the owner. AABB-excluded pairs are free.
    func validateMotion(from a: [Vector2], to b: [Vector2],
                        episodes: [Pair: CoveragePairState]?) throws -> Motion {
        guard a.count == successors.count, b.count == a.count,
              a.allSatisfy(HoleGeometryKernel.finite),b.allSatisfy(HoleGeometryKernel.finite),
              SoftBalloon.restorationFloatingPointSupported() else { throw Failure.input }
        var result = [Pair: CoveragePairState]()
        for pair in candidates(a,b) {
            let ids = [pair.first,successors[pair.first],pair.second,successors[pair.second]]
            do {
                let next = try Self.advancePair(ids.map{a[$0]}, ids.map{b[$0]},
                                               incoming:episodes.map{$0[pair] ?? .free})
                if next != .free { result[pair] = next }
            } catch { throw Failure.motion(pair.first,pair.second,String(describing:error)) }
        }
        for current in successors.indices {
            try Self.validateAdjacent([a[predecessors[current]],a[current],a[successors[current]]],
                                      [b[predecessors[current]],b[current],b[successors[current]]],vertex:current)
        }
        try validateEndpoint(b)
        return Motion(episodes:result)
    }

    private static func advancePair(_ start: [Vector2], _ end: [Vector2],
                                    incoming: CoveragePairState?) throws -> CoveragePairState {
        typealias K = ContactProvenancePair
        let sp = start.map { CoveragePoint($0.x,$0.y) }, ep = end.map { CoveragePoint($0.x,$0.y) }
        let a = try start.map {try K.V($0)}, b = try end.map {try K.V($0)}
        let original = try K.polynomials(a,b,start:sp,end:ep,structural:false)
        var state: CoveragePairState
        if let incoming { state = incoming }
        else if K.strictSeparation(a,a,original.map{K.constant($0.c0)}) { state = .free }
        else if let chart = try K.sourceChart(original,a) { state = chart }
        else if original.allSatisfy({$0.c0.isExactZero}) { state = .unoriented }
        else { throw K.Stop(reason:"initial_contact_ambiguous") }
        if state == .free && !K.strictSeparation(a,a,original.map{K.constant($0.c0)}) {
            throw K.Stop(reason:"free_state_not_separated")
        }
        var weakNodes = 0, orderedNodes = 0
        _ = try K.weakCertificate(original,depthLimit:36,nodeLimit:1024,nodes:&weakNodes)
        let separated = K.endpointSeparated(b,original)
        if state == .unoriented || (state == .free && original.allSatisfy({K.zero($0)})) {
            return separated ? .free : .unoriented
        }
        let remaining = 1024 - weakNodes
        guard remaining > 0 else { throw K.Stop(reason:"combined_pair_work_limit") }
        let ps = try K.polynomials(a,b,start:sp,end:ep,structural:true)
        if incoming == nil {
            if K.strictSeparation(a,a,ps.map{K.constant($0.c0)}) { state = .free }
            else if let chart = try K.sourceChart(ps,a) { state = chart }
            else { throw K.Stop(reason:"cold_unoriented_contact") }
        }
        if case let .ordered(edge,sign) = state, !K.weak(ps[2*edge].c0,ps[2*edge+1].c0,sign) {
            throw K.Stop(reason:"inherited_side_mismatch")
        }
        return try K.ordered(a,b,ps,incoming:state,depth:0,depthLimit:36,nodeLimit:remaining,nodes:&orderedNodes)
    }

    /// Adjacent edges may pass through a straight angle but must never backtrack
    /// or collapse. Outward interval hull subdivision rejects ambiguity, not accepts it.
    private static func validateAdjacent(_ a: [Vector2], _ b: [Vector2], vertex: Int) throws {
        typealias I = SoftBalloon.RestorationInterval
        typealias V = SoftBalloon.RestorationIntervalVector
        typealias P = SoftBalloon.RestorationBernstein
        let aa = try a.map {try V($0)}, bb = try b.map {try V($0)}
        let u0 = try aa[0]-aa[1], v0 = try aa[2]-aa[1]
        let u1 = try bb[0]-bb[1], v1 = try bb[2]-bb[1]
        func dot(_ u: V,_ v: V) throws -> I {try u.x*v.x+u.y*v.y}
        let cross = try SoftBalloon.restorationOrientationPolynomial(
            a0:aa[1],b0:aa[0],c0:aa[2],a1:bb[1],b1:bb[0],c1:bb[2])
        let middleDot = try (dot(u0,v1)+dot(u1,v0))*I(0.5)
        let dotPolynomial = try P(c0:dot(u0,v0),c1:middleDot,c2:dot(u1,v1))
        var stack: [(P,P,Int)] = [(cross,dotPolynomial,0)], nodes = 0
        while let (c,d,depth) = stack.popLast() {
            nodes += 1
            guard nodes <= 1024 else {throw Failure.adjacent(vertex)}
            let cb=c.bounds,db=d.bounds
            if cb.lo>0 || cb.hi<0 || db.hi<0 {continue}
            guard depth<36 else {throw Failure.adjacent(vertex)}
            let cs=try c.split(),ds=try d.split()
            stack.append((cs.right,ds.right,depth+1))
            stack.append((cs.left,ds.left,depth+1))
        }
    }
}
#endif
