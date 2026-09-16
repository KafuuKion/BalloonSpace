import Foundation

// ===== Sources/BalloonCore/Attachments.swift =====

/// 软附着锚：气球边界顶点的固定归一化权重和。权重在附着瞬间由光标到各顶点的距离按高斯核确定，
/// 之后不变，因此锚点随气球形变与转动一起运动，等价于「刚体框架局部坐标」但天然跟随形变（算法设计5.8）。
public struct SoftAnchor: Equatable, Sendable {
    public var weights: [Double]

    public init(weights: [Double]) {
        self.weights = weights
    }

    /// 由世界点构造：σ = `sigmaFraction`×等效半径，权重归一化。
    public static func make(balloon: SoftBalloon, worldPoint: Vector2, sigmaFraction: Double = 0.3) -> SoftAnchor {
        let n = balloon.vertexCount
        var areaSum = 0.0
        for r in balloon.regions { areaSum += max(r.area, 0) }
        let radius = max((areaSum / Double.pi).squareRoot(), 1e-3)
        let sigma = max(sigmaFraction * radius, 1e-3)
        var w = [Double](repeating: 0, count: n)
        var sum = 0.0
        for i in 0..<n {
            let d2 = balloon.positions[i].distance(to: worldPoint)
            let v = exp(-0.5 * d2 * d2 / (sigma * sigma))
            w[i] = v
            sum += v
        }
        if sum <= 1e-300 {
            for i in 0..<n { w[i] = 1.0 / Double(n) }
        } else {
            for i in 0..<n { w[i] /= sum }
        }
        return SoftAnchor(weights: w)
    }

    /// 结中点锚（橡皮筋与共享粒子用）。
    public static func knotMidpoint(balloon: SoftBalloon) -> SoftAnchor {
        var w = [Double](repeating: 0, count: balloon.vertexCount)
        if let nz = balloon.nozzle {
            w[nz.knotA] = 0.5
            w[nz.knotB] = 0.5
        } else {
            for i in 0..<balloon.vertexCount { w[i] = 1.0 / Double(balloon.vertexCount) }
        }
        return SoftAnchor(weights: w)
    }

    public func position(in balloon: SoftBalloon) -> Vector2 {
        var p = Vector2.zero
        for i in 0..<weights.count where weights[i] != 0 { p += balloon.positions[i] * weights[i] }
        return p
    }

    public func velocity(in balloon: SoftBalloon) -> Vector2 {
        var v = Vector2.zero
        for i in 0..<weights.count where weights[i] != 0 { v += balloon.velocities[i] * weights[i] }
        return v
    }

    /// Σ w_i²/m_i（约束分母）。
    public func inverseMassSum(in balloon: SoftBalloon) -> Double {
        var s = 0.0
        for i in 0..<weights.count where weights[i] != 0 { s += weights[i] * weights[i] / balloon.masses[i] }
        return s
    }

    /// 沿方向`dir`以乘子`lambda`位移（Δp_i = w_i/m_i·λ·dir）。
    public func apply(lambda: Double, direction dir: Vector2, to balloon: SoftBalloon) {
        for i in 0..<weights.count where weights[i] != 0 {
            balloon.displace(vertex: i, by: dir * (lambda * weights[i] / balloon.masses[i]))
        }
    }
}

/// 点附着（抓住、贴住）：锚点硬约束到目标点；单点约束不锁定转动（Q23）。
public struct PointAttachment: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case grab
        case pin
    }
    public var balloonID: BalloonID
    public var kind: Kind
    public var anchor: SoftAnchor
    public var target: Vector2
    /// 锚点每秒最大追赶速度，m/s：光标跳变（如抓住瞬间或跨屏移动）时气球以有限速度跟上，而不是把附着处的顶点瞬移撕裂。
    public var maxFollowSpeed: Double = 10.0

    public init(balloonID: BalloonID, kind: Kind, anchor: SoftAnchor, target: Vector2) {
        self.balloonID = balloonID
        self.kind = kind
        self.anchor = anchor
        self.target = target
    }

    /// 投影：让锚点到达目标（单子步不超过`maxFollowSpeed·dt`），修正按刚体响应分摊到全部顶点：
    /// 把气球视为质量M、转动惯量I的刚体，在锚点施加冲量使锚点位移等于误差，得到整体平移加绕质心转动
    /// （算法设计5.8「刚体框架」）。局部形变由随后的形状匹配与惯性产生，而不是把附着处的几个顶点撕出去；
    /// 单点约束不锁定转动（Q23）。
    /// `brake`为1时精确跟随，小于1时按比例保留误差（需求方2026-09-16的「静默渐进阻碍」）：
    /// 把气球拖向屏幕边缘这类退无可退的地方时，继续精确跟随只会把它压塌；这里让被拖的点逐渐跟不上，
    /// 但**不解除拖拽**，光标位置也不动，用户之后往正常范围移动时立刻恢复精确跟随。
    public func project(balloon: SoftBalloon, dt: Double, brake: Double = 1.0) {
        let p = anchor.position(in: balloon)
        var e = (target - p) * Swift.min(Swift.max(brake, 0), 1)
        let len = e.length
        if len < 1e-12 { return }
        let maxStep = maxFollowSpeed * dt
        // 超过单步上限的部分按搬运处理（同步移动子步起点），否则每子步都会把上限位移换成速度增量而无限加速
        var teleport = false
        if len > maxStep {
            e = e * (maxStep / len)
            teleport = true
        }
        if kind == .grab {
            // 抓住只做整体平移，不带转动（决策90）：带转动的刚体响应会与「被按出的凹坑改变最佳刚体拟合」
            // 形成传送带，抓取每子步补偿一点转动，按住不放时气球绕锚点越转越远（本机实测4 s转出0.6 rad）。
            // 气球仍然可以被其他物理（阻力、碰撞、附着）转动，只是抓取本身不再拧它。
            for i in 0..<balloon.vertexCount {
                balloon.displace(vertex: i, by: e)
                if teleport { balloon.shiftPrevious(vertex: i, by: e) }
            }
            return
        }
        PointAttachment.applyRigidResponse(error: e, at: p, to: balloon, asTeleport: teleport)
    }

    /// 在点`at`施加使该点位移为`error`的刚体位移场：Δp_i = δ + ω·perp(p_i - com)。`asTeleport`时不改变速度。
    /// - Parameter spinAsTeleport: 转动分量当作搬运（同步移动子步起点，不进入速度回算）。抓住时用：
    ///   抓取每子步都要把锚点拉回光标，这个修正带杠杆臂，转动分量会持续注入角动量，
    ///   按住不放时气球会绕锚点慢慢转（按住加力2 s转过约0.6 rad、质心沿圆弧走出120 mm，本机实测；决策90）。
    ///   平移分量仍然进速度，快速拖动后松手照样能把气球甩出去。
    static func applyRigidResponse(error e: Vector2, at point: Vector2, to balloon: SoftBalloon,
                                   asTeleport: Bool = false, spinAsTeleport: Bool = false) {
        let n = balloon.vertexCount
        var mass = 0.0
        var com = Vector2.zero
        for i in 0..<n {
            mass += balloon.masses[i]
            com += balloon.positions[i] * balloon.masses[i]
        }
        if mass <= 0 { return }
        com *= 1.0 / mass
        var inertia = 0.0
        for i in 0..<n { inertia += balloon.masses[i] * (balloon.positions[i] - com).lengthSquared }
        let r = point - com
        let rp = r.perpendicular
        // K = (1/M)·I₂ + (1/I)·rp·rpᵀ；解 j = K⁻¹ e
        let invM = 1.0 / mass
        let invI = inertia > 1e-18 ? 1.0 / inertia : 0.0
        let k11 = invM + invI * rp.x * rp.x
        let k12 = invI * rp.x * rp.y
        let k22 = invM + invI * rp.y * rp.y
        let det = k11 * k22 - k12 * k12
        if abs(det) < 1e-30 { return }
        let j = Vector2(x: (k22 * e.x - k12 * e.y) / det, y: (-k12 * e.x + k11 * e.y) / det)
        let delta = j * invM
        let omega = invI * r.cross(j)
        for i in 0..<n {
            let spin = (balloon.positions[i] - com).perpendicular * omega
            let d = delta + spin
            balloon.displace(vertex: i, by: d)
            if asTeleport {
                balloon.shiftPrevious(vertex: i, by: d)
            } else if spinAsTeleport {
                balloon.shiftPrevious(vertex: i, by: spin)
            }
        }
    }
}

/// 橡皮筋（Q28）：单向距离约束，超过自然长度才起作用；刚度k（N/m）作为XPBD柔度1/k。
public struct RubberBand: Equatable, Sendable {
    public enum Endpoint: Equatable, Sendable {
        case balloon(BalloonID)
        /// 窗口局部坐标：相对窗口矩形原点的偏移（米）。
        case window(id: Int, localOffset: Vector2)
    }
    public var id: Int
    public var balloonA: BalloonID
    public var endpoint: Endpoint
    public var restLength: Double
    public var stiffness: Double

    /// 投影一根橡皮筋。`pB`为另一端世界坐标（气球端由调用方给出锚），`anchorB`/`balloonB`为nil时另一端视为无限质量（窗口）。
    public func project(balloonA a: SoftBalloon, anchorA: SoftAnchor, balloonB b: SoftBalloon?, anchorB: SoftAnchor?,
                        fixedPoint: Vector2?, dt: Double) {
        let pA = anchorA.position(in: a)
        let pB: Vector2
        if let b, let anchorB {
            pB = anchorB.position(in: b)
        } else if let fixedPoint {
            pB = fixedPoint
        } else {
            return
        }
        let d = pA - pB
        let len = d.length
        if len <= restLength || len < 1e-12 { return }
        let c = len - restLength
        let n = d * (1.0 / len)
        var wsum = anchorA.inverseMassSum(in: a)
        if let b, let anchorB { wsum += anchorB.inverseMassSum(in: b) }
        let alpha = stiffness > 0 ? 1.0 / stiffness : 0.0
        let denom = wsum + alpha / (dt * dt)
        if denom <= 0 { return }
        let lambda = -c / denom
        anchorA.apply(lambda: lambda, direction: n, to: a)
        if let b, let anchorB { anchorB.apply(lambda: -lambda, direction: n, to: b) }
    }
}

/// 「永远在一起」共享气嘴粒子（Q11）：成员气球的结顶点每子步投影到同一点（质量加权），等价于把它们合并为一个质量相加的粒子。
public final class SharedNozzleNode {
    public private(set) var members: [BalloonID]
    /// 合并过程的最大接近速度，m/s：绑定时相距很远的结顶点按此速度靠拢（按「大幅变更过渡时长」由初始距离折算，下限0.2），
    /// 到齐后成为硬约束；避免绑定瞬间把气嘴顶点瞬移半屏。
    public private(set) var maxApproachSpeed: Double = .infinity
    public private(set) var isMerged: Bool = false

    public init(members: [BalloonID]) {
        self.members = members
    }

    /// 由当前结顶点分散程度设定接近速度（`duration`为过渡时长）。
    public func arm(balloons: [BalloonID: SoftBalloon], duration: Double) {
        let c = position(balloons: balloons)
        var spread = 0.0
        for id in members {
            guard let b = balloons[id], let nz = b.nozzle else { continue }
            spread = max(spread, b.positions[nz.knotA].distance(to: c), b.positions[nz.knotB].distance(to: c))
        }
        maxApproachSpeed = max(spread / max(duration, 1e-3), 0.2)
        isMerged = spread < 1e-3
    }

    public func remove(_ id: BalloonID) {
        members.removeAll { $0 == id }
    }

    /// 合并粒子的总质量，kg。
    public func mass(balloons: [BalloonID: SoftBalloon]) -> Double {
        var m = 0.0
        for id in members {
            guard let b = balloons[id], let nz = b.nozzle else { continue }
            m += b.masses[nz.knotA] + b.masses[nz.knotB]
        }
        return m
    }

    /// 投影：所有成员结顶点移向质量加权平均点。未到齐时整只气球每子步最多平移`maxApproachSpeed·dt`（当作搬运，不注入速度；
    /// 只搬结顶点会被本体膜边拉回而原地振荡），到齐后结顶点重合并统一为质量加权平均速度（共享粒子语义）。
    public func project(balloons: [BalloonID: SoftBalloon], dt: Double) {
        var mSum = 0.0
        var c = Vector2.zero
        for id in members {
            guard let b = balloons[id], let nz = b.nozzle else { continue }
            for v in [nz.knotA, nz.knotB] {
                let m = b.masses[v]
                mSum += m
                c += b.positions[v] * m
            }
        }
        if mSum <= 0 { return }
        c *= 1.0 / mSum
        let maxStep = maxApproachSpeed * dt
        var allClose = true
        var vSum = Vector2.zero
        for id in members {
            guard let b = balloons[id], let nz = b.nozzle else { continue }
            for v in [nz.knotA, nz.knotB] {
                vSum += (b.positions[v] - b.previousPositions[v]) * (b.masses[v] / dt)
            }
        }
        let vMean = vSum * (1.0 / mSum)
        for id in members {
            guard let b = balloons[id], let nz = b.nozzle else { continue }
            let knotMid = (b.positions[nz.knotA] + b.positions[nz.knotB]) * 0.5
            let d = c - knotMid
            let len = d.length
            if isMerged || len <= maxStep {
                for v in [nz.knotA, nz.knotB] { b.teleport(vertex: v, to: c, velocity: vMean, dt: dt) }
            } else {
                allClose = false
                let step = d * (maxStep / len)
                for v in 0..<b.vertexCount { b.shiftPrevious(vertex: v, by: step) }
                b.translate(by: step)
            }
        }
        if allClose { isMerged = true }
    }

    /// 当前共享点位置（成员结顶点的质量加权平均）。
    public func position(balloons: [BalloonID: SoftBalloon]) -> Vector2 {
        var mSum = 0.0
        var c = Vector2.zero
        for id in members {
            guard let b = balloons[id], let nz = b.nozzle else { continue }
            for v in [nz.knotA, nz.knotB] {
                let m = b.masses[v]
                mSum += m
                c += b.positions[v] * m
            }
        }
        return mSum > 0 ? c * (1.0 / mSum) : .zero
    }
}

// ===== Sources/BalloonCore/BalloonMeshBuffers.swift =====

/// 渲染几何层（开发指引10.2）：由`BalloonSnapshot`与其`balloonmesh`资产生成每帧顶点缓冲与固定索引缓冲。
/// 内部顶点由均值坐标从当前边界顶点生成；逐顶点λ做喉道插值（快照已含）与λ_max截断；有窗口接触法向的边界顶点做
/// 窗口矩形外投影（开发指引3.2第12条）。模块开发agent的Metal着色器只消费这里的缓冲。
public struct BalloonMeshBuffers: Equatable, Sendable {
    /// 每顶点数据（边界顶点在前，内部顶点在后，与资产`interior.triangles`的编号一致）。
    public struct Vertex: Equatable, Sendable {
        /// 世界坐标，米。
        public var position: SIMD2<Float>
        public var uv: SIMD2<Float>
        /// 拉伸比（已截断到λ_max）。
        public var lambda: Float
        /// 到边界的归一化距离（边界0）。
        public var boundaryDistance: Float
        /// 所属区域的s_key（内部顶点取权重最大的边界顶点所属区域）。
        public var regionShape: Float

        public init(position: SIMD2<Float>, uv: SIMD2<Float>, lambda: Float, boundaryDistance: Float, regionShape: Float) {
            self.position = position
            self.uv = uv
            self.lambda = lambda
            self.boundaryDistance = boundaryDistance
            self.regionShape = regionShape
        }
    }

    public var vertices: [Vertex]
    /// 固定三角索引（每3个一组，逆时针）。
    public var indices: [UInt32]
    public var balloonID: BalloonID
    public var layer: BalloonLayer

    /// 固定索引缓冲，一个资产只需建一次。
    public static func indexBuffer(for asset: BalloonMeshAsset) -> [UInt32] {
        var out: [UInt32] = []
        out.reserveCapacity(asset.interior.triangles.count * 3)
        for t in asset.interior.triangles { for k in t { out.append(UInt32(k)) } }
        return out
    }

    /// 每帧顶点缓冲。`windows`用于对接触顶点做矩形外投影；`indices`可传入缓存的索引缓冲。
    public static func build(snapshot b: BalloonSnapshot, asset: BalloonMeshAsset, windows: [WindowObstacle],
                             indices: [UInt32]? = nil) -> BalloonMeshBuffers {
        let n = asset.vertexCount
        precondition(b.vertices.count == n, "snapshot vertex count must match the asset")
        var boundary = b.vertices
        // 窗口矩形外投影：把仍在窗口内的接触顶点沿接触法向推到边界之外
        if !windows.isEmpty {
            var windowByID: [Int: WindowObstacle] = [:]
            for w in windows { windowByID[w.id] = w }
            for c in b.contactNormals {
                guard let wid = c.windowID, let w = windowByID[wid], c.vertex < n else { continue }
                let p = Vector2(x: Double(boundary[c.vertex].x), y: Double(boundary[c.vertex].y))
                let (d, _) = w.sdf.evaluate(p)
                if d < 0 {
                    let nrm = Vector2(x: Double(c.normal.x), y: Double(c.normal.y))
                    let q = p + nrm * (-d + 1e-4)
                    boundary[c.vertex] = SIMD2(Float(q.x), Float(q.y))
                }
            }
        }
        let lambdaMax = Float(asset.lambdaMax)
        var regionOfVertex = [Int](repeating: 0, count: n)
        for (ri, ch) in asset.chambers.enumerated() { for v in ch.vertexIDs { regionOfVertex[v] = ri } }
        for (ti, th) in asset.throats.enumerated() { for v in th.vertexIDs { regionOfVertex[v] = asset.chambers.count + ti } }
        var verts: [Vertex] = []
        verts.reserveCapacity(n + asset.interior.interiorPoints.count)
        for i in 0..<n {
            let ri = regionOfVertex[i]
            let s = ri < b.regionShape.count ? b.regionShape[ri] : 0
            verts.append(Vertex(position: boundary[i], uv: SIMD2(Float(asset.interior.uv[i].x), Float(asset.interior.uv[i].y)),
                                lambda: min(b.lambdaPerVertex[i], lambdaMax), boundaryDistance: Float(asset.interior.boundaryDistance[i]),
                                regionShape: s))
        }
        for (k, w) in asset.interior.meanValueWeights.enumerated() {
            var p = SIMD2<Float>(0, 0)
            var lam: Float = 0
            var bestW = -Double.infinity
            var bestRegion = 0
            for (idx, wt) in zip(w.indices, w.weights) {
                let f = Float(wt)
                p += boundary[idx] * f
                lam += min(b.lambdaPerVertex[idx], lambdaMax) * f
                if wt > bestW { bestW = wt; bestRegion = regionOfVertex[idx] }
            }
            let gi = n + k
            let s = bestRegion < b.regionShape.count ? b.regionShape[bestRegion] : 0
            verts.append(Vertex(position: p, uv: SIMD2(Float(asset.interior.uv[gi].x), Float(asset.interior.uv[gi].y)),
                                lambda: min(max(lam, 1), lambdaMax), boundaryDistance: Float(asset.interior.boundaryDistance[gi]),
                                regionShape: s))
        }
        return BalloonMeshBuffers(vertices: verts, indices: indices ?? indexBuffer(for: asset), balloonID: b.id, layer: b.layer)
    }
}

// ===== Sources/BalloonCore/BalloonRenderMesh.swift =====

/// 渲染阶段的轮廓细分（指引4.1决策65、72；资产审核通过的前提）：外环按Catmull-Rom插入点，
/// 掩盖96顶点的点距、扇区边界的微小折点与未充气形态颈根带末端的折角。
///
/// 拓扑做法：Catmull-Rom是插值样条，原顶点仍在曲线上，因此只需把每条边界边所属的那一个三角形按插入点数拆开
/// （1个插入点拆成2个三角形，3个插入点拆成4个），不产生重叠也不留缝；内部三角形完全不动。
/// 用「细分后的环另起一圈、与原环之间补裙边」的做法会在凹处自重叠，半透明填充会出现双重混合。
public struct BalloonRenderMesh: Sendable {
    /// 一个插入点的来源：Catmull-Rom的四个控制点（均为边界顶点编号）与参数t。
    public struct InsertedPoint: Equatable, Sendable {
        public var p0: Int
        public var p1: Int
        public var p2: Int
        public var p3: Int
        public var t: Float
    }

    /// 细分级别：0为不细分，1为每边插1点，2为每边插3点。
    public let level: Int
    /// 边界顶点数（与资产一致）。
    public let boundaryCount: Int
    /// 内部顶点数。
    public let interiorCount: Int
    /// 插入点（编号从`boundaryCount + interiorCount`起，与`BalloonMeshBuffers.vertices`拼接后即为完整顶点表）。
    public let inserted: [InsertedPoint]
    /// 拆分后的三角索引（逆时针）。
    public let indices: [UInt32]
    /// 各环在边界顶点里的起止（平滑要按环做）。
    public let loops: [LoopInfo]

    public var vertexCount: Int { boundaryCount + interiorCount + inserted.count }

    /// 由资产构建（每个资产一次）。`level`超出0到2时截断。
    public static func build(asset: BalloonMeshAsset, level: Int = 1) -> BalloonRenderMesh {
        let lv = Swift.max(0, Swift.min(2, level))
        let n = asset.vertexCount
        let interior = asset.interior.interiorPoints.count
        let base = BalloonMeshBuffers.indexBuffer(for: asset)
        if lv == 0 {
            return BalloonRenderMesh(level: 0, boundaryCount: n, interiorCount: interior, inserted: [], indices: base,
                                     loops: asset.loops.isEmpty ? [LoopInfo(kind: .outer, start: 0, count: n)] : asset.loops)
        }
        let perEdge = lv == 1 ? 1 : 3
        // 有向边到三角形的映射（边界边只会出现在一个三角形里，且方向与环一致）
        var triangleOfEdge: [Int64: Int] = [:]
        triangleOfEdge.reserveCapacity(base.count)
        for t in 0..<(base.count / 3) {
            let a = Int(base[3 * t]), b = Int(base[3 * t + 1]), c = Int(base[3 * t + 2])
            triangleOfEdge[key(a, b)] = t
            triangleOfEdge[key(b, c)] = t
            triangleOfEdge[key(c, a)] = t
        }
        let loops = asset.loops.isEmpty
            ? [LoopInfo(kind: .outer, start: 0, count: n)]
            : asset.loops
        var inserted: [InsertedPoint] = []
        inserted.reserveCapacity(n * perEdge)
        // 每条边界边的插入点编号
        var pointsOfEdge: [Int64: [Int]] = [:]
        for loop in loops where loop.count >= 3 {
            for k in 0..<loop.count {
                let i = loop.start + k
                let j = loop.start + (k + 1) % loop.count
                guard triangleOfEdge[key(i, j)] != nil else { continue }
                let p0 = loop.start + (k - 1 + loop.count) % loop.count
                let p3 = loop.start + (k + 2) % loop.count
                var ids: [Int] = []
                for s in 1...perEdge {
                    let t = Float(s) / Float(perEdge + 1)
                    ids.append(n + interior + inserted.count)
                    inserted.append(InsertedPoint(p0: p0, p1: i, p2: j, p3: p3, t: t))
                }
                pointsOfEdge[key(i, j)] = ids
            }
        }
        // 逐三角形重建：把它每条边上的插入点按序插进多边形，再从第一个顶点扇形三角化。
        // 一个三角形可能有两条甚至三条边界边（耳三角形），逐边替换会漏掉其中一条。
        var indices: [UInt32] = []
        indices.reserveCapacity(base.count + inserted.count * 3)
        for t in 0..<(base.count / 3) {
            let tri = [Int(base[3 * t]), Int(base[3 * t + 1]), Int(base[3 * t + 2])]
            var polygon: [Int] = []
            for e in 0..<3 {
                polygon.append(tri[e])
                if let ids = pointsOfEdge[key(tri[e], tri[(e + 1) % 3])] { polygon.append(contentsOf: ids) }
            }
            if polygon.count == 3 {
                indices.append(contentsOf: polygon.map { UInt32($0) })
                continue
            }
            for s in 1..<(polygon.count - 1) {
                indices.append(UInt32(polygon[0]))
                indices.append(UInt32(polygon[s]))
                indices.append(UInt32(polygon[s + 1]))
            }
        }
        return BalloonRenderMesh(level: lv, boundaryCount: n, interiorCount: interior, inserted: inserted,
                                 indices: indices, loops: loops)
    }

    @inline(__always)
    private static func key(_ a: Int, _ b: Int) -> Int64 { Int64(a) << 32 | Int64(UInt32(bitPattern: Int32(b))) }

    /// 轮廓预平滑（决策72）：Catmull-Rom是插值样条、会穿过折角顶点，单靠细分去不掉「颈根带末端的宽度折角」。
    /// 先对边界顶点做一遍轻微的拉普拉斯平滑（p ← p + w·(前 + 后 - 2p)/2），折角被削平、光滑处几乎不动
    /// （平滑量正比于该处的矢高，圆弧上只有零点几毫米）。只作用于渲染用的副本，物理位置不受影响。
    public func smoothBoundary(_ vertices: inout [BalloonMeshBuffers.Vertex], from base: Int = 0,
                               passes: Int, weight: Float) {
        guard passes > 0, weight > 0, vertices.count >= base + boundaryCount else { return }
        var buffer = [SIMD2<Float>](repeating: .zero, count: boundaryCount)
        for _ in 0..<passes {
            for loop in loops where loop.count >= 3 {
                for k in 0..<loop.count {
                    let i = loop.start + k
                    let p = loop.start + (k - 1 + loop.count) % loop.count
                    let q = loop.start + (k + 1) % loop.count
                    let mid = (vertices[base + p].position + vertices[base + q].position) * 0.5
                    buffer[i] = vertices[base + i].position + (mid - vertices[base + i].position) * weight
                }
            }
            for loop in loops where loop.count >= 3 {
                for k in 0..<loop.count { vertices[base + loop.start + k].position = buffer[loop.start + k] }
            }
        }
    }

    /// 把插入点追加到每帧顶点表后面：位置按Catmull-Rom，其余属性（uv、λ、到边界距离、s_key）按t线性插值。
    /// 透明度在着色器里由λ算出（t = t0/λ²），因此这里插值λ即可（决策65要求「按弧长插值λ与透明度」）。
    public func appendInserted(to vertices: inout [BalloonMeshBuffers.Vertex], from base: Int = 0) {
        guard !inserted.isEmpty else { return }
        vertices.reserveCapacity(vertices.count + inserted.count)
        for ip in inserted {
            let a = vertices[base + ip.p0].position, b = vertices[base + ip.p1].position
            let c = vertices[base + ip.p2].position, d = vertices[base + ip.p3].position
            let t = ip.t
            let t2 = t * t, t3 = t2 * t
            let c0: SIMD2<Float> = b * 2
            let c1: SIMD2<Float> = c - a
            let c2: SIMD2<Float> = a * 2 - b * 5 + c * 4 - d
            let c3: SIMD2<Float> = b * 3 - a - c * 3 + d
            let pos: SIMD2<Float> = (c0 + c1 * t + c2 * t2 + c3 * t3) * 0.5
            let v1 = vertices[base + ip.p1], v2 = vertices[base + ip.p2]
            vertices.append(BalloonMeshBuffers.Vertex(
                position: pos,
                uv: v1.uv + (v2.uv - v1.uv) * t,
                lambda: v1.lambda + (v2.lambda - v1.lambda) * t,
                boundaryDistance: 0,
                regionShape: v1.regionShape + (v2.regionShape - v1.regionShape) * t))
        }
    }
}

// ===== Sources/BalloonCore/ContactSolver.swift =====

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

// ===== Sources/BalloonCore/DefaultDerivation.swift =====

/// 以12英寸圆形气球为基准推导应用默认值。与`scripts/physics/derive_defaults.py`逐式对应，
/// 单元测试用`data/physics/derived-defaults.json`核对。所有体积口径见算法设计第3节。
public struct DerivedDefaults: Equatable, Sendable {
    /// 标准状态球体体积，m³。
    public var standardVolume: Double
    /// 未拉伸半径r0 = r_std/λ_std，m。
    public var unstretchedRadius: Double
    /// 标准状态内外压差，Pa。
    public var standardOverpressure: Double
    /// 标准状态气体量，mol。
    public var standardMoles: Double
    /// 极限状态体积，m³。
    public var maxVolume: Double
    /// 极限状态参考压差（λ_max×0.985处），Pa。
    public var maxOverpressureReference: Double
    /// 极限状态气体量，mol。
    public var maxMoles: Double
    /// 单次充气量，m³（环境压强口径）。
    public var singleInflateVolume: Double
    /// 单次放气量，m³。
    public var singleDeflateVolume: Double
    /// 球皮自然漏气速率，m³/s。
    public var skinLeakRate: Double
    /// 气嘴自然漏气速率，m³/s。
    public var nozzleLeakRate: Double
    /// 自动充气速率，m³/s。
    public var autoInflateRate: Double
    /// 过充恢复速率滑块为100时的速率，m³/s。
    public var overInflationRecoveryRateAt100: Double
    /// 压力曲线峰值（λ，Pa）。
    public var pressurePeak: (lambda: Double, pressure: Double)
    /// 压力曲线谷值（λ，Pa）。
    public var pressureDip: (lambda: Double, pressure: Double)

    public static func == (lhs: DerivedDefaults, rhs: DerivedDefaults) -> Bool {
        lhs.standardMoles == rhs.standardMoles && lhs.maxMoles == rhs.maxMoles
    }

    /// 摩尔数换算为环境条件下的体积，m³。
    public static func ambientVolume(moles: Double, pressure: Double = PhysicsConstants.standardAtmosphere) -> Double {
        moles * PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature / pressure
    }

    /// 环境条件下的体积换算为摩尔数。
    public static func moles(ambientVolume: Double, pressure: Double = PhysicsConstants.standardAtmosphere) -> Double {
        pressure * ambientVolume / (PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature)
    }

    /// 需求口径：20次充气到标准、20次放气到未充气、1小时漏光、30秒自动充到标准、过充恢复100为0.2秒。
    public static func derive(law: LatexLaw = .calibrated,
                              lambdaStd: Double = BalloonCalibration.lambdaStd,
                              pressure: Double = PhysicsConstants.standardAtmosphere) -> DerivedDefaults {
        let rt = PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature
        let rStd = PhysicsConstants.standardDiameter / 2.0
        let vStd = 4.0 / 3.0 * Double.pi * rStd * rStd * rStd
        let r0 = rStd / lambdaStd
        let dpStd = law.sphereOverpressure(lambda: lambdaStd, r0: r0)
        let nStd = (pressure + dpStd) * vStd / rt
        let rMax = r0 * law.lambdaMax
        let vMax = 4.0 / 3.0 * Double.pi * rMax * rMax * rMax
        let dpMaxRef = law.sphereOverpressure(lambda: law.lambdaMax * 0.985, r0: r0)
        let nMax = (pressure + dpMaxRef) * vMax / rt
        let ambientStd = ambientVolume(moles: nStd, pressure: pressure)

        // 峰谷检测：与脚本一致，步长0.005，从1.005扫到λ_max之前
        var peak = (lambda: 0.0, pressure: 0.0)
        var dip = (lambda: 0.0, pressure: 0.0)
        var samples: [(Double, Double)] = []
        let count = Int((law.lambdaMax - 1.0) / 0.005) - 1
        for i in 1..<max(count, 3) {
            let lam = 1.0 + Double(i) * 0.005
            samples.append((lam, law.sphereOverpressure(lambda: lam, r0: r0)))
        }
        var foundPeak = false
        for i in 1..<(samples.count - 1) {
            let a = samples[i - 1].1, b = samples[i].1, c = samples[i + 1].1
            if !foundPeak && b > a && b >= c {
                peak = (samples[i].0, b)
                foundPeak = true
            } else if foundPeak && dip.lambda == 0 && b < a && b <= c {
                dip = (samples[i].0, b)
            }
        }

        return DerivedDefaults(
            standardVolume: vStd,
            unstretchedRadius: r0,
            standardOverpressure: dpStd,
            standardMoles: nStd,
            maxVolume: vMax,
            maxOverpressureReference: dpMaxRef,
            maxMoles: nMax,
            singleInflateVolume: ambientStd / 20.0,
            singleDeflateVolume: ambientStd / 20.0,
            skinLeakRate: ambientStd / 3600.0,
            nozzleLeakRate: ambientStd / 3600.0,
            autoInflateRate: ambientStd / 30.0,
            overInflationRecoveryRateAt100: ambientVolume(moles: nMax - nStd, pressure: pressure) / 0.2,
            pressurePeak: peak,
            pressureDip: dip
        )
    }
}

// ===== Sources/BalloonCore/GasEnvironment.swift =====

/// 环境介质状态：压强、密度、温度、重力。全部SI。
public struct GasEnvironment: Equatable, Sendable {
    /// 环境压强p_env，Pa，允许为0。
    public var pressure: Double
    /// 环境介质密度ρ_env，kg/m³。
    public var density: Double
    /// 温度，K。
    public var temperature: Double
    /// 重力加速度向量，m/s²。默认(0, -g)。负重力设置由调用方翻转。
    public var gravity: Vector2

    public init(pressure: Double, density: Double, temperature: Double = PhysicsConstants.environmentTemperature,
                gravity: Vector2 = Vector2(x: 0, y: -PhysicsConstants.standardGravity)) {
        self.pressure = pressure
        self.density = density
        self.temperature = temperature
        self.gravity = gravity
    }

    /// 20°C、1 atm空气。
    public static let standardAir = GasEnvironment(
        pressure: PhysicsConstants.standardAtmosphere,
        density: PhysicsConstants.airDensityStandard
    )

    /// 由介质种类与压强构造，密度按理想气体律或液体常数。
    public static func make(medium: GasSpecies, pressure: Double, gravity: Double = PhysicsConstants.standardGravity) -> GasEnvironment {
        GasEnvironment(
            pressure: pressure,
            density: medium.environmentDensity(pressure: pressure, temperature: PhysicsConstants.environmentTemperature),
            gravity: Vector2(x: 0, y: -gravity)
        )
    }

    /// R·T，J/mol。
    public var rt: Double { PhysicsConstants.gasConstant * temperature }
}

/// 软体求解的运行参数（每子步不变的部分）。
public struct SolverOptions: Equatable, Sendable {
    /// 形状匹配每子步推进比例β。
    public var shapeMatchingBeta: Double = 0.05
    /// 重力开关（试验与调试用）。
    public var gravityEnabled: Bool = true
    /// 浮力开关。
    public var buoyancyEnabled: Bool = true
    /// 阻力开关。
    public var dragEnabled: Bool = true
    /// 阻力系数。
    public var dragCoefficient: Double = PhysicsConstants.dragCoefficientSphere
    /// 附加质量系数。
    public var addedMassCoefficient: Double = PhysicsConstants.addedMassCoefficientSphere
    /// 张力缩放k(s)（柔软程度滑块）；0表示零张力模式。
    public var tensionScale: Double = 1.0
    /// 速度每秒保留比例（Q29：0.4，即0.985^60）；1.0为不加阻尼（参考试验用）。
    public var velocityRetentionPerSecond: Double = 1.0
    /// 逐边长度相对未拉伸长度的硬上限（需求方2026-09-16：避免局部被拉到不真实的长度）。
    /// 默认无限大，参考试验因此逐位不变；世界按产品值注入。约束系统在重载荷下解不完，
    /// 个别边会被拉到λ二三十（口径见决策95），观感是球皮被扯出一条线。
    public var maxEdgeStretch: Double = .infinity
    /// 顶点速度上限，m/s（需求方2026-09-16：避免瞬移）。默认无限大，参考试验因此逐位不变；世界按产品值注入。
    /// 气球本身是轻的、受阻力限制的，正常运动远低于这个量级（挤压回弹的峰值只有0.58 m/s）；
    /// 会冲到十几二十米每秒的只有「窗口突然压上来」这类瞬态，观感就是瞬移。
    public var maxVertexSpeed: Double = .infinity
    /// 腔面积约束开关（默认开；资产管线的未充气松弛只用膜边与弯曲平滑时关闭）。
    public var areaConstraintEnabled: Bool = true
    /// 腔面积约束单子步每顶点最大修正位移，m（无限大为不限制，参考试验用）。密排深度重叠时面积误差可达一半，
    /// 一次投影会把每个顶点推出几厘米并与接触互相拉扯到发散；限幅后面积在多个子步内恢复，正常运行时远不触及。
    public var maxAreaCorrection: Double = .infinity
    /// 膜张力弯曲约束的强度倍率（决策79）：0为关闭（参考试验与资产管线的松弛路径保持v1.3口径），
    /// 1为按膜线张力F = 2T(λ_eq)·D标定。见`SoftBalloon.projectMembraneBending`与Q44。
    public var membraneBendingScale: Double = 0
    /// 膜跨度与弯曲约束单子步每顶点最大修正位移，m。深度重叠或窗口突跳时目标与当前形状可能相差几厘米，
    /// 不限幅会在一个子步内把顶点甩出去。
    public var maxBendingCorrection: Double = 0.03
    /// 膜约束求解器（决策80）：`.iterative`为多尺度Jacobi扫掠（决策79），`.implicit`为带状Cholesky直接解。
    /// 膜子系统的求解方式。`implicitArea`把腔面积作为硬约束行并入同一线性系统（决策97，首发后的求解器探索）。
    public enum MembraneSolver: String, Equatable, Sendable { case iterative, implicit, implicitArea }
    public var membraneSolver: MembraneSolver = .iterative
    /// 隐式解组装的最大跨度（决策97）：0表示与迭代版同样用全部跨度。带宽为4×跨度+1，
    /// 因此这是「刚度对每子步耗时」的旋钮：单尺度算子是高通的，宽凹坑是它的慢模态，必须有粗跨度才压得住。
    public var implicitMaxStride: Int = 0
    /// 迭代求解器每子步的扫掠次数（一次扫掠 = 由粗到细走一遍全部跨度）。
    public var membraneIterations: Int = 4
    /// 同一跨度内Jacobi累加后施加的欠松弛系数。
    public var membraneRelax: Double = 0.3
    /// 修正中当作搬运（同步移动子步起点、不进入速度回算）的比例，相当于给膜的形变模态加阻尼。
    public var membraneTransport: Double = 0.25
    /// 形状匹配也扣掉转动分量（决策88）：设计5.5只扣了平移，转动「靠阻尼」。膜变硬、力度到物理量级之后，
    /// 持续偏心的形变会逐子步注入角动量，按压时气球会自旋。默认false保持参考试验逐位不变，世界设true。
    public var removeShapeMatchingSpin: Bool = false
    /// 交界死区，相对目标跨度长度：气嘴与喉道交界附近关键形态与平衡形态有毫米级差异，容忍这个比例内的偏差。
    public var membraneDeadBand: Double = 0.25

    public init() {}
}

/// 半平面墙：满足n·x ≥ offset为自由区。用于屏幕边界与试验中的墙。
public struct HalfPlaneWall: Equatable, Sendable {
    public var normal: Vector2
    public var offset: Double
    public var velocity: Vector2
    public var friction: Double

    public init(normal: Vector2, offset: Double, velocity: Vector2 = .zero, friction: Double = 0.6) {
        self.normal = normal
        self.offset = offset
        self.velocity = velocity
        self.friction = friction
    }
}

// ===== Sources/BalloonCore/GasNetwork.swift =====

/// 腔内容物的物种向量记账（算法设计5.2）：四种气体的摩尔数与液体体积。
public struct GasMixture: Equatable, Codable, Sendable {
    /// 气体物种顺序（`moles`下标）。
    public static let gases: [GasSpecies] = [.air, .helium, .hydrogen, .carbonDioxide]

    public var moles: [Double]
    /// 液体体积V_liq，m³。
    public var liquidVolume: Double

    public init() {
        moles = [0, 0, 0, 0]
        liquidVolume = 0
    }

    public init(species: GasSpecies, moles n: Double) {
        self.init()
        add(species: species, moles: n)
    }

    public static func index(of species: GasSpecies) -> Int? {
        gases.firstIndex(of: species)
    }

    public var totalMoles: Double { moles.reduce(0.0, +) }
    public var isEmpty: Bool { totalMoles <= 0 && liquidVolume <= 0 }

    /// 混合摩尔质量；无气体时取空气值（只影响零气量时的质量份额，为0）。
    public var meanMolarMass: Double {
        let n = totalMoles
        if n <= 0 { return PhysicsConstants.molarMassAir }
        var m = 0.0
        for (i, s) in GasMixture.gases.enumerated() { m += moles[i] * s.molarMass }
        return m / n
    }

    /// 摩尔数最大的物种；只有液体时为液态水；空时为空气。
    public var dominantSpecies: GasSpecies {
        let n = totalMoles
        if n <= 0 { return liquidVolume > 0 ? .liquidWater : .air }
        var best = 0
        for i in 1..<moles.count where moles[i] > moles[best] { best = i }
        return GasMixture.gases[best]
    }

    public mutating func add(species: GasSpecies, moles n: Double) {
        if species.isLiquid { return }
        if let i = GasMixture.index(of: species) { moles[i] = max(moles[i] + n, 0) }
    }

    /// 按当前成分比例加减总摩尔数（负值为扣减，最多扣到0）。返回实际变化量。
    @discardableResult
    public mutating func addProportionally(_ dn: Double) -> Double {
        let n = totalMoles
        if dn >= 0 {
            if n <= 0 { moles[0] += dn; return dn }
            let f = 1.0 + dn / n
            for i in 0..<moles.count { moles[i] *= f }
            return dn
        }
        if n <= 0 { return 0 }
        let removed = min(-dn, n)
        let f = 1.0 - removed / n
        for i in 0..<moles.count { moles[i] *= f }
        return -removed
    }

    /// 取出总量为`amount`的等比例份额（用于腔间转移），返回取出的向量。
    public mutating func take(_ amount: Double) -> GasMixture {
        var out = GasMixture()
        let n = totalMoles
        if n <= 0 || amount <= 0 { return out }
        let a = min(amount, n)
        let f = a / n
        for i in 0..<moles.count {
            out.moles[i] = moles[i] * f
            moles[i] -= out.moles[i]
        }
        return out
    }

    public mutating func merge(_ other: GasMixture) {
        for i in 0..<moles.count { moles[i] += other.moles[i] }
        liquidVolume += other.liquidVolume
    }

    /// 等体积更换内容物（Q8）：气体间保持n_tot；换成液体时V_liq取当前气体体积；液体换成气体时n = p_env·V_liq/(RT)。
    public mutating func replace(with species: GasSpecies, currentGasVolume: Double, env: GasEnvironment) {
        let n = totalMoles
        if species.isLiquid {
            liquidVolume += max(currentGasVolume, 0)
            moles = [0, 0, 0, 0]
            return
        }
        var total = n
        if liquidVolume > 0 && env.pressure > 0 {
            total += env.pressure * liquidVolume / env.rt
        }
        liquidVolume = 0
        moles = [0, 0, 0, 0]
        add(species: species, moles: total)
    }
}

/// 一段气量线性斜坡：`delta`在`duration`秒内均匀加到腔里（`duration`为0时一步到位）。
struct GasRamp: Equatable {
    var deltaMoles: Double
    var species: GasSpecies?
    var deltaLiquid: Double
    var duration: Double
    var elapsed: Double

    /// 推进dt，返回本步应施加的份额比例。
    mutating func advance(_ dt: Double) -> Double {
        if duration <= 0 {
            elapsed = 0
            duration = 0
            return 1.0
        }
        let before = elapsed
        elapsed = min(elapsed + dt, duration)
        return (elapsed - before) / duration
    }

    var isFinished: Bool { duration <= 0 || elapsed >= duration }
}

/// 喷流状态（供世界对他球施加喷流阻力，5.2）。
public struct JetState: Equatable, Sendable {
    public var isActive: Bool
    /// 出口速度v_jet，m/s。
    public var speed: Double
    /// 体积流量Q，m³/s。
    public var flowRate: Double
    /// 出口等效直径d，m。
    public var orificeDiameter: Double
    /// 喷口位置（唇中点）与方向（结中点指向唇中点）。
    public var origin: Vector2
    public var axis: Vector2

    public static let inactive = JetState(isActive: false, speed: 0, flowRate: 0, orificeDiameter: 0, origin: .zero, axis: .zero)
}

/// 单只气球的气体网络：物种记账、腔间K×K线性化隐式流动、漏气、过充恢复、自动充气、喷射推力、气量过渡（P1.4）。
/// 试验B中`ReferenceExperiments.experimentB`的两腔流动是它的参考实现。每子步调用一次`update`。
public final class GasNetwork {
    /// 腔间连接：经喉道区（导通率随喉道宽度w³变化）或直接相邻。
    public struct Link: Equatable, Sendable {
        public var chamberA: Int
        public var chamberB: Int
        public var throat: Int?
        /// 基准导通率C，mol/(Pa·s)：默认口径为500 Pa压差下1 s流过较小腔四分之一标准气量。
        public var baseConductance: Double

        public init(chamberA: Int, chamberB: Int, throat: Int?, baseConductance: Double) {
            self.chamberA = chamberA
            self.chamberB = chamberB
            self.throat = throat
            self.baseConductance = baseConductance
        }
    }

    public let balloon: SoftBalloon
    public let law: LatexLaw
    /// 各区域的内容物（喉道区恒为空）。
    public private(set) var mixtures: [GasMixture]
    public private(set) var links: [Link]
    /// 腔区域下标列表。
    public let chamberIndices: [Int]
    /// 各腔标准气量n_std,i，mol（(p_atm + Δp_std)·V_std,i/RT）。
    public let standardMolesPerChamber: [Double]
    /// 各腔极限气量n_max,i，mol。
    public let maxMolesPerChamber: [Double]
    /// 导通率是否随喉道宽度w³变化（参考试验B用常数导通率，对照时关闭）。
    public var throatWidthDependence: Bool = true
    /// 自动充气开关（命令`autoInflate`）。
    public var autoInflateEnabled: Bool = false
    /// 喷口流量系数Cd_orifice。
    public var orificeDischargeCoefficient: Double = 0.6
    /// 上一子步各腔的平衡压差（读数缓存）。
    public private(set) var chamberPressures: [Double]
    /// 最近一次喷流状态。
    public private(set) var jet: JetState = .inactive
    private var ramps: [[GasRamp]]

    public var standardMoles: Double { standardMolesPerChamber.reduce(0.0, +) }
    public var maxMoles: Double { maxMolesPerChamber.reduce(0.0, +) }
    public var totalMoles: Double { mixtures.reduce(0.0) { $0 + $1.totalMoles } }
    public var totalLiquidVolume: Double { mixtures.reduce(0.0) { $0 + $1.liquidVolume } }

    /// 主内容物（按总摩尔数）。
    public var dominantSpecies: GasSpecies {
        var sum = GasMixture()
        for m in mixtures { sum.merge(m) }
        return sum.dominantSpecies
    }

    /// 气嘴所连腔下标（无气嘴时取第一个腔）。
    public var nozzleChamber: Int {
        balloon.nozzle?.chamberIndex ?? chamberIndices.first ?? 0
    }

    /// - Parameters:
    ///   - links: 腔间连接；nil时自动由喉道区的共享角点推断（每个喉道区连接与它共享顶点的两个腔）。
    ///   - conductanceScale: 「气体流动阻力」全局缩放。
    public init(balloon: SoftBalloon, law: LatexLaw = .calibrated, links: [Link]? = nil, conductanceScale: Double = 1.0,
                initialSpecies: GasSpecies = .air, initialFill: Double = 1.0) {
        self.balloon = balloon
        self.law = law
        balloon.refreshRegionGeometry()
        // 压力一致的标准状态（决策55、Q43）：以标准面积最大的腔为基准压差p_std，其余允许推导的腔按T(λ)·k_t = p_std·A_r/ℓ_r反推λ_std。
        // 否则同一λ_std下ℓ/A大的小腔标准压差高出数倍，网络一开始就从小腔向大腔猛灌（treble小扇区第一帧发散，本机复现）。
        do {
            let chambersAll = balloon.regions.indices.filter { !balloon.regions[$0].isThroat }
            if chambersAll.count > 1, let ref = chambersAll.max(by: { balloon.regions[$0].standardArea < balloon.regions[$1].standardArea }) {
                let refRegion = balloon.regions[ref]
                let pStd = refRegion.membranePressure(atLambda: refRegion.lambdaStd, law: law)
                for ci in chambersAll where ci != ref && balloon.regions[ci].derivesLambdaStdFromThickness {
                    let r = balloon.regions[ci]
                    let lam = r.lambdaAtStandardPressure(pStd, membraneLengthStd: balloon.regionPerimeter(r), law: law)
                    if lam.isFinite && lam >= 1.0 { balloon.resetLambdaStd(regionIndex: ci, lambda: lam) }
                }
            }
        }
        // 管状扇区按厚度对齐标准压差（决策69，需求方2026-09-15口径「小腔减薄」）：环形扇区共用λ_std（决策60，
        // 各自推导λ_std会让极限轮廓在扇区边界出现台阶），改为按厚度对齐：同一λ下压差与厚度成正比，
        // 细小扇区（ℓ/A大）取更薄的皮，标准状态下与主扇区压差一致，充气时气体不再从小扇区涌向大扇区
        // （treble的s1在极限时反而缩小，面积表不单调）。已由覆盖指定厚度的扇区不动。
        do {
            let tubes = balloon.regions.indices.filter { balloon.regions[$0].volumeModel == .tube }
            if tubes.count > 1, let ref = tubes.max(by: { balloon.regions[$0].standardArea < balloon.regions[$1].standardArea }) {
                let refRegion = balloon.regions[ref]
                let pRef = refRegion.membranePressure(atLambda: refRegion.lambdaStd, law: law)
                for ci in tubes where ci != ref && balloon.regions[ci].thicknessScale == 1.0 {
                    let r = balloon.regions[ci]
                    let unit = r.membranePressure(atLambda: r.lambdaStd, law: law)
                    if unit > 0 && pRef > 0 { r.thicknessScale = pRef / unit }
                }
            }
        }
        // 喉道区（耳、脚、腔间细颈，气嘴除外）按厚度对齐标准压差（决策74，与决策69同口径）：
        // 喉道的目标面积由施加压差经`lambda(atPressure:)`反推，用的是自身k0 = ℓ0/A_defl。细长附肢的k0很大，
        // 同一λ_std下所需压差远高于腔的标准压差（bunny耳朵实测λ_eq只有1.07，目标面积只有A_std的6%，
        // 出生时耳朵就只鼓到标准的32%），因此按t = p_基准/dp_自身(λ_std)取更薄的皮，使标准压差下恰为λ_std。
        // 已由资产或覆盖指定厚度的喉道不动。
        do {
            let chambersAll = balloon.regions.indices.filter { !balloon.regions[$0].isThroat }
            if let ref = chambersAll.max(by: { balloon.regions[$0].standardArea < balloon.regions[$1].standardArea }) {
                let refRegion = balloon.regions[ref]
                let pRef = refRegion.membranePressure(atLambda: refRegion.lambdaStd, law: law)
                let nozzleIndex = balloon.nozzle?.regionIndex
                for (ri, r) in balloon.regions.enumerated()
                where r.isThroat && ri != nozzleIndex && r.derivesThicknessFromChamberPressure
                    && r.thicknessScale == 1.0 && r.lambdaStd > 1.0 {
                    let unit = r.membranePressure(atLambda: r.lambdaStd, law: law)
                    if unit > 0 && pRef > 0 { r.thicknessScale = pRef / unit }
                }
            }
        }
        if let nz = balloon.nozzle {
            let noz = balloon.regions[nz.regionIndex]
            let chamber = balloon.regions[nz.chamberIndex]
            if noz.derivesLambdaStdFromThickness {
                // 气嘴按厚度反推λ_std：所连腔标准压差下的平衡拉伸比（膜长取当前几何的膜边长之和）
                let pStd = chamber.membranePressure(atLambda: chamber.lambdaStd, law: law)
                let membrane = balloon.regionPerimeter(noz)
                let lam = noz.lambdaAtStandardPressure(pStd, membraneLengthStd: membrane, law: law)
                if lam.isFinite && lam >= 1.0 { balloon.resetLambdaStd(regionIndex: nz.regionIndex, lambda: lam) }
                if let ratio = noz.lambdaCapRatio, ratio > 1 { noz.lambdaCap = noz.lambdaStd * ratio }
            }
            // 颈根过渡带不在运行时与极限推导中启用：2D环没有弯曲刚度，加长的膜边在极限气压下折成锯齿（round与notes极限预览复现）；
            // 只在未充气形态推导里用（KeyframeGenerator.generateDeflated），见决策61。
        }
        let regions = balloon.regions
        chamberIndices = regions.indices.filter { !regions[$0].isThroat }
        let rt = PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature
        // 标准与极限气量按各腔自身几何自洽定义：n_std使A_eq = A_std（λ = λ_std），n_max对应λ = 0.985λ_max（与默认值推导同口径）。
        // 圆形腔退化为球形公式；非圆腔与管状扇区（ℓ/A更大）由此得到与自身形态一致的气量，否则标准形态一开始就不平衡。
        let stdEnv = GasEnvironment.standardAir
        var nStd = [Double](repeating: 0, count: regions.count)
        var nMax = [Double](repeating: 0, count: regions.count)
        for ci in chamberIndices {
            nStd[ci] = regions[ci].molesForEquilibrium(atLambda: regions[ci].lambdaStd, env: stdEnv, law: law)
            nMax[ci] = regions[ci].molesForEquilibrium(atLambda: regions[ci].maxLambdaFraction * law.lambdaMax, env: stdEnv, law: law)
        }
        standardMolesPerChamber = nStd
        maxMolesPerChamber = nMax
        var mix = [GasMixture](repeating: GasMixture(), count: regions.count)
        if initialFill > 0 {
            for ci in chamberIndices { mix[ci] = GasMixture(species: initialSpecies, moles: nStd[ci] * initialFill) }
        }
        mixtures = mix
        ramps = [[GasRamp]](repeating: [], count: regions.count)
        chamberPressures = [Double](repeating: 0, count: regions.count)

        if let links {
            self.links = links
        } else {
            var inferred: [Link] = []
            // 直接相邻的腔（环形扇区，共享≥2个顶点且之间没有喉道）：导通率取大值（10倍口径）
            for (k, a) in chamberIndices.enumerated() {
                for b in chamberIndices[(k + 1)...] {
                    let shared = Set(regions[a].vertexIDs).intersection(regions[b].vertexIDs).count
                    if shared >= 2 {
                        let vRef = min(regions[a].standardVolume, regions[b].standardVolume)
                        let nQuarter = 0.25 * PhysicsConstants.standardAtmosphere * vRef / rt
                        inferred.append(Link(chamberA: a, chamberB: b, throat: nil, baseConductance: conductanceScale * 10.0 * nQuarter / 500.0))
                    }
                }
            }
            for (ti, throat) in regions.enumerated() where throat.isThroat {
                let tset = Set(throat.vertexIDs)
                let touching = chamberIndices.filter { ci in regions[ci].vertexIDs.contains { tset.contains($0) } }
                if touching.count >= 2 {
                    let a = touching[0], b = touching[1]
                    let vRef = min(regions[a].standardVolume, regions[b].standardVolume)
                    let nQuarter = 0.25 * PhysicsConstants.standardAtmosphere * vRef / rt
                    inferred.append(Link(chamberA: a, chamberB: b, throat: ti, baseConductance: conductanceScale * nQuarter / 500.0))
                }
            }
            self.links = inferred
        }
        syncRegions()
    }

    // MARK: - 记账同步

    /// 把物种向量同步到区域（总摩尔数、混合摩尔质量、液体体积）。
    public func syncRegions() {
        for (ri, region) in balloon.regions.enumerated() {
            if region.isThroat {
                region.moles = 0
                continue
            }
            region.moles = mixtures[ri].totalMoles
            region.meanMolarMass = mixtures[ri].meanMolarMass
            region.liquidVolume = mixtures[ri].liquidVolume
        }
    }

    /// 立即向某腔加入（或扣减，负值）气体，不经过斜坡（进气源、测试用）。
    public func addMoles(_ n: Double, species: GasSpecies, chamber ci: Int) {
        if n >= 0 { mixtures[ci].add(species: species, moles: n) } else { mixtures[ci].addProportionally(n) }
        syncRegions()
    }

    /// 直接设置某腔内容物（初始化、测试用）。
    public func setMixture(_ m: GasMixture, chamber ci: Int) {
        mixtures[ci] = m
        syncRegions()
    }

    // MARK: - 命令

    /// 单次充气：`volume`为环境压强口径体积，按物种加入目标腔（平滑时长可为0）。
    public func addPuff(volume: Double, species: GasSpecies, placement: GasPlacement, cursorChamber: Int?,
                        env: GasEnvironment, smoothing: Double, allowOverInflation: Bool) {
        if env.pressure <= 0 { return }
        var n = env.pressure * volume / env.rt
        if !allowOverInflation {
            let room = standardMoles - (totalMoles + pendingMoles)
            n = min(n, max(room, 0))
            if n <= 0 { return }
        }
        distribute(deltaMoles: n, species: species, placement: placement, cursorChamber: cursorChamber, duration: smoothing)
    }

    /// 单次放气（负斜坡）。返回是否从气嘴向外放（带推力）。
    public func removePuff(volume: Double, placement: DeflatePlacement, cursorChamber: Int?, env: GasEnvironment, smoothing: Double) {
        if env.pressure <= 0 { return }
        let n = env.pressure * volume / env.rt
        let gp: GasPlacement
        switch placement {
        case .nozzleRemove, .nozzleVent: gp = .nozzle
        case .cursor: gp = .cursor
        case .uniform: gp = .uniform
        }
        distribute(deltaMoles: -n, species: nil, placement: gp, cursorChamber: cursorChamber, duration: smoothing,
                   vented: placement == .nozzleVent)
    }

    /// 大幅气量变更（标准充气、完全充气、完全放气）：各腔按目标气量线性过渡（Q20）。
    public func rampTotal(to target: GasTarget, species: GasSpecies, duration: Double) {
        for ci in chamberIndices {
            let goal: Double
            switch target {
            case .standard: goal = standardMolesPerChamber[ci]
            case .maximum: goal = maxMolesPerChamber[ci]
            case .empty: goal = 0
            }
            let current = mixtures[ci].totalMoles + pendingMoles(chamber: ci)
            let delta = goal - current
            if abs(delta) < 1e-12 { continue }
            ramps[ci].append(GasRamp(deltaMoles: delta, species: delta > 0 ? species : nil, deltaLiquid: 0,
                                     duration: max(duration, 0), elapsed: 0))
        }
        // 完全放气时液体也按同一过渡排空
        if target == .empty {
            for ci in chamberIndices where mixtures[ci].liquidVolume > 0 {
                ramps[ci].append(GasRamp(deltaMoles: 0, species: nil, deltaLiquid: -mixtures[ci].liquidVolume,
                                         duration: max(duration, 0), elapsed: 0))
            }
        }
    }

    public enum GasTarget: Equatable, Sendable {
        case standard
        case maximum
        case empty
    }

    /// 更换气体（Q8等体积）：立即替换物种向量；体积变化由随后的A_eq自然过渡（大幅变化的顶点速度由世界层的过渡斜坡限制）。
    public func replaceGas(with species: GasSpecies, env: GasEnvironment, tensionScale: Double) {
        for ci in chamberIndices {
            let region = balloon.regions[ci]
            let aEq = region.equilibriumArea(perimeterNow: max(region.perimeter, 1e-9), areaNow: max(region.area, 1e-9),
                                             env: env, law: law, tensionScale: tensionScale)
            let gasVol = max(region.volume(area: aEq) - region.liquidVolume, 0)
            mixtures[ci].replace(with: species, currentGasVolume: gasVol, env: env)
            ramps[ci].removeAll()
        }
        syncRegions()
    }

    /// 尚未施加的斜坡总量（所有腔）。
    public var pendingMoles: Double {
        var s = 0.0
        for ci in chamberIndices { s += pendingMoles(chamber: ci) }
        return s
    }

    func pendingMoles(chamber ci: Int) -> Double {
        ramps[ci].reduce(0.0) { acc, r in
            r.duration <= 0 ? acc + r.deltaMoles : acc + r.deltaMoles * (1.0 - r.elapsed / r.duration)
        }
    }

    private func distribute(deltaMoles n: Double, species: GasSpecies?, placement: GasPlacement, cursorChamber: Int?,
                            duration: Double, vented: Bool = false) {
        var shares: [(Int, Double)] = []
        switch placement {
        case .nozzle:
            shares = [(nozzleChamber, 1.0)]
        case .cursor:
            shares = [(cursorChamber ?? nozzleChamber, 1.0)]
        case .uniform:
            let vTotal = chamberIndices.reduce(0.0) { $0 + balloon.regions[$1].standardVolume }
            shares = chamberIndices.map { ($0, balloon.regions[$0].standardVolume / max(vTotal, 1e-12)) }
        }
        for (ci, f) in shares {
            var r = GasRamp(deltaMoles: n * f, species: species, deltaLiquid: 0, duration: max(duration, 0), elapsed: 0)
            if vented { r.species = .liquidWater }  // 借用字段标记「向外放气带推力」；见advanceRamps
            ramps[ci].append(r)
        }
    }

    // MARK: - 每子步更新

    /// 每子步：斜坡 → 自动充气 → 漏气 → 过充恢复 → 喷射 → 腔间隐式流动 → 同步区域与喉道施加压差。
    /// 喷射与带推力的扣减把反向推力加到气嘴顶点的`externalForces`。
    public func update(dt: Double, env: GasEnvironment, settings: PhysicsSettings, tensionScale: Double, nozzleOpen: Bool) {
        let rt = env.rt
        var ventedMoles = 0.0  // 本子步从气嘴带推力排出的摩尔数
        // 1. 斜坡
        for ci in chamberIndices {
            if ramps[ci].isEmpty { continue }
            for k in 0..<ramps[ci].count {
                let f = ramps[ci][k].advance(dt)
                let r = ramps[ci][k]
                let dn = r.deltaMoles * f
                if dn > 0 {
                    mixtures[ci].add(species: r.species ?? .air, moles: dn)
                } else if dn < 0 {
                    let removed = -mixtures[ci].addProportionally(dn)
                    if r.species == .liquidWater { ventedMoles += removed }
                }
                if r.deltaLiquid != 0 {
                    mixtures[ci].liquidVolume = max(mixtures[ci].liquidVolume + r.deltaLiquid * f, 0)
                }
            }
            ramps[ci].removeAll { $0.isFinished }
        }
        // 2. 自动充气：到标准即停
        if autoInflateEnabled && env.pressure > 0 {
            let total = totalMoles
            if total < standardMoles {
                let rate = env.pressure * settings.autoInflateRate / rt
                let dn = min(rate * dt, standardMoles - total)
                let species = settings.ambientMedium.isLiquid ? GasSpecies.air : GasSpecies.air
                _ = species
                if settings.autoInflatePlacement == .uniform {
                    let vTotal = chamberIndices.reduce(0.0) { $0 + balloon.regions[$1].standardVolume }
                    for ci in chamberIndices {
                        mixtures[ci].add(species: autoInflateSpecies, moles: dn * balloon.regions[ci].standardVolume / max(vTotal, 1e-12))
                    }
                } else {
                    mixtures[nozzleChamber].add(species: autoInflateSpecies, moles: dn)
                }
            } else {
                autoInflateEnabled = false
            }
        }
        // 3. 漏气（按体积比例；气嘴漏气带推力）
        if settings.skinLeakEnabled && env.pressure > 0 {
            let rate = env.pressure * settings.skinLeakRate / rt
            let vols = chamberIndices.map { balloon.regions[$0].volume() }
            let vSum = vols.reduce(0.0, +)
            if vSum > 0 {
                for (k, ci) in chamberIndices.enumerated() {
                    mixtures[ci].addProportionally(-rate * dt * vols[k] / vSum)
                }
            }
        }
        if settings.nozzleLeakEnabled && env.pressure > 0 {
            let rate = env.pressure * settings.nozzleLeakRate / rt
            ventedMoles += -mixtures[nozzleChamber].addProportionally(-rate * dt)
        }
        // 4. 过充恢复
        if settings.overInflationRecoverySlider > 0 {
            let total = totalMoles
            if total > standardMoles {
                let r = settings.overInflationRecoverySlider / 100.0 * (maxMoles - standardMoles) / 0.2
                let dn = min(r * dt, total - standardMoles)
                if settings.overInflationRecoveryLocation == .nozzle {
                    ventedMoles += -mixtures[nozzleChamber].addProportionally(-dn)
                } else {
                    for ci in chamberIndices {
                        let n = mixtures[ci].totalMoles
                        if n > 0 { mixtures[ci].addProportionally(-dn * n / total) }
                    }
                }
            }
        }
        syncRegions()
        // 5. 腔平衡压差
        for ci in chamberIndices {
            let region = balloon.regions[ci]
            chamberPressures[ci] = region.equilibriumPressure(env: env, law: law, tensionScale: tensionScale)
        }
        // 6. 喷射（气嘴打开且所连腔有正压差）
        jet = .inactive
        if let nz = balloon.nozzle {
            let ci = nz.chamberIndex
            let dp = chamberPressures[ci]
            let mix = mixtures[ci]
            let pAbs = env.pressure + dp
            let lipMid = (balloon.positions[nz.lipA] + balloon.positions[nz.lipB]) * 0.5
            let knotMid = (balloon.positions[nz.knotA] + balloon.positions[nz.knotB]) * 0.5
            let axis = (lipMid - knotMid).normalized(or: Vector2(x: 0, y: -1))
            let lipWidth = balloon.positions[nz.lipA].distance(to: balloon.positions[nz.lipB])
            let nozzleDepth = balloon.regions[nz.regionIndex].depth()
            let orificeArea = Double.pi * lipWidth * nozzleDepth / 4.0
            let orificeDiameter = (4.0 * orificeArea / Double.pi).squareRoot()
            if nozzleOpen && dp > 0 && pAbs > 0 && (mix.totalMoles > 0 || mix.liquidVolume > 0) {
                let rhoIn: Double
                if mix.totalMoles > 0 {
                    rhoIn = pAbs * mix.meanMolarMass / rt
                } else {
                    rhoIn = PhysicsConstants.waterDensity
                }
                let vJet = (2.0 * dp / rhoIn).squareRoot()
                let q = orificeDischargeCoefficient * orificeArea * vJet
                var thrust = rhoIn * q * vJet
                if mix.totalMoles > 0 {
                    let dn = min(q * pAbs / rt * dt, mix.totalMoles)
                    mixtures[ci].addProportionally(-dn)
                    thrust = dn / dt * mix.meanMolarMass * vJet
                } else {
                    let dv = min(q * dt, mix.liquidVolume)
                    mixtures[ci].liquidVolume -= dv
                    thrust = dv / dt * PhysicsConstants.waterDensity * vJet
                }
                jet = JetState(isActive: true, speed: vJet, flowRate: q, orificeDiameter: orificeDiameter, origin: lipMid, axis: axis)
                applyThrust(-thrust, axis: axis, nozzle: nz)
            }
            if ventedMoles > 0 && dp > 0 {
                // 带推力的扣减：F = ṅ·M·v_jet
                let rhoIn = pAbs * mix.meanMolarMass / rt
                let vJet = rhoIn > 0 ? (2.0 * dp / rhoIn).squareRoot() : 0
                applyThrust(-(ventedMoles / dt) * mix.meanMolarMass * vJet, axis: axis, nozzle: nz)
            }
            syncRegions()
        }
        // 7. 腔间隐式流动
        var gasChangedAfterReadout = false
        if !links.isEmpty {
            solveFlow(dt: dt, env: env, tensionScale: tensionScale)
            gasChangedAfterReadout = true
        }
        if jet.isActive || ventedMoles > 0 { gasChangedAfterReadout = true }
        syncRegions()
        // 8. 喉道施加压差 = 相邻腔平衡压差平均（气量在第5步读数后未变时复用读数，省一次A_eq二分）
        if gasChangedAfterReadout {
            for ci in chamberIndices {
                chamberPressures[ci] = balloon.regions[ci].equilibriumPressure(env: env, law: law, tensionScale: tensionScale)
            }
        }
        for (ti, throat) in balloon.regions.enumerated() where throat.isThroat {
            var sum = 0.0
            var count = 0
            for link in links where link.throat == ti {
                sum += chamberPressures[link.chamberA] + chamberPressures[link.chamberB]
                count += 2
            }
            if count == 0 {
                // 气嘴区等末端喉道：承受所连腔的压差
                if let nz = balloon.nozzle, nz.regionIndex == ti {
                    throat.imposedPressure = max(chamberPressures[nz.chamberIndex], 0)
                } else {
                    let tset = Set(throat.vertexIDs)
                    let touching = chamberIndices.filter { balloon.regions[$0].vertexIDs.contains { tset.contains($0) } }
                    if !touching.isEmpty {
                        throat.imposedPressure = max(touching.reduce(0.0) { $0 + chamberPressures[$1] } / Double(touching.count), 0)
                    }
                }
            } else {
                throat.imposedPressure = max(sum / Double(count), 0)
            }
        }
    }

    /// 自动充气的物种：用世界设定的「下一次充气气体」，由调用方设置。
    public var autoInflateSpecies: GasSpecies = .air

    /// 喷射反向推力按质量比例分摊到整只气球（等效于作用在气嘴、方向沿气嘴轴的体力）。
    /// 设计5.2写「施于气嘴顶点」，但4个气嘴顶点总质量约1 g，0.3 N的推力会让它们每子步获得米每秒级速度增量并被甩进主体；
    /// 推力方向经过气球中心附近，力矩本就很小，按质量分摊后加速度均匀且稳定。
    private func applyThrust(_ magnitude: Double, axis: Vector2, nozzle nz: NozzleDescriptor) {
        let total = balloon.totalMass
        if total <= 0 { return }
        for i in 0..<balloon.vertexCount {
            balloon.externalForces[i] += axis * (magnitude * balloon.masses[i] / total)
        }
    }

    /// K×K线性化隐式流动（算法设计5.2，开发指引3.2第8条）：(I + dt·L·S)δn = -dt·L·Δp，L为导通率拉普拉斯。
    func solveFlow(dt: Double, env: GasEnvironment, tensionScale: Double) {
        let k = chamberIndices.count
        if k < 2 { return }
        var index = [Int: Int]()
        for (i, ci) in chamberIndices.enumerated() { index[ci] = i }
        var dp = [Double](repeating: 0, count: k)
        var sens = [Double](repeating: 0, count: k)
        for (i, ci) in chamberIndices.enumerated() {
            let region = balloon.regions[ci]
            let n = region.moles
            dp[i] = region.equilibriumPressure(moles: n, env: env, law: law, tensionScale: tensionScale)
            let eps = max(1e-3 * n, 1e-7)
            sens[i] = (region.equilibriumPressure(moles: n + eps, env: env, law: law, tensionScale: tensionScale) - dp[i]) / eps
            sens[i] = max(sens[i], 0)
        }
        // 导通率（含w³）
        var cond = [Double](repeating: 0, count: links.count)
        for (li, link) in links.enumerated() {
            var c = link.baseConductance
            if throatWidthDependence, let ti = link.throat {
                let throat = balloon.regions[ti]
                let ratio = max(throat.area, 1e-12) / max(throat.standardArea, 1e-12)
                c *= min(max(pow(ratio, 1.5), 0.01), 4.0)
            }
            cond[li] = c
        }
        // 组装M与rhs
        var m = [[Double]](repeating: [Double](repeating: 0, count: k), count: k)
        var rhs = [Double](repeating: 0, count: k)
        for i in 0..<k { m[i][i] = 1.0 }
        for (li, link) in links.enumerated() {
            let a = index[link.chamberA]!, b = index[link.chamberB]!
            let c = cond[li] * dt
            m[a][a] += c * sens[a]; m[a][b] -= c * sens[b]
            m[b][b] += c * sens[b]; m[b][a] -= c * sens[a]
            rhs[a] -= c * (dp[a] - dp[b])
            rhs[b] -= c * (dp[b] - dp[a])
        }
        guard var delta = GasNetwork.solveLinear(m, rhs) else { return }
        // 保护：任一腔不能扣掉超过95%的气量，整体等比例缩小
        var scale = 1.0
        for (i, ci) in chamberIndices.enumerated() where delta[i] < 0 {
            let n = balloon.regions[ci].moles
            if n <= 0 { scale = 0; break }
            scale = min(scale, 0.95 * n / -delta[i])
        }
        if scale < 1.0 { for i in 0..<k { delta[i] *= scale } }
        // 按连接转移物种：f_ab = c·[(Δp_a + S_a δn_a) - (Δp_b + S_b δn_b)]
        for (li, link) in links.enumerated() {
            let a = index[link.chamberA]!, b = index[link.chamberB]!
            let c = cond[li] * dt
            var f = c * ((dp[a] + sens[a] * delta[a]) - (dp[b] + sens[b] * delta[b])) * scale
            if f > 0 {
                f = min(f, mixtures[link.chamberA].totalMoles)
                let taken = mixtures[link.chamberA].take(f)
                mixtures[link.chamberB].merge(taken)
            } else if f < 0 {
                let amount = min(-f, mixtures[link.chamberB].totalMoles)
                let taken = mixtures[link.chamberB].take(amount)
                mixtures[link.chamberA].merge(taken)
            }
        }
    }

    /// 部分主元高斯消元。
    static func solveLinear(_ a: [[Double]], _ b: [Double]) -> [Double]? {
        let n = b.count
        var m = a
        var r = b
        for col in 0..<n {
            var pivot = col
            for row in (col + 1)..<n where abs(m[row][col]) > abs(m[pivot][col]) { pivot = row }
            if abs(m[pivot][col]) < 1e-300 { return nil }
            if pivot != col {
                m.swapAt(pivot, col)
                r.swapAt(pivot, col)
            }
            for row in (col + 1)..<n {
                let f = m[row][col] / m[col][col]
                if f == 0 { continue }
                for c in col..<n { m[row][c] -= f * m[col][c] }
                r[row] -= f * r[col]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for i in stride(from: n - 1, through: 0, by: -1) {
            var s = r[i]
            for c in (i + 1)..<n { s -= m[i][c] * x[c] }
            x[i] = s / m[i][i]
        }
        return x
    }
}

// ===== Sources/BalloonCore/Geometry.swift =====

public struct Vector2: Equatable, Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vector2(x: 0, y: 0)

    public var length: Double { sqrt(x * x + y * y) }

    public func dot(_ other: Vector2) -> Double {
        x * other.x + y * other.y
    }

    public func normalized(or fallback: Vector2 = Vector2(x: 0, y: 1)) -> Vector2 {
        let magnitude = length
        guard magnitude > 0.000_001 else { return fallback }
        return self / magnitude
    }

    public static func + (lhs: Vector2, rhs: Vector2) -> Vector2 {
        Vector2(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }

    public static func - (lhs: Vector2, rhs: Vector2) -> Vector2 {
        Vector2(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }

    public static func * (lhs: Vector2, rhs: Double) -> Vector2 {
        Vector2(x: lhs.x * rhs, y: lhs.y * rhs)
    }

    public static func / (lhs: Vector2, rhs: Double) -> Vector2 {
        Vector2(x: lhs.x / rhs, y: lhs.y / rhs)
    }
}

public struct BoardRect: Equatable, Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var center: Vector2 { Vector2(x: x + width / 2, y: y + height / 2) }

    public func insetBy(dx: Double, dy: Double) -> BoardRect {
        BoardRect(x: x + dx, y: y + dy, width: width - 2 * dx, height: height - 2 * dy)
    }

    public func expanded(by amount: Double) -> BoardRect {
        insetBy(dx: -amount, dy: -amount)
    }

    public func contains(_ point: Vector2) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }
}

public extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

// ===== Sources/BalloonCore/GeometryExtras.swift =====

public extension Vector2 {
    static func += (lhs: inout Vector2, rhs: Vector2) { lhs = lhs + rhs }
    static func -= (lhs: inout Vector2, rhs: Vector2) { lhs = lhs - rhs }
    static func *= (lhs: inout Vector2, rhs: Double) { lhs = lhs * rhs }
    static func * (lhs: Double, rhs: Vector2) -> Vector2 { rhs * lhs }
    static prefix func - (v: Vector2) -> Vector2 { Vector2(x: -v.x, y: -v.y) }

    var lengthSquared: Double { x * x + y * y }

    /// 逆时针旋转90度。
    var perpendicular: Vector2 { Vector2(x: -y, y: x) }

    func distance(to other: Vector2) -> Double { (self - other).length }

    /// 2D叉积（z分量）。
    func cross(_ other: Vector2) -> Double { x * other.y - y * other.x }
}

/// 整数取模，结果落在[0, n)。
@inlinable
public func positiveModulo(_ a: Int, _ n: Int) -> Int {
    let r = a % n
    return r < 0 ? r + n : r
}

public enum PolygonMath {
    /// 鞋带公式带符号面积，逆时针为正。
    public static func signedArea(_ points: [Vector2]) -> Double {
        var a = 0.0
        let n = points.count
        if n < 3 { return 0 }
        for i in 0..<n {
            let p = points[i]
            let q = points[(i + 1) % n]
            a += p.x * q.y - q.x * p.y
        }
        return 0.5 * a
    }

    /// 由顶点索引选取子多边形的带符号面积。
    public static func signedArea(of positions: [Vector2], indices: [Int]) -> Double {
        var a = 0.0
        let n = indices.count
        if n < 3 { return 0 }
        for k in 0..<n {
            let p = positions[indices[k]]
            let q = positions[indices[(k + 1) % n]]
            a += p.x * q.y - q.x * p.y
        }
        return 0.5 * a
    }

    /// 多边形在高度坐标`level`以下的面积（Sutherland-Hodgman单半平面裁剪后鞋带公式）。`heights`为各顶点的高度坐标。
    public static func areaBelow(_ points: [Vector2], heights: [Double], level: Double) -> Double {
        let n = points.count
        if n < 3 { return 0 }
        var clipped: [Vector2] = []
        clipped.reserveCapacity(n + 4)
        for i in 0..<n {
            let j = (i + 1) % n
            let hi = heights[i], hj = heights[j]
            let insideI = hi <= level, insideJ = hj <= level
            if insideI { clipped.append(points[i]) }
            if insideI != insideJ {
                let t = (level - hi) / (hj - hi)
                clipped.append(points[i] + (points[j] - points[i]) * t)
            }
        }
        return abs(signedArea(clipped))
    }

    /// 点到线段最近点。
    public static func closestPoint(on a: Vector2, _ b: Vector2, to p: Vector2) -> Vector2 {
        let ab = b - a
        let l2 = ab.lengthSquared
        if l2 < 1e-24 { return a }
        let t = max(0.0, min(1.0, (p - a).dot(ab) / l2))
        return a + ab * t
    }
}

/// 圆角矩形符号距离（外部为正）。窗口障碍物用它做接触。
public struct RoundedRectSDF: Equatable, Sendable {
    public var rect: BoardRect
    public var cornerRadius: Double

    public init(rect: BoardRect, cornerRadius: Double) {
        self.rect = rect
        self.cornerRadius = max(0.0, min(cornerRadius, min(rect.width, rect.height) / 2.0))
    }

    /// 返回（符号距离，外法向）。矩形内部时法向指向最近的边界方向。
    public func evaluate(_ p: Vector2) -> (distance: Double, normal: Vector2) {
        let cx = rect.x + rect.width / 2.0
        let cy = rect.y + rect.height / 2.0
        let hx = rect.width / 2.0 - cornerRadius
        let hy = rect.height / 2.0 - cornerRadius
        let dx = p.x - cx
        let dy = p.y - cy
        let qx = abs(dx) - hx
        let qy = abs(dy) - hy
        let sx: Double = dx >= 0 ? 1 : -1
        let sy: Double = dy >= 0 ? 1 : -1
        if qx > 0 || qy > 0 {
            // 在圆角矩形核心之外：到核心矩形的距离减去圆角半径
            let ox = max(qx, 0.0)
            let oy = max(qy, 0.0)
            let d = (ox * ox + oy * oy).squareRoot()
            if d > 1e-12 {
                return (d - cornerRadius, Vector2(x: sx * ox / d, y: sy * oy / d))
            }
            // 角点上
            return (-cornerRadius, Vector2(x: sx * 0.7071067811865476, y: sy * 0.7071067811865476))
        }
        // 核心矩形内部：距最近边
        let inner = max(qx, qy)  // 负值
        if qx > qy {
            return (inner - cornerRadius, Vector2(x: sx, y: 0))
        }
        return (inner - cornerRadius, Vector2(x: 0, y: sy))
    }
}

// ===== Sources/BalloonCore/HitTest.swift =====

/// 命中测试（P4交互）：按`BalloonSnapshot.vertices`判断世界坐标点落在哪只气球上，以及矩形选框选中哪些气球。
/// 放在`BalloonCore`里是为了能在无GUI环境下单测；UI层只做事件分发。
public enum BalloonHitTest {
    /// 层级的绘制与命中顺序：前方在最上，其次普通层，最后后方层。
    public static let layerOrder: [BalloonLayer] = [.front, .normal, .behind]

    /// 点是否在气球内部（多环：外环内且不在任一孔环内）。
    public static func contains(_ balloon: BalloonSnapshot, point p: SIMD2<Float>) -> Bool {
        let loops = balloon.loops
        guard let outer = loops.first else { return false }
        if !pointInPolygon(balloon.vertices, range: outer, point: p) { return false }
        for hole in loops.dropFirst() where pointInPolygon(balloon.vertices, range: hole, point: p) {
            return false
        }
        return true
    }

    /// 命中最上面的一只：先按层级（前方 → 普通 → 后方），同层里取快照中靠后的（后画的在上）。
    public static func topmost(in balloons: [BalloonSnapshot], point p: SIMD2<Float>) -> BalloonID? {
        for layer in layerOrder {
            var hit: BalloonID?
            for b in balloons where b.layer == layer && contains(b, point: p) { hit = b.id }
            if let hit { return hit }
        }
        return nil
    }

    /// 矩形选框：外接盒与矩形相交且至少一个顶点落在矩形内的气球（框选只做UI，命中口径从宽）。
    public static func selection(in balloons: [BalloonSnapshot], rect: BoardRect) -> [BalloonID] {
        balloons.filter { b in
            for v in b.vertices where rect.contains(Vector2(x: Double(v.x), y: Double(v.y))) { return true }
            return false
        }.map { $0.id }
    }

    /// 射线法。`range`为顶点数组里的一段（一个环）。
    static func pointInPolygon(_ vertices: [SIMD2<Float>], range: Range<Int>, point p: SIMD2<Float>) -> Bool {
        var inside = false
        let count = range.count
        guard count >= 3 else { return false }
        var j = range.upperBound - 1
        for i in range {
            let a = vertices[i], b = vertices[j]
            if (a.y > p.y) != (b.y > p.y) {
                let t = (p.y - a.y) / (b.y - a.y)
                if p.x < a.x + t * (b.x - a.x) { inside.toggle() }
            }
            j = i
        }
        return inside
    }
}

public extension BalloonSnapshot {
    /// 各环在`vertices`里的范围（外环在前，孔环在后）。快照没带环信息时按单环处理。
    var loops: [Range<Int>] {
        guard !loopSizes.isEmpty else { return [0..<vertices.count] }
        var out: [Range<Int>] = []
        var start = 0
        for size in loopSizes where size > 0 {
            let end = min(start + size, vertices.count)
            if end > start { out.append(start..<end) }
            start = end
        }
        return out.isEmpty ? [0..<vertices.count] : out
    }
}

// ===== Sources/BalloonCore/InteractionBindings.swift =====

/// 修饰键组合（需求方2026-09-15：交互修饰键需可在设置里修改，这里是默认值）。
public struct ModifierCombo: Equatable, Codable, Sendable {
    public var command: Bool
    public var shift: Bool
    public var option: Bool
    public var control: Bool

    public init(command: Bool = false, shift: Bool = false, option: Bool = false, control: Bool = false) {
        self.command = command
        self.shift = shift
        self.option = option
        self.control = control
    }

    public var isEmpty: Bool { !command && !shift && !option && !control }

    /// 事件的修饰键集合是否正好匹配本组合再加上可选的附加键（附加键由调用方单独判定）。
    public func matches(command: Bool, shift: Bool, option: Bool, control: Bool, ignoring extra: ModifierCombo = ModifierCombo()) -> Bool {
        func eq(_ a: Bool, _ b: Bool, _ ignore: Bool) -> Bool { ignore ? true : a == b }
        return eq(command, self.command, extra.command)
            && eq(shift, self.shift, extra.shift)
            && eq(option, self.option, extra.option)
            && eq(control, self.control, extra.control)
    }
}

/// 鼠标交互的修饰键绑定（P5设置项，默认值由需求方2026-09-15确定）。
/// 左键点击本身不带修饰键时是选中与拖动，不在此列。
public struct InteractionBindings: Equatable, Codable, Sendable {
    /// 按压气球（外力从外向内作用在球皮上）。
    public var press: ModifierCombo
    /// 拉扯气球（外力从内向外）。
    public var pull: ModifierCombo
    /// 力度加倍的附加键。
    public var boost: ModifierCombo
    /// 唤起右键菜单（与macOS一致）。
    public var contextMenu: ModifierCombo
    /// 充气一次（需求方2026-09-15：左键一律是抓住，充气改用修饰键，避免与抓取冲突）。
    public var inflateOnce: ModifierCombo
    /// 放气一次。
    public var deflateOnce: ModifierCombo

    public init(press: ModifierCombo = ModifierCombo(command: true),
                pull: ModifierCombo = ModifierCombo(command: true, shift: true),
                boost: ModifierCombo = ModifierCombo(option: true),
                contextMenu: ModifierCombo = ModifierCombo(control: true),
                inflateOnce: ModifierCombo = ModifierCombo(option: true),
                deflateOnce: ModifierCombo = ModifierCombo(shift: true, option: true)) {
        self.press = press
        self.pull = pull
        self.boost = boost
        self.contextMenu = contextMenu
        self.inflateOnce = inflateOnce
        self.deflateOnce = deflateOnce
    }

    public static let `default` = InteractionBindings()
}

/// 事件里的修饰键状态（UI层转成它，`BalloonCore`不引AppKit）。
public struct InteractionModifiers: Equatable, Sendable {
    public var command: Bool
    public var shift: Bool
    public var option: Bool
    public var control: Bool

    public init(command: Bool = false, shift: Bool = false, option: Bool = false, control: Bool = false) {
        self.command = command
        self.shift = shift
        self.option = option
        self.control = control
    }
}

public extension InteractionBindings {
    /// 这组修饰键对应的球皮外力模式（都不匹配时为nil）。加力键作为附加键忽略。
    /// 拉扯优先于按压：默认绑定里拉扯是「按压 + shift」，先判更具体的那个。
    func surfaceForceMode(modifiers m: InteractionModifiers) -> SurfaceForceMode? {
        if !pull.isEmpty, pull.matches(command: m.command, shift: m.shift, option: m.option, control: m.control, ignoring: boost) {
            return .pull
        }
        if !press.isEmpty, press.matches(command: m.command, shift: m.shift, option: m.option, control: m.control, ignoring: boost) {
            return .press
        }
        return nil
    }

    /// 这组修饰键对应的一次性充放气动作（决策86）。先判球皮外力（它们要按住command），都不匹配时才看这里：
    /// option是充气一次、shift+option是放气一次；command+option是「按压并加力」，不是充气。
    func puffAction(modifiers m: InteractionModifiers) -> InflateMode? {
        if surfaceForceMode(modifiers: m) != nil { return nil }
        if !deflateOnce.isEmpty, deflateOnce.matches(command: m.command, shift: m.shift, option: m.option, control: m.control) {
            return .deflateOnce
        }
        if !inflateOnce.isEmpty, inflateOnce.matches(command: m.command, shift: m.shift, option: m.option, control: m.control) {
            return .once
        }
        return nil
    }

    /// 是否按下了加力键。
    func isBoosted(modifiers m: InteractionModifiers) -> Bool {
        if boost.isEmpty { return false }
        return (!boost.command || m.command) && (!boost.shift || m.shift)
            && (!boost.option || m.option) && (!boost.control || m.control)
    }
}

// ===== Sources/BalloonCore/LatexLaw.swift =====

/// 球皮张力律：Mooney-Rivlin双轴薄膜张力乘有限拉伸硬化因子。
///
/// T(λ) = 2·t0·(C1 + C2·λ²)·(1 - λ^-6)·H(λ)，H(λ) = 1 / (1 - ((λ² - 1)/(λ_max² - 1))^m)。
/// T单位N/m，随λ单调递增，λ→λ_max时趋于无限大。见算法设计5.3。
public struct LatexLaw: Equatable, Sendable {
    /// Mooney-Rivlin常数C1，Pa（推测值）。
    public var c1: Double
    /// Mooney-Rivlin常数C2，Pa（推测值）。
    public var c2: Double
    /// 未拉伸厚度，m。
    public var t0: Double
    /// 极限拉伸比（剪影方向）。
    public var lambdaMax: Double
    /// 硬化指数m_h。
    public var hardenExponent: Double

    public init(c1: Double, c2: Double, t0: Double, lambdaMax: Double, hardenExponent: Double) {
        self.c1 = c1
        self.c2 = c2
        self.t0 = t0
        self.lambdaMax = lambdaMax
        self.hardenExponent = hardenExponent
    }

    /// 2026-09-14按需求方实测平铺尺寸标定的默认律（见`scripts/physics/derive_defaults.py`）。
    public static let calibrated: LatexLaw = LatexLaw(
        c1: 0.18e6,
        c2: 0.018e6,
        t0: BalloonCalibration.unstretchedThickness,
        lambdaMax: BalloonCalibration.lambdaMax,
        hardenExponent: 4.0
    )

    /// 有限拉伸硬化因子H(λ)。
    public func hardening(_ lambda: Double) -> Double {
        let x = (lambda * lambda - 1.0) / (lambdaMax * lambdaMax - 1.0)
        if x <= 0 { return 1.0 }
        if x >= 1 { return Double.infinity }
        return 1.0 / (1.0 - pow(x, hardenExponent))
    }

    /// 与试验脚本一致的裁剪版硬化因子（x截断到0.999），用于动力学中避免无限大。
    public func hardeningClamped(_ lambda: Double) -> Double {
        var x = (lambda * lambda - 1.0) / (lambdaMax * lambdaMax - 1.0)
        if x <= 0 { return 1.0 }
        x = min(x, 0.999)
        return 1.0 / (1.0 - pow(x, hardenExponent))
    }

    /// 膜张力T(λ)，N/m。λ ≤ 1时为0（乳胶不承压）。
    public func tension(_ lambda: Double) -> Double {
        if lambda <= 1.0 { return 0.0 }
        return 2.0 * t0 * (c1 + c2 * lambda * lambda) * (1.0 - pow(lambda, -6.0)) * hardeningClamped(lambda)
    }

    /// 球形气球平衡压差Δp = 2T/(λ·r0)，r0为未拉伸半径。
    public func sphereOverpressure(lambda: Double, r0: Double) -> Double {
        2.0 * tension(lambda) / (lambda * r0)
    }

    /// 张力律小拉伸斜率dT/dλ在λ=1处的值：12·t0·C1。
    public var initialTensionSlope: Double { 12.0 * t0 * c1 }

    /// 张力律切线斜率的中心差分近似（与试验脚本一致，步长0.01）。
    public func tensionSlope(at lambda: Double) -> Double {
        let base = max(lambda, 1.0)
        let a = base + 0.01
        let b = max(base - 0.01, 1.0)
        if a <= 1.0 { return initialTensionSlope }
        return (tension(a) - tension(b)) / (a - b)
    }
}

/// 12英寸气球的实测标定（需求方2026-09-14提供平铺尺寸并约定12英寸与16英寸口径）。
public enum BalloonCalibration {
    /// 平铺主体宽度，m。
    public static let flatBodyWidth: Double = 0.070
    /// 平铺主体长度，m。
    public static let flatBodyLength: Double = 0.075
    /// 平铺可充气部分含气嘴全长，m。
    public static let flatTotalLength: Double = 0.135
    /// 平铺气嘴宽度，m（照片估读）。
    public static let flatNeckWidth: Double = 0.024
    /// 标准状态主体剪影宽度，m（12英寸）。
    public static let standardBodyWidth: Double = 12.0 * PhysicsConstants.inch
    /// 极限状态主体剪影宽度，m（16英寸）。
    public static let maxBodyWidth: Double = 16.0 * PhysicsConstants.inch
    /// 乳胶密度，kg/m³（推测）。
    public static let latexDensity: Double = 930.0

    /// 剪影方向标准拉伸比λ_std = 30.48/7.0。
    public static var lambdaStd: Double { standardBodyWidth / flatBodyWidth }
    /// 剪影方向极限拉伸比λ_max = 40.64/7.0。
    public static var lambdaMax: Double { maxBodyWidth / flatBodyWidth }
    /// 未拉伸乳胶双层面积，m²：主体按椭圆、气嘴按矩形。
    public static var unstretchedAreaTwoLayers: Double {
        let body = Double.pi / 4.0 * flatBodyLength * flatBodyWidth
        let neck = (flatTotalLength - flatBodyLength) * flatNeckWidth
        return 2.0 * (body + neck)
    }
    /// 未拉伸厚度t0，m。
    public static var unstretchedThickness: Double {
        PhysicsConstants.latexMass / latexDensity / unstretchedAreaTwoLayers
    }
}

/// 柔软程度滑块到张力缩放k(s)与形状匹配刚度β(s)的映射（算法设计5.3与5.5，Q27已确认）。
public enum SoftnessMapping {
    /// 张力缩放k(s) = 10^((50 - s)/25)；s=0与s=100为离散模式，调用方单独处理。
    public static func tensionScale(_ softness: Double) -> Double {
        pow(10.0, (50.0 - softness) / 25.0)
    }

    /// 形状匹配每子步推进比例β(s) = max(0.01, 0.05·10^((50 - s)/100))。
    public static func shapeMatchingBeta(_ softness: Double) -> Double {
        max(0.01, 0.05 * pow(10.0, (50.0 - softness) / 100.0))
    }

    /// 摩擦滑块f∈[0,100]到摩擦系数：μ = 0.25·(f/100)/(1 - f/100)，f=100为无限大（不滑动）。
    public static func frictionCoefficient(_ slider: Double) -> Double {
        let f = min(max(slider, 0.0), 100.0) / 100.0
        if f >= 1.0 { return Double.infinity }
        return 0.25 * f / (1.0 - f)
    }
}

// ===== Sources/BalloonCore/LegacyPhysicsWorld.swift =====

/// Spike A的刚体气球状态（屏幕点单位），仅供`LegacyPhysicsWorld`与原型App使用。
public struct BalloonState: Equatable, Sendable {
    public var center: Vector2
    public var velocity: Vector2
    public var radius: Double
    public var squeeze: Double
    public var isBehindWindows: Bool
    public var blockerIDs: Set<Int>

    public init(
        center: Vector2,
        velocity: Vector2,
        radius: Double = 58,
        squeeze: Double = 0,
        isBehindWindows: Bool = false,
        blockerIDs: Set<Int> = []
    ) {
        self.center = center
        self.velocity = velocity
        self.radius = radius
        self.squeeze = squeeze
        self.isBehindWindows = isBehindWindows
        self.blockerIDs = blockerIDs
    }
}

/// Spike A的圆形刚体气球世界（屏幕点单位）。P1.6起改名为`LegacyPhysicsWorld`，保留为L4最低档与回归基准；
/// 软体世界见`PhysicsWorld.swift`。
public final class LegacyPhysicsWorld {
    public var bounds: BoardRect
    public private(set) var balloon: BalloonState

    private var compressionDuration: Double = 0
    private var compressionBlockerIDs: Set<Int> = []
    private let retreatDelay: Double = 0.16

    public init(bounds: BoardRect, balloon: BalloonState) {
        self.bounds = bounds
        self.balloon = balloon
    }

    public func reset(center: Vector2? = nil) {
        let fallback = Vector2(x: bounds.center.x, y: bounds.center.y + bounds.height * 0.15)
        balloon = BalloonState(
            center: center ?? fallback,
            velocity: Vector2(x: 145, y: 95),
            radius: balloon.radius
        )
        compressionDuration = 0
        compressionBlockerIDs.removeAll()
    }

    public func step(deltaTime rawDeltaTime: Double, obstacles: [WindowObstacle]) {
        let dt = rawDeltaTime.clamped(to: 1.0 / 240.0 ... 1.0 / 30.0)
        balloon.squeeze *= pow(0.08, dt)

        if balloon.isBehindWindows {
            updateRetreatState(obstacles: obstacles)
        }

        balloon.velocity.y += 7 * dt
        balloon.velocity = balloon.velocity * pow(0.985, dt)
        balloon.center = balloon.center + balloon.velocity * dt
        resolveBoardEdges()

        guard !balloon.isBehindWindows else { return }

        var contacts: [(obstacle: WindowObstacle, normal: Vector2, penetration: Double, isSwept: Bool)] = []
        for obstacle in obstacles {
            if let contact = circleContact(with: obstacle.frame) {
                contacts.append((obstacle, contact.normal, contact.penetration, false))
            } else if let normal = sweptContactNormal(for: obstacle) {
                contacts.append((obstacle, normal, 0.5, true))
            }
        }

        let physicalContacts = contacts.filter { !$0.isSwept }
        let opposedContacts = physicalContacts.contains { first in
            physicalContacts.contains { second in
                first.obstacle.id != second.obstacle.id && first.normal.dot(second.normal) < -0.55
            }
        }
        let severeContact = physicalContacts.contains { $0.penetration > balloon.radius * 0.58 }
        let isCompressed = opposedContacts || severeContact

        if isCompressed {
            compressionDuration += dt
            compressionBlockerIDs.formUnion(physicalContacts.map(\.obstacle.id))
        } else {
            compressionDuration = max(0, compressionDuration - dt * 2)
            if compressionDuration == 0 {
                compressionBlockerIDs.removeAll()
            }
        }

        if compressionDuration >= retreatDelay, !compressionBlockerIDs.isEmpty {
            balloon.isBehindWindows = true
            balloon.blockerIDs = compressionBlockerIDs
            balloon.squeeze = max(balloon.squeeze, 0.9)
            balloon.velocity = balloon.velocity * 0.55
            compressionDuration = 0
            compressionBlockerIDs.removeAll()
            return
        }

        for contact in contacts.sorted(by: { $0.penetration > $1.penetration }) {
            resolve(contact: (
                obstacle: contact.obstacle,
                normal: contact.normal,
                penetration: contact.penetration
            ))
        }
    }

    private func resolveBoardEdges() {
        let radius = balloon.radius
        let restitution = 0.82

        if balloon.center.x - radius < bounds.minX {
            balloon.center.x = bounds.minX + radius
            balloon.velocity.x = abs(balloon.velocity.x) * restitution
            balloon.squeeze = max(balloon.squeeze, 0.24)
        } else if balloon.center.x + radius > bounds.maxX {
            balloon.center.x = bounds.maxX - radius
            balloon.velocity.x = -abs(balloon.velocity.x) * restitution
            balloon.squeeze = max(balloon.squeeze, 0.24)
        }

        if balloon.center.y - radius < bounds.minY {
            balloon.center.y = bounds.minY + radius
            balloon.velocity.y = abs(balloon.velocity.y) * restitution
            balloon.squeeze = max(balloon.squeeze, 0.24)
        } else if balloon.center.y + radius > bounds.maxY {
            balloon.center.y = bounds.maxY - radius
            balloon.velocity.y = -abs(balloon.velocity.y) * restitution
            balloon.squeeze = max(balloon.squeeze, 0.24)
        }
    }

    private func circleContact(with rect: BoardRect) -> (normal: Vector2, penetration: Double)? {
        let nearest = Vector2(
            x: balloon.center.x.clamped(to: rect.minX ... rect.maxX),
            y: balloon.center.y.clamped(to: rect.minY ... rect.maxY)
        )
        let offset = balloon.center - nearest
        let distance = offset.length

        if distance > 0.000_001 {
            let penetration = balloon.radius - distance
            guard penetration > 0 else { return nil }
            return (offset / distance, penetration)
        }

        guard rect.contains(balloon.center) else { return nil }
        let candidates: [(Vector2, Double)] = [
            (Vector2(x: -1, y: 0), balloon.center.x - rect.minX),
            (Vector2(x: 1, y: 0), rect.maxX - balloon.center.x),
            (Vector2(x: 0, y: -1), balloon.center.y - rect.minY),
            (Vector2(x: 0, y: 1), rect.maxY - balloon.center.y)
        ]
        let nearestEdge = candidates.min(by: { $0.1 < $1.1 })!
        return (nearestEdge.0, balloon.radius + nearestEdge.1)
    }

    private func sweptContactNormal(for obstacle: WindowObstacle) -> Vector2? {
        guard let previousFrame = obstacle.previousFrame else { return nil }
        let movement = obstacle.frame.center - previousFrame.center
        guard movement.length > 0.5 else { return nil }

        let relativeEnd = balloon.center - movement
        return segmentEntryNormal(
            from: balloon.center,
            to: relativeEnd,
            through: previousFrame.expanded(by: balloon.radius)
        )
    }

    private func segmentEntryNormal(from start: Vector2, to end: Vector2, through rect: BoardRect) -> Vector2? {
        let direction = end - start
        var entryTime = 0.0
        var exitTime = 1.0
        var entryNormal = Vector2.zero

        let axes: [(start: Double, delta: Double, minimum: Double, maximum: Double, lowNormal: Vector2, highNormal: Vector2)] = [
            (start.x, direction.x, rect.minX, rect.maxX, Vector2(x: -1, y: 0), Vector2(x: 1, y: 0)),
            (start.y, direction.y, rect.minY, rect.maxY, Vector2(x: 0, y: -1), Vector2(x: 0, y: 1))
        ]

        for axis in axes {
            if abs(axis.delta) < 0.000_001 {
                guard axis.start >= axis.minimum && axis.start <= axis.maximum else { return nil }
                continue
            }

            let lowTime = (axis.minimum - axis.start) / axis.delta
            let highTime = (axis.maximum - axis.start) / axis.delta
            let axisEntry: Double
            let axisExit: Double
            let normal: Vector2
            if lowTime < highTime {
                axisEntry = lowTime
                axisExit = highTime
                normal = axis.lowNormal
            } else {
                axisEntry = highTime
                axisExit = lowTime
                normal = axis.highNormal
            }

            if axisEntry > entryTime {
                entryTime = axisEntry
                entryNormal = normal
            }
            exitTime = min(exitTime, axisExit)
            guard entryTime <= exitTime else { return nil }
        }

        guard entryTime >= 0, entryTime <= 1, entryNormal != .zero else { return nil }
        return entryNormal
    }

    private func resolve(contact: (obstacle: WindowObstacle, normal: Vector2, penetration: Double)) {
        balloon.center = balloon.center + contact.normal * (contact.penetration + 0.5)
        let relativeVelocity = balloon.velocity - contact.obstacle.velocity
        let closingSpeed = relativeVelocity.dot(contact.normal)
        if closingSpeed < 0 {
            balloon.velocity = balloon.velocity - contact.normal * (1.72 * closingSpeed)
            balloon.velocity = balloon.velocity + contact.obstacle.velocity * 0.18
        }
        balloon.squeeze = max(balloon.squeeze, (contact.penetration / balloon.radius).clamped(to: 0 ... 1))
    }

    private func updateRetreatState(obstacles: [WindowObstacle]) {
        let blockers = obstacles.filter { balloon.blockerIDs.contains($0.id) }
        let stillBlocked = blockers.contains { obstacle in
            obstacle.frame.expanded(by: balloon.radius + 18).contains(balloon.center)
        }

        if blockers.isEmpty || !stillBlocked {
            balloon.isBehindWindows = false
            balloon.blockerIDs.removeAll()
            balloon.velocity = balloon.velocity + Vector2(x: 35, y: 25)
        }
    }
}

// ===== Sources/BalloonCore/MeshAsset.swift =====

// `*.balloonmesh`资产的数据类型（技术架构第6节v1.1）与加载为软体的入口。放在`BalloonCore`是为了让世界能直接消费资产
// （`WorldCommand.registerMesh`）；生成算法在`BalloonMeshKit`。

/// 环信息：在顶点数组中的起止。
public struct LoopInfo: Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case outer
        case hole
    }
    public var kind: Kind
    public var start: Int
    public var count: Int

    public init(kind: Kind, start: Int, count: Int) {
        self.kind = kind
        self.start = start
        self.count = count
    }
}

/// 划分出的腔。
public struct PlannedChamber: Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// 团块腔：等效球体积映射。
        case blob
        /// 环形腔扇区（donut）：腔间直接相邻。
        case ringSector
    }
    public var name: String
    public var kind: Kind
    /// 多边形顶点序列（逆时针，含与喉道共享的角点；孔环部分按孔环方向）。
    public var vertexIDs: [Int]
    public var lambdaStd: Double
    /// 相邻喉道名（形状匹配簇 = 腔 + 相邻喉道区，气嘴除外）。
    public var adjacentThroats: [String]
    /// 直接相邻的腔名（环形扇区）。
    public var adjacentChambers: [String]
    /// 球皮厚度因子覆盖（nil = 1.0）。
    public var thicknessScale: Double?
    /// 为true表示`lambdaStd`是人工覆盖值，运行时不再按压力一致推导（决策55）。
    public var lambdaStdExplicit: Bool?

    public init(name: String, kind: Kind, vertexIDs: [Int], lambdaStd: Double, adjacentThroats: [String], adjacentChambers: [String]) {
        self.name = name
        self.kind = kind
        self.vertexIDs = vertexIDs
        self.lambdaStd = lambdaStd
        self.adjacentThroats = adjacentThroats
        self.adjacentChambers = adjacentChambers
    }
}

/// 划分出的喉道区。
public struct PlannedThroat: Equatable, Codable, Sendable {
    public var name: String
    /// 多边形顶点序列（逆时针）：两段膜边加两条弦；气嘴区为6个连续顶点。
    public var vertexIDs: [Int]
    /// 两侧膜边区间（含角点）。
    public var sideRanges: [ClosedRange<Int>]
    /// 相邻腔名（气嘴只有一个）。
    public var neighbors: [String]
    public var lambdaStd: Double
    public var isNozzle: Bool
    /// 球皮厚度因子覆盖（nil：普通喉道1.0，气嘴自动定厚）。
    public var thicknessScale: Double?

    public init(name: String, vertexIDs: [Int], sideRanges: [ClosedRange<Int>], neighbors: [String], lambdaStd: Double, isNozzle: Bool) {
        self.name = name
        self.vertexIDs = vertexIDs
        self.sideRanges = sideRanges
        self.neighbors = neighbors
        self.lambdaStd = lambdaStd
        self.isNozzle = isNozzle
    }
}

/// 区域划分结果（设计5.9第1到4步）。
public struct RegionPlan: Equatable, Codable, Sendable {
    /// 重采样后的标准形态顶点（外环 + 孔环），米。
    public var positions: [Vector2]
    public var loops: [LoopInfo]
    public var chambers: [PlannedChamber]
    public var throats: [PlannedThroat]
    /// 气嘴顶点：唇对与结对（外环顶点编号）。
    public var nozzle: NozzleIndices
    /// 每个外环顶点的骨架脚点（内向弦的中点），未充气形态用。
    public var skeletonFeet: [Vector2]
    /// 每个外环顶点的局部宽度（内向弦长），诊断与审阅用。
    public var localWidths: [Double]
    /// 人工可读的警告（细段膜边不足等）。
    public var warnings: [String]

    public init(positions: [Vector2], loops: [LoopInfo], chambers: [PlannedChamber], throats: [PlannedThroat], nozzle: NozzleIndices,
                skeletonFeet: [Vector2], localWidths: [Double], warnings: [String]) {
        self.positions = positions
        self.loops = loops
        self.chambers = chambers
        self.throats = throats
        self.nozzle = nozzle
        self.skeletonFeet = skeletonFeet
        self.localWidths = localWidths
        self.warnings = warnings
    }
}

public struct NozzleIndices: Equatable, Codable, Sendable {
    public var regionName: String
    public var vertices: [Int]
    public var lips: [Int]
    public var knot: [Int]
    public var axis: Vector2
    /// 结口端逐级增厚倍数[结边, 唇边]（相对气嘴区厚度；nil用`MeshInstantiation.nozzleTipThickeningDefault`）。
    public var tipThickening: [Double]?
    /// 气嘴λ上限相对λ_std的倍数（nil用`MeshInstantiation.nozzleMaxStretchRatio`）。
    public var maxStretchRatio: Double?
    /// 颈根过渡带长度，米（nil用颈根宽×`MeshInstantiation.nozzleTransitionLengthRatio`）。
    public var transitionLength: Double?

    public init(regionName: String, vertices: [Int], lips: [Int], knot: [Int], axis: Vector2) {
        self.regionName = regionName
        self.vertices = vertices
        self.lips = lips
        self.knot = knot
        self.axis = axis
    }
}

/// 三帧关键形态与逐区域面积表。
public struct Keyframes: Equatable, Codable, Sendable {
    public var deflated: [Vector2]
    public var standard: [Vector2]
    public var max: [Vector2]

    public init(deflated: [Vector2], standard: [Vector2], max: [Vector2]) {
        self.deflated = deflated
        self.standard = standard
        self.max = max
    }
}

/// 面积表：s_key∈[-1,1]的65点单调采样。
public struct AreaTable: Equatable, Codable, Sendable {
    public static let sampleCount = 65
    public var regionName: String
    public var values: [Double]

    public init(regionName: String, values: [Double]) {
        self.regionName = regionName
        self.values = values
    }

    /// 由目标面积反查s_key（分段线性），越界时截到[-1,1]。
    public func shapeParameter(forArea a: Double) -> Double {
        let n = values.count
        if n < 2 { return 0 }
        if a <= values[0] { return -1 }
        if a >= values[n - 1] { return 1 }
        var lo = 0, hi = n - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if values[mid] <= a { lo = mid } else { hi = mid }
        }
        let f = (a - values[lo]) / max(values[hi] - values[lo], 1e-18)
        let sLo = -1.0 + 2.0 * Double(lo) / Double(n - 1)
        let sHi = -1.0 + 2.0 * Double(hi) / Double(n - 1)
        return sLo + (sHi - sLo) * f
    }
}

/// 内部网格：三角形、内部顶点及其均值坐标权重。
public struct InteriorMesh: Equatable, Codable, Sendable {
    public struct Weights: Equatable, Codable, Sendable {
        public var indices: [Int]
        public var weights: [Double]

        public init(indices: [Int], weights: [Double]) {
            self.indices = indices
            self.weights = weights
        }
    }
    /// 三角索引（边界顶点编号 < vertexCount，内部顶点编号 ≥ vertexCount 按`interiorPoints`顺序）。
    public var triangles: [[Int]]
    /// 内部顶点在标准形态下的位置。
    public var interiorPoints: [Vector2]
    /// 内部顶点对边界顶点的均值坐标权重。
    public var meanValueWeights: [Weights]
    /// 每个顶点（边界 + 内部）到边界的归一化距离（边界为0，最远内部点为1）。
    public var boundaryDistance: [Double]
    /// UV（标准形态包围盒归一化）。
    public var uv: [Vector2]

    public init(triangles: [[Int]], interiorPoints: [Vector2], meanValueWeights: [Weights], boundaryDistance: [Double], uv: [Vector2]) {
        self.triangles = triangles
        self.interiorPoints = interiorPoints
        self.meanValueWeights = meanValueWeights
        self.boundaryDistance = boundaryDistance
        self.uv = uv
    }
}

/// `*.balloonmesh`资产（技术架构第6节v1.1：腔用顶点序列而不是区间，环列表含孔，面积表为65值数组）。
public struct BalloonMeshAsset: Equatable, Codable, Sendable {
    public var schema: String = "balloonmesh/1.1"
    public var shape: String
    public var sourceSVG: String?
    public var sourceSHA256: String?
    public var vertexCount: Int
    public var loops: [LoopInfo]
    public var keyframes: Keyframes
    public var unstretchedEdgeLength: [Double]
    public var lambdaMax: Double
    public var chambers: [PlannedChamber]
    public var throats: [PlannedThroat]
    public var nozzle: NozzleIndices
    public var areaTables: [AreaTable]
    public var interior: InteriorMesh
    public var units: String = "meters, standard keyframe scaled so the 12in round balloon has diameter 0.3048"

    public init(shape: String, sourceSVG: String?, sourceSHA256: String?, vertexCount: Int, loops: [LoopInfo], keyframes: Keyframes,
                unstretchedEdgeLength: [Double], lambdaMax: Double, chambers: [PlannedChamber], throats: [PlannedThroat],
                nozzle: NozzleIndices, areaTables: [AreaTable], interior: InteriorMesh) {
        self.shape = shape
        self.sourceSVG = sourceSVG
        self.sourceSHA256 = sourceSHA256
        self.vertexCount = vertexCount
        self.loops = loops
        self.keyframes = keyframes
        self.unstretchedEdgeLength = unstretchedEdgeLength
        self.lambdaMax = lambdaMax
        self.chambers = chambers
        self.throats = throats
        self.nozzle = nozzle
        self.areaTables = areaTables
        self.interior = interior
    }

    public func jsonData() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return try enc.encode(self)
    }

    public static func load(_ data: Data) throws -> BalloonMeshAsset {
        try JSONDecoder().decode(BalloonMeshAsset.self, from: data)
    }
}


/// 把资产实例化为P1软体（`BalloonBody`加载，指引P2验收）。
public enum MeshInstantiation {
    /// 由腔、喉道与气嘴定义建立`Region`列表（标准面积按给定顶点位置计算，A_defl = A_std/λ_std²），并按设计5.5配置簇
    /// （腔 + 相邻喉道区，气嘴除外，指引4.1决策38）。
    public static func makeRegions(chambers: [PlannedChamber], throats: [PlannedThroat], nozzle: NozzleIndices,
                                   positions: [Vector2]) -> (regions: [Region], nozzle: NozzleDescriptor?) {
        var regions: [Region] = []
        for ch in chambers {
            let a = PolygonMath.signedArea(of: positions, indices: ch.vertexIDs)
            let region = Region(name: ch.name, kind: .chamber, vertexIDs: ch.vertexIDs, standardArea: a, lambdaStd: ch.lambdaStd)
            if ch.kind == .ringSector { region.volumeModel = .tube; region.maxLambdaFraction = 0.9 }
            if let t = ch.thicknessScale { region.thicknessScale = t }
            // 只对团块腔按压力一致推导λ_std（决策60）：环形扇区是同一根管子的任意切片，各自推导出略不同的λ_std后
            // 极限轮廓在扇区边界出现台阶（donut极限预览复现），扇区共用标定值或覆盖值。
            region.derivesLambdaStdFromThickness = ch.kind == .blob && ch.lambdaStdExplicit != true
            regions.append(region)
        }
        var nozzleDescriptor: NozzleDescriptor? = nil
        for th in throats {
            let a = PolygonMath.signedArea(of: positions, indices: th.vertexIDs)
            let region = Region(name: th.name, kind: .throat, vertexIDs: th.vertexIDs, standardArea: a, lambdaStd: th.lambdaStd)
            region.branchLambda = th.lambdaStd  // 资产喉道按自身标准状态所在的分支求λ（决策75）
            region.derivesThicknessFromChamberPressure = !th.isNozzle  // 决策74
            if th.isNozzle {
                region.thicknessScale = th.thicknessScale ?? MeshInstantiation.nozzleThicknessDefault
                region.derivesLambdaStdFromThickness = true
                region.lambdaCapRatio = nozzle.maxStretchRatio ?? MeshInstantiation.nozzleMaxStretchRatio
                // 结口端逐级增厚：角点→结边取1，结→唇边取tip[0]，唇边取tip[1]（边以起点顶点编号标识，气嘴顶点沿环连续）
                let v = th.vertexIDs
                let tip = nozzle.tipThickening ?? MeshInstantiation.nozzleTipThickeningDefault
                if v.count == 6, tip.count >= 2 {
                    var factors: [Int: Double] = [:]
                    if tip[0] != 1 { factors[v[1]] = tip[0]; factors[v[3]] = tip[0] }
                    if tip[1] != 1 { factors[v[2]] = tip[1] }
                    region.edgeThicknessFactors = factors
                }
            } else if let t = th.thicknessScale {
                region.thicknessScale = t
            }
            regions.append(region)
            if th.isNozzle, let chamber = th.neighbors.first, let ci = regions.firstIndex(where: { $0.name == chamber }) {
                var descriptor = NozzleDescriptor(regionIndex: regions.count - 1, chamberIndex: ci,
                                                  knotA: nozzle.knot[0], knotB: nozzle.knot[1],
                                                  lipA: nozzle.lips[0], lipB: nozzle.lips[1])
                let rootWidth = positions[th.vertexIDs[0]].distance(to: positions[th.vertexIDs[th.vertexIDs.count - 1]])
                descriptor.transitionLength = nozzle.transitionLength ?? rootWidth * MeshInstantiation.nozzleTransitionLengthRatio
                nozzleDescriptor = descriptor
            }
        }
        // 环形扇区（donut）：每个扇区的形状匹配簇取整环（全部扇区顶点），否则只经径向弦角点耦合的扇区会相互滑动、整环屈曲
        let ringVertices: [Int] = chambers.contains { $0.kind == .ringSector }
            ? chambers.filter { $0.kind == .ringSector }.reduce([Int]()) { ShapeBuilders.mergedCluster($0, $1.vertexIDs) } : []
        for ch in chambers {
            guard let ci = regions.firstIndex(where: { $0.name == ch.name }) else { continue }
            var cluster = ch.kind == .ringSector ? ringVertices : ch.vertexIDs
            for tn in ch.adjacentThroats where tn != nozzle.regionName {
                if let th = throats.first(where: { $0.name == tn }) {
                    cluster = ShapeBuilders.mergedCluster(cluster, th.vertexIDs)
                }
            }
            regions[ci].clusterIDs = cluster
        }
        return (regions, nozzleDescriptor)
    }

    /// 由资产建立软体与气体网络（标准气量，气嘴打结），并装上三帧关键形态与面积表供形状匹配按s_key混合（设计5.5）。
    /// 气嘴默认厚度因子（需求方口径：颈与主体厚度接近，2D近似下取2.5使极限时颈的膨胀比≈主体的1.3倍）：标准λ≈1.02、极限λ≈1.35。覆盖`thicknessByRegion.nozzle`可调。
    public static let nozzleThicknessDefault = 1.0
    /// 结口端逐级增厚默认值[结边, 唇边]：颈根与主体一样鼓起，越靠结口越厚越不鼓，形成梨形过渡。覆盖`nozzleTipThickening`可调。
    public static let nozzleTipThickeningDefault: [Double] = [2.0, 4.0]
    /// 气嘴λ相对λ_std的上限倍数（见`Region.lambdaCap`）。
    public static let nozzleMaxStretchRatio = 2.0
    /// 颈根过渡带长度 = 颈根宽×此倍数（决策61）。覆盖`nozzleTransitionLength`（米）。
    public static let nozzleTransitionLengthRatio = 2.0

    /// - Parameter sizeScale: 尺寸倍率（Q41，按形状由设置给出）：三帧坐标乘s，面积表乘s²，其余口径不变。
    public static func makeBalloon(asset: BalloonMeshAsset, law: LatexLaw = .calibrated, conductanceScale: Double = 1.0,
                                   initialSpecies: GasSpecies = .air, sizeScale: Double = 1.0) -> (SoftBalloon, GasNetwork) {
        let s = sizeScale.isFinite && sizeScale > 0 ? sizeScale : 1.0
        let standard = s == 1.0 ? asset.keyframes.standard : asset.keyframes.standard.map { $0 * s }
        let deflated = s == 1.0 ? asset.keyframes.deflated : asset.keyframes.deflated.map { $0 * s }
        let maxFrame = s == 1.0 ? asset.keyframes.max : asset.keyframes.max.map { $0 * s }
        let (regions, nozzle) = makeRegions(chambers: asset.chambers, throats: asset.throats, nozzle: asset.nozzle,
                                            positions: standard)
        let loops = asset.loops.map { $0.count }
        let balloon = SoftBalloon(positions: standard, regions: regions, law: law, nozzle: nozzle, loops: loops)
        var tables: [[Double]] = []
        for r in balloon.regions {
            let values = asset.areaTables.first { $0.regionName == r.name }?.values ?? []
            tables.append(s == 1.0 ? values : values.map { $0 * s * s })
        }
        balloon.keyframeSet = KeyframeSet(deflated: deflated, standard: standard, max: maxFrame, areaTables: tables)
        let gas = GasNetwork(balloon: balloon, law: law, conductanceScale: conductanceScale, initialSpecies: initialSpecies, initialFill: 1.0)
        return (balloon, gas)
    }
}

// ===== Sources/BalloonCore/Obstacles.swift =====

/// 气球所在层级。Q19已确认：只有同一层级的气球互碰，不同层级不互碰；只有`.normal`层与窗口发生接触。
public enum BalloonLayer: String, Codable, Sendable, CaseIterable {
    /// 窗口后方（桌面层）。
    case behind
    /// 普通窗口层。
    case normal
    /// 所有窗口前方（最前层）。
    case front
}

/// 窗口障碍物。Spike A时期以屏幕点为单位喂给`LegacyPhysicsWorld`；软体世界要求`WindowTracker`换算成米（世界坐标）后传入。
public struct WindowObstacle: Equatable, Sendable {
    public var id: Int
    public var frame: BoardRect
    /// 上一次采样的矩形，用于采样间扫掠检测。
    public var previousFrame: BoardRect?
    /// 由相邻两次矩形差分得到的速度。
    public var velocity: Vector2
    /// 该窗口阻挡的气球层级（普通应用窗口阻挡`.normal`层）。
    public var layer: BalloonLayer
    /// 圆角半径（与`frame`同单位；约10 pt折算到世界尺度）。
    public var cornerRadius: Double

    public init(
        id: Int,
        frame: BoardRect,
        previousFrame: BoardRect? = nil,
        velocity: Vector2 = .zero,
        layer: BalloonLayer = .normal,
        cornerRadius: Double = 0
    ) {
        self.id = id
        self.frame = frame
        self.previousFrame = previousFrame
        self.velocity = velocity
        self.layer = layer
        self.cornerRadius = cornerRadius
    }

    /// 圆角矩形符号距离场。
    public var sdf: RoundedRectSDF { RoundedRectSDF(rect: frame, cornerRadius: cornerRadius) }
}

/// 一块显示器的允许区域（米，世界坐标）。多显示器五种模式的区域计算属`DisplayManager`，世界只消费结果。
public struct DisplayRegion: Equatable, Sendable {
    public var id: Int
    public var frame: BoardRect

    public init(id: Int, frame: BoardRect) {
        self.id = id
        self.frame = frame
    }
}

/// 障碍物快照：由`WindowTracker`按设置过滤后提供，世界每个tick消费一份。全部单位为米。
public struct ObstacleSnapshot: Equatable, Sendable {
    /// 采样时间戳，秒（任意单调时钟）。
    public var timestamp: Double
    /// 允许区域列表。
    public var displays: [DisplayRegion]
    /// 窗口障碍物列表。
    public var windows: [WindowObstacle]

    public init(timestamp: Double = 0, displays: [DisplayRegion] = [], windows: [WindowObstacle] = []) {
        self.timestamp = timestamp
        self.displays = displays
        self.windows = windows
    }

    public static let empty = ObstacleSnapshot()

    /// 全部允许区域的外接矩形；没有显示器时为nil。
    public var allowedBounds: BoardRect? {
        guard let first = displays.first else { return nil }
        var minX = first.frame.minX, maxX = first.frame.maxX
        var minY = first.frame.minY, maxY = first.frame.maxY
        for d in displays.dropFirst() {
            minX = min(minX, d.frame.minX); maxX = max(maxX, d.frame.maxX)
            minY = min(minY, d.frame.minY); maxY = max(maxY, d.frame.maxY)
        }
        return BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

// ===== Sources/BalloonCore/PhysicsConstants.swift =====

/// 物理常数与项目约定值。全部SI单位。来源见`data/physics/physics-data-sources.md`。
public enum PhysicsConstants {
    /// 摩尔气体常数，J/(mol·K)，CODATA 2022精确值。
    public static let gasConstant: Double = 8.314_462_618
    /// 标准重力加速度，m/s²，精确值。
    public static let standardGravity: Double = 9.806_65
    /// 标准大气压，Pa，精确值。
    public static let standardAtmosphere: Double = 101_325.0
    /// 环境温度，K（20°C，等温模型）。
    public static let environmentTemperature: Double = 293.15
    /// 英寸到米。
    public static let inch: Double = 0.0254
    /// 12英寸标准气球直径，m。
    public static let standardDiameter: Double = 12.0 * inch
    /// 球皮重量，kg（需求给定：12英寸加厚气球2.8 g）。
    public static let latexMass: Double = 2.8e-3
    /// 空气摩尔质量，kg/mol。
    public static let molarMassAir: Double = 28.97e-3
    /// 球体阻力系数（雷诺数1e4到1e5区间）。
    public static let dragCoefficientSphere: Double = 0.47
    /// 球体附加质量系数（势流理论）。
    public static let addedMassCoefficientSphere: Double = 0.5
    /// 液态水密度，kg/m³（20°C）。
    public static let waterDensity: Double = 998.21
    /// 2D面积到3D等效球体积的映射系数c = 4/(3√π)，使圆盘对应同半径球体。
    public static let areaToVolumeCoefficient: Double = 4.0 / (3.0 * Double.pi.squareRoot())

    /// 20°C、1 atm下的空气密度，由理想气体律给出。
    public static var airDensityStandard: Double {
        standardAtmosphere * molarMassAir / (gasConstant * environmentTemperature)
    }
}

/// 气体与液体物种。
public enum GasSpecies: String, CaseIterable, Codable, Sendable {
    case air, helium, hydrogen, carbonDioxide, liquidWater

    /// 摩尔质量，kg/mol。液态水按H2O摩尔质量记，但作为内容物时按体积记账。
    public var molarMass: Double {
        switch self {
        case .air: return 28.97e-3
        case .helium: return 4.0026e-3
        case .hydrogen: return 2.016e-3
        case .carbonDioxide: return 44.01e-3
        case .liquidWater: return 18.015e-3
        }
    }

    public var isLiquid: Bool { self == .liquidWater }

    /// 作为环境介质时的密度，kg/m³。气体按理想气体律随环境压强变化。
    public func environmentDensity(pressure: Double, temperature: Double) -> Double {
        if isLiquid { return PhysicsConstants.waterDensity }
        return pressure * molarMass / (PhysicsConstants.gasConstant * temperature)
    }
}

// ===== Sources/BalloonCore/PhysicsSettings.swift =====

/// 多显示器行为（需求4.1.4，五种模式）。区域计算属App层`DisplayManager`，世界只按模式决定边界约束的施加方式。
public enum BoundaryMode: String, Codable, Sendable, CaseIterable {
    /// 硬边界：允许区域边缘为硬墙。
    case hard
    /// 软边界：同硬边界，但被拖动中的气球不受边界约束。
    case soft
    /// 连接：允许区域为多矩形并集。
    case connected
    /// 广域：外接矩形为区域，屏外顶点受横向吸引力。
    case wideArea
    /// 选定显示器：等同硬边界，区域由App层给出。
    case selectedDisplays
}

/// 充气位置。
public enum GasPlacement: String, Codable, Sendable, CaseIterable {
    case nozzle
    case cursor
    case uniform
}

/// 放气位置（需求：气嘴凭空移除、气嘴向外放气带推力、鼠标位置、均匀）。
public enum DeflatePlacement: String, Codable, Sendable, CaseIterable {
    case nozzleRemove
    case nozzleVent
    case cursor
    case uniform
}

/// 过充恢复的扣减位置。
public enum RecoveryLocation: String, Codable, Sendable, CaseIterable {
    case skin
    case nozzle
}

/// 物理层设置：与技术架构第5节映射表一一对应的值类型，全部SI单位。由`SettingsStore`换算后整包传入`PhysicsWorld.step`，
/// 与上次不同时，环境类字段（气压、重力、柔软程度、介质密度）按「大幅变更过渡时长」线性过渡（Q20、Q21）。
public struct PhysicsSettings: Equatable, Codable, Sendable {
    // MARK: 环境（变更时过渡）
    /// 环境气压p_env，Pa，≥0。
    public var ambientPressure: Double = PhysicsConstants.standardAtmosphere
    /// 环境介质。
    public var ambientMedium: GasSpecies = .air
    /// 重力加速度大小（带符号），m/s²；负值翻转上下。
    public var gravity: Double = PhysicsConstants.standardGravity
    /// 全局气球柔软程度s_soft∈[0,100]；0为刚体模式，100为零张力模式。
    public var softness: Double = 50

    // MARK: 时间
    /// 时间速度倍率，0等同暂停，最大10。
    public var timeScale: Double = 1.0

    // MARK: 过渡
    /// 大幅变更过渡时长，s，默认与最低0.5。
    public var majorChangeTransitionDuration: Double = 0.5
    /// 单次充气平滑时长，s，默认0.1，可为0。
    public var singlePuffSmoothingDuration: Double = 0.1

    // MARK: 气量
    /// 启用过充。关闭时一切超过标准状态的充气动作被忽略。
    public var allowOverInflation: Bool = true
    /// 过充恢复速率滑块[0,100]；0不恢复，100为0.2 s从极限回到标准。需求方2026-09-15定默认为「60 s从极限回到标准」，
    /// 按需求的线性映射对应滑块1/3（整数滑块表示不了，见口径清单Q38）。
    public var overInflationRecoverySlider: Double = 100.0 * 0.2 / 60.0
    /// 过充恢复位置。
    public var overInflationRecoveryLocation: RecoveryLocation = .skin
    /// 单次充气量，m³（环境压强口径的体积）。
    public var singleInflateVolume: Double = 771.12e-6
    /// 单次放气量，m³。
    public var singleDeflateVolume: Double = 771.12e-6
    /// 充气位置。
    public var inflatePlacement: GasPlacement = .nozzle
    /// 放气位置。
    public var deflatePlacement: DeflatePlacement = .nozzleRemove
    /// 球皮自然漏气开关与速率，m³/s。
    public var skinLeakEnabled: Bool = false
    public var skinLeakRate: Double = 4.28e-6
    /// 气嘴自然漏气开关与速率，m³/s（带推力）。
    public var nozzleLeakEnabled: Bool = false
    public var nozzleLeakRate: Double = 4.28e-6
    /// 自动充气位置（只用`.uniform`与`.nozzle`）。
    public var autoInflatePlacement: GasPlacement = .nozzle
    /// 自动充气速率，m³/s。
    public var autoInflateRate: Double = 514.08e-6
    /// 「气体流动阻力」全局调参量：腔间导通率缩放，1.0对应500 Pa压差下1 s流过四分之一个标准腔气量。
    public var gasFlowConductanceScale: Double = 1.0

    // MARK: 退避
    /// 最大挤压量滑块[0,100]；100永不退避。需求未给默认值，见Q37（暂取50）。
    public var maxSqueezeSlider: Double = 50
    /// 向窗口后方退避：开关与概率[0,100]。需求方2026-09-15确认默认后方90%、前方10%（Q37）。
    public var retreatBehindEnabled: Bool = true
    public var retreatBehindProbability: Double = 90
    /// 向窗口前方退避：开关与概率[0,100]。两者都启用时前方 = 100 - 后方（C3）。
    public var retreatFrontEnabled: Bool = true
    public var retreatFrontProbability: Double = 10
    /// 退避的窗口遮盖阈值[0,1]（需求方2026-09-16）：窗口盖住一只气球包围盒的这个比例时，它就退避。
    /// 0.9表示被盖住九成才退避。这条规则的用意是「窗口面积不足以安全容纳它」，也就是**被整个包住**；
    /// 定得太低会把正常的挤压也判成退避：本机实测阈值0.5时，一个覆盖60%屏幕的窗口就会让3只里2只
    /// 永久停在退避层、再也不与窗口交互（需求方2026-09-16反馈「窗口挤压失效」）。
    /// 介于两者之间的挤压仍由`maxSqueezeSlider`那条负责。
    /// 另有一条无条件规则：该层可用面积（允许区域减去窗口覆盖）装不下这一层的气球时，全部退避
    /// （「窗口面积不足以安全容纳任何气球」）。挤压量`maxSqueezeSlider`那条触发仍然保留，三者取先满足的。
    public var retreatCoverageThreshold: Double = 0.9
    /// 遮盖退避的返回回滞：遮盖比例降到`阈值 - 回滞`以下才回普通层，避免在阈值附近来回跳。
    public var retreatCoverageHysteresis: Double = 0.15
    /// 退避瞬间与随后0.3 s内的顶点速度上限，m/s（需求方2026-09-16）：
    /// 不限时窗口突然压上来会把气球弹出去，观感是瞬移（本机实测顶点速度到30.85 m/s）。
    public var retreatMaxSpeed: Double = 0.9

    // MARK: 数量与边界
    /// 最大气球数量，1到200。
    public var maxBalloonCount: Int = 20
    /// 多显示器行为。
    public var boundaryMode: BoundaryMode = .hard

    // MARK: 摩擦
    /// 气球间摩擦滑块[0,100]，默认80（μ=1.0）。
    public var balloonFrictionSlider: Double = 80
    /// 窗口摩擦滑块[0,100]，默认60（μ=0.375）。
    public var windowFrictionSlider: Double = 60

    // MARK: 连接
    /// 橡皮筋刚度，N/m（Q28：50 mm拉伸产生0.05 N）。
    public var rubberBandStiffness: Double = 1.0

    public init() {}

    // MARK: 派生量

    /// 气球间摩擦系数μ。
    public var balloonFriction: Double { SoftnessMapping.frictionCoefficient(balloonFrictionSlider) }
    /// 窗口摩擦系数μ。
    public var windowFriction: Double { SoftnessMapping.frictionCoefficient(windowFrictionSlider) }

    // MARK: 按压与拉扯（需求方2026-09-15）
    /// 1倍力度的外力大小，N。默认由标定得出：round标准形态在主体侧面按压时内陷约2 cm（决策76的标定基准）。
    /// 按压与拉扯共用这一项，加力键按`surfaceForceBoostMultiplier`倍。
    /// 2026-09-15随局部刚度修复（决策79、Q44）由0.08 N重新标定为5 N：修复前的膜可以把弧长在环上自由重分配，
    /// 局部凹陷几乎不花力气。数量级也随之进入按膜张力估算的区间（T≈310 N/m、D≈0.3 m时2 cm量级为数十牛顿）。
    /// 实测口径是产品手势（左键一律抓住、光标落在球面上、按压同时抓着，`press_main.swift --quasi --grab`）：
    /// 4 N内陷16.7 mm、5 N内陷19.9 mm、6 N内陷23.1 mm、8 N内陷29.2 mm，20 N以上向深度上限饱和而不穿透；
    /// 拉扯6 N外凸13.6 mm。设置界面（P5）的取值范围建议0到20 N。
    /// 数值比早先记的20 N小，是因为那次测量里有很大一部分力被虚假自转吃掉了（决策88修掉之后同样的力形变更大）。
    public var surfaceForceNewtons: Double = 5.0
    /// 加力键（默认option）的力度倍率。1.5而不是2.0：5 N × 1.5 = 7.5 N已到2.6 cm。
    public var surfaceForceBoostMultiplier: Double = 1.5
    /// 外力斜坡时长，s：力不是瞬时加满，与现实一致。
    public var surfaceForceRampSeconds: Double = 0.15
    /// 受力面宽度，m（约三指并拢）。沿球皮弧长分布，中心最强、两端归零。
    public var surfaceForcePatchWidth: Double = 0.06
    /// 内陷（或外凸）深度上限，相对受力点到质心的初始距离。现实里手指按到一定深度就碰到对侧球皮。
    /// 接近上限时力平滑衰减到零。（决策79给膜加上局部刚度之前，不设上限时0.75 N就把球皮推穿、面积塌到4%。）
    public var surfaceForceMaxDepthFraction: Double = 0.45
    /// 受力面推进速度上限，m/s：超过时外力平滑衰减到零，且子步末直接把受力面沿受力方向的速度限到这个值
    /// （多出的动量按质量还给整只气球，决策79）。自碰撞的接触半径是3 mm，受力面每子步推进超过这个尺度
    /// 就会直接穿过对侧球皮。静止时不起作用，因此不改变稳态内陷深度。
    public var surfaceForceMaxSpeed: Double = 0.8
    /// 受力面的「手的有效质量」，kg（决策79）：按压与拉扯时把这个质量按权重加到受力面顶点的惯性上（只进惯性，不受重力）。
    /// 受力面本身只有约两克，物理量级的力（2 cm内陷需要20 N）直接作用其上时一个子步就给它几十米每秒的速度增量：
    /// 按压会穿过对侧球皮，拉扯会把球皮反复拽出又弹回，靠不对称的迎风阻力把整只气球「游」出去（实测质心到6 m/s）。
    /// 现实中被推动的是手臂而不是球皮。静力平衡与质量无关，因此它只改变瞬态、不改变内陷深度与力度的关系。
    /// 0.3 kg是实测的折中：再小则拉扯不稳，再大则自平衡的反作用力过多落在其余顶点上、气球会从「手」下面滑开。
    public var surfaceForceHandMass: Double = 0.3
    /// 按住期间整只气球的刚体阻尼，1/s（决策87、88、91）：手按着球皮时，球不会自己转起来、也不会自己滑走。
    /// 只作用于刚体模态，不碰形变；松手即失效。自转直接压住，平移压的是「相对抓取目标」的速度，
    /// 因此不妨碍用户拖动，反而让气球贴着光标走（本机实测光标走300 mm，跟随率由0.872升到0.988）。
    /// 没有它时，按压20 N会让气球自旋到23 rad/s（本机实测；膜约束与形状匹配的刚体分量已按决策88扣掉，这是剩下的部分）。
    /// 决策91把默认值由12提到300：抓取与按压作用在同一点时，按压每子步把球皮压凹、抓取又把整只球拽回来，
    /// 形成一股恒定的爬行注入，稳态速度与本系数成反比。实测按住4 s的质心位移：12为117 mm、60为32 mm、300为9 mm
    /// （屏上约1 mm，已不可见）。阻尼按指数形式施加，对任意系数都稳定。
    public var surfaceForceBodyDamping: Double = 300.0
    /// 受力面局部阻尼系数，1/s：外力只经位置约束反抗，瞬态会过冲并把球皮推穿（0.75 N时面积塌到7%，本机实测）。
    /// 阻尼在静止时为零，不改变稳态内陷深度，只压掉过冲。
    public var surfaceForceDamping: Double = 60.0

    /// 充气时自动打结（需求方2026-09-15确认，默认开）：对任何增加气量的充气操作，先把气嘴打结再进气。
    /// 关掉时保持气嘴当前状态，放空到1%以下自动解结（Q24）后再充气，气会边充边从气嘴喷出、气球被推力带飞。
    public var autoTieOnInflate: Bool = true

    /// 按形状的尺寸倍率（Q41，需求方2026-09-15确认）：键为`BalloonShape.rawValue`，缺省1.0；限制在0.25到4。出生时作用于资产三帧与面积表。
    public var shapeSizeScale: [String: Double] = [:]
    public func sizeScale(for shape: String) -> Double {
        let s = shapeSizeScale[shape] ?? 1.0
        return s.isFinite ? min(max(s, 0.25), 4.0) : 1.0
    }
    /// 退避挤压门限q_th = 滑块/100；滑块100永不退避（返回无限大）。
    public var squeezeThreshold: Double {
        maxSqueezeSlider >= 100 ? Double.infinity : max(0.0, maxSqueezeSlider) / 100.0
    }
    /// 有效过渡时长（最低0.5 s）。
    public var effectiveTransitionDuration: Double { max(0.5, majorChangeTransitionDuration) }
    /// 有效时间倍率（裁剪到[0,10]）。
    public var effectiveTimeScale: Double { min(max(timeScale, 0.0), 10.0) }
    /// 后方退避概率[0,1]（两者都启用时前方 = 100 - 后方）。
    public var behindRetreatChance: Double {
        if !retreatBehindEnabled && !retreatFrontEnabled { return 0 }
        if retreatBehindEnabled && !retreatFrontEnabled { return 1 }
        if !retreatBehindEnabled && retreatFrontEnabled { return 0 }
        return min(max(retreatBehindProbability, 0), 100) / 100.0
    }
    /// 是否有任一退避方向启用。
    public var retreatEnabled: Bool { retreatBehindEnabled || retreatFrontEnabled }

    /// 环境类字段是否需要过渡（与另一份设置相比）。
    public func needsEnvironmentTransition(from other: PhysicsSettings) -> Bool {
        ambientPressure != other.ambientPressure || gravity != other.gravity || softness != other.softness
            || ambientMedium != other.ambientMedium
    }
}

// ===== Sources/BalloonCore/PhysicsWorld.swift =====

/// 一只气球在世界中的实例（世界内部状态）。
final class BalloonInstance {
    let id: BalloonID
    var shape: BalloonShape
    var color: BalloonColor
    var layer: BalloonLayer = .normal
    let body: SoftBalloon
    let gas: GasNetwork
    var retreat = RetreatStateMachine()
    var isSelected = false
    var isRemoving = false
    /// 自动解结的触发臂：气量≥1%标准量时上膛，降到1%以下时解结一次并放下；用户可在未充气状态重新打结（Q24）。
    var autoUntieArmed = true
    /// 本帧窗口与边界接触观测（按窗口去重）。
    var frameContacts: [WindowContactObservation] = []
    /// 本帧接触法向（逐顶点，渲染外投影用）。
    var contactNormals: [Int: ContactNormalSnapshot] = [:]

    init(id: BalloonID, shape: BalloonShape, color: BalloonColor, body: SoftBalloon, gas: GasNetwork) {
        self.id = id
        self.shape = shape
        self.color = color
        self.body = body
        self.gas = gas
    }
}

/// 软体气球世界（开发指引10.1契约）。除`step`外没有任何会改变世界状态的公开方法。
///
/// 每个tick：应用设置（环境类字段过渡）→ 处理命令 → 把Δ = 时间速度×真实经过秒数切成≤1/240 s的子步（上限32）→
/// 每子步固定顺序：气体网络 → 外力与预测 → 接触（边界、窗口、气球间）→ 腔面积 → 逐边 → 形状匹配 → 附着 → 速度回算 →
/// 帧末退避状态机与快照。所有随机来自注入的`RandomSource`。
public final class PhysicsWorld {
    public static let substepDuration: Double = 1.0 / 240.0
    public static let maxSubsteps: Int = 32
    /// P1程序化圆形：主体顶点数（含两个气嘴角点）与半径。
    public static let roundBodyVertexCount = 60
    public static let roundStandardRadius = PhysicsConstants.standardDiameter / 2.0
    /// 气嘴区预拉伸比（算法设计5.9第6步取1.15）。
    public static let nozzleLambdaStd = 1.15
    /// 气嘴区形状匹配刚度倍率：结口比膜硬，避免落地或打结时被揉皱翻折。
    public static let nozzleShapeStiffnessScale = 4.0
    /// 面积约束单子步每顶点最大修正（世界用）。无限大 = 保持零柔度：超容量密排时腔面积必须赢过接触（互相嵌入而不是塌缩），
    /// 曾试过5 mm限幅，60只以上密排在几十帧内塌缩到负面积。
    public static let maxAreaCorrectionPerSubstep = Double.infinity
    /// 喉道区目标面积单子步最大变化倍率（世界用）：越过压力峰值时「脖子鼓起」约0.2 s完成。
    public static let throatTargetGrowthLimit = 1.05
    /// 每tick最多出生的气球数：「新增N只」分多个tick出现，让接触约束有时间推开重叠。
    public static let maxSpawnsPerTick = 2
    /// 外力给足所需的最低气量（相对标准状态）。低于它按比例淡出，见`applySurfaceForce`。
    public static let surfaceForceFullFill = 0.35
    /// 深度重叠判定：两球质心距离小于等效半径之和的该比例时，改用整体（刚体）分离，不做顶点对胶囊接触。
    public static let deepOverlapRatio = 0.85
    /// 深度重叠整体分离的单子步最大位移（每对），m，与每只气球每子步的总位移上限。
    public static let deepOverlapStep = 0.002
    public static let deepOverlapTotalStep = 0.004
    /// L3自动降级（技术架构7.2）：某层气球标准面积之和超过允许区域面积的该比例时，该层气球间碰撞退化为整体分离（包围圆），
    /// 因为顶点对胶囊接触与零柔度面积约束在无处可去时互相拉扯会撕开膜面；200只密排（5.7倍超容量）必然进入此档。
    public static let l3FillFraction = 0.7

    public private(set) var settings: PhysicsSettings
    private var environment: EnvironmentTransition
    private var rng: RandomSource
    private let law = LatexLaw.calibrated
    private var balloons: [BalloonInstance] = []
    private var nextID: BalloonID = 1
    private var tick = 0
    private var simTime = 0.0
    private var isPaused = false
    private var nextGas: GasSpecies = .air
    private var grab: PointAttachment?
    /// 按压/拉扯球皮的当前状态（决策76）。
    private var surfaceForce: SurfaceForceState?
    /// 抓取目标的速度（米每秒，按帧差分）：按住期间的平移阻尼相对它，光标不动才算「按住」。
    private var grabTargetVelocity: Vector2 = .zero
    private var lastGrabTarget: Vector2?
    /// 上一帧的模拟时长（秒），给抓取目标速度做差分用。
    private var lastFrameDuration: Double = 1.0 / 60.0

    struct SurfaceForceState {
        var balloonID: BalloonID
        var mode: SurfaceForceMode
        var normal: Vector2?
        var worldPoint: Vector2
        var boosted: Bool
        var elapsed: Double = 0
        /// 按下瞬间受力点到质心的距离，作为深度上限的基准。
        var referenceRadius: Double?
        /// 受力面顶点与权重，按下时固定；光标移动时清空重取。
        var patch: [(Int, Double)] = []
    }
    private var drag: (id: BalloonID, anchor: SoftAnchor, target: Vector2)?
    private var pins: [BalloonID: PointAttachment] = [:]
    private var rubberBands: [RubberBand] = []
    private var nextBandID = 1
    private var sharedNodes: [SharedNozzleNode] = []
    private var lastObstacles = ObstacleSnapshot.empty
    /// 上一tick见过的窗口矩形：同一障碍物快照被连续两个tick消费（追踪30 Hz、物理60 Hz）时不重复做扫掠。
    private var lastSeenWindowFrames: [Int: BoardRect] = [:]
    private var contactSolver = ContactSolver()
    private var lastStepDuration = 0.0
    /// 按住持续充放气的状态（需求方2026-09-16）。
    private var inflateHold: (id: BalloonID, deflate: Bool, cursor: Vector2?)?
    /// 「一次单次充气量」对应的按住时长，s。
    public static let inflateHoldPeriod = 0.5

    /// 待出生队列（形状、颜色、可选的恢复状态）。
    private var spawnQueue: [(BalloonShape, BalloonColor, RestoreState?)] = []

    /// 从持久化快照恢复一只气球时要还原的状态（IF-2）。
    struct RestoreState {
        var position: Vector2
        var fill: Double
        var species: GasSpecies
        var tied: Bool
        var autoInflating: Bool
        var layer: BalloonLayer
    }
    /// 已登记的资产（按形状）。
    private var meshes: [BalloonShape: BalloonMeshAsset] = [:]

    public init(settings: PhysicsSettings, rng: RandomSource) {
        self.settings = settings
        self.environment = EnvironmentTransition(settings: settings)
        self.rng = rng
    }

    /// 当前有效环境（过渡中的值）。
    public var currentEnvironment: GasEnvironment { environment.environment }

    // MARK: - step

    public func step(realElapsed: Double, obstacles: ObstacleSnapshot, commands: [WorldCommand]) -> WorldSnapshot {
        let t0 = DispatchTime.now().uptimeNanoseconds
        lastObstacles = obstacles
        for c in commands { apply(c) }
        var spawned = 0
        while !spawnQueue.isEmpty && spawned < PhysicsWorld.maxSpawnsPerTick {
            let (shape, color, restore) = spawnQueue.removeFirst()
            if balloons.count + 0 >= settings.maxBalloonCount { spawnQueue.removeAll(); break }
            spawn(shape: shape, color: color, restore: restore)
            spawned += 1
        }
        let scale = settings.effectiveTimeScale
        let delta = max(realElapsed, 0) * scale
        // 按住持续充放气（需求方2026-09-16）：按实际时长连续加减量，速率为每0.5 s一次「单次充气量」
        if let hold = inflateHold, delta > 0, let b = instance(hold.id) {
            let share = delta / PhysicsWorld.inflateHoldPeriod
            let env = currentEnvironment
            let cursorChamber = hold.cursor.flatMap { chamber(of: b.body, containing: $0) }
            if hold.deflate {
                b.gas.removePuff(volume: settings.singleDeflateVolume * share, placement: settings.deflatePlacement,
                                 cursorChamber: cursorChamber, env: env, smoothing: 0)
            } else {
                if settings.autoTieOnInflate && !b.body.isTied {
                    b.body.isTied = true
                    b.autoUntieArmed = false
                }
                b.gas.addPuff(volume: settings.singleInflateVolume * share,
                              species: nextGas.isLiquid ? .air : nextGas,
                              placement: settings.inflatePlacement, cursorChamber: cursorChamber, env: env,
                              smoothing: 0, allowOverInflation: settings.allowOverInflation)
                if nextGas.isLiquid {
                    addLiquid(b, volume: settings.singleInflateVolume * share,
                              placement: settings.inflatePlacement, cursorChamber: cursorChamber)
                }
            }
        }
        if !isPaused && delta > 0 {
            var n = Int((delta / PhysicsWorld.substepDuration).rounded(.up))
            n = max(1, min(n, PhysicsWorld.maxSubsteps))
            let dt = delta / Double(n)
            beginFrame(frameDt: delta)
            for _ in 0..<n { substep(dt: dt) }
            endFrame(frameDt: delta)
            simTime += delta
        }
        tick += 1
        lastStepDuration = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9
        return makeSnapshot()
    }

    // MARK: - 命令

    private func apply(_ command: WorldCommand) {
        switch command {
        case let .addBalloon(shape, color, count):
            for _ in 0..<max(count, 0) { spawnQueue.append((shape, color, nil)) }
        case let .restoreBalloon(shape, color, position, fill, species, tied, autoInflating, layer):
            spawnQueue.append((shape, color, RestoreState(position: position, fill: fill, species: species,
                                                          tied: tied, autoInflating: autoInflating, layer: layer)))
        case let .removeBalloon(id):
            if let b = instance(id) {
                b.isRemoving = true
                releaseAttachments(of: id)
            }
        case let .inflate(id, mode, cursor):
            if let b = instance(id) { inflate(b, mode: mode, cursor: cursor) }
        case let .setGas(id, species):
            if let b = instance(id) {
                b.gas.replaceGas(with: species, env: currentEnvironment, tensionScale: currentOptions().tensionScale)
            }
        case let .setNextGas(species):
            nextGas = species
        case let .inflateHoldBegin(id, deflate, cursor):
            if instance(id) != nil { inflateHold = (id, deflate, cursor) }
        case let .inflateHoldSet(deflate):
            if var h = inflateHold { h.deflate = deflate; inflateHold = h }
        case .inflateHoldEnd:
            inflateHold = nil
        case let .autoInflate(id, on):
            if let b = instance(id) {
                b.gas.autoInflateEnabled = on
                b.gas.autoInflateSpecies = nextGas.isLiquid ? .air : nextGas
            }
        case let .openNozzle(id):
            instance(id)?.body.isTied = false
        case let .tieNozzle(id):
            instance(id)?.body.isTied = true
        case let .surfaceForceBegin(id, point, mode, boosted):
            if instance(id) != nil {
                surfaceForce = SurfaceForceState(balloonID: id, mode: mode, worldPoint: point, boosted: boosted)
            }
        case let .surfaceForceMove(point):
            surfaceForce?.worldPoint = point
            surfaceForce?.patch = []
        case let .surfaceForceSet(mode, boosted):
            // 只换方向与力度：受力面、斜坡进度、参考半径都保留（决策85）
            surfaceForce?.mode = mode
            surfaceForce?.boosted = boosted
        case .surfaceForceEnd:
            if let state = surfaceForce, let b = instance(state.balloonID) { b.body.extraVertexMass = [] }
            surfaceForce = nil
        case let .grabBegin(id, point):
            if let b = instance(id) {
                grab = PointAttachment(balloonID: id, kind: .grab, anchor: SoftAnchor.make(balloon: b.body, worldPoint: point), target: point)
                grabTargetVelocity = .zero
                lastGrabTarget = point
            }
        case let .grabMove(point):
            if let last = lastGrabTarget, lastFrameDuration > 0 {
                grabTargetVelocity = (point - last) * (1.0 / lastFrameDuration)
            }
            lastGrabTarget = point
            grab?.target = point
        case .grabEnd:
            grab = nil
        case let .dragBegin(id, point):
            if let b = instance(id) {
                drag = (id, SoftAnchor.make(balloon: b.body, worldPoint: point), point)
            }
        case let .dragMove(point):
            drag?.target = point
        case .dragEnd:
            drag = nil
        case let .pin(id, point):
            if let b = instance(id) {
                pins[id] = PointAttachment(balloonID: id, kind: .pin, anchor: SoftAnchor.make(balloon: b.body, worldPoint: point), target: point)
                b.layer = pinnedLayer()
                b.retreat.reset()
            }
        case let .unpin(id):
            if pins.removeValue(forKey: id) != nil, let b = instance(id) {
                b.layer = .normal
                b.retreat.reset()
            }
        case let .connect(idA, idB):
            connectBalloons(idA, idB)
        case let .connectToWindow(id, windowID, localPoint):
            connectToWindow(id, windowID: windowID, localPoint: localPoint)
        case let .bindForever(ids):
            bindForever(ids)
        case let .disconnect(id):
            rubberBands.removeAll { $0.balloonA == id || $0.endpoint == .balloon(id) }
            for node in sharedNodes { node.remove(id) }
            sharedNodes.removeAll { $0.members.count < 2 }
        case let .setColor(id, color):
            instance(id)?.color = color
        case let .applySettings(newSettings):
            updateSettings(newSettings)
        case let .registerMesh(asset):
            if let shape = BalloonShape(rawValue: asset.shape) { meshes[shape] = asset }
        case .pause:
            isPaused = true
        case .resume:
            isPaused = false
        case let .selectionChanged(ids):
            let set = Set(ids)
            for b in balloons { b.isSelected = set.contains(b.id) }
        }
    }

    /// 设置整包更新（经`WorldCommand.applySettings`）：环境类字段变化触发过渡，其余立即生效。
    private func updateSettings(_ newSettings: PhysicsSettings) {
        if newSettings == settings { return }
        let needsTransition = newSettings.needsEnvironmentTransition(from: settings)
        settings = newSettings
        if needsTransition { environment.retarget(settings: newSettings) }
    }

    /// 这只气球该受哪组边界墙约束：多显示器且非「广域」时按质心归属到最近的显示器。
    private func wallsFor(_ b: BalloonInstance) -> [HalfPlaneWall] {
        if frameWallsPerDisplay.count <= 1 { return frameWalls }
        let c = b.body.centroid
        var best = 0
        var bestDistance = Double.infinity
        for (i, d) in lastObstacles.displays.enumerated() {
            let dx = max(d.frame.minX - c.x, 0, c.x - d.frame.maxX)
            let dy = max(d.frame.minY - c.y, 0, c.y - d.frame.maxY)
            let distance = dx * dx + dy * dy
            if distance < bestDistance { bestDistance = distance; best = i }
        }
        return best < frameWallsPerDisplay.count ? frameWallsPerDisplay[best] : frameWalls
    }

    private func instance(_ id: BalloonID) -> BalloonInstance? {
        balloons.first { $0.id == id }
    }

    private func releaseAttachments(of id: BalloonID) {
        if grab?.balloonID == id { grab = nil }
        if inflateHold?.id == id { inflateHold = nil }
        if surfaceForce?.balloonID == id {
            instance(id)?.body.extraVertexMass = []
            surfaceForce = nil
        }
        if drag?.id == id { drag = nil }
        pins.removeValue(forKey: id)
        rubberBands.removeAll { $0.balloonA == id || $0.endpoint == .balloon(id) }
        for node in sharedNodes { node.remove(id) }
        sharedNodes.removeAll { $0.members.count < 2 }
    }

    /// 退避后的限速时长，s。
    static let retreatSpeedLimitSeconds = 0.35

    /// 某个窗口盖住了这只气球的大半（需求方2026-09-16：窗口面积不足以安全容纳它时应当退避）。
    /// 判据是包围盒与窗口的重叠面积占包围盒的比例超过`windowEngulfFraction`：这时它往哪个方向都出不去，
    /// 继续按逐顶点接触解算只会把它撕开（本机复现：窗口覆盖70%时出现那一帧面积比变成-0.086、顶点速度49.85 m/s）。
    /// 返回盖住它的那个窗口编号（没有则nil）。**必须把编号记成致压窗口**：
    /// 帧初的接触表刚被清空，若记成空集，同一帧末的返回判定会认为「没有窗口挡着」而立刻回到普通层，
    /// 层级每帧来回跳、退避等于没生效（本机实测覆盖85%时6只全部留在普通层）。
    private func engulfingWindowID(_ b: BalloonInstance) -> Int? {
        let threshold = Swift.min(Swift.max(settings.retreatCoverageThreshold, 0.05), 1.0)
        let (coverage, id) = windowCoverage(of: b)
        return coverage >= threshold ? id : nil
    }

    /// 单个窗口对这只气球包围盒的最大遮盖比例，以及那个窗口的编号。
    /// 用「单个窗口」而不是并集：这条规则问的是「有没有哪个窗口把它整个盖住了」，
    /// 被两个窗口各盖一半时它仍然有地方可去，属正常挤压。
    private func windowCoverage(of b: BalloonInstance) -> (coverage: Double, windowID: Int?) {
        let box = b.body.boundingBox
        let area = box.width * box.height
        guard area > 1e-12 else { return (0, nil) }
        var best = 0.0
        var bestID: Int?
        for w in lastObstacles.windows where w.layer == .normal {
            let x0 = Swift.max(w.frame.minX, box.minX), x1 = Swift.min(w.frame.maxX, box.maxX)
            let y0 = Swift.max(w.frame.minY, box.minY), y1 = Swift.min(w.frame.maxY, box.maxY)
            guard x1 > x0, y1 > y0 else { continue }
            let ratio = (x1 - x0) * (y1 - y0) / area
            if ratio > best { best = ratio; bestID = w.id }
        }
        return (best, bestID)
    }

    /// 退避到哪一层：被拖动中的气球退到窗口前方（需求方2026-09-16：顶撞窗口时允许退避且不丢拖拽焦点），
    /// 其余按前后方概率抽签。
    private func retreatLayer(for b: BalloonInstance) -> BalloonLayer {
        if grab?.balloonID == b.id || drag?.id == b.id { return .front }
        return rng.nextUnitDouble() < settings.behindRetreatChance ? .behind : .front
    }

    /// 不可恢复状态的兜底：退到后方、复位形状、把气体按各腔标准量重新分布（需求方2026-09-16）。
    /// 总气量保持不变，只是重新摊开：翻转的多边形靠约束拉不回来，气体分布也可能已经跑偏。
    private func recoverCollapsedBalloon(_ b: BalloonInstance) {
        let gas = b.gas
        let total = gas.totalMoles
        let species = gas.dominantSpecies.isLiquid ? GasSpecies.air : gas.dominantSpecies
        let standard = gas.standardMolesPerChamber
        let sum = standard.reduce(0.0, +)
        if sum > 1e-18 && total.isFinite && total > 0 {
            for ci in 0..<gas.mixtures.count {
                gas.setMixture(GasMixture(species: species, moles: total * standard[ci] / sum), chamber: ci)
            }
        }
        gas.syncRegions()
        b.body.resetShapeToGoal()
        b.body.rescaleToGas(env: currentEnvironment, options: currentOptions())
        b.body.setUniformVelocity(.zero)
        if pins[b.id] == nil {
            b.retreat.forceRetreat(blockers: [], crowded: false,
                                   speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
            b.layer = .behind
        }
        NSLog("BalloonSpace: 气球%d进入不可恢复状态，已复位并退避到后方", b.id)
    }

    /// 退避期间的速度上限。
    private func limitRetreatSpeed(_ b: BalloonInstance) {
        let vMax = Swift.max(settings.retreatMaxSpeed, 1e-3)
        for i in 0..<b.body.vertexCount {
            let v = b.body.velocities[i]
            let speed = v.length
            if speed > vMax { b.body.setVertex(i, velocity: v * (vMax / speed)) }
        }
    }

    /// 贴住后所在层级（Q36）：按退避概率设置抽签；两者都未启用时留在普通层。
    private func pinnedLayer() -> BalloonLayer {
        if !settings.retreatEnabled { return .normal }
        return rng.nextUnitDouble() < settings.behindRetreatChance ? .behind : .front
    }

    // MARK: - 出生

    private func spawn(shape: BalloonShape, color: BalloonColor, restore: RestoreState? = nil) {
        let soft: SoftBalloon
        let gas: GasNetwork
        if let asset = meshes[shape] {
            // 资产几何：区域、簇、气嘴与三帧形态由`MeshInstantiation`建立
            (soft, gas) = MeshInstantiation.makeBalloon(asset: asset, law: law, conductanceScale: settings.gasFlowConductanceScale,
                                                        initialSpecies: nextGas.isLiquid ? .air : nextGas,
                                                        sizeScale: settings.sizeScale(for: shape.rawValue))
            for r in soft.regions where r.isThroat {
                r.targetGrowthLimitPerSubstep = PhysicsWorld.throatTargetGrowthLimit
                if let nz = soft.nozzle, soft.regions[nz.regionIndex] === r {
                    r.shapeMatchingStiffnessScale = PhysicsWorld.nozzleShapeStiffnessScale
                }
            }
        } else {
            let geometry = ShapeBuilders.roundWithNozzle(bodyVertexCount: PhysicsWorld.roundBodyVertexCount,
                                                         radius: PhysicsWorld.roundStandardRadius * settings.sizeScale(for: shape.rawValue))
            let aBody = PolygonMath.signedArea(of: geometry.points, indices: geometry.bodyIDs)
            let aNozzle = PolygonMath.signedArea(of: geometry.points, indices: geometry.nozzleIDs)
            let body = Region(name: "body", kind: .chamber, vertexIDs: geometry.bodyIDs, standardArea: aBody,
                              lambdaStd: BalloonCalibration.lambdaStd)
            let nozzle = Region(name: "nozzle", kind: .throat, vertexIDs: geometry.nozzleIDs, standardArea: aNozzle,
                                lambdaStd: PhysicsWorld.nozzleLambdaStd)
            // 主腔簇不含气嘴顶点（设计5.5「腔簇 = 腔 + 相邻喉道区」针对连接两个腔的喉道；气嘴是末端，
            // 主腔按√(A_eq/A_rest)≈1.3缩放的气嘴目标与气嘴区自身按压差缩放（过充时可达4.6）的目标相差数倍，
            // 对同一批顶点取平均会形成持续拉锯并在共享角点上抖动；两者只经两个角点与膜边耦合）
            body.clusterIDs = geometry.bodyIDs
            nozzle.shapeMatchingStiffnessScale = PhysicsWorld.nozzleShapeStiffnessScale
            nozzle.targetGrowthLimitPerSubstep = PhysicsWorld.throatTargetGrowthLimit
            nozzle.thicknessScale = MeshInstantiation.nozzleThicknessDefault
            nozzle.derivesLambdaStdFromThickness = true
            nozzle.lambdaCapRatio = MeshInstantiation.nozzleMaxStretchRatio
            var descriptor = NozzleDescriptor(regionIndex: 1, chamberIndex: 0, knotA: geometry.knotA, knotB: geometry.knotB,
                                              lipA: geometry.lipA, lipB: geometry.lipB)
            descriptor.transitionLength = geometry.points[geometry.nozzleIDs[0]].distance(to: geometry.points[geometry.nozzleIDs[geometry.nozzleIDs.count - 1]])
                * MeshInstantiation.nozzleTransitionLengthRatio
            soft = SoftBalloon(positions: geometry.points, regions: [body, nozzle], law: law, nozzle: descriptor)
            gas = GasNetwork(balloon: soft, law: law, conductanceScale: settings.gasFlowConductanceScale,
                             initialSpecies: nextGas.isLiquid ? .air : nextGas, initialFill: 1.0)
        }
        let env = currentEnvironment
        let opts = currentOptions()
        soft.rescaleToGas(env: env, options: opts)
        let box = soft.boundingBox
        // 恢复时用保存的质心，落在允许区域外（换了显示器配置）则退回随机出生位置
        var center = spawnPosition(halfWidth: box.width / 2, halfHeight: box.height / 2)
        if let restore, let bounds = lastObstacles.allowedBounds, bounds.contains(restore.position) {
            center = restore.position
        }
        soft.translate(by: center - soft.centroid)
        if let restore {
            // 气量按「相对标准状态的比例」还原，与顶点数和资产版本无关
            let fill = max(restore.fill, 0)
            let species = restore.species.isLiquid ? GasSpecies.air : restore.species
            for ci in 0..<gas.mixtures.count {
                let m = GasMixture(species: species, moles: gas.standardMolesPerChamber[ci] * fill)
                gas.setMixture(m, chamber: ci)
            }
            gas.syncRegions()
            soft.rescaleToGas(env: env, options: opts)
            gas.autoInflateEnabled = restore.autoInflating
        }
        // 预热几个子步让面积约束与形状匹配收敛到与气量一致的形态（无速度）
        for _ in 0..<4 {
            gas.update(dt: PhysicsWorld.substepDuration, env: env, settings: settings, tensionScale: opts.tensionScale, nozzleOpen: false)
            var quiet = opts
            quiet.gravityEnabled = false
            quiet.buoyancyEnabled = false
            soft.substep(dt: PhysicsWorld.substepDuration, env: env, options: quiet)
        }
        soft.setUniformVelocity(.zero)
        let inst = BalloonInstance(id: nextID, shape: shape, color: color, body: soft, gas: gas)
        if let restore {
            inst.layer = restore.layer
            soft.isTied = restore.tied
        }
        nextID += 1
        balloons.append(inst)
    }

    /// Q22：允许区域内随机选不与任何被追踪窗口相交的位置（标准包围盒），最多32次，找不到退回全区域随机。
    /// 同时尽量避开已有普通层气球的包围盒（深度重叠出生会超出顶点对胶囊接触的解算范围）；避不开时只避窗口。
    private func spawnPosition(halfWidth: Double, halfHeight: Double) -> Vector2 {
        guard let bounds = lastObstacles.allowedBounds else { return .zero }
        let minX = bounds.minX + halfWidth, maxX = max(bounds.maxX - halfWidth, minX)
        let minY = bounds.minY + halfHeight, maxY = max(bounds.maxY - halfHeight, minY)
        let windows = lastObstacles.windows.filter { $0.layer == .normal }
        let others = balloons.filter { $0.layer == .normal && !$0.isRemoving }.map { $0.body.boundingBox }
        var fallback = Vector2(x: minX, y: minY)
        var windowClearCandidate: Vector2? = nil
        func boxAt(_ c: Vector2) -> BoardRect {
            BoardRect(x: c.x - halfWidth, y: c.y - halfHeight, width: 2 * halfWidth, height: 2 * halfHeight)
        }
        for attempt in 0..<64 {
            let c = Vector2(x: rng.nextDouble(in: minX...maxX), y: rng.nextDouble(in: minY...maxY))
            if attempt == 0 { fallback = c }
            let box = boxAt(c)
            if windows.contains(where: { rectsIntersect($0.frame, box) }) { continue }
            if windowClearCandidate == nil { windowClearCandidate = c }
            if others.contains(where: { rectsIntersect($0, box) }) { continue }
            return c
        }
        // 随机失败后按半格点阵（带随机相位）逐格找空位，避免密集时全部落在重叠处
        let stepX = halfWidth + 0.005, stepY = halfHeight + 0.005
        let nx = max(Int((maxX - minX) / stepX) + 1, 1), ny = max(Int((maxY - minY) / stepY) + 1, 1)
        let phase = rng.nextInt(below: nx * ny)
        for k in 0..<(nx * ny) {
            let idx = (k + phase) % (nx * ny)
            let c = Vector2(x: min(minX + Double(idx % nx) * stepX, maxX), y: min(minY + Double(idx / nx) * stepY, maxY))
            let box = boxAt(c)
            if windows.contains(where: { rectsIntersect($0.frame, box) }) { continue }
            if windowClearCandidate == nil { windowClearCandidate = c }
            if others.contains(where: { rectsIntersect($0, box) }) { continue }
            return c
        }
        return windowClearCandidate ?? fallback
    }

    private func rectsIntersect(_ a: BoardRect, _ b: BoardRect) -> Bool {
        a.minX <= b.maxX && b.minX <= a.maxX && a.minY <= b.maxY && b.minY <= a.maxY
    }

    // MARK: - 充放气

    /// 按压/拉扯球皮（决策76）：在离光标最近的球皮处取一段约三指宽的弧，按抬升余弦权重分摊外力，
    /// 方向取受力面两端连线的法向（光标在球外时与「光标到最近边缘的连线」一致），按压向内、拉扯向外；
    /// 力按斜坡时长逐渐加满。整体自平衡：扣掉按质量分摊的净力与净力矩，等价于「整体抓住气球」，
    /// 气球只发生形变、不因这股力平移或自转。
    /// 受力面在按下时固定（光标移动时重取）：每子步按「离光标最近的顶点」重取时，凹陷一旦形成，
    /// 最近顶点会落进凹坑、法向乱跳并向气球注入能量（0.3 N就把气球抖到1.5 m/s，本机实测）。
    /// 受力面推进速度上限（决策79，决策76「推进速度上限」的实现改进）：子步末把受力面沿受力方向的速度
    /// 限到`surfaceForceMaxSpeed`，多出的动量按质量分摊还给整只气球（自平衡，气球不因此平移）。
    /// 原来的反馈式衰减按上一子步的速度调力度，力度大时来不及：膜变硬之后12 N就能在一个子步内把只有两克的受力面
    /// 推出十几厘米，穿过对侧球皮，气球锁死在锯齿状塌缩态、松手也不恢复（本机实测内陷120 mm、面积只剩85%）。
    private func clampSurfaceForceSpeed() {
        guard let state = surfaceForce, let b = instance(state.balloonID), let normal = state.normal else { return }
        let body = b.body
        let vMax = max(settings.surfaceForceMaxSpeed, 1e-3)
        // 限幅只作用于「相对整只气球刚体运动」的那部分速度：直接按世界速度限幅并把动量摊回去，
        // 会连角动量一起改，按压时气球会被这股重分配持续拧转（本机实测20 N下自旋到23 rad/s，决策88）。
        var mTotal = 0.0
        var com = Vector2.zero
        for i in 0..<body.vertexCount { mTotal += body.masses[i]; com += body.positions[i] * body.masses[i] }
        guard mTotal > 1e-12 else { return }
        com *= 1.0 / mTotal
        let vc = body.centerVelocity
        var angular = 0.0, inertia = 0.0
        for i in 0..<body.vertexCount {
            let r = body.positions[i] - com
            let rel = body.velocities[i] - vc
            angular += body.masses[i] * (r.x * rel.y - r.y * rel.x)
            inertia += body.masses[i] * r.lengthSquared
        }
        let omega = inertia > 1e-12 ? angular / inertia : 0
        var removedLinear = Vector2.zero
        var removedAngular = 0.0
        for (i, _) in state.patch {
            let r = body.positions[i] - com
            let rigid = vc + Vector2(x: -r.y, y: r.x) * omega
            let rel = body.velocities[i] - rigid
            let v = rel.dot(normal)
            if v > vMax {
                let cut = normal * (v - vMax)
                body.setVertex(i, velocity: body.velocities[i] - cut)
                removedLinear += cut * body.masses[i]
                removedAngular += body.masses[i] * (r.x * cut.y - r.y * cut.x)
            }
        }
        // 把限幅扣掉的刚体动量补回去：限幅只该压住受力面相对气球的推进速度，不该顺手改变整只气球的平移与自转
        // （受力面有杠杆臂，不补的话按住不放时气球会被持续拧转，本机实测绕锚点4 s转出0.6 rad；决策90）。
        if removedLinear != .zero || removedAngular != 0 {
            let dv = removedLinear * (1.0 / mTotal)
            let dOmega = inertia > 1e-12 ? removedAngular / inertia : 0
            for i in 0..<body.vertexCount {
                let r = body.positions[i] - com
                body.setVertex(i, velocity: body.velocities[i] + dv + Vector2(x: -r.y, y: r.x) * dOmega)
            }
        }
    }

    /// 诊断用：抓取锚点的当前位置与目标。
    func grabDiagnostics() -> (anchor: Vector2, target: Vector2, balloon: BalloonID)? {
        guard let g = grab, let b = instance(g.balloonID) else { return nil }
        return (g.anchor.position(in: b.body), g.target, g.balloonID)
    }

    /// 诊断用：当前受力面（顶点与权重）。
    func surfaceForcePatchForDiagnostics() -> [(Int, Double)] { surfaceForce?.patch ?? [] }

    private func applySurfaceForce(dt: Double) {
        guard var state = surfaceForce, let b = instance(state.balloonID) else { return }
        let body = b.body
        let n = body.vertexCount
        guard n > 2 else { return }
        if state.patch.isEmpty {
            state.patch = makeSurfacePatch(body: body, worldPoint: state.worldPoint)
            state.referenceRadius = nil
            applyHandMass(body: body, patch: state.patch)
        }
        state.elapsed += dt
        guard let first = state.patch.first?.0, let last = state.patch.last?.0 else { return }
        // 方向：受力面两端弦的法向（外环逆时针，右转90度朝外）
        let chord = body.positions[last] - body.positions[first]
        var normal = Vector2(x: chord.y, y: -chord.x).normalized(or: Vector2(x: 0, y: 1))
        if state.mode == .press { normal = normal * -1 }
        state.normal = normal
        let centerIndex = state.patch[state.patch.count / 2].0
        let centroidNow = body.centroid
        let rNow = body.positions[centerIndex].distance(to: centroidNow)
        if state.referenceRadius == nil { state.referenceRadius = rNow }
        surfaceForce = state

        let ramp = settings.surfaceForceRampSeconds > 0
            ? min(state.elapsed / settings.surfaceForceRampSeconds, 1.0) : 1.0
        // 深度上限（需求方2026-09-16重做口径）：原来用「受力点到质心的初始距离」做参考，
        // 而`surfaceForceMove`每次都会重建受力面并把参考半径清掉，于是参考值每帧都跟着已经压凹的形状走，
        // 上限永远不触发：7.5 N压在几乎放空的气球上会把球皮压穿、多边形翻转，本机复现到λ 1671、顶点速度1880 m/s。
        // 改用与形变无关的口径：沿受力方向的「当前宽度 / 目标宽度」，目标宽度只随气量变、与凹凸无关。
        var depthFade = 1.0
        let limit = max(settings.surfaceForceMaxDepthFraction, 0)
        if limit > 0 {
            let ratio = body.widthRatio(along: normal)
            let travelled = state.mode == .press ? (1.0 - ratio) : (ratio - 1.0)
            let t = travelled / limit
            depthFade = t <= 0.8 ? 1.0 : max(0.0, (1.0 - t) / 0.2)
        }
        // 兜底：整只气球已经濒临异常时把外力收掉，不论方向。上面那条只看受力方向，
        // 顶到屏幕边缘或另一只气球时危险方向可能是别的轴。
        depthFade *= body.deformationBrake(limit: max(settings.surfaceForceMaxDepthFraction, 0.05))
        // 速度调节器：受力面沿受力方向的平均速度接近上限时衰减外力，让自碰撞来得及挡住
        var speedFade = 1.0
        let vMax = max(settings.surfaceForceMaxSpeed, 1e-3)
        var vAlong = 0.0, wAll = 0.0
        for (i, w) in state.patch { vAlong += body.velocities[i].dot(normal) * w; wAll += w }
        if wAll > 0 {
            let v = vAlong / wAll
            if v > 0.5 * vMax { speedFade = max(0.0, (vMax - v) / (0.5 * vMax)) }
        }
        // 气量淡出（需求方2026-09-16）：气量很低时球皮松弛、内压几乎为零，整只气球撑不住物理量级的外力。
        // 本机复现：放气18次（气量约5%）时7.5 N把球皮压穿并翻转，面积变负、λ到1671、顶点速度1880 m/s；
        // 同样气量下2 N与4 N都稳定，纯拖动分毫不动。现实里瘪气球本来就是一按就折，不该吃满「按实的手劲」。
        let fill = b.gas.standardMoles > 0 ? b.gas.totalMoles / b.gas.standardMoles : 1.0
        let fillFade = min(max(fill / PhysicsWorld.surfaceForceFullFill, 0.0), 1.0)
        let total = settings.surfaceForceNewtons * (state.boosted ? settings.surfaceForceBoostMultiplier : 1.0)
            * ramp * depthFade * speedFade * fillFade
        guard total > 0, wAll > 0 else { return }
        var applied = [Vector2](repeating: .zero, count: n)
        let damping = max(settings.surfaceForceDamping, 0)
        // 局部阻尼相对气球自身的速度，不相对世界：按世界速度阻尼时，受力面等于被钉在屏幕上，
        // 按住不放同时拖动气球（需求方2026-09-15）会被这股阻尼刹住（实测光标走300 mm、气球只跟了80 mm）。
        let frameVelocity = body.centerVelocity
        for (i, w) in state.patch {
            applied[i] += normal * (total * w / wAll)
            if damping > 0 { applied[i] -= (body.velocities[i] - frameVelocity) * (damping * body.masses[i] * w) }
        }
        // 自平衡：净力按质量分摊扣回，净力矩按转动惯量分摊扣回。分摊用气球自身的质量分布（扣掉手的附加质量），
        // 否则手的质量占大头时反作用力几乎全部落回受力面，等于没施力。
        var net = Vector2.zero
        for f in applied { net += f }
        let hand = body.extraVertexMass
        @inline(__always) func bodyMass(_ i: Int) -> Double {
            hand.isEmpty ? body.masses[i] : max(body.masses[i] - hand[i], 1e-9)
        }
        var mTotal = 0.0
        for i in 0..<n { mTotal += bodyMass(i) }
        if mTotal > 0 {
            for i in 0..<n { applied[i] -= net * (bodyMass(i) / mTotal) }
        }
        // 力矩要绕质量中心扣，不是绕顶点平均：绕顶点平均扣时Σ(-perp(r)·α·m) = -α·perp(M·(质心 - 顶点平均))不为零，
        // 等于每子步给气球注入一股净力（实测拉扯14 N时气球以1.3 m/s飞出去）。扣完再收一次净力，保证合力严格为零。
        var com = Vector2.zero
        for i in 0..<n { com += body.positions[i] * bodyMass(i) }
        if mTotal > 0 { com *= 1.0 / mTotal }
        var torque = 0.0
        var inertia = 0.0
        for i in 0..<n {
            let r = body.positions[i] - com
            torque += r.x * applied[i].y - r.y * applied[i].x
            inertia += bodyMass(i) * r.lengthSquared
        }
        if inertia > 1e-12 {
            let alpha = torque / inertia
            for i in 0..<n {
                let r = body.positions[i] - com
                applied[i] -= Vector2(x: -r.y, y: r.x) * (alpha * bodyMass(i))
            }
        }
        if mTotal > 0 {
            var residual = Vector2.zero
            for f in applied { residual += f }
            for i in 0..<n { applied[i] -= residual * (bodyMass(i) / mTotal) }
        }
        // 刚体阻尼（决策87、91）：按住期间把整只气球的平移与自转也压住，等价于「手按着球」。只动刚体模态，不碰形变。
        // 刚体模态与力的分布都必须用积分实际用的质量（含手的附加质量），不能用扣掉手的`bodyMass`：
        // 手的附加质量是气球本身的十倍且全压在受力面上，按`bodyMass`分布时同一个「刚体」阻尼场在受力面上
        // 只产生十一分之一的减速度，等于刹住轻的球身、放过重的受力面，凭空造出绕受力面的转动
        // （本机实测按住不放时质心4 s绕锚点走出180 mm，关掉这项阻尼反而不滑；决策91）。
        let bodyDamping = max(settings.surfaceForceBodyDamping, 0)
        if bodyDamping > 0 {
            var mAll = 0.0
            var comAll = Vector2.zero
            for i in 0..<n { mAll += body.masses[i]; comAll += body.positions[i] * body.masses[i] }
            guard mAll > 1e-12 else { return }
            comAll *= 1.0 / mAll
            let vc = body.centerVelocity
            var angular = 0.0, inertiaAll = 0.0
            for i in 0..<n {
                let r = body.positions[i] - comAll
                let rel = body.velocities[i] - vc
                angular += body.masses[i] * (r.x * rel.y - r.y * rel.x)
                inertiaAll += body.masses[i] * r.lengthSquared
            }
            let omega = inertiaAll > 1e-12 ? angular / inertiaAll : 0
            // 自转直接压住；平移压的是「相对抓取目标的速度」：光标不动时等于按住气球，光标移动时不妨碍跟随。
            // 全压平移会把拖动一起刹掉（实测光标走300 mm、气球只跟了66 mm）；完全不压则抓取锚点随凹陷沉进球皮、
            // 抓取每子步把气球往外拽，2 s内滑出150 mm（本机实测）。
            let reference = grab?.balloonID == state.balloonID ? grabTargetVelocity : .zero
            let slip = vc - reference
            // 指数形式：显式的`D·dt`在D较大时会过冲发散（实测bodydamp 600时气球乱甩），这里等价于每子步
            // 保留exp(-D·dt)，对任意D都稳定，小D时与原来的线性阻尼一致。
            let rate = (1.0 - exp(-bodyDamping * dt)) / dt
            for i in 0..<n {
                let r = body.positions[i] - comAll
                applied[i] -= (Vector2(x: -r.y, y: r.x) * omega + slip) * (rate * body.masses[i])
            }
        }
        for i in 0..<n { body.externalForces[i] += applied[i] }
    }

    /// 把「手的有效质量」按权重加到受力面顶点上（决策79）；`patch`为空时清除。
    private func applyHandMass(body: SoftBalloon, patch: [(Int, Double)]) {
        let hand = max(settings.surfaceForceHandMass, 0)
        if patch.isEmpty || hand <= 0 {
            body.extraVertexMass = []
            return
        }
        var wAll = 0.0
        for (_, w) in patch { wAll += w }
        guard wAll > 0 else { body.extraVertexMass = []; return }
        var extra = [Double](repeating: 0, count: body.vertexCount)
        for (i, w) in patch { extra[i] = hand * w / wAll }
        body.extraVertexMass = extra
    }

    /// 受力面：离光标最近的外环顶点两侧各取半个受力宽度的弧，权重为抬升余弦（中心1、两端0）。
    private func makeSurfacePatch(body: SoftBalloon, worldPoint: Vector2) -> [(Int, Double)] {
        let n = body.vertexCount
        let outer = body.loopRanges.first.map { Array($0.start..<($0.start + $0.count)) } ?? Array(0..<n)
        var center = outer[0]
        var best = Double.infinity
        for i in outer {
            let d = body.positions[i].distance(to: worldPoint)
            if d < best { best = d; center = i }
        }
        let half = max(settings.surfaceForcePatchWidth, 1e-4) * 0.5
        var before: [(Int, Double)] = [], after: [(Int, Double)] = []
        for direction in 0..<2 {
            var v = center
            var arc = 0.0
            while arc < half {
                let next = direction == 0 ? body.prevVertex[v] : body.nextVertex[v]
                if next == center { break }
                arc += body.positions[v].distance(to: body.positions[next])
                if arc > half { break }
                let w = 0.5 * (1.0 + cos(Double.pi * arc / half))
                if direction == 0 { before.insert((next, w), at: 0) } else { after.append((next, w)) }
                v = next
            }
        }
        return before + [(center, 1.0)] + after
    }

    private func inflate(_ b: BalloonInstance, mode: InflateMode, cursor: Vector2?) {
        let env = currentEnvironment
        let opts = currentOptions()
        let cursorChamber = cursor.flatMap { chamber(of: b.body, containing: $0) }
        // 充气时自动打结（默认开）：增加气量的操作先打结，避免刚放空自动解结（Q24）的气球一边充一边喷气乱飞
        if settings.autoTieOnInflate {
            switch mode {
            case .once, .toStandard, .toMax:
                if !b.body.isTied {
                    b.body.isTied = true
                    // 解除自动解结的待发状态：刚打结时气量仍在1%以下，不解除的话同一子步末尾又会被解开
                    b.autoUntieArmed = false
                }
            case .deflateOnce, .toEmpty:
                break
            }
        }
        switch mode {
        case .once:
            b.gas.addPuff(volume: settings.singleInflateVolume, species: nextGas.isLiquid ? .air : nextGas,
                          placement: settings.inflatePlacement, cursorChamber: cursorChamber, env: env,
                          smoothing: settings.singlePuffSmoothingDuration, allowOverInflation: settings.allowOverInflation)
            if nextGas.isLiquid {
                // 液体按单次充气的等体积加入
                addLiquid(b, volume: settings.singleInflateVolume, placement: settings.inflatePlacement, cursorChamber: cursorChamber)
            }
        case .deflateOnce:
            b.gas.removePuff(volume: settings.singleDeflateVolume, placement: settings.deflatePlacement,
                             cursorChamber: cursorChamber, env: env, smoothing: settings.singlePuffSmoothingDuration)
        case .toStandard:
            b.gas.rampTotal(to: .standard, species: nextGas.isLiquid ? .air : nextGas, duration: settings.effectiveTransitionDuration)
        case .toMax:
            if isRigid || !settings.allowOverInflation { return }
            b.gas.rampTotal(to: .maximum, species: nextGas.isLiquid ? .air : nextGas, duration: settings.effectiveTransitionDuration)
        case .toEmpty:
            if b.gas.autoInflateEnabled { return }
            b.gas.rampTotal(to: .empty, species: .air, duration: settings.effectiveTransitionDuration)
        }
        _ = opts
    }

    private func addLiquid(_ b: BalloonInstance, volume: Double, placement: GasPlacement, cursorChamber: Int?) {
        let ci: Int
        switch placement {
        case .cursor: ci = cursorChamber ?? b.gas.nozzleChamber
        default: ci = b.gas.nozzleChamber
        }
        var mix = b.gas.mixtures[ci]
        mix.liquidVolume += volume
        b.gas.setMixture(mix, chamber: ci)
    }

    /// 光标所在腔（点在多边形内）。
    private func chamber(of body: SoftBalloon, containing p: Vector2) -> Int? {
        for (ci, region) in body.regions.enumerated() where !region.isThroat {
            if pointInPolygon(p, body.positions, region.vertexIDs) { return ci }
        }
        return nil
    }

    private func pointInPolygon(_ p: Vector2, _ pts: [Vector2], _ ids: [Int]) -> Bool {
        var inside = false
        let n = ids.count
        var j = n - 1
        for i in 0..<n {
            let a = pts[ids[i]], b = pts[ids[j]]
            if (a.y > p.y) != (b.y > p.y) {
                let x = a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x)
                if p.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    // MARK: - 连接

    private func connectBalloons(_ idA: BalloonID, _ idB: BalloonID) {
        guard idA != idB, let a = instance(idA), let b = instance(idB) else { return }
        let pa = SoftAnchor.knotMidpoint(balloon: a.body).position(in: a.body)
        let pb = SoftAnchor.knotMidpoint(balloon: b.body).position(in: b.body)
        rubberBands.append(RubberBand(id: nextBandID, balloonA: idA, endpoint: .balloon(idB),
                                      restLength: pa.distance(to: pb), stiffness: settings.rubberBandStiffness))
        nextBandID += 1
    }

    /// 窗口连接：`localPoint`为点击点相对窗口矩形原点的偏移；锚点取结中点到点击点连线与窗口矩形边界的交点（5.8）。
    private func connectToWindow(_ id: BalloonID, windowID: Int, localPoint: Vector2) {
        guard let a = instance(id), let w = lastObstacles.windows.first(where: { $0.id == windowID }) else { return }
        let knot = SoftAnchor.knotMidpoint(balloon: a.body).position(in: a.body)
        let click = Vector2(x: w.frame.x + localPoint.x, y: w.frame.y + localPoint.y)
        let hit = segmentRectEntry(from: knot, to: click, rect: w.frame) ?? click
        let offset = Vector2(x: hit.x - w.frame.x, y: hit.y - w.frame.y)
        rubberBands.append(RubberBand(id: nextBandID, balloonA: id, endpoint: .window(id: windowID, localOffset: offset),
                                      restLength: knot.distance(to: hit), stiffness: settings.rubberBandStiffness))
        nextBandID += 1
    }

    /// 线段与矩形边界的进入点（起点在矩形外时）。
    private func segmentRectEntry(from a: Vector2, to b: Vector2, rect: BoardRect) -> Vector2? {
        if rect.contains(a) { return a }
        let d = b - a
        var tEntry = 0.0
        var tExit = 1.0
        for axis in 0..<2 {
            let s = axis == 0 ? a.x : a.y
            let dd = axis == 0 ? d.x : d.y
            let lo = axis == 0 ? rect.minX : rect.minY
            let hi = axis == 0 ? rect.maxX : rect.maxY
            if abs(dd) < 1e-12 {
                if s < lo || s > hi { return nil }
                continue
            }
            var t1 = (lo - s) / dd, t2 = (hi - s) / dd
            if t1 > t2 { swap(&t1, &t2) }
            tEntry = max(tEntry, t1)
            tExit = min(tExit, t2)
            if tEntry > tExit { return nil }
        }
        return a + d * tEntry
    }

    private func bindForever(_ ids: [BalloonID]) {
        let valid = ids.filter { instance($0) != nil }
        if valid.count < 2 { return }
        var members = Set(valid)
        // 合并已有节点
        var keep: [SharedNozzleNode] = []
        for node in sharedNodes {
            if node.members.contains(where: { members.contains($0) }) {
                members.formUnion(node.members)
            } else {
                keep.append(node)
            }
        }
        sharedNodes = keep
        let node = SharedNozzleNode(members: valid + members.subtracting(valid).sorted())
        node.arm(balloons: Dictionary(uniqueKeysWithValues: balloons.map { ($0.id, $0.body) }), duration: settings.effectiveTransitionDuration)
        sharedNodes.append(node)
    }

    // MARK: - 帧与子步

    private var isRigid: Bool { environment.softness.value <= 0 }

    /// 由当前有效柔软程度得到求解参数。
    /// 膜跨度与弯曲约束的求解参数（决策79）：产品路径的取值，标定工具可改写。
    /// `bendingScale`为1时按膜线张力F = 2T·D与拉伸模量2T'·D的物理标定；参考试验与资产管线用`SolverOptions`的默认0（关闭）。
    public static var membraneBendingScale: Double = 1.0
    static var maxBendingCorrection: Double = 0.03
    public static var membraneSolver: SolverOptions.MembraneSolver = .iterative
    /// 隐式解的最大跨度（决策97探索用），0为全部跨度。
    public static var implicitMaxStride: Int = 0
    /// 拖拽的渐进阻力开关（诊断用，默认开）。
    public static var dragBrakeEnabled = true
    /// 产品路径的顶点速度上限，m/s（需求方2026-09-16：避免瞬移）。参考试验不走这条路径。
    public static var maxVertexSpeed: Double = 6.0
    /// 产品路径的逐边拉伸上限，相对未拉伸长度（需求方2026-09-16：避免局部被拉到不真实的长度）。
    /// 取λ_max的1.5倍：健康运行时最大边λ在6.5以下，重载荷下会到二三十（决策95），这个值只挡后者。
    public static var maxEdgeStretch: Double = BalloonCalibration.lambdaMax * 1.5
    /// 诊断开关：关掉阻力（只用于定位角动量来源）。
    static var diagnosticsDisableDrag = false
    /// 角动量逐阶段收支的诊断开关（决策91）。默认关闭。
    static var debugAngularBudget = false
    public static var membraneIterations: Int = 4
    /// 膜求解满质量的气球数上限，超过后扫掠次数减半、再超过降到1轮。
    public static var membraneFullQualityCount: Int = 24
    public static var membraneHalfQualityCount: Int = 60
    static var membraneRelax: Double = 0.3
    static var membraneTransport: Double = 0.25

    private func currentOptions() -> SolverOptions {
        var o = SolverOptions()
        let s = environment.softness.value
        if s <= 0 {
            o.shapeMatchingBeta = 1.0
            o.tensionScale = 1.0
        } else if s >= 100 {
            o.shapeMatchingBeta = SoftnessMapping.shapeMatchingBeta(100)
            o.tensionScale = 0.0
        } else {
            o.shapeMatchingBeta = SoftnessMapping.shapeMatchingBeta(s)
            o.tensionScale = SoftnessMapping.tensionScale(s)
        }
        o.velocityRetentionPerSecond = 0.4
        if PhysicsWorld.diagnosticsDisableDrag { o.dragEnabled = false }
        o.maxAreaCorrection = PhysicsWorld.maxAreaCorrectionPerSubstep
        // 膜张力弯曲约束（决策79）：产品路径按物理量级开启；参考试验与资产管线保持v1.3口径（默认0）
        o.membraneBendingScale = PhysicsWorld.membraneBendingScale
        o.maxBendingCorrection = PhysicsWorld.maxBendingCorrection
        // 膜求解的扫掠次数随气球数降级（架构7.2的L梯度）：局部刚度靠多轮扫掠收敛，代价与轮数成正比
        // （20只时4轮4.85 ms、2轮约3.2 ms、1轮约2.3 ms，实测见data/perf/）。
        // 数量少时保物理量级，数量多时先保帧率，形变会变软但不会发散。
        let count = balloons.count
        // 降级阶梯的下限是2轮，不能降到1轮：一轮时膜约束追不上接触注入的修正，
        // 多球加窗口的场景里会指数发散（本机实测40只加6个窗口，一轮时边λ在15 s内涨到3.5e58，两轮时稳定在41.8）。
        let iterations = count <= PhysicsWorld.membraneFullQualityCount ? PhysicsWorld.membraneIterations
            : (count <= PhysicsWorld.membraneHalfQualityCount ? max(PhysicsWorld.membraneIterations / 2, 2)
                                                              : max(PhysicsWorld.membraneIterations / 4, 2))
        o.membraneIterations = iterations
        o.maxVertexSpeed = PhysicsWorld.maxVertexSpeed
        o.maxEdgeStretch = PhysicsWorld.maxEdgeStretch
        o.membraneSolver = PhysicsWorld.membraneSolver
        o.implicitMaxStride = PhysicsWorld.implicitMaxStride
        o.removeShapeMatchingSpin = true
        o.membraneRelax = PhysicsWorld.membraneRelax
        o.membraneTransport = PhysicsWorld.membraneTransport
        return o
    }

    private var frameCandidates: [ContactCandidate] = []
    /// 本帧处于L3降级的层级（诊断可读）。
    public private(set) var l3ActiveLayers: Set<BalloonLayer> = []
    /// 本帧深度重叠的气球对（数组下标，i<j）。
    private var deepPairs: [(Int, Int)] = []
    /// n×n布尔矩阵（i*n+j），供候选生成的排除闭包无哈希查询。
    private var deepPairMatrix: [Bool] = []
    private var frameWalls: [HalfPlaneWall] = []
    /// 逐显示器的边界墙（多显示器且非「广域」时用；单显示器时与`frameWalls`等价）。
    private var frameWallsPerDisplay: [[HalfPlaneWall]] = []
    /// 判定两个显示器是否相邻的容差，m（约1 mm世界尺度）。
    static let displayTouchTolerance = 1e-3
    private var frameWindows: [(obstacle: WindowObstacle, sdf: RoundedRectSDF, movement: Vector2)] = []
    private var firstSubstepOfFrame = false
    private var excludedVertexSets: [Set<Int>] = []

    /// 拥挤与包裹的退避判定（需求方2026-09-16）。**必须在子步之前**：判定放在帧末时，
    /// 窗口出现的那一帧气球已经在子步里被压坏了（本机复现：全屏窗口压上来的第一帧面积比掉到0.006、
    /// 甚至多边形翻转成负面积，退避之后也回不来）。这里在任何接触解算之前就把它们挪走。
    private func applyCrowdingRetreat() {
        guard settings.retreatEnabled else { return }
        let crowded = windowLayerCrowding() > 1.0
        for b in balloons where !b.isRemoving && pins[b.id] == nil && b.layer == .normal {
            // 被拖动中的气球默认退到窗口前方，且不打断拖拽（需求方2026-09-16）
            let engulfer = engulfingWindowID(b)
            guard crowded || engulfer != nil else { continue }
            b.retreat.forceRetreat(blockers: engulfer.map { Set([$0]) } ?? [],
                                   crowded: crowded, covered: !crowded && engulfer != nil,
                                   speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
            b.layer = retreatLayer(for: b)
            limitRetreatSpeed(b)
        }
    }

    private func beginFrame(frameDt: Double) {
        applyCrowdingRetreat()
        // 刚体模式冻结/解冻
        let rigid = isRigid
        for b in balloons {
            for r in b.body.regions where !r.isThroat {
                if rigid { if r.frozenArea == nil { r.frozenArea = r.area } } else { r.frozenArea = nil }
            }
            b.frameContacts.removeAll(keepingCapacity: true)
            b.contactNormals.removeAll(keepingCapacity: true)
        }
        // 边界墙（算法设计5.6的五种多显示器模式）。
        // 「广域」用全部显示器的外接矩形；其余模式逐屏建一组墙，气球按质心归属到某一屏。
        // 「连接」再把「与另一屏相邻且在该方向上有重叠」的那一侧墙去掉，等价于允许区域取矩形并集。
        frameWalls.removeAll(keepingCapacity: true)
        frameWallsPerDisplay.removeAll(keepingCapacity: true)
        let mu = settings.windowFriction
        @inline(__always) func walls(of r: BoardRect, dropping open: (left: Bool, right: Bool, bottom: Bool, top: Bool) = (false, false, false, false)) -> [HalfPlaneWall] {
            var out: [HalfPlaneWall] = []
            if !open.left { out.append(HalfPlaneWall(normal: Vector2(x: 1, y: 0), offset: r.minX, friction: mu)) }
            if !open.right { out.append(HalfPlaneWall(normal: Vector2(x: -1, y: 0), offset: -r.maxX, friction: mu)) }
            if !open.bottom { out.append(HalfPlaneWall(normal: Vector2(x: 0, y: 1), offset: r.minY, friction: mu)) }
            if !open.top { out.append(HalfPlaneWall(normal: Vector2(x: 0, y: -1), offset: -r.maxY, friction: mu)) }
            return out
        }
        if settings.boundaryMode == .wideArea {
            if let bounds = lastObstacles.allowedBounds { frameWalls = walls(of: bounds) }
        } else {
            let regions = lastObstacles.displays
            let touch = PhysicsWorld.displayTouchTolerance
            for (i, d) in regions.enumerated() {
                var open = (left: false, right: false, bottom: false, top: false)
                if settings.boundaryMode == .connected {
                    for (j, o) in regions.enumerated() where j != i {
                        let overlapY = min(d.frame.maxY, o.frame.maxY) - max(d.frame.minY, o.frame.minY)
                        let overlapX = min(d.frame.maxX, o.frame.maxX) - max(d.frame.minX, o.frame.minX)
                        if overlapY > touch {
                            if abs(o.frame.maxX - d.frame.minX) <= touch { open.left = true }
                            if abs(o.frame.minX - d.frame.maxX) <= touch { open.right = true }
                        }
                        if overlapX > touch {
                            if abs(o.frame.maxY - d.frame.minY) <= touch { open.bottom = true }
                            if abs(o.frame.minY - d.frame.maxY) <= touch { open.top = true }
                        }
                    }
                }
                frameWallsPerDisplay.append(walls(of: d.frame, dropping: open))
            }
            // 单显示器时逐屏与外接矩形完全一致，走同一条路径，参考试验逐位不变
            if frameWallsPerDisplay.count == 1 { frameWalls = frameWallsPerDisplay[0] }
        }
        // 窗口SDF与扫掠位移（只对本tick新出现的矩形变化做扫掠）
        frameWindows = lastObstacles.windows.map { w in
            var movement = Vector2.zero
            if let prev = w.previousFrame, lastSeenWindowFrames[w.id] != w.frame { movement = w.frame.center - prev.center }
            return (w, w.sdf, movement)
        }
        lastSeenWindowFrames = Dictionary(uniqueKeysWithValues: lastObstacles.windows.map { ($0.id, $0.frame) })
        // 气球间接触候选（按层级分组；共享气嘴成员互相排除气嘴邻域）
        excludedVertexSets = balloons.map { _ in Set<Int>() }
        var nodeOf: [BalloonID: Int] = [:]
        for (ni, node) in sharedNodes.enumerated() { for id in node.members { nodeOf[id] = ni } }
        for (bi, b) in balloons.enumerated() where nodeOf[b.id] != nil {
            if let nz = b.body.nozzle {
                for seed in [nz.knotA, nz.knotB, nz.lipA, nz.lipB] {
                    var f = seed, bk = seed
                    excludedVertexSets[bi].insert(seed)
                    for _ in 0..<2 {
                        f = b.body.nextVertex[f]
                        bk = b.body.prevVertex[bk]
                        excludedVertexSets[bi].insert(f)
                        excludedVertexSets[bi].insert(bk)
                    }
                }
            }
        }
        let bodies = balloons.map { $0.body }
        let layers = balloons.map { $0.layer }
        // 深度重叠对：顶点对胶囊接触只能解算边界附近约3.5 cm的穿透，更深的重叠（出生拥挤、200只密排）用整体分离，
        // 否则被推出的只有靠近对方边界的一圈顶点，气球会被撕开（本机复现）
        deepPairs.removeAll(keepingCapacity: true)
        if deepPairMatrix.count != bodies.count * bodies.count {
            deepPairMatrix = [Bool](repeating: false, count: bodies.count * bodies.count)
        } else {
            for k in 0..<deepPairMatrix.count { deepPairMatrix[k] = false }
        }
        let radii = bodies.map { b -> Double in
            var a = 0.0
            for r in b.regions where !r.isThroat { a += max(r.area, 0) }
            return (a / Double.pi).squareRoot()
        }
        let n = bodies.count
        let centroids = bodies.map { $0.centroid }
        // L3判定：按层统计标准面积填充率
        var fill: [BalloonLayer: Double] = [:]
        let regionArea = lastObstacles.displays.reduce(0.0) { $0 + $1.frame.width * $1.frame.height }
        for (i, b) in balloons.enumerated() where !b.isRemoving {
            var std = 0.0
            for r in b.body.regions where !r.isThroat { std += r.standardArea }
            fill[layers[i], default: 0] += std
        }
        var l3Layers = Set<BalloonLayer>()
        if regionArea > 0 {
            for (layer, a) in fill where a / regionArea > PhysicsWorld.l3FillFraction { l3Layers.insert(layer) }
        }
        l3ActiveLayers = l3Layers
        for i in 0..<n {
            for j in (i + 1)..<n where layers[i] == layers[j] && !balloons[i].isRemoving && !balloons[j].isRemoving {
                let d = centroids[i].distance(to: centroids[j])
                let ratio = l3Layers.contains(layers[i]) ? 1.0 : PhysicsWorld.deepOverlapRatio
                if d < ratio * (radii[i] + radii[j]) {
                    deepPairs.append((i, j))
                    deepPairMatrix[i * n + j] = true
                    deepPairMatrix[j * n + i] = true
                }
            }
        }
        let count = n
        let matrix = deepPairMatrix
        frameCandidates = contactSolver.buildCandidates(
            balloons: bodies, layers: layers,
            excluded: { i, j in matrix[i * count + j] },
            excludedVertices: nodeOf.isEmpty ? nil : excludedVertexSets,
            skipLayers: l3Layers,
            frameDt: frameDt)
        firstSubstepOfFrame = true
    }

    private func substep(dt: Double) {
        environment.advance(dt)
        let env = environment.environment
        let opts = currentOptions()
        let bodies = balloons.map { $0.body }
        let byID: [BalloonID: SoftBalloon] = Dictionary(uniqueKeysWithValues: balloons.map { ($0.id, $0.body) })

        // 1. 气体网络（含喷射推力）、喷流对他球、广域吸引
        for b in balloons {
            b.gas.update(dt: dt, env: env, settings: settings, tensionScale: opts.tensionScale, nozzleOpen: !b.body.isTied)
        }
        for b in balloons where b.gas.jet.isActive {
            for other in balloons where other !== b && other.layer == b.layer {
                applyJet(b.gas.jet, onto: other.body, env: env, options: opts)
            }
        }
        if settings.boundaryMode == .wideArea, let bounds = lastObstacles.allowedBounds {
            for b in balloons where !b.isRemoving {
                var minX = bounds.maxX, maxX = bounds.minX
                for d in lastObstacles.displays {
                    minX = min(minX, d.frame.minX); maxX = max(maxX, d.frame.maxX)
                }
                // 单显示器时与边界一致，不触发；多显示器时把屏外顶点吸向最近显示器横向范围
                b.body.accumulateLateralAttraction(minX: minX, maxX: maxX)
            }
        }

        applySurfaceForce(dt: dt)
        // 角动量逐阶段收支（诊断用，决策91）：定位「哪个阶段在往气球里注入转动」。
        // 默认关闭，只在`press_main.swift`一类的诊断程序里打开。
        var debugL = 0.0
        if PhysicsWorld.debugAngularBudget, let b = balloons.first { debugL = b.body.angularMomentum(dt: dt) }
        @inline(__always) func noteAngular(_ stage: String) {
            guard PhysicsWorld.debugAngularBudget, let b = balloons.first else { return }
            let now = b.body.angularMomentum(dt: dt)
            print(String(format: "      %@ ΔL=%+.3e", stage, now - debugL))
            debugL = now
        }

        // 2. 预测与积分
        for b in balloons { b.body.beginSubstep(dt: dt, env: env, options: opts) }
        noteAngular("预测+膜")

        // 3. 拖动：整体平移使锚点跟随光标（框架速度 = 光标速度），单子步不超过10 m/s·dt
        if let d = drag, let b = instance(d.id) {
            let cur = d.anchor.position(in: b.body)
            var e = d.target - cur
            let maxStep = 10.0 * dt
            if e.length > maxStep {
                e = e * (maxStep / e.length)
                for i in 0..<b.body.vertexCount { b.body.shiftPrevious(vertex: i, by: e) }
            }
            b.body.translate(by: e)
        }

        // 4. 接触：边界 → 窗口（SDF与扫掠）→ 气球间。L3层（超容量）用包围圆整体推出，不做逐顶点接触
        for b in balloons {
            let dragged = (drag?.id == b.id) || (grab?.balloonID == b.id)
            let skipWalls = b.isRemoving || (settings.boundaryMode == .soft && dragged)
            let rigid = l3ActiveLayers.contains(b.layer)
            if !skipWalls {
                for wall in wallsFor(b) {
                    if rigid { projectWallRigid(wall, on: b, dt: dt) } else { projectWallRecording(wall, on: b, dt: dt) }
                }
            }
            if b.layer == .normal {
                if rigid { projectWindowsRigid(on: b, dt: dt) } else { projectWindows(on: b, dt: dt) }
            }
        }
        if !frameCandidates.isEmpty {
            contactSolver.project(frameCandidates, balloons: bodies, friction: settings.balloonFriction, dt: dt)
        }
        // 深度重叠的整体分离：沿质心连线按质量比例把两球推开（当作搬运，不注入速度），每对每子步最多deepOverlapStep，
        // 每只气球累计后限幅到deepOverlapTotalStep
        if !deepPairs.isEmpty {
            var shift = [Vector2](repeating: .zero, count: bodies.count)
            let centroids = bodies.map { $0.centroid }
            for (i, j) in deepPairs {
                let a = bodies[i], b = bodies[j]
                var dir = centroids[j] - centroids[i]
                var d = dir.length
                if d < 1e-9 {
                    dir = Vector2(x: cos(Double(i * 7 + j)), y: sin(Double(i * 7 + j)))
                    d = 0
                } else {
                    dir = dir * (1.0 / d)
                }
                var ra = 0.0, rb = 0.0
                for r in a.regions where !r.isThroat { ra += max(r.area, 0) }
                for r in b.regions where !r.isThroat { rb += max(r.area, 0) }
                let ratio = l3ActiveLayers.contains(balloons[i].layer) ? 1.0 : PhysicsWorld.deepOverlapRatio
                let target = ratio * ((ra / Double.pi).squareRoot() + (rb / Double.pi).squareRoot())
                let gap = target - d
                if gap <= 0 { continue }
                let step = min(gap, PhysicsWorld.deepOverlapStep)
                let ma = a.totalMass, mb = b.totalMass
                let fa = mb / max(ma + mb, 1e-12), fb = ma / max(ma + mb, 1e-12)
                shift[i] += dir * (-step * fa)
                shift[j] += dir * (step * fb)
            }
            for (k, body) in bodies.enumerated() {
                var s = shift[k]
                let len = s.length
                if len <= 0 { continue }
                if len > PhysicsWorld.deepOverlapTotalStep { s = s * (PhysicsWorld.deepOverlapTotalStep / len) }
                for vi in 0..<body.vertexCount { body.shiftPrevious(vertex: vi, by: s) }
                body.translate(by: s)
            }
        }

        // 5. 腔面积 → 逐边 → 形状匹配
        noteAngular("接触")
        for b in balloons { b.body.projectInternalConstraints(dt: dt, env: env, options: opts) }
        noteAngular("面积+边+形状")

        // 6. 附着：抓取、贴住、橡皮筋、打结、共享气嘴粒子
        if let g = grab, let b = instance(g.balloonID) {
            // 濒临塌缩时给拖拽渐进阻力（需求方2026-09-16）：拖向屏幕边缘时继续精确跟随只会把气球压塌，
            // 这里让被拖的点逐渐跟不上，拖拽状态与光标位置都不变，回到正常范围即刻恢复精确跟随。
            let brake = PhysicsWorld.dragBrakeEnabled
                ? b.body.deformationBrake(limit: max(settings.surfaceForceMaxDepthFraction, 0.05)) : 1.0
            g.project(balloon: b.body, dt: dt, brake: brake)
        }
        for (id, pin) in pins.sorted(by: { $0.key < $1.key }) {
            if let b = instance(id) { pin.project(balloon: b.body, dt: dt) }
        }
        for band in rubberBands {
            guard let a = instance(band.balloonA) else { continue }
            let anchorA = SoftAnchor.knotMidpoint(balloon: a.body)
            switch band.endpoint {
            case let .balloon(idB):
                guard let bb = instance(idB) else { continue }
                band.project(balloonA: a.body, anchorA: anchorA, balloonB: bb.body,
                             anchorB: SoftAnchor.knotMidpoint(balloon: bb.body), fixedPoint: nil, dt: dt)
            case let .window(wid, offset):
                guard let w = lastObstacles.windows.first(where: { $0.id == wid }) else { continue }
                let p = Vector2(x: w.frame.x + offset.x, y: w.frame.y + offset.y)
                band.project(balloonA: a.body, anchorA: anchorA, balloonB: nil, anchorB: nil, fixedPoint: p, dt: dt)
            }
        }
        for b in balloons { b.body.projectKnot(dt: dt) }
        for node in sharedNodes { node.project(balloons: byID, dt: dt) }

        // 7. 速度回算与阻尼
        noteAngular("附着")
        for b in balloons { b.body.endSubstep(dt: dt, options: opts) }
        clampSurfaceForceSpeed()

        // 8. 自动解结（Q24）：只在气量从≥1%降到<1%标准量的瞬间解结一次
        for b in balloons {
            let empty = b.gas.totalMoles < 0.01 * b.gas.standardMoles
            if empty {
                if b.autoUntieArmed {
                    b.body.isTied = false
                    b.autoUntieArmed = false
                }
            } else {
                b.autoUntieArmed = true
            }
        }
        firstSubstepOfFrame = false
    }

    /// 窗口层的拥挤度（需求方2026-09-16）：该层气球标准面积之和除以可用面积（允许区域减去窗口覆盖）。
    /// 超过1即「可用面积装不下这一层的气球」，触发无条件退避。
    /// 窗口覆盖按裁剪到区域后的矩形面积求和，重叠会被重复计，因此对并集是偏大的估计，判据偏保守（更早退避），
    /// 这正是需要的方向。没有显示器时返回0。
    private func windowLayerCrowding() -> Double {
        guard let bounds = lastObstacles.allowedBounds else { return 0 }
        let regionArea = bounds.width * bounds.height
        guard regionArea > 1e-9 else { return 0 }
        var covered = 0.0
        for w in lastObstacles.windows where w.layer == .normal {
            let x0 = Swift.max(w.frame.minX, bounds.minX), x1 = Swift.min(w.frame.maxX, bounds.maxX)
            let y0 = Swift.max(w.frame.minY, bounds.minY), y1 = Swift.min(w.frame.maxY, bounds.maxY)
            if x1 > x0 && y1 > y0 { covered += (x1 - x0) * (y1 - y0) }
        }
        let free = Swift.max(regionArea - Swift.min(covered, regionArea), 0)
        // 分母要包含「想待在窗口层的气球」，也就是当前在普通层的，加上已经因为拥挤退走的。
        // 只数普通层的话，它们一退走分母就归零、判据立刻解除，下一帧又被退避，层级每帧来回跳（本机实测）。
        var needed = 0.0
        for b in balloons where !b.isRemoving && pins[b.id] == nil
            && (b.layer == .normal || (b.retreat.isRetreated && b.retreat.isCrowded)) {
            for r in b.body.regions where !r.isThroat { needed += r.standardArea }
        }
        if needed <= 0 { return 0 }
        if free <= 1e-9 { return .infinity }
        return needed / free
    }

    private func endFrame(frameDt: Double) {
        // 退避状态机与返回
        let crowded = settings.retreatEnabled && windowLayerCrowding() > 1.0
        for b in balloons where !b.isRemoving && pins[b.id] == nil {
            b.retreat.tickSpeedLimit(frameDt)
            if b.layer == .normal {
                let threshold = settings.retreatEnabled ? settings.squeezeThreshold : Double.infinity
                if b.retreat.observe(contacts: b.frameContacts, balloon: b.body, dt: frameDt, squeezeThreshold: threshold) {
                    b.retreat.forceRetreat(blockers: b.retreat.blockerIDs, crowded: false,
                                           speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
                    b.layer = retreatLayer(for: b)
                    limitRetreatSpeed(b)
                }
            } else if b.retreat.isRetreated {
                if b.retreat.isCrowded {
                    if b.retreat.observeCrowdRelease(stillCrowded: crowded) { b.layer = .normal }
                } else if b.retreat.isCovered {
                    if b.retreat.observeCoverageRelease(coverage: windowCoverage(of: b).coverage,
                                                        threshold: settings.retreatCoverageThreshold,
                                                        hysteresis: settings.retreatCoverageHysteresis) {
                        b.layer = .normal
                    }
                } else if b.retreat.observeRetreated(windows: lastObstacles.windows, boundingBox: b.body.boundingBox) {
                    b.layer = .normal
                }
            }
            // 退避后的限速：不限时窗口突然压上来会把气球弹出去，观感是瞬移（实测顶点速度到30.85 m/s）
            if b.retreat.speedLimitRemaining > 0 { limitRetreatSpeed(b) }
        }
        // 兜底（需求方2026-09-16）：已经进入不可恢复状态（面积变负、坐标非有限、面积塌到目标的2%以下）的气球，
        // 直接退避到后方、复位形状与气体分布，让用户感知不到这是个bug。
        for b in balloons where !b.isRemoving && b.body.isUnrecoverable {
            recoverCollapsedBalloon(b)
        }

        // 移除中的气球：AABB离开所有显示器后销毁
        balloons.removeAll { b in
            guard b.isRemoving else { return false }
            if lastObstacles.displays.isEmpty { return true }
            let box = b.body.boundingBox
            return !lastObstacles.displays.contains { rectsIntersect($0.frame, box) }
        }
    }

    // MARK: - 接触细节

    private func projectWallRecording(_ wall: HalfPlaneWall, on b: BalloonInstance, dt: Double) {
        let body = b.body
        var touched = false
        for i in 0..<body.vertexCount {
            let d = body.positions[i].dot(wall.normal) - wall.offset
            if d < 0 {
                touched = true
                body.resolveContact(vertex: i, penetration: d, normal: wall.normal, bodyVelocity: wall.velocity,
                                    friction: wall.friction, dt: dt)
                b.contactNormals[i] = ContactNormalSnapshot(vertex: i, normal: SIMD2(Float(wall.normal.x), Float(wall.normal.y)), windowID: nil)
            }
        }
        if touched && !b.frameContacts.contains(where: { $0.windowID == nil && $0.normal == wall.normal }) {
            b.frameContacts.append(WindowContactObservation(normal: wall.normal, windowID: nil))
        }
    }

    /// L3：把整只气球当作包围圆（等效半径）沿法向整体推出，位移当作搬运，接近的法向速度改为接触体速度（非弹性）。
    private func pushOutRigid(_ b: BalloonInstance, normal n: Vector2, penetration d: Double, bodyVelocity: Vector2, dt: Double) {
        if d >= 0 { return }
        let body = b.body
        let shift = n * (-d)
        for i in 0..<body.vertexCount {
            body.shiftPrevious(vertex: i, by: shift)
            let vn = (body.velocities[i] - bodyVelocity).dot(n)
            if vn < 0 { body.shiftPrevious(vertex: i, by: n * (vn * dt)) }
        }
        body.translate(by: shift)
    }

    private func equivalentRadius(_ body: SoftBalloon) -> Double {
        var a = 0.0
        for r in body.regions where !r.isThroat { a += max(r.area, 0) }
        return (a / Double.pi).squareRoot()
    }

    private func projectWallRigid(_ wall: HalfPlaneWall, on b: BalloonInstance, dt: Double) {
        let body = b.body
        let c = body.centroid
        let d = c.dot(wall.normal) - wall.offset - equivalentRadius(body)
        if d < 0 {
            pushOutRigid(b, normal: wall.normal, penetration: d, bodyVelocity: wall.velocity, dt: dt)
            if !b.frameContacts.contains(where: { $0.windowID == nil && $0.normal == wall.normal }) {
                b.frameContacts.append(WindowContactObservation(normal: wall.normal, windowID: nil))
            }
        }
    }

    private func projectWindowsRigid(on b: BalloonInstance, dt: Double) {
        let body = b.body
        for (w, sdf, _) in frameWindows where w.layer == b.layer {
            let c = body.centroid
            let (dist, n) = sdf.evaluate(c)
            let d = dist - equivalentRadius(body)
            if d < 0 {
                pushOutRigid(b, normal: n, penetration: d, bodyVelocity: w.velocity, dt: dt)
                if !b.frameContacts.contains(where: { $0.windowID == w.id }) {
                    b.frameContacts.append(WindowContactObservation(normal: n, windowID: w.id))
                }
            }
        }
    }

    private func projectWindows(on b: BalloonInstance, dt: Double) {
        let body = b.body
        let mu = settings.windowFriction
        for (w, sdf, movement) in frameWindows where w.layer == b.layer {
            var touchedNormal: Vector2? = nil
            let sweep = movement.length > 0.01
            let dir = sweep ? movement * (1.0 / movement.length) : .zero
            for i in 0..<body.vertexCount {
                var p = body.positions[i]
                if firstSubstepOfFrame && sweep, let prev = w.previousFrame {
                    // 采样间扫掠：窗口相对顶点的运动轨迹穿过上一矩形 → 把顶点搬到当前矩形沿运动方向的前沿之外
                    if segmentIntersectsRect(from: p, to: p - movement, rect: prev) {
                        if let tFar = rayExit(from: p, dir: dir, rect: w.frame) {
                            let target = p + dir * (tFar + 1e-4)
                            var v = body.velocities[i]
                            let vn = v.dot(dir)
                            let wn = w.velocity.dot(dir)
                            if wn > vn { v += dir * (wn - vn) }
                            body.teleport(vertex: i, to: target, velocity: v, dt: dt)
                            p = target
                            touchedNormal = dir
                            b.contactNormals[i] = ContactNormalSnapshot(vertex: i, normal: SIMD2(Float(dir.x), Float(dir.y)), windowID: w.id)
                            continue
                        }
                    }
                }
                let (d, n) = sdf.evaluate(p)
                if d < 0 {
                    body.resolveContact(vertex: i, penetration: d, normal: n, bodyVelocity: w.velocity, friction: mu, dt: dt)
                    if touchedNormal == nil { touchedNormal = n }
                    b.contactNormals[i] = ContactNormalSnapshot(vertex: i, normal: SIMD2(Float(n.x), Float(n.y)), windowID: w.id)
                }
            }
            if let n = touchedNormal, !b.frameContacts.contains(where: { $0.windowID == w.id }) {
                b.frameContacts.append(WindowContactObservation(normal: n, windowID: w.id))
            }
        }
    }

    private func segmentIntersectsRect(from a: Vector2, to b: Vector2, rect: BoardRect) -> Bool {
        segmentRectEntry(from: a, to: b, rect: rect) != nil
    }

    /// 射线p + dir·t离开矩形时的t（射线与矩形相交时）；起点在矩形外且射线穿过时返回远交点。
    private func rayExit(from p: Vector2, dir: Vector2, rect: BoardRect) -> Double? {
        var tNear = -Double.infinity
        var tFar = Double.infinity
        for axis in 0..<2 {
            let s = axis == 0 ? p.x : p.y
            let d = axis == 0 ? dir.x : dir.y
            let lo = axis == 0 ? rect.minX : rect.minY
            let hi = axis == 0 ? rect.maxX : rect.maxY
            if abs(d) < 1e-12 {
                if s < lo || s > hi { return nil }
                continue
            }
            var t1 = (lo - s) / d, t2 = (hi - s) / d
            if t1 > t2 { swap(&t1, &t2) }
            tNear = max(tNear, t1)
            tFar = min(tFar, t2)
            if tNear > tFar { return nil }
        }
        if tFar < 0 { return nil }
        return tFar
    }

    /// 喷流对他球（5.2）：半角15°圆锥，轴向速度v(x) = v_jet·min(1, 6d/x)，对锥内迎风顶点施二次阻力。
    private func applyJet(_ jet: JetState, onto target: SoftBalloon, env: GasEnvironment, options: SolverOptions) {
        let tanHalf = tan(15.0 * Double.pi / 180.0)
        let n = target.vertexCount
        for i in 0..<n {
            let r = target.positions[i] - jet.origin
            let x = r.dot(jet.axis)
            if x <= 1e-6 { continue }
            let lateral = (r - jet.axis * x).length
            if lateral > x * tanHalf { continue }
            let v = jet.speed * min(1.0, 6.0 * jet.orificeDiameter / x)
            // 顶点外法向（相邻两边法向平均）朝向喷流来向才受力
            let prev = target.positions[target.prevVertex[i]], next = target.positions[target.nextVertex[i]]
            let e = next - prev
            let outward = Vector2(x: e.y, y: -e.x).normalized(or: jet.axis)
            if outward.dot(jet.axis) >= 0 { continue }
            let rel = v - target.velocities[i].dot(jet.axis)
            if rel <= 0 { continue }
            let owner = target.edgeOwner[i]
            let depth = owner >= 0 ? target.regions[owner].depth() : 0.05
            let len = 0.5 * (prev.distance(to: target.positions[i]) + target.positions[i].distance(to: next))
            let f = 0.5 * env.density * options.dragCoefficient * rel * rel * (0.5 * len) * depth
            target.externalForces[i] += jet.axis * f
        }
    }

    // MARK: - 快照

    private func makeSnapshot() -> WorldSnapshot {
        let env = environment.environment
        let opts = currentOptions()
        var out: [BalloonSnapshot] = []
        out.reserveCapacity(balloons.count)
        for b in balloons {
            let body = b.body
            let lams = body.lambdaPerVertex()
            let nz = body.nozzle
            var nozzleSnap = NozzleSnapshot(base: .zero, axis: SIMD2(0, -1), isTied: body.isTied, lipWidth: 0)
            if let nz {
                let knotMid = (body.positions[nz.knotA] + body.positions[nz.knotB]) * 0.5
                let lipMid = (body.positions[nz.lipA] + body.positions[nz.lipB]) * 0.5
                let axis = (lipMid - knotMid).normalized(or: Vector2(x: 0, y: -1))
                nozzleSnap = NozzleSnapshot(base: SIMD2(Float(knotMid.x), Float(knotMid.y)),
                                            axis: SIMD2(Float(axis.x), Float(axis.y)), isTied: body.isTied,
                                            lipWidth: Float(body.positions[nz.lipA].distance(to: body.positions[nz.lipB])))
            }
            let pressure = b.gas.chamberPressures[b.gas.nozzleChamber]
            let c = body.centroid
            out.append(BalloonSnapshot(
                id: b.id, shape: b.shape, color: b.color, layer: b.layer,
                vertices: body.positions.map { SIMD2(Float($0.x), Float($0.y)) },
                loopSizes: body.loopRanges.map { $0.count },
                lambdaPerVertex: lams.map { Float($0) },
                regionShape: body.regions.map { Float($0.shapeParameter(law: law)) },
                nozzle: nozzleSnap,
                contactNormals: b.contactNormals.keys.sorted().map { b.contactNormals[$0]! },
                isSelected: b.isSelected,
                isGrabbed: grab?.balloonID == b.id || drag?.id == b.id,
                isPinned: pins[b.id] != nil,
                isAutoInflating: b.gas.autoInflateEnabled,
                pressureDeltaPa: pressure,
                totalMoles: b.gas.totalMoles,
                fillRatio: b.gas.standardMoles > 0 ? b.gas.totalMoles / b.gas.standardMoles : 0,
                dominantSpecies: b.gas.dominantSpecies,
                centroid: SIMD2(Float(c.x), Float(c.y))))
        }
        var conns: [ConnectionSnapshot] = []
        for band in rubberBands {
            guard let a = instance(band.balloonA) else { continue }
            let pa = SoftAnchor.knotMidpoint(balloon: a.body).position(in: a.body)
            switch band.endpoint {
            case let .balloon(idB):
                guard let bb = instance(idB) else { continue }
                let pb = SoftAnchor.knotMidpoint(balloon: bb.body).position(in: bb.body)
                conns.append(ConnectionSnapshot(kind: .rubberBandBalloon, balloonA: band.balloonA, balloonB: idB, windowID: nil,
                                                endpointA: SIMD2(Float(pa.x), Float(pa.y)), endpointB: SIMD2(Float(pb.x), Float(pb.y)),
                                                isActive: true))
            case let .window(wid, offset):
                let w = lastObstacles.windows.first { $0.id == wid }
                let pb = w.map { Vector2(x: $0.frame.x + offset.x, y: $0.frame.y + offset.y) } ?? pa
                conns.append(ConnectionSnapshot(kind: .rubberBandWindow, balloonA: band.balloonA, balloonB: nil, windowID: wid,
                                                endpointA: SIMD2(Float(pa.x), Float(pa.y)), endpointB: SIMD2(Float(pb.x), Float(pb.y)),
                                                isActive: w != nil))
            }
        }
        let byID: [BalloonID: SoftBalloon] = Dictionary(uniqueKeysWithValues: balloons.map { ($0.id, $0.body) })
        let nodes = sharedNodes.map { node -> SharedNozzleNodeSnapshot in
            let p = node.position(balloons: byID)
            return SharedNozzleNodeSnapshot(members: node.members, position: SIMD2(Float(p.x), Float(p.y)))
        }
        _ = env; _ = opts
        return WorldSnapshot(tick: tick, simTime: simTime, balloons: out, connections: conns, sharedNozzleNodes: nodes,
                             isPaused: isPaused, effectiveTimeScale: isPaused ? 0 : settings.effectiveTimeScale,
                             stepDuration: lastStepDuration)
    }

    // MARK: - 诊断入口（公开只读；基准工具与调试用，不改变状态）

    /// 只读访问某只气球的软体（诊断与基准；渲染与UI应只用快照）。
    public func debugBody(of id: BalloonID) -> SoftBalloon? { instance(id)?.body }

    // MARK: - 测试与诊断入口（internal）

    public var balloonCount: Int { balloons.count }
    var registeredMeshShapes: [BalloonShape] { meshes.keys.sorted { $0.rawValue < $1.rawValue } }
    func body(of id: BalloonID) -> SoftBalloon? { instance(id)?.body }
    func gasNetwork(of id: BalloonID) -> GasNetwork? { instance(id)?.gas }
    func layer(of id: BalloonID) -> BalloonLayer? { instance(id)?.layer }
    func retreatState(of id: BalloonID) -> RetreatStateMachine? { instance(id)?.retreat }
    var allIDs: [BalloonID] { balloons.map { $0.id } }
    var sharedNodeCount: Int { sharedNodes.count }
    var rubberBandCount: Int { rubberBands.count }
    /// 测试：直接给某只气球设统一速度。
    func setVelocity(of id: BalloonID, _ v: Vector2) { instance(id)?.body.setUniformVelocity(v) }
    /// 测试：直接平移某只气球。
    func translate(id: BalloonID, by d: Vector2) { instance(id)?.body.translate(by: d) }
}

// ===== Sources/BalloonCore/RandomSource.swift =====

/// 可注入种子的确定性随机源（SplitMix64）。世界内所有随机数（出生位置、退避抽签）只能来自它，
/// 保证同一命令序列与障碍物序列得到逐位相同的轨迹（开发指引3.1）。
public struct RandomSource: RandomNumberGenerator, Equatable, Sendable {
    public private(set) var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// [0, 1)区间均匀双精度数。
    public mutating func nextUnitDouble() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    /// 闭区间内均匀双精度数。
    public mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * nextUnitDouble()
    }

    /// [0, n)内均匀整数；n ≤ 0时返回0。
    public mutating func nextInt(below n: Int) -> Int {
        if n <= 0 { return 0 }
        return Int(next() % UInt64(n))
    }
}

// ===== Sources/BalloonCore/ReferenceExperiments.swift =====

/// 与`scripts/physics/xpbd_ring_experiment.py`（v5）逐步对应的参考试验A到E。
/// 用途：单元测试对照Python结果；`balloonctl`自检；性能基准。全部确定性，无随机数。
public enum ReferenceExperiments {
    public static let fps: Double = 60
    public static let substeps: Int = 4
    public static var dt: Double { 1.0 / (fps * Double(substeps)) }

    static let law = LatexLaw.calibrated
    static var lambdaStd: Double { BalloonCalibration.lambdaStd }
    static var derived: DerivedDefaults { DerivedDefaults.derive(law: law, lambdaStd: lambdaStd) }

    static func options(beta: Double, gravity: Bool, buoyancy: Bool, drag: Bool) -> SolverOptions {
        var o = SolverOptions()
        o.shapeMatchingBeta = beta
        o.gravityEnabled = gravity
        o.buoyancyEnabled = buoyancy
        o.dragEnabled = drag
        return o
    }

    // MARK: - A 单腔逐次充气

    public struct PuffRecord: Codable, Equatable {
        public var puff: Int
        public var moles: Double
        public var area: Double
        public var areaFree: Double
        public var lambdaEquivalent: Double
        public var lambdaEdgeMean: Double
        public var lambdaEdgeMin: Double
        public var lambdaEdgeMax: Double
        public var pressureVirial: Double
        public var pressureEquilibrium: Double
        public var pressureGasLaw: Double
        public var pressureAnalytic: Double
        public var volumeLiters: Double
    }

    public struct ResultA: Codable, Equatable {
        public var records: [PuffRecord]
        public var maxKineticEnergy: Double
        public var maxAreaOvershoot: Double
    }

    public static func experimentA(puffs: Int = 28, settleFrames: Int = 90) -> ResultA {
        let env = GasEnvironment.standardAir
        let n = 64
        let rStd = 0.1524
        let pts = ShapeBuilders.circle(vertexCount: n, radius: rStd)
        let aStd = PolygonMath.signedArea(pts)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<n), standardArea: aStd, lambdaStd: lambdaStd)
        let balloon = SoftBalloon(positions: pts, regions: [region], law: law)
        let opts = options(beta: 0.02, gravity: false, buoyancy: false, drag: true)
        let puffMoles = DerivedDefaults.moles(ambientVolume: derived.singleInflateVolume, pressure: env.pressure)
        region.moles = puffMoles
        balloon.rescaleToGas(env: env, options: opts)
        let r0 = rStd / lambdaStd
        var records: [PuffRecord] = []
        var maxKE = 0.0
        var maxOvershoot = 0.0
        for puff in 1...puffs {
            region.moles = puffMoles * Double(puff)
            var prevArea = region.area
            for _ in 0..<settleFrames {
                for _ in 0..<substeps { balloon.substep(dt: dt, env: env, options: opts) }
                maxKE = max(maxKE, balloon.kineticEnergy())
                if region.area < prevArea - 1e-12 { maxOvershoot = max(maxOvershoot, prevArea - region.area) }
                prevArea = region.area
            }
            let lams = balloon.edgeLambdas()
            let lamEq = (region.area / region.deflatedArea).squareRoot()
            records.append(PuffRecord(
                puff: puff,
                moles: region.moles,
                area: region.area,
                areaFree: region.freeArea(env: env),
                lambdaEquivalent: lamEq,
                lambdaEdgeMean: region.lambdaMean,
                lambdaEdgeMin: lams.min() ?? 0,
                lambdaEdgeMax: lams.max() ?? 0,
                pressureVirial: region.virialPressure,
                pressureEquilibrium: region.equilibriumPressure(env: env, law: law, tensionScale: 1.0),
                pressureGasLaw: region.gasLawPressure(env: env),
                pressureAnalytic: law.sphereOverpressure(lambda: lamEq, r0: r0),
                volumeLiters: region.volume() * 1e3
            ))
        }
        return ResultA(records: records, maxKineticEnergy: maxKE, maxAreaOvershoot: maxOvershoot)
    }

    // MARK: - B 双腔顺序充气（两叶腔 + 喉道区）

    public struct ResultB: Codable, Equatable {
        public var timeLeftReaches60Percent: Double?
        public var timeNeckLambdaExceeds2: Double?
        public var timeRightReaches60Percent: Double?
        public var sequentialInflationObserved: Bool
        public var finalAreaLeftCm2: Double
        public var finalAreaNeckCm2: Double
        public var finalAreaRightCm2: Double
        public var finalPressureLeft: Double
        public var finalPressureNeck: Double
        public var finalPressureRight: Double
        public var peakPressureLeftAfter1s: Double
        public var maxLambdaNeck: Double
        public var sharedThroatVertices: [Int]
        public var conductance: Double
    }

    public static func experimentB(duration: Double = 60) -> ResultB {
        let env = GasEnvironment.standardAir
        let rt = env.rt
        let d = ShapeBuilders.dumbbell(verticesPerLobe: 30, radius: 0.09, neckHalfWidth: 0.025, gap: 0.05)
        let aLeft = PolygonMath.signedArea(of: d.points, indices: d.leftIDs)
        let aNeck = PolygonMath.signedArea(of: d.points, indices: d.neckIDs)
        let aRight = PolygonMath.signedArea(of: d.points, indices: d.rightIDs)
        let left = Region(name: "left", kind: .chamber, vertexIDs: d.leftIDs, standardArea: aLeft, lambdaStd: lambdaStd)
        let neck = Region(name: "neck", kind: .throat, vertexIDs: d.neckIDs, standardArea: aNeck, lambdaStd: lambdaStd)
        let right = Region(name: "right", kind: .chamber, vertexIDs: d.rightIDs, standardArea: aRight, lambdaStd: lambdaStd)
        left.clusterIDs = ShapeBuilders.mergedCluster(d.leftIDs, d.neckIDs)
        right.clusterIDs = ShapeBuilders.mergedCluster(d.rightIDs, d.neckIDs)
        let balloon = SoftBalloon(positions: d.points, regions: [left, neck, right], law: law)
        let opts = options(beta: 0.05, gravity: false, buoyancy: false, drag: true)
        left.moles = 0.005 * env.pressure * left.standardVolume / rt
        right.moles = 0.005 * env.pressure * right.standardVolume / rt
        balloon.rescaleToGas(env: env, options: opts)

        let inflow = DerivedDefaults.moles(ambientVolume: derived.autoInflateRate, pressure: env.pressure) * 0.5
        let nQuarter = 0.25 * env.pressure * left.standardVolume / rt
        let conductance = nQuarter / 500.0

        func flowStep(_ dt: Double) {
            let pa = left.equilibriumPressure(moles: left.moles, env: env, law: law, tensionScale: 1.0)
            let pc = right.equilibriumPressure(moles: right.moles, env: env, law: law, tensionScale: 1.0)
            neck.imposedPressure = 0.5 * (pa + pc)
            let epsA = max(1e-3 * left.moles, 1e-7)
            let epsC = max(1e-3 * right.moles, 1e-7)
            let sa = (left.equilibriumPressure(moles: left.moles + epsA, env: env, law: law, tensionScale: 1.0) - pa) / epsA
            let sc = (right.equilibriumPressure(moles: right.moles + epsC, env: env, law: law, tensionScale: 1.0) - pc) / epsC
            var dn = conductance * dt * (pa - pc) / (1.0 + conductance * dt * max(sa + sc, 0.0))
            dn = max(-0.95 * right.moles, min(0.95 * left.moles, dn))
            left.moles -= dn
            right.moles += dn
        }

        // 预热2 s：只做流动与施加压差，不进气
        for _ in 0..<Int(fps * 2) {
            for _ in 0..<substeps {
                flowStep(dt)
                balloon.substep(dt: dt, env: env, options: opts)
            }
        }
        let frames = Int(duration * fps)
        let nTotalTarget = 1.02 * env.pressure * (left.standardVolume + right.standardVolume) / rt
        var tLeft: Double?
        var tNeck: Double?
        var tRight: Double?
        var peakLeft = 0.0
        var maxLamNeck = 0.0
        var pL = 0.0, pN = 0.0, pR = 0.0
        for f in 0..<frames {
            let t = Double(f) / fps
            for _ in 0..<substeps {
                if left.moles + right.moles < nTotalTarget { left.moles += inflow * dt }
                flowStep(dt)
                balloon.substep(dt: dt, env: env, options: opts)
            }
            pL = left.equilibriumPressure(env: env, law: law, tensionScale: 1.0)
            pN = neck.equilibriumPressure(env: env, law: law, tensionScale: 1.0)
            pR = right.equilibriumPressure(env: env, law: law, tensionScale: 1.0)
            if tLeft == nil && left.area >= 0.6 * aLeft { tLeft = t }
            if tNeck == nil && neck.lambdaMean >= 2.0 { tNeck = t }
            if tRight == nil && right.area >= 0.6 * aRight { tRight = t }
            if t >= 1.0 { peakLeft = max(peakLeft, pL) }
            maxLamNeck = max(maxLamNeck, neck.lambdaMean)
        }
        let shared = Array(Set(d.leftIDs + d.rightIDs).intersection(Set(d.neckIDs))).sorted()
        return ResultB(
            timeLeftReaches60Percent: tLeft,
            timeNeckLambdaExceeds2: tNeck,
            timeRightReaches60Percent: tRight,
            sequentialInflationObserved: tLeft != nil && tRight != nil && tLeft! < tRight!,
            finalAreaLeftCm2: left.area * 1e4,
            finalAreaNeckCm2: neck.area * 1e4,
            finalAreaRightCm2: right.area * 1e4,
            finalPressureLeft: pL,
            finalPressureNeck: pN,
            finalPressureRight: pR,
            peakPressureLeftAfter1s: peakLeft,
            maxLambdaNeck: maxLamNeck,
            sharedThroatVertices: shared,
            conductance: conductance
        )
    }

    // MARK: - C 双墙挤压

    public struct ResultC: Codable, Equatable {
        public var minAreaRatio: Double
        public var maxAreaRatio: Double
        public var maxSqueezeMetric: Double
        public var finalGap: Double
        public var finalTopY: Double
        public var maxKineticEnergy: Double
        public var maxWallPenetrationMm: Double
        public var finalPressureVirial: Double
        public var finalPressureEquilibrium: Double
        public var finalPressureGasLaw: Double
        public var edgeLambdaMaxOverRun: Double
        public var edgeLambdaRangeFinal: [Double]
    }

    public static func experimentC(duration: Double = 6) -> ResultC {
        let env = GasEnvironment.standardAir
        let n = 64
        let rStd = 0.1524
        let pts = ShapeBuilders.circle(vertexCount: n, radius: rStd, center: Vector2(x: 0, y: rStd + 0.002))
        let aStd = PolygonMath.signedArea(pts)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<n), standardArea: aStd, lambdaStd: lambdaStd)
        region.moles = env.pressure * region.standardVolume / env.rt
        let balloon = SoftBalloon(positions: pts, regions: [region], law: law)
        let opts = options(beta: 0.05, gravity: true, buoyancy: true, drag: true)
        balloon.rescaleToGas(env: env, options: opts)
        let floor = HalfPlaneWall(normal: Vector2(x: 0, y: 1), offset: 0, friction: 0.6)
        let fixed = HalfPlaneWall(normal: Vector2(x: -1, y: 0), offset: -0.20, friction: 0.6)
        let wallSpeed = 0.085
        let frames = Int(duration * fps)
        var aRef: Double?
        var minRatio = Double.infinity
        var maxRatio = 0.0
        var maxSqueeze = 0.0
        var maxKE = 0.0
        var maxPen = 0.0
        var maxLamE = 0.0
        var gap = 0.0
        var topY = 0.0
        var lamRange: [Double] = [0, 0]
        for f in 0..<frames {
            let t = Double(f) / fps
            let wallX = -0.45 + wallSpeed * t
            let moving = HalfPlaneWall(normal: Vector2(x: 1, y: 0), offset: wallX, velocity: Vector2(x: wallSpeed, y: 0), friction: 0.6)
            for _ in 0..<substeps {
                balloon.substep(dt: dt, env: env, options: opts, walls: [floor, fixed, moving])
            }
            if aRef == nil && t > 1.0 { aRef = region.area }
            let xs = balloon.positions.map { $0.x }
            let ys = balloon.positions.map { $0.y }
            let width = (xs.max() ?? 0) - (xs.min() ?? 0)
            gap = 0.20 - wallX
            let squeeze = 1.0 - width / (2.0 * (region.freeArea(env: env) / Double.pi).squareRoot())
            // 与Python一致：参考面积确定前比值记为1
            let ratio = aRef.map { region.area / $0 } ?? 1.0
            minRatio = min(minRatio, ratio)
            maxRatio = max(maxRatio, ratio)
            maxSqueeze = max(maxSqueeze, max(0.0, squeeze))
            maxKE = max(maxKE, balloon.kineticEnergy())
            topY = ys.max() ?? 0
            let pen = 1000.0 * max(0.0, max(wallX - (xs.min() ?? 0), (xs.max() ?? 0) - 0.20))
            maxPen = max(maxPen, pen)
            let lams = balloon.edgeLambdas()
            lamRange = [lams.min() ?? 0, lams.max() ?? 0]
            maxLamE = max(maxLamE, lamRange[1])
        }
        return ResultC(
            minAreaRatio: minRatio,
            maxAreaRatio: maxRatio,
            maxSqueezeMetric: maxSqueeze,
            finalGap: gap,
            finalTopY: topY,
            maxKineticEnergy: maxKE,
            maxWallPenetrationMm: maxPen,
            finalPressureVirial: region.virialPressure,
            finalPressureEquilibrium: region.equilibriumPressure(env: env, law: law, tensionScale: 1.0),
            finalPressureGasLaw: region.gasLawPressure(env: env),
            edgeLambdaMaxOverRun: maxLamE,
            edgeLambdaRangeFinal: lamRange
        )
    }

    // MARK: - D 环境气压下降 / E 气量一步到位对比过渡

    static func standardRound(env: GasEnvironment, beta: Double = 0.05) -> (SoftBalloon, Region, SolverOptions) {
        let n = 64
        let rStd = 0.1524
        let pts = ShapeBuilders.circle(vertexCount: n, radius: rStd)
        let aStd = PolygonMath.signedArea(pts)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<n), standardArea: aStd, lambdaStd: lambdaStd)
        region.moles = env.pressure * region.standardVolume / env.rt
        let balloon = SoftBalloon(positions: pts, regions: [region], law: law)
        let opts = options(beta: beta, gravity: false, buoyancy: false, drag: true)
        balloon.rescaleToGas(env: env, options: opts)
        for _ in 0..<Int(fps) {
            for _ in 0..<substeps { balloon.substep(dt: dt, env: env, options: opts) }
        }
        return (balloon, region, opts)
    }

    public struct ResultD: Codable, Equatable {
        public var targetPressure: Double
        public var rampSeconds: Double
        public var finalLambdaMean: Double
        public var maxEdgeLambda: Double
        public var maxVertexSpeed: Double
        public var finalPressureVirial: Double
        public var stable: Bool
    }

    public static func experimentD() -> [ResultD] {
        let pAtm = PhysicsConstants.standardAtmosphere
        let rhoAtm = PhysicsConstants.airDensityStandard
        var out: [ResultD] = []
        for (target, ramp) in [(50e3, 1.0), (10e3, 1.0), (1e3, 1.0), (0.0, 1.0), (10e3, 0.0)] {
            var env = GasEnvironment.standardAir
            let (balloon, region, opts) = standardRound(env: env)
            let framesRamp = max(1, Int(ramp * fps))
            var maxLamE = 0.0
            var maxV = 0.0
            for f in 0..<(framesRamp + Int(fps)) {
                let frac = ramp > 0 ? min(1.0, Double(f + 1) / Double(framesRamp)) : 1.0
                env.pressure = pAtm + (target - pAtm) * frac
                env.density = rhoAtm * env.pressure / pAtm
                for _ in 0..<substeps { balloon.substep(dt: dt, env: env, options: opts) }
                maxLamE = max(maxLamE, balloon.edgeLambdas().max() ?? 0)
                maxV = max(maxV, balloon.maxSpeed())
            }
            out.append(ResultD(
                targetPressure: target,
                rampSeconds: ramp,
                finalLambdaMean: region.lambdaMean,
                maxEdgeLambda: maxLamE,
                maxVertexSpeed: maxV,
                finalPressureVirial: region.virialPressure,
                stable: maxLamE < law.lambdaMax * 1.01 && maxV < 5.0
            ))
        }
        return out
    }

    public struct ResultE: Codable, Equatable {
        public var caseName: String
        public var rampSeconds: Double
        public var maxVertexSpeed: Double
        public var maxEdgeLambda: Double
        public var maxKineticEnergy: Double
        public var areaOverTargetAfter2s: Double
        public var lambdaMeanAfter2s: Double
    }

    public static func experimentE() -> [ResultE] {
        let env = GasEnvironment.standardAir
        let puff = DerivedDefaults.moles(ambientVolume: derived.singleInflateVolume, pressure: env.pressure)
        let rStd = 0.1524
        let nStd = env.pressure * (4.0 / 3.0 * Double.pi * rStd * rStd * rStd) / env.rt
        let nMax = derived.maxMoles
        let cases: [(String, Double, Double)] = [
            ("standard_to_max", nStd, nMax),
            ("one_puff_to_standard", puff, nStd),
            ("standard_to_empty", nStd, 1e-3 * puff),
        ]
        var out: [ResultE] = []
        for (name, nFrom, nTo) in cases {
            for ramp in [0.0, 0.2, 0.5] {
                let (balloon, region, opts) = standardRound(env: env)
                region.moles = nFrom
                balloon.rescaleToGas(env: env, options: opts)
                for _ in 0..<Int(fps) {
                    for _ in 0..<substeps { balloon.substep(dt: dt, env: env, options: opts) }
                }
                let framesRamp = max(1, Int(ramp * fps))
                var maxV = 0.0
                var maxLamE = 0.0
                var maxKE = 0.0
                for f in 0..<(framesRamp + 2 * Int(fps)) {
                    let frac = ramp > 0 ? min(1.0, Double(f + 1) / Double(framesRamp)) : 1.0
                    region.moles = nFrom + (nTo - nFrom) * frac
                    for _ in 0..<substeps { balloon.substep(dt: dt, env: env, options: opts) }
                    maxV = max(maxV, balloon.maxSpeed())
                    maxLamE = max(maxLamE, balloon.edgeLambdas().max() ?? 0)
                    maxKE = max(maxKE, balloon.kineticEnergy())
                }
                let target = max(region.targetArea ?? region.area, 1e-12)
                out.append(ResultE(
                    caseName: name,
                    rampSeconds: ramp,
                    maxVertexSpeed: maxV,
                    maxEdgeLambda: maxLamE,
                    maxKineticEnergy: maxKE,
                    areaOverTargetAfter2s: region.area / target,
                    lambdaMeanAfter2s: region.lambdaMean
                ))
            }
        }
        return out
    }
}

// ===== Sources/BalloonCore/Region.swift =====

/// 区域类型：腔记账气体并有面积硬约束；喉道区不记气体、不施加面积约束，拉伸目标由相邻腔压差决定。
public enum RegionKind: String, Codable, Sendable {
    case chamber
    case throat
}

/// 气球内部的一个区域（腔或喉道区）。对应算法设计5.1与试验脚本的`Chamber`。
/// 引用语义：一只气球内的区域由`SoftBalloon`持有并逐子步更新。
/// 区域的2D面积到3D体积映射（设计第3节口径）。
public enum RegionVolumeModel: String, Codable, Sendable {
    /// 团块腔：等效球V = c'(A - A_defl)^(3/2)。
    case blob
    /// 管状区（环形扇区）：绕骨架旋转体V = (π/4)w²ℓ_arc = (π/2)(A - A_defl)²/ℓ_膜,std，深度D = π(A - A_defl)/ℓ_膜,std。
    case tube
}

public final class Region {
    public let name: String
    public let kind: RegionKind
    /// 体积映射模型（默认团块；环形扇区由资产加载设为管状）。
    public var volumeModel: RegionVolumeModel = .blob
    /// 极限气量n_max对应的拉伸比占λ_max的比例（默认0.985，与默认值推导同口径）。管状扇区膨胀不自相似：
    /// 外弧先到λ_max而面积目标仍要求更大，硬面积约束与边上限互相拉扯会发散，因此按较低比例定义。
    public var maxLambdaFraction: Double = 0.985
    /// 球皮厚度因子（需求方口径：形状复杂的气球在薄弱处或需稳定处加厚）。乘在本区域膜张力上：腔的一维平衡、
    /// 喉道的压差到λ反推、n_std与n_max的自洽定义都按加厚后的张力算。默认1.0（乘1.0逐位不变，参考试验不受影响）。
    public var thicknessScale: Double = 1.0
    /// 为true时由GasNetwork构造时按厚度反推λ_std：气嘴在所连腔的标准压差下的平衡拉伸比就是它的λ_std
    /// （资产画出的气嘴几何即标准形态；未充气 = 标准/λ_std；极限时按同一厚度只鼓起一点）。原先固定λ_std = 1.15再反推厚度
    /// 会得到0.3倍的薄气嘴，极限气压37 kPa下反推λ落到高分支，气嘴鼓成比主体颈部还宽的六边形（round极限预览未过审）。
    public var derivesLambdaStdFromThickness: Bool = false
    /// 喉道区逐边厚度因子（膜边起点编号 → 相对本区域厚度的倍数，缺省1）：气嘴只在结口端逐级增厚（决策55），
    /// 该边的目标λ按压差dp/f反推、刚度乘f。空字典时求解路径与原来逐位相同。
    public var edgeThicknessFactors: [Int: Double] = [:]
    /// 喉道区λ(dp)的上限（默认无穷，`min(x, .infinity) = x`逐位不变）。气嘴取λ_std×1.5：T(λ)·k0/λ在λ≈1.5到2有局部峰，
    /// 极限气压高于峰值时按物理会跳到高分支（真实气球颈部「鼓出第二个泡」），随结口装饰尺寸不同时有时无（heart出现、round没有），
    /// 视觉上不可接受，按需求方口径「气嘴膨胀比例与主体接近」直接限幅。
    public var lambdaCap: Double = .infinity
    /// 气嘴λ上限相对λ_std的倍数（`GasNetwork`构造时据此设`lambdaCap`；nil表示不设上限）。
    public var lambdaCapRatio: Double?
    /// 压差到λ求根的分支锚点（通常取λ_std）：nil时取上升分支第一个根（原行为）。见`lambda(atPressure:)`。
    public var branchLambda: Double?
    /// 为true时由`GasNetwork`构造按腔的标准压差反推本区域厚度（决策74）。只对资产喉道开启；
    /// 参考试验与程序化几何的喉道保持原厚度，否则试验B的哑铃细颈行为会变（本机复现）。
    public var derivesThicknessFromChamberPressure: Bool = false
    /// 每子步由`projectGasArea`刷新：加厚边的目标λ相对区域目标λ的比例。
    var tipLambdaScale: [Int: Double] = [:]
    /// 组成该区域多边形的外环顶点序列（腔：一段连续顶点，闭合弦自动连成；喉道区：两段膜边加两条弦）。
    public let vertexIDs: [Int]
    /// 属于本区域的膜边（以起点顶点编号表示），在`SoftBalloon`初始化时填充。
    public internal(set) var edgeIDs: [Int] = []
    /// 形状匹配簇：腔 = 自身顶点 + 相邻喉道区全部顶点；喉道区 = 自身。
    public var clusterIDs: [Int]
    /// 未充气形态面积，m²。
    public internal(set) var deflatedArea: Double
    /// 标准形态面积，m²。
    public let standardArea: Double
    /// 标准状态等效体积，m³。
    public let standardVolume: Double
    /// 体积映射系数c'：V = c'(A - A_defl)^(3/2)。
    public internal(set) var volumeCoefficient: Double
    /// 预拉伸比λ_std（该区域标准形态相对未充气形态）。
    public internal(set) var lambdaStd: Double

    // ---- 运行时状态 ----
    /// 气体总摩尔数（喉道区恒为0）。物种向量由`GasNetwork`记账并同步到这里。
    public var moles: Double
    /// 内容气体的混合摩尔质量，kg/mol（默认空气；由`GasNetwork`更新）。
    public var meanMolarMass: Double = PhysicsConstants.molarMassAir
    /// 腔内液体体积V_liq，m³（Q8：液态水按等体积记账；喉道区恒为0）。
    public var liquidVolume: Double = 0
    public internal(set) var area: Double
    public internal(set) var perimeter: Double = 0
    /// 未拉伸膜周长ℓ0 = Σ L0_e。
    public internal(set) var perimeter0: Double = 0
    /// 腔平均拉伸比λ = ℓ/ℓ0。
    public internal(set) var lambdaMean: Double = 1
    /// 均匀张力virial压差读数，Pa。
    public internal(set) var virialPressure: Double = 0
    /// 喉道区承受的施加压差（相邻腔平衡压差的平均），Pa。
    public var imposedPressure: Double = 0
    /// 本子步的目标面积（腔：A_eq；喉道区：A_defl·λ_eq²）。
    public internal(set) var targetArea: Double?
    /// 刚体模式（柔软程度0）冻结的面积；非nil时A_eq恒等于它（Q4）。
    public var frozenArea: Double?
    /// 形状匹配刚度倍率（默认1）。气嘴区等小而硬的结口部位可调高，使其不被接触与相邻腔的约束揉皱。
    public var shapeMatchingStiffnessScale: Double = 1.0
    /// 喉道区目标面积单子步最大变化倍率（默认无限大，即目标随施加压差瞬时跳变，与Python参考一致）。
    /// 世界对气嘴区设1.05：越过压力峰值时目标面积一步跳12倍会让气嘴顶点达到约5 m/s，限幅后约0.2 s内完成「脖子鼓起」。
    public var targetGrowthLimitPerSubstep: Double = .infinity

    public var isThroat: Bool { kind == .throat }

    /// 内容气体质量，kg。
    public var gasMass: Double { moles * meanMolarMass }
    /// 内容液体质量，kg。
    public var liquidMass: Double { liquidVolume * PhysicsConstants.waterDensity }

    public init(name: String, kind: RegionKind, vertexIDs: [Int], deflatedArea: Double, standardArea: Double,
                lambdaStd: Double, moles: Double = 0) {
        self.name = name
        self.kind = kind
        self.vertexIDs = vertexIDs
        self.clusterIDs = vertexIDs
        self.deflatedArea = deflatedArea
        self.standardArea = standardArea
        self.standardVolume = PhysicsConstants.areaToVolumeCoefficient * pow(standardArea, 1.5)
        self.volumeCoefficient = self.standardVolume / pow(standardArea - deflatedArea, 1.5)
        self.lambdaStd = lambdaStd
        self.moles = moles
        self.area = standardArea
    }

    /// 改预拉伸比（A_defl与体积系数随之重算；`SoftBalloon.resetLambdaStd`负责同步膜边L0）。
    func resetLambdaStd(_ lambda: Double) {
        lambdaStd = lambda
        deflatedArea = standardArea / (lambda * lambda)
        volumeCoefficient = standardVolume / pow(standardArea - deflatedArea, 1.5)
    }

    /// 在压差dp下、标准形态膜长为ℓ_std时的平衡拉伸比：T(λ)·k_t = dp·A_std/ℓ_std（与未充气几何无关，二分求解）。
    public func lambdaAtStandardPressure(_ dp: Double, membraneLengthStd: Double, law: LatexLaw) -> Double {
        guard dp > 0, membraneLengthStd > 0, thicknessScale > 0 else { return 1.0 }
        let target = dp * standardArea / (membraneLengthStd * thicknessScale)
        var lo = 1.0, hi = law.lambdaMax * 0.98
        if law.tension(hi) <= target { return hi }
        for _ in 0..<48 {
            let mid = 0.5 * (lo + hi)
            if law.tension(mid) < target { lo = mid } else { hi = mid }
        }
        return 0.5 * (lo + hi)
    }

    /// 由标准面积与预拉伸比构造（A_defl = A_std/λ_std²）。
    public convenience init(name: String, kind: RegionKind, vertexIDs: [Int], standardArea: Double, lambdaStd: Double) {
        self.init(name: name, kind: kind, vertexIDs: vertexIDs, deflatedArea: standardArea / (lambdaStd * lambdaStd),
                  standardArea: standardArea, lambdaStd: lambdaStd)
    }

    // ---- 体积与深度 ----

    /// 标准形态的膜长ℓ_膜,std = ℓ0·λ_std（管状映射用）。
    var standardMembraneLength: Double { max(perimeter0 * lambdaStd, 1e-9) }

    /// 等效体积V(A)，m³（含液体）。
    public func volume(area a: Double? = nil) -> Double {
        let a = a ?? area
        switch volumeModel {
        case .blob:
            return volumeCoefficient * pow(max(a - deflatedArea, 0.0), 1.5)
        case .tube:
            let d = max(a - deflatedArea, 0.0)
            return Double.pi / 2.0 * d * d / standardMembraneLength
        }
    }

    /// 由体积反求面积（体积映射的逆）。
    func area(forVolume v: Double) -> Double {
        switch volumeModel {
        case .blob: return deflatedArea + pow(max(v, 0) / volumeCoefficient, 2.0 / 3.0)
        case .tube: return deflatedArea + (max(v, 0) * 2.0 * standardMembraneLength / Double.pi).squareRoot()
        }
    }

    /// 气体占据的体积V(A) - V_liq，m³。
    public func gasVolume(area a: Double? = nil) -> Double {
        volume(area: a) - liquidVolume
    }

    /// 液体单独占满时的面积：V(A) = V_liq。无液体时等于A_defl。
    public var liquidOnlyArea: Double {
        if liquidVolume <= 0 { return deflatedArea }
        return area(forVolume: liquidVolume)
    }

    /// 极限面积A_max（λ = λ_max时当前形状自相似缩放的面积）。
    public func maxArea(law: LatexLaw, perimeterNow: Double, areaNow: Double) -> Double {
        area(atLambda: law.lambdaMax, perimeterNow: perimeterNow, areaNow: areaNow)
    }

    /// 有效深度D = dV/dA，m。团块腔用等效球；喉道区用绕骨架旋转体口径D = πA/ℓ_膜。
    public func depth(area a: Double? = nil) -> Double {
        let a = a ?? area
        if isThroat && perimeter > 0 {
            let d = Double.pi * max(a, 1e-9) / perimeter
            let floor = 0.1 * Double.pi * standardArea / max(perimeter0 * lambdaStd, 1e-9)
            return max(d, floor)
        }
        if volumeModel == .tube {
            let d = Double.pi * max(a - deflatedArea, 0.0) / standardMembraneLength
            let floor = 0.1 * Double.pi * (standardArea - deflatedArea) / standardMembraneLength
            return max(d, floor)
        }
        let d = 1.5 * volumeCoefficient * max(a - deflatedArea, 0.0).squareRoot()
        let floor = 0.1 * 1.5 * volumeCoefficient * (standardArea - deflatedArea).squareRoot()
        return max(d, floor)
    }

    /// 平均深度D̄ = V/A，m（液面求解与静压用，算法设计5.2）。
    public func meanDepth(area a: Double? = nil) -> Double {
        let a = a ?? area
        let v = volume(area: a)
        if a <= 1e-12 || v <= 1e-15 { return depth(area: a) }
        return v / a
    }

    /// 气体在环境压强下自由占据的面积；p_env→0时为无限大。
    public func freeArea(env: GasEnvironment) -> Double {
        if env.pressure <= 0 { return moles > 0 ? Double.infinity : liquidOnlyArea }
        let vFree = moles * env.rt / env.pressure + liquidVolume
        return area(forVolume: vFree)
    }

    /// 当前形状自相似缩放到腔平均拉伸比λ时的面积。
    public func area(atLambda lambda: Double, perimeterNow: Double, areaNow: Double) -> Double {
        if perimeterNow <= 0 || perimeter0 <= 0 { return areaNow }
        let r = lambda * perimeter0 / perimeterNow
        return areaNow * r * r
    }

    /// 一维平衡解：气体压差 = 膜张力压差（均匀张力virial Δp = T(λ)·ℓ/A）。见算法设计5.3。
    /// 刚体模式返回冻结面积；零张力模式（tensionScale ≤ 0）返回min(A_free, A_max)（Q3、Q4）。
    public func equilibriumArea(perimeterNow: Double, areaNow: Double, env: GasEnvironment, law: LatexLaw,
                                tensionScale: Double) -> Double {
        if let frozen = frozenArea { return frozen }
        let aLiquid = liquidOnlyArea
        if perimeter0 <= 0 { return max(deflatedArea, aLiquid) }
        // 管状区（环形扇区）按未充气参考几何均匀缩放求解，不用当前多边形自相似（决策67）：
        // 扇区是细长区域、面积由与相邻扇区共享的弦角点决定，形状一旦变形，perimeter/area之比失真会把λ推高、
        // A_eq随之下降，下一子步形状更差，形成塌缩正反馈（donut出生后40帧内塌到A_defl，本机实测）。
        // 与喉道区`lambda(atPressure:)`的理由相同（见设计5.3与Python参考注释）。团块腔保持原路径，参考试验逐位不变。
        let useReference = volumeModel == .tube
        let aMax = useReference ? deflatedArea * law.lambdaMax * law.lambdaMax
                                : area(atLambda: law.lambdaMax, perimeterNow: perimeterNow, areaNow: areaNow)
        if tensionScale <= 0 {
            return max(min(freeArea(env: env), aMax * 0.998), aLiquid)
        }
        if moles <= 0 { return max(deflatedArea, aLiquid) }
        let nRT = moles * env.rt
        let p0 = perimeter0
        let vLiq = liquidVolume
        func f(_ a: Double) -> Double {
            let v = volume(area: a) - vLiq
            if v <= 1e-12 { return Double.infinity }
            let pGas = nRT / v - env.pressure
            let lam = useReference ? (a / max(deflatedArea, 1e-12)).squareRoot() : perimeterNow * (a / areaNow).squareRoot() / p0
            let per = useReference ? p0 * lam : perimeterNow * (a / areaNow).squareRoot()
            let dpMem = lam > 1.0 ? law.tension(lam) * tensionScale * thicknessScale * per / a : 0.0
            return pGas - dpMem
        }
        var lo = max(deflatedArea, aLiquid) * (1.0 + 1e-6)
        var hi = min(freeArea(env: env) * 1.05, aMax * 1.02) + 1e-9
        // 注意：极端揉皱时hi可能小于lo；此时下面的二分从上方收敛到lo，与Python参考逐位一致，不要加提前返回
        if f(hi) > 0 { return hi }
        for _ in 0..<40 {
            let mid = 0.5 * (lo + hi)
            if f(mid) > 0 { lo = mid } else { hi = mid }
        }
        return 0.5 * (lo + hi)
    }

    /// 喉道区：给定施加压差，用未充气参考几何均匀缩放求膜拉伸比（上升分支第一个根，超过峰值取高分支）。
    public func lambda(atPressure dp: Double, law: LatexLaw, tensionScale: Double, applyCap: Bool = true) -> Double {
        let lambdaCap = applyCap ? self.lambdaCap : .infinity
        if perimeter0 <= 0 || dp <= 0 { return 1.0 }
        if tensionScale <= 0 { return law.lambdaMax * 0.98 }
        let k0 = perimeter0 / deflatedArea
        func dpMem(_ lam: Double) -> Double {
            lam > 1.0 ? law.tension(lam) * tensionScale * thicknessScale * k0 / lam : 0.0
        }
        // 分支跟随（决策75）：dp_mem(λ) = T(λ)·k_t·k0/λ先升后降再升，同一压差可能有两个根。
        // 默认取上升分支第一个根（气嘴、参考试验的细颈都应如此）。资产里被拉伸的附肢（耳、脚、腔间细颈）
        // 在标准状态本来就处在高分支：bunny耳朵的λ_std = 4.35，而标准腔压下第一个根只有1.35，
        // 目标面积只剩A_std的10%，耳朵出生时就瘪着（本机实测）。`branchLambda`给出锚点后改为从锚点出发找最近的根。
        if let anchor = branchLambda, anchor > 1.0 {
            let hiLimit = law.lambdaMax * 0.98
            let a = min(max(anchor, 1.0 + 1e-6), hiLimit)
            let steps = 64
            if dpMem(a) < dp {
                var prevL = a, prevV = dpMem(a) - dp
                for k in 1...steps {
                    let lam = a + (hiLimit - a) * Double(k) / Double(steps)
                    let v = dpMem(lam) - dp
                    if prevV < 0 && v >= 0 {
                        var lo = prevL, hi = lam
                        for _ in 0..<30 {
                            let mid = 0.5 * (lo + hi)
                            if dpMem(mid) - dp < 0 { lo = mid } else { hi = mid }
                        }
                        return min(0.5 * (lo + hi), lambdaCap)
                    }
                    prevL = lam; prevV = v
                }
                return min(hiLimit, lambdaCap)
            } else {
                var prevL = a, prevV = dpMem(a) - dp
                for k in 1...steps {
                    let lam = a + (1.0 - a) * Double(k) / Double(steps)
                    let v = dpMem(lam) - dp
                    if prevV > 0 && v <= 0 {
                        var lo = lam, hi = prevL
                        for _ in 0..<30 {
                            let mid = 0.5 * (lo + hi)
                            if dpMem(mid) - dp < 0 { lo = mid } else { hi = mid }
                        }
                        return min(0.5 * (lo + hi), lambdaCap)
                    }
                    prevL = lam; prevV = v
                }
                return min(1.0, lambdaCap)
            }
        }
        var lo = 1.0 + 1e-6
        var hi = law.lambdaMax * 0.98
        if dpMem(hi) < dp { return min(hi, lambdaCap) }
        let steps = 64
        var prevL = lo
        var prevV = dpMem(lo) - dp
        // 施加压差小于λ = 1 + 1e-6处的膜张力压差：根在[1, lo]内，取λ≈1。否则扫描永远找不到「由负变正」而错取高分支λ_max·0.98
        // （气嘴所连腔首次读数接近0 Pa时气嘴目标面积瞬间变成极限值，顶点被甩出2 cm以上；环形资产实测复现）。
        if prevV >= 0 { return lo }
        var found = false
        for k in 1...steps {
            let lam = lo + (hi - lo) * Double(k) / Double(steps)
            let v = dpMem(lam) - dp
            if prevV < 0 && v >= 0 {
                lo = prevL
                hi = lam
                found = true
                break
            }
            prevL = lam
            prevV = v
        }
        if !found { return min(hi, lambdaCap) }
        for _ in 0..<30 {
            let mid = 0.5 * (lo + hi)
            if dpMem(mid) - dp < 0 { lo = mid } else { hi = mid }
        }
        return min(0.5 * (lo + hi), lambdaCap)
    }

    /// 喉道区目标面积A_defl·λ_eq²。
    public func area(atPressure dp: Double, law: LatexLaw, tensionScale: Double) -> Double {
        let lam = lambda(atPressure: dp, law: law, tensionScale: tensionScale)
        return deflatedArea * lam * lam
    }

    /// 用当前实际面积代入气体定律的压差（只作诊断，约束残差会被放大）。
    public func gasLawPressure(env: GasEnvironment) -> Double {
        let v = max(volume() - liquidVolume, 1e-9)
        return moles * env.rt / v - env.pressure
    }

    /// 平衡压差：n·R·T/(V(A_eq) - V_liq) - p_env，A_eq由当前形状求得；喉道区返回施加压差。唯一对外读数。
    public func equilibriumPressure(env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        if isThroat { return imposedPressure }
        return equilibriumPressure(moles: moles, env: env, law: law, tensionScale: tensionScale)
    }

    /// 假设气量为n时（形状不变）的平衡压差，用于流动的线性化。无气体时为0。
    public func equilibriumPressure(moles n: Double, env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        if n <= 0 { return 0 }
        let saved = moles
        moles = n
        let aEq = equilibriumArea(perimeterNow: max(perimeter, 1e-9), areaNow: max(area, 1e-9), env: env, law: law,
                                  tensionScale: tensionScale)
        moles = saved
        let v = max(volume(area: aEq) - liquidVolume, 1e-12)
        return n * env.rt / v - env.pressure
    }

    /// 使本腔在给定拉伸比λ（当前形状自相似）下自身平衡所需的气量：n = (p_env + T(λ)·ℓ/A)·V(A)/RT，
    /// A = A_defl·λ²、ℓ = ℓ0·λ。对圆形腔退化为球形气球公式；对任意形状与体积映射都使A_eq(n)恰等于该形态面积。
    public func molesForEquilibrium(atLambda lambda: Double, env: GasEnvironment, law: LatexLaw) -> Double {
        let a = deflatedArea * lambda * lambda
        let v = volume(area: a)
        return (env.pressure + membranePressure(atLambda: lambda, law: law)) * v / env.rt
    }

    /// 未充气参考几何自相似缩放到λ时的膜张力压差T(λ)·k_t·ℓ0·λ/(A_defl·λ²)。
    public func membranePressure(atLambda lambda: Double, law: LatexLaw) -> Double {
        if lambda <= 1 || deflatedArea <= 0 { return 0 }
        let a = deflatedArea * lambda * lambda
        let l = perimeter0 * lambda
        return law.tension(lambda) * thicknessScale * l / a
    }

    /// 形态参数s_key∈[-1,1]：-1未充气、0标准、1极限，按目标面积在A_defl、A_std、A_max间分段线性反查（P1无面积表时的近似）。
    public func shapeParameter(law: LatexLaw) -> Double {
        let aT = targetArea ?? area
        let aMax = deflatedArea * law.lambdaMax * law.lambdaMax
        if aT <= standardArea {
            let span = max(standardArea - deflatedArea, 1e-12)
            return max(-1.0, (aT - deflatedArea) / span - 1.0)
        }
        let span = max(aMax - standardArea, 1e-12)
        return min(1.0, (aT - standardArea) / span)
    }
}

// ===== Sources/BalloonCore/RetreatStateMachine.swift =====

/// 单只气球的窗口接触观测（每帧汇总）。
public struct WindowContactObservation: Equatable, Sendable {
    public var normal: Vector2
    /// 窗口编号；边界墙接触为nil。
    public var windowID: Int?

    public init(normal: Vector2, windowID: Int?) {
        self.normal = normal
        self.windowID = windowID
    }
}

/// 退避状态机（算法设计5.7，沿用Spike A四态机与0.16 s门限，Q12）。
/// 触发：存在方向相反的两个接触（至少一个来自窗口）且挤压量q = 1 - w_n/w_n,free ≥ q_th持续0.16 s。
/// 退避后致压窗口全部离开安全区（AABB外扩18世界毫米）才返回。
public struct RetreatStateMachine: Equatable, Sendable {
    public static let retreatDelay: Double = 0.16
    public static let safetyMargin: Double = 0.018

    public private(set) var compressionDuration: Double = 0
    public private(set) var compressionBlockerIDs: Set<Int> = []
    /// 退避中时记录致压窗口。
    public private(set) var blockerIDs: Set<Int> = []
    public private(set) var isRetreated: Bool = false
    /// 最近一次计算的挤压量（诊断）。
    public private(set) var lastSqueeze: Double = 0
    /// 因「可用面积装不下」而退避（需求方2026-09-16）：这种退避与具体某个窗口无关，
    /// 因此返回条件不是「致压窗口离开安全区」而是「拥挤解除」。
    public private(set) var isCrowded: Bool = false
    /// 因「被窗口盖住大半」而退避：返回条件是遮盖比例降下来。
    /// 不能沿用「致压窗口离开安全区」那一套：退避之后气球不再与窗口碰撞、也就不会被推出去，
    /// 窗口不动的话它会永远留在窗口里，于是永远回不来（需求方2026-09-16反馈的「窗口挤压失效」）。
    public private(set) var isCovered: Bool = false
    /// 退避后的限速剩余时间，s。
    public private(set) var speedLimitRemaining: Double = 0

    public init() {}

    /// 普通层每帧观测。返回true表示应当退避（调用方抽签决定前后层）。
    public mutating func observe(contacts: [WindowContactObservation], balloon: SoftBalloon, dt: Double,
                                 squeezeThreshold: Double) -> Bool {
        if isRetreated { return false }
        if squeezeThreshold.isInfinite || contacts.isEmpty {
            decay(dt)
            return false
        }
        var opposedNormal: Vector2? = nil
        outer: for (i, a) in contacts.enumerated() where a.windowID != nil {
            for (j, b) in contacts.enumerated() where j != i {
                if a.normal.dot(b.normal) < -0.55 {
                    opposedNormal = a.normal
                    break outer
                }
            }
        }
        guard let n = opposedNormal else {
            decay(dt)
            return false
        }
        let width = balloon.projectedWidth(along: n)
        let free = balloon.goalWidth(along: n)
        let q = free > 0 ? 1.0 - width / free : 0.0
        lastSqueeze = q
        if q >= squeezeThreshold {
            compressionDuration += dt
            for c in contacts { if let id = c.windowID { compressionBlockerIDs.insert(id) } }
        } else {
            decay(dt)
        }
        if compressionDuration >= RetreatStateMachine.retreatDelay && !compressionBlockerIDs.isEmpty {
            blockerIDs = compressionBlockerIDs
            isRetreated = true
            compressionDuration = 0
            compressionBlockerIDs.removeAll()
            return true
        }
        return false
    }

    private mutating func decay(_ dt: Double) {
        compressionDuration = max(0, compressionDuration - dt * 2)
        if compressionDuration == 0 { compressionBlockerIDs.removeAll() }
    }

    /// 退避中每帧观测。返回true表示应当返回普通层。
    public mutating func observeRetreated(windows: [WindowObstacle], boundingBox: BoardRect) -> Bool {
        if !isRetreated || isCrowded || isCovered { return false }
        let zone = boundingBox.expanded(by: RetreatStateMachine.safetyMargin)
        var stillBlocked = false
        for w in windows where blockerIDs.contains(w.id) {
            if rectsIntersect(w.frame, zone) {
                stillBlocked = true
                break
            }
        }
        if !stillBlocked {
            isRetreated = false
            blockerIDs.removeAll()
            return true
        }
        return false
    }

    /// 因拥挤而立刻退避（不等0.16 s门限）。`blockers`为当前压着它的窗口，可为空。
    public mutating func forceRetreat(blockers: Set<Int>, crowded: Bool, covered: Bool = false,
                                      speedLimitSeconds: Double) {
        isRetreated = true
        isCrowded = crowded
        isCovered = covered
        blockerIDs = blockers
        compressionDuration = 0
        compressionBlockerIDs.removeAll()
        speedLimitRemaining = speedLimitSeconds
    }

    /// 退避后的限速倒计时。
    public mutating func tickSpeedLimit(_ dt: Double) {
        if speedLimitRemaining > 0 { speedLimitRemaining = Swift.max(0, speedLimitRemaining - dt) }
    }

    /// 拥挤退避的返回判定：拥挤解除才回去（需求方2026-09-16「在窗口面积回到合理状态前，不回到原层」）。
    public mutating func observeCrowdRelease(stillCrowded: Bool) -> Bool {
        guard isRetreated, isCrowded else { return false }
        if stillCrowded { return false }
        isRetreated = false
        isCrowded = false
        isCovered = false
        blockerIDs.removeAll()
        return true
    }

    /// 遮盖退避的返回判定：遮盖比例降到`阈值 - 回滞`以下才回去。
    public mutating func observeCoverageRelease(coverage: Double, threshold: Double, hysteresis: Double) -> Bool {
        guard isRetreated, isCovered, !isCrowded else { return false }
        if coverage >= Swift.max(threshold - hysteresis, 0) { return false }
        isRetreated = false
        isCovered = false
        blockerIDs.removeAll()
        return true
    }

    /// 外部强制复位（贴住解除、移除等）。
    public mutating func reset() {
        self = RetreatStateMachine()
    }

    private func rectsIntersect(_ a: BoardRect, _ b: BoardRect) -> Bool {
        a.minX <= b.maxX && b.minX <= a.maxX && a.minY <= b.maxY && b.minY <= a.maxY
    }
}

// ===== Sources/BalloonCore/ShapeBuilders.swift =====

/// 程序化生成的测试与原型形状（P1用；正式形状来自资产管线）。
public enum ShapeBuilders {
    /// 逆时针圆形顶点环。
    public static func circle(vertexCount n: Int, radius r: Double, center: Vector2 = .zero) -> [Vector2] {
        (0..<n).map { k in
            let ang = 2.0 * Double.pi * Double(k) / Double(n)
            return Vector2(x: center.x + r * cos(ang), y: center.y + r * sin(ang))
        }
    }

    /// 哑铃形几何：两圆加直颈，颈部每侧细分。与试验脚本`make_dumbbell`逐步对应。
    public struct Dumbbell {
        public var points: [Vector2]
        public var leftIDs: [Int]
        public var neckIDs: [Int]
        public var rightIDs: [Int]
    }

    public static func dumbbell(verticesPerLobe m: Int, radius r: Double, neckHalfWidth: Double, gap: Double,
                                neckSubdivisions subdiv: Int = 4) -> Dumbbell {
        let theta0 = asin(neckHalfWidth / r)
        let cxR = gap / 2.0 + r
        let cxL = -gap / 2.0 - r
        var pts: [Vector2] = []
        var rightIDs: [Int] = []
        for k in 0...m {
            let ang = (Double.pi - theta0) - Double(k) * (2.0 * Double.pi - 2.0 * theta0) / Double(m)
            rightIDs.append(pts.count)
            pts.append(Vector2(x: cxR + r * cos(ang), y: r * sin(ang)))
        }
        let xR = pts[rightIDs[rightIDs.count - 1]].x
        let xL = -xR
        let yBot = pts[rightIDs[rightIDs.count - 1]].y
        var bottomMid: [Int] = []
        for k in 1..<subdiv {
            bottomMid.append(pts.count)
            pts.append(Vector2(x: xR + (xL - xR) * Double(k) / Double(subdiv), y: yBot))
        }
        var leftIDs: [Int] = []
        for k in 0...m {
            let ang = -theta0 - Double(k) * (2.0 * Double.pi - 2.0 * theta0) / Double(m)
            leftIDs.append(pts.count)
            pts.append(Vector2(x: cxL + r * cos(ang), y: r * sin(ang)))
        }
        let yTop = pts[leftIDs[leftIDs.count - 1]].y
        var topMid: [Int] = []
        for k in 1..<subdiv {
            topMid.append(pts.count)
            pts.append(Vector2(x: xL + (xR - xL) * Double(k) / Double(subdiv), y: yTop))
        }
        let n = pts.count
        if PolygonMath.signedArea(pts) < 0 {
            pts.reverse()
            func remap(_ ids: [Int]) -> [Int] { ids.map { n - 1 - $0 }.reversed() }
            rightIDs = remap(rightIDs)
            leftIDs = remap(leftIDs)
            bottomMid = remap(bottomMid)
            topMid = remap(topMid)
        }
        func ringRun(_ set: [Int]) -> [Int] {
            let s = Set(set)
            guard let start = set.first(where: { !s.contains(positiveModulo($0 - 1, n)) }) else { return set }
            var run = [start]
            while s.contains((run[run.count - 1] + 1) % n) && run.count < s.count {
                run.append((run[run.count - 1] + 1) % n)
            }
            return run
        }
        func sideWithCorners(_ mid: [Int]) -> [Int] {
            let run = ringRun(mid)
            return [positiveModulo(run[0] - 1, n)] + run + [(run[run.count - 1] + 1) % n]
        }
        let neckIDs = sideWithCorners(bottomMid) + sideWithCorners(topMid)
        return Dumbbell(points: pts, leftIDs: leftIDs, neckIDs: neckIDs, rightIDs: rightIDs)
    }

    /// 去重保序合并（形状匹配簇：腔顶点 + 相邻喉道区顶点）。
    public static func mergedCluster(_ a: [Int], _ b: [Int]) -> [Int] {
        var seen = Set<Int>()
        var out: [Int] = []
        for v in a + b where !seen.contains(v) {
            seen.insert(v)
            out.append(v)
        }
        return out
    }
}

public extension ShapeBuilders {
    /// 带气嘴的圆形气球几何（P1程序化形状；正式形状来自资产管线）。
    struct RoundWithNozzle {
        public var points: [Vector2]
        /// 主腔顶点（含两个与气嘴共享的角点），闭合弦为气嘴根部。
        public var bodyIDs: [Int]
        /// 气嘴区顶点：[角点L, 结L, 唇L, 唇R, 结R, 角点R]，逆时针。
        public var nozzleIDs: [Int]
        public var knotA: Int
        public var knotB: Int
        public var lipA: Int
        public var lipB: Int
    }

    /// 生成主体圆 + 底部气嘴。`bodyVertexCount`为主体顶点数（含两个角点），气嘴区6顶点（Q15）。
    /// 气嘴根部宽`neckWidth`，结处宽`knotWidth`（在`neckLength`的55%处），唇宽`lipWidth`（Q26默认8 mm）。
    static func roundWithNozzle(bodyVertexCount n: Int, radius r: Double, center: Vector2 = .zero,
                                neckWidth: Double = 0.016, knotWidth: Double = 0.012, lipWidth: Double = 0.008,
                                neckLength: Double = 0.03) -> RoundWithNozzle {
        precondition(n >= 8, "body needs at least 8 vertices")
        let delta = asin(min(neckWidth / 2.0 / r, 0.5))
        let start = -Double.pi / 2.0 + delta
        let sweep = 2.0 * Double.pi - 2.0 * delta
        var pts: [Vector2] = []
        var bodyIDs: [Int] = []
        for k in 0..<n {
            let ang = start + sweep * Double(k) / Double(n - 1)
            bodyIDs.append(pts.count)
            pts.append(Vector2(x: center.x + r * cos(ang), y: center.y + r * sin(ang)))
        }
        let cornerR = bodyIDs[0]
        let cornerL = bodyIDs[n - 1]
        let yCorner = pts[cornerL].y
        let yKnot = yCorner - 0.55 * neckLength
        let yLip = yCorner - neckLength
        let knotL = pts.count
        pts.append(Vector2(x: center.x - knotWidth / 2.0, y: yKnot))
        let lipL = pts.count
        pts.append(Vector2(x: center.x - lipWidth / 2.0, y: yLip))
        let lipR = pts.count
        pts.append(Vector2(x: center.x + lipWidth / 2.0, y: yLip))
        let knotR = pts.count
        pts.append(Vector2(x: center.x + knotWidth / 2.0, y: yKnot))
        let nozzleIDs = [cornerL, knotL, lipL, lipR, knotR, cornerR]
        return RoundWithNozzle(points: pts, bodyIDs: bodyIDs, nozzleIDs: nozzleIDs,
                               knotA: knotL, knotB: knotR, lipA: lipL, lipB: lipR)
    }
}

// ===== Sources/BalloonCore/SoftBalloon.swift =====

/// 气嘴描述：气嘴区（按喉道区处理）、所连腔、结顶点对与唇顶点对（Q15）。
public struct NozzleDescriptor: Equatable, Sendable {
    /// 气嘴区在`regions`中的下标。
    public var regionIndex: Int
    /// 气嘴所连腔在`regions`中的下标。
    public var chamberIndex: Int
    public var knotA: Int
    public var knotB: Int
    public var lipA: Int
    public var lipB: Int
    /// 颈根过渡带长度（米，沿外环从气嘴角点向主体两侧量）：带内主体膜边的λ_std从气嘴的λ_std平滑过渡到主体的λ_std（决策61）。0表示不设。
    public var transitionLength: Double = 0

    public init(regionIndex: Int, chamberIndex: Int, knotA: Int, knotB: Int, lipA: Int, lipB: Int) {
        self.regionIndex = regionIndex
        self.chamberIndex = chamberIndex
        self.knotA = knotA
        self.knotB = knotB
        self.lipA = lipA
        self.lipB = lipB
    }
}

/// 三帧关键形态与逐区域面积表（设计5.5）：形状匹配目标按区域目标面积在面积表上反查s_key，再对关键形态分段线性插值。
public struct KeyframeSet: Equatable, Sendable {
    public var deflated: [Vector2]
    public var standard: [Vector2]
    public var max: [Vector2]
    /// 与`SoftBalloon.regions`同序的65点面积表（空数组表示该区域退回按√(A_target/A_rest)缩放）。
    public var areaTables: [[Double]]

    public init(deflated: [Vector2], standard: [Vector2], max: [Vector2], areaTables: [[Double]]) {
        self.deflated = deflated
        self.standard = standard
        self.max = max
        self.areaTables = areaTables
    }

    /// 由目标面积反查s_key（分段线性，截到[-1,1]）。
    public static func shapeParameter(table: [Double], area a: Double) -> Double {
        let n = table.count
        if n < 2 { return 0 }
        if a <= table[0] { return -1 }
        if a >= table[n - 1] { return 1 }
        var lo = 0, hi = n - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if table[mid] <= a { lo = mid } else { hi = mid }
        }
        let f = (a - table[lo]) / Swift.max(table[hi] - table[lo], 1e-18)
        let sLo = -1.0 + 2.0 * Double(lo) / Double(n - 1)
        let sHi = -1.0 + 2.0 * Double(hi) / Double(n - 1)
        return sLo + (sHi - sLo) * f
    }

    /// 顶点i在形态参数s处的位置。
    @inline(__always)
    public func position(_ i: Int, s: Double) -> Vector2 {
        if s <= 0 {
            let t = s + 1.0
            return deflated[i] + (standard[i] - deflated[i]) * t
        }
        return standard[i] + (max[i] - standard[i]) * s
    }
}

/// 一只软体气球：顶点环 + 区域（腔与喉道区）+ XPBD子步求解。
///
/// 对应算法设计5.1、5.3、5.4、5.5与试验脚本`xpbd_ring_experiment.py`v5的`Balloon`类。
/// 约束顺序固定：接触 → 腔面积（零柔度，目标A_eq）→ 逐边均匀化到λ_eq与上限 → 分簇形状匹配（质量加权、去动量）→ 附着。
/// 子步拆成`beginSubstep`（预测与积分）、接触投影（由调用方在两段之间完成）、`projectInternalConstraints`、
/// 附着（调用方）、`endSubstep`（速度回算）；`substep`是单气球场景的便捷封装，参考试验用它。
/// 单位SI；只在物理线程上使用。
public final class SoftBalloon {
    public let law: LatexLaw
    public let vertexCount: Int
    /// 当前位置，m。
    public private(set) var positions: [Vector2]
    /// 速度，m/s。
    public private(set) var velocities: [Vector2]
    /// 子步开始时的位置（速度回算用）。
    public private(set) var previousPositions: [Vector2]
    /// 形状匹配参考形状（标准形态）。
    public let restPositions: [Vector2]
    /// 各区域在参考形状下的多边形面积。
    public let restAreas: [Double]
    /// 区域列表（腔与喉道区）。
    public let regions: [Region]
    /// 未拉伸边长L0_e，m。
    public private(set) var restEdgeLengths: [Double]
    /// 每顶点乳胶质量，kg。
    public private(set) var latexMassPerVertex: [Double]
    /// 乳胶总质量，kg（重算L0时按边长重新分配）。
    public let latexMass: Double
    /// 每顶点当前惯性质量（乳胶 + 气体份额 + 液体份额 + 附加质量份额），kg。
    public private(set) var masses: [Double]
    /// 每条膜边所属区域编号（-1为无归属）。
    public let edgeOwner: [Int]
    /// 每个顶点所属区域编号（共享顶点取后声明的区域，与试验脚本一致）。
    public let regionOfVertex: [Int]
    /// 逐顶点外力累加器（N），每子步清零。
    public var externalForces: [Vector2]
    /// 逐顶点附加惯性质量（kg，决策79）：只进惯性，不受重力与浮力，与附加质量同一口径。
    /// 按压与拉扯时代表「手的有效质量」：外力直接打在只有两克的受力面上时，物理量级的力一个子步就能把它推出十几厘米，
    /// 现实中按下去的是手，不是球皮本身。空数组表示没有附加质量（参考试验与资产管线逐位不变）。
    public var extraVertexMass: [Double] = []
    /// 气嘴（程序化圆形与资产形状都有；纯试验几何可为nil）。
    public var nozzle: NozzleDescriptor?
    /// 气嘴是否打结。
    public var isTied: Bool = true
    /// 三帧关键形态（资产形状）；nil时形状匹配目标为参考形状按√(A_target/A_rest)缩放（程序化形状与参考试验）。
    public var keyframeSet: KeyframeSet?
    /// 顶点环拓扑：膜边i从顶点i指向`nextVertex[i]`；带孔形状（donut）有多个环，每个环各自闭合。
    public let nextVertex: [Int]
    public let prevVertex: [Int]
    /// 每个顶点所属的环编号与各环的起止（起点、顶点数）。
    public let loopOfVertex: [Int]
    public let loopRanges: [(start: Int, count: Int)]
    /// 弯曲约束的每子步缓冲（逐顶点目标形状、逐顶点膜线张力、逐区域膜线张力），避免每子步分配。
    var bendingGoal: [Vector2] = []
    var bendingLineForce: [Double] = []
    var bendingLineStretch: [Double] = []
    var bendingRegionForce: [Double] = []
    var bendingRegionStretch: [Double] = []
    var bendingDelta: [Vector2] = []
    var bendingScale: [Double] = []
    var membraneDelta: [Vector2] = []
    private var bendingStrideCache: [Int] = []
    var bendingRegionScale: [Double] = []
    /// 环内未拉伸弧长的前缀和与各环总长（弯曲约束按材料长度取参考跨度用），每子步刷新。
    var restArcPrefix: [Double] = []
    var loopRestLength: [Double] = []
    /// 逐顶点到最近喉道区顶点的环距离（决策79）：弯曲约束在交界附近按跨度淡出。
    /// 关键形态在气嘴与喉道交界处与平衡形态有毫米级差异（颈根带折角本来就交渲染阶段平滑，决策72），
    /// 而弯曲约束在这个刚度下几乎是硬约束，毫米级的常驻残差会与面积约束长期对拉（本机实测静置气球抖到11 m/s）。
    public private(set) var bendingThroatDistance: [Int] = []
    /// 交界淡出的顶点数。
    static let bendingFadeVertices = 4
    /// 膜跨度与弯曲约束的每子步扫掠次数与Jacobi欠松弛系数（决策79；标定期间可由工具改写）。
    static var bendingIterations = 2
    static var bendingRelax = 0.3
    /// 弯曲修正中当作搬运（不进入速度回算）的比例，0到1。
    static var bendingTransport = 0.5
    /// 交界死区（相对目标跨度长度的比例）。
    static var bendingDeadBand = 0.25
    /// 膜约束按充气程度淡出的阈值：目标面积低于标准面积的这个比例时线性淡出到0（决策79）。
    static let slackAreaFraction = 0.6
    static var debugImplicit = false
    var debugMaxEdge = 0.0
    var debugMaxBend = 0.0
    var debugEdgeAt = -1
    var debugBendAt = -1
    /// 覆盖自动跨度序列（仅标定工具用；空表示按环长自动取2的幂）。
    static var bendingStrideOverride: [Int] = []

    /// - Parameter loops: 各环的顶点数，按顶点数组顺序排列；nil表示单环。外环逆时针，孔环顺时针（都使膜的外法向指向气球外部）。
    public init(positions: [Vector2], regions: [Region], law: LatexLaw = .calibrated,
                latexMass: Double = PhysicsConstants.latexMass, nozzle: NozzleDescriptor? = nil, loops: [Int]? = nil) {
        self.law = law
        self.vertexCount = positions.count
        self.positions = positions
        self.velocities = Array(repeating: .zero, count: positions.count)
        self.previousPositions = positions
        self.restPositions = positions
        self.regions = regions
        self.externalForces = Array(repeating: .zero, count: positions.count)
        self.nozzle = nozzle
        let n = positions.count

        let loopCounts = loops ?? [n]
        precondition(loopCounts.reduce(0, +) == n, "loop vertex counts must sum to the vertex count")
        var next = [Int](repeating: 0, count: n)
        var prev = [Int](repeating: 0, count: n)
        var loopOf = [Int](repeating: 0, count: n)
        var ranges: [(start: Int, count: Int)] = []
        var start = 0
        for (li, count) in loopCounts.enumerated() {
            ranges.append((start, count))
            for k in 0..<count {
                let i = start + k
                next[i] = start + (k + 1) % count
                prev[i] = start + (k - 1 + count) % count
                loopOf[i] = li
            }
            start += count
        }
        self.nextVertex = next
        self.prevVertex = prev
        self.loopOfVertex = loopOf
        self.loopRanges = ranges

        var l0 = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let j = next[i]
            l0[i] = positions[i].distance(to: positions[j])
        }
        var regionOfVertex = [Int](repeating: -1, count: n)
        for (ci, region) in regions.enumerated() {
            for vid in region.vertexIDs { regionOfVertex[vid] = ci }
        }
        var edgeOwner = [Int](repeating: -1, count: n)
        for (ci, region) in regions.enumerated() {
            var edges: [Int] = []
            let ids = region.vertexIDs
            for k in 0..<ids.count {
                let i = ids[k]
                let j = ids[(k + 1) % ids.count]
                if next[i] == j {
                    edges.append(i)
                    edgeOwner[i] = ci
                } else if prev[i] == j && loopOf[i] != 0 {
                    // 孔环在区域多边形里按反向遍历（区域多边形保持逆时针），膜边仍按环方向记为j→i
                    edges.append(j)
                    edgeOwner[j] = ci
                }
            }
            region.edgeIDs = edges
        }
        for region in regions {
            for e in region.edgeIDs {
                let j = next[e]
                l0[e] = positions[e].distance(to: positions[j]) / region.lambdaStd
            }
            region.perimeter0 = region.edgeIDs.reduce(0.0) { $0 + l0[$1] }
        }
        self.restEdgeLengths = l0
        self.edgeOwner = edgeOwner
        self.regionOfVertex = regionOfVertex

        let totalL0 = l0.reduce(0.0, +)
        var latexMasses = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let prevL = l0[prev[i]]
            latexMasses[i] = latexMass * (prevL + l0[i]) / (2.0 * totalL0)
        }
        self.latexMassPerVertex = latexMasses
        self.latexMass = latexMass
        self.masses = latexMasses

        var restAreas: [Double] = []
        for region in regions {
            let a = PolygonMath.signedArea(of: positions, indices: region.vertexIDs)
            region.area = a
            restAreas.append(a)
        }
        self.restAreas = restAreas

        // 弯曲约束权重：逐顶点到最近喉道区顶点的环距离（沿环BFS，上限64）。跨度s的约束要求整段跨度都可靠，
        // 权重取clamp((d - s)/fade, 0, 1)：气嘴与喉道的关键形态与平衡形态有毫米级差异，跨过它的约束会把两侧的膜边拉到λ 7以上（本机实测）。
        let maxDist = 64
        var dist = [Int](repeating: maxDist, count: n)
        var frontier: [Int] = []
        for i in 0..<n where regionOfVertex[i] >= 0 && regions[regionOfVertex[i]].isThroat {
            dist[i] = 0
            frontier.append(i)
        }
        var step = 0
        while !frontier.isEmpty && step < maxDist {
            step += 1
            var nextFrontier: [Int] = []
            for v in frontier {
                for u in [next[v], prev[v]] where dist[u] > step {
                    dist[u] = step
                    nextFrontier.append(u)
                }
            }
            frontier = nextFrontier
        }
        self.bendingThroatDistance = dist
    }

    /// 扣掉一组顶点位移里的刚体分量（质量加权的整体平移与绕质心的转动）。
    /// 膜约束只该改变形状：不扣转动时，持续偏心的形变会逐子步注入角动量，按压20 N时气球7转每秒地自旋（本机实测45 rad/s）。
    /// 设计5.5原本就写明形状匹配「角动量不作修正、靠阻尼」，膜变硬之后这笔账必须还（决策88）。
    func removeRigidComponent(_ delta: inout [Vector2]) {
        var mTotal = 0.0
        var com = Vector2.zero
        for i in 0..<vertexCount {
            mTotal += masses[i]
            com += positions[i] * masses[i]
        }
        guard mTotal > 1e-12 else { return }
        com *= 1.0 / mTotal
        var linear = Vector2.zero
        for i in 0..<vertexCount { linear += delta[i] * masses[i] }
        linear *= 1.0 / mTotal
        var torque = 0.0
        var inertia = 0.0
        for i in 0..<vertexCount {
            let r = positions[i] - com
            let d = delta[i] - linear
            torque += masses[i] * (r.x * d.y - r.y * d.x)
            inertia += masses[i] * r.lengthSquared
        }
        let omega = inertia > 1e-12 ? torque / inertia : 0
        for i in 0..<vertexCount {
            let r = positions[i] - com
            delta[i] -= linear + Vector2(x: -r.y, y: r.x) * omega
        }
    }

    /// 死区：|c| ≤ band时为0，超出部分线性。
    @inline(__always)
    func deadBand(_ c: Double, _ band: Double) -> Double {
        if band <= 0 { return c }
        if c > band { return c - band }
        if c < -band { return c + band }
        return 0
    }

    /// 跨度序列：由粗到细的2的幂，上限为最短环顶点数的四分之一（决策79）。
    /// 单一跨度时长波长模态收敛极慢（凹陷宽度越大越软），多尺度等价于一次多重网格的粗网格修正。
    var bendingStrides: [Int] {
        if !SoftBalloon.bendingStrideOverride.isEmpty { return SoftBalloon.bendingStrideOverride }
        if !bendingStrideCache.isEmpty { return bendingStrideCache }
        let minLoop = loopRanges.map(\.count).min() ?? vertexCount
        var out: [Int] = []
        var s = 1
        while s * 4 <= minLoop {
            out.append(s)
            s *= 2
        }
        if out.isEmpty { out = [1] }
        bendingStrideCache = out.reversed()
        return bendingStrideCache
    }

    /// 跨度s在顶点i处的可靠权重（交界淡出）。
    @inline(__always)
    func bendingSpanWeight(_ i: Int, stride: Int) -> Double {
        let fade = Double(SoftBalloon.bendingFadeVertices)
        let d = Double(bendingThroatDistance[i] - stride)
        return min(max(d / fade, 0.0), 1.0)
    }

    // MARK: - 几何与质量

    public func updateRegionGeometry() {
        for region in regions {
            region.area = PolygonMath.signedArea(of: positions, indices: region.vertexIDs)
        }
    }

    /// 改某区域的预拉伸比并同步其膜边L0、周长ℓ0与乳胶质量分布（当前位置视为标准形态；只在构造后、首次子步前调用）。
    public func resetLambdaStd(regionIndex: Int, lambda: Double) {
        let region = regions[regionIndex]
        region.resetLambdaStd(lambda)
        var l0 = restEdgeLengths
        for e in region.edgeIDs { l0[e] = positions[e].distance(to: positions[nextVertex[e]]) / lambda }
        region.perimeter0 = region.edgeIDs.reduce(0.0) { $0 + l0[$1] }
        restEdgeLengths = l0
        let totalL0 = l0.reduce(0.0, +)
        var latexMasses = [Double](repeating: 0, count: vertexCount)
        for i in 0..<vertexCount { latexMasses[i] = latexMass * (l0[prevVertex[i]] + l0[i]) / (2.0 * totalL0) }
        latexMassPerVertex = latexMasses
        masses = latexMasses
    }

    /// 颈根过渡带：主体在标准形态下并非处处λ_std，靭根附近的乳胶几乎未拉伸（气嘴λ≈1），用统一λ_std会让未充气形态的主体在颈根处缩成比颈还细的柄、
    /// 极限形态在颈根处内收或折叠（round未充气、notes与rabbit-cookie极限预览复现）。带内主体边的λ_e按环距d从气嘴λ_std平滑步过渡到主体λ_std，
    /// L0 = ℓ_std/λ_e；同步区域ℓ0与乳胶质量分布。只在构造后、首次子步前调用（当前位置视为标准形态）。
    public func applyNozzleTransition(length: Double) {
        guard let nz = nozzle, length > 0 else { return }
        let noz = regions[nz.regionIndex]
        let body = regions[nz.chamberIndex]
        let lamN = noz.lambdaStd, lamB = body.lambdaStd
        guard lamB > lamN else { return }
        let ids = noz.vertexIDs
        guard ids.count >= 2 else { return }
        var l0 = restEdgeLengths
        func blend(_ d: Double) -> Double {
            let t = min(max(d / length, 0.0), 1.0)
            let s = t * t * (3.0 - 2.0 * t)
            return lamN + (lamB - lamN) * s
        }
        // 角点A向prev方向走（边id = 起点），角点B向next方向走
        var d = 0.0
        var v = ids[0]
        while d < length {
            let e = prevVertex[v]
            if edgeOwner[e] != nz.chamberIndex { break }
            let len = positions[e].distance(to: positions[v])
            l0[e] = len / blend(d + 0.5 * len)
            d += len
            v = e
        }
        d = 0.0
        v = ids[ids.count - 1]
        while d < length {
            let e = v
            if edgeOwner[e] != nz.chamberIndex { break }
            let len = positions[e].distance(to: positions[nextVertex[e]])
            l0[e] = len / blend(d + 0.5 * len)
            d += len
            v = nextVertex[e]
        }
        restEdgeLengths = l0
        body.perimeter0 = body.edgeIDs.reduce(0.0) { $0 + l0[$1] }
        let totalL0 = l0.reduce(0.0, +)
        var latexMasses = [Double](repeating: 0, count: vertexCount)
        for i in 0..<vertexCount { latexMasses[i] = latexMass * (l0[prevVertex[i]] + l0[i]) / (2.0 * totalL0) }
        latexMassPerVertex = latexMasses
        masses = latexMasses
    }

    /// 面积与膜周长一起刷新。构造后各区域perimeter为0，首次子步前的平衡压力读数会把膜张力项当作0（A_eq退化为自由面积、压差≈0）；
    /// 参考试验保持这一行为以逐位对照，产品路径（GasNetwork构造时）先调用本方法。
    public func refreshRegionGeometry() {
        for region in regions {
            region.area = PolygonMath.signedArea(of: positions, indices: region.vertexIDs)
            region.perimeter = regionPerimeter(region)
        }
    }

    /// 乳胶 + 内含气体 + 液体 + 附加质量，按区域顶点均分。液体质量计入惯性但不受重力（重力由静压力承担）。
    /// 气嘴所连腔的份额同时分给气嘴区顶点：气嘴区不记气体，6个顶点只有乳胶质量（约35 mg，为主体顶点的1/14），
    /// 在接触中会承担绝大部分修正而被甩飞；结口在现实中也是厚实的橡胶团。无气嘴的试验几何不受影响。
    public func updateMasses(env: GasEnvironment, options: SolverOptions) {
        masses = latexMassPerVertex
        if !extraVertexMass.isEmpty {
            for i in 0..<vertexCount { masses[i] += extraVertexMass[i] }
        }
        for (ri, region) in regions.enumerated() {
            let gasMass = region.gasMass + region.liquidMass
            let addedMass = options.addedMassCoefficient * env.density * region.volume()
            if let nz = nozzle, nz.chamberIndex == ri {
                let extra = regions[nz.regionIndex].vertexIDs.filter { !region.vertexIDs.contains($0) }
                let share = (gasMass + addedMass) / Double(region.vertexIDs.count + extra.count)
                for vid in region.vertexIDs { masses[vid] += share }
                for vid in extra { masses[vid] += share }
            } else {
                let share = (gasMass + addedMass) / Double(region.vertexIDs.count)
                for vid in region.vertexIDs { masses[vid] += share }
            }
        }
    }

    public func edgeLength(_ i: Int) -> Double {
        positions[i].distance(to: positions[nextVertex[i]])
    }

    /// 两个顶点沿环的最短步数；不在同一环时返回Int.max。
    public func ringDistance(_ a: Int, _ b: Int) -> Int {
        if loopOfVertex[a] != loopOfVertex[b] { return Int.max }
        let r = loopRanges[loopOfVertex[a]]
        let ia = a - r.start, ib = b - r.start
        let d = positiveModulo(ia - ib, r.count)
        return min(d, r.count - d)
    }

    public func regionPerimeter(_ region: Region) -> Double {
        var p = 0.0
        for e in region.edgeIDs { p += edgeLength(e) }
        return p
    }

    /// 每条边的拉伸比。
    public func edgeLambdas() -> [Double] {
        (0..<vertexCount).map { edgeLength($0) / restEdgeLengths[$0] }
    }

    public func kineticEnergy() -> Double {
        var e = 0.0
        for i in 0..<vertexCount { e += 0.5 * masses[i] * velocities[i].lengthSquared }
        return e
    }

    public func maxSpeed() -> Double {
        velocities.reduce(0.0) { max($0, $1.length) }
    }

    /// 顶点位置的算术中心。
    public var centroid: Vector2 {
        var c = Vector2.zero
        for p in positions { c += p }
        return c * (1.0 / Double(vertexCount))
    }

    /// 总惯性质量，kg。
    public var totalMass: Double { masses.reduce(0.0, +) }

    /// 总动量，kg·m/s。
    public var momentum: Vector2 {
        var p = Vector2.zero
        for i in 0..<vertexCount { p += velocities[i] * masses[i] }
        return p
    }

    /// 质量加权质心速度。
    public var centerVelocity: Vector2 {
        let m = totalMass
        return m > 0 ? momentum * (1.0 / m) : .zero
    }

    /// 轴对齐包围盒。
    public var boundingBox: BoardRect {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for p in positions {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// 顶点沿方向n的投影宽度。
    public func projectedWidth(along n: Vector2) -> Double {
        var lo = Double.infinity, hi = -Double.infinity
        for p in positions {
            let d = p.dot(n)
            lo = min(lo, d); hi = max(hi, d)
        }
        return hi - lo
    }

    /// 逐边长度的兜底上限（需求方2026-09-16）：任何一段球皮都不该被拉到不真实的长度。
    /// 在全部约束之后再走两轮硬性回拉，按质量分摊、当作搬运（同步移动子步起点），因此不注入速度。
    func clampEdgeStretch(_ limit: Double) {
        guard limit.isFinite, limit > 1 else { return }
        for _ in 0..<2 {
            var moved = false
            for i in 0..<vertexCount {
                let j = nextVertex[i]
                let l0 = restEdgeLengths[i]
                guard l0 > 1e-12 else { continue }
                let d = positions[j] - positions[i]
                let len = d.length
                let cap = l0 * limit
                guard len > cap, len > 1e-12 else { continue }
                let wi = 1.0 / masses[i], wj = 1.0 / masses[j]
                let w = wi + wj
                guard w > 1e-18 else { continue }
                let n = d * (1.0 / len)
                let excess = len - cap
                let di = n * (excess * wi / w)
                let dj = n * (-excess * wj / w)
                positions[i] += di
                previousPositions[i] += di
                positions[j] += dj
                previousPositions[j] += dj
                moved = true
            }
            if !moved { break }
        }
    }

    /// 是否已经进入不可恢复的状态（需求方2026-09-16的兜底判定）：
    /// 任一腔面积非正（多边形翻转）、出现非有限坐标或速度、或总面积掉到目标的2%以下。
    public var isUnrecoverable: Bool {
        for p in positions where !p.x.isFinite || !p.y.isFinite { return true }
        for v in velocities where !v.x.isFinite || !v.y.isFinite { return true }
        var area = 0.0, target = 0.0
        for r in regions where !r.isThroat {
            if r.area <= 0 { return true }
            area += r.area
            target += Swift.max(r.targetArea ?? r.standardArea, 0)
        }
        if target > 1e-12 && area / target < 0.02 { return true }
        // 质点跑到离质心过远的位置：靠约束已经拉不回来了（需求方2026-09-16）
        let c = centroid
        var radius = 0.0
        for p in restPositions { radius = Swift.max(radius, p.distance(to: .zero)) }
        if radius > 1e-9 {
            let limit = radius * 8.0
            for p in positions where p.distance(to: c) > limit { return true }
        }
        return false
    }

    /// 把形状复位成「参考形状按目标面积缩放」，保持当前质心，速度清零（需求方2026-09-16的兜底）。
    /// 已经翻转的多边形靠约束是拉不回来的，只能整体重置。
    public func resetShapeToGoal() {
        guard vertexCount > 0 else { return }
        var c = Vector2.zero
        var restCenter = Vector2.zero
        var finite = 0
        for p in positions where p.x.isFinite && p.y.isFinite { c += p; finite += 1 }
        c = finite > 0 ? c * (1.0 / Double(finite)) : Vector2.zero
        for p in restPositions { restCenter += p }
        restCenter *= 1.0 / Double(vertexCount)
        var aGoal = 0.0, aRest = 0.0
        for (ci, r) in regions.enumerated() {
            aGoal += Swift.max(r.targetArea ?? r.standardArea, r.deflatedArea)
            aRest += restAreas[ci]
        }
        let scale = aRest > 1e-12 ? Swift.max((aGoal / aRest).squareRoot(), 1e-3) : 1.0
        for i in 0..<vertexCount {
            let p = c + (restPositions[i] - restCenter) * scale
            positions[i] = p
            previousPositions[i] = p
            velocities[i] = .zero
        }
        updateRegionGeometry()
    }

    /// 沿方向n的「当前宽度 / 目标宽度」。目标宽度与当前凹凸无关（只随气量变），
    /// 因此这是一个不会被自身形变污染的形变口径（需求方2026-09-16）。
    public func widthRatio(along n: Vector2) -> Double {
        let goal = goalWidth(along: n)
        guard goal > 1e-9 else { return 1 }
        return projectedWidth(along: n) / goal
    }

    /// 形变濒危度，0为健康、1为已到异常寸前（需求方2026-09-16）。
    ///
    /// 取两项里更危险的一项：一是x、y两轴上「被压掉的宽度比例」相对`limit`的占比，
    /// 二是各腔面积之和相对目标的亏空（掉到目标的一半就算满格）。
    /// 外力与拖拽都按它做渐进阻力：直接硬限幅会让手感突变，渐进阻力只在濒危时才出现。
    public func deformationRisk(limit: Double) -> Double {
        guard limit > 0 else { return 0 }
        var worst = 0.0
        for n in [Vector2(x: 1, y: 0), Vector2(x: 0, y: 1)] {
            let ratio = widthRatio(along: n)
            worst = Swift.max(worst, (1.0 - ratio) / limit)
        }
        var area = 0.0, target = 0.0
        for r in regions where !r.isThroat {
            area += Swift.max(r.area, 0)
            target += Swift.max(r.targetArea ?? r.standardArea, 0)
        }
        if target > 1e-12 { worst = Swift.max(worst, (1.0 - area / target) / 0.5) }
        return Swift.min(Swift.max(worst, 0), 1)
    }

    /// 濒危度对应的渐进阻力系数，1为不打折、0为完全挡住（需求方2026-09-16）。
    /// 只在`onset`之后才开始介入：阻力要「静默渐进」，正常按压与拖动的手感不能被它削掉
    /// （早先从0就线性介入，按压标定点被削掉15%，5 N内陷由19.89 mm掉到17.83 mm）。
    public func deformationBrake(limit: Double, onset: Double = 0.7) -> Double {
        let risk = deformationRisk(limit: limit)
        guard risk > onset, onset < 1 else { return 1 }
        return Swift.max(0.0, 1.0 - (risk - onset) / (1.0 - onset))
    }

    /// 形状匹配目标（参考形状按√(ΣA_target/ΣA_rest)缩放）沿方向n的投影宽度，退避挤压量用。
    public func goalWidth(along n: Vector2) -> Double {
        var aGoal = 0.0
        var aRest = 0.0
        for (ci, region) in regions.enumerated() {
            aGoal += max(region.targetArea ?? region.area, region.deflatedArea)
            aRest += restAreas[ci]
        }
        let s = aRest > 0 ? (aGoal / aRest).squareRoot() : 1.0
        var lo = Double.infinity, hi = -Double.infinity
        for p in restPositions {
            let d = p.dot(n) * s
            lo = min(lo, d); hi = max(hi, d)
        }
        return hi - lo
    }

    /// 张力（含柔软程度缩放）。
    @inline(__always)
    func tension(_ lambda: Double, options: SolverOptions) -> Double {
        law.tension(lambda) * options.tensionScale
    }

    /// 绕质量中心的角动量（由子步内的隐含速度(x - x_prev)/dt算，用于逐阶段核对角动量收支）。
    public func angularMomentum(dt: Double) -> Double {
        var mSum = 0.0, com = Vector2.zero
        for i in 0..<vertexCount { mSum += masses[i]; com += positions[i] * masses[i] }
        guard mSum > 1e-12, dt > 0 else { return 0 }
        com *= 1.0 / mSum
        var p = Vector2.zero
        for i in 0..<vertexCount { p += (positions[i] - previousPositions[i]) * (masses[i] / dt) }
        let vc = p * (1.0 / mSum)
        var L = 0.0
        for i in 0..<vertexCount {
            let r = positions[i] - com
            let v = (positions[i] - previousPositions[i]) * (1.0 / dt) - vc
            L += masses[i] * (r.x * v.y - r.y * v.x)
        }
        return L
    }

    // MARK: - 状态设置

    public func setPositions(_ newPositions: [Vector2], resetVelocity: Bool) {
        positions = newPositions
        if resetVelocity { velocities = Array(repeating: .zero, count: vertexCount) }
        updateRegionGeometry()
    }

    /// 直接设置顶点位置与速度（世界与测试用；平移、抓取等）。
    public func setVertex(_ i: Int, position: Vector2? = nil, velocity: Vector2? = nil) {
        if let p = position { positions[i] = p }
        if let v = velocity { velocities[i] = v }
    }

    /// 给全部顶点设同一速度（出生、测试用）。
    public func setUniformVelocity(_ v: Vector2) {
        velocities = Array(repeating: v, count: vertexCount)
    }

    /// 整体绕质心均匀缩放，使总面积等于各区域自由面积之和（生成与气量一致的初始状态）。
    public func rescaleToGas(env: GasEnvironment, options: SolverOptions) {
        updateRegionGeometry()
        let aNow = regions.reduce(0.0) { $0 + $1.area }
        let aTarget = regions.reduce(0.0) { $0 + max($1.freeArea(env: env), $1.deflatedArea) }
        let s = (aTarget / aNow).squareRoot()
        let c = centroid
        for i in 0..<vertexCount { positions[i] = c + (positions[i] - c) * s }
        velocities = Array(repeating: .zero, count: vertexCount)
        updateRegionGeometry()
        updateVirialPressure(options: options)
    }

    /// 整体平移。
    public func translate(by delta: Vector2) {
        for i in 0..<vertexCount { positions[i] += delta }
        updateRegionGeometry()
    }

    // MARK: - 子步

    /// 一个XPBD子步（单气球便捷封装）。`walls`为半平面接触；窗口等其他接触由调用方在`contactProjection`回调中投影。
    public func substep(dt: Double, env: GasEnvironment, options: SolverOptions, walls: [HalfPlaneWall] = [],
                        contactProjection: ((SoftBalloon, Double) -> Void)? = nil) {
        beginSubstep(dt: dt, env: env, options: options)
        for wall in walls { projectWall(wall, dt: dt) }
        contactProjection?(self, dt)
        projectInternalConstraints(dt: dt, env: env, options: options)
        // 附着约束位：打结（有气嘴且打结时；参考试验几何无气嘴，不受影响）
        projectKnot(dt: dt)
        endSubstep(dt: dt, options: options)
    }

    /// 子步第一段：质量更新、外力（重力、浮力、静压、累加外力）、隐式阻力、位置积分。
    public func beginSubstep(dt: Double, env: GasEnvironment, options: SolverOptions) {
        updateMasses(env: env, options: options)
        previousPositions = positions
        if options.gravityEnabled { accumulateHydrostaticForces(env: env) }
        for i in 0..<vertexCount {
            let m = masses[i]
            var f = externalForces[i]
            let ri = regionOfVertex[i]
            if options.gravityEnabled {
                var mGrav = latexMassPerVertex[i]
                if ri >= 0 {
                    let region = regions[ri]
                    mGrav += region.gasMass / Double(region.vertexIDs.count)
                }
                f += env.gravity * mGrav
            }
            if options.buoyancyEnabled && ri >= 0 {
                let region = regions[ri]
                f -= env.gravity * (env.density * region.volume() / Double(region.vertexIDs.count))
            }
            velocities[i] += f * (dt / m)
            externalForces[i] = .zero
        }
        if options.dragEnabled { applyDragImplicit(dt: dt, env: env, options: options) }
        for i in 0..<vertexCount { positions[i] += velocities[i] * dt }
        updateRegionGeometry()
        // 膜跨度与弯曲（决策79、80）：放在接触之前，让接触与腔面积仍是最后的硬约束。
        // 放在接触之后时，膜会把接触的修正顶回去：0.20 m宽的窗口缝里气球停在0.259 m宽，窗口直接插进球皮3 cm
        // （设计允许的残余穿透只有约8 mm，靠渲染阶段外投影掩盖）。
        switch options.membraneSolver {
        case .iterative: projectMembraneBending(dt: dt, options: options)
        case .implicit, .implicitArea: projectMembraneImplicit(dt: dt, options: options)
        }
    }

    /// 子步第二段（接触之后）：腔面积 → 逐边均匀化与上限 → 分簇形状匹配 → 逐边拉伸兜底。
    /// 膜跨度与弯曲（决策79）在`beginSubstep`末尾、接触之前投影，保持既有的优先级：面积 > 接触 > 膜。
    public func projectInternalConstraints(dt: Double, env: GasEnvironment, options: SolverOptions) {
        projectGasArea(dt: dt, env: env, options: options)
        projectEdges(dt: dt, options: options)
        if options.shapeMatchingBeta > 0 { projectShapeMatching(beta: options.shapeMatchingBeta, env: env, options: options) }
        // 逐边拉伸兜底放在最后：约束系统在重载荷下解不完，个别边会被拉到不真实的长度（需求方2026-09-16）
        clampEdgeStretch(options.maxEdgeStretch)
    }

    /// 子步末段：速度回算、几何与virial读数、可选每秒阻尼（Q29；参考试验不用）。
    public func endSubstep(dt: Double, options: SolverOptions) {
        let invDt = 1.0 / dt
        for i in 0..<vertexCount { velocities[i] = (positions[i] - previousPositions[i]) * invDt }
        if options.velocityRetentionPerSecond < 1.0 {
            let k = pow(options.velocityRetentionPerSecond, dt)
            for i in 0..<vertexCount { velocities[i] *= k }
        }
        if options.maxVertexSpeed.isFinite {
            let vMax = Swift.max(options.maxVertexSpeed, 1e-3)
            for i in 0..<vertexCount {
                let speed = velocities[i].length
                if speed > vMax { velocities[i] *= vMax / speed }
            }
        }
        updateRegionGeometry()
        updateVirialPressure(options: options)
    }

    /// 逐边迎风二次阻力，隐式更新v_n ← v_n/(1 + c|v_n|dt)。
    func applyDragImplicit(dt: Double, env: GasEnvironment, options: SolverOptions) {
        let cd = options.dragCoefficient
        for i in 0..<vertexCount {
            let j = nextVertex[i]
            let e = positions[j] - positions[i]
            let len = e.length
            if len < 1e-9 { continue }
            let normal = Vector2(x: e.y / len, y: -e.x / len)  // 逆时针外环（孔环顺时针）的外法向
            let owner = edgeOwner[i]
            let depth = owner >= 0 ? regions[owner].depth() : 0.05
            for vid in [i, j] {
                let vn = velocities[vid].dot(normal)
                if vn <= 0 { continue }
                let c = 0.5 * env.density * cd * (0.5 * len) * depth / masses[vid]
                let vnNew = vn / (1.0 + c * vn * dt)
                velocities[vid] += normal * (vnNew - vn)
            }
        }
    }

    // MARK: - 外力

    /// 液体静压（算法设计5.2）：解液面高度使多边形液面以下面积 = V_liq/D̄，液面以下每条多边形边受ρ_liq·g·(h - y)·L·D̄的外法向力。
    /// 闭合弦也承压，使净力恰等于液体重量（高斯定理）；液体质量计入惯性但不另受重力。
    func accumulateHydrostaticForces(env: GasEnvironment) {
        let gMag = env.gravity.length
        if gMag <= 0 { return }
        let down = env.gravity * (1.0 / gMag)
        for region in regions where region.liquidVolume > 0 && !region.isThroat {
            let ids = region.vertexIDs
            let count = ids.count
            if count < 3 { continue }
            let meanDepth = region.meanDepth()
            let wetAreaTarget = region.liquidVolume / max(meanDepth, 1e-9)
            let pts = ids.map { positions[$0] }
            // 高度坐标：沿-down方向
            let heights = pts.map { -$0.dot(down) }
            guard let hMin = heights.min(), let hMax = heights.max() else { continue }
            let fullArea = PolygonMath.signedArea(pts)
            var level: Double
            if wetAreaTarget >= fullArea {
                level = hMax
            } else {
                var lo = hMin, hi = hMax
                for _ in 0..<28 {
                    let mid = 0.5 * (lo + hi)
                    let a = PolygonMath.areaBelow(pts, heights: heights, level: mid)
                    if a < wetAreaTarget { lo = mid } else { hi = mid }
                }
                level = 0.5 * (lo + hi)
            }
            let rho = PhysicsConstants.waterDensity
            for k in 0..<count {
                let i = ids[k]
                let j = ids[(k + 1) % count]
                let a = positions[i], b = positions[j]
                let e = b - a
                let len = e.length
                if len < 1e-12 { continue }
                let outward = Vector2(x: e.y / len, y: -e.x / len)
                // 边上静压沿边线性变化。两端都淹没：平均压差ρg(da+db)/2作用于全长，力对半分配；
                // 一端淹没：只对淹没段积分，平均压差ρg·d_wet/2，作用长度为淹没段，力按2:1偏向淹没端。
                let ha = -a.dot(down), hb = -b.dot(down)
                let da = max(level - ha, 0.0), db = max(level - hb, 0.0)
                if da <= 0 && db <= 0 { continue }
                let rhoG = rho * gMag
                var force: Vector2
                var wa: Double
                if da > 0 && db > 0 {
                    force = outward * (rhoG * 0.5 * (da + db) * len * meanDepth)
                    wa = 0.5
                } else if da > 0 {
                    let frac = da / (da + (hb - level))
                    force = outward * (rhoG * 0.5 * da * len * frac * meanDepth)
                    wa = 2.0 / 3.0
                } else {
                    let frac = db / (db + (ha - level))
                    force = outward * (rhoG * 0.5 * db * len * frac * meanDepth)
                    wa = 1.0 / 3.0
                }
                externalForces[i] += force * wa
                externalForces[j] += force * (1.0 - wa)
            }
        }
    }

    /// 广域模式横向吸引：屏外顶点受F = -k·m·(x - x_edge)，k使跨越半屏约`crossingTime`秒（算法设计5.4）。
    public func accumulateLateralAttraction(minX: Double, maxX: Double, crossingTime: Double = 2.0) {
        let omega = Double.pi / (2.0 * max(crossingTime, 1e-3))
        let k = omega * omega
        for i in 0..<vertexCount {
            let x = positions[i].x
            if x < minX {
                externalForces[i].x += -k * masses[i] * (x - minX)
            } else if x > maxX {
                externalForces[i].x += -k * masses[i] * (x - maxX)
            }
        }
    }

    // MARK: - 接触

    /// 半平面接触，含库仑摩擦。
    public func projectWall(_ wall: HalfPlaneWall, dt: Double) {
        let n = wall.normal
        let t = Vector2(x: -n.y, y: n.x)
        for i in 0..<vertexCount {
            let d = positions[i].dot(n) - wall.offset
            if d >= 0 { continue }
            positions[i] -= n * d
            let relT = (velocities[i] - wall.velocity).dot(t)
            let slide = relT * dt
            let maxSlide = wall.friction * abs(d)
            let corr: Double
            if wall.friction.isInfinite || abs(slide) <= maxSlide {
                corr = -slide
            } else {
                corr = slide > 0 ? -maxSlide : maxSlide
            }
            positions[i] += t * corr
        }
    }

    /// 通用接触投影（世界用于窗口与边界）：法向修正加库仑摩擦，并限制深穿透修正转化的速度：
    /// 只有抵消相对接近速度所需的那部分位移进入速度回算，其余按「搬运」处理（同步移动子步起点），
    /// 使突然出现或跳变的窗口不会把顶点弹到每秒数十米（无恢复系数的非弹性接触）。
    public func resolveContact(vertex i: Int, penetration d: Double, normal n: Vector2, bodyVelocity: Vector2,
                               friction: Double, dt: Double) {
        if d >= 0 { return }
        positions[i] -= n * d
        let approach = max(0.0, -(velocities[i] - bodyVelocity).dot(n))
        let allowed = approach * dt
        let excess = -d - allowed
        if excess > 0 { previousPositions[i] += n * excess }
        let t = Vector2(x: -n.y, y: n.x)
        let relT = (velocities[i] - bodyVelocity).dot(t)
        let slide = relT * dt
        let maxSlide = friction * abs(d)
        let corr: Double
        if friction.isInfinite || abs(slide) <= maxSlide {
            corr = -slide
        } else {
            corr = slide > 0 ? -maxSlide : maxSlide
        }
        positions[i] += t * corr
    }

    /// 同步移动子步起点（把一段位移当作搬运而不是速度）。
    @inline(__always)
    public func shiftPrevious(vertex i: Int, by d: Vector2) {
        previousPositions[i] += d
    }

    /// 采样间扫掠修正：把顶点搬到新位置，并把子步起点同步搬动，使速度回算只保留`velocity`（不把瞬移当成速度）。
    public func teleport(vertex i: Int, to p: Vector2, velocity v: Vector2, dt: Double) {
        positions[i] = p
        previousPositions[i] = p - v * dt
    }

    /// 顶点位移（跨气球接触与附着约束的最小写接口）。
    @inline(__always)
    public func displace(vertex i: Int, by d: Vector2) {
        positions[i] += d
    }

    // MARK: - 内部约束

    /// 腔面积零柔度硬约束，目标A_eq；喉道区只更新目标面积。
    func projectGasArea(dt: Double, env: GasEnvironment, options: SolverOptions) {
        for region in regions {
            let ids = region.vertexIDs
            let count = ids.count
            let a = PolygonMath.signedArea(of: positions, indices: ids)
            region.area = a
            let p = regionPerimeter(region)
            region.perimeter = p
            if region.isThroat {
                var target = region.area(atPressure: region.imposedPressure, law: law, tensionScale: options.tensionScale)
                if region.targetGrowthLimitPerSubstep.isFinite, let previous = region.targetArea, previous > 0 {
                    let limit = region.targetGrowthLimitPerSubstep
                    target = min(max(target, previous / limit), previous * limit)
                }
                region.targetArea = target
                if !region.edgeThicknessFactors.isEmpty {
                    // 加厚边：按dp/f反推（不限幅），再以cap/√f限幅。T(λ)·k0/λ在λ≈1.5到3.5之间几乎平坦（峰谷差约5%），
                    // 极限气压下整个气嘴都在高分支，若各边共用同一上限则极限时没有锥度；上限随厚度开方递减保证结口端始终比颈根细。
                    let base = region.lambda(atPressure: region.imposedPressure, law: law, tensionScale: options.tensionScale)
                    region.tipLambdaScale.removeAll(keepingCapacity: true)
                    for (e, f) in region.edgeThicknessFactors where f > 0 && f != 1 {
                        let raw = region.lambda(atPressure: region.imposedPressure / f, law: law, tensionScale: options.tensionScale, applyCap: false)
                        let capE = region.lambdaCap.isFinite ? max(region.lambdaCap / f.squareRoot(), 1.0) : .infinity
                        let lamF = min(raw, capE)
                        region.tipLambdaScale[e] = base > 1.0 ? lamF / base : 1.0
                    }
                }
                continue
            }
            let aTarget = region.equilibriumArea(perimeterNow: p, areaNow: max(a, 1e-9), env: env, law: law,
                                                 tensionScale: options.tensionScale)
            region.targetArea = aTarget
            if !options.areaConstraintEnabled { continue }
            let c = a - aTarget
            if c > 0 && aTarget <= region.deflatedArea * (1.0 + 1e-5) { continue }
            var grads = [Vector2](repeating: .zero, count: count)
            var wsum = 0.0
            for idx in 0..<count {
                let pPrev = positions[ids[positiveModulo(idx - 1, count)]]
                let pNext = positions[ids[(idx + 1) % count]]
                let g = Vector2(x: 0.5 * (pNext.y - pPrev.y), y: -0.5 * (pNext.x - pPrev.x))
                grads[idx] = g
                wsum += g.lengthSquared / masses[ids[idx]]
            }
            if wsum < 1e-18 { continue }
            var dl = -c / wsum
            if options.maxAreaCorrection.isFinite {
                var maxDisp = 0.0
                for idx in 0..<count { maxDisp = max(maxDisp, grads[idx].length * abs(dl) / masses[ids[idx]]) }
                if maxDisp > options.maxAreaCorrection { dl *= options.maxAreaCorrection / maxDisp }
            }
            for idx in 0..<count {
                let vid = ids[idx]
                positions[vid] += grads[idx] * (dl / masses[vid])
            }
        }
    }

    /// 逐边：拉伸均匀化到平衡拉伸比λ_eq + 极限硬上限。
    /// 隐式膜解（决策80）接管边长之后，这里只保留λ_max硬上限：两者对同一条边给出不同目标（均匀化的目标跟着当前周长走，
    /// 隐式解的目标是目标形状按面积缩放后的长度），两个都是硬约束时会互相拉锯并逐子步放大（本机实测几子步内边λ到50）。
    func projectEdges(dt: Double, options: SolverOptions) {
        // 隐式膜解只接管它真正约束的边（喉道区与气嘴不在其内）；其余边仍由均匀化负责，
        // 否则气嘴与颈根既没有均匀化也没有隐式解，成为整只气球唯一的自由处，形变全部跑过去（实测边残差26 mm）。
        let implicitOwnsEdges = options.membraneSolver == .implicit && options.membraneBendingScale > 0
            && bendingLineStretch.count == vertexCount
        let dt2 = dt * dt
        for i in 0..<vertexCount {
            let j = nextVertex[i]
            let d = positions[j] - positions[i]
            let len = d.length
            if len < 1e-12 { continue }
            let l0 = restEdgeLengths[i]
            let owner = edgeOwner[i]
            var lamTarget = 1.0
            var depth = 0.05
            if owner >= 0 {
                let region = regions[owner]
                depth = region.depth()
                if region.perimeter0 > 0 {
                    if region.isThroat {
                        let aT = max(region.targetArea ?? region.deflatedArea, region.deflatedArea)
                        lamTarget = (aT / region.deflatedArea).squareRoot()
                        if let sc = region.tipLambdaScale[i] { lamTarget *= sc }
                    } else if region.volumeModel == .tube {
                        // 管状区（环形扇区）的边目标λ与面积目标同口径，都按未充气参考几何（决策67）：
                        // 用当前多边形估λ时，放空过程中扇区变形会让边目标与面积目标互相打架（donut放空时实测发散）。
                        let aT = max(region.targetArea ?? region.deflatedArea, region.deflatedArea)
                        lamTarget = (aT / region.deflatedArea).squareRoot()
                    } else if let aT = region.targetArea, region.area > 0 {
                        lamTarget = region.perimeter * (aT / region.area).squareRoot() / region.perimeter0
                    } else {
                        lamTarget = region.perimeter / region.perimeter0
                    }
                }
            }
            let wi = 1.0 / masses[i]
            let wj = 1.0 / masses[j]
            let cap = law.lambdaMax * l0 * 0.999
            if implicitOwnsEdges && len <= cap
                && min(bendingLineStretch[i], bendingLineStretch[j]) > 0 { continue }
            let c: Double
            let alpha: Double
            if len > cap {
                c = len - cap
                alpha = 0.0
            } else {
                let lamBase = max(lamTarget, 1.0)
                c = len - l0 * lamBase
                let slope = law.tensionSlope(at: lamBase) * options.tensionScale
                var k = max(2.0 * slope * depth / l0, 1e-3)
                if owner >= 0, let f = regions[owner].edgeThicknessFactors[i] { k *= f }
                alpha = 1.0 / k
            }
            let denom = wi + wj + alpha / dt2
            let dl = -c / denom
            let g = d * (1.0 / len)
            positions[i] -= g * (wi * dl)
            positions[j] += g * (wj * dl)
        }
    }

    /// 膜张力弯曲约束（决策79，Q44）：抵抗局部曲率偏离目标形状的曲率，刚度按膜线张力F = 2T(λ_eq)·D标定。
    ///
    /// 为什么需要：逐边均匀化的目标λ跟着当前周长走（λ_eq = ℓ_now√(A_eq/A_now)/ℓ0），因此「弧长在环上重新分配」
    /// 与「整环周长一起变长」都不花代价，局部凹陷只剩形状匹配那点力（按压2 cm只需0.08 N，相差两个量级）。
    /// 真实球皮抵抗凹陷的主项是张力乘曲率：把顶点从两邻点的弦上移开u，回复力为F(1/ℓ1 + 1/ℓ2)·u，F为膜线张力2T·D。
    /// 这里按同一刚度做成XPBD柔度约束，约束量是顶点相对邻点弦的矢高h，目标取同一个目标形状（关键形态按s_key插值，
    /// 无关键形态时为参考形状）在该处的矢高与弦长之比，乘当前弦长：平移、旋转、缩放不变，平衡态残差为零，
    /// 因此不与腔面积零柔度约束互相拉扯（这正是5.4排除「腔级标量周长约束」与「逐边非线性张力约束」的两个理由所在）。
    /// 投影沿弦法向，权重(1, -1/2, -1/2)，动量守恒。
    func projectMembraneBending(dt: Double, options: SolverOptions) {
        guard options.membraneBendingScale > 0, options.tensionScale > 0, dt > 0 else { return }
        prepareBending(options: options)
        let dt2 = dt * dt
        let cap = options.maxBendingCorrection
        let strides = bendingStrides
        let perScale = 1.0 / Double(strides.count)
        // 由粗到细：宽跨度先把大波长的偏离拉回来，再逐级细化。单尺度时局部算子是高通的，宽凹坑属于它的慢模态
        // （每次扫掠只收敛不到两成，实测按压2 cm仍只需0.09 N），多尺度等价于一次V循环的粗网格修正。
        for _ in 0..<max(options.membraneIterations, 0) {
            for stride in strides {
                var moved = false
                for i in 0..<vertexCount {
                    // 交界容差：关键形态在气嘴与喉道交界附近与平衡形态有毫米级差异（颈根带折角本来就交渲染阶段平滑，决策72）。
                    // 早先的做法是把交界附近的刚度淡出到0，结果颈根成了整只气球唯一的软处，按压主体时全部形变跑到颈根，
                    // 边λ到9.9（本机实测）。改为保留刚度、给一段死区：交界处容忍固定比例的偏差，超出部分照常按物理刚度抵抗。
                    let reliability = bendingSpanWeight(i, stride: stride)
                    let li = loopOfVertex[i]
                    let range = loopRanges[li]
                    if range.count < 4 * stride { continue }
                    let k0 = i - range.start
                    let p = range.start + positiveModulo(k0 - stride, range.count)
                    let q = range.start + (k0 + stride) % range.count
                    let l1 = positions[i].distance(to: positions[p])
                    let l2 = positions[q].distance(to: positions[i])
                    if l1 < 1e-9 || l2 < 1e-9 { continue }
                    let chord = positions[q] - positions[p]
                    let lc = chord.length
                    if lc < 1e-9 { continue }
                    let t = chord * (1.0 / lc)
                    let nrm = Vector2(x: t.y, y: -t.x)
                    let gChord = bendingGoal[q] - bendingGoal[p]
                    let gl = gChord.length
                    if gl < 1e-9 { continue }
                    let sigma = bendingScale[i]
                    let band = (1.0 - reliability) * options.membraneDeadBand * gl * sigma
                    let wi = 1.0 / masses[i], wp = 1.0 / masses[p], wq = 1.0 / masses[q]
                    // 1) 矢高：顶点相对两端弦的法向偏移，目标是目标形状同跨度的矢高乘σ（平移、旋转不变）
                    let gt = gChord * (1.0 / gl)
                    let gn = Vector2(x: gt.y, y: -gt.x)
                    let gm = (bendingGoal[p] + bendingGoal[q]) * 0.5
                    let mid = (positions[p] + positions[q]) * 0.5
                    let c = deadBand((positions[i] - mid).dot(nrm) - (bendingGoal[i] - gm).dot(gn) * sigma, band)
                    let f = bendingLineForce[i] * perScale
                    if c != 0 && f > 0 {
                        let alpha = 1.0 / (f * (1.0 / l1 + 1.0 / l2))
                        let denom = wi + 0.25 * (wp + wq) + alpha / dt2
                        if denom > 1e-18 {
                            var dl = -c / denom
                            if cap.isFinite {
                                let maxDisp = max(wi, 0.5 * max(wp, wq)) * abs(dl)
                                if maxDisp > cap { dl *= cap / maxDisp }
                            }
                            bendingDelta[i] += nrm * (wi * dl)
                            bendingDelta[p] -= nrm * (0.5 * wp * dl)
                            bendingDelta[q] -= nrm * (0.5 * wq * dl)
                            moved = true
                        }
                    }
                    // 2) 弦长：跨度两端的距离，目标是目标形状同跨度的弦长乘σ。
                    // 只有逐边均匀化时材料可以在环上长波长地重分配（按压处边λ +10%、对侧-12%，局部曲率却分毫不差，
                    // 于是弯曲项全部满足而气球照样被压扁）；逐边约束本身是硬的，慢的是这个长波长模态的收敛。
                    let stretch = bendingLineStretch[i] * perScale
                    let restArc = arcLength(restArcPrefix, loopRestLength, from: p, to: q, in: li)
                    // 只抗拉不抗压：膜受压会起皱而不是撑住（放空时球皮本来就该皱起来）。
                    // 双向约束会把放空中的气球硬拽向未充气关键形态，bunny放空时单帧位移到1.3 m、再也充不回去（本机实测）。
                    let cc = max(deadBand(lc - gl * sigma, band), 0.0)
                    if cc != 0 && stretch > 0 && restArc > 1e-9 {
                        let alpha = restArc / stretch
                        let denom = wp + wq + alpha / dt2
                        if denom > 1e-18 {
                            var dl = -cc / denom
                            if cap.isFinite {
                                let maxDisp = max(wp, wq) * abs(dl)
                                if maxDisp > cap { dl *= cap / maxDisp }
                            }
                            bendingDelta[q] += t * (wq * dl)
                            bendingDelta[p] -= t * (wp * dl)
                            moved = true
                        }
                    }
                }
                if !moved { continue }
                removeRigidComponent(&bendingDelta)
                // 同一跨度内Jacobi累加后一次施加，并按每个顶点参与的约束数欠松弛：逐个施加（Gauss-Seidel）时，
                // 修正顶点i要把两个邻点往外推，下一个约束再把邻点拉回来并把i往外推，扫掠顺序本身就在激励
                // 波长为2个顶点的锯齿模态（静置气球在2 s内抖到12 m/s、边λ到17，本机复现）。
                let relax = options.membraneRelax
                let transport = options.membraneTransport
                for i in 0..<vertexCount where bendingDelta[i] != .zero {
                    let d = bendingDelta[i] * relax
                    positions[i] += d
                    // 一部分修正当作搬运（同步移动子步起点，不进入速度回算）：膜变硬之后凹坑模态约60 Hz、
                    // 阻尼极弱，一次扫掠的近似求解会把能量打进这个模态，按压2 N时顶点持续抖到2.8 m/s（本机实测）。
                    // 乳胶本身是有损材料，这里等价于给膜加模态阻尼。
                    if transport > 0 { previousPositions[i] += d * transport }
                    bendingDelta[i] = .zero
                }
            }
        }
    }


    // MARK: - 膜约束的隐式解（决策80）

    /// 对称带状矩阵的Cholesky分解与回代（下三角带状存储：`ab[k][j] = A[j + k][j]`，k为0到`kd`）。
    /// 膜子系统的刚度矩阵是带宽5的对称正定带状矩阵（弯曲约束跨i-1到i+1，每个顶点2个自由度），
    /// 一次分解加一次回代就把所有波长解到位，这正是迭代法做不到的：
    /// Jacobi扫掠对长波长模态收敛极慢，稳态刚度只有k_eff = (m/dt²)·γ/(1-γ)，γ是每子步的满足度（Q44）。
    struct BandedCholesky {
        var kd: Int
        var n: Int
        var ab: [Double]

        init(n: Int, kd: Int) {
            self.n = n
            self.kd = kd
            self.ab = [Double](repeating: 0, count: (kd + 1) * n)
        }

        /// 只写下三角，调用方保证row ≥ col（每个无序对只加一次，否则非对角项会被加两遍、矩阵失去正定性）。
        @inline(__always) mutating func addLower(_ row: Int, _ col: Int, _ value: Double) {
            let k = row - col
            if k > kd || k < 0 { return }
            ab[k * n + col] += value
        }

        /// 就地Cholesky（LAPACK dpbtf2下三角右看变体）。返回false表示不正定（数值退化）。
        mutating func factorize() -> Bool {
            for j in 0..<n {
                var ajj = ab[j]
                if ajj <= 1e-300 { return false }
                ajj = ajj.squareRoot()
                ab[j] = ajj
                let kn = Swift.min(kd, n - j - 1)
                if kn <= 0 { continue }
                let inv = 1.0 / ajj
                for i in 1...kn { ab[i * n + j] *= inv }
                for i in 1...kn {
                    let lij = ab[i * n + j]
                    if lij == 0 { continue }
                    for k in i...kn {
                        ab[(k - i) * n + j + i] -= ab[k * n + j] * lij
                    }
                }
            }
            return true
        }

        func solve(_ b: inout [Double]) {
            for j in 0..<n {
                var v = b[j]
                let lo = Swift.max(0, j - kd)
                for i in lo..<j { v -= ab[(j - i) * n + i] * b[i] }
                b[j] = v / ab[j]
            }
            for j in stride(from: n - 1, through: 0, by: -1) {
                var v = b[j]
                let hi = Swift.min(n - 1, j + kd)
                if hi > j {
                    for i in (j + 1)...hi { v -= ab[(i - j) * n + j] * b[i] }
                }
                b[j] = v / ab[j]
            }
        }
    }

    /// 膜跨度与弯曲约束的隐式解（决策80）：每个环切在膜刚度最低的顶点处（通常是气嘴，那里本来就不参与约束），
    /// 组装(M/dt² + Σk∇C∇Cᵀ)δ = -Σk C∇C并直接求解。约束、目标、死区、喉道排除、放空淡出都与迭代版同一套口径。
    /// 每个约束的梯度之和为零，且刚度矩阵的零空间含整体平移，因此解满足Σm·δ = 0，动量守恒。
    func projectMembraneImplicit(dt: Double, options: SolverOptions) {
        guard options.membraneBendingScale > 0, options.tensionScale > 0, dt > 0 else { return }
        let withArea = options.membraneSolver == .implicitArea && options.areaConstraintEnabled
        prepareBending(options: options)
        let invDt2 = 1.0 / (dt * dt)
        let cap = options.maxBendingCorrection
        if membraneDelta.count != vertexCount { membraneDelta = [Vector2](repeating: .zero, count: vertexCount) }
        for i in 0..<vertexCount { membraneDelta[i] = .zero }

        for (li, range) in loopRanges.enumerated() {
            let m = range.count
            if m < 4 { continue }
            // 切口：取膜线张力最小的顶点（气嘴或喉道处为0），跨切口的约束整体略去
            var cut = 0
            var worst = Double.infinity
            for k in 0..<m {
                let v = range.start + k
                let f = bendingLineForce[v] + bendingLineStretch[v]
                if f < worst { worst = f; cut = k }
            }
            // 链上的顺序：cut之后的顶点为链首
            var chain = [Int](repeating: 0, count: m)
            for k in 0..<m { chain[k] = range.start + (cut + 1 + k) % m }
            var indexInChain = [Int: Int](minimumCapacity: m)
            for (k, v) in chain.enumerated() { indexInChain[v] = k }

            let n = 2 * m
            // 多尺度跨度（决策97）：与迭代版同一套约束定义，只是一次解到底。
            // 跨度s的约束牵连链上k-s到k+s，标量自由度的最大间距是4s+1，带宽随之定。
            let allStrides = bendingStrides
            let limit = options.implicitMaxStride > 0 ? options.implicitMaxStride : Int.max
            let strides = allStrides.filter { $0 <= limit }
            let usedStrides = strides.isEmpty ? [1] : strides
            let perScale = 1.0 / Double(usedStrides.count)
            let maxStride = usedStrides.max() ?? 1
            let kd = Swift.min(4 * maxStride + 1, Swift.max(n - 1, 1))
            var A = BandedCholesky(n: n, kd: kd)
            var rhs = [Double](repeating: 0, count: n)
            for k in 0..<m {
                let v = chain[k]
                let mass = masses[v] * invDt2
                A.addLower(2 * k, 2 * k, mass)
                A.addLower(2 * k + 1, 2 * k + 1, mass)
            }

            /// 把一个约束加进矩阵：`entries`为(链上下标, 梯度向量)。
            @inline(__always)
            func addConstraint(_ stiffness: Double, _ violation: Double, _ entries: [(Int, Vector2)]) {
                if stiffness <= 0 || violation == 0 { return }
                var flat: [(Int, Double)] = []
                flat.reserveCapacity(entries.count * 2)
                for (k, g) in entries {
                    flat.append((2 * k, g.x))
                    flat.append((2 * k + 1, g.y))
                }
                for (a, va) in flat {
                    rhs[a] -= stiffness * violation * va
                    for (b, vb) in flat where b <= a {
                        A.addLower(a, b, stiffness * va * vb)
                    }
                }
            }

            for stride in usedStrides {
                if range.count < 4 * stride { continue }
                for k in 0..<m {
                    // 跨切口的约束整体略去：切口取在膜刚度最低处（通常是气嘴）
                    let kp = k - stride, kq = k + stride
                    if kp < 0 || kq >= m { continue }
                    let i = chain[k], p = chain[kp], q = chain[kq]
                    let reliability = bendingSpanWeight(i, stride: stride)
                    // 跨度内取一致的σ（决策97）：约束的目标按σ缩放，而跨度两端可能属于σ不同的区域，
                    // 只用中心顶点的σ时目标本身不自洽。迭代版每子步只收敛一部分、这份不自洽被摊掉；
                    // 隐式解一次解到底会把它变成常驻内应力（多扇区形状密排时边λ由5.8涨到17.1，单腔圆形没有这个问题）。
                    let sigma = bendingScale[i]
                    let l1 = positions[i].distance(to: positions[p])
                    let l2 = positions[q].distance(to: positions[i])
                    if l1 < 1e-9 || l2 < 1e-9 { continue }
                    let chord = positions[q] - positions[p]
                    let lc = chord.length
                    if lc < 1e-9 { continue }
                    let t = chord * (1.0 / lc)
                    let nrm = Vector2(x: t.y, y: -t.x)
                    let gChord = bendingGoal[q] - bendingGoal[p]
                    let gl = gChord.length
                    if gl < 1e-9 { continue }
                    let band = (1.0 - reliability) * options.membraneDeadBand * gl * sigma
                    // 1) 矢高（弯曲）
                    let gt = gChord * (1.0 / gl)
                    let gn = Vector2(x: gt.y, y: -gt.x)
                    let gm = (bendingGoal[p] + bendingGoal[q]) * 0.5
                    let mid = (positions[p] + positions[q]) * 0.5
                    let c = deadBand((positions[i] - mid).dot(nrm) - (bendingGoal[i] - gm).dot(gn) * sigma, band)
                    let f = bendingLineForce[i] * perScale
                    if f > 0 {
                        addConstraint(f * (1.0 / l1 + 1.0 / l2), c, [(k, nrm), (kp, nrm * -0.5), (kq, nrm * -0.5)])
                    }
                    // 2) 跨度弦长（只抗拉）
                    let stretch = bendingLineStretch[i] * perScale
                    let restArc = arcLength(restArcPrefix, loopRestLength, from: p, to: q, in: li)
                    let cc = Swift.max(deadBand(lc - gl * sigma, band), 0.0)
                    if stretch > 0 && restArc > 1e-9 {
                        addConstraint(stretch / restArc, cc, [(kq, t), (kp, t * -1)])
                    }
                }
            }

            // 腔面积的硬约束行（决策97）：与膜约束放进同一个KKT系统一起解。
            // 单独解时两者互不知情，隐式解把边长与曲率解到「目标形状×σ」、腔面积约束又在同一子步把面积拉回A_eq，
            // 最小二乘的折中表现为凹坑边缘常驻内应力并折叠成锯齿（决策80的阻塞点，实测20 N内陷62.95 mm）。
            // 面积约束的梯度是一行稠密项：解Az = g再按Schur补定乘子，每个腔只多一次回代。
            var areaGradients: [[Double]] = []
            var areaViolations: [Double] = []
            if withArea {
                for region in regions where !region.isThroat {
                    guard let aTarget = region.targetArea else { continue }
                    let ids = region.vertexIDs
                    guard ids.count >= 3 else { continue }
                    // 只接手整条边界都落在本链上的腔；跨环的腔仍由原来的投影负责
                    var chainIdx = [Int]()
                    chainIdx.reserveCapacity(ids.count)
                    var inThisChain = true
                    for v in ids {
                        guard let k = indexInChain[v] else { inThisChain = false; break }
                        chainIdx.append(k)
                    }
                    guard inThisChain else { continue }
                    let areaNow = PolygonMath.signedArea(of: positions, indices: ids)
                    let c = areaNow - aTarget
                    // 与`projectGasArea`同一跳过口径：已放空且还在胀大时不拉
                    if c > 0 && aTarget <= region.deflatedArea * (1.0 + 1e-5) { continue }
                    var g = [Double](repeating: 0, count: n)
                    for idx in 0..<ids.count {
                        let pPrev = positions[ids[positiveModulo(idx - 1, ids.count)]]
                        let pNext = positions[ids[(idx + 1) % ids.count]]
                        let k = chainIdx[idx]
                        g[2 * k] += 0.5 * (pNext.y - pPrev.y)
                        g[2 * k + 1] += -0.5 * (pNext.x - pPrev.x)
                    }
                    areaGradients.append(g)
                    areaViolations.append(c)
                }
            }

            if !A.factorize() { continue }
            A.solve(&rhs)
            if !areaGradients.isEmpty {
                // KKT：Aδ + Gλ = rhs，Gᵀδ = -C  →  δ = y - Σλ_r z_r，S λ = Gᵀy + C，S_rs = g_rᵀz_s
                var zs: [[Double]] = []
                zs.reserveCapacity(areaGradients.count)
                for g in areaGradients {
                    var z = g
                    A.solve(&z)
                    zs.append(z)
                }
                let r = areaGradients.count
                var schur = [Double](repeating: 0, count: r * r)
                var b = [Double](repeating: 0, count: r)
                for i in 0..<r {
                    var gy = 0.0
                    for k in 0..<n { gy += areaGradients[i][k] * rhs[k] }
                    b[i] = gy + areaViolations[i]
                    for j in 0..<r {
                        var v = 0.0
                        for k in 0..<n { v += areaGradients[i][k] * zs[j][k] }
                        schur[i * r + j] = v
                    }
                }
                if let lambda = SoftBalloon.solveDense(&schur, &b, r) {
                    for i in 0..<r where lambda[i] != 0 {
                        let l = lambda[i]
                        for k in 0..<n { rhs[k] -= l * zs[i][k] }
                    }
                }
            }
            for k in 0..<m {
                var d = Vector2(x: rhs[2 * k], y: rhs[2 * k + 1])
                if !d.x.isFinite || !d.y.isFinite { d = .zero }
                membraneDelta[chain[k]] = d
            }
        }

        // 逐顶点限幅：整体等比缩放会让单个失控顶点把整块修正throttle掉（实测按压刚度因此softer 40倍）。
        // 限幅破坏的动量由紧接着的刚体分量清零补回。
        if cap.isFinite {
            for i in 0..<vertexCount {
                let mag = membraneDelta[i].length
                if mag > cap { membraneDelta[i] *= cap / mag }
            }
        }
        removeRigidComponent(&membraneDelta)
        let transport = options.membraneTransport
        // 欠松弛：一步走满牛顿步在瞬态会过冲成折叠（凹坑边缘交错成锯齿、边长到目标的1.6倍并卡住，本机实测）。
        // 定点x* = F/k与松弛系数无关，只影响收敛速度，因此不损失刚度。
        let relax = Swift.max(Swift.min(options.membraneRelax * 2.0, 1.0), 0.05)
        for i in 0..<vertexCount where membraneDelta[i] != .zero {
            let d = membraneDelta[i] * relax
            positions[i] += d
            if transport > 0 { previousPositions[i] += d * transport }
        }
    }

    /// 小规模稠密线性方程组（腔数量级，通常1到6）：带部分主元的高斯消元。原地修改，返回nil表示奇异。
    static func solveDense(_ a: inout [Double], _ b: inout [Double], _ n: Int) -> [Double]? {
        for col in 0..<n {
            var pivot = col
            var best = abs(a[col * n + col])
            for row in (col + 1)..<n where abs(a[row * n + col]) > best {
                best = abs(a[row * n + col]); pivot = row
            }
            if best < 1e-18 { return nil }
            if pivot != col {
                for k in 0..<n { a.swapAt(col * n + k, pivot * n + k) }
                b.swapAt(col, pivot)
            }
            let d = a[col * n + col]
            for row in (col + 1)..<n {
                let f = a[row * n + col] / d
                if f == 0 { continue }
                for k in col..<n { a[row * n + k] -= f * a[col * n + k] }
                b[row] -= f * b[col]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for row in stride(from: n - 1, through: 0, by: -1) {
            var v = b[row]
            for k in (row + 1)..<n { v -= a[row * n + k] * x[k] }
            let d = a[row * n + row]
            if abs(d) < 1e-18 { return nil }
            x[row] = v / d
            if !x[row].isFinite { return nil }
        }
        return x
    }

    /// 环上从a到b（沿nextVertex方向）的弧长，由前缀和取。
    @inline(__always)
    func arcLength(_ prefix: [Double], _ total: [Double], from a: Int, to b: Int, in loop: Int) -> Double {
        let range = loopRanges[loop]
        var d = prefix[b] - prefix[a]
        if b - range.start < a - range.start { d += total[loop] }
        return d
    }

    /// 弯曲与跨度约束每子步的准备：逐区域的目标形状、缩放比σ、膜线张力F = 2T(λ_eq)·D与拉伸模量2T'(λ_eq)·D。
    func prepareBending(options: SolverOptions) {
        if bendingGoal.count != vertexCount {
            bendingGoal = restPositions
            bendingLineForce = [Double](repeating: 0, count: vertexCount)
            bendingLineStretch = [Double](repeating: 0, count: vertexCount)
            bendingScale = [Double](repeating: 1, count: vertexCount)
            bendingDelta = [Vector2](repeating: .zero, count: vertexCount)
            restArcPrefix = [Double](repeating: 0, count: vertexCount)
            loopRestLength = [Double](repeating: 0, count: loopRanges.count)
        }
        if bendingRegionForce.count != regions.count {
            bendingRegionForce = [Double](repeating: 0, count: regions.count)
            bendingRegionStretch = [Double](repeating: 0, count: regions.count)
            bendingRegionScale = [Double](repeating: 1, count: regions.count)
        }
        // 环形扇区共用整环的形态参数（与形状匹配同口径，决策47）
        var tubeSKeySum = 0.0, tubeRestSum = 0.0
        if let kf = keyframeSet {
            for (ci, region) in regions.enumerated() where region.volumeModel == .tube {
                guard ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 else { continue }
                let aGoal = max(region.targetArea ?? region.standardArea, region.deflatedArea)
                tubeSKeySum += KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: aGoal) * restAreas[ci]
                tubeRestSum += restAreas[ci]
            }
        }
        for (ci, region) in regions.enumerated() {
            let aT = max(region.targetArea ?? region.standardArea, region.deflatedArea)
            var lam = 1.0
            if region.isThroat || region.volumeModel == .tube {
                lam = (aT / max(region.deflatedArea, 1e-12)).squareRoot()
            } else if region.perimeter0 > 0 && region.area > 0 {
                lam = region.perimeter * (aT / region.area).squareRoot() / region.perimeter0
            }
            lam = min(max(lam, 1.0), law.lambdaMax)
            let tension = law.tension(lam) * options.tensionScale * region.thicknessScale
            let slope = law.tensionSlope(at: lam) * options.tensionScale * region.thicknessScale
            let depth = region.depth()
            // 接近放空时淡出：球皮此时是皱的，2D剪影上的跨度与曲率不再由它决定（真实气球放空后瘪成一团、不保持轮廓）。
            // 不淡出时放空过程会被硬拽向未充气关键形态，bunny单帧位移到0.5 m并且再也充不回去（本机实测）。
            let span = max(region.standardArea * SoftBalloon.slackAreaFraction - region.deflatedArea, 1e-12)
            var slack = min(max((region.targetArea ?? region.standardArea) - region.deflatedArea, 0.0) / span, 1.0)
            slack = slack * slack * (3.0 - 2.0 * slack)  // smoothstep：线性淡入在跨过阈值时仍会有一下拽动
            bendingRegionForce[ci] = 2.0 * tension * depth * options.membraneBendingScale * slack
            bendingRegionStretch[ci] = 2.0 * slope * depth * options.membraneBendingScale * slack
            if let kf = keyframeSet, ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 {
                let sk = region.volumeModel == .tube && tubeRestSum > 0
                    ? tubeSKeySum / tubeRestSum
                    : KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: aT)
                for v in region.vertexIDs { bendingGoal[v] = kf.position(v, s: sk) }
            } else {
                for v in region.vertexIDs { bendingGoal[v] = restPositions[v] }
            }
            // 缩放比σ：把目标形状等比缩放到目标面积。目标形状与σ都与当前多边形的凹凸无关，
            // 这正是Q44要修的关键：逐边均匀化的λ_eq跟着当前周长走，凹陷与整环变长都不花代价。
            let aGoal = abs(PolygonMath.signedArea(of: bendingGoal, indices: region.vertexIDs))
            bendingRegionScale[ci] = aGoal > 1e-12 ? (aT / aGoal).squareRoot() : 1.0
        }
        for (li, range) in loopRanges.enumerated() {
            var accRest = 0.0
            for k in 0..<range.count {
                let v = range.start + k
                restArcPrefix[v] = accRest
                accRest += restEdgeLengths[v]
            }
            loopRestLength[li] = accRest
        }
        for i in 0..<vertexCount {
            let a = edgeOwner[prevVertex[i]]
            let b = edgeOwner[i]
            let fa = a >= 0 && !regions[a].isThroat ? bendingRegionForce[a] : 0.0
            let fb = b >= 0 && !regions[b].isThroat ? bendingRegionForce[b] : 0.0
            // 交界处取较弱的一侧（薄的一侧决定局部抗弯与抗拉）；交界淡出按跨度在投影时另乘
            bendingLineForce[i] = min(fa, fb)
            let sa = a >= 0 && !regions[a].isThroat ? bendingRegionStretch[a] : 0.0
            let sb = b >= 0 && !regions[b].isThroat ? bendingRegionStretch[b] : 0.0
            bendingLineStretch[i] = min(sa, sb)
            let ga = a >= 0 ? bendingRegionScale[a] : 1.0
            let gb = b >= 0 ? bendingRegionScale[b] : 1.0
            bendingScale[i] = 0.5 * (ga + gb)
        }
    }

    /// 分簇形状匹配：目标 = 参考形状按√(A_target/A_rest)缩放的刚体拟合；质量加权、共享顶点取平均、去整体动量。
    func projectShapeMatching(beta: Double, env: GasEnvironment, options: SolverOptions) {
        var goalSum = [Vector2](repeating: .zero, count: vertexCount)
        var goalCount = [Int](repeating: 0, count: vertexCount)
        var goalWeight = [Double](repeating: 0, count: vertexCount)
        // 环形扇区共用整环簇（决策47）：缩放比与s_key必须按全部扇区的面积之和算，否则每个扇区都用自己的比例去缩放整环，
        // 扇区面积悬殊时（treble：主体0.05 m²对四个0.005 m²的薄片）六个互相矛盾的整环目标在第一子步就把环撕开（本机复现）。
        var tubeGoalSum = 0.0, tubeRestSum = 0.0, tubeSKeySum = 0.0, tubeCount = 0
        for (ci, region) in regions.enumerated() where region.volumeModel == .tube {
            let aGoal = region.targetArea ?? region.equilibriumArea(perimeterNow: max(region.perimeter, 1e-9), areaNow: max(region.area, 1e-9),
                                                                    env: env, law: law, tensionScale: options.tensionScale)
            tubeGoalSum += max(aGoal, region.deflatedArea)
            tubeRestSum += restAreas[ci]
            if let kf = keyframeSet, ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 {
                tubeSKeySum += KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: max(aGoal, region.deflatedArea)) * restAreas[ci]
            }
            tubeCount += 1
        }
        for (ci, region) in regions.enumerated() {
            let ids = region.clusterIDs
            // 结口刚度倍率只在气嘴接近未拉伸状态时生效（λ≤1），λ到2时退回1：鼓起的脖子只是膜，
            // 保持4倍刚度会与主体边上限在共享角点上拉锯（0.2 atm下角点抖动到3.8 m/s，本机复现）
            var w = region.shapeMatchingStiffnessScale
            if w > 1 {
                let fade = min(max(2.0 - region.lambdaMean, 0.0), 1.0)
                w = 1.0 + (w - 1.0) * fade
            }
            let aGoal: Double
            if let t = region.targetArea {
                aGoal = t
            } else if region.isThroat {
                aGoal = region.deflatedArea
            } else {
                aGoal = region.equilibriumArea(perimeterNow: max(region.perimeter, 1e-9), areaNow: max(region.area, 1e-9),
                                               env: env, law: law, tensionScale: options.tensionScale)
            }
            // 目标形状：有关键形态时按面积表反查s_key并插值（长度随面积开方，所以在面积表上反查）；否则参考形状按面积比开方缩放
            var scale = 1.0
            var sKey = 0.0
            var useKeyframes = false
            if let kf = keyframeSet, ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 {
                useKeyframes = true
                sKey = region.volumeModel == .tube && tubeRestSum > 0
                    ? tubeSKeySum / tubeRestSum
                    : KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: max(aGoal, region.deflatedArea))
            } else if region.volumeModel == .tube && tubeRestSum > 0 {
                scale = (tubeGoalSum / tubeRestSum).squareRoot()
            } else {
                scale = (max(aGoal, region.deflatedArea) / restAreas[ci]).squareRoot()
            }
            _ = tubeCount
            @inline(__always) func goalRest(_ i: Int) -> Vector2 {
                useKeyframes ? keyframeSet!.position(i, s: sKey) : restPositions[i]
            }
            var mSum = 0.0
            var c = Vector2.zero
            var q0 = Vector2.zero
            for i in ids {
                let m = masses[i]
                mSum += m
                c += positions[i] * m
                q0 += goalRest(i) * m
            }
            c *= 1.0 / mSum
            q0 *= 1.0 / mSum
            var a11 = 0.0, a12 = 0.0, a21 = 0.0, a22 = 0.0
            for i in ids {
                let p = positions[i] - c
                let q = (goalRest(i) - q0) * scale
                let m = masses[i]
                a11 += m * p.x * q.x
                a12 += m * p.x * q.y
                a21 += m * p.y * q.x
                a22 += m * p.y * q.y
            }
            let ang = atan2(a21 - a12, a11 + a22)
            let cs = cos(ang)
            let sn = sin(ang)
            for i in ids {
                let q = (goalRest(i) - q0) * scale
                let g = Vector2(x: c.x + cs * q.x - sn * q.y, y: c.y + sn * q.x + cs * q.y)
                goalSum[i] += g
                goalCount[i] += 1
                goalWeight[i] = max(goalWeight[i], w)
            }
        }
        // 打结时两个结顶点的目标取平均：参考形状里它们相距12 mm，各自的目标会把被钉在一起的结顶点往两边拉，
        // 再由打结约束合回来，在共享角点上形成每子步的拉锯（0.2 atm下角点抖到约4 m/s，本机复现）
        if isTied, let nz = nozzle, goalCount[nz.knotA] > 0, goalCount[nz.knotB] > 0 {
            let ga = goalSum[nz.knotA] * (1.0 / Double(goalCount[nz.knotA]))
            let gb = goalSum[nz.knotB] * (1.0 / Double(goalCount[nz.knotB]))
            let g = (ga + gb) * 0.5
            goalSum[nz.knotA] = g
            goalSum[nz.knotB] = g
            goalCount[nz.knotA] = 1
            goalCount[nz.knotB] = 1
        }
        var disp = [Vector2](repeating: .zero, count: vertexCount)
        var momentum = Vector2.zero
        var mTotal = 0.0
        for i in 0..<vertexCount where goalCount[i] > 0 {
            let goal = goalSum[i] * (1.0 / Double(goalCount[i]))
            let d = (goal - positions[i]) * min(beta * goalWeight[i], 1.0)
            disp[i] = d
            momentum += d * masses[i]
            mTotal += masses[i]
        }
        if mTotal <= 0 { return }
        if options.removeShapeMatchingSpin {
            // 连转动分量一起扣（决策88）：只扣平移时，持续偏心的形变会逐子步注入角动量，按压时气球自旋。
            // 扣完要对全部顶点施加：刚体分量会让原本没有目标的顶点也带上位移，只给有目标的顶点施加就等于没扣干净。
            removeRigidComponent(&disp)
            for i in 0..<vertexCount { positions[i] += disp[i] }
            return
        }
        let shift = momentum * (1.0 / mTotal)
        for i in 0..<vertexCount where goalCount[i] > 0 {
            positions[i] += disp[i] - shift
        }
    }

    /// 打结约束：结顶点对零距离（质量加权投影到共同点），并把两者的速度并成质量加权平均（共享粒子语义）。
    /// 只合位置不合速度时，膜边每子步把结顶点拉开半毫米再被投影合回，速度读数会留下约0.1 m/s的伪抖动。属固定顺序中的附着约束位。
    public func projectKnot(dt: Double) {
        guard isTied, let nz = nozzle else { return }
        let a = nz.knotA, b = nz.knotB
        let ma = masses[a], mb = masses[b]
        let target = (positions[a] * ma + positions[b] * mb) * (1.0 / (ma + mb))
        if dt > 0 {
            let va = (positions[a] - previousPositions[a]) * (1.0 / dt)
            let vb = (positions[b] - previousPositions[b]) * (1.0 / dt)
            let vMean = (va * ma + vb * mb) * (1.0 / (ma + mb))
            previousPositions[a] = target - vMean * dt
            previousPositions[b] = target - vMean * dt
            // 在endSubstep之后调用时velocities已回算完成，同步改写
            velocities[a] = vMean
            velocities[b] = vMean
        }
        positions[a] = target
        positions[b] = target
    }

    /// 均匀张力virial压差读数与腔平均拉伸比。
    func updateVirialPressure(options: SolverOptions) {
        for region in regions {
            let p = regionPerimeter(region)
            region.perimeter = p
            let lam = region.perimeter0 > 0 ? p / region.perimeter0 : 1.0
            region.lambdaMean = lam
            region.virialPressure = lam > 1.0 ? tension(lam, options: options) * p / max(region.area, 1e-9) : 0.0
        }
    }

    // MARK: - 渲染读数

    /// 逐顶点拉伸比：取所属区域平均λ；喉道区靠近共享角点的3个顶点向相邻腔的λ线性过渡（Q25）；做λ_max截断。
    public func lambdaPerVertex() -> [Double] {
        var out = [Double](repeating: 1.0, count: vertexCount)
        var regionLambda = regions.map { min($0.lambdaMean, law.lambdaMax) }
        // 喉道区用目标λ（施加压差对应）更平滑；无目标时用实际均值
        for (ci, region) in regions.enumerated() where region.isThroat {
            if let aT = region.targetArea, region.deflatedArea > 0 {
                regionLambda[ci] = min((aT / region.deflatedArea).squareRoot(), law.lambdaMax)
            }
        }
        for i in 0..<vertexCount {
            let ri = regionOfVertex[i]
            out[i] = ri >= 0 ? regionLambda[ri] : 1.0
        }
        for (ci, region) in regions.enumerated() where region.isThroat {
            let ids = region.vertexIDs
            // 找出与腔共享的角点及其所属腔
            var corners: [(vertex: Int, chamber: Int)] = []
            for v in ids {
                for (cj, other) in regions.enumerated() where cj != ci && !other.isThroat {
                    if other.vertexIDs.contains(v) { corners.append((v, cj)) }
                }
            }
            for (corner, chamber) in corners {
                let lamC = regionLambda[chamber]
                let lamT = regionLambda[ci]
                out[corner] = lamC
                var forward = corner, backward = corner
                for step in 1...2 {
                    let w = Double(step) / 3.0
                    forward = nextVertex[forward]
                    backward = prevVertex[backward]
                    for v in [forward, backward] {
                        if ids.contains(v) && regionOfVertex[v] == ci {
                            out[v] = lamC * (1.0 - w) + lamT * w
                        }
                    }
                }
            }
        }
        return out
    }
}

// ===== Sources/BalloonCore/Transition.swift =====

/// 标量线性过渡（Q20、Q21）：从`from`到`to`按`duration`秒线性变化；`duration`为0时立即到位。
public struct LinearTransition: Equatable, Sendable {
    public var from: Double
    public var to: Double
    public var duration: Double
    public var elapsed: Double

    public init(value: Double) {
        from = value
        to = value
        duration = 0
        elapsed = 0
    }

    public init(from: Double, to: Double, duration: Double) {
        self.from = from
        self.to = to
        self.duration = max(duration, 0)
        elapsed = 0
    }

    /// 当前值。
    public var value: Double {
        if duration <= 0 { return to }
        let f = min(elapsed / duration, 1.0)
        return from + (to - from) * f
    }

    public var isFinished: Bool { duration <= 0 || elapsed >= duration }

    public mutating func advance(_ dt: Double) {
        if !isFinished { elapsed = min(elapsed + dt, duration) }
    }

    /// 从当前值出发重新设定目标（目标相同则不重启）。
    public mutating func retarget(to newTarget: Double, duration newDuration: Double) {
        if newTarget == to && !isFinished { return }
        if newTarget == to && isFinished { return }
        let current = value
        from = current
        to = newTarget
        duration = max(newDuration, 0)
        elapsed = 0
    }

    /// 立即设为某值。
    public mutating func snap(to v: Double) {
        from = v
        to = v
        duration = 0
        elapsed = 0
    }
}

/// 环境类设置的过渡状态：气压、重力（带符号大小）、柔软程度、介质密度。介质种类切换时密度线性过渡（算法设计5.4）。
public struct EnvironmentTransition: Equatable, Sendable {
    public var pressure: LinearTransition
    public var gravity: LinearTransition
    public var softness: LinearTransition
    public var density: LinearTransition

    public init(settings: PhysicsSettings) {
        pressure = LinearTransition(value: settings.ambientPressure)
        gravity = LinearTransition(value: settings.gravity)
        softness = LinearTransition(value: settings.softness)
        density = LinearTransition(value: EnvironmentTransition.mediumDensity(settings))
    }

    static func mediumDensity(_ s: PhysicsSettings) -> Double {
        s.ambientMedium.environmentDensity(pressure: s.ambientPressure, temperature: PhysicsConstants.environmentTemperature)
    }

    /// 设置变化时重定目标；`duration`取有效过渡时长。
    public mutating func retarget(settings: PhysicsSettings) {
        let d = settings.effectiveTransitionDuration
        pressure.retarget(to: settings.ambientPressure, duration: d)
        gravity.retarget(to: settings.gravity, duration: d)
        softness.retarget(to: settings.softness, duration: d)
        density.retarget(to: EnvironmentTransition.mediumDensity(settings), duration: d)
    }

    public mutating func advance(_ dt: Double) {
        pressure.advance(dt)
        gravity.advance(dt)
        softness.advance(dt)
        density.advance(dt)
    }

    public var isFinished: Bool {
        pressure.isFinished && gravity.isFinished && softness.isFinished && density.isFinished
    }

    /// 当前有效环境。
    public var environment: GasEnvironment {
        GasEnvironment(pressure: max(pressure.value, 0), density: max(density.value, 0),
                       gravity: Vector2(x: 0, y: -gravity.value))
    }
}

// ===== Sources/BalloonCore/WorldCommand.swift =====

/// 气球形状（与`balloon-assets/manifest.json`的shape键一致）。P1只有程序化圆形几何，其余形状在P2由资产管线提供。
public enum BalloonShape: String, Codable, Sendable, CaseIterable {
    case round
    case heart
    case bunny
    case donut
    case treble
    case notes
    case rabbitCookie = "rabbit-cookie"
}

/// 气球颜色：预设键、sRGB分量[0,1]、透明度与材质。世界只透传给渲染（IF-1）。
/// 透明度按需求4.1.4.2只作用于气球中间部分，轮廓边缘保持不透明，这一分配在渲染层完成。
/// 材质是需求4.1.4.2的四选一（crystal、pearl、metal、matte），P7光照落地前只影响高光强度。
public struct BalloonColor: Equatable, Hashable, Codable, Sendable {
    public var key: String
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double
    public var material: String

    public init(key: String, red: Double, green: Double, blue: Double,
                alpha: Double = 1.0, material: String = "crystal") {
        self.key = key
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
        self.material = material
    }

    /// 缺字段回退到默认值：旧快照与旧配置文件仍可解码。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        red = try c.decode(Double.self, forKey: .red)
        green = try c.decode(Double.self, forKey: .green)
        blue = try c.decode(Double.self, forKey: .blue)
        alpha = try c.decodeIfPresent(Double.self, forKey: .alpha) ?? 1.0
        material = try c.decodeIfPresent(String.self, forKey: .material) ?? "crystal"
    }

    public static let ice = BalloonColor(key: "ice", red: 0xBB / 255.0, green: 0xDD / 255.0, blue: 0xE3 / 255.0)
    public static let rose = BalloonColor(key: "rose", red: 0xE6 / 255.0, green: 0xBB / 255.0, blue: 0xCD / 255.0)
    public static let cream = BalloonColor(key: "cream", red: 0xE3 / 255.0, green: 0xD9 / 255.0, blue: 0xC6 / 255.0)
}

/// 气球编号，由世界分配，单调递增，不复用。
public typealias BalloonID = Int

/// 球皮外力方向（需求方2026-09-15）。
public enum SurfaceForceMode: String, Codable, Sendable, CaseIterable {
    /// 按压：从外向内。
    case press
    /// 拉扯：从内向外。
    case pull
}

/// 充放气模式。
public enum InflateMode: String, Codable, Sendable, CaseIterable {
    /// 充气一次（按单次充气量与平滑时长）。
    case once
    /// 标准充气（过渡）。
    case toStandard
    /// 完全充气到极限（过渡；刚体模式下禁用）。
    case toMax
    /// 放气一次。
    case deflateOnce
    /// 完全放气到未充气（过渡）。
    case toEmpty
}

/// UI层与IPC层向世界发出的命令。UI不得绕过命令直接改状态（开发指引10.1）。
public enum WorldCommand: Equatable, Codable, Sendable {
    case addBalloon(shape: BalloonShape, color: BalloonColor, count: Int)
    /// 从上次退出保存的世界快照恢复一只气球（P5持久化，架构4.3；IF-2）。
    /// `fill`是总气量相对标准状态的比例，与顶点数无关，换资产版本后仍可用；`position`是质心的目标世界坐标。
    case restoreBalloon(shape: BalloonShape, color: BalloonColor, position: Vector2, fill: Double,
                        species: GasSpecies, tied: Bool, autoInflating: Bool, layer: BalloonLayer)
    case removeBalloon(id: BalloonID)
    /// `cursor`为「鼠标位置」充放气所需的世界坐标；其他位置模式忽略。
    case inflate(id: BalloonID, mode: InflateMode, cursor: Vector2?)
    case setGas(id: BalloonID, species: GasSpecies)
    case setNextGas(species: GasSpecies)
    /// 按住持续充放气（需求方2026-09-16，IF-3）：按下时开始、松开时结束，速率为每0.5 s一次「单次充气量」。
    /// 与`inflate(mode:.once)`的区别是它是连续的：每帧按实际时长加量，不再是一步一跳。
    case inflateHoldBegin(id: BalloonID, deflate: Bool, cursor: Vector2?)
    /// 按住期间切换充放气方向（shift的按下与松开）。
    case inflateHoldSet(deflate: Bool)
    case inflateHoldEnd
    case autoInflate(id: BalloonID, on: Bool)
    case openNozzle(id: BalloonID)
    case tieNozzle(id: BalloonID)
    /// 按压或拉扯球皮：在光标最近的球皮处施加一片外力，整体自平衡（净力与净力矩为零）使气球不因此移动。
    case surfaceForceBegin(id: BalloonID, worldPoint: Vector2, mode: SurfaceForceMode, boosted: Bool)
    case surfaceForceMove(worldPoint: Vector2)
    /// 手势进行中改方向或加力（需求方2026-09-15：按住左键期间按下或松开shift切换按压与拉扯，option切换加力）。
    /// 不重开手势：受力面与斜坡进度都保留，只换方向与力度倍率（决策85）。
    case surfaceForceSet(mode: SurfaceForceMode, boosted: Bool)
    case surfaceForceEnd
    case grabBegin(id: BalloonID, worldPoint: Vector2)
    case grabMove(worldPoint: Vector2)
    case grabEnd
    case dragBegin(id: BalloonID, worldPoint: Vector2)
    case dragMove(worldPoint: Vector2)
    case dragEnd
    case pin(id: BalloonID, worldPoint: Vector2)
    case unpin(id: BalloonID)
    case connect(idA: BalloonID, idB: BalloonID)
    case connectToWindow(id: BalloonID, windowID: Int, localPoint: Vector2)
    case bindForever(ids: [BalloonID])
    case disconnect(id: BalloonID)
    case setColor(id: BalloonID, color: BalloonColor)
    /// 设置整包更新（由`SettingsStore`换算后传入）；环境类字段变化触发过渡，其余立即生效。
    case applySettings(PhysicsSettings)
    /// 登记某形状的`balloonmesh`资产；之后`addBalloon`该形状用资产几何（未登记的形状退回程序化圆形）。
    case registerMesh(BalloonMeshAsset)
    case pause
    case resume
    case selectionChanged(ids: [BalloonID])
}

public extension BalloonColor {
    /// 出厂预设颜色（P5「颜色配置」的初始内容；用户可增删改）。
    static let presets: [BalloonColor] = [.ice, .rose, .cream]
}

public extension BalloonShape {
    /// 菜单与设置里显示的名称。
    var displayName: String {
        switch self {
        case .round: return "圆形"
        case .heart: return "心形"
        case .bunny: return "兔子"
        case .donut: return "甜甜圈"
        case .treble: return "高音谱号"
        case .notes: return "音符"
        case .rabbitCookie: return "兔子饼干"
        }
    }
}

public extension GasSpecies {
    /// 用户可选的内容物（需求4.1.3「更换气体」二级菜单）。
    static let selectable: [GasSpecies] = [.air, .helium, .hydrogen, .carbonDioxide, .liquidWater]

    var displayName: String {
        switch self {
        case .air: return "地球大气（空气）"
        case .helium: return "氦气"
        case .hydrogen: return "氢气"
        case .carbonDioxide: return "二氧化碳"
        case .liquidWater: return "液体水"
        }
    }
}

// ===== Sources/BalloonCore/WorldSnapshot.swift =====

/// 气嘴框架（渲染结口装饰与喷流方向用）。
public struct NozzleSnapshot: Equatable, Sendable {
    /// 结顶点对中点，米。
    public var base: SIMD2<Float>
    /// 结中点指向唇中点的单位向量。
    public var axis: SIMD2<Float>
    /// 是否打结。
    public var isTied: Bool
    /// 唇顶点对距离，米。
    public var lipWidth: Float

    public init(base: SIMD2<Float>, axis: SIMD2<Float>, isTied: Bool, lipWidth: Float) {
        self.base = base
        self.axis = axis
        self.isTied = isTied
        self.lipWidth = lipWidth
    }
}

/// 本帧与窗口或边界接触的顶点及外法向，渲染阶段据此对顶点做窗口矩形外投影（开发指引3.2第12条）。
public struct ContactNormalSnapshot: Equatable, Sendable {
    public var vertex: Int
    public var normal: SIMD2<Float>
    /// 接触的窗口编号；边界接触为nil。
    public var windowID: Int?

    public init(vertex: Int, normal: SIMD2<Float>, windowID: Int?) {
        self.vertex = vertex
        self.normal = normal
        self.windowID = windowID
    }
}

/// 单只气球的渲染与UI快照。不可变值类型，米，世界坐标。
public struct BalloonSnapshot: Equatable, Sendable {
    public var id: BalloonID
    public var shape: BalloonShape
    public var color: BalloonColor
    public var layer: BalloonLayer
    /// 外环顶点（逆时针）。带孔形状的孔环顶点接在后面，分段见`loopSizes`。
    public var vertices: [SIMD2<Float>]
    /// 各环的顶点数（外环在前，孔环在后；单环形状为[顶点数]）。命中测试要用它把孔挖掉（10.1 v1.2）。
    public var loopSizes: [Int]
    /// 逐顶点拉伸比（喉道两侧各3个顶点线性插值，已做λ_max截断）。
    public var lambdaPerVertex: [Float]
    /// 各区域形态参数s_key∈[-1,1]（-1未充气、0标准、1极限）。
    public var regionShape: [Float]
    public var nozzle: NozzleSnapshot
    public var contactNormals: [ContactNormalSnapshot]
    public var isSelected: Bool
    public var isGrabbed: Bool
    public var isPinned: Bool
    public var isAutoInflating: Bool
    /// 显示用平衡压差（气嘴所连腔），Pa。
    public var pressureDeltaPa: Double
    /// 总气体摩尔数（UI启用状态判断用）。
    public var totalMoles: Double
    /// 总气量相对标准状态的比例（IF-2）：持久化存它而不是摩尔数，换资产版本或尺寸倍率后仍然可用。
    public var fillRatio: Double
    /// 主要内容物种（摩尔数最大者；只有液体时为液态水）。
    public var dominantSpecies: GasSpecies
    /// 顶点算术中心。
    public var centroid: SIMD2<Float>

    /// 逐字段构造（IF-2）：世界自己构造快照不需要它，渲染与光照的单元测试要能造出可控的输入。
    public init(id: BalloonID, shape: BalloonShape, color: BalloonColor, layer: BalloonLayer,
                vertices: [SIMD2<Float>], loopSizes: [Int], lambdaPerVertex: [Float], regionShape: [Float],
                nozzle: NozzleSnapshot, contactNormals: [ContactNormalSnapshot],
                isSelected: Bool, isGrabbed: Bool, isPinned: Bool, isAutoInflating: Bool,
                pressureDeltaPa: Double, totalMoles: Double, fillRatio: Double,
                dominantSpecies: GasSpecies, centroid: SIMD2<Float>) {
        self.id = id
        self.shape = shape
        self.color = color
        self.layer = layer
        self.vertices = vertices
        self.loopSizes = loopSizes
        self.lambdaPerVertex = lambdaPerVertex
        self.regionShape = regionShape
        self.nozzle = nozzle
        self.contactNormals = contactNormals
        self.isSelected = isSelected
        self.isGrabbed = isGrabbed
        self.isPinned = isPinned
        self.isAutoInflating = isAutoInflating
        self.pressureDeltaPa = pressureDeltaPa
        self.totalMoles = totalMoles
        self.fillRatio = fillRatio
        self.dominantSpecies = dominantSpecies
        self.centroid = centroid
    }
}

/// 连接快照。
public struct ConnectionSnapshot: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case rubberBandBalloon
        case rubberBandWindow
    }
    public var kind: Kind
    public var balloonA: BalloonID
    public var balloonB: BalloonID?
    public var windowID: Int?
    public var endpointA: SIMD2<Float>
    public var endpointB: SIMD2<Float>
    /// 当前是否施力（窗口不在追踪列表时保留连接但不施力，Q10）。
    public var isActive: Bool

    /// 逐字段构造（IF-2）：单元测试要能造可控的连接快照。
    public init(kind: Kind, balloonA: BalloonID, balloonB: BalloonID?, windowID: Int?,
                endpointA: SIMD2<Float>, endpointB: SIMD2<Float>, isActive: Bool) {
        self.kind = kind
        self.balloonA = balloonA
        self.balloonB = balloonB
        self.windowID = windowID
        self.endpointA = endpointA
        self.endpointB = endpointB
        self.isActive = isActive
    }
}

/// 「永远在一起」共享气嘴粒子快照。
public struct SharedNozzleNodeSnapshot: Equatable, Sendable {
    public var members: [BalloonID]
    public var position: SIMD2<Float>
}

/// 世界快照：物理线程每tick产出一份，渲染与UI只读。
public struct WorldSnapshot: Equatable, Sendable {
    public var tick: Int
    public var simTime: Double
    public var balloons: [BalloonSnapshot]
    public var connections: [ConnectionSnapshot]
    public var sharedNozzleNodes: [SharedNozzleNodeSnapshot]
    public var isPaused: Bool
    /// 有效时间倍率（子步数触顶时低于设置值）。
    public var effectiveTimeScale: Double
    /// 本tick物理耗时，秒（性能监视用，不影响确定性）。
    public var stepDuration: Double
    /// 逐字段构造（IF-2）：世界自己构造快照不需要它，界面与菜单的单元测试要能造可控输入。
    public init(tick: Int, simTime: Double, balloons: [BalloonSnapshot], connections: [ConnectionSnapshot],
                sharedNozzleNodes: [SharedNozzleNodeSnapshot], isPaused: Bool,
                effectiveTimeScale: Double, stepDuration: Double) {
        self.tick = tick
        self.simTime = simTime
        self.balloons = balloons
        self.connections = connections
        self.sharedNozzleNodes = sharedNozzleNodes
        self.isPaused = isPaused
        self.effectiveTimeScale = effectiveTimeScale
        self.stepDuration = stepDuration
    }

}

// ===== scripts/dev/harness_main.swift =====

// 参考试验驱动程序：编译进合并文件后作为`main`运行，把A到E的结果以JSON写到标准输出。
// 参数：要运行的试验字母，如 `A B C`；不给则全跑。`--time` 额外输出每个试验耗时。

struct HarnessOutput: Encodable {
    var fps: Double
    var substeps: Int
    var dtSubstep: Double
    var swiftVersion: String
    var A: ReferenceExperiments.ResultA?
    var B: ReferenceExperiments.ResultB?
    var C: ReferenceExperiments.ResultC?
    var D: [ReferenceExperiments.ResultD]?
    var E: [ReferenceExperiments.ResultE]?
    var elapsedSeconds: [String: Double]
    var derived: [String: Double]
}

func nowSeconds() -> Double {
    Double(DispatchTime.now().uptimeNanoseconds) / 1e9
}

func runHarness() {
    let args = CommandLine.arguments.dropFirst()
    let wanted = Set(args.filter { !$0.hasPrefix("--") }.map { $0.uppercased() })
    let all = wanted.isEmpty
    var out = HarnessOutput(
        fps: ReferenceExperiments.fps,
        substeps: ReferenceExperiments.substeps,
        dtSubstep: ReferenceExperiments.dt,
        swiftVersion: "unknown",
        elapsedSeconds: [:],
        derived: [:]
    )
    let d = DerivedDefaults.derive(law: .calibrated, lambdaStd: BalloonCalibration.lambdaStd)
    out.derived = [
        "standardVolume": d.standardVolume, "unstretchedRadius": d.unstretchedRadius,
        "standardOverpressure": d.standardOverpressure, "standardMoles": d.standardMoles,
        "maxVolume": d.maxVolume, "maxOverpressureReference": d.maxOverpressureReference, "maxMoles": d.maxMoles,
        "singleInflateVolume": d.singleInflateVolume, "singleDeflateVolume": d.singleDeflateVolume,
        "skinLeakRate": d.skinLeakRate, "nozzleLeakRate": d.nozzleLeakRate, "autoInflateRate": d.autoInflateRate,
        "overInflationRecoveryRateAt100": d.overInflationRecoveryRateAt100,
        "pressurePeakLambda": d.pressurePeak.lambda, "pressurePeak": d.pressurePeak.pressure,
        "pressureDipLambda": d.pressureDip.lambda, "pressureDip": d.pressureDip.pressure,
        "lambdaStd": BalloonCalibration.lambdaStd, "lambdaMax": BalloonCalibration.lambdaMax,
        "t0": BalloonCalibration.unstretchedThickness,
    ]
    #if swift(>=6.0)
    out.swiftVersion = "6.x"
    #elseif swift(>=5.10)
    out.swiftVersion = "5.10"
    #else
    out.swiftVersion = "<5.10"
    #endif

    func timed<T>(_ name: String, _ body: () -> T) -> T {
        let t0 = nowSeconds()
        let r = body()
        out.elapsedSeconds[name] = nowSeconds() - t0
        return r
    }
    if all || wanted.contains("A") { out.A = timed("A") { ReferenceExperiments.experimentA() } }
    if all || wanted.contains("B") { out.B = timed("B") { ReferenceExperiments.experimentB() } }
    if all || wanted.contains("C") { out.C = timed("C") { ReferenceExperiments.experimentC() } }
    if all || wanted.contains("D") { out.D = timed("D") { ReferenceExperiments.experimentD() } }
    if all || wanted.contains("E") { out.E = timed("E") { ReferenceExperiments.experimentE() } }

    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    enc.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
    do {
        let data = try enc.encode(out)
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write("\n".data(using: .utf8)!)
    } catch {
        FileHandle.standardError.write("encode failed: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}

runHarness()
