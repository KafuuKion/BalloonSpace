import XCTest
@testable import BalloonCore

/// 统一位置求解的能量项单元验证（任务包§五第1、2、3、8项，U3d口径）。
///
/// 每项先写明检测哪种具体失败：
/// - 有限差分梯度（形态、抓取）：检测符号或链式法则错。失败后改对应项的解析导数。
/// - 旋转体力场的近似程度与守恒（气体、材料、环向）：U3d里这三项都用**冻结的中轴点**求导，
///   刚体拟合的导数不进J，所以不比「与有限差分相等」，只比「差多少」；
///   净力与净转矩必须严格为0（逐簇守恒修正的职责）。失败后先看净力/净转矩再看相对差。
/// - 气体松紧切换：检测切换符号错与log定义域问题。失败后改`UnifiedGasEnergy`分支。
/// - 站点与中轴点：检测配对漏配错配、`r0`与`lambda_std`口径。失败后改射线与跳过规则。
/// - 旋转体体积：检测`V`的解析梯度与`Dz`投影方向错。失败后改`addVolumeGradient`。
/// - 求解器单元：检测内层漏累计柔度项与单向互补错误。失败后只改`UnifiedSolver`的行更新。
final class UnifiedEnergyTests: XCTestCase {

    // MARK: - 资产与构件

    private func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    private func makeBody(_ shape: String) throws -> (SoftBalloon, GasNetwork) {
        let asset = try loadAsset(shape)
        let (balloon, gas) = MeshInstantiation.makeBalloon(asset: asset)
        gas.syncRegions()
        balloon.refreshRegionGeometry()
        balloon.updateMasses(env: env, options: options())
        return (balloon, gas)
    }

    /// `membraneDeadBand`取0：legacy的交界死区是分段线性的`deadBand`，在`|c| == band`处有折点，
    /// 中心差分跨过折点时报的不是模型误差。
    private func options() -> SolverOptions {
        var o = SolverOptions()
        o.tensionScale = 1.0
        o.membraneDeadBand = 0.0
        return o
    }

    private let env = GasEnvironment.standardAir

    /// U3d的一组能量项：几何、材料、环向、气体、形态，外加标定出来的`n_std'`。
    struct Bundle {
        var geometry: UnifiedRevolutionGeometry
        var material: UnifiedMaterialEnergy
        var hoop: UnifiedHoopEnergy
        var gas: [UnifiedGasEnergy]
        var shape: UnifiedShapeEnergy
        /// 使标准关键形态恰为平衡的n·R·T，J（`empty`时为0）。
        var standardNRT: Double
        /// legacy的n·R·T，J（对照用）。
        var legacyNRT: Double
        /// 一维自相似参考缩放f。
        var referenceScale: Double
        /// 标准关键形态下的几何体积，m³。
        var standardVolume: Double
        var all: [any UnifiedEnergyTerm] { gas.map { $0 as any UnifiedEnergyTerm } + [material, hoop, shape] }
    }

    /// 构造顺序是硬的：几何 → 材料与环向（要几何的半径）→ 标定`n_std'` → 气体 → 形态（要局部深度与lambda_ref）。
    func build(_ balloon: SoftBalloon, env: GasEnvironment, options o: SolverOptions,
               hoopShare: Double = 0.5, shapeStiffnessScale: Double = 1.0,
               shapeFloorFraction: Double = 0.01, compressionFraction: Double = 0.05,
               empty: Bool = false) -> Bundle {
        let geometry = UnifiedRevolutionGeometry(balloon: balloon, options: o)
        let material = UnifiedMaterialEnergy(balloon: balloon, options: o, geometry: geometry,
                                             compressionFraction: compressionFraction,
                                             hoopShare: hoopShare)
        let hoop = UnifiedHoopEnergy(geometry: geometry, law: balloon.law, hoopShare: hoopShare)
        let rest = balloon.restPositions
        let lambdaStd = balloon.regions.map { $0.lambdaStd }
        var gas: [UnifiedGasEnergy] = []
        var vStdTotal = 0.0
        var nStd = 0.0
        var legacy = 0.0
        for (ci, region) in balloon.regions.enumerated() where !region.isThroat {
            let members = UnifiedGasEnergy.members(of: ci, in: balloon, geometry: geometry)
            let vStd = geometry.volume(rest, sample: geometry.sample(rest), members: members)
            vStdTotal += vStd
            legacy += region.moles * env.rt
            let nrt = empty ? 0 : UnifiedRevolutionCalibration.standardNRT(
                geometry: geometry, material: material, hoop: hoop,
                lambdaStdOfRegion: lambdaStd, standardVolume: vStd, env: env)
            nStd += nrt
            gas.append(UnifiedGasEnergy(regionIndex: ci, members: members, geometry: geometry,
                                        standardPositions: rest, nRT: nrt, env: env))
        }
        let f = empty ? 0 : UnifiedRevolutionCalibration.referenceScale(
            geometry: geometry, material: material, hoop: hoop, lambdaStdOfRegion: lambdaStd,
            standardVolume: vStdTotal, nRT: nStd, env: env)
        let shape = UnifiedShapeEnergy(balloon: balloon, options: o,
                                       localDepths: geometry.standardRadius.map { 2.0 * $0 },
                                       referenceLambdas: lambdaStd.map { f * $0 },
                                       shapeStiffnessScale: shapeStiffnessScale,
                                       shapeFloorFraction: shapeFloorFraction)
        return Bundle(geometry: geometry, material: material, hoop: hoop, gas: gas, shape: shape,
                      standardNRT: nStd, legacyNRT: legacy, referenceScale: f,
                      standardVolume: vStdTotal)
    }

    /// 固定种子的小扰动（测试之间逐位可复现）。
    private struct LCG {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(1 << 53) * 2.0 - 1.0
        }
    }

    private func perturbed(_ base: [Vector2], amplitude: Double, seed: UInt64) -> [Vector2] {
        var rng = LCG(state: seed)
        return base.map { Vector2(x: $0.x + rng.next() * amplitude, y: $0.y + rng.next() * amplitude) }
    }

    /// 能量项施加的力场（含`curvature = 0`的守恒修正常力行）。
    private func appliedForce(_ term: any UnifiedEnergyTerm, _ x: [Vector2]) -> [Vector2] {
        var rows: [UnifiedRow] = []
        term.appendRows(x, into: &rows)
        var f = [Vector2](repeating: .zero, count: x.count)
        for row in rows where row.kind == .energy {
            for (m, i) in row.indices.enumerated() { f[i] = f[i] - row.jacobian[m] * row.value }
        }
        return f
    }

    private func finiteDifferenceGradient(_ term: any UnifiedEnergyTerm, _ x: [Vector2],
                                          epsilon: Double) -> [Vector2] {
        var g = [Vector2](repeating: .zero, count: x.count)
        var probe = x
        for i in 0..<x.count {
            probe[i].x = x[i].x + epsilon
            let px = term.energy(probe)
            probe[i].x = x[i].x - epsilon
            let mx = term.energy(probe)
            probe[i].x = x[i].x
            probe[i].y = x[i].y + epsilon
            let py = term.energy(probe)
            probe[i].y = x[i].y - epsilon
            let my = term.energy(probe)
            probe[i].y = x[i].y
            g[i] = Vector2(x: (px - mx) / (2 * epsilon), y: (py - my) / (2 * epsilon))
        }
        return g
    }

    private func maxAbs(_ v: [Vector2]) -> Double {
        v.reduce(0.0) { Swift.max($0, Swift.max(abs($1.x), abs($1.y))) }
    }

    // MARK: - 1a）形态与抓取的有限差分梯度（精确项）

    func testExactTermGradientsMatchFiniteDifference() throws {
        var report: [String] = []
        for shape in ["round", "treble"] {
            let (balloon, gas) = try makeBody(shape)
            let keyframes = try XCTUnwrap(balloon.keyframeSet)
            for stateName in ["standard", "deflated"] {
                let base = stateName == "standard" ? keyframes.standard : keyframes.deflated
                for molesCase in ["nStd", "empty"] {
                    gas.syncRegions()
                    if molesCase == "empty" { for r in balloon.regions { r.moles = 0 } }
                    let x = perturbed(base, amplitude: 2e-4, seed: 0x5eed_1234)
                    balloon.setPositions(x, resetVelocity: true)
                    balloon.refreshRegionGeometry()
                    balloon.updateMasses(env: env, options: options())
                    let bundle = build(balloon, env: env, options: options(),
                                       empty: molesCase == "empty")
                    var mass = 0.0
                    for i in 0..<balloon.vertexCount { mass += balloon.masses[i] }
                    var weights = [Double](repeating: 0, count: balloon.vertexCount)
                    weights[0] = 0.5; weights[1] = 0.3; weights[2] = 0.2
                    let grab = UnifiedGrabEnergy(weights: weights, start: x,
                                                 target: x[0] + Vector2(x: 0.01, y: -0.02),
                                                 totalMass: mass, angularFrequency: 26.0,
                                                 dampingRatio: 0.9, dt: 1.0 / 600.0)
                    for (name, term) in [("shape", bundle.shape as any UnifiedEnergyTerm),
                                         ("grab", grab as any UnifiedEnergyTerm)] {
                        var rows: [UnifiedRow] = []
                        term.appendRows(x, into: &rows)
                        var analytic = [Vector2](repeating: .zero, count: x.count)
                        for row in rows where row.kind == .energy {
                            for (m, i) in row.indices.enumerated() {
                                analytic[i] = analytic[i] + row.jacobian[m] * row.value
                            }
                        }
                        if maxAbs(analytic) == 0 {
                            report.append("\(shape)/\(stateName)/\(molesCase)/\(name) 梯度恒为0（无力项）")
                            continue
                        }
                        let fd = finiteDifferenceGradient(term, x, epsilon: 1e-7)
                        var worst = 0.0
                        for i in 0..<x.count {
                            worst = Swift.max(worst, Swift.max(abs(analytic[i].x - fd[i].x),
                                                               abs(analytic[i].y - fd[i].y)))
                        }
                        let err = worst / Swift.max(maxAbs(fd), 1e-30)
                        report.append(String(format: "%@/%@/%@/%@ 相对误差%.3e 最大梯度%.6e",
                                             shape, stateName, molesCase, name, err, maxAbs(analytic)))
                        XCTAssertLessThan(err, 1e-6, "\(shape)/\(stateName)/\(molesCase)/\(name) 梯度与有限差分不符")
                    }
                }
            }
        }
        print("[U3d-1a 形态与抓取的有限差分梯度]\n" + report.joined(separator: "\n"))
    }

    // MARK: - 2）旋转体力场的近似程度与守恒（气体、材料、环向）

    func testRevolutionForceApproximationAndConservation() throws {
        var report: [String] = []
        for shape in ["round", "treble"] {
            let (balloon, gasNet) = try makeBody(shape)
            let keyframes = try XCTUnwrap(balloon.keyframeSet)
            for stateName in ["standard", "deflated"] {
                gasNet.syncRegions()
                let base = stateName == "standard" ? keyframes.standard : keyframes.deflated
                let x = perturbed(base, amplitude: 2e-4, seed: 0x5eed_1234)
                balloon.setPositions(x, resetVelocity: true)
                balloon.refreshRegionGeometry()
                balloon.updateMasses(env: env, options: options())
                let bundle = build(balloon, env: env, options: options())
                var named: [(String, any UnifiedEnergyTerm)] = [("material", bundle.material),
                                                                ("hoop", bundle.hoop)]
                for g in bundle.gas { named.append(("gas", g)) }
                for (name, term) in named {
                    let applied = appliedForce(term, x)
                    let fd = finiteDifferenceGradient(term, x, epsilon: 1e-7)
                    var worst = 0.0, scale = 0.0
                    for i in 0..<x.count {
                        worst = Swift.max(worst, Swift.max(abs(applied[i].x + fd[i].x),
                                                           abs(applied[i].y + fd[i].y)))
                        scale = Swift.max(scale, Swift.max(abs(fd[i].x), abs(fd[i].y)))
                    }
                    var net = Vector2.zero, torque = 0.0, magnitude = 0.0
                    for i in 0..<x.count {
                        net = net + applied[i]
                        torque += x[i].x * applied[i].y - x[i].y * applied[i].x
                        magnitude += abs(applied[i].x) + abs(applied[i].y)
                    }
                    let lever = maxAbs(x)
                    let fRel = magnitude > 0 ? Swift.max(abs(net.x), abs(net.y)) / magnitude : 0
                    let tRel = magnitude > 0 ? abs(torque) / (magnitude * Swift.max(lever, 1e-9)) : 0
                    report.append(String(format:
                        "%@/%@/%@：与精确梯度最大绝对差%.3e N（精确力标度%.3e N，相对%.3e）净力相对%.3e 净转矩相对%.3e",
                        shape, stateName, name, worst, scale, worst / Swift.max(scale, 1e-30), fRel, tRel))
                    XCTAssertLessThan(fRel, 1e-9, "\(shape)/\(stateName)/\(name) 净力不为0，守恒修正没生效")
                    XCTAssertLessThan(tRel, 1e-9, "\(shape)/\(stateName)/\(name) 净转矩不为0，守恒修正没生效")
                }
            }
        }
        print("[U3d-2 旋转体力场的近似程度与守恒]\n" + report.joined(separator: "\n"))
    }

    // MARK: - U3d 2b）旋转体体积与旧映射的并列、体积梯度的有限差分

    func testRevolutionVolumeAndGradient() throws {
        var report: [String] = []
        for shape in ["round", "treble"] {
            let (balloon, gasNet) = try makeBody(shape)
            gasNet.syncRegions()
            let bundle = build(balloon, env: env, options: options())
            let rest = balloon.restPositions
            let geometry = bundle.geometry
            for (ci, region) in balloon.regions.enumerated() where !region.isThroat {
                let members = UnifiedGasEnergy.members(of: ci, in: balloon, geometry: geometry)
                let v = geometry.volume(rest, sample: geometry.sample(rest), members: members)
                let old = region.volume(area: region.standardArea)
                // 球的等效半径：A_std = pi·R² → R
                let rEq = (region.standardArea / Double.pi).squareRoot()
                report.append(String(format:
                    "[U3d-2b %@/%@] 旋转体V_std = %.6e m³；旧映射Region.volume(A_std) = %.6e m³（比 %.4f）"
                    + "；等效球(4/3)piR³ = %.6e m³（R = %.4f m）；pi²R³ = %.6e m³（3pi/4 = %.4f倍）",
                    shape, region.name, v, old, v / old,
                    4.0 / 3.0 * Double.pi * rEq * rEq * rEq, rEq,
                    Double.pi * Double.pi * rEq * rEq * rEq, 3.0 * Double.pi / 4.0))
            }
            // 体积梯度的有限差分（中轴点按`sample`在每个候选位置现算，所以这里比的是「冻结中轴」的偏导，
            // 用同一份sample做差分：把sample固定住，只动位置里进入V的那几项）
            let x = perturbed(rest, amplitude: 2e-4, seed: 0xfeed_9)
            let members = UnifiedGasEnergy.members(of: 0, in: balloon, geometry: geometry)
            let sample = geometry.sample(x)
            var grad = [Vector2](repeating: .zero, count: x.count)
            geometry.addVolumeGradient(x, sample: sample, members: members, into: &grad)
            var worst = 0.0, scale = 0.0
            var probe = x
            let eps = 1e-8
            for i in 0..<x.count {
                for axis in 0..<2 {
                    if axis == 0 { probe[i].x = x[i].x + eps } else { probe[i].y = x[i].y + eps }
                    let plus = geometry.volume(probe, sample: sample, members: members)
                    if axis == 0 { probe[i].x = x[i].x - eps } else { probe[i].y = x[i].y - eps }
                    let minus = geometry.volume(probe, sample: sample, members: members)
                    probe[i] = x[i]
                    let fd = (plus - minus) / (2 * eps)
                    let an = axis == 0 ? grad[i].x : grad[i].y
                    worst = Swift.max(worst, abs(an - fd))
                    scale = Swift.max(scale, abs(fd))
                }
            }
            report.append(String(format: "[U3d-2b %@] 体积梯度（中轴冻结）最大绝对差%.3e m²，标度%.3e m²，相对%.3e",
                                 shape, worst, scale, worst / Swift.max(scale, 1e-30)))
            XCTAssertLessThan(worst / Swift.max(scale, 1e-30), 1e-6,
                              "\(shape) 体积梯度与有限差分不符（中轴冻结口径）")
        }
        print(report.joined(separator: "\n"))
    }

    // MARK: - 3）气体松紧切换

    func testGasEnergySwitchesBetweenSlackAndTaut() throws {
        let (balloon, gasNet) = try makeBody("round")
        gasNet.syncRegions()
        let bundle = build(balloon, env: env, options: options())
        let term = try XCTUnwrap(bundle.gas.first)
        let rest = balloon.restPositions
        let centroid = rest.reduce(Vector2.zero, +) * (1.0 / Double(rest.count))
        func scaled(_ f: Double) -> [Vector2] { rest.map { centroid + ($0 - centroid) * f } }

        // V ∝ f³，切换面在 V = V_free 处
        let vFree = term.nRT / env.pressure
        let fSwitch = pow(vFree / term.standardVolume, 1.0 / 3.0)
        let taut = term.state(scaled(fSwitch * 0.97))
        let slack = term.state(scaled(fSwitch * 1.03))
        XCTAssertTrue(taut.isTaut, "体积小于切换点时应为绷紧")
        XCTAssertFalse(slack.isTaut, "体积大于切换点时应为松弛")
        XCTAssertGreaterThan(taut.overpressure, 0, "绷紧侧表压应为正")

        var tautRows: [UnifiedRow] = []
        term.appendRows(scaled(fSwitch * 0.97), into: &tautRows)
        XCTAssertFalse(tautRows.isEmpty, "绷紧侧应有气体行")
        XCTAssertLessThan(tautRows[0].value, 0, "u = p_env - nRT/V应为负（向外推）")
        XCTAssertEqual(tautRows[0].curvature, term.nRT / (taut.volume * taut.volume),
                       accuracy: 1e-9 * term.nRT / (taut.volume * taut.volume), "k应为nRT/V²")
        var slackRows: [UnifiedRow] = []
        term.appendRows(scaled(fSwitch * 1.03), into: &slackRows)
        XCTAssertTrue(slackRows.isEmpty, "松弛侧不应有力")

        let nearTaut = term.state(scaled(fSwitch * (1 - 1e-9)))
        XCTAssertLessThan(abs(nearTaut.overpressure) / env.pressure, 1e-6, "切换点处表压应趋于0")

        for r in balloon.regions { r.moles = 0 }
        let emptyBundle = build(balloon, env: env, options: options(), empty: true)
        let empty = try XCTUnwrap(emptyBundle.gas.first)
        let e = empty.energy(balloon.keyframeSet!.deflated)
        XCTAssertTrue(e.isFinite, "n = 0时能量必须有限")
        XCTAssertEqual(e, 0, "n = 0时能量应为0")
        var emptyRows: [UnifiedRow] = []
        empty.appendRows(balloon.keyframeSet!.deflated, into: &emptyRows)
        XCTAssertTrue(emptyRows.isEmpty, "n = 0时不应有力")

        print(String(format: "[U3d-3 气体松紧] n_std'·R·T = %.6e J（legacy %.6e J，比 %.4f）"
                     + " V_std = %.6e m³ V_free = %.6e m³ 切换缩放f = %.6f"
                     + " 绷紧侧表压 = %.3f Pa 松弛侧表压 = %.3f Pa 标准帧表压 = %.3f Pa",
                     term.nRT, bundle.legacyNRT, term.nRT / bundle.legacyNRT,
                     term.standardVolume, vFree, fSwitch,
                     taut.overpressure, slack.overpressure, term.state(rest).overpressure))
    }

    // MARK: - U3d 1）站点、中轴点与r0统计

    func testHoopStationsPairOnStandardKeyframe() throws {
        var report: [String] = []
        for shape in ["round", "treble"] {
            let (balloon, _) = try makeBody(shape)
            let geometry = UnifiedRevolutionGeometry(balloon: balloon, options: options())
            let hoop = UnifiedHoopEnergy(geometry: geometry, law: balloon.law)
            let rest = balloon.restPositions
            let radii = geometry.stations.map(\.restRadius).sorted()
            func pct(_ f: Double) -> Double {
                radii.isEmpty ? 0 : radii[Swift.min(radii.count - 1, Int(f * Double(radii.count)))]
            }
            let fromHole = geometry.stations.filter { balloon.loopOfVertex[$0.center] != 0 }.count
            let toHole = geometry.stations.filter { balloon.loopOfVertex[$0.a] != 0 }.count
            let fallback = geometry.stations.filter { $0.pairing == .fallback }
            var lines: [String] = []
            lines.append(String(format:
                "[U3d-1 站点与中轴点 %@] 顶点%d 站点%d 跳过%d 跨环配对%d（孔环顶点发出%d、配对终点落在孔环%d）",
                shape, balloon.vertexCount, geometry.stations.count, geometry.skips.count,
                geometry.stations.filter(\.crossesLoop).count, fromHole, toHole))
            lines.append(String(format:
                "  静息环向半径r0 mm：min %.3f p10 %.3f 中位 %.3f p90 %.3f max %.3f",
                pct(0) * 1000, pct(0.1) * 1000, pct(0.5) * 1000, pct(0.9) * 1000,
                (radii.last ?? 0) * 1000))
            let std = geometry.stations.map(\.standardRadius).sorted()
            lines.append(String(format:
                "  标准帧局部深度2·r_std mm：min %.3f 中位 %.3f max %.3f（旧全局D_ref约300 mm）",
                2 * std[0] * 1000, 2 * std[std.count / 2] * 1000, 2 * (std.last ?? 0) * 1000))
            lines.append("  簇（`Region.clusterIDs`去重后）：" + geometry.clusters.enumerated().map {
                String(format: "%@=%d顶点/%.5f kg", balloon.regions[$0.offset].name, $0.element.ids.count,
                       $0.element.totalMass)
            }.joined(separator: " "))
            lines.append("  跳过的顶点与原因：" + (geometry.skips.isEmpty ? "无"
                : geometry.skips.map { "v\($0.vertex)=\($0.reason.rawValue)" }.joined(separator: " ")))
            lines.append("  fallback：" + (fallback.isEmpty ? "无"
                : fallback.map { String(format: "v%d(r0=%.2fmm)", $0.center, $0.restRadius * 1000) }
                    .joined(separator: " ")))
            var worst = 0.0
            for (k, lam) in hoop.hoopLambdas(rest).enumerated() {
                let st = geometry.stations[k]
                worst = Swift.max(worst, abs(lam / balloon.regions[st.regionIndex].lambdaStd - 1))
            }
            let fits = geometry.fits(rest)
            let worstFit = fits.reduce(0.0) {
                Swift.max($0, Swift.max(abs($1.cos - 1), Swift.max(abs($1.sin), abs($1.scale - 1))))
            }
            lines.append(String(format:
                "  标准关键形态上 lambda_h/lambda_std 的最大相对偏差 = %.3e，拟合偏离恒等 = %.3e",
                worst, worstFit))
            XCTAssertLessThan(worst, 1e-12, "\(shape)标准关键形态上lambda_h不等于lambda_std，r0口径错")
            XCTAssertLessThan(worstFit, 1e-12, "\(shape)标准关键形态上相似拟合不是恒等")
            XCTAssertGreaterThan(geometry.stations.count, balloon.vertexCount - 8,
                                 "\(shape)站点数明显少于顶点数，配对大面积漏配")
            if balloon.loopRanges.count > 1 {
                XCTAssertGreaterThan(fromHole, 0, "\(shape)孔环顶点没有环向站点")
                XCTAssertGreaterThan(toHole, 0, "\(shape)没有配对落在孔环上")
            }
            report.append(lines.joined(separator: "\n"))
        }
        print(report.joined(separator: "\n"))
    }

