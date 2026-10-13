// SOURCE DRAFT ONLY: not compiled or executed. Include with draft source in a test target.
// Scripted callback checks ownership behavior; it is NOT a geometry certificate.
import XCTest
import Foundation
@testable import BalloonCore

final class SparseContactCoverageTests: XCTestCase {
    let p = CoveragePair(0,1,2,3)
    func q(_ y: Double) -> [CoveragePoint] { [.init(-1,0),.init(1,0),.init(-0.5,y),.init(0.5,y)] }
    func owner(_ y: Double = 1, records: Int = 32_640, nodes: Int = 100_000) throws -> SparseContactCoverage {
        try .init(pose:q(y),pairs:[p],topologyVersion:0,eligibilityPolicy:[1],recordLimit:records,totalNodeLimit:nodes)
    }
    func reply(_ r: CoveragePairInput, _ state: CoveragePairState) -> CoveragePairOutput {
        .init(state:state,binding:r.binding,weakCertified:true,weakNodes:1,orderedNodes:0)
    }
    func scripted(_ r: CoveragePairInput) -> CoveragePairOutput {
        let y = r.end[2].y
        if let prior = r.binding.state, case .ordered = prior, y < 0 {
            return .init(state:nil,binding:nil,weakCertified:true,weakNodes:1,orderedNodes:1,rejection:"scripted wrong departure")
        }
        if y != 0 { return reply(r,.free) }
        if r.binding.initializing { return reply(r,.unoriented) }
        if r.binding.state == .unoriented { return reply(r,.unoriented) }
        return reply(r,.ordered(edge:0,sign:1))
    }
    @discardableResult func accept(_ o: SparseContactCoverage, _ y: Double) throws -> CoverageRoot {
        let s = try o.propose(q(y),certify:scripted)
        try o.commit(s,target:q(y),otherGates:true)
        return try o.begin(epoch:q(y))
    }
    func testTwoEpochFlipAndRollback() throws {
        let o=try owner(); try accept(o,1); let r=try accept(o,0)
        XCTAssertThrowsError(try o.propose(q(-1),certify:scripted)); XCTAssertTrue(o.committed === r)
    }
    func testSameSideDepartureFree() throws {
        let o=try owner(); try accept(o,1); try accept(o,0); let r=try accept(o,1)
        XCTAssertEqual(try o.state(for:p,in:r),.free); XCTAssertTrue(r.episodes.isEmpty)
    }
    func testStationaryNoMotionCommit() throws {
        let o=try owner(0); for _ in 0..<6 { try accept(o,0) }
        XCTAssertEqual(o.committed?.generation,6); XCTAssertEqual(o.committed?.episodes.first?.state,.unoriented)
    }
    func testLateGateRejectKeepsCacheNotLivePose() throws {
        let o=try owner(); let r=try accept(o,1); let s=try o.propose(q(0),certify:scripted)
        XCTAssertThrowsError(try o.commit(s,target:q(0),otherGates:false))
        XCTAssertTrue(o.committed === r); XCTAssertThrowsError(try o.begin(epoch:q(0)))
    }
    func testPartialAndInterruptedCoverage() throws {
        let o=try owner(); let r=try accept(o,1)
        XCTAssertThrowsError(try o.propose(q(1),certify:{ _ in .init(state:nil,binding:nil,weakCertified:false,weakNodes:1,orderedNodes:0,rejection:"interrupted") }))
        XCTAssertTrue(o.committed === r) // no partial traversal or external coverage-list API
    }
    func testMissingRoot() throws { let o=try owner(); XCTAssertThrowsError(try o.begin(epoch:q(1))) }
    func testStaleBinding() throws { let o=try owner(); try accept(o,1); XCTAssertThrowsError(try o.begin(epoch:q(2))) }
    func testPolicyRequiredAndResetNewEligibility() throws {
        XCTAssertThrowsError(try SparseContactCoverage(pose:q(0),pairs:[p],topologyVersion:0,eligibilityPolicy:[]))
        let o=try SparseContactCoverage(pose:q(0),pairs:[],topologyVersion:0,eligibilityPolicy:[1]); try accept(o,0)
        try o.reset(pose:q(0),pairs:[p],topologyVersion:0,eligibilityPolicy:[2]); try accept(o,0)
        XCTAssertEqual(o.committed?.episodes.first?.state,.unoriented)
    }
    func testRecordOverflowNoEviction() throws {
        let o=try owner(records:0); let r=try accept(o,1)
        XCTAssertThrowsError(try o.propose(q(0),certify:scripted)); XCTAssertTrue(o.committed === r)
    }
    func testWorkAndPairOverflow() throws {
        let o=try owner(nodes:0); XCTAssertThrowsError(try o.propose(q(1),certify:scripted))
        XCTAssertThrowsError(try SparseContactCoverage(pose:q(1),pairs:Array(repeating:p,count:32_641),topologyVersion:0,eligibilityPolicy:[1]))
    }
    func testStaleStageAndForgery() throws {
        let o=try owner(); try accept(o,1); let a=try o.propose(q(0),certify:scripted); o.discard(a); try accept(o,1)
        XCTAssertThrowsError(try o.commit(a,target:q(0),otherGates:true))
        // Public construction of CoverageStage/Root is unavailable.
    }
    func testResetInvalidatesStage() throws {
        let o=try owner(); let s=try o.propose(q(1),certify:scripted)
        try o.reset(pose:q(0),pairs:[p],topologyVersion:1,eligibilityPolicy:[1])
        XCTAssertThrowsError(try o.commit(s,target:q(1),otherGates:true))
    }
    func testRootRecordLossRejected() throws {
        let o=try owner(); let old=try accept(o,0); try o.reset(pose:q(0),pairs:[p],topologyVersion:0,eligibilityPolicy:[1]); try accept(o,0)
        XCTAssertThrowsError(try o.state(for:p,in:old)) // detached roots cannot authorize omissions
    }
    func testWrongTargetAndOwner() throws {
        let a=try owner(), b=try owner(); let s=try a.propose(q(0),certify:scripted)
        XCTAssertThrowsError(try b.commit(s,target:q(0),otherGates:true))
        XCTAssertThrowsError(try a.commit(s,target:q(1),otherGates:true))
    }
    func testSignedZeroExactBodyBinding() throws {
        let o=try owner(); try accept(o,1); var z=q(1); z[0] = .init(-1,-0.0)
        XCTAssertThrowsError(try o.begin(epoch:z))
    }
    func testDenseOracleDeterministicMerge() throws {
        // Author-supplied factory ports the reviewed adapter. No scripted math here.
        let certify = reviewedCoveragePairCertifier()
        let second=CoveragePair(4,5,6,7), cross=CoveragePair(0,1,6,7)
        let pairs=[p,second,cross].sorted()
        func body(_ a: Double, _ b: Double) -> [CoveragePoint] {
            q(a)+q(b).map { CoveragePoint($0.x+10,$0.y) }
        }
        func bits(_ points:[CoveragePoint]) -> [UInt64] { points.flatMap { [$0.x.bitPattern,$0.y.bitPattern] } }
        var current=body(1,1), dense:[CoveragePair:CoveragePairState]?=nil, generation:UInt64=0
        let o=try SparseContactCoverage(pose:current,pairs:Array(pairs.reversed()),topologyVersion:7,eligibilityPolicy:[4,5,5])
        let oracleIncarnation=UUID()
        var seed:UInt64=455
        for index in 0..<100 {
            seed = seed &* 6364136223846793005 &+ 1
            let values:[Double]=[0,0.25,1,-1]
            let target = index % 2 == 0 ? body(1,1) : body(values[Int(seed % 4)],values[Int((seed >> 4) % 4)])
            var next:[CoveragePair:CoveragePairState]=[:], denseAccepted=true
            for pair in pairs {
                let a=pair.vertices.map { current[$0] }, b=pair.vertices.map { target[$0] }
                let binding=CoverageRequestBinding(startBits:bits(a),endBits:bits(b),key:pair,state:dense?[pair],
                    generation:generation,bodyIncarnation:oracleIncarnation,eligibilityPolicy:[4,5,5],
                    topologyVersion:7,initializing:dense == nil,maxDepth:36,maxNodes:1024)
                let result=certify(CoveragePairInput(start:a,end:b,binding:binding))
                guard result.rejection == nil, result.weakCertified, result.binding == binding,
                      let state=result.state else { denseAccepted=false; break }
                next[pair]=state
            }
            var stage:CoverageStage?
            do { stage=try o.propose(target,certify:certify) } catch { stage=nil }
            XCTAssertEqual(stage != nil,denseAccepted,"candidate \(index)")
            if let stage {
                try o.commit(stage,target:target,otherGates:true)
                let root=try o.begin(epoch:target)
                for pair in pairs { XCTAssertEqual(try o.state(for:pair,in:root),next[pair]) }
                generation += 1; dense=next; current=target
                XCTAssertEqual(root.generation,generation); XCTAssertEqual(root.poseBits,bits(target))
                XCTAssertEqual(root.episodes.map(\.pair),root.episodes.map(\.pair).sorted())
            }
        }
    }
    func testEmptyEligibleSetComplete() throws {
        let o=try SparseContactCoverage(pose:q(0),pairs:[],topologyVersion:0,eligibilityPolicy:[1]); let r=try accept(o,0)
        XCTAssertTrue(r.episodes.isEmpty)
    }
    func testInvalidTopology() throws {
        for pairs in [[p,p],[CoveragePair(0,1,2,2)],[CoveragePair(0,1,2,9)]] {
            XCTAssertThrowsError(try SparseContactCoverage(pose:q(0),pairs:pairs,topologyVersion:0,eligibilityPolicy:[1]))
        }
    }
    func testPendingStageBound() throws {
        let o=try owner(); let s=try o.propose(q(1),certify:scripted)
        XCTAssertThrowsError(try o.propose(q(1),certify:scripted)); o.discard(s)
        for _ in 1..<14 { let s=try o.propose(q(1),certify:scripted); o.discard(s) }
        XCTAssertThrowsError(try o.propose(q(1),certify:scripted))
    }
    func testGenerationOverflow() throws {
#if DEBUG
        let o=try owner(); try accept(o,1); try o._testOnlySetGeneration(UInt64.max)
        XCTAssertThrowsError(try o.propose(q(1),certify:scripted))
#else
        XCTFail("Generation-overflow test requires the DEBUG-only internal fixture.")
#endif
    }
    func testLaterPairFailurePublishesNothing() throws {
        let pts=q(1)+q(1), second=CoveragePair(4,5,6,7)
        let o=try SparseContactCoverage(pose:pts,pairs:[second,p],topologyVersion:0,eligibilityPolicy:[1]); var count=0
        XCTAssertThrowsError(try o.propose(pts,certify:{ r in
            count += 1
            if count == 2 { return .init(state:nil,binding:nil,weakCertified:false,weakNodes:1,orderedNodes:0,rejection:"later pair") }
            return self.reply(r,.ordered(edge:0,sign:1))
        })); XCTAssertNil(o.committed); XCTAssertEqual(count,2)
    }
    func testMalformedLookupAdapter() throws {
        let o=try owner()
        XCTAssertThrowsError(try o.propose(q(1),certify:{ self.reply($0,.ordered(edge:0,sign:0)) }))
    }
    func testHardBudgetCeilings() throws {
        XCTAssertThrowsError(try owner(records:32_641)); XCTAssertThrowsError(try owner(nodes:100_001))
    }
    func testActualOwnedPoseBinding() throws {
        // pose has a private setter; external live pose is checked on begin.
        let o=try owner(); try accept(o,1); XCTAssertThrowsError(try o.begin(epoch:q(2)))
    }
    func testInitialStageSourceBinding() throws {
        let o=try owner(); let s=try o.propose(q(1),certify:scripted)
        try o.reset(pose:q(1),pairs:[p],topologyVersion:0,eligibilityPolicy:[2])
        XCTAssertThrowsError(try o.commit(s,target:q(1),otherGates:true))
    }
    func testExternalLedgerSurvivesCommit() throws {
        var calls=0
        let o=try SparseContactCoverage(pose:q(1),pairs:[p],topologyVersion:0,eligibilityPolicy:[1],
            chargeExternalAttempt:{ calls += 1; return calls <= 1 })
        try accept(o,1)
        XCTAssertThrowsError(try o.propose(q(1),certify:scripted)); XCTAssertEqual(calls,2)
    }
    func testRejectedOneNodeOverrunIsCharged() throws {
        var nodes=0
        let o=try SparseContactCoverage(pose:q(1),pairs:[p],topologyVersion:0,eligibilityPolicy:[1],
            chargeExternalNodes:{ nodes += $0; return true })
        XCTAssertThrowsError(try o.propose(q(1),certify:{ r in
            .init(state:nil,binding:nil,weakCertified:false,weakNodes:r.binding.maxNodes+1,
                  orderedNodes:0,rejection:"node limit")
        })); XCTAssertEqual(nodes,1025); XCTAssertNil(o.committed)
    }
    func testCallbackResetReentryRefused() throws {
        let o=try owner()
        let s=try o.propose(q(1),certify:{ r in
            do {
                try o.reset(pose:self.q(0),pairs:[self.p],topologyVersion:0,eligibilityPolicy:[2])
                XCTFail("Reset reentry must be refused")
            } catch {
                // Expected refusal; keep the certificate callback nonthrowing.
            }
            return self.reply(r,.free)
        })
        try o.commit(s,target:q(1),otherGates:true)
    }

    func testExactTranslationPreservesEpisodesWithoutAttemptCharge() throws {
        var attempts=0
        let o=try SparseContactCoverage(pose:q(0),pairs:[p],topologyVersion:0,eligibilityPolicy:[1],
            chargeExternalAttempt:{ attempts += 1; return true })
        let old=try accept(o,0), target=q(0).map { CoveragePoint($0.x+0.125,$0.y) }
        let stage=try o.proposeTranslation(target,certifyExactTranslation:{ ContactProvenancePair.exactTranslation(from:$0,to:$1) })
        try o.commit(stage,target:target,otherGates:true)
        XCTAssertEqual(attempts,1); XCTAssertEqual(o.committed?.episodes,old.episodes)
        XCTAssertEqual(o.committed?.generation,old.generation+1)
    }
    func testNonTranslationCannotPreserveEpisodes() throws {
        let o=try owner(0); let old=try accept(o,0); var target=q(0); target[2] = .init(-0.5,1)
        XCTAssertThrowsError(try o.proposeTranslation(target,certifyExactTranslation:{ ContactProvenancePair.exactTranslation(from:$0,to:$1) }))
        XCTAssertTrue(o.committed === old)
    }
    func testTranslationCannotInitializeMissingRoot() throws {
        let o=try owner()
        XCTAssertThrowsError(try o.proposeTranslation(q(1),certifyExactTranslation:{ ContactProvenancePair.exactTranslation(from:$0,to:$1) }))
    }

    func testDeclaredBuildingIncarnationSurvivesColdSeal() throws {
        let id=UUID()
        let o=try SparseContactCoverage(pose:q(1),pairs:[p],topologyVersion:0,eligibilityPolicy:[1],bodyIncarnation:id)
        let root=try accept(o,1)
        XCTAssertEqual(root.bodyIncarnation,id)
    }

}
