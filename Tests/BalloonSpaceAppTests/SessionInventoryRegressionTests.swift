import Foundation
import Testing
import BalloonCore
import BalloonSolverV3
@testable import BalloonSpace

@Suite struct SessionInventoryRegressionTests {
    private let add = WorldCommand.addBalloon(shape: .round, color: .ice, count: 1)
    private let obs = ObstacleSnapshot(timestamp: 0, displays: [
        DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1.6, height: 1.0))
    ])
    private func startup(_ store: BalloonPersistenceCoordinator, settings: AppSettings) -> [WorldCommand] {
        var rng = RandomSource(seed: 9)
        return store.startupCommands(settings: settings, availableShapes: [.round],
                                     resolveDecor: { _ in .none }, random: &rng)
    }

    @Test func lowerLimitPreservesIDsConnectionsAndOverLimitArchive() throws {
        let w = SolverV3RuntimeWorld()
        let first = w.step(dt: 0, obstacles: obs, commands: [add, add, add])
        let ids = first.balloons.map(\.id)
        try #require(ids.count == 3)
        var settings = AppSettings()
        settings.maxBalloonCount = 2
        let changed = BalloonPersistenceCoordinator.applyingPreferenceEdits(
            settings, replacing: AppSettings(), to: PhysicsSettings())
        let lowered = w.step(dt: 0, obstacles: obs, commands: [
            .connect(idA: ids[0], idB: ids[2]), .pin(id: ids[1], worldPoint: .zero),
            .applySettings(changed), add
        ])
        #expect(lowered.balloons.map(\.id) == ids)
        #expect(lowered.connections.count == 1)
        let archived = BalloonPersistenceCoordinator.archive(from: lowered)
        let reopen = SolverV3RuntimeWorld(settings: changed)
        let restored = reopen.step(dt: 0, obstacles: obs,
                                   commands: BalloonPersistenceCoordinator.restoreCommands(from: archived))
        try #require(restored.balloons.count == 3)
        #expect(restored.balloons[1].isPinned)
        #expect(restored.connections.first?.balloonA == restored.balloons[0].id)
        #expect(restored.connections.first?.balloonB == restored.balloons[2].id)
        let full = reopen.step(dt: 0, commands: [.removeBalloon(id: restored.balloons[1].id), add])
        #expect(full.balloons.map(\.id) == [restored.balloons[0].id, restored.balloons[2].id])
        let room = reopen.step(dt: 0, commands: [.removeBalloon(id: restored.balloons[2].id),
                                                .addBalloon(shape: .heart, color: .rose, count: 8)])
        #expect(room.balloons.count == 2)
        #expect(room.balloons.first?.id == ids[0])
        #expect(room.balloons.last?.shape == .heart)
    }

    @Test func savedEmptyWorldIsDifferentFromNoWorldOrExplicitReset() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = BalloonPersistenceCoordinator(directory: dir)
        var settings = AppSettings()
        settings.resetCountOnLaunch = false
        settings.defaultBalloonCount = 3
        #expect(startup(store, settings: settings).filter(PowerGovernor.isSpawnCommand).count == 3)
        let empty = SolverV3RuntimeWorld().step(dt: 0, commands: [.setNextGas(species: .helium)])
        store.saveNow(snapshot: empty, windows: [])
        try #require(store.loadArchive()?.balloons.isEmpty == true)
        let cmds = startup(store, settings: settings)
        #expect(!cmds.contains(where: PowerGovernor.isSpawnCommand))
        #expect(cmds.contains(.setNextGas(species: .helium)))
        settings.resetCountOnLaunch = true
        #expect(startup(store, settings: settings).filter(PowerGovernor.isSpawnCommand).count == 3)
    }

    @Test func mixturesAndLiquidSurviveAutosaveAndPortableFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let state = dir.appendingPathComponent("world")
        let store = BalloonPersistenceCoordinator(directory: state)
        let world = SolverV3RuntimeWorld()
        var physics = PhysicsSettings()
        physics.singlePuffSmoothingDuration = 0
        let first = world.step(dt: 0, obstacles: obs, commands: [.applySettings(physics), add, add, add])
        let ids = first.balloons.map(\.id)
        try #require(ids.count == 3)
        let before = world.step(dt: 0, obstacles: obs, commands: [
            .setNextGas(species: .helium), .inflate(id: ids[0], mode: .once, cursor: nil),
            .setNextGas(species: .liquidWater), .inflate(id: ids[1], mode: .once, cursor: nil),
            .setGas(id: ids[2], species: .liquidWater)
        ])
        let mix = try #require(before.balloons[0].contents)
        #expect(Set(mix.gasMoles.keys) == [.air, .helium])
        #expect((before.balloons[1].contents?.waterArea ?? 0) > 0)
        let water = try #require(before.balloons[2].contents)
        #expect(water.gasMoles.isEmpty && (water.waterVolumeM3 ?? 0) > 0)
        store.saveAsync(snapshot: before, windows: [])
        let automatic = try #require(store.loadArchive())
        let url = dir.appendingPathComponent("copy.bssave")
        let encoded = try JSONEncoder().encode(BalloonPersistenceCoordinator.archive(from: before))
        try BalloonWorldFile.write(encoded, to: url, protecting: state)
        let portable = try JSONDecoder().decode(WorldSessionArchive.self, from: BalloonSpaceOpenDocument.worldData(url))
        for archive in [automatic, portable] {
            let after = SolverV3RuntimeWorld().step(dt: 0, obstacles: obs,
                commands: BalloonPersistenceCoordinator.restoreCommands(from: archive))
            #expect(after.balloons.map(\.contents) == before.balloons.map(\.contents))
            #expect(after.balloons.map(\.totalMoles) == before.balloons.map(\.totalMoles))
        }
    }

    @Test func deflatedAirAndDrainedWaterStayEmptyAfterReopening() throws {
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        settings.singlePuffSmoothingDuration = 0
        let world = SolverV3RuntimeWorld(settings: settings)
        let ids = world.step(dt: 0, obstacles: obs, commands: [add, add]).balloons.map(\.id)
        try #require(ids.count == 2)
        world.step(dt: 0, obstacles: obs, commands: [
            .setGas(id: ids[1], species: .liquidWater)
        ] + ids.map { .inflate(id: $0, mode: .toEmpty, cursor: nil) })
        for _ in 0..<40 { world.step(dt: 1.0 / 60, obstacles: obs) }
        let before = world.step(dt: 0, obstacles: obs, commands: ids.map { .tieNozzle(id: $0) })
        try #require(before.balloons.allSatisfy { $0.fillRatio < 0.05 && $0.liquidSurfaces == nil })
        let drained = try #require(before.balloons[1].contents)
        #expect(drained.gasMoles.isEmpty && drained.waterArea == 0 && drained.waterVolumeM3 == nil)
        let encoded = try JSONEncoder().encode(BalloonPersistenceCoordinator.archive(from: before))
        var archive = try JSONDecoder().decode(WorldSessionArchive.self, from: encoded)
        // Exercise the old single-gas representation as well as the explicit empty inventory.
        archive.balloons[0].contents = nil
        let restored = SolverV3RuntimeWorld(settings: settings)
        let after = restored.step(dt: 0, obstacles: obs, commands: BalloonPersistenceCoordinator.restoreCommands(from: archive))
        try #require(after.balloons.count == 2)
        for (old, new) in zip(before.balloons, after.balloons) {
            #expect(abs(old.totalMoles - new.totalMoles) < 1e-12)
            #expect(new.liquidSurfaces == nil && new.nozzle.isTied)
        }
        #expect(after.balloons[1].contents == drained)
        let refilled = restored.step(dt: 0, obstacles: obs, commands: [
            .setNextGas(species: .helium), .inflate(id: after.balloons[1].id, mode: .once, cursor: nil)
        ])
        #expect(refilled.balloons[1].dominantSpecies == .helium)
        #expect(refilled.balloons[1].liquidSurfaces == nil)
    }

    @Test func legacySingleSpeciesStillLoads() throws {
        let snap = SolverV3RuntimeWorld().step(dt: 0, obstacles: obs, commands: [add])
        var archive = BalloonPersistenceCoordinator.archive(from: snap)
        archive.balloons[0].species = .liquidWater
        archive.balloons[0].contents = nil
        let bytes = try JSONEncoder().encode(archive)
        let old = try JSONDecoder().decode(WorldSessionArchive.self, from: bytes)
        let after = SolverV3RuntimeWorld().step(dt: 0, obstacles: obs,
            commands: BalloonPersistenceCoordinator.restoreCommands(from: old))
        #expect(after.balloons.first?.liquidSurfaces != nil)
    }

    @Test func bothContentMenusOfferWater() {
        for next in [true, false] {
            #expect(MenuStructure.gasMenuEntries(nextContents: next).filter { $0.species == .liquidWater }.count == 1)
        }
    }
}

extension SessionInventoryRegressionTests {
    @Test func continuousInflationPersistsAndMapsLive() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(old.continuousInflationMaxMultiplier == 1)
        var s = old
        s.continuousInflationMaxMultiplier = 4.5
        let read = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        #expect(read.continuousInflationMaxMultiplier == 4.5)
        let mapped = BalloonPersistenceCoordinator.applyingPreferenceEdits(read, replacing: old, to: PhysicsSettings())
        #expect(mapped.continuousInflationMaxMultiplier == 4.5)
        let reset = BalloonPersistenceCoordinator.applyingPreferenceEdits(old, replacing: read, to: mapped)
        #expect(reset.continuousInflationMaxMultiplier == 1)
        s.continuousInflationMaxMultiplier = 0
        #expect(s.clamped().continuousInflationMaxMultiplier == 1)
        s.continuousInflationMaxMultiplier = 100
        #expect(s.clamped().continuousInflationMaxMultiplier == 20)
    }
}
