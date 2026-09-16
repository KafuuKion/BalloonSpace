import XCTest
@testable import BalloonCore

final class LatexPropertiesTests: XCTestCase {
    /// 决策159：默认的球皮拉伸性质造出来的律必须与`LatexLaw.calibrated`逐位相同，
    /// 否则「只是把标定搬成设置项」这件事就改动了物理。
    func testDefaultPropertiesReproduceTheCalibratedLaw() {
        let p = LatexProperties()
        let a = p.law, b = LatexLaw.calibrated
        XCTAssertEqual(a.c1, b.c1)
        XCTAssertEqual(a.c2, b.c2)
        XCTAssertEqual(a.t0, b.t0)
        XCTAssertEqual(a.lambdaMax, b.lambdaMax)
        XCTAssertEqual(a.hardenExponent, b.hardenExponent)
        XCTAssertEqual(p.lambdaStd, BalloonCalibration.lambdaStd)
        XCTAssertEqual(p.lambdaMax, BalloonCalibration.lambdaMax)
        XCTAssertEqual(p.unstretchedThickness, BalloonCalibration.unstretchedThickness)
    }

    /// 改尺寸口径会同步改λ：16英寸换成20英寸，λ_max按比例变大。
    func testChangingTheMaxSizeMovesLambdaMax() {
        var p = LatexProperties()
        p.maxBodyWidth = 20.0 * PhysicsConstants.inch
        XCTAssertEqual(p.lambdaMax, 20.0 * PhysicsConstants.inch / BalloonCalibration.flatBodyWidth, accuracy: 1e-12)
        XCTAssertGreaterThan(p.lambdaMax, BalloonCalibration.lambdaMax)
    }

    /// 决策159：逐气体的摩尔质量覆盖，非法值回退到内置值。
    func testGasMolarMassOverride() {
        defer { GasSpecies.molarMassOverride = [:] }
        GasSpecies.molarMassOverride = [:]
        XCTAssertEqual(GasSpecies.helium.molarMass, GasSpecies.helium.builtInMolarMass)
        GasSpecies.molarMassOverride = ["helium": 8.0e-3]
        XCTAssertEqual(GasSpecies.helium.molarMass, 8.0e-3, accuracy: 1e-12)
        XCTAssertEqual(GasSpecies.helium.builtInMolarMass, 4.0026e-3, accuracy: 1e-12, "出厂值不受覆盖影响")
        GasSpecies.molarMassOverride = ["helium": -1]
        XCTAssertEqual(GasSpecies.helium.molarMass, GasSpecies.helium.builtInMolarMass, "非法值要回退")
    }

    /// 覆盖要真的进到混合摩尔质量里（那才是压差与浮力读到的量）。
    func testOverrideReachesTheMixture() {
        defer { GasSpecies.molarMassOverride = [:] }
        var mix = GasMixture()
        guard let i = GasMixture.index(of: .helium) else { return XCTFail("没有氦气") }
        mix.moles[i] = 1.0
        let before = mix.meanMolarMass
        GasSpecies.molarMassOverride = ["helium": 8.0e-3]
        XCTAssertEqual(mix.meanMolarMass, 8.0e-3, accuracy: 1e-12)
        XCTAssertNotEqual(before, mix.meanMolarMass)
    }
}
