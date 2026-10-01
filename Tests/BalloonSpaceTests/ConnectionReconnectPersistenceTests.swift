import XCTest
import BalloonCore
import BalloonWorld2
@testable import BalloonSpace

final class ConnectionReconnectPersistenceTests: XCTestCase {
    func testReconnectedWindowEdgeAndOtherRopesSurviveActualArchiveRestore() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        let windows: [WindowObstacle] = [.init(id: 31, frame: .init(x: 2, y: 0, width: 1, height: 1)),
                                         .init(id: 32, frame: .init(x: 4, y: 1, width: 2, height: 2))]
        var settings = PhysicsSettings(); settings.gravity = 0
        let tuning = World2BackendCandidate.defaultConnectionTuning
        let scene = try World2FixedScene(bodies: [.init(id: 7, asset: asset, layer: .front)], settings: settings,
                                         obstacles: .init(windows: windows), connectionTuning: tuning)
        _ = try scene.step(realElapsed: 0, commands: [
            .connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .left, t: 0.5)),
            .connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .top, t: 0.75))])
        let before = try scene.renderSnapshotConnections().connections, target = try XCTUnwrap(before.first?.id)
        let anchor = WindowEdgeAnchor(edge: .top, t: 0.125)
        _ = try scene.step(realElapsed: 0, commands: [.reconnectConnectionToWindowEdge(connectionID: target, windowID: 32, anchor: anchor)])
        let archive = try WorldPersistence.saved(from: scene)
        let connection = try XCTUnwrap(archive.connections.first { $0.windowID == 32 })
        XCTAssertEqual(connection.windowEdge, anchor.edge)
        XCTAssertEqual(connection.windowEdgeT, anchor.t)
        let restored = try WorldPersistence.restoredWorld2Scene(from: archive, assets: [asset], settings: settings,
            obstacles: .init(windows: windows), connectionTuning: tuning)
        let links = try restored.renderSnapshotConnections().connections
        XCTAssertEqual(links.count, 2)
        XCTAssertEqual(links.first { $0.windowID == 32 }?.windowEdgeAnchor, anchor)
        XCTAssertEqual(links.first { $0.windowID == 31 }?.windowEdgeAnchor, before[1].windowEdgeAnchor)
        XCTAssertEqual(links.first { $0.windowID == 32 }?.endpointB, SIMD2<Float>(4.25, 3))
    }
}
