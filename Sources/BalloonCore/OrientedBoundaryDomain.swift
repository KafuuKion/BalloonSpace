import Foundation

/// Pure 2D geometry for ONE inventory. Cycles never represent separate stocks,
/// volume laws, pressures, or constraint targets. No accepted family is admitted here.
public struct OrientedBoundaryDomain: Equatable, Sendable {
    // Active single-World 2D display scale. Set from the existing real display
    // mapping before birth; a local engineering approximation, not a user setting.
    static var numericalSurfaceContactTolerance:Double=0.00005

    public enum Role: Equatable, Sendable { case outer, hole }
    public struct Cycle: Equatable, Sendable {
        public let role: Role
        public let vertexIDs: [Int]
    }
    public struct Edge: Hashable, Sendable {
        public let a: Int
        public let b: Int
        public let cycle: Int
    }
    public struct Measure: Equatable, Sendable {
        public let area: Double
        /// Integral of position over signed area; NOT the centroid.
        public let firstMoment: Vector2
    }
    public struct Level: Equatable, Sendable {
        public let height: Double
        public let minimum: Double
        public let maximum: Double
        public let requestedArea: Double
        public let representedArea: Double
        public let capacityLimited: Bool
    }
    public struct EdgeLoad: Equatable, Sendable {
        public let edge: Edge
        public let atA: Vector2
        public let atB: Vector2
    }
    public enum Failure: Error, Equatable {
        case shortCycle, repeatedVertex, invalidIndex, nonfiniteInput
        case badTolerance, zeroEdge, wrongWinding, crossingOrTouching
        case holeOutsideOuter, nestedHoles, nonpositiveArea
        case invalidDirection, invalidWetArea, invalidIterations, invalidCoefficient
        case invalidTractionEdges, invalidAdjacency, nonfiniteResult
    }

    /// First actual validation conflict, retained at its existing predicate site.
    /// This bounded construction hint is neither admission nor a motion receipt.
    enum ValidationConflict: Error, Equatable, Sendable {
        case adjacent(previous: Int, current: Int, next: Int)
        case edges(Edge, Edge)

        var vertexIDs: [Int] {
            switch self {
            case let .adjacent(previous, current, next): return [previous, current, next]
            case let .edges(a, b): return [a.a, a.b, b.a, b.b]
            }
        }
        var failure: Failure { .crossingOrTouching }
    }

    /// Complete conflict union only; no hole/net-area or endpoint admission claim.
    struct CompleteValidationConflict: Error {
        let first: ValidationConflict
        let support: [Int]
        var failure: Failure { first.failure }
    }
    /// Detached values from the actual later zero-edge guard, not recovery support.
    struct ZeroEdgeObservation {
        let cycleIndex: Int
        let cycleEdgeIndex: Int
        let a: Int
        let b: Int
        let length: Double
        let tolerance: Double
    }
    /// An incomplete traversal never exposes even a partially collected support.
    struct IncompleteValidationConflict: Error {
        let first: ValidationConflict
        let reason: String
        let zeroEdgeObservation: ZeroEdgeObservation?
        var failure: Failure { first.failure }
    }

    private enum CollectionFailure: Error { case unsupported(String) }

    /// Invocation-local state, activated only after recording the original error.
    /// The concrete ledger is owned by the caller's transaction and never reset.
    private final class ConflictCollection {
        let budget: PhysicalConflictCollectionBudget
        let pointCount: Int
        let memberCount: Int
        let edgeCount: Int
        let cycleCount: Int
        private(set) var first: ValidationConflict?
        private var membership: [Bool] = []
        private var supportCount = 0

        init(budget: PhysicalConflictCollectionBudget, pointCount: Int,
             memberCount: Int, edgeCount: Int, cycleCount: Int) {
            self.budget = budget
            self.pointCount = pointCount
            self.memberCount = memberCount
            self.edgeCount = edgeCount
            self.cycleCount = cycleCount
        }

        var active: Bool { first != nil }
        func charge(_ category: PhysicalConflictCollectionBudget.Category, count: Int = 1) throws {
            if active { try budget.consume(count, category: category) }
        }

        func record(_ conflict: ValidationConflict) throws {
            if first == nil {
                first = conflict // Preserve first error even if preflight fails.
                try budget.consume(category: .metadata)
                // Owned physical loops cover every input point exactly once.
                // Sparse numerical/artificial domains are not collection inputs.
                guard pointCount >= 3, memberCount == pointCount,
                      edgeCount == memberCount, cycleCount > 0 else {
                    throw CollectionFailure.unsupported("physical_membership")
                }
                try budget.consume(memberCount, category: .supportInitialization)
                membership = Array(repeating: false, count: memberCount)
            }
            // No temporary ID array/hash table/sort: every insertion is charged,
            // including duplicate IDs from overlapping physical conflict events.
            switch conflict {
            case let .adjacent(previous, current, next):
                try insert(previous); try insert(current); try insert(next)
            case let .edges(a, b):
                try insert(a.a); try insert(a.b); try insert(b.a); try insert(b.b)
            }
        }

        private func insert(_ id: Int) throws {
            try budget.consume(category: .supportInsertion)
            guard membership.indices.contains(id) else {
                throw CollectionFailure.unsupported("support_index")
            }
            if !membership[id] { membership[id] = true; supportCount += 1 }
        }

        func completeSupport() throws -> [Int] {
            try budget.consume(category: .metadata)
            guard active, supportCount >= 3, supportCount <= memberCount else {
                throw CollectionFailure.unsupported("support_shape")
            }
            guard supportCount <= budget.remainingUnits else {
                throw CollectionFailure.unsupported("support_storage_capacity")
            }
            var result: [Int] = []
            result.reserveCapacity(supportCount)
            for id in membership.indices {
                try budget.consume(category: .supportVisit)
                if membership[id] {
                    try budget.consume(category: .supportAppend)
                    result.append(id)
                }
            }
            return result
        }
    }

    public let cycles: [Cycle]
    /// Unique membership only. NEVER use consecutive membership entries as edges.
    public let vertexIDs: [Int]
    public let edges: [Edge]

    public init(outer: [Int], holes: [[Int]] = []) throws {
        let all = [outer] + holes
        guard all.allSatisfy({ $0.count >= 3 }) else { throw Failure.shortCycle }
        let members = all.flatMap { $0 }
        guard members.allSatisfy({ $0 >= 0 }) else { throw Failure.invalidIndex }
        guard Set(members).count == members.count else { throw Failure.repeatedVertex }
        cycles = all.enumerated().map { Cycle(role: $0.offset == 0 ? .outer : .hole, vertexIDs: $0.element) }
        vertexIDs = members
        edges = all.enumerated().flatMap { ci, ids in
            ids.indices.map { Edge(a: ids[$0], b: ids[($0 + 1) % ids.count], cycle: ci) }
        }
    }

    /// Explicit admission/frame check. Does not repair, reorder, or reverse anything.
    /// Raw area/gradient operations intentionally remain usable to diagnose inversion.
    public func validate(in positions: [Vector2], lengthTolerance: Double = 1e-12,
                         areaTolerance: Double = 1e-18) throws {
        do {
            try validateReportingConflict(in: positions, lengthTolerance: lengthTolerance,
                                          areaTolerance: areaTolerance)
        } catch let conflict as ValidationConflict {
            throw conflict.failure
        }
    }

    /// The single validation implementation, with unchanged predicate/error order.
    /// Only adjacent backtracking and real edge conflicts carry a local witness.
    func validateReportingConflict(in positions: [Vector2], lengthTolerance: Double = 1e-12,
                                   areaTolerance: Double = 1e-18,
                                   collectionBudget: PhysicalConflictCollectionBudget? = nil,
                                   allowBoundaryContact: Bool = false,
                                   contactTolerance: Double = 0,
                                   allowSameCycleFolding: Bool = false,
                                   referenceCrossings: ((Int, Int) -> Void)? = nil) throws {
        let collection = collectionBudget.map {
            ConflictCollection(budget: $0, pointCount: positions.count,
                               memberCount: vertexIDs.count, edgeCount: edges.count,
                               cycleCount: cycles.count)
        }
        var zeroEdgeObservation: ZeroEdgeObservation?
        do {
        try check(positions)
        guard lengthTolerance.isFinite, lengthTolerance >= 0,
              areaTolerance.isFinite, areaTolerance >= 0 else { throw Failure.badTolerance }
        for (ci, cycle) in cycles.enumerated() {
            try collection?.charge(.metadata)
            try collection?.charge(.metadata, count: cycle.vertexIDs.count)
            let ps = cycle.vertexIDs.map { positions[$0] }
            try collection?.charge(.cycleMeasure, count: ps.count)
            try collection?.charge(.metadata) // measure's fixed finite-result check
            let a = try Self.measure(ps, origin: ps[0]).area
            try collection?.charge(.cycleWinding)
            guard (ci == 0 ? a > areaTolerance : a < -areaTolerance) else { throw Failure.wrongWinding }
            for k in ps.indices {
                try collection?.charge(.metadata)
                let previous = ps[(k + ps.count - 1) % ps.count]
                let p = ps[k], next = ps[(k + 1) % ps.count]
                try collection?.charge(.zeroEdge)
                let edgeLength = (next - p).length
                guard edgeLength > lengthTolerance else {
                    // Coincident neighboring samples at a compressed 2D contact
                    // are normalized by the existing drawing contour cleanup.
                    // Whole-cycle area/winding and meaningful crossings remain.
                    if allowBoundaryContact {continue}
                    if collection?.active == true {
                        zeroEdgeObservation = ZeroEdgeObservation(cycleIndex:ci,cycleEdgeIndex:k,
                            a:cycle.vertexIDs[k],b:cycle.vertexIDs[(k + 1) % ps.count],
                            length:edgeLength,tolerance:lengthTolerance)
                    }
                    throw Failure.zeroEdge
                }
                // Adjacent edges may be collinear forward, but must not backtrack.
                try collection?.charge(.adjacentNarrow)
                var conflict = Self.onSegment(next, previous, p, tolerance: lengthTolerance)
                if !conflict {
                    try collection?.charge(.adjacentNarrow)
                    conflict = Self.onSegment(previous, p, next, tolerance: lengthTolerance)
                }
                if conflict && !allowBoundaryContact {
                    let ids = cycle.vertexIDs
                    let event = ValidationConflict.adjacent(previous: ids[(k + ids.count - 1) % ids.count],
                                                            current: ids[k], next: ids[(k + 1) % ids.count])
                    if let collection { try collection.record(event) } else { throw event }
                }
            }
        }
        var firstReferenceCrossing: ValidationConflict?
        try forEachEndpointPair(in:positions,tolerance:lengthTolerance,collection:collection) {a,b in
            // The current owned 2D scalar solver permits a folded material ring.
            // Its local self-crossing is a response/appearance issue, not a reason
            // to stop the World at an arbitrary pixel residual. Cross-cycle
            // separation, containment, winding and finite measures remain checked.
            if allowSameCycleFolding && a.cycle == b.cycle {return}
            let pa=positions[a.a],pb=positions[a.b],pc=positions[b.a],pd=positions[b.b]
            let x=(pb-pa).cross(pc-pa),y=(pb-pa).cross(pd-pa),z=(pd-pc).cross(pa-pc),w=(pd-pc).cross(pb-pc)
            let proper=((x<0 && y>0)||(x>0 && y<0)) && ((z<0 && w>0)||(z>0 && w<0))
            var meaningfulCrossing=proper
            if allowBoundaryContact && proper && contactTolerance>0 {
                // A tiny residual pocket after normal/local projection is a
                // numerical surface contact, not a continuous-simplicity claim.
                let residual=min(pa.distance(to:PolygonMath.closestPoint(on:pc,pd,to:pa)),
                    pb.distance(to:PolygonMath.closestPoint(on:pc,pd,to:pb)),
                    pc.distance(to:PolygonMath.closestPoint(on:pa,pb,to:pc)),
                    pd.distance(to:PolygonMath.closestPoint(on:pa,pb,to:pd)))
                meaningfulCrossing=residual>contactTolerance
            }
            if (allowBoundaryContact ? meaningfulCrossing:Self.intersects(pa,pb,pc,pd,tolerance:lengthTolerance)) {
                let event = ValidationConflict.edges(a,b)
                if let collection { try collection.record(event) }
                else if let referenceCrossings {
                    // A single-cycle reference repair consumes these same
                    // crossings. Finish the sweep before reporting the first.
                    referenceCrossings(a.a, b.a)
                    if firstReferenceCrossing == nil { firstReferenceCrossing = event }
                } else { throw event }
            }
        }
        if let firstReferenceCrossing { throw firstReferenceCrossing }
        if let collection, let first = collection.first {
            // Completeness means all physical conflict predicates were visited.
            // The original failure remains; later admission gates are not claimed.
            throw CompleteValidationConflict(first: first, support: try collection.completeSupport())
        }
        let outer = cycles[0].vertexIDs.map { positions[$0] }
        for i in 1..<cycles.count {
            let p = positions[cycles[i].vertexIDs[0]]
            if allowBoundaryContact {
                // The numerical path needs one actual interior witness after
                // the complete cross-cycle check above. Consume locations lazily
                // rather than measuring every hole vertex for an existence test.
                // Each location keeps its original predicate and vertex order;
                // no pose/topology/material fact survives this invocation.
                if allowSameCycleFolding {
                    guard cycles[i].vertexIDs.contains(where:{
                        Self.location(positions[$0],in:outer,tolerance:max(lengthTolerance,contactTolerance))==1
                    }) else {throw Failure.holeOutsideOuter}
                } else {
                    var hasInterior = false
                    let holeTolerance = max(lengthTolerance, contactTolerance)
                    for vid in cycles[i].vertexIDs {
                        let loc = Self.location(positions[vid], in: outer, tolerance: holeTolerance)
                        guard loc >= 0 else { throw Failure.holeOutsideOuter }
                        if loc == 1 { hasInterior = true; break }
                    }
                    guard hasInterior else { throw Failure.holeOutsideOuter }
                }
            } else {
                guard Self.location(p, in: outer, tolerance: lengthTolerance) == 1 else { throw Failure.holeOutsideOuter }
            }
            for j in 1..<cycles.count where i != j {
                let other = cycles[j].vertexIDs.map { positions[$0] }
                if allowBoundaryContact {
                    var hasExterior = false
                    let holeTolerance = max(lengthTolerance, contactTolerance)
                    for vid in cycles[i].vertexIDs {
                        let loc = Self.location(positions[vid], in: other, tolerance: holeTolerance)
                        guard loc <= 0 else { throw Failure.nestedHoles }
                        if loc == -1 { hasExterior = true; break }
                    }
                    guard hasExterior else { throw Failure.nestedHoles }
                } else {
                    guard Self.location(p, in: other, tolerance: lengthTolerance) == -1 else { throw Failure.nestedHoles }
                }
            }
        }
        guard try signedMeasure(in: positions).area > areaTolerance else { throw Failure.nonpositiveArea }
        } catch let complete as CompleteValidationConflict {
            throw complete
        } catch {
            if let first = collection?.first {
                throw IncompleteValidationConflict(first: first, reason: String(describing: error),
                    zeroEdgeObservation:zeroEdgeObservation)
            }
            throw error
        }
    }

    /// Conservative discovery only. Nil means the original canonical exhaustive scan.
    /// Candidate limits are memory/work thresholds, never physical refusal budgets.
    private func endpointCandidates(in q: [Vector2], tolerance: Double,
                                    collection: ConflictCollection?) throws -> [(Int, Int)]? {
        if collection == nil { return uncollectedEndpointCandidates(in: q, tolerance: tolerance) }
        try collection?.charge(.metadata)
        let (scaled, overflow) = edges.count.multipliedReportingOverflow(by: 8)
        guard !overflow else { return nil }
        let capacity = max(256, scaled)
        if let collection, collection.active {
            // Bound declared temporary record capacities before extra allocation.
            // No diagnostic 512-point cap and no refund if discovery falls back.
            guard edges.count <= collection.budget.remainingUnits,
                  capacity <= collection.budget.remainingUnits else {
                throw CollectionFailure.unsupported("candidate_storage_capacity")
            }
        }
        struct Box { let index: Int; let lx: Double; let ux: Double; let ly: Double; let uy: Double }
        var boxes: [Box] = []; boxes.reserveCapacity(edges.count)
        for (index, e) in edges.enumerated() {
            try collection?.charge(.metadata)
            try collection?.charge(.boxBuild)
            let a = q[e.a], b = q[e.b]
            // Explicit arithmetic-extreme fallback. This is not an orientation tolerance.
            // Keep old predicates for ranges where subtraction/products can under/overflow.
            let magnitude = max(abs(a.x), abs(a.y), abs(b.x), abs(b.y), tolerance)
            let dx = abs(b.x-a.x), dy = abs(b.y-a.y)
            guard magnitude <= 1e100, magnitude == 0 || magnitude >= 1e-100,
                  dx == 0 || (dx >= 1e-100 && dx <= 1e100),
                  dy == 0 || (dy >= 1e-100 && dy <= 1e100) else { return nil }
            let lx = (min(a.x,b.x)-tolerance).nextDown, ux = (max(a.x,b.x)+tolerance).nextUp
            let ly = (min(a.y,b.y)-tolerance).nextDown, uy = (max(a.y,b.y)+tolerance).nextUp
            guard lx.isFinite,ux.isFinite,ly.isFinite,uy.isFinite,lx<=ux,ly<=uy else {return nil}
            boxes.append(Box(index:index,lx:lx,ux:ux,ly:ly,uy:uy))
        }
        try collection?.charge(.boxSortSetup, count: boxes.count)
        try boxes.sort {
            try collection?.charge(.boxSortComparator)
            return $0.lx == $1.lx ? $0.index < $1.index : $0.lx < $1.lx
        }
        var active: [Box] = [], pairs: [(Int,Int)] = [], comparisons = 0
        try collection?.charge(.metadata)
        if let collection, collection.active {
            // Sorting may have spent units since the box-allocation preflight.
            // Check again before reserving either extra temporary record buffer.
            guard edges.count <= collection.budget.remainingUnits,
                  capacity <= collection.budget.remainingUnits else {
                throw CollectionFailure.unsupported("sweep_storage_capacity")
            }
            active.reserveCapacity(edges.count)
            pairs.reserveCapacity(capacity)
        }
        let (workLimit, workOverflow) = capacity.multipliedReportingOverflow(by:8)
        guard !workOverflow else {return nil}
        for b in boxes {
            try collection?.charge(.metadata)
            if let collection, collection.active {
                // Explicit stable compaction: do not conceal a filter traversal.
                var destination = 0
                for source in active.indices {
                    try collection.charge(.activeExpiry)
                    if !(active[source].ux < b.lx) {
                        try collection.charge(.activeStorage)
                        active[destination] = active[source]
                        destination += 1
                    }
                }
                let removed = active.count - destination
                try collection.charge(.activeStorage, count: removed)
                active.removeLast(removed)
            } else {
                active.removeAll {$0.ux < b.lx}
            }
            for a in active {
                try collection?.charge(.activeOverlap)
                comparisons += 1
                if comparisons > workLimit {return nil}
                if a.uy < b.ly || b.uy < a.ly {continue}
                try collection?.charge(.metadata)
                let i = min(a.index,b.index), j = max(a.index,b.index)
                let e = edges[i], f = edges[j]
                try collection?.charge(.pairAdjacency)
                if e.cycle == f.cycle && (e.a == f.b || e.b == f.a) {continue}
                guard pairs.count < capacity else {return nil}
                try collection?.charge(.pairAppend)
                pairs.append((i,j))
            }
            try collection?.charge(.activeStorage)
            active.append(b)
        }
        try collection?.charge(.pairSortSetup, count: pairs.count)
        try pairs.sort {
            try collection?.charge(.pairSortComparator)
            return $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0
        }
        return pairs
    }

    /// `endpointCandidates` without a conflict collection (every endpoint validation and repair
    /// scan): the same boxes, the same sweep, the same fallbacks and the same sorted pairs, without
    /// the per-comparison budget closure. Boxes sort by (lx, edge index) and pairs by (i, j), both
    /// total orders, so the result does not depend on the sort used; the fallback conditions (more
    /// than `workLimit` overlap tests in total, more than `capacity` pairs) do not depend on the order
    /// of the active list either.
    ///
    /// The boxes, their sorted copy and the active list live in one temporary allocation. The
    /// boxes are sorted by merging their natural runs (an outline's x extents rise and fall in a
    /// few long runs; a falling run is reversed, which is exact because the order is total).
    private func uncollectedEndpointCandidates(in q: [Vector2], tolerance: Double) -> [(Int, Int)]? {
        let edgeCount = edges.count
        let (scaled, overflow) = edgeCount.multipliedReportingOverflow(by: 8)
        guard !overflow else { return nil }
        let capacity = max(256, scaled)
        let (workLimit, workOverflow) = capacity.multipliedReportingOverflow(by:8)
        guard !workOverflow else {return nil}
        guard edgeCount > 0 else { return [] }
        struct Box { let index: Int; let lx: Double; let ux: Double; let ly: Double; let uy: Double }
        @inline(__always) func before(_ a: Box, _ b: Box) -> Bool { a.lx == b.lx ? a.index < b.index : a.lx < b.lx }
        let edges = self.edges
        // Pairs are packed as i * edgeCount + j (i < j < edgeCount): sorting the packed keys is
        // the (i, j) lexicographic order.
        var keys: [Int] = []
        let found = withUnsafeTemporaryAllocation(of: Box.self, capacity: 3 * edgeCount) { storage -> Bool in
            let empty = Box(index: 0, lx: 0, ux: 0, ly: 0, uy: 0)
            storage.initialize(repeating: empty)
            defer { storage.deinitialize() }
            var src = UnsafeMutableBufferPointer(rebasing: storage[0..<edgeCount])
            var dst = UnsafeMutableBufferPointer(rebasing: storage[edgeCount..<(2 * edgeCount)])
            let active = UnsafeMutableBufferPointer(rebasing: storage[(2 * edgeCount)..<(3 * edgeCount)])
            for (index, e) in edges.enumerated() {
                let a = q[e.a], b = q[e.b]
                let magnitude = max(abs(a.x), abs(a.y), abs(b.x), abs(b.y), tolerance)
                let dx = abs(b.x-a.x), dy = abs(b.y-a.y)
                guard magnitude <= 1e100, magnitude == 0 || magnitude >= 1e-100,
                      dx == 0 || (dx >= 1e-100 && dx <= 1e100),
                      dy == 0 || (dy >= 1e-100 && dy <= 1e100) else { return false }
                let lx = (min(a.x,b.x)-tolerance).nextDown, ux = (max(a.x,b.x)+tolerance).nextUp
                let ly = (min(a.y,b.y)-tolerance).nextDown, uy = (max(a.y,b.y)+tolerance).nextUp
                guard lx.isFinite,ux.isFinite,ly.isFinite,uy.isFinite,lx<=ux,ly<=uy else {return false}
                src[index] = Box(index:index,lx:lx,ux:ux,ly:ly,uy:uy)
            }
            let n = edgeCount
            // Every maximal falling run becomes a rising one.
            var s = 0
            while s < n {
                var e = s + 1
                if e < n && before(src[e], src[s]) {
                    while e < n && before(src[e], src[e - 1]) { e += 1 }
                    var lo = s, hi = e - 1
                    while lo < hi { src.swapAt(lo, hi); lo += 1; hi -= 1 }
                } else {
                    while e < n && before(src[e - 1], src[e]) { e += 1 }
                }
                s = e
            }
            // Merge neighbouring rising runs, pass by pass, until one run is left.
            while true {
                var first = 1
                while first < n && before(src[first - 1], src[first]) { first += 1 }
                if first == n { break }
                s = 0
                while s < n {
                    var m = s + 1
                    while m < n && before(src[m - 1], src[m]) { m += 1 }
                    var e = m
                    if m < n {
                        e = m + 1
                        while e < n && before(src[e - 1], src[e]) { e += 1 }
                    }
                    var i = s, j = m, k = s
                    while i < m && j < e {
                        if before(src[j], src[i]) { dst[k] = src[j]; j += 1 } else { dst[k] = src[i]; i += 1 }
                        k += 1
                    }
                    while i < m { dst[k] = src[i]; i += 1; k += 1 }
                    while j < e { dst[k] = src[j]; j += 1; k += 1 }
                    s = e
                }
                swap(&src, &dst)
            }
            var activeCount = 0, comparisons = 0
            for b in src {
                var kept = 0
                for k in 0..<activeCount where !(active[k].ux < b.lx) {
                    active[kept] = active[k]; kept += 1
                }
                activeCount = kept
                for k in 0..<activeCount {
                    let a = active[k]
                    comparisons += 1
                    if comparisons > workLimit { return false }
                    if a.uy < b.ly || b.uy < a.ly {continue}
                    let i = min(a.index,b.index), j = max(a.index,b.index)
                    let e = edges[i], f = edges[j]
                    if e.cycle == f.cycle && (e.a == f.b || e.b == f.a) {continue}
                    guard keys.count < capacity else { return false }
                    keys.append(i * edgeCount + j)
                }
                active[activeCount] = b; activeCount += 1
            }
            return true
        }
        if !found { return nil }
        keys.sort()
        return keys.map { ($0 / edgeCount, $0 % edgeCount) }
    }

    /// Calls unchanged narrow predicates in original pair order on all retained candidates.
    private func forEachEndpointPair(in q: [Vector2], tolerance: Double,
                                     collection: ConflictCollection? = nil,
                                     _ body: (Edge,Edge) throws -> Void) throws {
        if let candidates = try endpointCandidates(in:q,tolerance:tolerance,collection:collection) {
            for (i,j) in candidates {
                try collection?.charge(.metadata)
                try collection?.charge(.pairNarrow)
                try body(edges[i],edges[j])
            }
        } else {
            for i in edges.indices {
                try collection?.charge(.fallbackVisit)
                for j in edges.indices {
                try collection?.charge(.fallbackVisit)
                if j <= i {continue}
                try collection?.charge(.metadata)
                let a=edges[i],b=edges[j]
                try collection?.charge(.pairAdjacency)
                if a.cycle==b.cycle && (a.a==b.b || a.b==b.a) {continue}
                try collection?.charge(.pairNarrow)
                try body(a,b)
            }}
        }
    }

    /// Crossing candidates for reference repair, in the boundary's original edge order.
    func referenceRepairCrossings(in positions: [Vector2], contactTolerance: Double) throws -> [(Int, Int)] {
        var pairs: [(Int, Int)] = []
        let boxPadding = 1e-12
        try forEachEndpointPair(in: positions, tolerance: boxPadding) { first, second in
            let a = positions[first.a], b = positions[first.b]
            let c = positions[second.a], d = positions[second.b]
            // Retain the repair bounds even when broad-phase discovery falls back.
            guard max(a.x, b.x) + boxPadding >= min(c.x, d.x),
                  max(c.x, d.x) + boxPadding >= min(a.x, b.x),
                  max(a.y, b.y) + boxPadding >= min(c.y, d.y),
                  max(c.y, d.y) + boxPadding >= min(a.y, b.y),
                  PolygonMath.segmentsIntersect(a, b, c, d) else { return }
            if first.cycle == second.cycle {
                let depth = min(a.distance(to: PolygonMath.closestPoint(on: c, d, to: a)),
                                b.distance(to: PolygonMath.closestPoint(on: c, d, to: b)),
                                c.distance(to: PolygonMath.closestPoint(on: a, b, to: c)),
                                d.distance(to: PolygonMath.closestPoint(on: a, b, to: d)))
                if depth <= contactTolerance { return }
            }
            pairs.append((first.a, second.a))
        }
        return pairs
    }

    public func signedMeasure(in positions: [Vector2]) throws -> Measure {
        try check(positions)
        let origin = positions[vertexIDs[0]]
        var area = 0.0, first = Vector2.zero
        for cycle in cycles {
            let value = try Self.measure(cycle.vertexIDs.map { positions[$0] }, origin: origin)
            area += value.area; first += value.firstMoment
        }
        return try Self.finite(Measure(area: area, firstMoment: first))
    }

    /// One gradient of the NET area, indexed by the original vertex IDs.
    /// Outer and hole derivatives retain their actual oriented-cycle signs.
    public func areaGradient(in positions: [Vector2]) throws -> [Vector2] {
        try check(positions)
        var result = Array(repeating: Vector2.zero, count: positions.count)
        for cycle in cycles {
            let ids = cycle.vertexIDs
            for k in ids.indices {
                let p = positions[ids[(k + ids.count - 1) % ids.count]]
                let n = positions[ids[(k + 1) % ids.count]]
                result[ids[k]] += Vector2(x: 0.5 * (n.y - p.y), y: -0.5 * (n.x - p.x))
            }
        }
        guard result.allSatisfy(Self.isFinite) else { throw Failure.nonfiniteResult }
        return result
    }

    /// Signed half-plane measure, height = -position.dot(down), wet at height <= level.
    /// A concave clip may encode disconnected pieces with canceling waterline bridges.
    /// This is a moment calculation, NOT a polygon/mesh suitable for publication.
    public func wetMeasure(in positions: [Vector2], down: Vector2, level: Double) throws -> Measure {
        try check(positions); try Self.checkDirection(down)
        guard level.isFinite else { throw Failure.nonfiniteInput }
        let origin = positions[vertexIDs[0]]
        var area = 0.0, first = Vector2.zero
        for cycle in cycles {
            let ps = cycle.vertexIDs.map { positions[$0] }
            var clipped: [Vector2] = []
            for k in ps.indices {
                let a = ps[k], b = ps[(k + 1) % ps.count]
                let da = level + a.dot(down), db = level + b.dot(down)
                guard da.isFinite, db.isFinite else { throw Failure.nonfiniteResult }
                if da >= 0 { clipped.append(a) }
                if (da >= 0) != (db >= 0) { clipped.append(a + (b - a) * (da / (da - db))) }
            }
            // Localize to the surviving clip, not a distant dry domain vertex.
            // This preserves tiny near-dry signed slivers without cancellation.
            let value = try Self.measure(clipped, origin: clipped.first ?? origin)
            area += value.area; first += value.firstMoment
        }
        return try Self.finite(Measure(area: area, firstMoment: first))
    }

    /// ONE level for ONE prescribed wet area. The scalar volume/depth closure stays
    /// with the caller. Overcapacity is reported, never fixed by changing inventory.
    /// Validates the current geometry before using monotone bisection.
    public func level(in positions: [Vector2], down: Vector2, wetArea: Double,
                      iterations: Int = 28) throws -> Level {
        try validate(in: positions); try Self.checkDirection(down)
        guard wetArea.isFinite, wetArea >= 0 else { throw Failure.invalidWetArea }
        guard (1...128).contains(iterations) else { throw Failure.invalidIterations }
        let heights = vertexIDs.map { -positions[$0].dot(down) }
        guard heights.allSatisfy({ $0.isFinite }) else { throw Failure.nonfiniteResult }
        let low = heights.min()!, high = heights.max()!
        let capacity = try signedMeasure(in: positions).area
        var lo = low, hi = high
        if wetArea == 0 { hi = low }
        else if wetArea >= capacity { lo = high }
        else {
            for _ in 0..<iterations {
                let mid = lo + (hi - lo) * 0.5
                if try wetMeasure(in: positions, down: down, level: mid).area < wetArea { lo = mid } else { hi = mid }
            }
        }
        let height = lo + (hi - lo) * 0.5
        let represented = try wetMeasure(in: positions, down: down, level: height).area
        return Level(height: height, minimum: low, maximum: high, requestedArea: wetArea,
                     representedArea: represented, capacityLimited: wetArea > capacity)
    }

    /// Validates current geometry; strict interior excludes all boundaries and holes.
    public func containsInterior(_ point: Vector2, in positions: [Vector2], tolerance: Double = 1e-12) throws -> Bool {
        try validate(in: positions)
        guard Self.isFinite(point) else { throw Failure.nonfiniteInput }
        guard tolerance.isFinite, tolerance >= 0 else { throw Failure.badTolerance }
        guard Self.location(point, in: cycles[0].vertexIDs.map { positions[$0] }, tolerance: tolerance) == 1 else { return false }
        for cycle in cycles.dropFirst() {
            if Self.location(point, in: cycle.vertexIDs.map { positions[$0] }, tolerance: tolerance) != -1 { return false }
        }
        return true
    }

    /// Membrane ownership only: omit artificial root caps by requiring the exact
    /// existing contour successor. Does not invent a seam, bridge, or contact edge.
    public func membraneEdges(nextVertex: [Int]) throws -> [Edge] {
        guard vertexIDs.allSatisfy({ $0 < nextVertex.count }),
              nextVertex.allSatisfy({ $0 >= 0 && $0 < nextVertex.count }),
              Set(nextVertex).count == nextVertex.count,
              nextVertex.indices.allSatisfy({ nextVertex[$0] != $0 && nextVertex[nextVertex[$0]] != $0 })
        else { throw Failure.invalidAdjacency }
        return edges.filter { nextVertex[$0.a] == $0.b }
    }

    /// Validates current geometry. Selection must be unique real DOMAIN boundary edges.
    /// Pass `edges` for closed-body traction, including the existing root cap.
    /// Pass `membraneEdges` only when deliberately accounting for omitted cap load.
    /// pressurePerDepth = rho * |gravity| * caller-owned meanDepth; no extra gravity.
    public func hydrostaticLoads(in positions: [Vector2], down: Vector2, level: Double,
                                 pressurePerDepth: Double, tractionEdges: [Edge]) throws -> [EdgeLoad] {
        try validate(in: positions); try Self.checkDirection(down)
        guard level.isFinite else { throw Failure.nonfiniteInput }
        guard pressurePerDepth.isFinite, pressurePerDepth >= 0 else { throw Failure.invalidCoefficient }
        guard Set(tractionEdges).count == tractionEdges.count,
              Set(tractionEdges).isSubset(of: Set(edges)) else { throw Failure.invalidTractionEdges }
        var loads: [EdgeLoad] = []
        for edge in tractionEdges {
            let a = positions[edge.a], b = positions[edge.b], e = b - a
            let len = e.length
            guard len.isFinite, len > 0 else { throw Failure.zeroEdge }
            let qa = level + a.dot(down), qb = level + b.dot(down)
            guard qa.isFinite, qb.isFinite else { throw Failure.nonfiniteResult }
            let da = max(qa, 0), db = max(qb, 0)
            var force = Vector2.zero, wa = 0.5
            let normalTimesLength = Vector2(x: e.y, y: -e.x)
            if da > 0 && db > 0 {
                force = normalTimesLength * (pressurePerDepth * 0.5 * (da + db))
                wa = (2 * da + db) / (3 * (da + db))
            } else if da > 0 {
                let fraction = da / (da - qb)
                force = normalTimesLength * (pressurePerDepth * 0.5 * da * fraction)
                wa = 1 - fraction / 3
            } else if db > 0 {
                let fraction = db / (db - qa)
                force = normalTimesLength * (pressurePerDepth * 0.5 * db * fraction)
                wa = fraction / 3
            }
            let atA = force * wa, atB = force * (1 - wa)
            guard Self.isFinite(atA), Self.isFinite(atB) else { throw Failure.nonfiniteResult }
            loads.append(EdgeLoad(edge: edge, atA: atA, atB: atB))
        }
        return loads
    }

    private func check(_ positions: [Vector2]) throws {
        guard vertexIDs.allSatisfy({ $0 < positions.count }) else { throw Failure.invalidIndex }
        guard vertexIDs.allSatisfy({ Self.isFinite(positions[$0]) }) else { throw Failure.nonfiniteInput }
    }
    private static func checkDirection(_ down: Vector2) throws {
        guard isFinite(down), abs(down.lengthSquared - 1) <= 1e-10 else { throw Failure.invalidDirection }
    }
    private static func isFinite(_ p: Vector2) -> Bool { p.x.isFinite && p.y.isFinite }
    private static func finite(_ value: Measure) throws -> Measure {
        guard value.area.isFinite, isFinite(value.firstMoment) else { throw Failure.nonfiniteResult }
        return value
    }
    private static func measure(_ points: [Vector2], origin: Vector2) throws -> Measure {
        guard points.count >= 3 else { return Measure(area: 0, firstMoment: .zero) }
        var area = 0.0, localFirst = Vector2.zero
        for k in points.indices {
            let a = points[k] - origin, b = points[(k + 1) % points.count] - origin
            let c = a.cross(b)
            area += c * 0.5; localFirst += (a + b) * (c / 6)
        }
        return try finite(Measure(area: area, firstMoment: localFirst + origin * area))
    }
    private static func onSegment(_ p: Vector2, _ a: Vector2, _ b: Vector2, tolerance: Double) -> Bool {
        guard p.x >= min(a.x, b.x) - tolerance && p.x <= max(a.x, b.x) + tolerance &&
              p.y >= min(a.y, b.y) - tolerance && p.y <= max(a.y, b.y) + tolerance else { return false }
        let edge = b - a
        let len = edge.length
        if len == 0 { return (p - a).length <= tolerance }
        return abs(edge.cross(p - a)) <= tolerance * len
    }
    private static func intersects(_ a: Vector2, _ b: Vector2, _ c: Vector2, _ d: Vector2, tolerance: Double) -> Bool {
        if onSegment(a, c, d, tolerance: tolerance) || onSegment(b, c, d, tolerance: tolerance) ||
           onSegment(c, a, b, tolerance: tolerance) || onSegment(d, a, b, tolerance: tolerance) { return true }
        let ab = b - a, cd = d - c
        let c1 = ab.cross(c - a), c2 = ab.cross(d - a), c3 = cd.cross(a - c), c4 = cd.cross(b - c)
        return ((c1 < 0 && c2 > 0) || (c1 > 0 && c2 < 0)) &&
               ((c3 < 0 && c4 > 0) || (c3 > 0 && c4 < 0))
    }
    /// -1 outside, 0 boundary, +1 inside.
    private static func location(_ p: Vector2, in polygon: [Vector2], tolerance: Double) -> Int {
        var inside = false
        for k in polygon.indices {
            let a = polygon[k], b = polygon[(k + 1) % polygon.count]
            if onSegment(p, a, b, tolerance: tolerance) { return 0 }
            if (a.y > p.y) != (b.y > p.y) {
                let x = a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x)
                if p.x < x { inside.toggle() }
            }
        }
        return inside ? 1 : -1
    }
}
extension OrientedBoundaryDomain {
    /// Construction feedback only, using the unchanged final-domain predicates.
    /// No winding/contact/motion admission is implied by an empty conflict set.
    func constructionSimplicityConflicts(in q: [Vector2], lengthTolerance: Double)
        throws -> (vertices: [Int], predicateChecks: Int) {
        try check(q)
        guard lengthTolerance.isFinite, lengthTolerance >= 0 else { throw Failure.badTolerance }
        var affected = [Bool](repeating: false, count: q.count)
        var checks = 0
        for cycle in cycles {
            let ids = cycle.vertexIDs
            for k in ids.indices {
                let previous = ids[(k + ids.count - 1) % ids.count]
                let current = ids[k], next = ids[(k + 1) % ids.count]
                checks += 1
                var bad = Self.onSegment(q[next], q[previous], q[current], tolerance: lengthTolerance)
                if !bad {
                    checks += 1
                    bad = Self.onSegment(q[previous], q[current], q[next], tolerance: lengthTolerance)
                }
                if bad { affected[previous] = true; affected[current] = true; affected[next] = true }
            }
        }
        try forEachEndpointPair(in:q,tolerance:lengthTolerance) {a,b in
            checks += 1
            if Self.intersects(q[a.a],q[a.b],q[b.a],q[b.b],tolerance:lengthTolerance) {
                affected[a.a]=true;affected[a.b]=true;affected[b.a]=true;affected[b.b]=true
            }
        }
        return (affected.indices.filter { affected[$0] }, checks)
    }
}
