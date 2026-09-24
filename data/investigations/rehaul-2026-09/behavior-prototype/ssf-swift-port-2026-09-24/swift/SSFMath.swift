// Small deterministic numerics for the SSF port: 2D vectors, polygon measures, smoothstep, Gauss-Legendre nodes,
// dense LU with partial pivoting, 2x2 symmetric eigenvalues and the 2D similarity fit. Foundation only, no threads,
// no fused multiply-add, fixed summation order.

import Foundation

struct V2: Equatable {
    var x: Double
    var y: Double
    init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    static let zero = V2(0, 0)
    static func + (a: V2, b: V2) -> V2 { V2(a.x + b.x, a.y + b.y) }
    static func - (a: V2, b: V2) -> V2 { V2(a.x - b.x, a.y - b.y) }
    static func * (a: V2, s: Double) -> V2 { V2(a.x * s, a.y * s) }
    static func * (s: Double, a: V2) -> V2 { V2(s * a.x, s * a.y) }
    static func / (a: V2, s: Double) -> V2 { V2(a.x / s, a.y / s) }
    static prefix func - (a: V2) -> V2 { V2(-a.x, -a.y) }
    static func += (a: inout V2, b: V2) { a = a + b }
    static func -= (a: inout V2, b: V2) { a = a - b }
    func dot(_ b: V2) -> Double { x * b.x + y * b.y }
    func cross(_ b: V2) -> Double { x * b.y - y * b.x }
    var norm: Double { (x * x + y * y).squareRoot() }
    var norm2: Double { x * x + y * y }
}

@inline(__always) func cross2(_ u: V2, _ v: V2) -> Double { u.x * v.y - u.y * v.x }

/// np.sign
@inline(__always) func sgn(_ v: Double) -> Double { v > 0 ? 1 : (v < 0 ? -1 : 0) }

/// cubic smoothstep with np.clip to [0, 1]
@inline(__always) func smooth(_ t: Double) -> Double {
    let c = min(max(t, 0.0), 1.0)
    return c * c * (3.0 - 2.0 * c)
}

/// int_{-inf}^{x} S((y - lo)/D) dy (0 below lo)
@inline(__always) func intSmooth(_ x: Double, _ lo: Double, _ D: Double) -> Double {
    let z = min(max((x - lo) / D, 0.0), 1.0)
    return D * (z * z * z - z * z * z * z / 2) + max(x - (lo + D), 0.0)
}

/// signed shoelace area, 0.5 * sum(x_i y_{i+1} - x_{i+1} y_i)
func shoelace(_ Q: [V2]) -> Double {
    let n = Q.count
    if n == 0 { return 0 }
    var s = 0.0
    for i in 0..<n {
        let p = Q[i], q = Q[(i + 1) % n]
        s += p.x * q.y - q.x * p.y
    }
    return 0.5 * s
}

/// polygon area centroid (either orientation)
func polyCentroid(_ Q: [V2]) -> V2 {
    let n = Q.count
    var cr = 0.0, sx = 0.0, sy = 0.0
    for i in 0..<n {
        let p = Q[i], q = Q[(i + 1) % n]
        let c = p.x * q.y - q.x * p.y
        cr += c
        sx += (p.x + q.x) * c
        sy += (p.y + q.y) * c
    }
    return V2(sx / (3.0 * cr), sy / (3.0 * cr))
}

func mean(_ Q: [V2]) -> V2 {
    var s = V2.zero
    for p in Q { s += p }
    return s / Double(Q.count)
}

func median(_ a: [Double]) -> Double {
    let s = a.sorted()
    let n = s.count
    if n == 0 { return .nan }
    return n % 2 == 1 ? s[n / 2] : 0.5 * (s[n / 2 - 1] + s[n / 2])
}

/// Legendre P_n(x) and P_{n-1}(x), n >= 1
@inline(__always) private func legendrePair(_ n: Int, _ x: Double) -> (Double, Double) {
    var p0 = 1.0, p1 = x
    if n >= 2 {
        for k in 2...n {
            let pk = ((2.0 * Double(k) - 1.0) * x * p1 - (Double(k) - 1.0) * p0) / Double(k)
            p0 = p1
            p1 = pk
        }
    }
    return (p1, p0)
}

/// Gauss-Legendre nodes (ascending, as numpy.polynomial.legendre.leggauss) and weights on [-1, 1], n >= 1
func gaussLegendre(_ n: Int) -> ([Double], [Double]) {
    var xs = [Double](repeating: 0, count: n)
    var ws = [Double](repeating: 0, count: n)
    for i in 0..<n {
        var x = cos(Double.pi * (Double(i) + 0.75) / (Double(n) + 0.5))
        for _ in 0..<100 {
            let (pn, pm) = legendrePair(n, x)
            let dp = Double(n) * (x * pn - pm) / (x * x - 1.0)
            let dx = pn / dp
            x -= dx
            if abs(dx) <= 1e-16 { break }
        }
        let (pn, pm) = legendrePair(n, x)
        let dp = Double(n) * (x * pn - pm) / (x * x - 1.0)
        xs[n - 1 - i] = x
        ws[n - 1 - i] = 2.0 / ((1.0 - x * x) * dp * dp)
    }
    return (xs, ws)
}

/// Solve A x = b by LU with partial pivoting (row-major A, n x n). Returns nil on a zero pivot.
func luSolve(_ Ain: [Double], _ bin: [Double], _ n: Int) -> [Double]? {
    var A = Ain
    var b = bin
    for k in 0..<n {
        var p = k
        var best = abs(A[k * n + k])
        for r in (k + 1)..<n where abs(A[r * n + k]) > best {
            best = abs(A[r * n + k])
            p = r
        }
        if best == 0 { return nil }
        if p != k {
            for c in 0..<n { A.swapAt(k * n + c, p * n + c) }
            b.swapAt(k, p)
        }
        let piv = A[k * n + k]
        for r in (k + 1)..<n {
            let f = A[r * n + k] / piv
            if f == 0 { continue }
            A[r * n + k] = f
            for c in (k + 1)..<n { A[r * n + c] -= f * A[k * n + c] }
            b[r] -= f * b[k]
        }
    }
    var x = [Double](repeating: 0, count: n)
    for k in stride(from: n - 1, through: 0, by: -1) {
        var s = b[k]
        for c in (k + 1)..<n { s -= A[k * n + c] * x[c] }
        x[k] = s / A[k * n + k]
    }
    return x
}

/// ascending eigenvalues of the symmetric 2x2 [[p, q], [q, r]]
@inline(__always) func symEig2(_ p: Double, _ q: Double, _ r: Double) -> (Double, Double) {
    let m = 0.5 * (p + r)
    let d = (0.25 * (p - r) * (p - r) + q * q).squareRoot()
    return (m - d, m + d)
}

/// 2x2 matrix, row-major [a b; c d]
struct M2 {
    var a: Double, b: Double, c: Double, d: Double
    func apply(_ v: V2) -> V2 { V2(a * v.x + b * v.y, c * v.x + d * v.y) }
    var transposed: M2 { M2(a: a, b: c, c: b, d: d) }
    static func rotation(_ th: Double) -> M2 { M2(a: cos(th), b: -sin(th), c: sin(th), d: cos(th)) }
}

/// similarity (s, R, t) minimising |s R P + t - Q| over proper rotations (Umeyama in 2D, closed form: the complex
/// least-squares factor sum conj(a) b / sum |a|^2 of the centred point sets)
func umeyama(_ P: [V2], _ Q: [V2]) -> (Double, M2, V2) {
    let cp = mean(P), cq = mean(Q)
    var sxx = 0.0, sxy = 0.0, syx = 0.0, syy = 0.0, var_ = 0.0
    for i in 0..<P.count {
        let a = P[i] - cp, b = Q[i] - cq
        sxx += a.x * b.x
        sxy += a.x * b.y
        syx += a.y * b.x
        syy += a.y * b.y
        var_ += a.x * a.x + a.y * a.y
    }
    let re = sxx + syy, im = sxy - syx
    let th = atan2(im, re)
    let s = (re * re + im * im).squareRoot() / var_
    let R = M2.rotation(th)
    return (s, R, cq - s * R.apply(cp))
}

/// numpy.polynomial.legendre.leggauss mapped to [0, 1]: nodes 0.5 (x + 1), weights 0.5 w
func gauss01(_ n: Int) -> ([Double], [Double]) {
    let (x, w) = gaussLegendre(n)
    return (x.map { 0.5 * ($0 + 1.0) }, w.map { 0.5 * $0 })
}
