import Foundation
import BalloonCore

/// Unified, zero-allocation, checked-exclusivity 2D soft-body balloon state & physics core (`SolverV3`).
/// Integrates BDF1 implicit inertia, C1/C2 latex tension, discrete turning-angle curvature bending,
/// body-only frozen co-rotational mold energy, 3D-equivalent cavity pressure (+ 1D `notes` diffusion),
/// shear-braced 6-vertex knot preservation, and 2D IPC/CCD contact barriers in a single Newton-PCG loop.
public final class SolverV3Balloon: @unchecked Sendable {
    public let id: Int
    public let shape: String
    public var positions: [SIMD2<Double>]
    public var velocities: [SIMD2<Double>]
    public let restPositions: [SIMD2<Double>]
    public let restEdgeLengths: [Double]
    public let restCurvature: [Double]
    public let baseMoldWeight: [Double]
    public let thicknessProfile: [Double]
    public let designCornerMask: [Bool]
    public let loops: [LoopInfo]
    public let nozzle: NozzleIndices
    public let vertexCount: Int

    public var masses: [Double]
    public var totalMoles: Double
    public var material: LatexMaterialV3
    public var softness: Double = 50.0       // 0 = frozen shape, 50 = default, 100 = zero tension (max vol capped)
    public var neckSoftness: Double = 50.0   // 0..100 governs neck/shoulder compliance
    public var isTied: Bool = true
    public var airDrag: Double = 0.65
    public var bendStiffness: Double = 9.0e-6
    public var baseMoldStiffness: Double = 22.0
    public var wallDHat: Double = 0.0012
    public var wallContactK: Double = 1.4e6

    // Precomputed rest invariants
    public let restOuterArea: Double
    public let restHoleAreas: [Double]
    public let restNetArea: Double
    public let dualRestLength: [Double]
    public var gas: GasCavityModel

    // 6-vertex shear-braced knot pairs: (a, b, restDist, stiffness)
    public var knotPairs: [(a: Int, b: Int, restDist: Double, stiffness: Double)] = []
    public var edgeNext: [Int]
    public var edgePrev: [Int]

    // Pre-allocated Newton/PCG scratch buffers (zero heap allocation in hot step!)
    public var loopFactorizers: [ArrowBorderedCyclicLDL]
    public var xTilde: [SIMD2<Double>]
    public var xCur: [SIMD2<Double>]
    public var xTry: [SIMD2<Double>]
    public var grad: [SIMD2<Double>]
    public var dx: [SIMD2<Double>]
    public var gradA: [SIMD2<Double>]
    public var lBarLagged: [Double]
    public var effMoldW: [Double]
    public var moldTarget: [SIMD2<Double>]
    public var hasMoldTarget: Bool = false
    public var pcgScratch: PCGScratch = PCGScratch()
    public var lastSingleBulkK: Double = 0.0
    public var lastArea: Double = 0.0

    // Diagnostics
    public var lastNewtonIters: Int = 0
    public var lastPCGIters: Int = 0
    public var armijoFallbacks: Int = 0

    // Optional grab / pointer constraint
    public var grabVertex: Int? = nil
    public var grabTarget: SIMD2<Double>? = nil
    public var grabStiffness: Double = 0.0

    public init(
        id: Int = 1,
        asset: BalloonMeshAssetV2,
        material: LatexMaterialV3 = .calibrated,
        moldStiffness: Double? = nil,
        initialLinearScale: Double = 4.2
    ) {
        self.id = id
        self.shape = asset.shape
        let n = asset.vertexCount
        self.vertexCount = n
        self.loops = asset.loops
        self.nozzle = asset.nozzle
        self.material = material

        let rest = asset.restPositions.map { SIMD2<Double>($0.x, $0.y) }
        self.restPositions = rest
        self.positions = rest
        self.velocities = [SIMD2<Double>](repeating: .zero, count: n)
        self.restEdgeLengths = asset.restEdgeLengths.map { max($0, 1e-6) }
        self.restCurvature = asset.restCurvature
        self.baseMoldWeight = asset.moldWeight
        self.thicknessProfile = asset.thicknessProfile
        self.designCornerMask = asset.designCornerMask

        // Build loop prev/next topology
        var nxt = [Int](repeating: 0, count: n)
        var prv = [Int](repeating: 0, count: n)
        var dualL = [Double](repeating: 0.001, count: n)
        for lp in asset.loops where lp.count >= 3 {
            let s = lp.start, c = lp.count
            for k in 0..<c {
                let cur = s + k
                let nx = s + (k + 1) % c
                let pr = s + (k - 1 + c) % c
                nxt[cur] = nx
                prv[cur] = pr
                dualL[cur] = 0.5 * (asset.restEdgeLengths[pr] + asset.restEdgeLengths[cur])
            }
        }
        self.edgeNext = nxt
        self.edgePrev = prv
        self.dualRestLength = dualL

        // Masses proportional to dual rest arc length (1.8x denser on knot cluster)
        let totalDual = max(dualL.reduce(0.0, +), 1e-9)
        var mArr = [Double](repeating: 0.0, count: n)
        let oc = asset.loops.first?.count ?? n
        let knotSet = Set([0, 1, 2, oc - 3, oc - 2, oc - 1])
        for i in 0..<n {
            var mi = PhysicsConstants.latexMass * (dualL[i] / totalDual)
            if knotSet.contains(i) { mi *= 1.8 }
            mArr[i] = max(mi, 1e-7)
        }
        self.masses = mArr

        // Compute rest areas
        func loopArea(_ lp: LoopInfo) -> Double {
            var a = 0.0
            for k in 0..<lp.count {
                let p = rest[lp.start + k]
                let q = rest[lp.start + (k + 1) % lp.count]
                a += p.x * q.y - q.x * p.y
            }
            return 0.5 * a
        }
        let oArea = asset.loops.first.map { loopArea($0) } ?? 0.0045
        var hAreas: [Double] = []
        for lp in asset.loops.dropFirst() { hAreas.append(max(-loopArea(lp), 1e-8)) }
        self.restOuterArea = oArea
        self.restHoleAreas = hAreas
        self.restNetArea = max(oArea - hAreas.reduce(0.0, +), 1e-6)

        // Default mold stiffness scaled gently so sculpted shapes hold silhouette without stiffness
        if let moldStiffness {
            self.baseMoldStiffness = moldStiffness
        } else {
            switch asset.shape {
            case "round": self.baseMoldStiffness = 6.0
            case "notes", "treble": self.baseMoldStiffness = 52.0
            default: self.baseMoldStiffness = 34.0
            }
        }

        // 6-vertex shear-braced knot springs (matches Phase 1 crisp knot geometry)
        if oc >= 8 {
            func dist0(_ a: Int, _ b: Int) -> Double {
                let d = rest[a] - rest[b]
                return sqrt(d.x * d.x + d.y * d.y)
            }
            self.knotPairs = [
                (1, oc - 2, max(dist0(1, oc - 2), 0.0022), 1400.0),
                (0, oc - 1, max(dist0(0, oc - 1), 0.0032), 850.0),
                (2, oc - 3, dist0(2, oc - 3) * 1.05, 420.0),
                (0, oc - 2, max(dist0(0, oc - 2), 0.0022), 950.0),
                (1, oc - 1, max(dist0(1, oc - 1), 0.0022), 950.0),
                (1, oc - 3, max(dist0(1, oc - 3), 0.0020), 600.0),
                (2, oc - 2, max(dist0(2, oc - 2), 0.0020), 600.0),
                (0, 2, dist0(0, 2), 450.0),
                (oc - 1, oc - 3, dist0(oc - 1, oc - 3), 450.0),
            ]
        }

        // Pre-build per-loop Arrow-Bordered Cyclic LDL^T preconditioners
        var factorizers: [ArrowBorderedCyclicLDL] = []
        for (idx, lp) in asset.loops.enumerated() where lp.count >= 6 {
            factorizers.append(ArrowBorderedCyclicLDL(
                loopStart: lp.start,
                loopCount: lp.count,
                borderVertices: idx == 0 ? 6 : 4,
                bw: 5
            ))
        }
        self.loopFactorizers = factorizers

        self.xTilde = rest
        self.xCur = rest
        self.xTry = rest
        self.grad = [SIMD2<Double>](repeating: .zero, count: n)
        self.dx = [SIMD2<Double>](repeating: .zero, count: n)
        self.gradA = [SIMD2<Double>](repeating: .zero, count: n)
        self.lBarLagged = dualL
        self.effMoldW = [Double](repeating: 0.0, count: n)
        self.moldTarget = rest
        self.lastArea = self.restNetArea

        let cV = PhysicsConstants.areaToVolumeCoefficient
        let pEnv = PhysicsConstants.standardAtmosphere
        let rt = PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature
        let aEq = self.restNetArea * initialLinearScale * initialLinearScale
        let rEq = sqrt(aEq / Double.pi)
        let tEq = material.tensionAndSlope(lambda: initialLinearScale, tensionScale: 1.0).tension
        let dp = 2.0 * tEq / max(rEq, 1e-4)
        let effRestA = asset.centerlineNodes.count >= 2 ? restNetArea : max(oArea - 0.24 * hAreas.reduce(0.0, +), 1e-6)
        let aEffEq = effRestA * initialLinearScale * initialLinearScale
        let vEffEq = cV * aEffEq * sqrt(aEffEq)
        let mInit = (pEnv + dp) * vEffEq / rt
        self.totalMoles = mInit
        self.gas = GasCavityModel(vertexCount: n, centerline: asset.centerlineNodes, initialMoles: mInit)

        // Start in equilibrium pose if inflated (`initialLinearScale > 1.05`)
        if abs(initialLinearScale - 1.0) > 0.05 && initialLinearScale <= asset.lambdaMax {
            let s0 = (initialLinearScale - 1.0) / (BalloonCalibration.lambdaStd - 1.0)
            let kf = asset.referenceOutlines
            if s0 <= 1.0 {
                let u = min(max(s0, 0.0), 1.0)
                for i in 0..<n {
                    let a = kf.deflated[i], b = kf.standard[i]
                    self.positions[i] = SIMD2(a.x * (1 - u) + b.x * u, a.y * (1 - u) + b.y * u)
                }
            } else {
                let u = min(max((initialLinearScale - BalloonCalibration.lambdaStd) / (asset.lambdaMax - BalloonCalibration.lambdaStd), 0.0), 1.0)
                for i in 0..<n {
                    let a = kf.standard[i], b = kf.max[i]
                    self.positions[i] = SIMD2(a.x * (1 - u) + b.x * u, a.y * (1 - u) + b.y * u)
                }
            }
        }
    }

    public func setInflationScale(_ linearScale: Double, aroundNode preferredNode: Int? = nil) {
        let effRestA = gas.centerline.count >= 2 ? restNetArea : max(restOuterArea - gas.holePressureCoupling * restHoleAreas.reduce(0.0, +), 1e-6)
        let aEq = effRestA * linearScale * linearScale
        let vEq = gas.cV * aEq * sqrt(aEq)
        let rEq = sqrt(aEq / Double.pi)
        let tEq = material.tensionAndSlope(lambda: linearScale, tensionScale: effectiveTensionScale()).tension
        let dp = 2.0 * tEq / max(rEq, 1e-4)
        let moles = (gas.pEnv + dp) * vEq / gas.rt
        totalMoles = moles
        gas.setTotalMoles(moles, aroundNode: preferredNode)
    }

    public func effectiveTensionScale() -> Double {
        if softness <= 0.0 { return 1.0 }
        if softness >= 100.0 { return 0.015 } // Soft R12 near-zero tension bounded smoothly by max volume cap
        return SoftnessMapping.tensionScale(softness)
    }

    /// Computes frozen co-rotational mold target & lagged dual arc lengths at the start of an outer Newton iteration.
    public func prepareOuterNewtonIteration(x: [SIMD2<Double>], squeezeFactor: Double) {
        // 1. Update lagged dual arc lengths l_bar & frozen 1D gas surrogate
        gas.prepareOuterSurrogate(positions: x, loops: loops, totalMoles: totalMoles)
        for i in 0..<vertexCount {
            let em = x[i] - x[edgePrev[i]]
            let ep = x[edgeNext[i]] - x[i]
            let lm = sqrt(em.x * em.x + em.y * em.y)
            let lp = sqrt(ep.x * ep.x + ep.y * ep.y)
            lBarLagged[i] = max(0.5 * (lm + lp), 1e-6)
        }

        // 2. Effective mold weights (softness-scaled & zero on neck/shoulder/holes)
        let tScale = softness >= 100.0 ? 0.05 : min(3.0, max(0.25, effectiveTensionScale()))
        var wSum = 0.0
        for i in 0..<vertexCount {
            let w = baseMoldWeight[i] * baseMoldStiffness * squeezeFactor * tScale
            effMoldW[i] = w
            wSum += w
        }
        guard wSum > 1e-12 else {
            hasMoldTarget = false
            return
        }
        hasMoldTarget = true

        // Current signed outer & net area -> freeze body area scale & scale s_cur
        var outerAreaNow = 0.0
        var netA = 0.0
        for (lIdx, lp) in loops.enumerated() where lp.count >= 3 {
            var a = 0.0
            for k in 0..<lp.count {
                let p = x[lp.start + k]
                let q = x[lp.start + (k + 1) % lp.count]
                a += p.x * q.y - q.x * p.y
            }
            if lIdx == 0 { outerAreaNow = 0.5 * a }
            netA += 0.5 * a
        }
        gas.frozenBodyAreaScale = max(1.0, outerAreaNow / max(restOuterArea, 1e-6))
        let sCur = sqrt(max(netA / restNetArea, 0.25))

        // Weighted Procrustes 2D best-fit rotation strictly from outer-loop body mold weights
        let outerCount = loops.first?.count ?? vertexCount
        var c0 = SIMD2<Double>.zero
        var c = SIMD2<Double>.zero
        for i in 0..<outerCount {
            let w = effMoldW[i]
            if w <= 0 { continue }
            c0 += (restPositions[i] * sCur) * w
            c += x[i] * w
        }
        c0 /= wSum
        c /= wSum

        var h00 = 0.0, h01 = 0.0, h10 = 0.0, h11 = 0.0
        for i in 0..<outerCount {
            let w = effMoldW[i]
            if w <= 0 { continue }
            let p0 = (restPositions[i] * sCur) - c0
            let p1 = x[i] - c
            h00 += w * p0.x * p1.x
            h01 += w * p0.x * p1.y
            h10 += w * p0.y * p1.x
            h11 += w * p0.y * p1.y
        }
        let angle = atan2(h01 - h10, h00 + h11)
        let cs = cos(angle), sn = sin(angle)
        for i in 0..<vertexCount {
            let p0 = (restPositions[i] * sCur) - c0
            moldTarget[i] = SIMD2(cs * p0.x - sn * p0.y + c.x, sn * p0.x + cs * p0.y + c.y)
        }
        // Soft co-rotational saddle centering for interior hole loops (shape-agnostic across donut/treble/custom)
        if loops.count > 1 {
            let holeScale = softness >= 100.0 ? 0.15 : min(3.0, max(0.35, effectiveTensionScale()))
            let holeMoldW = 0.50 * baseMoldStiffness * squeezeFactor * holeScale
            for lIdx in 1..<loops.count {
                let lp = loops[lIdx]
                for k in 0..<lp.count {
                    effMoldW[lp.start + k] = holeMoldW
                }
            }
        }
    }

    /// Evaluates exact total intrinsic + gas + wall energy `E(x)`, exact gradient `grad(x)`,
    /// and optionally assembles loop-banded `H_intrinsic` into `loopFactorizers`.
    public func evaluateEnergyAndGrad(
        x: [SIMD2<Double>],
        dt: Double,
        walls: [WallObstacleV3],
        buildHessian: Bool
    ) -> Double {
        let n = vertexCount
        let invDt2 = 1.0 / (dt * dt)
        let tScale = effectiveTensionScale()
        var energy = 0.0

        for i in 0..<n { grad[i] = .zero }
        if buildHessian {
            for fIdx in 0..<loopFactorizers.count {
                loopFactorizers[fIdx].reset(regularization: 1e-8)
            }
        }

        // Map vertex -> loopFactorizer index
        @inline(__always)
        func factorizerForVertex(_ v: Int) -> Int {
            for fIdx in 0..<loopFactorizers.count {
                let f = loopFactorizers[fIdx]
                if v >= f.loopStart && v < f.loopStart + f.loopCount { return fIdx }
            }
            return 0
        }

        // 1. Implicit BDF1 Inertia + Gravity
        let gAcc = PhysicsConstants.standardGravity
        for i in 0..<n {
            let mi = masses[i]
            let dxIn = x[i] - xTilde[i]
            let wIn = mi * invDt2
            energy += 0.5 * wIn * (dxIn.x * dxIn.x + dxIn.y * dxIn.y) + mi * gAcc * x[i].y
            grad[i] += wIn * dxIn + SIMD2(0.0, mi * gAcc)
            if buildHessian {
                let fIdx = factorizerForVertex(i)
                loopFactorizers[fIdx].addBlock2x2(globalI: i, globalJ: i, k00: wIn, k01: 0, k10: 0, k11: wIn)
            }
        }

        // 2. Membrane Stretch (C1/C2 latex + unbounded exponential tail)
        let depthEff = gas.depthEff
        for lp in loops where lp.count >= 3 {
            let fIdx = factorizerForVertex(lp.start)
            for k in 0..<lp.count {
                let i = lp.start + k
                let j = lp.start + (k + 1) % lp.count
                let d = x[j] - x[i]
                let len = max(sqrt(d.x * d.x + d.y * d.y), 1e-12)
                let l0 = restEdgeLengths[i]
                let lam = len / l0
                let eScale = tScale * thicknessProfile[i]
                var (tVal, dtVal) = material.tensionAndSlope(lambda: lam, tensionScale: eScale)
                energy += depthEff * l0 * material.energyDensity(lambda: lam, tensionScale: eScale)

                // Smooth C1 compressive anti-buckling floor (prevents zero-length segment inversion when softness=100 or pinched)
                if lam < 0.80 {
                    let comp = 0.80 - lam
                    let kComp = 6500.0 * thicknessProfile[i]
                    energy += 0.5 * depthEff * l0 * kComp * comp * comp
                    tVal -= kComp * comp
                    dtVal += kComp
                }

                let u = d / len
                let fEdge = (depthEff * tVal) * u
                grad[i] -= fEdge
                grad[j] += fEdge

                if buildHessian {
                    // Teran SPD Hessian projection
                    let kp = depthEff * max(dtVal / l0, 0.0)
                    let kt = depthEff * max(tVal / len, 0.0)
                    let k00 = kp * u.x * u.x + kt * u.y * u.y
                    let k01 = (kp - kt) * u.x * u.y
                    let k11 = kp * u.y * u.y + kt * u.x * u.x
                    loopFactorizers[fIdx].addBlock2x2(globalI: i, globalJ: i, k00: k00, k01: k01, k10: k01, k11: k11)
                    loopFactorizers[fIdx].addBlock2x2(globalI: j, globalJ: j, k00: k00, k01: k01, k10: k01, k11: k11)
                    loopFactorizers[fIdx].addBlock2x2(globalI: i, globalJ: j, k00: -k00, k01: -k01, k10: -k01, k11: -k11)
                    loopFactorizers[fIdx].addBlock2x2(globalI: j, globalJ: i, k00: -k00, k01: -k01, k10: -k01, k11: -k11)
                }
            }
        }

        // 3. Scale-Invariant Discrete Turning-Angle Curvature Bending (lagged lBar -> zero tangential bias)
        var areaNow = 0.0
        for (lIdx, lp) in loops.enumerated() where lp.count >= 3 {
            var a = 0.0
            for k in 0..<lp.count {
                let p = x[lp.start + k], q = x[lp.start + (k + 1) % lp.count]
                a += p.x * q.y - q.x * p.y
            }
            if lIdx == 0 { areaNow += 0.5 * a } else { areaNow += 0.5 * a }
        }
        let sLin = sqrt(max(areaNow / restNetArea, 0.25))
        let bendScale = max(0.35, min(2.5, tScale)) * (material.isCustomCurve ? 2.4 : 1.0)

        for (lIdx, lp) in loops.enumerated() where lp.count >= 3 {
            let fIdx = factorizerForVertex(lp.start)
            let oc = lp.count
            // Wait — compute curvature gently even near knot neighbors (skip only vertices `0` and `oc - 1` tip & true design corners)
            for k in 0..<oc {
                let i = lp.start + k
                if designCornerMask[i] { continue }
                let im = edgePrev[i]
                let ip = edgeNext[i]
                let em = x[i] - x[im]
                let ep = x[ip] - x[i]
                let lm2 = max(em.x * em.x + em.y * em.y, 1e-12)
                let lp2 = max(ep.x * ep.x + ep.y * ep.y, 1e-12)
                let cross = em.x * ep.y - em.y * ep.x
                let dot = em.x * ep.x + em.y * ep.y
                let theta = atan2(cross, dot)

                let lBar = lBarLagged[i]
                let kappaTarget = restCurvature[i] / sLin
                let dKappa = (theta / lBar) - kappaTarget
                // Neck softness compliance: smaller neckSoftness -> slightly stiffer neck bend, higher -> softer
                var localK = bendStiffness * bendScale
                if lIdx == 0 && baseMoldWeight[i] == 0.0 {
                    let nScale = SoftnessMapping.tensionScale(neckSoftness)
                    localK *= max(0.3, min(3.0, nScale))
                }
                energy += 0.5 * localK * lBar * dKappa * dKappa

                let coeff = localK * dKappa
                var wGn = localK / lBar

                // Smooth C1 anti-hairpin turning barrier prevents 2-edge kinks (`|theta| > 1.90 rad` ~ 109°)
                let maxSmoothTheta = 1.90
                var extraCoeff = coeff
                if abs(theta) > maxSmoothTheta {
                    let excess = abs(theta) - maxSmoothTheta
                    let sgn = theta >= 0.0 ? 1.0 : -1.0
                    let kHairpin = 8.0e-4
                    energy += 0.5 * kHairpin * excess * excess
                    extraCoeff += kHairpin * excess * sgn
                    wGn += kHairpin
                }

                let gm = SIMD2<Double>(-em.y / lm2, em.x / lm2)
                let gp = SIMD2<Double>(-ep.y / lp2, ep.x / lp2)
                let gi = -(gm + gp)
                grad[im] += extraCoeff * gm
                grad[i] += extraCoeff * gi
                grad[ip] += extraCoeff * gp

                if buildHessian {
                    let idxs = (im, i, ip)
                    let gs = (gm, gi, gp)
                    @inline(__always)
                    func addPair(_ aI: Int, _ ga: SIMD2<Double>, _ bI: Int, _ gb: SIMD2<Double>) {
                        loopFactorizers[fIdx].addBlock2x2(
                            globalI: aI, globalJ: bI,
                            k00: wGn * ga.x * gb.x, k01: wGn * ga.x * gb.y,
                            k10: wGn * ga.y * gb.x, k11: wGn * ga.y * gb.y
                        )
                    }
                    addPair(idxs.0, gs.0, idxs.0, gs.0); addPair(idxs.0, gs.0, idxs.1, gs.1); addPair(idxs.0, gs.0, idxs.2, gs.2)
                    addPair(idxs.1, gs.1, idxs.0, gs.0); addPair(idxs.1, gs.1, idxs.1, gs.1); addPair(idxs.1, gs.1, idxs.2, gs.2)
                    addPair(idxs.2, gs.2, idxs.0, gs.0); addPair(idxs.2, gs.2, idxs.1, gs.1); addPair(idxs.2, gs.2, idxs.2, gs.2)
                }
            }
        }

        // 4. 3D-Equivalent Gas Cavity Energy (+ 1D `notes` diffusion + hole saddle coupling)
        gas.accumulateGas(
            positions: x,
            loops: loops,
            restHoleAreas: restHoleAreas,
            totalMoles: totalMoles,
            grad: &grad,
            energy: &energy,
            outTotalArea: &lastArea,
            outGradA: &gradA,
            outSingleBulkK: &lastSingleBulkK
        )

        // Softness == 100 ceiling: smoothly prevent balloon from expanding beyond approved `max` area
        if softness >= 100.0 {
            let maxAllowedA = restNetArea * material.lambdaMax * material.lambdaMax
            if lastArea > maxAllowedA * 0.92 {
                let excess = lastArea - maxAllowedA * 0.92
                let kCap = 2.0e6
                energy += 0.5 * kCap * excess * excess
                let gCoeff = kCap * excess
                for i in 0..<n { grad[i] += gCoeff * gradA[i] }
            }
        }

        // 5. Frozen Body-Only Co-Rotational Soft Mold Energy
        if hasMoldTarget {
            for i in 0..<n {
                let wm = effMoldW[i]
                if wm <= 0.0 { continue }
                let diff = x[i] - moldTarget[i]
                energy += 0.5 * wm * (diff.x * diff.x + diff.y * diff.y)
                grad[i] += wm * diff
                if buildHessian {
                    let fIdx = factorizerForVertex(i)
                    loopFactorizers[fIdx].addBlock2x2(globalI: i, globalJ: i, k00: wm, k01: 0, k10: 0, k11: wm)
                }
            }
        }

        // 6. Crisp 6-Vertex Shear-Braced Knot Preservation
        let outerFIdx = 0
        for kpPair in knotPairs {
            let a = kpPair.a, b = kpPair.b
            let dv = x[b] - x[a]
            let dist = sqrt(dv.x * dv.x + dv.y * dv.y)
            if dist > 1e-12 {
                let err = dist - kpPair.restDist
                let kk = kpPair.stiffness
                energy += 0.5 * kk * err * err
                let u = dv / dist
                let fk = (kk * err) * u
                grad[a] -= fk
                grad[b] += fk
                if buildHessian {
                    let kp = kk
                    let kt = max(kk * err / dist, 0.0)
                    let k00 = kp * u.x * u.x + kt * u.y * u.y
                    let k01 = (kp - kt) * u.x * u.y
                    let k11 = kp * u.y * u.y + kt * u.x * u.x
                    loopFactorizers[outerFIdx].addBlock2x2(globalI: a, globalJ: a, k00: k00, k01: k01, k10: k01, k11: k11)
                    loopFactorizers[outerFIdx].addBlock2x2(globalI: b, globalJ: b, k00: k00, k01: k01, k10: k01, k11: k11)
                    loopFactorizers[outerFIdx].addBlock2x2(globalI: a, globalJ: b, k00: -k00, k01: -k01, k10: -k01, k11: -k11)
                    loopFactorizers[outerFIdx].addBlock2x2(globalI: b, globalJ: a, k00: -k00, k01: -k01, k10: -k01, k11: -k11)
                }
            }
        }

        // 7. Optional Grab Spring
        if let gv = grabVertex, let gt = grabTarget, grabStiffness > 0.0, gv < n {
            let dg = x[gv] - gt
            energy += 0.5 * grabStiffness * (dg.x * dg.x + dg.y * dg.y)
            grad[gv] += grabStiffness * dg
            if buildHessian {
                let fIdx = factorizerForVertex(gv)
                loopFactorizers[fIdx].addBlock2x2(globalI: gv, globalJ: gv, k00: grabStiffness, k01: 0, k10: 0, k11: grabStiffness)
            }
        }

        // 8. Arc-Length Weighted 2D IPC C2 Log-Barrier Wall / Window Contact
        let dHat = wallDHat
        for wall in walls {
            for i in 0..<n {
                let (dist, normal) = wall.evaluate(x[i])
                if dist < dHat {
                    let da = max(dist, 1e-9)
                    let arcScale = dualRestLength[i] / 0.002
                    let kW = wallContactK * arcScale
                    let logR = log(da / dHat)
                    let diffD = da - dHat
                    energy += -kW * diffD * diffD * logR
                    let bp = -kW * (2.0 * diffD * logR + (diffD * diffD) / da)
                    grad[i] += bp * normal
                    if buildHessian {
                        let bpp = max(-kW * (2.0 * logR + 4.0 * diffD / da - (diffD * diffD) / (da * da)), 0.0)
                        let fIdx = factorizerForVertex(i)
                        loopFactorizers[fIdx].addBlock2x2(
                            globalI: i, globalJ: i,
                            k00: bpp * normal.x * normal.x,
                            k01: bpp * normal.x * normal.y,
                            k10: bpp * normal.y * normal.x,
                            k11: bpp * normal.y * normal.y
                        )
                    }
                }
            }
        }

        return energy
    }

    public func factorizeLoops() {
        for idx in 0..<loopFactorizers.count {
            loopFactorizers[idx].factorize()
        }
    }

    /// Evaluates H_intrinsic * v + H_gas * v cleanly for PCG (without storing sparse matrix).
    public func applyIntrinsicAndGasMatvec(
        x: [SIMD2<Double>],
        dt: Double,
        walls: [WallObstacleV3],
        v: [SIMD2<Double>],
        vOffset: Int,
        av: inout [SIMD2<Double>],
        avOffset: Int
    ) {
        let n = vertexCount
        let invDt2 = 1.0 / (dt * dt)
        let tScale = effectiveTensionScale()

        // 1. Inertia + frozen mold + grab
        for i in 0..<n {
            var diag = masses[i] * invDt2 + 1e-8
            if hasMoldTarget { diag += effMoldW[i] }
            if let gv = grabVertex, gv == i, grabStiffness > 0.0 { diag += grabStiffness }
            av[avOffset + i] = diag * v[vOffset + i]
        }

        // 2. Membrane edges
        let depthEff = gas.depthEff
        for lp in loops where lp.count >= 3 {
            for k in 0..<lp.count {
                let i = lp.start + k
                let j = lp.start + (k + 1) % lp.count
                let d = x[j] - x[i]
                let len = max(sqrt(d.x * d.x + d.y * d.y), 1e-12)
                let l0 = restEdgeLengths[i]
                let lam = len / l0
                var (tVal, dtVal) = material.tensionAndSlope(lambda: lam, tensionScale: tScale * thicknessProfile[i])
                if lam < 0.80 {
                    let comp = 0.80 - lam
                    let kComp = 6500.0 * thicknessProfile[i]
                    tVal -= kComp * comp
                    dtVal += kComp
                }
                let u = d / len
                let kp = depthEff * max(dtVal / l0, 0.0)
                let kt = depthEff * max(tVal / len, 0.0)
                let dv = v[vOffset + j] - v[vOffset + i]
                let par = (dv.x * u.x + dv.y * u.y) * u
                let perp = dv - par
                let f = kp * par + kt * perp
                av[avOffset + i] -= f
                av[avOffset + j] += f
            }
        }

        // 3. Bending
        let bendScale = max(0.35, min(2.5, tScale)) * (material.isCustomCurve ? 2.4 : 1.0)
        for (lIdx, lp) in loops.enumerated() where lp.count >= 3 {
            for k in 0..<lp.count {
                let i = lp.start + k
                if designCornerMask[i] { continue }
                let im = edgePrev[i], ip = edgeNext[i]
                let em = x[i] - x[im], ep = x[ip] - x[i]
                let lm2 = max(em.x * em.x + em.y * em.y, 1e-12)
                let lp2 = max(ep.x * ep.x + ep.y * ep.y, 1e-12)
                let gm = SIMD2<Double>(-em.y / lm2, em.x / lm2)
                let gp = SIMD2<Double>(-ep.y / lp2, ep.x / lp2)
                let gi = -(gm + gp)
                var localK = bendStiffness * bendScale
                if lIdx == 0 && baseMoldWeight[i] == 0.0 {
                    localK *= max(0.3, min(3.0, SoftnessMapping.tensionScale(neckSoftness)))
                }
                var wGn = localK / lBarLagged[i]
                let cross = em.x * ep.y - em.y * ep.x
                let dot = em.x * ep.x + em.y * ep.y
                let theta = atan2(cross, dot)
                if abs(theta) > 1.90 { wGn += 8.0e-4 }
                let dotV = (gm.x * v[vOffset + im].x + gm.y * v[vOffset + im].y) +
                           (gi.x * v[vOffset + i].x + gi.y * v[vOffset + i].y) +
                           (gp.x * v[vOffset + ip].x + gp.y * v[vOffset + ip].y)
                let c = wGn * dotV
                av[avOffset + im] += c * gm
                av[avOffset + i] += c * gi
                av[avOffset + ip] += c * gp
            }
        }

        // 4. Knot springs
        for kpPair in knotPairs {
            let a = kpPair.a, b = kpPair.b
            let dv0 = x[b] - x[a]
            let dist = sqrt(dv0.x * dv0.x + dv0.y * dv0.y)
            if dist > 1e-12 {
                let err = dist - kpPair.restDist
                let u = dv0 / dist
                let kp = kpPair.stiffness
                let kt = max(kp * err / dist, 0.0)
                let dv = v[vOffset + b] - v[vOffset + a]
                let par = (dv.x * u.x + dv.y * u.y) * u
                let perp = dv - par
                let f = kp * par + kt * perp
                av[avOffset + a] -= f
                av[avOffset + b] += f
            }
        }

        // 5. Walls
        let dHat = wallDHat
        for wall in walls {
            for i in 0..<n {
                let (dist, normal) = wall.evaluate(x[i])
                if dist < dHat {
                    let da = max(dist, 1e-9)
                    let kW = wallContactK * (dualRestLength[i] / 0.002)
                    let logR = log(da / dHat)
                    let diffD = da - dHat
                    let bpp = max(-kW * (2.0 * logR + 4.0 * diffD / da - (diffD * diffD) / (da * da)), 0.0)
                    let vn = normal.x * v[vOffset + i].x + normal.y * v[vOffset + i].y
                    av[avOffset + i] += (bpp * vn) * normal
                }
            }
        }

        // 6. Gas bulk stiffness
        gas.addGasMatvec(v: v, vOffset: vOffset, gradA: gradA, singleBulkK: lastSingleBulkK, av: &av, avOffset: avOffset)
    }

    /// Standalone single-balloon step (supports optional self-contact IPC + hybrid substeps).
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
}
