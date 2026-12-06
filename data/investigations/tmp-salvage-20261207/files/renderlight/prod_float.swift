/// Reference lighting distance with Float edge arithmetic (`BalloonRenderer.floatReferenceLighting`).
/// The same quantity as `r141CurrentReferenceDistances`: the minimum over every boundary edge
/// of the distance to that edge, negative where the Double winding number is 0 (the sign
/// test is the all-edge loop's own Double test, so every sign is unchanged). Only the edge
/// distance arithmetic is Float, eight edges per step. Positions and boundary are the same
/// Float vertex values the exact path widens to Double, so the difference is the rounding
/// of a few Float operations on centimetre-sized vectors (about 1e-9 m), against the
/// millimetre distance differences across one triangle that set the normal direction.
/// Culling never changes the result: vertices are grouped in grid cells, and a cell
/// evaluates every edge whose grown box is within `d(q) + spread` of the cell box, which
/// bounds the nearest distance of every cell vertex (`q` is one cell vertex; boxes are grown
/// far beyond Float rounding). The min over those edges is the Float min over all edges.
/// Returns nil (the caller keeps the exact path) for small or non-finite input.
enum R141FloatReferenceDistance {
    private struct Node { var minX, minY, maxX, maxY: Float; var left, right, low, high: Int32 }
    private static let leafSize = 8
    private static let verticesPerCell = 12.0

    static func signedDistances(positions: [SIMD2<Float>], boundary: [SIMD2<Float>], loopSizes: [Int]) -> [Double]? {
        let first = boundary.count, count = positions.count - first
        let edgeCount = loopSizes.reduce(0, +)
        guard edgeCount >= 32, edgeCount == first, count > 0 else { return nil }
        // Edges in Float (structure of arrays, padded for the eight-lane scan) and in Double
        // for the winding test (`a`, `b - a`, `a.y + e.y` exactly as the all-edge loop).
        var ax = [Float](), ay = [Float](), ex = [Float](), ey = [Float](), inverse = [Float]()
        var wax = [Double](), way = [Double](), wex = [Double](), wey = [Double](), wby = [Double]()
        ax.reserveCapacity(edgeCount); ay.reserveCapacity(edgeCount); ex.reserveCapacity(edgeCount)
        ey.reserveCapacity(edgeCount); inverse.reserveCapacity(edgeCount)
        wax.reserveCapacity(edgeCount); way.reserveCapacity(edgeCount); wex.reserveCapacity(edgeCount)
        wey.reserveCapacity(edgeCount); wby.reserveCapacity(edgeCount)
        var largest: Float = 1
        var start = 0
        for loop in loopSizes {
            for j in 0..<loop {
                let a = boundary[start + j], b = boundary[start + (j + 1) % loop]
                let e = b - a, lengthSquared = e.x * e.x + e.y * e.y
                ax.append(a.x); ay.append(a.y); ex.append(e.x); ey.append(e.y)
                inverse.append(lengthSquared > 0 ? 1 / lengthSquared : 0)
                largest = max(largest, abs(a.x), abs(a.y))
                let adx = Double(a.x), ady = Double(a.y), edx = Double(b.x) - adx, edy = Double(b.y) - ady
                wax.append(adx); way.append(ady); wex.append(edx); wey.append(edy); wby.append(ady + edy)
            }
            start += loop
        }
        for i in first..<positions.count { largest = max(largest, abs(positions[i].x), abs(positions[i].y)) }
        guard largest.isFinite, largest < 1e5, inverse.allSatisfy(\.isFinite) else { return nil }
        // Grown boxes: 1e-5 of the largest coordinate is ~100 Float ulps there, far beyond the
        // rounding of one edge evaluation or box test.
        let margin = Float(1e-5) * largest
        let boxes = (0..<edgeCount).map { k -> SIMD4<Float> in
            let bx = ax[k] + ex[k], by = ay[k] + ey[k]
            return SIMD4(min(ax[k], bx) - margin, min(ay[k], by) - margin, max(ax[k], bx) + margin, max(ay[k], by) + margin)
        }

        // Winding buckets over the edges' y spans (as `R141ReferenceEdgeIndex`).
        var low = Double.infinity, high = -Double.infinity
        for k in 0..<edgeCount { low = min(low, way[k], wby[k]); high = max(high, way[k], wby[k]) }
        let buckets = max(8, min(256, edgeCount / 4))
        let scale = high > low ? Double(buckets) / (high - low) : 0
        func bucket(_ y: Double) -> Int { min(buckets - 1, max(0, Int(((y - low) * scale).rounded(.down)))) }
        var bucketStart = [Int32](repeating: 0, count: buckets + 1)
        if scale > 0 {
            for k in 0..<edgeCount where way[k] != wby[k] {
                for b in bucket(min(way[k], wby[k]))...bucket(max(way[k], wby[k])) { bucketStart[b + 1] += 1 }
            }
        }
        for b in 0..<buckets { bucketStart[b + 1] += bucketStart[b] }
        var fill = bucketStart, bucketEdges = [Int32](repeating: 0, count: Int(bucketStart[buckets]))
        if scale > 0 {
            for k in 0..<edgeCount where way[k] != wby[k] {
                for b in bucket(min(way[k], wby[k]))...bucket(max(way[k], wby[k])) {
                    bucketEdges[Int(fill[b])] = Int32(k); fill[b] += 1
                }
            }
        }

        // Box tree over runs of consecutive edges.
        var nodes = [Node]()
        nodes.reserveCapacity(2 * (edgeCount / leafSize + 1))
        @discardableResult
        func build(_ lo: Int, _ hi: Int) -> Int {
            var box = boxes[lo]
            for k in (lo + 1)..<hi {
                box = SIMD4(min(box.x, boxes[k].x), min(box.y, boxes[k].y), max(box.z, boxes[k].z), max(box.w, boxes[k].w))
            }
            let node = nodes.count
            nodes.append(Node(minX: box.x, minY: box.y, maxX: box.z, maxY: box.w, left: -1, right: -1, low: Int32(lo), high: Int32(hi)))
            if hi - lo > leafSize {
                let mid = (lo + hi) / 2
                let l = build(lo, mid), r = build(mid, hi)
                nodes[node].left = Int32(l); nodes[node].right = Int32(r)
            }
            return node
        }
        build(0, edgeCount)

        // Grid cells over the queried vertices (counting sort, serpentine order).
        var x0 = Float.infinity, y0 = Float.infinity, x1 = -Float.infinity, y1 = -Float.infinity
        for i in first..<positions.count {
            let p = positions[i]
            x0 = min(x0, p.x); x1 = max(x1, p.x); y0 = min(y0, p.y); y1 = max(y1, p.y)
        }
        let width = max(Double(x1 - x0), 1e-9), height = max(Double(y1 - y0), 1e-9)
        let side = max((width * height * verticesPerCell / Double(count)).squareRoot(), 1e-9)
        let gx = max(1, min(256, Int((width / side).rounded(.up)))), gy = max(1, min(256, Int((height / side).rounded(.up))))
        let sx = Float(Double(gx) / width), sy = Float(Double(gy) / height)
        var cellOf = [Int32](repeating: 0, count: count)
        var cellStart = [Int32](repeating: 0, count: gx * gy + 1)
        for k in 0..<count {
            let p = positions[first + k]
            let cx = min(gx - 1, max(0, Int((p.x - x0) * sx))), cy = min(gy - 1, max(0, Int((p.y - y0) * sy)))
            let cell = cy * gx + (cy & 1 == 0 ? cx : gx - 1 - cx)
            cellOf[k] = Int32(cell); cellStart[cell + 1] += 1
        }
        for c in 0..<(gx * gy) { cellStart[c + 1] += cellStart[c] }
        var cellFill = cellStart, order = [Int32](repeating: 0, count: count)
        for k in 0..<count { order[Int(cellFill[Int(cellOf[k])])] = Int32(first + k); cellFill[Int(cellOf[k])] += 1 }

        // Per cell candidate edges, gathered for the eight-lane scan. Padding lanes are a
        // zero-length edge 1e6 m away (never the minimum, no infinities).
        let padded = (edgeCount + 7) & ~7
        var lanes = [Float](repeating: 0, count: 5 * padded)
        var stackStore = [Int32](repeating: 0, count: nodes.count + 1)
        var distances = [Double](repeating: 0, count: positions.count)
        ax.withUnsafeBufferPointer { ax in ay.withUnsafeBufferPointer { ay in
        ex.withUnsafeBufferPointer { ex in ey.withUnsafeBufferPointer { ey in inverse.withUnsafeBufferPointer { inverse in
        boxes.withUnsafeBufferPointer { boxes in nodes.withUnsafeBufferPointer { nodes in
        wax.withUnsafeBufferPointer { wax in way.withUnsafeBufferPointer { way in wex.withUnsafeBufferPointer { wex in
        wey.withUnsafeBufferPointer { wey in wby.withUnsafeBufferPointer { wby in
        bucketStart.withUnsafeBufferPointer { bucketStart in bucketEdges.withUnsafeBufferPointer { bucketEdges in
        positions.withUnsafeBufferPointer { positions in distances.withUnsafeMutableBufferPointer { distances in
        order.withUnsafeBufferPointer { order in cellStart.withUnsafeBufferPointer { cellStart in
        stackStore.withUnsafeMutableBufferPointer { stack in lanes.withUnsafeMutableBufferPointer { lanes in
            let lax = lanes.baseAddress!, lay = lax + padded, lex = lay + padded, ley = lex + padded, linv = ley + padded
            @inline(__always) func evaluate(_ k: Int, _ px: Float, _ py: Float) -> Float {
                let dx = px - ax[k], dy = py - ay[k]
                let t = min(1, max(0, (dx * ex[k] + dy * ey[k]) * inverse[k]))
                let rx = dx - ex[k] * t, ry = dy - ey[k] * t
                return rx * rx + ry * ry
            }
            var seed = -1
            for c in 0..<(gx * gy) where cellStart[c] < cellStart[c + 1] {
                let cellVertices = Int(cellStart[c])..<Int(cellStart[c + 1])
                var bx0 = Float.infinity, by0 = Float.infinity, bx1 = -Float.infinity, by1 = -Float.infinity
                for j in cellVertices {
                    let p = positions[Int(order[j])]
                    bx0 = min(bx0, p.x); bx1 = max(bx1, p.x); by0 = min(by0, p.y); by1 = max(by1, p.y)
                }
                // q: the cell vertex nearest the box centre; spread: farthest cell vertex from q.
                let mx = (bx0 + bx1) * 0.5, my = (by0 + by1) * 0.5
                var q = Int(order[cellVertices.lowerBound]), nearest = Float.infinity
                for j in cellVertices {
                    let p = positions[Int(order[j])], d = (p.x - mx) * (p.x - mx) + (p.y - my) * (p.y - my)
                    if d < nearest { nearest = d; q = Int(order[j]) }
                }
                let qx = positions[q].x, qy = positions[q].y
                var spread: Float = 0
                for j in cellVertices {
                    let p = positions[Int(order[j])]
                    spread = max(spread, ((p.x - qx) * (p.x - qx) + (p.y - qy) * (p.y - qy)).squareRoot())
                }
                // Nearest edge of q (tree search seeded with the previous cell's).
                var qBest = Float.infinity, qBound = Float.infinity, qEdge = -1
                if seed >= 0 {
                    qBest = evaluate(seed, qx, qy); qEdge = seed
                    let reach = qBest.squareRoot() + margin
                    qBound = reach * reach
                }
                var top = 1
                stack[0] = 0
                while top > 0 {
                    top -= 1
                    let node = nodes[Int(stack[top])]
                    let ux = max(max(node.minX - qx, 0), qx - node.maxX), uy = max(max(node.minY - qy, 0), qy - node.maxY)
                    if ux * ux + uy * uy > qBound { continue }
                    if node.left >= 0 { stack[top] = node.right; stack[top + 1] = node.left; top += 2; continue }
                    for k in Int(node.low)..<Int(node.high) {
                        let value = evaluate(k, qx, qy)
                        if value < qBest {
                            qBest = value; qEdge = k
                            let reach = value.squareRoot() + margin
                            qBound = reach * reach
                        }
                    }
                }
                seed = qEdge
                // Every edge within the reach of the cell box (bounds each cell vertex's nearest distance).
                let cellReach = qBest.squareRoot() + spread + 2 * margin
                let cellBound = cellReach * cellReach
                var candidates = 0
                top = 1
                stack[0] = 0
                while top > 0 {
                    top -= 1
                    let node = nodes[Int(stack[top])]
                    let ux = max(max(node.minX - bx1, 0), bx0 - node.maxX), uy = max(max(node.minY - by1, 0), by0 - node.maxY)
                    if ux * ux + uy * uy > cellBound { continue }
                    if node.left >= 0 { stack[top] = node.right; stack[top + 1] = node.left; top += 2; continue }
                    for k in Int(node.low)..<Int(node.high) {
                        let box = boxes[k]
                        let ux = max(max(box.x - bx1, 0), bx0 - box.z), uy = max(max(box.y - by1, 0), by0 - box.w)
                        if ux * ux + uy * uy <= cellBound {
                            lax[candidates] = ax[k]; lay[candidates] = ay[k]; lex[candidates] = ex[k]
                            ley[candidates] = ey[k]; linv[candidates] = inverse[k]
                            candidates += 1
                        }
                    }
                }
                let groups = (candidates + 7) / 8
                for k in candidates..<(groups * 8) { lax[k] = 1e6; lay[k] = 1e6; lex[k] = 0; ley[k] = 0; linv[k] = 0 }
                let rax = UnsafeRawPointer(lax), ray = UnsafeRawPointer(lay), rex = UnsafeRawPointer(lex)
                let rey = UnsafeRawPointer(ley), rinv = UnsafeRawPointer(linv)
                for j in cellVertices {
                    let i = Int(order[j])
                    let px = positions[i].x, py = positions[i].y
                    let vx = SIMD8<Float>(repeating: px), vy = SIMD8<Float>(repeating: py)
                    var best = SIMD8<Float>(repeating: .infinity)
                    for g in 0..<groups {
                        let o = g * 32
                        let a0 = rax.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                        let a1 = ray.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                        let e0 = rex.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                        let e1 = rey.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                        let dx = vx - a0, dy = vy - a1
                        let t = ((dx * e0 + dy * e1) * rinv.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self))
                            .clamped(lowerBound: SIMD8(repeating: 0), upperBound: SIMD8(repeating: 1))
                        let rx = dx - e0 * t, ry = dy - e1 * t
                        best = pointwiseMin(best, rx * rx + ry * ry)
                    }
                    // Winding: the all-edge loop's Double test over the edges that can cross this y.
                    let pdx = Double(px), pdy = Double(py)
                    var winding = 0
                    if scale > 0, pdy >= low, pdy < high {
                        let b = min(buckets - 1, max(0, Int(((pdy - low) * scale).rounded(.down))))
                        for e in Int(bucketStart[b])..<Int(bucketStart[b + 1]) {
                            let k = Int(bucketEdges[e])
                            let dx = pdx - wax[k], dy = pdy - way[k]
                            let side = wex[k] * dy - wey[k] * dx
                            let up = way[k] <= pdy && wby[k] > pdy && side > 0
                            let down = way[k] > pdy && wby[k] <= pdy && side < 0
                            winding += (up ? 1 : 0) - (down ? 1 : 0)
                        }
                    }
                    distances[i] = Double(best.min().squareRoot()) * (winding == 0 ? -1 : 1)
                }
            }
        }}}}}}}}}}}}}}}}}}}}
        return distances
    }
}
