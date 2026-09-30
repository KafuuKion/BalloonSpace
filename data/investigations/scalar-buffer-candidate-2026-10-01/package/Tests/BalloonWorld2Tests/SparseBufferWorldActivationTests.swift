import Foundation
import XCTest
@testable import BalloonWorld2

final class SparseBufferWorldActivationTests: XCTestCase {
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

    private func groupedWorld(_ groups: [Int], enabled: Bool, cap: Int = 4, buffered: Bool = false, valuesTrace: ValuesTrace? = nil) throws -> World {
        var bodies: [Kernel] = []
        for (cluster, count) in groups.enumerated() { for member in 0..<count {
            var body = try strip()
            body.state.positions = body.state.positions.map { $0 + Vec2(x: Double(cluster) * 0.1 + Double(member) * 0.010005, y: 0) }
            bodies.append(body)
        } }
        var config = WorldConfiguration()
        config.islandParallelism = cap
        config.cohortAssemblyParallelism = enabled
        config.sparseBaseValuesBuffered = buffered
        if let valuesTrace { config.sparseBaseValuesObserver = { valuesTrace.append($0, $1) } }
        return try World(bodies: bodies, configuration: config)
    }

    private final class ValuesTrace: @unchecked Sendable {
        private let lock = NSLock()
        private var rows: [[Bool]] = []
        func append(_ mode: Bool, _ fold: Bool) { lock.lock(); defer { lock.unlock() }; rows.append([mode, fold]) }
        func values() -> [[Bool]] { lock.lock(); defer { lock.unlock() }; return rows }
    }
    func testActualWorldSparseSolveUsesRequestedModeWithCohortOn() throws {
        guard ProcessInfo.processInfo.activeProcessorCount >= 4 else { throw XCTSkip("Four active CPUs required") }
        let aTrace = ValuesTrace(), bTrace = ValuesTrace()
        let baseline = try groupedWorld([2, 2], enabled: true, buffered: false, valuesTrace: aTrace)
        let candidate = try groupedWorld([2, 2], enabled: true, buffered: true, valuesTrace: bTrace)
        let initial = baseline.bodies.map(\.kernel.state.positions)
        var target = initial
        target[0] = target[0].map { $0 + Vec2(x: 0.00003, y: 0) }
        let a = baseline.solveSegment(initialIterate: initial, inertialTarget: target, h: 1.0 / 240)
        let b = candidate.solveSegment(initialIterate: initial, inertialTarget: target, h: 1.0 / 240)
        XCTAssertTrue(a.stopReason.isSuccess); XCTAssertTrue(b.stopReason.isSuccess)
        XCTAssertEqual(a.islands.map(\.count).sorted(), [2, 2])
        XCTAssertEqual(a.islandSolves.filter { !$0.superseded }.map { $0.bodies.count }.sorted(), [2, 2])
        XCTAssertEqual(exactSnapshot(a), exactSnapshot(b))
        XCTAssertFalse(aTrace.values().isEmpty); XCTAssertFalse(bTrace.values().isEmpty)
        XCTAssertTrue(aTrace.values().allSatisfy { !$0[0] }); XCTAssertTrue(bTrace.values().allSatisfy { $0[0] })
        baseline.releaseCohortAssemblyResources(); candidate.releaseCohortAssemblyResources()
    }
}
