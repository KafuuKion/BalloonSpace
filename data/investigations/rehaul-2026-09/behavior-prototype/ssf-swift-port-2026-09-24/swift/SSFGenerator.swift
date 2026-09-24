// SSF tri-state reference generator (decision 274), Swift port of
// candidate-tri-state-reference-ssf-2026-09-23/scripts/ssf_generator.py (second round and its review fixes).
//
// max: v = 0.5 (x - c) + grad phi (exterior Neumann BEM re-solved at every RK4 stage, SSFHoleBEM.swift), knot block
//   blended to the similarity about k, fixed-step RK4 from s = 0 to s_m, s_m corrected once by the measured net area;
//   per-hole rho_H_eff = max(rho_H, rho_tube(f)).
// deflated: lower-triangular neck-frame map (knot block sigma_n, neck body sigma_neck = lambda_std^(-1/2), body sigma_b).
// Only keyframes.deflated, keyframes.max and areaTables are replaced; every other field is the normal compile's.
//
// Product port rules (decision 274, orchestrator rulings), on by default, off in the comparison mode (`compat`):
//   * totalHoleShare: rho_tube takes f = total hole share of the outer loop (single hole unchanged);
//   * kappaFromCorrectedSm: kappa_j = -ln(rho_H_eff_j) / s_m with the net-area corrected s_m (Python: the uncorrected s0).
// Red-control faults (script level in Python, done there by patching modules) are explicit fields of GenFaults.
// No shape names, no per-shape constants.
//
// SSF-Q67 batch (2026-09-25; Q57 ruling, Q67, Q68), as ssf_generator.py: lambdaFraction (default 0.995) sets rho_A,
// LREF and S_B; neckMax (default on) adds Delta = F_M - A_body (F_M the neck-frame map with sigma_b -> S_B,
// sigma_neck -> LREF sigma_neck, sigma_n -> S_B; Delta = 0 on the body rows) to the source-flow max and writes the field
// maxNeckDisplacement; restEdges "deflated" (default) rewrites unstretchedEdgeLength from the deflated key frame (knot-block
// edges kept). lambda_fraction 0.985, neck_max false, rest_edges "normal" reproduce the decision-274 round-2 output.

import Foundation

let LSTD = 4.354285714285713          // LatexLaw.calibrated lambda_std (asset chambers[].lambdaStd)
let LMAX = 5.805714285714285          // LatexLaw.calibrated lambda_max (asset lambdaMax)
let LAMBDA_FRACTION = 0.995          // Q68 (decision 274 round 2: 0.985)
let RHO_A_DESIGN = (LAMBDA_FRACTION * LMAX / LSTD) * (LAMBDA_FRACTION * LMAX / LSTD)
let SIGMA_B = 1.0 / LSTD
let SIGMA_NECK = pow(LSTD, -0.5)

struct GenFaults {
    var rhoA: Double? = nil          // R8 rho_A_1.3 (Python patches gen.RHO_A)
    var bandFlip = false             // R8 lateral_blend_reversed (t(u) -> 1 - t(u))
    var hprimeKnotRatio = false      // R17 (h' uses sigma_n instead of sigma_z(u))
    var bem = BEMFaults()            // R16, R18
    var any: Bool { rhoA != nil || bandFlip || hprimeKnotRatio || bem.dataAboutBodyCentre || bem.gauss != 16 || bem.vSimNoTranslation }
}

struct GenParams {
    var rhoH = 0.72
    var betaJ = 1.3
    var LbFactor = 1.5
    var rk4Steps = 240
    var chiFactor = 1.5
    var sigmaN = 0.98
    var sigmaNeck = SIGMA_NECK
    var sink = true
    var holeFlow = "neumann"
    var tube = true
    var bemSub = 1
    var frame = "neck"
    var holeSlip = "none"
    var LkFactor = 1.0
    var flankRule = true
    var knotRamp = "below_root"
    // SSF-Q67
    var lambdaFraction = LAMBDA_FRACTION
    var neckMax = true
    var restEdges = "deflated"
    // product port rules
    var totalHoleShare = true
    var kappaFromCorrectedSm = true
    // diagnostics only: write the asset although the area table fails; never on a product path
    var ignoreAreaTable = false
    var faults = GenFaults()

    static var product: GenParams { GenParams() }
    static var compat: GenParams {
        var p = GenParams()
        p.totalHoleShare = false
        p.kappaFromCorrectedSm = false
        return p
    }

    /// apply Python-style parameter overrides (the keys of ssf_generator.DEFAULTS)
    mutating func apply(_ j: JSON) {
        for (k, v) in j.object {
            switch k {
            case "rho_H": rhoH = v.double
            case "beta_J": betaJ = v.double
            case "Lb_factor": LbFactor = v.double
            case "rk4_steps": rk4Steps = v.int
            case "chi_factor": chiFactor = v.double
            case "sigma_n": sigmaN = v.double
            case "sigma_neck": sigmaNeck = v.double
            case "sink": sink = v.bool
            case "hole_flow": holeFlow = v.string ?? holeFlow
            case "tube": tube = v.bool
            case "bem_sub": bemSub = v.int
            case "frame": frame = v.string ?? frame
            case "hole_slip": holeSlip = v.string ?? holeSlip
            case "Lk_factor": LkFactor = v.double
            case "flank_rule": flankRule = v.bool
            case "knot_ramp": knotRamp = v.string ?? knotRamp
            case "lambda_fraction": lambdaFraction = v.double
            case "neck_max": neckMax = v.bool
            case "rest_edges": restEdges = v.string ?? restEdges
            case "port_totalHoleShare": totalHoleShare = v.bool
            case "port_kappaFromCorrectedSm": kappaFromCorrectedSm = v.bool
            case "diag_ignoreAreaTable": ignoreAreaTable = v.bool
            default: break
            }
        }
    }

    var json: JSON {
        .obj([("rho_H", .num(rhoH)), ("beta_J", .num(betaJ)), ("Lb_factor", .num(LbFactor)), ("rk4_steps", .int(rk4Steps)),
              ("chi_factor", .num(chiFactor)), ("sigma_n", .num(sigmaN)), ("sigma_neck", .num(sigmaNeck)), ("sink", .bool(sink)),
              ("hole_flow", .string(holeFlow)), ("tube", .bool(tube)), ("bem_sub", .int(bemSub)), ("frame", .string(frame)),
              ("hole_slip", .string(holeSlip)), ("Lk_factor", .num(LkFactor)), ("flank_rule", .bool(flankRule)),
              ("knot_ramp", .string(knotRamp)), ("lambda_fraction", .num(lambdaFraction)), ("neck_max", .bool(neckMax)),
              ("rest_edges", .string(restEdges))])
    }
}

struct GenerationFailure: Error, CustomStringConvertible {
    let code: String
    let detail: [(String, Double)]
    var description: String { "\(code): " + detail.map { "\($0.0)=\($0.1)" }.joined(separator: ", ") }
}

/// Decision 4: hole-area ratio of the equal-area annulus (radius ratio t = sqrt(f)) whose centre-line length is kept
/// and whose ring thickness takes all of the net-area growth rho_A; 0 when the hole would close.
func rhoTube(_ f: Double, _ rhoA: Double) -> Double {
    if f <= 0 { return 0 }
    let t = f.squareRoot()
    let r = ((1.0 + t) - rhoA * (1.0 - t)) / (2.0 * t)
    let m = max(r, 0.0)
    return m * m
}

// MARK: - input

struct NormalInput {
    let raw: JSON
    let path: String
    let nb: Int
    let P: [V2]
    let loops: [LoopInfo]
    let wIdx: [[Int]]
    let wVal: [[Double]]
    let tris: [(Int, Int, Int)]
    let root: (Int, Int)
    let lip: (Int, Int)
    let knot: (Int, Int)
    let nozzleVertices: [Int]
    let ax: V2
    let pp: V2
    let outer: LoopInfo
    let holes: [LoopInfo]
    let Xn: [V2]
    let lambdaCheck: JSON

    init(path: String) throws {
        self.path = path
        let d = try JSONParser.parse(file: path)
        raw = d
        nb = d["vertexCount"]!.int
        P = d["keyframes"]!["standard"]!.array.map { V2($0["x"]!.double, $0["y"]!.double) }
        loops = d["loops"]!.array.map { LoopInfo(kind: $0["kind"]!.string!, start: $0["start"]!.int, count: $0["count"]!.int) }
        let W = d["interior"]!["meanValueWeights"]!.array
        wIdx = W.map { $0["indices"]!.array.map { $0.int } }
        wVal = W.map { $0["weights"]!.array.map { $0.double } }
        tris = d["interior"]!["triangles"]!.array.map { t in (t[0].int, t[1].int, t[2].int) }
        let noz = d["throats"]!.array.first(where: { $0["isNozzle"]?.bool == true })!
        let vids = noz["vertexIDs"]!.array.map { $0.int }
        root = (vids.first!, vids.last!)
        let nz = d["nozzle"]!
        let lips = nz["lips"]!.array.map { $0.int }
        let kn = nz["knot"]!.array.map { $0.int }
        lip = (lips[0], lips[1])
        knot = (kn[0], kn[1])
        nozzleVertices = nz["vertices"]!.array.map { $0.int }
        let a = V2(nz["axis"]!["x"]!.double, nz["axis"]!["y"]!.double)
        ax = a / a.norm
        pp = V2(-ax.y, ax.x)
        outer = loops.first(where: { $0.kind == "outer" })!
        holes = loops.filter { $0.kind == "hole" }
        var X = P
        for i in 0..<wIdx.count {
            var s = V2.zero
            for (k, idx) in wIdx[i].enumerated() { s += wVal[i][k] * P[idx] }
            X.append(s)
        }
        Xn = X
        let lstd = Set(d["chambers"]!.array.map { $0["lambdaStd"]!.double }).sorted()
        let lmax = d["lambdaMax"]?.double ?? 0
        lambdaCheck = .obj([("lambdaMax", .opt(d["lambdaMax"]?.double)), ("chamberLambdaStd", .nums(lstd)),
                            ("matchesGlobal", .bool(abs(lmax - LMAX) < 1e-12 && lstd.allSatisfy { abs($0 - LSTD) < 1e-12 }))])
    }

    func loopPoints(_ B: [V2], _ L: LoopInfo) -> [V2] { Array(B[L.start..<(L.start + L.count)]) }

    func netArea(_ B: [V2]) -> Double {
        let o = abs(shoelace(loopPoints(B, outer)))
        var h = 0.0
        for L in holes { h += abs(shoelace(loopPoints(B, L))) }
        return o - h
    }

    func holeAreas(_ B: [V2]) -> [Double] { holes.map { abs(shoelace(loopPoints(B, $0))) } }
}

// MARK: - max endpoint

struct SourceFlow {
    let nm: NormalInput
    let kappa: [Double]
    let p: GenParams
    let nonhole: [Int]
    let c: V2
    let kl: [Int]
    let k0: V2
    let uK: Double, uR: Double, hK: Double

    init(_ nm: NormalInput, kappa: [Double], params: GenParams) throws {
        self.nm = nm
        self.kappa = kappa
        p = params
        var inHole = [Bool](repeating: false, count: nm.nb)
        for L in nm.holes { for i in L.start..<(L.start + L.count) { inHole[i] = true } }
        nonhole = (0..<nm.nb).filter { !inHole[$0] }
        let X = nm.Xn
        var cs = V2.zero, ars = 0.0
        for (i0, i1, i2) in nm.tris {
            let a = X[i0], b = X[i1], cc = X[i2]
            let ar = 0.5 * cross2(b - a, cc - a)
            cs += ((a + b + cc) / 3) * ar
            ars += ar
        }
        c = cs / ars
        kl = [nm.knot.0, nm.knot.1, nm.lip.0, nm.lip.1]
        let pts = kl.map { nm.P[$0] }
        let k0 = mean(pts)
        self.k0 = k0
        uK = pts.map { ($0 - k0).dot(nm.ax) }.min()!
        uR = max((nm.P[nm.root.0] - k0).dot(nm.ax), (nm.P[nm.root.1] - k0).dot(nm.ax))
        hK = pts.map { abs(($0 - k0).dot(nm.pp)) }.max()!
        if !(uK > uR) { throw GenerationFailure(code: "knot_order", detail: [("u_k_mm", uK * 1e3), ("u_r_mm", uR * 1e3)]) }
    }

    /// body field at the boundary Pb and at the knot centre k (before the knot-window blend)
    func field(_ Pb: [V2], _ k: V2) -> ([V2], V2) {
        if p.sink && p.holeFlow == "neumann" && !nm.holes.isEmpty {
            let hs = HoleSystem(holes: nm.holes.map { nm.loopPoints(Pb, $0) }, kappa: kappa, c: c, sub: p.bemSub, faults: p.faults.bem)
            var Vb = [V2](repeating: .zero, count: Pb.count)
            for i in nonhole { Vb[i] = hs.velocityOffBoundary(Pb[i]) }
            for (j, L) in nm.holes.enumerated() {
                if p.holeSlip == "flow" {
                    let v = hs.holeVertexVelocity(j)
                    for q in 0..<L.count { Vb[L.start + q] = v[q] }
                } else {
                    for q in 0..<L.count { Vb[L.start + q] = hs.vSim(j, Pb[L.start + q]) }
                }
            }
            return (Vb, hs.velocityOffBoundary(k))
        }
        let uniform = p.sink && p.holeFlow == "uniform"
        if !(uniform || !p.sink || nm.holes.isEmpty) { fatalError("hole_flow \(p.holeFlow)") }
        let polys = uniform ? nm.holes.map { nm.loopPoints(Pb, $0) } : []
        func vb(_ x: V2) -> V2 {
            var v = 0.5 * (x - c)
            for (j, H) in polys.enumerated() { v += uniformHoleVelocity(x, H, -(1.0 + kappa[j])) }
            return v
        }
        return (Pb.map(vb), vb(k))
    }

    @inline(__always) func chi(_ rel: V2, _ s: Double) -> Double {
        let e = exp(-0.5 * s)
        let u = rel.dot(nm.ax) * e
        let w = abs(rel.dot(nm.pp)) * e
        let a = p.chiFactor * hK
        return smooth((u - uR) / (uK - uR)) * (1.0 - smooth((w - a) / a))
    }

    func velocity(_ s: Double, _ Pb: [V2], _ k: V2) -> ([V2], V2) {
        let r = field(Pb, k)
        var V = r.0
        let vk = r.1
        for i in 0..<Pb.count {
            let rel = Pb[i] - k
            let ch = chi(rel, s)
            let vsim = vk + 0.5 * rel
            V[i] = V[i] + ch * (vsim - V[i])
        }
        return (V, vk)
    }

    func integrate(_ sm: Double, _ steps: Int) -> ([V2], V2) {
        var Pb = nm.P
        var k = k0
        let h = sm / Double(steps)
        func add(_ A: [V2], _ B: [V2], _ f: Double) -> [V2] {
            var out = A
            for i in 0..<A.count { out[i] = A[i] + f * B[i] }
            return out
        }
        for i in 0..<steps {
            let s = Double(i) * h
            let (a1, b1) = velocity(s, Pb, k)
            let (a2, b2) = velocity(s + 0.5 * h, add(Pb, a1, 0.5 * h), k + 0.5 * h * b1)
            let (a3, b3) = velocity(s + 0.5 * h, add(Pb, a2, 0.5 * h), k + 0.5 * h * b2)
            let (a4, b4) = velocity(s + h, add(Pb, a3, h), k + h * b3)
            let f = h / 6
            for q in 0..<Pb.count { Pb[q] = Pb[q] + f * (((a1[q] + 2 * a2[q]) + 2 * a3[q]) + a4[q]) }
            k = k + f * (((b1 + 2 * b2) + 2 * b3) + b4)
        }
        return (Pb, k)
    }
}

// MARK: - deflated endpoint

struct NeckFrameMap {
    let nm: NormalInput
    let frame: String
    let sb: Double, sn: Double, sk: Double
    let O: V2
    let hwr: Double, hK: Double, uK: Double, uR: Double
    var uJ: Double
    let uJwalk: Double
    var uFlank: Double? = nil
    let neckv: [Int]
    let a1: Double, a2: Double, Lb: Double, Lk: Double
    let rampLo: Double, rampLen: Double
    let faults: GenFaults
    let gx: [Double], gw: [Double]

    init(_ nm: NormalInput, _ p: GenParams, sigmaB: Double, sigmaN: Double? = nil, sigmaNeck: Double? = nil) throws {
        self.nm = nm
        frame = p.frame
        faults = p.faults
        sb = sigmaB
        sn = sigmaN ?? p.sigmaN
        sk = p.frame == "rootwidth" ? sn : (sigmaNeck ?? p.sigmaNeck)
        let P = nm.P
        let n = nm.outer.count
        let O0 = (P[nm.lip.0] + P[nm.lip.1]) / 2
        O = O0
        let ax = nm.ax, pp = nm.pp
        let u = (0..<n).map { (P[$0] - O0).dot(ax) }
        let w = (0..<n).map { (P[$0] - O0).dot(pp) }
        let (r0, r1) = nm.root
        hwr = 0.5 * (P[r0] - P[r1]).norm
        let kl = [nm.knot.0, nm.knot.1, nm.lip.0, nm.lip.1]
        hK = kl.map { abs(w[$0]) }.max()!
        uK = kl.map { u[$0] }.min()!
        uR = max(u[r0], u[r1])
        let ref = p.frame == "rootwidth" ? hwr : hK
        var chains: [[Int]] = []
        var uJs: [Double] = []
        for (start, step) in [(r0, -1), (r1, 1)] {
            var j = start
            var ch: [Int] = []
            var found = false
            for _ in 0..<(n / 4) {
                j = ((j + step) % n + n) % n
                if abs(w[j]) >= p.betaJ * ref {
                    uJs.append(u[j])
                    found = true
                    break
                }
                ch.append(j)
            }
            if !found {
                throw GenerationFailure(code: "junction_not_found", detail: [("start", Double(start)), ("step", Double(step)), ("walked", Double(ch.count))])
            }
            chains.append(ch)
        }
        var uJ = uJs.max()!
        let neck0 = nm.nozzleVertices + chains[0] + chains[1]
        neckv = neck0
        a1 = neck0.map { abs(w[$0]) }.max()!
        a2 = 2 * a1
        Lb = p.LbFactor * (p.frame == "rootwidth" ? 2 * hwr : 2 * a1)
        Lk = p.LkFactor * hK
        if p.knotRamp == "root_to_knot" {
            rampLo = uR
            rampLen = uK - uR
        } else {
            rampLo = uR - Lk
            rampLen = Lk
        }
        uJwalk = uJ
        if p.frame != "rootwidth" && p.flankRule {
            let neckset = Set(neck0)
            var fl: [Double] = []
            for i in 0..<nm.nb where !neckset.contains(i) {
                let ua = (P[i] - O0).dot(ax)
                let wa = abs((P[i] - O0).dot(pp))
                if wa > a2 && ua > uJ { fl.append(ua) }
            }
            if let m = fl.max() {
                uFlank = m
                uJ = m
                if uJ >= rampLo {
                    throw GenerationFailure(code: "neck_flanked", detail: [("u_flank_mm", m * 1e3), ("neck_body_top_mm", (uR - Lk) * 1e3)])
                }
            }
        }
        self.uJ = uJ
        if p.frame != "rootwidth" && !(uJ < uR && uR < uK) {
            throw GenerationFailure(code: "neck_order", detail: [("uJ_mm", uJ * 1e3), ("u_r_mm", uR * 1e3), ("u_k_mm", uK * 1e3)])
        }
        let gl = gaussLegendre(5)
        gx = gl.0
        gw = gl.1
    }

    @inline(__always) func t(_ u: Double) -> Double {
        let v = smooth((u - (uJ - Lb)) / Lb)
        return faults.bandFlip ? 1.0 - v : v
    }

    @inline(__always) func sigmaZ(_ u: Double) -> Double {
        if frame == "rootwidth" { return sn }
        return sk + (sn - sk) * smooth((u - rampLo) / rampLen)
    }

    @inline(__always) func g(_ r: Double, _ sz: Double) -> Double {
        let D = a2 - a1
        let z = min(max((r - a1) / D, 0.0), 1.0)
        let iS = D * (z * z * z - z * z * z * z / 2) + max(r - a2, 0.0)
        return sz * r + (sb - sz) * iS
    }

    @inline(__always) func hprime(_ u: Double) -> Double {
        if faults.hprimeKnotRatio { return sb + (sn - sb) * t(u) }
        return sb + (sigmaZ(u) - sb) * t(u)
    }

    /// h(u) = int_0^u h' (piecewise polynomial of degree <= 6 between the breakpoints, 5-point Gauss-Legendre exact)
    func h(_ x: Double) -> Double {
        if x == 0 { return 0 }
        let bp = Array(Set([uJ - Lb, uJ, rampLo, rampLo + rampLen])).sorted()
        let lo = min(0.0, x), hi = max(0.0, x)
        var pts = [lo]
        pts.append(contentsOf: bp.filter { $0 > lo && $0 < hi })
        pts.append(hi)
        var tot = 0.0
        for q in 0..<(pts.count - 1) {
            let p0 = pts[q], p1 = pts[q + 1]
            var s = 0.0
            for (xg, wg) in zip(gx, gw) { s += wg * hprime(0.5 * (p1 - p0) * xg + 0.5 * (p1 + p0)) }
            tot += 0.5 * (p1 - p0) * s
        }
        return x >= 0 ? tot : -tot
    }

    func apply(_ X: [V2]) -> [V2] {
        X.map { x in
            let R = x - O
            let u = R.dot(nm.ax)
            let w = R.dot(nm.pp)
            let tt = t(u)
            let sz = sigmaZ(u)
            let G = sgn(w) * ((1 - tt) * sb * abs(w) + tt * g(abs(w), sz))
            return O + h(u) * nm.ax + G * nm.pp
        }
    }
}

// MARK: - Q67 neck term and rest lengths (SSF-Q67 batch)

/// Delta = F_M(N) - A_body(N) on every boundary vertex, exactly 0 on the body rows u <= u_J - L_b (ssf_generator.py
/// neck_displacement): F_M the neck-frame map with sigma_b -> S_B, sigma_neck -> LREF sigma_neck, sigma_n -> S_B,
/// A_body(x) = O + (S_B u + C) a + S_B w p, C = h_M(u_b) - S_B u_b.
func neckDisplacement(_ nm: NormalInput, _ p: GenParams, _ dm: NeckFrameMap, _ rhoA: Double) throws -> ([V2], JSON) {
    let SB = rhoA.squareRoot()
    let lref = SB * LSTD
    let fM = try NeckFrameMap(nm, p, sigmaB: SB, sigmaN: SB, sigmaNeck: lref * p.sigmaNeck)
    if fM.uJ != dm.uJ || fM.a1 != dm.a1 {
        throw GenerationFailure(code: "neck_frame_mismatch", detail: [("uJ", fM.uJ), ("uJ_deflated", dm.uJ)])
    }
    let ub = fM.uJ - fM.Lb
    let C = fM.h(ub) - SB * ub
    let mapped = fM.apply(nm.P)
    var delta = [V2](repeating: .zero, count: nm.P.count)
    var maxNorm = 0.0
    var nonzero = 0
    for i in 0..<nm.P.count {
        let R = nm.P[i] - fM.O
        let u = R.dot(nm.ax), w = R.dot(nm.pp)
        if u <= ub { continue }
        let body = fM.O + (SB * u + C) * nm.ax + (SB * w) * nm.pp
        delta[i] = mapped[i] - body
        let m = delta[i].norm
        if m > 0 { nonzero += 1 }
        maxNorm = max(maxNorm, m)
    }
    let info: JSON = .obj([("S_B", .num(SB)), ("lambdaRef", .num(lref)), ("sigmaNeckMax", .num(lref * p.sigmaNeck)), ("bodyRowU", .num(ub)),
                           ("bodyAffineC", .num(C)), ("nonzeroVertices", .int(nonzero)), ("maxNorm", .num(maxNorm)),
                           ("knotBlockDelta", .nums([delta[nm.lip.0].x, delta[nm.lip.0].y]))])
    return (delta, info)
}

/// unstretchedEdgeLength from the deflated key frame (edge i -> next(i) of its loop); knot-block edges (both end points
/// among the six nozzle vertices) keep the compiled value.
func deflatedRestLengths(_ nm: NormalInput, _ D: [V2]) -> ([Double], JSON) {
    let old = nm.raw["unstretchedEdgeLength"]!.array.map { $0.double }
    let noz = Set(nm.nozzleVertices)
    var out = old
    var kept: [Int] = []
    for L in nm.loops {
        for k in 0..<L.count {
            let i = L.start + k, j = L.start + (k + 1) % L.count
            if noz.contains(i) && noz.contains(j) {
                kept.append(i)
                continue
            }
            out[i] = (D[j] - D[i]).norm
        }
    }
    let ratio = zip(out, old).map { $0 / $1 }
    return (out, .obj([("rule", .string("deflated key frame edge, knot-block edges kept")), ("keptEdges", .ints(kept)),
                       ("maxRatioToCompiled", .num(ratio.max()!)), ("minRatioToCompiled", .num(ratio.min()!))]))
}

// MARK: - generation

struct GenerationResult {
    let asset: JSON
    let sidecar: JSON
    let D: [V2]
    let M: [V2]
    let sm: Double
    let kappa: [Double]
    let rhoEff: [Double]
    let holeRatioMax: [Double]
    let netRatioMax: Double
    let seconds: Double
}

func pointsJSON(_ B: [V2]) -> JSON { .array(B.map { .obj([("x", .num($0.x)), ("y", .num($0.y))]) }) }
func v2JSON(_ v: V2) -> JSON { .nums([v.x, v.y]) }

func generateSSF(_ normalPath: String, _ p: GenParams) throws -> GenerationResult {
    let t0 = Date()
    let nm = try NormalInput(path: normalPath)
    let rhoA = p.faults.rhoA ?? (p.lambdaFraction == LAMBDA_FRACTION ? RHO_A_DESIGN
        : (p.lambdaFraction * LMAX / LSTD) * (p.lambdaFraction * LMAX / LSTD))
    let s0 = log(rhoA)
    let Aouter = abs(shoelace(nm.loopPoints(nm.P, nm.outer)))
    let holeShare = nm.holeAreas(nm.P).map { $0 / Aouter }
    let totalShare = holeShare.reduce(0, +)
    let shareForTube = p.totalHoleShare ? holeShare.map { _ in totalShare } : holeShare
    let tubes = shareForTube.map { rhoTube($0, rhoA) }
    let rhoEff = tubes.map { p.tube ? max(p.rhoH, $0) : p.rhoH }
    let kappa0 = rhoEff.map { -log($0) / s0 }
    let dm = try NeckFrameMap(nm, p, sigmaB: SIGMA_B)
    let D = dm.apply(nm.P)
    let flow0 = try SourceFlow(nm, kappa: kappa0, params: p)
    let An = nm.netArea(nm.P)
    let (M0, _) = flow0.integrate(s0, p.rk4Steps)
    let sm = s0 + log(rhoA * An / nm.netArea(M0))
    var flow = flow0
    var kappa = kappa0
    if p.kappaFromCorrectedSm {
        kappa = rhoEff.map { -log($0) / sm }
        flow = try SourceFlow(nm, kappa: kappa, params: p)
    }
    let (Mssf, kfin) = flow.integrate(sm, p.rk4Steps)
    var M = Mssf
    var delta: [V2]? = nil
    var neckInfo: JSON = .null
    if p.neckMax {
        let r = try neckDisplacement(nm, p, dm, rhoA)
        delta = r.0
        neckInfo = r.1
        for i in 0..<M.count { M[i] = Mssf[i] + r.0[i] }
    }

    let (tables, err) = AreaTables.build(AreaTables.regions(nm.raw), D, nm.P, M, continueOnFailure: p.ignoreAreaTable)
    if let e = err, !p.ignoreAreaTable {
        throw GenerationFailure(code: "area_table", detail: [("index", Double(e.index)), ("relDrop", e.relDrop), ("tol", e.tol)])
    }
    var asset = nm.raw
    var kf = asset["keyframes"]!
    kf.set("deflated", pointsJSON(D))
    kf.set("max", pointsJSON(M))
    asset.set("keyframes", kf)
    let byName = Dictionary(uniqueKeysWithValues: tables!.map { ($0.name, $0.values) })
    asset.set("areaTables", .array(nm.raw["areaTables"]!.array.map { a in
        let n = a["regionName"]!.string!
        return .obj([("regionName", .string(n)), ("values", .nums(byName[n]!))])
    }))
    var restInfo: JSON = .null
    if p.restEdges == "deflated" {
        let r = deflatedRestLengths(nm, D)
        asset.set("unstretchedEdgeLength", .nums(r.0))
        restInfo = r.1
    } else if p.restEdges != "normal" {
        fatalError("rest_edges \(p.restEdges)")
    }
    if let delta {
        asset.set("maxNeckDisplacement", pointsJSON(delta))
        asset = .obj(asset.object.sorted { $0.0 < $1.0 })
    }
    let Hn = nm.holeAreas(nm.P), Hm = nm.holeAreas(M)
    let holeRatio = zip(Hm, Hn).map { $0 / $1 }
    let netRatio = nm.netArea(M) / An
    let lref = rhoA.squareRoot() * LSTD
    var params = p.json
    params.set("port_totalHoleShare", .bool(p.totalHoleShare))
    params.set("port_kappaFromCorrectedSm", .bool(p.kappaFromCorrectedSm))
    if p.ignoreAreaTable { params.set("diag_ignoreAreaTable", .bool(true)) }
    let sidecar: JSON = .obj([
        ("generator", .string("ssf-swift (SSFGenerator.swift)")), ("normalSource", .string(normalPath)), ("params", params),
        ("rho_A", .num(rhoA)), ("lambdaFraction", .num(p.lambdaFraction)), ("lambdaRef", .num(lref)), ("S_B", .num(rhoA.squareRoot())),
        ("sigma_b", .num(SIGMA_B)), ("sigma_neck", .num(p.sigmaNeck)), ("kappa", .nums(kappa)),
        ("kappa0", .nums(kappa0)), ("s_m0", .num(s0)), ("s_m", .num(sm)), ("holeShare", .nums(holeShare)),
        ("holeShareForTube", .nums(shareForTube)), ("rhoTube", .nums(tubes)), ("rhoHEff", .nums(rhoEff)),
        ("netRatioMax", .num(netRatio)), ("netRatioMaxSSF", .num(nm.netArea(Mssf) / An)), ("holeRatioMax", .nums(holeRatio)), ("lambdaCheck", nm.lambdaCheck),
        ("knot", .obj([("u_k", .num(flow.uK)), ("u_r", .num(flow.uR)), ("h_k", .num(flow.hK)), ("k0", v2JSON(flow.k0)),
                       ("k_final", v2JSON(kfin)), ("c", v2JSON(flow.c))])),
        ("neck", .obj([("frame", .string(dm.frame)), ("O", v2JSON(dm.O)), ("uJ", .num(dm.uJ)), ("a1", .num(dm.a1)), ("a2", .num(dm.a2)),
                       ("Lb", .num(dm.Lb)), ("hwr", .num(dm.hwr)), ("h_k", .num(dm.hK)), ("u_k", .num(dm.uK)), ("u_r", .num(dm.uR)),
                       ("Lk", .num(dm.Lk)), ("uJ_walk", .num(dm.uJwalk)), ("u_flank", .opt(dm.uFlank)), ("neckVertices", .ints(dm.neckv))])),
        ("neckMax", neckInfo), ("restEdges", restInfo),
    ] + (p.ignoreAreaTable ? [("diagnosticIgnoredAreaTableError", err.map { e in
        JSON.obj([("region", .string(e.region)), ("index", .int(e.index)), ("relDrop", .num(e.relDrop)), ("tol", .num(e.tol))]) } ?? .null)] : []))
    return GenerationResult(asset: asset, sidecar: sidecar, D: D, M: M, sm: sm, kappa: kappa, rhoEff: rhoEff, holeRatioMax: holeRatio,
                            netRatioMax: netRatio, seconds: Date().timeIntervalSince(t0))
}
