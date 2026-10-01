import AppKit
import QuartzCore
import CoreImage

/// Isolated experiment only. This file intentionally has no BalloonSpace imports.
@main
enum LiveBackgroundBlurPrototype {
    static func main() {
        let app = NSApplication.shared
        let delegate = PrototypeDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

private enum BlurRoute: String, CaseIterable {
    case none = "No blur"
    case visualEffect = "NSVisualEffectView"
    case backgroundFilter = "CALayer backgroundFilters"
}

private final class PrototypeDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var backgroundWindow: NSWindow!
    private var overlayWindow: NSWindow!
    private var backgroundView: MovingColorView!
    private var balloonView: BalloonOverlayView!
    private var exitTimer: Timer?
    private var isClosingOwnedWindows = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.setActivationPolicy(.regular)

        let frame = NSRect(x: 180, y: 180, width: 760, height: 520)
        backgroundWindow = makeWindow(frame: frame, title: "Blur prototype background", level: .normal)
        backgroundWindow.delegate = self
        backgroundView = MovingColorView(frame: NSRect(origin: .zero, size: frame.size))
        backgroundWindow.contentView = backgroundView
        backgroundWindow.orderFrontRegardless()

        overlayWindow = makeWindow(frame: frame, title: "Blur prototype overlay", level: .floating)
        overlayWindow.delegate = self
        overlayWindow.isOpaque = false
        overlayWindow.backgroundColor = .clear
        overlayWindow.hasShadow = false
        balloonView = BalloonOverlayView(frame: NSRect(origin: .zero, size: frame.size))
        overlayWindow.contentView = balloonView
        overlayWindow.orderFrontRegardless()
        overlayWindow.makeKeyAndOrderFront(nil)

        if let seconds = Self.argumentValue(prefix: "--auto-exit-seconds=").flatMap(TimeInterval.init), seconds > 0 {
            exitTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
                self?.closeOwnedWindows()
                NSApp.terminate(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        exitTimer?.invalidate()
        closeOwnedWindows()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func windowWillClose(_ notification: Notification) {
        guard !isClosingOwnedWindows else { return }
        closeOwnedWindows()
        NSApp.terminate(nil)
    }

    private func makeWindow(frame: NSRect, title: String, level: NSWindow.Level) -> NSWindow {
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = title
        window.level = level
        window.isReleasedWhenClosed = false
        return window
    }

    private func closeOwnedWindows() {
        guard !isClosingOwnedWindows else { return }
        isClosingOwnedWindows = true
        backgroundWindow?.orderOut(nil)
        overlayWindow?.orderOut(nil)
        backgroundWindow?.close()
        overlayWindow?.close()
        isClosingOwnedWindows = false
    }

    private static func argumentValue(prefix: String) -> String? {
        ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }).map { String($0.dropFirst(prefix.count)) }
    }
}

/// Moving saturated shapes reveal color loss and whether a real other-window backdrop is sampled.
private final class MovingColorView: NSView {
    private var phase: CGFloat = 0
    private var timer: Timer?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.phase += 1.0 / 30.0
            self.needsDisplay = true
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func draw(_ dirtyRect: NSRect) {
        let bounds = self.bounds
        let colors: [NSColor] = [.systemRed, .systemGreen, .systemBlue, .systemYellow, .systemPink, .systemCyan]
        for index in 0..<colors.count {
            let x = CGFloat(index) * bounds.width / CGFloat(colors.count)
            let rect = NSRect(x: x, y: 0, width: bounds.width / CGFloat(colors.count) + 2, height: bounds.height)
            colors[index].setFill()
            rect.fill()
        }
        let diameter: CGFloat = 115
        for index in 0..<7 {
            let offset = (phase * 105 + CGFloat(index) * 103).truncatingRemainder(dividingBy: bounds.width + diameter)
            let rect = NSRect(x: offset - diameter, y: bounds.height * (0.18 + CGFloat(index % 4) * 0.19), width: diameter, height: diameter)
            let color = colors[(index + Int(phase * 2) % colors.count) % colors.count]
            color.withAlphaComponent(0.9).setFill()
            NSBezierPath(ovalIn: rect).fill()
            let label = "COLOR / \(index + 1)"
            label.draw(at: NSPoint(x: rect.minX + 10, y: rect.midY), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 12), .foregroundColor: NSColor.white])
        }
        let grid = NSBezierPath()
        grid.lineWidth = 1
        NSColor.white.withAlphaComponent(0.75).setStroke()
        stride(from: CGFloat(0), through: bounds.width, by: 40).forEach { x in grid.move(to: NSPoint(x: x, y: 0)); grid.line(to: NSPoint(x: x, y: bounds.height)) }
        stride(from: CGFloat(0), through: bounds.height, by: 40).forEach { y in grid.move(to: NSPoint(x: 0, y: y)); grid.line(to: NSPoint(x: bounds.width, y: y)) }
        grid.stroke()
    }
}

private final class BalloonOverlayView: NSView {
    private let effectView = NSVisualEffectView()
    private let filterHost = NSView()
    private let routePicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let radiusPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let helpLabel = NSTextField(labelWithString: "System material has no public numeric blur-radius control.")
    private var selectedRoute: BlurRoute = .visualEffect
    private let radii: [(String, CGFloat)] = [("0 px", 0), ("Small: 6 px", 6), ("Medium: 18 px", 18)]

    override var isOpaque: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        effectView.blendingMode = .behindWindow
        effectView.material = .underWindowBackground
        effectView.state = .active
        effectView.maskImage = Self.balloonMaskImage(size: frameRect.size)
        addSubview(effectView)

        filterHost.wantsLayer = true
        filterHost.layer?.backgroundColor = NSColor.clear.cgColor
        filterHost.layer?.masksToBounds = true
        if #available(macOS 10.13, *) { filterHost.layerUsesCoreImageFilters = true }
        addSubview(filterHost)

        routePicker.addItems(withTitles: BlurRoute.allCases.map(\.rawValue))
        routePicker.selectItem(withTitle: BlurRoute.visualEffect.rawValue)
        routePicker.target = self
        routePicker.action = #selector(routeChanged(_:))
        addSubview(routePicker)

        radiusPicker.addItems(withTitles: radii.map(\.0))
        radiusPicker.selectItem(at: 1)
        radiusPicker.target = self
        radiusPicker.action = #selector(radiusChanged(_:))
        addSubview(radiusPicker)
        helpLabel.textColor = .labelColor
        helpLabel.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.82)
        addSubview(helpLabel)
        updateRoute()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func layout() {
        super.layout()
        effectView.frame = bounds
        filterHost.frame = bounds
        effectView.maskImage = Self.balloonMaskImage(size: bounds.size)
        filterHost.layer?.mask = Self.balloonShapeLayer(size: bounds.size)
        routePicker.frame = NSRect(x: 16, y: bounds.height - 42, width: 230, height: 28)
        radiusPicker.frame = NSRect(x: 254, y: bounds.height - 42, width: 145, height: 28)
        helpLabel.frame = NSRect(x: 16, y: bounds.height - 68, width: 465, height: 20)
    }

    @objc private func routeChanged(_ sender: NSPopUpButton) {
        selectedRoute = BlurRoute.allCases.first(where: { $0.rawValue == sender.titleOfSelectedItem }) ?? .none
        updateRoute()
    }

    @objc private func radiusChanged(_ sender: NSPopUpButton) { updateFilter() }

    private func updateRoute() {
        effectView.isHidden = selectedRoute != .visualEffect
        filterHost.isHidden = selectedRoute != .backgroundFilter
        if selectedRoute == .none { helpLabel.stringValue = "No blur: compare the clear balloon hole with the live color field." }
        else if selectedRoute == .visualEffect { helpLabel.stringValue = "NSVisualEffectView behindWindow: system-defined strength, no numeric radius." }
        else { helpLabel.stringValue = "backgroundFilters radius is in pixels; cross-window sampling is unverified." }
        updateFilter()
        needsDisplay = true
    }

    private func updateFilter() {
        guard selectedRoute == .backgroundFilter else { return }
        let selectedTitle = radiusPicker.titleOfSelectedItem ?? radii[1].0
        let radius = radii.first(where: { $0.0 == selectedTitle })?.1 ?? radii[1].1
        guard radius > 0, let filter = CIFilter(name: "CIGaussianBlur") else {
            filterHost.layer?.backgroundFilters = []
            return
        }
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        filterHost.layer?.backgroundFilters = [filter]
    }

    override func draw(_ dirtyRect: NSRect) {
        guard selectedRoute == .none else { drawBalloonOutline(); return }
        drawBalloonOutline()
    }

    private func drawBalloonOutline() {
        let path = Self.balloonPath(in: bounds)
        NSColor.white.withAlphaComponent(0.95).setStroke()
        let outline = NSBezierPath()
        outline.append(path)
        outline.lineWidth = 3
        outline.stroke()
        NSColor.black.withAlphaComponent(0.85).setStroke()
        outline.lineWidth = 1
        outline.stroke()
        let aperture = Self.aperturePath(in: bounds)
        NSColor.white.withAlphaComponent(0.95).setStroke()
        aperture.lineWidth = 2
        aperture.stroke()
    }

    private static func balloonPath(in bounds: NSRect) -> NSBezierPath {
        let rect = NSRect(x: bounds.midX - 155, y: bounds.midY - 175, width: 310, height: 350)
        let path = NSBezierPath()
        path.move(to: NSPoint(x: rect.midX, y: rect.minY))
        path.curve(to: NSPoint(x: rect.minX, y: rect.midY + 28), controlPoint1: NSPoint(x: rect.minX + 18, y: rect.minY + 35), controlPoint2: NSPoint(x: rect.minX, y: rect.midY - 60))
        path.curve(to: NSPoint(x: rect.midX, y: rect.maxY), controlPoint1: NSPoint(x: rect.minX, y: rect.maxY - 40), controlPoint2: NSPoint(x: rect.midX - 18, y: rect.maxY - 8))
        path.curve(to: NSPoint(x: rect.maxX, y: rect.midY + 28), controlPoint1: NSPoint(x: rect.midX + 18, y: rect.maxY - 8), controlPoint2: NSPoint(x: rect.maxX, y: rect.maxY - 40))
        path.curve(to: NSPoint(x: rect.midX, y: rect.minY), controlPoint1: NSPoint(x: rect.maxX, y: rect.midY - 60), controlPoint2: NSPoint(x: rect.maxX - 18, y: rect.minY + 35))
        path.close()
        return path
    }

    private static func balloonShapeLayer(size: NSSize) -> CAShapeLayer {
        let mask = CAShapeLayer()
        mask.frame = CGRect(origin: .zero, size: size)
        mask.fillRule = .evenOdd
        let combined = CGMutablePath()
        combined.addPath(balloonPath(in: NSRect(origin: .zero, size: size)).cgPath)
        combined.addPath(aperturePath(in: NSRect(origin: .zero, size: size)).cgPath)
        mask.path = combined
        mask.fillColor = NSColor.black.cgColor
        return mask
    }

    private static func balloonMaskImage(size: NSSize) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: size).fill()
        NSColor.white.setFill()
        balloonPath(in: NSRect(origin: .zero, size: size)).fill()
        NSColor.clear.setFill()
        aperturePath(in: NSRect(origin: .zero, size: size)).fill()
        image.unlockFocus()
        return image
    }

    private static func aperturePath(in bounds: NSRect) -> NSBezierPath {
        let center = NSPoint(x: bounds.midX, y: bounds.midY - 12)
        return NSBezierPath(ovalIn: NSRect(x: center.x - 48, y: center.y - 48, width: 96, height: 96))
    }
}
