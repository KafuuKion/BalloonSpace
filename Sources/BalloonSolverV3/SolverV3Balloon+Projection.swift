import Foundation
import simd
import BalloonCore

extension SolverV3Balloon {
    /// Exact co-rotational rigid pose fit from `qGoal` to `positions` and zero-rigid-bias shape matching.
    public func projectShapeMatching(subDt: Double) {
        let n = vertexCount
        computeAuthoredGoal(into: &qGoal)

        // Weighted 2D Procrustes rigid fit (c0 -> c, angle theta) using geometric `baseMasses`
        // so the reference outline stays centered on the silhouette even when water shifts 96% of inertial mass downward.
        var wGeoSum = 0.0
        var c0 = SIMD2<Double>.zero
        var c = SIMD2<Double>.zero
        for i in 0..<n {
            let wi = baseMasses[i]
            wGeoSum += wi
            c0 += wi * qGoal[i]
            c += wi * positions[i]
        }
        guard wGeoSum > 1e-12 else { return }
        c0 /= wGeoSum
        c /= wGeoSum

        var crossSum = 0.0
        var dotSum = 0.0
        for i in 0..<n {
            let wi = baseMasses[i]
            let p0 = qGoal[i] - c0
            let p1 = positions[i] - c
            crossSum += wi * (p0.x * p1.y - p0.y * p1.x)
            dotSum += wi * (p0.x * p1.x + p0.y * p1.y)
        }
        let theta = atan2(crossSum, dotSum)
        lastFitAngle = theta
        let cs = cos(theta), sn = sin(theta)

        var maxDevSq = 0.0
        for i in 0..<n {
            let p0 = qGoal[i] - c0
            let target = SIMD2<Double>(cs * p0.x - sn * p0.y + c.x, sn * p0.x + cs * p0.y + c.y)
            lastFittedGoal[i] = target
            let d = positions[i] - target
            let d2 = d.x * d.x + d.y * d.y
            if d2 > maxDevSq { maxDevSq = d2 }
        }
        lastMaxShapeDeviation = sqrt(maxDevSq)

        // Frozen shape mode (`softness == 0`): exact rigid outline preserved
        if softness <= 0.0 {
            positions = lastFittedGoal
            return
        }

        let tScale = effectiveTensionScale()
        let refMat = material.tensionAndSlope(lambda: BalloonCalibration.lambdaStd, tensionScale: tScale)
        let meanLam = sqrt(max(lastArea, restNetArea) / max(restNetArea, 1e-6)) * (BalloonCalibration.lambdaStd / max(sqrt(max(refStandardArea, restNetArea) / max(restNetArea, 1e-6)), 1.0))
        let curMat = material.tensionAndSlope(lambda: meanLam, tensionScale: tScale)
        let matKMean = min(10.0, max(0.65, max(curMat.slope / max(refMat.slope, 1.0), 0.6 * curMat.tension / max(refMat.tension, 1.0))))
        let rate = min(4.2, max(0.18, pow(tScale, 0.42) * pow(matKMean, 0.26)))
        let tau = 0.075 / rate
        let betaBase = 1.0 - exp(-subDt / tau)

        // Precompute live world axis for each detected tubular protrusion (neck + ears/limbs).
        // For the neck (`tube.isNeck`), use the rigid Procrustes-fitted body neck axis so sideways compression
        // pushing one shoulder down never creates a positive-feedback banana-curl bend on the unpressed neck!
        let overFillExcess = max(0.0, (totalMoles - cachedStdMoles) / max(cachedMaxMoles - cachedStdMoles, 1e-9))
        let overFillU = min(1.0, max(0.0, (overFillExcess - 0.15) / 0.35))
        let overFillGate = overFillU * overFillU * (3.0 - 2.0 * overFillU)
        let ultraSoftAtten = 1.0 - 0.55 * min(1.0, max(0.0, (softness - 80.0) / 20.0))
        let fittedNeckAxis = SIMD2<Double>(
            cs * unscaledNeckAxis.x - sn * unscaledNeckAxis.y,
            sn * unscaledNeckAxis.x + cs * unscaledNeckAxis.y
        )
        var tubeAxes = [SIMD2<Double>](repeating: .zero, count: tubes.count)
        if !tubes.isEmpty {
            for (ti, tube) in tubes.enumerated() {
                if tube.isNeck && neckSoftness <= 0.0 { continue }
                let baseMid = 0.5 * (positions[tube.baseLeft] + positions[tube.baseRight])
                let tipMid = 0.5 * (positions[tube.tipVertex] + positions[tube.tipCompanion])
                let raw = tipMid - baseMid
                let l = simd_length(raw)
                if tube.isNeck && overFillGate > 0.01 {
                    let liveAx = l > 1e-5 ? (raw / l) : fittedNeckAxis
                    let mixRaw = liveAx * (1.0 - overFillGate) + fittedNeckAxis * overFillGate
                    let ml = simd_length(mixRaw)
                    tubeAxes[ti] = ml > 1e-5 ? (mixRaw / ml) : fittedNeckAxis
                } else if l > 1e-5 {
                    tubeAxes[ti] = raw / l
                }
            }
        }

        // Water balloon compliance softening allows natural downward pear sag under pin
        let hasWater = waterArea > 1e-9
        let wetScale = hasWater ? 0.55 : 1.0

        // Use true inertial `masses` when projecting out rigid translation and rotation so momentum is strictly conserved
        var wMassSum = 0.0
        var cMass = SIMD2<Double>.zero
        var dispMean = SIMD2<Double>.zero
        for i in 0..<n {
            let localBeta = betaBase * wetScale
            var d = (lastFittedGoal[i] - positions[i]) * localBeta
            // Tube alignment & synchronized retraction (neck + ears/limbs):
            // - Unblocked pressurized necks keep firm transverse alignment toward the rigid fitted neck axis so
            //   sideways body compression never kinks or bends the unpressed MAX neck into an upward hook.
            // - Never suppress axial retraction (`dAx < 0`) relative to radial thinning: `computeAuthoredGoal`
            //   already drives uncapped same-material tube stretch, and suppressing axial pull-back previously
            //   caused the neck to thin out radially BEFORE shortening axially on window withdrawal!
            // - When a stretched tube is actively retracting (`dAx < 0`), gently prioritize axial shortening
            //   over radial collapse so the retracting neck stays plump and proportional until it shrinks back.
            let ti = vertexTubeIndex[i]
            if ti >= 0 {
                let aw = vertexTubeAxialWeight[i]
                if aw > 0.02 {
                    let ax = tubeAxes[ti]
                    let dAx = simd_dot(d, ax)
                    let dPerp = d - dAx * ax
                    if tubes[ti].isNeck && neckSoftness > 0.0 && overFillGate > 0.01
                        && (ti >= tubeTipWallBlocked.count || !tubeTipWallBlocked[ti]) {
                        let perpBoost = min(0.84, 0.96 * aw * overFillGate * ultraSoftAtten)
                        d += perpBoost * dPerp
                    } else if tubes[ti].isNeck && isNeckRetracting && neckCompressionLoad > 0.10 && dAx < -0.001 * linearSizeScale {
                        // Synchronized plump withdrawal: boost axial shortening (zero radial hold lag) so the
                        // withdrawing neck shortens at least as fast as it thins and recovers cleanly!
                        let retractU = min(1.0, (-dAx) / max(0.006 * linearSizeScale, 1e-6))
                        let loadGate = min(1.0, (neckCompressionLoad - 0.10) / 0.25)
                        let axBoost = 0.25 * aw * retractU * loadGate
                        d = (dAx * (1.0 + axBoost)) * ax + dPerp
                    } else if tubes[ti].isNeck && !isNeckRetracting && dAx < 0.0 && neckCompressionLoad > 0.22 {
                        // Gentle axial compliance on neck during active deep press ONLY (never during withdrawal or on peer-pressed ears)
                        let softNormNeck = min(max(neckSoftness, 0.0), 100.0) / 100.0
                        let loadU = min(1.0, (neckCompressionLoad - 0.22) / 0.55)
                        let tubeComp = 0.22 + 0.33 * softNormNeck
                        let relaxFrac = min(0.36, aw * tubeComp * loadU)
                        d -= (relaxFrac * dAx) * ax
                    }
                }
            }
            dispScratch[i] = d
            let mi = masses[i]
            wMassSum += mi
            cMass += mi * positions[i]
            dispMean += mi * d
        }
        guard wMassSum > 1e-12 else { return }
        cMass /= wMassSum
        dispMean /= wMassSum

        // Strictly project out rigid translation AND rigid rotation so shape matching NEVER kills inertia or spin!
        var Lz = 0.0
        var Iz = 0.0
        for i in 0..<n {
            let d = dispScratch[i] - dispMean
            dispScratch[i] = d
            let r = positions[i] - cMass
            Lz += masses[i] * (r.x * d.y - r.y * d.x)
            Iz += masses[i] * (r.x * r.x + r.y * r.y)
        }
        let omega = Iz > 1e-12 ? (Lz / Iz) : 0.0
        for i in 0..<n {
            let r = positions[i] - cMass
            positions[i] += dispScratch[i] - SIMD2<Double>(-omega * r.y, omega * r.x)
        }
    }

    /// XPBD net gas area conservation + saddle hole anti-collapse constraint (`donut` / `treble`).
    public func projectGasArea(subDt: Double) {
        let n = vertexCount
        guard n >= 3 else { return }
        let dt2 = max(subDt * subDt, 1e-10)
        for i in 0..<n { invMassScratch[i] = 1.0 / max(masses[i], 1e-6) }

        let maxGasDisp = 0.0032 * linearSizeScale
        @inline(__always)
        func clampedGasDisp(_ raw: SIMD2<Double>) -> SIMD2<Double> {
            let l2 = raw.x * raw.x + raw.y * raw.y
            let m2 = maxGasDisp * maxGasDisp
            return l2 > m2 ? (raw * (maxGasDisp / sqrt(l2))) : raw
        }

        // 1. Protect interior hole loops (`donut`, `treble`) so holes stay crisp and plump,
        // with smooth Boyle compliance under deep flat crush so Step 1 and Step 2 never fight.
        for lIdx in 1..<loops.count {
            let lp = loops[lIdx]
            guard lp.count >= 3 else { continue }
            let targetH = (lIdx - 1 < goalHoleAreas.count) ? goalHoleAreas[lIdx - 1] : 1e-4
            let s = lp.start, c = lp.count
            var a2 = 0.0
            for k in 0..<c {
                let p = positions[s + k]
                let q = positions[s + (k + 1) % c]
                a2 += p.x * q.y - q.x * p.y
            }
            let hArea = -0.5 * a2
            let minDesired = 0.86 * targetH
            if hArea < minDesired {
                let err = hArea - minDesired
                var sumWG2 = 0.0
                for k in 0..<c {
                    let i = s + k
                    gradA[i] = .zero
                }
                for k in 0..<c {
                    let i = s + k
                    let j = s + (k + 1) % c
                    let e = positions[j] - positions[i]
                    let g = SIMD2<Double>(-0.5 * e.y, 0.5 * e.x)
                    gradA[i] += g
                    gradA[j] += g
                }
                for k in 0..<c {
                    let i = s + k
                    let g = gradA[i]
                    sumWG2 += invMassScratch[i] * (g.x * g.x + g.y * g.y)
                }
                let hDef = max(0.0, -err / max(minDesired, 1e-6))
                let holeBoyle = 1.0 + 36.0 * hDef * hDef
                let alphaH = (4.0e-5 * holeBoyle) / dt2
                let lam = (-err * 0.65) / max(sumWG2 + alphaH, 1e-12)
                for k in 0..<c {
                    let i = s + k
                    positions[i] += clampedGasDisp((lam * invMassScratch[i]) * gradA[i])
                }
            }
        }

        // 2. Outer / net gas volume conservation
        for i in 0..<n { gradA[i] = .zero }
        var outerArea = 0.0
        var totalHoleArea = 0.0
        if let outer = loops.first, outer.count >= 3 {
            let s = outer.start, c = outer.count
            var a2 = 0.0
            for k in 0..<c {
                let i = s + k
                let j = s + (k + 1) % c
                let pi = positions[i], pj = positions[j]
                a2 += pi.x * pj.y - pj.x * pi.y
                let e = pj - pi
                let g = SIMD2<Double>(0.5 * e.y, -0.5 * e.x)
                gradA[i] += g
                gradA[j] += g
            }
            outerArea = 0.5 * a2
        }
        let hCoupling = gas.holePressureCoupling
        for lIdx in 1..<loops.count {
            let lp = loops[lIdx]
            guard lp.count >= 3 else { continue }
            let s = lp.start, c = lp.count
            var a2 = 0.0
            for k in 0..<c {
                let i = s + k
                let j = s + (k + 1) % c
                let pi = positions[i], pj = positions[j]
                a2 += pi.x * pj.y - pj.x * pi.y
                let e = pj - pi
                let g = SIMD2<Double>(0.5 * e.y * hCoupling, -0.5 * e.x * hCoupling)
                gradA[i] += g
                gradA[j] += g
            }
            totalHoleArea += max(-0.5 * a2, 0.0)
        }

        // 1-pass exact-zero-sum pairwise edge smoothing on outer-loop non-knot edges (`areasmooth`)
        // to avoid concave-corner swallowtail spikes without dulling the tied 6-vertex nozzle knot.
        if let outer = loops.first, outer.count >= 8 {
            let s = outer.start, c = outer.count
            for k in 0..<c { dispScratch[s + k] = gradA[s + k] }
            for k in 0..<c {
                let kn = (k + 1) % c
                let iIsKnot = (k <= 2 || k >= c - 3)
                let jIsKnot = (kn <= 2 || kn >= c - 3)
                if iIsKnot || jIsKnot { continue }
                let i = s + k, j = s + kn
                let delta = 0.20 * (gradA[j] - gradA[i])
                dispScratch[i] += delta
                dispScratch[j] -= delta
            }
            for k in 0..<c { gradA[s + k] = dispScratch[s + k] }
        }

        let netArea = max(outerArea - totalHoleArea, 1e-6)
        lastArea = netArea

        let effArea = outerArea - hCoupling * totalHoleArea
        let effGoal = goalOuterArea - hCoupling * goalHoleAreas.reduce(0.0, +)
        let C = effArea - effGoal

        // Keep `invMassScratch[i] = 1 / masses[i]` strictly uniform across body & tubes so internal gas pressure
        // obeys Newton's 3rd Law (`sum m_i * (lam / m_i) * gradA[i] = lam * sum gradA[i] == 0`) identically!
        // Previously attenuating `invMassScratch` on body vs free ears created an unbalanced rightward propulsion
        // force on sideways `bunny` that overcame floor friction and slammed `bunny` into neighboring balloons.
        var hasFreeTube = false
        if !grabSpringActive && C < -1e-6 && softness > 0.0 && !tubes.isEmpty {
            for (ti, tube) in tubes.enumerated() {
                if tube.isNeck && neckSoftness <= 0.0 { continue }
                if ti < tubeTipWallBlocked.count && tubeTipWallBlocked[ti] { continue }
                hasFreeTube = true
                break
            }
        }

        var sumWG2 = 0.0
        for i in 0..<n {
            let g = gradA[i]
            sumWG2 += invMassScratch[i] * (g.x * g.x + g.y * g.y)
        }
        let tScale = effectiveTensionScale()
        let refMat = material.tensionAndSlope(lambda: BalloonCalibration.lambdaStd, tensionScale: tScale)
        // Physical Boyle's-law gas compliance (`P V = n R T`): air stays nearly incompressible at rest/light press,
        // and yields smoothly under extreme flat window crush instead of hammering taut MAX edges with 25 mm/substep
        // impulses (which caused steady-state high-frequency trembling and shoulder buckling in deep flat crush).
        let crushDef = max(0.0, -C / max(effGoal, 1e-6))
        // At normal/moderate squeeze (`crushDef <= 0.025`), keep crisp full gas projection (`omegaGas = 1.0`)
        // so throat & knot stay plump (`rc50`); under heavy flat crush (`crushDef > 0.025`), smoothly engage
        // Boyle's-law air compressibility and displacement damping to guarantee zero steady-state trembling!
        let excessCrush = max(0.0, crushDef - 0.025)
        let crushU = min(1.0, excessCrush / 0.08)
        let crushSmooth = crushU * crushU * (3.0 - 2.0 * crushU)
        let boyleMult = 1.0 + 75.0 * excessCrush * excessCrush
        let baseAlpha = (softness >= 100.0 ? 8.0e-5 : (1.8e-5 / max(0.15, tScale))) * boyleMult
        let alpha = baseAlpha / dt2
        let omegaGas = 1.0 - 0.56 * crushSmooth
        let lambda = (-C * omegaGas) / max(sumWG2 + alpha, 1e-12)
        if let outer = loops.first, outer.count >= 6 {
            let s = outer.start, c = outer.count
            let disp2L = clampedGasDisp((lambda * invMassScratch[s + 2]) * gradA[s + 2])
            let disp2R = clampedGasDisp((lambda * invMassScratch[s + c - 3]) * gradA[s + c - 3])
            // Translate the rigid 4-vertex knot lips (`0, 1, c-2, c-1`) by the COMMON mean throat displacement
            // instead of opposing left/right normals (prevents knot-pair tearing & steady-state knot tremor!).
            // In free space (`neckCompressionLoad < 0.05`), cancel the tiny 4-vertex knot momentum excess so
            // zero-gravity over-inflation stays dead-centered with zero drift!
            let dispKnot = 0.5 * (disp2L + disp2R)
            let cancelKnotMom = neckCompressionLoad < 0.05
            var knotMomExcess = SIMD2<Double>.zero
            var mTotal = 0.0
            if cancelKnotMom {
                for i in 0..<n { mTotal += masses[i] }
            }
            for i in 0..<n {
                let rawD = clampedGasDisp((lambda * invMassScratch[i]) * gradA[i])
                if i == s || i == s + 1 || i == s + c - 1 || i == s + c - 2 {
                    dispScratch[i] = dispKnot
                    if cancelKnotMom { knotMomExcess += masses[i] * (dispKnot - rawD) }
                } else {
                    dispScratch[i] = rawD
                }
            }
            let knotComp = (cancelKnotMom && mTotal > 1e-12) ? (knotMomExcess / mTotal) : .zero
            for i in 0..<n {
                positions[i] += dispScratch[i] - knotComp
            }
        } else {
            for i in 0..<n {
                positions[i] += clampedGasDisp((lambda * invMassScratch[i]) * gradA[i])
            }
        }

        // Unified 3D axial end-cap pressure redistribution onto every unblocked slender tube (neck + ears/limbs):
        // STRICTLY ZERO-NET-MOMENTUM (Newton's 3rd Law: projects out rigid translation and rotation so asymmetric
        // ears like `bunny` can NEVER self-propel across the floor or ram continuously into a neighboring balloon!),
        // and driven purely by genuine gas area deficit (`deficitFrac`) with zero perpetual equilibrium piston.
        if hasFreeTube && lambda > 0.0 {
            let deficitFrac = max(0.0, -C / max(effGoal, 1e-6))
            if deficitFrac > 0.006 {
                let softNormNeck = min(max(neckSoftness, 0.0), 100.0) / 100.0
                let csFit = cos(lastFitAngle), snFit = sin(lastFitAngle)
                let fittedNeckAxis = SIMD2<Double>(
                    csFit * unscaledNeckAxis.x - snFit * unscaledNeckAxis.y,
                    snFit * unscaledNeckAxis.x + csFit * unscaledNeckAxis.y
                )
                let overFillExcessGas = max(0.0, (totalMoles - cachedStdMoles) / max(cachedMaxMoles - cachedStdMoles, 1e-9))
                let overFillGasU = min(1.0, max(0.0, (overFillExcessGas - 0.15) / 0.35))
                let overFillGasGate = overFillGasU * overFillGasU * (3.0 - 2.0 * overFillGasU)
                for i in 0..<n { dispScratch[i] = .zero }
                var anyPush = false
                for (ti, tube) in tubes.enumerated() {
                    if ti < tubeTipWallBlocked.count && tubeTipWallBlocked[ti] { continue }
                    if tube.isNeck && neckSoftness <= 0.0 { continue }
                    let baseMid = 0.5 * (positions[tube.baseLeft] + positions[tube.baseRight])
                    let tipMid = 0.5 * (positions[tube.tipVertex] + positions[tube.tipCompanion])
                    let raw = tipMid - baseMid
                    let curLen = simd_length(raw)
                    guard curLen > 1e-5 else { continue }
                    let liveAx = raw / curLen
                    let ax: SIMD2<Double>
                    if tube.isNeck && overFillGasGate > 0.01 {
                        // At overfill/MAX, align push to rigid body fitted neck axis (zero upward banana-curl!)
                        let mixRaw = liveAx * (1.0 - overFillGasGate) + fittedNeckAxis * overFillGasGate
                        let ml = simd_length(mixRaw)
                        ax = ml > 1e-5 ? (mixRaw / ml) : fittedNeckAxis
                    } else {
                        ax = liveAx
                    }
                    // Estimate mean axial stretch of this tube's flanks to couple elongation directly to material curve
                    var lamSum = 0.0
                    var lamCnt = 0
                    for sl in tube.slices {
                        let lL = simd_length(positions[edgeNext[sl.left]] - positions[sl.left]) / max(restEdgeLengths[sl.left], 1e-6)
                        let lR = simd_length(positions[edgeNext[sl.right]] - positions[sl.right]) / max(restEdgeLengths[sl.right], 1e-6)
                        lamSum += 0.5 * (lL + lR)
                        lamCnt += 1
                    }
                    let tubeLam = lamCnt > 0 ? (lamSum / Double(lamCnt)) : BalloonCalibration.lambdaStd
                    let tubeMat = material.tensionAndSlope(lambda: tubeLam, tensionScale: tScale)
                    let tubeK = max(0.55, max(tubeMat.slope / max(refMat.slope, 1.0), 0.65 * tubeMat.tension / max(refMat.tension, 1.0)))
                    let extOver = max(0.0, tubeLam - BalloonCalibration.lambdaStd)
                    let tubeResist = tubeK * (1.0 + 2.2 * extOver * extOver)

                    let deepNeckU = min(max((neckCompressionLoad - 0.65) / 0.40, 0.0), 1.0)
                    let deepNeckGate = deepNeckU * deepNeckU * (3.0 - 2.0 * deepNeckU)
                    let pressDrive = tube.isNeck ? (deficitFrac * deepNeckGate) : deficitFrac
                    let gain = tube.isNeck
                        ? (0.045 + 0.135 * pow(softNormNeck, 1.05))
                        : 0.24
                    let basePush = min(0.0045 * linearSizeScale, (pressDrive * tube.unscaledRestLength * linearSizeScale * gain) / max(0.8, sqrt(tubeResist)))
                    if basePush > 1e-7 {
                        anyPush = true
                        for (vi, aw) in zip(tube.allVertices, tube.vertexAxialWeight) where aw > 0.01 {
                            dispScratch[vi] += (basePush * aw) * ax
                        }
                    }
                }
                if anyPush {
                    // Project out net linear AND angular momentum so internal tube push NEVER self-propels the balloon!
                    var mSum = 0.0
                    var cMass = SIMD2<Double>.zero
                    var dMean = SIMD2<Double>.zero
                    for i in 0..<n {
                        let mi = masses[i]
                        mSum += mi
                        cMass += mi * positions[i]
                        dMean += mi * dispScratch[i]
                    }
                    if mSum > 1e-12 {
                        cMass /= mSum
                        dMean /= mSum
                        var Lz = 0.0
                        var Iz = 0.0
                        for i in 0..<n {
                            let d = dispScratch[i] - dMean
                            dispScratch[i] = d
                            let r = positions[i] - cMass
                            Lz += masses[i] * (r.x * d.y - r.y * d.x)
                            Iz += masses[i] * (r.x * r.x + r.y * r.y)
                        }
                        let om = Iz > 1e-12 ? (Lz / Iz) : 0.0
                        for i in 0..<n {
                            let r = positions[i] - cMass
                            positions[i] += dispScratch[i] - SIMD2<Double>(-om * r.y, om * r.x)
                        }
                    }
                }
            }
        }
    }

    /// XPBD loop edge lengths + crisp 6-vertex knot preservation + anti-kink + fold/inversion unfold safety net.
    public func projectEdgesKnotAndUnfold(subDt: Double, walls: [WallObstacleV3] = []) {
        let n = vertexCount
        guard n >= 3 else { return }
        let dt2 = max(subDt * subDt, 1e-10)
        let tScale = effectiveTensionScale()
        let refMat = material.tensionAndSlope(lambda: BalloonCalibration.lambdaStd, tensionScale: tScale)
        let refSlope = max(refMat.slope, 1.0)
        let refTension = max(refMat.tension, 1.0)
        let hasWater = waterArea > 1e-9
        // Material-curve-coupled XPBD edge compliance: firmer base stiffness + strong progressive hardening
        // across the elongation segment (lam > lambdaStd) and infinite non-rupture extension tail (lam > lambdaTail).
        let baseEdgeAlpha = (softness >= 100.0 ? 5.0e-4 : (4.8e-5 / max(0.15, tScale))) / dt2
        let edgeAlpha = hasWater ? baseEdgeAlpha * 0.45 : baseEdgeAlpha
        let edgePasses = hasWater ? 6 : ((!activeSelfContacts.isEmpty || neckCompressionLoad > 0.35) ? 3 : 2)

        // 1. Gauss-Seidel XPBD edge passes coupled directly to `material.tensionAndSlope(lambda:)`
        for _ in 0..<edgePasses {
            for lp in loops where lp.count >= 3 {
                let s = lp.start, c = lp.count
                for k in 0..<c {
                    let i = s + k
                    let j = s + (k + 1) % c
                    let gd = qGoal[j] - qGoal[i]
                    let lGoal = max(sqrt(gd.x * gd.x + gd.y * gd.y), 1e-5)
                    let d = positions[j] - positions[i]
                    let len = sqrt(d.x * d.x + d.y * d.y)
                    guard len > 1e-12 else { continue }

                    var C = 0.0
                    // Historical Pitfall #1 fix (commit 1b0fdf4b): body/cavity edges are TENSION-ONLY
                    // so squeeze slack never buckles into sawtooth spikes at the fine neck mesh.
                    // No artificial hard length cap: material stretch curve bounds extension naturally!
                    let minL = 0.30 * lGoal
                    let safetyMaxL = max(lGoal * 2.5, restEdgeLengths[i] * 20.0)
                    if len > lGoal {
                        C = len - lGoal
                    } else if len < minL {
                        C = len - minL
                    } else {
                        continue
                    }

                    // Query active material stretch curve (supports both calibrated Mooney-Rivlin & custom R23 curves);
                    // keep XPBD conditioning capped at 65x so stiff edges never chatter against wall/gas constraints.
                    let lamCur = len / max(restEdgeLengths[i], 1e-6)
                    let (tCur, dtCur) = material.tensionAndSlope(lambda: lamCur, tensionScale: tScale)
                    let rawK = max(0.32, max(max(0.0, dtCur) / refSlope, 0.55 * tCur / refTension))
                    let extOver = max(0.0, lamCur - BalloonCalibration.lambdaStd)
                    let extBoost = 1.0 + 3.2 * extOver * extOver
                    let matStiff = min(hasWater ? 400.0 : 65.0, rawK * extBoost)

                    // For water balloons, transfer membrane tension using `baseMasses` so pulling a top pin
                    // lifts the heavy water belly instead of stretching dry apex edges into a needle cone.
                    let w1 = 1.0 / max(hasWater ? baseMasses[i] : masses[i], 1e-6)
                    let w2 = 1.0 / max(hasWater ? baseMasses[j] : masses[j], 1e-6)
                    let u = d / len
                    // Allow pressurized unblocked tube edges (neck & ears) to stretch smoothly along the material curve
                    // rather than hitting an artificial rest-length wall before the latex hardening band.
                    var tubeAlphaScale = 1.0
                    if len > lGoal && neckCompressionLoad > 0.08 && !grabSpringActive {
                        let ti = vertexTubeIndex[i]
                        if ti >= 0 && (ti >= tubeTipWallBlocked.count || !tubeTipWallBlocked[ti]) && (!tubes[ti].isNeck || neckSoftness > 0.0) {
                            let aw = vertexTubeAxialWeight[i]
                            if aw > 0.02 && lamCur < material.lambdaTail {
                                tubeAlphaScale = 1.0 + (tubes[ti].isNeck ? 1.4 : 2.4) * aw
                            }
                        }
                    }
                    let localAlpha = len > safetyMaxL ? 0.0 : ((edgeAlpha * tubeAlphaScale) / max(0.35, thicknessProfile[i] * matStiff))
                    let dLag = -C / (w1 + w2 + localAlpha)
                    let corr = dLag * u
                    positions[i] -= w1 * corr
                    positions[j] += w2 * corr

                    // Soft-guarded non-tearing safety ceiling far inside the exponential extension tail
                    let dAfter = positions[j] - positions[i]
                    let lenAfter = sqrt(dAfter.x * dAfter.x + dAfter.y * dAfter.y)
                    if lenAfter > safetyMaxL {
                        let excess = lenAfter - safetyMaxL
                        let uA = dAfter / lenAfter
                        let wSum = w1 + w2
                        positions[i] += (w1 / wSum) * excess * uA
                        positions[j] -= (w2 / wSum) * excess * uA
                    }
                }
            }
        }

        // 1b. Unified 3D thin-wall cylinder hoop-tension constraint across all detected tubes (neck + ears/limbs):
        // Resists sideways-only bloating at ~2x axial stiffness governed directly by `material.tensionAndSlope(lambda: lamHoop)`,
        // without hard-capping width so tubes elongate first and gently widen as axial stretch hardens.
        if !grabSpringActive && !tubes.isEmpty && softness > 0.0 {
            let hoopBaseAlpha = edgeAlpha * 0.48
            for tube in tubes {
                for sl in tube.slices {
                    let vL = sl.left, vR = sl.right
                    let gVec = qGoal[vL] - qGoal[vR]
                    let wGoal = max(simd_length(gVec), 1e-5)
                    let dVec = positions[vL] - positions[vR]
                    let wCur = simd_length(dVec)
                    guard wCur > 1e-9 else { continue }
                    let u = dVec / wCur
                    if wCur > wGoal {
                        let lamHoop = wCur / max(sl.unscaledDefWidth * linearSizeScale, 1e-4)
                        let (tH, dtH) = material.tensionAndSlope(lambda: lamHoop, tensionScale: tScale)
                        let rawKH = max(0.65, max(max(0.0, dtH) / refSlope, 0.65 * tH / refTension))
                        let extH = max(0.0, lamHoop - BalloonCalibration.lambdaStd)
                        let hoopStiff = min(65.0, rawKH * (1.0 + 3.2 * extH * extH))
                        let w1 = 1.0 / max(masses[vL], 1e-6)
                        let w2 = 1.0 / max(masses[vR], 1e-6)
                        let C = wCur - wGoal
                        let dLag = -C / (w1 + w2 + hoopBaseAlpha / hoopStiff)
                        let corr = dLag * u
                        positions[vL] += w1 * corr
                        positions[vR] -= w2 * corr
                    }
                }
            }
        }

        // 2. Physically compliant 6-vertex knot preservation against `qGoal` distances
        for kpPair in knotPairs {
            let a = kpPair.a, b = kpPair.b
            guard a < n && b < n else { continue }
            let gd = qGoal[b] - qGoal[a]
            let goalDist = max(sqrt(gd.x * gd.x + gd.y * gd.y), 0.0005)
            let d = positions[b] - positions[a]
            let dist = sqrt(d.x * d.x + d.y * d.y)
            guard dist > 1e-12 else { continue }
            let C = dist - goalDist
            let w1 = 1.0 / max(masses[a], 1e-6)
            let w2 = 1.0 / max(masses[b], 1e-6)
            let knotAlpha = 0.35 / max(kpPair.stiffness * dt2, 1e-9)
            let lam = -C / (w1 + w2 + knotAlpha)
            let corr = lam * (d / dist)
            positions[a] -= w1 * corr
            positions[b] += w2 * corr
        }

        // 2b + 2c: Record free-space CoM before smooth bending & one-sided guards so zero-gravity inflation never drifts!
        let preserveFreeSpaceCoM = walls.isEmpty && !grabSpringActive && anchorTarget == nil
        var preCoM = SIMD2<Double>.zero
        var preMSum = 0.0
        if preserveFreeSpaceCoM {
            for i in 0..<n {
                let mi = masses[i]
                preMSum += mi
                preCoM += mi * positions[i]
            }
            if preMSum > 1e-12 { preCoM /= preMSum }
        }

        // 2b. Zero-rest-bias smooth bending pass anchored to `lastFittedGoal` on smooth outer non-knot vertices,
        // plus 2-ring anti-buckling curvature pass on pressurized neck/shoulder (`j = 4..neckAnchorJ+4`) to prevent
        // macro V-notches, Z-kinks, and column-buckling bends under extreme flat window crush!
        if let outer = loops.first, outer.count >= 12 {
            let s = outer.start, c = outer.count
            let bendBetaBase = softness >= 100.0 ? 0.08 : 0.15
            let overFillB = max(0.0, (totalMoles - cachedStdMoles) / max(cachedMaxMoles - cachedStdMoles, 1e-9))
            let pressB = max(neckCompressionLoad, overFillB)
            let shoulderSpan = min(c / 3, neckAnchorJ + 5)
            for k in 0..<c {
                let i = s + k
                dispScratch[i] = positions[i]
            }
            for k in 3..<(c - 3) {
                let i = s + k
                if designCornerMask[i] { continue }
                let jFromKnot = min(k, c - 1 - k)
                let isShoulderZone = (pressB > 0.25 && jFromKnot >= 4 && jFromKnot <= shoulderSpan)
                let bendBeta = isShoulderZone ? min(0.30, bendBetaBase * (overFillB > 0.25 ? 1.85 : 1.35)) : bendBetaBase
                let im = edgePrev[i], ip = edgeNext[i]
                let goalSag = lastFittedGoal[i] - 0.5 * (lastFittedGoal[im] + lastFittedGoal[ip])
                let curTarget = 0.5 * (dispScratch[im] + dispScratch[ip]) + goalSag
                positions[i] += bendBeta * (curTarget - dispScratch[i])
            }
            // 2-ring & 3-ring anti-buckling fairing on pressurized neck/shoulder when heavily compressed or at MAX
            if pressB > 0.45 && !grabSpringActive {
                let uBuck = min(1.0, (pressB - 0.45) / 0.55)
                let buckBeta = (softness >= 100.0 ? 0.10 : 0.22) * (uBuck * uBuck * (3.0 - 2.0 * uBuck))
                for k in 0..<c { dispScratch[s + k] = positions[s + k] }
                let maxJ2 = min(c / 3, neckAnchorJ + 4)
                for j in 4...maxJ2 {
                    for k in [j, c - 1 - j] {
                        let i = s + k
                        if designCornerMask[i] { continue }
                        let im2 = edgePrev[edgePrev[i]]
                        let ip2 = edgeNext[edgeNext[i]]
                        if designCornerMask[im2] || designCornerMask[ip2] { continue }
                        let gSag2 = lastFittedGoal[i] - 0.5 * (lastFittedGoal[im2] + lastFittedGoal[ip2])
                        let cTgt2 = 0.5 * (dispScratch[im2] + dispScratch[ip2]) + gSag2
                        positions[i] += buckBeta * (cTgt2 - dispScratch[i])
                    }
                }
            }
        }

        // 2c. Zero-rest-bias one-sided throat-width, convex shoulder fillet, and knot-protrusion guards
        // Pass active `walls` so guards NEVER shove wall-contact vertices into static windows/floor and chatter!
        enforceMinimumThroatWidth(walls: walls)
        enforceConvexShoulderFillet(walls: walls)
        enforceKnotProtrusion(walls: walls)
        if preserveFreeSpaceCoM && preMSum > 1e-12 {
            var postCoM = SIMD2<Double>.zero
            for i in 0..<n { postCoM += masses[i] * positions[i] }
            postCoM /= preMSum
            let shift = preCoM - postCoM
            for i in 0..<n { positions[i] += shift }
        }

        // 3. C^1 smooth anti-hairpin turning guard on smooth non-corner vertices (zero bang-bang chatter!)
        for lp in loops where lp.count >= 6 {
            let s = lp.start, c = lp.count
            for k in 0..<c {
                let i = s + k
                if designCornerMask[i] { continue }
                let im = edgePrev[i], ip = edgeNext[i]
                let em = positions[i] - positions[im]
                let ep = positions[ip] - positions[i]
                let cross = em.x * ep.y - em.y * ep.x
                let dot = em.x * ep.x + em.y * ep.y
                let theta = atan2(cross, dot)
                let excess = abs(theta) - 2.20
                if excess > 0.0 {
                    let u = min(1.0, excess / 0.55)
                    let mid = 0.5 * (positions[im] + positions[ip])
                    positions[i] += (0.14 * u * u) * (mid - positions[i])
                }
            }
        }

        // 4. Fold / self-inversion safety net: never leave a balloon permanently collapsed or spiked
        var outerArea = 0.0
        var minHoleRatio = 1.0
        for (lIdx, lp) in loops.enumerated() where lp.count >= 3 {
            var a2 = 0.0
            for k in 0..<lp.count {
                let p = positions[lp.start + k]
                let q = positions[lp.start + (k + 1) % lp.count]
                a2 += p.x * q.y - q.x * p.y
            }
            if lIdx == 0 {
                outerArea = 0.5 * a2
            } else if lIdx - 1 < goalHoleAreas.count && goalHoleAreas[lIdx - 1] > 1e-8 {
                minHoleRatio = min(minHoleRatio, (-0.5 * a2) / goalHoleAreas[lIdx - 1])
            }
        }
        // 4. Genuine collapse / self-inversion safety net (do NOT fire on legitimate large wet-balloon pear sag)
        if outerArea < 0.25 * goalOuterArea || minHoleRatio < 0.15 {
            var cCur = SIMD2<Double>.zero
            var cGoal = SIMD2<Double>.zero
            for i in 0..<n {
                cCur += positions[i]
                cGoal += lastFittedGoal[i]
            }
            let invN = 1.0 / Double(max(1, n))
            let shift = (cCur - cGoal) * invN
            for i in 0..<n {
                let target = lastFittedGoal[i] + shift
                positions[i] += 0.18 * (target - positions[i])
            }
        }
    }

    /// Zero-rest-bias one-sided signed throat-width guard strictly below the shoulder
    /// so bilateral squeezes cannot pinch opposite neck walls into a bow-tie self-crossing.
    func enforceMinimumThroatWidth(walls: [WallObstacleV3] = []) {
        guard let outer = loops.first, outer.count >= 24 else { return }
        let s = outer.start, c = outer.count
        let jMax = min(18, max(3, neckShoulderPair.a - s - 1))
        for j in 3...jMax {
            let a = s + j
            let b = s + (c - 1 - j)
            let gSep = lastFittedGoal[a] - lastFittedGoal[b]
            let gWidth = simd_length(gSep)
            guard gWidth > 1e-5 else { continue }
            let uSep = gSep / gWidth
            let signedSep = simd_dot(positions[a] - positions[b], uSep)
            // Cap anti-bowtie throat floor at 24 mm so deeply flattened balloons in narrow window-floor slots
            // never fight opposing walls and chatter every frame.
            let minSep = min(0.024 * linearSizeScale, min(0.75 * gWidth, max(0.0022 * linearSizeScale, 0.45 * gWidth)))
            if signedSep < minSep {
                let push = 0.5 * (minSep - signedSep) * uSep
                positions[a] += push
                positions[b] -= push
                if !walls.isEmpty {
                    for vi in [a, b] {
                        for w in walls {
                            let (d, n) = w.evaluate(positions[vi])
                            if d < 0.0 {
                                positions[vi] += (-d + 2e-5) * n
                            }
                        }
                    }
                }
            }
        }
    }

    /// Goal-referenced curvature fairing across the loaded shoulder-to-neck transition:
    /// heals sharp inward creases/folds under wall squeeze or local press without fighting the smooth
    /// hemispherical front fillet or disturbing corner-dragged / resting contours.
    func enforceConvexShoulderFillet(walls: [WallObstacleV3] = []) {
        guard !grabSpringActive else { return }
        let mStd = max(cachedStdMoles, 1e-9)
        let fillRatio = totalMoles / mStd
        let overFillLoad = max(0.0, (fillRatio - 1.04) * 1.4)
        let effLoad = max(neckCompressionLoad, overFillLoad)
        guard effLoad > 0.14 && softness > 0.0 && neckSoftness > 0.0,
              let outer = loops.first, outer.count >= 24,
              neckAnchorJ >= 6 else { return }

        @inline(__always)
        func sm(_ x: Double) -> Double {
            let t = min(max(x, 0.0), 1.0)
            return t * t * (3.0 - 2.0 * t)
        }

        let s = outer.start, c = outer.count
        let loadRamp = sm((effLoad - 0.14) / 0.22)
        let jMax = min(c / 3, neckAnchorJ + 2)

        for _ in 0..<4 {
            for j in 4...jMax {
                for vi in [s + j, s + (c - 1 - j)] {
                    if designCornerMask[vi] { continue }
                    let im = edgePrev[vi], ip = edgeNext[vi]
                    let e = positions[ip] - positions[im]
                    let eLen = simd_length(e)
                    guard eLen > 1e-9 else { continue }
                    let nOut = SIMD2<Double>(e.y / eLen, -e.x / eLen)
                    let mid = 0.5 * (positions[im] + positions[ip])
                    let curBulge = simd_dot(positions[vi] - mid, nOut)

                    let eg = lastFittedGoal[ip] - lastFittedGoal[im]
                    let egLen = simd_length(eg)
                    guard egLen > 1e-9 else { continue }
                    let ngOut = SIMD2<Double>(eg.y / egLen, -eg.x / egLen)
                    let gMid = 0.5 * (lastFittedGoal[im] + lastFittedGoal[ip])
                    let goalBulge = simd_dot(lastFittedGoal[vi] - gMid, ngOut)

                    // Skip fillet/tangential nudges on vertices already pressed against a wall/window so the guard
                    // never fights `resolveWalls` / `enforceWindowMaterialOrder` into high-frequency chatter!
                    var nearWall = false
                    if !walls.isEmpty {
                        for wall in walls {
                            if wall.evaluate(positions[vi]).distance < 0.005 {
                                nearWall = true
                                break
                            }
                        }
                    }
                    if nearWall { continue }

                    // Only heal inward creases sharper than our C^2 hemispherical-front goal
                    let deficit = goalBulge - curBulge
                    if deficit > 0.0002 {
                        let w = loadRamp * (j <= neckAnchorJ ? 1.0 : sm(Double(jMax + 1 - j) / 3.0))
                        if w > 1e-4 {
                            positions[vi] += (0.48 * w * deficit) * nOut
                        }
                    }
                    // Prevent short-edge vertex bunching & micro-creases at wall peel-off (free vertices only)
                    let lPrev = simd_length(positions[vi] - positions[im])
                    let lNext = simd_length(positions[ip] - positions[vi])
                    let gPrev = simd_length(lastFittedGoal[vi] - lastFittedGoal[im])
                    let gNext = simd_length(lastFittedGoal[ip] - lastFittedGoal[vi])
                    let gMin = min(gPrev, gNext)
                    if gMin > 1e-5 && (min(lPrev, lNext) < 0.78 * gMin || max(lPrev, lNext) > 1.55 * max(min(lPrev, lNext), 1e-5)) {
                        let tUnit = e / eLen
                        let tanErr = simd_dot(mid - positions[vi], tUnit)
                        positions[vi] += (0.42 * loadRamp * tanErr) * tUnit
                    }
                    if !walls.isEmpty {
                        for wall in walls {
                            let (d, n) = wall.evaluate(positions[vi])
                            if d < 0.0 {
                                positions[vi] += (-d + 2e-5) * n
                            }
                        }
                    }
                }
            }
        }
    }

    /// Guarantees the tied 6-vertex knot never retracts inward behind the inflated throat/neck
    /// when the neck is genuinely pressurized/compressed (zero-op at rest, zero net impulse bias).
    func enforceKnotProtrusion(walls: [WallObstacleV3] = []) {
        let isPressurized = neckCompressionLoad > 0.02 || (cachedStdMoles > 1e-9 && totalMoles / cachedStdMoles > 1.04)
        guard isPressurized, let outer = loops.first, outer.count >= 24 else { return }
        if !tubes.isEmpty && tubes[0].isNeck && !tubeTipWallBlocked.isEmpty && tubeTipWallBlocked[0] {
            return
        }
        let s = outer.start, c = outer.count
        if !walls.isEmpty {
            for vi in [s, s + 1, s + 2, s + c - 3, s + c - 2, s + c - 1] {
                for w in walls {
                    if w.evaluate(positions[vi]).distance < 0.004 {
                        return
                    }
                }
            }
        }
        let g = lastFittedGoal
        let gThroat = 0.5 * (g[s + 4] + g[s + c - 5])
        let gTie = 0.5 * (g[s + 2] + g[s + c - 3])
        let gKnot = 0.5 * (g[s + 1] + g[s + c - 2])
        let gLip = 0.5 * (g[s] + g[s + c - 1])
        let axisRaw = gKnot - gThroat
        let axisLen = simd_length(axisRaw)
        guard axisLen > 1e-6 else { return }
        let uNeck = axisRaw / axisLen

        let goalTieLead = max(0.0, simd_dot(gTie - gThroat, uNeck))
        let goalKnotLead = max(0.0, simd_dot(gKnot - gTie, uNeck))
        let goalLipLead = max(0.0, simd_dot(gLip - gKnot, uNeck))

        let pThroat = 0.5 * (positions[s + 4] + positions[s + c - 5])
        var pTie = 0.5 * (positions[s + 2] + positions[s + c - 3])
        var movedIndices: [Int] = []

        let actualTieLead = simd_dot(pTie - pThroat, uNeck)
        if actualTieLead < 0.55 * goalTieLead {
            let shift = (0.55 * goalTieLead - actualTieLead) * uNeck
            for vi in [s, s + 1, s + 2, s + c - 3, s + c - 2, s + c - 1] {
                positions[vi] += shift
                movedIndices.append(vi)
            }
        }

        pTie = 0.5 * (positions[s + 2] + positions[s + c - 3])
        var pKnot = 0.5 * (positions[s + 1] + positions[s + c - 2])
        let actualKnotLead = simd_dot(pKnot - pTie, uNeck)
        if actualKnotLead < 0.70 * goalKnotLead {
            let shift = (0.70 * goalKnotLead - actualKnotLead) * uNeck
            for vi in [s, s + 1, s + c - 2, s + c - 1] {
                positions[vi] += shift
                movedIndices.append(vi)
            }
        }

        pKnot = 0.5 * (positions[s + 1] + positions[s + c - 2])
        let pLip = 0.5 * (positions[s] + positions[s + c - 1])
        let actualLipLead = simd_dot(pLip - pKnot, uNeck)
        if actualLipLead < 0.70 * goalLipLead {
            let shift = (0.70 * goalLipLead - actualLipLead) * uNeck
            for vi in [s, s + c - 1] {
                positions[vi] += shift
                movedIndices.append(vi)
            }
        }

        if !walls.isEmpty && !movedIndices.isEmpty {
            for vi in movedIndices {
                for w in walls {
                    let (d, n) = w.evaluate(positions[vi])
                    if d < 0.0 {
                        positions[vi] += (-d + 2e-5) * n
                    }
                }
            }
        }
    }

    /// Emergency short-arc (`arcSpan <= 14`) local self-crossing untangle (runs once per frame).
    /// Non-crossing opposing-lobe self-contact and shoulder fairing run inside `stepSub` so velocities are damped cleanly.
    public func untangleLocalCrossings(walls: [WallObstacleV3] = []) {
        enforceMinimumThroatWidth(walls: walls)
        enforceKnotProtrusion(walls: walls)

        for (lIdx, lp) in loops.enumerated() where lp.count >= 6 {
            let s = lp.start, c = lp.count
            let isOuter = (lIdx == 0)

            for pass in 0..<8 {
                var foundCrossing = false
                var moved: [Bool] = []

                for ka in 0..<(c - 2) {
                    let a0 = s + ka
                    let a1 = s + (ka + 1) % c
                    for kb in (ka + 2)..<c {
                        if ka == 0 && kb == c - 1 { continue }
                        let cycDist = min(kb - ka, c - (kb - ka))
                        if cycDist > 18 { continue }
                        let b0 = s + kb
                        let b1 = s + (kb + 1) % c
                        if ContactIPCMath.segmentsCross(positions[a0], positions[a1], positions[b0], positions[b1]) {
                            if !foundCrossing {
                                foundCrossing = true
                                moved = [Bool](repeating: false, count: c)
                            }
                            let fwdSpan = (kb + 1 - ka + c) % c
                            let bwdSpan = (ka - (kb + 1) + c) % c
                            let arcStartK: Int
                            let arcSpan: Int
                            if fwdSpan <= bwdSpan {
                                arcStartK = ka
                                arcSpan = fwdSpan
                            } else {
                                arcStartK = (kb + 1) % c
                                arcSpan = bwdSpan
                            }
                            guard arcSpan >= 2 && arcSpan <= 18 else { continue }
                            // On pass >= 2, expand the chord by 1 vertex on each end so sheared crossing endpoints
                            // (such as throat left/right wall shear) are also cleanly separated!
                            let expand = pass >= 2 ? 1 : 0
                            let effStartK = (arcStartK - expand + c) % c
                            let effSpan = arcSpan + 2 * expand
                            let pStart = positions[s + effStartK]
                            let pEnd = positions[s + (effStartK + effSpan) % c]
                            let midCur = 0.5 * (pStart + pEnd)
                            let gStart = lastFittedGoal[s + effStartK]
                            let gEnd = lastFittedGoal[s + (effStartK + effSpan) % c]
                            let midGoal = 0.5 * (gStart + gEnd)
                            let goalShift = midCur - midGoal
                            for step in 1..<effSpan {
                                let kk = (effStartK + step) % c
                                let vi = s + kk
                                let u = Double(step) / Double(effSpan)
                                let chordPt = pStart + u * (pEnd - pStart)
                                let isKnot = isOuter && (kk <= 2 || kk >= c - 3)
                                if isKnot {
                                    if pass >= 2 {
                                        positions[vi] = chordPt
                                    } else {
                                        let gPt = lastFittedGoal[vi] + goalShift
                                        positions[vi] += 0.35 * (chordPt - positions[vi]) + 0.25 * (gPt - positions[vi])
                                    }
                                } else {
                                    let blend = pass >= 2 ? 1.0 : 0.65
                                    positions[vi] += blend * (chordPt - positions[vi])
                                }
                                velocities[vi] *= 0.35
                                moved[kk] = true
                            }
                        }
                    }
                }

                if !walls.isEmpty && foundCrossing {
                    for k in 0..<c where moved[k] {
                        let vi = s + k
                        for w in walls {
                            let (d, n) = w.evaluate(positions[vi])
                            if d < 0.0 {
                                positions[vi] += (-d + 2e-5) * n
                            }
                        }
                    }
                }
                if !foundCrossing { break }
            }
        }
    }

}
