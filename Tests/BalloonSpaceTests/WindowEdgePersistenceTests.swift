import Foundation
import XCTest
import BalloonCore
import BalloonWorld2
@testable import BalloonSpace

final class WindowEdgePersistenceTests: XCTestCase {
    private let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9, activationLength: 0.001, bindDuration: 1)
    private func asset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }
    private func settings() -> PhysicsSettings {
        var settings = PhysicsSettings(); settings.gravity = 0; return settings
    }
    private func scene(_ asset: BalloonMeshAsset, window: WindowObstacle) throws -> World2FixedScene {
        try World2FixedScene(bodies: [.init(id: 7, asset: asset)], settings: settings(),
                             obstacles: .init(windows: [window]), connectionTuning: tuning)
    }

    func testRealWorld2ArchiveRoundTripKeepsExactAnchorAtDifferentWindowSize() throws {
        let asset = try self.asset()
        let window = WindowObstacle(id: 31, frame: .init(x: 2, y: 0, width: 0.2, height: 0.2))
        let scene = try self.scene(asset, window: window)
        let anchor = WindowEdgeAnchor(edge: .right, t: 0.375)
        _ = try scene.step(realElapsed: 0, commands: [.connectToWindowEdge(id: 7, windowID: 31, anchor: anchor)])
        let saved = try WorldPersistence.saved(from: scene)
        XCTAssertEqual(saved.connections[0].windowEdge, .right)
        XCTAssertEqual(saved.connections[0].windowEdgeT, 0.375)
        let decoded = try JSONDecoder().decode(WorldPersistence.SavedWorld.self, from: JSONEncoder().encode(saved))
        let resized = WindowObstacle(id: 31, frame: .init(x: 3, y: 1, width: 0.8, height: 0.4))
        XCTAssertEqual(WorldPersistence.connectionCommands(from: decoded, ids: [42], windows: [resized]),
                       [.connectToWindowEdge(id: 42, windowID: 31, anchor: anchor)])
        let restored = try WorldPersistence.restoredWorld2Scene(from: decoded, assets: [asset], settings: settings(),
                                                                 obstacles: .init(windows: [resized]), connectionTuning: tuning)
        let band = try XCTUnwrap(restored.renderSnapshotConnections().connections.first)
        XCTAssertEqual(band.windowEdgeAnchor, anchor)
        XCTAssertEqual(band.windowID, 31)
        XCTAssertEqual(Double(band.endpointB.x), 3.8, accuracy: 1e-6)
        XCTAssertEqual(Double(band.endpointB.y), 1.15, accuracy: 1e-6)
        let missing = try WorldPersistence.restoredWorld2Scene(from: decoded, assets: [asset], settings: settings(), connectionTuning: tuning)
        XCTAssertTrue(try missing.renderSnapshotConnections().connections.isEmpty)
    }

    func testTemporarilyAbsentNewWindowConnectionCanBeArchivedAndRestoredLater() throws {
        let asset = try self.asset()
        let window = WindowObstacle(id: 31, frame: .init(x: 2, y: 0, width: 0.2, height: 0.2))
        let scene = try self.scene(asset, window: window)
        let anchor = WindowEdgeAnchor(edge: .left, t: 0.625)
        _ = try scene.step(realElapsed: 0, commands: [.connectToWindowEdge(id: 7, windowID: 31, anchor: anchor)])
        _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: .init(windowLifecycleEvents: [.init(windowID: 31, reason: .retainedOffscreen)]))
        let saved = try WorldPersistence.saved(from: scene)
        XCTAssertEqual(saved.connections.count, 1)
        XCTAssertEqual(saved.connections[0].windowID, 31)
        XCTAssertEqual(WorldPersistence.connectionCommands(from: saved, ids: [42], windows: [window]),
                       [.connectToWindowEdge(id: 42, windowID: 31, anchor: anchor)])
        let snapshotSaved = WorldPersistence.saved(from: try scene.renderWorldSnapshot(), windows: [])
        XCTAssertEqual(snapshotSaved.connections[0].windowEdge, .left)
        XCTAssertEqual(snapshotSaved.connections[0].windowEdgeT, 0.625)
    }

    func testOldJSONWindowOffsetsStayOffsetsWithoutInventingAHistoricalRatio() throws {
        let json = #"{"kind":"rubberBandWindow","indexA":0,"indexB":null,"windowID":31,"windowLocalX":0.15,"windowLocalY":0.07}"#
        let link = try JSONDecoder().decode(WorldPersistence.SavedConnection.self, from: Data(json.utf8))
        XCTAssertNil(link.windowEdge)
        XCTAssertNil(link.windowEdgeT)
        let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [], connections: [link])
        let resized = WindowObstacle(id: 31, frame: .init(x: 2, y: 0, width: 0.8, height: 0.4))
        XCTAssertEqual(WorldPersistence.connectionCommands(from: saved, ids: [42], windows: [resized]),
                       [.connectToWindow(id: 42, windowID: 31, localPoint: .init(x: 0.15, y: 0.07))])
    }

    func testPartialOrInvalidNewFieldsDoNotFallBackToOldOffsets() {
        let window = WindowObstacle(id: 31, frame: .init(x: 2, y: 0, width: 1, height: 1))
        let invalid: [WorldPersistence.SavedConnection] = [
            .init(kind: "rubberBandWindow", indexA: 0, windowID: 31, windowLocalX: 0.1, windowLocalY: 0.1, windowEdge: .left),
            .init(kind: "rubberBandWindow", indexA: 0, windowID: 31, windowEdgeT: 0.5),
            .init(kind: "rubberBandWindow", indexA: 0, windowID: 31, windowEdge: .left, windowEdgeT: 1.1),
            .init(kind: "rubberBandWindow", indexA: 0, windowID: 31, windowEdge: .left, windowEdgeT: .nan)
        ]
        for link in invalid {
            let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [], connections: [link])
            XCTAssertTrue(WorldPersistence.connectionCommands(from: saved, ids: [42], windows: [window]).isEmpty)
        }
    }

    func testLegacyWorldSupportsExactAnchorAndSavesItWithoutFloatRatioReconstruction() throws {
        let world = PhysicsWorld(settings: settings(), rng: RandomSource(seed: 99))
        let frame = BoardRect(x: 1, y: 0.2, width: 0.6, height: 0.8)
        let obstacles = ObstacleSnapshot(windows: [.init(id: 31, frame: frame)])
        var snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = try XCTUnwrap(snapshot.balloons.first?.id)
        let anchor = WindowEdgeAnchor(edge: .bottom, t: 1.0 / 3.0)
        snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.connectToWindowEdge(id: id, windowID: 31, anchor: anchor)])
        XCTAssertEqual(try XCTUnwrap(snapshot.connections.first).windowEdgeAnchor, anchor)
        let saved = WorldPersistence.saved(from: snapshot, windows: obstacles.windows)
        XCTAssertEqual(saved.connections[0].windowEdgeT, anchor.t)
        let resized = ObstacleSnapshot(windows: [.init(id: 31, frame: .init(x: 2, y: 0.5, width: 0.9, height: 0.2))])
        snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: resized, commands: [])
        let link = try XCTUnwrap(snapshot.connections.first)
        XCTAssertEqual(link.windowEdgeAnchor, anchor)
        XCTAssertEqual(Double(link.endpointB.x), 2.3, accuracy: 1e-6)
        XCTAssertEqual(Double(link.endpointB.y), 0.5, accuracy: 1e-6)
    }
}
