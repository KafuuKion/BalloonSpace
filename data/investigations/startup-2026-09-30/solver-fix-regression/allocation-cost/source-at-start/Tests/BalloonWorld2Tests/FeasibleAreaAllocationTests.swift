import Foundation
import XCTest
@testable import BalloonWorld2

final class FeasibleAreaAllocationTests: XCTestCase {
    // Frozen pre-change array implementation, including the original roots array
    // and filter/min selection. It is independent of the production scalar path.
    private func oldScale(_ positions: [Vec2], _ displacements: [Vec2], _ sign: Double, _ minimum: Double) -> Double {
        let edge1 = positions[1] - positions[0]
        let edge2 = positions[2] - positions[0]
        let deltaEdge1 = displacements[1] - displacements[0]
        let deltaEdge2 = displacements[2] - displacements[0]
        let a = sign * 0.5 * Vec2.cross(edge1, edge2) - minimum
        let b = sign * 0.5 * (Vec2.cross(deltaEdge1, edge2) + Vec2.cross(edge1, deltaEdge2))
        let c = sign * 0.5 * Vec2.cross(deltaEdge1, deltaEdge2)
        if a <= 0 { return 0 }
        func oldRoot() -> Double? {
            let coefficientScale = max(abs(a), abs(b), abs(c), Double.leastNormalMagnitude)
            if abs(c) <= 32.0 * Double.ulpOfOne * coefficientScale {
                if b >= 0 { return nil }
                let root = -a / b
                return root > 0 ? root : nil
            }
            var discriminant = b * b - 4.0 * c * a
            let discriminantScale = max(abs(b * b), abs(4.0 * c * a), Double.leastNormalMagnitude)
            if discriminant < 0 && discriminant >= -64.0 * Double.ulpOfOne * discriminantScale { discriminant = 0 }
            if discriminant < 0 { return nil }
            let squareRoot = sqrt(discriminant)
            let q = -0.5 * (b + (b >= 0 ? squareRoot : -squareRoot))
            var roots: [Double] = []
            if q != 0 { roots.append(q / c); roots.append(a / q) }
            else { roots.append(-b / (2.0 * c)) }
            return roots.filter { $0 > 0 }.min()
        }
        guard let first = oldRoot(), first <= 1 else { return 1 }
        return max(0, min(1, 0.9 * first))
    }

    private func check(_ positions: [Vec2], _ deltas: [Vec2], sign: Double = 1, minimum: Double = 0,
                       file: StaticString = #filePath, line: UInt = #line) {
        let expected = oldScale(positions, deltas, sign, minimum)
        let scalar = FeasibleAreaStep.scale(p0: positions[0], p1: positions[1], p2: positions[2],
            d0: deltas[0], d1: deltas[1], d2: deltas[2], orientationSign: sign, minimumOrientedArea: minimum)
        let compatible = FeasibleAreaStep.scale(positions: positions, displacements: deltas,
            orientationSign: sign, minimumOrientedArea: minimum)
        XCTAssertEqual(scalar.bitPattern, expected.bitPattern, file: file, line: line)
        XCTAssertEqual(compatible.bitPattern, expected.bitPattern, file: file, line: line)
    }

    func testTwoThousandDeterministicGeometryInputsAreBitExact() {
        var seed: UInt64 = 0xB411_00A2_2026_0930
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) * (1.0 / 9007199254740992.0) * 2 - 1
        }
        for index in 0..<2000 {
            let scale = pow(10.0, Double(index % 13) - 9)
            let points = (0..<3).map { _ in Vec2(x: next() * scale, y: next() * scale) }
            let deltas = (0..<3).map { _ in Vec2(x: next() * scale * 3, y: next() * scale * 3) }
            let twiceArea = Vec2.cross(points[1] - points[0], points[2] - points[0])
            let sign = twiceArea >= 0 ? 1.0 : -1.0
            let minimum = abs(twiceArea) * 0.5 * [0.0, 1e-10, 0.1, 0.9, 1.0, 1.1][index % 6]
            check(points, deltas, sign: sign, minimum: minimum)
        }
    }

    func testLinearNearZeroQuadraticAndPositiveRootOrderingAreBitExact() {
        let points = [Vec2.zero, Vec2(x: 1, y: 0), Vec2(x: 0, y: 1)]
        let deltas: [[Vec2]] = [
            [.zero, Vec2(x: -2, y: 0), .zero],
            [.zero, Vec2(x: 2, y: 0), .zero],
            [.zero, Vec2(x: -2, y: 0), Vec2(x: 0, y: -3)],
            [.zero, Vec2(x: 2, y: 0), Vec2(x: 0, y: -3)],
            [.zero, Vec2(x: -0.25, y: 0), .zero],
            [.zero, Vec2(x: -1, y: 0), Vec2(x: 0, y: -1)]
        ]
        for values in deltas { check(points, values) }
        // The roots are 1/2 and 1/3 in insertion order; min must select 1/3.
        XCTAssertEqual(oldScale(points, deltas[2], 1, 0), 0.9 * (1.0 / 3.0))
        for tiny in [Double.leastNonzeroMagnitude, Double.ulpOfOne, 32 * Double.ulpOfOne, 64 * Double.ulpOfOne] {
            check(points, [.zero, Vec2(x: -2, y: 0), Vec2(x: 0, y: tiny)])
            check(points, [.zero, Vec2(x: -2, y: 0), Vec2(x: 0, y: -tiny)])
        }
    }

    func testDiscriminantRoundingIllegalStartOrientationAndNonfiniteInputsAreBitExact() {
        let points = [Vec2.zero, Vec2(x: 1, y: 0), Vec2(x: 0, y: 1)]
        let collapse = [Vec2.zero, Vec2(x: -1, y: 0), Vec2(x: 0, y: -1)]
        for minimum in [-Double.ulpOfOne, -32 * Double.ulpOfOne, -128 * Double.ulpOfOne, 0, 0.5, 0.5.nextUp, Double.nan] {
            check(points, collapse, minimum: minimum)
        }
        check([points[0], points[2], points[1]], [collapse[0], collapse[2], collapse[1]], sign: -1, minimum: 1e-10)
        check([.zero, .zero, .zero], collapse)
        check(points, [.zero, Vec2(x: .infinity, y: 0), .zero])
        check(points, [.zero, Vec2(x: .nan, y: 0), .zero])
    }

    func testKernelLimitingTriangleAndTieOrderUseTheSameOldScale() throws {
        let points = [Vec2.zero, Vec2(x: 1, y: 0), Vec2(x: 0, y: 1), Vec2(x: 1, y: 1)]
        let triples = [[0, 1, 2], [1, 3, 2]]
        let triangles = try triples.map { try TriangleShapeConstraint(i0: $0[0], i1: $0[1], i2: $0[2], referencePositions: points, shearModulusMu2D: 60) }
        let reference = ReferenceShape(restPositions: points, rings: [Ring(indices: [0, 1, 3, 2], role: .outer)],
            distanceConstraints: [], angleConstraints: [], fillCurve: FillCurve(deflatedArea: 1, normalArea: 1, maxArea: 1),
            neck: nil, triangleConstraints: triangles, triangleAreaConstraints: [])
        let kernel = try Kernel(state: ParticleState(positions: points, velocities: Array(repeating: .zero, count: 4),
            inverseMasses: Array(repeating: 1, count: 4)), reference: reference, parameters: KernelParameters())
        for deltas in [points.map { -$0 }, Array(repeating: Vec2.zero, count: 4),
                       [.zero, Vec2(x: -2, y: 0), .zero, Vec2(x: 0, y: -3)]] {
            var expectedScale = 1.0, expectedTriangle = -1
            for (index, triple) in triples.enumerated() {
                let local = oldScale(triple.map { points[$0] }, triple.map { deltas[$0] }, 1,
                    triangles[index].referenceArea * TriangleShapeConstraint.minimumDeterminantF)
                if local < expectedScale { expectedScale = local; expectedTriangle = index }
            }
            let result = kernel.limitingFeasiblePrediction(positions: points, displacements: deltas)
            XCTAssertEqual(result.scale.bitPattern, expectedScale.bitPattern)
            XCTAssertEqual(result.triangle, expectedTriangle)
            XCTAssertEqual(kernel.feasiblePredictionScale(positions: points, displacements: deltas).bitPattern, expectedScale.bitPattern)
        }
        XCTAssertEqual(kernel.limitingFeasiblePrediction(positions: points, displacements: points.map { -$0 }).triangle, 0)
    }
}
