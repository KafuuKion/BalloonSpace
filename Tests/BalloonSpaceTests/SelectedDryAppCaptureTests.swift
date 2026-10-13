import Foundation
import XCTest
import BalloonCore
@testable import BalloonSpace

#if BALLOONSPACE_NC7_ORDINARY1X_DAILY
final class SelectedDryAppCaptureTests: XCTestCase {
    func testLegacyEncodingOmitsSelectedFieldAndVersionRemainsOne() throws {
        let archive = WorldPersistence.SavedWorld(version: 1, savedAt: Date(timeIntervalSince1970: 0),
            balloons: [], connections: [], nextGasSpeciesID: "air")
        let raw = try NC7StableValidation.json(archive)
        let decoded = try NC7StableValidation.decode(raw, as: WorldPersistence.SavedWorld.self)
        XCTAssertEqual(decoded.version, 1)
        XCTAssertEqual(try NC7StableValidation.json(decoded), raw)
        try NC7StableValidation.world(decoded)
    }
    #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    private func snapshot(capture: Bool = true) throws -> WorldSnapshot {
        let root = try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"])
        let base = URL(fileURLWithPath: root)
        let recipe = try LocalNeckMaterialRecipe.prepare(
            indexData: Data(contentsOf: base.appendingPathComponent("NC7/accepted-index.json")),
            resourceData: Data(contentsOf: base.appendingPathComponent("NC7/assets/round.nc7geometry.json")),
            family: "round", policy: .current1xSingleBodyV1)
        var config = PhysicsSettings()
        config.gravity = 0; config.softness = 50
        config.skinLeakEnabled = false; config.nozzleLeakEnabled = false
        config.globalSizeScale = 1; config.shapeSizeScale = [:]
        config.overInflationRecoverySlider = 0
        let world = PhysicsWorld(settings: config, rng: RandomSource(seed: 7),
            birthMaterialPolicies: [.round: .authenticatedLocalNeck(recipe)],
            selectedDryReferenceBirths: true, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))], windows: [])
        return try world.step(realElapsed: 0, obstacles: obstacles, commands: [
            .registerMesh(recipe.sourceBoundAsset), .setNextGas(species: .helium),
            .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: 1, replaceAll: false)),
            .positionedBirth(shape: .round, color: .ice,
                placement: .init(position: .init(x: 2, y: 2), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1)),
            .ordinaryCommandFence(revision: 1)], captureSelectedDryCold: capture)
    }
    func testSelectedCaptureUsesVersionThreeAndPreservesEnvelope() throws {
        let s = try snapshot()
        let ordinaryEnvelope = WorldPersistence.saved(from: s)
        let selected = try WorldPersistence.savedForOrdinaryCapture(from: s)
        XCTAssertEqual(selected.version, 3)
        XCTAssertEqual(selected.nextGasSpeciesID, s.ordinaryNextGasSpeciesID)
        var stripped = selected
        stripped.version = ordinaryEnvelope.version; stripped.savedAt = ordinaryEnvelope.savedAt
        stripped.balloons[0].selectedDryColdPayloadJSON = nil
        stripped.balloons[0].autoInflateSpeciesID = ordinaryEnvelope.balloons[0].autoInflateSpeciesID
        XCTAssertEqual(try NC7StableValidation.json(stripped), try NC7StableValidation.json(ordinaryEnvelope))
        let raw = try NC7StableValidation.json(selected)
        let decoded = try NC7StableValidation.decode(raw, as: WorldPersistence.SavedWorld.self)
        try NC7StableValidation.world(decoded)
        XCTAssertEqual(decoded.balloons[0].selectedDryColdPayloadJSON, selected.balloons[0].selectedDryColdPayloadJSON)
        XCTAssertEqual(try NC7StableValidation.json(decoded), raw)
    }
    func testSelectedDiagnosticWithoutCaptureCannotFallBackToLegacy() throws {
        let s = try snapshot(capture: false)
        XCTAssertTrue(SelectedDryAppBridge.hasSelectedState(s))
        XCTAssertThrowsError(try WorldPersistence.savedForOrdinaryCapture(from: s))
    }
    func testStaleOrChangedPublicationAndSettingsAreRefused() throws {
        let s = try snapshot()
        let publication = try XCTUnwrap(s.selectedDryColdPublication)
        XCTAssertTrue(SelectedDryAppBridge.settingsMatch(s, physics: publication.settings))
        var settings = publication.settings; settings.gravity += 1
        XCTAssertFalse(SelectedDryAppBridge.settingsMatch(s, physics: settings))
        var changed = s; changed.ordinaryPublication += 1
        XCTAssertThrowsError(try WorldPersistence.savedForOrdinaryCapture(from: changed))
        changed = s; changed.balloons[0].retreatDisabled.toggle()
        XCTAssertThrowsError(try WorldPersistence.savedForOrdinaryCapture(from: changed))
    }
    func testMalformedOrMissingSelectedPayloadIsRejected() throws {
        let original = try WorldPersistence.savedForOrdinaryCapture(from: snapshot())
        var broken = original; broken.balloons[0].selectedDryColdPayloadJSON = nil
        XCTAssertThrowsError(try NC7StableValidation.world(broken))
        broken = original
        let data = try XCTUnwrap(broken.balloons[0].selectedDryColdPayloadJSON)
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        broken.balloons[0].selectedDryColdPayloadJSON = Data(("{\"kind\":\"duplicate\"," + text.dropFirst()).utf8)
        XCTAssertThrowsError(try NC7StableValidation.world(broken))
        broken = original; broken.balloons[0].selectedDryColdPayloadJSON = Data("{}".utf8)
        XCTAssertThrowsError(try NC7StableValidation.world(broken))
    }
    func testSelectedMetadataMismatchIsRejectedBeforeConstruction() throws {
        let original = try WorldPersistence.savedForOrdinaryCapture(from: snapshot())
        let edits: [(inout WorldPersistence.SavedBalloon) -> Void] = [
            { $0.tied.toggle() }, { $0.autoInflating.toggle() }, { $0.neckSoftnessDefault = 25 },
            { $0.neckSoftnessOverride = 50 }, { $0.sizeScale = 2 }, { $0.sizeMultiplier = 2 },
            { $0.autoInflateSpeciesID = "hydrogen" }, { $0.shape = "heart" }
        ]
        for edit in edits {
            var broken = original; edit(&broken.balloons[0])
            XCTAssertThrowsError(try NC7StableValidation.world(broken))
        }
    }
    func testSelectedBytesCannotEnterOldGasOrFluidVersion() throws {
        let original = try WorldPersistence.savedForOrdinaryCapture(from: snapshot())
        for version in [1, 2, 4] {
            var broken = original; broken.version = version
            XCTAssertThrowsError(try NC7StableValidation.world(broken))
        }
    }
    #endif
}
#endif
