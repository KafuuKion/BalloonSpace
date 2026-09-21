import Foundation

struct NormalRestSummary: Codable {
    let shape: String
    let sourceCommit: String
    let framesRequested: Int
    let framesRecorded: Int
    let failure: String?
    let firstFailureFrame: Int?
    let initialTrueCrossings: Int
    let peakNewTrueCrossings: Int
    let initialDeformationMeters: Double
    let peakDeformationMeters: Double
    let finalDeformationMeters: Double
    let initialAreaResidualSquareMeters: Double
    let finalAreaResidualSquareMeters: Double
    let initialPressureNewtonsPerMeter: Double
    let finalPressureNewtonsPerMeter: Double
    let initialNeckAxisMeters: Double?
    let finalNeckAxisMeters: Double?
    let initialNeckRootWidthMeters: Double?
    let finalNeckRootWidthMeters: Double?
    let initialNeckLipWidthMeters: Double?
    let finalNeckLipWidthMeters: Double?
    let peakMaxEdgeStrain: Double
    let medianCompletedSubstepCostSeconds: Double
    let p99CompletedSubstepCostSeconds: Double
    let interpretation: String
}

@main
enum NormalRestDiagnosticMain {
    static func main() throws {
        let args = CommandLine.arguments
        guard let assetsIndex = args.firstIndex(of: "--assets"), assetsIndex + 1 < args.count,
              let outputIndex = args.firstIndex(of: "--output"), outputIndex + 1 < args.count,
              let commitIndex = args.firstIndex(of: "--commit"), commitIndex + 1 < args.count else {
            fputs("usage: normal-rest-diagnostic --assets <meshes> --output <dir> --commit <revision>\n", stderr)
            exit(2)
        }
        let assetsURL = URL(fileURLWithPath: args[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: args[outputIndex + 1], isDirectory: true)
        let sourceCommit = args[commitIndex + 1]
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        var summaries: [NormalRestSummary] = []

        for shape in ["round", "treble"] {
            let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
            var reference = asset.makeReferenceShape()
            for index in reference.distanceConstraints.indices where reference.distanceConstraints[index].region != .knot {
                let constraint = reference.distanceConstraints[index]
                reference.distanceConstraints[index].restLength = ProbeGeometry.distance(asset.normal[constraint.i], asset.normal[constraint.j])
            }
            var kernel = try Kernel(state: asset.makeState(frame: .normal), reference: reference)
            kernel.setFill(0.5)
            let initialCrossings = Set(ProbeGeometry.trueCrossings(kernel.state.positions, loops: asset.rings))
            var records: [FrameRecord] = []
            var positionsByFrame: [[Vec2]] = []
            for frame in 0...60 {
                let result = frame == 0 ? nil : kernel.step(
                    dt: PrototypeDefaults.timeStep,
                    substeps: PrototypeDefaults.substeps,
                    iterations: PrototypeDefaults.iterations,
                    gravity: .zero,
                    ground: nil
                )
                let diagnostics = result?.diagnostics ?? kernel.currentDiagnostics()
                let positions = result?.positions ?? kernel.state.positions
                let velocities = result?.velocities ?? kernel.state.velocities
                let measurement = ProbeGeometry.measurement(current: positions, reference: asset.normal, velocities: velocities, masses: asset.masses, loops: asset.rings)
                let crossingSet = Set(measurement.trueCrossings)
                records.append(FrameRecord(
                    shape: shape,
                    scene: "normal-rest-counterfactual",
                    frame: frame,
                    timeSeconds: Double(frame) * PrototypeDefaults.timeStep,
                    fill: 0.5,
                    targetState: "normal",
                    actualNetAreaSquareMeters: diagnostics.actualNetArea,
                    areaGoalSquareMeters: diagnostics.areaGoal,
                    areaResidualSquareMeters: diagnostics.areaResidual,
                    constitutivePressureNewtonsPerMeter: diagnostics.constitutivePressure2D,
                    solverPressureNewtonsPerMeter: diagnostics.solverAreaPressure,
                    neckAxialLengthMeters: diagnostics.neck?.axialLength,
                    neckRootWidthMeters: diagnostics.neck?.rootWidth,
                    neckLipWidthMeters: diagnostics.neck?.tipWidth,
                    rigidRemovedDeformationRMSMeters: measurement.rigidRemovedRMSMeters,
                    grabFollowingErrorMeters: nil,
                    residualSpeedRMSMetersPerSecond: measurement.residualSpeedRMSMetersPerSecond,
                    initialTrueCrossings: initialCrossings.count,
                    trueCrossings: crossingSet.count,
                    newTrueCrossings: crossingSet.subtracting(initialCrossings).count,
                    maxEdgeStrain: diagnostics.maxEdgeStrain,
                    maxGroundPenetrationMeters: diagnostics.maxGroundPenetration,
                    stateFinite: diagnostics.isFinite,
                    ringOrientationValid: diagnostics.ringOrientationValid,
                    topologyValid: diagnostics.topologyValid,
                    substepsCompleted: diagnostics.substepsCompleted,
                    stepCostSeconds: result?.elapsedSeconds ?? 0,
                    substepCostSeconds: diagnostics.substepsCompleted > 0 ? (result?.elapsedSeconds ?? 0) / Double(diagnostics.substepsCompleted) : nil,
                    failure: result?.failure?.rawValue
                ))
                positionsByFrame.append(positions)
                if result?.failure != nil { break }
            }
            let first = records[0]
            let last = records[records.count - 1]
            let costs = records.compactMap(\.substepCostSeconds)
            let summary = NormalRestSummary(
                shape: shape,
                sourceCommit: sourceCommit,
                framesRequested: 60,
                framesRecorded: records.count,
                failure: records.compactMap(\.failure).first,
                firstFailureFrame: records.first(where: { $0.failure != nil })?.frame,
                initialTrueCrossings: first.initialTrueCrossings,
                peakNewTrueCrossings: records.map(\.newTrueCrossings).max() ?? 0,
                initialDeformationMeters: first.rigidRemovedDeformationRMSMeters,
                peakDeformationMeters: records.map(\.rigidRemovedDeformationRMSMeters).max() ?? 0,
                finalDeformationMeters: last.rigidRemovedDeformationRMSMeters,
                initialAreaResidualSquareMeters: first.areaResidualSquareMeters,
                finalAreaResidualSquareMeters: last.areaResidualSquareMeters,
                initialPressureNewtonsPerMeter: first.constitutivePressureNewtonsPerMeter,
                finalPressureNewtonsPerMeter: last.constitutivePressureNewtonsPerMeter,
                initialNeckAxisMeters: first.neckAxialLengthMeters,
                finalNeckAxisMeters: last.neckAxialLengthMeters,
                initialNeckRootWidthMeters: first.neckRootWidthMeters,
                finalNeckRootWidthMeters: last.neckRootWidthMeters,
                initialNeckLipWidthMeters: first.neckLipWidthMeters,
                finalNeckLipWidthMeters: last.neckLipWidthMeters,
                peakMaxEdgeStrain: records.map(\.maxEdgeStrain).max() ?? 0,
                medianCompletedSubstepCostSeconds: ProbeOutput.percentile(costs, fraction: 0.5),
                p99CompletedSubstepCostSeconds: ProbeOutput.percentile(costs, fraction: 0.99),
                interpretation: "只隔离膜与颈的distance restLength。knot、EA、B、alpha、转角、质量和积分预算不变；执行到末帧不构成产品验收。"
            )
            summaries.append(summary)
            try ProbeOutput.writeCSV(records, to: outputURL.appendingPathComponent("\(shape)-normal-rest.csv"))
            try ProbeOutput.writeJSON(summary, to: outputURL.appendingPathComponent("\(shape)-normal-rest-summary.json"))
            for index in Set([0, records.count - 1]).sorted() {
                try ProbeOutput.writeSVG(
                    positions: positionsByFrame[index],
                    loops: asset.rings,
                    asset: asset,
                    title: "\(shape) normal-rest counterfactual frame \(records[index].frame)",
                    grabVertex: nil,
                    to: outputURL.appendingPathComponent("\(shape)-normal-rest-f\(records[index].frame).svg")
                )
            }
            print("DIAGNOSTIC shape=\(shape) frames=\(records.count) failure=\(summary.failure ?? "none") crossings=\(summary.peakNewTrueCrossings) peakDeformationMM=\(summary.peakDeformationMeters * 1000)")
        }
        try ProbeOutput.writeJSON(summaries, to: outputURL.appendingPathComponent("summary.json"))
    }
}
