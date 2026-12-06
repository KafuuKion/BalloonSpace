var xtT = [UInt64](repeating: 0, count: 10)
import Foundation
import simd

// Candidate X: Float culling + Float SIMD scan, Double final value over a tiny window of
// near-minimal edges (bit-identical to the exact path), winding per clear cell.
let xtVerticesPerCell = Double(ProcessInfo.processInfo.environment["X_VPC"] ?? "12")!
let xtBucketDiv = Int(ProcessInfo.processInfo.environment["X_BDIV"] ?? "1")!
let xtCellWinding = ProcessInfo.processInfo.environment["X_CELLWIND"] != "0"
let xtGroupCull = ProcessInfo.processInfo.environment["X_GCULL"] != "0"
let xtKappa = Float(ProcessInfo.processInfo.environment["X_KAPPA"] ?? "1e-4")!
var xtStats = [Int](repeating: 0, count: 8) // windowEdges, vertices, clearCells, cells, groupsEval, groupsTotal

private struct XtNode { var minX, minY, maxX, maxY: Float; var left, right, low, high: Int32 }

func xtReferenceDistances(positions: [SIMD2<Float>], boundary: [SIMD2<Float>], loopSizes: [Int]) -> [Double]? {
    let T0 = now()
    let first = boundary.count, count = positions.count - first
    let edgeCount = loopSizes.reduce(0, +)
    guard edgeCount >= 32, edgeCount == first, count > 0 else { return nil }
    let padded = (edgeCount + 7) & ~7
    // Edge arrays: Float SoA for the scan, Double (as the exact path) for the final value and winding.
    var fl = [Float](repeating: 0, count: 5 * edgeCount)   // ax ay ex ey inverse
    var dbl = [Double](repeating: 0, count: 6 * edgeCount) // ax ay ex ey lengthSquared by
    var boxes = [SIMD4<Float>](repeating: .zero, count: edgeCount)
    var largest: Float = 1, longest: Float = 0
    var ok = true
    fl.withUnsafeMutableBufferPointer { fl in dbl.withUnsafeMutableBufferPointer { dbl in boxes.withUnsafeMutableBufferPointer { boxes in
        var k = 0, start = 0
        for loop in loopSizes {
            for j in 0..<loop {
                let a = boundary[start + j], b = boundary[start + (j + 1) % loop]
                let e = b - a, l2 = e.x * e.x + e.y * e.y
                fl[k] = a.x; fl[edgeCount + k] = a.y; fl[2 * edgeCount + k] = e.x; fl[3 * edgeCount + k] = e.y
                fl[4 * edgeCount + k] = l2 > 0 ? 1 / l2 : 0
                // exact path: points = boundary as Double; e = b - a; lengthSquared = e.x*e.x + e.y*e.y; bY = a.y + e.y
                let adx = Double(a.x), ady = Double(a.y), edx = Double(b.x) - adx, edy = Double(b.y) - ady
                dbl[k] = adx; dbl[edgeCount + k] = ady; dbl[2 * edgeCount + k] = edx; dbl[3 * edgeCount + k] = edy
                dbl[4 * edgeCount + k] = edx * edx + edy * edy; dbl[5 * edgeCount + k] = ady + edy
                largest = max(largest, abs(a.x), abs(a.y))
                longest = max(longest, l2)
                boxes[k] = SIMD4(min(a.x, b.x), min(a.y, b.y), max(a.x, b.x), max(a.y, b.y))
                if !(l2.isFinite && fl[4 * edgeCount + k].isFinite) { ok = false }
                k += 1
            }
            start += loop
        }
    }}}
    for i in first..<positions.count { largest = max(largest, abs(positions[i].x), abs(positions[i].y)) }
    guard ok, largest.isFinite, largest < 1e5 else { return nil }
    longest = longest.squareRoot()
    let margin = Float(1e-5) * largest
    for k in 0..<edgeCount { boxes[k] += SIMD4(-margin, -margin, margin, margin) }

    // winding buckets (exact path's test, Double)
    var low = Double.infinity, high = -Double.infinity
    dbl.withUnsafeBufferPointer { d in for k in 0..<edgeCount { low = min(low, d[edgeCount + k], d[5 * edgeCount + k]); high = max(high, d[edgeCount + k], d[5 * edgeCount + k]) } }
    let buckets = max(8, min(1024, edgeCount / xtBucketDiv))
    let scale = high > low ? Double(buckets) / (high - low) : 0
    var bucketStart = [Int32](repeating: 0, count: buckets + 1)
    var bucketEdges = [Int32]()
    dbl.withUnsafeBufferPointer { d in
        func bucket(_ y: Double) -> Int { min(buckets - 1, max(0, Int(((y - low) * scale).rounded(.down)))) }
        if scale > 0 {
            for k in 0..<edgeCount where d[edgeCount + k] != d[5 * edgeCount + k] {
                let y0 = min(d[edgeCount + k], d[5 * edgeCount + k]), y1 = max(d[edgeCount + k], d[5 * edgeCount + k])
                for b in bucket(y0)...bucket(y1) { bucketStart[b + 1] += 1 }
            }
        }
        for b in 0..<buckets { bucketStart[b + 1] += bucketStart[b] }
        var fill = bucketStart
        bucketEdges = [Int32](repeating: 0, count: Int(bucketStart[buckets]))
        if scale > 0 {
            for k in 0..<edgeCount where d[edgeCount + k] != d[5 * edgeCount + k] {
                let y0 = min(d[edgeCount + k], d[5 * edgeCount + k]), y1 = max(d[edgeCount + k], d[5 * edgeCount + k])
                for b in bucket(y0)...bucket(y1) { bucketEdges[Int(fill[b])] = Int32(k); fill[b] += 1 }
            }
        }
    }
    let T1 = now(); xtT[0] += T1 - T0
    // tree
    let leaf = 8
    var nodes = [XtNode]()
    nodes.reserveCapacity(2 * (edgeCount / leaf + 1))
    @discardableResult
    func build(_ lo: Int, _ hi: Int) -> Int {
        var box = boxes[lo]
        for k in (lo + 1)..<hi { box = SIMD4(min(box.x, boxes[k].x), min(box.y, boxes[k].y), max(box.z, boxes[k].z), max(box.w, boxes[k].w)) }
        let node = nodes.count
        nodes.append(XtNode(minX: box.x, minY: box.y, maxX: box.z, maxY: box.w, left: -1, right: -1, low: Int32(lo), high: Int32(hi)))
        if hi - lo > leaf {
            let mid = (lo + hi) / 2
            let l = build(lo, mid), r = build(mid, hi)
            nodes[node].left = Int32(l); nodes[node].right = Int32(r)
        }
        return node
    }
    build(0, edgeCount)
    let T2 = now(); xtT[1] += T2 - T1
    // grid
    var x0 = Float.infinity, y0 = Float.infinity, x1 = -Float.infinity, y1 = -Float.infinity
    for i in first..<positions.count { let p = positions[i]; x0 = min(x0, p.x); x1 = max(x1, p.x); y0 = min(y0, p.y); y1 = max(y1, p.y) }
    let width = max(Double(x1 - x0), 1e-9), height = max(Double(y1 - y0), 1e-9)
    let side = max((width * height * xtVerticesPerCell / Double(count)).squareRoot(), 1e-9)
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

    let T3 = now(); xtT[2] += T3 - T2
    var lanes = [Float](repeating: 0, count: 5 * padded)
    var laneEdge = [Int32](repeating: 0, count: padded)
    var groupBox = [SIMD4<Float>](repeating: .zero, count: padded / 8)
    var groupValStore = [SIMD8<Float>](repeating: .zero, count: padded / 8)
    var stackStore = [Int32](repeating: 0, count: nodes.count + 1)
    var distances = [Double](repeating: 0, count: positions.count)
    let kappa = xtKappa
    var st0 = 0, st1 = 0, st2 = 0, st3 = 0, st4 = 0, st5 = 0
    fl.withUnsafeBufferPointer { fl in dbl.withUnsafeBufferPointer { dbl in
    boxes.withUnsafeBufferPointer { boxes in nodes.withUnsafeBufferPointer { nodes in
    bucketStart.withUnsafeBufferPointer { bucketStart in bucketEdges.withUnsafeBufferPointer { bucketEdges in
    positions.withUnsafeBufferPointer { positions in distances.withUnsafeMutableBufferPointer { distances in
    order.withUnsafeBufferPointer { order in cellStart.withUnsafeBufferPointer { cellStart in
    stackStore.withUnsafeMutableBufferPointer { stack in lanes.withUnsafeMutableBufferPointer { lanes in
    laneEdge.withUnsafeMutableBufferPointer { laneEdge in groupBox.withUnsafeMutableBufferPointer { groupBox in groupValStore.withUnsafeMutableBufferPointer { groupVals in
        let ax = fl.baseAddress!, ay = ax + edgeCount, ex = ay + edgeCount, ey = ex + edgeCount, inverse = ey + edgeCount
        let dax = dbl.baseAddress!, day = dax + edgeCount, dex = day + edgeCount, dey = dex + edgeCount, dls = dey + edgeCount, dby = dls + edgeCount
        let lax = lanes.baseAddress!, lay = lax + padded, lex = lay + padded, ley = lex + padded, linv = ley + padded
        @inline(__always) func evaluate(_ k: Int, _ px: Float, _ py: Float) -> Float {
            let dx = px - ax[k], dy = py - ay[k]
            let t = min(1, max(0, (dx * ex[k] + dy * ey[k]) * inverse[k]))
            let rx = dx - ex[k] * t, ry = dy - ey[k] * t
            return rx * rx + ry * ry
        }
        // The exact path's per-edge operations (R141ReferenceEdgeIndex.evaluate).
        @inline(__always) func exact(_ k: Int, _ px: Double, _ py: Double) -> Double {
            let dx = px - dax[k], dy = py - day[k]
            let t = dls[k] > 0 ? min(1, max(0, (dx * dex[k] + dy * dey[k]) / dls[k])) : 0
            let rx = dx - dex[k] * t, ry = dy - dey[k] * t
            return rx * rx + ry * ry
        }
        @inline(__always) func winding(_ px: Double, _ py: Double) -> Int {
            var w = 0
            if scale > 0, py >= low, py < high {
                let b = min(buckets - 1, max(0, Int(((py - low) * scale).rounded(.down))))
                for e in Int(bucketStart[b])..<Int(bucketStart[b + 1]) {
                    let k = Int(bucketEdges[e])
                    let dx = px - dax[k], dy = py - day[k]
                    let side = dex[k] * dy - dey[k] * dx
                    let up = day[k] <= py && dby[k] > py && side > 0
                    let down = day[k] > py && dby[k] <= py && side < 0
                    w += (up ? 1 : 0) - (down ? 1 : 0)
                }
            }
            return w
        }
        var seed = -1
        let T4 = now(); xtT[3] += T4 - T3
        for c in 0..<(gx * gy) where cellStart[c] < cellStart[c + 1] {
            let cellVertices = Int(cellStart[c])..<Int(cellStart[c + 1])
            let Ta = now()
            var bx0 = Float.infinity, by0 = Float.infinity, bx1 = -Float.infinity, by1 = -Float.infinity
            for j in cellVertices { let p = positions[Int(order[j])]; bx0 = min(bx0, p.x); bx1 = max(bx1, p.x); by0 = min(by0, p.y); by1 = max(by1, p.y) }
            let mx = (bx0 + bx1) * 0.5, my = (by0 + by1) * 0.5
            var q = Int(order[cellVertices.lowerBound]), nearest = Float.infinity
            for j in cellVertices { let p = positions[Int(order[j])], d = (p.x - mx) * (p.x - mx) + (p.y - my) * (p.y - my); if d < nearest { nearest = d; q = Int(order[j]) } }
            let qx = positions[q].x, qy = positions[q].y
            var spread: Float = 0
            for j in cellVertices { let p = positions[Int(order[j])]; spread = max(spread, ((p.x - qx) * (p.x - qx) + (p.y - qy) * (p.y - qy)).squareRoot()) }
            let Tb = now(); xtT[4] += Tb - Ta
            var qBest = Float.infinity, qBound = Float.infinity, qEdge = -1
            if seed >= 0 { qBest = evaluate(seed, qx, qy); qEdge = seed; let r = qBest.squareRoot() + margin; qBound = r * r }
            var top = 1; stack[0] = 0
            while top > 0 {
                top -= 1
                let node = nodes[Int(stack[top])]
                let ux = max(max(node.minX - qx, 0), qx - node.maxX), uy = max(max(node.minY - qy, 0), qy - node.maxY)
                if ux * ux + uy * uy > qBound { continue }
                if node.left >= 0 { stack[top] = node.right; stack[top + 1] = node.left; top += 2; continue }
                for k in Int(node.low)..<Int(node.high) {
                    let v = evaluate(k, qx, qy)
                    if v < qBest { qBest = v; qEdge = k; let r = v.squareRoot() + margin; qBound = r * r }
                }
            }
            seed = qEdge
            let Tc = now(); xtT[5] += Tc - Tb
            let reach = qBest.squareRoot() + spread + 2 * margin
            let cellBound = reach * reach
            var m = 0
            var clear = true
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
                    let d2 = ux * ux + uy * uy
                    if d2 <= cellBound {
                        if d2 == 0 { clear = false }
                        lax[m] = ax[k]; lay[m] = ay[k]; lex[m] = ex[k]; ley[m] = ey[k]; linv[m] = inverse[k]; laneEdge[m] = Int32(k); m += 1
                    }
                }
            }
            let groups = (m + 7) / 8
            for k in m..<(groups * 8) { lax[k] = 1e6; lay[k] = 1e6; lex[k] = 0; ley[k] = 0; linv[k] = 0; laneEdge[k] = -1 }
            for g in 0..<groups {
                var b = SIMD4<Float>(.infinity, .infinity, -.infinity, -.infinity)
                for l in 0..<8 where laneEdge[g * 8 + l] >= 0 { let e = boxes[Int(laneEdge[g * 8 + l])]; b = SIMD4(min(b.x, e.x), min(b.y, e.y), max(b.z, e.z), max(b.w, e.w)) }
                groupBox[g] = b
            }
            st5 += groups * cellVertices.count; st3 += 1
            let Td = now(); xtT[6] += Td - Tc
            let cellWinding: Int? = xtCellWinding && clear ? winding(Double(qx), Double(qy)) : nil
            if cellWinding != nil { st2 += 1 }
            let rax = UnsafeRawPointer(lax), ray = UnsafeRawPointer(lay), rex = UnsafeRawPointer(lex), rey = UnsafeRawPointer(ley), rinv = UnsafeRawPointer(linv)
            @inline(__always) func group(_ g: Int, _ vx: SIMD8<Float>, _ vy: SIMD8<Float>) -> SIMD8<Float> {
                let o = g * 32
                let a0 = rax.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self), a1 = ray.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                let e0 = rex.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self), e1 = rey.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                let dx = vx - a0, dy = vy - a1
                let t = simd_clamp((dx * e0 + dy * e1) * rinv.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self), SIMD8(repeating: 0), SIMD8(repeating: 1))
                let rx = dx - e0 * t, ry = dy - e1 * t
                return rx * rx + ry * ry
            }
            let Te = now(); xtT[7] += Te - Td
            var startGroup = 0
            var vals = [SIMD8<Float>](repeating: .zero, count: 0)
            _ = vals
            for j in cellVertices {
                let i = Int(order[j])
                let px = positions[i].x, py = positions[i].y
                let vx = SIMD8<Float>(repeating: px), vy = SIMD8<Float>(repeating: py)
                // Float minimum (evaluated groups kept for the window pass)
                var evaluatedMask: UInt64 = 1 << UInt64(startGroup)
                let v0 = group(startGroup, vx, vy)
                groupVals[startGroup] = v0
                var fmin = simd_reduce_min(v0)
                st4 += 1
                for g in 0..<groups where g != startGroup {
                    if xtGroupCull {
                        let b = groupBox[g]
                        let ux = max(max(b.x - px, 0), px - b.z), uy = max(max(b.y - py, 0), py - b.w)
                        if ux * ux + uy * uy > fmin { continue }
                    }
                    let v = group(g, vx, vy)
                    groupVals[g] = v
                    evaluatedMask |= 1 << UInt64(g)
                    st4 += 1
                    fmin = min(fmin, simd_reduce_min(v))
                }
                let rootMin = fmin.squareRoot() + 2 * longest
                let window = fmin + 2 * kappa * rootMin * rootMin
                let pdx = Double(px), pdy = Double(py)
                var minimumSquared = Double.infinity
                var bestGroup = startGroup
                for g in 0..<groups {
                    let v: SIMD8<Float>
                    if evaluatedMask & (1 << UInt64(g)) != 0 {
                        v = groupVals[g]
                    } else {
                        let b = groupBox[g]
                        let ux = max(max(b.x - px, 0), px - b.z), uy = max(max(b.y - py, 0), py - b.w)
                        if ux * ux + uy * uy > window { continue }
                        v = group(g, vx, vy)
                    }
                    if simd_reduce_min(v) > window { continue }
                    for l in 0..<8 where v[l] <= window {
                        let k = Int(laneEdge[g * 8 + l])
                        if k < 0 { continue }
                        st0 += 1
                        let value = exact(k, pdx, pdy)
                        if value < minimumSquared { minimumSquared = value; bestGroup = g }
                    }
                }
                startGroup = bestGroup
                st1 += 1
                let w = cellWinding ?? winding(pdx, pdy)
                distances[i] = minimumSquared.squareRoot() * (w == 0 ? -1 : 1)
            }
            xtT[8] += now() - Te
        }
    }}}}}}}}}}}}}}}
    xtStats[0] += st0; xtStats[1] += st1; xtStats[2] += st2; xtStats[3] += st3; xtStats[4] += st4; xtStats[5] += st5
    return distances
}
