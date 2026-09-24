#!/usr/bin/env python3
"""perf-struct arm treesolve (no numeric change): low-rank right-hand sides solved only on the elimination trees they touch.

K0 of an island is block diagonal by body (material, knot, drag and grab rows stay inside a body; every cross-body,
external, ground, area, self-contact and hand term is a low-rank Schur row), so the elimination tree of the permuted K0
is a forest and, being postordered, every tree is a contiguous pivot range. A column of L only has rows in its own tree,
so the forward and backward sweeps of one tree never read or write another tree's entries, and a right-hand side that is
zero on a tree has an exactly +0 solution there (0/d = +0, 0 - l*(+-0) = +0). Each right-hand side therefore sees, on the
trees it touches, exactly the operations of the full sweep in the same order, and +0 elsewhere: bitwise the same result.
"""
import sys
from common import edit

d = sys.argv[1]
edit(f"{d}/PortableSparseCholesky.swift", [
("tree property", """    let supernodeStart: [Int]
    private let supernodeOf: [Int]
""", """    let supernodeStart: [Int]
    private let supernodeOf: [Int]
    /// Elimination-tree forest over pivots: tree t covers pivots treeStart[t]..<treeStart[t+1] (postorder keeps each tree
    /// contiguous, ending at its root); treeOfPivot maps a pivot to its tree.
    let treeStart: [Int]
    let treeOfPivot: [Int]
"""),
("tree init", """        self.supernodeStart = starts
        self.supernodeOf = supernodeOf
""", """        self.supernodeStart = starts
        self.supernodeOf = supernodeOf
        var trees = [0]
        var treeOf = Array(repeating: 0, count: n)
        for k in 0..<n {
            treeOf[k] = trees.count - 1
            if parent[k] == -1 { trees.append(k + 1) }
        }
        if trees.last != n { trees.append(n) }
        self.treeStart = trees
        self.treeOfPivot = treeOf
"""),
("sparse solve", """    mutating func solve(sparseRightHandSides: [(indices: [Int], values: [Double])]) -> [[Double]] {
        let n = dimension
        return solve(rightHandSides: sparseRightHandSides.map { entry in
            precondition(entry.indices.count == entry.values.count)
            var vector = Array(repeating: 0.0, count: n)
            for (index, value) in zip(entry.indices, entry.values) { vector[index] = value }
            return vector
        })
    }""", """    mutating func solve(sparseRightHandSides: [(indices: [Int], values: [Double])]) -> [[Double]] {
        let n = dimension
        let count = sparseRightHandSides.count
        precondition(count == 0 || isFactorized, "solve requires a successful factorization")
        var flat = Array(repeating: 0.0, count: n * count)
        if count == 0 || n == 0 { return Array(repeating: Array(repeating: 0.0, count: n), count: count) }
        let treeCount = treeStart.count - 1
        var columnsOfTree = Array(repeating: [Int](), count: treeCount)
        var mark = Array(repeating: -1, count: treeCount)
        for c in 0..<count {
            let entry = sparseRightHandSides[c]
            precondition(entry.indices.count == entry.values.count)
            for index in entry.indices {
                let t = treeOfPivot[inversePermutation[index]]
                if mark[t] != c {
                    mark[t] = c
                    columnsOfTree[t].append(c)
                }
            }
        }
        flat.withUnsafeMutableBufferPointer { out in
            for t in 0..<treeCount where !columnsOfTree[t].isEmpty {
                Self.solveTree(
                    t, columns: columnsOfTree[t], rightHandSides: sparseRightHandSides, dimension: n, count: count,
                    treeStart: treeStart, treeOfPivot: treeOfPivot, permutation: permutation, inversePermutation: inversePermutation,
                    lStart: factorColumnStarts, lRow: factorRowIndices, l: factorValues, out: out
                )
            }
        }
        return (0..<count).map { c in Array(flat[(c * n)..<((c + 1) * n)]) }
    }

    /// Blocked forward and backward sweeps of the given right-hand sides over tree t only; out[c * n + i] receives the
    /// solution at original index i of the tree's pivots (other entries are left untouched).
    static func solveTree(
        _ t: Int, columns: [Int], rightHandSides: [(indices: [Int], values: [Double])], dimension n: Int, count: Int,
        treeStart: [Int], treeOfPivot: [Int], permutation: [Int], inversePermutation: [Int],
        lStart: [Int], lRow: [Int], l: [Double], out: UnsafeMutableBufferPointer<Double>
    ) {
        let start = treeStart[t]
        let end = treeStart[t + 1]
        let m = columns.count
        var block = Array(repeating: 0.0, count: (end - start) * m)
        var accumulator = Array(repeating: 0.0, count: m)
        for (local, c) in columns.enumerated() {
            let entry = rightHandSides[c]
            for (index, value) in zip(entry.indices, entry.values) {
                let k = inversePermutation[index]
                if treeOfPivot[k] == t { block[(k - start) * m + local] = value }
            }
        }
        lStart.withUnsafeBufferPointer { lStart in
        lRow.withUnsafeBufferPointer { lRow in
        l.withUnsafeBufferPointer { l in
        block.withUnsafeMutableBufferPointer { blockBuffer in
        accumulator.withUnsafeMutableBufferPointer { sum in
          // y is addressed by global pivot: y[k * m + c] for k in start..<end (the pointer is offset by start * m).
          let y = blockBuffer.baseAddress! - start * m
          if m < 4 {
            // Fewer than four columns: one column at a time, as solve(rightHandSides:) does (same operations either way).
            var column = Array(repeating: 0.0, count: end - start)
            column.withUnsafeMutableBufferPointer { columnBuffer in
                let v = columnBuffer.baseAddress! - start
                for c in 0..<m {
                    for k in start..<end { v[k] = y[k * m + c] }
                    for j in start..<end {
                        let s = lStart[j]
                        let value = v[j] / l[s]
                        v[j] = value
                        for p in (s + 1)..<lStart[j + 1] { v[lRow[p]] -= l[p] * value }
                    }
                    var j = end - 1
                    while j >= start {
                        let s = lStart[j]
                        var value = v[j]
                        for p in (s + 1)..<lStart[j + 1] { value -= l[p] * v[lRow[p]] }
                        v[j] = value / l[s]
                        j -= 1
                    }
                    for k in start..<end { y[k * m + c] = v[k] }
                }
            }
          } else {
            for j in start..<end {
                let s = lStart[j]
                let diagonal = l[s]
                let row = j * m
                for c in 0..<m { y[row + c] /= diagonal }
                for p in (s + 1)..<lStart[j + 1] {
                    let target = lRow[p] * m
                    let value = l[p]
                    for c in 0..<m { y[target + c] -= value * y[row + c] }
                }
            }
            var j = end - 1
            while j >= start {
                let s = lStart[j]
                let row = j * m
                for c in 0..<m { sum[c] = y[row + c] }
                for p in (s + 1)..<lStart[j + 1] {
                    let source = lRow[p] * m
                    let value = l[p]
                    for c in 0..<m { sum[c] -= value * y[source + c] }
                }
                let diagonal = l[s]
                for c in 0..<m { y[row + c] = sum[c] / diagonal }
                j -= 1
            }
          }
            permutation.withUnsafeBufferPointer { perm in
                for (local, c) in columns.enumerated() {
                    for k in start..<end { out[c * n + perm[k]] = y[k * m + local] }
                }
            }
        }}}}}
    }"""),
])
