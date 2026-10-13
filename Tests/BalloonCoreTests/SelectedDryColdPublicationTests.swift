import Foundation
import XCTest
@testable import BalloonCore

#if DEBUG && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_NC7_ORDINARY1X_DAILY
final class SelectedDryColdPublicationTests: XCTestCase {
    private struct Fixture {
        let world: PhysicsWorld
        let obstacles: ObstacleSnapshot
        let first: WorldSnapshot
        var ids: [BalloonID] { first.balloons.map(\.id) }
    }
    private func born(count: Int = 1, capture: Bool = true) throws -> Fixture {
        let root = try XCTUnwrap(ProcessInfo.processInfo.environment["ORDINARY_BOUNDED_RESOURCES"])
        let base = URL(fileURLWithPath: root)
        let recipe = try LocalNeckMaterialRecipe.prepare(
            indexData: Data(contentsOf: base.appendingPathComponent("NC7/accepted-index.json")),
            resourceData: Data(contentsOf: base.appendingPathComponent("NC7/assets/round.nc7geometry.json")),
            family: "round", policy: .current1xSingleBodyV1)
        var settings = PhysicsSettings()
        settings.gravity = 0; settings.softness = 50
        settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false
        settings.globalSizeScale = 1; settings.shapeSizeScale = [:]
        settings.overInflationRecoverySlider = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7),
            birthMaterialPolicies: [.round: .authenticatedLocalNeck(recipe)],
            selectedDryReferenceBirths: true, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 6, height: 4))], windows: [])
        var commands: [WorldCommand] = [.registerMesh(recipe.sourceBoundAsset), .setNextGas(species: .air),
            .ordinaryBeginBirthBatch(.init(revision: 1, purpose: .birth, requestedCount: count, replaceAll: false))]
        for i in 0..<count {
            commands.append(.positionedBirth(shape: .round, color: .ice,
                placement: .init(position: .init(x: 1 + Double(i), y: 2), layer: .normal,
                                 neckSoftnessDefault: 50, sizeScale: 1)))
        }
        commands.append(.ordinaryCommandFence(revision: 1))
        let first = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands,
                                   captureSelectedDryCold: capture)
        return Fixture(world: world, obstacles: obstacles, first: first)
    }
    private func step(_ f: Fixture, _ commands: [WorldCommand] = [], elapsed: Double = 0,
                      capture: Bool = true) throws -> WorldSnapshot {
        try f.world.step(realElapsed: elapsed, obstacles: f.obstacles, commands: commands,
                         captureSelectedDryCold: capture)
    }
    private func publication(_ snapshot: WorldSnapshot) throws -> SelectedDryColdPublication {
        XCTAssertNil(snapshot.selectedDryColdCaptureFailure)
        let value = try XCTUnwrap(snapshot.selectedDryColdPublication)
        XCTAssertTrue(value.matches(snapshot))
        return value
    }
    func testSuccessfulPublicationAfterActualFrameRetirement() throws {
        let f = try born(), before = try publication(f.first)
        let snapshot = try step(f, elapsed: PhysicsWorld.substepDuration)
        let captured = try publication(snapshot)
        XCTAssertGreaterThan(captured.publication, before.publication)
        XCTAssertGreaterThan(captured.attemptedFrame, before.attemptedFrame)
        XCTAssertEqual(captured.settings, f.world.settings)
        XCTAssertEqual(captured.inventoriesByBalloonID.count, 1)
        for id in f.ids {
            let payload = try XCTUnwrap(captured.inventoriesByBalloonID[id])
            XCTAssertEqual(try payload.decodedInventory(), try f.world.captureSelectedDryColdInventory(id))
            // This gate itself requires provenanceFrameID == nil.
            _ = try XCTUnwrap(f.world.body(of: id)).selectedColdCaptureIdentity()
        }
    }
    func testStaleForeignAndChangedEnvelopeCannotMatch() throws {
        let f = try born(), first = try publication(f.first)
        let next = try step(f)
        XCTAssertFalse(first.matches(next))
        XCTAssertFalse(try publication(next).matches(f.first))
        let foreign = try born()
        XCTAssertFalse(first.matches(foreign.first))
        var changed = f.first
        changed.balloons[0].retreatDisabled.toggle()
        XCTAssertFalse(first.matches(changed))
        changed = f.first; changed.ordinaryNextGasSpeciesID = "helium"
        XCTAssertFalse(first.matches(changed))
        changed = f.first; changed.ordinaryPublication += 1
        XCTAssertFalse(first.matches(changed))
    }
    func testFailedPublicationDiagnosticCannotCarryCapture() throws {
        let f = try born(), accepted = try publication(f.first)
        f.world.provenanceFailureInjector = { _, _ in "selected_capture_test_failure" }
        defer { f.world.provenanceFailureInjector = nil }
        XCTAssertThrowsError(try step(f, elapsed: PhysicsWorld.substepDuration)) { error in
            guard let failure = error as? WorldStepFailure else { return XCTFail("Expected World failure: \(error)") }
            XCTAssertNil(failure.diagnosticSnapshot.selectedDryColdPublication)
            XCTAssertNil(failure.diagnosticSnapshot.selectedDryColdCaptureFailure)
            XCTAssertFalse(accepted.matches(failure.diagnosticSnapshot))
        }
        XCTAssertNotNil(f.world.firstProvenanceFrameFailure)
        XCTAssertTrue(accepted.matches(f.first))
        XCTAssertThrowsError(try step(f))
    }
    func testSwallowedReentryAtLastCaptureHookFailsPublication() throws {
        let f = try born()
        var visited = 0
        f.world.selectedColdCaptureObserver = { _ in
            visited += 1
            _ = try? f.world.step(realElapsed: 0, obstacles: f.obstacles, commands: [])
            return nil
        }
        defer { f.world.selectedColdCaptureObserver = nil }
        XCTAssertThrowsError(try step(f)) { error in
            guard let failure = error as? WorldStepFailure else { return XCTFail("Expected World failure: \(error)") }
            XCTAssertEqual(failure.reason, "reentrant_world_step")
            XCTAssertNil(failure.diagnosticSnapshot.selectedDryColdPublication)
        }
        XCTAssertEqual(visited, 1)
        XCTAssertNotNil(f.world.firstProvenanceFrameFailure)
    }
    func testPendingConnectionsRefuseCaptureWithoutFailingPhysics() throws {
        let f = try born()
        let pending = try step(f, [.ordinaryBeginConnectionBatch(revision: 2, requestedCount: 0)])
        XCTAssertNil(pending.selectedDryColdPublication)
        XCTAssertNotNil(pending.selectedDryColdCaptureFailure)
        XCTAssertNil(f.world.firstProvenanceFrameFailure)
        _ = try publication(step(f, [.ordinaryCommandFence(revision: 2)]))
    }
    func testFailedConnectionResultCannotPassByCount() throws {
        let f = try born()
        let snapshot = try step(f, [.ordinaryBeginConnectionBatch(revision: 2, requestedCount: 1),
            .connect(idA: f.ids[0], idB: f.ids[0] + 1000), .ordinaryCommandFence(revision: 2)])
        let receipt = try XCTUnwrap(snapshot.ordinaryConnectionReceipt)
        XCTAssertEqual(receipt.results.count, receipt.requestedCount)
        XCTAssertNil(receipt.results[0].connectionID)
        XCTAssertNil(receipt.results[0].sharedMembers)
        XCTAssertNil(snapshot.selectedDryColdPublication)
        XCTAssertNotNil(snapshot.selectedDryColdCaptureFailure)
        XCTAssertNil(f.world.firstProvenanceFrameFailure)
    }
    func testSuccessfulLinkAndLaterDisconnectPreserveExactEnvelope() throws {
        let f = try born(count: 2)
        let linked = try step(f, [.ordinaryBeginConnectionBatch(revision: 2, requestedCount: 1),
            .connect(idA: f.ids[0], idB: f.ids[1]), .ordinaryCommandFence(revision: 2)])
        let capture = try publication(linked)
        XCTAssertEqual(linked.connections.count, 1)
        var changed = linked; changed.connections = []
        XCTAssertFalse(capture.matches(changed))
        let unlinked = try step(f, [.disconnectConnection(id: try XCTUnwrap(linked.connections.first?.id))])
        _ = try publication(unlinked)
        XCTAssertTrue(unlinked.connections.isEmpty)
    }
    func testCaptureIsAtomicWhenSecondBodyFails() throws {
        let f = try born(count: 2)
        var visited: [BalloonID] = []
        f.world.selectedColdCaptureObserver = { id in
            visited.append(id)
            return visited.count == 2 ? "second_body_capture_refused" : nil
        }
        let snapshot = try step(f)
        f.world.selectedColdCaptureObserver = nil
        XCTAssertEqual(visited, f.ids)
        XCTAssertNil(snapshot.selectedDryColdPublication)
        XCTAssertEqual(snapshot.selectedDryColdCaptureFailure, "second_body_capture_refused")
        XCTAssertNil(f.world.firstProvenanceFrameFailure)
        XCTAssertEqual(try publication(step(f)).inventoriesByBalloonID.count, 2)
    }
    func testStrictTaggedPayloadRejectsMalformedData() throws {
        let f = try born(), capture = try publication(f.first)
        let value = try XCTUnwrap(capture.inventoriesByBalloonID[f.ids[0]])
        let data = value.encoded()
        XCTAssertEqual(try SelectedDryColdPayload.decode(data), value)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let original = object
        let edits: [(inout [String: Any]) -> Void] = [
            { $0["schemaVersion"] = 2 }, { $0["kind"] = "legacy" }, { $0["extra"] = true },
            { $0.removeValue(forKey: "inventory") },
            { var inner = $0["inventory"] as! [String: Any]; inner["owner"] = "forged"; $0["inventory"] = inner },
            { var inner = $0["inventory"] as! [String: Any]; inner["neckDefault"] = "7ff0000000000000"; $0["inventory"] = inner }
        ]
        for edit in edits {
            object = original; edit(&object)
            XCTAssertThrowsError(try SelectedDryColdPayload.decode(JSONSerialization.data(withJSONObject: object)))
        }
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertThrowsError(try SelectedDryColdPayload.decode(Data(("{\"kind\":\"duplicate\"," + text.dropFirst()).utf8)))
        XCTAssertThrowsError(try SelectedDryColdPayload.decode(Data(text.replacingOccurrences(of: "\"schemaVersion\":1", with: "\"schemaVersion\":1.0").utf8)))
        XCTAssertThrowsError(try SelectedDryColdPayload.decode(Data(text.replacingOccurrences(of: "\"tied\":true", with: "\"tied\":true,\"tied\":false").utf8)))
        XCTAssertThrowsError(try SelectedDryColdPayload.decode(data + Data(" trailing".utf8)))
    }
    func testDefaultOffAndCaptureDoNotChangePhysicsOrLegacyFields() throws {
        let plain = try born(capture: false), captured = try born(capture: true)
        XCTAssertNil(plain.first.selectedDryColdPublication)
        XCTAssertNil(plain.first.selectedDryColdCaptureFailure)
        for _ in 0..<2 {
            let a = try step(plain, elapsed: PhysicsWorld.substepDuration, capture: false)
            let b = try step(captured, elapsed: PhysicsWorld.substepDuration)
            _ = try publication(b)
            XCTAssertEqual(a.balloons, b.balloons)
            XCTAssertEqual(a.connections, b.connections)
            XCTAssertEqual(a.simTime.bitPattern, b.simTime.bitPattern)
            let bodyA = try XCTUnwrap(plain.world.body(of: plain.ids[0]))
            let bodyB = try XCTUnwrap(captured.world.body(of: captured.ids[0]))
            XCTAssertEqual(bodyA.positions, bodyB.positions)
            XCTAssertEqual(bodyA.velocities, bodyB.velocities)
            XCTAssertEqual(bodyA.provenanceCommittedGeneration, bodyB.provenanceCommittedGeneration)
        }
    }
}
#endif
