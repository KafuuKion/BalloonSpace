#!/usr/bin/env python3
"""perf-struct arm clipstat (apply after instr: ARM=instr-opt-<...>+instr+clipstat): how much of the exact local contact
Hessian the projected Newton matrix drops, recorded per outer in the trace (README「审查与修复」P2).

BoundaryIntegratedContact.evaluate eigendecomposes each local group's exact Hessian and keeps only the modes above the
eigenvalue tolerance; the clipped modes are the negative (and near-zero) ones. This arm only adds side-effect-free
accumulators next to that branch (every numeric statement keeps its operands and order, so the stateHash stays that of
the instrumented arm), reset at the start of every World.assemble and read right after the Newton system of each outer
is obtained (when that system is carried from the line search, the last assemble was the accepted trial, whose values
are then read). Contributions from World's cross-body contact (crossContact) and from all other callers (self contact,
external geometry) are kept apart. Five fields are appended to each trace record (after "rows"):
  crossNegMax/cMin  largest clipped |eigenvalue| of a cross-body group over the island's smallest inertia m/h^2,
  crossNegSum       sum of clipped |eigenvalues| of cross-body groups (N/m),
  crossPosSum       sum of kept eigenvalues of cross-body groups (N/m),
  otherNegMax/cMin  the same ratio as the first field for the other callers,
  crossClipped      number of clipped cross-body modes.
Reading: the projected matrix is K_p = K + N with N = sum |lambda| v v^T over clipped modes; Newton with K_p contracts
the error by about rho(K_p^-1 N) <= r/(1+r) with r = |lambda|/c for a clipped mode against inertia c (K_p >= C + N).
So a tail ratio of 0.4 to 0.6 needs r of order 1 in the tail outers; r far below 0.1 there would rule the projection out.
Single-threaded only (static accumulators; the instrumented arms run with STRUCT_THREADS=1).
"""
import sys
from common import replace_once

d = sys.argv[1]

# ------------------------------------------------------------------ Kernel.swift
k_path = f"{d}/Kernel.swift"
k = open(k_path).read()
k = replace_once(k, """                    if spectrum.values[column] > eigenTolerance {
                        result.rows.append(BoundaryIntegratedSpectralRow(""", """                    if spectrum.values[column] > eigenTolerance {
                        StructClip.kept(spectrum.values[column])
                        result.rows.append(BoundaryIntegratedSpectralRow(""", "clip kept")
k = replace_once(k, """                    } else {
                        for (local, dof) in freeDofs.enumerated() {
                            result.baseGradient[dof] += coefficient * vector[local]
                        }""", """                    } else {
                        StructClip.clipped(spectrum.values[column])
                        for (local, dof) in freeDofs.enumerated() {
                            result.baseGradient[dof] += coefficient * vector[local]
                        }""", "clip clipped")
k += '''

// MARK: perf-struct clipstat accumulators (arm clipstat; single-threaded)

enum StructClip {
    nonisolated(unsafe) static var inCross = false
    nonisolated(unsafe) static var crossNegMax = 0.0
    nonisolated(unsafe) static var crossNegSum = 0.0
    nonisolated(unsafe) static var crossPosSum = 0.0
    nonisolated(unsafe) static var crossClipped = 0
    nonisolated(unsafe) static var otherNegMax = 0.0

    static func reset() {
        crossNegMax = 0.0; crossNegSum = 0.0; crossPosSum = 0.0; crossClipped = 0; otherNegMax = 0.0
    }

    static func kept(_ value: Double) {
        if inCross { crossPosSum += value }
    }

    static func clipped(_ value: Double) {
        let magnitude = Swift.max(0.0, -value)
        if inCross {
            crossNegMax = Swift.max(crossNegMax, magnitude); crossNegSum += magnitude; crossClipped += 1
        } else {
            otherNegMax = Swift.max(otherNegMax, magnitude)
        }
    }

    static func snapshot() -> (crossNegMax: Double, crossNegSum: Double, crossPosSum: Double, crossClipped: Int, otherNegMax: Double) {
        (crossNegMax, crossNegSum, crossPosSum, crossClipped, otherNegMax)
    }
}
'''
open(k_path, "w").write(k)

# ------------------------------------------------------------------ World.swift
w_path = f"{d}/World.swift"
w = open(w_path).read()
w = replace_once(w, """        if selected.isEmpty { return nil }
        return BoundaryIntegratedContact.evaluate(
            positions: positions, sources: selected, kappas: kappas, target: target,""", """        if selected.isEmpty { return nil }
        StructClip.inCross = true
        defer { StructClip.inCross = false }
        return BoundaryIntegratedContact.evaluate(
            positions: positions, sources: selected, kappas: kappas, target: target,""", "cross flag")
# reset at the top of World.assemble (its signature differs between arms, so find the first body line)
start = w.index("    func assemble(\n")
body = w.index("{\n", start) + 2
w = w[:body] + "        StructClip.reset()\n" + w[body:]
if w.count("        StructClip.reset()\n") != 1:
    raise SystemExit("assemble reset: expected 1 insertion")
# snapshot after the Newton system line of the instrumented solveIsland
marker = 'let (system, counts) = carried ?? prof("newtonAssemble")'
if w.count(marker) != 1:
    raise SystemExit("newton system line: expected 1 match")
line_end = w.index("\n", w.index(marker)) + 1
w = w[:line_end] + "            let structClip = StructClip.snapshot()\n" + w[line_end:]
w = replace_once(w, """Double(counts.groundRows), Double(counts.selfRows), Double(system.rows.count)])""",
                 """Double(counts.groundRows), Double(counts.selfRows), Double(system.rows.count),
                           structClip.crossNegMax / traceCMin, structClip.crossNegSum, structClip.crossPosSum,
                           structClip.otherNegMax / traceCMin, Double(structClip.crossClipped)])""", "trace fields")
open(w_path, "w").write(w)
