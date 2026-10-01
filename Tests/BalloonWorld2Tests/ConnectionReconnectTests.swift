import XCTest
import BalloonCore
@testable import BalloonWorld2

final class ConnectionReconnectTests: XCTestCase {
    private func asset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try .load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }
    private var windows: [WindowObstacle] {
        [.init(id: 31, frame: .init(x: 2, y: 0, width: 1, height: 1)), .init(id: 32, frame: .init(x: 4, y: 1, width: 2, height: 2))]
    }
    private func scene() throws -> World2FixedScene {
        var settings = PhysicsSettings(); settings.gravity = 0
        return try .init(bodies: [.init(id: 7, asset: asset(), layer: .front), .init(id: 9, asset: asset(), offset: .init(x: 1, y: 0), layer: .front)],
                         settings: settings, obstacles: .init(windows: windows), connectionTuning: .init(stiffness: 2, dampingRatio: 0.9,
                         activationLength: 0.001, bindDuration: 1, pinDampingRatio: 0.9))
    }
    private func connectedScene() throws -> World2FixedScene {
        let scene = try scene()
        _ = try scene.step(realElapsed: 0, commands: [
            .connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .left, t: 0.5)),
            .connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .top, t: 0.2)),
            .connect(idA: 7, idB: 9), .bindForever(ids: [7, 9]), .pin(id: 9, worldPoint: .init(x: 1, y: 0))])
        return scene
    }

    func testSceneReconnectRetainsIDAndUnrelatedRopesBodiesSharedNodeAndPin() throws {
        let scene = try connectedScene()
        let before = try scene.renderWorldSnapshot(), target = try XCTUnwrap(before.connections.first?.id)
        let anchor = WindowEdgeAnchor(edge: .right, t: 0.375)
        _ = try scene.step(realElapsed: 0, commands: [.reconnectConnectionToWindowEdge(connectionID: target, windowID: 32, anchor: anchor)])
        let after = try scene.renderWorldSnapshot(), replacement = try XCTUnwrap(after.connections.first { $0.id == target })
        XCTAssertEqual(replacement.windowID, 32)
        XCTAssertEqual(replacement.windowEdgeAnchor, anchor)
        XCTAssertEqual(replacement.endpointA, before.connections[0].endpointA)
        XCTAssertEqual(replacement.endpointB.x, 6, accuracy: 1e-6)
        XCTAssertEqual(replacement.endpointB.y, 1.75, accuracy: 1e-6)
        XCTAssertEqual(after.connections.filter { $0.id != target }, before.connections.filter { $0.id != target })
        XCTAssertEqual(after.balloons, before.balloons)
        XCTAssertEqual(after.sharedNozzleNodes, before.sharedNozzleNodes)
        // Same-tick retry must not allocate a new identity or fan out into two ropes.
        _ = try scene.step(realElapsed: 0, commands: [.reconnectConnectionToWindowEdge(connectionID: target, windowID: 32, anchor: anchor)])
        XCTAssertEqual(try scene.renderSnapshotConnections().connections, after.connections)
        _ = try scene.step(realElapsed: 0, commands: [.connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .left, t: 0.5))])
        XCTAssertEqual(try scene.renderSnapshotConnections().connections.last?.id, 3)
    }

    func testSceneStaleWrongKindMissingWindowAndInvalidAnchorAreNoOps() throws {
        let scene = try connectedScene(), before = try scene.renderWorldSnapshot()
        let target = try XCTUnwrap(before.connections.first?.id)
        let bodyRope = try XCTUnwrap(before.connections.first { $0.kind == .rubberBandBalloon }?.id)
        let commands: [WorldCommand] = [
            .reconnectConnectionToWindowEdge(connectionID: -1, windowID: 32, anchor: .init(edge: .left, t: 0.5)),
            .reconnectConnectionToWindowEdge(connectionID: bodyRope, windowID: 32, anchor: .init(edge: .left, t: 0.5)),
            .reconnectConnectionToWindowEdge(connectionID: target, windowID: 99, anchor: .init(edge: .left, t: 0.5))
        ] + [Double.nan, .infinity, -0.1, 1.1].map {
            .reconnectConnectionToWindowEdge(connectionID: target, windowID: 32, anchor: .init(edge: .left, t: $0))
        }
        for command in commands {
            _ = try scene.step(realElapsed: 0, commands: [command, command])
            let after = try scene.renderWorldSnapshot()
            XCTAssertEqual(after.connections, before.connections)
            XCTAssertEqual(after.balloons, before.balloons)
            XCTAssertEqual(after.sharedNozzleNodes, before.sharedNozzleNodes)
        }
    }

    func testIncomingMissingTargetAndInactiveOldRopeCannotReplaceExistingConnection() throws {
        let scene = try connectedScene(), before = try scene.renderSnapshotConnections().connections
        let target = try XCTUnwrap(before.first?.id)
        _ = try scene.step(realElapsed: 0, commands: [.reconnectConnectionToWindowEdge(connectionID: target, windowID: 32, anchor: .init(edge: .left, t: 0.5))],
                           obstacles: .init(windows: [windows[0]], windowLifecycleEvents: [.init(windowID: 32, reason: .closed)]))
        XCTAssertEqual(try scene.renderSnapshotConnections().connections, before)
        // Commit an absence of the old window; its inactive rope keeps its last visible endpoint.
        _ = try scene.step(realElapsed: 1.0 / 240, obstacles: .init(windows: [windows[1]], windowLifecycleEvents: [.init(windowID: 31, reason: .retainedOffscreen)]))
        let absent = try scene.renderSnapshotConnections().connections
        XCTAssertFalse(try XCTUnwrap(absent.first { $0.id == target }).isActive)
        _ = try scene.step(realElapsed: 0, commands: [.reconnectConnectionToWindowEdge(connectionID: target, windowID: 32, anchor: .init(edge: .left, t: 0.5))])
        XCTAssertEqual(try scene.renderSnapshotConnections().connections, absent)
    }

    func testOldWindowClosureCannotResurrectRopeOnNewTargetInSameCommandFrame() throws {
        let scene = try connectedScene(), before = try scene.renderSnapshotConnections().connections
        let target = try XCTUnwrap(before.first?.id)
        _ = try scene.step(realElapsed: 0, commands: [.reconnectConnectionToWindowEdge(connectionID: target, windowID: 32, anchor: .init(edge: .left, t: 0.5))],
                           obstacles: .init(windows: [windows[1]], windowLifecycleEvents: [.init(windowID: 31, reason: .closed)]))
        XCTAssertEqual(try scene.renderSnapshotConnections().connections, before)
        _ = try scene.step(realElapsed: 1.0 / 240)
        XCTAssertFalse(try scene.renderSnapshotConnections().connections.contains { $0.id == target })
    }

    func testWorldReplacementRecordsEnergyClearsOnlyTargetCacheAndPreservesCopiedWorld() throws {
        let asset = try asset(), kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        var config = WorldConfiguration()
        config.windows = [KinematicWindow(radius: 0, keyframes: [
            .init(time: 0, rectangle: .init(left: 2, right: 3, bottom: 0, top: 1)),
            .init(time: 1, rectangle: .init(left: 3, right: 4, bottom: 0, top: 1))]),
                          KinematicWindow(radius: 0, keyframes: [.init(time: 0, rectangle: .init(left: 4, right: 6, bottom: 1, top: 3))])]
        var world = try World(bodies: [kernel], configuration: config)
        let source = WorldNozzleAnchor(body: 0, knot: (asset.nozzle.knot[0], asset.nozzle.knot[1]))
        let target = try world.connectToWindowEdge(source, window: 0, anchor: .init(edge: .left, t: 0.5), stiffness: 2,
                                                  dampingRatio: 0.7, activationLength: 0.001, stableWindowID: 31)
        let other = try world.connectToWindowEdge(source, window: 0, anchor: .init(edge: .top, t: 0.5), stiffness: 3,
                                                 dampingRatio: 0.6, activationLength: 0.002, stableWindowID: 31)
        // A real moving window stretches both legally created ropes; do not write private connection state.
        let advanced = world.step(dt: 1.0 / 240, substeps: 1, gravity: .zero)
        XCTAssertNil(advanced.failure)
        let old = world.connections.bands[0]
        let knotBefore = world.nozzlePosition(old.source, positions: world.bodies.map { $0.kernel.state.positions })
        let oldEndpoint = try XCTUnwrap(old.windowEdgeAnchor?.point(in: world.configuration.windows[0].rectangle(at: world.time)))
        XCTAssertGreaterThan((knotBefore - oldEndpoint).length - old.restLength, 0, "the target rope itself must contain releasable energy")
        world.prepareConnectionPiece(x0: world.bodies.map { $0.kernel.state.positions }, external: world.committedExternal, h: 1.0 / 240)
        XCTAssertNotNil(world.connections.bandPieces[target]); XCTAssertNotNil(world.connections.bandPieces[other])
        let original = world, before = world.connectionPotential(), pending = world.connections.pendingSwitchEnergy
        XCTAssertGreaterThan(before, 0)
        XCTAssertTrue(world.reconnectConnectionToWindowEdge(id: target, window: 1, anchor: .init(edge: .right, t: 0.25), stableWindowID: 32))
        let replacement = world.connections.bands[0]
        XCTAssertEqual(replacement.id, old.id); XCTAssertEqual(replacement.source, old.source)
        XCTAssertEqual(replacement.stiffness, old.stiffness); XCTAssertEqual(replacement.dampingRatio, old.dampingRatio)
        XCTAssertEqual(replacement.activationLength, old.activationLength)
        XCTAssertEqual(world.connections.bands[1], original.connections.bands[1])
        XCTAssertEqual(world.connections.nextBandID, original.connections.nextBandID)
        XCTAssertEqual(world.connections.pendingSwitchEnergy - pending, world.connectionPotential() - before, accuracy: 1e-12)
        XCTAssertLessThan(world.connectionPotential(), before)
        XCTAssertEqual(world.bodies.map(\.kernel.state.positions), original.bodies.map(\.kernel.state.positions))
        XCTAssertEqual(world.bodies.map(\.kernel.state.velocities), original.bodies.map(\.kernel.state.velocities))
        XCTAssertNil(world.connections.bandPieces[target]); XCTAssertNotNil(world.connections.bandPieces[other])
        XCTAssertNotNil(original.connections.bandPieces[target])
        XCTAssertEqual(original.connections.bands[0].stableWindowID, 31)
        // Next piece rebuilds the target cache from the replacement metadata.
        world.prepareConnectionPiece(x0: world.bodies.map { $0.kernel.state.positions }, external: world.committedExternal, h: 1.0 / 240)
        XCTAssertNotNil(world.connections.bandPieces[target])
        let stableBands = world.connections.bands, stableLedger = world.connections.pendingSwitchEnergy
        for invalid in [WorldWindowEdgeAnchor(edge: .left, t: .nan), .init(edge: .top, t: 1.1)] {
            XCTAssertFalse(world.reconnectConnectionToWindowEdge(id: target, window: 1, anchor: invalid, stableWindowID: 32))
            XCTAssertEqual(world.connections.bands, stableBands)
            XCTAssertEqual(world.connections.pendingSwitchEnergy, stableLedger)
            XCTAssertNotNil(world.connections.bandPieces[target])
        }
        XCTAssertFalse(world.reconnectConnectionToWindowEdge(id: -1, window: 1, anchor: .init(edge: .left, t: 0.5), stableWindowID: 32))
        XCTAssertFalse(world.reconnectConnectionToWindowEdge(id: target, window: 99, anchor: .init(edge: .left, t: 0.5), stableWindowID: 99))
        XCTAssertEqual(world.connections.bands, stableBands)
        XCTAssertEqual(world.connections.pendingSwitchEnergy, stableLedger)
        XCTAssertNotNil(world.connections.bandPieces[target])
    }
}
