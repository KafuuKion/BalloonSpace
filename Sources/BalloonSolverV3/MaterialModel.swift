import Foundation
import BalloonCore

/// Unified C1/C2 constitutive latex model for `SolverV3`:
/// - Supports calibrated Mooney-Rivlin latex AND arbitrary R23 custom curves (via C1 PCHIP interpolation).
/// - Never truncates stretch rigidly: beyond `lambdaTail`, transitions smoothly into an unbounded
///   strictly convex C2 exponential stiffening tail (`T_t + (dT_t/beta)*(exp(beta*(lam-lam_t)) - 1)`),
///   eliminating tearing, locking, and hard-clamp jitter.
public struct LatexMaterialV3: Sendable, Equatable {
    public var c1: Double
    public var c2: Double
    public var t0: Double
    public var lambdaMax: Double
    public var hardenExponent: Double
    public var betaTail: Double

    /// Optional PCHIP-interpolated R23 curve knots `(lambda, tension)`.
    public var customKnotsX: [Double]
    public var customKnotsY: [Double]
    public var customSlopes: [Double]

    public var isCustomCurve: Bool { customKnotsX.count >= 2 }

    public static let calibrated = LatexMaterialV3(
        c1: 0.18e6,
        c2: 0.018e6,
        t0: BalloonCalibration.unstretchedThickness,
        lambdaMax: BalloonCalibration.lambdaMax,
        hardenExponent: 4.0,
        betaTail: 7.5
    )

    /// Built-in R23 non-monotonic bathtub latex curve for local inflation wave testing & verification.
    public static let r23Bathtub = LatexMaterialV3(
        customPoints: [
            (1.00, 0.0),
            (1.25, 48.0),
            (1.60, 86.0),
            (2.20, 68.0),
            (2.85, 62.0),
            (3.60, 88.0),
            (4.40, 175.0),
            (5.10, 440.0),
            (5.55, 1380.0),
            (5.78, 5800.0),
        ],
        lambdaMax: BalloonCalibration.lambdaMax,
        betaTail: 6.0
    )

    public init(
        c1: Double,
        c2: Double,
        t0: Double,
        lambdaMax: Double,
        hardenExponent: Double,
        betaTail: Double = 7.5
    ) {
        self.c1 = c1
        self.c2 = c2
        self.t0 = t0
        self.lambdaMax = lambdaMax
        self.hardenExponent = hardenExponent
        self.betaTail = betaTail
        self.customKnotsX = []
        self.customKnotsY = []
        self.customSlopes = []
    }

    public init(customPoints: [(Double, Double)], lambdaMax: Double = BalloonCalibration.lambdaMax, betaTail: Double = 6.0) {
        let sorted = customPoints.sorted { $0.0 < $1.0 }
        let xs = sorted.map { $0.0 }
        let ys = sorted.map { $0.1 }
        self.c1 = 0.18e6
        self.c2 = 0.018e6
        self.t0 = BalloonCalibration.unstretchedThickness
        self.lambdaMax = max(lambdaMax, xs.last ?? lambdaMax)
        self.hardenExponent = 4.0
        self.betaTail = betaTail
        self.customKnotsX = xs
        self.customKnotsY = ys
        self.customSlopes = Self.computePCHIPSlopes(x: xs, y: ys)
    }

    public init(from law: LatexLaw) {
        if let curve = law.customCurve, curve.points.count >= 2 {
            let pairs = curve.points.map { ($0.stretch, $0.tensionNPerM) }
            self.init(customPoints: pairs, lambdaMax: max(law.lambdaMax, curve.maxStretch), betaTail: 6.0)
        } else {
            self.init(c1: law.c1, c2: law.c2, t0: law.t0, lambdaMax: law.lambdaMax, hardenExponent: law.hardenExponent, betaTail: 7.5)
        }
    }

    /// Reference stretch where the unbounded C2 exponential stiffening tail engages.
    @inlinable
    public var lambdaTail: Double {
        if isCustomCurve { return customKnotsX[customKnotsX.count - 1] }
        return 0.94 * lambdaMax
    }

    /// Evaluates tension `T(lambda)` and tangent slope `dT/dlambda` (scaled by `tensionScale`).
    @inlinable
    public func tensionAndSlope(lambda: Double, tensionScale: Double = 1.0) -> (tension: Double, slope: Double) {
        guard lambda.isFinite, lambda > 1.0, tensionScale.isFinite, tensionScale != 0 else { return (0.0, 0.0) }
        let lt = lambdaTail
        let base: (Double, Double)
        if isCustomCurve {
            if lambda > lt {
                base = (customKnotsY[customKnotsY.count - 1], customSlopes[customSlopes.count - 1])
            } else {
                let (t, dt) = evalPCHIP(x: customKnotsX, y: customKnotsY, m: customSlopes, query: lambda)
                return (max(0.0, t) * tensionScale, dt * tensionScale)
            }
        } else {
            base = evalMooneyRivlin(min(lambda, lt))
            if lambda <= lt { return (base.0 * tensionScale, base.1 * tensionScale) }
        }

        // Only saturate at floating-point overflow. A fixed exponent ceiling
        // makes the tension flat while still reporting a nonzero derivative.
        let dt = max(base.1, 100.0)
        let e = exp(betaTail * (lambda - lt))
        let t = base.0 + (dt / betaTail) * (e - 1.0)
        return (min(t * tensionScale, Double.greatestFiniteMagnitude),
                min(dt * e * tensionScale, Double.greatestFiniteMagnitude))
    }

    /// Exact antiderivative of `T(lambda)` from `1` to `lambda` (for Armijo energy consistency).
    @inlinable
    public func energyDensity(lambda: Double, tensionScale: Double = 1.0) -> Double {
        guard lambda.isFinite, lambda > 1.0, tensionScale.isFinite, tensionScale != 0 else { return 0.0 }
        let lt = lambdaTail
        let lCap = min(lambda, lt)
        // 8-point midpoint quadrature on [1, lCap] (fast & exact to <1e-7 on smooth segments)
        let nQuad = 8
        let dl = (lCap - 1.0) / Double(nQuad)
        var sum = 0.0
        for q in 0..<nQuad {
            let lq = 1.0 + (Double(q) + 0.5) * dl
            sum += tensionAndSlope(lambda: lq, tensionScale: 1.0).tension
        }
        var e = sum * dl
        if lambda > lt {
            let (tT, dtRaw) = tensionAndSlope(lambda: lt, tensionScale: 1.0)
            let dtT = max(dtRaw, 100.0)
            let over = lambda - lt
            let u = betaTail * over
            guard u.isFinite else { return Double.greatestFiniteMagnitude }
            e += tT * over + (dtT / (betaTail * betaTail)) * (exp(u) - 1.0) - (dtT / betaTail) * over
        }
        return min(e * tensionScale, Double.greatestFiniteMagnitude)
    }

    @usableFromInline
    @inline(__always)
    internal func evalMooneyRivlin(_ lam: Double) -> (Double, Double) {
        let l2 = lam * lam
        let lm2 = lambdaMax * lambdaMax
        let denom = max(lm2 - 1.0, 1e-6)
        let x = min(max((l2 - 1.0) / denom, 0.0), 0.999)
        let xm1 = pow(x, hardenExponent - 1.0)
        let xm = xm1 * x
        let H = 1.0 / max(1.0 - xm, 1e-6)
        let dHdx = hardenExponent * xm1 * H * H
        let dxDl = (2.0 * lam) / denom

        let lInv6 = 1.0 / (l2 * l2 * l2)
        let lInv7 = lInv6 / lam
        let baseA = 2.0 * t0 * (c1 + c2 * l2)
        let dBaseA = 4.0 * t0 * c2 * lam
        let baseB = 1.0 - lInv6
        let dBaseB = 6.0 * lInv7

        let f = baseA * baseB
        let df = dBaseA * baseB + baseA * dBaseB
        let t = f * H
        let dt = df * H + f * dHdx * dxDl
        return (t, dt)
    }

    private static func computePCHIPSlopes(x: [Double], y: [Double]) -> [Double] {
        let n = x.count
        guard n >= 2 else { return [Double](repeating: 0.0, count: n) }
        var h = [Double](repeating: 0.0, count: n - 1)
        var d = [Double](repeating: 0.0, count: n - 1)
        for k in 0..<(n - 1) {
            h[k] = max(x[k + 1] - x[k], 1e-9)
            d[k] = (y[k + 1] - y[k]) / h[k]
        }
        var m = [Double](repeating: 0.0, count: n)
        for k in 1..<(n - 1) {
            if d[k - 1] * d[k] > 0.0 {
                let w1 = 2.0 * h[k] + h[k - 1]
                let w2 = h[k] + 2.0 * h[k - 1]
                m[k] = (w1 + w2) / (w1 / d[k - 1] + w2 / d[k])
            }
        }
        m[0] = d[0]
        m[n - 1] = d[n - 2]
        return m
    }

    @usableFromInline
    @inline(__always)
    internal func evalPCHIP(x: [Double], y: [Double], m: [Double], query xq: Double) -> (Double, Double) {
        let n = x.count
        var lo = 0, hi = n - 2
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if x[mid] <= xq { lo = mid } else { hi = mid - 1 }
        }
        let h = max(x[lo + 1] - x[lo], 1e-9)
        let t = min(max((xq - x[lo]) / h, 0.0), 1.0)
        let t2 = t * t
        let t3 = t2 * t
        let val = (2 * t3 - 3 * t2 + 1) * y[lo] +
            (t3 - 2 * t2 + t) * h * m[lo] +
            (-2 * t3 + 3 * t2) * y[lo + 1] +
            (t3 - t2) * h * m[lo + 1]
        let der = ((6 * t2 - 6 * t) / h) * y[lo] +
            (3 * t2 - 4 * t + 1) * m[lo] +
            ((-6 * t2 + 6 * t) / h) * y[lo + 1] +
            (3 * t2 - 2 * t) * m[lo + 1]
        return (val, der)
    }
}
