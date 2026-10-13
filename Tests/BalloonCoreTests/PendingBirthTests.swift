import XCTest
@testable import BalloonCore

final class PendingBirthTests: XCTestCase {
    func testLegacyQueueRemainsVisibleUntilBothAddAndRestoreAreDrained() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        let world = PhysicsWorld(settings: PhysicsSettings(), rng: RandomSource(seed: 17))
        XCTAssertFalse(world.hasPendingBirths)
        let restores: [WorldCommand] = (0..<3).map { index in
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: Double(index) * 3, y: 0),
                fill: 1, species: .air, tied: true, autoInflating: false, layer: .normal)
        }
        _ = try world.step(realElapsed: 0, obstacles: .empty, commands: [.registerMesh(asset)] + restores)
        XCTAssertTrue(world.hasPendingBirths)
        _ = try world.step(realElapsed: 0, obstacles: .empty, commands: [])
        XCTAssertFalse(world.hasPendingBirths)
        _ = try world.step(realElapsed: 0, obstacles: .empty,
            commands: [.addBalloon(shape: .round, color: .ice, count: 3)])
        XCTAssertTrue(world.hasPendingBirths)
        _ = try world.step(realElapsed: 0, obstacles: .empty, commands: [])
        XCTAssertFalse(world.hasPendingBirths)
    }
}
