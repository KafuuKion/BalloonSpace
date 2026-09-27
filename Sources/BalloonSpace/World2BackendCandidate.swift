import BalloonCore
import BalloonWorld2

/// Explicit, offscreen 2.x candidate on the App physics thread. 1.x remains the authoritative snapshot.
/// Once a required product contract is unsupported, the candidate stops instead of silently skipping an input.
final class World2BackendCandidate {
    enum Result {
        case frame(World2FixedScene.Frame)
        case fellBack(String)
        case inactive
    }

    static let launchArgument = "--world2-candidate-backend"

    private var scene: World2FixedScene?
    private let assetsByShape: [BalloonShape: BalloonMeshAsset]
    private(set) var fallbackReason: String?

    init(assets: [BalloonMeshAsset], settings: PhysicsSettings) {
        var catalog: [BalloonShape: BalloonMeshAsset] = [:]
        for asset in assets {
            guard let shape = BalloonShape(rawValue: asset.shape) else { continue }
            catalog[shape] = asset
        }
        assetsByShape = catalog
        do {
            scene = try World2FixedScene(bodies: [], settings: settings, assets: assets)
        } catch {
            fallbackReason = "2.x scene construction: \(error)"
        }
    }

    /// Explicit candidate archive path. The normal App persistence still writes its 1.x authoritative snapshot.
    func archive() throws -> WorldPersistence.SavedWorld {
        guard let scene else { throw WorldPersistence.World2ArchiveError.unsupported("candidate is inactive") }
        return try WorldPersistence.saved(from: scene)
    }

    func step(realElapsed: Double, maxSubsteps: Int?, commands: [WorldCommand],
              obstacles: ObstacleSnapshot, discontinuity: Bool) -> Result {
        guard let scene else { return .inactive }
        var mapped: [WorldCommand] = []
        for command in commands {
            if case let .registerMesh(asset) = command {
                guard let shape = BalloonShape(rawValue: asset.shape), assetsByShape[shape] == asset else {
                    return fallBack("runtime mesh registration is not mapped")
                }
                continue
            }
            mapped.append(command)
        }
        do {
            let frame = try scene.step(realElapsed: realElapsed, maxSubsteps: maxSubsteps,
                                       commands: mapped, obstacles: obstacles,
                                       obstacleDiscontinuity: discontinuity)
            if scene.requiresPostBirthSelfIntersectionWatch {
                return fallBack("crowded display birth needs post-birth self-intersection recovery")
            }
            return .frame(frame)
        } catch {
            return fallBack("2.x frame rejected: \(error)")
        }
    }

    private func fallBack(_ reason: String) -> Result {
        scene = nil
        fallbackReason = reason
        return .fellBack(reason)
    }
}
