import Foundation
import XCTest
import BalloonCore
@testable import BalloonSpace

final class World2ProductSmokeTests: XCTestCase {
    private func roundAsset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh"))
        return try BalloonMeshAsset.load(data)
    }

    func testAppSeamUsesProductRoundAsset() throws {
        let round = try roundAsset()
        let sample = try World2ProductSmoke.run(assets: [round], settings: PhysicsSettings())
        XCTAssertEqual(sample.boundaryVertexCount, round.vertexCount)
        XCTAssertEqual(sample.worldTime, 1.0 / 240.0, accuracy: 1e-12)
        var q65 = PhysicsSettings()
        q65.reduceSolverIterationsWhenOverloaded = true
        let configured = try World2ProductSmoke.run(assets: [round], settings: q65)
        XCTAssertTrue(configured.reduceSolverIterationsWhenOverloaded)
        XCTAssertFalse(configured.isOverloaded)
    }

    func testAppSeamUsesRealElapsedAndSubstepCap() throws {
        let round = try roundAsset()
        let frame = try World2ProductSmoke.runFrame(assets: [round], settings: PhysicsSettings(),
                                                    realElapsed: 1.0 / 60.0, maxSubsteps: 4)
        XCTAssertEqual(frame.tick, 1)
        XCTAssertEqual(frame.substeps, 4)
        XCTAssertEqual(frame.worldTime, 1.0 / 60.0, accuracy: 1e-12)
        XCTAssertEqual(frame.bodies.first?.id, 1)
    }

    func testAppSeamHoldsTwoBodiesAcrossFrames() throws {
        let round = try roundAsset()
        let width = round.keyframes.standard.map(\.x).max()! - round.keyframes.standard.map(\.x).min()!
        let scene = try World2ProductSmoke.makeScene(
            assets: [round], settings: PhysicsSettings(),
            placements: [.init(id: 10, shape: .round, offset: .zero, layer: .normal),
                         .init(id: 20, shape: .round, offset: Vector2(x: width + 0.01, y: 0), layer: .normal)]
        )
        let first = try scene.step(realElapsed: 1.0 / 60.0, maxSubsteps: 4)
        let second = try scene.step(realElapsed: 1.0 / 60.0, maxSubsteps: 4)
        XCTAssertEqual(first.pairs.map(\.state), [.admitted])
        XCTAssertEqual(second.bodies.map(\.id), [10, 20])
        XCTAssertEqual(second.tick, 2)
        XCTAssertEqual(second.worldTime, 1.0 / 30.0, accuracy: 1e-12)
        XCTAssertEqual(second.substeps, 4)
    }

    func testAppSeamCreatesAndRemovesRuntimeBody() throws {
        let scene = try World2ProductSmoke.makeScene(assets: [roundAsset()],
                                                     settings: PhysicsSettings(), placements: [])
        XCTAssertTrue(scene.snapshot().bodies.isEmpty)
        let born = try scene.step(realElapsed: 0,
                                  commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        XCTAssertEqual(born.bodies.map(\.id), [1])
        let removed = try scene.step(realElapsed: 1.0 / 240.0,
                                     commands: [.removeBalloon(id: 1)])
        XCTAssertTrue(removed.bodies.isEmpty)
        XCTAssertEqual(removed.worldTime, 1.0 / 240.0, accuracy: 1e-12)
    }
}
