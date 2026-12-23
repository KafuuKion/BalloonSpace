import Foundation
import simd
import BalloonCore

/// Multi-balloon velocity-preserving XPBD world (`SolverV3`) with:
/// - 6–10 substeps per frame for crisp elasticity, bounce, rolling, spin, and swept-window continuity
/// - Exact authored-keyframe co-rotational shape matching (zero rigid-motion bias)
/// - Coherent swept-window push + interpolated SDF walls + Coulomb tangential friction
/// - Symmetric mass-weighted balloon-balloon collision + Coulomb spin friction + restitution
/// - Guaranteed wall-penetration-free final pass
public final class SolverV3World: @unchecked Sendable {
    public var balloons: [SolverV3Balloon]
    public var interBalloonDHat: Double = 0.00050
    public var windowFriction: Double = 0.60
    public var balloonFriction: Double = 0.80
    public var wallRestitution: Double = 0.18
    public var balloonRestitution: Double = 0.20

    private struct WallContact {
        var vertex: Int
        var normal: SIMD2<Double>
        var wallVel: SIMD2<Double>
    }

    private struct PairContact {
        var bodyA: Int
        var vertexA: Int
        var bodyB: Int
        var segB0: Int
        var segB1: Int
        var t: Double
        var normal: SIMD2<Double> // points from B outward toward A
    }

    private var prevPositions: [[SIMD2<Double>]] = []
    private var prevVelocities: [[SIMD2<Double>]] = []
    private var wallContacts: [[WallContact]] = []
    private var pairContacts: [PairContact] = []

    public init(balloons: [SolverV3Balloon] = []) {
        self.balloons = balloons
    }

    public func step(dt: Double, walls: [WallObstacleV3], maxNewton: Int = 6) {
        guard !balloons.isEmpty, dt.isFinite, dt > 0.0 else { return }
        _ = maxNewton

        let count = balloons.count
        if prevPositions.count != count {
            prevPositions = Array(repeating: [], count: count)
            prevVelocities = Array(repeating: [], count: count)
            wallContacts = Array(repeating: [], count: count)
        }

        // Choose substep count dynamically: 6 at normal pace, up to 10 under fast flings or fast window sweeps
        var maxMotion = 0.0
        for b in balloons {
            for v in b.velocities {
                let d = sqrt(v.x * v.x + v.y * v.y) * dt
                if d > maxMotion { maxMotion = d }
            }
        }
        for w in walls {
            if case let .roundedRect(sdf, _, vel, prevOpt) = w {
                let vMag = sqrt(vel.x * vel.x + vel.y * vel.y) * dt
                if vMag > maxMotion { maxMotion = vMag }
                if let prev = prevOpt {
                    let dx = sdf.rect.minX - prev.rect.minX
                    let dy = sdf.rect.minY - prev.rect.minY
                    let dx2 = sdf.rect.maxX - prev.rect.maxX
                    let dy2 = sdf.rect.maxY - prev.rect.maxY
                    maxMotion = max(maxMotion, sqrt(dx * dx + dy * dy), sqrt(dx2 * dx2 + dy2 * dy2))
                }
            }
        }
        let substeps = min(10, max(6, Int(ceil(maxMotion / 0.006))))
        let subDt = dt / Double(substeps)
        let hasMovingWalls = walls.contains(where: { $0.isMovingWindow })

        var subWalls = walls
        for s in 0..<substeps {
            if hasMovingWalls {
                let u = Double(s + 1) / Double(substeps)
                for wi in 0..<walls.count {
                    subWalls[wi] = walls[wi].interpolated(fraction: u)
                }
            }
            stepSub(dt: subDt, walls: subWalls)
        }
        for b in balloons {
            b.lastNewtonIters = substeps
            b.lastPCGIters = 0
        }
    }

    private func stepSub(dt: Double, walls: [WallObstacleV3]) {
        let count = balloons.count
        pairContacts.removeAll(keepingCapacity: true)

        // 1. Axial 1D diffusion for centerline balloons (`notes`) + symplectic Euler predict + soft grab/pin anchors
        for bi in 0..<count {
            let b = balloons[bi]
            if !b.gas.centerline.isEmpty {
                let oc = b.loops.first?.count ?? b.vertexCount
                b.gas.stepDiffusion(positions: b.positions, outerCount: oc, dt: dt, totalMoles: b.totalMoles)
            }
            prevPositions[bi] = b.positions
            prevVelocities[bi] = b.velocities
            wallContacts[bi].removeAll(keepingCapacity: true)

            let drag = exp(-b.airDrag * dt)
            let gVec = SIMD2<Double>(0.0, -b.gravityAccel)
            if b.softness > 0.0 {
                for i in 0..<b.vertexCount {
                    let m = max(b.masses[i], 1e-6)
                    var vi = b.velocities[i] * drag + (b.externalForces[i] / m + gVec) * dt
                    let s2 = vi.x * vi.x + vi.y * vi.y
                    if s2 > 144.0 { vi *= 12.0 / sqrt(s2) }
                    b.velocities[i] = vi
                    b.positions[i] += vi * dt
                }
            }

            // Soft Gaussian multi-vertex grab/pin anchor (allows natural pendulum swing & rotation around cursor)
            if let tgt = b.anchorTarget, b.anchorStiffness > 0.0, b.anchorWeights.count == b.vertexCount {
                let massFloor = b.waterArea > 1e-9
                    ? (0.08 * b.masses.reduce(0.0, +) / Double(max(1, b.vertexCount)))
                    : 1e-6
                var pAnchor = SIMD2<Double>.zero
                var wSum = 0.0
                var w2Sum = 0.0
                for i in 0..<b.vertexCount {
                    let wi = b.anchorWeights[i]
                    if wi == 0.0 { continue }
                    pAnchor += wi * b.positions[i]
                    wSum += wi
                    w2Sum += wi * wi / max(b.masses[i], massFloor)
                }
                if wSum > 1e-9 && w2Sum > 1e-12 {
                    let err = tgt - pAnchor
                    let alpha = 1.0 / max(b.anchorStiffness * dt * dt, 1e-9)
                    let lam = 1.0 / (w2Sum + alpha)
                    for i in 0..<b.vertexCount {
                        let wi = b.anchorWeights[i]
                        if wi == 0.0 { continue }
                        let invM = 1.0 / max(b.masses[i], massFloor)
                        b.positions[i] += (lam * wi * invM) * err
                    }
                }
            }

            if let gv = b.grabVertex, let gt = b.grabTarget, b.grabStiffness > 0.0, gv < b.vertexCount {
                let invM = 1.0 / max(b.masses[gv], 1e-6)
                let alpha = 1.0 / max(b.grabStiffness * dt * dt, 1e-9)
                let gain = invM / (invM + alpha)
                let pull = gain * (gt - b.positions[gv])
                // Spread single-vertex grab smoothly over immediate neighbors (avoiding knot) so whip drags don't pull razor spikes
                let oc = b.loops.first?.count ?? b.vertexCount
                let gp = b.edgePrev[gv], gn = b.edgeNext[gv]
                let gp2 = b.edgePrev[gp], gn2 = b.edgeNext[gn]
                let isBody: (Int) -> Bool = { idx in idx >= 3 && idx < oc - 3 }
                b.positions[gv] += pull
                if isBody(gp) { b.positions[gp] += 0.65 * pull }
                if isBody(gn) { b.positions[gn] += 0.65 * pull }
                if isBody(gp2) { b.positions[gp2] += 0.30 * pull }
                if isBody(gn2) { b.positions[gn2] += 0.30 * pull }
            }
        }

        // 2. Intrinsic shape matching (exact approved silhouette, zero rigid bias), gas area, edges/knot/unfold
        for bi in 0..<count {
            let b = balloons[bi]
            if b.softness <= 0.0 { continue }
            b.projectShapeMatching(subDt: dt)
            b.projectGasArea(subDt: dt)
            b.projectEdgesKnotAndUnfold(subDt: dt)
        }

        // 3. Wall & swept-window collision + Coulomb friction (produces bounce, rolling, and spin)
        for bi in 0..<count {
            if balloons[bi].softness <= 0.0 && walls.isEmpty { continue }
            resolveWalls(for: bi, walls: walls, dt: dt, recordContacts: true)
        }

        // 4. Symmetric balloon-balloon collision + Coulomb spin friction (up to 2 closure iterations for deep squeeze)
        if count >= 2 {
            for closure in 0..<2 {
                let contactsBefore = pairContacts.count
                resolveBalloonPairs(dt: dt)
                if pairContacts.count == contactsBefore { break }
                for bi in 0..<count {
                    resolveWalls(for: bi, walls: walls, dt: dt, recordContacts: false)
                }
                if closure == 0 && pairContacts.count - contactsBefore < 4 { break }
            }
        } else {
            // 5. Final wall pass already satisfied for single-body
        }

        // 5b. Fast local self-crossing untangle guard before deriving post-constraint velocities
        for bi in 0..<count {
            let b = balloons[bi]
            if b.softness > 0.0 {
                b.untangleLocalCrossings(walls: walls)
            }
        }

        // 6. Derive post-constraint velocities & apply gentle elastic bounce restitution on genuine impacts
        let invDt = 1.0 / dt
        for bi in 0..<count {
            let b = balloons[bi]
            if b.softness <= 0.0 {
                b.xCur = b.positions
                b.xTilde = b.positions
                continue
            }
            let xPrev = prevPositions[bi]
            let vPrev = prevVelocities[bi]
            for i in 0..<b.vertexCount {
                var vNew = (b.positions[i] - xPrev[i]) * invDt
                let s2 = vNew.x * vNew.x + vNew.y * vNew.y
                if s2 > 144.0 { vNew *= 12.0 / sqrt(s2) }
                b.velocities[i] = vNew
            }

            if wallRestitution > 0.0 && !wallContacts[bi].isEmpty {
                for wc in wallContacts[bi] {
                    let i = wc.vertex
                    let n = wc.normal
                    let wv = wc.wallVel
                    let vnIn = (vPrev[i].x - wv.x) * n.x + (vPrev[i].y - wv.y) * n.y
                    if vnIn < -0.12 {
                        let vnCur = (b.velocities[i].x - wv.x) * n.x + (b.velocities[i].y - wv.y) * n.y
                        let targetVn = -wallRestitution * vnIn
                        if vnCur < targetVn {
                            b.velocities[i] += (targetVn - vnCur) * n
                        }
                    }
                }
            }

            b.xCur = b.positions
            b.xTilde = b.positions
        }

        // Symmetric normal restitution on genuine balloon-balloon impacts
        if balloonRestitution > 0.0 && !pairContacts.isEmpty {
            for pc in pairContacts {
                let bA = balloons[pc.bodyA]
                let bB = balloons[pc.bodyB]
                let vA = prevVelocities[pc.bodyA][pc.vertexA]
                let vB = (1.0 - pc.t) * prevVelocities[pc.bodyB][pc.segB0] + pc.t * prevVelocities[pc.bodyB][pc.segB1]
                let n = pc.normal
                let vnIn = (vA.x - vB.x) * n.x + (vA.y - vB.y) * n.y
                if vnIn < -0.12 {
                    let vACur = bA.velocities[pc.vertexA]
                    let vBCur = (1.0 - pc.t) * bB.velocities[pc.segB0] + pc.t * bB.velocities[pc.segB1]
                    let vnCur = (vACur.x - vBCur.x) * n.x + (vACur.y - vBCur.y) * n.y
                    let target = -balloonRestitution * vnIn
                    if vnCur < target {
                        let wA = 1.0 / max(bA.masses[pc.vertexA], 1e-6)
                        let wB0 = 1.0 / max(bB.masses[pc.segB0], 1e-6)
                        let wB1 = 1.0 / max(bB.masses[pc.segB1], 1e-6)
                        let c0 = 1.0 - pc.t
                        let c1 = pc.t
                        let denom = wA + c0 * c0 * wB0 + c1 * c1 * wB1
                        let j = (target - vnCur) / max(denom, 1e-9)
                        bA.velocities[pc.vertexA] += (j * wA) * n
                        bB.velocities[pc.segB0] -= (j * c0 * wB0) * n
                        bB.velocities[pc.segB1] -= (j * c1 * wB1) * n
                    }
                }
            }
        }
    }

    private func resolveWalls(for bi: Int, walls: [WallObstacleV3], dt: Double, recordContacts: Bool) {
        let b = balloons[bi]
        let xPrev = prevPositions[bi]
        let nVerts = b.vertexCount
        let mu = max(0.0, windowFriction)

        for (wIdx, w) in walls.enumerated() {
            // For moving windows penetrating deeply on one side, apply a coherent rigid push first so fast sweeps
            // shove and roll balloons naturally instead of slicing into them.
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
                        for (owIdx, other) in walls.enumerated() where owIdx != wIdx {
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
            let isWindow = w.isMovingWindow || {
                if case .roundedRect = w { return true }
                return false
            }()
            var hitVertMask = isWindow ? [Bool](repeating: false, count: nVerts) : []
            var hitNorms = isWindow ? [SIMD2<Double>](repeating: .zero, count: nVerts) : []

            for i in 0..<nVerts {
                let (d, n) = w.evaluate(b.positions[i])
                if d < 0.0 {
                    let pen = -d + 2e-5
                    b.positions[i] += pen * n

                    if isWindow {
                        hitVertMask[i] = true
                        hitNorms[i] = n
                    }

                    if mu > 0.0 && recordContacts {
                        let dxRel = (b.positions[i] - xPrev[i]) - wallStep
                        let dn = dxRel.x * n.x + dxRel.y * n.y
                        let dxTan = dxRel - dn * n
                        let tanLen = sqrt(dxTan.x * dxTan.x + dxTan.y * dxTan.y)
                        if tanLen > 1e-12 {
                            let maxFric = mu * pen * 2.5
                            let scale = min(1.0, maxFric / tanLen)
                            b.positions[i] -= scale * dxTan
                        }
                    }
                    if recordContacts {
                        wallContacts[bi].append(WallContact(vertex: i, normal: n, wallVel: wallVel))
                    }
                }
            }

            // Historical Pitfall #2 fix (S/U window material-order rule): for contiguous runs of outer-loop
            // vertices pressed onto the same flat window face, enforce monotonic tangential order via PAV
            // so window contact never creates a 180° Z-fold. Skip the flared 8-vertex knot/neck zone so PAV
            // never collapses the authored overhanging knot flare inside-out into two horns.
            if isWindow, recordContacts, let outer = b.loops.first, outer.count >= 4 {
                enforceWindowMaterialOrder(
                    positions: &b.positions,
                    masses: b.masses,
                    outerStart: outer.start,
                    outerCount: outer.count,
                    hitMask: hitVertMask,
                    hitNorms: hitNorms
                )
                // Re-project any vertex nudged slightly off a rounded corner back outside the SDF
                for i in 0..<nVerts where hitVertMask[i] {
                    let (d, n) = w.evaluate(b.positions[i])
                    if d < 0.0 {
                        b.positions[i] += (-d + 2e-5) * n
                    }
                }
            }
        }
    }

    private func enforceWindowMaterialOrder(
        positions: inout [SIMD2<Double>],
        masses: [Double],
        outerStart: Int,
        outerCount: Int,
        hitMask: [Bool],
        hitNorms: [SIMD2<Double>]
    ) {
        // Find a non-hit or knot/neck starting index so runs don't split across index 0
        // and never include the flared 8-vertex knot/neck overhang zone (k <= 3 or k >= outerCount - 4).
        let isKnotOverhang: (Int) -> Bool = { k in k <= 3 || k >= outerCount - 4 }
        var startOffset = -1
        for k in 0..<outerCount where !hitMask[outerStart + k] || isKnotOverhang(k) {
            startOffset = k
            break
        }
        if startOffset < 0 { return } // Entire loop inside window

        var idx = 0
        while idx < outerCount {
            let k = (startOffset + idx) % outerCount
            let vi = outerStart + k
            guard hitMask[vi] && !isKnotOverhang(k) else { idx += 1; continue }

            let nRef = hitNorms[vi]
            var run: [Int] = [vi]
            idx += 1
            while idx < outerCount {
                let kNext = (startOffset + idx) % outerCount
                let vn = outerStart + kNext
                guard hitMask[vn] && !isKnotOverhang(kNext) else { break }
                let nn = hitNorms[vn]
                if (nn.x * nRef.x + nn.y * nRef.y) <= 0.96 { break }
                run.append(vn)
                idx += 1
            }
            guard run.count >= 2 else { continue }

            // CCW outer loop tangent in the direction of increasing vertex index along an outward-facing wall:
            // When wall normal points outward from window INTO balloon (+n), increasing CCW outer vertex moves
            // along t = (n.y, -n.x) (right-hand side of outward normal = CCW balloon edge).
            let tAxis = SIMD2<Double>(nRef.y, -nRef.x)
            var sVals = [Double](repeating: 0.0, count: run.count)
            var ordered = true
            for r in 0..<run.count {
                let p = positions[run[r]]
                sVals[r] = p.x * tAxis.x + p.y * tAxis.y
                if r > 0 && sVals[r] < sVals[r - 1] - 1e-6 {
                    ordered = false
                }
            }
            guard !ordered else { continue }

            // Pool-Adjacent-Violators (mass-weighted isotonic regression) for non-decreasing sVals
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
                    let delta = targetS - sVals[r]
                    positions[v] += delta * tAxis
                }
            }
        }
    }

    private func resolveBalloonPairs(dt: Double) {
        let count = balloons.count
        let pad = max(interBalloonDHat, 0.002)
        var minB = [SIMD2<Double>](repeating: .zero, count: count)
        var maxB = [SIMD2<Double>](repeating: .zero, count: count)
        for bi in 0..<count {
            let pts = balloons[bi].positions
            var lo = pts[0], hi = pts[0]
            for p in pts {
                lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y)
                hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y)
            }
            minB[bi] = lo - SIMD2(pad, pad)
            maxB[bi] = hi + SIMD2(pad, pad)
        }

        for i in 0..<count {
            for j in (i + 1)..<count {
                if minB[i].x <= maxB[j].x && maxB[i].x >= minB[j].x &&
                   minB[i].y <= maxB[j].y && maxB[i].y >= minB[j].y {
                    resolvePairDirection(bAIdx: i, bBIdx: j, dt: dt)
                    resolvePairDirection(bAIdx: j, bBIdx: i, dt: dt)
                }
            }
        }
    }

    private func resolvePairDirection(bAIdx: Int, bBIdx: Int, dt: Double) {
        let bA = balloons[bAIdx]
        let bB = balloons[bBIdx]
        let outerA = bA.loops.first ?? LoopInfo(kind: .outer, start: 0, count: bA.vertexCount)
        let outerB = bB.loops.first ?? LoopInfo(kind: .outer, start: 0, count: bB.vertexCount)
        let thickness = max(interBalloonDHat, 0.0005)
        let mu = max(0.0, balloonFriction)

        // Compute B outer AABB inflated by thickness
        var bMinX = Double.infinity, bMaxX = -Double.infinity
        var bMinY = Double.infinity, bMaxY = -Double.infinity
        for k in 0..<outerB.count {
            let p = bB.positions[outerB.start + k]
            bMinX = min(bMinX, p.x); bMaxX = max(bMaxX, p.x)
            bMinY = min(bMinY, p.y); bMaxY = max(bMaxY, p.y)
        }
        bMinX -= thickness; bMaxX += thickness
        bMinY -= thickness; bMaxY += thickness

        let xPrevA = prevPositions[bAIdx]
        let xPrevB = prevPositions[bBIdx]
        let softScale = (bA.softness <= 0.0 && bB.softness <= 0.0) ? 1.0 : 0.72
        let cDiff = bA.areaCentroid() - bB.areaCentroid()
        let cLen = simd_length(cDiff)
        let cDir = cLen > 1e-6 ? (cDiff / cLen) : SIMD2<Double>(1.0, 0.0)

        for kA in 0..<outerA.count {
            let vA = outerA.start + kA
            let p = bA.positions[vA]
            if p.x < bMinX || p.x > bMaxX || p.y < bMinY || p.y > bMaxY { continue }

            let inside = ContactIPCMath.isPointInsideLoop(p: p, pts: bB.positions, start: outerB.start, count: outerB.count)
            // Find closest edge on B outer loop
            var bestDist = Double.infinity
            var bestSegA = outerB.start
            var bestSegB = outerB.start
            var bestT = 0.0
            var bestNormal = SIMD2<Double>(0, 1)

            for kB in 0..<outerB.count {
                let s0 = outerB.start + kB
                let s1 = outerB.start + (kB + 1) % outerB.count
                let pa = bB.positions[s0], pb = bB.positions[s1]
                if !inside {
                    if p.x < min(pa.x, pb.x) - thickness || p.x > max(pa.x, pb.x) + thickness ||
                       p.y < min(pa.y, pb.y) - thickness || p.y > max(pa.y, pb.y) + thickness {
                        continue
                    }
                }
                let (d, t, n) = ContactIPCMath.pointToSegment(p: p, a: pa, b: pb)
                if d < bestDist {
                    bestDist = d
                    bestSegA = s0
                    bestSegB = s1
                    bestT = t
                    bestNormal = n
                }
            }

            if !inside && bestDist >= thickness { continue }

            // Ensure normal points outward from B's interior toward A.
            // Historical Pitfall #3 fix (commit 56422efd): on deep overlap, bias conflicting nearest-edge
            // normals along the centroid-to-centroid direction to prevent zipper interpenetration.
            var nOut: SIMD2<Double>
            if inside {
                nOut = -bestNormal
                if bestDist > 0.004 && (nOut.x * cDir.x + nOut.y * cDir.y) < 0.25 {
                    nOut = cDir
                }
            } else {
                nOut = bestNormal
            }
            let pen = inside ? (bestDist + thickness) : (thickness - bestDist)
            if pen <= 1e-9 { continue }

            let wA = bA.softness <= 0.0 ? 0.5 : (1.0 / max(bA.masses[vA], 1e-6))
            let w0 = bB.softness <= 0.0 ? 0.5 : (1.0 / max(bB.masses[bestSegA], 1e-6))
            let w1 = bB.softness <= 0.0 ? 0.5 : (1.0 / max(bB.masses[bestSegB], 1e-6))
            let c0 = 1.0 - bestT
            let c1 = bestT
            let denom = wA + c0 * c0 * w0 + c1 * c1 * w1
            guard denom > 1e-12 else { continue }

            let sPen = pen * softScale
            let lam = sPen / denom
            bA.positions[vA] += (lam * wA) * nOut
            bB.positions[bestSegA] -= (lam * c0 * w0) * nOut
            bB.positions[bestSegB] -= (lam * c1 * w1) * nOut

            // Mass-weighted Coulomb tangential friction induces lively rolling & spin on contact
            if mu > 0.0 {
                let dA = bA.positions[vA] - xPrevA[vA]
                let dB = c0 * (bB.positions[bestSegA] - xPrevB[bestSegA]) + c1 * (bB.positions[bestSegB] - xPrevB[bestSegB])
                let dRel = dA - dB
                let dn = dRel.x * nOut.x + dRel.y * nOut.y
                let dTan = dRel - dn * nOut
                let tanLen = simd_length(dTan)
                if tanLen > 1e-12 {
                    let maxF = mu * sPen * 1.6
                    let fLam = min(tanLen, maxF) / denom
                    let tDir = dTan / tanLen
                    bA.positions[vA] -= (fLam * wA) * tDir
                    bB.positions[bestSegA] += (fLam * c0 * w0) * tDir
                    bB.positions[bestSegB] += (fLam * c1 * w1) * tDir
                }
            }

            if pairContacts.count < 256 {
                pairContacts.append(PairContact(
                    bodyA: bAIdx, vertexA: vA,
                    bodyB: bBIdx, segB0: bestSegA, segB1: bestSegB,
                    t: bestT, normal: nOut
                ))
            }
        }
        _ = dt
    }
}
