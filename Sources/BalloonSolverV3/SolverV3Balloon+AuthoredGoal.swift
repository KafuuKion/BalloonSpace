import Foundation
import simd
import BalloonCore

extension SolverV3Balloon {
    /// Computes exact authored keyframe target contour matching `refDeflated`, `refStandard`, and `refMax`.
    /// Beyond `cachedMaxMoles`, whole-balloon expansion is governed purely by `material.tensionAndSlope(lambda:)`.
    public func computeAuthoredGoal(into out: inout [SIMD2<Double>]) {
        refreshMolesCache()
        let n = vertexCount
        if out.count != n { out = [SIMD2<Double>](repeating: .zero, count: n) }

        let mEmpty = cachedEmptyMoles
        let mStd = max(cachedStdMoles, mEmpty + 1e-9)
        let mMax = max(cachedMaxMoles, mStd + 1e-9)

        let isCenterline = gas.centerline.count >= 2 && gas.nodeMoles.count == gas.centerline.count
        @inline(__always)
        func safeKey(_ v: Double, scale: Double) -> Int {
            guard v.isFinite else { return 0 }
            return Int(min(max(v * scale, -1e9), 1e9).rounded())
        }
        let neckLoadKey = safeKey(neckCompressionLoad, scale: 1000.0)
        let neckSoftKey = safeKey(neckSoftness, scale: 10.0)
        var earFreedomKey = safeKey(earCompressionLoad, scale: 1000.0)
        for (ti, tube) in tubes.enumerated() where !tube.isNeck && ti < tubeStretchFreedom.count {
            earFreedomKey = earFreedomKey &* 131 &+ safeKey(tubeStretchFreedom[ti], scale: 100.0)
        }
        if !isCenterline &&
            cachedGoalMoles == totalMoles &&
            cachedGoalScale == linearSizeScale &&
            cachedGoalSoftness == softness &&
            cachedGoalMaterial == material &&
            cachedGoalNeckLoadKey == neckLoadKey &&
            cachedGoalNeckSoftnessKey == neckSoftKey &&
            cachedGoalEarFreedomKey == earFreedomKey &&
            goalHoleAreas.count == max(0, loops.count - 1) &&
            goalOuterArea > 0.0 {
            return
        }

        let lamStd = BalloonCalibration.lambdaStd

        @inline(__always)
        func progressFromMoles(_ m: Double) -> Double {
            if m <= mStd {
                let u = min(max((m - mEmpty) / max(mStd - mEmpty, 1e-9), 0.0), 1.0)
                let lin = pow(1.0 + u * (lamStd * lamStd * lamStd - 1.0), 1.0 / 3.0)
                return min(max((lin - 1.0) / max(lamStd - 1.0, 1e-6), 0.0), 1.0)
            }
            if m <= mMax {
                let u = min(max((m - mStd) / max(mMax - mStd, 1e-9), 0.0), 1.0)
                return 1.0 + u
            }
            // Beyond MAX: return 2.0 + excess marker (actual scale solved from `materialOverMaxLinearScale`)
            return 2.0 + (m - mMax) / max(mMax - mStd, 1e-9)
        }

        var bodyScale = 1.0
        var overMaxMult = 1.0
        var overFillFront = 0.0
        if !isCenterline {
            let p = progressFromMoles(totalMoles)
            if p <= 1.0 {
                let t = p
                let om = 1.0 - t
                for i in 0..<n {
                    out[i] = refDeflated[i] * om + refStandard[i] * t
                }
            } else {
                // Over-inflation (standard -> max -> unlimited material-governed expansion):
                // up to MAX, expand standard body to refMax area while front advances 0 -> 1;
                // beyond MAX (`totalMoles > mMax`), solve exact Laplace + `LatexMaterialV3` equilibrium scale!
                let tOver = min(1.0, p - 1.0)
                let maxScale = sqrt(max(refMaxArea, 1e-6) / max(refStandardArea, 1e-6))
                overMaxMult = totalMoles > mMax ? materialOverMaxLinearScale(forMoles: totalMoles) : 1.0
                bodyScale = (1.0 + tOver * (maxScale - 1.0)) * overMaxMult
                var cStd = SIMD2<Double>.zero
                for q in refStandard { cStd += q }
                cStd /= Double(max(1, n))
                for i in 0..<n {
                    out[i] = cStd + (refStandard[i] - cStd) * bodyScale
                }
                overFillFront = min(1.0, max(0.0, tOver))
            }
        } else {
            // Elongated centerline balloon (`notes`): per-node local inflation wave + material-governed over-MAX stretch
            let m = gas.centerline.count
            var rawP = [Double](repeating: 0.0, count: m)
            var nodeOverScale = [Double](repeating: 1.0, count: m)
            for k in 0..<m {
                let vf = max(gas.restVolumeFrac[k], 1e-5)
                let nodeStd = mStd * vf
                let nodeEmpty = mEmpty * vf
                let nodeMax = mMax * vf
                let mk = gas.nodeMoles[k]
                if mk <= nodeStd {
                    let u = min(max((mk - nodeEmpty) / max(nodeStd - nodeEmpty, 1e-9), 0.0), 1.0)
                    let lin = pow(1.0 + u * (lamStd * lamStd * lamStd - 1.0), 1.0 / 3.0)
                    rawP[k] = min(max((lin - 1.0) / max(lamStd - 1.0, 1e-6), 0.0), 1.0)
                } else if mk <= nodeMax {
                    let u = min(max((mk - nodeStd) / max(nodeMax - nodeStd, 1e-9), 0.0), 1.0)
                    rawP[k] = 1.0 + u
                } else {
                    rawP[k] = 2.0
                    nodeOverScale[k] = materialOverMaxLinearScale(forMoles: mk, refMaxMoles: nodeMax)
                }
            }
            var smoothP = rawP
            var smoothOver = nodeOverScale
            if m >= 3 {
                for k in 0..<m {
                    let pl = k > 0 ? rawP[k - 1] : rawP[k]
                    let pr = k + 1 < m ? rawP[k + 1] : rawP[k]
                    smoothP[k] = 0.2 * pl + 0.6 * rawP[k] + 0.2 * pr
                    let ol = k > 0 ? nodeOverScale[k - 1] : nodeOverScale[k]
                    let orr = k + 1 < m ? nodeOverScale[k + 1] : nodeOverScale[k]
                    smoothOver[k] = 0.2 * ol + 0.6 * nodeOverScale[k] + 0.2 * orr
                }
            }
            // Smooth per-vertex progress & over-MAX scale along each loop (6 Laplacian passes) so discrete
            // centerline node boundaries (e.g. vertex 13 <-> 14 on `notes` neck) never produce a 1-vertex sawtooth!
            var vP = [Double](repeating: 0.0, count: n)
            var vOver = [Double](repeating: 1.0, count: n)
            for i in 0..<n {
                let ni = min(max(gas.vertexToNode[i], 0), m - 1)
                vP[i] = smoothP[ni]
                vOver[i] = smoothOver[ni]
            }
            var vPNext = vP
            var vOverNext = vOver
            for _ in 0..<6 {
                for lp in loops where lp.count >= 4 {
                    let s = lp.start, c = lp.count
                    for k in 0..<c {
                        let i = s + k
                        let im = s + (k - 1 + c) % c
                        let ip = s + (k + 1) % c
                        vPNext[i] = 0.25 * vP[im] + 0.50 * vP[i] + 0.25 * vP[ip]
                        vOverNext[i] = 0.25 * vOver[im] + 0.50 * vOver[i] + 0.25 * vOver[ip]
                    }
                }
                swap(&vP, &vPNext)
                swap(&vOver, &vOverNext)
            }
            for i in 0..<n {
                let p = vP[i]
                if p <= 1.0 {
                    out[i] = refDeflated[i] * (1.0 - p) + refStandard[i] * p
                } else {
                    let t = min(1.0, p - 1.0)
                    let basePt = refStandard[i] * (1.0 - t) + refMax[i] * t
                    out[i] = basePt * vOver[i]
                }
            }
        }

        // Update equilibrium goal loop areas BEFORE applying neck elongation so displaced gas volume
        // flows naturally from the squeezed body into the elongating neck instead of inflating total area.
        var oA = 0.0
        var hSum = 0.0
        if goalHoleAreas.count != max(0, loops.count - 1) {
            goalHoleAreas = [Double](repeating: 0.0, count: max(0, loops.count - 1))
        }
        for (lIdx, lp) in loops.enumerated() where lp.count >= 3 {
            var a2 = 0.0
            for k in 0..<lp.count {
                let p = out[lp.start + k]
                let q = out[lp.start + (k + 1) % lp.count]
                a2 += p.x * q.y - q.x * p.y
            }
            if lIdx == 0 {
                oA = max(0.5 * a2, 1e-6)
            } else {
                let ha = max(-0.5 * a2, 1e-8)
                goalHoleAreas[lIdx - 1] = ha
                hSum += ha
            }
        }
        goalOuterArea = oA
        goalNetArea = max(oA - hSum, 1e-6)

        // Apply unified consuming-front hemispherical propagating neck bulge driven by combined
        // cavity pressure (over-inflation + squeeze compression):
        // - Uninflated straight neck length stays physical (never bloated by bodyScale or pushed ahead by pow(0.78)),
        //   and strictly shrinks `tailRem = (1 - front) * L_neck_phys` as the rounded dome consumes it toward the knot.
        // - Exact 1-pass spatially-varying 2D arc-length Gaussian fairing rounds the concave body-to-neck saddle
        //   with ZERO boxy shoulder step, ZERO cone, and ZERO off-axis skew (straight-neck centerline `ntMid -> km`).
        // - Beyond `front == 1.0` (`rawSqueezeDrive > 1.0`), axial elongation continues uncapped via `material.tensionAndSlope`.
        let softNorm = min(max(neckSoftness, 0.0), 100.0) / 100.0
        // Subtract the 0.09 deadzone smoothly so `squeezeDrive` starts at EXACTLY 0.0 (zero jump on initial squeeze!)
        let effLoad = (softness > 0.0 && neckSoftness > 0.0) ? max(0.0, neckCompressionLoad - 0.09) : 0.0
        let squeezeActive = effLoad > 1e-4
        let squeezeDrive = effLoad * (0.38 + 1.22 * pow(softNorm, 1.05))
        let rawSqueezeDrive = max(0.0, squeezeDrive * 0.82)
        let squeezeFront = min(1.0, rawSqueezeDrive)
        let front = min(1.0, max(0.0, overFillFront + squeezeFront))
        if front > 0.005 && softness > 0.0 && (overFillFront > 0.005 || squeezeActive),
           let outer = loops.first, outer.count >= 24,
           neckAnchorJ > neckShoulderJ && neckAnchorJ >= 10 {
            @inline(__always)
            func sm(_ x: Double) -> Double {
                let t = min(max(x, 0.0), 1.0)
                return t * t * (3.0 - 2.0 * t)
            }
            @inline(__always)
            func frontShapeFn(_ f: Double) -> Double {
                0.24 * f + 0.76 * f * f * (2.0 - f)
            }

            let amp = overFillFront > 0.005 ? sm(front / 0.06) : sm(front / 0.08)
            if amp > 1e-4 {
                let s = outer.start, c = outer.count
                let jAnc = min(neckAnchorJ, c / 3)
                let jNt = max(4, min(neckTopJ > 0 ? neckTopJ : min(14, jAnc - 3), jAnc - 2))
                let effScale = linearSizeScale * bodyScale

                // Anchor axis on the straight-neck centerline (`ntMid -> km`) so asymmetric shapes
                // (`rabbit-cookie`, `treble`) stay dead-straight with zero tilt on over-inflation!
                let am = 0.5 * (out[s + jAnc] + out[s + c - 1 - jAnc])
                let ntMid = 0.5 * (out[s + jNt] + out[s + c - 1 - jNt])
                let km = 0.5 * (out[s + 1] + out[s + c - 2])
                let axRaw = km - ntMid
                let axLen = simd_length(axRaw)
                let ax = axLen > 1e-6 ? (axRaw / axLen) : unscaledNeckAxis
                let pp = SIMD2<Double>(-ax.y, ax.x)
                let amProj = simd_dot(am - ntMid, ax)
                let orig = ntMid + amProj * ax

                let countJ = jAnc - 1 // j = jAnc down to 2 (indices 0 ..< countJ)
                var aMid = [Double](repeating: 0.0, count: countJ)
                for idxJ in 0..<countJ {
                    let j = jAnc - idxJ
                    let pL = out[s + j], pR = out[s + c - 1 - j]
                    aMid[idxJ] = 0.5 * (simd_dot(pL - orig, ax) + simd_dot(pR - orig, ax))
                }
                let L0 = aMid[countJ - 1] // axial station of j=2 (knot throat)
                let aNeckTop = aMid[jAnc - jNt]
                let midJ2Old = 0.5 * (out[s + 2] + out[s + c - 3])

                // Uninflated straight neck stays at physical length (never bloated by `bodyScale`) and is strictly consumed!
                let bodyScaleSafe = max(bodyScale, 1.0)
                let LNeckPhys = max(0.016 * linearSizeScale, (L0 - aNeckTop) / bodyScaleSafe)
                let tailRem = (1.0 - front) * LNeckPhys
                let consumed = front * LNeckPhys

                // Strictly C^1 continuous elongation AND widening in BOTH over-MAX gas pressure and deep squeeze:
                // - Up to `front == 1.0`, exact approved consuming-front profile (zero jump at MAX squeeze onset).
                // - Beyond `front == 1.0` (either `totalMoles > mMax` OR `overFillFront + rawSqueezeDrive > 1.0`),
                //   compute exact same-material stretch ratio `neckPostStretch >= 1.0` from `LatexMaterialV3`:
                //   both neck length AND neck width keep expanding smoothly with zero artificial hard ceiling!
                let fullExtOver = max(0.036 * effScale, unscaledMaxExtraNeckLen * 1.15 * effScale)
                let fullExtSqueeze = (0.016 + 0.050 * pow(softNorm, 1.05)) * linearSizeScale
                let tScaleMat = effectiveTensionScale()
                let overMaxPRatio: Double
                if overMaxMult > 1.0001 {
                    let lamMaxRef = material.lambdaMax * 0.985
                    let tAtMax = max(material.tensionAndSlope(lambda: lamMaxRef, tensionScale: tScaleMat).tension, 1e-3)
                    let tAtOver = material.tensionAndSlope(lambda: lamMaxRef * overMaxMult, tensionScale: tScaleMat).tension
                    let rawOverP = max(1.0, (tAtOver / overMaxMult) / tAtMax)
                    overMaxPRatio = 1.0 + 0.55 * (rawOverP - 1.0)
                } else {
                    overMaxPRatio = 1.0
                }
                let excessSqueeze = squeezeActive ? max(0.0, (overFillFront + rawSqueezeDrive) - 1.0) : 0.0
                // C^1 smooth onset (`u^2 / (3.30 + u)` has zero slope at `u = 0`, linear for large `u`) guarantees
                // zero discontinuous jump on initial MAX squeeze while continuing strongly uncapped under deep crush!
                let smoothExcessSq = (excessSqueeze * excessSqueeze) / (3.30 + excessSqueeze)
                let squeezePRatio = 1.0 + smoothExcessSq * (1.15 + 2.75 * pow(softNorm, 1.05))
                let combinedPRatio = overMaxPRatio * squeezePRatio
                let neckPostStretch = combinedPRatio > 1.0001
                    ? materialNeckPostFrontStretchRatio(pressureRatio: combinedPRatio)
                    : 1.0
                let extOverPart = fullExtOver * frontShapeFn(overFillFront)
                let squeezeWeight = 1.0 - 0.86 * sm(overFillFront / 0.50)
                let extSqueezePart = fullExtSqueeze * squeezeWeight * frontShapeFn(squeezeFront)
                var extConsumed = extOverPart + extSqueezePart
                if neckPostStretch > 1.0 {
                    // Balanced plump same-material stretch: prioritize radial widening (1.60) over axial elongation (1.20)
                    let inflatedLenBase = max(LNeckPhys + fullExtOver, LNeckPhys + fullExtSqueeze)
                    extConsumed += inflatedLenBase * 1.20 * (neckPostStretch - 1.0)
                }
                let Ltot = aNeckTop + consumed + extConsumed + tailRem
                let xFc = Ltot - tailRem
                // Same-material radial expansion (no artificial width cap): widens generously alongside elongation
                let tubeWidthGrow = 1.0 + 1.60 * (neckPostStretch - 1.0)

                var aStd = [Double](repeating: 0.0, count: countJ)
                var rStd = [Double](repeating: 0.0, count: countJ)
                var sStd = [Double](repeating: 0.0, count: countJ)
                var rawCurve = [(x: Double, r: Double)]()
                var baseCurve = [(x: Double, r: Double)]()
                var curve = [(x: Double, r: Double)]()
                var sRaw = [Double]()
                var sCur = [Double]()
                rawCurve.reserveCapacity(96)
                baseCurve.reserveCapacity(80)
                curve.reserveCapacity(80)
                sRaw.reserveCapacity(96)
                sCur.reserveCapacity(80)

                // Compute symmetric shared neck barrel / cap / fillet parameters ONCE from both flanks so
                // asymmetric bodies (`rabbit-cookie`, `treble`) NEVER produce a lopsided or skewed inflated neck!
                let r0L = abs(simd_dot(out[s + jAnc] - orig, pp))
                let r0R = abs(simd_dot(out[s + c - 1 - jAnc] - orig, pp))
                let r0Sym = 0.5 * (r0L + r0R)
                let rTieL = abs(simd_dot(out[s + 2] - orig, pp)) / bodyScaleSafe
                let rTieR = abs(simd_dot(out[s + c - 3] - orig, pp)) / bodyScaleSafe
                let rTieSym = 0.5 * (rTieL + rTieR)
                let rStrL = abs(simd_dot(out[s + jNt] - orig, pp)) / bodyScaleSafe
                let rStrR = abs(simd_dot(out[s + c - 1 - jNt] - orig, pp)) / bodyScaleSafe
                let rStraightSym = max(rTieSym * 1.25, 0.5 * (rStrL + rStrR))

                let rNeckBase = min(r0Sym * 0.42, max(0.027 * effScale, r0Sym * 0.31))
                let rNeck = rNeckBase * tubeWidthGrow
                let swellU = sm(front / 0.62)
                // No artificial `0.85 * r0Sym` width cap: neck radius continues expanding governed by `LatexMaterialV3`!
                let rCap = rStraightSym + (rNeck - rStraightSym) * (0.14 + 0.86 * pow(swellU, 0.78))
                let knotArrive = sm((front - 0.75) / 0.25)
                let rMeet = rStraightSym * (1.0 - knotArrive) + rTieSym * knotArrive
                let dh = max(0.001, rCap - rMeet)
                let rFilletBase = max(0.011 * effScale, max(rCap * 0.56, dh * 0.85))
                let rFilletAtKnot = max(0.0095 * effScale, rCap * 0.26)
                let arriveU = sm((front - 0.60) / 0.40)
                let rFillet = rFilletBase * (1.0 - arriveU) + rFilletAtKnot * arriveU

                let D = rCap + rFillet
                let rFc = min(D * 0.96, rMeet + rFillet)
                let dxCf = sqrt(max(1e-9, D * D - rFc * rFc))
                let sinPhi = dxCf / D
                let cosPhi = rFc / D
                let phiTan = atan2(dxCf, rFc)
                let xC = xFc - dxCf
                let xTan = xC + rCap * sinPhi

                for sideIdx in 0..<2 {
                    @inline(__always)
                    func vertIdx(_ j: Int) -> Int { sideIdx == 0 ? (s + j) : (s + (c - 1 - j)) }

                    var signSide = 1.0
                    for idxJ in 0..<countJ {
                        let p = out[vertIdx(jAnc - idxJ)]
                        let rel = p - orig
                        aStd[idxJ] = simd_dot(rel, ax)
                        let proj = simd_dot(rel, pp)
                        rStd[idxJ] = abs(proj)
                        if idxJ == 0 { signSide = proj >= 0.0 ? 1.0 : -1.0 }
                    }
                    let r0 = rStd[0]
                    let rTie = rTieSym
                    let rStraight = rStraightSym

                    func lookupBodyR(_ aVal: Double) -> Double {
                        if aVal <= aStd[0] { return rStd[0] }
                        if aVal >= aNeckTop { return rStraight }
                        for k in 0..<(countJ - 1) {
                            if aStd[k] <= aVal && aVal <= aStd[k + 1] {
                                let u = (aVal - aStd[k]) / max(1e-9, aStd[k + 1] - aStd[k])
                                return rStd[k] * (1.0 - u) + rStd[k + 1] * u
                            }
                        }
                        return rStraight
                    }

                    @inline(__always)
                    func rFrontFn(_ x: Double) -> Double {
                        if x <= xC {
                            return rCap
                        } else if x <= xTan {
                            let u = min(1.0, max(0.0, (x - xC) / max(1e-9, rCap)))
                            return rCap * sqrt(max(0.0, 1.0 - u * u))
                        } else if x <= xFc {
                            let dx = xFc - x
                            return rFc - sqrt(max(0.0, rFillet * rFillet - dx * dx))
                        } else {
                            let distFromTie = max(0.0, Ltot - x)
                            let knotTaperSpan = max(0.007 * linearSizeScale, min(0.010 * linearSizeScale, tailRem))
                            if distFromTie < knotTaperSpan {
                                let u = sm(distFromTie / max(1e-9, knotTaperSpan))
                                return rTie + (rMeet - rTie) * u
                            }
                            return rMeet
                        }
                    }

                    // 1. Sample exact geometric union `max(rs, rf)` densely with angular focus on cap & tangent fillet
                    var xsRaw: [Double] = []
                    xsRaw.reserveCapacity(96)
                    let xCapStart = max(aStd[0], xC)
                    if xCapStart > aStd[0] + 1e-4 {
                        let n1 = 24
                        for i in 0..<n1 {
                            xsRaw.append(aStd[0] + (xCapStart - aStd[0]) * (Double(i) / Double(n1)))
                        }
                    }
                    let n2 = 26
                    for i in 0..<n2 {
                        let ph = phiTan * (Double(i) / Double(n2))
                        let xx = xC + rCap * sin(ph)
                        if xx >= aStd[0] && xx <= Ltot { xsRaw.append(xx) }
                    }
                    let th0 = atan2(-cosPhi, -sinPhi)
                    let th1 = -0.5 * Double.pi
                    let n3 = 18
                    for i in 0...n3 {
                        let th = th0 + (th1 - th0) * (Double(i) / Double(n3))
                        let xx = xFc + rFillet * cos(th)
                        if xx >= aStd[0] && xx <= Ltot { xsRaw.append(xx) }
                    }
                    if xFc < Ltot - 1e-4 {
                        let n4 = 16
                        for i in 1...n4 {
                            xsRaw.append(xFc + (Ltot - xFc) * (Double(i) / Double(n4)))
                        }
                    }
                    xsRaw.sort()

                    rawCurve.removeAll(keepingCapacity: true)
                    var lastX = aStd[0]
                    rawCurve.append((x: aStd[0], r: r0))
                    for xx in xsRaw where xx > lastX + 1e-5 && xx < Ltot - 1e-5 {
                        lastX = xx
                        rawCurve.append((x: xx, r: max(lookupBodyR(xx), rFrontFn(xx))))
                    }
                    rawCurve.append((x: Ltot, r: rTie))
                    // Enforce monotone non-increasing r along the front cap & tail (`x >= xC`); when `rCap <= r0`
                    // enforce across the entire curve, and when extreme same-material expansion swells `rCap > r0`
                    // allow the neck barrel to expand smoothly above `r0` without artificial clipping!
                    let monoStartX = rCap > r0 + 1e-5 ? xC : -Double.infinity
                    for i in 1..<rawCurve.count {
                        if rawCurve[i].x >= monoStartX && rawCurve[i].r > rawCurve[i - 1].r {
                            rawCurve[i].r = rawCurve[i - 1].r
                        }
                    }

                    // 2. Uniform 2D arc-length resample (M = 80) for isotropic 2D shoulder fairing
                    sRaw.removeAll(keepingCapacity: true)
                    sRaw.append(0.0)
                    for i in 1..<rawCurve.count {
                        let dx = rawCurve[i].x - rawCurve[i - 1].x
                        let dr = rawCurve[i].r - rawCurve[i - 1].r
                        sRaw.append(sRaw[i - 1] + sqrt(dx * dx + dr * dr))
                    }
                    let sTot = max(1e-9, sRaw[sRaw.count - 1])
                    let M = 80
                    baseCurve.removeAll(keepingCapacity: true)
                    var rIdx = 0
                    for i in 0..<M {
                        let ts = sTot * (Double(i) / Double(M - 1))
                        while rIdx + 1 < sRaw.count - 1 && sRaw[rIdx + 1] < ts { rIdx += 1 }
                        let u = (ts - sRaw[rIdx]) / max(1e-9, sRaw[rIdx + 1] - sRaw[rIdx])
                        baseCurve.append((
                            x: rawCurve[rIdx].x * (1.0 - u) + rawCurve[rIdx + 1].x * u,
                            r: rawCurve[rIdx].r * (1.0 - u) + rawCurve[rIdx + 1].r * u
                        ))
                    }

                    // 3. Exact 1-pass spatially-varying Gaussian convolution in 2D arc length `(x(s), r(s))`:
                    //    Bends BOTH `x` and `r` equally into a sweeping C^∞ concave shoulder saddle even on steep
                    //    flat-bottomed shapes (`donut`, `bunny`, `rabbit-cookie`) with ZERO boxy outward shelf!
                    var sSaddle = sTot * 0.35
                    var bestDiff = Double.infinity
                    let ds = sTot / Double(M - 1)
                    for i in 1..<(M - 1) {
                        let xx = baseCurve[i].x
                        if xx > xTan { break }
                        let diff = abs(lookupBodyR(xx) - rFrontFn(xx))
                        if diff < bestDiff {
                            bestDiff = diff
                            sSaddle = Double(i) * ds
                        }
                    }
                    let sigmaShoulder = (0.0055 + 0.0155 * sm(front / 0.72)) * effScale
                    let sigmaCapPolish = 0.0028 * effScale
                    let sadSpan = max(0.028 * effScale, sigmaShoulder * 1.9)

                    curve = baseCurve
                    for i in 1..<(M - 1) {
                        let si = Double(i) * ds
                        let xi = baseCurve[i].x
                        let wAnc = sm(si / max(0.014 * effScale, sSaddle * 0.72))
                        let wCap = 1.0 - sm((xi - (xC - 0.15 * rCap)) / max(0.014 * effScale, 0.55 * rCap))
                        let dSad = (si - sSaddle) / sadSpan
                        let wSad = exp(-0.5 * dSad * dSad)
                        let wKnot = sm((sTot - si) / max(0.006 * effScale, 0.008 * linearSizeScale))
                        let sig = max(sigmaCapPolish * wAnc * wKnot, sigmaShoulder * wAnc * wCap * wSad)
                        let safeSig = min(sig, min(si, sTot - si) * 0.48)
                        if safeSig < ds * 0.25 { continue }
                        let halfWin = min(M - 1, max(1, Int(ceil(2.6 * safeSig / ds))))
                        let inv2s2 = 0.5 / (safeSig * safeSig)
                        var sumW = 0.0, sumX = 0.0, sumR = 0.0
                        let j0 = max(0, i - halfWin)
                        let j1 = min(M - 1, i + halfWin)
                        for j in j0...j1 {
                            let d = Double(j - i) * ds
                            let w = exp(-d * d * inv2s2)
                            sumW += w
                            sumX += w * baseCurve[j].x
                            sumR += w * baseCurve[j].r
                        }
                        curve[i] = (x: sumX / sumW, r: sumR / sumW)
                    }
                    // Ironclad monotone non-decreasing x (zero foldback) and monotone non-increasing r past cap apex
                    for i in 1..<M {
                        if curve[i].x >= monoStartX && curve[i].r > curve[i - 1].r {
                            curve[i].r = curve[i - 1].r
                        }
                        if curve[i].x < curve[i - 1].x { curve[i].x = curve[i - 1].x }
                    }

                    // 4. Smooth single-segment arc-length resampling onto j = jAnc .. 2
                    sStd[0] = 0.0
                    for i in 1..<countJ {
                        let dx = aStd[i] - aStd[i - 1], dr = rStd[i] - rStd[i - 1]
                        sStd[i] = sStd[i - 1] + sqrt(dx * dx + dr * dr)
                    }
                    sCur.removeAll(keepingCapacity: true)
                    sCur.append(0.0)
                    for i in 1..<curve.count {
                        let dx = curve[i].x - curve[i - 1].x, dr = curve[i].r - curve[i - 1].r
                        sCur.append(sCur[i - 1] + sqrt(dx * dx + dr * dr))
                    }
                    let sStdTot = max(1e-9, sStd[countJ - 1])
                    let sCurTot = max(1e-9, sCur[sCur.count - 1])
                    let uniBlend = 0.30 * sm(front / 0.35)
                    let invNm1 = 1.0 / Double(max(1, countJ - 1))

                    var ci = 0
                    for idxJ in 0..<countJ {
                        let j = jAnc - idxJ
                        let fStd = sStd[idxJ] / sStdTot
                        let fUni = Double(idxJ) * invNm1
                        let frac = fStd * (1.0 - uniBlend) + fUni * uniBlend
                        let targetS = frac * sCurTot
                        while ci + 1 < sCur.count - 1 && sCur[ci + 1] < targetS {
                            ci += 1
                        }
                        let u = (targetS - sCur[ci]) / max(1e-9, sCur[ci + 1] - sCur[ci])
                        let cx = curve[ci].x * (1.0 - u) + curve[ci + 1].x * u
                        let cr = curve[ci].r * (1.0 - u) + curve[ci + 1].r * u
                        let fx = aStd[idxJ] * (1.0 - amp) + cx * amp
                        let fr = rStd[idxJ] * (1.0 - amp) + cr * amp
                        out[vertIdx(j)] = orig + fx * ax + (fr * signSide) * pp
                    }
                }

                // Rigid 6-vertex knot sits cleanly below the updated j=2 throat midpoint at physical size (zero bloat)
                let midJ2New = 0.5 * (out[s + 2] + out[s + c - 3])
                let knotScaleFix = 1.0 / bodyScaleSafe
                for k in [0, 1, c - 2, c - 1] {
                    let rel = (out[s + k] - midJ2Old) * knotScaleFix
                    let tgt = midJ2New + rel
                    out[s + k] = out[s + k] * (1.0 - amp) + tgt * amp
                }

                // When gas exceeds `mMax` (over-MAX inflation, NOT squeeze), include the extra over-MAX neck
                // cross-sectional area in `goalOuterArea` so `projectGasArea` lets BOTH body and neck expand together!
                if overMaxPRatio > 1.0001 {
                    var postOuterA2 = 0.0
                    for k in 0..<c {
                        let p = out[s + k]
                        let q = out[s + (k + 1) % c]
                        postOuterA2 += p.x * q.y - q.x * p.y
                    }
                    let postOuterA = max(0.5 * postOuterA2, 1e-6)
                    // Scale extra neck area smoothly by `overMaxPRatio` contribution only (zero area creation from squeeze!)
                    let overFrac = (overMaxPRatio - 1.0) / max(combinedPRatio - 1.0, 1e-6)
                    let extraA = max(0.0, postOuterA - goalOuterArea) * min(1.0, max(0.0, overFrac))
                    goalOuterArea += extraA
                    goalNetArea = max(goalOuterArea - goalHoleAreas.reduce(0.0, +), 1e-6)
                }
            }
        }

        // Apply same-material uncapped stretch to non-neck tubular protrusions (`bunny` & `rabbit-cookie` ears,
        // and any custom SVG limbs) under body squeeze compression and/or over-MAX gas pressure:
        // uses the exact same `LatexMaterialV3` stretch solver `materialNeckPostFrontStretchRatio`, zero hard cap,
        // C^1 smooth onset from `effLoad = 0`, and preserves root-cleft spacing to prevent ear-vs-ear self-crossing.
        if softness > 0.0, let outer = loops.first, outer.count >= 24 {
            let hasNonNeckTube = tubes.contains { !$0.isNeck }
            if hasNonNeckTube {
                let earEffLoad = max(0.0, earCompressionLoad - 0.09)
                let tScaleEar = effectiveTensionScale()
                let earOverMaxPRatio: Double
                if overMaxMult > 1.0001 {
                    let lamMaxRef = material.lambdaMax * 0.985
                    let tAtMax = max(material.tensionAndSlope(lambda: lamMaxRef, tensionScale: tScaleEar).tension, 1e-3)
                    let tAtOver = material.tensionAndSlope(lambda: lamMaxRef * overMaxMult, tensionScale: tScaleEar).tension
                    let rawOverP = max(1.0, (tAtOver / overMaxMult) / tAtMax)
                    earOverMaxPRatio = 1.0 + 0.55 * (rawOverP - 1.0)
                } else {
                    earOverMaxPRatio = 1.0
                }
                let earSq = earEffLoad * 1.25
                let smoothEarSq = (earSq * earSq) / (0.65 + earSq)
                let earSqueezePRatio = 1.0 + smoothEarSq * 1.65
                let earCombinedPRatio = earOverMaxPRatio * earSqueezePRatio
                if earCombinedPRatio > 1.0001 {
                    let earStretch = materialNeckPostFrontStretchRatio(pressureRatio: earCombinedPRatio)
                    let earExcess = max(0.0, earStretch - 1.0)
                    if earExcess > 1e-4 {
                        @inline(__always)
                        func smEar(_ x: Double) -> Double {
                            let t = min(max(x, 0.0), 1.0)
                            return t * t * (3.0 - 2.0 * t)
                        }
                        let preEarOuterA = goalOuterArea
                        let overOnlyStretch = earOverMaxPRatio > 1.0001
                            ? materialNeckPostFrontStretchRatio(pressureRatio: earOverMaxPRatio)
                            : 1.0
                        let overOnlyExcess = max(0.0, overOnlyStretch - 1.0)
                        for (ti, tube) in tubes.enumerated() where !tube.isNeck {
                            let freedom = ti < tubeStretchFreedom.count ? tubeStretchFreedom[ti] : 1.0
                            let localEarExcess = overOnlyExcess + max(0.0, earExcess - overOnlyExcess) * freedom
                            guard localEarExcess > 1e-4 else { continue }
                            let baseMid = 0.5 * (out[tube.baseLeft] + out[tube.baseRight])
                            let tipMid = 0.5 * (out[tube.tipVertex] + out[tube.tipCompanion])
                            let rawAx = tipMid - baseMid
                            let axLen = simd_length(rawAx)
                            guard axLen > 1e-6 else { continue }
                            let ax = rawAx / axLen
                            let pp = SIMD2<Double>(-ax.y, ax.x)
                            let axScale = 1.0 + 0.72 * localEarExcess
                            let radGrowMax = 0.88 * localEarExcess
                            for (idxV, vi) in tube.allVertices.enumerated() {
                                let aw = idxV < tube.vertexAxialWeight.count ? tube.vertexAxialWeight[idxV] : 1.0
                                guard aw > 1e-4 else { continue }
                                let rel = out[vi] - baseMid
                                let aCoord = simd_dot(rel, ax)
                                let rCoord = simd_dot(rel, pp)
                                // Elongate smoothly along ear axis and plump generously radially away from the
                                // ear-root cleft so ears swell plump & wide without ear-vs-ear crossing.
                                let aNew = aCoord > 0.0 ? (aCoord * (1.0 + (axScale - 1.0) * smEar(aw / 0.22))) : aCoord
                                let rNew = rCoord * (1.0 + radGrowMax * smEar((aw - 0.06) / 0.30))
                                out[vi] = baseMid + aNew * ax + rNew * pp
                            }
                        }
                        if earOverMaxPRatio > 1.0001 {
                            let s = outer.start, c = outer.count
                            var postEarA2 = 0.0
                            for k in 0..<c {
                                let p = out[s + k]
                                let q = out[s + (k + 1) % c]
                                postEarA2 += p.x * q.y - q.x * p.y
                            }
                            let postEarA = max(0.5 * postEarA2, 1e-6)
                            let overFrac = (earOverMaxPRatio - 1.0) / max(earCombinedPRatio - 1.0, 1e-6)
                            let extraEarA = max(0.0, postEarA - preEarOuterA) * min(1.0, max(0.0, overFrac))
                            goalOuterArea += extraEarA
                            goalNetArea = max(goalOuterArea - goalHoleAreas.reduce(0.0, +), 1e-6)
                        }
                    }
                }
            }
        }

        if !isCenterline {
            cachedGoalMoles = totalMoles
            cachedGoalScale = linearSizeScale
            cachedGoalSoftness = softness
            cachedGoalMaterial = material
            cachedGoalNeckLoadKey = neckLoadKey
            cachedGoalNeckSoftnessKey = neckSoftKey
            cachedGoalEarFreedomKey = earFreedomKey
        }
    }

    /// Current physical neck length from tied knot midpoint relative to fixed body anchor (meters).
    public func currentNeckLength() -> Double {
        guard let outer = loops.first, outer.count >= 24 else { return 0.0 }
        let s = outer.start, c = outer.count
        let knotMid = 0.5 * (positions[s + 1] + positions[s + c - 2])
        if neckAnchorJ > neckShoulderJ && neckAnchorJ < c / 2 {
            let ancMid = 0.5 * (positions[s + neckAnchorJ] + positions[s + c - 1 - neckAnchorJ])
            return max(0.0, simd_length(knotMid - ancMid) - unscaledAnchorToShoulderLen * linearSizeScale)
        }
        let shMid = 0.5 * (positions[neckShoulderPair.a] + positions[neckShoulderPair.b])
        return simd_length(knotMid - shMid)
    }

    /// Current compact knot lip width between vertices 0 and c-1 (meters).
    public func currentKnotLipWidth() -> Double {
        guard let outer = loops.first, outer.count >= 8 else { return 0.0 }
        return simd_length(positions[outer.start] - positions[outer.start + outer.count - 1])
    }

}
