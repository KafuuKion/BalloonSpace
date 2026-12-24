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

/// Native Dock AXList frames only. Sampling cannot stall the tracker or main thread.
final class DockAXFrameSampler: @unchecked Sendable {
    enum Availability: Equatable { case fresh, pending, unavailable }
    struct Snapshot {
        let frames: [pid_t: [CGRect]]
        let availability: Availability
        let sampledAt: Double
        let pendingDeadline: Double?
    }
    private let readFrames: (pid_t) -> ([CGRect], [String: Any], Bool)
    private let trusted: () -> Bool
    init(readFrames: @escaping (pid_t) -> ([CGRect], [String: Any], Bool) = DockAXFrameSampler.listFrames,
         trusted: @escaping () -> Bool = AXIsProcessTrusted) {
        self.readFrames = readFrames
        self.trusted = trusted
    }
    private var complete = false
    private var completion: (() -> Void)?
    private let queue = DispatchQueue(label: "BalloonSpace.DockAXGeometry", qos: .utility)
    private let lock = NSLock()
    private var pending = false
    private var requestedAt: Double = -.infinity
    private var sampledAt: Double = -.infinity
    private var frames: [pid_t: [CGRect]] = [:]
    private var lastDiagnostic: [String: Any] = ["sampled": false]

    func snapshot(pids: [pid_t], now: Double, requestSample: Bool = true,
                  onSample: @escaping () -> Void = {}) -> Snapshot {
        lock.lock()
        let fresh = complete && Set(pids) == Set(frames.keys) && now - sampledAt <= 0.25
        let cached = fresh ? frames : [:]
        let request = requestSample && !pending && !pids.isEmpty && now - requestedAt >= 0.1
        if request { pending = true; requestedAt = now }
        if pending { completion = onSample }
        let availability: Availability = fresh ? .fresh
            : pending && now - requestedAt < 0.25 ? .pending : .unavailable
        let cachedSampleTime = sampledAt
        let deadline = availability == .pending ? requestedAt + 0.25 : nil
        lock.unlock()
        if request {
            queue.async { [self] in
                var next: [pid_t: [CGRect]] = [:]
                let trusted = self.trusted()
                var samples: [[String: Any]] = []
                var nextComplete = trusted
                if trusted {
                    for pid in pids {
                        let (rects, diagnostic, succeeded) = readFrames(pid)
                        nextComplete = nextComplete && succeeded
                        next[pid] = rects
                        samples.append(diagnostic)
                    }
                }
                lock.lock()
                lastDiagnostic = ["sampled": true, "accessibilityTrusted": trusted,
                                  "requestUptime": now, "applications": samples]
                frames = next
                complete = nextComplete
                lastDiagnostic["complete"] = nextComplete
                sampledAt = now // Expire from request time, including time spent in IPC.
                pending = false
                let callback = completion
                completion = nil
                lock.unlock()
                callback?()
            }
        }
        return Snapshot(frames: cached, availability: availability, sampledAt: cachedSampleTime,
                        pendingDeadline: deadline)
    }

    func diagnostics() -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        var result = lastDiagnostic
        if sampledAt.isFinite { result["sampleAgeSeconds"] = ProcessInfo.processInfo.systemUptime - sampledAt }
        else { result["sampleAgeSeconds"] = NSNull() }
        result["pending"] = pending
        let now = ProcessInfo.processInfo.systemUptime
        result["availability"] = complete && now - sampledAt <= 0.25 ? "fresh"
            : pending && now - requestedAt < 0.25 ? "pending" : "unavailable"
        return result
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> (Int, CFTypeRef?) {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return (Int(status.rawValue), status == .success ? value : nil)
    }

    static func listFrames(pid: pid_t) -> ([CGRect], [String: Any], Bool) {
        let app = AXUIElementCreateApplication(pid)
        let timeoutStatus = AXUIElementSetMessagingTimeout(app, 0.02)
        guard timeoutStatus == .success else {
            return ([], ["pid": Int(pid), "timeoutStatus": Int(timeoutStatus.rawValue)], false)
        }
        let (childrenStatus, rawChildren) = attribute(app, kAXChildrenAttribute)
        var diagnostic: [String: Any] = ["pid": Int(pid), "timeoutStatus": Int(timeoutStatus.rawValue),
                                         "childrenStatus": childrenStatus]
        guard let children = rawChildren as? [AXUIElement] else { return ([], diagnostic, false) }
        var succeeded = children.count <= 8
        var result: [CGRect] = []
        var childDiagnostics: [[String: Any]] = []
        // Read the list container itself. Never descend into its magnifying Dock items.
        for child in children.prefix(8) {
            let childTimeoutStatus = AXUIElementSetMessagingTimeout(child, 0.02)
            guard childTimeoutStatus == .success else {
                childDiagnostics.append(["timeoutStatus": Int(childTimeoutStatus.rawValue)])
                succeeded = false
                continue
            }
            let (roleStatus, rawRole) = attribute(child, kAXRoleAttribute)
            let role = rawRole as? String
            if roleStatus != 0 || role == nil { succeeded = false }
            var reading: [String: Any] = ["roleStatus": roleStatus, "role": role as Any? ?? NSNull()]
            if role == kAXListRole {
                let (positionStatus, position) = attribute(child, kAXPositionAttribute)
                let (sizeStatus, size) = attribute(child, kAXSizeAttribute)
                reading["positionStatus"] = positionStatus
                reading["sizeStatus"] = sizeStatus
                var validFrame = false
                if let position, CFGetTypeID(position) == AXValueGetTypeID(),
                   let size, CFGetTypeID(size) == AXValueGetTypeID() {
                    var point = CGPoint.zero
                    var dimensions = CGSize.zero
                    if AXValueGetValue(position as! AXValue, .cgPoint, &point),
                       AXValueGetValue(size as! AXValue, .cgSize, &dimensions) {
                        let rect = CGRect(origin: point, size: dimensions)
                        if rect.origin.x.isFinite && rect.origin.y.isFinite && rect.size.width.isFinite && rect.size.height.isFinite
                            && rect.size.width > 0 && rect.size.height > 0 {
                            result.append(rect)
                            validFrame = true
                            reading["cgFrame"] = ["x": Double(point.x), "y": Double(point.y),
                                                  "width": Double(dimensions.width), "height": Double(dimensions.height)]
                        }
                    }
                }
                succeeded = succeeded && validFrame
            }
            childDiagnostics.append(reading)
        }
        diagnostic["children"] = childDiagnostics
        diagnostic["listFrameCount"] = result.count
        return (result, diagnostic, succeeded)
    }

}

/// Rows of `CGWindowListCopyWindowInfo` with the fields the tracker reads, under native
/// Swift string keys. Bridging the whole list (`as? [[String: Any]]`) converted every key
/// of every window and then hashed and compared CF-backed key strings on each lookup; at
/// the 60 Hz capture rate that was most of the tracker thread's CPU. The values are the
/// same CF objects, so every cast downstream reads the same data; a row only omits keys the
/// tracker never reads. Native and CF-backed keys with the same text are equal `String`s,
/// so test rows built with `kCGWindow… as String` keys are read the same way.
enum CGWindowRow {
    static let layer = native(kCGWindowLayer), ownerPID = native(kCGWindowOwnerPID)
    static let number = native(kCGWindowNumber), bounds = native(kCGWindowBounds)
    static let alpha = native(kCGWindowAlpha), name = native(kCGWindowName)
    static let ownerName = native(kCGWindowOwnerName)
    private static let fields: [(CFString, String)] = [(kCGWindowLayer, layer), (kCGWindowOwnerPID, ownerPID),
        (kCGWindowNumber, number), (kCGWindowBounds, bounds), (kCGWindowAlpha, alpha),
        (kCGWindowName, name), (kCGWindowOwnerName, ownerName)]
    private static func native(_ key: CFString) -> String {
        String(decoding: Array((key as String).utf8), as: UTF8.self)
    }

    /// `(value as? [String: Any]).flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }`
    /// without converting the window's bounds dictionary to Swift and back for every window.
    /// The same dictionaries are accepted (string keys only) and parsed by the same function.
    static func rect(_ value: Any?) -> CGRect? {
        guard let value else { return nil }
        if let dictionary = value as? NSDictionary {
            for key in dictionary.allKeys where !(key is NSString) { return nil }
            return CGRect(dictionaryRepresentation: dictionary as CFDictionary)
        }
        guard let bounds = value as? [String: Any] else { return nil }
        return CGRect(dictionaryRepresentation: bounds as CFDictionary)
    }

    /// nil where `list as? [[String: Any]]` is nil: no list, or an element that is not a dictionary.
    static func rows(_ list: CFArray?) -> [[String: Any]]? {
        guard let list else { return nil }
        let count = CFArrayGetCount(list)
        var rows: [[String: Any]] = []
        rows.reserveCapacity(count)
        for index in 0..<count {
            guard let element = CFArrayGetValueAtIndex(list, index) else { return nil }
            let object = Unmanaged<AnyObject>.fromOpaque(element).takeUnretainedValue()
            guard CFGetTypeID(object) == CFDictionaryGetTypeID() else { return nil }
            let dictionary = unsafeBitCast(object, to: CFDictionary.self)
            var row = [String: Any](minimumCapacity: fields.count)
            for (cfKey, key) in fields {
                if let value = CFDictionaryGetValue(dictionary, Unmanaged.passUnretained(cfKey).toOpaque()) {
                    row[key] = Unmanaged<AnyObject>.fromOpaque(value).takeUnretainedValue()
                }
            }
            rows.append(row)
        }
        return rows
    }
}

/// 窗口追踪（P6核心）：在独立线程上把`CGWindowListCopyWindowInfo`的结果换算成米制`ObstacleSnapshot`。
/// 两种实现：轮询（30 Hz，Spike A验证过）与事件（辅助功能事件触发查询 + 2 Hz校准，Q31）。
/// 过滤：普通窗口层（`kCGWindowLayer == 0`）、可见、非本进程、尺寸≥48 pt、alpha>0.01；按类别的设置项过滤属P5。
final class WindowTracker {
    enum Mode: String { case auto, event, polling }

    var onUpdate: ((ObstacleSnapshot, WindowTrackingMetrics) -> Void)?
    /// Raw ordinary window and confirmed Dock points from one tracker sample,
    /// independent of physics filters and before potentially slow lifecycle work.
    var onPointerWindowsUpdate: ((PointerWindowSnapshot) -> Void)?
    /// Ordinary windows of other apps (CG layer 0) that each cover a whole screen by the
    /// `FullscreenPauseEvaluator` threshold, in AppKit points, from the same sample (no extra
    /// query). Sent only when the list changes; feeds "pause when a window fills the screen".
    var onScreenCoveringWindowsUpdate: (([NSRect]) -> Void)?
    private var publishedScreenCoveringWindows: [NSRect]?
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
    private var lastPublishedBoundsInsetPoints: CGFloat?
    /// Keep IDs through temporary onscreen absence so a later full-list check can prove removal.
    private var knownWindowIDs: Set<Int> = []
    private var lastFullListIDs: Set<Int>?
    private var lastFullWindows: [TrackedWindowIdentity] = []
    private var lastFullListQueryTime: TimeInterval = 0
    private var previousSampleTime = ProcessInfo.processInfo.systemUptime
    private var smoothedSampleRate: Double = 30
    private var smoothedQueryMilliseconds: Double = 0
    private let dockAXSampler: DockAXFrameSampler
    private let minimizedSampler: MinimizedWindowSampler
    init(dockAXSampler: DockAXFrameSampler = DockAXFrameSampler(),
         minimizedSampler: MinimizedWindowSampler = MinimizedWindowSampler()) {
        self.dockAXSampler = dockAXSampler
        self.minimizedSampler = minimizedSampler
    }
    private let dockDiagnosticLock = NSLock()
    private var lastDockBackgrounds: [[String: Any]] = []
    private var confirmedDock: [Int: ConfirmedDockBackground] = [:]
    var currentDockDiagnostics: [String: Any] {
        var result = dockAXSampler.diagnostics()
        dockDiagnosticLock.lock()
        result["selectedBackgrounds"] = lastDockBackgrounds
        dockDiagnosticLock.unlock()
        return result
    }
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private var observers: [pid_t: AXObserver] = [:]
    private var refreshScheduled = false
    private var machThread: thread_t = 0
    private var workspaceTokens: [NSObjectProtocol] = []
    private var startTime = ProcessInfo.processInfo.systemUptime
    private let lifecycleLock = NSRecursiveLock()
    private var dockRefreshGeneration: UInt64 = 0
    private let refreshGate = NSRecursiveLock()
    private var dockPendingTimer: CFRunLoopTimer?
    private var liveSessions: Set<UInt64> = []
    // Controlled barriers and geometry avoid native UI queries in lifecycle regression tests.
    var beforeSessionRegisterForTesting: ((UInt64) -> Void)?
    var beforeRunLoopForTesting: ((UInt64) -> Void)?
    var onSessionExitForTesting: ((UInt64) -> Void)?
    var snapshotProviderForTesting: ((UInt64) -> ObstacleSnapshot)?
    var rawWindowsProviderForTesting: (() -> [[String: Any]]?)?
    var fullWindowIDsProviderForTesting: (() -> Set<Int>?)?
    var fullWindowsProviderForTesting: (() -> [[String: Any]]?)?
    var dockIdentityForTesting: ((pid_t) -> Bool)?
    var dockEdgeForTesting: DockGeometry.Edge?
    func requestRefreshForTesting() { scheduleRefresh() }
    var liveSessionCountForTesting: Int {
        lifecycleLock.lock(); defer { lifecycleLock.unlock() }
        return liveSessions.count
    }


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
        let generation = dockRefreshGeneration
        self.mode = mode
        startTime = ProcessInfo.processInfo.systemUptime
        let t = Thread { [weak self] in
            guard let self else { return }
            defer { self.onSessionExitForTesting?(generation) }
            self.beforeSessionRegisterForTesting?(generation)
            let rl = CFRunLoopGetCurrent()
            self.lifecycleLock.lock()
            guard self.dockRefreshGeneration == generation else {
                self.lifecycleLock.unlock()
                return
            }
            self.liveSessions.insert(generation)
            self.machThread = mach_thread_self()
            self.runLoop = rl
            self.configureMode(generation: generation)
            self.lifecycleLock.unlock()
            defer {
                self.lifecycleLock.lock()
                self.liveSessions.remove(generation)
                if self.dockRefreshGeneration == generation { self.stopLocked() }
                self.lifecycleLock.unlock()
            }
            self.refresh(generation: generation)
            self.lifecycleLock.lock()
            let current = self.dockRefreshGeneration == generation && self.runLoop === rl
            self.lifecycleLock.unlock()
            guard current else { return }
            self.beforeRunLoopForTesting?(generation)
            // stopLocked queues an owner-loop stop as well as waking it, covering this entry gap.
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
        dockRefreshGeneration &+= 1
        onPointerWindowsUpdate?(.unavailable(at: ProcessInfo.processInfo.systemUptime))
        // The next session reports its first sample even if the list is unchanged.
        publishedScreenCoveringWindows = nil
        minimizedSampler.invalidate()
        refreshScheduled = false
        if let pending = dockPendingTimer {
            CFRunLoopTimerInvalidate(pending)
            dockPendingTimer = nil
        }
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
            // CFRunLoopStop before Run can be lost; this block also executes if Run starts later.
            // Resolve the current loop inside its callback so no captured loop/block retain cycle remains.
            CFRunLoopPerformBlock(rl, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(CFRunLoopGetCurrent())
            }
            CFRunLoopStop(rl)
            CFRunLoopWakeUp(rl)
            runLoop = nil
        }
        for token in workspaceTokens { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        workspaceTokens.removeAll()
        thread = nil
    }

    private func configureMode(generation: UInt64) {
        // macOS does not stream AX move events reliably; the existing polling policy remains.
        effectiveMode = .polling
        let interval = pollingInterval
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + interval,
            interval, 0, 0) { [weak self] _ in
                self?.refresh(generation: generation)
            }
        self.timer = timer
        if let rl = runLoop { CFRunLoopAddTimer(rl, timer, .commonModes) }
        if effectiveMode == .event { installObservers() }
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
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        guard !refreshScheduled, let rl = runLoop else { return }
        refreshScheduled = true
        let generation = dockRefreshGeneration
        CFRunLoopPerformBlock(rl, CFRunLoopMode.commonModes.rawValue) { [weak self] in
            guard let self else { return }
            self.lifecycleLock.lock()
            guard self.dockRefreshGeneration == generation, self.runLoop === rl else {
                self.lifecycleLock.unlock()
                return
            }
            self.refreshScheduled = false
            self.lifecycleLock.unlock()
            self.refresh(generation: generation)
        }
        CFRunLoopWakeUp(rl)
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

    struct DockWindowDescriptor {
        let id: Int
        let pid: pid_t
        let name: String?
        let cgBounds: CGRect
        let onScreen: Bool
    }

    /// A native AXList rectangle must belong to exactly one currently onscreen Dock CG container.
    /// Its own frame, rather than the full-screen CG container, supplies all click/physics geometry.
    static func dockAXBackgrounds(windows: [DockWindowDescriptor], frames: [pid_t: [CGRect]],
                                  mainScreenTop: CGFloat, screens: [NSRect], edge: DockGeometry.Edge) -> [Int: NSRect] {
        var result: [Int: NSRect] = [:]
        var ambiguousIDs = Set<Int>()
        for (pid, candidates) in frames {
            for candidate in candidates {
                let points = pointsFrame(cgBounds: candidate, mainScreenTop: mainScreenTop, insetPoints: 0)
                guard let rect = DockGeometry.backgroundRect(points, screens: screens, edge: edge) else { continue }
                // AXList can extend past a screen while the Dock is expanded or animating its size.
                // Bind the visible, screen-clipped bar to its CG container in CG coordinates.
                let visibleCG = CGRect(x: rect.minX, y: mainScreenTop - rect.maxY,
                                       width: rect.width, height: rect.height)
                let owners = windows.filter {
                    $0.pid == pid && $0.onScreen && ($0.name == nil || $0.name == "Dock")
                        && $0.cgBounds.contains(visibleCG)
                }
                guard owners.count == 1 else { continue }
                let id = owners[0].id
                if let existing = result[id], existing != rect { ambiguousIDs.insert(id) }
                result[id] = rect
            }
        }
        for id in ambiguousIDs { result.removeValue(forKey: id) }
        return result
    }

    /// A confirmed Dock bar has its own geometry; its fullscreen CG container is not a fullscreen app window.
    static func shouldExcludeFullScreenWindow(_ cgBounds: CGRect, dockBackground: NSRect?,
                                              screens: [ScreenProbe], includeFullScreenWindows: Bool) -> Bool {
        !includeFullScreenWindows && dockBackground == nil && isFullScreen(cgBounds, screens: screens)
    }

    /// 窗口层级到过滤类别（Q32）。CGWindowLevel：0普通窗口，桌面部件为负，浮动窗口与系统UI为正。
    /// Dock单独一档（决策157）。真正进入障碍物表之前还要经过DockGeometry的背景栏形状判定，
    /// 不能把Dock进程名下的图标、Mission Control等窗口一并当作栏体。
    private static func acceptsNonDockObstacle(layer: Int, bounds: CGRect, screens: [ScreenProbe],
                                               filter: WindowObstacleFilter) -> Bool {
        if layer == 0 {
            // Full-screen and ordinary app windows are separate user choices.
            return isFullScreen(bounds, screens: screens) ? filter.fullScreenWindows : filter.normalWindows
        }
        if shouldExcludeFullScreenWindow(bounds, dockBackground: nil, screens: screens,
                                         includeFullScreenWindows: filter.fullScreenWindows) { return false }
        if layer < 0 { return filter.desktopWidgets }
        // 正层级里，菜单栏在很高的层级，浮动面板紧贴普通窗口之上
        let floatingUpperBound = Int(CGWindowLevelForKey(.floatingWindow))
        return layer <= floatingUpperBound ? filter.floatingWindows : filter.systemUI
    }

    /// 全屏窗口判定：矩形与某个屏幕完全重合。纯函数，供离屏测试按任意布局验。
    static func isFullScreen(_ cgBounds: CGRect, screens: [ScreenProbe]) -> Bool {
        let window = pointsFrame(cgBounds: cgBounds, mainScreenTop: mainScreenTopPoints(screens: screens),
                                 insetPoints: 0)
        return !fullScreenMatches(window, screens: screens).isEmpty
    }

    private static func fullScreenMatches(_ windowPoints: NSRect, screens: [ScreenProbe]) -> [ScreenProbe] {
        screens.filter { screen in
            abs(windowPoints.minX - screen.frame.minX) < 2 && abs(windowPoints.minY - screen.frame.minY) < 2
                && abs(windowPoints.width - screen.frame.width) < 2 && abs(windowPoints.height - screen.frame.height) < 2
        }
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

    static func pointerWindowRegions(_ rawWindows: [[String: Any]], ownPID: pid_t,
                                     mainScreenTop: CGFloat, dockPIDs: Set<pid_t>,
                                     screens: [ScreenProbe] = [],
                                     dockEdge: DockGeometry.Edge = .bottom) -> [NSRect] {
        let normalWindowLevel = Int(CGWindowLevelForKey(.normalWindow))
        let statusWindowLevel = Int(CGWindowLevelForKey(.statusWindow))
        let screenFrames = screens.map(\.frame)
        return rawWindows.compactMap { info in
            guard let pid = (info[CGWindowRow.ownerPID] as? NSNumber)?.int32Value,
                  let layer = (info[CGWindowRow.layer] as? NSNumber)?.intValue,
                  layer >= 0, layer <= statusWindowLevel,
                  // Our Settings window can cover a behind balloon, just like
                  // another app's window. Our balloon surfaces use other levels.
                  pid != ownPID || layer == normalWindowLevel,
                  (info[CGWindowRow.alpha] as? NSNumber)?.doubleValue ?? 1 > 0.01,
                  let rect = CGWindowRow.rect(info[CGWindowRow.bounds]),
                  rect.minX.isFinite, rect.minY.isFinite, rect.width.isFinite, rect.height.isFinite,
                  rect.width > 0, rect.height > 0 else { return nil }
            // Full-screen floating/status overlays (transparent click/cursor effects) must not block behind balloons.
            if layer > normalWindowLevel && !screens.isEmpty && isFullScreen(rect, screens: screens) {
                return nil
            }
            let points = pointsFrame(cgBounds: rect, mainScreenTop: mainScreenTop, insetPoints: 0)
            let isDock = dockPIDs.contains(pid) || (info[CGWindowRow.ownerName] as? String == "Dock")
            if isDock {
                guard !screens.isEmpty,
                      !isFullScreen(rect, screens: screens),
                      DockGeometry.backgroundRect(points, screens: screenFrames, edge: dockEdge) == nil
                else { return nil }
            }
            // No 48 pt threshold, category/fullscreen filter, inset or world conversion.
            // Dock's fullscreen containers and bar are handled by its dedicated dockRegions path.
            return points
        }
    }

    /// Layer-0 windows of other processes covering some screen's `visibleFrame` per
    /// `FullscreenPauseEvaluator.windowCoversScreen`. No physics filter or inset: a
    /// full-screen window is excluded from obstacles by default but still hides the desktop.
    static func screenCoveringWindows(_ rawWindows: [[String: Any]], ownPID: pid_t,
                                      mainScreenTop: CGFloat, screens: [ScreenProbe]) -> [NSRect] {
        let normalWindowLevel = Int(CGWindowLevelForKey(.normalWindow))
        func board(_ r: NSRect) -> BoardRect {
            BoardRect(x: Double(r.minX), y: Double(r.minY), width: Double(r.width), height: Double(r.height))
        }
        return rawWindows.compactMap { info in
            guard let pid = (info[CGWindowRow.ownerPID] as? NSNumber)?.int32Value, pid != ownPID,
                  (info[CGWindowRow.layer] as? NSNumber)?.intValue == normalWindowLevel,
                  (info[CGWindowRow.alpha] as? NSNumber)?.doubleValue ?? 1 >= 0.95,
                  let rect = CGWindowRow.rect(info[CGWindowRow.bounds]),
                  rect.minX.isFinite, rect.minY.isFinite, rect.width.isFinite, rect.height.isFinite,
                  rect.width > 0, rect.height > 0 else { return nil }
            let frame = pointsFrame(cgBounds: rect, mainScreenTop: mainScreenTop, insetPoints: 0)
            return screens.contains(where: {
                FullscreenPauseEvaluator.windowCoversScreen([board(frame)], screenFrame: board($0.visibleFrame))
            }) ? frame : nil
        }
    }

    private func publishScreenCoveringWindows(_ value: [NSRect], generation: UInt64) {
        lifecycleLock.lock(); defer { lifecycleLock.unlock() }
        guard dockRefreshGeneration == generation, value != publishedScreenCoveringWindows else { return }
        publishedScreenCoveringWindows = value
        onScreenCoveringWindowsUpdate?(value)
    }

    private func publishPointerWindows(_ value: PointerWindowSnapshot, generation: UInt64) {
        lifecycleLock.lock(); defer { lifecycleLock.unlock() }
        guard dockRefreshGeneration == generation else { return }
        onPointerWindowsUpdate?(value)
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
    /// （决策184归2）。调用来自主线程；与查询历史更新共用refreshGate，避免跨线程清空竞态。
    func resetVelocityHistory() {
        refreshGate.lock(); defer { refreshGate.unlock() }
        previousFrames = [:]
    }

    /// 仅供测试：注入历史帧，验证「比例变了、历史没清空」会算出假速度，以及`resetVelocityHistory()`
    /// 确实把它清空。产品代码从不调这个方法。
    func setPreviousFramesForTesting(_ frames: [Int: BoardRect]) {
        refreshGate.lock(); defer { refreshGate.unlock() }
        previousFrames = frames
    }

    /// 仅供测试：读回历史帧。
    func previousFramesForTesting() -> [Int: BoardRect] {
        refreshGate.lock(); defer { refreshGate.unlock() }
        return previousFrames
    }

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
        lastFullListQueryTime = now
        if let provider = fullWindowIDsProviderForTesting {
            lastFullWindows = [] // IDs alone provide no public AX identity evidence.
            lastFullListIDs = provider()
            return lastFullListIDs
        }
        let rawAll = fullWindowsProviderForTesting?()
            ?? (fullWindowsProviderForTesting == nil
                ? CGWindowRow.rows(CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID))
                : nil)
        guard let rawAll, !rawAll.isEmpty else {
            lastFullListIDs = nil
            lastFullWindows = []
            return nil
        }
        let ids = Set(rawAll.compactMap { ($0[CGWindowRow.number] as? NSNumber)?.intValue })
        lastFullListIDs = ids
        lastFullWindows = rawAll.compactMap { info in
            guard let id = (info[CGWindowRow.number] as? NSNumber)?.intValue,
                  let pid = (info[CGWindowRow.ownerPID] as? NSNumber)?.int32Value,
                  let frame = CGWindowRow.rect(info[CGWindowRow.bounds]) else { return nil }
            return TrackedWindowIdentity(id: id, pid: pid, title: info[CGWindowRow.name] as? String,
                                         frame: frame)
        }
        return ids
    }

    struct ConfirmedDockBackground {
        let pid: pid_t
        let cgContainer: CGRect
        let pointFrame: NSRect
        let screen: NSRect
        let mainScreenTop: CGFloat
        let edge: DockGeometry.Edge
        let confirmedAt: Double
    }

    /// Explicit degraded retention. A current hidden/replaced/resized container invalidates the old reading.
    static func retainedDockBackgrounds(_ confirmed: [Int: ConfirmedDockBackground],
        windows: [DockWindowDescriptor], mainScreenTop: CGFloat, screens: [NSRect],
        edge: DockGeometry.Edge) -> [Int: NSRect] {
        var result: [Int: NSRect] = [:]
        for window in windows {
            guard window.onScreen, let previous = confirmed[window.id], window.pid == previous.pid,
                  window.cgBounds == previous.cgContainer, mainScreenTop == previous.mainScreenTop,
                  edge == previous.edge, screens.contains(previous.screen),
                  DockGeometry.backgroundRect(previous.pointFrame, screens: [previous.screen], edge: edge)
                    == previous.pointFrame else { continue }
            let cgFrame = CGRect(x: previous.pointFrame.minX,
                y: mainScreenTop - previous.pointFrame.maxY,
                width: previous.pointFrame.width, height: previous.pointFrame.height)
            guard window.cgBounds.contains(cgFrame) else { continue }
            result[window.id] = previous.pointFrame
        }
        return result
    }

    enum DockPublicationDecision: Equatable { case publish, deferPending }
    static func dockPublicationDecision(needsAX: Bool,
        availability: DockAXFrameSampler.Availability, confirmedCGInvalidated: Bool = false) -> DockPublicationDecision {
        guard needsAX && !confirmedCGInvalidated else { return .publish } // Current CG absence confirms hidden immediately.
        return availability == .pending ? .deferPending : .publish
    }

    private func scheduleDockDeadline(on sampledRunLoop: CFRunLoop?, generation: UInt64,
                                      deadline: Double) {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        guard let sampledRunLoop, runLoop === sampledRunLoop, dockRefreshGeneration == generation,
              dockPendingTimer == nil else { return }
        let delay = max(deadline - ProcessInfo.processInfo.systemUptime, 0.001)
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + delay,
            0, 0, 0) { [weak self] _ in
                guard let self else { return }
                self.lifecycleLock.lock()
                guard self.dockRefreshGeneration == generation else {
                    self.lifecycleLock.unlock()
                    return
                }
                self.dockPendingTimer = nil
                self.lifecycleLock.unlock()
                // Timeout validates CG once; it cannot launch another AX request.
                self.refresh(generation: generation, requestDockAX: false)
            }
        dockPendingTimer = timer
        CFRunLoopAddTimer(sampledRunLoop, timer, .commonModes)
        CFRunLoopWakeUp(sampledRunLoop)
    }

    /// One completion refresh validates the current CG list; it cannot start another AX request.
    private func refreshAfterDockSample(on sampledRunLoop: CFRunLoop, generation: UInt64) {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        guard runLoop === sampledRunLoop, dockRefreshGeneration == generation else { return }
        CFRunLoopPerformBlock(sampledRunLoop, CFRunLoopMode.commonModes.rawValue) { [weak self] in
            guard let self else { return }
            self.lifecycleLock.lock()
            let current = self.runLoop === sampledRunLoop && self.dockRefreshGeneration == generation
            self.lifecycleLock.unlock()
            guard current else { return }
            self.refresh(generation: generation, requestDockAX: false)
        }
        CFRunLoopWakeUp(sampledRunLoop)
    }

    private func refresh(generation: UInt64, requestDockAX: Bool = true) {
        refreshGate.lock()
        defer { refreshGate.unlock() }
        lifecycleLock.lock()
        let current = dockRefreshGeneration == generation && runLoop != nil
        lifecycleLock.unlock()
        guard current else { return }
        let oldFrames = previousFrames, oldKnown = knownWindowIDs
        let oldFullIDs = lastFullListIDs, oldFullTime = lastFullListQueryTime
        let oldFullWindows = lastFullWindows
        let oldSampleTime = previousSampleTime, oldRate = smoothedSampleRate
        let oldQueryTime = smoothedQueryMilliseconds
        var published = false
        defer {
            if !published {
                previousFrames = oldFrames; knownWindowIDs = oldKnown
                lastFullListIDs = oldFullIDs; lastFullListQueryTime = oldFullTime
                lastFullWindows = oldFullWindows
                previousSampleTime = oldSampleTime; smoothedSampleRate = oldRate
                smoothedQueryMilliseconds = oldQueryTime
            }
        }
        if let provider = snapshotProviderForTesting {
            let snapshot = provider(generation)
            previousFrames = Dictionary(uniqueKeysWithValues: snapshot.windows.map { ($0.id, $0.frame) })
            lifecycleLock.lock()
            defer { lifecycleLock.unlock() }
            guard dockRefreshGeneration == generation else { return }
            published = true
            onUpdate?(snapshot, WindowTrackingMetrics(mode: mode, effectiveMode: effectiveMode,
                sampleRateHz: 0, queryDurationMilliseconds: 0, cpuSeconds: 0, accessibilityTrusted: false))
            return
        }
        let queryStart = ProcessInfo.processInfo.systemUptime
        let elapsed = max(queryStart - previousSampleTime, 0.001)
        previousSampleTime = queryStart
        if elapsed >= 0.005 { smoothedSampleRate = smoothedSampleRate * 0.85 + (1.0 / elapsed) * 0.15 }

        let raw: [[String: Any]]?
        if let provider = rawWindowsProviderForTesting { raw = provider() }
        else { raw = CGWindowRow.rows(CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)) }
        guard let rawWindows = raw else {
            publishPointerWindows(.unavailable(at: queryStart), generation: generation)
            return
        }
        // 屏幕几何只从主线程缓存好的那一份读，见`screenProbes`
        let screens = screenProbes?() ?? []
        guard !screens.isEmpty else {
            // Without the screen origin, CG bounds cannot advance collision geometry or its velocity history.
            publishPointerWindows(.unavailable(at: queryStart), generation: generation)
            return
        }
        let mainScreenTop = WindowTracker.mainScreenTopPoints(screens: screens)
        guard let convert = pointsToMeters else { return }
        let cornerRadius = convert(NSRect(x: 0, y: 0, width: cornerRadiusPoints, height: cornerRadiusPoints)).width
        let insetPoints = boundsInsetPoints
        let insetChanged = lastPublishedBoundsInsetPoints != insetPoints
        var nextFrames: [Int: BoardRect] = [:]
        var obstacles: [WindowObstacle] = []
        var dockRegions: [NSRect] = []
        var selectedDockBackgrounds: [[String: Any]] = []
        let dockEdge = dockEdgeForTesting ?? DockGeometry.currentEdge()
        let screenFrames = screens.map(\.frame)
        var dockWindows: [DockWindowDescriptor] = []
        var dockPIDs = Set<pid_t>()
        var dockIdentityByPID: [pid_t: Bool] = [:]
        for info in rawWindows {
            // The process service is not needed for an ordinary window.
            guard let layer = (info[CGWindowRow.layer] as? NSNumber)?.intValue, layer > 0,
                  let pid = (info[CGWindowRow.ownerPID] as? NSNumber)?.int32Value,
                  let id = (info[CGWindowRow.number] as? NSNumber)?.intValue,
                  let rect = CGWindowRow.rect(info[CGWindowRow.bounds]),
                  (info[CGWindowRow.alpha] as? NSNumber)?.doubleValue ?? 1 > 0.01 else { continue }
            let isDock: Bool
            if let resolved = dockIdentityByPID[pid] {
                isDock = resolved
            } else {
                isDock = dockIdentityForTesting?(pid) ??
                    (NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.dock")
                dockIdentityByPID[pid] = isDock
            }
            guard isDock else { continue }
            dockPIDs.insert(pid)
            dockWindows.append(DockWindowDescriptor(id: id, pid: pid,
                name: info[CGWindowRow.name] as? String, cgBounds: rect, onScreen: true))
        }
        lifecycleLock.lock()
        guard dockRefreshGeneration == generation, let sampleRunLoop = runLoop else {
            lifecycleLock.unlock()
            return
        }
        lifecycleLock.unlock()
        let axSample = dockAXSampler.snapshot(pids: Array(dockPIDs), now: queryStart, requestSample: requestDockAX) { [weak self] in
            guard let self else { return }
            self.refreshAfterDockSample(on: sampleRunLoop, generation: generation)
        }
        let needsAX = dockWindows.contains { descriptor in
            let points = Self.pointsFrame(cgBounds: descriptor.cgBounds, mainScreenTop: mainScreenTop, insetPoints: 0)
            return DockGeometry.backgroundRect(points, screens: screenFrames, edge: dockEdge) == nil
        }
        let eligibleConfirmed = Self.retainedDockBackgrounds(confirmedDock, windows: dockWindows,
            mainScreenTop: mainScreenTop, screens: screenFrames, edge: dockEdge)
        let confirmedCGInvalidated = confirmedDock.keys.contains { eligibleConfirmed[$0] == nil }
        // A pending Dock AX query must not stall unrelated CG window geometry.
        // Keep only geometrically valid last-confirmed Dock frames below; an
        // unconfirmed Dock contributes no invented obstacle. Its completion or
        // deadline refreshes the Dock independently of ordinary window cadence.
        let dockPending = Self.dockPublicationDecision(needsAX: needsAX, availability: axSample.availability,
                                       confirmedCGInvalidated: confirmedCGInvalidated) == .deferPending
        if dockPending {
            scheduleDockDeadline(on: sampleRunLoop, generation: generation,
                                 deadline: axSample.pendingDeadline ?? queryStart + 0.25)
        }
        let retainedDock = axSample.availability != .fresh ? eligibleConfirmed : [:]
        var nextConfirmedDock: [Int: ConfirmedDockBackground] = [:]
        let axBackgrounds = Self.dockAXBackgrounds(windows: dockWindows, frames: axSample.frames,
            mainScreenTop: mainScreenTop, screens: screenFrames, edge: dockEdge)
        for info in rawWindows {
            let ownerName = info[CGWindowRow.ownerName] as? String
            guard
                let layer = (info[CGWindowRow.layer] as? NSNumber)?.intValue,
                let ownerPID = (info[CGWindowRow.ownerPID] as? NSNumber)?.int32Value,
                ownerPID != ownPID,
                let windowID = (info[CGWindowRow.number] as? NSNumber)?.intValue,
                let cgBounds = CGWindowRow.rect(info[CGWindowRow.bounds]),
                (info[CGWindowRow.alpha] as? NSNumber)?.doubleValue ?? 1 > 0.01
            else { continue }
            let dockRect: NSRect?
            if ownerName == "Dock" || dockPIDs.contains(ownerPID) {
                let points = WindowTracker.pointsFrame(cgBounds: cgBounds, mainScreenTop: mainScreenTop, insetPoints: 0)
                let cgBackground = layer > 0 ? DockGeometry.backgroundRect(points, screens: screenFrames, edge: dockEdge) : nil
                let fallbackBackground: NSRect?
                if layer > 0, cgBackground == nil, axBackgrounds[windowID] == nil,
                   retainedDock[windowID] == nil, axSample.availability == .unavailable,
                   Self.isFullScreen(cgBounds, screens: screens) {
                    fallbackBackground = Self.fullScreenMatches(points, screens: screens).compactMap {
                        DockGeometry.fallbackDockRect(frame: $0.frame, visibleFrame: $0.visibleFrame, edge: dockEdge)
                    }.first
                } else {
                    fallbackBackground = nil
                }
                dockRect = layer > 0
                    ? (cgBackground ?? axBackgrounds[windowID] ?? retainedDock[windowID] ?? fallbackBackground) : nil
                if let dockRect {
                    dockRegions.append(dockRect)
                    let retained = cgBackground == nil && axBackgrounds[windowID] == nil && fallbackBackground == nil
                    let source = cgBackground != nil ? "CGWindow"
                        : axBackgrounds[windowID] != nil ? "AXList"
                        : retained ? "lastConfirmedAXList"
                        : "visibleFrameFallback"
                    if retained {
                        nextConfirmedDock[windowID] = confirmedDock[windowID]
                    } else if fallbackBackground == nil, let screen = screenFrames.first(where: {
                        DockGeometry.backgroundRect(dockRect, screens: [$0], edge: dockEdge) == dockRect
                    }) {
                        nextConfirmedDock[windowID] = ConfirmedDockBackground(pid: ownerPID,
                            cgContainer: cgBounds, pointFrame: dockRect, screen: screen,
                            mainScreenTop: mainScreenTop, edge: dockEdge,
                            confirmedAt: cgBackground != nil ? queryStart : axSample.sampledAt)
                    }
                    selectedDockBackgrounds.append(["cgWindowID": windowID,
                        "source": source, "geometryFresh": !retained,
                        "confirmedAgeSeconds": queryStart - (nextConfirmedDock[windowID]?.confirmedAt ?? queryStart),
                        "axUnavailable": axSample.availability == .unavailable,
                        "axPending": axSample.availability == .pending,
                        "pointFrame": ["x": Double(dockRect.minX), "y": Double(dockRect.minY),
                                       "width": Double(dockRect.width), "height": Double(dockRect.height)]])
                }
                guard dockRect != nil, filter.dock else { continue }
            } else {
                dockRect = nil
                guard cgBounds.width >= 48, cgBounds.height >= 48,
                      Self.acceptsNonDockObstacle(layer: layer, bounds: cgBounds, screens: screens, filter: filter)
                else { continue }
            }
            // CG窗口坐标以主屏左上为原点、y向下；换成AppKit全局坐标（主屏左下、y向上）再换米
            // Dock栏体使用实际返回的CG窗口矩形，不对它应用普通窗口的用户内缩设置。
            // 内缩（决策139、140）：`kCGWindowBounds`给的是窗口图层边界，而很多带圆角的面板在可见
            // 区域之外还有一圈**透明的阴影留白**，这圈留白也算在bounds里，于是物理上的窗口比看到的
            // 大一圈——气球还没碰到窗口就开始变形（需求方2026-09-16截图）。
            // 首选由`WindowBoundsProbe`单独抓这个窗口、扫alpha量出真实可见边界（逐边、逐窗口，
            // 只在首次出现或尺寸变化时测一次）；拿不到屏幕录制权限时退回可调的统一内缩值。
            // 抓图量真实可见边界这条路**不能走**：ScreenCaptureKit的任何捕获都会点亮录屏指示器，
            // 而「无录屏指示器」是本项目从Spike A起的验收项（决策140）。这里只用可调的统一内缩。
            let pointsRect = dockRect.map { DockGeometry.physicsObstacleRect($0, screens: screenFrames, edge: dockEdge) }
                ?? WindowTracker.pointsFrame(cgBounds: cgBounds, mainScreenTop: mainScreenTop, insetPoints: insetPoints)
            let frame = convert(pointsRect)
            // The bounds preference changes the tracked outline, not the window's motion.
            let previous = insetChanged && dockRect == nil ? nil : previousFrames[windowID]
            let velocity = WindowTracker.velocity(from: previous, to: frame, elapsed: elapsed)
            nextFrames[windowID] = frame
            obstacles.append(WindowObstacle(id: windowID, frame: frame, previousFrame: previous, velocity: velocity,
                                            layer: .normal, cornerRadius: cornerRadius, blocksAllBalloonLayers: dockRect != nil))
        }
        // Apply the same sample's accepted Dock and ordinary occlusion
        // together before window lifecycle work or the World queue.
        publishPointerWindows(.sampled(at: queryStart, interval: pollingInterval,
            regions: Self.pointerWindowRegions(rawWindows, ownPID: ownPID,
                mainScreenTop: mainScreenTop, dockPIDs: dockPIDs,
                screens: screens, dockEdge: dockEdge),
            dockRegions: dockRegions), generation: generation)
        publishScreenCoveringWindows(Self.screenCoveringWindows(rawWindows, ownPID: ownPID,
            mainScreenTop: mainScreenTop, screens: screens), generation: generation)
        let visibleIDs = Set(nextFrames.keys)
        let absentFromScreen = knownWindowIDs.subtracting(visibleIDs)
        let newlyAbsent = Set(previousFrames.keys).subtracting(visibleIDs)
        let fullList = fullWindowList(absent: absentFromScreen, newlyAbsent: newlyAbsent, now: queryStart)
        let minimizedPIDs = Set(lastFullWindows.filter {
            absentFromScreen.contains($0.id) && fullList?.contains($0.id) == true
        }.map(\.pid))
        let minimizedStates = minimizedSampler.snapshot(pids: minimizedPIDs, now: queryStart) { [weak self] in
            guard let self else { return }
            self.lifecycleLock.lock()
            let current = self.dockRefreshGeneration == generation
            self.lifecycleLock.unlock()
            if current { self.scheduleRefresh() }
        }
        let minimized = fullList == nil ? Set<Int>() : MinimizedWindowIdentity.confirmed(
            known: knownWindowIDs, visible: visibleIDs, fullWindows: lastFullWindows, states: minimizedStates)
        let events = ObstacleSnapshot.resolvedWindowLifecycleEvents(
            presentWindowIDs: visibleIDs,
            events: Self.classifyWindowLifecycles(known: knownWindowIDs, visible: visibleIDs, fullList: fullList,
                                                confirmedMinimized: minimized))
        let removed = ObstacleSnapshot.disconnectingWindowIDs(presentWindowIDs: visibleIDs, events: events)
        knownWindowIDs.formUnion(visibleIDs)
        knownWindowIDs.subtract(removed)
        previousFrames = nextFrames
        let queryMilliseconds = (ProcessInfo.processInfo.systemUptime - queryStart) * 1000
        smoothedQueryMilliseconds = smoothedQueryMilliseconds * 0.85 + queryMilliseconds * 0.15
        let snapshot = ObstacleSnapshot(timestamp: queryStart, displays: displayRegions?() ?? [], windows: obstacles,
                                        removedWindowIDs: removed, windowLifecycleEvents: events)
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        guard dockRefreshGeneration == generation else { return }
        published = true
        lastPublishedBoundsInsetPoints = insetPoints
        confirmedDock = nextConfirmedDock
        if !dockPending, let pending = dockPendingTimer {
            CFRunLoopTimerInvalidate(pending)
            dockPendingTimer = nil
        }
        dockDiagnosticLock.lock()
        lastDockBackgrounds = selectedDockBackgrounds
        dockDiagnosticLock.unlock()
        let metrics = WindowTrackingMetrics(mode: mode, effectiveMode: effectiveMode, sampleRateHz: smoothedSampleRate,
                                            queryDurationMilliseconds: smoothedQueryMilliseconds, cpuSeconds: threadCPUSeconds(),
                                            accessibilityTrusted: WindowTracker.isAccessibilityTrusted)
        onUpdate?(snapshot, metrics)
    }
}
