import Foundation

/// 气球所在层级。Q19已确认：只有同一层级的气球互碰，不同层级不互碰；普通窗口只阻挡同层气球，真实Dock背景可显式阻挡所有层。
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
    /// 真实Dock背景阻挡所有气球层级，普通窗口保持同层规则。
    public var blocksAllBalloonLayers: Bool
    /// 圆角半径（与`frame`同单位；约10 pt折算到世界尺度）。
    public var cornerRadius: Double

    public init(
        id: Int,
        frame: BoardRect,
        previousFrame: BoardRect? = nil,
        velocity: Vector2 = .zero,
        layer: BalloonLayer = .normal,
        cornerRadius: Double = 0,
        blocksAllBalloonLayers: Bool = false
    ) {
        self.id = id
        self.frame = frame
        self.previousFrame = previousFrame
        self.velocity = velocity
        self.layer = layer
        self.cornerRadius = cornerRadius
        self.blocksAllBalloonLayers = blocksAllBalloonLayers
    }

    /// 圆角矩形符号距离场。
    public var sdf: RoundedRectSDF { RoundedRectSDF(rect: frame, cornerRadius: cornerRadius) }
}

/// 一块显示器的允许区域（米，世界坐标）。多显示器五种模式的区域计算属`DisplayManager`，世界只消费结果。
public struct DisplayRegion: Equatable, Codable, Sendable {
    public var id: Int
    public var frame: BoardRect

    public init(id: Int, frame: BoardRect) {
        self.id = id
        self.frame = frame
    }

    /// Return a horizontal offset toward the nearest display on the balloon's row.
    /// Inset the target by the balloon's half width so the pull does not taper
    /// to zero against the screen edge while the balloon is still outside.
    static func lateralAttractionOffset(for body: BoardRect, displays: [DisplayRegion]) -> Double? {
        let center = body.center
        var closest: (offset: Double, screenWidth: Double)?
        for display in displays where center.y >= display.frame.minY && center.y <= display.frame.maxY {
            let offset = min(max(center.x, display.frame.minX), display.frame.maxX) - center.x
            if offset == 0 { return nil }
            if closest.map({ abs(offset) < abs($0.offset) }) ?? true {
                closest = (offset, display.frame.width)
            }
        }
        guard let closest else { return nil }
        let inset = min(body.width, closest.screenWidth) / 2
        return closest.offset + (closest.offset > 0 ? inset : -inset)
    }
}

/// 一个曾经追踪过的窗口为什么不在当前屏幕障碍物里。
///
/// 关闭和最小化会解除球窗连接。`retainedOffscreen`与`unconfirmed`只停止施力，保留连接和稳定窗口ID。
/// 屏幕窗口列表缺一次席不能单独产生关闭或最小化。
public enum WindowLifecycleReason: String, Sendable, Equatable, Hashable {
    /// 完整列表这一次没查到，或查到的是空表。不能据此当成关闭。
    case unconfirmed
    /// 完整列表仍有该窗口ID，但它不在当前屏幕障碍物里。
    /// 切到其他Space、最小化、隐藏和把窗口移出屏幕在公开窗口字典里都是这个签名。
    case retainedOffscreen
    /// 已经有与该CGWindowID对应的最小化确认。单次离屏不是这种确认。
    case minimized
    /// 完整列表查询成功且非空，其中没有该窗口ID。
    case closed

    /// 同一窗口ID同时出现多条原因时保留等级更高的一条。窗口重新出现在当前列表里时，这些原因全部取消。
    public var confirmationRank: Int {
        switch self {
        case .unconfirmed: return 0
        case .retainedOffscreen: return 1
        case .minimized: return 2
        case .closed: return 3
        }
    }

    public var disconnectsConnection: Bool {
        switch self {
        case .closed, .minimized: return true
        case .retainedOffscreen, .unconfirmed: return false
        }
    }
}

/// 某一扇已追踪窗口的生命周期原因。`windowID`是产品稳定窗口ID，也是CGWindowID。
public struct WindowLifecycleEvent: Sendable, Equatable, Hashable {
    public var windowID: Int
    public var reason: WindowLifecycleReason

    public init(windowID: Int, reason: WindowLifecycleReason) {
        self.windowID = windowID
        self.reason = reason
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
    /// 要解除球窗连接的稳定窗口ID。只包含已确认的关闭和最小化，不含仅离开当前屏幕的窗口。
    /// 没有配套`windowLifecycleEvents`的ID沿用原先的含义：完整列表已经查不到，按关闭处理。
    public var removedWindowIDs: [Int]
    /// 已追踪窗口离开当前屏幕障碍物的原因。当前列表里仍然在场的ID不应留在这里。
    public var windowLifecycleEvents: [WindowLifecycleEvent]

    public init(timestamp: Double = 0, displays: [DisplayRegion] = [], windows: [WindowObstacle] = [],
                removedWindowIDs: [Int] = [], windowLifecycleEvents: [WindowLifecycleEvent] = []) {
        self.timestamp = timestamp
        self.displays = displays
        self.windows = windows
        self.removedWindowIDs = removedWindowIDs
        self.windowLifecycleEvents = windowLifecycleEvents
    }

    /// 合并同一窗口ID的原因，再去掉当前窗口列表里仍在场的ID。
    ///
    /// 顺序是：先按`confirmationRank`保留更明确的一条，关闭高于最小化，最小化高于仍在完整列表中的离屏，离屏高于查询失败。
    /// 然后只要该ID出现在`presentWindowIDs`，本帧就不对它解除连接，也不把它继续当成离屏。
    /// 只有`removedWindowIDs`、没有对应事件的ID按关闭并入。已经有事件的ID不再被这个旧字段改成关闭。
    public static func resolvedWindowLifecycleEvents(presentWindowIDs: Set<Int>, events: [WindowLifecycleEvent],
                                                     removedWindowIDs: [Int] = []) -> [WindowLifecycleEvent] {
        var reasons: [Int: WindowLifecycleReason] = [:]
        func note(_ id: Int, _ reason: WindowLifecycleReason) {
            guard !presentWindowIDs.contains(id) else { return }
            if let existing = reasons[id], existing.confirmationRank >= reason.confirmationRank { return }
            reasons[id] = reason
        }
        let explicitIDs = Set(events.map(\.windowID))
        for event in events { note(event.windowID, event.reason) }
        for id in removedWindowIDs where !explicitIDs.contains(id) { note(id, .closed) }
        return reasons.keys.sorted().map { WindowLifecycleEvent(windowID: $0, reason: reasons[$0]!) }
    }

    /// 本帧应解除连接的稳定窗口ID。离屏未确认和查询失败都不在内。
    public static func disconnectingWindowIDs(presentWindowIDs: Set<Int>, events: [WindowLifecycleEvent],
                                              removedWindowIDs: [Int] = []) -> [Int] {
        resolvedWindowLifecycleEvents(presentWindowIDs: presentWindowIDs, events: events,
                                      removedWindowIDs: removedWindowIDs).compactMap { event in
            event.reason.disconnectsConnection ? event.windowID : nil
        }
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
