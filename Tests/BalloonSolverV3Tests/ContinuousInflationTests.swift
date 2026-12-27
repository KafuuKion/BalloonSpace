import Testing
import BalloonCore
@testable import BalloonSolverV3

@Suite struct ContinuousInflationTests {
    @Test func endpointsAndLinearMidpoint() {
        var s = PhysicsSettings()
        func speed(_ m: Double) -> Double {
            s.continuousInflationMultiplier(moles: m, empty: 2, maximum: 12)
        }
        #expect(speed(7) == 1)
        s.continuousInflationMaxMultiplier = 5
        #expect(speed(1) == 1)
        #expect(speed(2) == 1)
        #expect(speed(7) == 3)
        #expect(speed(12) == 5)
        #expect(speed(30) == 5)
        s.continuousInflationMaxMultiplier = .infinity
        #expect(speed(7) == 1)
    }

    @Test func actualHoldAndAutoUseIndividualFillButPuffAndDeflationDoNot() throws {
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.allowOverInflation = true
        s.autoInflateToMax = true
        s.overInflationRecoverySlider = 0
        s.singlePuffSmoothingDuration = 0
        let w = SolverV3RuntimeWorld(settings: s)
        let ids = w.step(dt: 0, commands: [.addBalloon(shape: .round, color: .ice, count: 2)]).balloons.map(\.id)
        try #require(ids.count == 2)
        let body = w.entries[0].body
        let ref = body.referenceMoles()
        let dt = 1.0 / 60
        let base = w.volumeToMoles(s.singleInflateVolume, ambientPressure: s.ambientPressure)
        let auto = w.volumeToMoles(s.autoInflateRate * dt, ambientPressure: s.ambientPressure)
        s.continuousInflationMaxMultiplier = 5
        _ = w.step(dt: 0, commands: [.applySettings(s),
            .inflateHoldBegin(id: ids[0], deflate: false, cursor: nil), .autoInflate(id: ids[1], on: true)])
        let mid = (ref.empty + ref.max) / 2
        body.totalMoles = mid
        w.entries[1].body.totalMoles = ref.empty
        w.advanceGasInventories(dt: dt, ambientPressure: s.ambientPressure)
        #expect(abs(body.totalMoles - mid - 3 * base * 2 * dt) < 1e-10)
        #expect(abs(w.entries[1].body.totalMoles - ref.empty - auto) < 1e-10)
        #expect(w.entries[1].body.isTied)
        #expect(w.entries[1].autoInflating)
        w.entries[1].body.totalMoles = mid
        body.totalMoles = ref.max
        w.advanceGasInventories(dt: dt, ambientPressure: s.ambientPressure)
        #expect(abs(body.totalMoles - ref.max - 5 * base * 2 * dt) < 1e-10)
        #expect(abs(w.entries[1].body.totalMoles - mid - 3 * auto) < 1e-10)
        _ = w.step(dt: 0, commands: [.inflateHoldSet(deflate: true)])
        let prior = body.totalMoles
        let removal = w.volumeToMoles(s.singleDeflateVolume, ambientPressure: s.ambientPressure)
        w.entries[1].body.totalMoles = ref.max - auto * 0.1
        w.advanceGasInventories(dt: dt, ambientPressure: s.ambientPressure)
        #expect(abs(body.totalMoles - prior + removal * 2 * dt) < 1e-10)
        #expect(w.entries[1].body.totalMoles == ref.max)
        #expect(!w.entries[1].autoInflating)
        let prePuff = body.totalMoles
        _ = w.step(dt: 0, commands: [.inflateHoldEnd, .inflate(id: ids[0], mode: .once, cursor: nil)])
        #expect(abs(body.totalMoles - prePuff - base) < 1e-10)
    }
}
