import Foundation

struct SharedPoint: Codable {
    let x: Double
    let y: Double
    init(_ value: Vec2) { x = value.x; y = value.y }
}

struct SharedPressureRange: Codable {
    let minimum: Double
    let minimumTriangle: Int
    let maximum: Double
    let maximumTriangle: Int
}

struct SharedFirstStepReport: Codable {
    let date: String
    let sourceCommit: String
    let referenceMode: String
    let shape: String
    let fill: Double
    let failure: String?
    let completedSubsteps: Int
    let stepCostSeconds: Double
    let feasibilityLimitedUpdateCount: Int
    let minimumFeasibilityStepScale: Double
    let maximumBoundaryDisplacementMeters: Double
    let maximumInteriorDisplacementMeters: Double
    let minimumDeterminantF: Double
    let determinantReference: String
    let minimumDeterminantTriangle: Int
    let minimumSignedAreaRatioToInitial: Double
    let invertedTriangleCount: Int
    let boundaryProperCrossings: Int
    let referenceMinimumSignedAreaSquareMeters: Double
    let referenceMinimumAreaTriangle: Int
    let initialNetAreaSquareMeters: Double
    let actualNetAreaSquareMeters: Double
    let netAreaGrowthSquareMeters: Double
    let netAreaGrowthRatio: Double
    let areaGoalSquareMeters: Double
    let summedCellGoalSquareMeters: Double
    let areaResidualSquareMeters: Double
    let holeAreaSquareMeters: Double
    let constitutivePressureNewtonsPerMeter: Double
    let weightedSolverPressureNewtonsPerMeter: Double
    let localConstitutivePressureRangeNewtonsPerMeter: SharedPressureRange
    let localSolverPressureRangeNewtonsPerMeter: SharedPressureRange
    let initialNeckAxisMeters: Double
    let finalNeckAxisMeters: Double?
    let initialNeckRootWidthMeters: Double
    let finalNeckRootWidthMeters: Double?
    let initialNeckLipWidthMeters: Double
    let finalNeckLipWidthMeters: Double?
    let neckPressureGateStatus: String
    let initialPositions: [SharedPoint]
    let finalPositions: [SharedPoint]
}

@main
enum SharedFirstStepMain {
    static func main() throws {
        let args = CommandLine.arguments
        guard let assetsIndex = args.firstIndex(of: "--assets"), assetsIndex + 1 < args.count,
              let outputIndex = args.firstIndex(of: "--output"), outputIndex + 1 < args.count,
              let modeIndex = args.firstIndex(of: "--reference-mode"), modeIndex + 1 < args.count else {
            throw AssetAdapterError.invalid("usage: shared-first-step --assets <Resources/meshes> --output <file> --reference-mode <shared-X|normal-Dm-control> [--commit <revision>]")
        }
        let assetsURL = URL(fileURLWithPath: args[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: args[outputIndex + 1])
        let referenceMode = args[modeIndex + 1]
        guard referenceMode == "shared-X" || referenceMode == "normal-Dm-control" else {
            throw AssetAdapterError.invalid("unknown reference mode \(referenceMode)")
        }
        let sourceCommit = args.firstIndex(of: "--commit").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "unrecorded"
        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var reports: [SharedFirstStepReport] = []
        for shape in ["round", "treble"] {
            let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
            let reference = try asset.makeSharedInflationReference()
            let fill = 0.5 / 60.0
            let activeReference = reference.inflationReferenceGeometry!.positions(at: fill)
            let determinantReferencePositions = referenceMode == "shared-X" ? activeReference : asset.materialNormal
            let goals = reference.triangleAreaConstraints.map { $0.evaluate(positions: activeReference).signedArea }
            let referenceAreaMinimum = goals.enumerated().min { $0.element < $1.element }!
            let initial = asset.materialPositions(for: .deflated)
            let initialArea = asset.netArea(for: .deflated)
            let initialNeck = ProbeGeometry.neckDimensions(initial, root: asset.rootPair, lip: asset.lipPair)
            var kernel = try Kernel(state: asset.makeMaterialState(frame: .deflated), reference: reference)
            kernel.setFill(fill)
            let result = kernel.step(
                dt: PrototypeDefaults.timeStep,
                substeps: PrototypeDefaults.substeps,
                iterations: PrototypeDefaults.iterations,
                gravity: .zero,
                ground: nil
            )
            let determinant = minimumDeterminant(positions: result.positions, referencePositions: determinantReferencePositions, constraints: reference.triangleConstraints)
            let initialRatio = minimumAreaRatio(initial: initial, final: result.positions, triangles: asset.materialTriangles)
            let totalNormalArea = reference.triangleAreaConstraints.reduce(0.0) { $0 + $1.normalArea }
            let constitutive = zip(reference.triangleAreaConstraints, goals).map { constraint, goal in
                let weight = constraint.normalArea / totalNormalArea
                return (goal - constraint.evaluate(positions: result.positions).signedArea) / (kernel.parameters.areaCompliance * weight)
            }
            let h = PrototypeDefaults.timeStep / Double(PrototypeDefaults.substeps)
            let solver = result.diagnostics.triangleAreaConstraintMultipliers.map { $0 / (h * h) }
            guard solver.count == reference.triangleAreaConstraints.count else {
                throw AssetAdapterError.invalid("\(shape): local area multiplier count mismatch")
            }
            let actualArea = result.diagnostics.actualNetArea
            let finalNeck = result.diagnostics.neck
            reports.append(SharedFirstStepReport(
                date: "2026-09-21", sourceCommit: sourceCommit, referenceMode: referenceMode,
                shape: shape, fill: fill, failure: result.failure?.rawValue,
                completedSubsteps: result.diagnostics.substepsCompleted,
                stepCostSeconds: result.elapsedSeconds,
                feasibilityLimitedUpdateCount: result.diagnostics.feasibilityLimitedUpdateCount,
                minimumFeasibilityStepScale: result.diagnostics.minimumFeasibilityStepScale,
                maximumBoundaryDisplacementMeters: maximumDisplacement(initial: initial, final: result.positions, range: 0..<asset.raw.vertexCount),
                maximumInteriorDisplacementMeters: maximumDisplacement(initial: initial, final: result.positions, range: asset.raw.vertexCount..<initial.count),
                minimumDeterminantF: determinant.minimum,
                determinantReference: referenceMode == "shared-X" ? "current X(fill)" : "normal Dm",
                minimumDeterminantTriangle: determinant.index,
                minimumSignedAreaRatioToInitial: initialRatio,
                invertedTriangleCount: determinant.inverted,
                boundaryProperCrossings: ProbeGeometry.trueCrossings(result.positions, loops: asset.rings).count,
                referenceMinimumSignedAreaSquareMeters: referenceAreaMinimum.element,
                referenceMinimumAreaTriangle: referenceAreaMinimum.offset,
                initialNetAreaSquareMeters: initialArea,
                actualNetAreaSquareMeters: actualArea,
                netAreaGrowthSquareMeters: actualArea - initialArea,
                netAreaGrowthRatio: actualArea / initialArea - 1.0,
                areaGoalSquareMeters: result.diagnostics.areaGoal,
                summedCellGoalSquareMeters: goals.reduce(0.0, +),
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
                neckPressureGateStatus: "not-satisfied: fill-dependent reference geometry directly changes the neck reference metric",
                initialPositions: initial.map(SharedPoint.init),
                finalPositions: result.positions.map(SharedPoint.init)
            ))
        }
        try ProbeOutput.writeJSON(reports, to: outputURL)
        for report in reports {
            print("FIRST mode=\(referenceMode) shape=\(report.shape) failure=\(report.failure ?? "none") minF=\(report.minimumDeterminantF) crossings=\(report.boundaryProperCrossings) areaGrowth=\(report.netAreaGrowthSquareMeters) residual=\(report.areaResidualSquareMeters) limited=\(report.feasibilityLimitedUpdateCount) minScale=\(report.minimumFeasibilityStepScale)")
        }
    }

    private static func maximumDisplacement(initial: [Vec2], final: [Vec2], range: Range<Int>) -> Double {
        range.map { ProbeGeometry.distance(initial[$0], final[$0]) }.max()!
    }

    private static func minimumDeterminant(positions: [Vec2], referencePositions: [Vec2], constraints: [TriangleShapeConstraint]) -> (index: Int, minimum: Double, inverted: Int) {
        let values = constraints.map { constraint in
            constraint.evaluate(positions: positions, metric: constraint.metric(referencePositions: referencePositions)).determinantF
        }
        let minimum = values.enumerated().min { $0.element < $1.element }!
        return (minimum.offset, minimum.element, values.filter { $0 <= 0.0 }.count)
    }

    private static func minimumAreaRatio(initial: [Vec2], final: [Vec2], triangles: [[Int]]) -> Double {
        triangles.map { triangle in
            ProbeGeometry.signedArea(final, indices: triangle) / ProbeGeometry.signedArea(initial, indices: triangle)
        }.min()!
    }

    private static func pressureRange(_ values: [Double]) -> SharedPressureRange {
        let minimum = values.enumerated().min { $0.element < $1.element }!
        let maximum = values.enumerated().max { $0.element < $1.element }!
        return SharedPressureRange(minimum: minimum.element, minimumTriangle: minimum.offset, maximum: maximum.element, maximumTriangle: maximum.offset)
    }
}
