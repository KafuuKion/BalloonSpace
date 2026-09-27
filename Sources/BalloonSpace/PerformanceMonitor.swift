import AppKit
import UserNotifications

/// 性能监视（需求4.1.4.1，架构3.2）：采样整个进程的CPU占用与渲染的GPU占用，
/// 超过100%（CPU为一个核满载、GPU为一帧的GPU时间占满该帧）即进入警报状态，
/// 持续「性能警报缓冲时间」后执行「性能警报后行为」；缓冲期内恢复则终止计时。
final class PerformanceMonitor {
    /// 累计CPU秒数。测试可注入固定读数，避免把测试进程自身的瞬时CPU占用误判为警报。
    var cpuSample: () -> Double = { PerformanceMonitor.processCPUSeconds() }
    /// 取当前GPU每帧耗时（秒）与帧间隔（秒）。由App注入。
    var gpuSample: () -> (gpuSeconds: Double, frameSeconds: Double) = { (0, 1) }
    /// 执行警报后行为。
    var performAction: (PerformanceAction) -> Void = { _ in }
    /// 原始过载状态的边沿信号，供2.x世界切换可选求解容差；独立于警报缓冲计时。
    var overloadChanged: (Bool) -> Void = { _ in }
    /// 当前设置。
    var settings: () -> AppSettings = { AppSettings() }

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

    private static let threshold = 100.0

    func start() {
        lastCPUSeconds = cpuSample()
        lastSampleTime = ProcessInfo.processInfo.systemUptime
        requestNotificationAuthorization()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in self?.sample() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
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

    /// 单次采样与判定。原来是`private`，只能由内部的`Timer`按1 Hz驱动；改成internal是为了让
    /// `PerformanceMonitorTests`能在不等真实1秒的前提下，用可控的`gpuSample`/`settings`直接
    /// 驱动一轮判定（第三十批第19条要求「选『无』时到期不执行任何动作、通知照旧」有单测覆盖）。
    /// 这一步只放宽了访问级别，判定逻辑一个字没动。
    func sample() {
        let now = ProcessInfo.processInfo.systemUptime
        let cpu = cpuSample()
        let wall = max(now - lastSampleTime, 1e-6)
        cpuPercent = (cpu - lastCPUSeconds) / wall * 100.0
        lastCPUSeconds = cpu
        lastSampleTime = now
        let g = gpuSample()
        gpuPercent = g.frameSeconds > 0 ? g.gpuSeconds / g.frameSeconds * 100.0 : 0

        let s = settings()
        let over = cpuPercent > PerformanceMonitor.threshold || gpuPercent > PerformanceMonitor.threshold
        setOverloaded(over)
        if !over {
            // 缓冲期内恢复：终止计时（需求原文）
            reset()
            return
        }
        isAlerting = true
        if alertStarted == nil {
            alertStarted = now
            if s.performanceAlertNotify && !notifiedAlert {
                notifiedAlert = true
                notify(title: "BalloonSpace 性能警报",
                       body: String(format: "CPU %.0f%%、GPU %.0f%%，超过100%%。", cpuPercent, gpuPercent))
            }
        }
        guard let started = alertStarted else { return }
        if now - started >= Double(s.performanceAlertBufferSeconds) {
            if s.performanceActionNotify && !notifiedAction {
                notifiedAction = true
                notify(title: "BalloonSpace 即将执行性能警报后行为", body: actionName(s.performanceAction))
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
        }
    }

    private func actionName(_ action: PerformanceAction) -> String {
        switch action {
        case .pause: return "暂停"
        case .slowDown: return "减速（整个场景半速运行）"
        case .suspendRender: return "中止（关闭渲染窗口，保留主进程）"
        case .quit: return "退出"
        case .none: return "无（不执行任何动作）"
        }
    }

    // MARK: - 通知

    /// 测试用的通知拦截钩子（第三十批第19条：单测要验证「无」到期时通知仍照旧按
    /// `performanceAlertNotify`／`performanceActionNotify`走）。非nil时优先于
    /// `UNUserNotificationCenter`／`NSLog`；生产环境不设置，行为不变。
    var notifyOverride: ((_ title: String, _ body: String) -> Void)?

    private func requestNotificationAuthorization() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
    }

    private func notify(title: String, body: String) {
        if let notifyOverride {
            notifyOverride(title, body)
            return
        }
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
