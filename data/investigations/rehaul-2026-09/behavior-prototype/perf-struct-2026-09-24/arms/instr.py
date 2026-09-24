#!/usr/bin/env python3
"""perf-struct 2026-09-24: timer buckets and the per-outer trace on a copy of the main 32e8405 Kernel.swift/World.swift.

Usage: instr.py <dir>. Only prof(...) wrappers, Prof.state.enter/exit pairs and Trace.add calls (which read values the
solver already computed) are added; every numeric statement keeps its operands and order. Run after an optimization
arm's script when a combined instrumented arm is wanted (edits that no longer match are skipped with a note when
optional).
"""
import sys
from common import replace_once

d = sys.argv[1]
optional_misses = []


def rep(text, old, new, label, optional=False):
    if optional and text.count(old) != 1:
        optional_misses.append(label)
        return text
    return replace_once(text, old, new, label)


def rep_pair(text, variants, label):
    """First variant (a list of (old, new) edits) whose every old string matches exactly once; applied as a whole."""
    for edits in variants:
        if all(text.count(old) == 1 for old, _ in edits):
            for old, new in edits:
                text = text.replace(old, new)
            return text
    optional_misses.append(label)
    return text


def rep_any(text, variants, label):
    """First (old, new) variant that matches exactly once; a timer pair is always one variant, so it opens and closes together."""
    for old, new in variants:
        if text.count(old) == 1:
            return text.replace(old, new)
    optional_misses.append(label)
    return text


# ------------------------------------------------------------------ World.swift
p = f"{d}/World.swift"
w = open(p).read()

w = rep_any(w, [(f"            let (system, counts) = carried ?? assemble(layout: layout, positions: positions, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external{s})",
                  f"            let (system, counts) = carried ?? prof(\"newtonAssemble\") {{ assemble(layout: layout, positions: positions, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external{s}) }}")
                 for s in ["", ", scatterPattern: structScatter"]], "newton assemble")
w = rep(w, "            guard let linear = Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern, residualCheck: diagnostics.linearResidual) else {",
        "            guard let linear = prof(\"linear\", { Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern, residualCheck: diagnostics.linearResidual) }) else {",
        "linear", optional=True)
w = rep_any(w, [(f"""            let maximumCorrection = displacements.reduce(0.0) {{ max($0, $1.length) }}
{s}            var materialScale = 1.0""", f"""            let maximumCorrection = displacements.reduce(0.0) {{ max($0, $1.length) }}
{s}            Prof.state.enter("triangle")
            var materialScale = 1.0""") for s in ["", "            structPreviousCorrection = maximumCorrection\n"]], "triangle open")
w = rep(w, """            var feasibilityScale = materialScale
            if contactCCD && materialScale > 0.0 {
                let materialLimitedDisplacements = displacements.map { $0 * materialScale }
                if let fraction = earliestContactFraction(layout: layout, positions: positions, displacements: materialLimitedDisplacements, external: external) {
                    feasibilityScale *= 0.9 * fraction
                }
            }""", """            Prof.state.exit()
            var feasibilityScale = materialScale
            var traceCCD = -1.0
            if contactCCD && materialScale > 0.0 {
                let materialLimitedDisplacements = displacements.map { $0 * materialScale }
                if let fraction = prof("ccd", { earliestContactFraction(layout: layout, positions: positions, displacements: materialLimitedDisplacements, external: external) }) {
                    traceCCD = fraction
                    feasibilityScale *= 0.9 * fraction
                }
            }
            // Trace: rigorous bound on this outer's correction from the gradient alone, |dx_p| <= sqrt(g^T C^-1 g / c_min)
            // with C = diag(m/h^2) <= K (drag, material rows and low-rank rows are positive semidefinite).
            var traceGCG = 0.0
            var traceCMin = Double.infinity
            for k in layout.bodyIndices.indices {
                let state = bodies[layout.bodyIndices[k]].kernel.state
                for particle in 0..<layout.particleCounts[k] {
                    let base = layout.dofByParticle[layout.particleOffsets[k] + particle]
                    if base < 0 { continue }
                    let c = 1.0 / state.inverseMasses[particle] / (h * h)
                    traceCMin = min(traceCMin, c)
                    traceGCG += (system.gradient[base] * system.gradient[base] + system.gradient[base + 1] * system.gradient[base + 1]) / c
                }
            }
            let traceBound = (traceGCG / traceCMin).squareRoot()
            func traceAdd(_ accepted: Double, _ halvings: Int, _ after: Double, _ kind: Double) {
                Trace.add([Double(islandIndex), Double(layout.dofCount), Double(system.lowRankRows.count), Double(outerIteration),
                           maximumCorrection, materialScale, traceCCD, feasibilityScale, accepted, Double(halvings), traceBound,
                           gradientNormSquared.squareRoot(), system.energy, after, kind, Double(counts.crossRows),
                           Double(counts.groundRows), Double(counts.selfRows), Double(system.rows.count)])
            }""", "ccd and trace")
w = rep(w, """                outerDiagnostics.append(diagnostic(
                    after: diagnostics.convergedEnergy ? energy(trial) : .nan, scale: 1.0,
                    residual: linear.residualNorm, relative: linear.relativeResidual
                ))""", """                outerDiagnostics.append(diagnostic(
                    after: diagnostics.convergedEnergy ? prof("convergedEnergy", { energy(trial) }) : .nan, scale: 1.0,
                    residual: linear.residualNorm, relative: linear.relativeResidual
                ))
                traceAdd(1.0, 0, .nan, 1.0)""", "converged energy")
w = rep(w, """            var acceptedAssembly: (system: GlobalEnergySystem, counts: WorldContactCounts)?
            while acceptedScale >= Double.ulpOfOne {""", """            var acceptedAssembly: (system: GlobalEnergySystem, counts: WorldContactCounts)?
            var traceHalvings = 0
            while acceptedScale >= Double.ulpOfOne {""", "halvings")
w = rep_any(w, [(f"                let trialAssembly = assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external{s})",
                  f"                let trialAssembly = prof(\"lineSearchAssemble\") {{ assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external{s}) }}")
                 for s in ["", ", scatterPattern: structScatter"]], "line search assemble")
w = rep(w, """                acceptedScale *= 0.5
            }
            outerDiagnostics.append(diagnostic(""", """                acceptedScale *= 0.5
                traceHalvings += 1
            }
            traceAdd(acceptedPositions == nil ? 0.0 : acceptedScale, traceHalvings, acceptedEnergy, acceptedPositions == nil ? 2.0 : 0.0)
            outerDiagnostics.append(diagnostic(""", "trace line search")

# assemble
w = rep_pair(w, [
    [("""            let body = bodies[layout.bodyIndices[k]]
            let part = body.kernel.makeGlobalEnergySystem(""", """            let body = bodies[layout.bodyIndices[k]]
            Prof.state.enter("bodySystem")
            let part = body.kernel.makeGlobalEnergySystem("""),
     ("""            counts.selfRows += part.lowRankRows.count - areaRows
            guard var merged = system else {""", """            counts.selfRows += part.lowRankRows.count - areaRows
            Prof.state.exit()
            guard var merged = system else {""")],
    [("""        var system: GlobalEnergySystem?
        let parts = StructParallel.map(layout.bodyIndices.count) { k in""", """        var system: GlobalEnergySystem?
        Prof.state.enter("bodySystem")
        let parts = StructParallel.map(layout.bodyIndices.count) { k in"""),
     ("""        }
        for k in layout.bodyIndices.indices {
            let part = parts[k]""", """        }
        Prof.state.exit()
        for k in layout.bodyIndices.indices {
            let part = parts[k]""")],
], "body system")
w = rep(w, """            merged.energy += part.energy
            for dof in 0..<layout.dofCount {""", """            Prof.state.enter("merge")
            merged.energy += part.energy
            for dof in 0..<layout.dofCount {""", "merge open")
w = rep(w, """            merged.lowRankRows.append(contentsOf: part.lowRankRows)
            system = merged
        }""", """            merged.lowRankRows.append(contentsOf: part.lowRankRows)
            system = merged
            Prof.state.exit()
        }""", "merge close")
w = rep_any(w, [
    ("                counts.crossRows += Self.addContact(crossContact(layout: layout, positions: positions, first: first, second: second), to: &total)",
     "                counts.crossRows += prof(\"cross\") { Self.addContact(crossContact(layout: layout, positions: positions, first: first, second: second), to: &total) }"),
    ("""        let crossContributions = StructParallel.map(crossPairs.count) { i in
            crossContact(layout: layout, positions: positions, first: crossPairs[i].0, second: crossPairs[i].1)
        }""", """        let crossContributions = prof("cross") { StructParallel.map(crossPairs.count) { i in
            crossContact(layout: layout, positions: positions, first: crossPairs[i].0, second: crossPairs[i].1)
        } }"""),
], "cross")
w = rep(w, "                let contact = groundContact(layout: layout, positions: positions, body: body, ground: ground)\n                total.energy += contact.energy",
        "                let contact = prof(\"ground\") { groundContact(layout: layout, positions: positions, body: body, ground: ground) }\n                total.energy += contact.energy",
        "ground")

# segment
w = rep(w, "        let y = trial.bodies.map { $0.kernel.globalInertialTarget(h: h, gravity: gravity * $0.weightRatio) }",
        "        let y = prof(\"predict\") { trial.bodies.map { $0.kernel.globalInertialTarget(h: h, gravity: gravity * $0.weightRatio) } }", "predict", optional=True)
w = rep(w, "            let seed = trial.feasibleSeed(x0: x0, y: y, from: frames0, to: frames1)",
        "            let seed = prof(\"seed\") { trial.feasibleSeed(x0: x0, y: y, from: frames0, to: frames1) }", "seed", optional=True)
w = rep(w, "        let solution = trial.solveSegment(initialIterate: z, inertialTarget: y, h: h, external: frames1)",
        "        let solution = prof(\"solveSegment\") { trial.solveSegment(initialIterate: z, inertialTarget: y, h: h, external: frames1) }", "solveSegment", optional=True)
w = rep(w, "        let accepted = trial.acceptance(x0: x0, x: x, from: frames0, to: frames1, via: polyline)",
        "        let accepted = prof(\"acceptance\") { trial.acceptance(x0: x0, x: x, from: frames0, to: frames1, via: polyline) }", "acceptance")
w = rep(w, """        let ledger = diagnostics.ledger
            ? trial.segmentLedger(x0: x0, x1: x, from: frames0, to: frames1, h: h, polylineSeed: accepted.polylineLegs > 0 ? z : nil)""",
        """        let ledger = diagnostics.ledger
            ? prof("ledger", { trial.segmentLedger(x0: x0, x1: x, from: frames0, to: frames1, h: h, polylineSeed: accepted.polylineLegs > 0 ? z : nil) })""", "ledger")
w = rep(w, "        var diagnostic = segmentDiagnostic(solution: solution, reason: solution.stopReason, positions: x, h: h, cpuStarted: cpuStarted)",
        "        var diagnostic = prof(\"segDiag\") { segmentDiagnostic(solution: solution, reason: solution.stopReason, positions: x, h: h, cpuStarted: cpuStarted) }", "segDiag")
w = rep(w, "        if let violation = endStateViolation(bodies.map(\\.kernel.state.positions)) {",
        "        if let violation = prof(\"stepCheck\", { endStateViolation(bodies.map(\\.kernel.state.positions)) }) {", "step check")
w = rep(w, "    func makeLayout(bodyIndices: [Int], external: [ExternalFrame]? = nil) -> IslandLayout {",
        "    func makeLayout(bodyIndices: [Int], external: [ExternalFrame]? = nil) -> IslandLayout {\n        prof(\"layout\") { makeLayout__body(bodyIndices: bodyIndices, external: external) }\n    }\n\n    func makeLayout__body(bodyIndices: [Int], external: [ExternalFrame]? = nil) -> IslandLayout {", "layout")
open(p, "w").write(w)

# ------------------------------------------------------------------ Kernel.swift
p = f"{d}/Kernel.swift"
k = open(p).read()
factor_forms = ["pattern.portableFactorization!.factorize(values: values)",
                "(structReuseFactor && pattern.portableFactorization!.isFactorized) || pattern.portableFactorization!.factorize(values: values)"]
scatter_forms = ["var values = Array(repeating: 0.0, count: pattern.rowIndices.count)",
                 "var values = system.structK0Values ?? Array(repeating: 0.0, count: pattern.rowIndices.count)"]
SOLVE_OLD = """
        if pattern.portableFactorization != nil {
            guard %FACTOR% else { return nil }
            let solvedColumns = [pattern.portableFactorization!.solve(system.baseGradient)]
                + pattern.portableFactorization!.solve(sparseRightHandSides: system.lowRankRows.map { row in
                    (indices: row.jacobian.map(\\.dof), values: row.jacobian.map(\\.value))
                })"""
SOLVE_NEW = """
        Prof.state.exit()
        if pattern.portableFactorization != nil {
            guard prof("factor", { %FACTOR% }) else { return nil }
            let solvedColumns = [prof("denseRHS") { pattern.portableFactorization!.solve(system.baseGradient) }]
                + prof("lowRankRHS") { pattern.portableFactorization!.solve(sparseRightHandSides: system.lowRankRows.map { row in
                    (indices: row.jacobian.map(\\.dof), values: row.jacobian.map(\\.value))
                }) }"""
k = rep_pair(k, [
    [("        if count == 0 { return SparseSolveResult(solution: [], residualNorm: 0.0, relativeResidual: 0.0) }\n        " + s,
      "        if count == 0 { return SparseSolveResult(solution: [], residualNorm: 0.0, relativeResidual: 0.0) }\n        Prof.state.enter(\"scatter\")\n        " + s),
     (SOLVE_OLD.replace("%FACTOR%", f), SOLVE_NEW.replace("%FACTOR%", f))]
    for s in scatter_forms for f in factor_forms
], "scatter and portable solve")
k = rep(k, """        var solution = z.map { -$0 }
        if !system.lowRankRows.isEmpty {""", """        var solution = z.map { -$0 }
        Prof.state.enter("schurSmall")
        if !system.lowRankRows.isEmpty {""", "schur open", optional=True)
k = rep(k, """            let lambda = zip(scales, scaledSolution).map(*)
            for row in 0..<lowRankCount {""", """            let lambda = zip(scales, scaledSolution).map(*)
            Prof.state.exit()
            Prof.state.enter("schurBack")
            for row in 0..<lowRankCount {""", "schur back", optional=True)
k = rep(k, """        }

        if !residualCheck { return SparseSolveResult(solution: solution, residualNorm: .nan, relativeResidual: .nan) }""", """        }
        Prof.state.exit()

        if !residualCheck { return SparseSolveResult(solution: solution, residualNorm: .nan, relativeResidual: .nan) }""", "schur close", optional=True)
k = rep(k, """        for index in reference.triangleConstraints.indices {
            let constraint = reference.triangleConstraints[index]
            let metric = activeShapeMetrics[index]
            let t0 = constraint.i0, t1 = constraint.i1, t2 = constraint.i2""", """        Prof.state.enter("material")
        for index in reference.triangleConstraints.indices {
            let constraint = reference.triangleConstraints[index]
            let metric = activeShapeMetrics[index]
            let t0 = constraint.i0, t1 = constraint.i1, t2 = constraint.i2""", "material open", optional=True)
k = rep(k, """
        if areaCoupling == .localCells && normalTriangleAreaSum > 0.0 {
            for index in reference.triangleAreaConstraints.indices {
                let constraint = reference.triangleAreaConstraints[index]
                let evaluation = constraint.evaluate(positions: positions)
                let weight = constraint.normalArea / normalTriangleAreaSum
                let compliance = parameters.areaCompliance * weight
                addRow(""", """        Prof.state.exit()

        if areaCoupling == .localCells && normalTriangleAreaSum > 0.0 {
            for index in reference.triangleAreaConstraints.indices {
                let constraint = reference.triangleAreaConstraints[index]
                let evaluation = constraint.evaluate(positions: positions)
                let weight = constraint.normalArea / normalTriangleAreaSum
                let compliance = parameters.areaCompliance * weight
                addRow(""", "material close", optional=True)
k = rep(k, """        if selfContact == .boundaryIntegratedBarrier {
            let contact = BoundaryIntegratedContact.evaluate(
                positions: positions,
                restPositions: reference.restPositions,""", """        Prof.state.enter("selfContact")
        if selfContact == .boundaryIntegratedBarrier {
            let contact = BoundaryIntegratedContact.evaluate(
                positions: positions,
                restPositions: reference.restPositions,""", "self open", optional=True)
k = rep(k, """
        return GlobalEnergySystem(
            energy: energy,
            gradient: gradient,
            baseGradient: baseGradient,
            rows: rows,""", """        Prof.state.exit()

        return GlobalEnergySystem(
            energy: energy,
            gradient: gradient,
            baseGradient: baseGradient,
            rows: rows,""", "self close", optional=True)
k = rep(k, "    func feasiblePredictionScale(positions: [Vec2], displacements: [Vec2]) -> Double {",
        "    func feasiblePredictionScale(positions: [Vec2], displacements: [Vec2]) -> Double {\n        prof(\"triangleScale\") { feasiblePredictionScale__body(positions: positions, displacements: displacements) }\n    }\n\n    func feasiblePredictionScale__body(positions: [Vec2], displacements: [Vec2]) -> Double {", "triangle scale")
open(p, "w").write(k)
if optional_misses:
    print("instr: optional edits not applied: " + ", ".join(optional_misses), file=sys.stderr)
