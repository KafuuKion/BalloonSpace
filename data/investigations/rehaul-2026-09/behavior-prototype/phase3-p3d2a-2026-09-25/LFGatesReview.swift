import Foundation

// P3-D2a review checks (independent review A1, A2, A9): targeted readings after the fixes, group "review".
//  - A1: the front gating must not act on the baseline body regions (equal peaks): gate on vs off on all seven shapes,
//        nozzle 10 s area ramp to A_std and 2 s rest; the first version (raw source weights) for comparison.
//  - A1/A9: gate and trap vectors at t = 0.5 s of that run, with the source weights and strengths.
//  - A2: neck f at n_std (10 s nozzle ramp, 2 s rest) over the Q71 slider, three settings, round and notes.

enum LFGatesReview {
    static let h = 1.0 / 240.0

    static func nozzleRun(_ map: P3LocalFillMap, seconds: Double = 10) -> LFTrajectory {
        let a0 = map.totalArea.area(at: 0), aS = map.totalArea.area(at: 0.5)
        let n = Int((seconds / h).rounded())
        let segs = (1...n).map { P3LFSegment(targetArea: a0 + (aS - a0) * Double($0) / Double(n), h: h, mode: .inflate(map.nozzle)) }
            + (0..<Int(2 / h)).map { _ in P3LFSegment(targetArea: aS, h: h, mode: .rest) }
        return lfRun(map, segs, from: map.uniformState(fill: 0), diagnostics: true)
    }

    static func events(_ map: P3LocalFillMap, _ tr: LFTrajectory) -> String {
        var first = [Double?](repeating: nil, count: map.regionCount)
        for (i, f) in tr.fills.enumerated() {
            for k in 0..<map.regionCount where first[k] == nil && map.laws[k].openness(f[k]) >= 0.5 { first[k] = tr.t[i] }
        }
        let order = (0..<map.regionCount).filter { first[$0] != nil }.sorted { first[$0]! < first[$1]! || (first[$0]! == first[$1]! && $0 < $1) }
        return order.map { "\(map.partition.isNeck[$0] ? "NECK" : "R\($0)")@\(fmt(first[$0]!, 2))" }.joined(separator: " ")
    }

    static func all(_ ctx: inout LFContext) throws {
        for shape in LFAssets.shapes {
            let on = try ctx.map(shape, P3LFSetting(.baseline))
            var vOff = P3LFVariant(); vOff.noGate = true
            let off = try ctx.map(shape, P3LFSetting(.baseline), variant: vOff)
            var vRaw = P3LFVariant(); vRaw.rawSourceWeights = true
            let raw = try ctx.map(shape, P3LFSetting(.baseline), variant: vRaw)
            let tOn = nozzleRun(on), tOff = nozzleRun(off), tRaw = nozzleRun(raw)
            func dmax(_ a: LFTrajectory, _ b: LFTrajectory) -> Double {
                var d = 0.0
                for (x, y) in zip(a.fills, b.fills) { for (u, v) in zip(x, y) { d = max(d, abs(u - v)) } }
                return d
            }
            let w = on.sourceWeights(on.nozzle), sw = on.sourceStrength(on.nozzle)
            let i05 = Int((0.5 / h).rounded()) - 1
            func gate(_ m: P3LocalFillMap, _ tr: LFTrajectory) -> [Double] {
                let f = tr.fills[i05 - 1], F = m.globalFill(area: tr.target[i05])
                let phi = m.premiumShape(m.distances(fills: f, source: m.nozzle))
                let base = phi.map { m.parameters.premiumMax * m.fade(F) * $0 + m.parameters.staticFriction }
                return m.gatePremiums(fills: f, source: m.nozzle, laws: m.laws(atGlobalFill: F), premiums: base)
            }
            let gOn = gate(on, tOn), gRaw = gate(raw, tRaw)
            let same = tOn.fills == tOff.fills
            let dOnOff = dmax(tOn, tOff), dRawOff = dmax(tRaw, tOff)
            lfEmit(LFGateRow(gate: "review-A1-baseline-gate", shape: shape, setting: "baseline nozzle 10 s + 2 s rest", pass: dOnOff <= 1e-12,
                             detail: "gating on vs off: bitwise equal \(same), max |df| \(fmtE(dOnOff)) (first version with raw source weights vs off: \(fmtE(dRawOff))); order on \(events(on, tOn)) | off \(events(off, tOff)) | first version \(events(raw, tRaw))",
                             numbers: ["dOnOff": dOnOff, "dRawOff": dRawOff]))
            let thOn = tOn.theta[i05], thRaw = tRaw.theta[i05]
            let nz = w.enumerated().filter { $0.element > 0 }.map { "\(on.partition.isNeck[$0.offset] ? "NECK" : "R\($0.offset)") w \(fmt($0.element, 3)) s \(fmt(sw[$0.offset], 3))" }
            lfEmit(LFGateRow(gate: "review-A1-A9-vectors", shape: shape, setting: "baseline t = 0.5 s", pass: (gOn.max() ?? 0) <= 1e-12 && (thOn.max() ?? 0) <= 1e-12,
                             detail: "nozzle source weights \(nz.joined(separator: ", ")); gate now max \(fmtE(gOn.max() ?? 0)), first version [\(gRaw.map { fmt($0, 4) }.joined(separator: " "))]; theta now max \(fmtE(thOn.max() ?? 0)), first version [\(thRaw.map { fmt($0, 4) }.joined(separator: " "))]",
                             numbers: ["gate": gOn.max() ?? 0, "theta": thOn.max() ?? 0]))
        }
        // A2: neck f at n_std over the slider
        for shape in ["round", "notes"] {
            for s in lfSettings {
                var parts: [String] = []
                var worst = 0.0
                for slider in [40.0, 50.0, 57.5, 60.0, 75.0, 100.0] {
                    let m = P3NeckSoftness.timingMultiplier(slider: slider)
                    let map = try ctx.map(shape, P3LFSetting(s, neckMultiplier: m))
                    guard let nk = map.partition.neckRegion else { continue }
                    let tr = nozzleRun(map)
                    let f = tr.final.fill[nk]
                    worst = max(worst, abs(f - 0.5))
                    parts.append("slider \(fmt(slider, 1)) (m \(fmt(m, 3)), lambda_neck,std \(fmt(map.neckStandardStretchAnchored ?? .nan, 4)), threshold \(fmt(map.laws[nk].peakPressure, 3))): neck f \(fmt(f, 4))")
                }
                lfEmit(LFGateRow(gate: "review-A2-neck-standard", shape: shape, setting: s.rawValue, pass: worst <= 0.03,
                                 detail: "nozzle 10 s to A_std, 2 s rest: \(parts.joined(separator: "; ")) (need 0.50 +- 0.03 wherever the threshold is above P_std)",
                                 numbers: ["worst": worst]))
            }
        }
    }
}
