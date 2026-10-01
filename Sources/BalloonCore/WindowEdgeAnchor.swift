import Foundation

/// The order also defines nearest-edge ties, including rectangle corners.
public enum WindowEdge: String, Codable, CaseIterable, Hashable, Sendable {
    case left, right, bottom, top
}

/// Fixed window edge and normalized position: vertical edges run bottom to top, horizontal edges left to right.
public struct WindowEdgeAnchor: Equatable, Hashable, Codable, Sendable {
    public let edge: WindowEdge
    public let t: Double

    public init(edge: WindowEdge, t: Double) {
        self.edge = edge
        self.t = t
    }

    public var isValid: Bool { t.isFinite && (0...1).contains(t) }

    private static func valid(_ r: BoardRect) -> Bool {
        r.x.isFinite && r.y.isFinite && r.width.isFinite && r.height.isFinite
            && r.width > 0 && r.height > 0 && r.maxX.isFinite && r.maxY.isFinite
    }

    public func point(in r: BoardRect) -> Vector2? {
        guard isValid, Self.valid(r) else { return nil }
        switch edge {
        case .left: return Vector2(x: r.minX, y: r.minY + t * r.height)
        case .right: return Vector2(x: r.maxX, y: r.minY + t * r.height)
        case .bottom: return Vector2(x: r.minX + t * r.width, y: r.minY)
        case .top: return Vector2(x: r.minX + t * r.width, y: r.maxY)
        }
    }

    public static func nearest(to p: Vector2, in r: BoardRect) -> WindowEdgeAnchor? {
        guard p.x.isFinite, p.y.isFinite, valid(r) else { return nil }
        let x = min(max(p.x, r.minX), r.maxX)
        let y = min(max(p.y, r.minY), r.maxY)
        let verticalT = ((y - r.minY) / r.height).clamped(to: 0...1)
        let horizontalT = ((x - r.minX) / r.width).clamped(to: 0...1)
        let candidates: [(WindowEdge, Double, Vector2)] = [
            (.left, verticalT, Vector2(x: r.minX, y: y)),
            (.right, verticalT, Vector2(x: r.maxX, y: y)),
            (.bottom, horizontalT, Vector2(x: x, y: r.minY)),
            (.top, horizontalT, Vector2(x: x, y: r.maxY))
        ]
        var best = candidates[0]
        var distance = hypot(p.x - best.2.x, p.y - best.2.y)
        for candidate in candidates.dropFirst() {
            let next = hypot(p.x - candidate.2.x, p.y - candidate.2.y)
            if next < distance { best = candidate; distance = next }
        }
        return WindowEdgeAnchor(edge: best.0, t: best.1)
    }
}
