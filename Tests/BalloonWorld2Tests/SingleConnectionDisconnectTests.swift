import XCTest
import BalloonCore
@testable import BalloonWorld2

final class SingleConnectionDisconnectTests: XCTestCase {
    private func asset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try .load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }

    func testRealSceneCommandRemovesOneDuplicateAndPreservesIDsAcrossBodyCompaction() throws {
        let asset = try asset()
        var settings = PhysicsSettings(); settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 5, asset: asset, offset: .init(x: -1, y: 0), layer: .front), .init(id: 7, asset: asset, layer: .front),
                                                .init(id: 9, asset: asset, offset: .init(x: 1, y: 0), layer: .front)], settings: settings,
                                         obstacles: .init(windows: [.init(id: 31, frame: .init(x: 2, y: 0, width: 1, height: 1))]),
                                         connectionTuning: .init(stiffness: 1, dampingRatio: 0.9, activationLength: 0.001, bindDuration: 1, pinDampingRatio: 0.9))
        _ = try scene.step(realElapsed: 0, commands: [
            .connect(idA: 7, idB: 9), .connect(idA: 7, idB: 9),
            .connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .left, t: 0.5)),
            .connectToWindowEdge(id: 7, windowID: 31, anchor: .init(edge: .left, t: 0.5)),
            .bindForever(ids: [7, 9]), .pin(id: 7, worldPoint: .zero)])
        let before = try scene.renderWorldSnapshot()
        XCTAssertEqual(before.connections.count, 4)
        XCTAssertEqual(Set(before.connections.compactMap(\.id)).count, 4)
        XCTAssertEqual(before.connections.first?.id, 0, "World2 IDs start at zero, so zero is a valid exact target")
        let target = try XCTUnwrap(before.connections[0].id)
        XCTAssertThrowsError(try scene.step(realElapsed: 0, commands: [
            .disconnectConnection(id: target), .connectToWindowEdge(id: 7, windowID: 99, anchor: .init(edge: .left, t: 0.5))]))
        XCTAssertEqual(try scene.renderSnapshotConnections().connections, before.connections,
                       "a later invalid command must reject the entire batch before deleting the target")
        _ = try scene.step(realElapsed: 0, commands: [.disconnectConnection(id: target)])
        let after = try scene.renderWorldSnapshot()
        XCTAssertEqual(after.connections, before.connections.filter { $0.id != target })
        XCTAssertEqual(after.sharedNozzleNodes, before.sharedNozzleNodes)
        XCTAssertEqual(after.balloons, before.balloons)
        _ = try scene.step(realElapsed: 0, commands: [.disconnectConnection(id: target), .disconnectConnection(id: -1)])
        XCTAssertEqual(try scene.renderSnapshotConnections().connections, after.connections)
        let compacted = try scene.step(realElapsed: 1.0 / 240, commands: [.removeBalloon(id: 5)])
        XCTAssertEqual(compacted.bodies.map(\.id), [7, 9])
        XCTAssertEqual(try scene.renderSnapshotConnections().connections.map(\.id), after.connections.map(\.id))
        let windowID = try XCTUnwrap(after.connections.first { $0.kind == .rubberBandWindow }?.id)
        _ = try scene.step(realElapsed: 0, commands: [.disconnectConnection(id: windowID)])
        XCTAssertEqual(try scene.renderSnapshotConnections().connections.count, 2)
        _ = try scene.step(realElapsed: 0, commands: [.disconnect(ids: [7], kinds: .all)])
        XCTAssertTrue(try scene.renderSnapshotConnections().connections.isEmpty)
        XCTAssertTrue(try scene.renderSnapshotConnections().sharedNozzleNodes.isEmpty)
        XCTAssertTrue(try XCTUnwrap(scene.renderSnapshotBalloons().first { $0.id == 7 }).isPinned)
    }

    func testExactDeletionRecordsReleasedEnergyAndDoesNotMutateACopiedWorld() throws {
        let asset = try asset()
        let first = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        var second = first
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 1, y: 0) }
        second.state.velocities = second.state.velocities.map { _ in Vec2(x: 0.2, y: 0) }
        var world = try World(bodies: [first, second])
        let knot = asset.nozzle.knot
        let a = WorldNozzleAnchor(body: 0, knot: (knot[0], knot[1]))
        let b = WorldNozzleAnchor(body: 1, knot: (knot[0], knot[1]))
        let target = try world.connectBalloons(a, b, stiffness: 1, dampingRatio: 0, activationLength: 0.001)
        _ = try world.connectBalloons(a, b, stiffness: 1, dampingRatio: 0, activationLength: 0.001)
        let result = world.step(dt: 1.0 / 240, substeps: 1, gravity: .zero)
        XCTAssertNil(result.failure)
        // Committed steps intentionally clear their transient pieces. Prepare the real next piece
        // before testing deletion cleanup and dictionary copy isolation.
        XCTAssertTrue(world.connections.bandPieces.isEmpty)
        world.prepareConnectionPiece(x0: world.bodies.map { $0.kernel.state.positions }, external: [], h: 1.0 / 240)
        XCTAssertNotNil(world.connections.bandPieces[target])
        let original = world
        let before = world.connectionPotential()
        XCTAssertGreaterThan(before, 0)
        let pending = world.connections.pendingSwitchEnergy
        world.disconnectConnection(id: target)
        let after = world.connectionPotential()
        XCTAssertLessThan(after, before)
        XCTAssertEqual(world.connections.pendingSwitchEnergy - pending, after - before, accuracy: 1e-14)
        XCTAssertEqual(world.bodies.map(\.kernel.state.positions), original.bodies.map(\.kernel.state.positions))
        XCTAssertEqual(world.bodies.map(\.kernel.state.velocities), original.bodies.map(\.kernel.state.velocities))
        XCTAssertEqual(original.connections.bands.count, 2)
        XCTAssertEqual(world.connections.bands.count, 1)
        XCTAssertNil(world.connections.bandPieces[target])
        XCTAssertNotNil(original.connections.bandPieces[target])
    }
}
