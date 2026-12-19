import Foundation
import Testing
@testable import BalloonCore

/// Ordinary R141 construction and real commands, without launching the App.
@Suite(.serialized) struct OperationalSettingsTests {
    private let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3.2, height: 2.0))

    @Test func overloadReductionIsOptInReversibleAndKeepsThePhysicalClock() throws {
        var settings = PhysicsSettings()
        let p = try ProductionWorld(settings, seed: 19, display: display)
        let control = try ProductionWorld(settings, seed: 19, display: display)
        for (k, shape) in [BalloonShape.round, .heart, .round].enumerated() {
            let position = Vector2(x: 1.2 + 0.33 * Double(k), y: 0.55)
            _ = try p.spawn(shape, at: position)
            _ = try control.spawn(shape, at: position)
        }
        let start = try p.step([.setOverloaded(true)])
        let baseline = try control.step()
        #expect(p.world.hostIsOverloaded && !p.world.settings.effectiveReduceSolverIterationsWhenOverloaded)
        #expect(start.balloons.map(\.vertices) == baseline.balloons.map(\.vertices))
        settings.reduceSolverIterationsWhenOverloaded = true
        var snapshot = try p.step([.applySettings(settings)])
        _ = try control.step([.applySettings(settings)])
        var changedResponse = false
        for _ in 0..<70 {
            snapshot = try p.step()
            let reference = try control.step()
            if snapshot.balloons.map(\.vertices) != reference.balloons.map(\.vertices) { changedResponse = true }
            try #require(snapshot.balloons.count == 3)
            for b in snapshot.balloons {
                let valid = b.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite }
                    && b.lambdaPerVertex.allSatisfy { $0.isFinite && $0 > 0 }
                #expect(valid)
                let body = try p.body(b.id)
                for region in body.regions where !region.isThroat {
                    let target = max(region.targetArea ?? region.standardArea, region.deflatedArea)
                    #expect(region.area > 0.5 * target, "a falling balloon collapsed under the reduced budget")
                }
            }
        }
        #expect(abs(snapshot.simTime - start.simTime - 71 * p.dt) < 1e-8)
        try p.step([.setOverloaded(false)])
        #expect(changedResponse)
        #expect(!p.world.hostIsOverloaded)
        settings.reduceSolverIterationsWhenOverloaded = false
        try p.step([.setOverloaded(true), .applySettings(settings)])
        #expect(p.world.hostIsOverloaded && !p.world.settings.effectiveReduceSolverIterationsWhenOverloaded)
    }

    @Test func sleepingBalloonsReactImmediatelyToInputNearbyWindowsAndDisablingSleep() throws {
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.balloonSleepOptions = BalloonSleepOptions(enabled: true, stillSeconds: 0.5)
        let p = try ProductionWorld(settings, seed: 7, display: display)
        var ids: [BalloonID] = []
        for i in 0..<5 {
            ids.append(try p.spawn(.round, at: Vector2(x: 0.38 + 0.59 * Double(i), y: 1.0)))
        }
        var snapshot = try p.step()
        for _ in 0..<480 {
            if snapshot.balloons.allSatisfy(\.isAsleep) { break }
            snapshot = try p.step()
        }
        let allSleeping = snapshot.balloons.count == ids.count && snapshot.balloons.allSatisfy(\.isAsleep)
        try #require(allSleeping)
        let grabbed = try #require(snapshot.balloons.first { $0.id == ids[0] })
        let near = try #require(snapshot.balloons.first { $0.id == ids[3] })
        let edge = try #require(near.vertices.map(\.x).max())
        let window = WindowObstacle(id: 3, frame: BoardRect(x: Double(edge) + 0.002, y: 0.85, width: 0.06, height: 0.3))
        let commands: [WorldCommand] = [
            .grabBegin(id: ids[0], worldPoint: Vector2(x: Double(grabbed.centroid.x), y: Double(grabbed.centroid.y))),
            .inflate(id: ids[1], mode: .once, cursor: nil),
            .inflate(id: ids[2], mode: .deflateOnce, cursor: nil)
        ]
        snapshot = try p.step(commands, p.obstacles([window]))
        #expect(Set(snapshot.balloons.filter(\.isAsleep).map(\.id)) == Set([ids[4]]))
        settings.balloonSleepOptions = BalloonSleepOptions(enabled: false, stillSeconds: 0.5)
        snapshot = try p.step([.grabEnd, .applySettings(settings)], p.obstacles([window]))
        #expect(snapshot.balloons.filter(\.isAsleep).isEmpty)
        for _ in 0..<45 {
            snapshot = try p.step([], p.obstacles([window]))
            #expect(snapshot.balloons.filter(\.isAsleep).isEmpty)
        }
    }

    @Test func autoTieOnlyRunsAtTheStartOfAnActualTopUp() throws {
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.allowOverInflation = true
        settings.singlePuffSmoothingDuration = 0
        settings.singleDeflateVolume = 0.003
        let p = try ProductionWorld(settings, seed: 7, display: display)
        let id = try p.spawn(.round, at: display.frame.center)
        let open = WorldCommand.openNozzle(id: id)
        let start = WorldCommand.autoInflate(id: id, on: true)
        let stop = WorldCommand.autoInflate(id: id, on: false)
        try p.step([.inflate(id: id, mode: .once, cursor: nil)])
        let full = try #require(p.step([open, start]).balloons.first)
        #expect(!full.nozzle.isTied)
        settings.autoTieOnInflate = false
        try p.step([stop, .applySettings(settings), .tieNozzle(id: id),
                    .inflate(id: id, mode: .deflateOnce, cursor: nil)])
        let disabled = try #require(p.step([open, start]).balloons.first)
        #expect(disabled.isAutoInflating && !disabled.nozzle.isTied)
        settings.autoTieOnInflate = true
        let restarted = try #require(p.step([stop, .applySettings(settings), start]).balloons.first)
        #expect(restarted.isAutoInflating && restarted.nozzle.isTied)
        let venting = try #require(p.step([open, start]).balloons.first)
        #expect(venting.isAutoInflating && !venting.nozzle.isTied)
        let stillOpen = try #require(p.step([stop]).balloons.first)
        #expect(!stillOpen.nozzle.isTied)
    }

    @Test func automaticNozzleAndUniformFillsUseDistinctSourcesAtTheSameFlow() throws {
        func fill(_ placement: GasPlacement) throws -> BalloonSnapshot {
            var settings = PhysicsSettings()
            settings.gravity = 0
            settings.skinLeakEnabled = false
            settings.nozzleLeakEnabled = false
            settings.autoInflateRate = 0.005
            settings.autoInflatePlacement = placement
            settings.majorChangeTransitionDuration = 0.5
            let p = try ProductionWorld(settings, seed: 7, display: display)
            let id = try p.spawn(.notes, at: display.frame.center)
            try p.step([.inflate(id: id, mode: .toEmpty, cursor: nil)])
            for _ in 0..<45 { try p.step() }
            let start = try #require(p.step().balloons.first)
            try #require(!start.nozzle.isTied, "emptying must first open the nozzle")
            try p.step([.autoInflate(id: id, on: true)])
            for _ in 0..<30 { try p.step() }
            let end = try #require(p.step().balloons.first)
            #expect(end.nozzle.isTied)
            #expect(end.totalMoles > start.totalMoles)
            return end
        }
        let nozzle = try fill(.nozzle), uniform = try fill(.uniform)
        #expect(abs(nozzle.totalMoles - uniform.totalMoles) < 1e-8)
        #expect(nozzle.vertices != uniform.vertices, "the source must change the contour even with one shared gas chamber")
    }
}
