import Foundation

struct CoupledTwoAnchorInput: Codable {
    let shape: String
    let sourceCommit: String
    let anchorVertices: [Int]
    let anchorPositionsMeters: [[Double]]
    let grabVertex: Int
    let grabPositionMeters: [Double]
    let dragDirection: [Double]
    let finalTargetMeters: [Double]
}

@main
enum CoupledTwoAnchorDragMain {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            throw ProbeFailure.usage
        }
        let assetsURL = URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1], isDirectory: true)
        let commit = arguments.firstIndex(of: "--commit").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "unrecorded"
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        var inputs: [CoupledTwoAnchorInput] = []
        for shape in ["round", "treble"] {
            let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
            let moveFrames = 30
            let holdFrames = 15
            let releaseFrames = 120
            let releaseStart = moveFrames + holdFrames
            let grabVertex = asset.apexOppositeNozzle()
            let anchors = CoupledExpandedMain.twoPointAnchor(asset: asset, grabVertex: grabVertex)
            let grabPosition = asset.normal[grabVertex]
            let span = grabPosition - asset.normal[anchors[0]]
            let direction = Vec2(x: -span.y / span.length, y: span.x / span.length)
            let finalTarget = grabPosition + direction * 0.02
            let scene = "anchored-drag-release"
            let run = try CoupledExpandedMain.execute(
                asset: asset,
                scene: scene,
                initialFrame: .normal,
                steps: moveFrames + holdFrames + releaseFrames,
                fixedVertices: anchors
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
            let summary = CoupledExpandedMain.summarize(asset: asset, scene: scene, run: run, releaseStart: releaseStart)
            try CoupledExpandedMain.save(
                asset: asset,
                scene: scene,
                run: run,
                summary: summary,
                output: outputURL,
                svgFrames: [0, min(moveFrames, run.frames.count - 1), min(releaseStart, run.frames.count - 1), run.frames.count - 1]
            )
            inputs.append(CoupledTwoAnchorInput(
                shape: shape,
                sourceCommit: commit,
                anchorVertices: anchors,
                anchorPositionsMeters: anchors.map { [asset.normal[$0].x, asset.normal[$0].y] },
                grabVertex: grabVertex,
                grabPositionMeters: [grabPosition.x, grabPosition.y],
                dragDirection: [direction.x, direction.y],
                finalTargetMeters: [finalTarget.x, finalTarget.y]
            ))
        }
        try ProbeOutput.writeJSON(inputs, to: outputURL.appendingPathComponent("two-anchor-drag-inputs.json"))
    }
}
