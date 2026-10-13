import XCTest
@testable import BalloonCore

/// 水的充放气命令正确性：被测动作一律经真实`WorldCommand`入口。少数用例的**准备阶段**
/// 直接调`gas.setMixture`造出目标初始状态（混合内容物、只有部分腔有水、气嘴腔无水），
/// 这些状态没有对应的单条产品命令；准备之后被测的仍然是真实命令。
///
/// 两种口径要分开，不能合并成一个公式：
/// - 单次充放气的mL是泵口的**环境体积**口径（Q2），气体按n = p_env·V/RT折算。
/// - 「标准充气」「完全充气」是到达**标准/极限形态**，容量取目标几何的`Region.volume(area:)`。
///   `n_goal·RT/p_env`不等于目标几何容量：`molesForEquilibrium`算的是(p_env + p_膜)·V/RT。
///
/// 气液混合时两者共用**一份**容量，用占用率n/n_goal + V_liq/V_goal表达：无水时回到原气量目标，
/// 无气时回到实际液体容量。`GasMixture.replace`（Q8等体积更换）**不是**同一条口径：
/// 它气体换水时用的是调用方传入的当前实际气体体积`currentGasVolume`，只有水换气时才用环境压强折算摩尔数。
final class LiquidCommandTests: XCTestCase {
    private static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
    private static let frame = 1.0 / 60.0

    private func assets() throws -> [BalloonMeshAsset] {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes")
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        return try names.filter { $0.hasSuffix(".balloonmesh") }.map {
            try BalloonMeshAsset.load(try Data(contentsOf: root.appendingPathComponent($0)))
        }
    }

    /// 造一只打结、静止、无漏气的球，返回世界与id。重力默认关掉：本组测的是命令记账，
    /// 不是重力下的液面分布；需要重力的用例自己打开。
    private func makeWorld(shape: BalloonShape, gravity: Bool = false,
                           configure: ((inout PhysicsSettings) -> Void)? = nil) throws -> (PhysicsWorld, BalloonID, ObstacleSnapshot) {
        var settings = PhysicsSettings()
        settings.gravity = gravity ? PhysicsConstants.standardGravity : 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        configure?(&settings)
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260919))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [Self.display], windows: [])
        for asset in try assets() {
            _ = try world.step(realElapsed: Self.frame, obstacles: obstacles, commands: [.registerMesh(asset)])
        }
        var snapshot = try world.step(realElapsed: Self.frame, obstacles: obstacles,
                                  commands: [.addBalloon(shape: shape, color: .ice, count: 1)])
        while snapshot.balloons.isEmpty {
            snapshot = try world.step(realElapsed: Self.frame, obstacles: obstacles, commands: [])
        }
        let id = try XCTUnwrap(snapshot.balloons.last?.id)
        _ = try world.step(realElapsed: Self.frame, obstacles: obstacles, commands: [.tieNozzle(id: id)])
        for _ in 0..<60 { _ = try world.step(realElapsed: Self.frame, obstacles: obstacles, commands: []) }
        return (world, id, obstacles)
    }

    private func run(_ world: PhysicsWorld, _ obstacles: ObstacleSnapshot, seconds: Double,
                     commands: [WorldCommand] = []) throws {
        var pending = commands
        for _ in 0..<max(Int((seconds * 60).rounded()), 1) {
            _ = try world.step(realElapsed: Self.frame, obstacles: obstacles, commands: pending)
            pending = []
        }
    }

    /// 环境等效体积：气体n·RT/p加上液体真实体积。
    private func equivalentVolume(_ gas: GasNetwork, env: GasEnvironment) -> Double {
        gas.totalMoles * env.rt / env.pressure + gas.totalLiquidVolume
    }

    private func env(_ world: PhysicsWorld) -> GasEnvironment { world.currentEnvironment }

    // MARK: - 单次充水

    /// 选了水的单次充气只能加水。现在`PhysicsWorld`先用`nextGas.isLiquid ? .air : nextGas`调`addPuff`
    /// 再额外`addLiquid`，所以同一次命令既加了一口空气又加了一口水。
    /// 这条失败说明「水量确实增加」不能当作充水正确，必须同时钉住气体没有被偷偷加进来。
    func testSingleWaterPuffAddsOnlyWater() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        let e = env(world)
        let molesBefore = gas.totalMoles
        let liquidBefore = gas.totalLiquidVolume
        try run(world, obstacles, seconds: 1.0, commands: [.setNextGas(species: .liquidWater),
                                                       .inflate(id: id, mode: .once, cursor: nil)])
        let puff = world.settings.singleInflateVolume
        XCTAssertEqual(gas.totalLiquidVolume - liquidBefore, puff, accuracy: puff * 0.05,
                       "单次充水应当正好加入一次充气量的水")
        XCTAssertEqual(gas.totalMoles, molesBefore, accuracy: max(molesBefore, 1) * 1e-9,
                       "选择水时不能同时加入空气")
    }

    /// 单次充水要走和充气同一条平滑（Q20：单次默认0.1 s）。现在`addLiquid`直接改`liquidVolume`，
    /// 一步到位。这条失败说明水没有进入斜坡，过渡时长设置对水无效。
    func testSingleWaterPuffFollowsPuffSmoothing() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round) { $0.singlePuffSmoothingDuration = 0.4 }
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        let liquidBefore = gas.totalLiquidVolume
        let puff = world.settings.singleInflateVolume
        try run(world, obstacles, seconds: 0.1, commands: [.setNextGas(species: .liquidWater),
                                                       .inflate(id: id, mode: .once, cursor: nil)])
        let partial = gas.totalLiquidVolume - liquidBefore
        XCTAssertGreaterThan(partial, 0, "0.1 s时应当已经进了一部分水")
        XCTAssertLessThan(partial, puff * 0.6, "0.4 s平滑下0.1 s不该把整口水都加完")
        try run(world, obstacles, seconds: 0.6)
        XCTAssertEqual(gas.totalLiquidVolume - liquidBefore, puff, accuracy: puff * 0.05, "平滑结束后应当加满一次量")
    }

    /// 「均匀」充水必须覆盖所有腔。现在`addLiquid`的`default`分支把`.uniform`也归到气嘴腔。
    /// 这条失败说明均匀充水实际只灌了一个腔。
    func testUniformWaterPuffCoversAllChambers() throws {
        let (world, id, obstacles) = try makeWorld(shape: .donut) { $0.inflatePlacement = .uniform }
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        let chambers = gas.chamberIndices
        XCTAssertGreaterThan(chambers.count, 1, "donut应当是多腔")
        let before = chambers.map { gas.mixtures[$0].liquidVolume }
        try run(world, obstacles, seconds: 1.0, commands: [.setNextGas(species: .liquidWater),
                                                       .inflate(id: id, mode: .once, cursor: nil)])
        for (k, ci) in chambers.enumerated() {
            XCTAssertGreaterThan(gas.mixtures[ci].liquidVolume - before[k], 0, "均匀充水后第\(ci)腔也应当有水")
        }
    }

    // MARK: - 单次与持续放水

    /// 纯水球的单次放气必须真的减水。现在`removePuff`只按摩尔数建斜坡，纯水`totalMoles`为0，命令无效。
    /// 这条失败就是需求里「放气」对水球完全没反应。
    func testSingleDeflateRemovesWaterFromPureWaterBalloon() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
        XCTAssertEqual(gas.totalMoles, 0, accuracy: 1e-15, "换水后应当是纯水")
        let before = gas.totalLiquidVolume
        XCTAssertGreaterThan(before, 0)
        let puff = world.settings.singleDeflateVolume
        try run(world, obstacles, seconds: 1.0, commands: [.inflate(id: id, mode: .deflateOnce, cursor: nil)])
        XCTAssertEqual(before - gas.totalLiquidVolume, puff, accuracy: puff * 0.05,
                       "单次放气应当按同一体积口径减水")
        XCTAssertGreaterThanOrEqual(gas.totalLiquidVolume, 0, "不能出现负库存")
    }

    /// 长按放气对纯水球同样必须有效（与长按充水方向对称）。
    func testHoldDeflateRemovesWaterContinuously() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
        let before = gas.totalLiquidVolume
        try run(world, obstacles, seconds: 1.0, commands: [.inflateHoldBegin(id: id, deflate: true, cursor: nil)])
        let mid = gas.totalLiquidVolume
        try run(world, obstacles, seconds: 1.0, commands: [.inflateHoldEnd])
        XCTAssertLessThan(mid, before, "长按放气1 s后水应当变少")
        XCTAssertGreaterThanOrEqual(gas.totalLiquidVolume, 0, "不能出现负库存")
    }

    /// 混合内容物的单次放气要同时扣气和水，按各自的环境等效体积比例。
    /// 现在只扣气体、扣完即停，水一滴不减。
    func testMixedContentDeflateRemovesBothByEquivalentVolume() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        let e = env(world)
        // 准备阶段直接设置mixture造一半气一半水：这个状态没有对应的单条产品命令。
        // 随后被测的单次放气仍是真实`WorldCommand`。
        try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
        let halfLiquid = gas.totalLiquidVolume * 0.5
        for ci in gas.chamberIndices {
            var mix = gas.mixtures[ci]
            let moved = mix.liquidVolume * 0.5
            mix.liquidVolume -= moved
            mix.add(species: .air, moles: e.pressure * moved / e.rt)
            gas.setMixture(mix, chamber: ci)
        }
        let gasBefore = gas.totalMoles, liquidBefore = gas.totalLiquidVolume
        XCTAssertGreaterThan(gasBefore, 0)
        XCTAssertEqual(liquidBefore, halfLiquid, accuracy: halfLiquid * 1e-6)
        let puff = world.settings.singleDeflateVolume
        try run(world, obstacles, seconds: 1.0, commands: [.inflate(id: id, mode: .deflateOnce, cursor: nil)])
        XCTAssertLessThan(gas.totalMoles, gasBefore, "混合内容物放气应当扣气体")
        XCTAssertLessThan(gas.totalLiquidVolume, liquidBefore, "混合内容物放气也应当扣液体")
        let removedGasVolume = (gasBefore - gas.totalMoles) * e.rt / e.pressure
        let removedLiquid = liquidBefore - gas.totalLiquidVolume
        XCTAssertEqual(removedGasVolume + removedLiquid, puff, accuracy: puff * 0.08,
                       "两部分之和应当等于请求的单次放气体积")
        XCTAssertEqual(removedGasVolume / removedLiquid, 1.0, accuracy: 0.25,
                       "一半气一半水时两者扣除量应当接近")
    }

    /// 「气嘴向外放气」放水时要有方向正确的反作用力，且推力来自真实排出的水质量。
    /// 现在纯水球走这条完全没有扣减，也就没有任何推力。
    func testNozzleVentDeflateOfWaterProducesThrustOpposingNozzle() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round) { $0.deflatePlacement = .nozzleVent }
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        let body = try XCTUnwrap(world.body(of: id))
        try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
        let before = gas.totalLiquidVolume
        let nz = try XCTUnwrap(body.nozzle)
        let axis = ((body.positions[nz.lipA] + body.positions[nz.lipB]) * 0.5
                    - (body.positions[nz.knotA] + body.positions[nz.knotB]) * 0.5).normalized(or: Vector2(x: 0, y: -1))
        let velocityBefore = body.centerVelocity
        try run(world, obstacles, seconds: 0.5, commands: [.inflate(id: id, mode: .deflateOnce, cursor: nil)])
        XCTAssertLessThan(gas.totalLiquidVolume, before, "向外放水应当真的减水")
        let dv = body.centerVelocity - velocityBefore
        XCTAssertLessThan(dv.dot(axis), 0, "反作用力方向应当与气嘴轴相反")
    }

    // MARK: - 大幅气量变更

    /// 选了水时的标准充气不能把纯水球变回空气，也不能把「一整份水」和「一整份气」叠起来。
    /// 现在`rampTotal`的目标只按摩尔数算，水还留着，于是总量变成两份满容量。
    func testStandardInflateWithWaterSelectedDoesNotStackTwoFullCapacities() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        let e = env(world)
        try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
        let standardEquivalent = gas.standardMoles * e.rt / e.pressure
        try run(world, obstacles, seconds: 2.0, commands: [.setNextGas(species: .liquidWater),
                                                       .inflate(id: id, mode: .toStandard, cursor: nil)])
        XCTAssertEqual(gas.totalMoles, 0, accuracy: 1e-12, "选水时标准充气不该把纯水球灌回空气")
        XCTAssertEqual(equivalentVolume(gas, env: e), standardEquivalent, accuracy: standardEquivalent * 0.1,
                       "标准充气的目标是一份标准容量，不是气一份加水一份")
    }

    /// 自动充气同样不该往纯水球里打空气。现在`autoInflateSpecies`在选水时回退成air，
    /// 且满没满只看摩尔数，于是水球会被一直打气到标准摩尔数。
    func testAutoInflateWithWaterSelectedDoesNotPumpAirIntoWaterBalloon() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
        try run(world, obstacles, seconds: 3.0, commands: [.setNextGas(species: .liquidWater),
                                                       .autoInflate(id: id, on: true)])
        XCTAssertEqual(gas.totalMoles, 0, accuracy: 1e-12, "选水时自动充气不该往水球里加空气")
    }

    /// 完全放气之后不能剩水。多腔在排空期间还有腔间液体转移，与逐腔斜坡交错，
    /// 这条钉住的是「交错之后最终仍然为空」，不预设它一定失败。
    func testFullDeflateEmptiesMultiChamberWater() throws {
        let (world, id, obstacles) = try makeWorld(shape: .donut, gravity: true)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
        XCTAssertGreaterThan(gas.totalLiquidVolume, 0)
        let standardVolume = gas.standardVolume
        try run(world, obstacles, seconds: 4.0, commands: [.inflate(id: id, mode: .toEmpty, cursor: nil)])
        XCTAssertLessThan(gas.totalLiquidVolume, standardVolume * 1e-3, "完全放气后不该剩水")
        XCTAssertLessThan(gas.totalMoles, gas.standardMoles * 1e-3, "完全放气后也不该剩气")
    }

    // MARK: - 干气路径不变

    /// 干气的单次充放气是既有正确路径，这里只确认它没有被液体改动波及。
    func testDryGasSinglePuffAndDeflateStillWork() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        let e = env(world)
        let before = gas.totalMoles
        XCTAssertEqual(gas.totalLiquidVolume, 0, accuracy: 1e-18)
        let puff = world.settings.singleInflateVolume
        try run(world, obstacles, seconds: 1.0, commands: [.inflate(id: id, mode: .once, cursor: nil)])
        XCTAssertEqual((gas.totalMoles - before) * e.rt / e.pressure, puff, accuracy: puff * 0.05)
        XCTAssertEqual(gas.totalLiquidVolume, 0, accuracy: 1e-18, "干气路径不该凭空出现液体")
        let afterPuff = gas.totalMoles
        try run(world, obstacles, seconds: 1.0, commands: [.inflate(id: id, mode: .deflateOnce, cursor: nil)])
        XCTAssertEqual((afterPuff - gas.totalMoles) * e.rt / e.pressure,
                       world.settings.singleDeflateVolume,
                       accuracy: world.settings.singleDeflateVolume * 0.05)
    }
}

extension LiquidCommandTests {
    /// 七形状跑同一串水命令的内容物烟雾验证：换水 → 放一次 → 充一次。
    /// 每一步都钉纯度（不能混进空气）、实际体积增减和不出现负库存。
    /// 表格写进本任务留档目录，路径由`BALLOON_LIQUID_CONTENTS_OUTPUT`给出，默认只打印。
    func testSevenShapesContentsAfterWaterCommands() throws {
        var rows: [String] = []
        for shape in BalloonShape.allCases.sorted(by: { $0.rawValue < $1.rawValue }) {
            let (world, id, obstacles) = try makeWorld(shape: shape)
            let gas = try XCTUnwrap(world.gasNetwork(of: id))
            let e = env(world)
            let deflate = world.settings.singleDeflateVolume
            let inflate = world.settings.singleInflateVolume

            try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
            let afterReplace = gas.totalLiquidVolume
            XCTAssertEqual(gas.totalMoles, 0, accuracy: 1e-15, "\(shape.rawValue)：等体积换水后应当是纯水")
            XCTAssertGreaterThan(afterReplace, 0, "\(shape.rawValue)：换水后应当有水")

            try run(world, obstacles, seconds: 1.0, commands: [.inflate(id: id, mode: .deflateOnce, cursor: nil)])
            let afterDeflate = gas.totalLiquidVolume
            XCTAssertEqual(afterReplace - afterDeflate, deflate, accuracy: deflate * 0.05,
                           "\(shape.rawValue)：单次放气应当按体积口径减水")
            XCTAssertEqual(gas.totalMoles, 0, accuracy: 1e-15, "\(shape.rawValue)：放水不该引入气体")

            try run(world, obstacles, seconds: 1.0, commands: [.setNextGas(species: .liquidWater),
                                                           .inflate(id: id, mode: .once, cursor: nil)])
            let afterInflate = gas.totalLiquidVolume
            XCTAssertEqual(afterInflate - afterDeflate, inflate, accuracy: inflate * 0.05,
                           "\(shape.rawValue)：单次充水应当按体积口径加水")
            XCTAssertEqual(gas.totalMoles, 0, accuracy: 1e-15, "\(shape.rawValue)：充水不该同时加入空气")
            XCTAssertGreaterThanOrEqual(gas.totalLiquidVolume, 0, "\(shape.rawValue)：不能出现负库存")

            let chambers = gas.chamberIndices.count
            rows.append("| \(shape.rawValue) | \(chambers) | \(String(format: "%.4f", afterReplace * 1000)) | "
                        + "\(String(format: "%.4f", afterDeflate * 1000)) | \(String(format: "%.4f", afterInflate * 1000)) | "
                        + "\(String(format: "%.3e", gas.totalMoles)) | "
                        + "\(String(format: "%.4f", equivalentVolume(gas, env: e) * 1000)) |")
        }
        XCTAssertEqual(rows.count, 7, "七个形状都要跑到")
        let text = "# 七形状水命令内容物\n\n"
            + "- 命令序列：`setGas(.liquidWater)` → `inflate(.deflateOnce)` → `setNextGas(.liquidWater)` + `inflate(.once)`。\n"
            + "- 单次充气量与放气量同为771.12 mL；重力关闭，隔离命令记账。\n\n"
            + "| 形状 | 腔数 | 换水后水量(L) | 放一次后(L) | 充一次后(L) | 残余气体(mol) | 环境等效总量(L) |\n"
            + "|---|---|---|---|---|---|---|\n" + rows.joined(separator: "\n") + "\n"
        if let path = ProcessInfo.processInfo.environment["BALLOON_LIQUID_CONTENTS_OUTPUT"], !path.isEmpty {
            try text.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
        }
        print(text)
    }
}

// MARK: - 合入前修正：绝对目标的容量口径与完全放气的先后含义

extension LiquidCommandTests {
    /// 某腔在目标形态下的几何容量。与`Region.molesForEquilibrium`取的是同一个目标面积
    /// A = A_defl·λ²，但这里要的是`volume(area:)`本身，不经气体状态方程。
    /// 测试自己按`Region`的公开口径算，不调用被测的新helper，免得自证。
    private func targetGeometricVolume(_ world: PhysicsWorld, _ id: BalloonID, standard: Bool) throws -> Double {
        let body = try XCTUnwrap(world.body(of: id))
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        var total = 0.0
        for ci in gas.chamberIndices {
            let region = body.regions[ci]
            let lambda = standard ? region.lambdaStd : region.maxLambdaFraction * gas.law.lambdaMax
            total += region.volume(area: region.deflatedArea * lambda * lambda)
        }
        return total
    }

    /// 把球调成欠量纯水：先等体积换水，再用真实单次放气扣掉若干口，留出补水空间。
    private func underfilledPureWater(_ world: PhysicsWorld, _ id: BalloonID, _ obstacles: ObstacleSnapshot,
                                      puffs: Int) throws {
        try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
        for _ in 0..<puffs {
            try run(world, obstacles, seconds: 0.5, commands: [.inflate(id: id, mode: .deflateOnce, cursor: nil)])
        }
    }

    /// 同一批命令里先安排慢平滑的单次充水、再完全放空。完全放空是绝对目标，
    /// 必须覆盖命令时还在斜坡里、尚未生效的那口水，否则旧充水会在清空结束后继续灌回来。
    /// 这条失败说明`rampTotal(.empty)`只看了`liquidVolume>0`的腔、没管待生效的正液体斜坡。
    func testFullDeflateCancelsPendingWaterPuff() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round) { $0.singlePuffSmoothingDuration = 2.0 }
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        try run(world, obstacles, seconds: 3.0, commands: [.setNextGas(species: .liquidWater),
                                                       .inflate(id: id, mode: .once, cursor: nil),
                                                       .inflate(id: id, mode: .toEmpty, cursor: nil)])
        let standardVolume = try targetGeometricVolume(world, id, standard: true)
        XCTAssertLessThan(gas.totalLiquidVolume, standardVolume * 1e-3, "完全放空后不该剩下尚未生效的那口水")
        XCTAssertLessThan(gas.totalMoles, gas.standardMoles * 1e-3, "完全放空后也不该剩气")
    }

    /// 完全放空之后，用户再发的新充水命令不属于被取消的那批旧斜坡，应当照常生效。
    func testWaterPuffAfterFullDeflateStillWorks() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        try run(world, obstacles, seconds: 2.0, commands: [.setGas(id: id, species: .liquidWater),
                                                       .inflate(id: id, mode: .toEmpty, cursor: nil)])
        let puff = world.settings.singleInflateVolume
        try run(world, obstacles, seconds: 1.0, commands: [.setNextGas(species: .liquidWater),
                                                       .inflate(id: id, mode: .once, cursor: nil)])
        XCTAssertEqual(gas.totalLiquidVolume, puff, accuracy: puff * 0.05, "清空之后的新充水命令应当照常生效")
    }

    /// 完全放空期间`transferLiquid`会把水搬进命令时原本没水的腔。只给当时有水的腔建清空段，
    /// 接收腔就会留下残水。这里用`setMixture`把水只放在donut的一部分腔里（准备阶段直接设置mixture，
    /// 被测动作仍是真实命令），再开重力让它往下搬。
    func testFullDeflateEmptiesChamberThatReceivesTransferredWater() throws {
        let (world, id, obstacles) = try makeWorld(shape: .donut, gravity: true)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
        // 只留一半的腔有水，另一半清空：排空期间重力会把水搬进后者
        let chambers = gas.chamberIndices
        XCTAssertGreaterThan(chambers.count, 1)
        var moved = 0.0
        for (k, ci) in chambers.enumerated() where k % 2 == 1 {
            var mix = gas.mixtures[ci]
            moved += mix.liquidVolume
            mix.liquidVolume = 0
            gas.setMixture(mix, chamber: ci)
        }
        XCTAssertGreaterThan(moved, 0, "应当确实腾空了一部分腔")
        XCTAssertGreaterThan(gas.totalLiquidVolume, 0, "另一部分腔仍应有水")
        let standardVolume = try targetGeometricVolume(world, id, standard: true)
        try run(world, obstacles, seconds: 4.0, commands: [.inflate(id: id, mode: .toEmpty, cursor: nil)])
        XCTAssertLessThan(gas.totalLiquidVolume, standardVolume * 1e-3, "排空期间收到转移水的腔也必须归零")
    }

    /// 纯水欠量时的「标准充气」要补到标准形态的几何容量。
    /// `n_std`是带膜平衡压差的气体目标摩尔数，`n_std·RT/p_env`比几何容量大出膜压那一截（标准态约4%），
    /// 这条失败说明液体目标仍在沿用气体的环境等效体积。
    func testPureWaterStandardInflateReachesStandardGeometricVolume() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        try underfilledPureWater(world, id, obstacles, puffs: 3)
        let goal = try targetGeometricVolume(world, id, standard: true)
        XCTAssertLessThan(gas.totalLiquidVolume, goal * 0.95, "应当先处于欠量状态才能测到补水")
        try run(world, obstacles, seconds: 2.5, commands: [.setNextGas(species: .liquidWater),
                                                       .inflate(id: id, mode: .toStandard, cursor: nil)])
        XCTAssertEqual(gas.totalLiquidVolume, goal, accuracy: goal * 0.01,
                       "纯水标准充气应当补到标准几何容量")
        XCTAssertEqual(gas.totalMoles, 0, accuracy: 1e-12, "不该混入空气")
    }

    /// 纯水的「完全充气」同理，取极限形态几何容量。极限压力下膜压更大，
    /// 用环境等效摩尔容量会超出一倍以上，直接越过该命令声明的极限几何。
    func testPureWaterMaxInflateReachesMaxGeometricVolume() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
        let goal = try targetGeometricVolume(world, id, standard: false)
        try run(world, obstacles, seconds: 2.5, commands: [.setNextGas(species: .liquidWater),
                                                       .inflate(id: id, mode: .toMax, cursor: nil)])
        XCTAssertEqual(gas.totalLiquidVolume, goal, accuracy: goal * 0.01,
                       "纯水完全充气应当补到极限几何容量")
        XCTAssertEqual(gas.totalMoles, 0, accuracy: 1e-12, "不该混入空气")
    }

    /// 气液混合时目标是**一份**容量：气体按目标摩尔数占比，液体按目标几何体积占比，两者相加为1。
    /// 这条失败说明两种内容物各自算了一份满容量。
    func testMixedStandardInflateSharesOneCapacity() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        // 准备阶段直接设置mixture造欠量混合：一部分水、一部分气
        try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
        let e = env(world)
        for ci in gas.chamberIndices {
            var mix = gas.mixtures[ci]
            let keep = mix.liquidVolume * 0.3
            mix.liquidVolume = keep
            mix.add(species: .air, moles: gas.standardMolesPerChamber[ci] * 0.2)
            gas.setMixture(mix, chamber: ci)
        }
        _ = e
        try run(world, obstacles, seconds: 2.5, commands: [.setNextGas(species: .air),
                                                       .inflate(id: id, mode: .toStandard, cursor: nil)])
        let goalVolume = try targetGeometricVolume(world, id, standard: true)
        let occupancy = gas.totalMoles / gas.standardMoles + gas.totalLiquidVolume / goalVolume
        XCTAssertEqual(occupancy, 1.0, accuracy: 0.02, "气液合计应当正好占满一份标准容量")
        XCTAssertGreaterThan(gas.totalLiquidVolume, 0, "原有的水不该被清掉")
        XCTAssertGreaterThan(gas.totalMoles, 0, "选的是空气，补的应当是空气")
    }

    /// 纯水欠量时的自动充气必须停在标准几何容量，不能停在带膜压的气体等效体积。
    func testAutoInflateWithWaterStopsAtStandardGeometricVolume() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        try underfilledPureWater(world, id, obstacles, puffs: 3)
        let goal = try targetGeometricVolume(world, id, standard: true)
        try run(world, obstacles, seconds: 8.0, commands: [.setNextGas(species: .liquidWater),
                                                       .autoInflate(id: id, on: true)])
        XCTAssertEqual(gas.totalLiquidVolume, goal, accuracy: goal * 0.01, "自动充水应当停在标准几何容量")
        XCTAssertEqual(gas.totalMoles, 0, accuracy: 1e-12, "不该混入空气")
    }

    /// 禁止过充时，连续单次充水同样应当停在标准几何容量。
    func testOverInflationGateWithWaterStopsAtStandardGeometricVolume() throws {
        let (world, id, obstacles) = try makeWorld(shape: .round) { $0.allowOverInflation = false }
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        try underfilledPureWater(world, id, obstacles, puffs: 3)
        let goal = try targetGeometricVolume(world, id, standard: true)
        for _ in 0..<8 {
            try run(world, obstacles, seconds: 0.4, commands: [.setNextGas(species: .liquidWater),
                                                           .inflate(id: id, mode: .once, cursor: nil)])
        }
        XCTAssertLessThanOrEqual(gas.totalLiquidVolume, goal * 1.01, "禁止过充时不该越过标准几何容量")
        XCTAssertEqual(gas.totalLiquidVolume, goal, accuracy: goal * 0.02, "应当一直补到标准几何容量为止")
    }

    /// 源码线索的最小复现：气嘴腔没水、其他腔有水、全球无气。这是重力把水从上方气嘴腔
    /// 搬到下方腔之后的真实状态。`removePuff`先只看主腔的可扣水量来选介质，
    /// 却调用会向其他腔分摊的`drawDownLiquid`，因此可能整条落空。
    func testNozzleRemoveDeflateTakesWaterFromOtherChambersWhenNozzleChamberIsDry() throws {
        let (world, id, obstacles) = try makeWorld(shape: .donut)
        let gas = try XCTUnwrap(world.gasNetwork(of: id))
        try run(world, obstacles, seconds: 1.0, commands: [.setGas(id: id, species: .liquidWater)])
        // 准备阶段直接设置mixture：把气嘴腔腾空，水留在其余腔，全球无气
        var mix = gas.mixtures[gas.nozzleChamber]
        mix.liquidVolume = 0
        gas.setMixture(mix, chamber: gas.nozzleChamber)
        let before = gas.totalLiquidVolume
        XCTAssertGreaterThan(before, 0, "其余腔仍应有水")
        XCTAssertEqual(gas.totalMoles, 0, accuracy: 1e-15, "应当是纯水")
        let puff = world.settings.singleDeflateVolume
        try run(world, obstacles, seconds: 1.0, commands: [.inflate(id: id, mode: .deflateOnce, cursor: nil)])
        XCTAssertEqual(before - gas.totalLiquidVolume, puff, accuracy: puff * 0.05,
                       "主腔无水时应当按既有语义从其余腔扣水")
    }
}
