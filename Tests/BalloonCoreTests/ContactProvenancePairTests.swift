import XCTest
@testable import BalloonCore

// Source-prepared parity fixtures. Native/cloud Swift execution is not claimed.
final class ContactProvenancePairTests: XCTestCase {
    func q(_ y: Double, _ x: Double = -0.5) -> [CoveragePoint] {
        [CoveragePoint(-1,0),CoveragePoint(1,0),CoveragePoint(x,y),CoveragePoint(x+1,y)]
    }
    func run(_ a: [CoveragePoint], _ b: [CoveragePoint], _ state: CoveragePairState? = nil,
             limit: Int = 1024, depth: Int = 36) -> CoveragePairOutput {
        let binding = CoverageRequestBinding(startBits:a.flatMap{[$0.x.bitPattern,$0.y.bitPattern]},
            endBits:b.flatMap{[$0.x.bitPattern,$0.y.bitPattern]},key:CoveragePair(0,1,2,3),state:state,
            generation:0,bodyIncarnation:UUID(uuidString:"00000000-0000-0000-0000-000000000001")!,
            eligibilityPolicy:[1],topologyVersion:0,initializing:state == nil,maxDepth:depth,maxNodes:limit)
        return reviewedCoveragePairCertifier()(CoveragePairInput(start:a,end:b,binding:binding))
    }
    func testTwoEpochFlipRejectedWithoutDowngrade() {
        let first = run(q(1),q(0)); XCTAssertEqual(first.state,.ordered(edge:0,sign:1))
        let flip = run(q(0),q(-1),first.state)
        XCTAssertTrue(flip.weakCertified); XCTAssertNil(flip.state); XCTAssertNotNil(flip.rejection)
        let same = run(q(0),q(1),first.state); XCTAssertEqual(same.state,.free)
    }
    func testUnknownWeakContactAndFiniteReleaseReacquisition() {
        let cold = run(q(0),q(0)); XCTAssertEqual(cold.state,.unoriented)
        let release = run(q(0),q(-1),cold.state); XCTAssertEqual(release.state,.free)
        let again = run(q(-1),q(0),release.state); XCTAssertEqual(again.state,.ordered(edge:0,sign:-1))
        let collinear = run(q(0,2),q(0),.free); XCTAssertEqual(collinear.state,.unoriented)
    }
    func testPlateauSlideAndFiniteBypass() {
        let ordered = CoveragePairState.ordered(edge:0,sign:1)
        XCTAssertEqual(run(q(0),q(0,0),ordered).state,ordered)
        let release = run(q(0),q(0,2),ordered); XCTAssertEqual(release.state,.free)
        XCTAssertEqual(run(q(0,2),q(-1,2),release.state).state,.free)
    }
    func testColdStructuralChartReselectionParity() {
        let a = [CoveragePoint(0.1,0.2),CoveragePoint(0.7,0.8),CoveragePoint(0.7,0.8),CoveragePoint(0.2,1.1)]
        let result = run(a,a)
        XCTAssertEqual(result.state,.ordered(edge:0,sign:1))
        XCTAssertEqual(result.weakNodes+result.orderedNodes,2)
    }
    func testOriginalWeakRotationRejectionRemainsMandatory() {
        let a=[CoveragePoint(-1,0),CoveragePoint(1,0),CoveragePoint(-1,0),CoveragePoint(1,0)]
        let b=[CoveragePoint(0,-1),CoveragePoint(0,1),CoveragePoint(0,-1),CoveragePoint(0,1)]
        let result=run(a,b,.ordered(edge:0,sign:1))
        XCTAssertNil(result.state); XCTAssertFalse(result.weakCertified)
    }
    func testPairBudgetDepthAndMalformedStateFailClosed() {
        XCTAssertNil(run(q(1),q(0),nil,limit:1).state)
        XCTAssertNil(run(q(0),q(-1),.ordered(edge:0,sign:1),depth:0).state)
        XCTAssertNil(run(q(0),q(0),.ordered(edge:0,sign:0)).state)
        XCTAssertNil(run(q(0),q(0),.ordered(edge:2,sign:1)).state)
    }
    func testStoredTranslationExactAndUnequalRounding() {
        let a=[CoveragePoint(1,2),CoveragePoint(1.5,2.5),CoveragePoint(2,3)]
        let b=a.map{CoveragePoint($0.x+0.125,$0.y-0.25)}
        XCTAssertTrue(ContactProvenancePair.exactTranslation(from:a,to:b))
        let d=Double.ulpOfOne, x=[CoveragePoint(1,2),CoveragePoint(2,3)]
        XCTAssertFalse(ContactProvenancePair.exactTranslation(from:x,to:x.map{CoveragePoint($0.x+d,$0.y)}))
        XCTAssertFalse(ContactProvenancePair.exactTranslation(from:[CoveragePoint(-1,0)],to:[CoveragePoint(1,0)]))
    }
    func testStrictFixedAxisProofCannotUseTouchOrEndpointOnlySeparation() {
        let successors=[1,0,3,2]
        let pair=SoftBalloon.RestorationPair(i:0,j:2,edge:0,a:2,b:3,sign:1)
        let a=q(1).map{Vector2(x:$0.x,y:$0.y)}, touch=q(0).map{Vector2(x:$0.x,y:$0.y)}
        let safe=q(2).map{Vector2(x:$0.x,y:$0.y)}
        guard let normal=SoftBalloon.restorationFixedAxisNormal(pair,reference:a,successors:successors) else {
            XCTFail("strict epoch normal missing"); return
        }
        XCTAssertTrue(SoftBalloon.restorationFixedAxisSeparates(pair,normal:normal,from:a,to:safe,successors:successors))
        XCTAssertFalse(SoftBalloon.restorationFixedAxisSeparates(pair,normal:normal,from:a,to:touch,successors:successors))
        XCTAssertFalse(SoftBalloon.restorationFixedAxisSeparates(pair,normal:normal,from:touch,to:safe,successors:successors))
        XCTAssertNil(SoftBalloon.restorationFixedAxisNormal(pair,reference:touch,successors:successors))
    }
    func testPhysicalCallbackCannotEraseTouchingOrderedOwner() throws {
        let pair=CoveragePair(0,1,2,3), successors=[1,0,3,2]
        let selected=SoftBalloon.RestorationPair(i:0,j:2,edge:0,a:2,b:3,sign:1)
        let start=q(1), touch=q(0), wrong=q(-1)
        let owner=try SparseContactCoverage(pose:start,pairs:[pair],topologyVersion:0,eligibilityPolicy:[1])
        let cold=try owner.propose(start,certify:reviewedCoveragePairCertifier())
        _ = try owner.commit(cold,target:start,otherGates:true)
        let arrival=try owner.propose(touch,certify:reviewedCoveragePairCertifier())
        let root=try owner.commit(arrival,target:touch,otherGates:true)
        XCTAssertEqual(try owner.state(for:pair,in:root),.ordered(edge:0,sign:1))
        let a=touch.map{Vector2(x:$0.x,y:$0.y)}, b=wrong.map{Vector2(x:$0.x,y:$0.y)}
        XCTAssertThrowsError(try owner.propose(wrong) { input in
            SoftBalloon.provenancePhysicalPairCertificate(input,from:a,to:b,successors:successors,proved:[selected])
        })
        XCTAssertTrue(owner.committed === root)
        XCTAssertEqual(try owner.state(for:pair,in:root),.ordered(edge:0,sign:1))
        XCTAssertEqual(root.poseBits,touch.flatMap{[$0.x.bitPattern,$0.y.bitPattern]})
    }
    func testPhysicalCallbackReconcilesRetainedOrderOnlyWithClosedStrictProof() throws {
        let pair=CoveragePair(0,1,2,3), successors=[1,0,3,2]
        // Diagonal parallel segments have overlapping swept axis-aligned boxes,
        // so this specifically exercises the stored-normal proof kind.
        let start=[CoveragePoint(-1,-1),CoveragePoint(1,1),CoveragePoint(-0.5,0),CoveragePoint(0.5,1)]
        let target=[CoveragePoint(-1,-1),CoveragePoint(1,1),CoveragePoint(-0.5,0.25),CoveragePoint(0.5,1.25)]
        let selected=SoftBalloon.RestorationPair(i:0,j:2,edge:0,a:2,b:3,sign:1)
        let owner=try SparseContactCoverage(pose:start,pairs:[pair],topologyVersion:0,eligibilityPolicy:[1])
        // Component fixture: a valid but nonminimal retained ordered record at
        // a strictly separated entry. No production root restoration is exposed.
        let cold=try owner.propose(start) { input in
            CoveragePairOutput(state:.ordered(edge:0,sign:1),binding:input.binding,
                weakCertified:true,weakNodes:1,orderedNodes:1)
        }
        let root=try owner.commit(cold,target:start,otherGates:true)
        let a=start.map{Vector2(x:$0.x,y:$0.y)}, b=target.map{Vector2(x:$0.x,y:$0.y)}
        let next=try owner.propose(target) { input in
            let result=SoftBalloon.provenancePhysicalPairCertificate(input,from:a,to:b,successors:successors,proved:[selected])
            XCTAssertEqual(result.state,.free); XCTAssertEqual(result.weakNodes+result.orderedNodes,0)
            return result
        }
        XCTAssertTrue(owner.committed === root)
        let final=try owner.commit(next,target:target,otherGates:true)
        XCTAssertEqual(try owner.state(for:pair,in:final),.free)
        XCTAssertEqual(final.generation,root.generation+1)
    }

    func testPhysicalFastProofRejectsMalformedBindings() {
        let a=q(1), b=q(2), va=a.map{Vector2(x:$0.x,y:$0.y)}, vb=b.map{Vector2(x:$0.x,y:$0.y)}
        let selected=SoftBalloon.RestorationPair(i:0,j:2,edge:0,a:2,b:3,sign:1)
        for defect in 0..<5 {
            let binding=CoverageRequestBinding(startBits:a.flatMap{[$0.x.bitPattern,$0.y.bitPattern]},
                endBits:b.flatMap{[$0.x.bitPattern,$0.y.bitPattern]},key:CoveragePair(0,1,2,3),
                state:defect == 2 ? nil : (defect == 4 ? .ordered(edge:0,sign:0) : .free),generation:0,
                bodyIncarnation:UUID(),eligibilityPolicy:defect == 3 ? [] : [1],topologyVersion:0,
                initializing:false,maxDepth:defect == 0 ? 37 : 36,maxNodes:defect == 1 ? 0 : 1024)
            let result=SoftBalloon.provenancePhysicalPairCertificate(CoveragePairInput(start:a,end:b,binding:binding),
                from:va,to:vb,successors:[1,0,3,2],proved:[selected])
            XCTAssertNil(result.state); XCTAssertNotNil(result.rejection)
        }
    }

    func testOriginalSweptBoxProofCompletesOwnerCoverageAtZeroNodes() throws {
        let pair=CoveragePair(0,1,2,3), start=q(1), target=q(2), successors=[1,0,3,2]
        let owner=try SparseContactCoverage(pose:start,pairs:[pair],topologyVersion:0,eligibilityPolicy:[1])
        let cold=try owner.propose(start) { input in
            CoveragePairOutput(state:.ordered(edge:0,sign:1),binding:input.binding,weakCertified:true,weakNodes:1,orderedNodes:1)
        }
        let old=try owner.commit(cold,target:start,otherGates:true)
        let a=start.map{Vector2(x:$0.x,y:$0.y)}, b=target.map{Vector2(x:$0.x,y:$0.y)}
        let original=SoftBalloon.certifyBodyMotion(from:a,to:b,successors:successors) { $0 == 0 && $1 == 2 }
        XCTAssertTrue(original.accepted); XCTAssertEqual(original.nodes,0)
        let next=try owner.propose(target) { input in
            let result=SoftBalloon.provenancePhysicalPairCertificate(input,from:a,to:b,successors:successors,proved:[])
            XCTAssertEqual(result.state,.free); XCTAssertEqual(result.weakNodes+result.orderedNodes,original.nodes)
            return result
        }
        XCTAssertTrue(owner.committed === old)
        let final=try owner.commit(next,target:target,otherGates:true)
        XCTAssertEqual(final.pairs,[pair]); XCTAssertEqual(try owner.state(for:pair,in:final),.free)
        let crossing=q(-1), c=crossing.map{Vector2(x:$0.x,y:$0.y)}
        XCTAssertThrowsError(try owner.propose(crossing) { input in
            SoftBalloon.provenancePhysicalPairCertificate(input,from:b,to:c,successors:successors,proved:[])
        })
        XCTAssertTrue(owner.committed === final)
    }
    func testSweptBoxCannotHideNonfiniteEndpoint() {
        var a=q(1); a[0]=CoveragePoint(Double.nan,0)
        let b=q(2), va=a.map{Vector2(x:$0.x,y:$0.y)}, vb=b.map{Vector2(x:$0.x,y:$0.y)}
        let binding=CoverageRequestBinding(startBits:a.flatMap{[$0.x.bitPattern,$0.y.bitPattern]},
            endBits:b.flatMap{[$0.x.bitPattern,$0.y.bitPattern]},key:CoveragePair(0,1,2,3),state:.free,generation:0,
            bodyIncarnation:UUID(),eligibilityPolicy:[1],topologyVersion:0,initializing:false,maxDepth:36,maxNodes:1024)
        let result=SoftBalloon.provenancePhysicalPairCertificate(CoveragePairInput(start:a,end:b,binding:binding),
            from:va,to:vb,successors:[1,0,3,2],proved:[])
        XCTAssertNil(result.state); XCTAssertEqual(result.rejection,"physical_pair_binding")
    }

}
