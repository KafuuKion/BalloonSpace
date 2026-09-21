import Foundation

struct CrossingReplayEdgePair: Codable {
    let edgeA: [Int]
    let edgeB: [Int]
}

struct CrossingReplayFrame: Codable {
    let frame: Int
    let fill: Double
    let stopReason: String
    let failure: String?
    let completedSubsteps: Int
    let areaGoalSquareMeters: Double
    let actualNetAreaSquareMeters: Double
    let areaResidualSquareMeters: Double
    let constitutivePressureNewtonsPerMeter: Double
    let trueCrossings: [CrossingReplayEdgePair]
    let invertedTriangles: Int
    let minimumDeterminantFRelativeToCurrentX: Double
    let boundaryRigidRemovedDeformationFromCurrentXMeters: Double
    let neckRootWidthMeters: Double?
    let neckAxialLengthMeters: Double?
    let neckLipWidthMeters: Double?
    let elapsedSeconds: Double
    let positionsMeters: [[Double]]
}

struct CrossingReplayReport: Codable {
    let date: String
    let sourceCommit: String
    let purpose: String
    let shape: String
    let outerLoopIndices: [Int]
    let holeLoopIndices: [Int]
    let nozzleVertices: [Int]
    let knotVertices: [Int]
    let frames: [CrossingReplayFrame]
}

@main
enum SharedCavityCrossingReplayMain {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            throw ProbeFailure.usage
        }
        let asset = try AssetAdapter.load(URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true).appendingPathComponent("treble.balloonmesh"))
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let commit = arguments.firstIndex(of: "--commit").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "unrecorded"
        let reference = try asset.makeSharedInflationReference()
        let inflationGeometry = reference.inflationReferenceGeometry!
        var kernel = try Kernel(state: asset.makeMaterialState(frame: .deflated), reference: reference)
        var frames: [CrossingReplayFrame] = []
        for frame in 1...2 {
            let fill = 0.5 * Double(frame) / 60.0
            kernel.setFill(fill)
            let result = try kernel.stepGlobalMaterialExperiment(
                dt: 1.0 / 120.0,
                substeps: 2,
                gravity: .zero,
                ground: nil,
                areaCoupling: .sharedCavity
            )
            let currentX = inflationGeometry.positions(at: fill)
            let boundaryPositions = Array(result.positions.prefix(asset.raw.vertexCount))
            let crossings = ProbeGeometry.trueCrossings(result.positions, loops: asset.rings).map {
                CrossingReplayEdgePair(edgeA: [$0.edgeA0, $0.edgeA1], edgeB: [$0.edgeB0, $0.edgeB1])
            }
            let triangles = ProbeGeometry.triangleMeasurement(current: result.positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
            let minF = reference.triangleConstraints.map {
                $0.evaluate(positions: result.positions, metric: $0.metric(referencePositions: currentX)).determinantF
            }.min() ?? .nan
            frames.append(CrossingReplayFrame(
                frame: frame,
                fill: fill,
                stopReason: result.stopReason.rawValue,
                failure: result.failure?.rawValue,
                completedSubsteps: result.diagnostics.substepsCompleted,
                areaGoalSquareMeters: result.diagnostics.areaGoal,
                actualNetAreaSquareMeters: result.diagnostics.actualNetArea,
                areaResidualSquareMeters: result.diagnostics.areaResidual,
                constitutivePressureNewtonsPerMeter: result.diagnostics.constitutivePressure2D,
                trueCrossings: crossings,
                invertedTriangles: triangles.invertedCount,
                minimumDeterminantFRelativeToCurrentX: minF,
                boundaryRigidRemovedDeformationFromCurrentXMeters: ProbeGeometry.rigidRemovedRMS(
                    current: boundaryPositions,
                    reference: Array(currentX.prefix(asset.raw.vertexCount)),
                    masses: asset.masses
                ),
                neckRootWidthMeters: result.diagnostics.neck?.rootWidth,
                neckAxialLengthMeters: result.diagnostics.neck?.axialLength,
                neckLipWidthMeters: result.diagnostics.neck?.tipWidth,
                elapsedSeconds: result.elapsedSeconds,
                positionsMeters: result.positions.map { [$0.x, $0.y] }
            ))
        }
        let report = CrossingReplayReport(
            date: "2026-09-21",
            sourceCommit: commit,
            purpose: "authorized replay of treble sharedCavity frames 1-2 to persist the accepted predecessor and first invalid frame; this is not the original process instance",
            shape: asset.shape,
            outerLoopIndices: asset.rings.first { $0.kind == "outer" }!.indices,
            holeLoopIndices: asset.rings.first { $0.kind == "hole" }!.indices,
            nozzleVertices: asset.raw.nozzle.vertices,
            knotVertices: asset.raw.nozzle.knot,
            frames: frames
        )
        try ProbeOutput.writeJSON(report, to: outputURL)
        for frame in frames {
            print("REPLAY frame=\(frame.frame) stop=\(frame.stopReason) failure=\(frame.failure ?? "none") crossings=\(frame.trueCrossings.map { [$0.edgeA, $0.edgeB] }) areaResidual=\(frame.areaResidualSquareMeters) minF=\(frame.minimumDeterminantFRelativeToCurrentX)")
        }
    }
}
