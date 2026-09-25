import Foundation

// P3-D2a quasi-static preview (kinematic, allocation layer only, no Kernel dynamics).
//
// Geometry: every material triangle takes its own shape from the author tri-state key frames at its fill (the mean of its
// vertices' omega-smoothed fills), and the triangles are stitched into one embedded outline by least squares
// (min sum_t A_t |grad x - F_t|^2, one vertex at the lips pinned). The per-vertex interpolation of design 3.1 is not used
// for the picture: the key frames are anchored at the knot, so vertices of neighbouring regions with very different fills
// are taken from key frames of very different size and position and the raw reference is not embedded (see README).

struct LFStitcher {
    let n: Int
    let pin: Int
    let tris: [[Int]]
    let grads: [[Vec2]]   // per triangle, per corner: gradient coefficient G_v (2-vector)
    let weights: [Double]
    let chol: [Double]    // lower Cholesky factor of the reduced (n-1) system, row major
    let index: [Int]      // vertex -> reduced index (-1 for the pin)
    let m: Int

    init(mesh: P3LFMesh) {
        n = mesh.vertexCount
        pin = mesh.lips.0
        tris = mesh.triangles
        var g: [[Vec2]] = [], w: [Double] = []
        for t in tris {
            let e1 = mesh.normal[t[1]] - mesh.normal[t[0]], e2 = mesh.normal[t[2]] - mesh.normal[t[0]]
            let det = e1.x * e2.y - e2.x * e1.y
            // inverse of E = [e1 e2] (columns): row vectors r1, r2 with grad u = (u1 - u0) r1 + (u2 - u0) r2
            let r1 = Vec2(x: e2.y / det, y: -e2.x / det), r2 = Vec2(x: -e1.y / det, y: e1.x / det)
            g.append([Vec2.zero - r1 - r2, r1, r2])
            w.append(0.5 * abs(det))
        }
        grads = g; weights = w
        var idx = [Int](repeating: -1, count: n)
        var c = 0
        for v in 0..<n where v != pin { idx[v] = c; c += 1 }
        index = idx; m = c
        var L = [Double](repeating: 0, count: c * c)
        for (ti, t) in tris.enumerated() {
            for a in 0..<3 { for b in 0..<3 {
                let ia = idx[t[a]], ib = idx[t[b]]
                if ia < 0 || ib < 0 { continue }
                L[ia * c + ib] += w[ti] * Vec2.dot(g[ti][a], g[ti][b])
            } }
        }
        // dense Cholesky
        for j in 0..<c {
            var d = L[j * c + j]
            for k in 0..<j { d -= L[j * c + k] * L[j * c + k] }
            let r = d.squareRoot()
            L[j * c + j] = r
            for i in (j + 1)..<max(j + 1, c) {
                var s = L[i * c + j]
                for k in 0..<j { s -= L[i * c + k] * L[j * c + k] }
                L[i * c + j] = s / r
            }
        }
        chol = L
    }

    func solve(_ b: [Double]) -> [Double] {
        var y = b
        for i in 0..<m {
            var s = y[i]
            for k in 0..<i { s -= chol[i * m + k] * y[k] }
            y[i] = s / chol[i * m + i]
        }
        for i in stride(from: m - 1, through: 0, by: -1) {
            var s = y[i]
            for k in (i + 1)..<max(i + 1, m) { s -= chol[k * m + i] * y[k] }
            y[i] = s / chol[i * m + i]
        }
        return y
    }

    /// Stitched positions for per-triangle fills.
    func positions(mesh: P3LFMesh, triangleFills tf: [Double], pinFill: Double) -> [Vec2] {
        var bx = [Double](repeating: 0, count: m), by = [Double](repeating: 0, count: m)
        let xp = mesh.rawPosition(pin, fill: pinFill)
        for (ti, t) in tris.enumerated() {
            let f = tf[ti]
            let y0 = mesh.rawPosition(t[0], fill: f), y1 = mesh.rawPosition(t[1], fill: f), y2 = mesh.rawPosition(t[2], fill: f)
            // target gradient rows F[c,:] = sum_v Y_v,c G_v
            let fx = grads[ti][0] * y0.x + grads[ti][1] * y1.x + grads[ti][2] * y2.x
            let fy = grads[ti][0] * y0.y + grads[ti][1] * y1.y + grads[ti][2] * y2.y
            for a in 0..<3 {
                let ia = index[t[a]]
                if ia < 0 { continue }
                bx[ia] += weights[ti] * Vec2.dot(grads[ti][a], fx)
                by[ia] += weights[ti] * Vec2.dot(grads[ti][a], fy)
                // pinned neighbour moves to the right-hand side
                for b in 0..<3 where t[b] == pin {
                    let l = weights[ti] * Vec2.dot(grads[ti][a], grads[ti][b])
                    bx[ia] -= l * xp.x; by[ia] -= l * xp.y
                }
            }
        }
        let sx = solve(bx), sy = solve(by)
        return (0..<n).map { v in v == pin ? xp : Vec2(x: sx[index[v]], y: sy[index[v]]) }
    }
}

enum LFPreview {
    static let h = 1.0 / 240.0

    struct Scenario { let name: String; let shape: String; let source: String; let ramp: String; let tiers: [(String, Double)] }

    static func all(_ ctx: inout LFContext) throws {
        let scenarios = [
            Scenario(name: "notes-nozzle", shape: "notes", source: "nozzle", ramp: "std", tiers: [("default", 1)]),
            Scenario(name: "notes-cursorRH", shape: "notes", source: "cursorRH", ramp: "std", tiers: [("default", 1)]),
            Scenario(name: "bunny-ear", shape: "bunny", source: "cursorEar", ramp: "std", tiers: [("default", 1)]),
            Scenario(name: "round-neck", shape: "round", source: "nozzle", ramp: "max", tiers: LFGatesDynamic.neckTiers)]
        let dir = ctx.out.appendingPathComponent("sequences")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for sc in scenarios {
            var panels: [[String: Any]] = []
            var meshInfo: [String: Any] = [:]
            for (tier, m) in sc.tiers {
                for s in lfSettings {
                    let map = try ctx.map(sc.shape, P3LFSetting(s, neckMultiplier: m))
                    let drv = ctx.driver(map)
                    let src: P3LFSource = sc.source == "cursorRH" ? LFGatesDynamic.notesCursorRH(map)
                        : sc.source == "cursorEar" ? LFGatesDynamic.bunnyCursorEar(map) : map.nozzle
                    let segs: [P3LFSegment]
                    if sc.ramp == "max" {
                        let aEnd = drv.areaOf(amount: drv.amount(area: drv.maxArea) * (1 - 1e-9))
                        segs = drv.ramp(from: drv.deflatedArea, to: aEnd, seconds: 15, h: h, mode: .inflate(src)) + drv.rest(at: aEnd, seconds: 1, h: h)
                    } else {
                        segs = LFOrder.inflation(drv, rate: lfRates[0], to: 1.10 * drv.standardArea, mode: .inflate(src))
                    }
                    let tr = lfRun(map, segs, from: map.uniformState(fill: 0))
                    let st = LFStitcher(mesh: map.mesh)
                    let g = lfGroups(map)
                    var frames: [[String: Any]] = []
                    for i in Swift.stride(from: 0, to: tr.fills.count, by: 8) {
                        let base = map.baseVertexFills(tr.fills[i])
                        let tf = map.mesh.triangles.map { t in (base[t[0]] + base[t[1]] + base[t[2]]) / 3 }
                        let pos = st.positions(mesh: map.mesh, triangleFills: tf, pinFill: base[map.mesh.lips.0])
                        frames.append(["t": tr.t[i], "F": map.globalFill(area: tr.target[i]), "L": tr.lambda[i],
                                       "g": g.names.map { map.groupMax(g.of($0), tr.fills[i]) },
                                       "tf": tf.map { ($0 * 1e4).rounded() / 1e4 },
                                       "x": pos.flatMap { [($0.x * 1e5).rounded() / 1e5, ($0.y * 1e5).rounded() / 1e5] }])
                    }
                    if meshInfo.isEmpty {
                        meshInfo = ["triangles": map.mesh.triangles, "loops": map.mesh.loops,
                                    "triRegion": map.partition.triangleRegion, "neck": map.partition.neckRegion ?? -1,
                                    "groups": g.names]
                    }
                    panels.append(["setting": s.rawValue, "tier": tier, "m": m, "frames": frames])
                    lfNote("preview \(sc.name) \(s.rawValue) \(tier): \(frames.count) frames")
                }
            }
            var doc = meshInfo
            doc["name"] = sc.name; doc["panels"] = panels
            try JSONSerialization.data(withJSONObject: doc).write(to: dir.appendingPathComponent("\(sc.name).json"))
        }
    }
}
