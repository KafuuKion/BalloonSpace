import Foundation

struct AnchoredDragInput: Codable {
    let shape: String
    let sourceCommit: String
    let anchorVertex: Int
    let anchorPositionMeters: [Double]
    let grabVertex: Int
    let grabPositionMeters: [Double]
    let dragDirection: [Double]
    let finalTargetMeters: [Double]
    let moveFrames: Int
    let holdFrames: Int
    let releaseFrames: Int
}

@main
enum LocalShapeAnchoredDragMain {
    static func main() throws {
        let args = CommandLine.arguments
        guard let assetsIndex = args.firstIndex(of: "--assets"), assetsIndex + 1 < args.count,
              let outputIndex = args.firstIndex(of: "--output"), outputIndex + 1 < args.count else {
            throw ProbeFailure.usage
        }
        let assetsURL = URL(fileURLWithPath: args[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: args[outputIndex + 1], isDirectory: true)
        let sourceCommit = args.firstIndex(of: "--commit").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "unrecorded"
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)

        let moveFrames = 30
        let holdFrames = 15
        let releaseFrames = 120
        let releaseStart = moveFrames + holdFrames
        var summaries: [SceneSummary] = []
        var inputs: [AnchoredDragInput] = []
        for shape in ["round", "treble"] {
            let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
            let grabVertex = asset.apexOppositeNozzle()
            let anchorVertex = asset.anchorOppositeGrab(grabVertex)
            let grabPosition = asset.normal[grabVertex]
            let anchorPosition = asset.normal[anchorVertex]
            let span = grabPosition - anchorPosition
            let spanLength = span.length
            guard spanLength > 0 else { throw ProbeFailure.scene("\(shape): anchor and grab vertices coincide") }
            let direction = Vec2(x: -span.y / spanLength, y: span.x / spanLength)
            let finalTarget = grabPosition + direction * 0.02
            let reference = try asset.makeLocalShapeReference()
            let run = try ProbeProgram.execute(
                asset: asset,
                scene: "anchored-drag-release",
                initialFrame: .normal,
                steps: moveFrames + holdFrames + releaseFrames,
                gravity: .zero,
                ground: nil,
                grabVertex: grabVertex,
                reference: reference,
                domain: .materialTriangles,
                fixedVertices: [anchorVertex]
            ) { frame, _ in
                if frame <= moveFrames {
                    let fraction = Double(frame) / Double(moveFrames)
                    return SceneControl(fill: 0.5, targetFrame: .normal, grab: GrabConstraint(vertex: grabVertex, target: grabPosition + direction * (0.02 * fraction)))
                }
                if frame <= releaseStart {
                    return SceneControl(fill: 0.5, targetFrame: .normal, grab: GrabConstraint(vertex: grabVertex, target: finalTarget))
                }
                return SceneControl(fill: 0.5, targetFrame: .normal, grab: nil)
            }
            let grabbed = run.records.filter { $0.frame <= releaseStart }
            let released = run.records.filter { $0.frame > releaseStart }
            let early = Array(released.prefix(30))
            let late = Array(released.suffix(30))
            let earlySpeed = mean(early.compactMap(\.boundaryResidualSpeedRMSMetersPerSecond))
            let lateSpeed = mean(late.compactMap(\.boundaryResidualSpeedRMSMetersPerSecond))
            let earlyDeformationPeak = early.compactMap(\.boundaryRigidRemovedDeformationRMSMeters).max()
            let lateDeformationPeak = late.compactMap(\.boundaryRigidRemovedDeformationRMSMeters).max()
            let releaseMeasured = released.count == releaseFrames
            let checks = [
                ProbeCheck(name: "grab-following-error", status: "measured", observed: grabbed.compactMap(\.grabFollowingErrorMeters).max(), threshold: nil, detects: "20mm缓慢拖拽期间抓点不能跟随目标", failureAction: "记录误差并检查抓取柔度，不调参数掩盖"),
                ProbeCheck(name: "peak-boundary-deformation", status: "measured", observed: run.records.compactMap(\.boundaryRigidRemovedDeformationRMSMeters).max(), threshold: nil, detects: "固定对侧时主体边界没有局部软弹形变", failureAction: "结合SVG与时序判断，不用抓点位移代替形变"),
                ProbeCheck(name: "release-early-boundary-speed", status: releaseMeasured ? "measured" : "not-measured", observed: releaseMeasured ? earlySpeed : nil, threshold: nil, detects: "松手后前0.25s边界形变速度", failureAction: "失败轨迹不解释衰减"),
                ProbeCheck(name: "release-late-boundary-speed", status: releaseMeasured ? "measured" : "not-measured", observed: releaseMeasured ? lateSpeed : nil, threshold: nil, detects: "松手后末0.25s边界形变速度", failureAction: "与前段速度比较，不要求逐帧单调"),
                ProbeCheck(name: "release-early-deformation-peak", status: releaseMeasured ? "measured" : "not-measured", observed: releaseMeasured ? earlyDeformationPeak : nil, threshold: nil, detects: "松手后前0.25s边界形变峰值", failureAction: "失败轨迹不解释峰值衰减"),
                ProbeCheck(name: "release-late-deformation-peak", status: releaseMeasured ? "measured" : "not-measured", observed: releaseMeasured ? lateDeformationPeak : nil, threshold: nil, detects: "松手后末0.25s边界形变峰值", failureAction: "与前段峰值比较并保留振荡事实")
            ]
            let summary = ProbeProgram.baseSummary(run: run, asset: asset, scene: "anchored-drag-release", additional: checks)
            try ProbeProgram.save(run: run, summary: summary, asset: asset, output: outputURL, svgFrames: [0, min(moveFrames, run.records.count - 1), min(releaseStart, run.records.count - 1), run.records.count - 1])
            summaries.append(summary)
            inputs.append(AnchoredDragInput(
                shape: shape,
                sourceCommit: sourceCommit,
                anchorVertex: anchorVertex,
                anchorPositionMeters: [anchorPosition.x, anchorPosition.y],
                grabVertex: grabVertex,
                grabPositionMeters: [grabPosition.x, grabPosition.y],
                dragDirection: [direction.x, direction.y],
                finalTargetMeters: [finalTarget.x, finalTarget.y],
                moveFrames: moveFrames,
                holdFrames: holdFrames,
                releaseFrames: releaseFrames
            ))
        }
        try ProbeOutput.writeJSON(inputs, to: outputURL.appendingPathComponent("inputs.json"))
        try ProbeOutput.writeJSON(summaries, to: outputURL.appendingPathComponent("summary.json"))
        let failed = summaries.filter { $0.status == "failed" }.count
        print("ANCHORED-DRAG scenes=\(summaries.count) failed=\(failed)")
        if failed > 0 { exit(1) }
    }

    private static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}
