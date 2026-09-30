import Foundation
import XCTest
@testable import BalloonWorld2

final class KernelRowDOFCacheTests: XCTestCase {
    private func kernel(relaxation: Double = 0) throws -> Kernel {
        let positions = [Vec2(x: 0, y: 0), Vec2(x: 0.1, y: 0), Vec2(x: 0, y: 0.1)]
        let distances = (0..<3).map { i in
            DistanceConstraint(i: i, j: (i + 1) % 3,
                restLength: (positions[(i + 1) % 3] - positions[i]).length,
                extensionalRigidityEA: PrototypeDefaults.membraneEA)
        }
        let triangle = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2,
            referencePositions: positions, shearModulusMu2D: 60)
        let area = try TriangleAreaConstraint(i0: 0, i1: 1, i2: 2,
            deflatedArea: 0.005, normalArea: 0.005, maxArea: 0.005)
        let reference = ReferenceShape(restPositions: positions,
            rings: [Ring(indices: [0, 1, 2], role: .outer)], distanceConstraints: distances,
            angleConstraints: [], fillCurve: FillCurve(deflatedArea: 0.005, normalArea: 0.005, maxArea: 0.005),
            neck: nil, triangleConstraints: [triangle], triangleAreaConstraints: [area])
        return try Kernel(state: ParticleState(positions: positions,
            velocities: Array(repeating: .zero, count: positions.count),
            inverseMasses: Array(repeating: 1, count: positions.count)), reference: reference,
            parameters: KernelParameters(dampingRate: 0, materialRelaxationTime: relaxation))
    }

    func testExactRowsAcrossKeyChangesCopiesAndEvictions() throws {
        for relaxation in [0.0, 0.02] {
            let original = try kernel(relaxation: relaxation)
            var copy = original
            for grabVertex in [Int?.none, 0, 1, 2, nil] {
                copy.setGrab(grabVertex.map { GrabConstraint(vertex: $0, target: .zero) })
                for area in [GlobalMaterialAreaCoupling.localCells, .sharedCavity] {
                    for shape in [GlobalMaterialShapeEnergy.scaleInvariantShear, .compressionResistant] {
                        for map in [[0, 2, 4], [-1, 0, 2], [6, 8, 10], [0, -1, 2]] {
                            let expected = copy.makeGlobalRowDOFsUncached(dofByParticle: map, areaCoupling: area, shapeEnergy: shape)
                            for _ in 0..<2 {
                                XCTAssertEqual(copy.makeGlobalRowDOFs(dofByParticle: map, areaCoupling: area, shapeEnergy: shape), expected)
                            }
                        }
                    }
                }
            }
            let map = [0, 2, 4]
            XCTAssertEqual(original.makeGlobalRowDOFs(dofByParticle: map, areaCoupling: .localCells, shapeEnergy: .compressionResistant), original.makeGlobalRowDOFsUncached(dofByParticle: map, areaCoupling: .localCells, shapeEnergy: .compressionResistant))
        }
    }

    func testParallelCopiesProduceExactRowsForDifferentKeys() throws {
        let shared = try kernel(relaxation: 0.02)
        DispatchQueue.concurrentPerform(iterations: 32) { task in
            var copy = shared
            copy.setGrab(task % 2 == 0 ? GrabConstraint(vertex: task % 3, target: .zero) : nil)
            let map = task % 3 == 0 ? [-1, 0, 2] : [task * 6, task * 6 + 2, task * 6 + 4]
            let area: GlobalMaterialAreaCoupling = task % 2 == 0 ? .localCells : .sharedCavity
            let shape: GlobalMaterialShapeEnergy = task % 2 == 0 ? .compressionResistant : .scaleInvariantShear
            XCTAssertEqual(copy.makeGlobalRowDOFs(dofByParticle: map, areaCoupling: area, shapeEnergy: shape), copy.makeGlobalRowDOFsUncached(dofByParticle: map, areaCoupling: area, shapeEnergy: shape))
        }
    }
}
