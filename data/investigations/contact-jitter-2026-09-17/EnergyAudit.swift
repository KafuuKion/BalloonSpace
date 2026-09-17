import Foundation

/// 逐阶段能量收支审计（诊断用，默认关闭，零开销）。
///
/// XPBD里「能量」只能按**位置差回算的速度**来记：位置约束阶段不碰`velocities`，
/// 而`endSubstep`会把速度整体改写成`(p - p_prev)/dt`。所以一个阶段有没有注入能量，
/// 取决于它把`p - p_prev`改成了什么，而不是它有没有碰速度数组。
/// 这与决策91的角动量审计`angularMomentum(dt:)`同一口径。
///
/// 每只气球有两个阶段区间：
/// - `.velocity`：`beginSubstep`里从`previousPositions = positions`到位置积分之前，
///   这段时间`p - p_prev`恒为0，能量必须读`velocities`；
/// - `.implied`：位置积分之后到`endSubstep`速度回算之前，读`(p - p_prev)/dt`。
/// 两次切换都发生在两种读数**恒等**的瞬间，所以整条链是连续的、可望远镜求和的。
public enum EnergyPhase {
    case velocity
    case implied
}

public struct EnergyTriple {
    public var total = 0.0
    public var rigid = 0.0
    public var deform = 0.0
    public init() {}
    public init(total: Double, rigid: Double, deform: Double) {
        self.total = total; self.rigid = rigid; self.deform = deform
    }
    public static func - (a: EnergyTriple, b: EnergyTriple) -> EnergyTriple {
        EnergyTriple(total: a.total - b.total, rigid: a.rigid - b.rigid, deform: a.deform - b.deform)
    }
    public static func += (a: inout EnergyTriple, b: EnergyTriple) {
        a.total += b.total; a.rigid += b.rigid; a.deform += b.deform
    }
}

public enum EnergyAudit {
    /// 总开关。关闭时所有`probe`是一次布尔判断。
    public static var enabled = false
    /// 参与统计的气球（每个子步由`PhysicsWorld`装填）。
    public static var bodies: [SoftBalloon] = []
    public static var dt: Double = 1.0 / 240.0

    private static var last = EnergyTriple()
    private static var lastPrev: [[Vector2]] = []
    /// 每个阶段搬动`previousPositions`的总距离（Σ|Δp_prev|，m）与它折算的速度量级。
    public private(set) static var transport: [String: Double] = [:]
    /// 盯住的接触顶点：逐阶段记它们沿`watchNormal`的位移，用来看「是谁在接触之后又把它按回墙里」。
    public static var watchBody: SoftBalloon?
    public static var watchVertices: [Int] = []
    public static var watchNormal = Vector2(x: 0, y: 1)
    public private(set) static var watchMove: [String: Double] = [:]
    private static var lastWatch: [Vector2] = []
    public private(set) static var order: [String] = []
    public private(set) static var sums: [String: EnergyTriple] = [:]
    public private(set) static var substeps = 0
    /// 正负分开记，用于判断「净值小」是不是两个大数相消。
    public private(set) static var positives: [String: Double] = [:]
    public private(set) static var negatives: [String: Double] = [:]

    public static func reset() {
        order.removeAll(); sums.removeAll(); positives.removeAll(); negatives.removeAll()
        substeps = 0
        trueKE = 0; readKE = 0; trueReadSamples = 0
        last = EnergyTriple()
        transport.removeAll()
        lastPrev.removeAll()
        watchMove.removeAll()
        lastWatch.removeAll()
    }

    /// 子步开始时调用：装填气球、记一次「子步之外」的变化（帧级代码改了什么）。
    public static func beginSubstep(bodies b: [SoftBalloon], dt d: Double) {
        guard enabled else { return }
        bodies = b
        dt = d
        substeps += 1
        lastPrev = b.map { $0.previousPositions }
        probe("子步之外（帧级）")
    }

    public static func measure() -> EnergyTriple {
        var t = EnergyTriple()
        for b in bodies { t += b.auditEnergy(dt: dt) }
        return t
    }

    /// 记一个阶段：当前读数与上次读数之差归到`stage`名下。
    @inline(__always)
    public static func probe(_ stage: String) {
        guard enabled else { return }
        let now = measure()
        let d = now - last
        last = now
        if sums[stage] == nil { order.append(stage); sums[stage] = EnergyTriple(); positives[stage] = 0; negatives[stage] = 0; transport[stage] = 0 }
        sums[stage]! += d
        if d.total > 0 { positives[stage]! += d.total } else { negatives[stage]! += d.total }
        // 搬运量：这个阶段把多少`previousPositions`挪走了（不进速度回算的那部分位移）
        if lastPrev.count != bodies.count { lastPrev = bodies.map { $0.previousPositions } }
        var moved = 0.0
        for (k, b) in bodies.enumerated() where lastPrev[k].count == b.vertexCount {
            for i in 0..<b.vertexCount { moved += (b.previousPositions[i] - lastPrev[k][i]).length }
            lastPrev[k] = b.previousPositions
        }
        transport[stage]! += moved
        if let wb = watchBody, !watchVertices.isEmpty {
            if lastWatch.count != watchVertices.count { lastWatch = watchVertices.map { wb.positions[$0] } }
            var dn = 0.0
            for (j, v) in watchVertices.enumerated() {
                dn += (wb.positions[v] - lastWatch[j]).dot(watchNormal)
                lastWatch[j] = wb.positions[v]
            }
            watchMove[stage] = (watchMove[stage] ?? 0) + dn
        }
    }

    /// 子步末：把「真实几何位移算出来的动能」与「速度回算读到的动能」分开累加。
    /// 两者之差就是所有`previousPositions`搬运（膜的`membraneTransport`、接触的`shiftPrevious`）
    /// 凭空造出来的那一份速度——任务书里的假设（一）。
    public private(set) static var trueKE = 0.0
    public private(set) static var readKE = 0.0
    public private(set) static var trueReadSamples = 0
    public static func probeGhost() {
        guard enabled else { return }
        var t = 0.0, r = 0.0
        for b in bodies {
            guard b.auditStart.count == b.vertexCount else { continue }
            for i in 0..<b.vertexCount {
                let vTrue = (b.positions[i] - b.auditStart[i]) * (1.0 / dt)
                let vRead = b.velocities[i]
                t += 0.5 * b.masses[i] * vTrue.lengthSquared
                r += 0.5 * b.masses[i] * vRead.lengthSquared
            }
        }
        trueKE += t; readKE += r; trueReadSamples += 1
    }

    /// 把「当前读数」重新对齐（例如外部直接改了状态、不想算进任何阶段）。
    public static func rebase() {
        guard enabled else { return }
        last = measure()
    }
}
