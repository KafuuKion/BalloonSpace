import AppKit
import BalloonCore
import BalloonMeshKit
import QuartzCore

/// App生命周期（P3接入 + P6核心）：软体`PhysicsWorld`在物理线程按60 Hz推进，窗口追踪线程提供米制障碍物快照，
/// 主线程按显示刷新把最新世界快照交给`LayerManager`绘制。命令经带锁队列进入物理线程（UI层P4接入时复用）。
/// 启动参数`--measure-tracking <polling|event|auto> <秒>`只跑追踪线程并把CPU占用写到`data/perf/`后退出（Q31实测）。
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let displays = DisplayManager()
    private let tracker = WindowTracker()
    private let layers = LayerManager()
    private var world: PhysicsWorld!
    private var physicsThread: Thread?
    private var running = true
    private let lock = NSLock()
    private var latestObstacles = ObstacleSnapshot.empty
    private var pendingCommands: [WorldCommand] = []
    private var latestSnapshot: WorldSnapshot?
    private var trackingMetrics = WindowTrackingMetrics(mode: .auto, effectiveMode: .polling, sampleRateHz: 0, queryDurationMilliseconds: 0, cpuSeconds: 0, accessibilityTrusted: false)
    private var displayLink: CADisplayLink?
    private var statusItem: NSStatusItem!
    private var statusMetricsItem: NSMenuItem?
    private var appMetricsItem: NSMenuItem?
    private var frameCount = 0
    private var fpsSampleStart = ProcessInfo.processInfo.systemUptime
    private var physicsStepDurations: [Double] = []
    private var physicsThreadCPU: Double = 0
    private var physicsMachThread: thread_t = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--measure-tracking") {
            let mode = WindowTracker.Mode(rawValue: args.count > idx + 1 ? args[idx + 1] : "auto") ?? .auto
            let seconds = args.count > idx + 2 ? Double(args[idx + 2]) ?? 60 : 60
            runTrackingMeasurement(mode: mode, seconds: seconds)
            return
        }
        if let idx = args.firstIndex(of: "--render-bench") {
            let counts = (args.count > idx + 1 ? args[idx + 1] : "20,60,200").split(separator: ",").compactMap { Int($0) }
            let out = args.count > idx + 2 ? args[idx + 2] : "data/perf"
            RenderPreview.bench(counts: counts, seconds: 10, outputDirectory: out)
            NSApp.terminate(nil)
            return
        }
        if let idx = args.firstIndex(of: "--render-preview") {
            let out = args.count > idx + 1 ? args[idx + 1] : "data/assets/render-preview"
            RenderPreview.run(outputDirectory: out)
            NSApp.terminate(nil)
            return
        }
        displays.refresh()
        configureWorld()
        configureMainMenu()
        configureStatusItem()
        layers.rebuild(displays: displays)

        tracker.pointsToMeters = { [displays] rect in displays.toWorld(rect) }
        tracker.displayRegions = { [displays] in displays.regions }
        tracker.onUpdate = { [weak self] obstacles, metrics in
            guard let self else { return }
            self.lock.lock()
            self.latestObstacles = obstacles
            self.trackingMetrics = metrics
            self.lock.unlock()
        }
        configureInteraction()
        tracker.start(mode: .auto)
        startPhysicsThread()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Q34：锁屏、屏幕休眠、会话切换期间暂停物理与绘制（Mission Control无公开通知，不处理）
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(pauseForSystem), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(resumeFromSystem), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(pauseForSystem), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(resumeFromSystem), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(pauseForSystem), name: NSNotification.Name("com.apple.screenIsLocked"), object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(resumeFromSystem), name: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil)
        let link = NSScreen.main?.displayLink(target: self, selector: #selector(frameTick(_:)))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
        link?.add(to: .main, forMode: .common)
        displayLink = link
    }

    func applicationWillTerminate(_ notification: Notification) {
        running = false
        displayLink?.invalidate()
        tracker.stop()
    }

    // MARK: 世界与物理线程

    private var colorTargetID: BalloonID?
    /// 已注册资产的形状（出生时按形状选择）。
    private var registeredShapes: [BalloonShape] = []
    /// 交互（P4）。
    private let router = InputRouter()
    private let contextMenu = ContextMenuController()
    private var mouseMonitor: Any?
    private var flagsMonitor: Any?
    private var localFlagsMonitor: Any?
    /// 「连接」拾取模式：等用户点下一个目标（另一只气球或一个窗口）。
    private var connectSource: BalloonID?

    private func configureWorld() {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 20
        world = PhysicsWorld(settings: settings, rng: RandomSource(seed: UInt64(Date().timeIntervalSince1970)))
        let assets = loadMeshAssets()
        lock.lock()
        latestObstacles = ObstacleSnapshot(timestamp: 0, displays: displays.regions, windows: [])
        pendingCommands.append(contentsOf: assets.map { WorldCommand.registerMesh($0) })
        registeredShapes = assets.compactMap { BalloonShape(rawValue: $0.shape) }
        for (k, shape) in registeredShapes.prefix(3).enumerated() {
            pendingCommands.append(.addBalloon(shape: shape, color: [BalloonColor.ice, .rose, .cream][k % 3], count: 1))
        }
        if registeredShapes.isEmpty { pendingCommands.append(.addBalloon(shape: .round, color: .ice, count: 3)) }
        lock.unlock()
    }

    /// 启动时读`Resources/meshes/*.balloonmesh`（P3资产接入）：世界据此按形状出生，渲染器据此建轮廓细分网格。
    /// 打包后在`.app/Contents/Resources/meshes/`；开发时回退到仓库路径，方便`swift run`直接跑。
    private func loadMeshAssets() -> [BalloonMeshAsset] {
        let fm = FileManager.default
        var roots: [URL] = []
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("meshes") { roots.append(bundled) }
        roots.append(URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/meshes"))
        // 可执行文件在.build/<配置>/里时，仓库根在上三层
        let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        roots.append(exe.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources/meshes"))
        var loaded: [BalloonMeshAsset] = []
        var seen = Set<String>()
        for root in roots {
            guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { continue }
            for name in names.sorted() where name.hasSuffix(".balloonmesh") {
                guard let data = try? Data(contentsOf: root.appendingPathComponent(name)),
                      let asset = try? BalloonMeshAsset.load(data), !seen.contains(asset.shape) else { continue }
                seen.insert(asset.shape)
                loaded.append(asset)
                layers.register(asset: asset)
            }
            if !loaded.isEmpty { break }
        }
        if loaded.isEmpty { NSLog("BalloonSpace: 没找到资产，退回程序化圆形与占位绘制") }
        return loaded
    }

    /// P4：把鼠标事件接到`InputRouter`，并用全局监视器按命中测试开关点击穿透。
    private func configureInteraction() {
        layers.router = router
        router.send = { [weak self] commands in self?.enqueue(commands) }
        router.snapshot = { [weak self] in
            guard let self else { return nil }
            self.lock.lock(); defer { self.lock.unlock() }
            return self.latestSnapshot
        }
        router.toWorld = { [displays] point in displays.toWorld(point) }
        router.pointsToMeters = 1.0 / max(displays.pointsPerMeter, 1e-9)
        router.onMarquee = { [weak self] rect in
            guard let self else { return }
            DispatchQueue.main.async { self.layers.showMarquee(rect, displays: self.displays) }
        }
        router.openContextMenu = { [weak self] id, point, done in
            guard let self else { done(); return }
            // 连接拾取模式下右键直接取消
            if self.connectSource != nil { self.connectSource = nil; done(); return }
            self.contextMenu.show(for: id, at: point, onClose: done)
        }
        contextMenu.send = { [weak self] commands in self?.enqueue(commands) }
        contextMenu.snapshot = router.snapshot
        contextMenu.shapes = { [weak self] in self?.registeredShapes ?? [] }
        contextMenu.maxBalloonCount = { [weak self] in self?.world.settings.maxBalloonCount ?? 20 }
        contextMenu.beginConnectPicking = { [weak self] id in
            self?.connectSource = id
            self?.router.captureEverything = true
        }
        router.interceptClick = { [weak self] point in self?.completeConnect(at: point) ?? false }
        contextMenu.pickCustomColor = { [weak self] id in self?.pickColor(for: id) }
        // 全局鼠标移动：决定覆盖窗口这一刻是否吃事件
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]) { [weak self] _ in
            guard let self else { return }
            self.layers.updateClickThrough(at: NSEvent.mouseLocation)
        }
        // 修饰键中途变化（需求方2026-09-15）：全局监视器需要辅助功能授权，没授权时退化为「按下时定方向」
        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            self?.router.flagsChanged(event.modifierFlags)
        }
        localFlagsMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            self?.router.flagsChanged(event.modifierFlags)
            return event
        }
    }

    /// 「连接」：菜单里点了连接之后，下一次点击选目标（另一只气球或一个窗口）。
    private func completeConnect(at screenPoint: NSPoint) -> Bool {
        guard let source = connectSource else { return false }
        connectSource = nil
        router.captureEverything = false
        let world = displays.toWorld(screenPoint)
        lock.lock()
        let snap = latestSnapshot
        let obstacles = latestObstacles
        lock.unlock()
        if let snap, let target = BalloonHitTest.topmost(in: snap.balloons, point: SIMD2(Float(world.x), Float(world.y))),
           target != source {
            enqueue([.connect(idA: source, idB: target)])
            return true
        }
        // 点在窗口上：与窗口连接（局部点是点击点相对窗口原点的偏移，米）
        if let w = obstacles.windows.first(where: { $0.frame.contains(world) }) {
            enqueue([.connectToWindow(id: source, windowID: w.id,
                                      localPoint: Vector2(x: world.x - w.frame.minX, y: world.y - w.frame.minY))])
            return true
        }
        return true
    }

    /// 取色器换色。
    private func pickColor(for id: BalloonID) {
        let panel = NSColorPanel.shared
        panel.setTarget(self)
        panel.setAction(#selector(colorPanelChanged(_:)))
        colorTargetID = id
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func colorPanelChanged(_ sender: NSColorPanel) {
        guard let id = colorTargetID, let rgb = sender.color.usingColorSpace(.sRGB) else { return }
        enqueue([.setColor(id: id, color: BalloonColor(key: "custom", red: Double(rgb.redComponent),
                                                       green: Double(rgb.greenComponent), blue: Double(rgb.blueComponent)))])
    }

    private func startPhysicsThread() {
        let t = Thread { [weak self] in
            guard let self else { return }
            self.physicsMachThread = mach_thread_self()
            let tick = 1.0 / 60.0
            var last = ProcessInfo.processInfo.systemUptime
            while self.running {
                let now = ProcessInfo.processInfo.systemUptime
                var elapsed = now - last
                last = now
                elapsed = min(elapsed, 0.1)
                self.lock.lock()
                let obstacles = self.latestObstacles
                let commands = self.pendingCommands
                self.pendingCommands.removeAll()
                self.lock.unlock()
                let snapshot = self.world.step(realElapsed: elapsed, obstacles: obstacles, commands: commands)
                self.lock.lock()
                self.latestSnapshot = snapshot
                self.physicsStepDurations.append(snapshot.stepDuration)
                if self.physicsStepDurations.count > 600 { self.physicsStepDurations.removeFirst(self.physicsStepDurations.count - 600) }
                self.lock.unlock()
                let spent = ProcessInfo.processInfo.systemUptime - now
                if spent < tick { Thread.sleep(forTimeInterval: tick - spent) }
            }
        }
        t.name = "BalloonSpace.Physics"
        t.qualityOfService = .userInteractive
        physicsThread = t
        t.start()
    }

    private func enqueue(_ commands: [WorldCommand]) {
        lock.lock()
        pendingCommands.append(contentsOf: commands)
        lock.unlock()
    }

    @objc private func frameTick(_ link: CADisplayLink) {
        lock.lock()
        let snapshot = latestSnapshot
        lock.unlock()
        if let snapshot {
            lock.lock()
            layers.windows = latestObstacles.windows
            lock.unlock()
            layers.render(snapshot, displays: displays)
        }
        updateFrameStatistics()
    }

    @objc private func resetBalloons() {
        lock.lock()
        let ids = latestSnapshot?.balloons.map { $0.id } ?? []
        lock.unlock()
        let shape = registeredShapes.first ?? .round
        enqueue(ids.map { .removeBalloon(id: $0) } + [.addBalloon(shape: shape, color: .ice, count: 3)])
    }

    @objc private func addBalloon() {
        let shape = registeredShapes.isEmpty ? .round : registeredShapes[Int.random(in: 0..<registeredShapes.count)]
        enqueue([.addBalloon(shape: shape, color: [BalloonColor.ice, .rose, .cream][Int.random(in: 0..<3)], count: 1)])
    }

    @objc private func inflateAll() {
        lock.lock()
        let ids = latestSnapshot?.balloons.map { $0.id } ?? []
        lock.unlock()
        enqueue(ids.map { .inflate(id: $0, mode: .once, cursor: nil) })
    }

    @objc private func heliumAll() {
        lock.lock()
        let ids = latestSnapshot?.balloons.map { $0.id } ?? []
        lock.unlock()
        enqueue(ids.map { .setGas(id: $0, species: .helium) })
    }

    @objc private func requestAccessibility() {
        _ = WindowTracker.requestAccessibility(prompt: true)
    }

    @objc private func quit() { NSApplication.shared.terminate(nil) }

    @objc private func pauseForSystem() { enqueue([.pause]) }
    @objc private func resumeFromSystem() { enqueue([.resume]) }

    @objc private func screensChanged() {
        displays.refresh()
        layers.rebuild(displays: displays)
        lock.lock()
        latestObstacles.displays = displays.regions
        lock.unlock()
    }

    // MARK: 菜单与指标

    private func configureMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem(title: "BalloonSpace", action: nil, keyEquivalent: "")
        let appMenu = NSMenu()
        let metricsItem = NSMenuItem(title: "正在读取性能数据…", action: nil, keyEquivalent: "")
        metricsItem.isEnabled = false
        appMetricsItem = metricsItem
        appMenu.addItem(metricsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(menuItem("新增气球", #selector(addBalloon), "n"))
        appMenu.addItem(menuItem("全部充气一次", #selector(inflateAll), "i"))
        appMenu.addItem(menuItem("全部换成氦气", #selector(heliumAll), "h"))
        appMenu.addItem(menuItem("重置气球", #selector(resetBalloons), "r"))
        appMenu.addItem(menuItem("请求辅助功能权限（事件模式追踪）", #selector(requestAccessibility), ""))
        appMenu.addItem(.separator())
        appMenu.addItem(menuItem("退出 BalloonSpace", #selector(quit), "q"))
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)
        NSApplication.shared.mainMenu = mainMenu
    }

    private func menuItem(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func configureStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: 26)
        statusItem.isVisible = true
        if let symbol = NSImage(systemSymbolName: "balloon.fill", accessibilityDescription: "BalloonSpace") {
            symbol.isTemplate = true
            statusItem.button?.image = symbol
        }
        statusItem.button?.imagePosition = .imageOnly
        statusItem.button?.toolTip = "BalloonSpace P3接入"
        let menu = NSMenu()
        let metricsItem = NSMenuItem(title: "正在读取性能数据…", action: nil, keyEquivalent: "")
        metricsItem.isEnabled = false
        statusMetricsItem = metricsItem
        menu.addItem(metricsItem)
        menu.addItem(.separator())
        menu.addItem(menuItem("新增气球", #selector(addBalloon), ""))
        menu.addItem(menuItem("全部充气一次", #selector(inflateAll), ""))
        menu.addItem(menuItem("重置气球", #selector(resetBalloons), ""))
        menu.addItem(menuItem("退出 BalloonSpace", #selector(quit), ""))
        statusItem.menu = menu
    }

    private func updateFrameStatistics() {
        frameCount += 1
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - fpsSampleStart
        guard elapsed >= 1 else { return }
        lock.lock()
        let metrics = trackingMetrics
        let durations = physicsStepDurations
        let count = latestSnapshot?.balloons.count ?? 0
        let l3 = world.l3ActiveLayers
        lock.unlock()
        let fps = Int((Double(frameCount) / elapsed).rounded())
        let sorted = durations.sorted()
        let median = sorted.isEmpty ? 0 : sorted[sorted.count / 2] * 1000
        let text = String(format: "%d只 · 渲染%d fps · 物理中位%.2f ms · 追踪%@ %.0f Hz %.1f ms · %@%@",
                          count, fps, median, metrics.effectiveMode.rawValue, metrics.sampleRateHz, metrics.queryDurationMilliseconds,
                          metrics.accessibilityTrusted ? "辅助功能已授权" : "未授权（轮询）", l3.isEmpty ? "" : " · L3")
        statusMetricsItem?.title = text
        appMetricsItem?.title = text
        frameCount = 0
        fpsSampleStart = now
    }

    // MARK: Q31实测：追踪线程CPU占用

    private func runTrackingMeasurement(mode: WindowTracker.Mode, seconds: Double) {
        displays.refresh()
        tracker.pointsToMeters = { [displays] rect in displays.toWorld(rect) }
        tracker.displayRegions = { [displays] in displays.regions }
        var samples = 0
        var lastMetrics: WindowTrackingMetrics?
        tracker.onUpdate = { [weak self] _, metrics in
            guard let self else { return }
            self.lock.lock()
            samples += 1
            lastMetrics = metrics
            self.lock.unlock()
        }
        tracker.start(mode: mode)
        let start = ProcessInfo.processInfo.systemUptime
        var csv = "second,cpuSeconds,samples,effectiveMode,queryMs\n"
        var second = 0
        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self else { return }
            second += 1
            self.lock.lock()
            let m = lastMetrics
            let s = samples
            self.lock.unlock()
            csv += "\(second),\(String(format: "%.4f", m?.cpuSeconds ?? 0)),\(s),\(m?.effectiveMode.rawValue ?? "-"),\(String(format: "%.3f", m?.queryDurationMilliseconds ?? 0))\n"
            if ProcessInfo.processInfo.systemUptime - start >= seconds {
                timer.invalidate()
                let cpu = m?.cpuSeconds ?? 0
                let summary = String(format: "mode=%@ effective=%@ trusted=%@ seconds=%.0f samples=%d cpuSeconds=%.3f cpuPercent=%.2f queryMs=%.3f",
                                     mode.rawValue, m?.effectiveMode.rawValue ?? "-", WindowTracker.isAccessibilityTrusted ? "yes" : "no",
                                     seconds, s, cpu, cpu / seconds * 100, m?.queryDurationMilliseconds ?? 0)
                print(summary)
                let dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("data/perf")
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
                let file = dir.appendingPathComponent("tracking-\(mode.rawValue)-\(df.string(from: Date())).csv")
                try? (csv + "# " + summary + "\n").write(to: file, atomically: true, encoding: .utf8)
                print("wrote \(file.path)")
                self.tracker.stop()
                exit(0)
            }
        }
    }
}
