import Testing
import Foundation
@testable import BalloonCore

/// Old-save restore on the App's own World construction: R141OwnedAppRuntime.makeRuntimeWorld
/// (makeSharedWetReferenceFuture with the daily NC7 material selection, as the side-press
/// probe builds it). The count setting only admits new births. A restored World keeps every
/// saved body, its frame number, real gas and the births it had queued, also when the
/// current setting is lower than the number of saved bodies (BACKLOG: 旧档 restore 不受新生配额卡死).
@Suite struct OwnedRestoreBirthCapTests {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    let display = BoardRect(x: 0, y: 0, width: 3.32, height: 2.16)
    let dt = 1.0 / 60
    let substeps = 4

    private struct Daily {
        var policies: [BalloonShape: OrdinaryBirthMaterialPolicy] = [:]
        var assets: [BalloonMeshAsset] = []
    }

    /// Same daily material selection as NC7OrdinaryWorldConstruction.prepareDaily.
    private func daily() throws -> Daily {
        let index = try Data(contentsOf: Self.resources.appendingPathComponent("NC7/accepted-index.json"))
        var result = Daily()
        for policy in [NC7LegacyGeometryAdapter.CompatibilityPolicy.current1xSingleBodyV1] + NC7OrdinaryFamilyGeometry.addedPolicies {
            let family = policy.descriptor.family
            let recipe = try LocalNeckMaterialRecipe.prepare(indexData: index,
                resourceData: Data(contentsOf: Self.resources.appendingPathComponent("NC7/assets/\(family).nc7geometry.json")),
                family: family, policy: policy)
            result.policies[BalloonShape(rawValue: family)!] = .authenticatedLocalNeck(recipe)
            result.assets.append(recipe.sourceBoundAsset)
        }
        return result
    }

    /// R141OwnedAppRuntime.makeRuntimeWorld plus the properties the runtime sets on every World.
    private func appWorld(_ settings: PhysicsSettings, _ daily: Daily) -> PhysicsWorld {
        let world = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
            birthMaterialPolicies: daily.policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        world.transactionalFrames = true
        world.numericalContactMetersPerPixel = 1 / (1512.0 / display.width * 2)
        return world
    }

    private func obstacles(_ t: Double) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: t, displays: [DisplayRegion(id: 1, frame: display)], windows: [])
    }

    private func birth(_ x: Double, _ settings: PhysicsSettings) -> WorldCommand {
        .positionedBirth(shape: .round, color: .ice, decor: .none, placement: .init(position: Vector2(x: x, y: 1.0),
            layer: .normal, neckSoftnessDefault: settings.neckSoftnessDefault(for: "round"),
            sizeScale: settings.sizeScale(for: "round")))
    }

    /// Five saved bodies (one of them mid-inflation) and one birth still queued behind
    /// the per-tick birth limit, captured as the App's checkpoint captures it.
    private func savedWorld(_ daily: Daily) throws -> (data: Data, frame: OwnedWorldFrame, settings: PhysicsSettings) {
        let settings = PhysicsSettings()   // maxBalloonCount 20
        let world = appWorld(settings, daily)
        var t = 0.0
        _ = try world.stepOwned(realElapsed: 0, obstacles: obstacles(t),
            commands: daily.assets.map { .registerMesh($0) }, substepsPerFrame: substeps)
        world.setMaterialTailRowCandidateEnabled(true)
        var frame = try world.stepOwned(realElapsed: dt, obstacles: obstacles(t),
            commands: [birth(0.4, settings), birth(0.9, settings), birth(1.4, settings)], substepsPerFrame: substeps)
        for _ in 0..<5 { t += dt; frame = try world.stepOwned(realElapsed: dt, obstacles: obstacles(t), commands: [], substepsPerFrame: substeps) }
        #expect(frame.metadata.balloons.count == 3)
        let first = try #require(frame.metadata.balloons.first?.id)
        t += dt
        frame = try world.stepOwned(realElapsed: dt, obstacles: obstacles(t),
            commands: [.inflate(id: first, mode: .once, cursor: nil),
                       birth(1.9, settings), birth(2.4, settings), birth(2.9, settings)], substepsPerFrame: substeps)
        #expect(frame.metadata.balloons.count == 5)
        #expect(world.hasPendingBirths, "the sixth birth waits behind maxSpawnsPerTick")
        return (try world.captureOwnedCheckpoint(), frame, settings)
    }

    private func restore(_ saved: (data: Data, frame: OwnedWorldFrame, settings: PhysicsSettings), daily: Daily,
                         asFile: Bool) throws -> (PhysicsWorld, OwnedWorldFrame) {
        // restoreCheckpoint builds the replacement on the saved settings, then queues the current ones.
        let world = appWorld(saved.settings, daily)
        world.setMaterialTailRowCandidateEnabled(true)
        let binding = asFile ? PhysicsWorld.OwnedCheckpointFileBinding(settings: saved.settings, pending: [],
            shapes: Set(daily.assets.map(\.shape)), tick: saved.frame.metadata.tick, simTime: saved.frame.metadata.simTime) : nil
        let frame = try world.restoreOwnedCheckpoint(saved.data, obstacles: obstacles(saved.frame.metadata.simTime),
            assets: daily.assets, fileBinding: binding)
        return (world, frame)
    }

    @Test(arguments: [false, true])
    func restoreKeepsEverySavedBodyUnderALowerCount(asFile: Bool) throws {
        let daily = try daily()
        let saved = try savedWorld(daily)
        let (world, restored) = try restore(saved, daily: daily, asFile: asFile)
        let before = saved.frame.metadata, after = restored.metadata
        #expect(after.tick == before.tick)
        #expect(after.simTime == before.simTime)
        #expect(after.balloons.map(\.id) == before.balloons.map(\.id))
        #expect(after.balloons.map(\.totalMoles) == before.balloons.map(\.totalMoles))
        #expect(world.hasPendingBirths, "the queued birth is part of the saved World")

        // Current preferences allow only three balloons: queued like reconcilingSettings does.
        var lower = saved.settings
        lower.maxBalloonCount = 3
        var t = after.simTime + dt
        var frame = try world.stepOwned(realElapsed: dt, obstacles: obstacles(t),
            commands: [.applySettings(lower)], substepsPerFrame: substeps)
        #expect(frame.metadata.balloons.map(\.id) == before.balloons.map(\.id), "restored bodies are never truncated")
        #expect(frame.metadata.tick == before.tick + 1)
        #expect(!world.hasPendingBirths, "the queued birth is a new birth and is refused at the count")
        t += dt
        frame = try world.stepOwned(realElapsed: dt, obstacles: obstacles(t),
            commands: [birth(1.2, lower)], substepsPerFrame: substeps)
        #expect(frame.metadata.balloons.count == 5, "a new birth is refused at the count")
        #expect(frame.metadata.balloons[0].totalMoles > before.balloons[0].totalMoles,
                "the saved inflation keeps running after restore")
    }

    @Test(arguments: [false, true])
    func queuedBirthRunsOnceAfterRestore(asFile: Bool) throws {
        let daily = try daily()
        let saved = try savedWorld(daily)
        let (world, restored) = try restore(saved, daily: daily, asFile: asFile)
        var t = restored.metadata.simTime
        var frame = restored
        for _ in 0..<4 {
            t += dt
            frame = try world.stepOwned(realElapsed: dt, obstacles: obstacles(t), commands: [], substepsPerFrame: substeps)
        }
        #expect(frame.metadata.balloons.count == 6, "the saved queued birth is born exactly once")
        #expect(!world.hasPendingBirths)
        #expect(Array(frame.metadata.balloons.prefix(5).map(\.id)) == saved.frame.metadata.balloons.map(\.id))
    }
}
