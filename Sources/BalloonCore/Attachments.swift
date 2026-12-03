import Foundation

/// 软附着锚：气球边界顶点的固定归一化权重和。权重在附着瞬间由光标到各顶点的距离按高斯核确定，
/// 之后不变，因此锚点随气球形变与转动一起运动，等价于「刚体框架局部坐标」但天然跟随形变（算法设计5.8）。
public struct SoftAnchor: Equatable, Codable, Sendable {
    public var weights: [Double]

    public init(weights: [Double]) {
        self.weights = weights
    }

    /// 由世界点构造：σ = `sigmaFraction`×等效半径，权重归一化。
    /// `bySkinLength` weights each vertex by its share of outline length as well (resolution independent).
    public static func make(balloon: SoftBalloon, worldPoint: Vector2, sigmaFraction: Double = 0.3,
                            bySkinLength: Bool = false) -> SoftAnchor {
        let n = balloon.vertexCount
        var areaSum = 0.0
        areaSum = balloon.solverRegionAreaSum
        let radius = max((areaSum / Double.pi).squareRoot(), 1e-3)
        let sigma = max(sigmaFraction * radius, 1e-3)
        var w = [Double](repeating: 0, count: n)
        var sum = 0.0
        // A holed body is held by its outer loop only. Straight-line distance
        // crosses the ring, so near the inner edge most of the weight fell on
        // hole vertices and the hand pulled the hole loop itself.
        let held = balloon.loopRanges.count > 1 ? balloon.loopRanges[0] : (start: 0, count: n)
        for i in held.start..<(held.start + held.count) {
            let d2 = balloon.solverPositions[i].distance(to: worldPoint)
            var v = exp(-0.5 * d2 * d2 / (sigma * sigma))
            if bySkinLength { v *= skinLength(balloon: balloon, held: held, vertex: i) }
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

    /// Half the outline length of the two edges at `vertex` within the loop `held`.
    static func skinLength(balloon: SoftBalloon, held: (start: Int, count: Int), vertex i: Int) -> Double {
        let x = balloon.solverPositions, k = i - held.start
        let prev = x[held.start + (k + held.count - 1) % held.count], next = x[held.start + (k + 1) % held.count]
        return 0.5 * (x[i].distance(to: prev) + x[i].distance(to: next))
    }

    /// The grip of `make`, re-weighted as little as possible so that it holds the touched point
    /// itself: the weights minimise the relative entropy to the Gaussian grip subject to their
    /// weighted mean being `worldPoint` (w_i ∝ g_i·exp(λ·(x_i − p)), λ by Newton on a convex
    /// function). The grip stays where the hand is and still covers the whole body for a click in
    /// the middle, but its mean is the clicked point, so the held material starts exactly under the
    /// cursor and moves with the membrane (it is a fixed combination of outline vertices).
    /// `bySkinLength` multiplies the prior by each vertex's share of outline length, so a densely
    /// sampled stretch (the NC7 neck) is not gripped harder than the same length elsewhere.
    /// `residual` is the part of the point the grip cannot reach (only for a point outside the held
    /// outline's convex hull); there the Gaussian grip of `make` is returned unchanged.
    public static func makeHolding(balloon: SoftBalloon, worldPoint p: Vector2, sigmaFraction: Double = 0.3,
                                   bySkinLength: Bool = false) -> (anchor: SoftAnchor, residual: Vector2) {
        let n = balloon.vertexCount
        let radius = max((balloon.solverRegionAreaSum / Double.pi).squareRoot(), 1e-3)
        let sigma = max(sigmaFraction * radius, 1e-3)
        let held = balloon.loopRanges.count > 1 ? balloon.loopRanges[0] : (start: 0, count: n)
        let fallback = { () -> (anchor: SoftAnchor, residual: Vector2) in
            let a = make(balloon: balloon, worldPoint: p, sigmaFraction: sigmaFraction, bySkinLength: bySkinLength)
            return (a, p - a.position(in: balloon))
        }
        guard held.count >= 3 else { return fallback() }
        let x = balloon.solverPositions
        // Offsets in units of sigma keep the Newton system well scaled.
        var d = [Vector2](repeating: .zero, count: held.count)
        var logPrior = [Double](repeating: 0, count: held.count)
        for k in 0..<held.count {
            let i = held.start + k
            d[k] = (x[i] - p) * (1.0 / sigma)
            logPrior[k] = -0.5 * d[k].lengthSquared
            if bySkinLength { logPrior[k] += Foundation.log(Swift.max(skinLength(balloon: balloon, held: held, vertex: i), 1e-12)) }
        }
        var w = [Double](repeating: 0, count: held.count)
        // F(λ) = log Σ g_k exp(λ·d_k); ∇F = weighted mean of d; ∇²F = its covariance.
        func evaluate(_ lam: Vector2) -> (f: Double, g: Vector2, xx: Double, xy: Double, yy: Double) {
            var m = -Double.infinity
            for k in 0..<held.count { w[k] = logPrior[k] + lam.dot(d[k]); m = Swift.max(m, w[k]) }
            var z = 0.0, g = Vector2.zero, sxx = 0.0, sxy = 0.0, syy = 0.0
            for k in 0..<held.count {
                let e = Foundation.exp(w[k] - m)
                w[k] = e; z += e; g += d[k] * e
                sxx += e * d[k].x * d[k].x; sxy += e * d[k].x * d[k].y; syy += e * d[k].y * d[k].y
            }
            for k in 0..<held.count { w[k] /= z }
            g = g * (1.0 / z)
            return (m + Foundation.log(z), g, sxx / z - g.x * g.x, sxy / z - g.x * g.y, syy / z - g.y * g.y)
        }
        var lam = Vector2.zero
        var cur = evaluate(lam)
        for _ in 0..<60 where cur.g.length > 1e-9 {
            let xx = cur.xx + 1e-12, yy = cur.yy + 1e-12, det = xx * yy - cur.xy * cur.xy
            var step = det > 0 && det.isFinite
                ? Vector2(x: -(yy * cur.g.x - cur.xy * cur.g.y) / det, y: -(xx * cur.g.y - cur.xy * cur.g.x) / det)
                : cur.g * -1.0
            if step.dot(cur.g) >= 0 { step = cur.g * -1.0 }
            var t = 1.0, accepted = false
            for _ in 0..<50 {
                let trial = evaluate(lam + step * t)
                if trial.f.isFinite, trial.f <= cur.f + 1e-4 * t * cur.g.dot(step) {
                    lam += step * t; cur = trial; accepted = true; break
                }
                t *= 0.5
            }
            if !accepted { break }
        }
        // Not reachable to 0.1 mm: the point is outside the outline's hull. Keep the plain grip.
        guard cur.g.length * sigma < 1e-4 else { return fallback() }
        _ = evaluate(lam)
        var weights = [Double](repeating: 0, count: n)
        for k in 0..<held.count { weights[held.start + k] = w[k] }
        let anchor = SoftAnchor(weights: weights)
        return (anchor, p - anchor.position(in: balloon))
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
        for i in 0..<weights.count where weights[i] != 0 { p += balloon.solverPositions[i] * weights[i] }
        return p
    }

    public func velocity(in balloon: SoftBalloon) -> Vector2 {
        var v = Vector2.zero
        for i in 0..<weights.count where weights[i] != 0 { v += balloon.solverVelocities[i] * weights[i] }
        return v
    }

    /// Σ w_i²/m_i（约束分母）。
    public func inverseMassSum(in balloon: SoftBalloon) -> Double {
        var s = 0.0
        for i in 0..<weights.count where weights[i] != 0 { s += weights[i] * weights[i] / balloon.solverMasses[i] }
        return s
    }

    /// 沿方向`dir`以乘子`lambda`位移（Δp_i = w_i/m_i·λ·dir）。
    public func apply(lambda: Double, direction dir: Vector2, to balloon: SoftBalloon) {
        for i in 0..<weights.count where weights[i] != 0 {
            balloon.displace(vertex: i, by: dir * (lambda * weights[i] / balloon.solverMasses[i])); guard balloon.provenanceFailureReason == nil else { return }
        }
    }
}

/// 点附着（抓住、贴住）：锚点硬约束到目标点；单点约束不锁定转动（Q23）。
public struct PointAttachment: Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case grab
        case pin
    }
    public var balloonID: BalloonID
    public var kind: Kind
    /// 抓取修正里「按锚点权重局部施加」的比例（决策130）。0为纯整体平移（旧行为）。
    public static var grabLocalFraction: Double = 0.5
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
        guard balloon.provenanceFailureReason == nil else { return }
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
            // 抓住不带转动（决策90）：带转动的刚体响应会与「被按出的凹坑改变最佳刚体拟合」形成传送带，
            // 抓取每子步补偿一点转动，按住不放时气球绕锚点越转越远（本机实测4 s转出0.6 rad）。
            //
            // 但**纯整体平移意味着拖拽根本不产生形变**，也就谈不上气体转移：拖住一只兔耳往下拽，
            // 整只球原样跟着走，另一只耳朵不会被撑大反而看着在缩（需求方多次反馈）。
            // 这里把修正拆成两份（决策130）：一份仍是整体平移，一份按锚点的高斯权重局部施加。
            // 于是被抓的那一点精确跟手、远处只跟一部分，球被拉长，面积约束再把体积挤到别处去。
            let local = Swift.min(Swift.max(PointAttachment.grabLocalFraction, 0.0), 1.0)
            let bodyShare = e * (1.0 - local)
            var wMax = 0.0
            if local > 0 { for w in anchor.weights where w > wMax { wMax = w } }
            for i in 0..<balloon.vertexCount {
                var d = bodyShare
                if local > 0, wMax > 0 {
                    d += e * (local * Swift.min(anchor.weights[i] / wMax, 1.0))
                }
                balloon.displace(vertex: i, by: d); guard balloon.provenanceFailureReason == nil else { return }
                if teleport { balloon.shiftPrevious(vertex: i, by: d); guard balloon.provenanceFailureReason == nil else { return } }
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
            mass += balloon.solverMasses[i]
            com += balloon.solverPositions[i] * balloon.solverMasses[i]
        }
        if mass <= 0 { return }
        com *= 1.0 / mass
        var inertia = 0.0
        for i in 0..<n { inertia += balloon.solverMasses[i] * (balloon.solverPositions[i] - com).lengthSquared }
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
            let spin = (balloon.solverPositions[i] - com).perpendicular * omega
            let d = delta + spin
            balloon.displace(vertex: i, by: d); guard balloon.provenanceFailureReason == nil else { return }
            if asTeleport {
                balloon.shiftPrevious(vertex: i, by: d); guard balloon.provenanceFailureReason == nil else { return }
            } else if spinAsTeleport {
                balloon.shiftPrevious(vertex: i, by: spin); guard balloon.provenanceFailureReason == nil else { return }
            }
        }
    }
}

/// 橡皮筋（Q28）：单向距离约束，超过自然长度才起作用；刚度k（N/m）作为XPBD柔度1/k。
public struct RubberBand: Equatable, Codable, Sendable {
    public enum Endpoint: Equatable, Codable, Sendable {
        case balloon(BalloonID)
        /// 窗口局部坐标：相对窗口矩形原点的偏移（米）。
        case window(id: Int, localOffset: Vector2)
    }
    public var id: Int
    public var balloonA: BalloonID
    public var endpoint: Endpoint
    public var restLength: Double
    public var stiffness: Double
    public var windowEdgeAnchor: WindowEdgeAnchor? = nil

    /// 投影一根橡皮筋。`pB`为另一端世界坐标（气球端由调用方给出锚），`anchorB`/`balloonB`为nil时另一端视为无限质量（窗口）。
    public func project(balloonA a: SoftBalloon, anchorA: SoftAnchor, balloonB b: SoftBalloon?, anchorB: SoftAnchor?,
                        fixedPoint: Vector2?, dt: Double) {
        guard a.provenanceFailureReason == nil, b?.provenanceFailureReason == nil else { return }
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
        guard a.provenanceFailureReason == nil else { return }
        if let b, let anchorB { anchorB.apply(lambda: -lambda, direction: n, to: b) }
    }
}

/// 橡皮筋的珠子链（决策150）：让连接线有重量、会垂坠、会滞后与摆动。
///
/// **v1是单向的**：珠子受重力与阻尼、被两端锚点牵着走，但**不反过来推气球**。
/// 于是没有橡皮筋的世界逐位不变，有橡皮筋的世界气球轨迹也逐位不变，需求方可以先只评观感；
/// 绳重要不要压住气球（氦气球尤其明显）留作后续开关。也因此它在`endFrame`里每帧推进一次，
/// 不进子步的约束顺序——这样「不影响气球」是结构上成立的，不需要靠论证。
///
/// 珠子之间是**单向**距离约束（只在拉长时投影），与`RubberBand.project`同一口径：绳子可以松、不能抻长。
/// 段长上限取`restLength * (1 + slack) / (count + 1)`，`slack`就是垂坠量的来源——
/// 自然长度取的是建连那一刻的两端距离（见`PhysicsWorld.connectBalloons`），不给富余的话新建出来是绷直的。
public final class RopeChain: Codable {
    /// 中间珠子的世界坐标，不含两端锚点。
    public private(set) var beads: [Vector2]
    private var previous: [Vector2]

    public init(count: Int, from a: Vector2, to b: Vector2) {
        let n = Swift.max(count, 1)
        var pts: [Vector2] = []
        pts.reserveCapacity(n)
        for k in 1...n {
            let t = Double(k) / Double(n + 1)
            pts.append(a + (b - a) * t)
        }
        beads = pts
        previous = pts
    }

    func translateAfterDisplayRemoval(by delta: Vector2) {
        for i in beads.indices {
            beads[i] += delta
            previous[i] += delta
        }
    }

    /// 推进一帧。`retentionPerSecond`是每秒速度保留率（与气球的空气阻尼同一口径）。
    public func step(anchorA a: Vector2, anchorB b: Vector2, restLength: Double, slack: Double,
                     gravity: Vector2, dt: Double, retentionPerSecond: Double, iterations: Int) {
        guard dt > 0, !beads.isEmpty else { return }
        let n = beads.count
        let damp = retentionPerSecond < 1.0 ? Foundation.pow(Swift.max(retentionPerSecond, 0), dt) : 1.0
        for i in 0..<n {
            let v = (beads[i] - previous[i]) * (1.0 / dt) * damp + gravity * dt
            previous[i] = beads[i]
            beads[i] = beads[i] + v * dt
        }
        // 段长上限：n+1段平分「自然长度加富余」
        let maxSegment = Swift.max(restLength * (1 + Swift.max(slack, 0)) / Double(n + 1), 1e-6)
        for _ in 0..<Swift.max(iterations, 1) {
            for k in 0...n {
                let p0 = k == 0 ? a : beads[k - 1]
                let p1 = k == n ? b : beads[k]
                let d = p1 - p0
                let len = d.length
                if len <= maxSegment || len < 1e-12 { continue }
                let correction = d * ((len - maxSegment) / len)
                // 两端锚点是钉死的（气球不受绳子影响），所以修正量全落在自由的那一头
                if k == 0 {
                    beads[0] -= correction
                } else if k == n {
                    beads[n - 1] += correction
                } else {
                    beads[k - 1] += correction * 0.5
                    beads[k] -= correction * 0.5
                }
            }
        }
    }
    // BEGIN transactional capture (generated by wf5/core/gen.py; Workflow 5 rollback, see eval-txn/README.md)
    /// Copies every stored member; the returned function assigns them back into THIS object.
    func transactionalCapture() -> () -> Void {
        let tx_beads=beads;let tx_previous=previous
        func transactionalRestore() {
            beads=tx_beads;previous=tx_previous
        }
        return transactionalRestore
    }
    // END transactional capture
}

/// 「永远在一起」共享气嘴粒子（Q11）：成员气球的结顶点每子步投影到同一点（质量加权），等价于把它们合并为一个质量相加的粒子。
public final class SharedNozzleNode: Codable {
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
            spread = max(spread, b.solverPositions[nz.knotA].distance(to: c), b.solverPositions[nz.knotB].distance(to: c))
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
            m += b.solverMasses[nz.knotA] + b.solverMasses[nz.knotB]
        }
        return m
    }

    /// 投影：所有成员结顶点移向质量加权平均点。未到齐时整只气球每子步最多平移`maxApproachSpeed·dt`（当作搬运，不注入速度；
    /// 只搬结顶点会被本体膜边拉回而原地振荡），到齐后结顶点重合并统一为质量加权平均速度（共享粒子语义）。
    public func project(balloons: [BalloonID: SoftBalloon], dt: Double) {
        guard balloons.values.allSatisfy({ $0.provenanceFailureReason == nil }) else { return }
        // 汇合点按**整球质量**加权（决策143）：靠拢阶段搬动的是整只气球，所以决定谁走多远的应当是
        // 整球质量，而不是结顶点那两个粒子的质量。原来只按结点质量加权，重球被轻球拽着跑
        // （需求方2026-09-16：放空的bunny把标准状态的donut吸过去；实测两球各走1280与1253 mm，
        // 而donut总质量是bunny的5倍，本该只走六分之一）。
        var mSum = 0.0
        var c = Vector2.zero
        var bodyMass: [BalloonID: Double] = [:]
        for id in members {
            guard let b = balloons[id], let nz = b.nozzle else { continue }
            var m = 0.0
            for i in 0..<b.vertexCount { m += b.solverMasses[i] }
            bodyMass[id] = m
            let knotMid = (b.solverPositions[nz.knotA] + b.solverPositions[nz.knotB]) * 0.5
            mSum += m
            c += knotMid * m
        }
        if mSum <= 0 { return }
        c *= 1.0 / mSum
        let maxStep = maxApproachSpeed * dt
        // 各自的步长与「自己还要走多远」成正比（决策143）：由于c是质量加权的，各自要走的距离本来
        // 就与质量成反比，让它们**同时到达**即等价于动量守恒。原来每只都走同样长的一步，
        // 于是轻重不分、一起对着走。
        var farthest = 0.0
        for id in members {
            guard let b = balloons[id], let nz = b.nozzle else { continue }
            let knotMid = (b.solverPositions[nz.knotA] + b.solverPositions[nz.knotB]) * 0.5
            farthest = Swift.max(farthest, c.distance(to: knotMid))
        }
        var allClose = true
        var vSum = Vector2.zero
        for id in members {
            guard let b = balloons[id], let nz = b.nozzle else { continue }
            for v in [nz.knotA, nz.knotB] {
                vSum += (b.solverPositions[v] - b.solverPreviousPositions[v]) * (b.solverMasses[v] / dt)
            }
        }
        let vMean = vSum * (1.0 / mSum)
        for id in members {
            guard let b = balloons[id], let nz = b.nozzle else { continue }
            let knotMid = (b.solverPositions[nz.knotA] + b.solverPositions[nz.knotB]) * 0.5
            let d = c - knotMid
            let len = d.length
            if isMerged || len <= maxStep {
                for v in [nz.knotA, nz.knotB] { b.teleport(vertex: v, to: c, velocity: vMean, dt: dt); guard b.provenanceFailureReason == nil else { return } }
            } else {
                allClose = false
                // 步长按「自己要走的距离 / 最远的那个要走的距离」缩放，使所有成员同时到达
                let share = farthest > 1e-9 ? len / farthest : 1.0
                let step = d * (Swift.min(maxStep * share, len) / len)
                for v in 0..<b.vertexCount { b.shiftPrevious(vertex: v, by: step); guard b.provenanceFailureReason == nil else { return } }
                b.translate(by: step); guard b.provenanceFailureReason == nil else { return }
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
                let m = b.solverMasses[v]
                mSum += m
                c += b.solverPositions[v] * m
            }
        }
        return mSum > 0 ? c * (1.0 / mSum) : .zero
    }
    // BEGIN transactional capture (generated by wf5/core/gen.py; Workflow 5 rollback, see eval-txn/README.md)
    /// Copies every stored member; the returned function assigns them back into THIS object.
    func transactionalCapture() -> () -> Void {
        let tx_members=members;let tx_maxApproachSpeed=maxApproachSpeed;let tx_isMerged=isMerged
        func transactionalRestore() {
            members=tx_members;maxApproachSpeed=tx_maxApproachSpeed;isMerged=tx_isMerged
        }
        return transactionalRestore
    }
    // END transactional capture
}
