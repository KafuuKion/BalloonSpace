import Foundation

struct FactorDiagnosisReport: Codable {
    let date: String
    let frame: Int
    let stopReason: String
    let failure: String?
    let minimumBoundaryGapMeters: Double
    let minimumDeterminantF: Double
    let grabErrorMeters: Double
    let grabReactionForceNewtons: Double
    let shearModulusMu2D: Double
    let barrierEnergyCoefficientMuDHatSquaredJoules: Double
    let maximumContactVertexNormalAreaShareSquareMeters: Double
    let maximumContactVertexMuAreaEnergyCoefficientJoules: Double
    let records: [FactorFailureDiagnostic]
}

@main
enum DiagnosticMain {
    static func main() throws {
        let root = URL(fileURLWithPath: "~/Documents/Dev/BalloonSpace", isDirectory: true)
        let asset = try AssetAdapter.load(root.appendingPathComponent("Resources/meshes/notes.balloonmesh"))
        let reference = try asset.makeSharedInflationReference()
        let nearHead = Array(77...91)
        let farHead = Array(27...41)
        let nearCenter = mean(nearHead.map { asset.normal[$0] })
        let grabVertex = farHead.max { (asset.normal[$0] - nearCenter).length < (asset.normal[$1] - nearCenter).length }!
        let supportVertex = nearHead.min { asset.normal[$0].x < asset.normal[$1].x }!
        let supportNeighbor = [((supportVertex - 1) + asset.raw.vertexCount) % asset.raw.vertexCount, (supportVertex + 1) % asset.raw.vertexCount]
            .filter { nearHead.contains($0) }
            .min { (asset.normal[supportVertex] - asset.normal[$0]).length < (asset.normal[supportVertex] - asset.normal[$1]).length }!
        var state = asset.makeMaterialState(frame: .normal)
        for vertex in [supportVertex, supportNeighbor] { state.inverseMasses[vertex] = 0.0 }
        var kernel = try Kernel(state: state, reference: reference)
        let grabStart = asset.normal[grabVertex]
        let direction = (nearCenter - grabStart) / (nearCenter - grabStart).length
        var lastResult: GlobalMaterialStepResult?
        for frame in 1...5 {
            kernel.setFill(0.5)
            let target = grabStart + direction * (0.2 * Double(frame) / 24.0)
            kernel.setGrab(GrabConstraint(vertex: grabVertex, target: target))
            if frame == 5 { FactorFailureRecorder.reset() }
            lastResult = try kernel.stepGlobalMaterialExperiment(
                dt: 1.0 / 120.0,
                substeps: 2,
                gravity: .zero,
                ground: nil,
                areaCoupling: .sharedCavity,
                selfContact: .barrier,
                shapeEnergy: .compressionResistant
            )
            print("DIAG-FRAME frame=\(frame) stop=\(lastResult!.stopReason.rawValue) failure=\(lastResult!.failure?.rawValue ?? "none")")
        }
        let result = lastResult!
        let records = FactorFailureRecorder.snapshot()
        let maximumRecord = records.max { $0.maximumContactSecondDerivative < $1.maximumContactSecondDerivative }!
        let contactVertex = maximumRecord.maximumContactVertex
        let areaShare = asset.materialTriangles.reduce(0.0) { partial, triangle in
            guard triangle.contains(contactVertex) else { return partial }
            return partial + abs(Geometry.signedArea(positions: asset.materialNormal, indices: triangle)) / 3.0
        }
        let mu = reference.triangleConstraints.first!.shearModulusMu2D
        let target = grabStart + direction * (0.2 * 5.0 / 24.0)
        let grabError = (result.positions[grabVertex] - target).length
        let report = FactorDiagnosisReport(
            date: "2026-09-21",
            frame: 5,
            stopReason: result.stopReason.rawValue,
            failure: result.failure?.rawValue,
            minimumBoundaryGapMeters: minimumBoundaryGap(positions: result.positions, loops: asset.rings),
            minimumDeterminantF: reference.triangleConstraints.map { $0.evaluate(positions: result.positions, referencePositions: reference.inflationReferenceGeometry!.positions(at: 0.5)).determinantF }.min()!,
            grabErrorMeters: grabError,
            grabReactionForceNewtons: grabError / PrototypeDefaults.grabCompliance,
            shearModulusMu2D: mu,
            barrierEnergyCoefficientMuDHatSquaredJoules: mu * SelfContactBarrier.activationDistance * SelfContactBarrier.activationDistance,
            maximumContactVertexNormalAreaShareSquareMeters: areaShare,
            maximumContactVertexMuAreaEnergyCoefficientJoules: mu * areaShare,
            records: records
        )
        let output = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1]) : URL(fileURLWithPath: "/private/tmp/balloon-v2-factor-diagnosis/results.json")
        try ProbeOutput.writeJSON(report, to: output)
    }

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
        if Geometry.segmentsIntersect(a, b, c, d) { return 0.0 }
        return min(pointSegmentDistance(a, c, d), pointSegmentDistance(b, c, d), pointSegmentDistance(c, a, b), pointSegmentDistance(d, a, b))
    }

    static func pointSegmentDistance(_ point: Vec2, _ a: Vec2, _ b: Vec2) -> Double {
        let edge = b - a
        let parameter = min(max(Vec2.dot(point - a, edge) / edge.lengthSquared, 0.0), 1.0)
        return (point - (a + edge * parameter)).length
    }
}
