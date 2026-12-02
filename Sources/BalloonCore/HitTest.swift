import Foundation

/// 命中测试（P4交互）：按`BalloonSnapshot.vertices`判断世界坐标点落在哪只气球上，以及矩形选框选中哪些气球。
/// 放在`BalloonCore`里是为了能在无GUI环境下单测；UI层只做事件分发。
public enum BalloonHitTest {
    /// 层级的绘制与命中顺序：前方在最上，其次普通层，最后后方层。
    public static let layerOrder: [BalloonLayer] = [.front, .normal, .behind]

    /// 点是否在气球内部（多环：外环内且不在任一孔环内）。
    public static func contains(_ balloon: BalloonSnapshot, point p: SIMD2<Float>) -> Bool {
        let loops = balloon.loops
        guard let outer = loops.first else { return false }
        if !pointInPolygon(balloon.vertices, range: outer, point: p) { return false }
        for hole in loops.dropFirst() where pointInPolygon(balloon.vertices, range: hole, point: p) {
            return false
        }
        return true
    }

    /// 命中最上面的一只：先按层级（前方 → 普通 → 后方），同层里取快照中靠后的（后画的在上）。
    public static func topmost(in balloons: [BalloonSnapshot], point p: SIMD2<Float>) -> BalloonID? {
        topmostBalloon(in: balloons, point: p)?.id
    }

    /// Find the drawn topmost hit without visiting other surfaces unnecessarily.
    public static func topmostBalloon(in balloons: [BalloonSnapshot], point p: SIMD2<Float>,
                                     isVisible: (BalloonSnapshot) -> Bool = { _ in true }) -> BalloonSnapshot? {
        for layer in layerOrder {
            for balloon in balloons.reversed()
                where balloon.layer == layer && contains(balloon, point: p) && isVisible(balloon) {
                return balloon
            }
        }
        return nil
    }

    /// 相交的球皮参与框选。轮廓边可穿过选框，选框也可完全落在球皮内。
    public static func selection(in balloons: [BalloonSnapshot], rect: BoardRect,
                                 uncoveredBehind: [BoardRect]? = nil,
                                 surfaceFrame: ((BalloonSnapshot) -> BoardRect?)? = nil) -> [BalloonID] {
        balloons.filter { balloon in
            let frame: BoardRect?
            if let surfaceFrame {
                guard let drawn = surfaceFrame(balloon) else { return false }
                frame = drawn
            } else { frame = nil }
            func overlapsVisible(_ selection: BoardRect) -> Bool {
                guard let frame else { return overlaps(balloon, rect: selection) }
                let x = max(frame.minX, selection.minX), y = max(frame.minY, selection.minY)
                let width = min(frame.maxX, selection.maxX) - x
                let height = min(frame.maxY, selection.maxY) - y
                guard width >= 0, height >= 0 else { return false }
                return overlaps(balloon, rect: BoardRect(x: x, y: y, width: width, height: height))
            }
            if balloon.layer == .behind, let uncoveredBehind {
                return uncoveredBehind.contains(where: overlapsVisible)
            }
            return overlapsVisible(rect)
        }.map(\.id)
    }

    private static func overlaps(_ balloon: BalloonSnapshot, rect: BoardRect) -> Bool {
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity
        for vertex in balloon.vertices {
            let x = Double(vertex.x), y = Double(vertex.y)
            if rect.contains(Vector2(x: x, y: y)) { return true }
            minX = min(minX, x)
            maxX = max(maxX, x)
            minY = min(minY, y)
            maxY = max(maxY, y)
        }
        // A straight horizontal or vertical drag is a zero-width/height box; it still selects
        // where it crosses an outline. Center and segment tests handle degenerate extents.
        guard rect.width >= 0, rect.height >= 0,
              minX <= rect.maxX, maxX >= rect.minX,
              minY <= rect.maxY, maxY >= rect.minY else { return false }

        let center = rect.center
        if contains(balloon, point: SIMD2(Float(center.x), Float(center.y))) { return true }
        for loop in balloon.loops where loop.count >= 3 {
            var previous = balloon.vertices[loop.upperBound - 1]
            for index in loop {
                let next = balloon.vertices[index]
                if segmentIntersects(previous, next, rect: rect) { return true }
                previous = next
            }
        }
        return false
    }

    private static func segmentIntersects(_ a: SIMD2<Float>, _ b: SIMD2<Float>, rect: BoardRect) -> Bool {
        // The accepted parameter interval must overlap the rectangle on both axes.
        var start = 0.0, end = 1.0
        func clip(_ a: Double, _ b: Double, lower: Double, upper: Double) -> Bool {
            if max(a, b) < lower || min(a, b) > upper { return false }
            if a == b { return true }
            let first = (lower - a) / (b - a), last = (upper - a) / (b - a)
            start = max(start, min(first, last))
            end = min(end, max(first, last))
            return start <= end
        }
        return clip(Double(a.x), Double(b.x), lower: rect.minX, upper: rect.maxX)
            && clip(Double(a.y), Double(b.y), lower: rect.minY, upper: rect.maxY)
    }

    /// 射线法。`range`为顶点数组里的一段（一个环）。
    static func pointInPolygon(_ vertices: [SIMD2<Float>], range: Range<Int>, point p: SIMD2<Float>) -> Bool {
        var inside = false
        let count = range.count
        guard count >= 3 else { return false }
        var j = range.upperBound - 1
        for i in range {
            let a = vertices[i], b = vertices[j]
            if (a.y > p.y) != (b.y > p.y) {
                let t = (p.y - a.y) / (b.y - a.y)
                if p.x < a.x + t * (b.x - a.x) { inside.toggle() }
            }
            j = i
        }
        return inside
    }
}

public extension BalloonSnapshot {
    /// 各环在`vertices`里的范围（外环在前，孔环在后）。快照没带环信息时按单环处理。
    var loops: [Range<Int>] {
        guard !loopSizes.isEmpty else { return [0..<vertices.count] }
        var out: [Range<Int>] = []
        var start = 0
        for size in loopSizes where size > 0 {
            let end = min(start + size, vertices.count)
            if end > start { out.append(start..<end) }
            start = end
        }
        return out.isEmpty ? [0..<vertices.count] : out
    }
}
