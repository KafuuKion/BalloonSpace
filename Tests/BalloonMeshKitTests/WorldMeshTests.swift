import Testing
import Foundation
@testable import BalloonCore
@testable import BalloonMeshKit
import BalloonSolverV3

/// Geometric layer & GPU buffer projection checks on SolverV3 + unified V2 mesh assets.
@Suite final class WorldMeshTests {
    private static var assetsV2Directory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes-v2", isDirectory: true)
    }

    private func loadRoundV2() throws -> BalloonMeshAssetV2 {
        let data = try Data(contentsOf: Self.assetsV2Directory.appendingPathComponent("round.balloonmesh2"))
        return try BalloonMeshAssetV2.load(data)
    }

    private func makeWorld() -> (SolverV3RuntimeWorld, ObstacleSnapshot) {
        var s = PhysicsSettings()
        s.gravity = 0
        let world = SolverV3RuntimeWorld(settings: s, assetsDirectory: Self.assetsV2Directory)
        let obs = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))])
        return (world, obs)
    }

    @Test func testRegisteredMeshDrivesSpawnAndHovers() throws {
        let (world, obs) = makeWorld()
        let v2 = try loadRoundV2()
        var snap = world.step(dt: 0, obstacles: obs, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        #expect(snap.balloons.count == 1)
        #expect(snap.balloons[0].vertices.count == v2.vertexCount)
        let c0 = snap.balloons[0].centroid
        for _ in 0..<180 { snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: []) }
        let b = snap.balloons[0]
        #expect(hypot(Double(b.centroid.x - c0.x), Double(b.centroid.y - c0.y)) < 0.01)
        #expect(b.lambdaPerVertex.count == v2.vertexCount)
        #expect(b.nozzle.isTied)
    }

    @Test func testMeshBuffersInteriorAndProjection() throws {
        let (world, obs) = makeWorld()
        let asset = try loadRoundV2().toLegacyAsset()
        var snap = world.step(dt: 0, obstacles: obs, commands: [
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: 1.0, y: 0.8), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        for _ in 0..<10 { snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: []) }
        let indices = BalloonMeshBuffers.indexBuffer(for: asset)
        #expect(indices.count == asset.interior.triangles.count * 3)
        let buffers = BalloonMeshBuffers.build(snapshot: snap.balloons[0], asset: asset, windows: [], indices: indices)
        #expect(buffers.vertices.count == asset.vertexCount + asset.interior.interiorPoints.count)
        #expect(buffers.indices == indices)

        let w0 = asset.interior.meanValueWeights[0]
        var expected = SIMD2<Float>(0, 0)
        for (i, wt) in zip(w0.indices, w0.weights) { expected += snap.balloons[0].vertices[i] * Float(wt) }
        let got = buffers.vertices[asset.vertexCount].position
        #expect(hypot(Double(got.x - expected.x), Double(got.y - expected.y)) < 1e-5)
        for v in buffers.vertices {
            #expect(v.lambda <= Float(asset.lambdaMax))
            #expect(v.boundaryDistance >= 0)
            #expect(v.position.x.isFinite && v.position.y.isFinite)
        }
        #expect(buffers.vertices[0].boundaryDistance == 0)
        #expect(buffers.vertices[asset.vertexCount].boundaryDistance > 0)

        let window = WindowObstacle(id: 5, frame: BoardRect(x: 1.08, y: 0.5, width: 0.5, height: 0.6), cornerRadius: 0.01)
        let obs2 = ObstacleSnapshot(timestamp: 1, displays: obs.displays, windows: [window])
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs2, commands: [])
        let projected = BalloonMeshBuffers.build(snapshot: snap.balloons[0], asset: asset, windows: [window])
        for c in snap.balloons[0].contactNormals where c.windowID == 5 {
            let p = projected.vertices[c.vertex].position
            #expect(window.sdf.evaluate(Vector2(x: Double(p.x), y: Double(p.y))).distance >= -1e-6)
        }
    }
}
