import Foundation
import Dispatch

// 轨U6a第1步的外层预算诊断：在轨U5的`u5_one_step_main.swift`上只加两件事，其余逐字不动。
// 1）外层上限由命令行给（`--outer N`），默认8，用来分辨「预算内没收敛完」与「平台」；
// 2）在**末位置**（预算用尽处）对真实势能Phi做中心差分，核对解析梯度是否精确。
//    差分调用的是`UnifiedSolver.objective`，它逐项调`energy(x)`，相似拟合在每个求值点重算，
//    所以这条核对**含重算拟合**，不是只查冻结拟合下的行梯度。
// 运行：<binary> [--outer N] [shape ...]，默认`round treble`。

struct DiagnosticTerms {
    var terms: [any UnifiedEnergyTerm]
}

struct Built {
    var balloon: SoftBalloon
    var geometry: UnifiedRevolutionGeometry
    var material: UnifiedMaterialEnergy
    var terms: [any UnifiedEnergyTerm]
}

func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
    let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
    return try BalloonMeshAsset.load(try Data(contentsOf: url))
}

func makeTerms(_ balloon: SoftBalloon, env: GasEnvironment, options: SolverOptions) -> Built {
    let geometry = UnifiedRevolutionGeometry(balloon: balloon, options: options)
    let material = UnifiedMaterialEnergy(balloon: balloon, options: options, geometry: geometry,
                                         compressionFraction: 0.05, hoopShare: 0.5)
    let hoop = UnifiedHoopEnergy(geometry: geometry, law: balloon.law, hoopShare: 0.5)
    var terms: [any UnifiedEnergyTerm] = [material, hoop]
    let rest = balloon.restPositions
    let restSample = geometry.sample(rest)
    let lambdaStd = balloon.regions.map { $0.lambdaStd }
    var standardVolumeTotal = 0.0
    var currentNRTTotal = 0.0
    for (ci, region) in balloon.regions.enumerated() where !region.isThroat {
        let members = UnifiedGasEnergy.members(of: ci, in: balloon, geometry: geometry)
        let standardVolume = geometry.volume(rest, sample: restSample, members: members)
        standardVolumeTotal += standardVolume
        let standardNRT = UnifiedRevolutionCalibration.standardNRT(
            geometry: geometry, material: material, hoop: hoop,
            lambdaStdOfRegion: lambdaStd, standardVolume: standardVolume, env: env)
        let legacyStandardMoles = region.molesForEquilibrium(
            atLambda: region.lambdaStd, env: GasEnvironment.standardAir, law: balloon.law)
        let fill = legacyStandardMoles > 0 ? Swift.max(0, region.moles / legacyStandardMoles) : 0
        let nRT = fill * standardNRT
        currentNRTTotal += nRT
        terms.append(UnifiedGasEnergy(regionIndex: ci, members: members, geometry: geometry,
                                      standardPositions: rest, nRT: nRT, env: env))
    }
    let referenceScale = UnifiedRevolutionCalibration.referenceScale(
        geometry: geometry, material: material, hoop: hoop, lambdaStdOfRegion: lambdaStd,
        standardVolume: standardVolumeTotal, nRT: currentNRTTotal, env: env)
    var shapeOptions = options
    shapeOptions.membraneDeadBand = 0
    terms.append(UnifiedShapeEnergy(balloon: balloon, options: shapeOptions,
                                    localDepths: geometry.standardRadius.map { 2.0 * $0 },
                                    referenceLambdas: lambdaStd.map { referenceScale * $0 },
                                    shapeStiffnessScale: 1.0, shapeFloorFraction: 0.01))
    return Built(balloon: balloon, geometry: geometry, material: material, terms: terms)
}

func rows(_ terms: [any UnifiedEnergyTerm], at x: [Vector2]) -> [UnifiedRow] {
    var result: [UnifiedRow] = []
    for term in terms { term.appendRows(x, into: &result) }
    return result
}

func nonzeroMetrics(_ rows: [UnifiedRow]) -> (vectors: Int, scalars: Int, maxWidth: Int,
                                              narrow: Int, mid: Int, dense: Int, denseVectors: Int) {
    var vectors = 0
    var scalars = 0
    var maxWidth = 0
    // 行宽分档：<=2是逐边/逐顶点的窄行，>=16是带相似拟合链式项的稠密行（一簇的全部顶点）。
    var narrow = 0, mid = 0, dense = 0
    var denseVectors = 0
    for row in rows {
        maxWidth = Swift.max(maxWidth, row.jacobian.count)
        let isDense = row.jacobian.count >= 16
        if row.jacobian.count <= 2 { narrow += 1 } else if !isDense { mid += 1 } else { dense += 1 }
        for j in row.jacobian {
            if j.x != 0 || j.y != 0 {
                vectors += 1
                if isDense { denseVectors += 1 }
            }
            if j.x != 0 { scalars += 1 }
            if j.y != 0 { scalars += 1 }
        }
    }
    return (vectors, scalars, maxWidth, narrow, mid, dense, denseVectors)
}

func number(_ x: Double) -> String {
    x.isFinite ? String(format: "%.17g", x) : "null"
}

@inline(__always)
func nowNs() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

@inline(__always)
func seconds(_ from: UInt64, _ to: UInt64) -> Double { Double(to - from) * 1e-9 }

/// 行的能量项归属。材料项发两种行：`q = l`（两端点）与`q = D_e`（稠密链式），按行宽区分。
enum RowFamily: String {
    case gas, materialLength, materialDepth, hoop, shape, grab, other, geometric
}

func family(_ row: UnifiedRow) -> RowFamily {
    // 横向几何刚度辅助行：`value = 0`、只有曲率。它对梯度的贡献恒为0，单列出来便于核对。
    if row.kind == .energy && row.value == 0 && row.curvature > 0 { return .geometric }
    switch row.tag {
    case .gas: return .gas
    case .material: return row.indices.count <= 2 ? .materialLength : .materialDepth
    case .hoop: return .hoop
    case .shape: return .shape
    case .grab, .grabDamping: return .grab
    default: return .other
    }
}

/// 真实梯度grad Phi(x)，以及按能量项拆分的贡献。
func gradientParts(_ p: UnifiedSubstepProblem, at x: [Vector2], rows: [UnifiedRow])
    -> (total: [Vector2], byFamily: [RowFamily: [Vector2]], inertia: [Vector2]) {
    let h2 = p.dt * p.dt
    let n = x.count
    var inertia = [Vector2](repeating: .zero, count: n)
    for i in 0..<n { inertia[i] = (x[i] - p.predicted[i]) * (p.masses[i] / h2) }
    var byFamily: [RowFamily: [Vector2]] = [:]
    for row in rows where row.kind == .energy {
        let f = family(row)
        if byFamily[f] == nil { byFamily[f] = [Vector2](repeating: .zero, count: n) }
        for (k, i) in row.indices.enumerated() {
            byFamily[f]![i] = byFamily[f]![i] + row.jacobian[k] * row.value
        }
    }
    var total = inertia
    for (_, v) in byFamily { for i in 0..<n { total[i] = total[i] + v[i] } }
    return (total, byFamily, inertia)
}

func maxComponent(_ v: [Vector2]) -> Double {
    var w = 0.0
    for a in v { w = Swift.max(w, Swift.max(abs(a.x), abs(a.y))) }
    return w
}

/// 一个顶点在当前位置的几何读数。
func readout(_ b: Built, x: [Vector2], sample: UnifiedRevolutionGeometry.Sample, vertex v: Int) -> String {
    let geo = b.geometry
    var lambdas: [String] = []
    var maxLambda = 0.0
    for e in b.material.edges where e.a == v || e.b == v {
        let l = x[e.a].distance(to: x[e.b])
        let lam = l / e.restLength
        maxLambda = Swift.max(maxLambda, lam)
        lambdas.append("{\"a\":\(e.a),\"b\":\(e.b),\"lambda\":\(number(lam)),\"l\":\(number(l))}")
    }
    var station = "null"
    if geo.stationOfVertex[v] >= 0 && sample.valid[v] {
        let r = sample.radius[v]
        let e = sample.direction[v]
        let t = Vector2(x: -e.y, y: e.x)
        let s = geo.stations[geo.stationOfVertex[v]]
        let c = (x[b.balloon.nextVertex[v]] - x[b.balloon.prevVertex[v]]) * 0.5
        let dz = abs(c.x * t.x + c.y * t.y)
        let r0 = s.restRadius
        station = "{\"r\":\(number(r)),\"r0\":\(number(r0)),\"lambdaHoop\":\(number(r / r0)),"
            + "\"dz\":\(number(dz)),\"medialX\":\(number(sample.medial[v].x)),"
            + "\"medialY\":\(number(sample.medial[v].y)),\"cluster\":\(s.cluster),"
            + "\"pairing\":\"\(s.pairing.rawValue)\",\"crossesLoop\":\(s.crossesLoop)}"
    }
    return "{\"vertex\":\(v),\"x\":\(number(x[v].x)),\"y\":\(number(x[v].y)),"
        + "\"edgeLambdaMax\":\(number(maxLambda)),\"edges\":[\(lambdas.joined(separator: ","))],"
        + "\"station\":\(station)}"
}

/// 复刻`UnifiedSolver.solve`的外层循环，逐外层记账。顺序与产品实现一一对应。
func instrumentedSolve(_ p: UnifiedSubstepProblem, tolerances t: UnifiedSolveTolerances,
                       built b: Built) -> (positions: [Vector2], records: [String], summary: String) {
    let n = p.start.count
    let h = p.dt
    let h2 = h * h
    var x = p.start
    var records: [String] = []
    var totalObjectiveBacktracks = 0
    var totalFeasibilityBacktracks = 0
    var totalPCG = 0
    var outerUsed = 0
    var rejection = "none"
    var converged = false
    var reactions: [Double] = []
    var reactionRows: [UnifiedRow] = []

    for outer in 0..<t.maxOuter {
        outerUsed = outer + 1
        // --- 装配（与产品同顺序）---
        let a0 = nowNs()
        var allRows: [UnifiedRow] = []
        for term in p.terms { term.appendRows(x, into: &allRows) }
        allRows.append(contentsOf: p.hardRows(x))
        let constraintIndices = allRows.indices.filter { allRows[$0].kind != .energy }
        var g = [Double](repeating: 0, count: 2 * n)
        for i in 0..<n {
            g[2 * i] = (x[i].x - p.predicted[i].x) * p.masses[i] / h2
            g[2 * i + 1] = (x[i].y - p.predicted[i].y) * p.masses[i] / h2
        }
        for row in allRows where row.kind == .energy {
            for (m, i) in row.indices.enumerated() {
                g[2 * i] += row.jacobian[m].x * row.value
                g[2 * i + 1] += row.jacobian[m].y * row.value
            }
        }
        let op = UnifiedQuadraticOperator(rows: allRows, masses: p.masses, dt: h)
        let a1 = nowNs()
        // --- 预条件 ---
        let pre = UnifiedBandedPreconditioner(op)
        let a2 = nowNs()
        // --- 线性求解（含active-set外循环）---
        let constraintRows = constraintIndices.map { UnifiedConstraintRow(row: allRows[$0]) }
        let (flat, linear) = UnifiedConstrainedSolve.solve(
            op, gradient: g, constraints: constraintRows, preconditioner: pre,
            tolerance: t.linearTolerance, maxIterations: t.innerSweeps,
            maxActiveSetIterations: t.maxActiveSetIterations)
        let a3 = nowNs()
        var d = [Vector2](repeating: .zero, count: n)
        for i in 0..<n { d[i] = Vector2(x: flat[2 * i], y: flat[2 * i + 1]) }
        totalPCG += linear.pcgIterations

        // --- 活动集扫描的单独计量：活动集为空时`UnifiedConstrainedSolve`里除首次PCG之外
        //     的全部工作就是这一遍非活动行的间隙检查，这里按同样的运算重测一次。
        let s0 = nowNs()
        var scan = 0.0
        for c in constraintRows { scan += c.offset + c.dot(flat) }
        let s1 = nowNs()
        if scan.isNaN { records.append("\"nan\"") }

        var maxReaction = 0.0
        for v in linear.multipliers { maxReaction = Swift.max(maxReaction, abs(v)) }
        let mu = 2.0 * maxReaction + 1.0

        // --- 线搜索 ---
        let l0 = nowNs()
        let phi0 = UnifiedSolver.objective(p, at: x)
        let violation0 = UnifiedSolver.violation(p, at: x)
        let merit0 = phi0 + mu * violation0
        func meritSlope(_ step: [Vector2]) -> Double {
            var s = 0.0
            for i in 0..<n { s += g[2 * i] * step[i].x + g[2 * i + 1] * step[i].y }
            for r in constraintIndices {
                let row = allRows[r]
                guard row.kind == .unilateral else { continue }
                let jd = row.dot(step)
                if row.value < 0 { s -= mu * jd } else if row.value == 0 { s += mu * Swift.max(0, -jd) }
            }
            return s
        }
        var slope = meritSlope(d)
        var usedFallback = false
        if !(slope < 0) {
            usedFallback = true
            var fallback = [Vector2](repeating: .zero, count: n)
            for i in 0..<n {
                let w = h2 / p.masses[i]
                fallback[i] = Vector2(x: -g[2 * i] * w, y: -g[2 * i + 1] * w)
            }
            let fallbackSlope = meritSlope(fallback)
            if fallbackSlope < 0 { d = fallback; slope = fallbackSlope }
        }
        if !(slope < 0) { slope = -1e-300 }
        var toFull = x
        for i in 0..<n { toFull[i] = x[i] + d[i] }
        let feasible = Swift.min(1.0, Swift.max(0.0, p.maxFeasibleStep(x, toFull)))
        var feasibilityBacktracks = 0
        if feasible < 1.0 { feasibilityBacktracks = 1; totalFeasibilityBacktracks += 1 }
        var step = feasible
        var candidate = x
        var accepted = false
        var sawFinite = false
        var objectiveBacktracks = 0
        while step > t.minStep {
            for i in 0..<n { candidate[i] = x[i] + d[i] * step }
            let phi = UnifiedSolver.objective(p, at: candidate)
            if phi.isFinite {
                sawFinite = true
                let merit = phi + mu * UnifiedSolver.violation(p, at: candidate)
                if merit <= merit0 + t.armijo * step * slope { accepted = true; break }
            }
            step *= 0.5
            objectiveBacktracks += 1
            totalObjectiveBacktracks += 1
        }
        let l1 = nowNs()

        // --- 逐外层诊断（不计入上面的耗时）---
        let parts = gradientParts(p, at: x, rows: allRows)
        let sample = b.geometry.sample(x)
        var order: [(dof: Int, value: Double)] = []
        for a in 0..<(2 * n) { order.append((a, abs(g[a]))) }
        order.sort { $0.value > $1.value }
        var top: [String] = []
        for k in 0..<Swift.min(5, order.count) {
            let dof = order[k].dof
            let v = dof / 2
            let axis = dof % 2 == 0 ? "x" : "y"
            var byFamily: [String] = []
            for (f, arr) in parts.byFamily.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                let c = dof % 2 == 0 ? arr[v].x : arr[v].y
                byFamily.append("\"\(f.rawValue)\":\(number(c))")
            }
            let inert = dof % 2 == 0 ? parts.inertia[v].x : parts.inertia[v].y
            byFamily.append("\"inertia\":\(number(inert))")
            top.append("{\"rank\":\(k + 1),\"dof\":\(dof),\"axis\":\"\(axis)\","
                + "\"gradient\":\(number(g[dof])),\"byFamily\":{\(byFamily.joined(separator: ","))},"
                + "\"readout\":\(readout(b, x: x, sample: sample, vertex: v))}")
        }
        // 各项梯度的整体标度
        var familyScale: [String] = []
        for (f, arr) in parts.byFamily.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            familyScale.append("\"\(f.rawValue)\":\(number(maxComponent(arr)))")
        }
        familyScale.append("\"inertia\":\(number(maxComponent(parts.inertia)))")

        // 沿本次搜索方向的真实曲率与近似曲率
        var dNorm = 0.0
        for i in 0..<n { dNorm += d[i].x * d[i].x + d[i].y * d[i].y }
        dNorm = dNorm.squareRoot()
        var curvature = "null"
        if dNorm > 0 {
            var w = [Double](repeating: 0, count: 2 * n)
            for i in 0..<n { w[2 * i] = d[i].x / dNorm; w[2 * i + 1] = d[i].y / dNorm }
            var hw = [Double](repeating: 0, count: 2 * n)
            op.multiply(w, into: &hw)
            var approx = 0.0
            for a in 0..<(2 * n) { approx += w[a] * hw[a] }
            func fdCurvature(_ eps: Double) -> (quad: Double, maxDiff: Double) {
                var plus = x, minus = x
                for i in 0..<n {
                    plus[i] = x[i] + Vector2(x: w[2 * i], y: w[2 * i + 1]) * eps
                    minus[i] = x[i] - Vector2(x: w[2 * i], y: w[2 * i + 1]) * eps
                }
                let gp = gradientParts(p, at: plus, rows: rows(p.terms, at: plus)).total
                let gm = gradientParts(p, at: minus, rows: rows(p.terms, at: minus)).total
                var quad = 0.0
                var maxDiff = 0.0
                for i in 0..<n {
                    let hx = (gp[i].x - gm[i].x) / (2 * eps)
                    let hy = (gp[i].y - gm[i].y) / (2 * eps)
                    quad += w[2 * i] * hx + w[2 * i + 1] * hy
                    maxDiff = Swift.max(maxDiff, abs(hx - hw[2 * i]))
                    maxDiff = Swift.max(maxDiff, abs(hy - hw[2 * i + 1]))
                }
                return (quad, maxDiff)
            }
            let fd7 = fdCurvature(1e-7)
            let fd8 = fdCurvature(1e-8)
            curvature = "{\"approxQuad\":\(number(approx)),\"trueQuad1e-7\":\(number(fd7.quad)),"
                + "\"trueQuad1e-8\":\(number(fd8.quad)),\"ratio1e-7\":\(number(fd7.quad / approx)),"
                + "\"maxRowDiff1e-7\":\(number(fd7.maxDiff)),\"maxRowDiff1e-8\":\(number(fd8.maxDiff))}"
        }

        let nz = nonzeroMetrics(allRows)
        records.append("""
        {"outer":\(outer),"phi":\(number(phi0)),"gradientMaxN":\(number(maxComponent(parts.total))),\
        "gradientMaxDof":\(order.first?.dof ?? -1),"slope":\(number(slope)),"usedGradientFallback":\(usedFallback),\
        "step":\(number(accepted ? step : 0)),"accepted":\(accepted),"feasibleCap":\(number(feasible)),\
        "objectiveBacktracks":\(objectiveBacktracks),"feasibilityBacktracks":\(feasibilityBacktracks),\
        "activeRows":\(linear.activeRows),"activeSetIterations":\(linear.activeSetIterations),\
        "pcgIterations":\(linear.pcgIterations),"linearRelativeResidual":\(number(linear.relativeResidual)),\
        "rows":\(allRows.count),"energyRows":\(allRows.count - constraintIndices.count),\
        "constraintRows":\(constraintIndices.count),"curvatureRows":\(op.rowCount),\
        "nonzeroJVectors":\(nz.vectors),"maxRowWidth":\(nz.maxWidth),\
        "narrowRows":\(nz.narrow),"midRows":\(nz.mid),"denseRows":\(nz.dense),\
        "nonzeroJInDenseRows":\(nz.denseVectors),\
        "stepNorm":\(number(dNorm)),\
        "secondsAssemble":\(number(seconds(a0, a1))),"secondsPreconditioner":\(number(seconds(a1, a2))),\
        "secondsLinear":\(number(seconds(a2, a3) - seconds(s0, s1))),"secondsActiveScan":\(number(seconds(s0, s1))),\
        "secondsLineSearch":\(number(seconds(l0, l1))),\
        "familyGradientMax":{\(familyScale.joined(separator: ","))},\
        "curvature":\(curvature),"top":[\(top.joined(separator: ","))]}
        """)

        if !accepted {
            rejection = sawFinite ? "lineSearchExhausted" : "nonFiniteState"
            break
        }
        x = candidate
        reactionRows = constraintIndices.map { allRows[$0] }
        reactions = linear.multipliers
        // 收敛判据（与产品`measure`同口径）
        var residual = [Vector2](repeating: .zero, count: n)
        for i in 0..<n { residual[i] = (x[i] - p.predicted[i]) * (p.masses[i] / h2) }
        var fresh: [UnifiedRow] = []
        for term in p.terms { term.appendRows(x, into: &fresh) }
        fresh.append(contentsOf: p.hardRows(x))
        for row in fresh where row.kind == .energy {
            for (m, i) in row.indices.enumerated() { residual[i] = residual[i] + row.jacobian[m] * row.value }
        }
        if reactions.count == reactionRows.count {
            for (r, row) in reactionRows.enumerated() where reactions[r] != 0 {
                for (m, i) in row.indices.enumerated() { residual[i] = residual[i] - row.jacobian[m] * reactions[r] }
            }
        }
        let worst = maxComponent(residual)
        let viol = Swift.max(0, UnifiedSolver.violation(p, at: x))
        if worst <= t.force && viol <= t.gap { converged = true; break }
    }
    if !converged && rejection == "none" { rejection = "maxOuterReached" }
    let summary = "{\"outerIterations\":\(outerUsed),\"converged\":\(converged),"
        + "\"rejection\":\"\(rejection)\",\"objectiveBacktracks\":\(totalObjectiveBacktracks),"
        + "\"feasibilityBacktracks\":\(totalFeasibilityBacktracks),\"pcgIterations\":\(totalPCG)}"
    return (x, records, summary)
}


/// 在给定位置对**真实势能**Phi做中心差分，核对解析梯度。
///
/// 检测哪种具体失败：解析梯度与真实势能不是同一个函数（行的`value`、雅可比或相似拟合的链式项写错），
/// 此时「残差停在某个量级」是梯度错而不是平台。失败后改的是发行的能量项，不是容差。
/// `UnifiedSolver.objective`逐项调`energy(x)`，相似拟合在每个求值点重算，所以这条核对含重算拟合。
func gradientFiniteDifference(_ p: UnifiedSubstepProblem, at x: [Vector2],
                              analytic g: [Vector2], epsilons: [Double], topK: Int) -> String {
    let n = x.count
    var order: [(dof: Int, value: Double)] = []
    for a in 0..<(2 * n) {
        let v = a % 2 == 0 ? g[a / 2].x : g[a / 2].y
        order.append((a, abs(v)))
    }
    order.sort { $0.value > $1.value }

    func phi(_ y: [Vector2]) -> Double { UnifiedSolver.objective(p, at: y) }

    var perDof: [String] = []
    for k in 0..<Swift.min(topK, order.count) {
        let dof = order[k].dof
        let v = dof / 2
        let axis = dof % 2 == 0 ? "x" : "y"
        let analyticValue = dof % 2 == 0 ? g[v].x : g[v].y
        var byEps: [String] = []
        for eps in epsilons {
            var plus = x, minus = x
            if dof % 2 == 0 {
                plus[v] = Vector2(x: x[v].x + eps, y: x[v].y)
                minus[v] = Vector2(x: x[v].x - eps, y: x[v].y)
            } else {
                plus[v] = Vector2(x: x[v].x, y: x[v].y + eps)
                minus[v] = Vector2(x: x[v].x, y: x[v].y - eps)
            }
            let fd = (phi(plus) - phi(minus)) / (2 * eps)
            let denom = Swift.max(abs(analyticValue), 1e-12)
            byEps.append("{\"eps\":\(number(eps)),\"fd\":\(number(fd)),"
                + "\"absDiff\":\(number(fd - analyticValue)),\"relDiff\":\(number((fd - analyticValue) / denom))}")
        }
        perDof.append("{\"rank\":\(k + 1),\"dof\":\(dof),\"vertex\":\(v),\"axis\":\"\(axis)\","
            + "\"analyticN\":\(number(analyticValue)),\"byEps\":[\(byEps.joined(separator: ","))]}")
    }

    // 沿梯度方向的方向导数：单分量差分受Phi本身量级的舍入限制，方向导数的信号大得多。
    var norm = 0.0
    for a in g { norm += a.x * a.x + a.y * a.y }
    norm = norm.squareRoot()
    var directional: [String] = []
    if norm > 0 {
        for eps in epsilons {
            var plus = x, minus = x
            for i in 0..<n {
                plus[i] = x[i] + g[i] * (eps / norm)
                minus[i] = x[i] - g[i] * (eps / norm)
            }
            let fd = (phi(plus) - phi(minus)) / (2 * eps)
            directional.append("{\"eps\":\(number(eps)),\"fd\":\(number(fd)),"
                + "\"analytic\":\(number(norm)),\"relDiff\":\(number((fd - norm) / norm))}")
        }
    }
    return "{\"gradientNorm2N\":\(number(norm)),\"perDof\":[\(perDof.joined(separator: ","))],"
        + "\"directional\":[\(directional.joined(separator: ","))]}"
}

func run(_ shape: String, maxOuter: Int) throws -> String {
    let asset = try loadAsset(shape)
    let (balloon, gas) = MeshInstantiation.makeBalloon(asset: asset)
    gas.syncRegions()
    balloon.refreshRegionGeometry()
    var options = SolverOptions()
    options.tensionScale = 1
    balloon.updateMasses(env: GasEnvironment.standardAir, options: options)
    let built = makeTerms(balloon, env: GasEnvironment.standardAir, options: options)
    let terms = built.terms
    let start = balloon.positions
    let problem = UnifiedSubstepProblem(
        start: start, predicted: start, masses: balloon.masses,
        dt: PhysicsWorld.substepDuration, terms: terms,
        maxFeasibleStep: { from, to in UnifiedLoopFeasibility.maxStep(balloon, from: from, to: to) })
    var tolerance = UnifiedSolveTolerances()
    tolerance.force = UnifiedSolveTolerances.transientForceGate(
        mass: balloon.masses.min() ?? 1e-4, dt: PhysicsWorld.substepDuration)
    tolerance.gap = 0.01 * Swift.max(PhysicsWorld.selfCapsuleRadius, PhysicsWorld.diagnosticsCapsuleRadius)
    tolerance.maxOuter = maxOuter
    tolerance.innerSweeps = 200

    // A）产品求解器本身跑一次，取墙钟与末态（与Astra口径逐字相同）
    let phiBefore = UnifiedSolver.objective(problem, at: start)
    let (candidate, report) = UnifiedSolver.solve(problem, tolerances: tolerance)
    let phiAfter = UnifiedSolver.objective(problem, at: candidate)
    let initialRows = rows(terms, at: start)
    let initialNZ = nonzeroMetrics(initialRows)
    let finalRows = rows(terms, at: candidate)
    let finalNZ = nonzeroMetrics(finalRows)
    let rawBefore = maxComponent(gradientParts(problem, at: start, rows: initialRows).total)
    let rawAfter = maxComponent(gradientParts(problem, at: candidate, rows: finalRows).total)
    let moved = zip(candidate, start).reduce(0.0) { Swift.max($0, $1.0.distance(to: $1.1)) }

    // B）复刻的外层循环，逐外层记账
    let (xInstr, records, summary) = instrumentedSolve(problem, tolerances: tolerance, built: built)
    var maxDelta = 0.0
    for i in 0..<xInstr.count { maxDelta = Swift.max(maxDelta, xInstr[i].distance(to: candidate[i])) }
    let phiInstr = UnifiedSolver.objective(problem, at: xInstr)

    // 末位置（预算用尽处）的真实势能梯度差分核对。`candidate`就是产品求解器停下的那个位置。
    let finalGradient = gradientParts(problem, at: candidate, rows: finalRows).total
    let fdCheck = gradientFiniteDifference(problem, at: candidate, analytic: finalGradient,
                                           epsilons: [1e-5, 1e-6, 1e-7], topK: 6)

    return """
    {"shape":"\(shape)","vertices":\(start.count),"maxOuter":\(maxOuter),"innerLimit":200,\
    "phiBefore":\(number(phiBefore)),"phiAfter":\(number(phiAfter)),\
    "deltaPhi":\(number(phiAfter - phiBefore)),\
    "rawGradientMaxComponentBeforeN":\(number(rawBefore)),\
    "rawGradientMaxComponentAfterN":\(number(rawAfter)),\
    "solverReportedResidualN":\(number(report.maxForceResidual)),\
    "forceGateN":\(number(tolerance.force)),"activeRowsMax":\(report.activeRowsMax),\
    "converged":\(report.converged),"rejection":"\(report.rejection?.rawValue ?? "none")",\
    "outerIterations":\(report.outerIterations),"innerIterations":\(report.innerSweeps),\
    "linearRelativeResidual":\(number(report.linearRelativeResidual)),\
    "objectiveBacktracks":\(report.objectiveBacktracks),\
    "feasibilityBacktracks":\(report.feasibilityBacktracks),\
    "gradientFallbacks":\(report.gradientFallbacks),\
    "elapsedSeconds":\(number(report.seconds)),"maxDisplacementM":\(number(moved)),\
    "rowsBefore":\(initialRows.count),"nonzeroJVectorsBefore":\(initialNZ.vectors),\
    "maxRowWidthBefore":\(initialNZ.maxWidth),"rowsAfter":\(finalRows.count),\
    "nonzeroJVectorsAfter":\(finalNZ.vectors),"maxRowWidthAfter":\(finalNZ.maxWidth),\
    "finiteDifferenceAtFinal":\(fdCheck),\
    "selfCheck":{"maxPositionDeltaM":\(number(maxDelta)),"phiInstrumented":\(number(phiInstr)),\
    "instrumented":\(summary)},\
    "outers":[\(records.joined(separator: ",\n"))]}
    """
}

do {
    var args = Array(CommandLine.arguments.dropFirst())
    var maxOuter = 8
    if let i = args.firstIndex(of: "--outer"), i + 1 < args.count {
        maxOuter = Int(args[i + 1]) ?? 8
        args.removeSubrange(i...(i + 1))
    }
    let shapes = args.isEmpty ? ["round", "treble"] : args
    let values = try shapes.map { try run($0, maxOuter: maxOuter) }
    print("[\n" + values.joined(separator: ",\n") + "\n]")
} catch {
    FileHandle.standardError.write("u5 one-step diagnostic failed: \(error)\n".data(using: .utf8)!)
    exit(1)
}
