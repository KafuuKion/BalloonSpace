import Testing
import Foundation
import CoreGraphics
import BalloonCore
@testable import BalloonSpace

/// Performance overload by frame rate (user 2026-12-06: 「近5秒内平均帧率低于30fps就可以算overload」).
/// On 2026-12-06 the on-screen App ran 20 balloons at a real 60 Hz on about three cores, and the old rule (process
/// CPU over one core) slowed it down twice. The product runtime now feeds `PerformanceMonitor` its physics timer
/// fires and accepted world steps: overload is a 5 s window in which the scene ran, averaged under 30 fps and fell
/// more than a tenth short of its own schedule. Runs on a fake clock and cadence (no real timer, no waiting).
@Suite(.serialized) struct PerformanceFrameRateTests {
    /// Each `second` advances the clock one second and adds the timer fires, world steps and three cores of CPU.
    final class Feed {
        var t = 100.0, cpu = 0.0
        var reading: PhysicsCadenceReading? = PhysicsCadenceReading()
        func second(fires: Int, steps: Int, interval: Double, cores: Double = 3) {
            t += 1; cpu += cores
            if var r = reading {
                r.fires += fires; r.steps += steps; r.scheduledSeconds += Double(fires) * interval
                reading = r
            }
        }
    }

    final class Recorder {
        var actions: [PerformanceAction] = []
        var bodies: [String] = []
    }

    /// A monitor on `feed` with the slow-down action and no buffer, after the window's first sample.
    private func monitor(_ feed: Feed) -> (PerformanceMonitor, Recorder) {
        let m = PerformanceMonitor()
        let r = Recorder()
        m.clock = { feed.t }
        m.cpuSample = { feed.cpu }
        m.gpuSample = { (0, 1) }
        m.cadenceSample = { feed.reading }
        m.performAction = { r.actions.append($0) }
        m.notifyOverride = { _, body in r.bodies.append(body) }
        m.settings = {
            var s = AppSettings()
            s.performanceAction = .slowDown
            s.performanceAlertBufferSeconds = 0
            return s
        }
        m.sample()
        return (m, r)
    }

    /// 20 balloons at a full 60 Hz on three cores (the on-screen case) is not overload.
    @Test func fullRateOnSeveralCoresIsNotOverload() {
        let feed = Feed()
        let (m, r) = monitor(feed)
        for _ in 0..<12 {
            feed.second(fires: 60, steps: 60, interval: 1.0 / 60)
            m.sample()
            #expect(!m.isOverloaded)
        }
        #expect(m.cpuPercent > 250)
        #expect(abs((m.averageFrameRate ?? 0) - 60) < 0.5)
        #expect(r.actions.isEmpty)
    }

    /// 25 of 60 scheduled steps per second: overload once the 5 s window is full; the slowed cadence is then judged
    /// afresh and, keeping up at 30 Hz, draws no further action.
    @Test func underThirtyFramesPerSecondIsOverloadAfterFiveSeconds() {
        let feed = Feed()
        let (m, r) = monitor(feed)
        m.gpuSample = { nil }
        for _ in 0..<4 {
            feed.second(fires: 60, steps: 25, interval: 1.0 / 60)
            m.sample()
        }
        #expect(r.actions.isEmpty, "no judgement before a full window")
        feed.second(fires: 60, steps: 25, interval: 1.0 / 60)
        m.sample()
        #expect(r.actions == [.slowDown])
        #expect(r.bodies.contains { $0.contains("30 fps") }, "\(r.bodies)")
        for _ in 0..<10 {
            feed.second(fires: 30, steps: 30, interval: 1.0 / 30)
            m.sample()
        }
        #expect(r.actions == [.slowDown])
    }

    /// Intended low rates (idle 5 Hz, energy saving at 15 Hz, an earlier slow-down at 30 Hz with jitter) are not
    /// overload.
    @Test(arguments: [(5, 5, 0.2), (30, 29, 1.0 / 30), (15, 15, 1.0 / 15)])
    func intendedLowRatesAreNotOverload(_ c: (Int, Int, Double)) {
        let feed = Feed()
        let (m, r) = monitor(feed)
        for _ in 0..<10 {
            feed.second(fires: c.0, steps: c.1, interval: c.2)
            m.sample()
        }
        #expect(!m.isOverloaded)
        #expect(r.actions.isEmpty)
    }

    /// A paused or frozen scene (no fires) and a window mostly paused are not judged.
    @Test func pausedTimeIsNotOverload() {
        let feed = Feed()
        let (m, r) = monitor(feed)
        for _ in 0..<2 { feed.second(fires: 60, steps: 25, interval: 1.0 / 60); m.sample() }
        for _ in 0..<8 { feed.second(fires: 0, steps: 0, interval: 1.0 / 60); m.sample() }
        #expect(r.actions.isEmpty)
        #expect(m.averageFrameRate == nil)
    }

    /// No runtime (nil reading) or a new runtime whose counters restart: the window starts afresh.
    @Test func missingOrRestartedCountersStartAfresh() {
        let feed = Feed()
        let (m, r) = monitor(feed)
        for _ in 0..<3 { feed.second(fires: 60, steps: 25, interval: 1.0 / 60); m.sample() }
        feed.reading = PhysicsCadenceReading()
        // The first sample after the restart opens the new window.
        for _ in 0..<5 { feed.second(fires: 60, steps: 25, interval: 1.0 / 60); m.sample() }
        #expect(r.actions.isEmpty, "the restart must not mix two runtimes' counters")
        feed.second(fires: 60, steps: 25, interval: 1.0 / 60); m.sample()
        #expect(r.actions == [.slowDown])
        feed.reading = nil
        for _ in 0..<6 { feed.second(fires: 60, steps: 25, interval: 1.0 / 60); m.sample() }
        #expect(r.actions == [.slowDown])
        #expect(!m.isOverloaded)
    }

    /// The legacy runtime (no cadence counters) keeps the v1 rule: process CPU over one core.
    @Test func legacyRuntimeKeepsTheCPURule() {
        let feed = Feed()
        let (m, r) = monitor(feed)
        m.cadenceSample = nil
        feed.second(fires: 0, steps: 0, interval: 1)
        m.sample()
        #expect(m.isOverloaded)
        #expect(r.actions == [.slowDown])
    }

    /// The counter the runtime writes on its queue and the monitor reads on the main thread.
    @Test func counterAccumulatesFiresStepsAndScheduledTime() {
        let c = PhysicsCadenceCounter()
        c.add(fires: 3, scheduledInterval: 1.0 / 60)
        c.addStep(); c.addStep()
        #expect(c.read() == PhysicsCadenceReading(fires: 3, steps: 2, scheduledSeconds: 3.0 / 60))
    }

    /// The performance alert's 「中止」 is a power reason: frozen with the overlays hidden, the world kept.
    @Test func suspendActionFreezesAndHides() {
        var state = PowerGovernor.State()
        #expect(PowerGovernor.evaluate(state).level == .full)
        state.performanceSuspend = true
        let d = PowerGovernor.evaluate(state)
        #expect(d.level == .frozenHidden)
        #expect(d.reasons == [.performanceSuspend])
    }

    /// Every sample reports to the App (its metrics line), whether or not it judged anything.
    @Test func everySampleCallsBack() {
        let feed = Feed()
        let (m, _) = monitor(feed)
        var calls = 0
        m.sampled = { calls += 1 }
        for _ in 0..<3 { feed.second(fires: 60, steps: 60, interval: 1.0 / 60); m.sample() }
        #expect(calls == 3)
    }

    /// Maximized windows covering `visibleFrame` (excluding menu bar and Dock) qualify for fullscreen pause,
    /// while a balloon centroid in the menu-bar or Dock margin prevents pause.
    @Test func fullscreenPauseQualifiesForMaximizedVisibleFrameUnlessBalloonInMargins() {
        let screen = FullscreenPauseEvaluator.Screen(
            frame: BoardRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: BoardRect(x: 0, y: 40, width: 1512, height: 918)
        )
        let maximized = BoardRect(x: 0, y: 40, width: 1512, height: 918)
        #expect(FullscreenPauseEvaluator.screenQualifiesForPause(
            screen: screen, normalWindowFrames: [maximized],
            balloons: [.init(centroid: Vector2(x: 756, y: 500), layer: .normal)]
        ))
        #expect(!FullscreenPauseEvaluator.screenQualifiesForPause(
            screen: screen, normalWindowFrames: [maximized],
            balloons: [.init(centroid: Vector2(x: 756, y: 970), layer: .normal)]
        ))
        #expect(!FullscreenPauseEvaluator.screenQualifiesForPause(
            screen: screen, normalWindowFrames: [maximized],
            balloons: [.init(centroid: Vector2(x: 756, y: 20), layer: .normal)]
        ))
        let zeroVisible = FullscreenPauseEvaluator.Screen(
            frame: BoardRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: BoardRect(x: 0, y: 0, width: 1512, height: 0)
        )
        #expect(!FullscreenPauseEvaluator.screenQualifiesForPause(
            screen: zeroVisible, normalWindowFrames: [maximized], balloons: []
        ))
    }

    /// `WindowTracker.screenCoveringWindows` ignores translucent overlays (`alpha = 0.5`) and detects
    /// opaque windows (`alpha = 1.0`) covering `visibleFrame`.
    @Test func screenCoveringWindowsIgnoresTranslucentAndDetectsOpaqueVisibleFrame() {
        let screen = ScreenProbe(
            displayID: 1,
            frame: NSRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: NSRect(x: 0, y: 40, width: 1512, height: 918)
        )
        let normalLayer = Int(CGWindowLevelForKey(.normalWindow))
        let cgMaximized = CGRect(x: 0, y: 24, width: 1512, height: 918).dictionaryRepresentation as NSDictionary
        let translucent: [String: Any] = [
            CGWindowRow.ownerPID: NSNumber(value: 200),
            CGWindowRow.layer: NSNumber(value: normalLayer),
            CGWindowRow.alpha: NSNumber(value: 0.5),
            CGWindowRow.bounds: cgMaximized
        ]
        let opaque: [String: Any] = [
            CGWindowRow.ownerPID: NSNumber(value: 201),
            CGWindowRow.layer: NSNumber(value: normalLayer),
            CGWindowRow.alpha: NSNumber(value: 1.0),
            CGWindowRow.bounds: cgMaximized
        ]
        let top = WindowTracker.mainScreenTopPoints(screens: [screen])
        #expect(WindowTracker.screenCoveringWindows([translucent], ownPID: 100, mainScreenTop: top, screens: [screen]).isEmpty)
        #expect(WindowTracker.screenCoveringWindows([translucent, opaque], ownPID: 100, mainScreenTop: top, screens: [screen])
                == [NSRect(x: 0, y: 40, width: 1512, height: 918)])
    }

    /// After an overload slow-down, 10 s of healthy cadence steps `slowDownFactor` back down by halves.
    @Test func slowdownAutoRecoversAfterTenHealthySeconds() {
        let feed = Feed()
        let (m, r) = monitor(feed)
        var slowDownFactor = 1
        m.isSlowedDown = { slowDownFactor > 1 }
        m.performAction = { action in
            r.actions.append(action)
            if action == .slowDown { slowDownFactor = min(slowDownFactor * 2, 64) }
        }
        m.recoverSlowDown = {
            guard slowDownFactor > 1 else { return }
            slowDownFactor = max(1, slowDownFactor / 2)
        }

        // Trigger overload -> slowDownFactor becomes 2, then climb to 4 via a second overload.
        for _ in 0..<5 { feed.second(fires: 60, steps: 25, interval: 1.0 / 60); m.sample() }
        #expect(slowDownFactor == 2)
        for _ in 0..<6 { feed.second(fires: 30, steps: 10, interval: 1.0 / 30); m.sample() }
        #expect(slowDownFactor == 4)

        // New 5 s healthy window at 15 Hz starts `healthySince`, then 10 s recovers 4 -> 2.
        for _ in 0..<15 { feed.second(fires: 15, steps: 15, interval: 1.0 / 15); m.sample() }
        #expect(slowDownFactor == 4)
        feed.second(fires: 15, steps: 15, interval: 1.0 / 15); m.sample()
        #expect(slowDownFactor == 2)

        // Another 5 s healthy window at 30 Hz + 10 s recovers 2 -> 1.
        for _ in 0..<15 { feed.second(fires: 30, steps: 30, interval: 1.0 / 30); m.sample() }
        #expect(slowDownFactor == 2)
        feed.second(fires: 30, steps: 30, interval: 1.0 / 30); m.sample()
        #expect(slowDownFactor == 1)
    }

    @Test func missingGPUReadingClearsAlertAndPreventsSlowdownRecovery() {
        let feed = Feed()
        let (m, r) = monitor(feed)
        var gpuSeconds: Double? = 1.2
        var factor = 2
        m.gpuSample = { gpuSeconds.map { ($0, 1.0) } }
        m.isSlowedDown = { factor > 1 }
        m.recoverSlowDown = { factor /= 2 }
        m.settings = {
            var s = AppSettings()
            s.performanceAction = .slowDown
            s.performanceAlertBufferSeconds = 2
            return s
        }

        feed.second(fires: 30, steps: 30, interval: 1.0 / 30)
        m.sample()
        #expect(m.isAlerting)

        gpuSeconds = nil
        for _ in 0..<20 {
            feed.second(fires: 30, steps: 30, interval: 1.0 / 30)
            m.sample()
        }
        #expect(!m.isAlerting)
        #expect(!m.isOverloaded)
        #expect(r.actions.isEmpty)
        #expect(factor == 2)

        gpuSeconds = 0.2
        for _ in 0..<11 {
            feed.second(fires: 30, steps: 30, interval: 1.0 / 30)
            m.sample()
        }
        #expect(factor == 1)
    }

    /// GPU >= 70% or cadence falling behind schedule prevents slow-down auto-recovery even without overload.
    @Test func highGPUOrScheduleShortfallPreventsSlowdownRecovery() {
        let feed = Feed()
        let (m, _) = monitor(feed)
        var slowDownFactor = 2
        var gpuSeconds = 0.75
        m.gpuSample = { (gpuSeconds, 1.0) }
        m.isSlowedDown = { slowDownFactor > 1 }
        m.recoverSlowDown = { slowDownFactor = max(1, slowDownFactor / 2) }

        for _ in 0..<20 { feed.second(fires: 30, steps: 30, interval: 1.0 / 30); m.sample() }
        #expect(slowDownFactor == 2)

        // Drop GPU below 70% for 9 s (still < 10 s recovery window), then fail keeping up on the 10th second.
        gpuSeconds = 0.2
        for _ in 0..<9 { feed.second(fires: 30, steps: 30, interval: 1.0 / 30); m.sample() }
        #expect(slowDownFactor == 2)
        feed.second(fires: 60, steps: 40, interval: 1.0 / 60); m.sample()
        #expect(!m.isOverloaded)
        #expect(slowDownFactor == 2)
    }
}
