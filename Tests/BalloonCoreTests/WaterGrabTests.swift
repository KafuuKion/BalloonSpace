import Testing
import Foundation
@testable import BalloonCore

@Suite final class WaterGrabTests {
    private static let display = DisplayRegion(
        id: 1,
        frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506)
    )

    private func assets() throws -> [BalloonMeshAsset] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes")
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        return try names.filter { $0.hasSuffix(".balloonmesh") }.map {
            try BalloonMeshAsset.load(try Data(contentsOf: root.appendingPathComponent($0)))
        }
    }

    /// 与`deflated_main --grab --states water --scenes floor`同一条产品路径：
    /// 标准重力下把球放在下边界，光标用1秒横移0.3m，返回质心跟随率。
    private func followRatio(shape: BalloonShape, liquid: Bool) throws -> Double {
        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260918))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [Self.display], windows: [])
        for asset in try assets() {
            _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                           commands: [.registerMesh(asset)])
        }

        var snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                                  commands: [.addBalloon(shape: shape, color: .ice, count: 1)])
        while snapshot.balloons.isEmpty {
            snapshot = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        }
        let id = try #require(snapshot.balloons.last?.id)
        let startPosition = Vector2(x: 0.7, y: 0.14)
        let body = try #require(world.body(of: id))
        try world.translate(id: id, by: startPosition - body.centroid)
        world.setVelocity(of: id, .zero)

        var commands: [WorldCommand] = [.tieNozzle(id: id)]
        if liquid { commands.append(.setGas(id: id, species: .liquidWater)) }
        for _ in 0..<420 {
            _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
            commands = []
            world.setVelocity(of: id, .zero)
            try world.translate(id: id, by: startPosition - body.centroid)
        }
        for _ in 0..<120 {
            _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        }

        var cursor = body.centroid
        commands = [.grabBegin(id: id, worldPoint: cursor)]
        for _ in 0..<30 {
            _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
            commands = []
        }
        let centroidStart = body.centroid
        let travel = 0.3
        for _ in 0..<60 {
            cursor += Vector2(x: travel / 60.0, y: 0)
            _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                           commands: [.grabMove(worldPoint: cursor)])
        }
        let ratio = (body.centroid - centroidStart).x / travel
        _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [.grabEnd])
        return ratio
    }

    // testAllWaterBalloonsFollowCursorAtDefaultGrabLimit moved to the App's construction (2026-12-05): the
    // reference fixture translated standard-size bodies to centroid height 0.14 m (into the floor; refused as
    // world_hard_wall_penetration at external_transport) and filled them with setGas(.liquidWater), which the
    // App refuses. ProductionReproTests.prodAllWaterBalloonsFollowCursorAtDefaultGrabLimit runs all seven
    // families with the App's water route and the same 0.3 follow threshold.

    // testDryAirGrabIsUnchangedByWeightScaling moved to the App's construction (2026-12-05): same fixture
    // problem as above (pinned translation into the floor). ProductionReproTests.prodDryAirGrabIsUnchangedByWeightScaling
    // keeps both checks (follow > 0.8; weight multiple 0 and 1 give bit-identical dry-air follow).
}
