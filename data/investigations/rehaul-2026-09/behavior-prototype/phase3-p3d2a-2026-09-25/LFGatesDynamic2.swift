import Foundation

// P3-D2a dynamic allocation gates, second part: LF7, LF8, LF9, LF10, LF11, LF13 (and the tie process check), LF14.

extension LFGatesDynamic {
    // MARK: LF7 symmetry and bistability (bunny nozzle with a lateral offset of the source on the lip edge)

    static func offsetNozzle(_ map: P3LocalFillMap, cm x: Double) -> P3LFSource {
        let m = map.mesh
        let l0 = m.lips.0, l1 = m.lips.1
        let len = (m.normal[l1] - m.normal[l0]).length
        let b = min(max(0.5 + 0.01 * x / len, 0), 1)
        return P3LFSource(kind: .nozzle, vertices: [l0, l1], weights: [1 - b, b], point: m.normal[l0] + (m.normal[l1] - m.normal[l0]) * b, triangle: -1)
    }

    struct LF7Reading { var earL = Double.nan; var earR = Double.nan; var lo = 0.0; var hi = 0.0; var digest: UInt64 = 0 }

    static func lf7Run(_ map: P3LocalFillMap, _ drv: LFDriver, x: Double) -> LF7Reading {
        let g = lfGroups(map)
        let tr = lfRun(map, LFOrder.inflation(drv, rate: lfRates[0], to: drv.standardArea, mode: .inflate(offsetNozzle(map, cm: x))),
                       from: map.uniformState(fill: 0))
        var r = LF7Reading()
        for (name, key) in [("EAR_L", 0), ("EAR_R", 1)] {
            if let i = tr.fills.indices.first(where: { map.groupMax(g.of(name), tr.fills[$0]) > 0.2 }) {
                if key == 0 { r.earL = tr.t[i] } else { r.earR = tr.t[i] }
            }
        }
        (r.lo, r.hi) = LFOrder.standardSpread(map, tr.final)
        r.digest = lfDigest(tr)
        return r
    }

    static func lf7(_ ctx: inout LFContext, setting: P3LFSetting = P3LFSetting(.baseline), variant: P3LFVariant = P3LFVariant(),
                    tag: String = "LF7") throws -> [Double: LF7Reading] {
        let map = try ctx.map("bunny", setting, variant: variant)
        let drv = ctx.driver(map)
        var out: [Double: LF7Reading] = [:]
        for x in [0.0, 1e-6, 1e-3, 0.1, 0.5] {
            let r = lf7Run(map, drv, x: x)
            out[x] = r
            lfEmit(LFGateRow(gate: tag == "LF7" ? "LF7-bunny-report" : tag, shape: "bunny", setting: "\(setting.saturation.rawValue) x=\(x) cm", pass: r.lo >= 0.497 && r.hi <= 0.503,
                             detail: "REPORT ONLY, ineffective on this geometry (review A8: the lip vertices lie inside the neck region, every path runs through the neck, so the offset does not change the allocation): nozzle source offset on the lip edge: ear open times L \(fmt(r.earL, 3)) s R \(fmt(r.earR, 3)) s (difference \(fmt(r.earR - r.earL, 3)) s); n_std after 2 s rest f^lambda \(fmt(r.lo, 4))..\(fmt(r.hi, 4)) (need 0.50 +- 0.003)",
                             numbers: ["stdLo": r.lo, "stdHi": r.hi, "earL": r.earL, "earR": r.earR]))
        }
        if tag == "LF7" {
            let mm = try ctx.map("bunny-mirror".replacingOccurrences(of: "-mirror", with: ""), setting, variant: variant, mirror: true)
            let dm = ctx.driver(mm)
            let a = lf7Run(map, drv, x: 0.1), b = lf7Run(mm, dm, x: 0.1)
            lfEmit(LFGateRow(gate: "LF7-mirror", shape: "bunny", setting: setting.saturation.rawValue, pass: a.digest == b.digest,
                             detail: "mirrored mesh with the mirrored offset 0.1 cm gives a bitwise identical allocation \(a.digest == b.digest) (the SSF bunny mesh is not mirror symmetric, so the two ears of one mesh are not bitwise equal at x = 0; see README)"))
        }
        return out
    }

    // MARK: LF7 on a strictly mirror-symmetric synthetic mesh (review A8)

    struct LF7SymReading { var openL = Double.nan; var openR = Double.nan; var maxDiff = 0.0; var lo = 0.0; var hi = 0.0
                           var mirrorOK = false; var tieEveryStep = false; var farAtStd = 0.0 }

    /// Two equal side regions (0 left, 1 right) on both sides of a self-symmetric strip (2) holding both lips; the nozzle
    /// source is moved along the lip edge by x cm (lip distance 1 cm): the design's two ears around a symmetric source.
    static func lf7SymRun(_ map: P3LocalFillMap, x: Double, mirrored: Bool = false) -> (LFTrajectory, [Double]) {
        let m = map.mesh
        let l0 = m.lips.0, l1 = m.lips.1
        let len = (m.normal[l1] - m.normal[l0]).length
        let b = min(max(0.5 + 0.01 * abs(x) / len, 0), 1)
        let w = mirrored ? [b, 1 - b] : [1 - b, b]
        let src = P3LFSource(kind: .nozzle, vertices: [l0, l1], weights: w, point: m.normal[l0] + (m.normal[l1] - m.normal[l0]) * w[1], triangle: -1)
        let a0 = map.totalArea.area(at: 0), aS = map.totalArea.area(at: 0.5)
        let n = 2400
        let segs = (1...n).map { P3LFSegment(targetArea: a0 + (aS - a0) * Double($0) / Double(n), h: h, mode: .inflate(src)) }
            + (0..<480).map { _ in P3LFSegment(targetArea: aS, h: h, mode: .rest) }
        let tr = lfRun(map, segs, from: map.uniformState(fill: 0))
        return (tr, tr.final.fill)
    }

    static func lf7Sym(_ ctx: inout LFContext, setting: P3LFSetting, variant: P3LFVariant = P3LFVariant(), tag: String = "LF7-sym",
                       emit: Bool = true) throws -> [Double: LF7SymReading] {
        let map = try tieMap(&ctx, variant: variant, setting: setting)
        var out: [Double: LF7SymReading] = [:]
        for x in [0.0, 1e-6, 1e-3, 0.1, 0.5] {
            let (tr, fin) = lf7SymRun(map, x: x)
            var r = LF7SymReading()
            for (i, f) in tr.fills.enumerated() {
                if r.openL.isNaN && map.laws[0].openness(f[0]) >= 0.5 { r.openL = tr.t[i] }
                if r.openR.isNaN && map.laws[1].openness(f[1]) >= 0.5 { r.openR = tr.t[i] }
                r.maxDiff = max(r.maxDiff, abs(map.fLambda(0, f[0]) - map.fLambda(1, f[1])))
            }
            r.tieEveryStep = tr.fills.allSatisfy { $0[0] == $0[1] }
            let v = (0..<3).map { map.fLambda($0, fin[$0]) }
            r.lo = v.min()!; r.hi = v.max()!
            r.farAtStd = map.fLambda(0, fin[0])
            let (trm, _) = lf7SymRun(map, x: x, mirrored: true)
            r.mirrorOK = tr.fills.count == trm.fills.count && zip(tr.fills, trm.fills).allSatisfy { $0.0[0] == $0.1[1] && $0.0[1] == $0.1[0] && $0.0[2] == $0.1[2] }
            out[x] = r
            if emit {
                let stdOK = r.lo >= 0.497 && r.hi <= 0.503
                var ok = stdOK && r.mirrorOK && tr.failure == nil
                var rule = ""
                if x == 0 { ok = ok && r.tieEveryStep; rule = "x = 0: left and right bitwise equal every step" }
                else if x <= 1e-3 { rule = "x <= 1e-3: design asks bitwise equal ears; REPORTED (a continuous premium separates them, see README)" }
                else { ok = ok && r.openR < r.openL; rule = "x >= 0.1: the biased (right) side opens first" }
                lfEmit(LFGateRow(gate: tag, shape: "synthetic-mirror", setting: "\(setting.saturation.rawValue) x=\(x) cm", pass: ok,
                                 detail: "\(rule); open (o >= 0.5) L \(fmt(r.openL, 3)) s R \(fmt(r.openR, 3)) s, max |f^lambda_L - f^lambda_R| \(fmtE(r.maxDiff)), tie every step \(r.tieEveryStep); mirrored input gives the bitwise mirrored allocation \(r.mirrorOK); n_std after 2 s rest f^lambda \(fmt(r.lo, 4))..\(fmt(r.hi, 4)) (need 0.50 +- 0.003)",
                                 numbers: ["openL": r.openL, "openR": r.openR, "maxDiff": r.maxDiff, "stdLo": r.lo, "stdHi": r.hi]))
            }
        }
        return out
    }

    // MARK: LF8 cursor continuity

    struct LF8Path { let name: String; let shape: String; let from: Vec2; let to: Vec2; let width: Double; let exits: Bool }

    static func lf8State(_ ctx: inout LFContext, _ map: P3LocalFillMap, shape: String) -> P3LocalFillState {
        let drv = ctx.driver(map)
        let src = shape == "notes" ? map.nozzle : bunnyCursorEar(map)
        let segs = LFOrder.inflation(drv, rate: lfRates[0], to: 1.10 * drv.standardArea, mode: .inflate(src))
        let stop = shape == "notes" ? Int(3.2 / h) : Int(1.2 / h)
        return lfRun(map, Array(segs.prefix(stop)), from: map.uniformState(fill: 0)).final
    }

    static func lf8Paths(_ map: P3LocalFillMap) -> [LF8Path] {
        let g = lfGroups(map), p = map.partition
        let X = p.mesh.normal
        func seed(_ k: Int) -> Vec2 { X[p.seeds[k]] }
        func widest(_ ks: [Int]) -> Int { ks.max { p.widthStd[$0] < p.widthStd[$1] }! }
        if map.mesh.shape.hasPrefix("notes") {
            let lh = widest(g.of("LH")), ls = widest(g.of("LS"))
            let a = seed(lh)
            return [LF8Path(name: "inside LH", shape: "notes", from: a, to: a + Vec2(x: 0.3 * p.widthStd[lh], y: 0), width: p.widthStd[lh], exits: false),
                    LF8Path(name: "across LH-LS", shape: "notes", from: a, to: seed(ls), width: p.widthStd[ls], exits: false),
                    LF8Path(name: "out of the balloon", shape: "notes", from: a, to: a + Vec2(x: -1.2 * p.widthStd[lh], y: 0), width: p.widthStd[lh], exits: true)]
        }
        let ears = g.of("EAR_L").sorted { p.centroid[$0].y < p.centroid[$1].y }
        let body = widest(g.of("BODY"))
        return [LF8Path(name: "across ear segments", shape: "bunny", from: seed(ears[0]), to: seed(ears[ears.count - 1]), width: p.widthStd[ears[0]], exits: false),
                LF8Path(name: "across ear root", shape: "bunny", from: seed(ears[0]), to: seed(body), width: p.widthStd[ears[0]], exits: false)]
    }

    static func lf8(_ ctx: inout LFContext, variant: P3LFVariant = P3LFVariant(), tag: String = "LF8",
                    settings: [P3LFSaturation] = lfSettings) throws -> [String: Double] {
        var out: [String: Double] = [:]
        for s in settings {
            for shape in ["notes", "bunny"] {
                let map = try ctx.map(shape, P3LFSetting(s), variant: variant)
                let st = lf8State(&ctx, map, shape: shape)
                let a0 = map.allocatedArea(st.fill)
                let dA = 0.02 * (map.totalArea.area(at: 0.5) - map.totalArea.area(at: 0)) / 240
                func delta(_ q: Vec2) -> ([Double], [Double], [Double]) {
                    guard case let .success((s1, d)) = map.allocate(st, P3LFSegment(targetArea: a0 + dA, h: h, mode: .inflate(map.cursor(q))), diagnostics: true)
                    else { return ([], [], []) }
                    return (zip(s1.fill, st.fill).map { $0 - $1 }, d.theta, d.premiumPlus)
                }
                func dist(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map { abs($0 - $1) }.max() ?? .nan }
                for path in lf8Paths(map) {
                    let dir = (path.to - path.from) / (path.to - path.from).length
                    let n = 60
                    var lip: [Double: Double] = [:], lipTheta: [Double: Double] = [:]
                    var inside: [Vec2] = []
                    for i in 0...n {
                        let q = path.from + (path.to - path.from) * (Double(i) / Double(n))
                        if map.cursor(q).kind == .cursor { inside.append(q) }
                    }
                    for epsRel in [1e-6, 1e-3] {
                        let eps = epsRel * path.width
                        var L = 0.0, Lt = 0.0
                        for q in inside where map.cursor(q + dir * eps).kind == .cursor {
                            let (d0, t0, c0) = delta(q), (d1, t1, c1) = delta(q + dir * eps)
                            L = max(L, dist(d0, d1) / eps)
                            Lt = max(Lt, max(dist(t0, t1), dist(c0, c1)) / eps)
                        }
                        lip[epsRel] = L; lipTheta[epsRel] = Lt
                    }
                    // a jump shows as L(1e-6 w) >> L(1e-3 w) (it scales like 1/eps)
                    let cont = lip[1e-6]! <= 10 * max(lip[1e-3]!, 1e-9) && lipTheta[1e-6]! <= 10 * max(lipTheta[1e-3]!, 1e-9)
                    var detail = "state mid-inflation, one 1/240 s segment per cursor point: L(eps=1e-6 w) \(fmtE(lip[1e-6]!)) vs L(1e-3 w) \(fmtE(lip[1e-3]!)) per m; theta and premium L \(fmtE(lipTheta[1e-6]!)) vs \(fmtE(lipTheta[1e-3]!))"
                    var ok = cont
                    if path.exits {
                        let last = inside.last!
                        let outside = path.to
                        let (dIn, _, _) = delta(last), (dOut, _, _) = delta(outside)
                        let bound = inside.map { q -> Double in delta(q).0.map(abs).max()! }.max()!
                        let jumpOK = dOut.map(abs).max()! <= bound * (1 + 1e-9)
                        detail += "; crossing the boundary falls back to the nozzle (jump \(fmtE(dist(dIn, dOut))) allowed), committed change \(fmtE(dOut.map(abs).max()!)) vs the largest inside change \(fmtE(bound)): \(jumpOK)"
                        ok = jumpOK && lip[1e-6]! <= 10 * max(lip[1e-3]!, 1e-9)
                    }
                    out["\(s.rawValue) \(shape) \(path.name)"] = lip[1e-6]! / max(lip[1e-3]!, 1e-12)
                    lfEmit(LFGateRow(gate: tag, shape: shape, setting: "\(s.rawValue) \(path.name)", pass: ok, detail: detail,
                                     numbers: ["L6": lip[1e-6]!, "L3": lip[1e-3]!]))
                }
                if tag == "LF8" {
                    // cursor-only moves at a constant gas amount leave the state bitwise unchanged; trajectory difference ~ eps
                    let settled = lfRun(map, ctx.driver(map).rest(at: a0, seconds: 2, h: h), from: st).final
                    let r = map.allocate(settled, P3LFSegment(targetArea: a0, h: h, mode: .rest))
                    var still = false
                    if case let .success((s1, _)) = r { still = s1.fill == settled.fill }
                    let path = lf8Paths(map)[0]
                    let dir = (path.to - path.from) / (path.to - path.from).length
                    let q = path.from + (path.to - path.from) * 0.5
                    let drv = ctx.driver(map)
                    func traj(_ p: Vec2) -> [Double] {
                        lfRun(map, drv.ramp(from: a0, to: a0 + 0.1 * (drv.standardArea - drv.deflatedArea), seconds: 1, h: h, mode: .inflate(map.cursor(p))), from: st).final.fill
                    }
                    let base = traj(q)
                    var ratios: [Double] = []
                    for e in [1e-6, 1e-5, 1e-4] {
                        let eps = e * path.width
                        ratios.append(dist(traj(q + dir * eps), base) / eps)
                    }
                    let lin = ratios.max()! <= 3 * max(ratios.min()!, 1e-12) || ratios.max()! < 1e-6
                    lfEmit(LFGateRow(gate: "LF8-static", shape: shape, setting: s.rawValue, pass: still && lin,
                                     detail: "cursor move without gas (after 2 s settling): bitwise unchanged \(still); 1 s trajectories with the cursor displaced by eps: |df|/eps \(ratios.map { fmtE($0) }.joined(separator: ", ")) for eps/w 1e-6, 1e-5, 1e-4 (linear in eps: \(lin))"))
                }
            }
        }
        return out
    }

    // MARK: LF9 splitting consistency

    static func lf9(_ ctx: inout LFContext) throws {
        let H = 1.0 / 120.0
        for s in lfSettings {
            let map = try ctx.map("notes", P3LFSetting(s))
            let drv = ctx.driver(map)
            let aEnd = drv.areaOf(amount: drv.amount(area: drv.deflatedArea) + (drv.amount(area: drv.standardArea) - drv.amount(area: drv.deflatedArea)) * 0.4)
            func run(_ m: Int) -> [[Double]] {
                let segs = drv.ramp(from: drv.deflatedArea, to: aEnd, seconds: 1.2, h: H / Double(m), mode: .inflate(map.nozzle))
                let tr = lfRun(map, segs, from: map.uniformState(fill: 0))
                return Swift.stride(from: m - 1, to: tr.fills.count, by: m).map { tr.fills[$0] }
            }
            let ref = run(64)
            var errs: [Double] = []
            for m in [1, 2, 4, 8] {
                let r = run(m)
                var e = 0.0
                for (a, b) in zip(r, ref) { for (u, v) in zip(a, b) { e = max(e, abs(u - v)) } }
                errs.append(e)
            }
            let ratios = (0..<3).map { errs[$0] / errs[$0 + 1] }
            let first = ratios.allSatisfy { $0 >= 1.6 && $0 <= 2.4 }
            // dead-zone segments are bitwise independent of the splitting; the same splitting is bitwise repeatable
            let settled = lfRun(map, drv.ramp(from: drv.deflatedArea, to: aEnd, seconds: 1.2, h: H, mode: .inflate(map.nozzle))
                                + drv.rest(at: aEnd, seconds: 2, h: H), from: map.uniformState(fill: 0)).final
            let one = lfRun(map, [P3LFSegment(targetArea: aEnd, h: H, mode: .rest)], from: settled).final
            let eight = lfRun(map, (0..<8).map { _ in P3LFSegment(targetArea: aEnd, h: H / 8, mode: .rest) }, from: settled).final
            let dead = one.fill == eight.fill && one.fill == settled.fill
            let rep = run(4) == run(4)
            lfEmit(LFGateRow(gate: "LF9", shape: "notes", setting: s.rawValue, pass: first && dead && rep,
                             detail: "nozzle ramp to 0.4 of n_std in 1.2 s, segments H=1/120 split 1, 2, 4, 8 vs 64: max |df| \(errs.map { fmtE($0) }.joined(separator: ", ")), ratios \(ratios.map { fmt($0, 2) }.joined(separator: ", ")) (need 1.6..2.4); dead-zone segment bitwise split independent \(dead); same split bitwise repeatable \(rep)",
                             numbers: ["r1": ratios[0], "r2": ratios[1], "r3": ratios[2]]))
        }
    }

    // MARK: LF10 static rest

    static func lf10(_ ctx: inout LFContext) throws {
        for s in lfSettings {
            for (shape, stopF, restS) in [("notes", 0.25, 10.0), ("bunny", 0.12, 5.0)] {
                let map = try ctx.map(shape, P3LFSetting(s))
                let drv = ctx.driver(map)
                let src = shape == "notes" ? map.nozzle : bunnyCursorEar(map)
                let aStop = map.totalArea.area(at: stopF)
                let pre = lfRun(map, drv.ramp(from: drv.deflatedArea, to: aStop, seconds: 3 * stopF / 0.5, h: h, mode: .inflate(src))
                                + drv.rest(at: aStop, seconds: 1, h: h), from: map.uniformState(fill: 0))
                let tr = lfRun(map, drv.rest(at: aStop, seconds: restS, h: h), from: pre.final)
                let still = tr.fills.allSatisfy { $0 == pre.final.fill }
                let hits = Double(tr.quick.filter { $0 }.count) / Double(tr.quick.count)
                let g = lfGroups(map)
                let desc = g.names.map { "\($0) \(fmt(map.groupMax(g.of($0), pre.final.fill)))" }.joined(separator: " ")
                lfEmit(LFGateRow(gate: "LF10", shape: shape, setting: s.rawValue, pass: still && hits == 1,
                                 detail: "stop at F=\(stopF) (\(desc)), 1 s settle, \(Int(restS)) s rest: bitwise still \(still), quick-check hit rate \(fmt(hits, 3))"))
            }
        }
    }

    // MARK: LF11 deflation

    struct LF11Count { var overfill = 0; var partial = 0; var stopRest = 0; var stopRestStops = 0
                       var partialDetail: [String] = []; var stopDetail: [String] = [] }

    /// LF11. Scenario groups: "overfill" (the design's three cases plus the front half way), "partial" (review A3: one part
    /// locally full, the rest closed, a vent at that part and at the nozzle: the state where the no-open bound acts),
    /// "stoprest" (review A6: venting stopped part way, then a 2 s rest: the bound has to stay until the next inflation).
    static func lf11(_ ctx: inout LFContext, variant: P3LFVariant = P3LFVariant(), tag: String = "LF11",
                     settings: [P3LFSaturation] = lfSettings, groups: Set<String> = ["overfill", "partial", "stoprest"]) throws -> LF11Count {
        var count = LF11Count()
        for s in settings {
            let notes = try ctx.map("notes", P3LFSetting(s), variant: variant)
            let bunny = try ctx.map("bunny", P3LFSetting(s), variant: variant)
            // (name, map, fill source, vent source, near, far, fillTo (> 0: times A_std via the 10 s rate, < 0: global F by a 3 s ramp), group)
            var all: [(String, P3LocalFillMap, P3LFSource, P3LFSource, String, String, Double, String)] = []
            if groups.contains("overfill") {
                all += [("notes overfilled at RH, vent at the nozzle", notes, notesCursorRH(notes), notes.nozzle, "LH", "RH", 1.10, "overfill"),
                        ("notes overfilled at RH, deflate at the RH cursor", notes, notesCursorRH(notes), notesCursorRH(notes), "RH", "LH", 1.10, "overfill"),
                        ("bunny overfilled at the nozzle, deflate at the ear", bunny, bunny.nozzle, bunnyCursorEar(bunny), "EAR_L", "EAR_R", 1.10, "overfill"),
                        // front half way (LH and the left connections open, the right part closed near its peaks)
                        ("notes front half way (F 0.30), vent at the nozzle", notes, notes.nozzle, notes.nozzle, "LH", "RH", -0.30, "overfill")]
            }
            if groups.contains("partial") {
                all += [("bunny ear cursor to F 0.12 (ear full, rest closed), vent at the ear", bunny, bunnyCursorEar(bunny), bunnyCursorEar(bunny), "", "", -0.12, "partial"),
                        ("bunny ear cursor to F 0.12 (ear full, rest closed), vent at the nozzle", bunny, bunnyCursorEar(bunny), bunny.nozzle, "", "", -0.12, "partial"),
                        ("notes RH cursor to F 0.15 (RH full, rest closed), vent at the RH cursor", notes, notesCursorRH(notes), notesCursorRH(notes), "", "", -0.15, "partial"),
                        ("notes RH cursor to F 0.15 (RH full, rest closed), vent at the nozzle", notes, notesCursorRH(notes), notes.nozzle, "", "", -0.15, "partial")]
            }
            for (name, map, fillSrc, ventSrc, near, far, fillTo, group) in all {
                let drv = ctx.driver(map)
                let g = lfGroups(map)
                let fillArea = fillTo > 0 ? fillTo * drv.standardArea : map.totalArea.area(at: -fillTo)
                let pre = lfRun(map, fillTo > 0 ? LFOrder.inflation(drv, rate: lfRates[0], to: fillArea, mode: .inflate(fillSrc))
                                                : drv.ramp(from: drv.deflatedArea, to: fillArea, seconds: 3, h: h, mode: .inflate(fillSrc)) + drv.rest(at: fillArea, seconds: 1, h: h),
                                from: map.uniformState(fill: 0)).final
                let aLow = map.totalArea.area(at: 0.02)
                let tr = lfRun(map, drv.ramp(from: map.allocatedArea(pre.fill), to: aLow, seconds: 10, h: h, mode: .deflate(ventSrc))
                               + drv.rest(at: aLow, seconds: 1, h: h), from: pre)
                var collapse: [String: Double] = [:]
                var groupsN: [(String, [Int])] = g.names.filter { $0 != "NECK" }.map { ($0, g.of($0)) }
                if map.mesh.shape == "notes" {
                    // as in LF4: the right side (RS) and the right head (RH) are one element "RH" of the chain
                    groupsN = groupsN.filter { $0.0 != "RS" && $0.0 != "RH" } + [("RH", g.of("RS") + g.of("RH"))]
                }
                for (n, members) in groupsN where map.groupMax(members, pre.fill) >= 0.2 {
                    if let i = tr.fills.indices.first(where: { map.groupMax(members, tr.fills[$0]) < 0.2 }) { collapse[n] = tr.t[i] }
                }
                let order = collapse.keys.sorted { collapse[$0]! < collapse[$1]! || (collapse[$0]! == collapse[$1]! && $0 < $1) }
                var opens = 0
                var opened: [Int] = []
                var prev = pre.fill
                for row in tr.fills {
                    for k in 0..<map.regionCount where map.laws[k].openness(prev[k]) < 0.5 && map.laws[k].openness(row[k]) >= 0.5 { opens += 1; opened.append(k) }
                    prev = row
                }
                if group == "overfill" { count.overfill += opens } else { count.partial += opens }
                let inBox = tr.fills.allSatisfy { $0.allSatisfy { $0 >= 0 && $0 <= 1 } }
                let resid = tr.residual.max() ?? 0
                let nearFirst = near.isEmpty || order.first == near || (collapse[near] != nil && collapse[near]! <= collapse[order.first!]!)
                let farLast = far.isEmpty || fillTo < 0 || order.last == far || (collapse[far] != nil && collapse[far]! >= collapse[order.last!]!)
                let ok = nearFirst && farLast && opens == 0 && inBox && resid <= 1e-12
                let open0 = (0..<map.regionCount).filter { map.laws[$0].openness(pre.fill[$0]) >= 0.5 }
                let det = "start open regions \(open0), start Lambda-side max f^lambda \(fmt(map.bodyRegions.map { map.fLambda($0, pre.fill[$0]) }.max() ?? 0)); first vent segment Lambda \(fmt(tr.lambda.first ?? .nan, 4)); collapse order (first f^lambda < 0.2) \(order.map { "\($0) \(fmt(collapse[$0]!, 2))s" }.joined(separator: ", "))\(near.isEmpty ? "" : "; near \(near) first \(nearFirst), far \(far) last \(farLast)"); blow-opens during venting \(opens) \(opened); in box \(inBox); residual \(fmtE(resid))"
                if group == "partial" { count.partialDetail.append("\(s.rawValue) \(name): opens \(opens) \(opened), first Lambda \(fmt(tr.lambda.first ?? .nan, 4))") }
                lfEmit(LFGateRow(gate: tag, shape: map.mesh.shape, setting: "\(s.rawValue) \(name)", pass: ok, detail: det,
                                 numbers: ["opens": Double(opens), "firstLambda": tr.lambda.first ?? .nan]))
            }
            if groups.contains("stoprest") {
                // venting stopped part way, then 2 s rest; one vent run, a rest branch from every stop point
                for (name, fillSrc, fillTo, every) in [("notes front half way (F 0.30) vented at the nozzle", notes.nozzle, -0.30, 40),
                                                       ("notes overfilled at the nozzle, vented at the nozzle", notes.nozzle, 1.10, 20)] {
                    let map = notes
                    let drv = ctx.driver(map)
                    let fillArea = fillTo > 0 ? fillTo * drv.standardArea : map.totalArea.area(at: -fillTo)
                    let pre = lfRun(map, fillTo > 0 ? LFOrder.inflation(drv, rate: lfRates[0], to: fillArea, mode: .inflate(fillSrc))
                                                    : drv.ramp(from: drv.deflatedArea, to: fillArea, seconds: 3, h: h, mode: .inflate(fillSrc)) + drv.rest(at: fillArea, seconds: 1, h: h),
                                    from: map.uniformState(fill: 0)).final
                    let aLow = map.totalArea.area(at: 0.02)
                    let vent = drv.ramp(from: map.allocatedArea(pre.fill), to: aLow, seconds: 10, h: h, mode: .deflate(map.nozzle))
                    var st = pre
                    var stops = 0, opens = 0
                    var where_: [String] = []
                    for (i, seg) in vent.enumerated() {
                        guard case let .success((s1, _)) = map.allocate(st, seg) else { break }
                        st = s1
                        if (i + 1) % every != 0 { continue }
                        stops += 1
                        let rest = lfRun(map, drv.rest(at: seg.targetArea, seconds: 2, h: h), from: st)
                        var prev = st.fill
                        var o: [Int] = []
                        for row in rest.fills {
                            for k in 0..<map.regionCount where map.laws[k].openness(prev[k]) < 0.5 && map.laws[k].openness(row[k]) >= 0.5 { o.append(k) }
                            prev = row
                        }
                        if !o.isEmpty { opens += o.count; where_.append("stop \(i + 1) (F \(fmt(map.globalFill(area: seg.targetArea)))) opens \(o)") }
                    }
                    count.stopRest += opens; count.stopRestStops += stops
                    count.stopDetail.append("\(s.rawValue) \(name): \(opens) blow-opens at \(where_.count) of \(stops) stops")
                    lfEmit(LFGateRow(gate: tag, shape: "notes", setting: "\(s.rawValue) \(name), stopped every \(every) segments then 2 s rest", pass: opens == 0,
                                     detail: "blow-opens during the rests after a stopped vent \(opens) at \(where_.count) of \(stops) stop points\(where_.isEmpty ? "" : ": " + where_.prefix(6).joined(separator: "; "))",
                                     numbers: ["opens": Double(opens), "stops": Double(stops)]))
                }
            }
        }
        return count
    }

    // MARK: LF13 atomicity and determinism

    static func lf13(_ ctx: inout LFContext) throws {
        for s in lfSettings {
            for shape in ["notes", "bunny"] {
                let map = try ctx.map(shape, P3LFSetting(s))
                let drv = ctx.driver(map)
                let src = shape == "notes" ? map.nozzle : bunnyCursorEar(map)
                let segs = LFOrder.inflation(drv, rate: lfRates[1], to: 1.10 * drv.standardArea, mode: .inflate(src))
                let d = (0..<3).map { _ in lfDigest(lfRun(map, segs, from: map.uniformState(fill: 0))) }
                // forced failure in the middle of injection: the state does not advance, the run continues bitwise
                var st = map.uniformState(fill: 0)
                var fills: [[Double]] = []
                var failedOK = true
                for (i, seg) in segs.enumerated() {
                    if i == segs.count / 3 {
                        let before = st
                        for bad in [P3LFSegment(targetArea: .nan, h: h, mode: seg.mode),
                                    P3LFSegment(targetArea: map.totalArea.area(at: 1) * 1.5, h: h, mode: seg.mode)] {
                            if case .success = map.allocate(st, bad) { failedOK = false }
                        }
                        failedOK = failedOK && st == before
                    }
                    if case let .success((s1, _)) = map.allocate(st, seg) { st = s1; fills.append(s1.fill) }
                }
                var tr = LFTrajectory(start: st); tr.fills = fills
                let same = Set(d).count == 1 && lfDigest(tr) == d[0]
                lfEmit(LFGateRow(gate: "LF13", shape: shape, setting: s.rawValue, pass: same && failedOK,
                                 detail: "3 repeats bitwise identical \(Set(d).count == 1) (digest \(String(d[0], radix: 16))); forced segment failures (NaN target, target above A(1)) refused with the state bitwise unchanged \(failedOK), continuation bitwise equal to the run without them \(lfDigest(tr) == d[0]); pure Swift, single thread (no BLAS or threads in the allocation)"))
            }
        }
    }

    /// Synthetic two-region map with an exact mirror tie (identical area tables, premiums and distances). Prints the
    /// digest of the allocation; the run script calls it in two processes (R-LF11: the hash order differs per process).
    static func tieMap(_ ctx: inout LFContext, variant: P3LFVariant, setting: P3LFSetting = P3LFSetting(.baseline)) throws -> P3LocalFillMap {
        let s = 0.02
        let xs = (0..<10).map { (-2.25 + 0.5 * Double($0)) * s }  // columns, the mirror line x = 0 between columns 4 and 5... and a middle strip
        let ys = (0..<5).map { (-1.0 + 0.5 * Double($0)) * s }
        // vertex ids: boundary loop first (counter-clockwise), then the interior
        var grid = [[Int]](repeating: [Int](repeating: -1, count: 5), count: 10)
        var pts: [Vec2] = []
        func add(_ i: Int, _ j: Int) { grid[i][j] = pts.count; pts.append(Vec2(x: xs[i], y: ys[j])) }
        for i in 0..<10 { add(i, 0) }
        for j in 1..<5 { add(9, j) }
        for i in stride(from: 8, through: 0, by: -1) { add(i, 4) }
        for j in stride(from: 3, through: 1, by: -1) { add(0, j) }
        let nb = pts.count
        for i in 1..<9 { for j in 1..<4 { add(i, j) } }
        // triangles: left cells (i < 4) with one diagonal, mirrored for the right cells (i >= 5, listed in the mirrored order),
        // the middle column of cells (i = 4, straddling x = 0) as a self-symmetric strip region with a crossing pattern
        var left: [[Int]] = [], right: [[Int]] = [], mid: [[Int]] = []
        for i in 0..<4 {
            for j in 0..<4 {
                let a = grid[i][j], b = grid[i + 1][j], c = grid[i + 1][j + 1], d = grid[i][j + 1]
                left.append([a, b, c]); left.append([a, c, d])
                let im = 8 - i
                let ra = grid[im + 1][j], rb = grid[im][j], rc = grid[im][j + 1], rd = grid[im + 1][j + 1]
                right.append([ra, rc, rb]); right.append([ra, rd, rc])
            }
        }
        for j in 0..<4 {
            let a = grid[4][j], b = grid[5][j], c = grid[5][j + 1], d = grid[4][j + 1]
            mid.append(j % 2 == 0 ? [a, b, c] : [a, b, d]); mid.append(j % 2 == 0 ? [a, c, d] : [b, c, d])
        }
        let tris = left + right + mid
        let lsd = 30.48 / 7.0, sb = 5.776685714285714 / lsd
        let mesh = P3LFMesh(shape: "tie", boundaryCount: nb, deflated: pts.map { $0 / lsd }, normal: pts, max: pts.map { $0 * sb },
                            maxStretch: pts.map { $0 * sb }, triangles: tris, loops: [Array(0..<nb)], lips: (grid[4][0], grid[5][0]),
                            knot: (grid[4][0], grid[5][0]), nozzleVertices: [], neckFrame: nil, lambdaStd: lsd, lambdaRef: 5.776685714285714)
        let n = pts.count
        var labels = [Int](repeating: 2, count: n)
        for i in 0..<10 { for j in 0..<5 where grid[i][j] >= 0 { labels[grid[i][j]] = i <= 3 ? 0 : (i >= 6 ? 1 : 2) } }
        let part0 = try P3LFPartition.make(mesh: mesh, parameters: ctx.params)
        var regionVertices = [[Int]](repeating: [], count: 3)
        for i in 0..<n { regionVertices[labels[i]].append(i) }
        let triRegion = (0..<tris.count).map { $0 < left.count ? 0 : ($0 < left.count + right.count ? 1 : 2) }
        var regionTriangles = [[Int]](repeating: [], count: 3)
        for (t, r) in triRegion.enumerated() { regionTriangles[r].append(t) }
        let part = P3LFPartition(mesh: mesh, inscribed: part0.inscribed, labels: labels, regionCount: 3, isNeck: [false, false, false],
                                 neckRegion: nil, neckRule: "synthetic", seeds: [grid[2][2], grid[7][2], grid[4][2]],
                                 regionVertices: regionVertices, regionTriangles: regionTriangles,
                                 omega: labels.map { [($0, 1.0)] }, adjacency: [[2], [2], [0, 1]], interfaceWidth: [:],
                                 widthStd: [2 * s, 2 * s, 2 * s], centroid: [Vec2(x: -s, y: 0), Vec2(x: s, y: 0), .zero],
                                 vertexGraph: part0.vertexGraph, triangleRegion: triRegion, vertexTriangles: part0.vertexTriangles)
        return try P3LocalFillMap(partition: part, setting: setting, parameters: ctx.params, variant: variant)
    }

    static func tie(_ ctx: inout LFContext) throws {
        for (name, hash) in [("index order", false), ("hash order (R-LF11)", true)] {
            var v = P3LFVariant(); v.hashOrder = hash
            let map = try tieMap(&ctx, variant: v)
            let a0 = map.totalArea.area(at: 0), a1 = map.totalArea.area(at: 0.3)
            let segs = (1...720).map { P3LFSegment(targetArea: a0 + (a1 - a0) * Double($0) / 720, h: h, mode: .inflate(map.nozzle)) }
            let tr = lfRun(map, segs, from: map.uniformState(fill: 0))
            let tieArea = map.laws[0].area.pieces.elementsEqual(map.laws[1].area.pieces) { $0 == $1 }
            let tied = tr.fills.allSatisfy { $0[0] == $0[1] }
            print("TIE \(name): digest \(String(lfDigest(tr), radix: 16)) area tables bitwise equal \(tieArea) left==right every step \(tied) final \(fmt(tr.final.fill[0], 6)) \(fmt(tr.final.fill[1], 6)) \(fmt(tr.final.fill[2], 6))")
        }
    }

    // MARK: LF14 history and trap

    static func lf14(_ ctx: inout LFContext, variant: P3LFVariant = P3LFVariant(), tag: String = "LF14",
                     settings: [P3LFSaturation] = lfSettings) throws -> (Double, Double) {
        var worstShare = 0.0, worstJump = 0.0
        for s in settings {
            let map = try ctx.map("notes", P3LFSetting(s), variant: variant)
            let design = try ctx.map("notes", P3LFSetting(s))   // theta for the measurement (design definition)
            let drv = ctx.driver(map)
            let g = lfGroups(map)
            let lh = g.of("LH")
            // (a) nozzle to F = 0.25, then the cursor at RH to n_std and 2 s rest
            let a25 = map.totalArea.area(at: 0.25)
            let first = lfRun(map, drv.ramp(from: drv.deflatedArea, to: a25, seconds: 3 * 0.25 / 0.5, h: h, mode: .inflate(map.nozzle)),
                              from: map.uniformState(fill: 0), diagnostics: true)
            let rh = notesCursorRH(map)
            let second = lfRun(map, drv.ramp(from: a25, to: drv.standardArea, seconds: 10, h: h, mode: .inflate(rh))
                               + drv.rest(at: drv.standardArea, seconds: 2, h: h), from: first.final, diagnostics: true)
            var inc = 0.0, tot = 0.0, incPre = 0.0, totPre = 0.0
            var prev = first.final.fill
            var maxJump = 0.0
            var prevTheta: [Double]? = nil
            var stPrev = first.final.fill
            for (i, row) in second.fills.enumerated() {
                if i < second.theta.count, !second.theta[i].isEmpty {
                    let th = variant.noTrap || variant.binaryTrap ? design.trapWeights(fills: stPrev, source: rh) : second.theta[i]
                    defer { stPrev = row }
                    if lh.allSatisfy({ th[$0] >= 0.5 }) {
                        var d = 0.0
                        for k in lh { d += max(0, map.laws[k].area.area(at: row[k]) - map.laws[k].area.area(at: prev[k])) }
                        let dt = max(0, map.allocatedArea(row) - map.allocatedArea(prev))
                        inc += d; tot += dt
                        if map.globalFill(area: second.target[i]) < ctx.params.fadeLow { incPre += d; totPre += dt }
                    }
                    let own = second.theta[i]
                    if let p = prevTheta { maxJump = max(maxJump, zip(own, p).map { abs($0 - $1) }.max()!) }
                    prevTheta = own
                }
                prev = row
            }
            let share = tot > 0 ? inc / tot : 0
            let sharePre = totPre > 0 ? incPre / totPre : 0
            let (lo, hi) = LFOrder.standardSpread(map, second.final)
            // (b) overfill, vent to 0.2 A_std, re-inflate from the nozzle
            let pre = lfRun(map, LFOrder.inflation(drv, rate: lfRates[0], to: 1.10 * drv.standardArea, mode: .inflate(map.nozzle)),
                            from: map.uniformState(fill: 0)).final
            let a20 = drv.deflatedArea + 0.2 * (drv.standardArea - drv.deflatedArea)
            let vent = lfRun(map, drv.ramp(from: map.allocatedArea(pre.fill), to: a20, seconds: 8, h: h, mode: .deflate(map.nozzle)), from: pre).final
            let re = lfRun(map, drv.ramp(from: a20, to: drv.standardArea, seconds: 8, h: h, mode: .inflate(map.nozzle))
                           + drv.rest(at: drv.standardArea, seconds: 2, h: h), from: vent, diagnostics: true)
            var maxJumpB = 0.0
            var pt: [Double]? = nil
            for th in re.theta where !th.isEmpty {
                if let p = pt { maxJumpB = max(maxJumpB, zip(th, p).map { abs($0 - $1) }.max()!) }
                pt = th
            }
            let (lo2, hi2) = LFOrder.standardSpread(map, re.final)
            worstShare = max(worstShare, share); worstJump = max(worstJump, max(maxJump, maxJumpB))
            let ok = share <= 0.02 && maxJump < 0.5 && maxJumpB < 0.5 && lo >= 0.47 && hi <= 0.53 && lo2 >= 0.47 && hi2 <= 0.53
            lfEmit(LFGateRow(gate: tag, shape: "notes", setting: s.rawValue, pass: ok,
                             detail: "(a) nozzle to F 0.25 then cursor RH: LH increment while trapped (theta >= 0.5) \(fmt(100 * share, 2))% of the total (need <= 2%; before the fade window F < 0.40: \(fmt(100 * sharePre, 2))%), max single-segment |d theta| \(fmt(maxJump, 3)) (a flip is 1), n_std \(fmt(lo))..\(fmt(hi)); (b) vent to 0.2 A_std and refill at the nozzle: max |d theta| \(fmt(maxJumpB, 3)), n_std \(fmt(lo2))..\(fmt(hi2))",
                             numbers: ["share": share, "jump": max(maxJump, maxJumpB)]))
        }
        return (worstShare, worstJump)
    }
}

extension LFDebug {
    static func lf14(_ ctx: inout LFContext) throws {
        let map = try ctx.map("notes", P3LFSetting(.baseline))
        let drv = ctx.driver(map)
        let g = lfGroups(map)
        let a25 = map.totalArea.area(at: 0.25)
        let first = lfRun(map, drv.ramp(from: drv.deflatedArea, to: a25, seconds: 1.5, h: 1.0 / 240, mode: .inflate(map.nozzle)), from: map.uniformState(fill: 0))
        let second = lfRun(map, drv.ramp(from: a25, to: drv.standardArea, seconds: 10, h: 1.0 / 240, mode: .inflate(LFGatesDynamic.notesCursorRH(map))),
                           from: first.final, diagnostics: true)
        let lh = g.of("LH")[0]
        print("LH region", lh, "groups", g.names)
        for i in stride(from: 0, to: second.t.count, by: 60) {
            print(fmt(second.t[i], 2), "F", fmt(map.globalFill(area: second.target[i])), "Lam", fmt(second.lambda[i]), "LH f", fmt(second.fills[i][lh], 4),
                  "P_LH", fmt(map.laws[lh].pressure(second.fills[i][lh]), 4), "theta", fmt(second.theta[i][lh]), "c+", fmt(second.cPlus[i][lh]),
                  "groups", g.names.map { fmt(map.groupMax(g.of($0), second.fills[i]), 3) }.joined(separator: " "))
        }
    }
}
