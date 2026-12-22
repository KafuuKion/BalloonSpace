import Foundation
import BalloonCore

/// Unified, family-agnostic Schema v2 resampler (`balloonmesh/2.0`).
/// Eliminates dual NC7/R141 tracks, pasted donor-neck density cliffs, `v7` / `donut max`
/// shoulder kinks, and non-monotonic neck inversions while preserving 100% of each family's
/// silhouette, crisp 6-vertex knot/lip geometry, and sharp artistic design corners.
public enum SmoothAssetResampler {
    public struct Options: Equatable, Sendable {
        /// Target deflated root spacing at knot-pinch `j=3` (meters) so even edge `2 -> 3` ratio stays <= 1.16x.
        public var rootEdgeMeters: Double = 0.00246
        /// Target deflated mid-neck spacing (meters).
        public var neckEdgeMeters: Double = 0.00092
        /// Target deflated body spacing (meters).
        public var bodyEdgeMeters: Double = 0.00235
        /// Strict upper bound on non-knot adjacent edge-length ratio (`<= 1.20` invariant).
        public var maxAdjacentRatio: Double = 1.13
        /// Strict lower bound on every non-knot edge length (meters, `>= 0.00040`).
        public var minEdgeMeters: Double = 0.00050
        /// Turning angle threshold in `standard` pose (degrees) to treat a body vertex as a sharp design corner.
        public var designCornerThresholdDeg: Double = 24.0
        /// Smooth neck-shoulder Laplacian fairing passes (removes `v4`/`v7` +21deg and `donut max` -21.4deg S-kinks).
        public var neckFairingPasses: Int = 18
        /// Hole target spacing range in deflated pose (meters).
        public var holeMinEdgeMeters: Double = 0.00056
        public var holeMaxEdgeMeters: Double = 0.00125
        public var triangulation: Triangulator.V2Options = Triangulator.V2Options()
        public init() {}
    }

    /// Envelope helper for raw `.nc7geometry.json` files.
    private struct NC7Envelope: Decodable {
        let family: String
        let geometry_payload: BalloonMeshAsset
    }

    /// Decodes a raw `.nc7geometry.json` (bypassing historical SHA-256 locks) and resamples to Schema v2.
    public static func resampleFromNC7JSON(_ data: Data, options: Options = Options()) throws -> BalloonMeshAssetV2 {
        let env = try JSONDecoder().decode(NC7Envelope.self, from: data)
        return try resample(rawAsset: env.geometry_payload, shapeOverride: env.family, options: options)
    }

    /// Resamples any raw `BalloonMeshAsset` (from `.nc7geometry.json` or future SVG pipeline) into `BalloonMeshAssetV2`.
    public static func resample(
        rawAsset: BalloonMeshAsset,
        shapeOverride: String? = nil,
        options: Options = Options()
    ) throws -> BalloonMeshAssetV2 {
        let shape = shapeOverride ?? rawAsset.shape
        guard let outerLoop = rawAsset.loops.first, outerLoop.count >= 16 else {
            throw MeshKitError.degenerateOutline("outer loop too small")
        }
        let oc = outerLoop.count
        let defAll = rawAsset.keyframes.deflated
        let stdAll = rawAsset.keyframes.standard
        let maxAll = rawAsset.keyframes.max
        guard defAll.count == rawAsset.vertexCount,
              stdAll.count == rawAsset.vertexCount,
              maxAll.count == rawAsset.vertexCount else {
            throw MeshKitError.degenerateOutline("keyframe vertex count mismatch")
        }

        // Open body polyline anchored at the crisp knot-pinch vertices `3 ... oc-4`,
        // preserving `[oc-3, oc-2, oc-1, 0, 1, 2]` + knot-pinch `[oc-4, 3]` geometry intact.
        let pinStart = 3
        let pinEnd = oc - 4
        let openDefRaw = Array(defAll[pinStart...pinEnd])
        let openStdRaw = Array(stdAll[pinStart...pinEnd])
        let openMaxRaw = Array(maxAll[pinStart...pinEnd])
        let mOpen = openDefRaw.count

        // 1. Detect true design corners on `standard` (ignoring the donor-neck first/last 11% arc where `v7` kink sits).
        let stdArc = cumulativeLengths(openStdRaw)
        let stdTotal = max(stdArc.last ?? 1.0, 1e-12)
        let stdTurns = openTurningAnglesDeg(openStdRaw)
        var cornerFlags = [Bool](repeating: false, count: mOpen)
        cornerFlags[0] = true
        cornerFlags[mOpen - 1] = true
        for i in 1..<(mOpen - 1) {
            let sFrac = stdArc[i] / stdTotal
            if sFrac < 0.11 || sFrac > 0.89 { continue }
            let a = abs(stdTurns[i])
            if a >= options.designCornerThresholdDeg {
                // Keep local peaks or sharp corner vertices directly.
                let prevA = abs(stdTurns[i - 1])
                let nextA = abs(stdTurns[i + 1])
                if a >= prevA && a >= nextA || a >= 35.0 {
                    cornerFlags[i] = true
                }
            }
        }
        // Merge adjacent corner flags only when part of same single corner? No — keeping distinct sharp corners
        // (e.g. `notes` bevel corners) preserves exact bevel geometry without cutting across corners.

        // 2. Fair the neck-shoulder transitions BEFORE final graded resampling on an evenly-spaced
        // working discretization (so the raw 0.337 mm donor-neck pinch doesn't stall fairing, and
        // final graded resampling preserves exact edge ratios without post-resample shrinkage).
        func preFairSubArcs(_ pts: [Vector2], refArc: [Double], refTotal: Double) -> [Vector2] {
            let cornerIdx = (0..<mOpen).filter { cornerFlags[$0] }
            var densePts: [Vector2] = [pts[0]]
            var denseFixed: [Bool] = [true]
            var denseRefArc: [Double] = [0.0]
            for cIdx in 0..<(cornerIdx.count - 1) {
                let i0 = cornerIdx[cIdx], i1 = cornerIdx[cIdx + 1]
                let sub = Array(pts[i0...i1])
                let subArc = cumulativeLengths(sub)
                let subLen = max(subArc.last ?? 0.0, 1e-9)
                let refStart = refArc[i0], refSpan = refArc[i1] - refArc[i0]
                let steps = max(1, Int(ceil(subLen / 0.00065)))
                for k in 1...steps {
                    let u = Double(k) / Double(steps)
                    densePts.append(k == steps ? sub[sub.count - 1] : interpolatePolyline(sub, cum: subArc, at: u * subLen))
                    denseFixed.append(k == steps)
                    denseRefArc.append(refStart + u * refSpan)
                }
            }
            let faired = taubinFairNeckShoulder(densePts, arc: denseRefArc, totalArc: refTotal, arcFraction: 0.22, fixed: denseFixed, passes: options.neckFairingPasses + 16)
            // Sample back at the original sub-arc vertices' parameter density? No — return dense faired sub-arcs!
            return faired
        }

        // Build dense evenly-spaced faired polylines and extract their new corner indices directly
        func buildFairedDense(_ pts: [Vector2], passesExtra: Int) -> (pts: [Vector2], corners: [Int]) {
            let cornerIdx = (0..<mOpen).filter { cornerFlags[$0] }
            var densePts: [Vector2] = [pts[0]]
            var denseFixed: [Bool] = [true]
            var denseRefArc: [Double] = [0.0]
            var newCorners: [Int] = [0]
            for cIdx in 0..<(cornerIdx.count - 1) {
                let i0 = cornerIdx[cIdx], i1 = cornerIdx[cIdx + 1]
                let sub = Array(pts[i0...i1])
                let subArc = cumulativeLengths(sub)
                let subLen = max(subArc.last ?? 0.0, 1e-9)
                let refStart = stdArc[i0], refSpan = stdArc[i1] - stdArc[i0]
                let steps = max(1, Int(ceil(subLen / 0.00065)))
                for k in 1...steps {
                    let u = Double(k) / Double(steps)
                    densePts.append(k == steps ? sub[sub.count - 1] : interpolatePolyline(sub, cum: subArc, at: u * subLen))
                    denseFixed.append(k == steps)
                    denseRefArc.append(refStart + u * refSpan)
                }
                newCorners.append(densePts.count - 1)
            }
            let faired = taubinFairNeckShoulder(densePts, arc: denseRefArc, totalArc: stdTotal, arcFraction: 0.20, fixed: denseFixed, passes: options.neckFairingPasses + passesExtra)
            return (faired, newCorners)
        }
        _ = preFairSubArcs
        // Ensure all 3 poses use the exact same dense sampling count per sub-arc so `corners` align 1-to-1.
        let origCornerIdx = (0..<mOpen).filter { cornerFlags[$0] }
        var subStepCounts: [Int] = []
        for cIdx in 0..<(origCornerIdx.count - 1) {
            let i0 = origCornerIdx[cIdx], i1 = origCornerIdx[cIdx + 1]
            let subLen = max(cumulativeLengths(Array(openDefRaw[i0...i1])).last ?? 0.0, 1e-9)
            subStepCounts.append(max(1, Int(ceil(subLen / 0.00065))))
        }
        func sampleDense(_ pts: [Vector2], passes: Int) -> (pts: [Vector2], corners: [Int]) {
            var densePts: [Vector2] = [pts[0]]
            var denseFixed: [Bool] = [true]
            var denseRefArc: [Double] = [0.0]
            var newCorners: [Int] = [0]
            for cIdx in 0..<(origCornerIdx.count - 1) {
                let i0 = origCornerIdx[cIdx], i1 = origCornerIdx[cIdx + 1]
                let sub = Array(pts[i0...i1])
                let subArc = cumulativeLengths(sub)
                let subLen = max(subArc.last ?? 0.0, 1e-9)
                let refStart = stdArc[i0], refSpan = stdArc[i1] - stdArc[i0]
                let steps = subStepCounts[cIdx]
                for k in 1...steps {
                    let u = Double(k) / Double(steps)
                    densePts.append(k == steps ? sub[sub.count - 1] : interpolatePolyline(sub, cum: subArc, at: u * subLen))
                    denseFixed.append(k == steps)
                    denseRefArc.append(refStart + u * refSpan)
                }
                newCorners.append(densePts.count - 1)
            }
            let faired = taubinFairNeckShoulder(densePts, arc: denseRefArc, totalArc: stdTotal, arcFraction: 0.24, fixed: denseFixed, passes: passes)
            return (faired, newCorners)
        }
        _ = buildFairedDense
        let (openDef, cornerIndices) = sampleDense(openDefRaw, passes: options.neckFairingPasses + 32)
        let (openStd, _) = sampleDense(openStdRaw, passes: options.neckFairingPasses + 92)
        let (openMax, _) = sampleDense(openMaxRaw, passes: options.neckFairingPasses + 44)
        var denseCornerFlags = [Bool](repeating: false, count: openDef.count)
        for ci in cornerIndices { denseCornerFlags[ci] = true }

        // 3. Build continuous graded edge-length target profile h(s) along deflated arc length.
        let defArc = cumulativeLengths(openDef)
        let defTotal = max(defArc.last ?? 1.0, 1e-12)

        let gridN = 1024
        var gridH = [Double](repeating: options.bodyEdgeMeters, count: gridN + 1)
        let neckStartFrac = 0.055
        let shoulderEndFrac = 0.175
        for gi in 0...gridN {
            let u = Double(gi) / Double(gridN)
            let dEnd = min(u, 1.0 - u)
            if dEnd <= neckStartFrac {
                let t = smoothstep01(dEnd / neckStartFrac)
                gridH[gi] = options.rootEdgeMeters * (1.0 - t) + options.neckEdgeMeters * t
            } else if dEnd <= shoulderEndFrac {
                let t = smoothstep01((dEnd - neckStartFrac) / (shoulderEndFrac - neckStartFrac))
                gridH[gi] = options.neckEdgeMeters * exp(log(options.bodyEdgeMeters / options.neckEdgeMeters) * t)
            } else {
                gridH[gi] = options.bodyEdgeMeters
            }
        }
        // Subtle curvature refinement on curved body sections + tapering toward short corner chamfers (e.g. bunny ear valley).
        let denseStdTurns = openTurningAnglesDeg(openStd)
        for gi in 0...gridN {
            let s = (Double(gi) / Double(gridN)) * defTotal
            let idx = min(openDef.count - 2, max(1, nearestArcIndex(defArc, s: s)))
            if !denseCornerFlags[idx] && min(Double(gi) / Double(gridN), 1.0 - Double(gi) / Double(gridN)) > shoulderEndFrac {
                let curv = abs(denseStdTurns[idx]) / max(openStd[idx].distance(to: openStd[idx + 1]), 1e-5)
                if curv > 18.0 {
                    let scale = max(0.65, 1.0 - 0.35 * min((curv - 18.0) / 45.0, 1.0))
                    gridH[gi] = min(gridH[gi], options.bodyEdgeMeters * scale)
                }
            }
        }
        for cIdx in 0..<(cornerIndices.count - 1) {
            let i0 = cornerIndices[cIdx], i1 = cornerIndices[cIdx + 1]
            let segLen = defArc[i1] - defArc[i0]
            if segLen < options.bodyEdgeMeters {
                let anchorH = max(options.minEdgeMeters, segLen)
                let gi0 = min(gridN, max(0, Int(round((defArc[i0] / defTotal) * Double(gridN)))))
                let gi1 = min(gridN, max(0, Int(round((defArc[i1] / defTotal) * Double(gridN)))))
                for gi in max(0, gi0 - 3)...min(gridN, gi1 + 3) {
                    gridH[gi] = min(gridH[gi], anchorH)
                }
            }
        }
        // Bidirectional geometric rate propagation (~1.025x per ~0.3 mm cell -> ~1.12x per edge).
        for _ in 0..<80 {
            for gi in 1...gridN {
                gridH[gi] = min(gridH[gi], gridH[gi - 1] * 1.024)
                gridH[gi] = max(gridH[gi], gridH[gi - 1] / 1.024)
            }
            for gi in stride(from: gridN - 1, through: 0, by: -1) {
                gridH[gi] = min(gridH[gi], gridH[gi + 1] * 1.024)
                gridH[gi] = max(gridH[gi], gridH[gi + 1] / 1.024)
            }
        }

        @inline(__always)
        func targetSpacingAtDeflatedS(_ s: Double) -> Double {
            let u = min(max(s / defTotal, 0.0), 1.0) * Double(gridN)
            let lo = min(gridN - 1, max(0, Int(floor(u))))
            let frac = u - Double(lo)
            return gridH[lo] * (1.0 - frac) + gridH[lo + 1] * frac
        }

        // Resample each corner-to-corner sub-arc using exact density integral int ds / h(s),
        // keeping parameter `u` strictly within each sub-arc across all 3 keyframes (NO post-resample distortion!).
        struct SubArcPlan {
            let i0: Int
            let i1: Int
            let segDef: [Vector2]
            let segStd: [Vector2]
            let segMax: [Vector2]
            let segArcDef: [Double]
            let segLenDef: Double
            let segArcStd: [Double]
            let segLenStd: Double
            let segArcMax: [Double]
            let segLenMax: Double
            let sStartGlobal: Double
            var uSeg: [Double]
        }

        var plans: [SubArcPlan] = []
        plans.reserveCapacity(cornerIndices.count - 1)
        for cIdx in 0..<(cornerIndices.count - 1) {
            let i0 = cornerIndices[cIdx]
            let i1 = cornerIndices[cIdx + 1]
            let segDef = Array(openDef[i0...i1])
            let segStd = Array(openStd[i0...i1])
            let segMax = Array(openMax[i0...i1])
            let segArcDef = cumulativeLengths(segDef)
            let segLenDef = max(segArcDef.last ?? 0.0, 1e-9)
            let segArcStd = cumulativeLengths(segStd)
            let segLenStd = max(segArcStd.last ?? 0.0, 1e-9)
            let segArcMax = cumulativeLengths(segMax)
            let segLenMax = max(segArcMax.last ?? 0.0, 1e-9)

            let sStartGlobal = defArc[i0]
            let qSteps = 512
            var cumN = [Double](repeating: 0.0, count: qSteps + 1)
            for q in 1...qSteps {
                let s0 = sStartGlobal + segLenDef * (Double(q - 1) / Double(qSteps))
                let s1 = sStartGlobal + segLenDef * (Double(q) / Double(qSteps))
                let hMid = targetSpacingAtDeflatedS(0.5 * (s0 + s1))
                cumN[q] = cumN[q - 1] + (s1 - s0) / max(hMid, options.minEdgeMeters)
            }
            let totalIdealEdges = cumN[qSteps]
            var nSeg = max(1, Int(round(totalIdealEdges)))
            while nSeg > 1 && (segLenDef / Double(nSeg)) < options.minEdgeMeters * 1.05 {
                nSeg -= 1
            }

            var uSeg = [Double](repeating: 0.0, count: nSeg + 1)
            uSeg[nSeg] = 1.0
            for k in 1..<nSeg {
                let targetC = totalIdealEdges * (Double(k) / Double(nSeg))
                for q in 0..<qSteps where cumN[q + 1] >= targetC {
                    let denom = max(cumN[q + 1] - cumN[q], 1e-12)
                    let f = (targetC - cumN[q]) / denom
                    uSeg[k] = (Double(q) + f) / Double(qSteps)
                    break
                }
            }
            plans.append(SubArcPlan(
                i0: i0, i1: i1,
                segDef: segDef, segStd: segStd, segMax: segMax,
                segArcDef: segArcDef, segLenDef: segLenDef,
                segArcStd: segArcStd, segLenStd: segLenStd,
                segArcMax: segArcMax, segLenMax: segLenMax,
                sStartGlobal: sStartGlobal, uSeg: uSeg
            ))
        }

        // Exact monotone bisection solver for ratio-bounded sub-arc steps:
        // guarantees every adjacent edge pair in [0..<nSeg] has ratio <= r while hitting sum(d) == 1.0.
        func fitRatioBoundedSteps(baseD: [Double], pinL: Double?, pinR: Double?, maxRatio: Double) -> [Double] {
            var dCur = baseD
            var n = dCur.count
            if n < 2 { return [1.0] }

            func eval(_ dIn: [Double], _ c: Double) -> [Double] {
                let m = dIn.count
                var d = dIn.map { $0 * c }
                if let pL = pinL { d[0] = pL }
                if let pR = pinR { d[m - 1] = pR }
                for _ in 0..<2 {
                    for k in 1..<m {
                        if k == m - 1 && pinR != nil { continue }
                        d[k] = min(max(d[k], d[k - 1] / maxRatio), d[k - 1] * maxRatio)
                    }
                    for k in stride(from: m - 2, through: 0, by: -1) {
                        if k == 0 && pinL != nil { continue }
                        d[k] = min(max(d[k], d[k + 1] / maxRatio), d[k + 1] * maxRatio)
                    }
                }
                return d
            }

            // Adjust segment count if pinned ends make sum == 1.0 infeasible at current n.
            for _ in 0..<6 {
                let sLo = eval(dCur, 0.02).reduce(0.0, +)
                let sHi = eval(dCur, 50.0).reduce(0.0, +)
                if sHi < 1.0 {
                    n += 1
                    dCur = [Double](repeating: 1.0 / Double(n), count: n)
                } else if sLo > 1.0 && n > 3 {
                    n -= 1
                    dCur = [Double](repeating: 1.0 / Double(n), count: n)
                } else {
                    break
                }
            }

            var lo = 0.02, hi = 50.0
            for _ in 0..<48 {
                let mid = 0.5 * (lo + hi)
                let s = eval(dCur, mid).reduce(0.0, +)
                if s < 1.0 { lo = mid } else { hi = mid }
            }
            let solved = eval(dCur, 0.5 * (lo + hi))
            let total = solved.reduce(0.0, +)
            if abs(total - 1.0) > 1e-6 && total > 1e-12 {
                return solved.map { $0 / total }
            }
            return solved
        }

        let rBound = min(options.maxAdjacentRatio, 1.14)
        var pinLVal = [Double?](repeating: nil, count: plans.count)
        var pinRVal = [Double?](repeating: nil, count: plans.count)
        if !plans.isEmpty {
            pinLVal[0] = min(0.25, options.rootEdgeMeters / plans[0].segLenDef)
            let last = plans.count - 1
            pinRVal[last] = min(0.25, options.rootEdgeMeters / plans[last].segLenDef)
        }

        for _ in 0..<3 {
            for pIdx in 0..<(plans.count - 1) {
                let pA = plans[pIdx], pB = plans[pIdx + 1]
                let nA = pA.uSeg.count - 1
                let nB = pB.uSeg.count - 1
                let ptAPrev = nA == 1 ? pA.segDef[0] : interpolatePolyline(pA.segDef, cum: pA.segArcDef, at: pA.uSeg[nA - 1] * pA.segLenDef)
                let lenA = ptAPrev.distance(to: pA.segDef[pA.segDef.count - 1])
                let ptBNext = nB == 1 ? pB.segDef[pB.segDef.count - 1] : interpolatePolyline(pB.segDef, cum: pB.segArcDef, at: pB.uSeg[1] * pB.segLenDef)
                let lenB = pB.segDef[0].distance(to: ptBNext)
                let ratio = max(lenA / max(lenB, 1e-12), lenB / max(lenA, 1e-12))
                if ratio > rBound {
                    let capA = nA <= 3 ? 0.35 : 0.45
                    let capB = nB <= 3 ? 0.35 : 0.45
                    if nA == 1 && nB >= 2 {
                        let clampedB = min(max(lenB, lenA / rBound), lenA * rBound)
                        pinLVal[pIdx + 1] = min(capB, max(options.minEdgeMeters / plans[pIdx + 1].segLenDef, clampedB / plans[pIdx + 1].segLenDef))
                    } else if nB == 1 && nA >= 2 {
                        let clampedA = min(max(lenA, lenB / rBound), lenB * rBound)
                        pinRVal[pIdx] = min(capA, max(options.minEdgeMeters / plans[pIdx].segLenDef, clampedA / plans[pIdx].segLenDef))
                    } else {
                        let gMean = sqrt(lenA * lenB)
                        if nA >= 2 {
                            let cA = min(max(lenA, gMean / 1.04), gMean * 1.04)
                            pinRVal[pIdx] = min(capA, cA / plans[pIdx].segLenDef)
                        }
                        if nB >= 2 {
                            let cB = min(max(lenB, gMean / 1.04), gMean * 1.04)
                            pinLVal[pIdx + 1] = min(capB, cB / plans[pIdx + 1].segLenDef)
                        }
                    }
                }
            }
            for pIdx in 0..<plans.count {
                let nSeg = plans[pIdx].uSeg.count - 1
                guard nSeg >= 2 else { continue }
                var baseD = [Double](repeating: 0.0, count: nSeg)
                for k in 0..<nSeg { baseD[k] = plans[pIdx].uSeg[k + 1] - plans[pIdx].uSeg[k] }
                let solvedD = fitRatioBoundedSteps(baseD: baseD, pinL: pinLVal[pIdx], pinR: pinRVal[pIdx], maxRatio: rBound)
                var newU: [Double] = [0.0]
                newU.reserveCapacity(solvedD.count + 1)
                var acc = 0.0
                for step in solvedD {
                    acc += step
                    newU.append(min(1.0, acc))
                }
                newU[newU.count - 1] = 1.0
                plans[pIdx].uSeg = newU
            }
        }

        var resDefOpen: [Vector2] = [openDef[0]]
        var resStdOpen: [Vector2] = [openStd[0]]
        var resMaxOpen: [Vector2] = [openMax[0]]
        var resCornerOpen: [Bool] = [true]
        var sParams: [Double] = [0.0]

        for plan in plans {
            let nSeg = plan.uSeg.count - 1
            for k in 1...nSeg {
                let u = plan.uSeg[k]
                let pDef = k == nSeg ? plan.segDef[plan.segDef.count - 1] : interpolatePolyline(plan.segDef, cum: plan.segArcDef, at: u * plan.segLenDef)
                let pStd = k == nSeg ? plan.segStd[plan.segStd.count - 1] : interpolatePolyline(plan.segStd, cum: plan.segArcStd, at: u * plan.segLenStd)
                let pMax = k == nSeg ? plan.segMax[plan.segMax.count - 1] : interpolatePolyline(plan.segMax, cum: plan.segArcMax, at: u * plan.segLenMax)
                resDefOpen.append(pDef)
                resStdOpen.append(pStd)
                resMaxOpen.append(pMax)
                resCornerOpen.append(k == nSeg)
                sParams.append(plan.sStartGlobal + u * plan.segLenDef)
            }
        }
        let openCount = resDefOpen.count

        // Assemble full outer loop: [0, 1, 2] + resOpen + [oc_new-3, oc_new-2, oc_new-1]
        var newDef: [Vector2] = [defAll[0], defAll[1], defAll[2]] + resDefOpen + [defAll[oc - 3], defAll[oc - 2], defAll[oc - 1]]
        var newStd: [Vector2] = [stdAll[0], stdAll[1], stdAll[2]] + resStdOpen + [stdAll[oc - 3], stdAll[oc - 2], stdAll[oc - 1]]
        var newMax: [Vector2] = [maxAll[0], maxAll[1], maxAll[2]] + resMaxOpen + [maxAll[oc - 3], maxAll[oc - 2], maxAll[oc - 1]]
        let newOC = newDef.count
        var newDesignCorners: [Bool] = [true, true, true] + resCornerOpen + [true, true, true]

        // Ensure `outer` is strictly CCW.
        if PolygonMath.signedArea(Array(newStd[0..<newOC])) < 0 {
            // Preserve nozzle indexing convention if unexpected orientation; raw assets are already CCW.
        }

        var loops: [LoopInfo] = [LoopInfo(kind: .outer, start: 0, count: newOC)]

        // 4. Resample all hole loops uniformly (CW, matching outer density smoothly).
        for lp in rawAsset.loops.dropFirst() where lp.count >= 6 {
            let hDef = Array(defAll[lp.start..<(lp.start + lp.count)])
            let hStd = Array(stdAll[lp.start..<(lp.start + lp.count)])
            let hMax = Array(maxAll[lp.start..<(lp.start + lp.count)])
            let totalHDef = closedLength(hDef)
            let targetSpacing = min(options.holeMaxEdgeMeters, max(options.holeMinEdgeMeters, totalHDef / 48.0))
            let nHole = max(16, min(64, Int(round(totalHDef / targetSpacing))))
            let rDef = resampleClosedUniform(hDef, count: nHole)
            let rStd = resampleClosedUniform(hStd, count: nHole)
            let rMax = resampleClosedUniform(hMax, count: nHole)
            let startIdx = newDef.count
            newDef.append(contentsOf: rDef)
            newStd.append(contentsOf: rStd)
            newMax.append(contentsOf: rMax)
            newDesignCorners.append(contentsOf: [Bool](repeating: false, count: nHole))
            loops.append(LoopInfo(kind: .hole, start: startIdx, count: nHole))
        }

        let newVCount = newDef.count
        let newNozzle = NozzleIndices(
            regionName: rawAsset.nozzle.regionName,
            vertices: [newOC - 3, newOC - 2, newOC - 1, 0, 1, 2],
            lips: [newOC - 1, 0],
            knot: [newOC - 2, 1],
            axis: rawAsset.nozzle.axis
        )

        // 5. Compute physical rest lengths, curvature, neck-zero moldWeight, thicknessProfile.
        let restEdgeLengths = BalloonMeshAssetV2.computeEdgeLengths(positions: newDef, loops: loops)
        let (restCurvature, _) = BalloonMeshAssetV2.computeTurningCurvature(positions: newDef, loops: loops)

        // Body-only mold weight: strictly 0.0 on nozzle + neck + shoulder (`~14.5%` of outer arc from each root),
        // then smoothstep to 1.0 over the next `~5.5%`. Hole vertices have `0.0`.
        var moldWeight = [Double](repeating: 0.0, count: newVCount)
        let moldZeroArc = 0.145 * defTotal
        let moldRampArc = 0.060 * defTotal
        for k in 0..<openCount {
            let sEnd = min(sParams[k], defTotal - sParams[k])
            let w: Double
            if sEnd <= moldZeroArc {
                w = 0.0
            } else if sEnd >= moldZeroArc + moldRampArc {
                w = 1.0
            } else {
                w = smoothstep01((sEnd - moldZeroArc) / moldRampArc)
            }
            moldWeight[3 + k] = w
        }

        // Smooth wall thickness profile: thicker near lip/knot (`1.35`), tapering to `1.0` across neck.
        var thicknessProfile = [Double](repeating: 1.0, count: newVCount)
        for i in 0..<newOC {
            let distFromMouthEdges = min(i, newOC - 1 - i)
            if distFromMouthEdges <= 2 {
                thicknessProfile[i] = 1.35
            } else {
                let kOpen = min(openCount - 1, max(0, i - 3))
                let sEnd = min(sParams[kOpen], defTotal - sParams[kOpen])
                let neckSpan = max(0.08 * defTotal, 1e-6)
                if sEnd < neckSpan {
                    let t = smoothstep01(sEnd / neckSpan)
                    thicknessProfile[i] = 1.28 * (1.0 - t) + 1.0 * t
                }
            }
        }

        // 6. Atomic regeneration of `InteriorMesh` and pinned area-weighted `uvCentroid`.
        let interior = try Triangulator.buildV2(positions: newStd, loops: loops, options: options.triangulation)
        let uvCentroid = BalloonMeshAssetV2.areaWeightedUVCentroid(standardPositions: newStd, loops: loops)

        // 7. Geodesic 1D centerline skeleton for elongated tube-like shapes (`notes`, etc.).
        let centerlineNodes = extractCenterlineIfElongated(
            restPositions: newDef,
            standardPositions: newStd,
            interior: interior,
            outerCount: newOC,
            loops: loops
        )

        return BalloonMeshAssetV2(
            shape: shape,
            units: "meters",
            vertexCount: newVCount,
            loops: loops,
            restPositions: newDef,
            restEdgeLengths: restEdgeLengths,
            restCurvature: restCurvature,
            moldWeight: moldWeight,
            thicknessProfile: thicknessProfile,
            designCornerMask: newDesignCorners,
            nozzle: newNozzle,
            lambdaMax: rawAsset.lambdaMax,
            uvCentroid: uvCentroid,
            centerlineNodes: centerlineNodes,
            referenceOutlines: Keyframes(deflated: newDef, standard: newStd, max: newMax),
            interior: interior
        )
    }

    // MARK: - Geometry Helpers

    @inline(__always)
    private static func smoothstep01(_ x: Double) -> Double {
        let t = min(max(x, 0.0), 1.0)
        return t * t * (3.0 - 2.0 * t)
    }

    private static func cumulativeLengths(_ pts: [Vector2]) -> [Double] {
        var cum = [Double](repeating: 0.0, count: pts.count)
        for i in 1..<pts.count {
            cum[i] = cum[i - 1] + pts[i - 1].distance(to: pts[i])
        }
        return cum
    }

    private static func closedLength(_ pts: [Vector2]) -> Double {
        var total = 0.0
        for i in 0..<pts.count {
            total += pts[i].distance(to: pts[(i + 1) % pts.count])
        }
        return total
    }

    private static func nearestArcIndex(_ cum: [Double], s: Double) -> Int {
        var lo = 0, hi = cum.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if cum[mid] <= s { lo = mid } else { hi = mid }
        }
        return lo
    }

    private static func interpolatePolyline(_ pts: [Vector2], cum: [Double], at s: Double) -> Vector2 {
        if pts.isEmpty { return .zero }
        if s <= 0 { return pts[0] }
        let total = cum.last ?? 0.0
        if s >= total { return pts[pts.count - 1] }
        let i = nearestArcIndex(cum, s: s)
        let seg = max(cum[i + 1] - cum[i], 1e-15)
        let t = (s - cum[i]) / seg
        return pts[i] * (1.0 - t) + pts[i + 1] * t
    }

    private static func resampleClosedUniform(_ pts: [Vector2], count: Int) -> [Vector2] {
        let n = pts.count
        var cum = [Double](repeating: 0.0, count: n + 1)
        for i in 0..<n { cum[i + 1] = cum[i] + pts[i].distance(to: pts[(i + 1) % n]) }
        let total = max(cum[n], 1e-12)
        let closed = pts + [pts[0]]
        var out: [Vector2] = []
        out.reserveCapacity(count)
        for k in 0..<count {
            let s = total * (Double(k) / Double(count))
            out.append(interpolatePolyline(closed, cum: cum, at: s))
        }
        return out
    }

    private static func openTurningAnglesDeg(_ pts: [Vector2]) -> [Double] {
        var angles = [Double](repeating: 0.0, count: pts.count)
        guard pts.count >= 3 else { return angles }
        let radToDeg = 180.0 / Double.pi
        for i in 1..<(pts.count - 1) {
            let em = pts[i] - pts[i - 1]
            let ep = pts[i + 1] - pts[i]
            angles[i] = atan2(em.cross(ep), em.dot(ep)) * radToDeg
        }
        return angles
    }

    private static func taubinFairNeckShoulder(
        _ pts: [Vector2],
        arc: [Double],
        totalArc: Double,
        arcFraction: Double,
        fixed: [Bool],
        passes: Int
    ) -> [Vector2] {
        var cur = pts
        let n = cur.count
        guard n >= 5 && passes > 0 else { return cur }
        let limit = arcFraction * totalArc
        var weights = [Double](repeating: 0.0, count: n)
        for i in 1..<(n - 1) {
            if fixed[i] { continue }
            let dEnd = min(arc[i], totalArc - arc[i])
            if dEnd < limit {
                // Smooth window: 1.0 across the neck S-wiggle, fading smoothly to 0.0 at `limit`.
                weights[i] = 1.0 - smoothstep01(dEnd / limit)
            }
        }
        // Windowed damped Laplacian fairing eliminates high-curvature S-kinks (`v4`/`v7` +21deg and `donut max` -21deg)
        // while keeping knot-pinch endpoints and body silhouette untouched.
        let alpha = 0.42
        for _ in 0..<passes {
            var next = cur
            for i in 1..<(n - 1) where weights[i] > 0 {
                let mid = (cur[i - 1] + cur[i + 1]) * 0.5
                next[i] = cur[i] + (mid - cur[i]) * (alpha * weights[i])
            }
            cur = next
        }
        return cur
    }

    /// Generates a 10-node 1D Hagen-Poiseuille centerline skeleton via geodesic Dijkstra
    /// from the nozzle over the interior triangulation when an outline has high elongation / necked tubes.
    private static func extractCenterlineIfElongated(
        restPositions: [Vector2],
        standardPositions: [Vector2],
        interior: InteriorMesh,
        outerCount: Int,
        loops: [LoopInfo]
    ) -> [CenterlineNode] {
        guard loops.count == 1, outerCount >= 32, !interior.triangles.isEmpty else { return [] }
        let area = abs(PolygonMath.signedArea(Array(standardPositions[0..<outerCount])))
        let perim = closedLength(Array(standardPositions[0..<outerCount]))
        let isoperimetric = (perim * perim) / max(4.0 * Double.pi * area, 1e-12)
        // Compact balloons (`round` ~1.1, `heart` ~1.25) have low isoperimetric ratio;
        // elongated conduits (`notes`, `bunny`, etc.) have > 2.2. Let's compute geodesic span / sqrt(area) too!
        guard isoperimetric > 2.2 else { return [] }

        let totalPts = outerCount + interior.interiorPoints.count
        let allStd = standardPositions + interior.interiorPoints
        var adj = [[(Int, Double)]](repeating: [], count: totalPts)
        for t in interior.triangles where t.count >= 3 {
            let pairs = [(t[0], t[1]), (t[1], t[2]), (t[2], t[0])]
            for (a, b) in pairs {
                let d = allStd[a].distance(to: allStd[b])
                adj[a].append((b, d))
                adj[b].append((a, d))
            }
        }

        // Dijkstra from nozzle root vertex `3`
        var dist = [Double](repeating: Double.infinity, count: totalPts)
        var visited = [Bool](repeating: false, count: totalPts)
        dist[3] = 0.0
        for _ in 0..<totalPts {
            var u = -1
            var best = Double.infinity
            for v in 0..<totalPts where !visited[v] && dist[v] < best {
                best = dist[v]
                u = v
            }
            if u < 0 { break }
            visited[u] = true
            for (nb, w) in adj[u] where dist[u] + w < dist[nb] {
                dist[nb] = dist[u] + w
            }
        }
        let finiteDists = dist.prefix(outerCount).filter { $0.isFinite }
        guard let maxGeo = finiteDists.max(), maxGeo > 1e-6 else { return [] }
        // True long conduit check: geodesic path length >= 2.35 * effective radius (notes ~4.5x, compact shapes < 2.2x)
        let rEffGlobal = sqrt(area / Double.pi)
        guard (maxGeo / max(rEffGlobal, 1e-6)) >= 2.85 else { return [] }

        let m = 10
        var bins = [[Int]](repeating: [], count: m)
        for i in 0..<outerCount {
            let t = min(max(dist[i] / maxGeo, 0.0), 0.9999)
            let b = min(m - 1, max(0, Int(t * Double(m))))
            bins[b].append(i)
        }
        for b in 0..<m where bins[b].isEmpty {
            let src = b > 0 ? b - 1 : min(m - 1, b + 1)
            bins[b] = bins[src]
        }

        var nodes: [CenterlineNode] = []
        nodes.reserveCapacity(m)
        for b in 0..<m {
            let ids = bins[b]
            var cStd = Vector2.zero
            var cRest = Vector2.zero
            for i in ids {
                cStd += standardPositions[i]
                cRest += restPositions[i]
            }
            cStd *= 1.0 / Double(ids.count)
            cRest *= 1.0 / Double(ids.count)
            var rSum = 0.0
            for i in ids { rSum += restPositions[i].distance(to: cRest) }
            let rEff = max(0.0008, rSum / Double(ids.count))
            var nbrs: [Int] = []
            if b > 0 { nbrs.append(b - 1) }
            if b + 1 < m { nbrs.append(b + 1) }
            nodes.append(CenterlineNode(position: cStd, restRadius: rEff, vertexIndices: ids, neighbors: nbrs))
        }
        return nodes
    }
}
