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

        // Compute total routed length & bent endpoint directions
        var totalLen = 0.0
        for i in 0..<last {
            totalLen += simd_length(positions[i + 1] - positions[i])
        }
        let dA = positions[1] - positions[0]
        let lA = simd_length(dA)
        let dirFromA = lA > 1e-8 ? (dA / lA) : {
            let fallback = endpointB - endpointA
            let fl = simd_length(fallback)
            return fl > 1e-8 ? (fallback / fl) : .zero
        }()
        let dB = positions[last - 1] - positions[last]
        let lB = simd_length(dB)
        let dirFromB = lB > 1e-8 ? (dB / lB) : -dirFromA
        return (totalLen, dirFromA, dirFromB)
    }

    public var intermediateSnapshotPoints: [SIMD2<Float>] {
        guard positions.count > 2 else { return [] }
        return positions[1..<(positions.count - 1)].map { SIMD2<Float>(Float($0.x), Float($0.y)) }
    }
}
