import Testing
import Foundation
@testable import BalloonCore

@Suite final class PendingBirthTests {
    @Test func testLegacyQueueRemainsVisibleUntilBothAddAndRestoreAreDrained() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        let world = PhysicsWorld(settings: PhysicsSettings(), rng: RandomSource(seed: 17))
        #expect(!world.hasPendingBirths)
        let restores: [WorldCommand] = (0..<3).map { index in
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: Double(index) * 3, y: 0),
                fill: 1, species: .air, tied: true, autoInflating: false, layer: .normal)
        }
        _ = try world.step(realElapsed: 0, obstacles: .empty, commands: [.registerMesh(asset)] + restores)
        #expect(world.hasPendingBirths)
        _ = try world.step(realElapsed: 0, obstacles: .empty, commands: [])
        #expect(!world.hasPendingBirths)
        _ = try world.step(realElapsed: 0, obstacles: .empty,
            commands: [.addBalloon(shape: .round, color: .ice, count: 3)])
        #expect(world.hasPendingBirths)
        _ = try world.step(realElapsed: 0, obstacles: .empty, commands: [])
        #expect(!world.hasPendingBirths)
    }
}
