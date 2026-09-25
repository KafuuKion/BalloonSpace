import Foundation

// P3-D2a gate harness: schedules (1.x ramps linear in moles through the P3-D1 Phi(n), 1.x puffs, rests), trajectories,
// gate-side region groups (classification only, not part of the model) and small helpers.

struct LFPhi {
    let nStd: Double, nMax: Double, n: [Double], fill: [Double], puff: Double
    func fill(moles x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= nMax { return 1 }
        let u = x / nMax * Double(n.count - 1)
        let i = min(Int(u), n.count - 2)
        let t = u - Double(i)
        return fill[i] + (fill[i + 1] - fill[i]) * t
    }
    func moles(fill f: Double) -> Double {
        var lo = 0.0, hi = nMax
        for _ in 0..<200 {
            let mid = 0.5 * (lo + hi)
            if mid <= lo || mid >= hi { break }
            if fill(moles: mid) < f { lo = mid } else { hi = mid }
        }
        return 0.5 * (lo + hi)
    }
    static func load(_ url: URL) throws -> [String: LFPhi] {
        let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [[String: Any]]
        var out: [String: LFPhi] = [:]
        for r in rows {
            out[r["shape"] as! String] = LFPhi(nStd: r["nStd"] as! Double, nMax: r["nMax"] as! Double, n: r["n"] as! [Double],
                                              fill: r["fill"] as! [Double], puff: r["puffMoles"] as! Double)
        }
        return out
    }
}

/// Gas input description in moles (or in area for shapes without a registrable single cell, i.e. donut).
struct LFDriver {
    let map: P3LocalFillMap
    let phi: LFPhi?
    func area(moles n: Double) -> Double { map.totalArea.area(at: phi!.fill(moles: n)) }
    var standardArea: Double { map.totalArea.area(at: 0.5) }
    var deflatedArea: Double { map.totalArea.area(at: 0) }
    var maxArea: Double { map.totalArea.area(at: 1) }
    /// Amount coordinate: moles when Phi is available, otherwise area.
    func amount(area a: Double) -> Double { phi != nil ? phi!.moles(fill: map.globalFill(area: a)) : a }
    func areaOf(amount x: Double) -> Double { phi != nil ? area(moles: x) : x }

    /// Ramp linear in the amount from `a0` to `a1` (areas) in `seconds` at step h (1.x rampTotal is linear in moles).
    func ramp(from a0: Double, to a1: Double, seconds: Double, h: Double, mode: P3LFMode) -> [P3LFSegment] {
        let x0 = amount(area: a0), x1 = amount(area: a1)
        let steps = max(1, Int((seconds / h).rounded()))
        return (1...steps).map { i in
            let x = x0 + (x1 - x0) * Double(i) / Double(steps)
            return P3LFSegment(targetArea: i == steps ? a1 : areaOf(amount: x), h: h, mode: mode)
        }
    }

    /// 1.x puffs (771.12 mL ambient, 0.1 s smoothing) clicked back to back until `a1`.
    func puffs(from a0: Double, to a1: Double, h: Double, mode: P3LFMode) -> [P3LFSegment] {
        guard let phi else { return ramp(from: a0, to: a1, seconds: 0.1 * (a1 - a0) / (0.05 * standardArea), h: h, mode: mode) }
        let x0 = phi.moles(fill: map.globalFill(area: a0)), x1 = phi.moles(fill: map.globalFill(area: a1))
        let rate = phi.puff / 0.1
        let seconds = (x1 - x0) / rate
        let steps = max(1, Int((seconds / h).rounded(.up)))
        return (1...steps).map { i in
            let x = min(x0 + rate * h * Double(i), x1)
            return P3LFSegment(targetArea: i == steps ? a1 : area(moles: x), h: h, mode: mode)
        }
    }

    func rest(at a: Double, seconds: Double, h: Double) -> [P3LFSegment] {
        (0..<max(1, Int((seconds / h).rounded()))).map { _ in P3LFSegment(targetArea: a, h: h, mode: .rest) }
    }
}

struct LFTrajectory {
    var t: [Double] = []
    var fills: [[Double]] = []
    var target: [Double] = []
    var lambda: [Double] = []
    var bracket: [Double] = []
    var residual: [Double] = []
    var quick: [Bool] = []
    var theta: [[Double]] = []
    var cPlus: [[Double]] = []
    var dissipation: [Double] = []
    var release: [Double] = []
    var failure: String? = nil
    var final: P3LocalFillState

    init(start: P3LocalFillState) { final = start }
}

func lfRun(_ map: P3LocalFillMap, _ segs: [P3LFSegment], from start: P3LocalFillState, t0: Double = 0,
           diagnostics: Bool = false, into traj: inout LFTrajectory) {
    var st = start
    var t = t0
    for seg in segs {
        switch map.allocate(st, seg, diagnostics: diagnostics) {
        case let .success((s, d)):
            st = s
            t += seg.h
            traj.t.append(t); traj.fills.append(s.fill); traj.target.append(seg.targetArea)
            traj.lambda.append(d.lambda); traj.bracket.append(d.bracketWidth); traj.residual.append(d.residualRelative)
            traj.quick.append(d.quickCheckHit)
            if diagnostics {
                traj.theta.append(d.theta); traj.cPlus.append(d.premiumPlus)
                traj.dissipation.append(d.dissipation); traj.release.append(d.release)
            }
        case let .failure(e):
            traj.failure = "\(e)"
            traj.final = st
            return
        }
    }
    traj.final = st
}

func lfRun(_ map: P3LocalFillMap, _ segs: [P3LFSegment], from start: P3LocalFillState, diagnostics: Bool = false) -> LFTrajectory {
    var tr = LFTrajectory(start: start)
    lfRun(map, segs, from: start, diagnostics: diagnostics, into: &tr)
    return tr
}

/// Gate-side region groups (classification only). The names follow requirement 4.2.1 and the design's simplified
/// region maps; the real SSF meshes merge some of them (see README).
struct LFGroups {
    var names: [String]
    var members: [[Int]]
    func index(_ name: String) -> Int { names.firstIndex(of: name)! }
    func of(_ name: String) -> [Int] { members[index(name)] }
}

func lfGroups(_ map: P3LocalFillMap) -> LFGroups {
    let p = map.partition
    let body = (0..<p.regionCount).filter { !p.isNeck[$0] }
    var names: [String] = [], members: [[Int]] = []
    func add(_ n: String, _ m: [Int]) { names.append(n); members.append(m) }
    let shape = map.mesh.shape.replacingOccurrences(of: "-mirror", with: "")
    let mir = map.mesh.shape.hasSuffix("-mirror")
    func c(_ k: Int) -> Vec2 { let v = p.centroid[k]; return mir ? Vec2(x: -v.x, y: v.y) : v }
    switch shape {
    case "notes":
        // LH left head, LS left stem, BL/BR beam, RS right side of the right connection, RH right head
        var g = [String: [Int]]()
        for k in body {
            let q = c(k)
            let n: String
            if q.y < -0.26 && q.x < 0.25 { n = "LH" } else if q.y < -0.26 { n = "RH" } else if q.x < 0.23 { n = "LS" }
            else if q.y > -0.19 && q.x < 0.32 { n = "BL" } else if q.y > -0.19 { n = "BR" } else { n = "RS" }
            g[n, default: []].append(k)
        }
        for n in ["LH", "LS", "BL", "BR", "RS", "RH"] { add(n, g[n] ?? []) }
    case "bunny":
        var g = [String: [Int]]()
        for k in body {
            let q = c(k)
            let n = q.y > -0.21 ? (q.x < 0.3 ? "EAR_L" : "EAR_R") : "BODY"
            g[n, default: []].append(k)
        }
        for n in ["EAR_L", "BODY", "EAR_R"] { add(n, g[n] ?? []) }
    default:
        for k in body { add("R\(k)", [k]) }
    }
    if let nk = p.neckRegion { add("NECK", [nk]) }
    return LFGroups(names: names, members: members)
}

extension P3LocalFillMap {
    func fLambda(_ k: Int, _ f: Double) -> Double { laws[k].lambdaLinearFill(f) }
    func groupMax(_ g: [Int], _ fills: [Double]) -> Double { g.map { fLambda($0, fills[$0]) }.max() ?? 0 }
    func groupMin(_ g: [Int], _ fills: [Double]) -> Double { g.map { fLambda($0, fills[$0]) }.min() ?? 0 }
    var bodyRegions: [Int] { (0..<regionCount).filter { !partition.isNeck[$0] } }
}

func fmt(_ x: Double, _ d: Int = 3) -> String { x.isFinite ? String(format: "%.\(d)f", x) : "\(x)" }
func fmtE(_ x: Double) -> String { String(format: "%.2e", x) }

/// Bitwise digest of a trajectory (FNV-1a over the bit patterns of every fill).
func lfDigest(_ tr: LFTrajectory) -> UInt64 {
    var h: UInt64 = 0xcbf29ce484222325
    for row in tr.fills { for v in row { h ^= v.bitPattern; h = h &* 0x100000001b3 } }
    return h
}

struct LFGateRow {
    var gate: String
    var shape: String
    var setting: String
    var pass: Bool
    var detail: String
    var numbers: [String: Double] = [:]
}
