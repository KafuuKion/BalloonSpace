import Accelerate
import Darwin
import Foundation
import XCTest
@testable import BalloonWorld2

final class SparseNumericSessionTests: XCTestCase {
    private func bits(_ result: SparseSolveResult?) -> [UInt64]? {
        result.map { $0.solution.map(\.bitPattern) + [$0.residualNorm.bitPattern, $0.relativeResidual.bitPattern] }
    }
    private func system(_ diagonal: [Double], drag: [Double] = [], curvature: Double? = nil) -> GlobalEnergySystem {
        GlobalEnergySystem(energy: 0, gradient: [1, 1], baseGradient: [1, 1], rows: [], baseDiagonal: diagonal,
            dragOffDiagonal: drag, lowRankRows: curvature.map { [.init(firstDerivative: 0, secondDerivative: $0,
                jacobian: [.init(dof: 0, value: 1), .init(dof: 1, value: 1)])] } ?? [])
    }
    private func pattern(drag: Bool = true) throws -> GlobalSparsePattern {
        try XCTUnwrap(Kernel.makeGlobalSparsePattern(rowDOFs: [], dofCount: 2, includeDragCoupling: drag, backend: .accelerate))
    }
    private func attributes(transpose: Bool = false, kind: SparseKind_t = SparseSymmetric,
                            triangle: SparseTriangle_t = SparseLowerTriangle) -> SparseAttributes_t {
        SparseAttributes_t(transpose: transpose, triangle: triangle, kind: kind, _reserved: 0, _allocatedBySparse: false)
    }
    private func independentSolve(_ matrix: [[Double]], rhs: [Double]) throws -> [Double] {
        var a = matrix, b = rhs
        for k in rhs.indices {
            let pivot = (k..<rhs.count).max { abs(a[$0][k]) < abs(a[$1][k]) }!
            guard a[pivot][k].isFinite, abs(a[pivot][k]) > 0 else { throw NSError(domain: "IndependentNumericOracle", code: 1) }
            a.swapAt(k, pivot); b.swapAt(k, pivot)
            for row in (k + 1)..<rhs.count {
                let ratio = a[row][k] / a[k][k]
                for column in k..<rhs.count { a[row][column] -= ratio * a[k][column] }
                b[row] -= ratio * b[k]
            }
        }
        var x = Array(repeating: 0.0, count: rhs.count)
        for row in stride(from: rhs.count - 1, through: 0, by: -1) {
            x[row] = (b[row] - ((row + 1)..<rhs.count).reduce(0.0) { $0 + a[row][$1] * x[$1] }) / a[row][row]
        }
        return x
    }
    func testOwnedBuffersDynamicMatrixMultipleRHSSameExecutableBitsAndIndependentOracle() throws {
        let values: [[Double]] = [[2, 0.25, 3], [3, -0.125, 4], [4, -0.0, 5], [6, 0.0, 7]]
        let rhsColumns = [[1.0, -2], [1, 2, 3, -4], [2, 3], [1, 2, 3, 4, -5, 6]]
        var modes: [[[UInt64]]] = []
        for reuse in [false, true] {
            let p = try pattern()
            defer { WorldPatternCache.release(p) }
            let session = try XCTUnwrap(SparseNumericFactorSession(pattern: p, dimension: 2, reuseNumeric: reuse))
            defer { session.close() }
            var outputs: [[UInt64]] = []
            for (matrixValues, sourceRHS) in zip(values, rhsColumns) {
                var rhs = sourceRHS, solved = Array(repeating: 0.0, count: rhs.count)
                XCTAssertTrue(session.solve(pattern: p, dimension: 2, attributes: attributes(), blockSize: 1,
                    values: matrixValues, rightHandSides: &rhs, solvedValues: &solved, columnCount: rhs.count / 2,
                    source: .direct, retry: false))
                let a = [[matrixValues[0], matrixValues[1]], [matrixValues[1], matrixValues[2]]]
                for column in 0..<(sourceRHS.count / 2) {
                    let expected = try independentSolve(a, rhs: Array(sourceRHS[(2 * column)..<(2 * column + 2)]))
                    for row in 0..<2 { XCTAssertEqual(solved[2 * column + row], expected[row], accuracy: 2e-13) }
                }
                outputs.append(solved.map(\.bitPattern))
            }
            XCTAssertEqual(session.factorCalls, reuse ? 1 : 4)
            XCTAssertEqual(session.refactorCalls, reuse ? 3 : 0)
            session.close(); let cleanups = session.numericCleanups; session.close()
            XCTAssertEqual(session.numericCleanups, cleanups)
            modes.append(outputs)
        }
        XCTAssertEqual(modes[0], modes[1])
    }
    func testNumericallyFailedInitializedFactorCanRecoverWithoutSolvingOldFactor() throws {
        var modes: [[[UInt64]?]] = []
        for reuse in [false, true] {
            var p = try pattern(drag: false)
            defer { WorldPatternCache.release(p) }
            let session = try XCTUnwrap(SparseNumericFactorSession(pattern: p, dimension: 2, reuseNumeric: reuse))
            defer { session.close() }
            var rows: [SparseNumericSessionEvent] = [], results: [[UInt64]?] = []
            for diagonal in [[2.0, 3], [-2, 3], [4, 5]] {
                let result = Kernel.solveSparsePositiveDefinite(system: system(diagonal), pattern: &p,
                    numericSession: session, numericObserver: { rows.append($0) })
                results.append(bits(result))
            }
            XCTAssertNotNil(results[0]); XCTAssertNil(results[1]); XCTAssertNotNil(results[2])
            XCTAssertEqual(rows.count, 3)
            XCTAssertNotEqual(rows[1].status, 0); XCTAssertTrue(rows[1].numericInitialized)
            XCTAssertEqual(rows[2].status, 0)
            XCTAssertEqual(rows[2].operation, reuse ? .refactor : .factor)
            modes.append(results)
        }
        XCTAssertEqual(modes[0], modes[1])
    }
    func testRealFoldNumericFailureRetriesSuccessfullyWithSameSession() throws {
        let s = system([1, 1 + Double.ulpOfOne], drag: [1], curvature: 3)
        var modes: [[UInt64]?] = []
        for reuse in [false, true] {
            var p = try pattern()
            defer { WorldPatternCache.release(p) }
            let session = try XCTUnwrap(SparseNumericFactorSession(pattern: p, dimension: 2, reuseNumeric: reuse))
            defer { session.close() }
            var rows: [SparseNumericSessionEvent] = []
            let result = try XCTUnwrap(Kernel.solveSparsePositiveDefinite(system: s, pattern: &p,
                numericSession: session, numericObserver: { rows.append($0) }))
            XCTAssertEqual(rows.count, 2, "A success without numeric failure is not retry coverage")
            guard rows.count == 2 else { return }
            XCTAssertFalse(rows[0].retry); XCTAssertNotEqual(rows[0].status, 0); XCTAssertTrue(rows[0].numericInitialized)
            XCTAssertTrue(rows[1].retry); XCTAssertEqual(rows[1].status, 0)
            XCTAssertEqual(rows[1].operation, reuse ? .refactor : .factor)
            // K0*(-0.25,0) + 3*J*(J dot (-0.25,0)) = (-1,-1), independently of rounded dense H assembly.
            XCTAssertEqual(result.solution[0], -0.25, accuracy: 2e-12); XCTAssertEqual(result.solution[1], 0, accuracy: 2e-12)
            XCTAssertLessThanOrEqual(result.relativeResidual, 2e-11)
            modes.append(bits(result))
        }
        XCTAssertEqual(modes[0], modes[1])
    }
    func testFoldAndOriginalRetryBothFailRemainNilAndKeepMode() throws {
        var modes: [[UInt64]?] = []
        for reuse in [false, true] {
            var p = try pattern(drag: false)
            defer { WorldPatternCache.release(p) }
            let session = try XCTUnwrap(SparseNumericFactorSession(pattern: p, dimension: 2, reuseNumeric: reuse))
            defer { session.close() }
            var s = system([-2, 3])
            s.lowRankRows = [.init(firstDerivative: 0, secondDerivative: 1, jacobian: [.init(dof: 0, value: 1)])]
            var rows: [SparseNumericSessionEvent] = []
            let result = Kernel.solveSparsePositiveDefinite(system: s, pattern: &p, numericSession: session,
                numericObserver: { rows.append($0) })
            XCTAssertNil(result); XCTAssertEqual(rows.map(\.retry), [false, true]); XCTAssertTrue(rows.allSatisfy { $0.status != 0 })
            modes.append(bits(result))
        }
        XCTAssertEqual(modes[0], modes[1])
    }
    func testCompleteCSCAndAttributesMustMatchBeforeAnyNumericCall() throws {
        let p = try pattern()
        defer { WorldPatternCache.release(p) }
        let session = try XCTUnwrap(SparseNumericFactorSession(pattern: p, dimension: 2))
        defer { session.close() }
        var alteredStarts = p; alteredStarts.columnStarts[1] = 1
        var alteredRows = p; alteredRows.rowIndices[1] = 0
        for (changed, attrs, block, n) in [(alteredStarts, attributes(), UInt8(1), 2), (alteredRows, attributes(), 1, 2),
            (p, attributes(transpose: true), 1, 2), (p, attributes(kind: SparseOrdinary), 1, 2),
            (p, attributes(triangle: SparseUpperTriangle), 1, 2), (p, attributes(), 2, 2), (p, attributes(), 1, 3)] {
            var rhs = [1.0, 2], solved = [0.0, 0]
            var events: [SparseNumericSessionEvent] = []
            XCTAssertFalse(session.solve(pattern: changed, dimension: n, attributes: attrs, blockSize: block,
                values: [2, 0, 3], rightHandSides: &rhs, solvedValues: &solved, columnCount: 1,
                source: .direct, retry: false, observer: { events.append($0) }))
            XCTAssertEqual(events.first?.operation, .structureMismatch)
        }
        XCTAssertEqual(session.factorCalls, 0); XCTAssertEqual(session.refactorCalls, 0)
    }
    func testIndependentSymbolicRetainSurvivesOriginalCleanupAndCloseIsIdempotent() throws {
        var p = try pattern(drag: false)
        let session = try XCTUnwrap(SparseNumericFactorSession(pattern: p, dimension: 2))
        WorldPatternCache.release(p)
        let result = Kernel.solveSparsePositiveDefinite(system: system([2, 3]), pattern: &p, numericSession: session)
        XCTAssertNotNil(result)
        session.close(); session.close(); XCTAssertEqual(session.numericCleanups, 1)
    }
    private final class AllocationGate: @unchecked Sendable {
        static let shared = AllocationGate()
        private let lock = NSLock()
        private var reject = false
        func rejectOne() { lock.lock(); reject = true; lock.unlock() }
        func allocate(_ size: Int) -> UnsafeMutableRawPointer? {
            lock.lock(); let fail = reject; reject = false; lock.unlock()
            return fail ? nil : Darwin.malloc(size)
        }
    }
    private func allocationControlledPattern() throws -> GlobalSparsePattern {
        var p = try pattern(drag: false)
        defer { WorldPatternCache.release(p) }
        var symbolic: SparseOpaqueSymbolicFactorization?
        var inputSignature: SparseMatrixInputSignature?
        p.columnStarts.withUnsafeMutableBufferPointer { columns in p.rowIndices.withUnsafeMutableBufferPointer { rows in
            let structure = SparseMatrixStructure(rowCount: 2, columnCount: 2, columnStarts: columns.baseAddress!,
                rowIndices: rows.baseAddress!, attributes: attributes(), blockSize: 1)
            let options = SparseSymbolicFactorOptions(control: SparseDefaultControl, orderMethod: SparseOrderDefault,
                order: nil, ignoreRowsAndColumns: nil, malloc: { AllocationGate.shared.allocate($0) },
                free: { Darwin.free($0) }, reportError: { _ in })
            let factorizationType = SparseFactorizationCholesky
            inputSignature = SparseMatrixInputSignature(structure: structure, factorizationType: factorizationType)
            symbolic = SparseFactor(factorizationType, structure, options)
        } }
        let held = try XCTUnwrap(symbolic); XCTAssertEqual(held.status, SparseStatusOK)
        return GlobalSparsePattern(columnStarts: p.columnStarts, rowIndices: p.rowIndices, diagonalSlots: p.diagonalSlots,
            dragCouplingSlots: p.dragCouplingSlots, rowPairSlots: p.rowPairSlots, symbolicFactorization: held,
            portableFactorization: nil, sparseInputSignature: inputSignature)
    }
    func testActualNumericAllocationFailureHasNullPointerThenSuccessfulOriginalRetry() throws {
        var modes: [[UInt64]?] = []
        for reuse in [false, true] {
            var p = try allocationControlledPattern()
            defer { WorldPatternCache.release(p) }
            let session = try XCTUnwrap(SparseNumericFactorSession(pattern: p, dimension: 2, reuseNumeric: reuse))
            defer { session.close() }
            var s = system([2, 3]); s.lowRankRows = [.init(firstDerivative: 0, secondDerivative: 1, jacobian: [.init(dof: 0, value: 1)])]
            var rows: [SparseNumericSessionEvent] = []
            AllocationGate.shared.rejectOne()
            let result = try XCTUnwrap(Kernel.solveSparsePositiveDefinite(system: s, pattern: &p, numericSession: session,
                numericObserver: { rows.append($0) }))
            XCTAssertEqual(rows.count, 2)
            guard rows.count == 2 else { return }
            XCTAssertNotEqual(rows[0].status, 0); XCTAssertFalse(rows[0].numericInitialized)
            XCTAssertTrue(rows[1].retry); XCTAssertEqual(rows[1].operation, .factor); XCTAssertEqual(rows[1].status, 0)
            XCTAssertEqual(session.factorCalls, 2); XCTAssertEqual(session.refactorCalls, 0)
            XCTAssertEqual(result.solution[0], -1.0 / 3, accuracy: 2e-13); XCTAssertEqual(result.solution[1], -1.0 / 3, accuracy: 2e-13)
            modes.append(bits(result))
        }
        XCTAssertEqual(modes[0], modes[1])
    }
    func testRefactorWorkspaceAllocationFailureRetainsInitializedStorageThenRecovers() throws {
        var modes: [[[UInt64]?]] = []
        for reuse in [false, true] {
            var p = try allocationControlledPattern()
            defer { WorldPatternCache.release(p) }
            let session = try XCTUnwrap(SparseNumericFactorSession(pattern: p, dimension: 2, reuseNumeric: reuse))
            defer { session.close() }
            var rows: [SparseNumericSessionEvent] = [], results: [[UInt64]?] = []
            results.append(bits(Kernel.solveSparsePositiveDefinite(system: system([2, 3]), pattern: &p,
                numericSession: session, numericObserver: { rows.append($0) })))
            AllocationGate.shared.rejectOne()
            results.append(bits(Kernel.solveSparsePositiveDefinite(system: system([4, 5]), pattern: &p,
                numericSession: session, numericObserver: { rows.append($0) })))
            results.append(bits(Kernel.solveSparsePositiveDefinite(system: system([4, 5]), pattern: &p,
                numericSession: session, numericObserver: { rows.append($0) })))
            XCTAssertNotNil(results[0]); XCTAssertNil(results[1]); XCTAssertNotNil(results[2])
            XCTAssertEqual(rows.count, 3)
            guard rows.count == 3 else { return }
            XCTAssertEqual(rows[1].numericInitialized, reuse)
            XCTAssertNotEqual(rows[1].status, 0); XCTAssertEqual(rows[2].status, 0)
            XCTAssertEqual(rows[2].operation, reuse ? .refactor : .factor)
            modes.append(results)
        }
        XCTAssertEqual(modes[0], modes[1])
    }
    func testEmptyAndInvalidLowRankGuardDoNotEnterNumericAPI() throws {
        var p = try pattern(drag: false)
        defer { WorldPatternCache.release(p) }
        let session = try XCTUnwrap(SparseNumericFactorSession(pattern: p, dimension: 2))
        defer { session.close() }
        var invalid = system([2, 3]); invalid.lowRankRows = [.init(firstDerivative: 0, secondDerivative: .nan, jacobian: [])]
        let empty = GlobalEnergySystem(energy: 0, gradient: [], baseGradient: [], rows: [], baseDiagonal: [], dragOffDiagonal: [], lowRankRows: invalid.lowRankRows)
        var events: [SparseNumericSessionEvent] = []
        XCTAssertNil(Kernel.solveSparsePositiveDefinite(system: invalid, pattern: &p, numericSession: session,
            numericObserver: { events.append($0) }))
        XCTAssertEqual(Kernel.solveSparsePositiveDefinite(system: empty, pattern: &p, numericSession: session,
            numericObserver: { events.append($0) })?.solution, [])
        XCTAssertTrue(events.isEmpty); XCTAssertEqual(session.factorCalls, 0); XCTAssertEqual(session.refactorCalls, 0)
    }
    func testConstraintWrapperCarriesSameSessionThroughChangingEqualityRHSCount() throws {
        var outputs: [[[UInt64]?]] = []
        for enabled in [false, true] {
            var p = try pattern(drag: false)
            defer { WorldPatternCache.release(p) }
            let session = enabled ? try XCTUnwrap(SparseNumericFactorSession(pattern: p, dimension: 2)) : nil
            defer { session?.close() }
            var resultBits: [[UInt64]?] = [], events: [SparseNumericSessionEvent] = []
            for constrained in [false, true, false, true] {
                let equalities: [WorldConnectionMath.Equality] = constrained ? [.init(jacobian: [.init(dof: 0, value: 1)], residual: 0.08)] : []
                let result = WorldConnectionMath.solveConstrained(system: system([2, 3]), pattern: &p,
                    equalities: equalities, residualCheck: true, bufferedBaseValues: true,
                    numericSession: session, numericObserver: { events.append($0) }, numericSource: .worldMain)
                XCTAssertNotNil(result); resultBits.append(bits(result))
                if constrained { XCTAssertEqual(try XCTUnwrap(result).solution[0], -0.08, accuracy: 2e-13) }
            }
            XCTAssertEqual(events.map(\.columnCount), [1, 2, 1, 2])
            XCTAssertTrue(events.allSatisfy { $0.source == .worldMain && $0.backend == .accelerate })
            if enabled { XCTAssertEqual(session?.factorCalls, 1); XCTAssertEqual(session?.refactorCalls, 3) }
            outputs.append(resultBits)
        }
        XCTAssertEqual(outputs[0], outputs[1])
    }
    func testActualSDKSymbolicMetadataDoesNotReplaceLowerSymmetricInput() throws {
        let p = try pattern()
        defer { WorldPatternCache.release(p) }
        let signature = try XCTUnwrap(p.sparseInputSignature)
        let returned = try XCTUnwrap(p.symbolicFactorization)
        XCTAssertTrue(signature.isExpectedLowerSymmetric(dimension: 2))
        XCTAssertEqual(signature.kind, SparseSymmetric)
        XCTAssertEqual(signature.triangle, SparseLowerTriangle)
        print("SparseSymbolicMetadataWitness inputKind=\(signature.kind.rawValue) inputTriangle=\(signature.triangle.rawValue) returnedKind=\(returned.attributes.kind.rawValue) returnedTriangle=\(returned.attributes.triangle.rawValue)")
        // Other SDK/runtime versions may preserve the input fields; no output value is hardcoded here.
        let session = try XCTUnwrap(SparseNumericFactorSession(pattern: p, dimension: 2))
        defer { session.close() }
        var events: [SparseNumericSessionEvent] = []
        for matrixValues in [[2.0, 0.25, 3], [4, -0.5, 5]] {
            var rhs = [1.0, 2], solved = [0.0, 0]
            XCTAssertTrue(session.solve(pattern: p, dimension: 2, attributes: attributes(), blockSize: 1,
                values: matrixValues, rightHandSides: &rhs, solvedValues: &solved, columnCount: 1,
                source: .direct, retry: false, observer: { events.append($0) }))
            let expected = try independentSolve([[matrixValues[0], matrixValues[1]], [matrixValues[1], matrixValues[2]]], rhs: [1, 2])
            for index in solved.indices { XCTAssertEqual(solved[index], expected[index], accuracy: 2e-13) }
        }
        XCTAssertEqual(events.map(\.operation), [.factor, .refactor])
        XCTAssertTrue(events.allSatisfy { $0.status == 0 && $0.numericInitialized })
    }

    private func forgedSignatures(_ original: SparseMatrixInputSignature) -> [SparseMatrixInputSignature] {
        var changes: [SparseMatrixInputSignature] = []
        var s = original; s.rowCount = 3; changes.append(s)
        s = original; s.columnCount = 3; changes.append(s)
        s = original; s.blockSize = 2; changes.append(s)
        s = original; s.transpose = true; changes.append(s)
        s = original; s.kind = SparseOrdinary; changes.append(s)
        s = original; s.triangle = SparseUpperTriangle; changes.append(s)
        s = original; s.reserved = 1; changes.append(s)
        s = original; s.allocatedBySparse = true; changes.append(s)
        s = original; s.factorizationType = SparseFactorizationQR; changes.append(s)
        return changes
    }

    func testMissingAndForgedInputSignaturesRejectSessionInitialization() throws {
        let p = try pattern()
        defer { WorldPatternCache.release(p) }
        var missing = p; missing.sparseInputSignature = nil
        XCTAssertNil(SparseNumericFactorSession(pattern: missing, dimension: 2))
        for signature in forgedSignatures(try XCTUnwrap(p.sparseInputSignature)) {
            var forged = p; forged.sparseInputSignature = signature
            XCTAssertNil(SparseNumericFactorSession(pattern: forged, dimension: 2))
        }
        let portable = try XCTUnwrap(Kernel.makeGlobalSparsePattern(rowDOFs: [], dofCount: 2,
            includeDragCoupling: false, backend: .portable))
        XCTAssertNil(portable.sparseInputSignature)
        XCTAssertNil(SparseNumericFactorSession(pattern: portable, dimension: 2))
        let empty = try XCTUnwrap(Kernel.makeGlobalSparsePattern(rowDOFs: [], dofCount: 0,
            includeDragCoupling: false, backend: .accelerate))
        XCTAssertNil(empty.sparseInputSignature)
        XCTAssertNil(SparseNumericFactorSession(pattern: empty, dimension: 0))
    }

    func testBoundSignatureAndActualAttributeMismatchRejectBeforeNumericCalls() throws {
        let p = try pattern()
        defer { WorldPatternCache.release(p) }
        let session = try XCTUnwrap(SparseNumericFactorSession(pattern: p, dimension: 2))
        defer { session.close() }
        var missing = p; missing.sparseInputSignature = nil
        var alteredPatterns = [missing]
        for signature in forgedSignatures(try XCTUnwrap(p.sparseInputSignature)) {
            var forged = p; forged.sparseInputSignature = signature; alteredPatterns.append(forged)
        }
        func rejected(_ suppliedPattern: GlobalSparsePattern, _ actual: SparseAttributes_t) {
            var rhs = [1.0, 2], solved = [0.0, 0]
            var events: [SparseNumericSessionEvent] = []
            XCTAssertFalse(session.solve(pattern: suppliedPattern, dimension: 2, attributes: actual, blockSize: 1,
                values: [2, 0.25, 3], rightHandSides: &rhs, solvedValues: &solved, columnCount: 1,
                source: .direct, retry: false, observer: { events.append($0) }))
            XCTAssertEqual(events.map(\.operation), [.structureMismatch])
            XCTAssertEqual(rhs.map(\.bitPattern), [1.0, 2].map(\.bitPattern))
            XCTAssertEqual(solved.map(\.bitPattern), [0.0, 0].map(\.bitPattern))
        }
        for supplied in alteredPatterns { rejected(supplied, attributes()) }
        for actual in [attributes(transpose: true), attributes(kind: SparseOrdinary), attributes(triangle: SparseUpperTriangle),
            SparseAttributes_t(transpose: false, triangle: SparseLowerTriangle, kind: SparseSymmetric, _reserved: 1, _allocatedBySparse: false),
            SparseAttributes_t(transpose: false, triangle: SparseLowerTriangle, kind: SparseSymmetric, _reserved: 0, _allocatedBySparse: true)] {
            rejected(p, actual)
        }
        XCTAssertEqual(session.factorCalls, 0)
        XCTAssertEqual(session.refactorCalls, 0)
        XCTAssertEqual(session.numericCleanups, 0)
    }
}
