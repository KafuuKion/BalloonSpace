import XCTest
@testable import BalloonCore

/// P1.5：液体静压净力等于液体重量；广域横向吸引方向正确。
final class HydrostaticsTests: XCTestCase {
    func makeRound(liquidLiters: Double) -> (SoftBalloon, Region) {
        let n = 64
        let pts = ShapeBuilders.circle(vertexCount: n, radius: 0.1524)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<n),
                            standardArea: PolygonMath.signedArea(pts), lambdaStd: BalloonCalibration.lambdaStd)
        let balloon = SoftBalloon(positions: pts, regions: [region])
        region.moles = 0.6
        region.liquidVolume = liquidLiters * 1e-3
        balloon.updateRegionGeometry()
        return (balloon, region)
    }

    func testHydrostaticNetForceEqualsLiquidWeight() {
        let env = GasEnvironment.standardAir
        var opts = SolverOptions()
        opts.gravityEnabled = true
        for liters in [0.5, 2.0, 8.0] {
            let (balloon, region) = makeRound(liquidLiters: liters)
            balloon.updateMasses(env: env, options: opts)
            balloon.accumulateHydrostaticForces(env: env)
            var net = Vector2.zero
            for f in balloon.externalForces { net += f }
            let weight = PhysicsConstants.waterDensity * PhysicsConstants.standardGravity * region.liquidVolume
            XCTAssertEqual(net.x, 0, accuracy: weight * 1e-6, "liters \(liters)")
            XCTAssertEqual(net.y, -weight, accuracy: weight * 1e-3, "liters \(liters)")
            // 液面以上不受力（8 L时液面略高于圆心，故只检查顶部）
            for i in 0..<balloon.vertexCount where balloon.positions[i].y > 0.08 {
                XCTAssertEqual(balloon.externalForces[i].length, 0, accuracy: 1e-12, "liters \(liters) vertex \(i) at \(balloon.positions[i]) force \(balloon.externalForces[i])")
            }
        }
    }

    func testLiquidMassCountsInInertiaButNotGravity() {
        let env = GasEnvironment.standardAir
        var opts = SolverOptions()
        opts.gravityEnabled = true
        opts.buoyancyEnabled = false
        opts.dragEnabled = false
        opts.shapeMatchingBeta = 0
        let (balloon, region) = makeRound(liquidLiters: 2.0)
        balloon.updateMasses(env: env, options: opts)
        let mLatexGas = PhysicsConstants.latexMass + region.gasMass
        XCTAssertEqual(balloon.totalMass, mLatexGas + region.liquidMass + opts.addedMassCoefficient * env.density * region.volume(), accuracy: 1e-9)
    }

    func testLateralAttractionPullsTowardRegion() throws {
        let (balloon, _) = makeRound(liquidLiters: 0)
        try balloon.beginExplicitRebuild(reason: "testLateralAttractionPullsTowardRegion_initial_fixture")
        balloon.translate(by: Vector2(x: 1.0, y: 0))
        try balloon.sealColdProvenance(reason: "testLateralAttractionPullsTowardRegion_initial_fixture")
        balloon.updateMasses(env: .standardAir, options: SolverOptions())
        balloon.accumulateLateralAttraction(minX: 0, maxX: 0.5)
        var net = Vector2.zero
        for f in balloon.externalForces { net += f }
        XCTAssertLessThan(net.x, 0)
        XCTAssertEqual(net.y, 0, accuracy: 1e-12)
        // 半屏约2 s：k = (π/4)² ≈ 0.617每千克每米
        let expected = -(Double.pi / 4.0) * (Double.pi / 4.0) * balloon.totalMass * 0.5
        XCTAssertEqual(net.x, expected, accuracy: abs(expected) * 0.05)
    }
}
