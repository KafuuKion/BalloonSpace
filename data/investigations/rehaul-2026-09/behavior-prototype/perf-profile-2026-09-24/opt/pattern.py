#!/usr/bin/env python3
"""Optimization prototype P (perf profile 2026-09-24): sparse pattern without Set/Dictionary, cached by island topology.

1. Kernel.makeGlobalSparsePattern builds the lower-triangle key set by bucketing the (column, row) pairs per column and
   sorting each column (identical rows of consecutive rowDOFs lists, e.g. the 6 rows of one triangle, are expanded once),
   and finds every slot by binary search in its column. columnStarts, rowIndices, diagonalSlots, dragCouplingSlots and
   rowPairSlots are the same arrays as with the Set/Dictionary construction, so the symbolic analysis and every value
   scatter are unchanged.
2. World.solveIsland takes the pattern from WorldPatternCache, keyed by the exact rowDOFs lists, the DOF count and the
   drag-coupling flag (the backend is fixed per process). A hit returns a copy of the cached pattern with its symbolic
   analysis; the portable numeric factorization overwrites every factor entry it uses (PortableSparseCholesky.factorize
   zeroes each column first), and Accelerate creates a new numeric factor from the shared symbolic one each time. The
   cache owns the Accelerate symbolic factorizations (released on eviction), so solveIsland no longer releases them.
Outputs must be bit-identical to the unchanged sources.
Usage: pattern.py <dir>
"""
import sys

directory = sys.argv[1]


def replace_once(text, old, new, label):
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected 1 match, found {count}")
    return text.replace(old, new)


path = f"{directory}/Kernel.swift"
k = open(path).read()
k = replace_once(k, """        var keys: Set<SparseSymmetricKey> = []
        keys.reserveCapacity(dofCount * 8)
        for dof in 0..<dofCount { keys.insert(SparseSymmetricKey(dof, dof)) }
        if includeDragCoupling {
            for base in stride(from: 0, to: dofCount, by: 2) {
                keys.insert(SparseSymmetricKey(base, base + 1))
            }
        }
        for dofs in rowDOFs {
            for first in dofs.indices {
                for second in 0...first { keys.insert(SparseSymmetricKey(dofs[first], dofs[second])) }
            }
        }
        let orderedKeys = keys.sorted {
            $0.column == $1.column ? $0.row < $1.row : $0.column < $1.column
        }
        let slotByKey = Dictionary(uniqueKeysWithValues: orderedKeys.enumerated().map { ($0.element, $0.offset) })
        var columnStarts = Array(repeating: 0, count: dofCount + 1)
        var rowIndices: [Int32] = []
        rowIndices.reserveCapacity(orderedKeys.count)
        var entryIndex = 0
        for column in 0..<dofCount {
            columnStarts[column] = entryIndex
            while entryIndex < orderedKeys.count && orderedKeys[entryIndex].column == column {
                rowIndices.append(Int32(orderedKeys[entryIndex].row))
                entryIndex += 1
            }
        }
        columnStarts[dofCount] = entryIndex
        let diagonalSlots = (0..<dofCount).map { slotByKey[SparseSymmetricKey($0, $0)]! }
        let dragCouplingSlots = includeDragCoupling
            ? stride(from: 0, to: dofCount, by: 2).map { slotByKey[SparseSymmetricKey($0, $0 + 1)]! }
            : []
        let rowPairSlots = rowDOFs.map { dofs in
            var slots: [Int] = []
            slots.reserveCapacity(dofs.count * (dofs.count + 1) / 2)
            for first in dofs.indices {
                for second in 0...first { slots.append(slotByKey[SparseSymmetricKey(dofs[first], dofs[second])]!) }
            }
            return slots
        }
""", """        // Keys (column = min, row = max) bucketed per column, then sorted and deduplicated per column: the same ordered
        // key list as sorting the Set by (column, row). Consecutive identical rowDOFs lists add their keys once.
        var pairColumns: [Int] = []
        var pairRows: [Int] = []
        func addKey(_ first: Int, _ second: Int) {
            pairColumns.append(min(first, second))
            pairRows.append(max(first, second))
        }
        for dof in 0..<dofCount { addKey(dof, dof) }
        if includeDragCoupling {
            for base in stride(from: 0, to: dofCount, by: 2) { addKey(base, base + 1) }
        }
        var previousRow: [Int]? = nil
        for dofs in rowDOFs {
            if let previousRow, previousRow == dofs { continue }
            previousRow = dofs
            for first in dofs.indices {
                for second in 0...first { addKey(dofs[first], dofs[second]) }
            }
        }
        var bucketStarts = Array(repeating: 0, count: dofCount + 1)
        for column in pairColumns { bucketStarts[column + 1] += 1 }
        for column in 0..<dofCount { bucketStarts[column + 1] += bucketStarts[column] }
        var bucketFill = bucketStarts
        var bucketRows = Array(repeating: 0, count: pairRows.count)
        for index in pairColumns.indices {
            bucketRows[bucketFill[pairColumns[index]]] = pairRows[index]
            bucketFill[pairColumns[index]] += 1
        }
        var columnStarts = Array(repeating: 0, count: dofCount + 1)
        var rowIndices: [Int32] = []
        rowIndices.reserveCapacity(pairRows.count)
        for column in 0..<dofCount {
            columnStarts[column] = rowIndices.count
            let rows = bucketRows[bucketStarts[column]..<bucketStarts[column + 1]].sorted()
            var last = -1
            for row in rows where row != last {
                rowIndices.append(Int32(row))
                last = row
            }
        }
        columnStarts[dofCount] = rowIndices.count
        func slot(_ first: Int, _ second: Int) -> Int {
            let column = min(first, second)
            let row = Int32(max(first, second))
            var low = columnStarts[column]
            var high = columnStarts[column + 1]
            while low < high {
                let middle = (low + high) / 2
                if rowIndices[middle] < row { low = middle + 1 } else { high = middle }
            }
            precondition(low < columnStarts[column + 1] && rowIndices[low] == row, "pattern key missing")
            return low
        }
        let diagonalSlots = (0..<dofCount).map { slot($0, $0) }
        let dragCouplingSlots = includeDragCoupling
            ? stride(from: 0, to: dofCount, by: 2).map { slot($0, $0 + 1) }
            : []
        var rowPairSlots: [[Int]] = []
        rowPairSlots.reserveCapacity(rowDOFs.count)
        for (index, dofs) in rowDOFs.enumerated() {
            if index > 0 && rowDOFs[index - 1] == dofs {
                rowPairSlots.append(rowPairSlots[index - 1])
                continue
            }
            var slots: [Int] = []
            slots.reserveCapacity(dofs.count * (dofs.count + 1) / 2)
            for first in dofs.indices {
                for second in 0...first { slots.append(slot(dofs[first], dofs[second])) }
            }
            rowPairSlots.append(slots)
        }
""", "pattern build")
open(path, "w").write(k)

path = f"{directory}/World.swift"
w = open(path).read()
w = replace_once(w, """        guard var pattern = Kernel.makeGlobalSparsePattern(
            rowDOFs: layout.rowDOFs, dofCount: layout.dofCount, includeDragCoupling: layout.includeDragCoupling
        ) else { return finish(.factorizationFailed, outerDiagnostics) }
        defer {
            if let symbolicFactorization = pattern.symbolicFactorization { SparseCleanup(symbolicFactorization) }
        }
""", """        guard var pattern = WorldPatternCache.shared.pattern(
            rowDOFs: layout.rowDOFs, dofCount: layout.dofCount, includeDragCoupling: layout.includeDragCoupling
        ) else { return finish(.factorizationFailed, outerDiagnostics) }
""", "solveIsland pattern")
w = replace_once(w, """struct WorldContactCounts {""", """/// Perf-profile prototype: K0 patterns with their symbolic analysis, keyed by the exact row DOF lists of an island, its
/// DOF count and drag coupling (most recently used first). The same island topology (bodies, free particles, grab rows)
/// gives the same lists, so steady contact reuses one analysis. The cache owns Accelerate symbolic factorizations.
final class WorldPatternCache {
    nonisolated(unsafe) static let shared = WorldPatternCache()
    static let capacity = 16
    private var entries: [(rowDOFs: [[Int]], dofCount: Int, drag: Bool, pattern: GlobalSparsePattern)] = []

    func pattern(rowDOFs: [[Int]], dofCount: Int, includeDragCoupling: Bool) -> GlobalSparsePattern? {
        if let index = entries.firstIndex(where: { $0.dofCount == dofCount && $0.drag == includeDragCoupling && $0.rowDOFs == rowDOFs }) {
            let entry = entries.remove(at: index)
            entries.insert(entry, at: 0)
            return entry.pattern
        }
        guard let pattern = Kernel.makeGlobalSparsePattern(rowDOFs: rowDOFs, dofCount: dofCount, includeDragCoupling: includeDragCoupling) else {
            return nil
        }
        entries.insert((rowDOFs, dofCount, includeDragCoupling, pattern), at: 0)
        if entries.count > Self.capacity, let symbolic = entries.removeLast().pattern.symbolicFactorization {
            SparseCleanup(symbolic)
        }
        return pattern
    }
}

struct WorldContactCounts {""", "cache class")
open(path, "w").write(w)
print("pattern applied", directory)
