import Foundation

struct FirstBadStageReport: Codable {
    let date: String
    let sourceCommit: String
    let shape: String
    let fill: Double
    let trace: LocalAreaFirstBad?
}

@main
enum FirstBadStageMain {
    static func main() throws {
        let args = CommandLine.arguments
        guard let assetsIndex = args.firstIndex(of: "--assets"), assetsIndex + 1 < args.count,
              let outputIndex = args.firstIndex(of: "--output"), outputIndex + 1 < args.count else {
            throw AssetAdapterError.invalid("usage: first-bad-stage --assets <Resources/meshes> --output <directory> [--commit <revision>]")
        }
        let assetsURL = URL(fileURLWithPath: args[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: args[outputIndex + 1], isDirectory: true)
        let sourceCommit = args.firstIndex(of: "--commit").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "unrecorded"
        let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("treble.balloonmesh"))
        let reference = try asset.makeLocalInflationReference()
        var kernel = try Kernel(state: asset.makeMaterialState(frame: .deflated), reference: reference)
        let fill = 0.5 / 60.0
        kernel.setFill(fill)
        let trace = kernel.diagnoseFirstBadLocalAreaStep(
            dt: PrototypeDefaults.timeStep,
            substeps: PrototypeDefaults.substeps,
            iterations: PrototypeDefaults.iterations,
            gravity: .zero
        )
        let report = FirstBadStageReport(date: "2026-09-21", sourceCommit: sourceCommit, shape: "treble", fill: fill, trace: trace)
        try ProbeOutput.writeJSON(report, to: outputURL.appendingPathComponent("treble-first-bad-stage.json"))
        if let trace {
            print("FIRST_BAD stage=\(trace.stage) substep=\(trace.substep) iteration=\(trace.iteration) areaConstraint=\(trace.drivingAreaConstraint.map(String.init) ?? "none") vertices=\(trace.drivingVertices ?? []) minDetF=\(trace.minimumDeterminantF) minTriangle=\(trace.minimumDeterminantTriangle) crossings=\(trace.boundaryProperCrossings)")
        } else {
            print("FIRST_BAD none")
        }
    }
}
