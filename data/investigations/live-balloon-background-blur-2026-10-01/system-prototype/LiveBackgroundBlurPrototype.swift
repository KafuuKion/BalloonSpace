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
    private var evidenceHandle: FileHandle?
    private var terminationReason = "application_terminated"

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureEvidenceLogging()
        installQuitMenu()
        record("started", fields: ["route": BlurRoute.visualEffect.rawValue, "radius": "Small: 6 px"])
        NSApp.activate(ignoringOtherApps: true)
        NSApp.setActivationPolicy(.regular)

        let frame = NSRect(x: 180, y: 180, width: 760, height: 520)
        backgroundWindow = makeWindow(frame: frame, title: "Blur prototype background", level: .normal)
        backgroundWindow.delegate = self
        backgroundView = MovingColorView(frame: NSRect(origin: .zero, size: frame.size))
        backgroundWindow.contentView = backgroundView
        backgroundView.needsLayout = true
        backgroundView.layoutSubtreeIfNeeded()
        backgroundWindow.orderFrontRegardless()

        overlayWindow = makeWindow(frame: frame, title: "Blur prototype overlay", level: .floating)
        overlayWindow.delegate = self
        overlayWindow.isOpaque = false
        overlayWindow.backgroundColor = .clear
        overlayWindow.hasShadow = false
        balloonView = BalloonOverlayView(frame: NSRect(origin: .zero, size: frame.size))
        overlayWindow.contentView = balloonView
        balloonView.needsLayout = true
        balloonView.layoutSubtreeIfNeeded()
        overlayWindow.orderFrontRegardless()
        overlayWindow.makeKeyAndOrderFront(nil)
        balloonView.needsLayout = true
        overlayWindow.contentView?.layoutSubtreeIfNeeded()
        record("startup_layout", fields: [
            "background_window_frame": Self.rectEvidence(backgroundWindow.frame),
            "background_window_is_visible": backgroundWindow.isVisible,
            "background_content_view_frame": backgroundWindow.contentView.map { Self.rectEvidence($0.frame) } ?? [:],
            "overlay_window_frame": Self.rectEvidence(overlayWindow.frame),
            "overlay_window_is_visible": overlayWindow.isVisible,
            "overlay_content_view_frame": overlayWindow.contentView.map { Self.rectEvidence($0.frame) } ?? [:],
            "overlay_layout": balloonView.startupLayoutEvidence(),
        ])

        let requestedSeconds = Self.argumentValue(prefix: "--auto-exit-seconds=").flatMap(TimeInterval.init)
        let seconds = min(max(requestedSeconds ?? 300, 1), 300)
        exitTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            self?.terminationReason = "auto_exit_timer"
            self?.closeOwnedWindows()
            NSApp.terminate(nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, let balloonView = self.balloonView else { return }
            balloonView.needsLayout = true
            balloonView.layoutSubtreeIfNeeded()
            self.record("filter_layer_after_display", fields: [
                "overlay_window_is_visible": self.overlayWindow.isVisible,
                "overlay_layout": balloonView.filterLayerEvidence(),
            ])
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        exitTimer?.invalidate()
        record("termination", fields: ["reason": terminationReason])
        try? evidenceHandle?.close()
        evidenceHandle = nil
        closeOwnedWindows()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func windowWillClose(_ notification: Notification) {
        guard !isClosingOwnedWindows else { return }
        terminationReason = "window_closed"
        closeOwnedWindows()
        NSApp.terminate(nil)
    }

    @objc private func quitRequested(_ sender: Any?) {
        terminationReason = "quit_menu"
        NSApp.terminate(sender)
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

    private func installQuitMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem(title: "Live Background Blur Prototype", action: nil, keyEquivalent: "")
        let appMenu = NSMenu(title: appItem.title)
        let quitItem = NSMenuItem(title: "Quit Live Background Blur Prototype", action: #selector(quitRequested(_:)), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)
        NSApp.mainMenu = mainMenu
    }

    private static func rectEvidence(_ rect: NSRect) -> [String: Double] {
        ["x": Double(rect.origin.x), "y": Double(rect.origin.y), "width": Double(rect.width), "height": Double(rect.height)]
    }

    private func configureEvidenceLogging() {
        guard let argument = Self.argumentValue(for: "--evidence-dir") else { return }
        let appRoot = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .standardizedFileURL
            .resolvingSymlinksInPath()
        let allowedRoot = appRoot.appendingPathComponent("data/investigations/live-balloon-background-blur-2026-10-01/system-prototype/native-runs", isDirectory: true).resolvingSymlinksInPath()
        let requested = URL(fileURLWithPath: argument, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
        guard requested.path == allowedRoot.path || requested.path.hasPrefix(allowedRoot.path + "/") else { return }
        do {
            try FileManager.default.createDirectory(at: requested, withIntermediateDirectories: true)
            let logURL = requested.appendingPathComponent("events.ndjson")
            if !FileManager.default.fileExists(atPath: logURL.path) {
                FileManager.default.createFile(atPath: logURL.path, contents: nil)
            }
            evidenceHandle = try FileHandle(forWritingTo: logURL)
            try evidenceHandle?.seekToEnd()
        } catch {
            evidenceHandle = nil
        }
    }

    fileprivate func record(_ event: String, fields: [String: Any] = [:]) {
        guard let evidenceHandle else { return }
        var value: [String: Any] = ["event": event, "timestamp": ISO8601DateFormatter().string(from: Date())]
        fields.forEach { value[$0.key] = $0.value }
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) else { return }
        do {
            try evidenceHandle.write(contentsOf: data)
            try evidenceHandle.write(contentsOf: Data([0x0A]))
        } catch {
            try? evidenceHandle.close()
            self.evidenceHandle = nil
        }
    }

    private static func argumentValue(prefix: String) -> String? {
        ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }).map { String($0.dropFirst(prefix.count)) }
    }

    private static func argumentValue(for name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) { return arguments[index + 1] }
        return argumentValue(prefix: name + "=")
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
    private let filterLayer = CALayer()
    private let routePicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let radiusPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let helpLabel = NSTextField(labelWithString: "System material has no public numeric blur-radius control.")
    private var selectedRoute: BlurRoute = .visualEffect
    private let radii: [(String, CGFloat)] = [("0 px", 0), ("Small: 6 px", 6), ("Medium: 18 px", 18)]
    private var selectedRadiusTitle = "Small: 6 px"

    override var isOpaque: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerUsesCoreImageFilters = true
        layer?.backgroundColor = NSColor.clear.cgColor

        effectView.blendingMode = .behindWindow
        effectView.material = .underWindowBackground
        effectView.state = .active
        effectView.maskImage = Self.balloonMaskImage(size: frameRect.size)
        addSubview(effectView)

        filterLayer.name = "BlurPrototypeBackgroundFilterLayer"
        filterLayer.backgroundColor = NSColor.clear.cgColor
        filterLayer.masksToBounds = true
        filterLayer.mask = Self.balloonShapeLayer(size: frameRect.size)
        layer?.addSublayer(filterLayer)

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
        filterLayer.frame = bounds
        effectView.maskImage = Self.balloonMaskImage(size: bounds.size)
        filterLayer.mask = Self.balloonShapeLayer(size: bounds.size)
        routePicker.frame = NSRect(x: 16, y: bounds.height - 42, width: 230, height: 28)
        radiusPicker.frame = NSRect(x: 254, y: bounds.height - 42, width: 145, height: 28)
        helpLabel.frame = NSRect(x: 16, y: bounds.height - 68, width: 465, height: 20)
    }

    fileprivate func startupLayoutEvidence() -> [String: Any] {
        func rect(_ value: NSRect) -> [String: Double] {
            ["x": Double(value.origin.x), "y": Double(value.origin.y), "width": Double(value.width), "height": Double(value.height)]
        }
        return [
            "view_frame": rect(frame),
            "route_picker_frame": rect(routePicker.frame),
            "radius_picker_frame": rect(radiusPicker.frame),
            "help_label_frame": rect(helpLabel.frame),
            "effect_view_frame": rect(effectView.frame),
            "filter_layer": filterLayerEvidence(),
        ]
    }

    fileprivate func filterLayerEvidence() -> [String: Any] {
        func rect(_ value: CGRect) -> [String: Double] {
            ["x": Double(value.origin.x), "y": Double(value.origin.y), "width": Double(value.width), "height": Double(value.height)]
        }
        let parent = filterLayer.superlayer
        let isOverlayRoot = parent != nil && layer != nil && parent === layer
        let selectedRadius = radii.first(where: { $0.0 == selectedRadiusTitle })?.1 ?? 0
        return [
            "filter_layer_name": filterLayer.name ?? "",
            "filter_layer_frame": rect(filterLayer.frame),
            "filter_layer_has_superlayer": parent != nil,
            "filter_layer_parent_is_overlay_root": isOverlayRoot,
            "filter_layer_superlayer_frame": parent.map { rect($0.frame) } ?? [:],
            "filter_layer_is_hidden": filterLayer.isHidden,
            "filter_radius_px": Double(selectedRadius),
            "background_filter_count": filterLayer.backgroundFilters?.count ?? 0,
        ]
    }

    @objc private func routeChanged(_ sender: NSPopUpButton) {
        let next = BlurRoute.allCases.first(where: { $0.rawValue == sender.titleOfSelectedItem }) ?? .none
        if next != selectedRoute {
            selectedRoute = next
            (NSApp.delegate as? PrototypeDelegate)?.record("route_changed", fields: ["route": next.rawValue])
        }
        updateRoute()
    }

    @objc private func radiusChanged(_ sender: NSPopUpButton) {
        let next = sender.titleOfSelectedItem ?? radii[1].0
        if next != selectedRadiusTitle {
            selectedRadiusTitle = next
            (NSApp.delegate as? PrototypeDelegate)?.record("radius_changed", fields: ["radius": next, "route": selectedRoute.rawValue])
        }
        updateFilter()
    }

    private func updateRoute() {
        effectView.isHidden = selectedRoute != .visualEffect
        filterLayer.isHidden = selectedRoute != .backgroundFilter
        radiusPicker.isEnabled = selectedRoute == .backgroundFilter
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
            filterLayer.backgroundFilters = []
            return
        }
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        filterLayer.backgroundFilters = [filter]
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
        NSRect(origin: .zero, size: size).fill(using: .copy)
        NSColor.white.setFill()
        let combined = NSBezierPath()
        combined.windingRule = .evenOdd
        combined.append(balloonPath(in: NSRect(origin: .zero, size: size)))
        combined.append(aperturePath(in: NSRect(origin: .zero, size: size)))
        combined.fill()
        image.unlockFocus()
        return image
    }

    private static func aperturePath(in bounds: NSRect) -> NSBezierPath {
        let center = NSPoint(x: bounds.midX, y: bounds.midY - 12)
        return NSBezierPath(ovalIn: NSRect(x: center.x - 48, y: center.y - 48, width: 96, height: 96))
    }
}
