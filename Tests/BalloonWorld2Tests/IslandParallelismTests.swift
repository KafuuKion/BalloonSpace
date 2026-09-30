import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class IslandParallelismTests: XCTestCase {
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
                          parameters: KernelParameters(dampingRate: 0, materialRelaxationTime: 0))
    }


    private func world(workers: Int, offsets: [Double], product: Bool = false, cache: Int = 16) throws -> World {
        let bodies = try offsets.enumerated().map { index, offset -> Kernel in
            var kernel = try strip()
            kernel.state.positions = kernel.state.positions.map { $0 + Vec2(x: offset, y: 0) }
            kernel.state.velocities = Array(repeating: Vec2(x: 0.001 * Double(index + 1), y: 0.0002), count: kernel.state.positions.count)
            return kernel
        }
        var config = WorldConfiguration()
        config.boundaryDrag = .decision270
        config.productIslandSeed = product
        config.islandParallelism = workers
        config.patternCacheCapacity = cache
        return try World(bodies: bodies, configuration: config)
    }

    private func assertSame(_ serial: WorldSegmentSolution, _ parallel: WorldSegmentSolution, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(serial.positions, parallel.positions, file: file, line: line)
        XCTAssertEqual(serial.path, parallel.path, file: file, line: line)
        XCTAssertEqual(serial.stopReason, parallel.stopReason, file: file, line: line)
        XCTAssertEqual(serial.islands, parallel.islands, file: file, line: line)
        XCTAssertEqual(serial.islandMerges, parallel.islandMerges, file: file, line: line)
        XCTAssertEqual(serial.islandSolves, parallel.islandSolves, file: file, line: line)
        XCTAssertEqual(serial.failedIslands, parallel.failedIslands, file: file, line: line)
        XCTAssertEqual(serial.successfulIslands, parallel.successfulIslands, file: file, line: line)
        // CPU timing is observational and depends on scheduling, so it is intentionally excluded.
        XCTAssertEqual(serial.outer.map(\.energyBefore), parallel.outer.map(\.energyBefore), file: file, line: line)
        XCTAssertEqual(serial.outer.map(\.energyAfter), parallel.outer.map(\.energyAfter), file: file, line: line)
        XCTAssertEqual(serial.outer.map(\.acceptedStepScale), parallel.outer.map(\.acceptedStepScale), file: file, line: line)
    }

    func testRejectsInvalidWorkerBounds() throws {
        XCTAssertThrowsError(try world(workers: 0, offsets: [0]))
        XCTAssertThrowsError(try world(workers: 9, offsets: [0]))
    }

    func testOrderedExecutorUsesFixedBoundedLanes() {
        let count = 19, requested = 3
        let actual = min(count, requested, max(1, ProcessInfo.processInfo.activeProcessorCount))
        let result = BoundedIslandExecutor.map(count: count, maximumWorkers: requested) { task, lane in
            [task, lane ?? -1]
        }
        XCTAssertEqual(result.map { $0[0] }, Array(0..<count))
        XCTAssertEqual(result.map { $0[1] }, (0..<count).map { actual > 1 ? $0 % actual : -1 })
        XCTAssertEqual(BoundedIslandExecutor.map(count: 0, maximumWorkers: 3) { task, _ in task }, [])
    }

    func testRepeatedIndependentIslandsMatchWithColdWarmAndDisabledCaches() throws {
        for cache in [0, 1, 16] {
            var serial = try world(workers: 1, offsets: [0, 0.1, 0.2, 0.3, 0.4], cache: cache)
            var parallel = try world(workers: 3, offsets: [0, 0.1, 0.2, 0.3, 0.4], cache: cache)
            for _ in 0..<4 {
                let a = serial.step(dt: 1.0 / 240, substeps: 1, gravity: .zero)
                let b = parallel.step(dt: 1.0 / 240, substeps: 1, gravity: .zero)
                XCTAssertNil(a.failure)
                XCTAssertNil(b.failure)
                XCTAssertEqual(serial.time, parallel.time)
                for index in serial.bodies.indices {
                    XCTAssertEqual(serial.bodies[index].kernel.state.positions, parallel.bodies[index].kernel.state.positions)
                    XCTAssertEqual(serial.bodies[index].kernel.state.velocities, parallel.bodies[index].kernel.state.velocities)
                }
            }
        }
    }

    func testSingleAndJointIslandKeepSerialSolve() throws {
        for offsets in [[0.0], [0.0, 0.010005]] {
            let serial = try world(workers: 1, offsets: offsets)
            let parallel = try world(workers: 8, offsets: offsets)
            let x0 = serial.bodies.map(\.kernel.state.positions)
            let a = serial.solveSegment(initialIterate: x0, inertialTarget: x0, h: 1.0 / 240)
            let b = parallel.solveSegment(initialIterate: x0, inertialTarget: x0, h: 1.0 / 240)
            XCTAssertEqual(a.islands, [Array(offsets.indices)])
            assertSame(a, b)
            XCTAssertGreaterThan(parallel.patternCache.misses, 0)
        }
    }

    func testPartialFailureKeepsOrderedDiagnosticsAndDistantCandidate() throws {
        for product in [false, true] {
            let serial = try world(workers: 1, offsets: [0, 0.1, 0.2], product: product)
            let parallel = try world(workers: 3, offsets: [0, 0.1, 0.2], product: product)
            let x0 = serial.bodies.map(\.kernel.state.positions)
            let a = serial.solveSegment(initialIterate: x0, inertialTarget: x0, h: 1.0 / 240, forcedFailureBodies: [1])
            let b = parallel.solveSegment(initialIterate: x0, inertialTarget: x0, h: 1.0 / 240, forcedFailureBodies: [1])
            assertSame(a, b)
            if product {
                XCTAssertEqual(b.failedIslands, [[1]])
                XCTAssertEqual(b.successfulIslands, [[0], [2]])
                XCTAssertTrue(b.frozenBoxOverlaps.isEmpty)
            } else {
                XCTAssertEqual(b.islandSolves.map(\.bodies), [[0], [1]])
            }
        }
    }
    func testMovingIslandRechecksFrozenGeometryAfterParallelJoin() throws {
        var serial = try world(workers: 1, offsets: [0, 0.013, 0.1], product: true)
        var parallel = try world(workers: 3, offsets: [0, 0.013, 0.1], product: true)
        let grab = GrabConstraint(vertex: 0, target: Vec2(x: 0.005, y: 0), compliance: 1e-6)
        serial.setGrab(grab, body: 1)
        parallel.setGrab(grab, body: 1)
        let x0 = serial.bodies.map(\.kernel.state.positions)
        let a = serial.solveSegment(initialIterate: x0, inertialTarget: x0, h: 1.0 / 240, forcedFailureBodies: [0])
        let b = parallel.solveSegment(initialIterate: x0, inertialTarget: x0, h: 1.0 / 240, forcedFailureBodies: [0])
        assertSame(a, b)
        XCTAssertEqual(b.staticContactRechecks.count, 1)
        XCTAssertEqual(b.staticContactRechecks.first?.moving, [1])
        XCTAssertEqual(b.staticContactRechecks.first?.frozen, [0])
        XCTAssertGreaterThan(b.positions[1].map(\.x).min()!, x0[0].map(\.x).max()!)
    }

    func testProductSceneConstructorPassesParallelismToWorld() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        let bodies = [World2FixedScene.InitialBody(id: 1, asset: asset), World2FixedScene.InitialBody(id: 2, asset: asset, offset: Vector2(x: 0.5, y: 0))]
        var settings = PhysicsSettings()
        settings.gravity = 0
        XCTAssertThrowsError(try World2FixedScene(bodies: bodies, settings: settings, islandParallelism: 0))
        let serial = try World2FixedScene(bodies: bodies, settings: settings, islandParallelism: 1)
        let parallel = try World2FixedScene(bodies: bodies, settings: settings, islandParallelism: 2)
        XCTAssertEqual(try serial.step(realElapsed: 1.0 / 240, maxSubsteps: 1), try parallel.step(realElapsed: 1.0 / 240, maxSubsteps: 1))
    }

}
