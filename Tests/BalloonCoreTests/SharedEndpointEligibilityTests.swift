import Foundation
import XCTest
@testable import BalloonCore

// Unselected regression overlay. Swift compilation/execution UNRUN.
final class SharedEndpointEligibilityTests: XCTestCase {
    private func twoLoops() -> SoftBalloon {
        let outer = ShapeBuilders.circle(vertexCount: 8, radius: 2)
        let hole = Array(ShapeBuilders.circle(vertexCount: 8, radius: 0.5).reversed())
        // Eligibility construction depends on material successors, not region
        // geometry. Empty regions keep this topology fixture independent of gas.
        return SoftBalloon(positions: outer + hole, regions: [], loops: [8, 8])
    }
    private func oldEligible(_ body: SoftBalloon, _ i: Int, _ j: Int) -> Bool {
        let n = body.vertexCount
        guard n > 5 else { return false }
        let d = abs(i - j)
        guard min(d, n - d) > SoftBalloon.foldSelfIntersectionMinRing else { return false }
        for v in [i, j] {
            let ri = body.regionOfVertex[v]
            if ri >= 0 && body.regions[ri].name == "nozzle" { return false }
        }
        return true
    }
    private func distinct(_ body: SoftBalloon, _ i: Int, _ j: Int) -> Bool {
        Set([i, body.nextVertex[i], j, body.nextVertex[j]]).count == 4
    }
    func testTwoLoopClosureEdgesAreNotEligibleSharedEndpointPairs() {
        let b = twoLoops()
        XCTAssertEqual([0, b.nextVertex[0], 7, b.nextVertex[7]], [0, 1, 7, 0])
        XCTAssertEqual([8, b.nextVertex[8], 15, b.nextVertex[15]], [8, 9, 15, 8])
        XCTAssertFalse(b.isTrueSelfIntersectionPair(0, 7))
        XCTAssertFalse(b.isTrueSelfIntersectionPair(8, 15))
        XCTAssertNil(b.provenanceFailureReason)
        XCTAssertGreaterThan(b.provenanceCommittedGeneration, 0)
    }
    func testAllDistinctEndpointDecisionsRemainExactlyUnchanged() {
        let b = twoLoops()
        for i in 0..<(b.vertexCount - 1) {
            for j in (i + 1)..<b.vertexCount {
                if distinct(b, i, j) {
                    XCTAssertEqual(b.isTrueSelfIntersectionPair(i, j), oldEligible(b, i, j), "\(i)/\(j)")
                } else {
                    XCTAssertFalse(b.isTrueSelfIntersectionPair(i, j))
                }
            }
        }
        XCTAssertTrue(b.isTrueSelfIntersectionPair(0, 8), "Separate loops must not be blanket-exempt")
        // Retain old global-index threshold even across loops: changing this
        // broader policy is explicitly outside this narrow patch.
        XCTAssertFalse(b.isTrueSelfIntersectionPair(7, 8))
    }
    func testSingleLoopDomainUnchanged() {
        let q = ShapeBuilders.circle(vertexCount: 16, radius: 2)
        let b = SoftBalloon(positions: q, regions: [])
        for i in 0..<15 {
            for j in (i + 1)..<16 {
                XCTAssertEqual(b.isTrueSelfIntersectionPair(i, j), oldEligible(b, i, j))
            }
        }
    }
    func testDistinctCrossLoopMotionStillUsesRealCertificateAndRejectsCrossing() throws {
        let b = twoLoops()
        XCTAssertTrue(b.isTrueSelfIntersectionPair(0, 8))
        // Vertex IDs are in different material loops; this is a pair-kernel
        // fixture, not a full-body physics/admission claim.
        let source = [CoveragePoint(-1, 0), CoveragePoint(1, 0), CoveragePoint(-0.5, 1), CoveragePoint(0.5, 1)]
        var pose = Array(repeating: CoveragePoint(4, 4), count: 16)
        for (id, point) in zip([0, 1, 8, 9], source) { pose[id] = point }
        let owner = try SparseContactCoverage(pose: pose, pairs: [CoveragePair(0, 1, 8, 9)],
            topologyVersion: 0, eligibilityPolicy: [2])
        let cold = try owner.propose(pose, certify: reviewedCoveragePairCertifier())
        try owner.commit(cold, target: pose, otherGates: true)
        let root = try owner.begin(epoch: pose)
        var target = pose
        target[8] = CoveragePoint(-0.5, -1); target[9] = CoveragePoint(0.5, -1)
        var calls = 0
        XCTAssertThrowsError(try owner.propose(target, certify: { request in
            calls += 1
            return reviewedCoveragePairCertifier()(request)
        }))
        XCTAssertGreaterThan(calls, 0)
        XCTAssertTrue(owner.committed === root)
    }
    func testActualDonutAndTrebleAssetsColdSealWithoutSharedEndpointRows() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        for name in ["donut", "treble"] {
            let url = root.appendingPathComponent("Resources/meshes/\(name).balloonmesh")
            // Missing resources are a hard test error, never a skipped pass.
            let asset = try BalloonMeshAsset.load(Data(contentsOf: url))
            XCTAssertEqual(asset.loops.map(\.count), [96, 48])
            let (b, _) = try MeshInstantiation.makeBalloon(asset: asset)
            XCTAssertNil(b.provenanceFailureReason, name)
            XCTAssertGreaterThan(b.provenanceCommittedGeneration, 0, name)
            XCTAssertEqual([96, b.nextVertex[96], 143, b.nextVertex[143]], [96, 97, 143, 96])
            XCTAssertFalse(b.isTrueSelfIntersectionPair(96, 143))
            var crossLoopEligible = 0
            for i in 0..<(b.vertexCount - 1) {
                for j in (i + 1)..<b.vertexCount where b.isTrueSelfIntersectionPair(i, j) {
                    XCTAssertTrue(distinct(b, i, j), "\(name) \(i)/\(j)")
                    if b.loopOfVertex[i] != b.loopOfVertex[j] { crossLoopEligible += 1 }
                }
            }
            XCTAssertGreaterThan(crossLoopEligible, 0, name)
        }
    }
}
