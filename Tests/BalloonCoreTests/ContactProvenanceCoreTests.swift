import XCTest
@testable import BalloonCore

final class ContactProvenanceCoreTests: XCTestCase {
    func makeBody() -> SoftBalloon {
        let q=ShapeBuilders.circle(vertexCount:16,radius:0.15,center:Vector2(x:2,y:2))
        let r=Region(name:"body",kind:.chamber,vertexIDs:Array(q.indices),
            standardArea:PolygonMath.signedArea(q),lambdaStd:BalloonCalibration.lambdaStd)
        return SoftBalloon(positions:q,regions:[r])
    }
    func quiet() -> SolverOptions {
        var o=SolverOptions(); o.gravityEnabled=false; o.buoyancyEnabled=false; o.dragEnabled=false
        o.shapeMatchingBeta=0; return o
    }
    func testConstructorRootAndNoTerminalCorrectionStillCommit() throws {
        let b=makeBody(), generation=b.provenanceCommittedGeneration
        XCTAssertNil(b.provenanceFailureReason)
        try b.beginSubstep(dt:1/240,env:.standardAir,options:quiet())
        try b.endSubstep(dt:1/240,options:quiet())
        XCTAssertEqual(b.provenanceCommittedGeneration,generation+1)
        XCTAssertNil(b.provenanceFailureReason)
    }
    func testTerminalFailureQuarantinesWithoutRootRebinding() throws {
        let b=makeBody(), generation=b.provenanceCommittedGeneration
        try b.beginSubstep(dt:1/240,env:.standardAir,options:quiet())
        XCTAssertThrowsError(try b.endSubstep(dt:1/240,options:quiet(),hardContactValidator:{_,_ in "injected_world_rejection"}))
        XCTAssertEqual(b.provenanceCommittedGeneration,generation)
        XCTAssertThrowsError(try b.beginSubstep(dt:1/240,env:.standardAir,options:quiet()))
        XCTAssertNotNil(b.provenanceFirstFailureWitness)
    }
    func testExplicitRebuildNewIncarnationAndUnknownHistory() throws {
        let b=makeBody(), old=b.provenanceIncarnation
        b.abortOpenSubstep(cause:"test_failure")
        try b.beginExplicitRebuild(reason:"test_reset")
        b.setPositions(b.positions,resetVelocity:true)
        try b.sealColdProvenance(reason:"test_reset")
        XCTAssertNotEqual(old,b.provenanceIncarnation)
        XCTAssertNil(b.provenanceFailureReason)
    }
    func testReadyPoseWriteRefusedAndCallbackMutationRefused() throws {
        let b=makeBody(), q=b.positions
        b.translate(by:Vector2(x:1,y:0))
        XCTAssertEqual(b.positions,q); XCTAssertNotNil(b.provenanceFailureReason)
        let c=makeBody()
        try c.beginSubstep(dt:1/240,env:.standardAir,options:quiet())
        XCTAssertThrowsError(try c.endSubstep(dt:1/240,options:quiet(),hardContactValidator:{_,_ in
            c.setVertex(0,position:c.positions[0]); return nil
        }))
    }
    func testWorldLedgerRetainedForAtomicTranslationAndFailure() throws {
        let b=makeBody(); try b.prepareProvenanceFrame(frameID:7)
        try b.beginSubstep(dt:1/240,env:.standardAir,options:quiet())
        try b.endSubstep(dt:1/240,options:quiet())
        let q=b.positions, generation=b.provenanceCommittedGeneration
        XCTAssertThrowsError(try b.translateCommitted(by:.zero,shiftPrevious:true,frameID:7,hardContactValidator:{_,_ in "injected_transform_rejection"}))
        XCTAssertEqual(b.positions,q); XCTAssertEqual(b.provenanceCommittedGeneration,generation)
        b.retireFrameLedger(frameID:7)
        XCTAssertThrowsError(try b.prepareProvenanceFrame(frameID:8))
    }
    func testMissingLedgerAfterExplicitResetCannotCommitTransform() throws {
        let b=makeBody(); try b.prepareProvenanceFrame(frameID:9)
        try b.beginExplicitRebuild(reason:"explicit_reset")
        try b.sealColdProvenance(reason:"explicit_reset")
        XCTAssertThrowsError(try b.translateCommitted(by:.zero,shiftPrevious:false,frameID:9,hardContactValidator:nil))
        b.retireFrameLedger(frameID:9)
    }
    func testNozzleMetadataMutationInValidatorCannotCommit() throws {
        let b=makeBody(), generation=b.provenanceCommittedGeneration
        try b.beginSubstep(dt:1/240,env:.standardAir,options:quiet())
        XCTAssertThrowsError(try b.endSubstep(dt:1/240,options:quiet(),hardContactValidator:{_,_ in
            let unchanged = b.nozzle; b.nozzle = unchanged; return nil
        }))
        XCTAssertEqual(b.provenanceCommittedGeneration,generation)
    }
    func testEligibilityPolicyChangeRestoreIsDetected() throws {
        let b=makeBody(), old=SoftBalloon.foldSelfIntersectionMinRing
        try b.beginSubstep(dt:1/240,env:.standardAir,options:quiet())
        XCTAssertThrowsError(try b.endSubstep(dt:1/240,options:quiet(),hardContactValidator:{_,_ in
            SoftBalloon.foldSelfIntersectionMinRing=old+1
            SoftBalloon.foldSelfIntersectionMinRing=old
            return nil
        }))
        XCTAssertNotNil(b.provenanceFailureReason)
    }
    func testCallbackCannotRetireWorldLedger() throws {
        let b=makeBody();try b.prepareProvenanceFrame(frameID:41)
        try b.beginSubstep(dt:1/240,env:.standardAir,options:quiet())
        XCTAssertThrowsError(try b.endSubstep(dt:1/240,options:quiet(),hardContactValidator:{_,_ in
            b.retireFrameLedger(frameID:41);return nil
        }))
        b.abortOpenSubstep(cause:"test_cleanup");b.retireFrameLedger(frameID:41)
    }
    func testForeignExecutorRefusalHasHonestUnavailableWitness() throws {
        let b=makeBody();try b.prepareProvenanceFrame(frameID:42)
        let done=expectation(description:"foreign writer refused")
        DispatchQueue.global().async {
            b.translate(by:Vector2(x:1,y:0));done.fulfill()
        }
        wait(for:[done],timeout:5)
        XCTAssertNotNil(b.provenanceFailureReason)
        XCTAssertEqual(b.provenanceFirstFailureWitness?["complete"] as? Bool,false)
        b.abortOpenSubstep(cause:"test_cleanup");b.retireFrameLedger(frameID:42)
    }

    func testExternalTranslationIsSeparateOneShotOwner() throws {
        let b=makeBody(), generation=b.provenanceCommittedGeneration
        try b.translateExternalCommitted(by:.zero,shiftPrevious:false,hardContactValidator:nil)
        XCTAssertEqual(b.provenanceCommittedGeneration,generation+1)
        try b.prepareProvenanceFrame(frameID:90)
        XCTAssertThrowsError(try b.translateExternalCommitted(by:.zero,shiftPrevious:false,hardContactValidator:nil))
        b.retireFrameLedger(frameID:90)
    }
    func testExternalTranslationRejectionRetainsCommittedPoseAndHistory() throws {
        let b=makeBody(), q=b.positions, history=b.previousPositions, generation=b.provenanceCommittedGeneration
        XCTAssertThrowsError(try b.translateExternalCommitted(by:.zero,shiftPrevious:true,hardContactValidator:{_,_ in "external_rejection"}))
        XCTAssertEqual(b.positions,q); XCTAssertEqual(b.previousPositions,history)
        XCTAssertEqual(b.provenanceCommittedGeneration,generation)
        XCTAssertNotNil(b.provenanceFirstFailureWitness)
    }

    func testProjectionCallbackCannotEndOrResetLifecycle() throws {
        for reset in [false,true] {
            let b=makeBody(), generation=b.provenanceCommittedGeneration
            XCTAssertThrowsError(try b.substep(dt:1/240,env:.standardAir,options:quiet(),contactProjection:{ body,_ in
                if reset { try? body.beginExplicitRebuild(reason:"forbidden_nested_reset") }
                else { try? body.endSubstep(dt:1/240,options:self.quiet()) }
            }))
            XCTAssertEqual(b.provenanceCommittedGeneration,generation)
            XCTAssertEqual(b.provenanceFailureReason,"contact_provenance_projection_lifecycle_reentry")
            XCTAssertThrowsError(try b.beginSubstep(dt:1/240,env:.standardAir,options:quiet()))
        }
    }
    func testObservationCannotResetAnotherCommittedBody() throws {
        let b=makeBody(), peer=makeBody(), generation=peer.provenanceCommittedGeneration
        let bits=peer.positions.flatMap{[$0.x.bitPattern,$0.y.bitPattern]}
        try b.beginSubstep(dt:1/240,env:.standardAir,options:quiet())
        XCTAssertThrowsError(try b.endSubstep(dt:1/240,options:quiet(),hardContactValidator:{_,_ in
            try? peer.beginExplicitRebuild(reason:"forbidden_peer_reset")
            return nil
        }))
        XCTAssertEqual(peer.provenanceCommittedGeneration,generation)
        XCTAssertEqual(peer.positions.flatMap{[$0.x.bitPattern,$0.y.bitPattern]},bits)
        XCTAssertNotNil(peer.provenanceFailureReason)
        XCTAssertNotNil(b.provenanceFailureReason)
    }
    func testAbortLeavesCommittedReadyPeerUnchanged() {
        let b=makeBody(), generation=b.provenanceCommittedGeneration
        b.abortOpenSubstep(cause:"another_body_failed")
        XCTAssertEqual(b.provenanceCommittedGeneration,generation)
        XCTAssertNil(b.provenanceFailureReason)
        XCTAssertNil(b.provenanceFirstFailureWitness)
    }
    func testInEpochRigidFallbackFailsBeforeHistoryAndSuccessCounter() throws {
        let b=makeBody(), oldThreshold=SoftBalloon.foldRigidFallbackSubsteps
        defer { SoftBalloon.foldRigidFallbackSubsteps=oldThreshold }
        SoftBalloon.foldRigidFallbackSubsteps=1
        try b.beginSubstep(dt:1/240,env:.standardAir,options:quiet())
        let q=b.positions
        b.setVertex(0,position:q[8]);b.setVertex(8,position:q[0])
        XCTAssertTrue(b.hasTrueSelfIntersection())
        let history=b.previousPositions.flatMap{[$0.x.bitPattern,$0.y.bitPattern]}
        let counter=SoftBalloon.diagnosticFoldResets
        b.foldRigidFallbackTick(env:.standardAir,options:quiet())
        XCTAssertEqual(b.provenanceFailureReason,"contact_provenance_in_epoch_rigid_reset_unsupported")
        XCTAssertEqual(b.previousPositions.flatMap{[$0.x.bitPattern,$0.y.bitPattern]},history)
        XCTAssertEqual(SoftBalloon.diagnosticFoldResets,counter)
        b.abortOpenSubstep(cause:"test_cleanup")
    }

    func testProjectionSwallowedPeerLifecycleRefusalFailsOwner() {
        let b=makeBody(), peer=makeBody(), generation=b.provenanceCommittedGeneration
        XCTAssertThrowsError(try b.substep(dt:1/240,env:.standardAir,options:quiet(),contactProjection:{_,_ in
            try? peer.beginExplicitRebuild(reason:"forbidden_projection_peer_reset")
        }))
        XCTAssertEqual(b.provenanceCommittedGeneration,generation)
        XCTAssertEqual(b.provenanceFailureReason,"contact_provenance_projection_lifecycle_reentry")
        XCTAssertEqual(peer.provenanceFailureReason,"contact_provenance_projection_lifecycle_reentry")
    }

}
