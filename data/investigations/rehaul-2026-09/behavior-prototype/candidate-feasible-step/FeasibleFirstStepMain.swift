import Foundation

struct FeasiblePoint: Codable {
    let x: Double
    let y: Double
    init(_ value: Vec2) { x = value.x; y = value.y }
}

struct FeasiblePressureRange: Codable {
    let minimum: Double
    let minimumTriangle: Int
    let maximum: Double
    let maximumTriangle: Int
}

struct FeasibleFirstStepReport: Codable {
    let date: String
    let sourceCommit: String
    let shape: String
    let fill: Double
    let failure: String?
    let completedSubsteps: Int
    let stepCostSeconds: Double
    let feasibilityLimitedUpdateCount: Int
    let minimumFeasibilityStepScale: Double
    let maximumBoundaryDisplacementMeters: Double
    let maximumBoundaryDisplacementVertex: Int
    let maximumInteriorDisplacementMeters: Double
    let maximumInteriorDisplacementVertex: Int
    let minimumDeterminantF: Double
    let minimumDeterminantTriangle: Int
    let minimumSignedAreaRatioToInitial: Double
    let minimumSignedAreaRatioTriangle: Int
    let invertedTriangleCount: Int
    let boundaryProperCrossings: Int
    let initialNetAreaSquareMeters: Double
    let actualNetAreaSquareMeters: Double
    let netAreaGrowthSquareMeters: Double
    let netAreaGrowthRatio: Double
    let areaGoalSquareMeters: Double
    let areaResidualSquareMeters: Double
    let holeAreaSquareMeters: Double
    let constitutivePressureNewtonsPerMeter: Double
    let weightedSolverPressureNewtonsPerMeter: Double
    let localConstitutivePressureRangeNewtonsPerMeter: FeasiblePressureRange
    let localSolverPressureRangeNewtonsPerMeter: FeasiblePressureRange
    let initialNeckAxisMeters: Double
    let finalNeckAxisMeters: Double?
    let initialNeckRootWidthMeters: Double
    let finalNeckRootWidthMeters: Double?
    let initialNeckLipWidthMeters: Double
    let finalNeckLipWidthMeters: Double?
    let initialPositions: [FeasiblePoint]
    let finalPositions: [FeasiblePoint]
}

@main
enum FeasibleFirstStepMain {
    static func main() throws {
        let args = CommandLine.arguments
        guard let assetsIndex = args.firstIndex(of: "--assets"), assetsIndex + 1 < args.count,
              let outputIndex = args.firstIndex(of: "--output"), outputIndex + 1 < args.count else {
            throw AssetAdapterError.invalid("usage: feasible-first-step --assets <Resources/meshes> --output <directory> [--commit <revision>]")
        }
        let assetsURL = URL(fileURLWithPath: args[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: args[outputIndex + 1], isDirectory: true)
        let sourceCommit = args.firstIndex(of: "--commit").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "unrecorded"
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        var reports: [FeasibleFirstStepReport] = []
        var failed = false
        for shape in ["round", "treble"] {
            let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
            let reference = try asset.makeLocalInflationReference()
            let initial = asset.materialPositions(for: .deflated)
            let initialArea = asset.netArea(for: .deflated)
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
            let determinant = minimumDeterminant(positions: result.positions, constraints: reference.triangleConstraints)
            let areaRatio = minimumAreaRatio(initial: initial, final: result.positions, triangles: asset.materialTriangles)
            let totalNormalArea = reference.triangleAreaConstraints.reduce(0.0) { $0 + $1.normalArea }
            let constitutive = reference.triangleAreaConstraints.map { constraint in
                let weight = constraint.normalArea / totalNormalArea
                return (constraint.goal(at: fill) - constraint.evaluate(positions: result.positions).signedArea) / (kernel.parameters.areaCompliance * weight)
            }
            let h = PrototypeDefaults.timeStep / Double(PrototypeDefaults.substeps)
            let solver = result.diagnostics.triangleAreaConstraintMultipliers.map { $0 / (h * h) }
            guard solver.count == reference.triangleAreaConstraints.count else {
                throw AssetAdapterError.invalid("\(shape): local area multiplier count mismatch")
            }
            let actualArea = result.diagnostics.actualNetArea
            let finalNeck = result.diagnostics.neck
            reports.append(FeasibleFirstStepReport(
                date: "2026-09-21", sourceCommit: sourceCommit, shape: shape, fill: fill,
                failure: result.failure?.rawValue,
                completedSubsteps: result.diagnostics.substepsCompleted,
                stepCostSeconds: result.elapsedSeconds,
                feasibilityLimitedUpdateCount: result.diagnostics.feasibilityLimitedUpdateCount,
                minimumFeasibilityStepScale: result.diagnostics.minimumFeasibilityStepScale,
                maximumBoundaryDisplacementMeters: boundaryMaximum.value,
                maximumBoundaryDisplacementVertex: boundaryMaximum.index,
                maximumInteriorDisplacementMeters: interiorMaximum.value,
                maximumInteriorDisplacementVertex: interiorMaximum.index,
                minimumDeterminantF: determinant.minimum,
                minimumDeterminantTriangle: determinant.index,
                minimumSignedAreaRatioToInitial: areaRatio.minimum,
                minimumSignedAreaRatioTriangle: areaRatio.index,
                invertedTriangleCount: determinant.inverted,
                boundaryProperCrossings: ProbeGeometry.trueCrossings(result.positions, loops: asset.rings).count,
                initialNetAreaSquareMeters: initialArea,
                actualNetAreaSquareMeters: actualArea,
                netAreaGrowthSquareMeters: actualArea - initialArea,
                netAreaGrowthRatio: actualArea / initialArea - 1.0,
                areaGoalSquareMeters: result.diagnostics.areaGoal,
                areaResidualSquareMeters: result.diagnostics.areaResidual,
                holeAreaSquareMeters: ProbeGeometry.holeArea(result.positions, loops: asset.rings),
                constitutivePressureNewtonsPerMeter: result.diagnostics.constitutivePressure2D,
                weightedSolverPressureNewtonsPerMeter: result.diagnostics.solverAreaPressure,
                localConstitutivePressureRangeNewtonsPerMeter: pressureRange(constitutive),
                localSolverPressureRangeNewtonsPerMeter: pressureRange(solver),
                initialNeckAxisMeters: initialNeck.axis,
                finalNeckAxisMeters: finalNeck?.axialLength,
                initialNeckRootWidthMeters: initialNeck.root,
                finalNeckRootWidthMeters: finalNeck?.rootWidth,
                initialNeckLipWidthMeters: initialNeck.lip,
                finalNeckLipWidthMeters: finalNeck?.tipWidth,
                initialPositions: initial.map(FeasiblePoint.init),
                finalPositions: result.positions.map(FeasiblePoint.init)
            ))
        }
        try ProbeOutput.writeJSON(reports, to: outputURL.appendingPathComponent("first-step.json"))
        for report in reports {
            print("FIRST shape=\(report.shape) failure=\(report.failure ?? "none") minF=\(report.minimumDeterminantF) crossings=\(report.boundaryProperCrossings) areaGrowth=\(report.netAreaGrowthSquareMeters) residual=\(report.areaResidualSquareMeters) limited=\(report.feasibilityLimitedUpdateCount) minScale=\(report.minimumFeasibilityStepScale)")
        }
        if failed { exit(1) }
    }

    private static func maximumDisplacement(initial: [Vec2], final: [Vec2], range: Range<Int>) -> (index: Int, value: Double) {
        range.map { ($0, ProbeGeometry.distance(initial[$0], final[$0])) }.max { $0.1 < $1.1 }!
    }

    private static func minimumDeterminant(positions: [Vec2], constraints: [TriangleShapeConstraint]) -> (index: Int, minimum: Double, inverted: Int) {
        let values = constraints.map { $0.evaluate(positions: positions).determinantF }
        let minimum = values.enumerated().min { $0.element < $1.element }!
        return (minimum.offset, minimum.element, values.filter { $0 <= 0.0 }.count)
    }

    private static func minimumAreaRatio(initial: [Vec2], final: [Vec2], triangles: [[Int]]) -> (index: Int, minimum: Double) {
        let values = triangles.map { triangle in
            ProbeGeometry.signedArea(final, indices: triangle) / ProbeGeometry.signedArea(initial, indices: triangle)
        }
        let minimum = values.enumerated().min { $0.element < $1.element }!
        return (minimum.offset, minimum.element)
    }

    private static func pressureRange(_ values: [Double]) -> FeasiblePressureRange {
        let minimum = values.enumerated().min { $0.element < $1.element }!
        let maximum = values.enumerated().max { $0.element < $1.element }!
        return FeasiblePressureRange(minimum: minimum.element, minimumTriangle: minimum.offset, maximum: maximum.element, maximumTriangle: maximum.offset)
    }
}
