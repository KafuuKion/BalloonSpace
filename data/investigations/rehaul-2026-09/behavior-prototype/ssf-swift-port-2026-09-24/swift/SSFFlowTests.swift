// Flow-only checks of the Swift BEM, ports of candidate-tri-state-reference-ssf-2026-09-23/scripts/neumann_tests.py
// (`edge`: edge normal-velocity check with the red controls F6 and F8, multi-hole thin web N4 run with both hole-share
// rules) and of annulus_tests.poisson_closure (R1).

import Foundation

let EDGE_RMS_TOL = 1e-2
let S_M_BARE = log(RHO_A_DESIGN)

/// edge-averaged residual of (0.5 (x - c) + grad phi) . n just outside each hole edge against v_sim_j . n, coded
/// independently of the BEM data (own centroid and normals)
func edgeCheck(_ holes: [[V2]], _ kappas: [Double], _ c: V2, _ f: BEMFaults, npts: Int = 8, epsRel: Double = 1e-6) -> JSON {
    let hs = HoleSystem(holes: holes, kappa: kappas, c: c, sub: 1, faults: f)
    let (xq, wq) = gauss01(npts)
    var avg: [Double] = [], pts: [Double] = []
    var gmax = 0.0
    for (j, H) in holes.enumerated() {
        let cj = polyCentroid(H)
        let m = H.count
        let orient: Double = shoelace(H) > 0 ? 1 : -1
        for i in 0..<m {
            let d = H[(i + 1) % m] - H[i]
            let L = d.norm
            let n = orient * V2(d.y, -d.x) / L
            var a = 0.0
            for (x_, w_) in zip(xq, wq) {
                let X = H[i] + x_ * d
                let Xo = X + (epsRel * L) * n
                let V = 0.5 * (Xo - c) + hs.gradPhi(Xo)
                let target = 0.5 * (cj - c) - 0.5 * kappas[j] * (X - cj)
                let r = (V - target).dot(n)
                pts.append(r)
                a += r * w_
                gmax = max(gmax, abs((1.0 + kappas[j]) / 2.0 * (X - cj).dot(n)))
            }
            avg.append(a)
        }
    }
    let rms = (avg.map { $0 * $0 }.reduce(0, +) / Double(avg.count)).squareRoot() / gmax
    return .obj([("edgeAvgRelRms", .num(rms)), ("edgeAvgRelMax", .num(avg.map { abs($0) }.max()! / gmax)),
                 ("pointRelRms", .num((pts.map { $0 * $0 }.reduce(0, +) / Double(pts.count)).squareRoot() / gmax)),
                 ("pointRelMax", .num(pts.map { abs($0) }.max()! / gmax)), ("passed", .bool(rms <= EDGE_RMS_TOL))])
}

/// bare boundary case (outer ring plus holes, no nozzle): RK4 from 0 to S_M with hole vertices on v_sim
func bareFlow(outer: [V2], holes: [[V2]], kappa: [Double], steps: Int = 240) -> ([V2], [[V2]], V2) {
    // material area centroid: outer centroid weighted minus holes
    func cen(_ Q: [V2]) -> (V2, Double) { (polyCentroid(Q), abs(shoelace(Q))) }
    let (co, ao) = cen(outer)
    var num = co * ao, den = ao
    for h in holes {
        let (ch, ah) = cen(h)
        num = num - ch * ah
        den -= ah
    }
    let c = num / den
    var O = outer
    var Hs = holes
    let h = S_M_BARE / Double(steps)
    func vel(_ O: [V2], _ Hs: [[V2]]) -> ([V2], [[V2]]) {
        let hs = HoleSystem(holes: Hs, kappa: kappa, c: c)
        return (O.map { hs.velocityOffBoundary($0) }, Hs.enumerated().map { j, H in H.map { hs.vSim(j, $0) } })
    }
    func add(_ O: [V2], _ Hs: [[V2]], _ dO: [V2], _ dH: [[V2]], _ f: Double) -> ([V2], [[V2]]) {
        (zip(O, dO).map { $0 + f * $1 }, zip(Hs, dH).map { H, D in zip(H, D).map { $0 + f * $1 } })
    }
    for _ in 0..<steps {
        let k1 = vel(O, Hs)
        let s2 = add(O, Hs, k1.0, k1.1, 0.5 * h)
        let k2 = vel(s2.0, s2.1)
        let s3 = add(O, Hs, k2.0, k2.1, 0.5 * h)
        let k3 = vel(s3.0, s3.1)
        let s4 = add(O, Hs, k3.0, k3.1, h)
        let k4 = vel(s4.0, s4.1)
        let f = h / 6
        O = (0..<O.count).map { O[$0] + f * (((k1.0[$0] + 2 * k2.0[$0]) + 2 * k3.0[$0]) + k4.0[$0]) }
        Hs = (0..<Hs.count).map { j in (0..<Hs[j].count).map { O2 in
            Hs[j][O2] + f * (((k1.1[j][O2] + 2 * k2.1[j][O2]) + 2 * k3.1[j][O2]) + k4.1[j][O2]) } }
    }
    return (O, Hs, c)
}

func rect(_ x0: Double, _ x1: Double, _ y0: Double, _ y1: Double, _ n: Int) -> [V2] {
    let per = 2 * ((x1 - x0) + (y1 - y0))
    return (0..<n).map { i in
        let s = per * Double(i) / Double(n)
        if s < x1 - x0 { return V2(x0 + s, y0) }
        if s < (x1 - x0) + (y1 - y0) { return V2(x1, y0 + s - (x1 - x0)) }
        if s < 2 * (x1 - x0) + (y1 - y0) { return V2(x1 - (s - (x1 - x0) - (y1 - y0)), y1) }
        return V2(x0, y1 - (s - 2 * (x1 - x0) - (y1 - y0)))
    }
}

func runEdgeChecks(inputs: [String]) -> JSON {
    let variants: [(String, BEMFaults)] = [("correct", BEMFaults()), ("F6_dataAboutC", BEMFaults(dataAboutBodyCentre: true)),
                                           ("F8_collocation", BEMFaults(gauss: 1))]
    var edge: [(String, JSON)] = []
    for path in inputs {
        guard let nm = try? NormalInput(path: path) else { continue }
        let holes = nm.holes.map { nm.loopPoints(nm.P, $0) }
        var cs = V2.zero, ars = 0.0
        for (i0, i1, i2) in nm.tris {
            let X = nm.Xn
            let ar = 0.5 * ((X[i1].x - X[i0].x) * (X[i2].y - X[i0].y) - (X[i1].y - X[i0].y) * (X[i2].x - X[i0].x))
            cs += ((X[i0] + X[i1] + X[i2]) / 3.0) * ar
            ars += ar
        }
        let c = cs / ars
        let Ao = abs(shoelace(nm.loopPoints(nm.P, nm.outer)))
        let kap = holes.map { -log(max(0.72, rhoTube(abs(shoelace($0)) / Ao, RHO_A_DESIGN))) / S_M_BARE }
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        edge.append((name, .obj(variants.map { ($0.0, edgeCheck(holes, kap, c, $0.1)) })))
        print("edge", name, variants.map { v in edgeCheck(holes, kap, c, v.1)["edgeAvgRelRms"]!.double })
    }
    // multi-hole thin web (review N4): per-hole rule against the product rule (total share)
    let outer = rect(-0.2, 0.2, -0.1, 0.1, 240)
    let holes = [Array(rect(-0.192, -0.008, -0.082, 0.082, 48).reversed()), Array(rect(0.008, 0.192, -0.082, 0.082, 48).reversed())]
    let Ao = abs(shoelace(outer))
    let fs = holes.map { abs(shoelace($0)) / Ao }
    let ftot = fs.reduce(0, +)
    var mh: [(String, JSON)] = [("holeShare", .nums(fs)), ("totalShare", .num(ftot)),
                                ("rhoTubePerHole", .nums(fs.map { rhoTube($0, RHO_A_DESIGN) })), ("rhoTubeTotal", .num(rhoTube(ftot, RHO_A_DESIGN)))]
    for (lab, rhos) in [("perHole", fs.map { max(0.72, rhoTube($0, RHO_A_DESIGN)) }), ("totalShare", fs.map { _ in max(0.72, rhoTube(ftot, RHO_A_DESIGN)) })] {
        let kap = rhos.map { -log($0) / S_M_BARE }
        let (O, Hs, _) = bareFlow(outer: outer, holes: holes, kappa: kap)
        let pred = zip(fs, rhos).map { $0 * $1 }.reduce(0, +) + (1 - ftot) * RHO_A_DESIGN
        var gap = Double.infinity
        for p in O { for H in Hs { gap = min(gap, closestOnPoly(p, H).1) } }
        let net0 = Ao - holes.map { abs(shoelace($0)) }.reduce(0, +)
        let net1 = abs(shoelace(O)) - Hs.map { abs(shoelace($0)) }.reduce(0, +)
        mh.append((lab, .obj([("rhoHEff", .nums(rhos)), ("outerLoopAreaRatio", .num(abs(shoelace(O)) / Ao)), ("predicted", .num(pred)),
                              ("holeRatios", .nums(zip(Hs, holes).map { abs(shoelace($0)) / abs(shoelace($1)) })),
                              ("netRatio", .num(net1 / net0)), ("minOuterToHoleVertexGap_mm", .num(gap * 1e3))])))
        print("multi-hole", lab, abs(shoelace(O)) / Ao, pred)
    }
    return .obj([("edge", .obj(edge)), ("multiHoleThinWeb", .obj(mh)), ("edgeRmsTol", .num(EDGE_RMS_TOL))])
}

/// R1: bare Poisson free-boundary growth on an annulus closes the hole at net ratio exp(t_close) (annulus_tests.py)
func poissonClosure(q0: Double, dt: Double = 1e-6) -> JSON {
    var Y = 1.0 + q0, y = q0
    func f(_ Y: Double, _ y: Double) -> (Double, Double) {
        let C = (Y - y) / (2 * log(Y / y))
        return (Y - 2 * C, y - 2 * C)
    }
    var t = 0.0
    while true {
        let k1 = f(Y, y)
        let y2 = (Y + 0.5 * dt * k1.0, y + 0.5 * dt * k1.1)
        if y2.1 <= 0 { break }
        let k2 = f(y2.0, y2.1)
        let y3 = (Y + 0.5 * dt * k2.0, y + 0.5 * dt * k2.1)
        if y3.1 <= 0 { break }
        let k3 = f(y3.0, y3.1)
        let y4 = (Y + dt * k3.0, y + dt * k3.1)
        if y4.1 <= 0 { break }
        let k4 = f(y4.0, y4.1)
        let Yn = Y + dt / 6 * (k1.0 + 2 * k2.0 + 2 * k3.0 + k4.0)
        let yn = y + dt / 6 * (k1.1 + 2 * k2.1 + 2 * k3.1 + k4.1)
        if yn <= 0 { break }
        Y = Yn
        y = yn
        t += dt
    }
    let tc = y > 0 ? t + y / max(-f(Y, y).1, 1e-300) : t
    let cf = (q0 + 1) * log(q0 + 1) - q0 * log(q0)
    return .obj([("q0", .num(q0)), ("closeTimeNumeric", .num(tc)), ("closeTimeClosedForm", .num(cf)),
                 ("netRatioAtCloseNumeric", .num(exp(tc))), ("netRatioAtCloseClosedForm", .num(exp(cf)))])
}
