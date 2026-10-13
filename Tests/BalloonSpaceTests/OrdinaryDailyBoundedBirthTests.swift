import Foundation
import XCTest
@testable import BalloonCore
@testable import BalloonSpace

#if DEBUG && BALLOON_NC7_ORDINARY_FAMILY_EXTENSION && BALLOON_NC7_ORDINARY_APP_CANDIDATE && BALLOON_NC7_LEGACY_GEOMETRY_BACKPORT && BALLOONSPACE_LEGACY_RELEASE && BALLOONSPACE_NC7_ORDINARY1X_DAILY
/// Pure startup-validator and real ordinary birth gate. No AppDelegate/window,
/// UserDefaults, persistent checkpoint, renderer or post-birth trajectory is run.
final class OrdinaryDailyBoundedBirthTests: XCTestCase {
    func testPreparedSelectionFeedsInitialAndReplacementWorldsAndDistinctIdentity() throws {
        let root = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"]))
        let prepared = try NC7OrdinaryWorldConstruction.prepareDaily(resources: root)
        let families = Set(["round", "heart", "bunny", "rabbit-cookie", "notes"])
        XCTAssertEqual(Set(prepared.familyAssets.map(\.shape)), families)
        XCTAssertEqual(prepared.holeAssets.map(\.shape), ["donut", "treble"])
        XCTAssertNil(prepared.policies[.donut]); XCTAssertNil(prepared.policies[.treble])
        XCTAssertTrue(NC7OrdinaryAppCandidate.preparedWorldSelection.policies.isEmpty)
        let (material, _) = try NC7StableCheckpoint.makeContract(resources: root, assets: prepared.familyAssets, materialEnabled: true)
        let (ordinary, _) = try NC7StableCheckpoint.makeContract(resources: root, assets: prepared.familyAssets, materialEnabled: false)
        XCTAssertNotEqual(try CandidateDigest.canonical(material), try CandidateDigest.canonical(ordinary))
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        XCTAssertEqual(Set(prepared.policies.keys.map(\.rawValue)), families)
        for asset in prepared.familyAssets {
            guard let shape = BalloonShape(rawValue: asset.shape),
                  case let .authenticatedLocalNeck(recipe)? = prepared.policies[shape] else {
                return XCTFail("Missing authenticated family recipe")
            }
            XCTAssertEqual(recipe.sourceBoundAsset, asset)
        }
        #else
        XCTAssertTrue(prepared.policies.isEmpty)
        #endif
        var settings = PhysicsSettings()
        settings.gravity = 0; settings.softness = 50
        settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0; settings.globalSizeScale = 1; settings.shapeSizeScale = [:]
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [.init(id: 1,
            frame: .init(x: 0, y: 0, width: 4, height: 4))], windows: [])
        // Both App construction sites call this exact seam with the same prepared selection.
        for world in [NC7OrdinaryWorldConstruction.makeWorld(settings: settings, rng: RandomSource(seed: 7), selection: prepared),
                      NC7OrdinaryWorldConstruction.makeWorld(settings: settings, rng: RandomSource(seed: 7), selection: prepared)] {
            var commands = prepared.assets.map { WorldCommand.registerMesh($0) }
            commands.append(.setNextGas(species: .air))
            commands.append(.ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: 5, replaceAll: false)))
            for asset in prepared.familyAssets {
                commands.append(.positionedBirth(shape: try XCTUnwrap(BalloonShape(rawValue: asset.shape)), color: .ice,
                    placement: .init(position: .init(x: 2, y: 2), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1)))
            }
            commands.append(.ordinaryCommandFence(revision: 1))
            var snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands)
            // Preserve the ordinary two-birth frame budget; drain the five-family batch without evolution.
            for _ in 0..<3 {
                if snapshot.ordinaryBirthProgress?.phase == .succeeded { break }
                snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: [])
            }
            XCTAssertEqual(Set(snapshot.balloons.map { $0.shape.rawValue }), families)
            XCTAssertEqual(snapshot.ordinaryBirthProgress?.phase, .succeeded)
            for balloon in snapshot.balloons {
                #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
                XCTAssertEqual(balloon.ordinaryMaterialArchive?.family, balloon.shape.rawValue)
                #else
                XCTAssertNil(balloon.ordinaryMaterialArchive)
                #endif
            }
        }
    }

    func testDailyHoleSelectionIgnoresExtraMeshFile() throws {
        let root = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"]))
        let owned = FileManager.default.temporaryDirectory.appendingPathComponent("closed-holes-" + UUID().uuidString)
        for pin in NC7Ordinary1xDailyEntry.pinnedResources {
            let destination = owned.appendingPathComponent(pin.path)
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: root.appendingPathComponent(pin.path), to: destination)
        }
        try FileManager.default.copyItem(at: root.appendingPathComponent("meshes/donut.balloonmesh"),
            to: owned.appendingPathComponent("meshes/unselected.balloonmesh"))
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: owned)
        XCTAssertEqual(selection.assets.count, 7)
        XCTAssertEqual(selection.holeAssets.map(\.shape), ["donut", "treble"])
    }

    func testAuthenticatedResourcesDailyValidationAndOneBirthWithPrewarmFailure() throws {
        let env = ProcessInfo.processInfo.environment
        let root = URL(fileURLWithPath: try XCTUnwrap(env["ORDINARY_BOUNDED_RESOURCES"]))
        XCTAssertTrue(NC7Ordinary1xDailyEntry.compiled)
        XCTAssertTrue(try NC7Ordinary1xDailyEntry.validate(
            arguments: [NC7Ordinary1xDailyEntry.executableName],
            bundleID: NC7Ordinary1xDailyEntry.bundleIdentifier,
            executable: NC7Ordinary1xDailyEntry.executableName))
        XCTAssertThrowsError(try NC7Ordinary1xDailyEntry.validate(
            arguments: [NC7Ordinary1xDailyEntry.executableName, "--world2"],
            bundleID: NC7Ordinary1xDailyEntry.bundleIdentifier,
            executable: NC7Ordinary1xDailyEntry.executableName)) { error in
            XCTAssertTrue(error is NC7OrdinaryAppCandidate.Failure)
            XCTAssertEqual(String(describing: error), "The ordinary1x daily profile refuses candidate, World2, liquid and unknown launch options.")
        }
        try NC7Ordinary1xDailyEntry.validateResourceSet(at: root)
        XCTAssertEqual(NC7Ordinary1xDailyEntry.pinnedResources.count, 8)
        let assets = try NC7OrdinaryAppCandidate.loadFamilyAssets(at: root.appendingPathComponent("NC7"))
        XCTAssertEqual(Set(assets.map(\.shape)), Set(["round", "heart", "bunny", "rabbit-cookie", "notes"]))
        let asset = try XCTUnwrap(assets.first { $0.shape == "round" })
        XCTAssertTrue(asset.usesNC7OrdinaryExactBoundary)
        // A corrupted first required resource must refuse before any World exists.
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("ordinary360-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary.appendingPathComponent("NC7"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        var corrupt = try Data(contentsOf: root.appendingPathComponent("NC7/accepted-index.json"))
        XCTAssertFalse(corrupt.isEmpty); corrupt[0] ^= 1
        try corrupt.write(to: temporary.appendingPathComponent("NC7/accepted-index.json"), options: .withoutOverwriting)
        XCTAssertThrowsError(try NC7Ordinary1xDailyEntry.validateResourceSet(at: temporary)) { error in
            XCTAssertTrue(error is NC7OrdinaryAppCandidate.Failure)
            XCTAssertEqual(String(describing: error), "Fixed daily resource identity mismatch: NC7/accepted-index.json")
        }
        var settings = PhysicsSettings()
        settings.gravity = 0; settings.softness = 50
        settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        settings.shapeSizeScale = [:]; settings.globalSizeScale = 1
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1,
            frame: BoardRect(x: 0, y: 0, width: 4, height: 4))], windows: [])
        let commands: [WorldCommand] = [
            .registerMesh(asset), .setNextGas(species: .air),
            .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: 1, replaceAll: false)),
            .positionedBirth(shape: .round, color: .ice, placement: .init(position: .init(x: 2, y: 2),
                layer: .normal, neckSoftnessDefault: 50, sizeScale: 1)),
            .ordinaryCommandFence(revision: 1)]
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        world.provenanceFailureInjector = { _, _ in nil }
        // Zero elapsed suppresses World evolution, not the original four birth prewarms.
        let snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        let progress = try XCTUnwrap(snapshot.ordinaryBirthProgress)
        XCTAssertEqual(progress.phase, .succeeded)
        XCTAssertEqual(progress.results.count, 1)
        XCTAssertEqual(snapshot.balloons.count, 1)
        let born = try XCTUnwrap(snapshot.balloons.first)
        let result = try XCTUnwrap(progress.results.first)
        XCTAssertEqual(result.id, born.id)
        XCTAssertEqual(born.shape, .round)
        XCTAssertEqual(asset.vertexCount, 166)
        XCTAssertEqual(born.vertices.count, asset.vertexCount)
        XCTAssertEqual(born.loopSizes, asset.loops.map(\.count))
        XCTAssertTrue(born.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        XCTAssertEqual(snapshot.simTime, 0)
        XCTAssertNil(world.firstProvenanceFrameFailure)
        let prewarm = world.provenancePhaseEvents.filter { $0.hasPrefix("spawn_prewarm_") }
        XCTAssertEqual(prewarm, ["spawn_prewarm_0", "spawn_prewarm_1", "spawn_prewarm_2", "spawn_prewarm_3"])
        let failed = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        failed.provenanceFailureInjector = { phase, _ in phase == "spawn_prewarm_0" ? "ordinary360_injected_prewarm_refusal" : nil }
        var observed: WorldStepFailure?
        do {
            _ = try failed.step(realElapsed: 0, obstacles: obstacles, commands: commands)
            XCTFail("Injected prewarm refusal returned an accepted World snapshot")
        } catch let error as WorldStepFailure { observed = error }
        let failure = try XCTUnwrap(observed)
        XCTAssertEqual(failure.phase, "spawn_prewarm_0")
        XCTAssertEqual(failure.reason, "ordinary360_injected_prewarm_refusal")
        XCTAssertEqual(failure.completedGlobalSubsteps, 0)
        XCTAssertEqual(failure.publishedTime, 0)
        XCTAssertTrue(failure.diagnosticSnapshot.balloons.isEmpty)
        XCTAssertNotNil(failed.firstProvenanceFrameFailure)
        // Sticky fail-stop, not whole-batch rollback; the diagnostic snapshot is not accepted output.
        do {
            _ = try failed.step(realElapsed: 0, obstacles: obstacles, commands: [])
            XCTFail("Failed World unexpectedly resumed")
        } catch let error as WorldStepFailure {
            XCTAssertEqual(error.attemptedFrame, failure.attemptedFrame)
            XCTAssertEqual(error.reason, failure.reason)
        }
        let evidence: [String: Any] = ["schema": "ordinary360-bounded-birth/1",
            "startupCoverage": "pure validator with supplied dedicated identity; no real process launch",
            "resources": 8, "loadedFamilies": assets.map(\.shape).sorted(),
            "successfulBirths": snapshot.balloons.count, "prewarmEvents": prewarm,
            "observedShape": born.shape.rawValue, "observedVertices": born.vertices.count,
            "observedLoopSizes": born.loopSizes,
            "finiteSnapshotCoordinates": born.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite },
            "postBirthWorldSubsteps": 0, "injectedFailure": failure.reason,
            "failureContract": "FAILED_PARTIAL_PROGRESS; no accepted World frame; no peer rollback claim"]
        let data = try JSONSerialization.data(withJSONObject: evidence, options: [.sortedKeys])
        XCTAssertLessThan(data.count, 16 * 1024)
        print("ORDINARY360_BIRTH_GATE=" + String(decoding: data, as: UTF8.self))
    }
}
#endif
