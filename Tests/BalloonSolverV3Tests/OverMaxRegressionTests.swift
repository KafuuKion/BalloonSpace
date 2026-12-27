import Foundation
import Testing
import BalloonCore
@testable import BalloonSolverV3

@Suite("Material-governed overinflation")
struct OverMaxRegressionTests {
    private let obstacles = ObstacleSnapshot(timestamp: 0, displays: [
        DisplayRegion(id: 1, frame: BoardRect(x: -2, y: -2, width: 4, height: 4))
    ], windows: [])

    private func makeWorld() -> SolverV3RuntimeWorld {
        var settings = PhysicsSettings()
        settings.allowOverInflation = true
        settings.overInflationRecoverySlider = 0
        let world = SolverV3RuntimeWorld(settings: settings)
        _ = world.step(dt: 0, obstacles: obstacles, commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0, y: 0),
                            fill: 1, species: .air, tied: true, autoInflating: false, layer: .normal)
        ])
        return world
    }

    @Test func gasAndStretchRemainContinuousAcrossFiftyMax() {
        let world = makeWorld()
        let body = world.entries[0].body
        let maxMoles = body.referenceMoles().max
        var previous = 1.0
        for ratio in [49.0, 50.0, 51.0, 100.0] {
            world.applyMoleDelta(entryIndex: 0, delta: ratio * maxMoles - body.totalMoles, preferredNode: nil)
            #expect(abs(body.totalMoles / maxMoles - ratio) < 1e-9)
            #expect(abs(world.entries[0].gasMoles.values.reduce(0, +) / maxMoles - ratio) < 1e-9)
            let scale = body.materialOverMaxLinearScale(forMoles: body.totalMoles)
            #expect(scale.isFinite && scale > previous)
            if ratio == 50 || ratio == 51 { #expect(scale - previous < 0.01) }
            previous = scale
        }
        for _ in 0..<12 {
            let frame = world.step(dt: 1.0 / 60, obstacles: obstacles, commands: [])
            #expect(frame.balloons[0].pressureDeltaPa.isFinite)
            #expect(body.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        }
    }

    @Test func bothManualPumpsCanPassFiftyMax() {
        let world = makeWorld()
        let body = world.entries[0].body
        let target = 50 * body.referenceMoles().max
        world.applyMoleDelta(entryIndex: 0, delta: target - body.totalMoles, preferredNode: nil)
        let id = world.balloonIDs[0]
        let pressure = world.environment.pressure.value
        world.applyCommand(.inflate(id: id, mode: .once, cursor: nil), obstacles: obstacles)
        world.advanceGasInventories(dt: 0.5, ambientPressure: pressure)
        let afterOnce = body.totalMoles
        #expect(afterOnce > target + 1e-6)
        world.applyCommand(.inflateHoldBegin(id: id, deflate: false, cursor: nil), obstacles: obstacles)
        world.advanceGasInventories(dt: 0.5, ambientPressure: pressure)
        #expect(abs((body.totalMoles - afterOnce) - (afterOnce - target)) < 1e-9)
    }

    @Test func automaticAndDisabledOverinflationKeepTheirTargets() {
        for allow in [true, false] {
            let world = makeWorld()
            let body = world.entries[0].body
            let refs = body.referenceMoles()
            let id = world.balloonIDs[0]
            world.settings.allowOverInflation = allow
            world.settings.autoInflateRate = 100
            world.settings.autoInflateToMax = true
            world.applyMoleDelta(entryIndex: 0, delta: -0.3 * refs.standard, preferredNode: nil)
            world.applyCommand(.autoInflate(id: id, on: true), obstacles: obstacles)
            world.advanceGasInventories(dt: 0.5, ambientPressure: world.environment.pressure.value)
            #expect(abs(body.totalMoles - (allow ? refs.max : refs.standard)) < 1e-9)
            #expect(!world.entries[0].autoInflating)
            if !allow {
                world.applyCommand(.inflate(id: id, mode: .once, cursor: nil), obstacles: obstacles)
                world.applyCommand(.inflateHoldBegin(id: id, deflate: false, cursor: nil), obstacles: obstacles)
                world.advanceGasInventories(dt: 0.5, ambientPressure: world.environment.pressure.value)
                #expect(abs(body.totalMoles - refs.standard) < 1e-9)
            }
        }
    }

    @Test func invalidInputDoesNotChangeInventories() {
        let world = makeWorld()
        let body = world.entries[0].body
        let before = body.totalMoles
        let mixture = world.entries[0].gasMoles
        for delta in [Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude, -Double.greatestFiniteMagnitude] {
            world.applyMoleDelta(entryIndex: 0, delta: delta, preferredNode: nil)
            #expect(body.totalMoles == before)
            #expect(world.entries[0].gasMoles == mixture)
        }
        world.settings.singleInflateVolume = .infinity
        world.enqueueInflateCommand(entryIndex: 0, mode: .once, cursor: nil)
        #expect(world.entries[0].puffs.isEmpty)
        world.settings.allowOverInflation = false
        world.applyMoleDelta(entryIndex: 0, delta: -0.3 * before, preferredNode: nil)
        let partial = body.totalMoles
        world.applyCommand(.inflateHoldBegin(id: world.balloonIDs[0], deflate: false, cursor: nil), obstacles: obstacles)
        world.advanceGasInventories(dt: 0.5, ambientPressure: world.environment.pressure.value)
        #expect(body.totalMoles == partial)
    }

    @Test func exponentialTailAndEquilibriumRemainResponsive() {
        for material in [LatexMaterialV3.calibrated, .r23Bathtub] {
            let a = material.lambdaTail + 25 / material.betaTail
            let b = a + 1 / material.betaTail
            let t1 = material.tensionAndSlope(lambda: a)
            let t2 = material.tensionAndSlope(lambda: b)
            #expect(t2.tension > t1.tension && t2.slope > t1.slope)
            #expect(material.energyDensity(lambda: b) > material.energyDensity(lambda: a))
            #expect(material.tensionAndSlope(lambda: .greatestFiniteMagnitude).tension.isFinite)
            #expect(material.energyDensity(lambda: .greatestFiniteMagnitude).isFinite)
        }
        let body = makeWorld().entries[0].body
        let m = body.referenceMoles().max
        let scale = body.materialOverMaxLinearScale(forMoles: m * 1e20)
        let neck = body.materialNeckPostFrontStretchRatio(pressureRatio: 1e20)
        #expect(scale.isFinite && scale > 1 && scale < 3)
        #expect(neck.isFinite && neck > 1 && neck < 5)
        #expect(body.materialNeckPostFrontStretchRatio(pressureRatio: 1e120) > 10)
    }
}
