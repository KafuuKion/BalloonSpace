import Foundation

/// Deterministic sparse Cholesky factorization `P A Pᵀ = L Lᵀ` of a symmetric positive definite matrix (decision 273).
///
/// Only Foundation is used: no Accelerate, no threads, no hashed containers and no fused multiply-add, so the same input
/// gives the same bits in every run and on every platform with IEEE doubles. The input is the lower triangle in compressed
/// sparse columns (`columnStarts`, `rowIndices`), every column starting at its diagonal with strictly ascending rows; the
/// numeric values are supplied per input slot, in the same order as `rowIndices`.
///
/// Symbolic analysis (once per pattern): fill-reducing minimum degree ordering on the graph of the matrix with adjacent
/// indistinguishable columns merged (two DOFs of one particle), dense rows ordered last, elimination tree by Liu's
/// ancestor algorithm, postorder, and the pattern of L from the row subtrees. Numeric factorization is left-looking and
/// column by column; a non-positive or non-finite pivot fails the factorization without any perturbation.
struct PortableSparseCholesky: Sendable {
    enum AnalysisError: Error, Equatable {
        case invalidStructure(String)
        /// A row-subtree walk left the elimination tree before reaching its row: the tree is not the matrix's.
        case inconsistentEliminationTree
    }

    let dimension: Int
    /// `permutation[k]` is the original index eliminated k-th; `inversePermutation` maps original indices to pivots.
    let permutation: [Int]
    let inversePermutation: [Int]
    /// Elimination tree over pivot indices (postordered, so every parent is larger than its child), -1 at a root.
    let parent: [Int]
    /// Pattern of L over pivot indices: each column starts at its diagonal and its rows ascend.
    let factorColumnStarts: [Int]
    let factorRowIndices: [Int]
    let inputEntryCount: Int
    /// Permuted lower triangle of the input: pivot rows per pivot column and the input slot that supplies each value.
    private let matrixColumnStarts: [Int]
    private let matrixRowIndices: [Int]
    private let matrixSourceSlots: [Int]

    private(set) var factorValues: [Double]
    private(set) var isFactorized = false

    // Workspace owned by the factorization and reused by every call: `scatter` is the factorization's column vector;
    // `sparseForward` holds zero between calls, and every sparse solve clears the reach it used; `backWork` is fully
    // overwritten by every solve.
    private var scatter: [Double]
    private var sparseForward: [Double]
    private var backWork: [Double]
    private var rowListHead: [Int]
    private var rowListNext: [Int]
    private var columnCursor: [Int]
    private var reachMarked: [Bool]
    private var reach: [Int]

    var factorNonzeroCount: Int { factorRowIndices.count }

    /// Symbolic analysis. `rowIndices` are `Int32` as in the Accelerate CSC the kernel already builds.
    init(dimension: Int, columnStarts: [Int], rowIndices: [Int32]) throws {
        let n = dimension
        guard n >= 0, columnStarts.count == n + 1, columnStarts.first == 0, columnStarts.last == rowIndices.count else {
            throw AnalysisError.invalidStructure("columnStarts must have n+1 entries from 0 to the entry count")
        }
        for column in 0..<n {
            let start = columnStarts[column]
            let end = columnStarts[column + 1]
            guard start < end, Int(rowIndices[start]) == column else {
                throw AnalysisError.invalidStructure("column \(column) must start with its diagonal")
            }
            var previous = column
            for position in (start + 1)..<end {
                let row = Int(rowIndices[position])
                guard row > previous, row < n else {
                    throw AnalysisError.invalidStructure("column \(column) rows must ascend strictly inside the lower triangle")
                }
                previous = row
            }
        }
        let rows = rowIndices.map { Int($0) }
        let permutation = Self.minimumDegreeOrdering(dimension: n, columnStarts: columnStarts, rowIndices: rows)

        // Elimination tree of the ordered matrix, then postorder it; the postordered tree has the same fill.
        var inverse = Array(repeating: 0, count: n)
        for k in 0..<n { inverse[permutation[k]] = k }
        let ordered = Self.permutedLowerPattern(dimension: n, columnStarts: columnStarts, rowIndices: rows, inversePermutation: inverse)
        let firstParent = Self.eliminationTree(dimension: n, columnStarts: ordered.columnStarts, rowIndices: ordered.rowIndices)
        let post = Self.postorder(parent: firstParent)
        let finalPermutation = post.map { permutation[$0] }
        var finalInverse = Array(repeating: 0, count: n)
        for k in 0..<n { finalInverse[finalPermutation[k]] = k }
        let matrix = Self.permutedLowerPattern(dimension: n, columnStarts: columnStarts, rowIndices: rows, inversePermutation: finalInverse)
        let parent = Self.eliminationTree(dimension: n, columnStarts: matrix.columnStarts, rowIndices: matrix.rowIndices)
        let factor = try Self.factorPattern(dimension: n, columnStarts: matrix.columnStarts, rowIndices: matrix.rowIndices, parent: parent)

        self.dimension = n
        self.permutation = finalPermutation
        self.inversePermutation = finalInverse
        self.parent = parent
        self.factorColumnStarts = factor.columnStarts
        self.factorRowIndices = factor.rowIndices
        self.inputEntryCount = rowIndices.count
        self.matrixColumnStarts = matrix.columnStarts
        self.matrixRowIndices = matrix.rowIndices
        self.matrixSourceSlots = matrix.sourceSlots
        self.factorValues = Array(repeating: 0.0, count: factor.rowIndices.count)
        self.scatter = Array(repeating: 0.0, count: n)
        self.sparseForward = Array(repeating: 0.0, count: n)
        self.backWork = Array(repeating: 0.0, count: n)
        self.rowListHead = Array(repeating: -1, count: n)
        self.rowListNext = Array(repeating: -1, count: n)
        self.columnCursor = Array(repeating: 0, count: n)
        self.reachMarked = Array(repeating: false, count: n)
        self.reach = []
        self.reach.reserveCapacity(n)
    }

    // MARK: Numeric factorization

    /// Left-looking factorization of the values given per input slot. Returns false at the first pivot that is not a
    /// finite positive number; the factor is then unusable until the next successful call.
    mutating func factorize(values: [Double]) -> Bool {
        precondition(values.count == inputEntryCount, "values must follow the analysed input slots")
        isFactorized = false
        let n = dimension
        if n == 0 {
            isFactorized = true
            return true
        }
        var succeeded = true
        values.withUnsafeBufferPointer { input in
        factorColumnStarts.withUnsafeBufferPointer { lStart in
        factorRowIndices.withUnsafeBufferPointer { lRow in
        matrixColumnStarts.withUnsafeBufferPointer { aStart in
        matrixRowIndices.withUnsafeBufferPointer { aRow in
        matrixSourceSlots.withUnsafeBufferPointer { aSlot in
        factorValues.withUnsafeMutableBufferPointer { l in
        scatter.withUnsafeMutableBufferPointer { w in
        rowListHead.withUnsafeMutableBufferPointer { head in
        rowListNext.withUnsafeMutableBufferPointer { next in
        columnCursor.withUnsafeMutableBufferPointer { cursor in
            for k in 0..<n { head[k] = -1 }
            for j in 0..<n {
                let start = lStart[j]
                let end = lStart[j + 1]
                for p in start..<end { w[lRow[p]] = 0.0 }
                for q in aStart[j]..<aStart[j + 1] { w[aRow[q]] = input[aSlot[q]] }
                // Every earlier column k with L(j,k) != 0 is linked in row j's list; its cursor points at that entry.
                var k = head[j]
                while k != -1 {
                    let nextColumn = next[k]
                    let position = cursor[k]
                    let ljk = l[position]
                    let columnEnd = lStart[k + 1]
                    for p in position..<columnEnd { w[lRow[p]] -= l[p] * ljk }
                    let following = position + 1
                    if following < columnEnd {
                        cursor[k] = following
                        let row = lRow[following]
                        next[k] = head[row]
                        head[row] = k
                    }
                    k = nextColumn
                }
                let pivot = w[j]
                guard pivot > 0.0, pivot.isFinite else {
                    succeeded = false
                    return
                }
                let diagonal = pivot.squareRoot()
                l[start] = diagonal
                for p in (start + 1)..<end { l[p] = w[lRow[p]] / diagonal }
                if start + 1 < end {
                    cursor[j] = start + 1
                    let row = lRow[start + 1]
                    next[j] = head[row]
                    head[row] = j
                }
            }
        }}}}}}}}}}}
        isFactorized = succeeded
        return succeeded
    }

    // MARK: Solves

    /// Solves `A x = b` for one dense right-hand side in original indexing.
    mutating func solve(_ rightHandSide: [Double]) -> [Double] {
        precondition(isFactorized, "solve requires a successful factorization")
        precondition(rightHandSide.count == dimension)
        let n = dimension
        var solution = Array(repeating: 0.0, count: n)
        if n == 0 { return solution }
        rightHandSide.withUnsafeBufferPointer { b in
        permutation.withUnsafeBufferPointer { perm in
        factorColumnStarts.withUnsafeBufferPointer { lStart in
        factorRowIndices.withUnsafeBufferPointer { lRow in
        factorValues.withUnsafeBufferPointer { l in
        backWork.withUnsafeMutableBufferPointer { y in
        solution.withUnsafeMutableBufferPointer { x in
            for k in 0..<n { y[k] = b[perm[k]] }
            Self.forwardSweep(y, columns: 0..<n, lStart: lStart, lRow: lRow, l: l)
            Self.backwardSweep(input: y, output: y, lStart: lStart, lRow: lRow, l: l)
            for k in 0..<n { x[perm[k]] = y[k] }
        }}}}}}}
        return solution
    }

    /// Solves `A x = b` for several dense right-hand sides with the same factor.
    mutating func solve(rightHandSides: [[Double]]) -> [[Double]] {
        rightHandSides.map { solve($0) }
    }

    /// Solves `A x = b` for several sparse right-hand sides given as (original index, value) lists; a repeated index
    /// keeps its last value. The forward sweep only visits the elimination-tree reach of each right-hand side's entries,
    /// so the shared workspace is cleared on that reach after every solve.
    mutating func solve(sparseRightHandSides: [(indices: [Int], values: [Double])]) -> [[Double]] {
        precondition(isFactorized, "solve requires a successful factorization")
        let n = dimension
        var solutions: [[Double]] = []
        solutions.reserveCapacity(sparseRightHandSides.count)
        for entry in sparseRightHandSides {
            precondition(entry.indices.count == entry.values.count)
            var solution = Array(repeating: 0.0, count: n)
            if n == 0 || entry.indices.isEmpty {
                solutions.append(solution)
                continue
            }
            reach.removeAll(keepingCapacity: true)
            for index in entry.indices {
                var node = inversePermutation[index]
                while node != -1 && !reachMarked[node] {
                    reachMarked[node] = true
                    reach.append(node)
                    node = parent[node]
                }
            }
            reach.sort()
            let visited = reach
            inversePermutation.withUnsafeBufferPointer { inverse in
            permutation.withUnsafeBufferPointer { perm in
            factorColumnStarts.withUnsafeBufferPointer { lStart in
            factorRowIndices.withUnsafeBufferPointer { lRow in
            factorValues.withUnsafeBufferPointer { l in
            sparseForward.withUnsafeMutableBufferPointer { y in
            backWork.withUnsafeMutableBufferPointer { z in
            solution.withUnsafeMutableBufferPointer { x in
                for (index, value) in zip(entry.indices, entry.values) { y[inverse[index]] = value }
                Self.forwardSweep(y, columns: visited, lStart: lStart, lRow: lRow, l: l)
                Self.backwardSweep(input: y, output: z, lStart: lStart, lRow: lRow, l: l)
                for k in 0..<n { x[perm[k]] = z[k] }
                for node in visited { y[node] = 0.0 }
            }}}}}}}}
            for node in visited { reachMarked[node] = false }
            solutions.append(solution)
        }
        return solutions
    }

    /// Column-oriented `L y = b` in place over the given ascending pivot columns (all others hold zero).
    private static func forwardSweep<Columns: Sequence>(
        _ y: UnsafeMutableBufferPointer<Double>, columns: Columns,
        lStart: UnsafeBufferPointer<Int>, lRow: UnsafeBufferPointer<Int>, l: UnsafeBufferPointer<Double>
    ) where Columns.Element == Int {
        for j in columns {
            let start = lStart[j]
            let value = y[j] / l[start]
            y[j] = value
            for p in (start + 1)..<lStart[j + 1] { y[lRow[p]] -= l[p] * value }
        }
    }

    /// Row-oriented `Lᵀ x = y` from the last pivot down; `output` may alias `input`.
    private static func backwardSweep(
        input: UnsafeMutableBufferPointer<Double>, output: UnsafeMutableBufferPointer<Double>,
        lStart: UnsafeBufferPointer<Int>, lRow: UnsafeBufferPointer<Int>, l: UnsafeBufferPointer<Double>
    ) {
        var j = lStart.count - 2
        while j >= 0 {
            let start = lStart[j]
            var value = input[j]
            for p in (start + 1)..<lStart[j + 1] { value -= l[p] * output[lRow[p]] }
            output[j] = value / l[start]
            j -= 1
        }
    }

    // MARK: Symbolic analysis

    /// Minimum external degree ordering on the explicit elimination graph. Adjacent columns with identical closed
    /// neighbourhoods are merged into one weighted node first; nodes whose degree exceeds max(16, 10 sqrt(n)) are
    /// ordered last in index order. Ties are broken by the smaller node index.
    static func minimumDegreeOrdering(dimension n: Int, columnStarts: [Int], rowIndices: [Int]) -> [Int] {
        if n == 0 { return [] }
        // Symmetric off-diagonal adjacency; lists come out ascending because columns are visited in order.
        var degreeCount = Array(repeating: 0, count: n)
        for column in 0..<n {
            for position in (columnStarts[column] + 1)..<columnStarts[column + 1] {
                degreeCount[column] += 1
                degreeCount[rowIndices[position]] += 1
            }
        }
        var adjacency: [[Int]] = degreeCount.map { count in
            var list: [Int] = []
            list.reserveCapacity(count)
            return list
        }
        for column in 0..<n {
            for position in (columnStarts[column] + 1)..<columnStarts[column + 1] {
                let row = rowIndices[position]
                adjacency[column].append(row)
                adjacency[row].append(column)
            }
        }
        for node in 0..<n { adjacency[node].sort() }

        // Merge runs of consecutive indistinguishable columns: closed neighbourhoods adj(i)+{i} and adj(i+1)+{i+1} equal.
        func indistinguishable(_ a: Int, _ b: Int) -> Bool {
            let first = adjacency[a]
            let second = adjacency[b]
            guard first.count == second.count else { return false }
            var i = 0
            var j = 0
            var sawB = false
            var sawA = false
            while i < first.count || j < second.count {
                if i < first.count && first[i] == b { sawB = true; i += 1; continue }
                if j < second.count && second[j] == a { sawA = true; j += 1; continue }
                guard i < first.count, j < second.count, first[i] == second[j] else { return false }
                i += 1
                j += 1
            }
            return sawA && sawB
        }
        var groupOf = Array(repeating: 0, count: n)
        var groupMembers: [[Int]] = [[0]]
        for node in 1..<n {
            if indistinguishable(node - 1, node) {
                groupOf[node] = groupMembers.count - 1
                groupMembers[groupMembers.count - 1].append(node)
            } else {
                groupOf[node] = groupMembers.count
                groupMembers.append([node])
            }
        }
        let groupCount = groupMembers.count
        let weight = groupMembers.map(\.count)
        var graph: [[Int]] = groupMembers.map { members in
            var neighbours: [Int] = []
            for node in adjacency[members[0]] {
                let group = groupOf[node]
                if group != groupOf[members[0]] && neighbours.last != group { neighbours.append(group) }
            }
            return neighbours
        }
        adjacency = []

        // Dense nodes leave the graph and are eliminated last.
        let denseThreshold = max(16.0, 10.0 * Double(n).squareRoot())
        var dense = Array(repeating: false, count: groupCount)
        for group in 0..<groupCount {
            let degree = graph[group].reduce(0) { $0 + weight[$1] }
            if Double(degree) > denseThreshold { dense[group] = true }
        }
        if dense.contains(true) {
            for group in 0..<groupCount { graph[group] = dense[group] ? [] : graph[group].filter { !dense[$0] } }
        }

        var degree = Array(repeating: 0, count: groupCount)
        var heap = MinimumDegreeHeap()
        for group in 0..<groupCount where !dense[group] {
            degree[group] = graph[group].reduce(0) { $0 + weight[$1] }
            heap.push(degree: degree[group], node: group)
        }
        var eliminated = dense
        var order: [Int] = []
        order.reserveCapacity(n)
        var merged: [Int] = []
        merged.reserveCapacity(groupCount)
        while let (currentDegree, pivot) = heap.pop() {
            if eliminated[pivot] || degree[pivot] != currentDegree { continue }
            eliminated[pivot] = true
            order.append(contentsOf: groupMembers[pivot])
            let clique = graph[pivot]
            graph[pivot] = []
            for neighbour in clique {
                // New adjacency: ascending union of the old one and the pivot's clique, without the node and the pivot.
                merged.removeAll(keepingCapacity: true)
                var newDegree = 0
                graph[neighbour].withUnsafeBufferPointer { old in
                clique.withUnsafeBufferPointer { add in
                weight.withUnsafeBufferPointer { weights in
                    var i = 0
                    var j = 0
                    while i < old.count || j < add.count {
                        let value: Int
                        if j == add.count || (i < old.count && old[i] < add[j]) {
                            value = old[i]
                            i += 1
                        } else if i == old.count || add[j] < old[i] {
                            value = add[j]
                            j += 1
                        } else {
                            value = old[i]
                            i += 1
                            j += 1
                        }
                        if value != neighbour && value != pivot {
                            merged.append(value)
                            newDegree += weights[value]
                        }
                    }
                }}}
                graph[neighbour].removeAll(keepingCapacity: true)
                graph[neighbour].append(contentsOf: merged)
                degree[neighbour] = newDegree
                heap.push(degree: newDegree, node: neighbour)
            }
        }
        for group in 0..<groupCount where dense[group] { order.append(contentsOf: groupMembers[group]) }
        precondition(order.count == n)
        return order
    }

    /// Lower triangle of `P A Pᵀ` in CSC with ascending rows and, per entry, the input slot of its value.
    static func permutedLowerPattern(
        dimension n: Int, columnStarts: [Int], rowIndices: [Int], inversePermutation: [Int]
    ) -> (columnStarts: [Int], rowIndices: [Int], sourceSlots: [Int]) {
        var counts = Array(repeating: 0, count: n + 1)
        for column in 0..<n {
            for position in columnStarts[column]..<columnStarts[column + 1] {
                counts[min(inversePermutation[column], inversePermutation[rowIndices[position]]) + 1] += 1
            }
        }
        for k in 0..<n { counts[k + 1] += counts[k] }
        var fill = counts
        let total = counts[n]
        var rows = Array(repeating: 0, count: total)
        var slots = Array(repeating: 0, count: total)
        for column in 0..<n {
            for position in columnStarts[column]..<columnStarts[column + 1] {
                let a = inversePermutation[column]
                let b = inversePermutation[rowIndices[position]]
                let target = fill[min(a, b)]
                rows[target] = max(a, b)
                slots[target] = position
                fill[min(a, b)] += 1
            }
        }
        // Rows are unique within a column; sort each column by row (insertion sort keeps slot pairing).
        for k in 0..<n {
            let start = counts[k]
            let end = counts[k + 1]
            if end - start < 2 { continue }
            for i in (start + 1)..<end {
                let row = rows[i]
                let slot = slots[i]
                var j = i - 1
                while j >= start && rows[j] > row {
                    rows[j + 1] = rows[j]
                    slots[j + 1] = slots[j]
                    j -= 1
                }
                rows[j + 1] = row
                slots[j + 1] = slot
            }
        }
        return (counts, rows, slots)
    }

    /// Liu's elimination tree with path-compressed virtual ancestors, from the lower-triangle CSC.
    static func eliminationTree(dimension n: Int, columnStarts: [Int], rowIndices: [Int]) -> [Int] {
        // Row k of the lower triangle lists the columns i < k with A(k,i) != 0; build it by transposing.
        var rowStarts = Array(repeating: 0, count: n + 1)
        for column in 0..<n {
            for position in (columnStarts[column] + 1)..<columnStarts[column + 1] { rowStarts[rowIndices[position] + 1] += 1 }
        }
        for k in 0..<n { rowStarts[k + 1] += rowStarts[k] }
        var fill = rowStarts
        var rowColumns = Array(repeating: 0, count: rowStarts[n])
        for column in 0..<n {
            for position in (columnStarts[column] + 1)..<columnStarts[column + 1] {
                let row = rowIndices[position]
                rowColumns[fill[row]] = column
                fill[row] += 1
            }
        }
        var parent = Array(repeating: -1, count: n)
        var ancestor = Array(repeating: -1, count: n)
        for k in 0..<n {
            for position in rowStarts[k]..<rowStarts[k + 1] {
                var node = rowColumns[position]
                while node != -1 && node < k {
                    let nextNode = ancestor[node]
                    ancestor[node] = k
                    if nextNode == -1 { parent[node] = k }
                    node = nextNode
                }
            }
        }
        return parent
    }

    /// Depth-first postorder of the forest; roots and children are visited in ascending index order.
    static func postorder(parent: [Int]) -> [Int] {
        let n = parent.count
        var firstChild = Array(repeating: -1, count: n)
        var nextSibling = Array(repeating: -1, count: n)
        var node = n - 1
        while node >= 0 {
            if parent[node] != -1 {
                nextSibling[node] = firstChild[parent[node]]
                firstChild[parent[node]] = node
            }
            node -= 1
        }
        var order: [Int] = []
        order.reserveCapacity(n)
        var stack: [Int] = []
        for root in 0..<n where parent[root] == -1 {
            stack.append(root)
            while let top = stack.last {
                let child = firstChild[top]
                if child == -1 {
                    order.append(top)
                    stack.removeLast()
                } else {
                    firstChild[top] = nextSibling[child]
                    stack.append(child)
                }
            }
        }
        return order
    }

    /// Pattern of L: row k of L is the union of the elimination-tree paths from each A(k,i), i < k, up to k. A first pass
    /// counts the columns, a second fills them; rows arrive in ascending order. A path that reaches a root before k means
    /// the tree does not belong to the matrix and throws.
    static func factorPattern(dimension n: Int, columnStarts: [Int], rowIndices: [Int], parent: [Int]) throws -> (columnStarts: [Int], rowIndices: [Int]) {
        var rowStarts = Array(repeating: 0, count: n + 1)
        for column in 0..<n {
            for position in (columnStarts[column] + 1)..<columnStarts[column + 1] { rowStarts[rowIndices[position] + 1] += 1 }
        }
        for k in 0..<n { rowStarts[k + 1] += rowStarts[k] }
        var fill = rowStarts
        var rowColumns = Array(repeating: 0, count: rowStarts[n])
        for column in 0..<n {
            for position in (columnStarts[column] + 1)..<columnStarts[column + 1] {
                let row = rowIndices[position]
                rowColumns[fill[row]] = column
                fill[row] += 1
            }
        }
        var mark = Array(repeating: -1, count: n)
        var counts = Array(repeating: 1, count: n)
        for pass in 0..<2 {
            var starts: [Int] = []
            var rows: [Int] = []
            var cursor: [Int] = []
            if pass == 1 {
                starts = Array(repeating: 0, count: n + 1)
                for k in 0..<n { starts[k + 1] = starts[k] + counts[k] }
                rows = Array(repeating: 0, count: starts[n])
                cursor = starts
                for k in 0..<n {
                    rows[cursor[k]] = k
                    cursor[k] += 1
                }
                for k in 0..<n { mark[k] = -1 }
            }
            for k in 0..<n {
                mark[k] = k
                for position in rowStarts[k]..<rowStarts[k + 1] {
                    var node = rowColumns[position]
                    while mark[node] != k {
                        mark[node] = k
                        guard parent[node] != -1 else { throw AnalysisError.inconsistentEliminationTree }
                        if pass == 0 {
                            counts[node] += 1
                        } else {
                            rows[cursor[node]] = k
                            cursor[node] += 1
                        }
                        node = parent[node]
                    }
                }
            }
            if pass == 1 { return (starts, rows) }
        }
        preconditionFailure("unreachable")
    }
}

/// Binary min-heap of (degree, node) ordered by degree, then node index; stale entries are skipped by the caller.
private struct MinimumDegreeHeap {
    private var degrees: [Int] = []
    private var nodes: [Int] = []

    private func less(_ a: Int, _ b: Int) -> Bool {
        degrees[a] < degrees[b] || (degrees[a] == degrees[b] && nodes[a] < nodes[b])
    }

    private mutating func swapAt(_ a: Int, _ b: Int) {
        degrees.swapAt(a, b)
        nodes.swapAt(a, b)
    }

    mutating func push(degree: Int, node: Int) {
        degrees.append(degree)
        nodes.append(node)
        var child = degrees.count - 1
        while child > 0 {
            let up = (child - 1) / 2
            if !less(child, up) { break }
            swapAt(child, up)
            child = up
        }
    }

    mutating func pop() -> (Int, Int)? {
        guard !degrees.isEmpty else { return nil }
        let top = (degrees[0], nodes[0])
        let last = degrees.count - 1
        swapAt(0, last)
        degrees.removeLast()
        nodes.removeLast()
        var index = 0
        while true {
            let left = 2 * index + 1
            let right = left + 1
            var smallest = index
            if left < degrees.count && less(left, smallest) { smallest = left }
            if right < degrees.count && less(right, smallest) { smallest = right }
            if smallest == index { break }
            swapAt(index, smallest)
            index = smallest
        }
        return top
    }
}
