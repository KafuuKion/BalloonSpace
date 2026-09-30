import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

/// Explicit release-only measurement of the actual product facade and bundled product meshes.
final class IslandParallelReleaseBenchmarkTests: XCTestCase {
    func testProductIslandReleaseBenchmarkWhenRequested() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["BALLOON_ISLAND_BENCH"] == "1" else {
            throw XCTSkip("set BALLOON_ISLAND_BENCH=1 and use swift test -c release")
        }
        #if DEBUG
        throw XCTSkip("performance evidence requires a release build")
        #else
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let directory = root.appendingPathComponent("data/investigations/island-parallel-2026-09-30")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let date = ISO8601DateFormatter().string(from: Date())
        let task = "product-islands-" + date.replacingOccurrences(of: ":", with: "-") + "-" + String(ProcessInfo.processInfo.processIdentifier)
        let revision = environment["BALLOON_ISLAND_BENCH_REVISION"] ?? "unrecorded"
        let sparseBackend = SparseBackend.selected.rawValue
        let veclibThreads = environment["VECLIB_MAXIMUM_THREADS"] ?? "unset"
        let csvURL = directory.appendingPathComponent(task + ".csv")
        let summaryURL = directory.appendingPathComponent(task + "-summary.json")
        try Data("task,revision,sparse_backend,veclib_maximum_threads,started,scenario,bodies,constructed_island_count_prediction,configured_parallelism,predicted_worker_count_bound,frame,wall_ms,trajectory_equal,committed_segments,split_count,frozen_islands,recoveries,island_solve_count,maximum_solved_island_bodies,maximum_final_awake_islands\n".utf8).write(to: csvURL)
        let output = try FileHandle(forWritingTo: csvURL)
        try output.seekToEnd()
        defer { try? output.close() }
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        var settings = PhysicsSettings()
        settings.gravity = 0
        let warmup = 32, measured = 120
        let parallel = min(4, max(1, ProcessInfo.processInfo.activeProcessorCount))
        let tuning = World2FixedScene.ConnectionTuning(stiffness: 1, dampingRatio: 0.9, activationLength: 0.001, bindDuration: 1, pinDampingRatio: 0.9)
        var summaries: [[String: Any]] = []
        var allEqual = true
        func saveSummary(completed: Bool) throws {
            let value: [String: Any] = ["task": task, "revision": revision, "started": date,
                "updated": ISO8601DateFormatter().string(from: Date()), "completed": completed,
                "sparse_backend": sparseBackend, "veclib_maximum_threads": veclibThreads,
                "asset": "Resources/meshes/round.balloonmesh", "warmup_frames": warmup,
                "measured_frames_per_configuration": measured, "active_cpus": ProcessInfo.processInfo.activeProcessorCount,
                "trajectory_equal": allEqual, "results": summaries,
                "scope": "full World2FixedScene step with default nonexperimental product path; one body driven by a continuous 1cm peak-to-peak 1Hz grab; four connected balloons are a reachable joint island, not a dense-contact benchmark",
                "island_count_evidence": "CSV also records actual accepted-piece solve records, maximum solved island size and final awake group counts; predicted worker bounds do not assert actual lane occupancy",
                "automatic_seed_deferral_enabled": false, "grab_amplitude_m": 0.005, "grab_frequency_hz": 1]
            try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]).write(to: summaryURL, options: .atomic)
        }
        try saveSummary(completed: false)
        for (scenario, count, connected) in [("independent-1", 1, false), ("independent-4", 4, false), ("independent-8", 8, false), ("connected-4", 4, true)] {
            var reference: [World2FixedScene.Frame] = []
            for workers in [1, parallel] {
                let bodies = (0..<count).map { World2FixedScene.InitialBody(id: $0 + 1, asset: asset, offset: Vector2(x: Double($0) * 0.5, y: 0)) }
                let scene = try World2FixedScene(bodies: bodies, settings: settings, connectionTuning: tuning, automaticSeedDeferralEnabled: false, islandParallelism: workers)
                let links: [WorldCommand] = connected ? (1..<count).map { .connect(idA: $0, idB: $0 + 1) } : []
                let anchor = scene.snapshot().bodies[0].boundaryPositions[0]
                var durations: [Double] = []
                var equal = true
                for frameIndex in 0..<(warmup + measured) {
                    let target = Vector2(x: anchor.x + 0.005 * sin(2 * Double.pi * Double(frameIndex) / 60), y: anchor.y)
                    let commands: [WorldCommand] = frameIndex == 0 ? links + [.grabBegin(id: 1, worldPoint: anchor)] : [.grabMove(worldPoint: target)]
                    let started = DispatchTime.now().uptimeNanoseconds
                    let frame = try scene.step(realElapsed: 1.0 / 60, maxSubsteps: 4, commands: commands)
                    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started) / 1e6
                    // Frame contains the entire exposed physical trajectory and counters, no wall/CPU timings.
                    let same: Bool
                    if reference.count < warmup + measured {
                        reference.append(frame)
                        same = true
                    } else {
                        same = frame == reference[frameIndex]
                        if !same && equal {
                            print("ISLAND_FIRST_DIFF scenario=\(scenario) workers=\(workers) frame=\(frameIndex) serialReflexive=\(reference[frameIndex] == reference[frameIndex]) parallelReflexive=\(frame == frame)")
                            Self.reportDifference(reference[frameIndex], frame)
                        }
                        equal = equal && same
                        allEqual = allEqual && same
                        XCTAssertTrue(same, "trajectory differs: \(scenario), worker count \(workers), frame \(frameIndex)")
                    }
                    guard frameIndex >= warmup else { continue }
                    durations.append(elapsed)
                    let row = "\(task),\(revision),\(sparseBackend),\(veclibThreads),\(date),\(scenario),\(count),\(connected ? 1 : count),\(workers),\(min(workers, connected ? 1 : count, ProcessInfo.processInfo.activeProcessorCount)),\(frameIndex - warmup),\(elapsed),\(same),\(frame.committedSegments),\(frame.splitCount),\(frame.frozenIslandCount),\(frame.recoveryCount),\(frame.islandSolveCount),\(frame.maximumSolvedIslandBodyCount),\(frame.maximumFinalAwakeIslandCount)\n"
                    try output.write(contentsOf: Data(row.utf8))
                }
                try output.synchronize()
                let sorted = durations.sorted()
                func percentile(_ fraction: Double) -> Double { sorted[max(0, min(sorted.count - 1, Int(ceil(fraction * Double(sorted.count))) - 1))] }
                summaries.append(["scenario": scenario, "body_count": count, "constructed_island_count_prediction": connected ? 1 : count,
                    "configured_parallelism": workers, "predicted_worker_count_bound": min(workers, connected ? 1 : count, ProcessInfo.processInfo.activeProcessorCount),
                    "frames": durations.count, "p50_ms": percentile(0.5), "p95_ms": percentile(0.95), "p99_ms": percentile(0.99),
                    "maximum_ms": sorted.last!, "trajectory_equal": equal])
                try saveSummary(completed: false)
            }
        }
        try saveSummary(completed: true)
        print("Island release CSV: \(csvURL.path); summary: \(summaryURL.path)")
        #endif
    }
    private static func reportDifference(_ a: World2FixedScene.Frame, _ b: World2FixedScene.Frame) {
        let left = Mirror(reflecting: a).children.map { ($0.label ?? "?", $0.value) }
        let right = Mirror(reflecting: b).children.map { ($0.label ?? "?", $0.value) }
        for (l, r) in zip(left, right) where l.0 != "bodies" && String(reflecting: l.1) != String(reflecting: r.1) {
            print("ISLAND_FIELD_DIFF \(l.0) serial=\(String(reflecting: l.1)) parallel=\(String(reflecting: r.1))")
        }
        for (aBody, bBody) in zip(a.bodies, b.bodies) {
            let aFields = Mirror(reflecting: aBody).children.map { ($0.label ?? "?", $0.value) }
            let bFields = Mirror(reflecting: bBody).children.map { ($0.label ?? "?", $0.value) }
            for (l, r) in zip(aFields, bFields) where l.0 != "boundaryPositions" && l.0 != "boundaryVelocities" && String(reflecting: l.1) != String(reflecting: r.1) {
                print("ISLAND_BODY_FIELD_DIFF id=\(aBody.id) \(l.0) serial=\(String(reflecting: l.1)) parallel=\(String(reflecting: r.1))")
            }
            for (kind, av, bv) in [("position", aBody.boundaryPositions, bBody.boundaryPositions), ("velocity", aBody.boundaryVelocities, bBody.boundaryVelocities)] {
                let changed = zip(av, bv).enumerated().filter { $0.element.0 != $0.element.1 }
                let maximum = changed.map { item in
                    let delta = item.element.1 - item.element.0
                    return sqrt(delta.x * delta.x + delta.y * delta.y)
                }.max() ?? 0
                print("ISLAND_VERTEX_DIFF id=\(aBody.id) kind=\(kind) changed=\(changed.count) maximum=\(maximum)")
                for item in changed.prefix(8) { print("ISLAND_VERTEX_VALUE id=\(aBody.id) kind=\(kind) vertex=\(item.offset) serial=\(item.element.0) parallel=\(item.element.1)") }
            }
        }
    }

}
