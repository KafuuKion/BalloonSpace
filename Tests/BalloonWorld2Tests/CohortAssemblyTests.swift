import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

// Numerical reference and lifecycle checks for the internal assembly experiment.
final class CohortAssemblyTests: XCTestCase {
    private func strip() throws -> Kernel {
        let rail0 = (0...4).map { Vec2(x: Double($0) * 0.01 / 4.0, y: 0) }
        let positions = rail0 + rail0.map { $0 + Vec2(x: 0, y: 0.001) }
        let n = rail0.count
        var ring = [0] + Array(n..<(2 * n)) + Array((1..<n).reversed())
        if Geometry.signedArea(positions: positions, indices: ring) < 0 { ring.reverse() }
        var triangles: [TriangleShapeConstraint] = []
        for j in 0..<(n - 1) {
            for var vertices in [[j, n + j, n + j + 1], [j, n + j + 1, j + 1]] {
                if Geometry.signedArea(positions: positions, indices: vertices) < 0 { vertices.swapAt(1, 2) }
                triangles.append(try TriangleShapeConstraint(i0: vertices[0], i1: vertices[1], i2: vertices[2],
                                                             referencePositions: positions, shearModulusMu2D: 60))
            }
        }
        let area = abs(Geometry.signedArea(positions: positions, indices: ring))
        let reference = ReferenceShape(restPositions: positions,
                                       rings: [Ring(indices: ring, role: .outer)],
                                       distanceConstraints: [], angleConstraints: [],
                                       fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area),
                                       neck: nil, triangleConstraints: triangles)
        let state = ParticleState(positions: positions, velocities: Array(repeating: .zero, count: positions.count),
                                  inverseMasses: Array(repeating: 1e4, count: positions.count))
        return try Kernel(state: state, reference: reference,
                          parameters: KernelParameters(dampingRate: 0, materialRelaxationTime: 0.04))
    }


    private func kernel(_ shape: String = "round") throws -> Kernel {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\(shape).balloonmesh")))
        return try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
    }
    private final class ScheduleTrace: @unchecked Sendable {
        private let lock = NSLock()
        private var events: [[[Int]]] = []
        func append(_ counts: [Int], _ budgets: [Int]) { lock.lock(); defer { lock.unlock() }; events.append([counts, budgets]) }
        func snapshot() -> [[[Int]]] { lock.lock(); defer { lock.unlock() }; return events }
    }
    private final class FrozenWorld: @unchecked Sendable {
        let value: World
        init(_ value: World) { self.value = value }
    }
    private final class SolveResults: @unchecked Sendable {
        private let lock = NSLock()
        private var rows: [WorldSegmentSolution?] = [nil, nil]
        func store(_ value: WorldSegmentSolution, index: Int) { lock.lock(); defer { lock.unlock() }; rows[index] = value }
        func values() -> [WorldSegmentSolution] { lock.lock(); defer { lock.unlock() }; return rows.compactMap { $0 } }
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



    private func groupedWorld(_ groups: [Int], enabled: Bool, cap: Int = 4, trace: ScheduleTrace? = nil) throws -> World {
        var bodies: [Kernel] = []
        for (cluster, count) in groups.enumerated() { for member in 0..<count {
            var body = try strip()
            body.state.positions = body.state.positions.map { $0 + Vec2(x: Double(cluster) * 0.1 + Double(member) * 0.010005, y: 0) }
            bodies.append(body)
        } }
        var config = WorldConfiguration()
        config.islandParallelism = cap
        config.cohortAssemblyParallelism = enabled
        if let trace { config.cohortScheduleObserver = { trace.append($0, $1) } }
        return try World(bodies: bodies, configuration: config)
    }

    func testBudgetsAndRealPendingGroupsPreserveExactSegmentResults() throws {
        guard ProcessInfo.processInfo.activeProcessorCount >= 4 else { throw XCTSkip("Needs four active CPUs for fixed four-lane schedule assertions") }
        for (counts, expected) in [([2, 2], [2, 2]), ([3, 1], [3, 1]), ([2, 1, 1], [2, 1, 1]), ([1, 1, 1, 1], [1, 1, 1, 1])] {
            XCTAssertEqual(BoundedAssemblyTeam.budgets(bodyCounts: counts, cap: 4), expected)
            let trace = ScheduleTrace()
            let baseline = try groupedWorld(counts, enabled: false), optimized = try groupedWorld(counts, enabled: true, trace: trace)
            let initial = baseline.bodies.map(\.kernel.state.positions)
            let a = baseline.solveSegment(initialIterate: initial, inertialTarget: initial, h: 1.0 / 240)
            let b = optimized.solveSegment(initialIterate: initial, inertialTarget: initial, h: 1.0 / 240)
            XCTAssertTrue(a.stopReason.isSuccess)
            XCTAssertEqual(exactSnapshot(a), exactSnapshot(b))
            XCTAssertTrue(trace.snapshot().contains { $0[0] == counts && $0[1] == expected }, "Must observe actual pending group sizes")
            if counts == [1, 1, 1, 1] { XCTAssertEqual(optimized.cohortAssemblyHelperCount, 0) }
            else { XCTAssertEqual(optimized.cohortAssemblyHelperCount, expected.reduce(0, +) - expected.count) }
            optimized.releaseCohortAssemblyResources()
            XCTAssertEqual(optimized.cohortAssemblyHelperCount, 0)
        }
        let capEight = try groupedWorld([2, 2], enabled: true, cap: 8)
        let x = capEight.bodies.map(\.kernel.state.positions)
        _ = capEight.solveSegment(initialIterate: x, inertialTarget: x, h: 1.0 / 240)
        XCTAssertEqual(capEight.cohortAssemblyHelperCount, 0)
    }

    func testActiveContactFullAndScalarAssemblyPreparedAndUnprepared() throws {
        let baseline = try groupedWorld([2], enabled: false), optimized = try groupedWorld([2], enabled: true)
        let initial = baseline.bodies.map(\.kernel.state.positions)
        let aLayout = baseline.makeLayout(bodyIndices: [0, 1], external: []), bLayout = optimized.makeLayout(bodyIndices: [0, 1], external: [])
        let positions = baseline.islandPositions(layout: aLayout, bodyPositions: initial, external: [])
        let preparedA = aLayout.bodyIndices.indices.map { baseline.bodies[$0].kernel.prepareFrozenDampingJacobians(substepStart: initial[$0], dofByParticle: aLayout.bodyDOFMaps[$0]) }
        let preparedB = bLayout.bodyIndices.indices.map { optimized.bodies[$0].kernel.prepareFrozenDampingJacobians(substepStart: initial[$0], dofByParticle: bLayout.bodyDOFMaps[$0]) }
        XCTAssertTrue(preparedA.allSatisfy { $0 != nil }); XCTAssertTrue(preparedB.allSatisfy { $0 != nil })
        let team = BoundedAssemblyTeam()
        do {
            let session = team.acquire(budgets: [2])
            for prepared in [false, true] { for scalar in [false, true] {
                let a = baseline.assemble(layout: aLayout, positions: positions, substepStart: initial, inertialTarget: initial, h: 1.0 / 240, energyOnly: scalar, preparedFrozenDamping: prepared ? preparedA : nil)
                let b = optimized.assemble(layout: bLayout, positions: positions, substepStart: initial, inertialTarget: initial, h: 1.0 / 240, energyOnly: scalar, preparedFrozenDamping: prepared ? preparedB : nil, assemblyCohort: session.cohort(0))
                XCTAssertTrue(a.system.energy.isFinite)
                if !scalar { XCTAssertGreaterThan(a.counts.crossRows, 0) }
                XCTAssertEqual(exactSnapshot(a), exactSnapshot(b))
            } }
        }
        team.stopHelpers(); XCTAssertEqual(team.helperCount, 0)
    }

    func testDifferentCompletionOrderGenerationsAndPersistentRestart() {
        let team = BoundedAssemblyTeam()
        let firstHelper = DispatchSemaphore(value: 0)
        do {
            let session = team.acquire(budgets: [2])
            let rows = session.cohort(0).map(count: 4) { task -> Int in
                if task == 1 { firstHelper.signal() }
                if task == 0 && firstHelper.wait(timeout: .now() + 3) != .success { return -1 }
                return task
            }
            XCTAssertEqual(rows, [0, 1, 2, 3])
            for generation in 0..<100 { XCTAssertEqual(session.cohort(0).map(count: 4) { generation * 100 + $0 }, (0..<4).map { generation * 100 + $0 }) }
        }
        XCTAssertEqual(team.helperCount, 1)
        team.stopHelpers(); XCTAssertEqual(team.helperCount, 0)
        do { let session = team.acquire(budgets: [4]); XCTAssertEqual(session.cohort(0).map(count: 8) { $0 }, Array(0..<8)) }
        XCTAssertEqual(team.helperCount, 3)
        team.stopHelpers(); XCTAssertEqual(team.helperCount, 0)
        weak var weakTeam: BoundedAssemblyTeam?
        do { let temporary = BoundedAssemblyTeam(); weakTeam = temporary; let session = temporary.acquire(budgets: [2]); _ = session.cohort(0).map(count: 2) { $0 } }
        XCTAssertNil(weakTeam, "Thread closures must not retain the owning team")
    }

    func testWorldCopiesLeaseBeforeSharedCacheUseAndReleaseWake() throws {
        guard ProcessInfo.processInfo.activeProcessorCount >= 4 else { throw XCTSkip("Needs four active CPUs") }
        var original = try groupedWorld([2, 2], enabled: true)
        let copy = original
        let x = original.bodies.map(\.kernel.state.positions)
        let holders = [FrozenWorld(original), FrozenWorld(copy)]
        let results = SolveResults(), done = DispatchGroup()
        for index in 0..<2 {
            done.enter()
            Thread { results.store(holders[index].value.solveSegment(initialIterate: x, inertialTarget: x, h: 1.0 / 240), index: index); done.leave() }.start()
        }
        guard done.wait(timeout: .now() + 20) == .success else { XCTFail("Concurrent copied-World leases did not complete within 20s"); return }
        let rows = results.values()
        XCTAssertEqual(rows.count, 2)
        if rows.count == 2 { XCTAssertTrue(rows[0].stopReason.isSuccess); XCTAssertEqual(exactSnapshot(rows[0]), exactSnapshot(rows[1])) }
        XCTAssertEqual(original.cohortAssemblyHelperCount, 2)
        original.releaseCohortAssemblyResources()
        XCTAssertEqual(copy.cohortAssemblyHelperCount, 0, "World value copies share the joined team")
        _ = copy.solveSegment(initialIterate: x, inertialTarget: x, h: 1.0 / 240)
        XCTAssertEqual(original.cohortAssemblyHelperCount, 2, "Wake must create new helper loops lazily")
        original.configureCohortAssemblyParallelism(false)
        XCTAssertEqual(copy.cohortAssemblyHelperCount, 0)
        _ = original.solveSegment(initialIterate: x, inertialTarget: x, h: 1.0 / 240)
        XCTAssertEqual(original.cohortAssemblyHelperCount, 0)
    }
    func testFourRealMeshCollisionChainUsesCohortsAndMatchesFrozenBaseline() throws {
        guard ProcessInfo.processInfo.environment["VECLIB_MAXIMUM_THREADS"] == "1" else { throw XCTSkip("Requires VECLIB_MAXIMUM_THREADS=1 request before startup") }
        guard ProcessInfo.processInfo.activeProcessorCount > 1 else { throw XCTSkip("Needs multiple active CPUs") }
        // Adapted to direct World from the previously executed FourBallCollisionProbe allocation-cost fixture.
        // Reuses shape order, 2mm gaps, bottom5mm, right-end window and 0.36m/s first-body grab.
        // Default Kernel/settings and explicit World ground/friction replace the facade/settings snapshot; not replay.
        let shapes = ["bunny", "donut", "heart", "bunny"]
        let schedule = ScheduleTrace(), assembly = ScheduleTrace(), baselineTrace = TrialTrace(), optimizedTrace = TrialTrace()
        func world(enabled: Bool, trace: TrialTrace) throws -> World {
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
            config.islandParallelism = 4 // Both arms keep identical existing outer scheduling configuration.
            config.cohortAssemblyParallelism = enabled
            config.boundaryDrag = .decision270
            config.ground = Ground(y: 0)
            config.balloonFriction = 0.6
            config.windowFriction = 0.6
            config.windows = [KinematicWindow(radius: 0, keyframes: [WindowKeyframe(time: 0, rectangle: WindowRectangle(left: nextLeft + 0.006, right: nextLeft + 0.256, bottom: 0, top: top + 0.04))])]
            config.lineSearchTrialObserver = { trace.append($0) }
            if enabled { config.cohortScheduleObserver = { schedule.append($0, $1) }; config.cohortAssemblyObserver = { assembly.append([$0], [$1]) } }
            return try World(bodies: bodies, configuration: config)
        }
        var baseline = try world(enabled: false, trace: baselineTrace), optimized = try world(enabled: true, trace: optimizedTrace)
        let anchor = baseline.bodies[0].kernel.state.positions.reduce(Vec2.zero, +) / Double(baseline.bodies[0].kernel.state.positions.count)
        baseline.beginHand(.grab, HandAnchor.grab(kernel: baseline.bodies[0].kernel, point: anchor, gravity: 0), body: 0)
        optimized.beginHand(.grab, HandAnchor.grab(kernel: optimized.bodies[0].kernel, point: anchor, gravity: 0), body: 0)
        var contactRows = 0, maximumIsland = 0, trialCount = 0
        // Independent outer islands can observe trials in different interleavings. Preserve every per-island order.
        func perIsland(_ trials: [WorldLineSearchTrial]) -> String {
            let groups = Dictionary(grouping: trials, by: \.island)
            return groups.keys.sorted().map { "\($0):" + exactSnapshot(groups[$0]!) }.joined(separator: "|")
        }
        let frames = ProcessInfo.processInfo.environment["BALLOON_COHORT_TRAJECTORY"] == "1" ? 600 : 32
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
            let at = baselineTrace.drain(), bt = optimizedTrace.drain()
            XCTAssertEqual(perIsland(at), perIsland(bt), "per-island actual trials frame=\(frame)")
            trialCount += at.count
            contactRows += a.segments.reduce(0) { $0 + $1.crossRows }
            maximumIsland = max(maximumIsland, a.segments.flatMap(\.islandSolves).map { $0.bodies.count }.max() ?? 0)
            print("cohort-fourmesh-timing,\(frame),\(frame % 2 == 0 ? "AB" : "BA"),\(aSeconds),\(bSeconds),\(at.count),\(bt.count)")
        }
        XCTAssertGreaterThan(contactRows, 0)
        XCTAssertGreaterThan(trialCount, 0)
        XCTAssertGreaterThan(maximumIsland, 1)
        let materialCalls = assembly.snapshot()
        XCTAssertFalse(materialCalls.isEmpty, "Must observe actual multi-lane assembly calls")
        XCTAssertTrue(materialCalls.allSatisfy { $0[0][0] >= $0[1][0] && (2...4).contains($0[1][0]) })
        let events = schedule.snapshot()
        XCTAssertTrue(events.contains { $0[1].contains(where: { $0 > 1 }) }, "Must observe a cohort requiring actual helpers")
        XCTAssertTrue(events.allSatisfy { $0[0].count >= 4 ? $0[1].allSatisfy { $0 == 1 } : $0[1].reduce(0, +) <= 4 })
        print("cohort-fourmesh-trigger rounds=\(events.count) crossRows=\(contactRows) maximumIsland=\(maximumIsland)")
        baseline.releaseCohortAssemblyResources(); optimized.releaseCohortAssemblyResources()
    }

}
