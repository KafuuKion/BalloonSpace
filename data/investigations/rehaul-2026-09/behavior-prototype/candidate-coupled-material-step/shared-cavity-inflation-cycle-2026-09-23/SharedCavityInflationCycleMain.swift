import Foundation

struct CycleStateSnapshot: Codable {
    let positionsMeters: [[Double]]
    let previousPositionsMeters: [[Double]]
    let velocitiesMetersPerSecond: [[Double]]
    let inverseMassesPerKilogram: [Double]
}

struct CycleFirstFailure: Codable {
    let sourceCommit: String
    let shape: String
    let frame: Int
    let fill: Double
    let stopReason: String
    let failure: String?
    let lastSubstepIndex: Int?
    let lastOuterIteration: Int?
    let areaCoupling: String
    let selfContact: String
    let shapeEnergy: String
    let dtSeconds: Double
    let substeps: Int
    let entryState: CycleStateSnapshot
    let previousAcceptedPositionsMeters: [[Double]]
    let returnedPositionsMeters: [[Double]]
    let returnedVelocitiesMetersPerSecond: [[Double]]
}

struct CycleException: Codable {
    let shape: String
    let message: String
}

struct CycleManifest: Codable {
    let date: String
    let sourceCommit: String
    let kernelSourceCommit: String
    let initialState: String
    let areaCoupling: String
    let selfContact: String
    let shapeEnergy: String
    let gravity: [Double]
    let ground: String
    let grab: String
    let budget: [String: Double]
    let summaries: [CoupledExpandedSummary]
    let exceptions: [CycleException]
}

@main
enum SharedCavityInflationCycleMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let lastFrame = 270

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
        var summaries: [CoupledExpandedSummary] = []
        var exceptions: [CycleException] = []
        for shape in ["round", "treble"] {
            do {
                let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
                let (run, firstFailure) = try execute(asset: asset, commit: commit)
                let summary = CoupledExpandedMain.summarize(asset: asset, scene: "inflation-cycle", run: run, releaseStart: nil)
                let last = run.frames.count - 1
                let keyframes = [0, 30, 60, 90, 120, 150, 180, 210, 240, last, max(0, last - 1)]
                try save(asset: asset, run: run, summary: summary, output: outputURL, svgFrames: keyframes)
                if let firstFailure {
                    try writeJSON(firstFailure, to: outputURL.appendingPathComponent("\(shape)-first-failure-entry.json"))
                }
                summaries.append(summary)
            } catch {
                exceptions.append(CycleException(shape: shape, message: String(describing: error)))
                print("CYCLE-EXCEPTION shape=\(shape) error=\(error)")
            }
        }
        let manifest = CycleManifest(
            date: "2026-09-23",
            sourceCommit: commit,
            kernelSourceCommit: "847fcfe0c1f447c04a7efb842f3bd828a00181ae",
            initialState: "deflated-fill-0",
            areaCoupling: GlobalMaterialAreaCoupling.sharedCavity.rawValue,
            selfContact: GlobalMaterialSelfContact.areaWeightedBarrier.rawValue,
            shapeEnergy: GlobalMaterialShapeEnergy.compressionResistant.rawValue,
            gravity: [0.0, 0.0],
            ground: "none",
            grab: "none",
            budget: ["dtSeconds": dt, "substeps": Double(substeps), "outerIterationsPerSubstep": 8, "lastFrame": Double(lastFrame)],
            summaries: summaries,
            exceptions: exceptions
        )
        try writeJSON(manifest, to: outputURL.appendingPathComponent("manifest.json"))
        print("SHARED-CAVITY-CYCLE completed=\(summaries.filter { $0.executionStatus == "ran-to-end" }.count) failed=\(summaries.filter { $0.executionStatus == "failed" }.count) exceptions=\(exceptions.count)")
    }

    static func control(frame: Int) -> SceneControl {
        if frame <= 60 { return SceneControl(fill: 0.5 * Double(frame) / 60.0, targetFrame: frame < 30 ? .deflated : .normal, grab: nil) }
        if frame <= 90 { return SceneControl(fill: 0.5, targetFrame: .normal, grab: nil) }
        if frame <= 150 { return SceneControl(fill: 0.5 + 0.5 * Double(frame - 90) / 60.0, targetFrame: frame < 120 ? .normal : .max, grab: nil) }
        if frame <= 180 { return SceneControl(fill: 1.0, targetFrame: .max, grab: nil) }
        if frame <= 240 { return SceneControl(fill: 1.0 - Double(frame - 180) / 60.0, targetFrame: frame < 210 ? .max : .deflated, grab: nil) }
        return SceneControl(fill: 0.0, targetFrame: .deflated, grab: nil)
    }

    static func snapshot(_ state: ParticleState) -> CycleStateSnapshot {
        CycleStateSnapshot(
            positionsMeters: state.positions.map { [$0.x, $0.y] },
            previousPositionsMeters: state.previousPositions.map { [$0.x, $0.y] },
            velocitiesMetersPerSecond: state.velocities.map { [$0.x, $0.y] },
            inverseMassesPerKilogram: state.inverseMasses
        )
    }

    static func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        try encoder.encode(value).write(to: url, options: .atomic)
    }

    static func save(asset: ProbeAsset, run: CoupledExpandedRun, summary: CoupledExpandedSummary, output: URL, svgFrames: [Int]) throws {
        let prefix = "\(asset.shape)-inflation-cycle"
        try writeJSON(CoupledExpandedScene(summary: summary, frames: run.frames), to: output.appendingPathComponent("\(prefix).json"))
        for index in Set(svgFrames).sorted() where run.positions.indices.contains(index) {
            try ProbeOutput.writeSVG(
                positions: run.positions[index],
                loops: asset.rings,
                asset: asset,
                title: "\(asset.shape) inflation-cycle frame \(run.frames[index].frame)",
                grabVertex: nil,
                to: output.appendingPathComponent("\(prefix)-f\(run.frames[index].frame).svg")
            )
        }
        print("CYCLE shape=\(asset.shape) status=\(summary.executionStatus) frames=\(summary.frameCount) stop=\(run.frames.last?.stopReason ?? "none") failure=\(summary.firstFailureReason ?? "none")")
    }

    static func execute(asset: ProbeAsset, commit: String) throws -> (CoupledExpandedRun, CycleFirstFailure?) {
        let reference = try asset.makeSharedInflationReference()
        guard let inflationGeometry = reference.inflationReferenceGeometry else {
            throw ProbeFailure.scene("\(asset.shape): shared inflation geometry missing")
        }
        let state = asset.makeMaterialState(frame: .deflated)
        var kernel = try Kernel(state: state, reference: reference)
        var frames: [CoupledExpandedFrame] = []
        var positionsByFrame: [[Vec2]] = []
        var firstFailure: CycleFirstFailure?
        var previousAcceptedPositions = kernel.state.positions

        for frame in 0...lastFrame {
            let input = control(frame: frame)
            kernel.setFill(input.fill)
            kernel.setGrab(nil)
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
                scene: "inflation-cycle",
                frame: frame,
                timeSeconds: Double(frame) * dt,
                fill: input.fill,
                targetState: input.targetFrame.rawValue,
                actualNetAreaSquareMeters: actualArea,
                holeAreaSquareMeters: measurement.holeAreaSquareMeters,
                areaGoalSquareMeters: areaGoal,
                curveAreaGoalSquareMeters: curveGoal,
                areaResidualSquareMeters: actualArea - areaGoal,
                constitutivePressureNewtonsPerMeter: diagnostics.constitutivePressure2D,
                solverAreaPressureAvailable: false,
                neckAxialLengthMeters: diagnostics.neck?.axialLength,
                neckRootWidthMeters: diagnostics.neck?.rootWidth,
                neckLipWidthMeters: diagnostics.neck?.tipWidth,
                rigidRemovedDeformationMeters: measurement.rigidRemovedRMSMeters,
                boundaryRigidRemovedDeformationMeters: boundaryDeformation,
                grabFollowingErrorMeters: nil,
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
                let allowed = result.stopReason == .completed || result.stopReason == .converged
                if result.failure != nil || !allowed || !crossings.isEmpty || triangleMeasurement.invertedCount > 0 || !diagnostics.isFinite || !diagnostics.ringOrientationValid || !diagnostics.topologyValid {
                    let lastOuter = result.outerDiagnostics.last
                    firstFailure = CycleFirstFailure(
                        sourceCommit: commit,
                        shape: asset.shape,
                        frame: frame,
                        fill: input.fill,
                        stopReason: result.stopReason.rawValue,
                        failure: result.failure?.rawValue,
                        lastSubstepIndex: lastOuter?.substepIndex,
                        lastOuterIteration: lastOuter?.outerIteration,
                        areaCoupling: GlobalMaterialAreaCoupling.sharedCavity.rawValue,
                        selfContact: GlobalMaterialSelfContact.areaWeightedBarrier.rawValue,
                        shapeEnergy: GlobalMaterialShapeEnergy.compressionResistant.rawValue,
                        dtSeconds: dt,
                        substeps: substeps,
                        entryState: snapshot(entryState),
                        previousAcceptedPositionsMeters: previousAcceptedPositions.map { [$0.x, $0.y] },
                        returnedPositionsMeters: positions.map { [$0.x, $0.y] },
                        returnedVelocitiesMetersPerSecond: velocities.map { [$0.x, $0.y] }
                    )
                    break
                }
            }
            previousAcceptedPositions = positions
        }
        return (CoupledExpandedRun(frames: frames, positions: positionsByFrame), firstFailure)
    }
}
