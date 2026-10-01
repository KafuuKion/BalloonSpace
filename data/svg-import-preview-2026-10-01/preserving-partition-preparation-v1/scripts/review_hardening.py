from pathlib import Path
p=Path(__file__).resolve().parents[1]/'candidates/PreservingPartitioner.swift'
s=p.read_text()
s=s.replace('public let plan: RegionPlan','public let plan: RegionPlan')
s=s.replace('              options.widthSmoothingRadiusMeters.isFinite, options.widthSmoothingRadiusMeters >= 0,','              options.widthSmoothingRadiusMeters.isFinite, options.widthSmoothingRadiusMeters >= 0,\n              (options.geometryToleranceMeters * options.geometryToleranceMeters).isFinite,\n              options.geometryToleranceMeters * options.geometryToleranceMeters > 0,')
s=s.replace('        let n = outer.count\n        var order', '''        let n = outer.count
        // Bound fourth-degree predicates and accumulation before any geometric operation.
        let magnitude = old.reduce(0.0) { max($0, abs($1.x), abs($1.y)) }
        guard magnitude > 0, (magnitude * 64).isFinite, pow(magnitude * 64, 4).isFinite else {
            throw MeshKitError.partitionFailed("preserving coordinate arithmetic limit")
        }
        let perimeter = try validateBoundary(outer: outer, holes: holes, epsilon: options.geometryToleranceMeters)
        guard options.throatWindowMeters < perimeter / 2, options.widthSmoothingRadiusMeters < perimeter / 2 else {
            throw MeshKitError.partitionFailed("width window exceeds preserving circumference")
        }
        var order''')
s=s.replace('        let plan = try partitionRotated', '        let axis = outwardAxis / outwardAxis.length\n        let plan = try partitionRotated')
s=s.replace('excluded: excluded, axis: outwardAxis, options: options)', 'excluded: excluded, axis: axis, options: options)')
s=s.replace('        // 气嘴：基点在顶点n-1与0之间（重采样锚定），唇 = [n-1, 0]，结 = [n-2, 1]，角点 = [n-3, 2]', '        // Six actual semantic points have already been verified and cyclically rotated here.')
s=s.replace('if let c = Partitioner.inwardChord(positions, loops: loopTuples, index: i)', 'if let c = try inwardChord(positions, loops: loopTuples, index: i, epsilon: options.geometryToleranceMeters)')
s=s.replace('                feet[i] = (positions[i] + c.hit) * 0.5','                feet[i] = positions[i] * 0.5 + c.hit * 0.5')
s=s.replace('        for i in 0..<n where hitEdge[i] < 0 {', '        guard fallbackWidth.isFinite, fallbackWidth > 0 else { throw MeshKitError.partitionFailed("no finite preserving inward width") }\n        for i in 0..<n where hitEdge[i] < 0 {')
s=s.replace('                guard !visibilityExhausted, bestDistance.isFinite else { throw MeshKitError.partitionFailed("no visible hole bridge") }','                guard !visibilityExhausted else { throw MeshKitError.partitionFailed("preserving visibility check limit") }\n                guard bestDistance.isFinite else { throw MeshKitError.partitionFailed("no visible hole bridge") }')
s=s.replace('            if area <= 0 { throw MeshKitError.partitionFailed(', '            if !area.isFinite || area <= 0 { throw MeshKitError.partitionFailed(')
s=s.replace('for ch in chambers where PolygonMath.signedArea(of: positions, indices: ch.vertexIDs) <= 0 {', 'for ch in chambers where !PolygonMath.signedArea(of: positions, indices: ch.vertexIDs).isFinite || PolygonMath.signedArea(of: positions, indices: ch.vertexIDs) <= 0 {')
s=s.replace('        var hc = Vector2.zero\n        for k in 0..<hole.count { hc += positions[hole.start + k] }\n        hc *= 1.0 / Double(hole.count)\n        let sectors = options.sectorCount', '''        let sectors = options.sectorCount
        guard sectors <= n - 4, sectors <= hole.count else { throw MeshKitError.partitionFailed("preserving sector count exceeds available points") }
        var hc = Vector2.zero
        for k in 0..<hole.count { hc += positions[hole.start + k] / Double(hole.count) }
        guard hc.x.isFinite, hc.y.isFinite, pointInside(hc, indices: Array(hole.start..<(hole.start + hole.count)), positions: positions) else {
            throw MeshKitError.partitionFailed("preserving sector center is not inside driving hole")
        }''')
s=s.replace('        func sectorIndex(_ a: Double) -> Int {','        func sectorIndex(_ a: Double) throws -> Int {')
s=s.replace('            return min(Int(d / step), sectors - 1)','            let index = floor(d / step)\n            guard index.isFinite, index >= 0, index < Double(Int.max) else { throw MeshKitError.partitionFailed("nonfinite preserving sector index") }\n            return min(Int(index), sectors - 1)')
s=s.replace('let outerSectorOf = (0..<n).map { sectorIndex(angle(positions[$0])) }','let outerSectorOf = try (0..<n).map { try sectorIndex(angle(positions[$0])) }')
s=s.replace('holeBySector[sectorIndex(angle(positions[v]))].append(v)','holeBySector[try sectorIndex(angle(positions[v]))].append(v)')
s=s.replace('let nozzleSector = sectorIndex(nozzleAngle)','let nozzleSector = try sectorIndex(nozzleAngle)')
s=s.replace('p.x < a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y)', 'p.x < a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x)')
s=s.replace('PolygonMath.closestPoint(on: p, q, to: positions[other]).distance(to: positions[other])', 'segmentDistance(positions[other], p, q)')
s=s.replace('PolygonMath.closestPoint(on: p, q, to: r).distance(to: r)', 'segmentDistance(r, p, q)').replace('PolygonMath.closestPoint(on: p, q, to: s).distance(to: s)', 'segmentDistance(s, p, q)').replace('PolygonMath.closestPoint(on: r, s, to: p).distance(to: p)', 'segmentDistance(p, r, s)').replace('PolygonMath.closestPoint(on: r, s, to: q).distance(to: q)', 'segmentDistance(q, r, s)')
# Before copying helpers, note predicate check budget is a conservative cap, not a runtime estimate.
helpers=r'''
    private static func segmentDistance(_ p: Vector2, _ a: Vector2, _ b: Vector2) -> Double {
        let e = b - a, length = e.lengthSquared
        guard length.isFinite, length > 0 else { return p.distance(to: a) }
        let t = min(1, max(0, (p - a).dot(e) / length))
        return p.distance(to: a + e * t)
    }
    private static func segmentsTouch(_ a: Vector2, _ b: Vector2, _ c: Vector2, _ d: Vector2, epsilon: Double) -> Bool {
        let ab = b - a, cd = d - c
        let x = ab.cross(c - a), y = ab.cross(d - a), z = cd.cross(a - c), w = cd.cross(b - c)
        if ((x > 0 && y < 0) || (x < 0 && y > 0)) && ((z > 0 && w < 0) || (z < 0 && w > 0)) { return true }
        return min(segmentDistance(c, a, b), segmentDistance(d, a, b), segmentDistance(a, c, d), segmentDistance(b, c, d)) <= epsilon
    }
    /// Reject malformed public inputs before they can reach ray arithmetic or angular allocation.
    private static func validateBoundary(outer: [Vector2], holes: [[Vector2]], epsilon: Double) throws -> Double {
        let rings = [outer] + holes
        var outerPerimeter = 0.0
        for (ri, ring) in rings.enumerated() {
            let area = PolygonMath.signedArea(ring)
            guard area.isFinite, abs(area) > epsilon * epsilon else { throw MeshKitError.partitionFailed("degenerate preserving loop") }
            for i in ring.indices {
                let j = (i + 1) % ring.count, k = (i + 2) % ring.count
                let edge = ring[j] - ring[i], next = ring[k] - ring[j]
                guard edge.lengthSquared.isFinite, edge.length > epsilon else { throw MeshKitError.partitionFailed("short preserving boundary edge") }
                if ri == 0 { outerPerimeter += edge.length }
                if abs(edge.cross(next)) <= epsilon * (edge.length + next.length), edge.dot(next) < 0 { throw MeshKitError.partitionFailed("backtracking preserving boundary") }
                for m in ring.indices where m > i {
                    let nextM = (m + 1) % ring.count
                    if m == j || nextM == i { continue }
                    if segmentsTouch(ring[i], ring[j], ring[m], ring[nextM], epsilon: epsilon) { throw MeshKitError.partitionFailed("self touching preserving boundary") }
                }
            }
            for other in 0..<ri {
                for i in ring.indices { for j in rings[other].indices {
                    if segmentsTouch(ring[i], ring[(i + 1) % ring.count], rings[other][j], rings[other][(j + 1) % rings[other].count], epsilon: epsilon) { throw MeshKitError.partitionFailed("touching preserving loops") }
                } }
            }
        }
        let old = outer + holes.flatMap { $0 }, outerIDs = Array(outer.indices)
        var offset = outer.count, earlierHoles: [[Int]] = []
        for hole in holes {
            let ids = Array(offset..<(offset + hole.count))
            guard pointInside(hole[0], indices: outerIDs, positions: old) else { throw MeshKitError.partitionFailed("preserving hole outside outer boundary") }
            for earlier in earlierHoles {
                guard !pointInside(hole[0], indices: earlier, positions: old), !pointInside(old[earlier[0]], indices: ids, positions: old) else { throw MeshKitError.partitionFailed("nested preserving holes") }
            }
            earlierHoles.append(ids); offset += hole.count
        }
        guard outerPerimeter.isFinite, outerPerimeter > 0 else { throw MeshKitError.partitionFailed("nonfinite preserving perimeter") }
        return outerPerimeter
    }
    /// Average normalized incident tangents so source sampling density does not rotate the normal.
    /// All tolerances derive from the caller's meter tolerance; no resampling constants are reused.
    private static func inwardChord(_ pts: [Vector2], loops: [(start: Int, count: Int)], index i: Int,
                                    epsilon: Double) throws -> (width: Double, hit: Vector2, edge: Int)? {
        guard let li = loops.firstIndex(where: { i >= $0.start && i < $0.start + $0.count }) else { throw MeshKitError.partitionFailed("missing preserving ray loop") }
        let loop = loops[li], k = i - loop.start
        let before = pts[i] - pts[loop.start + (k - 1 + loop.count) % loop.count]
        let after = pts[loop.start + (k + 1) % loop.count] - pts[i]
        let tangent = before / before.length + after / after.length
        guard tangent.length.isFinite, tangent.length > epsilon / min(before.length, after.length) else { throw MeshKitError.partitionFailed("unstable preserving inward normal") }
        let direction = Vector2(x: -tangent.y, y: tangent.x) / tangent.length
        var best: (Double, Int)?
        for lp in loops {
            for edge in 0..<lp.count {
                let a = lp.start + edge, b = lp.start + (edge + 1) % lp.count
                if a == i || b == i { continue }
                if lp.start == loop.start {
                    let delta = (a - loop.start - k + loop.count) % loop.count
                    if delta <= 1 || delta >= loop.count - 2 { continue }
                }
                let e = pts[b] - pts[a], denominator = direction.cross(e)
                if abs(denominator) <= epsilon { continue }
                let displacement = pts[a] - pts[i]
                let t = displacement.cross(e) / denominator, u = displacement.cross(direction) / denominator
                guard t.isFinite, u.isFinite else { throw MeshKitError.partitionFailed("nonfinite preserving ray intersection") }
                let edgeTolerance = epsilon / e.length
                if t > epsilon && u >= -edgeTolerance && u <= 1 + edgeTolerance && (best == nil || t < best!.0) { best = (t, a) }
            }
        }
        guard let (width, edge) = best else { return nil }
        let hit = pts[i] + direction * width
        guard hit.x.isFinite, hit.y.isFinite else { throw MeshKitError.partitionFailed("nonfinite preserving ray hit") }
        return (width, hit, edge)
    }
'''
s=s[:-2]+helpers+'}\n'
p.write_text(s)
