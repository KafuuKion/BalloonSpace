import Foundation

// Mathematical gates of PortableSparseCholesky. Compiled only with PortableSparseCholesky.swift and without Accelerate:
//   swiftc -swift-version 6 -O -warnings-as-errors PortableSparseCholesky.swift PortableCholeskyTests.swift
// `--dump <path>` also writes the bit patterns of a fixed set of solutions for the cross-process comparison.

private struct TestFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: Bool, _ message: @autoclosure () -> String) throws {
    if !condition { throw TestFailure(description: message()) }
}

/// Deterministic 64-bit linear congruential generator (Knuth MMIX constants).
private struct Generator {
    var state: UInt64
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(UInt64(1) << 53)
    }
    mutating func symmetric() -> Double { 2.0 * next() - 1.0 }
    mutating func index(_ bound: Int) -> Int { Int(next() * Double(bound)) % bound }
}

/// Symmetric matrix stored densely for the oracle, with its lower-triangle CSC in ascending order.
private struct TestMatrix {
    let name: String
    let n: Int
    var dense: [[Double]]

    init(name: String, n: Int) {
        self.name = name
        self.n = n
        dense = Array(repeating: Array(repeating: 0.0, count: n), count: n)
    }

    mutating func add(_ i: Int, _ j: Int, _ value: Double) {
        dense[i][j] += value
        if i != j { dense[j][i] += value }
    }

    /// Lower CSC over the structural pattern; `structural` marks entries that exist even when their value is zero.
    func csc(structural: [[Bool]]? = nil) -> (columnStarts: [Int], rowIndices: [Int32], values: [Double]) {
        var starts = [0]
        var rows: [Int32] = []
        var values: [Double] = []
        for column in 0..<n {
            for row in column..<n where row == column || dense[row][column] != 0.0 || (structural?[row][column] ?? false) {
                rows.append(Int32(row))
                values.append(dense[row][column])
            }
            starts.append(rows.count)
        }
        return (starts, rows, values)
    }

    func multiply(_ x: [Double]) -> [Double] {
        (0..<n).map { row in (0..<n).reduce(0.0) { $0 + dense[row][$1] * x[$1] } }
    }
}

/// Dense Cholesky solve used as the oracle (independent row-major implementation).
private func denseCholeskySolve(_ matrix: [[Double]], _ rhs: [Double]) -> [Double]? {
    let n = rhs.count
    var lower = Array(repeating: Array(repeating: 0.0, count: n), count: n)
    for i in 0..<n {
        for j in 0...i {
            var sum = matrix[i][j]
            for k in 0..<j { sum -= lower[i][k] * lower[j][k] }
            if i == j {
                guard sum > 0.0 else { return nil }
                lower[i][i] = sum.squareRoot()
            } else {
                lower[i][j] = sum / lower[j][j]
            }
        }
    }
    var y = rhs
    for i in 0..<n {
        for k in 0..<i { y[i] -= lower[i][k] * y[k] }
        y[i] /= lower[i][i]
    }
    var i = n - 1
    while i >= 0 {
        for k in (i + 1)..<n { y[i] -= lower[k][i] * y[k] }
        y[i] /= lower[i][i]
        i -= 1
    }
    return y
}

/// Structural fill of the Cholesky factor of the permuted matrix by dense boolean elimination, and its tree.
private func bruteForceSymbolic(_ matrix: TestMatrix, permutation: [Int]) -> (nonzeros: Int, parent: [Int], pattern: [[Bool]]) {
    let n = matrix.n
    var pattern = (0..<n).map { i in (0..<n).map { j in matrix.dense[permutation[i]][permutation[j]] != 0.0 || i == j } }
    for k in 0..<n {
        let below = ((k + 1)..<max(k + 1, n)).filter { pattern[$0][k] }
        for a in below { for b in below { pattern[a][b] = true } }
    }
    var nonzeros = 0
    var parent = Array(repeating: -1, count: n)
    for j in 0..<n {
        for i in j..<n where pattern[i][j] {
            nonzeros += 1
            if i > j && parent[j] == -1 { parent[j] = i }
        }
    }
    return (nonzeros, parent, pattern)
}

private func norm(_ v: [Double]) -> Double { v.reduce(0.0) { $0 + $1 * $1 }.squareRoot() }

private func relativeDifference(_ a: [Double], _ b: [Double]) -> Double {
    let scale = norm(b)
    let difference = norm(zip(a, b).map { $0 - $1 })
    return scale > 0.0 ? difference / scale : difference
}

private func relativeResidual(_ matrix: TestMatrix, _ x: [Double], _ b: [Double]) -> Double {
    let product = matrix.multiply(x)
    let scale = norm(b)
    let residual = norm(zip(product, b).map { $0 - $1 })
    return scale > 0.0 ? residual / scale : residual
}

private func bitsEqual(_ a: [Double], _ b: [Double]) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { $0.bitPattern == $1.bitPattern }
}

// MARK: Fixtures

/// 2D grid Laplacian with `dofsPerNode` coupled components per node (the kernel's particle blocks), random positive
/// weights and a positive shift; SPD.
private func gridMatrix(_ name: String, width: Int, height: Int, dofsPerNode: Int, seed: UInt64, diagonals: Bool = true) -> TestMatrix {
    var generator = Generator(state: seed)
    let nodes = width * height
    var matrix = TestMatrix(name: name, n: nodes * dofsPerNode)
    func node(_ x: Int, _ y: Int) -> Int { y * width + x }
    var edges: [(Int, Int)] = []
    for y in 0..<height {
        for x in 0..<width {
            if x + 1 < width { edges.append((node(x, y), node(x + 1, y))) }
            if y + 1 < height { edges.append((node(x, y), node(x, y + 1))) }
            if diagonals && x + 1 < width && y + 1 < height { edges.append((node(x, y), node(x + 1, y + 1))) }
        }
    }
    for (a, b) in edges {
        // Rank-one edge stiffness on the dofsPerNode block: w * (e_a - e_b)(e_a - e_b)ᵀ ⊗ (d dᵀ) plus a small isotropic part.
        let w = 0.5 + generator.next()
        let direction = (0..<dofsPerNode).map { _ in generator.symmetric() }
        for p in 0..<dofsPerNode {
            for q in 0..<dofsPerNode {
                let value = w * (direction[p] * direction[q] + (p == q ? 0.1 : 0.0))
                let ap = a * dofsPerNode + p, aq = a * dofsPerNode + q
                let bp = b * dofsPerNode + p, bq = b * dofsPerNode + q
                matrix.dense[ap][aq] += value
                matrix.dense[bp][bq] += value
                matrix.dense[ap][bq] -= value
                matrix.dense[bp][aq] -= value
            }
        }
    }
    for i in 0..<matrix.n { matrix.dense[i][i] += 0.05 + 0.01 * generator.next() }
    return matrix
}

private func withDenseRows(_ base: TestMatrix, rows: [Int], seed: UInt64) -> TestMatrix {
    var generator = Generator(state: seed)
    var matrix = TestMatrix(name: base.name + "+denseRows", n: base.n)
    matrix.dense = base.dense
    for row in rows {
        var sum = 0.0
        for column in 0..<matrix.n where column != row {
            let value = 0.2 * generator.symmetric()
            matrix.add(row, column, value)
            sum += abs(value)
        }
        // Keep diagonal dominance so the matrix stays SPD.
        matrix.dense[row][row] += sum + 1.0
        for column in 0..<matrix.n where column != row { matrix.dense[column][column] += abs(matrix.dense[row][column]) }
    }
    return matrix
}

private func arrowMatrix(n: Int, seed: UInt64) -> TestMatrix {
    var generator = Generator(state: seed)
    var matrix = TestMatrix(name: "arrow", n: n)
    var sum = 0.0
    for i in 1..<n {
        let value = generator.symmetric()
        matrix.add(i, 0, value)
        matrix.dense[i][i] += abs(value) + 0.5
        sum += abs(value)
    }
    matrix.dense[0][0] += sum + 1.0
    return matrix
}

private func bandMatrix(n: Int, bandwidth: Int, seed: UInt64) -> TestMatrix {
    var generator = Generator(state: seed)
    var matrix = TestMatrix(name: "band\(bandwidth)", n: n)
    for i in 0..<n {
        for j in max(0, i - bandwidth)..<i {
            let value = generator.symmetric()
            matrix.add(i, j, value)
            matrix.dense[i][i] += abs(value)
            matrix.dense[j][j] += abs(value)
        }
        matrix.dense[i][i] += 0.3
    }
    return matrix
}

private func blockDiagonal(seed: UInt64) -> TestMatrix {
    // Three disconnected components interleaved in index order plus an isolated node.
    let a = gridMatrix("a", width: 4, height: 3, dofsPerNode: 1, seed: seed)
    let b = bandMatrix(n: 9, bandwidth: 2, seed: seed + 1)
    let c = arrowMatrix(n: 7, seed: seed + 2)
    let n = a.n + b.n + c.n + 1
    var matrix = TestMatrix(name: "blockDiagonal", n: n)
    // Interleave: component id = index % 3 until one runs out; the isolated node is last.
    var slots: [[Int]] = [[], [], []]
    let sizes = [a.n, b.n, c.n]
    var next = 0
    var remaining = sizes
    while remaining.contains(where: { $0 > 0 }) {
        for component in 0..<3 where remaining[component] > 0 {
            slots[component].append(next)
            next += 1
            remaining[component] -= 1
        }
    }
    for (component, part) in [a, b, c].enumerated() {
        for i in 0..<part.n { for j in 0..<part.n { matrix.dense[slots[component][i]][slots[component][j]] = part.dense[i][j] } }
    }
    matrix.dense[n - 1][n - 1] = 2.5
    return matrix
}

/// The same structure with new random values of the same sign pattern class (still SPD by diagonal dominance).
private func revalued(_ base: TestMatrix, seed: UInt64) -> TestMatrix {
    var generator = Generator(state: seed)
    var matrix = TestMatrix(name: base.name + "/revalued", n: base.n)
    for i in 0..<base.n {
        for j in 0..<i where base.dense[i][j] != 0.0 {
            let value = base.dense[i][j] * (0.5 + generator.next())
            matrix.add(i, j, value)
            matrix.dense[i][i] += abs(value)
            matrix.dense[j][j] += abs(value)
        }
        matrix.dense[i][i] += 0.1 + generator.next()
    }
    return matrix
}

private func randomRightHandSide(_ n: Int, seed: UInt64) -> [Double] {
    var generator = Generator(state: seed)
    return (0..<n).map { _ in generator.symmetric() }
}

private func analyse(_ matrix: TestMatrix) throws -> (PortableSparseCholesky, [Double]) {
    let csc = matrix.csc()
    let factor = try PortableSparseCholesky(dimension: matrix.n, columnStarts: csc.columnStarts, rowIndices: csc.rowIndices)
    return (factor, csc.values)
}

// Single-threaded test driver: each test appends its report lines here.
nonisolated(unsafe) private var summaryLines: [String] = []

/// Symbolic structure against brute-force elimination, then the solve against the dense oracle.
@discardableResult
private func checkMatrix(_ matrix: TestMatrix, seed: UInt64, fillBound: Int? = nil, report: Bool = true) throws -> (PortableSparseCholesky, Double) {
    var (factor, values) = try analyse(matrix)
    let n = matrix.n
    try expect(factor.permutation.sorted() == Array(0..<n), "\(matrix.name): permutation must be a permutation")
    try expect((0..<n).allSatisfy { factor.inversePermutation[factor.permutation[$0]] == $0 }, "\(matrix.name): inverse permutation")
    let brute = bruteForceSymbolic(matrix, permutation: factor.permutation)
    try expect(factor.factorNonzeroCount == brute.nonzeros, "\(matrix.name): nnz(L) \(factor.factorNonzeroCount) != brute force \(brute.nonzeros)")
    try expect(factor.parent == brute.parent, "\(matrix.name): elimination tree differs from brute force")
    for j in 0..<n {
        let rows = Array(factor.factorRowIndices[factor.factorColumnStarts[j]..<factor.factorColumnStarts[j + 1]])
        let expected = (j..<n).filter { brute.pattern[$0][j] }
        try expect(rows == expected, "\(matrix.name): pattern of column \(j)")
        if factor.parent[j] != -1 { try expect(factor.parent[j] > j, "\(matrix.name): postordered parent above child") }
    }
    if let fillBound { try expect(factor.factorNonzeroCount <= fillBound, "\(matrix.name): nnz(L) \(factor.factorNonzeroCount) above \(fillBound)") }
    try expect(factor.factorize(values: values), "\(matrix.name): SPD factorization must succeed")
    let rhs = randomRightHandSide(n, seed: seed)
    let x = factor.solve(rhs)
    guard let dense = denseCholeskySolve(matrix.dense, rhs) else { throw TestFailure(description: "\(matrix.name): oracle failed") }
    let error = relativeDifference(x, dense)
    let residual = relativeResidual(matrix, x, rhs)
    try expect(error <= 1e-10, "\(matrix.name): relative error to dense \(error)")
    try expect(residual <= 1e-13, "\(matrix.name): relative residual \(residual)")
    if report { summaryLines.append("\(matrix.name) n=\(n) nnzA=\(values.count) nnzL=\(factor.factorNonzeroCount) denseRel=\(error) residual=\(residual)") }
    return (factor, error)
}

// MARK: Tests

private func testTrivialSizes() throws {
    var empty = try PortableSparseCholesky(dimension: 0, columnStarts: [0], rowIndices: [])
    try expect(empty.factorize(values: []) && empty.solve([]).isEmpty, "n=0 must factor and solve")
    try expect(empty.solve(sparseRightHandSides: [(indices: [], values: [])]) == [[]], "n=0 sparse solve")
    var one = try PortableSparseCholesky(dimension: 1, columnStarts: [0, 1], rowIndices: [0])
    try expect(one.factorize(values: [4.0]), "n=1 must factor")
    try expect(one.solve([2.0]) == [0.5], "n=1 solve")
    try expect(one.solve(sparseRightHandSides: [(indices: [0], values: [3.0])]) == [[0.75]], "n=1 sparse solve")
    try expect(!one.factorize(values: [0.0]) && !one.factorize(values: [-1.0]), "n=1 non-positive pivot must fail")
    summaryLines.append("trivial n=0 and n=1 ok")
}

private func testGridLaplacian() throws {
    try checkMatrix(gridMatrix("grid9x7", width: 9, height: 7, dofsPerNode: 1, seed: 11), seed: 101)
    try checkMatrix(gridMatrix("grid8x6x2", width: 8, height: 6, dofsPerNode: 2, seed: 12), seed: 102)
    try checkMatrix(gridMatrix("grid20x15", width: 20, height: 15, dofsPerNode: 1, seed: 13, diagonals: false), seed: 103)
}

private func testDenseRows() throws {
    let base = gridMatrix("grid10x8", width: 10, height: 8, dofsPerNode: 2, seed: 21)
    // Two dense rows couple every unknown; they are detected and ordered last.
    let matrix = withDenseRows(base, rows: [7, 93], seed: 22)
    try checkMatrix(matrix, seed: 201)
    let (factor, _) = try analyse(matrix)
    try expect(Array(factor.permutation.suffix(2)).sorted() == [7, 93], "dense rows must be eliminated last: \(Array(factor.permutation.suffix(2)))")
}

private func testArrowBandBlock() throws {
    // Arrow: minimum degree eliminates the leaves first, so L has exactly the pattern of A (no fill).
    let arrow = arrowMatrix(n: 40, seed: 31)
    try checkMatrix(arrow, seed: 301, fillBound: arrow.csc().values.count)
    try checkMatrix(bandMatrix(n: 60, bandwidth: 3, seed: 32), seed: 302)
    try checkMatrix(blockDiagonal(seed: 33), seed: 303)
    let (block, _) = try analyse(blockDiagonal(seed: 33))
    let roots = block.parent.filter { $0 == -1 }.count
    try expect(roots == 4, "block diagonal must give a forest of 4 trees, got \(roots)")
}

private func testRepeatedPatternNewValues() throws {
    let base = gridMatrix("grid12x9x2", width: 12, height: 9, dofsPerNode: 2, seed: 41)
    var (factor, _) = try analyse(base)
    var lines: [String] = []
    for round in 0..<4 {
        let matrix = round == 0 ? base : revalued(base, seed: 400 + UInt64(round))
        let csc = matrix.csc(structural: base.dense.map { $0.map { $0 != 0.0 } })
        try expect(csc.values.count == factor.inputEntryCount, "revalued fixture must keep the pattern")
        try expect(factor.factorize(values: csc.values), "round \(round) factorization")
        let rhs = randomRightHandSide(matrix.n, seed: 410 + UInt64(round))
        let x = factor.solve(rhs)
        let dense = denseCholeskySolve(matrix.dense, rhs)!
        let error = relativeDifference(x, dense)
        let residual = relativeResidual(matrix, x, rhs)
        try expect(error <= 1e-10 && residual <= 1e-13, "round \(round): error \(error) residual \(residual)")
        // A fresh analysis of the same pattern must give the same bits (symbolic reuse equals re-analysis).
        var fresh = try PortableSparseCholesky(dimension: matrix.n, columnStarts: csc.columnStarts, rowIndices: csc.rowIndices)
        try expect(fresh.factorize(values: csc.values), "round \(round) fresh factorization")
        try expect(bitsEqual(fresh.factorValues, factor.factorValues), "round \(round): reused and fresh factors must be bitwise equal")
        try expect(bitsEqual(fresh.solve(rhs), x), "round \(round): reused and fresh solutions must be bitwise equal")
        lines.append("round\(round) denseRel=\(error) residual=\(residual)")
    }
    // A failed factorization leaves the factor unusable and the symbolic analysis reusable: the next successful
    // factorization gives bitwise the factor and solution of a fresh analysis. The early failure is at input slot 0; the
    // late one is at the last pivot, after every other supernode has been written and linked.
    let csc = base.csc()
    let rhs = randomRightHandSide(base.n, seed: 420)
    var fresh = try PortableSparseCholesky(dimension: base.n, columnStarts: csc.columnStarts, rowIndices: csc.rowIndices)
    try expect(fresh.factorize(values: csc.values), "fresh factorization")
    let freshSolution = fresh.solve(rhs)
    let lastPivot = factor.permutation[base.n - 1]
    for (label, slot) in [("early", 0), ("late", csc.columnStarts[lastPivot])] {
        var broken = csc.values
        broken[slot] = -1.0
        try expect(!factor.factorize(values: broken), "\(label) negative diagonal must fail")
        try expect(!factor.isFactorized, "\(label) failure must leave the factor unusable")
        try expect(factor.factorize(values: csc.values) && factor.isFactorized, "\(label): factorization after a failure must succeed")
        try expect(bitsEqual(factor.factorValues, fresh.factorValues), "\(label): factor after a failure must equal a fresh analysis bitwise")
        try expect(bitsEqual(factor.solve(rhs), freshSolution), "\(label): solution after a failure must equal a fresh analysis bitwise")
    }
    summaryLines.append("repeated pattern " + lines.joined(separator: " ") + " early and late failure then success equal a fresh analysis bitwise")
}

private func testNotPositiveDefinite() throws {
    // Indefinite: a grid Laplacian with one strongly negative diagonal.
    var indefinite = gridMatrix("indefinite", width: 6, height: 5, dofsPerNode: 1, seed: 51)
    indefinite.dense[17][17] = -3.0
    var (factor, values) = try analyse(indefinite)
    try expect(!factor.factorize(values: values), "indefinite matrix must fail")
    // Positive semidefinite with an exactly zero pivot in every order: path Laplacian with integer weights.
    var path = TestMatrix(name: "pathLaplacian", n: 9)
    for i in 0..<8 {
        path.add(i, i, 1.0)
        path.add(i + 1, i + 1, 1.0)
        path.add(i + 1, i, -1.0)
    }
    (factor, values) = try analyse(path)
    try expect(!factor.factorize(values: values), "semidefinite path Laplacian must fail")
    // Rank-deficient 2x2 block and a structurally present zero diagonal.
    var ones = TestMatrix(name: "ones", n: 3)
    ones.add(0, 0, 1.0); ones.add(1, 1, 1.0); ones.add(1, 0, 1.0); ones.add(2, 2, 1.0)
    (factor, values) = try analyse(ones)
    try expect(!factor.factorize(values: values), "rank-deficient block must fail")
    var zero = TestMatrix(name: "zeroDiagonal", n: 3)
    zero.add(0, 0, 1.0); zero.add(2, 2, 1.0)
    (factor, values) = try analyse(zero)
    try expect(!factor.factorize(values: values), "zero diagonal must fail")
    // Non-finite values.
    let grid = gridMatrix("grid5x5", width: 5, height: 5, dofsPerNode: 1, seed: 52)
    (factor, values) = try analyse(grid)
    var nan = values
    nan[3] = .nan
    try expect(!factor.factorize(values: nan), "NaN entry must fail")
    var infinite = values
    infinite[0] = .infinity
    try expect(!factor.factorize(values: infinite), "infinite diagonal must fail")
    var infiniteOff = values
    infiniteOff[1] = .infinity
    try expect(!factor.factorize(values: infiniteOff), "infinite off-diagonal must fail")
    summaryLines.append("not positive definite: indefinite, path Laplacian, rank-deficient block, zero diagonal, NaN, +inf diagonal and off-diagonal all fail")
}

private func testSparseAndMultipleRightHandSides() throws {
    let matrix = withDenseRows(gridMatrix("grid9x9x2", width: 9, height: 9, dofsPerNode: 2, seed: 61), rows: [40], seed: 62)
    var (factor, values) = try analyse(matrix)
    try expect(factor.factorize(values: values), "factorization")
    var generator = Generator(state: 63)
    var sparse: [(indices: [Int], values: [Double])] = []
    for count in [1, 3, 12, 1, 40, 6, 2] {
        var indices: [Int] = []
        for _ in 0..<count { indices.append(generator.index(matrix.n)) }
        sparse.append((indices: indices, values: indices.map { _ in generator.symmetric() }))
    }
    // A repeated index keeps its last value, as the kernel's dense construction does.
    sparse.append((indices: [5, 9, 5], values: [1.0, 2.0, -3.0]))
    sparse.append((indices: [], values: []))
    let solutions = factor.solve(sparseRightHandSides: sparse)
    var worst = 0.0
    for (index, entry) in sparse.enumerated() {
        var dense = Array(repeating: 0.0, count: matrix.n)
        for (i, v) in zip(entry.indices, entry.values) { dense[i] = v }
        let single = factor.solve(dense)
        try expect(zip(single, solutions[index]).allSatisfy { $0 == $1 }, "sparse right-hand side \(index) must equal the dense solve exactly")
        if norm(dense) > 0.0 {
            let oracle = denseCholeskySolve(matrix.dense, dense)!
            worst = max(worst, relativeDifference(solutions[index], oracle))
        } else {
            try expect(solutions[index].allSatisfy { $0 == 0.0 }, "empty right-hand side must give zero")
        }
    }
    try expect(worst <= 1e-10, "sparse right-hand sides against dense oracle: \(worst)")
    let dense = (0..<4).map { randomRightHandSide(matrix.n, seed: 640 + UInt64($0)) }
    let multiple = factor.solve(rightHandSides: dense)
    for (index, rhs) in dense.enumerated() {
        try expect(bitsEqual(multiple[index], factor.solve(rhs)), "multiple dense right-hand side \(index) must equal the single solve")
    }
    // Reversed order of the same sparse right-hand sides gives the same bits (no state leaks between solves).
    let reversed = factor.solve(sparseRightHandSides: sparse.reversed())
    for index in sparse.indices {
        try expect(bitsEqual(reversed[sparse.count - 1 - index], solutions[index]), "sparse solve \(index) must not depend on order")
    }
    summaryLines.append("sparse and multiple right-hand sides: \(sparse.count) sparse equal dense solves exactly, oracle worst \(worst), 4 dense multiple equal single")
}

private func testInvalidStructure() throws {
    func rejects(_ n: Int, _ starts: [Int], _ rows: [Int32]) -> Bool {
        (try? PortableSparseCholesky(dimension: n, columnStarts: starts, rowIndices: rows)) == nil
    }
    try expect(rejects(2, [0, 1, 1], [0]), "missing diagonal must be rejected")
    try expect(rejects(2, [0, 2, 3], [1, 0, 1]), "column not starting at its diagonal must be rejected")
    try expect(rejects(3, [0, 3, 4, 5], [0, 2, 1, 1, 2]), "descending rows must be rejected")
    try expect(rejects(2, [0, 2, 3], [0, 2, 1]), "row outside the matrix must be rejected")
    try expect(rejects(2, [0, 1], [0]), "wrong columnStarts length must be rejected")
    summaryLines.append("invalid structures rejected: 5")
}

/// The symbolic building blocks on the natural order, independent of the ordering and of the analysis pipeline:
/// elimination tree and L pattern against dense boolean elimination, and postorder as a valid topological order.
private func testSymbolicBuildingBlocks() throws {
    let fixtures = [
        gridMatrix("grid7x5", width: 7, height: 5, dofsPerNode: 2, seed: 91),
        withDenseRows(gridMatrix("grid6x6", width: 6, height: 6, dofsPerNode: 1, seed: 92), rows: [4], seed: 93),
        blockDiagonal(seed: 94),
    ]
    for matrix in fixtures {
        let csc = matrix.csc()
        let rows = csc.rowIndices.map { Int($0) }
        let parent = PortableSparseCholesky.eliminationTree(dimension: matrix.n, columnStarts: csc.columnStarts, rowIndices: rows)
        let brute = bruteForceSymbolic(matrix, permutation: Array(0..<matrix.n))
        try expect(parent == brute.parent, "\(matrix.name): natural-order elimination tree differs from brute force")
        let factor = try PortableSparseCholesky.factorPattern(dimension: matrix.n, columnStarts: csc.columnStarts, rowIndices: rows, parent: parent)
        try expect(factor.rowIndices.count == brute.nonzeros, "\(matrix.name): natural-order nnz(L) \(factor.rowIndices.count) != \(brute.nonzeros)")
        let post = PortableSparseCholesky.postorder(parent: parent)
        try expect(post.sorted() == Array(0..<matrix.n), "\(matrix.name): postorder must be a permutation")
        var position = Array(repeating: 0, count: matrix.n)
        for (k, node) in post.enumerated() { position[node] = k }
        try expect((0..<matrix.n).allSatisfy { parent[$0] == -1 || position[parent[$0]] > position[$0] }, "\(matrix.name): postorder puts a parent before its child")
    }
    summaryLines.append("natural-order elimination tree, L pattern and postorder: \(fixtures.count) fixtures equal brute force")
}

/// Exact minimum degree on the dense elimination graph (ties to the smaller index), the ordering-quality oracle.
private func exactMinimumDegreeOrder(_ matrix: TestMatrix) -> [Int] {
    let n = matrix.n
    var adjacent = (0..<n).map { i in (0..<n).map { j in i != j && matrix.dense[i][j] != 0.0 } }
    var eliminated = Array(repeating: false, count: n)
    var order: [Int] = []
    for _ in 0..<n {
        var best = -1
        var bestDegree = Int.max
        for i in 0..<n where !eliminated[i] {
            let degree = (0..<n).filter { !eliminated[$0] && adjacent[i][$0] }.count
            if degree < bestDegree { best = i; bestDegree = degree }
        }
        let neighbours = (0..<n).filter { !eliminated[$0] && adjacent[best][$0] }
        for a in neighbours { for b in neighbours where a != b { adjacent[a][b] = true } }
        eliminated[best] = true
        order.append(best)
    }
    return order
}

/// The ordering must be a fill-reducing one: nnz(L) within 10% of exact minimum degree and below the natural order's.
private func testOrderingQuality() throws {
    let fixtures = [
        gridMatrix("grid9x7", width: 9, height: 7, dofsPerNode: 1, seed: 11),
        gridMatrix("grid8x6x2", width: 8, height: 6, dofsPerNode: 2, seed: 12),
        gridMatrix("grid20x15", width: 20, height: 15, dofsPerNode: 1, seed: 13, diagonals: false),
        gridMatrix("grid12x10x2", width: 12, height: 10, dofsPerNode: 2, seed: 14),
        withDenseRows(gridMatrix("grid10x8", width: 10, height: 8, dofsPerNode: 2, seed: 21), rows: [7, 93], seed: 22),
    ]
    for matrix in fixtures {
        let (factor, _) = try analyse(matrix)
        let oracle = bruteForceSymbolic(matrix, permutation: exactMinimumDegreeOrder(matrix)).nonzeros
        let natural = bruteForceSymbolic(matrix, permutation: Array(0..<matrix.n)).nonzeros
        let ours = factor.factorNonzeroCount
        summaryLines.append("\(matrix.name) nnzL=\(ours) exactMinimumDegree=\(oracle) natural=\(natural)")
        try expect(Double(ours) <= 1.10 * Double(oracle), "\(matrix.name): nnz(L) \(ours) above 1.10 x exact minimum degree \(oracle)")
        try expect(ours < natural, "\(matrix.name): nnz(L) \(ours) not below the natural order's \(natural)")
    }
}

/// Seeded random unstructured patterns, so that supervariable detection (including lists with equal hashes but
/// different contents), element absorption and dense-row removal meet shapes the grid-like fixtures never produce.
/// Families: Erdos-Renyi, 2-DOF blocks on a random graph, rings with dense rows, cliques joined by a few edges, and a
/// chain with long rows. Values are random with diagonal dominance, so every matrix is SPD.
private func randomPatternMatrix(family: Int, index: Int, seed: UInt64) -> TestMatrix {
    var generator = Generator(state: seed)
    var edges: [(Int, Int)] = []
    let name: String
    var n: Int
    switch family {
    case 0:
        n = 5 + generator.index(196)
        let averageDegree = 1.0 + 7.0 * generator.next()
        let probability = min(1.0, averageDegree / Double(n - 1))
        for i in 0..<n { for j in 0..<i where generator.next() < probability { edges.append((i, j)) } }
        name = "erdosRenyi"
    case 1:
        let nodes = 3 + generator.index(98)
        n = 2 * nodes
        let probability = min(1.0, (1.0 + 5.0 * generator.next()) / Double(nodes - 1))
        var nodeEdges: [(Int, Int)] = (0..<nodes).map { ($0, $0) }
        for a in 0..<nodes { for b in 0..<a where generator.next() < probability { nodeEdges.append((a, b)) } }
        for (a, b) in nodeEdges {
            for p in 0..<2 { for q in 0..<2 where 2 * a + p > 2 * b + q { edges.append((2 * a + p, 2 * b + q)) } }
        }
        name = "blocks2dof"
    case 2:
        n = 20 + generator.index(181)
        for i in 1..<n { edges.append((i, i - 1)) }
        edges.append((n - 1, 0))
        for _ in 0..<(1 + generator.index(3)) {
            let row = generator.index(n)
            for j in 0..<n where j != row && generator.next() < 0.9 { edges.append((max(row, j), min(row, j))) }
        }
        name = "ringDenseRows"
    case 3:
        var cliques: [[Int]] = []
        n = 0
        for _ in 0..<(2 + generator.index(12)) {
            let size = 3 + generator.index(8)
            cliques.append(Array(n..<(n + size)))
            n += size
        }
        for clique in cliques { for a in clique { for b in clique where a > b { edges.append((a, b)) } } }
        for _ in 0..<(cliques.count + generator.index(cliques.count)) {
            let a = generator.index(n), b = generator.index(n)
            if a != b { edges.append((max(a, b), min(a, b))) }
        }
        name = "joinedCliques"
    default:
        n = 20 + generator.index(181)
        for i in 1..<n { edges.append((i, i - 1)) }
        for _ in 0..<(1 + generator.index(4)) {
            let row = generator.index(n)
            let share = 0.3 + 0.5 * generator.next()
            for j in 0..<n where j != row && generator.next() < share { edges.append((max(row, j), min(row, j))) }
        }
        name = "chainLongRows"
    }
    var matrix = TestMatrix(name: "\(name)#\(index)", n: n)
    for (i, j) in edges where i != j && matrix.dense[i][j] == 0.0 {
        var value = generator.symmetric()
        if value == 0.0 { value = 0.5 }
        matrix.add(i, j, value)
    }
    for i in 0..<n {
        let offDiagonal = (0..<n).reduce(0.0) { $1 == i ? $0 : $0 + abs(matrix.dense[i][$1]) }
        matrix.dense[i][i] = offDiagonal + 0.1 + generator.next()
    }
    return matrix
}

/// Random unstructured patterns: structure against brute-force elimination, solve against the dense oracle, and the
/// blocked multiple right-hand-side solve against single solves bitwise.
/// Erdos-Renyi gets the most cases: it is the family whose equal-hash supervariable candidates most often differ.
private func testRandomPatterns() throws {
    let casesPerFamily = [300, 60, 60, 60, 60]
    var worst = 0.0
    var largest = 0
    for family in 0..<5 {
        for index in 0..<casesPerFamily[family] {
            let matrix = randomPatternMatrix(family: family, index: index, seed: 9000 + UInt64(family * 1000 + index))
            var (factor, error) = try checkMatrix(matrix, seed: 9500 + UInt64(index), report: false)
            worst = max(worst, error)
            largest = max(largest, matrix.n)
            let rightHandSides = (0..<5).map { randomRightHandSide(matrix.n, seed: 9700 + UInt64(index * 5 + $0)) }
            let blocked = factor.solve(rightHandSides: rightHandSides)
            for (c, rhs) in rightHandSides.enumerated() {
                try expect(bitsEqual(blocked[c], factor.solve(rhs)), "\(matrix.name): blocked right-hand side \(c) must equal the single solve")
            }
        }
    }
    summaryLines.append("random patterns: \(casesPerFamily.reduce(0, +)) cases in 5 families (\(casesPerFamily.map(String.init).joined(separator: "/"))), n up to \(largest), structure equal brute force, oracle worst \(worst), 5 blocked right-hand sides equal single solves bitwise")
}

/// Bitwise determinism inside one process: two independent analyses and factorizations of the same input.
private func testInProcessDeterminism() throws {
    for matrix in determinismMatrices() {
        var first = try analyse(matrix)
        var second = try analyse(matrix)
        try expect(first.0.permutation == second.0.permutation, "\(matrix.name): ordering must be identical")
        try expect(first.0.factorize(values: first.1) && second.0.factorize(values: second.1), "\(matrix.name): factorization")
        try expect(bitsEqual(first.0.factorValues, second.0.factorValues), "\(matrix.name): factors must be bitwise equal")
        let rhs = randomRightHandSide(matrix.n, seed: 71)
        let a = first.0.solve(rhs)
        try expect(bitsEqual(a, second.0.solve(rhs)) && bitsEqual(a, first.0.solve(rhs)), "\(matrix.name): solves must be bitwise equal")
    }
    summaryLines.append("in-process determinism: \(determinismMatrices().count) matrices bitwise equal across two analyses and repeated solves")
}

private func determinismMatrices() -> [TestMatrix] {
    [
        gridMatrix("det-grid", width: 15, height: 11, dofsPerNode: 2, seed: 81),
        withDenseRows(gridMatrix("det-dense", width: 10, height: 10, dofsPerNode: 2, seed: 82), rows: [3, 150], seed: 83),
        blockDiagonal(seed: 84),
    ]
}

/// Writes every factor value and solution entry of the determinism set as hexadecimal bit patterns, one per line.
private func dump(to path: String) throws {
    var text = ""
    for matrix in determinismMatrices() {
        var (factor, values) = try analyse(matrix)
        guard factor.factorize(values: values) else { throw TestFailure(description: "dump factorization") }
        let solution = factor.solve(randomRightHandSide(matrix.n, seed: 71))
        text += "\(matrix.name) permutation " + factor.permutation.map(String.init).joined(separator: ",") + "\n"
        for value in factor.factorValues + solution { text += String(value.bitPattern, radix: 16) + "\n" }
    }
    try text.write(toFile: path, atomically: true, encoding: .utf8)
}

@main
private enum PortableCholeskyTestMain {
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--dump"), index + 1 < arguments.count {
            do {
                try dump(to: arguments[index + 1])
                print("DUMP written \(arguments[index + 1])")
            } catch {
                print("DUMP failed \(error)")
                exit(1)
            }
            return
        }
        let tests: [(String, () throws -> Void)] = [
            ("P1 n=0 and n=1", testTrivialSizes),
            ("P2 grid Laplacians against dense Cholesky", testGridLaplacian),
            ("P3 grid with dense rows", testDenseRows),
            ("P4 arrow, band and disconnected block diagonal", testArrowBandBlock),
            ("P5 same pattern with new values, symbolic reuse equals re-analysis", testRepeatedPatternNewValues),
            ("P6 not positive definite inputs fail", testNotPositiveDefinite),
            ("P7 sparse and multiple right-hand sides", testSparseAndMultipleRightHandSides),
            ("P8 invalid structures rejected", testInvalidStructure),
            ("P9 in-process bitwise determinism", testInProcessDeterminism),
            ("P10 elimination tree, L pattern and postorder on the natural order", testSymbolicBuildingBlocks),
            ("P11 ordering quality against exact minimum degree", testOrderingQuality),
            ("P12 random unstructured patterns against brute force and the dense oracle", testRandomPatterns),
        ]
        var passed = 0
        for (name, test) in tests {
            summaryLines = []
            do {
                try test()
                passed += 1
                for line in summaryLines { print("  " + line) }
                print("PASS \(name)")
            } catch {
                for line in summaryLines { print("  " + line) }
                print("FAIL \(name): \(error)")
            }
        }
        print("RESULT passed=\(passed) failed=\(tests.count - passed) total=\(tests.count)")
        if passed < tests.count { exit(1) }
    }
}
