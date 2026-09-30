import Foundation
import BalloonCore
import BalloonWorld2

// Standalone diagnostic. Reuse built product module objects; never add to Tests.
// Usage: probe <repository> <shape> <speed m/s> <frames> <output.ndjson> <free|pin> [rotation degrees] [dt seconds]
@main enum WindowContactProbe {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count >= 6, let speed = Double(args[3]), let count = Int(args[4]) else { fatalError("arguments") }
        var asset = try BalloonMeshAsset.load(Data(contentsOf: URL(fileURLWithPath: args[1] + "/Resources/meshes/" + args[2] + ".balloonmesh")))
        let pinned = args.count > 6 && args[6] == "pin"
        let degrees = args.count > 7 ? Double(args[7])! : 0
        let dt = args.count > 8 ? Double(args[8])! : 1.0 / 240
        let cornerCase = args.count > 9 && args[9] == "corner"
        let tangentSpeed = args.count > 10 ? Double(args[10])! : 0
        let grounded = args.count > 11 && args[11] == "ground"
        let holdFrames = args.count > 12 ? Int(args[12])! : 0
        let angle = degrees * Double.pi / 180
        func rotate(_ p: Vector2) -> Vector2 { .init(x: cos(angle) * p.x - sin(angle) * p.y, y: sin(angle) * p.x + cos(angle) * p.y) }
        // A rigid change of reference orientation preserves rest lengths, areas, masses and constitutive parameters.
        asset.keyframes.deflated = asset.keyframes.deflated.map(rotate)
        asset.keyframes.standard = asset.keyframes.standard.map(rotate)
        asset.keyframes.max = asset.keyframes.max.map(rotate)
        asset.interior.interiorPoints = asset.interior.interiorPoints.map(rotate)
        asset.nozzle.axis = rotate(asset.nozzle.axis)
        var settings = PhysicsSettings()
        settings.gravity = grounded ? 9.80665 : 0
        settings.softness = 50
        settings.windowFrictionSlider = 60
        settings.balloonFrictionSlider = 80
        settings.retreatCoverageThreshold = 0.9055160522460938
        settings.maxSqueezeSlider = 26.79215835157711
        settings.maxAreaDeficitSlider = 29.19254658385093
        settings.retreatBehindEnabled = false
        settings.retreatFrontEnabled = false
        let bare = try World2FixedScene(bodies: [.init(id: 1, asset: asset, retreatDisabled: true)], settings: settings)
        let originalBoundary = bare.snapshot().bodies[0].boundaryPositions
        let offset = grounded ? Vector2(x: 0, y: 0.005 - originalBoundary.map(\.y).min()!) : .zero
        let boundary = originalBoundary.map { $0 + offset }
        let left = boundary.map(\.x).min()!, right = boundary.map(\.x).max()!, top = boundary.map(\.y).max()!
        let windowRight = cornerCase ? bare.snapshot().bodies[0].massCentroid.x : right + 0.2
        let initial = BoardRect(x: left - 0.2, y: top + 0.002, width: windowRight - left + 0.2, height: 0.3)
        let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9, activationLength: 0.001, bindDuration: 1, pinDampingRatio: 0.9)
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: asset, offset: offset, retreatDisabled: true)], settings: settings, obstacles: ObstacleSnapshot(windows: [.init(id: 20, frame: initial)]), connectionTuning: tuning, automaticSeedDeferralEnabled: false, ground: grounded ? Ground(y: 0) : nil)
        if pinned {
            let anchor = scene.snapshot().bodies[0].boundaryPositions.min { $0.y < $1.y }!
            _ = try scene.step(realElapsed: 0, commands: [.pin(id: 1, worldPoint: anchor)])
        }
        let path = args[5]
        FileManager.default.createFile(atPath: path, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
        defer { try? handle.close() }
        func write(_ value: [String: Any]) throws {
            var data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
            data.append(10)
            try handle.write(contentsOf: data)
            try handle.synchronize()
        }
        try write(["kind": "header", "shape": args[2], "speed": speed, "tangentSpeed": tangentSpeed, "cornerCase": cornerCase, "ground": grounded, "gravity": settings.gravity, "holdFrames": holdFrames, "dt": dt, "rotationDegrees": degrees, "frames": count, "pin": pinned, "started": ISO8601DateFormatter().string(from: Date()), "initialBoundary": boundary.map { [$0.x, $0.y] }, "initialWindow": [initial.minX, initial.minY, initial.width, initial.height]])
        var previous = initial
        for i in 1...(count + holdFrames) {
            let current = BoardRect(x: initial.minX + Double(min(i, count)) * tangentSpeed * dt, y: initial.minY - Double(min(i, count)) * speed * dt, width: initial.width, height: initial.height)
            let started = Date()
            do {
                let frame = try scene.step(realElapsed: dt, obstacles: ObstacleSnapshot(windows: [.init(id: 20, frame: current, previousFrame: previous)]))
                let body = frame.bodies[0]
                // 1mm is a reported sampling band, not a physics acceptance threshold.
                let near = body.boundaryPositions.filter { abs($0.y - current.minY) <= 0.001 && $0.x >= current.minX && $0.x <= current.maxX }
                let width = near.isEmpty ? 0 : near.map(\.x).max()! - near.map(\.x).min()!
                try write(["kind": "frame", "frame": i, "worldTime": frame.worldTime, "dateWallSeconds": Date().timeIntervalSince(started), "windowBottom": current.minY, "boundary": body.boundaryPositions.map { [$0.x, $0.y] }, "centroid": [body.massCentroid.x, body.massCentroid.y], "nearCount1mm": near.count, "nearWidth1mm": width, "maxBoundaryY": body.boundaryPositions.map(\.y).max()!, "windowPairReading": frame.windowPairReading, "admittedWindows": frame.admittedWindowCount, "splitCount": frame.splitCount, "segments": frame.committedSegments, "frozenIslands": frame.frozenIslandCount, "consecutiveFreeze": frame.finalConsecutiveFreezeCount, "deferrals": frame.windowAdmittedToDeferredTransitions, "contactNormals": body.contactNormals.map { [$0.normal.x, $0.normal.y] }, "contactDetails": body.contactNormals.map { ["vertex": $0.vertex, "normal": [$0.normal.x, $0.normal.y], "windowID": $0.windowID.map { $0 as Any } ?? NSNull()] as [String: Any] }])
            } catch {
                try write(["kind": "failure", "frame": i, "error": String(describing: error), "dateWallSeconds": Date().timeIntervalSince(started), "committedTime": scene.snapshot().worldTime])
                break
            }
            previous = current
        }
        try write(["kind": "complete", "finished": ISO8601DateFormatter().string(from: Date())])
    }
}
