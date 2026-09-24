// SSF-Q67 batch (2026-09-25): certifier checks C11 (the Q67 neck term re-derived in closed form) and C12 (gate LF0b of
// docs/handoff/v2-single-cavity-local-fill-design-2026-09-24.md section 8), Swift port of neck_checks() and its helpers
// in candidate-tri-state-reference-ssf-2026-09-23/scripts/ssf_certifier.py. Part of the certifier: uses only
// SSFCertifier.swift, SSFJSON.swift, SSFMath.swift and SSFShared.swift, never the generator.

import Foundation

/// even-odd rule
func pointInPolygon(_ pt: V2, _ Q: [V2]) -> Bool {
    var inside = false
    let n = Q.count
    for i in 0..<n {
        let a = Q[i], b = Q[(i + 1) % n]
        if (a.y > pt.y) != (b.y > pt.y) {
            let x = a.x + (pt.y - a.y) * (b.x - a.x) / (b.y - a.y)
            if pt.x < x { inside = !inside }
        }
    }
    return inside
}

struct NeckSectionPoint { let a: Int; let b: Int; let w: Double }

struct UpperNeckDomain {
    let shoulder: Double
    let rootWidth: Double
    let sections: [(String, NeckSectionPoint, NeckSectionPoint)]
}

/// 269 upper neck root -> shoulder on the normal key frame (ssf_certifier.upper_neck_domain)
func upperNeckDomain(_ A: CertAsset) -> UpperNeckDomain? {
    guard let (r0, r1) = A.root else { return nil }
    let n = A.outer.count
    let P = A.N
    let inward = -A.ax
    let rm = (P[r0] + P[r1]) / 2
    let wroot = (P[r0] - P[r1]).norm
    let left = [r0] + (1..<(n / 4)).map { ((r0 - $0) % n + n) % n }
    let right = [r1] + (1..<(n / 4)).map { (r1 + $0) % n }
    func point(_ arc: [Int], _ s: Double) -> NeckSectionPoint? {
        let ss = arc.map { (P[$0] - rm).dot(inward) }
        for k in 0..<(arc.count - 1) {
            let a0 = ss[k], a1 = ss[k + 1]
            if (a0 - s) * (a1 - s) <= 0 && a1 != a0 { return NeckSectionPoint(a: arc[k], b: arc[k + 1], w: (a1 - s) / (a1 - a0)) }
        }
        return nil
    }
    func widthAt(_ s: Double) -> Double? {
        guard let pl = point(left, s), let pr = point(right, s) else { return nil }
        let ql = pl.w * P[pl.a] + (1 - pl.w) * P[pl.b]
        let qr = pr.w * P[pr.a] + (1 - pr.w) * P[pr.b]
        return (ql - qr).norm
    }
    var lo = 1e-6
    var hi: Double? = nil
    var s = 1e-4
    while s < 0.2 {
        if let w = widthAt(s), w >= 2 * wroot { hi = s; break }
        lo = s
        s += 1e-4
    }
    guard var h = hi else { return nil }
    for _ in 0..<60 {
        let mid = 0.5 * (lo + h)
        if let w = widthAt(mid), w >= 2 * wroot { h = mid } else { lo = mid }
    }
    var secs: [(String, NeckSectionPoint, NeckSectionPoint)] = [("root", NeckSectionPoint(a: r0, b: r0, w: 1.0), NeckSectionPoint(a: r1, b: r1, w: 1.0))]
    for (q, name) in [(0.25, "q25"), (0.5, "q50"), (0.75, "q75"), (1.0, "shoulder")] {
        guard let l = point(left, q * h), let r = point(right, q * h) else { return nil }
        secs.append((name, l, r))
    }
    return UpperNeckDomain(shoulder: h, rootWidth: wroot, sections: secs)
}

func upperNeck(_ X: [V2], _ dom: UpperNeckDomain) -> (Double, [(String, Double)]) {
    var mids: [V2] = []
    var widths: [(String, Double)] = []
    for (name, l, r) in dom.sections {
        let ql = l.w * X[l.a] + (1 - l.w) * X[l.b]
        let qr = r.w * X[r.a] + (1 - r.w) * X[r.b]
        mids.append((ql + qr) / 2)
        widths.append((name, (ql - qr).norm))
    }
    var L = 0.0
    for k in 0..<(mids.count - 1) { L += (mids[k + 1] - mids[k]).norm }
    return (L, widths)
}

/// 1.x scripts/dev/neck_main.swift stations j = (lipA - j, lipB + j), midline polyline from the lip midpoint
func neckMain(_ A: CertAsset, _ X: [V2]) -> ([Double], [Double]) {
    let n = A.outer.count
    let la = A.lips[0], lb = A.lips[1]
    var prev = (X[la] + X[lb]) / 2
    var run = 0.0
    var C = [Double](repeating: 0, count: 9), W = [Double](repeating: 0, count: 9)
    for j in 1...8 {
        let a = ((la - j) % n + n) % n, b = (lb + j) % n
        let m = (X[a] + X[b]) / 2
        run += (m - prev).norm
        prev = m
        C[j] = run
        W[j] = (X[a] - X[b]).norm
    }
    return (C, W)
}

/// exterior turning angle (rad) at every outer-loop vertex
func turningAngles(_ A: CertAsset, _ X: [V2]) -> [Double] {
    let L = A.outer
    let B = Array(X[L.start..<(L.start + L.count)])
    let n = B.count
    return (0..<n).map { i in
        let a = B[i] - B[(i - 1 + n) % n], b = B[(i + 1) % n] - B[i]
        return atan2(a.x * b.y - a.y * b.x, a.x * b.x + a.y * b.y)
    }
}

/// largest ratio of the deflated-relative stretch of consecutive outer edges on the 12 edges from each knot vertex
func chainJump(_ A: CertAsset, _ X: [V2]) -> Double {
    let n = A.outer.count
    var worst = 1.0
    for (start, step) in [(A.knot[0], -1), (A.knot[1], 1)] {
        var prev: Double? = nil
        var v = start
        for _ in 0..<12 {
            let w = ((v + step) % n + n) % n
            let lam = (X[w] - X[v]).norm / (A.D[w] - A.D[v]).norm
            if let p = prev { worst = max(worst, lam > p ? lam / p : p / lam) }
            prev = lam
            v = w
        }
    }
    return worst
}

private func degrees(_ x: Double) -> Double { x * (180.0 / Double.pi) }

/// C11 and C12 (ssf_certifier.neck_checks); returns (c11 fields, c11 passed before the frame-constant term, c12 fields
/// without "passed", c12 passed)
func neckChecks(_ A: CertAsset, _ jnIn: Junction?, frac: Double, An: Double, XN: [V2], c1NM: Double)
    -> ([(String, JSON)], Bool, [(String, JSON)], Bool) {
    let nb = A.nb
    let T = A.T
    let lstd = A.lambdaStds[0]
    let lref = frac * A.d["lambdaMax"]!.double
    let SB = lref / lstd
    let sigNeck = pow(lstd, -0.5)
    var c11: [(String, JSON)] = [("hasField", .bool(A.hasNeckField)), ("lambdaRef", .num(lref)), ("S_B", .num(SB)),
                                 ("sigmaNeckMax", .num(lref * sigNeck)), ("tolA1", .num(C11_TOL))]
    var c12: [(String, JSON)] = [("lambdaRef", .num(lref)), ("S_B", .num(SB)), ("classTol", .obj(LF0B_CLASS_TOL.map { ($0.0, .num($0.1)) })),
                                 ("limits", LF0BLimits.json)]
    guard let jn = jnIn else { return (c11, false, c12, false) }
    let Lb = FRAME_DEFAULTS[1].1 * 2 * jn.a1
    let Lk = FRAME_DEFAULTS[2].1 * jn.hK
    let O = jn.O, ax = A.ax, pp = A.pp
    guard let FM = designDeflated(A, jn, Lb: Lb, Lk: Lk, sigmaB: SB, sigmaN: SB, sigmaNeck: lref * sigNeck) else { return (c11, false, c12, false) }
    let loB = jn.uJ - Lb, loR = jn.uR - Lk
    let C = -(lref * sigNeck - SB) * intSmooth(0.0, loB, Lb) - (SB - lref * sigNeck) * intSmooth(0.0, loR, Lk)
    var dev = [Double](), mag = [Double]()
    for i in 0..<nb {
        let R = A.N[i] - O
        let u = R.dot(ax), w = R.dot(pp)
        let body = O + (SB * u + C) * ax + (SB * w) * pp
        let dc = FM[i] - body
        dev.append((A.Dx[i] - dc).norm)
        mag.append(dc.norm)
    }
    let dmax = dev.max()!
    var dAt = 0
    for i in 1..<dev.count where dev[i] > dev[dAt] { dAt = i }
    c11 += [("maxDevRelA1", .num(dmax / jn.a1)), ("maxDevAt", .int(dAt)), ("maxDev_mm", .num(dmax * 1e3)), ("deltaMaxNorm_mm", .num(mag.max()! * 1e3)),
            ("deltaNonzeroVertices", .int(mag.filter { $0 > 1e-12 }.count)), ("bodyAffineC", .num(C))]
    let c11ok = A.hasNeckField && dmax / jn.a1 <= C11_TOL

    // ---- C12 = LF0b
    let XD = A.mat(A.D), XM = A.mat(A.M)
    let aD = triArea(XD, T), aM = triArea(XM, T)
    let throats: [[V2]] = A.d["throats"]!.array.filter { $0["isNozzle"]?.bool != true }.map { t in t["vertexIDs"]!.array.map { A.N[$0.int] } }
    var cls: [String] = []
    for t in T {
        let cen = (XN[t.0] + XN[t.1] + XN[t.2]) / 3
        let cu = (cen - O).dot(ax), cw = abs((cen - O).dot(pp))
        let c: String
        if cu >= jn.uR { c = "tie" }
        else if cu > jn.uR - Lk && cw <= jn.a2 { c = "ramp" }
        else if cu >= jn.uJ && cw <= jn.a2 { c = "neck" }
        else if cu > jn.uJ - Lb && cw <= jn.a2 { c = "band" }
        else if throats.contains(where: { pointInPolygon(cen, $0) }) { c = "earStem" }
        else { c = "body" }
        cls.append(c)
    }
    var classes: [(String, JSON)] = []
    var weighted: [String: Double] = [:], cmax: [String: Double] = [:]
    for c in ["body", "earStem", "band", "neck", "ramp", "tie"] {
        let idx = (0..<T.count).filter { cls[$0] == c }
        if idx.isEmpty { continue }
        var sm = 0.0, sd = 0.0
        var per: [Double] = []
        for k in idx {
            sm += aM[k]
            sd += aD[k]
            let r = aM[k] / aD[k]
            if r > 0 { per.append(r.squareRoot()) }
        }
        let wgt = (sm / sd).squareRoot()
        weighted[c] = wgt
        if let m = per.max() { cmax[c] = m }
        classes.append((c, .obj([("n", .int(idx.count)), ("weighted", .num(wgt)), ("min", .opt(per.min())), ("max", .opt(per.max())),
                                 ("devFromLREF", .num(wgt / lref - 1))])))
    }
    let classOK = LF0B_CLASS_TOL.allSatisfy { entry in weighted[entry.0].map { abs($0 / lref - 1) <= entry.1 } ?? true }
    c12 += [("triangleClasses", .obj(classes)), ("classOK", .bool(classOK))]
    // knot block
    let kl = A.knot + A.lips
    var ratios: [Double] = []
    for a in 0..<kl.count { for b in (a + 1)..<kl.count { ratios.append((A.M[kl[a]] - A.M[kl[b]]).norm / (A.N[kl[a]] - A.N[kl[b]]).norm) } }
    let g269 = (An / A.net(A.MS)).squareRoot()
    let knotSim = ratios.map { abs($0 / SB - 1) }.max()!
    let knot269 = ratios.map { abs($0 * g269 - 1) }.max()!
    let tieMax = cmax["tie"]
    var rampOK = true
    if let r = weighted["ramp"], let t = weighted["tie"], let n = weighted["neck"] { rampOK = min(t, n) <= r && r <= max(t, n) }
    let tieBound = LF0BLimits.knotTriangleMax0985 * frac / 0.985
    c12 += [("knotPairRatios", .nums(ratios)), ("knotSimilarityDev", .num(knotSim)), ("knot269BodyBasisDev", .num(knot269)),
            ("knotTriangleMaxStretch", .opt(tieMax)), ("rampBetweenKnotAndNeck", .bool(rampOK)), ("knotTriangleMaxBound", .num(tieBound))]
    let knotOK = knotSim <= LF0BLimits.knotSimilarityTol && knot269 <= LF0BLimits.knot269Tol && (tieMax.map { $0 <= tieBound } ?? false) && rampOK
    c12.append(("c1MinChordAreaRatioNM", .num(c1NM)))
    // body similarity scale on the body rows of the outer loop
    let oids = A.ids(A.outer)
    let uo = oids.map { (A.N[$0] - O).dot(ax) }
    let bodyv = (0..<oids.count).filter { uo[$0] < jn.uJ - Lb }.map { oids[$0] }
    let (sM, RM, tM) = umeyama(A.pts(A.N, bodyv), A.pts(A.M, bodyv))
    let sMS = umeyama(A.pts(A.N, bodyv), A.pts(A.MS, bodyv)).0
    // review S4: M and M_SSF agree on the body rows whenever C11 holds, so |sM - sMS| g269 is reported only; hole-free
    // shapes gate the body-basis 269 scale against 1 and the similarity residual of the body rows (the source flow is a
    // pure similarity there), shapes with holes report only (no closed form for the source-flow body)
    let resM = bodyv.map { (sM * RM.apply(A.N[$0]) + tM - A.M[$0]).norm }.max() ?? .nan
    let hasHoles = !A.holes.isEmpty
    let bodyDev1 = abs(sM * g269 - 1)
    let bodyRes = resM / jn.a1
    c12 += [("bodyScale", .num(sM)), ("bodyScaleSSF", .num(sMS)), ("bodyScale269", .num(sM * g269)),
            ("body269DevFromSSF", .num(abs(sM * g269 - sMS * g269))), ("body269DevFromOne", .num(bodyDev1)),
            ("bodySimilarityResidualRelA1", .num(bodyRes)), ("body269Gated", .bool(!hasHoles))]
    let bodyOK = hasHoles || (bodyDev1 <= LF0BLimits.body269Tol && bodyRes <= LF0BLimits.bodyResidualTolA1)
    // upper neck
    var visOK = false, waistOK = false, flareOK = false
    if let dom = upperNeckDomain(A) {
        let (LN, WN) = upperNeck(A.N, dom), (LM, WM) = upperNeck(A.M, dom), (LS, WS) = upperNeck(A.MS, dom)
        let eL = LM / LN / sM - 1
        let eW = zip(WM, WN).map { ($0.0.0, $0.0.1 / $0.1.1 / sM - 1) }
        let steps = (0..<(WM.count - 1)).map { WM[$0 + 1].1 / WM[$0].1 }
        let q50 = 2
        let gRoot = WM[0].1 / WN[0].1 - 1, gQ50 = WM[q50].1 / WN[q50].1 - 1
        let flare = gQ50 > 0 ? gRoot / gQ50 : Double.infinity
        waistOK = steps.min()! >= 1.0
        flareOK = flare <= LF0BLimits.flareMax
        visOK = eL >= LF0BLimits.visibilityMin && eW[q50].1 >= LF0BLimits.visibilityMin
        c12.append(("upperNeck", .obj([("shoulder_mm", .num(dom.shoulder * 1e3)), ("length_mm_N_M_MSSF", .nums([LN * 1e3, LM * 1e3, LS * 1e3])),
                                       ("widths_mm_N", .obj(WN.map { ($0.0, .num($0.1 * 1e3)) })), ("widths_mm_M", .obj(WM.map { ($0.0, .num($0.1 * 1e3)) })),
                                       ("eL", .num(eL)), ("eW", .obj(eW.map { ($0.0, .num($0.1)) })), ("eL_MSSF", .num(LS / LN / sMS - 1)),
                                       ("eW_q50_MSSF", .num(WS[q50].1 / WN[q50].1 / sMS - 1)), ("widthStepRatios", .nums(steps)),
                                       ("rootGrowthOverQ50Growth", .num(flare))])))
    } else {
        c12.append(("upperNeck", .null))
    }
    c12 += [("waistOK", .bool(waistOK)), ("flareOK", .bool(flareOK)), ("visibilityOK", .bool(visOK))]
    // turning of the neck vertices
    let thN = turningAngles(A, A.N), thM = turningAngles(A, A.M)
    let tie4 = Set(kl)
    var nvSet = Set(jn.neck)
    for (k, v) in oids.enumerated() where uo[k] > jn.uJ - Lb && abs((A.N[v] - O).dot(pp)) <= jn.a2 { nvSet.insert(v) }
    let nv = nvSet.subtracting(tie4).sorted().filter { $0 >= A.outer.start && $0 < A.outer.start + A.outer.count }.map { $0 - A.outer.start }
    let inc = degrees(nv.map { abs(thM[$0]) - abs(thN[$0]) }.max()!)
    let absMax = degrees(nv.map { abs(thM[$0]) }.max()!)
    c12 += [("neckTurningVertices", .int(nv.count)), ("turnIncreaseMaxDeg", .num(inc)), ("turnAbsMaxDeg", .num(absMax)),
            ("turnAbsMaxDegNormal", .num(degrees(nv.map { abs(thN[$0]) }.max()!))),
            ("turnChangeMaxDeg", .num(degrees(nv.map { abs(thM[$0] - thN[$0]) }.max()!)))]
    let turnOK = inc <= LF0BLimits.turnIncreaseMaxDeg && absMax <= LF0BLimits.turnAbsMaxDeg
    let cjM = chainJump(A, A.M), cjS = chainJump(A, A.MS)
    c12 += [("chainJump", .num(cjM)), ("chainJumpProportional", .num(cjS)), ("chainJumpRatio", .num(cjM / cjS))]
    let cjOK = cjM <= LF0BLimits.chainJumpFactorMax * cjS
    // reports
    let (CN, WNm) = neckMain(A, A.N), (CM, WMm) = neckMain(A, A.M)
    c12.append(("neckMain", .obj([("eL", .num(CM[8] / CN[8] / sM - 1)),
                                  ("eW", .obj([2, 3, 4, 5, 6, 8].map { ("\($0)", .num(WMm[$0] / WNm[$0] / sM - 1)) }))])))
    var holes: [JSON] = []
    for L in A.holes {
        let ids = A.ids(L)
        var lD = 0.0, lS = 0.0, lM = 0.0
        for k in 0..<ids.count {
            let i = ids[k], j = ids[(k + 1) % ids.count]
            lD += (A.D[j] - A.D[i]).norm
            lS += (A.N[j] - A.N[i]).norm
            lM += (A.M[j] - A.M[i]).norm
        }
        holes.append(.obj([("start", .int(L.start)), ("edgeStretchStd", .num(lS / lD)), ("edgeStretchMax", .num(lM / lD)), ("overLREF", .num(lM / lD / lref))]))
    }
    // review S5 (report only): edge and triangle stretch relative to deflated against lambda_max
    let lmax = A.d["lambdaMax"]!.double
    var overE: [JSON] = []
    var emax = 0.0     // no argmax index: many edges sit at LREF to round-off
    for L in [A.outer] + A.holes {
        let ids = A.ids(L)
        for k in 0..<ids.count {
            let i = ids[k], j = ids[(k + 1) % ids.count]
            let lam = (A.M[j] - A.M[i]).norm / (A.D[j] - A.D[i]).norm
            emax = max(emax, lam)
            if lam > lmax {
                overE.append(.obj([("edge", .int(i)), ("to", .int(j)), ("loop", .string(L.start == A.outer.start ? "outer" : "hole")),
                                   ("stretch", .num(lam)), ("overLambdaMax", .num(lam / lmax - 1)),
                                   ("neckDeltaNonzero", .bool(A.Dx[i].norm > 1e-12 || A.Dx[j].norm > 1e-12))]))
            }
        }
    }
    let triL = (0..<T.count).map { k -> Double in let r = aM[k] / aD[k]; return r > 0 ? r.squareRoot() : 0.0 }
    var overT: [(String, JSON)] = [], triMaxBy: [(String, JSON)] = []
    for c in ["body", "earStem", "band", "neck", "ramp", "tie"] {
        let idx = (0..<T.count).filter { cls[$0] == c }
        if idx.isEmpty { continue }
        overT.append((c, .int(idx.filter { triL[$0] > lmax }.count)))
        triMaxBy.append((c, .num(idx.map { triL[$0] }.max()!)))
    }
    let triMax = triL.max()!
    c12.append(("holeRings", .array(holes)))
    c12.append(("overLambdaMax", .obj([("lambdaMax", .num(lmax)), ("edgeStretchMax", .num(emax)),
                                       ("edgeStretchMaxOverLambdaMax", .num(emax / lmax)), ("edgesOver", .array(overE)),
                                       ("triangleStretchMax", .num(triMax)), ("triangleStretchMaxOverLambdaMax", .num(triMax / lmax)),
                                       ("trianglesOverByClass", .obj(overT)), ("triangleStretchMaxByClass", .obj(triMaxBy))])))
    let c1OK = c1NM >= LF0BLimits.c1MinChordRatio
    c12 += [("netAreaOverMSSF", .num(A.net(A.M) / A.net(A.MS))), ("c1OK", .bool(c1OK)), ("knotOK", .bool(knotOK)),
            ("turnOK", .bool(turnOK)), ("chainJumpOK", .bool(cjOK)), ("body269OK", .bool(bodyOK))]
    let c12ok = classOK && knotOK && c1OK && waistOK && flareOK && turnOK && cjOK && bodyOK && visOK
    return (c11, c11ok, c12, c12ok)
}
