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
        if !isRetreated { return false }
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

    /// 外部强制复位（贴住解除、移除等）。
    public mutating func reset() {
        self = RetreatStateMachine()
    }

    private func rectsIntersect(_ a: BoardRect, _ b: BoardRect) -> Bool {
        a.minX <= b.maxX && b.minX <= a.maxX && a.minY <= b.maxY && b.minY <= a.maxY
    }
}
