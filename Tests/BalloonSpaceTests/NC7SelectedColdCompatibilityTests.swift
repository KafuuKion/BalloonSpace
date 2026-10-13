import Foundation
import XCTest
import BalloonCore
@testable import BalloonSpace

#if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
/// Native integration fixtures only: exact composed sources/resources, no App,
/// user store, UI, migration, or elapsed physics. Run serially in a fresh process
/// because the fixed gas registry is process global. A disabled product profile
/// or missing authenticated resource root fails explicitly; it is never skipped.
final class NC7SelectedColdCompatibilityTests: XCTestCase {
    private enum FixtureFailure: Error { case profile, resourceRoot, object, array }
    private let families: [BalloonShape] = [.round, .heart, .bunny, .rabbitCookie, .notes]
    private let imageID = UUID(uuidString: "10000000-0000-4000-8000-000000000001")!
    private let slotID = UUID(uuidString: "20000000-0000-4000-8000-000000000001")!

    private struct Fixture {
        let resources: URL
        let settings: AppSettings
        let selection: NC7OrdinaryWorldConstruction.Selection
        let identity: CandidateJSON
        let bindings: [String: NC7BodyBinding]
        let obstacles: ObstacleSnapshot
        let world: PhysicsWorld
        let snapshot: WorldSnapshot
        let archive: WorldPersistence.SavedWorld
    }

    /// Represents the correlated state an App install would publish. Failure
    /// assertions cover all fields, plus the original physical world's capture.
    private final class Active {
        var world: PhysicsWorld
        var settings: AppSettings
        var epoch: UUID
        var publication: UInt64
        var generation = 7
        var ready = true
        var storageDigest: String
        let scope = UUID(uuidString: "30000000-0000-4000-8000-000000000001")!
        init(_ fixture: Fixture) throws {
            world = fixture.world; settings = fixture.settings
            epoch = fixture.world.ordinaryWorldEpoch
            publication = fixture.snapshot.ordinaryPublication
            storageDigest = try CandidateDigest.canonical(NC7StableValidation.json(fixture.archive))
        }
        func install(_ candidate: SelectedDryAppReplacement.Prepared) {
            world = candidate.core.world; settings = candidate.settings
            epoch = candidate.core.world.ordinaryWorldEpoch
            publication = candidate.core.snapshot.ordinaryPublication
            generation += 1; ready = true
            storageDigest = "new-publication"
        }
    }

    private func resources() throws -> URL {
        guard NC7OrdinaryGasProductFactory.requested && NC7OrdinaryGasProductFactory.compiled
            && SelectedDryAppInstallGate.compiled else {
            XCTFail("Requires the exact enabled ordinary selected gas product profile, not a lifecycle/hole/fluid fixture profile")
            throw FixtureFailure.profile
        }
        try NC7OrdinaryGasProductFactory.validateCompilation()
        guard let path = ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"],
              !path.isEmpty, path.hasPrefix("/") else {
            XCTFail("ORDINARY_BOUNDED_RESOURCES must name the authenticated composed resource directory")
            throw FixtureFailure.resourceRoot
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private func settings(decorated: Bool = false) throws -> AppSettings {
        var value = NC7StableValidation.defaults()
        value.gravity = 0; value.softness = 50
        value.skinLeakEnabled = false; value.nozzleLeakEnabled = false
        value.overInflationRecoveryEnabled = false
        value.globalSizeScale = 1; value.shapeSizeScale = [:]
        value.shapeNeckSoftnessDefault = [:]
        if decorated {
            // Metadata only. No pattern store is opened by this diagnostic.
            // Actual PNG/reference preflight remains a native integration gate.
            value.patternImages = [PatternImage(id: imageID, name: "fixture-pattern",
                pixelWidth: 1, pixelHeight: 1, sha256: String(repeating: "a", count: 64),
                isMonochrome: true, hasAlpha: true)]
            value.shapeOverlays["round"] = ShapeOverlayConfig(enabled: true,
                slots: [OverlaySlot(id: slotID, name: "fixture-slot", imageID: imageID,
                    tint: .randomList([.literal(.white), .literal(.init(red: 0.2, green: 0.3, blue: 0.4))]))])
        }
        value = value.clamped()
        try NC7StableValidation.settings(value)
        return value
    }

    private func fixture(empty: Bool = false, decorated: Bool = false) throws -> Fixture {
        let root = try resources(), config = try settings(decorated: decorated)
        let checked = try NC7SelectedColdCompatibility.check(envelope: nil, settings: config, resources: root)
        let selection = checked.selection
        let (identity, bindings) = try NC7StableCheckpoint.makeContract(resources: root, assets: selection.familyAssets)
        let world = try NC7SelectedColdCompatibility.makeFresh(checked, rng: RandomSource(seed: 73), producerJoined: true)
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 20, height: 8))], windows: [])
        let birthBatch = Ordinary1xBirthBatch(revision: 1, purpose: .birth,
            requestedCount: families.count, replaceAll: false)
        var commands = selection.familyAssets.map { WorldCommand.registerMesh($0) }
        commands.append(.setNextGas(species: .helium))
        if !empty {
            commands.append(.ordinaryBeginBirthBatch(birthBatch))
            for (index, shape) in families.enumerated() {
                let decor = decorated && shape == .round
                    ? BalloonDecor(slots: [0], tints: [1], seed: 0x1234abcd)
                    : BalloonDecor(seed: UInt32(index + 31))
                commands.append(.positionedBirth(shape: shape, color: .ice, decor: decor,
                    placement: .init(position: .init(x: 2 + Double(index) * 3, y: 4),
                        layer: .normal, neckSoftnessDefault: 50, sizeScale: 1)))
            }
            commands.append(.ordinaryCommandFence(revision: 1))
        }
        var snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands,
            captureSelectedDryCold: empty)
        if !empty {
            // Normal World birth admission drains at its unchanged per-tick cap.
            // Pending work cannot authorize a selected cold publication.
            for _ in 0..<families.count {
                if !world.hasPendingBirths { break }
                snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: [],
                    captureSelectedDryCold: false)
            }
            let progress = try XCTUnwrap(snapshot.ordinaryBirthProgress)
            XCTAssertEqual(progress.batch, birthBatch)
            XCTAssertEqual(progress.phase, .succeeded)
            let ids = progress.results.sorted { $0.ordinal < $1.ordinal }.map(\.id)
            guard progress.batch == birthBatch, progress.phase == .succeeded,
                  progress.results.map(\.ordinal).sorted() == Array(families.indices),
                  ids.count == families.count, Set(ids).count == families.count,
                  Set(snapshot.balloons.map(\.id)) == Set(ids), !world.hasPendingBirths,
                  progress.completedPublication != nil else { throw FixtureFailure.array }
            snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: [],
                captureSelectedDryCold: true)
            let capture = try XCTUnwrap(snapshot.selectedDryColdPublication)
            XCTAssertTrue(capture.matches(snapshot))
            XCTAssertNil(snapshot.selectedDryColdCaptureFailure)
            // nil and explicit 50 have the same effective mechanics but different
            // saved configuration. Capture each through its real command path.
            snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: [
                .setNeckSoftnessOverride(id: ids[0], value: nil),
                .setNeckSoftnessOverride(id: ids[1], value: 50),
                .setLayer(ids: [ids[2]], layer: .behind, sticky: true),
                .setRetreatDisabled(id: ids[3], disabled: true),
                .setNextGas(species: .hydrogen)
            ], captureSelectedDryCold: true)
        }
        var archive = try WorldPersistence.savedForOrdinaryCapture(from: snapshot)
        archive.savedAt = Date(timeIntervalSince1970: 1_234_567)
        if !empty {
            // Two ordered records deliberately share endpoints. Existing 1.x
            // semantics allow multiple ropes; restore must not deduplicate them.
            archive.connections = [
                .init(kind: "rubberBandBalloon", indexA: 0, indexB: 1),
                .init(kind: "rubberBandBalloon", indexA: 0, indexB: 1)
            ]
        }
        try NC7StableValidation.world(archive)
        return Fixture(resources: root, settings: config, selection: selection,
            identity: identity, bindings: bindings, obstacles: obstacles,
            world: world, snapshot: snapshot, archive: archive)
    }

    private func payload(_ f: Fixture, archive: WorldPersistence.SavedWorld? = nil) throws -> CandidateJSON {
        let world = archive ?? f.archive
        let stamps = try world.balloons.map { body -> NC7DecorBinding in
            let decor = body.decor ?? .none
            guard !decor.slots.isEmpty else {
                return NC7DecorBinding(shape: body.shape, slotIDs: [], configurationSHA256: nil,
                    tints: decor.tints, seed: decor.seed)
            }
            let overlay = try XCTUnwrap(f.settings.shapeOverlays[body.shape])
            let referenced = Set(overlay.slots.map(\.imageID))
            let images = f.settings.patternImages.filter { referenced.contains($0.id) }
                .sorted { $0.id.uuidString < $1.id.uuidString }
            let version = try CandidateDigest.canonical(.object([
                "overlay": NC7StableValidation.json(overlay),
                "images": NC7StableValidation.json(images),
                "palette": NC7StableValidation.json(f.settings.colors)
            ]))
            return NC7DecorBinding(shape: body.shape,
                slotIDs: try decor.slots.map { offset in
                    guard overlay.slots.indices.contains(Int(offset)) else { throw FixtureFailure.array }
                    return overlay.slots[Int(offset)].id
                }, configurationSHA256: version, tints: decor.tints, seed: decor.seed)
        }
        let identities = try world.balloons.map { try XCTUnwrap(f.bindings[$0.shape]) }
        return try NC7StableValidation.json(NC7WorldPayload(world: world,
            bodyBindings: identities, decorBindings: stamps))
    }

    /// Hashes are always recomputed for semantic mutations, so a checksum-only
    /// implementation cannot satisfy these tests by rejecting stale digests.
    private func envelope(_ payload: CandidateJSON, identity: CandidateJSON) throws -> CandidateJSON {
        .object(["schema": .text("ordinary1x-stable-envelope/2"), "kind": .text("world"),
            "compatibility": identity, "compatibilitySHA256": .text(try CandidateDigest.canonical(identity)),
            "payload": payload, "payloadSHA256": .text(try CandidateDigest.canonical(payload))])
    }
    private func bytes(_ f: Fixture, archive: WorldPersistence.SavedWorld? = nil,
                       identity: CandidateJSON? = nil) throws -> Data {
        try CandidateJSONCodec.encode(envelope(payload(f, archive: archive), identity: identity ?? f.identity))
    }
    private func check(_ f: Fixture, archive: WorldPersistence.SavedWorld? = nil) throws -> NC7SelectedColdCompatibility.Checked {
        try NC7SelectedColdCompatibility.check(envelope: bytes(f, archive: archive),
            settings: f.settings, resources: f.resources)
    }
    private func context(_ f: Fixture) -> SelectedDryAppInstallGate.Context {
        .init(worldIdentity: ObjectIdentifier(f.world), epoch: f.world.ordinaryWorldEpoch,
            publication: f.snapshot.ordinaryPublication, generation: 7,
            settings: f.settings, obstacles: f.obstacles, producerJoined: true, blocked: false)
    }
    private func without(_ key: String, in value: CandidateJSON) throws -> CandidateJSON {
        guard case .object(var fields) = value else { throw FixtureFailure.object }
        fields.removeValue(forKey: CandidateText(key)); return .object(fields)
    }
    private func array(_ value: CandidateJSON?) throws -> [CandidateJSON] {
        guard case let .array(items) = value else { throw FixtureFailure.array }; return items
    }
    private func assertUnchanged(_ active: Active, _ f: Fixture,
                                 file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertTrue(active.world === f.world, file: file, line: line)
        XCTAssertEqual(active.settings, f.settings, file: file, line: line)
        XCTAssertEqual(active.epoch, f.world.ordinaryWorldEpoch, file: file, line: line)
        XCTAssertEqual(active.publication, f.snapshot.ordinaryPublication, file: file, line: line)
        XCTAssertEqual(active.generation, 7, file: file, line: line)
        XCTAssertTrue(active.ready, file: file, line: line)
        XCTAssertEqual(active.scope, UUID(uuidString: "30000000-0000-4000-8000-000000000001"), file: file, line: line)
        XCTAssertEqual(active.storageDigest,
            try CandidateDigest.canonical(NC7StableValidation.json(f.archive)), file: file, line: line)
        XCTAssertEqual(f.world.balloonCount, f.archive.balloons.count, file: file, line: line)
        XCTAssertEqual(f.world.rubberBandCount, 0, file: file, line: line)
        XCTAssertNil(f.world.firstProvenanceFrameFailure, file: file, line: line)
        let after = try f.world.step(realElapsed: 0, obstacles: f.obstacles, commands: [], captureSelectedDryCold: true)
        XCTAssertNotNil(after.selectedDryColdPublication, file: file, line: line)
        XCTAssertEqual(after.balloons, f.snapshot.balloons, file: file, line: line)
    }

    func testRequiresExactEnabledNativeProductProfile() throws {
        _ = try resources()
        XCTAssertTrue(NC7OrdinaryGasProductFactory.compiled)
        XCTAssertTrue(SelectedDryAppInstallGate.compiled)
    }

    func testAbsentCheckpointCreatesFreshEmptySelectedWorldWithoutRestore() throws {
        let f = try fixture(empty: true)
        let checked = try NC7SelectedColdCompatibility.check(envelope: nil, settings: f.settings, resources: f.resources)
        XCTAssertNil(checked.archive); XCTAssertEqual(checked.route, .freshSelected)
        XCTAssertEqual(checked.compatibilitySHA256, try CandidateDigest.canonical(f.identity))
        XCTAssertThrowsError(try NC7SelectedColdCompatibility.makeFresh(checked,
            rng: RandomSource(seed: 79), producerJoined: false))
        let world = try NC7SelectedColdCompatibility.makeFresh(checked, rng: RandomSource(seed: 79), producerJoined: true)
        XCTAssertEqual(world.balloonCount, 0)
        let snapshot = try world.step(realElapsed: 0, obstacles: f.obstacles, commands: [], captureSelectedDryCold: true)
        XCTAssertTrue(snapshot.balloons.isEmpty); XCTAssertEqual(snapshot.simTime, 0)
        XCTAssertNotNil(snapshot.selectedDryColdPublication)
        XCTAssertThrowsError(try NC7SelectedColdCompatibility.prepare(checked,
            obstacles: f.obstacles, rng: RandomSource(seed: 79), producerJoined: true))
    }

    func testEmptyV3ArchiveRestoresAndCannotBeSilentlyTreatedAsFresh() throws {
        let f = try fixture(empty: true), checked = try check(f)
        XCTAssertEqual(checked.route, .restoreSelected)
        XCTAssertEqual(checked.archive?.version, 3)
        let candidate = try NC7SelectedColdCompatibility.prepare(checked,
            obstacles: f.obstacles, rng: RandomSource(seed: 79), producerJoined: true)
        XCTAssertTrue(candidate.admission.canCommit)
        XCTAssertTrue(candidate.archive.balloons.isEmpty)
        XCTAssertEqual(candidate.nextGas, .helium)
        XCTAssertNotNil(candidate.core.snapshot.selectedDryColdPublication)
        XCTAssertEqual(candidate.core.snapshot.simTime, 0)
        XCTAssertThrowsError(try NC7SelectedColdCompatibility.makeFresh(checked,
            rng: RandomSource(seed: 79), producerJoined: true))
    }

    func testAllFiveFamiliesRestoreExactConfigurationAndOrderedRopesBeforeSingleInstall() throws {
        let f = try fixture(), checked = try check(f), expected = context(f), active = try Active(f)
        let source = try XCTUnwrap(checked.archive)
        XCTAssertEqual(source.balloons.map(\.shape), families.map(\.rawValue))
        XCTAssertNil(source.balloons[0].neckSoftnessOverride)
        XCTAssertEqual(source.balloons[1].neckSoftnessOverride, 50)
        var trace: [String] = [], installed: SelectedDryAppReplacement.Prepared?
        try NC7SelectedColdCompatibility.perform(checked, expected: expected, current: { expected },
            rng: RandomSource(seed: 79), retain: { candidate in
                XCTAssertTrue(active.world === f.world)
                XCTAssertTrue(candidate.admission.canCommit); XCTAssertNil(candidate.admission.terminalFailure)
                XCTAssertEqual(candidate.settings, f.settings)
                XCTAssertEqual(candidate.core.snapshot.connections.count, 2)
                XCTAssertEqual(candidate.core.snapshot.ordinaryConnectionReceipt?.results.count, 2)
                trace.append("retain"); return true
            }, install: { candidate in
                XCTAssertEqual(trace, ["retain"])
                active.install(candidate); installed = candidate; trace.append("install")
            })
        XCTAssertEqual(trace, ["retain", "install"])
        let candidate = try XCTUnwrap(installed)
        XCTAssertFalse(active.world === f.world)
        XCTAssertNotEqual(candidate.core.world.ordinaryWorldEpoch, f.world.ordinaryWorldEpoch)
        XCTAssertEqual(candidate.nextGas, .hydrogen)
        XCTAssertEqual(candidate.core.snapshot.ordinaryNextGasSpeciesID, "hydrogen")
        XCTAssertEqual(candidate.core.snapshot.simTime, 0)
        XCTAssertEqual(candidate.archive.balloons.map(\.shape), families.map(\.rawValue))
        for (before, after) in zip(source.balloons, candidate.archive.balloons) {
            XCTAssertEqual(after.selectedDryColdPayloadJSON, before.selectedDryColdPayloadJSON)
            XCTAssertEqual(after.neckSoftnessOverride, before.neckSoftnessOverride)
            XCTAssertEqual(after.neckSoftnessDefault, before.neckSoftnessDefault)
            XCTAssertEqual(after.sizeScale, before.sizeScale); XCTAssertEqual(after.sizeMultiplier, before.sizeMultiplier)
            XCTAssertEqual(after.autoInflateSpeciesID, before.autoInflateSpeciesID)
            XCTAssertEqual(after.color, before.color); XCTAssertEqual(after.decor, before.decor)
            XCTAssertEqual(after.layer, before.layer); XCTAssertEqual(after.layerIsExplicit, before.layerIsExplicit)
            XCTAssertEqual(after.retreatDisabled, before.retreatDisabled)
            XCTAssertEqual(after.x, before.x, accuracy: 1e-6); XCTAssertEqual(after.y, before.y, accuracy: 1e-6)
            XCTAssertNil(after.ordinaryGasArchive); XCTAssertNil(after.ordinaryMaterialArchive)
            XCTAssertNil(after.ordinaryFluidArchive)
        }
        XCTAssertEqual(candidate.archive.connections.count, source.connections.count)
        XCTAssertEqual(try NC7StableValidation.json(candidate.archive.connections),
            try NC7StableValidation.json(source.connections))
    }

    func testDecorationUUIDTintSeedAndConfigurationDigestArePreserved() throws {
        let f = try fixture(decorated: true), checked = try check(f)
        XCTAssertEqual(checked.archive?.balloons[0].decor,
            BalloonDecor(slots: [0], tints: [1], seed: 0x1234abcd))
        let candidate = try NC7SelectedColdCompatibility.prepare(checked,
            obstacles: f.obstacles, rng: RandomSource(seed: 79), producerJoined: true)
        XCTAssertEqual(candidate.archive.balloons[0].decor, f.archive.balloons[0].decor)
        let original = try bytes(f)
        let edits: [(inout AppSettings) -> Void] = [
            { $0.shapeOverlays["round"]?.slots[0].id = UUID(uuidString: "20000000-0000-4000-8000-000000000002")! },
            { $0.shapeOverlays["round"]?.slots[0].opacity = 0.5 },
            { $0.patternImages[0].sha256 = String(repeating: "b", count: 64) },
            { $0.colors[0].name += "-changed" }
        ]
        for edit in edits {
            var changed = f.settings; edit(&changed)
            XCTAssertThrowsError(try NC7SelectedColdCompatibility.check(envelope: original,
                settings: changed, resources: f.resources))
        }
    }

    func testUnknownSourceProfileAndResourceContractRefuseEvenWithRecomputedHashes() throws {
        let f = try fixture(empty: true)
        var resourcePins = try array(f.identity["fixedResources"])
        let first = try XCTUnwrap(resourcePins.first)
        resourcePins[0] = try first.replacing("sha256", with: .text(String(repeating: "f", count: 64)))
        let forgedIdentities = [
            try f.identity.replacing("sourcePins", with: .object(["unknown-source.swift": .text(String(repeating: "c", count: 64))])),
            try f.identity.replacing("compiledBackend", with: .text("unsupported-selected-profile/1")),
            try f.identity.replacing("fixedResources", with: .array(resourcePins)),
            try f.identity.replacing("futureOwner", with: .text("unsupported-owner/1"))
        ]
        for forged in forgedIdentities {
            let data = try bytes(f, identity: forged)
            let raw = try CandidateJSONCodec.decode(data)
            XCTAssertEqual(raw["compatibilitySHA256"], .text(try CandidateDigest.canonical(forged)))
            XCTAssertThrowsError(try NC7SelectedColdCompatibility.check(envelope: data,
                settings: f.settings, resources: f.resources)) {
                XCTAssertEqual($0 as? NC7ColdCompatibilityEnvelope.Failure, .identity)
            }
        }
        XCTAssertThrowsError(try NC7SelectedColdCompatibility.check(envelope: nil,
            settings: f.settings, resources: f.resources.appendingPathComponent("unsupported-test-resource-catalog")))
    }

    func testBodySourceRecipeAndRenderBindingsCannotBorrowTheCompiledContract() throws {
        let f = try fixture(), original = try payload(f)
        for field in ["sourceSHA256", "recipe", "render"] {
            var identities = try array(original["bodyBindings"])
            identities[identities.count - 1] = try identities[identities.count - 1]
                .replacing(field, with: .text(field == "sourceSHA256" ? String(repeating: "0", count: 64) : "unknown/1"))
            let forged = try original.replacing("bodyBindings", with: .array(identities))
            let data = try CandidateJSONCodec.encode(envelope(forged, identity: f.identity))
            XCTAssertThrowsError(try NC7SelectedColdCompatibility.check(envelope: data,
                settings: f.settings, resources: f.resources))
        }
    }

    func testCorruptOrIncompleteEnvelopeNeverMeansFresh() throws {
        let f = try fixture(empty: true), original = try envelope(payload(f), identity: f.identity)
        let mutations = [
            try without("payload", in: original),
            try original.replacing("schema", with: .text("ordinary1x-stable-envelope/999")),
            try original.replacing("kind", with: .text("settings")),
            try original.replacing("compatibilitySHA256", with: .text(String(repeating: "0", count: 64))),
            try original.replacing("payloadSHA256", with: .text(String(repeating: "0", count: 64))),
            try original.replacing("unexpected", with: .bool(true))
        ]
        var corrupt = [Data(), Data("{".utf8), Data("{}".utf8)]
        corrupt += try mutations.map { try CandidateJSONCodec.encode($0) }
        let valid = try CandidateJSONCodec.encode(original)
        corrupt.append(Data(("{\"schema\":\"duplicate\"," + String(decoding: valid.dropFirst(), as: UTF8.self)).utf8))
        for data in corrupt {
            XCTAssertThrowsError(try NC7SelectedColdCompatibility.check(envelope: data,
                settings: f.settings, resources: f.resources))
        }
    }

    func testIncompleteWorldBindingsAndLastColdPayloadAreRejectedWithValidOuterHashes() throws {
        let f = try fixture(), raw = try payload(f)
        var shortBindings = try array(raw["bodyBindings"]); shortBindings.removeLast()
        var shortDecor = try array(raw["decorBindings"]); shortDecor.removeLast()
        let world = try XCTUnwrap(raw["world"])
        let incomplete = [
            try without("world", in: raw),
            try raw.replacing("world", with: without("nextGasSpeciesID", in: world)),
            try raw.replacing("world", with: world.replacing("futureState", with: .bool(true))),
            try raw.replacing("bodyBindings", with: .array(shortBindings)),
            try raw.replacing("decorBindings", with: .array(shortDecor))
        ]
        for item in incomplete {
            let data = try CandidateJSONCodec.encode(envelope(item, identity: f.identity))
            XCTAssertThrowsError(try NC7SelectedColdCompatibility.check(envelope: data,
                settings: f.settings, resources: f.resources))
        }
        let last = f.archive.balloons.count - 1
        let data = try XCTUnwrap(f.archive.balloons[last].selectedDryColdPayloadJSON)
        let cold = try CandidateJSONCodec.decode(data)
        let corruptCold: [Data?] = [nil, Data("{}".utf8),
            try CandidateJSONCodec.encode(without("inventory", in: cold)),
            try CandidateJSONCodec.encode(cold.replacing("futureOwner", with: .text("unsupported")))]
        for value in corruptCold {
            var broken = f.archive; broken.balloons[last].selectedDryColdPayloadJSON = value
            XCTAssertThrowsError(try check(f, archive: broken))
        }
    }

    func testUnsupportedHoleAndUnknownFamilyRequireAnOwnerBoundaryWithoutConversion() throws {
        _ = try resources()
        for hole in ["donut", "treble"] {
            XCTAssertThrowsError(try NC7ColdCompatibilityEnvelope.requireOrdinaryFamilies(["round", hole])) {
                XCTAssertEqual($0 as? NC7ColdCompatibilityEnvelope.Failure, .holeOwnerRequired)
            }
        }
        for unknown in ["round144", "hole-selected/v1", "unknown"] {
            XCTAssertThrowsError(try NC7ColdCompatibilityEnvelope.requireOrdinaryFamilies([unknown])) {
                XCTAssertEqual($0 as? NC7ColdCompatibilityEnvelope.Failure, .unknownFamily)
            }
        }
        let f = try fixture(), before = try bytes(f), raw = try payload(f)
        for shape in ["donut", "treble", "unknown"] {
            var broken = f.archive; broken.balloons[broken.balloons.count - 1].shape = shape
            // A shape label cannot relabel ordinary cold bytes into a hole owner.
            let forged = try raw.replacing("world", with: NC7StableValidation.json(broken))
            let data = try CandidateJSONCodec.encode(envelope(forged, identity: f.identity))
            XCTAssertThrowsError(try NC7SelectedColdCompatibility.check(envelope: data,
                settings: f.settings, resources: f.resources))
        }
        XCTAssertEqual(try bytes(f), before)
    }

    func testLegacyAndMislabeledArchivesNeverBecomeSelectedOrFresh() throws {
        let f = try fixture(empty: true)
        for version in [0, 1, 2, 4, 999] {
            var legacy = f.archive; legacy.version = version
            let data = try bytes(f, archive: legacy)
            XCTAssertThrowsError(try NC7SelectedColdCompatibility.check(envelope: data,
                settings: f.settings, resources: f.resources))
            let unchanged = try CandidateJSONCodec.decode(data)
            XCTAssertEqual(unchanged["payload"]?["world"]?["version"], .integer(Int64(version)))
        }
        let populated = try fixture()
        var mislabeled = populated.archive; mislabeled.version = 1
        XCTAssertThrowsError(try check(populated, archive: mislabeled))
        XCTAssertNotNil(mislabeled.balloons.last?.selectedDryColdPayloadJSON)
    }

    func testStaleGenerationBeforePreparationNeverRetainsOrPartiallyInstalls() throws {
        let f = try fixture(), checked = try check(f), expected = context(f), active = try Active(f)
        var current = expected; current.generation += 1
        var retains = 0, installs = 0
        XCTAssertThrowsError(try NC7SelectedColdCompatibility.perform(checked,
            expected: expected, current: { current }, rng: RandomSource(seed: 79), retain: { _ in
                retains += 1; return true
            }, install: { active.install($0); installs += 1 }))
        XCTAssertEqual(retains, 0); XCTAssertEqual(installs, 0)
        try assertUnchanged(active, f)
    }

    func testGenerationChangedAfterFullPreparationNeverRetainsOrInstalls() throws {
        let f = try fixture(), checked = try check(f), expected = context(f), active = try Active(f)
        var current = expected, reads = 0, retains = 0, installs = 0
        XCTAssertThrowsError(try NC7SelectedColdCompatibility.perform(checked,
            expected: expected, current: {
                reads += 1
                if reads == 2 { current.generation += 1 }
                return current
            }, rng: RandomSource(seed: 79), retain: { _ in retains += 1; return true },
            install: { active.install($0); installs += 1 }))
        XCTAssertEqual(reads, 2); XCTAssertEqual(retains, 0); XCTAssertEqual(installs, 0)
        try assertUnchanged(active, f)
    }

    func testForgedLastOwnerFailsPreparationWithoutPartialInstallation() throws {
        let f = try fixture(), expected = context(f), active = try Active(f)
        var broken = f.archive
        let index = broken.balloons.count - 1
        let cold = try CandidateJSONCodec.decode(XCTUnwrap(broken.balloons[index].selectedDryColdPayloadJSON))
        let inventory = try XCTUnwrap(cold["inventory"])
        let forged = try cold.replacing("inventory", with:
            inventory.replacing("selectedIdentity", with: .text("forged-final-selected-owner")))
        // Strict byte decoding still succeeds. Physical owner authentication is
        // intentionally the later reconstruction boundary under test here.
        broken.balloons[index].selectedDryColdPayloadJSON = try SelectedDryColdPayload
            .decode(CandidateJSONCodec.encode(forged)).encoded()
        let checked = try check(f, archive: broken)
        XCTAssertEqual(checked.route, .restoreSelected)
        var retains = 0, installs = 0
        XCTAssertThrowsError(try NC7SelectedColdCompatibility.perform(checked,
            expected: expected, current: { expected }, rng: RandomSource(seed: 79),
            retain: { _ in retains += 1; return true }, install: { active.install($0); installs += 1 }))
        XCTAssertEqual(retains, 0); XCTAssertEqual(installs, 0)
        try assertUnchanged(active, f)
    }

    func testCorruptFinalConnectionFailsAuthenticatedCheckWithoutPartialInstallation() throws {
        let f = try fixture(), expected = context(f), active = try Active(f)
        var broken = f.archive
        broken.connections.append(.init(kind: "rubberBandBalloon", indexA: 0, indexB: 999))
        var retains = 0, installs = 0
        XCTAssertThrowsError(try {
            let checked = try check(f, archive: broken)
            try NC7SelectedColdCompatibility.perform(checked, expected: expected, current: { expected },
                rng: RandomSource(seed: 79), retain: { _ in retains += 1; return true },
                install: { active.install($0); installs += 1 })
        }())
        XCTAssertEqual(retains, 0); XCTAssertEqual(installs, 0)
        try assertUnchanged(active, f)
    }

    func testLateCoreConnectionRefusalUsesTheSameNoInstallBoundary() throws {
        let f = try fixture(), checked = try check(f), expected = context(f), active = try Active(f)
        let archive = try XCTUnwrap(checked.archive)
        let rows = try archive.balloons.map { body in
            SelectedDryColdRestoreBody(payload: try SelectedDryColdPayload.decode(XCTUnwrap(body.selectedDryColdPayloadJSON)),
                shape: try XCTUnwrap(BalloonShape(rawValue: body.shape)), color: body.color, decor: body.decor ?? .none,
                position: .init(x: body.x, y: body.y), layer: try XCTUnwrap(BalloonLayer(rawValue: body.layer)),
                layerIsExplicit: body.layerIsExplicit ?? false, retreatDisabled: body.retreatDisabled ?? false)
        }
        let assets = Dictionary(uniqueKeysWithValues: try f.selection.familyAssets.map {
            (try XCTUnwrap(BalloonShape(rawValue: $0.shape)), $0)
        })
        var linksRequested = false, validated = 0, retained = 0, installed = 0
        // The facade deliberately has no exact-product fault hook. Exercise its
        // existing install gate with the real Core link callback after all five
        // births, rather than enabling the excluded lifecycle fixture profile.
        XCTAssertThrowsError(try SelectedDryAppInstallGate.perform(expected: expected, current: { expected }, prepare: {
            try PhysicsWorld.makeSelectedDryColdRestoration(
                settings: NC7AppliedSettings(settings: checked.settings).physics, rng: RandomSource(seed: 79),
                assets: assets, policies: checked.selection.policies, bodies: rows, nextGas: .hydrogen,
                obstacles: expected.obstacles, emptyPolicy: NC7OrdinaryGasProductFactory.emptyPolicy,
                onsetPolicy: NC7OrdinaryGasProductFactory.onsetPolicy, expectedConnectionCount: 2,
                connections: { ids in
                    linksRequested = true
                    XCTAssertEqual(ids.count, 5)
                    return [.connect(idA: ids[0], idB: ids[1]),
                        .connect(idA: ids[0], idB: ids[1] + 1000)]
                })
        }, validateCandidate: { _ in validated += 1 }, retain: { _ in retained += 1; return true },
            install: { _ in installed += 1; active.storageDigest = "partial" }))
        XCTAssertTrue(linksRequested); XCTAssertEqual(validated, 0)
        XCTAssertEqual(retained, 0); XCTAssertEqual(installed, 0)
        try assertUnchanged(active, f)
    }

    func testRetentionRefusalAndThrowKeepEveryActiveFieldAndOriginalWorld() throws {
        let f = try fixture(), checked = try check(f), expected = context(f)
        for throwsDuringRetention in [false, true] {
            let active = try Active(f)
            var retains = 0, installs = 0
            XCTAssertThrowsError(try NC7SelectedColdCompatibility.perform(checked,
                expected: expected, current: { expected }, rng: RandomSource(seed: 79), retain: { candidate in
                    retains += 1
                    XCTAssertTrue(candidate.admission.canCommit)
                    XCTAssertEqual(candidate.archive.balloons.count, 5)
                    XCTAssertTrue(active.world === f.world)
                    if throwsDuringRetention {
                        throw NC7StorageFailure(operation: "fixture-retain", reason: "injected retention failure")
                    }
                    return false
                }, install: { active.install($0); installs += 1 }))
            XCTAssertEqual(retains, 1); XCTAssertEqual(installs, 0)
            try assertUnchanged(active, f)
        }
    }

    func testUnjoinedProducerAndChangedSettingsCannotPrepareOrInstall() throws {
        let f = try fixture(), checked = try check(f), original = context(f), active = try Active(f)
        XCTAssertThrowsError(try NC7SelectedColdCompatibility.prepare(checked,
            obstacles: f.obstacles, rng: RandomSource(seed: 79), producerJoined: false))
        var unjoined = original; unjoined.producerJoined = false
        var changed = original; changed.settings.gravity = 1
        var retains = 0, installs = 0
        for expected in [unjoined, changed] {
            XCTAssertThrowsError(try NC7SelectedColdCompatibility.perform(checked,
                expected: expected, current: { expected }, rng: RandomSource(seed: 79),
                retain: { _ in retains += 1; return true }, install: { active.install($0); installs += 1 }))
        }
        XCTAssertEqual(retains, 0); XCTAssertEqual(installs, 0)
        try assertUnchanged(active, f)
    }
}
#else
final class NC7SelectedColdCompatibilityTests: XCTestCase {
    func testRequiresExactEnabledNativeProductProfile() {
        XCTFail("Compile these native fixtures with DAILY, local neck material and the exact enabled ordinary selected gas product flags; a disabled profile is not a passing regression run")
    }
}
#endif
