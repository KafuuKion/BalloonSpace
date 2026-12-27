import Foundation
import simd
import BalloonCore

/// Lightweight 10-node (8 intermediate nodes) XPBD rope chain for `SolverV3RuntimeWorld`.
/// Supports gravity sag, midpoint pointer dragging, and smooth wrapping around `WindowObstacle` rounded rects,
/// feeding exact bent endpoint tension directions back to connected balloons and live spline points to Metal.
public final class V3RopeChain {
    public static let intermediateCount = 8
    public static let nodeCount = intermediateCount + 2
    public private(set) var positions: [SIMD2<Double>]
    public private(set) var velocities: [SIMD2<Double>]

    fileprivate struct RoutePoint {
        var point: SIMD2<Double>
        var material: Double
    }

    private var routedPoints: [RoutePoint]?
    private var lastWindows: [WindowObstacle] = []

    public init(from a: SIMD2<Double>, to b: SIMD2<Double>) {
        var pts = [SIMD2<Double>](repeating: .zero, count: Self.nodeCount)
        let denom = Double(Self.nodeCount - 1)
        for i in 0..<Self.nodeCount {
            let t = Double(i) / denom
            pts[i] = a * (1.0 - t) + b * t
        }
        self.positions = pts
        self.velocities = [SIMD2<Double>](repeating: .zero, count: Self.nodeCount)
    }

    public func translate(by delta: SIMD2<Double>) {
        for i in 0..<positions.count { positions[i] += delta }
        clearRoute()
    }

    /// Rebase intermediate nodes smoothly when endpoints jump (e.g. after window disappearance or display remap).
    public func rebase(from a: SIMD2<Double>, to b: SIMD2<Double>) {
        let dA = a - positions[0]
        let dB = b - positions[positions.count - 1]
        let denom = Double(positions.count - 1)
        for i in 1..<(positions.count - 1) {
            let t = Double(i) / denom
            positions[i] += dA * (1.0 - t) + dB * t
        }
        positions[0] = a
        positions[positions.count - 1] = b
        clearRoute()
    }

    /// Advances the chain one frame with window wrapping and optional midpoint pointer drag.
    /// Returns the total routed arc length and the tangent unit vectors at endpoint A (outward along chain)
    /// and endpoint B (inward from B toward chain).
    @discardableResult
    public func step(
        endpointA: SIMD2<Double>,
        endpointB: SIMD2<Double>,
        restLength: Double,
        gravityY: Double,
        dt: Double,
        windows: [WindowObstacle],
        gripMaterialS: Double? = nil,
        gripTarget: SIMD2<Double>? = nil
    ) -> (routedLength: Double, dirFromA: SIMD2<Double>, dirFromB: SIMD2<Double>) {
        let n = positions.count
        let last = n - 1
        let safeDt = max(dt, 1.0 / 240.0)
        let damp = pow(0.08, safeDt)
        let prev = positions

        // Predict intermediate nodes under gentle gravity + damping
        positions[0] = endpointA
        positions[last] = endpointB
        for i in 1..<last {
            positions[i] += velocities[i] * (safeDt * damp) + SIMD2<Double>(0.0, -gravityY * 0.35 * safeDt * safeDt)
        }

        let segCount = Double(last)
        let segRest = max(0.002, restLength / segCount)

        // Precompute grip node interpolation weights if midpoint drag is active
        var gripIdx0 = -1
        var gripIdx1 = -1
        var gripAlpha = 0.0
        if let s = gripMaterialS, gripTarget != nil {
            let clamped = min(max(s, 0.05), 0.95) * segCount
            gripIdx0 = max(1, min(last - 1, Int(floor(clamped))))
            gripIdx1 = max(1, min(last - 1, gripIdx0 + 1))
            gripAlpha = clamped - floor(clamped)
        }

        // XPBD distance + bending + window SDF wrapping + midpoint grip projection
        let iters = 10
        for _ in 0..<iters {
            positions[0] = endpointA
            positions[last] = endpointB

            // 1. Midpoint pointer grip
            if let target = gripTarget, gripIdx0 >= 1 {
                if gripIdx0 == gripIdx1 {
                    positions[gripIdx0] += (target - positions[gripIdx0]) * 0.72
                } else {
                    let cur = positions[gripIdx0] * (1.0 - gripAlpha) + positions[gripIdx1] * gripAlpha
                    let err = target - cur
                    let w0 = 1.0 - gripAlpha
                    let w1 = gripAlpha
                    let denom = max(w0 * w0 + w1 * w1, 1e-6)
                    positions[gripIdx0] += err * (0.72 * w0 / denom)
                    positions[gripIdx1] += err * (0.72 * w1 / denom)
                }
            }

            // 2. Stretch-only distance constraints along chain (rubber band goes slack below restLength, taut above)
            for i in 0..<last {
                let d = positions[i + 1] - positions[i]
                let len = simd_length(d)
                guard len > 1e-8 else { continue }
                if len > segRest {
                    let corr = ((len - segRest) / len) * d
                    let w0: Double = (i == 0) ? 0.0 : 1.0
                    let w1: Double = (i + 1 == last) ? 0.0 : 1.0
                    let wSum = w0 + w1
                    if wSum > 0.0 {
                        positions[i] += corr * (w0 / wSum)
                        positions[i + 1] -= corr * (w1 / wSum)
                    }
                }
            }

            // 3. Light bending fairing to keep slack / wrapped curves visually smooth
            for i in 1..<last {
                let mid = 0.5 * (positions[i - 1] + positions[i + 1])
                positions[i] += (mid - positions[i]) * 0.06
            }

            // 4. Rounded-rect window wrapping (push intermediate nodes strictly outside window borders)
            if !windows.isEmpty {
                for i in 1..<last {
                    var p = positions[i]
                    for w in windows {
                        let r = w.frame
                        let pad = 0.004
                        if p.x < r.minX - pad || p.x > r.maxX + pad || p.y < r.minY - pad || p.y > r.maxY + pad {
                            continue
                        }
                        let res = w.sdf.evaluate(Vector2(x: p.x, y: p.y))
                        if res.distance < 0.002 {
                            let push = 0.002 - res.distance
                            p += SIMD2<Double>(res.normal.x * push, res.normal.y * push)
                        }
                    }
                    positions[i] = p
                }
            }
        }

        // Reconstruct finite intermediate velocities (clamped to prevent whip spikes)
        let invDt = 1.0 / safeDt
        for i in 1..<last {
            var v = (positions[i] - prev[i]) * invDt
            let spd = simd_length(v)
            if !spd.isFinite {
                v = .zero
            } else if spd > 4.0 {
                v *= 4.0 / spd
            }
            velocities[i] = v
        }
        velocities[0] = .zero
        velocities[last] = .zero

        lastWindows = windows
        routedPoints = windows.isEmpty ? nil : Self.route(positions, windows: windows)
        if let route = routedPoints {
            // Transfer the bend to the adjacent nodes without injecting a velocity spike.
            // Assign each contact to its closest material node, keeping the endpoints pinned.
            for i in 1..<last {
                let index = Double(i)
                if let contact = route.lazy.filter({
                    $0.material.rounded() == index && $0.material != index
                }).min(by: { abs($0.material - index) < abs($1.material - index) }) {
                    positions[i] = contact.point
                }
            }
            routedPoints = Self.route(positions, windows: windows)
        }

        // Compute total routed length & bent endpoint directions
        var totalLen = 0.0
        let dA: SIMD2<Double>
        let dB: SIMD2<Double>
        if let route = routedPoints {
            for i in 1..<route.count {
                totalLen += simd_length(route[i].point - route[i - 1].point)
            }
            dA = route.dropFirst().first { simd_length_squared($0.point - endpointA) > 1e-16 }?.point ?? endpointA
            dB = route.dropLast().reversed().first { simd_length_squared($0.point - endpointB) > 1e-16 }?.point ?? endpointB
        } else {
            for i in 0..<last {
                totalLen += simd_length(positions[i + 1] - positions[i])
            }
            dA = positions[1]
            dB = positions[last - 1]
        }
        let tangentA = dA - endpointA
        let lA = simd_length(tangentA)
        let dirFromA = lA > 1e-8 ? (tangentA / lA) : {
            let fallback = endpointB - endpointA
            let fl = simd_length(fallback)
            return fl > 1e-8 ? (fallback / fl) : .zero
        }()
        let tangentB = dB - endpointB
        let lB = simd_length(tangentB)
        let dirFromB = lB > 1e-8 ? (tangentB / lB) : -dirFromA
        return (totalLen, dirFromA, dirFromB)
    }

    public var intermediateSnapshotPoints: [SIMD2<Float>] {
        snapshotRoute(from: positions[0], to: positions[positions.count - 1]).points
    }

    func snapshotRoute(from a: SIMD2<Double>, to b: SIMD2<Double>) -> (points: [SIMD2<Float>], materials: [Double]?) {
        let last = positions.count - 1
        var route = routedPoints
        let firstInterior = route?[1].point ?? positions[1]
        let lastInterior = route.map { $0[$0.count - 2].point } ?? positions[last - 1]
        if (a != positions[0] && Self.blocker(a, firstInterior, windows: lastWindows) != nil) ||
            (b != positions[last] && Self.blocker(lastInterior, b, windows: lastWindows) != nil) {
            var current = positions
            current[0] = a
            current[last] = b
            route = Self.route(current, windows: lastWindows)
        }
        if let route {
            return (route.dropFirst().dropLast().map { SIMD2<Float>($0.point) }, route.map { $0.material / Double(last) })
        }
        return (positions[1..<last].map { SIMD2<Float>($0) }, nil)
    }

    private func clearRoute() {
        routedPoints = nil
        lastWindows = []
    }
}

private extension V3RopeChain {
    typealias Point = SIMD2<Double>

    // A rounded window is the intersection of its supporting half-planes.
    // Use 4 tangents per quadrant. The segments between their intersections
    // stay outside the corner, unlike chords between samples on the circle.
    static let normals = (0..<16).map { i in
        let angle = Double(i) * .pi / 8
        return Point(cos(angle), sin(angle))
    }

    struct Outline {
        var offsets: [Double]

        init(_ window: WindowObstacle) {
            let r = window.frame
            let radius = window.sdf.cornerRadius
            let center = Point(r.center.x, r.center.y)
            let half = Point(r.width, r.height) * 0.5 - Point(repeating: radius)
            offsets = normals.map { n in
                simd_dot(n, center) + simd_dot(simd_abs(n), half) + radius + 0.0002
            }
        }

        // Clip the complete segment, even if neither node is inside.
        func crossing(_ a: Point, _ b: Point) -> (Int, Int)? {
            var enter = 0.0, leave = 1.0
            var first = -1, last = -1
            for (i, n) in normals.enumerated() {
                let start = simd_dot(a, n) - offsets[i] + 1e-8
                let end = simd_dot(b, n) - offsets[i] + 1e-8
                if start >= 0 && end >= 0 { return nil }
                if start > 0 {
                    let t = start / (start - end)
                    if t > enter { enter = t; first = i }
                } else if end > 0 {
                    let t = start / (start - end)
                    if t < leave { leave = t; last = i }
                }
                if enter >= leave { return nil }
            }
            return (first, last)
        }

        // A combined outline can contain a free node in the gap between windows.
        // Join that node to the nearest supporting face, leaving the anchor fixed.
        func outside(_ p: Point) -> Point {
            var gap = Double.infinity
            var direction = Point.zero
            for (i, n) in normals.enumerated() {
                let distance = offsets[i] - simd_dot(p, n)
                if distance <= 1e-8 { return p }
                if distance < gap { gap = distance; direction = n }
            }
            return p + gap * direction
        }

        func path(_ a: Point, _ b: Point, from first: Int, to last: Int, direction: Int) -> [Point] {
            var face = first
            var path = [a]
            while face != last {
                let next = (face + direction + normals.count) % normals.count
                let u = normals[face], v = normals[next]
                let p = offsets[face], q = offsets[next]
                let corner = Point(p * v.y - q * u.y, q * u.x - p * v.x) / (u.x * v.y - u.y * v.x)
                // Skip faces already visible from the start or end.
                if simd_dot(a, v) < q - 1e-8 { path.append(corner) }
                if simd_dot(b, v) >= q - 1e-8 { break }
                face = next
            }
            path.append(b)
            return path
        }
    }

    static func blocker(_ a: Point, _ b: Point, windows: [WindowObstacle]) -> Outline? {
        let lo = simd_min(a, b), hi = simd_max(a, b)
        for window in windows {
            let r = window.frame
            if hi.x < r.minX || lo.x > r.maxX || hi.y < r.minY || lo.y > r.maxY { continue }
            let outline = Outline(window)
            if outline.crossing(a, b) != nil { return outline }
        }
        return nil
    }

    static func length(_ path: [Point]) -> Double {
        zip(path, path.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
    }

    static func detour(_ a: Point, _ b: Point, windows: [WindowObstacle]) -> [Point]? {
        guard var outline = blocker(a, b, windows: windows) else { return nil }
        // If both sides are blocked, extend the same outline to include the
        // obstructing windows. Each expansion adds at least one new window.
        for _ in windows.indices {
            let start = outline.outside(a), end = outline.outside(b)
            guard let (first, last) = outline.crossing(start, end), first >= 0, last >= 0 else { return nil }
            let left = outline.path(start, end, from: first, to: last, direction: 1)
            let right = outline.path(start, end, from: first, to: last, direction: -1)
            let leftFirst = length(left) <= length(right)
            let prefix = start == a ? [] : [a]
            let suffix = end == b ? [] : [b]
            if windows.count == 1 { return prefix + (leftFirst ? left : right) + suffix }
            for path in (leftFirst ? [left, right] : [right, left]) {
                guard let obstruction = zip(path, path.dropFirst()).lazy.compactMap({
                    blocker($0.0, $0.1, windows: windows)
                }).first else { return prefix + path + suffix }
                for i in normals.indices { outline.offsets[i] = max(outline.offsets[i], obstruction.offsets[i]) }
            }
        }
        return nil
    }

    // Only split obstructed spans. Preserve the original material coordinates
    // for pointer dragging, regardless of the number of visible corners.
    static func route(_ nodes: [Point], windows: [WindowObstacle]) -> [RoutePoint]? {
        var result: [RoutePoint] = []
        for i in 0..<(nodes.count - 1) {
            if let path = detour(nodes[i], nodes[i + 1], windows: windows) {
                if result.isEmpty {
                    result = (0...i).map { RoutePoint(point: nodes[$0], material: Double($0)) }
                }
                let total = length(path)
                var distance = 0.0
                for j in 1..<(path.count - 1) {
                    distance += simd_distance(path[j - 1], path[j])
                    if distance > 1e-8 && distance < total - 1e-8 {
                        result.append(RoutePoint(point: path[j], material: Double(i) + distance / total))
                    }
                }
            }
            if !result.isEmpty { result.append(RoutePoint(point: nodes[i + 1], material: Double(i + 1))) }
        }
        return result.isEmpty ? nil : result
    }
}
