import Foundation

@main
enum LocalShapePreflightMain {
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
            let reference = try asset.makeLocalShapeReference()
            let normal = try ProbeProgram.execute(
                asset: asset,
                scene: "preflight-static-normal",
                initialFrame: .normal,
                steps: 60,
                gravity: .zero,
                ground: nil,
                grabVertex: nil,
                reference: reference,
                domain: .materialTriangles
            ) { _, _ in SceneControl(fill: 0.5, targetFrame: .normal, grab: nil) }
            let normalSummary = ProbeProgram.baseSummary(run: normal, asset: asset, scene: "preflight-static-normal", additional: [
                ProbeCheck(name: "normal-contour-drift", status: "measured", observed: normal.records.map(\.boundaryRigidRemovedDeformationRMSMeters).compactMap { $0 }.max(), threshold: nil, detects: "normal无应力定义下边界仍发生轮廓漂移", failureAction: "若明显漂移则停止，不扩展场景")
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
                reference: reference,
                domain: .materialTriangles
            ) { frame, _ in
                SceneControl(fill: 0.5 + 0.1 * Double(frame) / 30.0, targetFrame: .normal, grab: nil)
            }
            let inflationSummary = ProbeProgram.baseSummary(run: inflation, asset: asset, scene: "preflight-inflation-prefix", additional: [
                ProbeCheck(name: "inflation-prefix-boundary-change", status: "measured", observed: inflation.records.map(\.boundaryRigidRemovedDeformationRMSMeters).compactMap { $0 }.max(), threshold: nil, detects: "增压前段边界相对normal连续改变的幅度", failureAction: "结合连续预期形态、neck趋势与图像判断，不把正确膨胀直接判坏")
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
