import Foundation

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
    /// Previously tracked window IDs confirmed absent from the current user's full CG window list.
    /// A window missing only from the onscreen list (for example after a Space switch) is not included.
    public var removedWindowIDs: [Int]

    public init(timestamp: Double = 0, displays: [DisplayRegion] = [], windows: [WindowObstacle] = [],
                removedWindowIDs: [Int] = []) {
        self.timestamp = timestamp
        self.displays = displays
        self.windows = windows
        self.removedWindowIDs = removedWindowIDs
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
