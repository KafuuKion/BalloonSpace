import AppKit
import BalloonCore
import QuartzCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let tracker = WindowTracker()
    private let overlays = OverlayCoordinator()
    private var world: LegacyPhysicsWorld!
    private var obstacles: [WindowObstacle] = []
    private var trackingMetrics = WindowTrackingMetrics(sampleRateHz: 30, queryDurationMilliseconds: 0)
    private var displayLink: CADisplayLink?
    private var statusItem: NSStatusItem!
    private var statusMetricsItem: NSMenuItem?
    private var appMetricsItem: NSMenuItem?
    private var lastTimestamp: CFTimeInterval = 0
    private var frameCount = 0
    private var fpsSampleStart = ProcessInfo.processInfo.systemUptime

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureWorld()
        configureMainMenu()
        configureStatusItem()
        overlays.rebuild()
        overlays.render(world.balloon)

        tracker.onUpdate = { [weak self] obstacles, metrics in
            self?.obstacles = obstacles
            self?.trackingMetrics = metrics
        }
        tracker.start()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        let link = NSScreen.main?.displayLink(target: self, selector: #selector(frameTick(_:)))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
        displayLink = link
    }

    func applicationWillTerminate(_ notification: Notification) {
        displayLink?.invalidate()
        tracker.stop()
    }

    @objc private func frameTick(_ link: CADisplayLink) {
        let dt: Double
        if lastTimestamp == 0 {
            dt = link.duration
        } else {
            dt = link.timestamp - lastTimestamp
        }
        lastTimestamp = link.timestamp

        world.step(deltaTime: dt, obstacles: obstacles)
        overlays.render(world.balloon)
        updateFrameStatistics()
    }

    @objc private func resetBalloon() {
        world.reset()
        overlays.render(world.balloon)
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }

    @objc private func screensChanged() {
        configureWorldBounds()
        overlays.rebuild()
        overlays.render(world.balloon)
    }

    private func configureWorld() {
        let bounds = combinedScreenBounds()
        world = LegacyPhysicsWorld(
            bounds: bounds,
            balloon: BalloonState(
                center: Vector2(x: bounds.center.x, y: bounds.center.y + bounds.height * 0.15),
                velocity: Vector2(x: 145, y: 95)
            )
        )
    }

    private func configureWorldBounds() {
        world.bounds = combinedScreenBounds()
        world.reset(center: world.balloon.center)
    }

    private func combinedScreenBounds() -> BoardRect {
        let union = NSScreen.screens.map(\.frame).reduce(NSRect.null) { $0.union($1) }
        return BoardRect(x: union.minX, y: union.minY, width: union.width, height: union.height)
    }

    private func configureMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem(title: "BalloonBoard", action: nil, keyEquivalent: "")
        let appMenu = NSMenu()

        let metricsItem = NSMenuItem(title: "正在读取性能数据…", action: nil, keyEquivalent: "")
        metricsItem.isEnabled = false
        appMetricsItem = metricsItem
        appMenu.addItem(metricsItem)
        appMenu.addItem(.separator())

        let resetItem = NSMenuItem(title: "重置气球", action: #selector(resetBalloon), keyEquivalent: "r")
        resetItem.target = self
        appMenu.addItem(resetItem)

        let quitItem = NSMenuItem(
            title: "退出 BalloonBoard",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)
        NSApplication.shared.mainMenu = mainMenu
    }

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: 26)
        statusItem.isVisible = true
        statusItem.button?.image = makeStatusImage()
        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.imageScaling = .scaleProportionallyDown
        statusItem.button?.title = ""
        statusItem.button?.toolTip = "BalloonBoard Spike A v0.3"

        let menu = NSMenu()
        let metricsItem = NSMenuItem(title: "正在读取性能数据…", action: nil, keyEquivalent: "")
        metricsItem.isEnabled = false
        statusMetricsItem = metricsItem
        menu.addItem(metricsItem)

        let state = NSMenuItem(title: "Spike A v0.3：状态栏可见性原型", action: nil, keyEquivalent: "")
        state.isEnabled = false
        menu.addItem(state)
        menu.addItem(.separator())

        let reset = NSMenuItem(title: "重置气球", action: #selector(resetBalloon), keyEquivalent: "r")
        reset.target = self
        menu.addItem(reset)

        let quit = NSMenuItem(title: "退出 BalloonBoard", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        statusItem.menu = menu
    }

    private func makeStatusImage() -> NSImage {
        if let symbol = NSImage(
            systemSymbolName: "balloon.fill",
            accessibilityDescription: "BalloonBoard"
        ) {
            symbol.isTemplate = true
            return symbol
        }

        let image = NSImage(size: NSSize(width: 18, height: 18))
        image.lockFocus()
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: 3.5, y: 5.5, width: 11, height: 11)).fill()
        let knot = NSBezierPath()
        knot.move(to: NSPoint(x: 9, y: 6))
        knot.line(to: NSPoint(x: 6.8, y: 2.8))
        knot.line(to: NSPoint(x: 11.2, y: 2.8))
        knot.close()
        knot.fill()
        image.unlockFocus()
        image.isTemplate = true
        return image
    }

    private func updateFrameStatistics() {
        frameCount += 1
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - fpsSampleStart
        guard elapsed >= 1 else { return }
        let fps = Int((Double(frameCount) / elapsed).rounded())
        let trackingHz = Int(trackingMetrics.sampleRateHz.rounded())
        let queryMilliseconds = String(format: "%.1f", trackingMetrics.queryDurationMilliseconds)
        let layerState = world.balloon.isBehindWindows ? "后方" : "前方"
        let metrics = "\(layerState) · 物理 \(fps) fps · 追踪 \(trackingHz) Hz · 查询 \(queryMilliseconds) ms"
        statusMetricsItem?.title = metrics
        appMetricsItem?.title = metrics
        frameCount = 0
        fpsSampleStart = now
    }
}
