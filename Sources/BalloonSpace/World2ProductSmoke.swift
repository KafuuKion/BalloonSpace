import BalloonCore
import BalloonWorld2

/// The app-side seam for an offscreen one-frame 2.x construction check. Product physics stays on PhysicsWorld.
enum World2ProductSmoke {
    struct Placement {
        let id: BalloonID
        let shape: BalloonShape
        let offset: Vector2
        let layer: BalloonLayer
    }

    /// Builds a persistent offscreen scene from the App's product assets.
    static func makeScene(assets: [BalloonMeshAsset], settings: PhysicsSettings,
                          placements: [Placement], obstacles: ObstacleSnapshot = .empty,
                          islandParallelism: Int = World2BackendCandidate.defaultIslandParallelism) throws -> World2FixedScene {
        let bodies = try placements.map { placement -> World2FixedScene.InitialBody in
            guard let asset = assets.first(where: { $0.shape == placement.shape.rawValue }) else {
                throw World2ProductProbe.ProbeError.invalidAsset("product asset not found for \(placement.shape.rawValue)")
            }
            return .init(id: placement.id, asset: asset, offset: placement.offset, layer: placement.layer)
        }
        return try World2FixedScene(bodies: bodies, settings: settings, obstacles: obstacles, assets: assets,
                                    islandParallelism: islandParallelism)
    }

    static func run(assets: [BalloonMeshAsset], settings: PhysicsSettings) throws -> World2ProductProbe.Sample {
        guard let asset = assets.first(where: { $0.shape == BalloonShape.round.rawValue }) else {
            throw World2ProductProbe.ProbeError.invalidAsset("round product asset not found")
        }
        return try World2ProductProbe(asset: asset, settings: settings).step()
    }

    /// Offscreen App-module seam for the real-elapsed frame and substep-cap contract.
    /// The normal App frame loop continues to call the 1.x PhysicsWorld.
    static func runFrame(assets: [BalloonMeshAsset], settings: PhysicsSettings,
                         realElapsed: Double, maxSubsteps: Int?, obstacles: ObstacleSnapshot = .empty,
                         obstacleDiscontinuity: Bool = false) throws -> World2FixedScene.Frame {
        guard let asset = assets.first(where: { $0.shape == BalloonShape.round.rawValue }) else {
            throw World2ProductProbe.ProbeError.invalidAsset("round product asset not found")
        }
        let scene = try makeScene(assets: [asset], settings: settings,
                                  placements: [.init(id: 1, shape: .round, offset: .zero, layer: .normal)])
        return try scene.step(realElapsed: realElapsed, maxSubsteps: maxSubsteps,
                              obstacles: obstacles, obstacleDiscontinuity: obstacleDiscontinuity)
    }
}
