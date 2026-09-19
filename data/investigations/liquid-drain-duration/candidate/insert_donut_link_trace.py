#!/usr/bin/env python3
"""Add phase-aggregated donut link diagnostics to the A2 derived candidate."""

from pathlib import Path
import sys


def replace_once(text: str, old: str, new: str, label: str) -> str:
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected one insertion point, found {count}")
    return text.replace(old, new, 1)


if len(sys.argv) != 2:
    raise SystemExit("usage: insert_donut_link_trace.py DERIVED_CANDIDATE_SWIFT")

path = Path(sys.argv[1])
source = path.read_text()

trace_support = r'''
    // A2 scratch trace only: phase aggregates avoid per-substep output.
    private struct A2LinkTraceKey: Hashable {
        var phase: Int
        var link: Int
        var hi: Int
        var lo: Int
    }
    private struct A2LinkTraceAggregate {
        var samples = 0
        var duration = 0.0
        var sumHiVolume = 0.0
        var sumLoVolume = 0.0
        var lastHiVolume = 0.0
        var lastLoVolume = 0.0
        var sumHead = 0.0
        var positiveHeadSamples = 0
        var sumFiniteSill = 0.0
        var finiteSillSamples = 0
        var sumGap = 0.0
        var gapSamples = 0
        var rawVolume = 0.0
        var scaledRequestedVolume = 0.0
        var movedVolume = 0.0
        var equalLevelSamples = 0
        var noUpstreamWaterSamples = 0
        var zeroGapSamples = 0
        var nonPositiveHeadSamples = 0
        var sillBlockedSamples = 0
        var inventoryLimitHits = 0
        var capacityLimitHits = 0
    }
    private var a2InitialLiquidVolume: Double?
    private var a2LinkTrace: [A2LinkTraceKey: A2LinkTraceAggregate] = [:]
    private var a2PhaseLastVolumes: [Int: [Double]] = [:]
    private var a2LinkTracePrinted = false

    private func a2TracePhase(fraction: Double) -> Int {
        if fraction > 0.5 { return 0 }
        if fraction > 0.06 { return 1 }
        return 2
    }

    private func a2RecordLink(phase: Int, link: Int, hi: Int, lo: Int, dt: Double,
                              hiVolume: Double, loVolume: Double, head: Double?, sill: Double?, gap: Double?,
                              rawDV: Double, scaledRequestedDV: Double, movedDV: Double,
                              equalLevel: Bool = false, noUpstreamWater: Bool = false,
                              zeroGap: Bool = false, nonPositiveHead: Bool = false, sillBlocked: Bool = false,
                              inventoryLimitHit: Bool = false, capacityLimitHit: Bool = false) {
        guard !a2LinkTracePrinted else { return }
        let key = A2LinkTraceKey(phase: phase, link: link, hi: hi, lo: lo)
        var a = a2LinkTrace[key] ?? A2LinkTraceAggregate()
        a.samples += 1
        a.duration += dt
        a.sumHiVolume += hiVolume
        a.sumLoVolume += loVolume
        a.lastHiVolume = hiVolume
        a.lastLoVolume = loVolume
        if let head, head > 0 { a.sumHead += head; a.positiveHeadSamples += 1 }
        if let sill, sill.isFinite { a.sumFiniteSill += sill; a.finiteSillSamples += 1 }
        if let gap, gap > 0 { a.sumGap += gap; a.gapSamples += 1 }
        a.rawVolume += rawDV
        a.scaledRequestedVolume += scaledRequestedDV
        a.movedVolume += movedDV
        if equalLevel { a.equalLevelSamples += 1 }
        if noUpstreamWater { a.noUpstreamWaterSamples += 1 }
        if zeroGap { a.zeroGapSamples += 1 }
        if nonPositiveHead { a.nonPositiveHeadSamples += 1 }
        if sillBlocked { a.sillBlockedSamples += 1 }
        if inventoryLimitHit { a.inventoryLimitHits += 1 }
        if capacityLimitHit { a.capacityLimitHits += 1 }
        a2LinkTrace[key] = a
    }

    private func a2PrintLinkTraceIfComplete() {
        guard !a2LinkTracePrinted, let initial = a2InitialLiquidVolume,
              initial > 0, totalLiquidVolume <= 0.02 * initial else { return }
        a2LinkTracePrinted = true
        let labels = ["first50", "middle44", "last6"]
        for phase in 0...2 {
            if let volumes = a2PhaseLastVolumes[phase] {
                let values = chamberIndices.map { String(format: "%d:%.2f", $0, volumes[$0] * 1e6) }.joined(separator: ",")
                print("# a2_chambers phase=\(labels[phase]) last_mL=\(values)")
            }
        }
        let keys = a2LinkTrace.keys.sorted {
            if $0.phase != $1.phase { return $0.phase < $1.phase }
            if $0.link != $1.link { return $0.link < $1.link }
            if $0.hi != $1.hi { return $0.hi < $1.hi }
            return $0.lo < $1.lo
        }
        for key in keys {
            guard let a = a2LinkTrace[key] else { continue }
            let n = Double(max(a.samples, 1))
            let headMM = a.positiveHeadSamples > 0 ? a.sumHead / Double(a.positiveHeadSamples) * 1000 : 0
            let sillMM = a.finiteSillSamples > 0 ? a.sumFiniteSill / Double(a.finiteSillSamples) * 1000 : Double.nan
            let gapMM2 = a.gapSamples > 0 ? a.sumGap / Double(a.gapSamples) * 1e6 : 0
            let seconds = max(a.duration, 1e-12)
            print(String(format: "# a2_link phase=%@ link=%d %d>%d samples=%d Vavg_mL=%.2f>%.2f Vlast_mL=%.2f>%.2f headAvg_mm=%.3f sillAvg_mm=%.3f gapAvg_mm2=%.3f Qraw_mLps=%.3f QscaledReq_mLps=%.3f Qmoved_mLps=%.3f equal=%d noWater=%d zeroGap=%d headBlocked=%d sillBlocked=%d inventoryHit=%d capacityHit=%d",
                         labels[key.phase], key.link, key.hi, key.lo, a.samples,
                         a.sumHiVolume / n * 1e6, a.sumLoVolume / n * 1e6,
                         a.lastHiVolume * 1e6, a.lastLoVolume * 1e6,
                         headMM, sillMM, gapMM2,
                         a.rawVolume / seconds * 1e6, a.scaledRequestedVolume / seconds * 1e6,
                         a.movedVolume / seconds * 1e6,
                         a.equalLevelSamples, a.noUpstreamWaterSamples, a.zeroGapSamples,
                         a.nonPositiveHeadSamples, a.sillBlockedSamples,
                         a.inventoryLimitHits, a.capacityLimitHits))
        }
    }
'''

source = replace_once(
    source,
    "    private var a2LiquidProcessScale: Double?\n",
    "    private var a2LiquidProcessScale: Double?\n" + trace_support,
    "trace support",
)

source = replace_once(
    source,
    "                    a2LiquidProcessScale = initialLiquid / (10.0 * physicalQ)\n",
    "                    a2LiquidProcessScale = initialLiquid / (10.0 * physicalQ)\n"
    "                    a2InitialLiquidVolume = initialLiquid\n",
    "initial liquid cache",
)

start_marker = "    @discardableResult\n    func transferLiquid(dt: Double, env: GasEnvironment) -> Bool {\n"
end_marker = "\n    /// K×K线性化隐式流动"
start = source.find(start_marker)
end = source.find(end_marker, start)
if start < 0 or end < 0:
    raise SystemExit("transferLiquid: insertion range not found")

instrumented_transfer = r'''    @discardableResult
    func transferLiquid(dt: Double, env: GasEnvironment) -> Bool {
        a2PrintLinkTraceIfComplete()
        if !GasNetwork.liquidFlowBetweenChambers || links.isEmpty { return false }
        let g = env.gravity.length
        if g <= 0 { return false }
        if !mixtures.contains(where: { $0.liquidVolume > 0 }) { return false }
        let down = env.gravity * (1.0 / g)
        var level = [Int: Double]()
        for ci in chamberIndices {
            let r = balloon.regions[ci]
            if let s = balloon.liquidSurface(region: r, down: down) {
                level[ci] = s.level
            } else {
                level[ci] = r.vertexIDs.map { -balloon.positions[$0].dot(down) }.min() ?? 0
            }
        }
        let initial = a2InitialLiquidVolume ?? max(totalLiquidVolume, 1e-12)
        let phase = a2TracePhase(fraction: totalLiquidVolume / initial)
        a2PhaseLastVolumes[phase] = mixtures.map { $0.liquidVolume }
        let scale = a2LiquidProcessScale ?? 1.0
        var moved = false
        for (linkIndex, link) in links.enumerated() {
            guard let la = level[link.chamberA], let lb = level[link.chamberB] else { continue }
            if la == lb {
                a2RecordLink(phase: phase, link: linkIndex, hi: link.chamberA, lo: link.chamberB, dt: dt,
                             hiVolume: mixtures[link.chamberA].liquidVolume,
                             loVolume: mixtures[link.chamberB].liquidVolume,
                             head: nil, sill: nil, gap: nil, rawDV: 0, scaledRequestedDV: 0, movedDV: 0,
                             equalLevel: true)
                continue
            }
            let hi = la > lb ? link.chamberA : link.chamberB
            let lo = la > lb ? link.chamberB : link.chamberA
            let hiLevel = max(la, lb), loLevel = min(la, lb)
            if mixtures[hi].liquidVolume <= 0 {
                a2RecordLink(phase: phase, link: linkIndex, hi: hi, lo: lo, dt: dt,
                             hiVolume: mixtures[hi].liquidVolume, loVolume: mixtures[lo].liquidVolume,
                             head: nil, sill: nil, gap: nil, rawDV: 0, scaledRequestedDV: 0, movedDV: 0,
                             noUpstreamWater: true)
                continue
            }
            var gap: Double
            var sill = -Double.infinity
            if let ti = link.throat {
                let t = balloon.regions[ti]
                let w = 2.0 * max(t.area, 0) / max(t.perimeter, 1e-9)
                gap = Double.pi * w * t.depth() / 4.0
                sill = t.vertexIDs.map { -balloon.positions[$0].dot(down) }.min() ?? -Double.infinity
            } else {
                let ra = balloon.regions[link.chamberA], rb = balloon.regions[link.chamberB]
                let small = ra.area <= rb.area ? ra : rb
                let w = 2.0 * max(small.area, 0) / max(small.perimeter, 1e-9)
                gap = Double.pi * w * min(ra.meanDepth(), rb.meanDepth()) / 4.0
            }
            if gap <= 0 {
                a2RecordLink(phase: phase, link: linkIndex, hi: hi, lo: lo, dt: dt,
                             hiVolume: mixtures[hi].liquidVolume, loVolume: mixtures[lo].liquidVolume,
                             head: nil, sill: sill, gap: gap, rawDV: 0, scaledRequestedDV: 0, movedDV: 0,
                             zeroGap: true)
                continue
            }
            let head = hiLevel - max(loLevel, sill)
            if head <= 0 {
                a2RecordLink(phase: phase, link: linkIndex, hi: hi, lo: lo, dt: dt,
                             hiVolume: mixtures[hi].liquidVolume, loVolume: mixtures[lo].liquidVolume,
                             head: head, sill: sill, gap: gap, rawDV: 0, scaledRequestedDV: 0, movedDV: 0,
                             nonPositiveHead: true, sillBlocked: sill.isFinite && hiLevel <= sill)
                continue
            }
            let rawDV = orificeDischargeCoefficient * gap * (2.0 * g * head).squareRoot() * dt
            let scaledRequestedDV = rawDV * scale
            let inventoryLimit = 0.25 * mixtures[hi].liquidVolume
            var dv = min(scaledRequestedDV, inventoryLimit)
            let rLo = balloon.regions[lo]
            let aMax = rLo.deflatedArea * law.lambdaMax * law.lambdaMax
            let capacityLimit = max(rLo.volume(area: aMax) - mixtures[lo].liquidVolume, 0)
            let beforeCapacity = dv
            dv = min(dv, capacityLimit)
            a2RecordLink(phase: phase, link: linkIndex, hi: hi, lo: lo, dt: dt,
                         hiVolume: mixtures[hi].liquidVolume, loVolume: mixtures[lo].liquidVolume,
                         head: head, sill: sill, gap: gap, rawDV: rawDV,
                         scaledRequestedDV: scaledRequestedDV, movedDV: max(dv, 0),
                         inventoryLimitHit: scaledRequestedDV > inventoryLimit,
                         capacityLimitHit: beforeCapacity > capacityLimit)
            if dv <= 0 { continue }
            mixtures[hi].liquidVolume -= dv
            mixtures[lo].liquidVolume += dv
            moved = true
        }
        return moved
    }
'''

source = source[:start] + instrumented_transfer + source[end:]
path.write_text(source)
