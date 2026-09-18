import XCTest
import AppKit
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
            sampler.sampleIfNeeded(displayID: 1, windows: windows, toPoints: self.toPoints)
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
            sampler.sampleIfNeeded(displayID: 1, windows: windows, toPoints: self.toPoints)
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
            sampler.sampleIfNeeded(displayID: 1, windows: windows, toPoints: self.toPoints)
        }
        XCTAssertEqual(sampler.stats.started, 0, "idle档一轮都不该发起")
        XCTAssertGreaterThan(sampler.stats.blockedByPowerLevel, 0)
        sampler.powerLevel = .full
        _ = drive(seconds: 0.4, hz: 60) {
            sampler.sampleIfNeeded(displayID: 1, windows: windows, toPoints: self.toPoints)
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
            sampler.sampleIfNeeded(displayID: 1, windows: windows, toPoints: self.toPoints)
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
            sampler.sampleIfNeeded(displayID: 1, windows: windows, toPoints: self.toPoints)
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
}
