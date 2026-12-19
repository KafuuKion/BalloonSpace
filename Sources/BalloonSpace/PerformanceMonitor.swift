import AppKit
import UserNotifications

/// Cumulative physics-cadence counters of the product runtime, for the performance alert's frame-rate rule.
/// `fires`: physics timer events (a coalesced event counts each period it covers); `steps`: accepted world steps.
/// `scheduledSeconds`: fires x the scheduled interval, i.e. the time the scene was meant to run.
struct PhysicsCadenceReading: Equatable {
    var fires = 0
    var steps = 0
    var scheduledSeconds = 0.0
}

/// Written on the World queue per timer event, read once a second on the main thread (no queue sync, so a slow
/// step never stalls the main thread).
final class PhysicsCadenceCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = PhysicsCadenceReading()
    func add(fires: Int, scheduledInterval: Double) {
        lock.lock(); value.fires += fires; value.scheduledSeconds += Double(fires) * scheduledInterval; lock.unlock()
    }
    func addStep() { lock.lock(); value.steps += 1; lock.unlock() }
    func read() -> PhysicsCadenceReading { lock.lock(); defer { lock.unlock() }; return value }
}

/// 性能监视（需求4.1.4.1，架构3.2）：判定过载即进入警报状态，持续「性能警报缓冲时间」后执行
/// 「性能警报后行为」；缓冲期内恢复则终止计时。
///
/// 过载判据（用户 2026-12-06：「近5秒内平均帧率低于30fps就可以算overload」）：产品运行时
/// （`cadenceSample`已注入）按物理帧率判——近 5 s 内场景在跑（计划运行时间不少于 80 %），
/// 平均帧率低于 30 fps，且比自己的计划节奏少了一成以上（入睡 5 Hz、节能降频、已减速等有意的
/// 低节奏不算过载）。GPU 一帧耗时超过帧间隔（GPU 100 %）照旧算过载。旧运行时没有帧计数，
/// 仍按需求 v1 的「进程 CPU 超过 100 %（一个核）」。进程 CPU 百分比照旧采样，供状态显示。
final class PerformanceMonitor {
    /// 累计CPU秒数。测试可注入固定读数，避免把测试进程自身的瞬时CPU占用误判为警报。
    var cpuSample: () -> Double = { PerformanceMonitor.processCPUSeconds() }
    /// 当前GPU每帧耗时（秒）与帧间隔（秒）。没有新样本时返回nil。
    var gpuSample: () -> (gpuSeconds: Double, frameSeconds: Double)? = { (0, 1) }
    /// 执行警报后行为。
    var performAction: (PerformanceAction) -> Void = { _ in }
    /// 原始过载状态的边沿信号，供2.x世界切换可选求解容差；独立于警报缓冲计时。
    var overloadChanged: (Bool) -> Void = { _ in }
    /// 当前设置。
    var settings: () -> AppSettings = { AppSettings() }
    /// Product runtime cadence counters (nil: the legacy runtime, judged by the CPU rule). The inner nil means no
    /// runtime right now: no judgement, and the window starts afresh.
    var cadenceSample: (() -> PhysicsCadenceReading?)?
    /// Called after every sample (the App updates its metrics line).
    var sampled: () -> Void = {}
    /// Whether the App is currently running in performance-alert slow-down (`slowDownFactor > 1`).
    var isSlowedDown: () -> Bool = { false }
    /// Steps slow-down back down by one octave when sustained healthy cadence is observed.
    var recoverSlowDown: () -> Void = {}
    /// Monotonic seconds; tests inject a clock.
    var clock: () -> Double = { ProcessInfo.processInfo.systemUptime }

    static let frameRateWindow = 5.0
    static let minimumFrameRate = 30.0
    /// Overload only when the steps also fall short of the scheduled fires by more than this share.
    static let scheduleShortfall = 0.1
    /// The scene must have been scheduled to run for at least this share of the window.
    static let minimumScheduledShare = 0.8
    /// Continuous healthy seconds required before stepping slow-down back up.
    static let slowdownRecoverySeconds: Double = 10.0
    /// The average world-step rate over the last window (nil until a full window of a running scene).
    private(set) var averageFrameRate: Double?
    private var cadenceHistory: [(time: Double, reading: PhysicsCadenceReading)] = []
    private var cadenceWindowIsKeepingUp = false

    /// 最近一次采样的占用百分比（状态栏显示用）。
    private(set) var cpuPercent: Double = 0
    private(set) var gpuPercent: Double = 0
    /// 是否处在警报状态。
    private(set) var isAlerting = false
    private(set) var isOverloaded = false

    private var timer: Timer?
    private var lastCPUSeconds: Double = 0
    private var lastSampleTime: Double = 0
    private var alertStarted: Double?
    private var notifiedAlert = false
    private var notifiedAction = false
    private var healthySince: Double? = nil

    private static let threshold = 100.0
    // Explicit opt-out for an isolated on-screen run that still exercises the monitor.
    private static let systemNotificationsEnabled = !CommandLine.arguments.contains("--skip-performance-notifications")

    func start() {
        lastCPUSeconds = cpuSample()
        lastSampleTime = clock()
        requestNotificationAuthorization()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.sample() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        cadenceHistory.removeAll()
        averageFrameRate = nil
        cadenceWindowIsKeepingUp = false
        healthySince = nil
        setOverloaded(false)
    }

    private func setOverloaded(_ value: Bool) {
        guard isOverloaded != value else { return }
        isOverloaded = value
        overloadChanged(value)
    }

    /// 警报后行为执行过之后复位，让下一次警报能重新计时（「减速」可多次触发）。
    func reset() {
        alertStarted = nil
        isAlerting = false
        notifiedAlert = false
        notifiedAction = false
    }

    func resetRecovery() {
        healthySince = nil
    }

    /// 单次采样与判定。原来是`private`，只能由内部的`Timer`按1 Hz驱动；改成internal是为了让
    /// `PerformanceMonitorTests`能在不等真实1秒的前提下，用可控的`gpuSample`/`settings`直接
    /// 驱动一轮判定（第三十批第19条要求「选『无』时到期不执行任何动作、通知照旧」有单测覆盖）。
    /// 这一步只放宽了访问级别，判定逻辑一个字没动。
    func sample() {
        defer { sampled() }
        let now = clock()
        let cpu = cpuSample()
        let wall = max(now - lastSampleTime, 1e-6)
        cpuPercent = (cpu - lastCPUSeconds) / wall * 100.0
        lastCPUSeconds = cpu
        lastSampleTime = now
        let gpuReading = gpuSample().flatMap { sample in
            sample.frameSeconds > 0 ? sample.gpuSeconds / sample.frameSeconds * 100.0 : nil
        }
        gpuPercent = gpuReading ?? 0

        let s = settings()
        let gpuOver = gpuPercent > PerformanceMonitor.threshold
        let rateOver: Bool
        if let cadenceSample {
            rateOver = frameRateOverloaded(now: now, reading: cadenceSample())
        } else {
            rateOver = cpuPercent > PerformanceMonitor.threshold
        }
        let over = rateOver || gpuOver
        setOverloaded(over)
        if !over {
            // 缓冲期内恢复：终止计时（需求原文）
            reset()
            if isSlowedDown() {
                let healthy = gpuReading.map { $0 < 70.0 } == true
                    && (cadenceSample == nil || (!rateOver && averageFrameRate != nil && cadenceWindowIsKeepingUp))
                if healthy {
                    if healthySince == nil { healthySince = now }
                    if let since = healthySince, now - since >= Self.slowdownRecoverySeconds {
                        healthySince = nil
                        cadenceHistory.removeAll()
                        cadenceWindowIsKeepingUp = false
                        recoverSlowDown()
                    }
                } else {
                    healthySince = nil
                }
            } else {
                healthySince = nil
            }
            return
        }
        healthySince = nil
        isAlerting = true
        if alertStarted == nil {
            alertStarted = now
            if s.performanceAlertNotify && !notifiedAlert {
                notifiedAlert = true
                notify(title: L("BalloonSpace 性能警报"), body: alertBody(rateOver: rateOver, gpuOver: gpuOver))
            }
        }
        guard let started = alertStarted else { return }
        if now - started >= Double(s.performanceAlertBufferSeconds) {
            if s.performanceActionNotify && !notifiedAction {
                notifiedAction = true
                notify(title: L("BalloonSpace 即将执行性能警报后行为"), body: actionName(s.performanceAction))
            }
            // 「无」（第三十批第19条）：警报本身的通知在上面`alertStarted == nil`那一段已经按
            // `performanceAlertNotify`发过，不受这里影响；这一句只是不再把动作转发给
            // `performAction`（也就是`AppDelegate.applyPerformanceAction`），到期什么都不做。
            if s.performanceAction == .none {
                reset()
                return
            }
            performAction(s.performanceAction)
            reset()
            // The action changes the cadence (slow-down halves it): judge the new cadence afresh, not by the
            // window that led to it, or a zero buffer would act again every second.
            cadenceHistory.removeAll()
        }
    }

    /// The frame-rate rule over the last `frameRateWindow` seconds of samples.
    func frameRateOverloaded(now: Double, reading: PhysicsCadenceReading?) -> Bool {
        guard let reading else {
            cadenceHistory.removeAll()
            averageFrameRate = nil
            cadenceWindowIsKeepingUp = false
            return false
        }
        if let last = cadenceHistory.last?.reading,
           reading.fires < last.fires || reading.steps < last.steps || reading.scheduledSeconds < last.scheduledSeconds {
            cadenceHistory.removeAll()   // a new runtime restarted its counters
        }
        cadenceHistory.append((now, reading))
        // Keep the newest sample at least a window old (1 Hz timer jitter: half a second of slack).
        let oldest = now - (Self.frameRateWindow - 0.5)
        while cadenceHistory.count > 1 && cadenceHistory[1].time <= oldest { cadenceHistory.removeFirst() }
        guard let first = cadenceHistory.first, first.time <= oldest, now > first.time else {
            averageFrameRate = nil
            cadenceWindowIsKeepingUp = false
            return false
        }
        let span = now - first.time
        let fires = reading.fires - first.reading.fires, steps = reading.steps - first.reading.steps
        let scheduled = reading.scheduledSeconds - first.reading.scheduledSeconds
        // Paused, frozen or suspended for part of the window: no rate to judge.
        guard scheduled >= Self.minimumScheduledShare * span, fires > 0 else {
            averageFrameRate = nil
            cadenceWindowIsKeepingUp = false
            return false
        }
        let rate = Double(steps) / span
        averageFrameRate = rate
        let keepingUp = Double(steps) >= (1 - Self.scheduleShortfall) * Double(fires)
        cadenceWindowIsKeepingUp = keepingUp
        return rate < Self.minimumFrameRate && !keepingUp
    }

    private func alertBody(rateOver: Bool, gpuOver: Bool) -> String {
        var parts: [String] = []
        if rateOver {
            if cadenceSample != nil, let rate = averageFrameRate {
                parts.append(String(format: L("近5秒平均帧率%.0f fps，低于30 fps"), rate))
            } else {
                parts.append(String(format: L("CPU %.0f%%，超过100%%"), cpuPercent))
            }
        }
        if gpuOver { parts.append(String(format: L("GPU %.0f%%，超过100%%"), gpuPercent)) }
        return parts.joined(separator: L("；")) + L("。")
    }

    private func actionName(_ action: PerformanceAction) -> String {
        switch action {
        case .pause: return L("暂停")
        case .slowDown: return L("减速（整个场景半速运行；在菜单「系统操作 → 重启渲染」恢复）")
        case .suspendRender: return L("中止（隐藏气球并停止演算，保留主进程；在菜单「系统操作 → 重启渲染」恢复）")
        case .quit: return L("退出")
        case .none: return L("无（不执行任何动作）")
        }
    }

    // MARK: - 通知

    /// 测试用的通知拦截钩子（第三十批第19条：单测要验证「无」到期时通知仍照旧按
    /// `performanceAlertNotify`／`performanceActionNotify`走）。非nil时优先于
    /// `UNUserNotificationCenter`／`NSLog`；生产环境不设置，行为不变。
    var notifyOverride: ((_ title: String, _ body: String) -> Void)?

    private func requestNotificationAuthorization() {
        guard Self.systemNotificationsEnabled, Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
    }

    private func notify(title: String, body: String) {
        if let notifyOverride {
            notifyOverride(title, body)
            return
        }
        guard Self.systemNotificationsEnabled else { return }
        // 未打包运行（无bundle id）时`UNUserNotificationCenter`会抛异常，退回日志
        guard Bundle.main.bundleIdentifier != nil else {
            NSLog("BalloonSpace: %@ %@", title, body)
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - 采样

    /// 整个进程累计CPU秒（user + system）。
    static func processCPUSeconds() -> Double {
        var info = task_thread_times_info()
        var count = mach_msg_type_number_t(MemoryLayout<task_thread_times_info>.size / MemoryLayout<natural_t>.size)
        let live = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_THREAD_TIMES_INFO), $0, &count)
            }
        }
        var basic = task_basic_info()
        var basicCount = mach_msg_type_number_t(MemoryLayout<task_basic_info>.size / MemoryLayout<natural_t>.size)
        let terminated = withUnsafeMutablePointer(to: &basic) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(basicCount)) {
                task_info(mach_task_self_, task_flavor_t(TASK_BASIC_INFO), $0, &basicCount)
            }
        }
        var total = 0.0
        if live == KERN_SUCCESS {
            total += Double(info.user_time.seconds) + Double(info.user_time.microseconds) / 1e6
            total += Double(info.system_time.seconds) + Double(info.system_time.microseconds) / 1e6
        }
        if terminated == KERN_SUCCESS {
            total += Double(basic.user_time.seconds) + Double(basic.user_time.microseconds) / 1e6
            total += Double(basic.system_time.seconds) + Double(basic.system_time.microseconds) / 1e6
        }
        return total
    }
}
