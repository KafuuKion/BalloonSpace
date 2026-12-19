import Testing
@testable import BalloonCore

@Suite struct AreaLocalContactTests {
    @Test func preventsPressureCrossingWithoutTakingAwayTangentialSlip() {
        let start = [Vector2(x: -0.01, y: 0.002), Vector2(x: 0.01, y: 0.002),
                     Vector2(x: 0, y: 0.0005), Vector2(x: 0, y: 0.0015)]
        var end = [start[0], start[1], Vector2(x: 0.001, y: 0.0015), Vector2(x: 0.001, y: 0.0025)]
        let proposal = end
        let corners = Array(start.indices), masses = [0.0, 0.0, 1.0, 1.0]
        let floor = Vector2(x: 0, y: 1)
        #expect(PolygonMath.segmentsIntersect(end[0], end[1], end[2], end[3]))
        #expect(SoftBalloon.resolveNewAreaCrossing(corners, from: start, to: &end,
                inverseMass: masses, floorNormal: floor, floorOffset: 0))
        #expect(!PolygonMath.segmentsIntersect(end[0], end[1], end[2], end[3]))
        #expect(end.map(\.x) == proposal.map(\.x))
        #expect(end.prefix(3) == proposal.prefix(3))
        #expect(!SoftBalloon.resolveNewAreaCrossing(corners, from: start, to: &end,
                inverseMass: masses, floorNormal: floor, floorOffset: 0))
    }
}
