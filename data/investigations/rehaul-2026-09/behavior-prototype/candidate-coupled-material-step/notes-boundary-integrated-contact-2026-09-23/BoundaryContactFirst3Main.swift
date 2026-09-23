import Foundation

struct CompressionFirst3Outer: Codable {
    let substepIndex: Int
    let outerIteration: Int
    let phiBefore: Double
    let phiAfter: Double
    let acceptedStepScale: Double
    let relativeLinearResidual: Double
    let cpuSeconds: Double
}

struct CompressionFirst3Frame: Codable {
    let shape: String
    let frame: Int
    let fill: Double
    let stopReason: String
    let failure: String?
    let actualNetAreaSquareMeters: Double
    let areaGoalSquareMeters: Double
    let areaGrowthFromInitialSquareMeters: Double
    let areaResidualSquareMeters: Double
    let sharedCavityPressureNewtonsPerMeter: Double
    let strictCrossings: Int
    let invertedTriangles: Int
    let minimumDeterminantFRelativeToCurrentX: Double
    let boundaryRigidRemovedDeformationFromCurrentXMeters: Double
    let neckRootWidthMeters: Double?
    let neckAxialLengthMeters: Double?
    let feasibilityLimitedUpdateCount: Int
    let minimumFeasibilityStepScale: Double
    let elapsedSeconds: Double
    let positionsMeters: [[Double]]
    let outerDiagnostics: [CompressionFirst3Outer]
}

struct CompressionFirst3Shape: Codable {
    let shape: String
    let initialPositionsMeters: [[Double]]
    let frames: [CompressionFirst3Frame]
    let failureBracket: CompressionFirst3FailureBracket?
}

struct CompressionFirst3FailureBracket: Codable {
    let previousAcceptedFrame: Int
    let failureFrame: Int
    let previousAcceptedPositionsMeters: [[Double]]
    let entryPositionsMeters: [[Double]]
    let entryPreviousPositionsMeters: [[Double]]
    let entryVelocitiesMetersPerSecond: [[Double]]
    let entryInverseMassesPerKilogram: [Double]
    let failurePositionsMeters: [[Double]]
    let attemptedSubstepIndex: Int?
    let attemptedOuterIteration: Int?
}

struct CompressionFirst3Report: Codable {
    let date: String
    let sourceCommit: String
    let shapeEnergy: String
    let areaCoupling: String
    let selfContact: String
    let budget: [String: Double]
    let shapes: [CompressionFirst3Shape]
    let interpretation: String
}

@main
enum BoundaryContactFirst3Main {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            throw ProbeFailure.usage
        }
        let assetsURL = URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let commit = arguments.firstIndex(of: "--commit").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "unrecorded"
        var shapeRecords: [CompressionFirst3Shape] = []
        for shape in ["round", "treble"] {
            let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
            let reference = try asset.makeSharedInflationReference()
            let geometry = reference.inflationReferenceGeometry!
            var kernel = try Kernel(state: asset.makeMaterialState(frame: .deflated), reference: reference)
            let initialPositions = kernel.state.positions
            let initialArea = ProbeGeometry.netArea(initialPositions, loops: asset.rings)
            var frames: [CompressionFirst3Frame] = []
            var previousAcceptedPositions = initialPositions
            var failureBracket: CompressionFirst3FailureBracket?
            for frame in 1...3 {
                let fill = 0.5 * Double(frame) / 60.0
                kernel.setFill(fill)
                let entryState = kernel.state
                let result = try kernel.stepGlobalMaterialExperiment(
                    dt: 1.0 / 120.0,
                    substeps: 2,
                    gravity: .zero,
                    ground: nil,
                    areaCoupling: .sharedCavity,
                    selfContact: .boundaryIntegratedBarrier,
                    shapeEnergy: .compressionResistant
                )
                let currentX = geometry.positions(at: fill)
                let boundary = Array(result.positions.prefix(asset.raw.vertexCount))
                let crossings = ProbeGeometry.trueCrossings(result.positions, loops: asset.rings).count
                let triangles = ProbeGeometry.triangleMeasurement(current: result.positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
                let minJ = reference.triangleConstraints.map {
                    $0.evaluate(positions: result.positions, metric: $0.metric(referencePositions: currentX)).determinantF
                }.min() ?? .nan
                frames.append(CompressionFirst3Frame(
                    shape: shape,
                    frame: frame,
                    fill: fill,
                    stopReason: result.stopReason.rawValue,
                    failure: result.failure?.rawValue,
                    actualNetAreaSquareMeters: result.diagnostics.actualNetArea,
                    areaGoalSquareMeters: result.diagnostics.areaGoal,
                    areaGrowthFromInitialSquareMeters: result.diagnostics.actualNetArea - initialArea,
                    areaResidualSquareMeters: result.diagnostics.areaResidual,
                    sharedCavityPressureNewtonsPerMeter: result.diagnostics.constitutivePressure2D,
                    strictCrossings: crossings,
                    invertedTriangles: triangles.invertedCount,
                    minimumDeterminantFRelativeToCurrentX: minJ,
                    boundaryRigidRemovedDeformationFromCurrentXMeters: ProbeGeometry.rigidRemovedRMS(current: boundary, reference: Array(currentX.prefix(asset.raw.vertexCount)), masses: asset.masses),
                    neckRootWidthMeters: result.diagnostics.neck?.rootWidth,
                    neckAxialLengthMeters: result.diagnostics.neck?.axialLength,
                    feasibilityLimitedUpdateCount: result.diagnostics.feasibilityLimitedUpdateCount,
                    minimumFeasibilityStepScale: result.diagnostics.minimumFeasibilityStepScale,
                    elapsedSeconds: result.elapsedSeconds,
                    positionsMeters: result.positions.map { [$0.x, $0.y] },
                    outerDiagnostics: result.outerDiagnostics.map {
                        CompressionFirst3Outer(substepIndex: $0.substepIndex, outerIteration: $0.outerIteration, phiBefore: $0.energyBefore, phiAfter: $0.energyAfter, acceptedStepScale: $0.acceptedStepScale, relativeLinearResidual: $0.relativeLinearResidual, cpuSeconds: $0.cpuSeconds)
                    }
                ))
                let allowed = result.stopReason == .completed || result.stopReason == .converged
                if result.failure != nil || !allowed || crossings > 0 || triangles.invertedCount > 0 {
                    let lastOuter = result.outerDiagnostics.last
                    failureBracket = CompressionFirst3FailureBracket(previousAcceptedFrame: frame - 1, failureFrame: frame, previousAcceptedPositionsMeters: previousAcceptedPositions.map { [$0.x, $0.y] }, entryPositionsMeters: entryState.positions.map { [$0.x, $0.y] }, entryPreviousPositionsMeters: entryState.previousPositions.map { [$0.x, $0.y] }, entryVelocitiesMetersPerSecond: entryState.velocities.map { [$0.x, $0.y] }, entryInverseMassesPerKilogram: entryState.inverseMasses, failurePositionsMeters: result.positions.map { [$0.x, $0.y] }, attemptedSubstepIndex: lastOuter?.substepIndex, attemptedOuterIteration: lastOuter?.outerIteration)
                    break
                }
                previousAcceptedPositions = result.positions
            }
            shapeRecords.append(CompressionFirst3Shape(shape: shape, initialPositionsMeters: initialPositions.map { [$0.x, $0.y] }, frames: frames, failureBracket: failureBracket))
            if failureBracket != nil { break }
        }
        try ProbeOutput.writeJSON(CompressionFirst3Report(
            date: "2026-09-23",
            sourceCommit: commit,
            shapeEnergy: GlobalMaterialShapeEnergy.compressionResistant.rawValue,
            areaCoupling: GlobalMaterialAreaCoupling.sharedCavity.rawValue,
            selfContact: GlobalMaterialSelfContact.boundaryIntegratedBarrier.rawValue,
            budget: ["dtSeconds": 1.0 / 120.0, "substeps": 2, "outerIterationsPerSubstep": 8],
            shapes: shapeRecords,
            interpretation: "completion means only that the short dynamic gate ran without strict crossing, inversion, or numerical stop"
        ), to: outputURL)
        for shape in shapeRecords {
            let last = shape.frames.last!
            print("COMPRESSION-FIRST3 shape=\(shape.shape) frames=\(shape.frames.count) stop=\(last.stopReason) failure=\(last.failure ?? "none") growth=\(last.areaGrowthFromInitialSquareMeters) residual=\(last.areaResidualSquareMeters) p=\(last.sharedCavityPressureNewtonsPerMeter) minJ=\(last.minimumDeterminantFRelativeToCurrentX) crossings=\(last.strictCrossings) inverted=\(last.invertedTriangles) wall=\(shape.frames.reduce(0.0) { $0 + $1.elapsedSeconds })")
        }
    }
}
