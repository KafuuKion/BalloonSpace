import Foundation
import BalloonCore

/// Multi-balloon coupled `SolverV3` world with contact-island partitioning,
/// block-diagonal Arrow-Bordered Cyclic-Banded LDL^T Preconditioned PCG,
/// tight arc-length weighted 2D IPC balloon-balloon & self-contact (`dHat = 0.45 mm` -> smooth, gap-free contact flat),
/// and exact 2D CCD feasibility line search.
public final class SolverV3World: @unchecked Sendable {
    public var balloons: [SolverV3Balloon]
    /// Tight balloon-balloon barrier thickness (0.50 mm) eliminates visible gaps & sawtooth along contact seams.
    public var interBalloonDHat: Double = 0.00050
    public var interBalloonContactK: Double = 2.2e6
    /// Self-contact barrier thickness (1.0 mm) + strong repulsion prevents concave lobe self-folding cleanly even at deflated 1.5x scale.
    public var selfDHat: Double = 0.0010
    public var selfContactK: Double = 1.0e7

    // Scratch buffers across islands (zero hot-path allocations)
    private var activeContacts: [PointSegmentContact] = []
    private var islandRHS: [SIMD2<Double>] = []
    private var islandDX: [SIMD2<Double>] = []
    private var islandPCG: PCGScratch = PCGScratch()
    private var contactCurvature: [Double] = []

    public init(balloons: [SolverV3Balloon] = []) {
        self.balloons = balloons
    }

    public func step(dt: Double, walls: [WallObstacleV3], maxNewton: Int = 6) {
        guard !balloons.isEmpty, dt > 0.0 else { return }

        // Adaptive substepping: K = 1 at steady contact, K = 2..4 only under rapid motion/sweeps/whips
        var maxSpeed = 0.0
        for b in balloons {
            for v in b.velocities {
                let s2 = v.x * v.x + v.y * v.y
                if s2 > maxSpeed { maxSpeed = s2 }
            }
        }
        let substeps = min(4, max(1, Int(ceil(sqrt(maxSpeed) * dt / 0.015))))
        let subDt = dt / Double(substeps)
        let subNewton = substeps > 1 ? max(4, maxNewton - 1) : maxNewton

        for _ in 0..<substeps {
            stepSub(dt: subDt, walls: walls, maxNewton: subNewton)
        }
    }

    private func stepSub(dt: Double, walls: [WallObstacleV3], maxNewton: Int) {
        // 1. Step 1D axial diffusion for any elongated balloon (`notes`)
        for b in balloons where !b.gas.centerline.isEmpty {
            let oc = b.loops.first?.count ?? b.vertexCount
            b.gas.stepDiffusion(positions: b.positions, outerCount: oc, dt: dt, totalMoles: b.totalMoles)
        }

        // 2. Softness == 0 freezes shape (only rigid motion allowed -> skip deformative solve if needed, or clamp)
        // Compute AABBs & build contact islands via Union-Find
        let count = balloons.count
        var minB = [SIMD2<Double>](repeating: .zero, count: count)
        var maxB = [SIMD2<Double>](repeating: .zero, count: count)
        let pad = max(interBalloonDHat, 0.008)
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

        var parent = Array(0..<count)
        func find(_ x: Int) -> Int {
            var r = x
            while parent[r] != r { r = parent[r] }
            var c = x
            while parent[c] != r { let nxt = parent[c]; parent[c] = r; c = nxt }
            return r
        }
        func unite(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[rb] = ra }
        }
        for i in 0..<count {
            for j in (i + 1)..<count {
                if minB[i].x <= maxB[j].x && maxB[i].x >= minB[j].x &&
                   minB[i].y <= maxB[j].y && maxB[i].y >= minB[j].y {
                    unite(i, j)
                }
            }
        }

        var islands: [Int: [Int]] = [:]
        for i in 0..<count { islands[find(i), default: []].append(i) }

        for (_, members) in islands {
            solveIsland(memberIndices: members, dt: dt, walls: walls, maxNewton: maxNewton)
        }
    }

    private func solveIsland(memberIndices: [Int], dt: Double, walls: [WallObstacleV3], maxNewton: Int) {
        let mCount = memberIndices.count
        var totalDOFs = 0
        var offsets = [Int](repeating: 0, count: mCount)
        var bodyOffset = [Int](repeating: 0, count: balloons.count)

        // 1. Predict x_tilde, enforce kinematic wall feasibility, compute bilateral squeeze compliance
        for (mi, bi) in memberIndices.enumerated() {
            let b = balloons[bi]
            offsets[mi] = totalDOFs
            bodyOffset[bi] = totalDOFs
            totalDOFs += b.vertexCount

            if b.softness <= 0.0 {
                // Frozen shape: rigid ballistic/wall-supported step
                b.xCur = b.positions
                b.xTilde = b.positions
                continue
            }

            let drag = exp(-b.airDrag * dt)
            for i in 0..<b.vertexCount {
                b.xTilde[i] = b.positions[i] + dt * (b.velocities[i] * drag)
                b.xCur[i] = b.positions[i]
            }

            // Coherent 6-vertex knot shift + order-independent wave wall recovery (`d < 0.0` -> `20 um`)
            let ocKnot = b.loops.first?.count ?? b.vertexCount
            @inline(__always)
            func isKnotVert(_ idx: Int) -> Bool {
                idx <= 2 || (idx >= ocKnot - 3 && idx < ocKnot)
            }
            for (wIdx, wall) in walls.enumerated() {
                var maxPush = 0.0
                var maxNrm = SIMD2<Double>.zero
                for i in 0..<b.vertexCount {
                    let (d, nrm) = wall.evaluate(b.xCur[i])
                    if d < 0.0 {
                        let pushAmt = 2e-5 - d
                        if pushAmt > maxPush { maxPush = pushAmt; maxNrm = nrm }
                    }
                }
                if maxPush <= 0.0 { continue }

                // Prefer rigid translation out of a single-sided wall penetration (single-body islands only) so thin neck/knot edges never pinch together
                if mCount == 1 && maxPush < 0.08 {
                    let delta = (maxPush + 1e-4) * maxNrm
                    var safeRigid = true
                    for (owIdx, otherWall) in walls.enumerated() where owIdx != wIdx {
                        for i in 0..<b.vertexCount {
                            if otherWall.evaluate(b.xCur[i] + delta).distance < 2e-5 {
                                safeRigid = false
                                break
                            }
                        }
                        if !safeRigid { break }
                    }
                    if safeRigid {
                        for i in 0..<b.vertexCount { b.xCur[i] += delta }
                        continue
                    }
                }

                var maxKnotPush = 0.0
                var knotNrm = SIMD2<Double>.zero
                for i in 0..<ocKnot where isKnotVert(i) {
                    let (d, nrm) = wall.evaluate(b.xCur[i])
                    if d < 0.0 {
                        let pushAmt = 2e-5 - d
                        if pushAmt > maxKnotPush { maxKnotPush = pushAmt; knotNrm = nrm }
                    }
                }
                if maxKnotPush > 0.0 && ocKnot >= 6 {
                    let kDelta = maxKnotPush * knotNrm
                    for ki in [0, 1, 2, ocKnot - 3, ocKnot - 2, ocKnot - 1] {
                        b.xCur[ki] += kDelta
                    }
                }

                var anyHit = false
                for i in 0..<b.vertexCount where !isKnotVert(i) {
                    if wall.evaluate(b.xCur[i]).distance < 0.0 { anyHit = true; break }
                }
                if !anyHit { continue }

                var pushMag = [Double](repeating: 0.0, count: b.vertexCount)
                var pushNrm = [SIMD2<Double>](repeating: .zero, count: b.vertexCount)
                for i in 0..<b.vertexCount {
                    if isKnotVert(i) { continue }
                    let (d, nrm) = wall.evaluate(b.xCur[i])
                    if d < 0.0 {
                        pushMag[i] = 2e-5 - d
                        pushNrm[i] = nrm
                    }
                }
                let originPush = pushMag
                for i in 0..<b.vertexCount {
                    let pm = originPush[i]
                    if pm <= 0.0 { continue }
                    let nrm = pushNrm[i]
                    let pi = b.xCur[i]
                    // 1. Propagate to 1-2 hop loop neighbors ahead along `nrm` only if tightly coaxial and behind wall line
                    let nbrs = [b.edgePrev[i], b.edgeNext[i], b.edgePrev[b.edgePrev[i]], b.edgeNext[b.edgeNext[i]]]
                    for nb in nbrs {
                        let diff = b.xCur[nb] - pi
                        let along = diff.x * nrm.x + diff.y * nrm.y
                        let perpX = diff.x - along * nrm.x
                        let perpY = diff.y - along * nrm.y
                        if along >= 0.0 && along < pm + 5e-5 && (perpX * perpX + perpY * perpY) < 6.25e-6 {
                            let needed = pm - along + 5e-5
                            if needed > pushMag[nb] {
                                pushMag[nb] = needed
                                pushNrm[nb] = nrm
                            }
                        }
                    }
                    // 2. Co-shift narrow opposing cleft vertices directly in front along `nrm`
                    for j in 0..<b.vertexCount {
                        if j == i { continue }
                        let diff = b.xCur[j] - pi
                        let along = diff.x * nrm.x + diff.y * nrm.y
                        if along > 0.0 && along < pm + 1e-4 {
                            let perpX = diff.x - along * nrm.x
                            let perpY = diff.y - along * nrm.y
                            if (perpX * perpX + perpY * perpY) < 1.6e-5 {
                                let needed = pm - along + 1e-4
                                if needed > pushMag[j] {
                                    pushMag[j] = needed
                                    pushNrm[j] = nrm
                                }
                            }
                        }
                    }
                }
                for i in 0..<b.vertexCount where pushMag[i] > 0.0 {
                    b.xCur[i] += pushMag[i] * pushNrm[i]
                }
            }
        }

        if mCount == 1 && balloons[memberIndices[0]].softness <= 0.0 { return }

        if islandRHS.count != totalDOFs {
            islandRHS = [SIMD2<Double>](repeating: .zero, count: totalDOFs)
            islandDX = [SIMD2<Double>](repeating: .zero, count: totalDOFs)
        }

        // Hoist point-segment contact collection once per substep (conservative pads; refresh mid-Newton only if motion > 2.5 mm)
        collectActiveContacts(memberIndices: memberIndices, useTry: false)
        if contactCurvature.count != activeContacts.count {
            contactCurvature = [Double](repeating: 0.0, count: activeContacts.count)
        }

        var totalPCGIters = 0
        var newtonDone = 0
        var lastStepMax = 0.0

        for it in 0..<maxNewton {
            newtonDone = it + 1

            // Freeze mold target & lagged lBar for exact E(x)/g(x) Armijo consistency
            for bi in memberIndices {
                let b = balloons[bi]
                var hitNormals: [SIMD2<Double>] = []
                for wall in walls {
                    for p in b.xCur {
                        let ev = wall.evaluate(p)
                        if ev.distance < b.wallDHat * 1.15 {
                            hitNormals.append(ev.normal)
                            break
                        }
                    }
                }
                var bilateralWallSqueeze = false
                if hitNormals.count >= 2 {
                    outerCheck: for i in 0..<hitNormals.count {
                        for j in (i + 1)..<hitNormals.count {
                            let nA = hitNormals[i], nB = hitNormals[j]
                            if (nA.x * nB.x + nA.y * nB.y) < -0.5 {
                                bilateralWallSqueeze = true
                                break outerCheck
                            }
                        }
                    }
                }
                b.prepareOuterNewtonIteration(x: b.xCur, squeezeFactor: (bilateralWallSqueeze || mCount >= 2) ? 0.38 : 1.0)
            }

            if it > 0 && lastStepMax > 0.0025 {
                collectActiveContacts(memberIndices: memberIndices, useTry: false)
                if contactCurvature.count != activeContacts.count {
                    contactCurvature = [Double](repeating: 0.0, count: activeContacts.count)
                }
            }

            // Evaluate intrinsic + gas + wall energy & gradient + factorize each loop preconditioner
            var e0 = 0.0
            for (mi, bi) in memberIndices.enumerated() {
                let b = balloons[bi]
                e0 += b.evaluateEnergyAndGrad(x: b.xCur, dt: dt, walls: walls, buildHessian: true)
                b.factorizeLoops()
                let off = offsets[mi]
                for i in 0..<b.vertexCount {
                    islandRHS[off + i] = -b.grad[i]
                }
            }

            // Add point-segment IPC contact energy, gradient, and cache Gauss-Newton curvature
            for cIdx in 0..<activeContacts.count {
                let c = activeContacts[cIdx]
                guard c.isRepulsive else { contactCurvature[cIdx] = 0.0; continue }
                let bP = balloons[c.pointBody]
                let bS = balloons[c.segBody]
                let p = bP.xCur[c.pointVertex]
                let a = bS.xCur[c.segA]
                let b = bS.xCur[c.segB]
                if let res = ContactIPCMath.evalPointSegmentIPC(p: p, a: a, b: b, dHat: c.dHat, stiffness: c.stiffness) {
                    e0 += res.energy
                    let offP = bodyOffset[c.pointBody]
                    let offS = bodyOffset[c.segBody]
                    islandRHS[offP + c.pointVertex] -= res.gp
                    islandRHS[offS + c.segA] -= res.ga
                    islandRHS[offS + c.segB] -= res.gb
                    contactCurvature[cIdx] = res.hpp
                } else {
                    contactCurvature[cIdx] = 0.0
                }
            }

            let gNorm = sqrt(dotSIMD2(islandRHS, islandRHS))
            if gNorm < 1e-5 { break }

            // Solve island system via block-diagonal Arrow-Bordered Cyclic-Banded LDL^T PCG
            let hasContacts = !activeContacts.isEmpty
            let maxPCG = hasContacts ? (mCount > 1 ? 8 : 6) : 4
            let pcgIt = solvePCG(
                scratch: &islandPCG,
                rhs: islandRHS,
                outX: &islandDX,
                tol: 1e-4,
                maxIterations: maxPCG,
                applyPreconditioner: { r, z in
                    for (mi, bi) in memberIndices.enumerated() {
                        let b = balloons[bi]
                        let off = offsets[mi]
                        for fIdx in 0..<b.loopFactorizers.count {
                            b.loopFactorizers[fIdx].solveInto(rhs: r, rhsOffset: off, out: &z, outOffset: off)
                        }
                    }
                },
                applyMatrix: { v, av in
                    for (mi, bi) in memberIndices.enumerated() {
                        let b = balloons[bi]
                        let off = offsets[mi]
                        b.applyIntrinsicAndGasMatvec(x: b.xCur, dt: dt, walls: walls, v: v, vOffset: off, av: &av, avOffset: off)
                    }
                    // Add matrix-free IPC contact Hessian-vector products
                    for cIdx in 0..<activeContacts.count {
                        let hpp = contactCurvature[cIdx]
                        if hpp <= 0.0 { continue }
                        let c = activeContacts[cIdx]
                        let offP = bodyOffset[c.pointBody]
                        let offS = bodyOffset[c.segBody]
                        let p = balloons[c.pointBody].xCur[c.pointVertex]
                        let a = balloons[c.segBody].xCur[c.segA]
                        let b = balloons[c.segBody].xCur[c.segB]
                        let (_, t, n) = ContactIPCMath.pointToSegment(p: p, a: a, b: b)
                        let vp = v[offP + c.pointVertex]
                        let va = v[offS + c.segA]
                        let vb = v[offS + c.segB]
                        let dRel = vp - ((1.0 - t) * va + t * vb)
                        let nd = hpp * (dRel.x * n.x + dRel.y * n.y)
                        let f = nd * n
                        av[offP + c.pointVertex] += f
                        av[offS + c.segA] -= (1.0 - t) * f
                        av[offS + c.segB] -= t * f
                    }
                }
            )
            totalPCGIters += pcgIt

            // Copy islandDX into balloon dx & check descent direction (g = -islandRHS)
            let dirDeriv = -dotSIMD2(islandRHS, islandDX)
            var useSteepest = false
            if dirDeriv >= 0.0 {
                useSteepest = true
                let invG = 1.0 / max(gNorm, 1.0)
                for i in 0..<totalDOFs { islandDX[i] = islandRHS[i] * invG }
            }
            let effectiveDirDeriv = useSteepest ? -gNorm : dirDeriv

            for (mi, bi) in memberIndices.enumerated() {
                let b = balloons[bi]
                let off = offsets[mi]
                for i in 0..<b.vertexCount { b.dx[i] = islandDX[off + i] }
            }

            // 1. Trust-Region Cap (3.5 mm -> 2*3.5 < 8 mm selfPad) + Exact 2D CCD Wall & Point-Segment Filter
            var alpha = 1.0
            var maxDx2 = 0.0
            for bi in memberIndices {
                for d in balloons[bi].dx {
                    let m2 = d.x * d.x + d.y * d.y
                    if m2 > maxDx2 { maxDx2 = m2 }
                }
            }
            let maxDx = sqrt(maxDx2)
            if maxDx > 0.0035 { alpha = min(alpha, 0.0035 / maxDx) }

            for bi in memberIndices {
                let b = balloons[bi]
                for wall in walls {
                    for i in 0..<b.vertexCount {
                        let (d0, nrm) = wall.evaluate(b.xCur[i])
                        let dd = b.dx[i].x * nrm.x + b.dx[i].y * nrm.y
                        if d0 >= 0.0 && dd < -1e-12 {
                            let toi = -d0 / dd
                            if toi < alpha { alpha = max(0.0, 0.85 * toi) }
                        }
                    }
                }
            }
            for c in activeContacts {
                let bP = balloons[c.pointBody]
                let bS = balloons[c.segBody]
                if let toi = ContactIPCMath.ccdPointSegmentTOI(
                    p: bP.xCur[c.pointVertex], dp: bP.dx[c.pointVertex],
                    a: bS.xCur[c.segA], da: bS.dx[c.segA],
                    b: bS.xCur[c.segB], db: bS.dx[c.segB]
                ) {
                    alpha = min(alpha, max(0.0, 0.85 * toi))
                }
            }

            // 2. Positive-Area, Crossing-Free & Finite Feasibility Filter
            @inline(__always)
            func trialSegsCross(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>, _ d: SIMD2<Double>) -> Bool {
                let ab = b - a, cd = d - c, ac = c - a
                let denom = ab.x * cd.y - ab.y * cd.x
                if abs(denom) < 1e-13 { return false }
                let t = (ac.x * cd.y - ac.y * cd.x) / denom
                let u = (ac.x * ab.y - ac.y * ab.x) / denom
                return t > 1e-6 && t < (1.0 - 1e-6) && u > 1e-6 && u < (1.0 - 1e-6)
            }
            // Helper: checks if trial step `tAlpha` creates any NEW crossing across activeContacts or inflated 2-hop edges
            @inline(__always)
            func createsNewCrossing(_ tAlpha: Double) -> Bool {
                for c in activeContacts {
                    let bP = balloons[c.pointBody]
                    let bS = balloons[c.segBody]
                    let pv = c.pointVertex
                    let pn = bP.edgeNext[pv]
                    let pp = bP.edgePrev[pv]
                    let sa = c.segA, sb = c.segB
                    let pTry = bP.xCur[pv] + tAlpha * bP.dx[pv]
                    let aTry = bS.xCur[sa] + tAlpha * bS.dx[sa]
                    let bTry = bS.xCur[sb] + tAlpha * bS.dx[sb]
                    if !(c.pointBody == c.segBody && (pn == sa || pn == sb)) {
                        let pnTry = bP.xCur[pn] + tAlpha * bP.dx[pn]
                        if trialSegsCross(pTry, pnTry, aTry, bTry) {
                            if !trialSegsCross(bP.xCur[pv], bP.xCur[pn], bS.xCur[sa], bS.xCur[sb]) { return true }
                        }
                    }
                    if !(c.pointBody == c.segBody && (pp == sa || pp == sb)) {
                        let ppTry = bP.xCur[pp] + tAlpha * bP.dx[pp]
                        if trialSegsCross(ppTry, pTry, aTry, bTry) {
                            if !trialSegsCross(bP.xCur[pp], bP.xCur[pv], bS.xCur[sa], bS.xCur[sb]) { return true }
                        }
                    }
                }
                // Fast O(N) 2-hop hairpin crossing guard on inflated balloons (>= 2.0x linear scale)
                for bi in memberIndices {
                    let b = balloons[bi]
                    if b.lastArea < b.restNetArea * 4.0 { continue }
                    for lp in b.loops where lp.count >= 6 {
                        let s = lp.start, c = lp.count
                        for k in 0..<c {
                            let i0 = s + k
                            let i1 = s + (k + 1) % c
                            let i2 = s + (k + 2) % c
                            let i3 = s + (k + 3) % c
                            let p0 = b.xCur[i0] + tAlpha * b.dx[i0]
                            let p1 = b.xCur[i1] + tAlpha * b.dx[i1]
                            let p2 = b.xCur[i2] + tAlpha * b.dx[i2]
                            let p3 = b.xCur[i3] + tAlpha * b.dx[i3]
                            if trialSegsCross(p0, p1, p2, p3) {
                                if !trialSegsCross(b.xCur[i0], b.xCur[i1], b.xCur[i2], b.xCur[i3]) { return true }
                            }
                        }
                    }
                }
                return false
            }

            var feasible = false
            for _ in 0..<20 {
                var ok = true
                for bi in memberIndices {
                    let b = balloons[bi]
                    var netA = 0.0
                    for (lIdx, lp) in b.loops.enumerated() where lp.count >= 3 {
                        var a = 0.0
                        for k in 0..<lp.count {
                            let i = lp.start + k, j = lp.start + (k + 1) % lp.count
                            let pi = b.xCur[i] + alpha * b.dx[i]
                            let pj = b.xCur[j] + alpha * b.dx[j]
                            if !pi.x.isFinite || !pi.y.isFinite { ok = false; break }
                            a += pi.x * pj.y - pj.x * pi.y
                        }
                        if !ok { break }
                        let lpArea = 0.5 * a
                        if lIdx == 0 && lpArea <= 0.05 * b.restOuterArea { ok = false; break }
                        if lIdx > 0 && (-lpArea) <= 0.10 * b.restHoleAreas[lIdx - 1] { ok = false; break }
                        netA += lpArea
                    }
                    if !ok || netA <= 0.05 * b.restNetArea { ok = false; break }
                }
                if ok && createsNewCrossing(alpha) { ok = false }
                if ok { feasible = true; break }
                alpha *= 0.5
            }
            if !feasible { alpha = 0.0 }

            // 3. Exact Armijo Backtracking Line Search (frozen mold targets, lBarLagged & fast single crossing verify!)
            var accepted = false
            for _ in 0..<14 {
                var eTry = 0.0
                for bi in memberIndices {
                    let b = balloons[bi]
                    for i in 0..<b.vertexCount { b.xTry[i] = b.xCur[i] + alpha * b.dx[i] }
                    eTry += b.evaluateEnergyAndGrad(x: b.xTry, dt: dt, walls: walls, buildHessian: false)
                }
                for c in activeContacts {
                    guard c.isRepulsive else { continue }
                    let bP = balloons[c.pointBody]
                    let bS = balloons[c.segBody]
                    if let res = ContactIPCMath.evalPointSegmentIPC(
                        p: bP.xTry[c.pointVertex], a: bS.xTry[c.segA], b: bS.xTry[c.segB],
                        dHat: c.dHat, stiffness: c.stiffness
                    ) {
                        eTry += res.energy
                    }
                }
                if eTry <= e0 + 1e-4 * alpha * effectiveDirDeriv {
                    if createsNewCrossing(alpha) {
                        alpha *= 0.5
                        continue
                    }
                    for bi in memberIndices {
                        let b = balloons[bi]
                        b.xCur = b.xTry
                    }
                    accepted = true
                    break
                }
                alpha *= 0.5
            }
            if !accepted {
                let canStep = alpha > 0.0 && !createsNewCrossing(alpha)
                for bi in memberIndices {
                    let b = balloons[bi]
                    b.armijoFallbacks += 1
                    if canStep {
                        for i in 0..<b.vertexCount { b.xCur[i] += alpha * b.dx[i] }
                    }
                }
            }

            var maxStep = 0.0
            for bi in memberIndices {
                let b = balloons[bi]
                for d in b.dx {
                    let m2 = alpha * alpha * (d.x * d.x + d.y * d.y)
                    maxStep = max(maxStep, m2)
                }
            }
            lastStepMax = sqrt(maxStep)
            if lastStepMax < 1e-6 { break }
        }

        // Update velocities + light normal restitution damping on walls & commit positions
        for bi in memberIndices {
            let b = balloons[bi]
            b.lastNewtonIters = newtonDone
            b.lastPCGIters = totalPCGIters
            if b.softness <= 0.0 { continue }

            let invDt = 1.0 / dt
            for i in 0..<b.vertexCount {
                var vNew = (b.xCur[i] - b.positions[i]) * invDt
                for wall in walls {
                    let (dist, nrm) = wall.evaluate(b.xCur[i])
                    if dist < b.wallDHat {
                        let vn = vNew.x * nrm.x + vNew.y * nrm.y
                        if vn < 0.0 {
                            vNew -= (0.30 * vn) * nrm
                        }
                    }
                }
                b.positions[i] = b.xCur[i]
                b.velocities[i] = vNew
            }
        }

        // Gentle symmetric normal damping on actively repulsive inter-balloon contacts to prevent seam micro-buzz
        for cIdx in 0..<activeContacts.count where contactCurvature[cIdx] > 0.0 {
            let c = activeContacts[cIdx]
            if c.pointBody == c.segBody { continue }
            let bP = balloons[c.pointBody]
            let bS = balloons[c.segBody]
            let (_, t, n) = ContactIPCMath.pointToSegment(
                p: bP.positions[c.pointVertex],
                a: bS.positions[c.segA],
                b: bS.positions[c.segB]
            )
            let vp = bP.velocities[c.pointVertex]
            let vs = (1.0 - t) * bS.velocities[c.segA] + t * bS.velocities[c.segB]
            let vn = (vp.x - vs.x) * n.x + (vp.y - vs.y) * n.y
            if vn < 0.0 {
                let imp = 0.15 * vn * n
                bP.velocities[c.pointVertex] -= imp
                bS.velocities[c.segA] += (1.0 - t) * imp
                bS.velocities[c.segB] += t * imp
            }
        }
    }

    private func collectActiveContacts(memberIndices: [Int], useTry: Bool) {
        activeContacts.removeAll(keepingCapacity: true)
        let mCount = memberIndices.count

        // 1. Inter-balloon point-to-segment pairs (15 mm broadphase for 2D CCD tunneling prevention; IPC force active < 0.50 mm)
        if mCount >= 2 {
            let searchPad = max(interBalloonDHat * 12.0, 0.015)
            for idxA in 0..<mCount {
                let bi = memberIndices[idxA]
                let bA = balloons[bi]
                let ptsA = useTry ? bA.xTry : bA.xCur
                for idxB in (idxA + 1)..<mCount {
                    let bj = memberIndices[idxB]
                    let bB = balloons[bj]
                    let ptsB = useTry ? bB.xTry : bB.xCur

                    // Compute B's segment AABBs once and test A's vertices, then vice versa
                    addCrossPairs(bPIdx: bi, ptsP: ptsA, bP: bA, bSIdx: bj, ptsS: ptsB, bS: bB, pad: searchPad)
                    addCrossPairs(bPIdx: bj, ptsP: ptsB, bP: bB, bSIdx: bi, ptsS: ptsA, bS: bA, pad: searchPad)
                }
            }
        }

        // 2. Self-contact point-segment pairs (`selfPad = 8 mm`, skip <=2-hop & internal knot pairs so Suite 4 inflates freely)
        let selfPad = 0.008
        for bi in memberIndices {
            let b = balloons[bi]
            let pts = useTry ? b.xTry : b.xCur
            let n = b.vertexCount
            let oc = b.loops.first?.count ?? n
            @inline(__always)
            func isKnot(_ idx: Int) -> Bool {
                idx <= 2 || (idx >= oc - 3 && idx < oc)
            }
            for lpS in b.loops {
                let lpStart = lpS.start, lpCount = lpS.count
                for kS in 0..<lpCount {
                    let sa = lpStart + kS
                    let sb = lpStart + (kS + 1) % lpCount
                    let pa = pts[sa], pb = pts[sb]
                    let sMinX = min(pa.x, pb.x) - selfPad, sMaxX = max(pa.x, pb.x) + selfPad
                    let sMinY = min(pa.y, pb.y) - selfPad, sMaxY = max(pa.y, pb.y) + selfPad
                    let segKnot = isKnot(sa) && isKnot(sb)
                    for pi in 0..<n {
                        if segKnot && isKnot(pi) { continue }
                        let p = pts[pi]
                        if p.x < sMinX || p.x > sMaxX || p.y < sMinY || p.y > sMaxY { continue }
                        let sameLoop = (pi >= lpStart && pi < lpStart + lpCount)
                        if sameLoop {
                            let dForward = (kS - (pi - lpStart) + lpCount) % lpCount
                            let dBackward = ((pi - lpStart) - kS + lpCount) % lpCount
                            if dForward <= 2 || dBackward <= 2 { continue }
                        }
                        let (dist, _, _) = ContactIPCMath.pointToSegment(p: p, a: pa, b: pb)
                        if dist < selfPad {
                            let w = b.dualRestLength[pi] / 0.002
                            let dH = sameLoop ? selfDHat : 0.0014
                            activeContacts.append(PointSegmentContact(
                                pointBody: bi, pointVertex: pi, segBody: bi, segA: sa, segB: sb,
                                weight: w, stiffness: selfContactK * w, dHat: dH,
                                isRepulsive: true
                            ))
                        }
                    }
                }
            }
        }
    }

    private func addCrossPairs(
        bPIdx: Int, ptsP: [SIMD2<Double>], bP: SolverV3Balloon,
        bSIdx: Int, ptsS: [SIMD2<Double>], bS: SolverV3Balloon,
        pad: Double
    ) {
        let sOuter = bS.loops.first
        let sCount = sOuter?.count ?? bS.vertexCount
        let sStart = sOuter?.start ?? 0
        let pOuter = bP.loops.first
        let pCount = pOuter?.count ?? bP.vertexCount
        let pStart = pOuter?.start ?? 0

        // Fast AABB prefilter between P and S outer loops
        var pMinX = Double.infinity, pMaxX = -Double.infinity, pMinY = Double.infinity, pMaxY = -Double.infinity
        for kP in 0..<pCount {
            let p = ptsP[pStart + kP]
            pMinX = min(pMinX, p.x); pMaxX = max(pMaxX, p.x)
            pMinY = min(pMinY, p.y); pMaxY = max(pMaxY, p.y)
        }
        var sMinBX = Double.infinity, sMaxBX = -Double.infinity, sMinBY = Double.infinity, sMaxBY = -Double.infinity
        for kS in 0..<sCount {
            let p = ptsS[sStart + kS]
            sMinBX = min(sMinBX, p.x); sMaxBX = max(sMaxBX, p.x)
            sMinBY = min(sMinBY, p.y); sMaxBY = max(sMaxBY, p.y)
        }
        if pMaxX + pad < sMinBX || pMinX - pad > sMaxBX || pMaxY + pad < sMinBY || pMinY - pad > sMaxBY {
            return
        }

        for kS in 0..<sCount {
            let sa = sStart + kS
            let sb = sStart + (kS + 1) % sCount
            let pa = ptsS[sa], pb = ptsS[sb]
            let sMinX = min(pa.x, pb.x) - pad, sMaxX = max(pa.x, pb.x) + pad
            let sMinY = min(pa.y, pb.y) - pad, sMaxY = max(pa.y, pb.y) + pad
            if sMaxX < pMinX || sMinX > pMaxX || sMaxY < pMinY || sMinY > pMaxY { continue }
            for kP in 0..<pCount {
                let pi = pStart + kP
                let p = ptsP[pi]
                if p.x < sMinX || p.x > sMaxX || p.y < sMinY || p.y > sMaxY { continue }
                let (dist, _, _) = ContactIPCMath.pointToSegment(p: p, a: pa, b: pb)
                if dist < pad {
                    // Half-weight per side so symmetric A-vs-B + B-vs-A stays arc-length consistent
                    let w = 0.5 * (bP.dualRestLength[pi] / 0.002)
                    activeContacts.append(PointSegmentContact(
                        pointBody: bPIdx, pointVertex: pi, segBody: bSIdx, segA: sa, segB: sb,
                        weight: w, stiffness: interBalloonContactK * w, dHat: interBalloonDHat
                    ))
                }
            }
        }
    }
}
