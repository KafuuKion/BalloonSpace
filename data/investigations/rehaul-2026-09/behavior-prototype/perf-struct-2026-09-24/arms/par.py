#!/usr/bin/env python3
"""perf-struct arm par (no numeric change; apply after treesolve): thread-level parallelism with a fixed merge order.

STRUCT_THREADS (default 1) workers run, through DispatchQueue.concurrentPerform, tasks that each compute a pure function
into their own slot; every reduction and every write of shared state then happens serially in the original order:
- World.solveSegment: the islands of one pass are solved concurrently; layouts and pattern-cache lookups are made first,
  serially, in group order; results are committed and checked for failure in group order, so the committed state, the
  outer diagnostics and the path are those of the serial loop (a failing island still returns before later islands are
  recorded). The lookups are hoisted only when the pass has at most `patternCache.capacity` pending islands (or the
  capacity is 0): a later lookup of the same pass could otherwise evict, and for Accelerate release, the symbolic
  factorization of an island not yet solved; such a pass runs the original serial loop instead. For the eviction gate,
  STRUCT_PATTERN_CACHE_CAPACITY overrides WorldConfiguration.patternCacheCapacity (unset: unchanged).
- Total concurrency is not capped at STRUCT_THREADS: every level (islands, bodies, cross pairs, trees) calls
  concurrentPerform with up to STRUCT_THREADS workers, and an island task calls the body and tree levels again, so with
  several islands more than STRUCT_THREADS threads can run at once (bounded by the GCD pool width).
- World.assemble: every body's Kernel.makeGlobalEnergySystem and every overlapping cross-body contact contribution are
  computed concurrently; the merge loop, addContact, external, ground and hand terms then run serially in the original
  order on the same values.
- solveIsland: the per-body triangle feasibility scales are computed concurrently and folded by min in body order.
- PortableSparseCholesky: the elimination-tree forest (one tree per body of the island, K0 being block diagonal by body)
  is factored, and every solve swept, tree by tree concurrently. A supernode only receives updates from descendants in
  its own tree and a column of L only has rows in its tree, so each tree sees exactly the serial operations in the serial
  order; the update workspace is per task, the other work arrays are indexed by supernode or pivot and thus disjoint.
The pattern cache stays single-threaded (lookups are hoisted), and the profiler must not be used with more than one
thread (this arm is for the no-op profiler).
"""
import sys
from common import edit

d = sys.argv[1]

helper = '''

// MARK: perf-struct parallel helper (arm par)

struct StructUnsafeBox<T>: @unchecked Sendable { let value: T }

enum StructParallel {
    static let threads: Int = max(1, Int(ProcessInfo.processInfo.environment["STRUCT_THREADS"] ?? "1") ?? 1)

    /// Runs body(i) for every i in 0..<count; with more than one thread the calls run concurrently (static striding over
    /// min(threads, count) workers) and must write disjoint memory only.
    static func forEach(_ count: Int, _ body: (Int) -> Void) {
        if threads <= 1 || count <= 1 {
            for i in 0..<count { body(i) }
            return
        }
        withoutActuallyEscaping(body) { escapable in
            let box = StructUnsafeBox(value: escapable)
            let workers = min(threads, count)
            DispatchQueue.concurrentPerform(iterations: workers) { worker in
                var i = worker
                while i < count {
                    box.value(i)
                    i += workers
                }
            }
        }
    }

    static func map<T>(_ count: Int, _ body: (Int) -> T) -> [T] {
        if threads <= 1 || count <= 1 { return (0..<count).map(body) }
        var results = [T?](repeating: nil, count: count)
        results.withUnsafeMutableBufferPointer { buffer in
            let slots = StructUnsafeBox(value: buffer.baseAddress!)
            forEach(count) { i in slots.value[i] = body(i) }
        }
        return results.map { $0! }
    }
}
'''

# ------------------------------------------------------------------ World.swift
w_path = f"{d}/World.swift"
edit(w_path, [
("island lookup param", """        substepStart: [[Vec2]], inertialTarget: [[Vec2]], h: Double, external: [ExternalFrame]? = nil
    ) -> IslandResult {
        let external = external ?? committedExternal
        var positions = islandPositions(layout: layout, bodyPositions: initialIterate, external: external)""",
 """        substepStart: [[Vec2]], inertialTarget: [[Vec2]], h: Double, external: [ExternalFrame]? = nil,
        presetLookup: ((pattern: GlobalSparsePattern, callerReleases: Bool)?)? = nil
    ) -> IslandResult {
        let external = external ?? committedExternal
        var positions = islandPositions(layout: layout, bodyPositions: initialIterate, external: external)"""),
("island lookup use", """        guard let lookup = patternCache.pattern(
            rowDOFs: layout.rowDOFs, dofCount: layout.dofCount, includeDragCoupling: layout.includeDragCoupling
        ) else { return finish(.factorizationFailed, outerDiagnostics) }""",
 """        guard let lookup = presetLookup ?? patternCache.pattern(
            rowDOFs: layout.rowDOFs, dofCount: layout.dofCount, includeDragCoupling: layout.includeDragCoupling
        ) else { return finish(.factorizationFailed, outerDiagnostics) }"""),
("triangle parallel", """            var materialScale = 1.0
            for k in layout.bodyIndices.indices {
                materialScale = min(materialScale, bodies[layout.bodyIndices[k]].kernel.feasiblePredictionScale(
                    positions: bodySlice(positions, layout: layout, body: k),
                    displacements: bodySlice(displacements, layout: layout, body: k)
                ))
            }""", """            var materialScale = 1.0
            let bodyScales = StructParallel.map(layout.bodyIndices.count) { k in
                bodies[layout.bodyIndices[k]].kernel.feasiblePredictionScale(
                    positions: bodySlice(positions, layout: layout, body: k),
                    displacements: bodySlice(displacements, layout: layout, body: k)
                )
            }
            for k in layout.bodyIndices.indices {
                materialScale = min(materialScale, bodyScales[k])
            }"""),
("islands parallel", """            for (index, group) in groups.enumerated() where solved[group] == nil {
                let layout = makeLayout(bodyIndices: group, external: external)
                let result = solveIsland(
                    layout: layout, islandIndex: index,
                    initialIterate: group.map { initialIterate[$0] },
                    substepStart: group.map { substepStart[$0] },
                    inertialTarget: group.map { inertialTarget[$0] },
                    h: h, external: external
                )
                solved[group] = result
                if !result.stopReason.isSuccess {""", """            let pending = groups.enumerated().filter { solved[$0.element] == nil }
            let pendingLayouts = pending.map { makeLayout(bodyIndices: $0.element, external: external) }
            // Hoisting every lookup of the pass before any solve is safe only while no lookup of the pass can evict an
            // earlier one (at most `capacity` lookups, each inserted at the front, or capacity 0 where every caller owns
            // its pattern); otherwise an Accelerate symbolic factorization could be released before its island is
            // solved, so such a pass runs the original serial loop (lookup inside solveIsland, failure checked at once).
            let hoistLookups = pending.count > 1 && (patternCache.capacity == 0 || pending.count <= patternCache.capacity)
            func solvePending(_ p: Int, _ preset: ((pattern: GlobalSparsePattern, callerReleases: Bool)?)?) -> IslandResult {
                let group = pending[p].element
                return solveIsland(
                    layout: pendingLayouts[p], islandIndex: pending[p].offset,
                    initialIterate: group.map { initialIterate[$0] },
                    substepStart: group.map { substepStart[$0] },
                    inertialTarget: group.map { inertialTarget[$0] },
                    h: h, external: external, presetLookup: preset
                )
            }
            var pendingResults = [IslandResult?](repeating: nil, count: pending.count)
            if hoistLookups {
                let pendingLookups = pendingLayouts.map {
                    patternCache.pattern(rowDOFs: $0.rowDOFs, dofCount: $0.dofCount, includeDragCoupling: $0.includeDragCoupling)
                }
                pendingResults = StructParallel.map(pending.count) { p in solvePending(p, .some(pendingLookups[p])) }
            }
            for p in pending.indices {
                let group = pending[p].element
                let result = pendingResults[p] ?? solvePending(p, nil)
                solved[group] = result
                if !result.stopReason.isSuccess {"""),
("assemble parts", """        var system: GlobalEnergySystem?
        for k in layout.bodyIndices.indices {
            let body = bodies[layout.bodyIndices[k]]
            let part = body.kernel.makeGlobalEnergySystem(
                positions: bodySlice(positions, layout: layout, body: k),
                inertialTarget: inertialTarget[k],
                substepStart: substepStart[k],
                h: h,
                dofByParticle: layout.bodyDOFMaps[k],
                dofCount: layout.dofCount,
                areaCoupling: configuration.areaCoupling,
                selfContact: configuration.selfContact,
                selfContactKappas: nil,
                shapeEnergy: configuration.shapeEnergy
            )""", """        var system: GlobalEnergySystem?
        let parts = StructParallel.map(layout.bodyIndices.count) { k in
            bodies[layout.bodyIndices[k]].kernel.makeGlobalEnergySystem(
                positions: bodySlice(positions, layout: layout, body: k),
                inertialTarget: inertialTarget[k],
                substepStart: substepStart[k],
                h: h,
                dofByParticle: layout.bodyDOFMaps[k],
                dofCount: layout.dofCount,
                areaCoupling: configuration.areaCoupling,
                selfContact: configuration.selfContact,
                selfContactKappas: nil,
                shapeEnergy: configuration.shapeEnergy
            )
        }
        for k in layout.bodyIndices.indices {
            let part = parts[k]"""),
("cross parallel", """        for first in layout.bodyIndices.indices {
            for second in layout.bodyIndices.indices where second > first {
                if !Self.boxesOverlap(boxes[first], boxes[second], margin: h0) { continue }
                counts.crossRows += Self.addContact(crossContact(layout: layout, positions: positions, first: first, second: second), to: &total)
            }
        }""", """        var crossPairs: [(Int, Int)] = []
        for first in layout.bodyIndices.indices {
            for second in layout.bodyIndices.indices where second > first {
                if !Self.boxesOverlap(boxes[first], boxes[second], margin: h0) { continue }
                crossPairs.append((first, second))
            }
        }
        let crossContributions = StructParallel.map(crossPairs.count) { i in
            crossContact(layout: layout, positions: positions, first: crossPairs[i].0, second: crossPairs[i].1)
        }
        for contribution in crossContributions {
            counts.crossRows += Self.addContact(contribution, to: &total)
        }"""),
("pattern cache capacity override", """        self.patternCache = WorldPatternCache(capacity: configuration.patternCacheCapacity)""",
 """        self.patternCache = WorldPatternCache(
            capacity: Int(ProcessInfo.processInfo.environment["STRUCT_PATTERN_CACHE_CAPACITY"] ?? "") ?? configuration.patternCacheCapacity
        )"""),
])
open(w_path, "a").write(helper)

# ------------------------------------------------------------------ PortableSparseCholesky.swift
p_path = f"{d}/PortableSparseCholesky.swift"
edit(p_path, [
("tree supernodes", """        self.treeStart = trees
        self.treeOfPivot = treeOf
""", """        self.treeStart = trees
        self.treeOfPivot = treeOf
        self.treeSupernodeStart = trees.map { $0 == n ? starts.count - 1 : supernodeOf[$0] }
"""),
("tree supernode property", """    let treeStart: [Int]
    let treeOfPivot: [Int]
""", """    let treeStart: [Int]
    let treeOfPivot: [Int]
    /// Supernodes of tree t: treeSupernodeStart[t]..<treeSupernodeStart[t+1] (a supernode is a parent chain, so it never
    /// spans two trees).
    let treeSupernodeStart: [Int]
"""),
("factor workspace", """        let supernodeCount = supernodeStart.count - 1
        values.withUnsafeBufferPointer { input in""", """        let supernodeCount = supernodeStart.count - 1
        let updateCount = update.count
        let supernodeRanges = treeSupernodeStart
        var treeOK = Array(repeating: true, count: supernodeRanges.count - 1)
        values.withUnsafeBufferPointer { input in"""),
("factor no shared update", """        update.withUnsafeMutableBufferPointer { block in
""", ""),
("factor tree loop", """            for s in 0..<supernodeCount { head[s] = -1 }
            for target in 0..<supernodeCount {""", """            for s in 0..<supernodeCount { head[s] = -1 }
            treeOK.withUnsafeMutableBufferPointer { ok in
            let box = StructUnsafeBox(value: (input, lStart, lRow, aStart, aRow, aSlot, superStart, superOf, l, position, head, next, cursor, ok))
            StructParallel.forEach(supernodeRanges.count - 1) { tree in
            let (input, lStart, lRow, aStart, aRow, aSlot, superStart, superOf, l, position, head, next, cursor, ok) = box.value
            let block = UnsafeMutableBufferPointer<Double>.allocate(capacity: max(updateCount, 1))
            defer { block.deallocate() }
            for target in supernodeRanges[tree]..<supernodeRanges[tree + 1] {"""),
("factor pivot fail", """                    guard pivot > 0.0, pivot.isFinite else {
                        succeeded = false
                        return
                    }""", """                    guard pivot > 0.0, pivot.isFinite else {
                        ok[tree] = false
                        return
                    }"""),
("factor close", """                    next[target] = head[owner]
                    head[owner] = target
                }
            }
        }}}}}}}}}}}}}}""", """                    next[target] = head[owner]
                    head[owner] = target
                }
            }
            }
            }
            if !treeOK.allSatisfy({ $0 }) { succeeded = false }
        }}}}}}}}}}}}}"""),
("dense solve per tree", """            for k in 0..<n { y[k] = b[perm[k]] }
            Self.forwardSweep(y, columns: 0..<n, lStart: lStart, lRow: lRow, l: l)
            Self.backwardSweep(input: y, output: y, lStart: lStart, lRow: lRow, l: l)
            for k in 0..<n { x[perm[k]] = y[k] }""", """            for k in 0..<n { y[k] = b[perm[k]] }
            let box = StructUnsafeBox(value: (y, lStart, lRow, l))
            let trees = treeStart
            StructParallel.forEach(trees.count - 1) { t in
                let (y, lStart, lRow, l) = box.value
                Self.forwardSweep(y, columns: trees[t]..<trees[t + 1], lStart: lStart, lRow: lRow, l: l)
                Self.backwardSweep(y, range: trees[t]..<trees[t + 1], lStart: lStart, lRow: lRow, l: l)
            }
            for k in 0..<n { x[perm[k]] = y[k] }"""),
("ranged backward", """    /// Row-oriented `Lᵀ x = y` from the last pivot down; `output` may alias `input`.""", """    /// `backwardSweep(input: y, output: y, ...)` over the pivots of one tree only (same operations, same order).
    private static func backwardSweep(
        _ y: UnsafeMutableBufferPointer<Double>, range: Range<Int>,
        lStart: UnsafeBufferPointer<Int>, lRow: UnsafeBufferPointer<Int>, l: UnsafeBufferPointer<Double>
    ) {
        var j = range.upperBound - 1
        while j >= range.lowerBound {
            let start = lStart[j]
            var value = y[j]
            for p in (start + 1)..<lStart[j + 1] { value -= l[p] * y[lRow[p]] }
            y[j] = value / l[start]
            j -= 1
        }
    }

    /// Row-oriented `Lᵀ x = y` from the last pivot down; `output` may alias `input`."""),
("sparse trees parallel", """        flat.withUnsafeMutableBufferPointer { out in
            for t in 0..<treeCount where !columnsOfTree[t].isEmpty {
                Self.solveTree(""", """        flat.withUnsafeMutableBufferPointer { out in
            let box = StructUnsafeBox(value: out)
            let touched = (0..<treeCount).filter { !columnsOfTree[$0].isEmpty }
            StructParallel.forEach(touched.count) { i in
                let t = touched[i]
                let out = box.value
                Self.solveTree("""),
])
