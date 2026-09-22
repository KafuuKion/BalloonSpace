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
    let strictAllCrossings: [SeparatedCrossing]
    let strictBodyCrossings: [SeparatedCrossing]
    let minimumNonAdjacentBoundaryGapMeters: Double
    let invertedTriangles: Int
    let minimumMaterialJacobian: Double
    let feasibilityLimitedUpdateCount: Int
    let minimumFeasibilityStepScale: Double
    let elapsedSeconds: Double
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
    let grabTargetMeters: [Double]
    let grabComplianceMetersPerNewton: Double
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

struct SeparatedReport: Codable {
    let date: String
    let sourceCommit: String
    let purpose: String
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
}

struct SeparatedReplayReport: Codable {
    let date: String
    let sourceCommit: String
    let replayInputSourceCommit: String
    let replayFrame: Int
    let observedFailureFrame: Int?
    let expectedStopReason: String
    let observedStopReason: String
    let observedFailure: String?
    let reproduced: Bool
    let elapsedSeconds: Double
    let attemptedSubstepIndex: Int?
    let attemptedOuterIteration: Int?
    let positionsMeters: [[Double]]
    let previousPositionsMeters: [[Double]]
    let velocitiesMetersPerSecond: [[Double]]
}

@main
enum NotesContactSeparatedSolveMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let moveFrames = 24
    static let holdFrames = 240
    static let releaseFrames = 120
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
        if let replayPath = stringArgument("--replay-input", in: arguments) {
            try replay(assetsURL: assetsURL, inputURL: URL(fileURLWithPath: replayPath), outputURL: outputURL, commit: commit)
            return
        }
        let requestedLastFrame = min(Int(stringArgument("--last-frame", in: arguments) ?? "12") ?? 12, totalFrames)
        guard requestedLastFrame >= 1 else { throw ProbeFailure.usage }
        let failureOutputURL = stringArgument("--failure-output", in: arguments).map(URL.init(fileURLWithPath:))
        let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("notes.balloonmesh"))
        let report = try execute(asset: asset, commit: commit, requestedLastFrame: requestedLastFrame)
        try ProbeOutput.writeJSON(report, to: outputURL)
        if let frozen = report.failure?.frozenEntryState, let failureOutputURL {
            try ProbeOutput.writeJSON(frozen, to: failureOutputURL)
        }
        let failureFrameText = report.firstFailureFrame.map(String.init) ?? "none"
        let failureReasonText = report.firstFailureReason ?? "none"
        print("NOTES-SEPARATED kind=\(report.runKind) status=\(report.executionStatus) failureFrame=\(failureFrameText) reason=\(failureReasonText) force=\(report.peakGrabReactionForceNewtons ?? .nan) crossings=\(report.peakStrictAllCrossings) inversions=\(report.peakInvertedTriangles) minJ=\(report.minimumMaterialJacobian) gap=\(report.minimumBoundaryGapMeters) wall=\(report.totalWallSeconds)")
    }

    static func execute(asset: ProbeAsset, commit: String, requestedLastFrame: Int) throws -> SeparatedReport {
        let reference = try asset.makeSharedInflationReference()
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
        for vertex in supports { state.inverseMasses[vertex] = 0.0 }
        var kernel = try Kernel(state: state, reference: reference)
        let nozzle = Set(asset.raw.nozzle.vertices)
        let keyframes = Set([0, min(requestedLastFrame, moveFrames), min(requestedLastFrame, releaseStart), min(requestedLastFrame, releaseStart + 30), requestedLastFrame])
        let stateSnapshotFrames = Set([releaseStart, releaseStart + 1, totalFrames])
        var frames: [SeparatedFrame] = []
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
            let target = grab?.target
            let followingError = target.map { ProbeGeometry.distance(positions[grabVertex], $0) }
            let outer = result?.outerDiagnostics.map {
                SeparatedOuter(substepIndex: $0.substepIndex, outerIteration: $0.outerIteration, phiBefore: $0.energyBefore, phiAfter: $0.energyAfter, acceptedStepScale: $0.acceptedStepScale, relativeLinearResidual: $0.relativeLinearResidual.isFinite ? $0.relativeLinearResidual : nil, relativeLinearResidualWasNonFinite: !$0.relativeLinearResidual.isFinite, cpuSeconds: $0.cpuSeconds)
            } ?? []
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
                strictAllCrossings: crossings.map { SeparatedCrossing(edgeA: [$0.edgeA0, $0.edgeA1], edgeB: [$0.edgeB0, $0.edgeB1]) },
                strictBodyCrossings: bodyCrossings.map { SeparatedCrossing(edgeA: [$0.edgeA0, $0.edgeA1], edgeB: [$0.edgeB0, $0.edgeB1]) },
                minimumNonAdjacentBoundaryGapMeters: minimumBoundaryGap(positions: positions, loops: asset.rings),
                invertedTriangles: triangles.invertedCount,
                minimumMaterialJacobian: minJ,
                feasibilityLimitedUpdateCount: diagnostics.feasibilityLimitedUpdateCount,
                minimumFeasibilityStepScale: diagnostics.minimumFeasibilityStepScale,
                elapsedSeconds: result?.elapsedSeconds ?? 0.0,
                positionsMeters: keyframes.contains(frame) ? positions.map(pair) : nil,
                entryState: stateSnapshotFrames.contains(frame) ? snapshot(entryState) : nil,
                resultState: stateSnapshotFrames.contains(frame) ? snapshot(kernel.state) : nil,
                outerDiagnostics: outer
            ))
            if let result {
                let allowed = result.stopReason == .completed || result.stopReason == .converged
                if result.failure != nil || !allowed || !crossings.isEmpty || triangles.invertedCount > 0 {
                    let lastOuter = result.outerDiagnostics.last
                    let targetValue = grab!.target
                    let frozen = SeparatedFrozenState(
                        sourceCommit: commit,
                        asset: "notes",
                        frame: frame,
                        fill: 0.5,
                        dtSeconds: dt,
                        substeps: substeps,
                        areaCoupling: GlobalMaterialAreaCoupling.sharedCavity.rawValue,
                        selfContact: GlobalMaterialSelfContact.areaWeightedBarrier.rawValue,
                        shapeEnergy: GlobalMaterialShapeEnergy.compressionResistant.rawValue,
                        positionsMeters: entryState.positions.map(pair),
                        previousPositionsMeters: entryState.previousPositions.map(pair),
                        velocitiesMetersPerSecond: entryState.velocities.map(pair),
                        inverseMassesPerKilogram: entryState.inverseMasses,
                        grabVertex: grabVertex,
                        grabTargetMeters: pair(targetValue),
                        grabComplianceMetersPerNewton: grab!.compliance,
                        expectedStopReason: result.stopReason.rawValue,
                        attemptedSubstepIndex: lastOuter?.substepIndex,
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
        }

        let failureFrame = frames.first { $0.failure != nil || !["initial", "completed", "converged"].contains($0.stopReason) || !$0.strictAllCrossings.isEmpty || $0.invertedTriangles > 0 }
        let complete = failureFrame == nil && frames.last?.frame == requestedLastFrame
        let fullGestureComplete = requestedLastFrame == totalFrames && complete
        let grabbed = frames.filter { $0.frame <= releaseStart }
        let release = frames.filter { $0.frame > releaseStart }
        let early = Array(release.prefix(30))
        let late = Array(release.suffix(30))
        return SeparatedReport(
            date: "2026-09-22",
            sourceCommit: commit,
            purpose: "real notes prefix or full gesture gate for the contact separated solve without changing material, energy, or iteration budget",
            runKind: requestedLastFrame == totalFrames ? "full-384-frame-gesture" : "prefix-through-frame-\(requestedLastFrame)",
            asset: asset.shape,
            initialState: "normal-fill-0.5",
            areaCoupling: GlobalMaterialAreaCoupling.sharedCavity.rawValue,
            selfContact: GlobalMaterialSelfContact.areaWeightedBarrier.rawValue,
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
            frames: frames
        )
    }

    static func replay(assetsURL: URL, inputURL: URL, outputURL: URL, commit: String) throws {
        let frozen = try JSONDecoder().decode(SeparatedFrozenState.self, from: Data(contentsOf: inputURL))
        let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(frozen.asset).balloonmesh"))
        let reference = try asset.makeSharedInflationReference()
        var state = asset.makeMaterialState(frame: .normal)
        for vertex in state.inverseMasses.indices where frozen.inverseMassesPerKilogram[vertex] == 0.0 {
            state.inverseMasses[vertex] = 0.0
        }
        var kernel = try Kernel(state: state, reference: reference)
        let grabStart = asset.normal[frozen.grabVertex]
        let nearCenter = mean(nearHead.map { asset.normal[$0] })
        let direction = (nearCenter - grabStart) / (nearCenter - grabStart).length
        var result: GlobalMaterialStepResult?
        var observedFailureFrame: Int?
        for frame in 1...frozen.frame {
            let target = grabStart + direction * (0.2 * Double(frame) / Double(moveFrames))
            kernel.setFill(frozen.fill)
            kernel.setGrab(GrabConstraint(vertex: frozen.grabVertex, target: target, compliance: frozen.grabComplianceMetersPerNewton))
            result = try kernel.stepGlobalMaterialExperiment(dt: frozen.dtSeconds, substeps: frozen.substeps, gravity: .zero, ground: nil, areaCoupling: .sharedCavity, selfContact: .areaWeightedBarrier, shapeEnergy: .compressionResistant)
            if result!.failure != nil || ![.completed, .converged].contains(result!.stopReason) {
                observedFailureFrame = frame
                break
            }
        }
        let finalResult = result!
        let lastOuter = finalResult.outerDiagnostics.last
        let report = SeparatedReplayReport(
            date: "2026-09-22",
            sourceCommit: commit,
            replayInputSourceCommit: frozen.sourceCommit,
            replayFrame: frozen.frame,
            observedFailureFrame: observedFailureFrame,
            expectedStopReason: frozen.expectedStopReason,
            observedStopReason: finalResult.stopReason.rawValue,
            observedFailure: finalResult.failure?.rawValue,
            reproduced: observedFailureFrame == frozen.frame && finalResult.stopReason.rawValue == frozen.expectedStopReason,
            elapsedSeconds: finalResult.elapsedSeconds,
            attemptedSubstepIndex: lastOuter?.substepIndex,
            attemptedOuterIteration: lastOuter?.outerIteration,
            positionsMeters: finalResult.positions.map(pair),
            previousPositionsMeters: kernel.state.previousPositions.map(pair),
            velocitiesMetersPerSecond: finalResult.velocities.map(pair)
        )
        try ProbeOutput.writeJSON(report, to: outputURL)
        print("NOTES-SEPARATED-REPLAY frame=\(report.replayFrame) observedFailureFrame=\(report.observedFailureFrame.map(String.init) ?? "none") expected=\(report.expectedStopReason) observed=\(report.observedStopReason) reproduced=\(report.reproduced) wall=\(report.elapsedSeconds)")
    }

    static func stringArgument(_ name: String, in arguments: [String]) -> String? {
        arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    }

    static func pair(_ value: Vec2) -> [Double] { [value.x, value.y] }
    static func vec(_ value: [Double]) -> Vec2 { Vec2(x: value[0], y: value[1]) }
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
