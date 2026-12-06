import Foundation
import simd
/// Match the existing owned renderer's gradient-coherence normal for the
/// unsubdivided reference mesh. Only normals change; positions, UVs, distances
/// and the physical boundary retain the accepted snapshot values.
func p2ApplyCoherentReferenceNormals(to vertices: inout [BalloonMeshBuffers.Vertex],
                                              triangles: [[Int]], boundary: [SIMD2<Float>],
                                              loopSizes: [Int]) {
    let positions = vertices.map { Vector2(x: Double($0.position.x), y: Double($0.position.y)) }
    // Material boundaryDistance remains untouched for opacity/UV mapping.
    // The lighting direction must follow this frame's actual surface, rather
    // than an authored distance field carried through a folded reference grid.
    let distance = p2CurrentReferenceDistances(positions: positions, boundary: boundary, loopSizes: loopSizes)
    p2ApplyCoherentNormals(to: &vertices, positions: positions, triangles: triangles, distance: distance)
}

func p2ApplyCoherentNormals(to vertices: inout [BalloonMeshBuffers.Vertex], positions: [Vector2],
                                      triangles: [[Int]], distance: [Double]) {
    var sum = [Vector2](repeating: .zero, count: positions.count)
    var magnitude = [Double](repeating: 0, count: positions.count)
    for t in triangles {
        let a = t[0], b = t[1], c = t[2]
        let e1 = positions[b] - positions[a], e2 = positions[c] - positions[a]
        let det = e1.cross(e2)
        guard abs(det) >= 1e-12 else { continue }
        let d1 = distance[b] - distance[a]
        let d2 = distance[c] - distance[a]
        let weight = abs(det) * 0.5
        let contribution = Vector2(x: (d1 * e2.y - d2 * e1.y) / det * weight,
                                   y: (d2 * e1.x - d1 * e2.x) / det * weight)
        for i in t { sum[i] += contribution; magnitude[i] += contribution.length }
    }
    for i in vertices.indices {
        vertices[i].inPlaneNormal = magnitude[i] > 0
            ? SIMD2(Float(-sum[i].x / magnitude[i]), Float(-sum[i].y / magnitude[i]))
            : .zero
    }
}

/// Signed distance to the current ordered material loops, for reference
/// lighting only. Boundary slots stay exactly zero; all other attributes and
/// the World geometry retain their existing values. Winding includes holes.
func p2CurrentReferenceDistances(positions: [Vector2], boundary: [SIMD2<Float>],
                                           loopSizes: [Int]) -> [Double] {
    let points = boundary.map { Vector2(x: Double($0.x), y: Double($0.y)) }
    var edges: [(a: Vector2, e: Vector2, lengthSquared: Double)] = []
    edges.reserveCapacity(points.count)
    var start = 0
    for count in loopSizes {
        for j in 0..<count {
            let a = points[start + j], b = points[start + (j + 1) % count]
            let e = b - a
            edges.append((a, e, e.x * e.x + e.y * e.y))
        }
        start += count
    }
    var distances = [Double](repeating: 0, count: positions.count)
    // Same values as the all-edge loop below, without testing every edge for every vertex.
    if let index = P2ReferenceEdgeIndex(edges: edges, positions: positions, from: points.count) {
        index.signedDistances(positions, from: points.count, into: &distances)
        return distances
    }
    for i in points.count..<positions.count {
        let p = positions[i]
        var minimumSquared = Double.infinity, winding = 0
        for edge in edges {
            let delta = p - edge.a
            let t = edge.lengthSquared > 0
                ? min(1, max(0, (delta.x * edge.e.x + delta.y * edge.e.y) / edge.lengthSquared)) : 0
            let residual = delta - edge.e * t
            minimumSquared = min(minimumSquared, residual.x * residual.x + residual.y * residual.y)
            let bY = edge.a.y + edge.e.y, side = edge.e.cross(delta)
            if edge.a.y <= p.y && bY > p.y && side > 0 { winding += 1 }
            if edge.a.y > p.y && bY <= p.y && side < 0 { winding -= 1 }
        }
        distances[i] = minimumSquared.squareRoot() * (winding == 0 ? -1 : 1)
    }
    return distances
}

/// Exact acceleration of the all-edge signed distance in `r141CurrentReferenceDistances`
/// (render main thread, every balloon, every frame). Per edge it evaluates the same
/// IEEE operations in the same order as the all-edge loop, so each tested value is
/// bit-identical. Only edges that cannot change the result are not tested:
/// - Winding: an edge contributes only if `min(a.y, bY) <= p.y < max(a.y, bY)`. Edges are
///   registered in every y bucket their span touches (monotone bucket index), so the
///   query bucket holds every contributing edge. The integer sum is order-free.
/// - Distance: vertices are grouped in small grid cells. For each cell, the exact nearest
///   edge of one vertex `q` (bounding-volume tree over runs of consecutive edges) bounds
///   every cell vertex `p`: its nearest distance is at most `d(q) + |p - q|`. Only edges whose
///   box comes within that reach of the cell box (plus margins) are candidates, and each
///   vertex tests a candidate only if its own box is within `sqrt(best) + margin`.
///   Boxes are grown by `margin`, about 1e5 times the rounding error of one edge
///   evaluation, so every skipped edge would evaluate above the final minimum; `min` over
///   the tested edges is the same Double as over all edges (order-free: no NaN, no -0).
/// `init` returns nil (the caller keeps the all-edge loop) for small or non-finite input.
struct P2ReferenceEdgeIndex {
    private struct Edge { var ax, ay, ex, ey, lengthSquared, by: Double }
    private struct Node { var minX, minY, maxX, maxY: Double; var left, right, low, high: Int }
    private let edges: [Edge]
    /// Per-edge box grown by `margin`: (minX, minY, maxX, maxY). SIMD4 rather than a struct of
    /// four Doubles: the per-vertex candidate scan reads one box per candidate.
    private let boxes: [SIMD4<Double>]
    private let nodes: [Node]
    // y buckets for the winding test (CSR layout).
    private let bucketLow: Double, bucketHigh: Double, bucketScale: Double, bucketCount: Int
    private let bucketStart: [Int], bucketEdges: [Int]
    private let margin: Double
    private static let leafSize = 12
    /// Target number of vertices per grid cell.
    private static let verticesPerCell = 12.0

    init?(edges source: [(a: Vector2, e: Vector2, lengthSquared: Double)], positions: [Vector2], from first: Int) {
        let count = source.count
        guard count >= 32, first < positions.count else { return nil }
        var edges = [Edge]()
        edges.reserveCapacity(count)
        var largest = 1.0, finite = true
        for edge in source {
            let bY = edge.a.y + edge.e.y, bX = edge.a.x + edge.e.x
            edges.append(Edge(ax: edge.a.x, ay: edge.a.y, ex: edge.e.x, ey: edge.e.y,
                              lengthSquared: edge.lengthSquared, by: bY))
            if !(edge.a.x.isFinite && edge.a.y.isFinite && edge.e.x.isFinite && edge.e.y.isFinite
                 && edge.lengthSquared.isFinite && bX.isFinite && bY.isFinite) { finite = false }
            largest = max(largest, abs(edge.a.x), abs(edge.a.y), abs(edge.e.x), abs(edge.e.y), abs(bX), abs(bY))
        }
        for i in first..<positions.count {
            let p = positions[i]
            if !p.x.isFinite || !p.y.isFinite { finite = false }
            largest = max(largest, abs(p.x), abs(p.y))
        }
        guard finite, largest < 1e12 else { return nil }
        self.edges = edges
        let margin = 1e-9 * largest
        self.margin = margin
        boxes = edges.map { edge in
            let bX = edge.ax + edge.ex
            return SIMD4(min(edge.ax, bX) - margin, min(edge.ay, edge.by) - margin,
                         max(edge.ax, bX) + margin, max(edge.ay, edge.by) + margin)
        }

        // Winding buckets over the edges' y spans.
        var low = Double.infinity, high = -Double.infinity
        for edge in edges { low = min(low, edge.ay, edge.by); high = max(high, edge.ay, edge.by) }
        let buckets = max(8, min(256, count / 4))
        let scale = high > low ? Double(buckets) / (high - low) : 0
        bucketLow = low; bucketHigh = high; bucketCount = buckets; bucketScale = scale
        func bucket(_ y: Double) -> Int {
            min(buckets - 1, max(0, Int(((y - low) * scale).rounded(.down))))
        }
        var start = [Int](repeating: 0, count: buckets + 1)
        if scale > 0 {
            for edge in edges where edge.ay != edge.by {
                for b in bucket(min(edge.ay, edge.by))...bucket(max(edge.ay, edge.by)) { start[b + 1] += 1 }
            }
        }
        for b in 0..<buckets { start[b + 1] += start[b] }
        var fill = start, flat = [Int](repeating: 0, count: start[buckets])
        if scale > 0 {
            for (k, edge) in edges.enumerated() where edge.ay != edge.by {
                for b in bucket(min(edge.ay, edge.by))...bucket(max(edge.ay, edge.by)) { flat[fill[b]] = k; fill[b] += 1 }
            }
        }
        bucketStart = start; bucketEdges = flat

        // Tree over consecutive boundary edges (each loop is a connected chain).
        var nodes = [Node]()
        nodes.reserveCapacity(2 * (count / Self.leafSize + 1))
        @discardableResult
        func build(_ lo: Int, _ hi: Int) -> Int {
            var x0 = Double.infinity, y0 = Double.infinity, x1 = -Double.infinity, y1 = -Double.infinity
            for k in lo..<hi {
                let edge = edges[k], bX = edge.ax + edge.ex
                x0 = min(x0, edge.ax, bX); x1 = max(x1, edge.ax, bX)
                y0 = min(y0, edge.ay, edge.by); y1 = max(y1, edge.ay, edge.by)
            }
            let node = nodes.count
            nodes.append(Node(minX: x0 - margin, minY: y0 - margin, maxX: x1 + margin, maxY: y1 + margin,
                              left: -1, right: -1, low: lo, high: hi))
            if hi - lo > Self.leafSize {
                let mid = (lo + hi) / 2
                let l = build(lo, mid), r = build(mid, hi)
                nodes[node].left = l; nodes[node].right = r
            }
            return node
        }
        build(0, count)
        self.nodes = nodes
    }

    /// Writes the all-edge loop's `minimumSquared.squareRoot() * (winding == 0 ? -1 : 1)`
    /// for `positions[first...]`.
    func signedDistances(_ positions: [Vector2], from first: Int, into distances: inout [Double]) {
        let count = positions.count - first
        // Grid cells over the queried vertices (counting sort; serpentine cell order keeps
        // consecutive cells adjacent, so the previous cell's nearest edge is a good seed).
        var x0 = Double.infinity, y0 = Double.infinity, x1 = -Double.infinity, y1 = -Double.infinity
        for i in first..<positions.count {
            let p = positions[i]
            x0 = min(x0, p.x); x1 = max(x1, p.x); y0 = min(y0, p.y); y1 = max(y1, p.y)
        }
        let width = max(x1 - x0, 1e-12), height = max(y1 - y0, 1e-12)
        let side = max((width * height * Self.verticesPerCell / Double(count)).squareRoot(), 1e-12)
        let gx = max(1, min(256, Int((width / side).rounded(.up))))
        let gy = max(1, min(256, Int((height / side).rounded(.up))))
        let sx = Double(gx) / width, sy = Double(gy) / height
        var cellOf = [Int](repeating: 0, count: count)
        var cellStart = [Int](repeating: 0, count: gx * gy + 1)
        for k in 0..<count {
            let p = positions[first + k]
            let cx = min(gx - 1, max(0, Int((p.x - x0) * sx))), cy = min(gy - 1, max(0, Int((p.y - y0) * sy)))
            let cell = cy * gx + (cy & 1 == 0 ? cx : gx - 1 - cx)
            cellOf[k] = cell; cellStart[cell + 1] += 1
        }
        for c in 0..<(gx * gy) { cellStart[c + 1] += cellStart[c] }
        var fill = cellStart, order = [Int](repeating: 0, count: count)
        for k in 0..<count { order[fill[cellOf[k]]] = first + k; fill[cellOf[k]] += 1 }
        var stackStore = [Int](repeating: 0, count: nodes.count + 1)
        var candidateStore = [Int](repeating: 0, count: edges.count)
        let margin = self.margin
        edges.withUnsafeBufferPointer { edges in
        boxes.withUnsafeBufferPointer { boxes in
        nodes.withUnsafeBufferPointer { nodes in
        bucketStart.withUnsafeBufferPointer { bucketStart in
        bucketEdges.withUnsafeBufferPointer { bucketEdges in
        positions.withUnsafeBufferPointer { positions in
        distances.withUnsafeMutableBufferPointer { distances in
        order.withUnsafeBufferPointer { order in
        cellStart.withUnsafeBufferPointer { cellStart in
        stackStore.withUnsafeMutableBufferPointer { stack in
        candidateStore.withUnsafeMutableBufferPointer { candidates in
            // Same operations as `p - edge.a`, the clamped `t`, `delta - edge.e * t` and the
            // squared length in the all-edge loop.
            @inline(__always) func evaluate(_ k: Int, _ px: Double, _ py: Double) -> Double {
                let edge = edges[k]
                let dx = px - edge.ax, dy = py - edge.ay
                let t = edge.lengthSquared > 0
                    ? min(1, max(0, (dx * edge.ex + dy * edge.ey) / edge.lengthSquared)) : 0
                let rx = dx - edge.ex * t, ry = dy - edge.ey * t
                return rx * rx + ry * ry
            }
            var seed = -1
            for c in 0..<(gx * gy) where cellStart[c] < cellStart[c + 1] {
                let cellVertices = cellStart[c]..<cellStart[c + 1]
                // Box of the cell's vertices; `q` is the vertex nearest its centre.
                var bx0 = Double.infinity, by0 = Double.infinity, bx1 = -Double.infinity, by1 = -Double.infinity
                for j in cellVertices {
                    let p = positions[order[j]]
                    bx0 = min(bx0, p.x); bx1 = max(bx1, p.x); by0 = min(by0, p.y); by1 = max(by1, p.y)
                }
                let mx = (bx0 + bx1) * 0.5, my = (by0 + by1) * 0.5
                var q = order[cellVertices.lowerBound], nearest = Double.infinity
                for j in cellVertices {
                    let p = positions[order[j]]
                    let d = (p.x - mx) * (p.x - mx) + (p.y - my) * (p.y - my)
                    if d < nearest { nearest = d; q = order[j] }
                }
                let qx = positions[q].x, qy = positions[q].y
                var spread = 0.0
                for j in cellVertices {
                    let p = positions[order[j]]
                    spread = max(spread, ((p.x - qx) * (p.x - qx) + (p.y - qy) * (p.y - qy)).squareRoot())
                }
                // Exact nearest edge of q, seeded with the previous cell's.
                var qBest = Double.infinity, qBound = Double.infinity, qEdge = -1
                if seed >= 0 {
                    qBest = evaluate(seed, qx, qy); qEdge = seed
                    let reach = qBest.squareRoot() + margin
                    qBound = reach * reach
                }
                var top = 1
                stack[0] = 0
                while top > 0 {
                    top -= 1
                    let node = nodes[stack[top]]
                    let ux = max(max(node.minX - qx, 0), qx - node.maxX), uy = max(max(node.minY - qy, 0), qy - node.maxY)
                    if ux * ux + uy * uy > qBound { continue }
                    if node.left >= 0 {
                        stack[top] = node.right; stack[top + 1] = node.left
                        top += 2
                        continue
                    }
                    for k in node.low..<node.high {
                        let value = evaluate(k, qx, qy)
                        if value < qBest {
                            qBest = value; qEdge = k
                            let reach = value.squareRoot() + margin
                            qBound = reach * reach
                        }
                    }
                }
                seed = qEdge
                // Candidates: every edge whose box is within the reach of the cell box.
                let cellReach = qBest.squareRoot() + spread + 2 * margin
                let cellBound = cellReach * cellReach
                var candidateCount = 0
                var clear = true
                top = 1
                stack[0] = 0
                while top > 0 {
                    top -= 1
                    let node = nodes[stack[top]]
                    let ux = max(max(node.minX - bx1, 0), bx0 - node.maxX), uy = max(max(node.minY - by1, 0), by0 - node.maxY)
                    if ux * ux + uy * uy > cellBound { continue }
                    if node.left >= 0 {
                        stack[top] = node.right; stack[top + 1] = node.left
                        top += 2
                        continue
                    }
                    for k in node.low..<node.high {
                        let box = boxes[k]
                        let ux = max(max(box.x - bx1, 0), bx0 - box.z), uy = max(max(box.y - by1, 0), by0 - box.w)
                        let reach = ux * ux + uy * uy
                        if reach <= cellBound {
                            candidates[candidateCount] = k; candidateCount += 1
                            if reach == 0 { clear = false }
                        }
                    }
                }
                @inline(__always) func windingNumber(_ px: Double, _ py: Double) -> Int {
                    var winding = 0
                    if bucketScale > 0, py >= bucketLow, py < bucketHigh {
                        let b = min(bucketCount - 1, max(0, Int(((py - bucketLow) * bucketScale).rounded(.down))))
                        for e in bucketStart[b]..<bucketStart[b + 1] {
                            let edge = edges[bucketEdges[e]]
                            let dx = px - edge.ax, dy = py - edge.ay
                            let side = edge.ex * dy - edge.ey * dx
                            let up = edge.ay <= py && edge.by > py && side > 0
                            let down = edge.ay > py && edge.by <= py && side < 0
                            winding += (up ? 1 : 0) - (down ? 1 : 0)
                        }
                    }
                    return winding
                }
                let cellWinding = clear ? windingNumber(qx, qy) : 0
                var previous = qEdge
                for j in cellVertices {
                    let i = order[j]
                    let px = positions[i].x, py = positions[i].y
                    var winding = cellWinding
                    if !clear, bucketScale > 0, py >= bucketLow, py < bucketHigh {
                        let b = min(bucketCount - 1, max(0, Int(((py - bucketLow) * bucketScale).rounded(.down))))
                        for e in bucketStart[b]..<bucketStart[b + 1] {
                            let edge = edges[bucketEdges[e]]
                            // Same operations as `p - edge.a`, `edge.a.y + edge.e.y` and `edge.e.cross(delta)`.
                            let dx = px - edge.ax, dy = py - edge.ay
                            let side = edge.ex * dy - edge.ey * dx
                            let up = edge.ay <= py && edge.by > py && side > 0
                            let down = edge.ay > py && edge.by <= py && side < 0
                            winding += (up ? 1 : 0) - (down ? 1 : 0)
                        }
                    }
                    // Evaluating the previous vertex's nearest edge first only tightens the bound early.
                    var minimumSquared = Double.infinity, bound = Double.infinity, best = previous
                    if previous >= 0 {
                        minimumSquared = evaluate(previous, px, py)
                        let reach = minimumSquared.squareRoot() + margin
                        bound = reach * reach
                    }
                    for e in 0..<candidateCount {
                        let k = candidates[e]
                        let box = boxes[k]
                        let ux = max(max(box.x - px, 0), px - box.z), uy = max(max(box.y - py, 0), py - box.w)
                        if ux * ux + uy * uy > bound { continue }
                        let value = evaluate(k, px, py)
                        if value < minimumSquared {   // `min(minimumSquared, value)`
                            minimumSquared = value; best = k
                            let reach = value.squareRoot() + margin
                            bound = reach * reach
                        }
                    }
                    previous = best
                    distances[i] = minimumSquared.squareRoot() * (winding == 0 ? -1 : 1)
                }
            }
        }}}}}}}}}}}
    }
}
