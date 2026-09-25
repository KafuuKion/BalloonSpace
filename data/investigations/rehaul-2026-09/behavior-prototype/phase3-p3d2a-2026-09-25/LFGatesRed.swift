import Foundation

// P3-D2a red controls (design section 8): each switch must turn its gate red. Rows are emitted with pass = "the gate
// turned red" (the red control works). Also the literal 2.14 candidates without the P3-D2a additions (diagnostic).

enum LFGatesRed {
    static func red(_ id: String, _ red: Bool, _ detail: String) {
        lfEmit(LFGateRow(gate: id, shape: "-", setting: "baseline", pass: red, detail: (red ? "RED as required: " : "NOT red: ") + detail))
    }

    static func orderOK(_ r: LFOrderReading, expected: [String], locality: Double) -> Bool {
        r.order == expected && r.localityOthers <= locality && r.standardSpread.lo >= 0.47 && r.standardSpread.hi <= 0.53
    }

    static func all(_ ctx: inout LFContext) throws {
        let base = P3LFSetting(.baseline)
        let notesChain = ["LH", "LS", "BL", "BR", "RS+RH"], bunnyChain = ["EAR_L", "BODY", "EAR_R"]
        // R-LF1: no premium fade (and, since the P3-D2a standard-return offset also brings stuck regions back, both off)
        for (name, noRet) in [("R-LF1", false), ("R-LF1 (+ no standard-return offset)", true)] {
            var v = P3LFVariant(); v.noFade = true; v.noReturn = noRet
            let r7 = try LFGatesDynamic.lf7(&ctx, setting: base, variant: v, tag: "R-LF1/LF7")
            let r6 = try LFGatesDynamic.lf6(&ctx, setting: base, rates: [lfRates[0]], tag: "R-LF1/LF6", variant: v, emit: false)
            let bad7 = r7.values.contains { $0.lo < 0.497 || $0.hi > 0.503 }
            let s6 = r6["10s"]!.standardSpread
            let sym = try LFGatesDynamic.lf7Sym(&ctx, setting: base, variant: v, tag: "R-LF1/LF7-sym", emit: false)
            let badSym = sym.values.contains { $0.lo < 0.497 || $0.hi > 0.503 }
            let far = sym[0.1]!.farAtStd
            red(name, bad7 || badSym || s6.lo < 0.47 || s6.hi > 0.53,
                "synthetic mirror LF7 n_std spreads \(sym.keys.sorted().map { "x=\($0): \(fmt(sym[$0]!.lo, 3))..\(fmt(sym[$0]!.hi, 3))" }.joined(separator: ", ")) (far side at x = 0.1: f^lambda \(fmt(far, 3)), design red: below 0.1); bunny LF7 n_std spreads \(r7.keys.sorted().map { "x=\($0): \(fmt(r7[$0]!.lo, 3))..\(fmt(r7[$0]!.hi, 3))" }.joined(separator: ", ")); LF6 10 s n_std \(fmt(s6.lo))..\(fmt(s6.hi))")
        }
        // R-LF2: unsaturated premium kappa D (kappa D_max = 0.5 P_std)
        do {
            var v = P3LFVariant(); v.unsaturatedPremium = true
            let r = try LFGatesDynamic.lf6(&ctx, setting: base, rates: [lfRates[0]], tag: "R-LF2/LF6", variant: v, emit: false)["10s"]!
            let a = r.squeezeDrops["EAR_R_open_area"] ?? .infinity
            red("R-LF2", a > 1.05 || !orderOK(r, expected: bunnyChain, locality: 0.10),
                "bunny left-ear cursor 10 s: EAR_R opens at A/A_std \(fmt(a)) (design red: above 1.05), order \(r.order.joined(separator: ">")), n_std \(fmt(r.standardSpread.lo))..\(fmt(r.standardSpread.hi))")
            var w = v; w.noFade = true; w.noReturn = true
            let r2 = try LFGatesDynamic.lf6(&ctx, setting: base, rates: [lfRates[0]], tag: "x", variant: w, emit: false)["10s"]!
            let a2 = r2.squeezeDrops["EAR_R_open_area"] ?? .infinity
            red("R-LF2 (+ no fade, no return offset)", a2 > 1.05 || !orderOK(r2, expected: bunnyChain, locality: 0.10),
                "EAR_R opens at A/A_std \(fmt(a2)), order \(r2.order.joined(separator: ">")), n_std \(fmt(r2.standardSpread.lo))..\(fmt(r2.standardSpread.hi)) (the premium fade, not the saturation, keeps the far ear from being held past A_std)")
        }
        // R-LF3: narrow-part resistance in the region law (eta = 0.3)
        do {
            var v = P3LFVariant(); v.narrowResistanceInLaw = true
            let r = try LFGatesDynamic.lf4(&ctx, setting: base, rates: [lfRates[0]], variant: v, emit: false)["10s"]!
            red("R-LF3", !orderOK(r, expected: notesChain, locality: 0.08), "notes nozzle 10 s order \(r.order.joined(separator: ">")), locality \(fmt(r.localityOthers))")
        }
        // R-LF4: mu above the convex bound
        do {
            var v = P3LFVariant(); v.muOverBound = 1.5
            let map = try ctx.map("notes", base, variant: v)
            let margin = map.convexityMargins(h: ctx.params.hRef).min()!
            var refused = false
            if case .failure = map.allocate(map.uniformState(fill: 0.02), P3LFSegment(targetArea: map.totalArea.area(at: 0.03), h: ctx.params.hRef, mode: .inflate(map.nozzle))) { refused = true }
            red("R-LF4", margin <= 0 && refused, "mu x1.5 over the bound: self-check margin \(fmt(margin, 3)) at h_ref, a segment of length h_ref refused \(refused) (at h = 1/240 the bound holds again, since it scales with 1/h)")
        }
        // R-LF4b: scalar mu (convex bound of the most restrictive region)
        do {
            var v = P3LFVariant(); v.scalarMu = true
            let r4 = try LFGatesDynamic.lf4(&ctx, setting: base, rates: [lfRates[1], lfRates[2]], variant: v, emit: false)
            let r6 = try LFGatesDynamic.lf6(&ctx, setting: base, rates: [lfRates[0], lfRates[1]], tag: "x", variant: v, emit: false)
            let bad4 = r4.values.contains { !orderOK($0, expected: notesChain, locality: 0.08) }
            let bad6 = r6.values.contains { !orderOK($0, expected: bunnyChain, locality: 0.10) }
            red("R-LF4b", bad4 || bad6,
                "notes 3 s: \(r4["3s"]!.order.joined(separator: ">")) loc \(fmt(r4["3s"]!.localityOthers)); 0.5 s: \(r4["0.5s"]!.order.joined(separator: ">")) loc \(fmt(r4["0.5s"]!.localityOthers)); bunny 10 s: \(r6["10s"]!.order.joined(separator: ">")) loc \(fmt(r6["10s"]!.localityOthers)), 3 s loc \(fmt(r6["3s"]!.localityOthers))")
        }
        // R-LF4c: no internal sub-steps for h > h_ref
        do {
            var v = P3LFVariant(); v.noSubsteps = true
            let map = try ctx.map("notes", base, variant: v)
            var refused = false
            if case .failure = map.allocate(map.uniformState(fill: 0.02), P3LFSegment(targetArea: map.totalArea.area(at: 0.03), h: 1.0 / 60, mode: .inflate(map.nozzle))) { refused = true }
            red("R-LF4c", refused, "h = 1/60 without sub-steps: self-check refuses the segment \(refused) (LF9b red)")
        }
        // R-LF5: no uniform shift delta
        do {
            var v = P3LFVariant(); v.noDelta = true
            let map = try ctx.map("notes", base, variant: v)
            let drv = ctx.driver(map)
            let tr = lfRun(map, LFOrder.inflation(drv, rate: lfRates[1], to: 1.10 * drv.standardArea, mode: .inflate(map.nozzle)), from: map.uniformState(fill: 0))
            var worst = 0.0
            for i in stride(from: 0, to: tr.fills.count, by: 24) { worst = max(worst, map.vertexFill(tr.fills[i], target: tr.target[i]).residualRelative) }
            red("R-LF5", worst > 1e-12, "without delta: max |sum_t A_t(X_raw(f)) - A_row|/A_row \(fmtE(worst)) (LF3 needs 1e-12)")
        }
        // R-LF6: blow-open allowed while venting, on the LF11 scenarios where one part is locally full and the rest closed
        // (review A3: the overfilled scenarios never put Lambda above a closed region's peak)
        do {
            var v = P3LFVariant(); v.allowOpenOnDeflate = true
            let c = try LFGatesDynamic.lf11(&ctx, variant: v, tag: "R-LF6/LF11", settings: lfSettings, groups: ["overfill", "partial"])
            red("R-LF6", c.partial + c.overfill > 0, "blow-opens during venting: overfilled scenarios \(c.overfill), partial scenarios \(c.partial) (\(c.partialDetail.joined(separator: "; ")))")
            // R-LF6b: the bound dropped in the rests after a stopped vent (review A6)
            var w = P3LFVariant(); w.noVentHold = true
            let c2 = try LFGatesDynamic.lf11(&ctx, variant: w, tag: "R-LF6b/LF11", settings: lfSettings, groups: ["stoprest"])
            red("R-LF6b", c2.stopRest > 0, "rest after a stopped vent without the bound: \(c2.stopRest) blow-opens over \(c2.stopRestStops) stops (\(c2.stopDetail.joined(separator: "; ")))")
        }
        // R-LF7: centre distance
        do {
            var v = P3LFVariant(); v.centerDistance = true
            let r = try LFGatesDynamic.lf8(&ctx, variant: v, tag: "R-LF7/LF8", settings: [.baseline])
            let worst = r.filter { $0.key.contains("across") }.values.max() ?? 0
            red("R-LF7", worst > 10, "largest L(1e-6 w)/L(1e-3 w) on the boundary-crossing paths \(fmtE(worst)) (a jump scales like 1/eps)")
        }
        // R-LF8: no trap premium; R-LF8b: binary trap
        do {
            var v = P3LFVariant(); v.noTrap = true
            let (share, _) = try LFGatesDynamic.lf14(&ctx, variant: v, tag: "R-LF8/LF14", settings: [.baseline])
            red("R-LF8", share > 0.02, "LH increment while trapped \(fmt(100 * share, 2))% (LF14 needs <= 2%)")
            var b = P3LFVariant(); b.binaryTrap = true
            let (_, jump) = try LFGatesDynamic.lf14(&ctx, variant: b, tag: "R-LF8b/LF14", settings: [.baseline])
            let r8 = try LFGatesDynamic.lf8(&ctx, variant: b, tag: "R-LF8b/LF8", settings: [.baseline])
            let worst = r8.values.max() ?? 0
            red("R-LF8b", jump >= 0.5 || worst > 10, "binary trap: largest single-segment theta change \(fmt(jump, 3)); LF8 largest L ratio \(fmtE(worst))")
        }
        // R-LF12: uniform through the 2.6 solve with zero premium
        do {
            var v = P3LFVariant(); v.uniformViaSolve = true
            var bad = false
            var worst = 0.0
            for shape in ["notes", "bunny"] {
                let map = try ctx.map(shape, base, variant: v)
                let drv = ctx.driver(map)
                let tr = lfRun(map, drv.ramp(from: drv.deflatedArea, to: drv.standardArea, seconds: 10, h: 1.0 / 240, mode: .uniform), from: map.uniformState(fill: 0))
                for row in tr.fills { let d = row.max()! - row.min()!; worst = max(worst, d); if d != 0 { bad = true } }
            }
            red("R-LF12", bad, "uniform placement through the 2.6 solve: largest spread of the region fills \(fmt(worst, 3)) (LF2 and LF2b need bitwise equal)")
        }
        // LF14 sensitivity to Pi_trap (diagnostic): the squeezed trapped head sits near its valley, so the soft trap needs a
        // larger margin than the design's 0.10
        for pt in [0.15, 0.20, 0.30] {
            var p = ctx.params; p.trapPremium = pt
            let map = try ctx.map("notes", base, params: p)
            _ = map
            var c2 = ctx; c2.params = p; c2.partitions = [:]
            let (share, jump) = try LFGatesDynamic.lf14(&c2, tag: "diag-LF14 Pi_trap=\(pt)", settings: lfSettings)
            lfNote("diag-LF14 Pi_trap \(pt): worst trapped share \(fmt(100 * share, 2))%, worst theta jump \(fmt(jump, 3))")
        }
        // literal 2.14 candidates without the P3-D2a additions (diagnostic, not a red control)
        for (name, s, v) in [("kappa as written (no gating, no kappa fade)", P3LFSaturation.kappa, { () -> P3LFVariant in var x = P3LFVariant(); x.noGate = true; x.kappaNoFade = true; return x }()),
                             ("beta as written (no gating)", P3LFSaturation.beta, { () -> P3LFVariant in var x = P3LFVariant(); x.noGate = true; return x }()),
                             ("baseline without the standard-return offset", P3LFSaturation.baseline, { () -> P3LFVariant in var x = P3LFVariant(); x.noReturn = true; return x }())] {
            let r4 = try LFGatesDynamic.lf4(&ctx, setting: P3LFSetting(s), rates: [lfRates[0]], variant: v, emit: false)["10s"]!
            let r6 = try LFGatesDynamic.lf6(&ctx, setting: P3LFSetting(s), rates: [lfRates[0]], tag: "x", variant: v, emit: false)["10s"]!
            let rd = try ctx.map("round", P3LFSetting(s), variant: v)
            let (lo, hi, _) = LFOrder.standardRun(rd, ctx.driver(rd), rate: lfRates[0], mode: .inflate(rd.nozzle))
            lfEmit(LFGateRow(gate: "diag-literal", shape: "-", setting: name, pass: orderOK(r4, expected: notesChain, locality: 0.08) && orderOK(r6, expected: bunnyChain, locality: 0.10) && lo >= 0.47,
                             detail: "notes nozzle 10 s order \(r4.order.joined(separator: ">")), n_std \(fmt(r4.standardSpread.lo))..\(fmt(r4.standardSpread.hi)); bunny ear 10 s order \(r6.order.joined(separator: ">")), n_std \(fmt(r6.standardSpread.lo))..\(fmt(r6.standardSpread.hi)); round nozzle n_std \(fmt(lo))..\(fmt(hi))"))
        }
    }
}
