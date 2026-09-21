import Foundation

struct RadialDragOuter: Codable {
    let substepIndex: Int
    let outerIteration: Int
    let phiBefore: Double
    let phiAfter: Double
    let acceptedStepScale: Double
    let relativeLinearResidual: Double
    let cpuSeconds: Double
}

struct RadialDragFrame: Codable {
    let frame: Int
    let timeSeconds: Double
    let phase: String
    let stopReason: String
    let failure: String?
    let actualNetAreaSquareMeters: Double
    let areaGoalSquareMeters: Double
    let areaResidualSquareMeters: Double
    let sharedCavityPressureNewtonsPerMeter: Double?
    let holeAreaSquareMeters: Double
    let grabFollowingErrorMeters: Double?
    let boundaryRigidRemovedDeformationMeters: Double
    let boundaryResidualSpeedMetersPerSecond: Double
    let neckRootWidthMeters: Double?
    let neckAxialLengthMeters: Double?
    let neckLipWidthMeters: Double?
    let trueCrossings: Int
    let invertedTriangles: Int
    let minimumDeterminantFRelativeToCurrentX: Double
    let completedSubsteps: Int
    let feasibilityLimitedUpdateCount: Int
    let minimumFeasibilityStepScale: Double
    let elapsedSeconds: Double
    let outerDiagnostics: [RadialDragOuter]
    let keyframePositionsMeters: [[Double]]?
}

struct RadialDragSummary: Codable {
    let shape: String
    let mode: String
    let areaCoupling: String
    let selfContact: String
    let executionStatus: String
    let firstFailureFrame: Int?
    let firstFailureReason: String?
    let anchorVertices: [Int]
    let anchorPositionsMeters: [[Double]]
    let anchorCentroidMeters: [Double]
    let grabVertex: Int
    let grabPositionMeters: [Double]
    let radialDirection: [Double]
    let finalTargetMeters: [Double]
    let peakGrabFollowingErrorMeters: Double?
    let peakBoundaryRigidRemovedDeformationMeters: Double
    let dragEndBoundaryDeformationMeters: Double?
    let releaseEarlyBoundarySpeedMetersPerSecond: Double?
    let releaseLateBoundarySpeedMetersPerSecond: Double?
    let releaseEarlyDeformationPeakMeters: Double?
    let releaseLateDeformationPeakMeters: Double?
    let finalSharedCavityPressureNewtonsPerMeter: Double?
    let initialNeckRootWidthMeters: Double?
    let dragEndNeckRootWidthMeters: Double?
    let finalNeckRootWidthMeters: Double?
    let initialNeckAxialLengthMeters: Double?
    let dragEndNeckAxialLengthMeters: Double?
    let finalNeckAxialLengthMeters: Double?
    let peakTrueCrossings: Int
    let peakInvertedTriangles: Int
    let minimumDeterminantFRelativeToCurrentX: Double
    let medianSubstepCostSeconds: Double?
    let p99SubstepCostSeconds: Double?
    let totalWallSeconds: Double
    let interpretation: String
}

struct RadialDragScene: Codable {
    let summary: RadialDragSummary
    let frames: [RadialDragFrame]
    let failureBracket: RadialDragFailureBracket?
}

struct RadialDragFailureBracket: Codable {
    let previousFrame: Int
    let failureFrame: Int
    let previousPositionsMeters: [[Double]]
    let failurePositionsMeters: [[Double]]
}

struct RadialDragManifest: Codable {
    let date: String
    let sourceCommit: String
    let budget: [String: Double]
    let scenes: [RadialDragSummary]
    let neckPressureGateStatus: String
}

@main
enum RadialDragABMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let moveFrames = 30
    static let holdFrames = 15
    static let releaseFrames = 120
    static let releaseStart = moveFrames + holdFrames
    static let totalFrames = moveFrames + holdFrames + releaseFrames
    static let keyframes = Set([0, moveFrames, releaseStart, totalFrames])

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
        let modes: [(String, GlobalMaterialAreaCoupling, GlobalMaterialSelfContact)] = [
            ("localCells-disabled", .localCells, .disabled),
            ("sharedCavity-barrier", .sharedCavity, .barrier),
        ]
        var summaries: [RadialDragSummary] = []
        for shape in ["round", "treble"] {
            let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
            for (mode, coupling, contact) in modes {
                let scene = try execute(asset: asset, mode: mode, coupling: coupling, contact: contact)
                summaries.append(scene.summary)
                try ProbeOutput.writeJSON(scene, to: outputURL.appendingPathComponent("\(shape)-\(mode).json"))
                print("RADIAL shape=\(shape) mode=\(mode) status=\(scene.summary.executionStatus) error=\(scene.summary.peakGrabFollowingErrorMeters ?? .nan) deformation=\(scene.summary.peakBoundaryRigidRemovedDeformationMeters) speedEarly=\(scene.summary.releaseEarlyBoundarySpeedMetersPerSecond ?? .nan) speedLate=\(scene.summary.releaseLateBoundarySpeedMetersPerSecond ?? .nan) crossings=\(scene.summary.peakTrueCrossings) inverted=\(scene.summary.peakInvertedTriangles) wall=\(scene.summary.totalWallSeconds)")
            }
        }
        try ProbeOutput.writeJSON(RadialDragManifest(
            date: "2026-09-21",
            sourceCommit: commit,
            budget: ["dtSeconds": dt, "substeps": Double(substeps), "outerIterationsPerSubstep": 8, "moveMeters": 0.02, "moveSeconds": Double(moveFrames) * dt, "holdSeconds": Double(holdFrames) * dt, "releaseSeconds": Double(releaseFrames) * dt],
            scenes: summaries,
            neckPressureGateStatus: "not-satisfied: fill-dependent reference geometry directly changes the neck reference metric"
        ), to: outputURL.appendingPathComponent("manifest.json"))
    }

    static func execute(asset: ProbeAsset, mode: String, coupling: GlobalMaterialAreaCoupling, contact: GlobalMaterialSelfContact) throws -> RadialDragScene {
        let reference = try asset.makeSharedInflationReference()
        let currentX = reference.inflationReferenceGeometry!.positions(at: 0.5)
        let grabVertex = asset.apexOppositeNozzle()
        let anchors = twoPointAnchor(asset: asset, grabVertex: grabVertex)
        let anchorCentroid = anchors.reduce(Vec2.zero) { $0 + asset.normal[$1] } / Double(anchors.count)
        let grabPosition = asset.normal[grabVertex]
        let radial = grabPosition - anchorCentroid
        let direction = radial / radial.length
        let finalTarget = grabPosition + direction * 0.02
        var state = asset.makeMaterialState(frame: .normal)
        for vertex in anchors { state.inverseMasses[vertex] = 0.0 }
        var kernel = try Kernel(state: state, reference: reference)
        var frames: [RadialDragFrame] = []
        var previousPositions = kernel.state.positions
        var failureBracket: RadialDragFailureBracket?

        for frame in 0...totalFrames {
            let phase: String
            let grab: GrabConstraint?
            if frame <= moveFrames {
                phase = "move"
                let fraction = Double(frame) / Double(moveFrames)
                grab = GrabConstraint(vertex: grabVertex, target: grabPosition + direction * (0.02 * fraction))
            } else if frame <= releaseStart {
                phase = "hold"
                grab = GrabConstraint(vertex: grabVertex, target: finalTarget)
            } else {
                phase = "release"
                grab = nil
            }
            kernel.setFill(0.5)
            kernel.setGrab(grab)
            let result = frame == 0 ? nil : try kernel.stepGlobalMaterialExperiment(
                dt: dt,
                substeps: substeps,
                gravity: .zero,
                ground: nil,
                areaCoupling: coupling,
                selfContact: contact
            )
            let positions = result?.positions ?? kernel.state.positions
            let velocities = result?.velocities ?? kernel.state.velocities
            let diagnostics = result?.diagnostics ?? kernel.currentDiagnostics()
            let boundary = Array(positions.prefix(asset.raw.vertexCount))
            let boundaryVelocities = Array(velocities.prefix(asset.raw.vertexCount))
            let triangles = ProbeGeometry.triangleMeasurement(current: positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
            let crossings = ProbeGeometry.trueCrossings(positions, loops: asset.rings).count
            let minF = reference.triangleConstraints.map {
                $0.evaluate(positions: positions, metric: $0.metric(referencePositions: currentX)).determinantF
            }.min() ?? .nan
            let measurement = ProbeGeometry.measurement(current: positions, reference: asset.materialNormal, velocities: velocities, masses: asset.materialMasses, loops: asset.rings)
            let areaGoal = result?.diagnostics.areaGoal ?? ProbeGeometry.netArea(currentX, loops: asset.rings)
            frames.append(RadialDragFrame(
                frame: frame,
                timeSeconds: Double(frame) * dt,
                phase: phase,
                stopReason: result?.stopReason.rawValue ?? "initial",
                failure: result?.failure?.rawValue,
                actualNetAreaSquareMeters: diagnostics.actualNetArea,
                areaGoalSquareMeters: areaGoal,
                areaResidualSquareMeters: diagnostics.actualNetArea - areaGoal,
                sharedCavityPressureNewtonsPerMeter: coupling == .sharedCavity ? diagnostics.constitutivePressure2D : nil,
                holeAreaSquareMeters: measurement.holeAreaSquareMeters,
                grabFollowingErrorMeters: grab.map { ProbeGeometry.distance(positions[$0.vertex], $0.target) },
                boundaryRigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: boundary, reference: asset.normal, masses: asset.masses),
                boundaryResidualSpeedMetersPerSecond: ProbeGeometry.residualSpeedRMS(positions: boundary, velocities: boundaryVelocities, masses: asset.masses),
                neckRootWidthMeters: diagnostics.neck?.rootWidth,
                neckAxialLengthMeters: diagnostics.neck?.axialLength,
                neckLipWidthMeters: diagnostics.neck?.tipWidth,
                trueCrossings: crossings,
                invertedTriangles: triangles.invertedCount,
                minimumDeterminantFRelativeToCurrentX: minF,
                completedSubsteps: diagnostics.substepsCompleted,
                feasibilityLimitedUpdateCount: diagnostics.feasibilityLimitedUpdateCount,
                minimumFeasibilityStepScale: diagnostics.minimumFeasibilityStepScale,
                elapsedSeconds: result?.elapsedSeconds ?? 0.0,
                outerDiagnostics: result?.outerDiagnostics.map {
                    RadialDragOuter(substepIndex: $0.substepIndex, outerIteration: $0.outerIteration, phiBefore: $0.energyBefore, phiAfter: $0.energyAfter, acceptedStepScale: $0.acceptedStepScale, relativeLinearResidual: $0.relativeLinearResidual, cpuSeconds: $0.cpuSeconds)
                } ?? [],
                keyframePositionsMeters: keyframes.contains(frame) ? positions.map { [$0.x, $0.y] } : nil
            ))
            if let result {
                let allowed = result.stopReason == .completed || result.stopReason == .converged
                if result.failure != nil || !allowed || crossings > 0 || triangles.invertedCount > 0 {
                    failureBracket = RadialDragFailureBracket(
                        previousFrame: frame - 1,
                        failureFrame: frame,
                        previousPositionsMeters: previousPositions.map { [$0.x, $0.y] },
                        failurePositionsMeters: positions.map { [$0.x, $0.y] }
                    )
                    break
                }
            }
            previousPositions = positions
        }

        let failed = frames.first { $0.failure != nil || !["initial", "completed", "converged"].contains($0.stopReason) || $0.trueCrossings > 0 || $0.invertedTriangles > 0 }
        let grabbed = frames.filter { $0.frame <= releaseStart }
        let release = frames.filter { $0.frame > releaseStart }
        let early = Array(release.prefix(30))
        let late = Array(release.suffix(30))
        let releaseComplete = failed == nil && frames.last?.frame == totalFrames
        let dynamicCosts = frames.dropFirst().compactMap { $0.completedSubsteps > 0 ? $0.elapsedSeconds / Double($0.completedSubsteps) : nil }
        let summary = RadialDragSummary(
            shape: asset.shape,
            mode: mode,
            areaCoupling: coupling.rawValue,
            selfContact: contact.rawValue,
            executionStatus: failed == nil && frames.last?.frame == totalFrames ? "ran-to-end" : "failed",
            firstFailureFrame: failed?.frame,
            firstFailureReason: failed.map { $0.failure ?? ($0.trueCrossings > 0 ? "trueCrossing" : ($0.invertedTriangles > 0 ? "triangleInversion" : $0.stopReason)) },
            anchorVertices: anchors,
            anchorPositionsMeters: anchors.map { [asset.normal[$0].x, asset.normal[$0].y] },
            anchorCentroidMeters: [anchorCentroid.x, anchorCentroid.y],
            grabVertex: grabVertex,
            grabPositionMeters: [grabPosition.x, grabPosition.y],
            radialDirection: [direction.x, direction.y],
            finalTargetMeters: [finalTarget.x, finalTarget.y],
            peakGrabFollowingErrorMeters: grabbed.compactMap(\.grabFollowingErrorMeters).max(),
            peakBoundaryRigidRemovedDeformationMeters: frames.map(\.boundaryRigidRemovedDeformationMeters).max() ?? 0.0,
            dragEndBoundaryDeformationMeters: frames.first { $0.frame == releaseStart }?.boundaryRigidRemovedDeformationMeters,
            releaseEarlyBoundarySpeedMetersPerSecond: releaseComplete ? mean(early.map(\.boundaryResidualSpeedMetersPerSecond)) : nil,
            releaseLateBoundarySpeedMetersPerSecond: releaseComplete ? mean(late.map(\.boundaryResidualSpeedMetersPerSecond)) : nil,
            releaseEarlyDeformationPeakMeters: releaseComplete ? early.map(\.boundaryRigidRemovedDeformationMeters).max() : nil,
            releaseLateDeformationPeakMeters: releaseComplete ? late.map(\.boundaryRigidRemovedDeformationMeters).max() : nil,
            finalSharedCavityPressureNewtonsPerMeter: frames.last?.sharedCavityPressureNewtonsPerMeter,
            initialNeckRootWidthMeters: frames.first?.neckRootWidthMeters,
            dragEndNeckRootWidthMeters: frames.first { $0.frame == releaseStart }?.neckRootWidthMeters,
            finalNeckRootWidthMeters: frames.last?.neckRootWidthMeters,
            initialNeckAxialLengthMeters: frames.first?.neckAxialLengthMeters,
            dragEndNeckAxialLengthMeters: frames.first { $0.frame == releaseStart }?.neckAxialLengthMeters,
            finalNeckAxialLengthMeters: frames.last?.neckAxialLengthMeters,
            peakTrueCrossings: frames.map(\.trueCrossings).max() ?? 0,
            peakInvertedTriangles: frames.map(\.invertedTriangles).max() ?? 0,
            minimumDeterminantFRelativeToCurrentX: frames.map(\.minimumDeterminantFRelativeToCurrentX).min() ?? .nan,
            medianSubstepCostSeconds: ProbeOutput.percentile(dynamicCosts, fraction: 0.5),
            p99SubstepCostSeconds: ProbeOutput.percentile(dynamicCosts, fraction: 0.99),
            totalWallSeconds: frames.dropFirst().reduce(0.0) { $0 + $1.elapsedSeconds },
            interpretation: "positive behavior probe only; no legacy stiffness target and no overall behavior pass"
        )
        return RadialDragScene(summary: summary, frames: frames, failureBracket: failureBracket)
    }

    static func twoPointAnchor(asset: ProbeAsset, grabVertex: Int) -> [Int] {
        let anchor = asset.anchorOppositeGrab(grabVertex)
        let outer = asset.rings.first { $0.kind == "outer" }!.indices
        let offset = outer.firstIndex(of: anchor)!
        let neighbors = [outer[(offset + outer.count - 1) % outer.count], outer[(offset + 1) % outer.count]]
        let nozzle = Set(asset.raw.nozzle.vertices)
        let adjacent = neighbors.filter { !nozzle.contains($0) && $0 != grabVertex }.min {
            ProbeGeometry.distance(asset.normal[anchor], asset.normal[$0]) < ProbeGeometry.distance(asset.normal[anchor], asset.normal[$1])
        }!
        return [anchor, adjacent]
    }

    static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0.0, +) / Double(values.count)
    }
}
