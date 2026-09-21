import Foundation

struct SharedCavityFirst3Frame: Codable {
    let mode: String
    let shape: String
    let frame: Int
    let fill: Double
    let stopReason: String
    let failure: String?
    let completedSubsteps: Int
    let areaGoalSquareMeters: Double
    let actualNetAreaSquareMeters: Double
    let areaResidualSquareMeters: Double
    let constitutivePressureNewtonsPerMeter: Double
    let pressureMeaning: String
    let trueCrossings: Int
    let invertedTriangles: Int
    let minimumDeterminantFRelativeToCurrentX: Double
    let boundaryRigidRemovedDeformationFromCurrentXMeters: Double
    let neckRootWidthMeters: Double?
    let neckAxialLengthMeters: Double?
    let neckLipWidthMeters: Double?
    let solverAreaPressureAvailable: Bool
    let elapsedSeconds: Double
}

struct SharedCavityFirst3Report: Codable {
    let date: String
    let sourceCommit: String
    let budget: [String: Double]
    let rows: [SharedCavityFirst3Frame]
    let neckPressureGateStatus: String
}

@main
enum SharedCavityFirst3Main {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            throw ProbeFailure.usage
        }
        let assetsURL = URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let commit = arguments.firstIndex(of: "--commit").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "unrecorded"
        var rows: [SharedCavityFirst3Frame] = []
        let modes: [(String, GlobalMaterialAreaCoupling)] = [("localCells", .localCells), ("sharedCavity", .sharedCavity)]
        for shape in ["round", "treble"] {
            let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
            for (modeName, coupling) in modes {
                let reference = try asset.makeSharedInflationReference()
                let inflationGeometry = reference.inflationReferenceGeometry!
                var kernel = try Kernel(state: asset.makeMaterialState(frame: .deflated), reference: reference)
                for frame in 1...3 {
                    let fill = 0.5 * Double(frame) / 60.0
                    kernel.setFill(fill)
                    let result = try kernel.stepGlobalMaterialExperiment(
                        dt: 1.0 / 120.0,
                        substeps: 2,
                        gravity: .zero,
                        ground: nil,
                        areaCoupling: coupling
                    )
                    let currentX = inflationGeometry.positions(at: fill)
                    let boundaryPositions = Array(result.positions.prefix(asset.raw.vertexCount))
                    let boundaryCurrentX = Array(currentX.prefix(asset.raw.vertexCount))
                    let determinant = reference.triangleConstraints.map {
                        $0.evaluate(positions: result.positions, metric: $0.metric(referencePositions: currentX)).determinantF
                    }.min() ?? .nan
                    let triangleMeasurement = ProbeGeometry.triangleMeasurement(current: result.positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
                    let crossings = ProbeGeometry.trueCrossings(result.positions, loops: asset.rings).count
                    rows.append(SharedCavityFirst3Frame(
                        mode: modeName,
                        shape: shape,
                        frame: frame,
                        fill: fill,
                        stopReason: result.stopReason.rawValue,
                        failure: result.failure?.rawValue,
                        completedSubsteps: result.diagnostics.substepsCompleted,
                        areaGoalSquareMeters: result.diagnostics.areaGoal,
                        actualNetAreaSquareMeters: result.diagnostics.actualNetArea,
                        areaResidualSquareMeters: result.diagnostics.areaResidual,
                        constitutivePressureNewtonsPerMeter: result.diagnostics.constitutivePressure2D,
                        pressureMeaning: modeName == "sharedCavity" ? "full-cavity pressure (A_goal-A)/alphaA" : "aggregate residual diagnostic; local cell stresses are not a shared gas pressure",
                        trueCrossings: crossings,
                        invertedTriangles: triangleMeasurement.invertedCount,
                        minimumDeterminantFRelativeToCurrentX: determinant,
                        boundaryRigidRemovedDeformationFromCurrentXMeters: ProbeGeometry.rigidRemovedRMS(current: boundaryPositions, reference: boundaryCurrentX, masses: asset.masses),
                        neckRootWidthMeters: result.diagnostics.neck?.rootWidth,
                        neckAxialLengthMeters: result.diagnostics.neck?.axialLength,
                        neckLipWidthMeters: result.diagnostics.neck?.tipWidth,
                        solverAreaPressureAvailable: result.solverAreaPressureAvailable,
                        elapsedSeconds: result.elapsedSeconds
                    ))
                    let allowed = result.stopReason == .completed || result.stopReason == .converged
                    if result.failure != nil || !allowed || crossings > 0 || triangleMeasurement.invertedCount > 0 { break }
                }
            }
        }
        let report = SharedCavityFirst3Report(
            date: "2026-09-21",
            sourceCommit: commit,
            budget: ["dtSeconds": 1.0 / 120.0, "substeps": 2, "outerIterationsPerSubstep": 8],
            rows: rows,
            neckPressureGateStatus: "not-satisfied: fill-dependent reference geometry directly changes the neck reference metric"
        )
        try ProbeOutput.writeJSON(report, to: outputURL)
        for row in rows where row.frame == 3 || row.failure != nil || row.trueCrossings > 0 || row.invertedTriangles > 0 {
            print("FIRST3 mode=\(row.mode) shape=\(row.shape) frame=\(row.frame) stop=\(row.stopReason) failure=\(row.failure ?? "none") areaResidual=\(row.areaResidualSquareMeters) p=\(row.constitutivePressureNewtonsPerMeter) minF=\(row.minimumDeterminantFRelativeToCurrentX) crossings=\(row.trueCrossings) inverted=\(row.invertedTriangles) elapsed=\(row.elapsedSeconds)")
        }
    }
}
