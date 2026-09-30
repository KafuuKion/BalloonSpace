import Foundation
import Darwin
import XCTest
import BalloonCore
@testable import BalloonSpace

final class StartupRecoveryTests: XCTestCase {
    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }
    private func asset(_ shape: BalloonShape) throws -> BalloonMeshAsset {
        try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\(shape.rawValue).balloonmesh")))
    }
    private func command(_ saved: WorldPersistence.SavedBalloon, position: Vector2, layer: BalloonLayer) -> WorldCommand {
        .restoreBalloon(shape: BalloonShape(rawValue: saved.shape)!, color: saved.color, position: position, fill: saved.fill, species: saved.species, tied: saved.tied, autoInflating: saved.autoInflating, layer: layer, decor: saved.decor ?? .none, layerIsExplicit: saved.layerIsExplicit ?? false, retreatDisabled: saved.retreatDisabled ?? false, neckSoftnessOverride: saved.neckSoftnessOverride, neckSoftnessDefault: saved.neckSoftnessDefault ?? 50, sizeScale: saved.sizeScale ?? 1, sizeMultiplier: saved.sizeMultiplier ?? 1)
    }

    func testArchiveUsesResolvedPlacementAndPreservesMixture() throws {
        let round = try asset(.round)
        let balloon = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 50, y: -50, fill: 1, species: .air, tied: true, autoInflating: false, layer: "normal", gasComposition: [.init(speciesID: "air", moleFraction: 0.75), .init(speciesID: "helium", moleFraction: 0.25)])
        let archive = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [balloon], connections: [], nextGasSpeciesID: "helium")
        let candidate = World2BackendCandidate(assets: [round], settings: PhysicsSettings(), initialArchive: archive)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2, height: 2))
        let obstacles = ObstacleSnapshot(displays: [display], windows: [.init(id: 9, frame: display.frame)])
        let position = Vector2(x: 0.6, y: 0.8)
        let result = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [command(balloon, position: position, layer: .behind)], obstacles: obstacles, discontinuity: false)
        guard case let .frame(_, snapshot) = result else { return XCTFail(candidate.fallbackReason ?? "missing restored frame") }
        XCTAssertEqual(snapshot.balloons.count, 1)
        XCTAssertEqual(snapshot.balloons[0].layer, .behind)
        XCTAssertEqual(Double(snapshot.balloons[0].centroid.x), position.x, accuracy: 1e-6)
        XCTAssertEqual(Double(snapshot.balloons[0].centroid.y), position.y, accuracy: 1e-6)
        XCTAssertEqual(try candidate.archive().balloons[0].gasComposition?.map(\.speciesID), ["air", "helium"])
    }

    func testRejectedFrameKeepsCommittedBodiesForCorrectedInput() throws {
        let candidate = World2BackendCandidate(assets: [try asset(.round)], settings: PhysicsSettings())
        guard case .frame = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [.addBalloon(shape: .round, color: .ice, count: 1)], obstacles: .empty, discontinuity: false) else { return XCTFail("birth failed") }
        let saved = try candidate.archive()
        guard case .fellBack = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [.connect(idA: 1, idB: 99)], obstacles: .empty, discontinuity: false) else { return XCTFail("invalid command must be rejected") }
        XCTAssertEqual(try candidate.archive().balloons.map(\.x), saved.balloons.map(\.x))
        guard case let .frame(_, snapshot) = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [], obstacles: .empty, discontinuity: false) else { return XCTFail("last valid scene was destroyed") }
        XCTAssertEqual(snapshot.balloons.map(\.id), [1])
        XCTAssertNil(candidate.fallbackReason)
    }

    func testSystemPauseMayArriveBeforeStartupRestoration() throws {
        let round = try asset(.round)
        let balloon = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 0, y: 0, fill: 1, species: .air, tied: true, autoInflating: false, layer: "normal")
        let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [balloon], connections: [])
        let candidate = World2BackendCandidate(assets: [round], settings: PhysicsSettings(), initialArchive: saved)
        guard case .inactive = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [.pause], obstacles: .empty, discontinuity: false) else { return XCTFail("system pause must wait with the archive") }
        XCTAssertTrue(candidate.isWaitingForInitialArchive)
        let result = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [command(balloon, position: .zero, layer: .normal)], obstacles: .empty, discontinuity: false)
        guard case let .frame(_, snapshot) = result else { return XCTFail("archive did not restore after pause") }
        XCTAssertTrue(snapshot.isPaused)
    }

    func testStartupGlobalCommandsAreValidatedAndReplayedInOrder() throws {
        let round = try asset(.round)
        let balloon = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 0, y: 0, fill: 1, species: .air, tied: true, autoInflating: false, layer: "normal")
        let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [balloon], connections: [], nextGasSpeciesID: "air")
        let candidate = World2BackendCandidate(assets: [round], settings: PhysicsSettings(), initialArchive: saved)
        var settings = PhysicsSettings()
        settings.softness = 31
        guard case .inactive = candidate.step(realElapsed: 0, maxSubsteps: 4,
            commands: [.registerMesh(round), .applySettings(settings), .setNextGas(species: .helium), .pause, .setOverloaded(true)],
            obstacles: .empty, discontinuity: false) else { return XCTFail(candidate.fallbackReason ?? "global commands must defer") }
        guard case .inactive = candidate.step(realElapsed: 0, maxSubsteps: 4,
            commands: [.setNextGas(species: .hydrogen), .resume, .setOverloaded(false)],
            obstacles: .empty, discontinuity: false) else { return XCTFail("second global batch must defer") }
        guard case let .frame(_, snapshot) = candidate.step(realElapsed: 0, maxSubsteps: 4,
            commands: [command(balloon, position: .zero, layer: .normal)],
            obstacles: .empty, discontinuity: false) else { return XCTFail(candidate.fallbackReason ?? "restore failed") }
        XCTAssertFalse(snapshot.isPaused)
        XCTAssertEqual(try candidate.archive().nextGasSpeciesID, "hydrogen")
        // An empty subsequent batch must not replay the prior pause or overwrite the gas selection.
        guard case let .frame(_, resumed) = candidate.step(realElapsed: 0, maxSubsteps: 4,
            commands: [.resume, .setNextGas(species: .air)], obstacles: .empty, discontinuity: false) else { return XCTFail("resume failed") }
        XCTAssertFalse(resumed.isPaused)
        guard case .frame = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [], obstacles: .empty, discontinuity: false) else { return XCTFail("follow-up failed") }
        XCTAssertEqual(try candidate.archive().nextGasSpeciesID, "air")
    }

    func testRejectedStartupCommandsDoNotPoisonArchiveOrDiscardQueuedGlobals() throws {
        let balloon = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 0, y: 0, fill: 1, species: .air, tied: true, autoInflating: false, layer: "normal")
        let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [balloon], connections: [])
        let candidate = World2BackendCandidate(assets: [try asset(.round)], settings: PhysicsSettings(), initialArchive: saved)
        guard case .inactive = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [.pause, .setNextGas(species: .helium)], obstacles: .empty, discontinuity: false) else { return XCTFail("queue failed") }
        var invalidSettings = PhysicsSettings()
        invalidSettings.gravity = Double.nan
        let badBatches: [[WorldCommand]] = [
            [.resume, .addBalloon(shape: .round, color: .ice, count: 1)],
            [.resume, .applySettings(invalidSettings)],
            [.resume, .setNextGas(species: .liquidWater)],
            [.restoreBalloon(shape: .heart, color: .ice, position: .zero, fill: 1, species: .air, tied: true, autoInflating: false, layer: .normal)]
        ]
        for commands in badBatches {
            guard case .fellBack = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: commands, obstacles: .empty, discontinuity: false) else { return XCTFail("invalid batch must reject") }
            XCTAssertTrue(candidate.isWaitingForInitialArchive)
        }
        guard case let .frame(_, snapshot) = candidate.step(realElapsed: 0, maxSubsteps: 4,
            commands: [command(balloon, position: .zero, layer: .normal)], obstacles: .empty, discontinuity: false) else { return XCTFail(candidate.fallbackReason ?? "archive was poisoned") }
        XCTAssertEqual(snapshot.balloons.count, 1)
        XCTAssertTrue(snapshot.isPaused)
        XCTAssertEqual(try candidate.archive().nextGasSpeciesID, "helium")
        XCTAssertNil(candidate.fallbackReason)
    }

    func testEmptyArchiveRestoresNextGasBeforeNewBirth() throws {
        for gas in [GasSpecies.air, .helium, .hydrogen, .carbonDioxide] {
            let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [], connections: [], nextGasSpeciesID: gas.rawValue)
            let candidate = World2BackendCandidate(assets: [try asset(.round)], settings: PhysicsSettings(), initialArchive: saved)
            guard case .frame = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [], obstacles: .empty, discontinuity: false) else { return XCTFail(candidate.fallbackReason ?? "empty archive failed") }
            XCTAssertEqual(try candidate.archive().nextGasSpeciesID, gas.rawValue)
            guard case .frame = candidate.step(realElapsed: 0, maxSubsteps: 4,
                commands: [.addBalloon(shape: .round, color: .ice, count: 1)], obstacles: .empty, discontinuity: false) else { return XCTFail("birth failed") }
            XCTAssertEqual(try candidate.archive().nextGasSpeciesID, gas.rawValue)
            XCTAssertEqual(try candidate.archive().balloons.first?.species, gas)
        }
    }

    func testInvalidEmptyArchiveNextGasCannotBecomeCleanScene() throws {
        for gasID in ["removed-custom-gas", "liquidWater"] {
            let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [], connections: [], nextGasSpeciesID: gasID)
            let candidate = World2BackendCandidate(assets: [try asset(.round)], settings: PhysicsSettings(), initialArchive: saved)
            guard case let .fellBack(reason) = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [], obstacles: .empty, discontinuity: false) else { return XCTFail("invalid empty archive must reject") }
            XCTAssertTrue(reason.contains("startup archive rejected"))
            XCTAssertFalse(candidate.isWaitingForInitialArchive)
            guard case .fellBack = candidate.step(realElapsed: 0, maxSubsteps: 4,
                commands: [.addBalloon(shape: .round, color: .ice, count: 1)], obstacles: .empty, discontinuity: false) else { return XCTFail("invalid archive must remain rejected") }
            XCTAssertThrowsError(try candidate.archive())
        }
    }

    func testUniformGasSettingsKeepStoredChoicesAndAllowLaterPhysicsUpdates() throws {
        var original = PhysicsSettings()
        original.inflatePlacement = .cursor
        original.deflatePlacement = .cursor
        original.softness = 23
        original.gravity = 0
        original.singlePuffSmoothingDuration = 0
        let mapped = World2BackendCandidate.uniformGasSettings(original)
        XCTAssertEqual(original.inflatePlacement, .cursor)
        XCTAssertEqual(original.deflatePlacement, .cursor)
        XCTAssertEqual(mapped.inflatePlacement, .nozzle)
        XCTAssertEqual(mapped.deflatePlacement, .nozzleRemove)
        XCTAssertEqual(mapped.autoInflatePlacement, .nozzle)
        XCTAssertEqual(mapped.softness, 23)
        let candidate = World2BackendCandidate(assets: [try asset(.round)], settings: mapped)
        guard case .frame = candidate.step(realElapsed: 0, maxSubsteps: 4,
            commands: [.addBalloon(shape: .round, color: .ice, count: 1)], obstacles: .empty,
            discontinuity: false) else { return XCTFail("mapped startup settings were rejected") }
        original.softness = 31
        guard case .frame = candidate.step(realElapsed: 1.0 / 240, maxSubsteps: 4,
            commands: [.applySettings(World2BackendCandidate.uniformGasSettings(original)),
                       .setNextGas(species: .helium), .inflate(id: 1, mode: .once, cursor: .zero)],
            obstacles: .empty, discontinuity: false) else {
            return XCTFail("later settings or finite cursor compatibility stalled: \(candidate.fallbackReason ?? "unknown")")
        }
        XCTAssertEqual(try candidate.archive().balloons[0].gasComposition?.map(\.speciesID), ["air", "helium"])
        XCTAssertEqual(original.inflatePlacement, .cursor)
    }

    func testStartupArchiveLimitAndShapePolicyKeepSurvivingConnections() throws {
        let balloon = WorldPersistence.SavedBalloon(shape: "bunny", color: .ice, x: 0, y: 0, fill: 1, species: .air, tied: true, autoInflating: false, layer: "normal", gasComposition: [.init(speciesID: "air", moleFraction: 0.8), .init(speciesID: "helium", moleFraction: 0.2)])
        let original = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [balloon, balloon, balloon], connections: [.init(kind: "rubberBandBalloon", indexA: 0, indexB: 1), .init(kind: "rubberBandBalloon", indexA: 1, indexB: 2), .init(kind: "sharedNozzle", indexA: 0, indexB: 2, memberIndices: [0, 1, 2])], nextGasSpeciesID: "helium")
        let prepared = WorldPersistence.startupArchive(from: original, available: [.round], colors: [.ice], limit: 2)
        XCTAssertEqual(prepared.balloons.map(\.shape), ["round", "round"])
        XCTAssertEqual(prepared.balloons[0].gasComposition, original.balloons[0].gasComposition)
        XCTAssertEqual(prepared.connections.count, 2)
        XCTAssertEqual(prepared.connections[1].memberIndices, [0, 1])
        XCTAssertEqual(prepared.nextGasSpeciesID, "helium")
        XCTAssertTrue(WorldPersistence.startupArchive(from: original, available: [.round], colors: [.ice], limit: 0).balloons.isEmpty)
    }

    func testRejectedArchiveRetainsMixtureInsteadOfPublishingCleanSingleGas() throws {
        let balloon = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 0, y: 0, fill: 1, species: .air, tied: true, autoInflating: false, layer: "normal", gasComposition: [.init(speciesID: "air", moleFraction: 0.8), .init(speciesID: "removed-custom-gas", moleFraction: 0.2)])
        let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [balloon], connections: [])
        let candidate = World2BackendCandidate(assets: [try asset(.round)], settings: PhysicsSettings(), initialArchive: saved)
        let result = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [command(balloon, position: .zero, layer: .normal)], obstacles: .empty, discontinuity: false)
        guard case let .fellBack(reason) = result else { return XCTFail("invalid mixed archive must not publish a clean single-gas scene") }
        XCTAssertTrue(reason.contains("startup archive rejected"))
        XCTAssertThrowsError(try candidate.archive())
        guard case .fellBack = candidate.step(realElapsed: 0, maxSubsteps: 4,
            commands: [.addBalloon(shape: .round, color: .ice, count: 1)], obstacles: .empty,
            discontinuity: false) else { return XCTFail("a later add must not discard the rejected archive") }
        XCTAssertThrowsError(try candidate.archive())
    }

    /// Explicit reproduction against the archived local settings and world. Routine tests never read personal data.
    func testArchivedStartupProfileWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["BALLOON_STARTUP_PROFILE"] == "1" else { throw XCTSkip("explicit startup profile") }
        var qos = QOS_CLASS_UNSPECIFIED
        _ = pthread_get_qos_class_np(pthread_self(), &qos, nil)
        print("startup-profile activeCPUs=\(ProcessInfo.processInfo.activeProcessorCount) thermalState=\(ProcessInfo.processInfo.thermalState.rawValue) qos=\(qos.rawValue)")
        let directory = root.appendingPathComponent("data/investigations/startup-2026-09-30")
        let envelope = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("baseline-settings.json"))) as! [String: Any]
        let settingsDirectory = directory.appendingPathComponent("profile-settings")
        try FileManager.default.createDirectory(at: settingsDirectory, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: envelope["result"]!).write(to: settingsDirectory.appendingPathComponent("settings.json"))
        var settings = SettingsStore(directory: settingsDirectory).physicsSettings
        settings.inflatePlacement = .nozzle
        settings.deflatePlacement = .nozzleRemove
        settings.autoInflatePlacement = .nozzle
        let archive = try JSONDecoder().decode(WorldPersistence.SavedWorld.self, from: Data(contentsOf: directory.appendingPathComponent("baseline-world.json")))
        let assets = try BalloonShape.allCases.map { try asset($0) }
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3.3203, height: 2.1592))
        let obstacles = ObstacleSnapshot(displays: [display], windows: [.init(id: 9, frame: display.frame)])
        // Nil means a new appearance in the product tracker. A stationary tracked window keeps its history.
        let stationaryObstacles = ObstacleSnapshot(displays: [display], windows: [.init(id: 9, frame: display.frame, previousFrame: display.frame)])
        print("startup-profile windowHistory=first-appearance-then-static")
        var occupied: [BoardRect] = []
        let commands = archive.balloons.enumerated().map { index, balloon -> WorldCommand in
            let bounds = StartupPlacement.assetBounds(asset: assets.first { $0.shape == balloon.shape }!, sizeScale: balloon.sizeScale ?? 1)
            let placement = StartupPlacement.choose(bounds: bounds, preferred: Vector2(x: balloon.x, y: balloon.y), layer: BalloonLayer(rawValue: balloon.layer)!, layerIsExplicit: balloon.layerIsExplicit ?? false, retreatDisabled: balloon.retreatDisabled ?? false, displays: [display], windows: obstacles.windows, occupied: occupied, index: index)
            occupied.append(BoardRect(x: bounds.x + placement.position.x, y: bounds.y + placement.position.y, width: bounds.width, height: bounds.height))
            return command(balloon, position: placement.position, layer: placement.layer)
        }
        let environment = ProcessInfo.processInfo.environment
        let workers = Int(environment["BALLOON_STARTUP_PROFILE_WORKERS"] ?? "1") ?? 1
        let frames = Int(environment["BALLOON_STARTUP_PROFILE_FRAMES"] ?? "120") ?? 120
        XCTAssertTrue((1...8).contains(workers) && frames > 0)
        let candidate = World2BackendCandidate(assets: assets, settings: settings, connectionTuning: World2BackendCandidate.defaultConnectionTuning, initialArchive: archive, islandParallelism: workers)
        let output = directory.appendingPathComponent(environment["BALLOON_STARTUP_PROFILE_OUTPUT"] ?? "startup-profile.csv")
        try "frame,wall_ms,solver_ms,world_time,balloons,sleeping_balloons,max_boundary_speed_m_s,max_particle_speed_m_s,max_displacement_speed_m_s,quiet_seconds_by_id,blocked_masks_by_id,component_masks_by_id,component_ids,converged_by_id,pending_wake_by_id,island_solve_count,max_solved_island_bodies,max_final_awake_islands\n".write(to: output, atomically: true, encoding: .utf8)
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        try handle.seekToEnd()
        for frame in 0..<frames {
            let start = ProcessInfo.processInfo.systemUptime
            let result = candidate.step(realElapsed: 1.0 / 60, maxSubsteps: 4, commands: frame == 0 ? commands : [], obstacles: frame == 0 ? obstacles : stationaryObstacles, discontinuity: false)
            guard case let .frame(physicalFrame, snapshot) = result else { return XCTFail("frame=\(frame) \(candidate.fallbackReason ?? "no frame")") }
            _ = try candidate.archive()
            let wall = (ProcessInfo.processInfo.systemUptime - start) * 1000
            let speed = physicalFrame.bodies.flatMap(\.boundaryVelocities).map { sqrt($0.x * $0.x + $0.y * $0.y) }.max() ?? 0
            let eligibility = candidate.balloonSleepDiagnostics()
            let particleSpeed = eligibility.map(\.maximumParticleSpeed).max() ?? 0
            let displacementSpeed = eligibility.map(\.maximumDisplacementSpeed).max() ?? 0
            let quiet = eligibility.map { "\($0.bodyID):\($0.quietSeconds)" }.joined(separator: "|")
            let masks = eligibility.map { "\($0.bodyID):\($0.blockedReasonMask)" }.joined(separator: "|")
            let componentMasks = eligibility.map { "\($0.bodyID):\($0.componentBlockedReasonMask)" }.joined(separator: "|")
            let components = eligibility.map { "\($0.bodyID):\($0.componentIDs.map(String.init).joined(separator: "+"))" }.joined(separator: "|")
            let convergence = eligibility.map { "\($0.bodyID):\($0.converged)" }.joined(separator: "|")
            let wake = eligibility.map { "\($0.bodyID):\($0.pendingWakeApplied)" }.joined(separator: "|")
            try handle.write(contentsOf: Data("\(frame),\(wall),\(snapshot.stepDuration * 1000),\(snapshot.simTime),\(snapshot.balloons.count),\(physicalFrame.sleepingBodyCount),\(speed),\(particleSpeed),\(displacementSpeed),\(quiet),\(masks),\(componentMasks),\(components),\(convergence),\(wake),\(physicalFrame.islandSolveCount),\(physicalFrame.maximumSolvedIslandBodyCount),\(physicalFrame.maximumFinalAwakeIslandCount)\n".utf8))
            XCTAssertEqual(snapshot.balloons.count, archive.balloons.count)
            XCTAssertEqual(snapshot.simTime, Double(frame + 1) / 60, accuracy: 1e-9)
        }
    }
}
