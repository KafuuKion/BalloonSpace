#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
#if BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT
import Foundation

/// Pure 2D geometry for ONE inventory. Cycles never represent separate stocks,
/// volume laws, pressures, or constraint targets. No accepted family is admitted here.
public struct OrientedBoundaryDomain: Equatable, Sendable {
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
        try check(positions)
        guard lengthTolerance.isFinite, lengthTolerance >= 0,
              areaTolerance.isFinite, areaTolerance >= 0 else { throw Failure.badTolerance }
        for (ci, cycle) in cycles.enumerated() {
            let ps = cycle.vertexIDs.map { positions[$0] }
            let a = try Self.measure(ps, origin: ps[0]).area
            guard (ci == 0 ? a > areaTolerance : a < -areaTolerance) else { throw Failure.wrongWinding }
            for k in ps.indices {
                let previous = ps[(k + ps.count - 1) % ps.count]
                let p = ps[k], next = ps[(k + 1) % ps.count]
                guard (next - p).length > lengthTolerance else { throw Failure.zeroEdge }
                // Adjacent edges may be collinear forward, but must not backtrack.
                if Self.onSegment(next, previous, p, tolerance: lengthTolerance) ||
                   Self.onSegment(previous, p, next, tolerance: lengthTolerance) {
                    throw Failure.crossingOrTouching
                }
            }
        }
        for i in edges.indices {
            for j in edges.indices where j > i {
                let a = edges[i], b = edges[j]
                if a.cycle == b.cycle && (a.a == b.b || a.b == b.a) { continue }
                if Self.intersects(positions[a.a], positions[a.b], positions[b.a], positions[b.b],
                                   tolerance: lengthTolerance) { throw Failure.crossingOrTouching }
            }
        }
        let outer = cycles[0].vertexIDs.map { positions[$0] }
        for i in 1..<cycles.count {
            let p = positions[cycles[i].vertexIDs[0]]
            guard Self.location(p, in: outer, tolerance: lengthTolerance) == 1 else { throw Failure.holeOutsideOuter }
            for j in 1..<cycles.count where i != j {
                let other = cycles[j].vertexIDs.map { positions[$0] }
                guard Self.location(p, in: other, tolerance: lengthTolerance) == -1 else { throw Failure.nestedHoles }
            }
        }
        guard try signedMeasure(in: positions).area > areaTolerance else { throw Failure.nonpositiveArea }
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
        let edge = b - a
        if edge.length == 0 { return (p - a).length <= tolerance }
        return abs(edge.cross(p - a)) <= tolerance * edge.length &&
            p.x >= min(a.x, b.x) - tolerance && p.x <= max(a.x, b.x) + tolerance &&
            p.y >= min(a.y, b.y) - tolerance && p.y <= max(a.y, b.y) + tolerance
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
#endif
#endif
