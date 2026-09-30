import Accelerate
import Darwin
import Foundation

func denseSolveBaseline(
        matrix: [[Double]],
        rightHandSide: [Double]
    ) -> [Double]? {
        let count = rightHandSide.count
        guard count > 0, matrix.count == count, matrix.allSatisfy({ $0.count == count }) else { return nil }
        var lower = Array(repeating: Array(repeating: 0.0, count: count), count: count)
        for row in 0..<count {
            for column in 0...row {
                var value = matrix[row][column]
                if column > 0 {
                    for inner in 0..<column { value -= lower[row][inner] * lower[column][inner] }
                }
                if row == column {
                    guard value > 0.0, value.isFinite else { return nil }
                    lower[row][column] = sqrt(value)
                } else {
                    lower[row][column] = value / lower[column][column]
                }
            }
        }
        var forward = Array(repeating: 0.0, count: count)
        for row in 0..<count {
            var value = rightHandSide[row]
            if row > 0 {
                for column in 0..<row { value -= lower[row][column] * forward[column] }
            }
            forward[row] = value / lower[row][row]
        }
        var solution = Array(repeating: 0.0, count: count)
        for row in stride(from: count - 1, through: 0, by: -1) {
            var value = forward[row]
            if row + 1 < count {
                for column in (row + 1)..<count { value -= lower[column][row] * solution[column] }
            }
            solution[row] = value / lower[row][row]
        }
        return solution.allSatisfy(\.isFinite) ? solution : nil
    }

func denseSolveCandidate(
        matrix: [[Double]],
        rightHandSide: [Double]
    ) -> [Double]? {
        let count = rightHandSide.count
        guard count > 0, matrix.count == count, matrix.allSatisfy({ $0.count == count }) else { return nil }
        guard var dimension = __CLPK_integer(exactly: count) else { return nil }
        // Factor the same scaled Schur matrix, using the same lower triangle as the scalar Cholesky.
        // Hundreds of contact/friction rows make its cubic Swift loop dominate a pressed balloon's step.
        var factor = Array(repeating: 0.0, count: count * count)
        for column in 0..<count {
            for row in column..<count { factor[column * count + row] = matrix[row][column] }
        }
        var triangle: Int8 = 76 // LAPACK 'L': column-major lower triangle.
        var leadingDimension = dimension
        var info: __CLPK_integer = 0
        factor.withUnsafeMutableBufferPointer { buffer in
            _ = dpotrf_(&triangle, &dimension, buffer.baseAddress!, &leadingDimension, &info)
        }
        guard info == 0, (0..<count).allSatisfy({
            let diagonal = factor[$0 * count + $0]
            return diagonal > 0.0 && diagonal.isFinite
        }) else { return nil }
        var solution = rightHandSide
        var rightHandSideCount: __CLPK_integer = 1
        var solutionLeadingDimension = dimension
        factor.withUnsafeMutableBufferPointer { factorBuffer in
            solution.withUnsafeMutableBufferPointer { solutionBuffer in
                _ = dpotrs_(&triangle, &dimension, &rightHandSideCount, factorBuffer.baseAddress!,
                            &leadingDimension, solutionBuffer.baseAddress!, &solutionLeadingDimension, &info)
            }
        }
        guard info == 0 else { return nil }
        return solution.allSatisfy(\.isFinite) ? solution : nil
    }

func makeMatrix(_ count: Int) -> [[Double]] {
    var matrix = Array(repeating: Array(repeating: 0.0, count: count), count: count)
    for row in 0..<count {
        matrix[row][row] = 2.0
        if row + 1 < count {
            for column in (row + 1)..<count {
                let phase = Double((row + 1) * 7919 + (column + 1) * 104729)
                let value = 0.15 * sin(phase * 0.000013) * cos(phase * 0.0000031) / Double(count)
                matrix[row][column] = value
                matrix[column][row] = value
            }
        }
    }
    return matrix
}

func makeRightHandSide(_ count: Int) -> [Double] {
    (0..<count).map { sin(Double($0 + 1) * 0.37) }
}

func norm(_ values: [Double]) -> Double {
    sqrt(values.reduce(0.0) { $0 + $1 * $1 })
}

func relativeResidual(matrix: [[Double]], solution: [Double], rhs: [Double]) -> Double {
    let residual = matrix.indices.map { row in
        matrix[row].indices.reduce(-rhs[row]) { $0 + matrix[row][$1] * solution[$1] }
    }
    return norm(residual) / max(norm(rhs), 1.0)
}

func relativeDifference(_ lhs: [Double], _ rhs: [Double]) -> Double {
    norm(zip(lhs, rhs).map(-)) / max(norm(lhs), 1.0)
}

func elapsedMilliseconds(_ body: () -> Void) -> Double {
    let start = DispatchTime.now().uptimeNanoseconds
    body()
    return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000.0
}

let cases: [(Int, Int)] = [(1, 5), (16, 5), (96, 3), (331, 1), (560, 1)]
var results: [[String: Any]] = []
for (count, repeats) in cases {
    let matrix = makeMatrix(count)
    let rhs = makeRightHandSide(count)
    var baselineMilliseconds: [Double] = []
    var candidateMilliseconds: [Double] = []
    var baselineSolution: [Double] = []
    var candidateSolution: [Double] = []
    for _ in 0..<repeats {
        let baselineTime = elapsedMilliseconds {
            baselineSolution = denseSolveBaseline(matrix: matrix, rightHandSide: rhs) ?? []
        }
        baselineMilliseconds.append(baselineTime)
        let candidateTime = elapsedMilliseconds {
            candidateSolution = denseSolveCandidate(matrix: matrix, rightHandSide: rhs) ?? []
        }
        candidateMilliseconds.append(candidateTime)
    }
    guard baselineSolution.count == count, candidateSolution.count == count else {
        fatalError("solver returned nil for SPD matrix size \(count)")
    }
    results.append([
        "size": count,
        "repeats": repeats,
        "baseline_ms": baselineMilliseconds,
        "candidate_ms": candidateMilliseconds,
        "baseline_relative_residual": relativeResidual(matrix: matrix, solution: baselineSolution, rhs: rhs),
        "candidate_relative_residual": relativeResidual(matrix: matrix, solution: candidateSolution, rhs: rhs),
        "relative_solution_difference": relativeDifference(baselineSolution, candidateSolution),
    ])
}

let nonPositiveDefinite = [[1.0, 2.0], [2.0, 1.0]]
let invalidRHS = [1.0, 1.0]
let baselineRejects = denseSolveBaseline(matrix: nonPositiveDefinite, rightHandSide: invalidRHS) == nil
let candidateRejects = denseSolveCandidate(matrix: nonPositiveDefinite, rightHandSide: invalidRHS) == nil
guard baselineRejects && candidateRejects else {
    fatalError("non-positive-definite case was not rejected by both solvers")
}

let document: [String: Any] = [
    "cases": results,
    "non_positive_definite": ["baseline_rejected": baselineRejects, "candidate_rejected": candidateRejects],
]
let json = try JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys])
print(String(decoding: json, as: UTF8.self))
