import Foundation

/// 一个有限刚度能量项。行的语义见`UnifiedRows.swift`；单位SI。
///
/// `energy`必须是`appendRows`所报`value`（u = dU/dq）的真实势能：线搜索用`energy`之和判接受，
/// 收敛判据用`appendRows`的u与J算真实位置平衡残差，两者不一致时求解器会在一个不存在的极小值附近停住。
/// 位置不可行（区域面积翻转等）时`energy`返回`.infinity`，线搜索据此折半。
///
/// 能量项也可以发出`.unilateral`行（材料极限就是这样一条）。这类行的违约要进线搜索的merit，
/// 因此项还要提供只算违约、不算Jacobian的`unilateralViolation`（复核g5）。
public protocol UnifiedEnergyTerm: AnyObject {
    func energy(_ x: [Vector2]) -> Double
    func appendRows(_ x: [Vector2], into rows: inout [UnifiedRow])
    /// 本项发出的全部单向行的最大违约（正值表示违约），m。没有单向行时为0。
    func unilateralViolation(_ x: [Vector2]) -> Double
}

public extension UnifiedEnergyTerm {
    func unilateralViolation(_ x: [Vector2]) -> Double { 0 }
}

/// 一个子步的统一位置求解问题。
public struct UnifiedSubstepProblem {
    /// 子步起点x_n，m。必须是可行状态（每个顶点环有向面积保持原符号、无新自交）。
    public var start: [Vector2]
    /// 预测位置y = x_n + h·v_n + h²·M^-1·f_ext，m。
    public var predicted: [Vector2]
    /// 逐顶点惯性质量，kg。
    public var masses: [Double]
    /// 子步长h，s。
    public var dt: Double
    /// 有限刚度能量项（气体、材料、形态、抓取）。
    public var terms: [any UnifiedEnergyTerm]
    /// 硬约束行（墙、自接触），每外层在当前位置重算。
    public var hardRows: ([Vector2]) -> [UnifiedRow]
    /// 只算`hardRows`的最大违约、不算Jacobian，线搜索每个候选调用一次（复核g5）。
    public var hardViolation: ([Vector2]) -> Double
    /// 可行步长上限alpha∈(0, 1]：给定线段两端（`from`与整步终点`to`），
    /// 由每个顶点环的有向面积保持原符号与自交CCD决定。
    public var maxFeasibleStep: (_ from: [Vector2], _ to: [Vector2]) -> Double

    public init(start: [Vector2], predicted: [Vector2], masses: [Double], dt: Double,
                terms: [any UnifiedEnergyTerm],
                hardRows: @escaping ([Vector2]) -> [UnifiedRow] = { _ in [] },
                hardViolation: @escaping ([Vector2]) -> Double = { _ in 0 },
                maxFeasibleStep: @escaping (_ from: [Vector2], _ to: [Vector2]) -> Double = { _, _ in 1.0 }) {
        self.start = start
        self.predicted = predicted
        self.masses = masses
        self.dt = dt
        self.terms = terms
        self.hardRows = hardRows
        self.hardViolation = hardViolation
        self.maxFeasibleStep = maxFeasibleStep
    }
}

/// 收敛门限。全部按真实物理量给，不看内层冻结残差。
public struct UnifiedSolveTolerances: Sendable {
    /// 真实位置平衡残差上限，N。静置场景与瞬态场景的取法见两个静态方法。
    public var force: Double = 1e-6
    /// 单向约束允许的最大穿入，m（判绿口径是接触间距`rSpacing`的1%）。
    public var gap: Double = 1e-9
    /// 外层重新线性化次数上限。
    public var maxOuter: Int = 64
    /// 每次外层的内层扫掠次数。
    public var innerSweeps: Int = 96
    /// 线搜索最小步长，低于它判`lineSearchExhausted`。
    public var minStep: Double = 1.0 / 1_048_576.0
    /// Armijo系数c。
    public var armijo: Double = 1e-4

    public init() {}

    /// 静置场景的残差门（复核f2）：残差换算成一个子步能产生的稳态形变速度，
    /// `r·h/m·k/(1-k) <= 0.002 m/s`，`k = velocityRetentionPerSecond^h`。
    public static func restingForceGate(mass: Double, dt: Double, retentionPerSecond: Double,
                                        speed: Double = 0.002) -> Double {
        let k = pow(Swift.max(retentionPerSecond, 1e-12), dt)
        guard k < 1 else { return speed * mass / dt }
        return speed * mass / dt * (1 - k) / k
    }

    /// 瞬态场景的残差门（复核f3）：一个子步的位置修正不超过2e-4 m，`r <= m·2e-4/h`。
    public static func transientForceGate(mass: Double, dt: Double, displacement: Double = 2e-4) -> Double {
        mass * displacement / dt
    }
}

/// 统一位置求解器：外层在当前x重新线性化，内层对同一冻结二次问题累计乘子。
///
/// 推导见`docs/handoff/solver-principles-2026-09-19.md`§五。内层每条能量行必须累计柔度项
/// `a·lambda`，漏掉它会把有限弹簧解成硬约束（`data/investigations/rehaul-2026-09/nonlinear-energy/`
/// 的活塞与压墙两例是这条的红绿证据）。
///
/// 线搜索用l1精确罚merit加Armijo（复核e1）：`M(x) = Phi(x) + mu·Σ max(0, -C_i)`，
/// `mu = 2·max|lambda_i|/h² + 1 N`必须严格大于本外层最大反力，否则极小会落在墙下方。
/// 原来的「Phi不增且违约不增」在可行域外必然停滞：活塞压墙例从x = 0.30起步时，任何朝墙走的候选
/// 都同时增大Phi，判据把它全部拒掉。
public enum UnifiedSolver {

    /// 求一个子步。未通过收敛门时返回当前位置并在报告里写明拒绝原因，不以任何限幅判绿。
    public static func solve(_ p: UnifiedSubstepProblem,
                             tolerances: UnifiedSolveTolerances = UnifiedSolveTolerances())
        -> (positions: [Vector2], report: UnifiedSolveReport) {
        let clock = Date()
        var report = UnifiedSolveReport()
        let n = p.start.count
        let h = p.dt
        guard n > 0, h > 0, p.predicted.count == n, p.masses.count == n else {
            report.rejection = .invalidProblem
            report.seconds = -clock.timeIntervalSinceNow
            return (p.start, report)
        }
        let h2 = h * h
        var x = p.start

        var reactions: [Double] = []
        var reactionRows: [UnifiedRow] = []

        for outer in 0..<tolerances.maxOuter {
            report.outerIterations = outer + 1
            var rows: [UnifiedRow] = []
            for term in p.terms { term.appendRows(x, into: &rows) }
            rows.append(contentsOf: p.hardRows(x))
            // 约束行（材料极限来自能量项，墙与自接触来自hardRows）统一记账：真实平衡残差要扣它们的反力。
            let constraintIndices = rows.indices.filter { rows[$0].kind != .energy }

            // d0 = y - x - W·Σ(k == 0 ? u·J : 0)
            var d = [Vector2](repeating: .zero, count: n)
            for i in 0..<n { d[i] = p.predicted[i] - x[i] }
            for row in rows where row.kind == .energy && row.curvature <= 0 {
                for (m, i) in row.indices.enumerated() {
                    d[i] = d[i] - row.jacobian[m] * (h2 * row.value / p.masses[i])
                }
            }

            var multipliers = [Double](repeating: 0, count: rows.count)
            let diagonals = rows.map { $0.diagonal(masses: p.masses) }
            for _ in 0..<tolerances.innerSweeps {
                report.innerSweeps += 1
                for (r, row) in rows.enumerated() {
                    let denom0 = diagonals[r]
                    switch row.kind {
                    case .energy:
                        guard row.curvature > 0 else { continue }
                        let alpha = 1.0 / (row.curvature * h2)
                        let c = row.value / row.curvature + row.dot(d)
                        let denom = denom0 + alpha
                        if denom <= 1e-300 { continue }
                        let delta = -(c + alpha * multipliers[r]) / denom
                        multipliers[r] += delta
                        apply(row: row, delta: delta, masses: p.masses, into: &d)
                    case .unilateral:
                        if denom0 <= 1e-300 { continue }
                        let c = row.value + row.dot(d)
                        let next = Swift.max(0, multipliers[r] - c / denom0)
                        let delta = next - multipliers[r]
                        multipliers[r] = next
                        apply(row: row, delta: delta, masses: p.masses, into: &d)
                    case .bilateral:
                        if denom0 <= 1e-300 { continue }
                        let c = row.value + row.dot(d)
                        let delta = -c / denom0
                        multipliers[r] += delta
                        apply(row: row, delta: delta, masses: p.masses, into: &d)
                    }
                }
            }

            // l1精确罚系数：严格大于本外层最大反力
            var maxReaction = 0.0
            for r in constraintIndices { maxReaction = Swift.max(maxReaction, abs(multipliers[r]) / h2) }
            let mu = 2.0 * maxReaction + 1.0

            let phi0 = objective(p, at: x)
            let violation0 = violation(p, at: x)
            let merit0 = phi0 + mu * violation0
            // merit的方向导数：Phi的梯度（惯性项加各能量项，缺一不可——只算能量项时Armijo会用一个
            // 与真实下降量不同数量级的门，活塞例在残差2.5e-4 N处就被判线搜索耗尽）
            // 加上已违约行（与恰好在边界上、还要往外走的行）的次梯度。
            var slope = 0.0
            for i in 0..<n {
                let g = (x[i] - p.predicted[i]) * (p.masses[i] / h2)
                slope += g.x * d[i].x + g.y * d[i].y
            }
            for row in rows where row.kind == .energy {
                slope += row.value * row.dot(d)
            }
            for r in constraintIndices {
                let row = rows[r]
                guard row.kind == .unilateral else { continue }
                let jd = row.dot(d)
                if row.value < 0 { slope -= mu * jd } else if row.value == 0 { slope += mu * Swift.max(0, -jd) }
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
            while step > tolerances.minStep {
                for i in 0..<n { candidate[i] = x[i] + d[i] * step }
                let phi = objective(p, at: candidate)
                if phi.isFinite {
                    sawFinite = true
                    let merit = phi + mu * violation(p, at: candidate)
                    if merit <= merit0 + tolerances.armijo * step * slope {
                        accepted = true
                        break
                    }
                }
                step *= 0.5
                report.objectiveBacktracks += 1
            }
            if !accepted {
                measure(&report, problem: p, at: x, reactions: reactions, reactionRows: reactionRows, h2: h2)
                report.converged = false
                // 全部候选都算不出有限目标 → 状态本身非法（面积翻转、NaN）；否则是Armijo条件折半到下限
                report.rejection = sawFinite ? .lineSearchExhausted : .nonFiniteState
                report.seconds = -clock.timeIntervalSinceNow
                return (x, report)
            }
            x = candidate

            // 反力取内层乘子除以h²。步长不满1时线性化点与末位置不同，这是一阶近似；
            // 收敛附近步长为1，近似消失。不把它清零：清零会让被钉住或压在墙上的顶点
            // 整份反力都留在残差里（round钉气嘴的静态例因此报出80 N的假残差）。
            reactionRows = constraintIndices.map { rows[$0] }
            reactions = constraintIndices.map { multipliers[$0] / h2 }

            measure(&report, problem: p, at: x, reactions: reactions, reactionRows: reactionRows, h2: h2)
            if report.maxForceResidual <= tolerances.force,
               report.maxUnilateralViolation <= tolerances.gap {
                report.converged = true
                report.rejection = nil
                break
            }
        }
        if !report.converged { report.rejection = report.rejection ?? .maxOuterReached }
        report.seconds = -clock.timeIntervalSinceNow
        return (x, report)
    }

    @inline(__always)
    private static func apply(row: UnifiedRow, delta: Double, masses: [Double], into d: inout [Vector2]) {
        if delta == 0 { return }
        for (m, i) in row.indices.enumerated() {
            d[i] = d[i] + row.jacobian[m] * (delta / masses[i])
        }
    }

    /// 真实总目标Phi(x) = 惯性 + 各能量项精确值。
    public static func objective(_ p: UnifiedSubstepProblem, at x: [Vector2]) -> Double {
        let h2 = p.dt * p.dt
        var total = 0.0
        for i in 0..<x.count {
            let o = x[i] - p.predicted[i]
            total += 0.5 * p.masses[i] * (o.x * o.x + o.y * o.y) / h2
        }
        if !total.isFinite { return .infinity }
        for term in p.terms {
            let e = term.energy(x)
            if !e.isFinite { return .infinity }
            total += e
        }
        return total
    }

    /// 全部单向行的最大违约，m：能量项自报（材料极限）加`hardViolation`（墙、自接触）。
    public static func violation(_ p: UnifiedSubstepProblem, at x: [Vector2]) -> Double {
        var worst = Swift.max(0, p.hardViolation(x))
        for term in p.terms { worst = Swift.max(worst, Swift.max(0, term.unilateralViolation(x))) }
        return worst
    }

    private static func maxViolation(_ rows: [UnifiedRow]) -> Double {
        var worst = 0.0
        for row in rows where row.kind == .unilateral {
            worst = Swift.max(worst, -row.value)
        }
        return worst
    }

    /// 真实位置平衡残差（含惯性、全部能量梯度与已知硬行反力）、最大穿入与互补读数。
    /// 能量梯度在当前位置重算；反力沿用本外层线性化点的乘子（步长不满1时是一阶近似）。
    /// 行数对不上（活动集变了）时不扣反力也不报互补，残差因此偏大，判为未收敛。
    private static func measure(_ report: inout UnifiedSolveReport, problem p: UnifiedSubstepProblem,
                                at x: [Vector2], reactions: [Double], reactionRows: [UnifiedRow], h2: Double) {
        let n = x.count
        var residual = [Vector2](repeating: .zero, count: n)
        for i in 0..<n {
            residual[i] = (x[i] - p.predicted[i]) * (p.masses[i] / h2)
        }
        var rows: [UnifiedRow] = []
        for term in p.terms { term.appendRows(x, into: &rows) }
        rows.append(contentsOf: p.hardRows(x))
        for row in rows where row.kind == .energy {
            for (m, i) in row.indices.enumerated() {
                residual[i] = residual[i] + row.jacobian[m] * row.value
            }
        }
        if reactions.count == reactionRows.count {
            for (r, row) in reactionRows.enumerated() where reactions[r] != 0 {
                for (m, i) in row.indices.enumerated() {
                    residual[i] = residual[i] - row.jacobian[m] * reactions[r]
                }
            }
        }
        var worst = 0.0
        for v in residual { worst = Swift.max(worst, Swift.max(abs(v.x), abs(v.y))) }
        report.maxForceResidual = worst.isFinite ? worst : .infinity

        report.maxUnilateralViolation = Swift.max(maxViolation(rows), violation(p, at: x))
        let fresh = rows.filter { $0.kind != .energy }
        var complementarity = 0.0
        if reactions.count == fresh.count {
            for (r, row) in fresh.enumerated() {
                complementarity = Swift.max(complementarity, abs(row.value * reactions[r]))
            }
        }
        report.maxComplementarity = complementarity
    }
}

/// 有向多边形面积梯度（复用`PolygonMath.signedArea`的口径，不取绝对值）：
/// `∂A/∂x_i = 0.5(y_next - y_prev)`、`∂A/∂y_i = -0.5(x_next - x_prev)`，单位m。
public enum UnifiedAreaGradient {
    public static func gradient(_ positions: [Vector2], indices: [Int]) -> [Vector2] {
        let n = indices.count
        var out = [Vector2](repeating: .zero, count: n)
        if n < 3 { return out }
        for k in 0..<n {
            let prev = positions[indices[(k + n - 1) % n]]
            let next = positions[indices[(k + 1) % n]]
            out[k] = Vector2(x: 0.5 * (next.y - prev.y), y: -0.5 * (next.x - prev.x))
        }
        return out
    }
}

/// 逐顶点环的有向面积符号可行步长（复核e2）：外环为正、每个孔环为负，按`loopRanges`逐环检查。
/// 不能按区域净面积检查——treble的孔只占区域净面积的0.97%，孔环整个翻过去也看不出来。
/// 自交CCD由U2的`UnifiedContactRows`提供，这里只做符号保护。
public enum UnifiedLoopFeasibility {
    public static func maxStep(_ balloon: SoftBalloon, from: [Vector2], to: [Vector2],
                               minimumFraction: Double = 0.5, halvings: Int = 24) -> Double {
        var signs: [Double] = []
        signs.reserveCapacity(balloon.loopRanges.count)
        for range in balloon.loopRanges {
            let ring = (0..<range.count).map { from[range.start + $0] }
            signs.append(PolygonMath.signedArea(ring))
        }
        var alpha = 1.0
        var candidate = from
        for _ in 0..<halvings {
            for i in 0..<from.count { candidate[i] = from[i] + (to[i] - from[i]) * alpha }
            var ok = true
            for (li, range) in balloon.loopRanges.enumerated() {
                let ring = (0..<range.count).map { candidate[range.start + $0] }
                let area = PolygonMath.signedArea(ring)
                if signs[li] >= 0 ? !(area > minimumFraction * signs[li])
                                  : !(area < minimumFraction * signs[li]) {
                    ok = false
                    break
                }
            }
            if ok { return alpha }
            alpha *= 0.5
        }
        return alpha
    }
}
