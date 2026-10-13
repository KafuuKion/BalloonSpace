#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation
import XCTest
@testable import BalloonCore

// Focused adversarial extension of the implementation owner's existing harness.
// No separate runner, production hook, or alternate source composition.
extension FluidStartupTests {
    #if BALLOON_ORDINARY_LIQUID_DIAGNOSTIC
    func adversarialRequest(_ f: Fixture, archive: Ordinary1xFluidArchive? = nil,
                            autoInflating: Bool = false, material: OrdinaryMaterialArchive? = nil) -> WorldCommand {
        .restoreBalloon(shape: .round, color: .ice, position: .init(x: 2, y: 2), fill: 999,
            species: .carbonDioxide, tied: true, autoInflating: autoInflating, layer: .normal,
            neckSoftnessDefault: 50, sizeScale: 0.75, sizeMultiplier: 1,
            ordinaryMaterialArchive: material ?? f.recipe.archiveIdentity,
            ordinaryFluidArchive: archive ?? f.archive)
    }
    func adversarialBegin(_ f: Fixture, request: WorldCommand, name: String) throws {
        try refusal(f, name, commands: [.ordinaryBeginBirthBatch(f.batch), request,
            .ordinaryCommandFence(revision: f.batch.revision)],
            control: .begin(capability: f.capability, batch: f.batch, expectedConnectionCount: 0))
    }
    func testRuntimeCapabilityIsNotCodableAndRefusalDoesNotConsumeStart() throws {
        let f = try fixture()
        let runtime: Any = f.capability
        let control: Any = OrdinaryFluidStartupControl.begin(capability: f.capability, batch: f.batch, expectedConnectionCount: 0)
        XCTAssertFalse(runtime is any Encodable); XCTAssertFalse(runtime is any Decodable)
        XCTAssertFalse(control is any Encodable); XCTAssertFalse(control is any Decodable)
        try refusal(f, "excess_connection_promise", commands: f.commands,
            control: .begin(capability: f.capability, batch: f.batch, expectedConnectionCount: 4097))
        let snapshot = try begin(f)
        XCTAssertEqual(snapshot.ordinaryPublication, 2, "Rejected begin must not publish a frame")
        XCTAssertEqual(snapshot.balloons.first?.id, 1, "Rejected begin must not allocate an owner ID")
        _ = try complete(f, snapshot)
        try record("runtime_only_capability", ["encodable": runtime is any Encodable,
            "decodable": runtime is any Decodable, "publicationAfterRejectedBegin": snapshot.ordinaryPublication])
    }
    func testMalformedInventoryAndCompatibilityMismatchRefuseWholeBatch() throws {
        let f = try fixture()
        try adversarialBegin(f, request: adversarialRequest(f, autoInflating: true), name: "auto_inlet_mismatch")
        var mixtures = f.archive.mixtures
        mixtures[f.archive.chamberIndices[0]].liquidVolume = -1
        let invalid = Ordinary1xFluidArchive(chamberIndices: f.archive.chamberIndices, mixtures: mixtures,
            autoInflateSpeciesID: f.archive.autoInflateSpeciesID, autoInflateEnabled: false,
            pendingByRegion: f.archive.pendingByRegion)
        try adversarialBegin(f, request: adversarialRequest(f, archive: invalid), name: "negative_liquid_payload")
        // Semantically valid archive with the wrong actual topology: rejection must precede staging.
        let topology = Ordinary1xFluidArchive(chamberIndices: [0, 1],
            mixtures: [GasMixture(), GasMixture()], autoInflateSpeciesID: "air",
            autoInflateEnabled: false, pendingByRegion: [[], []])
        try topology.validate()
        try adversarialBegin(f, request: adversarialRequest(f, archive: topology), name: "actual_topology_mismatch")
        let snapshot = try begin(f)
        XCTAssertEqual(snapshot.ordinaryPublication, 2)
        try assertExact(snapshot, f.archive, name: "valid_after_payload_refusals")
    }
    func testSetupOrderingCountAndSuffixRefuseBeforeAnyAssignment() throws {
        let f = try fixture()
        try refusal(f, "duplicate_mesh_setup", commands: [.registerMesh(f.recipe.sourceBoundAsset)])
        try refusal(f, "setup_count_overflow", commands: Array(repeating: .setNextGas(species: .air), count: 11))
        try refusal(f, "setup_fence_not_last", commands: [.ordinaryCommandFence(revision: 1), .setNextGas(species: .air)])
        // A rejected fence prefix must not advance revision or permanently close setup.
        let setup = try f.world.step(realElapsed: 100, obstacles: obstacles, commands: [.setNextGas(species: .helium)])
        XCTAssertEqual(setup.ordinaryAppliedCommandRevision, 0)
        XCTAssertEqual(setup.ordinaryPublication, 2); XCTAssertEqual(setup.simTime, 0)
        try refusal(f, "birth_configuration_suffix", commands: f.commands + [.setNextGas(species: .air)],
            control: .begin(capability: f.capability, batch: f.batch, expectedConnectionCount: 0))
        _ = try begin(f)
    }
    func testRegistryReconfigurationCommandsRefuseBeforeMutation() throws {
        let f = try fixture(count: 3)
        var molar = settings(); molar.gasMolarMass = ["air": 0.031]
        var custom = settings(); custom.customGases = [GasSpecies.builtInDefinitions[0]]
        let registry = GasSpecies.registry, overrides = GasSpecies.molarMassOverride
        for value in [molar, custom] {
            try refusal(f, "setup_registry_reconfiguration", commands: [.applySettings(value)])
        }
        var snapshot = try begin(f)
        XCTAssertEqual(snapshot.ordinaryPublication, 2)
        XCTAssertEqual(snapshot.ordinaryFluidStartupState, .restoring)
        for value in [molar, custom] {
            try refusal(f, "restoring_registry_reconfiguration", commands: [.applySettings(value)])
        }
        snapshot = try f.world.step(realElapsed: 100, obstacles: obstacles, commands: [])
        XCTAssertEqual(snapshot.ordinaryPublication, 3)
        XCTAssertEqual(snapshot.ordinaryFluidStartupState, .awaitingCompletion)
        let control = OrdinaryFluidStartupControl.complete(capability: f.capability,
            birthRevision: 1, orderedBirthIDs: try ids(snapshot), connectionRevision: nil)
        for value in [molar, custom] {
            try refusal(f, "completion_registry_reconfiguration", commands: [.applySettings(value)], control: control)
        }
        XCTAssertEqual(GasSpecies.registry, registry); XCTAssertEqual(GasSpecies.molarMassOverride, overrides)
        let final = try complete(f, snapshot)
        XCTAssertEqual(final.ordinaryPublication, 4)
        try assertExact(final, f.archive, name: "public_registry_commands_preserve_all_state")
        try record("public_registry_reconfiguration", ["registryUnchanged": GasSpecies.registry == registry,
            "overridesUnchanged": GasSpecies.molarMassOverride == overrides,
            "directCorruptRegistryCoverage": "unavailable: daily setter preconditions before World.step"])
    }
    func testLegacyStagingAndPendingQueueCannotMintCapability() throws {
        let f = try fixture()
        let staged = PhysicsWorld(settings: settings(), rng: .init(seed: 7))
        let batch = Ordinary1xBirthBatch(revision: 1, purpose: .birth, requestedCount: 1, replaceAll: false)
        _ = try staged.step(realElapsed: 0, obstacles: obstacles, commands: [.ordinaryBeginBirthBatch(batch)])
        XCTAssertThrowsError(try staged.makeOrdinaryFluidStartupCapability())
        XCTAssertNil(staged.firstProvenanceFrameFailure)
        let pending = PhysicsWorld(settings: settings(), rng: .init(seed: 7))
        _ = try pending.step(realElapsed: 0, obstacles: obstacles, commands: [
            .registerMesh(f.recipe.sourceBoundAsset), .addBalloon(shape: .round, color: .ice, count: 3)])
        XCTAssertFalse(pending.materialPreflightState.pending.isEmpty)
        let before = pending.materialPreflightState
        XCTAssertThrowsError(try pending.makeOrdinaryFluidStartupCapability())
        XCTAssertEqual(pending.materialPreflightState, before)
        try record("legacy_pending_and_staged_mint_refusals", ["pendingCount": before.pending.count,
            "liveCount": pending.balloonCount, "unchanged": before == pending.materialPreflightState])
    }
    func testCaptureCountLimitIsExplicitWithoutLegacyFallbackOrOwnerPoison() throws {
        let f = try fixture()
        let first = try begin(f)
        let id = try XCTUnwrap(first.balloons.first?.id)
        let body = try XCTUnwrap(f.world.body(of: id))
        let gas = try XCTUnwrap(f.world.gasNetwork(of: id))
        // Exercise production ramp scheduling until the accepted persistence count bound is exceeded.
        // Live inventory is never replaced or truncated to manufacture the refusal.
        for n in 0...Ordinary1xFluidArchive.maximumRampsPerBody {
            gas.rampTotal(to: n % 2 == 0 ? .maximum : .empty, species: .helium, duration: 1, env: .standardAir)
        }
        XCTAssertThrowsError(try gas.ordinaryFluidPendingRampCount())
        let stocks = gas.mixtures
        let snapshot = try f.world.step(realElapsed: 10, obstacles: obstacles, commands: [])
        XCTAssertEqual(snapshot.ordinaryFluidCaptureFailure?.bodyID, id)
        XCTAssertEqual(snapshot.ordinaryFluidStartupState, .awaitingCompletion)
        XCTAssertNil(snapshot.balloons.first?.ordinaryFluidArchive)
        XCTAssertNil(snapshot.balloons.first?.ordinaryGasArchive)
        XCTAssertNil(f.world.firstProvenanceFrameFailure)
        XCTAssertTrue(f.world.body(of: id) === body); XCTAssertTrue(f.world.gasNetwork(of: id) === gas)
        XCTAssertEqual(gas.mixtures, stocks); XCTAssertEqual(snapshot.simTime, 0)
        XCTAssertThrowsError(try gas.ordinaryFluidPendingRampCount(), "Capture must not truncate live ramps")
        try record("capture_limit_explicit_no_fallback", ["body": id,
            "reason": try XCTUnwrap(snapshot.ordinaryFluidCaptureFailure).reason,
            "fluidPresent": snapshot.balloons.first?.ordinaryFluidArchive != nil,
            "legacyPresent": snapshot.balloons.first?.ordinaryGasArchive != nil,
            "sameOwner": f.world.body(of: id) === body, "stockUnchanged": gas.mixtures == stocks])
    }
    func testActualWorldContinuationMatchesIndependentGasNetworkUpdate() throws {
        let target = try fixture(), reference = try fixture()
        let targetBirth = try begin(target), referenceBirth = try begin(reference)
        let targetHeld = try complete(target, targetBirth), referenceHeld = try complete(reference, referenceBirth)
        try assertExact(targetHeld, target.archive, name: "continuation_target_zero")
        try assertExact(referenceHeld, reference.archive, name: "continuation_reference_zero")
        let id = try XCTUnwrap(referenceHeld.balloons.first?.id)
        let referenceGas = try XCTUnwrap(reference.world.gasNetwork(of: id))
        let dt = PhysicsWorld.substepDuration
        referenceGas.update(dt: dt, env: reference.world.currentEnvironment, settings: settings(),
            tensionScale: reference.world.materialGlobalOptions.tensionScale, nozzleOpen: false)
        let expected = try referenceGas.captureOrdinaryFluidArchive()
        let advanced = try target.world.step(realElapsed: dt, obstacles: obstacles, commands: [], maxSubsteps: 1)
        let actual = try XCTUnwrap(advanced.balloons.first?.ordinaryFluidArchive)
        let actualBytes = try bytes(actual), expectedBytes = try bytes(expected)
        try record("actual_world_vs_gas_update", ["actual": actualBytes, "expected": expectedBytes,
            "dtWord": String(dt.bitPattern, radix: 16), "timeWord": String(advanced.simTime.bitPattern, radix: 16)])
        XCTAssertEqual(advanced.simTime.bitPattern, dt.bitPattern)
        XCTAssertEqual(actualBytes, expectedBytes)
        XCTAssertNotEqual(actualBytes, try bytes(target.archive))
        XCTAssertNil(advanced.ordinaryFluidCaptureFailure)
    }
    func testActualConstructionFailureFreezesWithoutCompletedReceipt() throws {
        let f = try fixture()
        var observed: [String] = []
        f.world.materialBirthConstructionObserver = { phase, _, _ in
            observed.append(phase)
            if phase == "before_installation" { throw LocalNeckMaterialRecipe.Failure.invalidReference }
        }
        do { _ = try begin(f); XCTFail("Expected actual construction failure") }
        catch let failure as WorldStepFailure {
            XCTAssertTrue(observed.contains("before_installation"))
            XCTAssertEqual(failure.diagnosticSnapshot.ordinaryFluidStartupState, .failed)
            XCTAssertNotEqual(failure.diagnosticSnapshot.ordinaryBirthProgress?.phase, .succeeded)
            XCTAssertEqual(failure.diagnosticSnapshot.simTime, 0)
            XCTAssertTrue(failure.diagnosticSnapshot.balloons.isEmpty)
            try record("actual_construction_failure", ["reason": failure.reason, "observed": observed,
                "phase": failure.diagnosticSnapshot.ordinaryFluidStartupState.rawValue])
        }
        XCTAssertNotNil(f.world.firstProvenanceFrameFailure)
        XCTAssertThrowsError(try f.world.step(realElapsed: 1, obstacles: obstacles, commands: []))
    }
    #endif
}

extension FluidStartupTests {
    func testLegacyMissingGasDoesNotConstructTemporaryOwner() throws {
        let r = try recipe()
        let world = PhysicsWorld(settings: settings(), rng: .init(seed: 7),
            birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        var constructions = 0
        world.materialBirthConstructionObserver = { _, _, _ in
            constructions += 1; throw LocalNeckMaterialRecipe.Failure.invalidReference
        }
        let batch = Ordinary1xBirthBatch(revision: 1, purpose: .archive, requestedCount: 1, replaceAll: true)
        let result = try world.step(realElapsed: 0, obstacles: obstacles, commands: [
            .registerMesh(r.sourceBoundAsset), .ordinaryBeginBirthBatch(batch),
            .restoreBalloon(shape: .round, color: .ice, position: .init(x: 2, y: 2), fill: 1,
                species: .air, tied: true, autoInflating: false, layer: .normal,
                neckSoftnessDefault: 50, sizeScale: 0.75, sizeMultiplier: 1, ordinaryMaterialArchive: r.archiveIdentity),
            .ordinaryCommandFence(revision: 1)])
        XCTAssertEqual(constructions, 0); XCTAssertNil(world.firstProvenanceFrameFailure)
        XCTAssertEqual(result.ordinaryBirthProgress?.phase, .rejectedInvalidRequest)
        XCTAssertTrue(result.balloons.isEmpty)
        try record("legacy_missing_gas_order", ["constructions": constructions,
            "phase": try XCTUnwrap(result.ordinaryBirthProgress).phase.rawValue])
    }

    #if BALLOON_ORDINARY_LIQUID_DIAGNOSTIC
    func testProjectedWindowOverflowRefusesBeforeConnections() throws {
        let f = try fixture()
        var incoming = obstacles
        incoming.windows = [.init(id: 31, frame: .init(x: Double.greatestFiniteMagnitude * 0.75,
            y: 1, width: 1, height: 1))]
        let first = try begin(f, connections: 1, obstacles: incoming)
        let id = try XCTUnwrap(first.balloons.first?.id)
        let bad: [WorldCommand] = [.ordinaryBeginConnectionBatch(revision: 2, requestedCount: 1),
            .connectToWindow(id: id, windowID: 31, localPoint: .init(x: Double.greatestFiniteMagnitude, y: 0.5)),
            .ordinaryCommandFence(revision: 2)]
        try refusal(f, "finite_input_projected_overflow", commands: bad,
            control: .connections(capability: f.capability, revision: 2), obstacles: incoming)
        XCTAssertEqual(f.world.rubberBandCount, 0)
        incoming.windows = [.init(id: 31, frame: .init(x: 3, y: 1, width: 0.5, height: 0.5))]
        let repaired = try f.world.step(realElapsed: 10, obstacles: incoming, commands: [
            .ordinaryBeginConnectionBatch(revision: 2, requestedCount: 1),
            .connectToWindow(id: id, windowID: 31, localPoint: .init(x: 0.25, y: 0.25)),
            .ordinaryCommandFence(revision: 2)], fluidStartup: .connections(capability: f.capability, revision: 2))
        let final = try complete(f, repaired, revision: 2, obstacles: incoming)
        XCTAssertEqual(final.ordinaryFluidStartupState, .completed); XCTAssertEqual(final.connections.count, 1)
        try assertExact(final, f.archive, name: "window_corrected_replay")
    }
    func testCaptureBodyCountAdmissionBoundary() throws {
        let cases: [(Int, BalloonID?, Bool)] = [(0, nil, false), (200, 1, false),
            (201, 1, true), (Int.max, 1, true)]
        for (count, id, refused) in cases {
            let result = PhysicsWorld.ordinaryFluidCaptureAdmission(bodyCount: count, firstID: id)
            XCTAssertEqual(result != nil, refused)
            if refused { XCTAssertEqual(result?.bodyID, id); XCTAssertEqual(result?.reason, "fluid_body_capture_limit") }
            try record("capture_body_count_pure_boundary", ["count": count, "refused": result != nil,
                "reason": result?.reason ?? "admitted", "coverage": "pure helper used by makeSnapshot; no201-owner run"])
        }
        let f = try fixture()
        let snapshot = try begin(f)
        XCTAssertNil(snapshot.ordinaryFluidCaptureFailure)
        try assertExact(snapshot, f.archive, name: "actual_snapshot_under_body_limit")
    }
    func testMaterialMismatchAndMixedInventoryRefuseBeforeMutation() throws {
        let f = try fixture()
        var badMaterial = f.recipe.archiveIdentity; badMaterial.family = "heart"
        try adversarialBegin(f, request: adversarialRequest(f, material: badMaterial), name: "wrong_material_identity")
        let (_, gas) = try MeshInstantiation.makeBalloon(asset: f.recipe.sourceBoundAsset, sizeScale: 0.75)
        let mixed = WorldCommand.restoreBalloon(shape: .round, color: .ice, position: .init(x: 2, y: 2), fill: 1,
            species: .air, tied: true, autoInflating: false, layer: .normal,
            neckSoftnessDefault: 50, sizeScale: 0.75, sizeMultiplier: 1,
            ordinaryGasArchive: gas.ordinaryArchive, ordinaryMaterialArchive: f.recipe.archiveIdentity,
            ordinaryFluidArchive: f.archive)
        try adversarialBegin(f, request: mixed, name: "mixed_gas_fluid_payload")
        let final = try begin(f)
        XCTAssertEqual(final.ordinaryPublication, 2)
        try assertExact(final, f.archive, name: "valid_after_material_and_mixed_refusals")
    }
    #endif
}

#endif
