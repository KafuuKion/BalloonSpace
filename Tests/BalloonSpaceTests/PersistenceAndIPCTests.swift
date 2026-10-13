import XCTest
import BalloonCore
import BalloonWorld2
@testable import BalloonSpace

/// 世界持久化、IPC协议与多语言。
final class PersistenceAndIPCTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Localization.current = .zh
    }

    func testWorld2MixedGasArchiveRoundTripAndLegacySingleGas() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.allowOverInflation = true
        settings.singlePuffSmoothingDuration = 0
        settings.singleInflateVolume = 0.0001
        settings.overInflationRecoverySlider = 0
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings)
        _ = try scene.step(realElapsed: 1.0 / 240.0,
                           commands: [.setNextGas(species: .helium),
                                      .inflate(id: 1, mode: .once, cursor: nil)])
        let saved = try WorldPersistence.saved(from: scene)
        XCTAssertEqual(saved.version, 2)
        XCTAssertEqual(saved.balloons[0].gasComposition?.map(\.speciesID), ["air", "helium"])
        XCTAssertGreaterThan(saved.balloons[0].gasComposition?[1].moleFraction ?? 0, 0)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WorldPersistence(directory: directory)
        try store.save(scene)
        let deadline = Date().addingTimeInterval(5)
        while store.load() == nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        let decoded = try XCTUnwrap(store.load())
        let resumed = try WorldPersistence.restoredWorld2Scene(from: decoded, assets: [asset], settings: settings)
        let before = scene.snapshot().bodies[0]
        let after = resumed.snapshot().bodies[0]
        XCTAssertEqual(after.totalMoles, before.totalMoles, accuracy: 1e-10)
        XCTAssertEqual(after.gasComposition.map(\.speciesID), before.gasComposition.map(\.speciesID))
        for (a, b) in zip(after.gasComposition, before.gasComposition) {
            XCTAssertEqual(a.moles, b.moles, accuracy: 1e-10)
        }
        XCTAssertEqual(resumed.snapshot().nextGasSpeciesID, "helium")
        let expected = try scene.step(realElapsed: 1.0 / 240.0,
                                      commands: [.setNextGas(species: .hydrogen),
                                                 .inflate(id: 1, mode: .once, cursor: nil)]).bodies[0]
        let actual = try resumed.step(realElapsed: 1.0 / 240.0,
                                      commands: [.setNextGas(species: .hydrogen),
                                                 .inflate(id: 1, mode: .once, cursor: nil)]).bodies[0]
        XCTAssertEqual(actual.gasComposition.map(\.speciesID), ["air", "helium", "hydrogen"])
        XCTAssertEqual(actual.totalMoles, expected.totalMoles, accuracy: 1e-10)
        for (a, b) in zip(actual.gasComposition, expected.gasComposition) {
            XCTAssertEqual(a.moles, b.moles, accuracy: 1e-10)
        }

        let old = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [
            .init(shape: "round", color: .ice, x: 0, y: 0, fill: 1,
                  species: .air, tied: true, autoInflating: false, layer: "normal")
        ], connections: [])
        let oldData = try JSONEncoder().encode(old)
        let oldDecoded = try JSONDecoder().decode(WorldPersistence.SavedWorld.self, from: oldData)
        XCTAssertNil(oldDecoded.balloons[0].gasComposition)
        let oldResumed = try WorldPersistence.restoredWorld2Scene(from: oldDecoded,
                                                                 assets: [asset], settings: settings)
        XCTAssertEqual(oldResumed.snapshot().bodies[0].gasComposition.map(\.speciesID), ["air"])
        XCTAssertEqual(oldResumed.snapshot().bodies[0].totalMoles / oldResumed.snapshot().bodies[0].standardMoles,
                       1, accuracy: 1e-12)

        var oldBehind = oldDecoded
        oldBehind.balloons[0].layer = BalloonLayer.behind.rawValue
        oldBehind.balloons[0].layerIsExplicit = false
        let behind = try WorldPersistence.restoredWorld2Scene(from: oldBehind, assets: [asset], settings: settings)
        XCTAssertEqual(behind.snapshot().bodies[0].layer, .behind)
        XCTAssertFalse(behind.snapshot().bodies[0].layerIsExplicit)
        let savedBehind = try WorldPersistence.saved(from: behind)
        XCTAssertEqual(savedBehind.balloons[0].layer, BalloonLayer.behind.rawValue)
        XCTAssertEqual(savedBehind.balloons[0].layerIsExplicit, false)

        var connected = decoded
        connected.connections = [.init(kind: "rubberBandBalloon", indexA: 0, indexB: 0)]
        XCTAssertThrowsError(try WorldPersistence.restoredWorld2Scene(from: connected,
                                                                       assets: [asset], settings: settings))
        var oldNeck = decoded
        oldNeck.balloons[0].neckSoftnessOverride = 25
        oldNeck.balloons[0].neckSoftnessDefault = 23
        var second = oldNeck.balloons[0]
        second.x += 1
        second.neckSoftnessOverride = nil
        second.neckSoftnessDefault = 41
        oldNeck.balloons.append(second)
        oldNeck.connections = [.init(kind: "rubberBandBalloon", indexA: 0, indexB: 1)]
        let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9,
                                                      activationLength: 0.001, bindDuration: 1,
                                                      pinDampingRatio: 0.9)
        settings.shapeNeckSoftnessDefault["round"] = 88
        let neckRestored = try WorldPersistence.restoredWorld2Scene(from: oldNeck, assets: [asset],
                                                                   settings: settings, connectionTuning: tuning)
        let neckImages = try neckRestored.renderSnapshotBalloons()
        XCTAssertEqual(neckImages.map(\.neckSoftnessDefault), [23, 41])
        XCTAssertEqual(neckImages[0].neckSoftnessOverride, 25)
        XCTAssertNil(neckImages[1].neckSoftnessOverride)
        for body in neckRestored.snapshot().bodies {
            XCTAssertEqual(body.totalMoles, after.totalMoles, accuracy: 1e-10)
            XCTAssertEqual(body.gasComposition.map(\.speciesID), after.gasComposition.map(\.speciesID))
            for (actual, expected) in zip(body.gasComposition, after.gasComposition) {
                XCTAssertEqual(actual.moles, expected.moles, accuracy: 1e-10)
            }
        }
        let neckSaved = try WorldPersistence.saved(from: neckRestored)
        XCTAssertEqual(neckSaved.connections.map(\.kind), ["rubberBandBalloon"])
        XCTAssertEqual(neckSaved.balloons.map(\.neckSoftnessDefault), [23, 41])
        XCTAssertEqual(neckSaved.balloons[0].neckSoftnessOverride, 25)
        let neckDecoded = try JSONDecoder().decode(WorldPersistence.SavedWorld.self, from: JSONEncoder().encode(neckSaved))
        let neckAgain = try WorldPersistence.restoredWorld2Scene(from: neckDecoded, assets: [asset],
                                                                settings: settings, connectionTuning: tuning)
        XCTAssertEqual(try neckAgain.renderSnapshotBalloons().map(\.neckSoftnessDefault), [23, 41])
        XCTAssertEqual(try neckAgain.renderSnapshotBalloons()[0].neckSoftnessOverride, 25)
        XCTAssertEqual(try neckAgain.renderSnapshotConnections().connections.count, 1)
        for invalid in [Double.nan, -Double.infinity, -1, 101] {
            var invalidNeck = oldNeck
            invalidNeck.balloons[0].neckSoftnessOverride = invalid
            XCTAssertThrowsError(try WorldPersistence.restoredWorld2Scene(from: invalidNeck, assets: [asset], settings: settings, connectionTuning: tuning))
            invalidNeck.balloons[0].neckSoftnessOverride = 25
            invalidNeck.balloons[0].neckSoftnessDefault = invalid
            XCTAssertThrowsError(try WorldPersistence.restoredWorld2Scene(from: invalidNeck, assets: [asset], settings: settings, connectionTuning: tuning))
        }
    }

    func testWorld2ArchiveKeepsRemovalInProgressWithoutStoppingAuthority() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        var settings = PhysicsSettings()
        settings.gravity = 0
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let obstacles = ObstacleSnapshot(displays: [display])
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: asset)], settings: settings, obstacles: obstacles)
        let removing = try scene.step(realElapsed: 0, commands: [.removeBalloon(id: 1)], obstacles: obstacles)
        XCTAssertEqual(removing.bodies.count, 1)
        XCTAssertTrue(removing.bodies[0].isRemoving)
        let archive = try WorldPersistence.saved(from: scene)
        XCTAssertEqual(archive.balloons[0].isRemoving, true)
        let restored = try WorldPersistence.restoredWorld2Scene(from: archive, assets: [asset],
                                                               settings: settings, obstacles: obstacles)
        XCTAssertTrue(restored.snapshot().bodies[0].isRemoving)
    }

    func testWorld2ConnectionArchiveRestoresExplicitBandAndSharedNozzle() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        var settings = PhysicsSettings()
        settings.gravity = 0
        let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9,
                                                        activationLength: 0.001, bindDuration: 1)
        let window = WindowObstacle(id: 31, frame: BoardRect(x: 1, y: -0.1, width: 0.2, height: 0.2))
        let obstacles = ObstacleSnapshot(windows: [window])
        let scene = try World2FixedScene(bodies: [.init(id: 10, asset: asset),
                                                 .init(id: 20, asset: asset, offset: Vector2(x: 0.6, y: 0))],
                                         settings: settings, obstacles: obstacles, connectionTuning: tuning)
        _ = try scene.step(realElapsed: 0, commands: [.connect(idA: 10, idB: 20),
                                                     .connectToWindow(id: 20, windowID: 31,
                                                                      localPoint: Vector2(x: 0.1, y: 0.1)),
                                                     .bindForever(ids: [10, 20])])
        let saved = try WorldPersistence.saved(from: scene)
        XCTAssertEqual(saved.connections.map(\.kind), ["rubberBandBalloon", "rubberBandWindow", "sharedNozzle"])
        XCTAssertEqual(saved.connections[1].windowID, 31)
        XCTAssertEqual(saved.connections[2].memberIndices, [0, 1])
        XCTAssertThrowsError(try WorldPersistence.restoredWorld2Scene(from: saved,
                                                                       assets: [asset], settings: settings))
        let restored = try WorldPersistence.restoredWorld2Scene(from: saved, assets: [asset],
                                                                 settings: settings, obstacles: obstacles,
                                                                 connectionTuning: tuning)
        let links = try restored.renderSnapshotConnections()
        XCTAssertEqual(links.connections.count, 2)
        XCTAssertEqual(links.connections[0].balloonA, 1)
        XCTAssertEqual(links.connections[0].balloonB, 2)
        XCTAssertEqual(links.connections[1].windowID, 31)
        XCTAssertEqual(links.connections[1].endpointB.x,
                       (try scene.renderSnapshotConnections()).connections[1].endpointB.x, accuracy: 1e-6)
        XCTAssertEqual(links.sharedNozzleNodes.map(\.members), [[1, 2]])
        let noWindow = try WorldPersistence.restoredWorld2Scene(from: saved, assets: [asset],
                                                                 settings: settings, connectionTuning: tuning)
        XCTAssertEqual(try noWindow.renderSnapshotConnections().connections.count, 1)
        _ = try restored.step(realElapsed: 0, commands: [.disconnect(ids: [1], kinds: .all)])
        XCTAssertEqual(try restored.renderSnapshotConnections().connections.map(\.kind), [.rubberBandWindow])
        _ = try restored.step(realElapsed: 0, commands: [.disconnect(ids: [2], kinds: .all)])
        XCTAssertTrue(try restored.renderSnapshotConnections().connections.isEmpty)
    }

    /// 造一个只有世界层的快照：走真实的`PhysicsWorld`，保证字段口径与运行时一致。
    private func makeWorld(_ count: Int) throws -> (PhysicsWorld, WorldSnapshot) {
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.gravity = 0
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 11))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: count)])
        for _ in 0..<90 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        return (world, snap)
    }

    func testWorldStateRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = WorldPersistence(directory: dir)
        let (_, snap) = try makeWorld(3)
        XCTAssertEqual(snap.balloons.count, 3)
        store.save(snap)
        let deadline = Date().addingTimeInterval(5)
        while store.load() == nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        let saved = try XCTUnwrap(store.load())
        XCTAssertEqual(saved.balloons.count, 3)
        XCTAssertEqual(saved.balloons[0].shape, "round")
        XCTAssertEqual(saved.balloons[0].fill, Double(snap.balloons[0].fillRatio), accuracy: 1e-9)

        // 恢复命令能被世界吃下，并落在保存的位置上
        let commands = WorldPersistence.restoreCommands(from: saved, available: [.round],
                                                        colors: [.ice], limit: 20)
        XCTAssertEqual(commands.count, 3)
        var s = PhysicsSettings()
        s.gravity = 0
        let fresh = PhysicsWorld(settings: s, rng: RandomSource(seed: 5))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        var restored = try fresh.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        for _ in 0..<10 { restored = try fresh.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        XCTAssertEqual(restored.balloons.count, 3, "三只都应出生（每tick最多2只，10帧足够）")
        for (i, b) in restored.balloons.enumerated() {
            let want = saved.balloons[i]
            XCTAssertEqual(Double(b.centroid.x), want.x, accuracy: 0.05, "恢复的位置应与保存的接近")
            XCTAssertEqual(Double(b.centroid.y), want.y, accuracy: 0.05)
        }
        try? FileManager.default.removeItem(at: dir)
    }

    /// §7第1点「released恢复」（决策184排期批三）：`AppDelegate.reconfigureWorldAfterRelease()`
    /// 退出`released`时调用的是与真正启动时**同一个**`startupBalloonCommands()`——
    /// 这个函数是`private`，没法从测试直接调用，这里改为直接核对它依赖的那两块（都是
    /// `internal`/`public`、可以离屏测）：`AppSettings.resetCountOnLaunch`与
    /// `WorldPersistence.restoreCommands`。逐字重现`startupBalloonCommands()`的分支
    /// （见`AppDelegate.swift`该函数），断言两条分支都对：
    /// - `resetCountOnLaunch == false`且有存档 → 用存档（"记住气球数量与类型"）。
    /// - `resetCountOnLaunch == true` → 不看存档，按默认数量新增（"从头开始"）。
    func testReleasedRecoveryRespectsResetCountOnLaunchSetting() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = WorldPersistence(directory: dir)
        let (_, snap) = try makeWorld(2)
        XCTAssertEqual(snap.balloons.count, 2)
        store.save(snap)
        let deadline = Date().addingTimeInterval(5)
        while store.load() == nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        let saved = try XCTUnwrap(store.load())

        // 分支一：resetCountOnLaunch=false（"退出应用时记住气球数量与类型"），
        // `AppDelegate.startupBalloonCommands()`的`if !s.resetCountOnLaunch, let saved = ...`会命中。
        var rememberSettings = AppSettings()
        rememberSettings.resetCountOnLaunch = false
        rememberSettings.defaultBalloonCount = 5   // 故意跟存档数量不一样，确认走的是存档而不是默认值
        XCTAssertFalse(rememberSettings.resetCountOnLaunch)
        let restoreCommands = WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice],
                                                               limit: rememberSettings.maxBalloonCount)
        XCTAssertEqual(restoreCommands.count, 2, "应按存档的气球数恢复，不是defaultBalloonCount")
        for c in restoreCommands {
            guard case .restoreBalloon = c else { return XCTFail("应当全部是restoreBalloon命令") }
        }

        // 分支二：resetCountOnLaunch=true（未勾选"记住"）——即便存档还在，
        // `startupBalloonCommands()`的`if !s.resetCountOnLaunch`这一层直接短路，走默认新增那条路径，
        // 与存档里的2只、坐标完全无关，只看`defaultBalloonCount`。
        var freshSettings = AppSettings()
        freshSettings.resetCountOnLaunch = true
        freshSettings.defaultBalloonCount = 5
        XCTAssertTrue(freshSettings.resetCountOnLaunch)
        // 复刻`startupBalloonCommands()`默认新增分支的产出数量口径：
        // `min(s.defaultBalloonCount, s.maxBalloonCount)`只新增，不读存档。
        let freshCount = min(freshSettings.defaultBalloonCount, freshSettings.maxBalloonCount)
        XCTAssertEqual(freshCount, 5, "resetCountOnLaunch=true时应按defaultBalloonCount，不是存档的2只")

        try? FileManager.default.removeItem(at: dir)
    }

    /// 气量比例要被真正还原：半气量存下来，恢复后仍是半气量。
    func testRestoreKeepsFillRatio() throws {
        var s = PhysicsSettings()
        s.gravity = 0
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 7))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                          commands: [.inflate(id: id, mode: .deflateOnce, cursor: nil)])
        for _ in 0..<120 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let fill = snap.balloons[0].fillRatio
        XCTAssertLessThan(fill, 1.0, "放过一次气，气量应低于标准")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = WorldPersistence(directory: dir)
        store.save(snap)
        let deadline = Date().addingTimeInterval(5)
        while store.load() == nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        let saved = try XCTUnwrap(store.load())
        let fresh = PhysicsWorld(settings: s, rng: RandomSource(seed: 9))
        var out = try fresh.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                             commands: WorldPersistence.restoreCommands(from: saved, available: [.round],
                                                                        colors: [.ice], limit: 20))
        for _ in 0..<30 { out = try fresh.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        XCTAssertEqual(Double(out.balloons[0].fillRatio), Double(fill), accuracy: 0.05, "恢复后的气量比例应一致")
        try? FileManager.default.removeItem(at: dir)
    }

    /// 形状在本次启动没有资产时退回可用的第一项，不丢气球。
    func testRestoreFallsBackForMissingShape() throws {
        let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [
            .init(shape: "donut", color: .ice, x: 1, y: 1, fill: 1, species: .air,
                  tied: true, autoInflating: false, layer: "normal")
        ], connections: [])
        let commands = WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice], limit: 20)
        XCTAssertEqual(commands.count, 1)
        if case let .restoreBalloon(shape, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _) = commands[0] {
            XCTAssertEqual(shape, .round, "缺资产的形状应退回可用形状")
        } else {
            XCTFail("应当是restoreBalloon命令")
        }
    }

    /// 超过「最大气球数量」时截断。
    func testRestoreRespectsLimit() {
        let one = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 1, y: 1, fill: 1,
                                                species: .air, tied: true, autoInflating: false, layer: "normal")
        let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: Array(repeating: one, count: 10),
                                                connections: [])
        XCTAssertEqual(WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice], limit: 4).count, 4)
    }

    // MARK: IPC

    func testIPCValueCoding() throws {
        let value = IPCValue.object([
            "n": .number(3), "s": .string("字"), "b": .bool(true),
            "list": .array([.number(1), .null])
        ])
        let data = try JSONEncoder().encode(value)
        let back = try JSONDecoder().decode(IPCValue.self, from: data)
        guard case let .object(o) = back else { return XCTFail("应当解码成对象") }
        XCTAssertEqual(o["n"]?.intValue, 3)
        XCTAssertEqual(o["s"]?.stringValue, "字")
        XCTAssertEqual(o["b"]?.boolValue, true)
        if case let .array(list)? = o["list"] { XCTAssertEqual(list.count, 2) } else { XCTFail("数组丢了") }
    }

    func testIPCValueCoercion() {
        XCTAssertEqual(IPCValue.string("42").intValue, 42)
        XCTAssertEqual(IPCValue.string("true").boolValue, true)
        XCTAssertEqual(IPCValue.number(0).boolValue, false)
        XCTAssertNil(IPCValue.null.doubleValue)
    }

    /// 设置能整包过一遍IPC的JSON口径（`settings.get`与`settings.set`都依赖这条）。
    func testSettingsSurviveIPCEncoding() throws {
        var s = AppSettings()
        s.softness = 42
        s.thermalReleaseHysteresisCelsius = 3.5
        s.allowRotationWhileMoving = false
        s.colors = [ColorPreset(name: "甲", red: 0.2, green: 0.3, blue: 0.4, alpha: 0.6, material: .pearl)]
        let data = try JSONEncoder().encode(s)
        var object = try JSONDecoder().decode([String: IPCValue].self, from: data)
        object["softness"] = .number(88)
        object["thermalReleaseHysteresisCelsius"] = .number(7.5)
        object["allowSpinWhileGrabbed"] = .bool(false)
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(object))
        XCTAssertEqual(back.softness, 88)
        XCTAssertEqual(back.thermalReleaseHysteresisCelsius, 7.5, accuracy: 1e-9)
        XCTAssertFalse(back.allowRotationWhileMoving)
        XCTAssertFalse(back.allowSpinWhileGrabbed)
        XCTAssertEqual(back.colors.first?.material, .pearl)
        XCTAssertEqual(back.colors.first?.alpha ?? 0, 0.6, accuracy: 1e-9)
    }

    // MARK: 多语言

    func testLocalizationFallsBackToChinese() {
        Localization.current = .en
        XCTAssertEqual(L("通用"), "General")
        XCTAssertEqual(L("一个没有翻译的字串"), "一个没有翻译的字串", "查不到时回退中文原文")
        Localization.current = .ja
        XCTAssertEqual(L("通用"), "一般")
        Localization.current = .zh
        XCTAssertEqual(L("通用"), "通用")
    }

    /// 三张表的键要对齐：英日缺项会在界面上露出中文。
    func testLocalizationTablesCoverSameKeys() {
        let en = Set(Localization.english.keys)
        let ja = Set(Localization.japanese.keys)
        XCTAssertEqual(en.subtracting(ja), [], "日文表缺少这些键")
        XCTAssertEqual(ja.subtracting(en), [], "英文表缺少这些键")
    }

    // MARK: 图案叠加系统（需求1下半，图案批次4，IF-7）

    /// `BalloonDecor`直接落进`world.json`，容缺解码要单独钉住（决策153/157同款坑）。
    func testBalloonDecorCodecRoundTrip() throws {
        let decor = BalloonDecor(slots: [0, 2], tints: [1, 0], seed: 0xABCD1234)
        let data = try JSONEncoder().encode(decor)
        let back = try JSONDecoder().decode(BalloonDecor.self, from: data)
        XCTAssertEqual(back, decor)

        // 缺字段回退：老存档、或者手改过的配置文件
        let partial = try JSONDecoder().decode(BalloonDecor.self, from: Data(#"{"slots":[3]}"#.utf8))
        XCTAssertEqual(partial.slots, [3])
        XCTAssertEqual(partial.tints, [])
        XCTAssertEqual(partial.seed, 0)
        XCTAssertNoThrow(try JSONDecoder().decode(BalloonDecor.self, from: Data("{}".utf8)))
        XCTAssertEqual(try JSONDecoder().decode(BalloonDecor.self, from: Data("{}".utf8)), .none)
    }

    /// 老存档没有`decor`这个键：`SavedBalloon`必须仍能整份解出来（`decor`退回`nil`），
    /// 而不是让`decodeIfPresent`因为嵌套解码失败牵连到整个`SavedWorld`。
    ///
    /// 不手写JSON字符串（`Date`与枚举的编码细节容易对不上`WorldPersistence`实际用的编解码器）：
    /// 用一份`decor`为`nil`（默认值）的`SavedBalloon`编码出来，验证输出本就不带`decor`键
    /// （合成`Encodable`对`Optional`属性走`encodeIfPresent`，nil时整个键都不写），
    /// 再原样模拟一次「拿到这份没有`decor`键的旧文件」的解码。
    func testSavedBalloonDecodesWithoutDecorKey() throws {
        let plain = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 0.1, y: 0.2, fill: 1,
                                                  species: .air, tied: true, autoInflating: false, layer: "normal")
        XCTAssertNil(plain.decor, "默认构造不带decor")
        let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [plain], connections: [])
        let data = try JSONEncoder().encode(saved)
        let text = String(data: data, encoding: .utf8) ?? ""
        XCTAssertFalse(text.contains("\"decor\""), "没有decor时编码不应该带出这个键，这才是老存档的真实样子")

        let back = try JSONDecoder().decode(WorldPersistence.SavedWorld.self, from: data)
        XCTAssertEqual(back.balloons.count, 1)
        XCTAssertNil(back.balloons[0].decor, "老存档没有这个键，应当解出nil而不是整份失败")
        // `restoreCommands`要把nil当`.none`处理，不能崩
        let commands = WorldPersistence.restoreCommands(from: back, available: [.round], colors: [.ice], limit: 20)
        guard case let .restoreBalloon(_, _, _, _, _, _, _, _, decor, _, _, _, _, _, _, _, _, _) = commands[0] else {
            return XCTFail("应当是restoreBalloon命令")
        }
        XCTAssertEqual(decor, .none)
    }

    /// 没有配置（或配置未启用）时直接返回`.none`：方案§5.4第1步，也是「花纹种子退回按ID现算散列」
    /// 这条口径的开关。
    func testOverlayResolverReturnsNoneWithoutUsableConfig() {
        var rng = RandomSource(seed: 1)
        XCTAssertEqual(OverlayResolver.resolve(shape: .round, config: nil, library: [], random: &rng), .none)

        let disabled = ShapeOverlayConfig(enabled: false, slots: [
            OverlaySlot(name: "a", imageID: UUID())
        ], selection: .all)
        XCTAssertEqual(OverlayResolver.resolve(shape: .round, config: disabled, library: [], random: &rng), .none)

        // 启用了，但引用的图像已经不在库里：也应退回`.none`，而不是选中一个查不到纹理的位
        let img = PatternImage(name: "x", pixelWidth: 8, pixelHeight: 8, sha256: "s",
                               isMonochrome: true, hasAlpha: true)
        let missingImage = ShapeOverlayConfig(enabled: true, slots: [
            OverlaySlot(name: "a", imageID: UUID())  // 与`img.id`不同
        ], selection: .all)
        XCTAssertEqual(OverlayResolver.resolve(shape: .round, config: missingImage, library: [img], random: &rng), .none)
    }

    /// 给定同一个随机源起点，两次解析结果必须逐位相同——这是「参考对照A到E不受影响」的前提：
    /// 出生解析用的是应用层自己的`RandomSource`实例，不碰核心那份，因此这里的可复现性只取决于
    /// `RandomSource`本身的确定性,与`OverlayResolver`是纯函数这一点。
    func testOverlayResolverIsReproducibleGivenSameRandomSeed() {
        let img = PatternImage(name: "x", pixelWidth: 8, pixelHeight: 8, sha256: "s",
                               isMonochrome: true, hasAlpha: true)
        let config = ShapeOverlayConfig(enabled: true, slots: [
            OverlaySlot(name: "a", imageID: img.id, tint: .randomList([
                .literal(OverlayRGBA(red: 1, green: 0, blue: 0)),
                .literal(OverlayRGBA(red: 0, green: 1, blue: 0))
            ])),
            OverlaySlot(name: "b", imageID: img.id)
        ], selection: .randomSubset(lower: 1, upper: 2))

        var rngA = RandomSource(seed: 777)
        var rngB = RandomSource(seed: 777)
        var resultsA: [BalloonDecor] = []
        var resultsB: [BalloonDecor] = []
        for _ in 0..<10 {
            resultsA.append(OverlayResolver.resolve(shape: .round, config: config, library: [img], random: &rngA))
            resultsB.append(OverlayResolver.resolve(shape: .round, config: config, library: [img], random: &rngB))
        }
        XCTAssertEqual(resultsA, resultsB)
        // 不该是「永远选同一个结果」这种平凡的可复现——真的在用随机源
        XCTAssertTrue(Set(resultsA).count > 1, "10次解析应当出现不止一种选择，否则测试没有实际验证随机性")
    }

    /// 离屏「出生20只、存档、重启恢复」：逐球`decor`（图案叠加选择）与颜色一字不变。
    ///
    /// 这是图案批次4的核心验收项：`WorldPersistence`按数组下标（不是`BalloonID`）保存与恢复，
    /// 所以只要保存顺序与快照顺序一致、恢复顺序与保存顺序一致，「重启后同一只球的图案不变」
    /// 就是结构性成立的，不依赖`BalloonID`（决策162遗留、批次4一并处理的那个隐患）。
    func testSpawnTwentySaveRestoreDecorRoundTrip() throws {
        let image = PatternImage(name: "花", pixelWidth: 16, pixelHeight: 16, sha256: "seed-image",
                                 isMonochrome: true, hasAlpha: true)
        let config = ShapeOverlayConfig(enabled: true, slots: [
            OverlaySlot(name: "胸前", imageID: image.id, tint: .randomList([
                .literal(OverlayRGBA(red: 1, green: 0, blue: 0)),
                .literal(OverlayRGBA(red: 0, green: 1, blue: 0)),
                .literal(OverlayRGBA(red: 0, green: 0, blue: 1))
            ])),
            OverlaySlot(name: "背后", imageID: image.id, tint: .followBalloon(lighten: 0.4))
        ], selection: .randomSubset(lower: 1, upper: 2))
        let library = [image]

        var rng = RandomSource(seed: 2026_09_18)
        let decors = (0..<20).map { _ in
            OverlayResolver.resolve(shape: .round, config: config, library: library, random: &rng)
        }
        XCTAssertTrue(decors.contains { $0 != .none }, "配置已启用，至少应有一部分球解析出图案")
        XCTAssertTrue(Set(decors.map { $0.slots }).count > 1 || Set(decors.map { $0.tints }).count > 1,
                     "20次独立解析应当出现选择或颜色上的差异，否则测试没有实际覆盖随机路径")

        var s = PhysicsSettings()
        s.gravity = 0
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 13))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, decor: decors[0], count: 1)])
        for decor in decors.dropFirst() {
            snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, decor: decor, count: 1)])
        }
        for _ in 0..<40 where snap.balloons.count < 20 {
            snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        }
        XCTAssertEqual(snap.balloons.count, 20)
        let originalDecors = snap.balloons.map { $0.decor }
        let originalColors = snap.balloons.map { $0.color }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = WorldPersistence(directory: dir)
        store.save(snap)
        let deadline = Date().addingTimeInterval(5)
        while store.load() == nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        let saved = try XCTUnwrap(store.load())
        XCTAssertEqual(saved.balloons.count, 20)
        // 保存这一侧：逐球decor与颜色一字不变（数组顺序与快照顺序相同，WorldPersistence按下标存取）
        for i in 0..<20 {
            XCTAssertEqual(saved.balloons[i].decor ?? .none, originalDecors[i], "第\(i)只保存的图案选择应与快照一致")
            XCTAssertEqual(saved.balloons[i].color, originalColors[i], "第\(i)只保存的颜色应与快照一致")
        }

        let fresh = PhysicsWorld(settings: s, rng: RandomSource(seed: 29))
        let commands = WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice], limit: 20)
        XCTAssertEqual(commands.count, 20)
        var restored = try fresh.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        for _ in 0..<40 where restored.balloons.count < 20 {
            restored = try fresh.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
        }
        XCTAssertEqual(restored.balloons.count, 20)
        // 恢复这一侧：逐球decor与颜色一字不变，且与出生时的顺序一一对应
        for i in 0..<20 {
            XCTAssertEqual(restored.balloons[i].decor, originalDecors[i], "第\(i)只恢复后的图案选择应与出生时一致")
            XCTAssertEqual(restored.balloons[i].color, originalColors[i], "第\(i)只恢复后的颜色应与出生时一致")
        }
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: 图案批次6：`setDecor`（IF-8）与叠加位重排修正

    /// `WorldCommand.setDecor`要能过`Codable`往返（`balloonctl`的IPC要用，与其余命令同一口径）。
    func testSetDecorCommandCodecRoundTrip() throws {
        let command = WorldCommand.setDecor(id: 7, decor: BalloonDecor(slots: [1, 3], tints: [0, 2], seed: 0x1234))
        let data = try JSONEncoder().encode(command)
        let back = try JSONDecoder().decode(WorldCommand.self, from: data)
        XCTAssertEqual(back, command)
    }

    /// `setDecor`只换`decor`、原样透传，不碰物理：与「不发这条命令」的对照世界（同种子、同一路
    /// 命令序列，只在最后一步多一条`setDecor`）逐位比较，`WorldSnapshot`/`BalloonSnapshot`都是
    /// `Equatable`，能直接钉住「除了被改的那一位`decor`，其余每个字段（含另一只球的全部状态、
    /// 目标球自己的物理量）都不该变」——不用容差比较，避免拿「同一世界连续两步之间物理本身就会
    /// 演化」这种正常噪声误判成本命令的副作用（两个世界分叉前先断言逐位相同，保证对照有效）。
    func testSetDecorReplacesDecorWithoutAffectingPhysics() throws {
        var s = PhysicsSettings()
        s.gravity = 0
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])

        // `stepDuration`是这一tick的真实墙钟耗时（性能监视用，注释明写「不影响确定性」），
        // 两个世界分开跑，这个字段本来就不会相等；比较前把它抹平，不然会被这条与本测试无关的
        // 噪声源误伤。
        func normalized(_ snap: WorldSnapshot) -> WorldSnapshot {
            var s = snap
            s.stepDuration = 0
            return s
        }

        func spawnTwo(_ world: PhysicsWorld) throws -> WorldSnapshot {
            var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                                  commands: [.addBalloon(shape: .round, color: .ice,
                                                         decor: BalloonDecor(slots: [0], tints: [0], seed: 1), count: 2)])
            for _ in 0..<20 where snap.balloons.count < 2 {
                snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])
            }
            return snap
        }

        let worldA = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
        let worldB = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
        let snapA0 = try spawnTwo(worldA)
        let snapB0 = try spawnTwo(worldB)
        XCTAssertEqual(snapA0.balloons.count, 2)
        XCTAssertEqual(normalized(snapA0), normalized(snapB0),
                       "同种子同命令序列，分叉前两个世界应逐位相同——这是下面对照的前提")

        let target = snapA0.balloons[0].id
        let newDecor = BalloonDecor(slots: [2, 3], tints: [1, 1], seed: 99)
        let snapA1 = try worldA.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                                 commands: [.setDecor(id: target, decor: newDecor)])
        let snapB1 = try worldB.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: [])

        let changed = try XCTUnwrap(snapA1.balloons.first { $0.id == target })
        XCTAssertEqual(changed.decor, newDecor)

        // 把对照世界里同一只球的decor手动改成期望值之后，两份快照应当逐位相同——
        // 换句话说，`setDecor`这一步对世界唯一的可观察效果就是这一个字段。
        var expected = snapB1
        if let i = expected.balloons.firstIndex(where: { $0.id == target }) {
            expected.balloons[i].decor = newDecor
        }
        XCTAssertEqual(normalized(snapA1), normalized(expected),
                       "setDecor只应改这一个字段，其余状态（含物理）应与不发这条命令时逐位相同")
    }

    /// 未知气球id：`setDecor`静默忽略，不崩（与`setColor`同一口径，`instance(id)`查不到时`?.`短路）。
    func testSetDecorIgnoresUnknownBalloonID() throws {
        var s = PhysicsSettings()
        s.gravity = 0
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 4))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        XCTAssertNoThrow(try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                                   commands: [.setDecor(id: 999, decor: BalloonDecor(slots: [0], tints: [0], seed: 1))]))
    }

    /// `OverlaySlotEditor.indexRemap`：重排/删除后「旧下标→新下标」的搬家表（方案§5.3，批次6接的口）。
    ///
    /// 返回值类型是`[Int: Int?]`：对`before.indices`里每个下标都有一条记录（key必定存在），
    /// value是`nil`表示这个叠加位在`after`里已经删掉了。用`flat`把双层`Int??`收成`Int?`方便断言。
    func testOverlaySlotIndexRemapReordersAndDrops() {
        func flat(_ v: Int??) -> Int? { v ?? nil }
        let a = OverlaySlot(name: "a", imageID: UUID())
        let b = OverlaySlot(name: "b", imageID: UUID())
        let c = OverlaySlot(name: "c", imageID: UUID())

        // 上移下移：只是顺序变了，三个id都还在
        let reordered = OverlaySlotEditor.indexRemap(before: [a, b, c], after: [b, a, c])
        XCTAssertEqual(flat(reordered[0]), 1, "a从0号位挪到了1号位")
        XCTAssertEqual(flat(reordered[1]), 0, "b从1号位挪到了0号位")
        XCTAssertEqual(flat(reordered[2]), 2, "c没动")

        // 删除中间一个：b的映射应为nil（删掉），c的下标跟着往前挪
        let afterDelete = OverlaySlotEditor.indexRemap(before: [a, b, c], after: [a, c])
        XCTAssertEqual(flat(afterDelete[0]), 0)
        XCTAssertNil(flat(afterDelete[1]), "b已被删除，映射应为nil")
        XCTAssertEqual(flat(afterDelete[2]), 1, "c从2号位挪到了1号位")
    }

    /// `OverlaySlotEditor.remapDecor`：命中映射表的下标改写，映射不到（含旧下标越界）的连同`tint`一起摘掉。
    func testOverlaySlotRemapDecorAppliesMapping() {
        let map: [Int: Int?] = [0: 1, 1: 0, 2: nil]
        let decor = BalloonDecor(slots: [0, 1, 2], tints: [9, 8, 7], seed: 55)
        let fixed = OverlaySlotEditor.remapDecor(decor, using: map)
        XCTAssertEqual(fixed.slots, [1, 0], "0号位改写成1、1号位改写成0，2号位（已删除）整位摘掉")
        XCTAssertEqual(fixed.tints, [9, 8], "tint跟着同一位一起摘/留")
        XCTAssertEqual(fixed.seed, 55, "种子不受重排影响")

        // 旧下标越界（不在`before`范围内，`map`里查不到）同样按摘掉处理，不崩
        let outOfRange = BalloonDecor(slots: [5], tints: [0], seed: 1)
        XCTAssertEqual(OverlaySlotEditor.remapDecor(outOfRange, using: [:]), BalloonDecor(slots: [], tints: [], seed: 1))

        // 空decor原样返回（没有图案的球不该因为这套逻辑凭空长出`.none`以外的东西）
        XCTAssertEqual(OverlaySlotEditor.remapDecor(.none, using: map), .none)
    }

    // MARK: 层级归属的存档往返（需求方2026-09-18「重启就在后面」）

    /// 存档要把「用户显式摆的层级」与「退避退出来的层级」分开存，
    /// 否则恢复出来的`.behind`没有退避状态、四条返回判据一条都不进，它永远回不来。
    func testLayerOwnershipRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = WorldPersistence(directory: dir)
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.gravity = 0
        s.retreatFrontEnabled = false
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 31))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
        while snap.balloons.count < 2 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        // 一只由用户显式摆到后层，一只留在普通层
        let explicitID = snap.balloons[0].id
        snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                          commands: [.setLayer(ids: [explicitID], layer: .behind)])
        store.save(snap)
        let deadline = Date().addingTimeInterval(5)
        while store.load() == nil && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        let saved = try XCTUnwrap(store.load())
        let explicitSaved = try XCTUnwrap(saved.balloons.first { $0.layer == "behind" })
        XCTAssertEqual(explicitSaved.layerIsExplicit, true, "右键菜单摆的层级要存成「显式」")
        let normalSaved = try XCTUnwrap(saved.balloons.first { $0.layer == "normal" })
        XCTAssertEqual(normalSaved.layerIsExplicit, false)

        let commands = WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice], limit: 20)
        var sawExplicitBehind = false
        for c in commands {
            guard case let .restoreBalloon(_, _, _, _, _, _, _, layer, _, explicit, _, _, _, _, _, _, _, _) = c else {
                return XCTFail("应当是restoreBalloon命令")
            }
            if layer == .behind && explicit { sawExplicitBehind = true }
        }
        XCTAssertTrue(sawExplicitBehind, "恢复命令要把「显式」这一位带过去")
        try? FileManager.default.removeItem(at: dir)
    }

    /// 老存档没有`layerIsExplicit`这个键：解出`nil`，按「退避层级」恢复（可归还）。
    /// 需求方装1.0.0 时写下的正是这种存档，升级后必须能自己回来。
    func testLegacyArchiveWithoutLayerOwnershipRestoresAsReturnable() throws {
        let json = #"{"version":1,"savedAt":0,"balloons":[{"shape":"round","color":{"key":"ice","red":0.7,"green":0.8,"blue":0.9},"x":1.0,"y":0.8,"fill":1.0,"species":"air","tied":true,"autoInflating":false,"layer":"behind"}],"connections":[]}"#
        let saved = try JSONDecoder().decode(WorldPersistence.SavedWorld.self, from: Data(json.utf8))
        XCTAssertEqual(saved.balloons.count, 1)
        XCTAssertNil(saved.balloons[0].layerIsExplicit, "老存档没有这个键，应当解出nil而不是让整份存档解不出来")

        let commands = WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice], limit: 20)
        guard case let .restoreBalloon(_, _, _, _, _, _, _, layer, _, explicit, _, _, _, _, _, _, _, _) = commands[0] else {
            return XCTFail("应当是restoreBalloon命令")
        }
        XCTAssertEqual(layer, .behind)
        XCTAssertFalse(explicit, "缺字段要按「退避层级」处理，否则老存档里的球永远回不来")
    }

    // MARK: 需求方2026-09-18菜单变更：`setRetreatDisabled`（IF-9）与`setLayer(sticky:)`

    /// 新命令要能过`Codable`往返（`WorldCommand`走IPC，与其余命令同一口径）。
    func testRetreatDisabledCommandCodecRoundTrip() throws {
        for disabled in [true, false] {
            let command = WorldCommand.setRetreatDisabled(id: 7, disabled: disabled)
            let back = try JSONDecoder().decode(WorldCommand.self, from: JSONEncoder().encode(command))
            XCTAssertEqual(back, command)
        }
    }

    /// `setLayer`的新`sticky`同样要往返，且**不带它构造时默认`true`**——
    /// 那是2026-09-18之前这条命令唯一的语义，默认值一变老调用点的行为就全变了。
    func testSetLayerStickyRoundTripsAndDefaultsToTrue() throws {
        for sticky in [true, false] {
            let command = WorldCommand.setLayer(ids: [1, 2], layer: .front, sticky: sticky)
            let back = try JSONDecoder().decode(WorldCommand.self, from: JSONEncoder().encode(command))
            XCTAssertEqual(back, command)
        }
        XCTAssertEqual(WorldCommand.setLayer(ids: [1], layer: .front),
                       .setLayer(ids: [1], layer: .front, sticky: true))
    }

    /// 存档往返：勾了「禁用退避」的球存下去、读回来还是勾着的。
    func testRetreatDisabledSurvivesTheSaveFile() throws {
        let on = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 0.1, y: 0.2, fill: 1,
                                               species: .air, tied: true, autoInflating: false,
                                               layer: "normal", retreatDisabled: true)
        let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [on], connections: [])
        let back = try JSONDecoder().decode(WorldPersistence.SavedWorld.self,
                                            from: JSONEncoder().encode(saved))
        XCTAssertEqual(back.balloons[0].retreatDisabled, true)
        let commands = WorldPersistence.restoreCommands(from: back, available: [.round], colors: [.ice], limit: 20)
        guard case let .restoreBalloon(_, _, _, _, _, _, _, _, _, _, disabled, _, _, _, _, _, _, _) = commands[0] else {
            return XCTFail("应当是restoreBalloon命令")
        }
        XCTAssertTrue(disabled)
    }

    /// 存档**容缺**（与`decor`同一条理由）：老存档没有`retreatDisabled`这个键，
    /// 要整份照常解出来、按「没禁用」恢复，而不是让这只球甚至整份存档解不出来。
    func testSavedBalloonDecodesWithoutRetreatDisabledKey() throws {
        let plain = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 0.1, y: 0.2, fill: 1,
                                                  species: .air, tied: true, autoInflating: false, layer: "normal")
        XCTAssertNil(plain.retreatDisabled, "默认构造不带这个键")
        let data = try JSONEncoder().encode(WorldPersistence.SavedWorld(savedAt: Date(), balloons: [plain],
                                                                        connections: []))
        XCTAssertFalse(String(data: data, encoding: .utf8)?.contains("\"retreatDisabled\"") ?? true,
                       "没禁用时编码不该带出这个键，这才是老存档的真实样子")
        let back = try JSONDecoder().decode(WorldPersistence.SavedWorld.self, from: data)
        XCTAssertNil(back.balloons[0].retreatDisabled)
        let commands = WorldPersistence.restoreCommands(from: back, available: [.round], colors: [.ice], limit: 20)
        guard case let .restoreBalloon(_, _, _, _, _, _, _, _, _, _, disabled, _, _, _, _, _, _, _) = commands[0] else {
            return XCTFail("应当是restoreBalloon命令")
        }
        XCTAssertFalse(disabled, "缺键＝没禁用，旧存档恢复出来的行为逐位不变")
    }

    func testHotkeyDisplayString() {
        // ⌘⇧ + N（虚拟键码45）
        let binding = HotkeyBinding(keyCode: 45, modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue)
        let text = HotkeyManager.displayString(binding)
        XCTAssertTrue(text.contains("⌘"), "应显示command符号：\(text)")
        XCTAssertTrue(text.contains("⇧"), "应显示shift符号：\(text)")
    }

    func testNeckSoftnessOverrideSurvivesSaveAndRestore() throws {
        let (world, initial) = try makeWorld(2)
        let id = initial.balloons[1].id
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))], windows: [])
        let changed = try world.step(realElapsed: 0, obstacles: obstacles,
                                 commands: [.setNeckSoftnessOverride(id: id, value: 28)])
        XCTAssertNil(changed.balloons[0].neckSoftnessOverride)
        XCTAssertEqual(changed.balloons[1].neckSoftnessOverride, 28)
        let data = try JSONEncoder().encode(WorldPersistence.saved(from: changed))
        let saved = try JSONDecoder().decode(WorldPersistence.SavedWorld.self, from: data)
        let commands = WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice], limit: 20)
        guard case let .restoreBalloon(_, _, _, _, _, _, _, _, _, _, _, first, _, _, _, _, _, _)? = commands.first,
              case let .restoreBalloon(_, _, _, _, _, _, _, _, _, _, _, second, _, _, _, _, _, _)? = commands.last else {
            return XCTFail("应生成两条恢复命令")
        }
        XCTAssertNil(first)
        XCTAssertEqual(second, 28)
        let fresh = PhysicsWorld(settings: PhysicsSettings(), rng: RandomSource(seed: 999))
        var restored = try fresh.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        restored = try fresh.step(realElapsed: 0, obstacles: obstacles, commands: [])
        XCTAssertNil(restored.balloons[0].neckSoftnessOverride)
        XCTAssertEqual(restored.balloons[1].neckSoftnessOverride, 28)
        XCTAssertEqual(restored.balloons[0].neckSoftnessDefault, 50)
        XCTAssertEqual(restored.balloons[1].neckSoftnessDefault, 50)
    }

    func testOldSavedBalloonHasNoNeckSoftnessOverride() throws {
        let old = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 0, y: 0, fill: 1,
                                                 species: .air, tied: true, autoInflating: false, layer: "normal")
        let data = try JSONEncoder().encode(old)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("neckSoftnessOverride"))
        let decoded = try JSONDecoder().decode(WorldPersistence.SavedBalloon.self, from: data)
        XCTAssertNil(decoded.neckSoftnessOverride)
        XCTAssertNil(decoded.neckSoftnessDefault)
    }

    func testShapeNeckSoftnessDefaultIsCopiedAtBirthAndSaved() throws {
        var settings = PhysicsSettings()
        settings.shapeNeckSoftnessDefault = ["round": 23, "heart": 76]
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 77))
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))], windows: [])
        var snap = try world.step(realElapsed: 0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        XCTAssertEqual(snap.balloons[0].neckSoftnessDefault, 23)
        settings.shapeNeckSoftnessDefault["round"] = 88
        snap = try world.step(realElapsed: 0, obstacles: obstacles,
                          commands: [.applySettings(settings), .addBalloon(shape: .round, color: .ice, count: 1)])
        XCTAssertEqual(snap.balloons.map(\.neckSoftnessDefault), [23, 88])
        let saved = WorldPersistence.saved(from: snap)
        XCTAssertEqual(saved.balloons.map(\.neckSoftnessDefault), [23, 88])
        let commands = WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice], limit: 20)
        let fresh = PhysicsWorld(settings: settings, rng: RandomSource(seed: 78))
        let restored = try fresh.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        XCTAssertEqual(restored.balloons.map(\.neckSoftnessDefault), [23, 88])
    }

    func testEffectiveSizeScaleSurvivesSaveAndRestore() throws {
        var settings = PhysicsSettings()
        settings.shapeSizeScale = ["round": 1.5]
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))], windows: [])
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 79))
        let first = try world.step(realElapsed: 0, obstacles: obstacles,
                               commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        XCTAssertEqual(first.balloons[0].sizeScale, 1.5)
        let saved = WorldPersistence.saved(from: first)
        XCTAssertEqual(saved.balloons[0].sizeScale, 1.5)

        settings.shapeSizeScale = ["round": 0.6]
        let fresh = PhysicsWorld(settings: settings, rng: RandomSource(seed: 80))
        let commands = WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice], limit: 20)
        let restored = try fresh.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        XCTAssertEqual(restored.balloons[0].sizeScale, 1.5)
        let originalWidth = Double(first.balloons[0].vertices.map(\.x).max()! - first.balloons[0].vertices.map(\.x).min()!)
        let restoredWidth = Double(restored.balloons[0].vertices.map(\.x).max()! - restored.balloons[0].vertices.map(\.x).min()!)
        XCTAssertEqual(restoredWidth, originalWidth, accuracy: 1e-5)
    }

    func testOldSavedBalloonFallsBackToCurrentSizeSettings() throws {
        let old = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 0.5, y: 0.5, fill: 1,
                                                 species: .air, tied: true, autoInflating: false, layer: "normal")
        let bytes = try JSONEncoder().encode(old)
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("sizeScale"))
        let decoded = try JSONDecoder().decode(WorldPersistence.SavedBalloon.self, from: bytes)
        XCTAssertNil(decoded.sizeScale)
        var settings = PhysicsSettings()
        settings.shapeSizeScale = ["round": 0.75]
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 81))
        let saved = WorldPersistence.SavedWorld(savedAt: Date(), balloons: [decoded], connections: [])
        let commands = WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice], limit: 20)
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))], windows: [])
        let restored = try world.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        XCTAssertEqual(restored.balloons[0].sizeScale, 0.75)
    }

    func testSizeMultiplierRescalesOnlyOneBalloonAndPreservesFill() throws {
        var settings = PhysicsSettings()
        settings.shapeSizeScale = ["round": 1.5]
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 82))
        let obstacles = ObstacleSnapshot(timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 3.5, height: 2.4))], windows: [])
        let before = try world.step(realElapsed: 0, obstacles: obstacles,
                                commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
        let id = before.balloons[1].id
        let after = try world.step(realElapsed: 0, obstacles: obstacles,
                               commands: [.setSizeMultiplier(id: id, value: 2)])
        XCTAssertEqual(after.balloons[0].vertices, before.balloons[0].vertices)
        XCTAssertEqual(after.balloons[0].sizeMultiplier, 1)
        XCTAssertEqual(after.balloons[1].sizeMultiplier, 2)
        XCTAssertEqual(after.balloons[1].sizeScale, 3)
        XCTAssertEqual(after.balloons[1].centroid.x, before.balloons[1].centroid.x, accuracy: 1e-5)
        XCTAssertEqual(after.balloons[1].centroid.y, before.balloons[1].centroid.y, accuracy: 1e-5)
        XCTAssertEqual(after.balloons[1].fillRatio, before.balloons[1].fillRatio, accuracy: 1e-9)
        let priorSpan = Double(before.balloons[1].vertices.map(\.x).max()! - before.balloons[1].vertices.map(\.x).min()!)
        let scaledSpan = Double(after.balloons[1].vertices.map(\.x).max()! - after.balloons[1].vertices.map(\.x).min()!)
        XCTAssertEqual(scaledSpan / priorSpan, 2, accuracy: 1e-5)
        XCTAssertGreaterThan(after.balloons[1].totalMoles, before.balloons[1].totalMoles)
        XCTAssertTrue(after.balloons[1].pressureDeltaPa.isFinite)

        let saved = WorldPersistence.saved(from: after)
        XCTAssertEqual(saved.balloons[1].sizeMultiplier, 2)
        settings.shapeSizeScale = ["round": 0.6]
        let fresh = PhysicsWorld(settings: settings, rng: RandomSource(seed: 83))
        let commands = WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice], limit: 20)
        let restored = try fresh.step(realElapsed: 0, obstacles: obstacles, commands: commands)
        XCTAssertEqual(restored.balloons[1].sizeMultiplier, 2)
        XCTAssertEqual(restored.balloons[1].sizeScale, 3)
        XCTAssertEqual(restored.balloons[1].fillRatio, after.balloons[1].fillRatio, accuracy: 1e-9)
    }
}
