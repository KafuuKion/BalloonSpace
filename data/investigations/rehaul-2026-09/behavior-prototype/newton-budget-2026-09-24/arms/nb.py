#!/usr/bin/env python3
"""newton-budget arm nb: census instrumentation and the outer-budget policies, applied to copies of the 479169a sources.

Usage: nb.py <dir with World.swift>. Every knob is read once per process from the environment; with NB_POLICY unset (or
base) and NB_CENSUS unset the solver is the unchanged one (the added per-outer quantities are computed from the linear
solution and feed back into nothing).

- NB_CENSUS=<path>: append one JSON line per committed or failed segment (time, h, split depth, reason, per island solve:
  bodies, outer count, island stop reason, per-outer q = max(|d|_inf / 1e-7 m, max_q |J_q d| / (1e-3 eps)) of the exact
  Newton direction d, accepted step scale, feasibility scale of the last evaluated candidate, friction rows; minimum
  triangle area ratio of the committed state per body).
- NB_POLICY=base|fail|adaptive|predict (outer budget B = configuration.outerIterationBudget, 8):
    base      unchanged: an island solve that uses B outers without converging is committed if it passes acceptance.
    fail      (a) such an island solve fails the segment (new stop reason budgetExhausted), which the existing split
              mechanism halves (maxSplitDepth 3).
    adaptive  (b) at outer k >= B the solve continues one more outer while q_{k-1} <= NB_RHO * q_{k-2} (geometric
              decrease of the exact correction), up to NB_CAP outers; otherwise it fails as in (a).
    predict   (c) at outer B the rate rho = (q_{B-1} / q_{B-1-w})^(1/w) (w = NB_WINDOW) predicts n = ceil(log q_{B-1} /
              -log rho) + 1 more outers; the budget is extended once to B + n when rho < 1 and B + n <= NB_CAP,
              otherwise (and when the extended budget runs out) it fails as in (a).
- NB_BUDGET=<n> replaces the default outer budget 8 of WorldConfiguration (runners that set it keep theirs); NB_TOL=<m>
  replaces the displacement tolerance 1e-7 m of the stop test (reference runs only).
- NB_COMMIT_AT_MAX=1: at the deepest split level (splitDepth == maxSplitDepth) a solve that fails only by the budget
  rule is committed as in base (acceptance checks unchanged), so the run goes on.
- NB_POLICY=extend: (e) the solve continues past B unconditionally up to NB_CAP outers; a solve that has not converged
  by then fails as in (a).
- NB_POLICY=stagnation: (f) as extend, but from outer 2w on (w = NB_WINDOW) it continues only while the smallest q of the
  last w outers is at most half the smallest q of the w outers before them; otherwise it fails as in (a).
- NB_POLICY=soft with NB_SOFT=<delta>: (d) one certificate outer at k = B: the full exact step is committed (stop reason
  completed, census "certified") when it is feasible and the Newton decrement -g.d <= delta^2 sum_p m_p / h^2; with
  NB_SOFT set, the same certificate also applies at every extension outer of the other policies.
"""
import sys

sys.path.insert(0, __file__.rsplit("/", 1)[0])
from common import edit

d = sys.argv[1]
p = f"{d}/World.swift"
helper = r'''

// MARK: newton-budget arm nb (census and outer-budget policies)

enum NB {
    static let environment = ProcessInfo.processInfo.environment
    static let policy = environment["NB_POLICY"] ?? "base"
    static let cap = Int(environment["NB_CAP"] ?? "") ?? 64
    static let rho = Double(environment["NB_RHO"] ?? "") ?? 0.7
    static let window = Int(environment["NB_WINDOW"] ?? "") ?? 3
    static let commitAtMax = environment["NB_COMMIT_AT_MAX"] == "1"
    static let budget = Int(environment["NB_BUDGET"] ?? "") ?? 8
    static let tolerance = Double(environment["NB_TOL"] ?? "") ?? Kernel.globalMaterialCorrectionTolerance
    /// Certificate distance delta (m) of NB_SOFT: 0 = off.
    static let soft = Double(environment["NB_SOFT"] ?? "") ?? 0.0
    nonisolated(unsafe) static var splitDepth = 0
    nonisolated(unsafe) static var maxSplitDepth = 3
    nonisolated(unsafe) static var islands: [String] = []
    static let census: FileHandle? = {
        guard let path = environment["NB_CENSUS"] else { return nil }
        if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
        let handle = FileHandle(forWritingAtPath: path)
        handle?.seekToEndOfFile()
        return handle
    }()
    static var enabled: Bool { census != nil }
    static func log(_ line: String) { census?.write((line + "\n").data(using: .utf8)!) }
    static func g(_ value: Double) -> String { value.isFinite ? String(format: "%.4g", value) : "null" }
    static func list(_ values: [Double]) -> String { "[" + values.map(g).joined(separator: ",") + "]" }

    /// Whether the solve may run outer iteration `k` (k >= limit); updates `limit`.
    static func extend(q: [Double], at k: Int, limit: inout Int, budget: Int) -> Bool {
        switch policy {
        case "adaptive":
            guard k < cap, q.count >= 2, q[k - 1] <= rho * q[k - 2] else { return false }
            limit = k + 1
            return true
        case "extend":
            guard k < cap else { return false }
            limit = k + 1
            return true
        case "stagnation":
            guard k < cap else { return false }
            if k >= 2 * window, q.count >= k {
                let recent = q[(k - window)..<k].min()!
                let before = q[(k - 2 * window)..<(k - window)].min()!
                guard recent <= 0.5 * before else { return false }
            }
            limit = k + 1
            return true
        case "soft":
            guard k == budget else { return false }
            limit = k + 1
            return true
        case "predict":
            guard k == budget, k < cap, q.count > window, q[k - 1] > 0.0 else { return false }
            let rate = pow(q[k - 1] / q[k - 1 - window], 1.0 / Double(window))
            guard rate < 1.0, rate > 0.0 else { return false }
            let remaining = q[k - 1] <= 1.0 ? 1 : Int((Foundation.log(q[k - 1]) / -Foundation.log(rate)).rounded(.up)) + 1
            guard k + remaining <= cap else { return false }
            limit = k + remaining
            return true
        default:
            return false
        }
    }
}
'''
edit(p, [
("budget default", "    var outerIterationBudget: Int = 8\n", "    var outerIterationBudget: Int = NB.budget\n"),
("tol 1", "                if maximumCorrection <= Kernel.globalMaterialCorrectionTolerance && slipCorrection <= slipTolerance",
 "                if (maximumCorrection <= NB.tolerance && slipCorrection <= slipTolerance || nbCertified)"),
("tol 2", "                    && maximumCorrection <= Kernel.globalMaterialCorrectionTolerance {", "                    && maximumCorrection <= NB.tolerance {"),
("reason", """    case acceptTriangleInfeasible

    var isSuccess""", """    case acceptTriangleInfeasible
    /// newton-budget arm: the island solve ran out of its outer budget without converging and the policy fails it.
    case budgetExhausted

    var isSuccess"""),
("outer fields", """    var frictionRows: Int = 0
}

struct WorldSegmentDiagnostic {""", """    var frictionRows: Int = 0
    /// newton-budget arm: q of the exact direction and the feasibility scale of the last evaluated candidate.
    var nbQ: Double = .nan
    var nbFeasibility: Double = .nan
}

struct WorldSegmentDiagnostic {"""),
("state", """        var carried: (system: GlobalEnergySystem, counts: WorldContactCounts)?
        for outerIteration in 0..<configuration.outerIterationBudget {
            let cpuStarted = clock()""", """        var carried: (system: GlobalEnergySystem, counts: WorldContactCounts)?
        var nbQ: [Double] = []
        var nbC: [Double] = []
        var nbD: [Double] = []
        var nbSoftCommitted = false
        var nbInertia = 0.0
        for k in layout.bodyIndices.indices {
            let state = bodies[layout.bodyIndices[k]].kernel.state
            for particle in 0..<layout.particleCounts[k] where layout.dofByParticle[layout.particleOffsets[k] + particle] >= 0 {
                nbInertia += 1.0 / state.inverseMasses[particle]
            }
        }
        nbInertia /= h * h
        var nbLimit = configuration.outerIterationBudget
        let nbRange = ["adaptive", "predict", "extend", "stagnation", "soft"].contains(NB.policy) ? max(configuration.outerIterationBudget + 1, NB.cap) : configuration.outerIterationBudget
        for outerIteration in 0..<nbRange {
            if outerIteration >= nbLimit && !NB.extend(q: nbQ, at: outerIteration, limit: &nbLimit, budget: configuration.outerIterationBudget) { break }
            let cpuStarted = clock()"""),
("q", """            var candidates = [(solution: linear.solution, predicted: 0)]
""", """            var nbCorrection = 0.0
            for particle in 0..<layout.particleCount {
                let base = layout.dofByParticle[particle]
                if base >= 0 { nbCorrection = max(nbCorrection, Vec2(x: linear.solution[base], y: linear.solution[base + 1]).length) }
            }
            var nbSlip = 0.0
            for row in friction {
                var relative = Vec2.zero
                for (k, particle) in row.frame.particles.enumerated() {
                    let base = layout.dofByParticle[particle]
                    if base >= 0 { relative += Vec2(x: linear.solution[base], y: linear.solution[base + 1]) * row.frame.coefficients[k] }
                }
                nbSlip = max(nbSlip, abs(Vec2.dot(row.frame.tangent, relative)))
            }
            nbC.append(nbCorrection)
            var nbDecrement = 0.0
            for dof in 0..<layout.dofCount { nbDecrement -= system.gradient[dof] * linear.solution[dof] }
            nbD.append(nbDecrement / (Kernel.globalMaterialCorrectionTolerance * Kernel.globalMaterialCorrectionTolerance * nbInertia))
            let nbCertified = NB.soft > 0.0 && outerIteration >= configuration.outerIterationBudget
                && nbDecrement <= NB.soft * NB.soft * nbInertia
            nbQ.append(max(nbCorrection / NB.tolerance, friction.isEmpty ? 0.0 : nbSlip / slipTolerance))
            var nbFeasibility = Double.nan
            defer {
                if outerDiagnostics.count == outerIteration + 1 {
                    outerDiagnostics[outerIteration].nbQ = nbQ[outerIteration]
                    outerDiagnostics[outerIteration].nbFeasibility = nbFeasibility
                }
            }
            var candidates = [(solution: linear.solution, predicted: 0)]
"""),
("feas", """                        feasibilityScale *= 0.9 * fraction
                    }
                }
""", """                        feasibilityScale *= 0.9 * fraction
                    }
                }
                nbFeasibility = feasibilityScale
"""),
("finish", """        return finish(stopReason, outerDiagnostics)
    }""", """        if stopReason == .completed && !nbSoftCommitted && NB.policy != "base" && !(NB.commitAtMax && NB.splitDepth >= NB.maxSplitDepth) {
            stopReason = .budgetExhausted
        }
        if NB.enabled {
            let scales = outerDiagnostics.map(\\.acceptedStepScale)
            let feasibility = outerDiagnostics.map(\\.nbFeasibility)
            let rows = outerDiagnostics.map { Double($0.frictionRows) }
            let cross = outerDiagnostics.map { Double($0.crossRows) }
            NB.islands.append("{\\"bodies\\":\\(layout.bodyIndices),\\"outers\\":\\(outerDiagnostics.count),\\"stop\\":\\"\\(stopReason.rawValue)\\",\\"q\\":\\(NB.list(nbQ)),\\"corr\\":\\(NB.list(nbC)),\\"dec\\":\\(NB.list(nbD)),\\"certified\\":\\(nbSoftCommitted),\\"scale\\":\\(NB.list(scales)),\\"feas\\":\\(NB.list(feasibility)),\\"frictionRows\\":\\(NB.list(rows)),\\"crossRows\\":\\(NB.list(cross)),\\"frictionFrames\\":\\(friction.count)}")
        }
        return finish(stopReason, outerDiagnostics)
    }"""),
("segment start", """    mutating func advanceSegment(h: Double, gravity: Vec2, splitDepth: Int) -> SegmentOutcome {
        let cpuStarted = clock()""", """    mutating func advanceSegment(h: Double, gravity: Vec2, splitDepth: Int) -> SegmentOutcome {
        let cpuStarted = clock()
        NB.splitDepth = splitDepth
        NB.maxSplitDepth = configuration.maxSplitDepth
        NB.islands = []"""),
("segment fail", """            var record = frozen(inertialTarget: y, initialIterate: iterate, h: h)
""", """            if NB.enabled {
                NB.log("{\\"kind\\":\\"fail\\",\\"t0\\":\\(time),\\"h\\":\\(h),\\"depth\\":\\(splitDepth),\\"reason\\":\\"\\(reason.rawValue)\\",\\"islands\\":[\\(NB.islands.joined(separator: ","))]}")
            }
            var record = frozen(inertialTarget: y, initialIterate: iterate, h: h)
"""),
("segment commit", """        return .committed(diagnostic)
    }""", """        if NB.enabled {
            let ratios = bodies.indices.map { b -> Double in
                let rest = bodies[b].kernel.reference.restPositions
                return bodies[b].kernel.reference.triangleConstraints.reduce(Double.infinity) { worst, t in
                    let indices = [t.i0, t.i1, t.i2]
                    return min(worst, Geometry.signedArea(positions: x[b], indices: indices) / Geometry.signedArea(positions: rest, indices: indices))
                }
            }
            NB.log("{\\"kind\\":\\"commit\\",\\"t0\\":\\(time - h),\\"h\\":\\(h),\\"depth\\":\\(splitDepth),\\"reason\\":\\"\\(solution.stopReason.rawValue)\\",\\"groups\\":\\(solution.islands),\\"minTriangleRatio\\":\\(NB.list(ratios)),\\"islands\\":[\\(NB.islands.joined(separator: ","))]}")
        }
        return .committed(diagnostic)
    }"""),
("seed triangle", """                    if bodies[layout.bodyIndices[k]].kernel.feasiblePredictionScale(positions: x0[k], displacements: displacement) < 1.0 {
""", """                    if bodies[layout.bodyIndices[k]].kernel.feasiblePredictionScale(positions: x0[k], displacements: displacement) < 1.0 {
                        if NB.enabled {
                            let kernel = bodies[layout.bodyIndices[k]].kernel
                            let rest = kernel.reference.restPositions
                            var worst = (scale: 2.0, ratio: 0.0, index: -1)
                            for (index, t) in kernel.reference.triangleConstraints.enumerated() {
                                let ids = [t.i0, t.i1, t.i2]
                                let sign = Geometry.signedArea(positions: rest, indices: ids) >= 0.0 ? 1.0 : -1.0
                                let scale = FeasibleAreaStep.scale(positions: ids.map { x0[k][$0] }, displacements: ids.map { displacement[$0] }, orientationSign: sign, minimumOrientedArea: t.referenceArea * TriangleShapeConstraint.minimumDeterminantF)
                                if scale < worst.scale {
                                    worst = (scale, Geometry.signedArea(positions: x0[k], indices: ids) / Geometry.signedArea(positions: rest, indices: ids), index)
                                }
                            }
                            let move = displacement.reduce(0.0) { max($0, $1.length) }
                            NB.log("{\\"kind\\":\\"seedTriangle\\",\\"t0\\":\\(time),\\"body\\":\\(k),\\"triangle\\":\\(worst.index),\\"scale\\":\\(NB.g(worst.scale)),\\"startRatio\\":\\(NB.g(worst.ratio)),\\"maxSeedMove\\":\\(NB.g(move))}")
                        }
"""),
("soft mark", """                    positions = trial
                    record(trial)
                    converged = true
                    break
                }
                var acceptedScale = feasibilityScale""", """                    positions = trial
                    record(trial)
                    converged = true
                    nbSoftCommitted = !(maximumCorrection <= NB.tolerance && slipCorrection <= slipTolerance)
                    break
                }
                var acceptedScale = feasibilityScale"""),
("soft reason", """            if converged {
                stopReason = .converged
                break
            }""", """            if converged {
                stopReason = nbSoftCommitted ? .completed : .converged
                break
            }"""),
])
open(p, "a").write(helper)
