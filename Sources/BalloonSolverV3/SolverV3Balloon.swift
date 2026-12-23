import Foundation
import simd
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
    public var restPositions: [SIMD2<Double>]
    public var restEdgeLengths: [Double]
    public let restCurvature: [Double]
    public let baseMoldWeight: [Double]
    public let thicknessProfile: [Double]
    public let designCornerMask: [Bool]
    public let loops: [LoopInfo]
    public let nozzle: NozzleIndices
    public let vertexCount: Int
    public let unscaledRestPositions: [SIMD2<Double>]
    public let unscaledRestEdgeLengths: [Double]
    public let unscaledRestOuterArea: Double
    public let unscaledRestHoleAreas: [Double]
    public let unscaledRestNetArea: Double
    public let unscaledDualRestLength: [Double]
    public let unscaledKnotPairs: [(a: Int, b: Int, restDist: Double, stiffness: Double)]
    public private(set) var linearSizeScale: Double = 1.0

    public let baseMasses: [Double]
    public var masses: [Double]
    public var waterArea: Double = 0.0
    public var waterDensity: Double = 1000.0
    public var sloshTilt: Double = 0.0
    public var sloshTiltVel: Double = 0.0
    public var sloshWaveAmp: Double = 0.0
    public var lastWaterlineOrigin: SIMD2<Double> = .zero
    public var lastWaterlineNormal: SIMD2<Double> = SIMD2(0, 1)
    public var lastWaterlineWidth: Double = 0.0
    public var lastWaterFillFraction: Double = 0.0
    private var prevComVelocity: SIMD2<Double> = .zero
    private var hasPrevComVelocity: Bool = false
    public var totalMoles: Double
    public var material: LatexMaterialV3
    public var softness: Double = 50.0       // 0 = frozen shape, 50 = default, 100 = zero tension (max vol capped)
    public var neckSoftness: Double = 50.0   // 0..100 governs neck/shoulder compliance
    public var isTied: Bool = true
    public var gravityAccel: Double = PhysicsConstants.standardGravity
    public var airDrag: Double = 0.65
    public var bendStiffness: Double = 9.0e-6
    public var baseMoldStiffness: Double = 22.0
    public var wallDHat: Double = 0.00085
    public var wallContactK: Double = 1.4e6

    // Precomputed rest invariants
    public var restOuterArea: Double
    public var restHoleAreas: [Double]
    public var restNetArea: Double
    public var dualRestLength: [Double]
    public var gas: GasCavityModel
    public var externalForces: [SIMD2<Double>]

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
    public var effMoldWSum: Double = 0.0
    public var moldTarget: [SIMD2<Double>]
    public var hasMoldTarget: Bool = false
    public var pcgScratch: PCGScratch = PCGScratch()
    public var lastSingleBulkK: Double = 0.0
    public var lastArea: Double = 0.0

    // Diagnostics
    public var lastNewtonIters: Int = 0
    public var lastPCGIters: Int = 0
    public var armijoFallbacks: Int = 0

    // Optional grab / pointer & Gaussian soft-anchor constraints
    public var grabVertex: Int? = nil
    public var grabTarget: SIMD2<Double>? = nil
    public var grabStiffness: Double = 0.0
    public var anchorWeights: [Double] = []
    public var anchorTarget: SIMD2<Double>? = nil
    public var anchorStiffness: Double = 0.0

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
        self.unscaledRestPositions = rest
        self.positions = rest
        self.velocities = [SIMD2<Double>](repeating: .zero, count: n)
        self.externalForces = [SIMD2<Double>](repeating: .zero, count: n)
        let rLengths = asset.restEdgeLengths.map { max($0, 1e-6) }
        self.restEdgeLengths = rLengths
        self.unscaledRestEdgeLengths = rLengths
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
        self.unscaledDualRestLength = dualL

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
        self.baseMasses = mArr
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
        self.unscaledRestOuterArea = self.restOuterArea
        self.unscaledRestHoleAreas = self.restHoleAreas
        self.unscaledRestNetArea = self.restNetArea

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
        self.unscaledKnotPairs = self.knotPairs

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
        // Center moldTarget wrt effMoldW across all loops so mold energy is strictly translation-invariant
        var totalW = 0.0
        var cm = SIMD2<Double>.zero
        for i in 0..<vertexCount {
            let w = effMoldW[i]
            if w > 0.0 {
                totalW += w
                cm += w * moldTarget[i]
            }
        }
        effMoldWSum = totalW
        if totalW > 1e-12 {
            cm /= totalW
            for i in 0..<vertexCount where effMoldW[i] > 0.0 {
                moldTarget[i] -= cm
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

        // 1. Implicit BDF1 Inertia + Gravity + External Forces
        let gAcc = self.gravityAccel
        for i in 0..<n {
            let mi = masses[i]
            let dxIn = x[i] - xTilde[i]
            let wIn = mi * invDt2
            let fe = externalForces[i]
            energy += 0.5 * wIn * (dxIn.x * dxIn.x + dxIn.y * dxIn.y) + mi * gAcc * x[i].y - (fe.x * x[i].x + fe.y * x[i].y)
            grad[i] += wIn * dxIn + SIMD2(0.0, mi * gAcc) - fe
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

        // 5. Frozen Body-Only Co-Rotational Soft Mold Energy (strictly translation-invariant)
        if hasMoldTarget && effMoldWSum > 1e-12 {
            var cx = SIMD2<Double>.zero
            for i in 0..<n {
                let wm = effMoldW[i]
                if wm > 0.0 { cx += wm * x[i] }
            }
            cx /= effMoldWSum
            for i in 0..<n {
                let wm = effMoldW[i]
                if wm <= 0.0 { continue }
                let diff = (x[i] - cx) - moldTarget[i]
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

        // 7. Optional Grab & Multi-Vertex Gaussian Soft-Anchor Springs
        if let gv = grabVertex, let gt = grabTarget, grabStiffness > 0.0, gv < n {
            let dg = x[gv] - gt
            energy += 0.5 * grabStiffness * (dg.x * dg.x + dg.y * dg.y)
            grad[gv] += grabStiffness * dg
            if buildHessian {
                let fIdx = factorizerForVertex(gv)
                loopFactorizers[fIdx].addBlock2x2(globalI: gv, globalJ: gv, k00: grabStiffness, k01: 0, k10: 0, k11: grabStiffness)
            }
        }
        if let tgt = anchorTarget, anchorStiffness > 0.0, anchorWeights.count == n {
            var pA = SIMD2<Double>.zero
            for i in 0..<n where anchorWeights[i] != 0.0 {
                pA += anchorWeights[i] * x[i]
            }
            let err = pA - tgt
            energy += 0.5 * anchorStiffness * (err.x * err.x + err.y * err.y)
            for i in 0..<n {
                let wi = anchorWeights[i]
                if wi == 0.0 { continue }
                grad[i] += (anchorStiffness * wi) * err
                if buildHessian {
                    let d = anchorStiffness * wi * wi
                    let fIdx = factorizerForVertex(i)
                    loopFactorizers[fIdx].addBlock2x2(globalI: i, globalJ: i, k00: d, k01: 0, k10: 0, k11: d)
                }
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

        // 1. Inertia + frozen mold + grab + soft-anchor
        for i in 0..<n {
            var diag = masses[i] * invDt2 + 1e-8
            if hasMoldTarget { diag += effMoldW[i] }
            if let gv = grabVertex, gv == i, grabStiffness > 0.0 { diag += grabStiffness }
            av[avOffset + i] = diag * v[vOffset + i]
        }
        if hasMoldTarget && effMoldWSum > 1e-12 {
            var vm = SIMD2<Double>.zero
            for i in 0..<n {
                let wm = effMoldW[i]
                if wm > 0.0 { vm += wm * v[vOffset + i] }
            }
            vm /= effMoldWSum
            for i in 0..<n {
                let wm = effMoldW[i]
                if wm > 0.0 { av[avOffset + i] -= wm * vm }
            }
        }
        if anchorTarget != nil, anchorStiffness > 0.0, anchorWeights.count == n {
            var dvA = SIMD2<Double>.zero
            for j in 0..<n {
                let wj = anchorWeights[j]
                if wj != 0.0 { dvA += wj * v[vOffset + j] }
            }
            for i in 0..<n {
                let wi = anchorWeights[i]
                if wi != 0.0 { av[avOffset + i] += (anchorStiffness * wi) * dvA }
            }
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
        let targetWaterArea = min(waterArea, 0.94 * netA)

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

        if dt > 0.0 {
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

        // Projection range along nUp
        var hMin = Double.infinity
        var hMax = -Double.infinity
        for p in positions {
            let h = p.x * nUp.x + p.y * nUp.y
            hMin = min(hMin, h)
            hMax = max(hMax, h)
        }

        // Clip all loops against p · nUp <= h (outer CCW positive + holes CW negative = exact submerged net area)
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

        // Bisect waterline height h in [hMin, hMax]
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
        let hWater = 0.5 * (lo + hi)
        let stats = submergedStats(at: hWater)
        let cent = areaCentroid()
        let fallbackT = cent.x * tAxis.x + cent.y * tAxis.y
        let midT = stats.hasChord ? 0.5 * (stats.minT + stats.maxT) : fallbackT
        let widthNow = stats.hasChord ? max(stats.maxT - stats.minT, 0.02) : 0.10

        lastWaterlineOrigin = tAxis * midT + nUp * hWater
        lastWaterlineNormal = nUp
        lastWaterlineWidth = widthNow
        lastWaterFillFraction = min(1.0, max(0.0, targetWaterArea / netA))
        sloshWaveAmp = min(0.015, 0.22 * widthNow * abs(sloshTilt))

        // Outward hydrostatic boundary pressure integrated along every submerged loop edge
        let rhoScale = waterDensity * (0.35 + 0.65 * min(1.0, max(0.0, effectiveTensionScale())))
        let pgDepth = rhoScale * abs(gravity) * gas.depthEff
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
        let totalWaterMass = rhoScale * targetWaterArea * gas.depthEff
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
        }
        restOuterArea = unscaledRestOuterArea * (clamped * clamped)
        restHoleAreas = unscaledRestHoleAreas.map { $0 * (clamped * clamped) }
        restNetArea = unscaledRestNetArea * (clamped * clamped)
        for i in 0..<knotPairs.count where i < unscaledKnotPairs.count {
            knotPairs[i].restDist = unscaledKnotPairs[i].restDist * clamped
        }

        let center = areaCentroid()
        for i in 0..<vertexCount {
            positions[i] = center + (positions[i] - center) * ratio
            xCur[i] = positions[i]
            xTilde[i] = positions[i]
            xTry[i] = positions[i]
        }
        let volScale = ratio * ratio * ratio
        totalMoles *= volScale
        for k in 0..<gas.nodeMoles.count {
            gas.nodeMoles[k] *= volScale
        }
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

        var netA = 0.0
        for lp in loops where lp.count >= 3 {
            var a = 0.0
            for k in 0..<lp.count {
                let p = positions[lp.start + k]
                let q = positions[lp.start + (k + 1) % lp.count]
                a += p.x * q.y - q.x * p.y
            }
            netA += 0.5 * a
        }
        netA = max(netA, 1e-8)
        let effNetA = gas.centerline.count >= 2 ? netA : max(netA + (1.0 - gas.holePressureCoupling) * restHoleAreas.reduce(0.0, +) * gas.frozenBodyAreaScale, 1e-8)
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
