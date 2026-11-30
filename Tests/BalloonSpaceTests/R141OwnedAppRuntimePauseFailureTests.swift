import XCTest
@testable import BalloonCore
@testable import BalloonSpace

/// R141OwnedAppRuntime: paused selection and recovery after a World failure
/// (foreground test 2026-11-29, steps 2 and 5).
/// The runtime applies a paused selection in a zero-elapsed World step, and its
/// resume rebuilds a failed World from the last checkpoint. These tests run both
/// on the product World route from a saved Heart + Donut session.
/// Inputs: R141_TEST_RESOURCES (an app's Contents/Resources) and R141_TEST_SEED (.bssave).
final class R141OwnedAppRuntimePauseFailureTests: XCTestCase {
    private let dt = 1.0 / 60
    private let substeps = 4
    // Display size the foreground App reported (3.32 x 2.16 m).
    private let scene = ObstacleSnapshot(timestamp: 0,
        displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3.32, height: 2.16))], windows: [])

    private func inputs() throws -> (resources: URL, seed: R141OwnedSession) {
        let environment = ProcessInfo.processInfo.environment
        guard let resources = environment["R141_TEST_RESOURCES"], let seed = environment["R141_TEST_SEED"] else {
            throw XCTSkip("R141_TEST_RESOURCES and R141_TEST_SEED are not set")
        }
        let data = try R141WorldFile.read(URL(fileURLWithPath: seed))
        return (URL(fileURLWithPath: resources, isDirectory: true), try JSONDecoder().decode(R141OwnedSession.self, from: data))
    }

    /// Same construction as the runtime's makeRuntimeWorld and restoreCheckpoint.
    private func makeWorld(settings: PhysicsSettings, resources: URL) throws -> (PhysicsWorld, [BalloonMeshAsset]) {
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: resources)
        let world = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
            birthMaterialPolicies: selection.policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        let hole = resources.appendingPathComponent("R141Owned")
        try world.configureDonutProductPreparation(recipe: NC7DonutProductBirthRecipe.prepare(
            indexData: Data(contentsOf: hole.appendingPathComponent("accepted-index.json")),
            resourceData: Data(contentsOf: hole.appendingPathComponent("donut.nc7geometry.json"))))
        world.transactionalFrames = true
        world.numericalContactMetersPerPixel = 1.0 / 6000.0
        return (world, selection.familyAssets)
    }

    /// The seed session, running (a Core pause from the file is cleared, as the runtime's resume does).
    private func runningSeed() throws -> (PhysicsWorld, OwnedWorldFrame, R141OwnedSession, URL) {
        let (resources, seed) = try inputs()
        let state = try XCTUnwrap(seed.worldState)
        let (world, assets) = try makeWorld(settings: seed.settings, resources: resources)
        let binding = PhysicsWorld.OwnedCheckpointFileBinding(settings: seed.settings, pending: seed.pending,
            shapes: Set((seed.ordinaryResources ?? [:]).keys), tick: seed.tick, simTime: seed.simTime)
        _ = try world.restoreOwnedCheckpoint(state, obstacles: scene, assets: assets, fileBinding: binding)
        var frame = try world.stepOwned(realElapsed: dt, obstacles: scene, commands: [.resume], substepsPerFrame: substeps)
        for _ in 0..<3 { frame = try world.stepOwned(realElapsed: dt, obstacles: scene, commands: [], substepsPerFrame: substeps) }
        return (world, frame, seed, resources)
    }

    private func selected(_ frame: OwnedWorldFrame) -> [BalloonID] {
        frame.metadata.balloons.filter(\.isSelected).map(\.id)
    }

    /// Bit patterns of every physical boundary point and gas scalar.
    private func physicalState(_ frame: OwnedWorldFrame) -> [[UInt64]] {
        frame.metadata.balloons.indices.map { i in
            let b = frame.metadata.balloons[i]
            return [b.totalMoles.bitPattern, b.pressureDeltaPa.bitPattern]
                + frame.physicalBoundary(i).flatMap { [$0.x.bitPattern, $0.y.bitPattern] }
        }
    }

    func testLatestSelectionInBatchWins() {
        XCTAssertNil(R141OwnedAppRuntime.latestSelection(in: [.removeBalloon(id: 3), .grabEnd]))
        XCTAssertEqual(R141OwnedAppRuntime.latestSelection(in: [.selectionChanged(ids: [1]), .removeBalloon(id: 3),
                                                                 .selectionChanged(ids: [2, 4])]), [2, 4])
        XCTAssertEqual(R141OwnedAppRuntime.latestSelection(in: [.selectionChanged(ids: [])]), [])
    }

    /// Step 5: right-click Heart, Esc, then left-click Donut while paused.
    func testPausedSelectionZeroStepChangesOnlySelection() throws {
        let (world, running, _, _) = try runningSeed()
        let heart = try XCTUnwrap(running.metadata.balloons.first { $0.shape == .heart }?.id)
        let donut = try XCTUnwrap(running.metadata.balloons.first { $0.shape == .donut }?.id)
        XCTAssertFalse(world.hasPendingBirths, "the runtime defers a paused selection while births wait")
        let before = physicalState(running)

        let heartFrame = try world.stepOwned(realElapsed: 0, obstacles: scene,
            commands: [.selectionChanged(ids: [heart])], substepsPerFrame: substeps)
        XCTAssertEqual(selected(heartFrame), [heart])
        let donutFrame = try world.stepOwned(realElapsed: 0, obstacles: scene,
            commands: [.selectionChanged(ids: [donut])], substepsPerFrame: substeps)
        XCTAssertEqual(selected(donutFrame), [donut])

        XCTAssertEqual(physicalState(donutFrame), before, "a zero-elapsed step must not move any boundary point")
        XCTAssertEqual(donutFrame.metadata.simTime.bitPattern, running.metadata.simTime.bitPattern)
        XCTAssertEqual(donutFrame.metadata.tick, running.metadata.tick + 2)
        XCTAssertEqual(donutFrame.metadata.balloons.map(\.id), running.metadata.balloons.map(\.id))

        // After resume the World keeps the selection, and time advances again.
        let resumed = try world.stepOwned(realElapsed: dt, obstacles: scene, commands: [.resume], substepsPerFrame: substeps)
        XCTAssertEqual(selected(resumed), [donut])
        XCTAssertGreaterThan(resumed.metadata.simTime, donutFrame.metadata.simTime)
    }

    /// Step 2 recovery: the failed World is left behind; a fresh World from the
    /// last checkpoint continues from the checkpoint state.
    func testFreshWorldFromCheckpointContinuesFromCheckpointState() throws {
        let (world, running, seed, resources) = try runningSeed()
        let checkpoint = try world.captureOwnedCheckpoint()
        var failed = running
        for _ in 0..<10 { failed = try world.stepOwned(realElapsed: dt, obstacles: scene, commands: [], substepsPerFrame: substeps) }
        XCTAssertNotEqual(physicalState(failed), physicalState(running), "the later World must differ from the checkpoint")

        let (fresh, assets) = try makeWorld(settings: seed.settings, resources: resources)
        let restored = try fresh.restoreOwnedCheckpoint(checkpoint, obstacles: scene, assets: assets)
        XCTAssertEqual(restored.metadata.tick, running.metadata.tick)
        XCTAssertEqual(restored.metadata.simTime.bitPattern, running.metadata.simTime.bitPattern)
        XCTAssertEqual(physicalState(restored), physicalState(running))
        var next = restored
        for _ in 0..<5 { next = try fresh.stepOwned(realElapsed: dt, obstacles: scene, commands: [.resume], substepsPerFrame: substeps) }
        XCTAssertEqual(next.metadata.tick, running.metadata.tick + 5)
        XCTAssertNil(fresh.ownedFailure)
    }

    /// Recovery reconciles to the settings the failed session had accepted, not
    /// to the launch settings, so a change made during the session survives.
    func testCheckpointReconcilesToSessionSettings() throws {
        let (resources, seed) = try inputs()
        var current = seed.settings
        current.softness = seed.settings.softness == 50 ? 60 : 50
        XCTAssertFalse(seed.matchesConfiguration(resources: seed.resources, settings: current, reconcileCurrentSettings: false))
        XCTAssertTrue(seed.matchesConfiguration(resources: seed.resources, settings: current, reconcileCurrentSettings: true))
        let (world, _) = try makeWorld(settings: seed.settings, resources: resources)
        let commands = try seed.reconcilingSettings(current, after: [.selectionChanged(ids: [])], in: world)
        guard case .applySettings(let applied)? = commands.last else { return XCTFail("settings were not reapplied") }
        XCTAssertEqual(applied, current)
        XCTAssertEqual(commands.count, 2)
    }
}
