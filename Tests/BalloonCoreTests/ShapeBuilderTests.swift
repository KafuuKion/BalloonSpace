import XCTest
@testable import BalloonCore

/// P1.1验收：哑铃三区域膜边数之和等于总边数；共享顶点集合正确；带气嘴圆形的区域划分。
final class ShapeBuilderTests: XCTestCase {
    func testDumbbellEdgePartition() {
        let d = ShapeBuilders.dumbbell(verticesPerLobe: 30, radius: 0.09, neckHalfWidth: 0.025, gap: 0.05)
        let lambdaStd = BalloonCalibration.lambdaStd
        let regions = [
            Region(name: "left", kind: .chamber, vertexIDs: d.leftIDs, standardArea: PolygonMath.signedArea(of: d.points, indices: d.leftIDs), lambdaStd: lambdaStd),
            Region(name: "neck", kind: .throat, vertexIDs: d.neckIDs, standardArea: PolygonMath.signedArea(of: d.points, indices: d.neckIDs), lambdaStd: lambdaStd),
            Region(name: "right", kind: .chamber, vertexIDs: d.rightIDs, standardArea: PolygonMath.signedArea(of: d.points, indices: d.rightIDs), lambdaStd: lambdaStd),
        ]
        let balloon = SoftBalloon(positions: d.points, regions: regions)
        let edgeSum = regions.reduce(0) { $0 + $1.edgeIDs.count }
        XCTAssertEqual(edgeSum, balloon.vertexCount)
        XCTAssertEqual(Set(regions.flatMap { $0.edgeIDs }).count, balloon.vertexCount)
        let shared = Set(d.leftIDs + d.rightIDs).intersection(Set(d.neckIDs))
        XCTAssertEqual(shared.count, 4)
        XCTAssertEqual(shared.sorted(), [3, 33, 37, 67])
        // 每侧≥3条膜边
        XCTAssertGreaterThanOrEqual(regions[1].edgeIDs.count, 6)
        for r in regions { XCTAssertGreaterThan(r.area, 0) }
    }

    func testRoundWithNozzlePartition() {
        let g = ShapeBuilders.roundWithNozzle(bodyVertexCount: 60, radius: 0.1524)
        XCTAssertEqual(g.points.count, 64)
        XCTAssertEqual(g.nozzleIDs.count, 6)
        let shared = Set(g.bodyIDs).intersection(Set(g.nozzleIDs))
        XCTAssertEqual(shared.count, 2)
        let body = Region(name: "body", kind: .chamber, vertexIDs: g.bodyIDs, standardArea: PolygonMath.signedArea(of: g.points, indices: g.bodyIDs), lambdaStd: BalloonCalibration.lambdaStd)
        let nozzle = Region(name: "nozzle", kind: .throat, vertexIDs: g.nozzleIDs, standardArea: PolygonMath.signedArea(of: g.points, indices: g.nozzleIDs), lambdaStd: 1.15)
        let balloon = SoftBalloon(positions: g.points, regions: [body, nozzle])
        XCTAssertEqual(body.edgeIDs.count + nozzle.edgeIDs.count, balloon.vertexCount)
        XCTAssertGreaterThan(PolygonMath.signedArea(g.points), 0)
        XCTAssertGreaterThan(body.area, 0.07)
        XCTAssertGreaterThan(nozzle.area, 0)
        XCTAssertLessThan(nozzle.area, 0.001)
        // 唇宽8 mm（Q26），结在唇上方
        XCTAssertEqual(g.points[g.lipA].distance(to: g.points[g.lipB]), 0.008, accuracy: 1e-9)
        XCTAssertGreaterThan(g.points[g.knotA].y, g.points[g.lipA].y)
    }
}
