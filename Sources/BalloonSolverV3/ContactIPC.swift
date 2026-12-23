import Foundation
import BalloonCore

/// Kinematic wall / window obstacle for `SolverV3`.
public enum WallObstacleV3: Sendable, Equatable {
    case halfPlane(normal: SIMD2<Double>, offset: Double)
    case roundedRect(sdf: RoundedRectSDF, slack: Double = 0.0)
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

    /// Shifts a penetrating wall obstacle backward along its outward normal so vertices remain strictly outside (`dist >= 50 um`)
    /// during IPC moving-wall homotopy iterations without blind vertex teleportation.
    @inline(__always)
    public func shiftedBack(by slack: Double) -> WallObstacleV3 {
        guard slack > 0.0 else { return self }
        switch self {
        case let .halfPlane(normal, offset):
            return .halfPlane(normal: normal, offset: offset - slack)
        case let .roundedRect(sdf, oldSlack):
            return .roundedRect(sdf: sdf, slack: oldSlack + slack)
        case let .displayUnion(rects):
            return .displayUnion(rects: rects.map {
                BoardRect(x: $0.x - slack, y: $0.y - slack, width: $0.width + 2.0 * slack, height: $0.height + 2.0 * slack)
            })
        }
    }

    @inline(__always)
    public func evaluate(_ p: SIMD2<Double>) -> (distance: Double, normal: SIMD2<Double>) {
        switch self {
        case let .halfPlane(normal, offset):
            return (p.x * normal.x + p.y * normal.y - offset, normal)
        case let .roundedRect(sdf, slack):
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

/// Active 2D Point-to-Segment IPC contact pair (used for both balloon-balloon and self-contact).
public struct PointSegmentContact: Sendable {
    public var pointBody: Int
    public var pointVertex: Int
    public var segBody: Int
    public var segA: Int
    public var segB: Int
    public var weight: Double        // dual arc-length weight l_bar / 0.002 m
    public var stiffness: Double     // k_contact * weight
    public var dHat: Double
    public var isRepulsive: Bool     // false for internal knot CCD/crossing guard pairs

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

/// Arc-length weighted 2D IPC C2 log-barrier math + exact 2D CCD line-search filter.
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

    /// Accumulates C2 IPC barrier energy, 6-DOF analytical gradient, and stores Gauss-Newton diagonal curvature
    /// for matrix-free PCG (`H_contact * v`).
    @inline(__always)
    public static func evalPointSegmentIPC(
        p: SIMD2<Double>,
        a: SIMD2<Double>,
        b: SIMD2<Double>,
        dHat: Double,
        stiffness: Double
    ) -> (energy: Double, gp: SIMD2<Double>, ga: SIMD2<Double>, gb: SIMD2<Double>, hpp: Double, t: Double, normal: SIMD2<Double>)? {
        let (d, t, n) = pointToSegment(p: p, a: a, b: b)
        if d >= dHat { return nil }
        let da = max(d, 1e-9)
        let logR = log(da / dHat)
        let diff = da - dHat
        let e = -stiffness * diff * diff * logR
        let bp = -stiffness * (2.0 * diff * logR + (diff * diff) / da)
        let bpp = max(-stiffness * (2.0 * logR + 4.0 * diff / da - (diff * diff) / (da * da)), 0.0)

        let gp = bp * n
        let ga = (-(1.0 - t) * bp) * n
        let gb = (-t * bp) * n
        return (e, gp, ga, gb, bpp, t, n)
    }

    /// Exact 2D continuous collision detection TOI for point `p` moving by `dp` against segment `(a, b)` moving by `(da, db)`.
    /// Returns first time of impact `tau in [0, 1]` or `nil` if no collision.
    @inline(__always)
    public static func ccdPointSegmentTOI(
        p: SIMD2<Double>, dp: SIMD2<Double>,
        a: SIMD2<Double>, da: SIMD2<Double>,
        b: SIMD2<Double>, db: SIMD2<Double>,
        margin: Double = 0.0
    ) -> Double? {
        // Solve det(a(t) - p(t), b(t) - a(t)) = 0 -> quadratic c2 t^2 + c1 t + c0 = 0
        let u0 = a - p
        let du = da - dp
        let v0 = b - a
        let dv = db - da

        let c2 = du.x * dv.y - du.y * dv.x
        let c1 = (u0.x * dv.y - u0.y * dv.x) + (du.x * v0.y - du.y * v0.x)
        let c0 = u0.x * v0.y - u0.y * v0.x

        var roots: (Double?, Double?) = (nil, nil)
        if abs(c2) < 1e-14 {
            if abs(c1) > 1e-14 {
                let t = -c0 / c1
                if t >= 0.0 && t <= 1.0 { roots.0 = t }
            }
        } else {
            let disc = c1 * c1 - 4.0 * c2 * c0
            if disc >= 0.0 {
                let sd = sqrt(disc)
                let t1 = (-c1 - sd) / (2.0 * c2)
                let t2 = (-c1 + sd) / (2.0 * c2)
                if t1 >= 0.0 && t1 <= 1.0 { roots.0 = t1 }
                if t2 >= 0.0 && t2 <= 1.0 { roots.1 = t2 }
            }
        }

        var best: Double? = nil
        for cand in [roots.0, roots.1] {
            guard let t = cand else { continue }
            let pt = p + t * dp
            let at = a + t * da
            let bt = b + t * db
            let ab = bt - at
            let l2 = ab.x * ab.x + ab.y * ab.y
            let proj = l2 > 1e-24 ? ((pt - at).x * ab.x + (pt - at).y * ab.y) / l2 : 0.0
            if proj >= -0.02 && proj <= 1.02 {
                // Confirm actually closing at `t`
                let (_, _, n0) = pointToSegment(p: p, a: a, b: b)
                let relV = dp - ((1.0 - min(max(proj, 0), 1)) * da + min(max(proj, 0), 1) * db)
                if relV.x * n0.x + relV.y * n0.y < -margin {
                    if best == nil || t < best! { best = t }
                }
            }
        }
        return best
    }
}
