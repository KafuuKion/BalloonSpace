import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class SparseRefactorNilObserverBenchmarkTests: XCTestCase {
    private func benchmarkPair() -> (label: String, modes: [Int]) {
        let label = ProcessInfo.processInfo.environment["BALLOON_SPARSE_REFACTOR_BENCH_PAIR"] ?? "cold-refactor"
        switch label {
        case "cold-owned": return (label, [0, 1])
        case "owned-refactor": return (label, [1, 2])
        case "cold-refactor": return (label, [0, 2])
        default: preconditionFailure("Unknown sparse refactor benchmark pair")
        }
    }
    private func kernel(_ shape: String = "round") throws -> Kernel {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\(shape).balloonmesh")))
        return try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
    }
    /// Compares every stored field, including signed zero/NaN payloads, except explicitly observational CPU clocks.
    private func exactSnapshot(_ value: Any) -> String {
        if let number = value as? Double { return "Double:\(number.bitPattern)" }
        if let text = value as? String { return "String:\(text)" }
        let mirror = Mirror(reflecting: value)
        if mirror.children.isEmpty { return String(reflecting: value) }
        return String(reflecting: type(of: value)) + "[" + mirror.children.compactMap { child -> String? in
            if child.label == "cpuSeconds" || child.label == "ledgerCPUSeconds" { return nil }
            return (child.label ?? "_") + ":" + exactSnapshot(child.value)
        }.joined(separator: ",") + "]"
    }

    func testFourIndependentRealMeshesNilObserversWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["BALLOON_SPARSE_REFACTOR_NIL_BENCH"] == "1" else { throw XCTSkip("Explicit nil-observer benchmark") }
        guard ProcessInfo.processInfo.environment["VECLIB_MAXIMUM_THREADS"] == "1" else { throw XCTSkip("Requires prelaunch VECLIB_MAXIMUM_THREADS=1 request") }
        #if DEBUG
        throw XCTSkip("Release build required for performance evidence")
        #else
        guard ProcessInfo.processInfo.activeProcessorCount >= 4 else { throw XCTSkip("Four active CPUs required") }
        let modePair = benchmarkPair()
        func world(_ enabled: Bool) throws -> World {
            var kernels: [Kernel] = []
            for i in 0..<4 {
                var body = try kernel("round")
                body.state.positions = body.state.positions.map { $0 + Vec2(x: Double(i) * 0.5, y: 0) }
                kernels.append(body)
            }
            var config = WorldConfiguration()
            config.diagnostics = .none // Same diagnostic flags as the product scene.
            config.islandParallelism = 4
            config.energyOnlyLineSearchTrials = true
            config.cohortAssemblyParallelism = true
            config.sparseBaseValuesBuffered = true
            let mode = modePair.modes[enabled ? 1 : 0]
            config.sparseNumericRefactorEnabled = mode > 0
            config.sparseNumericReuseStorage = mode == 2
            config.sparseNumericObserver = nil
            config.sparseBaseValuesObserver = nil
            config.lineSearchTrialObserver = nil; config.cohortScheduleObserver = nil; config.cohortAssemblyObserver = nil
            return try World(bodies: kernels, configuration: config)
        }
        var baseline = try world(false), optimized = try world(true)
        let point = baseline.bodies[0].kernel.state.positions[0]
        baseline.beginHand(.grab, HandAnchor.grab(kernel: baseline.bodies[0].kernel, point: point, gravity: 0), body: 0)
        optimized.beginHand(.grab, HandAnchor.grab(kernel: optimized.bodies[0].kernel, point: point, gravity: 0), body: 0)
        let warmup = 32, measured = 120
        var baselineSeconds = 0.0, optimizedSeconds = 0.0
        for frame in 0..<(warmup + measured) {
            let target = point + Vec2(x: 0.005 * sin(2 * Double.pi * Double(frame) / 60), y: 0)
            baseline.moveHand(.grab, to: target, body: 0); optimized.moveHand(.grab, to: target, body: 0)
            let a: WorldStepResult, b: WorldStepResult
            let aSeconds: Double, bSeconds: Double
            if frame % 2 == 0 {
                let t = ProcessInfo.processInfo.systemUptime; a = baseline.step(dt: 1.0 / 60, substeps: 4, gravity: .zero); aSeconds = ProcessInfo.processInfo.systemUptime - t
                let u = ProcessInfo.processInfo.systemUptime; b = optimized.step(dt: 1.0 / 60, substeps: 4, gravity: .zero); bSeconds = ProcessInfo.processInfo.systemUptime - u
            } else {
                let u = ProcessInfo.processInfo.systemUptime; b = optimized.step(dt: 1.0 / 60, substeps: 4, gravity: .zero); bSeconds = ProcessInfo.processInfo.systemUptime - u
                let t = ProcessInfo.processInfo.systemUptime; a = baseline.step(dt: 1.0 / 60, substeps: 4, gravity: .zero); aSeconds = ProcessInfo.processInfo.systemUptime - t
            }
            // Everything below is outside the timed step and all optional observers are nil in both arms.
            XCTAssertTrue(a.stopReason.isSuccess); XCTAssertTrue(b.stopReason.isSuccess)
            XCTAssertTrue(a.failedPieces.isEmpty); XCTAssertTrue(b.failedPieces.isEmpty)
            XCTAssertNil(a.failure); XCTAssertNil(b.failure)
            XCTAssertEqual(exactSnapshot(a), exactSnapshot(b))
            XCTAssertEqual(baseline.time.bitPattern, optimized.time.bitPattern)
            for i in 0..<4 { XCTAssertEqual(exactSnapshot(baseline.bodies[i].kernel.state), exactSnapshot(optimized.bodies[i].kernel.state)) }
            XCTAssertFalse(a.segments.isEmpty)
            for segment in a.segments {
                let solves = segment.islandSolves.filter { !$0.superseded }
                XCTAssertEqual(solves.count, 4)
                XCTAssertEqual(solves.flatMap(\.bodies).sorted(), Array(0..<4))
                XCTAssertTrue(solves.allSatisfy { $0.bodies.count == 1 && $0.stopReason.isSuccess })
            }
            XCTAssertEqual(optimized.cohortAssemblyHelperCount, 0)
            if frame >= warmup {
                baselineSeconds += aSeconds; optimizedSeconds += bSeconds
                print("sparse-refactor-\(modePair.label)-independent4-nil,\(frame - warmup),\(frame % 2 == 0 ? "AB" : "BA"),\(aSeconds),\(bSeconds)")
            }
        }
        print("sparse-refactor-\(modePair.label)-independent4-nil-total,\(measured),\(baselineSeconds),\(optimizedSeconds)")
        baseline.releaseCohortAssemblyResources(); optimized.releaseCohortAssemblyResources()
        #endif
    }
    func testFourRealMeshCollisionChainNilObserversWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["BALLOON_SPARSE_REFACTOR_NIL_BENCH"] == "1" else { throw XCTSkip("Explicit nil-observer benchmark") }
        #if DEBUG
        throw XCTSkip("Release build required for performance evidence")
        #else
        guard ProcessInfo.processInfo.environment["VECLIB_MAXIMUM_THREADS"] == "1" else { throw XCTSkip("Requires VECLIB_MAXIMUM_THREADS=1 request before startup") }
        guard ProcessInfo.processInfo.activeProcessorCount > 1 else { throw XCTSkip("Needs multiple active CPUs") }
        // Adapted to direct World from the previously executed FourBallCollisionProbe allocation-cost fixture.
        // Reuses shape order, 2mm gaps, bottom5mm, right-end window and 0.36m/s first-body grab.
        // Default Kernel/settings and explicit World ground/friction replace the facade/settings snapshot; not replay.
        let shapes = ["bunny", "donut", "heart", "bunny"]
        
        let modePair = benchmarkPair()
        func world(enabled: Bool) throws -> World {
            var bodies: [Kernel] = []
            var nextLeft = 0.4, top = 0.0
            for shape in shapes {
                var body = try kernel(shape)
                let ringParticles = body.reference.rings.flatMap(\.indices)
                let points = ringParticles.map { body.state.positions[$0] }
                let minX = points.map(\.x).min()!, maxX = points.map(\.x).max()!, minY = points.map(\.y).min()!, maxY = points.map(\.y).max()!
                let offset = Vec2(x: nextLeft - minX, y: 0.005 - minY)
                body.state.positions = body.state.positions.map { $0 + offset }
                bodies.append(body)
                nextLeft += maxX - minX + 0.002
                top = max(top, maxY + offset.y)
            }
            var config = WorldConfiguration()
            config.diagnostics = .none // Same diagnostic flags as the product scene.
            config.islandParallelism = 4 // Both arms keep identical existing outer scheduling configuration.
            config.cohortAssemblyParallelism = true
            config.sparseBaseValuesBuffered = true
            let mode = modePair.modes[enabled ? 1 : 0]
            config.sparseNumericRefactorEnabled = mode > 0
            config.sparseNumericReuseStorage = mode == 2
            config.sparseNumericObserver = nil
            config.sparseBaseValuesObserver = nil
            config.energyOnlyLineSearchTrials = true
            config.boundaryDrag = .decision270
            config.ground = Ground(y: 0)
            config.balloonFriction = 0.6
            config.windowFriction = 0.6
            config.windows = [KinematicWindow(radius: 0, keyframes: [WindowKeyframe(time: 0, rectangle: WindowRectangle(left: nextLeft + 0.006, right: nextLeft + 0.256, bottom: 0, top: top + 0.04))])]
            config.lineSearchTrialObserver = nil; config.cohortScheduleObserver = nil; config.cohortAssemblyObserver = nil
            return try World(bodies: bodies, configuration: config)
        }
        var baseline = try world(enabled: false), optimized = try world(enabled: true)
        let anchor = baseline.bodies[0].kernel.state.positions.reduce(Vec2.zero, +) / Double(baseline.bodies[0].kernel.state.positions.count)
        baseline.beginHand(.grab, HandAnchor.grab(kernel: baseline.bodies[0].kernel, point: anchor, gravity: 0), body: 0)
        optimized.beginHand(.grab, HandAnchor.grab(kernel: optimized.bodies[0].kernel, point: anchor, gravity: 0), body: 0)
        var contactRows = 0, maximumIsland = 0
        let frames = ProcessInfo.processInfo.environment["BALLOON_SPARSE_REFACTOR_TRAJECTORY"] == "1" ? 600 : 32
        for frame in 0..<frames {
            if frame < 12 {
                let target = anchor + Vec2(x: Double(frame + 1) / 60 * 0.36, y: 0)
                baseline.moveHand(.grab, to: target, body: 0); optimized.moveHand(.grab, to: target, body: 0)
            } else if frame == 12 { baseline.endHand(.grab, body: 0); optimized.endHand(.grab, body: 0) }
            let time = baseline.time
            let a: WorldStepResult, b: WorldStepResult
            let aSeconds: Double, bSeconds: Double
            if frame % 2 == 0 {
                let aStart = ProcessInfo.processInfo.systemUptime; a = baseline.step(dt: 1.0 / 60, substeps: 4, gravity: .zero); aSeconds = ProcessInfo.processInfo.systemUptime - aStart
                let bStart = ProcessInfo.processInfo.systemUptime; b = optimized.step(dt: 1.0 / 60, substeps: 4, gravity: .zero); bSeconds = ProcessInfo.processInfo.systemUptime - bStart
            } else {
                let bStart = ProcessInfo.processInfo.systemUptime; b = optimized.step(dt: 1.0 / 60, substeps: 4, gravity: .zero); bSeconds = ProcessInfo.processInfo.systemUptime - bStart
                let aStart = ProcessInfo.processInfo.systemUptime; a = baseline.step(dt: 1.0 / 60, substeps: 4, gravity: .zero); aSeconds = ProcessInfo.processInfo.systemUptime - aStart
            }
            XCTAssertNil(a.failure); XCTAssertNil(b.failure)
            XCTAssertTrue(a.stopReason.isSuccess); XCTAssertTrue(b.stopReason.isSuccess)
            XCTAssertTrue(a.failedPieces.isEmpty); XCTAssertTrue(b.failedPieces.isEmpty)
            XCTAssertGreaterThan(baseline.time, time)
            XCTAssertEqual(baseline.time.bitPattern, a.segments.reduce(time) { $0 + $1.h }.bitPattern)
            XCTAssertEqual(baseline.time.bitPattern, optimized.time.bitPattern)
            XCTAssertEqual(exactSnapshot(a), exactSnapshot(b), "four mesh frame=\(frame)")
            for i in baseline.bodies.indices { XCTAssertEqual(exactSnapshot(baseline.bodies[i].kernel.state), exactSnapshot(optimized.bodies[i].kernel.state), "frame=\(frame), body=\(i)") }
            contactRows += a.segments.flatMap(\.outer).reduce(0) { $0 + $1.crossRows }
            maximumIsland = max(maximumIsland, a.segments.flatMap(\.islandSolves).map { $0.bodies.count }.max() ?? 0)
            print("sparse-refactor-\(modePair.label)-fourmesh-nil-timing,\(frame),\(frame % 2 == 0 ? "AB" : "BA"),\(aSeconds),\(bSeconds),\(a.segments.count),\(b.segments.count)")
        }
        XCTAssertGreaterThan(contactRows, 0)
        XCTAssertEqual(maximumIsland, 4, "Must exercise an actual four-body solve")
        print("sparse-refactor-\(modePair.label)-fourmesh-nil-maximumSolvedBodyCount,\(maximumIsland)")
        // The observed all-diagnostics short trajectory reached four; this phase independently verifies that trigger.
        baseline.releaseCohortAssemblyResources(); optimized.releaseCohortAssemblyResources()
        #endif
    }

}
