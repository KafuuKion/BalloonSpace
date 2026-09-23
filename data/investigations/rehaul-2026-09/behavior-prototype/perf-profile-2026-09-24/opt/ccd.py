#!/usr/bin/env python3
"""Optimization prototype C (perf profile 2026-09-24): sort-and-sweep broad phase for the pairwise edge CCD.

BoundaryCCD.earliestContactFraction and earliestContactEvent test all edge pairs (first < second). A pair contributes
only when its swept boxes overlap within the pair tolerance 256 eps s, where s (pairLengthScale) is at most the largest
start/end edge length, endpoint displacement and the diagonal of the box of all start and end positions. The broad
phase computes every edge's swept box with the same floating-point expressions as sweptBoundsOverlap, sweeps the edges
sorted by min x with a margin of twice that global tolerance, and returns the overlapping pairs sorted by (first,
second); the unchanged per-pair code then runs in the original order, so the earliest fraction, the chosen event and
its tie-break are bit-identical. Outputs must be bit-identical to the unchanged sources.
Usage: ccd.py <dir>
"""
import sys

directory = sys.argv[1]


def replace_once(text, old, new, label, count_expected=1):
    count = text.count(old)
    if count != count_expected:
        raise SystemExit(f"{label}: expected {count_expected} matches, found {count}")
    return text.replace(old, new)


path = f"{directory}/Kernel.swift"
k = open(path).read()
old_loop = """        for firstIndex in edges.indices {
            let first = edges[firstIndex]
            for secondIndex in edges.indices where secondIndex > firstIndex {
                if owners[firstIndex] < 0 && owners[secondIndex] < 0 { continue }"""
new_loop = """        for (firstIndex, secondIndex) in broadPhasePairs(positions: positions, displacements: displacements, edges: edges) {
            let first = edges[firstIndex]
            do {
                if owners[firstIndex] < 0 && owners[secondIndex] < 0 { continue }"""
k = replace_once(k, old_loop, new_loop, "pair loops", count_expected=2)
k = replace_once(k, """    private static func sweptBoundsOverlap(""", """    /// Perf-profile prototype: edge pairs (first < second, ascending) whose swept boxes overlap within a margin that bounds
    /// every per-pair coordinate tolerance; a superset of the pairs that pass `sweptBoundsOverlap`.
    static func broadPhasePairs(positions: [Vec2], displacements: [Vec2], edges: [(i0: Int, i1: Int)]) -> [(Int, Int)] {
        let m = edges.count
        if m < 2 { return [] }
        var minX = Array(repeating: 0.0, count: m)
        var maxX = Array(repeating: 0.0, count: m)
        var minY = Array(repeating: 0.0, count: m)
        var maxY = Array(repeating: 0.0, count: m)
        var scale = sqrt(Double.leastNormalMagnitude)
        var lower = Vec2(x: Double.infinity, y: Double.infinity)
        var upper = Vec2(x: -Double.infinity, y: -Double.infinity)
        for e in 0..<m {
            let a0 = positions[edges[e].i0], a1 = positions[edges[e].i1]
            let da0 = displacements[edges[e].i0], da1 = displacements[edges[e].i1]
            let a0End = a0 + da0, a1End = a1 + da1
            minX[e] = min(min(a0.x, a1.x), min(a0End.x, a1End.x))
            maxX[e] = max(max(a0.x, a1.x), max(a0End.x, a1End.x))
            minY[e] = min(min(a0.y, a1.y), min(a0End.y, a1End.y))
            maxY[e] = max(max(a0.y, a1.y), max(a0End.y, a1End.y))
            scale = max(scale, (a1 - a0).length)
            scale = max(scale, (a1End - a0End).length)
            scale = max(scale, da0.length)
            scale = max(scale, da1.length)
            lower = Vec2(x: min(lower.x, minX[e]), y: min(lower.y, minY[e]))
            upper = Vec2(x: max(upper.x, maxX[e]), y: max(upper.y, maxY[e]))
        }
        guard lower.isFinite && upper.isFinite && scale.isFinite else {
            // Non-finite input: fall back to every pair so the exact code sees exactly what it saw before.
            var all: [(Int, Int)] = []
            for i in 0..<m { for j in (i + 1)..<m { all.append((i, j)) } }
            return all
        }
        scale = max(scale, (upper - lower).length)
        let margin = 2.0 * scaledCoordinateTolerance(scale)
        let order = (0..<m).sorted { minX[$0] < minX[$1] || (minX[$0] == minX[$1] && $0 < $1) }
        var pairs: [(Int, Int)] = []
        for k in 0..<m {
            let i = order[k]
            let reach = maxX[i] + margin
            var l = k + 1
            while l < m {
                let j = order[l]
                if minX[j] > reach { break }
                if maxY[i] + margin >= minY[j] && maxY[j] + margin >= minY[i] { pairs.append((min(i, j), max(i, j))) }
                l += 1
            }
        }
        pairs.sort { $0.0 < $1.0 || ($0.0 == $1.0 && $0.1 < $1.1) }
        return pairs
    }

    private static func sweptBoundsOverlap(""", "helper")
open(path, "w").write(k)
print("ccd applied", directory)
