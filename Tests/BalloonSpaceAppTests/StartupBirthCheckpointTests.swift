import Testing
import Foundation
import BalloonCore
@testable import BalloonSpace

/// Startup default births waiting for a free spot (R141OwnedAppRuntime.deferredStartupBirths)
/// across a checkpoint round trip, as energy release/resume and a reopen without
/// 「启动时重置气球数量」 perform it. No App, IPC socket or ~/Library data is used.
@Suite struct StartupBirthCheckpointTests {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
    let display = BoardRect(x: 0, y: 0, width: 3.32, height: 2.16)
    let dt = 1.0 / 60

    private func open(_ t: Double) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: t, displays: [DisplayRegion(id: 1, frame: display)], windows: [])
    }
    /// A full-screen window that blocks every balloon layer: no legal birth spot.
    private func blocked(_ t: Double) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: t, displays: [DisplayRegion(id: 1, frame: display)],
            windows: [WindowObstacle(id: 7, frame: display, blocksAllBalloonLayers: true)])
    }

    /// The daily selection and World construction R141OwnedAppRuntime.makeRuntimeWorld uses.
    private func appWorld(_ settings: PhysicsSettings, _ selection: NC7OrdinaryWorldConstruction.Selection) -> PhysicsWorld {
        let world = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: 917),
            birthMaterialPolicies: selection.policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        world.transactionalFrames = true
        world.numericalContactMetersPerPixel = 1 / (1512.0 / display.width * 2)
        return world
    }

    private struct Launch {
        let selection: NC7OrdinaryWorldConstruction.Selection
        let physics: PhysicsSettings
        let world: PhysicsWorld
        var births: NC7DefaultStartupBirths?
        var frame: OwnedWorldFrame
        var t: Double
    }

    /// initializeAfterTrackerSnapshot's fresh path, then a few advance() frames,
    /// all while a full-screen window leaves no free spot.
    private func launchWaitingForSpace(count: Int = 3) throws -> Launch {
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: Self.resources)
        var preferences = NC7StableValidation.defaults()
        preferences.defaultBalloonCount = count
        let physics = NC7AppliedSettings(settings: preferences).physics
        let world = appWorld(physics, selection)
        let assets = selection.familyAssets
        let empty = try world.stepOwned(realElapsed: 0, obstacles: blocked(0),
            commands: assets.map { WorldCommand.registerMesh($0) })
        var births = NC7DefaultStartupBirths(NC7BirthCommandNormalizer.defaultBirths(settings: preferences,
            shapes: [.round], colors: [.ice], resolveDecor: { _ in .none }))
        let frame = try births.attempt(world: world, assets: assets, obstacles: blocked(0), accepted: empty)
        world.setMaterialTailRowCandidateEnabled(true)
        var launch = Launch(selection: selection, physics: physics, world: world,
                            births: births.hasPendingRequests ? births : nil, frame: frame, t: 0)
        for _ in 0..<5 { try advance(&launch, blocked(launch.t)) }
        return launch
    }

    /// advance(): one product step, then the waiting startup births try again.
    private func advance(_ launch: inout Launch, _ obstacles: ObstacleSnapshot) throws {
        var frame = try launch.world.stepOwned(realElapsed: dt, obstacles: obstacles, commands: [], substepsPerFrame: 4)
        if var births = launch.births {
            frame = try births.attempt(world: launch.world, assets: launch.selection.familyAssets,
                                       obstacles: obstacles, accepted: frame)
            launch.births = births.hasPendingRequests ? births : nil
        }
        launch.frame = frame
        launch.t += dt
    }

    /// encodeCheckpointOnQueue's version-3 session for the App's own checkpoint.
    private func session(_ launch: Launch, worldFile: Bool = false) throws -> R141OwnedSession {
        var saved = R141OwnedSession(version: 3, resources: [:], settings: launch.physics, steps: [],
            worldState: try launch.world.captureOwnedCheckpoint(), pending: [],
            frameDigest: try R141OwnedSession.frameDigest(launch.frame), tick: launch.frame.metadata.tick,
            simTime: launch.frame.metadata.simTime, paused: false, ordinaryResources: [:])
        if !worldFile { saved.startupBirths = launch.births?.waitingRequests }
        return saved
    }
    private func encoded(_ saved: R141OwnedSession) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(saved)
    }
    private func checkpoint(_ launch: Launch) throws -> Data { try encoded(try session(launch)) }

    /// restoreCheckpoint's version-3 path for the App's own checkpoint: a
    /// replacement World installs the saved state, then the waiting births resume.
    private func restore(_ data: Data, into source: Launch) throws -> Launch {
        let saved = try JSONDecoder().decode(R141OwnedSession.self, from: data)
        let replacement = appWorld(saved.settings, source.selection)
        let frame = try replacement.restoreOwnedCheckpoint(try #require(saved.worldState),
            obstacles: blocked(saved.simTime), assets: source.selection.familyAssets)
        let births = try saved.waitingStartupBirths(assets: source.selection.familyAssets, frame: frame, remapDecor: nil)
        return Launch(selection: source.selection, physics: saved.settings, world: replacement,
                      births: births, frame: frame, t: saved.simTime)
    }

    /// The policy default: a task directory under the system temporary directory.
    private func temporaryRoot() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("balloonspace-test-data", isDirectory: true)
            .appendingPathComponent("startup-birth-checkpoint-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func waitingStartupBirthsAreBornOnceSpaceOpensInTheSameSession() throws {
        var launch = try launchWaitingForSpace()
        #expect(launch.frame.metadata.balloons.isEmpty, "a full-screen window leaves no free spot")
        #expect(launch.births != nil, "the startup births wait for space")
        for _ in 0..<12 { try advance(&launch, open(launch.t)) }
        #expect(launch.frame.metadata.balloons.count == 3)
        #expect(launch.births == nil)
    }

    @Test func waitingStartupBirthsSurviveReleaseAndResume() throws {
        let launch = try launchWaitingForSpace()
        try #require(launch.births != nil && launch.frame.metadata.balloons.isEmpty)
        var resumed = try restore(try checkpoint(launch), into: launch)
        #expect(!resumed.world.hasPendingBirths)
        for _ in 0..<12 { try advance(&resumed, open(resumed.t)) }
        #expect(resumed.frame.metadata.balloons.count == 3,
                "startup births still waiting at release must be born after resume once space opens")
        #expect(resumed.births == nil)
    }

    @Test func waitingStartupBirthsSurviveAReopenWithoutCountReset() throws {
        let launch = try launchWaitingForSpace()
        try #require(launch.births != nil && launch.frame.metadata.balloons.isEmpty)
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let primary = root.appendingPathComponent("owned-session.json")
        try checkpoint(launch).write(to: primary, options: .atomic)   // saveForTermination at quit
        // 「启动时重置气球数量」 on: nothing is restored; the launch requests the default births anew.
        var restoredAny = false
        let fresh = try R141OwnedCheckpointStartup.select(primary: primary, reset: true,
            restore: { _ in restoredAny = true }, onRefused: { _, _, _ in })
        #expect(!fresh.restored && !restoredAny)
        // Off: the reopened App restores its checkpoint, births still waiting included.
        var reopened: Launch?
        let startup = try R141OwnedCheckpointStartup.select(primary: primary, reset: false,
            restore: { url in reopened = try restore(try Data(contentsOf: url), into: launch) },
            onRefused: { error, _, _ in Issue.record(error) })
        #expect(startup.restored && startup.url == primary)
        var app = try #require(reopened)
        #expect(app.frame.metadata.balloons.isEmpty)
        #expect(app.births?.waitingRequests == launch.births?.waitingRequests)
        for _ in 0..<5 { try advance(&app, blocked(app.t)) }
        #expect(app.frame.metadata.balloons.isEmpty, "still no free spot after the reopen")
        for _ in 0..<12 { try advance(&app, open(app.t)) }
        #expect(app.frame.metadata.balloons.count == 3)
        #expect(app.births == nil)
    }

    @Test func checkpointsWithoutTheFieldRestoreExactlyAsBefore() throws {
        let launch = try launchWaitingForSpace()
        try #require(launch.births != nil)
        let current = try checkpoint(launch)
        // A World copy, and any save with nothing waiting, encodes as before:
        // the field is absent, the remaining keys and bytes are unchanged.
        let old = try encoded(try session(launch, worldFile: true))
        let currentKeys = Set(try #require(JSONSerialization.jsonObject(with: current) as? [String: Any]).keys)
        let oldKeys = Set(try #require(JSONSerialization.jsonObject(with: old) as? [String: Any]).keys)
        #expect(currentKeys == oldKeys.union(["startupBirths"]))
        var waitingNone = launch
        waitingNone.births = nil
        // Two captures of the same World need not be byte-identical: the world state encodes dictionaries with
        // non-String keys (contact normals, window first-seen ticks, ...) as arrays in iteration order, and Swift
        // seeds each dictionary by its storage, so a fresh capture may order them differently (this assertion
        // failed about half the runs on 2026-12-06). Compare the outer document without the world bytes, and the
        // world by the frame it restores.
        func outer(_ data: Data) throws -> NSDictionary {
            var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            object["worldState"] = nil
            return object as NSDictionary
        }
        let none = try checkpoint(waitingNone)
        #expect(try outer(none) == outer(old))
        #expect(try R141OwnedSession.frameDigest(restore(none, into: launch).frame)
                == R141OwnedSession.frameDigest(restore(old, into: launch).frame))
        // A checkpoint written before the field existed (even while births waited)
        // restores the same World and resumes no startup births, as before.
        var restored = try restore(old, into: launch)
        #expect(try JSONDecoder().decode(R141OwnedSession.self, from: old).startupBirths == nil)
        #expect(restored.births == nil)
        #expect(try R141OwnedSession.frameDigest(restored.frame)
                == R141OwnedSession.frameDigest(try restore(current, into: launch).frame))
        for _ in 0..<12 { try advance(&restored, open(restored.t)) }
        #expect(restored.frame.metadata.balloons.isEmpty)
    }

    @Test func restoredWaitingBirthsAreOnlySingleDefaultBirthsOfBuildableShapes() throws {
        let assets = try NC7OrdinaryWorldConstruction.prepareDaily(resources: Self.resources).familyAssets
        let round = WorldCommand.addBalloon(shape: .round, color: .ice, decor: .none, count: 1)
        let donut = WorldCommand.addBalloon(shape: .donut, color: .ice, decor: .none, count: 1)
        let removed = try #require(BalloonShape(rawValue: "custom:" + UUID().uuidString))
        let restored = NC7DefaultStartupBirths(restoring: [
            .removeBalloon(id: 1), .pause, .addBalloon(shape: .round, color: .ice, decor: .none, count: 4),
            round, .addBalloon(shape: removed, color: .ice, decor: .none, count: 1), donut], assets: assets)
        #expect(restored?.waitingRequests == [round, donut])
        #expect(NC7DefaultStartupBirths(restoring: [.pause, .removeBalloon(id: 2)], assets: assets) == nil)
        #expect(NC7DefaultStartupBirths(restoring: [], assets: assets) == nil)
    }
}
