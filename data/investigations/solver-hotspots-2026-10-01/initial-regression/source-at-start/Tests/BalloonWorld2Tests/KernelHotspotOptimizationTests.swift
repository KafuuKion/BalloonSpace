import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class KernelHotspotOptimizationTests: XCTestCase {
    private func kernel(_ shape: String = "round", optimized: Bool) throws -> Kernel {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\(shape).balloonmesh")))
        var result = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        if !optimized {
            result.usePreparedBoundaryReference = false
            result.useScalarTrialMaterial = false
            result.useScalarSelfContactScreen = false
        }
        return result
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

    private final class TrialTrace: @unchecked Sendable {
        private let lock = NSLock()
        private var storage: [WorldLineSearchTrial] = []
        func append(_ trial: WorldLineSearchTrial) { lock.lock(); defer { lock.unlock() }; storage.append(trial) }
        func drain() -> [WorldLineSearchTrial] { lock.lock(); defer { lock.unlock() }; let result = storage; storage.removeAll(keepingCapacity: true); return result }
    }


    func testSevenProductMeshesFullAssemblyAndScalarTrialsMatchOldMethods() throws {
        for shape in ["round", "heart", "bunny", "donut", "notes", "treble", "rabbit-cookie"] {
            for fill in [0.5, 1.0] { for softness in [1.0, 0.7] {
                var baselineKernel = try kernel(shape, optimized: false)
                var optimizedKernel = try kernel(shape, optimized: true)
                baselineKernel.setFill(fill); optimizedKernel.setFill(fill)
                baselineKernel.configureSoftness(materialScale: softness, frozenMix: 0, snapshot: nil, gasAreaGoal: nil)
                optimizedKernel.configureSoftness(materialScale: softness, frozenMix: 0, snapshot: nil, gasAreaGoal: nil)
                let baseline = try World(bodies: [baselineKernel])
                let optimized = try World(bodies: [optimizedKernel])
                let start = baseline.bodies.map(\.kernel.state.positions)
                let aLayout = baseline.makeLayout(bodyIndices: [0], external: [])
                let bLayout = optimized.makeLayout(bodyIndices: [0], external: [])
                for scale in [0.0, 1e-5, 1e-3] {
                    var trial = start[0]
                    for i in trial.indices { trial[i] += Vec2(x: scale * (0.3 + start[0][i].y), y: scale * (0.1 + start[0][i].x)) }
                    let a = baseline.assemble(layout: aLayout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240)
                    let b = optimized.assemble(layout: bLayout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240)
                    XCTAssertTrue(a.system.energy.isFinite, "\(shape), fill=\(fill), scale=\(scale)")
                    XCTAssertEqual(exactSnapshot(a), exactSnapshot(b), "\(shape), fill=\(fill), softness=\(softness), scale=\(scale)")
                    let scalarA = baseline.assemble(layout: aLayout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240, energyOnly: true)
                    let scalarB = optimized.assemble(layout: bLayout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240, energyOnly: true)
                    XCTAssertEqual(a.system.energy.bitPattern, scalarA.system.energy.bitPattern)
                    XCTAssertEqual(a.system.energy.bitPattern, scalarB.system.energy.bitPattern)
                }
            } }
        }
    }

    func testKernelPreparedSelfContactHasNonemptyFiniteActiveRows() throws {
        for shape in ["round", "notes"] {
            let baseline = try World(bodies: [kernel(shape, optimized: false)])
            let optimized = try World(bodies: [kernel(shape, optimized: true)])
            let start = baseline.bodies.map(\.kernel.state.positions)
            let aLayout = baseline.makeLayout(bodyIndices: [0], external: [])
            let bLayout = optimized.makeLayout(bodyIndices: [0], external: [])
            // Invertible affine squeeze preserves each triangle's determinant sign; this is an assembly fixture.
            let trial = start[0].map { Vec2(x: $0.x + 0.031 * $0.y, y: $0.y * 1e-5) }
            let a = baseline.assemble(layout: aLayout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240, includeDrag: false)
            let b = optimized.assemble(layout: bLayout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240, includeDrag: false)
            XCTAssertTrue(a.system.energy.isFinite, shape)
            XCTAssertGreaterThan(a.counts.selfRows, 0, "\(shape) must have contact rows after excluding shared cavity/rotation")
            XCTAssertEqual(exactSnapshot(a), exactSnapshot(b), shape)
            let scalarA = baseline.assemble(layout: aLayout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240, includeDrag: false, energyOnly: true)
            let scalarB = optimized.assemble(layout: bLayout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240, includeDrag: false, energyOnly: true)
            XCTAssertEqual(a.system.energy.bitPattern, scalarA.system.energy.bitPattern, shape)
            XCTAssertEqual(a.system.energy.bitPattern, scalarB.system.energy.bitPattern, shape)
        }
    }

    func testAll53ScalesMatchBaselineEnergyAcceptanceAndCarriedFields() throws {
        let baseline = try World(bodies: [kernel(optimized: false)])
        let optimized = try World(bodies: [kernel(optimized: true)])
        let start = baseline.bodies.map(\.kernel.state.positions)
        let aLayout = baseline.makeLayout(bodyIndices: [0], external: [])
        let bLayout = optimized.makeLayout(bodyIndices: [0], external: [])
        let initial = baseline.assemble(layout: aLayout, positions: start[0], substepStart: start, inertialTarget: start, h: 1.0 / 240)
        var scale = 1.0, count = 0
        while scale >= Double.ulpOfOne {
            let trial = start[0].map { $0 + Vec2(x: 0.001, y: -0.0007) * scale }
            let a = baseline.assemble(layout: aLayout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240)
            let b = optimized.assemble(layout: bLayout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240)
            let scalar = optimized.assemble(layout: bLayout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240, energyOnly: true)
            XCTAssertEqual(exactSnapshot(a), exactSnapshot(b), "scale=\(scale)")
            XCTAssertEqual(a.system.energy.bitPattern, scalar.system.energy.bitPattern, "scale=\(scale)")
            XCTAssertEqual(a.system.energy.isFinite && a.system.energy < initial.system.energy, scalar.system.energy.isFinite && scalar.system.energy < initial.system.energy)
            let carried = optimized.assemble(layout: bLayout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240)
            XCTAssertEqual(exactSnapshot(a), exactSnapshot(carried), "carried scale=\(scale)")
            count += 1; scale *= 0.5
        }
        XCTAssertEqual(count, 53)
    }

    func testCompressionScalarMatchesOriginalDeterminantGuardAndEnergy() throws {
        let rest = [Vec2.zero, Vec2(x: 1, y: 0), Vec2(x: 0, y: 1)]
        let constraint = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2, referencePositions: rest, shearModulusMu2D: 3)
        let metric = constraint.metric(referencePositions: rest)
        for determinant in [-1.0, -0.0, 0.0, Double.leastNonzeroMagnitude, 1e-150, 0.5, 1.0.nextDown, 1.0, 1.0.nextUp, 2, 1e150, .infinity, -.infinity, .nan] {
            let positions = [Vec2.zero, Vec2(x: 1, y: 0), Vec2(x: 0, y: determinant)]
            let original = constraint.compressionResistantEvaluation(positions: positions, metric: metric)
            let scalar = constraint.compressionResistantScalarEnergy(positions: positions, metric: metric)
            XCTAssertEqual(original == nil, scalar == nil, "det input=\(determinant)")
            if let original, let scalar { XCTAssertEqual(original.energy.bitPattern, scalar.bitPattern, "det input=\(determinant)") }
        }
    }
    private func compareTrajectory(shape: String, bodyCount: Int) throws {
        guard ProcessInfo.processInfo.environment["VECLIB_MAXIMUM_THREADS"] == "1" else {
            throw XCTSkip("Run deterministic trajectory comparison with VECLIB_MAXIMUM_THREADS=1 set before process startup")
        }
        let extended = ProcessInfo.processInfo.environment["BALLOON_HOTSPOT_TRAJECTORY"] == "1"
        let frames = extended ? 600 : 32
        let optimizedTrace = TrialTrace(), referenceTrace = TrialTrace()
        func makeWorld(optimized: Bool, trace: TrialTrace) throws -> World {
            let first = try kernel(shape, optimized: optimized)
            let x = first.state.positions
            let width = x.map(\.x).max()! - x.map(\.x).min()!
            var second = try kernel(shape, optimized: optimized)
            second.state.positions = second.state.positions.map { $0 + Vec2(x: width + 0.0001, y: 0) }
            var configuration = WorldConfiguration()
            configuration.boundaryDrag = .decision270
            configuration.ground = Ground(y: x.map(\.y).min()! - 0.01)
            configuration.balloonFriction = 0.6
            configuration.windowFriction = 0.6
            configuration.energyOnlyLineSearchTrials = true
            configuration.lineSearchTrialObserver = { trial in trace.append(trial) }
            return try World(bodies: bodyCount == 1 ? [first] : [first, second], configuration: configuration)
        }
        var optimized = try makeWorld(optimized: true, trace: optimizedTrace)
        var reference = try makeWorld(optimized: false, trace: referenceTrace)
        let grabPoint = optimized.bodies[0].kernel.state.positions[0]
        var trials = 0, lateAccepts = 0, exhausted53 = 0, groundRows = 0, successfulFrames = 0, retryTrials = 0
        print("hotspot-timing,shape,bodies,frame,order,baselineSeconds,optimizedSeconds,baselineTrials,optimizedTrials")
        for frame in 0..<frames {
            if frame == 24 {
                optimized.beginHand(.grab, HandAnchor.grab(kernel: optimized.bodies[0].kernel, point: grabPoint, gravity: 9.80665), body: 0)
                reference.beginHand(.grab, HandAnchor.grab(kernel: reference.bodies[0].kernel, point: grabPoint, gravity: 9.80665), body: 0)
            }
            if frame >= 24 {
                let target = grabPoint + Vec2(x: 0.002 * sin(Double(frame - 24) / 60 * 2 * .pi), y: 0)
                optimized.moveHand(.grab, to: target, body: 0)
                reference.moveHand(.grab, to: target, body: 0)
            }
            let timeBefore = optimized.time
            // Only world.step is timed. Oracles, tracing reads, setup, and printing occur outside these intervals.
            let a: WorldStepResult, b: WorldStepResult
            let aSeconds: Double, bSeconds: Double
            if frame % 2 == 0 {
                let bStart = ProcessInfo.processInfo.systemUptime
                b = reference.step(dt: 1.0 / 60, substeps: 4, gravity: Vec2(x: 0, y: -9.80665))
                bSeconds = ProcessInfo.processInfo.systemUptime - bStart
                let aStart = ProcessInfo.processInfo.systemUptime
                a = optimized.step(dt: 1.0 / 60, substeps: 4, gravity: Vec2(x: 0, y: -9.80665))
                aSeconds = ProcessInfo.processInfo.systemUptime - aStart
            } else {
                let aStart = ProcessInfo.processInfo.systemUptime
                a = optimized.step(dt: 1.0 / 60, substeps: 4, gravity: Vec2(x: 0, y: -9.80665))
                aSeconds = ProcessInfo.processInfo.systemUptime - aStart
                let bStart = ProcessInfo.processInfo.systemUptime
                b = reference.step(dt: 1.0 / 60, substeps: 4, gravity: Vec2(x: 0, y: -9.80665))
                bSeconds = ProcessInfo.processInfo.systemUptime - bStart
            }
            XCTAssertTrue(a.failedPieces.isEmpty, "optimized frame=\(frame) has rejected pieces")
            XCTAssertTrue(b.failedPieces.isEmpty, "reference frame=\(frame) has rejected pieces")
            XCTAssertNil(a.failure, "optimized frame=\(frame)")
            XCTAssertNil(b.failure, "reference frame=\(frame)")
            XCTAssertTrue(a.stopReason.isSuccess, "optimized frame=\(frame): \(a.stopReason)")
            XCTAssertTrue(b.stopReason.isSuccess, "reference frame=\(frame): \(b.stopReason)")
            XCTAssertGreaterThan(reference.time, timeBefore, "reference frame=\(frame) must advance")
            XCTAssertGreaterThan(optimized.time, timeBefore, "frame=\(frame) must advance physical time")
            // Same sequential additions as actual committed pieces, including any legal subdivision.
            XCTAssertEqual(optimized.time.bitPattern, a.segments.reduce(timeBefore) { $0 + $1.h }.bitPattern)
            if a.failure == nil && a.stopReason.isSuccess && optimized.time > timeBefore { successfulFrames += 1 }
            XCTAssertEqual(exactSnapshot(a), exactSnapshot(b), "frame=\(frame)")
            XCTAssertEqual(optimized.time.bitPattern, reference.time.bitPattern)
            for body in optimized.bodies.indices {
                XCTAssertEqual(exactSnapshot(optimized.bodies[body].kernel.state), exactSnapshot(reference.bodies[body].kernel.state), "frame=\(frame), body=\(body)")
            }
            let observed = optimizedTrace.drain(), control = referenceTrace.drain()
            XCTAssertEqual(exactSnapshot(observed), exactSnapshot(control), "trial sequence frame=\(frame)")
            var directionTrials = 0
            for trial in observed {
                if trial.first { directionTrials = 0 } else { retryTrials += 1 }
                directionTrials += 1
                if trial.accepted && !trial.first { lateAccepts += 1 }
                if directionTrials == 53 && !trial.accepted { exhausted53 += 1 }
            }
            print("hotspot-timing,\(shape),\(bodyCount),\(frame),\(frame % 2 == 0 ? "AB" : "BA"),\(bSeconds),\(aSeconds),\(control.count),\(observed.count)")
            trials += observed.count
            groundRows += a.segments.reduce(0) { $0 + $1.groundRows }
        }
        XCTAssertEqual(successfulFrames, frames, "every requested frame must complete and advance")
        XCTAssertGreaterThan(trials, 0, "trajectory must exercise actual line search")
        XCTAssertGreaterThan(groundRows, 0, "trajectory must exercise physical ground contact")
        // Coverage is observed rather than inferred from a theoretical loop bound; absent branches are reported explicitly.
        print("hotspot-reference shape=\(shape) bodies=\(bodyCount) retryTrials=\(retryTrials) frames=\(frames) successfulFrames=\(successfulFrames) trials=\(trials) lateAccepts=\(lateAccepts) exhausted53=\(exhausted53)")
    }

    func testTwoRoundContactTrajectoryMatchesFrozenBaseline() throws {
        try compareTrajectory(shape: "round", bodyCount: 2)
    }

    func testSingleBunnyGroundTrajectoryMatchesFrozenBaseline() throws {
        try compareTrajectory(shape: "bunny", bodyCount: 1)
    }

}
