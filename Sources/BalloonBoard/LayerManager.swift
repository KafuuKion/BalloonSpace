import AppKit
import QuartzCore
import BalloonCore

/// 层级管理（P3核心 / P6双层迁移）：每块显示器三张透明穿透表面（后方：桌面层之上；窗口层：浮动层；前方：状态栏之下），
/// 每张表面持有一个`CAMetalLayer`（渲染管线由模块开发agent接入）；按快照里每只气球的`layer`决定它画在哪张表面（归属切换在帧边界完成）。
/// Metal管线到位前，用CoreGraphics在占位`CALayer`上画软体多边形（颜色按气球颜色，透明度随λ），使物理与追踪能被观察。
final class LayerManager {
    private final class OverlayWindow: NSWindow {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    private final class PlaceholderLayer: CALayer {
        var buffers: [BalloonMeshBuffers] = []
        var polygons: [(points: [NSPoint], color: NSColor, alpha: CGFloat)] = []
        var connections: [(NSPoint, NSPoint)] = []

        override func draw(in ctx: CGContext) {
            ctx.setLineJoin(.round)
            for poly in polygons where poly.points.count >= 3 {
                ctx.beginPath()
                ctx.move(to: poly.points[0])
                for p in poly.points.dropFirst() { ctx.addLine(to: p) }
                ctx.closePath()
                ctx.setFillColor(poly.color.withAlphaComponent(poly.alpha).cgColor)
                ctx.fillPath()
                ctx.beginPath()
                ctx.move(to: poly.points[0])
                for p in poly.points.dropFirst() { ctx.addLine(to: p) }
                ctx.closePath()
                ctx.setStrokeColor(poly.color.blended(withFraction: 0.35, of: .black)?.withAlphaComponent(0.9).cgColor ?? NSColor.black.cgColor)
                ctx.setLineWidth(1.5)
                ctx.strokePath()
            }
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.7).cgColor)
            ctx.setLineWidth(1.2)
            for (a, b) in connections {
                ctx.beginPath()
                ctx.move(to: a)
                ctx.addLine(to: b)
                ctx.strokePath()
            }
        }
    }

    private struct Surface {
        var window: OverlayWindow
        var metalLayer: CAMetalLayer
        var placeholder: PlaceholderLayer
        var screenFrame: NSRect
        var displayID: Int
        var layer: BalloonLayer
    }

    private var surfaces: [Surface] = []
    /// 每层的窗口级别：后方在桌面之上，窗口层在普通窗口之上（浮动），前方在浮动面板之上、菜单栏之下。
    static func windowLevel(for layer: BalloonLayer) -> NSWindow.Level {
        switch layer {
        case .behind: return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        case .normal: return .floating
        case .front: return NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) - 1)
        }
    }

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
        let placeholder = PlaceholderLayer()
        placeholder.frame = view.bounds
        placeholder.contentsScale = screen.backingScaleFactor
        placeholder.needsDisplayOnBoundsChange = true
        view.layer?.addSublayer(metal)
        view.layer?.addSublayer(placeholder)
        window.contentView = view
        window.orderFrontRegardless()
        return Surface(window: window, metalLayer: metal, placeholder: placeholder, screenFrame: screen.frame, displayID: displayID, layer: layer)
    }

    /// 帧边界：按快照把每只气球分派到「所在显示器 × 层级」的表面并绘制占位图形。
    func render(_ snapshot: WorldSnapshot, displays: DisplayManager) {
        var byKey: [String: [(points: [NSPoint], color: NSColor, alpha: CGFloat)]] = [:]
        var connectionsByKey: [String: [(NSPoint, NSPoint)]] = [:]
        for b in snapshot.balloons {
            let center = displays.toPoints(b.centroid)
            guard let surface = surfaces.first(where: { $0.layer == b.layer && $0.screenFrame.contains(center) })
                ?? surfaces.first(where: { $0.layer == b.layer }) else { continue }
            let key = "\(surface.displayID)/\(surface.layer.rawValue)"
            let origin = surface.screenFrame.origin
            let pts = b.vertices.map { v -> NSPoint in
                let p = displays.toPoints(v)
                return NSPoint(x: p.x - origin.x, y: p.y - origin.y)
            }
            let lamMean = b.lambdaPerVertex.isEmpty ? 4.35 : Double(b.lambdaPerVertex.reduce(0, +)) / Double(b.lambdaPerVertex.count)
            // 透明度随拉伸比：越薄越透明（P3的t = t0/λ²口径的简化）
            let alpha = CGFloat(min(0.95, max(0.25, 0.9 - 0.12 * (lamMean - 1.0))))
            let color = NSColor(calibratedRed: b.color.red, green: b.color.green, blue: b.color.blue, alpha: 1)
            byKey[key, default: []].append((pts, color, alpha))
        }
        for c in snapshot.connections where c.isActive {
            guard let a = snapshot.balloons.first(where: { $0.id == c.balloonA }) else { continue }
            let center = displays.toPoints(a.centroid)
            guard let surface = surfaces.first(where: { $0.layer == a.layer && $0.screenFrame.contains(center) }) else { continue }
            let key = "\(surface.displayID)/\(surface.layer.rawValue)"
            let o = surface.screenFrame.origin
            let pa = displays.toPoints(c.endpointA), pb = displays.toPoints(c.endpointB)
            connectionsByKey[key, default: []].append((NSPoint(x: pa.x - o.x, y: pa.y - o.y), NSPoint(x: pb.x - o.x, y: pb.y - o.y)))
        }
        for s in surfaces {
            let key = "\(s.displayID)/\(s.layer.rawValue)"
            let polys = byKey[key] ?? []
            let conns = connectionsByKey[key] ?? []
            // 空表面且上一帧也为空时不重绘（占位CG绘制整屏透明层开销大，Metal管线到位后移除）
            if polys.isEmpty && conns.isEmpty && s.placeholder.polygons.isEmpty && s.placeholder.connections.isEmpty { continue }
            s.placeholder.polygons = polys
            s.placeholder.connections = conns
            s.placeholder.setNeedsDisplay()
        }
    }
}
