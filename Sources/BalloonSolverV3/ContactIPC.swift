import Foundation
import BalloonCore

/// Kinematic wall / window obstacle for `SolverV3`.
public enum WallObstacleV3: Sendable, Equatable {
    case halfPlane(normal: SIMD2<Double>, offset: Double)
    case roundedRect(sdf: RoundedRectSDF, slack: Double = 0.0, velocity: SIMD2<Double> = .zero, previousSDF: RoundedRectSDF? = nil)
    case displayUnion(rects: [BoardRect])

    public static func floor(y: Double) -> WallObstacleV3 {
        .halfPlane(normal: SIMD2(0, 1), offset: y)
    }

    public static func ceiling(y: Double) -> WallObstacleV3 {
        .halfPlane(normal: SIMD2(0, -1), offset: -y)
    }

    public static func leftWall(x: Double) -> WallObstacleV3 {
        .halfPlane(normal: SIMD2(1, 0), offset: x)
    }

    public static func rightWall(x: Double) -> WallObstacleV3 {
        .halfPlane(normal: SIMD2(-1, 0), offset: -x)
    }

    /// Wall translational velocity in m/s (`.zero` for static display walls).
    @inline(__always)
    public var velocity: SIMD2<Double> {
        switch self {
        case let .roundedRect(_, _, vel, _): return vel
        case .halfPlane, .displayUnion: return .zero
        }
    }

    /// Returns whether this wall represents a moving window obstacle.
    @inline(__always)
    public var isMovingWindow: Bool {
        switch self {
        case let .roundedRect(_, _, vel, prevSDF):
            if prevSDF != nil { return true }
            return (vel.x * vel.x + vel.y * vel.y) > 1e-6
        case .halfPlane, .displayUnion:
            return false
        }
    }

    /// Linearly interpolates a swept window's rounded-rect frame between `previousSDF` and `sdf` at `u in [0, 1]`.
    @inline(__always)
    public func interpolated(fraction u: Double) -> WallObstacleV3 {
        switch self {
        case let .roundedRect(sdf, slack, vel, prevOpt):
            guard let prev = prevOpt else { return self }
            let t = min(max(u, 0.0), 1.0)
            let pR = prev.rect
            let cR = sdf.rect
            let rect = BoardRect(
                x: pR.x + (cR.x - pR.x) * t,
                y: pR.y + (cR.y - pR.y) * t,
                width: pR.width + (cR.width - pR.width) * t,
                height: pR.height + (cR.height - pR.height) * t
            )
            let radius = prev.cornerRadius + (sdf.cornerRadius - prev.cornerRadius) * t
            return .roundedRect(
                sdf: RoundedRectSDF(rect: rect, cornerRadius: radius),
                slack: slack,
                velocity: vel,
                previousSDF: nil
            )
        case .halfPlane, .displayUnion:
            return self
        }
    }

    /// Shifts a penetrating wall obstacle backward along its outward normal so vertices remain strictly outside (`dist >= 50 um`).
    @inline(__always)
    public func shiftedBack(by slack: Double) -> WallObstacleV3 {
        guard slack > 0.0 else { return self }
        switch self {
        case let .halfPlane(normal, offset):
            return .halfPlane(normal: normal, offset: offset - slack)
        case let .roundedRect(sdf, oldSlack, vel, prevSDF):
            return .roundedRect(sdf: sdf, slack: oldSlack + slack, velocity: vel, previousSDF: prevSDF)
        case let .displayUnion(rects):
            return .displayUnion(rects: rects.map {
                BoardRect(x: $0.x - slack, y: $0.y - slack, width: $0.width + 2.0 * slack, height: $0.height + 2.0 * slack)
            })
        }
    }

    /// Conservative AABB broadphase test: returns `false` ONLY when every point in `[minX, maxX] x [minY, maxY]`
    /// is guaranteed to have `evaluate(p).distance >= margin`.
    @inline(__always)
    public func mayOverlapAABB(minX: Double, maxX: Double, minY: Double, maxY: Double, margin: Double = 0.005) -> Bool {
        switch self {
        case let .halfPlane(normal, offset):
            let cx = normal.x >= 0.0 ? minX : maxX
            let cy = normal.y >= 0.0 ? minY : maxY
            return (cx * normal.x + cy * normal.y - offset) < margin
        case let .roundedRect(sdf, slack, _, _):
            let pad = max(0.0, margin - slack)
            let r = sdf.rect
            return maxX >= r.minX - pad && minX <= r.maxX + pad
                && maxY >= r.minY - pad && minY <= r.maxY + pad
        case let .displayUnion(rects):
            for r in rects {
                if minX >= r.minX + margin && maxX <= r.maxX - margin
                    && minY >= r.minY + margin && maxY <= r.maxY - margin {
                    return false
                }
            }
            return true
        }
    }

    @inline(__always)
    public func evaluate(_ p: SIMD2<Double>) -> (distance: Double, normal: SIMD2<Double>) {
        switch self {
        case let .halfPlane(normal, offset):
            return (p.x * normal.x + p.y * normal.y - offset, normal)
        case let .roundedRect(sdf, slack, _, _):
            let res = sdf.evaluate(Vector2(x: p.x, y: p.y))
            return (res.distance + slack, SIMD2(res.normal.x, res.normal.y))
        case let .displayUnion(rects):
            guard !rects.isEmpty else { return (1.0, SIMD2(0, 1)) }
            var bestInsideDist = -Double.infinity
            var bestInsideNormal = SIMD2<Double>(0, 1)
            var bestOutsideDist = Double.infinity
            var bestOutsideNormal = SIMD2<Double>(0, 1)
            var isInside = false
            for r in rects {
                if p.x >= r.minX && p.x <= r.maxX && p.y >= r.minY && p.y <= r.maxY {
                    isInside = true
                    let dL = p.x - r.minX
                    let dR = r.maxX - p.x
                    let dB = p.y - r.minY
                    let dT = r.maxY - p.y
                    var m = dL
                    var n = SIMD2<Double>(1, 0)
                    if dR < m { m = dR; n = SIMD2<Double>(-1, 0) }
                    if dB < m { m = dB; n = SIMD2<Double>(0, 1) }
                    if dT < m { m = dT; n = SIMD2<Double>(0, -1) }
                    if m > bestInsideDist {
                        bestInsideDist = m
                        bestInsideNormal = n
                    }
                } else if !isInside {
                    let cx = min(max(p.x, r.minX), r.maxX)
                    let cy = min(max(p.y, r.minY), r.maxY)
                    let dx = cx - p.x
                    let dy = cy - p.y
                    let d = sqrt(dx * dx + dy * dy)
                    if d < bestOutsideDist {
                        bestOutsideDist = d
                        bestOutsideNormal = d > 1e-12 ? SIMD2(dx / d, dy / d) : SIMD2(0, 1)
                    }
                }
            }
            if isInside {
                return (bestInsideDist, bestInsideNormal)
            }
            return (-bestOutsideDist, bestOutsideNormal)
        }
    }
}

/// Active 2D Point-to-Segment contact pair (kept for compatibility with diagnostics/tests).
public struct PointSegmentContact: Sendable {
    public var pointBody: Int
    public var pointVertex: Int
    public var segBody: Int
    public var segA: Int
    public var segB: Int
    public var weight: Double
    public var stiffness: Double
    public var dHat: Double
    public var isRepulsive: Bool

    public init(pointBody: Int, pointVertex: Int, segBody: Int, segA: Int, segB: Int, weight: Double, stiffness: Double, dHat: Double, isRepulsive: Bool = true) {
        self.pointBody = pointBody
        self.pointVertex = pointVertex
        self.segBody = segBody
        self.segA = segA
        self.segB = segB
        self.weight = weight
        self.stiffness = stiffness
        self.dHat = dHat
        self.isRepulsive = isRepulsive
    }
}

/// 2D point-to-segment distance, polygon containment, and segment intersection helpers.
public enum ContactIPCMath {
    /// Closest point on segment `(a, b)` to `p`, returning `(dist, t, unitNormalFromSegToP)`.
    @inline(__always)
    public static func pointToSegment(
        p: SIMD2<Double>,
        a: SIMD2<Double>,
        b: SIMD2<Double>
    ) -> (dist: Double, t: Double, normal: SIMD2<Double>) {
        let ab = b - a
        let l2 = ab.x * ab.x + ab.y * ab.y
        var t = 0.0
        if l2 > 1e-24 {
            let ap = p - a
            t = min(max((ap.x * ab.x + ap.y * ab.y) / l2, 0.0), 1.0)
        }
        let q = a + t * ab
        let diff = p - q
        let d2 = diff.x * diff.x + diff.y * diff.y
        let d = sqrt(d2)
        let n: SIMD2<Double>
        if d > 1e-12 {
            n = diff / d
        } else {
            let len = sqrt(max(l2, 1e-24))
            // Fallback outward normal (CCW segment right-hand outward = (ab.y, -ab.x))
            n = SIMD2(ab.y / len, -ab.x / len)
        }
        return (d, t, n)
    }

    /// Even-odd raycast point-in-polygon check for an outer loop `pts[start ..< start+count]`.
    @inline(__always)
    public static func isPointInsideLoop(p: SIMD2<Double>, pts: [SIMD2<Double>], start: Int, count: Int) -> Bool {
        guard count >= 3 else { return false }
        var inside = false
        var j = count - 1
        for i in 0..<count {
            let a = pts[start + i]
            let b = pts[start + j]
            if (a.y > p.y) != (b.y > p.y) {
                let xCross = (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x
                if p.x < xCross { inside = !inside }
            }
            j = i
        }
        return inside
    }

    /// Strict interior segment intersection check.
    @inline(__always)
    public static func segmentsCross(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>, _ d: SIMD2<Double>) -> Bool {
        let ab = b - a, cd = d - c, ac = c - a
        let denom = ab.x * cd.y - ab.y * cd.x
        if abs(denom) < 1e-13 { return false }
        let t = (ac.x * cd.y - ac.y * cd.x) / denom
        let u = (ac.x * ab.y - ac.y * ab.x) / denom
        return t > 1e-6 && t < (1.0 - 1e-6) && u > 1e-6 && u < (1.0 - 1e-6)
    }
}
