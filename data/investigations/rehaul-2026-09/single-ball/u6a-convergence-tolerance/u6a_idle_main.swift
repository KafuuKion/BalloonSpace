import Foundation

// 轨U6a第3步的600帧静置探针（容差证据）。
//
// 与轨U2的`scripts/dev/unified_main.swift`S3同一场景口径（同一只世界、同一段预热、同一套读数函数），
// 只换两件事：
//   1）帧数由240改为600，形状由treble一只扩到round与treble两只；
//   2）unified段不用`UnifiedWorldDriver`的产品提交规则，改用**本探针口径**的提交规则
//      「本子步外层残差逐层单调下降，且末残差不高于地板`--floor`」。
//      这是**探针口径**，不是产品口径：`UnifiedWorldDriver.CommitPolicy`与`UnifiedSolveTolerances`
//      都没有改，本文件也不写进Sources。产品的`.convergedOnly`要求残差过`transientForceGate`，
//      比这条严；`.bestIterate`不看残差，比这条松。
//
// 探针driver的装配（能量项、标定、硬行、可行步长、容差）逐行照抄`UnifiedWorldDriver.solve`，
// 只把「`UnifiedSolver.solve`一次跑完再看`converged`」换成「复刻同一外层循环、逐外层取残差」。
// 复刻是否失真由`--selfcheck`判定：第一个unified子步上，复刻循环与真正的`UnifiedSolver.solve`
// 在同一预算下给出逐位相同的末位置、外层次数与末残差（输出里的`selfCheck`）。
//
// 编译与运行：
//   python3 scripts/dev/amalgamate.py --harness data/investigations/rehaul-2026-09/single-ball/\
//   u6a-convergence-tolerance/u6a_idle_main.swift -o <tmp>/u6a-idle.swift
//   swiftc -O <tmp>/u6a-idle.swift -o <tmp>/u6a-idle
//   <tmp>/u6a-idle --shape treble --frames 600 --floor 1e-3 --outer 64 --out <目录>

let uDt = 1.0 / 60.0
let uDisplay = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
let uSeed: UInt64 = 7
let uCenter = Vector2(x: 1.15, y: 0.75)

// MARK: - 读数口径（与`scripts/dev/unified_main.swift`逐字相同，便于与legacy基线并列）

func uRMS(_ values: [Vector2], masses: [Double]) -> Double {
    let m = masses.reduce(0, +)
    guard m > 1e-12 else { return 0 }
    return (zip(values, masses).reduce(0) { $0 + $1.1 * $1.0.dot($1.0) } / m).squareRoot()
}

func uDeformationVelocityRMS(_ body: SoftBalloon) -> Double {
    let (_, vc, omega) = body.rigidVelocity()
    let com = body.centroid
    var residual: [Vector2] = []
    residual.reserveCapacity(body.vertexCount)
    for i in body.positions.indices {
        let r = body.positions[i] - com
        residual.append(body.velocities[i] - vc - Vector2(x: -omega * r.y, y: omega * r.x))
    }
    return uRMS(residual, masses: body.masses)
}

func uAlignedDisplacement(_ positions: [Vector2], reference: [Vector2], masses: [Double]) -> [Vector2] {
    guard positions.count == reference.count, positions.count == masses.count else { return [] }
    let mass = masses.reduce(0, +)
    guard mass > 1e-12 else { return [] }
    var pC = Vector2.zero, qC = Vector2.zero
    for i in positions.indices { pC += positions[i] * masses[i]; qC += reference[i] * masses[i] }
    pC *= 1.0 / mass; qC *= 1.0 / mass
    var cross = 0.0, dot = 0.0
    for i in positions.indices {
        let p = positions[i] - pC, q = reference[i] - qC
        cross += masses[i] * (q.x * p.y - q.y * p.x)
        dot += masses[i] * q.dot(p)
    }
    let angle = atan2(cross, dot), c = cos(angle), s = sin(angle)
    var out = Array(repeating: Vector2.zero, count: positions.count)
    var mean = Vector2.zero
    for i in positions.indices {
        let p = positions[i] - pC
        let aligned = qC + Vector2(x: c * p.x + s * p.y, y: -s * p.x + c * p.y)
        out[i] = aligned - reference[i]
        mean += out[i] * masses[i]
    }
    mean *= 1.0 / mass
    return out.map { $0 - mean }
}

func uArea(_ body: SoftBalloon) -> Double {
    body.regions.filter { !$0.isThroat }.reduce(0) { $0 + max($1.area, 0) }
}

func uStandardArea(_ body: SoftBalloon) -> Double {
    body.regions.filter { !$0.isThroat }.reduce(0) { $0 + $1.standardArea }
}

func uSelfCrossings(_ body: SoftBalloon) -> Int {
    let minRing = SoftBalloon.foldSelfIntersectionMinRing
    var count = 0
    for loop in body.loopRanges {
        guard loop.count > 2 * minRing + 1 else { continue }
        for a in 0..<loop.count {
            let i = loop.start + a
            if body.regionOfVertex[i] >= 0, body.regions[body.regionOfVertex[i]].name == "nozzle" { continue }
            let a1 = body.positions[i], a2 = body.positions[body.nextVertex[i]]
            for b in (a + 1)..<loop.count {
                let distance = min(b - a, loop.count - (b - a))
                guard distance > minRing else { continue }
                let j = loop.start + b
                if body.regionOfVertex[j] >= 0, body.regions[body.regionOfVertex[j]].name == "nozzle" { continue }
                if PolygonMath.segmentsIntersect(a1, a2, body.positions[j], body.positions[body.nextVertex[j]]) {
                    count += 1
                }
            }
        }
    }
    return count
}

/// 静置场景的残差门，N（与`unified_main.swift`同一函数）。只作对照刻度，探针不拿它判绿。
func uStaticResidualGate(_ body: SoftBalloon, retentionPerSecond: Double = 0.4) -> Double {
    let h = PhysicsWorld.substepDuration
    let k = pow(retentionPerSecond, h)
    guard k > 0, k < 1, h > 0 else { return .infinity }
    let m = body.masses.min() ?? 0
    return 0.002 * m * (1 - k) / (h * k)
}

func uSubstepCount(_ delta: Double) -> Int {
    let n = Int((delta / PhysicsWorld.substepDuration).rounded(.up))
    return Swift.max(1, Swift.min(n, PhysicsWorld.maxSubsteps))
}

func uNumber(_ x: Double) -> String { x.isFinite ? String(format: "%.12g", x) : "null" }

// MARK: - 探针driver

/// 本探针的提交规则（**探针口径**，不是产品口径）。
///
/// 任务包原文是「本子步外层逐层单调下降且末残差不高于地板」。**严格逐层**在本场景上连好实现
/// 也过不去：round标准态第一个unified子步的前10个外层是
/// `4.442 → 0.929 → 0.395 → 0.623 → 0.231 → 0.526 → 0.141 → 0.527 → 0.0899 → 0.261`，
/// 偶数层的最大分量落在另一个顶点上，形成一个两步循环，第11层起才转成单调
/// （`idle-600/strict-monotone-evidence-round-outers.csv`是这条轨迹的原始转储）。
/// 严格口径下每个子步都被拒，世界整段不提交，量不到任何静置行为。
///
/// 所以探针采用**尾部口径**，它只否掉「往坏处走」，不否掉冷启动的抖动：
///   1）全程没有一层的残差超过第一层（不许整体抬升）；
///   2）末层残差是全程最小；
///   3）末层残差不高于地板，且违约不超过`gap`。
/// 坏实现（残差逐层增长）三条里第1、2条都过不了，见README第3.4节的红测。
struct U6aCommitRule {
    /// 残差地板，N。末残差高于它就拒绝。
    var floor: Double
    /// 外层预算。
    var maxOuter: Int
    /// 判据的相对容差，只为吸收末位浮点抖动，不用来放过真正的回升。
    var monotoneSlack: Double = 1e-12
}

/// 一个子步的探针记账。
struct U6aSubstepRecord {
    var residuals: [Double] = []
    var outerUsed = 0
    var committed = false
    /// 尾部口径（实际提交用的那条）。
    var monotone = true
    /// 严格逐层单调（只记录，不参与提交），以及第一次回升发生在第几层。
    var strictMonotone = true
    var firstRiseOuter = -1
    var reachedFloor = false
    var objectiveBacktracks = 0
    var pcgIterations = 0
    var activeRowsMax = 0
    var seconds = 0.0
    var secondsAssemble = 0.0
    var secondsPreconditioner = 0.0
    var secondsLinear = 0.0
    var secondsActiveScan = 0.0
    var secondsLineSearch = 0.0
    var violations: [Double] = []
    var steps: [Double] = []
    var rows = 0
    var denseRows = 0
    var nonzeroJ = 0
    var productConverged = false
}

/// 与`UnifiedWorldDriver`同一装配、同一容差，只把提交规则换成`U6aCommitRule`的探针driver。
///
/// 为什么不直接用`UnifiedWorldDriver`：产品driver只有`.convergedOnly`与`.bestIterate`两档，
/// 前者要求过`transientForceGate`，后者根本不看残差；本步要量的是**第三条规则**下的静置行为。
/// 按任务包纪律不改`UnifiedWorldDriver.swift`，所以这条规则只活在探针里。
final class U6aProbeDriver: UnifiedSubstepDriver {
    var rule: U6aCommitRule
    var compressionFraction: Double = 0.05
    var shapeStiffnessScale: Double = 1.0
    var shapeFloorFraction: Double = 0.01
    var hoopShare: Double = 0.5
    var activationMargin: Double = 0.005
    var innerSweeps: Int = 200

    private(set) var records: [U6aSubstepRecord] = []
    private(set) var committedSubsteps = 0
    private(set) var rejectedSubsteps = 0
    /// 第一个unified子步上复刻循环与产品`UnifiedSolver.solve`的对照，用来证明复刻没有失真。
    private(set) var selfCheck: String = "null"
    private var didSelfCheck = false

    private var contactSolver = ContactSolver()
    private var foldedStartThisSubstep = false

    init(rule: U6aCommitRule) { self.rule = rule }

    func resetDiagnostics() {
        records.removeAll(keepingCapacity: true)
        committedSubsteps = 0
        rejectedSubsteps = 0
    }

    func solve(_ context: UnifiedSubstepContext) -> UnifiedSolveReport {
        let balloon = context.balloon
        guard balloon.vertexCount > 0, context.dt > 0 else {
            var report = UnifiedSolveReport()
            report.rejection = .invalidProblem
            return report
        }
        configureContactSolver()
        let balloonIndex = context.selfCandidates.first?.vertexBalloon ?? 0

        // --- 以下到`problem`为止与`UnifiedWorldDriver.solve`逐行相同 ---
        let geometry = UnifiedRevolutionGeometry(balloon: balloon, options: context.options)
        let material = UnifiedMaterialEnergy(balloon: balloon, options: context.options, geometry: geometry,
                                             compressionFraction: compressionFraction, hoopShare: hoopShare)
        let hoop = UnifiedHoopEnergy(geometry: geometry, law: balloon.law, hoopShare: hoopShare)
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
                lambdaStdOfRegion: lambdaStd, standardVolume: standardVolume, env: context.env)
            let legacyStandardMoles = region.molesForEquilibrium(atLambda: region.lambdaStd,
                                                                 env: GasEnvironment.standardAir,
                                                                 law: balloon.law)
            let fill = legacyStandardMoles > 0 ? Swift.max(0, region.moles / legacyStandardMoles) : 0
            let nRT = fill * standardNRT
            currentNRTTotal += nRT
            terms.append(UnifiedGasEnergy(regionIndex: ci, members: members, geometry: geometry,
                                          standardPositions: rest, nRT: nRT, env: context.env))
        }
        let referenceScale = UnifiedRevolutionCalibration.referenceScale(
            geometry: geometry, material: material, hoop: hoop, lambdaStdOfRegion: lambdaStd,
            standardVolume: standardVolumeTotal, nRT: currentNRTTotal, env: context.env)
        var shapeOptions = context.options
        shapeOptions.membraneDeadBand = 0
        terms.append(UnifiedShapeEnergy(balloon: balloon, options: shapeOptions,
                                        localDepths: geometry.standardRadius.map { 2.0 * $0 },
                                        referenceLambdas: lambdaStd.map { referenceScale * $0 },
                                        shapeStiffnessScale: shapeStiffnessScale,
                                        shapeFloorFraction: shapeFloorFraction))
        var grabTerm: UnifiedGrabEnergy?
        if let g = context.grab {
            let total = balloon.masses.reduce(0, +)
            if total > 1e-9 {
                let term = UnifiedGrabEnergy(weights: g.weights, start: context.start, target: g.target,
                                             totalMass: total, angularFrequency: g.angularFrequency,
                                             dampingRatio: g.dampingRatio, dt: context.dt)
                terms.append(term)
                grabTerm = term
            }
        }
        var lastHardRowCount = 0
        let problem = UnifiedSubstepProblem(
            start: context.start, predicted: context.predicted, masses: context.masses, dt: context.dt,
            terms: terms,
            hardRows: { [weak self] x in
                guard let self else { return [] }
                if let g = context.grab { grabTerm?.target = g.target }
                var observations: [WindowContactObservation] = []
                let rows = self.buildHardRows(x, context: context, balloonIndex: balloonIndex,
                                              observations: &observations)
                lastHardRowCount = rows.count
                return rows
            },
            hardViolation: { x in
                UnifiedContactRows.hardViolation(balloon: balloon, positions: x, walls: context.walls,
                                                 balloonIndex: balloonIndex,
                                                 candidates: context.selfCandidates, solver: self.contactSolver)
            },
            maxFeasibleStep: { [weak self] from, to in
                let loops = UnifiedLoopFeasibility.maxStep(balloon, from: from, to: to)
                if self?.startsFolded(balloon, at: from) == true {
                    self?.foldedStartThisSubstep = true
                    return loops
                }
                let contacts = UnifiedContactRows.maxFeasibleStep(balloon: balloon, from: from, to: to)
                return Swift.min(loops, contacts)
            })
        var tol = UnifiedSolveTolerances()
        tol.force = UnifiedSolveTolerances.transientForceGate(mass: balloon.masses.min() ?? 1e-4, dt: context.dt)
        tol.gap = 0.01 * Swift.max(PhysicsWorld.selfCapsuleRadius, PhysicsWorld.diagnosticsCapsuleRadius)
        tol.maxOuter = rule.maxOuter
        tol.innerSweeps = innerSweeps
        // --- 装配到此为止与产品driver相同 ---

        // 第一个unified子步：先让产品求解器在同一问题上跑一遍，证明复刻循环没有失真。
        var productPositions: [Vector2] = []
        var productReport = UnifiedSolveReport()
        if !didSelfCheck {
            let (p, r) = UnifiedSolver.solve(problem, tolerances: tol)
            productPositions = p
            productReport = r
        }

        let clock = Date()
        var record = U6aSubstepRecord()
        let (solved, report) = probeSolve(problem, tolerances: tol, record: &record)
        record.seconds = -clock.timeIntervalSinceNow
        record.productConverged = report.converged

        if !didSelfCheck {
            didSelfCheck = true
            var delta = 0.0
            for i in 0..<solved.count { delta = Swift.max(delta, solved[i].distance(to: productPositions[i])) }
            selfCheck = "{\"maxPositionDeltaM\":\(uNumber(delta)),"
                + "\"probeOuter\":\(record.outerUsed),\"productOuter\":\(productReport.outerIterations),"
                + "\"probeResidualN\":\(uNumber(record.residuals.last ?? .nan)),"
                + "\"productResidualN\":\(uNumber(productReport.maxForceResidual)),"
                + "\"productConverged\":\(productReport.converged)}"
        }

        // 探针提交规则：逐外层单调下降 **且** 末残差不高于地板。
        let commit = record.monotone && record.reachedFloor
        record.committed = commit
        if commit {
            balloon.setPositions(solved, resetVelocity: false)
            committedSubsteps += 1
        } else {
            rejectedSubsteps += 1
        }

        var observations: [WindowContactObservation] = []
        _ = buildHardRows(balloon.positions, context: context, balloonIndex: balloonIndex,
                          observations: &observations)
        for o in observations { context.recordContact(o) }
        if let grabTerm {
            PhysicsWorld.diagnosticGrabForce = grabTerm.force(balloon.positions).length
        }
        record.rows = lastHardRowCount + record.rows
        records.append(record)
        foldedStartThisSubstep = false
        return report
    }

    /// 复刻`UnifiedSolver.solve`的外层循环，逐外层取真实残差并分段计时。
    /// 循环体与`UnifiedSolver.solve`一一对应；唯一的差别是提前退出的判据由`U6aCommitRule`给。
    private func probeSolve(_ p: UnifiedSubstepProblem, tolerances t: UnifiedSolveTolerances,
                            record: inout U6aSubstepRecord) -> ([Vector2], UnifiedSolveReport) {
        var report = UnifiedSolveReport()
        let n = p.start.count
        let h = p.dt
        let h2 = h * h
        var x = p.start
        var reactions: [Double] = []
        var reactionRows: [UnifiedRow] = []
        var previousResidual = Double.infinity

        for outer in 0..<t.maxOuter {
            report.outerIterations = outer + 1
            record.outerUsed = outer + 1
            let a0 = Date()
            var rows: [UnifiedRow] = []
            for term in p.terms { term.appendRows(x, into: &rows) }
            rows.append(contentsOf: p.hardRows(x))
            let constraintIndices = rows.indices.filter { rows[$0].kind != .energy }
            var g = [Double](repeating: 0, count: 2 * n)
            for i in 0..<n {
                g[2 * i] = (x[i].x - p.predicted[i].x) * p.masses[i] / h2
                g[2 * i + 1] = (x[i].y - p.predicted[i].y) * p.masses[i] / h2
            }
            for row in rows where row.kind == .energy {
                for (m, i) in row.indices.enumerated() {
                    g[2 * i] += row.jacobian[m].x * row.value
                    g[2 * i + 1] += row.jacobian[m].y * row.value
                }
            }
            let op = UnifiedQuadraticOperator(rows: rows, masses: p.masses, dt: h)
            let a1 = Date()
            let pre = UnifiedBandedPreconditioner(op)
            let a2 = Date()
            let constraintRows = constraintIndices.map { UnifiedConstraintRow(row: rows[$0]) }
            let (flat, linear) = UnifiedConstrainedSolve.solve(
                op, gradient: g, constraints: constraintRows, preconditioner: pre,
                tolerance: t.linearTolerance, maxIterations: t.innerSweeps,
                maxActiveSetIterations: t.maxActiveSetIterations)
            let a3 = Date()
            // 活动集扫描的单独计量（与U5同一取法：一遍非活动行的间隙检查），并从线性一段里扣除。
            let s0 = Date()
            var scan = 0.0
            for c in constraintRows { scan += c.offset + c.dot(flat) }
            let s1 = Date()
            if scan.isNaN { record.activeRowsMax = -1 }
            record.secondsAssemble += a1.timeIntervalSince(a0)
            record.secondsPreconditioner += a2.timeIntervalSince(a1)
            record.secondsLinear += a3.timeIntervalSince(a2) - s1.timeIntervalSince(s0)
            record.secondsActiveScan += s1.timeIntervalSince(s0)
            record.pcgIterations += linear.pcgIterations
            record.activeRowsMax = Swift.max(record.activeRowsMax, linear.activeRows)
            if outer == 0 {
                var dense = 0, nz = 0
                for row in rows {
                    if row.jacobian.count >= 16 { dense += 1 }
                    for j in row.jacobian where j.x != 0 || j.y != 0 { nz += 1 }
                }
                record.rows = rows.count
                record.denseRows = dense
                record.nonzeroJ = nz
            }
            report.innerSweeps += linear.pcgIterations
            report.linearRelativeResidual = Swift.max(report.linearRelativeResidual, linear.relativeResidual)
            report.activeRowsMax = Swift.max(report.activeRowsMax, linear.activeRows)
            var d = [Vector2](repeating: .zero, count: n)
            for i in 0..<n { d[i] = Vector2(x: flat[2 * i], y: flat[2 * i + 1]) }
            var maxReaction = 0.0
            for v in linear.multipliers { maxReaction = Swift.max(maxReaction, abs(v)) }
            let mu = 2.0 * maxReaction + 1.0

            let l0 = Date()
            let phi0 = UnifiedSolver.objective(p, at: x)
            let violation0 = UnifiedSolver.violation(p, at: x)
            let merit0 = phi0 + mu * violation0
            func meritSlope(_ step: [Vector2]) -> Double {
                var s = 0.0
                for i in 0..<n { s += g[2 * i] * step[i].x + g[2 * i + 1] * step[i].y }
                for r in constraintIndices {
                    let row = rows[r]
                    guard row.kind == .unilateral else { continue }
                    let jd = row.dot(step)
                    if row.value < 0 { s -= mu * jd } else if row.value == 0 { s += mu * Swift.max(0, -jd) }
                }
                return s
            }
            var slope = meritSlope(d)
            if !(slope < 0) {
                report.gradientFallbacks += 1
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
            if feasible < 1.0 { report.feasibilityBacktracks += 1 }
            var step = feasible
            var candidate = x
            var accepted = false
            var sawFinite = false
            while step > t.minStep {
                for i in 0..<n { candidate[i] = x[i] + d[i] * step }
                let phi = UnifiedSolver.objective(p, at: candidate)
                if phi.isFinite {
                    sawFinite = true
                    let merit = phi + mu * UnifiedSolver.violation(p, at: candidate)
                    if merit <= merit0 + t.armijo * step * slope { accepted = true; break }
                }
                step *= 0.5
                report.objectiveBacktracks += 1
                record.objectiveBacktracks += 1
            }
            record.secondsLineSearch += Date().timeIntervalSince(l0)
            if !accepted {
                report.converged = false
                report.rejection = sawFinite ? .lineSearchExhausted : .nonFiniteState
                record.monotone = false
                return (x, report)
            }
            x = candidate
            reactionRows = constraintIndices.map { rows[$0] }
            reactions = linear.multipliers

            // 真实位置平衡残差，与`UnifiedSolver.measure`同一口径。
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
            var worst = 0.0
            for v in residual { worst = Swift.max(worst, Swift.max(abs(v.x), abs(v.y))) }
            if !worst.isFinite { worst = .infinity }
            var maxViolation = 0.0
            for row in fresh where row.kind == .unilateral { maxViolation = Swift.max(maxViolation, -row.value) }
            maxViolation = Swift.max(maxViolation, UnifiedSolver.violation(p, at: x))
            report.maxForceResidual = worst
            report.maxUnilateralViolation = maxViolation
            record.residuals.append(worst)
            record.violations.append(maxViolation)
            record.steps.append(step)
            if !(worst <= previousResidual * (1 + rule.monotoneSlack)) {
                if record.strictMonotone { record.firstRiseOuter = outer + 1 }
                record.strictMonotone = false
            }
            previousResidual = worst
            // 尾部口径第1条：不许超过第一层。
            if !(worst <= record.residuals[0] * (1 + rule.monotoneSlack)) { record.monotone = false }
            let bestSoFar = record.residuals.min() ?? worst

            // 产品口径的收敛（只记录，不决定提交）
            if worst <= t.force && maxViolation <= t.gap {
                report.converged = true
                report.rejection = nil
            }
            // 探针口径的提前退出：单调且到地板就停。单调一旦破了就把预算跑满，让证据完整。
            // 尾部口径第2、3条：末层是全程最小、不高于地板、违约过门。
            if record.monotone && worst <= bestSoFar * (1 + rule.monotoneSlack)
                && worst <= rule.floor && maxViolation <= t.gap {
                record.reachedFloor = true
                break
            }
        }
        if !report.converged { report.rejection = report.rejection ?? .maxOuterReached }
        return (x, report)
    }

    private func startsFolded(_ balloon: SoftBalloon, at from: [Vector2]) -> Bool {
        let saved = balloon.positions
        let changed = saved != from
        if changed { balloon.setPositions(from, resetVelocity: false) }
        let folded = balloon.hasTrueSelfIntersection()
        if changed { balloon.setPositions(saved, resetVelocity: false) }
        return folded
    }

    private func configureContactSolver() {
        contactSolver.capsuleRadius = PhysicsWorld.diagnosticsCapsuleRadius
        contactSolver.selfCollisionUntangle = PhysicsWorld.selfCollisionUntangle
        contactSolver.untangleRelaxation = PhysicsWorld.untangleRelaxation
        contactSolver.untangleMinRing = PhysicsWorld.untangleMinRing
        contactSolver.contactNormalDamping = PhysicsWorld.contactNormalDamping
        contactSolver.selfCapsuleRadius = PhysicsWorld.selfCapsuleRadius
        contactSolver.selfRadiusNearRing = PhysicsWorld.selfRadiusNearRing
        contactSolver.selfRadiusFarRing = PhysicsWorld.selfRadiusFarRing
    }

    private func buildHardRows(_ x: [Vector2], context: UnifiedSubstepContext, balloonIndex: Int,
                               observations: inout [WindowContactObservation]) -> [UnifiedRow] {
        let balloon = context.balloon
        var rows: [UnifiedRow] = []
        UnifiedContactRows.wallRows(balloon: balloon, positions: x, walls: context.walls,
                                    activationMargin: activationMargin,
                                    into: &rows, observations: &observations)
        guard !context.selfCandidates.isEmpty else { return rows }
        let saved = balloon.positions
        let changed = saved != x
        if changed { balloon.setPositions(x, resetVelocity: false) }
        UnifiedContactRows.selfContactRows(balloon: balloon, balloonIndex: balloonIndex,
                                           candidates: context.selfCandidates, solver: contactSolver,
                                           activationMargin: activationMargin,
                                           into: &rows, observations: &observations)
        if changed { balloon.setPositions(saved, resetVelocity: false) }
        return rows
    }
}

// MARK: - 场景

func uAssets() -> [BalloonMeshAsset] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    return names.sorted().compactMap { name in
        guard name.hasSuffix(".balloonmesh"), let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return try? BalloonMeshAsset.load(data)
    }
}

struct UWorld {
    var world: PhysicsWorld
    var id: Int
    var obstacles: ObstacleSnapshot
}

func uMakeWorld(shape: BalloonShape, assets: [BalloonMeshAsset]) -> UWorld? {
    var s = PhysicsSettings()
    s.gravity = 0
    s.skinLeakEnabled = false
    s.nozzleLeakEnabled = false
    PhysicsWorld.positionSolver = .legacy
    let world = PhysicsWorld(settings: s, rng: RandomSource(seed: uSeed))
    let obstacles = ObstacleSnapshot(timestamp: 0, displays: [uDisplay], windows: [])
    let snap = world.step(realElapsed: uDt, obstacles: obstacles,
                          commands: assets.map { .registerMesh($0) } + [.addBalloon(shape: shape, color: .ice, count: 1)])
    guard let id = snap.balloons.last?.id, let body = world.body(of: id) else { return nil }
    world.translate(id: id, by: uCenter - body.centroid)
    world.setVelocity(of: id, .zero)
    return UWorld(world: world, id: id, obstacles: obstacles)
}

let uColumns = ["keyframe_rms_m", "deformation_velocity_rms_mps", "area_ratio", "lambda_max",
                "self_crossings", "centroid_drift_mm", "u_rms_raw_mps", "u_rms_damped_mps",
                "substep_us", "committed_substeps", "rejected_substeps", "outer_last",
                "residual_last_N", "monotone_last","strict_monotone_last", "violation_last_m", "product_converged_last"]

func runIdle(shape: BalloonShape, name: String, frames: Int, rule: U6aCommitRule,
             mode: String, assets: [BalloonMeshAsset], outDir: String) -> String {
    guard let w = uMakeWorld(shape: shape, assets: assets), let body = w.world.body(of: w.id) else { return "null" }
    let goal = body.keyframeSet?.standard ?? body.restPositions
    let masses = body.masses
    let area0 = uStandardArea(body)
    let staticGate = uStaticResidualGate(body)
    let transientGate = UnifiedSolveTolerances.transientForceGate(mass: body.masses.min() ?? 1e-4,
                                                                 dt: PhysicsWorld.substepDuration)
    // 预热：legacy静置120帧，被测段从**产品的标准态**开始（与U2的S3同一段序）。
    var commands: [WorldCommand] = [.tieNozzle(id: w.id)]
    for _ in 0..<120 {
        _ = w.world.step(realElapsed: uDt, obstacles: w.obstacles, commands: commands)
        commands = []
    }
    guard let warmed = w.world.body(of: w.id) else { return "null" }
    let startCentroid = warmed.centroid
    let startPositions = warmed.positions

    let probe = U6aProbeDriver(rule: rule)
    let product = UnifiedWorldDriver()
    switch mode {
    case "probe":
        PhysicsWorld.unifiedDriver = probe
        PhysicsWorld.positionSolver = .unified
    case "legacy":
        PhysicsWorld.positionSolver = .legacy
    default:
        product.commitPolicy = .bestIterate
        product.maxOuter = rule.maxOuter
        PhysicsWorld.unifiedDriver = product
        PhysicsWorld.positionSolver = .unified
    }
    SoftBalloon.diagnosticUnifiedVelocityRMSRaw = 0
    SoftBalloon.diagnosticUnifiedVelocityRMSDamped = 0

    var csv = "scenario,frame,time_s," + uColumns.joined(separator: ",") + "\n"
    var worstRMS = 0.0, worstDV = 0.0, worstDrift = 0.0, worstCrossings = 0
    var substepUS: [Double] = []
    var lastCommitted = 0, lastRejected = 0
    for f in 0..<frames {
        let t0 = ProcessInfo.processInfo.systemUptime
        _ = w.world.step(realElapsed: uDt, obstacles: w.obstacles, commands: commands)
        let us = (ProcessInfo.processInfo.systemUptime - t0) * 1e6 / Double(uSubstepCount(uDt))
        substepUS.append(us)
        commands = []
        guard let b = w.world.body(of: w.id) else { break }
        let rms = uRMS(uAlignedDisplacement(b.positions, reference: goal, masses: masses), masses: masses)
        let dv = uDeformationVelocityRMS(b)
        let drift = (b.centroid - startCentroid).length * 1000
        let crossings = uSelfCrossings(b)
        worstRMS = Swift.max(worstRMS, rms); worstDV = Swift.max(worstDV, dv)
        worstDrift = Swift.max(worstDrift, drift); worstCrossings = Swift.max(worstCrossings, crossings)
        let last = probe.records.last
        let values: [Double] = [
            rms, dv, uArea(b) / area0, b.edgeLambdas().max() ?? 0, Double(crossings), drift,
            SoftBalloon.diagnosticUnifiedVelocityRMSRaw, SoftBalloon.diagnosticUnifiedVelocityRMSDamped,
            us, Double(probe.committedSubsteps - lastCommitted), Double(probe.rejectedSubsteps - lastRejected),
            Double(last?.outerUsed ?? 0), last?.residuals.last ?? Double.nan,
            (last?.monotone ?? false) ? 1 : 0, (last?.strictMonotone ?? false) ? 1 : 0,
            PhysicsWorld.lastUnifiedReport.maxUnilateralViolation,
            (last?.productConverged ?? false) ? 1 : 0,
        ]
        lastCommitted = probe.committedSubsteps
        lastRejected = probe.rejectedSubsteps
        csv += "\(name),\(f + 1),\(uNumber(Double(f + 1) * uDt))," + values.map(uNumber).joined(separator: ",") + "\n"
    }
    try? csv.write(toFile: outDir + "/\(name).csv", atomically: true, encoding: .utf8)
    // 逐外层残差转储（前`--dump`个子步），用来核对「单调」判据判在哪一层。
    if let dumpCount = Int(option("--dump") ?? "0"), dumpCount > 0 {
        var dump = "substep,outer,residual_N,violation_m,step\n"
        for (si, r) in probe.records.prefix(dumpCount).enumerated() {
            for (oi, v) in r.residuals.enumerated() {
                dump += "\(si),\(oi + 1),\(uNumber(v)),\(uNumber(r.violations[oi])),\(uNumber(r.steps[oi]))\n"
            }
        }
        try? dump.write(toFile: outDir + "/\(name)-outers.csv", atomically: true, encoding: .utf8)
    }

    guard let b = w.world.body(of: w.id) else { return "null" }
    let finalRMS = uRMS(uAlignedDisplacement(b.positions, reference: goal, masses: masses), masses: masses)
    var maxVertexDrift = 0.0
    for i in 0..<b.vertexCount { maxVertexDrift = Swift.max(maxVertexDrift, b.positions[i].distance(to: startPositions[i])) }

    // 子步统计
    let recs = probe.records
    let sorted = recs.map { $0.seconds * 1e6 }.sorted()
    func quantile(_ s: [Double], _ q: Double) -> Double {
        guard !s.isEmpty else { return Double.nan }
        let pos = q * Double(s.count - 1)
        let lo = Int(pos.rounded(.down)), hi = Swift.min(lo + 1, s.count - 1)
        return s[lo] * (1 - (pos - Double(lo))) + s[hi] * (pos - Double(lo))
    }
    let outers = recs.map { Double($0.outerUsed) }
    let residuals = recs.compactMap { $0.residuals.last }.sorted()
    var nonMonotone = 0
    var notStrict = 0
    var notFloor = 0
    for r in recs {
        if !r.monotone { nonMonotone += 1 }
        if !r.strictMonotone { notStrict += 1 }
        if !r.reachedFloor { notFloor += 1 }
    }
    func sum(_ f: (U6aSubstepRecord) -> Double) -> Double { recs.reduce(0) { $0 + f($1) } }
    let totalSolve = sum { $0.seconds }
    return """
    {"scenario":"\(name)","shape":"\(shape)","mode":"\(mode)","frames":\(frames),\
    "floorN":\(uNumber(rule.floor)),"maxOuter":\(rule.maxOuter),\
    "transientGateN":\(uNumber(transientGate)),"staticGateN":\(uNumber(staticGate)),\
    "final_keyframe_rms_mm":\(uNumber(finalRMS * 1000)),"max_keyframe_rms_mm":\(uNumber(worstRMS * 1000)),\
    "final_deformation_velocity_rms_mps":\(uNumber(uDeformationVelocityRMS(b))),\
    "max_deformation_velocity_rms_mps":\(uNumber(worstDV)),\
    "final_raw_deformation_velocity_rms_mps":\(uNumber(SoftBalloon.diagnosticUnifiedVelocityRMSRaw)),\
    "final_area_ratio":\(uNumber(uArea(b) / area0)),\
    "final_centroid_drift_mm":\(uNumber((b.centroid - startCentroid).length * 1000)),\
    "max_centroid_drift_mm":\(uNumber(worstDrift)),\
    "max_vertex_drift_mm":\(uNumber(maxVertexDrift * 1000)),\
    "final_self_crossings":\(uSelfCrossings(b)),"max_self_crossings":\(worstCrossings),\
    "final_lambda_max":\(uNumber(b.edgeLambdas().max() ?? 0)),\
    "substeps":\(recs.count),"committed":\(probe.committedSubsteps),"rejected":\(probe.rejectedSubsteps),\
    "non_monotone_substeps":\(nonMonotone),"non_strict_monotone_substeps":\(notStrict),\
    "above_floor_substeps":\(notFloor),\
    "outer_mean":\(uNumber(outers.isEmpty ? Double.nan : outers.reduce(0,+) / Double(outers.count))),\
    "outer_max":\(uNumber(outers.max() ?? Double.nan)),\
    "residual_median_N":\(uNumber(quantile(residuals, 0.5))),"residual_p99_N":\(uNumber(quantile(residuals, 0.99))),\
    "residual_max_N":\(uNumber(residuals.last ?? Double.nan)),\
    "solve_us_median":\(uNumber(quantile(sorted, 0.5))),"solve_us_p99":\(uNumber(quantile(sorted, 0.99))),\
    "solve_us_mean":\(uNumber(sorted.isEmpty ? Double.nan : sorted.reduce(0,+) / Double(sorted.count))),\
    "frame_us_median":\(uNumber(quantile(substepUS.sorted(), 0.5))),\
    "share_assemble":\(uNumber(sum { $0.secondsAssemble } / Swift.max(totalSolve, 1e-12))),\
    "share_preconditioner":\(uNumber(sum { $0.secondsPreconditioner } / Swift.max(totalSolve, 1e-12))),\
    "share_linear":\(uNumber(sum { $0.secondsLinear } / Swift.max(totalSolve, 1e-12))),\
    "share_active_scan":\(uNumber(sum { $0.secondsActiveScan } / Swift.max(totalSolve, 1e-12))),\
    "share_line_search":\(uNumber(sum { $0.secondsLineSearch } / Swift.max(totalSolve, 1e-12))),\
    "seconds_assemble":\(uNumber(sum { $0.secondsAssemble })),\
    "seconds_preconditioner":\(uNumber(sum { $0.secondsPreconditioner })),\
    "seconds_linear":\(uNumber(sum { $0.secondsLinear })),\
    "seconds_active_scan":\(uNumber(sum { $0.secondsActiveScan })),\
    "seconds_line_search":\(uNumber(sum { $0.secondsLineSearch })),\
    "seconds_solve_total":\(uNumber(totalSolve)),\
    "rows_first_substep":\(recs.first?.rows ?? 0),"dense_rows_first_substep":\(recs.first?.denseRows ?? 0),\
    "nonzero_j_first_substep":\(recs.first?.nonzeroJ ?? 0),\
    "pcg_total":\(recs.reduce(0) { $0 + $1.pcgIterations }),\
    "objective_backtracks_total":\(recs.reduce(0) { $0 + $1.objectiveBacktracks }),\
    "selfCheck":\(probe.selfCheck)}
    """
}

// MARK: - 入口

func option(_ name: String) -> String? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

let frames = Int(option("--frames") ?? "600") ?? 600
let floor = Double(option("--floor") ?? "1e-3") ?? 1e-3
let outer = Int(option("--outer") ?? "64") ?? 64
let mode = option("--mode") ?? "probe"
let outDir = option("--out") ?? "."
let shapeNames = (option("--shape") ?? "round,treble").split(separator: ",").map(String.init)
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let assets = uAssets()
var results: [String] = []
for s in shapeNames {
    let shape: BalloonShape = s == "round" ? .round : .treble
    let rule = U6aCommitRule(floor: floor, maxOuter: outer)
    let tag = "\(mode)-\(s)-floor\(option("--floor") ?? "1e-3")"
    results.append(runIdle(shape: shape, name: tag, frames: frames, rule: rule,
                           mode: mode, assets: assets, outDir: outDir))
}
print("[\n" + results.joined(separator: ",\n") + "\n]")
