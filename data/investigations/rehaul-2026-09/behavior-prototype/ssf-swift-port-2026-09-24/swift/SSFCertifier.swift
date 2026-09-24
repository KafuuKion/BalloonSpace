// Independent tri-state certifier C1 to C10 (decision 274), Swift port of
// candidate-tri-state-reference-ssf-2026-09-23/scripts/ssf_certifier.py (second round and its review fixes).
//
// The certified object is the path the 2.x data Kernel replays: fill <= 0.5 lerp(deflated, normal, 2f), fill > 0.5
// lerp(normal, max, 2f - 1), interior points rebuilt from each key-frame boundary with the asset meanValueWeights.
// This file does not use SSFGenerator.swift; the only shared pieces are the JSON reader (SSFJSON.swift), the small
// numerics of SSFMath.swift and SSFShared.swift (LoopInfo and the AreaTables replica of the Swift balloonc
// AreaTableBuilder, as Python shares areatable_replica.py).
// mode 'generator': C1-C10 with the C5 target band; mode 'manual': C1, C3-C6, C5 reduced to hole area > 0 and C6 to
// nozzle identity, order and axis.
// Rules (CertOptions.rules, chosen by the caller, never read from the certified sidecar):
//   product (default): the two product port rules of decision 274. C5 target band with rho_tube of the total hole share
//     of the outer loop (rule 1), and every max hole ratio equal to the certifier's own rho_H_eff within 1e-9
//     (C5.holeRatioExact; rule 2 makes the hole ratio exactly rho_H_eff, the Python kappa misses it by up to 2.4e-4,
//     below the 0.005 of the C5 band and of the C7 law).
//   compat: the Python certifier (per-hole share, no exactness check), for the data-side equivalence only.
// Under both rules C5 also fails when the sidecar declares a port rule (params.port_totalHoleShare, and under product
// params.port_kappaFromCorrectedSm) that contradicts the certifier's rules; a sidecar without the keys (Python) is
// reported as undeclared and not failed on that account.
//
// SSF-Q67 batch (2026-09-25), as ssf_certifier.py: M_SSF = max - maxNeckDisplacement feeds C5 (max hole items), C7, C8
// (net area) and the C6 body scale; the neck-frame and endpoint constants of C7, C8 and C11 are the design defaults
// (beta_J 1.3, Lb_factor 1.5, Lk_factor 1.0, sigma_n 0.98, sigma_neck lambda_std^(-1/2), lambda fraction
// CertOptions.lambdaFraction, default 0.995), frameConstantsAtDesignDefault is part of C8 and C11; C11 re-derives Delta in
// closed form; C12 is gate LF0b of the local-fill design. CertOptions(lambdaFraction: 0.985, neckMax: false) certifies the
// decision-274 round-2 assets as before.
// Review fixes (task SSF-Q67-2026-09-25): in generator mode C11 and C12 run whenever CertOptions.neckMax or the asset has
// maxNeckDisplacement, also without a sidecar, and a missing sidecar fails C7 and C8 instead of dropping them (S1); the
// C12 body term gates, for hole-free shapes, the body-basis 269 scale against 1 and the body rows' similarity residual
// (report only with holes; the former |sM - sMS| g269 is 0 whenever C11 holds and is reported only, S4); edges and
// triangles whose stretch relative to deflated exceeds lambda_max are reported (S5).

import Foundation

let NFILL = 65
let CERT_SIGMA_N = 0.98
let CERT_LAMBDA_FRACTION = 0.995     // Q68 (decision 274 round 2: 0.985)
let C11_TOL = 1e-3
let LF0B_CLASS_TOL: [(String, Double)] = [("body", 0.03), ("earStem", 0.03), ("band", 0.05), ("neck", 0.10)]
struct LF0BLimits {
    static let knotSimilarityTol = 1e-3, knot269Tol = 0.005, knotTriangleMax0985 = 1.40, c1MinChordRatio = 0.5, flareMax = 2.0
    static let turnIncreaseMaxDeg = 30.0, turnAbsMaxDeg = 110.0, chainJumpFactorMax = 2.5, body269Tol = 1e-3, visibilityMin = 0.07
    static let bodyResidualTolA1 = 1e-3
    static var json: JSON {
        .obj([("knotSimilarityTol", .num(knotSimilarityTol)), ("knot269Tol", .num(knot269Tol)), ("knotTriangleMax0985", .num(knotTriangleMax0985)),
              ("c1MinChordRatio", .num(c1MinChordRatio)), ("flareMax", .num(flareMax)), ("turnIncreaseMaxDeg", .num(turnIncreaseMaxDeg)),
              ("turnAbsMaxDeg", .num(turnAbsMaxDeg)), ("chainJumpFactorMax", .num(chainJumpFactorMax)), ("body269Tol", .num(body269Tol)),
              ("visibilityMin", .num(visibilityMin)), ("bodyResidualTolA1", .num(bodyResidualTolA1))])
    }
}
let C8_TOL = 1e-3
let CERT_BETA_J_DEFAULT = 1.3
let C9_NET_EXCESS = 1.5
let C9_BODY_RESIDUAL = 0.35
let RHO_H_DESIGN = 0.72
let HOLE_PLACEMENT_TOL = 1e-3
let FRAME_DEFAULTS: [(String, Double)] = [("beta_J", 1.3), ("Lb_factor", 1.5), ("Lk_factor", 1.0)]

func certRhoTube(_ f: Double, _ rhoA: Double) -> Double {
    if f <= 0 { return 0 }
    let t = f.squareRoot()
    let r = ((1.0 + t) - rhoA * (1.0 - t)) / (2.0 * t)
    let m = max(r, 0.0)
    return m * m
}

struct CertAsset {
    let d: JSON
    let nb: Int
    let D: [V2], N: [V2], M: [V2]
    /// SSF-Q67: the Q67 neck term of the asset (zero when absent) and the source-flow max without it
    let hasNeckField: Bool
    let Dx: [V2], MS: [V2]
    let loops: [LoopInfo]
    let wIdx: [[Int]], wVal: [[Double]]
    let T: [(Int, Int, Int)]
    let noz: JSON
    let nozVertices: [Int], lips: [Int], knot: [Int]
    let root: (Int, Int)?
    let ax: V2, pp: V2
    let E: [(Int, Int)]
    let ring: [(Int, Int, Int)]

    init(_ d: JSON) {
        self.d = d
        nb = d["vertexCount"]!.int
        let kf = d["keyframes"]!
        func pts(_ k: String) -> [V2] { kf[k]!.array.map { V2($0["x"]!.double, $0["y"]!.double) } }
        D = pts("deflated")
        N = pts("standard")
        let m = pts("max")
        M = m
        hasNeckField = d["maxNeckDisplacement"] != nil
        let dx = d["maxNeckDisplacement"].map { $0.array.map { V2($0["x"]!.double, $0["y"]!.double) } } ?? [V2](repeating: .zero, count: m.count)
        Dx = dx
        MS = (0..<m.count).map { m[$0] - dx[$0] }
        loops = d["loops"]!.array.map { LoopInfo(kind: $0["kind"]!.string!, start: $0["start"]!.int, count: $0["count"]!.int) }
        let W = d["interior"]!["meanValueWeights"]!.array
        wIdx = W.map { $0["indices"]!.array.map { $0.int } }
        wVal = W.map { $0["weights"]!.array.map { $0.double } }
        T = d["interior"]!["triangles"]!.array.map { ($0[0].int, $0[1].int, $0[2].int) }
        noz = d["nozzle"]!
        nozVertices = noz["vertices"]!.array.map { $0.int }
        lips = noz["lips"]!.array.map { $0.int }
        knot = noz["knot"]!.array.map { $0.int }
        if let t = d["throats"]!.array.first(where: { $0["isNozzle"]?.bool == true }) {
            let v = t["vertexIDs"]!.array.map { $0.int }
            root = (v.first!, v.last!)
        } else { root = nil }
        let a = V2(noz["axis"]!["x"]!.double, noz["axis"]!["y"]!.double)
        ax = a / a.norm
        pp = V2(-ax.y, ax.x)
        var E: [(Int, Int)] = [], ring: [(Int, Int, Int)] = []
        for (li, L) in loops.enumerated() {
            for i in 0..<L.count {
                E.append((L.start + i, L.start + (i + 1) % L.count))
                ring.append((li, i, L.count))
            }
        }
        self.E = E
        self.ring = ring
    }

    func mat(_ B: [V2]) -> [V2] {
        var X = Array(B[0..<nb])
        for i in 0..<wIdx.count {
            var s = V2.zero
            for (k, idx) in wIdx[i].enumerated() { s += wVal[i][k] * B[idx] }
            X.append(s)
        }
        return X
    }
    func ids(_ L: LoopInfo) -> [Int] { Array(L.start..<(L.start + L.count)) }
    func pts(_ B: [V2], _ ids: [Int]) -> [V2] { ids.map { B[$0] } }
    var outer: LoopInfo { loops.first(where: { $0.kind == "outer" })! }
    var holes: [LoopInfo] { loops.filter { $0.kind == "hole" } }
    func net(_ B: [V2]) -> Double {
        var v = 0.0
        for L in loops {
            let a = abs(shoelace(pts(B, ids(L))))
            v += L.kind == "outer" ? a : -a
        }
        return v
    }
    var lambdaStds: [Double] { Set(d["chambers"]!.array.map { $0["lambdaStd"]!.double }).sorted() }
}

// MARK: - C1 / C2

func triArea(_ X: [V2], _ T: [(Int, Int, Int)]) -> [Double] {
    T.map { 0.5 * cross2(X[$0.1] - X[$0.0], X[$0.2] - X[$0.0]) }
}

/// Kernel referenceSegmentStaysPositive: min over t in [0,1] of 2x the oriented area, and its argmin t
func chordTriangleMin(_ X0: [V2], _ X1: [V2], _ T: [(Int, Int, Int)], _ sign: Double) -> ([Double], [Double]) {
    var ms = [Double](), ts = [Double]()
    ms.reserveCapacity(T.count)
    ts.reserveCapacity(T.count)
    for (i0, i1, i2) in T {
        let e1 = X0[i1] - X0[i0], e2 = X0[i2] - X0[i0]
        let d0 = X1[i0] - X0[i0]
        let de1 = X1[i1] - X0[i1] - d0, de2 = X1[i2] - X0[i2] - d0
        let a = sign * cross2(e1, e2)
        let b = sign * (cross2(de1, e2) + cross2(e1, de2))
        let c = sign * cross2(de1, de2)
        var m = min(a, a + b + c)
        var tm = a <= a + b + c ? 0.0 : 1.0
        let v = c > 0 ? -b / (2 * c) : -1.0
        if v > 0 && v < 1 {
            let mv = a + b * v + c * v * v
            if mv < m { m = mv; tm = v }
        }
        ms.append(m)
        ts.append(tm)
    }
    return (ms, ts)
}

/// smallest eigenvalue of sym(A) for the per-triangle affine map X0 -> X1
func affineSymMin(_ X0: [V2], _ X1: [V2], _ T: [(Int, Int, Int)]) -> [Double] {
    T.map { t in
        let u0 = X0[t.1] - X0[t.0], v0 = X0[t.2] - X0[t.0]
        let u1 = X1[t.1] - X1[t.0], v1 = X1[t.2] - X1[t.0]
        let det = u0.x * v0.y - v0.x * u0.y
        // inv(E0) with E0 = [u0 v0] (columns)
        let i00 = v0.y / det, i01 = -v0.x / det, i10 = -u0.y / det, i11 = u0.x / det
        let a00 = u1.x * i00 + v1.x * i10, a01 = u1.x * i01 + v1.x * i11
        let a10 = u1.y * i00 + v1.y * i10, a11 = u1.y * i01 + v1.y * i11
        return symEig2(a00, 0.5 * (a01 + a10), a11).0
    }
}

// MARK: - C3

struct Contact { let t: Double; let vertex: Int; let edge: (Int, Int); let u: Double }

/// exact vertex-edge contact times on the linear chord P0 + t (P1 - P0), t in [0, 1]
func ccdContacts(_ P0: [V2], _ P1: [V2], _ E: [(Int, Int)], _ nb: Int) -> [Contact] {
    var d = [V2]()
    for i in 0..<nb { d.append(P1[i] - P0[i]) }
    var hits: [Contact] = []
    for (a, b) in E {
        let q0 = P0[a], qd = d[a]
        let e0 = P0[b] - q0, ed = d[b] - qd
        var roots: [[(Int, Double)]] = [[], [], [], []]
        var w0s = [V2](repeating: .zero, count: nb), wds = [V2](repeating: .zero, count: nb)
        for v in 0..<nb where v != a && v != b {
            let w0 = P0[v] - q0, wd = d[v] - qd
            w0s[v] = w0
            wds[v] = wd
            let c0 = e0.x * w0.y - e0.y * w0.x
            let c1 = e0.x * wd.y - e0.y * wd.x + ed.x * w0.y - ed.y * w0.x
            let c2 = ed.x * wd.y - ed.y * wd.x
            let scale = abs(c0) + abs(c1) + abs(c2) + 1e-300
            let quad = abs(c2) > 1e-13 * scale
            let disc = c1 * c1 - 4 * c2 * c0
            let ok = quad && disc >= 0
            let sq = (ok ? disc : 0.0).squareRoot()
            let qq = -0.5 * (c1 + (c1 >= 0 ? 1.0 : -1.0) * sq)
            let r1 = ok ? qq / c2 : Double.nan
            let r2 = (ok && abs(qq) > 0) ? c0 / qq : Double.nan
            let lin = !quad && abs(c1) > 1e-13 * scale
            let r3 = lin ? -c0 / c1 : Double.nan
            let r4 = (!quad && !lin && abs(c0) <= 1e-13 * scale) ? 0.0 : Double.nan
            for (k, r) in [r1, r2, r3, r4].enumerated() where r.isFinite && r >= 0 && r <= 1 { roots[k].append((v, r)) }
        }
        for list in roots {
            for (v, t) in list {
                let e = e0 + t * ed
                let w = w0s[v] + t * wds[v]
                let ee = e.dot(e)
                let u = ee > 0 ? e.dot(w) / ee : 0.0
                if u >= 0 && u <= 1 { hits.append(Contact(t: t, vertex: v, edge: (a, b), u: u)) }
            }
        }
    }
    var seen = Set<String>()
    var out: [Contact] = []
    for h in hits {
        let key = "\(h.vertex)|\(h.edge.0)|\((h.t * 1e12).rounded())"
        if !seen.contains(key) {
            seen.insert(key)
            out.append(h)
        }
    }
    return out
}

@inline(__always) func pointSegDist(_ p: V2, _ a: V2, _ b: V2) -> Double {
    let ab = b - a
    let t = min(max((p - a).dot(ab) / max(ab.dot(ab), 1e-300), 0.0), 1.0)
    return (p - (a + t * ab)).norm
}

@inline(__always) func segSegDist(_ A: V2, _ B: V2, _ C: V2, _ D: V2) -> Double {
    let d1 = cross2(D - C, A - C), d2 = cross2(D - C, B - C)
    let d3 = cross2(B - A, C - A), d4 = cross2(B - A, D - A)
    if d1 * d2 < 0 && d3 * d4 < 0 { return 0 }
    return min(min(pointSegDist(A, C, D), pointSegDist(B, C, D)), min(pointSegDist(C, A, B), pointSegDist(D, A, B)))
}

struct GapPairs {
    var nonadj: [(Int, Int)] = []
    var far: [(Int, Int)] = []
    let E: [(Int, Int)]
    init(_ A: CertAsset) {
        E = A.E
        let n = E.count
        for i in 0..<n {
            for j in (i + 1)..<n {
                let share = E[i].0 == E[j].0 || E[i].0 == E[j].1 || E[i].1 == E[j].0 || E[i].1 == E[j].1
                if share { continue }
                nonadj.append((i, j))
                let ri = A.ring[i], rj = A.ring[j]
                let same = ri.0 == rj.0
                let m = ri.2
                let sep = min(((ri.1 - rj.1) % m + m) % m, ((rj.1 - ri.1) % m + m) % m)
                if !same || sep >= 5 { far.append((i, j)) }
            }
        }
    }
    func minGap(_ B: [V2], _ which: [(Int, Int)]) -> Double {
        var g = Double.infinity
        for (i, j) in which {
            let v = segSegDist(B[E[i].0], B[E[i].1], B[E[j].0], B[E[j].1])
            if v < g { g = v }
        }
        return g
    }
}

func replayFill(_ D: [V2], _ N: [V2], _ M: [V2], _ f: Double) -> [V2] {
    if f <= 0.5 {
        let t = f / 0.5
        return (0..<N.count).map { D[$0] + (N[$0] - D[$0]) * t }
    }
    let t = (f - 0.5) / 0.5
    return (0..<N.count).map { N[$0] + (M[$0] - N[$0]) * t }
}

// MARK: - C4 / C5 helpers

func polyAreaQuadratic(_ P0: [V2], _ P1: [V2]) -> (Double, Double, Double) {
    let n = P0.count
    var a0 = 0.0, a1 = 0.0, a2 = 0.0
    for i in 0..<n {
        let j = (i + 1) % n
        let d = P1[i] - P0[i], dn = P1[j] - P0[j]
        a0 += cross2(P0[i], P0[j])
        a1 += cross2(P0[i], dn) + cross2(d, P0[j])
        a2 += cross2(d, dn)
    }
    return (0.5 * a0, 0.5 * a1, 0.5 * a2)
}

func quadMin(_ A0: Double, _ A1: Double, _ A2: Double, _ end0: Double, _ end1: Double) -> Double {
    var c = [end0, end1]
    if A2 > 0 {
        let v = -A1 / (2 * A2)
        if v > 0 && v < 1 { c.append(A0 + A1 * v + A2 * v * v) }
    }
    return c.min()!
}

func pcaStd(_ Q: [V2]) -> (Double, Double) {
    let m = mean(Q)
    var sxx = 0.0, sxy = 0.0, syy = 0.0
    for p in Q {
        let d = p - m
        sxx += d.x * d.x
        sxy += d.x * d.y
        syy += d.y * d.y
    }
    let k = Double(Q.count - 1)
    let (l0, l1) = symEig2(sxx / k, sxy / k, syy / k)
    return (l0.squareRoot(), l1.squareRoot())
}

func ringGap(_ Q: [V2], minsep: Int = 5) -> Double {
    let n = Q.count
    var g = Double.infinity
    for i in 0..<n {
        for j in (i + 1)..<n {
            let sep = min(((i - j) % n + n) % n, ((j - i) % n + n) % n)
            if sep < minsep { continue }
            let v = segSegDist(Q[i], Q[(i + 1) % n], Q[j], Q[(j + 1) % n])
            if v < g { g = v }
        }
    }
    return g
}

/// sqrt of the eigenvalues (ascending) of the area second-moment tensor about the centroid
func areaMomentStd(_ Q: [V2]) -> (Double, Double) {
    let n = Q.count
    var A2 = 0.0, sx = 0.0, sy = 0.0, Ixx = 0.0, Iyy = 0.0, Ixy = 0.0
    for i in 0..<n {
        let p = Q[i], q = Q[(i + 1) % n]
        let cr = p.x * q.y - q.x * p.y
        A2 += cr
        sx += (p.x + q.x) * cr
        sy += (p.y + q.y) * cr
        Ixx += (p.x * p.x + p.x * q.x + q.x * q.x) * cr
        Iyy += (p.y * p.y + p.y * q.y + q.y * q.y) * cr
        Ixy += (p.x * q.y + 2 * p.x * p.y + 2 * q.x * q.y + q.x * p.y) * cr
    }
    let cx = sx / (3 * A2), cy = sy / (3 * A2)
    let a = A2 / 2
    let (l0, l1) = symEig2(Ixx / 12.0 / a - cx * cx, Ixy / 24.0 / a - cx * cy, Iyy / 12.0 / a - cy * cy)
    return (max(l0, 0).squareRoot(), max(l1, 0).squareRoot())
}

func closestOnPoly(_ x: V2, _ Q: [V2]) -> (V2, Double) {
    var best = Double.infinity
    var bc = V2.zero
    let n = Q.count
    for e in 0..<n {
        let a = Q[e], ab = Q[(e + 1) % n] - a
        let t = min(max((x - a).dot(ab) / max(ab.dot(ab), 1e-300), 0.0), 1.0)
        let c = a + t * ab
        let d = (x - c).norm
        if d < best { best = d; bc = c }
    }
    return (bc, best)
}

/// hole shape of H1 against a similar copy of H0, relative to sqrt(area(H1)) (vertex Umeyama and ICP curve residual)
func shapeResidual(_ H0: [V2], _ H1: [V2], iters: Int = 30) -> JSON {
    let size = abs(shoelace(H1)).squareRoot()
    var (s, R, t) = umeyama(H0, H1)
    var vr2 = 0.0
    for i in 0..<H0.count { vr2 += (s * R.apply(H0[i]) + t - H1[i]).norm2 }
    let vrms = (vr2 / Double(H0.count)).squareRoot()
    for _ in 0..<iters {
        let Q = H0.map { s * R.apply($0) + t }
        let Cq = H1.map { closestOnPoly($0, Q).0 }
        let back = Cq.map { R.transposed.apply($0 - t) / s }
        (s, R, t) = umeyama(back, H1)
    }
    let Q = H0.map { s * R.apply($0) + t }
    let d = H1.map { closestOnPoly($0, Q).1 }
    let dm = d.max()!
    let drms = (d.map { $0 * $0 }.reduce(0, +) / Double(d.count)).squareRoot()
    return .obj([("vertexRms", .num(vrms / size)), ("curveRms", .num(drms / size)), ("curveMax", .num(dm / size)),
                 ("curveMax_mm", .num(dm * 1e3)), ("scale", .num(s))])
}

func pairRatioDev(_ B0: [V2], _ B1: [V2], _ ids: [Int], _ target: Double) -> Double? {
    var best: Double? = nil
    for a in 0..<ids.count {
        for b in (a + 1)..<ids.count {
            let d0 = (B0[ids[a]] - B0[ids[b]]).norm
            if !(d0 > 1e-9) { continue }
            let d1 = (B1[ids[a]] - B1[ids[b]]).norm
            let v = abs(d1 / d0 / target - 1)
            best = max(best ?? v, v)
        }
    }
    return best
}

// MARK: - neck frame (independent re-implementation)

struct Junction {
    let O: V2
    let uJ: Double, uJwalk: Double, a1: Double, a2: Double, hwr: Double, hK: Double, uK: Double, uR: Double
    let neck: [Int]
}

func junction(_ A: CertAsset, _ betaJ: Double, rootwidth: Bool = false, flankRule: Bool = true) -> Junction? {
    guard let (r0, r1) = A.root else { return nil }
    let P = A.N
    let n = A.outer.count
    let O = (P[A.lips[0]] + P[A.lips[1]]) / 2
    let u = (0..<n).map { (P[$0] - O).dot(A.ax) }
    let w = (0..<n).map { (P[$0] - O).dot(A.pp) }
    let hwr = 0.5 * (P[r0] - P[r1]).norm
    let kl = A.knot + A.lips
    let hK = kl.map { abs(w[$0]) }.max()!
    let ref = rootwidth ? hwr : hK
    var uJs: [Double] = []
    var walked: [Int] = []
    for (start, step) in [(r0, -1), (r1, 1)] {
        var j = start
        var ok = false
        for _ in 0..<(n / 4) {
            j = ((j + step) % n + n) % n
            if abs(w[j]) >= betaJ * ref {
                uJs.append(u[j])
                ok = true
                break
            }
            walked.append(j)
        }
        if !ok { return nil }
    }
    let neck = A.nozVertices + walked
    let a1 = neck.map { abs(w[$0]) }.max()!
    let uJw = uJs.max()!
    var uJf = uJw
    if !rootwidth && flankRule {
        let ns = Set(neck)
        var fl: [Double] = []
        for i in 0..<A.nb where !ns.contains(i) {
            let ua = (P[i] - O).dot(A.ax)
            let wa = abs((P[i] - O).dot(A.pp))
            if wa > 2 * a1 && ua > uJw { fl.append(ua) }
        }
        if let m = fl.max() { uJf = m }
    }
    return Junction(O: O, uJ: uJf, uJwalk: uJw, a1: a1, a2: 2 * a1, hwr: hwr, hK: hK, uK: kl.map { u[$0] }.min()!,
                    uR: max(u[r0], u[r1]), neck: neck)
}

/// decision-5 deflated map of the normal boundary in closed form (not the generator's NeckFrameMap)
func designDeflated(_ A: CertAsset, _ jn: Junction, Lb: Double, Lk: Double, sigmaB: Double, sigmaN: Double, sigmaNeck: Double) -> [V2]? {
    let loR = jn.uR - Lk
    if !(jn.uJ < loR) { return nil }
    let loB = jn.uJ - Lb
    return (0..<A.nb).map { i in
        let R = A.N[i] - jn.O
        let u = R.dot(A.ax), w = R.dot(A.pp)
        let h = sigmaB * u + (sigmaNeck - sigmaB) * (intSmooth(u, loB, Lb) - intSmooth(0.0, loB, Lb))
            + (sigmaN - sigmaNeck) * (intSmooth(u, loR, Lk) - intSmooth(0.0, loR, Lk))
        let t = smooth((u - loB) / Lb)
        let sz = sigmaNeck + (sigmaN - sigmaNeck) * smooth((u - loR) / Lk)
        let r = abs(w)
        let g = sz * r + (sigmaB - sz) * intSmooth(r, jn.a1, jn.a1)
        let G = sgn(w) * ((1 - t) * sigmaB * r + t * g)
        return jn.O + h * A.ax + G * A.pp
    }
}

// MARK: - main entry

struct CertOptions {
    var mode = "generator"
    var sidecar: JSON? = nil
    var reference: JSON? = nil
    var sigmaB: Double? = nil
    /// product (default) or compat, see the file header
    var rules: CertRules = .product
    /// SSF-Q67 design (never read from the sidecar): lambda fraction and whether C11 and C12 apply
    var lambdaFraction = CERT_LAMBDA_FRACTION
    var neckMax = true
}

enum CertRules: String {
    case product, compat
}

let HOLE_RATIO_EXACT_TOL = 1e-9

private func argmin(_ a: [Double]) -> Int {
    var k = 0
    for i in 1..<max(a.count, 1) where a[i] < a[k] { k = i }
    return k
}

private func argmax(_ a: [Double]) -> Int {
    var k = 0
    for i in 1..<max(a.count, 1) where a[i] > a[k] { k = i }
    return k
}

func certify(_ asset: JSON, _ opt: CertOptions) -> JSON {
    let A = CertAsset(asset)
    let nb = A.nb
    let gen = opt.mode == "generator"
    var ck: [(String, JSON)] = []
    var rp: [(String, JSON)] = []
    let XD = A.mat(A.D), XN = A.mat(A.N), XM = A.mat(A.M)
    let T = A.T
    let aN = triArea(XN, T)
    let npos = aN.filter { $0 > 0 }.count, nneg = aN.filter { $0 < 0 }.count
    let majority: Double = npos >= nneg ? 1 : -1
    let normalOK = aN.allSatisfy { ($0 > 0 ? 1.0 : -1.0) == majority && $0 != 0 }
    var passed: [String: Bool] = [:]

    // C1
    var c1: [(String, JSON)] = []
    var c1bad = 0
    for (lab, X0, X1, f0, f1) in [("DN", XD, XN, 0.0, 0.5), ("NM", XN, XM, 0.5, 1.0)] {
        let (m, tm) = chordTriangleMin(X0, X1, T, majority)
        let i = argmin(m)
        let np = m.filter { $0 <= 0 }.count
        c1bad += np
        let ratio = zip(m, aN).map { 0.5 * $0 / abs($1) }.min()!
        c1.append((lab, .obj([("minTri_mm2", .num(0.5 * m[i] * 1e6)), ("triangle", .int(i)), ("t", .num(tm[i])),
                              ("fill", .num(f0 + (f1 - f0) * tm[i])), ("nonPositive", .int(np)), ("minChordAreaRatio", .num(ratio))])))
    }
    passed["C1"] = normalOK && c1bad == 0
    ck.append(("C1", .obj([("passed", .bool(passed["C1"]!)), ("normalOrientationConsistent", .bool(normalOK))] + c1)))

    // C2
    var c2: [(String, JSON)] = []
    var c2bad = 0
    for (lab, X1) in [("DN", XD), ("NM", XM)] {
        let lam = affineSymMin(XN, X1, T)
        let np = lam.filter { $0 <= 0 }.count
        c2bad += np
        c2.append((lab, .obj([("lambdaMin", .num(lam.min()!)), ("triangle", .int(argmin(lam))), ("nonPositive", .int(np))])))
    }
    let c2ok = c2bad == 0
    ck.append(("C2", .obj([("allPositive", .bool(c2ok))] + c2)))

    // C3
    func contactsJSON(_ h: [Contact]) -> JSON {
        let order = h.indices.sorted { h[$0].t != h[$1].t ? h[$0].t < h[$1].t : $0 < $1 }
        return .obj([("count", .int(h.count)), ("first", .array(order.prefix(5).map { k in
            .obj([("t", .num(h[k].t)), ("vertex", .int(h[k].vertex)), ("edge", .ints([h[k].edge.0, h[k].edge.1])), ("u", .num(h[k].u))])
        }))])
    }
    let hitsDN = ccdContacts(A.N, A.D, A.E, nb)
    let hitsNM = ccdContacts(A.N, A.M, A.E, nb)
    let gp = GapPairs(A)
    var gNA: [Double] = [], gFar: [Double] = []
    for k in 0..<NFILL {
        let B = replayFill(A.D, A.N, A.M, Double(k) / Double(NFILL - 1))
        gNA.append(gp.minGap(B, gp.nonadj))
        gFar.append(gp.minGap(B, gp.far))
    }
    let base = gp.minGap(A.N, gp.nonadj)
    passed["C3"] = hitsDN.isEmpty && hitsNM.isEmpty && base > 0
    ck.append(("C3", .obj([("passed", .bool(passed["C3"]!)), ("contactsDN", contactsJSON(hitsDN)), ("contactsNM", contactsJSON(hitsNM)),
                           ("normalSimple", .bool(base > 0)), ("minNonAdjacentGap_mm", .num(gNA.min()! * 1e3)),
                           ("minNonAdjacentGapFill", .num(Double(argmin(gNA)) / Double(NFILL - 1))),
                           ("minRingSep5Gap_mm", .num(gFar.min()! * 1e3)),
                           ("minRingSep5GapFill", .num(Double(argmin(gFar)) / Double(NFILL - 1))),
                           ("ringSep5Gap_mm_D_N_M", .nums([gFar[0] * 1e3, gFar[NFILL / 2] * 1e3, gFar[NFILL - 1] * 1e3]))])))

    // C4
    func netQuad(_ P0: [V2], _ P1: [V2]) -> (Double, Double, Double) {
        var t0 = 0.0, t1 = 0.0, t2 = 0.0
        for L in A.loops {
            let ids = A.ids(L)
            let q = polyAreaQuadratic(A.pts(P0, ids), A.pts(P1, ids))
            let s = sgn(shoelace(A.pts(A.N, ids))) * (L.kind == "outer" ? 1.0 : -1.0)
            t0 += s * q.0
            t1 += s * q.1
            t2 += s * q.2
        }
        return (t0, t1, t2)
    }
    var mono: [(String, JSON)] = []
    var monoOK = true
    for (lab, P0, P1) in [("DN", A.D, A.N), ("NM", A.N, A.M)] {
        let (_, a1, a2) = netQuad(P0, P1)
        let inc = a1 > 0 && a1 + 2 * a2 > 0
        monoOK = monoOK && inc
        mono.append((lab, .obj([("dA_dt_start", .num(a1)), ("dA_dt_end", .num(a1 + 2 * a2)), ("monotoneIncreasing", .bool(inc))])))
    }
    let (tabs, terr) = AreaTables.build(AreaTables.regions(A.d), A.D, A.N, A.M)
    let An = A.net(A.N)
    passed["C4"] = monoOK && terr == nil
    let terrJSON: JSON = terr.map { .obj([("region", .string($0.region)), ("index", .int($0.index)), ("relDrop", .num($0.relDrop)), ("tol", .num($0.tol))]) } ?? .null
    ck.append(("C4", .obj([("passed", .bool(passed["C4"]!)), ("netRatio_D_M", .nums([A.net(A.D) / An, A.net(A.M) / An])),
                           ("chords", .obj(mono)), ("areaTableError", terrJSON),
                           ("areaTableWorstRelDrop", .obj((tabs ?? []).map { ($0.name, .num($0.worstRelDrop)) }))])))

    // C5
    let holes = A.holes
    let outerN = abs(shoelace(A.pts(A.N, A.ids(A.outer))))
    let lstd0 = A.lambdaStds[0]
    let frac = opt.lambdaFraction
    let rhoA0 = pow(frac * (A.d["lambdaMax"]?.double ?? .nan) / lstd0, 2)
    let shares = holes.map { abs(shoelace(A.pts(A.N, A.ids($0)))) / outerN }
    let totalShare = shares.reduce(0, +)
    let useTotal = opt.rules == .product
    var holeRep: [[(String, JSON)]] = []
    var areaPos = true
    var holeRatioM: [Double] = [], amMinor: [Double] = [], gapRatio: [Double] = [], tubes: [Double] = []
    for (hi, L) in holes.enumerated() {
        let ids = A.ids(L)
        let HN = A.pts(A.N, ids), HM = A.pts(A.MS, ids), HD = A.pts(A.D, ids)
        let hn = abs(shoelace(HN))
        let s = sgn(shoelace(HN))
        var mins: [Double] = []
        for (P0, P1) in [(HD, HN), (HN, HM)] {
            let q = polyAreaQuadratic(P0, P1)
            mins.append(quadMin(s * q.0, s * q.1, s * q.2, s * shoelace(P0), s * shoelace(P1)))
        }
        let hm = abs(shoelace(HM)), hd = abs(shoelace(HD))
        let sN = pcaStd(HN), sM = pcaStd(HM)
        let gN = ringGap(HN), gM = ringGap(HM)
        let pos = mins.min()! > 1e-9 * hn
        areaPos = areaPos && pos
        var h: [(String, JSON)] = [("start", .int(L.start)), ("holeRatio_D", .num(hd / hn)), ("holeRatio_M", .num(hm / hn)),
                                   ("minPathArea_mm2", .num(mins.min()! * 1e6)), ("pcaStd_mm_N", .nums([sN.0 * 1e3, sN.1 * 1e3])),
                                   ("pcaStd_mm_M", .nums([sM.0 * 1e3, sM.1 * 1e3])), ("pcaMinorRatio", .num(sM.0 / sN.0)),
                                   ("aspect_N", .num(sN.0 > 0 ? sN.1 / sN.0 : .infinity)), ("aspect_M", .num(sM.0 > 0 ? sM.1 / sM.0 : .infinity)),
                                   ("ringGap5_mm_N", .num(gN * 1e3)), ("ringGap5_mm_M", .num(gM * 1e3)), ("ringGap5Ratio", .num(gM / gN))]
        let f = useTotal ? totalShare : shares[hi]
        let rt = certRhoTube(f, rhoA0)
        tubes.append(rt)
        h.append(("holeShare_N", .num(shares[hi])))
        if useTotal { h.append(("holeShareForTube", .num(f))) }
        h.append(("rhoTube", .num(rt)))
        var minorR = 0.0
        if abs(shoelace(HM)) > 1e-9 * abs(shoelace(HN)) && sgn(shoelace(HM)) == sgn(shoelace(HN)) {
            let m0 = areaMomentStd(HN), m1 = areaMomentStd(HM)
            minorR = m1.0 / m0.0
            h.append(("areaMomentMinorRatio", .num(minorR)))
            h.append(("areaMomentAspect_N_M", .nums([m0.1 / m0.0, m1.0 > 0 ? m1.1 / m1.0 : .infinity])))
            h.append(("shapeVsSimilarN", shapeResidual(HN, HM)))
        } else {
            h.append(("areaMomentMinorRatio", .num(0)))
            h.append(("areaMomentAspect_N_M", .array([.null, .null])))
            h.append(("shapeVsSimilarN", .null))
        }
        holeRatioM.append(hm / hn)
        amMinor.append(minorR)
        gapRatio.append(gM / gN)
        holeRep.append(h)
    }
    var c5: [(String, JSON)] = []
    if gen, let sc = opt.sidecar {
        let prm = sc["params"]!
        let rhoH = prm["rho_H"]!.double
        let rhoList = tubes.map { max(rhoH, $0) }
        for i in 0..<holeRep.count { holeRep[i].append(("targetRhoHEff", .num(rhoList[i]))) }
        let band = zip(holeRatioM, rhoList).allSatisfy { abs($0 - $1) <= 0.005 }
        let exactDev = zip(holeRatioM, rhoList).map { abs($0 - $1) }
        let exactOK = exactDev.allSatisfy { $0 < HOLE_RATIO_EXACT_TOL }
        // the sidecar's declaration of the port rules against the certifier's rules
        let decTotal = prm["port_totalHoleShare"].flatMap { $0.isNull ? nil : $0.bool }
        let decKappa = prm["port_kappaFromCorrectedSm"].flatMap { $0.isNull ? nil : $0.bool }
        let declOK = decTotal.map { $0 == useTotal } != false && (opt.rules == .compat || decKappa != false)
        var declaredMatch: JSON = .null
        if let dec = sc["rhoHEff"], !dec.isNull {
            let dv = dec.array.map { $0.double }
            declaredMatch = .bool(zip(rhoList, dv).allSatisfy { abs($0 - $1) < 1e-12 })
        }
        // placement: c + e^{s_m/2} (c_j - c), c the normal material area centroid
        var cs = V2.zero, ars = 0.0
        for (k, t) in T.enumerated() {
            cs += ((XN[t.0] + XN[t.1] + XN[t.2]) / 3.0) * aN[k]
            ars += aN[k]
        }
        let cmat = cs / ars
        let esc = exp(0.5 * sc["s_m"]!.double)
        let oids = A.ids(A.outer)
        let (sU, RU, tU) = umeyama(A.pts(A.N, oids), A.pts(A.MS, oids))
        var placeOK = true
        for (i, L) in holes.enumerated() {
            let ids = A.ids(L)
            let cN = polyCentroid(A.pts(A.N, ids)), cM = polyCentroid(A.pts(A.MS, ids))
            let size = abs(shoelace(A.pts(A.N, ids))).squareRoot()
            let dev = (cM - (cmat + esc * (cN - cmat))).norm / size
            let devU = (cM - (sU * RU.apply(cN) + tU)).norm / size
            holeRep[i].append(("placement", .obj([("devRel", .num(dev)), ("dev_mm", .num(dev * size * 1e3)), ("outerUmeyamaDevRel", .num(devU)),
                                                   ("outerUmeyamaDev_mm", .num(devU * size * 1e3)), ("centroidShift_mm", .num((cM - cN).norm * 1e3)),
                                                   ("sqrtHoleArea_mm", .num(size * 1e3))])))
            placeOK = placeOK && dev <= HOLE_PLACEMENT_TOL
        }
        let slit = zip(amMinor, gapRatio).contains { $0 < 0.6 || $1 < 0.6 }
        c5 = [("holes", .array(holeRep.map { .obj($0) })), ("allHoleAreasPositive", .bool(areaPos)), ("declaredRhoHEffMatches", declaredMatch),
              ("rhoHDeclared", .num(rhoH)), ("rhoHIsDesignDefault", .bool(abs(rhoH - RHO_H_DESIGN) < 1e-12)),
              ("sidecarSwitches", .obj([("tube", prm["tube"] ?? .bool(true)), ("sink", prm["sink"] ?? .bool(true))])),
              ("placementOK", .bool(placeOK)), ("materialCentroid", v2JSONc(cmat)), ("targetBandOK", .bool(band)), ("slitWarning", .bool(slit)),
              ("certRules", .string(opt.rules.rawValue)), ("holeShareRule", .string(useTotal ? "total" : "perHole")),
              ("sidecarRuleDeclaration", .obj([("port_totalHoleShare", decTotal.map { .bool($0) } ?? .null),
                                               ("port_kappaFromCorrectedSm", decKappa.map { .bool($0) } ?? .null)])),
              ("ruleDeclarationOK", .bool(declOK)), ("holeRatioExactDev", .nums(exactDev)),
              ("holeRatioExactOK", opt.rules == .product ? .bool(exactOK) : .null)]
        passed["C5"] = areaPos && band && placeOK && !slit && declOK && (opt.rules == .compat || exactOK)
    } else {
        c5 = [("holes", .array(holeRep.map { .obj($0) })), ("allHoleAreasPositive", .bool(areaPos))]
        passed["C5"] = areaPos
    }
    c5.append(("passed", .bool(passed["C5"]!)))
    ck.append(("C5", .obj(c5)))

    // C6
    let nOut = A.outer.count
    let expV = [nOut - 3, nOut - 2, nOut - 1, 0, 1, 2]
    var rolesOK = A.nozVertices == expV && A.lips == [nOut - 1, 0] && A.knot == [nOut - 2, 1] && A.root.map { $0 == (nOut - 3, 2) } == true
    if let ref = opt.reference {
        let R = CertAsset(ref)
        let rootSame = (R.root == nil && A.root == nil) || (R.root != nil && A.root != nil && R.root! == A.root!)
        rolesOK = rolesOK && R.noz == A.noz && rootSame
    }
    let kl = A.knot + A.lips
    var pairs: [(Int, Int)] = []
    for a in 0..<kl.count { for b in (a + 1)..<kl.count { pairs.append((kl[a], kl[b])) } }
    let bodyScale = (A.net(A.MS) / An).squareRoot()   // SSF-Q67: body scale of M_SSF
    let ratios = pairs.map { (A.M[$0.0] - A.M[$0.1]).norm / (A.N[$0.0] - A.N[$0.1]).norm }
    let simDev = ratios.map { abs($0 / bodyScale - 1) }.max()!
    var order: [(String, JSON)] = []
    var axisOK = true, orderOK = true
    for (lab, B) in [("D", A.D), ("N", A.N), ("M", A.M)] {
        let uk = kl.map { B[$0].dot(A.ax) }.min()!
        let ur = A.root.map { max(B[$0.0].dot(A.ax), B[$0.1].dot(A.ax)) } ?? .nan
        let lm = (B[A.lips[0]] + B[A.lips[1]]) / 2
        let rm = A.root.map { (B[$0.0] + B[$0.1]) / 2 } ?? lm
        let axisDot = (lm - rm).dot(A.ax) / (lm - rm).norm
        axisOK = axisOK && axisDot > 0
        orderOK = orderOK && (uk - ur) * 1e3 > 0
        order.append((lab, .obj([("u_k_minus_u_r_mm", .num((uk - ur) * 1e3)), ("axisDot", .num(axisDot))])))
    }
    passed["C6"] = gen ? (rolesOK && orderOK && axisOK && simDev < 1e-3) : (rolesOK && orderOK && axisOK)
    ck.append(("C6", .obj([("passed", .bool(passed["C6"]!)), ("knotSimilarityGated", .bool(gen)), ("rolesUnchanged", .bool(rolesOK)),
                           ("knotBlockSimilarityDev", .num(simDev)), ("bodyScale", .num(bodyScale)), ("knotBlockPairRatios", .nums(ratios)),
                           ("orderAndAxis", .obj(order)), ("orderOK", .bool(orderOK)), ("axisOK", .bool(axisOK))])))

    if let ref = opt.reference {
        var diff: [String] = []
        for (k, v) in ref.object where k != "keyframes" && k != "areaTables" {
            if asset[k] == nil || asset[k]! != v { diff.append(k) }
        }
        if ref["keyframes"]!["standard"]! != asset["keyframes"]!["standard"]! { diff.append("keyframes.standard") }
        if Set(asset.keys) != Set(ref.keys) { diff.append("keyset") }
        rp.append(("fieldsChangedVersusNormal", .array(diff.map { .string($0) })))
    }

    // C7 and C8 (generator only). Review S1: in generator mode a missing sidecar fails C7 and C8 instead of dropping them,
    // and C11 and C12 run without it (they read no sidecar constant)
    let fdBeta = FRAME_DEFAULTS[0].1, fdLb = FRAME_DEFAULTS[1].1, fdLk = FRAME_DEFAULTS[2].1
    let jnG: Junction? = gen ? junction(A, fdBeta) : nil
    var frameAtDefault = false
    if gen && opt.sidecar == nil {
        passed["C7"] = false
        passed["C8"] = false
        ck.append(("C7", .obj([("passed", .bool(false)), ("sidecarMissing", .bool(true)), ("junctionFound", .bool(jnG != nil))])))
        ck.append(("C8", .obj([("passed", .bool(false)), ("sidecarMissing", .bool(true)), ("frameConstantsAtDesignDefault", .bool(false))])))
    }
    if gen, let sc = opt.sidecar {
        let prm = sc["params"]!
        let jn = jnG
        var c7: [(String, JSON)] = [("junctionFound", .bool(jn != nil)), ("frameConstants", .string("design defaults"))]
        var c7ok = jn != nil
        if let jn = jn {
            var slab = 0, slabW = 0, band = 0
            let Lk7 = fdLk * jn.hK
            let Lb = fdLb * 2 * jn.a1
            for x in XN {
                let R = x - jn.O
                let u = R.dot(A.ax), w = abs(R.dot(A.pp))
                if u > jn.uJ && w > jn.a2 { slab += 1 }
                if u > jn.uJwalk && w > jn.a2 { slabW += 1 }
                if u > jn.uJ - Lb && u <= jn.uJ && w > jn.a2 { band += 1 }
            }
            let flanked = jn.uJ >= jn.uR - Lk7
            let neckSc = sc["neck"]
            let matches = neckSc.map { abs(jn.uJ - ($0["uJ"]?.double ?? .nan)) < 1e-12 && abs(jn.a1 - ($0["a1"]?.double ?? .nan)) < 1e-12 } ?? false
            c7 += [("slabContamination", .int(slab)), ("slabContaminationAtWalkJunction", .int(slabW)), ("neckFlanked", .bool(flanked)),
                   ("bandLateralPoints", .int(band)), ("uJ_mm", .num(jn.uJ * 1e3)), ("uJ_walk_mm", .num(jn.uJwalk * 1e3)),
                   ("a1_mm", .num(jn.a1 * 1e3)), ("matchesSidecar", .bool(matches))]
            c7ok = c7ok && slab == 0 && !flanked
        }
        let kapJ = sc["kappa"]!
        let kap: [Double] = { if case .array = kapJ { return kapJ.array.map { $0.double } } else { return holes.map { _ in kapJ.double } } }()
        let sm = sc["s_m"]!.double
        let law = (prm["sink"]?.bool ?? true) ? kap.map { exp(-$0 * sm) } : holes.map { _ in exp(sm) }
        let lawDev = zip(holeRatioM, law).map { abs($0 - $1) }
        c7 += [("holeLawTarget", .nums(law)), ("holeLawDev", .nums(lawDev))]
        c7ok = c7ok && lawDev.allSatisfy { $0 <= 0.005 }
        passed["C7"] = c7ok
        c7.append(("passed", .bool(c7ok)))
        ck.append(("C7", .obj(c7)))

        let lstd = A.lambdaStds
        let lamOK = lstd.count == 1 && A.d["lambdaMax"] != nil
        var c8: [(String, JSON)] = [("lambdaStd", .nums(lstd)), ("lambdaMax", .opt(A.d["lambdaMax"]?.double))]
        var c8ok = false
        if lamOK {
            let rhoA = pow(frac * A.d["lambdaMax"]!.double / lstd[0], 2)
            let sigB = 1.0 / lstd[0]
            let netM = A.net(A.MS) / An           // SSF-Q67: M_SSF
            c8 += [("netRatio_Mactual", .num(A.net(A.M) / An)), ("lambdaFraction", .num(frac))]
            let sigNeck = pow(lstd[0], -0.5)
            let relDev = abs(netM / rhoA - 1)
            c8 += [("rho_A", .num(rhoA)), ("sigma_b", .num(sigB)), ("sigma_n", .num(CERT_SIGMA_N)), ("sigma_neck", .num(sigNeck)),
                   ("netRatio_M", .num(netM)), ("netRatioRelDev", .num(relDev))]
            let declared = abs(sc["rho_A"]!.double - rhoA) <= 1e-12 * rhoA && abs(sc["sigma_b"]!.double - sigB) <= 1e-12
                && abs(prm["sigma_n"]!.double - CERT_SIGMA_N) <= 1e-12 && abs((sc["sigma_neck"]?.double ?? .nan) - sigNeck) <= 1e-12
            c8.append(("declaredMatchesDesign", .bool(declared)))
            let knotDev = pairRatioDev(A.N, A.D, kl, CERT_SIGMA_N)
            c8.append(("knotBlockSimilarityDev", .opt(knotDev)))
            var bodyDev: Double? = nil, neckDev: Double? = nil, mapDev: Double? = nil
            if let jn = jn {
                let Lb = fdLb * 2 * jn.a1
                let Lk = fdLk * jn.hK
                let uN = A.N.map { ($0 - jn.O).dot(A.ax) }
                let wN = A.N.map { abs(($0 - jn.O).dot(A.pp)) }
                let body = (0..<nb).filter { uN[$0] < jn.uJ - Lb }
                let klSet = Set(kl)
                let core = jn.neck.filter { !klSet.contains($0) && jn.uJ <= uN[$0] && uN[$0] <= jn.uR - Lk && wN[$0] <= jn.a1 }
                c8.append(("nozzleRegionSimilarityDev", .opt(pairRatioDev(A.N, A.D, A.nozVertices, CERT_SIGMA_N))))
                c8.append(("bodyVertices", .int(body.count)))
                bodyDev = body.count >= 3 ? pairRatioDev(A.N, A.D, body, sigB) : nil
                c8.append(("bodySimilarityDev", .opt(bodyDev)))
                c8.append(("neckBodyVertices", .ints(core)))
                neckDev = core.count >= 2 ? pairRatioDev(A.N, A.D, core, sigNeck) : 0.0
                c8.append(("neckBodySimilarityDev", .opt(neckDev)))
                c8.append(("neckBodyVacuous", .bool(core.count < 2)))
                if let Fd = designDeflated(A, jn, Lb: Lb, Lk: Lk, sigmaB: sigB, sigmaN: CERT_SIGMA_N, sigmaNeck: sigNeck) {
                    let err = (0..<nb).map { (A.D[$0] - Fd[$0]).norm }
                    let neckreg = (0..<nb).filter { uN[$0] >= jn.uJ && wN[$0] <= jn.a1 }
                    mapDev = err.max()! / jn.a1
                    c8 += [("designMapDev", .opt(mapDev)), ("designMapDevAt", .int(argmax(err))),
                           ("designMapDevNeckRegion", .num((neckreg.map { err[$0] }.max() ?? .nan) / jn.a1)),
                           ("designMapNeckRegionVertices", .int(neckreg.count))]
                } else {
                    c8.append(("designMapDev", .null))
                }
            } else {
                c8 += [("bodySimilarityDev", .null), ("neckBodySimilarityDev", .null), ("designMapDev", .null)]
            }
            let declaredFrame: [(String, Double)] = FRAME_DEFAULTS.map { ($0.0, prm[$0.0]?.double ?? $0.1) }
                + [("sigma_n", prm["sigma_n"]?.double ?? .nan), ("sigma_neck", sc["sigma_neck"]?.double ?? .nan),
                   ("lambda_fraction", prm["lambda_fraction"]?.double ?? 0.985)]
            let designFrame: [Double] = FRAME_DEFAULTS.map { $0.1 } + [CERT_SIGMA_N, sigNeck, frac]
            let atDefault = zip(declaredFrame, designFrame).allSatisfy { abs($0.1 - $1) < 1e-12 }
            c8.append(("frameConstantsDeclared", .obj(declaredFrame.map { ($0.0, .num($0.1)) })))
            c8.append(("frameConstantsAtDesignDefault", .bool(atDefault)))
            frameAtDefault = atDefault
            c8ok = declared && atDefault && relDev < C8_TOL && (knotDev.map { $0 < C8_TOL } ?? false) && (neckDev.map { $0 < C8_TOL } ?? false)
                && (bodyDev.map { $0 < C8_TOL } ?? false) && (mapDev.map { $0 < C8_TOL } ?? false)
        }
        passed["C8"] = c8ok
        c8.append(("passed", .bool(c8ok)))
        ck.append(("C8", .obj(c8)))
    }

    // C11 and C12 (SSF-Q67 design): required whenever the design has the neck term or the asset carries
    // maxNeckDisplacement, with or without a sidecar (review S1)
    if gen && (opt.neckMax || A.hasNeckField) {
        let c1NM = ck.first { $0.0 == "C1" }!.1["NM"]!["minChordAreaRatio"]!.double
        var (c11, c11ok, c12, c12ok) = neckChecks(A, jnG, frac: frac, An: An, XN: XN, c1NM: c1NM)
        c11.append(("sidecarMissing", .bool(opt.sidecar == nil)))
        c11.append(("frameConstantsAtDesignDefault", .bool(frameAtDefault)))
        c11ok = c11ok && frameAtDefault
        c11.append(("passed", .bool(c11ok)))
        c12.append(("passed", .bool(c12ok)))
        passed["C11"] = c11ok
        passed["C12"] = c12ok
        ck.append(("C11", .obj(c11)))
        ck.append(("C12", .obj(c12)))
    }

    // C9 and C10
    let jn9 = junction(A, CERT_BETA_J_DEFAULT)
    let sb9 = 1.0 / A.lambdaStds[0]
    let netExcess = (A.net(A.D) / An) / (sb9 * sb9)
    var c9: [(String, JSON)] = [("netExcess", .num(netExcess)), ("netExcessMax", .num(C9_NET_EXCESS)), ("bodyResidualMax", .num(C9_BODY_RESIDUAL))]
    var c9ok = false
    if let jn = jn9 {
        let neckset = Set(jn.neck)
        let bodyv = A.ids(A.outer).filter { !neckset.contains($0) }
        let (sfit, Rfit, tfit) = umeyama(A.pts(A.D, bodyv), A.pts(A.N, bodyv))
        let res = bodyv.map { (sfit * Rfit.apply(A.D[$0]) + tfit - A.N[$0]).norm }
        let rmax = res.max()!
        c9 += [("bodyResidualRel", .num(rmax / An.squareRoot())),
               ("bodyResidualRms_mm_normalScale", .num((res.map { $0 * $0 }.reduce(0, +) / Double(res.count)).squareRoot() * 1e3)),
               ("bodyResidualMax_mm_deflated", .num(rmax / sfit * 1e3)), ("bodyResidualAt", .int(bodyv[argmax(res)]))]
        func neckBody(_ B: [V2]) -> (Double, Double, Double) {
            let lm = (B[A.lips[0]] + B[A.lips[1]]) / 2
            let un = neckset.map { (B[$0] - lm).dot(A.ax) }
            let ub = bodyv.map { (B[$0] - lm).dot(A.ax) }
            let nl = -un.min()!
            let bl = ub.max()! - ub.min()!
            return (nl, bl, nl / bl)
        }
        let (nD, bD, rD) = neckBody(A.D), (nN, bN, rN) = neckBody(A.N)
        c9 += [("neckLength_mm_D", .num(nD * 1e3)), ("bodyLength_mm_D", .num(bD * 1e3)), ("neckOverBody_D", .num(rD)),
               ("neckOverBody_N", .num(rN)), ("neckLength_mm_N", .num(nN * 1e3)), ("bodyLength_mm_N", .num(bN * 1e3))]
        c9ok = netExcess <= C9_NET_EXCESS && rmax / An.squareRoot() <= C9_BODY_RESIDUAL
    }
    c9.append(("passed", .bool(c9ok)))
    let o10 = A.ids(A.outer)
    let outerRatioM = abs(shoelace(A.pts(A.M, o10))) / abs(shoelace(A.pts(A.N, o10)))
    let c10: JSON = .obj([("outerLoopAreaRatio_M", .num(outerRatioM)), ("passed", .bool(outerRatioM > 1.0))])
    if gen {
        passed["C9"] = c9ok
        passed["C10"] = outerRatioM > 1.0
        ck.append(("C9", .obj(c9)))
        ck.append(("C10", c10))
    } else {
        rp.append(("C9", .obj(c9)))
        rp.append(("C10", c10))
    }

    // report-only quantities
    let rD = zip(triArea(XD, T), aN).map { $0 / $1 }
    let iD = argmin(rD)
    let cen = (XN[T[iD].0] + XN[T[iD].1] + XN[T[iD].2]) / 3
    let sb = opt.sigmaB ?? opt.sidecar?["sigma_b"]?.double
    rp.append(("deflatedTriAreaRatio", .obj([("min", .num(rD.min()!)), ("median", .num(median(rD))), ("triangle", .int(iD)),
                                              ("centroidNormal_mm", .nums([cen.x * 1e3, cen.y * 1e3])),
                                              ("overCompressedFlag", sb.map { .bool(rD.min()! < $0 * $0 / 4) } ?? .null),
                                              ("threshold", sb.map { .num($0 * $0 / 4) } ?? .null)])))
    let rM = zip(triArea(XM, T), aN).map { $0 / $1 }
    rp.append(("maxTriAreaRatio", .obj([("min", .num(rM.min()!)), ("median", .num(median(rM))), ("max", .num(rM.max()!))])))
    let oN = abs(shoelace(A.pts(A.N, o10)))
    rp.append(("outerLoopAreaRatio", .obj([("D", .num(abs(shoelace(A.pts(A.D, o10))) / oN)), ("M", .num(outerRatioM)),
                                            ("holeShareOfOuter_N", .num(totalShare))])))
    rp.append(("deflatedKnotRestRatio", .num((A.D[A.knot[0]] - A.D[A.knot[1]]).norm / (A.N[A.knot[0]] - A.N[A.knot[1]]).norm)))

    // author-geometry contribution (design 8.3): max in X_mat (269 normalisation) relative to normal
    if let (r0, r1) = A.root {
        let lam269 = (A.net(A.MS) / An).squareRoot()   // SSF-Q67: body-basis 269 normalization
        let l0 = A.lips[0], l1 = A.lips[1], k0 = A.knot[0], k1 = A.knot[1]
        func dist(_ B: [V2], _ i: Int, _ j: Int) -> Double { (B[i] - B[j]).norm }
        func axial(_ B: [V2]) -> Double { ((B[l0] + B[l1]) / 2 - (B[r0] + B[r1]) / 2).norm }
        func qa(_ B: [V2]) -> Double { abs(shoelace([B[k0], B[l0], B[l1], B[k1]])) }
        var contrib: [(String, JSON)] = [
            ("scale269", .num(lam269)),
            ("rootWidth", .num(dist(A.M, r0, r1) / dist(A.N, r0, r1) / lam269)),
            ("neckSpecAxial", .num(axial(A.M) / axial(A.N) / lam269)),
            ("knotWidth", .num(dist(A.M, k0, k1) / dist(A.N, k0, k1) / lam269)),
            ("lipWidth", .num(dist(A.M, l0, l1) / dist(A.N, l0, l1) / lam269)),
            ("knotBlockArea", .num(qa(A.M) / qa(A.N) / (lam269 * lam269))),
            ("raw", .obj([("rootWidth", .num(dist(A.M, r0, r1) / dist(A.N, r0, r1))), ("knotWidth", .num(dist(A.M, k0, k1) / dist(A.N, k0, k1))),
                          ("lipWidth", .num(dist(A.M, l0, l1) / dist(A.N, l0, l1)))])),
            ("deflated", .obj([("rootWidth", .num(dist(A.D, r0, r1) / dist(A.N, r0, r1))), ("knotWidth", .num(dist(A.D, k0, k1) / dist(A.N, k0, k1))),
                               ("lipWidth", .num(dist(A.D, l0, l1) / dist(A.N, l0, l1))), ("neckSpecAxial", .num(axial(A.D) / axial(A.N)))])),
            ("mm_N", .obj([("rootWidth", .num(dist(A.N, r0, r1) * 1e3)), ("knotWidth", .num(dist(A.N, k0, k1) * 1e3)),
                           ("lipWidth", .num(dist(A.N, l0, l1) * 1e3)), ("neckSpecAxial", .num(axial(A.N) * 1e3))])),
        ]
        if let jn = jn9 {
            func span(_ B: [V2]) -> Double {
                let lm = (B[l0] + B[l1]) / 2
                return -jn.neck.map { (B[$0] - lm).dot(A.ax) }.min()!
            }
            contrib.append(("upperNeck_mm_N_D_Mraw", .nums([span(A.N) * 1e3, span(A.D) * 1e3, span(A.M) * 1e3])))
            contrib.append(("upperNeck", .num(span(A.M) / span(A.N) / lam269)))
        }
        rp.append(("authorContribution", .obj(contrib)))
    }

    let keys = ["C1", "C3", "C4", "C5", "C6"] + ["C7", "C8", "C9", "C10", "C11", "C12"].filter { passed[$0] != nil }
    let all = keys.allSatisfy { passed[$0]! }
    var out: [(String, JSON)] = [("mode", .string(opt.mode)), ("checks", .obj(ck)), ("report", .obj(rp)), ("passedAll", .bool(all))]
    if gen { out.append(("passedAllWithC2", .bool(all && c2ok))) }
    out.append(("failed", .array(keys.filter { !passed[$0]! }.map { .string($0) })))
    return .obj(out)
}

func v2JSONc(_ v: V2) -> JSON { .nums([v.x, v.y]) }
