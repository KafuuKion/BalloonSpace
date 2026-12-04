// Visible-spike measure on the outlines the app draws (reads the probe's BS_OUTLINES dumps).
//
// Build (no package needed):
//   swiftc -O scripts/dev/visible-spike/main.swift -o <tmp>/visible-spike
// Usage:
//   visible-spike scan <file.bsol>... [--scale px/m] [--r px] [--tv px] [--amin px2] [--csv dir]
//       per file: <dir>/<name>.vsp.csv (one row per frame) and <dir>/<name>.events.csv (one row
//       per spike run per frame), plus a summary line; scripts/dev/visible-spike/catalogue.py ranks them
//   visible-spike frame <file.bsol> <frame> [--vr a-b]     per-vertex values of one frame
//   visible-spike vpos <file.bsol> <frame> <v>             physical vertex position (m)
//   visible-spike render <file.bsol> <frame> <cx_m> <cy_m> <span_px> <out.png> [--zoom n]
//       the outline filled at the app's pixel scale with 4x4 supersampling (like 4x MSAA),
//       a span_px x span_px crop around (cx, cy), enlarged n times (nearest) for viewing
//   visible-spike preview <file.bsol> <frame> <cx_m> <cy_m> <out.png> [--join round]
//       the probe zoom panel's stroke (1.36 px/mm, 1.6 px, miter join) for comparison
//
// Measure: the drawn outline is the polygon of the published Float vertices (exact-boundary
// assets) or the pre-smoothed Catmull-Rom outline (others), at the app's default scale
// (900 px/m: pointsPerMeter ~450 x backing scale 2). A morphological opening of the filled
// (nonzero-winding) shape with a disc of radius r = 1 px removes every protrusion narrower
// than 2r (needles, teeth); a closing removes every notch narrower than 2r. The standoff of a
// vertex is its distance from the opened (outward) or closed (inward) shape, in px, capped at
// 12. A flat face, a smooth curve of radius >= r and a corner of interior angle theta lose only
// r (1/sin(theta/2) - 1): 0.41 r at 90 degrees. Only boundary pieces with fill on exactly one
// side count (self-overlapping lobes are not spikes). A run is visible when its peak standoff
// is >= 1.5 px (>= 1 px: marginal), its residue area >= 0.5 px2, and it is not a thin wall
// (the ray across it reaches another loop, or a part of the same loop farther along the arc
// than a needle could fold back: hole-to-outside walls, bridges). Inward runs record the
// authored turn at the vertex (birth frame, 3 mm arms) so squeezed authored clefts can be
// told from new notches.
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

struct Win { var x, y, w, h, rc: Double }
struct Frame {
    var n: Int; var t: Double; var phase: String; var fill: Float
    var windows: [Win]; var contacts: [(Int, Int)]
    var loopSizes: [Int]; var pts: [SIMD2<Double>]
    var renderSizes: [Int]; var renderPts: [SIMD2<Double>]
    /// The drawn outline: render loops when present, else the physical loops.
    var drawnSizes: [Int] { renderSizes.isEmpty ? loopSizes : renderSizes }
    var drawn: [SIMD2<Double>] { renderSizes.isEmpty ? pts : renderPts }
}
struct Dump { var exact: Bool; var nozzle: [Int]; var frames: [Frame] }

func readDump(_ path: String) -> Dump {
    let d = try! Data(contentsOf: URL(fileURLWithPath: path))
    var o = 0
    func i32() -> Int { let v = d.subdata(in: o..<o + 4).withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }; o += 4; return Int(Int32(littleEndian: v)) }
    func f64() -> Double { let v = d.subdata(in: o..<o + 8).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }; o += 8; return Double(bitPattern: UInt64(littleEndian: v)) }
    func f32() -> Float { let v = d.subdata(in: o..<o + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }; o += 4; return Float(bitPattern: UInt32(littleEndian: v)) }
    precondition(String(decoding: d.subdata(in: 0..<5), as: UTF8.self) == "BSOL1", "not a BSOL1 dump")
    o = 8
    let exact = i32() != 0
    let nz = (0..<i32()).map { _ in i32() }
    var frames: [Frame] = []
    while o + 4 <= d.count {
        precondition(String(decoding: d.subdata(in: o..<o + 4), as: UTF8.self) == "FRM1", "bad frame tag at \(o)")
        o += 4
        let n = i32(), t = f64()
        let pl = i32(); let phase = String(decoding: d.subdata(in: o..<o + pl), as: UTF8.self); o += pl
        let fill = f32()
        let ws = (0..<i32()).map { _ in Win(x: f64(), y: f64(), w: f64(), h: f64(), rc: f64()) }
        let cs = (0..<i32()).map { _ in (i32(), i32()) }
        let ls = (0..<i32()).map { _ in i32() }
        let pts = (0..<ls.reduce(0, +)).map { _ -> SIMD2<Double> in let x = Double(f32()); return SIMD2(x, Double(f32())) }
        let rs = (0..<i32()).map { _ in i32() }
        let rp = (0..<rs.reduce(0, +)).map { _ -> SIMD2<Double> in let x = Double(f32()); return SIMD2(x, Double(f32())) }
        frames.append(Frame(n: n, t: t, phase: phase, fill: fill, windows: ws, contacts: cs, loopSizes: ls, pts: pts, renderSizes: rs, renderPts: rp))
    }
    return Dump(exact: exact, nozzle: nz, frames: frames)
}

// MARK: geometry helpers
typealias P = SIMD2<Double>
@inline(__always) func cross(_ a: P, _ b: P) -> Double { a.x * b.y - a.y * b.x }
@inline(__always) func dot(_ a: P, _ b: P) -> Double { a.x * b.x + a.y * b.y }
@inline(__always) func len(_ a: P) -> Double { (a.x * a.x + a.y * a.y).squareRoot() }
@inline(__always) func segDist2(_ p: P, _ a: P, _ b: P) -> Double {
    let ab = b - a, l2 = dot(ab, ab)
    let t = l2 > 0 ? max(0, min(1, dot(p - a, ab) / l2)) : 0
    let q = a + ab * t - p
    return dot(q, q)
}

/// Uniform bucket grid of point or segment ids.
struct Grid {
    let x0, y0, cell: Double; let nx, ny: Int
    var buckets: [[Int32]]
    init(x0: Double, y0: Double, x1: Double, y1: Double, cell: Double) {
        self.x0 = x0; self.y0 = y0; self.cell = cell
        nx = max(1, Int(((x1 - x0) / cell).rounded(.up)) + 1); ny = max(1, Int(((y1 - y0) / cell).rounded(.up)) + 1)
        buckets = Array(repeating: [], count: nx * ny)
    }
    @inline(__always) func ix(_ x: Double) -> Int { max(0, min(nx - 1, Int(((x - x0) / cell).rounded(.down)))) }
    @inline(__always) func iy(_ y: Double) -> Int { max(0, min(ny - 1, Int(((y - y0) / cell).rounded(.down)))) }
    mutating func insert(_ id: Int, minX: Double, minY: Double, maxX: Double, maxY: Double) {
        for j in iy(minY)...iy(maxY) { for i in ix(minX)...ix(maxX) { buckets[j * nx + i].append(Int32(id)) } }
    }
    func query(minX: Double, minY: Double, maxX: Double, maxY: Double, _ body: (Int) -> Void) {
        for j in iy(minY)...iy(maxY) { for i in ix(minX)...ix(maxX) { for id in buckets[j * nx + i] { body(Int(id)) } } }
    }
}

struct Outline {
    var loops: [[P]]   // px, interior on the left of every edge (outer CCW, holes CW)
    var ids: [[Int]]   // index of each point in the drawn outline as dumped
    init(sizes: [Int], pts: [P], scale: Double) {
        var k = 0
        var ls: [[P]] = sizes.map { n in defer { k += n }; return (0..<n).map { pts[k + $0] * scale } }
        k = 0
        var ix: [[Int]] = sizes.map { n in defer { k += n }; return Array(k..<(k + n)) }
        func area(_ l: [P]) -> Double { var a = 0.0; for i in l.indices { a += cross(l[i], l[(i + 1) % l.count]) }; return 0.5 * a }
        if let outer = ls.indices.max(by: { abs(area(ls[$0])) < abs(area(ls[$1])) }) {
            for i in ls.indices {
                let a = area(ls[i])
                if (i == outer && a < 0) || (i != outer && a > 0) { ls[i].reverse(); ix[i].reverse() }
            }
        }
        loops = ls; ids = ix
    }
}

/// Per-vertex visible standoff (px): `out` beyond the opening (protrusions), `inn` beyond the
/// closing (notches), both capped at `cap`. `area(p, sign)`: the area (px^2, 4x4 subsamples
/// per px) of the residue (outline minus opening, or closing minus outline) within
/// `reach` px of p: how much of the screen the feature covers.
struct Standoff {
    var out: [[Double]]; var inn: [[Double]]
    var area: (P, Double, Double) -> (area: Double, attach: Int)
    var isWall: (Int, [Int], Double, Double) -> Bool
}

func standoff(_ o: Outline, r: Double, cap: Double = 12, spacing: Double = 0.05) -> Standoff {
    // The drawn shape is the nonzero-winding union of the loops (overlapping triangles are
    // still one silhouette). Only the parts of edges with fill on exactly one side are its
    // boundary: edges inside an overlap, and zero-area hairs (fill on neither side), are not.
    var raw: [(P, P)] = []
    for l in o.loops where l.count >= 3 { for i in l.indices { raw.append((l[i], l[(i + 1) % l.count])) } }
    func winding(_ p: P) -> Int {
        var w = 0
        for (a, b) in raw {
            if a.y <= p.y { if b.y > p.y && cross(b - a, p - a) > 0 { w += 1 } }
            else if b.y <= p.y && cross(b - a, p - a) < 0 { w -= 1 }
        }
        return w
    }
    /// Boundary pieces (<= 0.5 px) with their unit normal toward the fill.
    var segs: [(P, P)] = [], inward: [P] = [], pieceLoop: [Int] = [], pieceArc: [Double] = []
    /// Arc length (px) along each loop at each vertex, and each loop's length.
    var arcAt: [[Double]] = [], loopLen: [Double] = []
    for l in o.loops {
        var acc = 0.0, a: [Double] = []
        for i in l.indices { a.append(acc); acc += len(l[(i + 1) % l.count] - l[i]) }
        arcAt.append(a); loopLen.append(acc)
    }
    /// Per loop and vertex: inward normal of the boundary piece ending / starting there (nil if none).
    var endN: [[P?]] = o.loops.map { [P?](repeating: nil, count: $0.count) }
    var startN = endN
    for (li, l) in o.loops.enumerated() where l.count >= 3 {
        let m = l.count
        for i in 0..<m {
            let a = l[i], b = l[(i + 1) % m], e = b - a, el = len(e)
            guard el > 1e-12 else { continue }
            let left = P(-e.y, e.x) / el, eps = 1e-3
            let k = max(1, Int((el / 0.5).rounded(.up)))
            for j in 0..<k {
                let p0 = a + e * (Double(j) / Double(k)), p1 = a + e * (Double(j + 1) / Double(k)), mid = (p0 + p1) * 0.5
                let inL = winding(mid + left * eps) != 0, inR = winding(mid - left * eps) != 0
                guard inL != inR else { continue }
                let n = inL ? left : left * -1
                segs.append((p0, p1)); inward.append(n); pieceLoop.append(li)
                pieceArc.append(arcAt[li][i] + el * (Double(j) + 0.5) / Double(k))
                if j == 0 { startN[li][i] = n }
                if j == k - 1 { endN[li][(i + 1) % m] = n }
            }
        }
    }
    var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
    for l in o.loops { for p in l { minX = min(minX, p.x); minY = min(minY, p.y); maxX = max(maxX, p.x); maxY = max(maxY, p.y) } }
    let pad = 2 * r + cap + 2
    minX -= pad; minY -= pad; maxX += pad; maxY += pad
    var eg = Grid(x0: minX, y0: minY, x1: maxX, y1: maxY, cell: max(r, 0.5))
    for (k, s) in segs.enumerated() { eg.insert(k, minX: min(s.0.x, s.1.x), minY: min(s.0.y, s.1.y), maxX: max(s.0.x, s.1.x), maxY: max(s.0.y, s.1.y)) }
    func clear(_ c: P) -> Bool {
        let r2 = r * r * (1 - 1e-6)
        var ok = true
        eg.query(minX: c.x - r, minY: c.y - r, maxX: c.x + r, maxY: c.y + r) { k in
            if ok && segDist2(c, segs[k].0, segs[k].1) < r2 { ok = false }
        }
        return ok
    }
    // Centres of discs of radius r touching the boundary from the fill side (sign +1) or the
    // empty side (-1); a centre at least r from every boundary piece is wholly on that side.
    func centres(_ sign: Double) -> (Grid, [P]) {
        var cg = Grid(x0: minX, y0: minY, x1: maxX, y1: maxY, cell: max(r, 0.5))
        var store: [P] = []
        func tryC(_ c: P) {
            guard clear(c) else { return }
            store.append(c); cg.insert(store.count - 1, minX: c.x, minY: c.y, maxX: c.x, maxY: c.y)
        }
        for (k, s) in segs.enumerated() {
            let e = s.1 - s.0, el = len(e), n = inward[k] * sign
            let steps = max(1, Int((el / spacing).rounded(.up)))
            for j in 0...steps { tryC(s.0 + e * (Double(j) / Double(steps)) + n * r) }
        }
        // fans at the outline's vertices, between the normals of the boundary pieces meeting there
        for (li, l) in o.loops.enumerated() {
            for i in l.indices {
                guard let n1 = endN[li][i], let n2 = startN[li][i] else { continue }
                let a1 = n1 * sign, a2 = n2 * sign
                let turn = atan2(cross(a1, a2), dot(a1, a2))
                let k = Int((abs(turn) * r / spacing).rounded(.up))
                guard k > 1 else { continue }
                let a0 = atan2(a1.y, a1.x)
                for j in 1..<k { let th = a0 + turn * Double(j) / Double(k); tryC(l[i] + P(cos(th), sin(th)) * r) }
            }
        }
        return (cg, store)
    }
    let cin = centres(1), cout = centres(-1)
    func measure(_ c: (Grid, [P])) -> [[Double]] {
        let (cg, store) = c
        let reach = r + cap
        return o.loops.enumerated().map { li, l in l.enumerated().map { i, p in
            guard endN[li][i] != nil || startN[li][i] != nil else { return 0 }
            var best = Double.infinity
            cg.query(minX: p.x - reach, minY: p.y - reach, maxX: p.x + reach, maxY: p.y + reach) { k in
                let d = len(store[k] - p); if d < best { best = d }
            }
            return min(cap, max(0, best - r))
        } }
    }
    /// The residue component at p (4x4 subsamples per px, within `reach` px): its area (px^2)
    /// and its attachments, the separate places where it meets the opened (closed) shape or
    /// runs out of the window. A needle, tooth or corner cap is attached once; a thin wall or
    /// bridge between two thick parts twice or more.
    func area(_ p: P, _ sign: Double, _ reach: Double) -> (area: Double, attach: Int) {
        let (cg, store) = sign > 0 ? cin : cout
        let ss = 4, step = 1.0 / Double(ss)
        let x0 = (p.x - reach).rounded(.down), y0 = (p.y - reach).rounded(.down)
        let nx = Int(((p.x + reach).rounded(.up) - x0) / step), ny = Int(((p.y + reach).rounded(.up) - y0) / step)
        // 0 empty side or beyond reach, 1 residue, 2 covered by the opened (closed) shape
        var st = [UInt8](repeating: 0, count: nx * ny)
        for j in 0..<ny {
            let y = y0 + (Double(j) + 0.5) * step
            var xs: [(Double, Int)] = []
            for (a, b) in raw where (a.y <= y) != (b.y <= y) {
                xs.append((a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x), b.y > a.y ? 1 : -1))
            }
            xs.sort { $0.0 < $1.0 }
            var w = 0, k = 0
            for i in 0..<nx {
                let x = x0 + (Double(i) + 0.5) * step
                while k < xs.count && xs[k].0 < x { w += xs[k].1; k += 1 }
                let q = P(x, y)
                guard (w != 0) == (sign > 0), dot(q - p, q - p) <= reach * reach else { continue }
                // covered if at least r from the outline or within r of a centre
                var far = true
                eg.query(minX: q.x - r, minY: q.y - r, maxX: q.x + r, maxY: q.y + r) { e in
                    if far && segDist2(q, segs[e].0, segs[e].1) < r * r { far = false }
                }
                var covered = far
                if !covered {
                    cg.query(minX: q.x - r, minY: q.y - r, maxX: q.x + r, maxY: q.y + r) { c in
                        if !covered && dot(store[c] - q, store[c] - q) <= r * r * (1 + 1e-6) { covered = true }
                    }
                }
                st[j * nx + i] = covered ? 2 : 1
            }
        }
        if let dbg = debugGrid {
            // black: empty side, red: residue, white: covered by the opened (closed) shape
            var img = "P3\n\(nx) \(ny)\n255\n"
            for j in stride(from: ny - 1, through: 0, by: -1) { img += (0..<nx).map { ["0 0 0", "220 30 30", "255 255 255"][Int(st[j * nx + $0])] }.joined(separator: " ") + "\n" }
            try? img.write(toFile: dbg, atomically: true, encoding: .utf8)
        }
        // the residue cell nearest p seeds the component (thin tips: up to 2.5 px away)
        var seed = -1, sd = Double.infinity
        for j in 0..<ny { for i in 0..<nx where st[j * nx + i] == 1 {
            let q = P(x0 + (Double(i) + 0.5) * step, y0 + (Double(j) + 0.5) * step), d = dot(q - p, q - p)
            if d < sd { sd = d; seed = j * nx + i }
        } }
        guard seed >= 0, sd <= 6.25 else { return (0, 0) }
        var comp = [Bool](repeating: false, count: nx * ny), stack = [seed], cells = 0
        comp[seed] = true
        // attachment cells: component cells next to a covered cell or at the edge of reach
        var attach = [Bool](repeating: false, count: nx * ny)
        while let c = stack.popLast() {
            cells += 1
            let i = c % nx, j = c / nx
            var edge = false
            for (di, dj) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let ii = i + di, jj = j + dj
                guard ii >= 0, jj >= 0, ii < nx, jj < ny else { edge = true; continue }
                let q = P(x0 + (Double(ii) + 0.5) * step, y0 + (Double(jj) + 0.5) * step)
                if dot(q - p, q - p) > reach * reach { edge = true; continue }
                let n = jj * nx + ii
                if st[n] == 2 { edge = true }
                if st[n] == 1 && !comp[n] { comp[n] = true; stack.append(n) }
            }
            if edge { attach[c] = true }
        }
        // attachment clusters (8-connected, bridging gaps of one cell)
        var seen = [Bool](repeating: false, count: nx * ny), clusters = 0
        for c0 in 0..<(nx * ny) where attach[c0] && !seen[c0] {
            clusters += 1
            var st2 = [c0]; seen[c0] = true
            while let c = st2.popLast() {
                let i = c % nx, j = c / nx
                for dj in -2...2 { for di in -2...2 {
                    let ii = i + di, jj = j + dj
                    guard ii >= 0, jj >= 0, ii < nx, jj < ny else { continue }
                    let n = jj * nx + ii
                    if attach[n] && !seen[n] { seen[n] = true; st2.append(n) }
                } }
            }
        }
        return (Double(cells) / Double(ss * ss), clusters)
    }
    /// A thin wall or bridge rather than a needle: across the residue (a ray from a vertex
    /// toward the fill, or away from it for notches, up to 2r + 0.5 px) the other side is
    /// another loop or a part of this loop farther along it than around the tip of a needle
    /// of this height. Decided by the majority of the run's vertices standing off >= 0.5 px.
    func isWall(_ li: Int, _ run: [Int], _ peak: Double, _ sign: Double) -> Bool {
        var far = 0, near = 0
        let reachT = 2 * r + 0.5, around = 2 * (peak + r) + 2
        for i in run {
            guard let nA = endN[li][i] ?? startN[li][i] else { continue }
            let nB = startN[li][i] ?? nA
            var n = nA + nB; let nl = len(n); guard nl > 1e-9 else { continue }
            n = n / nl * sign
            let p = o.loops[li][i]
            var bestT = Double.infinity, bestK = -1
            eg.query(minX: p.x - reachT, minY: p.y - reachT, maxX: p.x + reachT, maxY: p.y + reachT) { k in
                let (a, b) = segs[k], e = b - a, den = cross(n, e)
                guard abs(den) > 1e-12 else { return }
                let t = cross(a - p, e) / den, u = cross(a - p, n) / den
                if t > 0.05 && t <= reachT && u >= 0 && u <= 1 && t < bestT { bestT = t; bestK = k }
            }
            guard bestK >= 0 else { continue }
            if pieceLoop[bestK] != li { far += 1; continue }
            var d = abs(pieceArc[bestK] - arcAt[li][i]); d = min(d, loopLen[li] - d)
            if d > around { far += 1 } else { near += 1 }
        }
        return far > near
    }
    return Standoff(out: measure(cin), inn: measure(cout), area: area, isWall: isWall)
}

/// The probe preview's stroke artefact: the reqj zoom panel strokes the physical outline at
/// 1.6 px (300 px over 0.22 m) with CoreGraphics' default miter join (limit 10), so a vertex
/// whose interior angle theta lies between 11.5 and ~60 degrees grows a miter tip
/// 0.8 (1/sin(theta/2) - 1) preview px beyond a round join, whatever the size of the fold
/// behind it. Returns per physical vertex that extra length (preview px; 0 when beveled).
func previewMiter(_ f: Frame, previewScale: Double, width: Double = 1.6, limit: Double = 10) -> [Double] {
    var out = [Double](repeating: 0, count: f.pts.count)
    var k = 0
    for n in f.loopSizes {
        defer { k += n }
        // CoreGraphics joins consecutive non-degenerate segments
        var ids: [Int] = []
        for i in 0..<n where ids.isEmpty || len(f.pts[k + i] - f.pts[ids.last!]) * previewScale > 1e-4 { ids.append(k + i) }
        if ids.count > 2, len(f.pts[ids.first!] - f.pts[ids.last!]) * previewScale <= 1e-4 { ids.removeLast() }
        let m = ids.count
        guard m >= 3 else { continue }
        for j in 0..<m {
            let a = f.pts[ids[(j + m - 1) % m]], p = f.pts[ids[j]], b = f.pts[ids[(j + 1) % m]]
            let u = a - p, v = b - p, lu = len(u), lv = len(v)
            guard lu > 0, lv > 0 else { continue }
            let theta = acos(max(-1, min(1, dot(u, v) / (lu * lv))))
            let ratio = 1 / max(sin(theta / 2), 1e-12)
            if ratio <= limit { out[ids[j]] = width / 2 * (ratio - 1) }
        }
    }
    return out
}

// MARK: CLI
var args = Array(CommandLine.arguments.dropFirst())
func opt(_ name: String, _ def: Double) -> Double {
    if let i = args.firstIndex(of: name), i + 1 < args.count { let v = Double(args[i + 1])!; args.removeSubrange(i...(i + 1)); return v }
    return def
}
func optS(_ name: String) -> String? {
    if let i = args.firstIndex(of: name), i + 1 < args.count { let v = args[i + 1]; args.removeSubrange(i...(i + 1)); return v }
    return nil
}
let scale = opt("--scale", 900) / 1000 * 1000   // px per metre
let rad = opt("--r", 1.0)
let thr = opt("--t", 1.0)
let visT = opt("--tv", 1.5)
let aMin = opt("--amin", 0.5)
let zoom = Int(opt("--zoom", 8))
let csvDir = optS("--csv")
let vrange = optS("--vr")
let joinStyle = optS("--join") ?? "miter"
let previewScale = opt("--pscale", 300 / 0.22)
let debugGrid = optS("--grid")
guard let cmd = args.first else { print("usage: visible-spike scan|frame|render ..."); exit(2) }

/// Runs of consecutive vertices at or above `t` (cyclic per loop): (loop, peak vertex, peak, run length).
func events(_ v: [[Double]], _ t: Double) -> [(loop: Int, at: Int, peak: Double, n: Int, run: [Int])] {
    var out: [(Int, Int, Double, Int, [Int])] = []
    for (li, l) in v.enumerated() {
        let m = l.count
        guard m > 0 else { continue }
        guard let start = (0..<m).first(where: { l[$0] < t }) else {
            let mx = l.indices.max(by: { l[$0] < l[$1] })!; out.append((li, mx, l[mx], m, Array(0..<m))); continue
        }
        var k = 1
        while k <= m {
            let i = (start + k) % m
            if l[i] >= t {
                var j = k, peakI = i, members: [Int] = []
                while j <= m && l[(start + j) % m] >= t { let q = (start + j) % m; members.append(q); if l[q] > l[peakI] { peakI = q }; j += 1 }
                // widen to the neighbours still standing off >= 0.5 px (the needle's sides)
                var lo = members.first!, hi = members.last!
                while l[(lo - 1 + m) % m] >= 0.5 && members.count < m { lo = (lo - 1 + m) % m; members.insert(lo, at: 0) }
                while l[(hi + 1) % m] >= 0.5 && members.count < m { hi = (hi + 1) % m; members.append(hi) }
                out.append((li, peakI, l[peakI], j - k, members)); k = j
            } else { k += 1 }
        }
    }
    return out
}

switch cmd {
case "scan":
    // Visible: standoff >= --tv (1.5 px) with a residue of at least --amin (0.5 px^2);
    // marginal: standoff >= --t (1 px). Writes <csv>/<name>.vsp.csv (per frame) and
    // <csv>/<name>.events.csv (each run of vertices >= --t: peak, area, contact).
    for path in args.dropFirst() {
        let dump = readDump(path)
        let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        var csv = "frame,t,phase,fill,out_px,out_v,out_area,inn_px,inn_v,inn_area,visible,marginal,contacts,miter_px,miter_v\n"
        var ev = "frame,t,phase,sign,v,standoff_px,area_px2,run,contact,visible,knot_mm,attach,wall,authored_deg\n"
        var nVis = 0, nMarg = 0, peak = 0.0, peakF = -1, peakV = -1, peakS = "+", miterMax = 0.0, nMiter = 0
        // Authored turn per physical vertex (deg, + convex) on the first (birth, standard) frame,
        // between the outline points 3 mm of arc before and after it.
        var authored = [Double](repeating: 0, count: dump.frames.first?.pts.count ?? 0)
        if let f0 = dump.frames.first {
            var start = 0
            for (li, n) in f0.loopSizes.enumerated() {
                defer { start += n }
                let l = Array(f0.pts[start..<(start + n)])
                var a2 = 0.0; for i in 0..<n { a2 += cross(l[i], l[(i + 1) % n]) }
                let orient = (li == 0 ? 1.0 : -1.0) * (a2 >= 0 ? 1 : -1)
                func arm(_ i: Int, _ dir: Int) -> P {
                    var acc = 0.0, j = i
                    for _ in 0..<n { let k = (j + dir + n) % n, e = len(l[k] - l[j]); if acc + e >= 0.003 { return l[j] + (l[k] - l[j]) * ((0.003 - acc) / max(e, 1e-12)) }; acc += e; j = k }
                    return l[j]
                }
                for i in 0..<n {
                    let a = l[i] - arm(i, -1), b = arm(i, 1) - l[i]
                    authored[start + i] = orient * atan2(cross(a, b), dot(a, b)) * 180 / .pi
                }
            }
        }
        for f in dump.frames {
            let o = Outline(sizes: f.drawnSizes, pts: f.drawn, scale: scale)
            let s = standoff(o, r: rad)
            let contact = Set(f.contacts.map(\.0))
            /// physical vertex of a drawn point (nearest physical vertex for render outlines)
            func phys(_ li: Int, _ i: Int) -> Int {
                let d = o.ids[li][i]
                guard !f.renderSizes.isEmpty else { return d }
                let q = f.drawn[d]
                return f.pts.indices.min { len(f.pts[$0] - q) < len(f.pts[$1] - q) }!
            }
            var best: [(Double, Int, Double)] = [(0, -1, 0), (0, -1, 0)]   // out, inn: standoff, v, area
            var vis = false, marg = false
            for (sign, vals) in [(1.0, s.out), (-1.0, s.inn)] {
                for e in events(vals, thr) {
                    let p = o.loops[e.loop][e.at], v = phys(e.loop, e.at)
                    let (area, attach) = s.area(p, sign, e.peak + rad + 0.5)
                    let wall = s.isWall(e.loop, e.run, e.peak, sign)
                    let isVis = e.peak >= visT && area >= aMin && !wall
                    vis = vis || isVis; marg = true
                    let k = sign > 0 ? 0 : 1
                    if e.peak > best[k].0 { best[k] = (e.peak, v, area) }
                    // arc length (mm) along the physical loop holding v to the nearest nozzle vertex
                    var knot = Double.nan
                    do {
                        var start = 0
                        for n in f.loopSizes {
                            defer { start += n }
                            guard v >= start && v < start + n else { continue }
                            for z in dump.nozzle where z >= start && z < start + n {
                                for dir in [1, -1] {
                                    var acc = 0.0, j = v
                                    while j != z && acc < 1 { let k = start + ((j - start + dir + n) % n); acc += len(f.pts[k] - f.pts[j]); j = k }
                                    if j == z { knot = knot.isNaN ? acc : min(knot, acc) }
                                }
                            }
                        }
                    }
                    ev += "\(f.n),\(String(format: "%.4f", f.t)),\(f.phase),\(sign > 0 ? "+" : "-"),\(v),\(String(format: "%.3f", e.peak)),\(String(format: "%.2f", area)),\(e.n),\(contact.contains(v) ? 1 : 0),\(isVis ? 1 : 0),\(knot.isNaN ? "nan" : String(format: "%.1f", knot * 1000)),\(attach),\(wall ? 1 : 0),\(v < authored.count ? String(format: "%.0f", authored[v]) : "nan")\n"
                    if e.peak > peak { peak = e.peak; peakF = f.n; peakV = v; peakS = sign > 0 ? "+" : "-" }
                }
            }
            if vis { nVis += 1 }
            if marg { nMarg += 1 }
            let mt = previewMiter(f, previewScale: previewScale)
            let mi = mt.indices.max { mt[$0] < mt[$1] } ?? -1
            let mx = mi >= 0 ? mt[mi] : 0
            miterMax = max(miterMax, mx); if mx >= 2 { nMiter += 1 }
            func fm(_ x: Double) -> String { String(format: "%.3f", x) }
            csv += "\(f.n),\(String(format: "%.4f", f.t)),\(f.phase),\(String(format: "%.4f", f.fill)),\(fm(best[0].0)),\(best[0].1),\(fm(best[0].2)),\(fm(best[1].0)),\(best[1].1),\(fm(best[1].2)),\(vis ? 1 : 0),\(marg ? 1 : 0),\(f.contacts.count),\(fm(mx)),\(mi)\n"
        }
        if let dir = csvDir {
            try! csv.write(toFile: dir + "/" + name + ".vsp.csv", atomically: true, encoding: .utf8)
            try! ev.write(toFile: dir + "/" + name + ".events.csv", atomically: true, encoding: .utf8)
        }
        print(String(format: "%@: frames %d, visible %d, marginal %d, peak %@%.2f px f%d v%d, preview miter >= 2 px %d (max %.1f)",
                     name, dump.frames.count, nVis, nMarg, peakS, peak, peakF, peakV, nMiter, miterMax))
    }
case "frame":
    let dump = readDump(args[1]); let fn = Int(args[2])!
    guard let f = dump.frames.first(where: { $0.n == fn }) else { print("no frame"); exit(1) }
    let o = Outline(sizes: f.drawnSizes, pts: f.drawn, scale: scale)
    let s = standoff(o, r: rad)
    let mt = previewMiter(f, previewScale: previewScale)
    print("frame \(f.n) t \(f.t) \(f.phase) fill \(f.fill) windows \(f.windows.count) contacts \(f.contacts.count) loops \(f.drawnSizes)")
    let contact = Set(f.contacts.map(\.0))
    // --vr a-b: print these drawn points whatever their values
    let vr = (vrange ?? "").split(separator: "-").compactMap { Int($0) }
    for (li, l) in o.loops.enumerated() {
        for (i, p) in l.enumerated() {
            let d = o.ids[li][i], m = f.renderSizes.isEmpty ? mt[d] : 0
            let inRange = vr.count == 2 && d >= vr[0] && d <= vr[1]
            guard (debugGrid == nil && (s.out[li][i] >= 0.2 || s.inn[li][i] >= 0.2 || m >= 1)) || inRange else { continue }
            let a = s.out[li][i] >= 0.5 ? s.area(p, 1, s.out[li][i] + rad + 0.5) : s.inn[li][i] >= 0.5 ? s.area(p, -1, s.inn[li][i] + rad + 0.5) : (area: 0.0, attach: 0)
            print(String(format: "L%d v%d (%.2f, %.2f mm) out %.2f inn %.2f px area %.2f px2 attach %d miter %.1f%@", li, d, p.x / scale * 1000, p.y / scale * 1000, s.out[li][i], s.inn[li][i], a.area, a.attach, m, contact.contains(d) ? " contact" : ""))
        }
    }
case "vpos":
    // vpos <file> <frame> <v>: the physical vertex position (m)
    let dump = readDump(args[1]); let fn = Int(args[2])!, v = Int(args[3])!
    guard let f = dump.frames.first(where: { $0.n == fn }), v < f.pts.count else { print("no frame"); exit(1) }
    print(String(format: "%.6f %.6f", f.pts[v].x, f.pts[v].y))
case "render":
    let dump = readDump(args[1]); let fn = Int(args[2])!
    let cx = Double(args[3])!, cy = Double(args[4])!, span = Int(args[5])!, outPath = args[6]
    guard let f = dump.frames.first(where: { $0.n == fn }) else { print("no frame"); exit(1) }
    let ss = 4, W = span * ss
    guard let ctx = CGContext(data: nil, width: W, height: W, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
    ctx.setShouldAntialias(false)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: W))
    func pt(_ p: P) -> CGPoint { CGPoint(x: (p.x - cx) * scale * Double(ss) + Double(W) / 2, y: (p.y - cy) * scale * Double(ss) + Double(W) / 2) }
    for w in f.windows {
        let a = pt(P(w.x, w.y)), c = pt(P(w.x + w.w, w.y + w.h))
        ctx.setFillColor(CGColor(red: 0.7, green: 0.7, blue: 0.7, alpha: 1)); ctx.fill(CGRect(x: a.x, y: a.y, width: c.x - a.x, height: c.y - a.y))
    }
    ctx.beginPath()
    var k = 0
    for n in f.drawnSizes { for i in 0..<n { let q = pt(f.drawn[k + i]); if i == 0 { ctx.move(to: q) } else { ctx.addLine(to: q) } }; ctx.closePath(); k += n }
    ctx.setFillColor(CGColor(red: 0.75, green: 0.1, blue: 0.1, alpha: 1)); ctx.fillPath(using: .winding)
    // box-filter the 4x4 samples to one pixel (what 4x MSAA resolves to), then enlarge (nearest)
    let src = ctx.data!.assumingMemoryBound(to: UInt8.self)
    let Z = span * zoom
    guard let lo = CGContext(data: nil, width: Z, height: Z, bitsPerComponent: 8, bytesPerRow: Z * 4, space: CGColorSpaceCreateDeviceRGB(),
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
    let dst = lo.data!.assumingMemoryBound(to: UInt8.self)
    for py in 0..<span { for px in 0..<span {
        var acc = [0, 0, 0, 0]
        for sy in 0..<ss { for sx in 0..<ss { let o = ((py * ss + sy) * W + px * ss + sx) * 4; for c in 0..<4 { acc[c] += Int(src[o + c]) } } }
        for zy in 0..<zoom { for zx in 0..<zoom {
            let o = ((py * zoom + zy) * Z + px * zoom + zx) * 4
            // light grid between screen pixels
            let edge = zoom >= 6 && (zx == 0 || zy == 0)
            for c in 0..<4 { dst[o + c] = UInt8(acc[c] / (ss * ss) - (edge && c < 3 ? min(acc[c] / (ss * ss), 18) : 0)) }
        } }
    } }
    guard let img = lo.makeImage(), let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
    CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
    print("wrote \(outPath)")
case "preview":
    // The probe's reqj zoom panel (300 px over 0.22 m, 1.6 px black stroke over a 0.45-alpha
    // fill, CoreGraphics default miter join, limit 10), or the same with --join round.
    // preview <file> <frame> <cx_m> <cy_m> <out.png> [--join miter|round] [--pscale px/m] [--zoom n]
    let dump = readDump(args[1]); let fn = Int(args[2])!
    let cx = Double(args[3])!, cy = Double(args[4])!, outPath = args[5]
    guard let f = dump.frames.first(where: { $0.n == fn }) else { print("no frame"); exit(1) }
    let ps = previewScale, W = 300 / max(1, zoom / 4)
    guard let ctx = CGContext(data: nil, width: W, height: W, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: W))
    func pt(_ p: P) -> CGPoint { CGPoint(x: (p.x - cx) * ps + Double(W) / 2, y: (p.y - cy) * ps + Double(W) / 2) }
    for w in f.windows {
        let a = pt(P(w.x, w.y)), c = pt(P(w.x + w.w, w.y + w.h))
        ctx.setFillColor(CGColor(red: 0.62, green: 0.62, blue: 0.62, alpha: 1)); ctx.fill(CGRect(x: a.x, y: a.y, width: c.x - a.x, height: c.y - a.y))
    }
    ctx.beginPath()
    var k = 0
    for n in f.loopSizes { for i in 0..<n { let q = pt(f.pts[k + i]); if i == 0 { ctx.move(to: q) } else { ctx.addLine(to: q) } }; ctx.closePath(); k += n }
    ctx.setFillColor(CGColor(red: 0.95, green: 0.25, blue: 0.25, alpha: 0.45)); ctx.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.9))
    ctx.setLineWidth(1.6)
    if joinStyle == "round" { ctx.setLineJoin(.round) } else if joinStyle == "bevel" { ctx.setLineJoin(.bevel) }
    ctx.drawPath(using: .eoFillStroke)
    let Z = W * max(1, zoom / 4) * 2
    guard let src = ctx.makeImage(), let lo = CGContext(data: nil, width: Z, height: Z, bitsPerComponent: 8, bytesPerRow: Z * 4, space: CGColorSpaceCreateDeviceRGB(),
                                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
    lo.interpolationQuality = .none
    lo.draw(src, in: CGRect(x: 0, y: 0, width: Z, height: Z))
    guard let img = lo.makeImage(), let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
    CGImageDestinationAddImage(dest, img, nil); CGImageDestinationFinalize(dest)
    print("wrote \(outPath)")
default:
    print("unknown command \(cmd)"); exit(2)
}
