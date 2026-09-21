import Foundation

struct CoupledOuterRecord: Codable {
    let substepIndex: Int
    let outerIteration: Int
    let phiBefore: Double
    let phiAfter: Double
    let acceptedStepScale: Double
    let linearResidualNorm: Double
    let relativeLinearResidual: Double
    let cpuSeconds: Double
}

struct CoupledCrossingRecord: Codable {
    let edgeA: [Int]
    let edgeB: [Int]
}

struct CoupledFrameRecord: Codable {
    let frame: Int
    let fill: Double
    let stopReason: String
    let failure: String?
    let areaGoalSquareMeters: Double
    let curveAreaGoalSquareMeters: Double
    let areaGoalDifferenceSquareMeters: Double
    let actualNetAreaSquareMeters: Double
    let areaResidualSquareMeters: Double
    let netAreaGrowthFromInitialSquareMeters: Double
    let trueCrossings: [CoupledCrossingRecord]
    let invertedTriangles: Int
    let minimumTriangleSignedAreaRatioToNormal: Double
    let minimumDeterminantFRelativeToCurrentX: Double
    let boundaryRigidRemovedDeformationFromDeflatedMeters: Double
    let boundaryRigidRemovedDeformationFromCurrentXMeters: Double
    let completedSubsteps: Int
    let stateFinite: Bool
    let topologyValid: Bool
    let solverAreaPressureAvailable: Bool
    let elapsedSeconds: Double
    let outerCPUSeconds: Double
    let outerDiagnostics: [CoupledOuterRecord]
    let positionsMeters: [[Double]]
    let neckPressureGateStatus: String
}

struct CoupledShapeReport: Codable {
    let shape: String
    let particleCount: Int
    let triangleCount: Int
    let initialNetAreaSquareMeters: Double
    let initialPositionsMeters: [[Double]]
    let frames: [CoupledFrameRecord]
}

struct CoupledProbeReport: Codable {
    let date: String
    let sourceCommit: String
    let method: String
    let budget: [String: Double]
    let shapes: [CoupledShapeReport]
}

enum CoupledProbeError: Error {
    case usage
    case missingInflationGeometry(String)
}

@main
enum CoupledMaterialProbeMain {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            throw CoupledProbeError.usage
        }
        let assetsURL = URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let commit = arguments.firstIndex(of: "--commit").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "unrecorded"
        let assets = try ["round", "treble"].map {
            try AssetAdapter.load(assetsURL.appendingPathComponent("\($0).balloonmesh"))
        }
        var shapeReports: [CoupledShapeReport] = []
        for asset in assets {
            let reference = try asset.makeSharedInflationReference()
            guard let inflationGeometry = reference.inflationReferenceGeometry else {
                throw CoupledProbeError.missingInflationGeometry(asset.shape)
            }
            var kernel = try Kernel(state: asset.makeMaterialState(frame: .deflated), reference: reference)
            let initialPositions = kernel.state.positions
            let initialArea = ProbeGeometry.netArea(initialPositions, loops: asset.rings)
            var frames: [CoupledFrameRecord] = []
            for frame in 1...3 {
                let fill = 0.5 * Double(frame) / 60.0
                kernel.setFill(fill)
                let result = try kernel.stepGlobalMaterialExperiment(
                    dt: 1.0 / 120.0,
                    substeps: 2,
                    gravity: .zero,
                    ground: nil
                )
                let positions = result.positions
                let currentX = inflationGeometry.positions(at: fill)
                let curveAreaGoal = reference.triangleAreaConstraints.reduce(0.0) { partial, constraint in
                    partial + constraint.evaluate(positions: currentX).signedArea
                }
                let determinantValues = reference.triangleConstraints.map { constraint in
                    constraint.evaluate(
                        positions: positions,
                        metric: constraint.metric(referencePositions: currentX)
                    ).determinantF
                }
                let triangleMeasurement = ProbeGeometry.triangleMeasurement(
                    current: positions,
                    reference: asset.materialNormal,
                    triangles: asset.materialTriangles
                )
                let boundaryPositions = Array(positions.prefix(asset.raw.vertexCount))
                let boundaryDeformationFromDeflated = ProbeGeometry.rigidRemovedRMS(
                    current: boundaryPositions,
                    reference: asset.deflated,
                    masses: asset.masses
                )
                let boundaryDeformationFromCurrentX = ProbeGeometry.rigidRemovedRMS(
                    current: boundaryPositions,
                    reference: Array(currentX.prefix(asset.raw.vertexCount)),
                    masses: asset.masses
                )
                let crossings = ProbeGeometry.trueCrossings(positions, loops: asset.rings).map {
                    CoupledCrossingRecord(edgeA: [$0.edgeA0, $0.edgeA1], edgeB: [$0.edgeB0, $0.edgeB1])
                }
                let outer = result.outerDiagnostics.map {
                    CoupledOuterRecord(
                        substepIndex: $0.substepIndex,
                        outerIteration: $0.outerIteration,
                        phiBefore: $0.energyBefore,
                        phiAfter: $0.energyAfter,
                        acceptedStepScale: $0.acceptedStepScale,
                        linearResidualNorm: $0.linearResidualNorm,
                        relativeLinearResidual: $0.relativeLinearResidual,
                        cpuSeconds: $0.cpuSeconds
                    )
                }
                frames.append(CoupledFrameRecord(
                    frame: frame,
                    fill: fill,
                    stopReason: result.stopReason.rawValue,
                    failure: result.failure?.rawValue,
                    areaGoalSquareMeters: result.diagnostics.areaGoal,
                    curveAreaGoalSquareMeters: curveAreaGoal,
                    areaGoalDifferenceSquareMeters: result.diagnostics.areaGoal - curveAreaGoal,
                    actualNetAreaSquareMeters: result.diagnostics.actualNetArea,
                    areaResidualSquareMeters: result.diagnostics.areaResidual,
                    netAreaGrowthFromInitialSquareMeters: result.diagnostics.actualNetArea - initialArea,
                    trueCrossings: crossings,
                    invertedTriangles: triangleMeasurement.invertedCount,
                    minimumTriangleSignedAreaRatioToNormal: triangleMeasurement.minimumSignedAreaRatio,
                    minimumDeterminantFRelativeToCurrentX: determinantValues.min() ?? .nan,
                    boundaryRigidRemovedDeformationFromDeflatedMeters: boundaryDeformationFromDeflated,
                    boundaryRigidRemovedDeformationFromCurrentXMeters: boundaryDeformationFromCurrentX,
                    completedSubsteps: result.diagnostics.substepsCompleted,
                    stateFinite: result.diagnostics.isFinite,
                    topologyValid: result.diagnostics.topologyValid,
                    solverAreaPressureAvailable: result.solverAreaPressureAvailable,
                    elapsedSeconds: result.elapsedSeconds,
                    outerCPUSeconds: outer.reduce(0.0) { $0 + $1.cpuSeconds },
                    outerDiagnostics: outer,
                    positionsMeters: positions.map { [$0.x, $0.y] },
                    neckPressureGateStatus: "not-satisfied: fill-dependent reference geometry directly changes the neck reference metric"
                ))

                let stopAllowsNextFrame: Bool
                switch result.stopReason {
                case .completed, .converged: stopAllowsNextFrame = true
                case .stalled, .factorizationFailed, .nonFiniteState, .invalidTopology: stopAllowsNextFrame = false
                }
                if result.failure != nil || !stopAllowsNextFrame || !crossings.isEmpty || triangleMeasurement.invertedCount > 0 {
                    break
                }
            }
            shapeReports.append(CoupledShapeReport(
                shape: asset.shape,
                particleCount: initialPositions.count,
                triangleCount: asset.materialTriangles.count,
                initialNetAreaSquareMeters: initialArea,
                initialPositionsMeters: initialPositions.map { [$0.x, $0.y] },
                frames: frames
            ))
        }
        let report = CoupledProbeReport(
            date: "2026-09-21",
            sourceCommit: commit,
            method: "shared-X global material energy, fixed 8 Gauss-Newton outer iterations, Accelerate sparse Cholesky",
            budget: ["dtSeconds": 1.0 / 120.0, "substeps": 2, "outerIterationsPerSubstep": 8],
            shapes: shapeReports
        )
        try ProbeOutput.writeJSON(report, to: outputURL)
        for shape in shapeReports {
            let last = shape.frames.last!
            print("COUPLED shape=\(shape.shape) frames=\(shape.frames.count) stop=\(last.stopReason) failure=\(last.failure ?? "none") crossings=\(last.trueCrossings.count) inverted=\(last.invertedTriangles) areaResidual=\(last.areaResidualSquareMeters) elapsed=\(shape.frames.reduce(0.0) { $0 + $1.elapsedSeconds })")
        }
    }
}
