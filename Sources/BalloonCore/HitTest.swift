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
        for layer in layerOrder {
            var hit: BalloonID?
            for b in balloons where b.layer == layer && contains(b, point: p) { hit = b.id }
            if let hit { return hit }
        }
        return nil
    }

    /// 矩形选框：外接盒与矩形相交且至少一个顶点落在矩形内的气球（框选只做UI，命中口径从宽）。
    public static func selection(in balloons: [BalloonSnapshot], rect: BoardRect) -> [BalloonID] {
        balloons.filter { b in
            for v in b.vertices where rect.contains(Vector2(x: Double(v.x), y: Double(v.y))) { return true }
            return false
        }.map { $0.id }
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
