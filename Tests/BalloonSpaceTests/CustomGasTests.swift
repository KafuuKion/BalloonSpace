import XCTest
import BalloonCore
@testable import BalloonSpace

/// 自定义气体的应用层（IF-5）：设置到注册表的同步、删除判据、存档与IPC口径、旧文件兼容。
final class CustomGasTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Localization.current = .zh
        GasSpecies.registerCustomGases([])
    }

    override func tearDown() {
        // 注册表是静态的，用例之间要清干净
        GasSpecies.registerCustomGases([])
        super.tearDown()
    }

    private func tempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: 设置到核心

    /// 设置里加一种气体，核心的注册表当场就有它——菜单与IPC都读注册表，世界起没起来都一样。
    func testCustomGasReachesTheCoreRegistry() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(directory: dir)
        store.update {
            $0.customGases = [CustomGas(name: "氙气", molarMassGramsPerMole: 131.293)]
        }
        let xenon = try XCTUnwrap(GasSpecies(rawValue: "氙气"), "设置一改就该注册进核心")
        XCTAssertEqual(xenon.molarMass, 131.293e-3, accuracy: 1e-15, "界面用g/mol，物理用kg/mol")
        XCTAssertEqual(xenon.displayName, "氙气")
        XCTAssertEqual(GasSpecies.allCases.count, 6)

        let p = store.physicsSettings
        XCTAssertEqual(p.customGases.map { $0.id }, ["氙气"])
        XCTAssertEqual(p.customGases[0].molarMass, 131.293e-3, accuracy: 1e-15)
    }

    /// 摩尔质量覆盖表只装内置五种：自定义气体的值在`customGases`里，两边都写会互相盖。
    func testOverrideTableOnlyCarriesBuiltIns() {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SettingsStore(directory: dir)
        store.update {
            $0.gasMolarMassGramsPerMole = ["helium": 8.0, "氙气": 1.0]
            $0.customGases = [CustomGas(name: "氙气", molarMassGramsPerMole: 131.293)]
        }
        let p = store.physicsSettings
        XCTAssertEqual(p.gasMolarMass["helium"] ?? 0, 8.0e-3, accuracy: 1e-15)
        XCTAssertNil(p.gasMolarMass["氙气"], "自定义气体不走覆盖表")
    }

    /// 设置窗口新增气体时名字自动避开已有的。
    func testAddCustomGasPicksAFreeName() {
        var s = AppSettings()
        s.addCustomGas()
        s.addCustomGas()
        XCTAssertEqual(s.customGases.count, 2)
        XCTAssertNotEqual(s.customGases[0].name, s.customGases[1].name)
        XCTAssertNil(s.customGasNameIssue(at: 0))
        XCTAssertNil(s.customGasNameIssue(at: 1))
    }

    // MARK: 删除判据（编排者口径：禁止删除仍被使用的气体）

    func testDeletingAGasInUseIsRejected() {
        var s = AppSettings()
        s.customGases = [CustomGas(name: "氙气", molarMassGramsPerMole: 131.293)]
        XCTAssertNotNil(s.customGasBlockingReason(at: 0, inUse: ["氙气"]))
        XCTAssertNotNil(s.removeCustomGas(at: 0, inUse: ["氙气"]), "应当返回拒绝的理由")
        XCTAssertEqual(s.customGases.count, 1, "还被气球装着，不许删")
        XCTAssertNil(s.removeCustomGas(at: 0, inUse: ["helium"]), "没人用了就能删")
        XCTAssertTrue(s.customGases.isEmpty)
    }

    /// 被选作环境介质的气体同样不许删，否则环境密度会指向一个查不到定义的名字。
    func testDeletingTheAmbientMediumIsRejected() throws {
        var s = AppSettings()
        s.customGases = [CustomGas(name: "氙气", molarMassGramsPerMole: 131.293)]
        GasSpecies.registerCustomGases(s.customGases.map { $0.definition })
        s.ambientMedium = try XCTUnwrap(GasSpecies(rawValue: "氙气"))
        XCTAssertNotNil(s.removeCustomGas(at: 0, inUse: []))
        XCTAssertEqual(s.customGases.count, 1)
    }

    func testNameIssues() {
        var s = AppSettings()
        s.customGases = [CustomGas(name: "  ", molarMassGramsPerMole: 10),
                         CustomGas(name: "air", molarMassGramsPerMole: 10),
                         CustomGas(name: "氙气", molarMassGramsPerMole: 10),
                         CustomGas(name: "氙气", molarMassGramsPerMole: 20)]
        XCTAssertNotNil(s.customGasNameIssue(at: 0), "空名字")
        XCTAssertNotNil(s.customGasNameIssue(at: 1), "与内置重名")
        XCTAssertNotNil(s.customGasNameIssue(at: 2), "与另一条重名")
        XCTAssertNotNil(s.customGasNameIssue(at: 3))
        // 名字不合法的行不会被`clamped()`悄悄删掉（否则用户改名改到一半那一行就没了）
        s = s.clamped()
        XCTAssertEqual(s.customGases.count, 4)
    }

    func testClampingKeepsRowsAndFixesNumbers() {
        var s = AppSettings()
        s.customGases = [CustomGas(name: String(repeating: "长", count: 80),
                                   molarMassGramsPerMole: .nan, hasColorTag: true, red: 5, green: -1, blue: 0.5)]
        s = s.clamped()
        XCTAssertEqual(s.customGases[0].name.count, 40)
        XCTAssertEqual(s.customGases[0].molarMassGramsPerMole, 28.97, accuracy: 1e-12)
        XCTAssertEqual(s.customGases[0].red, 1, accuracy: 1e-12)
        XCTAssertEqual(s.customGases[0].green, 0, accuracy: 1e-12)
    }

    // MARK: 存档与IPC

    /// 存档往返：存的是名字，读回来还是同一种气体；这次启动没注册的名字容缺退到空气。
    func testWorldStateRoundTripWithACustomGas() throws {
        GasSpecies.registerCustomGases([GasDefinition(id: "氙气", name: "氙气", molarMass: 131.293e-3)])
        let xenon = try XCTUnwrap(GasSpecies(rawValue: "氙气"))
        let saved = WorldPersistence.SavedWorld(
            savedAt: Date(),
            balloons: [WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 0.5, y: 0.5, fill: 1,
                                                     species: xenon, tied: true, autoInflating: false,
                                                     layer: "normal")],
            connections: [])
        let data = try JSONEncoder().encode(saved)
        XCTAssertTrue(String(data: data, encoding: .utf8)!.contains("氙气"), "存的就是名字本身")
        let back = try JSONDecoder().decode(WorldPersistence.SavedWorld.self, from: data)
        XCTAssertEqual(back.balloons[0].species, xenon)

        let commands = WorldPersistence.restoreCommands(from: back, available: [.round], colors: [.ice], limit: 10)
        guard case let .restoreBalloon(_, _, _, _, species, _, _, _, _, _, _, _, _, _, _, _, _, _) = commands[0] else {
            return XCTFail("应当是restoreBalloon")
        }
        XCTAssertEqual(species, xenon)

        // 用户把这种气体删了之后再读同一份存档：退到空气，气球不丢
        GasSpecies.registerCustomGases([])
        let after = WorldPersistence.restoreCommands(from: back, available: [.round], colors: [.ice], limit: 10)
        guard case let .restoreBalloon(_, _, _, _, fallback, _, _, _, _, _, _, _, _, _, _, _, _, _) = after[0] else {
            return XCTFail("应当是restoreBalloon")
        }
        XCTAssertEqual(fallback, .air, "未注册的气体名容缺退到空气")
    }

    /// `balloonctl gas --species <自定义名>`的往返。
    ///
    /// IPC的实现挂在`AppDelegate`上（要真实的窗口与世界线程才起得来），这里走的是它用的那两句：
    /// 入口把`species`参数按`GasSpecies(rawValue:)`解析，出口把`dominantSpecies.rawValue`报回去。
    func testIPCGasCommandAcceptsACustomName() throws {
        GasSpecies.registerCustomGases([GasDefinition(id: "氙气", name: "氙气", molarMass: 131.293e-3)])
        let args: [String: IPCValue] = ["species": .string("氙气")]
        let name = try XCTUnwrap(args["species"]?.stringValue)
        let species = try XCTUnwrap(GasSpecies(rawValue: name), "注册过的名字IPC要认")
        XCTAssertNil(GasSpecies(rawValue: "没这种气"), "没注册的名字要被挡回去")

        var s = PhysicsSettings()
        s.gravity = 0
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.customGases = [GasDefinition(id: "氙气", name: "氙气", molarMass: 131.293e-3)]
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 9))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                          commands: [.setGas(id: snap.balloons[0].id, species: species)])
        for _ in 0..<30 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        // `list`应答里的"gas"字段就是这个
        XCTAssertEqual(snap.balloons[0].dominantSpecies.rawValue, "氙气")
        XCTAssertEqual(Set(snap.gasSpeciesInUse.map { $0.rawValue }), ["氙气"])
    }

    // MARK: 旧文件

    /// 旧设置文件（没有`customGases`键、气体名只有内置的）读进来逐字段与默认值一致。
    func testLegacySettingsFileIsUnchanged() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let legacy = """
        {"schemaVersion": \(AppSettings.currentSchemaVersion), "softness": 33, \
        "ambientMedium": "helium", "gasMolarMassGramsPerMole": {"helium": 8.0}, \
        "defaultBalloonSizePercent": 8.4}
        """
        try Data(legacy.utf8).write(to: dir.appendingPathComponent("settings.json"))
        let store = SettingsStore(directory: dir)
        let s = store.settings

        var expected = AppSettings()
        expected.schemaVersion = AppSettings.currentSchemaVersion
        expected.softness = 33
        expected.ambientMedium = .helium
        expected.gasMolarMassGramsPerMole = ["helium": 8.0]
        expected.defaultBalloonSizePercent = 8.4
        XCTAssertEqual(s, expected.clamped(), "旧配置逐字段不变，只多出一个空的customGases")
        XCTAssertTrue(s.customGases.isEmpty)
        XCTAssertEqual(store.physicsSettings.gasMolarMass["helium"] ?? 0, 8.0e-3, accuracy: 1e-15)
        XCTAssertEqual(store.physicsSettings.ambientMedium, .helium)
    }

    /// 旧存档（只有内置气体名）读进来逐字段不变。
    func testLegacyWorldFileIsUnchanged() throws {
        let legacy = """
        {"version": 1, "savedAt": 780000000, "connections": [], "balloons": [\
        {"shape": "round", "color": {"key": "ice", "red": 0.1, "green": 0.2, "blue": 0.3, "alpha": 1}, \
        "x": 0.25, "y": 0.75, "fill": 0.5, "species": "helium", "tied": true, \
        "autoInflating": false, "layer": "normal"}]}
        """
        let saved = try JSONDecoder().decode(WorldPersistence.SavedWorld.self, from: Data(legacy.utf8))
        XCTAssertEqual(saved.balloons.count, 1)
        let b = saved.balloons[0]
        XCTAssertEqual(b.shape, "round")
        XCTAssertEqual(b.species, .helium)
        XCTAssertEqual(b.x, 0.25, accuracy: 1e-12)
        XCTAssertEqual(b.y, 0.75, accuracy: 1e-12)
        XCTAssertEqual(b.fill, 0.5, accuracy: 1e-12)
        XCTAssertTrue(b.tied)
        XCTAssertFalse(b.autoInflating)
        XCTAssertEqual(b.layer, "normal")
        XCTAssertNil(b.decor)
        let commands = WorldPersistence.restoreCommands(from: saved, available: [.round], colors: [.ice], limit: 10)
        guard case let .restoreBalloon(shape, _, position, fill, species, tied, auto, layer, _, _, _, _, _, _, _, _, _, _) = commands[0] else {
            return XCTFail("应当是restoreBalloon")
        }
        XCTAssertEqual(shape, .round)
        XCTAssertEqual(species, .helium)
        XCTAssertEqual(position.x, 0.25, accuracy: 1e-12)
        XCTAssertEqual(fill, 0.5, accuracy: 1e-12)
        XCTAssertTrue(tied)
        XCTAssertFalse(auto)
        XCTAssertEqual(layer, .normal)
    }
}
