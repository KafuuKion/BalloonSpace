#!/usr/bin/env python3
"""perf-struct arm outer (changes numbers when a knob is set): Newton stopping rule, seed warm start and outer budget.

Environment knobs, all read once per process (unset = the unchanged solver, bitwise the base):
- STRUCT_TOL=<m>: max-norm correction tolerance instead of Kernel.globalMaterialCorrectionTolerance (1e-7 m).
- STRUCT_DELTA=<m>: energy stopping rule instead of the max-norm one: an outer iteration whose Newton decrement
  lambda^2 = -g . dx = g^T K^-1 g satisfies lambda^2 <= delta^2 * sum_p m_p / h^2 (the remaining energy error is at most
  that of a rigid correction of size delta) takes the full step, if feasible, and stops, like the max-norm branch.
- STRUCT_WARM=1: the seed search starts from w = y + (h / h_prev)^2 (x_prev - y_prev) instead of y, where x_prev - y_prev
  is the committed Newton correction of the previous piece (contact and material forces times h^2/m, which persist in
  resting contact); the Newton energy keeps the true inertial target y. The first piece, and any piece after a change of
  body particle counts, uses y.
- STRUCT_BUDGET=<n>: outerIterationBudget (default 8).
- STRUCT_CHORD=<m>: chord Newton (portable backend): an outer iteration whose predecessor in the same island solve had
  a max correction below <m> solves with the previous numeric K0 factor (the low-rank Schur rows, the gradient and the
  line search are those of the current iterate), skipping the factorization; K0 values are still assembled.
"""
import sys
from common import edit

d = sys.argv[1]
helper = '''

// MARK: perf-struct outer-iteration knobs (arm outer)

enum StructOuter {
    static let environment = ProcessInfo.processInfo.environment
    static let tolerance: Double = Double(environment["STRUCT_TOL"] ?? "") ?? Kernel.globalMaterialCorrectionTolerance
    static let delta: Double? = Double(environment["STRUCT_DELTA"] ?? "")
    static let warm = environment["STRUCT_WARM"] == "1"
    static let budget: Int? = Int(environment["STRUCT_BUDGET"] ?? "")
    static let chord: Double? = Double(environment["STRUCT_CHORD"] ?? "")
}
'''
p = f"{d}/World.swift"
edit(p, [
("stored", """struct World {
""", """struct World {
    /// perf-struct warm start: committed Newton correction x - y of the previous piece and its h.
    var structLastCorrection: [[Vec2]]?
    var structLastH = 1.0
"""),
("budget", "        for outerIteration in 0..<configuration.outerIterationBudget {\n            let cpuStarted = clock()",
 "        for outerIteration in 0..<(StructOuter.budget ?? configuration.outerIterationBudget) {\n            let cpuStarted = clock()"),
("chord state", """        var carried: (system: GlobalEnergySystem, counts: WorldContactCounts)?
        for outerIteration in 0..<""", """        var carried: (system: GlobalEnergySystem, counts: WorldContactCounts)?
        var structPreviousCorrection = Double.infinity
        for outerIteration in 0..<"""),
("chord solve", "            guard let linear = Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern, residualCheck: diagnostics.linearResidual) else {",
 "            let structReuse = StructOuter.chord.map { structPreviousCorrection < $0 } ?? false\n            guard let linear = Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern, residualCheck: diagnostics.linearResidual, structReuseFactor: structReuse) else {"),
("chord record", "            let maximumCorrection = displacements.reduce(0.0) { max($0, $1.length) }\n",
 "            let maximumCorrection = displacements.reduce(0.0) { max($0, $1.length) }\n            structPreviousCorrection = maximumCorrection\n"),
("criterion", """            if maximumCorrection <= Kernel.globalMaterialCorrectionTolerance && feasibilityScale == 1.0 {""",
 """            var structConverged = maximumCorrection <= StructOuter.tolerance
            if let delta = StructOuter.delta {
                var decrement = 0.0
                for dof in 0..<layout.dofCount { decrement -= system.gradient[dof] * linear.solution[dof] }
                var inertia = 0.0
                for k in layout.bodyIndices.indices {
                    let state = bodies[layout.bodyIndices[k]].kernel.state
                    for particle in 0..<layout.particleCounts[k] where layout.dofByParticle[layout.particleOffsets[k] + particle] >= 0 {
                        inertia += 1.0 / state.inverseMasses[particle] / (h * h)
                    }
                }
                structConverged = decrement <= delta * delta * inertia
            }
            if structConverged && feasibilityScale == 1.0 {"""),
("warm seed", """            let seed = trial.feasibleSeed(x0: x0, y: y, from: frames0, to: frames1)""",
 """            var seedTarget = y
            if StructOuter.warm, let last = structLastCorrection, last.count == y.count,
               zip(last, y).allSatisfy({ $0.count == $1.count }) {
                let c = (h / structLastH) * (h / structLastH)
                seedTarget = y.indices.map { b in y[b].indices.map { i in y[b][i] + last[b][i] * c } }
            }
            let seed = trial.feasibleSeed(x0: x0, y: seedTarget, from: frames0, to: frames1)"""),
("warm store", """        trial.inputs.clearGrabSwitches()
        trial.hands.commitPiece()
        self = trial""", """        trial.inputs.clearGrabSwitches()
        trial.hands.commitPiece()
        trial.structLastCorrection = x.indices.map { b in x[b].indices.map { x[b][$0] - y[b][$0] } }
        trial.structLastH = h
        self = trial"""),
])
open(p, "a").write(helper)
edit(f"{d}/Kernel.swift", [
("reuse param", """        pattern: inout GlobalSparsePattern,
        residualCheck: Bool = true
    ) -> SparseSolveResult? {""", """        pattern: inout GlobalSparsePattern,
        residualCheck: Bool = true,
        structReuseFactor: Bool = false
    ) -> SparseSolveResult? {"""),
("reuse factor", "            guard pattern.portableFactorization!.factorize(values: values) else { return nil }",
 "            guard (structReuseFactor && pattern.portableFactorization!.isFactorized) || pattern.portableFactorization!.factorize(values: values) else { return nil }"),
])
