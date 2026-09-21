import Foundation

struct ExactAreaContactDiagnosis: Codable {
    let sourceCommit: String
    let stopReason: String
    let records: [FactorFailureDiagnostic]
}

@main
enum ExactDiagnosticMain {
    static func main() throws {
        let decoder = JSONDecoder()
        let coordinates = try decoder.decode(
            [[Double]].self,
            from: Data(contentsOf: URL(fileURLWithPath: "/private/tmp/balloon-v2-area-contact-diagnosis/frame9-positions.json"))
        )
        let positions = coordinates.map { Vec2(x: $0[0], y: $0[1]) }
        let root = URL(fileURLWithPath: "~/Documents/Dev/BalloonSpace", isDirectory: true)
        let asset = try AssetAdapter.load(root.appendingPathComponent("Resources/meshes/notes.balloonmesh"))
        let reference = try asset.makeSharedInflationReference()
        var state = asset.makeMaterialState(frame: .normal)
        state.positions = positions
        state.previousPositions = positions
        state.velocities = Array(repeating: .zero, count: positions.count)
        for vertex in [84, 83] { state.inverseMasses[vertex] = 0.0 }
        var kernel = try Kernel(state: state, reference: reference)
        kernel.setFill(0.5)
        kernel.setGrab(GrabConstraint(vertex: 41, target: Vec2(x: 0.27141200106018726, y: -0.3858517129145032)))
        FactorFailureRecorder.reset()
        let result = try kernel.stepGlobalMaterialExperiment(
            dt: 1.0 / 120.0,
            substeps: 2,
            gravity: .zero,
            areaCoupling: .sharedCavity,
            selfContact: .areaWeightedBarrier,
            shapeEnergy: .compressionResistant
        )
        let report = ExactAreaContactDiagnosis(
            sourceCommit: "a06cacd7890e6213b9a9825dcf3a207cf9969cb7",
            stopReason: result.stopReason.rawValue,
            records: FactorFailureRecorder.snapshot()
        )
        try ProbeOutput.writeJSON(report, to: URL(fileURLWithPath: "/private/tmp/balloon-v2-area-contact-diagnosis/exact-results.json"))
        print("AREA-CONTACT-DIAG stop=\(report.stopReason) records=\(report.records.count)")
    }
}
