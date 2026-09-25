import Foundation

// P3-D2a dynamic allocation gates (quasi-static allocation sequences, no Kernel): LF4 to LF6b, Q72 neck timing, LF7, LF8,
// LF9, LF9b, LF10, LF11, LF13, LF14.

enum LFGatesDynamic {
    static let h = 1.0 / 240.0

    // MARK: LF4, LF4b, LF5, LF6, LF6b

    static func notesCursorRH(_ map: P3LocalFillMap) -> P3LFSource {
        let g = lfGroups(map)
        let k = g.of("RH").max { map.partition.widthStd[$0] < map.partition.widthStd[$1] }!
        return map.cursor(map.partition.mesh.normal[map.partition.seeds[k]])
    }

    static func bunnyCursorEar(_ map: P3LocalFillMap) -> P3LFSource {
        // the left ear tip region (highest centroid of EAR_L), cursor at its seed (deepest point)
        let g = lfGroups(map)
        let mir = map.mesh.shape.hasSuffix("-mirror")
        let k = g.of("EAR_L").max { map.partition.centroid[$0].y < map.partition.centroid[$1].y }!
        _ = mir
        return map.cursor(map.partition.mesh.normal[map.partition.seeds[k]])
    }

    static func lf4(_ ctx: inout LFContext, setting: P3LFSetting, muScale: Double = 1, rates: [LFRate] = lfRates,
                    tag: String = "LF4", variant: P3LFVariant = P3LFVariant(), emit: Bool = true) throws -> [String: LFOrderReading] {
        var p = ctx.params; p.muScale = muScale
        let map = try ctx.map("notes", setting, variant: variant, params: muScale == 1 ? nil : p)
        let drv = ctx.driver(map)
        let g = lfGroups(map)
        var out: [String: LFOrderReading] = [:]
        let chain = [["LH"], ["LS"], ["BL"], ["BR"], ["RS", "RH"]]
        let expected = chain.map { $0.joined(separator: "+") }
        for rate in rates {
            let tr = lfRun(map, LFOrder.inflation(drv, rate: rate, to: 1.10 * drv.standardArea, mode: .inflate(map.nozzle)),
                           from: map.uniformState(fill: 0))
            var r = LFOrder.analyze(map, g, tr, chain: chain, lead: ["LH"], leadThreshold: 0.45, connections: ["LS", "BL", "BR"],
                                    lastLead: ["RS", "RH"], standardArea: drv.standardArea)
            let (lo, hi, _) = LFOrder.standardRun(map, drv, rate: rate, mode: .inflate(map.nozzle))
            r.standardSpread = (lo, hi)
            out[rate.name] = r
            if emit {
                let orderOK = r.order == expected
                let locOK = r.localityOthers <= 0.08
                let sqOK = r.squeezeDrops.values.allSatisfy { $0 >= 0.05 } && !r.squeezeDrops.isEmpty
                let stdOK = lo >= 0.47 && hi <= 0.53
                let ok = orderOK && locOK && sqOK && stdOK && tr.failure == nil
                lfEmit(LFGateRow(gate: tag, shape: "notes", setting: settingName(setting, muScale) + " " + rate.name, pass: ok,
                                 detail: "order \(r.order.joined(separator: ">")) \(orderOK ? "ok" : "WRONG") (\(r.order.map { "\($0) \(fmt(r.first[$0]!, 2))s" }.joined(separator: ", "))); locality others \(fmt(r.localityOthers)) at LH>=0.45 (\(fmt(r.localityTime, 2)) s); squeeze drops \(r.squeezeDrops.sorted { $0.key < $1.key }.map { "\($0.key) \(fmt($0.value))" }.joined(separator: " ")); n_std after 2 s rest f^lambda \(fmt(lo))..\(fmt(hi))\(tr.failure.map { " FAIL \($0)" } ?? "")",
                                 numbers: ["locality": r.localityOthers, "stdLo": lo, "stdHi": hi]))
                if rate.name == "10s" && muScale == 1 && tag == "LF4" {
                    let ok1 = r.lf4bLeadLambdaAtSecondOpen >= 4.6
                    let ok2 = r.lf4bMargin >= 0.03
                    lfEmit(LFGateRow(gate: "LF4b", shape: "notes", setting: settingName(setting, 1) + " 10s", pass: ok1 && ok2,
                                     detail: "first sentence: LH geometric lambda when the first connection opens \(fmt(r.lf4bLeadLambdaAtSecondOpen)) (need >= 4.6) \(ok1 ? "ok" : "NOT met"); second sentence: min(LH,R)-max(connections) from R open (f^lambda >= 0.45) to the fade start F 0.40, window F \(fmt(r.lf4bWindow.from))..\(fmt(r.lf4bWindow.to)): \(r.lf4bMargin.isNaN ? "empty window (R opens after F 0.40)" : fmt(r.lf4bMargin)) (need >= 0.03) \(ok2 ? "ok" : "NOT met"); from R open to A_std: largest margin \(fmt(r.lf4bMaxToStd)), share of segments with margin >= 0.03 \(fmt(r.lf4bShareToStd)), intervals \(r.lf4bPositive)",
                                     numbers: ["margin": r.lf4bMargin, "lambdaLH": r.lf4bLeadLambdaAtSecondOpen, "share": r.lf4bShareToStd,
                                               "maxMargin": r.lf4bMaxToStd]))
                }
            }
        }
        return out
    }

    static func settingName(_ s: P3LFSetting, _ mu: Double = 1) -> String {
        var n = s.saturation.rawValue
        if s.neckMultiplier != 1 { n += " m=\(fmt(s.neckMultiplier, 3))" }
        if mu != 1 { n += " mu*\(fmt(mu, 2))" }
        return n
    }

    static func lf5(_ ctx: inout LFContext, setting: P3LFSetting) throws {
        let map = try ctx.map("notes", setting)
        let drv = ctx.driver(map)
        let g = lfGroups(map)
        let src = notesCursorRH(map)
        let chain = [["RS", "RH"], ["BR"], ["BL"], ["LS"], ["LH"]]
        let expected = chain.map { $0.joined(separator: "+") }
        for rate in lfRates {
            let tr = lfRun(map, LFOrder.inflation(drv, rate: rate, to: 1.10 * drv.standardArea, mode: .inflate(src)),
                           from: map.uniformState(fill: 0))
            let r = LFOrder.analyze(map, g, tr, chain: chain, lead: ["RH", "RS"], leadThreshold: 0.45, connections: ["BR", "BL", "LS"],
                                    lastLead: ["LH"], standardArea: drv.standardArea)
            let (lo, hi, _) = LFOrder.standardRun(map, drv, rate: rate, mode: .inflate(src))
            let ok = r.order == expected && r.localityOthers <= 0.08 && lo >= 0.47 && hi <= 0.53 && tr.failure == nil
            lfEmit(LFGateRow(gate: "LF5", shape: "notes", setting: settingName(setting) + " " + rate.name, pass: ok,
                             detail: "cursor RH: order \(r.order.joined(separator: ">")) \(r.order == expected ? "ok" : "WRONG"); locality others \(fmt(r.localityOthers)) at RH>=0.45; squeeze \(r.squeezeDrops.sorted { $0.key < $1.key }.map { "\($0.key) \(fmt($0.value))" }.joined(separator: " ")); n_std f^lambda \(fmt(lo))..\(fmt(hi))",
                             numbers: ["locality": r.localityOthers, "stdLo": lo, "stdHi": hi]))
        }
        // mirror equivariance: the mirrored mesh with the mirrored input gives bitwise the same allocation
        let mm = try ctx.map("notes", setting, mirror: true)
        let dm = ctx.driver(mm)
        for (name, s0, s1) in [("nozzle", map.nozzle, mm.nozzle),
                               ("cursor RH", src, mm.cursor(Vec2(x: -src.point.x, y: src.point.y)))] {
            let a = lfRun(map, LFOrder.inflation(drv, rate: lfRates[1], to: 1.10 * drv.standardArea, mode: .inflate(s0)), from: map.uniformState(fill: 0))
            let b = lfRun(mm, LFOrder.inflation(dm, rate: lfRates[1], to: 1.10 * dm.standardArea, mode: .inflate(s1)), from: mm.uniformState(fill: 0))
            let same = a.fills == b.fills
            var dmax = 0.0
            for (x, y) in zip(a.fills, b.fills) { for (u, v) in zip(x, y) { dmax = max(dmax, abs(u - v)) } }
            lfEmit(LFGateRow(gate: "LF5-mirror", shape: "notes", setting: settingName(setting) + " " + name, pass: same,
                             detail: "mirrored mesh and input, 3 s rate: bitwise identical \(same) (max |df| \(fmtE(dmax)), regions \(map.regionCount)/\(mm.regionCount))"))
        }
    }

    static func lf6(_ ctx: inout LFContext, setting: P3LFSetting, muScale: Double = 1, rates: [LFRate] = lfRates,
                    tag: String = "LF6", variant: P3LFVariant = P3LFVariant(), params override: P3LFParameters? = nil,
                    emit: Bool = true) throws -> [String: LFOrderReading] {
        var p = override ?? ctx.params; p.muScale = muScale
        let map = try ctx.map("bunny", setting, variant: variant, params: (muScale == 1 && override == nil) ? nil : p)
        let drv = ctx.driver(map)
        let g = lfGroups(map)
        let src = bunnyCursorEar(map)
        let chain = [["EAR_L"], ["BODY"], ["EAR_R"]]
        let expected = chain.map { $0.joined(separator: "+") }
        var out: [String: LFOrderReading] = [:]
        for rate in rates {
            let segs = LFOrder.inflation(drv, rate: rate, to: 1.10 * drv.standardArea, mode: .inflate(src))
            let tr = lfRun(map, segs, from: map.uniformState(fill: 0))
            var r = LFOrder.analyze(map, g, tr, chain: chain, lead: ["EAR_L"], leadThreshold: 0.35, standardArea: drv.standardArea)
            let (lo, hi, _) = LFOrder.standardRun(map, drv, rate: rate, mode: .inflate(src))
            r.standardSpread = (lo, hi)
            // A_std reached: area at which EAR_R opens (R-LF2 reading)
            if let t = r.first["EAR_R"], let i = tr.t.firstIndex(of: t) { r.squeezeDrops["EAR_R_open_area"] = tr.target[i] / drv.standardArea }
            out[rate.name] = r
            if emit {
                let ok = r.order == expected && r.localityOthers <= 0.10 && r.leadDropAfterNext > 0.0 && lo >= 0.47 && hi <= 0.53 && tr.failure == nil
                lfEmit(LFGateRow(gate: tag, shape: "bunny", setting: settingName(setting, muScale) + " " + rate.name, pass: ok,
                                 detail: "cursor left ear: order \(r.order.joined(separator: ">")) \(r.order == expected ? "ok" : "WRONG"); locality others \(fmt(r.localityOthers)) at EAR_L>=0.35; EAR_L drop after BODY opens \(fmt(r.leadDropAfterNext)); EAR_R opens at A/A_std \(fmt(r.squeezeDrops["EAR_R_open_area"] ?? .nan)); n_std f^lambda \(fmt(lo))..\(fmt(hi))",
                                 numbers: ["locality": r.localityOthers, "stdLo": lo, "stdHi": hi, "earROpen": r.squeezeDrops["EAR_R_open_area"] ?? .nan]))
            }
        }
        return out
    }

    static func order(_ ctx: inout LFContext) throws {
        for s in lfSettings {
            _ = try lf4(&ctx, setting: P3LFSetting(s))
            try lf5(&ctx, setting: P3LFSetting(s))
            _ = try lf6(&ctx, setting: P3LFSetting(s))
            for mu in [0.5, 0.25] {
                _ = try lf4(&ctx, setting: P3LFSetting(s), muScale: mu, rates: [lfRates[0], lfRates[1]], tag: "LF6b-notes")
                _ = try lf6(&ctx, setting: P3LFSetting(s), muScale: mu, rates: [lfRates[0], lfRates[1]], tag: "LF6b-bunny")
            }
            // generic nozzle runs (report only): round and donut order and the n_std spread
            for shape in ["round", "donut"] {
                let map = try ctx.map(shape, P3LFSetting(s))
                let drv = ctx.driver(map)
                let ev = map.eventTable(seconds: 10)
                let (lo, hi, _) = LFOrder.standardRun(map, drv, rate: lfRates[0], mode: .inflate(map.nozzle))
                lfEmit(LFGateRow(gate: "LF4-report", shape: shape, setting: s.rawValue, pass: lo >= 0.47 && hi <= 0.53,
                                 detail: "nozzle blow-open order \(ev.filter { $0.time.isFinite }.map { "\(map.partition.isNeck[$0.region] ? "NECK" : "R\($0.region)")@\(fmt($0.time, 2))" }.joined(separator: " ")); n_std after rest f^lambda \(fmt(lo))..\(fmt(hi))"))
            }
        }
    }

    // MARK: Q72 neck timing (three tiers), allocation-layer quasi-static version

    struct NeckReading {
        var openFill = Double.nan      // global F when the neck passes half way from its peak to its valley
        var openTime = Double.nan
        var neckAtStandard = Double.nan // neck f at the n_std crossing
        var neckPeakFill = Double.nan
        var firstBodyOpenFill = Double.nan
        var mainBodyOpenFill = Double.nan
        var neckLambdaFillAtMainOpen = Double.nan
        var neckLambdaFillAtFirstBodyOpen = Double.nan
        var trajectory: LFTrajectory? = nil
    }

    static let neckTiers: [(String, Double)] = [("default", 1.0), ("low", P3NeckSoftness.timingMultiplier(slider: 40)),
                                                ("very-low", P3NeckSoftness.timingMultiplier(slider: 5))]
    /// Review A2: the slider above its default (stiffer neck, later opening) must keep the standard shape as well.
    static let neckTiersHigh: [(String, Double)] = [("high", P3NeckSoftness.timingMultiplier(slider: 60)),
                                                    ("very-high", P3NeckSoftness.timingMultiplier(slider: 75))]

    static func neckRun(_ ctx: inout LFContext, shape: String, setting: P3LFSetting, seconds: Double = 15,
                        variant: P3LFVariant = P3LFVariant()) throws -> NeckReading {
        let map = try ctx.map(shape, setting, variant: variant)
        let drv = ctx.driver(map)
        guard let nk = map.partition.neckRegion else { return NeckReading() }
        let aEnd = drv.areaOf(amount: drv.amount(area: drv.maxArea) * (1 - 1e-9))
        let segs = drv.ramp(from: drv.deflatedArea, to: aEnd, seconds: seconds, h: h, mode: .inflate(map.nozzle))
        let tr = lfRun(map, segs, from: map.uniformState(fill: 0))
        var r = NeckReading()
        r.neckPeakFill = map.laws[nk].fPeak
        let main = map.bodyRegions.max { map.laws[$0].area.area(at: 0.5) < map.laws[$1].area.area(at: 0.5) }!
        for (i, f) in tr.fills.enumerated() {
            let F = map.globalFill(area: tr.target[i])
            if r.openFill.isNaN && map.laws[nk].openness(f[nk]) >= 0.5 { r.openFill = F; r.openTime = tr.t[i] }
            if r.neckAtStandard.isNaN && tr.target[i] >= drv.standardArea { r.neckAtStandard = f[nk] }
            if r.firstBodyOpenFill.isNaN && map.bodyRegions.contains(where: { map.laws[$0].openness(f[$0]) >= 0.5 }) {
                r.firstBodyOpenFill = F
                r.neckLambdaFillAtFirstBodyOpen = map.fLambda(nk, f[nk])
            }
            if r.mainBodyOpenFill.isNaN && map.laws[main].openness(f[main]) >= 0.5 {
                r.mainBodyOpenFill = F
                r.neckLambdaFillAtMainOpen = map.fLambda(nk, f[nk])
            }
        }
        r.trajectory = tr
        return r
    }

    static func neckTier(_ tier: String, _ r: NeckReading, defaultOpen: Double) -> (Bool, String) {
        // a neck that never passes half way to its valley before n_max counts as opening at F = 1 (later than any tier)
        let open = r.openFill.isNaN ? 1.0 : r.openFill
        let std = abs(r.neckAtStandard - 0.5) <= 0.03
        switch tier {
        case "default":
            return (open >= 0.70 && open <= 0.97 && r.neckAtStandard < r.neckPeakFill && std,
                    "opens at F in [0.70, 0.97], at n_std on its low branch with f 0.50 +- 0.03")
        case "low":
            return (open > 0.5 && open <= 0.70 && std, "opens at F in (0.50, 0.70], n_std neck f 0.50 +- 0.03")
        case "high", "very-high":
            return (open > defaultOpen && std, "opens later than the default tier (F > \(fmt(defaultOpen))), n_std neck f 0.50 +- 0.03")
        default:
            return (open < r.firstBodyOpenFill && r.neckLambdaFillAtFirstBodyOpen >= 0.98,
                    "opens before every body region and is at f^lambda >= 0.98 when the first body region opens (Q72: the neck to max before gas enters the ball)")
        }
    }

    static func neckRow(_ gate: String, _ shape: String, _ label: String, _ tier: String, _ m: Double, _ r: NeckReading,
                        defaultOpen: Double) {
        let (ok, rule) = neckTier(tier, r, defaultOpen: defaultOpen)
        lfEmit(LFGateRow(gate: gate, shape: shape, setting: "\(label) \(tier) m=\(fmt(m, 3))", pass: ok,
                         detail: "\(rule): neck opens at F \(r.openFill.isNaN ? "never before n_max" : fmt(r.openFill)) (t \(fmt(r.openTime, 2)) s of a 15 s nozzle ramp to n_max); neck f at n_std \(fmt(r.neckAtStandard)) (own peak f \(fmt(r.neckPeakFill))); first body open F \(fmt(r.firstBodyOpenFill)) (neck f^lambda then \(fmt(r.neckLambdaFillAtFirstBodyOpen))), main body open F \(fmt(r.mainBodyOpenFill)) (neck f^lambda then \(fmt(r.neckLambdaFillAtMainOpen)))",
                         numbers: ["openF": r.openFill, "neckStd": r.neckAtStandard, "firstBody": r.firstBodyOpenFill,
                                   "mainBody": r.mainBodyOpenFill, "neckAtMain": r.neckLambdaFillAtMainOpen,
                                   "neckAtFirst": r.neckLambdaFillAtFirstBodyOpen]))
    }

    static func neck(_ ctx: inout LFContext) throws {
        let tiers = [neckTiers[2], neckTiers[1], neckTiers[0], neckTiersHigh[0], neckTiersHigh[1]]
        for shape in ["round", "notes", "bunny"] {
            for s in lfSettings {
                var opens: [Double] = []
                var defaultOpen = Double.nan
                for (tier, m) in [neckTiers[0]] + tiers.filter({ $0.0 != "default" }) {
                    let r = try neckRun(&ctx, shape: shape, setting: P3LFSetting(s, neckMultiplier: m))
                    if tier == "default" { defaultOpen = r.openFill.isNaN ? 1.0 : r.openFill }
                    opens.append(r.openFill.isNaN ? 1.0 : r.openFill)
                    neckRow("Q72-neck", shape, s.rawValue, tier, m, r, defaultOpen: defaultOpen)
                }
                // opens: default, very-low, low, high, very-high
                let mono = opens[1] < opens[2] && opens[2] < opens[0] && opens[0] < opens[3] && opens[3] <= opens[4]
                lfEmit(LFGateRow(gate: "Q72-neck-monotone", shape: shape, setting: s.rawValue, pass: mono,
                                 detail: "neck opening F very low \(fmt(opens[1])) < low \(fmt(opens[2])) < default \(fmt(opens[0])) < high \(fmt(opens[3])) <= very high \(fmt(opens[4])) (1.000: never before n_max)"))
            }
        }
        // review A2 and A4 diagnostics (not gates of the design): the first-version hooks
        //  - kappa with the neck alignment and m on the low branch (common C branch): what the kappa route lost by its hook
        //  - baseline and beta with m on the whole curve without re-anchoring: the standard shape moves with the slider
        for shape in ["round", "notes", "bunny"] {
            var vk = P3LFVariant(); vk.kappaNeckLowBranch = true
            var dO = Double.nan
            for (tier, m) in [neckTiers[0]] + tiers.filter({ $0.0 != "default" }) {
                let r = try neckRun(&ctx, shape: shape, setting: P3LFSetting(.kappa, neckMultiplier: m), variant: vk)
                if tier == "default" { dO = r.openFill.isNaN ? 1.0 : r.openFill }
                neckRow("diag-Q72-neck-first-hook", shape, "kappa (neck factor on the low branch)", tier, m, r, defaultOpen: dO)
            }
            for s in [P3LFSaturation.baseline, .beta] {
                var vn = P3LFVariant(); vn.neckNoReanchor = true
                let d = try neckRun(&ctx, shape: shape, setting: P3LFSetting(s), variant: vn)
                let dOpen = d.openFill.isNaN ? 1.0 : d.openFill
                for (tier, m) in [neckTiers[1]] + neckTiersHigh {
                    let r = try neckRun(&ctx, shape: shape, setting: P3LFSetting(s, neckMultiplier: m), variant: vn)
                    neckRow("diag-Q72-neck-first-hook", shape, "\(s.rawValue) (m on the whole curve, no re-anchoring)", tier, m, r, defaultOpen: dOpen)
                }
            }
        }
    }

}

enum LFDebug {
    /// Prints a notes nozzle trajectory (10 s rate) per group for one setting (LF_DEBUG=kappa|beta|baseline).
    static func notes(_ ctx: inout LFContext, _ s: P3LFSaturation) throws {
        let map = try ctx.map("notes", P3LFSetting(s))
        let drv = ctx.driver(map)
        let g = lfGroups(map)
        let tr = lfRun(map, LFOrder.inflation(drv, rate: lfRates[0], to: 1.10 * drv.standardArea, mode: .inflate(map.nozzle)),
                       from: map.uniformState(fill: 0), diagnostics: true)
        for k in 0..<map.regionCount {
            let l = map.laws[k]
            print("region", k, "w", fmt(map.partition.widthStd[k], 4), "nu", fmt(map.narrowness[k]), "gain", fmt(l.lowGain), "fades", l.gainFades,
                  "fPeak", fmt(l.fPeak, 4), "peakP", fmt(l.peakPressure, 4), "fValley", fmt(l.fValley, 4), "mu", fmt(map.mu[k], 3))
        }
        print("t F Lambda | " + g.names.joined(separator: " ") + " | gate/cplus per region")
        for i in stride(from: 0, to: tr.t.count, by: 48) {
            let F = map.globalFill(area: tr.target[i])
            let vals = g.names.map { fmt(map.groupMax(g.of($0), tr.fills[i]), 3) }
            print(fmt(tr.t[i], 2), fmt(F, 3), fmt(tr.lambda[i], 3), "|", vals.joined(separator: " "), "|", tr.cPlus[i].map { fmt($0, 3) }.joined(separator: " "))
        }
    }
}
