import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class TrialEnergyOnlyTests: XCTestCase {
    private func kernel(_ shape: String = "round") throws -> Kernel {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\(shape).balloonmesh")))
        return try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
    }

    func testEveryProductMeshTrialUsesIdenticalScalarEnergy() throws {
        for shape in ["round", "heart", "bunny", "donut", "notes", "treble", "rabbit-cookie"] {
            let world = try World(bodies: [kernel(shape)])
            let start = world.bodies.map(\.kernel.state.positions)
            let layout = world.makeLayout(bodyIndices: [0], external: [])
            for scale in [0.0, 0.00001, 0.001] {
                var trial = start[0]
                for i in trial.indices { trial[i] += Vec2(x: scale * sin(Double(i)), y: scale * cos(Double(i))) }
                let full = world.assemble(layout: layout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240)
                let scalar = world.assemble(layout: layout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240, energyOnly: true)
                XCTAssertEqual(full.system.energy.bitPattern, scalar.system.energy.bitPattern, "shape=\(shape), trial=\(scale)")
            }
        }
    }

    func testContactFrictionGroundWallsAndHandRetainExactTrialEnergy() throws {
        let first = try kernel()
        let x = first.state.positions
        let left = x.map(\.x).min()!, right = x.map(\.x).max()!
        let bottom = x.map(\.y).min()!, top = x.map(\.y).max()!
        let gap = SelfContactBarrier.activationDistance * 0.5
        var second = first
        second.state.positions = x.map { $0 + Vec2(x: right - left + gap, y: 0) }
        var config = WorldConfiguration()
        config.balloonFriction = 0.6
        config.windowFriction = 0.6
        config.ground = Ground(y: bottom - gap)
        config.wallPlanes = [WorldHalfPlane(normal: Vec2(x: 1, y: 0), offset: left - gap)]
        config.windows = [KinematicWindow(radius: 0, keyframes: [WindowKeyframe(time: 0, rectangle: WindowRectangle(left: left - 0.02, right: left - gap, bottom: bottom - 0.01, top: top + 0.01))])]
        var world = try World(bodies: [first, second], configuration: config)
        let hand = HandAnchor.grab(kernel: world.bodies[0].kernel, point: x[0], gravity: 0)
        world.beginHand(.grab, hand, body: 0)
        let start = world.bodies.map(\.kernel.state.positions)
        let external = world.committedExternal
        let layout = world.makeLayout(bodyIndices: [0, 1], external: external)
        let frames = world.frictionFrames(x0: start, external: external)
        for scale in [0.0, 1e-8, 1e-6] {
            let bodyPositions = start.map { $0.map { $0 + Vec2(x: scale, y: scale) } }
            let positions = world.islandPositions(layout: layout, bodyPositions: bodyPositions, external: external)
            let full = world.assemble(layout: layout, positions: positions, substepStart: start, inertialTarget: start, h: 1.0 / 240, external: external, friction: world.islandFrictionRows(frames, layout: layout, h: 1.0 / 240))
            let scalar = world.assemble(layout: layout, positions: positions, substepStart: start, inertialTarget: start, h: 1.0 / 240, external: external, friction: world.islandFrictionRows(frames, layout: layout, h: 1.0 / 240), energyOnly: true)
            XCTAssertTrue(full.system.energy.isFinite)
            XCTAssertGreaterThan(full.counts.externalRows, 0)
            XCTAssertGreaterThan(full.counts.groundRows, 0)
            XCTAssertGreaterThan(full.counts.frictionRows, 0)
            XCTAssertEqual(full.system.energy.bitPattern, scalar.system.energy.bitPattern)
        }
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

    func testAll53BacktrackingScalesKeepEnergyPredicateAndAcceptedSystemExact() throws {
        let world = try World(bodies: [kernel()])
        let start = world.bodies.map(\.kernel.state.positions)
        let layout = world.makeLayout(bodyIndices: [0], external: [])
        let initial = world.assemble(layout: layout, positions: start[0], substepStart: start, inertialTarget: start, h: 1.0 / 240)
        var scale = 1.0
        var tested = 0
        while scale >= Double.ulpOfOne {
            // Rigid displacement of a real product body tests trial rounding down to the final representable scale.
            let trial = start[0].map { $0 + Vec2(x: 0.001, y: -0.0007) * scale }
            let full = world.assemble(layout: layout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240)
            let scalar = world.assemble(layout: layout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240, energyOnly: true)
            XCTAssertEqual(full.system.energy.bitPattern, scalar.system.energy.bitPattern, "scale=\(scale)")
            // No bind rows in this fixture: this is precisely the solver's original acceptance predicate.
            XCTAssertEqual(full.system.energy.isFinite && full.system.energy < initial.system.energy,
                           scalar.system.energy.isFinite && scalar.system.energy < initial.system.energy)
            // A late accepted trial gets a complete system after scalar evaluation; all fields must be identical.
            let carried = world.assemble(layout: layout, positions: trial, substepStart: start, inertialTarget: start, h: 1.0 / 240)
            XCTAssertEqual(exactSnapshot(full), exactSnapshot(carried), "scale=\(scale)")
            scale *= 0.5
            tested += 1
        }
        XCTAssertEqual(tested, 53)
    }

    func testProductContactTrajectoryMatchesEveryTrialFullAssemblyReference() throws {
        guard ProcessInfo.processInfo.environment["VECLIB_MAXIMUM_THREADS"] == "1" else {
            throw XCTSkip("Run deterministic trajectory comparison with VECLIB_MAXIMUM_THREADS=1 set before process startup")
        }
        let extended = ProcessInfo.processInfo.environment["BALLOON_TRIAL_TRAJECTORY"] == "1"
        let frames = extended ? 600 : 32
        let optimizedTrace = TrialTrace(), referenceTrace = TrialTrace()
        func makeWorld(optimized: Bool, trace: TrialTrace) throws -> World {
            let first = try kernel()
            let x = first.state.positions
            let width = x.map(\.x).max()! - x.map(\.x).min()!
            var second = try kernel()
            second.state.positions = second.state.positions.map { $0 + Vec2(x: width + 0.0001, y: 0) }
            var configuration = WorldConfiguration()
            configuration.boundaryDrag = .decision270
            configuration.ground = Ground(y: x.map(\.y).min()! - 0.01)
            configuration.balloonFriction = 0.6
            configuration.windowFriction = 0.6
            configuration.energyOnlyLineSearchTrials = optimized
            configuration.lineSearchTrialObserver = { trial in trace.append(trial) }
            return try World(bodies: [first, second], configuration: configuration)
        }
        var optimized = try makeWorld(optimized: true, trace: optimizedTrace)
        var reference = try makeWorld(optimized: false, trace: referenceTrace)
        let grabPoint = optimized.bodies[0].kernel.state.positions[0]
        var trials = 0, lateAccepts = 0, exhausted53 = 0, groundRows = 0, successfulFrames = 0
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
            let a = optimized.step(dt: 1.0 / 60, substeps: 4, gravity: Vec2(x: 0, y: -9.80665))
            let b = reference.step(dt: 1.0 / 60, substeps: 4, gravity: Vec2(x: 0, y: -9.80665))
            XCTAssertNil(a.failure, "optimized frame=\(frame)")
            XCTAssertNil(b.failure, "reference frame=\(frame)")
            XCTAssertTrue(a.stopReason.isSuccess, "optimized frame=\(frame): \(a.stopReason)")
            XCTAssertTrue(b.stopReason.isSuccess, "reference frame=\(frame): \(b.stopReason)")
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
                if trial.first { directionTrials = 0 }
                directionTrials += 1
                if trial.accepted && !trial.first { lateAccepts += 1 }
                if directionTrials == 53 && !trial.accepted { exhausted53 += 1 }
            }
            trials += observed.count
            groundRows += a.segments.reduce(0) { $0 + $1.groundRows }
        }
        XCTAssertEqual(successfulFrames, frames, "every requested frame must complete and advance")
        XCTAssertGreaterThan(trials, 0, "trajectory must exercise actual line search")
        XCTAssertGreaterThan(groundRows, 0, "trajectory must exercise physical ground contact")
        // Coverage is observed rather than inferred from a theoretical loop bound; absent branches are reported explicitly.
        print("trial-reference frames=\(frames) successfulFrames=\(successfulFrames) trials=\(trials) lateAccepts=\(lateAccepts) exhausted53=\(exhausted53)")
    }

}
