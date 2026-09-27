import XCTest
@testable import BalloonWorld2

final class WorldConstructionSmokeTests: XCTestCase {
    func testConstructsOneBodyWorldFromPackagedCore() throws {
        let rest = [Vec2(x: -0.1, y: -0.1), Vec2(x: 0.1, y: -0.1),
                    Vec2(x: 0.1, y: 0.1), Vec2(x: -0.1, y: 0.1)]
        let edges = (0..<4).map { i in
            DistanceConstraint(i: i, j: (i + 1) % 4, restLength: (rest[(i + 1) % 4] - rest[i]).length,
                               extensionalRigidityEA: PrototypeDefaults.membraneEA)
        }
        let triangles = try [[0, 1, 2], [0, 2, 3]].map { indices in
            try TriangleShapeConstraint(i0: indices[0], i1: indices[1], i2: indices[2],
                                        referencePositions: rest, shearModulusMu2D: 60)
        }
        let reference = ReferenceShape(restPositions: rest, rings: [Ring(indices: [0, 1, 2, 3], role: .outer)],
                                       distanceConstraints: edges, angleConstraints: [],
                                       fillCurve: FillCurve(deflatedArea: 0.04, normalArea: 0.04, maxArea: 0.04),
                                       neck: nil, triangleConstraints: triangles)
        let state = ParticleState(positions: rest, velocities: Array(repeating: .zero, count: rest.count),
                                  inverseMasses: Array(repeating: 1, count: rest.count))
        let kernel = try Kernel(state: state, reference: reference, parameters: KernelParameters(dampingRate: 0))
        let world = try World(bodies: [kernel], configuration: WorldConfiguration(boundaryDrag: nil))
        XCTAssertEqual(world.bodies.count, 1)
        XCTAssertEqual(world.time, 0)
    }
}
