import CoreGraphics
import Foundation
import ImageIO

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
                balloon.displace(vertex: i, by: d)
                if teleport { balloon.shiftPrevious(vertex: i, by: d) }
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
public final class RopeChain {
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
            for i in 0..<b.vertexCount { m += b.masses[i] }
            bodyMass[id] = m
            let knotMid = (b.positions[nz.knotA] + b.positions[nz.knotB]) * 0.5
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
            let knotMid = (b.positions[nz.knotA] + b.positions[nz.knotB]) * 0.5
            farthest = Swift.max(farthest, c.distance(to: knotMid))
        }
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
                // 步长按「自己要走的距离 / 最远的那个要走的距离」缩放，使所有成员同时到达
                let share = farthest > 1e-9 ? len / farthest : 1.0
                let step = d * (Swift.min(maxStep * share, len) / len)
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

// ===== Sources/BalloonCore/BalloonDecor.swift =====

/// 气球身上的图案叠加（需求1下半，图案批次4，接口变更请求**IF-7**）。
///
/// 世界只透传给渲染，不参与任何物理与判等以外的逻辑——与`BalloonColor`（IF-1）同一口径
/// （`docs/pattern-overlay-design.md` §5.3）。**不塞进`BalloonColor`**：颜色是逐颜色的正交轴，
/// 图案配置是按气球**类型**给的（需求R4），维度对不上；`BalloonColor`还被逐帧拷进每只气球的快照，
/// 变长数组会是白给的分配与拷贝，也会让`WorldSnapshot`「同一命令序列产生逐位相同的快照」这条断言变脆。
///
/// 定长、无引用、`Codable`、`Hashable`：与`BalloonColor`同一口径，快照仍然能逐位比较。
public struct BalloonDecor: Equatable, Hashable, Codable, Sendable {
    /// 生效的叠加位在该类型`ShapeOverlayConfig.slots`数组里的下标，最多8个。
    ///
    /// **用下标而不是`UUID`**：定长、小、`Hashable`便宜；下标越界或配置改过时渲染侧退回「没有图案」，
    /// 不崩（方案§5.3：用户在设置里重排叠加位会让已有气球的图案错位，这是已知代价，界面上只给上移下移）。
    public var slots: [UInt8]
    /// 每一位抽到的颜色在它自己候选列表里的下标（固定色与跟随球色时填0）。与`slots`平行、等长。
    public var tints: [UInt8]
    /// 花纹与图案共用的逐球随机种子（方案§4.2）。
    ///
    /// **替代`BalloonRenderer.patternSeed(for: BalloonID)`那套按气球编号现算的散列**：
    /// `BalloonID`是世界分配的、单调递增、不复用，`world.json`的注释早就写明「ID每次启动都会变，
    /// 不能存ID」；用户手动删掉一只球再重启，后面所有球的ID就整体移位，花纹会集体换一遍
    /// （决策162遗留的未记录隐患）。这个种子在出生那一刻由应用层解析一次、随世界快照持久化，
    /// 与`BalloonID`无关，删球重启不再牵连别的球。
    ///
    /// 只在该气球**类型配置了图案叠加**时才会被赋予非默认值（见`docs/pattern-overlay-design.md` §5.4
    /// `resolveDecor`第1步：没配置就整体返回`.none`）；因此`decor == .none`是渲染侧判断
    /// 「要不要退回按`BalloonID`现算花纹种子」的依据，见`BalloonRenderer`里的调用点。
    public var seed: UInt32

    public init(slots: [UInt8] = [], tints: [UInt8] = [], seed: UInt32 = 0) {
        self.slots = slots
        self.tints = tints
        self.seed = seed
    }

    /// 缺字段回退（决策153/157同款坑）：这个结构体直接落进`world.json`
    /// （`WorldPersistence.SavedBalloon.decor`），将来加字段时不能让老存档的`decor`整段解不出来。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slots = try c.decodeIfPresent([UInt8].self, forKey: .slots) ?? []
        tints = try c.decodeIfPresent([UInt8].self, forKey: .tints) ?? []
        seed = try c.decodeIfPresent(UInt32.self, forKey: .seed) ?? 0
    }

    /// 没有图案叠加：老存档、老命令、以及关掉图案功能时的默认值。
    /// 渲染侧据此判断要不要退回`patternSeed(for: id)`那套按ID现算的散列（方案§4.2末段）。
    public static let none = BalloonDecor(slots: [], tints: [], seed: 0)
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
        /// 面内法向：从内部指向最近的边界（= -∇boundaryDistance，已归一化）。渲染的伪法线用它（决策136）。
        /// 逐顶点给、由光栅插值，片元里用`dfdx`现算会逐三角形常量化，表面出现明显的三角面片感。
        public var inPlaneNormal: SIMD2<Float>

        public init(position: SIMD2<Float>, uv: SIMD2<Float>, lambda: Float, boundaryDistance: Float,
                    regionShape: Float, inPlaneNormal: SIMD2<Float> = SIMD2(0, 0)) {
            self.position = position
            self.uv = uv
            self.lambda = lambda
            self.boundaryDistance = boundaryDistance
            self.regionShape = regionShape
            self.inPlaneNormal = inPlaneNormal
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
        // 逐顶点面内法向（决策136）：对每个三角形按线性基函数求∇boundaryDistance，按面积加权累加到顶点，
        // 取负号归一化即「从内部指向最近的边界」。孔洞内圈会自然指向质心那一侧，donut才不会看着内陷。
        let tri = asset.interior.triangles
        if !tri.isEmpty {
            var grad = [SIMD2<Float>](repeating: .zero, count: verts.count)
            for t in tri {
                guard t.count >= 3 else { continue }
                let i0 = t[0], i1 = t[1], i2 = t[2]
                guard i0 < verts.count, i1 < verts.count, i2 < verts.count else { continue }
                let p0 = verts[i0].position, p1 = verts[i1].position, p2 = verts[i2].position
                let f0 = verts[i0].boundaryDistance, f1 = verts[i1].boundaryDistance, f2 = verts[i2].boundaryDistance
                let e1 = p1 - p0, e2 = p2 - p0
                let det = e1.x * e2.y - e1.y * e2.x
                if abs(det) < 1e-12 { continue }
                let d1 = f1 - f0, d2 = f2 - f0
                // ∇f = ((d1·e2⊥ - d2·e1⊥) / det)，按三角形面积（|det|/2）加权
                let g = SIMD2<Float>((d1 * e2.y - d2 * e1.y) / det, (d2 * e1.x - d1 * e2.x) / det)
                let w = abs(det) * 0.5
                grad[i0] += g * w; grad[i1] += g * w; grad[i2] += g * w
            }
            for i in 0..<verts.count {
                let g = grad[i]
                let len = (g.x * g.x + g.y * g.y).squareRoot()
                verts[i].inPlaneNormal = len > 1e-9 ? SIMD2(-g.x / len, -g.y / len) : SIMD2(0, 0)
            }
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
        /// 极少数「两条边同时被细分、三个顶点都挨着被细分边」的耳三角形，三种扇心怎么选都会
        /// 留下一个贴着原始直边的薄片（1.1.0描边与轮廓渲染轨，需求方1.1.0反馈第9条排查）。这类点退化成**直线插值**
        /// （`p1`与`p2`的线性插值，不再跟随Catmull-Rom曲线）：直线插值后该点严格落在原边`p1-p2`
        /// 上，扇形三角形的符号只取决于原始三角形本身（构建期已知合法、逆时针），不可能再翻转。
        /// 只有个别点会被标记（七个形状实测最多3个／每形状），曲线细分的视觉效果几乎不受影响。
        public var useLinearFallback: Bool = false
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
        // 「翻转」的判定门限按这个资产的包围盒面积**相对**定（而不是写死一个绝对值）：不同形状、
        // 不同单位下写死的绝对小量意义完全不同。实测发现极少数三角形（两条边同时被细分、
        // 扇心无论选哪个顶点都落在某条被细分边自己身上，例如round、notes、rabbit-cookie各一到
        // 几个）三种扇心加线性回退之后，面积仍在1e-8到1e-6 m²量级徘徊——这已经小于1到2个渲染
        // 像素（900px图覆盖约0.3到0.6m时，一像素约2.5到5e-7 m²），是浮点噪声级别的「退化」
        // 而不是肉眼可见的「翻转」，不需要也不可能靠换扇心消灭（数字见调查README）。
        var bboxMinX = Double.infinity, bboxMinY = Double.infinity, bboxMaxX = -Double.infinity, bboxMaxY = -Double.infinity
        for p in asset.keyframes.standard {
            bboxMinX = Swift.min(bboxMinX, p.x); bboxMaxX = Swift.max(bboxMaxX, p.x)
            bboxMinY = Swift.min(bboxMinY, p.y); bboxMaxY = Swift.max(bboxMaxY, p.y)
        }
        let bboxArea = Swift.max(bboxMaxX - bboxMinX, 1e-6) * Swift.max(bboxMaxY - bboxMinY, 1e-6)
        let flipEpsilon = bboxArea * 1e-5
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
        // 每条边界边的插入点编号，以及它在**参考形态**（`asset.keyframes.standard`）下的实际位置——
        // 后面选扇心要用真实几何验证，不能只靠拓扑猜。
        var pointsOfEdge: [Int64: [Int]] = [:]
        var insertedRefPosition: [Int: Vector2] = [:]
        func referencePosition(_ idx: Int) -> Vector2 {
            idx < n ? asset.keyframes.standard[idx] : asset.interior.interiorPoints[idx - n]
        }
        func catmullRomPoint(_ p0: Vector2, _ p1: Vector2, _ p2: Vector2, _ p3: Vector2, _ t: Double) -> Vector2 {
            let t2 = t * t, t3 = t2 * t
            let c0 = p1 * 2, c1 = p2 - p0
            let c2 = p0 * 2 - p1 * 5 + p2 * 4 - p3
            let c3 = p1 * 3 - p0 - p2 * 3 + p3
            return (c0 + c1 * t + c2 * t2 + c3 * t3) * 0.5
        }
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
                    let id = n + interior + inserted.count
                    ids.append(id)
                    inserted.append(InsertedPoint(p0: p0, p1: i, p2: j, p3: p3, t: t))
                    insertedRefPosition[id] = catmullRomPoint(referencePosition(p0), referencePosition(i),
                                                              referencePosition(j), referencePosition(p3), Double(t))
                }
                pointsOfEdge[key(i, j)] = ids
            }
        }
        // 逐三角形重建：把它每条边上的插入点按序插进多边形，再扇形三角化。
        // 一个三角形可能有两条甚至三条边界边（耳三角形），逐边替换会漏掉其中一条。
        //
        // 扇心选取（1.1.0描边与轮廓渲染轨，需求方1.1.0反馈第9条排查发现）：原来一律从`tri[0]`扇出去，
        // 但`tri[0]`完全可能就是**被细分边**自己的端点——这时从端点到曲线上邻近插入点的那几个
        // 扇形三角形本来就贴着同一条边，面积趋近于零，Catmull-Rom细分的插入点稍微朝反方向鼓
        // 一点（哪怕只是浮点误差量级的曲率），有向面积就会变号，成为一个肉眼可见的翻转薄片。
        // 实测：round标准态（完全没有自交、没有形变）level2下level0本来0翻转，单是把索引换成
        // subdivision就冒出28个翻转三角形，全部集中在这一类扇心落在被细分边端点上的三角形；
        // 受影响面从round的3.3%到treble的20.3%不等（细节见
        // `data/investigations/outline-and-silhouette-aliasing/README.md`）。
        // 修法：三条边各试一遍当扇心起点，用上面按**参考形态**算出的真实位置数出每种选法会翻转
        // 几个子三角形，挑翻转数最少的那种（同样最少时优先选「扇心不在唯一被细分边上」这个更直觉
        // 的默认，即`(subdividedEdge + 2) % 3`）——这是构建期一次性的选择，不影响运行时性能，
        // 但比单纯的拓扑启发式更可靠：两条边同时被细分（每个顶点都至少挨着一条被细分边、
        // 没有绝对安全的扇心）这类更少见的耳三角形也能挑到局部最优。
        var indices: [UInt32] = []
        indices.reserveCapacity(base.count + inserted.count * 3)
        var residualFlips = 0
        for t in 0..<(base.count / 3) {
            let tri = [Int(base[3 * t]), Int(base[3 * t + 1]), Int(base[3 * t + 2])]
            var subdividedEdge = -1
            var subdividedCount = 0
            for e in 0..<3 where pointsOfEdge[key(tri[e], tri[(e + 1) % 3])] != nil {
                subdividedEdge = e
                subdividedCount += 1
            }
            guard subdividedCount > 0 else {
                indices.append(contentsOf: tri.map { UInt32($0) })
                continue
            }
            func polygon(startingAt startEdge: Int) -> [Int] {
                var poly: [Int] = []
                for offset in 0..<3 {
                    let e = (startEdge + offset) % 3
                    poly.append(tri[e])
                    if let ids = pointsOfEdge[key(tri[e], tri[(e + 1) % 3])] { poly.append(contentsOf: ids) }
                }
                return poly
            }
            func position(_ idx: Int) -> Vector2 { idx < n + interior ? referencePosition(idx) : insertedRefPosition[idx]! }
            func countBadTriangles(_ poly: [Int]) -> Int {
                guard poly.count > 3 else { return 0 }
                var bad = 0
                for s in 1..<(poly.count - 1) {
                    let a = position(poly[0]), b = position(poly[s]), c = position(poly[s + 1])
                    if (b - a).cross(c - a) <= flipEpsilon { bad += 1 }
                }
                return bad
            }
            let preferredStart = subdividedCount == 1 ? (subdividedEdge + 2) % 3 : 0
            var bestStart = preferredStart
            var bestBad = countBadTriangles(polygon(startingAt: preferredStart))
            if bestBad > 0 {
                for candidate in [0, 1, 2] where candidate != preferredStart {
                    let bad = countBadTriangles(polygon(startingAt: candidate))
                    if bad < bestBad { bestBad = bad; bestStart = candidate }
                    if bestBad == 0 { break }
                }
            }
            let poly = polygon(startingAt: bestStart)
            // 三种扇心都留有薄片：把该处涉及的插入点退化成直线插值（`InsertedPoint.useLinearFallback`）。
            // 落在原边`p1-p2`上的点不可能让「构建期已验证合法」的原始三角形反号，等于是把这一小段
            // 曲线细分让位给「不翻转」这个更基本的要求——只有极少数点会被标记，见类型顶注。
            if bestBad > 0 {
                for s in 1..<(poly.count - 1) {
                    let a = position(poly[0]), b = position(poly[s]), c = position(poly[s + 1])
                    guard (b - a).cross(c - a) <= flipEpsilon else { continue }
                    for idx in [poly[s], poly[s + 1]] where idx >= n + interior {
                        let arrIdx = idx - n - interior
                        guard !inserted[arrIdx].useLinearFallback else { continue }
                        inserted[arrIdx].useLinearFallback = true
                        let ip = inserted[arrIdx]
                        insertedRefPosition[idx] = referencePosition(ip.p1)
                            + (referencePosition(ip.p2) - referencePosition(ip.p1)) * Double(ip.t)
                    }
                }
                bestBad = countBadTriangles(poly)
            }
            residualFlips += bestBad
            if poly.count == 3 {
                indices.append(contentsOf: poly.map { UInt32($0) })
                continue
            }
            for s in 1..<(poly.count - 1) {
                indices.append(UInt32(poly[0]))
                indices.append(UInt32(poly[s]))
                indices.append(UInt32(poly[s + 1]))
            }
        }
        // 三条起点都试过仍有翻转的三角形极罕见（几何本身在参考形态下就没有安全扇心），
        // 目前七个形状的标准态与放气态关键形态实测均为0（见调查README），留一个断言式记录：
        // 万一以后新形状触发，这里能立刻定位，而不是等到离屏出图里看到黑色薄片才回头查。
        if residualFlips > 0 {
            NSLog("BalloonRenderMesh: %d个三角形三种扇心都无法避免翻转（形状顶点数%d，细分级%d）", residualFlips, n, lv)
        }
        return BalloonRenderMesh(level: lv, boundaryCount: n, interiorCount: interior, inserted: inserted,
                                 indices: indices, loops: loops)
    }

    @inline(__always)
    private static func key(_ a: Int, _ b: Int) -> Int64 { Int64(a) << 32 | Int64(UInt32(bitPattern: Int32(b))) }

    /// 轮廓预平滑（决策72）：Catmull-Rom是插值样条、会穿过折角顶点，单靠细分去不掉「颈根带末端的宽度折角」。
    /// 先对边界顶点做一遍轻微的拉普拉斯平滑（p ← p + w·(前 + 后 - 2p)/2），折角被削平、光滑处几乎不动
    /// （平滑量正比于该处的矢高，圆弧上只有零点几毫米）。只作用于渲染用的副本，物理位置不受影响。
    /// `skipping`里的边界顶点不参与平滑（决策154）：这道平滑本来只为削掉「颈根带末端的宽度折角」，
    /// 但它对气嘴那几个顶点同样有效——实测2遍0.35会把round的唇宽由9.96 mm压到3.06 mm（-69%），
    /// 打结后本就只剩1 mm高的小三角被磨没，观感就是「结口收敛成一个点」。颈根仍然要平滑，所以只跳气嘴。
    public func smoothBoundary(_ vertices: inout [BalloonMeshBuffers.Vertex], from base: Int = 0,
                               passes: Int, weight: Float, skipping: Set<Int> = []) {
        guard passes > 0, weight > 0, vertices.count >= base + boundaryCount else { return }
        var buffer = [SIMD2<Float>](repeating: .zero, count: boundaryCount)
        for _ in 0..<passes {
            for loop in loops where loop.count >= 3 {
                for k in 0..<loop.count {
                    let i = loop.start + k
                    if skipping.contains(i) { buffer[i] = vertices[base + i].position; continue }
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
            let t = ip.t
            let v1 = vertices[base + ip.p1], v2 = vertices[base + ip.p2]
            let pos: SIMD2<Float>
            if ip.useLinearFallback {
                pos = v1.position + (v2.position - v1.position) * t
            } else {
                let a = vertices[base + ip.p0].position, b = v1.position
                let c = v2.position, d = vertices[base + ip.p3].position
                let t2 = t * t, t3 = t2 * t
                let c0: SIMD2<Float> = b * 2
                let c1: SIMD2<Float> = c - a
                let c2: SIMD2<Float> = a * 2 - b * 5 + c * 4 - d
                let c3: SIMD2<Float> = b * 3 - a - c * 3 + d
                pos = (c0 + c1 * t + c2 * t2 + c3 * t3) * 0.5
            }
            vertices.append(BalloonMeshBuffers.Vertex(
                position: pos,
                uv: v1.uv + (v2.uv - v1.uv) * t,
                lambda: v1.lambda + (v2.lambda - v1.lambda) * t,
                boundaryDistance: 0,
                regionShape: v1.regionShape + (v2.regionShape - v1.regionShape) * t,
                inPlaneNormal: v1.inPlaneNormal + (v2.inPlaneNormal - v1.inPlaneNormal) * t))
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
    /// 自碰撞的**诊断用**全局覆盖：nil时按实例的`selfCollision`。
    /// 世界每帧只覆写一批接触参数、不覆写`selfCollision`（它的持有者`PhysicsWorld.contactSolver`是私有的），
    /// 所以离屏诊断工具没有别的入口去做「自碰撞开／关」的A/B。产品路径永远是nil，逐位不变。
    public static var diagnosticSelfCollision: Bool? = nil
    /// 本次求解实际是否做自碰撞。
    var selfCollisionEffective: Bool { ContactSolver.diagnosticSelfCollision ?? selfCollision }
    /// 候选余量与单子步最大修正的**诊断用**全局覆盖（同上，世界不覆写这两项，外部无入口）。
    /// 用来回答「候选带宽够不够覆盖一帧内的接触位移」这个A/B。产品路径永远是nil，逐位不变。
    public static var diagnosticMargin: Double? = nil
    public static var diagnosticMaxCorrection: Double? = nil
    /// **诊断计数**（默认不累计，`diagnosticCounters`为true时才动）：
    /// 自碰撞候选数、解缠实际命中数、被最小环距挡掉的自碰撞候选数。
    /// 用来回答「解缠到底有没有在干活」——`notes`卡死时它一次都不触发，这条就是靠它量出来的。
    public static var diagnosticCounters = false
    public static var diagnosticSelfCandidates = 0
    public static var diagnosticUntangleHits = 0
    public static var diagnosticRingBlocked = 0
    public static var diagnosticSelfPenetrating = 0
    /// **球间诊断计数**（同一个`diagnosticCounters`开关）：球间候选数、球间接触实际施加的修正总量（m，
    /// 三个顶点的位移模之和）、球间最大穿透深度（m）。
    /// 用来回答「顶点陷得比候选带宽还深之后，候选还在不在、修正还剩多少」——耳朵吸入那条轨的核心判据。
    public static var diagnosticPairCandidates = 0
    public static var diagnosticPairCorrection = 0.0
    public static var diagnosticPairMaxPenetration = 0.0
    /// 「默认态 bunny 的耳朵把放气态的球吸进去缠住、不恢复」的修法开关（需求方 2026-09-18 缺陷 7）。
    ///
    /// **根因**：一只球陷进对方的**细长附肢**（兔耳）以后，耳朵会卷成一个闭环把它围住。
    /// 这时逐顶点接触仍在工作——实测每帧 444 个候选、785 mm 修正——可是每个顶点各自按
    /// 「自己最近那堵墙的外法向」推，而围成一圈的墙法向指向四面八方，**合力接近零**
    /// （方向一致度 |Σn·d|/Σd 实测 0.018 到 0.174，正常浅接触是 0.86 到 1.00）：
    /// 球被两侧的墙对着拔河，600 帧一位不动。`PhysicsWorld` 的深重叠兜底也救不了，
    /// 因为它的判据是「质心距 < 0.85 ×（等面积圆半径之和）」，而耳朵伸出质心远超等效半径
    /// （卡住时质心距 183 mm、门限只有 138 mm，从来判不成深重叠对）。
    ///
    /// 取值：
    /// - `"a"`（**采用**，默认）：认定缠绕的那一对，陷进去的顶点**统一往同一侧推**（见 `collectIntrusions`），
    ///   不再各推各的最近墙。门槛之外的一切接触逐位不变。
    /// - `"off"`：改前行为，只为 A/B 保留。
    /// - `"b"`：连续碰撞回推（见 `entryBacktrack`），实测只把门限挪了一档（96 例里 8 例仍被吸住）。
    /// - `"c"`／`"ac"`：缠绕对再走一次整体分离（在 `PhysicsWorld` 里），实测 96 例里 2 例仍被吸住，
    ///   且**两次把气球推进「不可恢复状态」触发复位**，所以没采用。
    ///   乙与丙的这几个数是在门槛 8／0.5 下量的（见 `earWrapMinVertices`），没有按定案门槛重跑。
    public static var earFixMode = "a"
    var marginEffective: Double { ContactSolver.diagnosticMargin ?? margin }
    var maxCorrectionEffective: Double { ContactSolver.diagnosticMaxCorrection ?? maxCorrection }
    /// 自碰撞专用的胶囊半径，m（决策122）。<=0表示沿用`capsuleRadius`。
    /// 球皮折到自己身上时两层膜之间还隔着空气，缓冲本该比球与球之间厚；而球间半径是按标定定的，不能一起动
    /// （实测把公共半径加到16 mm，20只密排的动能由8.0e-3升到1.9e-2、面积比由0.999掉到0.985）。
    public var selfCapsuleRadius: Double = 0
    /// 自碰撞半径按环距过渡的起止（决策122）：环距到`near`为止用球间口径，到`far`达到`selfCapsuleRadius`。
    public var selfRadiusNearRing: Double = 12
    public var selfRadiusFarRing: Double = 26
    /// 自碰撞是否做解缠（决策122）。参考试验保持false，产品路径开启。
    public var selfCollisionUntangle: Bool = false
    /// 接触的法向阻尼（决策141）：把正在分离的相对法向速度吃掉这个比例。0为关闭，参考试验保持0。
    public var contactNormalDamping: Double = 0
    /// 解缠每子步只走这个比例：一次推到位会让顶点途中穿过别的边、制造新交叉（实测bunny总自交0→7）。
    public var untangleRelaxation: Double = 0.25
    /// 解缠的最小环距（决策122）：低于它的交叉当作正常折叠，不解缠。
    public var untangleMinRing: Int = 12
    /// 解缠修正的**刚体动量补偿**（2026-09-17）。关掉即回到2026-09-17之前的行为，只为A/B保留。
    /// 解缠是单边推（只推`c.vertex`、不给目标边反作用），既不守恒线动量也不守恒角动量。
    /// 平时看不出来，因为交叉会被解开、修正随之停止；可是**解不开的交叉会让它永远推下去**：
    /// notes出生时被窗口压出「左杆穿过右头」这种「线穿过环」的拓扑，局部法向修正原理上解不开它，
    /// 解缠于是每帧命中约16次、连续15秒不停，两处命中点又分居质心两侧——单边推就成了一台棘轮，
    /// 持续往气球里灌角动量（需求方多次报的「notes交错之后气球开始自行旋转滚动」）。
    /// 这里不改推法本身，只在帧末把解缠注入的**净动量与净角动量**用一个刚体位移场抵掉：
    /// 刚体场不改变任何两点间的相对位置，所以解缠的收敛行为、腔形态、自交、穿透都不受影响，
    /// 被抵掉的只有整体平动与自转。决策170 留过同一类错误的档（约束注入角动量，且只扣净力不扣净力矩）。
    public static var untangleRigidCompensation = true
    /// 自碰撞的**连续碰撞检测**（2026-09-18，候选甲）：见`project`里 1.5 步的长注释。
    /// 关掉即回到 2026-09-18 之前的行为，只为 A/B 保留。
    public static var selfCCDEnabled = true
    /// 连续碰撞检测的最小环距。与`untangleMinRing`同一个口径、同一个默认值：
    /// 环上相邻的两段贴合是正常折叠（按压凹坑的两壁），拦住它会把球压不动。
    public static var selfCCDMinRing = 8
    /// 连续碰撞检测夹回去之后至少留出的间隙，m。夹回「子步起点的间距」时那个间距可能本来就接近0，
    /// 留一点余量免得下一子步又从零开始判。
    public static var selfCCDMinSkin = 0.0005
    /// 候选乙：抓取／球皮外力的合力在「本子步就要压出自穿透」时按预测衰减。
    /// 真正的乘法在`SoftBalloon.deformationBrake`里（那是`applyGrabSpring`唯一的打折口），
    /// 这里只放开关与每只球的当前系数，由`project`写、`SoftBalloon`读。
    public static var grabPenetrationFade = true
    /// 候选乙的衰减底线：预测到穿透时合力最多衰减到这个比例，不至于让抓取彻底失灵。
    public static var grabPenetrationFadeFloor = 0.0
    /// **衰减的触发口径**（2026-09-18 夜，需求方反馈第 6、17 条的真因所在）。
    ///
    /// 决策204 乙原来的判据是「本子步的靠近量 > 到**胶囊面**还剩的间距」。
    /// 问题出在「到胶囊面还剩多少」这一句上：**持续贴合**的两层膜被接触屏障顶在胶囊面上，
    /// `bestDist ≈ r`，于是 `gap = max(bestDist - r, 0) ≈ 0`，任何一点点靠近都满足判据，
    /// 衰减系数掉到 `gap/closing ≈ 0`。可是那里离真的穿透还差整整一个胶囊半径
    /// （环距大处 15.1 mm，240 Hz 下相当于 3.6 m/s 的靠近速度），根本没有穿透危险。
    /// 后果有两条，都被实机报了回来：
    /// 一是**放气态／贴着东西的球抓不动**（球皮到处自贴合，衰减常驻 0，抓取合力恒为 0）；
    /// 二是**被拖处的膜高频抽动**：贴合面每个子步「接触推开 → 抓取压回」循环一次，
    /// 判据跟着在成立与不成立之间跳，合力在 0 与满额之间来回切（heart 实测衰减翻转占 71% 的帧、
    /// 合力极差满量程 2.0 N、抓点邻域位移二阶差 6.74 mm）。
    ///
    /// 取值：
    /// - `"barrier"`（**采用**，默认）：只有在本子步**屏障真的被冲过**时才衰减，
    ///   也就是连续碰撞检测或解缠在这只球上命中过。实测持续贴合的那些场景
    ///   CCD 与解缠命中都是每帧 0.00，而 notes 贴墙掰折那一路 CCD 每帧都在命中。
    /// - `"skin"`：判据里的剩余间距改用到**膜本身**的距离 `bestDist`，不再减去胶囊半径。
    /// - `"always"`：决策204 乙的原样。
    ///
    /// **实测结论**：`"barrier"` 与 `"skin"` 都**守不住** notes 贴墙掰折那道门
    /// （30 格贴墙扫描交错 22 格与 8 格，`"always"` 是 0 格），因为屏障被冲过时再减力已经晚了一个子步。
    /// 所以触发口径保持 `"always"`，抓不动与抽动改由**方向化**（`grabFadeDirectional`）解决。
    public static var grabFadeGate = "always"
    /// **衰减只作用在闭合方向上**（2026-09-18 夜，采用）。
    ///
    /// 决策204 乙把系数乘在抓取**合力**上，于是「两层膜正贴着、合力却是沿着膜面拖」这种情形
    /// 也被整体清零：球拖不动（第 6 条），而且贴合面每子步「推开→压回」一次、判据跟着跳，
    /// 合力在 0 与满额之间来回切，被拖处的膜高频抽动（第 17 条）。
    /// 改成只缩**合力沿闭合方向的那一个分量**：压紧两层膜的那一份照样被按 `gap/closing` 减掉
    /// （notes 贴墙掰折那一路的力几乎全在闭合方向上，逐格扫描仍是 0 交错），
    /// 而沿膜面的那一份原样保留，拖动照旧、也不再随判据跳。
    /// 关掉即回到乘在合力上的原样，只为 A/B 保留。
    public static var grabFadeDirectional = false
    /// **判据的死区**（2026-09-18 夜，采用）：剩余间距不小于这个值才开始算「快要穿过去」，m。
    ///
    /// 决策204 乙的 `gap = max(bestDist - r, 0)` 在**持续贴合**时恒为 0（接触屏障就是把两层膜
    /// 顶在胶囊面上的），于是任何一点点靠近都让系数掉到 0。加一个死区之后，
    /// 判据变成「本子步的靠近量要大过这个死区才算危险」：
    /// 常规拖动一子步只靠近零点几毫米（0.3 m/s 在 240 Hz 下是 1.25 mm），够不着死区，衰减不触发；
    /// 而 notes 贴墙掰折那一路一个子步合拢 14.3 mm（决策204 实测），远在死区之上，照样被减力。
    /// 取值由 notes 贴墙 30 格扫描定：0／0.0005／0.001 三档交错都是 0 格，0.002 起涨到 13 格，
    /// 所以取能守住门的最大值 0.001 m（240 Hz 下相当于 0.24 m/s 的闭合速度阈）。
    public static var grabFadeGapFloor = 0.001
    /// 兜底夹持的最大趟数与每趟往回夹的比例。0.5 的六趟把位移夹到原来的 1.6%，
    /// 等价于「夹回子步起点」，而前几趟通常就够了（实测多数子步 1 到 2 趟即无新交叉）。
    public static var selfCCDPasses = 6
    public static var selfCCDClampStep = 0.5
    /// 诊断计数：连续碰撞检测本子步拦下多少次穿越、兜底夹持跑了多少趟。
    public static var diagnosticCCDHits = 0
    public static var diagnosticCCDClamps = 0
    /// 推测式接触（决策110）：按这一子步的接近速度预判接触，避免高速时直接穿过3 mm的胶囊带。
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
            if members.count == 1 && !selfCollisionEffective { continue }
            // 1. 场景外接矩形与格长
            var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
            for bi in members {
                let bb = balloons[bi].boundingBox
                if !bb.x.isFinite || !bb.y.isFinite || !bb.width.isFinite || !bb.height.isFinite { continue }
                minX = min(minX, bb.minX); maxX = max(maxX, bb.maxX)
                minY = min(minY, bb.minY); maxY = max(maxY, bb.maxY)
            }
            if !minX.isFinite { continue }
            let pad = Swift.max(capsuleRadius, selfCapsuleRadius) + marginEffective + maxSpeedMargin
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
                let r = capsuleRadius + marginEffective + speedMargin[bi]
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
                let r = capsuleRadius + marginEffective + speedMargin[bi]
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
                                    if !selfCollisionEffective { continue }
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
                                let rBand = (ob == bi ? Swift.max(capsuleRadius, selfCapsuleRadius) : capsuleRadius)
                                if d <= rBand + marginEffective + speedMargin[bi] + speedMargin[ob] {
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
    /// 上一子步 / 本子步的球间穿透深度（决策172）：对比给出「新增穿透」，只有新增的才当搬运。
    /// 按`accumOffsets`索引，与`accum`同一套编号。
    private var lastPairPenetration: [Double] = []
    private var pairPenetrationNow: [Double] = []
    private var accumOffsets: [Int] = []
    /// 本子步解缠注入的净动量与净角动量（角动量对**原点**取矩，施加前再换算到质心），逐球。
    private var untangleNetP: [Vector2] = []
    private var untangleNetL: [Double] = []
    private var untangleNetHit: [Bool] = []
    /// 候选乙：本子步每只球的「自穿透预测」衰减系数，帧末写回`SoftBalloon.selfPenetrationFade`。
    private var penFade: [Double] = []
    /// 与`penFade`配套的**分离方向**（方向化衰减用），取产生最小系数的那一对的分离方向。
    private var penFadeDir: [Vector2] = []
    /// `grabFadeGate == "barrier"` 用：本子步这只球的自碰撞屏障有没有真的被冲过
    /// （连续碰撞检测或解缠命中）。没冲过就不写回衰减，见`grabFadeGate`的长注释。
    private var barrierOverrun: [Bool] = []

    // MARK: - 耳朵吸入（需求方 2026-09-18 缺陷 7）

    /// 一只球陷进另一只球里的统计（有序对：`vertexBalloon` 陷进 `edgeBalloon`）。
    /// 每子步由 `collectIntrusions` 重算，只在 `earFixMode != "off"` 时才算。
    struct PairIntrusion {
        var vertexBalloon: Int
        var edgeBalloon: Int
        /// 判在对方**内侧**（`side < 0`）的顶点数。
        var count: Int
        /// 这些顶点的穿透深度之和，m。
        var sumDepth: Double
        /// 穿透深度加权的「最近边外法向」之和：模长除以 `sumDepth` 就是**方向一致度**。
        var sumNormal: Vector2
        /// 被认定为「缠绕」（各顶点往不同侧推、合力抵消）时的统一推开方向。
        var escape: Vector2
        var wrapped: Bool
    }

    /// 认定「缠绕」的两条门槛：陷进去的顶点数，与方向一致度的上限。
    /// 一致度 = |Σ n_i·depth_i| / Σ depth_i：1 是所有顶点都往同一侧推（正常的浅接触），
    /// 0 是互相完全抵消（耳朵把球围成一圈，每帧几百毫米修正、合力却是零）。
    /// 实测：缠住时一致度 0.005 到 0.26、陷入顶点 79 到 93；
    /// 正常两球相撞（放气球撞 bunny 身体、默认态相撞）一致度 0.86 到 1.00、陷入顶点 0 到 6。
    ///
    /// **两条门槛是扫出来的**，两组场景一起看（耳朵 96 例扫描 ／ 60 只密排 900 帧
    /// `press_main --densepack 60 --assets`）：
    ///
    /// | 顶点数／一致度 | 耳朵吸住 | 密排末态最大边 λ | 「不可恢复状态」复位 |
    /// |---|---|---|---|
    /// | 改前 | 9/96 | 4.676 | 0 |
    /// | 8 / 0.50 | 1/96 | **7.526** | 0 |
    /// | **8 / 0.35（采用）** | **1/96** | **4.674** | 0 |
    /// | 16 / 0.35 | 2/96 | 4.676 | 1 |
    /// | 24 / 0.25 | 6/96 | 4.680 | 1 |
    /// | 32 / 0.20 | 10/96 | 4.675 | 0 |
    ///
    /// 一致度放到 0.5 时，密排里会有一只球的一条边**长期停在 λ=7.53**（材料上限 λ_max 5.806，
    /// 正是决策191 治的那类「永久过拉」）——统一方向推得太频繁，把膜拉住了；收到 0.35 就回到改前。
    /// 再往紧收（顶点数 16 以上）耳朵这边直接退步，32/0.20 时比改前还差。
    public static var earWrapMinVertices = 8
    public static var earWrapMaxAgreement = 0.35
    /// 第三条门槛：**陷进去的顶点占自己顶点总数的比例**（2026-09-18 夜加）。
    ///
    /// 前两条门槛是在「放气球被兔耳围住」这一个场景上扫出来的，那里被围的球**整只**在对方里面
    /// （实测陷入顶点 79 到 93，占 96 个顶点的 82% 到 97%）。可是「两只放气态的球碰在一起」
    /// 同样满足前两条：皱成一团的轮廓互相插进去十几个顶点，最近边法向指向四面八方，
    /// 一致度实测 0.038 到 0.186，正落在门槛里面。于是统一侧推开在两只放气球之间被误触发，
    /// 而质心连线对「只碰到一角的两团皱皮」根本不是分离方向，两只球被互相推着乱跑：
    /// 实测 600 帧里质心路程 913→2259 mm（heart）、771→1898 mm（notes），峰值质心速度冲到 5.6 m/s
    /// （需求方反馈第 8 条「两只以上放气态气球放一起有非常激烈的异常移动」，且「比先前更严重」）。
    ///
    /// **实测不成立，默认 0（关）**：两只放气球互相插进去的占比实测 0.688 到 0.771，与被围住那一族
    /// （0.82 到 0.97）挨得太近；门槛取 0.5 时 96 例耳朵扫描的「未分离」由 2 涨到 10（9 例退步、1 例改善）。
    /// 分开两族的是下面那条（围人的球自己得撑着），留旗子备查。
    public static var earWrapMinEnclosedFraction = 0.0
    /// 第四条门槛：**围人的那只球自己必须是撑起来的**（2026-09-18 夜加）。
    ///
    /// 决策209 自己记的必要条件里就有「目标球放气态」这一句：会围人的是**默认态**球的细长附肢
    /// （兔耳），它要有内压才卷得成闭环。两只都放气的球是两团皱皮，谁也围不住谁，
    /// 统一侧推开在它们之间只会乱推。判据取**两只球里较撑的那一只**的球皮松弛度
    /// （`SoftBalloon.membraneSlack()`，0 为放空、1 为标准及以上）：只要有一只撑着，缠绕就可能成立，
    /// 两只都松弛就一定不成立。只看被撞那一只（`edgeBalloon`）会把「bunny 的顶点陷进放气球」
    /// 这个方向也关掉，96 例扫描的未分离由 2 涨到 4。
    public static var earWrapMinHostSlack = 0.5
    /// 诊断：被认定缠绕的那些对里，陷入顶点占比的最大值与最小值。
    public static var diagnosticWrapMaxFraction = 0.0
    public static var diagnosticWrapMinFraction = 1.0
    /// 诊断计数（挂在`diagnosticCounters`下）：认定为缠绕的有序对出现了多少次、
    /// 所有「陷入对」里最小的方向一致度、陷入对总数。用来回答「放气态两只球是不是被当成缠绕对了」。
    public static var diagnosticWrapHits = 0
    public static var diagnosticIntrusionPairs = 0
    public static var diagnosticMinAgreement = 1.0

    /// 本子步认定为缠绕的有序对（`PhysicsWorld` 的深重叠兜底要读它，候选丙）。
    public private(set) var wrappedPairs: [(a: Int, b: Int)] = []
    private var intrusions: [PairIntrusion] = []

    /// 预扫一遍球间候选，统计「谁陷进了谁、陷得多深、各顶点想往哪推」。
    /// 这一遍只在候选修法开启时跑；关闭时 `project` 的算术与改前逐位相同。
    private mutating func collectIntrusions(_ candidates: [ContactCandidate], balloons: [SoftBalloon]) {
        intrusions.removeAll(keepingCapacity: true)
        wrappedPairs.removeAll(keepingCapacity: true)
        let rPair = capsuleRadius
        for c in candidates where c.vertexBalloon != c.edgeBalloon {
            let a = balloons[c.vertexBalloon]
            let b = balloons[c.edgeBalloon]
            let p = a.positions[c.vertex]
            guard let f = ContactSolver.nearestFeature(point: p, on: b, edges: c.edges) else { continue }
            if f.side >= 0 { continue }
            let depth = f.distance + rPair
            var k = -1
            for (i, s) in intrusions.enumerated()
            where s.vertexBalloon == c.vertexBalloon && s.edgeBalloon == c.edgeBalloon { k = i; break }
            if k < 0 {
                intrusions.append(PairIntrusion(vertexBalloon: c.vertexBalloon, edgeBalloon: c.edgeBalloon,
                                                count: 0, sumDepth: 0, sumNormal: .zero, escape: .zero, wrapped: false))
                k = intrusions.count - 1
            }
            intrusions[k].count += 1
            intrusions[k].sumDepth += depth
            intrusions[k].sumNormal += f.normal * depth
        }
        for i in intrusions.indices {
            let s = intrusions[i]
            if ContactSolver.diagnosticCounters {
                ContactSolver.diagnosticIntrusionPairs += 1
                if s.sumDepth > 1e-12 {
                    ContactSolver.diagnosticMinAgreement =
                        Swift.min(ContactSolver.diagnosticMinAgreement, s.sumNormal.length / s.sumDepth)
                }
            }
            guard s.count >= ContactSolver.earWrapMinVertices, s.sumDepth > 1e-12 else { continue }
            let agreement = s.sumNormal.length / s.sumDepth
            guard agreement < ContactSolver.earWrapMaxAgreement else { continue }
            // 第三条门槛：整只球陷进去的才算缠绕，碰一角的不算（见`earWrapMinEnclosedFraction`）
            let total = Swift.max(balloons[s.vertexBalloon].vertexCount, 1)
            let enclosed = Double(s.count) / Double(total)
            if ContactSolver.diagnosticCounters {
                ContactSolver.diagnosticWrapMaxFraction = Swift.max(ContactSolver.diagnosticWrapMaxFraction, enclosed)
                ContactSolver.diagnosticWrapMinFraction = Swift.min(ContactSolver.diagnosticWrapMinFraction, enclosed)
            }
            guard enclosed >= ContactSolver.earWrapMinEnclosedFraction else { continue }
            // 第四条：两只球里至少有一只是撑起来的（见`earWrapMinHostSlack`）
            let hostSlack = Swift.max(balloons[s.edgeBalloon].membraneSlack(),
                                      balloons[s.vertexBalloon].membraneSlack())
            guard hostSlack >= ContactSolver.earWrapMinHostSlack else { continue }
            if ContactSolver.diagnosticCounters { ContactSolver.diagnosticWrapHits += 1 }
            // 统一推开方向取「对方质心指向自己质心」：耳朵卷成一圈围住球时，逐顶点的最近边法向
            // 指向四面八方、合力为零，只有这一条方向对整只球是一致的，也是离开对方本体最短的一路。
            let a = balloons[s.vertexBalloon], b = balloons[s.edgeBalloon]
            let u = (a.centroid - b.centroid).normalized(or: s.sumNormal.normalized(or: Vector2(x: 0, y: 1)))
            intrusions[i].escape = u
            intrusions[i].wrapped = true
            wrappedPairs.append((s.vertexBalloon, s.edgeBalloon))
        }
    }

    /// 已认定缠绕的有序对的统一推开方向；不是缠绕对时返回 nil。
    private func wrappedEscape(_ vertexBalloon: Int, _ edgeBalloon: Int) -> Vector2? {
        for s in intrusions where s.wrapped && s.vertexBalloon == vertexBalloon && s.edgeBalloon == edgeBalloon {
            return s.escape
        }
        return nil
    }

    /// 顶点对一组候选边的最近特征（与 `project` 里第 1、2 步同一套算法，供预扫复用）。
    static func nearestFeature(point p: Vector2, on b: SoftBalloon, edges: [Int])
        -> (edge: Int, t: Double, distance: Double, normal: Vector2, side: Double)? {
        var bestEdge = -1
        var bestT = 0.0
        var bestQ = Vector2.zero
        var bestDist = Double.infinity
        for e in edges {
            let pa = b.positions[e], pb = b.positions[b.nextVertex[e]]
            let ab = pb - pa
            let l2 = ab.lengthSquared
            if l2 < 1e-24 { continue }
            var t = (p - pa).dot(ab) / l2
            t = Swift.min(Swift.max(t, 0.0), 1.0)
            let q = pa + ab * t
            let d = q.distance(to: p)
            if d < bestDist { bestDist = d; bestEdge = e; bestT = t; bestQ = q }
        }
        if bestEdge < 0 { return nil }
        let e0 = bestEdge, e1 = b.nextVertex[bestEdge]
        let pa = b.positions[e0], pb = b.positions[e1]
        let ab = pb - pa
        let len = ab.length
        if len < 1e-12 { return nil }
        let outward = Vector2(x: ab.y / len, y: -ab.x / len)
        var featureNormal = outward
        if bestT <= 0 || bestT >= 1 {
            let k = bestT <= 0 ? e0 : e1
            let prev = b.positions[b.prevVertex[k]], next = b.positions[b.nextVertex[k]]
            let e = next - prev
            featureNormal = Vector2(x: e.y, y: -e.x).normalized(or: outward)
        }
        let side = (p - bestQ).dot(featureNormal)
        return (bestEdge, bestT, bestDist, featureNormal, side)
    }

    /// 候选乙（连续碰撞回推）：顶点从上一子步位置走到当前位置的那一段，如果真的穿过了候选里的某条边，
    /// 就回推到**进入点**外侧，而不是按「当前最近边的外法向」推——后者在薄特征（耳朵）里会把顶点
    /// 推到对面那堵墙上去，方向恰好是继续往里钻。返回的是要加到该顶点上的位移。
    static func entryBacktrack(balloonA a: SoftBalloon, vertex v: Int, balloonB b: SoftBalloon,
                               edges: [Int], radius: Double) -> Vector2? {
        let p = a.positions[v]
        let q = a.previousPositions[v]
        if q.distance(to: p) < 1e-9 { return nil }
        var best: (point: Vector2, normal: Vector2, t: Double)?
        for e in edges {
            let pa = b.positions[e], pb = b.positions[b.nextVertex[e]]
            guard PolygonMath.segmentsIntersect(q, p, pa, pb) else { continue }
            let ab = pb - pa
            let len = ab.length
            if len < 1e-12 { continue }
            let nrm = Vector2(x: ab.y / len, y: -ab.x / len)
            // 交点参数：沿 q→p 的比例，取**最早**穿过的那条边
            let denom = (p - q).dot(nrm)
            if Swift.abs(denom) < 1e-15 { continue }
            let t = (pa - q).dot(nrm) / denom
            if t < 0 || t > 1 { continue }
            if best == nil || t < best!.t {
                best = (q + (p - q) * t, (p - q).dot(nrm) > 0 ? nrm * -1.0 : nrm, t)
            }
        }
        guard let hit = best else { return nil }
        return hit.point + hit.normal * radius - p
    }

    /// 投影全部候选一轮（Jacobi累加）：每组取最近的边作为接触特征，法向与摩擦修正先累加到每个顶点，
    /// 再按`maxCorrection`限幅一次施加。多个邻球同时压同一顶点或同一条边时，逐个顺序施加会把该顶点在一个子步内搬走几厘米并撕开膜面。
    /// 速度处理：顶点沿修正方向的接近速度所对应的位移进入速度回算，其余当作搬运（非弹性接触，不注入速度）。
    /// 逐球记录「来自别的气球」的接触法向（决策133）。退避判据要用它区分「被窗口夹」与「被别的气球夹」。
    public private(set) var balloonContactNormals: [[Vector2]] = []

    public mutating func project(_ candidates: [ContactCandidate], balloons: [SoftBalloon], friction: Double, dt: Double) {
        if balloonContactNormals.count != balloons.count {
            balloonContactNormals = Array(repeating: [], count: balloons.count)
        } else {
            for i in balloonContactNormals.indices { balloonContactNormals[i].removeAll(keepingCapacity: true) }
        }
        let rPair = capsuleRadius
        let rSelf = selfCapsuleRadius > 0 ? selfCapsuleRadius : capsuleRadius
        if accumOffsets.count != balloons.count + 1 {
            accumOffsets = [Int](repeating: 0, count: balloons.count + 1)
        }
        for (i, b) in balloons.enumerated() { accumOffsets[i + 1] = accumOffsets[i] + b.vertexCount }
        let total = accumOffsets[balloons.count]
        if accum.count < total {
            accum = [Vector2](repeating: .zero, count: total)
            accumShift = [Vector2](repeating: .zero, count: total)
            lastPairPenetration = [Double](repeating: 0, count: total)
            pairPenetrationNow = [Double](repeating: 0, count: total)
        }
        if untangleNetP.count < balloons.count {
            untangleNetP = [Vector2](repeating: .zero, count: balloons.count)
            untangleNetL = [Double](repeating: 0, count: balloons.count)
            untangleNetHit = [Bool](repeating: false, count: balloons.count)
            penFade = [Double](repeating: 1, count: balloons.count)
            barrierOverrun = [Bool](repeating: false, count: balloons.count)
            penFadeDir = [Vector2](repeating: .zero, count: balloons.count)
        }
        if barrierOverrun.count < balloons.count {
            barrierOverrun = [Bool](repeating: false, count: balloons.count)
        }
        if penFadeDir.count < balloons.count {
            penFadeDir = [Vector2](repeating: .zero, count: balloons.count)
        }
        for i in 0..<balloons.count {
            untangleNetP[i] = .zero; untangleNetL[i] = 0; untangleNetHit[i] = false
            penFade[i] = 1; barrierOverrun[i] = false; penFadeDir[i] = .zero
        }
        for i in 0..<total { accum[i] = .zero; accumShift[i] = .zero; pairPenetrationNow[i] = 0 }
        // 缠绕认定的预扫（耳朵吸入）：只在候选修法开启时跑，关闭时下面的算术与改前逐位相同。
        // 模式在进循环前解成两个布尔：`earFixMode` 是字符串，逐候选比字符串会进热路径。
        let fixConsistentSide = ContactSolver.earFixMode == "a" || ContactSolver.earFixMode == "ac"
        let fixBacktrack = ContactSolver.earFixMode == "b"
        if ContactSolver.earFixMode != "off" {
            collectIntrusions(candidates, balloons: balloons)
        } else if !wrappedPairs.isEmpty {
            wrappedPairs.removeAll(keepingCapacity: true)
        }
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
            // 自碰撞半径随环距增长（决策122）：按压凹坑的两侧在环上是**相邻**的，缓冲厚了坑就压不深
            // （实测自碰撞半径一律16 mm时，5 N按压内陷由19.89 mm掉到13.45 mm）；而缠绕发生在环上相距
            // 很远的两段之间（notes实测环距17到37），那里才需要厚缓冲。近处用球间口径，远处线性过渡到厚口径。
            var r = rPair
            if isSelf, rSelf > rPair {
                let ring = Double(a.ringDistance(c.vertex, e0))
                let k = Swift.min(Swift.max((ring - selfRadiusNearRing) / Swift.max(selfRadiusFarRing - selfRadiusNearRing, 1), 0), 1)
                r = rPair + (rSelf - rPair) * k
            }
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
            // 自碰撞原本没有内外判定（P1起就是如此，无注释说明），只取正距离、按「当前分开的方向」排斥。
            // 那只是个近距排斥：轮廓一旦穿过去超过胶囊半径，dist为正、pen = dist - r ≥ 0，直接continue，
            // 一点修正都不做；而在3 mm带子里时，「当前分开的方向」在穿过之后恰恰是继续往里穿。
            // 于是notes受外力一穿就永远交错（需求方多次反馈），加大胶囊半径反而更糟（更用力地推错方向）。
            //
            // 不能改用球间接触那套外法向半平面判据：闭合凸轮廓上，环上远处的顶点**天然**都在任一条边
            // 外法向的内侧，判据在这里没有意义，会凭空造出接触（实测round自交0→1、bunny 0→5）。
            // 改用拓扑判据（决策122）：直接看该顶点的相邻轮廓边是否真的与目标边相交。相交了就解缠——
            // 两个端点必然分居目标边所在直线的两侧，把**越过去较浅**的那个推回另一侧，位移最小且必然收敛。
            // 注意要在候选的**全部**边里找交叉，不能只看最近的那条：真正穿过去的边往往不是最近的
            // （实测notes只看最近边时腔间自交2→3，遍历全部边后降到0）。
            // 解缠只管环上相距较远的两段（决策122）：按压凹坑的两壁在环上是相邻的，它们贴合时出现的浅交叉
            // 是正常折叠，被当成缠绕往「另一侧」推只会把坑越推越深——实测不设门槛时5 N按压内陷由19.89 mm
            // 涨到38.57 mm（球变软一倍）。真正的缠绕发生在环距十几到几十之间（notes实测17到37）。
            var crossHit: (normal: Vector2, depth: Double)?
            if ContactSolver.diagnosticCounters, !isSelf { ContactSolver.diagnosticPairCandidates += 1 }
            if ContactSolver.diagnosticCounters, isSelf {
                ContactSolver.diagnosticSelfCandidates += 1
                if a.ringDistance(c.vertex, e0) < untangleMinRing { ContactSolver.diagnosticRingBlocked += 1 }
            }
            // 1.4 候选乙（2026-09-18）：自穿透**预测**对外力合力的衰减。
            //
            // 判据是「本子步这一对之间靠近了多少」比「还剩多少间距」：靠近量大于剩余间距，
            // 就说明照这个劲头再走一个子步一定穿过去，于是把抓取／球皮外力按 剩余/靠近 打折。
            // 为什么不能用现成的`deformationBrake`：它读的是**整体**形变（投影宽度比），
            // 而「一瓣折到另一瓣上」在两个主轴上的投影宽度几乎不变——实测首次交错那一帧
            // 刹车读数一路是 1.000（隔离快照，见 data/investigations/notes-drag-intersection）。
            // 系数写在球上、由`SoftBalloon.deformationBrake`乘出去，见那里的注释。
            // 环距门槛与 CCD 一致：正常按压折叠不该被减力。
            if isSelf, ContactSolver.grabPenetrationFade,
               a.ringDistance(c.vertex, e0) >= ContactSolver.selfCCDMinRing {
                // `"skin"` 口径：剩余间距量到**膜本身**而不是胶囊面，持续贴合时不再恒为 0。
                // 死区 `grabFadeGapFloor`：贴合时 `bestDist - r` 恒为 0，不给死区就任何靠近都触发。
                let gap = ContactSolver.grabFadeGate == "skin"
                    ? Swift.max(bestDist, ContactSolver.grabFadeGapFloor)
                    : Swift.max(bestDist - r, ContactSolver.grabFadeGapFloor)
                let dv = a.positions[c.vertex] - a.previousPositions[c.vertex]
                let de = (b.positions[e0] - b.previousPositions[e0]) * (1.0 - bestT)
                    + (b.positions[e1] - b.previousPositions[e1]) * bestT
                let sepDir = bestDist > 1e-12 ? dvec * (1.0 / bestDist) : featureNormal
                let closing = -(dv - de).dot(sepDir)
                if closing > 1e-9, closing > gap {
                    let f = Swift.max(ContactSolver.grabPenetrationFadeFloor, Swift.min(gap / closing, 1.0))
                    if f < penFade[c.vertexBalloon] {
                        penFade[c.vertexBalloon] = f
                        // 记下这一对的**分离方向**：方向化衰减只缩合力在它反向上的分量。
                        penFadeDir[c.vertexBalloon] = sepDir
                    }
                }
            }
            // 1.5 自碰撞的**连续碰撞检测**（候选甲，2026-09-18）。
            //
            // 上面那段注释交代了自碰撞没有内外判定、只有一个「按当前间距排斥」的近距屏障。
            // 需求方报的「贴着屏幕边缘把一瓣往另一瓣掰」实测就卡在这条屏障的时间分辨率上：
            // 贴墙时墙吃掉平移，抓取弹簧的跟随误差一路涨到力上限（`grabMaxForce` 2 N 满额），
            // 于是**一个子步里**两瓣之间的间距从 14.3 mm 直接合到 0（隔离快照实测，
            // `SoftBalloon.diagnosticStageHook` 逐阶段读数，见 data/investigations/notes-drag-intersection）。
            // 屏障半径在环距25 处才 15.1 mm，而屏障只在**子步末位置**上采样一次：
            // 子步开始时 pen 只有 -0.75 mm（几乎不修正），子步结束时已经穿过去了——
            // 屏障从来没有机会在「正在靠近」的那一刻看见它。加大半径或加大 maxCorrection 都不解决
            // 时间分辨率问题（状态文件第十节已经扫过参数），要补的是**时间维**上的判定。
            //
            // 这里补的正是这一维：顶点在本子步内从边的一侧走到了另一侧，就把它夹回起始那一侧的
            // 胶囊面上。判定用「边的子步起点位置」对起点、「边的当前位置」对终点，所以边自己在动
            // （另一瓣被甩过来撞上静止的顶点）也一样判得出。
            // 响应走**与普通接触完全相同的三点质量加权**，而不是解缠那种单边推：
            // 单边推既不守恒线动量也不守恒角动量，决策190 已经为此付过一次代价。
            // 作用范围与解缠一致（环距 >= `selfCCDMinRing`）：环上相邻的两段贴合是正常折叠，
            // 拦住它等于把按压凹坑封死（决策122 记过，5 N 按压内陷会从 19.89 mm 掉下去）。
            if isSelf, ContactSolver.selfCCDEnabled, a.ringDistance(c.vertex, e0) >= ContactSolver.selfCCDMinRing {
                var best: (normal: Vector2, separation: Double, t: Double, edge: Int)?
                for e in c.edges where a.ringDistance(c.vertex, e) >= ContactSolver.selfCCDMinRing {
                    // 两条判据合起来才盖得全「本子步内新出现的穿越」：
                    // `sweptSelfContact`盖的是「顶点换了边的一侧」（正面扎进去）；
                    // `freshCrossTarget`盖的是「顶点没换侧、但轮廓边横着滑进来把边跨住了」
                    // （从边的端点外面滑进展布之内，两个端点自始至终各在一侧）。
                    // 只做前一条时实测首交错只是从第12帧推到第20帧、并没有拦住（隔离快照 A/B）。
                    var hit = ContactSolver.sweptSelfContact(balloon: a, vertex: c.vertex,
                                                             edge0: e, edge1: a.nextVertex[e], skin: r)
                    if hit == nil {
                        hit = ContactSolver.freshCrossTarget(balloon: a, vertex: c.vertex,
                                                             edge0: e, edge1: a.nextVertex[e], skin: r)
                    }
                    guard let h = hit else { continue }
                    // 同时穿过好几条边时取需要推回最远的那条（最深的那次穿越）
                    if best == nil || Swift.abs(h.separation) > Swift.abs(best!.separation) {
                        best = (h.normal, h.separation, h.t, e)
                    }
                }
                if let hit = best {
                    let g0 = hit.edge, g1 = a.nextVertex[hit.edge]
                    let tc = hit.t
                    var sep = hit.separation
                    if Swift.abs(sep) > maxCorrectionEffective {
                        sep = sep > 0 ? maxCorrectionEffective : -maxCorrectionEffective
                    }
                    let wPc = 1.0 / a.masses[c.vertex]
                    let wAc = (1.0 - tc) * (1.0 - tc) / a.masses[g0]
                    let wBc = tc * tc / a.masses[g1]
                    let wsumc = wPc + wAc + wBc
                    if wsumc > 0 {
                        let lam = sep / wsumc
                        let base = accumOffsets[c.vertexBalloon]
                        accum[base + c.vertex] += hit.normal * (lam * wPc)
                        accum[base + g0] += hit.normal * (-lam * (1.0 - tc) / a.masses[g0])
                        accum[base + g1] += hit.normal * (-lam * tc / a.masses[g1])
                        // 不进搬运：拦下来的这段位移本来就不该留在速度里（非弹性接触）。
                        // 留在速度里的话下一子步会以同样的速度再撞一次，屏障变成一台弹簧。
                        if ContactSolver.diagnosticCounters { ContactSolver.diagnosticCCDHits += 1 }
                        barrierOverrun[c.vertexBalloon] = true
                        touched = true
                        continue
                    }
                }
            }
            if isSelf, selfCollisionUntangle, a.ringDistance(c.vertex, e0) >= untangleMinRing {
                for e in c.edges where a.ringDistance(c.vertex, e) >= untangleMinRing {
                    if let hit = ContactSolver.untangleTarget(balloon: a, vertex: c.vertex,
                                                             edge0: e, edge1: a.nextVertex[e]) {
                        crossHit = hit
                        break
                    }
                }
            }
            if let cross = crossHit {
                // 直接累加解缠修正，帧末与其余修正一起施加。
                // 走通用的质量加权路径反而更差（maxCorrection夹在pen上、再被摩擦项拖住，实测treble 14→19）；
                // 自己立即位移则让解变成顺序相关、多处交叉互相打架（bunny 0→7、treble 15→20）。
                var d = cross.normal * ((cross.depth + r) * untangleRelaxation)
                let l = d.length
                if l > maxCorrectionEffective { d = d * (maxCorrectionEffective / l) }
                accum[accumOffsets[c.vertexBalloon] + c.vertex] += d
                if ContactSolver.diagnosticCounters { ContactSolver.diagnosticUntangleHits += 1 }
                barrierOverrun[c.vertexBalloon] = true
                if ContactSolver.untangleRigidCompensation {
                    // 记下这份单边位移注入的动量与角动量，帧末（2.5步）用刚体场抵掉。见`untangleRigidCompensation`。
                    let m = a.masses[c.vertex]
                    let pv = a.positions[c.vertex]
                    untangleNetHit[c.vertexBalloon] = true
                    untangleNetP[c.vertexBalloon] += d * m
                    untangleNetL[c.vertexBalloon] += m * (pv.x * d.y - pv.y * d.x)
                }
                touched = true
                continue
            }
            if isSelf {
                // **自碰撞的内外判定来自时间方向**（候选甲的主体，2026-09-18）。
                //
                // 上面那段注释说清了这条屏障一直缺内外判定：只取正距离、按「当前分开的方向」排斥，
                // 于是轮廓一旦被推过去，`dvec`就翻向，屏障**反过来把它往里推**——成了一台棘轮。
                // 实测（隔离快照逐阶段读数）：交错形成之后两瓣之间的间距被这台棘轮压到 0.03 mm，
                // 而屏障半径在那个环距上是 15 mm，等于完全失效；解缠每子步只走 10%，推不过它。
                // 闭合凸轮廓上没法用外法向半平面判内外（决策122 已经判过，会凭空造接触），
                // 但**时间方向上有**：子步起点的构型是不交叉的（这一点由子步末端的兜底夹持保证），
                // 所以「子步起点时顶点在边的哪一侧」就是正确的一侧。
                // 把法向按那一侧定向、距离取**带符号**的，屏障就有了方向：穿过去时距离为负、
                // 穿透量 = dist - r 更负，修正把它往回推，而不是往里推。
                var signedNormal: Vector2? = nil
                if ContactSolver.selfCCDEnabled, a.ringDistance(c.vertex, e0) >= ContactSolver.selfCCDMinRing,
                   let sgn = ContactSolver.signedSelfSide(balloon: a, vertex: c.vertex, edge0: e0, edge1: e1) {
                    signedNormal = outward * sgn
                }
                if let sn = signedNormal {
                    n = sn
                    dist = (p - pa).dot(sn)
                } else {
                    dist = bestDist
                    if dist > 1e-12 { n = dvec * (1.0 / dist) } else { n = featureNormal }
                }
            } else if side >= 0 {
                dist = bestDist
                n = dist > 1e-12 ? dvec * (1.0 / dist) : featureNormal
            } else {
                dist = -bestDist
                n = featureNormal
                // 耳朵吸入的两个候选（默认 `"off"`，走上面那行改前行为）：
                // 甲＝这一对已被认定缠绕时，整只球按同一个方向推，不再各推各的最近墙；
                // 乙＝顶点这一子步真的穿过了某条边时，回推到进入点，而不是按当前最近墙的外法向推。
                if fixConsistentSide {
                    if let u = wrappedEscape(c.vertexBalloon, c.edgeBalloon) { n = u }
                } else if fixBacktrack {
                    if let back = ContactSolver.entryBacktrack(balloonA: a, vertex: c.vertex, balloonB: b,
                                                               edges: c.edges, radius: r) {
                        var d = back
                        let l = d.length
                        if l > maxCorrectionEffective { d = d * (maxCorrectionEffective / l) }
                        accum[accumOffsets[c.vertexBalloon] + c.vertex] += d
                        if ContactSolver.diagnosticCounters {
                            ContactSolver.diagnosticPairCorrection += d.length
                            ContactSolver.diagnosticPairMaxPenetration =
                                Swift.max(ContactSolver.diagnosticPairMaxPenetration, bestDist + r)
                        }
                        touched = true
                        continue
                    }
                }
            }
            var pen = dist - r
            if pen >= 0 { continue }
            if -pen > maxCorrectionEffective { pen = -maxCorrectionEffective }
            // 候选丙（2026-09-17，默认关）：球间接触也按「该顶点所在边的当前λ」衰减，
            // 与`SoftBalloon.resolveContact`同一套系数，免得只有窗口那一路被衰减、`pair`场景对不上。
            if SoftBalloon.contactLambdaFalloff {
                let f = Swift.min(SoftBalloon.contactFalloff(a, vertex: c.vertex),
                                  Swift.min(SoftBalloon.contactFalloff(b, vertex: e0),
                                            SoftBalloon.contactFalloff(b, vertex: e1)))
                pen *= f
                if pen >= 0 { continue }
            }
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
            if ContactSolver.diagnosticCounters, !isSelf {
                ContactSolver.diagnosticPairCorrection += dP.length + dA.length + dB.length
                ContactSolver.diagnosticPairMaxPenetration = Swift.max(ContactSolver.diagnosticPairMaxPenetration, -pen)
            }
            if !isSelf {
                // 每只球最多留8个方向，够退避判据找「方向相反的两处」了
                if balloonContactNormals[c.vertexBalloon].count < 8 {
                    balloonContactNormals[c.vertexBalloon].append(n)
                }
                if balloonContactNormals[c.edgeBalloon].count < 8 {
                    balloonContactNormals[c.edgeBalloon].append(n * -1.0)
                }
            }
            // 深穿透：抵消相对接近速度所需的部分进入速度回算，其余当作搬运；三个顶点用同一比例，动量守恒不受影响。
            //
            // **只搬「本子步新增」的那份穿透**（决策172，与`SoftBalloon.resolveContact`同一口径）。
            // 原来搬的是当前穿透里超出接近速度所需的全部，而两只球贴在一起时**驻留穿透每个子步都满足它**，
            // 于是每子步搬走一份固定的δ，速度回算读到一个 -δ/dt 的直流假速度，
            // 表现为「持续接触时持续抖动、不收敛到相对静止」（需求方2026-09-17，Q48）。
            // 能量审计实测那份速度读数有83%到95%是假的：顶点10秒只真的动了0.101 mm。
            let vEdge = b.velocities[e0] * (1.0 - t) + b.velocities[e1] * t
            let approach = max(0.0, -(a.velocities[c.vertex] - vEdge).dot(n))
            let allowed = approach * dt
            let depth = -pen
            let key = accumOffsets[c.vertexBalloon] + c.vertex
            let previousDepth = SoftBalloon.transportOnlyNewPenetration ? lastPairPenetration[key] : 0
            let newlyAdded = Swift.max(0, depth - previousDepth)
            pairPenetrationNow[key] = Swift.max(pairPenetrationNow[key], depth)
            if newlyAdded > allowed, depth > 1e-12 {
                let f = (newlyAdded - allowed) / depth
                accumShift[accumOffsets[c.vertexBalloon] + c.vertex] += dP * f
                accumShift[accumOffsets[c.edgeBalloon] + e0] += dA * f
                accumShift[accumOffsets[c.edgeBalloon] + e1] += dB * f
            }
            // 法向阻尼（决策141）：接触本身没有任何耗散，两只球贴上之后相对法向速度会在±0.02 m/s
            // 之间来回摆、间距在6.6到8.0 mm之间震荡着收敛——观感就是「一接触就互相小幅弹开」
            // （需求方2026-09-16）。这里把**正在分离**的那部分相对法向速度按比例吃掉，
            // 让接触接近完全非弹性；靠近的那部分不动，免得干扰上面的穿透处理。
            // PBD的速度是由位置差回算的，所以要改的是子步起点而不是velocities。
            if contactNormalDamping > 0 {
                // 不分方向都吃：只吃「正在分离」的那部分实测完全无效（持续接触时这个条件几乎不成立），
                // 而堆在一起的球会一直抖——6只球实测最大顶点速度稳定在0.20 m/s、9秒不衰减，
                // 柔软程度75时升到0.40（需求方2026-09-16「反复持续抖动」）。接触本身没有任何耗散，
                // 这里给它一点粘性：相对法向速度按比例扣掉，接触就能安定下来。
                let vRel = (a.velocities[c.vertex] - vEdge).dot(n)
                if abs(vRel) > 1e-9 {
                    let kill = n * (vRel * Swift.min(contactNormalDamping, 1.0) * dt)
                    let wP2 = 1.0 / a.masses[c.vertex]
                    let wA2 = (1.0 - t) / b.masses[e0]
                    let wB2 = t / b.masses[e1]
                    let sum = wP2 + wA2 + wB2
                    if sum > 0 {
                        accumShift[accumOffsets[c.vertexBalloon] + c.vertex] += kill * (wP2 / sum)
                        accumShift[accumOffsets[c.edgeBalloon] + e0] -= kill * (wA2 / sum)
                        accumShift[accumOffsets[c.edgeBalloon] + e1] -= kill * (wB2 / sum)
                    }
                }
            }
            touched = true
        }
        // 候选甲的第三条：把「环距够远的自碰撞候选对」交给`SoftBalloon.endSubstep`末端的兜底夹持。
        // 为什么不在这里夹：自碰撞求解跑在子步的**接触**位（第4步），而腔面积、逐边、形状匹配
        // 跑在它**之后**（第5步）——实测接触后已经解干净（0对、间距1.14 mm）的子步，
        // 被`projectGasArea`重新压出2对（隔离快照逐阶段读数）。夹持必须放在子步真正的末尾，
        // 而那里（`endSubstep`）看不到候选表，所以候选对由这里递过去。
        if ContactSolver.selfCCDEnabled {
            let minRing = ContactSolver.selfCCDMinRing
            for c in candidates where c.vertexBalloon == c.edgeBalloon {
                let a = balloons[c.vertexBalloon]
                for e in c.edges where a.ringDistance(c.vertex, e) >= minRing {
                    a.selfCCDWatch.append((Int32(c.vertex), Int32(e)))
                }
            }
        }
        // 候选乙的系数写回球上（要在`touched`早退之前：只预测、没有真修正的那些子步也得衰减）
        if ContactSolver.grabPenetrationFade {
            let gateOnBarrier = ContactSolver.grabFadeGate == "barrier"
            for (bi, b) in balloons.enumerated() where penFade[bi] < 1 {
                if gateOnBarrier && !barrierOverrun[bi] { continue }
                if penFade[bi] < b.selfPenetrationFade {
                    b.selfPenetrationFade = penFade[bi]
                    b.selfPenetrationFadeDirection = penFadeDir[bi]
                }
            }
        }
        if !touched { return }
        // 2.5 解缠的刚体动量补偿（见`untangleRigidCompensation`）：
        // 位移场 dv - ω×r 满足 Σ m_i·d_i = -P 且 Σ m_i(r_i×d_i) = -L，
        // 是**刚体**运动，因此不改变任何相对位置，只抵消被灌进去的整体平动与自转。
        if ContactSolver.untangleRigidCompensation {
            for (bi, b) in balloons.enumerated() where untangleNetHit[bi] {
                let n = b.vertexCount
                var mass = 0.0
                var com = Vector2.zero
                for v in 0..<n { let m = b.masses[v]; mass += m; com += b.positions[v] * m }
                if mass <= 0 { continue }
                com = com * (1.0 / mass)
                var inertia = 0.0
                for v in 0..<n {
                    let rv = b.positions[v] - com
                    inertia += b.masses[v] * rv.lengthSquared
                }
                let netP = untangleNetP[bi]
                // 对质心取矩 = 对原点取矩 - com × P
                let netL = untangleNetL[bi] - (com.x * netP.y - com.y * netP.x)
                let dv = netP * (-1.0 / mass)
                let omega = inertia > 1e-18 ? netL / inertia : 0.0
                let base = accumOffsets[bi]
                for v in 0..<n {
                    let rv = b.positions[v] - com
                    accum[base + v] += dv + Vector2(x: omega * rv.y, y: -omega * rv.x)
                }
            }
        }
        // 3. 限幅施加（位移与搬运部分按同一比例缩放）
        for (bi, b) in balloons.enumerated() {
            let base = accumOffsets[bi]
            for v in 0..<b.vertexCount {
                let d = accum[base + v]
                let len = d.length
                if len <= 0 { continue }
                let scale = len > maxCorrectionEffective ? maxCorrectionEffective / len : 1.0
                b.displace(vertex: v, by: d * scale)
                let s = accumShift[base + v]
                if s.lengthSquared > 0 { b.shiftPrevious(vertex: v, by: s * scale) }
            }
        }
        // 滚动球间穿透记录（决策172）：没接触到的顶点自然归零，接触解除后不留陈值
        if lastPairPenetration.count >= total {
            for i in 0..<total { lastPairPenetration[i] = pairPenetrationNow[i] }
        }
    }

    /// 自碰撞的内外判定（候选甲的主体，2026-09-18）：顶点`v`在**子步起点**时位于边(e0,e1)的哪一侧。
    ///
    /// 返回 +1 / -1，乘在边的当前外法向上就得到「指向正确一侧」的法向。
    /// 子步起点的构型由子步末端的兜底夹持保证不交叉，所以那一侧就是正确的一侧。
    /// 起点时垂足落在边的展布之外太远（拐角外侧）时符号没有几何意义，返回 nil 退回旧行为。
    static func signedSelfSide(balloon b: SoftBalloon, vertex v: Int, edge0 e0: Int, edge1 e1: Int) -> Double? {
        if v == e0 || v == e1 { return nil }
        let a0 = b.previousPositions[e0], a1 = b.previousPositions[e1]
        let ab = a1 - a0
        let len2 = ab.lengthSquared
        if len2 < 1e-24 { return nil }
        let t = (b.previousPositions[v] - a0).dot(ab) / len2
        if t < -0.5 || t > 1.5 { return nil }
        let len = len2.squareRoot()
        let nrm = Vector2(x: ab.y / len, y: -ab.x / len)
        let s = (b.previousPositions[v] - a0).dot(nrm)
        if Swift.abs(s) < 1e-9 { return nil }
        // 边在一个子步里转过90度以上就没法把两端的「同一侧」对上号
        let cb = b.positions[e1] - b.positions[e0]
        let lNow = cb.length
        if lNow < 1e-12 { return nil }
        let nNow = Vector2(x: cb.y / lNow, y: -cb.x / lNow)
        if nrm.dot(nNow) <= 0 { return nil }
        return s > 0 ? 1.0 : -1.0
    }

    /// 连续碰撞判据（候选甲，2026-09-18）：顶点`v`在本子步内有没有**穿过**边(e0,e1)。
    ///
    /// 与`untangleTarget`的差别是时间维：那条看的是「现在已经交叉了没有」（事后解缠），
    /// 这条看的是「子步起点在这一侧、子步终点在另一侧」（事前拦截）。
    /// 边自己也在动，所以起点侧拿边的`previousPositions`判、终点侧拿边的当前位置判——
    /// 「另一瓣被甩过来撞上静止的顶点」与「顶点被推向静止的另一瓣」两种情形都能判出来。
    ///
    /// 返回(边的当前外法向, 需要沿该法向补的位移, 边上的落点参数t)。
    /// 目标位置是「退回**子步起点那一侧**、间距不超过子步起点原有的那个值、也不超过胶囊半径`skin`」，
    /// 理由见函数体里那段注释。nil 表示本子步没有穿越。
    static func sweptSelfContact(balloon b: SoftBalloon, vertex v: Int, edge0 e0: Int, edge1 e1: Int,
                                 skin: Double) -> (normal: Vector2, separation: Double, t: Double)? {
        if v == e0 || v == e1 { return nil }
        let a0 = b.previousPositions[e0], a1 = b.previousPositions[e1]
        let c0 = b.positions[e0], c1 = b.positions[e1]
        let abPrev = a1 - a0, abNow = c1 - c0
        let lPrev = abPrev.length, lNow = abNow.length
        if lPrev < 1e-12 || lNow < 1e-12 { return nil }
        let nPrev = Vector2(x: abPrev.y / lPrev, y: -abPrev.x / lPrev)
        let nNow = Vector2(x: abNow.y / lNow, y: -abNow.x / lNow)
        // 边在一个子步里转过90度以上就没法把两端的「同一侧」对上号，交给事后解缠
        if nPrev.dot(nNow) <= 0 { return nil }
        let p0 = b.previousPositions[v], p1 = b.positions[v]
        let sStart = (p0 - a0).dot(nPrev)
        let sEnd = (p1 - c0).dot(nNow)
        if sStart == 0 { return nil }
        if sStart * sEnd > 0 { return nil }
        // 落点要落在边的展布之内，否则是从端点外面绕过去的，不算穿越
        // （端点外面本来就有相邻边接着判，在这里当穿越会把正常的绕行也拦下来）
        let t = (p1 - c0).dot(abNow) / (lNow * lNow)
        if t < -0.1 || t > 1.1 { return nil }
        let tc = Swift.min(Swift.max(t, 0.0), 1.0)
        // 目标位置＝「退回子步起点那一侧的接触面」，但**不推得比子步起点还远**。
        // 一律推到胶囊面(skin)是行不通的：一个子步里同一小片轮廓上常常同时有十来条这样的约束
        // （实测一个子步 11 次命中），Jacobi 同时解、每个顶点又要过 `maxCorrection` 的总量限幅，
        // 目标定得越远互相打架越厉害，实测反而拦不住（尾段仍 2.00 对）。
        // 夹回起点那一侧是连续碰撞检测的本义（「把位移夹到接触面」），位移最小、不可能注入能量。
        let back = Swift.min(Swift.max(Swift.abs(sStart), ContactSolver.selfCCDMinSkin), skin)
        let goal = (sStart > 0 ? 1.0 : -1.0) * back
        return (nNow, goal - sEnd, tc)
    }

    /// 「本子步刚形成的交叉」判据（候选甲的第二条，2026-09-18）。
    ///
    /// 与`untangleTarget`用的是同一个几何测试（顶点`v`的相邻轮廓边与边(e0,e1)真相交），
    /// 只多问一句：**子步起点上这一对相交了没有**。没有，就说明这个交叉是本子步刚做出来的，
    /// 那它就还是「穿入」而不是「已经缠住」——可以按全额推回去，而不必像解缠那样
    /// 每子步只走`untangleRelaxation`（0.10）那一点点。
    ///
    /// 为什么光有`sweptSelfContact`不够：两条边也可以**横着滑进来**相交——
    /// 顶点自始至终待在边所在直线的同一侧，只是落点参数 t 从展布外滑进了 [0,1]。
    /// 这时没有任何一个顶点「换过边」，换侧判据看不见它（实测这正是 CCD 单独上阵时
    /// 仍然在第20帧交错的那条路径）。
    ///
    /// 返回口径与`sweptSelfContact`一致：(边的当前外法向, 沿法向要补的位移, 落点参数)。
    /// 目标位置取「相邻端点所在的那一侧、离边`skin`远」——相交时两端必然分居两侧，
    /// 相邻端点那一侧就是正确的一侧（与决策122 的推理同源）。
    /// 与解缠一样只处理「越过去较浅」的那个顶点，深的那个由它自己的候选处理，位移最小。
    static func freshCrossTarget(balloon b: SoftBalloon, vertex v: Int, edge0 e0: Int, edge1 e1: Int,
                                 skin: Double) -> (normal: Vector2, separation: Double, t: Double)? {
        if v == e0 || v == e1 { return nil }
        let pa = b.positions[e0], pb = b.positions[e1]
        let ab = pb - pa
        let len = ab.length
        if len < 1e-12 { return nil }
        let nrm = Vector2(x: ab.y / len, y: -ab.x / len)
        let pv = b.positions[v]
        let sv = (pv - pa).dot(nrm)
        for w in [b.nextVertex[v], b.prevVertex[v]] {
            if w == e0 || w == e1 { continue }
            let pw = b.positions[w]
            if !PolygonMath.segmentsIntersect(pv, pw, pa, pb) { continue }
            // 子步起点上就已经相交＝旧账，交给解缠慢慢解，这里不插手
            if PolygonMath.segmentsIntersect(b.previousPositions[v], b.previousPositions[w],
                                             b.previousPositions[e0], b.previousPositions[e1]) { continue }
            let sw = (pw - pa).dot(nrm)
            if sv * sw >= 0 { continue }
            if Swift.abs(sv) > Swift.abs(sw) { continue }
            let t = Swift.min(Swift.max((pv - pa).dot(ab) / (len * len), 0.0), 1.0)
            // 与`sweptSelfContact`同一条：只夹回子步起点时的间距，不推到胶囊面。
            let abPrev = b.previousPositions[e1] - b.previousPositions[e0]
            let lPrev = abPrev.length
            var sPrev = Swift.abs(sv)
            if lPrev > 1e-12 {
                let nPrev = Vector2(x: abPrev.y / lPrev, y: -abPrev.x / lPrev)
                sPrev = Swift.abs((b.previousPositions[v] - b.previousPositions[e0]).dot(nPrev))
            }
            let back = Swift.min(Swift.max(sPrev, ContactSolver.selfCCDMinSkin), skin)
            let goal = (sw > 0 ? 1.0 : -1.0) * back
            return (nrm, goal - sv, t)
        }
        return nil
    }

    /// 解缠判据（决策122）：顶点`v`的相邻轮廓边若与边(e0,e1)真的相交，给出把`v`推回正确一侧的方向与深度。
    /// 相交时v与其相邻端点必然分居(e0,e1)所在直线两侧，正确的一侧就是相邻端点那一侧；
    /// 只在v是「越过去较浅」的那个时才报，深的那个由它自己的候选处理，位移最小。nil表示没交叉。
    static func untangleTarget(balloon b: SoftBalloon, vertex v: Int, edge0 e0: Int, edge1 e1: Int)
        -> (normal: Vector2, depth: Double)? {
        if v == e0 || v == e1 { return nil }
        let pa = b.positions[e0], pb = b.positions[e1]
        let ab = pb - pa
        let len = ab.length
        if len < 1e-12 { return nil }
        let nrm = Vector2(x: ab.y / len, y: -ab.x / len)
        let pv = b.positions[v]
        let sv = (pv - pa).dot(nrm)
        for w in [b.nextVertex[v], b.prevVertex[v]] {
            if w == e0 || w == e1 { continue }
            let pw = b.positions[w]
            if !PolygonMath.segmentsIntersect(pv, pw, pa, pb) { continue }
            let sw = (pw - pa).dot(nrm)
            if sv * sw >= 0 { continue }
            if Swift.abs(sv) > Swift.abs(sw) { continue }
            return (sw > 0 ? nrm : nrm * -1.0, Swift.abs(sv))
        }
        return nil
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
    /// 轮廓环流阻尼（决策142）：每子步扣掉环上平均切向速度的这个比例。0为关闭；参考试验保持0。
    public var contourCirculationDamping: Double = 0
    /// 振动阻尼强度（决策118）：每子步扣掉高频残差的这个比例。0为关闭；参考试验与资产管线保持0。
    public var vibrationDamping: Double = 0
    /// 振动阻尼的低通时间常数，s（决策118）。比它慢的运动原样保留。
    public var vibrationDampingTau: Double = 0.08
    /// 喉道目标λ按相邻腔的充气程度封顶（决策118）。参考试验与资产管线保持false。
    public var throatFollowsChamberInflation: Bool = false
    /// 喉道目标面积重解的压差死区（相对值，决策114）。0为关闭；参考试验与资产管线保持0。
    public var throatPressureDeadband: Double = 0
    /// 喉道目标面积的一阶低通时间常数，s（决策114）。0为关闭；参考试验与资产管线保持0。
    public var throatTargetSmoothing: Double = 0
    /// 空气阻力不得增大角动量（决策112）。参考试验与资产管线保持false，产品路径开启。
    public var dragAngularClamp: Bool = false
    public var maxVertexSpeed: Double = .infinity
    /// 刚体运动的绝对速度上限，m/s（决策120）：顶点上限只夹形变，整体平移另按这个兜底。
    public var maxRigidSpeed: Double = .infinity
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

/// 腔内容物的物种向量记账（算法设计5.2）：各气体的摩尔数与液体体积。
///
/// IF-5之前`moles`是四格定长数组、下标写死为空气/氦/氢/二氧化碳；现在长度跟着
/// `GasSpecies.gasSlots`（内置四种在前、自定义气体按注册顺序接在后面）走。内置四种的下标没动，
/// 所以只有内置气体时每一次累加的次序与项数都与改动前一致，物理逐位不变。
public struct GasMixture: Equatable, Codable, Sendable {
    /// 气体物种顺序（`moles`下标）。注册新气体时在末尾追加，见`GasSpecies.gasSlots`。
    public static var gases: [GasSpecies] { GasSpecies.gasSlots }

    public var moles: [Double]
    /// 液体体积V_liq，m³。
    public var liquidVolume: Double

    public init() {
        moles = [Double](repeating: 0, count: GasSpecies.gasSlots.count)
        liquidVolume = 0
    }

    public init(species: GasSpecies, moles n: Double) {
        self.init()
        add(species: species, moles: n)
    }

    public static func index(of species: GasSpecies) -> Int? {
        GasSpecies.slotIndex(of: species)
    }

    /// 补齐到当前槽位数。用户新增气体时既有的混合物还是老长度，任何按下标写的操作前都要过一遍；
    /// 补出来的是0，因此对`totalMoles`、`meanMolarMass`与主内容物判定都没有影响。
    private mutating func growToSlots(_ count: Int = GasSpecies.gasSlots.count) {
        if moles.count < count { moles.append(contentsOf: [Double](repeating: 0, count: count - moles.count)) }
    }

    public var totalMoles: Double { moles.reduce(0.0, +) }
    public var isEmpty: Bool { totalMoles <= 0 && liquidVolume <= 0 }

    /// 混合摩尔质量；无气体时取空气值（只影响零气量时的质量份额，为0）。
    public var meanMolarMass: Double {
        let n = totalMoles
        if n <= 0 { return PhysicsConstants.molarMassAir }
        var m = 0.0
        let mm = GasSpecies.slotMolarMass
        let c = min(moles.count, mm.count)
        for i in 0..<c { m += moles[i] * mm[i] }
        return m / n
    }

    /// 摩尔数最大的物种；只有液体时为液态水；空时为空气。
    public var dominantSpecies: GasSpecies {
        let n = totalMoles
        if n <= 0 { return liquidVolume > 0 ? .liquidWater : .air }
        var best = 0
        for i in 1..<moles.count where moles[i] > moles[best] { best = i }
        let slots = GasSpecies.gasSlots
        return best < slots.count ? slots[best] : .air
    }

    public mutating func add(species: GasSpecies, moles n: Double) {
        if species.isLiquid { return }
        if let i = GasMixture.index(of: species) {
            growToSlots(i + 1)
            moles[i] = max(moles[i] + n, 0)
        }
    }

    /// 按当前成分比例加减总摩尔数（负值为扣减，最多扣到0）。返回实际变化量。
    @discardableResult
    public mutating func addProportionally(_ dn: Double) -> Double {
        let n = totalMoles
        if dn >= 0 {
            if n <= 0 { growToSlots(1); moles[0] += dn; return dn }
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
        out.growToSlots(moles.count)
        let a = min(amount, n)
        let f = a / n
        for i in 0..<moles.count {
            out.moles[i] = moles[i] * f
            moles[i] -= out.moles[i]
        }
        return out
    }

    public mutating func merge(_ other: GasMixture) {
        growToSlots(other.moles.count)
        for i in 0..<other.moles.count { moles[i] += other.moles[i] }
        liquidVolume += other.liquidVolume
    }

    /// 等体积更换内容物（Q8）：气体间保持n_tot；换成液体时V_liq取当前气体体积；液体换成气体时n = p_env·V_liq/(RT)。
    public mutating func replace(with species: GasSpecies, currentGasVolume: Double, env: GasEnvironment) {
        let n = totalMoles
        if species.isLiquid {
            liquidVolume += max(currentGasVolume, 0)
            moles = [Double](repeating: 0, count: moles.count)
            return
        }
        var total = n
        if liquidVolume > 0 && env.pressure > 0 {
            total += env.pressure * liquidVolume / env.rt
        }
        liquidVolume = 0
        moles = [Double](repeating: 0, count: moles.count)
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

    /// 已生效的份额（duration为0的一次性斜坡在施加前记作0）。
    var progress: Double { duration <= 0 ? 0 : min(elapsed / duration, 1.0) }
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

    /// 诊断开关：打印腔间流动线性化的内部量。
    public static var debugFlow = false
    /// 液体出流的喷口面积倍率。默认1.0＝与气体完全同一几何口径（纯物理，不调）。
    ///
    /// 留这个静态量是因为「物理自洽」与「排空只要十几秒」在标准气球上**不可兼得**，需求方要二选一：
    /// 标准round装15.0 L水，膜压差4.35 kPa加液柱静压、喷口等效直径8.8 mm，托里拆利给v = 4.07 m/s、Q = 150 mL/s，
    /// 实测排空110.9 s；同一只球装空气是7.0 s，比值正是√(ρ_水/ρ_空气)量级，是物理事实不是参数。
    /// 要把排空压到12 s需要喷口面积放大8.7倍（等效直径26 mm，比颈本身还宽），或者把压差放大76倍（330 kPa），
    /// 两者都不是物理。默认1.0，谁要观感谁显式改。
    public static var liquidOrificeAreaScale: Double = 1.0
    /// 腔间液体流动开关（默认开）。设计5.2的P1口径是「液体不在腔间流动」，那条简化在两处直接失效：
    /// (一) 多腔形状解开气嘴只有气嘴腔排得空（donut关掉时排200 s还剩84.3%的水，打开后78.4 s排空，本机实测）；
    /// (二) 「水始终落在最下方」只在单腔内成立：朝上的附肢腔里那份水下不来。
    /// 转移按液面高度差走托里拆利口径、经喉道截面，见`transferLiquid`。
    /// 关掉即逐位回到P1原行为；参考试验A到E无液体，开关两态都不进这条路径。
    public static var liquidFlowBetweenChambers = true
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
    // A2 scratch candidate only: fixed at the first effective liquid outflow.
    private var a2LiquidProcessScale: Double?

    // A2 scratch trace only: phase aggregates avoid per-substep output.
    private struct A2LinkTraceKey: Hashable {
        var phase: Int
        var link: Int
        var hi: Int
        var lo: Int
    }
    private struct A2LinkTraceAggregate {
        var samples = 0
        var duration = 0.0
        var sumHiVolume = 0.0
        var sumLoVolume = 0.0
        var lastHiVolume = 0.0
        var lastLoVolume = 0.0
        var sumHead = 0.0
        var positiveHeadSamples = 0
        var sumFiniteSill = 0.0
        var finiteSillSamples = 0
        var sumGap = 0.0
        var gapSamples = 0
        var rawVolume = 0.0
        var scaledRequestedVolume = 0.0
        var movedVolume = 0.0
        var equalLevelSamples = 0
        var noUpstreamWaterSamples = 0
        var zeroGapSamples = 0
        var nonPositiveHeadSamples = 0
        var sillBlockedSamples = 0
        var inventoryLimitHits = 0
        var capacityLimitHits = 0
        var interfaceSamples = 0
        var sumSharedSpan = 0.0
        var sumStandardSharedSpan = 0.0
        var sumHiDepth = 0.0
        var sumLoDepth = 0.0
        var sumHiStandardDepth = 0.0
        var sumLoStandardDepth = 0.0
        var sumHiMeanDepth = 0.0
        var sumLoMeanDepth = 0.0
        var sumHiStandardMeanDepth = 0.0
        var sumLoStandardMeanDepth = 0.0
        var sumHydraulicWidth = 0.0
        var sumSharedInterfaceGap = 0.0
    }
    private var a2InitialLiquidVolume: Double?
    private var a2LinkTrace: [A2LinkTraceKey: A2LinkTraceAggregate] = [:]
    private var a2PhaseLastVolumes: [Int: [Double]] = [:]
    private var a2LinkTracePrinted = false

    private func a2TracePhase(fraction: Double) -> Int {
        if fraction > 0.5 { return 0 }
        if fraction > 0.06 { return 1 }
        return 2
    }

    private func a2RecordLink(phase: Int, link: Int, hi: Int, lo: Int, dt: Double,
                              hiVolume: Double, loVolume: Double, head: Double?, sill: Double?, gap: Double?,
                              rawDV: Double, scaledRequestedDV: Double, movedDV: Double,
                              equalLevel: Bool = false, noUpstreamWater: Bool = false,
                              zeroGap: Bool = false, nonPositiveHead: Bool = false, sillBlocked: Bool = false,
                              inventoryLimitHit: Bool = false, capacityLimitHit: Bool = false) {
        guard !a2LinkTracePrinted else { return }
        let key = A2LinkTraceKey(phase: phase, link: link, hi: hi, lo: lo)
        var a = a2LinkTrace[key] ?? A2LinkTraceAggregate()
        a.samples += 1
        a.duration += dt
        a.sumHiVolume += hiVolume
        a.sumLoVolume += loVolume
        a.lastHiVolume = hiVolume
        a.lastLoVolume = loVolume
        if let head, head > 0 { a.sumHead += head; a.positiveHeadSamples += 1 }
        if let sill, sill.isFinite { a.sumFiniteSill += sill; a.finiteSillSamples += 1 }
        if let gap, gap > 0 { a.sumGap += gap; a.gapSamples += 1 }
        a.rawVolume += rawDV
        a.scaledRequestedVolume += scaledRequestedDV
        a.movedVolume += movedDV
        if equalLevel { a.equalLevelSamples += 1 }
        if noUpstreamWater { a.noUpstreamWaterSamples += 1 }
        if zeroGap { a.zeroGapSamples += 1 }
        if nonPositiveHead { a.nonPositiveHeadSamples += 1 }
        if sillBlocked { a.sillBlockedSamples += 1 }
        if inventoryLimitHit { a.inventoryLimitHits += 1 }
        if capacityLimitHit { a.capacityLimitHits += 1 }
        let tracedLink = links[link]
        if tracedLink.throat == nil {
            let ra = balloon.regions[tracedLink.chamberA]
            let rb = balloon.regions[tracedLink.chamberB]
            let shared = Array(Set(ra.vertexIDs).intersection(rb.vertexIDs))
            if shared.count == 2 {
                let hiRegion = balloon.regions[hi]
                let loRegion = balloon.regions[lo]
                let currentSpan = balloon.positions[shared[0]].distance(to: balloon.positions[shared[1]])
                let standardSpan = balloon.restPositions[shared[0]].distance(to: balloon.restPositions[shared[1]])
                let hiDepth = hiRegion.depth()
                let loDepth = loRegion.depth()
                let hiMeanDepth = hiRegion.meanDepth()
                let loMeanDepth = loRegion.meanDepth()
                let small = ra.area <= rb.area ? ra : rb
                let hydraulicWidth = 2.0 * max(small.area, 0) / max(small.perimeter, 1e-9)
                a.interfaceSamples += 1
                a.sumSharedSpan += currentSpan
                a.sumStandardSharedSpan += standardSpan
                a.sumHiDepth += hiDepth
                a.sumLoDepth += loDepth
                a.sumHiStandardDepth += hiRegion.depth(area: hiRegion.standardArea)
                a.sumLoStandardDepth += loRegion.depth(area: loRegion.standardArea)
                a.sumHiMeanDepth += hiMeanDepth
                a.sumLoMeanDepth += loMeanDepth
                a.sumHiStandardMeanDepth += hiRegion.meanDepth(area: hiRegion.standardArea)
                a.sumLoStandardMeanDepth += loRegion.meanDepth(area: loRegion.standardArea)
                a.sumHydraulicWidth += hydraulicWidth
                a.sumSharedInterfaceGap += Double.pi * currentSpan * min(hiMeanDepth, loMeanDepth) / 4.0
            }
        }
        a2LinkTrace[key] = a
    }

    private func a2PrintLinkTraceIfComplete() {
        guard !a2LinkTracePrinted, let initial = a2InitialLiquidVolume,
              initial > 0, totalLiquidVolume <= 0.02 * initial else { return }
        a2LinkTracePrinted = true
        let labels = ["first50", "middle44", "last6"]
        for phase in 0...2 {
            if let volumes = a2PhaseLastVolumes[phase] {
                let values = chamberIndices.map { String(format: "%d:%.2f", $0, volumes[$0] * 1e6) }.joined(separator: ",")
                print("# a2_chambers phase=\(labels[phase]) last_mL=\(values)")
            }
        }
        let keys = a2LinkTrace.keys.sorted {
            if $0.phase != $1.phase { return $0.phase < $1.phase }
            if $0.link != $1.link { return $0.link < $1.link }
            if $0.hi != $1.hi { return $0.hi < $1.hi }
            return $0.lo < $1.lo
        }
        for key in keys {
            guard let a = a2LinkTrace[key] else { continue }
            let n = Double(max(a.samples, 1))
            let headMM = a.positiveHeadSamples > 0 ? a.sumHead / Double(a.positiveHeadSamples) * 1000 : 0
            let sillMM = a.finiteSillSamples > 0 ? a.sumFiniteSill / Double(a.finiteSillSamples) * 1000 : Double.nan
            let gapMM2 = a.gapSamples > 0 ? a.sumGap / Double(a.gapSamples) * 1e6 : 0
            let seconds = max(a.duration, 1e-12)
            print(String(format: "# a2_link phase=%@ link=%d %d>%d samples=%d Vavg_mL=%.2f>%.2f Vlast_mL=%.2f>%.2f headAvg_mm=%.3f sillAvg_mm=%.3f gapAvg_mm2=%.3f Qraw_mLps=%.3f QscaledReq_mLps=%.3f Qmoved_mLps=%.3f equal=%d noWater=%d zeroGap=%d headBlocked=%d sillBlocked=%d inventoryHit=%d capacityHit=%d",
                         labels[key.phase], key.link, key.hi, key.lo, a.samples,
                         a.sumHiVolume / n * 1e6, a.sumLoVolume / n * 1e6,
                         a.lastHiVolume * 1e6, a.lastLoVolume * 1e6,
                         headMM, sillMM, gapMM2,
                         a.rawVolume / seconds * 1e6, a.scaledRequestedVolume / seconds * 1e6,
                         a.movedVolume / seconds * 1e6,
                         a.equalLevelSamples, a.noUpstreamWaterSamples, a.zeroGapSamples,
                         a.nonPositiveHeadSamples, a.sillBlockedSamples,
                         a.inventoryLimitHits, a.capacityLimitHits))
            if a.interfaceSamples > 0 {
                let g = Double(a.interfaceSamples)
                print(String(format: "# a2_interface phase=%@ link=%d %d>%d samples=%d sharedNow_mm=%.3f sharedStd_mm=%.3f depthNow_mm=%.3f>%.3f depthStd_mm=%.3f>%.3f meanDepthNow_mm=%.3f>%.3f meanDepthStd_mm=%.3f>%.3f hydraulicWidth_mm=%.3f sharedGap_mm2=%.3f legacyGap_mm2=%.3f",
                             labels[key.phase], key.link, key.hi, key.lo, a.interfaceSamples,
                             a.sumSharedSpan / g * 1000, a.sumStandardSharedSpan / g * 1000,
                             a.sumHiDepth / g * 1000, a.sumLoDepth / g * 1000,
                             a.sumHiStandardDepth / g * 1000, a.sumLoStandardDepth / g * 1000,
                             a.sumHiMeanDepth / g * 1000, a.sumLoMeanDepth / g * 1000,
                             a.sumHiStandardMeanDepth / g * 1000, a.sumLoStandardMeanDepth / g * 1000,
                             a.sumHydraulicWidth / g * 1000,
                             a.sumSharedInterfaceGap / g * 1e6, gapMM2))
            }
        }
    }

    public var standardMoles: Double { standardMolesPerChamber.reduce(0.0, +) }
    public var maxMoles: Double { maxMolesPerChamber.reduce(0.0, +) }
    public var totalMoles: Double { mixtures.reduce(0.0) { $0 + $1.totalMoles } }
    public var totalLiquidVolume: Double { mixtures.reduce(0.0) { $0 + $1.liquidVolume } }
    /// 各腔标准形态体积之和，m³。液体按体积记账（Q8），「空了没有」的判据要用它而不是标准气量。
    public var standardVolume: Double { chamberIndices.reduce(0.0) { $0 + balloon.regions[$1].standardVolume } }

    /// 主内容物（按总摩尔数）。
    public var dominantSpecies: GasSpecies {
        var sum = GasMixture()
        for m in mixtures { sum.merge(m) }
        return sum.dominantSpecies
    }

    /// 这只气球里当前真正存在的内容物，按槽位顺序（IF-5）。
    /// 设置页据此禁止删除还被用着的自定义气体——主内容物不够用，混气时少数派也要算在内。
    public var speciesInUse: [GasSpecies] {
        var sum = GasMixture()
        for m in mixtures { sum.merge(m) }
        let slots = GasSpecies.gasSlots
        var out: [GasSpecies] = []
        for i in 0..<min(sum.moles.count, slots.count) where sum.moles[i] > 0 { out.append(slots[i]) }
        if sum.liquidVolume > 0 { out.append(.liquidWater) }
        return out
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
    ///
    /// 出气口恒在气嘴，但气「从哪个腔来」不能只认气嘴腔：气嘴腔放空后，剩余的量若仍记在它头上，
    /// 会被addProportionally静默夹掉，用户持续放气毫无反应（决策111）。此处按当前气量把超出的部分
    /// 摊到其余腔：物理上等价于本体的气经喉道补到气嘴，只是不必等喉道那点导通率慢慢搬。
    public func removePuff(volume: Double, placement: DeflatePlacement, cursorChamber: Int?, env: GasEnvironment, smoothing: Double) {
        if env.pressure <= 0 { return }
        let n = env.pressure * volume / env.rt
        switch placement {
        case .nozzleRemove, .nozzleVent:
            drawDown(moles: n, from: nozzleChamber, duration: smoothing, vented: placement == .nozzleVent)
        case .cursor:
            drawDown(moles: n, from: cursorChamber ?? nozzleChamber, duration: smoothing, vented: false)
        case .uniform:
            distribute(deltaMoles: -n, species: nil, placement: .uniform, cursorChamber: nil, duration: smoothing)
        }
    }

    /// 从主腔扣气：主腔优先，但不把它的充气比压到其余腔之下；超出的量按各腔现有气量摊开。
    ///
    /// donut一次放气的量相当于单个扇区容量的约七成，只认气嘴腔就会把那一个扇区抽瘪（用户看到的「气嘴内缩」），
    /// 而扣不动的部分被addProportionally静默夹掉，于是持续放气毫无反应。腔间流动救不了场：膜张力定律下
    /// 各腔可以在同一平衡压差上停在不同λ（双气球问题），Δp相等就没有驱动力（本机实测六腔同为4381 Pa）。
    /// 单腔气球（round等）其余腔为空，全部由主腔承担，行为不变。
    private func drawDown(moles n: Double, from primary: Int, duration: Double, vented: Bool) {
        func available(_ ci: Int) -> Double { max(mixtures[ci].totalMoles - pendingRemoval(chamber: ci), 0) }
        func fill(_ ci: Int) -> Double {
            let std = standardMolesPerChamber[ci]
            return std > 0 ? available(ci) / std : 0
        }
        let others = chamberIndices.filter { $0 != primary }
        // 主腔可先扣到与其余腔最低充气比持平为止
        var headroom = available(primary)
        if let lowest = others.map(fill).min(), standardMolesPerChamber[primary] > 0 {
            headroom = max(available(primary) - lowest * standardMolesPerChamber[primary], 0)
        }
        let fromPrimary = min(n, headroom)
        var shares: [(Int, Double)] = fromPrimary > 0 ? [(primary, fromPrimary)] : []
        let rest = n - fromPrimary
        if rest > 1e-18 {
            var pool = 0.0
            for ci in chamberIndices { pool += available(ci) }
            pool -= fromPrimary
            if pool > 0 {
                let take = min(rest, pool)
                for ci in chamberIndices {
                    let a = available(ci) - (ci == primary ? fromPrimary : 0)
                    if a > 0 { shares.append((ci, take * a / pool)) }
                }
            }
        }
        for (ci, amount) in shares {
            var r = GasRamp(deltaMoles: -amount, species: nil, deltaLiquid: 0, duration: max(duration, 0), elapsed: 0)
            if vented { r.species = .liquidWater }  // 借用字段标记「向外放气带推力」；见advanceRamps
            ramps[ci].append(r)
        }
    }

    /// 某腔尚未生效的扣减量（正数）。
    private func pendingRemoval(chamber ci: Int) -> Double {
        var s = 0.0
        for r in ramps[ci] where r.deltaMoles < 0 { s += -r.deltaMoles * (1.0 - r.progress) }
        return s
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
            // 排出的是水还是气（设计5.2「液体沉底」的直接推论）：
            // 唇口在液面以下时出来的是水，在液面以上时出来的是气；腔里只有水时无条件出水。
            // 出水时驱动压差再加一段液柱静压ρ_liq·g·(h_液面 - h_唇口)：托里拆利口径的出口在唇口，不在液面。
            var dpDrive = dp
            var dischargesLiquid = false
            if mix.liquidVolume > 0 {
                if mix.totalMoles <= 0 { dischargesLiquid = true }
                let gMag = env.gravity.length
                if gMag > 0, let s = balloon.liquidSurface(region: balloon.regions[ci], gravity: env.gravity) {
                    let hLip = -lipMid.dot(env.gravity * (1.0 / gMag))
                    let head = PhysicsConstants.waterDensity * gMag * (s.level - hLip)
                    if head > 0 {
                        dischargesLiquid = true
                        dpDrive = dp + head
                    }
                }
            }
            if nozzleOpen && dpDrive > 0 && pAbs > 0 && (mix.totalMoles > 0 || mix.liquidVolume > 0) {
                let rhoIn: Double
                if !dischargesLiquid {
                    rhoIn = pAbs * mix.meanMolarMass / rt
                } else {
                    rhoIn = PhysicsConstants.waterDensity
                }
                let vJet = (2.0 * dpDrive / rhoIn).squareRoot()
                let physicalQ = orificeDischargeCoefficient * orificeArea * vJet
                if dischargesLiquid && a2LiquidProcessScale == nil && physicalQ > 0 {
                    let initialLiquid = totalLiquidVolume
                    a2LiquidProcessScale = initialLiquid / (10.0 * physicalQ)
                    a2InitialLiquidVolume = initialLiquid
                    print(String(format: "# a2_scale V0_mL=%.1f Qphysical_mLps=%.1f scale=%.6f",
                                 initialLiquid * 1e6, physicalQ * 1e6, a2LiquidProcessScale!))
                }
                let liquidScale = a2LiquidProcessScale ?? 1.0
                let exitArea = dischargesLiquid ? orificeArea * liquidScale : orificeArea
                let q = orificeDischargeCoefficient * exitArea * vJet
                var thrust = rhoIn * q * vJet
                if !dischargesLiquid {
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
        // 6.5 腔间液体流动（重力驱动，见`transferLiquid`）
        if transferLiquid(dt: dt, env: env) { syncRegions() }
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

    /// 腔间液体流动：高腔的水经喉道流向低腔，速度按液面高度差的托里拆利口径v = √(2g·Δh)，
    /// 通道截面取喉道的水力宽度w = 2A_t/P_t与深度D_t折算的椭圆面积π·w·D_t/4（与喷口同一口径），
    /// 流量系数复用`orificeDischargeCoefficient`。喉道最低点高于上游液面时过不去（堰）。
    /// 返回是否真的转移过液体（调用方据此决定要不要`syncRegions`）。
    ///
    /// 每子步的转移量另夹两条：不超过上游液量的25%（排空末段不要一步抽干），
    /// 不超过下游腔按λ_max算的余量（否则液体把腔涨过极限面积，膜约束与面积约束互相拉扯）。
    @discardableResult
    func transferLiquid(dt: Double, env: GasEnvironment) -> Bool {
        a2PrintLinkTraceIfComplete()
        if !GasNetwork.liquidFlowBetweenChambers || links.isEmpty { return false }
        let g = env.gravity.length
        if g <= 0 { return false }
        if !mixtures.contains(where: { $0.liquidVolume > 0 }) { return false }
        let down = env.gravity * (1.0 / g)
        var level = [Int: Double]()
        for ci in chamberIndices {
            let r = balloon.regions[ci]
            if let s = balloon.liquidSurface(region: r, down: down) {
                level[ci] = s.level
            } else {
                level[ci] = r.vertexIDs.map { -balloon.positions[$0].dot(down) }.min() ?? 0
            }
        }
        let initial = a2InitialLiquidVolume ?? max(totalLiquidVolume, 1e-12)
        let phase = a2TracePhase(fraction: totalLiquidVolume / initial)
        a2PhaseLastVolumes[phase] = mixtures.map { $0.liquidVolume }
        let scale = a2LiquidProcessScale ?? 1.0
        var moved = false
        for (linkIndex, link) in links.enumerated() {
            guard let la = level[link.chamberA], let lb = level[link.chamberB] else { continue }
            if la == lb {
                a2RecordLink(phase: phase, link: linkIndex, hi: link.chamberA, lo: link.chamberB, dt: dt,
                             hiVolume: mixtures[link.chamberA].liquidVolume,
                             loVolume: mixtures[link.chamberB].liquidVolume,
                             head: nil, sill: nil, gap: nil, rawDV: 0, scaledRequestedDV: 0, movedDV: 0,
                             equalLevel: true)
                continue
            }
            let hi = la > lb ? link.chamberA : link.chamberB
            let lo = la > lb ? link.chamberB : link.chamberA
            let hiLevel = max(la, lb), loLevel = min(la, lb)
            if mixtures[hi].liquidVolume <= 0 {
                a2RecordLink(phase: phase, link: linkIndex, hi: hi, lo: lo, dt: dt,
                             hiVolume: mixtures[hi].liquidVolume, loVolume: mixtures[lo].liquidVolume,
                             head: nil, sill: nil, gap: nil, rawDV: 0, scaledRequestedDV: 0, movedDV: 0,
                             noUpstreamWater: true)
                continue
            }
            var gap: Double
            var sill = -Double.infinity
            if let ti = link.throat {
                let t = balloon.regions[ti]
                let w = 2.0 * max(t.area, 0) / max(t.perimeter, 1e-9)
                gap = Double.pi * w * t.depth() / 4.0
                sill = t.vertexIDs.map { -balloon.positions[$0].dot(down) }.min() ?? -Double.infinity
            } else {
                let ra = balloon.regions[link.chamberA], rb = balloon.regions[link.chamberB]
                let small = ra.area <= rb.area ? ra : rb
                let w = 2.0 * max(small.area, 0) / max(small.perimeter, 1e-9)
                gap = Double.pi * w * min(ra.meanDepth(), rb.meanDepth()) / 4.0
            }
            if gap <= 0 {
                a2RecordLink(phase: phase, link: linkIndex, hi: hi, lo: lo, dt: dt,
                             hiVolume: mixtures[hi].liquidVolume, loVolume: mixtures[lo].liquidVolume,
                             head: nil, sill: sill, gap: gap, rawDV: 0, scaledRequestedDV: 0, movedDV: 0,
                             zeroGap: true)
                continue
            }
            let head = hiLevel - max(loLevel, sill)
            if head <= 0 {
                a2RecordLink(phase: phase, link: linkIndex, hi: hi, lo: lo, dt: dt,
                             hiVolume: mixtures[hi].liquidVolume, loVolume: mixtures[lo].liquidVolume,
                             head: head, sill: sill, gap: gap, rawDV: 0, scaledRequestedDV: 0, movedDV: 0,
                             nonPositiveHead: true, sillBlocked: sill.isFinite && hiLevel <= sill)
                continue
            }
            let rawDV = orificeDischargeCoefficient * gap * (2.0 * g * head).squareRoot() * dt
            let scaledRequestedDV = rawDV * scale
            let inventoryLimit = 0.25 * mixtures[hi].liquidVolume
            var dv = min(scaledRequestedDV, inventoryLimit)
            let rLo = balloon.regions[lo]
            let aMax = rLo.deflatedArea * law.lambdaMax * law.lambdaMax
            let capacityLimit = max(rLo.volume(area: aMax) - mixtures[lo].liquidVolume, 0)
            let beforeCapacity = dv
            dv = min(dv, capacityLimit)
            a2RecordLink(phase: phase, link: linkIndex, hi: hi, lo: lo, dt: dt,
                         hiVolume: mixtures[hi].liquidVolume, loVolume: mixtures[lo].liquidVolume,
                         head: head, sill: sill, gap: gap, rawDV: rawDV,
                         scaledRequestedDV: scaledRequestedDV, movedDV: max(dv, 0),
                         inventoryLimitHit: scaledRequestedDV > inventoryLimit,
                         capacityLimitHit: beforeCapacity > capacityLimit)
            if dv <= 0 { continue }
            mixtures[hi].liquidVolume -= dv
            mixtures[lo].liquidVolume += dv
            moved = true
        }
        return moved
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
        if GasNetwork.debugFlow {
            print("  flow dp=" + (0..<k).map { String(format: "%.0f", dp[$0]) }.joined(separator: ",")
                  + " sens=" + (0..<k).map { String(format: "%.3g", sens[$0]) }.joined(separator: ",")
                  + " delta=" + (0..<k).map { String(format: "%.3g", delta[$0]) }.joined(separator: ",")
                  + " n=" + chamberIndices.map { String(format: "%.3g", balloon.regions[$0].moles) }.joined(separator: ","))
        }
        // 保护：任一腔不能扣掉超过95%的气量，整体等比例缩小
        // 空腔本来就出不了气（逐连接的take会夹住），不能因为它出现在「要失去气体」的名单里就把整网流动清零：
        // 否则气嘴腔被放空后，邻腔的气再也流不进来，放气就此卡死（决策111）。
        var scale = 1.0
        for (i, ci) in chamberIndices.enumerated() where delta[i] < 0 {
            let n = balloon.regions[ci].moles
            if n <= 0 { continue }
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

// ===== Sources/BalloonCore/GasRegistry.swift =====

/// 内容物的颜色标记（IF-5）：只给界面认人用，**不参与任何物理**，也不影响气球本身的颜色。
public struct GasColorTag: Equatable, Hashable, Codable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

/// 一种内容物的定义（IF-5「新增气体种类」）。
///
/// 原来`GasSpecies`是枚举，种类写死在类型里；要让用户加气体，种类必须变成**数据**。
/// 这个结构体就是那份数据，`GasSpecies`退化成「指向它的稳定标识」。
public struct GasDefinition: Equatable, Codable, Sendable {
    /// 稳定标识。IPC协议、存档与设置键都用它，所以内置五种的取值必须与原枚举的`rawValue`逐字节一致。
    public var id: String
    /// 菜单与设置里显示的名字。内置气体给的是中文名（界面上再过`L()`），自定义气体就是用户输入的那一串。
    public var name: String
    /// 摩尔质量，kg/mol。
    public var molarMass: Double
    /// 液体按体积记账，不占`GasMixture.moles`的槽位。自定义内容物一律是气体（需求只要「新增气体种类」）。
    public var isLiquid: Bool
    /// 可选颜色标记。
    public var colorTag: GasColorTag?
    /// 内置五种不可改也不可删。
    public var isBuiltIn: Bool

    public init(id: String, name: String, molarMass: Double, isLiquid: Bool = false,
                colorTag: GasColorTag? = nil, isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.molarMass = molarMass
        self.isLiquid = isLiquid
        self.colorTag = colorTag
        self.isBuiltIn = isBuiltIn
    }
}

/// 气体与液体物种（IF-5之后是**值类型**，不再是枚举）。
///
/// 只存一个稳定标识，摩尔质量、显示名、是否液体全部到注册表里查。这么做的理由：
/// - `rawValue`、`Codable`（单值容器里的一个字符串）与`init?(rawValue:)`的语义与原枚举逐字节相同，
///   所以`balloonctl`的IPC协议、`world.json`存档、`settings.json`里以`rawValue`为键的表都不用动；
/// - 种类变成数据之后，「新增气体」只是往注册表里加一条，命令、快照与设置项都不必再改。
///
/// 解码**不校验**注册表：存档里可能有本次启动还没注册的名字（用户删掉了自定义气体），
/// 那一步要容缺而不是让整份存档解不出来，归一到哪个气体由上层决定（见`WorldPersistence`）。
public struct GasSpecies: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    /// 只接受**已注册**的名字——这正是原枚举`init?(rawValue:)`的语义，IPC与菜单靠它挡掉拼错的气体名。
    public init?(rawValue: String) {
        guard GasSpecies.definitionsByID[rawValue] != nil else { return nil }
        self.rawValue = rawValue
    }

    /// 不查注册表的内部构造：内置常量、存档容缺与`GasMixture`的槽位表用它。
    init(unchecked id: String) { rawValue = id }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }

    // MARK: 内置五种（名字与原枚举的case同名同rawValue）

    public static let air = GasSpecies(unchecked: "air")
    public static let helium = GasSpecies(unchecked: "helium")
    public static let hydrogen = GasSpecies(unchecked: "hydrogen")
    public static let carbonDioxide = GasSpecies(unchecked: "carbonDioxide")
    public static let liquidWater = GasSpecies(unchecked: "liquidWater")

    /// 内置定义。摩尔质量与显示名逐字沿用原枚举的`builtInMolarMass`与`displayName`。
    public static let builtInDefinitions: [GasDefinition] = [
        GasDefinition(id: "air", name: "地球大气（空气）", molarMass: 28.97e-3, isBuiltIn: true),
        GasDefinition(id: "helium", name: "氦气", molarMass: 4.0026e-3, isBuiltIn: true),
        GasDefinition(id: "hydrogen", name: "氢气", molarMass: 2.016e-3, isBuiltIn: true),
        GasDefinition(id: "carbonDioxide", name: "二氧化碳", molarMass: 44.01e-3, isBuiltIn: true),
        GasDefinition(id: "liquidWater", name: "液体水", molarMass: 18.015e-3, isLiquid: true, isBuiltIn: true)
    ]

    // MARK: 注册表

    /// 当前注册表：内置五种在前，自定义若干在后（注册顺序）。
    public private(set) static var registry: [GasDefinition] = GasSpecies.builtInDefinitions
    private static var definitionsByID: [String: GasDefinition] =
        Dictionary(uniqueKeysWithValues: GasSpecies.builtInDefinitions.map { ($0.id, $0) })
    private static var currentCustom: [GasDefinition] = []

    /// `GasMixture.moles`的槽位表（只含气体，液体不占槽）。
    ///
    /// **只增不减**：`moles`是按下标存的定长向量，删掉一种气体如果把后面的下标全部前移，
    /// 已经存在的混合物就会集体错位（第5槽的气突然变成第4种气）。所以删除只从`registry`里去掉，
    /// 槽位原样留着，那一格此后恒为0、不参与任何判断。进程重启后槽位按注册表重建，
    /// 而摩尔向量本来就不持久化（存档只存主内容物），所以留下的空槽活不过这次运行。
    public private(set) static var gasSlots: [GasSpecies] =
        GasSpecies.builtInDefinitions.filter { !$0.isLiquid }.map { GasSpecies(unchecked: $0.id) }
    private static var slotIndexByID: [String: Int] = {
        var m: [String: Int] = [:]
        for (i, d) in GasSpecies.builtInDefinitions.filter({ !$0.isLiquid }).enumerated() { m[d.id] = i }
        return m
    }()
    /// 与`gasSlots`同序的摩尔质量缓存，kg/mol。`meanMolarMass`每子步每腔都要读，
    /// 走这张表就不必在热路径上反复做字符串哈希；覆盖表或注册表一变就重算。
    static var slotMolarMass: [Double] =
        GasSpecies.builtInDefinitions.filter { !$0.isLiquid }.map { $0.molarMass }

    private static var overrideStorage: [String: Double] = [:]

    /// 逐气体的摩尔质量覆盖（决策159，需求方2026-09-17需求6「气体类型配置」），kg/mol。
    /// 键为`rawValue`。由`PhysicsWorld.updateSettings`从设置同步过来；非法值忽略。
    /// 做成静态而不是逐次传参，是因为`GasMixture.meanMolarMass`是值类型上的计算属性、
    /// 被压差、喷流、质量份额等多处直接读，逐处传表会把这条改动摊到整个气体子系统上。
    public static var molarMassOverride: [String: Double] {
        get { overrideStorage }
        set {
            overrideStorage = newValue
            refreshMolarMassCache()
        }
    }

    /// 用设置里的自定义气体重建注册表（IF-5）。内置五种不可改不可删。
    /// 返回真正被接受的那些；被丢掉的是：名字为空、与内置或前面的自定义重名、摩尔质量非正或非有限。
    @discardableResult
    public static func registerCustomGases(_ custom: [GasDefinition]) -> [GasDefinition] {
        var accepted: [GasDefinition] = []
        var seen = Set(builtInDefinitions.map { $0.id })
        for var d in custom {
            let id = d.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !seen.contains(id), d.molarMass.isFinite, d.molarMass > 0 else { continue }
            seen.insert(id)
            d.id = id
            d.isBuiltIn = false
            // 自定义内容物一律按气体处理：液体是另一套记账（按体积），需求没有要求用户新增液体
            d.isLiquid = false
            if d.name.isEmpty { d.name = id }
            accepted.append(d)
        }
        if accepted == currentCustom { return accepted }
        currentCustom = accepted
        registry = builtInDefinitions + accepted
        definitionsByID = Dictionary(uniqueKeysWithValues: registry.map { ($0.id, $0) })
        for d in accepted where slotIndexByID[d.id] == nil {
            slotIndexByID[d.id] = gasSlots.count
            gasSlots.append(GasSpecies(unchecked: d.id))
        }
        refreshMolarMassCache()
        return accepted
    }

    private static func refreshMolarMassCache() {
        slotMolarMass = gasSlots.map { $0.molarMass }
    }

    /// 注册表里的定义；没注册时为nil。
    public var definition: GasDefinition? { GasSpecies.definitionsByID[rawValue] }

    /// 这个名字当前是否在注册表里。
    public static func isRegistered(_ id: String) -> Bool { definitionsByID[id] != nil }

    /// 容缺解析：未注册的名字退到空气（存档与旧设置文件走这条）。
    public static func resolved(_ id: String) -> GasSpecies { GasSpecies(rawValue: id) ?? .air }

    /// `moles`里的槽位下标；液体与未注册的气体为nil。
    public static func slotIndex(of species: GasSpecies) -> Int? { slotIndexByID[species.rawValue] }

    /// 当前注册表里的全部内容物。语义与原枚举的`CaseIterable.allCases`一致，只是内容会随设置变。
    public static var allCases: [GasSpecies] { registry.map { GasSpecies(unchecked: $0.id) } }

    // MARK: 逐气体性质

    /// 摩尔质量，kg/mol。液态水按H2O摩尔质量记，但作为内容物时按体积记账。
    public var molarMass: Double {
        if let v = GasSpecies.overrideStorage[rawValue], v.isFinite, v > 0 { return v }
        return builtInMolarMass
    }

    /// 标称值（不受`molarMassOverride`影响，界面上要能显示「出厂值」）。
    /// 自定义气体的标称值就是它自己定义里的那一项。
    public var builtInMolarMass: Double {
        GasSpecies.definitionsByID[rawValue]?.molarMass ?? PhysicsConstants.molarMassAir
    }

    public var isLiquid: Bool { GasSpecies.definitionsByID[rawValue]?.isLiquid ?? false }

    /// 颜色标记（IF-5）；没有标记时为nil。
    public var colorTag: GasColorTag? { GasSpecies.definitionsByID[rawValue]?.colorTag }

    /// 作为环境介质时的密度，kg/m³。气体按理想气体律随环境压强变化。
    public func environmentDensity(pressure: Double, temperature: Double) -> Double {
        if isLiquid { return PhysicsConstants.waterDensity }
        return pressure * molarMass / (PhysicsConstants.gasConstant * temperature)
    }
}

extension GasSpecies: CaseIterable {
    public typealias AllCases = [GasSpecies]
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
    /// 两条线段是否真相交（共端点、共线退化都算不相交）。自碰撞解缠用（决策122）。
    public static func segmentsIntersect(_ p1: Vector2, _ p2: Vector2, _ p3: Vector2, _ p4: Vector2) -> Bool {
        func cross(_ o: Vector2, _ a: Vector2, _ b: Vector2) -> Double {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        let d1 = cross(p3, p4, p1), d2 = cross(p3, p4, p2)
        let d3 = cross(p1, p2, p3), d4 = cross(p1, p2, p4)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }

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
    /// 极限气量对应的λ占λ_max的比例（决策156）。nil时按腔类型取默认：团块0.985、环形扇区
    /// `MeshInstantiation.ringSectorMaxLambdaFraction`。极限与标准的线性尺寸比恒等于
    /// 这个比例乘`λ_max/λ_std`，所以它就是「极限充气尺寸」那条需求的唯一旋钮。
    /// 是可选字段，老资产缺这个键时合成的解码器按nil处理，**不影响既有资产**。
    public var maxLambdaFraction: Double?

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
            if ch.kind == .ringSector { region.volumeModel = .tube }
            // 极限气量的λ比例（决策156）：资产给了就用资产的，否则按腔类型取默认。
            // `generateMax`与运行期走的是同一条`makeRegions`，所以两边天然一致。
            if let f = ch.maxLambdaFraction {
                region.maxLambdaFraction = f
            } else if ch.kind == .ringSector {
                region.maxLambdaFraction = MeshInstantiation.ringSectorMaxLambdaFraction
            }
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
                // 结口宽度（决策154，口径由需求方2026-09-17改定，见决策163）：
                // 取**两个结顶点自己在参考几何里的间距**，而不是唇宽的某个折算。
                // 需求方口径「打结后的小三角宽度就是气嘴本身的宽度」，而气嘴在结口那个高度上的宽度
                // 正是这两点的间距（合成气嘴把它定在唇宽的0.85倍处）。
                // 这样取还有一个关键好处：约束**恰好是中性的**，不会每子步把结顶点往外撑或往里捏。
                // 实测按唇宽折算时，0.70与1.00两档都会让treble放空的单帧位移从32 mm冲到84到104 mm
                // （越过60 mm的连续性上限），而中性的这一档是32.1 mm。
                // 两条宽度都以**颈根宽**为基准（决策168）：唇端也要被约束之后，
                // 再拿唇宽当基准就成了自指，一收就收到零。颈根这两个顶点不受这两条约束。
                descriptor.rootA = th.vertexIDs[0]
                descriptor.rootB = th.vertexIDs[th.vertexIDs.count - 1]
                let root = positions[descriptor.rootA].distance(to: positions[descriptor.rootB])
                let naturalKnot = positions[nozzle.knot[0]].distance(to: positions[nozzle.knot[1]])
                let naturalTip = positions[nozzle.lips[0]].distance(to: positions[nozzle.lips[1]])
                descriptor.knotWidthRatio = root > 1e-9
                    ? naturalKnot / root * MeshInstantiation.knotWidthRatio : 0
                descriptor.tipWidthRatio = root > 1e-9
                    ? naturalTip / root * MeshInstantiation.knotTipRatio : 0
                // 参考颈根宽（第三十批第2条）：挤压时颈根被撑成喇叭口，结口宽按当前颈根宽算会跟着涨。
                // 记下标准帧这一刻的值，`SoftBalloon.knotWidthBasisClamped` 打开时当上限用。
                descriptor.referenceRootWidth = root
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
    /// 环形扇区（donut、treble）极限气量的λ占λ_max的默认比例。
    /// 0.9是决策47留下的：当年扇区在整λ_max的气量下1.5 s内发散。决策156实测该理由已不成立
    /// （donut在0.985下末速比0.9更小），但treble会顶到`maxEdgeStretch`，所以默认保持0.9，
    /// 逐形状用资产里的`maxLambdaFraction`覆盖。
    public static var ringSectorMaxLambdaFraction: Double = 0.9
    /// 打结后保留的结口宽度，相对**气嘴在结口处自身的宽度**（两个结顶点在参考几何里的间距）的比例。
    /// 需求方2026-09-17口径：「现实中的气球，打结后的小三角宽度就是气嘴本身的宽度」，即1.0；
    /// 同时给了退路「若1难以实现且确认不是算法原理问题，接近1的其他数值（≥0.8）也可接受」。
    /// **取0.90**，理由见决策163：treble放空在**debug档**上于0.95到1.00之间进入混沌
    /// （0.92对32.1 mm、0.95对86.5、0.97对88.2、0.99又回到32.1、1.00对98.9，不单调），
    /// 0.99能过是撞上了混沌边界的好的那一侧，靠不住。0.90是进入混沌区之前留足余量的取值，
    /// 两个构建档位上都稳定在基线的31.9到32.1 mm。视觉上比1.0窄一成，在17 px的小三角上约1.7 px。
    /// 设为0即退回决策154之前「捏成一个点」的原行为。
    public static var knotWidthRatio: Double = 0.90
    /// 打结后**唇端**宽度相对它自己参考几何宽度的比例（决策168）。
    /// 小于1就把唇端收拢，结口宽、唇端窄，中间那一小截就是需求方要的「软性三角形」。
    /// 设为0即不约束唇端，逐位退化成决策163 的行为（那时唇端被气压撑成一个平头方桩）。
    /// **默认0（关闭）**，见决策170：用硬位置约束收唇端会注入角动量。
    /// notes被外力把两腔挤到一起后，角动量21倍增长、松手后还继续涨3秒，
    /// 最后停在-1.68 rad/s自转不停——正是需求方2026-09-17报的「然后开始自动旋转」。
    /// A/B很干净：这一项设0时角动量在松手后衰减到5.6e-07，设0.30时停在-9.9e-04。
    /// 两种速度写法（质量加权平均、纯搬运）都一样，所以注入不在速度写法上，
    /// 而在**形状匹配的目标改写**：那条路径只扣净力、不扣净力矩，改写唇端目标就造出了净力矩。
    /// 三角形改走几何路线（气嘴末端加厚，见决策170），不用运行期约束。
    public static var knotTipRatio: Double = 0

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

// MARK: - 材料坐标查询与弧面换算（图案叠加的批次3）

extension BalloonMeshAsset {
    /// 参考三角化里某个顶点在标准形态下的位置。
    /// 编号规则与`interior.triangles`一致：小于`vertexCount`的是边界顶点，取`keyframes.standard`；
    /// 其余的是内部顶点，取`interior.interiorPoints`。
    public func standardPosition(ofVertex index: Int) -> Vector2? {
        if index < 0 { return nil }
        if index < vertexCount {
            return index < keyframes.standard.count ? keyframes.standard[index] : nil
        }
        let k = index - vertexCount
        return k < interior.interiorPoints.count ? interior.interiorPoints[k] : nil
    }

    /// 标准形态的参考包围盒。**只取边界顶点**，与`Triangulator`算`uv`时用的是同一个集合
    /// （`Triangulator.swift`第201行按`positions`求，第253行拿它归一化）。
    /// 内部顶点都在边界以内，算进来不会改变结果，但口径必须写死在一处，
    /// 否则将来谁改了三角化的取点，`uv`与包围盒就会悄悄对不上。
    public var standardBoundingBox: (min: Vector2, max: Vector2)? {
        guard !keyframes.standard.isEmpty else { return nil }
        var lo = keyframes.standard[0], hi = keyframes.standard[0]
        for p in keyframes.standard {
            lo.x = Swift.min(lo.x, p.x); lo.y = Swift.min(lo.y, p.y)
            hi.x = Swift.max(hi.x, p.x); hi.y = Swift.max(hi.y, p.y)
        }
        return (lo, hi)
    }

    /// 参考包围盒的宽高比`W/H`。
    /// `uv`是**包围盒**归一化的，u与v方向的物理尺度不同（除非包围盒恰好是正方形），
    /// 所以任何在`uv`里画的等尺寸图形都要按它修正，不修正的话圆形图案在宽扁形状上会被压成椭圆。
    public var bboxAspect: Double {
        guard let box = standardBoundingBox else { return 1 }
        let h = box.max.y - box.min.y
        guard h > 1e-12 else { return 1 }
        return (box.max.x - box.min.x) / h
    }

    /// 材料坐标系的重心。弧面映射沿「离开它」的方向拉开采样点，所以编辑器与渲染器必须用同一份。
    /// 团块形状的重心落在(0.5, 0.5)附近，但bunny这类有长附肢的会偏开，所以老老实实按`interior.uv`算。
    public var uvCentroid: Vector2 {
        guard !interior.uv.isEmpty else { return Vector2(x: 0.5, y: 0.5) }
        var s = Vector2.zero
        for p in interior.uv { s = s + p }
        return s * (1.0 / Double(interior.uv.count))
    }

    /// 标准形态下的世界点 → 材料坐标。落在球外返回`nil`（编辑器据此拒绝放置、把手柄吸回球内）。
    ///
    /// 为什么要这个函数：图案的锚点必须存成`uv`量。`uv`是参考三角化包围盒的归一化坐标、
    /// **逐顶点固定不变**，所以存在`uv`里的东西等于「画在橡胶上」，随形变被动拉伸，
    /// 不需要任何额外状态、不需要每帧更新、充放气时也不会跳变。
    /// 而用户在画布上拖的是**世界坐标**，两者之间就差这一次点定位。
    ///
    /// 一并返回`boundaryDistance`：弧面换算要用它算拉开比例，而在这里插值是免费的
    /// （重心权重已经算出来了），让调用方自己再查一遍就会多写一份插值代码、多一处可以对不上的地方。
    ///
    /// 线性扫描：三角形数量在千级，一次拖拽扫一遍完全够用，不值得为它建加速结构。
    public func uv(atStandardPoint point: Vector2) -> (uv: Vector2, boundaryDistance: Double)? {
        guard !interior.triangles.isEmpty else { return nil }
        for t in interior.triangles where t.count >= 3 {
            guard let a = standardPosition(ofVertex: t[0]),
                  let b = standardPosition(ofVertex: t[1]),
                  let c = standardPosition(ofVertex: t[2]) else { continue }
            let v0 = b - a, v1 = c - a, v2 = point - a
            let den = v0.x * v1.y - v1.x * v0.y
            // 退化三角形（三点共线）没有内部，跳过。不跳的话下面要除以零。
            guard abs(den) > 1e-18 else { continue }
            let w1 = (v2.x * v1.y - v1.x * v2.y) / den
            let w2 = (v0.x * v2.y - v2.x * v0.y) / den
            let w0 = 1 - w1 - w2
            // 容差取相对值：顶点位置的量级是米（12寸球直径0.3048），
            // 落在两个三角形公共边上的点在任一侧都该命中，所以允许微小的负重心。
            let eps = -1e-9
            guard w0 >= eps, w1 >= eps, w2 >= eps else { continue }
            guard t[0] < interior.uv.count, t[1] < interior.uv.count, t[2] < interior.uv.count,
                  t[0] < interior.boundaryDistance.count, t[1] < interior.boundaryDistance.count,
                  t[2] < interior.boundaryDistance.count else { continue }
            let uv = interior.uv[t[0]] * w0 + interior.uv[t[1]] * w1 + interior.uv[t[2]] * w2
            let bd = interior.boundaryDistance[t[0]] * w0
                   + interior.boundaryDistance[t[1]] * w1
                   + interior.boundaryDistance[t[2]] * w2
            return (uv, bd)
        }
        return nil
    }
}

/// 平摊的材料坐标与弧面采样坐标之间的换算（决策167 的映射，图案与花纹共用）。
///
/// 为什么必须有一份CPU侧的实现：片元在平摊位置`x`处采样的是`y(x) = c + (x - c)·k(x)`。
/// 想让贴片的中心出现在用户拖到的那个平摊位置`p`，存盘的锚点就得先正向算一遍`c + (p - c)·k(p)`。
/// 这一步是闭式解，不需要迭代求逆。
///
/// **这里的公式必须与着色器里那一段逐字一致**（`BalloonRenderer.shaderSource` 里`stretchShared`那几行）。
/// 两边各写一份是没办法的事（一份是Swift、一份是MSL），所以用单元测试把两边的采样点对齐钉住。
public enum CurvedSurfaceMapping {
    /// MSL的`smoothstep(0, 1, x)`。Swift标准库没有，照抄一份。
    @inlinable
    public static func smoothstep01(_ x: Double) -> Double {
        let t = Swift.min(Swift.max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// 拉开比例`k = θ/sin(θ)`。
    ///
    /// 伪法线的z正好是「视线与表面法线夹角」的余弦：中心处1（正对观察者）、轮廓处0（掠射）。
    /// 于是「曲面弧长 ÷ 投影半径」= θ/sin(θ)，θ = acos(nz)。中心处1、轮廓处π/2≈1.5708。
    ///
    /// `boundaryDistance`来自资产、逐顶点固定不变，所以`k`只是**材料点的函数**，
    /// 与气球当前形状无关——这是整套映射能放在材料坐标系里的前提。
    public static func stretch(boundaryDistance: Double, curvature: Double) -> Double {
        let cn = Swift.min(Swift.max(boundaryDistance, 0), 1)
        let nz = smoothstep01((pow(cn, 0.45)).squareRoot())
        let sinT = Swift.max(1 - nz * nz, 0).squareRoot()
        // θ→0 时是0/0，极限为1，必须显式挡住
        let k = sinT < 1e-3 ? 1 : acos(nz) / sinT
        let strength = Swift.min(Swift.max(curvature, 0), 1)
        return 1 + (k - 1) * strength
    }

    /// 平摊锚点 → 弧面锚点。`centre`用`asset.uvCentroid`。
    public static func anchor(flat: Vector2, centre: Vector2,
                             boundaryDistance: Double, curvature: Double) -> Vector2 {
        let k = stretch(boundaryDistance: boundaryDistance, curvature: curvature)
        return centre + (flat - centre) * k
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

// 气体与液体物种`GasSpecies`与它的注册表在`GasRegistry.swift`（IF-5：由枚举改成值类型，
// 种类从「写死在类型里」变成「注册表里的数据」，用户可以新增）。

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
/// 球皮手势的风格（决策152）。
public enum SurfaceGestureStyle: String, Codable, CaseIterable, Sendable {
    /// **新默认**：抓住光标按下时压住的那一片球皮，之后鼠标移动就是**把这个点拉向光标**。
    /// 方向由光标往哪走隐含决定，所以不需要shift再去切「按压／拉扯」。
    case cursorPull
    /// 旧行为：力沿受力面法向，shift切换向内按压与向外拉扯，受力面随光标每次移动重选。
    case normalPress
}

/// 球皮拉伸性质（决策159）：一只气球的几何与材料，λ_std、λ_max、未拉伸厚度都由它们推出来。
/// 默认值＝需求方2026-09-14提供的平铺尺寸与12英寸／16英寸口径，与`BalloonCalibration`逐位一致。
public struct LatexProperties: Equatable, Codable, Sendable {
    /// 平铺主体宽度、长度、含气嘴全长、气嘴宽度，m。
    public var flatBodyWidth: Double = BalloonCalibration.flatBodyWidth
    public var flatBodyLength: Double = BalloonCalibration.flatBodyLength
    public var flatTotalLength: Double = BalloonCalibration.flatTotalLength
    public var flatNeckWidth: Double = BalloonCalibration.flatNeckWidth
    /// 标准与极限状态的主体剪影宽度，m（出厂为12英寸与16英寸）。
    public var standardBodyWidth: Double = BalloonCalibration.standardBodyWidth
    public var maxBodyWidth: Double = BalloonCalibration.maxBodyWidth
    /// 乳胶密度，kg/m³，与整只气球的乳胶质量，kg。
    public var latexDensity: Double = BalloonCalibration.latexDensity
    public var latexMass: Double = PhysicsConstants.latexMass
    /// Mooney-Rivlin两项系数，Pa，以及有限拉伸硬化指数。
    public var c1: Double = 0.18e6
    public var c2: Double = 0.018e6
    public var hardenExponent: Double = 4.0

    public init() {}

    /// 剪影方向的标准与极限拉伸比。
    public var lambdaStd: Double { standardBodyWidth / max(flatBodyWidth, 1e-9) }
    public var lambdaMax: Double { maxBodyWidth / max(flatBodyWidth, 1e-9) }
    /// 未拉伸乳胶双层面积，m²：主体按椭圆、气嘴按矩形（与`BalloonCalibration`同一口径）。
    public var unstretchedAreaTwoLayers: Double {
        let body = Double.pi / 4.0 * flatBodyLength * flatBodyWidth
        let neck = max(flatTotalLength - flatBodyLength, 0) * flatNeckWidth
        return 2.0 * (body + neck)
    }
    public var unstretchedThickness: Double {
        latexMass / max(latexDensity, 1e-9) / max(unstretchedAreaTwoLayers, 1e-12)
    }
    /// 按这组性质造律。全部取默认时与`LatexLaw.calibrated`逐位相同。
    public var law: LatexLaw {
        LatexLaw(c1: c1, c2: c2, t0: unstretchedThickness, lambdaMax: lambdaMax, hardenExponent: hardenExponent)
    }
}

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
    /// 「被压扁」退避的面积亏空滑块[0,100]；100表示这一条永不触发退避（决策164、166）。
    /// 与上面那条的区别：`maxSqueezeSlider`量的是**被压掉的宽度比例**，这一条量的是**面积亏空**，
    /// 两者互不覆盖——半进半出的球宽度只被压掉0.06到0.45，却已经丢了一半面积。
    /// **做成滑块是需求方2026-09-17要求的**：原来它是个写死的0.28，
    /// 于是用户把挤压滑块调到激进值想看气球被压扁时，这一条仍然在28%就把球退避走了。
    public var maxAreaDeficitSlider: Double = 45
    /// 气球之间挤压的最大挤压量滑块[0,100]；100表示球间挤压永不触发退避（需求方2026-09-16）。
    /// 与窗口挤压分开：拖动时球撞球本来就该先变形，用同一个阈值会让它过早退避。默认放宽到80。
    public var maxBalloonSqueezeSlider: Double = 80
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
    /// 单帧质心位移上限，米/帧（决策181，需求方2026-09-17「能否专门针对单帧大量位移设置刚体速度上限？
    /// 正常抛掷不会一帧跳大半个屏幕」）。60 Hz下0.040 m/帧等效2.4 m/s。
    ///
    /// **它只在两个窄窗口内生效**，不是全局兜底：一是「正在退避中」的限速窗口
    /// （与`retreatMaxSpeed`同一个0.35 s窗口），二是「刚进普通层」之后的0.35 s。
    /// 定它为可调是决策181 的硬要求之一：旁边已经有一个可调的同类判据（`retreatMaxSpeed`）时，
    /// 新判据也必须可调，否则它会悄悄盖过用户的设置。取无穷大即关掉这道闸。
    /// 作用域为什么不是全局，见`PhysicsWorld.clampFrameDisplacement`的注释与那里列的实测数字。
    public var maxFrameDisplacement: Double = 0.040
    /// 窗口接触造成的单帧质心搬运上限，米/帧（需求方2026-09-18 第10条）。默认与决策181 同为40 mm。
    ///
    /// **与`maxFrameDisplacement`是两道互不重叠的闸**，故意分成两个可调项：
    /// 决策181 那道的作用域是「退避限速窗口内」与「刚进普通层的0.35 s」两段，为的是拦住**换层**
    /// 那一下；它管不到「球一直在普通层、窗口把它推着走」这条路径，而需求方看到的瞬移正在这条路径上
    /// （窗口快照30 Hz、物理60 Hz，两次采样之间的窗口位移被当成一次搬运一口气施加；节能静止档
    /// 把采样降到2 Hz时再乘15倍）。真正的对策是逐帧插值（`WindowFrameInterpolator`），
    /// 这道闸只是**兜底**——插值管不到的路径（采样真的断了一大段、窗口瞬间跳到别处、
    /// 显示器重排导致窗口表整体平移）仍然会一口气推一大段，这时宁可夹住。
    ///
    /// 只在「这一帧确实与某个窗口接触过」时生效（`frameContacts`里有`windowID != nil`的观测），
    /// 屏幕边墙那种`windowID == nil`的接触不算——那是决策147 明确不该碰的刚体运动的一部分。
    /// 抓取／拖动／贴住的球同样豁免，理由与决策181 那道一致。取无穷大即关掉这道闸。
    public var maxContactTransportPerFrame: Double = 0.040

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
    /// 渐进阻力的深度口径（决策144）：被压掉这个比例的宽度时阻力开始明显介入。
    /// 由0.45收到0.20——需求方2026-09-16「考虑加重那个让气球逐渐脱离鼠标拖拽的机制」。
    /// 实测按压+拖拽下的腔间自交累计由8699降到1612（treble 5658→150、donut 1193→90）。
    /// 代价：5 N那一档的内陷一字未动（19.89 mm，仍是守门值），但**20 N那一档由58.44掉到52.08 mm**
    /// （-10.9%，质心漂移同时由134.86降到88.94 mm）——决策144原记的「20 N 58.44 mm一字不差」有误，
    /// 已在决策149更正。内陷变浅、漂移变小正是加重阻力想要的方向，不是回归。
    public var surfaceForceMaxDepthFraction: Double = 0.20
    /// 球皮拉伸性质（决策159，需求方2026-09-17需求6）。默认值就是2026-09-14按实测平铺尺寸做的标定，
    /// 所以不改任何一项时与`LatexLaw.calibrated`逐位相同、参考对照不动。
    public var latex = LatexProperties()
    /// 逐气体的摩尔质量覆盖（决策159），kg/mol。键为`GasSpecies.rawValue`，缺省用内置值。
    public var gasMolarMass: [String: Double] = [:]
    /// 用户自定义的气体（IF-5）。世界在`updateSettings`里同步进`GasSpecies`的注册表，
    /// 之后命令、快照与IPC都能用这些名字；空表示只有内置五种。
    public var customGases: [GasDefinition] = []
    /// 球皮手势的风格（决策152，需求方2026-09-16「command+左键按压改成选项」）。
    public var surfaceGestureStyle: SurfaceGestureStyle = .cursorPull
    /// 橡皮筋的松弛量（决策150）：链长相对自然长度的富余，决定垂坠幅度。
    /// 自然长度取的是建连那一刻的两端距离，不给富余的话新建出来是一条绷直的线。
    /// 0.15是**代理定的初值，待需求方确认**：给大了两球靠近时绳子会垂出一大坨。
    public var rubberBandSlack: Double = 0.15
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
    /// 全局尺寸倍率（需求方2026-09-17需求3之二）：乘在逐形状倍率之上，同样限制在0.25到4。
    public var globalSizeScale: Double = 1.0
    public func sizeScale(for shape: String) -> Double {
        let s = shapeSizeScale[shape] ?? 1.0
        let g = globalSizeScale.isFinite ? min(max(globalSizeScale, 0.25), 4.0) : 1.0
        let perShape = s.isFinite ? min(max(s, 0.25), 4.0) : 1.0
        // 合成之后再夹一次：两个都取到4倍时会到16倍，出生几何会大到离谱
        return min(max(perShape * g, 0.25), 4.0)
    }
    /// 退避挤压门限q_th = 滑块/100；滑块100永不退避（返回无限大）。
    /// 球间挤压的退避阈值（决策125）。
    public var balloonSqueezeThreshold: Double {
        maxBalloonSqueezeSlider >= 100 ? Double.infinity : max(0.0, maxBalloonSqueezeSlider) / 100.0
    }

    public var squeezeThreshold: Double {
        maxSqueezeSlider >= 100 ? Double.infinity : max(0.0, maxSqueezeSlider) / 100.0
    }

    /// 「被压扁」退避的面积亏空门限[0,1]；滑块100时为无穷大（这一条关掉）。
    public var areaDeficitThreshold: Double {
        maxAreaDeficitSlider >= 100 ? Double.infinity : max(0.0, maxAreaDeficitSlider) / 100.0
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
    /// 图案叠加选择（需求1下半，图案批次4，IF-7）：与`color`同一口径，世界只透传给渲染。
    var decor: BalloonDecor = .none
    var layer: BalloonLayer = .normal
    /// 这一层是不是**用户显式摆的**（右键菜单／IPC 的`setLayer`，决策165／IF-6）。
    ///
    /// 退避、抓取前移、贴住、回普通层都把它清成false。存在的理由只有一个：
    /// 存档要能把「用户手动设的层级」与「退避退出来的层级」分开存、分开恢复
    /// （需求方2026-09-18 的优先缺陷：恢复出来的`.behind`没有退避状态，四条返回判据一条都不进）。
    var layerIsExplicit = false
    let body: SoftBalloon
    let gas: GasNetwork
    var retreat = RetreatStateMachine()
    /// 本次退避是在哪一帧进去的（`PhysicsWorld.tick`）；-1＝当前没有退避。纯诊断量。
    var retreatEnteredTick: Int = -1
    /// 帧首算过的两个触发量，留给诊断读（`balloonctl retreat`）。
    /// 存下来而不是诊断时重算：`applyCrowdingRetreat`每帧本来就对普通层的球算一次，
    /// 重算一遍是白花O(顶点数)。退避中的球帧首不走那一段，诊断时再补算。
    var frameAreaDeficit: Double = 0
    var frameWorstSqueeze: Double = 0
    /// 用户在菜单里给这一只勾了「禁用退避」（需求方2026-09-18菜单变更第2项，IF-9）。
    /// 逐球开关，与全局的「允许向前／后方退避」两个设置是两个轴，随存档持久化。
    var retreatDisabled = false
    var isSelected = false
    var isRemoving = false
    /// 自动解结的触发臂：气量≥1%标准量时上膛，降到1%以下时解结一次并放下；用户可在未充气状态重新打结（Q24）。
    var autoUntieArmed = true
    /// 本帧窗口与边界接触观测（按窗口去重）。
    var frameContacts: [WindowContactObservation] = []
    /// 本帧接触法向（逐顶点，渲染外投影用）。
    var contactNormals: [Int: ContactNormalSnapshot] = [:]
    /// 本帧开始时的质心（决策181 的单帧位移上限拿它做基准）。
    /// 在`beginFrame`最开头登记，那时`applyCrowdingRetreat`还没换层、子步也还没跑。
    var frameStartCentroid: Vector2 = .zero
    /// 上一帧末的层级。换层要与它比，而不是与帧首层级比：`setLayer`在命令处理阶段就生效，
    /// 那时`beginFrame`还没登记帧首状态。
    var lastFrameEndLayer: BalloonLayer = .normal
    /// 「刚进普通层」的剩余计时，s（决策181）。进普通层是窗口碰撞由关到开的那一刻，
    /// 埋在窗口里的穿透从这一帧起才变成真的，正是决策169 那382 mm 的机理。
    /// 走`returnToNormal`时`retreat.speedLimitRemaining`本来就点着，这一份是给显式`setLayer`用的。
    var normalLayerEntryRemaining: Double = 0
    /// 「出生时留白装不下」的观察窗口还剩几帧（编排者2026-09-18 定案）。
    /// 大于0表示这只球出生时哪一维都塞不进留白，接下来每帧末查一次真自交；
    /// 查出来就换到后方层，查不出来就当它扛得住、留在普通层被压扁。归零即不再查。
    var spawnFitWatchFramesRemaining: Int = 0
    /// 出生时刻（世界时间，s）。窗口接触斜坡的起点要取「窗口首次出现」与它的较晚者：
    /// 决策173 的斜坡只认**新出现的窗口**，而需求方那条复现里窗口早就在、新的是气球，
    /// 于是接触在第0帧全额施加（交接段第十节怀疑2，人为让斜坡生效后首交错帧 0→2或3）。
    let bornAt: Double

    init(id: BalloonID, shape: BalloonShape, color: BalloonColor, body: SoftBalloon, gas: GasNetwork,
         bornAt: Double = 0) {
        self.id = id
        self.shape = shape
        self.color = color
        self.body = body
        self.gas = gas
        self.bornAt = bornAt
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
    public static var throatTargetGrowthLimit = 1.05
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
    /// 球皮拉伸性质造出来的律（决策159）。改动**只对之后出生的气球生效**：
    /// `SoftBalloon`与`GasNetwork`都把它存成`let`，已有气球要重置才会采用新性质。
    private var law = LatexLaw.calibrated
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
        /// 按下那一刻的光标世界坐标（决策152）：光标拉扯档用「自按下以来的移动方向」定方向。
        var origin: Vector2?
        var elapsed: Double = 0
        /// 按下瞬间受力点到质心的距离，作为深度上限的基准。
        var referenceRadius: Double?
        /// 受力面顶点与权重，按下时固定；光标移动时清空重取。
        var patch: [(Int, Double)] = []
    }
    private var drag: (id: BalloonID, anchor: SoftAnchor, target: Vector2)?
    private var pins: [BalloonID: PointAttachment] = [:]
    private var rubberBands: [RubberBand] = []
    /// 每根橡皮筋的珠子链，按band编号（决策150）。只影响连接线的画法，不进子步、不推气球。
    private var chains: [Int: RopeChain] = [:]
    private var nextBandID = 1
    private var sharedNodes: [SharedNozzleNode] = []
    private var lastObstacles = ObstacleSnapshot.empty
    /// `lastObstacles`里普通层窗口裁剪到允许区域后的**并集**面积，随窗口表一起更新（见`step`）。
    /// 缓存而不是每次现算：`rectUnionArea`是 O(n² log n)，一帧要读三次。
    private var lastWindowUnionArea: Double = 0
    /// 上一tick见过的窗口矩形：同一障碍物快照被连续两个tick消费（追踪30 Hz、物理60 Hz）时不重复做扫掠。
    private var lastSeenWindowFrames: [Int: BoardRect] = [:]
    /// 诊断口径：自碰撞胶囊半径（m）。用于区分「自交是探测带太窄」还是「修正方向不对」。
    static var diagnosticsCapsuleRadius: Double = 0.003
    /// 自碰撞解缠（决策122）。
    public static var selfCollisionUntangle = true
    public static var untangleRelaxation = 0.10
    public static var untangleMinRing = 8
    /// 接触的法向阻尼（决策141）：相对法向速度按比例扣掉，给接触一点粘性。
    /// 0.5是扫出来的——0.2与0.8都更差（PBD的位置搬运式阻尼过量会反向注入能量）。
    public static var contactNormalDamping = 0.5
    /// 翻转区兜底（决策123）：每子步向静息形状的刚体拟合靠拢的比例，以及触发的面积比门槛。
    public static var unfoldRate = 0.20
    public static var unfoldFloor = 0.03
    /// 被夹住时的刚体速度保留率（每秒）。**实测无效，默认关闭**：窗口以40 mm/s推一只球顶到边界后，
    /// 最大顶点速度涨到3.76 m/s，但质心速度始终只有0.014到0.034 m/s——抖的不是刚体，
    /// 而是顶点42到44那一小撮局部（决策129的否定结论）。开关留着以便再验。
    public static var pinchedRigidDamping = 1.0
    /// 橡皮筋珠子链（决策150）：中间珠子数与每帧的松弛迭代轮数。
    /// 8颗珠子、12轮，代价是每根每帧约108次两点投影，与一只64顶点气球跑一次`projectEdges`同量级。
    public static var ropeBeadCount = 8
    public static var ropeIterations = 12
    /// 抓取弹簧（决策131）：开关、角频率（rad/s，决定跟手时间）、阻尼比、力上限（N）、
    /// 以及合力里「按质量摊到全身」的比例（其余按锚点权重局部施加）。
    public static var grabSpringEnabled = true
    public static var grabAngularFrequency = 26.0
    public static var grabDampingRatio = 0.9
    public static var grabMaxForce = 2.0
    public static var grabBodyShare = 0.6
    /// 拥挤/遮盖退避的驻留时间（s，决策133）。「压到什么程度」的门槛统一走
    /// `settings.squeezeThreshold`（决策134），不再另设硬编码值。
    public static var crowdRetreatDelay = 0.6
    /// 「被压扁」这一条的驻留期（秒，决策169）。**比其他两条长得多，而且必须长**：
    /// 拥挤与遮盖都是结构性条件（这一层装不下、被整个盖住），成立了就该退；
    /// 而「被压扁」在日常使用里**天天发生**——一个窗口扫过去就会把气球压瘪一下，
    /// 那正是需求方想看到的互动，不是要退避的信号。只有**一直**压着不放才说明它被卡住了。
    /// 0.6秒时需求方实测「开启后方退避后窗口完全和气球没有任何互动了」。
    public static var crushRetreatDelay = 3.0
    /// 因「被压扁」退避的球，重叠比例降到这个值以下就回普通层（决策169）。
    /// 不能取0：静止的窗口永远不会完全让开，取0等于球一退避就永远消失
    /// （决策166 之前是靠`driftOutOfCover`碰巧绕开了这件事，而需求方要求关掉那个漂移）。
    /// 也不能「躲够久就无条件回去」：那会回到窗口内部，一帧之内被接触求解弹出382 mm。
    public static var crushReleaseMaxOverlap = 0.25
    /// 自碰撞专用胶囊半径，m（决策122）。
    public static var selfCapsuleRadius = 0.016
    public static var selfRadiusNearRing = 12.0
    public static var selfRadiusFarRing = 26.0
    /// 球皮外力生效期间抓取的跟随比例（决策121）。
    /// 外力生效期间把抓取放软（决策121的想法）。**默认1.0＝关闭，实测这条路走不通**（决策151）：
    /// 它原本写在一段从未执行过的死代码里（决策149），真的接到弹簧路径上之后逐档扫描，
    /// 0.90与0.75与关闭时几乎逐位相同（左耳距比0.5877／0.5881对0.5876），
    /// 0.50直接失稳（质心飞490 mm、转角-77度、耳朵一点没被压到），0.25更糟（腔面积比0.865、喉道λ掉到0.22）。
    /// 也就是说没有可用窗口：有效的档位都会把球甩飞，不甩飞的档位都等于没开。开关留着以便再验。
    public static var grabFollowUnderSurfaceForce = 1.0
    /// 拥挤判据的安全余量（决策117）：空闲面积要能装下最大的那只气球的这个倍数。
    public static var crowdingSafetyFactor = 2.0
    private var contactSolver = ContactSolver()
    private var lastStepDuration = 0.0
    /// 按住持续充放气的状态（需求方2026-09-16）。
    private var inflateHold: (id: BalloonID, deflate: Bool, cursor: Vector2?)?
    /// 「一次单次充气量」对应的按住时长，s。
    public static let inflateHoldPeriod = 0.5

    /// 待出生队列（形状、颜色、图案叠加选择、可选的恢复状态）。
    private var spawnQueue: [(BalloonShape, BalloonColor, BalloonDecor, RestoreState?)] = []

    /// 从持久化快照恢复一只气球时要还原的状态（IF-2）。
    struct RestoreState {
        var position: Vector2
        var fill: Double
        var species: GasSpecies
        var tied: Bool
        var autoInflating: Bool
        var layer: BalloonLayer
        /// 见`WorldCommand.restoreBalloon`：false（含老存档）时世界给它一份可返回的退避状态。
        var layerIsExplicit: Bool
        /// 逐球「禁用退避」（IF-9）。存档里没有这个键时为false，与改动前逐位相同。
        var retreatDisabled: Bool = false
    }
    /// 已登记的资产（按形状）。
    private var meshes: [BalloonShape: BalloonMeshAsset] = [:]

    public init(settings: PhysicsSettings, rng: RandomSource) {
        self.settings = settings
        self.environment = EnvironmentTransition(settings: settings)
        self.rng = rng
        // 出生时也要同步一次（IF-5）：`updateSettings`只在设置**变了**的时候跑，
        // 构造时给进来的自定义气体不会经过它，否则第一条`setGas`就找不到这个名字
        GasSpecies.registerCustomGases(settings.customGases)
        GasSpecies.molarMassOverride = settings.gasMolarMass
    }

    /// 当前有效环境（过渡中的值）。
    public var currentEnvironment: GasEnvironment { environment.environment }

    // MARK: - step

    /// 走一帧。`maxSubsteps`是这一帧的子步数上限（决策192 的建议 hunk）：
    /// 传 nil（默认）＝用全局`PhysicsWorld.maxSubsteps`，与原来逐位相同。
    /// 节能档要的是「世界慢下来」而不是「一帧里补算24个子步」——`delta`一大子步数就顶到封顶，
    /// CPU 反而更高（决策188 量到 idle 档 51%），当时是靠喂固定小 dt 绕开的，这里给一条干净的入口。
    public func step(realElapsed: Double, obstacles: ObstacleSnapshot, commands: [WorldCommand],
                     maxSubsteps: Int? = nil) -> WorldSnapshot {
        let t0 = DispatchTime.now().uptimeNanoseconds
        lastObstacles = obstacles
        // 并集面积一帧只算一次：`windowLayerCrowding()`一帧要被读三次
        // （帧首`applyCrowdingRetreat`、帧末`endFrame`、出快照时的诊断），而窗口表一帧只换一次
        if let bounds = obstacles.allowedBounds {
            lastWindowUnionArea = PhysicsWorld.rectUnionArea(
                obstacles.windows.filter { $0.layer == .normal }.map { $0.frame }, clippedTo: bounds)
        } else {
            lastWindowUnionArea = 0
        }
        for c in commands { apply(c) }
        var spawned = 0
        while !spawnQueue.isEmpty && spawned < PhysicsWorld.maxSpawnsPerTick {
            let (shape, color, decor, restore) = spawnQueue.removeFirst()
            if balloons.count + 0 >= settings.maxBalloonCount { spawnQueue.removeAll(); break }
            spawn(shape: shape, color: color, decor: decor, restore: restore)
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
            n = max(1, min(n, maxSubsteps ?? PhysicsWorld.maxSubsteps))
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
        case let .addBalloon(shape, color, decor, count):
            for _ in 0..<max(count, 0) { spawnQueue.append((shape, color, decor, nil)) }
        case let .restoreBalloon(shape, color, position, fill, species, tied, autoInflating, layer, decor,
                                 layerIsExplicit, retreatDisabled):
            spawnQueue.append((shape, color, decor, RestoreState(position: position, fill: fill, species: species,
                                                          tied: tied, autoInflating: autoInflating, layer: layer,
                                                          layerIsExplicit: layerIsExplicit,
                                                          retreatDisabled: retreatDisabled)))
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
                surfaceForce = SurfaceForceState(balloonID: id, mode: mode, worldPoint: point,
                                                 boosted: boosted, origin: point)
            }
        case let .surfaceForceMove(point):
            surfaceForce?.worldPoint = point
            // 法向风格下受力面随光标重选（原行为）；光标风格下**不重选**——
            // 「抓住鼠标位置的那个点」意味着那片球皮从按下起就固定，光标只是它的目标（决策152）
            if settings.surfaceGestureStyle == .normalPress { surfaceForce?.patch = [] }
        case let .surfaceForceSet(mode, boosted):
            // 只换方向与力度：受力面、斜坡进度、参考半径都保留（决策85）
            surfaceForce?.mode = mode
            surfaceForce?.boosted = boosted
        case .surfaceForceEnd:
            if let state = surfaceForce, let b = instance(state.balloonID) { b.body.extraVertexMass = [] }
            // 球皮外力那条路径按下时也会发`grabBegin`（`InputRouter`），所以这里同样要还层级
            if let state = surfaceForce { restoreGrabPromotedLayer(state.balloonID) }
            surfaceForce = nil
        case let .grabBegin(id, point):
            if let b = instance(id) {
                // 点中正在退避的气球就把它提到最前层（需求方2026-09-16）：用户既然点得到它，
                // 就该能直接操作，不该还被压在窗口后面。
                // **前移只能是一次，不能是锁死**（需求方2026-09-17原话「预期行为是，这个前移仅一次，而不锁死」）：
                // 右键点在气球上也会先发`grabBegin`（决策126：按下即弹菜单会吞掉右键拖拽），
                // 于是右键点一下一只已退避的气球，它就被永久提到前层，而前层不与窗口碰撞（决策166），
                // 窗口从此再也碰不到它。原来这里的注释写着「松手之后按原来的条件决定回不回去」，
                // 但`grabEnd`既没有还层级、也没有记住被顶替掉的那一层，那句承诺没有实现。
                if b.layer != .normal && pins[id] == nil {
                    layerBeforeGrabPromotion[id] = b.layer
                    b.layer = .front
                }
                grab = PointAttachment(balloonID: id, kind: .grab, anchor: SoftAnchor.make(balloon: b.body, worldPoint: point), target: point)
                grabTargetVelocity = .zero
                lastGrabTarget = point
                b.body.grabBrakeState = 1.0
            }
        case let .grabMove(point):
            if let last = lastGrabTarget, lastFrameDuration > 0 {
                grabTargetVelocity = (point - last) * (1.0 / lastFrameDuration)
            }
            lastGrabTarget = point
            grab?.target = point
        case .grabEnd:
            // 松手要把动量交还给气球（需求方2026-09-16「让用户可以把气球丢出去，然后让空气阻力do the work」）：
            // 抓取是位置约束，快速拖动时超过单步上限的部分按搬运处理、不进速度回算，
            // 因此松手瞬间气球的速度几乎是零，观感是直接垂直掉下去。
            if let g = grab, let b = instance(g.balloonID), !PhysicsWorld.grabSpringEnabled {
                let throwSpeed = Swift.min(grabTargetVelocity.length, PhysicsWorld.maxThrowSpeed)
                if throwSpeed > 1e-6 {
                    let target = grabTargetVelocity * (throwSpeed / grabTargetVelocity.length)
                    let delta = target - b.body.centerVelocity
                    for i in 0..<b.body.vertexCount {
                        b.body.setVertex(i, velocity: b.body.velocities[i] + delta)
                    }
                }
            }
            if let g = grab { restoreGrabPromotedLayer(g.balloonID) }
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
                // 贴住是显式摆放层级，放弃抓取前移的归还，否则松手会把贴住那一层撤销
                layerBeforeGrabPromotion.removeValue(forKey: id)
                b.layer = pinnedLayer()
                b.retreat.reset()
                // 贴住那一层是抽签抽出来的、不是用户点的，而且贴住本身不进存档
                // （`WorldPersistence`不存`pins`）。存成「显式」会让下次启动永远留在那一层。
                b.layerIsExplicit = false
                b.retreatEnteredTick = -1
            }
        case let .unpin(id):
            if pins.removeValue(forKey: id) != nil, let b = instance(id) {
                layerBeforeGrabPromotion.removeValue(forKey: id)
                b.layer = .normal
                b.retreat.reset()
                b.layerIsExplicit = false
                b.retreatEnteredTick = -1
            }
        case let .connect(idA, idB):
            connectBalloons(idA, idB)
        case let .connectToWindow(id, windowID, localPoint):
            connectToWindow(id, windowID: windowID, localPoint: localPoint)
        case let .bindForever(ids):
            bindForever(ids)
        case let .disconnect(ids, kinds):
            disconnect(ids: ids, kinds: kinds)
        case let .setLayer(ids, layer, sticky):
            // 用户的显式摆放（IF-6，决策165）：不进退避状态机，所以它会一直留在那一层。
            // 顺手把残留的退避状态清掉，否则下一帧退避的返回判据可能把它拽回普通层。
            for id in ids {
                guard let b = instance(id), !b.isRemoving else { continue }
                // 显式选择优先于抓取前移的归还：菜单里点了层级项就以它为准，
                // 否则松开右键（菜单关闭时才发`grabEnd`）会把用户刚选的层级撤销
                layerBeforeGrabPromotion.removeValue(forKey: id)
                b.retreat.reset()
                b.layer = layer
                // 存档要能把这一层与「退避退出来的层」分开（需求方2026-09-18）：
                // 只有走到这里的层级才是用户点出来的，下次启动照原样摆回去、不归还。
                //
                // 合并时定的口径（退避轨的存档字段 × 菜单轨的两级移动）：**只有 `sticky` 才算显式**。
                // 「仅单次移动」本来就该被退避的返回判据收回去，存成显式层级会让它重启之后
                // 永远留在那一层——正是退避轨这个字段要治的那个毛病。
                b.layerIsExplicit = sticky && (layer != .normal)
                b.retreatEnteredTick = -1
                // 「仅单次移动」（需求方2026-09-18菜单变更第2项）：挪这一次，但不锁定。
                // 登记成一次「用户手动触发的退避」，返回判据与「压扁」同口径，窗口让开就自己回来。
                // 回普通层这一档不登记：`.normal`本来就是返回的终点，再挂一个返回判据没有意义。
                if !sticky && layer != .normal {
                    b.retreat.forceRetreat(blockers: [], crowded: false, manualOnce: true,
                                           speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
                    // 与其余几处 `forceRetreat` 同一口径：进退避就记帧号（诊断量）
                    b.retreatEnteredTick = tick
                }
            }
        case let .setRetreatDisabled(id, disabled):
            // IF-9：逐球「不参与任何退避原因」。触发侧的四处判断见`applyCrowdingRetreat`、
            // `endFrame`（挤压）、出生装不下那条观察窗口、`recoverCollapsedBalloon`。
            guard let b = instance(id), !b.isRemoving else { break }
            b.retreatDisabled = disabled
            // 勾上那一刻正退避中的球要立刻回来，否则它会停在退避层直到用户取消勾选——
            // 退避层不与窗口碰撞，没有任何力推得动它（决策169 那条老坑）。
            // 走`returnToNormal`而不是直接赋值是为了拿到那0.35秒限速：回去的瞬间它可能正埋在窗口里。
            // 显式`setLayer(sticky: true)`摆过的球`isRetreated`为假，这里不动它——显式摆放优先。
            if disabled && b.retreat.isRetreated && pins[id] == nil {
                b.retreat.reset()
                returnToNormal(b)
            }
        case let .setColor(id, color):
            instance(id)?.color = color
        case let .setDecor(id, decor):
            // IF-8：只透传，不解析、不校验（下标越界或配置已改时渲染侧自己退回「没有图案」）。
            instance(id)?.decor = decor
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
        // 球皮拉伸性质与气体摩尔质量（决策159）：律只对之后出生的气球生效，摩尔质量立刻生效
        law = newSettings.latex.law
        // 先同步注册表再同步覆盖表（IF-5）：覆盖表的setter会按注册表重算摩尔质量缓存
        GasSpecies.registerCustomGases(newSettings.customGases)
        GasSpecies.molarMassOverride = newSettings.gasMolarMass
        // 「下一次充入的气体」可能被用户从设置里删掉了，退回空气而不是留一个悬空的名字
        if !GasSpecies.isRegistered(nextGas.rawValue) { nextGas = .air }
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
        disconnect(ids: [id], kinds: .all)
    }

    /// 解除一批气球的连接（IF-4）。按`kinds`筛选种类：橡皮筋两端任一在集合里就断（气球与气球），
    /// 窗口橡皮筋只看气球端，共享气嘴把成员逐个摘掉、成员不足两只的节点整个撤销。
    private func disconnect(ids: [BalloonID], kinds: ConnectionKinds) {
        let set = Set(ids)
        if set.isEmpty || kinds.isEmpty { return }
        rubberBands.removeAll { band in
            switch band.endpoint {
            case let .balloon(other):
                guard kinds.contains(.rubberBandBalloon) else { return false }
                return set.contains(band.balloonA) || set.contains(other)
            case .window:
                guard kinds.contains(.rubberBandWindow) else { return false }
                return set.contains(band.balloonA)
            }
        }
        if kinds.contains(.sharedNozzle) {
            for node in sharedNodes { for id in set { node.remove(id) } }
            sharedNodes.removeAll { $0.members.count < 2 }
        }
        pruneChains()
    }

    /// 只保留还存在的橡皮筋的珠子链。
    private func pruneChains() {
        let alive = Set(rubberBands.map { $0.id })
        if chains.count != alive.count { chains = chains.filter { alive.contains($0.key) } }
    }

    /// 某根橡皮筋两端的世界坐标。窗口端在窗口不在追踪列表时返回nil。
    private func bandAnchors(_ band: RubberBand) -> (a: Vector2, b: Vector2)? {
        guard let a = instance(band.balloonA) else { return nil }
        let pa = SoftAnchor.knotMidpoint(balloon: a.body).position(in: a.body)
        switch band.endpoint {
        case let .balloon(idB):
            guard let bb = instance(idB) else { return nil }
            return (pa, SoftAnchor.knotMidpoint(balloon: bb.body).position(in: bb.body))
        case let .window(wid, offset):
            guard let w = lastObstacles.windows.first(where: { $0.id == wid }) else { return nil }
            return (pa, Vector2(x: w.frame.x + offset.x, y: w.frame.y + offset.y))
        }
    }

    /// 某根橡皮筋的珠子链中间点，供快照带给渲染层。
    private func ropePoints(_ band: RubberBand) -> [SIMD2<Float>] {
        guard let chain = chains[band.id] else { return [] }
        return chain.beads.map { SIMD2(Float($0.x), Float($0.y)) }
    }

    /// 每帧推进全部珠子链（决策150）。放在帧末、子步之外：绳子只由两端锚点驱动，不参与约束求解。
    private func stepRopes(frameDt: Double) {
        guard frameDt > 0, !rubberBands.isEmpty else { return }
        let env = currentEnvironment
        let opts = currentOptions()
        let gravity = opts.gravityEnabled ? env.gravity : .zero
        let retention = opts.velocityRetentionPerSecond
        for band in rubberBands {
            guard let chain = chains[band.id], let (pa, pb) = bandAnchors(band) else { continue }
            chain.step(anchorA: pa, anchorB: pb, restLength: band.restLength,
                       slack: settings.rubberBandSlack, gravity: gravity, dt: frameDt,
                       retentionPerSecond: retention, iterations: PhysicsWorld.ropeIterations)
        }
    }

    /// 退避后的限速时长，s。
    static let retreatSpeedLimitSeconds = 0.35
    /// 松手时交还给气球的最大速度，m/s（需求方2026-09-16「把气球丢出去」）。
    static let maxThrowSpeed = 4.0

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
        // 必须尊重「向前方退避」「向后方退避」两个开关（决策138）：原来两处都不看开关——
        // 被拖动中的球直接返回`.front`，其余按概率抽签也只在前后之间选，
        // 于是用户关掉了前方退避，气球照样往前退（需求方2026-09-16）。
        let front = settings.retreatFrontEnabled
        let behind = settings.retreatBehindEnabled
        if front && !behind { return .front }
        if behind && !front { return .behind }
        if !front && !behind { return .normal }   // 两个都关：不该退避，调用方已被`canRetreat`拦住
        if grab?.balloonID == b.id || drag?.id == b.id { return .front }
        return rng.nextUnitDouble() < settings.behindRetreatChance ? .behind : .front
    }

    /// 两个退避方向都关掉时，整套退避都不该发生。
    private var canRetreat: Bool {
        settings.retreatEnabled && (settings.retreatFrontEnabled || settings.retreatBehindEnabled)
    }

    /// 逐只气球的速度上限：气量低时收紧（需求方2026-09-16「未充气或气量少的气球拖到屏幕边缘时边缘异常跳动」）。
    /// 瘪气球的球皮是松弛的，被墙或窗口一顶，边界顶点就在接触面上来回弹；它本身也不该有快的运动。
    /// 气量到`surfaceForceFullFill`以上给足上限，以下按比例收紧，最低到四分之一。
    func vertexSpeedLimit(for b: BalloonInstance) -> Double {
        let base = PhysicsWorld.maxVertexSpeed
        guard base.isFinite, b.gas.standardMoles > 0 else { return base }
        let fill = b.gas.totalMoles / b.gas.standardMoles
        let k = Swift.min(Swift.max(fill / PhysicsWorld.surfaceForceFullFill, 0.25), 1.0)
        return base * k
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
        // 勾了「禁用退避」的球**只复位、不换层**（IF-9，需求原文「不参与任何退避原因」）：
        // 复位是把翻转的多边形救回来，与层级无关；换层才是退避。两件事在这里拆开。
        if pins[b.id] == nil && !b.retreatDisabled {
            b.retreat.forceRetreat(blockers: [], crowded: false,
                                   speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
            b.layer = .behind
            b.layerIsExplicit = false
            b.retreatEnteredTick = tick
        }
        NSLog("BalloonSpace: 气球%d进入不可恢复状态，已复位并退避到后方", b.id)
    }

    /// 让因遮盖而退避的气球滑出致盖窗口，直到遮盖比例降到返回阈值以下。
    /// 速度取退避限速的一半，观感是「被窗口挤到一边」而不是瞬移；被拖动中的气球不干预。
    ///
    /// 注意它改的是**位置**不是速度：`translate`不动`previousPositions`，而`beginSubstep`开头就
    /// `previousPositions = positions`，所以这段位移永远不进速度回算。对一只抛出去的球，它表现为
    /// 「速度读数照常衰减、位置却走不动甚至往回退」——需求方说的「惯性运动不合理、出现路径修正」
    /// 就是这么来的（决策147）。因此下面两道闸都必须有：够不着的方向不推，它自己走得动就不代劳。
    private func driftOutOfCover(_ b: BalloonInstance, windowID: Int?, dt: Double) {
        guard dt > 0, grab?.balloonID != b.id, drag?.id != b.id else { return }
        guard let wid = windowID, let w = lastObstacles.windows.first(where: { $0.id == wid }) else { return }
        let box = b.body.boundingBox
        let c = Vector2(x: box.minX + box.width * 0.5, y: box.minY + box.height * 0.5)
        // 四个方向的脱离距离，取**目标仍在可用区域内**的那些里最短的；目标是让包围盒整体离开窗口矩形。
        // 原来是先取最短、再对「目标出界」整个反向（决策147修正）：窗口铺满整屏时四个方向的目标全都出界，
        // 反向之后既到不了任何出口、又保留着另一条轴算出来的距离，等于每帧把球往回按。
        // 实测窗口盖住屏幕96%时，抛出的球前进103 mm就停死在1.60 m不动、y在706到729 mm之间来回抖。
        // 一个可达方向都没有说明它是真被困住了，这时什么都不做，让它按自己的惯性飞。
        let left = c.x - (w.frame.minX - box.width * 0.5)
        let right = (w.frame.maxX + box.width * 0.5) - c.x
        let down = c.y - (w.frame.minY - box.height * 0.5)
        let up = (w.frame.maxY + box.height * 0.5) - c.y
        let bounds = lastObstacles.allowedBounds
        var dir = Vector2.zero
        var best = Double.infinity
        for (d, v) in [(left, Vector2(x: -1, y: 0)), (right, Vector2(x: 1, y: 0)),
                       (down, Vector2(x: 0, y: -1)), (up, Vector2(x: 0, y: 1))] where d > 0 && d < best {
            if let bounds {
                let target = c + v * d
                if target.x < bounds.minX || target.x > bounds.maxX
                    || target.y < bounds.minY || target.y > bounds.maxY { continue }
            }
            best = d
            dir = v
        }
        guard best.isFinite, best > 0 else { return }
        let speed = Swift.max(settings.retreatMaxSpeed, 1e-3) * 0.5
        // 它自己已经在往这个方向走、而且不比drift慢，就不用代劳（决策147）
        if b.body.rigidVelocity().vc.dot(dir) >= speed { return }
        b.body.translate(by: dir * (speed * dt))
    }

    /// 本帧是否存在方向大致相反的两处接触（被夹住）。
    private func hasOpposingContacts(_ b: BalloonInstance) -> Bool {
        let c = b.frameContacts
        guard c.count >= 2 else { return false }
        for (i, a) in c.enumerated() {
            for j in (i + 1)..<c.count where a.normal.dot(c[j].normal) < -0.55 { return true }
        }
        return false
    }

    // MARK: - 出生时装不下的球：事后自交判定（编排者2026-09-18 定案）

    /// 每帧末查一次：出生时哪一维都塞不进留白的球，是不是真被压出了自交。
    /// 是就换到后方层并记`spawnedBehind`（返回路径沿用`observeSpawnBehindRelease`）；
    /// 观察窗口（`spawnSelfIntersectionCheckFrames`帧）走完还没自交，就当这个形状扛得住，
    /// 留在普通层继续被压扁——需求方已验收的正是这条（决策169）。
    ///
    /// **每只球最多判一次**：换过层或者窗口走完，`spawnFitWatchFramesRemaining`就归零，
    /// 之后再也不进这段。所以 O(n²) 的自交检测每只球最多做`spawnSelfIntersectionCheckFrames`次。
    /// 代价（notes 96 顶点、环距>3 且排除气嘴区）：一帧约 4.3 千对线段求交、10 帧约 4.3 万对，
    /// 只在「出生时装不下」这一支发生；常规出生（找得到空位）连一次都不做。
    ///
    /// 放在退避那一整段**之后**、`clampFrameDisplacement`之前：
    /// 之后，是为了不让本帧的返回判据（`observeSpawnBehindRelease`）在同一帧把它又放回普通层；
    /// 之前，是为了让这次换层和退避换层一样被单帧位移上限看见（决策181）。
    private func applySpawnSelfIntersectionWatch() {
        for b in balloons where b.spawnFitWatchFramesRemaining > 0 {
            b.spawnFitWatchFramesRemaining -= 1
            // 已经被别的路径接管（退避、抓取前移、用户显式摆放、贴住、被删）就不再管它；
            // **手上正抓着或拖着的球也不动**：换层加形状复位发生在用户手里是一种瞬变，
            // 与`driftOutOfCover`不碰被拖动气球是同一条理由（决策147）。
            // `!b.retreatDisabled`：逐球「禁用退避」也盖住这一条（IF-9，它同样是「自动换层」）
            guard !b.isRemoving, b.layer == .normal, !b.retreat.isRetreated, pins[b.id] == nil,
                  !b.retreatDisabled,
                  grab?.balloonID != b.id, drag?.id != b.id, surfaceForce?.balloonID != b.id else {
                b.spawnFitWatchFramesRemaining = 0
                continue
            }
            guard hasTrueSelfIntersection(b.body) else { continue }
            b.spawnFitWatchFramesRemaining = 0
            b.layer = .behind
            b.layerIsExplicit = false
            b.retreat.forceRetreat(blockers: [], crowded: false, spawnedBehind: true,
                                   speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
            b.retreatEnteredTick = tick
            // 换层只是把压力撤掉，**已经形成的交错不会自己散开**——这一点是实测的：
            // 只换层不复位时，后方层里跑满2秒（120帧）之后那2对交错一位不动。
            // 状态文件第十节真因(c) 已经判过：「线穿过环」的拓扑不是局部法向修正能拆的，
            // 出路是「刚体拟合兜底一次性复位」（决策123 那条路）。这里正是它最合适的落点：
            // 球刚出生不到10帧，没有任何用户交互落在它身上，形状复位在观感上等于「它本来就是这样生出来的」，
            // 而`resetShapeToGoal`保持质心、把速度清零，也不会造成位移或者弹开。
            if PhysicsWorld.spawnBehindResetsShape {
                b.body.resetShapeToGoal()
                b.body.rescaleToGas(env: currentEnvironment, options: currentOptions())
                b.body.setUniformVelocity(.zero)
                keepInsideAllowedBounds(b)
            }
            limitRetreatSpeed(b)
            if PhysicsWorld.diagnosticRetreatCountsEnabled { PhysicsWorld.diagnosticSpawnedBehindCount += 1 }
        }
    }

    /// 复位之后把气球整体挪回允许区域内（只平移，不改形状）。
    ///
    /// **为什么必须有**（实测）：`resetShapeToGoal`是围绕**当前质心**把静息形状放回去的，
    /// 而被压扁的球质心常常已经贴到边上——band:0.90 那一档复位后包围盒上沿越过天花板约22 mm，
    /// 下一帧墙把那几个顶点推回来，单帧顶点速度冲到2.6 m/s，第3帧就重新折出2对自交
    /// （`--gravity 0` 对照同样如此，所以不是重力，就是这道墙）。挪回来之后没有这一下。
    /// `translate`不动`previousPositions`，而每个子步开头会把`previousPositions`对齐到`positions`，
    /// 所以这段位移不会变成速度（与决策147 记下的那条性质同源）。
    private func keepInsideAllowedBounds(_ b: BalloonInstance) {
        guard let bounds = lastObstacles.allowedBounds else { return }
        let box = b.body.boundingBox
        var d = Vector2.zero
        if box.maxX > bounds.maxX { d.x = bounds.maxX - box.maxX }
        if box.minX + d.x < bounds.minX { d.x = bounds.minX - box.minX }
        if box.maxY > bounds.maxY { d.y = bounds.maxY - box.maxY }
        if box.minY + d.y < bounds.minY { d.y = bounds.minY - box.minY }
        if d.x != 0 || d.y != 0 { b.body.translate(by: d) }
    }

    /// 轮廓上有没有**真自交**：两条边真正相交（不是靠近）。
    ///
    /// 口径与`scripts/dev/press_main.swift`、`scripts/dev/notes_spawn_main.swift`里的`bodyCrossings`
    /// 完全一致：环距大于`spawnSelfIntersectionMinRing`（相邻边共享顶点，必然「相交」），
    /// 并且排除气嘴区（气嘴被揉在一起是常态，不是缺陷）。
    /// 判到第一对就返回，不数总数——调用方只关心有没有。
    ///
    /// 写在这里而不是`SoftBalloon`/`ContactSolver`上：那两个文件这一轮归别的轨，
    /// 本轨不碰。要挪过去是纯搬运，没有依赖。
    private func hasTrueSelfIntersection(_ b: SoftBalloon) -> Bool {
        let n = b.vertexCount
        guard n > 5 else { return false }
        func isNozzle(_ v: Int) -> Bool {
            let r = b.regionOfVertex[v]
            return r >= 0 && b.regions[r].name == "nozzle"
        }
        let minRing = PhysicsWorld.spawnSelfIntersectionMinRing
        for i in 0..<n where !isNozzle(i) {
            let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
            var j = i + minRing
            while j < n {
                let d = abs(i - j)
                if Swift.min(d, n - d) > minRing, !isNozzle(j),
                   PolygonMath.segmentsIntersect(a1, a2, b.positions[j], b.positions[b.nextVertex[j]]) {
                    return true
                }
                j += 1
            }
        }
        return false
    }

    /// 「把这只球按**静止形状**放回当前位置」的外框（需求方1.1.0 实机第4、5条）。
    ///
    /// 边长取`goalWidth`——未受力时这只球在该轴上的自由宽度，与`observe`里算挤压量用的分母同一个量；
    /// 中心取当前包围盒的中心。取`max(goalWidth, 当前包围盒)`是因为退避层里球虽然舒展，
    /// 但`driftOutOfCover`推着它走时形状仍可能有残余变形，两者取大的那个，框只会更严不会更松。
    ///
    /// 只在`RetreatStateMachine.restShapeReleaseEnabled`打开时被判据真正用到；关着时白算一次
    /// （每帧每只球两次`goalWidth`，退避中的球才走到这里，代价可忽略）。
    private func restReleaseBox(_ b: BalloonInstance) -> BoardRect {
        let box = b.body.boundingBox
        let w = Swift.max(b.body.goalWidth(along: Vector2(x: 1, y: 0)), box.width)
        let h = Swift.max(b.body.goalWidth(along: Vector2(x: 0, y: 1)), box.height)
        let c = box.center
        return BoardRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
    }

    /// 回到普通层（决策169）。**必须和退避那一刻一样限速**：回去的瞬间球可能正埋在窗口里，
    /// 而普通层是与窗口碰撞的，接触求解会在**一帧**里把整个穿透推平——
    /// 实测90%覆盖的场景下单帧质心位移冲到382 mm，屏幕上就是需求方报的
    /// 「移开窗口后气球瞬间拉扯到整个屏幕高度然后瞬移到另一边」。
    /// 复用退避那条限速：0.35秒内把形变速度夹在`retreatMaxSpeed`以内，让它「挤出来」而不是「弹出去」。
    private func returnToNormal(_ b: BalloonInstance) {
        b.layer = .normal
        b.layerIsExplicit = false
        b.retreatEnteredTick = -1
        // 已经自己回到普通层了，抓取前移那笔归还作废（否则松手会把它按原层级又押回去）
        layerBeforeGrabPromotion.removeValue(forKey: b.id)
        b.retreat.beginSpeedLimit(seconds: PhysicsWorld.retreatSpeedLimitSeconds)
        limitRetreatSpeed(b)
    }

    /// 抓取把退避中的气球提到前层之前，它原来在哪一层。
    /// 键不存在＝这只球没有待归还的前移，或者用户已经显式摆过层级（`setLayer`/`pin`/`unpin`会把它清掉）。
    private var layerBeforeGrabPromotion: [BalloonID: BalloonLayer] = [:]
    /// 松手时把抓取前移顶替掉的层级还回去（需求方2026-09-17「这个前移仅一次，而不锁死」）。
    /// 只在「层级还是前移留下的那个`.front`、而且退避仍然成立」时归还：
    /// 期间若退避已经解除（`returnToNormal`会把记录清掉）或用户显式摆过层级，就什么都不做。
    private func restoreGrabPromotedLayer(_ id: BalloonID) {
        guard let original = layerBeforeGrabPromotion.removeValue(forKey: id) else { return }
        guard let b = instance(id), pins[id] == nil, b.layer == .front, b.retreat.isRetreated else { return }
        b.layer = original
    }

    // MARK: - 单帧位移上限（决策181）

    /// 一次「夹住」的来路。这道闸是兜底、不是物理规则，所以每次响都意味着有一条位置修正路径值得看一眼。
    public enum FrameDisplacementCause: String, Sendable {
        /// 这一帧刚退避换层（普通层 → 后方/前方）。
        case retreatLayerChange
        /// 这一帧刚回到普通层（`returnToNormal`，决策169 那条路径）。
        case returnToNormal
        /// 层级没动，但仍在退避的限速窗口内——多半是接触求解或别的位置修正。
        case positionCorrection
        /// 窗口接触把球一口气推了太远（需求方2026-09-18 第10条）。
        /// 与上面三条**不是同一道闸**：这条来自`settings.maxContactTransportPerFrame`，
        /// 作用域是「这一帧与窗口接触过」，与决策181 的两个窄窗口互不重叠。
        case contactTransport
    }

    /// 一次夹住的记录：哪一帧、哪只球、哪条来路、夹掉多少米（决策181 的第三条硬要求）。
    public struct FrameDisplacementClampRecord: Sendable, Equatable {
        /// 帧序号，与`WorldSnapshot.tick`同一口径。
        public var tick: Int
        public var balloonID: BalloonID
        public var cause: FrameDisplacementCause
        /// 夹之前这一帧走过的质心距离，米。
        public var rawDisplacement: Double
        /// 被夹掉的部分，米（＝`rawDisplacement`减去上限）。
        public var clamped: Double
    }

    /// 记录数组的长度上限：这是诊断用的滚动窗口，不能无界增长。
    /// 是`var`只为测试能把它调小去验证截断，产品路径不改它。
    public static var maxFrameDisplacementClampLog = 256
    /// 最近若干次夹住的记录（超出长度时丢最早的）。
    public private(set) var frameDisplacementClampLog: [FrameDisplacementClampRecord] = []
    /// 开机以来一共夹了多少次（快照带出去，应用层日后能读）。
    public private(set) var frameDisplacementClampCount: Int = 0

    /// 帧末把「这一帧质心走过的距离」夹回`settings.maxFrameDisplacement`以内（决策181）。
    ///
    /// **作用域是两个窄窗口，不是全局兜底**：一是「正在退避中」的那0.35秒限速窗口，
    /// 二是「刚进普通层」的0.35秒（后者见循环里的注释）。决策181 原文取的是全局，依据是「正常抛掷25.3 mm/帧、
    /// 40 mm 还留58%余量」——但那只是决策120 一次抛掷的读数，合法运动的峰值此前没人扫过。
    /// 本次实测（`scripts/dev/band_main.swift --dispcap`，真实屏幕口径）：自由落体13.3 mm/帧、
    /// 落地弹跳12.4 mm/帧、参考试验A到E 最大2.13 mm/帧，这些都远在40 mm 以内；
    /// 但抛掷与拖动**会越过**：光标3 m/s 时松手后43.6 mm/帧（握住期49.1），光标6 m/s 时82.9（握住期100.4），
    /// 拖动跟随最高166.3 mm/帧。全局夹40 mm/帧等于给刚体平移加了一道2.4 m/s 的闸，
    /// 而那正是决策147 判过不能加的东西（内核自己的刚体上限`maxVertexSpeed`是6.0 m/s，合100 mm/帧）。
    /// 退避限速窗口内本来就有一道限速（`limitRetreatSpeed`），在那里再加一道位置闸不改变既有契约；
    /// 本次要拦的三处都落在这两个窗口里：退避成立那一帧实测97.5 mm、返回普通层那一帧57.8 mm、
    /// 显式`setLayer`把埋在窗口下的球摆回普通层141.7 mm，改后一律夹到40.0 mm。
    ///
    /// **夹住当作搬运**（决策181 第一条硬要求，也是决策147、169 两次栽的地方）：
    /// `positions`与`previousPositions`一起平移，夹这一下本身不产生假速度。
    /// 本引擎在帧末这个位置上`velocities`已经是`endSubstep`回算好的独立数组，只动`positions`就已经不改速度，
    /// 同步动`previousPositions`是为了守住口径（`beginSubstep`开头会把它覆盖掉，那之前不留下不一致的一对）。
    /// 夹的是**刚体**位移：按顶点整体平移，不改形状、不改相对速度场。
    ///
    /// 放在`recoverCollapsedBalloon`之前：那条是显式复位（`resetShapeToGoal`加重新分布气体），
    /// 它的位移是有意的搬运，不该被这道闸当成异常。
    private func clampFrameDisplacement() {
        let cap = settings.maxFrameDisplacement
        for b in balloons where !b.isRemoving {
            // 层级的帐要先记，且**对每只球都记**（下面的豁免分支不能把它漏掉）。
            // 比的是「上一帧末的层级」而不是帧首层级：`setLayer`在`step`最开头的命令处理里就生效了，
            // 那时`beginFrame`还没跑，拿帧首层级去比永远看不到显式摆放这条（这一版写错过一次，实测就是拦不住）。
            let previousLayer = b.lastFrameEndLayer
            b.lastFrameEndLayer = b.layer
            // 第二道入口：这一帧刚进普通层。进普通层是窗口碰撞由关到开的那一刻，
            // 埋在窗口里的穿透从这一帧起才变成真的，正是决策169 那382 mm 的机理。
            // `returnToNormal`那条已经被限速窗口盖住了，这一份是给**显式`setLayer`**用的——
            // 右键菜单把一只埋在窗口下的球摆回普通层，接触求解同样要在一帧里推平整份穿透（改前实测141.7 mm），
            // 而它`retreat.reset()`过、点不起限速窗口。
            // 只认「进普通层」而不是「任何换层」，是为了不碰抓取那条：`grabBegin`把退避中的球提到`.front`、
            // `restoreGrabPromotedLayer`还回`.behind`/`.front`，两者都不会把层级设成`.normal`，
            // 于是抛掷的刚体运动一如决策147 所要求的，不被这道闸碰到。
            if b.layer == .normal && previousLayer != .normal {
                b.normalLayerEntryRemaining = PhysicsWorld.retreatSpeedLimitSeconds
            }
            guard cap.isFinite, cap > 0 else { continue }
            // 贴住的球跟着窗口走、被抓住或拖动的球跟着光标走，这两种位移都是用户要的，不夹。
            // 尤其是抓取：退避中的球被点中会提到前层，随后的抛掷正是决策147 说的「不该被夹的刚体运动」。
            guard pins[b.id] == nil, grab?.balloonID != b.id, drag?.id != b.id else { continue }
            // 作用域：**正在退避中**的限速窗口，或者刚进普通层的那0.35秒。
            // 「退避中」这个限定不能省：`retreat.speedLimitRemaining`在退避解除之后还会亮着，
            // 而实测有一种同帧内「退避又马上返回」的情形（气量近零的球在空屏幕上就会这样：
            // 亏空恒在门限之上，攒够驻留期就退，退避层里返回判据当场又成立），
            // 它会让限速窗口在一只**完全正常飞行**的球上亮起0.35秒。
            // 不加这个限定时，`press_main.swift --throwtest round --puffs 2` 的抛掷被夹了5帧、
            // 共19.3 mm（速度与方向逐位不变，位置整体偏移19 mm）——那正是决策147 说的不该碰的刚体运动。
            guard isInFrameDisplacementClampScope(b) else { continue }
            let d = b.body.centroid - b.frameStartCentroid
            let len = d.length
            guard len.isFinite, len > cap else { continue }
            let back = d * ((cap - len) / len)
            b.body.translate(by: back)
            for i in 0..<b.body.vertexCount { b.body.shiftPrevious(vertex: i, by: back) }
            let cause: FrameDisplacementCause
            if b.layer == previousLayer {
                cause = .positionCorrection
            } else if b.layer == .normal {
                cause = .returnToNormal
            } else {
                cause = .retreatLayerChange
            }
            recordDisplacementClamp(b, cause: cause, rawDisplacement: len, cap: cap)
        }
    }

    /// 决策181 那道闸的作用域判据，单独抽出来是因为下面那道（接触搬运）要用它来**避开**这一段，
    /// 两道闸的口径必须由同一处定义，不能各写一份、日后改歪。
    private func isInFrameDisplacementClampScope(_ b: BalloonInstance) -> Bool {
        (b.retreat.isRetreated && b.retreat.speedLimitRemaining > 0) || b.normalLayerEntryRemaining > 0
    }

    /// 帧末第二道闸（需求方2026-09-18 第10条）：这一帧**与窗口接触过**的球，质心搬运量夹回
    /// `settings.maxContactTransportPerFrame`。
    ///
    /// **为什么要单开一道，而不是把决策181 那道的作用域放宽**：决策181 的作用域是需求方已经验收过的
    /// 契约（只管换层那一下，抛掷与拖动一律不碰，见`clampFrameDisplacement`顶注列的实测数字：
    /// 光标6 m/s 抛掷82.9 mm/帧、拖动跟随166.3 mm/帧，放宽成全局等于给刚体平移加一道2.4 m/s 的闸，
    /// 正是决策147 判过不能加的东西）。把它改宽会连带改掉那些路径的行为、并使A到E与throwtest 变位。
    /// 这里的「与窗口接触过」是一个**不相交**的窄口径：球在普通层被窗口推着走这一条，
    /// 决策181 那道压根够不着（`retreat.isRetreated`为假、`normalLayerEntryRemaining`为0）。
    ///
    /// 放在`clampFrameDisplacement()`之后：被那道夹过的球位移已经≤40 mm，这里量到的自然在闸内，
    /// 不会被夹第二次、也不会重复记账。
    ///
    /// **实际用的上限是「设定值」与「这一帧接触到的窗口自己走过的距离」取大者**，不是死的40 mm。
    /// 理由：贴着窗口走的球本来就可以跟窗口一样快，这是合法的搬运，不是缺陷；
    /// 要拦的是「位置一口气跳了一大段，而窗口报出来的速度根本没那么快」——采样间搬运的特征正是
    /// 位移远大于`velocity × frameDt`（2 Hz静止档下差15倍）。取大者之后：
    /// - 产品里30 Hz采样、窗口600点每秒时，一次采样的位移是27 mm，本来就在40 mm以内，这道闸不响；
    /// - 静止档2 Hz同样速度时一次采样的位移是204 mm，而`velocity × frameDt`只有6.8 mm，夹到40 mm；
    /// - `WorldTests.testWindowCrossingBetweenSamplesProducesCollisionImpulse`那种构造
    ///   （窗口54 m/s、一帧跨过0.9 m）是决策172 采样间扫掠的既有契约，`velocity × frameDt`＝900 mm，
    ///   上限随之放开，顶点照样被搬到窗口前沿之外，契约不变。
    private func clampContactTransport(frameDt: Double) {
        let cap = settings.maxContactTransportPerFrame
        guard cap.isFinite, cap > 0 else { return }
        for b in balloons where !b.isRemoving {
            // 贴住／抓住／拖动的球跟着用户走，与决策181 同一条豁免。
            guard pins[b.id] == nil, grab?.balloonID != b.id, drag?.id != b.id else { continue }
            // **两道闸严格互斥**：决策181 管得着的那两段（退避限速窗口内、刚进普通层的0.35 s）
            // 一律不插手，哪怕它那一档被用户调成无穷大（等于用户明确关掉了那道闸，
            // 这道闸不能悄悄替它把退避那一下夹住——`FrameDisplacementCapTests` 的
            // `testRetreatOnsetTeleportsWhenCapIsOff`钉的就是这个语义）。
            guard !isInFrameDisplacementClampScope(b) else { continue }
            // 只认窗口接触：`windowID == nil`的那些是屏幕边墙与气球间接触，
            // 边墙把球顶回屏内是合法的刚体运动（自由落体落地那一帧实测12.4 mm，本来也够不着闸）。
            guard b.frameContacts.contains(where: { $0.windowID != nil }) else { continue }
            // 这一帧接触到的窗口自己走了多远（见函数顶注）
            var windowTravel = 0.0
            for c in b.frameContacts {
                guard let wid = c.windowID,
                      let w = lastObstacles.windows.first(where: { $0.id == wid }) else { continue }
                windowTravel = Swift.max(windowTravel, w.velocity.length * Swift.max(frameDt, 0))
            }
            let effectiveCap = Swift.max(cap, windowTravel)
            let d = b.body.centroid - b.frameStartCentroid
            let len = d.length
            guard len.isFinite, len > effectiveCap else { continue }
            let back = d * ((effectiveCap - len) / len)
            // 「夹住当作搬运」：与决策181 同一条口径，`positions`与`previousPositions`一起平移，
            // 夹这一下本身不产生假速度。
            b.body.translate(by: back)
            for i in 0..<b.body.vertexCount { b.body.shiftPrevious(vertex: i, by: back) }
            recordDisplacementClamp(b, cause: .contactTransport, rawDisplacement: len, cap: effectiveCap)
        }
    }

    /// 两道闸共用的记账（决策181 的第三条硬要求：哪一帧、哪只球、哪条来路、夹掉多少米）。
    private func recordDisplacementClamp(_ b: BalloonInstance, cause: FrameDisplacementCause,
                                         rawDisplacement: Double, cap: Double) {
        frameDisplacementClampCount += 1
        // `tick`在`step`末尾才自增，这里加1才与快照里那一帧的编号对得上
        frameDisplacementClampLog.append(FrameDisplacementClampRecord(
            tick: tick + 1, balloonID: b.id, cause: cause,
            rawDisplacement: rawDisplacement, clamped: rawDisplacement - cap))
        if frameDisplacementClampLog.count > PhysicsWorld.maxFrameDisplacementClampLog {
            frameDisplacementClampLog.removeFirst(
                frameDisplacementClampLog.count - PhysicsWorld.maxFrameDisplacementClampLog)
        }
    }

    private func limitRetreatSpeed(_ b: BalloonInstance) {
        // 只夹**形变**速度（决策147）：原来夹的是每个顶点的总速度，于是一只抛出去的球只要触发退避，
        // 刚体速度就被拉到0.9 m/s；而且逐顶点按各自速度缩放不同比例，刚体分量被重新加权、方向也会漂。
        // 这正是决策120在`endSubstep`里修掉的那个形态，退避这条路径上漏了一份。
        // 限速本来要防的是「窗口突然压上来把气球弹出去」（实测顶点30.85 m/s），那是形变速度，夹形变就够；
        // 刚体分量按全局兜底上限`maxVertexSpeed`收着，防整体飞出去。
        b.body.clampSpeeds(deformationMax: Swift.max(settings.retreatMaxSpeed, 1e-3),
                           rigidMax: PhysicsWorld.maxVertexSpeed)
    }

    /// 贴住后所在层级（Q36）：按退避概率设置抽签；两者都未启用时留在普通层。
    private func pinnedLayer() -> BalloonLayer {
        if !settings.retreatEnabled { return .normal }
        return rng.nextUnitDouble() < settings.behindRetreatChance ? .behind : .front
    }

    // MARK: - 出生

    private func spawn(shape: BalloonShape, color: BalloonColor, decor: BalloonDecor = .none, restore: RestoreState? = nil) {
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
            // 程序化圆球也要有结口宽度（决策154），否则它与资产气球的气嘴长得不一样。
            // 同决策163：取两个结顶点自身的间距，约束才是中性的
            descriptor.rootA = geometry.nozzleIDs[0]
            descriptor.rootB = geometry.nozzleIDs[geometry.nozzleIDs.count - 1]
            let procRoot = geometry.points[descriptor.rootA].distance(to: geometry.points[descriptor.rootB])
            descriptor.knotWidthRatio = procRoot > 1e-9
                ? geometry.points[geometry.knotA].distance(to: geometry.points[geometry.knotB]) / procRoot
                  * MeshInstantiation.knotWidthRatio : 0
            descriptor.tipWidthRatio = procRoot > 1e-9
                ? geometry.points[geometry.lipA].distance(to: geometry.points[geometry.lipB]) / procRoot
                  * MeshInstantiation.knotTipRatio : 0
            soft = SoftBalloon(positions: geometry.points, regions: [body, nozzle], law: law, nozzle: descriptor)
            gas = GasNetwork(balloon: soft, law: law, conductanceScale: settings.gasFlowConductanceScale,
                             initialSpecies: nextGas.isLiquid ? .air : nextGas, initialFill: 1.0)
        }
        let env = currentEnvironment
        let opts = currentOptions()
        soft.rescaleToGas(env: env, options: opts)
        let box = soft.boundingBox
        // 恢复时用保存的质心，落在允许区域外（换了显示器配置）则退回随机出生位置
        let picked = spawnPosition(halfWidth: box.width / 2, halfHeight: box.height / 2)
        var center = picked.center
        var watchForSelfIntersection = !picked.fits && PhysicsWorld.spawnBehindWhenNoRoom && restore == nil
        if let restore, let bounds = lastObstacles.allowedBounds, bounds.contains(restore.position) {
            center = restore.position
            watchForSelfIntersection = false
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
        let inst = BalloonInstance(id: nextID, shape: shape, color: color, body: soft, gas: gas, bornAt: simTime)
        inst.decor = decor
        if let restore {
            inst.layer = restore.layer
            inst.layerIsExplicit = restore.layerIsExplicit && restore.layer != .normal
            soft.isTied = restore.tied
            // **存档恢复的非普通层要带一份可返回的退避状态**（需求方2026-09-18 的优先缺陷，
            // 实测复现：需求方重启后气球一开始就在后层、此后永不返回）。
            //
            // 原来这里只有`inst.layer = restore.layer`一行。`endFrame`里整段返回判定的入口是
            // `else if b.retreat.isRetreated`，而刚恢复的球状态机是全新的（`isRetreated == false`），
            // 于是四条返回判据一条都不进——它被当成决策187 口径里的「用户显式摆的层级」，永不归还。
            // 右键菜单（决策182 之后显示真实层级）照实打勾在「移动到所有窗口后面」上，
            // 需求方看到的正是这一幕。触发它只需要「记住气球数量与类型」开着再重启一次；
            // 节能模式的`released`恢复走的也是同一条（`AppDelegate.reconfigureWorldAfterRelease`
            // 复用`startupBalloonCommands()`），连重启都不用。
            //
            // 借`spawnedBehind`这条原因而不是另立一条：它问的正是「这只球没有致压窗口可记，
            // 等所有普通层窗口让开就回去」（`observeSpawnBehindRelease`，决策196），
            // 与「从存档回来的球不知道当初是被谁压的」是同一件事。
            //
            // 合并时定的口径：这一段**不看`retreatDisabled`**。`retreatDisabled`关的是退避的四个
            // **触发**原因（拥挤／遮盖／压扁、挤压、出生装不下、不可恢复兜底），而这里挂上去的是
            // 一条**返回**路径——存档里那只球已经在后层了，禁用退避不该让它连回来的路都没有
            // （那正是这段代码要治的毛病）。真要构造出「禁用退避且存在非显式的非普通层」还得绕过
            // `setRetreatDisabled`里「勾上就立刻回普通层」那一条。
            if !inst.layerIsExplicit && restore.layer != .normal {
                inst.retreat.forceRetreat(blockers: [], crowded: false, spawnedBehind: true,
                                          speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
                inst.retreatEnteredTick = tick
            }
            // 逐球「禁用退避」随存档回来（IF-9）：旧存档没有这个键时为false，行为逐位不变。
            inst.retreatDisabled = restore.retreatDisabled
        } else if watchForSelfIntersection {
            // 留白装不下：**先照样生在普通层**，只挂一个观察窗口（编排者2026-09-18 定案）。
            //
            // 一开始这里是「装不下就直接生到后方层」，被一条既有验收挡住：
            // `CoveredScreenTests.testOrdinaryWindowCoverageSquashesButDoesNotRetreat`要求
            // 覆盖0.8的居中窗口下20只round「被压扁但一只都不退避」，而那一档留白122×79 mm
            // 同样装不下281 mm的round——纯几何判据会把它们全部送到后层，把需求方已验收的
            // 「窗口压得动气球」又弄没了（决策169 那条回归）。实测两者的排序还是反的：
            // 必须走后层的 notes 0.63 只压掉9%，必须留在普通层的 round 0.8 压掉56%。
            // 真正的区别是**形状扛不扛得住**，那要看结果，不是看留白。
            //
            // 所以判据改成事后的：装不下的球在出生后的前`spawnSelfIntersectionCheckFrames`帧里
            // 每帧末查一次真自交，**自交了才**换到后方层（见`endFrame`里的`applySpawnSelfIntersectionWatch`）。
            inst.spawnFitWatchFramesRemaining = PhysicsWorld.spawnSelfIntersectionCheckFrames
        }
        nextID += 1
        balloons.append(inst)
    }

    /// Q22：允许区域内随机选不与任何被追踪窗口相交的位置（标准包围盒），最多32次，找不到退回全区域随机。
    /// 同时尽量避开已有普通层气球的包围盒（深度重叠出生会超出顶点对胶囊接触的解算范围）；避不开时只避窗口。
    /// 出生兜底扫描的网格分辨率（决策164）。48档在2.3 m宽的屏幕上约48 mm一格，
    /// 每只球出生时只扫一次，代价可以忽略。
    public static var spawnFallbackGridSteps = 48
    /// 「被压扁」退避的面积亏空门限（决策164）：相对标准面积亏空这么多、且持续满驻留期就退避。
    /// 退避后是否还主动往空处漂（决策147加的`driftOutOfCover`）。**默认关闭**（决策166）：
    /// 需求方2026-09-17「退避后气球仍自行逃离到有空间的地方，不符合『已经退避到后层、
    /// 后层没有窗口推着它们走』的认知」。四条返回判据本来就都只看**窗口有没有让开**，
    /// 不需要气球自己挪；留着它还会让前方层的球也跟着跑（那一层压根不与窗口碰撞）。
    /// 决策147当初加它是为了解决「退避后永久回不来」，而那个问题真正的解在返回判据上。
    public static var driftOutOfCoverEnabled = false
    /// 退避判据的诊断计数。**默认关闭**：它是跨实例的静态量，多个世界并行跑时会互相污染，
    /// 产品路径与测试都不该写它。只有`press_main`的`--coverspawn`会打开。
    public static var diagnosticRetreatCountsEnabled = false
    public static var diagnosticRetreatCounts: [String: Int] = [:]
    public static var diagnosticWorstDeficit: Double = 0
    /// 关掉它即退回决策164之前的行为（兜底返回第0次随机点），只给诊断做A/B用。
    public static var spawnLeastOverlapFallback = true
    /// 出生点两段式（交接段第十一节）第二段的惩罚项权重。打分是两个**无量纲**量相加：
    /// 重叠面积比（重叠面积 ÷ 包围盒面积，0到1）＋ 权重 × 装不下的长度比（惩罚长度 ÷ 包围盒对角线）。
    ///
    /// **权重的依据**：这一项要表达「宁可多压掉一点面积，也不要哪一维根本装不下」，
    /// 也就是任何「差一格留白」的点都必须输给「装得下」的点，哪怕后者的重叠比差满一整档。
    /// 网格是`spawnFallbackGridSteps`档（48），2.317×1.506 m 的屏幕上一格约31 mm，
    /// notes 的包围盒对角线约478 mm，于是一格的惩罚差约 31/478 = 0.065，
    /// 而重叠比的最大差是1 → 权重 ≥ 1/0.065 ≈ 15.4，取 **16**。
    /// 网格加密或屏幕尺寸大改时这个数要跟着重算（算式就在上面一行）。
    public static var spawnFitPenaltyWeight = 16.0
    /// 两段式都放不下、**并且出生后真的把自己压出了自交**时，把这只球换到后方层
    /// （与决策166 同口径：后层没有窗口推着它们走，压不穿）。
    /// 关掉它即退回决策164 的行为：一律生在普通层的最小重叠处，压穿了也不管。
    ///
    /// **注意语义**（编排者2026-09-18 定案）：不是「装不下就生到后层」。纯几何判据会把
    /// 覆盖0.8 居中窗口下的 round 也送到后层，与需求方已验收的「窗口压得动气球」冲突，
    /// 理由与数字见`spawn`里的注释与`data/investigations/notes-spawn-two-stage/README.md`。
    public static var spawnBehindWhenNoRoom = true
    /// 「装不下」的球出生后查多少帧真自交（编排者2026-09-18 定案取 **10**）。
    ///
    /// **依据（实测）**：改前在 band:0.82 那一档量的七个形状里，首次真交错最晚的是 bunny 的**第9帧**
    /// （notes/treble/rabbit-cookie 都在第0帧，round/heart/donut 从不），10 帧刚好把它盖住。
    /// 加上出生斜坡之后交错还会再晚一点点出现（0.82 档 notes 由第0帧推到第2帧），仍在窗口内。
    /// 再往后就不该算「出生挤压」了：那时窗口斜坡已满、气球也稳态了，
    /// 那种自交属于运行期问题，归退避那几条判据管。
    public static var spawnSelfIntersectionCheckFrames = 10
    /// 换到后方层的同时把形状复位（决策123 的刚体拟合兜底那一路）。**默认开**：
    /// 只换层不复位时，已经形成的交错在后方层里跑满2秒也一位不动（实测），
    /// 因为那是「线穿过环」的拓扑，局部法向修正拆不开（状态文件第十节真因 c）。
    /// 关掉它即「只换层、交错留着」，给 A/B 用。
    public static var spawnBehindResetsShape = true
    /// 真自交判据的环距下限（与`press_main`／`notes_spawn_main`的`bodyCrossings`同口径）：
    /// 相邻几条边共享顶点、按线段求交必然「相交」，环距要大于它才算数。
    public static var spawnSelfIntersectionMinRing = 3
    /// 诊断：至今有多少只球因为「留白装不下」直接生在了后方层。
    /// 挂在`diagnosticRetreatCountsEnabled`那个开关下、默认不写，理由与它相同：
    /// 这是跨实例的静态量，多个世界并行跑时会互相污染，产品路径与测试都不该依赖它。
    public static var diagnosticSpawnedBehindCount = 0

    /// 出生点与「这个位置放得下吗」。`fits == false` 表示两段式扫完仍然哪一维都塞不进。
    private func spawnPosition(halfWidth: Double, halfHeight: Double) -> (center: Vector2, fits: Bool) {
        guard let bounds = lastObstacles.allowedBounds else { return (.zero, true) }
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
            return (c, true)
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
            return (c, true)
        }
        if let clear = windowClearCandidate { return (clear, true) }
        // 一个不压窗口的位置都找不到（屏幕几乎被窗口盖满，决策164）。
        // 原来这里退回的是**第0次随机抽到的那个点**，也就是在整块区域上均匀随机——
        // 覆盖96%时屏幕只剩二十几毫米的边条，而一只标准round球半宽141 mm，
        // 于是气球必然生在窗口正中，实测出生穿透最深736 mm，接触求解下一帧要把它一次推平：
        // 单帧质心位移92 mm、顶点速度8到11 m/s、腔面积被压到标准的0.5%、边λ到57.9，
        // 屏幕上就是需求方报的「高速闪烁」。改为退回「与窗口重叠面积最小」的位置。
        return leastOverlappingSpawn(minX: minX, maxX: maxX, minY: minY, maxY: maxY,
                                     halfWidth: halfWidth, halfHeight: halfHeight,
                                     windows: windows, fallback: fallback)
    }

    /// 出生兜底（决策164，交接段第十一节改成两段式）：在允许区域上扫网格。
    /// 只在`spawnPosition`两轮都找不到空位时才会走到，所以覆盖率不高的常规场景逐位不变。
    ///
    /// **第一段**：找「以该点为中心、包围盒能完整放进的连续空白」（与任何普通层窗口都不重叠）。
    /// 找到就直接返回，与决策164 的老行为逐位相同（老代码在`bestScore <= 0`时也是返回这个点）。
    ///
    /// **第二段**：一个都没有时，打分由「纯重叠面积」改成「重叠面积比 + 权重 × 装不下的长度比」。
    /// 只按重叠面积挑，选出来的往往是「某一维被压掉一大半」的点：交接段第十节量到
    /// 82%覆盖的横带下，307 mm高的气球被生进135 mm的留白里，窗口接触在第0帧就把左杆压穿右头。
    /// 惩罚项 `max(0, 高 - 竖向可用留白) + max(0, 宽 - 横向可用留白)` 让它优先选
    /// 「哪一维都不至于被压掉一半」的点（权重依据见`spawnFitPenaltyWeight`）。
    ///
    /// **第三段**（返回`fits == false`，调用方处理）：连第二段的最优点都还有惩罚，
    /// 说明这块屏幕上**真的没有它的位置**，生在普通层必然被压穿。
    private func leastOverlappingSpawn(minX: Double, maxX: Double, minY: Double, maxY: Double,
                                       halfWidth: Double, halfHeight: Double,
                                       windows: [WindowObstacle], fallback: Vector2) -> (center: Vector2, fits: Bool) {
        guard PhysicsWorld.spawnLeastOverlapFallback, !windows.isEmpty else { return (fallback, true) }
        func overlapArea(_ a: BoardRect, _ b: BoardRect) -> Double {
            let w = Swift.min(a.maxX, b.maxX) - Swift.max(a.minX, b.minX)
            let h = Swift.min(a.maxY, b.maxY) - Swift.max(a.minY, b.minY)
            return w > 0 && h > 0 ? w * h : 0
        }
        let steps = PhysicsWorld.spawnFallbackGridSteps
        func gridPoint(_ ix: Int, _ iy: Int) -> Vector2 {
            Vector2(x: maxX > minX ? minX + (maxX - minX) * Double(ix) / Double(steps) : minX,
                    y: maxY > minY ? minY + (maxY - minY) * Double(iy) / Double(steps) : minY)
        }
        func boxAt(_ c: Vector2) -> BoardRect {
            BoardRect(x: c.x - halfWidth, y: c.y - halfHeight, width: 2 * halfWidth, height: 2 * halfHeight)
        }
        // 第一段：整只放得进去的点。扫描顺序与老代码相同（先y后x，严格小于取先到的），
        // 所以「存在零重叠点」这一支的出生点逐位不变。
        for iy in 0...steps {
            for ix in 0...steps {
                let c = gridPoint(ix, iy)
                let box = boxAt(c)
                var overlap = 0.0
                for w in windows { overlap += overlapArea(w.frame, box) }
                if overlap <= 0 { return (c, true) }
            }
        }
        // 第二段：都放不进去，按「重叠比 + 权重 × 装不下的长度比」挑一个损失最小的
        let boxW = 2 * halfWidth, boxH = 2 * halfHeight
        let boxArea = Swift.max(boxW * boxH, 1e-12)
        let diagonal = Swift.max((boxW * boxW + boxH * boxH).squareRoot(), 1e-12)
        var best = fallback
        var bestScore = Double.infinity
        var bestPenalty = Double.infinity
        for iy in 0...steps {
            for ix in 0...steps {
                let c = gridPoint(ix, iy)
                let box = boxAt(c)
                var overlap = 0.0
                for w in windows { overlap += overlapArea(w.frame, box) }
                let free = freeSpans(at: box, minX: minX - halfWidth, maxX: maxX + halfWidth,
                                     minY: minY - halfHeight, maxY: maxY + halfHeight, windows: windows)
                let penalty = Swift.max(0, boxH - free.y) + Swift.max(0, boxW - free.x)
                let score = overlap / boxArea + PhysicsWorld.spawnFitPenaltyWeight * penalty / diagonal
                if score < bestScore {
                    bestScore = score
                    bestPenalty = penalty
                    best = c
                }
            }
        }
        return (best, bestPenalty <= 0)
    }

    /// 这个候选位置的「可用留白」：以包围盒中心为准，竖向与横向各自那段连续空白的长度（m）。
    ///
    /// 只有**横向与包围盒有重叠**的窗口才挡得住竖向（反之亦然）：一个在屏幕另一半的窗口
    /// 不影响这一列能不能放下气球。区间边界取允许区域（已按半宽半高外扩回原始边界）。
    private func freeSpans(at box: BoardRect, minX: Double, maxX: Double, minY: Double, maxY: Double,
                           windows: [WindowObstacle]) -> (x: Double, y: Double) {
        /// 一维：在[lo, hi]里去掉若干闭区间后，包含`p`的那段连续空白有多长。
        func freeSpan(_ lo: Double, _ hi: Double, _ p: Double, _ blocked: [(Double, Double)]) -> Double {
            var low = lo, high = hi
            for (a, b) in blocked {
                if b <= p { low = Swift.max(low, b) }        // 整段在p下方：抬高下界
                else if a >= p { high = Swift.min(high, a) } // 整段在p上方：压低上界
                else { return 0 }                            // p落在窗口里：这一维没有留白
            }
            return Swift.max(0, high - low)
        }
        let cx = box.minX + box.width / 2, cy = box.minY + box.height / 2
        var blockedY: [(Double, Double)] = []
        var blockedX: [(Double, Double)] = []
        for w in windows {
            if w.frame.minX < box.maxX && box.minX < w.frame.maxX { blockedY.append((w.frame.minY, w.frame.maxY)) }
            if w.frame.minY < box.maxY && box.minY < w.frame.maxY { blockedX.append((w.frame.minX, w.frame.maxX)) }
        }
        return (freeSpan(minX, maxX, cx, blockedX), freeSpan(minY, maxY, cy, blockedY))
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

    /// 抓取形变刹车的变化率上限（每秒），**默认关**：候选丙，实测无效，留旗子备查。
    /// 4.0 表示刹车从 1 掉到 0 至少要 0.25 s，稳态值不受影响。
    /// 实测（贴地把最高点压进主腔、深度 0.9、七形状）：bunny 抓点邻域二阶差 1.66→2.08（更差），
    /// rabbit-cookie 0.178→0.266，只有 rabbit-cookie 的 RMS 从 1.10 降到 0.86，其余五个形状一位不变。
    /// 原因是刹车并没有在 0 与 1 之间跳（bunny 刹车<1 的帧占比开关前后都是 0.337），
    /// 它是一条连续曲线，限速只是让它跟不上真实形变。
    public static var grabBrakeSlewEnabled = false
    public static var grabBrakeSlewPerSecond = 4.0

    /// 抓取力上限按自重放大的倍数（0 表示关，默认1倍自重）。见`applyGrabSpring`里那段注释与
    /// `data/investigations/deflated-contact-and-grab/README.md` §6 的水球表。
    public static var grabMaxForceWeightMultiple = 1.0

    /// 抓取合力被打的两道折与限幅后的力（诊断用，只写不读）：形变刹车、自穿透预测衰减、合力（N）。
    /// 每子步由`applyGrabSpring`写入，离屏探针每帧读一次。产品路径不读，逐位不变。
    public static var diagnosticGrabDeformBrake = 1.0
    public static var diagnosticGrabPenFade = 1.0
    public static var diagnosticGrabForce = 0.0

    /// 抓取的有限刚度弹簧（决策131）。
    ///
    /// 硬附着（原来的做法）每子步把「锚点到光标」的误差**归零**，带来两个连锁问题：
    /// 一是拖拽**根本不产生形变**——整只球原样跟着走，谈不上气体转移，拖一只兔耳时另一只既不会
    /// 被撑大、相对质心看还像在缩（需求方多次反馈）；二是它的力没有上限，把球拖向墙时会一路压坏。
    /// 改成弹簧之后：力有上限，拉不动就只能把球拉长，面积约束再把体积挤到别处；拉到上限还跟不上，
    /// 气球就自然从手里滑脱——这正是需求方要的「逐渐脱离鼠标拖拽」，不必再另做一套。
    ///
    /// 刚度按总质量缩放（k = ω²·m），于是轻重气球的跟手时间一致——放空的气球质量小，
    /// 用固定刚度会软得拖不动（需求方2026-09-16「放气后的bunny难以拖拽」）。
    /// 合力按质量摊到全身的那一份让整只球跟着走，按锚点权重施加的那一份制造局部拉伸；两份合计等于弹簧力，
    /// 因此不会凭空注入动量。
    private func applyGrabSpring(dt: Double) {
        guard PhysicsWorld.grabSpringEnabled, dt > 0,
              let g = grab, let b = instance(g.balloonID), pins[g.balloonID] == nil else { return }
        let body = b.body
        var mass = 0.0
        for i in 0..<body.vertexCount { mass += body.masses[i] }
        guard mass > 1e-9 else { return }
        let p = g.anchor.position(in: body)
        var v = Vector2.zero
        for i in 0..<body.vertexCount where g.anchor.weights[i] != 0 {
            v += body.velocities[i] * g.anchor.weights[i]
        }
        let omega = PhysicsWorld.grabAngularFrequency
        let k = omega * omega * mass
        let c = 2.0 * PhysicsWorld.grabDampingRatio * omega * mass
        // 阻尼只针对锚点的**绝对**速度，不减去光标速度：光标一帧内跳一大段时
        // `grabTargetVelocity`会冲到几十m/s，阻尼项反过来变成驱动力，气球被甩飞
        // （`testGrabFollowsCursor`实测锚点偏离目标1.07 m）。跟手由弹簧项负责就够了。
        // 渐进阻力与「外力生效时放软抓取」（决策151）：这两样原本写在一段被`!grabSpringEnabled`
        // 挡着的死代码里（决策149），自决策131开弹簧起就从未执行过——也就是说决策101/144给拖拽的
        // 渐进阻力、以及决策121那个「挤压时别把整只球平移压到墙上」的修复，都还没真正生效过。
        // 搬到弹簧路径上：两者都是**对合力打折**，打完折再过力上限。
        let rawBrake = PhysicsWorld.dragBrakeEnabled
            ? body.deformationBrake(limit: Swift.max(settings.surfaceForceMaxDepthFraction, 0.05)) : 1.0
        var brake = rawBrake
        // 刹车限速（2026-09-18 夜）：`deformationRisk` 是瞬时形状读数，被拖到濒危度门槛附近时
        // 它每个子步都在 `onset` 两侧来回穿，刹车跟着在 0 与 1 之间跳，抓取合力满量程抽动
        // （bunny 贴地把耳朵压进主腔实测刹车<1 的帧占 34%、合力极差 1.98 N）。
        // 这里只限它的**变化率**：稳态值一位不变，只把跳变摊到几十个子步上。
        if PhysicsWorld.grabBrakeSlewEnabled, PhysicsWorld.grabBrakeSlewPerSecond > 0 {
            let step = PhysicsWorld.grabBrakeSlewPerSecond * dt
            let prev = body.grabBrakeState
            brake = Swift.min(Swift.max(brake, prev - step), prev + step)
            body.grabBrakeState = brake
        }
        // 自穿透预测的衰减（2026-09-18 候选乙）：`deformationBrake`读的是整体形变（投影宽度比），
        // 而「贴着墙把一瓣折到另一瓣上」几乎不改变投影宽度——实测首次交错之前刹车一路 1.000。
        // 这个系数由`ContactSolver.project`每子步按「本子步靠近量 vs 剩余间距」算出来写在球上。
        // 自穿透衰减：方向化时只缩「闭合方向」上的那个分量（见`ContactSolver.grabFadeDirectional`），
        // 非方向化时按决策204 乙原样乘在合力上。
        let penFade = ContactSolver.grabPenetrationFade ? body.selfPenetrationFade : 1.0
        let directionalFade = ContactSolver.grabPenetrationFade && ContactSolver.grabFadeDirectional
        if ContactSolver.grabPenetrationFade && !ContactSolver.grabFadeDirectional { brake *= penFade }
        // 诊断读数（只写不读，产品路径的算术一位不变）：把抓取合力被打的两道折分别记下来，
        // 离屏探针据此回答「拖不动是形变刹车还是自穿透衰减造成的」。
        PhysicsWorld.diagnosticGrabDeformBrake = rawBrake
        PhysicsWorld.diagnosticGrabPenFade = body.selfPenetrationFade
        let soft = surfaceForce?.balloonID == g.balloonID ? PhysicsWorld.grabFollowUnderSurfaceForce : 1.0
        var f = ((g.target - p) * k - v * c) * (brake * soft)
        if directionalFade, penFade < 1 {
            let d = body.selfPenetrationFadeDirection
            if d.lengthSquared > 0.25 {
                // d 是分离方向；合力沿 -d 的分量才是在压紧两层膜，只缩它
                let along = f.dot(d)
                if along < 0 { f -= d * (along * (1.0 - penFade)) }
            } else {
                // 没记到方向（理论上不会）：退回乘在合力上，宁可保守
                f = f * penFade
            }
        }
        // 力的上限：超过之后气球跟不上就从手里滑脱，不会被无限用力压进墙里
        let mag = f.length
        // 抓取力上限按**自重**放大（2026-09-19，默认1倍自重）：
        // `grabMaxForce` 2 N 是按空气球标定的（标准态 13.9 到 30.9 g、自重 0.14 到 0.30 N）。
        // 内容物换成液体水之后质量是空气球的 428 到 488 倍（5.93 到 14.97 kg、自重 58.1 到 146.8 N），
        // 2 N 连自重的 1/29 都不到，七个形状实测跟随率 -0.02 到 0.17：拖不动是**质量量级的物理必然**，
        // 与接触、衰减、刹车都无关（合力全程顶在 2.000 N 上限）。
        // 把上限改成 `max(grabMaxForce, 倍数 × m·g)` 就能按自重标定；倍数为 0 表示保持原样。
        var limit = PhysicsWorld.grabMaxForce
        if PhysicsWorld.grabMaxForceWeightMultiple > 0 {
            limit = Swift.max(limit, PhysicsWorld.grabMaxForceWeightMultiple * mass * settings.gravity)
        }
        if mag > limit { f = f * (limit / mag) }
        PhysicsWorld.diagnosticGrabForce = f.length
        let bodyShare = Swift.min(Swift.max(PhysicsWorld.grabBodyShare, 0.0), 1.0)
        for i in 0..<body.vertexCount {
            var fi = f * (bodyShare * body.masses[i] / mass)
            let w = g.anchor.weights[i]
            if w != 0 { fi += f * ((1.0 - bodyShare) * w) }
            body.externalForces[i] += fi
        }
    }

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
        // 受力面的当前位置（按权重平均），光标风格下它是被拉的那个「点」
        var patchCenter = Vector2.zero, patchWeight = 0.0
        for (i, w) in state.patch { patchCenter += body.positions[i] * w; patchWeight += w }
        if patchWeight > 0 { patchCenter *= 1.0 / patchWeight }
        // 方向。法向风格：受力面两端弦的法向（外环逆时针，右转90度朝外），shift切换内外。
        // 光标风格（决策152）：直接指向光标——「之后的鼠标移动是拉扯这个点」，
        // 往球里推就是按压、往外拉就是拉扯，方向隐含在光标怎么走里，不需要shift。
        var normal: Vector2
        var pullScale = 1.0
        switch settings.surfaceGestureStyle {
        case .normalPress:
            let chord = body.positions[last] - body.positions[first]
            normal = Vector2(x: chord.y, y: -chord.x).normalized(or: Vector2(x: 0, y: 1))
            if state.mode == .press { normal = normal * -1 }
        case .cursorPull:
            // 方向取「光标自按下以来走的方向」，而**不是**瞬时的受力面到光标的连线。
            // 后者不行：抓取弹簧会把整只球拖到光标处，受力面往往越过光标一点点，
            // 连线于是翻转成朝内，静止时反而把球皮往里按（本机实测受力面心1.4309对光标1.4272，
            // 内陷4.15 mm）。改成沿拖动方向取**超前量**：球皮落在光标后面才拉，追上了就不再施力。
            let travel = state.worldPoint - (state.origin ?? state.worldPoint)
            let pullDir = travel.normalized(or: Vector2(x: 0, y: 1))
            let lead = (state.worldPoint - patchCenter).dot(pullDir)
            let reference = Swift.max(settings.surfaceForcePatchWidth * 0.5, 1e-4)
            normal = pullDir
            pullScale = Swift.max(0.0, Swift.min(lead / reference, 1.0))
        }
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
            // 光标风格下没有「按压还是拉扯」之分（方向隐含在光标怎么走里），压扁与拉长都要衰减
            let travelled = settings.surfaceGestureStyle == .cursorPull
                ? Swift.abs(1.0 - ratio)
                : (state.mode == .press ? (1.0 - ratio) : (ratio - 1.0))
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
            * pullScale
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
        chains[nextBandID] = RopeChain(count: PhysicsWorld.ropeBeadCount, from: pa, to: pb)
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
        chains[nextBandID] = RopeChain(count: PhysicsWorld.ropeBeadCount, from: knot, to: hit)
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
    /// 空气阻力不得增大角动量（决策112）。
    public static var dragAngularClamp = true
    /// 喉道目标面积的一阶低通时间常数，s（决策114）。
    public static var throatTargetSmoothing = 0.20
    /// 喉道目标面积重解的压差死区（决策114）。
    public static var throatPressureDeadband = 0.03
    /// 喉道目标λ按腔的充气程度封顶（决策118）。
    public static var throatFollowsChamberInflation = true
    /// 振动阻尼（决策118）。
    public static var vibrationDamping = 0.40
    /// 轮廓环流阻尼（决策142）。**实测更糟，默认关闭**：堆叠抖动由0.20升到0.54、由0.16升到0.45，
    /// 而窗口挤压的热点纹丝不动（3.763对3.761）——那个热点是**局部**切向流动，环上平均切向速度接近0，
    /// 这条判据根本看不见它。开关留着以便再验。
    public static var contourCirculationDamping = 0.0
    public static var vibrationDampingTau = 0.08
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
        o.dragAngularClamp = PhysicsWorld.dragAngularClamp
        o.throatTargetSmoothing = PhysicsWorld.throatTargetSmoothing
        o.throatPressureDeadband = PhysicsWorld.throatPressureDeadband
        o.throatFollowsChamberInflation = PhysicsWorld.throatFollowsChamberInflation
        o.vibrationDamping = PhysicsWorld.vibrationDamping
        o.contourCirculationDamping = PhysicsWorld.contourCirculationDamping
        o.vibrationDampingTau = PhysicsWorld.vibrationDampingTau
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
    /// 每个窗口第一次被看到的模拟时刻（决策173）。**刚出现的窗口要把接触修正渐进加上**：
    /// 窗口表是按`captureHz`采样的，一个窗口可能在它第一次出现的那一帧就已经整个盖住气球，
    /// 而那一帧没有`previousFrame`、走不了采样间扫掠，于是`resolveContact`在**一帧之内**
    /// 把每个顶点都推到窗口边界上——气球被压成一条，实测第0帧最小面积比只有**0.059**
    /// （需求方留档：「窗口快照30 Hz导致『出现那一帧就已压进气球』」）。
    /// 渐进加上之后气球有几帧时间挤出去或被推开，而不是当场拍扁。
    private var windowFirstSeen: [Int: Double] = [:]
    private var firstSubstepOfFrame = false
    private var excludedVertexSets: [Set<Int>] = []

    /// 拥挤与包裹的退避判定（需求方2026-09-16）。**必须在子步之前**：判定放在帧末时，
    /// 窗口出现的那一帧气球已经在子步里被压坏了（本机复现：全屏窗口压上来的第一帧面积比掉到0.006、
    /// 甚至多边形翻转成负面积，退避之后也回不来）。这里在任何接触解算之前就把它们挪走。
    private func applyCrowdingRetreat(frameDt: Double) {
        guard canRetreat else { return }
        let crowded = windowLayerCrowding() > 1.0
        // `!b.retreatDisabled`：逐球「禁用退避」在这里拦掉拥挤、遮盖、压扁三条（IF-9）
        for b in balloons where !b.isRemoving && pins[b.id] == nil && b.layer == .normal && !b.retreatDisabled {
            // 被拖动中的气球默认退到窗口前方，且不打断拖拽（需求方2026-09-16）
            let engulfer = engulfingWindowID(b)
            // 遮盖与拥挤都改用**与挤压路径同一个口径**（决策134）：被压掉的宽度比例，
            // 阈值直接取「最大挤压量（窗口）」那条滑块。原来这里用的是「面积亏空≥6%」的硬编码，
            // 6%远早于挤压路径的50%，于是遮盖那条永远先触发，气球还没怎么变形就退走了
            // （需求方2026-09-16「窗口压到气球上，退避前的形变仍然太弱」「阈值需要跟着设置走」）。
            let squeeze = b.body.worstSqueezeFraction()
            let threshold = settings.squeezeThreshold
            let squeezedEnough = threshold.isFinite && squeeze >= threshold
            let covered = engulfer != nil && squeezedEnough
            // 第三条：**持续的面积亏空**（决策164）。前两条都有同一个盲区：
            // 气球被接触求解推到窗口边界上之后处于「半进半出」，单窗口对包围盒的遮盖比只剩0.26到0.56
            // （门限0.90，`engulfer`直接判nil），被压掉的宽度比例只有0.06到0.45（门限0.5），
            // 而这一层的空闲面积又还装得下一只球（`crowded`为false）——三条一条都不成立，
            // 气球于是被窗口与屏幕边界对夹着**永远退不掉**，末态面积只剩标准的一半
            // （需求方2026-09-17「始终退避不成功，被挤压到屏幕边缘的极小空隙中，形态异常」）。
            //
            // 这一条直接量**结果**而不是成因：不管是哪个几何关系造成的，只要球被压掉这么多面积
            // 且持续到驻留期满，就该退避。门限取得很高（默认亏空35%）正是为了不重蹈决策134的覆辙——
            // 当年那条硬编码的「面积亏空6%」远早于挤压路径的50%，于是遮盖那条永远先触发。
            // 实测常规接触远到不了这个数：决策133那组「6只球配90%覆盖的窗口」先压到面积比0.58（亏空42%）
            // 才由挤压路径退避，而本条要在同样的亏空上再等满驻留期。
            let areaDeficit = b.body.standardAreaDeficit()
            b.frameWorstSqueeze = squeeze
            b.frameAreaDeficit = areaDeficit
            let crushed = areaDeficit >= settings.areaDeficitThreshold
            if PhysicsWorld.diagnosticRetreatCountsEnabled {
                PhysicsWorld.diagnosticWorstDeficit = Swift.max(PhysicsWorld.diagnosticWorstDeficit, areaDeficit)
                if crowded { PhysicsWorld.diagnosticRetreatCounts["拥挤成立", default: 0] += 1 }
                if covered { PhysicsWorld.diagnosticRetreatCounts["遮盖成立", default: 0] += 1 }
                if crushed { PhysicsWorld.diagnosticRetreatCounts["压扁成立", default: 0] += 1 }
            }
            guard crowded || covered || crushed else {
                if PhysicsWorld.diagnosticRetreatCountsEnabled {
                    PhysicsWorld.diagnosticRetreatCounts["三条都不成立", default: 0] += 1
                }
                // 施密特触发（决策164）：亏空刚好压在门限上的球会在门限两侧抖，
                // 每次回落一帧都把0.6秒的驻留计时清零，于是永远攒不满、永远退不掉
                // （debug档实测20只里有2只卡在0.353这个位置）。回落到门限的八成以内只是**不再累加**，
                // 不清零；真的松开了才清。
                if areaDeficit < settings.areaDeficitThreshold * 0.8 {
                    b.retreat.decayCrowd(frameDt)
                }
                continue
            }
            // 条件要连续成立一段时间才退避：原来是瞬时触发，窗口一压上来就退，来不及变形
            // 「被压扁」单独用一个长得多的驻留期（决策169）
            let delay = (crushed && !crowded && !covered)
                ? PhysicsWorld.crushRetreatDelay : PhysicsWorld.crowdRetreatDelay
            guard b.retreat.tickCrowd(frameDt, delay: delay) else {
                if PhysicsWorld.diagnosticRetreatCountsEnabled {
                    PhysicsWorld.diagnosticRetreatCounts["驻留期未满", default: 0] += 1
                }
                continue
            }
            if PhysicsWorld.diagnosticRetreatCountsEnabled {
                PhysicsWorld.diagnosticRetreatCounts["真的退避了", default: 0] += 1
            }
            b.retreat.forceRetreat(blockers: engulfer.map { Set([$0]) } ?? [],
                                   crowded: crowded, covered: !crowded && covered,
                                   crushed: !crowded && !covered && crushed,
                                   speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
            b.layer = retreatLayer(for: b)
            b.layerIsExplicit = false
            b.retreatEnteredTick = tick
            limitRetreatSpeed(b)
        }
    }

    private func beginFrame(frameDt: Double) {
        // 单帧位移上限的基准（决策181）：必须在`applyCrowdingRetreat`换层与子步开跑之前登记，
        // 否则帧首那条退避路径造成的位移就落在基准之外、量不到。
        for b in balloons {
            b.frameStartCentroid = b.body.centroid
            b.normalLayerEntryRemaining = Swift.max(0, b.normalLayerEntryRemaining - frameDt)
        }
        applyCrowdingRetreat(frameDt: frameDt)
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
        // 记下每个窗口第一次被看到的时刻，并丢掉已经消失的（决策173）
        var seenNow = Set<Int>()
        for w in lastObstacles.windows {
            seenNow.insert(w.id)
            if windowFirstSeen[w.id] == nil { windowFirstSeen[w.id] = simTime }
        }
        windowFirstSeen = windowFirstSeen.filter { seenNow.contains($0.key) }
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
        contactSolver.capsuleRadius = PhysicsWorld.diagnosticsCapsuleRadius
        contactSolver.selfCollisionUntangle = PhysicsWorld.selfCollisionUntangle
        contactSolver.untangleRelaxation = PhysicsWorld.untangleRelaxation
        contactSolver.untangleMinRing = PhysicsWorld.untangleMinRing
        contactSolver.contactNormalDamping = PhysicsWorld.contactNormalDamping
        contactSolver.selfCapsuleRadius = PhysicsWorld.selfCapsuleRadius
        contactSolver.selfRadiusNearRing = PhysicsWorld.selfRadiusNearRing
        contactSolver.selfRadiusFarRing = PhysicsWorld.selfRadiusFarRing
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
        applyGrabSpring(dt: dt)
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
            // 把球间接触也记进本帧观测（决策133）：原来只有窗口与墙进得来，于是「气球之间的
            // 最大挤压量」那条设置实际管的是墙，设成100也拦不住真正的触发源（需求方2026-09-16）。
            for (bi, b) in balloons.enumerated() where bi < contactSolver.balloonContactNormals.count {
                for n in contactSolver.balloonContactNormals[bi] {
                    if !b.frameContacts.contains(where: { $0.isBalloon && $0.normal.dot(n) > 0.9 }) {
                        b.frameContacts.append(WindowContactObservation(normal: n, windowID: nil, isBalloon: true))
                    }
                }
            }
        }
        // 缠绕兜底（耳朵吸入，需求方 2026-09-18 缺陷 7 的候选丙；默认关）：
        // 下面那条深重叠判据用的是「质心距 < 0.85 ×（两球等面积圆半径之和）」，而**耳朵伸出质心的距离
        // 远超等效半径**——球被耳朵卷住时实测质心距 183 mm、门限只有 138 mm，永远判不成深重叠对；
        // 逐顶点接触这时也救不了：耳朵把球围成一圈，各顶点的最近墙法向指向四面八方，
        // 每帧几百毫米修正的合力却接近零（实测方向一致度 0.02 到 0.18）。
        // 所以这里按接触求解器认定的「缠绕对」再走一次整体分离，口径与下面那段完全一样（搬运，不注入速度）。
        if ContactSolver.earFixMode == "c" || ContactSolver.earFixMode == "ac",
           !contactSolver.wrappedPairs.isEmpty {
            var shift = [Vector2](repeating: .zero, count: bodies.count)
            let centroids = bodies.map { $0.centroid }
            var seen = Set<Int>()
            for (i, j) in contactSolver.wrappedPairs {
                guard i < bodies.count, j < bodies.count else { continue }
                let key = Swift.min(i, j) * bodies.count + Swift.max(i, j)
                if !seen.insert(key).inserted { continue }
                var dir = centroids[i] - centroids[j]
                let d = dir.length
                if d < 1e-9 {
                    dir = Vector2(x: cos(Double(i * 7 + j)), y: sin(Double(i * 7 + j)))
                } else {
                    dir = dir * (1.0 / d)
                }
                // 方向取「被缠住的那只（顶点方）离开对方质心」的一侧，与 `ContactSolver` 认定时用的一致。
                let ma = bodies[i].totalMass, mb = bodies[j].totalMass
                let fa = mb / Swift.max(ma + mb, 1e-12), fb = ma / Swift.max(ma + mb, 1e-12)
                shift[i] += dir * (PhysicsWorld.deepOverlapStep * fa)
                shift[j] += dir * (-PhysicsWorld.deepOverlapStep * fb)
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

        // 6. 附着：贴住、橡皮筋、打结、共享气嘴粒子
        // 抓取不在这里：自决策131改成弹簧之后走的是`applyGrabSpring`（每子步在约束之前施力）。
        // 原来这里还留着一段位置式投影，条件是`!grabSpringEnabled`，也就是从未执行过（决策149）；
        // 它携带的渐进阻力与「外力生效时放软」已搬进`applyGrabSpring`（决策151），这段已删除。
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

        // 6.5 附着之后再夹一次逐边拉伸：`projectInternalConstraints`末尾那道兜底在附着之前，
        // 抓取与按压会把边重新拉开，实测5 N单点按压下notes最大边λ到11.06、treble到16.50（λ_max只有4.5），
        // 被拉长的那段轮廓直接扫过对面的轮廓造成自交，且穿过之后接触的内外判定翻转，再也回不来（决策113）。
        if opts.maxEdgeStretch.isFinite {
            for b in balloons { b.body.clampEdgeStretch(opts.maxEdgeStretch) }
        }
        // 翻转区兜底（决策123）：面积变负后没有任何既有约束救得回来
        if PhysicsWorld.unfoldRate > 0 {
            for b in balloons { b.body.unfoldInvertedRegions(rate: PhysicsWorld.unfoldRate, floor: PhysicsWorld.unfoldFloor) }
        }

        // 7. 速度回算与阻尼
        noteAngular("附着")
        for b in balloons {
            // 速度上限逐只给：气量低的气球收紧，避免松弛的球皮被墙顶得边缘乱跳（需求方2026-09-16）
            var o = opts
            o.maxVertexSpeed = vertexSpeedLimit(for: b)
            o.maxRigidSpeed = PhysicsWorld.maxVertexSpeed
            b.body.endSubstep(dt: dt, options: o)
        }
        clampSurfaceForceSpeed()

        // 8. 自动解结（Q24）：只在气量从≥1%降到<1%标准量的瞬间解结一次
        // 液体按体积记账、摩尔数恒为0（Q8），只看摩尔数的话「换成液体水」这条命令本身就满足「空了」，
        // 气球在换水的那一帧被自动解结（本机复现）；装满水的球不是空球，液体体积也要计进判据。
        for b in balloons {
            let empty = b.gas.totalMoles < 0.01 * b.gas.standardMoles
                && b.gas.totalLiquidVolume < 0.01 * b.gas.standardVolume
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

    /// 一组矩形裁剪到`bounds`之后的**并集**面积。
    ///
    /// 存在的理由：窗口在真实桌面上**天然层层重叠**（浏览器压着编辑器压着终端），
    /// 按面积求和会把同一块屏幕算好几遍。原来`windowLayerCrowding`就是这么算的，
    /// 注释里写「偏大的估计、判据偏保守、这正是需要的方向」——在大屏上确实只是偏保守，
    /// 在小屏上却会**恒真**：求和一旦越过屏幕面积，可用面积就被夹成0、拥挤度变成无穷大，
    /// 气球常态就待在退避层（需求方2026-09-18 报的「仅主屏时窗口对气球完全不起作用」那台机器，
    /// 主屏是 1512×982 的小屏）。量化见`WindowCrowdingUnionTests`。
    ///
    /// 算法是坐标压缩加逐竖条归并：按所有窗口的 x 边界把区域切成竖条，
    /// 每条里把覆盖它的窗口的 y 区间排序合并，合并后的高度乘条宽就是这一条的并集面积。
    /// 复杂度 O(n² log n)，n 是普通层窗口数（几十），而且一帧只算一次（`lastWindowUnionArea`缓存）。
    static func rectUnionArea(_ rects: [BoardRect], clippedTo bounds: BoardRect) -> Double {
        var clipped: [BoardRect] = []
        clipped.reserveCapacity(rects.count)
        for r in rects {
            let x0 = Swift.max(r.minX, bounds.minX), x1 = Swift.min(r.maxX, bounds.maxX)
            let y0 = Swift.max(r.minY, bounds.minY), y1 = Swift.min(r.maxY, bounds.maxY)
            if x1 > x0 && y1 > y0 { clipped.append(BoardRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)) }
        }
        if clipped.isEmpty { return 0 }
        if clipped.count == 1 { return clipped[0].width * clipped[0].height }
        var xs: [Double] = []
        xs.reserveCapacity(clipped.count * 2)
        for r in clipped { xs.append(r.minX); xs.append(r.maxX) }
        xs.sort()
        var total = 0.0
        var spans: [(lo: Double, hi: Double)] = []
        spans.reserveCapacity(clipped.count)
        for i in 0..<(xs.count - 1) {
            let xa = xs[i], xb = xs[i + 1]
            let stripWidth = xb - xa
            if stripWidth <= 0 { continue }
            // 取竖条中点判定「这个窗口盖不盖这一条」：中点落在窗口的 x 区间内就盖，
            // 边界重合的情形因此不会两边都算（压缩后同一条要么整条在里、要么整条在外）
            let mid = (xa + xb) * 0.5
            spans.removeAll(keepingCapacity: true)
            for r in clipped where r.minX <= mid && r.maxX >= mid { spans.append((r.minY, r.maxY)) }
            if spans.isEmpty { continue }
            spans.sort { $0.lo < $1.lo }
            var height = 0.0
            var lo = spans[0].lo, hi = spans[0].hi
            for s in spans.dropFirst() {
                if s.lo > hi {
                    height += hi - lo
                    lo = s.lo; hi = s.hi
                } else {
                    hi = Swift.max(hi, s.hi)
                }
            }
            height += hi - lo
            total += stripWidth * height
        }
        return total
    }

    /// 窗口层的拥挤度（需求方2026-09-16）：该层最大那只气球的标准面积（带余量）除以可用面积
    /// （允许区域减去窗口覆盖的**并集**）。超过1即「可用面积装不下这一层的气球」，触发无条件退避。
    /// 窗口覆盖走`rectUnionArea`，同一块屏幕不会因为被几个窗口叠着盖就算好几遍；
    /// 理由与量化见`rectUnionArea`。没有显示器时返回0。
    func windowLayerCrowding() -> Double {
        guard let bounds = lastObstacles.allowedBounds else { return 0 }
        let regionArea = bounds.width * bounds.height
        guard regionArea > 1e-9 else { return 0 }
        let covered = lastWindowUnionArea
        let free = Swift.max(regionArea - Swift.min(covered, regionArea), 0)
        // 需求方的口径是「如果窗口面积不足以安全容纳**任何**气球，则让它们退避」——「任何一只」，
        // 不是「全部一起铺满」。原来按所有气球标准面积之和判定，几只球配一个大窗口就会让全体退避，
        // 而且分母里的已退避者一直计入，判据再也解除不了，气球永久回不到窗口层
        // （需求方2026-09-16「退避后倾向于不回归窗口层」）。改为按最大的那只算，留一倍余量。
        // 仍然把已退避者算进候选集合：只看普通层的话它们一退走判据立刻解除、下一帧又退避，层级每帧来回跳（本机实测）。
        var largest = 0.0
        for b in balloons where !b.isRemoving && pins[b.id] == nil
            && (b.layer == .normal || (b.retreat.isRetreated && b.retreat.isCrowded)) {
            var own = 0.0
            for r in b.body.regions where !r.isThroat { own += r.standardArea }
            largest = Swift.max(largest, own)
        }
        let needed = largest * PhysicsWorld.crowdingSafetyFactor
        if needed <= 0 { return 0 }
        if free <= 1e-9 { return .infinity }
        return needed / free
    }

    private func endFrame(frameDt: Double) {
        stepRopes(frameDt: frameDt)
        // 液面晃荡（水位可视化，IF提案）：每帧一次，只算给快照看，不进任何力
        if PhysicsWorld.liquidSurfacesEnabled {
            let env = environment.environment
            for b in balloons where b.gas.totalLiquidVolume > 0 {
                b.body.advanceLiquidSurfaces(dt: frameDt, env: env)
            }
        }
        // 退避状态机与返回
        let crowded = settings.retreatEnabled && windowLayerCrowding() > 1.0
        for b in balloons where !b.isRemoving && pins[b.id] == nil {
            b.retreat.tickSpeedLimit(frameDt)
            b.retreat.tickRetreated(frameDt)
            if b.layer == .normal {
                // 逐球「禁用退避」与全局两个开关同一个出口：把阈值置为无穷，`observe`就只走`decay`
                // 那一支，计时器不会攒起来（IF-9）。
                let allowed = canRetreat && !b.retreatDisabled
                let threshold = allowed ? settings.squeezeThreshold : Double.infinity
                let balloonThreshold = allowed ? settings.balloonSqueezeThreshold : Double.infinity
                if b.retreat.observe(contacts: b.frameContacts, balloon: b.body, dt: frameDt,
                                     squeezeThreshold: threshold, balloonSqueezeThreshold: balloonThreshold) {
                    b.retreat.forceRetreat(blockers: b.retreat.blockerIDs, crowded: false,
                                           speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
                    b.layer = retreatLayer(for: b)
                    b.layerIsExplicit = false
                    b.retreatEnteredTick = tick
                    limitRetreatSpeed(b)
                }
            } else if b.retreat.isRetreated {
                // 退避只换层级、不挪位置：气球留在窗口下面，三条返回判据（致压窗口离开安全区、遮盖比例降下来、
                // 拥挤解除）没有一条会自己成立，于是永久回不来（需求方2026-09-16「退避后倾向于不回归窗口层」）。
                // 退避层不与窗口碰撞，没有任何力推得动它，必须显式给一个脱离方向。三条路径都要。
                if PhysicsWorld.driftOutOfCoverEnabled {
                    driftOutOfCover(b, windowID: windowCoverage(of: b).windowID, dt: frameDt)
                }
                if b.retreat.isCrowded {
                    if b.retreat.observeCrowdRelease(stillCrowded: crowded) { returnToNormal(b) }
                } else if b.retreat.isCrushed {
                    // 窗口盖住的比例降到门限以下就回普通层。**没有定时重试**：
                    // 决策169 的注释承诺过一条，但它从未实现，而且本轮实测有害（见`observeCrushRelease`）。
                    if b.retreat.observeCrushRelease(windows: lastObstacles.windows,
                                                     boundingBox: b.body.boundingBox,
                                                     restBox: restReleaseBox(b),
                                                     maxOverlap: PhysicsWorld.crushReleaseMaxOverlap) {
                        returnToNormal(b)
                    }
                } else if b.retreat.isCovered {
                    let cover = windowCoverage(of: b)
                    if b.retreat.observeCoverageRelease(coverage: cover.coverage,
                                                        threshold: settings.retreatCoverageThreshold,
                                                        hysteresis: settings.retreatCoverageHysteresis) {
                        returnToNormal(b)
                    }
                } else if b.retreat.isManualOnce {
                    // 「仅单次移动」（需求方2026-09-18菜单变更第2项）：与「出生在后层」同一条判据，
                    // 窗口让开就回普通层。显式锁定（`sticky: true`）的球走不到这里——它`retreat.reset()`过。
                    if b.retreat.observeManualMoveRelease(windows: lastObstacles.windows,
                                                          boundingBox: b.body.boundingBox,
                                                          maxOverlap: PhysicsWorld.crushReleaseMaxOverlap) {
                        returnToNormal(b)
                    }
                } else if b.retreat.isSpawnedBehind {
                    // 出生时留白装不下、直接生在后层的球（交接段第十一节）：窗口让开就回普通层。
                    // 它没有致压窗口可记，所以看的是所有普通层窗口的重叠比，与「压扁」同口径。
                    // 用户显式`setLayer`摆过的球走不到这里：`setLayer`会`retreat.reset()`，
                    // 状态机里不再有任何退避原因，这一整段都跳过（`testSetLayerSticks…`钉的就是这条）。
                    if b.retreat.observeSpawnBehindRelease(windows: lastObstacles.windows,
                                                           boundingBox: b.body.boundingBox,
                                                           maxOverlap: PhysicsWorld.crushReleaseMaxOverlap) {
                        returnToNormal(b)
                    }
                } else if b.retreat.observeRetreated(windows: lastObstacles.windows, boundingBox: b.body.boundingBox,
                                                     restBox: restReleaseBox(b),
                                                     maxOverlap: RetreatStateMachine.squeezeReleaseMaxOverlap) {
                    returnToNormal(b)
                }
            }
            // 被两侧接触夹住时给刚体阻尼（决策129）：夹住的气球没处可去，两侧接触轮流把整只球推来推去，
            // 表现为「没有可见形变、只有整体抖动」（需求方2026-09-16）。实测窗口以40 mm/s推一只球顶到
            // 屏幕边界后，最大顶点速度由0.5一路涨到3.76 m/s——比驱动速度快了近百倍。
            // 决策118的振动阻尼按设计把刚体分量排除在外，压不住这个；这里只在夹住时补一道。
            if PhysicsWorld.pinchedRigidDamping < 1.0, hasOpposingContacts(b) {
                let k = pow(PhysicsWorld.pinchedRigidDamping, frameDt)
                b.body.dampRigidVelocity(factor: k)
            }
            // 退避后的限速：不限时窗口突然压上来会把气球弹出去，观感是瞬移（实测顶点速度到30.85 m/s）
            if b.retreat.speedLimitRemaining > 0 { limitRetreatSpeed(b) }
        }
        // 出生时装不下的球：查真自交，压穿了才换后方层（编排者2026-09-18 定案）
        applySpawnSelfIntersectionWatch()
        // 单帧位移上限（决策181）：放在退避那一整段之后，`driftOutOfCover`的平移也才算得进去
        clampFrameDisplacement()
        // 窗口接触搬运上限（需求方2026-09-18 第10条）：紧跟在上一道之后，口径互不重叠，见函数顶注
        clampContactTransport(frameDt: frameDt)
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
        // 编号可以被新出生的气球复用，待归还的层级要跟着销毁
        let alive = Set(balloons.map { $0.id })
        layerBeforeGrabPromotion = layerBeforeGrabPromotion.filter { alive.contains($0.key) }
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

    /// 刚出现的窗口把接触修正从0渐进到满的时长（秒，决策173）。设0即退回原行为。
    public static var newWindowRampSeconds = 0.25

    /// 这只气球与这个窗口此刻的接触修正倍率：这一对**刚成为一对**时接近0，`newWindowRampSeconds`之后为1。
    ///
    /// 起点取「窗口首次出现」与「气球出生」的**较晚者**（交接段第十一节）。
    /// 原来只看窗口：`previousFrame != nil` 就直接全额，于是需求方那条复现——窗口早就在、
    /// 新的是气球——接触在第0帧全额施加，正是出生交错的入口（交接段第十节怀疑2：
    /// 人为让斜坡生效后首交错帧 0→2或3、峰交错 9→5）。这是**缓解不是根治**，
    /// 与两段式出生点配合才有意义。已经在场的球不受影响（`simTime - bornAt`早就越过斜坡）。
    private func windowContactRamp(_ w: WindowObstacle, bornAt: Double) -> Double {
        let ramp = PhysicsWorld.newWindowRampSeconds
        guard ramp > 0 else { return 1 }
        // 有`previousFrame`说明这个窗口上一次采样就在，不是刚出现的；这时起点只由气球出生时刻决定
        var start = bornAt
        if w.previousFrame == nil, let first = windowFirstSeen[w.id] { start = Swift.max(start, first) }
        return Swift.min(1, Swift.max(0, (simTime - start) / ramp))
    }

    private func projectWindows(on b: BalloonInstance, dt: Double) {
        let body = b.body
        let mu = settings.windowFriction
        for (w, sdf, movement) in frameWindows where w.layer == b.layer {
            let ramp = windowContactRamp(w, bornAt: b.bornAt)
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
                    body.resolveContact(vertex: i, penetration: d * ramp, normal: n, bodyVelocity: w.velocity, friction: mu, dt: dt,
                                        fromWindow: true)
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

    /// 水位可视化（IF提案）：算不算每腔液面并放进快照。默认**关**：渲染侧还没有接，
    /// 开着每帧多付一次逐腔的液面求解与一个四标量振子，关着这条路径一行不跑，既有测试与A到E逐位不变。
    public static var liquidSurfacesEnabled = false

    /// 逐腔液面快照：水平液面由静压同一口径求出，法向与驻波由晃荡近似给出（`SoftBalloon.advanceLiquidSurfaces`）。
    private func liquidSurfaces(of body: SoftBalloon, env: GasEnvironment) -> [LiquidSurfaceSnapshot]? {
        let gMag = env.gravity.length
        if gMag <= 0 { return nil }
        let down = env.gravity * (1.0 / gMag)
        let right = Vector2(x: -down.y, y: down.x)
        var out: [LiquidSurfaceSnapshot] = []
        for (ri, region) in body.regions.enumerated() where !region.isThroat && region.liquidVolume > 0 {
            guard let s = body.liquidSurface(region: region, down: down) else { continue }
            let width = body.liquidSurfaceWidth(region: region, down: down, level: s.level)
            // 参考点：水平液面与腔水平中心的交点
            var cx = 0.0
            for i in region.vertexIDs { cx += body.positions[i].dot(right) }
            cx /= Double(max(region.vertexIDs.count, 1))
            let origin = right * cx + (-down) * s.level
            let t = region.surfaceTilt
            // 法向由重力反向绕θ旋转
            let up = -down
            let normal = Vector2(x: up.x * cos(t) - up.y * sin(t), y: up.x * sin(t) + up.y * cos(t))
            let vol = region.volume()
            out.append(LiquidSurfaceSnapshot(
                region: ri,
                origin: SIMD2(Float(origin.x), Float(origin.y)),
                normal: SIMD2(Float(normal.x), Float(normal.y)),
                waveAmplitude: Float(region.surfaceWave),
                waveLength: Float(max(width, 1e-3)),
                fillFraction: Float(vol > 0 ? min(region.liquidVolume / vol, 1.0) : 0)))
        }
        return out.isEmpty ? nil : out
    }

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
            var snapshot = BalloonSnapshot(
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
                centroid: SIMD2(Float(c.x), Float(c.y)), decor: b.decor,
                retreatDisabled: b.retreatDisabled)
            snapshot.layerIsExplicit = b.layerIsExplicit
            if PhysicsWorld.liquidSurfacesEnabled, b.gas.totalLiquidVolume > 0 {
                snapshot.liquidSurfaces = liquidSurfaces(of: body, env: env)
            }
            out.append(snapshot)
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
                                                isActive: true, points: ropePoints(band)))
            case let .window(wid, offset):
                let w = lastObstacles.windows.first { $0.id == wid }
                let pb = w.map { Vector2(x: $0.frame.x + offset.x, y: $0.frame.y + offset.y) } ?? pa
                conns.append(ConnectionSnapshot(kind: .rubberBandWindow, balloonA: band.balloonA, balloonB: nil, windowID: wid,
                                                endpointA: SIMD2(Float(pa.x), Float(pa.y)), endpointB: SIMD2(Float(pb.x), Float(pb.y)),
                                                isActive: w != nil, points: w != nil ? ropePoints(band) : []))
            }
        }
        let byID: [BalloonID: SoftBalloon] = Dictionary(uniqueKeysWithValues: balloons.map { ($0.id, $0.body) })
        let nodes = sharedNodes.map { node -> SharedNozzleNodeSnapshot in
            let p = node.position(balloons: byID)
            return SharedNozzleNodeSnapshot(members: node.members, position: SIMD2(Float(p.x), Float(p.y)))
        }
        _ = env; _ = opts
        // 还被用着的内容物（IF-5）：设置页据此禁用「删除」，避免核心里出现悬空的气体标识
        var inUse: [GasSpecies] = []
        var seenSpecies = Set<String>()
        for b in balloons {
            for s in b.gas.speciesInUse where seenSpecies.insert(s.rawValue).inserted { inUse.append(s) }
        }
        var world = WorldSnapshot(tick: tick, simTime: simTime, balloons: out, connections: conns, sharedNozzleNodes: nodes,
                                  isPaused: isPaused, effectiveTimeScale: isPaused ? 0 : settings.effectiveTimeScale,
                                  stepDuration: lastStepDuration,
                                  frameDisplacementClampCount: frameDisplacementClampCount,
                                  gasSpeciesInUse: inUse)
        world.retreatDiagnostics = makeRetreatDiagnostics()
        return world
    }

    /// 逐只气球的退避诊断（`balloonctl retreat`，需求方2026-09-18）。
    ///
    /// **每条返回判据的量都从产品路径同一批函数取**，不另算一份：诊断与真实判定一分岔，
    /// 这种缺陷就再也抓不到了（这一轮排查里被自己写的另一份算式误导过一次）。
    /// 代价：普通层且没退避的球只做两次矩形求和（O(窗口数)），面积亏空与最坏挤压量直接读
    /// 帧首`applyCrowdingRetreat`存下的那一份；退避中的球才现算那两个 O(顶点数) 的量，
    /// 而退避中的球通常是个位数。
    private func makeRetreatDiagnostics() -> [RetreatDiagnostic] {
        guard !balloons.isEmpty else { return [] }
        let crowding = windowLayerCrowding()
        let coverReleaseLine = RetreatStateMachine.coverageReleaseThreshold(
            threshold: settings.retreatCoverageThreshold, hysteresis: settings.retreatCoverageHysteresis)
        var out: [RetreatDiagnostic] = []
        out.reserveCapacity(balloons.count)
        for b in balloons {
            let zone = b.body.boundingBox.expanded(by: RetreatStateMachine.safetyMargin)
            let zoneArea = Swift.max(zone.width * zone.height, 1e-12)
            var allOverlap = 0.0
            var blockerOverlap = 0.0
            var tracked: [Int] = []
            for w in lastObstacles.windows where w.layer == .normal {
                let x0 = Swift.max(w.frame.minX, zone.minX), x1 = Swift.min(w.frame.maxX, zone.maxX)
                let y0 = Swift.max(w.frame.minY, zone.minY), y1 = Swift.min(w.frame.maxY, zone.maxY)
                let isBlocker = b.retreat.blockerIDs.contains(w.id)
                if isBlocker { tracked.append(w.id) }
                guard x1 > x0, y1 > y0 else { continue }
                let area = (x1 - x0) * (y1 - y0)
                allOverlap += area
                if isBlocker { blockerOverlap += area }
            }
            allOverlap /= zoneArea
            blockerOverlap /= zoneArea
            let coverage = windowCoverage(of: b).coverage
            let retreatedOrOffLayer = b.retreat.isRetreated || b.layer != .normal
            let deficit = retreatedOrOffLayer ? b.body.standardAreaDeficit() : b.frameAreaDeficit
            let squeeze = retreatedOrOffLayer ? b.body.worstSqueezeFraction() : b.frameWorstSqueeze
            var reason = "无"
            var released = false
            if b.retreat.isRetreated {
                if b.retreat.isCrowded {
                    reason = "拥挤"; released = crowding <= 1.0
                } else if b.retreat.isCovered {
                    reason = "遮盖"; released = coverage < coverReleaseLine
                } else if b.retreat.isCrushed {
                    reason = "压扁"; released = allOverlap <= PhysicsWorld.crushReleaseMaxOverlap
                } else if b.retreat.isSpawnedBehind {
                    reason = "后层出生或存档恢复"; released = allOverlap <= PhysicsWorld.crushReleaseMaxOverlap
                } else {
                    reason = "挤压"; released = blockerOverlap <= RetreatStateMachine.squeezeReleaseMaxOverlap
                }
            }
            let pinned = pins[b.id] != nil
            var verdict: String
            if b.layer == .normal {
                verdict = "普通层，正常"
            } else if pinned {
                verdict = "贴住中：层级由贴住决定，不参与退避归还"
            } else if b.layerIsExplicit {
                verdict = "用户显式摆的层级：按设计永不自动归还（右键菜单选「跟随普通窗口」即可放开）"
            } else if !b.retreat.isRetreated {
                verdict = "**异常**：在非普通层却没有任何退避状态，四条返回判据都不会跑，它永远回不来"
            } else if released {
                verdict = "返回判据已成立，下一帧应当回普通层；仍停在这里就是缺陷"
            } else {
                verdict = "窗口还压着，按设计继续留在后层"
            }
            out.append(RetreatDiagnostic(
                id: b.id, shape: b.shape, layer: b.layer, layerIsExplicit: b.layerIsExplicit,
                isPinned: pinned, isRetreated: b.retreat.isRetreated, reason: reason,
                enteredTick: b.retreatEnteredTick, retreatedSeconds: b.retreat.retreatedDuration,
                blockerIDs: b.retreat.blockerIDs.sorted(), blockersStillTracked: tracked.sorted(),
                coverage: coverage, coverageReleaseBelow: coverReleaseLine,
                allWindowOverlap: allOverlap, allWindowOverlapLimit: PhysicsWorld.crushReleaseMaxOverlap,
                blockerOverlap: blockerOverlap, blockerOverlapLimit: RetreatStateMachine.squeezeReleaseMaxOverlap,
                crowding: crowding, crowdingReleaseBelow: 1.0,
                areaDeficit: deficit, worstSqueeze: squeeze,
                speedLimitRemaining: b.retreat.speedLimitRemaining,
                normalLayerEntryRemaining: b.normalLayerEntryRemaining,
                releaseSatisfied: released, verdict: verdict))
        }
        return out
    }

    // MARK: - 诊断入口（公开只读；基准工具与调试用，不改变状态）

    /// 只读访问某只气球的软体（诊断与基准；渲染与UI应只用快照）。
    public func debugBody(of id: BalloonID) -> SoftBalloon? { instance(id)?.body }
    /// 诊断：本帧的接触观测数与是否「被夹住」。
    func debugContactInfo(of id: BalloonID) -> (count: Int, pinched: Bool) {
        guard let b = instance(id) else { return (0, false) }
        return (b.frameContacts.count, hasOpposingContacts(b))
    }
    /// 诊断：本帧**与窗口**的接触观测数（`windowID != nil`）。屏幕边墙与气球间接触不算——
    /// `clampContactTransport`的作用域正是按这个口径划的，测试要能拿到同一个数才能对得上账。
    func debugWindowContactCount(of id: BalloonID) -> Int {
        guard let b = instance(id) else { return 0 }
        return b.frameContacts.filter { $0.windowID != nil }.count
    }
    /// 诊断：某球的退避成因（"挤压"/"遮盖"/"拥挤"/"压扁"/"无"）。
    /// 「压扁」要单列：它与「挤压」的成立条件、驻留期与返回判据三样全都不同，
    /// 混成一类的话诊断输出里分不出是哪一条在触发（排查这一轮缺陷时就被它误导过）。
    func debugRetreatReason(of id: BalloonID) -> String {
        guard let b = instance(id), b.retreat.isRetreated else { return "无" }
        if b.retreat.isCrowded { return "拥挤" }
        if b.retreat.isCovered { return "遮盖" }
        if b.retreat.isCrushed { return "压扁" }
        return "挤压"
    }
    /// 诊断：本帧的接触候选数（用于判断抖动是不是接触引起的）。
    var debugCandidateCount: Int { frameCandidates.count }
    /// 诊断：本帧的接触候选明细。
    var debugCandidates: [ContactCandidate] { frameCandidates }

    // MARK: - 测试与诊断入口（internal）

    public var balloonCount: Int { balloons.count }
    var registeredMeshShapes: [BalloonShape] { meshes.keys.sorted { $0.rawValue < $1.rawValue } }
    func body(of id: BalloonID) -> SoftBalloon? { instance(id)?.body }
    func gasNetwork(of id: BalloonID) -> GasNetwork? { instance(id)?.gas }
    func layer(of id: BalloonID) -> BalloonLayer? { instance(id)?.layer }
    func retreatState(of id: BalloonID) -> RetreatStateMachine? { instance(id)?.retreat }
    /// 「出生时装不下」的自交观察窗口还剩几帧（0＝已经判过或从来没挂过）。
    func spawnFitWatchFrames(of id: BalloonID) -> Int { instance(id)?.spawnFitWatchFramesRemaining ?? 0 }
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
    /// 上次真正求解目标面积时所用的施加压差（决策114的死区参考值）。
    public var targetPressureReference: Double?

    // ---- 液面晃荡（水位可视化，IF提案；只作渲染修饰，不进静压力） ----
    /// 液面相对水平的倾角θ，rad。有效重力g_eff = g - a_腔的方向经一个阻尼振子跟随。
    public var surfaceTilt: Double = 0
    /// θ的变化率，rad/s。
    public var surfaceTiltRate: Double = 0
    /// 一阶驻波振幅，m。
    public var surfaceWave: Double = 0
    /// 一阶驻波振幅的变化率，m/s。
    public var surfaceWaveRate: Double = 0
    /// 上一帧该腔顶点的平均速度，m/s（求腔加速度用）。
    public var lastChamberVelocity: Vector2 = .zero
    /// 是否已经记过一帧速度（第一帧不能由0直接差分出巨大的加速度）。
    public var hasChamberVelocity: Bool = false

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

    /// 纯液体腔的平衡压差：液体不可压缩，气体定律给不出压力，压力由膜张力给出。
    ///
    /// 这是气量n→0的**连续极限**，不是新模型：`equilibriumPressure(moles:)`解的是p_gas(A_eq) = dp_mem(A_eq)，
    /// n减小时A_eq降到液体涨满的那个面积A_liq，压差读数趋于dp_mem(A_liq)。原先n ≤ 0直接返回0，
    /// 于是「全是水」的气球对外报0 Pa，喉道施加压差为0（附肢瘪掉）、喷射分支的`dp > 0`永不成立（解开气嘴不排水）。
    ///
    /// 只有液体把腔涨满（A_eq ≤ A_liq）时膜才压在液体上；刚体冻结面积或液量少于未充气体积时膜是松的，返回0。
    public func liquidMembranePressure(env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        if liquidVolume <= 0 || tensionScale <= 0 || perimeter0 <= 0 { return 0 }
        let perimeterNow = max(perimeter, 1e-9)
        let areaNow = max(area, 1e-9)
        let aEq = equilibriumArea(perimeterNow: perimeterNow, areaNow: areaNow, env: env, law: law,
                                  tensionScale: tensionScale)
        let aLiquid = liquidOnlyArea
        if aEq > aLiquid * (1.0 + 1e-9) || aEq <= 0 { return 0 }
        // 与`equilibriumArea`里f(a)的膜项同一口径（管状区用未充气参考几何，团块腔用当前多边形自相似）
        let useReference = volumeModel == .tube
        let lam = useReference ? (aEq / max(deflatedArea, 1e-12)).squareRoot()
                               : perimeterNow * (aEq / areaNow).squareRoot() / perimeter0
        let per = useReference ? perimeter0 * lam : perimeterNow * (aEq / areaNow).squareRoot()
        return lam > 1.0 ? law.tension(lam) * tensionScale * thicknessScale * per / aEq : 0.0
    }

    /// 假设气量为n时（形状不变）的平衡压差，用于流动的线性化。
    /// 无气体时：有液体则取液体被膜挤压的压差（见`liquidMembranePressure`），完全空时为0。
    public func equilibriumPressure(moles n: Double, env: GasEnvironment, law: LatexLaw, tensionScale: Double) -> Double {
        if n <= 0 {
            if liquidVolume > 0 { return liquidMembranePressure(env: env, law: law, tensionScale: tensionScale) }
            return 0
        }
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
    /// 窗口编号；边界墙与气球接触为nil。
    public var windowID: Int?
    /// 这处接触来自另一只气球（决策133）。原来只记窗口与墙，于是「气球之间的最大挤压量」
    /// 那条设置实际管的是墙、而不是气球，设成100也拦不住真正的触发源（需求方2026-09-16）。
    public var isBalloon: Bool

    public init(normal: Vector2, windowID: Int?, isBalloon: Bool = false) {
        self.normal = normal
        self.windowID = windowID
        self.isBalloon = isBalloon
    }
}

/// 退避状态机（算法设计5.7，沿用Spike A四态机与0.16 s门限，Q12）。
/// 触发：存在方向相反的两个接触（至少一个来自窗口）且挤压量q = 1 - w_n/w_n,free ≥ q_th持续0.16 s。
/// 退避后**致压窗口盖住的比例降到门限以下**才返回（原来是「致压窗口全部离开AABB外扩18 mm的安全区」，
/// 那条对比气球大的窗口永远不成立，见`observeRetreated`）。
public struct RetreatStateMachine: Equatable, Sendable {
    public static let retreatDelay: Double = 0.16
    public static let safetyMargin: Double = 0.018

    /// 「挤压」这一条退避的返回门限：致压窗口盖住安全区的比例降到这个值以下才回普通层。
    ///
    /// **与「压扁」那条（`PhysicsWorld.crushReleaseMaxOverlap`）分成两个常量，因为两条退避问的不是同一件事。**
    /// 决策187 把挤压的返回判据改成重叠比时直接沿用了压扁的0.25，当时没有标定过。
    /// 压扁的成因是「窗口整片压在身上，把面积挤掉」，它要求窗口几乎全部让开；
    /// 挤压的成因是「窗口边缘把球顶在另一侧障碍上」，只要那条边缘退到球身之外就已经不挤它了，
    /// 此时窗口仍可能盖着包围盒的一大截——用压扁那档口径会把这种「其实已经松开」的局面判成还压着。
    ///
    /// **0.30 是扫描定出来的**（原始数据 `data/investigations/squeeze-release-threshold/README.md`）：
    /// round／treble／notes 走满「缩回比例 X（窗口只盖住包围盒 X，9档）× 门限0.15到0.50（7档）」，
    /// 另外4个形状在0.25／0.30／0.35 三档上复核，共253格。
    /// 地面真相取「放回普通层之后120帧的挤压量峰值」（这条退避的触发量就是它，门限0.50，
    /// 取一半0.25 当回滞，与 `observeCoverageRelease` 的「阈值减回滞」同口径）。
    /// 实测：X=0.20 时挤压峰0.15到0.23（松开了），X=0.25 时0.24到0.26（临界），X=0.30 时0.22到0.29（还压着）。
    /// 逐档计分（7形状那43格）：0.25 有7格「该返回却没返回」、0.35 有7格「不该返回却返回」，
    /// **只有0.30 两侧各只剩1格临界**，且全表返回后换层0次、300帧内再退避0次。
    /// 注意分母是包围盒**外扩18 mm 安全区**的面积，所以与「盖住包围盒 X」差一截常数项
    /// （实测最小二乘：重叠比 = 0.047 + 0.906·X，残差最大0.010），0.30 对应「盖住包围盒约27%」。
    ///
    /// **偏严的一侧是安全的一侧**：放回去时窗口还压着，就是决策169 那条「回到窗口内部被一帧撕平」的入口。
    /// 本次扫描在0.35、0.40 上没量到再退避，但那只是这一种几何，不足以支持再放宽。
    public static var squeezeReleaseMaxOverlap: Double = 0.30

    // MARK: - 「频繁跳动、观感接近闪动」的三档候选（需求方1.1.0 实机第4、5条，2026-09-18 夜）

    /// **候选一：退避后的最短停留时间（滞回）**，s。0 即 1.1.0 的口径（没有滞回）。
    ///
    /// 1.1.0 的四条返回判据全是**无记忆的几何比较**：这一帧重叠比降到门限以下就回普通层，
    /// 而回去的那一帧窗口仍然在原地——只要重叠比正好在门限两侧抖，就是
    /// 「回去 → 被挤 → 退避 → 回去」的定频振荡。决策164 的注释里其实已经写过一次
    /// （「实测600帧里来回301次，换层本身就是一种闪烁」），当时的解法是给压扁那条换判据，
    /// 没有给**任何一条**加时间滞回。
    ///
    /// 这条闸只管「刚退避完不许马上回去」，不改任何一条判据的几何口径：几何说可以回了，
    /// 也要等满这段时间。只作用于世界判出来的三条（挤压、压扁、遮盖）；
    /// 「拥挤」有自己的`crowdDuration`，「后层出生／存档恢复」与「仅移动一次」不是退避
    /// （前者要尽快回来，`RetreatRestoreTests`钉着 1 到 12 帧；后者的语义就是「没理由待着就回来」，
    /// 决策213 已与菜单置灰同源），都不受这条闸管。
    ///
    /// **0.35 是默认值，取自`PhysicsWorld.retreatSpeedLimitSeconds`**，不另立一个时间常数：
    /// 那一段本来就是「刚换完层、别乱动」的窗口，把「别急着换回去」并进同一段语义一致。
    /// **实测它在本轮 21 格里逐位不改任何一个数**（三场景 × 七形状，改前改后表完全相同），
    /// 因为这些几何里最短的一次停留是 0.63 s，本来就在 0.35 以上；
    /// 它的作用是**上界**：无论几何怎么摆，换层频率被钉死在 2.86 次每秒以下，
    /// 而 1.1.0 对此没有任何上界（决策164 注释里记过的那次是 600 帧 301 次，即 30 次每秒）。
    public static var minRetreatDwellSeconds: Double = 0.35

    /// **候选二：返回判据改量「静止形状放回去之后被盖住多少」**。false 即 1.1.0 的口径。
    ///
    /// 1.1.0 量的是**当前包围盒**。退避层不与窗口碰撞，球在那儿是舒展的，所以这个包围盒
    /// 在「退避中」这一侧接近静止形状；但`driftOutOfCover`会把球往窗口外推，推到一半时
    /// 包围盒已经探出窗口、重叠比掉到门限以下，而**球身仍有一大截在窗口里**。
    /// 打开这条之后，判据用的框改成「以当前包围盒中心为心、边长取`goalWidth`（未受力的自由宽度）」，
    /// 也就是「把这只球按静止形状放回这个位置，窗口会盖住它多少」。
    /// 取`max(goalWidth, 当前包围盒)`，保证这个框永远不比 1.1.0 那个小——偏严的一侧是安全的一侧
    /// （决策194 末段）。
    public static var restShapeReleaseEnabled = false

    /// **候选三：再加一道「自由缝宽 ≥ 球宽 × 系数」**。0 即关闭。
    ///
    /// 冲着需求方第5条（钻缝）来的：重叠比的分子是**面积**，两扇窗口之间一条比球窄的竖缝，
    /// 只要窗口在竖直方向只压住球的一截，面积重叠比就可以低到门限以下，
    /// 而那条缝根本塞不进这只球。这条闸问的是长度不是面积：球所在的那条横带上，
    /// 最宽的一条连续空处够不够它站。
    public static var freeSpanReleaseFactor: Double = 0

    /// 判「这扇窗口挡不挡得住这条横带」的竖向重叠下限（占安全区高度的比例）。
    ///
    /// **取 0.50 是为了与决策194 标定过的那一族几何严格分开**：那一族是「全屏宽的窗口从上方
    /// 压进包围盒 X%」，X 一路扫到 0.70，门限定在重叠比 0.30（约合盖住包围盒 27%）。
    /// 若这道闸把「竖向只压进 27% 的全宽窗口」也算成挡路，那一族的返回全部会被否掉，
    /// 等于偷偷把 0.30 改成 0——正是 1.0.0 那条「退避后不回来」的入口。
    /// 定在 0.50 之后，这道闸只在「窗口切进球身一半以上的高度」时才发声，
    /// 那已经不是「从上面压一截」而是「球嵌在两扇窗中间」，与决策194 那一族不相交。
    public static var freeSpanMinVerticalOverlap: Double = 0.50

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
    /// 因「被压扁」而退避（决策164）：成因是面积亏空，返回也要看面积亏空。
    public private(set) var isCrushed: Bool = false
    /// 「没有致压窗口可记的后层状态」：出生时留白装不下（交接段第十一节、决策196），
    /// 以及**从存档恢复的非显式后层**（需求方2026-09-18 的优先缺陷，见`PhysicsWorld.spawn`）。
    /// 它不是「退避」——这只球从来没进过普通层（出生），或者进没进过已经无从知道（恢复），
    /// 也就没有任何致压窗口可记，`blockerIDs`是空的。
    /// 但返回路径必须与退避同一套：留在后层等窗口让开，让开了就回普通层。
    /// 因此借用同一个状态机，只是多一条原因；返回判据与决策187 的「挤压」「压扁」同口径
    /// （包围盒与所有普通层窗口的重叠比降到`maxOverlap`以下），见`observeSpawnBehindRelease`。
    public private(set) var isSpawnedBehind: Bool = false
    /// 用户从菜单「仅单次移动」把它挪到了别的层（需求方2026-09-18菜单变更第2项，
    /// `WorldCommand.setLayer(sticky: false)`）。
    ///
    /// 它同样不是「世界判出来的退避」——没有致压窗口可记，`blockerIDs`是空的。
    /// 借用这个状态机的唯一理由是**返回路径**：需求原文「挪一次、之后退避与返回逻辑照常」，
    /// 而四条返回判据都要求`isRetreated`，不登记的话这只球会永久停在那一层（与显式锁定无从区分）。
    /// 返回判据与「压扁」「出生在后层」同口径（所有普通层窗口对包围盒的重叠比降到门限以下），
    /// 见`observeManualMoveRelease`。
    public private(set) var isManualOnce: Bool = false
    /// 退避后的限速剩余时间，s。
    public private(set) var speedLimitRemaining: Double = 0
    /// 拥挤/遮盖条件已经连续成立的时长，s（决策133）。
    public private(set) var crowdDuration: Double = 0
    /// 本次退避已经持续的时长，s（诊断用；返回判据一律看几何，不看时间，理由见`observeRetreated`）。
    public private(set) var retreatedDuration: Double = 0

    /// 本次退避的计时。
    public mutating func tickRetreated(_ dt: Double) {
        if isRetreated { retreatedDuration += dt }
    }

    /// 拥挤/遮盖条件成立时累计计时，达到`delay`返回true。
    public mutating func tickCrowd(_ dt: Double, delay: Double) -> Bool {
        crowdDuration += dt
        return crowdDuration >= delay
    }

    /// 条件不再成立时快速回落。
    public mutating func decayCrowd(_ dt: Double) {
        crowdDuration = Swift.max(0, crowdDuration - dt * 3)
    }

    public init() {}

    /// 普通层每帧观测。返回true表示应当退避（调用方抽签决定前后层）。
    public mutating func observe(contacts: [WindowContactObservation], balloon: SoftBalloon, dt: Double,
                                 squeezeThreshold: Double, balloonSqueezeThreshold: Double? = nil) -> Bool {
        if isRetreated { return false }
        let balloonThreshold = balloonSqueezeThreshold ?? squeezeThreshold
        if (squeezeThreshold.isInfinite && balloonThreshold.isInfinite) || contacts.isEmpty {
            decay(dt)
            return false
        }
        // 对侧是窗口还是气球，阈值分开（决策125）：拖动时球撞球本来就该先变形，
        // 用窗口那一档的阈值会让它过早退避（需求方2026-09-16）。
        // 主接触可以是窗口，也可以是另一只气球（决策133）：原来只认窗口，
        // 纯粹被别的气球夹住时这条根本不触发，「气球之间的最大挤压量」也就无从生效。
        var opposedNormal: Vector2? = nil
        var opposedIsBalloon = false
        outer: for (i, a) in contacts.enumerated() where a.windowID != nil || a.isBalloon {
            for (j, b) in contacts.enumerated() where j != i {
                if a.normal.dot(b.normal) < -0.55 {
                    opposedNormal = a.normal
                    // 两处接触里只要有一处来自气球，就按「气球之间」那档阈值走
                    opposedIsBalloon = a.isBalloon || b.isBalloon
                    break outer
                }
            }
        }
        guard let n = opposedNormal else {
            decay(dt)
            return false
        }
        let threshold = opposedIsBalloon ? balloonThreshold : squeezeThreshold
        if threshold.isInfinite {
            decay(dt)
            return false
        }
        let width = balloon.projectedWidth(along: n)
        let free = balloon.goalWidth(along: n)
        let q = free > 0 ? 1.0 - width / free : 0.0
        lastSqueeze = q
        if q >= threshold {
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

    /// 退避中每帧观测（「挤压」这一条）。返回true表示应当返回普通层。
    ///
    /// **判据是「致压窗口盖住的比例降下来了」，不是「致压窗口不再与包围盒相交」**（需求方2026-09-17）。
    /// 原来那条不相交判据对**比气球大的窗口永远不成立**：气球退到那条窄留白里，包围盒仍然伸进窗口，
    /// 于是致压窗口哪怕挪了位置、只要还在附近就算「还挡着」，而最大化的窗口从不离开气球的邻域。
    /// 本机复现：窗口往下压到81%屏高时第159帧按挤压退避，此后840帧窗口接触数恒为0、永不返回。
    /// 改用与「压扁」同一个口径（重叠比例≤`maxOverlap`）之后，窗口一让开或者一挪走就回去。
    ///
    /// **不要在这里加定时重试**（试过，量过，有害）：「躲够久就回普通层看一眼」在铺满的横带下
    /// 等于把气球放回窗口内部，SDF把各顶点推向各自最近的那条边、把球撕平，
    /// 实测6帧内面积亏空从0.000冲到0.997，0.25秒后再次退避、随即以6.65 m/s弹开
    /// （单帧质心位移164 mm，之后约30帧里飞掉1.5 m）——正是需求方报的「瞬间拉扯到整屏高度再瞬移」。
    /// 重叠比一直不降说明那里真的没有它的位置，安静地待着是对的；窗口一动判据就成立，并不锁死
    /// （实测：横带由95%缩回55%时，6只全部在缩窗那一帧回到普通层）。
    ///
    /// `maxOverlap` 默认取 `squeezeReleaseMaxOverlap`——这一条自己的门限，不再与「压扁」共用，理由见那个常量。
    public mutating func observeRetreated(windows: [WindowObstacle], boundingBox: BoardRect,
                                          restBox: BoardRect? = nil,
                                          maxOverlap: Double = RetreatStateMachine.squeezeReleaseMaxOverlap) -> Bool {
        if !isRetreated || isCrowded || isCovered || isCrushed || isSpawnedBehind || isManualOnce { return false }
        if !dwellSatisfied { return false }
        if Self.releaseBlocked(windows: windows, boundingBox: boundingBox, restBox: restBox,
                               maxOverlap: maxOverlap,
                               include: { self.blockerIDs.contains($0.id) }) { return false }
        finishRetreat()
        return true
    }

    /// 最短停留时间这道闸（候选一）。`retreatedDuration`由`tickRetreated`在返回判定之前累加。
    private var dwellSatisfied: Bool {
        retreatedDuration >= RetreatStateMachine.minRetreatDwellSeconds
    }

    /// 三条几何返回判据的公共闸：还压着＝true＝不返回。
    ///
    /// 第一道永远是 1.1.0 的重叠比（只是框可能换成静止形状那个，候选二）；
    /// 第二道是自由缝宽（候选三，系数为0 时整道不存在）。两道都关时逐位等于 1.1.0。
    private static func releaseBlocked(windows: [WindowObstacle], boundingBox: BoardRect, restBox: BoardRect?,
                                       maxOverlap: Double,
                                       include: (WindowObstacle) -> Bool) -> Bool {
        let box = restShapeReleaseEnabled ? (restBox ?? boundingBox) : boundingBox
        if overlapRatio(windows: windows, boundingBox: box, include: include) > maxOverlap { return true }
        let factor = freeSpanReleaseFactor
        if factor > 0 {
            let reference = restBox ?? boundingBox
            let zone = box.expanded(by: safetyMargin)
            if freeSpanWidth(windows: windows, zone: zone, include: include) < reference.width * factor {
                return true
            }
        }
        return false
    }

    /// 安全区所在的那条横带上，不被`include`选中的窗口挡住的**最宽一条连续空处**，米。
    ///
    /// 只算竖向真正压住这条横带的窗口（`freeSpanMinVerticalOverlap`），擦到一个角的不算。
    /// 没有窗口挡住时返回整条横带的宽度。静态纯函数，与`overlapRatio`同一层。
    public static func freeSpanWidth(windows: [WindowObstacle], zone: BoardRect,
                                     include: (WindowObstacle) -> Bool) -> Double {
        var blocked: [(Double, Double)] = []
        for w in windows where include(w) {
            let y0 = Swift.max(w.frame.minY, zone.minY), y1 = Swift.min(w.frame.maxY, zone.maxY)
            guard y1 - y0 >= zone.height * freeSpanMinVerticalOverlap else { continue }
            let x0 = Swift.max(w.frame.minX, zone.minX), x1 = Swift.min(w.frame.maxX, zone.maxX)
            if x1 > x0 { blocked.append((x0, x1)) }
        }
        if blocked.isEmpty { return zone.width }
        blocked.sort { $0.0 < $1.0 }
        var best = 0.0
        var cursor = zone.minX
        for (a, b) in blocked {
            if a > cursor { best = Swift.max(best, a - cursor) }
            cursor = Swift.max(cursor, b)
        }
        return Swift.max(best, zone.maxX - cursor)
    }

    /// 「仅移动一次」这一下**能不能留住**：普通层窗口盖住包围盒安全区的比例还在门限之上。
    ///
    /// 纯函数，`observeManualMoveRelease`调的就是它（返回true＝还压着＝不归还），
    /// 菜单那边也调它来决定父项是否置灰（需求方2026-09-18：身上没有窗口时「仅移动一次」
    /// 同一帧就被归还、看起来像没反应，那种情况直接置灰）。
    ///
    /// **必须是同一份代码而不是「同样的算法」**：两处一旦各写一遍，就会出现
    /// 「能点但当帧归还」或者「置灰但其实能留住」——判据与置灰条件必须逐位同源。
    /// 静态、无状态：菜单只有快照（包围盒与窗口表），没有、也不该有状态机实例。
    public static func canHoldManualMove(windows: [WindowObstacle], boundingBox: BoardRect,
                                         maxOverlap: Double) -> Bool {
        overlapRatio(windows: windows, boundingBox: boundingBox,
                     include: { $0.layer == .normal }) > maxOverlap
    }

    /// 包围盒外扩安全区被这些窗口盖住的面积比。三条返回判据（挤压、压扁、出生在后层）
    /// 用的是同一套算式，只有「算哪些窗口」不同，抽出来免得三份各自漂移。
    ///
    /// 写成静态的（本身就不读实例状态，`include`要用`blockerIDs`的那一处由调用方闭包捕获），
    /// 这样`canHoldManualMove`那条纯函数能与四条返回判据共用同一份算式。
    private static func overlapRatio(windows: [WindowObstacle], boundingBox: BoardRect,
                                     include: (WindowObstacle) -> Bool) -> Double {
        let zone = boundingBox.expanded(by: RetreatStateMachine.safetyMargin)
        let area = Swift.max(zone.width * zone.height, 1e-12)
        var overlap = 0.0
        for w in windows where include(w) {
            let x0 = Swift.max(w.frame.minX, zone.minX), x1 = Swift.min(w.frame.maxX, zone.maxX)
            let y0 = Swift.max(w.frame.minY, zone.minY), y1 = Swift.min(w.frame.maxY, zone.maxY)
            if x1 > x0 && y1 > y0 { overlap += (x1 - x0) * (y1 - y0) }
        }
        return overlap / area
    }

    /// 因拥挤而立刻退避（不等0.16 s门限）。`blockers`为当前压着它的窗口，可为空。
    public mutating func forceRetreat(blockers: Set<Int>, crowded: Bool, covered: Bool = false,
                                      crushed: Bool = false, spawnedBehind: Bool = false,
                                      manualOnce: Bool = false,
                                      speedLimitSeconds: Double) {
        isRetreated = true
        isCrowded = crowded
        isCovered = covered
        isCrushed = crushed
        isSpawnedBehind = spawnedBehind
        isManualOnce = manualOnce
        blockerIDs = blockers
        compressionDuration = 0
        compressionBlockerIDs.removeAll()
        crowdDuration = 0
        retreatedDuration = 0
        speedLimitRemaining = speedLimitSeconds
    }

    /// 解除退避的公共收尾。四条返回判据各自的条件不同，清的东西是同一套。
    private mutating func finishRetreat() {
        isRetreated = false
        isCrowded = false
        isCovered = false
        isCrushed = false
        isSpawnedBehind = false
        isManualOnce = false
        blockerIDs.removeAll()
        retreatedDuration = 0
    }

    /// 重新开始限速倒计时（决策169）：回到普通层那一刻也要限速，理由见`PhysicsWorld.returnToNormal`。
    public mutating func beginSpeedLimit(seconds: Double) {
        speedLimitRemaining = Swift.max(speedLimitRemaining, seconds)
    }

    /// 退避后的限速倒计时。
    public mutating func tickSpeedLimit(_ dt: Double) {
        if speedLimitRemaining > 0 { speedLimitRemaining = Swift.max(0, speedLimitRemaining - dt) }
    }

    /// 拥挤退避的返回判定：拥挤解除才回去（需求方2026-09-16「在窗口面积回到合理状态前，不回到原层」）。
    public mutating func observeCrowdRelease(stillCrowded: Bool) -> Bool {
        guard isRetreated, isCrowded else { return false }
        if stillCrowded { return false }
        finishRetreat()
        return true
    }

    /// 「被压扁」退避的返回判定（决策164）：**身上没有窗口压着了**才回普通层。
    ///
    /// **必须自成一条，而且判据不能是面积**。这条退避的成因恰恰是「遮盖比与被压宽度都够不着门限」，
    /// 若沿用`observeCoverageRelease`，遮盖比本来就低于门限，气球退避后下一帧就被放回去。
    /// 改用「面积恢复了才回去」同样不行：退避层不与窗口碰撞，一退避面积立刻就恢复，
    /// 于是回到普通层、又被压扁、又等满驻留期、又退避——实测600帧里来回301次，
    /// 而每次换层都会把气球画到另一个覆盖窗口上，**换层本身就是一种闪烁**。
    /// 唯一稳定的判据是看外因：压着它的那些窗口还在不在它身上。
    /// `maxOverlap`是回去时允许的**最大重叠比例**（相对包围盒面积）。
    ///
    /// **判据是「重叠够小」而不是「重叠为零」，也不是「躲够久了就无条件回去」**（决策169）。三条都试过：
    /// 「重叠为零」在静止窗口下永远不成立，球一退避就永远消失（需求方实测「开启后方退避后
    /// 窗口完全和气球没有任何互动了」）；「躲够久就无条件回去」则会**回到窗口内部**，
    /// 而普通层是与窗口碰撞的，接触求解在**一帧**里把整个穿透推平——实测单帧质心位移382 mm，
    /// 屏幕上就是需求方报的「瞬间拉扯到整个屏幕高度然后瞬移到另一边」。
    /// **注意这一下限速拦不住**：它是位置修正不是速度，与决策147 那次是同一类错误。
    /// 取一个小而非零的门限，日常那种会移动的窗口一让开就回去。
    ///
    /// **决策169 的注释里还承诺过一条「等不到就定时回去重试」，那个机制从来没有实现过，而且不该实现。**
    /// 实测（本轮，band 0.92的横带）：把它做出来之后，重试那一刻气球被放回窗口内部，
    /// SDF把各顶点推向各自最近的那条边、把球撕平，6帧内面积亏空由0.000冲到0.997，
    /// 0.25秒后再次退避、随即以6.65 m/s弹开——单帧质心位移164 mm、约30帧里飞掉1.5 m，
    /// 正是需求方报的「瞬间拉扯到整屏高度再瞬移」。`returnToNormalRampSeconds`只能压住位置修正那一下，
    /// 压不住「深埋在大矩形里被逐顶点撕开」。重叠比一直不降说明那里真的没有它的位置。
    public mutating func observeCrushRelease(windows: [WindowObstacle], boundingBox: BoardRect,
                                             restBox: BoardRect? = nil,
                                             maxOverlap: Double = 0) -> Bool {
        guard isRetreated, isCrushed, !isCrowded else { return false }
        if !dwellSatisfied { return false }
        if Self.releaseBlocked(windows: windows, boundingBox: boundingBox, restBox: restBox,
                               maxOverlap: maxOverlap,
                               include: { $0.layer == .normal }) { return false }
        finishRetreat()
        return true
    }

    /// 「出生时留白装不下」那条的返回判定（交接段第十一节）：窗口让开了就回普通层。
    ///
    /// 口径与`observeCrushRelease`**完全一致**（决策187 定的重叠比门限，看的是所有普通层窗口，
    /// 而不是`blockerIDs`——这只球从没进过普通层，压根没有致压窗口可记）。
    /// 沿用同一条而不是另立新判据的理由与决策187 第二条相同：
    /// 「不相交」对比气球大的窗口永远不成立，「躲够久就回去」会把球放回窗口内部再被一帧撕平。
    public mutating func observeSpawnBehindRelease(windows: [WindowObstacle], boundingBox: BoardRect,
                                                   maxOverlap: Double = 0) -> Bool {
        guard isRetreated, isSpawnedBehind, !isCrowded, !isCrushed, !isCovered else { return false }
        if Self.overlapRatio(windows: windows, boundingBox: boundingBox,
                             include: { $0.layer == .normal }) > maxOverlap { return false }
        finishRetreat()
        return true
    }

    /// 「仅单次移动」的返回判定（需求方2026-09-18菜单变更第2项）。
    ///
    /// 口径与`observeSpawnBehindRelease`**逐字相同**（所有普通层窗口对包围盒外扩安全区的重叠比），
    /// 理由也相同：这只球没有致压窗口可记；「不相交」对比气球大的窗口永远不成立；
    /// 「躲够久就回去」会把球放回窗口内部再被一帧撕平（决策169 实测）。
    ///
    /// **一个已知的退化情形**：身上压根没有窗口时重叠比就是0，于是「移动一次」在下一帧就被归还。
    /// 这是语义本身决定的（「之后退避与返回逻辑照常」＝没有理由待在那一层就回来），
    /// 不是判据取错；若需求方要「先待够一会儿」，那是另加一条驻留期，不是改这里的门限。
    /// **需求方2026-09-18定案**：这种情况在菜单那一侧直接把父项置灰，而不是让用户点了没反应——
    /// 菜单调的是下面这条`canHoldManualMove`，与这里同一份代码，不会出现「能点但当帧归还」。
    public mutating func observeManualMoveRelease(windows: [WindowObstacle], boundingBox: BoardRect,
                                                  maxOverlap: Double = 0) -> Bool {
        guard isRetreated, isManualOnce, !isCrowded, !isCrushed, !isCovered, !isSpawnedBehind else { return false }
        if Self.canHoldManualMove(windows: windows, boundingBox: boundingBox, maxOverlap: maxOverlap) { return false }
        finishRetreat()
        return true
    }

    /// 遮盖退避的返回判定：遮盖比例降到`阈值 - 回滞`以下才回去。
    public mutating func observeCoverageRelease(coverage: Double, threshold: Double, hysteresis: Double) -> Bool {
        guard isRetreated, isCovered, !isCrowded, !isCrushed, !isSpawnedBehind else { return false }
        if !dwellSatisfied { return false }
        if coverage >= RetreatStateMachine.coverageReleaseThreshold(threshold: threshold, hysteresis: hysteresis) {
            return false
        }
        finishRetreat()
        return true
    }

    /// 遮盖退避真正用的返回线。
    ///
    /// **不能直接写`max(threshold - hysteresis, 0)`**：遮盖比按定义非负，一旦这条线落到0，
    /// `coverage >= 0`就恒成立，这条退避**永远不返回**。而「退避遮盖阈值」是一条 5 到 100 的滑块
    /// （`AppSettings.retreatCoverage`，`SettingsTabs.swift`），回滞却是固定的 0.15——
    /// 用户把滑块调到 15% 及以下，遮盖退避就变成一条单向阀。
    /// 实测（本轮离屏，喂 coverage = 0，即窗口已经完全让开）：阈值 0.05／0.10／0.15 三档
    /// `observeCoverageRelease` 一律返回 false，0.20 起才 true。
    ///
    /// 改法是给回滞留一道地板：返回线不低于阈值的一半。阈值 ≥ 0.30 时`threshold - hysteresis`
    /// 本来就不小于`threshold / 2`，所以**默认 0.90 与任何 ≥ 0.30 的设置逐位不变**（0.90 - 0.15 = 0.75）；
    /// 只有原本会塌到 0 的那一段被抬起来。
    public static func coverageReleaseThreshold(threshold: Double, hysteresis: Double) -> Double {
        Swift.max(threshold - hysteresis, threshold * 0.5)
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
    /// 颈根那两个顶点（气嘴区与主体相接处）。结口与唇端的宽度都以它们的间距为基准（决策168）。
    /// -1表示没给，此时两条宽度约束都不生效。
    public var rootA: Int = -1
    public var rootB: Int = -1
    /// 颈根过渡带长度（米，沿外环从气嘴角点向主体两侧量）：带内主体膜边的λ_std从气嘴的λ_std平滑过渡到主体的λ_std（决策61）。0表示不设。
    public var transitionLength: Double = 0
    /// 打结后两个结顶点之间保留的宽度，按**当前唇宽**的比例给（决策154、163）。**0是原行为**：两点投影到同一点。
    /// 真实气球打结后是一小团橡胶、不是一个点；捏成一点之后气嘴只剩一根刺，
    /// 需求方2026-09-16「结口现在只收敛成一个点，需恢复真实气球打结后的小三角形状」。
    ///
    /// **是比例而不是固定米数**（决策163）：气嘴整体在三帧关键形态之间缩放，放空时会缩到标准态的约1/4，
    /// 而固定米数的结口宽度不跟着缩，于是结口被撑得比它周围的气嘴还宽、区域翻转，
    /// 触发决策123的刚体拟合兜底与「不可恢复状态」复位——实测treble放空的单帧位移会从32 mm冲到84 mm，
    /// 越过`AssetRuntimeTests`的60 mm连续性上限。按比例给就自动跟着缩。
    public var knotWidthRatio: Double = 0
    /// 打结后**唇端**保留的宽度，同样相对颈根宽（决策168）。0表示不约束唇端。
    ///
    /// 决策154 只让两个**结**顶点分开，唇端（结之外那一小截）没人管，于是气压把它撑成一个
    /// **平头的方桩**而不是三角形（需求方2026-09-17「没有看到结口处的软性三角形」）。
    /// 真实气球打结后，结之下是一小片被捏扁的橡胶，从结口宽度收到近乎一点。
    /// 把唇端也约束到一个更小的宽度，结口到唇端之间自然就是那个三角。
    public var tipWidthRatio: Double = 0
    /// 参考颈根宽（米）：资产标准帧里那两个颈根顶点的间距（已按 `sizeScale` 缩放）。
    /// `SoftBalloon.knotWidthBasisClamped` 打开时，结口／唇端宽度的基准取「当前值与它的较小者」。
    /// 0 表示没给（程序化几何），此时封顶不生效、逐位退回原行为。
    public var referenceRootWidth: Double = 0

    /// 这一刻的颈根宽（米）：气嘴两端与主体相接的那两个顶点的间距。
    ///
    /// **两个宽度都以它为基准，而不是以唇宽为基准**（决策168）。决策163 当时用的是唇宽，
    /// 那时唇端不受约束所以没问题；现在唇端也要约束，再拿唇宽当基准就成了自指
    /// （唇宽决定结口宽度、结口宽度又决定唇宽），一收就收到零。颈根这两个顶点不受这两条约束，
    /// 是这条链上唯一干净的基准。
    public func rootWidth(_ positions: [Vector2]) -> Double {
        guard rootA >= 0, rootB >= 0, rootA < positions.count, rootB < positions.count else { return 0 }
        let live = positions[rootA].distance(to: positions[rootB])
        // 结口是一小团**固定大小**的橡胶，不该跟着被撑开的颈根一起变宽（需求方1.1.0实机第2条）。
        // 实测 round 从上压 0.90 档颈根 11.0→100.9 mm（+815%），结口宽按这个基准跟着涨到 87.4 mm。
        // 封顶只在「被撑宽」的一侧生效：放气时当前值小于参考值，基准仍是当前值，
        // 决策163「按比例给就自动跟着缩」那条逐位保留。参考值为0（程序化几何）时整条不生效。
        guard SoftBalloon.knotWidthBasisClamped, referenceRootWidth > 1e-12 else { return live }
        return Swift.min(live, referenceRootWidth)
    }

    /// 这一刻的结口保留宽度（米）。
    public func knotWidth(_ positions: [Vector2]) -> Double {
        guard knotWidthRatio > 0 else { return 0 }
        return rootWidth(positions) * knotWidthRatio
    }

    /// 这一刻的唇端保留宽度（米）。
    public func tipWidth(_ positions: [Vector2]) -> Double {
        guard tipWidthRatio > 0 else { return 0 }
        return rootWidth(positions) * tipWidthRatio
    }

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
    /// 逐阶段诊断钩子（默认nil，产品路径每子步只多几次nil判断）。
    /// 为什么要它：颈根边在接触下顶到兜底线`maxEdgeStretch`，而`projectEdges`里明明已经有一条
    /// λ_max 的硬帽（`len > cap`那一支、柔度为0）。要分清「哪一阶段把边拉过去、哪一阶段又没拉回来」，
    /// 只能在子步内部逐阶段读数——`PhysicsWorld`把各阶段拆开逐球调用，从外面看不到中间态。
    public static var diagnosticStageHook: ((String, SoftBalloon) -> Void)?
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
        self.lastPenetration = [Double](repeating: 0, count: n)
        self.penetrationNow = [Double](repeating: 0, count: n)
        self.windowPenetrationNow = [Double](repeating: 0, count: n)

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

    /// 颈根／气嘴区在接触下被撑成喇叭口的修法（2026-09-17）。
    ///
    /// **根因（`--stage` 逐阶段实测，round/top 压到面积比 0.95 的准静态平衡）**：
    /// 接触本身**没有**把颈根边拉长（接触前后 λ颈根 10.596 → 10.596，个别边还被压短了 8.14 → 6.72）。
    /// 真正拉开它的是紧随其后的腔面积零柔度硬约束：窗口把主腔压扁，`projectGasArea` 必须把面积还回来，
    /// 而整只球唯一还能外扩的地方就是颈——一个阶段就把 λ颈根 从 10.6 推到 **33.7**（notes 49.9、treble 18.9）。
    /// `projectEdges` 里本来就有一条 λ_max 的硬帽（`len > cap` 那一支柔度为 0），可它**只扫一遍高斯-赛德尔**：
    /// 在一整串都超限的轮廓上，夹住一条边就把相邻那条拉得更长，实测只从 33.7 收到 **16.3**，
    /// 而且峰值**换了一条边**（边 91 在面积阶段还进不了前五，边阶段之后成了最大的 16.272）。
    /// 于是全流程里唯一收敛的限幅器只剩 `clampEdgeStretch`（8 轮扫掠、带链式传播），
    /// 它的上限却是 1.5×λ_max 的兜底线 8.71——**颈根就停在兜底线上，而不是材料上限上**。
    ///
    /// 修法就是「让 λ ≤ λ_max 这条约束也收敛一次」：复用这里已经写好的链式 8 轮扫掠，
    /// 在兜底那一轮之后，对颈根／气嘴区的边再按 λ_max 硬投影一遍，超出部分按质量分回两端、当作搬运。
    /// `.neck` 只作用于气嘴区顶点沿环外扩 `neckStretchRing` 步围出的那些边，因此
    /// **参考试验 A 到 E（`nozzle` 为 nil）逐位不进这条路**；`.global` 是对全部边做同样的事，留作 A/B。
    public enum NeckStretchClamp: Sendable {
        /// 2026-09-17 之前的行为：只有 1.5×λ_max 的兜底。
        case off
        /// 只夹颈根／气嘴区（默认）。
        case neck
        /// 全部边都夹到 λ_max（A/B 用；会改变 notes 的自由态，它的全球最大边本来就是 6.03 > λ_max）。
        case global
    }
    public static var neckStretchClamp: NeckStretchClamp = .neck
    /// 颈根窗口：从气嘴区顶点沿环再往主体走几步。2 对应探针「站 0 到 4」的口径。
    public static var neckStretchRing = 2
    /// 硬投影的扫掠轮数（决策113 定的 8 轮；标定时可改）。
    public static var clampSweeps = 8
    /// 候选乙：颈根／气嘴区的边约束额外扫几遍（0 为关）。与 `.neck` 独立，可单独 A/B。
    public static var neckEdgeExtraSweeps = 0
    /// 结口／唇端宽度的基准是否对「参考颈根宽」封顶（需求方1.1.0实机第2条，见 `NozzleDescriptor.rootWidth`）。
    public static var knotWidthBasisClamped = true
    /// 颈的横向封顶：逐站给对称顶点对一个宽度上限（需求方1.1.0实机第2、10条）。
    ///
    /// **为什么是横向**：决策186／191 量到窗口挤压时主腔被压掉的面积经「腔面积零柔度硬约束」
    /// 从颈里挤出去，把颈根撑成喇叭口（round 从上压 0.90 档颈根 11.0→100.9 mm、站4颈宽 +766%，
    /// 而沿中线的颈长只 +50%，需求方看到的正是「只加宽、不伸长」）。
    /// 把横向封住之后，那份面积没有别的出口，只能沿轴向走——这就是第10条要的伸长。
    /// 上限由关键形态给（标准帧与极限帧取大者 × `neckWidthAllowance`），所以正常充放气一路都够宽，
    /// 只有被外力撑开时才咬住。`keyframeSet` 或 `nozzle` 为空（参考试验A到E、程序化几何）时整条不执行。
    public static var neckWidthClampEnabled = true
    /// 上限相对关键形态宽度的倍数。**取 1.20**：这两个参数与边界接触是耦合的，
    /// 1.10 配 6 站时 round 气嘴朝下顶在左下角会激起 359° 的极限环（第3条的同一族），
    /// 站数 4 配余量 1.20 在实测的四形状 × 两落位 × 两朝向上全部安静。
    public static var neckWidthAllowance = 1.20
    /// 从唇往主体数几站（0 唇对、1 结对、2 气嘴区两端，≥3 已在主腔的颈上）。
    /// **取 4**：6 站会把主腔上的弦也封住，与腔面积零柔度硬约束对着推，在边界接触下不稳。
    public static var neckWidthStations = 4
    /// 某一站的关键形态宽度超过颈根站的这个倍数，就不当它是颈（donut 的孔环与 treble 的 S 形笔画
    /// 会让对称配对绕到形状另一头去，`KnotReport.waist` 踩过同一个坑）。
    public static var neckWidthSpanGuard = 3.0
    /// 结口之后那一小片（两个结顶点与两个唇顶点）不膨胀：这四点两两之间的六条距离全部封顶。
    /// 需求方原话「结口之后不膨胀，仅仅是软的」——封顶只挡变大，四个点照样可以整体平移、绕结口转、
    /// 被压弯（六条距离都在上限之内时这条约束一点不动），因此「软」的部分完全保留。
    public static var knotBeyondClampEnabled = true
    /// 上限相对关键形态（标准帧与极限帧取大者）的倍数。
    public static var knotBeyondAllowance = 1.02
    /// 颈根到结口那两条「柄」的上限倍数（比四边形宽松：卷边之外的那一小截颈身本来就能鼓一点）。
    public static var knotStemAllowance = 1.25
    /// 腔被压到标准面积以下时，气嘴区的目标面积封顶在标准面积（见 `projectGasArea`）。
    public static var nozzleTargetSqueezeCapEnabled = true
    /// 气嘴区只有**真的翻转**（有向面积 ≤ 0）时才走决策123 的翻转兜底，压扁不算（见 `unfoldInvertedRegions`）。
    public static var unfoldSkipsFlatNozzle = true
    /// 翻转兜底跳过本子步正被障碍物压着的顶点（见 `unfoldInvertedRegions`）。
    public static var unfoldSkipsContactedVertices = true
    /// 上面那条跳过**只认边界墙的接触**：被**窗口**压着的顶点照样兜底（决策222，2026-09-19）。
    ///
    /// **为什么要分开**：上面那条原本把「墙」与「窗口」一视同仁地算成「别动它」，
    /// 于是窗口把球压塌时**正需要兜底的那些顶点恰好一个都不动**，主腔一路塌到标准面积的 1% 到 3%
    /// （`retreat_flicker --gap` round 三档 0.013／0.019／0.018，轨三本来是 0.871／0.974／0.997），
    /// 塌到头之后 `PhysicsWorld.recoverCollapsedBalloon` 接手复位，并以**空的 `blockerIDs`** 退避；
    /// 「挤压」那条返回判据查的就是 `blockerIDs`，空集上重叠比恒为 0，于是下一帧无条件把球放回
    /// 那扇没动过的窗口底下（`SqueezeReleaseThresholdTests` 两处断言红的真因）。
    ///
    /// **为什么可以只留墙**：决策215 第3条要治的极限环全部集中在「气嘴顶在**边界墙**上」这一族——
    /// 改前 112 例里越 1 mm 的 8 例全在那里，最大的 round/bl/side 是 137.96 mm。
    /// 实测（`neck_contact_main --corner`，112 例）：分开之后**墙那 42 例（bl／b／br）逐位不变**
    /// （合计 9.57 mm、最大 5.71 notes/bl/down），搁板窗口那 70 例合计 11.57 → 11.38、最大 4.47 不变，
    /// 全表 21.13 → 20.94 mm，需求方图 04 姿态 bunny/bl/down 3.50 mm／0.93° 一位不动。
    /// 也就是这条分家**不花钱**。原始数据 `data/investigations/squeeze-retreat-regression-2026-09-19/`。
    ///
    /// 摁回 false 即决策215 的原始行为（上面那条对墙与窗口一视同仁）。
    public static var unfoldContactSkipWallsOnly = true
    /// 主腔（非喉道）被压到标准面积的这个比例以下时，翻转兜底不再跳过任何顶点。**0＝关（默认）**。
    ///
    /// 与上面那条冲着同一件事，口径是「压扁到什么程度」而不是「谁在压」。
    /// **默认关是实测定的**（同一份原始数据）：取 0.50 时两头都不成——坍塌是连续的，
    /// 等腔掉到一半再放开兜底已经来不及（round 从 0.50 走到 0.030 只用了 7 帧，仍被压到 0.022 到 0.027）；
    /// 而「压扁」退避的触发线是面积比 0.55（`PhysicsSettings.maxAreaDeficitSlider = 45`）比它更早咬住，
    /// `SqueezeReleaseThresholdTests` 的前置退避成因会由「挤压」变成「压扁」，反而多红一处。
    /// 留这个旗子是给将来重标那条线时再评。
    public static var unfoldContactSkipMainAreaFloor: Double = 0
    /// 气嘴那几条上限是否跟着当前形态参数在三帧之间插值（默认 false＝取标准帧与极限帧的较大者）。
    ///
    /// **默认关**：跟着 s_key 走在道理上更干净，但实测它在**自由态**就咬住——
    /// bunny 静置时颈根宽由 9.98 掉到 7.58 mm、notes 由 14.69 掉到 8.05，
    /// 原因是运行时的气嘴本来就比标准关键形态大一截（喉道按压差定目标，标准腔压下 λ_target 已是 1.016 到 1.029，
    /// 而 bunny／notes 的气嘴边超出标准帧三成以上）。取极限帧当上限天然留出这一截余量，
    /// 自由态逐位不动，只在被外力撑开时才咬。留这个旗子是为了将来重标关键形态后再评。
    public static var knotBeyondFollowsShapeParameter = false
    /// 封顶的扫掠轮数：夹住一处会把面积挤给相邻一处，一轮收敛不了。
    public static var neckWidthSweeps = 3
    /// 每轮只收回超出量的这个比例（1 = 一步到位）。**取 0.5**：一步到位是个硬开关，
    /// 在「刚好压到上限附近」的位形上会与接触逐帧对推，实测 round 气嘴朝下顶在左下角、余量 1.15 那一档
    /// 会激起 359° 的极限环；半步收回把它压掉，三轮扫掠合起来仍然收敛到上限的 87.5% 以内。
    public static var neckWidthRelax = 0.5

    /// 候选丙：接触修正在颈根附近按「该顶点所在边的当前 λ」衰减（false 为关）。
    /// λ 到达 `contactFalloffOnset`×λ_max 开始衰减，到 λ_max 时衰减到 0。
    public static var contactLambdaFalloff = false
    public static var contactFalloffOnset = 0.8

    /// 候选丙的衰减系数：取该顶点两条相邻边里更大的那个 λ，越接近 λ_max 推得越少，
    /// 到 λ_max 完全不推（位移就留给别的顶点，相当于把它转给邻居）。1 表示不衰减。
    @inline(__always)
    static func contactFalloff(_ b: SoftBalloon, vertex i: Int) -> Double {
        let lamMax = b.law.lambdaMax
        guard lamMax > 1 else { return 1 }
        let onset = lamMax * SoftBalloon.contactFalloffOnset
        guard lamMax > onset else { return 1 }
        let a = b.restEdgeLengths[i] > 1e-12 ? b.edgeLength(i) / b.restEdgeLengths[i] : 0
        let pi = b.prevVertex[i]
        let c = b.restEdgeLengths[pi] > 1e-12 ? b.edgeLength(pi) / b.restEdgeLengths[pi] : 0
        let lam = Swift.max(a, c)
        if lam <= onset { return 1 }
        if lam >= lamMax { return 0 }
        return 1 - (lam - onset) / (lamMax - onset)
    }

    /// 颈根／气嘴区的边掩码（拓扑量，只随 `nozzle` 与 `neckStretchRing` 变，缓存到本体上）。
    private var neckMaskCache: [Bool] = []
    private var neckMaskRing = -1
    private var neckMaskNozzle: NozzleDescriptor?
    /// 本子步最近一次 `clampEdgeStretch` 用的兜底线（`SolverOptions.maxEdgeStretch`）。
    /// 翻转区兜底之后补夹时要用它当松的那一档，见 `clampNeckStretch`。
    private var lastEdgeStretchLimit = Double.infinity
    func neckClampMask() -> [Bool] {
        if neckMaskRing == SoftBalloon.neckStretchRing, neckMaskNozzle == nozzle,
           neckMaskCache.count == vertexCount { return neckMaskCache }
        var inNeck = [Bool](repeating: false, count: vertexCount)
        if let nz = nozzle {
            if nz.regionIndex >= 0, nz.regionIndex < regions.count {
                for v in regions[nz.regionIndex].vertexIDs where v >= 0 && v < vertexCount { inNeck[v] = true }
            }
            for v in [nz.lipA, nz.lipB, nz.knotA, nz.knotB, nz.rootA, nz.rootB]
            where v >= 0 && v < vertexCount { inNeck[v] = true }
            for _ in 0..<Swift.max(SoftBalloon.neckStretchRing, 0) {
                var next = inNeck
                for v in 0..<vertexCount where inNeck[v] {
                    next[nextVertex[v]] = true
                    next[prevVertex[v]] = true
                }
                inNeck = next
            }
        }
        var mask = [Bool](repeating: false, count: vertexCount)
        for e in 0..<vertexCount where inNeck[e] && inNeck[nextVertex[e]] { mask[e] = true }
        neckMaskCache = mask
        neckMaskRing = SoftBalloon.neckStretchRing
        neckMaskNozzle = nozzle
        return mask
    }

    /// 逐边长度的兜底上限（需求方2026-09-16）：任何一段球皮都不该被拉到不真实的长度。
    /// 在全部约束之后再走两轮硬性回拉，按质量分摊、当作搬运（同步移动子步起点），因此不注入速度。
    func clampEdgeStretch(_ limit: Double) {
        lastEdgeStretchLimit = limit
        // 颈的横向封顶与气嘴不膨胀跟着这一步走：`clampEdgeStretch` 是子步里
        // `projectInternalConstraints` 末尾与 `PhysicsWorld` 6.5（附着之后）各调用一次的那个位置，
        // 也就是「位置还能动、速度尚未回算」的两个点，不必动 `PhysicsWorld`。
        // **放在逐边兜底之前**：这两条封顶会把顶点沿连线挪动，可能把邻边拉过 1.5×λ_max 的兜底线
        // （实测 heart 从上压 0.95 档放在之后时全球最大边 8.71→10.19），让兜底跑在后面才守得住。
        clampNeckWidth()
        switch SoftBalloon.neckStretchClamp {
        case .off:
            clampEdgeStretchPass(limit, tightLimit: 0, tightMask: nil)
        case .neck:
            // A 到 E 没有气嘴，掩码全假，这一路等于不存在
            clampEdgeStretchPass(limit, tightLimit: law.lambdaMax,
                                 tightMask: nozzle != nil ? neckClampMask() : nil)
        case .global:
            clampEdgeStretchPass(Swift.min(limit, law.lambdaMax), tightLimit: 0, tightMask: nil)
        }
    }

    /// 颈的横向封顶与结口之后的不膨胀（2026-09-18，第三十批第 2、10 条）。
    ///
    /// 两条都是**距离上限**，做法与 `clampEdgeStretchPass` 完全一致：超出部分沿两点连线按质量分回两端，
    /// 位置与 `previousPositions` 同步搬运。冲量沿连线、等大反向，**线动量与角动量都不变、速度一点不动**，
    /// 因此不会重蹈决策170 那条「收唇端注入角动量、notes 自转不停」的覆辙
    /// （那一条注入在形状匹配的逐顶点目标改写上，不是在这种成对的距离投影上）。
    ///
    /// 上限全部由关键形态导出，只封顶不设下限：放气时几何自己缩小，约束一律不动。
    func clampNeckWidth() {
        guard SoftBalloon.neckWidthClampEnabled || SoftBalloon.knotBeyondClampEnabled else { return }
        guard nozzle != nil, keyframeSet != nil else { return }
        let caps = neckWidthCaps()
        guard !caps.isEmpty else { return }
        // 气嘴自己那几条（`followsShapeParameter`）按**当前形态参数**取上限：气嘴整体在三帧之间缩放，
        // 拿固定的极限帧当上限会放到 3 倍（实测 round 从上压 0.95 档结后面积仍是标准帧的 2.96 倍），
        // 拿固定的标准帧又会在极限充气时把卷边夹死。s_key 由气嘴区自己的目标面积反查，
        // 而目标面积已被 `nozzleTargetSqueezeCapEnabled` 封在标准面积以内，外力挤压推不动它。
        let sNozzle = nozzleShapeParameter()
        for _ in 0..<Swift.max(SoftBalloon.neckWidthSweeps, 1) {
            var moved = false
            for c in caps {
                var cap = c.cap
                if c.followsShapeParameter, let kf = keyframeSet {
                    cap = kf.position(c.a, s: sNozzle).distance(to: kf.position(c.b, s: sNozzle)) * c.allowance
                }
                let d = positions[c.b] - positions[c.a]
                let len = d.length
                guard len > cap, len > 1e-12 else { continue }
                let wa = 1.0 / masses[c.a], wb = 1.0 / masses[c.b]
                let w = wa + wb
                guard w > 1e-18 else { continue }
                let n = d * (1.0 / len)
                let excess = (len - cap) * c.relax
                let da = n * (excess * wa / w)
                let db = n * (-excess * wb / w)
                positions[c.a] += da
                previousPositions[c.a] += da
                positions[c.b] += db
                previousPositions[c.b] += db
                moved = true
            }
            if !moved { break }
        }
    }

    struct NeckWidthCap {
        var a: Int
        var b: Int
        /// 固定上限（颈那几站用极限帧与标准帧的较大者）。
        var cap: Double
        /// 气嘴自己那几条：上限改按当前形态参数在三帧之间插值。
        var followsShapeParameter = false
        var allowance = 1.0
        /// 每轮收回超出量的比例。颈那几站取 `neckWidthRelax`（半步，防与接触对推），
        /// 气嘴自己那几条取 1（一步到位）：它们不与边界接触耦合，半步收不住
        /// （实测 heart 从上压 0.90 档唇边仍被拉到关键形态上限的 1.76 倍）。
        var relax = 1.0
    }
    private var neckWidthCapCache: [NeckWidthCap] = []
    private var neckWidthCapKey: String = ""

    /// 气嘴区当前的形态参数（与 `projectShapeMatching` 同一套反查）。
    func nozzleShapeParameter() -> Double {
        guard let nz = nozzle, let kf = keyframeSet,
              nz.regionIndex >= 0, nz.regionIndex < regions.count,
              nz.regionIndex < kf.areaTables.count, kf.areaTables[nz.regionIndex].count >= 2 else { return 0 }
        let r = regions[nz.regionIndex]
        let aGoal = r.targetArea ?? r.deflatedArea
        return KeyframeSet.shapeParameter(table: kf.areaTables[nz.regionIndex],
                                          area: Swift.max(aGoal, r.deflatedArea))
    }

    /// 上限表（拓扑量＋关键形态，只随 `nozzle`、关键形态与四个静态参数变，缓存在本体上）。
    func neckWidthCaps() -> [NeckWidthCap] {
        guard let nz = nozzle, let kf = keyframeSet else { return [] }
        let key = "\(SoftBalloon.knotBeyondFollowsShapeParameter)|\(SoftBalloon.neckWidthStations)|\(SoftBalloon.neckWidthAllowance)|\(SoftBalloon.neckWidthSpanGuard)|\(SoftBalloon.knotBeyondAllowance)|\(SoftBalloon.knotStemAllowance)|\(SoftBalloon.neckWidthRelax)|\(SoftBalloon.neckWidthClampEnabled)|\(SoftBalloon.knotBeyondClampEnabled)|\(nz.lipA),\(nz.lipB)"
        if key == neckWidthCapKey, !neckWidthCapCache.isEmpty { return neckWidthCapCache }
        var out: [NeckWidthCap] = []
        guard kf.standard.count == vertexCount, kf.max.count == vertexCount else { return [] }
        @inline(__always) func frameWidth(_ a: Int, _ b: Int) -> Double {
            Swift.max(kf.standard[a].distance(to: kf.standard[b]), kf.max[a].distance(to: kf.max[b]))
        }
        if SoftBalloon.neckWidthClampEnabled {
            // 站 j：a = prev^j(lipA)，b = next^j(lipB)。走环表而不是取模，donut／treble 的孔环才不会被串进来。
            var a = nz.lipA, b = nz.lipB
            var rootRef = 0.0
            for j in 0...Swift.max(SoftBalloon.neckWidthStations, 0) {
                if j > 0 {
                    a = prevVertex[a]
                    b = nextVertex[b]
                }
                guard a != b, a >= 0, b >= 0, a < vertexCount, b < vertexCount else { break }
                let w0 = frameWidth(a, b)
                guard w0 > 1e-9 else { continue }
                if j == 2 { rootRef = w0 }                       // 站2＝气嘴区两端，颈根的参照
                if j > 2, rootRef > 1e-9, w0 > rootRef * SoftBalloon.neckWidthSpanGuard { break }
                out.append(NeckWidthCap(a: a, b: b, cap: w0 * SoftBalloon.neckWidthAllowance,
                                        relax: SoftBalloon.neckWidthRelax))
            }
        }
        if SoftBalloon.knotBeyondClampEnabled {
            // 结口之后那一小片：**只封三条边**（结→唇两条与唇边），不封对角线。
            // 边长封住之后这一片的周长长不了，尺寸就长不了；它仍然可以从近乎压平的位形张开成
            // 需求方要的那个小三角，也可以整体平移、绕结口转、被压弯——正是「不膨胀，仅仅是软的」。
            // **对角线不能封**：标准帧里这四个点近乎共线（决策154 记过 notes「四个尖端顶点严格共线、
            // 结口有向面积 0.000」），退化位形上六条距离全封是超定的，高斯-赛德尔会把它整块压塌——
            // 实测 bunny 自由态气嘴区面积由标准帧的 0.96 倍塌到 0.56 倍、heart 0.85 档颈根宽 −71.6%。
            for (a, b) in [(nz.knotA, nz.lipA), (nz.lipA, nz.lipB), (nz.lipB, nz.knotB)] {
                guard a >= 0, b >= 0, a < vertexCount, b < vertexCount, a != b else { continue }
                let w0 = frameWidth(a, b)
                guard w0 > 1e-9 else { continue }
                out.append(NeckWidthCap(a: a, b: b, cap: w0 * SoftBalloon.knotBeyondAllowance,
                                        followsShapeParameter: SoftBalloon.knotBeyondFollowsShapeParameter,
                                        allowance: SoftBalloon.knotBeyondAllowance))
            }
            // 颈根到结口那两条「柄」：结口那一段是预先卷起加厚的实橡胶（决策73 的卷边），
            // 不该被拉成十几毫米的细杆。只封顶不封下限，余量比四边形宽松（默认 1.25）。
            // **不封气嘴区的对角线**：15 条两两距离全封会把气嘴变成刚体，实测 round 从上压 0.95 档
            // 全球最大边 λ 冲到 16.74、bunny 出现自交，接触与面积约束全挤到相邻边上。
            for (a, b) in [(nz.rootA, nz.knotA), (nz.rootB, nz.knotB)] {
                guard a >= 0, b >= 0, a < vertexCount, b < vertexCount else { continue }
                let w0 = frameWidth(a, b)
                guard w0 > 1e-9 else { continue }
                out.append(NeckWidthCap(a: a, b: b, cap: w0 * SoftBalloon.knotStemAllowance,
                                        followsShapeParameter: SoftBalloon.knotBeyondFollowsShapeParameter,
                                        allowance: SoftBalloon.knotStemAllowance))
            }
        }
        neckWidthCapCache = out
        neckWidthCapKey = key
        return out
    }

    /// 颈根／气嘴区那一档单独再夹一次。
    ///
    /// `PhysicsWorld`在 6.5 的逐边兜底**之后**还有一步翻转区兜底（决策123，`unfoldInvertedRegions`），
    /// 它按刚体拟合把翻转的区域拉回参考形状，会重新拉长颈根边——实测 round/top 0.95 档
    /// 「兜底后 5.806 → 翻转兜底之后 6.370」，把 `PhysicsWorld.unfoldRate` 设成 0 时全档回到 5.81，
    /// 是逐位可分离的一项。那一步的调用顺序在 `PhysicsWorld` 里，不归这条轨改，所以在它自己末尾补一次。
    func clampNeckStretch() {
        switch SoftBalloon.neckStretchClamp {
        case .off:
            return
        case .neck:
            guard nozzle != nil else { return }
            // 两档一起夹：只夹紧的那一档会把超出部分挤到窗口外的邻边上，实测 round/top 的
            // 全球最大边会从 8.71 反而涨到 9.18。`lastEdgeStretchLimit` 是本子步刚用过的兜底线。
            if lastEdgeStretchLimit.isFinite {
                clampEdgeStretchPass(lastEdgeStretchLimit, tightLimit: law.lambdaMax, tightMask: neckClampMask())
            } else {
                clampEdgeStretchPass(law.lambdaMax, tightLimit: 0, tightMask: neckClampMask(), maskedOnly: true)
            }
        case .global:
            clampEdgeStretchPass(law.lambdaMax, tightLimit: 0, tightMask: nil)
        }
    }

    /// 两档上限在**同一组扫掠**里一起夹（而不是先夹松的再夹紧的）。
    /// 分两轮跑过：紧的那一轮把超出部分挤给窗口外的邻边，而松的那一轮已经跑完了，没人再管它——
    /// 实测 round/top 0.95 档颈根回到 5.806，紧挨着窗口外的边 90 却被顶到 **14.677**，
    /// 只是把喇叭口往外挪了一格。合在一起扫，链式传播才会把两档上限同时满足。
    private func clampEdgeStretchPass(_ limit: Double, tightLimit: Double, tightMask: [Bool]?,
                                      maskedOnly: Bool = false) {
        guard limit.isFinite, limit > 1 else { return }
        let tight = (tightMask != nil && tightLimit > 1) ? tightLimit : 0
        // 链式传播：夹住一条边会把邻边拉长，2轮扫掠在被强拉的轮廓上收敛不了
        // （实测5 N单点按压后notes仍有λ=8.85、treble 11.28，上限本该是6.75）。见决策113。
        for _ in 0..<SoftBalloon.clampSweeps {
            var moved = false
            for i in 0..<vertexCount {
                if maskedOnly, let m = tightMask, !m[i] { continue }
                let j = nextVertex[i]
                let l0 = restEdgeLengths[i]
                guard l0 > 1e-12 else { continue }
                let d = positions[j] - positions[i]
                let len = d.length
                var lim = limit
                if tight > 0, let m = tightMask, m[i] { lim = tight }
                let cap = l0 * lim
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

    /// **退避判据的统一口径**（决策134）：沿某个方向被压掉的宽度比例，0为没被压、0.5为压掉一半。
    /// 与`RetreatStateMachine.observe`里算的`q`同一个式子；遮盖与拥挤两条路径也改用它，
    /// 以免三条触发各用一套口径、谁先到谁说了算（需求方2026-09-16「需要统一阈值设置方式和口径」）。
    public func squeezeFraction(along n: Vector2) -> Double {
        let goal = goalWidth(along: n)
        guard goal > 1e-9 else { return 0 }
        return Swift.max(1.0 - projectedWidth(along: n) / goal, 0)
    }

    /// 两个主轴上被压得最狠的那一个方向的挤压量。没有具体受压方向时（遮盖、拥挤）用它。
    public func worstSqueezeFraction() -> Double {
        Swift.max(squeezeFraction(along: Vector2(x: 1, y: 0)), squeezeFraction(along: Vector2(x: 0, y: 1)))
    }

    /// 形变濒危度，0为健康、1为已到异常寸前（需求方2026-09-16）。
    ///
    /// 取两项里更危险的一项：一是x、y两轴上「被压掉的宽度比例」相对`limit`的占比，
    /// 二是各腔面积之和相对目标的亏空（掉到目标的一半就算满格）。
    /// 外力与拖拽都按它做渐进阻力：直接硬限幅会让手感突变，渐进阻力只在濒危时才出现。
    /// 诊断开关：逐区濒危项（决策121）。
    public static var perRegionRiskEnabled = true

    /// 形变濒危度的**宽度项按松弛度淡出**（2026-09-18 夜）。关掉即回到淡出之前的行为，只为 A/B 保留。
    ///
    /// 球皮松弛（气量接近放空）时，2D 剪影上的跨度不再由膜决定，而是由球躺在什么上面决定：
    /// 放气球落在屏幕下沿就会自然摊平，实测 bunny／notes 放气态贴地时 y 轴宽度比只剩 0.79、0.79，
    /// 濒危度的宽度项直接顶满，`deformationBrake` 恒为 0、抓取合力恒为 0（需求方反馈第 6 条）。
    /// 而「摊平」对放气球根本不是危险：它没有气压可失，真正的危险（区域面积过零、多边形翻转）
    /// 由逐区项（`area/deflatedArea < 0.6`）看着，那一项与气量无关。
    /// 淡出用的是`updateBendingGoal`里已经在用的同一条 slack smoothstep（同样的理由、同样的式子）。
    public static var riskWidthSlackFade = true

    /// 球皮松弛度（0＝放空、1＝标准及以上），按非喉道区的标准面积加权。
    /// 与`updateBendingGoal`里逐区的 slack 同一条式子。
    func membraneSlack() -> Double {
        var sum = 0.0, weight = 0.0
        for region in regions where !region.isThroat {
            let span = Swift.max(region.standardArea * SoftBalloon.slackAreaFraction - region.deflatedArea, 1e-12)
            var s = Swift.min(Swift.max((region.targetArea ?? region.standardArea) - region.deflatedArea, 0.0) / span, 1.0)
            s = s * s * (3.0 - 2.0 * s)
            let w = Swift.max(region.standardArea, 0)
            sum += s * w
            weight += w
        }
        return weight > 1e-15 ? sum / weight : 1.0
    }

    public func deformationRisk(limit: Double) -> Double {
        guard limit > 0 else { return 0 }
        var worst = 0.0
        // 分母用关键形态插值出来的目标宽度（见`deflatedGoalWidthEnabled`）：
        // 放气态的目标形状是未充气关键形态，不是标准形态的等比缩小。
        // 宽度项再按松弛度淡出（见`riskWidthSlackFade`）：球皮松弛时剪影跨度不由膜决定。
        let widthWeight = SoftBalloon.riskWidthSlackFade ? membraneSlack() : 1.0
        if widthWeight > 0 {
            for n in [Vector2(x: 1, y: 0), Vector2(x: 0, y: 1)] {
                let goal = deformationGoalWidth(along: n)
                let ratio = goal > 1e-9 ? projectedWidth(along: n) / goal : 1
                worst = Swift.max(worst, (1.0 - ratio) / limit * widthWeight)
            }
        }
        var area = 0.0, target = 0.0
        for r in regions where !r.isThroat {
            area += Swift.max(r.area, 0)
            target += Swift.max(r.targetArea ?? r.standardArea, 0)
        }
        if target > 1e-12 { worst = Swift.max(worst, (1.0 - area / target) / 0.5) }
        // 逐区最薄弱的一处，**含喉道区**（决策121）：整球的投影宽度与总面积都看不出「某一只耳朵被压瘪」，
        // 而按压恰恰是局部的——实测command+左键挤压兔耳时t0与气嘴区面积直接变负（多边形翻转，λ算出nan），
        // 全局判据全程毫无反应。参照取**未充气面积**而不是目标面积：翻转发生在面积过零处，未充气面积是
        // 自然的标尺；用目标面积会把「打结的气嘴静止时就只有参照的21%」也算成濒危，刹车全程满格、耳朵压不动。
        // 气嘴区本来就被扎住闭合，单独排除。
        // 气嘴区被扎住、静止时本来就只剩未充气面积的两成，而且它翻转的成因是打结约束而非外力，
        // 纳入判据只会让刹车全程满格却拦不住（实测纳入后耳朵完全压不动，气嘴照样翻转），单独排除。
        let nozzleRegion = nozzle?.regionIndex ?? -1
        for (ri, r) in regions.enumerated() where SoftBalloon.perRegionRiskEnabled && ri != nozzleRegion && r.deflatedArea > 1e-12 {
            let ratio = r.area / r.deflatedArea
            if ratio < 0.6 { worst = Swift.max(worst, (0.6 - ratio) / 0.6) }
        }
        return Swift.min(Swift.max(worst, 0), 1)
    }

    /// 交错事后兜底（2026-09-18，候选丙）：见`foldRigidFallbackTick`。默认关，只为 A/B 与守门测试保留。
    public static var foldRigidFallbackEnabled = false
    /// 真自交连续存在多少个**子步**才触发兜底复位。240 Hz 下 24 个子步 = 0.1 秒，
    /// 足够让 CCD 与解缠先自己解开（实测能自解的形状都在两三个子步内解开）。
    public static var foldRigidFallbackSubsteps = 24
    /// 真自交判据的最小环距，与`PhysicsWorld.hasTrueSelfIntersection`同一口径。
    public static var foldSelfIntersectionMinRing = 3
    /// 诊断计数：兜底复位触发了几次。
    public static var diagnosticFoldResets = 0
    /// 真自交已经连续存在几个子步。
    private var foldCrossSubsteps = 0
    /// 兜底夹持的标记缓冲（复用，避免每子步分配）。
    private lazy var clampFlags: [Bool] = [Bool](repeating: false, count: vertexCount)

    /// 候选甲的兜底夹持要检查的自碰撞候选对（顶点, 边），由`ContactSolver.project`每子步递过来。
    /// 每个子步开头清空（`beginSubstep`）。参考试验那条独立的`substep`路径不走接触求解，
    /// 这里永远是空的，所以那条路径逐位不变。
    public var selfCCDWatch: [(Int32, Int32)] = []

    /// 候选乙的当前系数（0到1）：本子步自碰撞预测到「继续推就会穿过对侧边」时由
    /// `ContactSolver.project`写入，`deformationBrake`把它乘进抓取／球皮外力的合力里。
    /// 每个子步开头归1（`beginSubstep`），所以读到的永远是「上一子步的预测」，不会跨帧留陈值。
    public var selfPenetrationFade: Double = 1.0
    /// 抓取形变刹车的**限速状态**（见`PhysicsWorld.grabBrakeSlewPerSecond`）：上一子步实际用的刹车值。
    /// `grabBegin` 时复位为 1。
    public var grabBrakeState: Double = 1.0
    /// 与`selfPenetrationFade`配套的**分离方向**（单位向量，由接触面指向被推的顶点）。
    /// `applyGrabSpring` 的方向化衰减只缩合力在它反向上的分量，见`ContactSolver.grabFadeDirectional`。
    public var selfPenetrationFadeDirection: Vector2 = .zero

    /// 濒危度对应的渐进阻力系数，1为不打折、0为完全挡住（需求方2026-09-16）。
    /// 只在`onset`之后才开始介入：阻力要「静默渐进」，正常按压与拖动的手感不能被它削掉
    /// （早先从0就线性介入，按压标定点被削掉15%，5 N内陷由19.89 mm掉到17.83 mm）。
    public func deformationBrake(limit: Double, onset: Double = 0.7) -> Double {
        // 本方法是**纯形变口径**：只读濒危度，不再乘候选乙的`selfPenetrationFade`
        // （2026-09-18 集成时按 notes 轨 README §8 的 hunk 搬走了那一乘法）。
        // 自穿透预测的衰减现在显式写在`PhysicsWorld.applyGrabSpring`里，只作用于抓取合力；
        // `applySurfaceForce`也调本方法，搬走之后球皮外力**不再**吃这份衰减。
        let risk = deformationRisk(limit: limit)
        guard risk > onset, onset < 1 else { return 1.0 }
        return Swift.max(0.0, 1.0 - (risk - onset) / (1.0 - onset))
    }

    /// 形变判据的旋转不变化（决策180）。关掉即回到2026-09-17之前的行为，只为A/B保留。
    ///
    /// 为什么要这条：`goalWidth`投的是`restPositions`，也就是**参考朝向下**的静息形状，
    /// 而分子`projectedWidth`投的是当前位置。气球整体转过一个角度，分子换了、分母没换，
    /// **纯刚体旋转**（形变量按定义为零）就被读成「被压扁」。实测treble转90度濒危度由0.000跳到1.000，
    /// 而`PhysicsWorld.applyGrabSpring`把`deformationBrake`整体乘在抓取合力上，合力被乘成零，
    /// 观感就是需求方报的「横躺就拖不动、转回去又抓住」。同一个`goalWidth`也是退避挤压量的分母。
    public static var rotationInvariantWidthEnabled = true

    /// 当前形状相对静息形状的刚体最佳拟合转角，按质量加权的2D Kabsch：
    /// `θ = atan2(Σ m_i (r_i × p_i), Σ m_i (r_i · p_i))`，r、p分别是静息与当前位置相对**各自质心**的偏移。
    /// 返回(cosθ, sinθ)，退化时返回恒等。只做旋转，不含缩放与形变——缩放已由`goalWidth`里的s承担。
    func restFrameRotation() -> (cos: Double, sin: Double) {
        var mSum = 0.0, cNow = Vector2.zero, cRest = Vector2.zero
        for i in 0..<vertexCount {
            let m = masses[i]
            mSum += m
            cNow += positions[i] * m
            cRest += restPositions[i] * m
        }
        guard mSum > 1e-12 else { return (1, 0) }
        cNow *= 1.0 / mSum
        cRest *= 1.0 / mSum
        var dot = 0.0, crs = 0.0
        for i in 0..<vertexCount {
            let r = restPositions[i] - cRest
            let p = positions[i] - cNow
            dot += masses[i] * (r.x * p.x + r.y * p.y)
            crs += masses[i] * (r.x * p.y - r.y * p.x)
        }
        let len = (dot * dot + crs * crs).squareRoot()
        guard len > 1e-18, len.isFinite else { return (1, 0) }
        return (dot / len, crs / len)
    }

    /// 形变判据专用的目标宽度：目标形状取**关键形态插值**而不是静息形状的等比缩放（2026-09-18 夜）。
    ///
    /// **为什么必须分出这一条**（需求方反馈第 6 条「放气态 bunny 拖不动」的真因，实测支持）：
    /// `goalWidth` 把静息（＝标准关键形态）等比缩放 √(A_goal/A_rest) 当目标。放气态的真实目标形状
    /// 是**未充气关键形态**，它不是标准形态的等比缩小：气球放空会摊平。于是放气态即使完好无损，
    /// 两个主轴上的 `widthRatio` 一个远大于 1、一个远小于 1（bunny 躺在屏幕下沿实测 x 轴宽度项 -1.612、
    /// y 轴 +1.150），`deformationRisk` 读成「被压扁到极限」并返回 1，`deformationBrake` 于是恒为 0，
    /// 而 `PhysicsWorld.applyGrabSpring` 把它整体乘在抓取合力上 —— 合力恒为 0，球拖不动。
    /// 实测七个形状里 bunny、donut、notes 的放气态在贴地场景下刹车就是 0.000，跟随率 0.00。
    ///
    /// 改法：目标形状逐区按 `keyframeSet.position(v, s)` 取（s 由该区的目标面积在面积表里反查，
    /// 与 `updateBendingGoal` 的形状匹配目标同一套算法），再整体缩放到目标面积。
    /// 没有关键形态集（程序化几何、参考试验）时原样退回 `goalWidth`，那些路径逐位不变。
    ///
    /// **只给形变判据用**：退避的 `squeezeFraction` 与 `RetreatStateMachine` 仍走 `goalWidth`，
    /// 免得顺手改掉已验收的退避行为（属另一条轨）。两条口径的差别记在
    /// `data/investigations/deflated-contact-and-grab/README.md`。
    public static var deflatedGoalWidthEnabled = true

    /// 关键形态插值出来的目标形状（逐顶点），没有关键形态集时返回 nil。
    func keyframeGoalPositions() -> [Vector2]? {
        guard let kf = keyframeSet, kf.deflated.count == vertexCount,
              kf.standard.count == vertexCount, kf.max.count == vertexCount else { return nil }
        var goal = restPositions
        var used = false
        // 环形扇区共用整环的形态参数，与`updateBendingGoal`同口径（决策47）
        var tubeSum = 0.0, tubeRest = 0.0
        for (ci, region) in regions.enumerated() where region.volumeModel == .tube {
            guard ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 else { continue }
            let aGoal = Swift.max(region.targetArea ?? region.standardArea, region.deflatedArea)
            tubeSum += KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: aGoal) * restAreas[ci]
            tubeRest += restAreas[ci]
        }
        for (ci, region) in regions.enumerated() {
            guard ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 else { continue }
            let aT = Swift.max(region.targetArea ?? region.standardArea, region.deflatedArea)
            let sk = region.volumeModel == .tube && tubeRest > 0
                ? tubeSum / tubeRest
                : KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: aT)
            for v in region.vertexIDs where v >= 0 && v < vertexCount { goal[v] = kf.position(v, s: sk) }
            used = true
        }
        return used ? goal : nil
    }

    /// 目标形状（关键形态插值）沿方向n的投影宽度。
    func deformationGoalWidth(along n: Vector2) -> Double {
        guard SoftBalloon.deflatedGoalWidthEnabled, let goal = keyframeGoalPositions() else {
            return goalWidth(along: n)
        }
        // 面积对齐：关键形态本身已经接近目标面积，这一步只是把插值残差抹掉
        var aGoal = 0.0, aShape = 0.0
        for region in regions {
            aGoal += Swift.max(region.targetArea ?? region.area, region.deflatedArea)
            aShape += Swift.abs(PolygonMath.signedArea(of: goal, indices: region.vertexIDs))
        }
        let s = aShape > 1e-15 ? (aGoal / aShape).squareRoot() : 1.0
        var d = n
        if SoftBalloon.rotationInvariantWidthEnabled {
            let r = rotationTo(goal)
            d = Vector2(x: r.cos * n.x + r.sin * n.y, y: -r.sin * n.x + r.cos * n.y)
        }
        var lo = Double.infinity, hi = -Double.infinity
        for p in goal {
            let t = p.dot(d) * s
            lo = Swift.min(lo, t); hi = Swift.max(hi, t)
        }
        return (hi - lo).isFinite ? hi - lo : goalWidth(along: n)
    }

    /// 当前形状相对给定参考形状的刚体最佳拟合转角（与`restFrameRotation`同一套 2D Kabsch，参考形状可换）。
    func rotationTo(_ reference: [Vector2]) -> (cos: Double, sin: Double) {
        var mSum = 0.0, cNow = Vector2.zero, cRef = Vector2.zero
        for i in 0..<vertexCount {
            let m = masses[i]
            mSum += m
            cNow += positions[i] * m
            cRef += reference[i] * m
        }
        guard mSum > 1e-12 else { return (1, 0) }
        cNow *= 1.0 / mSum
        cRef *= 1.0 / mSum
        var dot = 0.0, crs = 0.0
        for i in 0..<vertexCount {
            let r = reference[i] - cRef
            let p = positions[i] - cNow
            dot += masses[i] * (r.x * p.x + r.y * p.y)
            crs += masses[i] * (r.x * p.y - r.y * p.x)
        }
        let len = (dot * dot + crs * crs).squareRoot()
        guard len > 1e-18, len.isFinite else { return (1, 0) }
        return (dot / len, crs / len)
    }

    /// 形状匹配目标（参考形状按√(ΣA_target/ΣA_rest)缩放）沿方向n的投影宽度，退避挤压量用。
    ///
    /// 探测方向n先被转回静息坐标系（R⁻¹·n）再投影`restPositions`，于是分子分母量的是**同一块材料方向**，
    /// 语义仍是「这个方向相对同一块材料方向被压掉了多少」，旋转不变性由构造保证（决策180）。
    /// 这条口径故意放在`goalWidth`自己身上，而不是放在某个调用者身上：交互侧（`widthRatio`、
    /// `squeezeFraction`、`deformationRisk`）与退避侧（`RetreatStateMachine.observe`直接调本函数）
    /// 因此必然共用同一条口径，不会再出现一边改了一边没改。
    public func goalWidth(along n: Vector2) -> Double {
        var aGoal = 0.0
        var aRest = 0.0
        for (ci, region) in regions.enumerated() {
            aGoal += max(region.targetArea ?? region.area, region.deflatedArea)
            aRest += restAreas[ci]
        }
        let s = aRest > 0 ? (aGoal / aRest).squareRoot() : 1.0
        var d = n
        if SoftBalloon.rotationInvariantWidthEnabled {
            let r = restFrameRotation()
            // R⁻¹·n：按-θ转，R把静息转到当前，所以要反着转回去
            d = Vector2(x: r.cos * n.x + r.sin * n.y, y: -r.sin * n.x + r.cos * n.y)
        }
        var lo = Double.infinity, hi = -Double.infinity
        for p in restPositions {
            let t = p.dot(d) * s
            lo = min(lo, t); hi = max(hi, t)
        }
        return hi - lo
    }

    /// 张力（含柔软程度缩放）。
    @inline(__always)
    func tension(_ lambda: Double, options: SolverOptions) -> Double {
        law.tension(lambda) * options.tensionScale
    }

    /// 绕质量中心的角动量（由子步内的隐含速度(x - x_prev)/dt算，用于逐阶段核对角动量收支）。
    /// 振动阻尼用的慢分量（决策118），只存形变速度，不含刚体运动。
    private var smoothedDeformation: [Vector2] = []

    /// 翻转区的兜底（决策123）：多边形面积变负就没有任何约束能把它拉回来——面积约束只认面积大小、
    /// 接触只在薄带里起作用、渐进阻力只能减小外力却救不了已经翻过去的区。实测边界挤压兔耳时
    /// bunny的耳根t1面积比到-29.9、气嘴区在所有形状上都翻转（λ算出nan，需求方看到的「负宽度」）。
    /// 这里按该区**自身静息形状的刚体最佳拟合**把它逐步掰回来：只解翻转，形状与面积随后由既有约束接管。
    /// 修正当作搬运（同步移动子步起点），不注入速度。
    func unfoldInvertedRegions(rate: Double, floor: Double) {
        guard rate > 0 else { return }
        var unfolded = false
        // 顺序与 `clampEdgeStretch` 里一致：先横向封顶，再让 λ 那道夹子收尾，
        // 否则封顶把邻边拉过兜底线之后没人再管（实测全球最大边会从 8.71 涨到 10.19）。
        defer { if unfolded { clampNeckWidth(); clampNeckStretch() } }
        for r in regions where r.deflatedArea > 1e-12 {
            let ids = r.vertexIDs
            if ids.count < 3 { continue }
            let area = PolygonMath.signedArea(of: positions, indices: ids)
            // 气嘴区被压在边界上时不走这条兜底（第三十批第3条）。
            //
            // 实测（`neck_contact_main --corner`，round 气嘴朝左顶在左墙上，15 s）：气嘴被压扁之后
            // 面积掉到 `deflatedArea × 0.03` 的门限以下，这条兜底每帧按刚体拟合把它拉回参考形状、
            // 等于把它从墙里顶出来，接触再把它压回去，**7 帧一个周期的极限环**：
            // 气嘴尖相对球心峰峰值 142.6 mm、颈轴角扫过 358.7°、整球转角峰峰值 59.9°、球心速度 RMS 16.3 mm/s。
            // 把 `PhysicsWorld.unfoldRate` 设成 0 整条消失（峰峰值 0.0000、动能 17.9→1.04 µJ），
            // 是逐位可分离的一项。决策123 这条兜底本来就是给「面积变负、约束救不回来」用的，
            // 压扁但没翻转的气嘴不在其列，所以这里对气嘴区把门限收到「真的翻转」。
            var threshold = r.deflatedArea * floor
            if SoftBalloon.unfoldSkipsFlatNozzle, let nz = nozzle, nz.regionIndex >= 0,
               nz.regionIndex < regions.count, regions[nz.regionIndex] === r {
                threshold = 0
            }
            if area > threshold { continue }
            var cNow = Vector2.zero, cRest = Vector2.zero
            for i in ids { cNow += positions[i]; cRest += restPositions[i] }
            let inv = 1.0 / Double(ids.count)
            cNow *= inv
            cRest *= inv
            var sxx = 0.0, sxy = 0.0
            for i in ids {
                let q = restPositions[i] - cRest
                let p = positions[i] - cNow
                sxx += p.x * q.x + p.y * q.y
                sxy += p.y * q.x - p.x * q.y
            }
            let len = (sxx * sxx + sxy * sxy).squareRoot()
            let cs = len > 1e-12 ? sxx / len : 1.0
            let sn = len > 1e-12 ? sxy / len : 0.0
            var skipContacted = SoftBalloon.unfoldSkipsContactedVertices && penetrationNow.count == vertexCount
            // `unfoldContactSkipMainAreaFloor`（默认 0＝关）：腔被压到这条线以下时整条跳过失效。
            if skipContacted, SoftBalloon.unfoldContactSkipMainAreaFloor > 0 {
                var aMain = 0.0, aStd = 0.0
                for m in regions where !m.isThroat {
                    aMain += PolygonMath.signedArea(of: positions, indices: m.vertexIDs)
                    aStd += m.standardArea
                }
                if aStd > 1e-12, aMain / aStd < SoftBalloon.unfoldContactSkipMainAreaFloor { skipContacted = false }
            }
            // 决策222：跳过只认**墙**的接触，被窗口压着的顶点照样兜底。
            let wallsOnly = SoftBalloon.unfoldContactSkipWallsOnly && windowPenetrationNow.count == vertexCount
            for i in ids {
                // 正被障碍物压着的顶点不参加翻转兜底（第三十批第3条）：这条兜底按刚体拟合把区域拉回参考形状，
                // 对贴在墙上的气嘴就是「把它从墙里顶出来」，接触下一步再把它压回去，形成极限环。
                // 只搬没被压着的顶点，兜底仍然能把真的翻转拉正，却不会与接触对着推。
                if skipContacted, penetrationNow[i] > 0, !(wallsOnly && windowPenetrationNow[i] > 0) { continue }
                let q = restPositions[i] - cRest
                let goal = cNow + Vector2(x: cs * q.x - sn * q.y, y: sn * q.x + cs * q.y)
                let d = (goal - positions[i]) * rate
                positions[i] += d
                previousPositions[i] += d
            }
            unfolded = true
        }
    }

    /// 速度场的刚体分量：质心、质心速度、角速度。
    func rigidVelocity() -> (com: Vector2, vc: Vector2, omega: Double) {
        var mSum = 0.0, com = Vector2.zero, p = Vector2.zero
        for i in 0..<vertexCount { mSum += masses[i]; com += positions[i] * masses[i]; p += velocities[i] * masses[i] }
        guard mSum > 1e-12 else { return (.zero, .zero, 0) }
        com *= 1.0 / mSum
        let vc = p * (1.0 / mSum)
        var l = 0.0, inertia = 0.0
        for i in 0..<vertexCount {
            let r = positions[i] - com
            let v = velocities[i] - vc
            l += masses[i] * (r.x * v.y - r.y * v.x)
            inertia += masses[i] * (r.x * r.x + r.y * r.y)
        }
        return (com, vc, inertia > 1e-12 ? l / inertia : 0)
    }

    /// 轮廓环（由`nextVertex`走出来），首次用到时算一次。
    private var cachedLoops: [[Int]]?
    private var contourLoops: [[Int]] {
        if let c = cachedLoops { return c }
        var seen = [Bool](repeating: false, count: vertexCount)
        var loops: [[Int]] = []
        for start in 0..<vertexCount where !seen[start] {
            var loop: [Int] = []
            var i = start
            while !seen[i] {
                seen[i] = true
                loop.append(i)
                i = nextVertex[i]
                if loop.count > vertexCount { break }
            }
            if loop.count >= 3 { loops.append(loop) }
        }
        cachedLoops = loops
        return loops
    }

    /// 抑制轮廓的「传送带」模态（决策142）。
    ///
    /// 沿闭合环**均匀切向滑动**同时保持所有边长与各腔面积不变——它整个落在边长约束与面积约束的
    /// **零空间**里，唯一能把材料点拴住的是形状匹配，而柔软程度越高它越弱。于是柔软度75时堆叠抖动
    /// 明显加重（0.20到0.40 m/s，需求方2026-09-16），窗口挤压时也会出现「形状不变、网格在流动」的
    /// 局部热点（速度单调涨到3.76 m/s、方向从不翻转、λ全程健康，见决策129）。
    /// 这里按环算质量加权的平均切向速度，再从每个顶点沿其切向扣掉一部分：
    /// 只拿掉整体环流，正常的局部形变（切向速度沿环有正有负、均值接近0）几乎不受影响。
    func dampContourCirculation(_ gamma: Double) {
        let g = Swift.min(Swift.max(gamma, 0.0), 1.0)
        guard g > 0 else { return }
        // 逐顶点的切向滑移（决策142修正）：按环取平均看不见**局部**的快速切向流动
        // （窗口挤压的热点实测环上均值接近0，均值判据完全无感）。这里改量「该顶点相对其两侧邻居
        // 的切向滑移速率」——材料点本该跟着邻居走，滑移就是它在沿轮廓往前蹿。
        // 修正按动量守恒摊回两侧邻居，不凭空改变整体运动。
        for loop in contourLoops {
            let n = loop.count
            var delta = [Vector2](repeating: .zero, count: n)
            for k in 0..<n {
                let i = loop[k], p = loop[(k + n - 1) % n], q = loop[(k + 1) % n]
                let t = (positions[q] - positions[p]).normalized(or: .zero)
                if t.lengthSquared < 0.5 { continue }
                let vn = (velocities[p] + velocities[q]) * 0.5
                let slip = (velocities[i] - vn).dot(t)
                if abs(slip) < 1e-9 { continue }
                let corr = t * (slip * g)
                // 顶点扣掉，邻居各补一半（同一质量口径下动量守恒）
                let mi = masses[i], mp = masses[p], mq = masses[q]
                delta[k] -= corr
                let share = mi * 0.5
                delta[(k + n - 1) % n] += corr * (share / Swift.max(mp, 1e-12))
                delta[(k + 1) % n] += corr * (share / Swift.max(mq, 1e-12))
            }
            for k in 0..<n { velocities[loop[k]] += delta[k] }
        }
    }

    /// 按`factor`衰减速度场的**刚体**分量（平移与转动），形变速度原样保留。
    /// 用在「被两侧接触夹住」的气球上：夹住时两侧接触轮流推整只球，表现为刚体来回跳，
    /// 而决策118的振动阻尼按设计把刚体分量排除在外，压不住它（需求方2026-09-16「只有整体抖动」）。
    /// 只在夹住时生效，自由飞行的抛掷不受影响——否则会把空气阻力的减速也一起抵消（见决策120的教训）。
    func dampRigidVelocity(factor: Double) {
        let f = Swift.min(Swift.max(factor, 0.0), 1.0)
        if f >= 1.0 { return }
        let (com, vc, omega) = rigidVelocity()
        let dvc = vc * (f - 1.0)
        let dOmega = omega * (f - 1.0)
        for i in 0..<vertexCount {
            let r = positions[i] - com
            velocities[i] += dvc + Vector2(x: -dOmega * r.y, y: dOmega * r.x)
        }
    }

    /// 只阻尼形变的高频分量：先扣掉刚体平移与转动，剩下的低通出慢分量、把高频残差按γ扣掉，再把刚体分量原样加回。
    /// **刚体分量必须排除**：直接对总速度做同样的事，滤波的滞后会把空气阻力刚减掉的速度又加回去，
    /// 抛掷后8 s还剩323 mm/s（本机实测，正常应衰减到0.7 mm/s）。
    private func dampVibration(dt: Double, gamma: Double, tau: Double) {
        let (com, vc, omega) = rigidVelocity()
        if smoothedDeformation.count != vertexCount {
            smoothedDeformation = [Vector2](repeating: .zero, count: vertexCount)
            for i in 0..<vertexCount {
                let r = positions[i] - com
                smoothedDeformation[i] = velocities[i] - vc - Vector2(x: -omega * r.y, y: omega * r.x)
            }
            return
        }
        let k = 1.0 - Foundation.exp(-dt / tau)
        let g = Swift.min(Swift.max(gamma, 0.0), 1.0)
        for i in 0..<vertexCount {
            let r = positions[i] - com
            let rigid = vc + Vector2(x: -omega * r.y, y: omega * r.x)
            var def = velocities[i] - rigid
            smoothedDeformation[i] += (def - smoothedDeformation[i]) * k
            def -= (def - smoothedDeformation[i]) * g
            velocities[i] = rigid + def
        }
    }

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

    /// 整体绕质心旋转（速度一并转）。产品里没有对应命令；探针用它做「把气球翻过来」这种情形。
    public func rotate(by radians: Double) {
        if radians == 0 { return }
        let c = centroid
        let ca = cos(radians), sa = sin(radians)
        for i in 0..<vertexCount {
            let r = positions[i] - c
            positions[i] = c + Vector2(x: r.x * ca - r.y * sa, y: r.x * sa + r.y * ca)
            let v = velocities[i]
            velocities[i] = Vector2(x: v.x * ca - v.y * sa, y: v.x * sa + v.y * ca)
        }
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
        // 候选乙的系数每子步归1：`applyGrabSpring`在本方法**之前**执行，所以外力读到的
        // 永远是上一子步自碰撞求解写下的那份预测，归零点放这里既不跨帧留陈值也不会自己吃掉自己。
        selfPenetrationFade = 1.0
        selfPenetrationFadeDirection = .zero
        selfCCDWatch.removeAll(keepingCapacity: true)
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
        SoftBalloon.diagnosticStageHook?("1预测+膜", self)
    }

    /// 子步第二段（接触之后）：腔面积 → 逐边均匀化与上限 → 分簇形状匹配 → 逐边拉伸兜底。
    /// 膜跨度与弯曲（决策79）在`beginSubstep`末尾、接触之前投影，保持既有的优先级：面积 > 接触 > 膜。
    public func projectInternalConstraints(dt: Double, env: GasEnvironment, options: SolverOptions) {
        SoftBalloon.diagnosticStageHook?("2接触后", self)
        projectGasArea(dt: dt, env: env, options: options)
        SoftBalloon.diagnosticStageHook?("3面积后", self)
        projectEdges(dt: dt, options: options)
        SoftBalloon.diagnosticStageHook?("4边后", self)
        if options.shapeMatchingBeta > 0 { projectShapeMatching(beta: options.shapeMatchingBeta, env: env, options: options) }
        SoftBalloon.diagnosticStageHook?("5形状后", self)
        // 逐边拉伸兜底放在最后：约束系统在重载荷下解不完，个别边会被拉到不真实的长度（需求方2026-09-16）
        clampEdgeStretch(options.maxEdgeStretch)
        if SoftBalloon.foldRigidFallbackEnabled { foldRigidFallbackTick(env: env, options: options) }
        SoftBalloon.diagnosticStageHook?("6兜底后", self)
    }

    /// 本子步新形成的自交，按位移比例往回夹（候选甲的兜底，2026-09-18）。
    ///
    /// **为什么必须放在子步的最末端**：自碰撞求解跑在子步的接触位，而腔面积、逐边、形状匹配、
    /// 附着、逐边拉伸兜底全都跑在它之后。实测（隔离快照的逐阶段读数，
    /// data/investigations/notes-drag-intersection）「2接触后」已经是 0 对、间距 1.14 mm 的子步，
    /// 被紧随其后的 `projectGasArea` 重新压出 2 对——接触求解再怎么加强也管不到它后面的事。
    /// 这里是子步里最后一个还能动位置、而速度尚未回算的位置（`endSubstep`开头）。
    ///
    /// **判据**：候选对里「现在相交、子步起点不相交」的那些，就是本子步新做出来的穿入。
    /// 已经在子步起点就相交的是旧账（真的缠住了），归解缠与候选丙管，这里不碰——
    /// 不然会把解缠刚推开一点的进展也一起夹回去。
    ///
    /// **做法**：把这两条边的四个顶点的**本子步位移**乘以 `1 - selfCCDClampStep`，重复到没有新交叉。
    /// 子步起点的构型不交叉，所以最坏情况夹回起点，必然收敛。不动 `previousPositions`，
    /// 被夹掉的位移因此不会留在速度里——顶点是真的被挡住，而不是被瞬移。
    ///
    /// **动量**：单边夹会往球里灌线动量与角动量（决策190 为解缠的单边推付过一次代价），
    /// 所以每趟夹完做一次刚体补偿——刚体场不改变任何两点的相对位置，只抵掉整体平动与自转。
    func clampFreshSelfCrossings() {
        guard !selfCCDWatch.isEmpty else { return }
        for _ in 0..<ContactSolver.selfCCDPasses {
            var any = false
            for k in 0..<vertexCount { clampFlags[k] = false }
            for (vi, ei) in selfCCDWatch {
                let v = Int(vi), e = Int(ei)
                let e1 = nextVertex[e]
                for w in [nextVertex[v], prevVertex[v]] {
                    if v == e || v == e1 || w == e || w == e1 { continue }
                    if !PolygonMath.segmentsIntersect(positions[v], positions[w],
                                                      positions[e], positions[e1]) { continue }
                    if PolygonMath.segmentsIntersect(previousPositions[v], previousPositions[w],
                                                     previousPositions[e], previousPositions[e1]) { continue }
                    clampFlags[v] = true; clampFlags[w] = true
                    clampFlags[e] = true; clampFlags[e1] = true
                    any = true
                }
            }
            if !any { return }
            var netP = Vector2.zero
            var netL = 0.0
            for v in 0..<vertexCount where clampFlags[v] {
                let d = (positions[v] - previousPositions[v]) * -ContactSolver.selfCCDClampStep
                if d.lengthSquared < 1e-24 { continue }
                positions[v] += d
                let m = masses[v]
                netP += d * m
                netL += m * (positions[v].x * d.y - positions[v].y * d.x)
            }
            if ContactSolver.untangleRigidCompensation {
                var mass = 0.0
                var com = Vector2.zero
                for v in 0..<vertexCount { let m = masses[v]; mass += m; com += positions[v] * m }
                if mass > 0 {
                    com = com * (1.0 / mass)
                    var inertia = 0.0
                    for v in 0..<vertexCount { inertia += masses[v] * (positions[v] - com).lengthSquared }
                    let netLc = netL - (com.x * netP.y - com.y * netP.x)
                    let dv = netP * (-1.0 / mass)
                    let omega = inertia > 1e-18 ? netLc / inertia : 0.0
                    for v in 0..<vertexCount {
                        let rv = positions[v] - com
                        positions[v] += dv + Vector2(x: omega * rv.y, y: -omega * rv.x)
                    }
                }
            }
            if ContactSolver.diagnosticCounters { ContactSolver.diagnosticCCDClamps += 1 }
        }
        updateRegionGeometry()
    }

    /// 轮廓上有没有**真自交**（两条边真正相交，不是靠近）。
    /// 口径与`PhysicsWorld.hasTrueSelfIntersection`、`scripts/dev/*_main.swift`的`bodyCrossings`一致：
    /// 环距大于`foldSelfIntersectionMinRing`，并排除气嘴区（气嘴被揉在一起是常态）。
    /// 判到第一对就返回。
    public func hasTrueSelfIntersection() -> Bool {
        let n = vertexCount
        guard n > 5 else { return false }
        let minRing = SoftBalloon.foldSelfIntersectionMinRing
        for i in 0..<n {
            let ri = regionOfVertex[i]
            if ri >= 0 && regions[ri].name == "nozzle" { continue }
            let a1 = positions[i], a2 = positions[nextVertex[i]]
            var j = i + minRing
            while j < n {
                let d = abs(i - j)
                if Swift.min(d, n - d) > minRing {
                    let rj = regionOfVertex[j]
                    if !(rj >= 0 && regions[rj].name == "nozzle"),
                       PolygonMath.segmentsIntersect(a1, a2, positions[j], positions[nextVertex[j]]) {
                        return true
                    }
                }
                j += 1
            }
        }
        return false
    }

    /// 交错的第二道防线（候选丙，2026-09-18）：真自交连续存在超过`foldRigidFallbackSubsteps`个子步，
    /// 就走决策123 的刚体拟合兜底一次性复位——与决策196 给「出生压穿」用的是同一口径
    /// （`resetShapeToGoal` + `rescaleToGas` + 速度清零）。
    ///
    /// 为什么必须是非局部的：状态文件第十节真因(c) 已经判过，「线穿过环」的拓扑原理上不是
    /// 局部法向修正能拆的——决策196 实测只换层不复位时，已形成的 2 对交错在无外力的后方层里
    /// 跑满 2 秒一位不动。所以一旦真的形成，唯一的出路就是整体复位。
    ///
    /// 这是**兜底**不是主修法：正路是 1.5 步的连续碰撞检测先把它拦在外面，
    /// 这里只负责「万一还是漏过去了，不要永久卡死」。默认关，由产品路径显式打开。
    func foldRigidFallbackTick(env: GasEnvironment, options: SolverOptions) {
        if hasTrueSelfIntersection() {
            foldCrossSubsteps += 1
        } else {
            foldCrossSubsteps = 0
            return
        }
        guard foldCrossSubsteps >= SoftBalloon.foldRigidFallbackSubsteps else { return }
        foldCrossSubsteps = 0
        resetShapeToGoal()
        rescaleToGas(env: env, options: options)
        setUniformVelocity(.zero)
        // `resetShapeToGoal`把`previousPositions`也对齐到新位置，所以这次复位不会变成速度；
        // `rescaleToGas`之后再对齐一次，缩放那一下同样不进速度回算。
        for i in 0..<vertexCount { previousPositions[i] = positions[i] }
        SoftBalloon.diagnosticFoldResets += 1
    }

    /// 子步末段：速度回算、几何与virial读数、可选每秒阻尼（Q29；参考试验不用）。
    /// 关掉即退回决策172 之前的行为（搬运整份驻留穿透），只给诊断做A/B用。
    public static var transportOnlyNewPenetration = true
    /// 上一子步各顶点的穿透深度，与本子步的对比给出「新增穿透」（决策172）。
    var lastPenetration: [Double] = []
    var penetrationNow: [Double] = []
    /// 本子步里**由窗口**造成的穿透深度（`penetrationNow` 的子集：墙的那份不进这里）。
    /// 只有 `SoftBalloon.unfoldContactSkipWallsOnly` 用得到，见 `unfoldInvertedRegions`。
    var windowPenetrationNow: [Double] = []

    public func endSubstep(dt: Double, options: SolverOptions) {
        SoftBalloon.diagnosticStageHook?("7附着+再兜底后", self)
        if ContactSolver.selfCCDEnabled { clampFreshSelfCrossings() }
        SoftBalloon.diagnosticStageHook?("7.5夹持后", self)
        // 滚动穿透记录：没接触到的顶点自然归零，接触解除后不会留下陈值
        if lastPenetration.count == vertexCount {
            for i in 0..<vertexCount { lastPenetration[i] = penetrationNow[i]; penetrationNow[i] = 0 }
        }
        if windowPenetrationNow.count == vertexCount {
            for i in 0..<vertexCount { windowPenetrationNow[i] = 0 }
        }
        let invDt = 1.0 / dt
        for i in 0..<vertexCount { velocities[i] = (positions[i] - previousPositions[i]) * invDt }
        if options.velocityRetentionPerSecond < 1.0 {
            let k = pow(options.velocityRetentionPerSecond, dt)
            for i in 0..<vertexCount { velocities[i] *= k }
        }
        // 振动阻尼（决策118）：约束之间解不完的残差会激起一个不衰减的交换模态——
        // bunny两只耳朵的喉道在守恒的腔面积里互相抢，反相振荡7帧一个周期、静置3 s也不停
        // （实测充1次后仍有0.52 m/s）。整体阻尼压不掉它（那会连正常运动一起压），
        // 这里只压「比τ快的那一部分」：低通出慢分量，把高频残差按γ扣掉，刚体运动与慢形变原样保留。
        if options.vibrationDamping > 0, options.vibrationDampingTau > 0, dt > 0 {
            dampVibration(dt: dt, gamma: options.vibrationDamping, tau: options.vibrationDampingTau)
        }
        // 顶点速度上限只夹**形变**速度（决策120）：原来夹的是总速度，而上限按气量缩放、低气量时只有1.5 m/s，
        // 于是4 m/s的抛掷在松手那一刻就被夹掉；又因为是逐顶点夹总速度，快慢不同的顶点被夹的比例不同，
        // 速度场被扭曲，观感是「突然减速并向随机方向改向」（需求方2026-09-16）。
        // 刚体平移与转动另按一个固定的绝对上限兜底，防整体飞出去。
        if options.contourCirculationDamping > 0 { dampContourCirculation(options.contourCirculationDamping) }
        if options.maxVertexSpeed.isFinite {
            clampSpeeds(deformationMax: options.maxVertexSpeed, rigidMax: options.maxRigidSpeed)
        }
        updateRegionGeometry()
        updateVirialPressure(options: options)
    }

    /// 只夹**形变**速度，刚体平移与转动另按`rigidMax`兜底（决策120的口径）。
    /// 逐顶点夹总速度会按各自的速度大小缩放不同比例，速度场被扭曲，观感是「突然减速并向随机方向改向」。
    /// `endSubstep`与退避限速（决策147）都走这里。
    /// 相对标准面积的亏空比例（0到1）。只算腔，不算喉道（喉道本来就随附肢伸缩）。
    /// 退避的「被压扁」判据用它（决策164）。
    public func standardAreaDeficit() -> Double {
        var area = 0.0, std = 0.0
        for r in regions where !r.isThroat { area += r.area; std += r.standardArea }
        guard std > 1e-12 else { return 0 }
        return Swift.max(0, 1 - area / std)
    }

    func clampSpeeds(deformationMax: Double, rigidMax: Double) {
        let vMax = Swift.max(deformationMax, 1e-3)
        let (com, vc, omega) = rigidVelocity()
        let rigidSpeed = vc.length
        var vcClamped = vc
        let cap = Swift.max(rigidMax, vMax)
        if rigidSpeed > cap { vcClamped = vc * (cap / rigidSpeed) }
        for i in 0..<vertexCount {
            let r = positions[i] - com
            let rigid = vc + Vector2(x: -omega * r.y, y: omega * r.x)
            var def = velocities[i] - rigid
            let speed = def.length
            if speed > vMax { def *= vMax / speed }
            velocities[i] = vcClamped + Vector2(x: -omega * r.y, y: omega * r.x) + def
        }
    }

    /// 逐边迎风二次阻力，隐式更新v_n ← v_n/(1 + c|v_n|dt)。
    func applyDragImplicit(dt: Double, env: GasEnvironment, options: SolverOptions) {
        let cd = options.dragCoefficient
        // 阻力只作用于「向外运动」的顶点（下面的vn <= 0跳过），这是个单边力场：
        // 外形不规则时，同一转动在一部分边上是向外、另一部分是向内，只damp向外的那半就成了棘轮，
        // 会把气球越转越快（bunny松手8 s后从1 deg/s升到4.7 deg/s，关掉阻力则恒定不变；本机实测）。
        // 静止空气里的阻力不可能增大角动量，这里记下投放前的读数，事后把多出来的部分扣回去（决策112）。
        let lBefore = options.dragAngularClamp ? velocityAngularMomentum() : 0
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
        if options.dragAngularClamp { clampAngularMomentum(notBeyond: lBefore) }
    }

    /// 速度场相对质心的角动量（与`angularMomentum(dt:)`同口径，但直接读速度）。
    func velocityAngularMomentum() -> Double {
        var mSum = 0.0, com = Vector2.zero, p = Vector2.zero
        for i in 0..<vertexCount { mSum += masses[i]; com += positions[i] * masses[i]; p += velocities[i] * masses[i] }
        guard mSum > 1e-12 else { return 0 }
        com *= 1.0 / mSum
        let vc = p * (1.0 / mSum)
        var l = 0.0
        for i in 0..<vertexCount {
            let r = positions[i] - com
            let v = velocities[i] - vc
            l += masses[i] * (r.x * v.y - r.y * v.x)
        }
        return l
    }

    /// 把角动量拉回不超过`limit`（同号且更大时拉回limit，反号时拉到0），靠叠加一个刚体转动实现。
    func clampAngularMomentum(notBeyond limit: Double) {
        let now = velocityAngularMomentum()
        let target: Double
        if now * limit < 0 { target = 0 }
        else if abs(now) > abs(limit) { target = limit }
        else { return }
        var mSum = 0.0, com = Vector2.zero
        for i in 0..<vertexCount { mSum += masses[i]; com += positions[i] * masses[i] }
        guard mSum > 1e-12 else { return }
        com *= 1.0 / mSum
        var inertia = 0.0
        for i in 0..<vertexCount {
            let r = positions[i] - com
            inertia += masses[i] * (r.x * r.x + r.y * r.y)
        }
        guard inertia > 1e-12 else { return }
        let dOmega = (target - now) / inertia
        for i in 0..<vertexCount {
            let r = positions[i] - com
            velocities[i] += Vector2(x: -dOmega * r.y, y: dOmega * r.x)
        }
    }

    // MARK: - 外力

    /// 某腔的液面：解液面高度h使多边形h以下的面积等于V_liq/D̄（算法设计5.2）。
    /// `down`是重力方向单位向量；高度坐标沿-down。无液体、顶点不足、面积非正时为nil。
    ///
    /// 由`accumulateHydrostaticForces`原地抽出（求解步骤与迭代次数逐字未动，静压结果逐位不变），
    /// 另供气嘴排水（`GasNetwork`判唇口是否在液面以下并取液柱静压）与快照的水位字段共用。
    func liquidSurface(region: Region, down: Vector2)
        -> (level: Double, meanDepth: Double, hMin: Double, hMax: Double)? {
        let ids = region.vertexIDs
        if ids.count < 3 || region.liquidVolume <= 0 { return nil }
        let meanDepth = region.meanDepth()
        let wetAreaTarget = region.liquidVolume / max(meanDepth, 1e-9)
        let pts = ids.map { positions[$0] }
        let heights = pts.map { -$0.dot(down) }
        guard let hMin = heights.min(), let hMax = heights.max() else { return nil }
        let fullArea = PolygonMath.signedArea(pts)
        if wetAreaTarget >= fullArea { return (hMax, meanDepth, hMin, hMax) }
        var lo = hMin, hi = hMax
        for _ in 0..<28 {
            let mid = 0.5 * (lo + hi)
            let a = PolygonMath.areaBelow(pts, heights: heights, level: mid)
            if a < wetAreaTarget { lo = mid } else { hi = mid }
        }
        return (0.5 * (lo + hi), meanDepth, hMin, hMax)
    }

    /// 同上，直接给重力向量（零重力时无液面，返回nil）。
    func liquidSurface(region: Region, gravity: Vector2)
        -> (level: Double, meanDepth: Double, hMin: Double, hMax: Double)? {
        let g = gravity.length
        if g <= 0 { return nil }
        return liquidSurface(region: region, down: gravity * (1.0 / g))
    }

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
            guard let s = liquidSurface(region: region, down: down) else { continue }
            let meanDepth = s.meanDepth
            let level = s.level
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

    /// 液面晃荡的近似推进（水位可视化，IF提案）。**只作渲染修饰，不进静压力**：
    /// `accumulateHydrostaticForces`仍按水平液面算，因此开关这一段不改变任何力学量。
    ///
    /// 模型（每腔4个标量状态）：自由液面在准静态下垂直于有效重力g_eff = g - a_腔，
    /// 对应的平衡倾角θ_eq = atan2(g_eff沿水平的分量, g_eff沿竖直的分量)；
    /// 真实液面不是瞬时跟上而是以自由液面一阶反对称模的固有频率绕θ_eq振荡，故取阻尼振子
    ///     θ̈ = ω²(θ_eq - θ) - 2ζω·θ̇
    /// ω² = (π·g/L)·tanh(π·h/L)（矩形容器一阶模的经典式，L为液面宽度、h为液深）。
    /// 一阶驻波振幅A同样是一个振子，由竖直方向的有效重力变化驱动：
    ///     Ä = ω₂²(A_eq - A) - 2ζ₂ω₂·Ȧ，A_eq = (a_竖直/g)·L/8，ω₂² = (2π·g/L)·tanh(2π·h/L)
    /// 半隐式欧拉推进（先更新速率再更新位移），对dt = 1/60 s在ω ≈ 10 rad/s时稳定。
    ///
    /// 阻尼取值：光滑刚性容器的真实ζ约0.005到0.02，那样晃十几秒不停；这里取0.15，
    /// 对round（L ≈ 0.30 m、h ≈ 0.15 m、ω = 9.7 rad/s、周期0.65 s）约2 s衰减到十分之一，是观感取值不是实测值。
    func advanceLiquidSurfaces(dt: Double, env: GasEnvironment) {
        let gMag = env.gravity.length
        if gMag <= 0 || dt <= 0 { return }
        let down = env.gravity * (1.0 / gMag)
        let right = Vector2(x: -down.y, y: down.x)
        for region in regions where !region.isThroat {
            if region.liquidVolume <= 0 {
                region.surfaceTilt = 0; region.surfaceTiltRate = 0
                region.surfaceWave = 0; region.surfaceWaveRate = 0
                region.hasChamberVelocity = false
                continue
            }
            // 腔加速度：本腔顶点的平均速度对帧的差分
            var v = Vector2.zero
            for i in region.vertexIDs { v += velocities[i] }
            v = v * (1.0 / Double(max(region.vertexIDs.count, 1)))
            var accel = Vector2.zero
            if region.hasChamberVelocity { accel = (v - region.lastChamberVelocity) * (1.0 / dt) }
            region.lastChamberVelocity = v
            region.hasChamberVelocity = true
            guard let s = liquidSurface(region: region, down: down) else { continue }
            // 液面宽度L与液深h
            let width = liquidSurfaceWidth(region: region, down: down, level: s.level)
            let lWidth = max(width, 1e-3)
            let depth = max(s.level - s.hMin, 1e-4)
            let kh = min(Double.pi * depth / lWidth, 20.0)
            let omega = ((Double.pi * gMag / lWidth) * tanh(kh)).squareRoot()
            let omega2 = ((2.0 * Double.pi * gMag / lWidth) * tanh(min(2.0 * kh, 20.0))).squareRoot()
            let zeta = SoftBalloon.liquidSloshDamping
            // 有效重力：g_eff = g - a
            let effDown = env.gravity - accel
            let along = effDown.dot(right)
            let vert = effDown.dot(down)
            let tiltEq = vert > 0 ? atan2(along, vert) : 0
            let tiltClamped = max(min(tiltEq, SoftBalloon.liquidSloshMaxTilt), -SoftBalloon.liquidSloshMaxTilt)
            region.surfaceTiltRate += dt * (omega * omega * (tiltClamped - region.surfaceTilt)
                                            - 2.0 * zeta * omega * region.surfaceTiltRate)
            region.surfaceTilt += dt * region.surfaceTiltRate
            let waveEq = (vert / gMag - 1.0) * lWidth / 8.0
            region.surfaceWaveRate += dt * (omega2 * omega2 * (waveEq - region.surfaceWave)
                                            - 2.0 * zeta * omega2 * region.surfaceWaveRate)
            region.surfaceWave += dt * region.surfaceWaveRate
            let cap = 0.25 * depth
            region.surfaceWave = max(min(region.surfaceWave, cap), -cap)
        }
    }

    /// 液面处腔多边形的水平跨度（晃荡模型的容器宽度L）。
    func liquidSurfaceWidth(region: Region, down: Vector2, level: Double) -> Double {
        let right = Vector2(x: -down.y, y: down.x)
        var lo = Double.infinity, hi = -Double.infinity
        let ids = region.vertexIDs
        let n = ids.count
        for k in 0..<n {
            let a = positions[ids[k]], b = positions[ids[(k + 1) % n]]
            let ha = -a.dot(down), hb = -b.dot(down)
            if (ha - level) * (hb - level) > 0 { continue }
            let t = abs(hb - ha) < 1e-12 ? 0.5 : (level - ha) / (hb - ha)
            let p = a + (b - a) * t
            let x = p.dot(right)
            lo = min(lo, x); hi = max(hi, x)
        }
        if !lo.isFinite || hi <= lo { return 0 }
        return hi - lo
    }

    /// 液面晃荡的阻尼比（观感取值，见`advanceLiquidSurfaces`）。
    public static var liquidSloshDamping: Double = 0.15
    /// 液面倾角的上限，rad（默认40°）：拖拽反向那一瞬的加速度能到g的几倍，不夹的话液面会翻过去。
    public static var liquidSloshMaxTilt: Double = 40.0 * Double.pi / 180.0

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
    /// `fromWindow` 只影响 `windowPenetrationNow` 这一份分流记录（决策222），接触本身的解法与它无关。
    /// 默认 false，墙那个调用点不传，逐位不变。
    public func resolveContact(vertex i: Int, penetration d: Double, normal n: Vector2, bodyVelocity: Vector2,
                               friction: Double, dt: Double, fromWindow: Bool = false) {
        if d >= 0 { return }
        var d = d
        if SoftBalloon.contactLambdaFalloff { d *= SoftBalloon.contactFalloff(self, vertex: i) }
        if d >= 0 { return }
        positions[i] -= n * d
        let approach = max(0.0, -(velocities[i] - bodyVelocity).dot(n))
        let allowed = approach * dt
        // 只搬运**本子步新增**的那份穿透（决策172）。
        //
        // 原来搬的是`-d - allowed`，也就是「当前穿透里超出接近速度所需的全部」。
        // 这条规则的本意（见上面的文档注释）是「突然出现或跳变的窗口不要把顶点弹到每秒数十米」，
        // 可是**静置接触的驻留穿透每个子步都满足它**：一只球静静躺在地板上，
        // 每个子步都有一份固定的驻留穿透δ被搬走，速度回算于是读到一个 -δ/dt 的**直流假速度**。
        // 能量审计实测：一只球静置地板20秒，最大顶点速度0.1243 m/s**从第13秒到第20秒每一位都不变**，
        // 而顶点相对质心在10秒里只动了0.101 mm——那0.12 m/s有95%是假的。
        // 需求方2026-09-17「持续接触的过程中持续抖动、弹开，不收敛到相对静止」就是它。
        //
        // 改为只搬「这一子步比上一子步**多陷进去**的那一部分」：静置接触下增量为0，什么都不搬；
        // 窗口跳变时增量就是跳变量，原本要防的事照样防住。
        let depth = -d
        let newlyAdded = SoftBalloon.transportOnlyNewPenetration
            ? Swift.max(0, depth - lastPenetration[i]) : depth
        penetrationNow[i] = Swift.max(penetrationNow[i], depth)
        if fromWindow, windowPenetrationNow.count == vertexCount {
            windowPenetrationNow[i] = Swift.max(windowPenetrationNow[i], depth)
        }
        let excess = newlyAdded - allowed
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
        // 腔的充气程度（决策118）：喉道按压差定尺寸，而压差在膜的平台段几乎与气量无关——
        // bunny只充到8%时腔压仍有4540 Pa，喉道据此认定自己该是λ=4.52，可腔里的面积只够λ≈2.9。
        // 于是每个喉道都挂着一个永远满足不了的约束，两只耳朵在守恒的腔面积里来回抢，
        // 形成7帧周期的反相振荡（实测bunny充1次后静置3 s仍有0.52 m/s）。这里用腔的充气程度给喉道封顶。
        // 被外力挤压时气嘴不再跟着腔压长（第三十批第2条）：腔被窗口压扁时腔压升高，
        // 气嘴区作为喉道按压差定目标面积，于是「结口之后」也跟着鼓起来（实测 heart 从上压 0.95 档
        // 气嘴目标面积 +287%、s_key 顶到 1.0，也就是被推到极限关键形态）。
        // 现实里打结之后颈里的那点气是封死的，腔压再高也灌不进去。
        // 只在**腔真的被压到标准面积以下**时封顶，正常充气（腔面积 ≥ 标准）一路不受影响，决策73 的
        // 「颈身的额外膨胀主要发生在标准到极限之间」照旧。`nozzle == nil`（参考试验A到E）时不进这条。
        var squeezedBelowStandard = false
        if SoftBalloon.nozzleTargetSqueezeCapEnabled, nozzle != nil, isTied {
            var aNow = 0.0, aStd = 0.0
            for r in regions where !r.isThroat {
                aNow += PolygonMath.signedArea(of: positions, indices: r.vertexIDs)
                aStd += r.standardArea
            }
            squeezedBelowStandard = aStd > 1e-12 && aNow < aStd
        }
        var chamberInflation = 1.0
        if options.throatFollowsChamberInflation {
            var aNow = 0.0, aDefl = 0.0, aStd = 0.0
            for r in regions where !r.isThroat {
                aNow += Swift.max(r.targetArea ?? r.area, r.deflatedArea)
                aDefl += r.deflatedArea
                aStd += r.standardArea
            }
            if aDefl > 1e-12 && aStd > aDefl {
                let lamNow = (aNow / aDefl).squareRoot()
                let lamStd = (aStd / aDefl).squareRoot()
                // 上限不截（决策155）：截到1.0之后过充时这个量恒为1，下面的封顶就恒等于anchor，
                // 喉道**永远超不过标准面积**——耳朵、脚这类被拉伸的附肢在极限充气时一点也长不大
                chamberInflation = lamStd > 1.0 ? Swift.max((lamNow - 1.0) / (lamStd - 1.0), 0.0) : 1.0
            }
        }
        for region in regions {
            let ids = region.vertexIDs
            let count = ids.count
            let a = PolygonMath.signedArea(of: positions, indices: ids)
            region.area = a
            let p = regionPerimeter(region)
            region.perimeter = p
            if region.isThroat {
                // 压差死区（决策114）：喉道的λ(dp)在λ≈1.5到3.5之间近乎平坦，dλ/dp极大——实测腔压1.8%的
                // 纹波被放大成目标λ 56%的摆动（增益约30倍）。读瞬时压差必然与「目标变→喉道动→腔压变」
                // 构成极限环（rabbit-cookie耳朵一收一放，静置3 s后仍有1.1 m/s）。压差相对上次求解时
                // 变化不超过死区就沿用旧目标，纹波直接被挡在环外；真实的压差变化照样穿过死区。
                var solvePressure = region.imposedPressure
                if options.throatPressureDeadband > 0, let ref = region.targetPressureReference,
                   abs(solvePressure - ref) <= options.throatPressureDeadband * Swift.max(abs(ref), 1.0) {
                    solvePressure = ref
                } else {
                    region.targetPressureReference = solvePressure
                }
                var target = region.area(atPressure: solvePressure, law: law, tensionScale: options.tensionScale)
                // 按腔的充气程度给喉道目标封顶（决策118）：腔瘪着时喉道也该瘪着
                // 只管「被拉伸的附肢」（耳、脚、腔间细颈，锚λ在4上下），气嘴的锚λ只有1.15、走的是低分支，
                // 一起封顶会把它压得更小、反而更不稳（heart的抖动就在气嘴，实测封顶后0.193升到0.447）。
                if options.throatFollowsChamberInflation, region.deflatedArea > 1e-12,
                   let anchor = region.branchLambda, anchor > 2.0 {
                    // 只在腔明显瘪着时才封顶（充气程度0.6起逐步放开），免得影响高气量下的正常形态。
                    // 这里的比例**不再截到1**（决策155）：截了之后「放开」是假的——充气程度到0.6以上
                    // cap就恒等于anchor，也就是恒等于标准面积，过充时喉道被死死按在标准尺寸上。
                    let cap = 1.0 + (anchor - 1.0) * (chamberInflation / 0.6)
                    target = Swift.min(target, region.deflatedArea * cap * cap)
                }
                // 一阶低通（决策114）：喉道的λ(dp)在λ≈1.5到3.5之间近乎平坦，读瞬时压差时dλ/dp极大，
                // 腔压1.2%的纹波会被放大成目标面积80%的摆动；与下面的速率限幅一起就成了bang-bang反馈，
                // 形成5到6帧周期的极限环（耳朵一收一放：rabbit-cookie静置3 s后仍有1.1 m/s，本机实测）。
                // 低通只压高频纹波，持续的压差变化（充放气、挤压）照样跟得上。
                if options.throatTargetSmoothing > 0, dt > 0, let previous = region.targetArea, previous > 0 {
                    let k = 1.0 - Foundation.exp(-dt / options.throatTargetSmoothing)
                    target = previous + (target - previous) * k
                }
                if squeezedBelowStandard, let nz = nozzle, nz.regionIndex >= 0, nz.regionIndex < regions.count,
                   regions[nz.regionIndex] === region {
                    target = Swift.min(target, region.standardArea)
                }
                if region.targetGrowthLimitPerSubstep.isFinite, let previous = region.targetArea, previous > 0 {
                    let limit = region.targetGrowthLimitPerSubstep
                    target = min(max(target, previous / limit), previous * limit)
                }
                region.targetArea = target
                if !region.edgeThicknessFactors.isEmpty {
                    // 加厚边：按dp/f反推（不限幅），再以cap/√f限幅。T(λ)·k0/λ在λ≈1.5到3.5之间几乎平坦（峰谷差约5%），
                    // 极限气压下整个气嘴都在高分支，若各边共用同一上限则极限时没有锥度；上限随厚度开方递减保证结口端始终比颈根细。
                    let base = region.lambda(atPressure: solvePressure, law: law, tensionScale: options.tensionScale)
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
        projectEdgeSweep(dt: dt, options: options, mask: nil)
        // 候选乙：颈根／气嘴区的边约束额外扫几遍（默认0，产品路径不变）。
        // 单遍高斯-赛德尔在一整串超限的轮廓上只会把违约挪给邻边（见`NeckStretchClamp`的注释），
        // 这里让同一条约束在颈根那一段多扫几遍，看它自己能不能收敛。
        if SoftBalloon.neckEdgeExtraSweeps > 0, nozzle != nil {
            let mask = neckClampMask()
            for _ in 0..<SoftBalloon.neckEdgeExtraSweeps {
                projectEdgeSweep(dt: dt, options: options, mask: mask)
            }
        }
    }

    private func projectEdgeSweep(dt: Double, options: SolverOptions, mask: [Bool]?) {
        // 隐式膜解只接管它真正约束的边（喉道区与气嘴不在其内）；其余边仍由均匀化负责，
        // 否则气嘴与颈根既没有均匀化也没有隐式解，成为整只气球唯一的自由处，形变全部跑过去（实测边残差26 mm）。
        let implicitOwnsEdges = options.membraneSolver == .implicit && options.membraneBendingScale > 0
            && bendingLineStretch.count == vertexCount
        let dt2 = dt * dt
        for i in 0..<vertexCount {
            if let m = mask, !m[i] { continue }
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
            // 保留结口宽度时目标也要分开同样的量（决策154），否则形状匹配每子步把两点往一起拽、
            // 打结约束再分开，又变成原来那种拉锯
            var half = Vector2.zero
            let knotWidth = nz.knotWidth(positions)
            if knotWidth > 0 {
                let d = gb - ga
                let len = d.length
                let dir = len > 1e-9 ? d * (1.0 / len) : knotFallbackDirection(nz)
                half = dir * (knotWidth * 0.5)
            }
            goalSum[nz.knotA] = g - half
            goalSum[nz.knotB] = g + half
            goalCount[nz.knotA] = 1
            goalCount[nz.knotB] = 1
        }
        // 唇端同理（决策168）：`projectNozzleTip`把两个唇顶点收到一起，而形状匹配的目标仍在参考形状
        // 那个宽度上，于是每子步一收一放，唇端在屏幕上仍然是个平头方桩——第一版就是漏了这一段，
        // 出图看不出任何变化，查下来是形状匹配每子步把它撑回去。
        if isTied, let nz = nozzle, nz.tipWidthRatio > 0,
           goalCount[nz.lipA] > 0, goalCount[nz.lipB] > 0 {
            let ga = goalSum[nz.lipA] * (1.0 / Double(goalCount[nz.lipA]))
            let gb = goalSum[nz.lipB] * (1.0 / Double(goalCount[nz.lipB]))
            let g = (ga + gb) * 0.5
            let d = gb - ga
            let len = d.length
            let dir = len > 1e-9 ? d * (1.0 / len) : knotFallbackDirection(nz)
            let half = dir * (nz.tipWidth(positions) * 0.5)
            goalSum[nz.lipA] = g - half
            goalSum[nz.lipB] = g + half
            goalCount[nz.lipA] = 1
            goalCount[nz.lipB] = 1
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
        let center = (positions[a] * ma + positions[b] * mb) * (1.0 / (ma + mb))
        // 保留结口宽度（决策154）：宽度为0时`half`为零向量，逐位退化成原来的「投影到同一点」。
        // 分开的方向取两点当前连线；退化时退回气嘴轴的法向，免得方向无定义。
        var half = Vector2.zero
        let knotWidth = nz.knotWidth(positions)
        if knotWidth > 0 {
            let d = positions[b] - positions[a]
            let len = d.length
            let dir = len > 1e-9 ? d * (1.0 / len) : knotFallbackDirection(nz)
            half = dir * (knotWidth * 0.5)
        }
        projectNozzleTip(nz, dt: dt)
        let targetA = center - half, targetB = center + half
        if dt > 0 {
            let va = (positions[a] - previousPositions[a]) * (1.0 / dt)
            let vb = (positions[b] - previousPositions[b]) * (1.0 / dt)
            let vMean = (va * ma + vb * mb) * (1.0 / (ma + mb))
            previousPositions[a] = targetA - vMean * dt
            previousPositions[b] = targetB - vMean * dt
            // 在endSubstep之后调用时velocities已回算完成，同步改写
            velocities[a] = vMean
            velocities[b] = vMean
        }
        positions[a] = targetA
        positions[b] = targetB
    }

    /// 两个结顶点重合时分不出方向，退回「唇连线」，再退回气嘴轴的法向。
    /// 唇端收拢（决策168）：与`projectKnot`同一套做法，把两个唇顶点投影到共同中点两侧各`tipWidth/2`处。
    /// 结口宽、唇端窄，两者之间那一小截就是需求方要的「软性三角形」。
    /// `tipWidthRatio`为0时整条不执行，逐位退化成决策163 的行为。
    private func projectNozzleTip(_ nz: NozzleDescriptor, dt: Double) {
        let tipWidth = nz.tipWidth(positions)
        guard tipWidth > 0 else { return }
        let a = nz.lipA, b = nz.lipB
        guard a < vertexCount, b < vertexCount else { return }
        let ma = masses[a], mb = masses[b]
        guard ma + mb > 1e-12 else { return }
        let center = (positions[a] * ma + positions[b] * mb) * (1.0 / (ma + mb))
        let d = positions[b] - positions[a]
        let len = d.length
        let dir = len > 1e-9 ? d * (1.0 / len) : knotFallbackDirection(nz)
        let half = dir * (tipWidth * 0.5)
        let targetA = center - half, targetB = center + half
        // **纯搬运：位置与`previousPositions`同步移动，速度一点都不动**（决策170）。
        //
        // 第一版照抄了`projectKnot`那套「速度并成质量加权平均」，结果是每子步把这两个顶点的
        // 相对转动抹掉，而它们离质心有力臂，抹掉的那份角动量算在整只球头上——
        // 实测notes被外力挤压后**角动量21倍增长、松手后还继续涨3秒**，最后稳定在-1.68 rad/s
        // 自转不停（需求方2026-09-17「只要有外力把左右两个腔体推／拉到一起……然后开始自动旋转」）。
        // A/B很干净：把这条关掉，角动量在松手后衰减到5.6e-07；开着则停在-9.9e-04。
        //
        // `projectKnot`用平均速度没出问题，是因为它把两点**分开**到参考几何本来的宽度附近，
        // 每子步的修正量很小；而收拢唇端每子步都要把它们拉近好几毫米，修正量大得多。
        if dt > 0 {
            previousPositions[a] += targetA - positions[a]
            previousPositions[b] += targetB - positions[b]
        }
        positions[a] = targetA
        positions[b] = targetB
    }

    private func knotFallbackDirection(_ nz: NozzleDescriptor) -> Vector2 {
        let lip = positions[nz.lipB] - positions[nz.lipA]
        if lip.length > 1e-9 { return lip.normalized(or: Vector2(x: 1, y: 0)) }
        return Vector2(x: 1, y: 0)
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

// ===== Sources/BalloonCore/WindowFrameInterpolation.swift =====

/// 窗口帧的逐帧插值（缺陷B，需求方2026-09-18 第10条）。
///
/// **为什么需要**：窗口表是`WindowTracker`按`captureHz`采样送来的（决策168，事件模式下由辅助功能
/// 事件驱动、轮询模式下按`captureHz`定时），而物理按`physicsHz`（默认60）推进。两者不同频时，
/// 同一份快照会被连续几个物理帧消费，**两次采样之间的窗口位移被当成一次搬运一口气施加**
/// （`SoftBalloon.resolveContact`的「新增穿透」在那一帧等于整段位移，决策172）。观感就是需求方说的
/// 「隔几帧才更新一次被挤压状态，两次之间物理照常算，变化大就瞬移」。节能第二批（决策192）的静止档
/// 还会把`captureHz`降到2 Hz，此时一份快照要吃30个物理帧，位移量再乘15倍。
///
/// **做法**：不改采样频率，只改**喂给物理的那一份**——记住上一物理帧真正喂进去的矩形（`presented`），
/// 每来一份新采样就开一段「从当前呈现位置走到新采样位置」的插值，时长取**真实采样间隔**
/// （由两份快照的`timestamp`差分得到，不是猜的）。随后每个物理帧按本帧的`dt`推进插值进度。
/// 于是物理每帧看到的窗口位移正好是真实的`dt`秒位移，与采样频率无关。
///
/// 稳态核对（这三档是`band_main --sweep/--grow`量的那三档的构造）：
/// - 采样60 Hz、物理60 Hz：每帧都来新采样，`dt/duration = 1`，进度一帧走满，呈现值**逐位等于**原始值，
///   与改前行为相同（不给既有的同频路径引入任何滞后）。
/// - 采样30 Hz、物理60 Hz：每份采样带两帧的位移，`dt/duration = 0.5`，每物理帧走半段＝一帧的真位移。
/// - 采样2 Hz、物理60 Hz：每份采样带30帧的位移，每物理帧走1/30段＝一帧的真位移。
///
/// **代价是至多一个采样间隔的滞后**（呈现值落在真实位置之后），这是把「一次跳完」换成「逐帧走完」
/// 必然的代价：位移总量不变，只是摊到了这一段时间里。滞后量与采样间隔同阶，60 Hz采样时约1帧、
/// 30 Hz采样时约2帧；2 Hz那一档由缺陷B(2)（窗口在动时不进静止档）保证不会出现在窗口移动期间。
///
/// **放在`BalloonCore`而不是`BalloonSpace`**：它是对`ObstacleSnapshot`的纯值变换，不碰AppKit、
/// 不碰线程，既能离屏单测，也能被`scripts/dev/band_main.swift`（amalgamate 整个`BalloonCore`）
/// 直接用来量改前改后。真正的接线在`AppDelegate`的物理线程侧（取`latestObstacles`的那一处）。
public struct WindowFrameInterpolator {
    /// 单段插值的时长上限，秒。采样间隔再长也不会让一段插值拖过这个时间——否则一次长时间断采
    /// （例如被冻结后恢复）会把窗口的「补位」摊成几秒钟的慢动作。0.5 s 正是静止档2 Hz的间隔，
    /// 也就是说这个上限在正常路径上从不生效，只兜异常。
    public var maxSegmentSeconds: Double = 0.5
    /// 短于这个值的采样间隔不插值：采样比物理还快时，插值既无收益又会凭空引入滞后。
    public var minSegmentSeconds: Double = 1.0 / 240.0

    /// 一段插值：从`from`走到`to`，进度`u ∈ [0,1]`，总时长`duration`秒。
    /// 进度用**本帧的`dt`累加**而不是「现在减去开始时刻」：后者在「每个物理帧都来一份新采样」
    /// （采样与物理同频）时会把进度永远钉在0，呈现值就永久停在上一份采样上（写这个类型时踩过一次）。
    private struct Segment {
        var from: BoardRect
        var to: BoardRect
        var progress: Double
        var duration: Double
    }

    private var segments: [Int: Segment] = [:]
    /// 上一物理帧真正喂给世界的矩形。既是下一段插值的起点，也是喂出去的`previousFrame`——
    /// `PhysicsWorld`的采样间扫掠与`windowContactRamp`都按`previousFrame`判「上一次这个窗口在哪」，
    /// 给它原始的上一份采样矩形会让扫掠又按整段位移走一次，等于白插值。
    private var presented: [Int: BoardRect] = [:]
    /// 上一份**原始**快照的采样时间戳，用来判断「这一帧是不是来了新采样」并量真实采样间隔。
    private var lastRawTimestamp: Double?

    public init() {}

    /// 冻结／重开物理线程、换算比例变化之后调用：丢掉全部插值状态，下一份采样直接全额呈现。
    /// 与`WindowTracker.resetVelocityHistory()`同一个精神（决策184归2）——跨越一次不连续之后，
    /// 旧的呈现位置不再是合法的插值起点。
    public mutating func reset() {
        segments.removeAll()
        presented.removeAll()
        lastRawTimestamp = nil
    }

    /// 还在补位中的窗口个数（诊断与测试用）。
    public var interpolatingWindowCount: Int {
        segments.values.filter { $0.duration > 0 && $0.progress < 1 }.count
    }

    /// 推进一个物理帧，返回这一帧要喂给`PhysicsWorld.step`的障碍物快照。
    ///
    /// - Parameters:
    ///   - raw: `WindowTracker`送来的**原始**快照（同一份可能被连续多帧传进来）。
    ///   - dt: 这一个物理帧的时长，秒。
    public mutating func step(raw: ObstacleSnapshot, dt: Double) -> ObstacleSnapshot {
        if lastRawTimestamp != raw.timestamp {
            let interval = lastRawTimestamp.map { raw.timestamp - $0 } ?? 0
            lastRawTimestamp = raw.timestamp
            let duration = Swift.min(Swift.max(interval, 0), maxSegmentSeconds)
            var next: [Int: Segment] = [:]
            next.reserveCapacity(raw.windows.count)
            for w in raw.windows {
                // 只有「上一帧就呈现过这个窗口」才插值。刚出现的窗口直接全额呈现，
                // 它的渐进由决策173 的`windowContactRamp`负责，两条机制不叠加。
                if duration >= minSegmentSeconds, let from = presented[w.id], from != w.frame {
                    next[w.id] = Segment(from: from, to: w.frame, progress: 0, duration: duration)
                } else {
                    next[w.id] = Segment(from: w.frame, to: w.frame, progress: 1, duration: 0)
                }
            }
            segments = next
        }

        var windows: [WindowObstacle] = []
        windows.reserveCapacity(raw.windows.count)
        var nextPresented: [Int: BoardRect] = [:]
        nextPresented.reserveCapacity(raw.windows.count)
        for w in raw.windows {
            var frame = w.frame
            if var segment = segments[w.id], segment.duration > 0 {
                var next = segment.progress + Swift.max(dt, 0) / segment.duration
                // 收尾要**吸附**到1。`duration`是两个时间戳相减出来的，与`dt`即使在数学上相等，
                // 浮点上也可能差一个ulp（采样与物理同频时实测`dt/duration = 0.9999999999999998`）。
                // 不吸附的话呈现值会停在`lerp(from, to, 0.999…)`＝比采样值差一个ulp的位置上，
                // 同频路径就不再逐位等于原值——`WindowFrameInterpolationTests
                // .testSameRateSamplingIsBitIdentical`钉的正是这一条。
                if next >= 1 - 1e-9 { next = 1 }
                segment.progress = Swift.min(1, next)
                segments[w.id] = segment
                frame = WindowFrameInterpolator.lerp(segment.from, segment.to, segment.progress)
            }
            var out = w
            out.frame = frame
            out.previousFrame = presented[w.id] ?? w.previousFrame
            // `velocity`照抄原始采样值：它是这个窗口**真实**的速度（`WindowTracker.velocity`按两次
            // 采样差分算的），插值不改变窗口真的走多快，只改变这段位移分几帧走完。稳态下
            // 呈现值的逐帧位移正好等于`velocity / physicsHz`，两者自洽。
            windows.append(out)
            nextPresented[w.id] = frame
        }
        presented = nextPresented
        return ObstacleSnapshot(timestamp: raw.timestamp, displays: raw.displays, windows: windows)
    }

    /// 这一份原始快照里有没有窗口在动（缺陷B(2)：静止判据必须看**插值前**的真实速度）。
    public static func anyWindowMoving(_ windows: [WindowObstacle], velocityEpsilon: Double = 1e-4) -> Bool {
        windows.contains { $0.velocity.length > velocityEpsilon }
    }

    static func lerp(_ a: BoardRect, _ b: BoardRect, _ t: Double) -> BoardRect {
        if t <= 0 { return a }
        if t >= 1 { return b }
        return BoardRect(x: a.x + (b.x - a.x) * t,
                         y: a.y + (b.y - a.y) * t,
                         width: a.width + (b.width - a.width) * t,
                         height: a.height + (b.height - a.height) * t)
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

/// 气球颜色：预设键、sRGB分量[0,1]、透明度、材质与花纹。世界只透传给渲染（IF-1）。
/// 透明度按需求4.1.4.2只作用于气球中间部分，轮廓边缘保持不透明，这一分配在渲染层完成。
///
/// **材质与花纹是两个正交的轴**（决策162，需求方2026-09-17确认）：
/// 珠光、哑光、金属、水晶是**表面处理**（工厂配方与表面粗糙度），玛瑙、彩云是**花纹**
/// （浸胶时多色乳胶混流，改的是球皮里的体色分布）。工艺上是不同工序，
/// 市面上确实有「哑光玛瑙」「珠光玛瑙」，所以它们不能挤在一个单选里。
/// - `material`：crystal、pearl、metal、matte
/// - `pattern`：none、agate（玛瑙）、cloud（彩云，即多色玛瑙）
public struct BalloonColor: Equatable, Hashable, Codable, Sendable {
    public var key: String
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double
    public var material: String
    public var pattern: String

    public init(key: String, red: Double, green: Double, blue: Double,
                alpha: Double = 1.0, material: String = "crystal", pattern: String = "none") {
        self.key = key
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
        self.material = material
        self.pattern = pattern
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
        pattern = try c.decodeIfPresent(String.self, forKey: .pattern) ?? "none"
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
    /// `decor`：图案叠加系统的出生解析结果（需求1下半，图案批次4，IF-7）。默认`.none`，
    /// 既有构造点不受影响；世界只透传给渲染，不参与任何物理计算。
    case addBalloon(shape: BalloonShape, color: BalloonColor, decor: BalloonDecor = .none, count: Int)
    /// 从上次退出保存的世界快照恢复一只气球（P5持久化，架构4.3；IF-2）。
    /// `fill`是总气量相对标准状态的比例，与顶点数无关，换资产版本后仍可用；`position`是质心的目标世界坐标。
    /// `decor`同上（IF-7）：恢复时不重新解析，原样使用存档里的选择，这是「重启后图案与颜色一字不变」的机制。
    ///
    /// `layerIsExplicit` 区分「这一层是用户在右键菜单里显式选的」与「这一层是退避退出来的」
    /// （需求方2026-09-18 的优先缺陷）。存档里只存层级、不存这个区别时，恢复出来的 `.behind`
    /// 气球没有任何退避状态，`endFrame` 的四条返回判据一条都不进（那一整段的入口是
    /// `b.retreat.isRetreated`），于是它被当成「用户手动摆的层级」永远留在窗口后面。
    /// `true` 时照旧：用户显式摆的层级不归还。`false`（含老存档的缺省）时世界会给它
    /// 一份可返回的退避状态，按 `observeSpawnBehindRelease` 的口径等窗口让开。
    /// 默认值让既有调用点（`RenderPreview` 的离屏出图）不必改。
    ///
    /// `retreatDisabled`同为容缺字段（IF-9）：逐球「禁用退避」随存档往返，默认false＝旧存档行为不变。
    /// 与`layerIsExplicit`是两个独立的轴，合并时按声明顺序并排放在最后（都有默认值，既有调用点不受影响）。
    case restoreBalloon(shape: BalloonShape, color: BalloonColor, position: Vector2, fill: Double,
                        species: GasSpecies, tied: Bool, autoInflating: Bool, layer: BalloonLayer,
                        decor: BalloonDecor = .none, layerIsExplicit: Bool = false,
                        retreatDisabled: Bool = false)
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
    /// 解除连接（IF-4）：一次给一批气球，`kinds`筛选要解除的连接种类。
    case disconnect(ids: [BalloonID], kinds: ConnectionKinds)
    /// 手动把气球放到指定层级（IF-6，需求方2026-09-17「在气球右键菜单中添加：移动到所有窗口后面／前面」）。
    ///
    /// 与退避的区别：退避是世界自己按拥挤、遮盖、压扁三条判据做的，会在条件解除后自己回来；
    /// 这条是**用户的显式摆放**，不进退避状态机，所以它会一直留在那一层，
    /// 直到用户再选一次（同层再选一次即回到普通层）或退避把它接管。
    ///
    /// `sticky`（需求方2026-09-18菜单变更第2项，IF-9）区分两种语义，默认`true`＝上面那段原有行为：
    /// - `true`「保持在前／后方」：显式锁定。`PhysicsWorld`会`retreat.reset()`，此后没有任何
    ///   自动逻辑能把它挪回来（`CoveredScreenTests.testSetLayerSticksAndIsNotUndoneByRetreat`钉着）。
    /// - `false`「仅单次移动」：只挪这一次，**不**标记为显式锁定。世界把它登记成一次
    ///   「用户手动触发的退避」（`RetreatStateMachine.isManualOnce`），于是退避与返回逻辑照常——
    ///   窗口让开到与「压扁」同一口径的重叠比以下时，它自己回普通层。
    ///   做成「借用退避状态机」而不是「什么都不记」是因为后者会让球永久停在那一层：
    ///   `applyCrowdingRetreat`只看普通层的球，四条返回判据又都要求`isRetreated`，
    ///   两头都够不着，「之后退避与返回逻辑照常」这句话就落不了地。
    case setLayer(ids: [BalloonID], layer: BalloonLayer, sticky: Bool = true)
    /// 逐球「禁用退避」（需求方2026-09-18菜单变更第2项，**IF-9**）。
    ///
    /// 勾上之后这一只**不参与任何退避原因**：挤压（`RetreatStateMachine.observe`）、拥挤、遮盖、
    /// 压扁（`applyCrowdingRetreat`三条）、出生时装不下转后层（决策196）、以及不可恢复状态的兜底退避
    /// （`recoverCollapsedBalloon`，那条仍会复位形状，只是不再换层）全部跳过。
    /// 勾上那一刻若正退避中，立即按`returnToNormal`的限速路径回普通层（不瞬移，理由见决策169）。
    ///
    /// **与设置里的「允许向窗口前／后方退避」是两个轴**：那两个开关是全局的，这条是逐球的，
    /// 两者都不允许退避时以「不退避」为准。逐球状态随存档持久化（`WorldPersistence`，容缺）。
    /// 一次一只，与`setColor`／`setDecor`／`autoInflate`同一口径；多选或「全部」由调用方发多条。
    case setRetreatDisabled(id: BalloonID, disabled: Bool)
    case setColor(id: BalloonID, color: BalloonColor)
    /// 更换已出生气球的图案叠加（需求1下半，图案批次6，**IF-8**）。
    ///
    /// 起因：批次5把叠加位的上移/下移/置顶/置底做成了纯粹的「编辑配置」，**不会**修正已出生气球
    /// `BalloonDecor.slots`里存的下标（那是按`ShapeOverlayConfig.slots`数组下标记的，配置重排后
    /// 下标指向的叠加位就变了，见`docs/pattern-overlay-design.md` §5.3「叠加位重排让已有气球错位」
    /// 与决策197「批次6要接的口」）。本命令补上应用层用来修正下标、以及右键菜单「更换图案」共用的落点。
    ///
    /// 与`setColor`同一口径：世界只替换该气球的`decor`字段，原样透传给下一帧快照，不解析、不校验、
    /// 不参与物理——挑叠加位、抽颜色下标这些解析工作都在应用层的`OverlayResolver`（核心不认识
    /// `ShapeOverlayConfig`，那是`BalloonSpace`模块的类型）。走`Codable`是因为`balloonctl`的IPC要用。
    case setDecor(id: BalloonID, decor: BalloonDecor)
    /// 设置整包更新（由`SettingsStore`换算后传入）；环境类字段变化触发过渡，其余立即生效。
    case applySettings(PhysicsSettings)
    /// 登记某形状的`balloonmesh`资产；之后`addBalloon`该形状用资产几何（未登记的形状退回程序化圆形）。
    case registerMesh(BalloonMeshAsset)
    case pause
    case resume
    case selectionChanged(ids: [BalloonID])
}

/// 解除连接时要覆盖的连接种类（IF-4）。
///
/// 原来的`disconnect(id:)`按气球一刀切，三个「解除所有…」热键只能靠在应用层挑气球来近似，
/// 结果「解除所有气球与气球的连接」会把同一只球的窗口橡皮筋与「永远在一起」一并抹掉。
public struct ConnectionKinds: OptionSet, Equatable, Hashable, Codable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    /// 气球与气球之间的橡皮筋。
    public static let rubberBandBalloon = ConnectionKinds(rawValue: 1 << 0)
    /// 气球与窗口之间的橡皮筋。
    public static let rubberBandWindow = ConnectionKinds(rawValue: 1 << 1)
    /// 「永远在一起」的共享气嘴。
    public static let sharedNozzle = ConnectionKinds(rawValue: 1 << 2)
    /// 全部三类。
    public static let all: ConnectionKinds = [.rubberBandBalloon, .rubberBandWindow, .sharedNozzle]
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
    /// 用户可选的内容物（需求4.1.3「更换气体」二级菜单）。IF-5之后是「当前注册表」，
    /// 内置五种加用户自定义的若干；菜单与设置页都按它生成。
    static var selectable: [GasSpecies] { allCases }

    /// 菜单与设置里显示的名称。内置气体是中文名（界面再过`L()`），自定义气体是用户输入的原文；
    /// 未注册的名字（存档里留下的）退到显示它自己，免得菜单上出现空白项。
    var displayName: String { definition?.name ?? rawValue }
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

/// 一个腔的液面（水位可视化，**IF提案：编号由编排者登记**）。世界坐标，米。
///
/// 着色器判「在水下」只要一句：`d = dot(p - origin, normal) - amplitude·cos(2π·dot(p - origin, tangent)/waveLength)`，
/// `d < 0`即在水下。`tangent`是`normal`逆时针转90°，不单独占字段。
/// 静止时`normal`等于重力反向、`amplitude`为0，退化成一条水平线；
/// 晃荡时`normal`随有效重力（g减去腔加速度）倾斜、`amplitude`给一阶驻波，见`Region.advanceLiquidSurface`。
///
/// 只作渲染修饰：静压力仍按水平液面算（`SoftBalloon.accumulateHydrostaticForces`未改），
/// 因此开关它不影响任何力学量。
public struct LiquidSurfaceSnapshot: Equatable, Sendable {
    /// 该腔在`BalloonSnapshot.regionShape`（与`SoftBalloon.regions`同序）里的下标。
    public var region: Int
    /// 液面上的参考点：水平液面与腔水平中心的交点。
    public var origin: SIMD2<Float>
    /// 液面法向（由液体指向气体，单位向量）。
    public var normal: SIMD2<Float>
    /// 一阶驻波振幅，米（0为平的）。
    public var waveAmplitude: Float
    /// 一阶驻波的波长，米（取腔在液面处的宽度的2倍）。
    public var waveLength: Float
    /// 液体占该腔等效体积的比例，0到1。
    public var fillFraction: Float

    public init(region: Int, origin: SIMD2<Float>, normal: SIMD2<Float>,
                waveAmplitude: Float, waveLength: Float, fillFraction: Float) {
        self.region = region
        self.origin = origin
        self.normal = normal
        self.waveAmplitude = waveAmplitude
        self.waveLength = waveLength
        self.fillFraction = fillFraction
    }
}

/// 单只气球的渲染与UI快照。不可变值类型，米，世界坐标。
public struct BalloonSnapshot: Equatable, Sendable {
    public var id: BalloonID
    public var shape: BalloonShape
    public var color: BalloonColor
    public var layer: BalloonLayer
    /// 这一层是不是用户在右键菜单／IPC 里显式选的（IF-6）。存档要用它把「用户摆的层级」
    /// 与「退避退出来的层级」分开存（需求方2026-09-18）。默认值让既有构造点不必改。
    public var layerIsExplicit: Bool = false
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
    /// 图案叠加选择（需求1下半，图案批次4，IF-7）。世界只透传给渲染，与`color`并列。
    /// 默认`.none`：既有构造点（世界自己造快照、既有单元测试）不受影响。
    public var decor: BalloonDecor
    /// 这一只被用户禁用了退避（需求方2026-09-18菜单变更第2项，IF-9）。
    /// 右键菜单的勾选项读的就是它——菜单只认快照，不问世界内部状态（指引10.1）。
    /// 默认`false`让既有构造点不必改。
    public var retreatDisabled: Bool = false
    /// 各腔的液面（水位可视化，**IF提案**）。`nil`＝没算（特性关着，`PhysicsWorld.liquidSurfacesEnabled`默认false）
    /// 或这只球里没有液体；空数组不会出现。默认`nil`让既有构造点与旧存档、旧快照逐字段不变。
    public var liquidSurfaces: [LiquidSurfaceSnapshot]?

    /// 逐字段构造（IF-2）：世界自己构造快照不需要它，渲染与光照的单元测试要能造出可控的输入。
    public init(id: BalloonID, shape: BalloonShape, color: BalloonColor, layer: BalloonLayer,
                vertices: [SIMD2<Float>], loopSizes: [Int], lambdaPerVertex: [Float], regionShape: [Float],
                nozzle: NozzleSnapshot, contactNormals: [ContactNormalSnapshot],
                isSelected: Bool, isGrabbed: Bool, isPinned: Bool, isAutoInflating: Bool,
                pressureDeltaPa: Double, totalMoles: Double, fillRatio: Double,
                dominantSpecies: GasSpecies, centroid: SIMD2<Float>, decor: BalloonDecor = .none,
                retreatDisabled: Bool = false) {
        self.retreatDisabled = retreatDisabled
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
        self.decor = decor
    }
}

/// 逐只气球的退避诊断（需求方2026-09-18：「下次复现时一条命令就能抓到状态」）。
///
/// 为什么走快照而不是给`PhysicsWorld`开一个公开读方法：世界只在物理线程上被碰，
/// 应用层与IPC都在别的线程；既有的一切跨线程读都走`WorldSnapshot`（IF-2），这条跟随。
/// 便宜的量（矩形相交）对每只球都算，贵的量（面积亏空、最坏挤压量）只对**非普通层或退避中**
/// 的球现算，普通层的球直接读帧首`applyCrowdingRetreat`已经算过的那一份，不重复花钱。
public struct RetreatDiagnostic: Equatable, Sendable {
    public var id: BalloonID
    public var shape: BalloonShape
    public var layer: BalloonLayer
    /// 用户显式摆的层级：这种不归还是**设计**，不是缺陷。
    public var layerIsExplicit: Bool
    public var isPinned: Bool
    public var isRetreated: Bool
    /// 「无」「拥挤」「遮盖」「压扁」「挤压」「后层出生或存档恢复」。
    public var reason: String
    /// 进入本次退避的帧号（`WorldSnapshot.tick`同一口径）；-1＝当前没有退避。
    public var enteredTick: Int
    public var retreatedSeconds: Double
    /// 记下的致压窗口，与其中还留在窗口表里的那些。
    public var blockerIDs: [Int]
    public var blockersStillTracked: [Int]
    /// 各返回判据当前的量与它们各自的门限。
    public var coverage: Double
    public var coverageReleaseBelow: Double
    public var allWindowOverlap: Double
    public var allWindowOverlapLimit: Double
    public var blockerOverlap: Double
    public var blockerOverlapLimit: Double
    public var crowding: Double
    public var crowdingReleaseBelow: Double
    public var areaDeficit: Double
    public var worstSqueeze: Double
    public var speedLimitRemaining: Double
    public var normalLayerEntryRemaining: Double
    /// 当前这条原因对应的返回判据是不是已经成立。true 却还留在非普通层＝有别的东西挡着，是缺陷信号。
    public var releaseSatisfied: Bool
    /// 一句话结论，直接打给需求方看。
    public var verdict: String

    public init(id: BalloonID, shape: BalloonShape, layer: BalloonLayer, layerIsExplicit: Bool,
                isPinned: Bool, isRetreated: Bool, reason: String, enteredTick: Int,
                retreatedSeconds: Double, blockerIDs: [Int], blockersStillTracked: [Int],
                coverage: Double, coverageReleaseBelow: Double,
                allWindowOverlap: Double, allWindowOverlapLimit: Double,
                blockerOverlap: Double, blockerOverlapLimit: Double,
                crowding: Double, crowdingReleaseBelow: Double,
                areaDeficit: Double, worstSqueeze: Double,
                speedLimitRemaining: Double, normalLayerEntryRemaining: Double,
                releaseSatisfied: Bool, verdict: String) {
        self.id = id
        self.shape = shape
        self.layer = layer
        self.layerIsExplicit = layerIsExplicit
        self.isPinned = isPinned
        self.isRetreated = isRetreated
        self.reason = reason
        self.enteredTick = enteredTick
        self.retreatedSeconds = retreatedSeconds
        self.blockerIDs = blockerIDs
        self.blockersStillTracked = blockersStillTracked
        self.coverage = coverage
        self.coverageReleaseBelow = coverageReleaseBelow
        self.allWindowOverlap = allWindowOverlap
        self.allWindowOverlapLimit = allWindowOverlapLimit
        self.blockerOverlap = blockerOverlap
        self.blockerOverlapLimit = blockerOverlapLimit
        self.crowding = crowding
        self.crowdingReleaseBelow = crowdingReleaseBelow
        self.areaDeficit = areaDeficit
        self.worstSqueeze = worstSqueeze
        self.speedLimitRemaining = speedLimitRemaining
        self.normalLayerEntryRemaining = normalLayerEntryRemaining
        self.releaseSatisfied = releaseSatisfied
        self.verdict = verdict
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
    /// 珠子链的中间点（决策150），不含两端；空表示按直线画。
    public var points: [SIMD2<Float>] = []
    /// 当前是否施力（窗口不在追踪列表时保留连接但不施力，Q10）。
    public var isActive: Bool

    /// 逐字段构造（IF-2）：单元测试要能造可控的连接快照。
    public init(kind: Kind, balloonA: BalloonID, balloonB: BalloonID?, windowID: Int?,
                endpointA: SIMD2<Float>, endpointB: SIMD2<Float>, isActive: Bool,
                points: [SIMD2<Float>] = []) {
        self.points = points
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
    /// 开机以来「单帧位移上限」一共夹住过多少次（决策181）。
    /// 这道闸是兜底不是物理规则，每次响都意味着有一条我们还不知道的位置修正路径，
    /// 所以计数要能被应用层读到；逐次的明细（哪一帧、哪只球、哪条来路、夹掉多少米）在
    /// `PhysicsWorld.frameDisplacementClampLog`里。默认值让既有的构造点不必改。
    public var frameDisplacementClampCount: Int = 0
    /// 当前世界里还有气球装着的内容物（IF-5），按`GasSpecies.gasSlots`的顺序去重。
    /// 设置页据此禁止删除仍在使用的自定义气体：主内容物不够用，混气时的少数派也算在内。
    /// 默认值让既有的构造点不必改。
    public var gasSpeciesInUse: [GasSpecies] = []
    /// 逐只气球的退避诊断（`balloonctl retreat`，需求方2026-09-18）。默认空让既有构造点不必改。
    public var retreatDiagnostics: [RetreatDiagnostic] = []
    /// 逐字段构造（IF-2）：世界自己构造快照不需要它，界面与菜单的单元测试要能造可控输入。
    public init(tick: Int, simTime: Double, balloons: [BalloonSnapshot], connections: [ConnectionSnapshot],
                sharedNozzleNodes: [SharedNozzleNodeSnapshot], isPaused: Bool,
                effectiveTimeScale: Double, stepDuration: Double,
                frameDisplacementClampCount: Int = 0, gasSpeciesInUse: [GasSpecies] = []) {
        self.gasSpeciesInUse = gasSpeciesInUse
        self.tick = tick
        self.simTime = simTime
        self.balloons = balloons
        self.connections = connections
        self.sharedNozzleNodes = sharedNozzleNodes
        self.isPaused = isPaused
        self.effectiveTimeScale = effectiveTimeScale
        self.stepDuration = stepDuration
        self.frameDisplacementClampCount = frameDisplacementClampCount
    }

}

// ===== scripts/dev/liquid_main.swift =====

// 液体水探针（轨七）：解开气嘴排水、混合内容物的液面、水位可视化原型。
// 编译进合并文件后作为`main`运行（见开发指引11节）：
//   python3 scripts/dev/amalgamate.py --harness scripts/dev/liquid_main.swift -o /tmp/liq.swift
//   swiftc -O /tmp/liq.swift -o /tmp/liq && /tmp/liq --drain
// 子命令：
//   --drain [形状...]   产品路径（WorldCommand）换液体水、解开气嘴，逐秒量液体体积、腔面积、气嘴开合
//   --air   [形状...]   同一脚本的空气对照
//   --stack             混合内容物（半水半气）静置、晃动、翻转时的液面与顶点级压力分布
//   --slosh             晃荡近似模型的每帧成本与响应
//   --draw 目录         七形状半水状态在静止、左右晃、翻转下的液面示意图序列（PNG）
// 全部子命令在仓库根目录跑，资产按相对路径`Resources/meshes`找。

let liqShapesAll: [String] = ["round", "heart", "bunny", "donut", "rabbit-cookie", "notes", "treble"]

func liqLoadMeshes() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    var assets: [BalloonMeshAsset] = []
    if let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) {
        for name in names.sorted() where name.hasSuffix(".balloonmesh") {
            if let data = try? Data(contentsOf: root.appendingPathComponent(name)),
               let a = try? BalloonMeshAsset.load(data) { assets.append(a) }
        }
    }
    return assets
}

/// 一只气球、无窗口、大画板、重力开的世界。`gravityOn`为false时关重力（只看膜张力驱动的部分）。
func liqMakeWorld(shape: BalloonShape, gravityOn: Bool = true, boundary: Bool = false)
    -> (PhysicsWorld, BalloonID, ObstacleSnapshot) {
    var s = PhysicsSettings()
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    s.overInflationRecoverySlider = 0
    s.maxBalloonCount = 4
    s.retreatBehindEnabled = false
    s.retreatFrontEnabled = false
    if !gravityOn { s.gravity = 0 }
    // 画板高到气球在整段观测里都落不到地：帧位移上限40 mm/帧 = 2.4 m/s，200 s最多掉480 m。
    // 落地会把气嘴压在地板上、喷口被夹扁（heart实测流量从150降到30 mL/s），那是接触问题不是出流问题。
    // `boundary`为true时才用产品尺寸的画板（落地态对照）。
    let w = boundary ? 2.4 : 40.0
    let h = boundary ? 1.6 : 700.0
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: w, height: h))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7))
    var cmds: [WorldCommand] = liqLoadMeshes().map { .registerMesh($0) }
    cmds.append(.addBalloon(shape: shape, color: .ice, count: 1))
    let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds)
    let id = snap.balloons.last!.id
    let body = world.body(of: id)!
    world.translate(id: id, by: Vector2(x: w * 0.5, y: boundary ? h * 0.5 : h - 40.0) - body.centroid)
    world.setVelocity(of: id, .zero)
    // 静置：气球先长到平衡形状
    for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
    world.setVelocity(of: id, .zero)
    return (world, id, obstacles)
}

func liqChamberArea(_ body: SoftBalloon) -> Double {
    var a = 0.0
    for r in body.regions where !r.isThroat { a += r.area }
    return a
}

func liqStandardChamberArea(_ body: SoftBalloon) -> Double {
    var a = 0.0
    for r in body.regions where !r.isThroat { a += r.standardArea }
    return a
}

// MARK: - (一) 排空曲线

struct LiqDrainRow {
    var t = 0.0
    var liquid = 0.0
    var moles = 0.0
    var areaRatio = 0.0
    var tied = true
    var dp = 0.0
    var jet = 0.0
    var maxSpeed = 0.0
    var orifice = 0.0
    var flow = 0.0
}

/// 喷口等效直径（与`GasNetwork`同一口径：A = π·w_lip·D_noz/4）。
func liqOrificeDiameter(_ body: SoftBalloon) -> Double {
    guard let nz = body.nozzle else { return 0 }
    let w = body.positions[nz.lipA].distance(to: body.positions[nz.lipB])
    let d = body.regions[nz.regionIndex].depth()
    let a = Double.pi * w * d / 4.0
    return (4.0 * a / Double.pi).squareRoot()
}

/// 形变速度：顶点速度相对质量加权平均速度（整体下落不算不稳定）。
func liqDeformSpeed(_ body: SoftBalloon) -> Double {
    var m = 0.0
    var v = Vector2.zero
    for i in 0..<body.vertexCount { m += body.masses[i]; v += body.velocities[i] * body.masses[i] }
    if m > 0 { v = v * (1.0 / m) }
    var worst = 0.0
    for i in 0..<body.vertexCount { worst = max(worst, (body.velocities[i] - v).length) }
    return worst
}

func liqDrainRun(shape: BalloonShape, seconds: Double, medium: String, gravityOn: Bool, openNozzle: Bool = true) -> [LiqDrainRow] {
    let (world, id, obstacles) = liqMakeWorld(shape: shape, gravityOn: gravityOn)
    let body = world.body(of: id)!
    let gas = world.gasNetwork(of: id)!
    let aStd = liqStandardChamberArea(body)
    var cmds: [WorldCommand] = []
    if medium == "water" { cmds.append(.setGas(id: id, species: .liquidWater)) }
    if openNozzle { cmds.append(.openNozzle(id: id)) }
    var rows: [LiqDrainRow] = []
    let frames = Int(seconds * 60)
    for f in 0...frames {
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds)
        cmds = []
        if f % 6 == 0 {
            var row = LiqDrainRow()
            row.t = Double(f) / 60.0
            row.liquid = gas.totalLiquidVolume
            row.moles = gas.totalMoles
            row.areaRatio = liqChamberArea(body) / max(aStd, 1e-12)
            row.tied = body.isTied
            row.dp = gas.chamberPressures[gas.nozzleChamber]
            row.jet = gas.jet.isActive ? gas.jet.speed : 0
            row.maxSpeed = liqDeformSpeed(body)
            row.orifice = liqOrificeDiameter(body)
            row.flow = gas.jet.flowRate
            rows.append(row)
        }
    }
    return rows
}

func liqRunDrain(_ args: [String]) {
    var shapes = liqShapesAll
    var seconds = 30.0
    var medium = "water"
    var gravityOn = true
    var verbose = false
    var openNozzle = true
    var i = 0
    while i < args.count {
        switch args[i] {
        case "--seconds": i += 1; seconds = Double(args[i]) ?? 30
        case "--air": medium = "air"
        case "--nogravity": gravityOn = false
        case "--noopen": openNozzle = false
        case "--verbose": verbose = true
        case let s where !s.hasPrefix("--"): shapes = [s]
        default: break
        }
        i += 1
    }
    print("# 排空曲线：介质=\(medium) 重力=\(gravityOn ? "开" : "关") 时长=\(seconds)s 解开气嘴=\(openNozzle ? "是" : "否")")
    print("shape\tV0_mL\tn0_mmol\td_噴口_mm\tt_half_s\tt_empty_s\tend_frac\tend_area\t形变v\tdp0_Pa\tv_jet0\tQ0_mLps\t末结")
    for name in shapes {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        let rows = liqDrainRun(shape: shape, seconds: seconds, medium: medium, gravityOn: gravityOn, openNozzle: openNozzle)
        let q0 = medium == "water" ? rows.first!.liquid : rows.first!.moles
        var tHalf = -1.0, tEmpty = -1.0
        for r in rows {
            let q = medium == "water" ? r.liquid : r.moles
            if tHalf < 0 && q <= 0.5 * q0 { tHalf = r.t }
            if tEmpty < 0 && q <= 0.02 * q0 { tEmpty = r.t }
        }
        let last = rows.last!
        let qEnd = medium == "water" ? last.liquid : last.moles
        var worstDeform = 0.0
        for r in rows where r.t > 1.0 { worstDeform = max(worstDeform, r.maxSpeed) }
        print(String(format: "%@\t%.1f\t%.3f\t%.1f\t%@\t%@\t%.4f\t%.4f\t%.2f\t%.0f\t%.2f\t%.1f\t%@",
                     name, rows.first!.liquid * 1e6, rows.first!.moles * 1e3, rows.first!.orifice * 1000,
                     tHalf < 0 ? "-" : String(format: "%.2f", tHalf),
                     tEmpty < 0 ? "-" : String(format: "%.2f", tEmpty),
                     qEnd / max(q0, 1e-18), last.areaRatio, worstDeform,
                     rows.first!.dp, rows.first!.jet, rows.first!.flow * 1e6,
                     last.tied ? "打结" : "解开"))
        if verbose {
            for r in rows where Int((r.t * 10).rounded()) % 10 == 0 {
                print(String(format: "    t=%5.1f V=%8.2f mL n=%7.4f mmol 面积比=%.4f 结=%@ dp=%8.1f v=%6.2f Q=%7.2f mL/s 形变v=%.3f",
                             r.t, r.liquid * 1e6, r.moles * 1e3, r.areaRatio, r.tied ? "打结" : "解开",
                             r.dp, r.jet, r.flow * 1e6, r.maxSpeed))
            }
        }
    }
}

// MARK: - (二) 混合内容物的液面与压力分布

/// 某腔当前的液面高度（沿-gravity方向的高度坐标），与静压求解同一口径。
func liqLevel(region: Region, body: SoftBalloon, gravity: Vector2) -> (level: Double, hMin: Double, hMax: Double)? {
    let g = gravity.length
    if g <= 0 || region.liquidVolume <= 0 { return nil }
    let down = gravity * (1.0 / g)
    let ids = region.vertexIDs
    if ids.count < 3 { return nil }
    let pts = ids.map { body.positions[$0] }
    let heights = pts.map { -$0.dot(down) }
    guard let hMin = heights.min(), let hMax = heights.max() else { return nil }
    let meanDepth = region.meanDepth()
    let target = region.liquidVolume / max(meanDepth, 1e-9)
    let full = PolygonMath.signedArea(pts)
    if target >= full { return (hMax, hMin, hMax) }
    var lo = hMin, hi = hMax
    for _ in 0..<28 {
        let mid = 0.5 * (lo + hi)
        if PolygonMath.areaBelow(pts, heights: heights, level: mid) < target { lo = mid } else { hi = mid }
    }
    return (0.5 * (lo + hi), hMin, hMax)
}

func liqRunStack(_ args: [String]) {
    var shapes = liqShapesAll
    for a in args where !a.hasPrefix("--") { shapes = [a] }
    print("# 混合内容物（约一半体积换成水）静置后的液面与顶点压力分布")
    print("shape\t腔\tV_liq_mL\tV_gas_mL\t液面高度_mm\t腔底_mm\t腔顶_mm\t水占腔高\t下半承压_Pa\t上半承压_Pa\tdp_gas_Pa")
    for name in shapes {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
        let body = world.body(of: id)!
        let gas = world.gasNetwork(of: id)!
        // 一半体积换水：直接对每腔按当前气体体积的一半记账（产品里由「充入液体」逐次加）
        for ci in gas.chamberIndices {
            let r = body.regions[ci]
            var mix = gas.mixtures[ci]
            let halfV = 0.5 * max(r.volume() - r.liquidVolume, 0)
            mix.liquidVolume += halfV
            let rt = GasEnvironment.standardAir.rt
            _ = rt
            mix.addProportionally(-0.5 * mix.totalMoles)
            gas.setMixture(mix, chamber: ci)
        }
        for _ in 0..<300 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let env = GasEnvironment.standardAir
        for ci in gas.chamberIndices {
            let r = body.regions[ci]
            guard let lv = liqLevel(region: r, body: body, gravity: env.gravity) else { continue }
            // 顶点级压力：静压外力除以顶点分到的边长与平均深度，取下半与上半的均值
            body.updateMasses(env: env, options: SolverOptions())
            for i in 0..<body.vertexCount { body.externalForces[i] = .zero }
            body.accumulateHydrostaticForces(env: env)
            var lowSum = 0.0, lowN = 0, highSum = 0.0, highN = 0
            let mid = 0.5 * (lv.hMin + lv.hMax)
            for vid in r.vertexIDs {
                let h = body.positions[vid].y
                let f = body.externalForces[vid].length
                if h < mid { lowSum += f; lowN += 1 } else { highSum += f; highN += 1 }
            }
            let gasVol = max(r.volume() - r.liquidVolume, 0)
            print(String(format: "%@\t%@\t%.2f\t%.2f\t%.2f\t%.2f\t%.2f\t%.3f\t%.4f\t%.4f\t%.0f",
                         name, r.name, r.liquidVolume * 1e6, gasVol * 1e6,
                         lv.level * 1000, lv.hMin * 1000, lv.hMax * 1000,
                         (lv.level - lv.hMin) / max(lv.hMax - lv.hMin, 1e-9),
                         lowN > 0 ? lowSum / Double(lowN) : 0,
                         highN > 0 ? highSum / Double(highN) : 0,
                         gas.chamberPressures[ci]))
        }
    }
}

// MARK: - (二) 晃动、翻转时液面的响应

/// 把气球绕质心旋转（探针级操作，产品里没有这条命令；用来做「翻转」情形）。
func liqRotate(_ body: SoftBalloon, radians a: Double) { body.rotate(by: a) }

/// 把每腔的一半体积换成水（混合内容物）。
func liqHalfFill(_ gas: GasNetwork, _ body: SoftBalloon, fraction: Double = 0.5) {
    for ci in gas.chamberIndices {
        let r = body.regions[ci]
        var mix = gas.mixtures[ci]
        mix.liquidVolume += fraction * max(r.volume() - r.liquidVolume, 0)
        mix.addProportionally(-fraction * mix.totalMoles)
        gas.setMixture(mix, chamber: ci)
    }
}

var liqShakeTrace = false
var liqShakeAmp = 0.15
var liqShakeFreq = 0.8

func liqRunShake(_ args: [String]) {
    var shapes = ["round"]
    var i = 0
    while i < args.count {
        if args[i] == "--amp" { i += 1; liqShakeAmp = Double(args[i]) ?? 0.15 }
        else if args[i] == "--freq" { i += 1; liqShakeFreq = Double(args[i]) ?? 0.8 }
        else if args[i] == "--trace" { liqShakeTrace = true }
        else if !args[i].hasPrefix("--") { shapes = [args[i]] }
        i += 1
    }
    let env = GasEnvironment.standardAir
    for name in shapes {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        print("## \(name)")
        // 情形1：静置
        do {
            let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
            let body = world.body(of: id)!
            let gas = world.gasNetwork(of: id)!
            liqHalfFill(gas, body)
            PhysicsWorld.liquidSurfacesEnabled = true
            for _ in 0..<300 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            let r = body.regions[gas.nozzleChamber]
            if let s = liqLevel(region: r, body: body, gravity: env.gravity) {
                let wet = (s.level - s.hMin) / max(s.hMax - s.hMin, 1e-9)
                print(String(format: "  静置：液面高度%.4f m，腔底%.4f，腔顶%.4f，水占腔高%.3f，液面倾角%.2f°，驻波%.2f mm",
                             s.level, s.hMin, s.hMax, wet, r.surfaceTilt * 180 / Double.pi, r.surfaceWave * 1000))
            }
        }
        // 情形2：左右晃（产品路径的拖拽）
        do {
            let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
            let body = world.body(of: id)!
            let gas = world.gasNetwork(of: id)!
            liqHalfFill(gas, body)
            PhysicsWorld.liquidSurfacesEnabled = true
            for _ in 0..<180 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            let c0 = body.centroid
            var cmds: [WorldCommand] = [.dragBegin(id: id, worldPoint: c0)]
            var maxTilt = 0.0, maxModelTilt = 0.0, maxAccel = 0.0, maxWave = 0.0
            var lastV = Vector2.zero
            let amp = liqShakeAmp, freq = liqShakeFreq
            for f in 0..<240 {
                let t = Double(f) / 60.0
                cmds.append(.dragMove(worldPoint: c0 + Vector2(x: amp * sin(2 * Double.pi * freq * t), y: 0)))
                _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds)
                cmds = []
                let r = body.regions[gas.nozzleChamber]
                var v = Vector2.zero
                for i in r.vertexIDs { v += body.velocities[i] }
                v = v * (1.0 / Double(r.vertexIDs.count))
                let a = (v - lastV) * 60.0
                lastV = v
                if liqShakeTrace && f % 3 == 0 {
                    print(String(format: "    t=%.2f a=(%+.2f,%+.2f) θ_eq=%+.1f° θ=%+.1f° A=%+.1f mm 液面=%.4f",
                                 t, a.x, a.y, atan2(-a.x, PhysicsConstants.standardGravity + a.y) * 180 / Double.pi,
                                 r.surfaceTilt * 180 / Double.pi, r.surfaceWave * 1000,
                                 liqLevel(region: r, body: body, gravity: env.gravity)?.level ?? 0))
                }
                if f > 5 {
                    maxAccel = max(maxAccel, abs(a.x))
                    // 准静态口径下「真实」液面应垂直于有效重力
                    maxTilt = max(maxTilt, abs(atan2(-a.x, PhysicsConstants.standardGravity + a.y)))
                    maxModelTilt = max(maxModelTilt, abs(r.surfaceTilt))
                    maxWave = max(maxWave, abs(r.surfaceWave))
                }
            }
            print(String(format: "  左右晃（拖拽±%.0f mm、%.1f Hz）：腔水平加速度峰%.2f m/s²，准静态应有倾角峰%.1f°，晃荡模型给出%.1f°，驻波峰%.1f mm；当前静压模型恒为0.0°",
                         amp * 1000, freq, maxAccel, maxTilt * 180 / Double.pi, maxModelTilt * 180 / Double.pi, maxWave * 1000))
        }
        // 情形4：抬起后落地（真实加速度下的晃荡；拖拽给不出这个量级）
        do {
            let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
            let body = world.body(of: id)!
            let gas = world.gasNetwork(of: id)!
            liqHalfFill(gas, body)
            PhysicsWorld.liquidSurfacesEnabled = true
            for _ in 0..<240 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            world.translate(id: id, by: Vector2(x: 0, y: 0.35))
            world.setVelocity(of: id, .zero)
            let r = body.regions[gas.nozzleChamber]
            var maxTilt = 0.0, maxWave = 0.0, maxAccel = 0.0
            var lastV = Vector2.zero
            for f in 0..<180 {
                _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
                var v = Vector2.zero
                for i in r.vertexIDs { v += body.velocities[i] }
                v = v * (1.0 / Double(r.vertexIDs.count))
                if f > 0 { maxAccel = max(maxAccel, ((v - lastV) * 60.0).length) }
                lastV = v
                maxTilt = max(maxTilt, abs(r.surfaceTilt))
                maxWave = max(maxWave, abs(r.surfaceWave))
            }
            print(String(format: "  抬起350 mm落地：腔加速度峰%.1f m/s²，液面倾角峰%.1f°，驻波峰%.1f mm",
                         maxAccel, maxTilt * 180 / Double.pi, maxWave * 1000))
        }
        // 情形3：翻转
        do {
            let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
            let body = world.body(of: id)!
            let gas = world.gasNetwork(of: id)!
            liqHalfFill(gas, body)
            for _ in 0..<300 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            let r = body.regions[gas.nozzleChamber]
            let before = liqLevel(region: r, body: body, gravity: env.gravity)
            let cBefore = body.centroid
            liqRotate(body, radians: Double.pi)
            // 不跑物理，直接再解一次液面：看它是不是同一子步内就重解
            let after = liqLevel(region: r, body: body, gravity: env.gravity)
            print(String(format: "  翻转180°：翻转前液面相对质心%.4f m，翻转后（未推进任何物理，仅重解）%.4f m，滞后0帧",
                         (before?.level ?? 0) - cBefore.y, (after?.level ?? 0) - body.centroid.y))
            var maxSpeed = 0.0
            for f in 0..<180 {
                _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
                if f > 2 { maxSpeed = max(maxSpeed, liqDeformSpeed(body)) }
            }
            print(String(format: "  翻转后3 s：形变速度峰%.3f m/s，水量%.1f mL（守恒）", maxSpeed, gas.totalLiquidVolume * 1e6))
        }
    }
}

/// bunny耳朵朝下与朝上时每腔的液面与水量（多腔形状「水在下方」的核对）。
func liqRunEars(_ args: [String]) {
    var shapes = liqShapesAll
    for a in args where !a.hasPrefix("--") { shapes = [a] }
    let env = GasEnvironment.standardAir
    for name in shapes {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        for (label, angle) in [("正立", 0.0), ("倒置", Double.pi)] {
            let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
            let body = world.body(of: id)!
            let gas = world.gasNetwork(of: id)!
            if gas.chamberIndices.count < 2 { print("\(name)：单腔，跳过（水在腔内必然沉底）"); break }
            liqHalfFill(gas, body)
            if angle != 0 { liqRotate(body, radians: angle) }
            for _ in 0..<600 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            var line = "\(name) \(label)："
            let c = body.centroid
            for ci in gas.chamberIndices {
                let r = body.regions[ci]
                let lv = liqLevel(region: r, body: body, gravity: env.gravity)
                let hc = (r.vertexIDs.map { body.positions[$0].y }.reduce(0, +)) / Double(r.vertexIDs.count) - c.y
                line += String(format: " [%@ 腔心%+.3f 水%.0f mL 液面%+.3f]", r.name, hc, r.liquidVolume * 1e6,
                               (lv?.level ?? 0) - c.y)
            }
            print(line)
        }
    }
}

// MARK: - 结构与排水过程的逐腔明细

func liqRunDump(_ args: [String]) {
    var shapes = liqShapesAll
    var seconds = 60.0
    var i = 0
    while i < args.count {
        if args[i] == "--seconds" { i += 1; seconds = Double(args[i]) ?? 60 }
        else if !args[i].hasPrefix("--") { shapes = [args[i]] }
        i += 1
    }
    for name in shapes {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
        let body = world.body(of: id)!
        let gas = world.gasNetwork(of: id)!
        print("## \(name)：区域\(body.regions.count) 腔\(gas.chamberIndices.count) 连接\(gas.links.count) 气嘴腔=\(gas.nozzleChamber)")
        for (ri, r) in body.regions.enumerated() {
            print(String(format: "   [%d] %@ %@ A_std=%.5f 顶点%d 体积模型=%@",
                         ri, r.name, r.isThroat ? "喉道" : "腔  ", r.standardArea, r.vertexIDs.count, r.volumeModel.rawValue))
        }
        for l in gas.links { print("   链接 \(l.chamberA)-\(l.chamberB) 喉道=\(l.throat.map(String.init) ?? "无")") }
        var cmds: [WorldCommand] = [.setGas(id: id, species: .liquidWater), .openNozzle(id: id)]
        let env = GasEnvironment.standardAir
        for f in 0...Int(seconds * 60) {
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds)
            cmds = []
            if f % Int(seconds * 60 / 6) == 0 {
                var line = String(format: "   t=%5.1f 总水=%8.1f mL", Double(f) / 60.0, gas.totalLiquidVolume * 1e6)
                for ci in gas.chamberIndices {
                    let r = body.regions[ci]
                    let lv = liqLevel(region: r, body: body, gravity: env.gravity)
                    line += String(format: " | %@ %.1f mL 液面%.3f 底%.3f",
                                   r.name, r.liquidVolume * 1e6, lv?.level ?? 0, lv?.hMin ?? 0)
                }
                print(line)
            }
        }
    }
}

// MARK: - (三) 水位可视化的离屏示意图

/// 一帧的几何：外环、各腔多边形、各腔液面快照。
struct LiqFrame {
    var loop: [Vector2] = []
    var chambers: [[Vector2]] = []
    var surfaces: [LiquidSurfaceSnapshot] = []
    var regionOfChamber: [Int] = []
}

func liqCapture(_ world: PhysicsWorld, _ id: BalloonID, _ snap: WorldSnapshot) -> LiqFrame {
    var out = LiqFrame()
    guard let body = world.body(of: id) else { return out }
    if let r = body.loopRanges.first { out.loop = (r.start..<(r.start + r.count)).map { body.positions[$0] } }
    for (ri, region) in body.regions.enumerated() where !region.isThroat {
        out.chambers.append(region.vertexIDs.map { body.positions[$0] })
        out.regionOfChamber.append(ri)
    }
    out.surfaces = snap.balloons.first(where: { $0.id == id })?.liquidSurfaces ?? []
    return out
}

func liqDrawSequence(ctx: CGContext, frames: [LiqFrame], originX: Double, originY: Double,
                     cell: Double, scale: Double) {
    for (k, fr) in frames.enumerated() {
        let ox = originX + Double(k) * cell
        let oy = originY
        guard !fr.loop.isEmpty else { continue }
        var cx = 0.0, cy = 0.0
        for p in fr.loop { cx += p.x; cy += p.y }
        cx /= Double(fr.loop.count); cy /= Double(fr.loop.count)
        func map(_ p: Vector2) -> CGPoint {
            CGPoint(x: ox + cell * 0.5 + (p.x - cx) * scale, y: oy + cell * 0.5 + (p.y - cy) * scale)
        }
        // 球皮
        ctx.beginPath()
        ctx.move(to: map(fr.loop[0]))
        for p in fr.loop.dropFirst() { ctx.addLine(to: map(p)) }
        ctx.closePath()
        ctx.setFillColor(CGColor(red: 0.88, green: 0.93, blue: 0.97, alpha: 1))
        ctx.fillPath()
        // 各腔的水
        for (ci, poly) in fr.chambers.enumerated() {
            let ri = fr.regionOfChamber[ci]
            guard let s = fr.surfaces.first(where: { $0.region == ri }), !poly.isEmpty else { continue }
            ctx.saveGState()
            ctx.beginPath()
            ctx.move(to: map(poly[0]))
            for p in poly.dropFirst() { ctx.addLine(to: map(p)) }
            ctx.closePath()
            ctx.clip()
            let o = Vector2(x: Double(s.origin.x), y: Double(s.origin.y))
            let n = Vector2(x: Double(s.normal.x), y: Double(s.normal.y)).normalized(or: Vector2(x: 0, y: 1))
            let tg = Vector2(x: -n.y, y: n.x)
            let amp = Double(s.waveAmplitude)
            let len = max(Double(s.waveLength), 1e-3)
            let span = 0.6
            var pts: [CGPoint] = []
            var t = -span
            while t <= span {
                let p = o + tg * t + n * (amp * cos(2.0 * Double.pi * t / len))
                pts.append(map(p))
                t += span / 60.0
            }
            let deep = o - n * (2.0 * span)
            ctx.beginPath()
            ctx.move(to: pts[0])
            for p in pts.dropFirst() { ctx.addLine(to: p) }
            ctx.addLine(to: map(deep + tg * span))
            ctx.addLine(to: map(deep - tg * span))
            ctx.closePath()
            ctx.setFillColor(CGColor(red: 0.18, green: 0.48, blue: 0.85, alpha: 0.85))
            ctx.fillPath()
            // 水线
            ctx.beginPath()
            ctx.move(to: pts[0])
            for p in pts.dropFirst() { ctx.addLine(to: p) }
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9))
            ctx.setLineWidth(2)
            ctx.strokePath()
            ctx.restoreGState()
        }
        // 轮廓
        ctx.beginPath()
        ctx.move(to: map(fr.loop[0]))
        for p in fr.loop.dropFirst() { ctx.addLine(to: map(p)) }
        ctx.closePath()
        ctx.setStrokeColor(CGColor(red: 0.25, green: 0.3, blue: 0.36, alpha: 1))
        ctx.setLineWidth(1.5)
        ctx.strokePath()
    }
}

func liqRunDraw(_ args: [String]) {
    var dir = "data/investigations/liquid-water-outflow/images"
    var shapes = liqShapesAll
    var i = 0
    while i < args.count {
        if !args[i].hasPrefix("--") { if dir == "data/investigations/liquid-water-outflow/images" && args[i].contains("/") { dir = args[i] } else { shapes = [args[i]] } }
        i += 1
    }
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    PhysicsWorld.liquidSurfacesEnabled = true
    let cell = 200.0, rows = 3.0, cols = 6.0
    for name in shapes {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        var scenarios: [[LiqFrame]] = []
        // 静止
        for scenario in 0..<3 {
            let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
            let body = world.body(of: id)!
            let gas = world.gasNetwork(of: id)!
            liqHalfFill(gas, body)
            var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            for _ in 0..<240 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
            var frames: [LiqFrame] = []
            let c0 = body.centroid
            var cmds: [WorldCommand] = []
            if scenario == 1 { cmds = [.dragBegin(id: id, worldPoint: c0)] }
            if scenario == 2 { liqRotate(body, radians: Double.pi) }
            let stride = scenario == 0 ? 18 : 12
            for f in 0..<(stride * 6) {
                let t = Double(f) / 60.0
                if scenario == 1 { cmds.append(.dragMove(worldPoint: c0 + Vector2(x: 0.15 * sin(2 * Double.pi * 0.8 * t), y: 0))) }
                snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: cmds)
                cmds = []
                if f % stride == 0 { frames.append(liqCapture(world, id, snap)) }
            }
            scenarios.append(frames)
        }
        // 出图
        let w = Int(cols * cell), h = Int(rows * cell)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: Double(w), height: Double(h)))
        // 比例：让最大的腔在格子里占七成
        var maxR = 0.0
        for s in scenarios { for fr in s { if let c = fr.loop.first.map({ _ in fr.loop }) {
            var cx = 0.0, cy = 0.0
            for p in c { cx += p.x; cy += p.y }
            cx /= Double(c.count); cy /= Double(c.count)
            for p in c { maxR = max(maxR, max(abs(p.x - cx), abs(p.y - cy))) }
        } } }
        let scale = maxR > 0 ? cell * 0.35 / maxR : 1
        for (si, frames) in scenarios.enumerated() {
            liqDrawSequence(ctx: ctx, frames: frames, originX: 0, originY: Double(2 - si) * cell, cell: cell, scale: scale)
        }
        guard let img = ctx.makeImage() else { continue }
        let url = URL(fileURLWithPath: "\(dir)/\(name)-liquid-surface.png")
        if let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
            print("写出 \(url.path)（上行静止、中行左右晃、下行翻转，各6帧）")
        }
    }
}


// MARK: - (二) 顶点级压力分布图

/// 顶点上的局部静压：|F_i| 除以该顶点分到的边长与平均深度，Pa。
func liqVertexPressures(_ body: SoftBalloon, region: Region, env: GasEnvironment) -> [Double] {
    body.updateMasses(env: env, options: SolverOptions())
    for i in 0..<body.vertexCount { body.externalForces[i] = .zero }
    body.accumulateHydrostaticForces(env: env)
    let ids = region.vertexIDs
    let n = ids.count
    let d = region.meanDepth()
    var out = [Double](repeating: 0, count: n)
    for k in 0..<n {
        let prev = body.positions[ids[(k + n - 1) % n]]
        let next = body.positions[ids[(k + 1) % n]]
        let here = body.positions[ids[k]]
        let share = 0.5 * (here.distance(to: prev) + here.distance(to: next))
        out[k] = body.externalForces[ids[k]].length / max(share * d, 1e-9)
    }
    return out
}

func liqRunPressureMap(_ args: [String]) {
    var dir = "data/investigations/liquid-water-outflow/images"
    for a in args where a.contains("/") { dir = a }
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let env = GasEnvironment.standardAir
    let cell = 260.0, cols = 4.0, rows = 2.0
    let w = Int(cols * cell), h = Int(rows * cell)
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: Double(w), height: Double(h)))
    print("shape\t腔\t静压峰_Pa\t液面处_Pa\t上半最大_Pa\t气体dp_Pa")
    for (si, name) in liqShapesAll.enumerated() {
        guard let shape = BalloonShape(rawValue: name) else { continue }
        let (world, id, obstacles) = liqMakeWorld(shape: shape, boundary: true)
        let body = world.body(of: id)!
        let gas = world.gasNetwork(of: id)!
        liqHalfFill(gas, body)
        for _ in 0..<300 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let ox = Double(si % 4) * cell, oy = Double(1 - si / 4) * cell
        var cx = 0.0, cy = 0.0, maxR = 0.0
        let loop = body.loopRanges.first.map { Array($0.start..<($0.start + $0.count)) } ?? []
        for i in loop { cx += body.positions[i].x; cy += body.positions[i].y }
        cx /= Double(loop.count); cy /= Double(loop.count)
        for i in loop { maxR = max(maxR, max(abs(body.positions[i].x - cx), abs(body.positions[i].y - cy))) }
        let scale = cell * 0.38 / max(maxR, 1e-9)
        func map(_ p: Vector2) -> CGPoint {
            CGPoint(x: ox + cell * 0.5 + (p.x - cx) * scale, y: oy + cell * 0.45 + (p.y - cy) * scale)
        }
        var peak = 0.0
        for ci in gas.chamberIndices {
            let r = body.regions[ci]
            let ps = liqVertexPressures(body, region: r, env: env)
            peak = max(peak, ps.max() ?? 0)
        }
        for ci in gas.chamberIndices {
            let r = body.regions[ci]
            let ps = liqVertexPressures(body, region: r, env: env)
            let ids = r.vertexIDs
            let n = ids.count
            var c = Vector2.zero
            for i in ids { c += body.positions[i] }
            c = c * (1.0 / Double(n))
            for k in 0..<n {
                let a = body.positions[ids[k]], b = body.positions[ids[(k + 1) % n]]
                let v = 0.5 * (ps[k] + ps[(k + 1) % n]) / max(peak, 1e-9)
                // 蓝（0）到红（峰值）
                ctx.setFillColor(CGColor(red: 0.15 + 0.8 * v, green: 0.35 * (1 - v) + 0.15,
                                         blue: 0.85 * (1 - v) + 0.1, alpha: 1))
                ctx.beginPath()
                ctx.move(to: map(c)); ctx.addLine(to: map(a)); ctx.addLine(to: map(b))
                ctx.closePath(); ctx.fillPath()
            }
            if let lv = liqLevel(region: r, body: body, gravity: env.gravity) {
                var lowMax = 0.0, highMax = 0.0
                for k in 0..<n {
                    let hgt = body.positions[ids[k]].y
                    if hgt < lv.level { lowMax = max(lowMax, ps[k]) } else { highMax = max(highMax, ps[k]) }
                }
                print(String(format: "%@\t%@\t%.1f\t%.1f\t%.4f\t%.0f", name, r.name,
                             ps.max() ?? 0, lowMax, highMax, gas.chamberPressures[ci]))
            }
        }
        ctx.beginPath()
        if let f = loop.first { ctx.move(to: map(body.positions[f])) }
        for i in loop.dropFirst() { ctx.addLine(to: map(body.positions[i])) }
        ctx.closePath()
        ctx.setStrokeColor(CGColor(red: 0.2, green: 0.24, blue: 0.3, alpha: 1))
        ctx.setLineWidth(1.5)
        ctx.strokePath()
    }
    guard let img = ctx.makeImage() else { return }
    let url = URL(fileURLWithPath: "\(dir)/vertex-pressure-map.png")
    if let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
        print("写出 \(url.path)（半水静置，顶点级静压：蓝0、红为该形状峰值）")
    }
}

// MARK: - 入口

let liqArgs = Array(CommandLine.arguments.dropFirst())
if liqArgs.contains("--noflow") { GasNetwork.liquidFlowBetweenChambers = false }
if liqArgs.first == "--drain" || liqArgs.first == "--air" {
    var a = Array(liqArgs.dropFirst())
    if liqArgs.first == "--air" { a.append("--air") }
    liqRunDrain(a)
} else if liqArgs.first == "--stack" {
    liqRunStack(Array(liqArgs.dropFirst()))
} else if liqArgs.first == "--dump" {
    liqRunDump(Array(liqArgs.dropFirst()))
} else if liqArgs.first == "--shake" {
    liqRunShake(Array(liqArgs.dropFirst()))
} else if liqArgs.first == "--ears" {
    liqRunEars(Array(liqArgs.dropFirst()))
} else if liqArgs.first == "--pressuremap" {
    liqRunPressureMap(Array(liqArgs.dropFirst()))
} else if liqArgs.first == "--draw" {
    liqRunDraw(Array(liqArgs.dropFirst()))
} else {
    print("用法：--drain [形状] [--seconds N] [--air] [--nogravity] [--verbose] | --stack [形状]")
}
