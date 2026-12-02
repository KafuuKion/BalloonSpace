import BalloonCore

/// UI requests retain scene ownership. A backend must validate and replace the old connection atomically.
struct ConnectionReconnectRequest {
    let connection: ConnectionSnapshot
    let scope: AnyObject
    let windowID: Int
    let anchor: WindowEdgeAnchor
}

/// A displayed polyline position captured at press time. The backend must map it to its actual rope material.
struct ConnectionDragRequest {
    let connection: ConnectionSnapshot
    let scope: AnyObject
    let segmentIndex: Int
    let segmentFraction: Double
    let worldPoint: Vector2
}

enum ConnectionInteractionRequest {
    static func connectPair(_ ids: [BalloonID], in snapshot: WorldSnapshot?) -> WorldCommand? {
        guard ids.count == 2, ids[0] != ids[1], let snapshot else { return nil }
        let (a, b) = (ids[0], ids[1])
        guard !snapshot.connections.contains(where: {
            $0.kind == .rubberBandBalloon &&
                (($0.balloonA == a && $0.balloonB == b) || ($0.balloonA == b && $0.balloonB == a))
        }) else { return nil }
        return .connect(idA: a, idB: b)
    }

    static func isWindowEndpoint(_ connection: ConnectionSnapshot, point: Vector2, tolerance: Double) -> Bool {
        guard connection.kind == .rubberBandWindow, connection.windowID != nil,
              point.x.isFinite, point.y.isFinite, tolerance.isFinite, tolerance >= 0 else { return false }
        let endpoint = Vector2(x: Double(connection.endpointB.x), y: Double(connection.endpointB.y))
        return endpoint.distance(to: point) <= tolerance
    }

    static func drag(_ connection: ConnectionSnapshot, scope: AnyObject, point: Vector2) -> ConnectionDragRequest? {
        guard connection.id != nil, connection.isActive, point.x.isFinite, point.y.isFinite else { return nil }
        let points = [connection.endpointA] + connection.points + [connection.endpointB]
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        var best: (index: Int, fraction: Double, distance: Double)?
        for index in 0..<(points.count - 1) {
            let a = Vector2(x: Double(points[index].x), y: Double(points[index].y))
            let b = Vector2(x: Double(points[index + 1].x), y: Double(points[index + 1].y))
            let delta = b - a
            let squared = delta.x * delta.x + delta.y * delta.y
            guard squared > 1e-24 else { continue }
            let offset = point - a
            let fraction = min(1, max(0, (offset.x * delta.x + offset.y * delta.y) / squared))
            let distance = (a + delta * fraction).distance(to: point)
            if best == nil || distance < best!.distance { best = (index, fraction, distance) }
        }
        guard let best else { return nil }
        return .init(connection: connection, scope: scope, segmentIndex: best.index,
                     segmentFraction: best.fraction, worldPoint: point)
    }
}
