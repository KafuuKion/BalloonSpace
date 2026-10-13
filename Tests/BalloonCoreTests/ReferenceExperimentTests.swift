import XCTest
@testable import BalloonCore

/// Swift内核对照Python参考试验（夹具`Fixtures/xpbd-experiment-results.json`）。容差见开发指引3.3。
/// 2026-09-14已在Compiler Explorer（swift 6.2，-O）上用同一源码跑通并全部通过，见`data/tests/swift-vs-python-2026-09-14.md`。
/// 本文件尚未在本机`swift test`下运行过；首次运行如遇资源加载或调试构建过慢的问题，按注释调整。
final class ReferenceExperimentTests: XCTestCase {
    static var fixture: [String: Any] = {
        guard let url = Bundle.module.url(forResource: "xpbd-experiment-results", withExtension: "json", subdirectory: "Fixtures"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            fatalError("missing fixture Fixtures/xpbd-experiment-results.json")
        }
        return obj
    }()

    func relError(_ a: Double, _ b: Double) -> Double {
        if a == b { return 0 }
        return abs(a - b) / max(abs(a), abs(b), 1e-300)
    }

    // MARK: - 材料律与默认值

    func testDerivedDefaultsMatchCalibrationV13() {
        let d = DerivedDefaults.derive()
        XCTAssertEqual(BalloonCalibration.lambdaStd, 30.48 / 7.0, accuracy: 1e-12)
        XCTAssertEqual(BalloonCalibration.lambdaMax, 40.64 / 7.0, accuracy: 1e-12)
        XCTAssertEqual(d.standardOverpressure, 4071.82, accuracy: 0.5)
        XCTAssertEqual(d.standardMoles, 0.64113, accuracy: 1e-4)
        XCTAssertEqual(d.singleInflateVolume * 1e6, 771.12, accuracy: 0.05)
        XCTAssertEqual(d.autoInflateRate * 1e6, 514.08, accuracy: 0.05)
        XCTAssertEqual(d.maxVolume * 1e3, 35.14, accuracy: 0.05)
        XCTAssertEqual(d.pressurePeak.lambda, 1.475, accuracy: 1e-9)
        XCTAssertEqual(d.pressurePeak.pressure, 4148.68, accuracy: 0.5)
        XCTAssertEqual(d.pressureDip.lambda, 3.03, accuracy: 1e-9)
        XCTAssertEqual(d.pressureDip.pressure, 3532.99, accuracy: 0.5)
    }

    func testPressureCurveMatchesCSV() throws {
        guard let url = Bundle.module.url(forResource: "pressure-curve", withExtension: "csv", subdirectory: "Fixtures") else {
            return XCTFail("missing Fixtures/pressure-curve.csv")
        }
        let text = try String(contentsOf: url, encoding: .utf8)
        let law = LatexLaw.calibrated
        let r0 = PhysicsConstants.standardDiameter / 2.0 / BalloonCalibration.lambdaStd
        var checked = 0
        for line in text.split(separator: "\n").dropFirst() {
            let cols = line.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) ?? .nan }
            guard cols.count >= 3, !cols[0].isNaN else { continue }
            let dp = law.sphereOverpressure(lambda: cols[0], r0: r0)
            let t = law.tension(cols[0])
            // CSV保留3位小数，相对容差0.1%（指引P1.2验收）
            XCTAssertLessThanOrEqual(relError(dp, cols[1]), 1e-3, "lambda \(cols[0]) dP")
            XCTAssertLessThanOrEqual(relError(t, cols[2]), 1e-3, "lambda \(cols[0]) T")
            checked += 1
        }
        XCTAssertGreaterThan(checked, 100)
    }

    // MARK: - A 单腔逐次充气

    func testExperimentAMatchesPython() throws {
        let a = Self.fixture["A_single_chamber_inflation"] as! [String: Any]
        let records = a["records"] as! [[String: Any]]
        let result = try ReferenceExperiments.experimentA()
        XCTAssertEqual(result.records.count, records.count)
        for (s, p) in zip(result.records, records) {
            XCTAssertLessThanOrEqual(relError(s.area, p["area_m2"] as! Double), 0.005, "puff \(s.puff) area")
            XCTAssertLessThanOrEqual(relError(s.pressureEquilibrium, p["dP_equilibrium_Pa"] as! Double), 0.005, "puff \(s.puff) dP")
            XCTAssertLessThanOrEqual(s.lambdaEdgeMax - s.lambdaEdgeMin, 1e-3, "puff \(s.puff) lambda range")
            XCTAssertLessThanOrEqual(relError(s.pressureEquilibrium, s.pressureAnalytic), 0.005, "puff \(s.puff) analytic")
        }
        XCTAssertLessThanOrEqual(result.maxKineticEnergy, 1e-3)
    }

    // MARK: - B 顺序充气（全程60 s：三个时刻与顺序、末态三区域压差；本机debug构建约3 s）

    func testExperimentBSequentialInflation() throws {
        let b = Self.fixture["B_two_chamber_flow"] as! [String: Any]
        let result = try ReferenceExperiments.experimentB(duration: 60)
        XCTAssertTrue(result.sequentialInflationObserved)
        let ps = [result.finalPressureLeft, result.finalPressureNeck, result.finalPressureRight]
        XCTAssertLessThanOrEqual((ps.max()! - ps.min()!) / ps.max()!, 0.01, "末态三区域平衡压差两两相差≤1%")
        XCTAssertLessThanOrEqual(relError(result.finalPressureLeft, b["final_dP_left_Pa"] as! Double), 0.02)
        XCTAssertLessThanOrEqual(relError(result.finalAreaLeftCm2, b["final_A_left_cm2"] as! Double), 0.02)
        XCTAssertEqual(result.sharedThroatVertices, (b["shared_throat_vertices"] as! [Int]))
        let tl = try XCTUnwrap(result.timeLeftReaches60Percent)
        let tn = try XCTUnwrap(result.timeNeckLambdaExceeds2)
        let tr = try XCTUnwrap(result.timeRightReaches60Percent)
        XCTAssertEqual(tl, b["t_left_reaches_60pct_std_area_s"] as! Double, accuracy: 1.0)
        XCTAssertEqual(tn, b["t_neck_lambda_exceeds_2_s"] as! Double, accuracy: 1.0)
        XCTAssertEqual(tr, b["t_right_reaches_60pct_std_area_s"] as! Double, accuracy: 1.0)
        XCTAssertLessThan(tl, tr)
    }

    // MARK: - C 双墙挤压

    func testExperimentCMatchesPython() throws {
        let c = Self.fixture["C_squeeze"] as! [String: Any]
        let result = try ReferenceExperiments.experimentC()
        XCTAssertGreaterThanOrEqual(result.minAreaRatio, 0.93)
        XCTAssertLessThanOrEqual(relError(result.minAreaRatio, c["min_area_ratio"] as! Double), 0.05)
        XCTAssertLessThanOrEqual(result.maxWallPenetrationMm, 12.0)
        XCTAssertLessThanOrEqual(result.maxKineticEnergy, 1e-3)
        XCTAssertLessThanOrEqual(relError(result.finalTopY, c["final_top_y_m"] as! Double), 0.05)
        XCTAssertLessThanOrEqual(relError(result.finalPressureEquilibrium, c["final_dP_equilibrium_Pa"] as! Double), 0.05)
    }

    // MARK: - D 环境气压下降

    func testExperimentDMatchesPython() throws {
        let d = Self.fixture["D_ambient_pressure_drop"] as! [[String: Any]]
        let result = try ReferenceExperiments.experimentD()
        XCTAssertEqual(result.count, d.count)
        for (s, p) in zip(result, d) {
            XCTAssertLessThanOrEqual(relError(s.finalLambdaMean, p["final_lam_mean"] as! Double), 0.005, "target \(s.targetPressure)")
            XCTAssertLessThanOrEqual(s.maxEdgeLambda, LatexLaw.calibrated.lambdaMax * 1.01)
            XCTAssertEqual(s.stable, p["stable"] as! Bool)
            if s.rampSeconds > 0 { XCTAssertLessThan(s.maxVertexSpeed, 0.1) }
        }
    }

    // MARK: - E 气量一步到位对比过渡

    func testExperimentEMatchesPython() throws {
        let e = Self.fixture["E_gas_step_vs_ramp"] as! [[String: Any]]
        let result = try ReferenceExperiments.experimentE()
        XCTAssertEqual(result.count, e.count)
        for (s, p) in zip(result, e) {
            XCTAssertEqual(s.caseName, p["case"] as! String)
            XCTAssertLessThanOrEqual(relError(s.lambdaMeanAfter2s, p["lam_mean_after_2s"] as! Double), 0.005, "\(s.caseName) \(s.rampSeconds)")
            if s.rampSeconds >= 0.5 {
                XCTAssertLessThanOrEqual(s.maxVertexSpeed, 1.5, "\(s.caseName) 0.5 s ramp speed")
            }
        }
    }
}
