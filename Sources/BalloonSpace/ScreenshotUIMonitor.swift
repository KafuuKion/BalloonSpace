import AppKit
import CoreGraphics
import Darwin
import QuartzCore

/// 监测 macOS 内置截图交互 UI（`screencapture` / `screencaptureui` / `Screenshot`），用于截图窗口选择器避让。
///
/// 系统截图的窗口选择器（⌘⇧4+空格 / ⌘⇧5 捕捉所选窗口）会按窗口层级对桌面以上全部可见窗口做命中检测，
/// 仅设置 `ignoresMouseEvents = true` 或 `sharingType = .none` 都无法阻止它选中全屏透明叠加层。
/// 监测到 `screencaptureui` / `Screenshot.app` 启动后，通知 `LayerManager` 将前景叠加层临时降至
/// `desktopWindow + 1`（普通应用窗口之后、桌面壁纸之上，保持可见与可截屏），让系统窗口选择器
/// 准确选中应用窗口，同时在桌面区域截图中仍保留气球显示；截图 UI 退出后立即恢复层级。
final class ScreenshotUIMonitor {
    static let screencaptureUIBundleID = "com.apple.screencaptureui"
    static let screenshotLauncherBundleID = "com.apple.screenshot.launcher"
    static let screencaptureProcessName = "screencapture"
    static let screencaptureUIProcessName = "screencaptureui"
    static let screenshotLauncherProcessName = "Screenshot"
    static let lingeringMaxLayer = 24
    static let uiStartupGraceSec: TimeInterval = 0.6

    static let idlePollInterval: TimeInterval = 0.05
    static let activePollInterval: TimeInterval = 0.02

    private struct WindowCandidate {
        let pid: Int
        let layer: Int
        let onscreen: Bool
        let alpha: Double
        let owner: String?
    }

    private enum CaptureRole: UInt8 {
        case other
        case cli
        case ui
        case retry1
    }

    var onChange: ((Bool) -> Void)?

    private(set) var isActive = false
    private var pollTimer: Timer?
    private var currentPollInterval: TimeInterval = 0
    private var fastPollUntil: TimeInterval = 0
    private var flagsMonitor: Any?
    private var uiSeenAt: TimeInterval?
    private let ownPID = Int(getpid())
    private var pidBundleCache: [pid_t: String?] = [:]

    private var pidBuffer = [pid_t](repeating: 0, count: 2048)
    private var nameBuffer = [CChar](repeating: 0, count: 64)
    private var seenPIDs: [pid_t: (role: CaptureRole, gen: UInt32)] = [:]
    private var scanGen: UInt32 = 0

    deinit {
        stop()
    }

    private func scheduleTimer(interval: TimeInterval, tolerance: TimeInterval) {
        guard interval != currentPollInterval else { return }
        pollTimer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer.tolerance = tolerance
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        currentPollInterval = interval
    }

    func start() {
        guard pollTimer == nil else { return }
        scheduleTimer(interval: Self.idlePollInterval, tolerance: 0.015)
        flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self else { return }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags.contains(.command) && flags.contains(.shift) {
                self.fastPollUntil = max(self.fastPollUntil, CACurrentMediaTime() + 2.0)
                self.scheduleTimer(interval: Self.activePollInterval, tolerance: 0.005)
                self.refresh()
            }
        }
        refresh()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        currentPollInterval = 0
        if let flagsMonitor {
            NSEvent.removeMonitor(flagsMonitor)
            self.flagsMonitor = nil
        }
        if isActive {
            isActive = false
            onChange?(false)
        }
    }

    private func refresh() {
        let now = CACurrentMediaTime()
        let (cliRunning, uiRunning) = scanCaptureProcesses()
        if uiRunning {
            if uiSeenAt == nil { uiSeenAt = now }
        } else {
            uiSeenAt = nil
        }
        let recentlyStarted = uiSeenAt.map { now - $0 < Self.uiStartupGraceSec } ?? false

        if !cliRunning && !uiRunning && !isActive {
            if !pidBundleCache.isEmpty {
                pidBundleCache.removeAll(keepingCapacity: true)
            }
            if now >= fastPollUntil {
                scheduleTimer(interval: Self.idlePollInterval, tolerance: 0.015)
            } else {
                scheduleTimer(interval: Self.activePollInterval, tolerance: 0.005)
            }
            return
        }

        scheduleTimer(interval: Self.activePollInterval, tolerance: 0.005)

        let active: Bool
        if cliRunning || recentlyStarted {
            active = true
        } else {
            let candidates = copyHighLayerCandidateWindows()
            active = Self.isCaptureCandidateActive(
                in: candidates,
                uiProcessRunning: uiRunning,
                bundleIDForPID: { [weak self] pid in
                    self?.cachedBundleID(for: pid)
                }
            )
        }
        guard active != isActive else { return }
        isActive = active
        onChange?(active)
    }

    private func cachedBundleID(for pid: pid_t) -> String? {
        if let cached = pidBundleCache[pid] {
            return cached
        }
        let resolved = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        pidBundleCache[pid] = resolved
        return resolved
    }

    private func copyHighLayerCandidateWindows() -> [WindowCandidate] {
        guard let cfList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) else {
            return []
        }
        let count = CFArrayGetCount(cfList)
        guard count > 0 else { return [] }

        let layerKey = Unmanaged.passUnretained(kCGWindowLayer).toOpaque()
        let onscreenKey = Unmanaged.passUnretained(kCGWindowIsOnscreen).toOpaque()
        let alphaKey = Unmanaged.passUnretained(kCGWindowAlpha).toOpaque()
        let pidKey = Unmanaged.passUnretained(kCGWindowOwnerPID).toOpaque()
        let ownerKey = Unmanaged.passUnretained(kCGWindowOwnerName).toOpaque()

        var candidates: [WindowCandidate] = []
        for index in 0..<count {
            guard let rawPtr = CFArrayGetValueAtIndex(cfList, index) else { continue }
            let dict = unsafeBitCast(rawPtr, to: CFDictionary.self)

            var layer = 0
            if let val = CFDictionaryGetValue(dict, layerKey) {
                layer = (unsafeBitCast(val, to: CFNumber.self) as NSNumber).intValue
            }
            guard layer > Self.lingeringMaxLayer else { continue }

            var onscreen = true
            if let val = CFDictionaryGetValue(dict, onscreenKey) {
                onscreen = CFBooleanGetValue(unsafeBitCast(val, to: CFBoolean.self))
            }
            guard onscreen else { continue }

            var alpha = 1.0
            if let val = CFDictionaryGetValue(dict, alphaKey) {
                alpha = (unsafeBitCast(val, to: CFNumber.self) as NSNumber).doubleValue
            }
            guard alpha > 0 else { continue }

            guard let pidVal = CFDictionaryGetValue(dict, pidKey) else { continue }
            let pid = (unsafeBitCast(pidVal, to: CFNumber.self) as NSNumber).intValue
            guard pid != ownPID else { continue }

            let owner = CFDictionaryGetValue(dict, ownerKey).map {
                unsafeBitCast($0, to: CFString.self) as String
            }
            candidates.append(WindowCandidate(pid: pid, layer: layer, onscreen: onscreen, alpha: alpha, owner: owner))
        }
        return candidates
    }

    private func classifyProcess(pid: pid_t) -> CaptureRole? {
        let len = nameBuffer.withUnsafeMutableBufferPointer { buf -> Int32 in
            let n = proc_name(pid, buf.baseAddress, UInt32(max(0, buf.count - 1)))
            if n > 0 {
                buf[min(Int(n), buf.count - 1)] = 0
            } else if !buf.isEmpty {
                buf[0] = 0
            }
            return n
        }
        guard len > 0 else { return nil }
        return nameBuffer.withUnsafeBufferPointer { buf -> CaptureRole in
            guard let cStr = buf.baseAddress else { return .other }
            let first = UInt8(bitPattern: cStr[0])
            if first == 0x73 {
                if strcmp(cStr, Self.screencaptureProcessName) == 0 {
                    return .cli
                } else if strcmp(cStr, Self.screencaptureUIProcessName) == 0 {
                    return .ui
                }
            } else if first == 0x53 {
                if strcmp(cStr, Self.screenshotLauncherProcessName) == 0 {
                    return .ui
                }
            }
            return .other
        }
    }

    func scanCaptureProcesses() -> (cliRunning: Bool, uiRunning: Bool) {
        var count = 0
        for _ in 0..<3 {
            let byteCap = Int32(pidBuffer.count * MemoryLayout<pid_t>.stride)
            let returned = pidBuffer.withUnsafeMutableBufferPointer { buf in
                Int(proc_listallpids(buf.baseAddress, byteCap))
            }
            guard returned > 0 else { return (false, false) }
            if returned >= pidBuffer.count {
                pidBuffer = [pid_t](repeating: 0, count: pidBuffer.count * 2)
                continue
            }
            count = returned
            break
        }
        guard count > 0 else { return (false, false) }

        scanGen &+= 1
        let gen = scanGen
        var cliRunning = false
        var uiRunning = false

        for i in 0..<count {
            let pid = pidBuffer[i]
            guard pid > 0 else { continue }
            let role: CaptureRole
            if let cached = seenPIDs[pid] {
                role = cached.role == .retry1 ? (classifyProcess(pid: pid) ?? .other) : cached.role
            } else {
                role = classifyProcess(pid: pid) ?? .retry1
            }
            seenPIDs[pid] = (role, gen)
            switch role {
            case .cli: cliRunning = true
            case .ui: uiRunning = true
            case .other, .retry1: break
            }
        }

        if (gen & 31) == 0 || seenPIDs.count > count + 128 {
            seenPIDs = seenPIDs.filter { $0.value.gen == gen }
        }
        return (cliRunning, uiRunning)
    }

    private static func isCaptureCandidateActive(
        in windows: [WindowCandidate],
        uiProcessRunning: Bool,
        bundleIDForPID: (pid_t) -> String?
    ) -> Bool {
        for window in windows {
            guard window.onscreen, window.alpha > 0, window.layer > lingeringMaxLayer else { continue }
            if isCaptureOwner(name: window.owner, bundleID: nil), window.owner != screencaptureProcessName {
                return true
            }
            let bundleID = bundleIDForPID(pid_t(window.pid))
            guard isCaptureOwner(name: window.owner, bundleID: bundleID) else { continue }
            if window.owner == screencaptureProcessName && !isCaptureAgent(bundleID: bundleID) {
                if uiProcessRunning { return true }
                continue
            }
            return true
        }
        return false
    }

    static func isScreenshotUIActive(
        in windows: [[String: Any]],
        uiProcessRunning: Bool,
        cliProcessRunning: Bool = false,
        uiProcessRecentlyStarted: Bool = false,
        bundleIDForPID: (pid_t) -> String? = {
            NSRunningApplication(processIdentifier: $0)?.bundleIdentifier
        }
    ) -> Bool {
        if cliProcessRunning || uiProcessRecentlyStarted {
            return true
        }
        let candidates = windows.compactMap { window -> WindowCandidate? in
            guard let pid = window[kCGWindowOwnerPID as String] as? Int else { return nil }
            return WindowCandidate(
                pid: pid,
                layer: window[kCGWindowLayer as String] as? Int ?? 0,
                onscreen: window[kCGWindowIsOnscreen as String] as? Bool ?? true,
                alpha: window[kCGWindowAlpha as String] as? Double ?? 1,
                owner: window[kCGWindowOwnerName as String] as? String
            )
        }
        return isCaptureCandidateActive(in: candidates, uiProcessRunning: uiProcessRunning, bundleIDForPID: bundleIDForPID)
    }

    static func isCaptureOwner(name: String?, bundleID: String?) -> Bool {
        if isCaptureAgent(bundleID: bundleID) { return true }
        guard let name, !name.isEmpty else { return false }
        if isCaptureProcessName(name) { return true }
        let lower = name.lowercased()
        if lower.contains("screencapture") || lower.contains("screenshot") { return true }
        if name.contains("スクリーンショット") || name.contains("屏幕快照") || name.contains("截屏") || name.contains("截圖") {
            return true
        }
        return false
    }

    static func isCaptureProcessName(_ name: String) -> Bool {
        name == screencaptureProcessName || name == screencaptureUIProcessName
    }

    static func isCaptureAgent(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return bundleID == screencaptureUIBundleID || bundleID == screenshotLauncherBundleID
    }
}
