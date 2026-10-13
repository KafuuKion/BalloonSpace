import XCTest
@testable import BalloonCore

final class SizeMultiplierTests: XCTestCase {
    func testLiveResizePreservesVertexVelocityGeometryAndScheduledFill() throws {
        var settings = PhysicsSettings()
        settings.shapeSizeScale = ["round": 1.25]
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 84))
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3, height: 2))], windows: [])
        let born = try world.step(realElapsed: 0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = try XCTUnwrap(born.balloons.first?.id)
        let oldBody = try XCTUnwrap(world.body(of: id))
        let oldGas = try XCTUnwrap(world.gasNetwork(of: id))
        let ci = oldGas.nozzleChamber
        oldGas.addMoles(oldGas.standardMolesPerChamber[ci] * 0.2, species: .helium, chamber: ci)
        oldGas.addPuff(volume: 0.001, species: .air, placement: .nozzle, cursorChamber: nil,
                       env: world.currentEnvironment, smoothing: 0.2, allowOverInflation: true)
        for i in 0..<oldBody.vertexCount {
            oldBody.setVertex(i, velocity: Vector2(x: 0.1 + Double(i) * 0.0001, y: -0.04))
        }
        let oldCenter = oldBody.centroid
        let oldPositions = oldBody.positions
        let oldVelocities = oldBody.velocities
        let oldMixture = oldGas.mixtures[ci]
        let oldPending = oldGas.pendingMoles / oldGas.standardMoles
        let resized = try world.step(realElapsed: 0, obstacles: obstacles,
                                 commands: [.setSizeMultiplier(id: id, value: 2)])
        let body = try XCTUnwrap(world.body(of: id))
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        XCTAssertEqual(resized.balloons[0].sizeScale, 2.5)
        XCTAssertEqual(resized.balloons[0].sizeMultiplier, 2)
        XCTAssertEqual(body.centroid.x, oldCenter.x, accuracy: 1e-9)
        XCTAssertEqual(body.centroid.y, oldCenter.y, accuracy: 1e-9)
        for i in 0..<body.vertexCount {
            let expected = oldCenter + (oldPositions[i] - oldCenter) * 2
            XCTAssertEqual(body.positions[i].x, expected.x, accuracy: 1e-9)
            XCTAssertEqual(body.positions[i].y, expected.y, accuracy: 1e-9)
            XCTAssertEqual(body.velocities[i], oldVelocities[i])
        }
        let nFactor = gas.standardMolesPerChamber[ci] / oldGas.standardMolesPerChamber[ci]
        for i in oldMixture.moles.indices {
            XCTAssertEqual(gas.mixtures[ci].moles[i], oldMixture.moles[i] * nFactor, accuracy: 1e-12)
        }
        XCTAssertEqual(gas.pendingMoles / gas.standardMoles, oldPending, accuracy: 1e-9)
        XCTAssertEqual(gas.totalMoles / gas.standardMoles,
                       oldGas.totalMoles / oldGas.standardMoles, accuracy: 1e-9)
    }
}
