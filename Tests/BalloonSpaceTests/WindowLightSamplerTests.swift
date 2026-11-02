import XCTest
import AppKit
import Metal
import BalloonCore
import ScreenCaptureKit
@testable import BalloonSpace

/// 「窗口参与光照计算」的**调度**（需求方1.0.0实机第11条：开启后CPU 90%到100%并无响应）。
///
/// 这一组用例**不开任何窗口、不碰屏幕录制权限**：抓屏那一步从`captureProvider`注进去，
/// 用一个只会`Task.sleep`的替身冒充「单轮往返」。要验的三件事——背压、间隔、退避——
/// 全都只跟调度有关，跟屏幕上有什么无关，所以替身给出的结论对真实抓屏同样成立。
final class WindowLightSamplerTests: XCTestCase {

    /// 前一位在需求方本机实测的单轮往返均值（`SCShareableContent` 41 ms + `captureImage` 69 ms）。
    /// 这一组用例全部拿它当替身的耗时，改前改后的对照数字才在同一把尺子上。
    private static let measuredRoundSeconds = 0.113

    private func window(_ id: Int) -> WindowObstacle {
        WindowObstacle(id: id, frame: BoardRect(x: 0, y: 0, width: 0.4, height: 0.3),
                       previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.01)
    }

    private func toPoints(_ rect: BoardRect) -> NSRect {
        NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }

    /// 按`hz`驱动`body`共`seconds`秒（模拟渲染循环的调用节奏）。
    private func drive(seconds: Double, hz: Double, _ body: () -> Void) -> Double {
        let start = ProcessInfo.processInfo.systemUptime
        let step = UInt32(1_000_000.0 / hz)
        while ProcessInfo.processInfo.systemUptime - start < seconds {
            body()
            usleep(step)
        }
        return ProcessInfo.processInfo.systemUptime - start
    }

    // MARK: 纯值：档位与退避阶梯

    func testGapFollowsPowerLevel() {
        XCTAssertEqual(WindowLightSampler.gap(forLevel: .full, interval: 0.6), 0.6)
        XCTAssertEqual(WindowLightSampler.gap(forLevel: .reduced, interval: 0.6), 1.2)
        for level in [PowerLevel.idle, .frozen, .frozenHidden, .released] {
            XCTAssertNil(WindowLightSampler.gap(forLevel: level, interval: 0.6), "\(level)档不该再抓屏")
        }
    }

    func testBackoffLadderCapsAtMaximum() {
        let ladder = (1...8).map { WindowLightSampler.backoff(streak: $0, interval: 0.6, maximum: 30) }
        XCTAssertEqual(ladder, [1.2, 2.4, 4.8, 9.6, 19.2, 30, 30, 30])
        XCTAssertEqual(WindowLightSampler.backoff(streak: 0, interval: 0.6, maximum: 30), 0)
        // 溢出防护：streak很大时`pow`会变`inf`，结果仍须是上限
        XCTAssertEqual(WindowLightSampler.backoff(streak: 5000, interval: 0.6, maximum: 30), 30)
    }

    func testPermissionErrorIsRecognised() {
        let declined = NSError(domain: "com.apple.ScreenCaptureKit.SCStreamErrorDomain",
                               code: SCStreamError.Code.userDeclined.rawValue)
        XCTAssertTrue(WindowLightSampler.isPermissionDenied(declined))
        XCTAssertFalse(WindowLightSampler.isPermissionDenied(NSError(domain: "x", code: 1)))
    }

    // MARK: 背压：同一时刻最多一张在飞

    func testBackPressureKeepsAtMostOneCaptureInFlight() {
        let sampler = WindowLightSampler()
        sampler.interval = 0.6
        let round = WindowLightSamplerTests.measuredRoundSeconds
        sampler.captureProvider = { _ in
            try await Task.sleep(nanoseconds: UInt64(round * 1e9))
            return nil        // 只验调度，不需要真图
        }
        let windows = [window(1)]
        let elapsed = drive(seconds: 4.0, hz: 60) {
            sampler.sampleIfNeeded(displayID: 1, displayFrame: CGRect(x: 0, y: 0, width: 960, height: 600), windows: windows, toPoints: self.toPoints)
        }
        let s = sampler.stats
        XCTAssertEqual(s.maxConcurrent, 1, "同一时刻只允许一张在飞")
        XCTAssertGreaterThan(s.blockedInFlight, 0, "渲染循环确实撞上过在飞的那一张")
        // 真实周期 = 往返 + interval
        let expected = elapsed / (round + sampler.interval)
        XCTAssertEqual(Double(s.started), expected, accuracy: 1.5,
                       "轮数应当由「往返 + 间隔」决定，而不是由间隔单独决定")
        print(String(format: "[背压] %.2f s 内发起 %d 轮 = %.2f 张/秒，占空比 %.1f%%，被在飞挡下 %d 次",
                     elapsed, s.started, Double(s.started) / elapsed,
                     s.totalRoundSeconds / elapsed * 100, s.blockedInFlight))
    }

    /// 改前那套调度的最小复刻，只为在**同一把时钟**下拿到对照数字：
    /// `lastSample`在派发那一刻打戳、`sampling`是跨线程无同步的`Bool`。
    private final class LegacySampler {
        var interval: TimeInterval = 0.2
        var round: TimeInterval = 0.113
        private var lastSample: TimeInterval = 0
        private var sampling = false
        private(set) var started = 0
        private let lock = NSLock()
        private var inFlight = 0
        private var concurrentPeak = 0
        private var busySeconds = 0.0
        var maxConcurrent: Int { lock.lock(); defer { lock.unlock() }; return concurrentPeak }
        var totalRoundSeconds: Double { lock.lock(); defer { lock.unlock() }; return busySeconds }

        func sampleIfNeeded() {
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastSample >= interval, !sampling else { return }
            lastSample = now
            sampling = true
            started += 1
            lock.lock(); inFlight += 1; concurrentPeak = max(concurrentPeak, inFlight); lock.unlock()
            let seconds = round
            Task.detached { [self] in
                let t0 = ProcessInfo.processInfo.systemUptime
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
                finishRound(startedAt: t0)
            }
        }

        /// 统计收尾单独放在一个**同步**方法里：`NSLock`直接写在`async`函数体里会报
        /// 「unavailable from asynchronous contexts」。这只是统计，不影响被复刻的那套调度。
        private func finishRound(startedAt: Double) {
            sampling = false
            lock.lock()
            inFlight -= 1
            busySeconds += ProcessInfo.processInfo.systemUptime - startedAt
            lock.unlock()
        }
    }

    /// 改前／改后的对照：同一份往返耗时、同一个驱动节奏，只换调度。
    func testCaptureRateDropsAgainstLegacySchedule() {
        let round = WindowLightSamplerTests.measuredRoundSeconds
        let legacy = LegacySampler()
        legacy.interval = 0.2
        legacy.round = round
        let legacyElapsed = drive(seconds: 4.0, hz: 60) { legacy.sampleIfNeeded() }
        let legacyRate = Double(legacy.started) / legacyElapsed
        let legacyDuty = legacy.totalRoundSeconds / legacyElapsed

        let sampler = WindowLightSampler()
        sampler.interval = 0.6
        sampler.captureProvider = { _ in
            try await Task.sleep(nanoseconds: UInt64(round * 1e9))
            return nil
        }
        let windows = [window(1)]
        let elapsed = drive(seconds: 4.0, hz: 60) {
            sampler.sampleIfNeeded(displayID: 1, displayFrame: CGRect(x: 0, y: 0, width: 960, height: 600), windows: windows, toPoints: self.toPoints)
        }
        let rate = Double(sampler.stats.started) / elapsed
        let duty = sampler.stats.totalRoundSeconds / elapsed

        print(String(format: "[对照] 改前 %.2f 张/秒、占空比 %.1f%%（峰值并发 %d）→ 改后 %.2f 张/秒、占空比 %.1f%%（峰值并发 %d）",
                     legacyRate, legacyDuty * 100, legacy.maxConcurrent,
                     rate, duty * 100, sampler.stats.maxConcurrent))
        XCTAssertGreaterThan(legacyRate, 4.0, "改前应当接近 1/interval = 5 张/秒")
        XCTAssertLessThan(rate, legacyRate * 0.45, "改后至少要降到改前的一半以下")
        XCTAssertLessThan(duty, 0.25, "占空比要压到四分之一以下")
    }

    // MARK: 档位联动

    func testIdleAndAboveStopSampling() {
        let sampler = WindowLightSampler()
        sampler.interval = 0.05
        sampler.captureProvider = { _ in nil }
        let windows = [window(1)]
        sampler.powerLevel = .idle
        _ = drive(seconds: 0.4, hz: 60) {
            sampler.sampleIfNeeded(displayID: 1, displayFrame: CGRect(x: 0, y: 0, width: 960, height: 600), windows: windows, toPoints: self.toPoints)
        }
        XCTAssertEqual(sampler.stats.started, 0, "idle档一轮都不该发起")
        XCTAssertGreaterThan(sampler.stats.blockedByPowerLevel, 0)
        sampler.powerLevel = .full
        _ = drive(seconds: 0.4, hz: 60) {
            sampler.sampleIfNeeded(displayID: 1, displayFrame: CGRect(x: 0, y: 0, width: 960, height: 600), windows: windows, toPoints: self.toPoints)
        }
        XCTAssertGreaterThan(sampler.stats.started, 0, "回到full档应当恢复采样")
    }

    // MARK: 退避

    func testConsecutiveFailuresBackOffExponentiallyToTheCap() {
        struct Boom: Error {}
        let sampler = WindowLightSampler()
        sampler.interval = 0.05
        sampler.maxBackoff = 0.4
        var thrown = 0
        sampler.captureProvider = { _ in thrown += 1; throw Boom() }
        var diagnostics: [String] = []
        sampler.onDiagnostic = { diagnostics.append($0) }
        let windows = [window(1)]
        let elapsed = drive(seconds: 2.0, hz: 60) {
            sampler.sampleIfNeeded(displayID: 1, displayFrame: CGRect(x: 0, y: 0, width: 960, height: 600), windows: windows, toPoints: self.toPoints)
        }
        let s = sampler.stats
        XCTAssertEqual(s.failed, s.started)
        XCTAssertEqual(s.currentBackoff, 0.4, accuracy: 1e-9, "退避应当已经顶到上限")
        XCTAssertGreaterThanOrEqual(s.failureStreak, 5)
        // 不退避的话 2 s 里会跑 40 轮（间隔0.05）；退避之后应当只剩个位数
        XCTAssertLessThan(s.started, 12, "退避必须把失败重试压下去")
        XCTAssertEqual(diagnostics.count, 1, "失败日志只记一次")
        print(String(format: "[退避] %.2f s 内失败 %d 轮（不退避会是 %.0f 轮），当前退避 %.2f s，日志 %d 条",
                     elapsed, s.started, elapsed / 0.05, s.currentBackoff, diagnostics.count))
    }

    func testMissingPermissionGoesStraightToMaxBackoffAndLogsOnce() {
        let declined = NSError(domain: "com.apple.ScreenCaptureKit.SCStreamErrorDomain",
                               code: SCStreamError.Code.userDeclined.rawValue)
        let sampler = WindowLightSampler()
        sampler.interval = 0.05
        sampler.maxBackoff = 0.3
        sampler.captureProvider = { _ in throw declined }
        var diagnostics: [String] = []
        sampler.onDiagnostic = { diagnostics.append($0) }
        let windows = [window(1)]
        _ = drive(seconds: 1.0, hz: 60) {
            sampler.sampleIfNeeded(displayID: 1, displayFrame: CGRect(x: 0, y: 0, width: 960, height: 600), windows: windows, toPoints: self.toPoints)
        }
        XCTAssertEqual(sampler.stats.currentBackoff, 0.3, accuracy: 1e-9, "缺权限第一次就退到上限")
        XCTAssertEqual(sampler.stats.failureStreak, sampler.stats.failed)
        XCTAssertEqual(diagnostics.count, 1, "权限缺失只记一次诊断日志")
        XCTAssertTrue(diagnostics[0].contains("屏幕录制"), "日志要说清楚是权限：\(diagnostics[0])")
        XCTAssertLessThanOrEqual(sampler.stats.started, 5)
    }

    // MARK: 分析这一段本身

    /// 造一张左半蓝、右半红的BGRA图，验证窗口矩形取的是**它自己那一块**的平均色。
    func testAverageColorsReadsTheWindowRectangle() throws {
        let w = 96, h = 60
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                if x < w / 2 { bytes[i] = 255; bytes[i + 3] = 255 }        // BGRA：左半纯蓝
                else { bytes[i + 2] = 255; bytes[i + 3] = 255 }            // 右半纯红
            }
        }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                                | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: w * 4, space: cs, bitmapInfo: info,
                                  provider: provider, decode: nil, shouldInterpolate: false,
                                  intent: .defaultIntent) else {
            throw XCTSkip("造不出测试图")
        }
        // 显示器 960×600 点，图像 96×60 像素；窗口取左上四分之一 → 落在纯蓝那半边
        let frame = WindowLightSampler.CapturedFrame(image: image,
                                                     displayFrame: CGRect(x: 0, y: 0, width: 960, height: 600),
                                                     displayPointSize: CGSize(width: 960, height: 600))
        let colors = WindowLightSampler.averageColors(
            frame: frame,
            rects: [(id: 3, rect: NSRect(x: 0, y: 300, width: 400, height: 300)),
                    (id: 4, rect: NSRect(x: 520, y: 0, width: 400, height: 300))])
        XCTAssertEqual(colors[3]?.z ?? 0, 1.0, accuracy: 1e-6, "左上应当是蓝的")
        XCTAssertEqual(colors[3]?.x ?? 1, 0.0, accuracy: 1e-6)
        XCTAssertEqual(colors[4]?.x ?? 0, 1.0, accuracy: 1e-6, "右下应当是红的")
        XCTAssertEqual(colors[4]?.z ?? 1, 0.0, accuracy: 1e-6)
    }

    func testLightsAreEmptyUntilAColourArrives() {
        let sampler = WindowLightSampler()
        XCTAssertTrue(sampler.lights(for: [window(1)], intensity: 0.8).isEmpty,
                      "还没采到颜色时不该凭空造光源")
    }

    // MARK: 第三十批第13条：窗口参与光照计算的量级（浅色窗口效果不明显 → colorMultiplier）

    private func balloon(id: BalloonID, at p: SIMD2<Float>, radius: Float, color: BalloonColor) -> BalloonSnapshot {
        var vertices: [SIMD2<Float>] = []
        for k in 0..<16 {
            let a = Float(k) / 16 * 2 * .pi
            vertices.append(p + SIMD2(cos(a) * radius, sin(a) * radius))
        }
        return BalloonSnapshot(id: id, shape: .round, color: color, layer: .normal, vertices: vertices,
                               loopSizes: [vertices.count], lambdaPerVertex: Array(repeating: 1, count: vertices.count),
                               regionShape: [0], nozzle: NozzleSnapshot(base: p, axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
                               contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
                               isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
                               dominantSpecies: .air, centroid: p)
    }

    /// 造一张纯色捕捉图，当某种配色窗口的替身：`averageColors`只关心矩形范围内的像素平均值，
    /// 纯色图因此就是「这扇窗口是这个颜色」最简单、最不容置疑的替身（不存在「被压缩失真」一说）。
    private func solidCapturedFrame(color: (r: UInt8, g: UInt8, b: UInt8),
                                    displaySize: CGSize) -> WindowLightSampler.CapturedFrame {
        let w = 96, h = 60
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) {
            bytes[i * 4] = color.b; bytes[i * 4 + 1] = color.g; bytes[i * 4 + 2] = color.r; bytes[i * 4 + 3] = 255
        }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                                | CGBitmapInfo.byteOrder32Little.rawValue)
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                            space: cs, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false,
                            intent: .defaultIntent)!
        return WindowLightSampler.CapturedFrame(image: image, displayFrame: CGRect(origin: .zero, size: displaySize),
                                                displayPointSize: displaySize)
    }

    /// 走真实的调度路径（`sampleIfNeeded` + 假`captureProvider`）采出一份颜色表，最多等0.5 s——
    /// 用假替身不是为了抄近道，是第13条问的是「采到颜色之后这份颜色够不够份量」，
    /// 调度背压（第14批已经修过）不是这条要测的东西，量级测量没必要重新掺进退避与间隔。
    ///
    /// `toPoints`默认是本文件其它调度测试用的恒等映射（它们不关心`colors`本身，米当点无所谓）；
    /// 这里两条新测试要真的采到非空的`colors`，`averageColors`按`toPoints`给出的矩形在
    /// 96像素宽的捕捉图里求平均，恒等映射会把气球尺度的「米」（零点几）当成「点」传进去，
    /// 缩放到96像素图上四舍五入成0像素宽，`guard x1 > x0`直接判空——所以这两条传入
    /// 按`pointsPerMeter`换算的版本，不是抄近道，是补上恒等映射漏掉的这一步。
    private func sampleSynchronously(_ sampler: WindowLightSampler, windows: [WindowObstacle],
                                     displayFrame: CGRect, toPoints: @escaping (BoardRect) -> NSRect) {
        let start = ProcessInfo.processInfo.systemUptime
        while sampler.colors.isEmpty && ProcessInfo.processInfo.systemUptime - start < 0.5 {
            sampler.sampleIfNeeded(displayID: 1, displayFrame: displayFrame, windows: windows, toPoints: toPoints)
            usleep(2000)
        }
    }

    /// 米换算成点（本机口径735.7284，这里取整数700够用）：`sampleSynchronously`要用。
    private func metersToPoints(_ rect: BoardRect, ppm: Double = 700) -> NSRect {
        NSRect(x: rect.minX * ppm, y: rect.minY * ppm, width: rect.width * ppm, height: rect.height * ppm)
    }

    /// 直接验`colorMultiplier`接到了`lights(for:intensity:)`：颜色、位置、半径不变，只有强度按比例放大。
    func testColorMultiplierScalesTheWindowLightIntensity() {
        let sampler = WindowLightSampler()
        sampler.captureProvider = { _ in
            self.solidCapturedFrame(color: (200, 200, 200), displaySize: CGSize(width: 960, height: 600))
        }
        let windows = [window(1)]
        sampleSynchronously(sampler, windows: windows, displayFrame: CGRect(x: 0, y: 0, width: 960, height: 600), toPoints: { self.metersToPoints($0) })
        XCTAssertFalse(sampler.colors.isEmpty, "应当已经采到颜色")
        sampler.colorMultiplier = 1.0
        let base = sampler.lights(for: windows, intensity: 0.8)
        sampler.colorMultiplier = 3.0
        let tripled = sampler.lights(for: windows, intensity: 0.8)
        XCTAssertEqual(base.count, 1); XCTAssertEqual(tripled.count, 1)
        XCTAssertEqual(tripled[0].intensity, base[0].intensity * 3.0, accuracy: 1e-9)
        XCTAssertEqual(tripled[0].color, base[0].color, "倍率只放大强度，不改采到的颜色本身")
        XCTAssertEqual(tripled[0].position, base[0].position)
        XCTAssertEqual(tripled[0].radius, base[0].radius, accuracy: 1e-9)
    }

    /// 读工作树里的round网格，注册进`renderer`并用`PhysicsWorld`吹出一只真实气球——
    /// `BalloonRenderer.draw()`要求`b.vertices.count == asset.vertexCount`（第一道过滤），
    /// 拿16边形凑数的假顶点数组会被这道guard整个滤掉，画出来alpha恒为0，量出来的色距
    /// 也会恒为0（这条测试第一版就是这样，`LightingTests.balloon(...)`那个16边形只够喂
    /// `renderer.lights(for:among:)`这种纯CPU计算，喂不进真正的GPU绘制路径）。
    private func realRoundBalloon(color: BalloonColor, renderer: BalloonRenderer) throws -> BalloonSnapshot {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/meshes/round.balloonmesh")
        guard let data = try? Data(contentsOf: url), let asset = try? BalloonMeshAsset.load(data) else {
            throw XCTSkip("读不到 Resources/meshes/round.balloonmesh（工作目录 \(FileManager.default.currentDirectoryPath)）")
        }
        renderer.register(asset: asset)
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 5))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1, height: 1))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        var snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                                  commands: [.registerMesh(asset), .addBalloon(shape: .round, color: color, count: 1)])
        for _ in 0..<300 { snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        guard let balloon = snapshot.balloons.first else { throw XCTSkip("没吹出气球") }
        return balloon
    }

    /// 第13条的实测：白、黑、彩色三种「窗口配色」，比较倍率1（改前效果）与默认倍率
    /// （`AppSettings.windowLightingMultiplier`默认3）下气球表面平均色相对「无光」的色距。
    /// 数字与`data/investigations/window-lighting-visibility/README.md`「第13条」一节的表格一致
    /// （那份文档摘抄这里跑出来的打印，不是另外手填的数字）。
    func testWindowLightingMultiplierMakesLightWindowsPerceptible() throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("没有可用的Metal设备")
        }
        let side = 300
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                  width: side, height: side, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw XCTSkip("建不出纹理") }

        // 浅色（近白）气球：第13条原话「即使是浅色窗口也不明显」，浅色气球上更容易被冲淡，是更严格的测法
        let b = try realRoundBalloon(color: .ice, renderer: renderer)
        renderer.lightingGain = 0.5
        renderer.maxLightsPerBalloon = 4
        let c = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y))
        let radius = Double(BalloonRenderer.equivalentRadius(b))
        let span = radius * 3.0
        let origin = Vector2(x: c.x - span / 2, y: c.y - span / 2)

        func meanRGB(_ lights: [(position: Vector2, radius: Double, intensity: Double, color: SIMD3<Float>)]) -> SIMD3<Double> {
            renderer.extraLights = lights
            _ = renderer.render(texture: texture, balloons: [b], windows: [],
                                origin: origin, sizeMeters: Vector2(x: span, y: span))
            var raw = [UInt8](repeating: 0, count: side * side * 4)
            raw.withUnsafeMutableBytes { buf in
                texture.getBytes(buf.baseAddress!, bytesPerRow: side * 4,
                                 from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            }
            var sum = SIMD3<Double>(0, 0, 0), n = 0.0
            for i in 0..<(side * side) {
                let a = Double(raw[4 * i + 3]) / 255
                guard a > 0.5 else { continue }
                sum += SIMD3(Double(raw[4 * i + 2]) / 255 / a, Double(raw[4 * i + 1]) / 255 / a, Double(raw[4 * i]) / 255 / a)
                n += 1
            }
            return n > 0 ? sum / n : SIMD3(0, 0, 0)
        }
        func delta(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> Double {
            ((x.x - y.x) * (x.x - y.x) + (x.y - y.y) * (x.y - y.y) + (x.z - y.z) * (x.z - y.z)).squareRoot()
        }

        // 窗口贴在气球右侧、不与球体重叠（决策201`windowLightReview`同一口径的「小窗口」）：
        // 中心在c右侧`radius×1.1`处，短边取`radius×2.4`，半径（`lights(for:)`用短边一半）与
        // 气球本身同量级，是「窗口光贡献不该被尺寸差异冲掉」的合理选择。
        let windowFrame = BoardRect(x: c.x + radius * 1.1, y: c.y - radius * 1.2,
                                    width: radius * 3.0, height: radius * 2.4)
        let windowLight = WindowObstacle(id: 9, frame: windowFrame, previousFrame: nil, velocity: .zero,
                                         layer: .normal, cornerRadius: 0.01)
        let none = meanRGB([])
        let cases: [(name: String, color: (r: UInt8, g: UInt8, b: UInt8))] = [
            ("纯白窗口", (240, 240, 240)), ("纯黑窗口", (15, 15, 15)), ("彩色窗口（蓝）", (40, 90, 230))
        ]
        // 「默认倍率」直接读`AppSettings()`的默认值，不在这里另抄一份数字——
        // 两处一旦不同步（比如以后又调整了默认值却忘了改这条测试），这里会立刻跟着变而不是悄悄过时。
        let defaultMultiplier = AppSettings().windowLightingMultiplier
        print("\n| 窗口配色 | 倍率1（改前）色距 | 默认倍率\(String(format: "%.0f", defaultMultiplier))色距 | 提升倍数 |")
        print("|---|---|---|---|")
        print(String(format: "[探针] 气球质心(%.4f,%.4f) 等效半径%.4f m，窗口(%.4f,%.4f,%.4f,%.4f) m",
                     c.x, c.y, radius, windowFrame.minX, windowFrame.minY, windowFrame.width, windowFrame.height))
        var beforeDeltas: [String: Double] = [:], afterDeltas: [String: Double] = [:]
        for caseItem in cases {
            let sampler = WindowLightSampler()
            sampler.captureProvider = { _ in self.solidCapturedFrame(color: caseItem.color, displaySize: CGSize(width: 2000, height: 2000)) }
            sampleSynchronously(sampler, windows: [windowLight], displayFrame: CGRect(x: 0, y: 0, width: 2000, height: 2000), toPoints: { self.metersToPoints($0) })
            XCTAssertFalse(sampler.colors.isEmpty, "\(caseItem.name)：应当已经采到颜色")
            sampler.colorMultiplier = 1.0
            let dBefore = delta(meanRGB(sampler.lights(for: [windowLight], intensity: 0.8)), none)
            sampler.colorMultiplier = defaultMultiplier
            let dAfter = delta(meanRGB(sampler.lights(for: [windowLight], intensity: 0.8)), none)
            beforeDeltas[caseItem.name] = dBefore; afterDeltas[caseItem.name] = dAfter
            print(String(format: "| %@ | %.4f | %.4f | %.2f× |", caseItem.name, dBefore, dAfter,
                         dBefore > 1e-6 ? dAfter / dBefore : Double.infinity))
        }
        // 白窗口是第13条的原话：默认倍率必须让它的色距明显变大，且跨过一个「肉眼可辨」的门槛
        // （沿用决策201同一张表格的数量级：改前「只有窗口光·小窗口」色距0.0486对「只有全局光」0.0056
        // 是「暗89%」，这里反过来定门槛：0.02是保守取值，比0.0056大三倍多，不会把噪声当成效果）。
        let whiteBefore = try XCTUnwrap(beforeDeltas["纯白窗口"])
        let whiteAfter = try XCTUnwrap(afterDeltas["纯白窗口"])
        XCTAssertGreaterThan(whiteAfter, whiteBefore * 1.5, "默认倍率应当让浅色窗口的效果明显变大")
        XCTAssertGreaterThan(whiteAfter, 0.02, "默认倍率下浅色窗口应当跨过肉眼可辨的门槛")
    }
}
