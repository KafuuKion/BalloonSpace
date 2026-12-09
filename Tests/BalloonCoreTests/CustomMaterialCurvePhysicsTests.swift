import Testing
import Foundation
@testable import BalloonCore

@Suite final class CustomMaterialCurvePhysicsTests {
    private func makeCurve(id: String = "stiff-rubber", name: String = "Stiff Rubber",
                           maxStretch: Double = 6.0, scale: Double = 1.0) throws -> MaterialCurveConfiguration {
        let preview = try MaterialPressurePreview(unstretchedRadiusM: 0.035, ambientPressurePa: 101325, tensionScale: 1)
        let points = try [
            MaterialCurvePoint(stretch: 1.0, tensionNPerM: 0.0),
            MaterialCurvePoint(stretch: 2.0, tensionNPerM: 120.0 * scale),
            MaterialCurvePoint(stretch: 4.0, tensionNPerM: 420.0 * scale),
            MaterialCurvePoint(stretch: maxStretch, tensionNPerM: 1200.0 * scale)
        ]
        return try MaterialCurveConfiguration(id: id, name: name, maxStretch: maxStretch,
                                              points: points, pressurePreview: preview)
    }

    @Test func testLatexLawCustomCurveEvaluationAndSlopes() throws {
        let curve = try makeCurve()
        let law = LatexLaw(c1: 0.18e6, c2: 0.018e6, t0: BalloonCalibration.unstretchedThickness,
                           lambdaMax: curve.maxStretch, hardenExponent: 4.0, customCurve: curve)

        #expect(law.admittedMaterialParameters)
        #expect(law.tension(0.9) == 0.0)
        #expect(law.tension(1.0) == 0.0)
        #expect(abs(law.initialTensionSlope - 120.0) <= 1e-12)
        #expect(abs(law.tensionSlope(at: 0.95) - 120.0) <= 1e-12)

        // Midpoint of [1.0, 2.0] -> 60 N/m, slope 120 N/m
        #expect(abs(law.tension(1.5) - 60.0) <= 1e-12)
        #expect(abs(law.tensionSlope(at: 1.5) - 120.0) <= 1e-12)

        // Midpoint of [2.0, 4.0] -> 270 N/m, slope 150 N/m
        #expect(abs(law.tension(3.0) - 270.0) <= 1e-12)
        #expect(abs(law.tensionSlope(at: 3.0) - 150.0) <= 1e-12)

        // Final segment [4.0, 6.0]: slope (1200 - 420) / 2 = 390 N/m
        #expect(abs(law.tension(6.0) - 1200.0) <= 1e-12)
        #expect(abs(law.tensionSlope(at: 6.0) - 390.0) <= 1e-12)

        // Continuous linear extrapolation above maxStretch
        #expect(abs(law.tension(6.5) - (1200.0 + 390.0 * 0.5)) <= 1e-12)
        #expect(abs(law.tensionSlope(at: 6.5) - 390.0) <= 1e-12)
    }

    @Test func testMaterialIdentityRoundTripAndCandidatePolicy() throws {
        #expect(MaterialCurveCandidatePolicy.enabled)
        #expect(LatexLaw.calibrated.materialIdentity == "calibrated")
        #expect(LatexLaw.materialIdentity("calibrated") == .calibrated)

        let curve = try makeCurve()
        var props = LatexProperties()
        props.customCurve = curve
        let law = props.law
        let identity = law.materialIdentity
        #expect(identity.hasPrefix("latex-curve-v1:"))

        let decoded = LatexLaw.materialIdentity(identity)
        #expect(decoded == law)
        #expect(decoded?.customCurve == curve)
    }

    @Test func testCodableBackwardCompatibilityWhenCustomCurveAbsent() throws {
        let legacyLawJSON = """
        {"c1":180000,"c2":18000,"t0":0.0002,"lambdaMax":5.8,"hardenExponent":4}
        """.data(using: .utf8)!
        let decodedLaw = try JSONDecoder().decode(LatexLaw.self, from: legacyLawJSON)
        #expect(decodedLaw.customCurve == nil)
        #expect(decodedLaw.c1 == 180000)

        let legacyPropsJSON = """
        {"flatBodyWidth":0.07,"flatBodyLength":0.075,"flatTotalLength":0.135,"flatNeckWidth":0.024,"standardBodyWidth":0.3048,"maxBodyWidth":0.4064,"latexDensity":930,"latexMass":0.004,"c1":180000,"c2":18000,"hardenExponent":4}
        """.data(using: .utf8)!
        let decodedProps = try JSONDecoder().decode(LatexProperties.self, from: legacyPropsJSON)
        #expect(decodedProps.customCurve == nil)
        #expect(decodedProps.law.customCurve == nil)

        var withCurve = LatexProperties()
        withCurve.customCurve = try makeCurve()
        let encoded = try JSONEncoder().encode(withCurve)
        let roundTripped = try JSONDecoder().decode(LatexProperties.self, from: encoded)
        #expect(roundTripped == withCurve)
        #expect(roundTripped.law.customCurve == withCurve.customCurve)
    }

    @Test func testProductionWorldSpawnsStepsAndRestoresCustomMaterialCurve() throws {
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let curve = try makeCurve(scale: 3.0)

        func measureBaselineAndCustom(custom: MaterialCurveConfiguration?) throws -> (
            pressure: Double, dent: Double, checkpoint: Data, world: ProductionWorld, id: BalloonID
        ) {
            var settings = PhysicsSettings()
            settings.skinLeakEnabled = false
            settings.nozzleLeakEnabled = false
            settings.gravity = 0
            settings.surfaceGestureStyle = .normalPress
            settings.surfaceForceNewtons = 10.0
            settings.latex.customCurve = custom
            let prod = try ProductionWorld(settings, seed: 11, display: display)
            let id = try prod.spawn(.round, at: display.frame.center)
            var snapshot = try prod.step()
            for _ in 0..<120 { snapshot = try prod.step() }
            #expect(prod.world.firstProvenanceFrameFailure == nil)
            let snap = try #require(snapshot.balloons.first { $0.id == id })
            let body = try prod.body(id)
            let checkpoint = try prod.world.captureOwnedCheckpoint()

            let v = body.positions.indices.max { body.positions[$0].x < body.positions[$1].x }!
            let point = body.positions[v]
            let r0 = (body.positions[v] - PhysicsWorld.areaCentroid(of: body)).x
            var commands: [WorldCommand] = [
                .grabBegin(id: id, worldPoint: point),
                .surfaceForceBegin(id: id, worldPoint: point, mode: .press, boosted: false)
            ]
            for _ in 0..<120 {
                _ = try prod.step(commands)
                commands = []
            }
            let afterBody = try prod.body(id)
            let dent = r0 - (afterBody.positions[v] - PhysicsWorld.areaCentroid(of: afterBody)).x
            return (snap.pressureDeltaPa, dent, checkpoint, prod, id)
        }

        let baseline = try measureBaselineAndCustom(custom: nil)
        let customRun = try measureBaselineAndCustom(custom: curve)

        #expect(customRun.pressure > baseline.pressure * 1.5,
                "stiffer custom curve should yield noticeably higher equilibrium pressure (\(customRun.pressure) vs \(baseline.pressure))")
        print("[custom-curve] baseline.dent=\(baseline.dent * 1000) mm customRun.dent=\(customRun.dent * 1000) mm baseline.P=\(baseline.pressure) custom.P=\(customRun.pressure)")
        #expect(baseline.dent > 0.003,
                "baseline side press should produce measurable indentation (\(baseline.dent * 1000) mm)")
        #expect(customRun.dent < baseline.dent * 0.85,
                "stiffer 3x custom curve should resist side indentation noticeably more (\(customRun.dent * 1000) mm vs \(baseline.dent * 1000) mm)")

        // Restore checkpoint into a fresh owned World and continue stepping cleanly.
        let restoredWorld = PhysicsWorld.makeSharedWetReferenceFuture(
            settings: customRun.world.settings, rng: RandomSource(seed: 11),
            birthMaterialPolicies: try ProductionWorld.catalog().policies,
            selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        let restoredFrame = try restoredWorld.restoreOwnedCheckpoint(
            customRun.checkpoint,
            obstacles: customRun.world.obstacles(),
            assets: customRun.world.assets)
        #expect(restoredFrame.metadata.balloons.count == 1)
        let restoredBody = try #require(restoredWorld.body(of: customRun.id))
        #expect(restoredBody.law.customCurve == curve)

        for _ in 0..<60 {
            _ = try restoredWorld.stepOwned(realElapsed: 1.0 / 60.0,
                                            obstacles: customRun.world.obstacles(),
                                            commands: [], substepsPerFrame: 4)
        }
        #expect(restoredWorld.firstProvenanceFrameFailure == nil)
    }
}
