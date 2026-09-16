import Foundation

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
                                 squeezeThreshold: Double, balloonSqueezeThreshold: Double? = nil) -> Bool {
        if isRetreated { return false }
        let balloonThreshold = balloonSqueezeThreshold ?? squeezeThreshold
        if (squeezeThreshold.isInfinite && balloonThreshold.isInfinite) || contacts.isEmpty {
            decay(dt)
            return false
        }
        // 对侧是窗口还是气球，阈值分开（决策125）：拖动时球撞球本来就该先变形，
        // 用窗口那一档的阈值会让它过早退避（需求方2026-09-16）。
        var opposedNormal: Vector2? = nil
        var opposedIsWindow = false
        outer: for (i, a) in contacts.enumerated() where a.windowID != nil {
            for (j, b) in contacts.enumerated() where j != i {
                if a.normal.dot(b.normal) < -0.55 {
                    opposedNormal = a.normal
                    opposedIsWindow = b.windowID != nil
                    break outer
                }
            }
        }
        guard let n = opposedNormal else {
            decay(dt)
            return false
        }
        let threshold = opposedIsWindow ? squeezeThreshold : balloonThreshold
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
