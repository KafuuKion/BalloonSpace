import Foundation

struct CompressionRadialOuter: Codable {
    let substepIndex: Int
    let outerIteration: Int
    let phiBefore: Double
    let phiAfter: Double
    let acceptedStepScale: Double
    let relativeLinearResidual: Double
    let cpuSeconds: Double
}

struct CompressionRadialFrame: Codable {
    let frame: Int
    let phase: String
    let stopReason: String
    let failure: String?
    let grabFollowingErrorMeters: Double?
    let grabReactionForceNewtons: Double?
    let actualNetAreaSquareMeters: Double
    let areaGoalSquareMeters: Double
    let areaResidualSquareMeters: Double
    let sharedCavityPressureNewtonsPerMeter: Double
    let boundaryRigidRemovedDeformationMeters: Double
    let boundaryResidualSpeedMetersPerSecond: Double
    let strictCrossings: Int
    let minimumNonAdjacentBoundaryGapMeters: Double
    let invertedTriangles: Int
    let minimumDeterminantFRelativeToCurrentX: Double
    let neckRootWidthMeters: Double?
    let neckAxialLengthMeters: Double?
    let feasibilityLimitedUpdateCount: Int
    let minimumFeasibilityStepScale: Double
    let elapsedSeconds: Double
    let keyframePositionsMeters: [[Double]]?
    let outerDiagnostics: [CompressionRadialOuter]
}

struct CompressionRadialFailureBracket: Codable {
    let previousFrame: Int
    let failureFrame: Int
    let previousPositionsMeters: [[Double]]
    let entryPositionsMeters: [[Double]]
    let entryPreviousPositionsMeters: [[Double]]
    let entryVelocitiesMetersPerSecond: [[Double]]
    let entryInverseMassesPerKilogram: [Double]
    let failurePositionsMeters: [[Double]]
    let attemptedSubstepIndex: Int?
    let attemptedOuterIteration: Int?
}

struct CompressionRadialMode: Codable {
    let shapeEnergy: String
    let executionStatus: String
    let firstFailureFrame: Int?
    let firstFailureReason: String?
    let anchorVertices: [Int]
    let grabVertex: Int
    let radialDirection: [Double]
    let finalTargetMeters: [Double]
    let peakGrabFollowingErrorMeters: Double?
    let peakGrabReactionForceNewtons: Double?
    let peakBoundaryRigidRemovedDeformationMeters: Double
    let releaseEarlyBoundarySpeedMetersPerSecond: Double?
    let releaseLateBoundarySpeedMetersPerSecond: Double?
    let releaseEarlyDeformationPeakMeters: Double?
    let releaseLateDeformationPeakMeters: Double?
    let peakStrictCrossings: Int
    let peakInvertedTriangles: Int
    let minimumDeterminantFRelativeToCurrentX: Double
    let minimumBoundaryGapMeters: Double
    let medianSubstepCostSeconds: Double?
    let p99SubstepCostSeconds: Double?
    let totalWallSeconds: Double
    let failureBracket: CompressionRadialFailureBracket?
    let frames: [CompressionRadialFrame]
}

struct CompressionRoundRadialReport: Codable {
    let date: String
    let sourceCommit: String
    let purpose: String
    let shape: String
    let areaCoupling: String
    let selfContact: String
    let budget: [String: Double]
    let modes: [CompressionRadialMode]
    let interpretation: String
}

@main
enum BoundaryContactRoundRadialMain {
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
        let shape = arguments.firstIndex(of: "--shape").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "round"
        guard ["round", "treble"].contains(shape) else { throw ProbeFailure.usage }
        let asset = try AssetAdapter.load(URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true).appendingPathComponent("\(shape).balloonmesh"))
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let commit = arguments.firstIndex(of: "--commit").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "unrecorded"
        let modes: [GlobalMaterialShapeEnergy] = arguments.contains("--compression-only") ? [.compressionResistant] : [.scaleInvariantShear, .compressionResistant]
        let records = try modes.map { try execute(asset: asset, shapeEnergy: $0) }
        try ProbeOutput.writeJSON(CompressionRoundRadialReport(
            date: "2026-09-23",
            sourceCommit: commit,
            purpose: "existing \(shape) radial 165-frame regression with boundary integrated contact and compression-resistant shape energy",
            shape: asset.shape,
            areaCoupling: GlobalMaterialAreaCoupling.sharedCavity.rawValue,
            selfContact: GlobalMaterialSelfContact.boundaryIntegratedBarrier.rawValue,
            budget: ["dtSeconds": dt, "substeps": Double(substeps), "outerIterationsPerSubstep": 8, "moveMeters": 0.02, "moveSeconds": Double(moveFrames) * dt, "holdSeconds": Double(holdFrames) * dt, "releaseSeconds": Double(releaseFrames) * dt],
            modes: records,
            interpretation: "completion preserves the existing radial prototype behavior under the new contact mode and is not product acceptance"
        ), to: outputURL)
        for record in records {
            print("COMPRESSION-RADIAL energy=\(record.shapeEnergy) status=\(record.executionStatus) failure=\(record.firstFailureReason ?? "none") minJ=\(record.minimumDeterminantFRelativeToCurrentX) force=\(record.peakGrabReactionForceNewtons ?? .nan) error=\(record.peakGrabFollowingErrorMeters ?? .nan) deformation=\(record.peakBoundaryRigidRemovedDeformationMeters) speedEarly=\(record.releaseEarlyBoundarySpeedMetersPerSecond ?? .nan) speedLate=\(record.releaseLateBoundarySpeedMetersPerSecond ?? .nan) crossings=\(record.peakStrictCrossings) inverted=\(record.peakInvertedTriangles) wall=\(record.totalWallSeconds)")
        }
    }

    static func execute(asset: ProbeAsset, shapeEnergy: GlobalMaterialShapeEnergy) throws -> CompressionRadialMode {
        let reference = try asset.makeSharedInflationReference()
        let currentX = reference.inflationReferenceGeometry!.positions(at: 0.5)
        let grabVertex = asset.apexOppositeNozzle()
        let anchors = twoPointAnchor(asset: asset, grabVertex: grabVertex)
        let centroid = anchors.reduce(Vec2.zero) { $0 + asset.normal[$1] } / Double(anchors.count)
        let grabStart = asset.normal[grabVertex]
        let direction = (grabStart - centroid) / (grabStart - centroid).length
        let finalTarget = grabStart + direction * 0.02
        var state = asset.makeMaterialState(frame: .normal)
        for anchor in anchors { state.inverseMasses[anchor] = 0.0 }
        var kernel = try Kernel(state: state, reference: reference)
        var frames: [CompressionRadialFrame] = []
        var previousPositions = kernel.state.positions
        var failureBracket: CompressionRadialFailureBracket?

        for frame in 0...totalFrames {
            let phase: String
            let grab: GrabConstraint?
            if frame <= moveFrames {
                phase = "move"
                grab = GrabConstraint(vertex: grabVertex, target: grabStart + direction * (0.02 * Double(frame) / Double(moveFrames)))
            } else if frame <= releaseStart {
                phase = "hold"
                grab = GrabConstraint(vertex: grabVertex, target: finalTarget)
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
                selfContact: .boundaryIntegratedBarrier,
                shapeEnergy: shapeEnergy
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
            }.min() ?? .nan
            let error = grab.map { ProbeGeometry.distance(positions[grabVertex], $0.target) }
            frames.append(CompressionRadialFrame(
                frame: frame,
                phase: phase,
                stopReason: result?.stopReason.rawValue ?? "initial",
                failure: result?.failure?.rawValue,
                grabFollowingErrorMeters: error,
                grabReactionForceNewtons: error.map { $0 / (grab?.compliance ?? PrototypeDefaults.grabCompliance) },
                actualNetAreaSquareMeters: diagnostics.actualNetArea,
                areaGoalSquareMeters: diagnostics.areaGoal,
                areaResidualSquareMeters: diagnostics.areaResidual,
                sharedCavityPressureNewtonsPerMeter: diagnostics.constitutivePressure2D,
                boundaryRigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: boundary, reference: asset.normal, masses: asset.masses),
                boundaryResidualSpeedMetersPerSecond: ProbeGeometry.residualSpeedRMS(positions: boundary, velocities: boundaryVelocities, masses: asset.masses),
                strictCrossings: crossings,
                minimumNonAdjacentBoundaryGapMeters: minimumBoundaryGap(positions: positions, loops: asset.rings),
                invertedTriangles: triangles.invertedCount,
                minimumDeterminantFRelativeToCurrentX: minJ,
                neckRootWidthMeters: diagnostics.neck?.rootWidth,
                neckAxialLengthMeters: diagnostics.neck?.axialLength,
                feasibilityLimitedUpdateCount: diagnostics.feasibilityLimitedUpdateCount,
                minimumFeasibilityStepScale: diagnostics.minimumFeasibilityStepScale,
                elapsedSeconds: result?.elapsedSeconds ?? 0.0,
                keyframePositionsMeters: keyframes.contains(frame) ? positions.map { [$0.x, $0.y] } : nil,
                outerDiagnostics: result?.outerDiagnostics.map {
                    CompressionRadialOuter(substepIndex: $0.substepIndex, outerIteration: $0.outerIteration, phiBefore: $0.energyBefore, phiAfter: $0.energyAfter, acceptedStepScale: $0.acceptedStepScale, relativeLinearResidual: $0.relativeLinearResidual, cpuSeconds: $0.cpuSeconds)
                } ?? []
            ))
            if let result {
                let allowed = result.stopReason == .completed || result.stopReason == .converged
                if result.failure != nil || !allowed || crossings > 0 || triangles.invertedCount > 0 {
                    let lastOuter = result.outerDiagnostics.last
                    failureBracket = CompressionRadialFailureBracket(previousFrame: frame - 1, failureFrame: frame, previousPositionsMeters: previousPositions.map { [$0.x, $0.y] }, entryPositionsMeters: entryState.positions.map { [$0.x, $0.y] }, entryPreviousPositionsMeters: entryState.previousPositions.map { [$0.x, $0.y] }, entryVelocitiesMetersPerSecond: entryState.velocities.map { [$0.x, $0.y] }, entryInverseMassesPerKilogram: entryState.inverseMasses, failurePositionsMeters: positions.map { [$0.x, $0.y] }, attemptedSubstepIndex: lastOuter?.substepIndex, attemptedOuterIteration: lastOuter?.outerIteration)
                    break
                }
            }
            previousPositions = positions
        }

        let failure = frames.first { $0.failure != nil || !["initial", "completed", "converged"].contains($0.stopReason) || $0.strictCrossings > 0 || $0.invertedTriangles > 0 }
        let complete = failure == nil && frames.last?.frame == totalFrames
        let grabbed = frames.filter { $0.frame <= releaseStart }
        let release = frames.filter { $0.frame > releaseStart }
        let early = Array(release.prefix(30))
        let late = Array(release.suffix(30))
        let costs = frames.dropFirst().compactMap { $0.elapsedSeconds / Double(max($0.outerDiagnostics.map(\.substepIndex).max().map { $0 + 1 } ?? 0, 1)) }
        return CompressionRadialMode(
            shapeEnergy: shapeEnergy.rawValue,
            executionStatus: complete ? "ran-to-end" : "failed",
            firstFailureFrame: failure?.frame,
            firstFailureReason: failure.map { $0.failure ?? ($0.strictCrossings > 0 ? "strictCrossing" : ($0.invertedTriangles > 0 ? "triangleInversion" : $0.stopReason)) },
            anchorVertices: anchors,
            grabVertex: grabVertex,
            radialDirection: [direction.x, direction.y],
            finalTargetMeters: [finalTarget.x, finalTarget.y],
            peakGrabFollowingErrorMeters: grabbed.compactMap(\.grabFollowingErrorMeters).max(),
            peakGrabReactionForceNewtons: grabbed.compactMap(\.grabReactionForceNewtons).max(),
            peakBoundaryRigidRemovedDeformationMeters: frames.map(\.boundaryRigidRemovedDeformationMeters).max() ?? 0.0,
            releaseEarlyBoundarySpeedMetersPerSecond: complete ? mean(early.map(\.boundaryResidualSpeedMetersPerSecond)) : nil,
            releaseLateBoundarySpeedMetersPerSecond: complete ? mean(late.map(\.boundaryResidualSpeedMetersPerSecond)) : nil,
            releaseEarlyDeformationPeakMeters: complete ? early.map(\.boundaryRigidRemovedDeformationMeters).max() : nil,
            releaseLateDeformationPeakMeters: complete ? late.map(\.boundaryRigidRemovedDeformationMeters).max() : nil,
            peakStrictCrossings: frames.map(\.strictCrossings).max() ?? 0,
            peakInvertedTriangles: frames.map(\.invertedTriangles).max() ?? 0,
            minimumDeterminantFRelativeToCurrentX: frames.map(\.minimumDeterminantFRelativeToCurrentX).min() ?? .nan,
            minimumBoundaryGapMeters: frames.map(\.minimumNonAdjacentBoundaryGapMeters).min() ?? .nan,
            medianSubstepCostSeconds: ProbeOutput.percentile(costs, fraction: 0.5),
            p99SubstepCostSeconds: ProbeOutput.percentile(costs, fraction: 0.99),
            totalWallSeconds: frames.dropFirst().reduce(0.0) { $0 + $1.elapsedSeconds },
            failureBracket: failureBracket,
            frames: frames
        )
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
        let crosses = [Vec2.cross(b - a, c - a), Vec2.cross(b - a, d - a), Vec2.cross(d - c, a - c), Vec2.cross(d - c, b - c)]
        if crosses[0] * crosses[1] < 0.0 && crosses[2] * crosses[3] < 0.0 { return 0.0 }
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
