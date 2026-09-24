#!/usr/bin/env python3
"""perf-struct arm scatter (no numeric change; applies on the base or after par): K0 values scattered during assembly.

solveSparsePositiveDefinite used to add, into a zeroed value array, every diagonal, then every drag coupling, then every
row's pair products in row order. A slot only receives terms of one body (K0 is block diagonal by body), and a body's
diagonal and drag terms are final at the end of its inertia loop, which runs before any of its rows. Scattering the
diagonal and drag terms at the end of that loop and every row's products when the row is made, in the same row order and
with the same expression (w * a) * b, therefore adds the same terms to every slot in the same order: bitwise the same
values. The rows are then not stored (their jacobians live in one reused scratch array), which the linear residual check
needs, so the arm scatters only when that diagnostic is off; line-search trial assemblies scatter too (the accepted one
becomes the next Newton system), energy-only assemblies (converged energy, ledger) do not.
"""
import sys
from common import edit

d = sys.argv[1]
k_path = f"{d}/Kernel.swift"
edit(k_path, [
("system field", """struct GlobalEnergySystem {
    var energy: Double""", """/// perf-struct scatter target of one body: the island K0 value array and the slots of the island pattern.
struct StructScatter {
    let values: UnsafeMutablePointer<Double>
    let diagonalSlots: [Int]
    let dragCouplingSlots: [Int]
    let rowPairSlots: [[Int]]
    let rowOffset: Int
}

struct StructScatterPattern {
    let count: Int
    let diagonalSlots: [Int]
    let dragCouplingSlots: [Int]
    let rowPairSlots: [[Int]]
}

struct GlobalEnergySystem {
    /// perf-struct: K0 values scattered during assembly (nil: scatter in the solve).
    var structK0Values: [Double]? = nil
    var energy: Double"""),
("signature", """        selfContactKappas: [Double]?,
        shapeEnergy: GlobalMaterialShapeEnergy
    ) -> GlobalEnergySystem {
        var energy = 0.0""", """        selfContactKappas: [Double]?,
        shapeEnergy: GlobalMaterialShapeEnergy,
        scatter: StructScatter? = nil
    ) -> GlobalEnergySystem {
        var energy = 0.0"""),
("triangle entries scratch", """        /// entries(indices: [i0, i1, i2], gradients: [g.i0, g.i1, g.i2]) without the argument arrays.
        func triangleEntries(_ i0: Int, _ i1: Int, _ i2: Int, _ g: TriangleShapeGradients) -> [GlobalEnergyJacobianEntry] {
            var result: [GlobalEnergyJacobianEntry] = []
            result.reserveCapacity(6)""", """        var scratch: [GlobalEnergyJacobianEntry] = []
        scratch.reserveCapacity(6)
        /// entries(indices: [i0, i1, i2], gradients: [g.i0, g.i1, g.i2]) without the argument arrays; while scattering, in
        /// the one reused scratch array (rows are not stored, so its buffer stays unique).
        func triangleEntries(_ i0: Int, _ i1: Int, _ i2: Int, _ g: TriangleShapeGradients) -> [GlobalEnergyJacobianEntry] {
            var result: [GlobalEnergyJacobianEntry] = []
            if scatter != nil {
                swap(&result, &scratch)
                result.removeAll(keepingCapacity: true)
            } else {
                result.reserveCapacity(6)
            }"""),
("inertia scatter", """            dragOffDiagonal[base / 2] = drag.hxy
        }
""", """            dragOffDiagonal[base / 2] = drag.hxy
            if let scatter {
                scatter.values[scatter.diagonalSlots[base]] += baseDiagonal[base]
                scatter.values[scatter.diagonalSlots[base + 1]] += baseDiagonal[base + 1]
                if !scatter.dragCouplingSlots.isEmpty { scatter.values[scatter.dragCouplingSlots[base / 2]] += drag.hxy }
            }
        }

        func scatterRow(_ patternIndex: Int, _ inverseCompliance: Double, _ jacobian: [GlobalEnergyJacobianEntry]) {
            guard let scatter else { return }
            let slots = scatter.rowPairSlots[patternIndex + scatter.rowOffset]
            var pairIndex = 0
            for first in jacobian.indices {
                let a = jacobian[first]
                for second in 0...first {
                    let b = jacobian[second]
                    scatter.values[slots[pairIndex]] += inverseCompliance * a.value * b.value
                    pairIndex += 1
                }
            }
        }

        func store(_ row: GlobalEnergyRow) {
            if scatter != nil {
                scatterRow(row.patternIndex, row.inverseCompliance, row.jacobian)
                scratch = row.jacobian
            } else {
                rows.append(row)
            }
        }
"""),
("addRow store", """            rows.append(GlobalEnergyRow(patternIndex: patternIndex, residual: residual, inverseCompliance: inverseCompliance, jacobian: jacobian))
        }""", """            store(GlobalEnergyRow(patternIndex: patternIndex, residual: residual, inverseCompliance: inverseCompliance, jacobian: jacobian))
        }"""),
("shear1", "                rows.append(GlobalEnergyRow(patternIndex: nextPatternIndex, residual: 0.0, inverseCompliance: evaluation.shearHessianWeight, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsShear1)))",
 "                store(GlobalEnergyRow(patternIndex: nextPatternIndex, residual: 0.0, inverseCompliance: evaluation.shearHessianWeight, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsShear1)))"),
("shear2", "                rows.append(GlobalEnergyRow(patternIndex: nextPatternIndex, residual: 0.0, inverseCompliance: evaluation.shearHessianWeight, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsShear2)))",
 "                store(GlobalEnergyRow(patternIndex: nextPatternIndex, residual: 0.0, inverseCompliance: evaluation.shearHessianWeight, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsShear2)))"),
("det", "                rows.append(GlobalEnergyRow(patternIndex: nextPatternIndex, residual: 0.0, inverseCompliance: evaluation.determinantHessianWeight, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsDeterminant)))",
 "                store(GlobalEnergyRow(patternIndex: nextPatternIndex, residual: 0.0, inverseCompliance: evaluation.determinantHessianWeight, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsDeterminant)))"),
("solve prescattered", """        var values = Array(repeating: 0.0, count: pattern.rowIndices.count)
        for dof in 0..<count {
            values[pattern.diagonalSlots[dof]] += system.baseDiagonal[dof]
        }
        for index in pattern.dragCouplingSlots.indices {
            values[pattern.dragCouplingSlots[index]] += system.dragOffDiagonal[index]
        }
        for row in system.rows {""", """        var values = system.structK0Values ?? Array(repeating: 0.0, count: pattern.rowIndices.count)
        if system.structK0Values == nil {
        for dof in 0..<count {
            values[pattern.diagonalSlots[dof]] += system.baseDiagonal[dof]
        }
        for index in pattern.dragCouplingSlots.indices {
            values[pattern.dragCouplingSlots[index]] += system.dragOffDiagonal[index]
        }
        }
        for row in system.rows where system.structK0Values == nil {"""),
])

w_path = f"{d}/World.swift"
w = open(w_path).read()
# assemble signature and the per-body call (base or par variant)
w = w.replace("""    func assemble(
        layout: IslandLayout, positions: [Vec2], substepStart: [[Vec2]], inertialTarget: [[Vec2]], h: Double,
        external: [ExternalFrame]? = nil
    ) -> (system: GlobalEnergySystem, counts: WorldContactCounts) {
        let external = external ?? committedExternal""", """    func assemble(
        layout: IslandLayout, positions: [Vec2], substepStart: [[Vec2]], inertialTarget: [[Vec2]], h: Double,
        external: [ExternalFrame]? = nil, scatterPattern: StructScatterPattern? = nil
    ) -> (system: GlobalEnergySystem, counts: WorldContactCounts) {
        let external = external ?? committedExternal
        var structValues = scatterPattern.map { Array(repeating: 0.0, count: $0.count) } ?? []
        let structPointer = structValues.withUnsafeMutableBufferPointer { StructUnsafeBox(value: $0.baseAddress) }
        defer { withExtendedLifetime(structValues) {} }""", 1)
assert "structPointer" in w
old_call = """                selfContactKappas: nil,
                shapeEnergy: configuration.shapeEnergy
            )"""
new_call = """                selfContactKappas: nil,
                shapeEnergy: configuration.shapeEnergy,
                scatter: scatterPattern.map {
                    StructScatter(values: structPointer.value!, diagonalSlots: $0.diagonalSlots, dragCouplingSlots: $0.dragCouplingSlots,
                                  rowPairSlots: $0.rowPairSlots, rowOffset: layout.rowOffsets[k])
                }
            )"""
# only the call inside assemble (the first occurrence after 'func assemble(')
a = w.index("    func assemble(")
b = w.index(old_call, a)
w = w[:b] + new_call + w[b + len(old_call):]
old_ret = """        addHandTerms(layout: layout, positions: positions, to: &total)
        return (total, counts)"""
assert w.count(old_ret) == 1
w = w.replace(old_ret, """        addHandTerms(layout: layout, positions: positions, to: &total)
        if scatterPattern != nil { total.structK0Values = structValues }
        return (total, counts)""")
open(w_path, "w").write(w)
edit(w_path, [
("island scatter pattern", """        var pattern = lookup.pattern
        defer { if lookup.callerReleases { WorldPatternCache.release(pattern) } }
        let diagnostics = configuration.diagnostics""", """        var pattern = lookup.pattern
        defer { if lookup.callerReleases { WorldPatternCache.release(pattern) } }
        let diagnostics = configuration.diagnostics
        let structScatter: StructScatterPattern? = diagnostics.linearResidual ? nil : StructScatterPattern(
            count: pattern.rowIndices.count, diagonalSlots: pattern.diagonalSlots,
            dragCouplingSlots: pattern.dragCouplingSlots, rowPairSlots: pattern.rowPairSlots
        )"""),
("newton scatter", "            let (system, counts) = carried ?? assemble(layout: layout, positions: positions, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external)",
 "            let (system, counts) = carried ?? assemble(layout: layout, positions: positions, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external, scatterPattern: structScatter)"),
("trial scatter", "                let trialAssembly = assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external)",
 "                let trialAssembly = assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external, scatterPattern: structScatter)"),
])
if "struct StructUnsafeBox" not in open(w_path).read():
    open(w_path, "a").write("\n\n// perf-struct scatter arm without par: the pointer box.\nstruct StructUnsafeBox<T>: @unchecked Sendable { let value: T }\n")
