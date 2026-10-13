// Isolated cloud test draft. Swift compiler unavailable: none of these ran.
import Foundation
import XCTest
@testable import BalloonCore

#if DEBUG
final class WorldProvenanceFailureTests: XCTestCase {
    private var obstacles: ObstacleSnapshot {
        ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1,
            frame: BoardRect(x: 0, y: 0, width: 4, height: 4))], windows: [])
    }
    private func fixture() throws -> (PhysicsWorld, WorldSnapshot) {
        var settings = PhysicsSettings()
        settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 710))
        _ = try world.step(realElapsed: 0, obstacles: obstacles,
            commands: [.addBalloon(shape: .round, color: .ice, count: 3)])
        // Existing birth scheduler admits at most two per tick.
        let accepted = try world.step(realElapsed: 0, obstacles: obstacles, commands: [])
        XCTAssertEqual(world.allIDs.count, 3)
        return (world, accepted)
    }
    private func reject(_ operation: () throws -> WorldSnapshot) throws -> WorldStepFailure {
        do {
            _ = try operation()
            XCTFail("Expected an explicit partial-progress failure")
            throw ContactLifecycleFailure(reason: "test_expected_world_failure")
        } catch let failure as WorldStepFailure { return failure }
    }
    private func generations(_ world: PhysicsWorld) -> [UInt64] {
        world.allIDs.map { world.body(of: $0)!.provenanceCommittedGeneration }
    }

    func testFirstMiddleAndLastBeginFailureClosesOpenPeers() throws {
        for ordinal in 0..<3 {
            let (world, accepted) = try fixture()
            let ids = world.allIDs
            let before = generations(world)
            world.provenanceFailureInjector = { phase, id in
                phase == "begin_substep" && id == ids[ordinal] ? "injected_begin_\(ordinal)" : nil
            }
            let eventStart = world.provenancePhaseEvents.count
            let failure = try reject { try world.step(realElapsed: 1 / 60.0, obstacles: obstacles, commands: []) }
            XCTAssertEqual(failure.reason, "injected_begin_\(ordinal)")
            XCTAssertEqual(failure.completedGlobalSubsteps, 0)
            XCTAssertEqual(failure.publishedTime, accepted.simTime)
            XCTAssertEqual(failure.diagnosticSnapshot.simTime, accepted.simTime)
            XCTAssertEqual(generations(world), before)
            XCTAssertFalse(world.provenancePhaseEvents.dropFirst(eventStart).contains("shared_contacts"))
            for id in ids.prefix(ordinal) {
                XCTAssertNotNil(world.body(of: id)!.provenanceFailureReason, "Earlier Open peer must be quarantined")
            }
            let count = world.provenancePhaseEvents.count
            let again = try reject { try world.step(realElapsed: 1, obstacles: obstacles, commands: []) }
            XCTAssertEqual(again.reason, failure.reason)
            XCTAssertEqual(again.attemptedFrame, failure.attemptedFrame)
            XCTAssertEqual(world.provenancePhaseEvents.count, count, "No automatic retry")
        }
    }

    func testFirstMiddleAndLastTerminalFailurePreservesCommittedPeers() throws {
        for ordinal in 0..<3 {
            let (world, accepted) = try fixture()
            let ids = world.allIDs
            let before = generations(world)
            world.provenanceFailureInjector = { phase, id in
                phase == "end_substep" && id == ids[ordinal] ? "injected_terminal_\(ordinal)" : nil
            }
            let failure = try reject { try world.step(realElapsed: 1 / 240.0, obstacles: obstacles, commands: []) }
            XCTAssertEqual(failure.reason, "injected_terminal_\(ordinal)")
            XCTAssertEqual(failure.completedGlobalSubsteps, 0)
            XCTAssertEqual(failure.publishedTime, accepted.simTime)
            for i in ids.indices {
                let body = world.body(of: ids[i])!
                XCTAssertEqual(body.provenanceCommittedGeneration, before[i] + (i < ordinal ? 1 : 0))
                if i >= ordinal { XCTAssertNotNil(body.provenanceFailureReason) }
            }
        }
    }

    func testSharedPhaseFailureClosesAllOpenPeers() throws {
        let (world, _) = try fixture()
        world.provenanceFailureInjector = { phase, _ in phase == "shared_contacts" ? "injected_shared" : nil }
        let start = world.provenancePhaseEvents.count
        let failure = try reject { try world.step(realElapsed: 1 / 240.0, obstacles: obstacles, commands: []) }
        XCTAssertEqual(failure.reason, "injected_shared")
        XCTAssertFalse(world.provenancePhaseEvents.dropFirst(start).contains("end_substep"))
        for id in world.allIDs { XCTAssertNotNil(world.body(of: id)!.provenanceFailureReason) }
    }

    func testSecondSubstepFailureReportsPartialProgressWithoutFullTime() throws {
        let (world, accepted) = try fixture()
        var sharedVisits = 0
        world.provenanceFailureInjector = { phase, _ in
            if phase == "shared_contacts" { sharedVisits += 1 }
            return sharedVisits == 2 ? "injected_second_substep" : nil
        }
        let failure = try reject { try world.step(realElapsed: 2 / 240.0, obstacles: obstacles, commands: []) }
        XCTAssertEqual(failure.completedGlobalSubsteps, 1)
        XCTAssertEqual(failure.diagnosticSnapshot.simTime, accepted.simTime)
        XCTAssertEqual(failure.requestedDelta, 2 / 240.0)
    }

    func testEachPrewarmFailureRejectsBirthBeforePublication() throws {
        for index in 0..<4 {
            let world = PhysicsWorld(settings: PhysicsSettings(), rng: RandomSource(seed: 710))
            world.provenanceFailureInjector = { phase, _ in phase == "spawn_prewarm_\(index)" ? "injected_prewarm" : nil }
            let failure = try reject { try world.step(realElapsed: 0, obstacles: obstacles,
                commands: [.addBalloon(shape: .round, color: .ice, count: 1)]) }
            XCTAssertEqual(failure.phase, "spawn_prewarm_\(index)")
            XCTAssertEqual(world.balloonCount, 0)
            XCTAssertTrue(failure.diagnosticSnapshot.balloons.isEmpty)
            XCTAssertNotNil(failure.bodyIncarnation)
        }
    }

    func testRejectedFrameClampDoesNotShiftHistoryOrPublishSuccessLog() throws {
        let (world, accepted) = try fixture()
        let id = world.allIDs[0]
        var beforePose: [Vector2] = []
        var beforeHistory: [Vector2] = []
        var generation: UInt64 = 0
        world.provenanceFrameClampProbe = (id, Vector2(x: 0.03125, y: 0))
        world.provenanceTransformRejection = "injected_transform_world_gate"
        world.provenanceFailureInjector = { phase, bodyID in
            if phase == "frame_clamp", bodyID == id, let body = world.body(of: id) {
                beforePose = body.positions; beforeHistory = body.previousPositions
                generation = body.provenanceCommittedGeneration
            }
            return nil
        }
        let failure = try reject { try world.step(realElapsed: 1 / 240.0, obstacles: obstacles, commands: []) }
        let body = try XCTUnwrap(world.body(of: id))
        XCTAssertEqual(failure.phase, "frame_clamp")
        XCTAssertEqual(failure.completedGlobalSubsteps, 1)
        XCTAssertEqual(failure.publishedTime, accepted.simTime)
        XCTAssertEqual(body.positions, beforePose)
        XCTAssertEqual(body.previousPositions, beforeHistory)
        XCTAssertEqual(body.provenanceCommittedGeneration, generation)
        XCTAssertEqual(world.frameDisplacementClampCount, 0)
        XCTAssertTrue(world.frameDisplacementClampLog.isEmpty)
    }
    func testLastTerminalCallbackCannotSwallowWorldReentryAndPublishSuccess() throws {
        let (world, accepted) = try fixture()
        let last = try XCTUnwrap(world.body(of: world.allIDs.last!))
        let oldHook = SoftBalloon.diagnosticStageHook
        defer { SoftBalloon.diagnosticStageHook = oldHook }
        var rejectedReentry = false
        SoftBalloon.diagnosticStageHook = { stage, body in
            guard body === last, stage == "7.5夹持后" else { return }
            do {
                _ = try world.step(realElapsed: 1 / 240.0, obstacles: self.obstacles, commands: [])
                XCTFail("Reentry must reject")
            } catch { rejectedReentry = true }
        }
        let failure = try reject { try world.step(realElapsed: 1 / 240.0, obstacles: obstacles, commands: []) }
        XCTAssertTrue(rejectedReentry)
        XCTAssertEqual(failure.reason, "reentrant_world_step")
        XCTAssertEqual(failure.completedGlobalSubsteps, 0)
        XCTAssertEqual(failure.diagnosticSnapshot.simTime, accepted.simTime)
    }

    func testLastTerminalObserverCannotRebuildAlreadyCommittedPeer() throws {
        let (world, accepted) = try fixture()
        let first = try XCTUnwrap(world.body(of: world.allIDs.first!))
        let last = try XCTUnwrap(world.body(of: world.allIDs.last!))
        let oldHook = SoftBalloon.diagnosticStageHook
        defer { SoftBalloon.diagnosticStageHook = oldHook }
        var refused = false
        var pose: [Vector2] = []
        var generation: UInt64 = 0
        var incarnation = first.provenanceIncarnation
        SoftBalloon.diagnosticStageHook = { stage, body in
            guard body === last, stage == "7.5夹持后" else { return }
            pose = first.positions; generation = first.provenanceCommittedGeneration
            incarnation = first.provenanceIncarnation
            do {
                try first.beginExplicitRebuild(reason: "forbidden_cross_peer_observer_reset")
                try first.sealColdProvenance(reason: "forbidden_cross_peer_observer_seal")
                XCTFail("Observation must not rebuild a committed peer")
            } catch { refused = true }
        }
        let failure = try reject { try world.step(realElapsed: 1 / 240.0, obstacles: obstacles, commands: []) }
        XCTAssertTrue(refused)
        XCTAssertEqual(first.positions, pose)
        XCTAssertEqual(first.provenanceCommittedGeneration, generation)
        XCTAssertEqual(first.provenanceIncarnation, incarnation)
        XCTAssertEqual(failure.diagnosticSnapshot.simTime, accepted.simTime)
        XCTAssertEqual(failure.completedGlobalSubsteps, 0)
    }

    func testTransformCallbackCannotSwallowWorldReentryAndCommit() throws {
        let (world, accepted) = try fixture()
        let id = world.allIDs[0]
        var pose: [Vector2] = []
        var history: [Vector2] = []
        var generation: UInt64 = 0
        var rejectedReentry = false
        world.provenanceFrameClampProbe = (id, Vector2(x: 0.03125, y: 0))
        world.provenanceTransformObserver = {
            let body = world.body(of: id)!
            pose = body.positions; history = body.previousPositions
            generation = body.provenanceCommittedGeneration
            do {
                _ = try world.step(realElapsed: 1 / 240.0, obstacles: self.obstacles, commands: [])
                XCTFail("Reentry must reject")
            } catch { rejectedReentry = true }
        }
        let failure = try reject { try world.step(realElapsed: 1 / 240.0, obstacles: obstacles, commands: []) }
        let body = world.body(of: id)!
        XCTAssertTrue(rejectedReentry)
        XCTAssertEqual(body.positions, pose)
        XCTAssertEqual(body.previousPositions, history)
        XCTAssertEqual(body.provenanceCommittedGeneration, generation)
        XCTAssertEqual(world.frameDisplacementClampCount, 0)
        XCTAssertTrue(world.frameDisplacementClampLog.isEmpty)
        XCTAssertEqual(failure.diagnosticSnapshot.simTime, accepted.simTime)
    }

    func testStandaloneRejectionPropagatesAndCannotStartAnotherProjection() throws {
        let (world, _) = try fixture()
        let body = try XCTUnwrap(world.body(of: world.allIDs[0]))
        let generation = body.provenanceCommittedGeneration
        var options = SolverOptions()
        options.gravityEnabled = false
        options.buoyancyEnabled = false
        var validatorVisits = 0
        XCTAssertThrowsError(try body.substep(dt: 1 / 240.0, env: .standardAir, options: options,
            hardContactValidator: { _, _ in
                validatorVisits += 1
                return "injected_standalone_terminal"
            }))
        XCTAssertGreaterThan(validatorVisits, 0)
        let firstReason = body.provenanceFailureReason
        XCTAssertNotNil(firstReason)
        XCTAssertEqual(body.provenanceCommittedGeneration, generation)
        var projectedAgain = false
        XCTAssertThrowsError(try body.substep(dt: 1 / 240.0, env: .standardAir, options: options,
            contactProjection: { _, _ in projectedAgain = true }))
        XCTAssertFalse(projectedAgain)
        XCTAssertEqual(body.provenanceFailureReason, firstReason)
    }

    func testFailureEnvelopeSerializesDiagnosticStatusAndFirstCause() throws {
        let (world, _) = try fixture()
        world.provenanceFailureInjector = { phase, _ in phase == "shared_contacts" ? "original_shared_failure" : nil }
        let failure = try reject { try world.step(realElapsed: 1 / 240.0, obstacles: obstacles, commands: []) }
        let data = try failure.diagnosticData(sourceID: "isolated-test-source")
        let value = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(value["schema"] as? String, "ordinary-owner-failure-v1")
        XCTAssertEqual(value["status"] as? String, "FAILED_PARTIAL_PROGRESS")
        XCTAssertEqual(value["acceptedFrame"] as? Bool, false)
        XCTAssertEqual(value["reason"] as? String, "original_shared_failure")
        XCTAssertEqual(value["sourceID"] as? String, "isolated-test-source")
        XCTAssertEqual(value["completedGlobalSubsteps"] as? Int, 0)
    }

    func testExternalOneShotTransportDoesNotInventSimulationTimeOrFrameLedger() throws {
        let (world, accepted) = try fixture()
        let id = world.allIDs[0]
        let body = world.body(of: id)!
        let before = body.provenanceCommittedGeneration
        let history = body.previousPositions
        try world.translate(id: id, by: .zero)
        XCTAssertEqual(body.provenanceCommittedGeneration, before + 1)
        XCTAssertEqual(body.previousPositions, history)
        let after = try world.step(realElapsed: 0, obstacles: obstacles, commands: [])
        XCTAssertEqual(after.simTime, accepted.simTime)
        XCTAssertEqual(after.tick, accepted.tick + 1, "Only the explicit zero-time step publishes a tick")
    }

    func testExternalTransportRejectionLeavesPoseAndHistoryCommittedAndStopsWorld() throws {
        let (world, accepted) = try fixture()
        let id = world.allIDs[0]
        let body = world.body(of: id)!
        let pose = body.positions, history = body.previousPositions
        let generation = body.provenanceCommittedGeneration
        world.provenanceTransformRejection = "injected_external_world_gate"
        XCTAssertThrowsError(try world.translate(id: id, by: Vector2(x: 0.03125, y: 0)))
        let failure = try XCTUnwrap(world.firstProvenanceFrameFailure)
        XCTAssertEqual(failure.phase, "external_transport")
        XCTAssertEqual(failure.requestedDelta, 0)
        XCTAssertEqual(failure.publishedTime, accepted.simTime)
        XCTAssertEqual(body.positions, pose)
        XCTAssertEqual(body.previousPositions, history)
        XCTAssertEqual(body.provenanceCommittedGeneration, generation)
        let again = try reject { try world.step(realElapsed: 1 / 240.0, obstacles: obstacles, commands: []) }
        XCTAssertEqual(again.reason, failure.reason)
    }

    func testPureCurrentGateContextMatchesExistingFrameForAllBoundaryModes() throws {
        for mode in BoundaryMode.allCases {
            var settings = PhysicsSettings()
            settings.gravity = 0; settings.boundaryMode = mode
            let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 711))
            let obs = ObstacleSnapshot(timestamp: 0, displays: [
                DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4)),
                DisplayRegion(id: 2, frame: BoardRect(x: 4, y: 0, width: 4, height: 4))
            ], windows: [WindowObstacle(id: 9, frame: BoardRect(x: 20, y: 20, width: 1, height: 1))])
            _ = try world.step(realElapsed: 0, obstacles: obs,
                commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
            world.provenanceCheckGateContextParity = true
            _ = try world.step(realElapsed: 1 / 240.0, obstacles: obs, commands: [])
            XCTAssertEqual(world.provenanceGateContextParity.count, 1)
            XCTAssertTrue(world.provenanceGateContextParity.allSatisfy { $0 }, "mode=\(mode)")
            XCTAssertTrue(world.provenancePureContextPreservedCaches.allSatisfy { $0 })
        }
    }

    func testZeroTimeCurrentGateContextHasFreshWindowRampWithoutCacheMutation() throws {
        let oldRamp = PhysicsWorld.newWindowRampSeconds
        defer { PhysicsWorld.newWindowRampSeconds = oldRamp }
        PhysicsWorld.newWindowRampSeconds = 0.25
        let (world, accepted) = try fixture()
        let id = world.allIDs[0]
        var updated = obstacles
        updated.windows = [WindowObstacle(id: 7, frame: BoardRect(x: 20, y: 20, width: 1, height: 1))]
        let snapshot = try world.step(realElapsed: 0, obstacles: updated, commands: [])
        let gate = try XCTUnwrap(world.debugExternalHardGate(id: id))
        XCTAssertEqual(snapshot.simTime, accepted.simTime)
        XCTAssertEqual(gate.windows, 1)
        XCTAssertEqual(gate.ramps, [0])
        XCTAssertTrue(gate.unchanged)
    }

    func testZeroTimeMovedWindowCannotReuseStaleStaticGateCache() throws {
        let oldRamp = PhysicsWorld.newWindowRampSeconds
        defer { PhysicsWorld.newWindowRampSeconds = oldRamp }
        PhysicsWorld.newWindowRampSeconds = 0
        let (world, _) = try fixture()
        let id = world.allIDs[0]
        var updated = obstacles
        updated.windows = [WindowObstacle(id: 7, frame: BoardRect(x: 21, y: 20, width: 1, height: 1),
            previousFrame: BoardRect(x: 20, y: 20, width: 1, height: 1))]
        _ = try world.step(realElapsed: 0, obstacles: updated, commands: [])
        let gate = try XCTUnwrap(world.debugExternalHardGate(id: id))
        XCTAssertEqual(gate.rejection, "unsupported_moving_window")
        XCTAssertEqual(gate.movements, [Vector2(x: 1, y: 0)])
        XCTAssertTrue(gate.unchanged)
    }

    func testCurrentGateRecomputesSoftDragAndRemovalApplicabilityWithoutPhysics() throws {
        var settings = PhysicsSettings(); settings.gravity = 0; settings.boundaryMode = .soft
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 711))
        _ = try world.step(realElapsed: 0, obstacles: obstacles,
            commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = world.allIDs[0]
        let body = world.body(of: id)!
        let outside = body.positions.map { $0 + Vector2(x: 100, y: 100) }
        XCTAssertEqual(world.debugExternalHardGate(id: id, positions: outside)?.rejection, "world_hard_wall_penetration")
        _ = try world.step(realElapsed: 0, obstacles: obstacles,
            commands: [.dragBegin(id: id, worldPoint: body.centroid)])
        let dragging = try XCTUnwrap(world.debugExternalHardGate(id: id, positions: outside))
        XCTAssertEqual(dragging.walls, 0); XCTAssertNil(dragging.rejection); XCTAssertTrue(dragging.unchanged)
        _ = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.dragEnd, .removeBalloon(id: id)])
        let removing = try XCTUnwrap(world.debugExternalHardGate(id: id, positions: outside))
        XCTAssertEqual(removing.walls, 0); XCTAssertNil(removing.rejection); XCTAssertTrue(removing.unchanged)
        XCTAssertFalse(removing.rigid, "A layer with only a removing body has no fill membership")
        world.provenanceCheckGateContextParity = true
        _ = try world.step(realElapsed: 1 / 240.0, obstacles: obstacles, commands: [])
        XCTAssertEqual(world.provenanceGateContextParity, [true])
    }

}
#endif
