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
}
