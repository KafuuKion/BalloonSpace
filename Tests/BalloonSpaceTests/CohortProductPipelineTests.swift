import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2
@testable import BalloonSpace

final class CohortProductPipelineTests: XCTestCase {
    private func asset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }

    // Inspect the actual constructed World, so a requested mode alone cannot pass this bridge check.
    private func enabled(_ scene: World2FixedScene) throws -> Bool {
        let world = try XCTUnwrap(Mirror(reflecting: scene).children.first { $0.label == "world" }?.value as? World)
        return world.configuration.cohortAssemblyParallelism
    }

    private func scene(_ candidate: World2BackendCandidate) throws -> World2FixedScene {
        let stored = try XCTUnwrap(Mirror(reflecting: candidate).children.first { $0.label == "scene" }?.value)
        if let value = stored as? World2FixedScene { return value }
        return try XCTUnwrap(Mirror(reflecting: stored).children.first?.value as? World2FixedScene)
    }

    func testActualSceneAndArchiveRestoreKeepExplicitModeAndCapEightReference() throws {
        let round = try asset()
        var settings = PhysicsSettings(); settings.gravity = 0
        for cap in [1, 2, 4, 8] { for requested in [false, true] {
            let expected = requested && (2...4).contains(cap)
            let original = try World2FixedScene(bodies: [.init(id: 1, asset: round)], settings: settings, assets: [round], islandParallelism: cap, cohortAssemblyParallelism: requested)
            XCTAssertEqual(try enabled(original), expected)
            let saved = try WorldPersistence.saved(from: original)
            let restored = try WorldPersistence.restoredWorld2Scene(from: saved, assets: [round], settings: settings, islandParallelism: cap, cohortAssemblyParallelism: requested)
            XCTAssertEqual(try enabled(restored), expected)
            XCTAssertEqual(try WorldPersistence.saved(from: restored).balloons.map(\.shape), saved.balloons.map(\.shape))
        } }
    }

    func testCandidateCleanBirthAndStartupRestorePassModeToActualWorld() throws {
        let round = try asset()
        var settings = PhysicsSettings(); settings.gravity = 0
        for requested in [false, true] {
            let clean = World2BackendCandidate(assets: [round], settings: settings, islandParallelism: 4, cohortAssemblyParallelism: requested)
            let born = clean.step(realElapsed: 0, maxSubsteps: 4, commands: [.registerMesh(round), .addBalloon(shape: .round, color: .ice, count: 1)], obstacles: .empty, discontinuity: false)
            guard case .frame = born else { XCTFail("Clean product birth must commit"); continue }
            XCTAssertEqual(clean.configuredCohortAssemblyParallelism, requested)
            XCTAssertEqual(try enabled(scene(clean)), requested)

            // Empty archives still take the startup restoration/validator path and retain next-gas state.
            let empty = try World2FixedScene(bodies: [], settings: settings, assets: [round])
            let archive = try WorldPersistence.saved(from: empty)
            let startup = World2BackendCandidate(assets: [round], settings: settings, initialArchive: archive, islandParallelism: 4, cohortAssemblyParallelism: requested)
            let restored = startup.step(realElapsed: 0, maxSubsteps: 4, commands: [.applySettings(settings)], obstacles: .empty, discontinuity: false)
            guard case .frame = restored else { XCTFail("Empty startup archive must commit"); continue }
            XCTAssertEqual(try enabled(scene(startup)), requested)
            XCTAssertNil(startup.fallbackReason)
        }
    }
}
