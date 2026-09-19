#!/usr/bin/env python3
"""Add current shared-interface geometry to the existing phase-aggregated A2 trace."""

from pathlib import Path
import sys


def replace_once(text: str, old: str, new: str, label: str) -> str:
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected one insertion point, found {count}")
    return text.replace(old, new, 1)


if len(sys.argv) != 2:
    raise SystemExit("usage: insert_shared_interface_trace.py DERIVED_DONUT_TRACE_SWIFT")

path = Path(sys.argv[1])
source = path.read_text()

source = replace_once(
    source,
    """        var capacityLimitHits = 0
    }
""",
    """        var capacityLimitHits = 0
        var interfaceSamples = 0
        var sumSharedSpan = 0.0
        var sumStandardSharedSpan = 0.0
        var sumHiDepth = 0.0
        var sumLoDepth = 0.0
        var sumHiStandardDepth = 0.0
        var sumLoStandardDepth = 0.0
        var sumHiMeanDepth = 0.0
        var sumLoMeanDepth = 0.0
        var sumHiStandardMeanDepth = 0.0
        var sumLoStandardMeanDepth = 0.0
        var sumHydraulicWidth = 0.0
        var sumSharedInterfaceGap = 0.0
    }
""",
    "aggregate geometry fields",
)

source = replace_once(
    source,
    """        if capacityLimitHit { a.capacityLimitHits += 1 }
        a2LinkTrace[key] = a
""",
    """        if capacityLimitHit { a.capacityLimitHits += 1 }
        let tracedLink = links[link]
        if tracedLink.throat == nil {
            let ra = balloon.regions[tracedLink.chamberA]
            let rb = balloon.regions[tracedLink.chamberB]
            let shared = Array(Set(ra.vertexIDs).intersection(rb.vertexIDs))
            if shared.count == 2 {
                let hiRegion = balloon.regions[hi]
                let loRegion = balloon.regions[lo]
                let currentSpan = balloon.positions[shared[0]].distance(to: balloon.positions[shared[1]])
                let standardSpan = balloon.restPositions[shared[0]].distance(to: balloon.restPositions[shared[1]])
                let hiDepth = hiRegion.depth()
                let loDepth = loRegion.depth()
                let hiMeanDepth = hiRegion.meanDepth()
                let loMeanDepth = loRegion.meanDepth()
                let small = ra.area <= rb.area ? ra : rb
                let hydraulicWidth = 2.0 * max(small.area, 0) / max(small.perimeter, 1e-9)
                a.interfaceSamples += 1
                a.sumSharedSpan += currentSpan
                a.sumStandardSharedSpan += standardSpan
                a.sumHiDepth += hiDepth
                a.sumLoDepth += loDepth
                a.sumHiStandardDepth += hiRegion.depth(area: hiRegion.standardArea)
                a.sumLoStandardDepth += loRegion.depth(area: loRegion.standardArea)
                a.sumHiMeanDepth += hiMeanDepth
                a.sumLoMeanDepth += loMeanDepth
                a.sumHiStandardMeanDepth += hiRegion.meanDepth(area: hiRegion.standardArea)
                a.sumLoStandardMeanDepth += loRegion.meanDepth(area: loRegion.standardArea)
                a.sumHydraulicWidth += hydraulicWidth
                a.sumSharedInterfaceGap += Double.pi * currentSpan * min(hiMeanDepth, loMeanDepth) / 4.0
            }
        }
        a2LinkTrace[key] = a
""",
    "record shared-interface geometry",
)

source = replace_once(
    source,
    """                         a.inventoryLimitHits, a.capacityLimitHits))
        }
    }
""",
    """                         a.inventoryLimitHits, a.capacityLimitHits))
            if a.interfaceSamples > 0 {
                let g = Double(a.interfaceSamples)
                print(String(format: "# a2_interface phase=%@ link=%d %d>%d samples=%d sharedNow_mm=%.3f sharedStd_mm=%.3f depthNow_mm=%.3f>%.3f depthStd_mm=%.3f>%.3f meanDepthNow_mm=%.3f>%.3f meanDepthStd_mm=%.3f>%.3f hydraulicWidth_mm=%.3f sharedGap_mm2=%.3f legacyGap_mm2=%.3f",
                             labels[key.phase], key.link, key.hi, key.lo, a.interfaceSamples,
                             a.sumSharedSpan / g * 1000, a.sumStandardSharedSpan / g * 1000,
                             a.sumHiDepth / g * 1000, a.sumLoDepth / g * 1000,
                             a.sumHiStandardDepth / g * 1000, a.sumLoStandardDepth / g * 1000,
                             a.sumHiMeanDepth / g * 1000, a.sumLoMeanDepth / g * 1000,
                             a.sumHiStandardMeanDepth / g * 1000, a.sumLoStandardMeanDepth / g * 1000,
                             a.sumHydraulicWidth / g * 1000,
                             a.sumSharedInterfaceGap / g * 1e6, gapMM2))
            }
        }
    }
""",
    "print shared-interface geometry",
)

path.write_text(source)
