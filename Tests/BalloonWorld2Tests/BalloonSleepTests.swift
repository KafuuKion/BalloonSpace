import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class BalloonSleepTests: XCTestCase {
    private let h = 1.0 / 240.0

    private func asset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }

    private func kernel(offset: Double = 0, velocity: Vec2 = .zero) throws -> Kernel {
        var result = try World2ProductProbe.makeKernel(asset: asset(), latexMass: PhysicsSettings().latex.latexMass)
        result.state.positions = result.state.positions.map { $0 + Vec2(x: offset, y: 0) }
        result.state.previousPositions = result.state.positions
        result.state.velocities = Array(repeating: velocity, count: result.state.positions.count)
        return result
    }

    private func configuration(enabled: Bool = true, workers: Int = 1) -> WorldConfiguration {
        var result = WorldConfiguration()
        result.balloonSleepEnabled = enabled
        result.balloonSleepAfterSeconds = 0.5
        result.islandParallelism = workers
        return result
    }

    private func successfulStep(_ world: inout World, gravity: Vec2 = .zero, file: StaticString = #filePath, line: UInt = #line) -> WorldStepResult {
        let before = world.time
        let result = world.step(dt: h, substeps: 1, gravity: gravity)
        XCTAssertNil(result.failure, file: file, line: line)
        XCTAssertTrue(result.stopReason.isSuccess, "\(result.stopReason)", file: file, line: line)
        XCTAssertGreaterThan(world.time, before, file: file, line: line)
        return result
    }

    private func settle(_ world: inout World, file: StaticString = #filePath, line: UInt = #line) throws {
        for _ in 0..<360 {
            _ = successfulStep(&world, file: file, line: line)
            if world.sleepingBodies.allSatisfy({ $0 }) { return }
        }
        XCTFail("real mesh did not enter sleep after successful stable pieces", file: file, line: line)
        throw NSError(domain: "BalloonSleepTests", code: 1)
    }

    private func exact(_ value: Any) -> String {
        if let number = value as? Double { return "d\(number.bitPattern)" }
        if let text = value as? String { return text }
        let mirror = Mirror(reflecting: value)
        if mirror.children.isEmpty { return String(reflecting: value) }
        return String(reflecting: type(of: value)) + "[" + mirror.children.compactMap { child in
            if child.label == "cpuSeconds" || child.label == "ledgerCPUSeconds" { return nil }
            return (child.label ?? "_") + ":" + exact(child.value)
        }.joined(separator: ",") + "]"
    }

    private func requireDeterministicProcess() throws {
        guard ProcessInfo.processInfo.environment["VECLIB_MAXIMUM_THREADS"] == "1" else {
            throw XCTSkip("exact A/B requires VECLIB_MAXIMUM_THREADS=1 before process startup")
        }
    }

    func testRealMeshSleepsWithoutRemovingGeometryMassOrSolverConnections() throws {
        var world = try World(bodies: [kernel()], configuration: configuration())
        let masses = world.bodies[0].kernel.state.inverseMasses
        try settle(&world)
        let held = world.bodies[0].kernel.state.positions
        let result = successfulStep(&world)
        XCTAssertEqual(result.segments.first?.sleepingIslands, [[0]])
        XCTAssertTrue(result.segments.allSatisfy { $0.islandSolves.isEmpty && $0.outer.isEmpty })
        XCTAssertEqual(world.bodies[0].kernel.state.positions, held)
        XCTAssertEqual(world.bodies[0].kernel.state.inverseMasses, masses)
        XCTAssertNil(world.endStateViolation(world.bodies.map { $0.kernel.state.positions }))
        XCTAssertEqual(result.segments.reduce(0.0) { $0 + $1.sleepKineticLoss }, 0)
    }

    func testSleepEntryKineticLossIsExactlyTheRemovedAwakeEnergyOnce() throws {
        try requireDeterministicProcess()
        var sleeping = try World(bodies: [kernel(velocity: Vec2(x: 1e-5, y: 0))], configuration: configuration())
        var awake = try World(bodies: [kernel(velocity: Vec2(x: 1e-5, y: 0))], configuration: configuration(enabled: false))
        var entered = false
        for _ in 0..<360 {
            let result = successfulStep(&sleeping)
            let awakeResult = successfulStep(&awake)
            XCTAssertEqual(sleeping.bodies[0].kernel.state.positions, awake.bodies[0].kernel.state.positions)
            if sleeping.sleepingBodies[0] {
                let state = awake.bodies[0].kernel.state
                let kinetic = state.velocities.indices.filter { state.inverseMasses[$0] > 0 }.reduce(0.0) {
                    $0 + 0.5 / state.inverseMasses[$1] * Vec2.dot(state.velocities[$1], state.velocities[$1])
                }
                XCTAssertGreaterThan(kinetic, 0)
                XCTAssertEqual(result.segments.reduce(0.0) { $0 + $1.sleepKineticLoss }.bitPattern, kinetic.bitPattern)
                XCTAssertEqual(result.segments[0].ledgerDissipation.bitPattern,
                               (awakeResult.segments[0].ledgerDissipation + kinetic).bitPattern)
                XCTAssertEqual(result.segments.flatMap(\.sleepEnteredBodies), [0])
                XCTAssertTrue(sleeping.bodies[0].kernel.state.velocities.allSatisfy { $0 == .zero })
                entered = true
                break
            }
        }
        XCTAssertTrue(entered, "entry must actually execute")
        XCTAssertEqual(successfulStep(&sleeping).segments.reduce(0.0) { $0 + $1.sleepKineticLoss }, 0)
    }

    func testDisabledSleepKeepsFullAwakeTrajectoryBitwise() throws {
        try requireDeterministicProcess()
        var legacy = try World(bodies: [kernel(velocity: Vec2(x: 0.001, y: 0))])
        var disabled = try World(bodies: [kernel(velocity: Vec2(x: 0.001, y: 0))], configuration: configuration(enabled: false))
        for _ in 0..<24 {
            let a = successfulStep(&legacy), b = successfulStep(&disabled)
            XCTAssertEqual(exact(a), exact(b))
            XCTAssertEqual(exact(legacy.bodies[0].kernel.state), exact(disabled.bodies[0].kernel.state))
        }
        XCTAssertFalse(disabled.sleepingBodies[0])
    }

    func testConnectedRealBodiesEnterTogetherAndAnInputWakesBoth() throws {
        let knots = try asset().nozzle.knot
        var world = try World(bodies: [kernel(), kernel(offset: 0.5)], configuration: configuration())
        try world.connectBalloons(WorldNozzleAnchor(body: 0, knot: (knots[0], knots[1])),
                                  WorldNozzleAnchor(body: 1, knot: (knots[0], knots[1])),
                                  stiffness: 1, dampingRatio: 0.9, activationLength: 0.001)
        try settle(&world)
        XCTAssertEqual(world.sleepingBodies, [true, true])
        let before = world.bodies[0].kernel.state.positions
        world.setGrab(GrabConstraint(vertex: 0, target: before[0] + Vec2(x: 0.0001, y: 0), compliance: 0.01), body: 0)
        let result = successfulStep(&world)
        XCTAssertEqual(world.sleepingBodies, [false, false])
        XCTAssertEqual(result.segments.flatMap(\.sleepWokenBodies), [0, 1])
        XCTAssertEqual(world.connections.bands.count, 1)
        XCTAssertTrue(result.segments.contains { !$0.islandSolves.isEmpty })
    }

    func testApproachingAwakeBodyWakesSleepingGeometryBeforeContactCommit() throws {
        let first = try kernel()
        let width = first.state.positions.map(\.x).max()! - first.state.positions.map(\.x).min()!
        var world = try World(bodies: [first, kernel(offset: width + 0.012, velocity: Vec2(x: -0.01, y: 0))], configuration: configuration())
        var slept = false, woke = false
        for _ in 0..<900 {
            let result = successfulStep(&world)
            slept = slept || world.sleepingBodies[0]
            if slept && result.segments.contains(where: { $0.sleepWokenBodies.contains(0) }) {
                XCTAssertFalse(world.sleepingBodies[0])
                XCTAssertTrue(result.segments.contains { $0.islands.contains([0, 1]) })
                XCTAssertNil(world.endStateViolation(world.bodies.map { $0.kernel.state.positions }))
                woke = true
                break
            }
        }
        XCTAssertTrue(slept, "stationary real body must first enter sleep")
        XCTAssertTrue(woke, "approach must actually wake the body and solve its joint island")
    }

    func testStationaryWindowStreamPreservesSleepButMovingWindowWakes() throws {
        let body = try kernel()
        let left = body.state.positions.map(\.x).min()!
        let rectangle = WindowRectangle(left: left - 0.05, right: left - 0.02, bottom: -1, top: 1)
        var config = configuration()
        config.windows = [KinematicWindow(radius: 0, keyframes: [WindowKeyframe(time: 0, rectangle: rectangle)])]
        var world = try World(bodies: [body], configuration: config)
        try settle(&world)
        try world.streamWindow(at: 0, rectangle: rectangle, until: world.time + h)
        XCTAssertTrue(successfulStep(&world).segments.allSatisfy { $0.islandSolves.isEmpty })
        var moved = rectangle
        moved.left += 0.001
        moved.right += 0.001
        try world.streamWindow(at: 0, rectangle: moved, until: world.time + h)
        let result = successfulStep(&world)
        XCTAssertFalse(world.sleepingBodies[0])
        XCTAssertEqual(result.segments.flatMap(\.sleepWokenBodies), [0])
    }

    func testFailedSegmentDoesNotCommitWakeOrQuietTimer() throws {
        var world = try World(bodies: [kernel()], configuration: configuration())
        try settle(&world)
        let before = world.time
        let quiet = world.sleepQuietSeconds
        let sleeping = world.sleepingBodies
        if case .failed = world.advanceSegment(h: h, gravity: Vec2(x: 0, y: -1e20), splitDepth: 0) {
            XCTAssertEqual(world.time, before)
            XCTAssertEqual(world.sleepQuietSeconds, quiet)
            XCTAssertEqual(world.sleepingBodies, sleeping)
        } else {
            XCTFail("fixture must exercise an actual rejected segment")
        }
    }

    func testRejectedCoreCommandsDoNotWakeAnOtherwiseSleepingBody() throws {
        var world = try World(bodies: [kernel()], configuration: configuration())
        try settle(&world)
        let quiet = world.sleepQuietSeconds
        XCTAssertThrowsError(try world.insertWindow(KinematicWindow(radius: 0, keyframes: [
            WindowKeyframe(time: world.time, rectangle: WindowRectangle(left: 1, right: 0, bottom: -1, top: 1))
        ])))
        XCTAssertThrowsError(try world.pin(body: 20, at: .zero, dampingRatio: 0.9))
        XCTAssertEqual(world.sleepQuietSeconds, quiet)
        XCTAssertEqual(world.sleepingBodies, [true])
        let result = successfulStep(&world)
        XCTAssertTrue(result.segments.allSatisfy { $0.islandSolves.isEmpty && $0.sleepWokenBodies.isEmpty })
    }

    func testSleepingAndWakeCommitsMatchBoundedParallelWorkersBitwise() throws {
        try requireDeterministicProcess()
        var serial = try World(bodies: [kernel(), kernel(offset: 0.5)], configuration: configuration())
        var parallel = try World(bodies: [kernel(), kernel(offset: 0.5)], configuration: configuration(workers: 2))
        var entered = false
        for _ in 0..<360 {
            let a = successfulStep(&serial), b = successfulStep(&parallel)
            XCTAssertEqual(exact(a), exact(b))
            XCTAssertEqual(serial.sleepingBodies, parallel.sleepingBodies)
            XCTAssertEqual(exact(serial.bodies.map { $0.kernel.state }), exact(parallel.bodies.map { $0.kernel.state }))
            if serial.sleepingBodies.allSatisfy({ $0 }) { entered = true; break }
        }
        XCTAssertTrue(entered)
        serial.setFill(0.501, body: 0)
        parallel.setFill(0.501, body: 0)
        XCTAssertEqual(exact(successfulStep(&serial)), exact(successfulStep(&parallel)))
        XCTAssertEqual(serial.sleepingBodies, [false, false])
        XCTAssertEqual(parallel.sleepingBodies, [false, false])
    }

    func testProductBridgeConsumesSleepSettingAndGasInputWakes() throws {
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.inflatePlacement = .nozzle
        settings.deflatePlacement = .nozzleRemove
        settings.autoInflatePlacement = .nozzle
        settings.singleInflateVolume = 0.001
        settings.balloonSleepOptions = BalloonSleepOptions(enabled: true, stillSeconds: 0.5)
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: asset())], settings: settings)
        var initialMoles: Double?
        var finalMoles: Double?
        for _ in 0..<360 {
            let frame = try scene.step(realElapsed: h, maxSubsteps: 1)
            if initialMoles == nil { initialMoles = frame.bodies.first?.totalMoles }
            finalMoles = frame.bodies.first?.totalMoles
            if scene.sleepingBalloonIDs() == [1] { break }
        }
        XCTAssertEqual(initialMoles, finalMoles, "tied product gas must remain present and unchanged before input")
        XCTAssertEqual(scene.sleepingBalloonIDs(), [1], "committed sleep readings: \(scene.balloonSleepReadings())")
        let sleepEligibility = try XCTUnwrap(scene.balloonSleepDiagnostics().first)
        XCTAssertEqual(sleepEligibility.blockedReasonMask, 0)
        XCTAssertEqual(sleepEligibility.componentBlockedReasonMask, 0)
        XCTAssertGreaterThanOrEqual(sleepEligibility.quietSeconds, 0.5)
        XCTAssertTrue(sleepEligibility.converged && sleepEligibility.sleeping)
        XCTAssertLessThanOrEqual(sleepEligibility.maximumParticleSpeed, 1e-4)
        XCTAssertLessThanOrEqual(sleepEligibility.maximumDisplacementSpeed, 1e-4)
        _ = try scene.step(realElapsed: h, maxSubsteps: 1, commands: [.inflate(id: 1, mode: .once, cursor: nil)])
        XCTAssertTrue(scene.sleepingBalloonIDs().isEmpty)
        let inputEligibility = try XCTUnwrap(scene.balloonSleepDiagnostics().first)
        XCTAssertNotEqual(inputEligibility.blockedReasonMask & (UInt64(1) << 13), 0)
        XCTAssertEqual(inputEligibility.quietSeconds, 0)
        settings.balloonSleepOptions = BalloonSleepOptions(enabled: false, stillSeconds: 0.5)
        _ = try scene.step(realElapsed: h, maxSubsteps: 1, commands: [.applySettings(settings)])
        XCTAssertTrue(scene.sleepingBalloonIDs().isEmpty)
    }

    func testProductStaticWindowHistoryAccumulatesQuietTimeAndNewAppearanceWakes() throws {
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.inflatePlacement = .nozzle
        settings.deflatePlacement = .nozzleRemove
        settings.autoInflatePlacement = .nozzle
        settings.balloonSleepOptions = BalloonSleepOptions(enabled: true, stillSeconds: 0.5)
        let display = DisplayRegion(id: 1, frame: BoardRect(x: -2, y: -2, width: 4, height: 4))
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: asset(), layer: .behind, layerIsExplicit: true)], settings: settings)
        func obstacles(previous: BoardRect?) -> ObstacleSnapshot {
            ObstacleSnapshot(displays: [display], windows: [WindowObstacle(id: 9, frame: display.frame, previousFrame: previous)])
        }
        var time = 0.0
        var initialMoles: Double?
        var maximumQuietSeconds = 0.0
        for tick in 0..<360 {
            let frame = try scene.step(realElapsed: h, maxSubsteps: 1,
                                       obstacles: obstacles(previous: tick == 0 ? nil : display.frame))
            XCTAssertEqual(frame.substeps, 1)
            XCTAssertGreaterThan(frame.committedSegments, 0)
            XCTAssertEqual(frame.worldTime, time + h, accuracy: 1e-12)
            time = frame.worldTime
            let moles = try XCTUnwrap(frame.bodies.first?.totalMoles)
            if let initialMoles { XCTAssertEqual(moles, initialMoles) } else { initialMoles = moles }
            let reading = try XCTUnwrap(scene.balloonSleepDiagnostics().first)
            maximumQuietSeconds = max(maximumQuietSeconds, reading.quietSeconds)
            if frame.sleepingBalloonIDs == [1] { break }
        }
        XCTAssertGreaterThanOrEqual(maximumQuietSeconds, 0.5)
        XCTAssertEqual(scene.sleepingBalloonIDs(), [1], "static-history eligibility: \(scene.balloonSleepDiagnostics())")
        let reappeared = try scene.step(realElapsed: h, maxSubsteps: 1, obstacles: obstacles(previous: nil))
        XCTAssertEqual(reappeared.worldTime, time + h, accuracy: 1e-12)
        XCTAssertGreaterThan(reappeared.committedSegments, 0)
        XCTAssertTrue(reappeared.sleepingBalloonIDs.isEmpty)
        let wake = try XCTUnwrap(scene.balloonSleepDiagnostics().first)
        XCTAssertTrue(wake.pendingWakeApplied)
        // Appearance resets before solving; this successfully committed quiet piece then contributes h.
        XCTAssertEqual(wake.quietSeconds, h)
        XCTAssertEqual(reappeared.bodies.first?.totalMoles, initialMoles)
        let continued = try scene.step(realElapsed: h, maxSubsteps: 1, obstacles: obstacles(previous: display.frame))
        XCTAssertEqual(continued.worldTime, reappeared.worldTime + h, accuracy: 1e-12)
        XCTAssertGreaterThan(continued.committedSegments, 0)
        XCTAssertEqual(try XCTUnwrap(scene.balloonSleepDiagnostics().first).quietSeconds, 2 * h)
    }

    func testPassiveTiedNozzleReadingDoesNotBlockSleepButEveryGasTransferDoes() {
        var input = WorldGasPieceInput()
        input.nozzleFlow = WorldGasNozzleFlow(origin: .zero, axis: Vec2(x: 0, y: -1),
                                             speed: 10, diameter: 0.01, openOutflow: 0)
        XCTAssertFalse(World.sleepGasInputActive(input))
        input.openOutflow = -1e-8
        XCTAssertTrue(World.sleepGasInputActive(input))
        input.openOutflow = 0
        input.scheduled = 1e-8
        input.skinLeak = -1e-8
        input.total = 0
        XCTAssertTrue(World.sleepGasInputActive(input), "balanced input still changes gas and does work")
        input = WorldGasPieceInput()
        input.vented = 1e-8
        XCTAssertTrue(World.sleepGasInputActive(input))
    }
}
