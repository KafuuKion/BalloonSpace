import Foundation

struct SeparatedCrossing: Codable {
    let edgeA: [Int]
    let edgeB: [Int]
}

struct SeparatedOuter: Codable {
    let substepIndex: Int
    let outerIteration: Int
    let phiBefore: Double
    let phiAfter: Double
    let acceptedStepScale: Double
    let relativeLinearResidual: Double?
    let relativeLinearResidualWasNonFinite: Bool
    let cpuSeconds: Double
}

struct SeparatedStateSnapshot: Codable {
    let positionsMeters: [[Double]]
    let previousPositionsMeters: [[Double]]
    let velocitiesMetersPerSecond: [[Double]]
}

struct SeparatedFrame: Codable {
    let frame: Int
    let timeSeconds: Double
    let phase: String
    let stopReason: String
    let failure: String?
    let targetMeters: [Double]?
    let grabPositionMeters: [Double]
    let grabFollowingErrorMeters: Double?
    let grabReactionForceNewtons: Double?
    let actualNetAreaSquareMeters: Double
    let areaGoalSquareMeters: Double
    let areaResidualSquareMeters: Double
    let sharedCavityPressureNewtonsPerMeter: Double
    let boundaryRigidRemovedDeformationMeters: Double
    let boundaryResidualSpeedMetersPerSecond: Double
    let boundarySpeedRMSMetersPerSecond: Double
    let boundarySpeedMaxMetersPerSecond: Double
    let grabSpeedMetersPerSecond: Double
    let strictAllCrossings: [SeparatedCrossing]
    let strictBodyCrossings: [SeparatedCrossing]
    let minimumNonAdjacentBoundaryGapMeters: Double
    let invertedTriangles: Int
    let minimumMaterialJacobian: Double
    let feasibilityLimitedUpdateCount: Int
    let minimumFeasibilityStepScale: Double
    let elapsedSeconds: Double
    let maximumParticleDisplacementFromFrameEntryMeters: Double
    let maximumDisplacementVertex: Int
    let positionsMeters: [[Double]]?
    let entryState: SeparatedStateSnapshot?
    let resultState: SeparatedStateSnapshot?
    let outerDiagnostics: [SeparatedOuter]
}

struct SeparatedFrozenState: Codable {
    let sourceCommit: String
    let asset: String
    let frame: Int
    let fill: Double
    let dtSeconds: Double
    let substeps: Int
    let areaCoupling: String
    let selfContact: String
    let shapeEnergy: String
    let positionsMeters: [[Double]]
    let previousPositionsMeters: [[Double]]
    let velocitiesMetersPerSecond: [[Double]]
    let inverseMassesPerKilogram: [Double]
    let grabVertex: Int
    let grabTargetMeters: [Double]?
    let grabComplianceMetersPerNewton: Double?
    let expectedStopReason: String
    let attemptedSubstepIndex: Int?
    let attemptedOuterIteration: Int?
}

struct SeparatedFailure: Codable {
    let previousAcceptedFrame: Int
    let failureFrame: Int
    let previousAcceptedPositionsMeters: [[Double]]
    let failurePositionsMeters: [[Double]]
    let frozenEntryState: SeparatedFrozenState
}

struct MaterialDissipationSubstep: Codable {
    let frame: Int
    let substep: Int
    let materialDissipationPotentialJ: Double
    let materialDissipationWorkJ: Double
    let airDragWorkJ: Double
    let trianglePolarRotationAnglesDegrees: [Double]
    let maximumParticleDisplacementMeters: Double
    let strictCrossings: Int
    let invertedTriangles: Int
    let stopReason: String
    let failure: String?
}

struct SeparatedReport: Codable {
    let date: String
    let sourceCommit: String
    let purpose: String
    let kernelSourceCommit: String
    let totalInertialMassKg: Double
    let airDragCoefficient: Double
    let dampingRatePerSecond: Double
    let materialRelaxationTimeSeconds: Double
    let runKind: String
    let asset: String
    let initialState: String
    let areaCoupling: String
    let selfContact: String
    let shapeEnergy: String
    let fixedSupportVertices: [Int]
    let grabVertex: Int
    let dragDirection: [Double]
    let targetDisplacementMeters: Double
    let targetSpeedMetersPerSecond: Double
    let budget: [String: Double]
    let requestedLastFrame: Int
    let executionStatus: String
    let firstFailureFrame: Int?
    let firstFailureReason: String?
    let peakGrabReactionForceNewtons: Double?
    let peakGrabFollowingErrorMeters: Double?
    let peakBoundaryRigidRemovedDeformationMeters: Double
    let maximumSingleFrameParticleDisplacementMeters: Double
    let maximumSingleFrameDisplacementFrame: Int
    let maximumSingleFrameDisplacementVertex: Int
    let releaseEarlyBoundarySpeedMetersPerSecond: Double?
    let releaseLateBoundarySpeedMetersPerSecond: Double?
    let releaseEarlyDeformationPeakMeters: Double?
    let releaseLateDeformationPeakMeters: Double?
    let peakStrictAllCrossings: Int
    let peakStrictBodyCrossings: Int
    let minimumBoundaryGapMeters: Double
    let peakInvertedTriangles: Int
    let minimumMaterialJacobian: Double
    let totalWallSeconds: Double
    let failure: SeparatedFailure?
    let frames: [SeparatedFrame]
    let substeps: [MaterialDissipationSubstep]
}

struct FaceOnlyStatic: Codable {
    let date: String
    let sourceCommit: String
    let asset: String
    let originalDistanceCounts: [String: Int]
    let faceOnlyDistanceCounts: [String: Int]
    let knotConstraintsUnchanged: Bool
    let uniformTriangleMuUnchanged: Bool
    let triangleTopologyDmAndAreaUnchanged: Bool
    let inflationReferenceUnchanged: Bool
    let triangleAreaConstraintsUnchanged: Bool
    let materialMassesUnchanged: Bool
    let contactScaleUnchanged: Bool
    let uniformTriangleMu2D: Double
    let materialMassKilograms: Double
}

@main
enum MaterialDissipationFullMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let h = dt / Double(substeps)
    static let moveFrames = 24
    static let holdFrames = 240
    static let releaseFrames = 120
    static let tau = 0.04
    static let releaseStart = moveFrames + holdFrames
    static let totalFrames = moveFrames + holdFrames + releaseFrames
    static let nearHead = Array(77...91)
    static let farHead = Array(27...41)

    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            throw ProbeFailure.usage
        }
        let assetsURL = URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let commit = stringArgument("--commit", in: arguments) ?? "unrecorded"
        let requestedLastFrame = min(Int(stringArgument("--last-frame", in: arguments) ?? "12") ?? 12, totalFrames)
        let failureOutputURL = stringArgument("--failure-output", in: arguments).map(URL.init(fileURLWithPath:))
        let massInputURL = URL(fileURLWithPath: stringArgument("--mass-input", in: arguments)!)
        let massInput = try JSONSerialization.jsonObject(with: Data(contentsOf: massInputURL)) as! [String: Any]
        let totalMass = (massInput["standard_inertial_mass_total_kg"] as! NSNumber).doubleValue
        let normalArea = (massInput["normal_net_area_m2"] as! NSNumber).doubleValue
        let airDragCoefficient = 0.5 * (massInput["default_air_density_kg_m3"] as! NSNumber).doubleValue * 0.47 * normalArea
        let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("notes.balloonmesh"))
        precondition(abs(ProbeGeometry.netArea(asset.materialNormal, loops: asset.rings) - normalArea) < 1e-10)
        let original = try asset.makeSharedInflationReference()
        var reference = original
        reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
        let staticResult = try checkStatic(asset: asset, original: original, faceOnly: reference, commit: commit)
        if arguments.contains("--static") {
            try ProbeOutput.writeJSON(staticResult, to: outputURL)
            print("NOTES-FACE-ONLY-STATIC original=\(staticResult.originalDistanceCounts) filtered=\(staticResult.faceOnlyDistanceCounts) mu=\(staticResult.uniformTriangleMu2D)")
            return
        }
        guard requestedLastFrame >= 1 else { throw ProbeFailure.usage }
        let report = try execute(asset: asset, reference: reference, commit: commit, requestedLastFrame: requestedLastFrame, totalMass: totalMass, airDragCoefficient: airDragCoefficient)
        try ProbeOutput.writeJSON(report, to: outputURL)
        if let frozen = report.failure?.frozenEntryState, let failureOutputURL {
            try ProbeOutput.writeJSON(frozen, to: failureOutputURL)
        }
        let failureFrameText = report.firstFailureFrame.map(String.init) ?? "none"
        let failureReasonText = report.firstFailureReason ?? "none"
        print("NOTES-MATERIAL-DISSIPATION kind=\(report.runKind) status=\(report.executionStatus) failureFrame=\(failureFrameText) reason=\(failureReasonText) force=\(report.peakGrabReactionForceNewtons ?? .nan) crossings=\(report.peakStrictAllCrossings) inversions=\(report.peakInvertedTriangles) minJ=\(report.minimumMaterialJacobian) gap=\(report.minimumBoundaryGapMeters) maxFrameDisplacement=\(report.maximumSingleFrameParticleDisplacementMeters) displacementFrame=\(report.maximumSingleFrameDisplacementFrame) wall=\(report.totalWallSeconds)")
    }

    static func checkStatic(asset: ProbeAsset, original: ReferenceShape, faceOnly: ReferenceShape, commit: String) throws -> FaceOnlyStatic {
        func counts(_ reference: ReferenceShape) -> [String: Int] {
            ["membrane": reference.distanceConstraints.filter { $0.region == .membrane }.count,
             "neck": reference.distanceConstraints.filter { $0.region == .neck }.count,
             "knot": reference.distanceConstraints.filter { $0.region == .knot }.count]
        }
        let originalKnot = original.distanceConstraints.filter { $0.region == .knot }
        let knotSame = faceOnly.distanceConstraints.count == originalKnot.count &&
            zip(faceOnly.distanceConstraints, originalKnot).allSatisfy { a, b in
                a.i == b.i && a.j == b.j && a.restLength == b.restLength &&
                a.extensionalRigidityEA == b.extensionalRigidityEA && a.region == b.region
            }
        let trianglesSame = faceOnly.triangleConstraints.count == original.triangleConstraints.count &&
            zip(original.triangleConstraints, faceOnly.triangleConstraints).allSatisfy { a, b in
                a.i0 == b.i0 && a.i1 == b.i1 && a.i2 == b.i2 &&
                a.inv00 == b.inv00 && a.inv01 == b.inv01 && a.inv10 == b.inv10 && a.inv11 == b.inv11 &&
                a.referenceArea == b.referenceArea
            }
        let mu = original.triangleConstraints[0].shearModulusMu2D
        let uniformMuSame = original.triangleConstraints.allSatisfy { $0.shearModulusMu2D == mu } &&
            faceOnly.triangleConstraints.allSatisfy { $0.shearModulusMu2D == mu }
        let areaSame = faceOnly.triangleAreaConstraints.count == original.triangleAreaConstraints.count &&
            zip(original.triangleAreaConstraints, faceOnly.triangleAreaConstraints).allSatisfy { a, b in
                a.i0 == b.i0 && a.i1 == b.i1 && a.i2 == b.i2 &&
                a.deflatedArea == b.deflatedArea && a.normalArea == b.normalArea && a.maxArea == b.maxArea
            }
        let referenceSame = original.restPositions == faceOnly.restPositions &&
            original.fillCurve.deflatedArea == faceOnly.fillCurve.deflatedArea &&
            original.fillCurve.normalArea == faceOnly.fillCurve.normalArea &&
            original.fillCurve.maxArea == faceOnly.fillCurve.maxArea &&
            original.inflationReferenceGeometry?.deflatedPositions == faceOnly.inflationReferenceGeometry?.deflatedPositions &&
            original.inflationReferenceGeometry?.normalPositions == faceOnly.inflationReferenceGeometry?.normalPositions &&
            original.inflationReferenceGeometry?.maxPositions == faceOnly.inflationReferenceGeometry?.maxPositions &&
            original.inflationReferenceGeometry != nil && faceOnly.inflationReferenceGeometry != nil
        let initialState = asset.makeMaterialState(frame: .normal)
        let massesSame = initialState.inverseMasses == asset.materialMasses.map { 1.0 / $0 }
        let originalCounts = counts(original)
        let faceCounts = counts(faceOnly)
        let audit = FaceOnlyStatic(
            date: "2026-09-23", sourceCommit: commit, asset: asset.shape,
            originalDistanceCounts: originalCounts, faceOnlyDistanceCounts: faceCounts,
            knotConstraintsUnchanged: knotSame,
            uniformTriangleMuUnchanged: uniformMuSame,
            triangleTopologyDmAndAreaUnchanged: trianglesSame,
            inflationReferenceUnchanged: referenceSame,
            triangleAreaConstraintsUnchanged: areaSame,
            materialMassesUnchanged: massesSame,
            contactScaleUnchanged: original.triangleConstraints[0].shearModulusMu2D == faceOnly.triangleConstraints[0].shearModulusMu2D,
            uniformTriangleMu2D: mu,
            materialMassKilograms: asset.materialMasses.reduce(0.0, +)
        )
        guard originalCounts["membrane", default: 0] > 0 && originalCounts["neck", default: 0] > 0 && originalCounts["knot"] == 1,
              faceCounts["membrane"] == 0 && faceCounts["neck"] == 0 && faceCounts["knot"] == 1,
              knotSame && uniformMuSame && trianglesSame && areaSame && referenceSame && massesSame && audit.contactScaleUnchanged else {
            throw ProbeFailure.scene("notes: face-only static check failed")
        }
        return audit
    }

    static func materialDissipation(before: [Vec2], after: [Vec2], reference: ReferenceShape) -> (Double, Double, [Double]) {
        let rawReference = reference.inflationReferenceGeometry!.positions(at: 0.5)
        var potential = 0.0
        var work = 0.0
        var polarAngles: [Double] = []
        polarAngles.reserveCapacity(reference.triangleConstraints.count)
        for triangle in reference.triangleConstraints {
            let metric = triangle.metric(referencePositions: rawReference)
            func columns(_ positions: [Vec2]) -> (Vec2, Vec2) {
                let e1 = positions[triangle.i1] - positions[triangle.i0]
                let e2 = positions[triangle.i2] - positions[triangle.i0]
                return (e1 * metric.inv00 + e2 * metric.inv10, e1 * metric.inv01 + e2 * metric.inv11)
            }
            let (start0, start1) = columns(before)
            let (end0, end1) = columns(after)
            let change0 = end0 - start0
            let change1 = end1 - start1
            let residual0 = Vec2.dot(start0, change0)
            let residual1 = Vec2.dot(start1, change1)
            let residual2 = (Vec2.dot(start0, change1) + Vec2.dot(start1, change0)) / sqrt(2.0)
            let squared = residual0 * residual0 + residual1 * residual1 + residual2 * residual2
            let weighted = triangle.shearModulusMu2D * tau * metric.referenceArea * squared / h
            potential += 0.5 * weighted
            work -= weighted

            let determinant = Vec2.cross(start0, start1)
            precondition(determinant > 0.0)
            let inverse00 = start1.y / determinant
            let inverse01 = -start1.x / determinant
            let inverse10 = -start0.y / determinant
            let inverse11 = start0.x / determinant
            let relative00 = end0.x * inverse00 + end1.x * inverse10
            let relative01 = end0.x * inverse01 + end1.x * inverse11
            let relative10 = end0.y * inverse00 + end1.y * inverse10
            let relative11 = end0.y * inverse01 + end1.y * inverse11
            polarAngles.append(atan2(relative10 - relative01, relative00 + relative11) * 180.0 / .pi)
        }
        precondition(work <= 0.0 && potential >= 0.0)
        return (potential, work, polarAngles)
    }
    static func execute(asset: ProbeAsset, reference: ReferenceShape, commit: String, requestedLastFrame: Int, totalMass: Double, airDragCoefficient: Double) throws -> SeparatedReport {
        let currentX = reference.inflationReferenceGeometry!.positions(at: 0.5)
        let nearCenter = mean(nearHead.map { asset.normal[$0] })
        let grabVertex = farHead.max { ProbeGeometry.distance(asset.normal[$0], nearCenter) < ProbeGeometry.distance(asset.normal[$1], nearCenter) }!
        let supportVertex = nearHead.min { asset.normal[$0].x < asset.normal[$1].x }!
        let supportNeighbor = [((supportVertex - 1) + asset.raw.vertexCount) % asset.raw.vertexCount, (supportVertex + 1) % asset.raw.vertexCount]
            .filter { nearHead.contains($0) }
            .min { ProbeGeometry.distance(asset.normal[supportVertex], asset.normal[$0]) < ProbeGeometry.distance(asset.normal[supportVertex], asset.normal[$1]) }!
        let supports = [supportVertex, supportNeighbor]
        let grabStart = asset.normal[grabVertex]
        let direction = (nearCenter - grabStart) / (nearCenter - grabStart).length
        var state = asset.makeMaterialState(frame: .normal)
        let latexMass = asset.materialMasses.reduce(0.0, +)
        for vertex in state.inverseMasses.indices { state.inverseMasses[vertex] *= latexMass / totalMass }
        for vertex in supports { state.inverseMasses[vertex] = 0.0 }
        precondition(supports == [84, 83])
        var kernel = try Kernel(state: state, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDragCoefficient, materialRelaxationTime: tau))
        let nozzle = Set(asset.raw.nozzle.vertices)
        let keyframes = Set([0, 12, moveFrames, releaseStart, releaseStart + 1, releaseStart + 2, releaseStart + 3, totalFrames].filter { $0 <= requestedLastFrame })
        let stateSnapshotFrames = Set([releaseStart, releaseStart + 1, releaseStart + 2, releaseStart + 3, totalFrames])
        var frames: [SeparatedFrame] = []
        var substepRows: [MaterialDissipationSubstep] = []
        var previousAcceptedPositions = kernel.state.positions
        var frozenFailure: SeparatedFailure?

        for frame in 0...requestedLastFrame {
            let phase: String
            let grab: GrabConstraint?
            if frame <= moveFrames {
                phase = "move"
                grab = GrabConstraint(vertex: grabVertex, target: grabStart + direction * (0.2 * Double(frame) / Double(moveFrames)))
            } else if frame <= releaseStart {
                phase = "hold"
                grab = GrabConstraint(vertex: grabVertex, target: grabStart + direction * 0.2)
            } else {
                phase = "release"
                grab = nil
            }
            kernel.setFill(0.5)
            kernel.setGrab(grab)
            let entryState = kernel.state
            var result: GlobalMaterialStepResult?
            var allOuter: [GlobalMaterialOuterDiagnostic] = []
            var elapsedSeconds = 0.0
            var feasibilityLimitedCount = 0
            var minimumFeasibilityScale = 1.0
            var failedSubstepEntry: ParticleState?
            var failedSubstepIndex: Int?
            if frame > 0 {
                for substep in 0..<substeps {
                    let before = kernel.state
                    let step = try kernel.stepGlobalMaterialExperiment(
                        dt: h,
                        substeps: 1,
                        gravity: .zero,
                        ground: nil,
                        areaCoupling: .sharedCavity,
                        selfContact: .boundaryIntegratedBarrier,
                        shapeEnergy: .compressionResistant
                    )
                    result = step
                    elapsedSeconds += step.elapsedSeconds
                    feasibilityLimitedCount += step.diagnostics.feasibilityLimitedUpdateCount
                    minimumFeasibilityScale = min(minimumFeasibilityScale, step.diagnostics.minimumFeasibilityStepScale)
                    for diagnostic in step.outerDiagnostics {
                        var adjusted = diagnostic
                        adjusted.substepIndex = substep
                        allOuter.append(adjusted)
                    }
                    let (potential, work, angles) = materialDissipation(before: before.positions, after: kernel.state.positions, reference: reference)
                    let airWork = -zip(kernel.airDragCoefficients, kernel.state.velocities).reduce(0.0) {
                        $0 + $1.0 * pow($1.1.length, 3) * h
                    }
                    let moves = zip(before.positions, kernel.state.positions).map { ($0 - $1).length }
                    let crossingsNow = ProbeGeometry.trueCrossings(kernel.state.positions, loops: asset.rings)
                    let inversionsNow = ProbeGeometry.triangleMeasurement(current: kernel.state.positions, reference: asset.materialNormal, triangles: asset.materialTriangles).invertedCount
                    substepRows.append(MaterialDissipationSubstep(
                        frame: frame, substep: substep, materialDissipationPotentialJ: potential,
                        materialDissipationWorkJ: work, airDragWorkJ: airWork,
                        trianglePolarRotationAnglesDegrees: angles,
                        maximumParticleDisplacementMeters: moves.max() ?? 0.0,
                        strictCrossings: crossingsNow.count, invertedTriangles: inversionsNow,
                        stopReason: step.stopReason.rawValue, failure: step.failure?.rawValue
                    ))
                    let allowed = step.failure == nil && (step.stopReason == .completed || step.stopReason == .converged)
                    if !allowed || !crossingsNow.isEmpty || inversionsNow > 0 {
                        failedSubstepEntry = before
                        failedSubstepIndex = substep
                        break
                    }
                }
            }
            let positions = result?.positions ?? kernel.state.positions
            let frameDisplacements = zip(positions, entryState.positions).map { ($0 - $1).length }
            let maximumDisplacement = frameDisplacements.enumerated().max { $0.element < $1.element }!
            let velocities = result?.velocities ?? kernel.state.velocities
            let diagnostics = result?.diagnostics ?? kernel.currentDiagnostics()
            let crossings = ProbeGeometry.trueCrossings(positions, loops: asset.rings)
            let bodyCrossings = crossings.filter { crossing in
                ![crossing.edgeA0, crossing.edgeA1, crossing.edgeB0, crossing.edgeB1].contains { nozzle.contains($0) }
            }
            let triangles = ProbeGeometry.triangleMeasurement(current: positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
            let minJ = reference.triangleConstraints.map {
                $0.evaluate(positions: positions, metric: $0.metric(referencePositions: currentX)).determinantF
            }.min() ?? 0.0
            let boundary = Array(positions.prefix(asset.raw.vertexCount))
            let boundaryVelocities = Array(velocities.prefix(asset.raw.vertexCount))
            let boundarySpeedRMS = sqrt(boundaryVelocities.reduce(0.0) { $0 + $1.lengthSquared } / Double(boundaryVelocities.count))
            let boundarySpeedMax = boundaryVelocities.map(\.length).max() ?? 0.0
            let target = grab?.target
            let followingError = target.map { ProbeGeometry.distance(positions[grabVertex], $0) }
            let outer = allOuter.map {
                SeparatedOuter(substepIndex: $0.substepIndex, outerIteration: $0.outerIteration, phiBefore: $0.energyBefore, phiAfter: $0.energyAfter, acceptedStepScale: $0.acceptedStepScale, relativeLinearResidual: $0.relativeLinearResidual.isFinite ? $0.relativeLinearResidual : nil, relativeLinearResidualWasNonFinite: !$0.relativeLinearResidual.isFinite, cpuSeconds: $0.cpuSeconds)
            }
            frames.append(SeparatedFrame(
                frame: frame,
                timeSeconds: Double(frame) * dt,
                phase: phase,
                stopReason: result?.stopReason.rawValue ?? "initial",
                failure: result?.failure?.rawValue,
                targetMeters: target.map(pair),
                grabPositionMeters: pair(positions[grabVertex]),
                grabFollowingErrorMeters: followingError,
                grabReactionForceNewtons: followingError.map { $0 / (grab?.compliance ?? PrototypeDefaults.grabCompliance) },
                actualNetAreaSquareMeters: diagnostics.actualNetArea,
                areaGoalSquareMeters: diagnostics.areaGoal,
                areaResidualSquareMeters: diagnostics.areaResidual,
                sharedCavityPressureNewtonsPerMeter: diagnostics.constitutivePressure2D,
                boundaryRigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: boundary, reference: asset.normal, masses: asset.masses),
                boundaryResidualSpeedMetersPerSecond: ProbeGeometry.residualSpeedRMS(positions: boundary, velocities: boundaryVelocities, masses: asset.masses),
                boundarySpeedRMSMetersPerSecond: boundarySpeedRMS,
                boundarySpeedMaxMetersPerSecond: boundarySpeedMax,
                grabSpeedMetersPerSecond: velocities[grabVertex].length,
                strictAllCrossings: crossings.map { SeparatedCrossing(edgeA: [$0.edgeA0, $0.edgeA1], edgeB: [$0.edgeB0, $0.edgeB1]) },
                strictBodyCrossings: bodyCrossings.map { SeparatedCrossing(edgeA: [$0.edgeA0, $0.edgeA1], edgeB: [$0.edgeB0, $0.edgeB1]) },
                minimumNonAdjacentBoundaryGapMeters: minimumBoundaryGap(positions: positions, loops: asset.rings),
                invertedTriangles: triangles.invertedCount,
                minimumMaterialJacobian: minJ,
                feasibilityLimitedUpdateCount: feasibilityLimitedCount,
                minimumFeasibilityStepScale: minimumFeasibilityScale,
                elapsedSeconds: elapsedSeconds,
                maximumParticleDisplacementFromFrameEntryMeters: maximumDisplacement.element,
                maximumDisplacementVertex: maximumDisplacement.offset,
                positionsMeters: keyframes.contains(frame) ? positions.map(pair) : nil,
                entryState: stateSnapshotFrames.contains(frame) ? snapshot(entryState) : nil,
                resultState: stateSnapshotFrames.contains(frame) ? snapshot(kernel.state) : nil,
                outerDiagnostics: outer
            ))
            if let result {
                let allowed = result.stopReason == .completed || result.stopReason == .converged
                if result.failure != nil || !allowed || !crossings.isEmpty || triangles.invertedCount > 0 {
                    let lastOuter = allOuter.last
                    let replayEntry = failedSubstepEntry ?? entryState
                    let frozen = SeparatedFrozenState(
                        sourceCommit: commit,
                        asset: "notes",
                        frame: frame,
                        fill: 0.5,
                        dtSeconds: dt,
                        substeps: substeps,
                        areaCoupling: GlobalMaterialAreaCoupling.sharedCavity.rawValue,
                        selfContact: GlobalMaterialSelfContact.boundaryIntegratedBarrier.rawValue,
                        shapeEnergy: GlobalMaterialShapeEnergy.compressionResistant.rawValue,
                        positionsMeters: replayEntry.positions.map(pair),
                        previousPositionsMeters: replayEntry.previousPositions.map(pair),
                        velocitiesMetersPerSecond: replayEntry.velocities.map(pair),
                        inverseMassesPerKilogram: replayEntry.inverseMasses,
                        grabVertex: grabVertex,
                        grabTargetMeters: grab.map { pair($0.target) },
                        grabComplianceMetersPerNewton: grab?.compliance,
                        expectedStopReason: result.stopReason.rawValue,
                        attemptedSubstepIndex: failedSubstepIndex ?? lastOuter?.substepIndex,
                        attemptedOuterIteration: lastOuter?.outerIteration
                    )
                    frozenFailure = SeparatedFailure(
                        previousAcceptedFrame: frame - 1,
                        failureFrame: frame,
                        previousAcceptedPositionsMeters: previousAcceptedPositions.map(pair),
                        failurePositionsMeters: positions.map(pair),
                        frozenEntryState: frozen
                    )
                    break
                }
            }
            previousAcceptedPositions = positions
            if frame == 12 { print("NOTES-MATERIAL-DISSIPATION first-12-frame gate passed") }
        }

        let failureFrame = frames.first { $0.failure != nil || !["initial", "completed", "converged"].contains($0.stopReason) || !$0.strictAllCrossings.isEmpty || $0.invertedTriangles > 0 }
        let complete = failureFrame == nil && frames.last?.frame == requestedLastFrame
        let fullGestureComplete = requestedLastFrame == totalFrames && complete
        let grabbed = frames.filter { $0.frame <= releaseStart }
        let release = frames.filter { $0.frame > releaseStart }
        let early = Array(release.prefix(30))
        let late = Array(release.suffix(30))
        return SeparatedReport(
            date: "2026-09-23",
            sourceCommit: commit,
            purpose: "full initial-state notes gesture with tau=0.04s frozen strain-rate material dissipation, measured normal inertial mass, physical air drag and no legacy uniform damping; otherwise unchanged face-only material, contact, pressure, CCD and iteration budget",
            kernelSourceCommit: "56a5d4c37f6f77fa58ae9efdde4a81e452d9bcc2",
            totalInertialMassKg: totalMass,
            airDragCoefficient: airDragCoefficient,
            dampingRatePerSecond: 0.0,
            materialRelaxationTimeSeconds: tau,
            runKind: requestedLastFrame == totalFrames ? "full-384-frame-gesture" : "prefix-through-frame-\(requestedLastFrame)",
            asset: asset.shape,
            initialState: "normal-fill-0.5",
            areaCoupling: GlobalMaterialAreaCoupling.sharedCavity.rawValue,
            selfContact: GlobalMaterialSelfContact.boundaryIntegratedBarrier.rawValue,
            shapeEnergy: GlobalMaterialShapeEnergy.compressionResistant.rawValue,
            fixedSupportVertices: supports,
            grabVertex: grabVertex,
            dragDirection: pair(direction),
            targetDisplacementMeters: 0.2,
            targetSpeedMetersPerSecond: 1.0,
            budget: ["dtSeconds": dt, "substeps": Double(substeps), "outerIterationsPerSubstep": 8, "moveFrames": Double(moveFrames), "holdFrames": Double(holdFrames), "releaseFrames": Double(releaseFrames)],
            requestedLastFrame: requestedLastFrame,
            executionStatus: complete ? "ran-to-requested-end" : "failed",
            firstFailureFrame: failureFrame?.frame,
            firstFailureReason: failureFrame.map { $0.failure ?? (!$0.strictAllCrossings.isEmpty ? "strictCrossing" : ($0.invertedTriangles > 0 ? "triangleInversion" : $0.stopReason)) },
            peakGrabReactionForceNewtons: grabbed.compactMap(\.grabReactionForceNewtons).max(),
            peakGrabFollowingErrorMeters: grabbed.compactMap(\.grabFollowingErrorMeters).max(),
            peakBoundaryRigidRemovedDeformationMeters: frames.map(\.boundaryRigidRemovedDeformationMeters).max() ?? 0.0,
            maximumSingleFrameParticleDisplacementMeters: frames.map(\.maximumParticleDisplacementFromFrameEntryMeters).max() ?? 0.0,
            maximumSingleFrameDisplacementFrame: frames.max { $0.maximumParticleDisplacementFromFrameEntryMeters < $1.maximumParticleDisplacementFromFrameEntryMeters }?.frame ?? 0,
            maximumSingleFrameDisplacementVertex: frames.max { $0.maximumParticleDisplacementFromFrameEntryMeters < $1.maximumParticleDisplacementFromFrameEntryMeters }?.maximumDisplacementVertex ?? 0,
            releaseEarlyBoundarySpeedMetersPerSecond: fullGestureComplete ? meanScalar(early.map(\.boundaryResidualSpeedMetersPerSecond)) : nil,
            releaseLateBoundarySpeedMetersPerSecond: fullGestureComplete ? meanScalar(late.map(\.boundaryResidualSpeedMetersPerSecond)) : nil,
            releaseEarlyDeformationPeakMeters: fullGestureComplete ? early.map(\.boundaryRigidRemovedDeformationMeters).max() : nil,
            releaseLateDeformationPeakMeters: fullGestureComplete ? late.map(\.boundaryRigidRemovedDeformationMeters).max() : nil,
            peakStrictAllCrossings: frames.map { $0.strictAllCrossings.count }.max() ?? 0,
            peakStrictBodyCrossings: frames.map { $0.strictBodyCrossings.count }.max() ?? 0,
            minimumBoundaryGapMeters: frames.map(\.minimumNonAdjacentBoundaryGapMeters).min() ?? 0.0,
            peakInvertedTriangles: frames.map(\.invertedTriangles).max() ?? 0,
            minimumMaterialJacobian: frames.map(\.minimumMaterialJacobian).min() ?? 0.0,
            totalWallSeconds: frames.dropFirst().reduce(0.0) { $0 + $1.elapsedSeconds },
            failure: frozenFailure,
            frames: frames,
            substeps: substepRows
        )
    }

    static func stringArgument(_ name: String, in arguments: [String]) -> String? {
        arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    }

    static func pair(_ value: Vec2) -> [Double] { [value.x, value.y] }
    static func snapshot(_ state: ParticleState) -> SeparatedStateSnapshot {
        SeparatedStateSnapshot(
            positionsMeters: state.positions.map(pair),
            previousPositionsMeters: state.previousPositions.map(pair),
            velocitiesMetersPerSecond: state.velocities.map(pair)
        )
    }
    static func mean(_ values: [Vec2]) -> Vec2 { values.reduce(.zero, +) / Double(values.count) }
    static func meanScalar(_ values: [Double]) -> Double? { values.isEmpty ? nil : values.reduce(0.0, +) / Double(values.count) }

    static func minimumBoundaryGap(positions: [Vec2], loops: [AssetLoop]) -> Double {
        let edges = ProbeGeometry.boundaryEdges(loops)
        var minimum = Double.infinity
        for firstIndex in edges.indices {
            for second in edges[(firstIndex + 1)...] {
                let first = edges[firstIndex]
                if first.a == second.a || first.a == second.b || first.b == second.a || first.b == second.b { continue }
                minimum = min(minimum, segmentDistance(positions[first.a], positions[first.b], positions[second.a], positions[second.b]))
            }
        }
        return minimum
    }

    static func segmentDistance(_ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2) -> Double {
        let crossings = [Vec2.cross(b - a, c - a), Vec2.cross(b - a, d - a), Vec2.cross(d - c, a - c), Vec2.cross(d - c, b - c)]
        if crossings[0] * crossings[1] < 0.0 && crossings[2] * crossings[3] < 0.0 { return 0.0 }
        return min(pointSegmentDistance(a, c, d), pointSegmentDistance(b, c, d), pointSegmentDistance(c, a, b), pointSegmentDistance(d, a, b))
    }

    static func pointSegmentDistance(_ point: Vec2, _ start: Vec2, _ end: Vec2) -> Double {
        let edge = end - start
        let squared = edge.lengthSquared
        guard squared > 0.0 else { return (point - start).length }
        let fraction = max(0.0, min(1.0, Vec2.dot(point - start, edge) / squared))
        return (point - (start + edge * fraction)).length
    }
}
