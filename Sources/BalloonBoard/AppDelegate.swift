import AppKit
import BalloonCore
import QuartzCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let tracker = WindowTracker()
    private let overlays = OverlayCoordinator()
    private var world: PhysicsWorld!
    private var obstacles: [WindowObstacle] = []
    private var displayLink: CADisplayLink?
    private var statusItem: NSStatusItem!
    private var lastTimestamp: CFTimeInterval = 0
    private var frameCount = 0
    private var fpsSampleStart = ProcessInfo.processInfo.systemUptime

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureWorld()
        configureStatusItem()
        overlays.rebuild()
        overlays.render(world.balloon)

        tracker.onUpdate = { [weak self] obstacles in
            self?.obstacles = obstacles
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
        world = PhysicsWorld(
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

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "🎈 BalloonBoard"
        statusItem.button?.toolTip = "BalloonBoard Spike A"

        let menu = NSMenu()
        let state = NSMenuItem(title: "Spike A：窗口碰撞原型", action: nil, keyEquivalent: "")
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

    private func updateFrameStatistics() {
        frameCount += 1
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - fpsSampleStart
        guard elapsed >= 1 else { return }
        let fps = Int((Double(frameCount) / elapsed).rounded())
        statusItem.button?.title = world.balloon.isBehindWindows
            ? "🎈 后方 · \(fps) fps"
            : "🎈 \(fps) fps · \(obstacles.count) 窗口"
        frameCount = 0
        fpsSampleStart = now
    }
}
