import Foundation
import XCTest
@testable import BalloonWorld2

/// The oracle solves the complete primal/KKT matrix by pivoted elimination. It does not
/// use the production sparse factorization, Woodbury reduction, Cholesky, or LAPACK.
final class RefactorAcceleratedSchurSolveTests: XCTestCase {
    private let backends: [SparseBackend] = [.accelerate, .portable]

    private func entry(_ dof: Int, _ value: Double) -> GlobalEnergyJacobianEntry {
        GlobalEnergyJacobianEntry(dof: dof, value: value)
    }

    private func fixture(rowCount: Int, stiffnessSpan: Bool = false) -> GlobalEnergySystem {
        let n = 24
        let baseRows = (0..<12).map { i in
            GlobalEnergyRow(patternIndex: i, residual: 0.03, inverseCompliance: 0.7,
                jacobian: [entry(2 * i, 1), entry(2 * i + 1, -0.4)])
        }
        // Deterministic overlapping contact/friction-like stencils. Repeated supports
        // deliberately make the Schur block much larger than the primal system.
        let lowRows = (0..<rowCount).map { i -> GlobalLowRankRow in
            let a = i % n
            let b = (a + 1) % n
            let c = (a + 7) % n
            let stiffness = stiffnessSpan ? pow(10.0, Double(i % 13) - 6.0) : 0.2 + Double(i % 9) * 0.15
            return GlobalLowRankRow(firstDerivative: Double(i % 7 - 3) * 0.017,
                secondDerivative: stiffness,
                jacobian: [entry(a, 1), entry(b, -0.35), entry(c, 0.12)])
        }
        let base = (0..<n).map { Double($0 % 5 - 2) * 0.11 }
        var gradient = base
        for row in lowRows {
            for j in row.jacobian { gradient[j.dof] += row.firstDerivative * j.value }
        }
        return GlobalEnergySystem(energy: 0, gradient: gradient, baseGradient: base,
            rows: baseRows, baseDiagonal: (0..<n).map { 3 + Double($0 % 4) * 0.2 },
            dragOffDiagonal: Array(repeating: -0.15, count: n / 2), lowRankRows: lowRows)
    }

    private func solve(_ system: GlobalEnergySystem, backend: SparseBackend, residualCheck: Bool = true) throws -> SparseSolveResult? {
        var changed = system
        changed.baseDiagonal = system.baseDiagonal.map { $0 * 1.125 }
        var other = system
        other.baseDiagonal = system.baseDiagonal.map { $0 * 0.875 }
        let sequence = [system, changed, other, system]
        var outputs: [[[UInt64]?]] = []
        var finalResult: SparseSolveResult?
        // Legacy borrowed/fresh, owned-input/fresh, owned-input/refactor, each with independent symbolic storage.
        for mode in 0..<3 {
            var pattern = try XCTUnwrap(Kernel.makeGlobalSparsePattern(rowDOFs: system.rows.map { $0.jacobian.map(\.dof) },
                dofCount: system.gradient.count, includeDragCoupling: !system.dragOffDiagonal.isEmpty, backend: backend))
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

    private func fullMatrix(_ system: GlobalEnergySystem) -> [[Double]] {
        let n = system.gradient.count
        let equalities = system.lowRankRows.filter { $0.equalityResidual != nil }
        var matrix = Array(repeating: Array(repeating: 0.0, count: n + equalities.count), count: n + equalities.count)
        for i in 0..<n { matrix[i][i] = system.baseDiagonal[i] }
        for (i, value) in system.dragOffDiagonal.enumerated() {
            matrix[2 * i][2 * i + 1] = value
            matrix[2 * i + 1][2 * i] = value
        }
        func addOuter(_ jacobian: [GlobalEnergyJacobianEntry], _ weight: Double) {
            for a in jacobian { for b in jacobian { matrix[a.dof][b.dof] += weight * a.value * b.value } }
        }
        for row in system.rows { addOuter(row.jacobian, row.inverseCompliance) }
        for row in system.lowRankRows where row.equalityResidual == nil { addOuter(row.jacobian, row.secondDerivative) }
        for (i, row) in equalities.enumerated() {
            for j in row.jacobian { matrix[n + i][j.dof] = j.value; matrix[j.dof][n + i] = j.value }
        }
        return matrix
    }

    private func normInf(_ vector: [Double]) -> Double { vector.map(abs).max() ?? 0 }
    private func normInf(_ matrix: [[Double]]) -> Double { matrix.map { $0.reduce(0) { $0 + abs($1) } }.max() ?? 0 }

    private func pivotedSolve(_ matrix: [[Double]], _ rhs: [Double]) throws -> [Double] {
        var a = matrix
        var b = rhs
        let n = b.count
        for k in 0..<n {
            let pivot = (k..<n).max { abs(a[$0][k]) < abs(a[$1][k]) }!
            guard a[pivot][k].isFinite, abs(a[pivot][k]) > 0 else {
                XCTFail("Singular independent oracle")
                throw NSError(domain: "AcceleratedSchurSolveTests", code: 1)
            }
            if pivot != k { a.swapAt(pivot, k); b.swapAt(pivot, k) }
            for i in (k + 1)..<n {
                let scale = a[i][k] / a[k][k]
                a[i][k] = 0
                for j in (k + 1)..<n { a[i][j] -= scale * a[k][j] }
                b[i] -= scale * b[k]
            }
        }
        var x = Array(repeating: 0.0, count: n)
        for i in stride(from: n - 1, through: 0, by: -1) {
            var value = b[i]
            for j in (i + 1)..<n { value -= a[i][j] * x[j] }
            x[i] = value / a[i][i]
        }
        return x
    }

    private func verify(_ system: GlobalEnergySystem, maximumCondition: Double,
                        file: StaticString = #filePath, line: UInt = #line) throws {
        let matrix = fullMatrix(system)
        let rhs = system.gradient.map { -$0 } + system.lowRankRows.compactMap { $0.equalityResidual.map { -$0 } }
        let oracle = try pivotedSolve(matrix, rhs)
        // Estimate the actual infinity-norm condition number with the independent
        // oracle, so a large tolerance cannot silently admit a broken test fixture.
        var inverse = Array(repeating: Array(repeating: 0.0, count: rhs.count), count: rhs.count)
        for j in rhs.indices {
            var unit = Array(repeating: 0.0, count: rhs.count)
            unit[j] = 1
            let column = try pivotedSolve(matrix, unit)
            for i in rhs.indices { inverse[i][j] = column[i] }
        }
        let condition = normInf(matrix) * normInf(inverse)
        XCTAssertLessThan(condition, maximumCondition, file: file, line: line)
        // Conservative rounding budget for constructing m^2 Schur entries and
        // recovering n*m primal terms; independent of either backend's answer.
        let workDimension = Double(system.lowRankRows.count + rhs.count)
        let roundingBudget = 64 * Double.ulpOfOne * workDimension * workDimension
        let expected = Array(oracle.prefix(system.gradient.count))
        for backend in backends {
            let result = try XCTUnwrap(solve(system, backend: backend), file: file, line: line)
            XCTAssertEqual(result.solution.count, expected.count, file: file, line: line)
            let difference = zip(result.solution, expected).map { $0 - $1 }
            XCTAssertLessThanOrEqual(normInf(difference), roundingBudget * condition * max(1, normInf(expected)),
                "\(backend): full-system oracle mismatch", file: file, line: line)
            // Use oracle multipliers only for independently measuring the complete
            // KKT residual; production also reports its own multiplier residual.
            let fullSolution = result.solution + Array(oracle.dropFirst(expected.count))
            let residual = zip(matrix, rhs).map { row, target in zip(row, fullSolution).reduce(-target) { $0 + $1.0 * $1.1 } }
            let scale = normInf(matrix) * normInf(fullSolution) + normInf(rhs)
            XCTAssertLessThanOrEqual(normInf(residual) / max(scale, Double.leastNormalMagnitude), roundingBudget,
                "\(backend): complete equation residual", file: file, line: line)
            XCTAssertTrue(result.relativeResidual.isFinite, file: file, line: line)
            XCTAssertLessThanOrEqual(result.relativeResidual, roundingBudget * condition, file: file, line: line)
        }
    }

    func test331OverlappingRowsAgainstCompletePrimalOracle() throws {
        let system = fixture(rowCount: 331)
        XCTAssertEqual(system.lowRankRows.count, 331)
        try verify(system, maximumCondition: 100)
    }

    func test331RowsWithTwelveDecadesOfPositiveCurvature() throws {
        let system = fixture(rowCount: 331, stiffnessSpan: true)
        XCTAssertEqual(system.lowRankRows.map(\.secondDerivative).min(), 1e-6)
        XCTAssertEqual(system.lowRankRows.map(\.secondDerivative).max(), 1e6)
        try verify(system, maximumCondition: 100)
    }

    func testMixed331RowsAndIndependentEqualityKKT() throws {
        var system = fixture(rowCount: 331)
        system.lowRankRows.append(GlobalLowRankRow(firstDerivative: 0, secondDerivative: 0,
            jacobian: [entry(0, 1), entry(3, -0.2)], equalityResidual: 0.07))
        system.lowRankRows.append(GlobalLowRankRow(firstDerivative: 0, secondDerivative: 0,
            jacobian: [entry(1, 0.4), entry(8, 1)], equalityResidual: -0.04))
        try verify(system, maximumCondition: 100_000)
    }

    func testNearlyDependentButIndependentEqualitiesRemainSolvable() throws {
        let system = GlobalEnergySystem(energy: 0, gradient: [0.3, -0.1], baseGradient: [0.3, -0.1],
            rows: [], baseDiagonal: [1, 1], dragOffDiagonal: [], lowRankRows: [
                GlobalLowRankRow(firstDerivative: 0, secondDerivative: 0,
                    jacobian: [entry(0, 1)], equalityResidual: 0.2),
                GlobalLowRankRow(firstDerivative: 0, secondDerivative: 0,
                    jacobian: [entry(0, 1), entry(1, 0.01)], equalityResidual: 0.201)
            ])
        try verify(system, maximumCondition: 100_000)
        for backend in backends {
            let result = try XCTUnwrap(solve(system, backend: backend))
            // These two constraints uniquely determine the primal answer. Unlike
            // exact duplicate constraints, a small positive Schur pivot is valid.
            XCTAssertEqual(result.solution[0], -0.2, accuracy: 1e-10)
            XCTAssertEqual(result.solution[1], -0.1, accuracy: 1e-10)
        }
    }

    func testDuplicateEqualityAndIndefiniteBaseAreRejected() throws {
        var system = GlobalEnergySystem(energy: 0, gradient: [1, -1], baseGradient: [1, -1],
            rows: [], baseDiagonal: [1, 1], dragOffDiagonal: [], lowRankRows: [])
        let equality = GlobalLowRankRow(firstDerivative: 0, secondDerivative: 0,
            jacobian: [entry(0, 1)], equalityResidual: 0.2)
        system.lowRankRows = [equality, equality]
        for backend in backends { XCTAssertNil(try solve(system, backend: backend)) }
        system.lowRankRows = []
        system.baseDiagonal[0] = -1
        for backend in backends { XCTAssertNil(try solve(system, backend: backend)) }
    }

    func testInvalidCurvatureAndNonfiniteRightHandSidesAreRejected() throws {
        for curvature in [0.0, -1.0, Double.infinity, Double.nan] {
            var system = fixture(rowCount: 0)
            system.lowRankRows = [GlobalLowRankRow(firstDerivative: 0.1, secondDerivative: curvature,
                jacobian: [entry(0, 1)])]
            for backend in backends { XCTAssertNil(try solve(system, backend: backend)) }
        }
        for invalid in [Double.infinity, Double.nan] {
            var system = fixture(rowCount: 1)
            system.lowRankRows = [GlobalLowRankRow(firstDerivative: invalid, secondDerivative: 1,
                jacobian: [entry(0, 1)])]
            for backend in backends { XCTAssertNil(try solve(system, backend: backend, residualCheck: false)) }
            system.lowRankRows = [GlobalLowRankRow(firstDerivative: 0, secondDerivative: 0,
                jacobian: [entry(0, 1)], equalityResidual: invalid)]
            for backend in backends { XCTAssertNil(try solve(system, backend: backend, residualCheck: false)) }
        }
    }

    func testPredictionPublishesCompleteGradientWhenResidualCheckIsDisabled() throws {
        var prediction = fixture(rowCount: 8)
        // Sliding slope removal and the replacement quadratic must both publish
        // their complete predicted gradient. Disabling residual reads changes no RHS.
        prediction.baseGradient[0] -= 0.37
        prediction.gradient[0] -= 0.37
        prediction.lowRankRows.append(GlobalLowRankRow(firstDerivative: 0.84,
            secondDerivative: 2, jacobian: [entry(0, 1)]))
        prediction.gradient[0] += 0.84
        let matrix = fullMatrix(prediction)
        let expected = try pivotedSolve(matrix, prediction.gradient.map { -$0 })
        for backend in backends {
            let result = try XCTUnwrap(solve(prediction, backend: backend, residualCheck: false))
            for i in expected.indices { XCTAssertEqual(result.solution[i], expected[i], accuracy: 1e-12) }
            XCTAssertTrue(result.residualNorm.isNaN)
            XCTAssertTrue(result.relativeResidual.isNaN)
        }
    }
}
