import AppKit

/// Dock窗口元数据没有公开的「背景栏」类型；只接受贴近Dock所在屏幕边缘的长条窗口。
enum DockGeometry {
    enum Edge: String { case bottom, left, right }

    private final class EdgeCache: @unchecked Sendable {
        let lock = NSLock()
        var edge: Edge = .bottom
        var expiresAt: Double = -.infinity
    }
    private static let edgeCache = EdgeCache()

    static func currentEdge() -> Edge {
        let now = ProcessInfo.processInfo.systemUptime
        edgeCache.lock.lock()
        if now < edgeCache.expiresAt {
            let cached = edgeCache.edge
            edgeCache.lock.unlock()
            return cached
        }
        edgeCache.lock.unlock()
        let value = UserDefaults.standard.persistentDomain(forName: "com.apple.dock")?["orientation"] as? String
        let edge = Edge(rawValue: value ?? "bottom") ?? .bottom
        edgeCache.lock.lock()
        edgeCache.edge = edge
        edgeCache.expiresAt = now + 1.0
        edgeCache.lock.unlock()
        return edge
    }

    /// 传入的矩形均为AppKit全局点坐标。无法匹配屏幕时不制造障碍物。
    static func backgroundRect(_ rect: NSRect, screens: [NSRect], edge: Edge) -> NSRect? {
        guard isFinitePositive(rect) else { return nil }
        for screen in screens where isFinitePositive(screen) && rect.intersects(screen) {
            let gap: CGFloat
            let length: CGFloat
            let thickness: CGFloat
            let crossSize: CGFloat
            switch edge {
            case .bottom:
                gap = rect.minY - screen.minY
                length = rect.width
                thickness = rect.height
                crossSize = screen.height
            case .left:
                gap = rect.minX - screen.minX
                length = rect.height
                thickness = rect.width
                crossSize = screen.width
            case .right:
                gap = screen.maxX - rect.maxX
                length = rect.height
                thickness = rect.width
                crossSize = screen.width
            }
            // 正值为屏内留白，负值为滑入/滑出时尚在屏外的部分。
            // 只使用CG实际窗口矩形，32点仅为识别容差，不扩张几何。
            guard gap <= 32, thickness >= 12, thickness <= min(260, crossSize / 3),
                  length >= 80, length >= thickness * 1.7 else { continue }
            let clipped = rect.intersection(screen)
            let visibleThickness = edge == .bottom ? clipped.height : clipped.width
            // 隐藏时可能仍有阴影或窄边出现在屏内。超过12点才作为候选栏体；
            // 这属于保守识别阈值，需解锁后的原生窗口数据验证，不能声称是系统规定。
            if visibleThickness > 12, clipped.width >= 1, clipped.height >= 1 { return clipped }
        }
        return nil
    }

    private static func isFinitePositive(_ rect: NSRect) -> Bool {
        !rect.isNull && rect.origin.x.isFinite && rect.origin.y.isFinite
            && rect.size.width.isFinite && rect.size.height.isFinite
            && rect.maxX.isFinite && rect.maxY.isFinite
            && rect.size.width > 0 && rect.size.height > 0
    }

    /// 自动隐藏Dock在最外缘接受唤起。每块屏幕同一朝向都保留12点，避免覆盖表面先吃掉点击。
    static func triggerRects(screens: [NSRect], edge: Edge, width: CGFloat = 12) -> [NSRect] {
        guard width.isFinite, width > 0 else { return [] }
        return screens.filter { isFinitePositive($0) }.map { screen in
            switch edge {
            case .bottom: return NSRect(x: screen.minX, y: screen.minY, width: screen.width, height: min(width, screen.height))
            case .left: return NSRect(x: screen.minX, y: screen.minY, width: min(width, screen.width), height: screen.height)
            case .right: return NSRect(x: screen.maxX - min(width, screen.width), y: screen.minY,
                                       width: min(width, screen.width), height: screen.height)
            }
        }
    }
}
