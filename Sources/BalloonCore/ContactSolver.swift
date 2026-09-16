import Foundation

/// 膜边引用（气球在数组中的下标 + 边起点顶点编号）。
public struct EdgeRef: Equatable, Hashable, Sendable {
    public var balloon: Int
    public var edge: Int
}

/// 均匀网格空间散列（每帧重建，格长约膜边长度）。
public struct SpatialHash {
    public let cellSize: Double
    private var cells: [Int64: [EdgeRef]] = [:]

    public init(cellSize: Double) {
        self.cellSize = cellSize
    }

    @inline(__always)
    private func key(_ ix: Int, _ iy: Int) -> Int64 {
        (Int64(ix) << 32) ^ (Int64(iy) & 0xFFFF_FFFF)
    }

    @inline(__always)
    private func cellIndex(_ v: Double) -> Int {
        Int((v / cellSize).rounded(.down))
    }

    public mutating func insert(_ ref: EdgeRef, minX: Double, minY: Double, maxX: Double, maxY: Double) {
        // 保护：非有限或跨越超过64×64格（>1.3 m）的边视为已发散，跳过而不是遍历海量格子
        guard minX.isFinite, minY.isFinite, maxX.isFinite, maxY.isFinite else { return }
        let x0 = cellIndex(minX), x1 = cellIndex(maxX)
        let y0 = cellIndex(minY), y1 = cellIndex(maxY)
        if x1 - x0 > 64 || y1 - y0 > 64 { return }
        for ix in x0...x1 {
            for iy in y0...y1 {
                cells[key(ix, iy), default: []].append(ref)
            }
        }
    }

    /// 查询点周围（半径`radius`覆盖的格）内的边。
    public func query(_ p: Vector2, radius: Double, into out: inout [EdgeRef]) {
        guard p.x.isFinite, p.y.isFinite, radius.isFinite, radius < 64 * cellSize else { return }
        let x0 = cellIndex(p.x - radius), x1 = cellIndex(p.x + radius)
        let y0 = cellIndex(p.y - radius), y1 = cellIndex(p.y + radius)
        for ix in x0...x1 {
            for iy in y0...y1 {
                if let list = cells[key(ix, iy)] { out.append(contentsOf: list) }
            }
        }
    }

    public var cellCount: Int { cells.count }
}

/// 顶点对胶囊接触候选（帧内生成，子步内复用）：一个顶点对另一只（或同一只）气球的所有近邻边分为一组，
/// 子步内取最近的边（多边形符号距离的最近特征）决定内外与法向，避免细长特征（气嘴、喉道）两侧的半平面互相误判。
public struct ContactCandidate: Equatable, Sendable {
    public var vertexBalloon: Int
    public var vertex: Int
    public var edgeBalloon: Int
    /// 候选边（起点顶点编号），按最近者投影。
    public var edges: [Int]
}

/// 气球间与自碰撞求解（算法设计5.6）：按层级分组建网格，顶点对胶囊（半径3 mm世界尺度），排除同气球±3邻边与共享气嘴邻域，
/// 法向修正加库仑摩擦，质量加权（两球正碰时动量守恒）。
/// 候选生成用稠密计数网格（CSR）、时间戳去重与排序分组，不用字典与集合：60只以上密排时哈希开销曾占每帧95%。
public struct ContactSolver {
    /// 胶囊半径，m。
    public var capsuleRadius: Double = 0.003
    /// 候选生成的额外余量，m（覆盖一帧内的相对位移）。
    public var margin: Double = 0.015
    /// 网格格长，m。
    public var cellSize: Double = 0.02
    /// 是否做自碰撞。
    public var selfCollision: Bool = true
    /// 推测式接触（决策110）：按这一子步的接近速度预判接触，避免高速时直接穿过3 mm的胶囊带。
    /// 默认关闭以保持参考试验逐位不变；世界打开。
    public var speculative: Bool = false
    /// 速度余量上限，m：一帧内相对位移超过它的接触可能漏检（穿越），但避免高速或发散状态把每条边插进上千个格子。
    public var maxSpeedMargin: Double = 0.05
    /// 单个接触单子步的最大法向修正，m：深度重叠分多个子步推开，而不是一次搬几厘米。
    public var maxCorrection: Double = 0.01
    /// 网格最大格数；场景外接矩形太大时自动放大格长。
    public var maxCells: Int = 262_144

    // 复用的临时缓冲
    private var cellCounts: [Int32] = []
    private var cellStart: [Int32] = []
    private var cellEdges: [Int32] = []
    private var stamps: [Int32] = []
    private var stamp: Int32 = 0
    private var hits: [(balloon: Int, edge: Int)] = []

    public init() {}

    /// 生成候选。`layers[i]`为第i只气球的层级；`excluded(i, j)`为true时两球不碰（不同层级已自动排除）；
    /// `excludedVertices[i]`为第i只气球不参与碰撞的顶点集合（共享气嘴邻域，Q11）。
    public mutating func buildCandidates(balloons: [SoftBalloon], layers: [BalloonLayer],
                                         excluded: (Int, Int) -> Bool = { _, _ in false },
                                         excludedVertices: [Set<Int>]? = nil,
                                         skipLayers: Set<BalloonLayer> = [],
                                         frameDt: Double) -> [ContactCandidate] {
        var out: [ContactCandidate] = []
        // 全局边编号
        var offsets = [Int](repeating: 0, count: balloons.count + 1)
        for (i, b) in balloons.enumerated() { offsets[i + 1] = offsets[i] + b.vertexCount }
        let totalEdges = offsets[balloons.count]
        if stamps.count < totalEdges { stamps = [Int32](repeating: 0, count: totalEdges) }
        var speedMargin = [Double](repeating: 0, count: balloons.count)
        var skipped = [Bool](repeating: false, count: balloons.count)
        for (bi, b) in balloons.enumerated() {
            let vMax = b.maxSpeed()
            if !vMax.isFinite || vMax > 100 {
                skipped[bi] = true
                continue
            }
            speedMargin[bi] = min(vMax * frameDt, maxSpeedMargin)
        }
        for layer in BalloonLayer.allCases where !skipLayers.contains(layer) {
            let members = balloons.indices.filter { layers[$0] == layer && !skipped[$0] }
            if members.isEmpty { continue }
            if members.count == 1 && !selfCollision { continue }
            // 1. 场景外接矩形与格长
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for bi in members {
                let bb = balloons[bi].boundingBox
                if !bb.x.isFinite || !bb.y.isFinite || !bb.width.isFinite || !bb.height.isFinite { continue }
                minX = min(minX, bb.minX); maxX = max(maxX, bb.maxX)
                minY = min(minY, bb.minY); maxY = max(maxY, bb.maxY)
            }
            if !minX.isFinite { continue }
            let pad = capsuleRadius + margin + maxSpeedMargin
            minX -= pad; minY -= pad; maxX += pad; maxY += pad
            var cell = cellSize
            var nx = max(Int((maxX - minX) / cell) + 1, 1)
            var ny = max(Int((maxY - minY) / cell) + 1, 1)
            while nx * ny > maxCells {
                cell *= 2
                nx = max(Int((maxX - minX) / cell) + 1, 1)
                ny = max(Int((maxY - minY) / cell) + 1, 1)
            }
            let invCell = 1.0 / cell
            @inline(__always) func cx(_ x: Double) -> Int { min(max(Int((x - minX) * invCell), 0), nx - 1) }
            @inline(__always) func cy(_ y: Double) -> Int { min(max(Int((y - minY) * invCell), 0), ny - 1) }
            // 2. 计数 → 前缀和 → 填充（CSR）
            let cellCount = nx * ny
            if cellCounts.count < cellCount + 1 {
                cellCounts = [Int32](repeating: 0, count: cellCount + 1)
                cellStart = [Int32](repeating: 0, count: cellCount + 1)
            } else {
                for i in 0...cellCount { cellCounts[i] = 0 }
            }
            var insertions = 0
            for bi in members {
                let b = balloons[bi]
                let r = capsuleRadius + margin + speedMargin[bi]
                let n = b.vertexCount
                let pos = b.positions
                let nxt = b.nextVertex
                for e in 0..<n {
                    let p = pos[e], q = pos[nxt[e]]
                    let x0 = cx(min(p.x, q.x) - r), x1 = cx(max(p.x, q.x) + r)
                    let y0 = cy(min(p.y, q.y) - r), y1 = cy(max(p.y, q.y) + r)
                    for ix in x0...x1 { for iy in y0...y1 { cellCounts[iy * nx + ix] += 1; insertions += 1 } }
                }
            }
            cellStart[0] = 0
            for i in 0..<cellCount { cellStart[i + 1] = cellStart[i] + cellCounts[i] }
            if cellEdges.count < insertions { cellEdges = [Int32](repeating: 0, count: insertions) }
            for i in 0..<cellCount { cellCounts[i] = cellStart[i] }  // 复用为写指针
            for bi in members {
                let b = balloons[bi]
                let r = capsuleRadius + margin + speedMargin[bi]
                let n = b.vertexCount
                let base = offsets[bi]
                let pos = b.positions
                let nxt = b.nextVertex
                for e in 0..<n {
                    let p = pos[e], q = pos[nxt[e]]
                    let x0 = cx(min(p.x, q.x) - r), x1 = cx(max(p.x, q.x) + r)
                    let y0 = cy(min(p.y, q.y) - r), y1 = cy(max(p.y, q.y) + r)
                    let g = Int32(base + e)
                    for ix in x0...x1 {
                        for iy in y0...y1 {
                            let c = iy * nx + ix
                            cellEdges[Int(cellCounts[c])] = g
                            cellCounts[c] += 1
                        }
                    }
                }
            }
            // 3. 逐顶点查询（各气球位置数组先取到局部，避免每个元素访问都做类属性的动态独占检查）
            let positionsOf = balloons.map { $0.positions }
            let counts = balloons.map { $0.vertexCount }
            for bi in members {
                let n = counts[bi]
                let qr = capsuleRadius + speedMargin[bi]
                let myPos = positionsOf[bi]
                for v in 0..<n {
                    if let ex = excludedVertices, ex[bi].contains(v) { continue }
                    let p = myPos[v]
                    stamp &+= 1
                    if stamp == Int32.max { stamp = 1; for i in 0..<totalEdges { stamps[i] = 0 } }
                    hits.removeAll(keepingCapacity: true)
                    let x0 = cx(p.x - qr), x1 = cx(p.x + qr)
                    let y0 = cy(p.y - qr), y1 = cy(p.y + qr)
                    for ix in x0...x1 {
                        for iy in y0...y1 {
                            let c = iy * nx + ix
                            let s = Int(cellStart[c]), e = Int(cellStart[c + 1])
                            if s == e { continue }
                            for k in s..<e {
                                let g = Int(cellEdges[k])
                                if stamps[g] == stamp { continue }
                                stamps[g] = stamp
                                // 全局边号 → 气球与边
                                var ob = bi
                                if g < offsets[bi] || g >= offsets[bi + 1] {
                                    // 二分找所属气球
                                    var lo = 0, hi = balloons.count - 1
                                    while lo < hi {
                                        let mid = (lo + hi + 1) / 2
                                        if offsets[mid] <= g { lo = mid } else { hi = mid - 1 }
                                    }
                                    ob = lo
                                }
                                let edge = g - offsets[ob]
                                let otherCount = counts[ob]
                                let other = balloons[ob]
                                if ob == bi {
                                    if !selfCollision { continue }
                                    let dist = other.ringDistance(v, edge)
                                    if dist <= 3 { continue }
                                } else {
                                    if excluded(bi, ob) { continue }
                                    if let ex = excludedVertices {
                                        if ex[ob].contains(edge) || ex[ob].contains(other.nextVertex[edge]) { continue }
                                    }
                                }
                                _ = otherCount
                                let otherPos = positionsOf[ob]
                                let a = otherPos[edge], cpt = otherPos[other.nextVertex[edge]]
                                let q = PolygonMath.closestPoint(on: a, cpt, to: p)
                                let d = q.distance(to: p)
                                if d <= capsuleRadius + margin + speedMargin[bi] + speedMargin[ob] {
                                    hits.append((ob, edge))
                                }
                            }
                        }
                    }
                    if hits.isEmpty { continue }
                    hits.sort { $0.balloon != $1.balloon ? $0.balloon < $1.balloon : $0.edge < $1.edge }
                    var runStart = 0
                    for k in 1...hits.count {
                        if k == hits.count || hits[k].balloon != hits[runStart].balloon {
                            out.append(ContactCandidate(vertexBalloon: bi, vertex: v, edgeBalloon: hits[runStart].balloon,
                                                        edges: hits[runStart..<k].map { $0.edge }))
                            runStart = k
                        }
                    }
                }
            }
        }
        return out
    }

    private var accum: [Vector2] = []
    private var accumShift: [Vector2] = []
    private var accumOffsets: [Int] = []

    /// 投影全部候选一轮（Jacobi累加）：每组取最近的边作为接触特征，法向与摩擦修正先累加到每个顶点，
    /// 再按`maxCorrection`限幅一次施加。多个邻球同时压同一顶点或同一条边时，逐个顺序施加会把该顶点在一个子步内搬走几厘米并撕开膜面。
    /// 速度处理：顶点沿修正方向的接近速度所对应的位移进入速度回算，其余当作搬运（非弹性接触，不注入速度）。
    public mutating func project(_ candidates: [ContactCandidate], balloons: [SoftBalloon], friction: Double, dt: Double) {
        let r = capsuleRadius
        if accumOffsets.count != balloons.count + 1 {
            accumOffsets = [Int](repeating: 0, count: balloons.count + 1)
        }
        for (i, b) in balloons.enumerated() { accumOffsets[i + 1] = accumOffsets[i] + b.vertexCount }
        let total = accumOffsets[balloons.count]
        if accum.count < total {
            accum = [Vector2](repeating: .zero, count: total)
            accumShift = [Vector2](repeating: .zero, count: total)
        }
        for i in 0..<total { accum[i] = .zero; accumShift[i] = .zero }
        var touched = false
        for c in candidates {
            let a = balloons[c.vertexBalloon]
            let b = balloons[c.edgeBalloon]
            let isSelf = c.vertexBalloon == c.edgeBalloon
            let p = a.positions[c.vertex]
            let nB = b.vertexCount
            _ = nB
            // 1. 最近特征
            var bestEdge = -1
            var bestT = 0.0
            var bestQ = Vector2.zero
            var bestDist = Double.infinity
            for e in c.edges {
                let pa = b.positions[e], pb = b.positions[b.nextVertex[e]]
                let ab = pb - pa
                let l2 = ab.lengthSquared
                if l2 < 1e-24 { continue }
                var t = (p - pa).dot(ab) / l2
                t = min(max(t, 0.0), 1.0)
                let q = pa + ab * t
                let d = q.distance(to: p)
                if d < bestDist {
                    bestDist = d
                    bestEdge = e
                    bestT = t
                    bestQ = q
                }
            }
            if bestEdge < 0 { continue }
            let e0 = bestEdge, e1 = b.nextVertex[bestEdge]
            let pa = b.positions[e0], pb = b.positions[e1]
            let ab = pb - pa
            let len = ab.length
            let outward = Vector2(x: ab.y / len, y: -ab.x / len)
            let dvec = p - bestQ
            // 2. 内外判定：垂足在边内用边法向；在端点用端点伪法向（相邻两边外法向平均）
            var featureNormal = outward
            if bestT <= 0 || bestT >= 1 {
                let k = bestT <= 0 ? e0 : e1
                let prev = b.positions[b.prevVertex[k]], next = b.positions[b.nextVertex[k]]
                let e = next - prev
                featureNormal = Vector2(x: e.y, y: -e.x).normalized(or: outward)
            }
            let t0 = bestT
            let side = dvec.dot(featureNormal)
            var n: Vector2
            var dist: Double
            if isSelf {
                dist = bestDist
                if dist > 1e-12 { n = dvec * (1.0 / dist) } else { n = featureNormal }
            } else if side >= 0 {
                dist = bestDist
                n = dist > 1e-12 ? dvec * (1.0 / dist) : featureNormal
            } else {
                dist = -bestDist
                n = featureNormal
            }
            // 推测式接触（需求方2026-09-16：notes受外力时两侧轮廓直接穿过去、且穿过之后再也回不来）。
            // 原来只在距离已经小于胶囊半径3 mm时才推，而一个顶点单子步最多能走25 mm
            // （速度上限6 m/s、子步1/240 s），那条3 mm的带子会被整个跨过去；一旦穿过，
            // 自碰撞的内外判定就翻了，接触反而把它们越推越远。
            // 这里按「这一子步的接近速度」预判：预计这一步就会压进去的，现在就开始推。
            // 修正量仍受`maxCorrection`约束，因此不会因为预判而一次搬很远。
            if speculative {
                let vP = a.velocities[c.vertex]
                let vE = b.velocities[e0] * (1.0 - t0) + b.velocities[e1] * t0
                let closing = (vP - vE).dot(n)
                if closing < 0 { dist = Swift.min(dist, dist + closing * dt) }
            }
            var pen = dist - r
            if pen >= 0 { continue }
            if -pen > maxCorrection { pen = -maxCorrection }
            let t = bestT
            let wP = 1.0 / a.masses[c.vertex]
            let wA = (1.0 - t) * (1.0 - t) / b.masses[e0]
            let wB = t * t / b.masses[e1]
            let wsum = wP + wA + wB
            if wsum <= 0 { continue }
            let lambda = -pen / wsum
            var dP = n * (lambda * wP)
            var dA = n * (-lambda * (1.0 - t) / b.masses[e0])
            var dB = n * (-lambda * t / b.masses[e1])
            // 库仑摩擦：切向相对位移限制在μ·|穿透|内
            if friction > 0 {
                let tan = Vector2(x: -n.y, y: n.x)
                let vEdge0 = b.velocities[e0] * (1.0 - t) + b.velocities[e1] * t
                let relT = (a.velocities[c.vertex] - vEdge0).dot(tan)
                let slide = relT * dt
                let maxSlide = friction * abs(pen)
                let corr: Double
                if friction.isInfinite || abs(slide) <= maxSlide {
                    corr = -slide
                } else {
                    corr = slide > 0 ? -maxSlide : maxSlide
                }
                let lamT = corr / wsum
                dP += tan * (lamT * wP)
                dA += tan * (-lamT * (1.0 - t) / b.masses[e0])
                dB += tan * (-lamT * t / b.masses[e1])
            }
            accum[accumOffsets[c.vertexBalloon] + c.vertex] += dP
            accum[accumOffsets[c.edgeBalloon] + e0] += dA
            accum[accumOffsets[c.edgeBalloon] + e1] += dB
            // 深穿透：抵消相对接近速度所需的部分进入速度回算，其余当作搬运；三个顶点用同一比例，动量守恒不受影响
            let vEdge = b.velocities[e0] * (1.0 - t) + b.velocities[e1] * t
            let approach = max(0.0, -(a.velocities[c.vertex] - vEdge).dot(n))
            let allowed = approach * dt
            if -pen > allowed {
                let f = (-pen - allowed) / -pen
                accumShift[accumOffsets[c.vertexBalloon] + c.vertex] += dP * f
                accumShift[accumOffsets[c.edgeBalloon] + e0] += dA * f
                accumShift[accumOffsets[c.edgeBalloon] + e1] += dB * f
            }
            touched = true
        }
        if !touched { return }
        // 3. 限幅施加（位移与搬运部分按同一比例缩放）
        for (bi, b) in balloons.enumerated() {
            let base = accumOffsets[bi]
            for v in 0..<b.vertexCount {
                let d = accum[base + v]
                let len = d.length
                if len <= 0 { continue }
                let scale = len > maxCorrection ? maxCorrection / len : 1.0
                b.displace(vertex: v, by: d * scale)
                let s = accumShift[base + v]
                if s.lengthSquared > 0 { b.shiftPrevious(vertex: v, by: s * scale) }
            }
        }
    }
}
