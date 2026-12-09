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

    /// 无法拿到Dock AX元素且仅看到全屏容器时，由屏的可见区退回推测非自动隐藏的Dock栏体。
    static func fallbackDockRect(frame: NSRect, visibleFrame: NSRect, edge: Edge) -> NSRect? {
        let candidate: NSRect
        switch edge {
        case .bottom:
            candidate = NSRect(x: frame.minX, y: frame.minY,
                               width: frame.width, height: visibleFrame.minY - frame.minY)
        case .left:
            candidate = NSRect(x: frame.minX, y: frame.minY,
                               width: visibleFrame.minX - frame.minX, height: frame.height)
        case .right:
            candidate = NSRect(x: visibleFrame.maxX, y: frame.minY,
                               width: frame.maxX - visibleFrame.maxX, height: frame.height)
        }
        return backgroundRect(candidate, screens: [frame], edge: edge)
    }

    private static func isFinitePositive(_ rect: NSRect) -> Bool {
        !rect.isNull && rect.origin.x.isFinite && rect.origin.y.isFinite
            && rect.size.width.isFinite && rect.size.height.isFinite
            && rect.maxX.isFinite && rect.maxY.isFinite
            && rect.size.width > 0 && rect.size.height > 0
    }

    /// 物理障碍用的Dock栏体：把识别出的栏体沿Dock所在屏幕边缘向屏外延伸一整块屏幕的深度。
    /// 栏体与屏幕边缘之间的留白、以及滑入时栏体下方，都没有气球能待的位置；
    /// 不延伸时，最近边是贴着屏幕边缘的那条，栏体里的顶点被推向屏幕边缘、卡在栏体里（前台测试步5）。
    /// 延伸后，屏内任何一点离屏外那条边都比离屏内那条边远，顶点只会被推回屏内一侧。
    /// 只用于物理障碍；Dock点击保护区仍用识别出的栏体本身。
    /// 延伸只进入屏外：相邻的另一块屏幕在那一侧时，延伸到它的边缘为止（贴边相邻时不延伸）。
    static func physicsObstacleRect(_ background: NSRect, screens: [NSRect], edge: Edge) -> NSRect {
        let valid = screens.filter { isFinitePositive($0) }
        guard let screen = valid.first(where: { $0.intersects(background) }) else { return background }
        let others = valid.filter { $0 != screen }
        switch edge {
        case .bottom:
            var depth = screen.height
            for o in others where o.maxX > background.minX && o.minX < background.maxX && o.maxY <= screen.minY {
                depth = min(depth, screen.minY - o.maxY)
            }
            let minY = min(background.minY, screen.minY - depth)
            return NSRect(x: background.minX, y: minY, width: background.width, height: background.maxY - minY)
        case .left:
            var depth = screen.width
            for o in others where o.maxY > background.minY && o.minY < background.maxY && o.maxX <= screen.minX {
                depth = min(depth, screen.minX - o.maxX)
            }
            let minX = min(background.minX, screen.minX - depth)
            return NSRect(x: minX, y: background.minY, width: background.maxX - minX, height: background.height)
        case .right:
            var depth = screen.width
            for o in others where o.maxY > background.minY && o.minY < background.maxY && o.minX >= screen.maxX {
                depth = min(depth, o.minX - screen.maxX)
            }
            let maxX = max(background.maxX, screen.maxX + depth)
            return NSRect(x: background.minX, y: background.minY, width: maxX - background.minX, height: background.height)
        }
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
