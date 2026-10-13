import Foundation
import BalloonCore
import BalloonWorld2

/// Default 2.x backend on the App physics thread. A frame is published only with a complete snapshot and archive.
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

    static let defaultIslandParallelism = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount))
    /// Startup-only differential reference for native measurements; no product setting or per-step environment read.
    static let defaultCohortAssemblyParallelism = ProcessInfo.processInfo.environment["BALLOON_WORLD2_COHORT_ASSEMBLY"] != "0"
    static let defaultSparseBaseValuesBuffered = ProcessInfo.processInfo.environment["BALLOON_WORLD2_SPARSE_BASE_BUFFER"] != "0"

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
        return uniformGasSettings(settings)
    }

    /// The current default gas model has one uniform body cell. Keep the user's stored choices outside this copy.
    static func uniformGasSettings(_ settings: PhysicsSettings) -> PhysicsSettings {
        var result = settings
        result.inflatePlacement = .nozzle
        result.deflatePlacement = .nozzleRemove
        result.autoInflatePlacement = .nozzle
        return result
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
    private var committedArchive: WorldPersistence.SavedWorld?
    private let assets: [BalloonMeshAsset]
    private let settings: PhysicsSettings
    private let assetsByShape: [BalloonShape: BalloonMeshAsset]
    private let connectionTuning: World2FixedScene.ConnectionTuning?
    private let automaticSeedDeferralEnabled: Bool
    private let islandParallelism: Int
    private let cohortAssemblyParallelism: Bool
    private let sparseBaseValuesBuffered: Bool
    /// Configured upper bound, independent of the number of awake islands or occupied worker lanes.
    var configuredIslandParallelism: Int { islandParallelism }
    var configuredCohortAssemblyParallelism: Bool { cohortAssemblyParallelism }
    var configuredSparseBaseValuesBuffered: Bool { sparseBaseValuesBuffered }
    private var pendingInitialArchive: WorldPersistence.SavedWorld?
    private var initialArchiveRejected = false
    /// The actual reference-type scene owns band IDs. Read only on the physics thread, or while it is stopped.
    /// The UI consumes the snapshot's published scope under App.lock instead of reading this property directly.
    var connectionScope: AnyObject? { scene }
    private var deferredSystemCommands: [WorldCommand] = []
    private(set) var fallbackReason: String?
    /// Available only for the current rejected step after its release-only scene, snapshot and archive all validated.
    /// The App may publish this state while preserving the original failure until a normal frame succeeds.
    private(set) var recoveredTerminationSnapshot: WorldSnapshot?
    /// Includes restoration waiting for startup commands, but never a rejected archive.
    var hasPendingBirths: Bool {
        scene?.hasPendingBirths == true
            || (!initialArchiveRejected && pendingInitialArchive?.balloons.isEmpty == false)
    }
    var isWaitingForInitialArchive: Bool { pendingInitialArchive != nil && !initialArchiveRejected }

    /// Committed eligibility readings for the explicit offscreen startup investigation.
    func balloonSleepDiagnostics() -> [World2FixedScene.BalloonSleepDiagnostic] {
        scene?.balloonSleepDiagnostics() ?? []
    }

    init(assets: [BalloonMeshAsset], settings: PhysicsSettings,
         connectionTuning: World2FixedScene.ConnectionTuning? = nil,
         automaticSeedDeferralEnabled: Bool = false,
         initialArchive: WorldPersistence.SavedWorld? = nil,
         islandParallelism: Int = World2BackendCandidate.defaultIslandParallelism,
         cohortAssemblyParallelism: Bool = World2BackendCandidate.defaultCohortAssemblyParallelism,
         sparseBaseValuesBuffered: Bool = World2BackendCandidate.defaultSparseBaseValuesBuffered) {
        self.assets = assets
        self.settings = settings
        self.connectionTuning = connectionTuning
        self.automaticSeedDeferralEnabled = automaticSeedDeferralEnabled
        self.islandParallelism = islandParallelism
        self.cohortAssemblyParallelism = cohortAssemblyParallelism && (2...4).contains(islandParallelism)
        self.sparseBaseValuesBuffered = sparseBaseValuesBuffered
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
                                         automaticSeedDeferralEnabled: automaticSeedDeferralEnabled,
                                         islandParallelism: islandParallelism,
                                         cohortAssemblyParallelism: self.cohortAssemblyParallelism,
                                         sparseBaseValuesBuffered: self.sparseBaseValuesBuffered)
        } catch {
            fallbackReason = "2.x scene construction: \(error)"
        }
    }

    /// Read only on the App physics thread, after a successful candidate step.
    func archive() throws -> WorldPersistence.SavedWorld {
        if let committedArchive { return committedArchive }
        guard let scene else { throw WorldPersistence.World2ArchiveError.unsupported("candidate is inactive") }
        return try WorldPersistence.saved(from: scene)
    }

    func step(realElapsed: Double, maxSubsteps: Int?, commands: [WorldCommand],
              obstacles: ObstacleSnapshot, discontinuity: Bool) -> Result {
        recoveredTerminationSnapshot = nil
        if pendingInitialArchive?.balloons.contains(where: { $0.ordinaryMaterialArchive != nil || $0.ordinaryFluidArchive != nil }) == true {
            return fallBack("ordinary material archive is not a World2 recipe", preserveScene: true)
        }
        for command in commands {
            if case let .restoreBalloon(_, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, material, fluid) = command,
               material != nil || fluid != nil {
                return fallBack("ordinary material archive is not a World2 recipe", preserveScene: true)
            }
        }
        if initialArchiveRejected, let fallbackReason {
            // An invalid archive cannot become a clean scene merely because another command arrives.
            return .fellBack(fallbackReason)
        }
        var startupRestoreCommandsToSkip = 0
        if var archive = pendingInitialArchive {
            let restoreCommands = commands.compactMap { command -> (BalloonShape, BalloonColor)? in
                if case let .restoreBalloon(shape, color, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _) = command {
                    return (shape, color)
                }
                return nil
            }
            if !archive.balloons.isEmpty && restoreCommands.isEmpty {
                do {
                    var globals: [WorldCommand] = []
                    for command in commands {
                        switch command {
                        case let .registerMesh(asset):
                            guard let shape = BalloonShape(rawValue: asset.shape), assetsByShape[shape] == asset else {
                                throw WorldPersistence.World2ArchiveError.unsupported("runtime mesh registration is not mapped")
                            }
                        case .applySettings, .setNextGas, .pause, .resume, .setOverloaded:
                            globals.append(command)
                        default:
                            throw WorldPersistence.World2ArchiveError.unsupported("body-dependent command arrived before startup archive restoration")
                        }
                    }
                    // Use the same transactional command validation, including settings/gas order, as the live scene.
                    // The temporary empty scene owns no archive state and advances no physical time.
                    let validator = try World2FixedScene(bodies: [], settings: settings, assets: assets,
                                                        connectionTuning: connectionTuning,
                                                        automaticSeedDeferralEnabled: automaticSeedDeferralEnabled,
                                                islandParallelism: islandParallelism,
                                         cohortAssemblyParallelism: self.cohortAssemblyParallelism,
                                         sparseBaseValuesBuffered: self.sparseBaseValuesBuffered)
                    _ = try validator.step(realElapsed: 0, maxSubsteps: maxSubsteps,
                                           commands: deferredSystemCommands + globals, obstacles: .empty)
                    deferredSystemCommands.append(contentsOf: globals)
                    fallbackReason = nil
                    return .inactive
                } catch {
                    return fallBack("2.x startup command rejected: \(error)", preserveScene: true)
                }
            }
            guard restoreCommands.count == archive.balloons.count,
                  zip(restoreCommands, archive.balloons).allSatisfy({ pair in
                      pair.0.0.rawValue == pair.1.shape && pair.0.1 == pair.1.color
                  }) else {
                return fallBack("startup restoration commands differ from the 2.x archive", preserveScene: true)
            }
            // Placement is resolved against the first real window table. The archive still owns gas and connections.
            let placements = commands.compactMap { command -> (Vector2, BalloonLayer, Bool)? in
                if case let .restoreBalloon(_, _, position, _, _, _, _, layer, _, explicit, _, _, _, _, _, _, _, _) = command {
                    return (position, layer, explicit)
                }
                return nil
            }
            for index in archive.balloons.indices {
                archive.balloons[index].x = placements[index].0.x
                archive.balloons[index].y = placements[index].0.y
                archive.balloons[index].layer = placements[index].1.rawValue
                archive.balloons[index].layerIsExplicit = placements[index].2
            }
            do {
                // Empty archives also carry nextGas and must pass the complete persistence validation.
                scene = try WorldPersistence.restoredWorld2Scene(from: archive, assets: assets,
                                                                 settings: settings, obstacles: obstacles,
                                                                 connectionTuning: connectionTuning,
                                                                 automaticSeedDeferralEnabled: automaticSeedDeferralEnabled,
                                                         islandParallelism: islandParallelism,
                                         cohortAssemblyParallelism: self.cohortAssemblyParallelism,
                                         sparseBaseValuesBuffered: self.sparseBaseValuesBuffered)
                pendingInitialArchive = nil
                startupRestoreCommandsToSkip = archive.balloons.count
            } catch {
                initialArchiveRejected = true
                return fallBack("2.x startup archive rejected: \(error)", preserveScene: true)
            }
        }
        if scene == nil && committedArchive == nil && commands.contains(where: {
            switch $0 {
            case .addBalloon, .restoreBalloon: return true
            default: return false
            }
        }) {
            do {
                scene = try World2FixedScene(bodies: [], settings: settings, obstacles: obstacles,
                                             assets: assets, connectionTuning: connectionTuning,
                                             automaticSeedDeferralEnabled: automaticSeedDeferralEnabled,
                                         islandParallelism: islandParallelism,
                                         cohortAssemblyParallelism: self.cohortAssemblyParallelism,
                                         sparseBaseValuesBuffered: self.sparseBaseValuesBuffered)
                fallbackReason = nil
                startupRestoreCommandsToSkip = 0
            } catch {
                return fallBack("2.x clean scene recovery failed: \(error)")
            }
        }
        guard let scene else { return .inactive }
        var mapped = deferredSystemCommands
        for command in commands {
            if case .restoreBalloon = command, startupRestoreCommandsToSkip > 0 {
                startupRestoreCommandsToSkip -= 1
                continue
            }
            if case let .registerMesh(asset) = command {
                guard let shape = BalloonShape(rawValue: asset.shape), assetsByShape[shape] == asset else {
                    return fallBack("runtime mesh registration is not mapped", preserveScene: true)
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
            do {
                committedArchive = try WorldPersistence.saved(frame: frame, snapshot: snapshot)
            } catch {
                return fallBack("2.x archive rejected: \(error)")
            }
            deferredSystemCommands.removeAll()
            fallbackReason = nil
            return .frame(frame, snapshot)
        } catch {
            let reason = "2.x frame rejected: \(error)"
            let ends = commands.filter { command in
                switch command {
                case .grabEnd, .dragEnd, .inflateHoldEnd, .surfaceForceEnd: return true
                default: return false
                }
            }
            // This catch owns a transactional step rejection, never a post-commit snapshot/archive failure.
            if committedArchive != nil, !ends.isEmpty {
                do {
                    var recoveredArchive: WorldPersistence.SavedWorld?
                    let (_, recovered) = try scene.endGesturesAfterRejectedFrame(ends) { frame, snapshot in
                        recoveredArchive = try WorldPersistence.saved(frame: frame, snapshot: snapshot)
                    }
                    committedArchive = recoveredArchive
                    recoveredTerminationSnapshot = recovered
                } catch {
                    // The dedicated scene transaction rolls back its releases and validation together.
                    // Preserve both the previous archive and the original failure diagnostic.
                }
            }
            return fallBack(reason, preserveScene: true)
        }
    }

    private func fallBack(_ reason: String, preserveScene: Bool = false) -> Result {
        // World2FixedScene.step is transactional. A rejected step retains its last legal scene.
        if !preserveScene {
            scene = nil
            pendingInitialArchive = nil
        }
        fallbackReason = reason
        return .fellBack(reason)
    }
}
