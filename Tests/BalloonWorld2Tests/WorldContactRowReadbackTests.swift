import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class WorldContactRowReadbackTests: XCTestCase {
    private let h = SelfContactBarrier.activationDistance

    /// This is the legal triangular Kernel fixture used by WorldLayoutCacheTests: positive oriented rest area,
    /// boundary ring, consistent edge rest lengths and matching particle/reference positions.
    private func kernel(offset: Vec2 = .zero) throws -> Kernel {
        let base = [Vec2(x: 0, y: 0), Vec2(x: 0.1, y: 0), Vec2(x: 0, y: 0.1)]
        let points = base.map { $0 + offset }
        let edges = (0..<3).map { i in
            DistanceConstraint(i: i, j: (i + 1) % 3,
                               restLength: (points[(i + 1) % 3] - points[i]).length,
                               extensionalRigidityEA: PrototypeDefaults.membraneEA)
        }
        let triangle = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2,
                                                   referencePositions: points, shearModulusMu2D: 60)
        let area = 0.005
        let reference = ReferenceShape(restPositions: points,
                                      rings: [Ring(indices: [0, 1, 2], role: .outer)],
                                      distanceConstraints: edges, angleConstraints: [],
                                      fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area),
                                      neck: nil, triangleConstraints: [triangle])
        let state = ParticleState(positions: points, velocities: Array(repeating: .zero, count: points.count),
                                  inverseMasses: Array(repeating: 1, count: points.count))
        return try Kernel(state: state, reference: reference,
                          parameters: KernelParameters(dampingRate: 0, materialRelaxationTime: 0))
    }

    private func frame(_ window: KinematicWindow, rectangle: WindowRectangle) -> ExternalFrame {
        window.frame(rectangle, splitCounts: [1, 1, 1, 1])
    }

    @discardableResult
    private func assertMatchesLegacy(_ world: World, external: [ExternalFrame]? = nil,
                                     file: StaticString = #filePath, line: UInt = #line) -> Int {
        let positions = world.bodies.map { $0.kernel.state.positions }
        let legacy = world.contactState(positions: positions, external: external).counts.crossRows
        let actual = world.crossContactRowCount(positions: positions, external: external)
        XCTAssertEqual(actual, legacy, "cross-contact row readback must match full contactState", file: file, line: line)
        return legacy
    }

    func testEmptyWorldHasNoCrossContactRows() throws {
        let world = try World(bodies: [], configuration: WorldConfiguration())
        XCTAssertEqual(assertMatchesLegacy(world), 0)
    }

    func testSingleBodyWindowAndGroundRowsAreNotCrossBodyRows() throws {
        let rectangle = WindowRectangle(left: 0.1 + 0.5 * h, right: 0.2,
                                        bottom: -0.02, top: 0.12)
        let window = KinematicWindow(radius: 0,
                                     keyframes: [.init(time: 0, rectangle: rectangle),
                                                 .init(time: 1, rectangle: rectangle)])
        var configuration = WorldConfiguration()
        configuration.boundaryDrag = nil
        configuration.windows = [window]
        configuration.ground = Ground(y: -0.5 * h)
        let world = try World(bodies: [kernel()], configuration: configuration)
        let positions = world.bodies.map { $0.kernel.state.positions }
        let legacy = world.contactState(positions: positions)
        XCTAssertGreaterThan(legacy.counts.externalRows, 0, "fixture must exercise window contact rows")
        XCTAssertGreaterThan(legacy.counts.groundRows, 0, "fixture must exercise ground contact rows")
        XCTAssertEqual(assertMatchesLegacy(world), 0)
    }

    func testNearbyBodiesProduceNonzeroCrossRowsAndMatchLegacyReadback() throws {
        // The second triangle starts half an activation distance beyond the first triangle's rightmost point.
        // The bodies remain non-overlapping while their broad-phase boxes and contact band are active.
        let world = try World(bodies: [kernel(), kernel(offset: Vec2(x: 0.1 + 0.5 * h, y: 0))],
                              configuration: WorldConfiguration())
        let rows = assertMatchesLegacy(world)
        XCTAssertGreaterThan(rows, 0, "nearby-body fixture must produce actual cross-contact rows")
    }

    func testLayerFilterExcludesCrossRowsForNearbyBodies() throws {
        let world = try World(bodies: [kernel(), kernel(offset: Vec2(x: 0.1 + 0.5 * h, y: 0))],
                              configuration: WorldConfiguration(), layers: [.normal, .front])
        XCTAssertEqual(world.pairState(0, 1), .excluded)
        XCTAssertEqual(assertMatchesLegacy(world), 0)
    }

    func testChangingExternalWindowGeometryPreservesCrossRowsAndBodyDOFOffsets() throws {
        let far = WindowRectangle(left: 2, right: 2.2, bottom: 2, top: 2.2)
        let near = WindowRectangle(left: 0.2 + 0.5 * h, right: 0.4,
                                   bottom: -0.02, top: 0.12)
        let configuredWindow = KinematicWindow(radius: 0,
                                               keyframes: [.init(time: 0, rectangle: far),
                                                           .init(time: 1, rectangle: far)])
        var configuration = WorldConfiguration()
        configuration.boundaryDrag = nil
        configuration.windows = [configuredWindow]
        let world = try World(bodies: [kernel(), kernel(offset: Vec2(x: 0.1 + 0.5 * h, y: 0))],
                              configuration: configuration)
        let farFrame = frame(configuredWindow, rectangle: far)
        let nearFrame = frame(configuredWindow, rectangle: near)
        let farPositions = world.bodies.map { $0.kernel.state.positions }
        let expectedRows = world.contactState(positions: farPositions, external: [farFrame]).counts.crossRows
        XCTAssertGreaterThan(expectedRows, 0)
        XCTAssertEqual(assertMatchesLegacy(world, external: [farFrame]), expectedRows)
        XCTAssertEqual(assertMatchesLegacy(world, external: [nearFrame]), expectedRows,
                       "external geometry may change without changing the body-body row count")

        let farLayout = world.makeLayout(bodyIndices: Array(world.bodies.indices), external: [farFrame])
        let nearLayout = world.makeLayout(bodyIndices: Array(world.bodies.indices), external: [nearFrame])
        XCTAssertEqual(farLayout.bodyDOFMaps, nearLayout.bodyDOFMaps)
        XCTAssertEqual(farLayout.particleOffsets, nearLayout.particleOffsets)
        XCTAssertEqual(farLayout.particleCounts, nearLayout.particleCounts)
        XCTAssertEqual(farLayout.dofCount, nearLayout.dofCount)
    }
}
