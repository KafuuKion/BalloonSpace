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

    /// The shared registry stays immutable. Per-world mass overrides are exercised in SolverV3RuntimeWorldTests.
    @Test func testGasMolarMassOverrideAdmission() {
        #expect(GasSpecies.admitsFixedSlotMolarMassOverrides(["helium": 8.0e-3]))
        for invalid in [-1.0, 0, .infinity, .nan] {
            #expect(!GasSpecies.admitsFixedSlotMolarMassOverrides(["helium": invalid]))
        }
        #expect(!GasSpecies.admitsFixedSlotMolarMassOverrides(["liquidWater": 0.018]))
        #expect(GasSpecies.molarMassOverride.isEmpty)
        #expect(GasSpecies.helium.molarMass == GasSpecies.helium.builtInMolarMass)
        #expect(abs(GasSpecies.helium.builtInMolarMass - (4.0026e-3)) <= 1e-12, "出厂值不受覆盖影响")
    }
}
