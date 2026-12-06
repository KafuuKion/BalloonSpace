import Testing
import Foundation
@testable import BalloonSpace

/// Performance overload by frame rate (user 2026-12-06: 「近5秒内平均帧率低于30fps就可以算overload」).
/// On 2026-12-06 the on-screen App ran 20 balloons at a real 60 Hz on about three cores, and the old rule (process
/// CPU over one core) slowed it down twice. The product runtime now feeds `PerformanceMonitor` its physics timer
/// fires and attempted world steps: overload is a 5 s window in which the scene ran, averaged under 30 fps and fell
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
}
