import Foundation
import simd
import BalloonCore

extension SolverV3World {
    func resolveWalls(for bi: Int, walls: [WallObstacleV3], dt: Double, recordContacts: Bool) {
        guard !walls.isEmpty else { return }
        let b = balloons[bi]
        let nVerts = b.vertexCount
        guard nVerts > 0 else { return }

        // Conservative per-balloon AABB broadphase: skips 90-95% of desktop window SDF evaluations
        // with zero behavioral change (exact same contacts for every potentially reachable wall).
        var bMinX = Double.infinity, bMaxX = -Double.infinity
        var bMinY = Double.infinity, bMaxY = -Double.infinity
        for p in b.positions {
            if p.x < bMinX { bMinX = p.x }; if p.x > bMaxX { bMaxX = p.x }
            if p.y < bMinY { bMinY = p.y }; if p.y > bMaxY { bMaxY = p.y }
        }
        var activeWalls: [WallObstacleV3] = []
        activeWalls.reserveCapacity(min(walls.count, 8))
        for w in walls {
            let margin = w.isMovingWindow ? 0.06 : 0.015
            if w.mayOverlapAABB(minX: bMinX, maxX: bMaxX, minY: bMinY, maxY: bMaxY, margin: margin) {
                activeWalls.append(w)
            }
        }
        guard !activeWalls.isEmpty else { return }

        let xPrev = prevPositions[bi]
        let mu = max(0.0, windowFriction)
        // Only apply rigid static vertex lock when the whole balloon is nearly at rest;
        // during dynamic drops or squeezes, smooth Coulomb friction prevents boundary pinch kinks.
        var bodyVCom = SIMD2<Double>.zero
        var bodyMSum = 0.0
        let masses = b.masses
        let prevVel = prevVelocities[bi]
        for i in 0..<nVerts {
            bodyMSum += masses[i]
            bodyVCom += masses[i] * prevVel[i]
        }
        let bodySpeed = bodyMSum > 1e-12 ? simd_length(bodyVCom / bodyMSum) : 0.0
        var touchedByPeer = false
        for i in 0..<nVerts where stepPairTouched[bi][i] {
            touchedByPeer = true
            break
        }
        if !touchedByPeer {
            for pc in pairContacts where pc.bodyA == bi || pc.bodyB == bi {
                touchedByPeer = true
                break
            }
        }
        let allowStaticLock = bodySpeed < 0.045 && !b.grabSpringActive && !touchedByPeer
        let gravLoad = allowStaticLock ? (0.00004 + 0.8 * 9.81 * dt * dt) : 0.0

        if hitVertMaskScratch.count < nVerts {
            hitVertMaskScratch = [Bool](repeating: false, count: nVerts)
            hitNormsScratch = [SIMD2<Double>](repeating: .zero, count: nVerts)
        }

        for (wIdx, w) in activeWalls.enumerated() {
            if recordContacts && w.isMovingWindow {
                var maxPen = 0.0
                var avgN = SIMD2<Double>.zero
                var hitCount = 0
                for i in 0..<nVerts {
                    let (d, n) = w.evaluate(b.positions[i])
                    if d < 0.0 {
                        let pen = -d
                        if pen > maxPen { maxPen = pen }
                        avgN += n
                        hitCount += 1
                    }
                }
                if maxPen > 0.012 && hitCount > 0 {
                    let nLen = simd_length(avgN)
                    if nLen > 1e-6 {
                        let pushDir = avgN / nLen
                        let shift = (0.55 * maxPen) * pushDir
                        var blockedByOther = false
                        for (owIdx, other) in activeWalls.enumerated() where owIdx != wIdx {
                            for i in 0..<nVerts {
                                if other.evaluate(b.positions[i] + shift).distance < 0.0 {
                                    blockedByOther = true
                                    break
                                }
                            }
                            if blockedByOther { break }
                        }
                        if !blockedByOther {
                            for i in 0..<nVerts {
                                b.positions[i] += shift
                            }
                        }
                    }
                }
            }

            let wallVel = w.velocity
            let wallStep = wallVel * dt
            let checkWallOrder: Bool = {
                switch w {
                case .roundedRect, .halfPlane: return true
                default: return w.isMovingWindow
                }
            }()
            if checkWallOrder && recordContacts {
                for i in 0..<nVerts { hitVertMaskScratch[i] = false }
            }

            for i in 0..<nVerts {
                let (d, n) = w.evaluate(b.positions[i])
                if d < 0.0 {
                    let pen = -d + 2e-5
                    b.positions[i] += pen * n

                    if checkWallOrder && recordContacts {
                        hitVertMaskScratch[i] = true
                        hitNormsScratch[i] = n
                    }

                    if mu > 0.0 && recordContacts {
                        let dxRel = (b.positions[i] - xPrev[i]) - wallStep
                        let dn = dxRel.x * n.x + dxRel.y * n.y
                        let dxTan = dxRel - dn * n
                        let tanLen = sqrt(dxTan.x * dxTan.x + dxTan.y * dxTan.y)
                        if tanLen > 1e-12 {
                            let maxFric = mu * (pen * 2.2 + gravLoad)
                            let tanSpeed = tanLen / max(dt, 1e-6)
                            let scale: Double
                            if allowStaticLock && tanSpeed < 0.05 && tanLen <= maxFric * 2.5 {
                                scale = 1.0
                            } else {
                                scale = min(1.0, maxFric / tanLen)
                            }
                            b.positions[i] -= scale * dxTan
                        }
                    }
                    if recordContacts {
                        wallContacts[bi].append(WallContact(vertex: i, normal: n, wallVel: wallVel))
                        stepWallTouched[bi][i] = true
                    }
                }
            }

            if checkWallOrder, recordContacts, let outer = b.loops.first, outer.count >= 4 {
                enforceWindowMaterialOrder(
                    positions: &b.positions,
                    masses: b.masses,
                    outerStart: outer.start,
                    outerCount: outer.count,
                    hitMask: hitVertMaskScratch,
                    hitNorms: hitNormsScratch,
                    isGrabbed: b.grabSpringActive
                )
                for i in 0..<nVerts where hitVertMaskScratch[i] {
                    let (d, n) = w.evaluate(b.positions[i])
                    if d < 0.0 {
                        b.positions[i] += (-d + 2e-5) * n
                    }
                }
            }
        }
        // Corner closure: if tangential friction or wall material-order fairing on a later wall slid a vertex
        // slightly past an earlier wall (e.g. floor + side wall corner), re-project cleanly to strict d >= 0.
        if activeWalls.count >= 2 && recordContacts {
            for w in activeWalls {
                for i in 0..<nVerts {
                    let (d, n) = w.evaluate(b.positions[i])
                    if d < 0.0 {
                        b.positions[i] += (-d + 2e-5) * n
                    }
                }
            }
        }
    }

    func enforceWindowMaterialOrder(
        positions: inout [SIMD2<Double>],
        masses: [Double],
        outerStart: Int,
        outerCount: Int,
        hitMask: [Bool],
        hitNorms: [SIMD2<Double>],
        isGrabbed: Bool
    ) {
        let isKnotOverhang: (Int) -> Bool = { k in k <= 3 || k >= outerCount - 4 }
        var startOffset = -1
        for k in 0..<outerCount where !hitMask[outerStart + k] || isKnotOverhang(k) {
            startOffset = k
            break
        }
        if startOffset < 0 { return }

        var idx = 0
        while idx < outerCount {
            let k = (startOffset + idx) % outerCount
            let vi = outerStart + k
            guard hitMask[vi] && !isKnotOverhang(k) else { idx += 1; continue }

            var nPrev = hitNorms[vi]
            var run: [Int] = [vi]
            idx += 1
            while idx < outerCount {
                let kNext = (startOffset + idx) % outerCount
                let vn = outerStart + kNext
                guard hitMask[vn] && !isKnotOverhang(kNext) else { break }
                let nn = hitNorms[vn]
                if (nn.x * nPrev.x + nn.y * nPrev.y) <= 0.65 { break }
                run.append(vn)
                nPrev = nn
                idx += 1
            }
            guard run.count >= 2 else { continue }

            // Cumulative local tangential arc coordinate wraps smoothly around rounded window corners
            var sVals = [Double](repeating: 0.0, count: run.count)
            var ordered = true
            for r in 1..<run.count {
                let np = hitNorms[run[r - 1]]
                let nc = hitNorms[run[r]]
                let tPrev = SIMD2<Double>(np.y, -np.x)
                let tCur = SIMD2<Double>(nc.y, -nc.x)
                let tSum = tPrev + tCur
                let tSumLen = simd_length(tSum)
                let tMid = tSumLen > 1e-8 ? (tSum / tSumLen) : tCur
                sVals[r] = sVals[r - 1] + simd_dot(positions[run[r]] - positions[run[r - 1]], tMid)
                if sVals[r] < sVals[r - 1] - 1e-6 {
                    ordered = false
                }
            }
            if !ordered {
                struct Block { var sumWS: Double; var sumW: Double; var start: Int; var end: Int }
                var blocks: [Block] = []
                blocks.reserveCapacity(run.count)
                for r in 0..<run.count {
                    let w = max(masses[run[r]], 1e-6)
                    blocks.append(Block(sumWS: w * sVals[r], sumW: w, start: r, end: r))
                    while blocks.count >= 2 {
                        let bLast = blocks[blocks.count - 1]
                        let bPrev = blocks[blocks.count - 2]
                        if bPrev.sumWS / bPrev.sumW > bLast.sumWS / bLast.sumW {
                            blocks[blocks.count - 2] = Block(
                                sumWS: bPrev.sumWS + bLast.sumWS,
                                sumW: bPrev.sumW + bLast.sumW,
                                start: bPrev.start,
                                end: bLast.end
                            )
                            blocks.removeLast()
                        } else {
                            break
                        }
                    }
                }
                for blk in blocks {
                    let targetS = blk.sumWS / blk.sumW
                    for r in blk.start...blk.end {
                        let v = run[r]
                        let nc = hitNorms[v]
                        let tCur = SIMD2<Double>(nc.y, -nc.x)
                        let delta = targetS - sVals[r]
                        positions[v] += delta * tCur
                    }
                }
            }

            // Gentle 1-pass fairing along interior contact run vertices when grabbed, re-ordered, or wrapping a corner
            let nStart = hitNorms[run[0]], nEnd = hitNorms[run[run.count - 1]]
            let wrapsCorner = (nStart.x * nEnd.x + nStart.y * nEnd.y) < 0.96
            if run.count >= 3 && (isGrabbed || !ordered || wrapsCorner) {
                var faired = run.map { positions[$0] }
                for r in 1..<(run.count - 1) {
                    let mid = 0.5 * (positions[run[r - 1]] + positions[run[r + 1]])
                    faired[r] = positions[run[r]] + 0.22 * (mid - positions[run[r]])
                }
                for r in 1..<(run.count - 1) {
                    positions[run[r]] = faired[r]
                }
            }
        }
    }

    func smoothPairContactSeams(passes: Int = 3, tangentialWeight: Double = 0.24) {
        for bi in 0..<balloons.count {
            let b = balloons[bi]
            guard let outer = b.loops.first, outer.count >= 12 else { continue }
            let outerStart = outer.start, outerCount = outer.count
            let isKnotOverhang: (Int) -> Bool = { k in k <= 3 || k >= outerCount - 4 }

            var startOffset = -1
            for k in 0..<outerCount where !pairHitMask[bi][outerStart + k] || isKnotOverhang(k) {
                startOffset = k
                break
            }
            if startOffset < 0 { continue }

            var idx = 0
            while idx < outerCount {
                let k = (startOffset + idx) % outerCount
                let vi = outerStart + k
                guard pairHitMask[bi][vi] && !isKnotOverhang(k) && pairHitCount[bi][vi] > 0 else {
                    idx += 1
                    continue
                }
                let nRaw = pairHitNorm[bi][vi]
                let nLen0 = simd_length(nRaw)
                guard nLen0 > 1e-8 else { idx += 1; continue }
                var nPrev = nRaw / nLen0
                var run: [Int] = [vi]
                var runNorms: [SIMD2<Double>] = [nPrev]
                idx += 1
                while idx < outerCount {
                    let kNext = (startOffset + idx) % outerCount
                    let vn = outerStart + kNext
                    guard pairHitMask[bi][vn] && !isKnotOverhang(kNext) && pairHitCount[bi][vn] > 0 else { break }
                    let nnRaw = pairHitNorm[bi][vn]
                    let nnLen = simd_length(nnRaw)
                    guard nnLen > 1e-8 else { break }
                    let nn = nnRaw / nnLen
                    // Sequential neighbor continuity wraps smoothly around curved multi-balloon seams
                    if (nn.x * nPrev.x + nn.y * nPrev.y) <= 0.60 { break }
                    run.append(vn)
                    runNorms.append(nn)
                    nPrev = nn
                    idx += 1
                }
                guard run.count >= 3 else { continue }

                // (a) Cumulative local tangential arc-coordinate PAV (eliminates zipper Z-folds along curved seams)
                var sVals = [Double](repeating: 0.0, count: run.count)
                var ordered = true
                for r in 1..<run.count {
                    let np = runNorms[r - 1]
                    let nc = runNorms[r]
                    let tPrev = SIMD2<Double>(np.y, -np.x)
                    let tCur = SIMD2<Double>(nc.y, -nc.x)
                    let tSum = tPrev + tCur
                    let tSumLen = simd_length(tSum)
                    let tMid = tSumLen > 1e-8 ? (tSum / tSumLen) : tCur
                    sVals[r] = sVals[r - 1] + simd_dot(b.positions[run[r]] - b.positions[run[r - 1]], tMid)
                    if sVals[r] < sVals[r - 1] - 1e-6 {
                        ordered = false
                    }
                }
                if !ordered {
                    struct Block { var sumWS: Double; var sumW: Double; var start: Int; var end: Int }
                    var blocks: [Block] = []
                    blocks.reserveCapacity(run.count)
                    for r in 0..<run.count {
                        let w = max(b.masses[run[r]], 1e-6)
                        blocks.append(Block(sumWS: w * sVals[r], sumW: w, start: r, end: r))
                        while blocks.count >= 2 {
                            let bLast = blocks[blocks.count - 1]
                            let bPrev = blocks[blocks.count - 2]
                            if bPrev.sumWS / bPrev.sumW > bLast.sumWS / bLast.sumW {
                                blocks[blocks.count - 2] = Block(
                                    sumWS: bPrev.sumWS + bLast.sumWS,
                                    sumW: bPrev.sumW + bLast.sumW,
                                    start: bPrev.start,
                                    end: bLast.end
                                )
                                blocks.removeLast()
                            } else {
                                break
                            }
                        }
                    }
                    for blk in blocks {
                        let targetS = blk.sumWS / blk.sumW
                        for r in blk.start...blk.end {
                            let v = run[r]
                            let nc = runNorms[r]
                            let tCur = SIMD2<Double>(nc.y, -nc.x)
                            let shift = (targetS - sVals[r]) * tCur
                            b.positions[v] += shift
                            let mag = simd_length(shift)
                            if mag > 1e-9 {
                                let dir = shift / mag
                                let netAlong = simd_dot(b.positions[v] - prevPositions[bi][v] - depenBias[bi][v], dir)
                                if netAlong > 0.0003 {
                                    depenBias[bi][v] += min(mag, netAlong - 0.0003) * dir
                                }
                            }
                        }
                    }
                }

                // (b) 2D Laplacian fairing (smooths BOTH normal sawtooth spikes & tangential bunching,
                // with outward-only depenetration bias stripping so fairing never injects fake velocity or sign inversion!)
                var faired = run.map { b.positions[$0] }
                for _ in 0..<passes {
                    for r in 1..<(run.count - 1) {
                        if b.designCornerMask[run[r]] {
                            faired[r] = b.positions[run[r]]
                            continue
                        }
                        let avg = 0.5 * (b.positions[run[r - 1]] + b.positions[run[r + 1]])
                        let d = avg - b.positions[run[r]]
                        let nc = runNorms[r]
                        let dn = simd_dot(d, nc)
                        let dtVec = d - dn * nc
                        faired[r] = b.positions[run[r]] + (0.42 * dn) * nc + tangentialWeight * dtVec
                    }
                    for r in 1..<(run.count - 1) {
                        let v = run[r]
                        let delta = faired[r] - b.positions[v]
                        b.positions[v] = faired[r]
                        let mag = simd_length(delta)
                        if mag > 1e-9 {
                            let dir = delta / mag
                            let netAlong = simd_dot(b.positions[v] - prevPositions[bi][v] - depenBias[bi][v], dir)
                            if netAlong > 0.0003 {
                                depenBias[bi][v] += min(mag, netAlong - 0.0003) * dir
                            }
                        }
                    }
                }
            }
        }
    }

    @discardableResult
    func resolveBalloonPairs(
        dt: Double,
        softScaleOverride: Double? = nil,
        recordContacts: Bool = true,
        applyFriction: Bool = true
    ) -> Int {
        let count = balloons.count
        let pad = max(interBalloonDHat, 0.002)
        var minB = [SIMD2<Double>](repeating: .zero, count: count)
        var maxB = [SIMD2<Double>](repeating: .zero, count: count)
        for bi in 0..<count {
            let pts = balloons[bi].positions
            let n = pts.count
            for i in 0..<n {
                pairDisp[bi][i] = .zero
                pairWeight[bi][i] = 0.0
            }
            var lo = pts[0], hi = pts[0]
            for p in pts {
                lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y)
                hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y)
            }
            minB[bi] = lo - SIMD2(pad, pad)
            maxB[bi] = hi + SIMD2(pad, pad)
        }

        // Accumulate BOTH directions (i -> j) and (j -> i) symmetrically into Jacobi buffers
        // (eliminates alternating Gauss-Seidel zipper sawtooth teeth along multi-balloon seams!).
        var totalHits = 0
        for i in 0..<count {
            for j in (i + 1)..<count {
                if minB[i].x <= maxB[j].x && maxB[i].x >= minB[j].x &&
                   minB[i].y <= maxB[j].y && maxB[i].y >= minB[j].y {
                    totalHits += resolvePairDirection(bAIdx: i, bBIdx: j, dt: dt, softScaleOverride: softScaleOverride, recordContacts: recordContacts, applyFriction: applyFriction)
                    totalHits += resolvePairDirection(bAIdx: j, bBIdx: i, dt: dt, softScaleOverride: softScaleOverride, recordContacts: recordContacts, applyFriction: applyFriction)
                }
            }
        }

        if totalHits > 0 {
            let maxPairStep = 0.0065
            let maxBias = Self.maxPairVelBiasPerSubstep
            for bi in 0..<count {
                let b = balloons[bi]
                let n = b.vertexCount
                for i in 0..<n where pairWeight[bi][i] > 1e-9 {
                    var avg = pairDisp[bi][i] / max(1.0, pairWeight[bi][i])
                    let mag = simd_length(avg)
                    if mag > maxPairStep { avg *= maxPairStep / mag }
                    b.positions[i] += avg
                    let clampMag = min(mag, maxPairStep)
                    if clampMag > 1e-9 {
                        let dir = avg / clampMag
                        // Outward-only depenetration velocity clamp (never sign-inversion bounce!)
                        let netAlong = simd_dot(b.positions[i] - prevPositions[bi][i] - depenBias[bi][i], dir)
                        if netAlong > maxBias {
                            depenBias[bi][i] += min(clampMag, netAlong - maxBias) * dir
                        }
                    }
                }
            }
        }
        return totalHits
    }

    func resolvePairDirection(
        bAIdx: Int,
        bBIdx: Int,
        dt: Double,
        softScaleOverride: Double?,
        recordContacts: Bool,
        applyFriction: Bool
    ) -> Int {
        let bA = balloons[bAIdx]
        let bB = balloons[bBIdx]
        let posA = bA.positions
        let posB = bB.positions
        let massesA = bA.masses
        let massesB = bB.masses
        let prevPosA = prevPositions[bAIdx]
        let prevPosB = prevPositions[bBIdx]
        let outerA = bA.loops.first ?? LoopInfo(kind: .outer, start: 0, count: bA.vertexCount)
        let outerB = bB.loops.first ?? LoopInfo(kind: .outer, start: 0, count: bB.vertexCount)
        let thickness = max(interBalloonDHat, 0.0005)
        let thicknessSq = thickness * thickness
        let mu = max(0.0, balloonFriction)

        // Build 16-segment chunk AABBs for outerB in a swapped local array (zero heap alloc + zero class exclusivity checks)
        let cs = Self.chunkSize
        let bCount = outerB.count
        let bStart = outerB.start
        let numChunks = (bCount + cs - 1) / cs
        var localChunks: [ChunkAABB] = []
        swap(&localChunks, &chunkAABBs)
        localChunks.removeAll(keepingCapacity: true)
        defer { swap(&localChunks, &chunkAABBs) }

        var bMinX = Double.infinity, bMaxX = -Double.infinity
        var bMinY = Double.infinity, bMaxY = -Double.infinity
        for ci in 0..<numChunks {
            let startK = ci * cs
            let endK = min(bCount, startK + cs)
            var cMinX = Double.infinity, cMaxX = -Double.infinity
            var cMinY = Double.infinity, cMaxY = -Double.infinity
            for kB in startK..<endK {
                let s0 = bStart + kB
                let s1 = bStart + (kB + 1) % bCount
                let pa = posB[s0], pb = posB[s1]
                let lx = min(pa.x, pb.x), hx = max(pa.x, pb.x)
                let ly = min(pa.y, pb.y), hy = max(pa.y, pb.y)
                if lx < cMinX { cMinX = lx }; if hx > cMaxX { cMaxX = hx }
                if ly < cMinY { cMinY = ly }; if hy > cMaxY { cMaxY = hy }
            }
            localChunks.append(ChunkAABB(minX: cMinX, maxX: cMaxX, minY: cMinY, maxY: cMaxY, startK: startK, endK: endK))
            if cMinX < bMinX { bMinX = cMinX }; if cMaxX > bMaxX { bMaxX = cMaxX }
            if cMinY < bMinY { bMinY = cMinY }; if cMaxY > bMaxY { bMaxY = cMaxY }
        }
        bMinX -= thickness; bMaxX += thickness
        bMinY -= thickness; bMaxY += thickness

        let softScale = (bA.softness <= 0.0 && bB.softness <= 0.0) ? 1.0 : (softScaleOverride ?? 0.78)
        let cDiff = bA.areaCentroid() - bB.areaCentroid()
        let cLen = simd_length(cDiff)
        let cDir = cLen > 1e-6 ? (cDiff / cLen) : SIMD2<Double>(1.0, 0.0)

        var hits = 0
        for kA in 0..<outerA.count {
            let vA = outerA.start + kA
            let p = posA[vA]
            if p.x < bMinX || p.x > bMaxX || p.y < bMinY || p.y > bMaxY { continue }

            // Chunk-accelerated exact ray-casting point-in-polygon check
            var inside = false
            for ch in localChunks {
                if p.y < ch.minY || p.y > ch.maxY || p.x > ch.maxX { continue }
                for kB in ch.startK..<ch.endK {
                    let s0 = bStart + kB
                    let s1 = bStart + (kB + 1) % bCount
                    let a = posB[s0], b = posB[s1]
                    if (a.y > p.y) != (b.y > p.y) {
                        let ix = a.x + (p.y - a.y) * (b.x - a.x) / (b.y - a.y)
                        if p.x < ix { inside = !inside }
                    }
                }
            }

            // Chunk-accelerated closest-edge query
            var bestDist = Double.infinity
            var bestDistSq = inside ? Double.infinity : thicknessSq
            var bestSegA = bStart
            var bestSegB = bStart
            var bestT = 0.0
            var bestNormal = SIMD2<Double>(0, 1)

            for ch in localChunks {
                let dx = max(ch.minX - p.x, 0.0, p.x - ch.maxX)
                let dy = max(ch.minY - p.y, 0.0, p.y - ch.maxY)
                if dx * dx + dy * dy >= bestDistSq { continue }

                for kB in ch.startK..<ch.endK {
                    let s0 = bStart + kB
                    let s1 = bStart + (kB + 1) % bCount
                    let pa = posB[s0], pb = posB[s1]
                    if !inside {
                        if p.x < min(pa.x, pb.x) - thickness || p.x > max(pa.x, pb.x) + thickness ||
                           p.y < min(pa.y, pb.y) - thickness || p.y > max(pa.y, pb.y) + thickness {
                            continue
                        }
                    }
                    let (d, t, n) = ContactIPCMath.pointToSegment(p: p, a: pa, b: pb)
                    if d < bestDist {
                        bestDist = d
                        bestDistSq = d * d
                        bestSegA = s0
                        bestSegB = s1
                        bestT = t
                        bestNormal = n
                    }
                }
            }

            if !inside && bestDist >= thickness { continue }

            var nOut: SIMD2<Double>
            if inside {
                nOut = -bestNormal
                if bestDist > 0.004 {
                    let dotC = nOut.x * cDir.x + nOut.y * cDir.y
                    if dotC < 0.35 {
                        let uDist = min(1.0, (bestDist - 0.004) / 0.010)
                        let uAng = min(1.0, (0.35 - dotC) / 0.35)
                        let blend = uDist * uDist * (3.0 - 2.0 * uDist) * uAng
                        let mixed = nOut * (1.0 - blend) + cDir * blend
                        let mLen = simd_length(mixed)
                        if mLen > 1e-8 { nOut = mixed / mLen }
                    }
                }
            } else {
                nOut = bestNormal
            }
            let pen = inside ? (bestDist + thickness) : (thickness - bestDist)
            if pen <= 1e-9 { continue }

            let wA = bA.softness <= 0.0 ? 0.5 : (1.0 / max(massesA[vA], 1e-6))
            let w0 = bB.softness <= 0.0 ? 0.5 : (1.0 / max(massesB[bestSegA], 1e-6))
            let w1 = bB.softness <= 0.0 ? 0.5 : (1.0 / max(massesB[bestSegB], 1e-6))
            let c0 = 1.0 - bestT
            let c1 = bestT
            let denom = wA + c0 * c0 * w0 + c1 * c1 * w1
            guard denom > 1e-12 else { continue }

            hits += 1
            if pen > lastMaxResidualPairPen { lastMaxResidualPairPen = pen }
            let sPen = pen * softScale
            let lam = sPen / denom
            var dA_tot = (lam * wA) * nOut
            var dB0_tot = -(lam * c0 * w0) * nOut
            var dB1_tot = -(lam * c1 * w1) * nOut

            // Mass-weighted static + Coulomb tangential friction ONLY on pass 0 (prevents 5x/substep zipper bunching!)
            if applyFriction && mu > 0.0 {
                let dA = (posA[vA] + dA_tot) - prevPosA[vA]
                let dB = c0 * ((posB[bestSegA] + dB0_tot) - prevPosB[bestSegA])
                    + c1 * ((posB[bestSegB] + dB1_tot) - prevPosB[bestSegB])
                let dRel = dA - dB
                let dn = dRel.x * nOut.x + dRel.y * nOut.y
                let dTan = dRel - dn * nOut
                let tanLen = simd_length(dTan)
                if tanLen > 1e-12 {
                    let maxF = mu * (min(sPen, 0.003) * 1.6 + 0.00025)
                    let tanSpeed = tanLen / max(dt, 1e-6)
                    let fMag = (tanSpeed < 0.055 && tanLen <= maxF * 2.0) ? tanLen : min(tanLen, maxF)
                    let fLam = fMag / denom
                    let tDir = dTan / tanLen
                    dA_tot -= (fLam * wA) * tDir
                    dB0_tot += (fLam * c0 * w0) * tDir
                    dB1_tot += (fLam * c1 * w1) * tDir
                }
            }

            pairDisp[bAIdx][vA] += dA_tot
            pairWeight[bAIdx][vA] += 1.0
            pairDisp[bBIdx][bestSegA] += dB0_tot
            pairWeight[bBIdx][bestSegA] += c0
            pairDisp[bBIdx][bestSegB] += dB1_tot
            pairWeight[bBIdx][bestSegB] += c1

            // Always update pairHitMask / pairHitNorm so smoothPairContactSeams has live normals on every closure pass
            pairHitMask[bAIdx][vA] = true
            pairHitNorm[bAIdx][vA] += nOut
            pairHitCount[bAIdx][vA] += 1
            pairHitMask[bBIdx][bestSegA] = true
            pairHitNorm[bBIdx][bestSegA] -= nOut
            pairHitCount[bBIdx][bestSegA] += 1
            pairHitMask[bBIdx][bestSegB] = true
            pairHitNorm[bBIdx][bestSegB] -= nOut
            pairHitCount[bBIdx][bestSegB] += 1
            stepPairTouched[bAIdx][vA] = true
            stepPairTouched[bBIdx][bestSegA] = true
            stepPairTouched[bBIdx][bestSegB] = true

            if recordContacts && pairContacts.count < 256 {
                pairContacts.append(PairContact(
                    bodyA: bAIdx, vertexA: vA,
                    bodyB: bBIdx, segB0: bestSegA, segB1: bestSegB,
                    t: bestT, normal: nOut
                ))
            }
        }
        return hits
    }
}
