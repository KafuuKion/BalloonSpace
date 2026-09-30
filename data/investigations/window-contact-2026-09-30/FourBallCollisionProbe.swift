import Foundation
import BalloonCore
import BalloonWorld2

/// Synthetic normal product gestures and real meshes; never a native-state replay.
@main enum FourBallCollisionProbe {
    enum InputError: Error { case arguments, settings(String) }
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count >= 4 else { throw InputError.arguments }
        let root = URL(fileURLWithPath: args[1])
        let settingsURL = URL(fileURLWithPath: args[2])
        let outputURL = URL(fileURLWithPath: args[3])
        let frames = args.count > 4 ? Int(args[4])! : 12
        let speed = args.count > 5 ? Double(args[5])! : 0.36
        let wallLimit = args.count > 6 ? Double(args[6])! : 9
        let parallelism = args.count > 7 ? Int(args[7])! : 1
        guard frames > 0, speed.isFinite, speed >= 0, wallLimit.isFinite, wallLimit > 0, (1...8).contains(parallelism) else { throw InputError.arguments }
        let dt = 1.0 / 60.0
        let envelope = try JSONSerialization.jsonObject(with: Data(contentsOf: settingsURL)) as! [String: Any]
        guard let app = envelope["result"] as? [String: Any] else { throw InputError.settings("result") }
        var physics = try JSONSerialization.jsonObject(with: JSONEncoder().encode(PhysicsSettings())) as! [String: Any]
        func take(_ source: String, _ destination: String? = nil) throws {
            guard let value = app[source] else { throw InputError.settings(source) }
            physics[destination ?? source] = value
        }
        func number(_ key: String) throws -> Double {
            guard let value = app[key] as? NSNumber else { throw InputError.settings(key) }
            return value.doubleValue
        }
        for key in ["ambientPressure", "ambientMedium", "gravity", "softness", "allowOverInflation", "overInflationRecoveryLocation", "inflatePlacement", "deflatePlacement", "skinLeakEnabled", "nozzleLeakEnabled", "autoInflatePlacement", "retreatBehindEnabled", "retreatBehindProbability", "retreatFrontEnabled", "retreatFrontProbability", "maxBalloonCount", "reduceSolverIterationsWhenOverloaded", "autoTieOnInflate", "shapeSizeScale", "shapeNeckSoftnessDefault", "globalSizeScale", "latex", "surfaceForceNewtons", "surfaceForceBoostMultiplier", "surfaceForceRampSeconds", "surfaceForceMaxDepthFraction", "surfaceGestureStyle", "customGases"] { try take(key) }
        for (source, destination, multiplier) in [
            ("timeScalePercent", "timeScale", 0.01),
            ("majorChangeTransitionSeconds", "majorChangeTransitionDuration", 1.0),
            ("singlePuffSmoothingSeconds", "singlePuffSmoothingDuration", 1.0),
            ("singleInflateVolumeML", "singleInflateVolume", 1e-6),
            ("singleDeflateVolumeML", "singleDeflateVolume", 1e-6),
            ("skinLeakRateML", "skinLeakRate", 1e-6),
            ("nozzleLeakRateML", "nozzleLeakRate", 1e-6),
            ("autoInflateRateML", "autoInflateRate", 1e-6),
            ("maxSqueeze", "maxSqueezeSlider", 1.0),
            ("maxAreaDeficit", "maxAreaDeficitSlider", 1.0),
            ("maxBalloonSqueeze", "maxBalloonSqueezeSlider", 1.0),
            ("retreatCoverage", "retreatCoverageThreshold", 0.01),
            ("maxFrameDisplacementMM", "maxFrameDisplacement", 1e-3),
            ("balloonFriction", "balloonFrictionSlider", 1.0),
            ("windowFriction", "windowFrictionSlider", 1.0),
            ("surfaceForcePatchWidthMM", "surfaceForcePatchWidth", 1e-3)
        ] { physics[destination] = try number(source) * multiplier }
        try take("multiDisplayMode", "boundaryMode")
        physics["handRotationOptions"] = ["allowRotationWhileMoving": app["allowRotationWhileMoving"]!, "allowSpinWhileGrabbed": app["allowSpinWhileGrabbed"]!]
        physics["balloonSleepOptions"] = ["enabled": app["balloonSleepEnabled"]!, "stillSeconds": app["balloonSleepAfterSeconds"]!]
        let recovery = try number("overInflationRecoverySeconds")
        physics["overInflationRecoverySlider"] = app["overInflationRecoveryEnabled"] as? Bool == true && recovery > 0 ? min(20 / recovery, 100) : 0
        let appMolarMasses = app["gasMolarMassGramsPerMole"] as? [String: Double] ?? [:]
        physics["gasMolarMass"] = appMolarMasses.mapValues { $0 * 1e-3 }
        let storedPlacementSettings = ["inflatePlacement": physics["inflatePlacement"]!, "deflatePlacement": physics["deflatePlacement"]!, "autoInflatePlacement": physics["autoInflatePlacement"]!]
        // Match AppDelegate authority startup/applySettings via World2BackendCandidate.uniformGasSettings.
        physics["inflatePlacement"] = GasPlacement.nozzle.rawValue
        physics["deflatePlacement"] = DeflatePlacement.nozzleRemove.rawValue
        physics["autoInflatePlacement"] = GasPlacement.nozzle.rawValue
        let settings = try JSONDecoder().decode(PhysicsSettings.self, from: JSONSerialization.data(withJSONObject: physics))
        let shapes = ["bunny", "donut", "heart", "bunny"]
        let assets = try shapes.map { try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\($0).balloonmesh"))) }
        let bare = try assets.enumerated().map { index, asset in
            try World2FixedScene(bodies: [.init(id: index + 1, asset: asset)], settings: settings).snapshot().bodies[0]
        }
        var inputs: [World2FixedScene.InitialBody] = []
        var nextLeft = 0.4
        var maximumTop = 0.0
        for index in assets.indices {
            let boundary = bare[index].boundaryPositions
            let minX = boundary.map(\.x).min()!, maxX = boundary.map(\.x).max()!
            let minY = boundary.map(\.y).min()!, maxY = boundary.map(\.y).max()!
            let offset = Vector2(x: nextLeft - minX, y: 0.005 - minY)
            inputs.append(.init(id: index + 1, asset: assets[index], offset: offset))
            nextLeft += maxX - minX + 0.002
            maximumTop = max(maximumTop, maxY + offset.y)
        }
        let wall = BoardRect(x: nextLeft + 0.006, y: 0, width: 0.25, height: maximumTop + 0.04)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: wall.maxX + 0.1, height: maximumTop + 0.3))
        let obstacles = ObstacleSnapshot(displays: [display], windows: [.init(id: 20, frame: wall)])
        let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9, activationLength: 0.001, bindDuration: 1, pinDampingRatio: 0.9)
        let scene = try World2FixedScene(bodies: inputs, settings: settings, obstacles: obstacles,
                                          connectionTuning: tuning, automaticSeedDeferralEnabled: false,
                                          islandParallelism: parallelism)
        guard !FileManager.default.fileExists(atPath: outputURL.path) else { throw InputError.settings("output already exists") }
        FileManager.default.createFile(atPath: outputURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: outputURL)
        defer { try? handle.close() }
        func write(_ row: [String: Any]) throws {
            var data = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]); data.append(10)
            try handle.write(contentsOf: data); try handle.synchronize()
        }
        let start = DispatchTime.now().uptimeNanoseconds
        func elapsed() -> Double { Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9 }
        func record(_ frame: World2FixedScene.Frame, phase: String, index: Int, wallMS: Double) throws {
            try write(["kind": "frame", "phase": phase, "index": index, "wallMilliseconds": wallMS,
                "utc": ISO8601DateFormatter().string(from: Date()), "worldTime": frame.worldTime,
                "advancedTime": frame.advancedTime, "tick": frame.tick, "activeCrossContactRows": frame.activeCrossContactRows,
                "splitCount": frame.splitCount, "frozenIslands": frame.frozenIslandCount,
                "islandSolveCount": frame.islandSolveCount, "maximumSolvedIslandBodyCount": frame.maximumSolvedIslandBodyCount,
                "maximumFinalAwakeIslandCount": frame.maximumFinalAwakeIslandCount, "windowPairReadingBody0": frame.windowPairReading,
                "deferrals": frame.windowAdmittedToDeferredTransitions, "bodies": frame.bodies.map { body in
                    ["id": body.id, "shape": body.shape.rawValue, "centroid": [body.massCentroid.x, body.massCentroid.y],
                     "layer": body.layer.rawValue, "isGrabbed": body.isGrabbed, "isNozzleTied": body.isNozzleTied,
                     "boundary": body.boundaryPositions.map { [$0.x, $0.y] },
                     "contactNormalVertexCount": body.contactNormals.count,
                     "windowContactNormalVertexCount": body.contactNormals.filter { $0.windowID != nil }.count,
                     "contactDetails": body.contactNormals.map { ["vertex": $0.vertex, "normal": [$0.normal.x, $0.normal.y], "windowID": $0.windowID.map { $0 as Any } ?? NSNull()] as [String: Any] }] as [String: Any]
                }, "pairs": frame.pairs.map { ["idA": $0.idA, "idB": $0.idB, "state": $0.state.rawValue] as [String: Any] }])
        }
        try write(["kind": "header", "scope": "Synthetic four-ball chain and fixed end window; not native user state or trajectory replay",
                   "settingsSource": settingsURL.path, "effectivePhysicsSettings": physics,
                   "storedPlacementSettings": storedPlacementSettings,
                   "placementNormalizationSource": "AppDelegate 2.x authority calls World2BackendCandidate.uniformGasSettings",
                   "birthSizePercentNotReconstructed": app["defaultBalloonSizePercent"]!,
                   "shapeSequence": shapes, "frameInputSeconds": dt, "framesRequested": frames,
                   "grabSpeedMetersPerSecond": speed, "cooperativeWallLimitSeconds": wallLimit,
                   "retreatBodyDisabled": false, "automaticSeedDeferralEnabled": false, "islandParallelism": parallelism,
                   "rngSeed": 0, "effectiveBehindRetreatChance": settings.behindRetreatChance,
                   "floorSource": "hard display lower edge y=0; no additional Ground plane",
                   "initialWindow": [wall.minX, wall.minY, wall.width, wall.height],
                   "display": [display.frame.minX, display.frame.minY, display.frame.width, display.frame.height],
                   "initialBodyBoundaries": scene.snapshot().bodies.map { ["id": $0.id, "boundary": $0.boundaryPositions.map { [$0.x, $0.y] }] as [String: Any] }])
        let anchor = scene.snapshot().bodies[0].massCentroid
        var rejected = false
        let gestureStart = DispatchTime.now().uptimeNanoseconds
        do {
            let initial = try scene.step(realElapsed: 0, commands: (1...4).map { .tieNozzle(id: $0) } + [.grabBegin(id: 1, worldPoint: anchor)])
            try record(initial, phase: "grabBegin", index: 0, wallMS: Double(DispatchTime.now().uptimeNanoseconds - gestureStart) / 1e6)
            for i in 1...frames {
                if elapsed() >= wallLimit { try write(["kind": "cooperativeStop", "elapsedWallSeconds": elapsed(), "nextFrame": i]); break }
                let target = Vector2(x: anchor.x + Double(i) * dt * speed, y: anchor.y)
                let started = DispatchTime.now().uptimeNanoseconds
                do {
                    let frame = try scene.step(realElapsed: dt, maxSubsteps: 4, commands: [.grabMove(worldPoint: target)])
                    try record(frame, phase: "grabMove", index: i, wallMS: Double(DispatchTime.now().uptimeNanoseconds - started) / 1e6)
                } catch {
                    let duration = Double(DispatchTime.now().uptimeNanoseconds - started) / 1e6
                    rejected = true
                    try write(["kind": "rejectedFrame", "phase": "grabMove", "index": i, "reason": String(describing: error), "worldTime": scene.snapshot().worldTime,
                               "wallMilliseconds": duration, "utc": ISO8601DateFormatter().string(from: Date())])
                    break
                }
            }
        } catch {
            rejected = true
            try write(["kind": "rejectedFrame", "phase": "grabBegin", "reason": String(describing: error), "worldTime": scene.snapshot().worldTime])
        }
        let releaseStart = DispatchTime.now().uptimeNanoseconds
        do {
            let released: World2FixedScene.Frame
            if rejected { released = try scene.endGesturesAfterRejectedFrame([.grabEnd]).0 }
            else { released = try scene.step(realElapsed: 0, commands: [.grabEnd]) }
            try record(released, phase: rejected ? "releaseOnlyRecovery" : "grabEnd", index: frames + 1,
                       wallMS: Double(DispatchTime.now().uptimeNanoseconds - releaseStart) / 1e6)
            try write(["kind": "releaseState", "rejectedBeforeRelease": rejected, "worldTime": released.worldTime,
                       "allGrabbedFlagsCleared": released.bodies.allSatisfy { !$0.isGrabbed }])
            for i in 1...2 where elapsed() < wallLimit {
                let started = DispatchTime.now().uptimeNanoseconds
                do {
                    let frame = try scene.step(realElapsed: dt, maxSubsteps: 4)
                    let duration = Double(DispatchTime.now().uptimeNanoseconds - started) / 1e6
                    try record(frame, phase: "postRelease", index: i, wallMS: duration)
                } catch {
                    let duration = Double(DispatchTime.now().uptimeNanoseconds - started) / 1e6
                    try write(["kind": "rejectedFrame", "phase": "postRelease", "index": i, "reason": String(describing: error), "worldTime": scene.snapshot().worldTime,
                               "wallMilliseconds": duration]); break
                }
            }
        } catch { try write(["kind": "releaseRejected", "reason": String(describing: error), "worldTime": scene.snapshot().worldTime]) }
        try write(["kind": "complete", "elapsedWallSeconds": elapsed(), "rejectedFrameObserved": rejected])
    }
}
