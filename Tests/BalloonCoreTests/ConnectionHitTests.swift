import XCTest
@testable import BalloonCore

final class ConnectionHitTests: XCTestCase {
    private func rope(points: [SIMD2<Float>] = [SIMD2(1, 1)], id: Int? = 7) -> ConnectionSnapshot {
        .init(kind: .rubberBandWindow, balloonA: 1, balloonB: nil, windowID: 31,
              endpointA: SIMD2(0, 0), endpointB: SIMD2(2, 0), isActive: true, points: points, id: id)
    }

    func testBentRopeHitsTheDrawnPolylineAndNotItsUndrawnChord() {
        XCTAssertTrue(ConnectionHitTest.contains(rope(), point: .init(x: 0.5, y: 0.5), tolerance: 0.01))
        XCTAssertFalse(ConnectionHitTest.contains(rope(), point: .init(x: 1, y: 0), tolerance: 0.01))
        XCTAssertTrue(ConnectionHitTest.contains(rope(points: []), point: .init(x: 1, y: 0), tolerance: 0.01))
    }

    func testRepeatedPointsAndEndpointsHaveFiniteDistance() {
        let rope = rope(points: [SIMD2(0, 0), SIMD2(1, 1), SIMD2(1, 1)])
        XCTAssertTrue(ConnectionHitTest.contains(rope, point: .zero, tolerance: 0))
        XCTAssertTrue(ConnectionHitTest.contains(rope, point: .init(x: 2, y: 0), tolerance: 0))
        XCTAssertFalse(ConnectionHitTest.contains(rope, point: .init(x: 3, y: 0), tolerance: 0.1))
        var collapsed = rope; collapsed.endpointB = collapsed.endpointA; collapsed.points = [collapsed.endpointA]
        XCTAssertFalse(ConnectionHitTest.contains(collapsed, point: .zero, tolerance: 1))
    }

    func testInactiveAndNonfinitePathsCannotHit() {
        var rope = rope()
        rope.isActive = false
        XCTAssertFalse(ConnectionHitTest.contains(rope, point: .zero, tolerance: 1))
        rope.isActive = true
        rope.points = [SIMD2(.nan, 0)]
        XCTAssertFalse(ConnectionHitTest.contains(rope, point: .zero, tolerance: 1))
        XCTAssertFalse(ConnectionHitTest.contains(self.rope(), point: .zero, tolerance: .nan))
    }

    func testOccludedNearestGeometryCannotBeCapturedThroughToleranceOutsideAWindow() {
        let rope = rope(points: [])
        XCTAssertTrue(ConnectionHitTest.contains(rope, point: .init(x: 1, y: 0.001), tolerance: 0.01))
        XCTAssertFalse(ConnectionHitTest.contains(rope, point: .init(x: 1, y: 0.001), tolerance: 0.01,
                                                  isPointVisible: { $0.y > 0 }))
    }

    func testExactDisconnectCommandCodableRoundTrip() throws {
        let command = WorldCommand.disconnectConnection(id: 0)
        XCTAssertEqual(try JSONDecoder().decode(WorldCommand.self, from: JSONEncoder().encode(command)), command)
    }

    func testLegacyExactDisconnectPreservesOtherRopesSharedNozzleAndPin() throws {
        var settings = PhysicsSettings(); settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: .init(seed: 7))
        let window = WindowObstacle(id: 31, frame: .init(x: 2, y: 0, width: 0.3, height: 0.3))
        let obstacles = ObstacleSnapshot(displays: [.init(id: 1, frame: .init(x: 0, y: 0, width: 3, height: 2))], windows: [window])
        let born = try world.step(realElapsed: 1.0 / 60, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
        let ids = born.balloons.map(\.id)
        XCTAssertEqual(ids.count, 2)
        let connected = try world.step(realElapsed: 0, obstacles: obstacles, commands: [
            .pause, .connect(idA: ids[0], idB: ids[1]), .connect(idA: ids[0], idB: ids[1]),
            .connectToWindowEdge(id: ids[0], windowID: 31, anchor: .init(edge: .left, t: 0.5)),
            .connectToWindowEdge(id: ids[0], windowID: 31, anchor: .init(edge: .left, t: 0.5)),
            .bindForever(ids: ids), .pin(id: ids[0], worldPoint: .init(x: 1, y: 1))])
        let target = try XCTUnwrap(connected.connections.first?.id)
        let remaining = connected.connections.filter { $0.id != target }
        let deleted = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.disconnectConnection(id: target)])
        XCTAssertEqual(deleted.connections, remaining)
        XCTAssertEqual(deleted.balloons, connected.balloons)
        XCTAssertEqual(deleted.sharedNozzleNodes, connected.sharedNozzleNodes)
        let repeated = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.disconnectConnection(id: target)])
        XCTAssertEqual(repeated.connections, remaining)
        let bulk = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.disconnect(ids: [ids[0]], kinds: .rubberBandWindow)])
        XCTAssertEqual(bulk.connections.count, 1)
        XCTAssertEqual(bulk.connections[0].kind, .rubberBandBalloon)
        XCTAssertEqual(bulk.sharedNozzleNodes, connected.sharedNozzleNodes)
    }
}
