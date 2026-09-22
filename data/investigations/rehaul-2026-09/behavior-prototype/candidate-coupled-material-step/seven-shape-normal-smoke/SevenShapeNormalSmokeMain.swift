import Foundation

struct NormalSmokeFrame: Codable {
    let frame: Int
    let stopReason: String
    let failure: String?
    let actualNetAreaSquareMeters: Double
    let areaChangeFromInitialSquareMeters: Double
    let boundaryRMSDisplacementMeters: Double
    let boundaryMaximumDisplacementMeters: Double
    let boundaryRigidRemovedDeformationMeters: Double
    let boundaryResidualSpeedMetersPerSecond: Double
    let strictCrossings: Int
    let invertedTriangles: Int
    let minimumMaterialJacobian: Double
    let feasibilityLimitedUpdateCount: Int
    let minimumFeasibilityStepScale: Double
    let elapsedSeconds: Double
}

struct NormalSmokeShape: Codable {
    let shape: String
    let sourceFile: String
    let boundaryNodeCount: Int?
    let materialNodeCount: Int?
    let materialTriangleCount: Int?
    let ringCount: Int?
    let holeRingCount: Int?
    let holeBoundaryNodeCount: Int?
    let executionStatus: String
    let firstFailureFrame: Int?
    let firstFailureReason: String?
    let initialStrictCrossings: Int?
    let initialInvertedTriangles: Int?
    let peakStrictCrossings: Int?
    let peakInvertedTriangles: Int?
    let initialNetAreaSquareMeters: Double?
    let finalNetAreaSquareMeters: Double?
    let finalAreaChangeSquareMeters: Double?
    let finalBoundaryRMSDisplacementMeters: Double?
    let finalBoundaryMaximumDisplacementMeters: Double?
    let peakBoundaryRigidRemovedDeformationMeters: Double?
    let finalBoundaryRigidRemovedDeformationMeters: Double?
    let finalStopReason: String?
    let totalWallSeconds: Double?
    let adapterOrRuntimeError: String?
    let frames: [NormalSmokeFrame]
}

struct NormalSmokeReport: Codable {
    let date: String
    let sourceCommit: String
    let purpose: String
    let shapes: [String]
    let initialState: String
    let areaCoupling: String
    let selfContact: String
    let shapeEnergy: String
    let budget: [String: Double]
    let completedShapeCount: Int
    let failedShapeCount: Int
    let records: [NormalSmokeShape]
    let interpretation: String
}

@main
enum SevenShapeNormalSmokeMain {
    static let shapeNames = ["round", "heart", "bunny", "rabbit-cookie", "donut", "treble", "notes"]
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let lastFrame = 12

    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            throw ProbeFailure.usage
        }
        let assetsURL = URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1], isDirectory: true)
        let commit = arguments.firstIndex(of: "--commit").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "unrecorded"
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        var records: [NormalSmokeShape] = []
        for shape in shapeNames {
            do {
                let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
                let record = try execute(asset: asset, outputURL: outputURL)
                records.append(record)
                print("NORMAL-SMOKE shape=\(shape) status=\(record.executionStatus) frames=\(record.frames.count - 1) stop=\(record.finalStopReason ?? "none") crossings=\(record.peakStrictCrossings ?? -1) inverted=\(record.peakInvertedTriangles ?? -1) areaDelta=\(record.finalAreaChangeSquareMeters ?? .nan) displacement=\(record.finalBoundaryMaximumDisplacementMeters ?? .nan) deformation=\(record.finalBoundaryRigidRemovedDeformationMeters ?? .nan) wall=\(record.totalWallSeconds ?? .nan)")
            } catch {
                records.append(failedAdapterRecord(shape: shape, error: error))
                print("NORMAL-SMOKE shape=\(shape) status=failed error=\(error)")
            }
        }
        let report = NormalSmokeReport(
            date: "2026-09-22",
            sourceCommit: commit,
            purpose: "twelve-frame normal-state smoke across all seven real assets to expose adapter dependence, initial topology defects, and obvious static drift",
            shapes: shapeNames,
            initialState: "normal-fill-0.5",
            areaCoupling: GlobalMaterialAreaCoupling.sharedCavity.rawValue,
            selfContact: GlobalMaterialSelfContact.areaWeightedBarrier.rawValue,
            shapeEnergy: GlobalMaterialShapeEnergy.compressionResistant.rawValue,
            budget: ["dtSeconds": dt, "substeps": Double(substeps), "outerIterationsPerSubstep": 8, "lastFrame": Double(lastFrame)],
            completedShapeCount: records.filter { $0.executionStatus == "ran-to-end" }.count,
            failedShapeCount: records.filter { $0.executionStatus != "ran-to-end" }.count,
            records: records,
            interpretation: "This is a 12-frame zero-gravity, no-grab normal-state smoke only; it does not establish complete visual quality, import generalization, strong-force behavior, inflation, release, or product readiness."
        )
        try ProbeOutput.writeJSON(report, to: outputURL.appendingPathComponent("results.json"))
    }

    static func execute(asset: ProbeAsset, outputURL: URL) throws -> NormalSmokeShape {
        let reference = try asset.makeSharedInflationReference()
        let currentX = reference.inflationReferenceGeometry!.positions(at: 0.5)
        var kernel = try Kernel(state: asset.makeMaterialState(frame: .normal), reference: reference)
        let initialPositions = kernel.state.positions
        let initialBoundary = Array(initialPositions.prefix(asset.raw.vertexCount))
        let initialArea = ProbeGeometry.netArea(initialPositions, loops: asset.rings)
        let initialCrossings = ProbeGeometry.trueCrossings(initialPositions, loops: asset.rings).count
        let initialTriangles = ProbeGeometry.triangleMeasurement(current: initialPositions, reference: asset.materialNormal, triangles: asset.materialTriangles)
        var frames: [NormalSmokeFrame] = []
        var finalPositions = initialPositions

        for frame in 0...lastFrame {
            kernel.setFill(0.5)
            kernel.setGrab(nil)
            let result = frame == 0 ? nil : try kernel.stepGlobalMaterialExperiment(
                dt: dt,
                substeps: substeps,
                gravity: .zero,
                ground: nil,
                areaCoupling: .sharedCavity,
                selfContact: .areaWeightedBarrier,
                shapeEnergy: .compressionResistant
            )
            let positions = result?.positions ?? kernel.state.positions
            let velocities = result?.velocities ?? kernel.state.velocities
            let diagnostics = result?.diagnostics ?? kernel.currentDiagnostics()
            let boundary = Array(positions.prefix(asset.raw.vertexCount))
            let boundaryVelocities = Array(velocities.prefix(asset.raw.vertexCount))
            let crossings = ProbeGeometry.trueCrossings(positions, loops: asset.rings).count
            let triangles = ProbeGeometry.triangleMeasurement(current: positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
            let minJ = reference.triangleConstraints.map {
                $0.evaluate(positions: positions, metric: $0.metric(referencePositions: currentX)).determinantF
            }.min() ?? 0.0
            let rmsDisplacement = sqrt(zip(boundary, initialBoundary).reduce(0.0) {
                $0 + ($1.0 - $1.1).lengthSquared
            } / Double(boundary.count))
            let maximumDisplacement = zip(boundary, initialBoundary).map { ($0.0 - $0.1).length }.max() ?? 0.0
            frames.append(NormalSmokeFrame(
                frame: frame,
                stopReason: result?.stopReason.rawValue ?? "initial",
                failure: result?.failure?.rawValue,
                actualNetAreaSquareMeters: diagnostics.actualNetArea,
                areaChangeFromInitialSquareMeters: diagnostics.actualNetArea - initialArea,
                boundaryRMSDisplacementMeters: rmsDisplacement,
                boundaryMaximumDisplacementMeters: maximumDisplacement,
                boundaryRigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: boundary, reference: initialBoundary, masses: asset.masses),
                boundaryResidualSpeedMetersPerSecond: ProbeGeometry.residualSpeedRMS(positions: boundary, velocities: boundaryVelocities, masses: asset.masses),
                strictCrossings: crossings,
                invertedTriangles: triangles.invertedCount,
                minimumMaterialJacobian: minJ,
                feasibilityLimitedUpdateCount: diagnostics.feasibilityLimitedUpdateCount,
                minimumFeasibilityStepScale: diagnostics.minimumFeasibilityStepScale,
                elapsedSeconds: result?.elapsedSeconds ?? 0.0
            ))
            finalPositions = positions
            if let result {
                let allowed = result.stopReason == .completed || result.stopReason == .converged
                if result.failure != nil || !allowed || crossings > 0 || triangles.invertedCount > 0 { break }
            }
        }

        let failure = frames.first { $0.failure != nil || !["initial", "completed", "converged"].contains($0.stopReason) || $0.strictCrossings > 0 || $0.invertedTriangles > 0 }
        let completed = failure == nil && frames.last?.frame == lastFrame
        try ProbeOutput.writeSVG(positions: initialPositions, loops: asset.rings, asset: asset, title: "\(asset.shape) normal smoke frame 0", grabVertex: nil, to: outputURL.appendingPathComponent("\(asset.shape)-f0.svg"))
        try ProbeOutput.writeSVG(positions: finalPositions, loops: asset.rings, asset: asset, title: "\(asset.shape) normal smoke frame \(frames.last!.frame)", grabVertex: nil, to: outputURL.appendingPathComponent("\(asset.shape)-f\(frames.last!.frame).svg"))
        return NormalSmokeShape(
            shape: asset.shape,
            sourceFile: asset.sourceURL.lastPathComponent,
            boundaryNodeCount: asset.raw.vertexCount,
            materialNodeCount: asset.materialNormal.count,
            materialTriangleCount: asset.materialTriangles.count,
            ringCount: asset.rings.count,
            holeRingCount: asset.rings.filter { $0.kind == "hole" }.count,
            holeBoundaryNodeCount: asset.rings.filter { $0.kind == "hole" }.reduce(0) { $0 + $1.count },
            executionStatus: completed ? "ran-to-end" : "failed",
            firstFailureFrame: failure?.frame,
            firstFailureReason: failure.map { $0.failure ?? ($0.strictCrossings > 0 ? "strictCrossing" : ($0.invertedTriangles > 0 ? "triangleInversion" : $0.stopReason)) },
            initialStrictCrossings: initialCrossings,
            initialInvertedTriangles: initialTriangles.invertedCount,
            peakStrictCrossings: frames.map(\.strictCrossings).max(),
            peakInvertedTriangles: frames.map(\.invertedTriangles).max(),
            initialNetAreaSquareMeters: initialArea,
            finalNetAreaSquareMeters: frames.last?.actualNetAreaSquareMeters,
            finalAreaChangeSquareMeters: frames.last?.areaChangeFromInitialSquareMeters,
            finalBoundaryRMSDisplacementMeters: frames.last?.boundaryRMSDisplacementMeters,
            finalBoundaryMaximumDisplacementMeters: frames.last?.boundaryMaximumDisplacementMeters,
            peakBoundaryRigidRemovedDeformationMeters: frames.map(\.boundaryRigidRemovedDeformationMeters).max(),
            finalBoundaryRigidRemovedDeformationMeters: frames.last?.boundaryRigidRemovedDeformationMeters,
            finalStopReason: frames.last?.stopReason,
            totalWallSeconds: frames.dropFirst().reduce(0.0) { $0 + $1.elapsedSeconds },
            adapterOrRuntimeError: nil,
            frames: frames
        )
    }

    static func failedAdapterRecord(shape: String, error: Error) -> NormalSmokeShape {
        NormalSmokeShape(
            shape: shape, sourceFile: "\(shape).balloonmesh", boundaryNodeCount: nil, materialNodeCount: nil,
            materialTriangleCount: nil, ringCount: nil, holeRingCount: nil, holeBoundaryNodeCount: nil,
            executionStatus: "adapter-or-runtime-failed", firstFailureFrame: nil, firstFailureReason: "adapterOrRuntimeError",
            initialStrictCrossings: nil, initialInvertedTriangles: nil, peakStrictCrossings: nil, peakInvertedTriangles: nil,
            initialNetAreaSquareMeters: nil, finalNetAreaSquareMeters: nil, finalAreaChangeSquareMeters: nil,
            finalBoundaryRMSDisplacementMeters: nil, finalBoundaryMaximumDisplacementMeters: nil,
            peakBoundaryRigidRemovedDeformationMeters: nil, finalBoundaryRigidRemovedDeformationMeters: nil,
            finalStopReason: nil, totalWallSeconds: nil, adapterOrRuntimeError: String(describing: error), frames: []
        )
    }
}
