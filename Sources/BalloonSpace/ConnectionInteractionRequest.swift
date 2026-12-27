import BalloonCore

/// UI requests retain scene ownership. A backend must validate and replace the old connection atomically.
struct ConnectionReconnectRequest {
    let connection: ConnectionSnapshot
    let scope: AnyObject
    let windowID: Int
    let anchor: WindowEdgeAnchor
}

struct ConnectionPointerHit {
    let connection: ConnectionSnapshot
    let scope: AnyObject?
    var projection: ConnectionHitTest.SegmentProjection?
}

/// A displayed polyline position captured at press time, with its rope material coordinate.
struct ConnectionDragRequest {
    let connection: ConnectionSnapshot
    let scope: AnyObject
    let segmentIndex: Int
    let segmentFraction: Double
    let worldPoint: Vector2

    // Nodes are material coordinates, not arc-length coordinates of the stretched rope.
    var materialPosition: Double {
        if let positions = connection.pointMaterialPositions, positions.count == connection.points.count + 2,
           segmentIndex >= 0, segmentIndex < positions.count - 1 {
            return positions[segmentIndex] * (1 - segmentFraction) + positions[segmentIndex + 1] * segmentFraction
        }
        return (Double(segmentIndex) + segmentFraction) / Double(connection.points.count + 1)
    }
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

    static func drag(_ connection: ConnectionSnapshot, scope: AnyObject, point: Vector2,
                     projection: ConnectionHitTest.SegmentProjection? = nil) -> ConnectionDragRequest? {
        guard connection.id != nil, connection.isActive, point.x.isFinite, point.y.isFinite,
              let segment = projection ?? ConnectionHitTest.nearestSegment(in: connection, to: point) else { return nil }
        return .init(connection: connection, scope: scope, segmentIndex: segment.index,
                     segmentFraction: segment.fraction, worldPoint: point)
    }
}
