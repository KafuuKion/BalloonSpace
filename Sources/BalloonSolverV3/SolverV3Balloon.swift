import Foundation
import simd
import BalloonCore

/// Unified, zero-allocation, checked-exclusivity 2D soft-body balloon state & XPBD physics core (`SolverV3`).
/// Uses exact authored-keyframe co-rotational shape matching (preserving 100% of approved NC7/R141 silhouettes,
/// crisp 6-vertex knots, ears, clefts, beams, and holes), zero-rigid-bias velocity-preserving XPBD dynamics,
/// hole anti-collapse protection, fold/inversion recovery, and wet-cavity hydrostatics.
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

    // Exact approved NC7/R141 reference keyframes (unscaled & scaled with linearSizeScale)
    public let unscaledRefDeflated: [SIMD2<Double>]
    public let unscaledRefStandard: [SIMD2<Double>]
    public let unscaledRefMax: [SIMD2<Double>]
    public var refDeflated: [SIMD2<Double>]
    public var refStandard: [SIMD2<Double>]
    public var refMax: [SIMD2<Double>]
    public var refDeflatedArea: Double = 0.0
    public var refStandardArea: Double = 0.0
    public var refMaxArea: Double = 0.0
    public var refStandardOuterArea: Double = 0.0
    public var refStandardHoleAreas: [Double] = []
    public var refDeflatedHoleAreas: [Double] = []
    public var refMaxHoleAreas: [Double] = []

    public private(set) var linearSizeScale: Double = 1.0

    public var baseMasses: [Double]
    private var unscaledBaseMasses: [Double]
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
    public var softness: Double = 50.0       // 0 = frozen shape, 50 = default, 100 = ultra soft
    public var neckSoftness: Double = 50.0   // 0..100 governs neck/shoulder compliance
    public var isTied: Bool = true
    public var gravityAccel: Double = PhysicsConstants.standardGravity
    public var airDrag: Double = 1.10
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
    /// Precomputed per-vertex opposing outer-loop segment buckets facing across exterior air in `unscaledRefStandard`
    /// (empty on convex `round`/`donut`; never includes thin rest-close neck/nozzle walls).
    private let exteriorSelfContactBuckets: [[Int]]
    private let hasExteriorSelfContact: Bool
    public var edgeNext: [Int]
    public var edgePrev: [Int]

    // Pre-allocated XPBD scratch buffers
    public var xTilde: [SIMD2<Double>]
    public var xCur: [SIMD2<Double>]
    public var xTry: [SIMD2<Double>]
    public var qGoal: [SIMD2<Double>]
    public var lastFittedGoal: [SIMD2<Double>]
    public var lastFitAngle: Double = 0.0
    public var lastMaxShapeDeviation: Double = 0.0
    public var gradA: [SIMD2<Double>]
    private var dispScratch: [SIMD2<Double>]
    private var invMassScratch: [Double]
    private var goalOuterArea: Double = 0.0
    private var goalHoleAreas: [Double] = []
    var goalNetArea: Double = 0.0
    public var lastArea: Double = 0.0

    // Diagnostics (kept for compatibility with existing callers/logs)
    public var lastNewtonIters: Int = 0
    public var lastPCGIters: Int = 0
    public var armijoFallbacks: Int = 0

    // Optional grab / pointer & Gaussian soft-anchor constraints
    public var grabVertex: Int? = nil
    public var grabTarget: SIMD2<Double>? = nil
    public var grabStiffness: Double = 0.0
    public var grabSpringActive: Bool = false
    public var grabSpringTarget: SIMD2<Double>? = nil
    public var grabSpringWeights: [Double] = []
    public var grabBrakeState: Double = 1.0
    public var anchorWeights: [Double] = []
    public var anchorTarget: SIMD2<Double>? = nil
    public var anchorStiffness: Double = 0.0

    // Geometry-driven neck/shoulder elongation profile (precomputed from `unscaledRefStandard`)
    public let unscaledNeckAxis: SIMD2<Double>
    public let unscaledNeckPerp: SIMD2<Double>
    public let unscaledNeckBaseLength: Double
    public let neckShoulderPair: (a: Int, b: Int)
    public let neckAxialWeight: [Double]
    public let neckRadialWeight: [Double]
    public let isNeckOrKnotVertex: [Bool]
    private let neckSideSign: [Double]
    private let neckBellyJ: Int
    private let neckShoulderJ: Int
    private let neckCoordZ: [Double]
    private let unscaledRestNeckRadius: [Double]
    private let unscaledBellyRadius: Double
    private let unscaledNeckSliceLen: [Double]
    public var neckCompressionLoad: Double = 0.0

    // Cached authored goal for non-centerline balloons across substeps
    private var cachedGoalMoles: Double = -1.0
    private var cachedGoalScale: Double = -1.0
    private var cachedGoalSoftness: Double = -1.0
    private var cachedGoalMaterial: LatexMaterialV3? = nil
    private var cachedGoalNeckLoadKey: Int = -1
    private var cachedGoalNeckSoftnessKey: Int = -1

    // Cached rest moles at standard/empty/max for goal progress computation
    private var cachedEmptyMoles: Double = 0.0
    private var cachedStdMoles: Double = 0.0
    private var cachedMaxMoles: Double = 0.0
    private var cachedMolesKeyScale: Double = -1.0
    private var cachedMolesKeySoftness: Double = -1.0
    private var cachedMolesKeyMaterial: LatexMaterialV3? = nil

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

        let rDef = asset.referenceOutlines.deflated.prefix(n).map { SIMD2<Double>($0.x, $0.y) }
        let rStd = asset.referenceOutlines.standard.prefix(n).map { SIMD2<Double>($0.x, $0.y) }
        let rMax = asset.referenceOutlines.max.prefix(n).map { SIMD2<Double>($0.x, $0.y) }
        let safeDef = rDef.count == n ? rDef : rest
        let safeStd = rStd.count == n ? rStd : rest.map { $0 * BalloonCalibration.lambdaStd }
        let safeMax = rMax.count == n ? rMax : rest.map { $0 * asset.lambdaMax }
        self.unscaledRefDeflated = safeDef
        self.unscaledRefStandard = safeStd
        self.unscaledRefMax = safeMax
        self.refDeflated = safeDef
        self.refStandard = safeStd
        self.refMax = safeMax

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

        // Realistic effective dry inertial mass (~24 g total = latex + enclosed air + added mass)
        // proportional to dual rest arc length (1.8x denser on knot cluster for realistic nozzle dangle/flip).
        let effectiveDryMass = 0.024
        let oc = asset.loops.first?.count ?? n
        let knotSet = Set([0, 1, 2, max(0, oc - 3), max(0, oc - 2), max(0, oc - 1)])
        var weights = [Double](repeating: 0.0, count: n)
        var wTotal = 0.0
        for i in 0..<n {
            var wi = max(dualL[i], 1e-6)
            if knotSet.contains(i) { wi *= 1.8 }
            weights[i] = wi
            wTotal += wi
        }
        let mArr = weights.map { max(effectiveDryMass * ($0 / max(wTotal, 1e-9)), 1e-6) }
        self.unscaledBaseMasses = mArr
        self.baseMasses = mArr
        self.masses = mArr

        // Compute rest areas
        func loopArea(_ pts: [SIMD2<Double>], _ lp: LoopInfo) -> Double {
            var a = 0.0
            for k in 0..<lp.count {
                let p = pts[lp.start + k]
                let q = pts[lp.start + (k + 1) % lp.count]
                a += p.x * q.y - q.x * p.y
            }
            return 0.5 * a
        }
        let oArea = asset.loops.first.map { loopArea(rest, $0) } ?? 0.0045
        var hAreas: [Double] = []
        for lp in asset.loops.dropFirst() { hAreas.append(max(-loopArea(rest, lp), 1e-8)) }
        self.restOuterArea = oArea
        self.restHoleAreas = hAreas
        self.restNetArea = max(oArea - hAreas.reduce(0.0, +), 1e-6)
        self.unscaledRestOuterArea = self.restOuterArea
        self.unscaledRestHoleAreas = self.restHoleAreas
        self.unscaledRestNetArea = self.restNetArea

        if let moldStiffness {
            self.baseMoldStiffness = moldStiffness
        } else {
            switch asset.shape {
            case "round": self.baseMoldStiffness = 18.0
            case "notes", "treble": self.baseMoldStiffness = 48.0
            default: self.baseMoldStiffness = 34.0
            }
        }

        // 6-vertex shear-braced knot pairs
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

        // Precompute per-vertex exterior-air-facing concave self-contact buckets from `safeStd` (empty on round/donut, never touches nozzle/neck)
        let outerCount = asset.loops.first?.count ?? 0
        var buckets = [[Int]](repeating: [], count: outerCount)
        var anyBucket = false
        if let outer = asset.loops.first, outer.count >= 20 {
            let s = outer.start, c = outer.count
            var sn = [SIMD2<Double>](repeating: SIMD2(0, 1), count: c)
            var nv = [SIMD2<Double>](repeating: SIMD2(0, 1), count: c)
            for k in 0..<c {
                let p0 = safeStd[s + k], p1 = safeStd[s + (k + 1) % c]
                let e = p1 - p0
                let len = simd_length(e)
                if len > 1e-12 { sn[k] = SIMD2<Double>(e.y / len, -e.x / len) }
            }
            for k in 0..<c {
                let sum = sn[(k - 1 + c) % c] + sn[k]
                let len = simd_length(sum)
                nv[k] = len > 1e-9 ? (sum / len) : sn[k]
            }
            for kA in 8..<(c - 8) {
                let pA = safeStd[s + kA]
                let nA = nv[kA]
                for kB in 8..<(c - 8) {
                    if min(abs(kA - kB), c - abs(kA - kB)) < 5 { continue }
                    let nB = sn[kB]
                    if simd_dot(nA, nB) >= 0.25 { continue }
                    let diff = pA - safeStd[s + kB]
                    if simd_dot(diff, nB) > 0.004 && simd_dot(-diff, nA) > 0.004 {
                        buckets[kA].append(kB)
                        anyBucket = true
                    }
                }
            }
        }
        self.exteriorSelfContactBuckets = buckets
        self.hasExteriorSelfContact = anyBucket

        // Precompute geometry-driven neck/shoulder traveling-front profile from `safeStd`
        var nAxis = SIMD2<Double>(0.0, -1.0)
        var nPerp = SIMD2<Double>(1.0, 0.0)
        var nBaseLen = 0.036
        var nShoulderPair = (a: min(9, max(0, n - 1)), b: max(0, outerCount - 10))
        var nAxial = [Double](repeating: 0.0, count: n)
        var nRadial = [Double](repeating: 0.0, count: n)
        var nIsNeck = [Bool](repeating: false, count: n)
        var nSide = [Double](repeating: 0.0, count: n)
        var nBellyJ = 0
        var nShoulderJ = 0
        var nCoordZ = [Double](repeating: -2.0, count: n)
        var nRestR = [Double](repeating: 0.0, count: n)
        var nBellyR = 0.0
        var nSliceLen: [Double] = []
        if let outer = asset.loops.first, outer.count >= 24 {
            let s = outer.start, c = outer.count
            func stdPt(_ j: Int) -> SIMD2<Double> { safeStd[s + (j % c + c) % c] }
            var jThroat = 3
            var wMin = Double.infinity
            for j in 2...min(6, c / 6) {
                let d = simd_length(stdPt(j) - stdPt(c - 1 - j))
                if d < wMin { wMin = d; jThroat = j }
            }
            var jShoulder = min(10, c / 5)
            let targetW = max(wMin * 5.8, 0.044)
            let jLimit = min(16, c / 5)
            for j in max(jThroat + 2, 5)...jLimit {
                let d = simd_length(stdPt(j) - stdPt(c - 1 - j))
                if d >= targetW {
                    jShoulder = j
                    break
                }
                jShoulder = j
            }
            let jBelly = min(c / 4, jShoulder + 16)
            nShoulderJ = jShoulder
            nBellyJ = jBelly
            nShoulderPair = (s + jShoulder, s + (c - 1 - jShoulder))
            let knotMid = 0.5 * (stdPt(1) + stdPt(c - 2))
            let shMid = 0.5 * (stdPt(jShoulder) + stdPt(c - 1 - jShoulder))
            let axisRaw = knotMid - shMid
            let axisLen = simd_length(axisRaw)
            if axisLen > 1e-6 {
                nAxis = axisRaw / axisLen
                nPerp = SIMD2<Double>(-nAxis.y, nAxis.x)
            }
            nBaseLen = max(0.028, axisLen)

            nSliceLen = [Double](repeating: 0.0, count: jBelly + 1)
            for j in 2...jBelly {
                let stepL = simd_length(stdPt(j) - stdPt(j + 1))
                let stepR = simd_length(stdPt(c - 1 - j) - stdPt(c - 2 - j))
                nSliceLen[j] = 0.5 * (stepL + stepR)
            }

            let axialEnd = min(c / 3, jShoulder + 16)
            for k in 0..<c {
                let j = min(k, c - 1 - k)
                let vi = s + k
                nRestR[vi] = abs(simd_dot(safeStd[vi] - shMid, nPerp))
                if j <= 2 {
                    nAxial[vi] = 1.0
                    nRadial[vi] = 0.0
                    nIsNeck[vi] = true
                    nSide[vi] = 0.0
                    nCoordZ[vi] = 1.0
                } else {
                    if j <= jShoulder {
                        nCoordZ[vi] = Double(jShoulder - j) / Double(max(1, jShoulder - 2))
                        nIsNeck[vi] = true
                    } else if j <= jBelly {
                        nCoordZ[vi] = -Double(j - jShoulder) / Double(max(1, jBelly - jShoulder))
                    }
                    if j <= axialEnd {
                        let u = Double(j - 2) / Double(max(1, axialEnd - 2))
                        let h = pow(max(0.0, 1.0 - u), 2.6)
                        nAxial[vi] = h
                    }
                    nRadial[vi] = 0.0
                    let proj = simd_dot(safeStd[vi] - shMid, nPerp)
                    nSide[vi] = proj >= 0.0 ? 1.0 : -1.0
                }
            }
            nBellyR = 0.5 * (nRestR[s + jBelly] + nRestR[s + (c - 1 - jBelly)])
        }
        self.unscaledNeckAxis = nAxis
        self.unscaledNeckPerp = nPerp
        self.unscaledNeckBaseLength = nBaseLen
        self.neckShoulderPair = nShoulderPair
        self.neckAxialWeight = nAxial
        self.neckRadialWeight = nRadial
        self.isNeckOrKnotVertex = nIsNeck
        self.neckSideSign = nSide
        self.neckBellyJ = nBellyJ
        self.neckShoulderJ = nShoulderJ
        self.neckCoordZ = nCoordZ
        self.unscaledRestNeckRadius = nRestR
        self.unscaledBellyRadius = nBellyR
        self.unscaledNeckSliceLen = nSliceLen

        self.xTilde = rest
        self.xCur = rest
        self.xTry = rest
        self.qGoal = safeStd
        self.lastFittedGoal = safeStd
        self.gradA = [SIMD2<Double>](repeating: .zero, count: n)
        self.dispScratch = [SIMD2<Double>](repeating: .zero, count: n)
        self.invMassScratch = [Double](repeating: 0.0, count: n)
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

        self.recomputeReferenceAreas()
        self.goalOuterArea = self.refStandardOuterArea
        self.goalHoleAreas = self.refStandardHoleAreas
        self.goalNetArea = self.refStandardArea

        // Initialize directly at exact authored equilibrium outline for the requested scale
        self.computeAuthoredGoal(into: &self.qGoal)
        self.positions = self.qGoal
        self.xCur = self.qGoal
        self.xTilde = self.qGoal
        self.xTry = self.qGoal
        self.lastFittedGoal = self.qGoal
        self.lastArea = self.goalNetArea
        self.lastMaxShapeDeviation = 0.0
    }

    private func recomputeReferenceAreas() {
        func loopArea(_ pts: [SIMD2<Double>], _ lp: LoopInfo) -> Double {
            var a = 0.0
            for k in 0..<lp.count {
                let p = pts[lp.start + k]
                let q = pts[lp.start + (k + 1) % lp.count]
                a += p.x * q.y - q.x * p.y
            }
            return 0.5 * a
        }
        func netAndHoles(_ pts: [SIMD2<Double>]) -> (outer: Double, holes: [Double], net: Double) {
            let o = loops.first.map { loopArea(pts, $0) } ?? 0.0045
            var hs: [Double] = []
            for lp in loops.dropFirst() { hs.append(max(-loopArea(pts, lp), 1e-8)) }
            return (max(o, 1e-6), hs, max(o - hs.reduce(0.0, +), 1e-6))
        }
        let dStats = netAndHoles(refDeflated)
        let sStats = netAndHoles(refStandard)
        let mStats = netAndHoles(refMax)
        refDeflatedArea = dStats.net
        refDeflatedHoleAreas = dStats.holes
        refStandardOuterArea = sStats.outer
        refStandardHoleAreas = sStats.holes
        refStandardArea = sStats.net
        refMaxArea = mStats.net
        refMaxHoleAreas = mStats.holes
    }

    private func refreshMolesCache() {
        if cachedMolesKeyScale == linearSizeScale &&
            cachedMolesKeySoftness == softness &&
            cachedMolesKeyMaterial == material {
            return
        }
        cachedMolesKeyScale = linearSizeScale
        cachedMolesKeySoftness = softness
        cachedMolesKeyMaterial = material

        let effRestA = gas.centerline.count >= 2
            ? restNetArea
            : max(restOuterArea - gas.holePressureCoupling * restHoleAreas.reduce(0.0, +), 1e-6)
        let tScale = effectiveTensionScale()

        // Empty
        let aEmpty = max(restNetArea, 1e-6)
        cachedEmptyMoles = gas.pEnv * (gas.cV * aEmpty * sqrt(aEmpty)) / gas.rt

        // Standard
        let aStd = effRestA * BalloonCalibration.lambdaStd * BalloonCalibration.lambdaStd
        let rStd = sqrt(aStd / Double.pi)
        let tStd = material.tensionAndSlope(lambda: BalloonCalibration.lambdaStd, tensionScale: tScale).tension
        let dpStd = 2.0 * tStd / max(rStd, 1e-4)
        cachedStdMoles = (gas.pEnv + dpStd) * (gas.cV * aStd * sqrt(aStd)) / gas.rt

        // Max
        let lamMax = material.lambdaMax * 0.96
        let aMax = effRestA * lamMax * lamMax
        let rMax = sqrt(aMax / Double.pi)
        let tMax = material.tensionAndSlope(lambda: lamMax, tensionScale: tScale).tension
        let dpMax = 2.0 * tMax / max(rMax, 1e-4)
        cachedMaxMoles = (gas.pEnv + dpMax) * (gas.cV * aMax * sqrt(aMax)) / gas.rt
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
        // Update node pressures immediately for diagnostics/directional-fill verification
        if gas.centerline.count >= 2 {
            let m = gas.centerline.count
            for k in 0..<m {
                let vf = max(gas.nodeVolumeFrac[k], 1e-5)
                let vK = max(vEq * vf, 1e-11)
                gas.nodePressures[k] = gas.nodeMoles[k] * gas.rt / vK
            }
        }
    }

    public func effectiveTensionScale() -> Double {
        if softness <= 0.0 { return 1.0 }
        if softness >= 100.0 { return 0.015 }
        return SoftnessMapping.tensionScale(softness)
    }

    /// Computes exact authored keyframe target contour matching `refDeflated`, `refStandard`, and `refMax`.
    /// For elongated centerline balloons (`notes`), blends local per-node fill progress smoothly.
    public func computeAuthoredGoal(into out: inout [SIMD2<Double>]) {
        refreshMolesCache()
        let n = vertexCount
        if out.count != n { out = [SIMD2<Double>](repeating: .zero, count: n) }

        let mEmpty = cachedEmptyMoles
        let mStd = max(cachedStdMoles, mEmpty + 1e-9)
        let mMax = max(cachedMaxMoles, mStd + 1e-9)
        let fillRatio = mStd > 1e-12 ? totalMoles / mStd : 1.0
        let overFillLoad = max(0.0, (fillRatio - 1.04) * 1.4)
        let effLoad = max(neckCompressionLoad, overFillLoad)

        let isCenterline = gas.centerline.count >= 2 && gas.nodeMoles.count == gas.centerline.count
        let neckLoadKey = Int((effLoad * 1000.0).rounded())
        let neckSoftKey = Int((neckSoftness * 10.0).rounded())
        if !isCenterline &&
            cachedGoalMoles == totalMoles &&
            cachedGoalScale == linearSizeScale &&
            cachedGoalSoftness == softness &&
            cachedGoalMaterial == material &&
            cachedGoalNeckLoadKey == neckLoadKey &&
            cachedGoalNeckSoftnessKey == neckSoftKey &&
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
            let u = min(max((m - mStd) / max(mMax - mStd, 1e-9), 0.0), 1.08)
            return 1.0 + u
        }

        if gas.centerline.count < 2 || gas.nodeMoles.count != gas.centerline.count {
            let p = progressFromMoles(totalMoles)
            if p <= 1.0 {
                let t = p
                let om = 1.0 - t
                for i in 0..<n {
                    out[i] = refDeflated[i] * om + refStandard[i] * t
                }
            } else if p <= 2.0 {
                let t = p - 1.0
                let om = 1.0 - t
                for i in 0..<n {
                    out[i] = refStandard[i] * om + refMax[i] * t
                }
            } else {
                let extra = 1.0 + min(0.08, (p - 2.0) * 0.5)
                var c = SIMD2<Double>.zero
                for q in refMax { c += q }
                c /= Double(max(1, n))
                for i in 0..<n {
                    out[i] = c + (refMax[i] - c) * extra
                }
            }
        } else {
            // Elongated centerline balloon (`notes`): per-node local inflation wave
            let m = gas.centerline.count
            var rawP = [Double](repeating: 0.0, count: m)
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
                } else {
                    let u = min(max((mk - nodeStd) / max(nodeMax - nodeStd, 1e-9), 0.0), 1.08)
                    rawP[k] = 1.0 + u
                }
            }
            var smoothP = rawP
            if m >= 3 {
                for k in 0..<m {
                    let pl = k > 0 ? rawP[k - 1] : rawP[k]
                    let pr = k + 1 < m ? rawP[k + 1] : rawP[k]
                    smoothP[k] = 0.2 * pl + 0.6 * rawP[k] + 0.2 * pr
                }
            }
            for i in 0..<n {
                let ni = gas.vertexToNode[i]
                let p = smoothP[min(max(ni, 0), m - 1)]
                if p <= 1.0 {
                    out[i] = refDeflated[i] * (1.0 - p) + refStandard[i] * p
                } else if p <= 2.0 {
                    let t = p - 1.0
                    out[i] = refStandard[i] * (1.0 - t) + refMax[i] * t
                } else {
                    let extra = 1.0 + min(0.08, (p - 2.0) * 0.5)
                    out[i] = refMax[i] * extra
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

        // Apply traveling shoulder-to-knot inflation front (coupled axial elongation + convex radial inflation)
        // so displaced gas fills the shoulder first, then marches smoothly toward the tied knot as a unified teardrop.
        if effLoad > 1e-4 && softness > 0.0 && neckSoftness > 0.0,
           let outer = loops.first, outer.count >= 24,
           neckBellyJ >= 4, unscaledNeckSliceLen.count > neckBellyJ {
            @inline(__always)
            func sm(_ x: Double) -> Double {
                let t = min(max(x, 0.0), 1.0)
                return t * t * (3.0 - 2.0 * t)
            }
            let s = outer.start, c = outer.count
            let softNorm = min(max(neckSoftness, 0.0), 100.0) / 100.0
            let drive = effLoad * (0.35 + 1.15 * pow(softNorm, 1.05))
            let frontPos = min(1.0, max(0.0, drive * 0.78))
            let wFront = 0.36
            let wFrontRad = 0.42
            let amp = sm(frontPos / 0.14)
            let ampRad = sm(max(0.0, effLoad - 0.06) / 0.30)

            var phiArr = [Double](repeating: 0.0, count: neckBellyJ + 1)
            for j in 2...neckBellyJ {
                let z = neckCoordZ[s + j]
                let behindF = sm((frontPos - z) / wFront)
                let bellyFade = z >= 0.0 ? 1.0 : sm(1.0 + z)
                phiArr[j] = amp * behindF * bellyFade
            }

            // Coupled axial integral from belly (jBelly) down to tie (j = 2)
            let rawPeakStrain = (0.35 + 1.35 * pow(softNorm, 1.10)) * min(1.35, 0.55 + 0.70 * drive)
            let maxExtend = (0.015 + 0.105 * pow(softNorm, 1.05)) * linearSizeScale
            var cum = [Double](repeating: 0.0, count: neckBellyJ + 1)
            var acc = 0.0
            for j in stride(from: neckBellyJ, through: 2, by: -1) {
                acc += unscaledNeckSliceLen[j] * linearSizeScale * rawPeakStrain * phiArr[j]
                cum[j] = acc
            }
            let axialScale = acc > maxExtend && acc > 1e-9 ? (maxExtend / acc) : 1.0

            // 1. Apply axial elongation from belly to tie and rigid 6-vertex knot
            for j in 3...neckBellyJ {
                let axialDisp = (cum[j] * axialScale) * unscaledNeckAxis
                out[s + j] += axialDisp
                out[s + (c - 1 - j)] += axialDisp
            }
            let knotShift = (cum[2] * axialScale) * unscaledNeckAxis
            for j in 0...2 {
                out[s + j] += knotShift
                out[s + (c - 1 - j)] += knotShift
            }

            // 2. Strictly monotone, outward-convex ogive radial inflation with NO bellyFade dip
            let bellyMid = 0.5 * (out[s + neckBellyJ] + out[s + c - 1 - neckBellyJ])
            var aPos = [Double](repeating: 0.0, count: neckBellyJ + 1)
            for j in 2...neckBellyJ {
                aPos[j] = 0.5 * (
                    simd_dot(out[s + j] - bellyMid, unscaledNeckAxis) +
                    simd_dot(out[s + (c - 1 - j)] - bellyMid, unscaledNeckAxis)
                )
            }
            let aSpan = max(aPos[2] - aPos[neckBellyJ], 1e-5)
            let radialGain = min(1.0, 0.65 + 0.35 * softNorm)
            let maxRadialBoost = unscaledNeckBaseLength * 1.15 * linearSizeScale

            var rBase = [Double](repeating: 0.0, count: neckBellyJ + 1)
            var rNew = [Double](repeating: 0.0, count: neckBellyJ + 1)
            var rSmooth = [Double](repeating: 0.0, count: neckBellyJ + 1)
            var rHull = [Double](repeating: 0.0, count: neckBellyJ + 1)
            var hullPts = [(x: Double, y: Double)]()
            hullPts.reserveCapacity(neckBellyJ)

            for sideIdx in 0..<2 {
                @inline(__always)
                func vertIdx(_ j: Int) -> Int { sideIdx == 0 ? (s + j) : (s + (c - 1 - j)) }

                for j in 2...neckBellyJ {
                    let vi = vertIdx(j)
                    rBase[j] = abs(simd_dot(out[vi] - bellyMid, unscaledNeckPerp))
                }
                rNew[2] = rBase[2]
                rNew[neckBellyJ] = rBase[neckBellyJ]

                for j in 3..<neckBellyJ {
                    let vi = vertIdx(j)
                    let t = min(max((aPos[j] - aPos[neckBellyJ]) / aSpan, 0.0), 1.0)
                    let ogive = (1.0 - t) * (1.0 + 0.75 * t)
                    let rTarget = rBase[2] + (rBase[neckBellyJ] - rBase[2]) * ogive
                    let z = neckCoordZ[vi]
                    let behindRad = sm((frontPos - z) / wFrontRad)
                    let knotFade = sm(Double(j - 1) / 3.5)
                    let wRad = ampRad * behindRad * knotFade * radialGain
                    rNew[j] = rBase[j] + min(maxRadialBoost, max(0.0, rTarget - rBase[j])) * wRad
                }

                // Hard zero-notch post-condition (1): backward monotone clamp (neck <= shoulder <= belly)
                for j in stride(from: neckBellyJ - 1, through: 3, by: -1) {
                    rNew[j] = min(rNew[j], rNew[j + 1])
                }

                // Hard zero-notch post-condition (2): exact 2D upper convex hull on (aPos, rNew)
                hullPts.removeAll(keepingCapacity: true)
                for j in stride(from: neckBellyJ, through: 2, by: -1) {
                    let px = aPos[j]
                    let py = rNew[j]
                    while hullPts.count >= 2 {
                        let p0 = hullPts[hullPts.count - 2]
                        let p1 = hullPts[hullPts.count - 1]
                        let cross = (p1.x - p0.x) * (py - p0.y) - (p1.y - p0.y) * (px - p0.x)
                        if cross >= 0.0 {
                            hullPts.removeLast()
                        } else {
                            break
                        }
                    }
                    hullPts.append((x: px, y: py))
                }
                if hullPts.count >= 2 {
                    var hi = 0
                    for j in stride(from: neckBellyJ, through: 2, by: -1) {
                        let x = aPos[j]
                        while hi + 1 < hullPts.count - 1 && hullPts[hi + 1].x < x {
                            hi += 1
                        }
                        let p0 = hullPts[hi]
                        let p1 = hullPts[hi + 1]
                        let dx = p1.x - p0.x
                        if dx > 1e-9 {
                            let frac = min(max((x - p0.x) / dx, 0.0), 1.0)
                            rHull[j] = p0.y + frac * (p1.y - p0.y)
                        } else {
                            rHull[j] = max(p0.y, p1.y)
                        }
                    }
                    for j in 3..<neckBellyJ {
                        let vi = vertIdx(j)
                        let hullBlend = ampRad * sm((frontPos + 0.10 - neckCoordZ[vi]) / wFrontRad) * sm(Double(j - 1) / 3.5)
                        rNew[j] = max(rBase[j], rNew[j] + hullBlend * (rHull[j] - rNew[j]))
                    }
                }

                // Hard zero-notch post-condition (3): re-clamp monotone + 2-pass 1D Laplacian smoothing
                for j in stride(from: neckBellyJ - 1, through: 3, by: -1) {
                    rNew[j] = min(rNew[j], rNew[j + 1])
                }
                for _ in 0..<2 {
                    rSmooth[2] = rNew[2]
                    rSmooth[neckBellyJ] = rNew[neckBellyJ]
                    for j in 3..<neckBellyJ {
                        let avg = 0.25 * rNew[j - 1] + 0.5 * rNew[j] + 0.25 * rNew[j + 1]
                        rSmooth[j] = max(rBase[j], min(avg, rNew[j + 1]))
                    }
                    for j in stride(from: neckBellyJ - 1, through: 3, by: -1) {
                        rSmooth[j] = min(rSmooth[j], rSmooth[j + 1])
                    }
                    swap(&rNew, &rSmooth)
                }

                for j in 3..<neckBellyJ {
                    let vi = vertIdx(j)
                    let dr = max(0.0, rNew[j] - rBase[j])
                    out[vi] += (dr * neckSideSign[vi]) * unscaledNeckPerp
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
        }
    }

    /// Current physical neck length from tied knot midpoint to shoulder midpoint (meters).
    public func currentNeckLength() -> Double {
        guard let outer = loops.first, outer.count >= 24 else { return 0.0 }
        let s = outer.start, c = outer.count
        let knotMid = 0.5 * (positions[s + 1] + positions[s + c - 2])
        let shMid = 0.5 * (positions[neckShoulderPair.a] + positions[neckShoulderPair.b])
        return simd_length(knotMid - shMid)
    }

    /// Current compact knot lip width between vertices 0 and c-1 (meters).
    public func currentKnotLipWidth() -> Double {
        guard let outer = loops.first, outer.count >= 8 else { return 0.0 }
        return simd_length(positions[outer.start] - positions[outer.start + outer.count - 1])
    }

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
        let rate = min(3.0, max(0.18, pow(tScale, 0.42)))
        let tau = 0.075 / rate
        let betaBase = 1.0 - exp(-subDt / tau)

        // Water balloon compliance softening allows natural downward pear sag under pin
        let hasWater = waterArea > 1e-9
        let wetScale = hasWater ? 0.55 : 1.0

        // Use true inertial `masses` when projecting out rigid translation and rotation so momentum is strictly conserved
        var wMassSum = 0.0
        var cMass = SIMD2<Double>.zero
        var dispMean = SIMD2<Double>.zero
        for i in 0..<n {
            let localBeta = betaBase * wetScale
            let d = (lastFittedGoal[i] - positions[i]) * localBeta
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

        // 1. Protect interior hole loops (`donut`, `treble`) so holes stay crisp and plump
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
                let alphaH = 4.0e-5 / dt2
                let lam = -err / max(sumWG2 + alphaH, 1e-12)
                for k in 0..<c {
                    let i = s + k
                    positions[i] += (lam * invMassScratch[i]) * gradA[i]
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
        var sumWG2 = 0.0
        for i in 0..<n {
            let g = gradA[i]
            sumWG2 += invMassScratch[i] * (g.x * g.x + g.y * g.y)
        }
        let tScale = effectiveTensionScale()
        let baseAlpha = softness >= 100.0 ? 8.0e-5 : (1.5e-5 / max(0.15, tScale))
        let alpha = baseAlpha / dt2
        let lambda = -C / max(sumWG2 + alpha, 1e-12)
        if let outer = loops.first, outer.count >= 6 {
            let s = outer.start, c = outer.count
            let disp2L = (lambda * invMassScratch[s + 2]) * gradA[s + 2]
            let disp2R = (lambda * invMassScratch[s + c - 3]) * gradA[s + c - 3]
            for i in 0..<n {
                if i == s || i == s + 1 {
                    positions[i] += disp2L
                } else if i == s + c - 1 || i == s + c - 2 {
                    positions[i] += disp2R
                } else {
                    positions[i] += (lambda * invMassScratch[i]) * gradA[i]
                }
            }
        } else {
            for i in 0..<n {
                positions[i] += (lambda * invMassScratch[i]) * gradA[i]
            }
        }
    }

    /// XPBD loop edge lengths + crisp 6-vertex knot preservation + anti-kink + fold/inversion unfold safety net.
    public func projectEdgesKnotAndUnfold(subDt: Double) {
        let n = vertexCount
        guard n >= 3 else { return }
        let dt2 = max(subDt * subDt, 1e-10)
        let tScale = effectiveTensionScale()
        let maxStretchFactor = (material.lambdaMax / max(BalloonCalibration.lambdaStd, 1.0)) * 0.94
        let hasWater = waterArea > 1e-9
        let baseEdgeAlpha = (softness >= 100.0 ? 6.0e-4 : (1.2e-4 / max(0.15, tScale))) / dt2
        let edgeAlpha = hasWater ? baseEdgeAlpha * 0.45 : baseEdgeAlpha
        let edgePasses = hasWater ? 4 : 2

        // 1. Gauss-Seidel XPBD edge passes anchored against `qGoal` (zero residual stress at rest!)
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
                    let minL = 0.30 * lGoal
                    let maxL = min(maxStretchFactor * lGoal, restEdgeLengths[i] * material.lambdaMax * 0.94)
                    if len > lGoal {
                        C = len - lGoal
                    } else if len < minL {
                        C = len - minL
                    } else {
                        continue
                    }

                    // For water balloons, transfer membrane tension using `baseMasses` so pulling a top pin
                    // lifts the heavy water belly instead of stretching dry apex edges into a needle cone.
                    let w1 = 1.0 / max(hasWater ? baseMasses[i] : masses[i], 1e-6)
                    let w2 = 1.0 / max(hasWater ? baseMasses[j] : masses[j], 1e-6)
                    let u = d / len
                    let localAlpha = len > maxL ? 0.0 : (edgeAlpha / max(0.5, thicknessProfile[i]))
                    let dLag = -C / (w1 + w2 + localAlpha)
                    let corr = dLag * u
                    positions[i] -= w1 * corr
                    positions[j] += w2 * corr

                    // Hard non-tearing stretch bound
                    let dAfter = positions[j] - positions[i]
                    let lenAfter = sqrt(dAfter.x * dAfter.x + dAfter.y * dAfter.y)
                    if lenAfter > maxL {
                        let excess = lenAfter - maxL
                        let uA = dAfter / lenAfter
                        let wSum = w1 + w2
                        positions[i] += (w1 / wSum) * excess * uA
                        positions[j] -= (w2 / wSum) * excess * uA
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

        // 2b. Zero-rest-bias smooth bending pass anchored to `lastFittedGoal` on smooth outer non-knot vertices
        if let outer = loops.first, outer.count >= 8 {
            let s = outer.start, c = outer.count
            let bendBeta = softness >= 100.0 ? 0.08 : 0.15
            for k in 0..<c {
                let i = s + k
                dispScratch[i] = positions[i]
            }
            for k in 3..<(c - 3) {
                let i = s + k
                if designCornerMask[i] { continue }
                let im = edgePrev[i], ip = edgeNext[i]
                let goalSag = lastFittedGoal[i] - 0.5 * (lastFittedGoal[im] + lastFittedGoal[ip])
                let curTarget = 0.5 * (dispScratch[im] + dispScratch[ip]) + goalSag
                positions[i] += bendBeta * (curTarget - dispScratch[i])
            }
        }

        // 2c. Zero-rest-bias one-sided throat-width, convex shoulder fillet, and knot-protrusion guards
        enforceMinimumThroatWidth()
        enforceConvexShoulderFillet()
        enforceKnotProtrusion()

        // 3. Gentle anti-hairpin turning guard on smooth non-corner vertices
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
                if abs(theta) > 2.05 {
                    let mid = 0.5 * (positions[im] + positions[ip])
                    positions[i] += 0.15 * (mid - positions[i])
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
    private func enforceMinimumThroatWidth(walls: [WallObstacleV3] = []) {
        guard let outer = loops.first, outer.count >= 24 else { return }
        let s = outer.start, c = outer.count
        let jMax = min(8, max(3, neckShoulderPair.a - s - 1))
        for j in 3...jMax {
            let a = s + j
            let b = s + (c - 1 - j)
            let gSep = lastFittedGoal[a] - lastFittedGoal[b]
            let gWidth = simd_length(gSep)
            guard gWidth > 1e-5 else { continue }
            let uSep = gSep / gWidth
            let signedSep = simd_dot(positions[a] - positions[b], uSep)
            let minSep = min(0.75 * gWidth, max(0.0022 * linearSizeScale, 0.48 * gWidth))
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

    /// One-sided outward-convexity fillet across the shoulder-to-neck band under pressurized/squeezed loads
    /// so vertical wall pinches or window-corner presses never crease a concave waist notch (no-op at rest).
    private func enforceConvexShoulderFillet(walls: [WallObstacleV3] = []) {
        let mStd = max(cachedStdMoles, 1e-9)
        let fillRatio = totalMoles / mStd
        let overFillLoad = max(0.0, (fillRatio - 1.04) * 1.4)
        let effLoad = max(neckCompressionLoad, overFillLoad)
        guard effLoad > 0.08 && softness > 0.0 && neckSoftness > 0.0,
              let outer = loops.first, outer.count >= 24,
              neckBellyJ >= 4 else { return }

        @inline(__always)
        func sm(_ x: Double) -> Double {
            let t = min(max(x, 0.0), 1.0)
            return t * t * (3.0 - 2.0 * t)
        }

        let s = outer.start, c = outer.count
        let softNorm = min(max(neckSoftness, 0.0), 100.0) / 100.0
        let drive = effLoad * (0.35 + 1.15 * pow(softNorm, 1.05))
        let frontPos = min(1.0, max(0.0, drive * 0.78))
        let loadRamp = sm((effLoad - 0.08) / 0.24)
        let jMax = min(c / 3, neckBellyJ + 4)

        for _ in 0..<5 {
            for j in 4...jMax {
                for vi in [s + j, s + (c - 1 - j)] {
                    if designCornerMask[vi] { continue }
                    let im = edgePrev[vi], ip = edgeNext[vi]
                    let e = positions[ip] - positions[im]
                    let eLen = simd_length(e)
                    guard eLen > 1e-9 else { continue }
                    let nOut = SIMD2<Double>(e.y / eLen, -e.x / eLen)
                    let mid = 0.5 * (positions[im] + positions[ip])
                    let bulge = simd_dot(positions[vi] - mid, nOut)
                    if bulge < 0.0 {
                        let frontRamp = j <= neckBellyJ
                            ? sm((frontPos + 0.35 - neckCoordZ[vi]) / 0.45)
                            : sm(Double(jMax + 1 - j) / 5.0)
                        let w = loadRamp * frontRamp
                        if w > 1e-4 {
                            positions[vi] += (0.65 * w * (-bulge)) * nOut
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
        }
    }

    /// Guarantees the tied 6-vertex knot never retracts inward behind the inflated throat/neck
    /// when the neck is genuinely pressurized/compressed (zero-op at rest, zero net impulse bias).
    private func enforceKnotProtrusion(walls: [WallObstacleV3] = []) {
        let isPressurized = neckCompressionLoad > 0.02 || (cachedStdMoles > 1e-9 && totalMoles / cachedStdMoles > 1.04)
        guard isPressurized, let outer = loops.first, outer.count >= 24 else { return }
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

    /// Opposing-lobe self-contact repulsion on outer loop (handles concave clefts, bunny ears, notes U-bend, treble hook)
    /// followed by strictly short-arc (`arcSpan <= 10`) local untangle so ears/lobes are never chord-flattened.
    public func untangleLocalCrossings(walls: [WallObstacleV3] = []) {
        if lastMaxShapeDeviation > 0.018 {
            resolveSelfContact(walls: walls)
        }
        enforceMinimumThroatWidth(walls: walls)
        enforceConvexShoulderFillet(walls: walls)
        enforceKnotProtrusion(walls: walls)

        for (lIdx, lp) in loops.enumerated() where lp.count >= 6 {
            let s = lp.start, c = lp.count
            let isOuter = (lIdx == 0)

            for pass in 0..<4 {
                var foundCrossing = false
                var moved: [Bool] = []

                for ka in 0..<(c - 2) {
                    let a0 = s + ka
                    let a1 = s + (ka + 1) % c
                    for kb in (ka + 2)..<c {
                        if ka == 0 && kb == c - 1 { continue }
                        let cycDist = min(kb - ka, c - (kb - ka))
                        if cycDist > 10 { continue }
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
                            guard arcSpan >= 2 && arcSpan <= 10 else { continue }
                            let pStart = positions[s + arcStartK]
                            let pEnd = positions[s + (arcStartK + arcSpan) % c]
                            let midCur = 0.5 * (pStart + pEnd)
                            let gStart = lastFittedGoal[s + arcStartK]
                            let gEnd = lastFittedGoal[s + (arcStartK + arcSpan) % c]
                            let midGoal = 0.5 * (gStart + gEnd)
                            let goalShift = midCur - midGoal
                            for step in 1..<arcSpan {
                                let kk = (arcStartK + step) % c
                                let vi = s + kk
                                let u = Double(step) / Double(arcSpan)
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

    private func resolveSelfContact(walls: [WallObstacleV3]) {
        guard hasExteriorSelfContact, let outer = loops.first, outer.count >= 20 else { return }
        let s = outer.start, c = outer.count
        let hSelf = 0.0010

        var movedAny = false
        for kA in 8..<(c - 8) {
            let bucket = exteriorSelfContactBuckets[kA]
            if bucket.isEmpty { continue }
            let vA = s + kA
            let pA = positions[vA]

            var bestKB = -1
            var bestDist = hSelf
            var bestSignedD = 0.0
            var bestT = 0.0
            var bestNSeg = SIMD2<Double>(0, 1)
            var crossedKB = -1
            var crossedNSeg = SIMD2<Double>(0, 1)
            var crossedNSegA = SIMD2<Double>(0, 1)

            let vANext = s + (kA + 1) % c
            let pANext = positions[vANext]

            for kB in bucket {
                let s0 = s + kB
                let s1 = s + (kB + 1) % c
                let p0 = positions[s0], p1 = positions[s1]
                if pA.x < min(p0.x, p1.x) - hSelf || pA.x > max(p0.x, p1.x) + hSelf ||
                   pA.y < min(p0.y, p1.y) - hSelf || pA.y > max(p0.y, p1.y) + hSelf {
                    if kA < kB && crossedKB < 0 && ContactIPCMath.segmentsCross(pA, pANext, p0, p1) {
                        let eB = p1 - p0
                        let eA = pANext - pA
                        let lenB = simd_length(eB), lenA = simd_length(eA)
                        if lenB > 1e-12 && lenA > 1e-12 {
                            crossedKB = kB
                            crossedNSeg = SIMD2<Double>(eB.y / lenB, -eB.x / lenB)
                            crossedNSegA = SIMD2<Double>(eA.y / lenA, -eA.x / lenA)
                        }
                    }
                    continue
                }
                let e = p1 - p0
                let eLen = simd_length(e)
                guard eLen > 1e-12 else { continue }
                let nSeg = SIMD2<Double>(e.y / eLen, -e.x / eLen)

                let (dist, t, _) = ContactIPCMath.pointToSegment(p: pA, a: p0, b: p1)
                let signedD = simd_dot(pA - (p0 + t * e), nSeg)
                if dist < bestDist && signedD > -0.004 {
                    bestDist = dist
                    bestSignedD = signedD
                    bestT = t
                    bestKB = kB
                    bestNSeg = nSeg
                }
                if kA < kB && crossedKB < 0 && ContactIPCMath.segmentsCross(pA, pANext, p0, p1) {
                    let eA = pANext - pA
                    let lenA = simd_length(eA)
                    if lenA > 1e-12 {
                        crossedKB = kB
                        crossedNSeg = nSeg
                        crossedNSegA = SIMD2<Double>(eA.y / lenA, -eA.x / lenA)
                    }
                }
            }

            if bestKB >= 0 {
                let s0 = s + bestKB
                let s1 = s + (bestKB + 1) % c
                let pen = min(0.0018, max(hSelf - bestSignedD, hSelf - bestDist) * 0.65)
                if pen > 1e-7 {
                    let wA = 1.0 / max(masses[vA], 1e-6)
                    let w0 = 1.0 / max(masses[s0], 1e-6)
                    let w1 = 1.0 / max(masses[s1], 1e-6)
                    let c0 = 1.0 - bestT, c1 = bestT
                    let denom = wA + c0 * c0 * w0 + c1 * c1 * w1
                    if denom > 1e-12 {
                        let lam = pen / denom
                        positions[vA] += (lam * wA) * bestNSeg
                        positions[s0] -= (lam * c0 * w0) * bestNSeg
                        positions[s1] -= (lam * c1 * w1) * bestNSeg
                        movedAny = true
                    }
                }
            } else if crossedKB >= 0 {
                let s0 = s + crossedKB
                let s1 = s + (crossedKB + 1) % c
                let shiftA = 0.0012 * crossedNSeg
                let shiftB = 0.0012 * crossedNSegA
                positions[vA] += shiftA
                positions[vANext] += shiftA
                positions[s0] += shiftB
                positions[s1] += shiftB
                movedAny = true
            }
        }

        if movedAny && !walls.isEmpty {
            for k in 0..<c {
                let vi = s + k
                for w in walls {
                    let (d, n) = w.evaluate(positions[vi])
                    if d < 0.0 {
                        positions[vi] += (-d + 2e-5) * n
                    }
                }
            }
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
        if waterArea <= 1e-9 { masses = baseMasses }

        let center = areaCentroid()
        for i in 0..<vertexCount {
            positions[i] = center + (positions[i] - center) * ratio
            xCur[i] = positions[i]
            xTilde[i] = positions[i]
            xTry[i] = positions[i]
            lastFittedGoal[i] = center + (lastFittedGoal[i] - center) * ratio
        }
        let volScale = ratio * ratio * ratio
        totalMoles *= volScale
        for k in 0..<gas.nodeMoles.count {
            gas.nodeMoles[k] *= volScale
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
        let effNetA = gas.centerline.count >= 2 ? netA : max(netA + (1.0 - gas.holePressureCoupling) * restHoleAreas.reduce(0.0, +) * max(1.0, netA / max(restNetArea, 1e-6)), 1e-8)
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
