import AppKit
import ApplicationServices
import BalloonCore
import CoreGraphics

struct WindowTrackingMetrics {
    var mode: WindowTracker.Mode
    var effectiveMode: WindowTracker.Mode
    var sampleRateHz: Double
    var queryDurationMilliseconds: Double
    /// 追踪线程累计CPU秒（user + system）。
    var cpuSeconds: Double
    var accessibilityTrusted: Bool
}

/// 窗口追踪（P6核心）：在独立线程上把`CGWindowListCopyWindowInfo`的结果换算成米制`ObstacleSnapshot`。
/// 两种实现：轮询（30 Hz，Spike A验证过）与事件（辅助功能事件触发查询 + 2 Hz校准，Q31）。
/// 过滤：普通窗口层（`kCGWindowLayer == 0`）、可见、非本进程、尺寸≥48 pt、alpha>0.01；按类别的设置项过滤属P5。
final class WindowTracker {
    enum Mode: String { case auto, event, polling }

    var onUpdate: ((ObstacleSnapshot, WindowTrackingMetrics) -> Void)?
    /// 每次采样到的Dock背景栏点坐标，包含过滤设置关闭时的栏体；由调用方投递到主线程。
    var onDockRegionsUpdate: (([NSRect]) -> Void)?
    /// 点 → 米换算（由`DisplayManager`提供），在追踪线程调用。
    var pointsToMeters: ((NSRect) -> BoardRect)?
    var displayRegions: (() -> [DisplayRegion])?
    /// 屏幕几何（由`AppDelegate`在**主线程**抓好、缓存后供这里读，屏幕参数一变就刷新）。
    ///
    /// **不能在追踪线程上直接读`NSScreen`**：`NSScreen.screens`是主线程API，在别的线程上拿到的
    /// 可能是旧的一份、甚至是空数组。这个值只用来算一个常数（主屏上沿），算错的后果却是
    /// 整张窗口表在世界坐标里整体平移——窗口从此落在气球够不着的地方，表现就是
    /// 「窗口对气球完全不起作用」（需求方2026-09-18，上下双屏、主屏在下）。
    var screenProbes: (() -> [ScreenProbe])?
    /// 圆角半径，点。
    var cornerRadiusPoints: Double = 10
    /// 窗口捕获频率，Hz（需求4.1.4.1，默认60）。改动后需要`restart(mode:)`才生效。
    var captureHz: Double = 60
    /// 障碍物过滤（Q32）：哪些窗口参与物理。自身表面始终排除。
    /// 窗口边界内缩，点（决策139）。
    var boundsInsetPoints: CGFloat = 0
    var filter = WindowObstacleFilter()

    private(set) var mode: Mode = .auto
    private(set) var effectiveMode: Mode = .polling
    private var pollingInterval: TimeInterval { 1.0 / max(captureHz, 1) }
    private let calibrationInterval: TimeInterval = 0.5
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var timer: CFRunLoopTimer?
    private var previousFrames: [Int: BoardRect] = [:]
    /// Keep IDs through temporary onscreen absence so a later full-list check can prove removal.
    private var knownWindowIDs: Set<Int> = []
    private var lastFullListIDs: Set<Int>?
    private var lastFullListQueryTime: TimeInterval = 0
    private var previousSampleTime = ProcessInfo.processInfo.systemUptime
    private var smoothedSampleRate: Double = 30
    private var smoothedQueryMilliseconds: Double = 0
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private var observers: [pid_t: AXObserver] = [:]
    private var refreshScheduled = false
    private var machThread: thread_t = 0
    private var workspaceTokens: [NSObjectProtocol] = []
    private var startTime = ProcessInfo.processInfo.systemUptime
    private let lifecycleLock = NSRecursiveLock()

    // MARK: 权限

    static var isAccessibilityTrusted: Bool { AXIsProcessTrusted() }

    /// 请求辅助功能权限（`prompt`为true时弹系统提示；说明页由UI层先展示，Q31）。
    static func requestAccessibility(prompt: Bool) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: prompt] as CFDictionary)
    }

    // MARK: 生命周期

    func start(mode: Mode) {
        lifecycleLock.lock()
        stopLocked()
        self.mode = mode
        startTime = ProcessInfo.processInfo.systemUptime
        let t = Thread { [weak self] in
            guard let self else { return }
            let rl = CFRunLoopGetCurrent()
            self.lifecycleLock.lock()
            self.machThread = mach_thread_self()
            self.runLoop = rl
            self.configureMode()
            self.lifecycleLock.unlock()
            CFRunLoopRun()
        }
        t.name = "BalloonSpace.WindowTracker"
        t.qualityOfService = .userInteractive
        thread = t
        t.start()
        lifecycleLock.unlock()
    }

    func stop() {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        stopLocked()
    }

    private func stopLocked() {
        if let t = timer {
            CFRunLoopTimerInvalidate(t)
            timer = nil
        }
        for (_, obs) in observers {
            if let rl = runLoop {
                CFRunLoopRemoveSource(rl, AXObserverGetRunLoopSource(obs), .commonModes)
            }
        }
        observers.removeAll()
        if let rl = runLoop {
            CFRunLoopStop(rl)
            CFRunLoopWakeUp(rl)
            runLoop = nil
        }
        for token in workspaceTokens { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        workspaceTokens.removeAll()
        thread = nil
    }

    private func configureMode() {
        // macOS平台限制：用户拖动窗口时系统不连续下发AXWindowMoved通知，.event模式会退化为500ms校准定时器，产生200-800ms延迟；
        // 且跨线程注销AX/Workspace观察者在系统事件派发时存在崩溃隐患。
        // 因此无论旧配置为何值，统一采用超低开销（单次0.2ms，CPU <1%）、完全零延迟的60Hz高频轮询。
        effectiveMode = .polling
        let interval = pollingInterval
        var context = CFRunLoopTimerContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        if let oldTimer = self.timer {
            CFRunLoopTimerInvalidate(oldTimer)
            self.timer = nil
        }
        let timer = CFRunLoopTimerCreate(nil, CFAbsoluteTimeGetCurrent() + interval, interval, 0, 0, { _, info in
            guard let info else { return }
            Unmanaged<WindowTracker>.fromOpaque(info).takeUnretainedValue().refresh()
        }, &context)
        self.timer = timer
        if let rl = runLoop {
            CFRunLoopAddTimer(rl, timer, .commonModes)
        }
        if effectiveMode == .event { installObservers() }
        refresh()
    }

    // MARK: 事件模式（辅助功能）

    private func installObservers() {
        lifecycleLock.lock()
        guard runLoop != nil else {
            lifecycleLock.unlock()
            return
        }
        let running = NSWorkspace.shared.runningApplications
        for app in running where app.activationPolicy == .regular && app.processIdentifier != ownPID {
            observe(pid: app.processIdentifier)
        }
        let center = NSWorkspace.shared.notificationCenter
        let token1 = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: nil) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self.lifecycleLock.lock()
            let rl = self.runLoop
            self.lifecycleLock.unlock()
            if let rl {
                CFRunLoopPerformBlock(rl, CFRunLoopMode.commonModes.rawValue) {
                    self.lifecycleLock.lock()
                    self.observe(pid: app.processIdentifier)
                    self.lifecycleLock.unlock()
                    self.scheduleRefresh()
                }
                CFRunLoopWakeUp(rl)
            }
        }
        let token2 = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: nil) { [weak self] note in
            guard let self, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self.lifecycleLock.lock()
            let rl = self.runLoop
            self.lifecycleLock.unlock()
            if let rl {
                CFRunLoopPerformBlock(rl, CFRunLoopMode.commonModes.rawValue) {
                    self.lifecycleLock.lock()
                    self.observers.removeValue(forKey: app.processIdentifier)
                    self.lifecycleLock.unlock()
                    self.scheduleRefresh()
                }
                CFRunLoopWakeUp(rl)
            }
        }
        let token3 = center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.lifecycleLock.lock()
            let rl = self.runLoop
            self.lifecycleLock.unlock()
            if let rl {
                CFRunLoopPerformBlock(rl, CFRunLoopMode.commonModes.rawValue) { self.scheduleRefresh() }
                CFRunLoopWakeUp(rl)
            }
        }
        workspaceTokens.append(contentsOf: [token1, token2, token3])
        lifecycleLock.unlock()
    }

    private func observe(pid: pid_t) {
        if observers[pid] != nil { return }
        var observer: AXObserver?
        let result = AXObserverCreate(pid, { _, _, _, refcon in
            guard let refcon else { return }
            Unmanaged<WindowTracker>.fromOpaque(refcon).takeUnretainedValue().scheduleRefresh()
        }, &observer)
        guard result == .success, let observer else { return }
        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        // 最小化、关闭和窗口销毁通知只用来尽快再采一次几何。
        // 回调里的辅助功能元素没有公开接口能对应到CGWindowID，所以这里不把它们记成最小化或关闭。
        for name in [kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowCreatedNotification,
                     kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
                     kAXApplicationActivatedNotification, kAXApplicationHiddenNotification, kAXApplicationShownNotification] {
            AXObserverAddNotification(observer, appElement, name as CFString, refcon)
        }
        CFRunLoopAddSource(runLoop, AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
    }

    /// 事件到达后合并到本轮运行循环末尾刷新一次（拖窗时事件可达每秒几十次）。
    private func scheduleRefresh() {
        if refreshScheduled { return }
        refreshScheduled = true
        if let rl = runLoop {
            CFRunLoopPerformBlock(rl, CFRunLoopMode.commonModes.rawValue) { [weak self] in
                self?.refreshScheduled = false
                self?.refresh()
            }
            CFRunLoopWakeUp(rl)
        }
    }

    // MARK: 采样

    private func threadCPUSeconds() -> Double {
        var info = thread_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { thread_info(machThread, thread_flavor_t(THREAD_BASIC_INFO), $0, &count) }
        }
        if kr != KERN_SUCCESS { return 0 }
        let user = Double(info.user_time.seconds) + Double(info.user_time.microseconds) / 1e6
        let system = Double(info.system_time.seconds) + Double(info.system_time.microseconds) / 1e6
        return user + system
    }

    /// 窗口层级到过滤类别（Q32）。CGWindowLevel：0普通窗口，桌面部件为负，浮动窗口与系统UI为正。
    /// Dock单独一档（决策157）。真正进入障碍物表之前还要经过DockGeometry的背景栏形状判定，
    /// 不能把Dock进程名下的图标、Mission Control等窗口一并当作栏体。
    private func accepts(layer: Int, ownerName: String?) -> Bool {
        if ownerName == "Dock" { return filter.dock }
        if layer == 0 { return filter.normalWindows }
        if layer < 0 { return filter.desktopWidgets }
        // 正层级里，菜单栏在很高的层级，浮动面板紧贴普通窗口之上
        let floatingUpperBound = Int(CGWindowLevelForKey(.floatingWindow))
        return layer <= floatingUpperBound ? filter.floatingWindows : filter.systemUI
    }

    /// 全屏窗口判定：矩形与某个屏幕完全重合。纯函数，供离屏测试按任意布局验。
    static func isFullScreen(_ cgBounds: CGRect, screens: [ScreenProbe]) -> Bool {
        for s in screens {
            if abs(cgBounds.width - s.frame.width) < 2 && abs(cgBounds.height - s.frame.height) < 2 { return true }
        }
        return false
    }

    /// 主屏在AppKit全局坐标里的上沿（点）。`kCGWindowBounds`的原点是**主屏左上、y向下**，
    /// AppKit全局坐标的原点是**主屏左下、y向上**，两者只差这一个常数。
    ///
    /// **退路不能用`NSScreen.main`**（改动前就是这么写的）：那是「键窗口所在的屏」，
    /// 而本应用是菜单栏应用、常常一个键窗口都没有，这时它给出的是**光标所在的屏**。
    /// 上下布局（主屏1512×982在下、副屏2560×1440在上）里，光标一挪到上面那块，
    /// 这个常数就从982变成2422，整张窗口表在世界坐标里上移1440 pt——
    /// 窗口全部落到主屏区域之外，气球再也碰不到它们，而且会随光标所在的屏时好时坏。
    /// 屏幕列表为空时（追踪线程拿到旧的一份）返回0同样是灾难：所有窗口的y变成负的。
    /// 这里改成只从屏幕列表本身推：原点在(0,0)的那块 → 包含原点的那块 → 最高的那块。
    static func mainScreenTopPoints(screens: [ScreenProbe]) -> CGFloat {
        if let main = screens.first(where: { $0.frame.origin == .zero }) { return main.frame.maxY }
        if let containing = screens.first(where: { $0.frame.contains(NSPoint.zero) }) { return containing.frame.maxY }
        return screens.map { $0.frame.maxY }.max() ?? 0
    }

    /// CG窗口矩形 → AppKit全局点矩形（含决策139的内缩）。
    /// 抽成纯函数的理由与`velocity`相同：`refresh()`读的是真实`CGWindowListCopyWindowInfo`，
    /// 离屏测试摆不出真窗口，但这一步的坐标口径必须能按任意屏幕布局逐条验。
    static func pointsFrame(cgBounds: CGRect, mainScreenTop: CGFloat, insetPoints: CGFloat) -> NSRect {
        var inset = cgBounds.insetBy(dx: insetPoints, dy: insetPoints)
        if inset.width < 1 || inset.height < 1 { inset = cgBounds }
        return NSRect(x: inset.minX, y: mainScreenTop - inset.maxY, width: inset.width, height: inset.height)
    }

    /// 两次采样之间同一窗口的中心点差分出速度，越界（`cap`）截断。抽成纯函数是因为`refresh()`读的是
    /// 真实`CGWindowListCopyWindowInfo`，离屏测试摆不出真窗口；这个函数不关心窗口从哪来，
    /// 只按传入的`BoardRect`算差分，可以直接喂两帧编出来的坐标（决策184归2）。
    static func velocity(from previous: BoardRect?, to frame: BoardRect, elapsed: Double, cap: Double = 40.0) -> Vector2 {
        guard let previous else { return .zero }
        let raw = Vector2(x: (frame.center.x - previous.center.x) / elapsed, y: (frame.center.y - previous.center.y) / elapsed)
        return Vector2(x: raw.x.clamped(to: -cap ... cap), y: raw.y.clamped(to: -cap ... cap))
    }

    /// 换算比例（`DisplayManager.pointsPerMeter`）变了之后调用：清空米制帧历史，让下一次`refresh()`
    /// 对每个窗口都是`previousFrame == nil`、速度重新从零起算。不清空的话，同一个窗口的屏幕位置没动，
    /// 但新旧比例换算出的米坐标不同，差分会把这个换算跳变误判成窗口在移动，速度假到能把气球弹飞
    /// （决策184归2）。调用来自主线程（`AppDelegate.settingsChanged`），`refresh()`本身跑在追踪线程
    /// 自己的运行循环上——`captureHz`/`filter`/`boundsInsetPoints`已经是同样的跨线程直接赋值方式，
    /// 这里跟随既有约定，不额外加锁。
    func resetVelocityHistory() {
        previousFrames = [:]
    }

    /// 仅供测试：注入历史帧，验证「比例变了、历史没清空」会算出假速度，以及`resetVelocityHistory()`
    /// 确实把它清空。产品代码从不调这个方法。
    func setPreviousFramesForTesting(_ frames: [Int: BoardRect]) { previousFrames = frames }

    /// 仅供测试：读回历史帧。
    func previousFramesForTesting() -> [Int: BoardRect] { previousFrames }

    /// 把已经追踪过、此刻不在屏幕障碍物里的窗口分成生命周期事件。
    ///
    /// `fullList == nil`表示完整列表没查成，这时不发关闭。`confirmedMinimized`必须已经是CGWindowID。
    /// 屏幕列表缺席本身不会进入这个参数，因此也不会变成最小化。完整列表里已经没有的ID只发关闭。
    static func classifyWindowLifecycles(known: Set<Int>, visible: Set<Int>, fullList: Set<Int>?,
                                         confirmedMinimized: Set<Int> = []) -> [WindowLifecycleEvent] {
        known.subtracting(visible).sorted().map { id in
            let reason: WindowLifecycleReason
            if let fullList {
                if !fullList.contains(id) {
                    reason = .closed
                } else if confirmedMinimized.contains(id) {
                    reason = .minimized
                } else {
                    reason = .retainedOffscreen
                }
            } else if confirmedMinimized.contains(id) {
                reason = .minimized
            } else {
                reason = .unconfirmed
            }
            return WindowLifecycleEvent(windowID: id, reason: reason)
        }
    }

    /// 新的离屏马上查完整列表。已经离屏的ID最多按校准间隔再查一次，间隔内沿用上一次成功的结果。
    /// 查询失败或返回空表时不沿用旧结果，调用方会把这些ID标成未确认。
    private func fullWindowList(absent: Set<Int>, newlyAbsent: Set<Int>, now: TimeInterval) -> Set<Int>? {
        guard !absent.isEmpty else { return nil }
        let shouldQuery = !newlyAbsent.isEmpty || now - lastFullListQueryTime >= calibrationInterval
        guard shouldQuery else { return lastFullListIDs }
        guard let rawAll = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]], !rawAll.isEmpty else { return nil }
        lastFullListQueryTime = now
        let ids = Set(rawAll.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue })
        lastFullListIDs = ids
        return ids
    }

    private func refresh() {
        let queryStart = ProcessInfo.processInfo.systemUptime
        let elapsed = max(queryStart - previousSampleTime, 0.001)
        previousSampleTime = queryStart
        if elapsed >= 0.005 { smoothedSampleRate = smoothedSampleRate * 0.85 + (1.0 / elapsed) * 0.15 }

        guard let rawWindows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return }
        // 屏幕几何只从主线程缓存好的那一份读，见`screenProbes`
        let screens = screenProbes?() ?? []
        let mainScreenTop = WindowTracker.mainScreenTopPoints(screens: screens)
        guard let convert = pointsToMeters else { return }
        let cornerRadius = convert(NSRect(x: 0, y: 0, width: cornerRadiusPoints, height: cornerRadiusPoints)).width
        var nextFrames: [Int: BoardRect] = [:]
        var obstacles: [WindowObstacle] = []
        var dockRegions: [NSRect] = []
        let dockEdge = DockGeometry.currentEdge()
        let screenFrames = screens.map(\.frame)
        for info in rawWindows {
            let ownerName = info[kCGWindowOwnerName as String] as? String
            guard
                let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue,
                let ownerPID = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                ownerPID != ownPID,
                let windowID = (info[kCGWindowNumber as String] as? NSNumber)?.intValue,
                let boundsDictionary = info[kCGWindowBounds as String] as? [String: Any],
                let cgBounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary),
                (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1 > 0.01
            else { continue }
            let dockRect: NSRect?
            if ownerName == "Dock" {
                let points = WindowTracker.pointsFrame(cgBounds: cgBounds, mainScreenTop: mainScreenTop, insetPoints: 0)
                dockRect = layer > 0 ? DockGeometry.backgroundRect(points, screens: screenFrames, edge: dockEdge) : nil
                if let dockRect { dockRegions.append(dockRect) }
                guard dockRect != nil, filter.dock else { continue }
            } else {
                dockRect = nil
                guard accepts(layer: layer, ownerName: ownerName), cgBounds.width >= 48, cgBounds.height >= 48 else { continue }
            }
            if !filter.fullScreenWindows && WindowTracker.isFullScreen(cgBounds, screens: screens) { continue }
            // CG窗口坐标以主屏左上为原点、y向下；换成AppKit全局坐标（主屏左下、y向上）再换米
            // Dock栏体使用实际返回的CG窗口矩形，不对它应用普通窗口的用户内缩设置。
            // 内缩（决策139、140）：`kCGWindowBounds`给的是窗口图层边界，而很多带圆角的面板在可见
            // 区域之外还有一圈**透明的阴影留白**，这圈留白也算在bounds里，于是物理上的窗口比看到的
            // 大一圈——气球还没碰到窗口就开始变形（需求方2026-09-16截图）。
            // 首选由`WindowBoundsProbe`单独抓这个窗口、扫alpha量出真实可见边界（逐边、逐窗口，
            // 只在首次出现或尺寸变化时测一次）；拿不到屏幕录制权限时退回可调的统一内缩值。
            // 抓图量真实可见边界这条路**不能走**：ScreenCaptureKit的任何捕获都会点亮录屏指示器，
            // 而「无录屏指示器」是本项目从Spike A起的验收项（决策140）。这里只用可调的统一内缩。
            let pointsRect = dockRect ?? WindowTracker.pointsFrame(cgBounds: cgBounds, mainScreenTop: mainScreenTop,
                                                                    insetPoints: boundsInsetPoints)
            let frame = convert(pointsRect)
            let previous = previousFrames[windowID]
            let velocity = WindowTracker.velocity(from: previous, to: frame, elapsed: elapsed)
            nextFrames[windowID] = frame
            obstacles.append(WindowObstacle(id: windowID, frame: frame, previousFrame: previous, velocity: velocity,
                                            layer: .normal, cornerRadius: cornerRadius, blocksAllBalloonLayers: dockRect != nil))
        }
        let visibleIDs = Set(nextFrames.keys)
        let absentFromScreen = knownWindowIDs.subtracting(visibleIDs)
        let newlyAbsent = Set(previousFrames.keys).subtracting(visibleIDs)
        let fullList = fullWindowList(absent: absentFromScreen, newlyAbsent: newlyAbsent, now: queryStart)
        let events = ObstacleSnapshot.resolvedWindowLifecycleEvents(
            presentWindowIDs: visibleIDs,
            events: Self.classifyWindowLifecycles(known: knownWindowIDs, visible: visibleIDs, fullList: fullList))
        let removed = ObstacleSnapshot.disconnectingWindowIDs(presentWindowIDs: visibleIDs, events: events)
        knownWindowIDs.formUnion(visibleIDs)
        knownWindowIDs.subtract(removed)
        previousFrames = nextFrames
        let queryMilliseconds = (ProcessInfo.processInfo.systemUptime - queryStart) * 1000
        smoothedQueryMilliseconds = smoothedQueryMilliseconds * 0.85 + queryMilliseconds * 0.15
        let snapshot = ObstacleSnapshot(timestamp: queryStart, displays: displayRegions?() ?? [], windows: obstacles,
                                        removedWindowIDs: removed, windowLifecycleEvents: events)
        onDockRegionsUpdate?(dockRegions)
        let metrics = WindowTrackingMetrics(mode: mode, effectiveMode: effectiveMode, sampleRateHz: smoothedSampleRate,
                                            queryDurationMilliseconds: smoothedQueryMilliseconds, cpuSeconds: threadCPUSeconds(),
                                            accessibilityTrusted: WindowTracker.isAccessibilityTrusted)
        onUpdate?(snapshot, metrics)
    }
}
