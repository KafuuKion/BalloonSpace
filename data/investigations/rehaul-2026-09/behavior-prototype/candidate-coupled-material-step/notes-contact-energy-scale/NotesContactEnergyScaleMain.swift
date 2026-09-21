import Foundation

struct NotesForceCrossing: Codable {
    let edgeA: [Int]
    let edgeB: [Int]
}

struct NotesForceOuter: Codable {
    let substepIndex: Int
    let outerIteration: Int
    let phiBefore: Double
    let phiAfter: Double
    let acceptedStepScale: Double
    let relativeLinearResidual: Double?
    let relativeLinearResidualWasNonFinite: Bool
    let cpuSeconds: Double
}

struct NotesForceFrame: Codable {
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
    let strictAllCrossings: [NotesForceCrossing]
    let strictBodyCrossings: [NotesForceCrossing]
    let minimumNonAdjacentBoundaryGapMeters: Double
    let invertedTriangles: Int
    let minimumDeterminantFRelativeToCurrentX: Double
    let feasibilityLimitedUpdateCount: Int
    let minimumFeasibilityStepScale: Double
    let elapsedSeconds: Double
    let keyframePositionsMeters: [[Double]]?
    let outerDiagnostics: [NotesForceOuter]
}

struct NotesForceFailureBracket: Codable {
    let previousFrame: Int
    let failureFrame: Int
    let previousPositionsMeters: [[Double]]
    let failurePositionsMeters: [[Double]]
}

struct NotesForceMode: Codable {
    let selfContact: String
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
    let minimumDeterminantFRelativeToCurrentX: Double
    let totalWallSeconds: Double
    let failureBracket: NotesForceFailureBracket?
    let frames: [NotesForceFrame]
}

struct NotesForceReport: Codable {
    let date: String
    let sourceCommit: String
    let purpose: String
    let asset: String
    let shapeEnergy: String
    let protocolSource: String
    let initialState: String
    let fixedSupportVertices: [Int]
    let fixedSupportPositionsMeters: [[Double]]
    let nearHeadVertices: [Int]
    let farHeadVertices: [Int]
    let nearHeadCenterMeters: [Double]
    let grabVertex: Int
    let grabStartMeters: [Double]
    let dragDirection: [Double]
    let targetDisplacementMeters: Double
    let targetSpeedMetersPerSecond: Double
    let grabComplianceMetersPerNewton: Double
    let budget: [String: Double]
    let environmentBoundary: String
    let modes: [NotesForceMode]
    let neckPressureGateStatus: String
}

@main
enum NotesContactEnergyScaleMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let moveFrames = 24
    static let holdFrames = 240
    static let releaseFrames = 120
    static let releaseStart = moveFrames + holdFrames
    static let totalFrames = moveFrames + holdFrames + releaseFrames
    static let keyframes = Set([0, moveFrames, releaseStart, releaseStart + 30, totalFrames])
    static let nearHead = Array(77...91)
    static let farHead = Array(27...41)

    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            throw ProbeFailure.usage
        }
        let asset = try AssetAdapter.load(URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true).appendingPathComponent("notes.balloonmesh"))
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let commit = arguments.firstIndex(of: "--commit").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "unrecorded"
        let nearCenter = mean(nearHead.map { asset.normal[$0] })
        let grabVertex = farHead.max { ProbeGeometry.distance(asset.normal[$0], nearCenter) < ProbeGeometry.distance(asset.normal[$1], nearCenter) }!
        let supportVertex = nearHead.min { asset.normal[$0].x < asset.normal[$1].x }!
        let supportNeighbor = [((supportVertex - 1) + asset.raw.vertexCount) % asset.raw.vertexCount, (supportVertex + 1) % asset.raw.vertexCount]
            .filter { nearHead.contains($0) }
            .min { ProbeGeometry.distance(asset.normal[supportVertex], asset.normal[$0]) < ProbeGeometry.distance(asset.normal[supportVertex], asset.normal[$1]) }!
        let supports = [supportVertex, supportNeighbor]
        let grabStart = asset.normal[grabVertex]
        let direction = (nearCenter - grabStart) / (nearCenter - grabStart).length
        let modes: [(String, GlobalMaterialSelfContact)] = [("barrier", .barrier), ("areaWeightedBarrier", .areaWeightedBarrier)]
        var modeRecords: [NotesForceMode] = []
        for (modeName, contact) in modes {
            modeRecords.append(try execute(asset: asset, supports: supports, grabVertex: grabVertex, grabStart: grabStart, direction: direction, selfContact: contact))
            print("NOTES-FORCE mode=\(modeName) status=\(modeRecords.last!.executionStatus) force=\(modeRecords.last!.peakGrabReactionForceNewtons ?? .nan) bodyCrossings=\(modeRecords.last!.peakStrictBodyCrossings) inversions=\(modeRecords.last!.peakInvertedTriangles) gap=\(modeRecords.last!.minimumBoundaryGapMeters)")
        }
        try ProbeOutput.writeJSON(NotesForceReport(
            date: "2026-09-21",
            sourceCommit: commit,
            purpose: "same-binary real-notes large-force comparison of original versus material-area-weighted self-contact energy",
            asset: asset.shape,
            shapeEnergy: GlobalMaterialShapeEnergy.compressionResistant.rawValue,
            protocolSource: "notes-drag-intersection left-wall 1.0m/s x 200mm load direction, represented here by two fixed near-head boundary vertices rather than a wall",
            initialState: "normal",
            fixedSupportVertices: supports,
            fixedSupportPositionsMeters: supports.map { [asset.normal[$0].x, asset.normal[$0].y] },
            nearHeadVertices: nearHead,
            farHeadVertices: farHead,
            nearHeadCenterMeters: [nearCenter.x, nearCenter.y],
            grabVertex: grabVertex,
            grabStartMeters: [grabStart.x, grabStart.y],
            dragDirection: [direction.x, direction.y],
            targetDisplacementMeters: 0.2,
            targetSpeedMetersPerSecond: 1.0,
            grabComplianceMetersPerNewton: PrototypeDefaults.grabCompliance,
            budget: ["dtSeconds": dt, "substeps": Double(substeps), "outerIterationsPerSubstep": 8, "moveSeconds": Double(moveFrames) * dt, "holdSeconds": Double(holdFrames) * dt, "releaseSeconds": Double(releaseFrames) * dt],
            environmentBoundary: "fixed local support only; no ground, window, or wall contact is represented",
            modes: modeRecords,
            neckPressureGateStatus: "not-satisfied: fill-dependent reference geometry directly changes the neck reference metric"
        ), to: outputURL)
    }

    static func execute(asset: ProbeAsset, supports: [Int], grabVertex: Int, grabStart: Vec2, direction: Vec2, selfContact: GlobalMaterialSelfContact) throws -> NotesForceMode {
        let reference = try asset.makeSharedInflationReference()
        let currentX = reference.inflationReferenceGeometry!.positions(at: 0.5)
        var state = asset.makeMaterialState(frame: .normal)
        for vertex in supports { state.inverseMasses[vertex] = 0.0 }
        var kernel = try Kernel(state: state, reference: reference)
        let nozzle = Set(asset.raw.nozzle.vertices)
        var frames: [NotesForceFrame] = []
        var previousPositions = kernel.state.positions
        var failureBracket: NotesForceFailureBracket?

        for frame in 0...totalFrames {
            let phase: String
            let grab: GrabConstraint?
            if frame <= moveFrames {
                phase = "move"
                let target = grabStart + direction * (0.2 * Double(frame) / Double(moveFrames))
                grab = GrabConstraint(vertex: grabVertex, target: target)
            } else if frame <= releaseStart {
                phase = "hold"
                grab = GrabConstraint(vertex: grabVertex, target: grabStart + direction * 0.2)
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
                areaCoupling: .sharedCavity,
                selfContact: selfContact,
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
            let minF = reference.triangleConstraints.map {
                $0.evaluate(positions: positions, metric: $0.metric(referencePositions: currentX)).determinantF
            }.min() ?? .nan
            let boundary = Array(positions.prefix(asset.raw.vertexCount))
            let boundaryVelocities = Array(velocities.prefix(asset.raw.vertexCount))
            let target = grab?.target
            let followingError = target.map { ProbeGeometry.distance(positions[grabVertex], $0) }
            let frameRecord = NotesForceFrame(
                frame: frame,
                timeSeconds: Double(frame) * dt,
                phase: phase,
                stopReason: result?.stopReason.rawValue ?? "initial",
                failure: result?.failure?.rawValue,
                targetMeters: target.map { [$0.x, $0.y] },
                grabPositionMeters: [positions[grabVertex].x, positions[grabVertex].y],
                grabFollowingErrorMeters: followingError,
                grabReactionForceNewtons: followingError.map { $0 / (grab?.compliance ?? PrototypeDefaults.grabCompliance) },
                actualNetAreaSquareMeters: diagnostics.actualNetArea,
                areaGoalSquareMeters: diagnostics.areaGoal,
                areaResidualSquareMeters: diagnostics.areaResidual,
                sharedCavityPressureNewtonsPerMeter: diagnostics.constitutivePressure2D,
                boundaryRigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: boundary, reference: asset.normal, masses: asset.masses),
                boundaryResidualSpeedMetersPerSecond: ProbeGeometry.residualSpeedRMS(positions: boundary, velocities: boundaryVelocities, masses: asset.masses),
                strictAllCrossings: crossings.map { NotesForceCrossing(edgeA: [$0.edgeA0, $0.edgeA1], edgeB: [$0.edgeB0, $0.edgeB1]) },
                strictBodyCrossings: bodyCrossings.map { NotesForceCrossing(edgeA: [$0.edgeA0, $0.edgeA1], edgeB: [$0.edgeB0, $0.edgeB1]) },
                minimumNonAdjacentBoundaryGapMeters: minimumBoundaryGap(positions: positions, loops: asset.rings),
                invertedTriangles: triangles.invertedCount,
                minimumDeterminantFRelativeToCurrentX: minF,
                feasibilityLimitedUpdateCount: diagnostics.feasibilityLimitedUpdateCount,
                minimumFeasibilityStepScale: diagnostics.minimumFeasibilityStepScale,
                elapsedSeconds: result?.elapsedSeconds ?? 0.0,
                keyframePositionsMeters: keyframes.contains(frame) ? positions.map { [$0.x, $0.y] } : nil,
                outerDiagnostics: result?.outerDiagnostics.map {
                    NotesForceOuter(substepIndex: $0.substepIndex, outerIteration: $0.outerIteration, phiBefore: $0.energyBefore, phiAfter: $0.energyAfter, acceptedStepScale: $0.acceptedStepScale, relativeLinearResidual: $0.relativeLinearResidual.isFinite ? $0.relativeLinearResidual : nil, relativeLinearResidualWasNonFinite: !$0.relativeLinearResidual.isFinite, cpuSeconds: $0.cpuSeconds)
                } ?? []
            )
            frames.append(frameRecord)
            if let result {
                let allowed = result.stopReason == .completed || result.stopReason == .converged
                if result.failure != nil || !allowed || !crossings.isEmpty || triangles.invertedCount > 0 {
                    failureBracket = NotesForceFailureBracket(previousFrame: frame - 1, failureFrame: frame, previousPositionsMeters: previousPositions.map { [$0.x, $0.y] }, failurePositionsMeters: positions.map { [$0.x, $0.y] })
                    break
                }
            }
            previousPositions = positions
        }

        let failure = frames.first { $0.failure != nil || !["initial", "completed", "converged"].contains($0.stopReason) || !$0.strictAllCrossings.isEmpty || $0.invertedTriangles > 0 }
        let complete = failure == nil && frames.last?.frame == totalFrames
        let grabbed = frames.filter { $0.frame <= releaseStart }
        let release = frames.filter { $0.frame > releaseStart }
        let early = Array(release.prefix(30))
        let late = Array(release.suffix(30))
        return NotesForceMode(
            selfContact: selfContact.rawValue,
            executionStatus: complete ? "ran-to-end" : "failed",
            firstFailureFrame: failure?.frame,
            firstFailureReason: failure.map { $0.failure ?? (!$0.strictAllCrossings.isEmpty ? "strictCrossing" : ($0.invertedTriangles > 0 ? "triangleInversion" : $0.stopReason)) },
            peakGrabReactionForceNewtons: grabbed.compactMap(\.grabReactionForceNewtons).max(),
            peakGrabFollowingErrorMeters: grabbed.compactMap(\.grabFollowingErrorMeters).max(),
            peakBoundaryRigidRemovedDeformationMeters: frames.map(\.boundaryRigidRemovedDeformationMeters).max() ?? 0.0,
            releaseEarlyBoundarySpeedMetersPerSecond: complete ? meanScalar(early.map(\.boundaryResidualSpeedMetersPerSecond)) : nil,
            releaseLateBoundarySpeedMetersPerSecond: complete ? meanScalar(late.map(\.boundaryResidualSpeedMetersPerSecond)) : nil,
            releaseEarlyDeformationPeakMeters: complete ? early.map(\.boundaryRigidRemovedDeformationMeters).max() : nil,
            releaseLateDeformationPeakMeters: complete ? late.map(\.boundaryRigidRemovedDeformationMeters).max() : nil,
            peakStrictAllCrossings: frames.map { $0.strictAllCrossings.count }.max() ?? 0,
            peakStrictBodyCrossings: frames.map { $0.strictBodyCrossings.count }.max() ?? 0,
            minimumBoundaryGapMeters: frames.map(\.minimumNonAdjacentBoundaryGapMeters).min() ?? .nan,
            peakInvertedTriangles: frames.map(\.invertedTriangles).max() ?? 0,
            minimumDeterminantFRelativeToCurrentX: frames.map(\.minimumDeterminantFRelativeToCurrentX).min() ?? .nan,
            totalWallSeconds: frames.dropFirst().reduce(0.0) { $0 + $1.elapsedSeconds },
            failureBracket: failureBracket,
            frames: frames
        )
    }

    static func mean(_ values: [Vec2]) -> Vec2 {
        values.reduce(.zero, +) / Double(values.count)
    }

    static func meanScalar(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0.0, +) / Double(values.count)
    }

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
