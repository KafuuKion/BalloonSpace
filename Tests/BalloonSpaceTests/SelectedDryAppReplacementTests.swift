import Foundation
import XCTest
import BalloonCore
@testable import BalloonSpace

#if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
final class SelectedDryAppReplacementTests: XCTestCase {
    private struct Fixture {
        let settings: AppSettings
        let selection: NC7OrdinaryWorldConstruction.Selection
        let obstacles: ObstacleSnapshot
        let world: PhysicsWorld
        let archive: WorldPersistence.SavedWorld
    }
    private func fixture() throws -> Fixture {
        let base = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"]))
        let recipe = try LocalNeckMaterialRecipe.prepare(
            indexData: Data(contentsOf: base.appendingPathComponent("NC7/accepted-index.json")),
            resourceData: Data(contentsOf: base.appendingPathComponent("NC7/assets/round.nc7geometry.json")),
            family: "round", policy: .current1xSingleBodyV1)
        var settings = NC7StableValidation.defaults()
        settings.gravity = 0; settings.softness = 50; settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false
        settings.overInflationRecoveryEnabled = false; settings = settings.clamped()
        let physics = NC7AppliedSettings(settings: settings).physics
        let world = PhysicsWorld(settings: physics, rng: RandomSource(seed: 7),
            birthMaterialPolicies: [.round: .authenticatedLocalNeck(recipe)], selectedDryReferenceBirths: true,
            selectedEmptyExperimentPolicy: .completionInstantaneous, selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 6, height: 4))], windows: [])
        let snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: [
            .registerMesh(recipe.sourceBoundAsset),
            .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: 2, replaceAll: false)),
            .positionedBirth(shape: .round, color: .ice, placement: .init(position: .init(x: 1, y: 2), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1)),
            .positionedBirth(shape: .round, color: .ice, placement: .init(position: .init(x: 2, y: 2), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1)),
            .ordinaryCommandFence(revision: 1)], captureSelectedDryCold: true)
        var archive = try WorldPersistence.savedForOrdinaryCapture(from: snapshot)
        archive.connections = [.init(kind: "rubberBandBalloon", indexA: 0, indexB: 1)]
        let selection = NC7OrdinaryWorldConstruction.Selection(familyAssets: [recipe.sourceBoundAsset],
            holeAssets: [], policies: [.round: .authenticatedLocalNeck(recipe)])
        return .init(settings: settings, selection: selection, obstacles: obstacles, world: world, archive: archive)
    }
    private func prepare(_ f: Fixture, archive: WorldPersistence.SavedWorld? = nil,
                         joined: Bool = true) throws -> SelectedDryAppReplacement.Prepared {
        try SelectedDryAppReplacement.prepare(archive: archive ?? f.archive, settings: f.settings,
            selection: f.selection, obstacles: f.obstacles, rng: RandomSource(seed: 9), producerJoined: joined,
            emptyPolicy: .completionInstantaneous, onsetPolicy: .quinticCompensatedFromEmpty)
    }
    func testWholeReplacementAdmittedBeforeSingleInstallCallback() throws {
        let f = try fixture()
        var active = f.world, installs = 0
        try SelectedDryAppReplacement.transaction(prepare: { try prepare(f) }, install: { result in
            XCTAssertTrue(result.admission.canCommit)
            XCTAssertEqual(result.core.snapshot.connections.count, 1)
            XCTAssertEqual(result.archive.version, 3)
            XCTAssertTrue(active === f.world)
            active = result.core.world; installs += 1
        })
        XCTAssertEqual(installs, 1); XCTAssertFalse(active === f.world)
        XCTAssertEqual(f.world.balloonCount, 2)
    }
    func testMalformedLastBodyRetainsActiveWorldAndNeverInstalls() throws {
        let f = try fixture()
        var broken = f.archive; broken.balloons[1].selectedDryColdPayloadJSON = Data("{}".utf8)
        let active = f.world; var installed = false
        XCTAssertThrowsError(try SelectedDryAppReplacement.transaction(prepare: { try prepare(f, archive: broken) },
            install: { _ in installed = true }))
        XCTAssertFalse(installed); XCTAssertTrue(active === f.world)
        XCTAssertNil(f.world.firstProvenanceFrameFailure)
    }
    func testUnjoinedProducerAndInvalidLastLinkNeverInstall() throws {
        let f = try fixture(); var installed = false
        XCTAssertThrowsError(try SelectedDryAppReplacement.transaction(prepare: { try prepare(f, joined: false) },
            install: { _ in installed = true }))
        var bad = f.archive
        bad.connections.append(.init(kind: "rubberBandBalloon", indexA: 0, indexB: 200))
        XCTAssertThrowsError(try SelectedDryAppReplacement.transaction(prepare: { try prepare(f, archive: bad) },
            install: { _ in installed = true }))
        XCTAssertFalse(installed); XCTAssertNil(f.world.firstProvenanceFrameFailure)
    }
    func testRealPreparedCandidateCannotInstallAfterJoinedContextChanges() throws {
        let f = try fixture()
        let expected = SelectedDryAppInstallGate.Context(worldIdentity: ObjectIdentifier(f.world),
            epoch: f.world.ordinaryWorldEpoch, publication: 1, generation: 4,
            settings: f.settings, obstacles: f.obstacles, producerJoined: true, blocked: false)
        var current = expected
        let original = f.world
        var active = original, installed = false
        XCTAssertThrowsError(try SelectedDryAppInstallGate.perform(expected: expected, current: { current }, prepare: {
            let candidate = try prepare(f)
            XCTAssertTrue(candidate.admission.canCommit)
            current.generation += 1
            return candidate
        }, validateCandidate: { candidate in
            XCTAssertTrue(SelectedDryAppBridge.settingsMatch(candidate.core.snapshot,
                physics: NC7AppliedSettings(settings: candidate.settings).physics))
        }, install: { candidate in active = candidate.core.world; installed = true }))
        XCTAssertFalse(installed); XCTAssertTrue(active === original)
        XCTAssertNil(original.firstProvenanceFrameFailure)
    }

}
#endif
