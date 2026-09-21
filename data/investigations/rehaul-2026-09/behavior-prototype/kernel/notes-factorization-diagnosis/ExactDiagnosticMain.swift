import Foundation

struct ExactFactorDiagnosis: Codable {
    let sourceGapMeters: Double
    let stopReason: String
    let shearModulusMu2D: Double
    let barrierEnergyCoefficientMuDHatSquaredJoules: Double
    let maximumContactVertexNormalAreaShareSquareMeters: Double
    let maximumContactVertexMuAreaEnergyCoefficientJoules: Double
    let records: [FactorFailureDiagnostic]
}

@main
enum ExactDiagnosticMain {
    static func main() throws {
        let decoder = JSONDecoder()
        let coordinates = try decoder.decode([[Double]].self, from: Data(contentsOf: URL(fileURLWithPath: "/private/tmp/balloon-v2-factor-diagnosis/exact-positions.json")))
        let positions = coordinates.map { Vec2(x: $0[0], y: $0[1]) }
        let root = URL(fileURLWithPath: "~/Documents/Dev/BalloonSpace", isDirectory: true)
        let asset = try AssetAdapter.load(root.appendingPathComponent("Resources/meshes/notes.balloonmesh"))
        let reference = try asset.makeSharedInflationReference()
        let nearHead = Array(77...91)
        let farHead = Array(27...41)
        let nearCenter = nearHead.map { asset.normal[$0] }.reduce(.zero, +) / Double(nearHead.count)
        let grabVertex = farHead.max { (asset.normal[$0] - nearCenter).length < (asset.normal[$1] - nearCenter).length }!
        let supportVertex = nearHead.min { asset.normal[$0].x < asset.normal[$1].x }!
        let supportNeighbor = [((supportVertex - 1) + asset.raw.vertexCount) % asset.raw.vertexCount, (supportVertex + 1) % asset.raw.vertexCount]
            .filter { nearHead.contains($0) }
            .min { (asset.normal[supportVertex] - asset.normal[$0]).length < (asset.normal[supportVertex] - asset.normal[$1]).length }!
        var state = asset.makeMaterialState(frame: .normal)
        state.positions = positions
        state.previousPositions = positions
        state.velocities = Array(repeating: .zero, count: positions.count)
        for vertex in [supportVertex, supportNeighbor] { state.inverseMasses[vertex] = 0.0 }
        var kernel = try Kernel(state: state, reference: reference)
        let grabStart = asset.normal[grabVertex]
        let direction = (nearCenter - grabStart) / (nearCenter - grabStart).length
        kernel.setFill(0.5)
        kernel.setGrab(GrabConstraint(vertex: grabVertex, target: grabStart + direction * (0.2 * 5.0 / 24.0)))
        FactorFailureRecorder.reset()
        let result = try kernel.stepGlobalMaterialExperiment(
            dt: 1.0 / 120.0,
            substeps: 2,
            gravity: .zero,
            areaCoupling: .sharedCavity,
            selfContact: .barrier,
            shapeEnergy: .compressionResistant
        )
        let records = FactorFailureRecorder.snapshot()
        let maximumRecord = records.max { $0.maximumContactSecondDerivative < $1.maximumContactSecondDerivative }!
        let vertex = maximumRecord.maximumContactVertex
        let areaShare = asset.materialTriangles.reduce(0.0) { partial, triangle in
            triangle.contains(vertex) ? partial + abs(Geometry.signedArea(positions: asset.materialNormal, indices: triangle)) / 3.0 : partial
        }
        let mu = reference.triangleConstraints.first!.shearModulusMu2D
        let report = ExactFactorDiagnosis(
            sourceGapMeters: 6.460985911731963e-14,
            stopReason: result.stopReason.rawValue,
            shearModulusMu2D: mu,
            barrierEnergyCoefficientMuDHatSquaredJoules: mu * SelfContactBarrier.activationDistance * SelfContactBarrier.activationDistance,
            maximumContactVertexNormalAreaShareSquareMeters: areaShare,
            maximumContactVertexMuAreaEnergyCoefficientJoules: mu * areaShare,
            records: records
        )
        try ProbeOutput.writeJSON(report, to: URL(fileURLWithPath: "/private/tmp/balloon-v2-factor-diagnosis/exact-results.json"))
        print("EXACT-DIAG stop=\(result.stopReason.rawValue) records=\(records.count)")
    }
}
