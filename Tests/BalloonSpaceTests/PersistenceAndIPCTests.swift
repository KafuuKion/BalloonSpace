import XCTest
import BalloonCore
@testable import BalloonSpace

/// 世界持久化、IPC协议与多语言。
final class PersistenceAndIPCTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Localization.current = .zh
    }

    /// 造一个只有世界层的快照：走真实的`PhysicsWorld`，保证字段口径与运行时一致。
    private func makeWorld(_ count: Int) -> (PhysicsWorld, WorldSnapshot) {
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.gravity = 0
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 11))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: count)])
        for _ in 0..<90 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        return (world, snap)
    }

    func testWorldStateRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = WorldPersistence(directory: dir)
        let (_, snap) = makeWorld(3)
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
        var restored = fresh.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        for _ in 0..<10 { restored = fresh.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        XCTAssertEqual(restored.balloons.count, 3, "三只都应出生（每tick最多2只，10帧足够）")
        for (i, b) in restored.balloons.enumerated() {
            let want = saved.balloons[i]
            XCTAssertEqual(Double(b.centroid.x), want.x, accuracy: 0.05, "恢复的位置应与保存的接近")
            XCTAssertEqual(Double(b.centroid.y), want.y, accuracy: 0.05)
        }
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
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                          commands: [.inflate(id: id, mode: .deflateOnce, cursor: nil)])
        for _ in 0..<120 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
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
        var out = fresh.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                             commands: WorldPersistence.restoreCommands(from: saved, available: [.round],
                                                                        colors: [.ice], limit: 20))
        for _ in 0..<30 { out = fresh.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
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
        if case let .restoreBalloon(shape, _, _, _, _, _, _, _) = commands[0] {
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
        s.colors = [ColorPreset(name: "甲", red: 0.2, green: 0.3, blue: 0.4, alpha: 0.6, material: .pearl)]
        let data = try JSONEncoder().encode(s)
        var object = try JSONDecoder().decode([String: IPCValue].self, from: data)
        object["softness"] = .number(88)
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(object))
        XCTAssertEqual(back.softness, 88)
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

    func testHotkeyDisplayString() {
        // ⌘⇧ + N（虚拟键码45）
        let binding = HotkeyBinding(keyCode: 45, modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue)
        let text = HotkeyManager.displayString(binding)
        XCTAssertTrue(text.contains("⌘"), "应显示command符号：\(text)")
        XCTAssertTrue(text.contains("⇧"), "应显示shift符号：\(text)")
    }
}
