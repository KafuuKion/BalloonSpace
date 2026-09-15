import Foundation
import BalloonCore

/// 轮廓重采样（设计5.9第2步）：按弧长重采样到N点，高曲率处加密；基点落在两个顶点正中（使唇顶点对明确）。
public enum Resampler {
    /// 闭合折线的总长与累计长。
    static func cumulativeLengths(_ pts: [Vector2]) -> [Double] {
        var acc = [0.0]
        for i in 0..<pts.count {
            let j = (i + 1) % pts.count
            acc.append(acc[i] + pts[i].distance(to: pts[j]))
        }
        return acc
    }

    /// 在闭合折线上按弧长参数取点。
    static func point(on pts: [Vector2], cumulative acc: [Double], at s: Double) -> Vector2 {
        let total = acc[acc.count - 1]
        var t = s.truncatingRemainder(dividingBy: total)
        if t < 0 { t += total }
        var lo = 0, hi = acc.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if acc[mid] <= t { lo = mid } else { hi = mid }
        }
        let a = pts[lo % pts.count], b = pts[(lo + 1) % pts.count]
        let seg = acc[lo + 1] - acc[lo]
        let f = seg > 1e-18 ? (t - acc[lo]) / seg : 0
        return a + (b - a) * f
    }

    /// 转角绝对值（弧度）作为曲率权重的离散近似。
    static func turningAngles(_ pts: [Vector2]) -> [Double] {
        let n = pts.count
        return (0..<n).map { i in
            let a = pts[(i - 1 + n) % n], b = pts[i], c = pts[(i + 1) % n]
            let u = (b - a).normalized(or: Vector2(x: 1, y: 0)), v = (c - b).normalized(or: Vector2(x: 1, y: 0))
            return abs(atan2(u.cross(v), u.dot(v)))
        }
    }

    /// 重采样闭合轮廓。
    /// - Parameters:
    ///   - count: 目标顶点数。
    ///   - anchor: 弧长起点参考（气嘴基点）；重采样使该点位于顶点0与顶点count-1的正中，即第一个顶点在基点之后半个间距处。
    ///   - curvatureBoost: 曲率加密强度（0为纯弧长均匀），默认0.5。
    public static func resample(_ pts: [Vector2], count: Int, anchor: Vector2? = nil, curvatureBoost: Double = 0.5,
                                anchorSpan: Double? = nil) -> [Vector2] {
        precondition(count >= 8 && pts.count >= 3)
        // 先密采样得到折线的密度权重曲线
        let dense = max(count * 8, 512)
        let acc = cumulativeLengths(pts)
        let total = acc[acc.count - 1]
        var anchorS = 0.0
        if let anchor {
            var best = Double.infinity
            for k in 0..<dense {
                let s = total * Double(k) / Double(dense)
                let d = point(on: pts, cumulative: acc, at: s).distance(to: anchor)
                if d < best { best = d; anchorS = s }
            }
        }
        var densePts: [Vector2] = []
        densePts.reserveCapacity(dense)
        for k in 0..<dense {
            densePts.append(point(on: pts, cumulative: acc, at: anchorS + total * Double(k) / Double(dense)))
        }
        let angles = turningAngles(densePts)
        // 密度 = 1 + boost·(平滑后的转角/均值)
        var smooth = angles
        for _ in 0..<3 {
            var next = smooth
            for i in 0..<dense { next[i] = (smooth[(i - 1 + dense) % dense] + smooth[i] + smooth[(i + 1) % dense]) / 3 }
            smooth = next
        }
        let meanAngle = max(smooth.reduce(0, +) / Double(dense), 1e-9)
        var weight = [Double](repeating: 0, count: dense)
        for i in 0..<dense { weight[i] = 1.0 + curvatureBoost * min(smooth[i] / meanAngle, 4.0) }
        // 基点两侧加密：让基点±span内的顶点间距约为span/2.5，使该区间恰好容纳5条边（6个气嘴顶点）
        if let span = anchorSpan, span > 0, anchor != nil {
            let baseSpacing = total / Double(count)
            let factor = max(1.0, baseSpacing / (span / 2.5))
            for i in 0..<dense {
                let arc = total * Double(i) / Double(dense)
                let dist = min(arc, total - arc)  // 到基点（arc=0）的环上距离
                if dist <= span { weight[i] *= factor }
            }
        }
        // 加权累计
        var wacc = [0.0]
        for i in 0..<dense { wacc.append(wacc[i] + weight[i] * (total / Double(dense))) }
        let wtotal = wacc[dense]
        // 取count个点：加权弧长从半个间距开始，使基点落在两顶点正中
        var out: [Vector2] = []
        out.reserveCapacity(count)
        for k in 0..<count {
            let target = wtotal * (Double(k) + 0.5) / Double(count)
            var lo = 0, hi = dense
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if wacc[mid] <= target { lo = mid } else { hi = mid }
            }
            let f = (target - wacc[lo]) / max(wacc[lo + 1] - wacc[lo], 1e-18)
            let s = anchorS + total * (Double(lo) + f) / Double(dense)
            out.append(point(on: pts, cumulative: acc, at: s))
        }
        return out
    }

    /// 判断折线是否逆时针；不是则反转。
    public static func makeCounterClockwise(_ pts: [Vector2]) -> [Vector2] {
        PolygonMath.signedArea(pts) >= 0 ? pts : Array(pts.reversed())
    }

    public static func makeClockwise(_ pts: [Vector2]) -> [Vector2] {
        PolygonMath.signedArea(pts) <= 0 ? pts : Array(pts.reversed())
    }
}
