import Testing
import Foundation
import BalloonCore
@testable import BalloonSpace

/// On-screen run 2026-12-06 11:26–11:29 (logs app-onscreen-{2,3}.log): 3 default births, IPC
/// `add` to 10 and then to 20, quit, relaunch. The relaunch showed 2 balloons at first and was read
/// as "2 of 20 restored". Its native-ready.json has restore null, simTime 0 and
/// startupResetCountOnLaunch true: nothing was restored. 「启动时重置气球数量」 (resetCountOnLaunch,
/// default on as in 1.2.2; v1 §4.1.4.3) starts each launch with 「默认气球数量」 (3), born one per
/// step; the 2 were the first default births.
///
/// This suite replays that session on the World the App runs (R141OwnedAppRuntime.makeRuntimeWorld
/// with its catalog, the on-screen display, windows and pixel size) with the runtime's own steps:
/// IPC adds normalized and queued in `pending`, consumed by the next step; startup births retried
/// after each step; the quit save as encodeCheckpointOnQueue writes it; the relaunch through
/// R141OwnedCheckpointStartup.select and restoreCheckpoint's version-3 path.
/// No App, IPC socket or ~/Library data is used.
@Suite struct QuitRestoreBalloonCountTests {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    /// The on-screen display, its normal-layer windows and pixel size (first-real-tracker-snapshot,
    /// r141-contact-display-mapping in app-onscreen-2.log).
    static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3.9394549149041587, height: 2.5464667227177173))
    static let windows: [WindowObstacle] = [
        (28551, [1.3565827236148562, 0.98869588331252223, 1.2262894676744462, 0.81241677233432064]),
        (22785, [0.09388778736882479, 0.71469683037901321, 2.7055011380567469, 1.7168052547442247]),
        (67, [0.67254312992770415, 0.17819518827144296, 1.8394342015116694, 1.2282055449676876]),
        (28140, [1.0883319025610709, 1.2262894676744462, 1.7627911097820164, 0.83540969985321645]),
        (26507, [1.6995605591050529, 0.87373124571804295, 0.53650164210757023, 0.7281093714317024]),
        (15597, [0.14178971969985785, 0.56524280150619011, 1.3814917284269934, 1.2895200183514099]),
    ].map { id, f in
        WindowObstacle(id: id, frame: BoardRect(x: f[0], y: f[1], width: f[2], height: f[3]),
                       layer: .normal, cornerRadius: 0.019160772932413223)
    }
    static let metersPerPixel = 0.00095803864662066113
    /// Every family the App offers, in a fixed order (the on-screen run drew them at random).
    static let shapes: [BalloonShape] = [.round, .heart, .bunny, .donut, .notes, .treble, .rabbitCookie]
    let dt = 1.0 / 60

    private struct Catalog {
        let policies: [BalloonShape: OrdinaryBirthMaterialPolicy]
        let assets: [BalloonMeshAsset]
    }
    /// The daily NC7 selection plus the general single-cavity Donut and the approved Treble from
    /// R141Owned, as R141OwnedAppRuntime.init registers its ordinaryAssets.
    private static func catalog() throws -> Catalog {
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: resources)
        let r141 = resources.appendingPathComponent("R141Owned")
        let index = try Data(contentsOf: r141.appendingPathComponent("accepted-index.json"))
        func payload(_ family: PreparedApprovedHoleGeometry.Family, _ file: String) throws -> BalloonMeshAsset {
            let prepared = try PreparedApprovedHoleGeometry.prepare(indexData: index,
                resourceData: Data(contentsOf: r141.appendingPathComponent(file)), family: family)
            let raw = try #require(try JSONSerialization.jsonObject(with: prepared.content.rawResource) as? [String: Any])
            return try BalloonMeshAsset.load(JSONSerialization.data(withJSONObject: try #require(raw["geometry_payload"])))
        }
        let donut = try payload(.donut, "donut.nc7geometry.json")
        let treble = try payload(.treble, "treble.nc7geometry.json")
        return Catalog(policies: selection.policies,
                       assets: selection.familyAssets + [donut.singleCavity() ?? donut, treble])
    }

    private func obstacles(_ t: Double) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: t, displays: [Self.display], windows: Self.windows)
    }

    /// One App session: the runtime's world, pending queue and waiting startup births.
    private final class Session {
        let catalog: Catalog
        let physics: PhysicsSettings
        let world: PhysicsWorld
        var pending: [WorldCommand] = []
        var births: NC7DefaultStartupBirths?
        var frame: OwnedWorldFrame
        var t: Double
        init(catalog: Catalog, physics: PhysicsSettings, world: PhysicsWorld, births: NC7DefaultStartupBirths?,
             frame: OwnedWorldFrame, t: Double) {
            self.catalog = catalog; self.physics = physics; self.world = world
            self.births = births; self.frame = frame; self.t = t
        }
        var count: Int { frame.metadata.balloons.count }
    }

    /// R141OwnedAppRuntime.makeRuntimeWorld, transactional frames and the display pixel size.
    private func appWorld(_ settings: PhysicsSettings, _ catalog: Catalog) -> PhysicsWorld {
        let world = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
            birthMaterialPolicies: catalog.policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        world.transactionalFrames = true
        world.numericalContactMetersPerPixel = Self.metersPerPixel
        return world
    }

    private static func preferences() -> AppSettings {
        var preferences = NC7StableValidation.defaults()
        preferences.randomShapeOnLaunch = false
        preferences.randomColorOnLaunch = false
        return preferences
    }

    /// initializeAfterTrackerSnapshot's fresh path: register the catalog, request the default births.
    private func freshLaunch(_ catalog: Catalog) throws -> Session {
        let preferences = Self.preferences()
        let physics = NC7AppliedSettings(settings: preferences).physics
        let world = appWorld(physics, catalog)
        let empty = try world.stepOwned(realElapsed: 0, obstacles: obstacles(0),
            commands: catalog.assets.map { WorldCommand.registerMesh($0) })
        var births = NC7DefaultStartupBirths(NC7BirthCommandNormalizer.defaultBirths(settings: preferences,
            shapes: Self.shapes, colors: [.ice], resolveDecor: { _ in .none }))
        let frame = try births.attempt(world: world, assets: catalog.assets, obstacles: obstacles(0), accepted: empty)
        world.setMaterialTailRowCandidateEnabled(true)
        return Session(catalog: catalog, physics: physics, world: world,
                       births: births.hasPendingRequests ? births : nil, frame: frame, t: 0)
    }

    /// advance(): the step consumes everything pending, then waiting startup births retry.
    private func advance(_ app: Session, frames: Int = 1) throws {
        for _ in 0..<frames {
            let commands = app.pending; app.pending.removeAll()
            var frame = try app.world.stepOwned(realElapsed: dt, obstacles: obstacles(app.t),
                                                commands: commands, substepsPerFrame: 4)
            if var births = app.births {
                frame = try births.attempt(world: app.world, assets: app.catalog.assets,
                                           obstacles: obstacles(app.t), accepted: frame)
                app.births = births.hasPendingRequests ? births : nil
            }
            app.frame = frame
            app.t += dt
        }
    }

    /// IPC `add --count n` (IPCCommands "add"): n single `.addBalloon`s, normalized against the
    /// accepted frame as the runtime's enqueue does, queued for the next step.
    private func ipcAdd(_ app: Session, _ n: Int) throws {
        let first = app.count + app.pending.count
        let commands = (0..<n).map { k in
            WorldCommand.addBalloon(shape: Self.shapes[(first + k) % Self.shapes.count], color: .ice, decor: .none, count: 1)
        }
        app.pending += try NC7BirthCommandNormalizer.normalize(commands, assets: app.catalog.assets,
            settings: app.world.settings, obstacles: obstacles(app.t), existing: app.frame.metadata.balloons,
            resolveDecor: { _ in .none }, preservingRawBirths: [.donut])
    }

    /// saveForTermination -> encodeCheckpointOnQueue for the App's own checkpoint.
    private func quitSave(_ app: Session) throws -> Data {
        var saved = R141OwnedSession(version: 3, resources: [:], settings: app.physics, steps: [],
            worldState: try app.world.captureOwnedCheckpoint(), pending: app.pending,
            frameDigest: try R141OwnedSession.frameDigest(app.frame), tick: app.frame.metadata.tick,
            simTime: app.frame.metadata.simTime, paused: false, ordinaryResources: [:])
        saved.startupBirths = app.births?.waitingRequests
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(saved)
    }

    /// restoreCheckpoint's version-3 path: a replacement World installs the saved state; pending
    /// commands other than pointer holds and the waiting startup births resume from the next step.
    private func restore(_ data: Data, _ catalog: Catalog) throws -> Session {
        let saved = try JSONDecoder().decode(R141OwnedSession.self, from: data)
        let world = appWorld(saved.settings, catalog)
        let frame = try world.restoreOwnedCheckpoint(try #require(saved.worldState),
            obstacles: obstacles(saved.simTime), assets: catalog.assets)
        let app = Session(catalog: catalog, physics: saved.settings, world: world,
            births: try saved.waitingStartupBirths(assets: catalog.assets, frame: frame, remapDecor: nil),
            frame: frame, t: saved.simTime)
        app.pending = saved.pending.filter {
            switch $0 {
            case .grabBegin, .grabMove, .grabEnd, .dragBegin, .dragMove, .dragEnd,
                 .surfaceForceBegin, .surfaceForceMove, .surfaceForceSet, .surfaceForceEnd,
                 .inflateHoldBegin, .inflateHoldSet, .inflateHoldEnd: return false
            default: return true
            }
        }
        #expect(try R141OwnedSession.frameDigest(frame) == saved.frameDigest, "restored state is the saved state")
        return app
    }

    /// Writes the quit save, then relaunches through R141OwnedCheckpointStartup.select.
    private func relaunch(_ data: Data, resetCountOnLaunch: Bool, _ catalog: Catalog) throws -> (app: Session, restored: Bool) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("balloonspace-test-data", isDirectory: true)
            .appendingPathComponent("quit-restore-count-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let primary = root.appendingPathComponent("owned-session.json")
        try data.write(to: primary, options: .atomic)
        var restored: Session?
        let startup = try R141OwnedCheckpointStartup.select(primary: primary, reset: resetCountOnLaunch,
            restore: { url in restored = try restore(try Data(contentsOf: url), catalog) },
            onRefused: { error, _, _ in Issue.record(error) })
        #expect(startup.url == primary)
        if startup.restored { return (try #require(restored), true) }
        #expect(restored == nil)
        return (try freshLaunch(catalog), false)
    }

    private func identities(_ app: Session) -> [String] {
        app.frame.metadata.balloons.map { "\($0.id):\($0.shape.rawValue):\($0.layer.rawValue)" }
    }

    /// The on-screen session (3 → 10 → 20, piled up, quit) and both relaunch settings.
    @Test func twentyBalloonsAddedOverIPCComeBackWhenTheCountIsNotResetOnLaunch() throws {
        let catalog = try Self.catalog()
        let app = try freshLaunch(catalog)
        try advance(app, frames: 30)
        #expect(app.count == 3, "the 3 default births")
        try ipcAdd(app, 7)
        try advance(app, frames: 60)
        #expect(app.count == 10)
        try ipcAdd(app, 10)
        try advance(app, frames: 150)
        try #require(app.count == 20, "all 20 born and falling")
        let save = try quitSave(app)

        // 「启动时重置气球数量」 off: the relaunch restores all 20 in place.
        let (kept, restored) = try relaunch(save, resetCountOnLaunch: false, catalog)
        #expect(restored)
        #expect(kept.count == 20, "all 20 restored, got \(kept.count)")
        #expect(identities(kept) == identities(app))
        #expect(kept.births == nil && kept.pending.isEmpty)
        try advance(kept, frames: 10)
        #expect(kept.count == 20)

        // On (the default; the on-screen run): nothing is restored. The relaunch starts with the
        // default count, born one per step: the first frames show 1, then 2, then 3 balloons.
        let (fresh, freshRestored) = try relaunch(save, resetCountOnLaunch: true, catalog)
        #expect(!freshRestored)
        #expect(fresh.frame.metadata.simTime == 0)
        try advance(fresh, frames: 30)
        #expect(fresh.count == 3, "a reset launch has the default 3, not the saved 20")
    }

    /// A quit (or the 60 s autosave) while IPC-added balloons are still queued: before the step
    /// consumed them (runtime `pending`) and right after (Core's own birth queue). Both come back.
    @Test func balloonsStillQueuedAtQuitAreBornAfterTheRestore() throws {
        let catalog = try Self.catalog()
        let app = try freshLaunch(catalog)
        try advance(app, frames: 30)
        try ipcAdd(app, 7)
        try advance(app, frames: 60)
        try #require(app.count == 10)
        try ipcAdd(app, 10)
        let queuedInApp = try quitSave(app)
        #expect(try JSONDecoder().decode(R141OwnedSession.self, from: queuedInApp).pending.count == 10)
        try advance(app)
        let afterOneStep = try quitSave(app)
        for (label, save) in [("pending", queuedInApp), ("one step later", afterOneStep)] {
            let (reopened, restored) = try relaunch(save, resetCountOnLaunch: false, catalog)
            #expect(restored, "\(label)")
            try advance(reopened, frames: 150)
            #expect(reopened.count == 20, "\(label): all 20 after the restore, got \(reopened.count)")
        }
    }
}
