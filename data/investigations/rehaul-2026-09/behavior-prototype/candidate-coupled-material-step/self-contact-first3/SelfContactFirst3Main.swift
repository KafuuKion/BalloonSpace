import Foundation

struct ContactFirst3Outer: Codable {
    let substepIndex: Int
    let outerIteration: Int
    let phiBefore: Double
    let phiAfter: Double
    let acceptedStepScale: Double
    let relativeLinearResidual: Double
    let cpuSeconds: Double
}

struct ContactFirst3Frame: Codable {
    let shape: String
    let frame: Int
    let fill: Double
    let stopReason: String
    let failure: String?
    let completedSubsteps: Int
    let areaGoalSquareMeters: Double
    let actualNetAreaSquareMeters: Double
    let areaResidualSquareMeters: Double
    let areaGrowthFromInitialSquareMeters: Double
    let constitutivePressureNewtonsPerMeter: Double
    let trueCrossings: Int
    let invertedTriangles: Int
    let minimumDeterminantFRelativeToCurrentX: Double
    let boundaryRigidRemovedDeformationFromCurrentXMeters: Double
    let neckRootWidthMeters: Double?
    let neckAxialLengthMeters: Double?
    let neckLipWidthMeters: Double?
    let feasibilityLimitedUpdateCount: Int
    let minimumFeasibilityStepScale: Double
    let elapsedSeconds: Double
    let positionsMeters: [[Double]]
    let outerDiagnostics: [ContactFirst3Outer]
}

struct ContactFirst3Shape: Codable {
    let shape: String
    let initialNetAreaSquareMeters: Double
    let initialPositionsMeters: [[Double]]
    let frames: [ContactFirst3Frame]
}

struct ContactFirst3Report: Codable {
    let date: String
    let sourceCommit: String
    let areaCoupling: String
    let selfContact: String
    let budget: [String: Double]
    let shapes: [ContactFirst3Shape]
    let neckPressureGateStatus: String
}

@main
enum SelfContactFirst3Main {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            throw ProbeFailure.usage
        }
        let assetsURL = URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let commit = arguments.firstIndex(of: "--commit").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "unrecorded"
        var shapeRecords: [ContactFirst3Shape] = []
        for shape in ["round", "treble"] {
            let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
            let reference = try asset.makeSharedInflationReference()
            let inflationGeometry = reference.inflationReferenceGeometry!
            var kernel = try Kernel(state: asset.makeMaterialState(frame: .deflated), reference: reference)
            let initialPositions = kernel.state.positions
            let initialArea = ProbeGeometry.netArea(initialPositions, loops: asset.rings)
            var frames: [ContactFirst3Frame] = []
            for frame in 1...3 {
                let fill = 0.5 * Double(frame) / 60.0
                kernel.setFill(fill)
                let result = try kernel.stepGlobalMaterialExperiment(
                    dt: 1.0 / 120.0,
                    substeps: 2,
                    gravity: .zero,
                    ground: nil,
                    areaCoupling: .sharedCavity,
                    selfContact: .barrier
                )
                let currentX = inflationGeometry.positions(at: fill)
                let boundaryPositions = Array(result.positions.prefix(asset.raw.vertexCount))
                let crossings = ProbeGeometry.trueCrossings(result.positions, loops: asset.rings).count
                let triangles = ProbeGeometry.triangleMeasurement(current: result.positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
                let minF = reference.triangleConstraints.map {
                    $0.evaluate(positions: result.positions, metric: $0.metric(referencePositions: currentX)).determinantF
                }.min() ?? .nan
                frames.append(ContactFirst3Frame(
                    shape: shape,
                    frame: frame,
                    fill: fill,
                    stopReason: result.stopReason.rawValue,
                    failure: result.failure?.rawValue,
                    completedSubsteps: result.diagnostics.substepsCompleted,
                    areaGoalSquareMeters: result.diagnostics.areaGoal,
                    actualNetAreaSquareMeters: result.diagnostics.actualNetArea,
                    areaResidualSquareMeters: result.diagnostics.areaResidual,
                    areaGrowthFromInitialSquareMeters: result.diagnostics.actualNetArea - initialArea,
                    constitutivePressureNewtonsPerMeter: result.diagnostics.constitutivePressure2D,
                    trueCrossings: crossings,
                    invertedTriangles: triangles.invertedCount,
                    minimumDeterminantFRelativeToCurrentX: minF,
                    boundaryRigidRemovedDeformationFromCurrentXMeters: ProbeGeometry.rigidRemovedRMS(current: boundaryPositions, reference: Array(currentX.prefix(asset.raw.vertexCount)), masses: asset.masses),
                    neckRootWidthMeters: result.diagnostics.neck?.rootWidth,
                    neckAxialLengthMeters: result.diagnostics.neck?.axialLength,
                    neckLipWidthMeters: result.diagnostics.neck?.tipWidth,
                    feasibilityLimitedUpdateCount: result.diagnostics.feasibilityLimitedUpdateCount,
                    minimumFeasibilityStepScale: result.diagnostics.minimumFeasibilityStepScale,
                    elapsedSeconds: result.elapsedSeconds,
                    positionsMeters: result.positions.map { [$0.x, $0.y] },
                    outerDiagnostics: result.outerDiagnostics.map {
                        ContactFirst3Outer(
                            substepIndex: $0.substepIndex,
                            outerIteration: $0.outerIteration,
                            phiBefore: $0.energyBefore,
                            phiAfter: $0.energyAfter,
                            acceptedStepScale: $0.acceptedStepScale,
                            relativeLinearResidual: $0.relativeLinearResidual,
                            cpuSeconds: $0.cpuSeconds
                        )
                    }
                ))
                let allowed = result.stopReason == .completed || result.stopReason == .converged
                if result.failure != nil || !allowed || crossings > 0 || triangles.invertedCount > 0 { break }
            }
            shapeRecords.append(ContactFirst3Shape(
                shape: shape,
                initialNetAreaSquareMeters: initialArea,
                initialPositionsMeters: initialPositions.map { [$0.x, $0.y] },
                frames: frames
            ))
        }
        let report = ContactFirst3Report(
            date: "2026-09-21",
            sourceCommit: commit,
            areaCoupling: "sharedCavity",
            selfContact: "barrier",
            budget: ["dtSeconds": 1.0 / 120.0, "substeps": 2, "outerIterationsPerSubstep": 8],
            shapes: shapeRecords,
            neckPressureGateStatus: "not-satisfied: fill-dependent reference geometry directly changes the neck reference metric"
        )
        try ProbeOutput.writeJSON(report, to: outputURL)
        for shape in shapeRecords {
            let last = shape.frames.last!
            print("CONTACT3 shape=\(shape.shape) frames=\(shape.frames.count) stop=\(last.stopReason) failure=\(last.failure ?? "none") growth=\(last.areaGrowthFromInitialSquareMeters) residual=\(last.areaResidualSquareMeters) p=\(last.constitutivePressureNewtonsPerMeter) crossings=\(last.trueCrossings) inverted=\(last.invertedTriangles) minF=\(last.minimumDeterminantFRelativeToCurrentX) elapsed=\(shape.frames.reduce(0.0) { $0 + $1.elapsedSeconds })")
        }
    }
}
