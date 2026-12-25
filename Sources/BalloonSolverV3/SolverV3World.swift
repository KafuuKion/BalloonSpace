import Foundation
import simd
import BalloonCore

/// Multi-balloon velocity-preserving XPBD world (`SolverV3`) with:
/// - 4–8 adaptive substeps per frame for calm elasticity, bounce, rolling, spin, and swept-window continuity
/// - Exact authored-keyframe co-rotational shape matching (zero rigid-motion bias)
/// - Chunk-accelerated balloon-balloon contact + depenetration velocity clamping (zero stalls or flings)
/// - Static friction + resting creep damping + rigid-motion-preserving strain-rate damping
/// - Critically-damped force-based grab spring with deformation brake & screen-edge drag cushion
public final class SolverV3World: @unchecked Sendable {
    public var balloons: [SolverV3Balloon]
    public var interBalloonDHat: Double = 0.00050
    public var windowFriction: Double = 0.375
    public var balloonFriction: Double = 0.80
    public var wallRestitution: Double = 0.0
    public var balloonRestitution: Double = 0.0

    private static let chunkSize = 16
    private static let maxVertexSpeed = 6.0
    private static let maxVertexSpeedSq = 36.0
    private static let maxPairVelBiasPerSubstep = 0.0014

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

    private struct ChunkAABB {
        var minX: Double
        var maxX: Double
        var minY: Double
        var maxY: Double
        var startK: Int
        var endK: Int
    }

    private var prevPositions: [[SIMD2<Double>]] = []
    private var prevVelocities: [[SIMD2<Double>]] = []
    private var depenBias: [[SIMD2<Double>]] = []
    private var wallContacts: [[WallContact]] = []
    private var pairContacts: [PairContact] = []
    private var pairHitMask: [[Bool]] = []
    private var pairHitNorm: [[SIMD2<Double>]] = []
    private var pairHitCount: [[Int]] = []
    private var pairDisp: [[SIMD2<Double>]] = []
    private var pairWeight: [[Double]] = []
    private var stepWallTouched: [[Bool]] = []
    private var stepPairTouched: [[Bool]] = []
    private var chunkAABBs: [ChunkAABB] = []
    private var hitVertMaskScratch: [Bool] = []
    private var hitNormsScratch: [SIMD2<Double>] = []
    private var lastMaxResidualPairPen: Double = 0.0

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
            depenBias = Array(repeating: [], count: count)
            wallContacts = Array(repeating: [], count: count)
            pairHitMask = Array(repeating: [], count: count)
            pairHitNorm = Array(repeating: [], count: count)
            pairHitCount = Array(repeating: [], count: count)
            pairDisp = Array(repeating: [], count: count)
            pairWeight = Array(repeating: [], count: count)
            stepWallTouched = Array(repeating: [], count: count)
            stepPairTouched = Array(repeating: [], count: count)
        }
        for bi in 0..<count {
            let n = balloons[bi].vertexCount
            if prevPositions[bi].count != n {
                prevPositions[bi] = [SIMD2<Double>](repeating: .zero, count: n)
                prevVelocities[bi] = [SIMD2<Double>](repeating: .zero, count: n)
                depenBias[bi] = [SIMD2<Double>](repeating: .zero, count: n)
                pairHitMask[bi] = [Bool](repeating: false, count: n)
                pairHitNorm[bi] = [SIMD2<Double>](repeating: .zero, count: n)
                pairHitCount[bi] = [Int](repeating: 0, count: n)
                pairDisp[bi] = [SIMD2<Double>](repeating: .zero, count: n)
                pairWeight[bi] = [Double](repeating: 0.0, count: n)
                stepWallTouched[bi] = [Bool](repeating: false, count: n)
                stepPairTouched[bi] = [Bool](repeating: false, count: n)
            } else {
                for i in 0..<n {
                    stepWallTouched[bi][i] = false
                    stepPairTouched[bi][i] = false
                }
            }
        }

        // Choose substep count dynamically: 4 at normal pace, up to 6 (8 with moving window sweeps)
        var maxMotion = 0.0
        for b in balloons {
            for v in b.velocities {
                let d2 = v.x * v.x + v.y * v.y
                let d = sqrt(d2) * dt
                if d > maxMotion { maxMotion = d }
            }
        }
        let hasMovingWalls = walls.contains(where: { $0.isMovingWindow })
        if hasMovingWalls {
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
        }
        let hasWater = balloons.contains(where: { $0.waterArea > 1e-9 })
        let maxSub = (hasMovingWalls || hasWater) ? 8 : 6
        let minSub = (hasMovingWalls || hasWater) ? 6 : 5
        let substeps = min(maxSub, max(minSub, Int(ceil(maxMotion / 0.012))))
        let subDt = dt / Double(substeps)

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

        // Run local self-crossing untangle ONCE per frame & update smooth shoulder-blended neck compression loads
        for bi in 0..<count {
            let b = balloons[bi]
            if b.softness > 0.0 {
                b.untangleLocalCrossings(walls: walls)
            }
            b.lastNewtonIters = substeps
            b.lastPCGIters = 0
        }
        updateNeckCompressionLoads(dt: dt, walls: walls)
    }

    /// Computes genuine body compression from wall/window/peer contact and smoothly updates `neckCompressionLoad`.
    private func updateNeckCompressionLoads(dt: Double, walls: [WallObstacleV3]) {
        for bi in 0..<balloons.count {
            let b = balloons[bi]
            guard b.softness > 0.0, let outer = b.loops.first, outer.count >= 24 else {
                b.neckCompressionLoad = 0.0
                continue
            }
            let s = outer.start, c = outer.count
            var heldArea = 0.0
            var wallHeldArea = 0.0
            var currentOuterA2 = 0.0
            for k in 0..<c {
                let i = s + k
                let iNext = s + (k + 1) % c
                let pi = b.positions[i], pn = b.positions[iNext]
                currentOuterA2 += pi.x * pn.y - pn.x * pi.y

                guard !b.isNeckOrKnotVertex[i] else { continue }
                guard stepWallTouched[bi][i] || stepPairTouched[bi][i] else { continue }

                let iPrev = s + (k - 1 + c) % c
                let ePrev = b.lastFittedGoal[i] - b.lastFittedGoal[iPrev]
                let eNext = b.lastFittedGoal[iNext] - b.lastFittedGoal[i]
                let chord = ePrev + eNext
                let chLen = simd_length(chord)
                guard chLen > 1e-10 else { continue }
                // CCW outer loop outward normal is right-hand perpendicular to tangent chord
                let nOut = SIMD2<Double>(chord.y / chLen, -chord.x / chLen)
                let depth = simd_dot(b.lastFittedGoal[i] - pi, nOut)
                if depth > 0.0 {
                    let dual = 0.5 * (simd_length(ePrev) + simd_length(eNext))
                    heldArea += depth * dual
                    if stepWallTouched[bi][i] {
                        wallHeldArea += depth * dual
                    }
                }
            }
            var holeA = 0.0
            for lIdx in 1..<b.loops.count {
                let lp = b.loops[lIdx]
                var a2 = 0.0
                for k in 0..<lp.count {
                    let p = b.positions[lp.start + k]
                    let q = b.positions[lp.start + (k + 1) % lp.count]
                    a2 += p.x * q.y - q.x * p.y
                }
                holeA += max(-0.5 * a2, 0.0)
            }
            let curNetArea = max(0.5 * currentOuterA2 - holeA, 1e-6)
            let refArea = max(b.goalNetArea, 1e-6)
            let heldFrac = heldArea / refArea
            let wallHeldFrac = wallHeldArea / refArea
            let areaDeficit = max(0.0, (refArea - curNetArea) / refArea)

            var targetLoad = 0.0
            if heldFrac > 0.045 || (heldFrac > 0.020 && areaDeficit > 0.050) {
                // Uncapped compression drive so deep squeezes keep elongating tubes governed by the material curve
                targetLoad = max((heldFrac - 0.040) * 10.0, (areaDeficit - 0.035) * 11.0)
            }
            var targetEarLoad = 0.0
            if wallHeldFrac > 0.045 || (wallHeldFrac > 0.020 && areaDeficit > 0.050) {
                targetEarLoad = max((wallHeldFrac - 0.040) * 10.0, (areaDeficit - 0.035) * 11.0)
            }

            // Attenuate elongation ONLY when a wall actually opposes the tube's outward elongation axis
            // (`dot(nWall, tubeAxis) < -0.45`): a horizontal neck grazing the floor (`dot ≈ 0`) is NOT blocked!
            // Previously checking unsigned distance caused violent 20-30 Hz load oscillation & trembling on floor crush.
            var anyNonNeckPeerBlocked = false
            if b.tubeTipWallBlocked.count == b.tubes.count {
                let anyPeerOnBody = stepPairTouched[bi].contains(true)
                for tube in b.tubes where !tube.isNeck {
                    for vi in tube.allVertices where stepPairTouched[bi][vi] {
                        anyNonNeckPeerBlocked = true
                        break
                    }
                    if anyNonNeckPeerBlocked { break }
                }
                if anyNonNeckPeerBlocked || anyPeerOnBody {
                    targetEarLoad = 0.0
                }
                for (ti, tube) in b.tubes.enumerated() {
                    var blocked = false
                    if !walls.isEmpty {
                        let baseMid = 0.5 * (b.positions[tube.baseLeft] + b.positions[tube.baseRight])
                        let tipMid = 0.5 * (b.positions[tube.tipVertex] + b.positions[tube.tipCompanion])
                        let rawAx = tipMid - baseMid
                        let axLen = simd_length(rawAx)
                        let tubeAx = axLen > 1e-6 ? (rawAx / axLen) : SIMD2<Double>(0.0, -1.0)
                        let p0 = b.positions[tube.tipVertex]
                        let p1 = b.positions[tube.tipCompanion]
                        for w in walls {
                            let e0 = w.evaluate(p0)
                            let e1 = w.evaluate(p1)
                            if (e0.distance < 0.006 && simd_dot(e0.normal, tubeAx) < -0.45)
                                || (e1.distance < 0.006 && simd_dot(e1.normal, tubeAx) < -0.45) {
                                blocked = true
                                break
                            }
                        }
                    }
                    let peerBlocked = stepPairTouched[bi][tube.tipVertex] || stepPairTouched[bi][tube.tipCompanion]
                    if peerBlocked { blocked = true }
                    b.tubeTipWallBlocked[ti] = blocked
                    if ti < b.tubeStretchFreedom.count {
                        let earBlocked = blocked || (!tube.isNeck && anyNonNeckPeerBlocked)
                        let targetFree = earBlocked ? 0.0 : 1.0
                        let tau = targetFree < b.tubeStretchFreedom[ti] ? 0.05 : 0.80
                        let fAlpha = 1.0 - exp(-dt / tau)
                        b.tubeStretchFreedom[ti] += (targetFree - b.tubeStretchFreedom[ti]) * fAlpha
                    }
                    if ti == 0 && tube.isNeck {
                        b.neckTipPeerBlocked = peerBlocked
                    }
                }
            }
            if targetLoad > 0.0 && !walls.isEmpty {
                let neckBase = 0.5 * (b.positions[s + min(14, c / 4)] + b.positions[s + c - 1 - min(14, c / 4)])
                let knotMid = 0.5 * (b.positions[s + 1] + b.positions[s + c - 2])
                let rawNeck = knotMid - neckBase
                let nLen = simd_length(rawNeck)
                let neckAx = nLen > 1e-6 ? (rawNeck / nLen) : SIMD2<Double>(0.0, -1.0)
                var minOpposingKnotDist = Double.infinity
                for j in 0...2 {
                    let p0 = b.positions[s + j]
                    let p1 = b.positions[s + c - 1 - j]
                    for w in walls {
                        let e0 = w.evaluate(p0)
                        if simd_dot(e0.normal, neckAx) < -0.45 {
                            minOpposingKnotDist = min(minOpposingKnotDist, e0.distance)
                        }
                        let e1 = w.evaluate(p1)
                        if simd_dot(e1.normal, neckAx) < -0.45 {
                            minOpposingKnotDist = min(minOpposingKnotDist, e1.distance)
                        }
                    }
                }
                if minOpposingKnotDist < 0.008 {
                    let clear = max(0.0, (minOpposingKnotDist - 0.001) / 0.007)
                    targetLoad *= clear
                }
            }

            // Deadband-smoothed filter eliminates micro-jitter feedback between wall contact and goal updates
            let loadDiff = targetLoad - b.neckCompressionLoad
            b.isNeckRetracting = loadDiff < -0.02 && b.neckCompressionLoad > 0.02
            let tau = abs(loadDiff) < 0.04 ? 0.40 : (loadDiff < 0.0 ? 0.10 : 0.11)
            let alpha = 1.0 - exp(-dt / tau)
            b.neckCompressionLoad += loadDiff * alpha
            if targetLoad == 0.0 && b.neckCompressionLoad < 1e-4 {
                b.neckCompressionLoad = 0.0
                b.isNeckRetracting = false
            }

            let earDiff = targetEarLoad - b.earCompressionLoad
            let earTau = abs(earDiff) < 0.04 ? 0.40 : (earDiff < 0.0 ? 0.16 : 0.12)
            let earAlpha = 1.0 - exp(-dt / earTau)
            b.earCompressionLoad += earDiff * earAlpha
            if targetEarLoad == 0.0 && b.earCompressionLoad < 1e-4 {
                b.earCompressionLoad = 0.0
            }
        }
    }

    private func applyGrabSpring(bodyIndex bi: Int, walls: [WallObstacleV3], dt: Double) {
        let b = balloons[bi]
        guard b.grabSpringActive,
              let target = b.grabSpringTarget,
              b.grabSpringWeights.count == b.vertexCount,
              b.vertexCount > 0 else { return }

        let n = b.vertexCount
        var totalMass = 0.0
        for i in 0..<n { totalMass += b.masses[i] }
        guard totalMass > 1e-9 else { return }

        // Check if grabbed balloon is actively pressing against a peer balloon so we can use an extra-plush,
        // overdamped spring while in peer contact and a crisp critically-tuned spring during free drag.
        var peerNormSum = SIMD2<Double>.zero
        var peerHitN = 0
        if balloons.count >= 2 && bi < pairHitMask.count && pairHitMask[bi].count == n {
            for i in 0..<n where pairHitMask[bi][i] && pairHitCount[bi][i] > 0 {
                peerNormSum += pairHitNorm[bi][i]
                peerHitN += 1
            }
        }
        let inPeerContact = peerHitN >= 2

        // Critically-tuned spring with dominant rigid body share (88%) eliminates
        // mouse-drag membrane excitation & cursor-stop ringing while staying crisp and responsive.
        let omega = inPeerContact ? 36.0 : 58.0
        let zeta = inPeerContact ? 1.05 : 0.90
        let bodyShare = 0.88
        let localShare = 1.0 - bodyShare

        var pAnchor = SIMD2<Double>.zero
        var vAnchor = SIMD2<Double>.zero
        var invRespMass = 0.0
        for i in 0..<n {
            let wi = b.grabSpringWeights[i]
            if wi == 0.0 { continue }
            let mi = max(b.masses[i], 1e-6)
            pAnchor += wi * b.positions[i]
            vAnchor += wi * b.velocities[i]
            let share = bodyShare * (mi / totalMass) + localShare * wi
            invRespMass += wi * share / mi
        }
        let anchorResp = (invRespMass.isFinite && invRespMass > 0.0) ? invRespMass : (1.0 / totalMass)

        // Smoothly clamp grab target past static display boundary walls & rounded windows (allow at most 25 mm inside)
        var effectiveTarget = target
        for w in walls {
            switch w {
            case .halfPlane, .roundedRect:
                let (dT, nW) = w.evaluate(effectiveTarget)
                if dT < -0.025 {
                    effectiveTarget += (-0.025 - dT) * nW
                }
            default:
                break
            }
        }

        // Smoothly slewed deformation brake prevents ribbon stretching during fast drags / lag spikes
        let rEq = sqrt(max(b.refStandardArea, 1e-4) / Double.pi)
        let devRatio = b.lastMaxShapeDeviation / max(rEq, 0.03)
        let rawBrake = devRatio <= 0.24 ? 1.0 : max(0.25, 1.0 - (devRatio - 0.24) / 0.32)
        let slewStep = 12.0 * dt
        let brake = min(max(rawBrake, b.grabBrakeState - slewStep), b.grabBrakeState + slewStep)
        b.grabBrakeState = brake

        let k = omega * omega * totalMass
        let c = 2.0 * zeta * omega * totalMass
        let denom = 1.0 + brake * (c * dt + k * dt * dt) * anchorResp
        var f = ((effectiveTarget - pAnchor) * k - vAnchor * (c + k * dt)) * (brake / denom)

        // Screen-edge and rounded-window drag cushion: progressively soften force pushing deeper into obstacles
        for w in walls {
            switch w {
            case let .halfPlane(nW, off):
                let along = f.x * nW.x + f.y * nW.y
                guard along < 0.0 else { continue }
                var minD = Double.infinity
                for i in 0..<n {
                    let p = b.positions[i]
                    let d = p.x * nW.x + p.y * nW.y - off
                    if d < minD { minD = d }
                }
                if minD < 0.022 {
                    let cushion = min(1.0, max(0.0, minD / 0.022))
                    let scale = 0.04 + 0.96 * cushion
                    f -= nW * (along * (1.0 - scale))
                }
            case .roundedRect:
                var minD = Double.infinity
                var nMin = SIMD2<Double>.zero
                for i in 0..<n {
                    let (d, nW) = w.evaluate(b.positions[i])
                    if d < minD {
                        minD = d
                        nMin = nW
                    }
                }
                if minD < 0.015 {
                    let along = simd_dot(f, nMin)
                    if along < 0.0 {
                        let cushion = min(1.0, max(0.0, minD / 0.015))
                        let scale = 0.15 + 0.85 * cushion
                        f -= nMin * (along * (1.0 - scale))
                    }
                }
            default:
                break
            }
        }

        // Peer-balloon drag cushion: softens inward force when dragging a balloon hard into another balloon
        // so inter-balloon contact stays plush and ripple-free instead of slamming at 15g!
        if inPeerContact {
            let nLen = simd_length(peerNormSum)
            if nLen > 1e-6 {
                let nPeer = peerNormSum / nLen
                let along = simd_dot(f, nPeer)
                if along < 0.0 {
                    let cushionScale = 0.30
                    f -= nPeer * (along * (1.0 - cushionScale))
                }
            }
        }

        // Bounded force and response-speed limit (guarantees calm, plush drag even on frame hitches)
        let maxF = inPeerContact ? max(2.4, 2.6 * totalMass * 9.81) : max(4.4, 4.0 * totalMass * 9.81)
        let errLen = simd_length(effectiveTarget - pAnchor)
        let vLen = simd_length(vAnchor)
        let respSpeed = omega * errLen + 2.0 * zeta * vLen
        let respLimit = totalMass * omega * min(respSpeed, 9.5)
        let limit = min(maxF, respLimit)
        let fLen = simd_length(f)
        if fLen > limit && fLen > 1e-12 {
            f *= limit / fLen
        }

        // Apply per-substep velocity impulse directly (leave `b.externalForces` read-only across substeps)
        let invMass = 1.0 / totalMass
        for i in 0..<n {
            var fi = f * (bodyShare * b.masses[i] * invMass)
            let wi = b.grabSpringWeights[i]
            if wi != 0.0 {
                fi += f * (localShare * wi)
            }
            let mi = max(b.masses[i], 1e-6)
            b.velocities[i] += (fi / mi) * dt
        }
    }

    private func stepSub(dt: Double, walls: [WallObstacleV3]) {
        let count = balloons.count
        pairContacts.removeAll(keepingCapacity: true)

        // 1. Axial 1D diffusion (`notes`) + soft grab spring + symplectic Euler predict + pin anchors
        for bi in 0..<count {
            let b = balloons[bi]
            let n = b.vertexCount
            if !b.gas.centerline.isEmpty {
                let oc = b.loops.first?.count ?? n
                b.gas.stepDiffusion(positions: b.positions, outerCount: oc, dt: dt, totalMoles: b.totalMoles)
            }

            // Element-by-element copy into pre-allocated scratch buffers (zero CoW allocation)
            for i in 0..<n {
                prevPositions[bi][i] = b.positions[i]
                prevVelocities[bi][i] = b.velocities[i]
                depenBias[bi][i] = .zero
            }
            wallContacts[bi].removeAll(keepingCapacity: true)

            if b.softness > 0.0 && b.grabSpringActive {
                applyGrabSpring(bodyIndex: bi, walls: walls, dt: dt)
            }

            let drag = exp(-b.airDrag * dt)
            let gVec = SIMD2<Double>(0.0, -b.gravityAccel)
            if b.softness > 0.0 {
                for i in 0..<n {
                    let m = max(b.masses[i], 1e-6)
                    var vi = b.velocities[i] * drag + (b.externalForces[i] / m + gVec) * dt
                    // Quadratic aerodynamic drag (calibrated to real 12" latex balloon C_d * rho * A / (2 m_eff))
                    // gives airy, floaty tosses and gentle post-bounce hang time without deadening light drift
                    let s2 = vi.x * vi.x + vi.y * vi.y
                    if s2 > 1e-8 {
                        let spd = sqrt(s2)
                        vi /= (1.0 + 0.85 * spd * dt)
                        if s2 > Self.maxVertexSpeedSq {
                            vi *= Self.maxVertexSpeed / spd
                        }
                    }
                    b.velocities[i] = vi
                    b.positions[i] += vi * dt
                }
            }

            // Pin multi-vertex anchor (only used for pinned balloons; grabbing uses applyGrabSpring above)
            if let tgt = b.anchorTarget, b.anchorStiffness > 0.0, b.anchorWeights.count == n {
                let massFloor = b.waterArea > 1e-9
                    ? (0.08 * b.masses.reduce(0.0, +) / Double(max(1, n)))
                    : 1e-6
                var pAnchor = SIMD2<Double>.zero
                var wSum = 0.0
                var w2Sum = 0.0
                for i in 0..<n {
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
                    for i in 0..<n {
                        let wi = b.anchorWeights[i]
                        if wi == 0.0 { continue }
                        let invM = 1.0 / max(b.masses[i], massFloor)
                        b.positions[i] += (lam * wi * invM) * err
                    }
                }
            }

            if let gv = b.grabVertex, let gt = b.grabTarget, b.grabStiffness > 0.0, gv < n {
                let invM = 1.0 / max(b.masses[gv], 1e-6)
                let alpha = 1.0 / max(b.grabStiffness * dt * dt, 1e-9)
                let gain = invM / (invM + alpha)
                let pull = gain * (gt - b.positions[gv])
                let oc = b.loops.first?.count ?? n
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
            b.projectEdgesKnotAndUnfold(subDt: dt, walls: walls)
        }

        // 3. Wall & swept-window collision + static/Coulomb friction
        for bi in 0..<count {
            if balloons[bi].softness <= 0.0 && walls.isEmpty { continue }
            resolveWalls(for: bi, walls: walls, dt: dt, recordContacts: true)
        }

        // 4. Symmetric Jacobi balloon-balloon collision + curved seam fairing + penetration-free final pass
        if count >= 2 {
            var hadAnyPair = false
            for closure in 0..<4 {
                let rampScale: Double
                switch closure {
                case 0: rampScale = 0.82
                case 1: rampScale = 0.92
                default: rampScale = 1.0
                }
                lastMaxResidualPairPen = 0.0
                for bi in 0..<count {
                    let n = balloons[bi].vertexCount
                    for i in 0..<n {
                        pairHitMask[bi][i] = false
                        pairHitNorm[bi][i] = .zero
                        pairHitCount[bi][i] = 0
                    }
                }
                let prevContactCount = pairContacts.count
                let hits = resolveBalloonPairs(
                    dt: dt,
                    softScaleOverride: rampScale,
                    recordContacts: true,
                    applyFriction: closure == 0
                )
                if hits == 0 { break }
                // Keep only the latest active closure pass's contacts (prevents 4x duplicate damping stacking)
                if prevContactCount > 0 && pairContacts.count > prevContactCount {
                    pairContacts.removeFirst(prevContactCount)
                }
                hadAnyPair = true
                smoothPairContactSeams(passes: closure < 2 ? 3 : 2)
                for bi in 0..<count {
                    resolveWalls(for: bi, walls: walls, dt: dt, recordContacts: false)
                }
                if closure >= 1 && lastMaxResidualPairPen < 0.0004 { break }
            }
            if hadAnyPair {
                _ = resolveBalloonPairs(dt: dt, softScaleOverride: 1.0, recordContacts: false, applyFriction: false)
                smoothPairContactSeams(passes: 1, tangentialWeight: 0.0)
                for bi in 0..<count {
                    resolveWalls(for: bi, walls: walls, dt: dt, recordContacts: false)
                }
            }
        }

        // 4b. Substep self-contact repulsion + general self-crossing guard ONCE per substep (after both walls & peer pairs)
        // so peer-crushed concave clefts (`notes`, `bunny`, `treble`) stay crossing-free without stacking `depenBias`!
        for bi in 0..<count {
            if balloons[bi].softness > 0.0 {
                balloons[bi].resolveSelfContactInSubstep(walls: walls, prevPositions: prevPositions[bi], depenBias: &depenBias[bi])
            }
        }

        // 5. Derive post-constraint velocities (subtracting excess deep-overlap depenetration bias to prevent flings)
        let invDt = 1.0 / dt
        for bi in 0..<count {
            let b = balloons[bi]
            let n = b.vertexCount
            if b.softness <= 0.0 {
                for i in 0..<n {
                    b.xCur[i] = b.positions[i]
                    b.xTilde[i] = b.positions[i]
                }
                continue
            }
            for i in 0..<n {
                var vNew = (b.positions[i] - prevPositions[bi][i] - depenBias[bi][i]) * invDt
                let s2 = vNew.x * vNew.x + vNew.y * vNew.y
                if s2 > Self.maxVertexSpeedSq {
                    vNew *= Self.maxVertexSpeed / sqrt(s2)
                }
                b.velocities[i] = vNew
            }

            // Compute mass-weighted rigid motion (vCom, omega)
            var mSum = 0.0
            var cMass = SIMD2<Double>.zero
            var vCom = SIMD2<Double>.zero
            for i in 0..<n {
                let mi = b.masses[i]
                mSum += mi
                cMass += mi * b.positions[i]
                vCom += mi * b.velocities[i]
            }
            if mSum > 1e-12 {
                cMass /= mSum
                vCom /= mSum
                var Lz = 0.0
                var Iz = 0.0
                for i in 0..<n {
                    let r = b.positions[i] - cMass
                    let vRel = b.velocities[i] - vCom
                    Lz += b.masses[i] * (r.x * vRel.y - r.y * vRel.x)
                    Iz += b.masses[i] * (r.x * r.x + r.y * r.y)
                }
                let omega = Iz > 1e-12 ? (Lz / Iz) : 0.0

                // Rigid-motion-preserving internal strain-rate damping:
                // stays light & lively in midair, ramps up smoothly under compression or self-contact to stop trembling
                // without ever attenuating rigid fall, bounce, rolling, or spin!
                let wcCount = wallContacts[bi].count
                let hasSelf = !b.activeSelfContacts.isEmpty
                var hasPairHit = false
                if count >= 2 {
                    for i in 0..<n where pairHitMask[bi][i] { hasPairHit = true; break }
                }
                let compFactor = max(
                    max(min(1.0, max(0.0, b.neckCompressionLoad * 0.9)), b.grabSpringActive ? 0.65 : 0.0),
                    max(min(1.0, Double(wcCount) / 8.0), (hasSelf || hasPairHit) ? 0.90 : 0.0)
                )
                let localStrainDamp = exp(-(4.5 + 22.0 * compFactor) * dt)
                for i in 0..<n {
                    let r = b.positions[i] - cMass
                    let vRigid = vCom + SIMD2<Double>(-omega * r.y, omega * r.x)
                    b.velocities[i] = vRigid + (b.velocities[i] - vRigid) * localStrainDamp
                }

                // Contact-vertex ripple velocity damping for ALL wall/window contacts (not just grabbed balloons!):
                // preserves rigid motion while killing high-frequency edge ripple/chatter on pressed boundaries.
                if !wallContacts[bi].isEmpty {
                    let dampN = b.grabSpringActive ? 0.36 : 0.32
                    let dampT = b.grabSpringActive ? 0.50 : 0.46
                    for wc in wallContacts[bi] {
                        let i = wc.vertex
                        let r = b.positions[i] - cMass
                        let vRigid = vCom + SIMD2<Double>(-omega * r.y, omega * r.x)
                        let vRel = b.velocities[i] - vRigid
                        let vnRel = simd_dot(vRel, wc.normal)
                        let vtRel = vRel - vnRel * wc.normal
                        b.velocities[i] = vRigid + (dampN * vnRel) * wc.normal + dampT * vtRel
                    }
                }

                // Contact-vertex ripple velocity damping along balloon-balloon contact seams (preserves rigid motion!)
                if hasPairHit {
                    let seamDampN = (!wallContacts[bi].isEmpty || b.grabSpringActive) ? 0.16 : 0.34
                    let seamDampT = (!wallContacts[bi].isEmpty || b.grabSpringActive) ? 0.26 : 0.46
                    for i in 0..<n where pairHitMask[bi][i] && pairHitCount[bi][i] > 0 {
                        let nRaw = pairHitNorm[bi][i]
                        let nLen = simd_length(nRaw)
                        guard nLen > 1e-8 else { continue }
                        let nUnit = nRaw / nLen
                        let r = b.positions[i] - cMass
                        let vRigid = vCom + SIMD2<Double>(-omega * r.y, omega * r.x)
                        let vRel = b.velocities[i] - vRigid
                        let vnRel = simd_dot(vRel, nUnit)
                        let vtRel = vRel - vnRel * nUnit
                        b.velocities[i] = vRigid + (seamDampN * vnRel) * nUnit + seamDampT * vtRel
                    }
                }

                // Static floor/wall rest & trapped-squeeze damping: kills ratchet creep & sandwiched micro-jitter.
                // Rigid-motion-preserving internal strain damping (`trapStrainDamp`) and normal chatter damping
                // apply whenever trapped between stationary opposing walls EVEN when touching a peer balloon
                // (e.g., `bunny` + `notes` pinned in a corner!), without stealing any free-collision momentum.
                var hasActivePeerContact = false
                for pc in pairContacts where pc.bodyA == bi || pc.bodyB == bi {
                    hasActivePeerContact = true
                    break
                }
                if !wallContacts[bi].isEmpty && !b.grabSpringActive && b.anchorTarget == nil {
                    var hasStaticWall = false
                    var allStaticWalls = true
                    var avgN = SIMD2<Double>.zero
                    var firstN: SIMD2<Double>? = nil
                    var hasOpposingWalls = false
                    var hasOpposingPeerSupport = false
                    var avgPeerN = SIMD2<Double>.zero
                    if hasPairHit {
                        for i in 0..<n where pairHitMask[bi][i] && pairHitCount[bi][i] > 0 {
                            avgPeerN += pairHitNorm[bi][i]
                        }
                        let pLen = simd_length(avgPeerN)
                        if pLen > 1e-6 { avgPeerN /= pLen } else { avgPeerN = .zero }
                    }
                    for wc in wallContacts[bi] {
                        let wv2 = wc.wallVel.x * wc.wallVel.x + wc.wallVel.y * wc.wallVel.y
                        if wv2 < 1e-8 {
                            hasStaticWall = true
                            avgN += wc.normal
                            if let fn = firstN {
                                if simd_dot(fn, wc.normal) < -0.35 { hasOpposingWalls = true }
                            } else {
                                firstN = wc.normal
                            }
                            if avgPeerN != .zero && simd_dot(avgPeerN, wc.normal) < -0.35 {
                                hasOpposingPeerSupport = true
                            }
                        } else {
                            allStaticWalls = false
                        }
                    }
                    // When pressed between opposing stationary walls OR sandwiched between a static wall and a peer balloon,
                    // calm residual rigid micro-oscillation, static-wall normal chatter, and internal strain jitter.
                    if (hasOpposingWalls || hasOpposingPeerSupport) && allStaticWalls {
                        let vComSpeed = simd_length(vCom)
                        let calmLimit = hasOpposingWalls ? (hasActivePeerContact ? 0.045 : 0.06) : 0.032
                        if vComSpeed < calmLimit && abs(omega) < 0.55 {
                            let calm = exp(-14.0 * dt)
                            let dVCom = (calm - 1.0) * vCom
                            let dOm = (calm - 1.0) * omega
                            for i in 0..<n {
                                let r = b.positions[i] - cMass
                                b.velocities[i] += dVCom + SIMD2<Double>(-dOm * r.y, dOm * r.x)
                            }
                        }
                        let trapStrainDamp = exp(-(hasActivePeerContact ? 90.0 : 55.0) * dt)
                        for i in 0..<n {
                            let r = b.positions[i] - cMass
                            let vRigid = vCom + SIMD2<Double>(-omega * r.y, omega * r.x)
                            b.velocities[i] = vRigid + (b.velocities[i] - vRigid) * trapStrainDamp
                        }
                        for wc in wallContacts[bi] {
                            let i = wc.vertex
                            let vn = simd_dot(b.velocities[i], wc.normal)
                            if abs(vn) < 0.25 {
                                b.velocities[i] -= (0.72 * vn) * wc.normal
                            }
                        }
                    }
                    if hasStaticWall && !hasActivePeerContact {
                        let nLen = simd_length(avgN)
                        if nLen > 1e-6 {
                            let nUnit = avgN / nLen
                            let tUnit = SIMD2<Double>(nUnit.y, -nUnit.x)
                            let vComTan = vCom.x * tUnit.x + vCom.y * tUnit.y
                            let vComNorm = vCom.x * nUnit.x + vCom.y * nUnit.y
                            if abs(vComTan) < 0.055 && abs(vComNorm) < 0.08 && abs(omega) < 0.55 {
                                for wc in wallContacts[bi] {
                                    let wv2 = wc.wallVel.x * wc.wallVel.x + wc.wallVel.y * wc.wallVel.y
                                    if wv2 >= 1e-8 { continue }
                                    let i = wc.vertex
                                    let n = wc.normal
                                    let vn = b.velocities[i].x * n.x + b.velocities[i].y * n.y
                                    let vt = b.velocities[i] - vn * n
                                    b.velocities[i] = (abs(vn) < 0.08 ? 0.35 * vn : vn) * n + 0.15 * vt
                                }
                                if abs(vComTan) < 0.032 {
                                    let dampShift = (-vComTan) * tUnit
                                    for i in 0..<n {
                                        b.velocities[i] += dampShift
                                    }
                                    // Cancel horizontal ratchet position drift on freely resting balloon (never when pinched between opposing walls!)
                                    if !hasOpposingWalls && b.externalForces.allSatisfy({ abs($0.x * tUnit.x + $0.y * tUnit.y) < 1e-4 }) {
                                        var dComTan = 0.0
                                        for i in 0..<n {
                                            let dp = b.positions[i] - prevPositions[bi][i]
                                            dComTan += b.masses[i] * (dp.x * tUnit.x + dp.y * tUnit.y)
                                        }
                                        dComTan /= mSum
                                        if abs(dComTan) < 0.0004 {
                                            let posFix = (-dComTan) * tUnit
                                            for i in 0..<n {
                                                b.positions[i] += posFix
                                            }
                                        }
                                    }
                                }
                                if abs(omega) < 0.15 && wallContacts[bi].count >= 3 {
                                    let dampOmega = -0.35 * omega
                                    for i in 0..<n {
                                        let r = b.positions[i] - cMass
                                        b.velocities[i] += SIMD2<Double>(-dampOmega * r.y, dampOmega * r.x)
                                    }
                                }
                            }
                        }
                    } else if hasStaticWall && allStaticWalls && hasActivePeerContact && !hasOpposingWalls && !hasOpposingPeerSupport {
                        // Static-floor creep killer when multiple balloons rest calmly side-by-side on the floor
                        let nLen = simd_length(avgN)
                        if nLen > 1e-6 {
                            let nUnit = avgN / nLen
                            let tUnit = SIMD2<Double>(nUnit.y, -nUnit.x)
                            let vComTan = vCom.x * tUnit.x + vCom.y * tUnit.y
                            let vComNorm = vCom.x * nUnit.x + vCom.y * nUnit.y
                            if abs(vComTan) < 0.025 && abs(vComNorm) < 0.040 && abs(omega) < 0.25 {
                                for wc in wallContacts[bi] {
                                    let i = wc.vertex
                                    let n = wc.normal
                                    let vn = b.velocities[i].x * n.x + b.velocities[i].y * n.y
                                    let vt = b.velocities[i] - vn * n
                                    b.velocities[i] = vn * n + 0.15 * vt
                                }
                                let dampShift = (-0.85 * vComTan) * tUnit
                                for i in 0..<n {
                                    b.velocities[i] += dampShift
                                }
                                if b.externalForces.allSatisfy({ abs($0.x * tUnit.x + $0.y * tUnit.y) < 1e-4 }) {
                                    var dComTan = 0.0
                                    for i in 0..<n {
                                        let dp = b.positions[i] - prevPositions[bi][i]
                                        dComTan += b.masses[i] * (dp.x * tUnit.x + dp.y * tUnit.y)
                                    }
                                    dComTan /= mSum
                                    if abs(dComTan) < 0.00035 {
                                        let posFix = (-dComTan) * tUnit
                                        for i in 0..<n {
                                            b.positions[i] += posFix
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Optional wall restitution (default 0.0 — XPBD shape/gas rebound is naturally soft & cute)
            if wallRestitution > 0.0 && !wallContacts[bi].isEmpty {
                for wc in wallContacts[bi] {
                    let i = wc.vertex
                    let n = wc.normal
                    let wv = wc.wallVel
                    let vnIn = (prevVelocities[bi][i].x - wv.x) * n.x + (prevVelocities[bi][i].y - wv.y) * n.y
                    if vnIn < -0.12 {
                        let vnCur = (b.velocities[i].x - wv.x) * n.x + (b.velocities[i].y - wv.y) * n.y
                        let targetVn = -wallRestitution * vnIn
                        if vnCur < targetVn {
                            b.velocities[i] += (targetVn - vnCur) * n
                        }
                    }
                }
            }

            for i in 0..<n {
                b.xCur[i] = b.positions[i]
                b.xTilde[i] = b.positions[i]
            }
        }

        // 5b. Symmetric self-contact relative velocity damping (eliminates concave-cleft & thin-beam pinch tremor)
        for bi in 0..<count {
            let b = balloons[bi]
            guard b.softness > 0.0, !b.activeSelfContacts.isEmpty else { continue }
            for sc in b.activeSelfContacts {
                let c0 = 1.0 - sc.t
                let c1 = sc.t
                let n = sc.normal
                let wA = 1.0 / max(b.masses[sc.vA], 1e-6)
                let w0 = 1.0 / max(b.masses[sc.s0], 1e-6)
                let w1 = 1.0 / max(b.masses[sc.s1], 1e-6)
                let denom = wA + c0 * c0 * w0 + c1 * c1 * w1
                guard denom > 1e-12 else { continue }

                let vA = b.velocities[sc.vA]
                let vB = c0 * b.velocities[sc.s0] + c1 * b.velocities[sc.s1]
                let vRel = vA - vB
                let vn = vRel.x * n.x + vRel.y * n.y
                let vTan = vRel - vn * n
                let dv = -(0.86 * vn) * n - 0.68 * vTan
                let j = dv / denom
                b.velocities[sc.vA] += wA * j
                b.velocities[sc.s0] -= (c0 * w0) * j
                b.velocities[sc.s1] -= (c1 * w1) * j
            }
            // Extra local strain calm on active self-contact vertices when pinned against static walls
            if !wallContacts[bi].isEmpty && !b.grabSpringActive {
                var mSum = 0.0, vCom = SIMD2<Double>.zero
                for i in 0..<b.vertexCount {
                    mSum += b.masses[i]
                    vCom += b.masses[i] * b.velocities[i]
                }
                if mSum > 1e-12 {
                    vCom /= mSum
                    for sc in b.activeSelfContacts {
                        for vi in [sc.vA, sc.s0, sc.s1] {
                            b.velocities[vi] = vCom + 0.35 * (b.velocities[vi] - vCom)
                        }
                    }
                }
            }
        }

        // 6. Symmetric inter-balloon contact damping (unconditional closing damping kills seam chatter/ripples)
        if !pairContacts.isEmpty {
            for pc in pairContacts {
                let bA = balloons[pc.bodyA]
                let bB = balloons[pc.bodyB]
                let c0 = 1.0 - pc.t
                let c1 = pc.t
                let n = pc.normal
                let wA = 1.0 / max(bA.masses[pc.vertexA], 1e-6)
                let wB0 = 1.0 / max(bB.masses[pc.segB0], 1e-6)
                let wB1 = 1.0 / max(bB.masses[pc.segB1], 1e-6)
                let denom = wA + c0 * c0 * wB0 + c1 * c1 * wB1
                guard denom > 1e-12 else { continue }

                let vACur = bA.velocities[pc.vertexA]
                let vBCur = c0 * bB.velocities[pc.segB0] + c1 * bB.velocities[pc.segB1]
                let vRel = vACur - vBCur
                let vn = vRel.x * n.x + vRel.y * n.y
                let vTan = vRel - vn * n
                let pinnedOrGrabbed = (!wallContacts[pc.bodyA].isEmpty && !wallContacts[pc.bodyB].isEmpty)
                    || bA.grabSpringActive || bB.grabSpringActive
                let pairDampN = pinnedOrGrabbed ? 0.76 : 0.48
                let pairDampT = pinnedOrGrabbed ? 0.56 : 0.36
                let tanSpeedSqLimit = pinnedOrGrabbed ? 0.16 : 0.030
                var dv = SIMD2<Double>.zero
                if vn < 0.0 || abs(vn) < 0.35 {
                    dv -= (pairDampN * vn) * n
                }
                if (vRel.x * vRel.x + vRel.y * vRel.y) < tanSpeedSqLimit {
                    dv -= pairDampT * vTan
                }
                if dv.x != 0.0 || dv.y != 0.0 {
                    let j = dv / denom
                    bA.velocities[pc.vertexA] += wA * j
                    bB.velocities[pc.segB0] -= (c0 * wB0) * j
                    bB.velocities[pc.segB1] -= (c1 * wB1) * j
                }

                if balloonRestitution > 0.0 {
                    let vA0 = prevVelocities[pc.bodyA][pc.vertexA]
                    let vB0 = c0 * prevVelocities[pc.bodyB][pc.segB0] + c1 * prevVelocities[pc.bodyB][pc.segB1]
                    let vnIn = (vA0.x - vB0.x) * n.x + (vA0.y - vB0.y) * n.y
                    if vnIn < -0.12 {
                        let vnCur = (bA.velocities[pc.vertexA].x - (c0 * bB.velocities[pc.segB0].x + c1 * bB.velocities[pc.segB1].x)) * n.x
                            + (bA.velocities[pc.vertexA].y - (c0 * bB.velocities[pc.segB0].y + c1 * bB.velocities[pc.segB1].y)) * n.y
                        let target = -balloonRestitution * vnIn
                        if vnCur < target {
                            let j = (target - vnCur) / denom
                            bA.velocities[pc.vertexA] += (j * wA) * n
                            bB.velocities[pc.segB0] -= (j * c0 * wB0) * n
                            bB.velocities[pc.segB1] -= (j * c1 * wB1) * n
                        }
                    }
                }
            }
        }
    }

    private func resolveWalls(for bi: Int, walls: [WallObstacleV3], dt: Double, recordContacts: Bool) {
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

    private func enforceWindowMaterialOrder(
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

    private func smoothPairContactSeams(passes: Int = 3, tangentialWeight: Double = 0.24) {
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
    private func resolveBalloonPairs(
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

    private func resolvePairDirection(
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
