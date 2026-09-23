#!/usr/bin/env python3
"""Generates the timer instrumentation of Kernel.swift and World.swift (perf profile 2026-09-24).

Usage: make-instrumentation.py <dir>   (edits <dir>/Kernel.swift and <dir>/World.swift in place)

Only prof(...) wrappers and Prof.state.enter/exit pairs are added; every numeric statement keeps its operands and order.
Function-level buckets rename the original function to <name>__body and add a forwarding wrapper with the original
signature. Every replacement must match exactly once. The committed instrumentation.diff is the output of this script
on the sources of the recorded commit.
"""
import sys

directory = sys.argv[1]


def replace_once(text, old, new, label, optional=False):
    count = text.count(old)
    if count == 0 and optional:
        # An optimization script (opt/*.py, applied first) replaced this code; its time stays in the enclosing bucket.
        print(f"note: {label} not found (replaced by an optimization), bucket omitted", file=sys.stderr)
        return text
    if count != 1:
        raise SystemExit(f"{label}: expected 1 match, found {count}")
    return text.replace(old, new)


def wrap_function(text, signature, name, bucket, call, label):
    """signature: the full text from the indentation through the opening brace; name: the function name."""
    renamed = signature.replace(f"func {name}(", f"func {name}__body(", 1)
    wrapper = signature + f"\n        prof(\"{bucket}\") {{ {call} }}\n    }}\n\n" + renamed
    return replace_once(text, signature, wrapper, label)


# ---------------------------------------------------------------- Kernel.swift
path = f"{directory}/Kernel.swift"
k = open(path).read()

k = wrap_function(k,
    "    func globalInertialTarget(h: Double, gravity: Vec2) -> [Vec2] {",
    "globalInertialTarget", "predict", "globalInertialTarget__body(h: h, gravity: gravity)", "predict")
k = wrap_function(k,
    "    mutating func updateActiveInflationReference(mode: GlobalMaterialInflationReferenceMode = .sharedGeometry) {",
    "updateActiveInflationReference", "reference", "updateActiveInflationReference__body(mode: mode)", "reference")
k = wrap_function(k,
    "    func feasiblePredictionScale(positions: [Vec2], displacements: [Vec2]) -> Double {",
    "feasiblePredictionScale", "triangle", "feasiblePredictionScale__body(positions: positions, displacements: displacements)", "triangle")
k = wrap_function(k,
    """    func makeGlobalEnergySystem(
        positions: [Vec2],
        inertialTarget: [Vec2],
        substepStart: [Vec2],
        h: Double,
        dofByParticle: [Int],
        dofCount: Int,
        areaCoupling: GlobalMaterialAreaCoupling,
        selfContact: GlobalMaterialSelfContact,
        selfContactKappas: [Double]?,
        shapeEnergy: GlobalMaterialShapeEnergy
    ) -> GlobalEnergySystem {""",
    "makeGlobalEnergySystem", "kernelSystem",
    "makeGlobalEnergySystem__body(positions: positions, inertialTarget: inertialTarget, substepStart: substepStart, h: h, "
    "dofByParticle: dofByParticle, dofCount: dofCount, areaCoupling: areaCoupling, selfContact: selfContact, "
    "selfContactKappas: selfContactKappas, shapeEnergy: shapeEnergy)", "kernelSystem")
k = wrap_function(k,
    """    static func makeGlobalSparsePattern(
        rowDOFs: [[Int]], dofCount: Int, includeDragCoupling: Bool, backend: SparseBackend = .selected
    ) -> GlobalSparsePattern? {""",
    "makeGlobalSparsePattern", "pattern",
    "makeGlobalSparsePattern__body(rowDOFs: rowDOFs, dofCount: dofCount, includeDragCoupling: includeDragCoupling, backend: backend)", "pattern")
k = wrap_function(k,
    """    static func solveSparsePositiveDefinite(
        system: GlobalEnergySystem,
        pattern: inout GlobalSparsePattern
    ) -> SparseSolveResult? {""",
    "solveSparsePositiveDefinite", "linear", "solveSparsePositiveDefinite__body(system: system, pattern: &pattern)", "linear")
k = wrap_function(k,
    "    private static func completeSchurSolve(system: GlobalEnergySystem, solvedColumns: [[Double]]) -> SparseSolveResult? {",
    "completeSchurSolve", "schur", "completeSchurSolve__body(system: system, solvedColumns: solvedColumns)", "schur")
k = wrap_function(k,
    """    static func evaluate(
        positions: [Vec2], sources: [Int], kappas: [Double], target: TargetGraph,
        dofByParticle: [Int], dofCount: Int
    ) -> BoundaryIntegratedContribution {""",
    "evaluate", "biContact",
    "evaluate__body(positions: positions, sources: sources, kappas: kappas, target: target, dofByParticle: dofByParticle, dofCount: dofCount)",
    "biContact")
# The single-body overload forwards to the multi-source one by label; keep it calling the wrapper (unchanged name).

# makeGlobalEnergySystem sections.
k = replace_once(k,
    """
        for particle in positions.indices {
            let base = dofByParticle[particle]
            if base < 0 { continue }
            let mass = 1.0 / state.inverseMasses[particle]""",
    """
        prof("inertiaDrag") {
        for particle in positions.indices {
            let base = dofByParticle[particle]
            if base < 0 { continue }
            let mass = 1.0 / state.inverseMasses[particle]""", "inertiaDrag open")
k = replace_once(k,
    """            dragOffDiagonal[base / 2] = drag.hxy
        }
""",
    """            dragOffDiagonal[base / 2] = drag.hxy
        }
        }
""", "inertiaDrag close")
k = replace_once(k,
    """        for constraint in reference.distanceConstraints {
            let patternIndex = nextPatternIndex""",
    """        prof("distance") {
        for constraint in reference.distanceConstraints {
            let patternIndex = nextPatternIndex""", "distance open")
k = replace_once(k,
    """

        for index in reference.triangleConstraints.indices {
            let constraint = reference.triangleConstraints[index]
            let metric = activeShapeMetrics[index]""",
    """
        }

        prof("material") {
        for index in reference.triangleConstraints.indices {
            let constraint = reference.triangleConstraints[index]
            let metric = activeShapeMetrics[index]""", "material open")
fine_split = "            let indices = [constraint.i0, constraint.i1, constraint.i2]\n            switch shapeEnergy {" in k
if fine_split:
  k = replace_once(k,
    """            let indices = [constraint.i0, constraint.i1, constraint.i2]
            switch shapeEnergy {""",
    """            let indices = [constraint.i0, constraint.i1, constraint.i2]
            if Prof.fine { Prof.state.enter("shape") }
            switch shapeEnergy {""", "shape open")
  k = replace_once(k,
    """                guard let evaluation = constraint.compressionResistantEvaluation(positions: positions, metric: metric) else {
                    energy = .infinity
                    nextPatternIndex += 3
                    continue""",
    """                guard let evaluation = constraint.compressionResistantEvaluation(positions: positions, metric: metric) else {
                    energy = .infinity
                    nextPatternIndex += 3
                    if Prof.fine { Prof.state.exit() }
                    continue""", "shape guard")
  k = replace_once(k,
    """                    nextPatternIndex += 1
                }
            }
            if parameters.materialRelaxationTime > 0.0 {
                let strainRate = constraint.frozenStrainRate(start: substepStart, positions: positions, metric: metric)""",
    """                    nextPatternIndex += 1
                }
            }
            if Prof.fine { Prof.state.exit() }
            if Prof.fine { Prof.state.enter("dissip") }
            if parameters.materialRelaxationTime > 0.0 {
                let strainRate = constraint.frozenStrainRate(start: substepStart, positions: positions, metric: metric)""", "shape close")
else:
  print("note: fine shape/dissipation split omitted (triangle loop replaced by an optimization)", file=sys.stderr)
k = replace_once(k,
    """                    nextPatternIndex += 1
                }
            }
        }

        if areaCoupling == .localCells && normalTriangleAreaSum > 0.0 {
            for index in reference.triangleAreaConstraints.indices {""",
    """                    nextPatternIndex += 1
                }
            }
            """ + ("if Prof.fine { Prof.state.exit() }" if fine_split else "") + """
        }
        }

        if areaCoupling == .localCells && normalTriangleAreaSum > 0.0 {
            for index in reference.triangleAreaConstraints.indices {""", "material close")
k = replace_once(k,
    """        if areaCoupling == .sharedCavity {
            var particleGradients""",
    """        prof("area") {
        if areaCoupling == .sharedCavity {
            var particleGradients""", "area open")
k = replace_once(k,
    """        }

        if let grab {
            let base = dofByParticle[grab.vertex]
            if base >= 0 {
                let inverseCompliance = 1.0 / grab.compliance""",
    """        }
        }

        if let grab {
            let base = dofByParticle[grab.vertex]
            if base >= 0 {
                let inverseCompliance = 1.0 / grab.compliance""", "area close")
k = replace_once(k,
    """        if selfContact == .boundaryIntegratedBarrier {
            let contact = BoundaryIntegratedContact.evaluate(""",
    """        prof("selfContact") {
        if selfContact == .boundaryIntegratedBarrier {
            let contact = BoundaryIntegratedContact.evaluate(""", "self open")
k = replace_once(k,
    """        }

        return GlobalEnergySystem(
            energy: energy,""",
    """        }
        }

        return GlobalEnergySystem(
            energy: energy,""", "self close")

# Pattern build and symbolic analysis.
k = replace_once(k,
    """        var keys: Set<SparseSymmetricKey> = []
        keys.reserveCapacity(dofCount * 8)""",
    """        Prof.state.enter("patternBuild")
        var keys: Set<SparseSymmetricKey> = []
        keys.reserveCapacity(dofCount * 8)""", "patternBuild open", optional=True)
k = replace_once(k,
    """            return slots
        }

        if backend == .portable {""",
    """            return slots
        }
        Prof.state.exit()

        if backend == .portable {""",
    "patternBuild close", optional=True)
k = replace_once(k,
    """            guard let portable = try? PortableSparseCholesky(dimension: dofCount, columnStarts: columnStarts, rowIndices: rowIndices) else {""",
    """            guard let portable = prof("symbolic", { try? PortableSparseCholesky(dimension: dofCount, columnStarts: columnStarts, rowIndices: rowIndices) }) else {""",
    "symbolic portable")
k = replace_once(k,
    "                symbolicFactorization = SparseFactor(SparseFactorizationCholesky, structure)",
    "                symbolicFactorization = prof(\"symbolic\") { SparseFactor(SparseFactorizationCholesky, structure) }", "symbolic accelerate")

# Numeric factorization, right-hand sides.
k = replace_once(k,
    """        var values = Array(repeating: 0.0, count: pattern.rowIndices.count)
        for dof in 0..<count {""",
    """        Prof.state.enter("values")
        var values = Array(repeating: 0.0, count: pattern.rowIndices.count)
        for dof in 0..<count {""", "values open")
k = replace_once(k,
    """            }
        }

        if pattern.portableFactorization != nil {
            guard pattern.portableFactorization!.factorize(values: values) else { return nil }
            let solvedColumns = [pattern.portableFactorization!.solve(system.baseGradient)]
                + pattern.portableFactorization!.solve(sparseRightHandSides: system.lowRankRows.map { row in
                    (indices: row.jacobian.map(\\.dof), values: row.jacobian.map(\\.value))
                })""",
    """            }
        }
        Prof.state.exit()

        if pattern.portableFactorization != nil {
            guard prof("numeric", { pattern.portableFactorization!.factorize(values: values) }) else { return nil }
            let solvedColumns = [prof("rhsDense") { pattern.portableFactorization!.solve(system.baseGradient) }]
                + prof("rhsLowRank") { pattern.portableFactorization!.solve(sparseRightHandSides: system.lowRankRows.map { row in
                    (indices: row.jacobian.map(\\.dof), values: row.jacobian.map(\\.value))
                }) }""", "portable numeric")
k = replace_once(k,
    "                    let factor = SparseFactor(symbolicFactorization, matrix)",
    "                    let factor = prof(\"numeric\") { SparseFactor(symbolicFactorization, matrix) }", "accelerate numeric")
k = replace_once(k,
    "                                    SparseSolve(factor, rhsVector, solutionVector)",
    "                                    prof(index == 0 ? \"rhsDense\" : \"rhsLowRank\") { SparseSolve(factor, rhsVector, solutionVector) }",
    "accelerate solve")
k = replace_once(k,
    """            let lambda = zip(scales, scaledSolution).map(*)
            for row in 0..<lowRankCount {
                for dof in 0..<count {
                    solution[dof] -= inverseJacobians[row][dof] * lambda[row]
                }
            }""",
    """            let lambda = zip(scales, scaledSolution).map(*)
            Prof.state.enter("schurUpdate")
            for row in 0..<lowRankCount {
                for dof in 0..<count {
                    solution[dof] -= inverseJacobians[row][dof] * lambda[row]
                }
            }
            Prof.state.exit()""", "schurUpdate")
k = replace_once(k,
    """        var product = zip(system.baseDiagonal, solution).map(*)""",
    """        Prof.state.enter("residual")
        var product = zip(system.baseDiagonal, solution).map(*)""", "residual open")
k = replace_once(k,
    """        let residualNorm = sqrt(residualSquared)
        let relative = rhsSquared > 0.0 ? residualNorm / sqrt(rhsSquared) : residualNorm""",
    """        Prof.state.exit()
        let residualNorm = sqrt(residualSquared)
        let relative = rhsSquared > 0.0 ? residualNorm / sqrt(rhsSquared) : residualNorm""", "residual close")
open(path, "w").write(k)

# ---------------------------------------------------------------- World.swift
path = f"{directory}/World.swift"
w = open(path).read()
functions = [
    ("    func makeLayout(bodyIndices: [Int], external: [ExternalFrame]? = nil) -> IslandLayout {",
     "makeLayout", "layout", "makeLayout__body(bodyIndices: bodyIndices, external: external)"),
    ("    func earliestSpaceTimeEvent(layout: IslandLayout, positions: [Vec2], displacements: [Vec2], external: [ExternalFrame]? = nil) -> SpaceTimeEvent? {",
     "earliestSpaceTimeEvent", "ccd", "earliestSpaceTimeEvent__body(layout: layout, positions: positions, displacements: displacements, external: external)"),
    ("    func earliestContactFraction(layout: IslandLayout, positions: [Vec2], displacements: [Vec2], external: [ExternalFrame]? = nil) -> Double? {",
     "earliestContactFraction", "ccd", "earliestContactFraction__body(layout: layout, positions: positions, displacements: displacements, external: external)"),
    ("    static func seedProjection(rows: [[(dof: Int, value: Double)]], rhs: [Double], target: [Double], mass: [Double]) -> SeedProjection {",
     "seedProjection", "nnls", "seedProjection__body(rows: rows, rhs: rhs, target: target, mass: mass)"),
    ("    func relativePath(layout: IslandLayout, start: [[Vec2]], end: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame]) -> (positions: [Vec2], displacements: [Vec2]) {",
     "relativePath", "path", "relativePath__body(layout: layout, start: start, end: end, from: w0, to: w1)"),
    ("""    func assemble(
        layout: IslandLayout, positions: [Vec2], substepStart: [[Vec2]], inertialTarget: [[Vec2]], h: Double,
        external: [ExternalFrame]? = nil
    ) -> (system: GlobalEnergySystem, counts: WorldContactCounts) {""",
     "assemble", "assemble", "assemble__body(layout: layout, positions: positions, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external)"),
    ("""    func solveIsland(
        layout: IslandLayout, islandIndex: Int, initialIterate: [[Vec2]],
        substepStart: [[Vec2]], inertialTarget: [[Vec2]], h: Double, external: [ExternalFrame]? = nil
    ) -> IslandResult {""",
     "solveIsland", "island", "solveIsland__body(layout: layout, islandIndex: islandIndex, initialIterate: initialIterate, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external)"),
    ("    func endStateViolation(_ positions: [[Vec2]], external: [ExternalFrame]? = nil) -> WorldStopReason? {",
     "endStateViolation", "endState", "endStateViolation__body(positions, external: external)"),
    ("    func pathViolation(x0: [[Vec2]], x: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame]) -> (reason: WorldStopReason, event: WorldSeedConstraint?)? {",
     "pathViolation", "pathCheck", "pathViolation__body(x0: x0, x: x, from: w0, to: w1)"),
    ("    func segmentLedger(x0: [[Vec2]], x1: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame], h: Double, polylineSeed: [[Vec2]]? = nil) -> (external: Double, path: Double, drag: Double, material: Double) {",
     "segmentLedger", "ledger", "segmentLedger__body(x0: x0, x1: x1, from: w0, to: w1, h: h, polylineSeed: polylineSeed)"),
    ("    func endPointExternalWork(x1: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame], obstacle k: Int) -> Double {",
     "endPointExternalWork", "endWork", "endPointExternalWork__body(x1: x1, from: w0, to: w1, obstacle: k)"),
    ("    func pathExternalWork(x0: [[Vec2]], x1: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame], obstacle k: Int) -> Double {",
     "pathExternalWork", "pathWork", "pathExternalWork__body(x0: x0, x1: x1, from: w0, to: w1, obstacle: k)"),
    ("""    private func segmentDiagnostic(
        solution: WorldSegmentSolution, reason: WorldStopReason, positions: [[Vec2]], h: Double, cpuStarted: clock_t
    ) -> WorldSegmentDiagnostic {""",
     "segmentDiagnostic", "diagnostic", "segmentDiagnostic__body(solution: solution, reason: reason, positions: positions, h: h, cpuStarted: cpuStarted)"),
    ("    func crossContact(layout: IslandLayout, positions: [Vec2], first: Int, second: Int) -> BoundaryIntegratedContribution {",
     "crossContact", "cross", "crossContact__body(layout: layout, positions: positions, first: first, second: second)"),
    ("    func externalContact(layout: IslandLayout, positions: [Vec2], body: Int, obstacle: Int, external: [ExternalFrame]? = nil) -> BoundaryIntegratedContribution {",
     "externalContact", "external", "externalContact__body(layout: layout, positions: positions, body: body, obstacle: obstacle, external: external)"),
    ("    func groundContact(layout: IslandLayout, positions: [Vec2], body: Int, ground: Ground) -> (energy: Double, gradient: [Int: Double], rows: [GlobalLowRankRow]) {",
     "groundContact", "ground", "groundContact__body(layout: layout, positions: positions, body: body, ground: ground)"),
    ("    func feasibleSeed(x0: [[Vec2]], y: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame]) -> SeedOutcome {",
     "feasibleSeed", "seed", "feasibleSeed__body(x0: x0, y: y, from: w0, to: w1)"),
    ("    func solveSegment(initialIterate: [[Vec2]], inertialTarget: [[Vec2]], h: Double, external: [ExternalFrame]? = nil) -> WorldSegmentSolution {",
     "solveSegment", "solve", "solveSegment__body(initialIterate: initialIterate, inertialTarget: inertialTarget, h: h, external: external)"),
    ("    func pairBlock(body b: Int, external k: Int, positions: [[Vec2]], frames: [ExternalFrame]) -> (block: WorldPairBlock?, energy: Double?) {",
     "pairBlock", "admission", "pairBlock__body(body: b, external: k, positions: positions, frames: frames)"),
    ("    func acceptance(x0: [[Vec2]], x: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame], via polyline: [[[Vec2]]]) -> (violation: (reason: WorldStopReason, event: WorldSeedConstraint?)?, polylineLegs: Int, chord: (reason: WorldStopReason, event: WorldSeedConstraint?)?) {",
     "acceptance", "accept", "acceptance__body(x0: x0, x: x, from: w0, to: w1, via: polyline)"),
    ("    mutating func advanceSegment(h: Double, gravity: Vec2, splitDepth: Int) -> SegmentOutcome {",
     "advanceSegment", "segment", "advanceSegment__body(h: h, gravity: gravity, splitDepth: splitDepth)"),
]
for signature, name, bucket, call in functions:
    w = wrap_function(w, signature, name, bucket, call, name)

# World assembly: per-body kernel part and its merge into the island system.
w = replace_once(w,
    """            counts.selfRows += part.lowRankRows.count - areaRows
            guard var merged = system else {
                system = part
                continue
            }""",
    """            counts.selfRows += part.lowRankRows.count - areaRows
            guard var merged = system else {
                system = part
                continue
            }
            Prof.state.enter("merge")""", "merge open")
w = replace_once(w,
    """            merged.lowRankRows.append(contentsOf: part.lowRankRows)
            system = merged
        }""",
    """            merged.lowRankRows.append(contentsOf: part.lowRankRows)
            system = merged
            Prof.state.exit()
        }""", "merge close")
w = replace_once(w,
    """                counts.crossRows += Self.addContact(crossContact(layout: layout, positions: positions, first: first, second: second), to: &total)""",
    """                counts.crossRows += prof("addContact") { Self.addContact(crossContact(layout: layout, positions: positions, first: first, second: second), to: &total) }""",
    "cross add")

# Line-search energy and the converged-step energy are full assemblies.
w = replace_once(w,
    "            assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external).system.energy",
    "            prof(\"lineEnergy\") { assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external).system.energy }",
    "lineEnergy")

# Island construction and merge search inside solveSegment.
w = replace_once(w,
    """        let h0 = SelfContactBarrier.activationDistance
        let initialBoxes = bodies.indices.map { b -> (lower: Vec2, upper: Vec2) in""",
    """        let h0 = SelfContactBarrier.activationDistance
        Prof.state.enter("islandBuild")
        let initialBoxes = bodies.indices.map { b -> (lower: Vec2, upper: Vec2) in""", "islandBuild open")
w = replace_once(w,
    """            else { groups.append([body]) }
        }""",
    """            else { groups.append([body]) }
        }
        Prof.state.exit()""", "islandBuild close")
w = replace_once(w,
    """            var mergePair: (Int, Int)?
            search: for i in groups.indices {""",
    """            Prof.state.enter("mergeSearch")
            var mergePair: (Int, Int)?
            search: for i in groups.indices {""", "merge search open")
w = replace_once(w,
    """            guard let (i, j) = mergePair else { break }""",
    """            Prof.state.exit()
            guard let (i, j) = mergePair else { break }""", "merge search close")

# Polyline legs of the acceptance.
w = replace_once(w,
    """        var start = x0
        var frames = w0
        for point in polyline + [x] {
            if pathViolation(x0: start, x: point, from: frames, to: w1) != nil { return (chord, 0, chord) }""",
    """        var start = x0
        var frames = w0
        for point in polyline + [x] {
            if prof("polyline", { pathViolation(x0: start, x: point, from: frames, to: w1) }) != nil { return (chord, 0, chord) }""",
    "polyline")

# Commit of the accepted segment.
w = replace_once(w,
    """        let ledgerCPU = Kernel.cpuSeconds(since: ledgerStarted)
        for b in trial.bodies.indices {""",
    """        let ledgerCPU = Kernel.cpuSeconds(since: ledgerStarted)
        Prof.state.enter("commit")
        for b in trial.bodies.indices {""", "commit open")
w = replace_once(w,
    """        trial.windowIntervals = intervals
        self = trial""",
    """        trial.windowIntervals = intervals
        self = trial
        Prof.state.exit()""", "commit close")
open(path, "w").write(w)
print("instrumented", directory)
