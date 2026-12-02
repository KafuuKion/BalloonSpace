import Foundation
import BalloonCore

/// Pure polygon cut preparation. This does not generate or recognize a neck or certify a mesh.
struct CustomShapeNeckCutGeometry: Equatable, Sendable {
    static let strategyRevision = "single-transverse-cap-rigid-reference-frame-v2-2026-10-01"
    static let maximumTotalLoopVertices = 4096
    enum Stage: String, Sendable { case cutPrepared }
    struct BoundaryProjection: Equatable, Sendable {
        let requestedPoint: Vector2
        let appliedPoint: Vector2
        let distanceMeters: Double
        /// All incident original edges if the projection is at a vertex.
        let originalEdgeIndices: [Int]
    }
    struct Intersection: Equatable, Sendable {
        let point: Vector2
        let originalEdgeIndex: Int
        let fractionAlongOriginalEdge: Double
    }
    struct Frame: Equatable, Sendable {
        let anchor: Vector2
        let outwardAxis: Vector2
        /// Reference-compatible local right: (-axis.y, axis.x).
        /// With inward = -outwardAxis, this is a proper rotation (determinant +1).
        let rightAxis: Vector2
        let cutCenter: Vector2
        let left: Intersection
        let right: Intersection
    }
    let input: CustomShapeGeometryInput
    let requestedSelection: CustomShapeGeometryInput.Selection
    let projection: BoundaryProjection
    let frame: Frame
    let cutDepthMeters: Double
    let boundaryToleranceMeters: Double
    /// Roundoff guard derived from Double precision and body size, not a snapping tolerance.
    let arithmeticGuardMeters: Double
    /// Closed implicitly, same winding as the original loop; last-to-first is the cut edge.
    let remainingOuter: [Vector2]
    let removedCap: [Vector2]
    let retainedOriginalVertexIndices: [Int]
    let removedOriginalVertexIndices: [Int]
    /// Original values, with no resampling, translation, deletion or winding change.
    let holes: [[Vector2]]
    var stage: Stage { .cutPrepared }

    enum PreparationError: Error, Equatable {
        case resourceLimit
        case inputDrift
        case needsRecognition(selection: CustomShapeGeometryInput.Selection)
        case invalidParameters
        case invalidTopology
        case baseOffOuterBoundary
        case ambiguousProjection
        case axisNotOutward
        case ambiguousCut
        case holeAffected
    }

    static func prepare(input: CustomShapeGeometryInput, cutDepthMeters depth: Double,
                        boundaryToleranceMeters tolerance: Double) throws -> Self {
        // A memberwise-initialized or subsequently reconstructed value is not trusted.
        let reparsed = try CustomShapeGeometryInput.prepare(id: input.id, sourceSVG: input.sourceSVG,
                                                           expectedSourceSHA256: input.sourceSHA256,
                                                           options: input.requestedOptions,
                                                           automaticAnchorPolicy: input.conversionRecipe.automaticAnchorPolicy)
        guard reparsed == input else { throw PreparationError.inputDrift }
        let request: CustomShapeGeometryInput.NozzleSuggestion
        switch input.selection {
        case .automaticStandard(let suggestion): request = suggestion
        case .nozzle(let selected): request = selected
        case .preserveSVGNeck: throw PreparationError.needsRecognition(selection: input.selection)
        }
        guard input.outer.count + input.holes.reduce(0, { $0 + $1.count }) <= maximumTotalLoopVertices else {
            throw PreparationError.resourceLimit
        }
        let outer = input.outer
        let width = outer.map(\.x).max()! - outer.map(\.x).min()!
        let height = outer.map(\.y).max()! - outer.map(\.y).min()!
        let scale = max(width, height)
        let eps = scale * Double.ulpOfOne * 128
        guard width.isFinite, height.isFinite, scale.isFinite, (scale * scale).isFinite, eps.isFinite, eps > 0 else {
            throw PreparationError.invalidTopology
        }
        let axis = request.direction
        let span = outer.map { $0.dot(axis) }.max()! - outer.map { $0.dot(axis) }.min()!
        // Explicit strategy bounds, not physical/neck dimensions or product defaults.
        guard depth.isFinite, tolerance.isFinite, depth > eps * 32, tolerance > 0,
              span.isFinite, depth < span, tolerance <= depth / 16, tolerance <= min(width, height) / 1024 else {
            throw PreparationError.invalidParameters
        }
        guard simple(outer, eps), input.holes.allSatisfy({ simple($0, eps) }) else {
            throw PreparationError.invalidTopology
        }
        for (i, hole) in input.holes.enumerated() {
            guard hole.allSatisfy({ strictInside($0, outer, eps) }), !loopsTouch(hole, outer, eps) else {
                throw PreparationError.invalidTopology
            }
            for other in input.holes.prefix(i) {
                guard !loopsTouch(hole, other, eps), !strictInside(hole[0], other, eps),
                      !strictInside(other[0], hole, eps) else { throw PreparationError.invalidTopology }
            }
        }
        var projections: [(point: Vector2, edge: Int, distance: Double)] = []
        for i in outer.indices {
            let a = outer[i], b = outer[(i + 1) % outer.count], v = b - a
            let t = min(1, max(0, (request.base - a).dot(v) / v.dot(v)))
            let point = a + v * t
            projections.append((point, i, distance(request.base, point)))
        }
        let closest = projections.min { $0.distance < $1.distance }!
        guard closest.distance <= tolerance else { throw PreparationError.baseOffOuterBoundary }
        // Accept an adjacent corner represented by the same point, never alternate nearby edges.
        let tied = projections.filter { abs($0.distance - closest.distance) <= eps }
        guard tied.allSatisfy({ distance($0.point, closest.point) <= eps }) else {
            throw PreparationError.ambiguousProjection
        }
        let anchor = closest.point
        let incident = projections.filter { distance($0.point, anchor) <= eps }.map(\.edge)
        let projection = BoundaryProjection(requestedPoint: request.base, appliedPoint: anchor,
                                            distanceMeters: closest.distance, originalEdgeIndices: incident)
        let winding = signedArea(outer) > 0 ? 1.0 : -1.0
        // Strictly outward relative to every edge incident at an exact corner. Reject tangency.
        for i in incident {
            let edge = outer[(i + 1) % outer.count] - outer[i]
            let normal = Vector2(x: edge.y * winding, y: -edge.x * winding) / hypot(edge.x, edge.y)
            guard axis.dot(normal) > Double.ulpOfOne * 128 else { throw PreparationError.axisNotOutward }
        }
        let probe = depth / 8
        guard strictInside(anchor - axis * probe, outer, eps),
              !insideOrBoundary(anchor + axis * probe, outer, eps),
              !input.holes.contains(where: { insideOrBoundary(anchor - axis * probe, $0, eps) }) else {
            throw PreparationError.axisNotOutward
        }
        let center = anchor - axis * depth
        let rightAxis = Vector2(x: -axis.y, y: axis.x)
        let signed = outer.map { ($0 - center).dot(axis) }
        // Vertex/edge tangencies are deliberately unsupported, rather than perturbing the cut.
        guard signed.allSatisfy({ abs($0) > eps }) else { throw PreparationError.ambiguousCut }
        var crossings: [Intersection] = []
        for i in outer.indices {
            let j = (i + 1) % outer.count
            if (signed[i] > 0) != (signed[j] > 0) {
                let t = signed[i] / (signed[i] - signed[j])
                crossings.append(Intersection(point: outer[i] + (outer[j] - outer[i]) * t,
                                              originalEdgeIndex: i, fractionAlongOriginalEdge: t))
            }
        }
        guard crossings.count == 2 else { throw PreparationError.ambiguousCut }
        let first = crossings[0], second = crossings[1]
        func arc(_ start: Intersection, _ end: Intersection) -> (points: [Vector2], indices: [Int]) {
            var points = [start.point], indices: [Int] = []
            var i = (start.originalEdgeIndex + 1) % outer.count
            while true {
                points.append(outer[i]); indices.append(i)
                if i == end.originalEdgeIndex { break }
                i = (i + 1) % outer.count
            }
            points.append(end.point)
            return (points, indices)
        }
        let a = arc(first, second), b = arc(second, first)
        let cap = signed[a.indices[0]] > 0 ? a : b
        let body = signed[a.indices[0]] > 0 ? b : a
        guard cap.indices.allSatisfy({ signed[$0] > eps }), body.indices.allSatisfy({ signed[$0] < -eps }),
              simple(cap.points, eps), simple(body.points, eps),
              boundaryDistance(anchor, cap.points) <= eps,
              strictInside((first.point + second.point) / 2, outer, eps),
              strictInside(center, outer, eps), distance(first.point, second.point) > eps * 32 else {
            throw PreparationError.ambiguousCut
        }
        let left = (first.point - center).dot(rightAxis) < (second.point - center).dot(rightAxis) ? first : second
        let right = left == first ? second : first
        guard (left.point - center).dot(rightAxis) < -eps,
              (right.point - center).dot(rightAxis) > eps else { throw PreparationError.ambiguousCut }
        for hole in input.holes {
            // Every hole vertex strictly on the retained side implies no hole edge crosses the cut.
            guard hole.allSatisfy({ ($0 - center).dot(axis) < -eps && strictInside($0, body.points, eps) }),
                  !loopsTouch(hole, body.points, eps) else { throw PreparationError.holeAffected }
        }
        return Self(input: input, requestedSelection: input.selection, projection: projection,
                    frame: Frame(anchor: anchor, outwardAxis: axis, rightAxis: rightAxis, cutCenter: center, left: left, right: right),
                    cutDepthMeters: depth, boundaryToleranceMeters: tolerance, arithmeticGuardMeters: eps,
                    remainingOuter: body.points, removedCap: cap.points,
                    retainedOriginalVertexIndices: body.indices, removedOriginalVertexIndices: cap.indices, holes: input.holes)
    }

    private static func distance(_ a: Vector2, _ b: Vector2) -> Double { hypot(a.x - b.x, a.y - b.y) }
    private static func cross(_ a: Vector2, _ b: Vector2) -> Double { a.x * b.y - a.y * b.x }
    private static func signedArea(_ p: [Vector2]) -> Double {
        p.indices.reduce(0) { $0 + cross(p[$1], p[($1 + 1) % p.count]) } / 2
    }
    private static func segmentDistance(_ p: Vector2, _ a: Vector2, _ b: Vector2) -> Double {
        let v = b - a, t = min(1, max(0, (p - a).dot(v) / v.dot(v)))
        return distance(p, a + v * t)
    }
    private static func boundaryDistance(_ p: Vector2, _ loop: [Vector2]) -> Double {
        loop.indices.map { segmentDistance(p, loop[$0], loop[($0 + 1) % loop.count]) }.min()!
    }
    private static func touches(_ a: Vector2, _ b: Vector2, _ c: Vector2, _ d: Vector2, _ eps: Double) -> Bool {
        if min(min(segmentDistance(a, c, d), segmentDistance(b, c, d)), min(segmentDistance(c, a, b), segmentDistance(d, a, b))) <= eps { return true }
        let ab = b - a, cd = d - c
        let ac = cross(ab, c - a), ad = cross(ab, d - a)
        let ca = cross(cd, a - c), cb = cross(cd, b - c)
        return (ac > 0) != (ad > 0) && (ca > 0) != (cb > 0)
    }
    private static func simple(_ p: [Vector2], _ eps: Double) -> Bool {
        guard p.count >= 3, p.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              signedArea(p).isFinite, abs(signedArea(p)) > eps * eps else { return false }
        for i in p.indices {
            let j = (i + 1) % p.count, k = (i + 2) % p.count
            let e = p[j] - p[i], next = p[k] - p[j]
            guard distance(p[i], p[j]) > eps else { return false }
            if abs(cross(e, next)) <= eps * (hypot(e.x, e.y) + hypot(next.x, next.y)), e.dot(next) < 0 { return false }
            for m in p.indices where m > i {
                let n = (m + 1) % p.count
                if m == j || n == i { continue }
                if touches(p[i], p[j], p[m], p[n], eps) { return false }
            }
        }
        return true
    }
    private static func loopsTouch(_ a: [Vector2], _ b: [Vector2], _ eps: Double) -> Bool {
        a.indices.contains { i in b.indices.contains { j in touches(a[i], a[(i + 1) % a.count], b[j], b[(j + 1) % b.count], eps) } }
    }
    private static func insideOrBoundary(_ p: Vector2, _ loop: [Vector2], _ eps: Double) -> Bool {
        boundaryDistance(p, loop) <= eps || strictInside(p, loop, eps)
    }
    private static func strictInside(_ p: Vector2, _ loop: [Vector2], _ eps: Double) -> Bool {
        guard boundaryDistance(p, loop) > eps else { return false }
        var inside = false
        for i in loop.indices {
            let a = loop[i], b = loop[(i + 1) % loop.count]
            if (a.y > p.y) != (b.y > p.y), p.x < a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y) { inside.toggle() }
        }
        return inside
    }
}
