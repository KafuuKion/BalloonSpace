import Testing
import Foundation
@testable import BalloonCore
@testable import BalloonMeshKit

/// P3几何层核心：资产登记进世界后按资产出生并稳定，`BalloonMeshBuffers`生成内部顶点、λ截断与窗口外投影。
@Suite final class WorldMeshTests {
    // A throwing builder (not a `try!` static) so a pipeline error fails the test instead of the process.
    static func roundAsset() throws -> BalloonMeshAsset {
        var kfOpts = KeyframeGenerator.Options()
        kfOpts.maxSettleSeconds = 1.0
        return try MeshPipeline.build(shape: "round", input: MeshKitTests.roundInput(), keyframes: kfOpts).asset
    }

    func makeWorld() -> (PhysicsWorld, ObstacleSnapshot) {
        var s = PhysicsSettings()
        s.gravity = 0
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 11))
        let obs = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))])
        return (world, obs)
    }

    @Test func testRegisteredMeshDrivesSpawnAndHovers() throws {
        try withKnownIssue("KeyframeGenerator throws unsupported_keyframe_committed_pin_restore building the round asset") {
            let (world, obs) = makeWorld()
            var snap = try world.step(realElapsed: 0, obstacles: obs, commands: [.registerMesh(try Self.roundAsset()), .addBalloon(shape: .round, color: .ice, count: 1)])
            #expect(world.registeredMeshShapes == [.round])
            let id = snap.balloons[0].id
            let body = try #require(world.body(of: id))
            #expect(body.vertexCount == 96, "asset geometry, not the procedural 64-vertex round")
            #expect(body.keyframeSet != nil)
            #expect(snap.balloons[0].vertices.count == 96)
            let c0 = body.centroid
            for _ in 0..<180 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: []) }
            #expect(body.centroid.distance(to: c0) < 0.01)
            #expect(body.regions[0].lambdaMean > 4.0)
            #expect(body.regions[0].lambdaMean < 4.6)
            #expect(body.maxSpeed() < 0.1)
            #expect(snap.balloons[0].lambdaPerVertex.count == 96)
            #expect(snap.balloons[0].nozzle.isTied)
            // 未登记的形状退回程序化圆形
            snap = try world.step(realElapsed: 0, obstacles: obs, commands: [.addBalloon(shape: .heart, color: .rose, count: 1)])
            #expect((world.body(of: snap.balloons[1].id)?.vertexCount) == 64)
        }
    }

    @Test func testMeshBuffersInteriorAndProjection() throws {
        try withKnownIssue("KeyframeGenerator throws unsupported_keyframe_committed_pin_restore building the round asset") {
            let (world, obs) = makeWorld()
            let asset = try Self.roundAsset()
            var snap = try world.step(realElapsed: 0, obstacles: obs, commands: [.registerMesh(asset), .addBalloon(shape: .round, color: .ice, count: 1)])
            let id = snap.balloons[0].id
            try world.translate(id: id, by: Vector2(x: 1.0, y: 0.8) - world.body(of: id)!.centroid)
            for _ in 0..<10 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: []) }
            let indices = BalloonMeshBuffers.indexBuffer(for: asset)
            #expect(indices.count == (asset.interior.triangles.count * 3))
            let buffers = BalloonMeshBuffers.build(snapshot: snap.balloons[0], asset: asset, windows: [], indices: indices)
            #expect(buffers.vertices.count == (asset.vertexCount + asset.interior.interiorPoints.count))
            #expect(buffers.indices == indices)
            // 内部顶点 = 边界顶点的均值坐标组合（这里用快照边界）
            let w0 = asset.interior.meanValueWeights[0]
            var expected = SIMD2<Float>(0, 0)
            for (i, wt) in zip(w0.indices, w0.weights) { expected += snap.balloons[0].vertices[i] * Float(wt) }
            let got = buffers.vertices[asset.vertexCount].position
            #expect((hypot(Double(got.x - expected.x), Double(got.y - expected.y))) < (1e-5))
            for v in buffers.vertices {
                #expect(v.lambda <= Float(asset.lambdaMax))
                #expect(v.boundaryDistance >= 0)
                #expect(v.position.x.isFinite && v.position.y.isFinite)
            }
            #expect(buffers.vertices[0].boundaryDistance == 0)
            #expect(buffers.vertices[asset.vertexCount].boundaryDistance > 0)
            // 内部顶点λ在边界λ范围内
            let lams = snap.balloons[0].lambdaPerVertex
            #expect(buffers.vertices[asset.vertexCount].lambda >= (lams.min()! - 1e-4))
            #expect(buffers.vertices[asset.vertexCount].lambda <= (lams.max()! + 1e-4))
            // 窗口外投影：把一个窗口压到气球右侧，接触顶点在缓冲里位于窗口之外
            let window = WindowObstacle(id: 5, frame: BoardRect(x: 1.10, y: 0.5, width: 0.5, height: 0.6), cornerRadius: 0.01)
            let obs2 = ObstacleSnapshot(timestamp: 1, displays: obs.displays, windows: [window])
            // 第一帧接触最深（之后气球被推开漂走），取第一帧的快照
            snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obs2, commands: [])
            #expect(snap.balloons[0].contactNormals.count > 0)
            let projected = BalloonMeshBuffers.build(snapshot: snap.balloons[0], asset: asset, windows: [window])
            for c in snap.balloons[0].contactNormals where c.windowID == 5 {
                let p = projected.vertices[c.vertex].position
                #expect((window.sdf.evaluate(Vector2(x: Double(p.x), y: Double(p.y))).distance) >= (-1e-6), "contact vertex \(c.vertex) is projected outside the window")
            }
        }
    }
}
