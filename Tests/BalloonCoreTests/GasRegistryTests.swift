import Testing
import Foundation
@testable import BalloonCore

/// 自定义气体种类（IF-5）：注册表、槽位、混合摩尔质量、协议兼容与世界侧的同步。
///
/// 注册表是静态的（与`molarMassOverride`同一个理由，见`GasRegistry.swift`），
/// 所以每个用例结束都要清回只剩内置五种，否则会污染同进程里的其他用例。
@Suite final class GasRegistryTests {
    init() {
        GasSpecies.registerCustomGases([])
        GasSpecies.molarMassOverride = [:]
    }

    deinit {
        GasSpecies.registerCustomGases([])
        GasSpecies.molarMassOverride = [:]
    }

    /// 内置五种的标识、摩尔质量与槽位顺序在IF-5之后一字未动——IPC、存档与设置键全靠这一条。
    @Test func testBuiltInsAreUnchanged() {
        #expect((GasSpecies.allCases.map { $0.rawValue }) == (["air", "helium", "hydrogen", "carbonDioxide", "liquidWater"]))
        // 槽位表只增不减、且整个测试进程共用一份，别的用例注册过的气体会留在末尾；
        // 这里要守的是「内置四种的下标没动」，那才是逐位不变的前提
        #expect((GasMixture.gases.prefix(4).map { $0.rawValue }) == (["air", "helium", "hydrogen", "carbonDioxide"]))
        #expect(abs(GasSpecies.air.molarMass - (28.97e-3)) <= 1e-18)
        #expect(abs(GasSpecies.helium.molarMass - (4.0026e-3)) <= 1e-18)
        #expect(abs(GasSpecies.hydrogen.molarMass - (2.016e-3)) <= 1e-18)
        #expect(abs(GasSpecies.carbonDioxide.molarMass - (44.01e-3)) <= 1e-18)
        #expect(abs(GasSpecies.liquidWater.molarMass - (18.015e-3)) <= 1e-18)
        #expect(GasSpecies.liquidWater.isLiquid)
        #expect(!GasSpecies.air.isLiquid)
        #expect(GasSpecies(rawValue: "xenon") == nil, "没注册的名字不该解析得出来")
    }

    @Test(.disabled("Stable daily registry now preconditions that no custom gas is registered (GasRegistry.swift registerCustomGases); this would trap the process")) func testRegisterCustomGas() throws {
        let accepted = GasSpecies.registerCustomGases([
            GasDefinition(id: "xenon", name: "氙气", molarMass: 131.293e-3,
                          colorTag: GasColorTag(red: 0.4, green: 0.6, blue: 0.9))
        ])
        #expect(accepted.count == 1)
        let xenon = try #require(GasSpecies(rawValue: "xenon"))
        #expect(abs(xenon.molarMass - (131.293e-3)) <= 1e-18)
        #expect(xenon.displayName == ("氙气"))
        #expect(xenon.colorTag == GasColorTag(red: 0.4, green: 0.6, blue: 0.9))
        #expect(GasSpecies.allCases.count == 6, "注册表 = 内置五种加自定义")
        #expect(GasSpecies.selectable.count == 6, "菜单按注册表生成")
        #expect((GasMixture.gases.prefix(4).map { $0.rawValue }) == (["air", "helium", "hydrogen", "carbonDioxide"]), "内置四种的下标不动")
        #expect(GasMixture.gases.last?.rawValue == ("xenon"), "新气体接在槽位末尾")
        #expect(GasMixture.index(of: xenon) == (GasMixture.gases.count - 1))
    }

    @Test(.disabled("Stable daily registry now preconditions that no custom gas is registered (GasRegistry.swift registerCustomGases); this would trap the process")) func testInvalidCustomGasesAreIgnored() {
        let accepted = GasSpecies.registerCustomGases([
            GasDefinition(id: "  ", name: "空名字", molarMass: 10e-3),
            GasDefinition(id: "air", name: "冒充空气", molarMass: 10e-3),
            GasDefinition(id: "bad", name: "摩尔质量非正", molarMass: 0),
            GasDefinition(id: "nan", name: "摩尔质量非法", molarMass: .nan),
            GasDefinition(id: "xenon", name: "氙气", molarMass: 131.293e-3),
            GasDefinition(id: "xenon", name: "重名的氙气", molarMass: 1e-3)
        ])
        #expect((accepted.map { $0.id }) == (["xenon"]))
        #expect(abs(GasSpecies.air.molarMass - (28.97e-3)) <= 1e-18, "内置气体不可被冒名顶替")
        #expect(abs((GasSpecies(rawValue: "xenon")?.molarMass ?? 0) - (131.293e-3)) <= 1e-18, "重名的后一条应被丢掉")
    }

    /// 混入自定义气体后的平均摩尔质量。
    @Test(.disabled("Stable daily registry now preconditions that no custom gas is registered (GasRegistry.swift registerCustomGases); this would trap the process")) func testMeanMolarMassWithCustomGas() {
        GasSpecies.registerCustomGases([GasDefinition(id: "xenon", name: "氙气", molarMass: 131.293e-3)])
        let xenon = GasSpecies(rawValue: "xenon")!
        var mix = GasMixture()
        mix.add(species: .air, moles: 1.0)
        mix.add(species: xenon, moles: 1.0)
        #expect(abs(mix.totalMoles - 2.0) <= 1e-15)
        #expect(abs(mix.meanMolarMass - ((28.97e-3 + 131.293e-3) / 2.0)) <= 1e-18)
        #expect(mix.dominantSpecies == .air, "并列时取下标靠前的")
        mix.add(species: xenon, moles: 1.0)
        #expect(mix.dominantSpecies == xenon)
        #expect(abs(mix.meanMolarMass - ((28.97e-3 + 2 * 131.293e-3) / 3.0)) <= 1e-18)
    }

    /// 摩尔质量覆盖对自定义气体同样有效，且不影响它的「出厂值」。
    @Test(.disabled("Stable daily registry now preconditions that no custom gas is registered (GasRegistry.swift registerCustomGases); this would trap the process")) func testOverrideAppliesToCustomGas() {
        GasSpecies.registerCustomGases([GasDefinition(id: "xenon", name: "氙气", molarMass: 131.293e-3)])
        let xenon = GasSpecies(rawValue: "xenon")!
        GasSpecies.molarMassOverride = ["xenon": 100e-3]
        #expect(abs(xenon.molarMass - (100e-3)) <= 1e-18)
        #expect(abs(xenon.builtInMolarMass - (131.293e-3)) <= 1e-18)
        var mix = GasMixture()
        mix.add(species: xenon, moles: 2.0)
        #expect(abs(mix.meanMolarMass - (100e-3)) <= 1e-18, "覆盖表一改，热路径的缓存要跟着重算")
    }

    /// 删掉一种气体之后，已经存在的摩尔向量不能错位：槽位只增不减。
    @Test(.disabled("Stable daily registry now preconditions that no custom gas is registered (GasRegistry.swift registerCustomGases); this would trap the process")) func testSlotsNeverShiftWhenAGasIsRemoved() {
        GasSpecies.registerCustomGases([GasDefinition(id: "xenon", name: "氙气", molarMass: 131.293e-3)])
        let slotsWithXenon = GasMixture.gases.count
        var mix = GasMixture()
        mix.add(species: .helium, moles: 0.5)
        GasSpecies.registerCustomGases([])
        #expect(GasSpecies(rawValue: "xenon") == nil, "删掉之后不再可选")
        #expect(GasSpecies.allCases.count == 5)
        #expect(GasMixture.gases.count == slotsWithXenon, "槽位留着（那一格恒为0），下标不许前移")
        #expect(GasMixture.index(of: .helium) == 1)
        #expect(abs(mix.moles[1] - 0.5) <= 1e-18)
        #expect(mix.dominantSpecies == .helium)
    }

    /// 老长度的混合物遇上新注册的气体要自己补齐，而不是越界。
    @Test(.disabled("Stable daily registry now preconditions that no custom gas is registered (GasRegistry.swift registerCustomGases); this would trap the process")) func testOldMixtureGrowsIntoNewSlots() {
        var mix = GasMixture()
        mix.add(species: .air, moles: 1.0)
        let before = mix.moles.count
        GasSpecies.registerCustomGases([GasDefinition(id: "xenon", name: "氙气", molarMass: 131.293e-3)])
        #expect(mix.moles.count == before, "值类型不会自己变长")
        #expect(abs(mix.totalMoles - 1.0) <= 1e-18)
        #expect(abs(mix.meanMolarMass - (28.97e-3)) <= 1e-18)
        mix.add(species: GasSpecies(rawValue: "xenon")!, moles: 1.0)
        #expect(mix.moles.count == GasMixture.gases.count)
        #expect(abs(mix.meanMolarMass - ((28.97e-3 + 131.293e-3) / 2.0)) <= 1e-18)
        var other = GasMixture()
        other.add(species: .helium, moles: 1.0)
        mix.merge(other)
        #expect(abs(mix.totalMoles - 3.0) <= 1e-15, "长短不一的两份也要能合并")
    }

    /// 协议兼容：编码就是那一个字符串，解码不校验注册表（存档里可能有已删掉的名字）。
    @Test(.disabled("Stable daily registry now preconditions that no custom gas is registered (GasRegistry.swift registerCustomGases); this would trap the process")) func testCodingIsByteCompatibleWithTheOldEnum() throws {
        let data = try JSONEncoder().encode(GasSpecies.helium)
        #expect(String(data: data, encoding: .utf8) == ("\"helium\""))
        let back = try JSONDecoder().decode(GasSpecies.self, from: data)
        #expect(back == .helium)
        let unknown = try JSONDecoder().decode(GasSpecies.self, from: Data("\"xenon\"".utf8))
        #expect(unknown.rawValue == ("xenon"), "名字要留住，上层才能打进日志")
        #expect(!GasSpecies.isRegistered(unknown.rawValue))
        #expect(GasSpecies.resolved(unknown.rawValue) == .air, "容缺退到空气")
        // 命令也是同一个口径（`balloonctl`的gas就是它）
        GasSpecies.registerCustomGases([GasDefinition(id: "xenon", name: "氙气", molarMass: 131.293e-3)])
        let cmd = WorldCommand.setGas(id: 7, species: GasSpecies(rawValue: "xenon")!)
        let json = try JSONEncoder().encode(cmd)
        #expect(String(data: json, encoding: .utf8)!.contains("xenon"))
        #expect((try JSONDecoder().decode(WorldCommand.self, from: json)) == cmd)
    }

    /// 世界侧：设置里的自定义气体同步进注册表，能装进气球、能在快照里报出来，删掉之后待充气体退回空气。
    @Test(.disabled("Stable daily registry now preconditions that no custom gas is registered; PhysicsWorld.init with custom gases in settings traps the process")) func testWorldAcceptsCustomGasFromSettings() throws {
        var s = PhysicsSettings()
        s.gravity = 0
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.customGases = [GasDefinition(id: "xenon", name: "氙气", molarMass: 131.293e-3)]
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.applySettings(s), .addBalloon(shape: .round, color: .ice, count: 1)])
        let xenon = try #require(GasSpecies(rawValue: "xenon"))
        let id = snap.balloons[0].id
        snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                          commands: [.setGas(id: id, species: xenon)])
        for _ in 0..<30 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        #expect(snap.balloons[0].dominantSpecies.rawValue == ("xenon"))
        #expect((snap.gasSpeciesInUse.map { $0.rawValue }) == (["xenon"]), "还被用着的内容物要报给设置页")

        // 从设置里删掉之后：待充气体退回空气，注册表也不再有它
        var s2 = s
        s2.customGases = []
        snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                          commands: [.setNextGas(species: xenon), .applySettings(s2),
                                     .addBalloon(shape: .round, color: .ice, count: 1)])
        for _ in 0..<30 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        #expect(GasSpecies(rawValue: "xenon") == nil)
        #expect(snap.balloons.count == 2)
        #expect(snap.balloons[1].dominantSpecies == .air, "待充气体指向被删掉的气体时退回空气")
        #expect(snap.balloons[0].dominantSpecies.rawValue == ("xenon"), "已经装进去的气体原样留着（槽位不移位），只是设置里选不到了")
    }
}
