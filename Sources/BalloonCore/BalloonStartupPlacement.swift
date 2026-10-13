import Foundation

/// Deterministic, geometry-only placement for startup and restored balloons.
public enum BalloonStartupPlacement {
    /// Required clearance between a balloon's full AABB and a display edge, window, or occupied AABB.
    public static let clearance = 0.001

    /// Returns the normal boundary AABB after size scaling and translation of the boundary-vertex mean to zero.
    public static func assetBounds(asset: BalloonMeshAsset, sizeScale: Double) -> BoardRect {
        precondition(sizeScale.isFinite && sizeScale > 0, "sizeScale must be finite and positive")
        precondition(asset.vertexCount > 0 && asset.keyframes.standard.count >= asset.vertexCount,
                     "asset must contain all normal boundary vertices")

        let points = asset.keyframes.standard.prefix(asset.vertexCount).map { $0 * sizeScale }
        let mean = points.reduce(Vector2.zero, +) / Double(points.count)
        let first = points[0] - mean
        var minX = first.x, maxX = first.x
        var minY = first.y, maxY = first.y
        for point in points.dropFirst() {
            let centered = point - mean
            minX = min(minX, centered.x)
            maxX = max(maxX, centered.x)
            minY = min(minY, centered.y)
            maxY = max(maxY, centered.y)
        }
        return BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Finds a deterministic placement using the complete translated AABB.
    /// `occupied` is the set of existing balloon bounds that must not overlap the placement, including fallback layers.
    /// `fits` is false when no collision-free placement exists or no display can contain the bounds.
    public static func choose(bounds: BoardRect, preferred: Vector2?, layer: BalloonLayer,
                       layerIsExplicit: Bool, retreatDisabled: Bool,
                       displays: [DisplayRegion], windows: [WindowObstacle],
                       occupied: [BoardRect], index: Int)
        -> (position: Vector2, layer: BalloonLayer, fits: Bool) {
        let orderedDisplays = displays.sorted { $0.id < $1.id }

        if let preferred, preferred.x.isFinite, preferred.y.isFinite,
           isLegal(position: preferred, bounds: bounds, layer: layer,
                   displays: orderedDisplays, windows: windows, occupied: occupied) {
            return (preferred, layer, true)
        }

        if let position = findSlot(bounds: bounds, layer: layer, displays: orderedDisplays,
                                   windows: windows, occupied: occupied, index: index) {
            return (position, layer, true)
        }

        let canRetreat = layer == .normal && !layerIsExplicit && !retreatDisabled
        if canRetreat,
           let position = findSlot(bounds: bounds, layer: .behind, displays: orderedDisplays,
                                   windows: windows, occupied: occupied, index: index) {
            return (position, .behind, true)
        }

        let resultLayer: BalloonLayer = canRetreat ? .behind : layer
        return (leastOverflowPosition(bounds: bounds, displays: orderedDisplays), resultLayer, false)
    }

    private static func translated(_ bounds: BoardRect, by position: Vector2) -> BoardRect {
        BoardRect(x: bounds.x + position.x, y: bounds.y + position.y,
                  width: bounds.width, height: bounds.height)
    }

    private static func isLegal(position: Vector2, bounds: BoardRect, layer: BalloonLayer,
                                 displays: [DisplayRegion], windows: [WindowObstacle],
                                 occupied: [BoardRect]) -> Bool {
        let rect = translated(bounds, by: position)
        guard displays.contains(where: { containsWithClearance($0.frame, rect: rect) }) else { return false }
        guard !windows.contains(where: { ($0.blocksAllBalloonLayers || $0.layer == layer) && rect.expanded(by: clearance).intersects($0.frame) }) else { return false }
        return !occupied.contains(where: { rect.expanded(by: clearance).intersects($0) })
    }

    private static func containsWithClearance(_ frame: BoardRect, rect: BoardRect) -> Bool {
        rect.minX >= frame.minX + clearance && rect.maxX <= frame.maxX - clearance
            && rect.minY >= frame.minY + clearance && rect.maxY <= frame.maxY - clearance
    }

    private static func findSlot(bounds: BoardRect, layer: BalloonLayer,
                                 displays: [DisplayRegion], windows: [WindowObstacle],
                                 occupied: [BoardRect], index: Int) -> Vector2? {
        var candidates: [Vector2] = []
        for display in displays {
            guard let centers = gridCenters(bounds: bounds, in: display.frame) else { continue }
            for center in centers {
                candidates.append(Vector2(x: center.x - bounds.center.x,
                                          y: center.y - bounds.center.y))
            }
        }
        guard !candidates.isEmpty else { return nil }
        let start = positiveModulo(index, candidates.count)
        for offset in 0..<candidates.count {
            let position = candidates[(start + offset) % candidates.count]
            if isLegal(position: position, bounds: bounds, layer: layer,
                       displays: displays, windows: windows, occupied: occupied) {
                return position
            }
        }
        return nil
    }

    /// Grid starts at the clearance-aligned lower edge; successive points stay at least objectSize plus clearance apart.
    /// Each individual display rectangle is searched independently, so gaps between screens are never treated as floor.
    private static func gridCenters(bounds: BoardRect, in frame: BoardRect) -> [Vector2]? {
        let minX = frame.minX + clearance + bounds.width / 2
        let maxX = frame.maxX - clearance - bounds.width / 2
        let minY = frame.minY + clearance + bounds.height / 2
        let maxY = frame.maxY - clearance - bounds.height / 2
        guard minX <= maxX, minY <= maxY else { return nil }
        let xs = axisCenters(min: minX, max: maxX, objectSize: bounds.width)
        let ys = axisCenters(min: minY, max: maxY, objectSize: bounds.height)
        return ys.flatMap { y in xs.map { x in Vector2(x: x, y: y) } }
    }

    private static func axisCenters(min lower: Double, max upper: Double, objectSize: Double) -> [Double] {
        guard upper > lower else { return [lower] }
        let targetSpacing = max(objectSize + clearance, (upper - lower) / 24)
        guard upper - lower >= targetSpacing else { return [lower] }
        let steps = max(1, Int(floor((upper - lower) / targetSpacing)))
        return (0...steps).map { lower + (upper - lower) * Double($0) / Double(steps) }
    }

    private static func leastOverflowPosition(bounds: BoardRect, displays: [DisplayRegion]) -> Vector2 {
        guard let display = displays.min(by: {
            overflow(bounds: bounds, frame: $0.frame) < overflow(bounds: bounds, frame: $1.frame)
        }) else { return .zero }
        let frame = display.frame
        let centerX = clampedCenter(frameMin: frame.minX, frameMax: frame.maxX, size: bounds.width)
        let centerY = clampedCenter(frameMin: frame.minY, frameMax: frame.maxY, size: bounds.height)
        return Vector2(x: centerX - bounds.center.x, y: centerY - bounds.center.y)
    }

    private static func clampedCenter(frameMin: Double, frameMax: Double, size: Double) -> Double {
        let lower = frameMin + clearance + size / 2
        let upper = frameMax - clearance - size / 2
        guard lower <= upper else { return (frameMin + frameMax) / 2 }
        return min(max((frameMin + frameMax) / 2, lower), upper)
    }

    private static func overflow(bounds: BoardRect, frame: BoardRect) -> Double {
        max(0, bounds.width - (frame.width - 2 * clearance))
            + max(0, bounds.height - (frame.height - 2 * clearance))
    }

    private static func positiveModulo(_ value: Int, _ modulus: Int) -> Int {
        let remainder = value % modulus
        return remainder >= 0 ? remainder : remainder + modulus
    }
}
