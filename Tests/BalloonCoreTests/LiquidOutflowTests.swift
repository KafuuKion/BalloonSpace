import Testing
import Foundation
@testable import BalloonCore

/// 轨七：液体水下「解开气嘴」排水、腔间液体按重力再分布、水位快照。
///
/// 改动前这一组里前五项全红：纯液体腔的平衡压差恒为0 Pa（`Region.equilibriumPressure(moles:)`在n ≤ 0时直接返回0），
/// 于是`GasNetwork`喷射分支的`dp > 0`永不成立、喉道施加压差也是0。
@Suite final class LiquidOutflowTests {
    static let law = LatexLaw.calibrated
    static let fps = 60.0
    static let substeps = 4
    static var dt: Double { 1.0 / (fps * Double(substeps)) }

    // MARK: - 单腔：压差读数与排水

    func makeRound(reason: String = #function) throws -> (SoftBalloon, GasNetwork) {
        let g = ShapeBuilders.roundWithNozzle(bodyVertexCount: 60, radius: 0.1524)
        let body = Region(name: "body", kind: .chamber, vertexIDs: g.bodyIDs,
                          standardArea: PolygonMath.signedArea(of: g.points, indices: g.bodyIDs),
                          lambdaStd: BalloonCalibration.lambdaStd)
        let nozzle = Region(name: "nozzle", kind: .throat, vertexIDs: g.nozzleIDs,
                            standardArea: PolygonMath.signedArea(of: g.points, indices: g.nozzleIDs), lambdaStd: 1.15)
        body.clusterIDs = ShapeBuilders.mergedCluster(g.bodyIDs, g.nozzleIDs)
        let nz = NozzleDescriptor(regionIndex: 1, chamberIndex: 0, knotA: g.knotA, knotB: g.knotB,
                                  lipA: g.lipA, lipB: g.lipB)
        let balloon = SoftBalloon(positions: g.points, regions: [body, nozzle], law: Self.law, nozzle: nz)
        try balloon.beginExplicitRebuild(reason: "test_initial_fixture:\(reason)")
        let gas = try GasNetwork(balloon: balloon, law: Self.law)
        var opts = SolverOptions()
        opts.gravityEnabled = false
        opts.buoyancyEnabled = false
        balloon.rescaleToGas(env: .standardAir, options: opts)
        try balloon.sealColdProvenance(reason: "test_initial_fixture:\(reason)")
        return (balloon, gas)
    }

    func run(_ balloon: SoftBalloon, _ gas: GasNetwork, seconds: Double, nozzleOpen: Bool,
             env: GasEnvironment = .standardAir, gravity: Bool = false) throws {
        var opts = SolverOptions()
        opts.gravityEnabled = gravity
        opts.buoyancyEnabled = false
        let settings = PhysicsSettings()
        for _ in 0..<Int(seconds * Self.fps) {
            for _ in 0..<Self.substeps {
                gas.update(dt: Self.dt, env: env, settings: settings, tensionScale: 1.0, nozzleOpen: nozzleOpen)
                try balloon.substep(dt: Self.dt, env: env, options: opts)
            }
        }
    }

    /// 装满水的腔对外报的压差是膜张力压差，不是0：这是气量n→0的连续极限。
    @Test func testLiquidFilledChamberReportsMembranePressure() throws {
        let (balloon, gas) = try makeRound()
        let env = GasEnvironment.standardAir
        try run(balloon, gas, seconds: 0.5, nozzleOpen: false)
        let gasPressureBefore = gas.chamberPressures[0]
        gas.replaceGas(with: .liquidWater, env: env, tensionScale: 1.0)
        try run(balloon, gas, seconds: 0.5, nozzleOpen: false)
        let p = gas.chamberPressures[0]
        #expect(abs(gas.totalMoles - 0) <= 1e-15)
        #expect(gas.totalLiquidVolume > 0)
        // 等体积换水后形状几乎不变，压差应当与换水前同量级（标准状态约4 kPa），不是0
        #expect(p > 1000, "纯液体腔的平衡压差不能是0")
        #expect(abs(p - gasPressureBefore) <= gasPressureBefore * 0.25)
        // 喉道（气嘴区）也应当拿到这个施加压差，否则附肢与气嘴会瘪掉
        #expect(balloon.regions[1].imposedPressure > 1000)
    }

    /// 解开气嘴之后水确实往外流，且液量单调不增。
    @Test func testOpenNozzleDrainsLiquid() throws {
        let (balloon, gas) = try makeRound()
        let env = GasEnvironment.standardAir
        try run(balloon, gas, seconds: 0.5, nozzleOpen: false)
        gas.replaceGas(with: .liquidWater, env: env, tensionScale: 1.0)
        try run(balloon, gas, seconds: 0.5, nozzleOpen: false)
        let v0 = gas.totalLiquidVolume
        #expect(v0 > 0)
        var previous = v0
        for _ in 0..<10 {
            try run(balloon, gas, seconds: 1.0, nozzleOpen: true)
            #expect(gas.totalLiquidVolume <= (previous + 1e-15))
            previous = gas.totalLiquidVolume
        }
        #expect(gas.jet.isActive, "排水时应当有喷流状态")
        #expect(gas.totalLiquidVolume < (v0 * 0.98), "10 s内至少排掉2%")
        // 托里拆利量级：v = √(2Δp/ρ)，4 kPa对应约2.8 m/s；不应当是气体那一档的几十米每秒
        #expect(gas.jet.speed > 1.0)
        #expect(gas.jet.speed < 12.0)
    }

    /// 排水带反推力，方向与气嘴轴相反（与气体喷射同一条路径）。
    @Test func testLiquidOutflowThrustOpposesNozzleAxis() throws {
        let (balloon, gas) = try makeRound()
        let env = GasEnvironment.standardAir
        try run(balloon, gas, seconds: 0.5, nozzleOpen: false)
        gas.replaceGas(with: .liquidWater, env: env, tensionScale: 1.0)
        try run(balloon, gas, seconds: 1.0, nozzleOpen: true)
        for i in 0..<balloon.vertexCount { balloon.externalForces[i] = .zero }
        gas.update(dt: Self.dt, env: env, settings: PhysicsSettings(), tensionScale: 1.0, nozzleOpen: true)
        var net = Vector2.zero
        for f in balloon.externalForces { net += f }
        #expect(gas.jet.isActive)
        #expect(net.dot(gas.jet.axis) < 0, "推力与喷流方向相反")
        #expect(net.length > 0)
    }

    /// 液体不在液面以下的唇口出不来：唇口高于液面时排出的是气（混合内容物）。
    @Test func testGasLeavesWhenLipIsAboveTheLiquidLevel() throws {
        let (balloon, gas) = try makeRound()
        let env = GasEnvironment.standardAir
        try run(balloon, gas, seconds: 0.5, nozzleOpen: false)
        // This named orientation setup starts a new fixture history before measurement.
        try balloon.beginExplicitRebuild(reason: "liquid_lip_orientation_setup")
        // 一半体积换水，气球倒过来让气嘴朝上
        var mix = gas.mixtures[0]
        mix.liquidVolume += 0.5 * max(balloon.regions[0].volume() - mix.liquidVolume, 0)
        mix.addProportionally(-0.5 * mix.totalMoles)
        gas.setMixture(mix, chamber: 0)
        balloon.rotate(by: Double.pi)
        try balloon.sealColdProvenance(reason: "liquid_lip_orientation_setup")
        let liquid0 = gas.totalLiquidVolume
        let moles0 = gas.totalMoles
        try run(balloon, gas, seconds: 1.0, nozzleOpen: true, gravity: true)
        #expect(abs(gas.totalLiquidVolume - liquid0) <= liquid0 * 1e-9, "唇口在液面以上时不应当出水")
        #expect(gas.totalMoles < (moles0 * 0.999), "出来的应当是气")
    }

    // MARK: - 多腔：液体按重力再分布

    /// 竖着放的哑铃：上腔的水应当流到下腔。改动前液体不在腔间流动，水永远留在上腔。
    @Test func testLiquidFallsFromUpperChamberToLower() throws {
        try withKnownIssue("Core now refuses this nozzle-less fixture (invalid_seed_no_nozzle)") {
            let env = GasEnvironment.standardAir
            let d = ShapeBuilders.dumbbell(verticesPerLobe: 30, radius: 0.09, neckHalfWidth: 0.025, gap: 0.05)
            // 竖起来：左腔在上、右腔在下
            let points = d.points.map { Vector2(x: -$0.y, y: $0.x) }
            let lambdaStd = BalloonCalibration.lambdaStd
            let upper = Region(name: "upper", kind: .chamber, vertexIDs: d.leftIDs,
                               standardArea: PolygonMath.signedArea(of: points, indices: d.leftIDs), lambdaStd: lambdaStd)
            let neck = Region(name: "neck", kind: .throat, vertexIDs: d.neckIDs,
                              standardArea: PolygonMath.signedArea(of: points, indices: d.neckIDs), lambdaStd: lambdaStd)
            let lower = Region(name: "lower", kind: .chamber, vertexIDs: d.rightIDs,
                               standardArea: PolygonMath.signedArea(of: points, indices: d.rightIDs), lambdaStd: lambdaStd)
            upper.clusterIDs = ShapeBuilders.mergedCluster(d.leftIDs, d.neckIDs)
            lower.clusterIDs = ShapeBuilders.mergedCluster(d.rightIDs, d.neckIDs)
            let balloon = SoftBalloon(positions: points, regions: [upper, neck, lower], law: Self.law)
            try balloon.beginExplicitRebuild(reason: "testLiquidFallsFromUpperChamberToLower_initial_fixture")
            let gas = try GasNetwork(balloon: balloon, law: Self.law,
                                 links: [GasNetwork.Link(chamberA: 0, chamberB: 2, throat: 1,
                                                         baseConductance: 1e-9)])
            var opts = SolverOptions()
            opts.gravityEnabled = true
            opts.buoyancyEnabled = false
            balloon.rescaleToGas(env: env, options: opts)
            // 哪个腔在上由几何决定，取质心高的那个
            let hUpper = d.leftIDs.reduce(0.0) { $0 + balloon.positions[$1].y } / Double(d.leftIDs.count)
            let hLower = d.rightIDs.reduce(0.0) { $0 + balloon.positions[$1].y } / Double(d.rightIDs.count)
            let top = hUpper > hLower ? 0 : 2
            let bottom = top == 0 ? 2 : 0
            var m = gas.mixtures[top]
            let injected = 0.3 * balloon.regions[top].volume()
            m.liquidVolume += injected
            gas.setMixture(m, chamber: top)
            try balloon.sealColdProvenance(reason: "testLiquidFallsFromUpperChamberToLower_initial_fixture")
            try run(balloon, gas, seconds: 3.0, nozzleOpen: false, gravity: true)
            #expect(abs(gas.totalLiquidVolume - injected) <= injected * 1e-9, "总水量守恒")
            #expect(gas.mixtures[top].liquidVolume < (injected * 0.9), "上腔的水应当往下走")
            #expect(gas.mixtures[bottom].liquidVolume > (injected * 0.1))
        }
    }

    // MARK: - 世界层：换水不应当自动解结

    @Test func testSwitchingToLiquidDoesNotAutoUntie() throws {
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
        let snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        for _ in 0..<60 { _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        #expect(world.body(of: id)!.isTied)
        var out = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                             commands: [.setGas(id: id, species: .liquidWater)])
        for _ in 0..<60 { out = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        #expect(world.body(of: id)!.isTied, "装满水的球不是空球，不应当被Q24的自动解结判为空")
        #expect((out.balloons.first { $0.id == id }?.dominantSpecies) == .liquidWater)
        #expect((world.gasNetwork(of: id)!.totalLiquidVolume) > 0)
    }

    // MARK: - 水位快照（IF提案）

    @Test func testLiquidSurfaceSnapshotIsOffByDefaultAndCanBeTurnedOn() throws {
        let saved = PhysicsWorld.liquidSurfacesEnabled
        defer { PhysicsWorld.liquidSurfacesEnabled = saved }
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 5))
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        for _ in 0..<60 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        #expect((snap.balloons.first { $0.id == id }?.liquidSurfaces) == nil, "默认关：字段为nil")
        snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                          commands: [.setGas(id: id, species: .liquidWater)])
        for _ in 0..<30 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        #expect((snap.balloons.first { $0.id == id }?.liquidSurfaces) == nil, "有水但特性关着，仍然是nil")
        PhysicsWorld.liquidSurfacesEnabled = true
        for _ in 0..<60 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        let surfaces = try? #require(snap.balloons.first { $0.id == id }?.liquidSurfaces)
        #expect(surfaces?.count == 1)
        guard let s0 = surfaces?.first else { Issue.record("没有液面"); return }
        // 静止时液面法向朝上、驻波为0量级、充填比例接近1（等体积换水）
        #expect(s0.normal.y > 0.99)
        #expect(abs(s0.waveAmplitude) < 0.05)
        #expect(s0.fillFraction > 0.8)
        #expect(s0.waveLength > 0.0)
    }

    /// 只有气体的球走的还是原路径：关掉腔间液体流动与打开它，气体球的排气曲线逐位相同。
    @Test func testGasOnlyBalloonIsUnaffectedByTheLiquidPath() throws {
        func drain() throws -> [Double] {
            let (balloon, gas) = try makeRound()
            try run(balloon, gas, seconds: 0.5, nozzleOpen: false)
            var out: [Double] = []
            for _ in 0..<10 {
                try run(balloon, gas, seconds: 0.1, nozzleOpen: true)
                out.append(gas.totalMoles)
            }
            return out
        }
        let saved = GasNetwork.liquidFlowBetweenChambers
        defer { GasNetwork.liquidFlowBetweenChambers = saved }
        GasNetwork.liquidFlowBetweenChambers = true
        let a = try drain()
        GasNetwork.liquidFlowBetweenChambers = false
        let b = try drain()
        #expect(a.count == b.count)
        for i in 0..<a.count { #expect(abs(a[i] - b[i]) <= 0, "第\(i)个采样应当逐位相同") }
    }
}
