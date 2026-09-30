import Foundation

/// Deterministic sparse Cholesky factorization `P A Pᵀ = L Lᵀ` of a symmetric positive definite matrix (decision 273).
///
/// Only Foundation is used: no Accelerate, no threads, no hashed containers and no fused multiply-add, so the same input
/// gives the same bits in every run and on every platform with IEEE doubles. The input is the lower triangle in compressed
/// sparse columns (`columnStarts`, `rowIndices`), every column starting at its diagonal with strictly ascending rows; the
/// numeric values are supplied per input slot, in the same order as `rowIndices`.
///
/// Symbolic analysis (once per pattern): approximate minimum degree ordering on the quotient graph with supervariables,
/// dense rows ordered last, elimination tree by Liu's ancestor algorithm, postorder, and the pattern of L from the row
/// subtrees, grouped into fundamental supernodes. Numeric factorization is left-looking over those supernodes: each
/// descendant supernode's update is formed as one dense block and scattered once, then the target's columns are factored
/// among themselves. A pivot that is not a finite positive number (zero, negative, NaN or +inf) fails the factorization
/// without any perturbation; unlike Accelerate, which accepts a +inf pivot on some inputs, +inf is always rejected.
/// One right-hand side is solved column by column; four or more are swept together as one interleaved block with
/// bitwise the same results as single solves.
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

    /// Fundamental supernodes over pivot columns: supernode s holds columns supernodeStart[s]..<supernodeStart[s+1], each
    /// the parent of the previous with one row fewer, so they share the rows below the supernode.
    let supernodeStart: [Int]
    private let supernodeOf: [Int]

    // Workspace owned by the factorization and reused by every call: `rowPosition` maps a row to its place in the
    // current supernode's first column, `update` is the dense block of one descendant's update, and `backWork` is fully
    // overwritten by every solve.
    private var rowPosition: [Int]
    private var update: [Double]
    private var backWork: [Double]
    private var supernodeListHead: [Int]
    private var supernodeListNext: [Int]
    private var supernodeCursor: [Int]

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
        let permutation = Self.approximateMinimumDegreeOrdering(dimension: n, columnStarts: columnStarts, rowIndices: rows)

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
        // Column j+1 continues the supernode of column j when it is j's parent, j's only child, and has one row fewer.
        var childCount = Array(repeating: 0, count: n)
        for j in 0..<n where parent[j] != -1 { childCount[parent[j]] += 1 }
        var starts: [Int] = []
        var supernodeOf = Array(repeating: 0, count: n)
        var largestUpdate = 0
        for j in 0..<n {
            let length = factor.columnStarts[j + 1] - factor.columnStarts[j]
            if j == 0 || !(parent[j - 1] == j && childCount[j] == 1 && factor.columnStarts[j] - factor.columnStarts[j - 1] == length + 1) {
                starts.append(j)
            }
            supernodeOf[j] = starts.count - 1
        }
        starts.append(n)
        for s in 0..<(starts.count - 1) {
            let width = starts[s + 1] - starts[s]
            let length = factor.columnStarts[starts[s] + 1] - factor.columnStarts[starts[s]]
            largestUpdate = max(largestUpdate, (length - width) * (length - width))
        }
        self.supernodeStart = starts
        self.supernodeOf = supernodeOf
        self.rowPosition = Array(repeating: 0, count: n)
        self.update = Array(repeating: 0.0, count: largestUpdate)
        self.backWork = Array(repeating: 0.0, count: n)
        self.supernodeListHead = Array(repeating: -1, count: starts.count - 1)
        self.supernodeListNext = Array(repeating: -1, count: starts.count - 1)
        self.supernodeCursor = Array(repeating: 0, count: starts.count - 1)
    }

    // MARK: Numeric factorization

    /// Supernodal left-looking factorization of the values given per input slot. For each supernode J in order: its
    /// columns receive the input values; every earlier supernode K with rows in J's column range subtracts its update
    /// L(r, K) L(c, K)ᵀ, formed as a dense block over K's rows r at and below J and K's rows c inside J, then scattered
    /// into J; finally J's columns are factored among themselves column by column. Returns false at the first pivot that
    /// is not a finite positive number; the factor is then unusable until the next successful call.
    mutating func factorize(values: [Double]) -> Bool {
        precondition(values.count == inputEntryCount, "values must follow the analysed input slots")
        isFactorized = false
        let n = dimension
        if n == 0 {
            isFactorized = true
            return true
        }
        var succeeded = true
        let supernodeCount = supernodeStart.count - 1
        values.withUnsafeBufferPointer { input in
        factorColumnStarts.withUnsafeBufferPointer { lStart in
        factorRowIndices.withUnsafeBufferPointer { lRow in
        matrixColumnStarts.withUnsafeBufferPointer { aStart in
        matrixRowIndices.withUnsafeBufferPointer { aRow in
        matrixSourceSlots.withUnsafeBufferPointer { aSlot in
        supernodeStart.withUnsafeBufferPointer { superStart in
        supernodeOf.withUnsafeBufferPointer { superOf in
        factorValues.withUnsafeMutableBufferPointer { l in
        rowPosition.withUnsafeMutableBufferPointer { position in
        update.withUnsafeMutableBufferPointer { block in
        supernodeListHead.withUnsafeMutableBufferPointer { head in
        supernodeListNext.withUnsafeMutableBufferPointer { next in
        supernodeCursor.withUnsafeMutableBufferPointer { cursor in
            for s in 0..<supernodeCount { head[s] = -1 }
            for target in 0..<supernodeCount {
                let first = superStart[target]
                let end = superStart[target + 1]
                let firstColumn = lStart[first]
                let length = lStart[first + 1] - firstColumn
                // Entry (row r, column first + t) of the target lives at lStart[first + t] + position[r] - t.
                for q in 0..<length { position[lRow[firstColumn + q]] = q }
                for j in first..<end {
                    for p in lStart[j]..<lStart[j + 1] { l[p] = 0.0 }
                    let offset = lStart[j] - (j - first)
                    for q in aStart[j]..<aStart[j + 1] { l[offset + position[aRow[q]]] = input[aSlot[q]] }
                }
                // Updates from every descendant supernode linked to this one; its cursor is its first row inside it.
                var source = head[target]
                while source != -1 {
                    let following = next[source]
                    let sourceFirst = superStart[source]
                    let sourceWidth = superStart[source + 1] - sourceFirst
                    let sourceColumn = lStart[sourceFirst]
                    let sourceLength = lStart[sourceFirst + 1] - sourceColumn
                    let top = cursor[source]
                    var inside = top
                    while inside < sourceLength && lRow[sourceColumn + inside] < end { inside += 1 }
                    let rows = sourceLength - top
                    let columns = inside - top
                    // Column-major block[c * rows + r] = sum over the source's columns of L(row top+r) L(row top+c), r >= c.
                    for c in 0..<columns {
                        let base = lStart[sourceFirst] + top
                        let lc = l[base + c]
                        for r in c..<rows { block[c * rows + r] = l[base + r] * lc }
                    }
                    for t in 1..<max(sourceWidth, 1) {
                        let base = lStart[sourceFirst + t] - t + top
                        for c in 0..<columns {
                            let lc = l[base + c]
                            for r in c..<rows { block[c * rows + r] += l[base + r] * lc }
                        }
                    }
                    for c in 0..<columns {
                        let j = lRow[sourceColumn + top + c]
                        let offset = lStart[j] - (j - first)
                        for r in c..<rows { l[offset + position[lRow[sourceColumn + top + r]]] -= block[c * rows + r] }
                    }
                    if inside < sourceLength {
                        cursor[source] = inside
                        let owner = superOf[lRow[sourceColumn + inside]]
                        next[source] = head[owner]
                        head[owner] = source
                    }
                    source = following
                }
                // Dense left-looking factorization inside the supernode.
                for t in 0..<(end - first) {
                    let j = first + t
                    let column = lStart[j]
                    let columnLength = lStart[j + 1] - column
                    for u in 0..<t {
                        let base = lStart[first + u] + (t - u)
                        let ljk = l[base]
                        for q in 0..<columnLength { l[column + q] -= l[base + q] * ljk }
                    }
                    let pivot = l[column]
                    guard pivot > 0.0, pivot.isFinite else {
                        succeeded = false
                        return
                    }
                    let diagonal = pivot.squareRoot()
                    l[column] = diagonal
                    for q in 1..<max(columnLength, 1) { l[column + q] /= diagonal }
                }
                let width = end - first
                if width < length {
                    cursor[target] = width
                    let owner = superOf[lRow[firstColumn + width]]
                    next[target] = head[owner]
                    head[owner] = target
                }
            }
        }}}}}}}}}}}}}}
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

    /// Solves `A x = b` for several dense right-hand sides with the same factor. From four right-hand sides on they are
    /// swept together, interleaved in one block, so every entry of L is read once per sweep; each right-hand side still
    /// sees exactly the operations of `solve(_:)` in the same order, so the results are bitwise equal to single solves.
    mutating func solve(rightHandSides: [[Double]]) -> [[Double]] {
        let count = rightHandSides.count
        if count < 4 { return rightHandSides.map { solve($0) } }
        precondition(isFactorized, "solve requires a successful factorization")
        let n = dimension
        precondition(rightHandSides.allSatisfy { $0.count == n })
        // block[k * count + c] is pivot row k of right-hand side c.
        var block = Array(repeating: 0.0, count: n * count)
        var accumulator = Array(repeating: 0.0, count: count)
        var solutions = Array(repeating: Array(repeating: 0.0, count: n), count: count)
        permutation.withUnsafeBufferPointer { perm in
        factorColumnStarts.withUnsafeBufferPointer { lStart in
        factorRowIndices.withUnsafeBufferPointer { lRow in
        factorValues.withUnsafeBufferPointer { l in
        block.withUnsafeMutableBufferPointer { y in
        accumulator.withUnsafeMutableBufferPointer { sum in
            for c in 0..<count {
                rightHandSides[c].withUnsafeBufferPointer { b in
                    for k in 0..<n { y[k * count + c] = b[perm[k]] }
                }
            }
            for j in 0..<n {
                let start = lStart[j]
                let diagonal = l[start]
                let row = j * count
                for c in 0..<count { y[row + c] /= diagonal }
                for p in (start + 1)..<lStart[j + 1] {
                    let target = lRow[p] * count
                    let value = l[p]
                    for c in 0..<count { y[target + c] -= value * y[row + c] }
                }
            }
            var j = n - 1
            while j >= 0 {
                let start = lStart[j]
                let row = j * count
                for c in 0..<count { sum[c] = y[row + c] }
                for p in (start + 1)..<lStart[j + 1] {
                    let source = lRow[p] * count
                    let value = l[p]
                    for c in 0..<count { sum[c] -= value * y[source + c] }
                }
                let diagonal = l[start]
                for c in 0..<count { y[row + c] = sum[c] / diagonal }
                j -= 1
            }
            for c in 0..<count {
                solutions[c].withUnsafeMutableBufferPointer { x in
                    for k in 0..<n { x[perm[k]] = y[k * count + c] }
                }
            }
        }}}}}}
        return solutions
    }

    /// Solves `A x = b` for right-hand sides given as (original index, value) lists; repeated indices accumulate
    /// their Jacobian contributions, as the kernel's dense construction does. They are expanded and solved as dense right-hand sides: in the
    /// kernel's systems the elimination-tree reach of a row covers nearly every pivot, so a reach-restricted forward
    /// sweep saves nothing.
    mutating func solve(sparseRightHandSides: [(indices: [Int], values: [Double])]) -> [[Double]] {
        let n = dimension
        return solve(rightHandSides: sparseRightHandSides.map { entry in
            precondition(entry.indices.count == entry.values.count)
            var vector = Array(repeating: 0.0, count: n)
            for (index, value) in zip(entry.indices, entry.values) { vector[index] += value }
            return vector
        })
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

    /// Approximate minimum degree ordering on the quotient graph, after Amestoy, Davis and Duff (1996). An eliminated
    /// supervariable p becomes an element whose variable list Lp is the union of its variables and of the variables of
    /// its elements, which are absorbed into it; every variable of Lp drops the absorbed elements and the variables of Lp
    /// and gains p; variables of Lp whose element and variable lists are then equal are merged into one weighted
    /// supervariable (the two DOFs of a particle, and larger groups later); and each variable i of Lp gets the
    /// approximate external degree min(n_left - |i|, d_i + |Lp \ i|, |A_i| + |Lp \ i| + sum over its other elements e of
    /// |Le \ Lp|). An element whose |Le \ Lp| is zero is absorbed too (aggressive absorption). The next pivot is the head
    /// of the lowest nonempty degree bucket (last inserted first). Nodes of degree above max(16, 10 sqrt(n)) are left out
    /// and ordered last in index order. Every step is a fixed function of the pattern, so the order is deterministic.
    static func approximateMinimumDegreeOrdering(dimension n: Int, columnStarts: [Int], rowIndices: [Int]) -> [Int] {
        if n == 0 { return [] }
        // Node lists live in one integer workspace: a variable's list is its elements (the first `elementCount`) followed
        // by its variables; an element's list is its variables. New elements are appended at the end.
        var listStart = Array(repeating: 0, count: n + 1)
        for column in 0..<n {
            for position in (columnStarts[column] + 1)..<columnStarts[column + 1] {
                listStart[column + 1] += 1
                listStart[rowIndices[position] + 1] += 1
            }
        }
        for i in 0..<n { listStart[i + 1] += listStart[i] }
        var workspace = Array(repeating: 0, count: listStart[n])
        var listLength = Array(repeating: 0, count: n)
        for column in 0..<n {
            for position in (columnStarts[column] + 1)..<columnStarts[column + 1] {
                let row = rowIndices[position]
                workspace[listStart[column] + listLength[column]] = row
                listLength[column] += 1
                workspace[listStart[row] + listLength[row]] = column
                listLength[row] += 1
            }
        }
        listStart.removeLast()
        var elementCount = Array(repeating: 0, count: n)

        enum State { case variable, element, absorbed, merged, dense }
        var state = Array(repeating: State.variable, count: n)
        var weight = Array(repeating: 1, count: n)
        var degree = Array(repeating: 0, count: n)          // external degree of a variable, |Le| of an element
        var memberNext = Array(repeating: -1, count: n)
        var memberTail = Array(0..<n)

        let denseThreshold = max(16.0, 10.0 * Double(n).squareRoot())
        var hasDense = false
        for i in 0..<n where Double(listLength[i]) > denseThreshold {
            state[i] = .dense
            hasDense = true
        }
        if hasDense {
            for i in 0..<n {
                if state[i] == .dense { listLength[i] = 0; continue }
                var q = listStart[i]
                for r in listStart[i]..<(listStart[i] + listLength[i]) where state[workspace[r]] != .dense {
                    workspace[q] = workspace[r]
                    q += 1
                }
                listLength[i] = q - listStart[i]
            }
        }

        // Degree buckets: doubly linked lists, a node is inserted at the head of its bucket.
        var bucketHead = Array(repeating: -1, count: n + 1)
        var bucketNext = Array(repeating: -1, count: n)
        var bucketPrevious = Array(repeating: -1, count: n)
        func insert(_ i: Int, _ d: Int) {
            bucketPrevious[i] = -1
            bucketNext[i] = bucketHead[d]
            if bucketHead[d] != -1 { bucketPrevious[bucketHead[d]] = i }
            bucketHead[d] = i
        }
        func remove(_ i: Int) {
            let d = degree[i]
            if bucketPrevious[i] != -1 { bucketNext[bucketPrevious[i]] = bucketNext[i] } else { bucketHead[d] = bucketNext[i] }
            if bucketNext[i] != -1 { bucketPrevious[bucketNext[i]] = bucketPrevious[i] }
        }
        var remaining = 0
        var minimumDegree = n
        for i in (0..<n).reversed() where state[i] == .variable {
            degree[i] = listLength[i]
            remaining += 1
            insert(i, degree[i])
            minimumDegree = min(minimumDegree, degree[i])
        }

        var order: [Int] = []
        order.reserveCapacity(n)
        var inPivot = Array(repeating: -1, count: n)
        var outsideStamp = Array(repeating: -1, count: n)
        var outside = Array(repeating: 0, count: n)
        var mark = Array(repeating: 0, count: n)
        var stamp = 0
        var keptVariables: [Int] = []
        var candidates: [(hash: Int, node: Int)] = []

        while remaining > 0 {
            while bucketHead[minimumDegree] == -1 { minimumDegree += 1 }
            let pivot = bucketHead[minimumDegree]
            remove(pivot)
            // Lp: the variables of every element of the pivot, then its own variables; those elements are absorbed.
            let pivotStart = workspace.count
            var pivotWeight = 0
            inPivot[pivot] = pivot
            let base = listStart[pivot]
            for r in base..<(base + elementCount[pivot]) {
                let e = workspace[r]
                if state[e] != .element { continue }
                for s in listStart[e]..<(listStart[e] + listLength[e]) {
                    let v = workspace[s]
                    if state[v] == .variable && inPivot[v] != pivot {
                        inPivot[v] = pivot
                        workspace.append(v)
                        pivotWeight += weight[v]
                    }
                }
                state[e] = .absorbed
            }
            for r in (base + elementCount[pivot])..<(base + listLength[pivot]) {
                let v = workspace[r]
                if state[v] == .variable && inPivot[v] != pivot {
                    inPivot[v] = pivot
                    workspace.append(v)
                    pivotWeight += weight[v]
                }
            }
            let pivotEnd = workspace.count
            var member = pivot
            while member != -1 { order.append(member); member = memberNext[member] }
            remaining -= weight[pivot]
            state[pivot] = .element
            listStart[pivot] = pivotStart
            listLength[pivot] = pivotEnd - pivotStart
            elementCount[pivot] = 0

            // Rewrite each list of Lp as (live elements, the pivot, variables outside Lp); it never grows, because every
            // variable of Lp lost the pivot from its variables or an absorbed element from its elements.
            for r in pivotStart..<pivotEnd {
                let i = workspace[r]
                remove(i)
                let start = listStart[i]
                var q = start
                for s in start..<(start + elementCount[i]) where state[workspace[s]] == .element {
                    workspace[q] = workspace[s]
                    q += 1
                }
                keptVariables.removeAll(keepingCapacity: true)
                for s in (start + elementCount[i])..<(start + listLength[i]) {
                    let v = workspace[s]
                    if state[v] == .variable && inPivot[v] != pivot { keptVariables.append(v) }
                }
                workspace[q] = pivot
                q += 1
                elementCount[i] = q - start
                for v in keptVariables {
                    workspace[q] = v
                    q += 1
                }
                precondition(q - start <= listLength[i], "variable list grew")
                listLength[i] = q - start
            }
            // Supervariables: equal lists after the rewrite; candidates with equal hashes are compared as sets.
            candidates.removeAll(keepingCapacity: true)
            for r in pivotStart..<pivotEnd {
                let i = workspace[r]
                var h = listLength[i] &* 1_000_003 &+ elementCount[i]
                for s in listStart[i]..<(listStart[i] + listLength[i]) { h &+= workspace[s] }
                candidates.append((hash: h, node: i))
            }
            candidates.sort { $0.hash < $1.hash || ($0.hash == $1.hash && $0.node < $1.node) }
            var first = 0
            while first < candidates.count {
                var last = first + 1
                while last < candidates.count && candidates[last].hash == candidates[first].hash { last += 1 }
                if last - first > 1 {
                    for a in first..<last {
                        let i = candidates[a].node
                        if state[i] != .variable { continue }
                        stamp += 1
                        for s in listStart[i]..<(listStart[i] + listLength[i]) { mark[workspace[s]] = stamp }
                        for b in (a + 1)..<last {
                            let j = candidates[b].node
                            guard state[j] == .variable, listLength[j] == listLength[i], elementCount[j] == elementCount[i] else { continue }
                            var same = true
                            for s in listStart[j]..<(listStart[j] + listLength[j]) where mark[workspace[s]] != stamp {
                                same = false
                                break
                            }
                            if !same { continue }
                            weight[i] += weight[j]
                            weight[j] = 0
                            state[j] = .merged
                            memberNext[memberTail[i]] = j
                            memberTail[i] = memberTail[j]
                        }
                    }
                }
                first = last
            }
            // |Le \ Lp| of every other element next to Lp.
            var liveWeight = 0
            for r in pivotStart..<pivotEnd {
                let i = workspace[r]
                if state[i] != .variable { continue }
                liveWeight += weight[i]
                for s in listStart[i]..<(listStart[i] + elementCount[i]) {
                    let e = workspace[s]
                    if e == pivot { continue }
                    if outsideStamp[e] != pivot {
                        outsideStamp[e] = pivot
                        outside[e] = degree[e]
                    }
                    outside[e] -= weight[i]
                }
            }
            degree[pivot] = liveWeight
            // Approximate external degree; an element inside Lp is absorbed into the pivot.
            var q = pivotStart
            for r in pivotStart..<pivotEnd {
                let i = workspace[r]
                if state[i] != .variable { continue }
                workspace[q] = i
                q += 1
                let start = listStart[i]
                var write = start
                var elementSum = 0
                for s in start..<(start + elementCount[i]) {
                    let e = workspace[s]
                    if e != pivot {
                        if outside[e] == 0 { state[e] = .absorbed }
                        if state[e] != .element { continue }
                        elementSum += outside[e]
                    }
                    workspace[write] = e
                    write += 1
                }
                let newElementCount = write - start
                var external = 0
                for s in (start + elementCount[i])..<(start + listLength[i]) {
                    let v = workspace[s]
                    if state[v] != .variable { continue }
                    external += weight[v]
                    workspace[write] = v
                    write += 1
                }
                elementCount[i] = newElementCount
                listLength[i] = write - start
                let others = liveWeight - weight[i]
                let d = min(remaining - weight[i], degree[i] + others, external + others + elementSum)
                degree[i] = d
                insert(i, d)
                minimumDegree = min(minimumDegree, d)
            }
            listLength[pivot] = q - pivotStart
        }
        for i in 0..<n where state[i] == .dense { order.append(i) }
        precondition(order.count == n, "ordering lost variables")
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
