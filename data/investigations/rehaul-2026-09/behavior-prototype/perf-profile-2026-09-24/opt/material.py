#!/usr/bin/env python3
"""Optimization prototype M (perf profile 2026-09-24): material rows without temporary arrays.

Kernel.makeGlobalEnergySystem allocates, per triangle and assembly, the index array, one argument array per jacobian,
the list of three Hessian rows and the residual and gradient arrays of frozenStrainRate (about 17 heap arrays, of which
the 6 row jacobians are kept). Here the triangle loop builds each kept jacobian directly from the three vertex
gradients (same entries in the same order, same reserveCapacity), adds the energy gradient per vertex in the same
order, unrolls the three Hessian rows, and frozenStrainRate has a fixed-size twin with the same expressions. The
system arrays reserve their final size. Every floating-point operation keeps its operands and order, so outputs must
be bit-identical to the unchanged sources.
Usage: material.py <dir>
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
k = replace_once(k, """struct TriangleFrozenStrainRateEvaluation {
    let residuals: [Double]
    let gradients: [TriangleShapeGradients]
}""", """struct TriangleFrozenStrainRateEvaluation {
    let residuals: [Double]
    let gradients: [TriangleShapeGradients]
}

/// Fixed-size twin of TriangleFrozenStrainRateEvaluation (perf-profile prototype, no heap arrays).
struct TriangleFrozenStrainRateComponents {
    let r0: Double
    let r1: Double
    let r2: Double
    let g0: TriangleShapeGradients
    let g1: TriangleShapeGradients
    let g2: TriangleShapeGradients

    func component(_ k: Int) -> (residual: Double, gradients: TriangleShapeGradients) {
        switch k {
        case 0: return (r0, g0)
        case 1: return (r1, g1)
        default: return (r2, g2)
        }
    }
}""", "components struct")
k = replace_once(k, """    public func energy(positions: [Vec2]) -> Double {
        let evaluation = evaluate(positions: positions)""", """    /// frozenStrainRate with the same expressions, returned without arrays.
    func frozenStrainRateComponents(start: [Vec2], positions: [Vec2], metric: TriangleShapeMetric) -> TriangleFrozenStrainRateComponents {
        func columns(_ points: [Vec2]) -> (Vec2, Vec2) {
            let edge1 = points[i1] - points[i0]
            let edge2 = points[i2] - points[i0]
            return (edge1 * metric.inv00 + edge2 * metric.inv10, edge1 * metric.inv01 + edge2 * metric.inv11)
        }
        let (f01, f02) = columns(start)
        let (f1, f2) = columns(positions)
        let df1 = f1 - f01
        let df2 = f2 - f02
        func gradients(_ derivativeF1: Vec2, _ derivativeF2: Vec2) -> TriangleShapeGradients {
            let i1Gradient = derivativeF1 * metric.inv00 + derivativeF2 * metric.inv01
            let i2Gradient = derivativeF1 * metric.inv10 + derivativeF2 * metric.inv11
            return TriangleShapeGradients(i0: -(i1Gradient + i2Gradient), i1: i1Gradient, i2: i2Gradient)
        }
        let shearScale = 1.0 / sqrt(2.0)
        return TriangleFrozenStrainRateComponents(
            r0: Vec2.dot(f01, df1), r1: Vec2.dot(f02, df2), r2: (Vec2.dot(f01, df2) + Vec2.dot(f02, df1)) * shearScale,
            g0: gradients(f01, .zero), g1: gradients(.zero, f02), g2: gradients(f02 * shearScale, f01 * shearScale)
        )
    }

    public func energy(positions: [Vec2]) -> Double {
        let evaluation = evaluate(positions: positions)""", "components function")
k = replace_once(k, """        var lowRankRows: [GlobalLowRankRow] = []
        var nextPatternIndex = 0

        for particle in positions.indices {""", """        var lowRankRows: [GlobalLowRankRow] = []
        var nextPatternIndex = 0
        rows.reserveCapacity(
            reference.distanceConstraints.count
                + ((shapeEnergy == .scaleInvariantShear ? 2 : 3) + (parameters.materialRelaxationTime > 0.0 ? 3 : 0)) * reference.triangleConstraints.count
                + reference.triangleAreaConstraints.count + 2
        )

        /// entries(indices: [i0, i1, i2], gradients: [g.i0, g.i1, g.i2]) without the argument arrays.
        func triangleEntries(_ i0: Int, _ i1: Int, _ i2: Int, _ g: TriangleShapeGradients) -> [GlobalEnergyJacobianEntry] {
            var result: [GlobalEnergyJacobianEntry] = []
            result.reserveCapacity(6)
            let b0 = dofByParticle[i0]
            if b0 >= 0 {
                result.append(GlobalEnergyJacobianEntry(dof: b0, value: g.i0.x))
                result.append(GlobalEnergyJacobianEntry(dof: b0 + 1, value: g.i0.y))
            }
            let b1 = dofByParticle[i1]
            if b1 >= 0 {
                result.append(GlobalEnergyJacobianEntry(dof: b1, value: g.i1.x))
                result.append(GlobalEnergyJacobianEntry(dof: b1 + 1, value: g.i1.y))
            }
            let b2 = dofByParticle[i2]
            if b2 >= 0 {
                result.append(GlobalEnergyJacobianEntry(dof: b2, value: g.i2.x))
                result.append(GlobalEnergyJacobianEntry(dof: b2 + 1, value: g.i2.y))
            }
            return result
        }

        for particle in positions.indices {""", "reserve and helper")
k = replace_once(k, """            let indices = [constraint.i0, constraint.i1, constraint.i2]
            switch shapeEnergy {
            case .scaleInvariantShear:
                let evaluation = constraint.evaluate(positions: positions, metric: metric)
                let inverseCompliance = constraint.shearModulusMu2D * metric.referenceArea
                addRow(patternIndex: nextPatternIndex, residual: evaluation.c1, inverseCompliance: inverseCompliance, jacobian: entries(indices: indices, gradients: [evaluation.gradientsC1.i0, evaluation.gradientsC1.i1, evaluation.gradientsC1.i2]))
                nextPatternIndex += 1
                addRow(patternIndex: nextPatternIndex, residual: evaluation.c2, inverseCompliance: inverseCompliance, jacobian: entries(indices: indices, gradients: [evaluation.gradientsC2.i0, evaluation.gradientsC2.i1, evaluation.gradientsC2.i2]))
                nextPatternIndex += 1
            case .compressionResistant:
                guard let evaluation = constraint.compressionResistantEvaluation(positions: positions, metric: metric) else {
                    energy = .infinity
                    nextPatternIndex += 3
                    continue
                }
                energy += evaluation.energy
                let gradients = evaluation.energyGradient
                for entry in entries(indices: indices, gradients: [gradients.i0, gradients.i1, gradients.i2]) {
                    gradient[entry.dof] += entry.value
                    baseGradient[entry.dof] += entry.value
                }
                let hessianRows: [(TriangleShapeGradients, Double)] = [
                    (evaluation.gradientsShear1, evaluation.shearHessianWeight),
                    (evaluation.gradientsShear2, evaluation.shearHessianWeight),
                    (evaluation.gradientsDeterminant, evaluation.determinantHessianWeight),
                ]
                for (rowGradients, weight) in hessianRows {
                    rows.append(GlobalEnergyRow(
                        patternIndex: nextPatternIndex,
                        residual: 0.0,
                        inverseCompliance: weight,
                        jacobian: entries(indices: indices, gradients: [rowGradients.i0, rowGradients.i1, rowGradients.i2])
                    ))
                    nextPatternIndex += 1
                }
            }
            if parameters.materialRelaxationTime > 0.0 {
                let strainRate = constraint.frozenStrainRate(start: substepStart, positions: positions, metric: metric)
                let weight = constraint.shearModulusMu2D * parameters.materialRelaxationTime * metric.referenceArea / h
                for component in 0..<3 {
                    let rowGradients = strainRate.gradients[component]
                    addRow(
                        patternIndex: nextPatternIndex,
                        residual: strainRate.residuals[component],
                        inverseCompliance: weight,
                        jacobian: entries(indices: indices, gradients: [rowGradients.i0, rowGradients.i1, rowGradients.i2])
                    )
                    nextPatternIndex += 1
                }
            }""", """            let t0 = constraint.i0, t1 = constraint.i1, t2 = constraint.i2
            switch shapeEnergy {
            case .scaleInvariantShear:
                let evaluation = constraint.evaluate(positions: positions, metric: metric)
                let inverseCompliance = constraint.shearModulusMu2D * metric.referenceArea
                addRow(patternIndex: nextPatternIndex, residual: evaluation.c1, inverseCompliance: inverseCompliance, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsC1))
                nextPatternIndex += 1
                addRow(patternIndex: nextPatternIndex, residual: evaluation.c2, inverseCompliance: inverseCompliance, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsC2))
                nextPatternIndex += 1
            case .compressionResistant:
                guard let evaluation = constraint.compressionResistantEvaluation(positions: positions, metric: metric) else {
                    energy = .infinity
                    nextPatternIndex += 3
                    continue
                }
                energy += evaluation.energy
                let gradients = evaluation.energyGradient
                func addVertexGradient(_ vertex: Int, _ g: Vec2) {
                    let base = dofByParticle[vertex]
                    if base < 0 { return }
                    gradient[base] += g.x
                    baseGradient[base] += g.x
                    gradient[base + 1] += g.y
                    baseGradient[base + 1] += g.y
                }
                addVertexGradient(t0, gradients.i0)
                addVertexGradient(t1, gradients.i1)
                addVertexGradient(t2, gradients.i2)
                rows.append(GlobalEnergyRow(patternIndex: nextPatternIndex, residual: 0.0, inverseCompliance: evaluation.shearHessianWeight, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsShear1)))
                nextPatternIndex += 1
                rows.append(GlobalEnergyRow(patternIndex: nextPatternIndex, residual: 0.0, inverseCompliance: evaluation.shearHessianWeight, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsShear2)))
                nextPatternIndex += 1
                rows.append(GlobalEnergyRow(patternIndex: nextPatternIndex, residual: 0.0, inverseCompliance: evaluation.determinantHessianWeight, jacobian: triangleEntries(t0, t1, t2, evaluation.gradientsDeterminant)))
                nextPatternIndex += 1
            }
            if parameters.materialRelaxationTime > 0.0 {
                let strainRate = constraint.frozenStrainRateComponents(start: substepStart, positions: positions, metric: metric)
                let weight = constraint.shearModulusMu2D * parameters.materialRelaxationTime * metric.referenceArea / h
                for component in 0..<3 {
                    let (residual, rowGradients) = strainRate.component(component)
                    addRow(
                        patternIndex: nextPatternIndex,
                        residual: residual,
                        inverseCompliance: weight,
                        jacobian: triangleEntries(t0, t1, t2, rowGradients)
                    )
                    nextPatternIndex += 1
                }
            }""", "triangle loop")
open(path, "w").write(k)
print("material applied", directory)
