import Testing
import Foundation
@testable import BalloonCore

/// 第2轮复核问题2（2026-11-30）：截面线截不到轮廓时，这一对接触量不出宽度，不能记成挤压量1。
@Suite final class RetreatLocalWidthTests {
    private func makeBody() -> SoftBalloon {
        let q = ShapeBuilders.circle(vertexCount: 16, radius: 0.15, center: Vector2(x: 2, y: 2))
        let r = Region(name: "body", kind: .chamber, vertexIDs: Array(q.indices),
                       standardArea: PolygonMath.signedArea(q), lambdaStd: BalloonCalibration.lambdaStd)
        return SoftBalloon(positions: q, regions: [r])
    }

    @Test func testChordThroughTheBodyIsMeasured() throws {
        let b = makeBody()
        let left = b.positions.indices.min { b.positions[$0].x < b.positions[$1].x }!
        let right = b.positions.indices.max { b.positions[$0].x < b.positions[$1].x }!
        let w = try #require(RetreatStateMachine.localWidths(balloon: b, along: Vector2(x: 1, y: 0), faces: [left], [right]))
        #expect(w.width > 0.25)
        #expect(w.free > 0)
    }

    @Test func testChordThatMissesTheContourIsNotMeasured() {
        let b = makeBody()
        // 截面线取在最上面那个顶点的高度，与轮廓只碰一个点，截不出宽度。
        let top = b.positions.indices.max { b.positions[$0].y < b.positions[$1].y }!
        #expect((RetreatStateMachine.localWidths(balloon: b, along: Vector2(x: 1, y: 0), faces: [top], [top])) == nil)
    }
}
