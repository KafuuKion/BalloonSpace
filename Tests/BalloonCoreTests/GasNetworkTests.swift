import Testing
import Foundation
@testable import BalloonCore

/// P1.4：气体网络（物种记账、K×K隐式流动、漏气、过充恢复、自动充气、喷射、过渡）。
@Suite final class GasNetworkTests {
    static let law = LatexLaw.calibrated
    static let fps = 60.0
    static let substeps = 4
    static var dt: Double { 1.0 / (fps * Double(substeps)) }

    func makeRound(reason: String = #function, configure: ((SoftBalloon, GasNetwork) -> Void)? = nil) throws -> (SoftBalloon, GasNetwork) {
        let g = ShapeBuilders.roundWithNozzle(bodyVertexCount: 60, radius: 0.1524)
        let body = Region(name: "body", kind: .chamber, vertexIDs: g.bodyIDs,
                          standardArea: PolygonMath.signedArea(of: g.points, indices: g.bodyIDs), lambdaStd: BalloonCalibration.lambdaStd)
        let nozzle = Region(name: "nozzle", kind: .throat, vertexIDs: g.nozzleIDs,
                            standardArea: PolygonMath.signedArea(of: g.points, indices: g.nozzleIDs), lambdaStd: 1.15)
        body.clusterIDs = ShapeBuilders.mergedCluster(g.bodyIDs, g.nozzleIDs)
        let nz = NozzleDescriptor(regionIndex: 1, chamberIndex: 0, knotA: g.knotA, knotB: g.knotB, lipA: g.lipA, lipB: g.lipB)
        let balloon = SoftBalloon(positions: g.points, regions: [body, nozzle], law: Self.law, nozzle: nz)
        try balloon.beginExplicitRebuild(reason: "test_initial_fixture:\(reason)")
        let gas = try GasNetwork(balloon: balloon, law: Self.law)
        var opts = SolverOptions()
        opts.gravityEnabled = false
        opts.buoyancyEnabled = false
        balloon.rescaleToGas(env: .standardAir, options: opts)
        configure?(balloon, gas)
        try balloon.sealColdProvenance(reason: "test_initial_fixture:\(reason)")
        return (balloon, gas)
    }

    func quietOptions() -> SolverOptions {
        var o = SolverOptions()
        o.gravityEnabled = false
        o.buoyancyEnabled = false
        return o
    }

    func settle(_ balloon: SoftBalloon, _ gas: GasNetwork, seconds: Double, settings: PhysicsSettings = PhysicsSettings(),
                nozzleOpen: Bool = false, perSubstep: ((Double) -> Void)? = nil) throws {
        let env = GasEnvironment.standardAir
        let opts = quietOptions()
        let frames = Int(seconds * Self.fps)
        for _ in 0..<frames {
            for _ in 0..<Self.substeps {
                perSubstep?(Self.dt)
                gas.update(dt: Self.dt, env: env, settings: settings, tensionScale: 1.0, nozzleOpen: nozzleOpen)
                try balloon.substep(dt: Self.dt, env: env, options: opts)
            }
        }
    }

    // MARK: 线性求解与两腔公式

    @Test func testLinearSolverMatchesKnownSolution() {
        let a: [[Double]] = [[4, 1, 0], [1, 3, 1], [0, 1, 2]]
        let x = [1.0, -2.0, 3.0]
        let b = (0..<3).map { i in (0..<3).reduce(0.0) { $0 + a[i][$1] * x[$1] } }
        let sol = GasNetwork.solveLinear(a, b)!
        for i in 0..<3 { #expect(abs(sol[i] - x[i]) <= 1e-12) }
    }

    /// 双腔哑铃经产品`GasNetwork`（常数导通率）复现试验B的三个时刻（±1 s，顺序左 → 右）。
    @Test func testDumbbellThroughGasNetworkReproducesExperimentB() throws {
        // The deleted ReferenceExperimentTests used to bundle this file; read it from the repo instead.
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("data/physics/xpbd-experiment-results.json")
        let all = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let fixture = try #require(all["B_two_chamber_flow"] as? [String: Any])
        let env = GasEnvironment.standardAir
        let rt = env.rt
        let lambdaStd = BalloonCalibration.lambdaStd
        let d = ShapeBuilders.dumbbell(verticesPerLobe: 30, radius: 0.09, neckHalfWidth: 0.025, gap: 0.05)
        let aLeft = PolygonMath.signedArea(of: d.points, indices: d.leftIDs)
        let aNeck = PolygonMath.signedArea(of: d.points, indices: d.neckIDs)
        let aRight = PolygonMath.signedArea(of: d.points, indices: d.rightIDs)
        let left = Region(name: "left", kind: .chamber, vertexIDs: d.leftIDs, standardArea: aLeft, lambdaStd: lambdaStd)
        let neck = Region(name: "neck", kind: .throat, vertexIDs: d.neckIDs, standardArea: aNeck, lambdaStd: lambdaStd)
        let right = Region(name: "right", kind: .chamber, vertexIDs: d.rightIDs, standardArea: aRight, lambdaStd: lambdaStd)
        left.clusterIDs = ShapeBuilders.mergedCluster(d.leftIDs, d.neckIDs)
        right.clusterIDs = ShapeBuilders.mergedCluster(d.rightIDs, d.neckIDs)
        let balloon = SoftBalloon(positions: d.points, regions: [left, neck, right], law: Self.law)
        let nQuarter = 0.25 * env.pressure * left.standardVolume / rt
        try balloon.beginExplicitRebuild(reason: "testDumbbellThroughGasNetworkReproducesExperimentB_initial_fixture")
        let gas = try GasNetwork(balloon: balloon, law: Self.law,
                             links: [GasNetwork.Link(chamberA: 0, chamberB: 2, throat: 1, baseConductance: nQuarter / 500.0)],
                             initialFill: 0)
        gas.throatWidthDependence = false
        gas.setMixture(GasMixture(species: .air, moles: 0.005 * env.pressure * left.standardVolume / rt), chamber: 0)
        gas.setMixture(GasMixture(species: .air, moles: 0.005 * env.pressure * right.standardVolume / rt), chamber: 2)
        var opts = SolverOptions()
        opts.gravityEnabled = false
        opts.buoyancyEnabled = false
        balloon.rescaleToGas(env: env, options: opts)
        let settings = PhysicsSettings()
        // 预热2 s
        try balloon.sealColdProvenance(reason: "testDumbbellThroughGasNetworkReproducesExperimentB_initial_fixture")
        try settle(balloon, gas, seconds: 2, settings: settings)
        let derived = DerivedDefaults.derive(law: Self.law, lambdaStd: lambdaStd)
        let inflow = DerivedDefaults.moles(ambientVolume: derived.autoInflateRate, pressure: env.pressure) * 0.5
        let nTotalTarget = 1.02 * env.pressure * (left.standardVolume + right.standardVolume) / rt
        var tLeft: Double?, tNeck: Double?, tRight: Double?
        let frames = Int(20 * Self.fps)
        for f in 0..<frames {
            let t = Double(f) / Self.fps
            for _ in 0..<Self.substeps {
                if gas.totalMoles < nTotalTarget { gas.addMoles(inflow * Self.dt, species: .air, chamber: 0) }
                gas.update(dt: Self.dt, env: env, settings: settings, tensionScale: 1.0, nozzleOpen: false)
                try balloon.substep(dt: Self.dt, env: env, options: opts)
            }
            if tLeft == nil && left.area >= 0.6 * aLeft { tLeft = t }
            if tNeck == nil && neck.lambdaMean >= 2.0 { tNeck = t }
            if tRight == nil && right.area >= 0.6 * aRight { tRight = t }
        }
        let tl = try #require(tLeft), tn = try #require(tNeck), tr = try #require(tRight)
        #expect(abs(tl - (fixture["t_left_reaches_60pct_std_area_s"] as! Double)) <= 1.0)
        #expect(abs(tn - (fixture["t_neck_lambda_exceeds_2_s"] as! Double)) <= 1.0)
        #expect(abs(tr - (fixture["t_right_reaches_60pct_std_area_s"] as! Double)) <= 1.0)
        #expect(tl < tr)
        // 物种守恒：只有空气
        #expect(abs((gas.mixtures[0].moles[1] + gas.mixtures[2].moles[1]) - 0) <= 1e-15)
        // 末态两腔平衡压差接近
        let pl = gas.chamberPressures[0], pr = gas.chamberPressures[2]
        #expect((abs(pl - pr) / max(pl, pr)) < 0.05)
    }

    @Test func testFlowConservesSpeciesAndTotal() throws {
        let env = GasEnvironment.standardAir
        let d = ShapeBuilders.dumbbell(verticesPerLobe: 30, radius: 0.09, neckHalfWidth: 0.025, gap: 0.05)
        let lambdaStd = BalloonCalibration.lambdaStd
        let left = Region(name: "left", kind: .chamber, vertexIDs: d.leftIDs, standardArea: PolygonMath.signedArea(of: d.points, indices: d.leftIDs), lambdaStd: lambdaStd)
        let neck = Region(name: "neck", kind: .throat, vertexIDs: d.neckIDs, standardArea: PolygonMath.signedArea(of: d.points, indices: d.neckIDs), lambdaStd: lambdaStd)
        let right = Region(name: "right", kind: .chamber, vertexIDs: d.rightIDs, standardArea: PolygonMath.signedArea(of: d.points, indices: d.rightIDs), lambdaStd: lambdaStd)
        left.clusterIDs = ShapeBuilders.mergedCluster(d.leftIDs, d.neckIDs)
        right.clusterIDs = ShapeBuilders.mergedCluster(d.rightIDs, d.neckIDs)
        let balloon = SoftBalloon(positions: d.points, regions: [left, neck, right], law: Self.law)
        try balloon.beginExplicitRebuild(reason: "testFlowConservesSpeciesAndTotal_initial_fixture")
        let gas = try GasNetwork(balloon: balloon, law: Self.law, initialFill: 0)
        #expect(gas.links.count == 1, "throat should infer one link")
        gas.setMixture(GasMixture(species: .helium, moles: 0.8 * gas.standardMolesPerChamber[0]), chamber: 0)
        gas.setMixture(GasMixture(species: .air, moles: 0.2 * gas.standardMolesPerChamber[2]), chamber: 2)
        var opts = SolverOptions()
        opts.gravityEnabled = false
        opts.buoyancyEnabled = false
        balloon.rescaleToGas(env: env, options: opts)
        let he0 = gas.mixtures[0].moles[1] + gas.mixtures[2].moles[1]
        let air0 = gas.mixtures[0].moles[0] + gas.mixtures[2].moles[0]
        try balloon.sealColdProvenance(reason: "testFlowConservesSpeciesAndTotal_initial_fixture")
        try settle(balloon, gas, seconds: 3)
        let he1 = gas.mixtures[0].moles[1] + gas.mixtures[2].moles[1]
        let air1 = gas.mixtures[0].moles[0] + gas.mixtures[2].moles[0]
        #expect(abs(he1 - he0) <= he0 * 1e-9)
        #expect(abs(air1 - air0) <= air0 * 1e-9)
        // 氦从左流到右
        #expect(gas.mixtures[2].moles[1] > 0)
        #expect(gas.mixtures[0].moles[1] < he0)
        #expect(gas.mixtures[2].meanMolarMass > GasSpecies.helium.molarMass)
        #expect(gas.mixtures[2].meanMolarMass < GasSpecies.air.molarMass)
    }

    // MARK: 漏气、过充恢复、自动充气

    @Test func testSkinLeakReducesMolesAtSetRate() throws {
        let (balloon, gas) = try makeRound()
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = true
        settings.skinLeakRate = 100e-6  // 100 mL/s
        let n0 = gas.totalMoles
        try settle(balloon, gas, seconds: 2, settings: settings)
        let expected = PhysicsConstants.standardAtmosphere * 100e-6 * 2.0 / GasEnvironment.standardAir.rt
        #expect(abs((n0 - gas.totalMoles) - expected) <= expected * 1e-6)
    }

    @Test func testNozzleLeakProducesThrustOppositeToNozzleAxis() throws {
        let (balloon, gas) = try makeRound()
        var settings = PhysicsSettings()
        settings.nozzleLeakEnabled = true
        settings.nozzleLeakRate = 4.3e-6
        try settle(balloon, gas, seconds: 0.5, settings: settings)
        // 直接读取一次更新后的外力：气嘴朝下，推力应向上
        gas.update(dt: Self.dt, env: .standardAir, settings: settings, tensionScale: 1.0, nozzleOpen: false)
        var net = Vector2.zero
        for f in balloon.externalForces { net += f }
        #expect(net.y > (1e-4))
        #expect(net.y < (1e-3), "4.3 mL/s以约80 m/s喷出：F = ṅ·M·v_jet约4e-4 N")
    }

    @Test func testOverInflationRecoveryReturnsToStandard() throws {
        let (balloon, gas) = try makeRound()
        gas.setMixture(GasMixture(species: .air, moles: gas.maxMolesPerChamber[0]), chamber: 0)
        var settings = PhysicsSettings()
        settings.overInflationRecoverySlider = 100
        settings.overInflationRecoveryLocation = .skin
        try settle(balloon, gas, seconds: 0.19, settings: settings)
        #expect(gas.totalMoles > (gas.standardMoles * 1.001))
        try settle(balloon, gas, seconds: 0.05, settings: settings)
        #expect(abs(gas.totalMoles - gas.standardMoles) <= gas.standardMoles * 1e-9)
    }

    @Test func testAutoInflateStopsAtStandard() throws {
        let (balloon, gas) = try makeRound { balloon, gas in
            gas.setMixture(GasMixture(species: .air, moles: 0.05 * gas.standardMoles), chamber: 0)
            var opts = SolverOptions()
            opts.gravityEnabled = false
            opts.buoyancyEnabled = false
            balloon.rescaleToGas(env: .standardAir, options: opts)
        }
        gas.autoInflateEnabled = true
        var settings = PhysicsSettings()
        settings.autoInflateRate = 10_000e-6  // 10 L/s，约1.5 s到标准
        try settle(balloon, gas, seconds: 3, settings: settings)
        #expect(abs(gas.totalMoles - gas.standardMoles) <= gas.standardMoles * 1e-9)
        #expect(!gas.autoInflateEnabled)
    }

    // MARK: 喷射与过渡

    @Test func testOpenNozzleJetDeflatesAndThrustsUpward() throws {
        let (balloon, gas) = try makeRound()
        try settle(balloon, gas, seconds: 0.5)
        let n0 = gas.totalMoles
        var thrustY = 0.0
        try settle(balloon, gas, seconds: 0.5, nozzleOpen: true) { _ in
            // 在gas.update之前读取上一子步累加的外力已被消费，这里改为在update后读取
        }
        gas.update(dt: Self.dt, env: .standardAir, settings: PhysicsSettings(), tensionScale: 1.0, nozzleOpen: true)
        for f in balloon.externalForces { thrustY += f.y }
        #expect(gas.jet.isActive)
        #expect(gas.totalMoles < (n0 * 0.98))
        #expect(gas.jet.speed > 40)
        #expect(gas.jet.speed < 120)
        #expect(thrustY > 0.05)
        #expect(thrustY < 2.0)
        #expect(gas.jet.axis.y < (-0.9), "nozzle points down")
    }

    @Test func testRampToStandardCompletesOverTransition() throws {
        let derived = DerivedDefaults.derive(law: Self.law, lambdaStd: BalloonCalibration.lambdaStd)
        let puff = DerivedDefaults.moles(ambientVolume: derived.singleInflateVolume)
        let (balloon, gas) = try makeRound { balloon, gas in
            gas.setMixture(GasMixture(species: .air, moles: puff), chamber: 0)
            var opts = SolverOptions()
            opts.gravityEnabled = false
            opts.buoyancyEnabled = false
            balloon.rescaleToGas(env: .standardAir, options: opts)
        }
        gas.rampTotal(to: .standard, species: .air, duration: 0.5, env: .standardAir)
        try settle(balloon, gas, seconds: 0.25)
        // Q20 sets the transition time, not a profile: linear in moles (emptyease 0) puts the
        // midpoint here; the empty-end profile (EmptyEndProfile) is slower out of the
        // near-empty start in moles. Either way the gas is between start and goal.
        let mid = puff + 0.5 * (gas.standardMoles - puff)
        if GasNetwork.emptyEndProfileMode == 0 {
            #expect(abs(gas.totalMoles - mid) <= gas.standardMoles * 0.01)
        } else {
            #expect(gas.totalMoles > (puff + 0.1 * (gas.standardMoles - puff)))
            #expect(gas.totalMoles < mid)
        }
        try settle(balloon, gas, seconds: 0.75)
        #expect(abs(gas.totalMoles - gas.standardMoles) <= gas.standardMoles * 1e-9)
        #expect(balloon.maxSpeed() < 1.5, "1.0 s过渡后顶点速度应在容差内")
    }

    /// Empty-end ramp profile: the full delta arrives within the duration, monotonically,
    /// with zero rate at a zero end; ramps at or above standard keep the linear schedule.
    ///
    /// The dry ramp clock is plain binary64 accumulation (`GasRamp.advance`; only shared-water and
    /// selected-dry ramps use the compensated clock, and the dry clock is kept bit-identical), so 120
    /// steps of 0.5/120 s may end one rounding short of the duration. The ramp then finishes on the
    /// next step, which carries no more than a rounding residue of the delta.
    /// (2026-12-05: the former `#expect(ramp.isFinished)` right after the 120th step assumed exact
    /// accumulation; it failed for all six profiles while the delta was already delivered to 1e-12.)
    @Test func testEmptyEndProfileDeliversExactDeltaSmoothly() throws {
        let knee = 0.74
        #expect(EmptyEndProfile(start: knee, delta: 1.5 * knee, knee: knee, mode: 2) == nil, "at/above standard stays linear")
        #expect(EmptyEndProfile(start: 0.5 * knee, delta: -0.4 * knee, knee: knee, mode: 1) == nil, "mode 1 only touches zero ends")
        for (start, delta) in [(knee, -knee), (0.0, knee), (0.0, 0.043 * knee), (0.957 * knee, -0.937 * knee), (0.5 * knee, 0.05 * knee), (0.2 * knee, 2 * knee)] {
            let p = try #require(EmptyEndProfile(start: start, delta: delta, knee: knee, mode: 2))
            var ramp = GasRamp(deltaMoles: delta, species: nil, deltaLiquid: 0, duration: 0.5, elapsed: 0)
            ramp.emptyEnd = p
            var applied = 0.0, previous = 1.0, rates: [Double] = []
            for _ in 0..<120 {
                let f = ramp.advance(0.5 / 120)
                #expect(f >= 0)
                applied += f; rates.append(f)
                let r = ramp.remainingFraction(min(ramp.elapsed / ramp.duration, 1))
                #expect(r <= previous); previous = r
            }
            #expect(abs(applied - 1) <= 1e-12, "the full delta arrives within the duration")
            if !ramp.isFinished {
                #expect(ramp.duration - ramp.elapsed <= ramp.duration * 1e-12, "short of the duration by more than rounding")
                let tail = ramp.advance(0.5 / 120)
                #expect(ramp.isFinished, "the step after the duration finishes the ramp")
                #expect(abs(tail) <= 1e-12, "the finishing step carries only a rounding residue (\(tail))")
            }
            if start == 0 || start + delta == 0 {
                // Rate at the zero end is a small fraction of the peak (no snap into/out of empty).
                let end = start == 0 ? rates.first! : rates.last!
                #expect(end < (0.05 * rates.max()!))
            }
        }
    }

    @Test func testPuffRespectsOverInflationSetting() throws {
        let (balloon, gas) = try makeRound()
        let env = GasEnvironment.standardAir
        // 关闭过充自动恢复（Q37默认60 s回到标准），只考察充气本身
        var settings = PhysicsSettings()
        settings.overInflationRecoverySlider = 0
        let before = gas.totalMoles
        gas.addPuff(volume: 771e-6, species: .air, placement: .nozzle, cursorChamber: nil, env: env, smoothing: 0, allowOverInflation: false)
        try settle(balloon, gas, seconds: 0.1, settings: settings)
        #expect(abs(gas.totalMoles - before) <= before * 1e-9, "standard balloon cannot be puffed when over-inflation is off")
        gas.addPuff(volume: 771e-6, species: .helium, placement: .nozzle, cursorChamber: nil, env: env, smoothing: 0.1, allowOverInflation: true)
        try settle(balloon, gas, seconds: 0.2, settings: settings)
        #expect(abs((gas.totalMoles - before) - (env.pressure * 771e-6 / env.rt)) <= 1e-9)
        #expect(gas.mixtures[0].moles[1] > 0)
    }

    @Test func testReplaceGasKeepsMolesAndEqualVolumeLiquid() throws {
        let (balloon, gas) = try makeRound()
        let env = GasEnvironment.standardAir
        try settle(balloon, gas, seconds: 0.5)
        let n0 = gas.totalMoles
        gas.replaceGas(with: .helium, env: env, tensionScale: 1.0)
        #expect(abs(gas.totalMoles - n0) <= n0 * 1e-12)
        #expect(abs(gas.mixtures[0].meanMolarMass - GasSpecies.helium.molarMass) <= 1e-15)
        #expect(abs(balloon.regions[0].meanMolarMass - GasSpecies.helium.molarMass) <= 1e-15)
        let gasVolume = balloon.regions[0].volume() - balloon.regions[0].liquidVolume
        gas.replaceGas(with: .liquidWater, env: env, tensionScale: 1.0)
        #expect(abs(gas.totalMoles - 0) <= 1e-15)
        #expect(abs(gas.totalLiquidVolume - gasVolume) <= gasVolume * 0.02)
        #expect(gas.dominantSpecies == .liquidWater)
    }
}
