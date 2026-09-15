import Foundation

public extension Vector2 {
    static func += (lhs: inout Vector2, rhs: Vector2) { lhs = lhs + rhs }
    static func -= (lhs: inout Vector2, rhs: Vector2) { lhs = lhs - rhs }
    static func *= (lhs: inout Vector2, rhs: Double) { lhs = lhs * rhs }
    static func * (lhs: Double, rhs: Vector2) -> Vector2 { rhs * lhs }
    static prefix func - (v: Vector2) -> Vector2 { Vector2(x: -v.x, y: -v.y) }

    var lengthSquared: Double { x * x + y * y }

    /// 逆时针旋转90度。
    var perpendicular: Vector2 { Vector2(x: -y, y: x) }

    func distance(to other: Vector2) -> Double { (self - other).length }

    /// 2D叉积（z分量）。
    func cross(_ other: Vector2) -> Double { x * other.y - y * other.x }
}

/// 整数取模，结果落在[0, n)。
@inlinable
public func positiveModulo(_ a: Int, _ n: Int) -> Int {
    let r = a % n
    return r < 0 ? r + n : r
}

public enum PolygonMath {
    /// 鞋带公式带符号面积，逆时针为正。
    public static func signedArea(_ points: [Vector2]) -> Double {
        var a = 0.0
        let n = points.count
        if n < 3 { return 0 }
        for i in 0..<n {
            let p = points[i]
            let q = points[(i + 1) % n]
            a += p.x * q.y - q.x * p.y
        }
        return 0.5 * a
    }

    /// 由顶点索引选取子多边形的带符号面积。
    public static func signedArea(of positions: [Vector2], indices: [Int]) -> Double {
        var a = 0.0
        let n = indices.count
        if n < 3 { return 0 }
        for k in 0..<n {
            let p = positions[indices[k]]
            let q = positions[indices[(k + 1) % n]]
            a += p.x * q.y - q.x * p.y
        }
        return 0.5 * a
    }

    /// 多边形在高度坐标`level`以下的面积（Sutherland-Hodgman单半平面裁剪后鞋带公式）。`heights`为各顶点的高度坐标。
    public static func areaBelow(_ points: [Vector2], heights: [Double], level: Double) -> Double {
        let n = points.count
        if n < 3 { return 0 }
        var clipped: [Vector2] = []
        clipped.reserveCapacity(n + 4)
        for i in 0..<n {
            let j = (i + 1) % n
            let hi = heights[i], hj = heights[j]
            let insideI = hi <= level, insideJ = hj <= level
            if insideI { clipped.append(points[i]) }
            if insideI != insideJ {
                let t = (level - hi) / (hj - hi)
                clipped.append(points[i] + (points[j] - points[i]) * t)
            }
        }
        return abs(signedArea(clipped))
    }

    /// 点到线段最近点。
    public static func closestPoint(on a: Vector2, _ b: Vector2, to p: Vector2) -> Vector2 {
        let ab = b - a
        let l2 = ab.lengthSquared
        if l2 < 1e-24 { return a }
        let t = max(0.0, min(1.0, (p - a).dot(ab) / l2))
        return a + ab * t
    }
}

/// 圆角矩形符号距离（外部为正）。窗口障碍物用它做接触。
public struct RoundedRectSDF: Equatable, Sendable {
    public var rect: BoardRect
    public var cornerRadius: Double

    public init(rect: BoardRect, cornerRadius: Double) {
        self.rect = rect
        self.cornerRadius = max(0.0, min(cornerRadius, min(rect.width, rect.height) / 2.0))
    }

    /// 返回（符号距离，外法向）。矩形内部时法向指向最近的边界方向。
    public func evaluate(_ p: Vector2) -> (distance: Double, normal: Vector2) {
        let cx = rect.x + rect.width / 2.0
        let cy = rect.y + rect.height / 2.0
        let hx = rect.width / 2.0 - cornerRadius
        let hy = rect.height / 2.0 - cornerRadius
        let dx = p.x - cx
        let dy = p.y - cy
        let qx = abs(dx) - hx
        let qy = abs(dy) - hy
        let sx: Double = dx >= 0 ? 1 : -1
        let sy: Double = dy >= 0 ? 1 : -1
        if qx > 0 || qy > 0 {
            // 在圆角矩形核心之外：到核心矩形的距离减去圆角半径
            let ox = max(qx, 0.0)
            let oy = max(qy, 0.0)
            let d = (ox * ox + oy * oy).squareRoot()
            if d > 1e-12 {
                return (d - cornerRadius, Vector2(x: sx * ox / d, y: sy * oy / d))
            }
            // 角点上
            return (-cornerRadius, Vector2(x: sx * 0.7071067811865476, y: sy * 0.7071067811865476))
        }
        // 核心矩形内部：距最近边
        let inner = max(qx, qy)  // 负值
        if qx > qy {
            return (inner - cornerRadius, Vector2(x: sx, y: 0))
        }
        return (inner - cornerRadius, Vector2(x: 0, y: sy))
    }
}
