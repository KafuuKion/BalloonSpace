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
    public var refDeflatedOuterArea: Double = 0.0
    public var refDeflatedArea: Double = 0.0
    public var refStandardArea: Double = 0.0
    public var refMaxOuterArea: Double = 0.0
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
    public var airDrag: Double = 1.15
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
    public let hasExteriorSelfContact: Bool
    /// Precomputed per-vertex opposing walls across thin interior gas channels (e.g. `notes` beam/stems, `treble` stems)
    /// to maintain a soft 4 mm minimum ribbon thickness under extreme corner pinches and prevent beam inversion.
    private let interiorPinchBuckets: [[Int]]
    public let hasInteriorPinch: Bool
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
    private let neckTopJ: Int
    private let neckShoulderJ: Int
    private let neckAnchorJ: Int
    private let unscaledAnchorToShoulderLen: Double
    private let unscaledMaxExtraNeckLen: Double
    private let neckCoordZ: [Double]
    private let unscaledRestNeckRadius: [Double]
    private let unscaledBellyRadius: Double
    private let unscaledNeckSliceLen: [Double]
    public var neckCompressionLoad: Double = 0.0
    /// Wall/window body compression load driving non-neck tubular ears (`bunny` & `rabbit-cookie`) smoothly without peer recoil.
    public var earCompressionLoad: Double = 0.0

    // Unified shape-agnostic tubular protrusion profiles (neck + ears/limbs on bunny, rabbit-cookie, and custom SVGs)
    public struct TubeSlice: Sendable {
        public let left: Int
        public let right: Int
        public let unscaledStdWidth: Double
        public let unscaledDefWidth: Double
        public let axialFrac: Double
    }
    public struct TubeProfile: Sendable {
        public let isNeck: Bool
        public let tipVertex: Int
        public let tipCompanion: Int
        public let baseLeft: Int
        public let baseRight: Int
        public let slices: [TubeSlice]
        public let allVertices: [Int]
        public let vertexAxialWeight: [Double]
        public let unscaledRestLength: Double
        public let unscaledMeanWidth: Double
    }
    public let tubes: [TubeProfile]
    private let vertexTubeIndex: [Int]
    private let vertexTubeAxialWeight: [Double]
    public var tubeTipWallBlocked: [Bool]
    /// Smoothly filtered `[0, 1]` freedom factor per tube (`1` = free to elongate under squeeze, `0` = blocked by wall/peer).
    public var tubeStretchFreedom: [Double]
    /// True when the neck nozzle tip is directly touching a peer balloon (prevents knot protrusion from fighting peer repulsion).
    internal var neckTipPeerBlocked: Bool = false

    public struct SelfContactRecord {
        public let vA: Int
        public let s0: Int
        public let s1: Int
        public let t: Double
        public let normal: SIMD2<Double>
    }
    public var activeSelfContacts: [SelfContactRecord] = []

    // Cached authored goal for non-centerline balloons across substeps
    private var cachedGoalMoles: Double = -1.0
    private var cachedGoalScale: Double = -1.0
    private var cachedGoalSoftness: Double = -1.0
    private var cachedGoalMaterial: LatexMaterialV3? = nil
    private var cachedGoalNeckLoadKey: Int = -1
    private var cachedGoalNeckSoftnessKey: Int = -1
    private var cachedGoalEarFreedomKey: Int = -1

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

        // Realistic effective dry inertial mass (~28 g total = latex + enclosed air + potential-flow added mass)
        // proportional to dual rest arc length (1.8x denser on knot cluster for realistic nozzle dangle/flip).
        let effectiveDryMass = 0.028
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

        // Precompute per-vertex exterior-air-facing concave self-contact buckets AND interior thin-beam pinch buckets from `safeStd`
        let outerCount = asset.loops.first?.count ?? 0
        var buckets = [[Int]](repeating: [], count: outerCount)
        var anyBucket = false
        var intBuckets = [[Int]](repeating: [], count: outerCount)
        var anyIntBucket = false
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
            func pointInSafeStdOuter(_ pt: SIMD2<Double>) -> Bool {
                var inside = false
                var j = c - 1
                for i in 0..<c {
                    let pi = safeStd[s + i], pj = safeStd[s + j]
                    if ((pi.y > pt.y) != (pj.y > pt.y)) &&
                       (pt.x < (pj.x - pi.x) * (pt.y - pi.y) / (pj.y - pi.y) + pi.x) {
                        inside.toggle()
                    }
                    j = i
                }
                return inside
            }
            for kA in 6..<(c - 6) {
                let pA = safeStd[s + kA]
                let nA = nv[kA]
                for kB in 6..<(c - 6) {
                    let arcGap = min(abs(kA - kB), c - abs(kA - kB))
                    if arcGap < 3 { continue }
                    let nB = sn[kB]
                    let dotN = simd_dot(nA, nB)
                    let diff = pA - safeStd[s + kB]
                    if dotN < 0.25 && simd_dot(diff, nB) > 0.002 && simd_dot(-diff, nA) > 0.002 {
                        buckets[kA].append(kB)
                        anyBucket = true
                    } else if kA >= 18 && kA < c - 18 && kB >= 18 && kB < c - 18 && arcGap >= 6
                              && dotN < -0.50 {
                        let dLen = simd_length(diff)
                        if dLen > 0.010 && dLen < 0.088
                           && simd_dot(diff, nB) < -0.008 && simd_dot(-diff, nA) < -0.008 {
                            let pB = 0.5 * (safeStd[s + kB] + safeStd[s + (kB + 1) % c])
                            if pointInSafeStdOuter(0.5 * (pA + pB))
                                && pointInSafeStdOuter(0.75 * pA + 0.25 * pB)
                                && pointInSafeStdOuter(0.25 * pA + 0.75 * pB) {
                                intBuckets[kA].append(kB)
                                anyIntBucket = true
                            }
                        }
                    }
                }
            }
        }
        self.exteriorSelfContactBuckets = buckets
        self.hasExteriorSelfContact = anyBucket
        if anyBucket {
            self.interiorPinchBuckets = intBuckets
            self.hasInteriorPinch = anyIntBucket
        } else {
            self.interiorPinchBuckets = []
            self.hasInteriorPinch = false
        }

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
        var nNeckTopJ = 0
        var nShoulderJ = 0
        var nAnchorJ = 0
        var nAncToShLen = 0.0
        var nMaxExtraLen = 0.048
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
            // Detect exact top of the uninflated straight neck (`jNeckTop`) using the median straight-tube half-width
            var straightHWs: [Double] = []
            for j in min(6, c / 6)...min(10, c / 5) {
                straightHWs.append(0.5 * simd_length(stdPt(j) - stdPt(c - 1 - j)))
            }
            straightHWs.sort()
            let rStraightMed = straightHWs.isEmpty ? (0.5 * wMin) : straightHWs[straightHWs.count / 2]
            var jNeckTop = min(14, c / 5)
            for j in max(jThroat + 2, 5)...min(22, c / 4) {
                let hw = 0.5 * simd_length(stdPt(j) - stdPt(c - 1 - j))
                if hw > rStraightMed * 1.35 {
                    jNeckTop = max(jThroat + 2, j - 1)
                    break
                }
                jNeckTop = j
            }
            nNeckTopJ = jNeckTop

            var jShoulder = min(14, c / 5)
            let targetW = max(wMin * 5.8, 0.044)
            let jLimit = min(26, c / 4)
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
            let ntMid = 0.5 * (stdPt(jNeckTop) + stdPt(c - 1 - jNeckTop))
            let shMid = 0.5 * (stdPt(jShoulder) + stdPt(c - 1 - jShoulder))
            // Use the straight-neck centerline (`ntMid -> knotMid`) so asymmetric shapes like `rabbit-cookie`
            // and `treble` never skew the inflated neck off-axis!
            let axisRaw = knotMid - ntMid
            let axisLen = simd_length(axisRaw)
            if axisLen > 1e-6 {
                nAxis = axisRaw / axisLen
                nPerp = SIMD2<Double>(-nAxis.y, nAxis.x)
            }
            nBaseLen = max(0.028, simd_length(knotMid - shMid))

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

            // Find safe upper body anchor jAnchor where both flanks widen monotonically into the body;
            // cap at jShoulder + 12 (and before body width exceeds ~0.20 m) so wide-bottom shapes like donut
            // never split the inflated neck into two terraced stages!
            var jAnc = min(c / 4, jShoulder + 6)
            let jAncLimit = min(c / 4, jShoulder + 12)
            if jShoulder + 6 <= jAncLimit {
                for j in (jShoulder + 6)...jAncLimit {
                    let pL = stdPt(j), pR = stdPt(c - 1 - j)
                    let pLp = stdPt(j - 1), pRp = stdPt(c - j)
                    let rL = abs(simd_dot(pL - shMid, nPerp))
                    let rR = abs(simd_dot(pR - shMid, nPerp))
                    let rLp = abs(simd_dot(pLp - shMid, nPerp))
                    let rRp = abs(simd_dot(pRp - shMid, nPerp))
                    let aL = simd_dot(pL - shMid, nAxis)
                    let aLp = simd_dot(pLp - shMid, nAxis)
                    let aR = simd_dot(pR - shMid, nAxis)
                    let aRp = simd_dot(pRp - shMid, nAxis)
                    if rL >= rLp - 0.001 && rR >= rRp - 0.001 && aL <= aLp + 0.001 && aR <= aRp + 0.001 && (rL + rR) <= 0.21 {
                        jAnc = j
                    } else {
                        break
                    }
                }
            }
            nAnchorJ = jAnc

            // Measure authored extra neck elongation from safeMax normalized to standard body scale
            var minXS = Double.infinity, maxXS = -Double.infinity
            var minXM = Double.infinity, maxXM = -Double.infinity
            for k in 0..<c {
                let ps = safeStd[s + k], pm = safeMax[s + k]
                if ps.x < minXS { minXS = ps.x }; if ps.x > maxXS { maxXS = ps.x }
                if pm.x < minXM { minXM = pm.x }; if pm.x > maxXM { maxXM = pm.x }
            }
            let maxBodyRatio = max(1.0, (maxXM - minXM) / max(maxXS - minXS, 1e-5))
            let lStdAnc = simd_length(knotMid - 0.5 * (stdPt(jAnc) + stdPt(c - 1 - jAnc)))
            nAncToShLen = max(0.0, lStdAnc - nBaseLen)
            let maxKnotMid = 0.5 * (safeMax[s + 1] + safeMax[s + c - 2])
            let maxAncMid = 0.5 * (safeMax[s + jAnc] + safeMax[s + c - 1 - jAnc])
            let lMaxAncNorm = simd_length(maxKnotMid - maxAncMid) / maxBodyRatio
            nMaxExtraLen = min(0.068, max(0.036, lMaxAncNorm - lStdAnc))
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
        self.neckTopJ = nNeckTopJ
        self.neckShoulderJ = nShoulderJ
        self.neckAnchorJ = nAnchorJ
        self.unscaledAnchorToShoulderLen = nAncToShLen
        self.unscaledMaxExtraNeckLen = nMaxExtraLen
        self.neckCoordZ = nCoordZ
        self.unscaledRestNeckRadius = nRestR
        self.unscaledBellyRadius = nBellyR
        self.unscaledNeckSliceLen = nSliceLen

        // Automatically detect all slender tubular protrusions (neck + ears/limbs on bunny, rabbit-cookie, and custom SVGs)
        // purely from `safeStd` and `safeDef` geometry (zero hardcoded shape names).
        var detectedTubes: [TubeProfile] = []
        var vTubeIdx = [Int](repeating: -1, count: n)
        var vTubeAxW = [Double](repeating: 0.0, count: n)
        if let outer = asset.loops.first, outer.count >= 24 {
            let s = outer.start, c = outer.count

            // 1. Neck tube (always index 0 when detected): unify jBase == nAnchorJ so authored neck goal,
            // axial pressure redistribution, and 3D hoop-tension cover the exact same span (zero two-tier neck!)
            if nAnchorJ > nShoulderJ && nShoulderJ >= 4 {
                var slices: [TubeSlice] = []
                let jBase = nAnchorJ
                var wSum = 0.0
                for j in stride(from: jBase, through: 2, by: -1) {
                    let vL = s + j
                    let vR = s + (c - 1 - j)
                    let wStd = simd_length(safeStd[vL] - safeStd[vR])
                    let wDef = max(1e-4, simd_length(safeDef[vL] - safeDef[vR]))
                    let frac = Double(jBase - j) / Double(max(1, jBase - 2))
                    slices.append(TubeSlice(left: vL, right: vR, unscaledStdWidth: wStd, unscaledDefWidth: wDef, axialFrac: frac))
                    wSum += wStd
                }
                var allV: [Int] = []
                var allW: [Double] = []
                for j in 0...jBase {
                    let vL = s + j
                    let vR = s + (c - 1 - j)
                    let aw = j <= 2 ? 1.0 : Double(jBase - j) / Double(max(1, jBase - 2))
                    allV.append(vL); allW.append(aw)
                    if vR != vL { allV.append(vR); allW.append(aw) }
                }
                let knotMid = 0.5 * (safeStd[s + 1] + safeStd[s + c - 2])
                let baseMid = 0.5 * (safeStd[s + jBase] + safeStd[s + c - 1 - jBase])
                let neckTube = TubeProfile(
                    isNeck: true,
                    tipVertex: s + 1,
                    tipCompanion: s + c - 2,
                    baseLeft: s + jBase,
                    baseRight: s + (c - 1 - jBase),
                    slices: slices,
                    allVertices: allV,
                    vertexAxialWeight: allW,
                    unscaledRestLength: max(0.02, simd_length(knotMid - baseMid)),
                    unscaledMeanWidth: wSum / Double(max(1, slices.count))
                )
                let tIdx = detectedTubes.count
                detectedTubes.append(neckTube)
                for (vi, aw) in zip(allV, allW) {
                    vTubeIdx[vi] = tIdx
                    vTubeAxW[vi] = aw
                }
            }

            // 2. Closed-tip slender protrusions (e.g. bunny & rabbit-cookie ears, custom SVG limbs/horns)
            func ptInLoop(_ pt: SIMD2<Double>, _ lp: LoopInfo) -> Bool {
                var inside = false
                let ls = lp.start, lc = lp.count
                var j = lc - 1
                for i in 0..<lc {
                    let pi = safeStd[ls + i], pj = safeStd[ls + j]
                    if ((pi.y > pt.y) != (pj.y > pt.y)) &&
                        (pt.x < (pj.x - pi.x) * (pt.y - pi.y) / ((pj.y - pi.y) + 1e-18) + pi.x) {
                        inside.toggle()
                    }
                    j = i
                }
                return inside
            }
            func ptInBalloon(_ pt: SIMD2<Double>) -> Bool {
                guard ptInLoop(pt, outer) else { return false }
                for hole in asset.loops.dropFirst() where hole.count >= 3 {
                    if ptInLoop(pt, hole) { return false }
                }
                return true
            }

            var minX = Double.infinity, maxX = -Double.infinity
            var minY = Double.infinity, maxY = -Double.infinity
            for k in 0..<c {
                let p = safeStd[s + k]
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            let scaleD = sqrt(max((maxX - minX) * (maxY - minY), 1e-6))
            var normals = [SIMD2<Double>](repeating: SIMD2(0, 1), count: c)
            for k in 0..<c {
                let p0 = safeStd[s + (k - 1 + c) % c]
                let p1 = safeStd[s + (k + 1) % c]
                let t = p1 - p0
                let l = max(simd_length(t), 1e-12)
                normals[k] = SIMD2<Double>(t.y / l, -t.x / l)
            }

            var cands: [(score: Double, tip: Int, halfSpan: Int, length: Double, meanW: Double)] = []
            if c > 36 {
                for tip in 18..<(c - 18) {
                    let pL6 = safeStd[s + (tip - 6 + c) % c]
                    let pR6 = safeStd[s + (tip + 6) % c]
                    let w6 = simd_length(pL6 - pR6)
                    if w6 >= 0.28 * scaleD { continue }
                    let mid6 = 0.5 * (pL6 + pR6)
                    if !ptInBalloon(mid6) { continue }
                    let tipVec = safeStd[s + tip] - mid6
                    let tipLen = simd_length(tipVec)
                    if tipLen < 0.015 { continue }
                    if simd_dot(tipVec / tipLen, normals[tip]) < 0.55 { continue }
                    let ax = tipVec / tipLen

                    var maxM = 6
                    let mCap = min(38, c / 4)
                    for m in 7...mCap {
                        let kL = (tip - m + c) % c
                        let kR = (tip + m) % c
                        if min(kL, c - 1 - kL) <= nShoulderJ + 2 || min(kR, c - 1 - kR) <= nShoulderJ + 2 { break }
                        let qL = safeStd[s + kL], qR = safeStd[s + kR]
                        let wm = simd_length(qL - qR)
                        let mm = 0.5 * (qL + qR)
                        if !ptInBalloon(mm) || wm > 0.36 * scaleD { break }
                        let prevM = m - 1
                        let pm = 0.5 * (safeStd[s + (tip - prevM + c) % c] + safeStd[s + (tip + prevM) % c])
                        if simd_dot(pm - mm, ax) < -0.002 { break }
                        maxM = m
                    }
                    let baseMid = 0.5 * (safeStd[s + (tip - maxM + c) % c] + safeStd[s + (tip + maxM) % c])
                    let len = simd_length(safeStd[s + tip] - baseMid)
                    var wSum = 0.0
                    var wCnt = 0
                    for m in 4...maxM {
                        wSum += simd_length(safeStd[s + (tip - m + c) % c] - safeStd[s + (tip + m) % c])
                        wCnt += 1
                    }
                    let meanW = wSum / Double(max(1, wCnt))
                    let aspect = len / max(meanW, 1e-4)
                    if len > 0.045 && aspect > 0.85 {
                        cands.append((aspect * len, tip, maxM, len, meanW))
                    }
                }
            }
            cands.sort { $0.score > $1.score }
            var usedTips: [Int] = []
            for cand in cands {
                if usedTips.contains(where: { min(abs($0 - cand.tip), c - abs($0 - cand.tip)) < 16 }) { continue }
                usedTips.append(cand.tip)
                let tip = cand.tip
                let halfSpan = cand.halfSpan
                var slices: [TubeSlice] = []
                for m in stride(from: halfSpan, through: 3, by: -1) {
                    let vL = s + (tip - m + c) % c
                    let vR = s + (tip + m) % c
                    let wStd = simd_length(safeStd[vL] - safeStd[vR])
                    let wDef = max(1e-4, simd_length(safeDef[vL] - safeDef[vR]))
                    let frac = Double(halfSpan - m) / Double(max(1, halfSpan - 3))
                    slices.append(TubeSlice(left: vL, right: vR, unscaledStdWidth: wStd, unscaledDefWidth: wDef, axialFrac: frac))
                }
                var allV: [Int] = [s + tip]
                var allW: [Double] = [1.0]
                for m in 1...halfSpan {
                    let vL = s + (tip - m + c) % c
                    let vR = s + (tip + m) % c
                    let aw = Double(halfSpan - m) / Double(max(1, halfSpan))
                    allV.append(vL); allW.append(aw)
                    if vR != vL { allV.append(vR); allW.append(aw) }
                }
                let earTube = TubeProfile(
                    isNeck: false,
                    tipVertex: s + tip,
                    tipCompanion: s + tip,
                    baseLeft: s + (tip - halfSpan + c) % c,
                    baseRight: s + (tip + halfSpan) % c,
                    slices: slices,
                    allVertices: allV,
                    vertexAxialWeight: allW,
                    unscaledRestLength: cand.length,
                    unscaledMeanWidth: cand.meanW
                )
                let tIdx = detectedTubes.count
                detectedTubes.append(earTube)
                for (vi, aw) in zip(allV, allW) where vTubeIdx[vi] < 0 {
                    vTubeIdx[vi] = tIdx
                    vTubeAxW[vi] = aw
                }
            }
        }
        self.tubes = detectedTubes
        self.vertexTubeIndex = vTubeIdx
        self.vertexTubeAxialWeight = vTubeAxW
        self.tubeTipWallBlocked = [Bool](repeating: false, count: detectedTubes.count)
        self.tubeStretchFreedom = [Double](repeating: 1.0, count: detectedTubes.count)

        self.xTilde = rest
        self.xCur = rest
        self.xTry = rest
        self.qGoal = safeStd
        self.lastFittedGoal = safeStd
        self.gradA = [SIMD2<Double>](repeating: .zero, count: n)
        self.dispScratch = [SIMD2<Double>](repeating: .zero, count: n)
        self.invMassScratch = [Double](repeating: 0.0, count: n)
        self.lastArea = self.restNetArea

        self.totalMoles = 0.0
        self.gas = GasCavityModel(vertexCount: n, centerline: asset.centerlineNodes, initialMoles: 0.0)
        self.recomputeReferenceAreas()
        self.refreshMolesCache()
        self.setInflationScale(initialLinearScale)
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

    @inline(__always)
    public func effectiveCoupledArea(outer: Double, holes: [Double]) -> Double {
        let hSum = holes.reduce(0.0, +)
        if gas.centerline.count >= 2 {
            return max(outer - hSum, 1e-6)
        }
        return max(outer - gas.holePressureCoupling * hSum, 1e-6)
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
        refDeflatedOuterArea = dStats.outer
        refDeflatedArea = dStats.net
        refDeflatedHoleAreas = dStats.holes
        refStandardOuterArea = sStats.outer
        refStandardHoleAreas = sStats.holes
        refStandardArea = sStats.net
        refMaxOuterArea = mStats.outer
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

        let tScale = effectiveTensionScale()

        // Calibrate moles directly against actual coupled reference areas so 3D gas volume == displaced air
        // volume identically at rest (eliminating phantom gas weight across all 7 shapes & custom SVGs).
        let aEmpty = effectiveCoupledArea(outer: refDeflatedOuterArea, holes: refDeflatedHoleAreas)
        cachedEmptyMoles = gas.pEnv * (gas.cV * aEmpty * sqrt(aEmpty)) / gas.rt

        let aStd = effectiveCoupledArea(outer: refStandardOuterArea, holes: refStandardHoleAreas)
        let rStd = sqrt(aStd / Double.pi)
        let tStd = material.tensionAndSlope(lambda: BalloonCalibration.lambdaStd, tensionScale: tScale).tension
        let dpStd = 2.0 * tStd / max(rStd, 1e-4)
        cachedStdMoles = (gas.pEnv + dpStd) * (gas.cV * aStd * sqrt(aStd)) / gas.rt

        // Calibrate max inflation gas so neck inflates fully and the smooth front reaches right to the knot tie
        let aMax = effectiveCoupledArea(outer: refMaxOuterArea, holes: refMaxHoleAreas) * 1.03
        let rMax = sqrt(aMax / Double.pi)
        let lamMaxRef = material.lambdaMax * 0.985
        let tMax = material.tensionAndSlope(lambda: lamMaxRef, tensionScale: tScale).tension
        let dpMax = 2.0 * tMax / max(rMax, 1e-4)
        cachedMaxMoles = (gas.pEnv + dpMax) * (gas.cV * aMax * sqrt(aMax)) / gas.rt
    }

    public func referenceMoles() -> (empty: Double, standard: Double, max: Double) {
        refreshMolesCache()
        return (cachedEmptyMoles, cachedStdMoles, cachedMaxMoles)
    }

    public func setInflationScale(_ linearScale: Double, aroundNode preferredNode: Int? = nil) {
        refreshMolesCache()
        let lamStd = BalloonCalibration.lambdaStd
        let lamMaxTarget = material.lambdaMax * 0.96
        let aEmpty = effectiveCoupledArea(outer: refDeflatedOuterArea, holes: refDeflatedHoleAreas)
        let aStd = effectiveCoupledArea(outer: refStandardOuterArea, holes: refStandardHoleAreas)
        let aMax = effectiveCoupledArea(outer: refMaxOuterArea, holes: refMaxHoleAreas) * 1.03

        let aEq: Double
        if linearScale <= 1.0 {
            aEq = aEmpty * max(0.25, linearScale * linearScale)
        } else if linearScale <= lamStd {
            let u = (linearScale - 1.0) / max(lamStd - 1.0, 1e-6)
            let linA = sqrt(aEmpty) * (1.0 - u) + sqrt(aStd) * u
            aEq = linA * linA
        } else if linearScale <= lamMaxTarget {
            let u = (linearScale - lamStd) / max(lamMaxTarget - lamStd, 1e-6)
            let linA = sqrt(aStd) * (1.0 - u) + sqrt(aMax) * u
            aEq = linA * linA
        } else {
            // Beyond MAX: scale smoothly without artificial clamp; material stretch curve governs equilibrium pressure
            let overRatio = linearScale / max(lamMaxTarget, 1e-6)
            aEq = aMax * overRatio * overRatio
        }
        let vEq = gas.cV * aEq * sqrt(aEq)
        let rEq = sqrt(aEq / Double.pi)
        let evalLam = linearScale >= lamMaxTarget
            ? (material.lambdaMax * 0.985 * (linearScale / max(lamMaxTarget, 1e-6)))
            : linearScale
        let tEq = material.tensionAndSlope(lambda: evalLam, tensionScale: effectiveTensionScale()).tension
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

    /// Exact material-law linear stretch factor (`>= 1.0`) when gas exceeds `cachedMaxMoles`:
    /// solves `(pEnv + 2 * T(lamMaxRef * s) / (rMax * s)) * cV * (aMax * s^2)^(3/2) == m * RT`
    /// purely from `material.tensionAndSlope(lambda:)` — no hard size cap, yet naturally bounded by rubber stiffening!
    public func materialOverMaxLinearScale(forMoles m: Double, refMaxMoles mMaxRef: Double? = nil) -> Double {
        let mMax = max(mMaxRef ?? cachedMaxMoles, 1e-9)
        guard m > mMax else { return 1.0 }
        let tScale = effectiveTensionScale()
        let aMax = effectiveCoupledArea(outer: refMaxOuterArea, holes: refMaxHoleAreas) * 1.03
        let rMax = sqrt(aMax / Double.pi)
        let lamMaxRef = material.lambdaMax * 0.985
        let vMax = gas.cV * aMax * sqrt(aMax)
        // Normalize by `m / mMax` against the actual baseline PV at `s = 1` so centerline node scaling is exact too
        let t0 = material.tensionAndSlope(lambda: lamMaxRef, tensionScale: tScale).tension
        let pvBase = (gas.pEnv + 2.0 * t0 / max(rMax, 1e-4)) * vMax
        let targetPV = pvBase * (m / mMax)

        @inline(__always)
        func pvAt(_ s: Double) -> Double {
            let lam = lamMaxRef * s
            let t = material.tensionAndSlope(lambda: lam, tensionScale: tScale).tension
            let dp = 2.0 * t / max(rMax * s, 1e-4)
            return (gas.pEnv + dp) * (vMax * s * s * s)
        }

        var lo = 1.0
        var hi = 1.12
        while pvAt(hi) < targetPV && hi < 8.0 {
            lo = hi
            hi *= 1.5
        }
        for _ in 0..<14 {
            let mid = 0.5 * (lo + hi)
            if pvAt(mid) < targetPV {
                lo = mid
            } else {
                hi = mid
            }
        }
        return 0.5 * (lo + hi)
    }

    /// Same-material latex stretch ratio (`>= 1.0`) for the inflated neck beyond `front == 1.0`:
    /// Starts at `lamNeck0 = 3.80` (inside the firm rising Mooney-Rivlin regime, well below `lambdaMax = 5.8`)
    /// and solves `T(lamNeck0 * s) == T(lamNeck0) * pressureRatio` directly on `material.tensionAndSlope(lambda:)`.
    /// Both over-MAX gas pressure and deep squeeze pressure feed `pressureRatio`, so the neck expands (longer + wider)
    /// governed by the EXACT SAME latex material curve as the body — smooth at onset with zero artificial ceiling!
    private func materialNeckPostFrontStretchRatio(pressureRatio: Double) -> Double {
        guard pressureRatio > 1.0001 else { return 1.0 }
        let tScale = effectiveTensionScale()
        let lamNeck0 = min(BalloonCalibration.lambdaStd * 0.80, 3.45)
        let t0 = max(material.tensionAndSlope(lambda: lamNeck0, tensionScale: tScale).tension, 1e-3)
        let targetT = t0 * pressureRatio

        var lo = 1.0
        var hi = 1.25
        while material.tensionAndSlope(lambda: lamNeck0 * hi, tensionScale: tScale).tension < targetT && hi < 8.0 {
            lo = hi
            hi *= 1.5
        }
        for _ in 0..<14 {
            let mid = 0.5 * (lo + hi)
            if material.tensionAndSlope(lambda: lamNeck0 * mid, tensionScale: tScale).tension < targetT {
                lo = mid
            } else {
                hi = mid
            }
        }
        return 0.5 * (lo + hi)
    }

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
        let neckLoadKey = Int((neckCompressionLoad * 1000.0).rounded())
        let neckSoftKey = Int((neckSoftness * 10.0).rounded())
        var earFreedomKey = Int((earCompressionLoad * 1000.0).rounded())
        for (ti, tube) in tubes.enumerated() where !tube.isNeck && ti < tubeStretchFreedom.count {
            earFreedomKey = earFreedomKey &* 131 &+ Int((tubeStretchFreedom[ti] * 100.0).rounded())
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
                let fullExtSqueeze = (0.018 + 0.056 * pow(softNorm, 1.05)) * linearSizeScale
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
                    // Scale both axial length and radial width smoothly with the same-material latex stretch!
                    let inflatedLenBase = max(LNeckPhys + fullExtOver, LNeckPhys + fullExtSqueeze)
                    extConsumed += inflatedLenBase * 1.48 * (neckPostStretch - 1.0)
                }
                let Ltot = aNeckTop + consumed + extConsumed + tailRem
                let xFc = Ltot - tailRem
                // Same-material radial expansion (no artificial width cap): widens progressively alongside elongation
                let tubeWidthGrow = 1.0 + 1.05 * (neckPostStretch - 1.0)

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
                            let axScale = 1.0 + 1.18 * localEarExcess
                            let radGrowMax = 0.40 * localEarExcess
                            for (idxV, vi) in tube.allVertices.enumerated() {
                                let aw = idxV < tube.vertexAxialWeight.count ? tube.vertexAxialWeight[idxV] : 1.0
                                guard aw > 1e-4 else { continue }
                                let rel = out[vi] - baseMid
                                let aCoord = simd_dot(rel, ax)
                                let rCoord = simd_dot(rel, pp)
                                // Elongate smoothly along ear axis (vanishes naturally at `aCoord <= 0` root)
                                // and plump radially away from the ear-root cleft so adjacent ears stay smooth & non-crossing.
                                let aNew = aCoord > 0.0 ? (aCoord * (1.0 + (axScale - 1.0) * smEar(aw / 0.20))) : aCoord
                                let rNew = rCoord * (1.0 + radGrowMax * smEar((aw - 0.08) / 0.45))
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
        let effPressLoad = max(neckCompressionLoad, overFillExcess)
        let overFillU = min(1.0, max(0.0, (overFillExcess - 0.15) / 0.35))
        let overFillGate = overFillU * overFillU * (3.0 - 2.0 * overFillU)
        // At normal inflation (`overFillExcess == 0`), neck relaxes smoothly from load > 0.04 (exact build-169 feel);
        // at MAX (`overFillExcess >= 1`), delay axial relaxation to load > 0.35 so the pre-inflated MAX neck stays straight!
        let relaxStart = 0.04 + 0.31 * overFillGate
        let neckRelaxLoad = min(1.0, max(0.0, (neckCompressionLoad - relaxStart) / 0.45))
        let softNormNeck = min(max(neckSoftness, 0.0), 100.0) / 100.0
        let ultraSoftAtten = 1.0 - 0.55 * min(1.0, max(0.0, (softness - 80.0) / 20.0))
        let fittedNeckAxis = SIMD2<Double>(
            cs * unscaledNeckAxis.x - sn * unscaledNeckAxis.y,
            sn * unscaledNeckAxis.x + cs * unscaledNeckAxis.y
        )
        var tubeAxes = [SIMD2<Double>](repeating: .zero, count: tubes.count)
        var tubeAllowAxialRelax = [Bool](repeating: false, count: tubes.count)
        if effPressLoad > 0.04 && !tubes.isEmpty {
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
                    tubeAllowAxialRelax[ti] = neckRelaxLoad > 0.01
                } else if l > 1e-5 {
                    tubeAxes[ti] = raw / l
                    tubeAllowAxialRelax[ti] = tube.isNeck ? (neckRelaxLoad > 0.01) : true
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
            // Anisotropic axial relaxation on pressurized tubes (neck + bunny/rabbit-cookie ears + SVG limbs):
            // - Deeply squeezed tubes relax outward axial pull-back so material-curve stretching governs elongation.
            // - Unblocked pressurized necks keep firm transverse alignment toward the rigid fitted neck axis so
            //   sideways body compression never kinks or bends the unpressed MAX neck into an upward hook!
            let ti = vertexTubeIndex[i]
            if ti >= 0 {
                let aw = vertexTubeAxialWeight[i]
                if aw > 0.02 {
                    let ax = tubeAxes[ti]
                    let dAx = simd_dot(d, ax)
                    if tubes[ti].isNeck && neckSoftness > 0.0 && overFillGate > 0.01
                        && (ti >= tubeTipWallBlocked.count || !tubeTipWallBlocked[ti]) {
                        let dPerp = d - dAx * ax
                        let perpBoost = min(0.84, 0.96 * aw * overFillGate * ultraSoftAtten)
                        d += perpBoost * dPerp
                    }
                    if tubeAllowAxialRelax[ti] && dAx < 0.0 {
                        let lPrev = simd_length(positions[i] - positions[edgePrev[i]]) / max(restEdgeLengths[edgePrev[i]], 1e-6)
                        let lNext = simd_length(positions[edgeNext[i]] - positions[i]) / max(restEdgeLengths[i], 1e-6)
                        let lamLoc = 0.5 * (lPrev + lNext)
                        let locMat = material.tensionAndSlope(lambda: lamLoc, tensionScale: tScale)
                        let locRatio = max(0.0, locMat.slope / max(refMat.slope, 1.0))
                        let matHarden = min(1.0, max(0.0, (locRatio - 1.2) / 14.0))
                        let tubeComp = tubes[ti].isNeck ? (0.35 + 0.65 * softNormNeck) : 0.88
                        let loadFactor = tubes[ti].isNeck ? neckRelaxLoad : min(1.0, effPressLoad * 2.5)
                        let relaxFrac = min(0.88, aw * tubeComp * loadFactor * (1.0 - 0.72 * matHarden))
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
    private func enforceMinimumThroatWidth(walls: [WallObstacleV3] = []) {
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
    private func enforceConvexShoulderFillet(walls: [WallObstacleV3] = []) {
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
    private func enforceKnotProtrusion(walls: [WallObstacleV3] = []) {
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
