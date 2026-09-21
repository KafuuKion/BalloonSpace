import Foundation

struct StallOuterEvidence: Codable {
    let substepIndex: Int
    let outerIteration: Int
    let phiBefore: Double
    let phiAfter: Double
    let gradientNorm: Double
    let linearResidualNorm: Double
    let relativeLinearResidual: Double
    let rightHandSideNorm: Double
    let deltaNorm: Double
    let maximumParticleDeltaMeters: Double
    let predictedDecrease: Double
    let roundoffFloor: Double
    let predictedDecreaseToRoundoffFloorRatio: Double
    let initialFeasibilityScale: Double?
    let backtrackCount: Int
    let finalTrialStepScale: Double?
    let minimumTrialPhiDifference: Double?
    let acceptedStepScale: Double
}

struct StallFrameEvidence: Codable {
    let shape: String
    let scene: String
    let frame: Int
    let fill: Double
    let phase: String
    let stopReason: String
    let failure: String?
    let completedSubsteps: Int
    let feasibilityLimitedUpdateCount: Int
    let minimumFeasibilityStepScale: Double
    let actualNetAreaSquareMeters: Double
    let areaGoalSquareMeters: Double
    let areaResidualSquareMeters: Double
    let boundaryResidualSpeedMetersPerSecond: Double
    let boundaryRigidRemovedDeformationMeters: Double
    let minimumDeterminantFRelativeToCurrentX: Double
    let trueCrossings: Int
    let invertedTriangles: Int
    let outer: StallOuterEvidence
    let unmeasured: [String]
}

@main
enum StallDiagnosticMain {
    static let dt = 1.0 / 120.0

    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            throw ProbeFailure.usage
        }
        let assetsURL = URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let round = try AssetAdapter.load(assetsURL.appendingPathComponent("round.balloonmesh"))
        let treble = try AssetAdapter.load(assetsURL.appendingPathComponent("treble.balloonmesh"))
        var evidence: [StallFrameEvidence] = []
        evidence.append(try runTwoAnchorDrag(asset: round))
        evidence.append(try runInflation(asset: round))
        evidence.append(try runStaticMax(asset: treble))
        evidence.append(try runInflation(asset: treble))
        try ProbeOutput.writeJSON(evidence, to: outputURL)
        for row in evidence {
            print("DIAGNOSTIC shape=\(row.shape) scene=\(row.scene) frame=\(row.frame) stop=\(row.stopReason) substep=\(row.outer.substepIndex) outer=\(row.outer.outerIteration) predicted=\(row.outer.predictedDecrease) floor=\(row.outer.roundoffFloor) feasibility=\(String(describing: row.outer.initialFeasibilityScale)) backtracks=\(row.outer.backtrackCount) minTrialDelta=\(String(describing: row.outer.minimumTrialPhiDifference))")
        }
    }

    static func runInflation(asset: ProbeAsset) throws -> StallFrameEvidence {
        try run(asset: asset, scene: "inflation-cycle", initialFrame: .deflated, fixedVertices: [], maximumFrames: asset.shape == "round" ? 63 : 73) { frame in
            if frame <= 60 { return (0.5 * Double(frame) / 60.0, frame < 30 ? .deflated : .normal, frame <= 60 ? "inflation-ramp" : "normal-hold", nil) }
            if frame <= 90 { return (0.5, .normal, "normal-hold", nil) }
            if frame <= 150 { return (0.5 + 0.5 * Double(frame - 90) / 60.0, frame < 120 ? .normal : .max, "max-ramp", nil) }
            if frame <= 180 { return (1.0, .max, "max-hold", nil) }
            if frame <= 240 { return (1.0 - Double(frame - 180) / 60.0, frame < 210 ? .max : .deflated, "deflation-ramp", nil) }
            return (0.0, .deflated, "deflated-hold", nil)
        }
    }

    static func runStaticMax(asset: ProbeAsset) throws -> StallFrameEvidence {
        try run(asset: asset, scene: "static-max", initialFrame: .max, fixedVertices: [], maximumFrames: 41) { _ in
            (1.0, .max, "static-max", nil)
        }
    }

    static func runTwoAnchorDrag(asset: ProbeAsset) throws -> StallFrameEvidence {
        let grabVertex = asset.apexOppositeNozzle()
        let anchors = twoPointAnchor(asset: asset, grabVertex: grabVertex)
        let grabPosition = asset.normal[grabVertex]
        let span = grabPosition - asset.normal[anchors[0]]
        let direction = Vec2(x: -span.y / span.length, y: span.x / span.length)
        let finalTarget = grabPosition + direction * 0.02
        return try run(asset: asset, scene: "anchored-drag-release", initialFrame: .normal, fixedVertices: anchors, maximumFrames: 143) { frame in
            if frame <= 30 {
                let fraction = Double(frame) / 30.0
                return (0.5, .normal, "drag-ramp", GrabConstraint(vertex: grabVertex, target: grabPosition + direction * (0.02 * fraction)))
            }
            if frame <= 45 { return (0.5, .normal, "drag-hold", GrabConstraint(vertex: grabVertex, target: finalTarget)) }
            return (0.5, .normal, "release", nil)
        }
    }

    static func run(
        asset: ProbeAsset,
        scene: String,
        initialFrame: AssetFrame,
        fixedVertices: [Int],
        maximumFrames: Int,
        control: (Int) -> (fill: Double, target: AssetFrame, phase: String, grab: GrabConstraint?)
    ) throws -> StallFrameEvidence {
        let reference = try asset.makeSharedInflationReference()
        let inflationGeometry = reference.inflationReferenceGeometry!
        var state = asset.makeMaterialState(frame: initialFrame)
        for vertex in fixedVertices { state.inverseMasses[vertex] = 0.0 }
        var kernel = try Kernel(state: state, reference: reference)
        for frame in 1...maximumFrames {
            let input = control(frame)
            kernel.setFill(input.fill)
            kernel.setGrab(input.grab)
            let result = try kernel.stepGlobalMaterialExperiment(dt: dt, substeps: 2, gravity: .zero, ground: nil)
            if result.stopReason != .stalled && frame != maximumFrames { continue }
            let positions = result.positions
            let currentX = inflationGeometry.positions(at: input.fill)
            let boundaryPositions = Array(positions.prefix(asset.raw.vertexCount))
            let boundaryVelocities = Array(result.velocities.prefix(asset.raw.vertexCount))
            let triangleMeasurement = ProbeGeometry.triangleMeasurement(current: positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
            let determinant = reference.triangleConstraints.map {
                $0.evaluate(positions: positions, metric: $0.metric(referencePositions: currentX)).determinantF
            }.min()!
            let last = result.outerDiagnostics.last!
            let rightHandSideNorm = last.relativeLinearResidual > 0.0 ? last.linearResidualNorm / last.relativeLinearResidual : 0.0
            return StallFrameEvidence(
                shape: asset.shape,
                scene: scene,
                frame: frame,
                fill: input.fill,
                phase: input.phase,
                stopReason: result.stopReason.rawValue,
                failure: result.failure?.rawValue,
                completedSubsteps: result.diagnostics.substepsCompleted,
                feasibilityLimitedUpdateCount: result.diagnostics.feasibilityLimitedUpdateCount,
                minimumFeasibilityStepScale: result.diagnostics.minimumFeasibilityStepScale,
                actualNetAreaSquareMeters: result.diagnostics.actualNetArea,
                areaGoalSquareMeters: result.diagnostics.areaGoal,
                areaResidualSquareMeters: result.diagnostics.areaResidual,
                boundaryResidualSpeedMetersPerSecond: ProbeGeometry.residualSpeedRMS(positions: boundaryPositions, velocities: boundaryVelocities, masses: asset.masses),
                boundaryRigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: boundaryPositions, reference: asset.positions(for: input.target), masses: asset.masses),
                minimumDeterminantFRelativeToCurrentX: determinant,
                trueCrossings: ProbeGeometry.trueCrossings(positions, loops: asset.rings).count,
                invertedTriangles: triangleMeasurement.invertedCount,
                outer: StallOuterEvidence(
                    substepIndex: last.substepIndex,
                    outerIteration: last.outerIteration,
                    phiBefore: last.energyBefore,
                    phiAfter: last.energyAfter,
                    gradientNorm: last.gradientNorm,
                    linearResidualNorm: last.linearResidualNorm,
                    relativeLinearResidual: last.relativeLinearResidual,
                    rightHandSideNorm: rightHandSideNorm,
                    deltaNorm: last.deltaNorm,
                    maximumParticleDeltaMeters: last.maximumParticleDelta,
                    predictedDecrease: last.predictedDecrease,
                    roundoffFloor: last.roundoffFloor,
                    predictedDecreaseToRoundoffFloorRatio: last.predictedDecrease / last.roundoffFloor,
                    initialFeasibilityScale: result.stopReason == .converged ? nil : last.initialFeasibilityScale,
                    backtrackCount: last.backtrackCount,
                    finalTrialStepScale: result.stopReason == .converged ? nil : last.finalTrialStepScale,
                    minimumTrialPhiDifference: result.stopReason == .converged ? nil : last.minimumTrialEnergyDifference,
                    acceptedStepScale: last.acceptedStepScale
                ),
                unmeasured: result.stopReason == .stalled ? [] : ["original stalled state was not reproduced at the original stop frame", "initial feasibility scale and trial Phi differences were not evaluated because the convergence branch returned before line search"]
            )
        }
        throw ProbeFailure.scene("\(asset.shape) \(scene): expected stalled state was not reproduced")
    }

    static func twoPointAnchor(asset: ProbeAsset, grabVertex: Int) -> [Int] {
        let anchor = asset.anchorOppositeGrab(grabVertex)
        let outer = asset.rings.first { $0.kind == "outer" }!.indices
        let offset = outer.firstIndex(of: anchor)!
        let neighbors = [outer[(offset + outer.count - 1) % outer.count], outer[(offset + 1) % outer.count]]
        let nozzleVertices = Set(asset.raw.nozzle.vertices)
        let adjacent = neighbors.filter { !nozzleVertices.contains($0) && $0 != grabVertex }.min {
            ProbeGeometry.distance(asset.normal[anchor], asset.normal[$0]) < ProbeGeometry.distance(asset.normal[anchor], asset.normal[$1])
        }!
        return [anchor, adjacent]
    }
}
