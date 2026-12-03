import AppKit
import BalloonCore
import ScreenCaptureKit

/// 「窗口参与光照计算」（需求4.2.3.3的可选高级功能）：低分辨率捕捉屏幕，算出各窗口矩形的平均颜色，
/// 把窗口当作面光源交给渲染器。
///
/// 用ScreenCaptureKit（macOS 14起的正式接口；`CGWindowListCreateImage`已废弃且无权限时静默返回空图）。
/// 没有屏幕录制权限时`SCShareableContent`会抛错，这里只记一次日志并让功能静默失效，不影响其余部分。
///
/// **CPU卡死那条（需求方1.0.0实机第11条）的四条防护都在这个类里**，改法与理由逐条写在字段上：
///
/// 1. **真背压**：原来的`sampling`是一个跨线程无同步的`Bool`，而且`lastSample`是在**派发那一刻**
///    打的戳。两件事叠起来的后果是：真实周期变成`max(interval, 往返耗时)`，而不是`interval`；
///    并且两个线程同时读到`sampling == false`时会有两张图同时在飞。现在所有调度状态都在`lock`里，
///    时间戳改在**完成时**打，于是「同一时刻最多一张在飞」是结构上的保证，不是靠运气。
/// 2. **间隔与档位**：`interval`的语义也随之从「周期」变成「上一轮做完之后至少歇这么久」，
///    真实周期 = 往返 + interval，占空比上限 = 往返 / (往返 + interval)，与往返耗时的抖动无关。
///    默认0.6 s；`reduced`档乘2；`idle`及以上直接不采（`frozen`时渲染线程本来就停了，这里是双保险）。
/// 3. **指数退避**：连续失败按`interval × 2^streak`退避，上限`maxBackoff`（30 s）；
///    缺屏幕录制权限直接退到上限，并且只记一次诊断日志。
/// 4. **分析不在主线程**：窗口矩形的点坐标换算留在调用方线程（那里本来就持有`DisplayManager`），
///    抓屏与逐像素求平均整段在`Task.detached`里，主线程只付一次`map`的钱。
final class WindowLightSampler {

    // MARK: 抓屏这一步的接缝

    /// 一轮抓屏的产物。把ScreenCaptureKit的类型挡在这个结构体外面，测试替身才能在
    /// **不碰屏幕录制权限、不开任何窗口**的前提下，把调度（背压、退避、档位）整条跑完。
    struct CapturedFrame {
        var image: CGImage
        /// 显示器在AppKit全局点坐标里的矩形（主屏左下原点、y向上）。
        /// 与窗口矩形来自同一次调用方快照，不使用ScreenCaptureKit的frame作跨域相减。
        var displayFrame: CGRect
        /// 显示器的**点**宽高（不是捕捉图像的像素宽高，后者从`image`自己读）。
        var displayPointSize: CGSize
    }

    /// 可替换的抓屏实现；`nil`表示走真正的ScreenCaptureKit。
    /// 换掉它就能拿一个假的「往返耗时」驱动整套调度，这是本轮所有调度数字的来源。
    var captureProvider: ((CGDirectDisplayID) async throws -> CapturedFrame?)?

    /// 诊断输出的接缝（默认`NSLog`）。测试用它数「权限缺失只记了一次」。
    var onDiagnostic: ((String) -> Void)?

    // MARK: 调度参数

    /// **上一轮做完之后至少歇多久**（秒），不是周期。0.2 → 0.6：
    /// 窗口配色变化慢，需求3.4的调研结论建议5到15 Hz采色；但那条结论算的是「采色」本身的成本，
    /// 没算`SCShareableContent` + 整桌面重合成的代价（前一位实测单轮均值113 ms、p90 119、最大403 ms，
    /// 代价落在WindowServer）。按「往返 + 间隔」算，0.6 s的间隔把占空比从约56%压到约16%。
    var interval: TimeInterval = 0.6
    /// 捕捉的宽度（像素）：只要平均颜色，96像素宽足够。
    /// **注意这一项不是省电的抓手**：前一位实测缩小捕捉宽度不变快，代价在按`excludingWindows`
    /// 重合成整个桌面，与输出分辨率基本无关。留着只是为了让回读与求平均便宜。
    var captureWidth = 96
    /// 一轮最多取多少个窗口的颜色（按面积从大到小）。窗口越多，逐像素求平均的那一段越长；
    /// 大窗口才真的决定一片区域的光色，小窗口给出的光源半径也小、贡献可以忽略。
    var maxSampledWindows = 8
    /// 退避上限（秒）。
    var maxBackoff: TimeInterval = 30
    /// `SCShareableContent`的缓存有效期（秒）。前一位实测这一步单独就要41 ms，而它给出的两样东西
    /// （目标显示器、本应用自己的窗口列表）在几秒的尺度上都不变。失败时立刻作废，避免把一份
    /// 过期的「自己的窗口」列表一直用下去——那会让覆盖层被采进去、气球自己给自己打光。
    var contentTTL: TimeInterval = 2.0

    /// 「窗口参与光照计算即使浅色窗口也不明显」（第三十批第13条，`AppSettings.windowLightingMultiplier`
    /// 注入）的量级修法：放大`lights(for:intensity:)`返回的`intensity`，不动采样得到的颜色本身。
    ///
    /// **现状为什么不明显**（`data/investigations/window-lighting-visibility/README.md`有完整数字）：
    /// 采样本身没问题（`averageColors`就是逐像素求平均，浅色窗口确实会得到接近(0.9,0.9,0.9)这样的
    /// 浅色，不存在「被压回中性」的归一化）；真正的瓶颈在`BalloonRenderer`片元着色器那一行
    /// `base = ... + in.lightAdd`：`lightAdd`是**加性**且被最终`min(rgb,1)`钳住，而窗口光只是
    /// `centerAndLights.w`（`lightingGain × diffuseGainAtFullSlider`，默认0.5×0.36=0.18）与
    /// 固定`intensity=0.8`（`LayerManager`里的调用参数，本轨不改这个文件）相乘后的一个加项——
    /// 浅色窗口的光本来就接近白，一层弱的加性白光只会把气球轻微「冲淡」，人眼对这种整体性的
    /// 微弱去饱和很不敏感（对比之下彩色/深色窗口因为改变的是色相而不只是亮度，更容易被看出来，
    /// 但需求方也觉得不够）。`lightingGain`与`maxLightsPerBalloon`是气球互相打光共用的总闸，
    /// 调它们连带会改变气球间打光的观感，不是需求方要的「只加窗口光的份量」，所以量级旋钮
    /// 单独开在这里、只放大窗口光自己的`intensity`。
    var colorMultiplier: Double = 5.0

    /// 当前节能档位（§1.1）。`idle`及以上不采样。
    /// 由`LayerManager`在主线程转发（见README里的hunk），而调度判断可能在后台线程上读，
    /// 所以这一项走锁——「跨线程无同步的标志位」正是这次要修掉的那一类东西，不能再犯一次。
    var powerLevel: PowerLevel {
        get { lock.lock(); defer { lock.unlock() }; return powerLevelStorage }
        set { lock.lock(); powerLevelStorage = newValue; lock.unlock() }
    }

    // MARK: 统计（harness与测试读，零成本）

    struct Stats: Equatable {
        /// 发起过多少轮。
        var started = 0
        /// 成功多少轮。
        var succeeded = 0
        /// 失败多少轮。
        var failed = 0
        /// 因为「上一轮还在飞」而被挡下来的次数（真背压生效的直接证据）。
        var blockedInFlight = 0
        /// 因为节能档位被挡下来的次数。
        var blockedByPowerLevel = 0
        /// 最近一轮的往返耗时（秒）。
        var lastRoundSeconds = 0.0
        /// 所有已完成轮次的往返耗时之和（秒），用来算占空比。
        var totalRoundSeconds = 0.0
        /// 当前连续失败次数。
        var failureStreak = 0
        /// 当前生效的退避（秒）；0表示没有在退避。
        var currentBackoff = 0.0
        /// 同一时刻在飞的最大张数。**这一项永远应当是1**，它就是背压的验收判据。
        var maxConcurrent = 0
        /// 请求失效后才完成的捕获；已回收背压槽，但未发布颜色或改写新请求退避。
        var discardedStaleCompletions = 0
    }

    // MARK: 内部状态（一律在`lock`里读写）

    private let lock = NSLock()
    private var powerLevelStorage: PowerLevel = .full
    private var colorTable: [Int: SIMD3<Float>] = [:]
    private var inFlight = 0
    private struct SamplingTarget: Equatable {
        var displayID: CGDirectDisplayID
        var frame: CGRect // AppKit global points, same snapshot as the window rectangles
    }
    private var samplingTarget: SamplingTarget?
    private var samplingEpoch = UUID()
    /// 下一次**允许发起**的时刻（`systemUptime`）。完成时才写。
    private var nextAllowed: TimeInterval = 0
    private var failureStreak = 0
    private var loggedPermissionFailure = false
    private var statsStorage = Stats()
    private var cachedContent: (content: SCShareableContent, stamp: TimeInterval)?

    /// 最近一次采样结果：窗口ID到平均颜色。
    var colors: [Int: SIMD3<Float>] {
        lock.lock(); defer { lock.unlock() }
        return colorTable
    }

    var stats: Stats {
        lock.lock(); defer { lock.unlock() }
        return statsStorage
    }

    /// 下一次允许发起的时刻（测试读退避用）。
    var nextAllowedTime: TimeInterval {
        lock.lock(); defer { lock.unlock() }
        return nextAllowed
    }

    /// 换屏/移屏/销毁表面/关闭功能均撤销旧请求。不能取消SCK的异步完成，
    /// 所以仍保留inFlight背压槽，直到旧请求真正结束才回收。
    func invalidateSamplingTarget() {
        lock.lock(); defer { lock.unlock() }
        replaceSamplingTargetLocked(nil)
    }

    /// 调用方必须已持有lock；重复同一目标不重置采样间隔。
    private func replaceSamplingTargetLocked(_ target: SamplingTarget?) {
        guard target != samplingTarget else { return }
        samplingTarget = target
        samplingEpoch = UUID()
        colorTable.removeAll()
        cachedContent = nil
        nextAllowed = 0
        failureStreak = 0
        statsStorage.failureStreak = 0
        statsStorage.currentBackoff = 0
    }

    // MARK: 调度

    /// 这一档要求的「做完之后歇多久」。`idle`及以上返回`nil`表示根本不采。
    static func gap(forLevel level: PowerLevel, interval: TimeInterval) -> TimeInterval? {
        switch level {
        case .full: return interval
        // `reduced`是「降速率」那一档：渲染fps与窗口捕获Hz都已经减半量级，采色跟着走。
        case .reduced: return interval * 2
        // `idle`/`frozen`/`frozenHidden`/`released`：世界要么不动要么根本不在跑，
        // 这时候还去重合成整个桌面是纯粹的浪费（也正是需求方看到的「CPU 90%到100%」的那种浪费）。
        case .idle, .frozen, .frozenHidden, .released: return nil
        }
    }

    /// 第`streak`次连续失败之后该退避多久（纯函数，测试直接验）。
    /// `streak`从1起算：0.6 → 1.2 → 2.4 → 4.8 → 9.6 → 19.2 → 30（封顶）。
    static func backoff(streak: Int, interval: TimeInterval, maximum: TimeInterval) -> TimeInterval {
        guard streak > 0 else { return 0 }
        // `pow`会在streak很大时溢出成`inf`，`min`能正确处理`inf`，但先夹一下更省事
        let exponent = Double(min(streak, 40))
        return Swift.min(maximum, interval * pow(2.0, exponent))
    }

    /// 由渲染循环调用；到点才真正抓屏，其余时候直接返回上次结果。
    ///
    /// `toPoints`在**调用方线程上同步用完**（那里本来就持有`DisplayManager`），
    /// 换算结果与`displayFrame`（同域AppKit全局点坐标）随`Task`带走，因此这个闭包
    /// 不需要是`@escaping`、也不会被跨线程调用。
    func sampleIfNeeded(displayID: CGDirectDisplayID, displayFrame: CGRect, windows: [WindowObstacle],
                        toPoints: (BoardRect) -> NSRect,
                        onColorsChanged: (@MainActor @Sendable () -> Void)? = nil) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        replaceSamplingTargetLocked(SamplingTarget(displayID: displayID, frame: displayFrame))
        let epoch = samplingEpoch
        // 这里必须读`powerLevelStorage`而不是`powerLevel`：后者自己要拿同一把锁，
        // 而`NSLock`不可重入，写成`powerLevel`就是一个必然的死锁。
        guard let gap = WindowLightSampler.gap(forLevel: powerLevelStorage, interval: interval) else {
            statsStorage.blockedByPowerLevel += 1
            lock.unlock()
            return
        }
        guard inFlight == 0 else {
            statsStorage.blockedInFlight += 1
            lock.unlock()
            return
        }
        guard now >= nextAllowed else { lock.unlock(); return }
        inFlight += 1
        statsStorage.started += 1
        statsStorage.maxConcurrent = Swift.max(statsStorage.maxConcurrent, inFlight)
        let cap = maxSampledWindows
        lock.unlock()

        // 只留面积最大的几个：大窗口才真的决定一片区域的光色。
        // 这一步与下面的`toPoints`都在调用方线程上做完，异步段只剩抓屏与逐像素求平均。
        let picked = windows.sorted { $0.frame.width * $0.frame.height > $1.frame.width * $1.frame.height }
                            .prefix(cap)
        let rects: [(id: Int, rect: NSRect)] = picked.map { ($0.id, toPoints($0.frame)) }

        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            let started = ProcessInfo.processInfo.systemUptime
            do {
                if let frame = try await self.captureFrame(displayID: displayID, displayFrame: displayFrame, epoch: epoch) {
                    let next = WindowLightSampler.averageColors(frame: frame, rects: rects)
                    self.finish(startedAt: started, colors: next, gap: gap, epoch: epoch,
                                onColorsChanged: onColorsChanged)
                } else {
                    // 挑不出显示器：不算失败（显示器刚被拔掉这类情形），但也不要清空已有颜色
                    self.finish(startedAt: started, colors: nil, gap: gap, epoch: epoch)
                }
            } catch {
                self.invalidateContentCache(epoch: epoch)
                self.reportFailure(error, startedAt: started, gap: gap, epoch: epoch)
            }
        }
    }

    /// 完成时打戳：这是「真背压」的核心一行——`nextAllowed`记的是**做完之后**再歇`gap`，
    /// 所以真实周期恒等于「往返 + gap」，无论往返抖到403 ms还是回落到80 ms。
    private func finish(startedAt: TimeInterval, colors: [Int: SIMD3<Float>]?, gap: TimeInterval, epoch: UUID,
                        onColorsChanged: (@MainActor @Sendable () -> Void)? = nil) {
        let done = ProcessInfo.processInfo.systemUptime
        lock.lock()
        inFlight -= 1
        statsStorage.lastRoundSeconds = done - startedAt
        statsStorage.totalRoundSeconds += done - startedAt
        statsStorage.succeeded += 1
        guard epoch == samplingEpoch, samplingTarget != nil else {
            statsStorage.discardedStaleCompletions += 1
            lock.unlock()
            return
        }
        failureStreak = 0
        statsStorage.failureStreak = 0
        statsStorage.currentBackoff = 0
        let changed = colors.map { $0 != colorTable } ?? false
        if let colors { colorTable = colors }
        nextAllowed = done + gap
        lock.unlock()
        if changed, let onColorsChanged { Task { @MainActor in onColorsChanged() } }
    }

    private func reportFailure(_ error: Error, startedAt: TimeInterval, gap: TimeInterval, epoch: UUID) {
        let done = ProcessInfo.processInfo.systemUptime
        let permission = WindowLightSampler.isPermissionDenied(error)
        var message: String?
        lock.lock()
        inFlight -= 1
        statsStorage.lastRoundSeconds = done - startedAt
        statsStorage.totalRoundSeconds += done - startedAt
        statsStorage.failed += 1
        guard epoch == samplingEpoch, samplingTarget != nil else {
            statsStorage.discardedStaleCompletions += 1
            lock.unlock()
            return
        }
        failureStreak += 1
        statsStorage.failureStreak = failureStreak
        // 缺权限不是「偶发失败」，重试多少次都不会自己好：直接退到上限，等用户去系统设置里打开。
        let delay = permission ? maxBackoff
                               : WindowLightSampler.backoff(streak: failureStreak, interval: gap, maximum: maxBackoff)
        statsStorage.currentBackoff = delay
        nextAllowed = done + delay
        if !loggedPermissionFailure {
            loggedPermissionFailure = true
            message = permission
                ? "窗口光照采样失败：没有屏幕录制权限，功能静默关闭（系统设置 - 隐私与安全性 - 屏幕录制）"
                : "窗口光照采样失败：\(String(describing: error))"
        }
        lock.unlock()
        if let message {
            if let onDiagnostic { onDiagnostic(message) } else { NSLog("BalloonSpace: %@", message) }
        }
    }

    /// 屏幕录制权限被拒。`SCStreamError.Code.userDeclined`（-3801）是ScreenCaptureKit在
    /// 没有TCC授权时抛的那一个。
    static func isPermissionDenied(_ error: Error) -> Bool {
        (error as NSError).code == SCStreamError.Code.userDeclined.rawValue
    }

    private func invalidateContentCache(epoch: UUID) {
        lock.lock()
        if epoch == samplingEpoch { cachedContent = nil }
        lock.unlock()
    }

    // MARK: 真正的抓屏

    private func captureFrame(displayID: CGDirectDisplayID, displayFrame: CGRect, epoch: UUID) async throws -> CapturedFrame? {
        if let captureProvider { return try await captureProvider(displayID) }
        let content = try await shareableContent(epoch: epoch)
        // 窗口和显示器几何属于请求的同一块屏。该屏已离线时不能偷偷改抓另一块屏。
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            return nil
        }
        // 模式切换中的尺寸若已不同，不把新图像尺寸和旧窗口快照混合。
        // 等调用方下一次屏幕重配快照；这不是WindowServer的原子快照保证。
        guard CGFloat(display.width) == displayFrame.width,
              CGFloat(display.height) == displayFrame.height else { return nil }
        // 排除自己的覆盖窗口，否则采到的是气球自己的颜色
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let excluded = content.windows.filter { $0.owningApplication?.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingWindows: excluded)
        let config = SCStreamConfiguration()
        let scale = Double(captureWidth) / Double(display.width)
        config.width = captureWidth
        config.height = Swift.max(Int(Double(display.height) * scale), 1)
        config.showsCursor = false
        config.capturesAudio = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        return CapturedFrame(image: image,
                             displayFrame: displayFrame,
                             displayPointSize: CGSize(width: CGFloat(display.width), height: CGFloat(display.height)))
    }

    /// `SCShareableContent`带TTL的缓存：前一位实测这一步单独41 ms，而它给出的两样东西
    /// （目标显示器、本应用自己的窗口）在几秒尺度上都不变。
    private func shareableContent(epoch: UUID) async throws -> SCShareableContent {
        // 取／存分成两个**同步**方法：`NSLock`在`async`函数体里直接用会被判为
        // 「unavailable from asynchronous contexts」（Swift 6里是错误），因为挂起点会换线程。
        if let cached = cachedShareableContent() { return cached }
        let fresh = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        storeShareableContent(fresh, epoch: epoch)
        return fresh
    }

    private func cachedShareableContent() -> SCShareableContent? {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock(); defer { lock.unlock() }
        guard let cached = cachedContent, now - cached.stamp < contentTTL else { return nil }
        return cached.content
    }

    private func storeShareableContent(_ content: SCShareableContent, epoch: UUID) {
        lock.lock()
        // 被撤销的旧抓屏也不能重新填入新目标的共享内容缓存。
        if epoch == samplingEpoch, samplingTarget != nil {
            cachedContent = (content, ProcessInfo.processInfo.systemUptime)
        }
        lock.unlock()
    }

    // MARK: 分析（纯函数，整段在后台线程上跑）

    static func averageColors(frame: CapturedFrame, rects: [(id: Int, rect: NSRect)]) -> [Int: SIMD3<Float>] {
        let image = frame.image
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return [:] }
        let width = image.width, height = image.height
        let stride = image.bytesPerRow
        let components = image.bitsPerPixel / 8
        guard components >= 3, width > 0, height > 0 else { return [:] }
        guard frame.displayPointSize.width > 0, frame.displayPointSize.height > 0 else { return [:] }
        var next: [Int: SIMD3<Float>] = [:]
        for entry in rects {
            let rect = entry.rect
            // AppKit全局坐标（左下原点）换成显示器内的左上原点坐标
            let localX = rect.minX - frame.displayFrame.minX
            let localTop = frame.displayFrame.maxY - rect.maxY
            let sx = Double(width) / Double(frame.displayPointSize.width)
            let sy = Double(height) / Double(frame.displayPointSize.height)
            let x0 = Swift.max(Int(Double(localX) * sx), 0), x1 = Swift.min(Int(Double(localX + rect.width) * sx), width)
            let y0 = Swift.max(Int(Double(localTop) * sy), 0), y1 = Swift.min(Int(Double(localTop + rect.height) * sy), height)
            guard x1 > x0, y1 > y0 else { continue }
            var r = 0.0, g = 0.0, b = 0.0, n = 0.0
            var y = y0
            while y < y1 {
                var x = x0
                let row = y * stride
                while x < x1 {
                    let i = row + x * components
                    // BGRA
                    b += Double(bytes[i]); g += Double(bytes[i + 1]); r += Double(bytes[i + 2])
                    n += 1
                    x += 1
                }
                y += 1
            }
            guard n > 0 else { continue }
            next[entry.id] = SIMD3(Float(r / n / 255.0), Float(g / n / 255.0), Float(b / n / 255.0))
        }
        return next
    }

    /// 窗口作为光源交给渲染器：位置取窗口中心，半径取短边的一半，强度按面积略微衰减（大窗口不至于压过气球）。
    /// `intensity`是调用方（`LayerManager`）给的基础强度；`colorMultiplier`是第13条加的用户旋钮，
    /// 乘在基础强度上，两者不是一回事——前者是这份代码原有的「按窗口面积给强度」的口径，
    /// 后者是需求方要的「效果不够就调大一点」。
    func lights(for windows: [WindowObstacle], intensity: Double, sampledColors: [Int: SIMD3<Float>]? = nil)
        -> [(position: Vector2, radius: Double, intensity: Double, color: SIMD3<Float>)] {
        let table = sampledColors ?? colors
        guard !table.isEmpty else { return [] }
        let scaled = intensity * colorMultiplier
        return windows.compactMap { w in
            guard let color = table[w.id] else { return nil }
            let radius = Swift.min(w.frame.width, w.frame.height) * 0.5
            guard radius > 0 else { return nil }
            return (w.frame.center, radius, scaled, color)
        }
    }
}

/// 「窗口光照」（需求4.2.3.3的另一项可选高级功能）：气球的颜色透射到窗口边缘。
///
/// 调研结论：可实现，且不需要额外的窗口。应用本来就有三张点击穿透的覆盖表面，
/// 前方表面在窗口之上，把辉光画在那里即可；窗口矩形由`WindowTracker`已经提供，不需要再次抓屏。
enum WindowEdgeLighting {

    private struct VisibleEdge {
        let a: Vector2
        let b: Vector2
        let depthLimit: Double
    }

    private static func edgeSegments(for window: WindowObstacle, coveredBy frontWindows: ArraySlice<WindowObstacle>) -> [VisibleEdge] {
        let frame = window.frame
        let candidates: [(a: Vector2, b: Vector2, depthLimit: Double, vertical: Bool, inward: Vector2)] = [
            // `rot90CCW(b - a)`始终指向本窗口内部。
            (Vector2(x: frame.minX, y: frame.maxY), Vector2(x: frame.minX, y: frame.minY), frame.width, true, Vector2(x: 1, y: 0)),
            (Vector2(x: frame.maxX, y: frame.minY), Vector2(x: frame.maxX, y: frame.maxY), frame.width, true, Vector2(x: -1, y: 0)),
            (Vector2(x: frame.minX, y: frame.minY), Vector2(x: frame.maxX, y: frame.minY), frame.height, false, Vector2(x: 0, y: 1)),
            (Vector2(x: frame.maxX, y: frame.maxY), Vector2(x: frame.minX, y: frame.maxY), frame.height, false, Vector2(x: 0, y: -1))
        ]
        return candidates.flatMap { edge in
            let start = edge.vertical ? Swift.min(edge.a.y, edge.b.y) : Swift.min(edge.a.x, edge.b.x)
            let end = edge.vertical ? Swift.max(edge.a.y, edge.b.y) : Swift.max(edge.a.x, edge.b.x)
            var covered: [(Double, Double)] = []
            var depthCaps: [(low: Double, high: Double, limit: Double)] = []
            for front in frontWindows {
                let frontFrame = front.frame
                let fixed = edge.vertical ? edge.a.x : edge.a.y
                let low = Swift.max(start, edge.vertical ? frontFrame.minY : frontFrame.minX)
                let high = Swift.min(end, edge.vertical ? frontFrame.maxY : frontFrame.maxX)
                guard high - low > 1e-9 else { continue }
                let crosses = edge.vertical
                    ? fixed >= frontFrame.minX && fixed <= frontFrame.maxX
                    : fixed >= frontFrame.minY && fixed <= frontFrame.maxY
                if crosses { covered.append((low, high)) }
                // 当前窗没有盖住源边，但位于光斑朝内的进深内时，按它的切向投影分段并截短进深。
                // 这保留前窗旁边仍可见的后窗边，也不让那一小段光斑面画到前窗上。
                let entry: Double
                if edge.vertical {
                    entry = edge.inward.x > 0 ? frontFrame.minX - fixed : fixed - frontFrame.maxX
                } else {
                    entry = edge.inward.y > 0 ? frontFrame.minY - fixed : fixed - frontFrame.maxY
                }
                if entry > 1e-9 { depthCaps.append((low, high, entry)) }
            }
            var breakpoints = [start, end]
            for interval in covered { breakpoints.append(interval.0); breakpoints.append(interval.1) }
            for cap in depthCaps { breakpoints.append(cap.low); breakpoints.append(cap.high) }
            breakpoints.sort()
            var unique: [Double] = []
            for point in breakpoints where unique.last.map({ Swift.abs($0 - point) > 1e-9 }) ?? true {
                unique.append(point)
            }
            return zip(unique, unique.dropFirst()).compactMap { interval -> VisibleEdge? in
                let (low, high) = interval
                guard high - low > 1e-9 else { return nil }
                let middle = (low + high) * 0.5
                guard !covered.contains(where: { middle > $0.0 + 1e-9 && middle < $0.1 - 1e-9 }) else { return nil }
                func point(_ coordinate: Double) -> Vector2 {
                    edge.vertical ? Vector2(x: edge.a.x, y: coordinate) : Vector2(x: coordinate, y: edge.a.y)
                }
                // `a → b`保留原边的方向，内法线也随之保留。
                let forward = edge.vertical ? edge.b.y > edge.a.y : edge.b.x > edge.a.x
                let depthLimit = depthCaps.filter { middle > $0.low + 1e-9 && middle < $0.high - 1e-9 }
                    .map({ $0.limit }).min() ?? edge.depthLimit
                return VisibleEdge(a: forward ? point(low) : point(high),
                                   b: forward ? point(high) : point(low), depthLimit: depthLimit)
            }
        }
    }

    /// 光斑的几何口径（需求方1.0.0实机第11条「照到窗口上的光是矩形块」；第三十批第14条
    /// 「很难看到效果、投在内部不在边缘、覆盖到一定程度才突然出现」在这个函数与`BalloonRenderer`
    /// 里画斑那一段一起修，README对照三句话逐条写了真因）。
    ///
    /// 返回的每一项是`(a, b, halfWidth, color)`，含义与改前**不同**，逐项写清楚：
    /// - `a`、`b`：光斑长轴的两个端点，落在气球附近的各条**可见**窗口边上。
    ///   两点的中点就是入射点（窗口上离气球最近的那个点），`LayerManager`拿`(a+b)/2`
    ///   选表面因此仍然成立。
    /// - `halfWidth`：光斑从那条边**向窗口内**的进深（米），单侧。这个字段的含义本轮**没有变**：
    ///   仍然是纯朝内的深度，「贴在边缘」的观感改由`BalloonRenderer`在渲染时另外往窗口外
    ///   铺一段对称的辉光（第14条第二句），不动这里的返回值形状，`LayerManager`与既有测试
    ///   （`testGlowSpotIsFullyContainedInTheWindow`）因此不用跟着改。
    ///   方向不另外存：`a → b` 的方向恒被摆成「逆时针转90°指向窗口内部」，
    ///   于是渲染器只要把切向转一下就知道往哪边铺，不需要再认识窗口矩形。
    /// - `color`：rgb取气球颜色，a是**峰值**不透明度（改前是整块四边形的**恒定**不透明度）。
    ///
    /// 这样定的原因：长轴半长与进深都由`WindowEdgeLighting`夹在窗口内，
    /// 「裁到窗口内」是构造上的保证，渲染器不需要再做一次裁剪，也就不可能漏裁。
    ///
    /// **第14条「只有窗口覆盖气球到一定程度才突然出现」的真因**（改前的代码，现已改掉）：
    /// `distance`只用「质心到窗口矩形」的**无符号**距离，把质心夹到矩形上再量距离——质心一旦
    /// 落进窗口内部，夹出来的点就是质心自己，距离恒为0，被`guard distance > 1e-6`整个挡掉。
    /// 于是沿着「气球从窗口外挨近、跨过边界、继续陷进去」这条轨迹看：`fade = 1 - distance/reach`
    /// 在质心即将进入窗口的那一刻趋于1（峰值不透明度0.35附近），下一帧质心一过界，`glows`直接
    /// 不再产出这只气球的光斑——不透明度从接近峰值直接跳到0，跳变而不是渐变，读出来就是
    /// 「盖住一截才突然出现／消失」。改法是把「到矩形的距离」换成标准的**带符号**box SDF：
    /// 矩形外为正、矩形内为负、边界上连续过0，`distance`取绝对值、`fade`用同一条公式，
    /// 峰值出现在恰好压在边线的那一刻，两侧都连续衰减到`reach`处的0——不再有台阶。
    /// 这也顺带修了「只有退避到窗口后方才可见」：前层气球贴着窗口边缘经过时质心同样会
    /// 短暂陷入窗口内部几毫米，改前这几毫米整个是空白（前层气球的glow更容易被跳过、
    /// 表现为「不太出现」），改后同一段轨迹连续有光，front／behind两种层不再有本质差别
    /// （见README「前层与后层」一节：这条到底解决了多少，取决于两层各自贴边停留的时长，
    /// 已用探针给出前后对比，但没有实机复测，标注为推断）。
    static func glows(balloons: [BalloonSnapshot], windows: [WindowObstacle], reach: Double)
        -> [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)] {
        var out: [(Vector2, Vector2, Double, SIMD4<Float>)] = []
        // `WindowTracker`保留`CGWindowListCopyWindowInfo`的顺序，最前窗口在前。后窗边段先扣掉
        // 前窗覆盖区，避免前景窗口中间出现本应被遮住的背景边光。
        let visibleEdgesByWindow = windows.indices.map { index in
            edgeSegments(for: windows[index], coveredBy: windows[..<index])
        }
        for balloon in balloons {
            let c = Vector2(x: Double(balloon.areaCentroid.x), y: Double(balloon.areaCentroid.y))
            let radius = Double(BalloonRenderer.equivalentRadius(balloon))
            for visibleEdges in visibleEdgesByWindow {
                let candidates = visibleEdges.compactMap { edge -> (VisibleEdge, Vector2, Double)? in
                    let anchor = PolygonMath.closestPoint(on: edge.a, edge.b, to: c)
                    let distance = anchor.distance(to: c)
                    return distance < reach ? (edge, anchor, distance) : nil
                }
                guard let nearest = candidates.map({ $0.2 }).min() else { continue }
                let fade = 1.0 - nearest / reach
                let totalWeight = candidates.reduce(0.0) { partial, candidate in
                    let edgeFade = 1.0 - candidate.2 / reach
                    return partial + edgeFade * edgeFade
                }
                guard totalWeight > 1e-12 else { continue }
                for (edge, anchor, distance) in candidates {
                    let axis = edge.b - edge.a
                    let length = axis.length
                    guard length > 1e-9 else { continue }
                    let t = axis * (1.0 / length)
                    let alongMin = -anchor.distance(to: edge.a)
                    let alongMax = anchor.distance(to: edge.b)
                    let spot = radius + distance
                    let halfSpan = (alongMax - alongMin) * 0.5
                    let room = Swift.min(-alongMin, alongMax)
                    let halfLength = Swift.min(spot, halfSpan, Swift.max(room, spot * 0.4))
                    guard halfLength > 1e-6 else { continue }
                    let alongCenter = Swift.min(Swift.max(0, alongMin + halfLength), alongMax - halfLength)
                    let depth = Swift.min(spot, edge.depthLimit)
                    guard depth > 1e-6 else { continue }
                    let a = anchor + t * (alongCenter - halfLength)
                    let b = anchor + t * (alongCenter + halfLength)
                    let edgeFade = 1.0 - distance / reach
                    let weight = edgeFade * edgeFade / totalWeight
                    // 每扇窗口保留原先独立的峰值，再只在该窗口的多条可见边间分配，避免角落变亮。
                    let alpha = Float(0.35 * fade * fade * weight)
                    out.append((a, b, depth,
                                SIMD4(Float(balloon.color.red), Float(balloon.color.green), Float(balloon.color.blue), alpha)))
                }
            }
        }
        return out
    }
}
