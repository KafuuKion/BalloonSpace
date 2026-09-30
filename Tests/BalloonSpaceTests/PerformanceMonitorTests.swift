import XCTest
import BalloonCore
import BalloonWorld2
@testable import BalloonSpace

/// `PerformanceMonitor`（需求4.1.4.1「性能警报后行为」，第三十批第19条加「无」）。
///
/// `sample()`原来是`private`、只能被内部1 Hz的`Timer`驱动；这里放宽成internal（见该方法上的
/// 注释），测试就能在不等真实1秒的前提下直接调用它，用可控的`gpuSample`/`settings`造出
/// 「超过100%」的状态。**这组测试统一把`performanceAlertBufferSeconds`设成0**：`sample()`里
/// 「进入警报」与「缓冲到期」两步在同一次调用里就会先后判定——`alertStarted`打戳成
/// `now`之后紧接着判`now - started >= 0`，0秒缓冲下恒成立，所以一次`sample()`调用就是完整的
/// 一轮「警报 → 到期 → 执行（或「无」不执行）→ 复位」，不需要调用两次，也不需要真的等待。
final class PerformanceMonitorTests: XCTestCase {

    func testRawOverloadEdgesSurviveAlertResetAndClearOnStop() {
        let monitor = PerformanceMonitor()
        monitor.cpuSample = { 0 }
        var overloaded = true
        monitor.gpuSample = { overloaded ? (0.2, 0.1) : (0, 1) }
        var edges: [Bool] = []
        monitor.overloadChanged = { edges.append($0) }
        monitor.notifyOverride = { _, _ in }
        monitor.settings = {
            var s = AppSettings()
            s.performanceAction = .none
            s.performanceAlertBufferSeconds = 0
            return s
        }
        monitor.sample()
        monitor.sample()
        XCTAssertEqual(edges, [true], "警报到期后的复位不应清掉原始过载状态")
        overloaded = false
        monitor.sample()
        XCTAssertEqual(edges, [true, false])
        overloaded = true
        monitor.sample()
        monitor.stop()
        XCTAssertEqual(edges, [true, false, true, false])
    }

    func testScheduledSlowDownAdvancesExpectedWorldTimePerActualSecond() throws {
        for factor in [1, 2, 4] {
            let calls = 60 / factor
            let scene = try World2FixedScene(bodies: [], settings: PhysicsSettings())
            var supplied = 0.0
            for _ in 0..<calls {
                let dt = AppDelegate.scheduledStepElapsed(1.0 / Double(calls),
                    slowDownFactor: factor, idleFixedStep: false)
                XCTAssertLessThanOrEqual(dt, 4.0 / 240.0)
                supplied += dt
                let frame = try scene.step(realElapsed: dt, maxSubsteps: 4)
                XCTAssertEqual(frame.substeps, 4)
            }
            XCTAssertEqual(supplied, 1.0 / Double(factor), accuracy: 1e-12)
            XCTAssertEqual(scene.snapshot().worldTime, 1.0 / Double(factor), accuracy: 1e-12)
        }
        XCTAssertEqual(AppDelegate.scheduledStepElapsed(0.1, slowDownFactor: 2,
            idleFixedStep: false), 4.0 / 240.0, accuracy: 1e-12)
        for factor in [1, 2, 4] {
            XCTAssertEqual(AppDelegate.scheduledStepElapsed(1.0 / 60.0, slowDownFactor: factor,
                idleFixedStep: true), (1.0 / 60.0) / Double(factor), accuracy: 1e-12)
        }
    }

    func testLargeSlowDownFactorsRetainNormalWallTickBeforeWorldBudget() throws {
        for factor in [8, 16, 32, 64] {
            let wallTick = Double(factor) / 60.0
            XCTAssertGreaterThan(wallTick, 0.1)
            let scene = try World2FixedScene(bodies: [], settings: PhysicsSettings())
            let calls = 15
            var supplied = 0.0
            for _ in 0..<calls {
                let dt = AppDelegate.scheduledStepElapsed(wallTick, slowDownFactor: factor,
                    idleFixedStep: false)
                XCTAssertEqual(dt, 4.0 / 240.0, accuracy: 1e-12)
                supplied += dt
                let frame = try scene.step(realElapsed: dt, maxSubsteps: 4)
                XCTAssertEqual(frame.substeps, 4)
            }
            let wallDuration = Double(calls) * wallTick
            XCTAssertEqual(supplied / wallDuration, 1.0 / Double(factor), accuracy: 1e-12)
            XCTAssertEqual(scene.snapshot().worldTime / wallDuration,
                1.0 / Double(factor), accuracy: 1e-12)
            XCTAssertEqual(AppDelegate.scheduledStepElapsed(wallTick * 100,
                slowDownFactor: factor, idleFixedStep: false), 4.0 / 240.0, accuracy: 1e-12)
            XCTAssertEqual(AppDelegate.scheduledStepElapsed(1.0 / 60.0,
                slowDownFactor: factor, idleFixedStep: true), (1.0 / 60.0) / Double(factor), accuracy: 1e-12)
        }
    }

    /// 造一个恒定「GPU 200%」的`PerformanceMonitor`（超过阈值，且不依赖这台机器的真实CPU占用），
    /// 配好`performAction`与`notifyOverride`两个记录钩子。
    private func overloaded() -> (PerformanceMonitor, Recorder) {
        let monitor = PerformanceMonitor()
        let recorder = Recorder()
        monitor.gpuSample = { (gpuSeconds: 0.2, frameSeconds: 0.1) }   // 200%，恒定超过阈值
        monitor.performAction = { recorder.actions.append($0) }
        monitor.notifyOverride = { title, body in recorder.notifications.append((title, body)) }
        return (monitor, recorder)
    }

    /// 记录`performAction`与通知调用，避免在闭包里捕获`self`造成的可变性问题。
    private final class Recorder {
        var actions: [PerformanceAction] = []
        var notifications: [(title: String, body: String)] = []
    }

    /// 第19条的验收口径：选「无」时，缓冲到期不执行任何动作（`performAction`不被调用），
    /// 但警报本身的通知（`performanceAlertNotify`）与「即将执行」通知（`performanceActionNotify`）
    /// 都照旧按各自的开关走——「无」只影响**是否执行**，不影响**是否通知**。
    func testNoneActionExecutesNothingButNotificationsStillFire() {
        let (monitor, recorder) = overloaded()
        monitor.settings = {
            var s = AppSettings()
            s.performanceAction = .none
            s.performanceAlertBufferSeconds = 0
            return s
        }
        monitor.sample()   // 0秒缓冲：警报、到期判定、「无」直接return，一次调用走完

        XCTAssertTrue(recorder.actions.isEmpty, "「无」到期后不该调用performAction")
        XCTAssertEqual(recorder.notifications.count, 2, "警报通知与「即将执行」通知都应照旧各发一次")
        XCTAssertTrue(recorder.notifications[0].title.contains("性能警报"), "第一条是警报本身")
        XCTAssertTrue(recorder.notifications[1].body.contains("无"), "第二条报告的行为名应当是「无」")
        XCTAssertFalse(monitor.isAlerting, "执行过（哪怕是「无」）之后应当复位，下一次警报能重新计时")
    }

    /// 对照组：把`performanceAlertNotify`关掉，「无」不应该凭空补一条警报通知——
    /// 「通知照旧按开关走」是「跟着开关」，不是「无论开关都发」。
    func testNoneStillRespectsTheAlertNotifyToggleBeingOff() {
        let (monitor, recorder) = overloaded()
        monitor.settings = {
            var s = AppSettings()
            s.performanceAction = .none
            s.performanceAlertNotify = false
            s.performanceActionNotify = true
            s.performanceAlertBufferSeconds = 0
            return s
        }
        monitor.sample()
        XCTAssertTrue(recorder.actions.isEmpty)
        XCTAssertEqual(recorder.notifications.count, 1, "警报通知关着，只剩「即将执行」这一条")
        XCTAssertTrue(recorder.notifications[0].body.contains("无"))
    }

    /// 对照组：`.pause`（原有四选一之一）到期应当调用`performAction`，证明「无」是新增的
    /// 分支，不是把整条判定链路改坏了。
    func testNonNoneActionStillExecutes() {
        let (monitor, recorder) = overloaded()
        monitor.settings = {
            var s = AppSettings()
            s.performanceAction = .pause
            s.performanceAlertBufferSeconds = 0
            return s
        }
        monitor.sample()
        XCTAssertEqual(recorder.actions, [.pause])
    }

    /// `actionName`必须覆盖新case，且显示名要说清楚「不执行任何动作」，不能是空字符串或占位符。
    func testActionNameCoversNone() {
        let (monitor, recorder) = overloaded()
        monitor.settings = {
            var s = AppSettings()
            s.performanceAction = .none
            s.performanceAlertBufferSeconds = 0
            s.performanceActionNotify = true
            return s
        }
        monitor.sample()
        let actionNotice = recorder.notifications.last
        XCTAssertNotNil(actionNotice)
        XCTAssertFalse(actionNotice?.body.isEmpty ?? true)
        XCTAssertEqual(actionNotice?.body, "无（不执行任何动作）")
    }

    /// 缓冲期内恢复（gpu回落到阈值以下）应当整个复位，不管选的是不是「无」——
    /// 这一条不是第19条新加的行为，是既有逻辑；放在这里是确认「无」没有绕开这一步。
    /// 这条要看到「还在缓冲、没到期」的中间状态，所以缓冲时间给5秒（不是0）。
    func testRecoveringBelowThresholdResetsBeforeBufferExpires() {
        let monitor = PerformanceMonitor()
        monitor.cpuSample = { 0 }
        let recorder = Recorder()
        var over = true
        monitor.gpuSample = { over ? (gpuSeconds: 0.2, frameSeconds: 0.1) : (gpuSeconds: 0, frameSeconds: 1) }
        monitor.settings = {
            var s = AppSettings()
            s.performanceAction = .none
            s.performanceAlertBufferSeconds = 5
            return s
        }
        monitor.performAction = { recorder.actions.append($0) }
        monitor.notifyOverride = { title, body in recorder.notifications.append((title, body)) }
        monitor.sample()
        XCTAssertTrue(monitor.isAlerting, "5秒缓冲还没到期，应当仍处于警报状态")
        over = false
        monitor.sample()
        XCTAssertFalse(monitor.isAlerting, "回落到阈值以下应当复位，不用等缓冲时间走完")
        XCTAssertTrue(recorder.actions.isEmpty, "缓冲期内恢复不该执行任何动作")
    }
}
