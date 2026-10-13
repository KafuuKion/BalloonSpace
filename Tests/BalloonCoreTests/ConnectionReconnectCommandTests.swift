import XCTest
@testable import BalloonCore

final class ConnectionReconnectCommandTests: XCTestCase {
    func testAtomicReconnectCommandCodableRoundTripIncludesRealZeroIDAndEdgeRatio() throws {
        let command = WorldCommand.reconnectConnectionToWindowEdge(connectionID: 0, windowID: 32, anchor: .init(edge: .top, t: 0.125))
        XCTAssertEqual(try JSONDecoder().decode(WorldCommand.self, from: JSONEncoder().encode(command)), command)
    }

    func testLegacyReconnectPreservesIDOtherRopesAndRejectsInvalidRequests() throws {
        var settings = PhysicsSettings(); settings.gravity = 0
        let world = PhysicsWorld(settings: settings, rng: .init(seed: 7))
        let windows: [WindowObstacle] = [.init(id: 31, frame: .init(x: 2, y: 0, width: 1, height: 1)),
                                         .init(id: 32, frame: .init(x: 4, y: 1, width: 2, height: 2))]
        let obstacles = ObstacleSnapshot(displays: [.init(id: 1, frame: .init(x: 0, y: 0, width: 7, height: 4))], windows: windows)
        let born = try world.step(realElapsed: 1.0 / 60, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
        let ids = born.balloons.map(\.id)
        XCTAssertEqual(ids.count, 2)
        let before = try world.step(realElapsed: 0, obstacles: obstacles, commands: [
            .pause, .connectToWindowEdge(id: ids[0], windowID: 31, anchor: .init(edge: .left, t: 0.5)),
            .connectToWindowEdge(id: ids[0], windowID: 31, anchor: .init(edge: .top, t: 0.5)),
            .connect(idA: ids[0], idB: ids[1]), .bindForever(ids: ids), .pin(id: ids[1], worldPoint: .init(x: 1, y: 1))])
        let target = try XCTUnwrap(before.connections.first?.id)
        let anchor = WindowEdgeAnchor(edge: .right, t: 0.25)
        let after = try world.step(realElapsed: 0, obstacles: obstacles, commands: [.reconnectConnectionToWindowEdge(connectionID: target, windowID: 32, anchor: anchor)])
        let replacement = try XCTUnwrap(after.connections.first { $0.id == target })
        XCTAssertEqual(replacement.windowID, 32); XCTAssertEqual(replacement.windowEdgeAnchor, anchor)
        XCTAssertEqual(replacement.endpointB, SIMD2<Float>(6, 1.5))
        XCTAssertEqual(after.connections.filter { $0.id != target }, before.connections.filter { $0.id != target })
        XCTAssertEqual(after.balloons, before.balloons); XCTAssertEqual(after.sharedNozzleNodes, before.sharedNozzleNodes)
        let bodyRope = try XCTUnwrap(after.connections.first { $0.kind == .rubberBandBalloon }?.id)
        let invalid: [WorldCommand] = [
            .reconnectConnectionToWindowEdge(connectionID: -1, windowID: 32, anchor: anchor),
            .reconnectConnectionToWindowEdge(connectionID: bodyRope, windowID: 32, anchor: anchor),
            .reconnectConnectionToWindowEdge(connectionID: target, windowID: 99, anchor: anchor),
            .reconnectConnectionToWindowEdge(connectionID: target, windowID: 31, anchor: .init(edge: .left, t: .nan)),
            .reconnectConnectionToWindowEdge(connectionID: target, windowID: 31, anchor: .init(edge: .left, t: 1.1))]
        for command in invalid {
            let result = try world.step(realElapsed: 0, obstacles: obstacles, commands: [command, command])
            XCTAssertEqual(result.connections, after.connections)
            XCTAssertEqual(result.balloons, after.balloons)
        }
    }
}
