import Foundation

@main
enum CandidatePreflightMain {
    static func main() throws {
        let args = CommandLine.arguments
        guard let assetsIndex = args.firstIndex(of: "--assets"), assetsIndex + 1 < args.count,
              let outputIndex = args.firstIndex(of: "--output"), outputIndex + 1 < args.count else {
            throw ProbeFailure.usage
        }
        let assetsURL = URL(fileURLWithPath: args[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: args[outputIndex + 1], isDirectory: true)
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        var summaries: [SceneSummary] = []
        for shape in ["round", "treble"] {
            let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
            let reference = asset.makeNormalSlackReferenceShape()
            let normal = try ProbeProgram.execute(
                asset: asset,
                scene: "preflight-static-normal",
                initialFrame: .normal,
                steps: 60,
                gravity: .zero,
                ground: nil,
                grabVertex: nil,
                reference: reference
            ) { _, _ in SceneControl(fill: 0.5, targetFrame: .normal, grab: nil) }
            let normalSummary = ProbeProgram.baseSummary(run: normal, asset: asset, scene: "preflight-static-normal", additional: [
                ProbeCheck(name: "normal-contour-drift", status: "measured", observed: normal.records.map(\.rigidRemovedDeformationRMSMeters).max(), threshold: nil, detects: "normal无应力定义下仍发生轮廓漂移", failureAction: "若明显漂移则停止，不扩展场景")
            ])
            try ProbeProgram.save(run: normal, summary: normalSummary, asset: asset, output: outputURL, svgFrames: [0, normal.records.count - 1])
            summaries.append(normalSummary)

            let inflation = try ProbeProgram.execute(
                asset: asset,
                scene: "preflight-inflation-prefix",
                initialFrame: .normal,
                steps: 30,
                gravity: .zero,
                ground: nil,
                grabVertex: nil,
                reference: reference
            ) { frame, _ in
                SceneControl(fill: 0.5 + 0.1 * Double(frame) / 30.0, targetFrame: .normal, grab: nil)
            }
            let inflationSummary = ProbeProgram.baseSummary(run: inflation, asset: asset, scene: "preflight-inflation-prefix", additional: [
                ProbeCheck(name: "inflation-prefix-contour-drift", status: "measured", observed: inflation.records.map(\.rigidRemovedDeformationRMSMeters).max(), threshold: nil, detects: "从normal增加20%区间气量的前段发生轮廓漂移", failureAction: "若拓扑失败则保留首个失败并停止，不延长")
            ])
            try ProbeProgram.save(run: inflation, summary: inflationSummary, asset: asset, output: outputURL, svgFrames: [0, inflation.records.count - 1])
            summaries.append(inflationSummary)
        }
        try ProbeOutput.writeJSON(summaries, to: outputURL.appendingPathComponent("summary.json"))
        let failed = summaries.filter { $0.status == "failed" }.count
        print("PREFLIGHT scenes=\(summaries.count) failed=\(failed)")
        if failed > 0 { exit(1) }
    }
}
