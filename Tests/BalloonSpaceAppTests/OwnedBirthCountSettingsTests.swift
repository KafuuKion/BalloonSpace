import Testing
import Foundation
import BalloonCore
@testable import BalloonSpace

/// BACKLOG 旧档 restore 不受新生配额卡死, App side. Opening a .bssave (or recovering a
/// checkpoint) can install more bodies than the current 最大气球数量: Core keeps them all,
/// the setting only admits new births. Settings commits against that World
/// (NC7StableCheckpoint.prepareOwnedSettings) must not then refuse every edit.
@Suite struct OwnedBirthCountSettingsTests {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    let display = BoardRect(x: 0, y: 0, width: 3.32, height: 2.16)
    let dt = 1.0 / 60

    private func obstacles(_ t: Double) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: t, displays: [DisplayRegion(id: 1, frame: display)], windows: [])
    }

    /// The daily selection and World construction R141OwnedAppRuntime.makeRuntimeWorld uses.
    private func appWorld(_ settings: PhysicsSettings, _ selection: NC7OrdinaryWorldConstruction.Selection) -> PhysicsWorld {
        let world = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
            birthMaterialPolicies: selection.policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        world.transactionalFrames = true
        world.numericalContactMetersPerPixel = 1 / (1512.0 / display.width * 2)
        return world
    }

    /// A World file holding three Rounds, opened while the user's setting allows one.
    private func openedOverCountWorld() throws -> (world: PhysicsWorld, frame: OwnedWorldFrame, preferences: AppSettings) {
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: Self.resources)
        let savedPreferences = NC7StableValidation.defaults()
        let physics = NC7AppliedSettings(settings: savedPreferences).physics
        let source = appWorld(physics, selection)
        _ = try source.stepOwned(realElapsed: 0, obstacles: obstacles(0),
            commands: selection.familyAssets.map { .registerMesh($0) }, substepsPerFrame: 4)
        source.setMaterialTailRowCandidateEnabled(true)
        let births: [WorldCommand] = [0.6, 1.4, 2.2].map { x in
            .positionedBirth(shape: .round, color: .ice, decor: .none, placement: .init(position: Vector2(x: x, y: 1.0),
                layer: .normal, neckSoftnessDefault: physics.neckSoftnessDefault(for: "round"),
                sizeScale: physics.sizeScale(for: "round")))
        }
        var saved = try source.stepOwned(realElapsed: dt, obstacles: obstacles(0), commands: births, substepsPerFrame: 4)
        saved = try source.stepOwned(realElapsed: dt, obstacles: obstacles(dt), commands: [], substepsPerFrame: 4)
        #expect(saved.metadata.balloons.count == 3)
        let data = try source.captureOwnedCheckpoint()

        var preferences = savedPreferences
        preferences.maxBalloonCount = 1
        let opened = appWorld(physics, selection)
        let binding = PhysicsWorld.OwnedCheckpointFileBinding(settings: physics, pending: [],
            shapes: Set(selection.familyAssets.map(\.shape)), tick: saved.metadata.tick, simTime: saved.metadata.simTime)
        _ = try opened.restoreOwnedCheckpoint(data, obstacles: obstacles(saved.metadata.simTime),
            assets: selection.familyAssets, fileBinding: binding)
        // restoreCheckpoint queues the current preferences after the opened World.
        let frame = try opened.stepOwned(realElapsed: dt, obstacles: obstacles(saved.metadata.simTime + dt),
            commands: [.applySettings(NC7AppliedSettings(settings: preferences).physics)], substepsPerFrame: 4)
        return (opened, frame, preferences)
    }

    @Test func loweringTheCapKeepsExistingBalloonsAndLimitsOnlyNewBirths() throws {
        let (world, frame, preferences) = try openedOverCountWorld()
        let ids = frame.metadata.balloons.map(\.id)
        #expect(ids.count == 3)
        var edited = preferences
        var at = frame.metadata.simTime
        let birth = WorldCommand.positionedBirth(shape: .round, color: .ice, decor: .none,
            placement: .init(position: Vector2(x: 1, y: 1), layer: .normal,
                             neckSoftnessDefault: 50, sizeScale: 1))
        func step(_ commands: [WorldCommand]) throws -> OwnedWorldFrame {
            at += dt
            return try world.stepOwned(realElapsed: dt, obstacles: obstacles(at),
                                       commands: commands, substepsPerFrame: 4)
        }
        for count in [2, 1] {
            edited.maxBalloonCount = count
            edited.maxRenderFPS = 30
            try NC7StableValidation.settings(edited)
            let actual = try step([.applySettings(NC7AppliedSettings(settings: edited).physics), birth, birth])
            #expect(actual.metadata.balloons.map(\.id) == ids)
            #expect(!world.hasPendingBirths)
        }
        let saved = try world.captureOwnedCheckpoint()
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: Self.resources)
        let physics = NC7AppliedSettings(settings: edited).physics
        let reopened = appWorld(physics, selection)
        let restored = try reopened.restoreOwnedCheckpoint(saved, obstacles: obstacles(at), assets: selection.familyAssets)
        #expect(restored.metadata.balloons.map(\.id) == ids)
        var actual = try step(ids.map { .removeBalloon(id: $0) } + [birth, birth, birth])
        for _ in 0..<90 {
            if !world.hasPendingBirths && !actual.metadata.balloons.contains(where: { ids.contains($0.id) }) { break }
            actual = try step([])
        }
        #expect(actual.metadata.balloons.count == 1)
        let first = try #require(actual.metadata.balloons.first)
        #expect(!ids.contains(first.id))
        #expect(!world.hasPendingBirths)
    }

    @Test func defaultCountIsLimitedAtGenerationAndRoundTripsUnchanged() throws {
        var settings = NC7StableValidation.defaults()
        settings.maxBalloonCount = 3
        for requested in [0, 1, 301, Int.max] {
            settings.defaultBalloonCount = requested
            try NC7StableValidation.settings(settings)
            let reloaded = try NC7StableValidation.validatedSettings(NC7StableValidation.json(settings))
            #expect(reloaded.defaultBalloonCount == requested)
            let births = NC7BirthCommandNormalizer.defaultBirths(settings: reloaded, shapes: [.round],
                colors: [.ice], resolveDecor: { _ in .none })
            #expect(births.count == min(requested, settings.maxBalloonCount))
        }
        let parsed = SettingsInput.integer("３０１", in: 0...Int.max)
        #expect(parsed == 301)
        #expect(SettingsInput.integer("3.1", in: 0...Int.max) == nil)
        #expect(SettingsInput.integer("-1", in: 0...Int.max) == nil)
    }
}
