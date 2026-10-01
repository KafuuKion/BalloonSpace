import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class WindowEdgeConnectionTests: XCTestCase {
    private let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9, activationLength: 0.001, bindDuration: 1)
    private func asset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }
    private func scene(_ windows: [WindowObstacle]) throws -> World2FixedScene {
        var settings = PhysicsSettings(); settings.gravity = 0
        return try World2FixedScene(bodies: [.init(id: 7, asset: asset(), layer: .front)], settings: settings,
                                    obstacles: .init(windows: windows), connectionTuning: tuning)
    }
    private func band(_ scene: World2FixedScene) throws -> ConnectionSnapshot {
        try XCTUnwrap(scene.renderSnapshotConnections().connections.first)
    }
    private func assertEndpoint(_ band: ConnectionSnapshot, _ point: Vector2, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Double(band.endpointB.x), point.x, accuracy: 1e-6, file: file, line: line)
        XCTAssertEqual(Double(band.endpointB.y), point.y, accuracy: 1e-6, file: file, line: line)
    }

    func testPublicCommandKeepsExactRequestedEdgeWithKnotInsideWindowAndChangesNoBodyState() throws {
        let window = WindowObstacle(id: 31, frame: .init(x: -1, y: -1, width: 2, height: 2))
        let scene = try self.scene([window])
        let before = scene.snapshot().bodies
        let anchor = WindowEdgeAnchor(edge: .right, t: 0.375)
        _ = try scene.step(realElapsed: 0, commands: [.connectToWindowEdge(id: 7, windowID: 31, anchor: anchor)])
        let link = try band(scene)
        XCTAssertTrue(window.frame.contains(.init(x: Double(link.endpointA.x), y: Double(link.endpointA.y))))
        assertEndpoint(link, .init(x: 1, y: -0.25))
        XCTAssertEqual(link.windowEdgeAnchor, anchor)
        XCTAssertEqual(scene.snapshot().bodies, before)
    }

    func testResizeAndTemporaryAbsenceKeepEdgeRatioStableIDAndLastEndpoint() throws {
        let ignored = WindowObstacle(id: 10, frame: .init(x: 4, y: 0, width: 0.2, height: 0.2))
        let original = WindowObstacle(id: 31, frame: .init(x: 2, y: 0, width: 0.2, height: 0.2))
        let scene = try self.scene([ignored, original])
        let anchor = WindowEdgeAnchor(edge: .top, t: 0.25)
        _ = try scene.step(realElapsed: 0, commands: [.connectToWindowEdge(id: 7, windowID: 31, anchor: anchor)])
        let before = try band(scene)
        _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: .init(windowLifecycleEvents: [
            .init(windowID: 10, reason: .retainedOffscreen), .init(windowID: 31, reason: .retainedOffscreen)]))
        let absent = try band(scene)
        XCTAssertFalse(absent.isActive)
        XCTAssertEqual(absent.windowEdgeAnchor, anchor)
        XCTAssertEqual(absent.endpointB, before.endpointB)
        let resized = WindowObstacle(id: 31, frame: .init(x: 3, y: 0.5, width: 0.8, height: 0.6))
        _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: .init(windows: [resized]), obstacleDiscontinuity: true)
        let restored = try band(scene)
        XCTAssertEqual(restored.windowID, 31)
        XCTAssertEqual(restored.windowEdgeAnchor, anchor)
        XCTAssertTrue(restored.isActive)
        assertEndpoint(restored, .init(x: 3.2, y: 1.1))
        _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: .init(windowLifecycleEvents: [.init(windowID: 31, reason: .closed)]))
        XCTAssertTrue(try scene.renderSnapshotConnections().connections.isEmpty)
    }

    func testInvalidAnchorBatchIsRejectedWithoutCreatingAnyConnection() throws {
        let window = WindowObstacle(id: 31, frame: .init(x: 2, y: 0, width: 1, height: 1))
        let scene = try self.scene([window])
        let before = scene.snapshot()
        for t in [Double.nan, .infinity, -0.1, 1.1] {
            XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [
                .connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .left, t: 0.5)),
                .connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .top, t: t))]))
            XCTAssertEqual(scene.snapshot(), before)
            XCTAssertTrue(try scene.renderSnapshotConnections().connections.isEmpty)
        }
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [.connectToWindowEdge(id: 7, windowID: 99, anchor: .init(edge: .left, t: 0.5))]))
        XCTAssertThrowsError(try scene.step(realElapsed: 0, obstacles: .init(windows: [.init(id: 31, frame: .init(x: 2, y: 0, width: 0, height: 1))])))
    }

    func testBodyIndexCompactionAndValueCopyPreserveAnchor() throws {
        let anchor = WorldWindowEdgeAnchor(edge: .top, t: 0.3)
        var connections = WorldConnections(bodyCount: 2)
        connections.bands = [WorldRubberBand(id: 8, source: .init(body: 1, knot: (2, 3)),
                                            endpoint: .window(index: 1, localOffset: .zero), restLength: 1,
                                            stiffness: 1, dampingRatio: 0, activationLength: 0.001, isActive: true,
                                            stableWindowID: 31, lastVisibleEndpoint: .init(x: 2.3, y: 1), windowEdgeAnchor: anchor)]
        let copied = connections
        connections.removeBody(at: 0)
        XCTAssertEqual(connections.bands[0].source.body, 0)
        XCTAssertEqual(connections.bands[0].windowEdgeAnchor, anchor)
        XCTAssertEqual(connections.bands[0].stableWindowID, 31)
        XCTAssertEqual(copied.bands[0].source.body, 1)
        XCTAssertEqual(copied.bands[0].windowEdgeAnchor, anchor)
    }

    func testResizeEndpointFeedsPhysicalGeometryAndWindowWork() throws {
        let asset = try self.asset()
        let kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        var config = WorldConfiguration()
        config.windows = [KinematicWindow(radius: 0, keyframes: [
            .init(time: 0, rectangle: .init(left: 2, right: 3, bottom: 0, top: 1)),
            .init(time: 1, rectangle: .init(left: 2, right: 4, bottom: 0, top: 2))])]
        var world = try World(bodies: [kernel], configuration: config)
        let source = WorldNozzleAnchor(body: 0, knot: (asset.nozzle.knot[0], asset.nozzle.knot[1]))
        try world.connectToWindowEdge(source, window: 0, anchor: .init(edge: .right, t: 0.5),
                                      stiffness: 2, dampingRatio: 0, activationLength: 0.001, stableWindowID: 31)
        let positions = world.bodies.map { $0.kernel.state.positions }
        let endFrames = world.externalFrames(at: 1)
        let layout = world.makeLayout(bodyIndices: [0], external: endFrames)
        let geometry = try XCTUnwrap(world.bandGeometry(world.connections.bands[0], layout: layout, external: endFrames))
        XCTAssertEqual(geometry.fixed, Vec2(x: 4, y: 1))
        let knot = world.nozzlePosition(source, positions: positions)
        let q = knot - Vec2(x: 4, y: 1)
        let stretch = max(0, q.length - (knot - Vec2(x: 3, y: 0.5)).length)
        let expected = -2 * stretch * Vec2.dot(q / q.length, Vec2(x: 1, y: 0.5))
        let ledger = world.connectionPieceLedger(x0: positions, x1: positions,
                                                  from: world.externalFrames(at: 0), to: endFrames, h: 1)
        XCTAssertEqual(ledger.work, expected, accuracy: 1e-12)
        XCTAssertNotEqual(ledger.work, 0)
    }
}
