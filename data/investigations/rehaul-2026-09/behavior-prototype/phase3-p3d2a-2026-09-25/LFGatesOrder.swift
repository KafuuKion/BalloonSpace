import Foundation

// P3-D2a order and locality gates (allocation versions): LF4, LF4b, LF5, LF6, LF6b, the Q72 neck timing gate, and the
// generic nozzle runs of round and donut.

struct LFOrderReading {
    var order: [String] = []
    var first: [String: Double] = [:]
    var localityOthers = Double.nan
    var localityTime = Double.nan
    var squeezeDrops: [String: Double] = [:]
    var lf4bMargin = Double.nan
    var lf4bLeadLambdaAtSecondOpen = Double.nan
    var leadDropAfterNext = Double.nan
    var standardSpread = (lo: Double.nan, hi: Double.nan)
}

struct LFRate { let name: String; let seconds: Double? } // nil: 1.x puffs
let lfRates = [LFRate(name: "10s", seconds: 10), LFRate(name: "3s", seconds: 3), LFRate(name: "0.5s", seconds: 0.5),
               LFRate(name: "puff", seconds: nil)]

enum LFOrder {
    static let h = 1.0 / 240.0

    /// Inflation from the deflated state at the rate (the slope that reaches n_std in `seconds`), continued at the same slope
    /// to `to` (area), then 2 s rest.
    static func inflation(_ drv: LFDriver, rate: LFRate, to aEnd: Double, mode: P3LFMode) -> [P3LFSegment] {
        let a0 = drv.deflatedArea, aS = drv.standardArea
        var segs: [P3LFSegment]
        if let T = rate.seconds {
            let xS = drv.amount(area: aS) - drv.amount(area: a0)
            let xE = drv.amount(area: aEnd) - drv.amount(area: a0)
            segs = drv.ramp(from: a0, to: aEnd, seconds: T * xE / xS, h: h, mode: mode)
        } else {
            segs = drv.puffs(from: a0, to: aEnd, h: h, mode: mode)
        }
        return segs + drv.rest(at: aEnd, seconds: 2, h: h)
    }

    static func analyze(_ map: P3LocalFillMap, _ g: LFGroups, _ tr: LFTrajectory, chain: [[String]], lead: [String],
                        leadThreshold: Double, connections: [String] = [], lastLead: [String] = [],
                        standardArea: Double) -> LFOrderReading {
        var r = LFOrderReading()
        func gmax(_ names: [String], _ i: Int) -> Double { names.flatMap { g.of($0) }.map { map.fLambda($0, tr.fills[i][$0]) }.max() ?? 0 }
        // first f^lambda > 0.2 per chain element
        for names in chain {
            let key = names.joined(separator: "+")
            if let i = tr.fills.indices.first(where: { gmax(names, $0) > 0.2 }) { r.first[key] = tr.t[i] }
        }
        r.order = chain.map { $0.joined(separator: "+") }.filter { r.first[$0] != nil }.sorted { r.first[$0]! < r.first[$1]! }
        // locality: when the lead first reaches the threshold, the largest f^lambda of the other body regions
        let leadRegions = Set(lead.flatMap { g.of($0) })
        if let i = tr.fills.indices.first(where: { gmax(lead, $0) >= leadThreshold }) {
            r.localityTime = tr.t[i]
            r.localityOthers = map.bodyRegions.filter { !leadRegions.contains($0) }.map { map.fLambda($0, tr.fills[i][$0]) }.max() ?? 0
        }
        // squeeze back while the last element blows open: drop of each connection from its value at the start of the
        // last blow-open (first f^lambda > 0.2) to its minimum over the following 1.5 s
        if !lastLead.isEmpty, let t0 = r.first[lastLead.joined(separator: "+")], let i0 = tr.t.firstIndex(of: t0) {
            let i1 = tr.t.lastIndex(where: { $0 <= t0 + 1.5 }) ?? i0
            for c in connections {
                let v0 = gmax([c], i0)
                let vmin = (i0...i1).map { gmax([c], $0) }.min()!
                r.squeezeDrops[c] = v0 - vmin
            }
            // LF4b: after the last element is open (f^lambda >= 0.45) until the area reaches A_std, lead heads stay at least
            // 0.03 above every connection
            if let iOpen = tr.fills.indices.first(where: { $0 >= i0 && gmax(lastLead, $0) >= 0.45 }),
               let iStd = tr.target.indices.first(where: { $0 >= iOpen && tr.target[$0] >= standardArea }) {
                var worst = Double.infinity
                for i in iOpen...iStd {
                    let heads = min(gmax(lead, i), gmax(lastLead, i))
                    let conn = connections.map { gmax([$0], i) }.max() ?? 0
                    worst = min(worst, heads - conn)
                }
                r.lf4bMargin = worst
            }
        }
        // LF4b first sentence: geometric stretch of the lead when the first connection opens (whichever connection it is)
        let connTimes = connections.compactMap { r.first[$0] }
        if let tc = connTimes.min(), let ic = tr.t.firstIndex(of: tc) {
            r.lf4bLeadLambdaAtSecondOpen = lead.flatMap { g.of($0) }.map { map.laws[$0].geometricLambda(tr.fills[ic][$0]) }.max() ?? .nan
        }
        if chain.count > 1, let t1 = r.first[chain[1].joined(separator: "+")], let i1 = tr.t.firstIndex(of: t1) {
            // lead drop after the second element opens (LF6: EAR_L falls back once the body opens)
            let before = (0...i1).map { gmax(lead, $0) }.max()!
            let i2 = tr.t.lastIndex(where: { $0 <= t1 + 1.5 }) ?? i1
            let after = (i1...i2).map { gmax(lead, $0) }.min()!
            r.leadDropAfterNext = before - after
        }
        return r
    }

    static func standardSpread(_ map: P3LocalFillMap, _ st: P3LocalFillState) -> (Double, Double) {
        let v = (0..<map.regionCount).map { map.fLambda($0, st.fill[$0]) }
        return (v.min()!, v.max()!)
    }

    static func standardRun(_ map: P3LocalFillMap, _ drv: LFDriver, rate: LFRate, mode: P3LFMode) -> (Double, Double, LFTrajectory) {
        let segs = inflation(drv, rate: rate, to: drv.standardArea, mode: mode)
        let tr = lfRun(map, segs, from: map.uniformState(fill: 0))
        let s = standardSpread(map, tr.final)
        return (s.0, s.1, tr)
    }
}
