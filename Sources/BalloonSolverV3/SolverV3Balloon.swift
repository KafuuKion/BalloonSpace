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

    public internal(set) var linearSizeScale: Double = 1.0

    public var baseMasses: [Double]
    var unscaledBaseMasses: [Double]
    public var masses: [Double]
    public var waterArea: Double = 0.0
    /// Replacement captures the measured 3D volume. Legacy partial fills use the area-based model.
    public var waterVolumeM3: Double? = nil
    /// Derived from the liquid volume and empty gas inventory. A full cavity has no free surface.
    var isPureWater = false
    public var waterDensity: Double = 1000.0
    public var sloshTilt: Double = 0.0
    public var sloshTiltVel: Double = 0.0
    public var sloshWaveAmp: Double = 0.0
    public var lastWaterlineOrigin: SIMD2<Double> = .zero
    public var lastWaterlineNormal: SIMD2<Double> = SIMD2(0, 1)
    public var lastWaterlineWidth: Double = 0.0
    public var lastWaterFillFraction: Double = 0.0
    var prevComVelocity: SIMD2<Double> = .zero
    var hasPrevComVelocity: Bool = false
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
    let exteriorSelfContactBuckets: [[Int]]
    public let hasExteriorSelfContact: Bool
    /// Precomputed per-vertex opposing walls across thin interior gas channels (e.g. `notes` beam/stems, `treble` stems)
    /// to maintain a soft 4 mm minimum ribbon thickness under extreme corner pinches and prevent beam inversion.
    let interiorPinchBuckets: [[Int]]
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
    var dispScratch: [SIMD2<Double>]
    var invMassScratch: [Double]
    var goalOuterArea: Double = 0.0
    var goalHoleAreas: [Double] = []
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
    public var grabForceMultiplier: Double = 1.0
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
    let neckSideSign: [Double]
    let neckBellyJ: Int
    let neckTopJ: Int
    let neckShoulderJ: Int
    let neckAnchorJ: Int
    let unscaledAnchorToShoulderLen: Double
    let unscaledMaxExtraNeckLen: Double
    let neckCoordZ: [Double]
    let unscaledRestNeckRadius: [Double]
    let unscaledBellyRadius: Double
    let unscaledNeckSliceLen: [Double]
    public var neckCompressionLoad: Double = 0.0
    public var isNeckRetracting: Bool = false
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
    let vertexTubeIndex: [Int]
    let vertexTubeAxialWeight: [Double]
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
    var cachedGoalMoles: Double = -1.0
    var cachedGoalScale: Double = -1.0
    var cachedGoalSoftness: Double = -1.0
    var cachedGoalMaterial: LatexMaterialV3? = nil
    var cachedGoalNeckLoadKey: Int = -1
    var cachedGoalNeckSoftnessKey: Int = -1
    var cachedGoalEarFreedomKey: Int = -1

    // Cached rest moles at standard/empty/max for goal progress computation
    var cachedEmptyMoles: Double = 0.0
    var cachedStdMoles: Double = 0.0
    var cachedMaxMoles: Double = 0.0
    var cachedMolesKeyScale: Double = -1.0
    var cachedMolesKeySoftness: Double = -1.0
    var cachedMolesKeyMaterial: LatexMaterialV3? = nil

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

    func recomputeReferenceAreas() {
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

    func refreshMolesCache() {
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
        guard m.isFinite, m > mMax else { return 1.0 }
        let tScale = effectiveTensionScale()
        let aMax = effectiveCoupledArea(outer: refMaxOuterArea, holes: refMaxHoleAreas) * 1.03
        let rMax = sqrt(aMax / Double.pi)
        let lamMaxRef = material.lambdaMax * 0.985
        let vMax = gas.cV * aMax * sqrt(aMax)
        // Normalize by `m / mMax` against the actual baseline PV at `s = 1` so centerline node scaling is exact too
        let t0 = material.tensionAndSlope(lambda: lamMaxRef, tensionScale: tScale).tension
        let pvBase = (gas.pEnv + 2.0 * t0 / max(rMax, 1e-4)) * vMax
        let targetPV = pvBase * (m / mMax)
        guard targetPV.isFinite, targetPV > 0 else { return 1.0 }

        @inline(__always)
        func pvAt(_ s: Double) -> Double {
            let lam = lamMaxRef * s
            let t = material.tensionAndSlope(lambda: lam, tensionScale: tScale).tension
            let dp = 2.0 * t / max(rMax * s, 1e-4)
            return (gas.pEnv + dp) * (vMax * s * s * s)
        }

        var lo = 1.0
        var hi = 1.12
        while pvAt(hi) < targetPV {
            lo = hi
            hi *= 1.5
            guard hi.isFinite else { return 1.0 }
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
    func materialNeckPostFrontStretchRatio(pressureRatio: Double) -> Double {
        guard pressureRatio.isFinite, pressureRatio > 1.0001 else { return 1.0 }
        let tScale = effectiveTensionScale()
        let lamNeck0 = min(BalloonCalibration.lambdaStd * 0.80, 3.45)
        let t0 = max(material.tensionAndSlope(lambda: lamNeck0, tensionScale: tScale).tension, 1e-3)
        let targetT = t0 * pressureRatio
        guard targetT.isFinite else { return 1.0 }

        var lo = 1.0
        var hi = 1.25
        while material.tensionAndSlope(lambda: lamNeck0 * hi, tensionScale: tScale).tension < targetT {
            lo = hi
            hi *= 1.5
            guard hi.isFinite else { return 1.0 }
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

}
