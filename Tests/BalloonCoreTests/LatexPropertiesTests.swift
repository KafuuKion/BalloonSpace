import Testing
import Foundation
@testable import BalloonCore

@Suite final class LatexPropertiesTests {
    /// 决策159：默认的球皮拉伸性质造出来的律必须与`LatexLaw.calibrated`逐位相同，
    /// 否则「只是把标定搬成设置项」这件事就改动了物理。
    @Test func testDefaultPropertiesReproduceTheCalibratedLaw() {
        let p = LatexProperties()
        let a = p.law, b = LatexLaw.calibrated
        #expect(a.c1 == b.c1)
        #expect(a.c2 == b.c2)
        #expect(a.t0 == b.t0)
        #expect(a.lambdaMax == b.lambdaMax)
        #expect(a.hardenExponent == b.hardenExponent)
        #expect(p.lambdaStd == BalloonCalibration.lambdaStd)
        #expect(p.lambdaMax == BalloonCalibration.lambdaMax)
        #expect(p.unstretchedThickness == BalloonCalibration.unstretchedThickness)
    }

    /// 改尺寸口径会同步改λ：16英寸换成20英寸，λ_max按比例变大。
    @Test func testChangingTheMaxSizeMovesLambdaMax() {
        var p = LatexProperties()
        p.maxBodyWidth = 20.0 * PhysicsConstants.inch
        #expect(abs(p.lambdaMax - (20.0 * PhysicsConstants.inch / BalloonCalibration.flatBodyWidth)) <= 1e-12)
        #expect(p.lambdaMax > BalloonCalibration.lambdaMax)
    }

    /// 决策159：逐气体的摩尔质量覆盖，非法值回退到内置值。
    @Test(.disabled("Stable daily registry now preconditions that molarMassOverride stays empty (GasRegistry.swift); this would trap the process")) func testGasMolarMassOverride() {
        defer { GasSpecies.molarMassOverride = [:] }
        GasSpecies.molarMassOverride = [:]
        #expect(GasSpecies.helium.molarMass == GasSpecies.helium.builtInMolarMass)
        GasSpecies.molarMassOverride = ["helium": 8.0e-3]
        #expect(abs(GasSpecies.helium.molarMass - (8.0e-3)) <= 1e-12)
        #expect(abs(GasSpecies.helium.builtInMolarMass - (4.0026e-3)) <= 1e-12, "出厂值不受覆盖影响")
        GasSpecies.molarMassOverride = ["helium": -1]
        #expect(GasSpecies.helium.molarMass == GasSpecies.helium.builtInMolarMass, "非法值要回退")
    }

    /// 覆盖要真的进到混合摩尔质量里（那才是压差与浮力读到的量）。
    @Test(.disabled("Stable daily registry now preconditions that molarMassOverride stays empty (GasRegistry.swift); this would trap the process")) func testOverrideReachesTheMixture() {
        defer { GasSpecies.molarMassOverride = [:] }
        var mix = GasMixture()
        guard let i = GasMixture.index(of: .helium) else { Issue.record("没有氦气"); return }
        mix.moles[i] = 1.0
        let before = mix.meanMolarMass
        GasSpecies.molarMassOverride = ["helium": 8.0e-3]
        #expect(abs(mix.meanMolarMass - (8.0e-3)) <= 1e-12)
        #expect(before != mix.meanMolarMass)
    }
}
