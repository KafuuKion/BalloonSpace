import Foundation

/// Distance to the same open polyline drawn by the renderer, including both endpoints and every visual bead.
public enum ConnectionHitTest {
    public static func contains(_ connection: ConnectionSnapshot, point: Vector2, tolerance: Double,
                                isPointVisible: (Vector2) -> Bool = { _ in true }) -> Bool {
        guard connection.isActive, tolerance.isFinite, tolerance >= 0,
              point.x.isFinite, point.y.isFinite else { return false }
        let points = [connection.endpointA] + connection.points + [connection.endpointB]
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return false }
        let limit = tolerance * tolerance
        for (a, b) in zip(points, points.dropFirst()) {
            let start = Vector2(x: Double(a.x), y: Double(a.y))
            let end = Vector2(x: Double(b.x), y: Double(b.y))
            let delta = end - start
            let squared = delta.x * delta.x + delta.y * delta.y
            guard squared > 1e-24 else { continue } // A fully collapsed segment draws no band area.
            let offset = point - start
            let t = min(1, max(0, (offset.x * delta.x + offset.y * delta.y) / squared))
            let closest = start + delta * t
            guard isPointVisible(closest) else { continue }
            let difference = point - closest
            if difference.x * difference.x + difference.y * difference.y <= limit { return true }
        }
        return false
    }
}
