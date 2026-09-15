import AppKit
import QuartzCore
import BalloonCore

/// 层级管理（P3核心 / P6双层迁移）：每块显示器三张透明穿透表面（后方：桌面层之上；窗口层：浮动层；前方：状态栏之下），
/// 每张表面持有一个`CAMetalLayer`（渲染管线由模块开发agent接入）；按快照里每只气球的`layer`决定它画在哪张表面（归属切换在帧边界完成）。
/// 渲染由`BalloonRenderer`（Metal）负责。CoreGraphics占位绘制已随Metal管线接入归档到`__deprecated/`。
final class LayerManager {
    private final class OverlayWindow: NSWindow {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    private struct Surface {
        var window: OverlayWindow
        var metalLayer: CAMetalLayer
        var screenFrame: NSRect
        var displayID: Int
        var layer: BalloonLayer
        /// 上一帧画过东西（空了要再清一次，之后就不必每帧提交）。
        var hadContent = false
    }

    private var surfaces: [Surface] = []
    /// Metal渲染管线（无可用设备时为nil，退回占位绘制）。
    private(set) var renderer = BalloonRenderer()
    /// 本帧的窗口障碍物（渲染阶段的窗口矩形外投影要用，指引3.2第12条）。
    var windows: [WindowObstacle] = []
    /// 每层的窗口级别：后方在桌面之上，窗口层在普通窗口之上（浮动），前方在浮动面板之上、菜单栏之下。
    static func windowLevel(for layer: BalloonLayer) -> NSWindow.Level {
        switch layer {
        case .behind: return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        case .normal: return .floating
        case .front: return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) - 1)
        }
    }

    /// 资产注册：世界与渲染器各建一份（渲染器额外建轮廓细分网格与索引缓冲）。
    func register(asset: BalloonMeshAsset) { renderer?.register(asset: asset) }

    /// 供渲染管线取用的Metal层（每显示器每层一个）。
    func metalLayer(displayID: Int, layer: BalloonLayer) -> CAMetalLayer? {
        surfaces.first { $0.displayID == displayID && $0.layer == layer }?.metalLayer
    }

    func rebuild(displays: DisplayManager) {
        surfaces.forEach { $0.window.orderOut(nil) }
        surfaces.removeAll()
        for screen in displays.selectedScreens {
            let id = Int(displays.displayID(of: screen))
            for layer in BalloonLayer.allCases {
                surfaces.append(makeSurface(screen: screen, displayID: id, layer: layer))
            }
        }
    }

    private func makeSurface(screen: NSScreen, displayID: Int, layer: BalloonLayer) -> Surface {
        let window = OverlayWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false, screen: screen)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        // Q34：跨所有桌面Space同一批气球；不带.fullScreenAuxiliary，原生全屏Space内不显示气球
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.level = LayerManager.windowLevel(for: layer)
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        let metal = CAMetalLayer()
        metal.frame = view.bounds
        metal.isOpaque = false
        metal.pixelFormat = .bgra8Unorm
        metal.contentsScale = screen.backingScaleFactor
        view.layer?.addSublayer(metal)
        window.contentView = view
        window.orderFrontRegardless()
        metal.drawableSize = CGSize(width: view.bounds.width * screen.backingScaleFactor,
                                    height: view.bounds.height * screen.backingScaleFactor)
        return Surface(window: window, metalLayer: metal, screenFrame: screen.frame, displayID: displayID, layer: layer)
    }

    /// 帧边界：按快照把每只气球分派到「所在显示器 × 层级」的表面，交给Metal渲染管线。
    func render(_ snapshot: WorldSnapshot, displays: DisplayManager) {
        guard let renderer else { return }
        let registered = renderer.registeredShapes
        var byKey: [String: [BalloonSnapshot]] = [:]
        for b in snapshot.balloons where registered.contains(b.shape.rawValue) {
            let center = displays.toPoints(b.centroid)
            guard let surface = surfaces.first(where: { $0.layer == b.layer && $0.screenFrame.contains(center) })
                ?? surfaces.first(where: { $0.layer == b.layer }) else { continue }
            byKey["\(surface.displayID)/\(surface.layer.rawValue)", default: []].append(b)
        }
        var linesByKey: [String: [(Vector2, Vector2)]] = [:]
        for c in snapshot.connections where c.isActive {
            guard let a = snapshot.balloons.first(where: { $0.id == c.balloonA }) else { continue }
            let center = displays.toPoints(a.centroid)
            guard let surface = surfaces.first(where: { $0.layer == a.layer && $0.screenFrame.contains(center) })
                ?? surfaces.first(where: { $0.layer == a.layer }) else { continue }
            let pa = Vector2(x: Double(c.endpointA.x), y: Double(c.endpointA.y))
            let pb = Vector2(x: Double(c.endpointB.x), y: Double(c.endpointB.y))
            linesByKey["\(surface.displayID)/\(surface.layer.rawValue)", default: []].append((pa, pb))
        }
        // 连接线半宽取1.5 pt
        let halfWidth = displays.metersFromPoints(1.5)
        for (index, s) in surfaces.enumerated() {
            let key = "\(s.displayID)/\(s.layer.rawValue)"
            let list = byKey[key] ?? []
            let lines = linesByKey[key] ?? []
            // 本帧与上帧都空时不提交（整屏透明层的提交也要花电）
            if list.isEmpty && lines.isEmpty && !s.hadContent { continue }
            let world = displays.toWorld(s.screenFrame)
            _ = renderer.render(layer: s.metalLayer, balloons: list, windows: windows,
                                origin: Vector2(x: world.minX, y: world.minY),
                                sizeMeters: Vector2(x: world.width, y: world.height),
                                connections: lines, connectionHalfWidth: halfWidth)
            surfaces[index].hadContent = !list.isEmpty || !lines.isEmpty
        }
    }
}
