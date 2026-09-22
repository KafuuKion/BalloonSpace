import Foundation

struct RecoveryComponent: Codable {
    let name: String
    let energyJoules: Double
    let gradientL2Newtons: Double
    let gradientMaximumAbsoluteNewtons: Double
    let freeDOFForceSumNewtons: [Double]
}

struct RecoveryOuter: Codable {
    let substepIndex: Int
    let outerIteration: Int
    let phiBeforeJoules: Double
    let phiAfterJoules: Double
    let actualDecreaseJoules: Double
    let acceptedScale: Double
    let relativeLinearResidual: Double
    let energyComponents: [RecoveryComponent]
    let componentEnergySumErrorJoules: Double
    let entryVelocityMaximumMetersPerSecond: Double
    let inertialTargetMaximumDisplacementMeters: Double
    let unscaledNewtonMaximumDisplacementMeters: Double
    let gradientDotDirectionJoules: Double
    let predictedFirstOrderDecreaseJoules: Double
    let materialScale: Double
    let ccdFractionAfterMaterialScale: Double?
    let ccdFirstEdgeVertices: [Int]?
    let ccdSecondEdgeVertices: [Int]?
    let ccdFirstEdgeStartMeters: [[Double]]?
    let ccdSecondEdgeStartMeters: [[Double]]?
    let ccdFirstEdgeSweptDisplacementsMeters: [[Double]]?
    let ccdSecondEdgeSweptDisplacementsMeters: [[Double]]?
    let ccdStartGapMeters: Double?
    let ccdGapAtReportedFractionMeters: Double?
    let feasibilityScaleBeforeLineSearch: Double
    let lineSearchHalvings: Int
    let smallStepCandidate: Bool
    let smallStepTerminationTriggered: Bool
}

struct RecoveryFrame: Codable {
    let frame: Int
    let phase: String
    let entryPositionsMeters: [[Double]]
    let entryPreviousPositionsMeters: [[Double]]
    let entryVelocitiesMetersPerSecond: [[Double]]
    let stopReason: String
    let failure: String?
    let outputPositionsMeters: [[Double]]
    let outputVelocitiesMetersPerSecond: [[Double]]
    let boundaryRigidRemovedDeformationMeters: Double
    let boundaryResidualSpeedMetersPerSecond: Double
    let minimumNonAdjacentBoundaryGapMeters: Double
    let strictCrossingCount: Int
    let invertedTriangleCount: Int
    let outerDiagnostics: [RecoveryOuter]
}

struct RecoveryReport: Codable {
    let date: String
    let taskID: String
    let kernelSourceCommit: String
    let probeSourceCommit: String
    let runCommand: String
    let asset: String
    let protocolDescription: String
    let requestedLastFrame: Int
    let executionStatus: String
    let firstFailureFrame: Int?
    let firstFailureReason: String?
    let totalWallSeconds: Double
    let selectedFrames: [RecoveryFrame]
}

@main
enum ContactSeparatedRecoveryDiagnosticMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let moveFrames = 24
    static let holdFrames = 240
    static let releaseFrames = 120
    static let releaseStart = moveFrames + holdFrames
    static let totalFrames = moveFrames + holdFrames + releaseFrames
    static let selectedFrames = Set([releaseStart + 1, totalFrames])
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
        let kernelCommit = stringArgument("--kernel-commit", in: arguments) ?? "unrecorded"
        let probeCommit = stringArgument("--probe-commit", in: arguments) ?? "unrecorded"
        let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("notes.balloonmesh"))
        let started = Date().timeIntervalSinceReferenceDate
        let report = try execute(asset: asset, kernelCommit: kernelCommit, probeCommit: probeCommit, started: started)
        try ProbeOutput.writeJSON(report, to: outputURL)
        print("CONTACT-RECOVERY-DIAG status=\(report.executionStatus) firstFailure=\(report.firstFailureFrame.map(String.init) ?? "none") selected=\(report.selectedFrames.map(\.frame)) wall=\(report.totalWallSeconds)")
    }

    static func execute(asset: ProbeAsset, kernelCommit: String, probeCommit: String, started: Double) throws -> RecoveryReport {
        let reference = try asset.makeSharedInflationReference()
        let nearCenter = mean(nearHead.map { asset.normal[$0] })
        let grabVertex = farHead.max { ProbeGeometry.distance(asset.normal[$0], nearCenter) < ProbeGeometry.distance(asset.normal[$1], nearCenter) }!
        let supportVertex = nearHead.min { asset.normal[$0].x < asset.normal[$1].x }!
        let supportNeighbor = [((supportVertex - 1) + asset.raw.vertexCount) % asset.raw.vertexCount, (supportVertex + 1) % asset.raw.vertexCount]
            .filter { nearHead.contains($0) }
            .min { ProbeGeometry.distance(asset.normal[supportVertex], asset.normal[$0]) < ProbeGeometry.distance(asset.normal[supportVertex], asset.normal[$1]) }!
        let grabStart = asset.normal[grabVertex]
        let direction = (nearCenter - grabStart) / (nearCenter - grabStart).length
        var state = asset.makeMaterialState(frame: .normal)
        for vertex in [supportVertex, supportNeighbor] { state.inverseMasses[vertex] = 0.0 }
        var kernel = try Kernel(state: state, reference: reference)
        var selected: [RecoveryFrame] = []
        var firstFailureFrame: Int?
        var firstFailureReason: String?

        for frame in 1...totalFrames {
            let grab: GrabConstraint?
            if frame <= moveFrames {
                grab = GrabConstraint(vertex: grabVertex, target: grabStart + direction * (0.2 * Double(frame) / Double(moveFrames)))
            } else if frame <= releaseStart {
                grab = GrabConstraint(vertex: grabVertex, target: grabStart + direction * 0.2)
            } else {
                grab = nil
            }
            kernel.setFill(0.5)
            kernel.setGrab(grab)
            kernel.detailedGlobalMaterialDiagnosticsEnabled = selectedFrames.contains(frame)
            let entry = kernel.state
            let result = try kernel.stepGlobalMaterialExperiment(
                dt: dt,
                substeps: substeps,
                gravity: .zero,
                ground: nil,
                areaCoupling: .sharedCavity,
                selfContact: .areaWeightedBarrier,
                shapeEnergy: .compressionResistant
            )
            let crossings = ProbeGeometry.trueCrossings(result.positions, loops: asset.rings)
            let triangles = ProbeGeometry.triangleMeasurement(current: result.positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
            let allowed = result.failure == nil && [.completed, .converged].contains(result.stopReason) && crossings.isEmpty && triangles.invertedCount == 0
            if selectedFrames.contains(frame) {
                let boundary = Array(result.positions.prefix(asset.raw.vertexCount))
                let boundaryVelocities = Array(result.velocities.prefix(asset.raw.vertexCount))
                selected.append(RecoveryFrame(
                    frame: frame,
                    phase: "release",
                    entryPositionsMeters: entry.positions.map(pair),
                    entryPreviousPositionsMeters: entry.previousPositions.map(pair),
                    entryVelocitiesMetersPerSecond: entry.velocities.map(pair),
                    stopReason: result.stopReason.rawValue,
                    failure: result.failure?.rawValue,
                    outputPositionsMeters: result.positions.map(pair),
                    outputVelocitiesMetersPerSecond: result.velocities.map(pair),
                    boundaryRigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: boundary, reference: asset.normal, masses: asset.masses),
                    boundaryResidualSpeedMetersPerSecond: ProbeGeometry.residualSpeedRMS(positions: boundary, velocities: boundaryVelocities, masses: asset.masses),
                    minimumNonAdjacentBoundaryGapMeters: minimumBoundaryGap(positions: result.positions, loops: asset.rings),
                    strictCrossingCount: crossings.count,
                    invertedTriangleCount: triangles.invertedCount,
                    outerDiagnostics: result.outerDiagnostics.map(makeOuter)
                ))
            }
            if !allowed {
                firstFailureFrame = frame
                firstFailureReason = result.failure?.rawValue ?? (!crossings.isEmpty ? "strictCrossing" : (triangles.invertedCount > 0 ? "triangleInversion" : result.stopReason.rawValue))
                break
            }
        }
        let complete = firstFailureFrame == nil && selected.count == selectedFrames.count
        return RecoveryReport(
            date: "2026-09-22",
            taskID: "contact-separated-recovery-diagnosis-2026-09-22",
            kernelSourceCommit: kernelCommit,
            probeSourceCommit: probeCommit,
            runCommand: "bash data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-recovery-diagnosis/run.sh",
            asset: asset.shape,
            protocolDescription: "normal fill0.5; fixed vertices 84 and 83; move 200mm in 24 frames, hold 240 frames, release 120 frames; dt=1/120s; 2 substeps; 8 outer per substep; sharedCavity; areaWeightedBarrier; compressionResistant; zero gravity; no ground",
            requestedLastFrame: totalFrames,
            executionStatus: complete ? "ran-to-requested-end" : "failed",
            firstFailureFrame: firstFailureFrame,
            firstFailureReason: firstFailureReason,
            totalWallSeconds: Date().timeIntervalSinceReferenceDate - started,
            selectedFrames: selected
        )
    }

    static func makeOuter(_ outer: GlobalMaterialOuterDiagnostic) -> RecoveryOuter {
        let detail = outer.detailed!
        let components = detail.energyComponents.map {
            RecoveryComponent(name: $0.name, energyJoules: $0.energy, gradientL2Newtons: $0.gradientL2, gradientMaximumAbsoluteNewtons: $0.gradientMaximumAbsolute, freeDOFForceSumNewtons: pair($0.forceSum))
        }
        let nonTotalEnergy = components.filter { $0.name != "total" }.reduce(0.0) { $0 + $1.energyJoules }
        let totalEnergy = components.first { $0.name == "total" }!.energyJoules
        var startGap: Double?
        var contactGap: Double?
        if let firstStart = detail.ccdFirstEdgeStart,
           let secondStart = detail.ccdSecondEdgeStart,
           let firstSweep = detail.ccdFirstEdgeSweptDisplacements,
           let secondSweep = detail.ccdSecondEdgeSweptDisplacements,
           let fraction = detail.ccdFraction {
            startGap = segmentDistance(firstStart[0], firstStart[1], secondStart[0], secondStart[1])
            contactGap = segmentDistance(
                firstStart[0] + firstSweep[0] * fraction,
                firstStart[1] + firstSweep[1] * fraction,
                secondStart[0] + secondSweep[0] * fraction,
                secondStart[1] + secondSweep[1] * fraction
            )
        }
        return RecoveryOuter(
            substepIndex: outer.substepIndex,
            outerIteration: outer.outerIteration,
            phiBeforeJoules: outer.energyBefore,
            phiAfterJoules: outer.energyAfter,
            actualDecreaseJoules: outer.energyBefore - outer.energyAfter,
            acceptedScale: outer.acceptedStepScale,
            relativeLinearResidual: outer.relativeLinearResidual,
            energyComponents: components,
            componentEnergySumErrorJoules: nonTotalEnergy - totalEnergy,
            entryVelocityMaximumMetersPerSecond: detail.entryVelocityMaximum,
            inertialTargetMaximumDisplacementMeters: detail.inertialTargetMaximumDisplacement,
            unscaledNewtonMaximumDisplacementMeters: detail.unscaledNewtonMaximumDisplacement,
            gradientDotDirectionJoules: detail.gradientDotDirection,
            predictedFirstOrderDecreaseJoules: detail.predictedFirstOrderDecrease,
            materialScale: detail.materialScale,
            ccdFractionAfterMaterialScale: detail.ccdFraction,
            ccdFirstEdgeVertices: detail.ccdFirstEdgeVertices,
            ccdSecondEdgeVertices: detail.ccdSecondEdgeVertices,
            ccdFirstEdgeStartMeters: detail.ccdFirstEdgeStart?.map(pair),
            ccdSecondEdgeStartMeters: detail.ccdSecondEdgeStart?.map(pair),
            ccdFirstEdgeSweptDisplacementsMeters: detail.ccdFirstEdgeSweptDisplacements?.map(pair),
            ccdSecondEdgeSweptDisplacementsMeters: detail.ccdSecondEdgeSweptDisplacements?.map(pair),
            ccdStartGapMeters: startGap,
            ccdGapAtReportedFractionMeters: contactGap,
            feasibilityScaleBeforeLineSearch: detail.feasibilityScaleBeforeLineSearch,
            lineSearchHalvings: detail.lineSearchHalvings,
            smallStepCandidate: detail.smallStepCandidate,
            smallStepTerminationTriggered: detail.smallStepTerminationTriggered
        )
    }

    static func stringArgument(_ name: String, in arguments: [String]) -> String? {
        arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    }

    static func pair(_ value: Vec2) -> [Double] { [value.x, value.y] }
    static func mean(_ values: [Vec2]) -> Vec2 { values.reduce(.zero, +) / Double(values.count) }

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
