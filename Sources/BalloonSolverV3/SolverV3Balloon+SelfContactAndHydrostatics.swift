import Foundation
import simd
import BalloonCore

extension SolverV3Balloon {
    /// Substep-integrated opposing-lobe self-contact repulsion + chunk-accelerated general self-crossing guard
    /// (handles concave clefts on `treble`, `bunny`, `notes`, etc. AND deep-folded lobe crossings)
    /// with smooth relaxation, outward-only depenetration bias clamping (zero sign-inversion bounce!), and recorded contacts.
    public func resolveSelfContactInSubstep(
        walls: [WallObstacleV3],
        prevPositions: [SIMD2<Double>],
        depenBias: inout [SIMD2<Double>]
    ) {
        activeSelfContacts.removeAll(keepingCapacity: true)
        guard lastMaxShapeDeviation > 0.008,
              let outer = loops.first, outer.count >= 20 else { return }
        let s = outer.start, c = outer.count
        let hSelf = 0.0018
        let hRecord = 0.0026

        @inline(__always)
        func clampOutwardBias(_ idx: Int, _ corr: SIMD2<Double>) {
            let cLen = simd_length(corr)
            guard cLen > 1e-9 else { return }
            let dir = corr / cLen
            // Strip ONLY net outward launch velocity along `dir` (> 0.15 mm/substep); NEVER invert inward cancellation!
            let netAlong = simd_dot(positions[idx] - prevPositions[idx] - depenBias[idx], dir)
            if netAlong > 0.00015 {
                depenBias[idx] += min(cLen, netAlong - 0.00015) * dir
            }
        }

        let maxSelfDispBase = 0.0038 * linearSizeScale
        let maxSelfDispCross = 0.0065 * linearSizeScale
        var selfDisp = [SIMD2<Double>](repeating: .zero, count: c)
        var selfWeight = [Double](repeating: 0.0, count: c)
        var nearWallMask = [Bool](repeating: false, count: c)
        if !walls.isEmpty {
            for k in 0..<c {
                let p = positions[s + k]
                for w in walls {
                    if w.evaluate(p).distance < 0.0012 {
                        nearWallMask[k] = true
                        break
                    }
                }
            }
        }

        @inline(__always)
        func commitSelfDisp(maxDisp: Double) {
            let m2 = maxDisp * maxDisp
            for k in 0..<c where selfWeight[k] > 1e-9 {
                var avg = selfDisp[k] / max(1.0, selfWeight[k])
                let l2 = avg.x * avg.x + avg.y * avg.y
                if l2 > m2 { avg *= maxDisp / sqrt(l2) }
                let vi = s + k
                positions[vi] += avg
                clampOutwardBias(vi, avg)
            }
            if !walls.isEmpty {
                for k in 0..<c where selfWeight[k] > 1e-9 {
                    let vi = s + k
                    for w in walls {
                        let (d, n) = w.evaluate(positions[vi])
                        if d < 0.0 {
                            let corr = (-d + 2e-5) * n
                            positions[vi] += corr
                            clampOutwardBias(vi, corr)
                            nearWallMask[k] = true
                        }
                    }
                }
            }
        }

        // Exact ray-cast point-in-polygon against `lastFittedGoal` outer loop to distinguish
        // interior-gas beam pinch inversions (`all 3 chord samples inside`) from exterior-air lobe crossings.
        @inline(__always)
        func pointInGoalOuter(_ pt: SIMD2<Double>) -> Bool {
            var inside = false
            var j = c - 1
            for i in 0..<c {
                let pi = lastFittedGoal[s + i]
                let pj = lastFittedGoal[s + j]
                if ((pi.y > pt.y) != (pj.y > pt.y)) &&
                   (pt.x < (pj.x - pi.x) * (pt.y - pi.y) / (pj.y - pi.y) + pi.x) {
                    inside.toggle()
                }
                j = i
            }
            return inside
        }

        let runGeneralCrossing = lastMaxShapeDeviation > 0.014
        let chunkSz = 16
        let nChunks = (c + chunkSz - 1) / chunkSz
        var cMinX = [Double](repeating: 0, count: nChunks)
        var cMaxX = [Double](repeating: 0, count: nChunks)
        var cMinY = [Double](repeating: 0, count: nChunks)
        var cMaxY = [Double](repeating: 0, count: nChunks)

        // Single-buffer weight-normalized Jacobi passes:
        // - Pass 0 runs Part A (exterior air cushion) + Part A2 (interior thin-beam cushion) + Part B (exact crossing resolver)
        //   accumulated simultaneously so 3-layer sandwiched walls settle to midpoint equilibrium without ping-pong!
        // - Passes 1..5 run ONLY if a crossing remained (`hadCrossingThisPass`), with wall-aware ejection (free edge
        //   absorbs 100% when the opposing edge is pinned against a static window/wall).
        for pass in 0..<8 {
            var passMoved = false
            var hadCrossingThisPass = false
            if pass > 0 {
                for k in 0..<c { selfDisp[k] = .zero; selfWeight[k] = 0.0 }
            }

            if pass == 0 {
                // A. Precomputed rest-pose opposing-cleft proximity & repulsion (prevents clefts from ever touching)
                if hasExteriorSelfContact {
                    for kA in 6..<(c - 6) {
                        let bucket = exteriorSelfContactBuckets[kA]
                        if bucket.isEmpty { continue }
                        let vA = s + kA
                        let pA = positions[vA]

                        var bestKB = -1
                        var bestDist = hRecord
                        var bestSignedD = 0.0
                        var bestT = 0.0
                        var bestNSeg = SIMD2<Double>(0, 1)

                        for kB in bucket {
                            let s0 = s + kB
                            let s1 = s + (kB + 1) % c
                            let p0 = positions[s0], p1 = positions[s1]
                            if pA.x < min(p0.x, p1.x) - hRecord || pA.x > max(p0.x, p1.x) + hRecord ||
                               pA.y < min(p0.y, p1.y) - hRecord || pA.y > max(p0.y, p1.y) + hRecord {
                                continue
                            }
                            let e = p1 - p0
                            let eLen = simd_length(e)
                            guard eLen > 1e-12 else { continue }
                            let nSeg = SIMD2<Double>(e.y / eLen, -e.x / eLen)

                            let (dist, t, _) = ContactIPCMath.pointToSegment(p: pA, a: p0, b: p1)
                            let signedD = simd_dot(pA - (p0 + t * e), nSeg)
                            if dist < bestDist && signedD > -0.015 {
                                bestDist = dist
                                bestSignedD = signedD
                                bestT = t
                                bestKB = kB
                                bestNSeg = nSeg
                            }
                        }

                        if bestKB >= 0 {
                            let kB1 = (bestKB + 1) % c
                            let s0 = s + bestKB
                            let s1 = s + kB1
                            activeSelfContacts.append(SelfContactRecord(vA: vA, s0: s0, s1: s1, t: bestT, normal: bestNSeg))
                            if bestDist < hSelf || bestSignedD < hSelf {
                                let rawPen = max(hSelf - bestSignedD, hSelf - bestDist)
                                let pen = min(0.0040 * linearSizeScale, rawPen * 0.78)
                                if pen > 1e-7 {
                                    let rawWA = 1.0 / max(masses[vA], 1e-6)
                                    let rawW0 = 1.0 / max(masses[s0], 1e-6)
                                    let rawW1 = 1.0 / max(masses[s1], 1e-6)
                                    var wA = nearWallMask[kA] ? 0.0 : rawWA
                                    var w0 = nearWallMask[bestKB] ? 0.0 : rawW0
                                    var w1 = nearWallMask[kB1] ? 0.0 : rawW1
                                    let c0 = 1.0 - bestT, c1 = bestT
                                    var denom = wA + c0 * c0 * w0 + c1 * c1 * w1
                                    if denom <= 1e-12 {
                                        wA = rawWA; w0 = rawW0; w1 = rawW1
                                        denom = wA + c0 * c0 * w0 + c1 * c1 * w1
                                    }
                                    if denom > 1e-12 {
                                        let lam = pen / denom
                                        if wA > 0.0 {
                                            selfDisp[kA] += (lam * wA) * bestNSeg
                                            selfWeight[kA] += 1.0
                                        }
                                        if w0 > 0.0 {
                                            selfDisp[bestKB] -= (lam * c0 * w0) * bestNSeg
                                            selfWeight[bestKB] += c0
                                        }
                                        if w1 > 0.0 {
                                            selfDisp[kB1] -= (lam * c1 * w1) * bestNSeg
                                            selfWeight[kB1] += c1
                                        }
                                        passMoved = true
                                    }
                                }
                            }
                        }
                    }
                }

                // A2. Precomputed interior thin-beam minimum-thickness cushion (weight-normalized Jacobi with Part A!)
                if hasInteriorPinch && runGeneralCrossing {
                    let hInt = 0.0019 * linearSizeScale
                    let hIntQuery = 0.009 * linearSizeScale
                    for kA in 18..<(c - 18) {
                        let bucket = interiorPinchBuckets[kA]
                        if bucket.isEmpty { continue }
                        let vA = s + kA
                        let pA = positions[vA]

                        var bestKB = -1
                        var bestSignedD = -hInt
                        var bestT = 0.0
                        var bestNSeg = SIMD2<Double>(0, 1)

                        for kB in bucket {
                            let s0 = s + kB
                            let s1 = s + (kB + 1) % c
                            let p0 = positions[s0], p1 = positions[s1]
                            if pA.x < min(p0.x, p1.x) - hIntQuery || pA.x > max(p0.x, p1.x) + hIntQuery ||
                               pA.y < min(p0.y, p1.y) - hIntQuery || pA.y > max(p0.y, p1.y) + hIntQuery {
                                continue
                            }
                            let e = p1 - p0
                            let eLen = simd_length(e)
                            guard eLen > 1e-12 else { continue }
                            var nSeg = SIMD2<Double>(e.y / eLen, -e.x / eLen)
                            let ge = lastFittedGoal[s1] - lastFittedGoal[s0]
                            let geLen = simd_length(ge)
                            if geLen > 1e-12 {
                                let gnSeg = SIMD2<Double>(ge.y / geLen, -ge.x / geLen)
                                if simd_dot(nSeg, gnSeg) < 0.0 { nSeg = -nSeg }
                            }
                            let (dist, t, _) = ContactIPCMath.pointToSegment(p: pA, a: p0, b: p1)
                            if dist >= hIntQuery { continue }
                            let signedD = simd_dot(pA - (p0 + t * e), nSeg)
                            if signedD > bestSignedD && signedD < 0.015 {
                                bestSignedD = signedD
                                bestT = t
                                bestKB = kB
                                bestNSeg = nSeg
                            }
                        }
                        if bestKB >= 0 {
                            let kB1 = (bestKB + 1) % c
                            let s0 = s + bestKB
                            let s1 = s + kB1
                            let dirIn = -bestNSeg
                            activeSelfContacts.append(SelfContactRecord(vA: vA, s0: s0, s1: s1, t: bestT, normal: dirIn))
                            let pen = min(0.0034 * linearSizeScale, (bestSignedD + hInt) * 0.72)
                            if pen > 1e-7 {
                                let rawWA = 1.0 / max(masses[vA], 1e-6)
                                let rawW0 = 1.0 / max(masses[s0], 1e-6)
                                let rawW1 = 1.0 / max(masses[s1], 1e-6)
                                var wA = nearWallMask[kA] ? 0.0 : rawWA
                                var w0 = nearWallMask[bestKB] ? 0.0 : rawW0
                                var w1 = nearWallMask[kB1] ? 0.0 : rawW1
                                let c0 = 1.0 - bestT, c1 = bestT
                                var denom = wA + c0 * c0 * w0 + c1 * c1 * w1
                                if denom <= 1e-12 {
                                    wA = rawWA; w0 = rawW0; w1 = rawW1
                                    denom = wA + c0 * c0 * w0 + c1 * c1 * w1
                                }
                                if denom > 1e-12 {
                                    let lam = pen / denom
                                    if wA > 0.0 {
                                        selfDisp[kA] += (lam * wA) * dirIn
                                        selfWeight[kA] += 1.0
                                    }
                                    if w0 > 0.0 {
                                        selfDisp[bestKB] -= (lam * c0 * w0) * dirIn
                                        selfWeight[bestKB] += c0
                                    }
                                    if w1 > 0.0 {
                                        selfDisp[kB1] -= (lam * c1 * w1) * dirIn
                                        selfWeight[kB1] += c1
                                    }
                                    passMoved = true
                                }
                            }
                        }
                    }
                }
            }

            // B. Fast chunk-AABB exact self-crossing resolver (zero-cost early-out when no segments cross!)
            if runGeneralCrossing {
                for ch in 0..<nChunks {
                    let ks = ch * chunkSz
                    let ke = min(c, ks + chunkSz)
                    var mnX = Double.infinity, mxX = -Double.infinity
                    var mnY = Double.infinity, mxY = -Double.infinity
                    for k in ks..<ke {
                        let p0 = positions[s + k]
                        let p1 = positions[s + (k + 1) % c]
                        if p0.x < mnX { mnX = p0.x }; if p0.x > mxX { mxX = p0.x }
                        if p1.x < mnX { mnX = p1.x }; if p1.x > mxX { mxX = p1.x }
                        if p0.y < mnY { mnY = p0.y }; if p0.y > mxY { mxY = p0.y }
                        if p1.y < mnY { mnY = p1.y }; if p1.y > mxY { mxY = p1.y }
                    }
                    cMinX[ch] = mnX - 0.001; cMaxX[ch] = mxX + 0.001
                    cMinY[ch] = mnY - 0.001; cMaxY[ch] = mxY + 0.001
                }

                let maxEject = 0.0060 * linearSizeScale
                let crossMargin = hasInteriorPinch ? 0.0015 : 0.0012
                for chA in 0..<nChunks {
                    let aStart = chA * chunkSz
                    let aEnd = min(c, aStart + chunkSz)
                    for chB in chA..<nChunks {
                        if cMaxX[chA] < cMinX[chB] || cMaxX[chB] < cMinX[chA] ||
                           cMaxY[chA] < cMinY[chB] || cMaxY[chB] < cMinY[chA] {
                            continue
                        }
                        let bStartBase = chB * chunkSz
                        let bEnd = min(c, bStartBase + chunkSz)
                        for kA in aStart..<aEnd {
                            let kA1 = (kA + 1) % c
                            let pA0 = positions[s + kA]
                            let pA1 = positions[s + kA1]
                            let aMinX = min(pA0.x, pA1.x), aMaxX = max(pA0.x, pA1.x)
                            let aMinY = min(pA0.y, pA1.y), aMaxY = max(pA0.y, pA1.y)
                            let bStart = (chA == chB) ? (kA + 2) : bStartBase
                            if bStart >= bEnd { continue }
                            for kB in bStart..<bEnd {
                                let cycDist = min(kB - kA, c - (kB - kA))
                                if cycDist < 2 { continue }
                                let kB1 = (kB + 1) % c
                                let pB0 = positions[s + kB]
                                let pB1 = positions[s + kB1]
                                if aMaxX < min(pB0.x, pB1.x) || max(pB0.x, pB1.x) < aMinX ||
                                   aMaxY < min(pB0.y, pB1.y) || max(pB0.y, pB1.y) < aMinY {
                                    continue
                                }
                                guard ContactIPCMath.segmentsCross(pA0, pA1, pB0, pB1) else { continue }
                                hadCrossingThisPass = true
                                passMoved = true

                                if cycDist <= 8 {
                                    let fwdSpan = (kB1 - kA + c) % c
                                    let bwdSpan = (kA - kB1 + c) % c
                                    let arcStart = fwdSpan <= bwdSpan ? kA : kB1
                                    let arcSpan = min(fwdSpan, bwdSpan)
                                    if arcSpan >= 2 && arcSpan <= 10 {
                                        let pStart = positions[s + arcStart]
                                        let pEnd = positions[s + (arcStart + arcSpan) % c]
                                        for step in 1..<arcSpan {
                                            let kk = (arcStart + step) % c
                                            if kk <= 2 || kk >= c - 3 { continue }
                                            let u = Double(step) / Double(arcSpan)
                                            let chordPt = pStart + u * (pEnd - pStart)
                                            selfDisp[kk] += 0.65 * (chordPt - positions[s + kk])
                                            selfWeight[kk] += 1.0
                                        }
                                        if pass == 0 {
                                            let midK = (arcStart + arcSpan / 2) % c
                                            let eChord = pEnd - pStart
                                            let ecLen = simd_length(eChord)
                                            if ecLen > 1e-12 {
                                                let nC = SIMD2<Double>(eChord.y / ecLen, -eChord.x / ecLen)
                                                activeSelfContacts.append(SelfContactRecord(vA: s + midK, s0: s + arcStart, s1: s + (arcStart + arcSpan) % c, t: 0.5, normal: nC))
                                            }
                                        }
                                    }
                                } else {
                                    let eA = pA1 - pA0
                                    let eB = pB1 - pB0
                                    let lenA = simd_length(eA), lenB = simd_length(eB)
                                    guard lenA > 1e-12 && lenB > 1e-12 else { continue }
                                    let nA = SIMD2<Double>(eA.y / lenA, -eA.x / lenA)
                                    let nB = SIMD2<Double>(eB.y / lenB, -eB.x / lenB)

                                    let gA0 = lastFittedGoal[s + kA], gA1 = lastFittedGoal[s + kA1]
                                    let gB0 = lastFittedGoal[s + kB], gB1 = lastFittedGoal[s + kB1]
                                    let geA = gA1 - gA0, geB = gB1 - gB0
                                    let gLenA = simd_length(geA), gLenB = simd_length(geB)
                                    guard gLenA > 1e-12 && gLenB > 1e-12 else { continue }
                                    let gnA = SIMD2<Double>(geA.y / gLenA, -geA.x / gLenA)
                                    let gnB = SIMD2<Double>(geB.y / gLenB, -geB.x / gLenB)
                                    let gMidA = 0.5 * (gA0 + gA1), gMidB = 0.5 * (gB0 + gB1)
                                    let dAB = gMidB - gMidA
                                    let dABLen = simd_length(dAB)
                                    let uAB = dABLen > 1e-9 ? (dAB / dABLen) : gnA
                                    let probe = min(0.008 * linearSizeScale, 0.30 * dABLen)
                                    let sideA = pointInGoalOuter(gMidB - probe * uAB) ? -1.0 : 1.0
                                    let sideB = pointInGoalOuter(gMidA + probe * uAB) ? -1.0 : 1.0
                                    let wantA = sideA * gnB
                                    let wantB = sideB * gnA
                                    let dotAB = simd_dot(nB, wantA)
                                    let dirA = abs(dotAB) >= 0.25 ? (dotAB >= 0.0 ? nB : -nB) : wantA
                                    let dotBA = simd_dot(nA, wantB)
                                    let dirB = abs(dotBA) >= 0.25 ? (dotBA >= 0.0 ? nA : -nA) : wantB

                                    let pinA = nearWallMask[kA] || nearWallMask[kA1]
                                    let pinB = nearWallMask[kB] || nearWallMask[kB1]
                                    let shareA = (pinB && !pinA) ? 1.0 : 0.72
                                    let reactB = (pinB && !pinA) ? 0.20 : 0.50
                                    let shareB = (pinA && !pinB) ? 1.0 : 0.72
                                    let reactA = (pinA && !pinB) ? 0.20 : 0.50

                                    let cA0 = simd_dot(pA0 - pB0, dirA)
                                    let cA1 = simd_dot(pA1 - pB0, dirA)
                                    if cA0 < 0.0 {
                                        let mag = min(maxEject, -cA0 + crossMargin)
                                        let push = (mag * shareA) * dirA
                                        selfDisp[kA] += push; selfWeight[kA] += 1.0
                                        let back = (mag * reactB) * dirA
                                        selfDisp[kB] -= back; selfWeight[kB] += 0.5
                                        selfDisp[kB1] -= back; selfWeight[kB1] += 0.5
                                        if pass == 0 {
                                            activeSelfContacts.append(SelfContactRecord(vA: s + kA, s0: s + kB, s1: s + kB1, t: 0.5, normal: dirA))
                                        }
                                    }
                                    if cA1 < 0.0 {
                                        let mag = min(maxEject, -cA1 + crossMargin)
                                        let push = (mag * shareA) * dirA
                                        selfDisp[kA1] += push; selfWeight[kA1] += 1.0
                                        let back = (mag * reactB) * dirA
                                        selfDisp[kB] -= back; selfWeight[kB] += 0.5
                                        selfDisp[kB1] -= back; selfWeight[kB1] += 0.5
                                        if pass == 0 {
                                            activeSelfContacts.append(SelfContactRecord(vA: s + kA1, s0: s + kB, s1: s + kB1, t: 0.5, normal: dirA))
                                        }
                                    }
                                    let cB0 = simd_dot(pB0 - pA0, dirB)
                                    let cB1 = simd_dot(pB1 - pA0, dirB)
                                    if cB0 < 0.0 {
                                        let mag = min(maxEject, -cB0 + crossMargin)
                                        let push = (mag * shareB) * dirB
                                        selfDisp[kB] += push; selfWeight[kB] += 1.0
                                        let back = (mag * reactA) * dirB
                                        selfDisp[kA] -= back; selfWeight[kA] += 0.5
                                        selfDisp[kA1] -= back; selfWeight[kA1] += 0.5
                                        if pass == 0 {
                                            activeSelfContacts.append(SelfContactRecord(vA: s + kB, s0: s + kA, s1: s + kA1, t: 0.5, normal: dirB))
                                        }
                                    }
                                    if cB1 < 0.0 {
                                        let mag = min(maxEject, -cB1 + crossMargin)
                                        let push = (mag * shareB) * dirB
                                        selfDisp[kB1] += push; selfWeight[kB1] += 1.0
                                        let back = (mag * reactA) * dirB
                                        selfDisp[kA] -= back; selfWeight[kA] += 0.5
                                        selfDisp[kA1] -= back; selfWeight[kA1] += 0.5
                                        if pass == 0 {
                                            activeSelfContacts.append(SelfContactRecord(vA: s + kB1, s0: s + kA, s1: s + kA1, t: 0.5, normal: dirB))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            if passMoved {
                commitSelfDisp(maxDisp: hadCrossingThisPass ? maxSelfDispCross : maxSelfDispBase)
            }
            if !hadCrossingThisPass { break }
        }
    }

    /// Standalone single-balloon step (convenience wrapper over `SolverV3World`).
    @discardableResult
    public func step(
        dt: Double,
        walls: [WallObstacleV3],
        maxNewton: Int = 6
    ) -> (newtonIters: Int, pcgIters: Int, minWallMM: Double, maxLambda: Double) {
        let world = SolverV3World(balloons: [self])
        world.step(dt: dt, walls: walls, maxNewton: maxNewton)
        var minW = 1.0
        if !walls.isEmpty {
            for wall in walls {
                for p in positions { minW = min(minW, wall.evaluate(p).distance) }
            }
        }
        var maxLam = 0.0
        for lp in loops {
            for k in 0..<lp.count {
                let i = lp.start + k, j = lp.start + (k + 1) % lp.count
                let d = positions[j] - positions[i]
                let len = sqrt(d.x * d.x + d.y * d.y)
                maxLam = max(maxLam, len / restEdgeLengths[i])
            }
        }
        return (lastNewtonIters, lastPCGIters, minW * 1000.0, maxLam)
    }

    // MARK: - Wet-Cavity Hydrostatics & Slosh Pendulum

    /// Solves the exact tilted waterline inside all loops (outer CCW minus holes CW),
    /// integrates outward hydrostatic boundary pressure onto `externalForces` (Divergence Theorem
    /// produces exact net downward water weight with zero double-counted body gravity),
    /// updates 1st-order slosh pendulum tilt from lateral COM acceleration, and distributes
    /// submerged liquid inertial mass smoothly into `masses`.
    public func updateHydrostaticsAndMasses(dt: Double, gravity: Double) {
        let n = vertexCount
        guard waterArea > 1e-9, n >= 3 else {
            if masses.count == baseMasses.count { masses = baseMasses }
            lastWaterFillFraction = 0.0
            lastWaterlineWidth = 0.0
            sloshWaveAmp = 0.0
            sloshTilt = 0.0
            sloshTiltVel = 0.0
            hasPrevComVelocity = false
            return
        }

        // Compute current net area & COM velocity
        var netA = 0.0
        for lp in loops where lp.count >= 3 {
            var a2 = 0.0
            for k in 0..<lp.count {
                let p = positions[lp.start + k]
                let q = positions[lp.start + (k + 1) % lp.count]
                a2 += p.x * q.y - q.x * p.y
            }
            netA += 0.5 * a2
        }
        netA = max(netA, 1e-6)
        let targetWaterArea = isPureWater ? netA : min(waterArea, (waterVolumeM3 == nil ? 0.94 : 1.0) * netA)

        var mTot = 0.0
        var vCom = SIMD2<Double>.zero
        for i in 0..<n {
            mTot += masses[i]
            vCom += masses[i] * velocities[i]
        }
        vCom = mTot > 1e-12 ? (vCom / mTot) : .zero

        // Update 1st-order slosh pendulum from horizontal COM acceleration
        let gMag = max(abs(gravity), 0.5)
        let nUp0 = gravity >= 0.0 ? SIMD2<Double>(0.0, 1.0) : SIMD2<Double>(0.0, -1.0)
        let tAxis0 = SIMD2<Double>(nUp0.y, -nUp0.x)
        var horizAccel = 0.0
        if hasPrevComVelocity && dt > 1e-5 {
            let dvCom = (vCom - prevComVelocity) / dt
            horizAccel = max(-15.0, min(15.0, dvCom.x * tAxis0.x + dvCom.y * tAxis0.y))
        }
        prevComVelocity = vCom
        hasPrevComVelocity = true

        if isPureWater {
            sloshTilt = 0.0
            sloshTiltVel = 0.0
            hasPrevComVelocity = false
        } else if dt > 0.0 {
            let width = max(lastWaterlineWidth, 0.04)
            let omega0 = min(14.0, max(2.0, sqrt(gMag * Double.pi / width)))
            let zeta = 0.35
            let targetEq = -atan(horizAccel / gMag)
            let tiltAccel = omega0 * omega0 * (targetEq - sloshTilt) - 2.0 * zeta * omega0 * sloshTiltVel
            sloshTiltVel += tiltAccel * dt
            sloshTilt += sloshTiltVel * dt
            if sloshTilt > 0.38 {
                sloshTilt = 0.38
                sloshTiltVel = min(0.0, sloshTiltVel)
            } else if sloshTilt < -0.38 {
                sloshTilt = -0.38
                sloshTiltVel = max(0.0, sloshTiltVel)
            }
        }

        let cs = cos(sloshTilt)
        let sn = sin(sloshTilt)
        let nUp = gravity >= 0.0 ? SIMD2<Double>(-sn, cs) : SIMD2<Double>(sn, -cs)
        let tAxis = SIMD2<Double>(nUp.y, -nUp.x)

        var hMin = Double.infinity
        var hMax = -Double.infinity
        for p in positions {
            let h = p.x * nUp.x + p.y * nUp.y
            hMin = min(hMin, h)
            hMax = max(hMax, h)
        }

        func submergedStats(at h: Double) -> (area: Double, minT: Double, maxT: Double, hasChord: Bool) {
            var totalArea = 0.0
            var minT = Double.infinity
            var maxT = -Double.infinity
            var hasChord = false

            for lp in loops where lp.count >= 3 {
                var poly: [SIMD2<Double>] = []
                poly.reserveCapacity(lp.count + 4)
                for k in 0..<lp.count {
                    let a = positions[lp.start + k]
                    let b = positions[lp.start + (k + 1) % lp.count]
                    let ha = a.x * nUp.x + a.y * nUp.y - h
                    let hb = b.x * nUp.x + b.y * nUp.y - h
                    let inA = ha <= 0.0
                    let inB = hb <= 0.0
                    if inA { poly.append(a) }
                    if inA != inB {
                        let denom = ha - hb
                        let u = abs(denom) > 1e-12 ? (ha / denom) : 0.5
                        let ix = a + u * (b - a)
                        poly.append(ix)
                        let tc = ix.x * tAxis.x + ix.y * tAxis.y
                        minT = min(minT, tc)
                        maxT = max(maxT, tc)
                        hasChord = true
                    }
                }
                if poly.count >= 3 {
                    var a2 = 0.0
                    for k in 0..<poly.count {
                        let p = poly[k]
                        let q = poly[(k + 1) % poly.count]
                        a2 += p.x * q.y - q.x * p.y
                    }
                    totalArea += 0.5 * a2
                }
            }
            return (max(0.0, totalArea), minT, maxT, hasChord)
        }

        let hWater: Double
        if isPureWater {
            // All edges are submerged. No air pocket, wave or waterline search.
            hWater = hMax
            lastWaterlineOrigin = nUp * hWater
            lastWaterlineWidth = 0.0
            sloshWaveAmp = 0.0
        } else {
            var lo = hMin
            var hi = hMax
            for _ in 0..<24 {
                let mid = 0.5 * (lo + hi)
                if submergedStats(at: mid).area < targetWaterArea {
                    lo = mid
                } else {
                    hi = mid
                }
            }
            hWater = 0.5 * (lo + hi)
            let stats = submergedStats(at: hWater)
            let cent = areaCentroid()
            let fallbackT = cent.x * tAxis.x + cent.y * tAxis.y
            let midT = stats.hasChord ? 0.5 * (stats.minT + stats.maxT) : fallbackT
            let widthNow = stats.hasChord ? max(stats.maxT - stats.minT, 0.02) : 0.10
            lastWaterlineOrigin = tAxis * midT + nUp * hWater
            lastWaterlineWidth = widthNow
            sloshWaveAmp = min(0.015, 0.22 * widthNow * abs(sloshTilt))
        }
        lastWaterlineNormal = nUp
        lastWaterFillFraction = min(1.0, max(0.0, targetWaterArea / netA))

        // Outward hydrostatic boundary pressure integrated along every submerged loop edge
        let totalWaterMass: Double
        let pgDepth: Double
        if let waterVolumeM3 {
            // Keep weight and inertia tied to the captured volume even when contact changes net area.
            totalWaterMass = waterDensity * waterVolumeM3
            pgDepth = totalWaterMass * abs(gravity) / targetWaterArea
        } else {
            let rhoScale = waterDensity * (0.35 + 0.65 * min(1.0, max(0.0, effectiveTensionScale())))
            totalWaterMass = rhoScale * targetWaterArea * gas.depthEff
            pgDepth = rhoScale * abs(gravity) * gas.depthEff
        }
        if pgDepth > 0.0 {
            for lp in loops where lp.count >= 3 {
                for k in 0..<lp.count {
                    let i = lp.start + k
                    let j = lp.start + (k + 1) % lp.count
                    let pi = positions[i]
                    let pj = positions[j]
                    let di = hWater - (pi.x * nUp.x + pi.y * nUp.y)
                    let dj = hWater - (pj.x * nUp.x + pj.y * nUp.y)
                    if di <= 0.0 && dj <= 0.0 { continue }

                    let edge = pj - pi
                    let edgeLen = sqrt(edge.x * edge.x + edge.y * edge.y)
                    if edgeLen <= 1e-12 { continue }
                    let nOut = SIMD2<Double>(edge.y, -edge.x) / edgeLen

                    let u0: Double
                    let u1: Double
                    let d0: Double
                    let d1: Double
                    if di >= 0.0 && dj >= 0.0 {
                        u0 = 0.0; u1 = 1.0; d0 = di; d1 = dj
                    } else if di > 0.0 {
                        let uCross = max(0.0, min(1.0, di / (di - dj)))
                        u0 = 0.0; u1 = uCross; d0 = di; d1 = 0.0
                    } else {
                        let uCross = max(0.0, min(1.0, -di / (dj - di)))
                        u0 = uCross; u1 = 1.0; d0 = 0.0; d1 = dj
                    }

                    let segLen = (u1 - u0) * edgeLen
                    let fMag = pgDepth * 0.5 * (d0 + d1) * segLen
                    let fVec = fMag * nOut
                    let uMid = 0.5 * (u0 + u1)
                    externalForces[i] += (1.0 - uMid) * fVec
                    externalForces[j] += uMid * fVec
                }
            }
        }

        // Smooth inertial water mass distribution (96% depth-weighted submerged + 4% uniform conditioning floor)
        var wSubSum = 0.0
        var subW = [Double](repeating: 0.0, count: n)
        for i in 0..<n {
            let d = max(0.0, hWater - (positions[i].x * nUp.x + positions[i].y * nUp.y))
            let w = d * dualRestLength[i]
            subW[i] = w
            wSubSum += w
        }
        let uniPerVert = (0.04 * totalWaterMass) / Double(n)
        if wSubSum > 1e-12 {
            let subMassTotal = 0.96 * totalWaterMass
            for i in 0..<n {
                masses[i] = baseMasses[i] + uniPerVert + subMassTotal * (subW[i] / wSubSum)
            }
        } else {
            let perVert = totalWaterMass / Double(n)
            for i in 0..<n {
                masses[i] = baseMasses[i] + perVert
            }
        }
    }

    // MARK: - Runtime World Helpers (Size Scaling, Translation & Snapshot Geometry)

    public func vertexCentroid() -> SIMD2<Double> {
        guard vertexCount > 0 else { return .zero }
        var sum = SIMD2<Double>.zero
        for p in positions { sum += p }
        return sum / Double(vertexCount)
    }

    public func areaCentroid() -> SIMD2<Double> {
        guard let ref = positions.first else { return .zero }
        var area = 0.0
        var mx = 0.0
        var my = 0.0
        for (lIdx, lp) in loops.enumerated() where lp.count >= 3 {
            var a = 0.0, cx = 0.0, cy = 0.0
            for k in 0..<lp.count {
                let p = positions[lp.start + k]
                let q = positions[lp.start + (k + 1) % lp.count]
                let px = p.x - ref.x, py = p.y - ref.y
                let qx = q.x - ref.x, qy = q.y - ref.y
                let cross = px * qy - qx * py
                a += cross; cx += (px + qx) * cross; cy += (py + qy) * cross
            }
            let sign = (lIdx == 0 ? 1.0 : -1.0) * (a < 0 ? -1.0 : 1.0)
            area += sign * a * 0.5
            mx += sign * cx / 6.0
            my += sign * cy / 6.0
        }
        guard area.isFinite, abs(area) > 1e-12 else { return vertexCentroid() }
        return SIMD2(ref.x + mx / area, ref.y + my / area)
    }

    public func translate(by delta: SIMD2<Double>) {
        guard delta.x != 0.0 || delta.y != 0.0 else { return }
        for i in 0..<vertexCount {
            positions[i] += delta
            xCur[i] += delta
            xTilde[i] += delta
            xTry[i] += delta
            lastFittedGoal[i] += delta
        }
    }

    public func setLinearSizeScale(_ newScale: Double) {
        let clamped = min(max(newScale.isFinite ? newScale : 1.0, 0.25), 4.0)
        guard abs(clamped - linearSizeScale) > 1e-6 else { return }
        let ratio = clamped / linearSizeScale
        linearSizeScale = clamped

        for i in 0..<vertexCount {
            restPositions[i] = unscaledRestPositions[i] * clamped
            restEdgeLengths[i] = unscaledRestEdgeLengths[i] * clamped
            dualRestLength[i] = unscaledDualRestLength[i] * clamped
            refDeflated[i] = unscaledRefDeflated[i] * clamped
            refStandard[i] = unscaledRefStandard[i] * clamped
            refMax[i] = unscaledRefMax[i] * clamped
            baseMasses[i] = unscaledBaseMasses[i] * (clamped * clamped)
        }
        restOuterArea = unscaledRestOuterArea * (clamped * clamped)
        restHoleAreas = unscaledRestHoleAreas.map { $0 * (clamped * clamped) }
        restNetArea = unscaledRestNetArea * (clamped * clamped)
        for i in 0..<knotPairs.count where i < unscaledKnotPairs.count {
            knotPairs[i].restDist = unscaledKnotPairs[i].restDist * clamped
        }
        recomputeReferenceAreas()
        if waterArea > 1e-9 {
            waterArea *= ratio * ratio
        } else {
            masses = baseMasses
        }

        let center = areaCentroid()
        for i in 0..<vertexCount {
            positions[i] = center + (positions[i] - center) * ratio
            xCur[i] = positions[i]
            xTilde[i] = positions[i]
            xTry[i] = positions[i]
            lastFittedGoal[i] = center + (lastFittedGoal[i] - center) * ratio
        }
        let volScale = ratio * ratio * ratio
        if let volume = waterVolumeM3 { waterVolumeM3 = volume * volScale }
        totalMoles *= volScale
        for k in 0..<gas.nodeMoles.count {
            gas.nodeMoles[k] *= volScale
        }
        if waterArea > 1e-9 {
            updateHydrostaticsAndMasses(dt: 0.0, gravity: gravityAccel)
        }
        cachedMolesKeyScale = -1.0
        cachedGoalMoles = -1.0
    }

    public func buildSnapshotGeometry() -> (
        vertices: [SIMD2<Float>],
        loopSizes: [Int],
        lambdaPerVertex: [Float],
        nozzle: NozzleSnapshot,
        centroid: SIMD2<Float>,
        areaCentroid: SIMD2<Float>,
        netArea: Double,
        volume3D: Double
    ) {
        let n = vertexCount
        var verts = [SIMD2<Float>](repeating: .zero, count: n)
        var lamPerVert = [Float](repeating: 1.0, count: n)
        var cSum = SIMD2<Double>.zero

        for i in 0..<n {
            let p = positions[i]
            verts[i] = SIMD2<Float>(Float(p.x), Float(p.y))
            cSum += p
            let prev = edgePrev[i]
            let next = edgeNext[i]
            let l1 = simd_length(p - positions[prev]) / max(restEdgeLengths[prev], 1e-8)
            let l2 = simd_length(positions[next] - p) / max(restEdgeLengths[i], 1e-8)
            lamPerVert[i] = Float(min(0.5 * (l1 + l2), material.lambdaMax))
        }

        let oc = loops.first?.count ?? n
        let loopSizes = loops.isEmpty ? [n] : loops.map(\.count)
        let kA = nozzle.knot.first ?? max(0, oc - 2)
        let kB = nozzle.knot.last ?? min(n - 1, 1)
        let lA = nozzle.lips.first ?? max(0, oc - 1)
        let lB = nozzle.lips.last ?? 0
        let knotMid = 0.5 * (positions[min(kA, n - 1)] + positions[min(kB, n - 1)])
        let lipMid = 0.5 * (positions[min(lA, n - 1)] + positions[min(lB, n - 1)])
        let lipWidth = Float(simd_length(positions[min(lA, n - 1)] - positions[min(lB, n - 1)]))
        var axis = lipMid - knotMid
        let aLen = simd_length(axis)
        if aLen > 1e-8 {
            axis /= aLen
        } else {
            axis = SIMD2(nozzle.axis.x, nozzle.axis.y)
        }
        let nozSnap = NozzleSnapshot(
            base: SIMD2<Float>(Float(knotMid.x), Float(knotMid.y)),
            axis: SIMD2<Float>(Float(axis.x), Float(axis.y)),
            isTied: isTied,
            lipWidth: lipWidth
        )

        var outerA = 0.0
        var holeAreas: [Double] = []
        for (lIdx, lp) in loops.enumerated() where lp.count >= 3 {
            var a = 0.0
            for k in 0..<lp.count {
                let p = positions[lp.start + k]
                let q = positions[lp.start + (k + 1) % lp.count]
                a += p.x * q.y - q.x * p.y
            }
            if lIdx == 0 {
                outerA = max(0.5 * a, 1e-8)
            } else {
                holeAreas.append(max(-0.5 * a, 0.0))
            }
        }
        let netA = max(outerA - holeAreas.reduce(0.0, +), 1e-8)
        let effNetA = effectiveCoupledArea(outer: outerA, holes: holeAreas)
        let vol3D = gas.cV * effNetA * sqrt(effNetA)
        let vCent = cSum / Double(max(1, n))
        let aCent = areaCentroid()
        return (
            verts,
            loopSizes,
            lamPerVert,
            nozSnap,
            SIMD2<Float>(Float(vCent.x), Float(vCent.y)),
            SIMD2<Float>(Float(aCent.x), Float(aCent.y)),
            netA,
            vol3D
        )
    }
}
