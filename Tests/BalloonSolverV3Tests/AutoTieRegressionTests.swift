import Testing
import BalloonCore
@testable import BalloonSolverV3

@Suite struct AutoTieRegressionTests {
    private func balloon(_ settings: PhysicsSettings, fill: Double) -> SolverV3RuntimeWorld {
        let world = SolverV3RuntimeWorld(settings: settings)
        _ = world.step(dt: 0, commands: [
            .restoreBalloon(shape: .round, color: .ice, position: .zero, fill: fill,
                            species: .air, tied: false, autoInflating: false, layer: .normal)
        ])
        return world
    }

    @Test func tiesOnceAtStartAndHonorsManualUntie() throws {
        var settings = PhysicsSettings()
        settings.autoTieOnInflate = true
        let world = balloon(settings, fill: 0.6)
        let id = try #require(world.balloonIDs.first)
        let on = WorldCommand.autoInflate(id: id, on: true)
        let begin = world.step(dt: 1.0 / 60, commands: [on])
        #expect(begin.balloons.first?.nozzle.isTied == true)
        #expect(begin.balloons.first?.isAutoInflating == true)
        let opened = world.step(dt: 1.0 / 60, commands: [.openNozzle(id: id), on])
        #expect(opened.balloons.first?.nozzle.isTied == false)
        #expect(opened.balloons.first?.isAutoInflating == true)
        let restarted = world.step(dt: 0, commands: [.autoInflate(id: id, on: false), on])
        #expect(restarted.balloons.first?.nozzle.isTied == true)
    }

    @Test func noTieUnlessRequestedAndActuallyPumping() throws {
        var settings = PhysicsSettings()
        settings.autoTieOnInflate = false
        settings.autoInflateToMax = false
        for (enabled, rate, fill) in [(false, 0.0004, 0.6), (true, 0.0004, 1.0), (true, 0.0, 0.6)] {
            settings.autoTieOnInflate = enabled
            settings.autoInflateRate = rate
            let world = balloon(settings, fill: fill)
            let id = try #require(world.balloonIDs.first)
            let begin = world.step(dt: 0, commands: [.autoInflate(id: id, on: true)])
            #expect(begin.balloons.first?.nozzle.isTied == false)
        }
    }
}
