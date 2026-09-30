import Foundation
import XCTest
@testable import BalloonWorld2

final class PreparedFrozenDampingTests: XCTestCase {
    private func kernel(relaxation: Double = 0.02, offset: Vec2 = .zero) throws -> Kernel {
        let rest = [Vec2.zero, Vec2(x: 0.1, y: 0), Vec2(x: 0, y: 0.1)]
        // Cyclic, deliberately unsorted triangle indices retain positive orientation.
        let shape = try TriangleShapeConstraint(i0: 2, i1: 0, i2: 1, referencePositions: rest, shearModulusMu2D: 60)
        let area = try TriangleAreaConstraint(i0: 2, i1: 0, i2: 1, deflatedArea: 0.0032, normalArea: 0.005, maxArea: 0.0072)
        let reference = ReferenceShape(restPositions: rest, rings: [Ring(indices: [0, 1, 2], role: .outer)],
            distanceConstraints: (0..<3).map { i in DistanceConstraint(i: i, j: (i + 1) % 3,
                restLength: (rest[(i + 1) % 3] - rest[i]).length, extensionalRigidityEA: 20) },
            angleConstraints: [], fillCurve: FillCurve(deflatedArea: 0.0032, normalArea: 0.005, maxArea: 0.0072),
            neck: nil, triangleConstraints: [shape], triangleAreaConstraints: [area],
            inflationReferenceGeometry: InflationReferenceGeometry(deflatedPositions: rest.map { $0 * 0.8 },
                normalPositions: rest, maxPositions: rest.map { $0 * 1.2 }))
        return try Kernel(state: ParticleState(positions: rest.map { $0 + offset },
            velocities: Array(repeating: .zero, count: 3), inverseMasses: [1, 1, 1]), reference: reference,
            parameters: KernelParameters(dampingRate: 0, materialRelaxationTime: relaxation))
    }

    /// Every stored scalar and ordered Jacobian, not merely the Newton answer.
    private func fingerprint(_ system: GlobalEnergySystem) -> [UInt64] {
        var result = [system.energy.bitPattern, UInt64(system.rigidRotationRows)]
        func vector(_ values: [Double]) { result.append(UInt64(values.count)); result += values.map(\.bitPattern) }
        func entries(_ values: [GlobalEnergyJacobianEntry]) {
            result.append(UInt64(values.count))
            for value in values { result.append(UInt64(value.dof)); result.append(value.value.bitPattern) }
        }
        vector(system.gradient); vector(system.baseGradient); vector(system.baseDiagonal); vector(system.dragOffDiagonal)
        result.append(UInt64(system.rows.count))
        for row in system.rows {
            result.append(UInt64(row.patternIndex)); result.append(row.residual.bitPattern)
            result.append(row.inverseCompliance.bitPattern); entries(row.jacobian)
        }
        result.append(UInt64(system.lowRankRows.count))
        for row in system.lowRankRows {
            result.append(row.firstDerivative.bitPattern); result.append(row.secondDerivative.bitPattern)
            result.append(row.equalityResidual == nil ? 0 : 1)
            if let equality = row.equalityResidual { result.append(equality.bitPattern) }
            entries(row.jacobian)
        }
        return result
    }

    private func hessian(_ system: GlobalEnergySystem) -> [UInt64] {
        let n = system.gradient.count
        var values = Array(repeating: 0.0, count: n * n)
        for i in 0..<n { values[i * n + i] += system.baseDiagonal[i] }
        for (i, value) in system.dragOffDiagonal.enumerated() { values[(2 * i) * n + 2 * i + 1] += value; values[(2 * i + 1) * n + 2 * i] += value }
        func outer(_ j: [GlobalEnergyJacobianEntry], _ weight: Double) {
            for a in j { for b in j { values[a.dof * n + b.dof] += weight * a.value * b.value } }
        }
        for row in system.rows { outer(row.jacobian, row.inverseCompliance) }
        for row in system.lowRankRows where row.equalityResidual == nil { outer(row.jacobian, row.secondDerivative) }
        return values.map(\.bitPattern)
    }

    private func assemble(_ kernel: Kernel, positions: [Vec2], start: [Vec2], map: [Int], count: Int,
                          h: Double, shape: GlobalMaterialShapeEnergy = .compressionResistant,
                          area: GlobalMaterialAreaCoupling = .sharedCavity, energyOnly: Bool = false,
                          prepared: PreparedFrozenDampingJacobians? = nil) -> GlobalEnergySystem {
        kernel.makeGlobalEnergySystem(positions: positions, inertialTarget: start, substepStart: start, h: h,
            dofByParticle: map, dofCount: count, areaCoupling: area, selfContact: .disabled,
            selfContactKappas: nil, shapeEnergy: shape, energyOnly: energyOnly, preparedFrozenDamping: prepared)
    }

    private func assertExact(_ actual: GlobalEnergySystem, _ expected: GlobalEnergySystem,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(fingerprint(actual), fingerprint(expected), file: file, line: line)
        XCTAssertEqual(hessian(actual), hessian(expected), file: file, line: line)
    }

    func testPreparedAndUnpreparedCompleteSystemsAreBitExactAcrossPosesAndDOFOrders() throws {
        for fill in [0.2, 0.5, 0.8] {
            var kernel = try kernel()
            kernel.setFill(fill)
            let start = kernel.state.positions
            for map in [[0, 2, 4], [4, 0, 2], [4, -1, 0]] {
                let prepared = try XCTUnwrap(kernel.prepareFrozenDampingJacobians(substepStart: start, dofByParticle: map))
                XCTAssertEqual(prepared.triangles.count, 1)
                let expectedDOFs = [map[2], map[0], map[1]].filter { $0 >= 0 }.flatMap { [$0, $0 + 1] }
                for component in 0..<3 { XCTAssertEqual(prepared.triangles[0].component(component).map(\.dof), expectedDOFs) }
                for shape in [GlobalMaterialShapeEnergy.compressionResistant, .scaleInvariantShear] {
                    for area in [GlobalMaterialAreaCoupling.sharedCavity, .localCells] {
                        for delta in [0.0, 0.001, -0.001] {
                            var positions = start
                            positions[1] += Vec2(x: delta, y: delta * 0.3)
                            positions[2] += Vec2(x: delta * 0.2, y: -delta * 0.4)
                            for energyOnly in [false, true] {
                                let expected = assemble(kernel, positions: positions, start: start, map: map, count: 6,
                                    h: 1.0 / 240, shape: shape, area: area, energyOnly: energyOnly)
                                let actual = assemble(kernel, positions: positions, start: start, map: map, count: 6,
                                    h: 1.0 / 240, shape: shape, area: area, energyOnly: energyOnly, prepared: prepared)
                                assertExact(actual, expected)
                            }
                        }
                    }
                }
            }
        }
    }

    func testNewHalfPiecePreparesNewStartButDoesNotFreezeResidualOrWeight() throws {
        let kernel = try kernel()
        let map = [4, 0, 2]
        let firstStart = kernel.state.positions
        var secondStart = firstStart
        secondStart[1] += Vec2(x: 0.002, y: 0.001)
        let first = try XCTUnwrap(kernel.prepareFrozenDampingJacobians(substepStart: firstStart, dofByParticle: map))
        let second = try XCTUnwrap(kernel.prepareFrozenDampingJacobians(substepStart: secondStart, dofByParticle: map))
        // For cyclic (2, 0, 1), column F1 follows edge (point1 - point0); this perturbation changes g0.
        XCTAssertNotEqual(first.triangles[0].j0.map { $0.value.bitPattern }, second.triangles[0].j0.map { $0.value.bitPattern })
        var pose = secondStart
        pose[2] += Vec2(x: 0.001, y: 0.002)
        for h in [1.0 / 240, 1.0 / 480] {
            assertExact(assemble(kernel, positions: pose, start: secondStart, map: map, count: 6, h: h, prepared: second),
                        assemble(kernel, positions: pose, start: secondStart, map: map, count: 6, h: h))
        }
        let whole = assemble(kernel, positions: pose, start: secondStart, map: map, count: 6, h: 1.0 / 240, prepared: second)
        let half = assemble(kernel, positions: pose, start: secondStart, map: map, count: 6, h: 1.0 / 480, prepared: second)
        // Three distance slots, three compression rows, then damping r0/r1/r2. Moving point2 changes F2 and r1.
        let wholeDamping = try XCTUnwrap(whole.rows.first { $0.patternIndex == 7 })
        let halfDamping = try XCTUnwrap(half.rows.first { $0.patternIndex == 7 })
        XCTAssertEqual(halfDamping.inverseCompliance, wholeDamping.inverseCompliance * 2)
        let atStart = assemble(kernel, positions: secondStart, start: secondStart, map: map, count: 6, h: 1.0 / 480, prepared: second)
        let zeroDamping = try XCTUnwrap(atStart.rows.first { $0.patternIndex == 7 })
        XCTAssertEqual(zeroDamping.residual, 0)
        XCTAssertNotEqual(halfDamping.residual, 0)
        let separateKernel = try self.kernel()
        let separate = try XCTUnwrap(separateKernel.prepareFrozenDampingJacobians(substepStart: secondStart, dofByParticle: map))
        assertExact(assemble(separateKernel, positions: pose, start: secondStart, map: map, count: 6, h: 1.0 / 480, prepared: separate), half)
    }

    func testWorldAssembliesReprepareDOFsForMergedAndReorderedBodies() throws {
        var config = WorldConfiguration()
        config.inputHoldMode = true
        config.boundaryDrag = nil
        let world = try World(bodies: [kernel(), kernel(offset: Vec2(x: 1, y: 0))], configuration: config)
        var oneBodyDOFs: [Int] = []
        for group in [[0], [1], [0, 1], [1, 0]] {
            let layout = world.makeLayout(bodyIndices: group, external: [])
            let start = group.map { world.bodies[$0].kernel.state.positions }
            let prepared = group.indices.map { local in world.bodies[group[local]].kernel.prepareFrozenDampingJacobians(
                substepStart: start[local], dofByParticle: layout.bodyDOFMaps[local]) }
            let first = try XCTUnwrap(prepared[0])
            if group == [1] { oneBodyDOFs = first.triangles[0].j0.map(\.dof) }
            if group == [0, 1] {
                XCTAssertNotEqual(try XCTUnwrap(prepared[1]).triangles[0].j0.map(\.dof), oneBodyDOFs)
            }
            var current = start
            for local in current.indices { current[local][1] += Vec2(x: 0.001, y: 0.0002) }
            let positions = world.islandPositions(layout: layout, bodyPositions: current, external: [])
            for energyOnly in [false, true] {
                let expected = world.assemble(layout: layout, positions: positions, substepStart: start,
                    inertialTarget: start, h: 1.0 / 480, external: [], energyOnly: energyOnly)
                let actual = world.assemble(layout: layout, positions: positions, substepStart: start,
                    inertialTarget: start, h: 1.0 / 480, external: [], energyOnly: energyOnly, preparedFrozenDamping: prepared)
                assertExact(actual.system, expected.system)
                XCTAssertEqual(actual.counts.crossRows, expected.counts.crossRows)
                XCTAssertEqual(actual.counts.selfRows, expected.counts.selfRows)
            }
        }
    }

    func testObjectiveLocalDampingIsNeverPreparedAndRetainsDynamicJacobians() throws {
        var kernel = try kernel()
        try kernel.setLocalInflationTriangleFills([0.3], mode: .sharedGeometry)
        let start = kernel.state.positions
        let map = [0, 2, 4]
        kernel.objectiveLocalMaterialDamping = true
        XCTAssertNil(kernel.prepareFrozenDampingJacobians(substepStart: start, dofByParticle: map))
        var moved = start
        moved[1] += Vec2(x: 0.001, y: 0.002)
        let initial = assemble(kernel, positions: start, start: start, map: map, count: 6, h: 1.0 / 240)
        let advanced = assemble(kernel, positions: moved, start: start, map: map, count: 6, h: 1.0 / 240)
        // Moving point1 changes current F1, so objective g0 (first damping row) must change.
        let initialDamping = try XCTUnwrap(initial.rows.first { $0.patternIndex == 6 })
        let advancedDamping = try XCTUnwrap(advanced.rows.first { $0.patternIndex == 6 })
        XCTAssertNotEqual(initialDamping.jacobian.map { $0.value.bitPattern }, advancedDamping.jacobian.map { $0.value.bitPattern })
        kernel.objectiveLocalMaterialDamping = false
        let prepared = try XCTUnwrap(kernel.prepareFrozenDampingJacobians(substepStart: start, dofByParticle: map))
        assertExact(assemble(kernel, positions: moved, start: start, map: map, count: 6, h: 1.0 / 240, prepared: prepared),
                    assemble(kernel, positions: moved, start: start, map: map, count: 6, h: 1.0 / 240))
        let disabled = try self.kernel(relaxation: 0)
        XCTAssertNil(disabled.prepareFrozenDampingJacobians(substepStart: start, dofByParticle: map))
    }
}
