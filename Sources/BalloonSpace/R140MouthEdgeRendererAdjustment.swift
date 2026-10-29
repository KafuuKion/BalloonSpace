#if BALLOON_OWNED_STYLE_CAPTURE_SOURCE_R1 && BALLOON_DONUT_PRODUCT_PREPARATION && BALLOON_NC7_NORMAL_CHART_OFFSCREEN_PROBE_V1
import BalloonCore
import Foundation

/// Optional render-copy correction for the selected donut's paired lip axis.
/// Disable by not calling `positions`; World and physicalBoundary stay raw.
enum R140MouthEdgeRendererAdjustment {
    private struct Point {
        var x: Double
        var y: Double
        static func + (a: Point, b: Point) -> Point { Point(x: a.x + b.x, y: a.y + b.y) }
        static func - (a: Point, b: Point) -> Point { Point(x: a.x - b.x, y: a.y - b.y) }
        static func * (a: Point, s: Double) -> Point { Point(x: a.x * s, y: a.y * s) }
        var length: Double { hypot(x, y) }
        func dot(_ other: Point) -> Double { x * other.x + y * other.y }
        var perpendicular: Point { Point(x: -y, y: x) }
    }

    private static let rootL = 192, knotL = 193, lipL = 194
    private static let lipR = 0, knotR = 1, rootR = 2
    private static let moved = [knotL, lipL, lipR, knotR]

    /// Returns the source unchanged for any other mesh/layout. `localVertices`
    /// are used only to solve the local mouth transform; deltas are applied to
    /// the authenticated world-position copy after export binding checks.
    static func positions(shapeName: String, loopSizes: [Int], drawToLogical: [Int],
                          localVertices: [SIMD2<Float>], triangles: [[Int]],
                          source: [Vector2]) -> [Vector2] {
        guard shapeName == "donut", loopSizes == [195, 48], source.count == 1418,
              localVertices.count == source.count, drawToLogical.count == source.count,
              drawToLogical.prefix(195).elementsEqual(0..<195),
              triangles.allSatisfy({ $0.count == 3 && $0.allSatisfy(source.indices.contains) }) else { return source }

        func point(_ value: SIMD2<Float>) -> Point { Point(x: Double(value.x), y: Double(value.y)) }
        func rotate(_ value: Point, about origin: Point, by angle: Double) -> Point {
            let p = value - origin, c = cos(angle), s = sin(angle)
            return origin + Point(x: c * p.x - s * p.y, y: s * p.x + c * p.y)
        }
        let local = localVertices.map(point)
        let axisDelta = (local[lipL] + local[lipR]) * 0.5 - (local[rootL] + local[rootR]) * 0.5
        let axisLength = axisDelta.length
        guard axisLength.isFinite, axisLength > 1e-12 else { return source }
        let axis = axisDelta * (1 / axisLength), tangent = axis.perpendicular
        let rawLip = local[lipR] - local[lipL]
        let targetSpan = rawLip.length
        let targetTangent = (rawLip.dot(tangent) >= 0 ? 1.0 : -1.0) * targetSpan
        guard targetSpan.isFinite, targetSpan > 1e-12 else { return source }

        var leftAngle = 0.0, rightAngle = 0.0
        for _ in 0..<12 {
            let leftLip = rotate(local[lipL], about: local[rootL], by: leftAngle)
            let rightLip = rotate(local[lipR], about: local[rootR], by: rightAngle)
            let delta = rightLip - leftLip
            let f0 = delta.dot(axis), f1 = delta.dot(tangent) - targetTangent
            if max(abs(f0), abs(f1)) <= 1e-10 { break }
            let leftArm = leftLip - local[rootL], rightArm = rightLip - local[rootR]
            let dl = leftArm.perpendicular, dr = rightArm.perpendicular
            let j00 = -dl.dot(axis), j01 = dr.dot(axis)
            let j10 = -dl.dot(tangent), j11 = dr.dot(tangent)
            let determinant = j00 * j11 - j01 * j10
            guard determinant.isFinite, abs(determinant) > 1e-12 else { return source }
            let sl = (-f0 * j11 + j01 * f1) / determinant
            let sr = (-j00 * f1 + f0 * j10) / determinant
            let scale = min(1, (Double.pi / 30) / max(max(abs(sl), abs(sr)), 1e-15))
            leftAngle += sl * scale
            rightAngle += sr * scale
        }

        let touched = triangles.filter { $0.contains(where: moved.contains) }
        guard !touched.isEmpty else { return source }
        func area(_ positions: [Vector2], _ triangle: [Int]) -> Double {
            let a = positions[triangle[0]], b = positions[triangle[1]], c = positions[triangle[2]]
            return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        let baseline = touched.map { area(source, $0) }

        func candidate(_ fraction: Double) -> [Vector2] {
            var result = source
            for index in [knotL, lipL] {
                let target = rotate(local[index], about: local[rootL], by: leftAngle * fraction)
                let d = target - local[index], original = source[index]
                result[index] = Vector2(x: original.x + d.x, y: original.y + d.y)
            }
            for index in [knotR, lipR] {
                let target = rotate(local[index], about: local[rootR], by: rightAngle * fraction)
                let d = target - local[index], original = source[index]
                result[index] = Vector2(x: original.x + d.x, y: original.y + d.y)
            }
            return result
        }
        func admissible(_ fraction: Double) -> Bool {
            let next = candidate(fraction)
            return zip(baseline, touched).allSatisfy { original, triangle in
                let updated = area(next, triangle)
                return original.isFinite && updated.isFinite && original * updated > 0 && abs(updated) >= 0.25 * abs(original)
            }
        }
        var fraction = 1.0
        if !admissible(fraction) {
            var low = 0.0, high = 1.0
            for _ in 0..<48 {
                let middle = (low + high) * 0.5
                if admissible(middle) { low = middle } else { high = middle }
            }
            fraction = low
        }
        return candidate(fraction)
    }
}
#endif
