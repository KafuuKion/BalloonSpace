import Foundation
import XCTest
@testable import BalloonWorld2

final class SparseBaseValueBufferTests: XCTestCase {
    private let backends: [SparseBackend] = [.accelerate, .portable]
    private func j(_ dof: Int, _ value: Double) -> GlobalEnergyJacobianEntry { .init(dof: dof, value: value) }
    private func rawPattern(slots: [[Int]], drag: [Int] = [1]) -> GlobalSparsePattern {
        // Deliberate repeated target slots test ordered accumulation, not a claim of physical SPD topology.
        GlobalSparsePattern(columnStarts: [0, 2, 3], rowIndices: [0, 1, 1], diagonalSlots: [0, 2],
            dragCouplingSlots: drag, rowPairSlots: slots, symbolicFactorization: nil, portableFactorization: nil)
    }
    private func bits(_ result: SparseSolveResult?) -> [UInt64]? {
        result.map { $0.solution.map(\.bitPattern) + [$0.residualNorm.bitPattern, $0.relativeResidual.bitPattern] }
    }
    func testHelperOrderedBitsIncludingDuplicateSlotsSignedZeroNaNPayloadAndExtremeValues() {
        let scalars: [Double] = [0.0, -0.0, Double.leastNonzeroMagnitude, -Double.leastNonzeroMagnitude,
            Double.leastNormalMagnitude, 1, -1, 1e-150, 1e150, Double.greatestFiniteMagnitude,
            Double.infinity, -Double.infinity, Double(bitPattern: 0x7ff8000000000037)]
        for value in scalars {
            let rows = [
                GlobalEnergyRow(patternIndex: 0, residual: 0, inverseCompliance: value, jacobian: [j(0, 0.3), j(1, -0.7)]),
                GlobalEnergyRow(patternIndex: 1, residual: 0, inverseCompliance: 2, jacobian: [j(0, value), j(0, -0.0)]),
                GlobalEnergyRow(patternIndex: 2, residual: 0, inverseCompliance: value, jacobian: [])
            ]
            let system = GlobalEnergySystem(energy: 0, gradient: [0, 0], baseGradient: [0, 0], rows: rows,
                baseDiagonal: [value, -0.0], dragOffDiagonal: [value], lowRankRows: [])
            let pattern = rawPattern(slots: [[0, 1, 2], [0, 0, 0], []])
            let a = Kernel.initialSparseBaseValues(system: system, pattern: pattern, buffered: false)
            let b = Kernel.initialSparseBaseValues(system: system, pattern: pattern, buffered: true)
            XCTAssertEqual(a.map(\.bitPattern), b.map(\.bitPattern), "input bits=\(value.bitPattern)")
        }
    }
    func testZeroDragWithoutSlotsRemainsPermittedIncludingSignedZero() {
        for value in [0.0, -0.0] {
            let system = GlobalEnergySystem(energy: 0, gradient: [0, 0], baseGradient: [0, 0], rows: [],
                baseDiagonal: [2, 3], dragOffDiagonal: [value], lowRankRows: [])
            let pattern = rawPattern(slots: [], drag: [])
            XCTAssertEqual(Kernel.initialSparseBaseValues(system: system, pattern: pattern, buffered: false).map(\.bitPattern),
                           Kernel.initialSparseBaseValues(system: system, pattern: pattern, buffered: true).map(\.bitPattern))
        }
    }
    func testFailedFoldAndRetryToNilKeepModeAcrossBothBackends() throws {
        // Intentionally indefinite K0: both fold attempt and original-Schur retry fail. This proves propagation, not successful fallback.
        let system = GlobalEnergySystem(energy: 0, gradient: [0.3, -0.2], baseGradient: [0.3, -0.2], rows: [],
            baseDiagonal: [-2, 2], dragOffDiagonal: [], lowRankRows: [.init(firstDerivative: 0, secondDerivative: 1, jacobian: [j(0, 1)])])
        for backend in backends { for buffered in [false, true] {
            var pattern = try XCTUnwrap(Kernel.makeGlobalSparsePattern(rowDOFs: [], dofCount: 2, includeDragCoupling: false, backend: backend))
            var modes: [Bool] = [], folds: [Bool] = []
            let result = Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern, bufferedBaseValues: buffered,
                baseValuesObserver: { mode, fold in modes.append(mode); folds.append(fold) })
            XCTAssertNil(result)
            XCTAssertEqual(modes, [buffered, buffered], "Fold attempt and original-Schur retry must both assemble in the requested mode")
            XCTAssertEqual(folds, [true, false])
        } }
    }
    func testCountZeroAndInvalidCurvatureReturnBeforeInvalidBaseStorageAccess() throws {
        for buffered in [false, true] {
            for count in [0, 2] {
                let system = GlobalEnergySystem(energy: 0, gradient: Array(repeating: 0, count: count), baseGradient: Array(repeating: 0, count: count),
                    rows: [], baseDiagonal: [], dragOffDiagonal: [1], lowRankRows: [.init(firstDerivative: 0, secondDerivative: .nan, jacobian: [])])
                var pattern = rawPattern(slots: [], drag: [])
                var observed = false
                let result = Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern, bufferedBaseValues: buffered,
                    baseValuesObserver: { _, _ in observed = true })
                XCTAssertFalse(observed)
                if count == 0 { XCTAssertEqual(result?.solution, []) } else { XCTAssertNil(result) }
            }
        }
    }
    func testConstraintWrapperUsesBothModesWithAndWithoutEquality() throws {
        let system = GlobalEnergySystem(energy: 0, gradient: [0.4, -0.3], baseGradient: [0.4, -0.3], rows: [], baseDiagonal: [2, 3], dragOffDiagonal: [], lowRankRows: [])
        for backend in backends { for constrained in [false, true] {
            var outputs: [[UInt64]?] = []
            let equalities: [WorldConnectionMath.Equality] = constrained ? [.init(jacobian: [j(0, 1)], residual: 0.08)] : []
            for buffered in [false, true] {
                var pattern = try XCTUnwrap(Kernel.makeGlobalSparsePattern(rowDOFs: [], dofCount: 2, includeDragCoupling: false, backend: backend))
                var modes: [Bool] = []
                let result = WorldConnectionMath.solveConstrained(system: system, pattern: &pattern, equalities: equalities, residualCheck: true,
                    bufferedBaseValues: buffered, baseValuesObserver: { mode, _ in modes.append(mode) })
                XCTAssertNotNil(result); XCTAssertFalse(modes.isEmpty); XCTAssertTrue(modes.allSatisfy { $0 == buffered })
                outputs.append(bits(result))
            }
            XCTAssertEqual(outputs[0], outputs[1])
        } }
    }
}
