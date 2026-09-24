// Exterior Neumann hole flow (decision 274, second-round decision 3), port of
// candidate-tri-state-reference-ssf-2026-09-23/scripts/hole_bem.py.
//
// v(x) = 0.5 (x - c) + grad phi(x), phi the single-layer potential of piecewise-constant densities on the straight hole
// panels; Galerkin projection of sigma/2 + K sigma = g with g = -(1 + kappa_j)/2 (x - c_j) . n on hole j (normal out
// of the hole), so every hole edge moves with "translate with the body, contract about the hole's own area centroid".
// Inner integrals are the closed forms of a straight segment, outer integral `gauss`-point Gauss-Legendre, flat self
// panel 0. Hole vertices move with v_sim (hole_slip none) or with v_sim + tau t (hole_slip flow, red control R14).

import Foundation

let TWO_PI = 2.0 * Double.pi

struct Panel {
    let a: V2, b: V2, dh: V2, mh: V2, len: Double
    init(_ a: V2, _ b: V2) {
        self.a = a
        self.b = b
        let d = b - a
        len = d.norm
        dh = d / len
        mh = V2(-dh.y, dh.x)
    }
}

/// int_0^L (x - y)/|x - y|^2 dt along the panel (gradient of segLogint), closed form with the branch-free atan2
@inline(__always) func segGradint(_ x: V2, _ p: Panel) -> V2 {
    let R = x - p.a
    let al = R.x * p.dh.x + R.y * p.dh.y
    let b = p.dh.x * R.y - p.dh.y * R.x
    let z0 = -al
    let z1 = p.len - al
    let r0 = z0 * z0 + b * b
    let r1 = z1 * z1 + b * b
    let lg = -0.5 * (log(r1) - log(r0))
    let th = atan2(b * (z1 - z0), b * b + z0 * z1)
    return V2(lg * p.dh.x + th * p.mh.x, lg * p.dh.y + th * p.mh.y)
}

/// int_0^L log|x - y| dt along the panel, closed form z log r - z + |beta| atan(z/|beta|)
@inline(__always) func segLogint(_ x: V2, _ p: Panel) -> Double {
    let R = x - p.a
    let al = R.x * p.dh.x + R.y * p.dh.y
    let be = abs(p.dh.x * R.y - p.dh.y * R.x)
    @inline(__always) func F(_ t: Double) -> Double {
        let z = t - al
        let r2 = z * z + be * be
        let lg = r2 > 0 ? 0.5 * log(r2) : 0.0
        let at = be > 0 ? be * atan2(z, be) : 0.0
        return z * lg - z + at
    }
    return F(p.len) - F(0.0)
}

/// Faults for red controls only (the Python scripts inject them by patching modules at call time).
struct BEMFaults {
    var dataAboutBodyCentre = false   // R18 F6: Neumann data centred on c instead of c_j
    var gauss = 16                    // R18 F8: 1 = midpoint collocation
    var vSimNoTranslation = false     // R16: v_sim without the body translation 0.5 (c_j - c)
}

struct HoleSystem {
    let holes: [[V2]]
    let kappa: [Double]
    let c: V2
    let sub: Int
    var cj: [V2] = []
    var panels: [Panel] = []
    var normals: [V2] = []
    var owner: [Int] = []
    var g: [Double] = []
    var sigma: [Double] = []
    let faults: BEMFaults

    init(holes: [[V2]], kappa: [Double], c: V2, sub: Int = 1, faults: BEMFaults = BEMFaults()) {
        self.holes = holes
        self.kappa = kappa
        self.c = c
        self.sub = sub
        self.faults = faults
        for (j, H) in holes.enumerated() {
            let m = H.count
            let sg: Double = shoelace(H) > 0 ? 1.0 : -1.0
            cj.append(holeCentroid(H))
            var nn = [V2]()
            nn.reserveCapacity(m)
            for i in 0..<m {
                let d = H[(i + 1) % m] - H[i]
                let v = V2(d.y, -d.x) * sg
                nn.append(v / v.norm)
            }
            for q in 0..<sub {
                for i in 0..<m {
                    let H1 = H[(i + 1) % m]
                    let a = H[i] + (H1 - H[i]) * (Double(q) / Double(sub))
                    let b = H[i] + (H1 - H[i]) * (Double(q + 1) / Double(sub))
                    panels.append(Panel(a, b))
                    normals.append(nn[i])
                    owner.append(j)
                }
            }
        }
        let P = panels.count
        g = [Double](repeating: 0, count: P)
        for i in 0..<P {
            let j = owner[i]
            let mid = 0.5 * (panels[i].a + panels[i].b)
            let centre = faults.dataAboutBodyCentre ? c : cj[j]
            g[i] = -(1.0 + kappa[j]) / 2.0 * (mid - centre).dot(normals[i])
        }
        let (xq, wq) = gauss01(faults.gauss)
        var K = [Double](repeating: 0, count: P * P)
        for (x_, w_) in zip(xq, wq) {
            for i in 0..<P {
                let pi = panels[i]
                let Xq = pi.a + x_ * (pi.b - pi.a)
                let n = normals[i]
                for k in 0..<P where k != i {
                    let gr = segGradint(Xq, panels[k])
                    K[i * P + k] += w_ * ((n.x * gr.x + n.y * gr.y) / TWO_PI)
                }
            }
        }
        for i in 0..<P { K[i * P + i] += 0.5 }
        sigma = luSolve(K, g, P) ?? [Double](repeating: .nan, count: P)
    }

    func gradPhi(_ x: V2) -> V2 {
        var sx = 0.0, sy = 0.0
        for (k, p) in panels.enumerated() {
            let gr = segGradint(x, p)
            sx += gr.x * sigma[k]
            sy += gr.y * sigma[k]
        }
        return V2(sx / TWO_PI, sy / TWO_PI)
    }

    func phi(_ x: V2) -> Double {
        var s = 0.0
        for (k, p) in panels.enumerated() { s += segLogint(x, p) * sigma[k] }
        return s / TWO_PI
    }

    func vSim(_ j: Int, _ x: V2) -> V2 {
        if faults.vSimNoTranslation { return -0.5 * kappa[j] * (x - cj[j]) }
        return 0.5 * (cj[j] - c) - 0.5 * kappa[j] * (x - cj[j])
    }

    /// v_sim + tau t on the vertices of hole j (hole_slip 'flow', red control R14)
    func holeVertexVelocity(_ j: Int) -> [V2] {
        let H = holes[j]
        let m = H.count
        let Psi = H.map { phi($0) + (1.0 + kappa[j]) / 4.0 * ($0 - cj[j]).norm2 }
        var out = [V2]()
        for i in 0..<m {
            let Hp = H[(i + 1) % m], Hm = H[(i + m - 1) % m]
            let h1 = (H[i] - Hm).norm, h2 = (Hp - H[i]).norm
            let Pp = Psi[(i + 1) % m], Pm = Psi[(i + m - 1) % m]
            let tau = (h1 * h1 * Pp - h2 * h2 * Pm + (h2 * h2 - h1 * h1) * Psi[i]) / (h1 * h2 * (h1 + h2))
            var t = Hp - Hm
            t = t / t.norm
            out.append(vSim(j, H[i]) + tau * t)
        }
        return out
    }

    /// index of the hole containing each point (even-odd), -1 outside all holes; later holes win as in numpy
    func insideHole(_ x: V2) -> Int {
        var out = -1
        for (j, H) in holes.enumerated() {
            var inside = false
            let m = H.count
            for k in 0..<m {
                let a = H[k], b = H[(k + 1) % m]
                let cond = (a.y > x.y) != (b.y > x.y)
                if cond {
                    let xi = a.x + (x.y - a.y) / (b.y - a.y) * (b.x - a.x)
                    if x.x < xi { inside.toggle() }
                }
            }
            if inside { out = j }
        }
        return out
    }

    /// field at points not on a hole boundary: body field outside holes, v_sim inside hole j
    func velocityOffBoundary(_ x: V2) -> V2 {
        let ih = insideHole(x)
        if ih >= 0 { return vSim(ih, x) }
        return 0.5 * (x - c) + gradPhi(x)
    }

    /// Neumann residual diagnostics (flux error per hole), as hole_bem.neumann_residual (flux part only)
    func fluxRelErr() -> [Double] {
        var num = [Double](repeating: 0, count: holes.count)
        var den = [Double](repeating: 0, count: holes.count)
        for i in 0..<panels.count {
            num[owner[i]] += sigma[i] * panels[i].len
            den[owner[i]] += g[i] * panels[i].len
        }
        return zip(num, den).map { $0 / $1 - 1.0 }
    }
}

/// hole_bem.centroid (6a denominator form)
func holeCentroid(_ Q: [V2]) -> V2 {
    let n = Q.count
    var cr = 0.0, sx = 0.0, sy = 0.0
    for i in 0..<n {
        let p = Q[i], q = Q[(i + 1) % n]
        let c = p.x * q.y - q.x * p.y
        cr += c
        sx += (p.x + q.x) * c
        sy += (p.y + q.y) * c
    }
    let a = 0.5 * cr
    return V2(sx / (6.0 * a), sy / (6.0 * a))
}

/// round-1 uniform sink of density f on the polygon H: grad of (f/2pi) int_H log|x-y| dy (hole_flow 'uniform')
func uniformHoleVelocity(_ x: V2, _ H: [V2], _ f: Double) -> V2 {
    let m = H.count
    let s = sgn(shoelace(H))
    var ax = 0.0, ay = 0.0
    for e in 0..<m {
        let a = H[e], b = H[(e + 1) % m]
        let d = b - a
        var n = V2(d.y, -d.x) * s
        n = n / n.norm
        let I = segLogint(x, Panel(a, b))
        ax += I * n.x
        ay += I * n.y
    }
    return V2(-(f / TWO_PI) * ax, -(f / TWO_PI) * ay)
}
