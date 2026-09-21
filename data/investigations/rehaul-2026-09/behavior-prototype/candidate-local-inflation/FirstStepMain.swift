import Foundation

struct CandidatePoint: Codable {
    let x: Double
    let y: Double

    init(_ value: Vec2) {
        x = value.x
        y = value.y
    }
}

struct PressureRange: Codable {
    let minimum: Double
    let minimumTriangle: Int
    let maximum: Double
    let maximumTriangle: Int
}

struct FirstStepCandidateReport: Codable {
    let date: String
    let sourceCommit: String
    let shape: String
    let fill: Double
    let dt: Double
    let substeps: Int
    let iterations: Int
    let boundaryParticles: Int
    let interiorParticles: Int
    let distanceConstraintCount: Int
    let triangleShapeConstraintCount: Int
    let triangleAreaConstraintCount: Int
    let failure: String?
    let completedSubsteps: Int
    let stepCostSeconds: Double
    let maximumBoundaryDisplacementMeters: Double
    let maximumBoundaryDisplacementVertex: Int
    let maximumInteriorDisplacementMeters: Double
    let maximumInteriorDisplacementVertex: Int
    let minimumDeterminantF: Double
    let minimumDeterminantTriangle: Int
    let invertedTriangleCount: Int
    let boundaryProperCrossings: Int
    let initialNetAreaSquareMeters: Double
    let actualNetAreaSquareMeters: Double
    let areaGoalSquareMeters: Double
    let holeAreaSquareMeters: Double
    let constitutivePressureNewtonsPerMeter: Double
    let weightedSolverPressureNewtonsPerMeter: Double
    let localConstitutivePressureRangeNewtonsPerMeter: PressureRange
    let localSolverPressureRangeNewtonsPerMeter: PressureRange
    let initialNeckAxisMeters: Double
    let finalNeckAxisMeters: Double?
    let initialNeckRootWidthMeters: Double
    let finalNeckRootWidthMeters: Double?
    let initialNeckLipWidthMeters: Double
    let finalNeckLipWidthMeters: Double?
    let initialPositions: [CandidatePoint]
    let finalPositions: [CandidatePoint]
}

@main
enum FirstStepMain {
    static func main() throws {
        let args = CommandLine.arguments
        guard let assetsIndex = args.firstIndex(of: "--assets"), assetsIndex + 1 < args.count,
              let outputIndex = args.firstIndex(of: "--output"), outputIndex + 1 < args.count else {
            throw AssetAdapterError.invalid("usage: first-step --assets <Resources/meshes> --output <directory> [--commit <revision>]")
        }
        let assetsURL = URL(fileURLWithPath: args[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: args[outputIndex + 1], isDirectory: true)
        let sourceCommit = args.firstIndex(of: "--commit").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "unrecorded"
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        var reports: [FirstStepCandidateReport] = []
        var failed = false
        for shape in ["round", "treble"] {
            let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
            let reference = try asset.makeLocalInflationReference()
            let initial = asset.materialPositions(for: .deflated)
            let initialNeck = ProbeGeometry.neckDimensions(initial, root: asset.rootPair, lip: asset.lipPair)
            var kernel = try Kernel(state: asset.makeMaterialState(frame: .deflated), reference: reference)
            let fill = 0.5 / 60.0
            kernel.setFill(fill)
            let result = kernel.step(
                dt: PrototypeDefaults.timeStep,
                substeps: PrototypeDefaults.substeps,
                iterations: PrototypeDefaults.iterations,
                gravity: .zero,
                ground: nil
            )
            failed = failed || result.failure != nil
            let boundaryMaximum = maximumDisplacement(initial: initial, final: result.positions, range: 0..<asset.raw.vertexCount)
            let interiorMaximum = maximumDisplacement(initial: initial, final: result.positions, range: asset.raw.vertexCount..<initial.count)
            let triangleState = minimumDeterminant(positions: result.positions, constraints: reference.triangleConstraints)
            let totalNormalArea = reference.triangleAreaConstraints.reduce(0.0) { $0 + $1.normalArea }
            let constitutive = reference.triangleAreaConstraints.map { constraint in
                let weight = constraint.normalArea / totalNormalArea
                let current = constraint.evaluate(positions: result.positions).signedArea
                return (constraint.goal(at: fill) - current) / (kernel.parameters.areaCompliance * weight)
            }
            let h = PrototypeDefaults.timeStep / Double(PrototypeDefaults.substeps)
            let solver = result.diagnostics.triangleAreaConstraintMultipliers.map { $0 / (h * h) }
            guard solver.count == reference.triangleAreaConstraints.count else {
                throw AssetAdapterError.invalid("\(shape): local area multiplier count mismatch")
            }
            let finalNeck = result.diagnostics.neck
            reports.append(FirstStepCandidateReport(
                date: "2026-09-21",
                sourceCommit: sourceCommit,
                shape: shape,
                fill: fill,
                dt: PrototypeDefaults.timeStep,
                substeps: PrototypeDefaults.substeps,
                iterations: PrototypeDefaults.iterations,
                boundaryParticles: asset.raw.vertexCount,
                interiorParticles: initial.count - asset.raw.vertexCount,
                distanceConstraintCount: reference.distanceConstraints.count,
                triangleShapeConstraintCount: reference.triangleConstraints.count,
                triangleAreaConstraintCount: reference.triangleAreaConstraints.count,
                failure: result.failure?.rawValue,
                completedSubsteps: result.diagnostics.substepsCompleted,
                stepCostSeconds: result.elapsedSeconds,
                maximumBoundaryDisplacementMeters: boundaryMaximum.value,
                maximumBoundaryDisplacementVertex: boundaryMaximum.index,
                maximumInteriorDisplacementMeters: interiorMaximum.value,
                maximumInteriorDisplacementVertex: interiorMaximum.index,
                minimumDeterminantF: triangleState.minimum,
                minimumDeterminantTriangle: triangleState.index,
                invertedTriangleCount: triangleState.inverted,
                boundaryProperCrossings: ProbeGeometry.trueCrossings(result.positions, loops: asset.rings).count,
                initialNetAreaSquareMeters: asset.netArea(for: .deflated),
                actualNetAreaSquareMeters: result.diagnostics.actualNetArea,
                areaGoalSquareMeters: result.diagnostics.areaGoal,
                holeAreaSquareMeters: ProbeGeometry.holeArea(result.positions, loops: asset.rings),
                constitutivePressureNewtonsPerMeter: result.diagnostics.constitutivePressure2D,
                weightedSolverPressureNewtonsPerMeter: result.diagnostics.solverAreaPressure,
                localConstitutivePressureRangeNewtonsPerMeter: range(constitutive),
                localSolverPressureRangeNewtonsPerMeter: range(solver),
                initialNeckAxisMeters: initialNeck.axis,
                finalNeckAxisMeters: finalNeck?.axialLength,
                initialNeckRootWidthMeters: initialNeck.root,
                finalNeckRootWidthMeters: finalNeck?.rootWidth,
                initialNeckLipWidthMeters: initialNeck.lip,
                finalNeckLipWidthMeters: finalNeck?.tipWidth,
                initialPositions: initial.map(CandidatePoint.init),
                finalPositions: result.positions.map(CandidatePoint.init)
            ))
        }
        try ProbeOutput.writeJSON(reports, to: outputURL.appendingPathComponent("first-step.json"))
        for report in reports {
            print("FIRST shape=\(report.shape) failure=\(report.failure ?? "none") minDetF=\(report.minimumDeterminantF) crossings=\(report.boundaryProperCrossings) boundaryMove=\(report.maximumBoundaryDisplacementMeters) interiorMove=\(report.maximumInteriorDisplacementMeters) areaResidual=\(report.actualNetAreaSquareMeters - report.areaGoalSquareMeters) localPressure=[\(report.localConstitutivePressureRangeNewtonsPerMeter.minimum),\(report.localConstitutivePressureRangeNewtonsPerMeter.maximum)]")
        }
        if failed { exit(1) }
    }

    private static func maximumDisplacement(initial: [Vec2], final: [Vec2], range: Range<Int>) -> (index: Int, value: Double) {
        range.map { index in (index, ProbeGeometry.distance(initial[index], final[index])) }
            .max { $0.1 < $1.1 }!
    }

    private static func minimumDeterminant(positions: [Vec2], constraints: [TriangleShapeConstraint]) -> (index: Int, minimum: Double, inverted: Int) {
        let values = constraints.map { $0.evaluate(positions: positions).determinantF }
        let indexed = values.enumerated().min { $0.element < $1.element }!
        return (indexed.offset, indexed.element, values.filter { $0 <= 0.0 }.count)
    }

    private static func range(_ values: [Double]) -> PressureRange {
        let minimum = values.enumerated().min { $0.element < $1.element }!
        let maximum = values.enumerated().max { $0.element < $1.element }!
        return PressureRange(minimum: minimum.element, minimumTriangle: minimum.offset, maximum: maximum.element, maximumTriangle: maximum.offset)
    }
}
