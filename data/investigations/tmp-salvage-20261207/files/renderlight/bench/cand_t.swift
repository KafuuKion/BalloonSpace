var phaseT = [UInt64](repeating: 0, count: 8)
var candTotal = 0, cellTotal = 0
import Foundation
import simd

/// Candidate F1: same grid/tree structure as production, Float arithmetic, per-cell candidate
/// list evaluated for every cell vertex with SIMD8 lanes (no per-candidate branch).
/// Winding stays the production Double test (bucketed) so the sign is unchanged.
/// Result: min over all edges of the Float-evaluated squared distance (conservative culling).
struct F1tIndex {
    // SoA edges
    var ax: [Float] = [], ay: [Float] = [], ex: [Float] = [], ey: [Float] = [], il2: [Float] = []
    var box: [SIMD4<Float>] = []
    struct Node { var minX, minY, maxX, maxY: Float; var left, right, low, high: Int32 }
    var nodes: [Node] = []
    // Double edges for winding
    var wax: [Double] = [], way: [Double] = [], wex: [Double] = [], wey: [Double] = [], wby: [Double] = []
    var bucketLow = 0.0, bucketHigh = 0.0, bucketScale = 0.0, bucketCount = 0
    var bucketStart: [Int32] = [], bucketEdges: [Int32] = []
    var margin: Float = 0
    static let leafSize = 8
    static let verticesPerCell = 12.0
}

func f1tReferenceDistances(positions: [SIMD2<Float>], boundary: [SIMD2<Float>], loopSizes: [Int]) -> [Float] {
    let nb = boundary.count, n = positions.count
    var out = [Float](repeating: 0, count: n)
    guard n > nb else { return out }
    let T0 = now()
    var idx = F1tIndex()
    let E = nb
    idx.ax.reserveCapacity(E); idx.ay.reserveCapacity(E); idx.ex.reserveCapacity(E); idx.ey.reserveCapacity(E); idx.il2.reserveCapacity(E)
    var largest: Float = 1
    var start = 0
    for count in loopSizes {
        for j in 0..<count {
            let a = boundary[start + j], b = boundary[start + (j + 1) % count]
            let e = b - a
            let l2 = e.x * e.x + e.y * e.y
            idx.ax.append(a.x); idx.ay.append(a.y); idx.ex.append(e.x); idx.ey.append(e.y)
            idx.il2.append(l2 > 0 ? 1 / l2 : 0)
            largest = max(largest, abs(a.x), abs(a.y), abs(b.x), abs(b.y))
            // Double winding edge, same values as production
            let ad = Vector2(x: Double(a.x), y: Double(a.y)), bd = Vector2(x: Double(b.x), y: Double(b.y))
            let ed = bd - ad
            idx.wax.append(ad.x); idx.way.append(ad.y); idx.wex.append(ed.x); idx.wey.append(ed.y); idx.wby.append(ad.y + ed.y)
        }
        start += count
    }
    let margin = Float(1e-6) * largest
    idx.margin = margin
    idx.box = (0..<E).map { k in
        let bx = idx.ax[k] + idx.ex[k], by = idx.ay[k] + idx.ey[k]
        return SIMD4(min(idx.ax[k], bx) - margin, min(idx.ay[k], by) - margin, max(idx.ax[k], bx) + margin, max(idx.ay[k], by) + margin)
    }
    // winding buckets (Double, as production)
    var low = Double.infinity, high = -Double.infinity
    for k in 0..<E { low = min(low, idx.way[k], idx.wby[k]); high = max(high, idx.way[k], idx.wby[k]) }
    let buckets = max(8, min(256, E / 4))
    let scale = high > low ? Double(buckets) / (high - low) : 0
    idx.bucketLow = low; idx.bucketHigh = high; idx.bucketCount = buckets; idx.bucketScale = scale
    func bucket(_ y: Double) -> Int { min(buckets - 1, max(0, Int(((y - low) * scale).rounded(.down)))) }
    var bs = [Int32](repeating: 0, count: buckets + 1)
    if scale > 0 { for k in 0..<E where idx.way[k] != idx.wby[k] { for b in bucket(min(idx.way[k], idx.wby[k]))...bucket(max(idx.way[k], idx.wby[k])) { bs[b + 1] += 1 } } }
    for b in 0..<buckets { bs[b + 1] += bs[b] }
    var fill = bs, flat = [Int32](repeating: 0, count: Int(bs[buckets]))
    if scale > 0 { for k in 0..<E where idx.way[k] != idx.wby[k] { for b in bucket(min(idx.way[k], idx.wby[k]))...bucket(max(idx.way[k], idx.wby[k])) { flat[Int(fill[b])] = Int32(k); fill[b] += 1 } } }
    idx.bucketStart = bs; idx.bucketEdges = flat
    // tree over consecutive edges
    idx.nodes.reserveCapacity(2 * (E / F1tIndex.leafSize + 1))
    func build(_ lo: Int, _ hi: Int) -> Int {
        var x0 = Float.infinity, y0 = Float.infinity, x1 = -Float.infinity, y1 = -Float.infinity
        for k in lo..<hi { let b = idx.box[k]; x0 = min(x0, b.x); y0 = min(y0, b.y); x1 = max(x1, b.z); y1 = max(y1, b.w) }
        let node = idx.nodes.count
        idx.nodes.append(F1tIndex.Node(minX: x0, minY: y0, maxX: x1, maxY: y1, left: -1, right: -1, low: Int32(lo), high: Int32(hi)))
        if hi - lo > F1tIndex.leafSize {
            let mid = (lo + hi) / 2
            let l = build(lo, mid), r = build(mid, hi)
            idx.nodes[node].left = Int32(l); idx.nodes[node].right = Int32(r)
        }
        return node
    }
    _ = build(0, E)

    let T1 = now(); phaseT[0] += T1 - T0
    // grid over queried vertices
    let count = n - nb
    var x0 = Float.infinity, y0 = Float.infinity, x1 = -Float.infinity, y1 = -Float.infinity
    for i in nb..<n { let p = positions[i]; x0 = min(x0, p.x); x1 = max(x1, p.x); y0 = min(y0, p.y); y1 = max(y1, p.y) }
    let width = max(Double(x1 - x0), 1e-9), height = max(Double(y1 - y0), 1e-9)
    let side = max((width * height * F1tIndex.verticesPerCell / Double(count)).squareRoot(), 1e-9)
    let gx = max(1, min(256, Int((width / side).rounded(.up))))
    let gy = max(1, min(256, Int((height / side).rounded(.up))))
    let sx = Float(Double(gx) / width), sy = Float(Double(gy) / height)
    var cellOf = [Int32](repeating: 0, count: count)
    var cellStart = [Int32](repeating: 0, count: gx * gy + 1)
    for k in 0..<count {
        let p = positions[nb + k]
        let cx = min(gx - 1, max(0, Int((p.x - x0) * sx))), cy = min(gy - 1, max(0, Int((p.y - y0) * sy)))
        let cell = cy * gx + (cy & 1 == 0 ? cx : gx - 1 - cx)
        cellOf[k] = Int32(cell); cellStart[cell + 1] += 1
    }
    for c in 0..<(gx * gy) { cellStart[c + 1] += cellStart[c] }
    var cfill = cellStart, order = [Int32](repeating: 0, count: count)
    for k in 0..<count { order[Int(cfill[Int(cellOf[k])])] = Int32(nb + k); cfill[Int(cellOf[k])] += 1 }

    let T2 = now(); phaseT[1] += T2 - T1
    let padded = (E + 8) & ~7
    var cax = [Float](repeating: 1e6, count: padded), cay = [Float](repeating: 1e6, count: padded)
    var cex = [Float](repeating: 0, count: padded), cey = [Float](repeating: 0, count: padded), cil = [Float](repeating: 0, count: padded)
    var stackStore = [Int32](repeating: 0, count: idx.nodes.count + 1)
    idx.ax.withUnsafeBufferPointer { ax in idx.ay.withUnsafeBufferPointer { ay in
    idx.ex.withUnsafeBufferPointer { ex in idx.ey.withUnsafeBufferPointer { ey in idx.il2.withUnsafeBufferPointer { il2 in
    idx.box.withUnsafeBufferPointer { boxes in idx.nodes.withUnsafeBufferPointer { nodes in
    idx.wax.withUnsafeBufferPointer { wax in idx.way.withUnsafeBufferPointer { way in idx.wex.withUnsafeBufferPointer { wex in
    idx.wey.withUnsafeBufferPointer { wey in idx.wby.withUnsafeBufferPointer { wby in
    idx.bucketStart.withUnsafeBufferPointer { bucketStart in idx.bucketEdges.withUnsafeBufferPointer { bucketEdges in
    positions.withUnsafeBufferPointer { positions in out.withUnsafeMutableBufferPointer { out in
    order.withUnsafeBufferPointer { order in cellStart.withUnsafeBufferPointer { cellStart in
    stackStore.withUnsafeMutableBufferPointer { stack in
    cax.withUnsafeMutableBufferPointer { cax in cay.withUnsafeMutableBufferPointer { cay in
    cex.withUnsafeMutableBufferPointer { cex in cey.withUnsafeMutableBufferPointer { cey in cil.withUnsafeMutableBufferPointer { cil in
        @inline(__always) func eval(_ k: Int, _ px: Float, _ py: Float) -> Float {
            let dx = px - ax[k], dy = py - ay[k]
            let t = min(1, max(0, (dx * ex[k] + dy * ey[k]) * il2[k]))
            let rx = dx - ex[k] * t, ry = dy - ey[k] * t
            return rx * rx + ry * ry
        }
        var seed = -1
        for c in 0..<(gx * gy) where cellStart[c] < cellStart[c + 1] {
            let lo = Int(cellStart[c]), hi = Int(cellStart[c + 1])
            var bx0 = Float.infinity, by0 = Float.infinity, bx1 = -Float.infinity, by1 = -Float.infinity
            for j in lo..<hi { let p = positions[Int(order[j])]; bx0 = min(bx0, p.x); bx1 = max(bx1, p.x); by0 = min(by0, p.y); by1 = max(by1, p.y) }
            let mx = (bx0 + bx1) * 0.5, my = (by0 + by1) * 0.5
            var q = Int(order[lo]), nearest = Float.infinity
            for j in lo..<hi { let p = positions[Int(order[j])]; let d = (p.x - mx) * (p.x - mx) + (p.y - my) * (p.y - my); if d < nearest { nearest = d; q = Int(order[j]) } }
            let qx = positions[q].x, qy = positions[q].y
            var spread: Float = 0
            for j in lo..<hi { let p = positions[Int(order[j])]; spread = max(spread, ((p.x - qx) * (p.x - qx) + (p.y - qy) * (p.y - qy)).squareRoot()) }
            let Tq = now()
            var qBest = Float.infinity, qBound = Float.infinity, qEdge = -1
            if seed >= 0 { qBest = eval(seed, qx, qy); qEdge = seed; let r = qBest.squareRoot() + margin; qBound = r * r }
            var top = 1; stack[0] = 0
            while top > 0 {
                top -= 1
                let node = nodes[Int(stack[top])]
                let ux = max(max(node.minX - qx, 0), qx - node.maxX), uy = max(max(node.minY - qy, 0), qy - node.maxY)
                if ux * ux + uy * uy > qBound { continue }
                if node.left >= 0 { stack[top] = node.right; stack[top + 1] = node.left; top += 2; continue }
                for k in Int(node.low)..<Int(node.high) {
                    let v = eval(k, qx, qy)
                    if v < qBest { qBest = v; qEdge = k; let r = v.squareRoot() + margin; qBound = r * r }
                }
            }
            seed = qEdge
            let Tc = now(); phaseT[2] += Tc - Tq
            let reach = qBest.squareRoot() + spread + 2 * margin
            let cellBound = reach * reach
            var m = 0
            top = 1; stack[0] = 0
            while top > 0 {
                top -= 1
                let node = nodes[Int(stack[top])]
                let ux = max(max(node.minX - bx1, 0), bx0 - node.maxX), uy = max(max(node.minY - by1, 0), by0 - node.maxY)
                if ux * ux + uy * uy > cellBound { continue }
                if node.left >= 0 { stack[top] = node.right; stack[top + 1] = node.left; top += 2; continue }
                for k in Int(node.low)..<Int(node.high) {
                    let b = boxes[k]
                    let ux = max(max(b.x - bx1, 0), bx0 - b.z), uy = max(max(b.y - by1, 0), by0 - b.w)
                    if ux * ux + uy * uy <= cellBound {
                        cax[m] = ax[k]; cay[m] = ay[k]; cex[m] = ex[k]; cey[m] = ey[k]; cil[m] = il2[k]; m += 1
                    }
                }
            }
            let Ts = now(); phaseT[3] += Ts - Tc; candTotal += m; cellTotal += 1
            let mp = (m + 7) & ~7
            for k in m..<mp { cax[k] = 1e6; cay[k] = 1e6; cex[k] = 0; cey[k] = 0; cil[k] = 0 }
            let groups = mp / 8
            let pax = UnsafeRawPointer(cax.baseAddress!), pay = UnsafeRawPointer(cay.baseAddress!)
            let pex = UnsafeRawPointer(cex.baseAddress!), pey = UnsafeRawPointer(cey.baseAddress!), pil = UnsafeRawPointer(cil.baseAddress!)
            for j in lo..<hi {
                let i = Int(order[j])
                let px = positions[i].x, py = positions[i].y
                var best = SIMD8<Float>(repeating: .infinity)
                let vx = SIMD8<Float>(repeating: px), vy = SIMD8<Float>(repeating: py)
                for g in 0..<groups {
                    let o = g * 32
                    let a0 = pax.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                    let a1 = pay.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                    let e0 = pex.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                    let e1 = pey.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                    let il = pil.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                    let dx = vx - a0, dy = vy - a1
                    var t = (dx * e0 + dy * e1) * il
                    t = simd_clamp(t, SIMD8(repeating: 0), SIMD8(repeating: 1))
                    let rx = dx - e0 * t, ry = dy - e1 * t
                    best = simd_min(best, rx * rx + ry * ry)
                }
                let d2 = best.min()
                let Tw = now()
                // winding (production Double test)
                let pdx = Double(px), pdy = Double(py)
                var winding = 0
                if idx.bucketScale > 0, pdy >= idx.bucketLow, pdy < idx.bucketHigh {
                    let b = min(idx.bucketCount - 1, max(0, Int(((pdy - idx.bucketLow) * idx.bucketScale).rounded(.down))))
                    for e in Int(bucketStart[b])..<Int(bucketStart[b + 1]) {
                        let k = Int(bucketEdges[e])
                        let dx = pdx - wax[k], dy = pdy - way[k]
                        let side = wex[k] * dy - wey[k] * dx
                        let up = way[k] <= pdy && wby[k] > pdy && side > 0
                        let down = way[k] > pdy && wby[k] <= pdy && side < 0
                        winding += (up ? 1 : 0) - (down ? 1 : 0)
                    }
                }
                phaseT[5] += now() - Tw
                out[i] = d2.squareRoot() * (winding == 0 ? -1 : 1)
            }
        }
    }}}}}}}}}}}}}}}}}}}}}}}}
    phaseT[6] += now() - T2
    return out
}
