import Foundation

struct CoupledExpandedOuter: Codable {
    let substepIndex: Int
    let outerIteration: Int
    let phiBefore: Double
    let phiAfter: Double
    let acceptedStepScale: Double
    let linearResidualNorm: Double
    let relativeLinearResidual: Double
    let cpuSeconds: Double
}

struct CoupledExpandedFrame: Codable {
    let shape: String
    let scene: String
    let frame: Int
    let timeSeconds: Double
    let fill: Double
    let targetState: String
    let actualNetAreaSquareMeters: Double
    let holeAreaSquareMeters: Double
    let areaGoalSquareMeters: Double
    let curveAreaGoalSquareMeters: Double
    let areaResidualSquareMeters: Double
    let constitutivePressureNewtonsPerMeter: Double
    let solverAreaPressureAvailable: Bool
    let neckAxialLengthMeters: Double?
    let neckRootWidthMeters: Double?
    let neckLipWidthMeters: Double?
    let rigidRemovedDeformationMeters: Double
    let boundaryRigidRemovedDeformationMeters: Double
    let grabFollowingErrorMeters: Double?
    let residualSpeedMetersPerSecond: Double
    let boundaryResidualSpeedMetersPerSecond: Double
    let trueCrossings: Int
    let crossingEdges: [[[Int]]]
    let invertedTriangles: Int
    let minimumTriangleSignedAreaRatioToNormal: Double
    let minimumDeterminantFRelativeToCurrentX: Double
    let maxEdgeStrain: Double
    let stateFinite: Bool
    let ringOrientationValid: Bool
    let topologyValid: Bool
    let completedSubsteps: Int
    let stopReason: String
    let failure: String?
    let elapsedSeconds: Double
    let substepCostSeconds: Double?
    let outerCPUSeconds: Double
    let maximumRelativeLinearResidual: Double?
    let minimumPositiveAcceptedStepScale: Double?
    let outerDiagnostics: [CoupledExpandedOuter]
}

struct CoupledExpandedSummary: Codable {
    let shape: String
    let scene: String
    let executionStatus: String
    let behaviorAssessment: String
    let frameCount: Int
    let firstFailureFrame: Int?
    let firstFailureReason: String?
    let peakTrueCrossings: Int
    let peakInvertedTriangles: Int
    let minimumDeterminantFRelativeToCurrentX: Double
    let finalAreaResidualSquareMeters: Double
    let peakAbsoluteAreaResidualSquareMeters: Double
    let peakBoundaryRigidRemovedDeformationMeters: Double
    let peakGrabFollowingErrorMeters: Double?
    let releaseEarlyBoundarySpeedMetersPerSecond: Double?
    let releaseLateBoundarySpeedMetersPerSecond: Double?
    let releaseEarlyDeformationPeakMeters: Double?
    let releaseLateDeformationPeakMeters: Double?
    let holeAreaStartSquareMeters: Double?
    let holeAreaFinalSquareMeters: Double?
    let holeAreaDragEndSquareMeters: Double?
    let holeAreaReleaseEndSquareMeters: Double?
    let medianSubstepCostSeconds: Double?
    let p99SubstepCostSeconds: Double?
    let totalWallSeconds: Double
    let totalOuterCPUSeconds: Double
    let maximumRelativeLinearResidual: Double?
    let minimumPositiveAcceptedStepScale: Double?
    let neckPressureGateStatus: String
}

struct CoupledExpandedScene: Codable {
    let summary: CoupledExpandedSummary
    let frames: [CoupledExpandedFrame]
}

struct CoupledExpandedManifest: Codable {
    let date: String
    let sourceCommit: String
    let budget: [String: Double]
    let sceneCount: Int
    let ranToEndCount: Int
    let failedCount: Int
    let behaviorPassedCount: Int
    let interpretation: String
    let summaries: [CoupledExpandedSummary]
}

struct CoupledExpandedRun {
    let frames: [CoupledExpandedFrame]
    let positions: [[Vec2]]
}

enum CoupledExpandedMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let neckGate = "not-satisfied: fill-dependent reference geometry directly changes the neck reference metric"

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

        let assets = try ["round", "treble"].map {
            try AssetAdapter.load(assetsURL.appendingPathComponent("\($0).balloonmesh"))
        }
        var summaries: [CoupledExpandedSummary] = []
        for asset in assets {
            for initialFrame in AssetFrame.allCases {
                let fill = ProbeProgram.fillValue(initialFrame)
                let scene = "static-\(initialFrame.rawValue)"
                let run = try execute(
                    asset: asset,
                    scene: scene,
                    initialFrame: initialFrame,
                    steps: 60,
                    fixedVertices: []
                ) { _, _ in SceneControl(fill: fill, targetFrame: initialFrame, grab: nil) }
                let summary = summarize(asset: asset, scene: scene, run: run, releaseStart: nil)
                try save(asset: asset, scene: scene, run: run, summary: summary, output: outputURL, svgFrames: [0, run.frames.count - 1])
                summaries.append(summary)
            }

            let cycleScene = "inflation-cycle"
            let cycle = try execute(
                asset: asset,
                scene: cycleScene,
                initialFrame: .deflated,
                steps: 270,
                fixedVertices: []
            ) { frame, _ in
                if frame <= 60 { return SceneControl(fill: 0.5 * Double(frame) / 60.0, targetFrame: frame < 30 ? .deflated : .normal, grab: nil) }
                if frame <= 90 { return SceneControl(fill: 0.5, targetFrame: .normal, grab: nil) }
                if frame <= 150 { return SceneControl(fill: 0.5 + 0.5 * Double(frame - 90) / 60.0, targetFrame: frame < 120 ? .normal : .max, grab: nil) }
                if frame <= 180 { return SceneControl(fill: 1.0, targetFrame: .max, grab: nil) }
                if frame <= 240 { return SceneControl(fill: 1.0 - Double(frame - 180) / 60.0, targetFrame: frame < 210 ? .max : .deflated, grab: nil) }
                return SceneControl(fill: 0.0, targetFrame: .deflated, grab: nil)
            }
            let cycleSummary = summarize(asset: asset, scene: cycleScene, run: cycle, releaseStart: nil)
            try save(asset: asset, scene: cycleScene, run: cycle, summary: cycleSummary, output: outputURL, svgFrames: [0, min(90, cycle.frames.count - 1), min(180, cycle.frames.count - 1), cycle.frames.count - 1])
            summaries.append(cycleSummary)

            let moveFrames = 30
            let holdFrames = 15
            let releaseFrames = 120
            let releaseStart = moveFrames + holdFrames
            let grabVertex = asset.apexOppositeNozzle()
            let anchorVertices = twoPointAnchor(asset: asset, grabVertex: grabVertex)
            let anchorVertex = anchorVertices[0]
            let grabPosition = asset.normal[grabVertex]
            let anchorPosition = asset.normal[anchorVertex]
            let span = grabPosition - anchorPosition
            let direction = Vec2(x: -span.y / span.length, y: span.x / span.length)
            let finalTarget = grabPosition + direction * 0.02
            let dragScene = "anchored-drag-release"
            let drag = try execute(
                asset: asset,
                scene: dragScene,
                initialFrame: .normal,
                steps: moveFrames + holdFrames + releaseFrames,
                fixedVertices: anchorVertices
            ) { frame, _ in
                if frame <= moveFrames {
                    let fraction = Double(frame) / Double(moveFrames)
                    return SceneControl(fill: 0.5, targetFrame: .normal, grab: GrabConstraint(vertex: grabVertex, target: grabPosition + direction * (0.02 * fraction)))
                }
                if frame <= releaseStart {
                    return SceneControl(fill: 0.5, targetFrame: .normal, grab: GrabConstraint(vertex: grabVertex, target: finalTarget))
                }
                return SceneControl(fill: 0.5, targetFrame: .normal, grab: nil)
            }
            let dragSummary = summarize(asset: asset, scene: dragScene, run: drag, releaseStart: releaseStart)
            try save(asset: asset, scene: dragScene, run: drag, summary: dragSummary, output: outputURL, svgFrames: [0, min(moveFrames, drag.frames.count - 1), min(releaseStart, drag.frames.count - 1), drag.frames.count - 1])
            summaries.append(dragSummary)
        }

        let manifest = CoupledExpandedManifest(
            date: "2026-09-21",
            sourceCommit: commit,
            budget: ["dtSeconds": dt, "substeps": Double(substeps), "outerIterationsPerSubstep": 8],
            sceneCount: summaries.count,
            ranToEndCount: summaries.filter { $0.executionStatus == "ran-to-end" }.count,
            failedCount: summaries.filter { $0.executionStatus == "failed" }.count,
            behaviorPassedCount: 0,
            interpretation: "ran-to-end只表示执行到末帧；本实验没有把任何场景标为整体行为通过，颈压力门仍未满足。",
            summaries: summaries
        )
        try ProbeOutput.writeJSON(manifest, to: outputURL.appendingPathComponent("manifest.json"))
        print("COUPLED-EXPANDED scenes=\(manifest.sceneCount) complete=\(manifest.ranToEndCount) failed=\(manifest.failedCount) behaviorPassed=0")
    }

    static func execute(
        asset: ProbeAsset,
        scene: String,
        initialFrame: AssetFrame,
        steps: Int,
        fixedVertices: [Int],
        control: (Int, Kernel) -> SceneControl
    ) throws -> CoupledExpandedRun {
        let reference = try asset.makeSharedInflationReference()
        guard let inflationGeometry = reference.inflationReferenceGeometry else {
            throw ProbeFailure.scene("\(asset.shape): shared inflation geometry missing")
        }
        var state = asset.makeMaterialState(frame: initialFrame)
        for vertex in fixedVertices { state.inverseMasses[vertex] = 0.0 }
        var kernel = try Kernel(state: state, reference: reference)
        var frames: [CoupledExpandedFrame] = []
        var positionsByFrame: [[Vec2]] = []

        for frame in 0...steps {
            let input = control(frame, kernel)
            kernel.setFill(input.fill)
            kernel.setGrab(input.grab)
            let result = frame == 0 ? nil : try kernel.stepGlobalMaterialExperiment(dt: dt, substeps: substeps, gravity: .zero, ground: nil)
            let positions = result?.positions ?? kernel.state.positions
            let velocities = result?.velocities ?? kernel.state.velocities
            let diagnostics = result?.diagnostics ?? kernel.currentDiagnostics()
            let currentX = inflationGeometry.positions(at: input.fill)
            let curveGoal = reference.triangleAreaConstraints.reduce(0.0) { $0 + $1.evaluate(positions: currentX).signedArea }
            let actualArea = ProbeGeometry.netArea(positions, loops: asset.rings)
            let target = asset.materialPositions(for: input.targetFrame)
            let measurement = ProbeGeometry.measurement(current: positions, reference: target, velocities: velocities, masses: asset.materialMasses, loops: asset.rings)
            let boundaryPositions = Array(positions.prefix(asset.raw.vertexCount))
            let boundaryVelocities = Array(velocities.prefix(asset.raw.vertexCount))
            let boundaryDeformation = ProbeGeometry.rigidRemovedRMS(current: boundaryPositions, reference: asset.positions(for: input.targetFrame), masses: asset.masses)
            let boundarySpeed = ProbeGeometry.residualSpeedRMS(positions: boundaryPositions, velocities: boundaryVelocities, masses: asset.masses)
            let triangleMeasurement = ProbeGeometry.triangleMeasurement(current: positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
            let minimumDeterminant = reference.triangleConstraints.map {
                $0.evaluate(positions: positions, metric: $0.metric(referencePositions: currentX)).determinantF
            }.min() ?? .nan
            let crossings = ProbeGeometry.trueCrossings(positions, loops: asset.rings)
            let outer = result?.outerDiagnostics.map {
                CoupledExpandedOuter(
                    substepIndex: $0.substepIndex,
                    outerIteration: $0.outerIteration,
                    phiBefore: $0.energyBefore,
                    phiAfter: $0.energyAfter,
                    acceptedStepScale: $0.acceptedStepScale,
                    linearResidualNorm: $0.linearResidualNorm,
                    relativeLinearResidual: $0.relativeLinearResidual,
                    cpuSeconds: $0.cpuSeconds
                )
            } ?? []
            let positiveScales = outer.map(\.acceptedStepScale).filter { $0 > 0.0 }
            let completed = result?.diagnostics.substepsCompleted ?? 0
            let elapsed = result?.elapsedSeconds ?? 0.0
            let areaGoal = result == nil ? curveGoal : diagnostics.areaGoal
            frames.append(CoupledExpandedFrame(
                shape: asset.shape,
                scene: scene,
                frame: frame,
                timeSeconds: Double(frame) * dt,
                fill: input.fill,
                targetState: input.targetFrame.rawValue,
                actualNetAreaSquareMeters: actualArea,
                holeAreaSquareMeters: measurement.holeAreaSquareMeters,
                areaGoalSquareMeters: areaGoal,
                curveAreaGoalSquareMeters: curveGoal,
                areaResidualSquareMeters: actualArea - areaGoal,
                constitutivePressureNewtonsPerMeter: (areaGoal - actualArea) / KernelParameters().areaCompliance,
                solverAreaPressureAvailable: false,
                neckAxialLengthMeters: diagnostics.neck?.axialLength,
                neckRootWidthMeters: diagnostics.neck?.rootWidth,
                neckLipWidthMeters: diagnostics.neck?.tipWidth,
                rigidRemovedDeformationMeters: measurement.rigidRemovedRMSMeters,
                boundaryRigidRemovedDeformationMeters: boundaryDeformation,
                grabFollowingErrorMeters: input.grab.map { ProbeGeometry.distance(positions[$0.vertex], $0.target) },
                residualSpeedMetersPerSecond: measurement.residualSpeedRMSMetersPerSecond,
                boundaryResidualSpeedMetersPerSecond: boundarySpeed,
                trueCrossings: crossings.count,
                crossingEdges: crossings.map { [[$0.edgeA0, $0.edgeA1], [$0.edgeB0, $0.edgeB1]] },
                invertedTriangles: triangleMeasurement.invertedCount,
                minimumTriangleSignedAreaRatioToNormal: triangleMeasurement.minimumSignedAreaRatio,
                minimumDeterminantFRelativeToCurrentX: minimumDeterminant,
                maxEdgeStrain: diagnostics.maxEdgeStrain,
                stateFinite: diagnostics.isFinite,
                ringOrientationValid: diagnostics.ringOrientationValid,
                topologyValid: diagnostics.topologyValid,
                completedSubsteps: completed,
                stopReason: result?.stopReason.rawValue ?? "initial",
                failure: result?.failure?.rawValue,
                elapsedSeconds: elapsed,
                substepCostSeconds: completed > 0 ? elapsed / Double(completed) : nil,
                outerCPUSeconds: outer.reduce(0.0) { $0 + $1.cpuSeconds },
                maximumRelativeLinearResidual: outer.map(\.relativeLinearResidual).max(),
                minimumPositiveAcceptedStepScale: positiveScales.min(),
                outerDiagnostics: outer
            ))
            positionsByFrame.append(positions)

            if let result {
                let stopAllowsNextFrame: Bool
                switch result.stopReason {
                case .completed, .converged: stopAllowsNextFrame = true
                case .stalled, .factorizationFailed, .nonFiniteState, .invalidTopology: stopAllowsNextFrame = false
                }
                if result.failure != nil || !stopAllowsNextFrame || !crossings.isEmpty || triangleMeasurement.invertedCount > 0 { break }
            }
        }
        return CoupledExpandedRun(frames: frames, positions: positionsByFrame)
    }

    static func summarize(asset: ProbeAsset, scene: String, run: CoupledExpandedRun, releaseStart: Int?) -> CoupledExpandedSummary {
        let failureFrame = run.frames.first { frame in
            frame.failure != nil || ["stalled", "factorizationFailed", "nonFiniteState", "invalidTopology"].contains(frame.stopReason) || frame.trueCrossings > 0 || frame.invertedTriangles > 0 || !frame.stateFinite || !frame.ringOrientationValid || !frame.topologyValid
        }
        let behaviorAssessment = failureFrame == nil ? "not-adjudicated" : "failed"
        let dynamic = Array(run.frames.dropFirst())
        let costs = dynamic.compactMap(\.substepCostSeconds)
        let outer = dynamic.flatMap(\.outerDiagnostics)
        let positiveScales = outer.map(\.acceptedStepScale).filter { $0 > 0.0 }
        let releaseComplete = releaseStart != nil && run.frames.last?.frame == expectedLastFrame(scene: scene)
        let releaseFrames = releaseComplete ? (releaseStart.map { start in run.frames.filter { $0.frame > start } } ?? []) : []
        let early = Array(releaseFrames.prefix(30))
        let late = Array(releaseFrames.suffix(30))
        let grabbed = releaseStart.map { start in run.frames.filter { $0.frame <= start } } ?? []
        let dragEnd = releaseStart.flatMap { start in run.frames.first { $0.frame == start } }
        return CoupledExpandedSummary(
            shape: asset.shape,
            scene: scene,
            executionStatus: failureFrame == nil && run.frames.last?.frame == expectedLastFrame(scene: scene) ? "ran-to-end" : "failed",
            behaviorAssessment: behaviorAssessment,
            frameCount: run.frames.count,
            firstFailureFrame: failureFrame?.frame,
            firstFailureReason: failureFrame.map { $0.failure ?? ($0.trueCrossings > 0 ? "trueCrossing" : ($0.invertedTriangles > 0 ? "triangleInversion" : $0.stopReason)) },
            peakTrueCrossings: run.frames.map(\.trueCrossings).max() ?? 0,
            peakInvertedTriangles: run.frames.map(\.invertedTriangles).max() ?? 0,
            minimumDeterminantFRelativeToCurrentX: run.frames.map(\.minimumDeterminantFRelativeToCurrentX).min() ?? .nan,
            finalAreaResidualSquareMeters: run.frames.last?.areaResidualSquareMeters ?? .nan,
            peakAbsoluteAreaResidualSquareMeters: run.frames.map { abs($0.areaResidualSquareMeters) }.max() ?? .nan,
            peakBoundaryRigidRemovedDeformationMeters: run.frames.map(\.boundaryRigidRemovedDeformationMeters).max() ?? 0.0,
            peakGrabFollowingErrorMeters: grabbed.compactMap(\.grabFollowingErrorMeters).max(),
            releaseEarlyBoundarySpeedMetersPerSecond: mean(early.map(\.boundaryResidualSpeedMetersPerSecond)),
            releaseLateBoundarySpeedMetersPerSecond: mean(late.map(\.boundaryResidualSpeedMetersPerSecond)),
            releaseEarlyDeformationPeakMeters: early.map(\.boundaryRigidRemovedDeformationMeters).max(),
            releaseLateDeformationPeakMeters: late.map(\.boundaryRigidRemovedDeformationMeters).max(),
            holeAreaStartSquareMeters: asset.rings.contains { $0.kind == "hole" } ? run.frames.first?.holeAreaSquareMeters : nil,
            holeAreaFinalSquareMeters: asset.rings.contains { $0.kind == "hole" } ? run.frames.last?.holeAreaSquareMeters : nil,
            holeAreaDragEndSquareMeters: asset.rings.contains { $0.kind == "hole" } ? dragEnd?.holeAreaSquareMeters : nil,
            holeAreaReleaseEndSquareMeters: asset.rings.contains { $0.kind == "hole" } && releaseComplete ? run.frames.last?.holeAreaSquareMeters : nil,
            medianSubstepCostSeconds: ProbeOutput.percentile(costs, fraction: 0.5),
            p99SubstepCostSeconds: ProbeOutput.percentile(costs, fraction: 0.99),
            totalWallSeconds: dynamic.reduce(0.0) { $0 + $1.elapsedSeconds },
            totalOuterCPUSeconds: dynamic.reduce(0.0) { $0 + $1.outerCPUSeconds },
            maximumRelativeLinearResidual: outer.map(\.relativeLinearResidual).max(),
            minimumPositiveAcceptedStepScale: positiveScales.min(),
            neckPressureGateStatus: neckGate
        )
    }

    static func expectedLastFrame(scene: String) -> Int {
        switch scene {
        case "inflation-cycle": return 270
        case "anchored-drag-release": return 165
        default: return 60
        }
    }

    static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0.0, +) / Double(values.count)
    }

    static func twoPointAnchor(asset: ProbeAsset, grabVertex: Int) -> [Int] {
        let anchor = asset.anchorOppositeGrab(grabVertex)
        let outer = asset.rings.first { $0.kind == "outer" }!.indices
        let offset = outer.firstIndex(of: anchor)!
        let neighbors = [
            outer[(offset + outer.count - 1) % outer.count],
            outer[(offset + 1) % outer.count],
        ]
        let nozzleVertices = Set(asset.raw.nozzle.vertices)
        let valid = neighbors.filter { !nozzleVertices.contains($0) && $0 != grabVertex }
        let adjacent = valid.min {
            ProbeGeometry.distance(asset.normal[anchor], asset.normal[$0]) < ProbeGeometry.distance(asset.normal[anchor], asset.normal[$1])
        }!
        return [anchor, adjacent]
    }

    static func save(asset: ProbeAsset, scene: String, run: CoupledExpandedRun, summary: CoupledExpandedSummary, output: URL, svgFrames: [Int]) throws {
        let prefix = "\(asset.shape)-\(scene)"
        try ProbeOutput.writeJSON(CoupledExpandedScene(summary: summary, frames: run.frames), to: output.appendingPathComponent("\(prefix).json"))
        for index in Set(svgFrames).sorted() where run.positions.indices.contains(index) {
            try ProbeOutput.writeSVG(
                positions: run.positions[index],
                loops: asset.rings,
                asset: asset,
                title: "\(asset.shape) \(scene) frame \(run.frames[index].frame)",
                grabVertex: nil,
                to: output.appendingPathComponent("\(prefix)-f\(run.frames[index].frame).svg")
            )
        }
        print("SCENE shape=\(asset.shape) scene=\(scene) execution=\(summary.executionStatus) behavior=\(summary.behaviorAssessment) frames=\(summary.frameCount)")
    }
}
