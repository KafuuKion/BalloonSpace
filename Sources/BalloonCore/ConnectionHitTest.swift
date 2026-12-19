import Foundation

/// Distance to the same open polyline drawn by the renderer, including both endpoints and every visual bead.
public enum ConnectionHitTest {
    public struct SegmentProjection {
        public let index: Int
        public let fraction: Double
    }

    public static func contains(_ connection: ConnectionSnapshot, point: Vector2, tolerance: Double,
                                isPointVisible: (Vector2) -> Bool = { _ in true }) -> Bool {
        guard tolerance.isFinite, tolerance >= 0 else { return false }
        return nearestSegment(in: connection, to: point, tolerance: tolerance, isPointVisible: isPointVisible) != nil
    }

    public static func nearestSegment(in connection: ConnectionSnapshot, to point: Vector2,
                                      tolerance: Double = .infinity,
                                      isPointVisible: (Vector2) -> Bool = { _ in true }) -> SegmentProjection? {
        guard connection.isActive, tolerance >= 0, point.x.isFinite, point.y.isFinite else { return nil }
        let points = [connection.endpointA] + connection.points + [connection.endpointB]
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        var bestDistance = tolerance * tolerance
        var result: SegmentProjection?
        for index in 0..<(points.count - 1) {
            let a = points[index], b = points[index + 1]
            let start = Vector2(x: Double(a.x), y: Double(a.y))
            let end = Vector2(x: Double(b.x), y: Double(b.y))
            let delta = end - start
            let squared = delta.x * delta.x + delta.y * delta.y
            guard squared > 1e-24 else { continue } // A fully collapsed segment draws no band area.
            let offset = point - start
            let t = min(1, max(0, (offset.x * delta.x + offset.y * delta.y) / squared))
            let closest = start + delta * t
            let distance = (point - closest).lengthSquared
            guard (result == nil ? distance <= bestDistance : distance < bestDistance),
                  isPointVisible(closest) else { continue }
            bestDistance = distance
            result = SegmentProjection(index: index, fraction: t)
        }
        return result
    }
}
