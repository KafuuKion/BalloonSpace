import Foundation

/// Experimental transport subproblem for Q82. Region storage is the visible area increment; edge flux is separate.
/// A connector can therefore pass gas with zero net area change. This is not installed in P3LocalFillMap.allocate.
struct P3LFTransportNetwork {
    struct Edge {
        let a: Int
        let b: Int
        let conductance: Double
    }

    struct Solution {
        let flux: [Double] // positive from edge.a to edge.b
        let pressure: [Double] // node 0 fixes the otherwise free pressure gauge at zero
        let dissipation: Double
        let maximumConservationResidual: Double
    }

    struct CoupledSolution {
        let areaIncrement: [Double]
        let transport: Solution
        let sourcePressure: Double
        let localEnergy: Double
    }

    let regionCount: Int
    let edges: [Edge]

    /// Exact linearized joint minimum: local energy sum(k_i deltaA_i^2/2) plus the transport dissipation above.
    /// This proves that a stiff connector can carry flux while storing almost no gas; the production laws are nonlinear.
    func solveCoupledLinear(suppliedArea: Double, sourceWeights: [Double], localStiffness: [Double]) -> CoupledSolution? {
        let n = regionCount
        guard n > 0, suppliedArea.isFinite, sourceWeights.count == n, localStiffness.count == n,
              sourceWeights.allSatisfy({ $0.isFinite && $0 >= 0 }),
              abs(sourceWeights.reduce(0, +) - 1) <= 1e-12,
              localStiffness.allSatisfy({ $0.isFinite && $0 > 0 }),
              edges.allSatisfy({ $0.a >= 0 && $0.a < n && $0.b >= 0 && $0.b < n && $0.a != $0.b
                  && $0.conductance.isFinite && $0.conductance > 0 }) else { return nil }
        if n == 1 {
            guard let transport = solve(deltaArea: [suppliedArea], sourceWeights: sourceWeights) else { return nil }
            return CoupledSolution(areaIncrement: [suppliedArea], transport: transport,
                                   sourcePressure: localStiffness[0] * suppliedArea,
                                   localEnergy: 0.5 * localStiffness[0] * suppliedArea * suppliedArea)
        }
        var laplacian = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        for edge in edges {
            let g = edge.conductance
            laplacian[edge.a][edge.a] += g
            laplacian[edge.b][edge.b] += g
            laplacian[edge.a][edge.b] -= g
            laplacian[edge.b][edge.a] -= g
        }
        // Unknowns: pressure[1...n-1], then the common source pressure lambda; pressure[0] is the gauge.
        var rows = [[Double]](repeating: [Double](repeating: 0, count: n + 1), count: n)
        for i in 1..<n {
            for j in 1..<n { rows[i - 1][j - 1] = laplacian[i][j] + (i == j ? 1 / localStiffness[i] : 0) }
            rows[i - 1][n - 1] = 1 / localStiffness[i]
            rows[i - 1][n] = sourceWeights[i] * suppliedArea
        }
        for j in 1..<n { rows[n - 1][j - 1] = 1 / localStiffness[j] }
        rows[n - 1][n - 1] = localStiffness.reduce(0.0) { $0 + 1 / $1 }
        rows[n - 1][n] = suppliedArea
        for column in 0..<n {
            guard let pivot = (column..<n).max(by: { abs(rows[$0][column]) < abs(rows[$1][column]) }),
                  abs(rows[pivot][column]) > 1e-14 else { return nil }
            if pivot != column { rows.swapAt(pivot, column) }
            let diagonal = rows[column][column]
            for row in (column + 1)..<n {
                let factor = rows[row][column] / diagonal
                rows[row][column] = 0
                for c in (column + 1)...n { rows[row][c] -= factor * rows[column][c] }
            }
        }
        var unknowns = [Double](repeating: 0, count: n)
        for column in (0..<n).reversed() {
            let sum = ((column + 1)..<n).reduce(rows[column][n]) { $0 - rows[column][$1] * unknowns[$1] }
            unknowns[column] = sum / rows[column][column]
        }
        let pressure = [0.0] + Array(unknowns.prefix(n - 1))
        let lambda = unknowns[n - 1]
        let area = (0..<n).map { (lambda + pressure[$0]) / localStiffness[$0] }
        guard let transport = solve(deltaArea: area, sourceWeights: sourceWeights),
              abs(area.reduce(0, +) - suppliedArea) <= 1e-9 * max(1, abs(suppliedArea)) else { return nil }
        let localEnergy = zip(localStiffness, area).reduce(0.0) { $0 + 0.5 * $1.0 * $1.1 * $1.1 }
        guard localEnergy.isFinite else { return nil }
        return CoupledSolution(areaIncrement: area, transport: transport, sourcePressure: lambda,
                               localEnergy: localEnergy)
    }

    /// Minimize sum_e q_e^2/(2 G_e) subject to div(q)_k = source_k sum_j(deltaArea_j) - deltaArea_k.
    /// The source weights sum to one. A fixed positive conductance does not require visible expansion of a connector.
    func solve(deltaArea: [Double], sourceWeights: [Double]) -> Solution? {
        let n = regionCount
        guard n > 0, deltaArea.count == n, sourceWeights.count == n,
              deltaArea.allSatisfy(\.isFinite), sourceWeights.allSatisfy({ $0.isFinite && $0 >= 0 }),
              abs(sourceWeights.reduce(0, +) - 1) <= 1e-12,
              edges.allSatisfy({ $0.a >= 0 && $0.a < n && $0.b >= 0 && $0.b < n && $0.a != $0.b
                  && $0.conductance.isFinite && $0.conductance > 0 }) else { return nil }
        let supplied = deltaArea.reduce(0, +)
        let balance = (0..<n).map { sourceWeights[$0] * supplied - deltaArea[$0] }
        if n == 1 {
            guard abs(balance[0]) <= 1e-12 * max(1, abs(supplied)) else { return nil }
            return Solution(flux: [], pressure: [0], dissipation: 0, maximumConservationResidual: abs(balance[0]))
        }

        // Ground node 0. The remaining weighted graph Laplacian is positive definite for a connected graph.
        var matrix = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        for edge in edges {
            let g = edge.conductance
            matrix[edge.a][edge.a] += g
            matrix[edge.b][edge.b] += g
            matrix[edge.a][edge.b] -= g
            matrix[edge.b][edge.a] -= g
        }
        var augmented = (1..<n).map { row in Array(matrix[row][1..<n]) + [balance[row]] }
        for column in 0..<(n - 1) {
            guard let pivot = (column..<(n - 1)).max(by: { abs(augmented[$0][column]) < abs(augmented[$1][column]) }),
                  abs(augmented[pivot][column]) > 1e-14 else { return nil }
            if pivot != column { augmented.swapAt(pivot, column) }
            let diagonal = augmented[column][column]
            for row in (column + 1)..<(n - 1) {
                let factor = augmented[row][column] / diagonal
                augmented[row][column] = 0
                for c in (column + 1)...(n - 1) { augmented[row][c] -= factor * augmented[column][c] }
            }
        }
        var pressure = [Double](repeating: 0, count: n)
        for column in (0..<(n - 1)).reversed() {
            let sum = ((column + 1)..<(n - 1)).reduce(augmented[column][n - 1]) {
                $0 - augmented[column][$1] * pressure[$1 + 1]
            }
            pressure[column + 1] = sum / augmented[column][column]
        }
        var divergence = [Double](repeating: 0, count: n)
        var flux: [Double] = []
        var dissipation = 0.0
        for edge in edges {
            let q = edge.conductance * (pressure[edge.a] - pressure[edge.b])
            flux.append(q)
            divergence[edge.a] += q
            divergence[edge.b] -= q
            dissipation += q * q / (2 * edge.conductance)
        }
        let residual = (0..<n).map { abs(divergence[$0] - balance[$0]) }.max() ?? 0
        guard residual <= 1e-9 * max(1, abs(supplied)), dissipation.isFinite else { return nil }
        return Solution(flux: flux, pressure: pressure, dissipation: dissipation,
                        maximumConservationResidual: residual)
    }
}
