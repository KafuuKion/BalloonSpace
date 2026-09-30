import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2
@testable import BalloonSpace

final class World2BackendCandidateTests: XCTestCase {
    /// Explicit local diagnostic for a user-supplied App Support archive. Never reads a personal archive in routine tests.
    func testExternalArchiveWorld2ReadbackWhenRequested() throws {
        guard let archiveDirectory = ProcessInfo.processInfo.environment["WORLD2_DIAGNOSTIC_ARCHIVE_DIR"] else { return }
        let archive = try XCTUnwrap(WorldPersistence(directory: URL(fileURLWithPath: archiveDirectory)).load())
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let assets = try BalloonShape.allCases.map { shape in
            try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent(
                "Resources/meshes/\(shape.rawValue).balloonmesh")))
        }
        let settings = PhysicsSettings()
        let tuning = World2BackendCandidate.experimentalConnectionTuning(arguments: [
            World2BackendCandidate.authorityLaunchArgument,
            World2BackendCandidate.experimentalConnectionsLaunchArgument
        ])
        let scene = try WorldPersistence.restoredWorld2Scene(from: archive, assets: assets,
                                                              settings: settings, obstacles: .empty,
                                                              connectionTuning: tuning)
        let snapshot = try scene.renderWorldSnapshot()
        XCTAssertEqual(snapshot.balloons.count, archive.balloons.count)
        print("WORLD2_ARCHIVE_READBACK_OK count=\(snapshot.balloons.count) shapes=\(snapshot.balloons.map { $0.shape.rawValue })")
    }

    func testIsolatedPreviewRoundAndBunnyPublishACompleteFrame() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let assets = try [BalloonShape.round, .bunny].map { shape in
            try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent(
                "Resources/meshes/\(shape.rawValue).balloonmesh")))
        }
        let arguments = [World2BackendCandidate.authorityLaunchArgument,
                         World2BackendCandidate.experimentalConnectionsLaunchArgument]
        let candidate = World2BackendCandidate(assets: assets, settings: PhysicsSettings(),
            connectionTuning: World2BackendCandidate.experimentalConnectionTuning(arguments: arguments))
        let commands: [WorldCommand] = [
            .addBalloon(shape: .round, color: .ice, decor: .none, count: 1),
            .addBalloon(shape: .bunny, color: .ice, decor: .none, count: 1)
        ]
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let started = ProcessInfo.processInfo.systemUptime
        let result = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4, commands: commands,
                                    obstacles: ObstacleSnapshot(displays: [display]), discontinuity: false)
        guard case let .frame(_, snapshot) = result else {
            return XCTFail("isolated product preview failed: \(candidate.fallbackReason ?? "no frame")")
        }
        XCTAssertEqual(snapshot.balloons.map(\.shape), [.round, .bunny])
        XCTAssertEqual(try candidate.archive().balloons.count, 2)
        print("WORLD2_ISOLATED_FIRST_FRAME_S=\(ProcessInfo.processInfo.systemUptime - started)")
        var continuationTimes: [Double] = []
        for _ in 0..<4 {
            let frameStart = ProcessInfo.processInfo.systemUptime
            let continued = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4, commands: [],
                                           obstacles: ObstacleSnapshot(displays: [display]), discontinuity: false)
            guard case let .frame(_, readback) = continued else {
                return XCTFail("isolated preview stopped: \(candidate.fallbackReason ?? "no frame")")
            }
            XCTAssertEqual(readback.balloons.count, 2)
            continuationTimes.append(ProcessInfo.processInfo.systemUptime - frameStart)
        }
        print("WORLD2_ISOLATED_CONTINUATION_S=\(continuationTimes)")
    }

    func testIsolatedPreviewBunnyRemainsInsideAppSizedDisplay() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let assets = try [BalloonShape.round, .bunny].map { shape in
            try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent(
                "Resources/meshes/\(shape.rawValue).balloonmesh")))
        }
        let candidate = World2BackendCandidate(assets: assets, settings: PhysicsSettings())
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3.3203, height: 2.1592))
        let obstacles = ObstacleSnapshot(displays: [display])
        let commands: [WorldCommand] = [
            .addBalloon(shape: .round, color: .ice, decor: .none, count: 1),
            .addBalloon(shape: .bunny, color: .ice, decor: .none, count: 1)
        ]
        for frame in 0..<240 {
            let result = candidate.step(realElapsed: 1.0 / 60.0, maxSubsteps: nil,
                                        commands: frame == 0 ? commands : [], obstacles: obstacles,
                                        discontinuity: false)
            guard case let .frame(_, snapshot) = result else {
                return XCTFail("app-sized display frame \(frame) failed: \(candidate.fallbackReason ?? "no frame")")
            }
            let ys = snapshot.balloons.map { Double($0.centroid.y) }
            if frame % 30 == 0 || ys.contains(where: { $0 < -0.5 }) {
                print("WORLD2_APP_SIZED_FRAME frame=\(frame) simTime=\(snapshot.simTime) centroidY=\(ys)")
            }
            XCTAssertTrue(ys.allSatisfy { $0 >= -0.5 && $0 <= 2.7 }, "frame \(frame): \(ys)")
            if ys.contains(where: { $0 < -0.5 || $0 > 2.7 }) { return }
        }
    }

    func testIsolatedPreviewCrowdedWindowDoesNotEjectBunny() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let assets = try [BalloonShape.round, .bunny].map { shape in
            try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent(
                "Resources/meshes/\(shape.rawValue).balloonmesh")))
        }
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3.3203, height: 2.1592))
        let pixelsPerMeter = 515.0099
        let window = WindowObstacle(id: 18748, frame: BoardRect(x: 162 / pixelsPerMeter,
            y: 136 / pixelsPerMeter, width: 1362 / pixelsPerMeter, height: 776 / pixelsPerMeter))
        let obstacles = ObstacleSnapshot(displays: [display], windows: [window])
        let scene = try World2FixedScene(bodies: [], settings: PhysicsSettings(), obstacles: obstacles, assets: assets)
        let commands: [WorldCommand] = [
            .addBalloon(shape: .round, color: .ice, decor: .none, count: 1),
            .addBalloon(shape: .bunny, color: .ice, decor: .none, count: 1)
        ]
        for frame in 0..<240 {
            _ = try scene.step(realElapsed: 1.0 / 60.0,
                               commands: frame == 0 ? commands : [], obstacles: obstacles)
            let snapshot = try scene.renderWorldSnapshot()
            let ys = snapshot.balloons.map { Double($0.centroid.y) }
            let bunnyMinY = Double(snapshot.balloons[1].vertices.map(\.y).min() ?? .nan)
            let bottomWallState = scene.boundaryPairs(for: 2)?.first { $0.0.normal.y == 1 }?.1
            XCTAssertGreaterThanOrEqual(bunnyMinY, -1e-6, "bunny crosses the hard display floor at frame \(frame)")
            XCTAssertEqual(bottomWallState, .admitted, "bunny must not be born inside a deferred floor")
            if frame % 30 == 0 || ys.contains(where: { $0 < -0.5 }) {
                let wallStates = scene.boundaryPairs(for: 2)?.map { "\($0.0.normal.x),\($0.0.normal.y):\($0.1)" } ?? []
                print("WORLD2_CROWDED_FRAME frame=\(frame) simTime=\(snapshot.simTime) centroidY=\(ys) bunnyMinY=\(bunnyMinY) walls=\(wallStates)")
            }
            XCTAssertTrue(ys.allSatisfy { $0 >= -0.5 && $0 <= 2.7 }, "frame \(frame): \(ys)")
            if ys.contains(where: { $0 < -0.5 || $0 > 2.7 }) { return }
        }
    }

    func testRoundBunnyProductFrameCostBreakdown() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let assets = try [BalloonShape.round, .bunny].map { shape in
            try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent(
                "Resources/meshes/\(shape.rawValue).balloonmesh")))
        }
        let scene = try World2FixedScene(bodies: [], settings: PhysicsSettings(), assets: assets)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let obstacles = ObstacleSnapshot(displays: [display])
        _ = try scene.step(realElapsed: 1.0 / 240.0,
                           commands: [.addBalloon(shape: .round, color: .ice, decor: .none, count: 1),
                                      .addBalloon(shape: .bunny, color: .ice, decor: .none, count: 1)],
                           obstacles: obstacles)
        for index in 0..<4 {
            let start = ProcessInfo.processInfo.systemUptime
            _ = try scene.step(realElapsed: 1.0 / 240.0, obstacles: obstacles)
            let solved = ProcessInfo.processInfo.systemUptime
            let snapshot = try scene.renderWorldSnapshot()
            let readback = ProcessInfo.processInfo.systemUptime
            let archive = try WorldPersistence.saved(from: scene)
            let archived = ProcessInfo.processInfo.systemUptime
            XCTAssertEqual(snapshot.balloons.count, 2)
            XCTAssertEqual(archive.balloons.count, 2)
            print("WORLD2_FRAME_COST index=\(index) solve=\(solved-start) snapshot=\(readback-solved) archive=\(archived-readback)")
        }
    }

    func testInteractiveLaunchAcceptsWorld2ExperimentsAndRejectsUnknownFlags() {
        let authority = World2BackendCandidate.authorityLaunchArgument
        let connection = World2BackendCandidate.experimentalConnectionsLaunchArgument
        let seed = World2BackendCandidate.experimentalSeedDeferralLaunchArgument
        let isolated = World2BackendCandidate.isolatedPreviewLaunchArgument
        XCTAssertNil(AppDelegate.unknownInteractiveArgument(in: ["BalloonSpace", authority, connection, seed]))
        XCTAssertNil(AppDelegate.unknownInteractiveArgument(in: ["BalloonSpace", authority, isolated]))
        XCTAssertTrue(World2BackendCandidate.isolatedPreviewEnabled(arguments: [authority, isolated]))
        XCTAssertFalse(World2BackendCandidate.isolatedPreviewEnabled(arguments: [isolated]))
        var userSettings = PhysicsSettings()
        userSettings.inflatePlacement = .cursor
        userSettings.deflatePlacement = .cursor
        let previewSettings = World2BackendCandidate.isolatedPreviewSettings(userSettings,
                                                                            arguments: [authority, isolated])
        XCTAssertEqual(previewSettings.inflatePlacement, .nozzle)
        XCTAssertEqual(previewSettings.deflatePlacement, .nozzleRemove)
        XCTAssertEqual(userSettings.inflatePlacement, .cursor)
        XCTAssertEqual(userSettings.deflatePlacement, .cursor)
        XCTAssertEqual(World2BackendCandidate.isolatedPreviewSettings(userSettings,
                                                                       arguments: [authority]).inflatePlacement, .cursor)
        XCTAssertNil(AppDelegate.unknownInteractiveArgument(in: ["BalloonSpace", World2BackendCandidate.launchArgument]))
        XCTAssertNil(AppDelegate.unknownInteractiveArgument(in: ["BalloonSpace", "--debug-menu"]))
        XCTAssertEqual(AppDelegate.unknownInteractiveArgument(in: ["BalloonSpace", authority, "--world2-typo"]),
                       "--world2-typo")
    }

    func testExperimentalSeedDeferralRequiresAuthority() {
        let authority = World2BackendCandidate.authorityLaunchArgument
        let experimental = World2BackendCandidate.experimentalSeedDeferralLaunchArgument
        XCTAssertFalse(World2BackendCandidate.experimentalSeedDeferralEnabled(arguments: []))
        XCTAssertFalse(World2BackendCandidate.experimentalSeedDeferralEnabled(arguments: [experimental]))
        XCTAssertFalse(World2BackendCandidate.experimentalSeedDeferralEnabled(arguments: [authority]))
        XCTAssertTrue(World2BackendCandidate.experimentalSeedDeferralEnabled(arguments: [authority, experimental]))
    }

    private func roundAsset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }

    func testCandidateRestoresMixedGasAfterFirstWindowTableWithoutDuplicatingStartupBalloon() throws {
        let round = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.singlePuffSmoothingDuration = 0
        settings.singleInflateVolume = 0.0001
        let original = try World2FixedScene(bodies: [.init(id: 1, asset: round)], settings: settings)
        _ = try original.step(realElapsed: 1.0 / 240.0,
                              commands: [.setNextGas(species: .helium), .inflate(id: 1, mode: .once, cursor: nil)])
        let archive = try WorldPersistence.saved(from: original)
        let candidate = World2BackendCandidate(assets: [round], settings: settings, initialArchive: archive)
        XCTAssertTrue(candidate.isWaitingForInitialArchive)
        if case .inactive = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4,
                                           commands: [.registerMesh(round)], obstacles: .empty,
                                           discontinuity: false) {} else {
            XCTFail("candidate must wait for startup restoration commands and the current window table")
        }
        let restore = WorldPersistence.restoreCommands(from: archive, available: [.round], colors: [.ice], limit: 1)
        XCTAssertEqual(restore.count, 1)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let window = WindowObstacle(id: 53, frame: BoardRect(x: 0.6, y: 0.6, width: 0.1, height: 0.1))
        let obstacles = ObstacleSnapshot(displays: [display], windows: [window])
        let resumed = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4,
                                     commands: restore, obstacles: obstacles, discontinuity: false)
        guard case let .frame(frame, snapshot) = resumed else { return XCTFail("candidate did not restore mixed gas") }
        XCTAssertFalse(candidate.isWaitingForInitialArchive)
        XCTAssertEqual(frame.bodies.map(\.id), [1])
        XCTAssertEqual(frame.windows.map(\.id), [53])
        XCTAssertEqual(snapshot.balloons.map(\.id), [1])
        XCTAssertEqual(try candidate.archive().balloons[0].gasComposition?.map(\.speciesID), ["air", "helium"])
        let continued = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4, commands: [],
                                       obstacles: obstacles, discontinuity: false)
        guard case let .frame(next, _) = continued else { return XCTFail("restored candidate did not continue") }
        XCTAssertEqual(next.bodies.map(\.id), [1])

        let experimental = World2BackendCandidate(assets: [round], settings: settings,
                                                  automaticSeedDeferralEnabled: true, initialArchive: archive)
        let experimentalResume = experimental.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4,
                                                   commands: restore, obstacles: obstacles, discontinuity: false)
        guard case let .frame(experimentalFrame, experimentalSnapshot) = experimentalResume else {
            return XCTFail("explicit N4 experiment did not restore the complete 2.x archive")
        }
        XCTAssertEqual(experimentalFrame.bodies.map(\.id), [1])
        XCTAssertEqual(experimentalSnapshot.balloons.map(\.id), [1])
    }

    func testExperimentalConnectionArgumentRestoresConnectedStartupArchiveAndCandidateCommands() throws {
        let authority = World2BackendCandidate.authorityLaunchArgument
        let experimental = World2BackendCandidate.experimentalConnectionsLaunchArgument
        XCTAssertNil(World2BackendCandidate.experimentalConnectionTuning(arguments: [experimental]))
        XCTAssertNil(World2BackendCandidate.experimentalConnectionTuning(arguments: [authority]))
        let tuning = try XCTUnwrap(World2BackendCandidate.experimentalConnectionTuning(arguments: [authority, experimental]))
        XCTAssertEqual(tuning.stiffness, 1)
        XCTAssertEqual(tuning.dampingRatio, 0.9)
        XCTAssertEqual(tuning.activationLength, 0.001)
        XCTAssertEqual(tuning.bindDuration, 1)
        XCTAssertEqual(tuning.pinDampingRatio, 0.9)

        let round = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let original = try World2FixedScene(bodies: [
            .init(id: 1, asset: round, offset: Vector2(x: -0.25, y: 0)),
            .init(id: 2, asset: round, offset: Vector2(x: 0.25, y: 0))
        ],
                                            settings: settings, assets: [round],
                                            connectionTuning: tuning)
        _ = try original.step(realElapsed: 0, commands: [.connect(idA: 1, idB: 2)])
        let archive = try WorldPersistence.saved(from: original)
        XCTAssertEqual(archive.connections.count, 1)

        let candidate = World2BackendCandidate(assets: [round], settings: settings,
                                               connectionTuning: tuning, initialArchive: archive)
        if case .inactive = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4,
                                           commands: [.registerMesh(round)], obstacles: .empty,
                                           discontinuity: false) {} else {
            XCTFail("candidate must wait for startup restoration commands")
        }
        let restore = WorldPersistence.restoreCommands(from: archive, available: [.round], colors: [.ice], limit: 2)
        XCTAssertEqual(restore.count, 2)
        let resumed = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4,
                                     commands: restore, obstacles: .empty, discontinuity: false)
        guard case let .frame(frame, snapshot) = resumed else {
            return XCTFail("explicit G experiment must restore the connected 2.x archive: \(candidate.fallbackReason ?? "no fallback reason")")
        }
        XCTAssertEqual(frame.bodies.map(\.id), [1, 2])
        XCTAssertEqual(snapshot.connections.count, 1)
        XCTAssertEqual(snapshot.connections[0].kind, .rubberBandBalloon)
        XCTAssertEqual(try candidate.archive().connections.count, 1)

        let disconnected = candidate.step(realElapsed: 0, maxSubsteps: 4,
                                          commands: [.disconnect(ids: [1, 2], kinds: .all)],
                                          obstacles: .empty, discontinuity: false)
        guard case let .frame(_, disconnectedSnapshot) = disconnected else {
            return XCTFail("candidate must accept the existing disconnect command")
        }
        XCTAssertTrue(disconnectedSnapshot.connections.isEmpty)
    }

    func testCandidateDefersEarlyGasSelectionAndRecoversFromDuplicateStartupRestore() throws {
        let round = try roundAsset()
        let settings = PhysicsSettings()
        let original = try World2FixedScene(bodies: [.init(id: 1, asset: round)], settings: settings)
        let archive = try WorldPersistence.saved(from: original)
        let restore = WorldPersistence.restoreCommands(from: archive, available: [.round], colors: [.ice], limit: 1)

        let earlyEdit = World2BackendCandidate(assets: [round], settings: settings, initialArchive: archive)
        guard case .inactive = earlyEdit.step(realElapsed: 0, maxSubsteps: 4,
                                              commands: [.setNextGas(species: .helium)],
                                              obstacles: .empty, discontinuity: false) else {
            return XCTFail("early global gas selection must wait with the archive")
        }
        guard case let .frame(_, earlySnapshot) = earlyEdit.step(realElapsed: 0, maxSubsteps: 4,
                                                                 commands: restore, obstacles: .empty,
                                                                 discontinuity: false) else {
            return XCTFail("complete restoration must replay the deferred gas selection")
        }
        let restoredArchive = try earlyEdit.archive()
        XCTAssertEqual(earlySnapshot.balloons.count, archive.balloons.count)
        XCTAssertEqual(restoredArchive.nextGasSpeciesID, "helium")
        XCTAssertEqual(restoredArchive.balloons.map(\.species), archive.balloons.map(\.species))
        XCTAssertEqual(restoredArchive.balloons.map(\.gasComposition), archive.balloons.map(\.gasComposition))

        let duplicate = World2BackendCandidate(assets: [round], settings: settings, initialArchive: archive)
        if case let .fellBack(reason) = duplicate.step(realElapsed: 0, maxSubsteps: 4,
                                                      commands: restore + restore,
                                                      obstacles: .empty, discontinuity: false) {
            XCTAssertTrue(reason.contains("differ from the 2.x archive"))
        } else {
            XCTFail("the startup restore command list must match the archived balloon count")
        }
        XCTAssertTrue(duplicate.isWaitingForInitialArchive)
        guard case let .frame(_, correctedSnapshot) = duplicate.step(realElapsed: 0, maxSubsteps: 4,
                                                                     commands: restore, obstacles: .empty,
                                                                     discontinuity: false) else {
            return XCTFail("a corrected restore must recover after the rejected duplicate batch")
        }
        XCTAssertEqual(correctedSnapshot.balloons.count, archive.balloons.count)
        XCTAssertEqual(try duplicate.archive().balloons.map(\.species), archive.balloons.map(\.species))
        XCTAssertEqual(try duplicate.archive().balloons.map(\.gasComposition), archive.balloons.map(\.gasComposition))
        XCTAssertNil(duplicate.fallbackReason)
    }

    func testCandidateConsumesFrameCommandsAndAdmitsSafeDisplay() throws {
        let round = try roundAsset()
        let candidate = World2BackendCandidate(assets: [round], settings: PhysicsSettings())
        let born = candidate.step(realElapsed: 0, maxSubsteps: 4,
                                  commands: [.registerMesh(round), .addBalloon(shape: .round, color: .ice, count: 1)],
                                  obstacles: .empty, discontinuity: false)
        guard case let .frame(first, firstSnapshot) = born else { return XCTFail("candidate did not accept N1 birth") }
        XCTAssertEqual(firstSnapshot.balloons.map(\.id), first.bodies.map(\.id))
        XCTAssertEqual(first.bodies.map(\.id), [1])
        let window = WindowObstacle(id: 73, frame: BoardRect(x: 2, y: 2, width: 0.2, height: 0.2))
        let changed = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4,
                                     commands: [.setSizeMultiplier(id: 1, value: 2), .selectionChanged(ids: [1])],
                                     obstacles: ObstacleSnapshot(windows: [window]), discontinuity: true)
        guard case let .frame(second, _) = changed else { return XCTFail("candidate did not accept Q73/N2 frame") }
        XCTAssertEqual(second.bodies[0].sizeMultiplier, 2)
        XCTAssertTrue(second.bodies[0].isSelected)
        XCTAssertTrue(second.bodies[0].areaResidual.isFinite)
        XCTAssertEqual(second.windows.map(\.id), [73])
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let displayed = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4, commands: [],
                                       obstacles: ObstacleSnapshot(displays: [display]), discontinuity: false)
        guard case let .frame(third, _) = displayed else { return XCTFail("safe display must advance the candidate") }
        XCTAssertEqual(third.bodies.map(\.id), [1])
        XCTAssertEqual(third.worldTime, second.worldTime + 1.0 / 240.0, accuracy: 1e-12)
    }

    func testCandidateStopsOnlyWhenCrowdedBirthNeedsRecovery() throws {
        let round = try roundAsset()
        let candidate = World2BackendCandidate(assets: [round], settings: PhysicsSettings())
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let window = WindowObstacle(id: 9, frame: display.frame)
        let blocked = candidate.step(realElapsed: 0, maxSubsteps: nil,
                                     commands: [.addBalloon(shape: .round, color: .ice, count: 1)],
                                     obstacles: ObstacleSnapshot(displays: [display], windows: [window]), discontinuity: false)
        guard case let .fellBack(reason) = blocked else { return XCTFail("crowded birth needs the missing recovery path") }
        XCTAssertTrue(reason.contains("self-intersection"))
        if case .inactive = candidate.step(realElapsed: 0, maxSubsteps: nil, commands: [],
                                           obstacles: .empty, discontinuity: false) {} else {
            XCTFail("candidate must stay inactive after fallback")
        }
    }

    func testCandidateRejectsUnsupportedConnectionWithoutSkippingIt() throws {
        let candidate = World2BackendCandidate(assets: [try roundAsset()], settings: PhysicsSettings())
        let result = candidate.step(realElapsed: 0, maxSubsteps: nil,
                                    commands: [.connect(idA: 1, idB: 2)],
                                    obstacles: .empty, discontinuity: false)
        guard case .fellBack = result else { return XCTFail("connection must stop candidate") }
        XCTAssertNotNil(candidate.fallbackReason)
    }

    func testCandidateBirthGrabDisplayAndTruthfulArchive() throws {
        let round = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let candidate = World2BackendCandidate(assets: [round], settings: settings)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let obstacles = ObstacleSnapshot(displays: [display])
        let birth = candidate.step(realElapsed: 0, maxSubsteps: 4,
                                   commands: [.addBalloon(shape: .round, color: .ice, count: 1)],
                                   obstacles: obstacles, discontinuity: false)
        guard case let .frame(born, _) = birth, let point = born.bodies.first?.boundaryPositions.first else {
            return XCTFail("candidate must accept a safe display birth")
        }
        let grabbed = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4,
                                     commands: [.grabBegin(id: 1, worldPoint: point),
                                                .grabMove(worldPoint: Vector2(x: point.x + 0.002, y: point.y))],
                                     obstacles: obstacles, discontinuity: false)
        guard case let .frame(held, _) = grabbed else { return XCTFail("candidate must accept normal-layer grab") }
        XCTAssertTrue(held.bodies[0].isGrabbed)
        XCTAssertEqual(held.bodies[0].id, 1)
        let release = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [.grabEnd],
                                     obstacles: obstacles, discontinuity: false)
        guard case let .frame(free, _) = release else { return XCTFail("candidate must release the grab") }
        XCTAssertFalse(free.bodies[0].isGrabbed)
        let saved = try candidate.archive()
        XCTAssertEqual(saved.version, 2)
        let decoded = try JSONDecoder().decode(WorldPersistence.SavedWorld.self, from: JSONEncoder().encode(saved))
        let restored = try WorldPersistence.restoredWorld2Scene(from: decoded, assets: [round],
                                                                settings: settings, obstacles: obstacles)
        XCTAssertEqual(restored.snapshot().bodies[0].id, 1)
        XCTAssertEqual(restored.snapshot().bodies[0].totalMoles, free.bodies[0].totalMoles, accuracy: 1e-10)
        XCTAssertEqual(restored.snapshot().bodies[0].gasComposition.map(\.speciesID), ["air"])
        let continued = try restored.step(realElapsed: 1.0 / 240.0, obstacles: obstacles)
        XCTAssertEqual(continued.bodies[0].id, 1)
        XCTAssertGreaterThan(continued.worldTime, 0)
    }

    func testCandidateSnapshotReportsBalloonIDsMixedGasRetreatAndConnection() throws {
        let round = try roundAsset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.allowOverInflation = true
        settings.singlePuffSmoothingDuration = 0
        settings.singleInflateVolume = 0.0001
        settings.overInflationRecoverySlider = 0
        let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9,
                                                        activationLength: 0.001, bindDuration: 1)
        let candidate = World2BackendCandidate(assets: [round], settings: settings, connectionTuning: tuning)
        let born = candidate.step(realElapsed: 0, maxSubsteps: 4,
                                  commands: [.addBalloon(shape: .round, color: .ice, count: 2)],
                                  obstacles: .empty, discontinuity: false)
        guard case let .frame(birth, birthSnapshot) = born else { return XCTFail("candidate did not birth two balloons") }
        XCTAssertEqual(birth.bodies.map(\.id), [1, 2])
        XCTAssertEqual(birthSnapshot.balloons.map(\.id), [1, 2])
        XCTAssertEqual(birthSnapshot.retreatDiagnostics.map(\.id), [1, 2])
        XCTAssertEqual(birthSnapshot.retreatDiagnostics.map(\.reason), ["无", "无"])
        XCTAssertTrue(birthSnapshot.connections.isEmpty)
        XCTAssertEqual(birthSnapshot.gasSpeciesInUse, [.air])

        let linked = candidate.step(realElapsed: 0, maxSubsteps: 4,
                                    commands: [.connect(idA: 1, idB: 2)],
                                    obstacles: .empty, discontinuity: false)
        guard case let .frame(_, linkSnapshot) = linked else { return XCTFail("candidate did not accept the rubber band") }
        XCTAssertEqual(linkSnapshot.connections.count, 1)
        XCTAssertEqual(linkSnapshot.connections[0].kind, .rubberBandBalloon)
        XCTAssertEqual(linkSnapshot.connections[0].balloonA, 1)
        XCTAssertEqual(linkSnapshot.connections[0].balloonB, 2)
        XCTAssertTrue(linkSnapshot.connections[0].isActive)
        XCTAssertEqual(linkSnapshot.connections[0].points.count, 8)

        let moved = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4,
                                   commands: [.setLayer(ids: [1], layer: .front, sticky: false)],
                                   obstacles: .empty, discontinuity: false)
        guard case let .frame(retreatFrame, retreatSnapshot) = moved else {
            return XCTFail("candidate did not accept a single layer move")
        }
        XCTAssertEqual(retreatFrame.bodies[0].layer, .front)
        let diagnostic = try XCTUnwrap(retreatSnapshot.retreatDiagnostics.first { $0.id == 1 })
        XCTAssertTrue(diagnostic.isRetreated)
        XCTAssertEqual(diagnostic.reason, "仅单次移动")
        XCTAssertEqual(diagnostic.layer, .front)
        XCTAssertFalse(diagnostic.layerIsExplicit)
        XCTAssertEqual(diagnostic.enteredTick, retreatFrame.tick - 1)
        XCTAssertEqual(retreatSnapshot.balloons.map(\.id), [1, 2])

        let gassed = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4,
                                    commands: [.setNextGas(species: .helium),
                                               .inflate(id: 2, mode: .once, cursor: nil)],
                                    obstacles: .empty, discontinuity: false)
        guard case let .frame(gasFrame, gasSnapshot) = gassed else { return XCTFail("candidate did not accept mixed gas") }
        XCTAssertEqual(Set(gasFrame.bodies[1].gasComposition.map(\.speciesID)), ["air", "helium"])
        XCTAssertTrue(gasFrame.bodies[1].gasComposition.allSatisfy { $0.moles > 0 })
        XCTAssertEqual(gasSnapshot.gasSpeciesInUse, [.air, .helium])
        XCTAssertEqual(gasSnapshot.balloons.map(\.id), [1, 2])
        XCTAssertEqual(gasSnapshot.balloons[1].totalMoles, gasFrame.bodies[1].totalMoles, accuracy: 1e-10)
        XCTAssertEqual(gasSnapshot.balloons[1].dominantSpecies.rawValue, gasFrame.bodies[1].gasSpeciesID)
    }

    func testCandidateStopsAtomicallyWhenSnapshotReadbackFails() throws {
        let speciesID = "candidate-snapshot-xenon"
        let definition = GasDefinition(id: speciesID, name: speciesID, molarMass: 0.131293)
        defer { GasSpecies.registerCustomGases([]) }
        XCTAssertEqual(GasSpecies.registerCustomGases([definition]).map(\.id), [speciesID])
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.customGases = [definition]
        let species = try XCTUnwrap(GasSpecies(rawValue: speciesID))
        let candidate = World2BackendCandidate(assets: [try roundAsset()], settings: settings)
        let born = candidate.step(realElapsed: 0, maxSubsteps: 4,
                                  commands: [.addBalloon(shape: .round, color: .ice, count: 1)],
                                  obstacles: .empty, discontinuity: false)
        guard case .frame = born else { return XCTFail("candidate did not birth before the gas replacement") }
        let replaced = candidate.step(realElapsed: 0, maxSubsteps: 4,
                                      commands: [.setGas(id: 1, species: species)],
                                      obstacles: .empty, discontinuity: false)
        guard case let .frame(_, ready) = replaced else { return XCTFail("registered gas must still snapshot") }
        XCTAssertEqual(ready.gasSpeciesInUse, [species])
        XCTAssertEqual(ready.balloons.map(\.id), [1])
        GasSpecies.registerCustomGases([])
        let failed = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [],
                                    obstacles: .empty, discontinuity: false)
        guard case let .fellBack(reason) = failed else { return XCTFail("unregistered gas must not return a frame") }
        XCTAssertTrue(reason.contains("snapshot rejected"))
        XCTAssertFalse(reason.contains("frame rejected"))
        if case .frame = failed { XCTFail("snapshot failure must not return a frame") }
        if case .inactive = candidate.step(realElapsed: 0, maxSubsteps: 4, commands: [],
                                           obstacles: .empty, discontinuity: false) {} else {
            XCTFail("candidate must stay inactive after snapshot fallback")
        }
    }
}
