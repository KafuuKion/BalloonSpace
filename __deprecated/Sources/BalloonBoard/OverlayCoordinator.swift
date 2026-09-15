import AppKit
import BalloonCore

private enum SurfaceKind {
    case interaction
    case desktop
}

private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class BalloonCanvasView: NSView {
    var snapshot: BalloonState?
    let screenFrame: NSRect
    let surface: SurfaceKind

    init(screenFrame: NSRect, surface: SurfaceKind) {
        self.screenFrame = screenFrame
        self.surface = surface
        super.init(frame: NSRect(origin: .zero, size: screenFrame.size))
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let snapshot else { return }
        let shouldDraw = (surface == .desktop) == snapshot.isBehindWindows
        guard shouldDraw else { return }

        let localCenter = NSPoint(
            x: snapshot.center.x - screenFrame.minX,
            y: snapshot.center.y - screenFrame.minY
        )
        let speed = min(snapshot.velocity.length / 850, 1)
        let deformation = min(0.24, snapshot.squeeze * 0.22 + speed * 0.035)
        let width = snapshot.radius * 2 * (1 + deformation)
        let height = snapshot.radius * 2 * (1 - deformation * 0.62)
        let bodyRect = NSRect(
            x: localCenter.x - width / 2,
            y: localCenter.y - height / 2,
            width: width,
            height: height
        )

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.2)
        shadow.shadowBlurRadius = 12
        shadow.shadowOffset = NSSize(width: 0, height: -5)
        shadow.set()

        let body = NSBezierPath(ovalIn: bodyRect)
        NSGradient(colors: [
            NSColor(calibratedRed: 0.52, green: 0.91, blue: 1.0, alpha: 0.96),
            NSColor(calibratedRed: 0.12, green: 0.55, blue: 0.92, alpha: 0.98),
            NSColor(calibratedRed: 0.08, green: 0.28, blue: 0.66, alpha: 0.98)
        ])?.draw(in: body, angle: 70)

        NSColor.white.withAlphaComponent(0.52).setFill()
        let highlight = NSBezierPath(ovalIn: NSRect(
            x: bodyRect.minX + bodyRect.width * 0.2,
            y: bodyRect.minY + bodyRect.height * 0.56,
            width: bodyRect.width * 0.22,
            height: bodyRect.height * 0.25
        ))
        highlight.fill()

        NSColor(calibratedRed: 0.07, green: 0.31, blue: 0.67, alpha: 0.96).setFill()
        let knot = NSBezierPath()
        knot.move(to: NSPoint(x: localCenter.x, y: bodyRect.minY + 4))
        knot.line(to: NSPoint(x: localCenter.x - 9, y: bodyRect.minY - 12))
        knot.line(to: NSPoint(x: localCenter.x + 9, y: bodyRect.minY - 12))
        knot.close()
        knot.fill()

        NSColor.white.withAlphaComponent(0.58).setStroke()
        let string = NSBezierPath()
        string.lineWidth = 1.2
        string.move(to: NSPoint(x: localCenter.x, y: bodyRect.minY - 11))
        string.curve(
            to: NSPoint(x: localCenter.x + 8, y: bodyRect.minY - 78),
            controlPoint1: NSPoint(x: localCenter.x - 14, y: bodyRect.minY - 34),
            controlPoint2: NSPoint(x: localCenter.x + 18, y: bodyRect.minY - 54)
        )
        string.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class OverlayCoordinator {
    private var windows: [OverlayWindow] = []
    private var canvases: [BalloonCanvasView] = []

    func rebuild() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        canvases.removeAll()

        for screen in NSScreen.screens {
            makeSurface(for: screen, kind: .desktop)
            makeSurface(for: screen, kind: .interaction)
        }
    }

    func render(_ snapshot: BalloonState) {
        for canvas in canvases {
            canvas.snapshot = snapshot
            canvas.needsDisplay = true
        }
    }

    private func makeSurface(for screen: NSScreen, kind: SurfaceKind) {
        let window = OverlayWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.level = kind == .interaction
            ? .floating
            : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)

        let canvas = BalloonCanvasView(screenFrame: screen.frame, surface: kind)
        window.contentView = canvas
        window.orderFrontRegardless()
        windows.append(window)
        canvases.append(canvas)
    }
}
