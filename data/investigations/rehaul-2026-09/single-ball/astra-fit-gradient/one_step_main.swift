import Foundation

// round与treble标准态各求一个无外力、无接触的产品子步，用来确认精确梯度进入现有
// 非线性求解器后是否仍被拒绝，以及稠密J的实际行规模和单步成本。

struct DiagnosticTerms {
    var terms: [any UnifiedEnergyTerm]
}

func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
    let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
    return try BalloonMeshAsset.load(try Data(contentsOf: url))
}

func makeTerms(_ balloon: SoftBalloon, env: GasEnvironment, options: SolverOptions) -> DiagnosticTerms {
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
    return DiagnosticTerms(terms: terms)
}

func rows(_ terms: [any UnifiedEnergyTerm], at x: [Vector2]) -> [UnifiedRow] {
    var result: [UnifiedRow] = []
    for term in terms { term.appendRows(x, into: &result) }
    return result
}

func nonzeroMetrics(_ rows: [UnifiedRow]) -> (vectors: Int, scalars: Int, maxWidth: Int) {
    var vectors = 0
    var scalars = 0
    var maxWidth = 0
    for row in rows {
        maxWidth = Swift.max(maxWidth, row.jacobian.count)
        for j in row.jacobian {
            if j.x != 0 || j.y != 0 { vectors += 1 }
            if j.x != 0 { scalars += 1 }
            if j.y != 0 { scalars += 1 }
        }
    }
    return (vectors, scalars, maxWidth)
}

func forceResidual(problem: UnifiedSubstepProblem, at x: [Vector2]) -> Double {
    let h2 = problem.dt * problem.dt
    var gradient = [Vector2](repeating: .zero, count: x.count)
    for i in x.indices {
        gradient[i] = (x[i] - problem.predicted[i]) * (problem.masses[i] / h2)
    }
    for row in rows(problem.terms, at: x) where row.kind == .energy {
        for (k, i) in row.indices.enumerated() {
            gradient[i] = gradient[i] + row.jacobian[k] * row.value
        }
    }
    return gradient.reduce(0) { Swift.max($0, Swift.max(abs($1.x), abs($1.y))) }
}

func number(_ x: Double) -> String {
    x.isFinite ? String(format: "%.17g", x) : "null"
}

func run(_ shape: String) throws -> String {
    let asset = try loadAsset(shape)
    let (balloon, gas) = MeshInstantiation.makeBalloon(asset: asset)
    gas.syncRegions()
    balloon.refreshRegionGeometry()
    var options = SolverOptions()
    options.tensionScale = 1
    balloon.updateMasses(env: GasEnvironment.standardAir, options: options)
    let terms = makeTerms(balloon, env: GasEnvironment.standardAir, options: options).terms
    let start = balloon.positions
    let problem = UnifiedSubstepProblem(
        start: start, predicted: start, masses: balloon.masses,
        dt: PhysicsWorld.substepDuration, terms: terms,
        maxFeasibleStep: { from, to in UnifiedLoopFeasibility.maxStep(balloon, from: from, to: to) })
    let initialRows = rows(terms, at: start)
    let initialNZ = nonzeroMetrics(initialRows)
    let phiBefore = UnifiedSolver.objective(problem, at: start)
    let rawResidualBefore = forceResidual(problem: problem, at: start)
    let violationBefore = UnifiedSolver.violation(problem, at: start)
    var tolerance = UnifiedSolveTolerances()
    tolerance.force = UnifiedSolveTolerances.transientForceGate(
        mass: balloon.masses.min() ?? 1e-4, dt: PhysicsWorld.substepDuration)
    tolerance.gap = 0.01 * Swift.max(PhysicsWorld.selfCapsuleRadius, PhysicsWorld.diagnosticsCapsuleRadius)
    tolerance.maxOuter = 8
    tolerance.innerSweeps = 200
    let (candidate, report) = UnifiedSolver.solve(problem, tolerances: tolerance)
    let finalRows = rows(terms, at: candidate)
    let finalNZ = nonzeroMetrics(finalRows)
    let phiAfter = UnifiedSolver.objective(problem, at: candidate)
    let rawResidualAfter = forceResidual(problem: problem, at: candidate)
    let violationAfter = UnifiedSolver.violation(problem, at: candidate)
    let moved = zip(candidate, start).reduce(0.0) { Swift.max($0, $1.0.distance(to: $1.1)) }
    return """
    {"shape":"\(shape)","vertices":\(start.count),"maxOuter":8,"innerLimit":200,"phiBefore":\(number(phiBefore)),"phiAfter":\(number(phiAfter)),"deltaPhi":\(number(phiAfter - phiBefore)),"rawGradientMaxComponentBeforeN":\(number(rawResidualBefore)),"rawGradientMaxComponentAfterN":\(number(rawResidualAfter)),"solverReportedResidualN":\(number(report.maxForceResidual)),"forceGateN":\(number(tolerance.force)),"violationBeforeM":\(number(violationBefore)),"violationAfterM":\(number(violationAfter)),"solverReportedViolationM":\(number(report.maxUnilateralViolation)),"activeRowsMax":\(report.activeRowsMax),"converged":\(report.converged),"rejection":"\(report.rejection?.rawValue ?? "none")","outerIterations":\(report.outerIterations),"innerIterations":\(report.innerSweeps),"linearRelativeResidual":\(number(report.linearRelativeResidual)),"objectiveBacktracks":\(report.objectiveBacktracks),"feasibilityBacktracks":\(report.feasibilityBacktracks),"gradientFallbacks":\(report.gradientFallbacks),"elapsedSeconds":\(number(report.seconds)),"maxDisplacementM":\(number(moved)),"rowsBefore":\(initialRows.count),"constraintRowsBefore":\(initialRows.filter { $0.kind != .energy }.count),"nonzeroJVectorsBefore":\(initialNZ.vectors),"nonzeroJScalarsBefore":\(initialNZ.scalars),"maxRowWidthBefore":\(initialNZ.maxWidth),"rowsAfter":\(finalRows.count),"constraintRowsAfter":\(finalRows.filter { $0.kind != .energy }.count),"nonzeroJVectorsAfter":\(finalNZ.vectors),"nonzeroJScalarsAfter":\(finalNZ.scalars),"maxRowWidthAfter":\(finalNZ.maxWidth)}
    """
}

do {
    let values = try ["round", "treble"].map(run)
    print("[\n" + values.joined(separator: ",\n") + "\n]")
} catch {
    FileHandle.standardError.write("one-step diagnostic failed: \(error)\n".data(using: .utf8)!)
    exit(1)
}
