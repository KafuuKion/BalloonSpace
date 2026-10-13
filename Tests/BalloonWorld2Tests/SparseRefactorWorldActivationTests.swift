import Foundation
import XCTest
@testable import BalloonWorld2

final class SparseRefactorWorldActivationTests: XCTestCase {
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

    private final class Trace: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [SparseNumericSessionEvent] = []
        func append(_ row: SparseNumericSessionEvent) { lock.lock(); stored.append(row); lock.unlock() }
        func rows() -> [SparseNumericSessionEvent] { lock.lock(); defer { lock.unlock() }; return stored }
    }
    private func groupedWorld(refactor: Bool, cohort: Bool, cap: Int = 4, capacity: Int = 16, reuse: Bool = true, trace: Trace) throws -> World {
        var bodies: [Kernel] = []
        for cluster in 0..<2 { for member in 0..<2 {
            var body = try strip()
            body.state.positions = body.state.positions.map { $0 + Vec2(x: Double(cluster) * 0.1 + Double(member) * 0.010005, y: 0) }
            bodies.append(body)
        } }
        var config = WorldConfiguration()
        config.islandParallelism = cap; config.cohortAssemblyParallelism = cohort
        config.patternCacheCapacity = capacity; config.sparseBaseValuesBuffered = true
        config.sparseNumericRefactorEnabled = refactor; config.sparseNumericReuseStorage = reuse
        config.sparseNumericObserver = { trace.append($0) }
        return try World(bodies: bodies, configuration: config)
    }
    private func target(_ world: World) -> [[Vec2]] {
        var result = world.bodies.map(\.kernel.state.positions)
        result[0] = result[0].map { $0 + Vec2(x: -0.0002, y: 0) }
        return result
    }
    func testActualWorldModesCapsCacheLifetimesAndRestartUseRefactor() throws {
        guard SparseBackend.selected == .accelerate else { throw XCTSkip("Accelerate session required") }
        guard ProcessInfo.processInfo.activeProcessorCount >= 4 else { throw XCTSkip("Four active CPUs required") }
        // Cohort OFF uses serial invocation, keeping the existing cache ownership contract.
        for (cap, cohort, capacity) in [(1, false, 0), (2, true, 1), (3, true, 16), (4, true, 0)] {
            let traces = [Trace(), Trace(), Trace()]
            let worlds = try (0..<3).map { mode in try groupedWorld(refactor: mode > 0, cohort: cohort, cap: cap,
                capacity: capacity, reuse: mode == 2, trace: traces[mode]) }
            let initial = worlds[0].bodies.map(\.kernel.state.positions), desired = target(worlds[0])
            for _ in 0..<2 {
                let results = worlds.map { $0.solveSegment(initialIterate: initial, inertialTarget: desired, h: 1.0 / 240) }
                XCTAssertTrue(results.allSatisfy { $0.stopReason.isSuccess })
                XCTAssertEqual(results[0].islands.map(\.count).sorted(), [2, 2])
                XCTAssertEqual(exactSnapshot(results[0]), exactSnapshot(results[1]))
                XCTAssertEqual(exactSnapshot(results[0]), exactSnapshot(results[2]))
                worlds.forEach { $0.releaseCohortAssemblyResources() }
            }
            let cold = traces[0].rows().filter { $0.operation == .coldFactor }
            let owned = traces[1].rows().filter { $0.operation == .factor }
            let reused = traces[2].rows().filter { $0.operation == .refactor }
            XCTAssertFalse(cold.isEmpty); XCTAssertFalse(owned.isEmpty)
            XCTAssertFalse(reused.isEmpty, "Factor-only activation does not prove Refactor")
            XCTAssertTrue(cold.allSatisfy { $0.backend == .accelerate && $0.source == .worldMain && !$0.reuseEnabled })
            XCTAssertTrue(owned.allSatisfy { $0.backend == .accelerate && $0.source == .worldMain && !$0.reuseEnabled })
            XCTAssertFalse(traces[1].rows().contains { $0.operation == .refactor })
            XCTAssertTrue(reused.allSatisfy { $0.backend == .accelerate && $0.source == .worldMain && $0.reuseEnabled })
            XCTAssertTrue(traces[1].rows().contains { $0.operation == .close })
            XCTAssertTrue(traces[2].rows().contains { $0.operation == .close })
            worlds.forEach { $0.releaseCohortAssemblyResources() }
        }
    }
    func testWorldFrictionPredictionSharesMainCSCAndUsesSameSessionSequentially() throws {
        guard SparseBackend.selected == .accelerate else { throw XCTSkip("Accelerate session required") }
        var outputs: [String] = []
        for mode in 0..<3 {
            let enabled = mode > 0
            let trace = Trace()
            let world = try groupedWorld(refactor: enabled, cohort: true, reuse: mode == 2, trace: trace)
            defer { world.releaseCohortAssemblyResources() }
            let layout = world.makeLayout(bodyIndices: [0], external: [])
            let positions = world.islandPositions(layout: layout, bodyPositions: [world.bodies[0].kernel.state.positions], external: [])
            let dof = layout.dofByParticle[0]
            var gradient = Array(repeating: 0.0, count: layout.dofCount); gradient[dof] = 0.1
            let system = GlobalEnergySystem(energy: 0, gradient: gradient, baseGradient: gradient, rows: [],
                baseDiagonal: Array(repeating: 2, count: layout.dofCount),
                dragOffDiagonal: layout.includeDragCoupling ? Array(repeating: 0, count: layout.dofCount / 2) : [], lowRankRows: [])
            var pattern = try XCTUnwrap(Kernel.makeGlobalSparsePattern(rowDOFs: layout.rowDOFs, dofCount: layout.dofCount,
                includeDragCoupling: layout.includeDragCoupling, backend: .accelerate))
            defer { WorldPatternCache.release(pattern) }
            let session = enabled ? try XCTUnwrap(SparseNumericFactorSession(pattern: pattern, dimension: layout.dofCount, reuseNumeric: mode == 2)) : nil
            defer { session?.close() }
            let exact = try XCTUnwrap(Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern,
                bufferedBaseValues: true, numericSession: session, numericObserver: { trace.append($0) }, numericSource: .worldMain))
            let row = FrictionRow(frame: FrictionFrame(particles: [0], coefficients: [1],
                startPositions: [positions[0] - Vec2(x: 0.01, y: 0)], normal: Vec2(x: 0, y: 1),
                tangent: Vec2(x: 1, y: 0), normalForce: 1), mu: 0.1, creepSpeed: 1, h: 0.001)
            let starts = pattern.columnStarts, indices = pattern.rowIndices
            let direction = world.frictionDirection(system: system, friction: [row], positions: positions, layout: layout,
                pattern: &pattern, exact: exact.solution, numericSession: session)
            XCTAssertGreaterThan(direction.predicted, 0)
            XCTAssertEqual(pattern.columnStarts, starts); XCTAssertEqual(pattern.rowIndices, indices)
            let observed = trace.rows().filter { $0.source == .worldFriction }
            XCTAssertFalse(observed.isEmpty)
            XCTAssertTrue(observed.allSatisfy { $0.operation == (mode == 2 ? .refactor : (mode == 1 ? .factor : .coldFactor)) })
            outputs.append(exactSnapshot(direction))
        }
        XCTAssertEqual(outputs[0], outputs[1]); XCTAssertEqual(outputs[0], outputs[2])
    }
    private final class Frozen: @unchecked Sendable { let world: World; init(_ world: World) { self.world = world } }
    private final class Results: @unchecked Sendable {
        private let lock = NSLock(); private var values: [Int: WorldSegmentSolution] = [:]
        func store(_ result: WorldSegmentSolution, at index: Int) { lock.lock(); values[index] = result; lock.unlock() }
        func ordered() -> [WorldSegmentSolution] { lock.lock(); defer { lock.unlock() }; return values.keys.sorted().map { values[$0]! } }
    }
    func testSharedWorldCopiesUseExistingLeaseWithDistinctIslandSessions() throws {
        guard SparseBackend.selected == .accelerate, ProcessInfo.processInfo.activeProcessorCount >= 4 else { throw XCTSkip("Accelerate/four CPUs required") }
        let trace = Trace()
        let original = try groupedWorld(refactor: true, cohort: true, trace: trace)
        let copy = original
        let initial = original.bodies.map(\.kernel.state.positions), desired = target(original)
        let worlds = [Frozen(original), Frozen(copy)], results = Results(), done = DispatchGroup()
        for index in 0..<2 {
            done.enter()
            Thread { results.store(worlds[index].world.solveSegment(initialIterate: initial, inertialTarget: desired, h: 1.0 / 240), at: index); done.leave() }.start()
        }
        guard done.wait(timeout: .now() + 20) == .success else { XCTFail("World-copy lease timeout; external process timeout must terminate this gate"); return }
        let values = results.ordered(); XCTAssertEqual(values.count, 2)
        if values.count == 2 { XCTAssertEqual(exactSnapshot(values[0]), exactSnapshot(values[1])) }
        XCTAssertTrue(trace.rows().contains { $0.operation == .refactor })
        original.releaseCohortAssemblyResources(); XCTAssertEqual(copy.cohortAssemblyHelperCount, 0)
        _ = copy.solveSegment(initialIterate: initial, inertialTarget: desired, h: 1.0 / 240)
        XCTAssertTrue(trace.rows().contains { $0.operation == .close })
        copy.releaseCohortAssemblyResources()
    }
}
