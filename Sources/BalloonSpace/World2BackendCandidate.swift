import Foundation
import BalloonCore
import BalloonWorld2

/// Explicit 2.x candidate on the App physics thread. It stays offscreen by default; an experimental launch argument
/// can publish its complete snapshot and archive after both are readable.
/// Once a required product contract is unsupported, the candidate stops instead of silently skipping an input.
final class World2BackendCandidate {
    enum Result {
        /// A committed frame and the complete product snapshot of that same state. Never a frame without its snapshot.
        case frame(World2FixedScene.Frame, WorldSnapshot)
        case fellBack(String)
        case inactive
    }

    static let launchArgument = "--world2-candidate-backend"
    static let authorityLaunchArgument = "--world2-authoritative-backend"
    static let legacyWorld1LaunchArgument = "--legacy-world1-backend"
    static let experimentalConnectionsLaunchArgument = "--world2-experimental-connections"
    static let experimentalSeedDeferralLaunchArgument = "--world2-experimental-seed-deferral"
    static let isolatedPreviewLaunchArgument = "--world2-isolated-preview"

    static let defaultConnectionTuning = World2FixedScene.ConnectionTuning(
        stiffness: 1, dampingRatio: 0.9,
        activationLength: 0.001, bindDuration: 1,
        pinDampingRatio: 0.9
    )

    static func isolatedPreviewEnabled(arguments: [String]) -> Bool {
        arguments.contains(authorityLaunchArgument) && arguments.contains(isolatedPreviewLaunchArgument)
    }

    /// The isolated visual fixture has no cursor gas-source map yet. Keep the user's settings untouched while
    /// selecting the only gas placement currently supported by the fixed product scene for this explicit fixture.
    static func isolatedPreviewSettings(_ settings: PhysicsSettings, arguments: [String]) -> PhysicsSettings {
        guard isolatedPreviewEnabled(arguments: arguments) else { return settings }
        var preview = settings
        preview.inflatePlacement = .nozzle
        preview.deflatePlacement = .nozzleRemove
        preview.autoInflatePlacement = .nozzle
        return preview
    }

    static func experimentalSeedDeferralEnabled(arguments: [String]) -> Bool {
        arguments.contains(authorityLaunchArgument) && arguments.contains(experimentalSeedDeferralLaunchArgument)
    }

    static func experimentalConnectionTuning(arguments: [String]) -> World2FixedScene.ConnectionTuning? {
        guard arguments.contains(authorityLaunchArgument),
              arguments.contains(experimentalConnectionsLaunchArgument) else { return nil }
        return World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9,
                                                 activationLength: 0.001, bindDuration: 1,
                                                 pinDampingRatio: 0.9)
    }

    private var scene: World2FixedScene?
    private let assets: [BalloonMeshAsset]
    private let settings: PhysicsSettings
    private let assetsByShape: [BalloonShape: BalloonMeshAsset]
    private let connectionTuning: World2FixedScene.ConnectionTuning?
    private let automaticSeedDeferralEnabled: Bool
    private var pendingInitialArchive: WorldPersistence.SavedWorld?
    private var startupRestoreCommandsToSkip = 0
    private(set) var fallbackReason: String?
    var isWaitingForInitialArchive: Bool { pendingInitialArchive != nil && fallbackReason == nil }

    init(assets: [BalloonMeshAsset], settings: PhysicsSettings,
         connectionTuning: World2FixedScene.ConnectionTuning? = nil,
         automaticSeedDeferralEnabled: Bool = false,
         initialArchive: WorldPersistence.SavedWorld? = nil) {
        self.assets = assets
        self.settings = settings
        self.connectionTuning = connectionTuning
        self.automaticSeedDeferralEnabled = automaticSeedDeferralEnabled
        pendingInitialArchive = initialArchive
        var catalog: [BalloonShape: BalloonMeshAsset] = [:]
        for asset in assets {
            guard let shape = BalloonShape(rawValue: asset.shape) else { continue }
            catalog[shape] = asset
        }
        assetsByShape = catalog
        if initialArchive != nil { return }
        do {
            scene = try World2FixedScene(bodies: [], settings: settings, assets: assets,
                                         connectionTuning: connectionTuning,
                                         automaticSeedDeferralEnabled: automaticSeedDeferralEnabled)
        } catch {
            fallbackReason = "2.x scene construction: \(error)"
        }
    }

    /// Read only on the App physics thread, after a successful candidate step.
    func archive() throws -> WorldPersistence.SavedWorld {
        guard let scene else { throw WorldPersistence.World2ArchiveError.unsupported("candidate is inactive") }
        return try WorldPersistence.saved(from: scene)
    }

    func step(realElapsed: Double, maxSubsteps: Int?, commands: [WorldCommand],
              obstacles: ObstacleSnapshot, discontinuity: Bool) -> Result {
        if let archive = pendingInitialArchive {
            if archive.balloons.isEmpty {
                pendingInitialArchive = nil
                do {
                    scene = try World2FixedScene(bodies: [], settings: settings, obstacles: obstacles,
                                                 assets: assets, connectionTuning: connectionTuning,
                                                 automaticSeedDeferralEnabled: automaticSeedDeferralEnabled)
                } catch {
                    return fallBack("2.x clean scene fallback failed: \(error)")
                }
            } else {
                let restoreCommands = commands.compactMap { command -> (BalloonShape, BalloonColor)? in
                    if case let .restoreBalloon(shape, color, _, _, _, _, _, _, _, _, _, _, _, _, _) = command {
                        return (shape, color)
                    }
                    return nil
                }
                if restoreCommands.isEmpty {
                    guard commands.allSatisfy({ if case .registerMesh = $0 { return true }; return false }) else {
                        return fallBack("product command arrived before startup archive restoration")
                    }
                    return .inactive
                }
                guard restoreCommands.count == archive.balloons.count,
                      zip(restoreCommands, archive.balloons).allSatisfy({ pair in
                          pair.0.0.rawValue == pair.1.shape && pair.0.1 == pair.1.color
                      }) else {
                    return fallBack("startup restoration commands differ from the 2.x archive")
                }
                do {
                    scene = try WorldPersistence.restoredWorld2Scene(from: archive, assets: assets,
                                                                     settings: settings, obstacles: obstacles,
                                                                     connectionTuning: connectionTuning,
                                                                     automaticSeedDeferralEnabled: automaticSeedDeferralEnabled)
                    pendingInitialArchive = nil
                    startupRestoreCommandsToSkip = archive.balloons.count
                } catch {
                    NSLog("2.x startup archive rejected (%@), falling back to clean 2.x scene", String(describing: error))
                    pendingInitialArchive = nil
                    startupRestoreCommandsToSkip = 0
                    do {
                        scene = try World2FixedScene(bodies: [], settings: settings, obstacles: obstacles,
                                                     assets: assets, connectionTuning: connectionTuning,
                                                     automaticSeedDeferralEnabled: automaticSeedDeferralEnabled)
                    } catch {
                        return fallBack("2.x clean scene fallback failed: \(error)")
                    }
                }
            }
        }
        if scene == nil && commands.contains(where: {
            switch $0 {
            case .addBalloon, .restoreBalloon: return true
            default: return false
            }
        }) {
            do {
                scene = try World2FixedScene(bodies: [], settings: settings, obstacles: obstacles,
                                             assets: assets, connectionTuning: connectionTuning,
                                             automaticSeedDeferralEnabled: automaticSeedDeferralEnabled)
                fallbackReason = nil
                startupRestoreCommandsToSkip = 0
            } catch {
                return fallBack("2.x clean scene recovery failed: \(error)")
            }
        }
        guard let scene else { return .inactive }
        var mapped: [WorldCommand] = []
        for command in commands {
            if case .restoreBalloon = command, startupRestoreCommandsToSkip > 0 {
                startupRestoreCommandsToSkip -= 1
                continue
            }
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
            let snapshot: WorldSnapshot
            do {
                snapshot = try scene.renderWorldSnapshot()
            } catch {
                return fallBack("2.x snapshot rejected: \(error)")
            }
            return .frame(frame, snapshot)
        } catch {
            return fallBack("2.x frame rejected: \(error)")
        }
    }

    private func fallBack(_ reason: String) -> Result {
        scene = nil
        pendingInitialArchive = nil
        fallbackReason = reason
        return .fellBack(reason)
    }
}
