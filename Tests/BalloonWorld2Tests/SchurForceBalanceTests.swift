import Foundation
import XCTest
@testable import BalloonWorld2

/// Complete-gradient force balance checked against analytic and independently
/// eliminated primal/KKT systems. Neither oracle uses the production Schur solve.
final class SchurForceBalanceTests: XCTestCase {
    private let backends: [SparseBackend] = [.accelerate, .portable]

    private func entry(_ dof: Int, _ value: Double) -> GlobalEnergyJacobianEntry {
        GlobalEnergyJacobianEntry(dof: dof, value: value)
    }

    private func scalar(_ curvature: Double) -> GlobalEnergySystem {
        GlobalEnergySystem(energy: 0, gradient: [1], baseGradient: [-1e12 + 1],
            rows: [], baseDiagonal: [1], dragOffDiagonal: [],
            lowRankRows: [GlobalLowRankRow(firstDerivative: 1e12,
                secondDerivative: curvature, jacobian: [entry(0, 1)])])
    }

    private func solve(_ system: GlobalEnergySystem, backend: SparseBackend) throws -> SparseSolveResult {
        var pattern = try XCTUnwrap(Kernel.makeGlobalSparsePattern(
            rowDOFs: system.rows.map { $0.jacobian.map(\.dof) },
            dofCount: system.gradient.count, includeDragCoupling: false, backend: backend))
        return try XCTUnwrap(Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern))
    }

    func testBalancedLargeForcesPreserveSmallCompleteGradient() throws {
        let curvature = 1e4
        let matrix = 1 + curvature
        let expected = -1 / matrix
        // All stored inputs represent g = b + J^T*s = 1 exactly. This negative
        // control establishes that the fixture exposes cancellation in the old RHS.
        let z = -1e12 + 1
        let legacyLambda = (1e12 / curvature - z) / (1 + 1 / curvature)
        let legacyDirection = -z - legacyLambda
        XCTAssertGreaterThan(abs(matrix * legacyDirection + 1), 0.1)
        for backend in backends {
            let result = try solve(scalar(curvature), backend: backend)
            XCTAssertEqual(result.solution[0], expected, accuracy: 2e-14)
            XCTAssertLessThanOrEqual(abs(matrix * result.solution[0] + 1), 2e-10)
            XCTAssertLessThanOrEqual(result.relativeResidual, 2e-10)
        }
    }

    func testHigherCurvatureRetainsAtLeastSevenSignificantDigits() throws {
        let curvature = 1e8
        let matrix = 1 + curvature
        let expected = -1 / matrix
        for backend in backends {
            let result = try solve(scalar(curvature), backend: backend)
            XCTAssertLessThanOrEqual(abs((result.solution[0] - expected) / expected), 5e-8)
            XCTAssertLessThanOrEqual(abs(matrix * result.solution[0] + 1), 5e-8)
            XCTAssertLessThanOrEqual(result.relativeResidual, 5e-8)
        }
    }

    private func pivotedSolve(_ matrix: [[Double]], rhs: [Double]) throws -> [Double] {
        var a = matrix
        var b = rhs
        let n = b.count
        for k in 0..<n {
            let pivot = (k..<n).max { abs(a[$0][k]) < abs(a[$1][k]) }!
            guard a[pivot][k].isFinite, abs(a[pivot][k]) > 0 else {
                XCTFail("Singular independent KKT oracle")
                throw NSError(domain: "SchurForceBalanceTests", code: 1)
            }
            if pivot != k { a.swapAt(pivot, k); b.swapAt(pivot, k) }
            for i in (k + 1)..<n {
                let scale = a[i][k] / a[k][k]
                a[i][k] = 0
                for j in (k + 1)..<n { a[i][j] -= scale * a[k][j] }
                b[i] -= scale * b[k]
            }
        }
        var result = Array(repeating: 0.0, count: n)
        for i in stride(from: n - 1, through: 0, by: -1) {
            var value = b[i]
            for j in (i + 1)..<n { value -= a[i][j] * result[j] }
            result[i] = value / a[i][i]
        }
        return result
    }

    func testMixedOrdinaryAndEqualityRowsMatchIndependentKKTOracle() throws {
        let system = GlobalEnergySystem(energy: 0, gradient: [1, 2],
            baseGradient: [-1e12 + 1, 2], rows: [], baseDiagonal: [2, 3], dragOffDiagonal: [],
            lowRankRows: [
                GlobalLowRankRow(firstDerivative: 1e12, secondDerivative: 1e4, jacobian: [entry(0, 1)]),
                GlobalLowRankRow(firstDerivative: 0, secondDerivative: 0,
                    jacobian: [entry(0, 1), entry(1, 1)], equalityResidual: 0.125)
            ])
        let matrix: [[Double]] = [[10002, 0, 1], [0, 3, 1], [1, 1, 0]]
        let expected = try pivotedSolve(matrix, rhs: [-1, -2, -0.125])
        for backend in backends {
            let result = try solve(system, backend: backend)
            for i in 0..<2 { XCTAssertEqual(result.solution[i], expected[i], accuracy: 2e-12) }
            XCTAssertLessThanOrEqual(abs(result.solution[0] + result.solution[1] + 0.125), 2e-12)
            XCTAssertLessThanOrEqual(result.relativeResidual, 2e-9)
        }
    }
}
