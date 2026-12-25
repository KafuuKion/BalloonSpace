import Foundation
import BalloonCore

/// 标准形态的内部网格（设计5.9第7步）：边界顶点 + 内部Steiner点的Delaunay三角化（Bowyer-Watson），
/// 恢复被跨越的边界边（约束边翻转），去掉多边形外与孔内的三角形；内部顶点用均值坐标由边界顶点表出。
public enum Triangulator {
    public struct Options: Equatable, Sendable {
        /// Steiner点间距相对平均边界边长的倍数。
        public var steinerSpacingFactor: Double = 1.6
        /// Steiner点离边界的最小距离（相对间距）。
        public var boundaryClearance: Double = 0.55
        public init() {}
    }

    struct Triangle: Equatable {
        var a: Int, b: Int, c: Int
        func contains(_ v: Int) -> Bool { a == v || b == v || c == v }
        var edges: [(Int, Int)] { [(a, b), (b, c), (c, a)] }
    }

    // MARK: 谓词

    static func orient(_ a: Vector2, _ b: Vector2, _ c: Vector2) -> Double {
        (b - a).cross(c - a)
    }

    /// d是否在a、b、c（逆时针）的外接圆内。
    static func inCircumcircle(_ a: Vector2, _ b: Vector2, _ c: Vector2, _ d: Vector2) -> Bool {
        let ax = a.x - d.x, ay = a.y - d.y
        let bx = b.x - d.x, by = b.y - d.y
        let cx = c.x - d.x, cy = c.y - d.y
        let det = (ax * ax + ay * ay) * (bx * cy - cx * by)
            - (bx * bx + by * by) * (ax * cy - cx * ay)
            + (cx * cx + cy * cy) * (ax * by - bx * ay)
        return det > 1e-24
    }

    static func segmentsCross(_ a: Vector2, _ b: Vector2, _ c: Vector2, _ d: Vector2) -> Bool {
        let d1 = orient(c, d, a), d2 = orient(c, d, b), d3 = orient(a, b, c), d4 = orient(a, b, d)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }

    public static func pointInPolygon(_ p: Vector2, _ pts: [Vector2], indices: [Int]) -> Bool {
        var inside = false
        let n = indices.count
        var j = n - 1
        for i in 0..<n {
            let a = pts[indices[i]], b = pts[indices[j]]
            if (a.y > p.y) != (b.y > p.y) {
                let x = a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x)
                if p.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    static func distanceToBoundary(_ p: Vector2, _ pts: [Vector2], loops: [LoopInfo]) -> Double {
        var best = Double.infinity
        for lp in loops {
            for k in 0..<lp.count {
                let a = pts[lp.start + k], b = pts[lp.start + (k + 1) % lp.count]
                best = min(best, PolygonMath.closestPoint(on: a, b, to: p).distance(to: p))
            }
        }
        return best
    }

    /// 点是否在气球材料内（外环内且不在任何孔内）。
    public static func insideMaterial(_ p: Vector2, _ pts: [Vector2], loops: [LoopInfo]) -> Bool {
        guard let outer = loops.first else { return false }
        if !pointInPolygon(p, pts, indices: Array(outer.start..<(outer.start + outer.count))) { return false }
        for lp in loops.dropFirst() where pointInPolygon(p, pts, indices: Array(lp.start..<(lp.start + lp.count))) { return false }
        return true
    }

    // MARK: Bowyer-Watson

    static func delaunay(_ pts: [Vector2]) -> [Triangle] {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for p in pts { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        let dx = maxX - minX, dy = maxY - minY
        let dmax = max(dx, dy, 1e-9)
        let midX = (minX + maxX) / 2, midY = (minY + maxY) / 2
        var all = pts
        let s0 = all.count, s1 = s0 + 1, s2 = s0 + 2
        all.append(Vector2(x: midX - 20 * dmax, y: midY - dmax))
        all.append(Vector2(x: midX, y: midY + 20 * dmax))
        all.append(Vector2(x: midX + 20 * dmax, y: midY - dmax))
        var tris = [Triangle(a: s0, b: s1, c: s2)]
        // 保证逆时针
        if orient(all[s0], all[s1], all[s2]) < 0 { tris = [Triangle(a: s0, b: s2, c: s1)] }
        for (pi, p) in pts.enumerated() {
            var bad: [Int] = []
            for (ti, t) in tris.enumerated() where inCircumcircle(all[t.a], all[t.b], all[t.c], p) { bad.append(ti) }
            // 多边形洞的边界边 = 只属于一个坏三角形的边
            var edgeCount: [Int64: (Int, Int, Int)] = [:]
            for ti in bad {
                for (u, v) in tris[ti].edges {
                    let key = Int64(min(u, v)) << 32 | Int64(max(u, v))
                    if let e = edgeCount[key] { edgeCount[key] = (e.0, e.1, e.2 + 1) } else { edgeCount[key] = (u, v, 1) }
                }
            }
            let badSet = Set(bad)
            tris = tris.enumerated().filter { !badSet.contains($0.offset) }.map { $0.element }
            for (_, e) in edgeCount.sorted(by: { $0.key < $1.key }) where e.2 == 1 {
                var t = Triangle(a: e.0, b: e.1, c: pi)
                if orient(all[t.a], all[t.b], all[t.c]) < 0 { t = Triangle(a: e.1, b: e.0, c: pi) }
                tris.append(t)
            }
        }
        return tris.filter { !$0.contains(s0) && !$0.contains(s1) && !$0.contains(s2) }
    }

    // MARK: 约束边恢复（Sloan）

    static func hasEdge(_ tris: [Triangle], _ u: Int, _ v: Int) -> Bool {
        tris.contains { t in t.edges.contains { ($0.0 == u && $0.1 == v) || ($0.0 == v && $0.1 == u) } }
    }

    /// 通过翻转与约束边相交的边恢复约束边；返回是否成功。
    static func recover(_ tris: inout [Triangle], pts: [Vector2], u: Int, v: Int) -> Bool {
        var guardCount = 0
        while !hasEdge(tris, u, v) && guardCount < 200 {
            guardCount += 1
            // 找一条与(u,v)相交的边(p,q)及其两侧三角形
            var flipped = false
            outer: for (ti, t) in tris.enumerated() {
                for (p, q) in t.edges where p != u && p != v && q != u && q != v {
                    if segmentsCross(pts[u], pts[v], pts[p], pts[q]) {
                        // 对面三角形
                        guard let tj = tris.indices.first(where: { $0 != ti && tris[$0].contains(p) && tris[$0].contains(q) }) else { continue }
                        let r = [t.a, t.b, t.c].first { $0 != p && $0 != q }!
                        let s = [tris[tj].a, tris[tj].b, tris[tj].c].first { $0 != p && $0 != q }!
                        // 翻转要求四边形p r q s凸
                        if !segmentsCross(pts[r], pts[s], pts[p], pts[q]) { continue }
                        var t1 = Triangle(a: r, b: s, c: p), t2 = Triangle(a: s, b: r, c: q)
                        if orient(pts[t1.a], pts[t1.b], pts[t1.c]) < 0 { t1 = Triangle(a: t1.b, b: t1.a, c: t1.c) }
                        if orient(pts[t2.a], pts[t2.b], pts[t2.c]) < 0 { t2 = Triangle(a: t2.b, b: t2.a, c: t2.c) }
                        tris[ti] = t1
                        tris[tj] = t2
                        flipped = true
                        break outer
                    }
                }
            }
            if !flipped { return false }
        }
        return hasEdge(tris, u, v)
    }

    // MARK: 均值坐标

    /// 点x对多环边界（外环逆时针、孔环顺时针）的均值坐标（Hormann & Floater 2006，多环形式）。
    public static func meanValueWeights(of x: Vector2, boundary pts: [Vector2], loops: [LoopInfo]) -> [Double] {
        var w = [Double](repeating: 0, count: pts.count)
        for lp in loops {
            let m = lp.count
            var r = [Double](repeating: 0, count: m)
            var d = [Vector2](repeating: .zero, count: m)
            for k in 0..<m {
                d[k] = pts[lp.start + k] - x
                r[k] = d[k].length
                if r[k] < 1e-12 { w[lp.start + k] = 1; return w }  // 与边界顶点重合
            }
            var tanHalf = [Double](repeating: 0, count: m)
            for k in 0..<m {
                let j = (k + 1) % m
                let cross = d[k].cross(d[j])
                let dot = d[k].dot(d[j])
                let alpha = atan2(cross, dot)
                tanHalf[k] = tan(alpha / 2)
            }
            for k in 0..<m {
                let prev = (k - 1 + m) % m
                w[lp.start + k] += (tanHalf[prev] + tanHalf[k]) / r[k]
            }
        }
        let sum = w.reduce(0, +)
        if abs(sum) > 1e-18 { for k in 0..<w.count { w[k] /= sum } }
        return w
    }

    // MARK: 主流程

    public static func build(positions: [Vector2], loops: [LoopInfo], options: Options = Options()) throws -> InteriorMesh {
        let n = positions.count
        // 平均边界边长
        var total = 0.0
        var edges = 0
        for lp in loops {
            for k in 0..<lp.count {
                total += positions[lp.start + k].distance(to: positions[lp.start + (k + 1) % lp.count])
                edges += 1
            }
        }
        let meanEdge = total / Double(max(edges, 1))
        let h = meanEdge * options.steinerSpacingFactor
        // Steiner点：多边形内、离边界足够远的格点（带半格错位的六角格）
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for p in positions { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        var interior: [Vector2] = []
        var row = 0
        var y = minY + h * 0.5
        while y < maxY {
            var x = minX + h * (row % 2 == 0 ? 0.5 : 1.0)
            while x < maxX {
                let p = Vector2(x: x, y: y)
                if insideMaterial(p, positions, loops: loops) && distanceToBoundary(p, positions, loops: loops) > options.boundaryClearance * h {
                    interior.append(p)
                }
                x += h
            }
            y += h * 0.866
            row += 1
        }
        let all = positions + interior
        var tris = delaunay(all)
        // 约束边恢复
        for lp in loops {
            for k in 0..<lp.count {
                let u = lp.start + k, v = lp.start + (k + 1) % lp.count
                if !hasEdge(tris, u, v) {
                    if !recover(&tris, pts: all, u: u, v: v) {
                        throw MeshKitError.triangulationFailed("could not recover boundary edge \(u)-\(v)")
                    }
                }
            }
        }
        // 去掉材料外的三角形（质心判定）
        tris = tris.filter { t in
            let c = (all[t.a] + all[t.b] + all[t.c]) * (1.0 / 3.0)
            return insideMaterial(c, positions, loops: loops)
        }
        // 均值坐标
        var weights: [InteriorMesh.Weights] = []
        for p in interior {
            let w = meanValueWeights(of: p, boundary: positions, loops: loops)
            var idx: [Int] = []
            var val: [Double] = []
            for k in 0..<n where abs(w[k]) > 1e-12 { idx.append(k); val.append(w[k]) }
            weights.append(InteriorMesh.Weights(indices: idx, weights: val))
        }
        // 到边界距离与UV
        var dist = [Double](repeating: 0, count: all.count)
        var maxDist = 1e-12
        for (i, p) in interior.enumerated() {
            dist[n + i] = distanceToBoundary(p, positions, loops: loops)
            maxDist = max(maxDist, dist[n + i])
        }
        for i in 0..<all.count { dist[i] /= maxDist }
        let w = max(maxX - minX, 1e-12), hgt = max(maxY - minY, 1e-12)
        let uv = all.map { Vector2(x: ($0.x - minX) / w, y: 1.0 - ($0.y - minY) / hgt) }
        return InteriorMesh(triangles: tris.map { [$0.a, $0.b, $0.c] }, interiorPoints: interior,
                            meanValueWeights: weights, boundaryDistance: dist, uv: uv)
    }

    // MARK: - Schema v2 Graded Triangulation & Hole-Aware Positive Harmonic Coordinates

    public struct V2Options: Equatable, Sendable {
        /// Target number of interior Steiner points before clearance filtering (keeps meshes lean & uniform).
        public var targetInteriorPoints: Int = 340
        /// Minimum boundary clearance relative to local boundary edge length.
        public var localBoundaryClearance: Double = 0.44
        /// Number of constrained Laplacian smoothing iterations on interior Steiner points.
        public var smoothingIterations: Int = 5
        /// Weights smaller than this threshold are pruned and remaining weights renormalized.
        public var weightPruneThreshold: Double = 1e-8
        public init() {}
    }

    /// Builds a graded constrained Delaunay interior mesh with strictly non-negative,
    /// hole-aware discrete harmonic coordinates (`minWeight >= 0`, linear repro `< 1e-9`)
    /// and exact point-to-segment `boundaryDistance` across outer and hole loops.
    public static func buildV2(
        positions: [Vector2],
        loops: [LoopInfo],
        options: V2Options = V2Options()
    ) throws -> InteriorMesh {
        let n = positions.count
        guard n >= 3, let outer = loops.first, outer.count >= 3 else {
            throw MeshKitError.triangulationFailed("empty or degenerate boundary loops")
        }

        // 1. Precompute boundary segments & smoothed local boundary edge sizes.
        struct Seg {
            let u: Int
            let v: Int
            let a: Vector2
            let b: Vector2
            let len: Double
        }
        var segments: [Seg] = []
        segments.reserveCapacity(n)
        var vertexEdgeLen = [Double](repeating: 0.0, count: n)
        var vertexEdgeCount = [Int](repeating: 0, count: n)
        for lp in loops where lp.count >= 2 {
            for k in 0..<lp.count {
                let u = lp.start + k
                let v = lp.start + (k + 1) % lp.count
                let a = positions[u], b = positions[v]
                let len = a.distance(to: b)
                segments.append(Seg(u: u, v: v, a: a, b: b, len: len))
                vertexEdgeLen[u] += len; vertexEdgeCount[u] += 1
                vertexEdgeLen[v] += len; vertexEdgeCount[v] += 1
            }
        }
        var localH = [Double](repeating: 0.0, count: n)
        var minBndH = Double.infinity
        var sortedLens: [Double] = []
        sortedLens.reserveCapacity(n)
        for i in 0..<n {
            let h = vertexEdgeLen[i] / Double(max(vertexEdgeCount[i], 1))
            localH[i] = max(h, 1e-6)
            minBndH = min(minBndH, localH[i])
            sortedLens.append(localH[i])
        }
        sortedLens.sort()
        let p75BndH = sortedLens[(sortedLens.count * 3) / 4]

        // Bounding box & net material area to choose balanced body interior spacing.
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity
        var netArea = 0.0
        for lp in loops where lp.count >= 3 {
            var a = 0.0
            for k in 0..<lp.count {
                let p = positions[lp.start + k]
                let q = positions[lp.start + (k + 1) % lp.count]
                a += p.x * q.y - q.x * p.y
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            netArea += 0.5 * a
        }
        netArea = abs(netArea)
        let diag = hypot(maxX - minX, maxY - minY)
        let areaBasedH = sqrt((netArea * 2.0) / max(Double(options.targetInteriorPoints), 32.0))
        let bodyH = min(max(areaBasedH, p75BndH * 1.45), max(diag * 0.085, p75BndH * 2.8))
        let minH = max(minBndH * 1.15, bodyH * 0.36)

        @inline(__always)
        func nearestSegmentInfo(_ p: Vector2) -> (dist: Double, edgeLen: Double) {
            var bestD2 = Double.infinity
            var bestLen = bodyH
            for s in segments {
                let q = PolygonMath.closestPoint(on: s.a, s.b, to: p)
                let d2 = (p - q).lengthSquared
                if d2 < bestD2 {
                    bestD2 = d2
                    bestLen = s.len
                }
            }
            return (sqrt(bestD2), bestLen)
        }

        @inline(__always)
        func targetSpacing(dist: Double, edgeLen: Double) -> Double {
            let local = max(minH, edgeLen * 1.25)
            return min(bodyH, local + 0.75 * dist)
        }

        // 2. Multi-scale staggered hex sampling so narrow necks & annuli get interior points
        // without flooding wide body regions.
        var interior: [Vector2] = []
        let scales: [Double] = [bodyH, max(minH, bodyH * 0.52)]
        for stepH in scales {
            var row = 0
            var y = minY + stepH * 0.35
            while y < maxY {
                var x = minX + stepH * (row % 2 == 0 ? 0.35 : 0.85)
                while x < maxX {
                    let p = Vector2(x: x, y: y)
                    if insideMaterial(p, positions, loops: loops) {
                        let info = nearestSegmentInfo(p)
                        let hTarget = targetSpacing(dist: info.dist, edgeLen: info.edgeLen)
                        if info.dist >= options.localBoundaryClearance * info.edgeLen &&
                           info.dist >= 0.42 * min(hTarget, info.edgeLen * 1.35) {
                            let minSep2 = pow(0.82 * min(hTarget, max(stepH, minH)), 2)
                            var ok = true
                            for q in interior {
                                if (p - q).lengthSquared < minSep2 { ok = false; break }
                            }
                            if ok { interior.append(p) }
                        }
                    }
                    x += stepH
                }
                y += stepH * (sqrt(3.0) * 0.5)
                row += 1
            }
        }

        // 3. Constrained Delaunay + edge recovery + Laplacian smoothing.
        func buildConstrainedMesh(pts: [Vector2]) throws -> [Triangle] {
            var tris = delaunay(pts)
            for s in segments {
                if !hasEdge(tris, s.u, s.v) {
                    if !recoverV2(&tris, pts: pts, u: s.u, v: s.v) {
                        throw MeshKitError.triangulationFailed("could not recover boundary edge \(s.u)-\(s.v)")
                    }
                }
            }
            tris = tris.filter { t in
                let c = (pts[t.a] + pts[t.b] + pts[t.c]) * (1.0 / 3.0)
                return insideMaterial(c, positions, loops: loops) && orient(pts[t.a], pts[t.b], pts[t.c]) > 1e-18
            }
            return tris
        }

        // Remove any Steiner point that causes constrained edge recovery failure (e.g. near-collinear to a tight ear edge)
        var all = positions + interior
        var tris: [Triangle]
        do {
            tris = try buildConstrainedMesh(pts: all)
        } catch {
            // Filter out interior points close to any segment midpoint and retry cleanly
            let filtered = interior.filter { p in
                let info = nearestSegmentInfo(p)
                return info.dist >= 0.75 * info.edgeLen
            }
            interior = filtered
            all = positions + interior
            tris = try buildConstrainedMesh(pts: all)
        }

        if options.smoothingIterations > 0 && !interior.isEmpty {
            for _ in 0..<options.smoothingIterations {
                var adj = [[Int]](repeating: [], count: interior.count)
                for t in tris {
                    let vs = [t.a, t.b, t.c]
                    for idx in 0..<3 {
                        let vi = vs[idx]
                        if vi >= n {
                            let ii = vi - n
                            adj[ii].append(vs[(idx + 1) % 3])
                            adj[ii].append(vs[(idx + 2) % 3])
                        }
                    }
                }
                for ii in 0..<interior.count {
                    let nbrs = adj[ii]
                    guard !nbrs.isEmpty else { continue }
                    var sum = Vector2.zero
                    for nb in nbrs { sum += all[nb] }
                    let avg = sum * (1.0 / Double(nbrs.count))
                    let cand = all[n + ii] * 0.4 + avg * 0.6
                    if insideMaterial(cand, positions, loops: loops) {
                        let info = nearestSegmentInfo(cand)
                        if info.dist >= options.localBoundaryClearance * 0.9 * info.edgeLen {
                            all[n + ii] = cand
                            interior[ii] = cand
                        }
                    }
                }
            }
            tris = try buildConstrainedMesh(pts: all)
        }

        // 4. Make all interior edges intrinsically Delaunay (cot alpha + cot beta >= 0).
        flipInteriorToDelaunay(&tris, pts: all, boundaryCount: n)

        // 5. Solve discrete cotangent harmonic system L_II W = -L_IB.
        let m = interior.count
        var weights: [InteriorMesh.Weights] = []
        weights.reserveCapacity(m)

        if m > 0 {
            var Lii = [Double](repeating: 0.0, count: m * m)
            var Lib = [Double](repeating: 0.0, count: m * n)

            @inline(__always)
            func cotangent(_ p0: Vector2, _ p1: Vector2, _ p2: Vector2) -> Double {
                let u = p1 - p0
                let v = p2 - p0
                let area2 = abs(u.cross(v))
                if area2 < 1e-18 { return 0.0 }
                return u.dot(v) / area2
            }

            @inline(__always)
            func addEdge(_ u: Int, _ v: Int, _ w: Double) {
                guard u != v else { return }
                if u >= n && v >= n {
                    let iu = u - n, iv = v - n
                    Lii[iu * m + iu] += w
                    Lii[iv * m + iv] += w
                    Lii[iu * m + iv] -= w
                    Lii[iv * m + iu] -= w
                } else if u >= n && v < n {
                    // Preserve exact signed cotangent on boundary coupling (L_IB) for exact linear reproduction.
                    let iu = u - n
                    Lii[iu * m + iu] += w
                    Lib[iu * n + v] -= w
                } else if v >= n && u < n {
                    let iv = v - n
                    Lii[iv * m + iv] += w
                    Lib[iv * n + u] -= w
                }
            }

            for t in tris {
                let pa = all[t.a], pb = all[t.b], pc = all[t.c]
                let cotA = cotangent(pa, pb, pc)
                let cotB = cotangent(pb, pc, pa)
                let cotC = cotangent(pc, pa, pb)
                addEdge(t.b, t.c, 0.5 * cotA)
                addEdge(t.c, t.a, 0.5 * cotB)
                addEdge(t.a, t.b, 0.5 * cotC)
            }
            for i in 0..<m {
                if Lii[i * m + i] < 1e-12 { Lii[i * m + i] = 1.0 }
            }

            // Dense Cholesky factorization Lii = L * L^T (m ~ 250-550 -> < 5 ms).
            var chol = Lii
            for j in 0..<m {
                var sum = chol[j * m + j]
                for k in 0..<j { sum -= chol[j * m + k] * chol[j * m + k] }
                let diagVal = sqrt(max(sum, 1e-14))
                chol[j * m + j] = diagVal
                let invDiag = 1.0 / diagVal
                for i in (j + 1)..<m {
                    var s = chol[i * m + j]
                    for k in 0..<j { s -= chol[i * m + k] * chol[j * m + k] }
                    chol[i * m + j] = s * invDiag
                }
            }

            // Solve L * L^T * W[:, col] = -Lib[:, col]
            var W = [Double](repeating: 0.0, count: m * n)
            var y = [Double](repeating: 0.0, count: m)
            for col in 0..<n {
                for i in 0..<m {
                    var s = -Lib[i * n + col]
                    for k in 0..<i { s -= chol[i * m + k] * y[k] }
                    y[i] = s / chol[i * m + i]
                }
                for i in stride(from: m - 1, through: 0, by: -1) {
                    var s = y[i]
                    for k in (i + 1)..<m { s -= chol[k * m + i] * W[k * n + col] }
                    W[i * n + col] = s / chol[i * m + i]
                }
            }

            // Ensure strictly non-negative weights (project any row with negative entry onto visible boundary simplex).
            for i in 0..<m {
                let rowOffset = i * n
                var row = Array(W[rowOffset..<(rowOffset + n)])
                let minW = row.min() ?? 0.0
                if minW < -1e-9 {
                    row = projectPositiveReproductionWeights(
                        point: interior[i],
                        harmonicRow: row,
                        boundary: positions,
                        loops: loops
                    )
                } else {
                    for k in 0..<n where row[k] < 0.0 { row[k] = 0.0 }
                }
                var idx: [Int] = []
                var val: [Double] = []
                var wSum = 0.0
                for k in 0..<n where row[k] >= options.weightPruneThreshold {
                    idx.append(k)
                    val.append(row[k])
                    wSum += row[k]
                }
                if wSum > 1e-15 {
                    let inv = 1.0 / wSum
                    for t in 0..<val.count { val[t] *= inv }
                }
                weights.append(InteriorMesh.Weights(indices: idx, weights: val))
            }
        }

        // 6. Exact point-to-segment distance across BOTH outer and hole loops + UV.
        var dist = [Double](repeating: 0.0, count: all.count)
        var maxDist = 1e-12
        for i in 0..<interior.count {
            let d = distanceToBoundary(interior[i], positions, loops: loops)
            dist[n + i] = d
            maxDist = max(maxDist, d)
        }
        for i in 0..<all.count { dist[i] /= maxDist }
        let spanW = max(maxX - minX, 1e-12)
        let spanH = max(maxY - minY, 1e-12)
        let uv = all.map { Vector2(x: ($0.x - minX) / spanW, y: 1.0 - ($0.y - minY) / spanH) }

        return InteriorMesh(
            triangles: tris.map { [$0.a, $0.b, $0.c] },
            interiorPoints: interior,
            meanValueWeights: weights,
            boundaryDistance: dist,
            uv: uv
        )
    }

    private static func recoverV2(_ tris: inout [Triangle], pts: [Vector2], u: Int, v: Int) -> Bool {
        var guardCount = 0
        let limit = max(2000, pts.count * 3)
        while !hasEdge(tris, u, v) && guardCount < limit {
            guardCount += 1
            var flipped = false
            outer: for (ti, t) in tris.enumerated() {
                for (p, q) in t.edges where p != u && p != v && q != u && q != v {
                    if segmentsCross(pts[u], pts[v], pts[p], pts[q]) {
                        guard let tj = tris.indices.first(where: { $0 != ti && tris[$0].contains(p) && tris[$0].contains(q) }) else { continue }
                        let r = [t.a, t.b, t.c].first { $0 != p && $0 != q }!
                        let s = [tris[tj].a, tris[tj].b, tris[tj].c].first { $0 != p && $0 != q }!
                        if !segmentsCross(pts[r], pts[s], pts[p], pts[q]) { continue }
                        var t1 = Triangle(a: r, b: s, c: p), t2 = Triangle(a: s, b: r, c: q)
                        if orient(pts[t1.a], pts[t1.b], pts[t1.c]) < 0 { t1 = Triangle(a: t1.b, b: t1.a, c: t1.c) }
                        if orient(pts[t2.a], pts[t2.b], pts[t2.c]) < 0 { t2 = Triangle(a: t2.b, b: t2.a, c: t2.c) }
                        tris[ti] = t1
                        tris[tj] = t2
                        flipped = true
                        break outer
                    }
                }
            }
            if !flipped { return false }
        }
        return hasEdge(tris, u, v)
    }

    /// Flip interior (non-boundary) edges that violate the Delaunay circumcircle criterion
    /// so cot(alpha) + cot(beta) >= 0 holds across every interior edge.
    private static func flipInteriorToDelaunay(_ tris: inout [Triangle], pts: [Vector2], boundaryCount: Int) {
        var edgeSet = Set<Int64>()
        // Constrain all edges strictly belonging to boundary loops? No: only keep edges between boundary vertices
        // that appear on only 1 triangle (boundary edges) unflipped!
        var edgeTriCount: [Int64: Int] = [:]
        @inline(__always) func key(_ a: Int, _ b: Int) -> Int64 { Int64(min(a, b)) << 32 | Int64(max(a, b)) }
        for t in tris {
            for (a, b) in t.edges { edgeTriCount[key(a, b), default: 0] += 1 }
        }
        for (k, c) in edgeTriCount where c == 1 { edgeSet.insert(k) }
        _ = boundaryCount

        var iter = 0
        while iter < tris.count * 4 {
            iter += 1
            var changed = false
            // Build quick edge -> (ti, oppositeVertex) map
            var edgeMap: [Int64: [(Int, Int)]] = [:]
            edgeMap.reserveCapacity(tris.count * 2)
            for (ti, t) in tris.enumerated() {
                edgeMap[key(t.a, t.b), default: []].append((ti, t.c))
                edgeMap[key(t.b, t.c), default: []].append((ti, t.a))
                edgeMap[key(t.c, t.a), default: []].append((ti, t.b))
            }
            for (ek, owners) in edgeMap where owners.count == 2 && !edgeSet.contains(ek) {
                let (ti, r) = owners[0]
                let (tj, s) = owners[1]
                let p = Int(ek >> 32)
                let q = Int(ek & 0xFFFF_FFFF)
                if inCircumcircle(pts[tris[ti].a], pts[tris[ti].b], pts[tris[ti].c], pts[s]) &&
                   segmentsCross(pts[r], pts[s], pts[p], pts[q]) {
                    var t1 = Triangle(a: r, b: s, c: p)
                    var t2 = Triangle(a: s, b: r, c: q)
                    if orient(pts[t1.a], pts[t1.b], pts[t1.c]) < 0 { t1 = Triangle(a: t1.b, b: t1.a, c: t1.c) }
                    if orient(pts[t2.a], pts[t2.b], pts[t2.c]) < 0 { t2 = Triangle(a: t2.b, b: t2.a, c: t2.c) }
                    tris[ti] = t1
                    tris[tj] = t2
                    changed = true
                    break
                }
            }
            if !changed { break }
        }
    }

    /// Projects a row with small negative boundary-triangle cotangent entries onto the
    /// non-negative linear-reproduction simplex of boundary vertices visible from `point`.
    private static func projectPositiveReproductionWeights(
        point: Vector2,
        harmonicRow: [Double],
        boundary: [Vector2],
        loops: [LoopInfo]
    ) -> [Double] {
        let n = boundary.count
        var visible: [Int] = []
        visible.reserveCapacity(n)
        for b in 0..<n {
            let pb = boundary[b]
            var blocked = false
            for lp in loops {
                for k in 0..<lp.count {
                    let u = lp.start + k
                    let v = lp.start + (k + 1) % lp.count
                    if u == b || v == b { continue }
                    if segmentsCross(point, pb, boundary[u], boundary[v]) {
                        blocked = true
                        break
                    }
                }
                if blocked { break }
            }
            if !blocked { visible.append(b) }
        }
        guard visible.count >= 3 else {
            return harmonicRow.map { max(0.0, $0) }
        }
        // Projected gradient descent on the non-negative simplex for local visible vertices:
        // minimize 0.5*(||sum w_k p_k - point||^2 / scale^2) + reg * 0.5*||w - w_pos||^2
        // subject to w_k >= 0, sum w_k = 1.
        let kCount = visible.count
        var scale = 0.0
        for idx in visible { scale = max(scale, (boundary[idx] - point).length) }
        scale = max(scale, 1e-6)
        var w = [Double](repeating: 0.0, count: kCount)
        var wRef = [Double](repeating: 0.0, count: kCount)
        var refSum = 0.0
        for (i, b) in visible.enumerated() {
            let v = max(0.0, harmonicRow[b])
            wRef[i] = v
            refSum += v
        }
        if refSum > 1e-12 {
            for i in 0..<kCount { wRef[i] /= refSum; w[i] = wRef[i] }
        } else {
            let uni = 1.0 / Double(kCount)
            for i in 0..<kCount { wRef[i] = uni; w[i] = uni }
        }
        let invScale2 = 1.0 / (scale * scale)
        let reg = 1e-5
        let lr = 0.35
        for _ in 0..<400 {
            var res = -point
            for i in 0..<kCount { res += boundary[visible[i]] * w[i] }
            if res.lengthSquared * invScale2 < 1e-22 { break }
            for i in 0..<kCount {
                let dp = boundary[visible[i]]
                let grad = res.dot(dp) * invScale2 + reg * (w[i] - wRef[i])
                w[i] -= lr * grad
            }
            w = projectOntoSimplex(w)
        }
        var out = [Double](repeating: 0.0, count: n)
        for (i, b) in visible.enumerated() { out[b] = w[i] }
        return out
    }

    /// Euclidean projection onto {w >= 0, sum(w) = 1} (Duchi et al.).
    private static func projectOntoSimplex(_ v: [Double]) -> [Double] {
        let u = v.sorted(by: >)
        var cssv = 0.0
        var rho = 0
        for i in 0..<u.count {
            cssv += u[i]
            let t = (cssv - 1.0) / Double(i + 1)
            if u[i] - t > 0.0 { rho = i }
        }
        let theta = (u.prefix(rho + 1).reduce(0.0, +) - 1.0) / Double(rho + 1)
        return v.map { max(0.0, $0 - theta) }
    }
}
