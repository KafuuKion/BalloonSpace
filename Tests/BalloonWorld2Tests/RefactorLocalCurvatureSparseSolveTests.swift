import Foundation
import XCTest
@testable import BalloonWorld2

final class RefactorLocalCurvatureSparseSolveTests: XCTestCase {
    private let backends: [SparseBackend] = [.accelerate, .portable]
    private func j(_ dof: Int, _ value: Double) -> GlobalEnergyJacobianEntry { .init(dof: dof, value: value) }

    private func fullMatrix(_ system: GlobalEnergySystem) -> [[Double]] {
        let n = system.gradient.count
        let equalities = system.lowRankRows.filter { $0.equalityResidual != nil }
        var a = Array(repeating: Array(repeating: 0.0, count: n + equalities.count), count: n + equalities.count)
        for i in 0..<n { a[i][i] = system.baseDiagonal[i] }
        for (i, value) in system.dragOffDiagonal.enumerated() { a[2 * i][2 * i + 1] += value; a[2 * i + 1][2 * i] += value }
        func outer(_ entries: [GlobalEnergyJacobianEntry], _ weight: Double) {
            // Sum every pair directly, including repeated DOFs. This oracle has
            // no knowledge of sparse slots or the fold eligibility algorithm.
            for x in entries { for y in entries { a[x.dof][y.dof] += weight * x.value * y.value } }
        }
        for row in system.rows { outer(row.jacobian, row.inverseCompliance) }
        for row in system.lowRankRows where row.equalityResidual == nil { outer(row.jacobian, row.secondDerivative) }
        for (i, row) in equalities.enumerated() { for entry in row.jacobian { a[n + i][entry.dof] += entry.value; a[entry.dof][n + i] += entry.value } }
        return a
    }

    private func oracle(_ matrix: [[Double]], _ rhs: [Double]) throws -> [Double] {
        var a = matrix, b = rhs
        for k in rhs.indices {
            let pivot = (k..<rhs.count).max { abs(a[$0][k]) < abs(a[$1][k]) }!
            guard a[pivot][k].isFinite, abs(a[pivot][k]) > 0 else { throw NSError(domain: "LocalCurvatureOracle", code: 1) }
            a.swapAt(pivot, k); b.swapAt(pivot, k)
            for i in (k + 1)..<rhs.count {
                let ratio = a[i][k] / a[k][k]
                for col in k..<rhs.count { a[i][col] -= ratio * a[k][col] }
                b[i] -= ratio * b[k]
            }
        }
        var x = Array(repeating: 0.0, count: rhs.count)
        for i in stride(from: rhs.count - 1, through: 0, by: -1) {
            x[i] = (b[i] - ((i + 1)..<rhs.count).reduce(0) { $0 + a[i][$1] * x[$1] }) / a[i][i]
        }
        return x
    }

    private func solve(_ system: GlobalEnergySystem, rowDOFs: [[Int]], backend: SparseBackend, residualCheck: Bool = true) throws -> SparseSolveResult? {
        var changed = system
        changed.baseDiagonal = system.baseDiagonal.map { $0 * 1.125 }
        var other = system
        other.baseDiagonal = system.baseDiagonal.map { $0 * 0.875 }
        let sequence = [system, changed, other, system]
        var outputs: [[[UInt64]?]] = []
        var finalResult: SparseSolveResult?
        // Legacy borrowed/fresh, owned-input/fresh, owned-input/refactor, each with independent symbolic storage.
        for mode in 0..<3 {
            var pattern = try XCTUnwrap(Kernel.makeGlobalSparsePattern(rowDOFs: rowDOFs,
                dofCount: system.gradient.count, includeDragCoupling: false, backend: backend))
            defer { WorldPatternCache.release(pattern) }
            let session = mode == 0 || backend == .portable ? nil : try XCTUnwrap(SparseNumericFactorSession(pattern: pattern,
                dimension: system.gradient.count, reuseNumeric: mode == 2))
            defer { session?.close() }
            let starts = pattern.columnStarts, indices = pattern.rowIndices
            var bits: [[UInt64]?] = []
            for input in sequence {
                let result = Kernel.solveSparsePositiveDefinite(system: input, pattern: &pattern,
                    residualCheck: residualCheck, bufferedBaseValues: true, numericSession: session)
                bits.append(result.map { $0.solution.map(\.bitPattern) + [$0.residualNorm.bitPattern, $0.relativeResidual.bitPattern] })
                finalResult = result
                XCTAssertEqual(pattern.columnStarts, starts); XCTAssertEqual(pattern.rowIndices, indices)
            }
            if mode == 2 && backend == .accelerate && finalResult != nil { XCTAssertGreaterThan(session!.refactorCalls, 0) }
            outputs.append(bits)
        }
        XCTAssertEqual(outputs[0], outputs[1]); XCTAssertEqual(outputs[0], outputs[2])
        return finalResult
    }

    private func checkOracle(_ system: GlobalEnergySystem, rowDOFs: [[Int]]) throws {
        let a = fullMatrix(system)
        let rhs = system.gradient.map { -$0 } + system.lowRankRows.compactMap { $0.equalityResidual.map { -$0 } }
        let expected = try oracle(a, rhs)
        for backend in backends {
            let result = try XCTUnwrap(solve(system, rowDOFs: rowDOFs, backend: backend))
            for i in system.gradient.indices { XCTAssertEqual(result.solution[i], expected[i], accuracy: 2e-12, "\(backend), dof \(i)") }
            let complete = result.solution + Array(expected.dropFirst(system.gradient.count))
            for i in rhs.indices {
                let residual = zip(a[i], complete).reduce(-rhs[i]) { $0 + $1.0 * $1.1 }
                XCTAssertLessThanOrEqual(abs(residual), 2e-11)
            }
            XCTAssertLessThanOrEqual(result.relativeResidual, 2e-10)
        }
    }

    func testUnsortedFullSupportAndOneMissingSlotWithInterleavedEqualities() throws {
        // Existing K0 has the complete {0,1,2} block. Exactly slot (2,3) is
        // missing for the second ordinary row. Both equalities stay in Schur.
        let base = GlobalEnergyRow(patternIndex: 0, residual: 0, inverseCompliance: 0.8,
            jacobian: [j(0, 1), j(1, 0.2), j(2, -0.3)])
        let system = GlobalEnergySystem(energy: 0, gradient: [0.2, -0.4, 0.7, -0.1],
            baseGradient: [0.2, -0.4, 0.7, -0.1], rows: [base], baseDiagonal: [2, 3, 4, 5], dragOffDiagonal: [],
            lowRankRows: [
                .init(firstDerivative: 0, secondDerivative: 7, jacobian: [j(2, 0.3), j(0, 1), j(1, -0.4)]),
                .init(firstDerivative: 0, secondDerivative: 0, jacobian: [j(3, 1), j(1, 0.2)], equalityResidual: 0.08),
                .init(firstDerivative: 0, secondDerivative: 11, jacobian: [j(3, 1), j(2, 0.7)]),
                .init(firstDerivative: 0, secondDerivative: 0, jacobian: [j(0, 1)], equalityResidual: -0.03)
            ])
        try checkOracle(system, rowDOFs: [[0, 1, 2]])
    }

    func testRepeatedDOFIsAnEntireSchurRowAndAccumulatesItsJacobian() throws {
        let system = GlobalEnergySystem(energy: 0, gradient: [0.5, -0.3, 0.2], baseGradient: [0.5, -0.3, 0.2],
            rows: [], baseDiagonal: [2, 3, 4], dragOffDiagonal: [], lowRankRows: [
                .init(firstDerivative: 0, secondDerivative: 13, jacobian: [j(0, 0.6), j(2, -0.5), j(0, 0.4)]),
                .init(firstDerivative: 0, secondDerivative: 0, jacobian: [j(1, 1)], equalityResidual: 0.04),
                .init(firstDerivative: 0, secondDerivative: 5, jacobian: [j(2, 0.3), j(0, 0.7)])
            ])
        // All unique pairs exist: only repeated DOF, not a missing slot, keeps
        // the first row out of the foldable set.
        try checkOracle(system, rowDOFs: [[0, 1, 2]])
    }

    func testRotatedHighCurvatureWithLargeOpposingForcesUsesCompleteGradient() throws {
        for curvature in [1e4, 1e8] {
            let system = GlobalEnergySystem(energy: 0, gradient: [1, 0.2],
                baseGradient: [-1e12 + 1, -2e11 + 0.2], rows: [], baseDiagonal: [1, 1], dragOffDiagonal: [],
                lowRankRows: [.init(firstDerivative: 1e12, secondDerivative: curvature, jacobian: [j(0, 1), j(1, 0.2)])])
            let denominator = 1 + 1.04 * curvature
            let expected = [-1 / denominator, -0.2 / denominator]
            let residualLimit = curvature == 1e4 ? 2e-10 : 5e-8
            for backend in backends {
                let result = try XCTUnwrap(solve(system, rowDOFs: [[0, 1]], backend: backend))
                // The normal direction is analytic. Use the same force-balance
                // limits as the separate SchurForceBalance cancellation gates.
                XCTAssertEqual(result.solution[0] + 0.2 * result.solution[1], -1.04 / denominator,
                    accuracy: residualLimit / curvature)
                XCTAssertLessThanOrEqual(result.relativeResidual, residualLimit)
                let perpendicular = result.solution[1] - 0.2 * result.solution[0]
                XCTAssertLessThanOrEqual(abs(perpendicular), residualLimit)
                for i in 0..<2 { XCTAssertEqual(result.solution[i], expected[i], accuracy: residualLimit) }
            }
        }
    }

    func testArithmeticPrecisionGuardKeepsRotatedHighCurvatureSolvable() throws {
        // Candidate folded diagonals must preserve the original K0 diagonal
        // within the sqrt(machine epsilon) arithmetic representation budget.
        // This is a choice of linear representation, not a physics tolerance.
        // At C=1e20, J=[1,0.2] can have a zero folded Cholesky pivot while
        // J=[1,0.7] can have a positive rounded pivot but corrupt tangential
        // motion. Smaller C must also obey that precision budget. Residual
        // diagnostics cannot be the guard: prediction explicitly disables them.
        for curvature in [1e12, 1e15, 1e20] {
            for tangent in [0.2, 0.7] {
                // g=[tangent,-1] is perpendicular to J, so x=-g exactly without
                // inverting the rounded dense matrix: J*x=0 in the original operator.
                let system = GlobalEnergySystem(energy: 0, gradient: [tangent, -1], baseGradient: [tangent, -1],
                    rows: [], baseDiagonal: [1, 1], dragOffDiagonal: [], lowRankRows: [
                        .init(firstDerivative: 0, secondDerivative: curvature, jacobian: [j(0, 1), j(1, tangent)])
                    ])
                for backend in backends {
                    for residualCheck in [true, false] {
                        // Missing cross slot selects Schur structurally; full slots
                        // select it through the arithmetic precision guard instead.
                        let patterns: [[[Int]]] = [[], [[0, 1]]]
                        for rowDOFs in patterns {
                            let result = try XCTUnwrap(solve(system, rowDOFs: rowDOFs,
                                backend: backend, residualCheck: residualCheck))
                            XCTAssertEqual(result.solution[0], -tangent, accuracy: 2e-14)
                            XCTAssertEqual(result.solution[1], 1, accuracy: 2e-14)
                            if residualCheck {
                                XCTAssertLessThanOrEqual(result.relativeResidual, 2e-12)
                            } else {
                                XCTAssertTrue(result.residualNorm.isNaN)
                                XCTAssertTrue(result.relativeResidual.isNaN)
                            }
                        }
                    }
                }
            }
        }
    }

    func testFoldableInvalidCurvatureAndIndefiniteBaseStillReject() throws {
        for curvature in [0.0, -1.0, Double.infinity, Double.nan] {
            let system = GlobalEnergySystem(energy: 0, gradient: [1, 0.2], baseGradient: [1, 0.2],
                rows: [], baseDiagonal: [1, 1], dragOffDiagonal: [], lowRankRows: [
                    .init(firstDerivative: 0, secondDerivative: curvature, jacobian: [j(0, 1), j(1, 0.2)])
                ])
            for backend in backends { XCTAssertNil(try solve(system, rowDOFs: [[0, 1]], backend: backend)) }
        }
        let indefinite = GlobalEnergySystem(energy: 0, gradient: [1, 0], baseGradient: [1, 0],
            rows: [], baseDiagonal: [-1, 1], dragOffDiagonal: [], lowRankRows: [
                .init(firstDerivative: 0, secondDerivative: 1, jacobian: [j(1, 1)])
            ])
        for backend in backends { XCTAssertNil(try solve(indefinite, rowDOFs: [[0, 1]], backend: backend)) }
    }
    func testDynamicFullMatrixKKTInputsUseIndependentOracleAfterValueAndRHSChanges() throws {
        for seed in 0..<8 {
            let t = Double(seed) * 0.03
            let base = GlobalEnergyRow(patternIndex: 0, residual: 0, inverseCompliance: 0.8 + t,
                jacobian: [j(0, 1), j(1, 0.2 + t), j(2, -0.3)])
            var low: [GlobalLowRankRow] = [.init(firstDerivative: 0, secondDerivative: 2 + t, jacobian: [j(2, 0.3), j(0, 1)])]
            if seed % 2 == 0 { low.append(.init(firstDerivative: 0, secondDerivative: 0, jacobian: [j(3, 1), j(1, 0.2)], equalityResidual: 0.01 + t)) }
            if seed % 3 == 0 { low.append(.init(firstDerivative: 0, secondDerivative: 4, jacobian: [j(3, 1), j(2, 0.7)])) }
            let g = [0.2 + t, -0.4, 0.7 - t, -0.1]
            try checkOracle(GlobalEnergySystem(energy: 0, gradient: g, baseGradient: g, rows: [base],
                baseDiagonal: [2 + t, 3, 4 - t, 5], dragOffDiagonal: [], lowRankRows: low), rowDOFs: [[0, 1, 2]])
        }
    }
}
