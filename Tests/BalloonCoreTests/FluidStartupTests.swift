#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation
import XCTest
@testable import BalloonCore

final class FluidStartupTests: XCTestCase {
    func settings() -> PhysicsSettings {
        var s = PhysicsSettings(); s.gravity = 0; s.softness = 50
        s.skinLeakEnabled = false; s.nozzleLeakEnabled = false; s.overInflationRecoverySlider = 0
        s.shapeSizeScale = [:]; s.globalSizeScale = 1; return s
    }
    var obstacles: ObstacleSnapshot { .init(displays: [.init(id: 1, frame: .init(x: 0, y: 0, width: 4, height: 4))]) }
    func recipe() throws -> LocalNeckMaterialRecipe {
        let root = URL(fileURLWithPath: try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_MATERIAL_RESOURCES"]))
        return try .prepare(indexData: Data(contentsOf: root.appendingPathComponent("NC7/accepted-index.json")),
            resourceData: Data(contentsOf: root.appendingPathComponent("NC7/assets/round.nc7geometry.json")),
            family: "round", policy: .current1xSingleBodyV1)
    }
    func record(_ name: String, _ values: [String: Any]) throws {
        var output = values; output["case"] = name
        let data = try JSONSerialization.data(withJSONObject: output, options: [.sortedKeys])
        XCTAssertLessThanOrEqual(data.count, 65536)
        guard data.count <= 65536 else { throw OrdinaryFluidStartupFailure(reason: "test_record_limit") }
        print("FLUID_STARTUP_ACTUAL " + String(decoding: data, as: UTF8.self))
    }
    func bytes(_ value: Ordinary1xFluidArchive) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
    func testDefaultProfileAndLegacyWorld() throws {
        let world = PhysicsWorld(settings: settings(), rng: .init(seed: 7))
        #if BALLOON_ORDINARY_LIQUID_DIAGNOSTIC
        _ = try world.makeOrdinaryFluidStartupCapability()
        let snapshot = try world.step(realElapsed: 3, obstacles: obstacles, commands: [])
        XCTAssertEqual(snapshot.ordinaryFluidStartupState, .setup); XCTAssertEqual(snapshot.simTime, 0)
        #else
        XCTAssertThrowsError(try world.makeOrdinaryFluidStartupCapability()) {
            XCTAssertEqual(($0 as? OrdinaryFluidStartupFailure)?.reason, "fluid_startup_profile_disabled")
        }
        let snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: [])
        XCTAssertEqual(snapshot.ordinaryFluidStartupState, .notSelected)
        #endif
        XCTAssertNil(world.firstProvenanceFrameFailure)
        try record("profile", ["state": snapshot.ordinaryFluidStartupState.rawValue, "time": snapshot.simTime,
            "publication": snapshot.ordinaryPublication])
    }

    #if !BALLOON_ORDINARY_LIQUID_DIAGNOSTIC
    func testLegacyGasOnlyArchiveWithoutCapability() throws {
        let r = try recipe()
        let (_, gas) = try MeshInstantiation.makeBalloon(asset: r.sourceBoundAsset, sizeScale: 0.75)
        let archive = gas.ordinaryArchive
        let world = PhysicsWorld(settings: settings(), rng: .init(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        let batch = Ordinary1xBirthBatch(revision: 1, purpose: .archive, requestedCount: 1, replaceAll: true)
        let snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.registerMesh(r.sourceBoundAsset),
            .ordinaryBeginBirthBatch(batch), .restoreBalloon(shape: .round, color: .ice, position: .init(x: 2, y: 2),
                fill: 999, species: .carbonDioxide, tied: true, autoInflating: false, layer: .normal,
                neckSoftnessDefault: 50, sizeScale: 0.75, sizeMultiplier: 1,
                ordinaryGasArchive: archive, ordinaryMaterialArchive: r.archiveIdentity), .ordinaryCommandFence(revision: 1)])
        let restored = try XCTUnwrap(snapshot.balloons.first)
        XCTAssertEqual(snapshot.ordinaryFluidStartupState, .notSelected)
        XCTAssertEqual(snapshot.ordinaryBirthProgress?.phase, .succeeded)
        XCTAssertNil(restored.ordinaryFluidArchive); XCTAssertNil(snapshot.ordinaryFluidCaptureFailure)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let actual = try encoder.encode(XCTUnwrap(restored.ordinaryGasArchive))
        let expected = try encoder.encode(archive)
        XCTAssertEqual(actual, expected); XCTAssertEqual(restored.ordinaryMaterialArchive, r.archiveIdentity)
        try record("legacy_gas_control", ["actual": String(decoding: actual, as: UTF8.self),
            "expected": String(decoding: expected, as: UTF8.self), "state": snapshot.ordinaryFluidStartupState.rawValue])
    }
    #endif

    #if BALLOON_ORDINARY_LIQUID_DIAGNOSTIC
    struct Fixture {
        let world: PhysicsWorld
        let capability: OrdinaryFluidStartupCapability
        let archive: Ordinary1xFluidArchive
        let recipe: LocalNeckMaterialRecipe
        let batch: Ordinary1xBirthBatch
        let commands: [WorldCommand]
    }
    func fixture(count: Int = 1, connections: Int = 0) throws -> Fixture {
        let r = try recipe()
        let (_, gas) = try MeshInstantiation.makeBalloon(asset: r.sourceBoundAsset, sizeScale: 0.75)
        var mixtures = gas.mixtures
        mixtures[gas.chamberIndices[0]].liquidVolume = 0.00003213
        var queues = Array(repeating: [Ordinary1xFluidArchive.Ramp](), count: mixtures.count)
        queues[gas.chamberIndices[0]] = [
            .init(deltaMoles: 0.0001, speciesID: "helium", deltaLiquid: -0.0, duration: 0.75, elapsed: 0.125, vented: false, drainsLiquidToEmpty: false),
            .init(deltaMoles: -0.0, speciesID: nil, deltaLiquid: 0.000001, duration: 1.5, elapsed: 0.25, vented: false, drainsLiquidToEmpty: false)]
        let archive = Ordinary1xFluidArchive(chamberIndices: gas.chamberIndices, mixtures: mixtures,
            autoInflateSpeciesID: "hydrogen", autoInflateEnabled: false, pendingByRegion: queues)
        let world = PhysicsWorld(settings: settings(), rng: .init(seed: 7), birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        let capability = try world.makeOrdinaryFluidStartupCapability()
        let setup = try world.step(realElapsed: 10, obstacles: obstacles, commands: [.applySettings(settings()), .registerMesh(r.sourceBoundAsset)])
        XCTAssertEqual(setup.simTime, 0); XCTAssertEqual(setup.ordinaryFluidStartupState, .setup)
        let batch = Ordinary1xBirthBatch(revision: 1, purpose: .archive, requestedCount: count, replaceAll: true)
        let requests: [WorldCommand] = (0..<count).map { ordinal in
            .restoreBalloon(shape: .round, color: .ice, position: .init(x: 1 + Double(ordinal) * 0.5, y: 2),
                fill: 999, species: .carbonDioxide, tied: true, autoInflating: false, layer: .normal,
                neckSoftnessDefault: 50, sizeScale: 0.75, sizeMultiplier: 1,
                ordinaryMaterialArchive: r.archiveIdentity, ordinaryFluidArchive: archive)
        }
        return Fixture(world: world, capability: capability, archive: archive, recipe: r, batch: batch,
            commands: [.ordinaryBeginBirthBatch(batch)] + requests + [.ordinaryCommandFence(revision: 1)])
    }
    func begin(_ f: Fixture, connections: Int = 0, obstacles incoming: ObstacleSnapshot? = nil) throws -> WorldSnapshot {
        try f.world.step(realElapsed: 10, obstacles: incoming ?? obstacles, commands: f.commands,
            fluidStartup: .begin(capability: f.capability, batch: f.batch, expectedConnectionCount: connections))
    }
    func ids(_ snapshot: WorldSnapshot) throws -> [BalloonID] {
        try XCTUnwrap(snapshot.ordinaryBirthProgress).results.sorted { $0.ordinal < $1.ordinal }.map(\.id)
    }
    func complete(_ f: Fixture, _ snapshot: WorldSnapshot, revision: UInt64? = nil,
                  obstacles incoming: ObstacleSnapshot? = nil) throws -> WorldSnapshot {
        try f.world.step(realElapsed: 10, obstacles: incoming ?? obstacles, commands: [],
            fluidStartup: .complete(capability: f.capability, birthRevision: 1, orderedBirthIDs: ids(snapshot), connectionRevision: revision))
    }
    func assertExact(_ snapshot: WorldSnapshot, _ expected: Ordinary1xFluidArchive, name: String) throws {
        XCTAssertEqual(snapshot.simTime.bitPattern, Double(0).bitPattern)
        XCTAssertNil(snapshot.ordinaryFluidCaptureFailure)
        for body in snapshot.balloons {
            let actual = try XCTUnwrap(body.ordinaryFluidArchive)
            let a = try bytes(actual), e = try bytes(expected)
            try record(name, ["id": body.id, "phase": snapshot.ordinaryFluidStartupState.rawValue,
                "actual": a, "expected": e, "publication": snapshot.ordinaryPublication])
            XCTAssertEqual(a, e); XCTAssertNil(body.ordinaryGasArchive)
        }
    }
    func refusal(_ f: Fixture, _ name: String, commands: [WorldCommand], control: OrdinaryFluidStartupControl? = nil,
                 obstacles incoming: ObstacleSnapshot? = nil) throws {
        let old = f.world.materialPreflightState
        let stocks = try (1...max(1, f.world.balloonCount)).compactMap { id in
            try f.world.gasNetwork(of: id).map { try bytes($0.captureOrdinaryFluidArchive()) }
        }
        var reason: String?
        do { _ = try f.world.step(realElapsed: 10, obstacles: incoming ?? obstacles, commands: commands, fluidStartup: control); XCTFail("accepted \(name)") }
        catch { reason = String(describing: error); XCTAssertFalse(error is WorldStepFailure) }
        XCTAssertEqual(old, f.world.materialPreflightState); XCTAssertNil(f.world.firstProvenanceFrameFailure)
        let after = try (1...max(1, f.world.balloonCount)).compactMap { id in
            try f.world.gasNetwork(of: id).map { try bytes($0.captureOrdinaryFluidArchive()) }
        }
        XCTAssertEqual(stocks, after)
        try record(name, ["refusal": try XCTUnwrap(reason), "stockUnchanged": stocks == after,
            "queueUnchanged": old == f.world.materialPreflightState])
    }
    func testMultiTickExactInventoryAndCompletion() throws {
        let f = try fixture(count: 3)
        var phases: [String] = []
        f.world.provenanceFailureInjector = { phase, _ in phases.append(phase); return nil }
        var snapshot = try begin(f)
        XCTAssertEqual(snapshot.balloons.count, 2); XCTAssertEqual(snapshot.ordinaryFluidStartupState, .restoring)
        try assertExact(snapshot, f.archive, name: "first_two")
        snapshot = try f.world.step(realElapsed: 40, obstacles: obstacles, commands: [])
        XCTAssertEqual(snapshot.balloons.count, 3); XCTAssertEqual(snapshot.ordinaryFluidStartupState, .awaitingCompletion)
        try assertExact(snapshot, f.archive, name: "third")
        for n in 0..<4 { XCTAssertEqual(phases.filter { $0 == "spawn_prewarm_\(n)" }.count, 3) }
        let incarnations = try snapshot.balloons.map { try XCTUnwrap(f.world.body(of: $0.id)).provenanceIncarnation }
        XCTAssertEqual(Set(incarnations).count, 3)
        let final = try complete(f, snapshot)
        XCTAssertEqual(final.ordinaryFluidStartupState, .completed)
        try assertExact(final, f.archive, name: "completion_zero_dt")
        try refusal(f, "reused_complete", commands: [], control: .complete(capability: f.capability,
            birthRevision: 1, orderedBirthIDs: ids(snapshot), connectionRevision: nil))
        let next = try f.world.step(realElapsed: PhysicsWorld.substepDuration, obstacles: obstacles, commands: [])
        XCTAssertGreaterThan(next.simTime, 0)
        let actual = try XCTUnwrap(next.balloons.first?.ordinaryFluidArchive)
        XCTAssertEqual(actual.pendingByRegion[actual.chamberIndices[0]][0].elapsed.bitPattern,
                       (0.125 + PhysicsWorld.substepDuration).bitPattern)
        try record("first_positive_dt", ["time": next.simTime, "archive": bytes(actual), "prewarms": phases])
    }
    func testWholeListAndCapabilityRefusals() throws {
        let f = try fixture()
        let other = try fixture()
        try refusal(f, "wrong_world", commands: f.commands, control: .begin(capability: other.capability, batch: f.batch, expectedConnectionCount: 0))
        try refusal(f, "missing_capability", commands: f.commands)
        try refusal(f, "removal_prefix", commands: [.removeBalloon(id: 1)] + f.commands,
            control: .begin(capability: f.capability, batch: f.batch, expectedConnectionCount: 0))
        try refusal(f, "premature_complete", commands: [], control: .complete(capability: f.capability, birthRevision: 1, orderedBirthIDs: [], connectionRevision: nil))
        var changed = settings(); changed.timeScale = 2
        try refusal(f, "changed_setup", commands: [.applySettings(changed)])
        XCTAssertThrowsError(try f.world.makeOrdinaryFluidStartupCapability())
        let snapshot = try begin(f)
        try refusal(f, "wrong_ids", commands: [], control: .complete(capability: f.capability, birthRevision: 1, orderedBirthIDs: [999], connectionRevision: nil))
        try refusal(f, "wrong_revision", commands: [], control: .complete(capability: f.capability, birthRevision: 2, orderedBirthIDs: ids(snapshot), connectionRevision: nil))
        _ = try complete(f, snapshot)
    }
    func testLiveAndUsedEmptyWorldRefuseBeforeRemoval() throws {
        let f = try fixture()
        let legacy = PhysicsWorld(settings: settings(), rng: .init(seed: 9))
        _ = try legacy.step(realElapsed: 0, obstacles: obstacles, commands: [.registerMesh(f.recipe.sourceBoundAsset), .addBalloon(shape: .round, color: .ice, count: 1)])
        let before = legacy.materialPreflightState
        XCTAssertThrowsError(try legacy.step(realElapsed: 0, obstacles: obstacles, commands: [.removeBalloon(id: 1)] + f.commands)) {
            XCTAssertTrue($0 is OrdinaryFluidStartupFailure)
        }
        XCTAssertEqual(legacy.materialPreflightState, before); XCTAssertEqual(legacy.balloonCount, 1)
        XCTAssertThrowsError(try legacy.makeOrdinaryFluidStartupCapability())
        let used = PhysicsWorld(settings: settings(), rng: .init(seed: 0))
        _ = try used.step(realElapsed: 0, obstacles: obstacles, commands: [])
        XCTAssertThrowsError(try used.makeOrdinaryFluidStartupCapability())
        XCTAssertThrowsError(try used.step(realElapsed: 0, obstacles: obstacles, commands: f.commands))
        try record("live_and_used_empty", ["count": legacy.balloonCount, "unchanged": before == legacy.materialPreflightState])
    }
    func testRopeAndSharedConnections() throws {
        let f = try fixture(count: 3)
        var snapshot = try begin(f, connections: 2)
        snapshot = try f.world.step(realElapsed: 7, obstacles: obstacles, commands: [])
        let birthIDs = try ids(snapshot)
        let commands: [WorldCommand] = [.ordinaryBeginConnectionBatch(revision: 2, requestedCount: 2),
            .connect(idA: birthIDs[0], idB: birthIDs[1]), .bindForever(ids: [birthIDs[1], birthIDs[2]]), .ordinaryCommandFence(revision: 2)]
        snapshot = try f.world.step(realElapsed: 7, obstacles: obstacles, commands: commands,
            fluidStartup: .connections(capability: f.capability, revision: 2))
        XCTAssertEqual(snapshot.connections.count, 1); XCTAssertEqual(snapshot.sharedNozzleNodes.count, 1)
        try assertExact(snapshot, f.archive, name: "connected_held")
        let final = try complete(f, snapshot, revision: 2)
        XCTAssertEqual(final.ordinaryFluidStartupState, .completed)
        try assertExact(final, f.archive, name: "connected_complete")
    }
    func testWindowDisappearsOnCompletion() throws {
        let f = try fixture()
        var incoming = obstacles
        incoming.windows = [.init(id: 31, frame: .init(x: 3, y: 1, width: 0.5, height: 0.5))]
        var snapshot = try begin(f, connections: 1, obstacles: incoming)
        let id = try XCTUnwrap(snapshot.balloons.first?.id)
        snapshot = try f.world.step(realElapsed: 1, obstacles: incoming, commands: [
            .ordinaryBeginConnectionBatch(revision: 2, requestedCount: 1),
            .connectToWindowEdge(id: id, windowID: 31, anchor: .init(edge: .left, t: 0.5)), .ordinaryCommandFence(revision: 2)],
            fluidStartup: .connections(capability: f.capability, revision: 2))
        var gone = obstacles; gone.removedWindowIDs = [31]
        try refusal(f, "window_missing_completion", commands: [], control: .complete(capability: f.capability,
            birthRevision: 1, orderedBirthIDs: ids(snapshot), connectionRevision: 2), obstacles: gone)
        let final = try complete(f, snapshot, revision: 2, obstacles: incoming)
        XCTAssertEqual(final.connections.count, 1); XCTAssertEqual(final.ordinaryFluidStartupState, .completed)
    }
    func testActualPrewarmFailureFreezesFreshWorld() throws {
        for ordinal in [1, 2] {
            let f = try fixture(count: 2)
            f.world.provenanceFailureInjector = { phase, id in
                phase == "spawn_prewarm_0" && id == ordinal ? "fluid_test_actual_prewarm_failure" : nil
            }
            do { _ = try begin(f); XCTFail("missing failure") }
            catch let failure as WorldStepFailure {
                XCTAssertEqual(failure.phase, "spawn_prewarm_0")
                XCTAssertEqual(failure.diagnosticSnapshot.ordinaryFluidStartupState, .failed)
                XCTAssertEqual(failure.completedGlobalSubsteps, 0)
                XCTAssertEqual(failure.diagnosticSnapshot.balloons.count, ordinal - 1)
                try record("actual_prewarm_failure", ["body": ordinal, "reason": failure.reason,
                    "phase": failure.phase, "retained": failure.diagnosticSnapshot.balloons.count])
            }
            XCTAssertNotNil(f.world.firstProvenanceFrameFailure)
            XCTAssertThrowsError(try f.world.step(realElapsed: 0, obstacles: obstacles, commands: []))
        }
    }
    #endif
}

#endif
