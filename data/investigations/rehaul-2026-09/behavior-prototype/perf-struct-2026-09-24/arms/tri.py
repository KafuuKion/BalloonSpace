#!/usr/bin/env python3
"""perf-struct arm tri (no numeric change): triangle feasibility scale without temporary arrays.

Kernel.feasiblePredictionScale built two 3-element arrays per triangle (points and displacements) and
FeasibleAreaStep.firstPositiveRoot one roots array; the new overloads take the six vectors directly and pick the smaller
positive root with the comparison Sequence.min() makes (the first of equal values; only values > 0 take part). Every
floating-point expression keeps its operands and order.
"""
import sys
from common import edit

d = sys.argv[1]
edit(f"{d}/Kernel.swift", [
("scale3", """    private static func firstPositiveRoot(a: Double, b: Double, c: Double) -> Double? {""", """    /// `scale(positions: [p0, p1, p2], displacements: [d0, d1, d2], ...)` without the argument arrays.
    static func scale(
        _ p0: Vec2, _ p1: Vec2, _ p2: Vec2, _ d0: Vec2, _ d1: Vec2, _ d2: Vec2,
        orientationSign: Double, minimumOrientedArea: Double
    ) -> Double {
        let edge1 = p1 - p0
        let edge2 = p2 - p0
        let deltaEdge1 = d1 - d0
        let deltaEdge2 = d2 - d0
        let a = orientationSign * 0.5 * Vec2.cross(edge1, edge2) - minimumOrientedArea
        let b = orientationSign * 0.5 * (Vec2.cross(deltaEdge1, edge2) + Vec2.cross(edge1, deltaEdge2))
        let c = orientationSign * 0.5 * Vec2.cross(deltaEdge1, deltaEdge2)
        if a <= 0.0 { return 0.0 }
        guard let first = firstPositiveRootNoArray(a: a, b: b, c: c), first <= 1.0 else { return 1.0 }
        return max(0.0, min(1.0, safetyFraction * first))
    }

    private static func firstPositiveRootNoArray(a: Double, b: Double, c: Double) -> Double? {
        let coefficientScale = max(abs(a), abs(b), abs(c), Double.leastNormalMagnitude)
        if abs(c) <= 32.0 * Double.ulpOfOne * coefficientScale {
            if b >= 0.0 { return nil }
            let root = -a / b
            return root > 0.0 ? root : nil
        }
        var discriminant = b * b - 4.0 * c * a
        let discriminantScale = max(abs(b * b), abs(4.0 * c * a), Double.leastNormalMagnitude)
        if discriminant < 0.0 && discriminant >= -64.0 * Double.ulpOfOne * discriminantScale {
            discriminant = 0.0
        }
        if discriminant < 0.0 { return nil }
        let squareRoot = sqrt(discriminant)
        let q = -0.5 * (b + (b >= 0.0 ? squareRoot : -squareRoot))
        if q != 0.0 {
            let r0 = q / c
            let r1 = a / q
            var best: Double?
            if r0 > 0.0 { best = r0 }
            if r1 > 0.0, best == nil || r1 < best! { best = r1 }
            return best
        }
        let root = -b / (2.0 * c)
        return root > 0.0 ? root : nil
    }

    private static func firstPositiveRoot(a: Double, b: Double, c: Double) -> Double? {"""),
("prediction scale", """        var scale = 1.0
        for triangle in materialTriangles {
            let points = triangle.indices.map { positions[$0] }
            let deltas = triangle.indices.map { displacements[$0] }
            scale = min(scale, FeasibleAreaStep.scale(
                positions: points,
                displacements: deltas,
                orientationSign: triangle.orientationSign,
                minimumOrientedArea: triangle.minimumOrientedArea
            ))
        }
        return scale""", """        var scale = 1.0
        for triangle in materialTriangles {
            let i = triangle.indices
            scale = min(scale, FeasibleAreaStep.scale(
                positions[i[0]], positions[i[1]], positions[i[2]],
                displacements[i[0]], displacements[i[1]], displacements[i[2]],
                orientationSign: triangle.orientationSign,
                minimumOrientedArea: triangle.minimumOrientedArea
            ))
        }
        return scale"""),
])
