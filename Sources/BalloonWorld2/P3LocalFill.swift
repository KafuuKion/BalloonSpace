import Foundation

// P3-D2a: single-cavity local-fill allocation layer (docs/handoff/v2-single-cavity-local-fill-design-2026-09-24.md,
// sections 2.2 to 2.10, the Q72 note at the top of 2.13, 2.14 and the allocation versions of the section 8 gates).
// Pure allocation helpers. WorldLocalFill owns registration; World invokes allocation under BALLOON_PRODUCT_LOCAL_FILL.
// P3-D2a/P3-D2b describe implementation provenance, not current wiring or release acceptance. Compiled with
// Kernel.swift (Vec2) and P3GasMediumMath.swift (P3LatexLaw).
//
// Units: areas in m^2 (asset units), pressures normalised by P_std (the declared cavity response at lambda_std), fills f in
// [0, 1] on the author tri-state path (0 deflated, 0.5 standard, 1 max), times in s.
//
// Q72 (2026-09-25): the neck (the whole nozzle part before the knot, Q69) is an independent region of the allocation with
// its own opening threshold; its skin rest is the deflated key frame and is almost the normal shape, so at the global
// standard state it still sits on the low branch of its own tub curve. The historical Q71 timing multiplier below
// preserves this experimental law. Timing-only behavior was superseded as a product requirement by the later
// load-response neck-softness decision; this implementation does not establish acceptance of that requirement.

// MARK: - Parameters, settings and red-control variants

public struct P3LFParameters: Sendable {
    /// Pi_max / P_std (2.6) and the trap premium Pi_trap / P_std (2.9).
    public var premiumMax = 0.06
    // Q77 item 23: LF14 on the real notes asset needs 0.30 for all three saturation settings.
    public var trapPremium = 0.30
    /// Premium fade window on the global fill F (2.6): Pi(F) = Pi_max (1 - smoothstep(F; low, high)).
    public var fadeLow = 0.40
    public var fadeHigh = 0.50
    /// Static friction tau0 / P_std (dead zone).
    public var staticFriction = 0.002
    /// Distance rate exponent gamma of r_k = (w_ref / w_k)^gamma (2.4).
    public var gamma = 2.0
    /// h_ref of the convex bound mu_k h_ref max(-W_k'') = convexMargin (2.6).
    public var hRef = 1.0 / 120.0
    public var convexMargin = 0.9
    /// Down-scaling of every mu_k (LF6b uses 0.5 and 0.25; values above 1 break the convex bound, red control R-LF4).
    public var muScale = 1.0
    /// Region radius / local inscribed radius of the clustering (2.2: region diameter about the local width).
    public var coverageFactor = 1.0
    /// Medial candidate ratio: a seed candidate's inscribed radius is at least this fraction of the deepest vertex in its disk.
    public var medialRatio = 0.9
    /// Assignment score d_k(v) - powerWeight R_k (1: distance to the seed's inscribed circle).
    public var powerWeight = 1.0
    /// Reach of the medial test in inscribed radii.
    public var medialReach = 1.0
    /// Bulge merge of leaf regions: neighbour width ratio, interface ratio and depth ratio (2.2 partition clean-up).
    public var bulgeWidthRatio = 1.5
    public var bulgeInterfaceRatio = 0.8
    public var bulgeDepthRatio = 1.0
    /// Partition-of-unity transition half width as a fraction of the local width (2.2).
    public var omegaWidth = 0.5
    /// 2.14 low-branch narrowness gain kappa: G_k = 1 + kappa nu_k below the peak, faded out by the valley.
    public var kappa = 0.5
    /// 2.14 region thickness: beta_k = 1 - betaDepth smoothstep(w_k / w_ref; betaLow, 1).
    public var betaDepth = 0.2
    public var betaLow = 0.5
    /// Q72: neck standard stretch lambda_neck,std relative to its skin rest (the deflated key frame). nil: from the asset
    /// geometry sqrt(A_neck(0.5) / A_neck(0)). The current SSF-Q67 assets give 2.087 (Q57 sigma_neck), which lies on the
    /// descending branch; until the Q72 neck assets land the gates register them with the Q72 value (see README).
    public var neckStandardStretch: Double? = nil
    /// Standard-return offset Pi_ret / P_std for regions still closed near the standard fill (P3-D2a addition).
    public var returnOffset = 0.04
    /// Pin lambda_k(0) = 1 for every body region (skin rest = deflated key frame).
    public var anchorRest = true
    /// Front gating margin Pi_gate / P_std (P3-D2a addition), applied only where the intermediate's peak is higher.
    public var gateMargin = 0.01
    /// Diagnostic body-front transfer cost per unopened region crossed along the region adjacency graph.
    public var bodyFrontStep = 0.08
    /// Diagnostic relay: count measured geometric fill of an intermediate body region as traversal progress.
    public var bodyProgressLow = 0.10
    public var bodyProgressHigh = 0.45
    /// Diagnostic relay: unopened narrow conduit becomes traversable as its wider neighbouring bulb fills.
    public var bodyConduitWidthRatio = 0.90
    /// Diagnostic relay: a body target follows the nearest comparable-width bulb up to two graph edges upstream.
    public var bodyBulbWidthRatio = 0.70
    /// Only a distal large bulb reuses the inlet barrier; smaller connectors keep their original gate.
    public var bodyRelayDistalFraction = 0.70
    public var bodyRelayBulbWidthFraction = 0.80
    /// Diagnostic pressure transferred to a lagging distal bulb after the preceding bulb has opened.
    public var bodyDistalCredit = 0.20
    public var bodyTargetReleaseLow = 0.45
    public var bodyTargetReleaseHigh = 0.60
    /// Diagnostic fraction of trap premium removed after gas reaches a distal bulb through a narrow connector.
    public var bodyTerminalTrapRelief = 0.20
    /// R-LF3: eta of the narrow-part resistance written into the region pressure law.
    public var narrowLawEta = 0.3
    /// Source-region weight w* (review A1, A9): a region with source weight w_j(s) counts as a source region with strength
    /// s_j = min(1, w_j / w*) (continuous in the cursor). With w* = 0.5 a region holding at least half the source weight is a
    /// full source region: it is never an intermediate of the front gating and it and its neighbours get B_k = 1 (2.9).
    public var sourceRegionWeight = 0.5
    public init() {}
}

public enum P3LFSaturation: String, Sendable, CaseIterable {
    /// Same normalised tub curve for every body region; the neck aligned at its standard state (whole-curve factor).
    case baseline
    /// 2.14 low-branch narrowness kappa (design 3): the low branch of narrow regions is raised, faded out by the valley.
    case kappa
    /// 2.14 region thickness beta_k: wide regions thinner (beta_k < 1), standard re-anchored by beta_k P(lambda_k,std) = 1.
    case beta
    /// 2.14 comparison: apply the kappa low-branch gain and beta_k whole-curve scale to the same body-region law.
    case combined
}

public struct P3LFSetting: Sendable {
    public var saturation: P3LFSaturation
    /// Legacy experimental Q71 timing multiplier m (1 = default), not the current product softness contract.
    /// kappa route: multiplies the neck opening threshold (its low-branch
    /// factor); baseline and beta route: multiplies the neck beta (its whole-curve factor). m < 1 opens the neck earlier.
    public var neckMultiplier: Double
    public init(_ saturation: P3LFSaturation, neckMultiplier: Double = 1.0) {
        self.saturation = saturation
        self.neckMultiplier = neckMultiplier
    }
}

/// Legacy experimental Q71 timing hook; describes this implementation, not the current load-response softness contract.
/// One slider per balloon; this historical timing-only law leaves max unchanged.
public enum P3NeckSoftness {
    /// Slider value s in [0, 100], default 50. A smooth, monotone local correction around s=40 gives m(40)=0.65 on the
    /// Q74 chain rather than the old single-neck value 0.398; m(5)=0.01585, m(50)=1 and m(75)=10 remain effectively
    /// unchanged. This helper returns m=1 at global softness 0; WorldLocalFill applies it to registered experimental bodies.
    public static func timingMultiplier(slider: Double, globalSoftness: Double = 50) -> Double {
        if globalSoftness <= 0 { return 1.0 }
        let s = min(max(slider, 0), 100)
        let t = s - 50.0
        let correction = -0.02129133566428556 * t * exp(-pow((s - 40.0) / 8.0, 2.0))
        return pow(10.0, t / 25.0 + correction)
    }
}

/// Red-control switches (design section 8). Default: all off (the design).
public struct P3LFVariant: Sendable {
    public var noFade = false                // R-LF1
    public var unsaturatedPremium = false    // R-LF2
    public var narrowResistanceInLaw = false // R-LF3
    public var muOverBound = 1.0             // R-LF4 (> 1/0.9 breaks convexity)
    public var scalarMu = false              // R-LF4b
    public var noSubsteps = false            // R-LF4c
    public var noDelta = false               // R-LF5
    public var allowOpenOnDeflate = false    // R-LF6
    public var centerDistance = false        // R-LF7
    public var noTrap = false                // R-LF8
    public var binaryTrap = false            // R-LF8b
    public var hashOrder = false             // R-LF11
    public var uniformViaSolve = false       // R-LF12
    public var noGate = false                // P3-D2a front gating off (kappa and beta as literally specified)
    public var noReturn = false              // P3-D2a standard-return offset off
    public var kappaNoFade = false           // kappa gain without the fade (as literally specified)
    public var freezeNeck = false            // LF2 only: the neck region held at its start fill
    public var rawSourceWeights = false      // review A1/A9 diagnostic: gating and trap use the raw w_j(s) (first version)
    public var kappaNeckLowBranch = false    // review A4 diagnostic: kappa neck hook of the first version (factor on the low branch)
    public var kappaNeckCompensation = false // Q71 diagnostic: postpone the softened neck while kappa raises body peak pressure
    public var neckTransitFrontGate = false // P3-D2a diagnostic: neck as source conduit, not a closed-body front barrier
    public var kappaCursorFrontMargin = false // P3-D2a diagnostic: strengthen the front margin for kappa cursor injection
    public var stackedBodyFrontGate = false // P3-D2a diagnostic: neck and body bottlenecks are serial, not one max
    public var bodySequentialFront = false // P3-D2a diagnostic: explicit transfer through unopened body regions
    public var bodyProgressRelay = false // P3-D2a diagnostic: reduce traversal cost as intermediate body regions fill
    public var bodyConduitRelay = false // P3-D2a diagnostic: narrow passage follows an opened wider adjacent region
    public var bodyBulbRelay = false // P3-D2a diagnostic: target cost follows measured upstream bulb progress
    public var bodyPaidNeckRelay = false // P3-D2a diagnostic: paid inlet neck barrier is relayed along opened body bulbs
    public var bodyDistalPressureRelay = false // P3-D2a diagnostic: upstream bulb gives a lagging terminal bulb pressure credit
    public var bodyTerminalTrapRelay = false // P3-D2a diagnostic: gas passage through a narrow connector reduces distal trap
    public var q82ConservativeTransport = false // Q82 diagnostic: replace inflation substeps with conservative graph transport
    public var q82TimeScaledTransport = false // Q82 diagnostic: scale graph conductance with physical substep duration
    public var q82ReferenceSlitScale = 1.0 // Q82 diagnostic: compare uncalibrated lumen conductance without changing the default
    public var q82MaterialOmegaWidth: Double? = nil // Q82 diagnostic: narrow only the material reference, preserving source weights
    public var neckNoReanchor = false        // review A2 diagnostic: Q71 m on the whole neck curve without re-anchoring lambda_std
    public var noVentHold = false            // review A6 red control: rest after venting without the no-open bound
    public init() {}
}

// MARK: - Small numerics

@inline(__always) func lfSmoothstep(_ x: Double, _ a: Double, _ b: Double) -> Double {
    if b <= a { return x >= b ? 1.0 : 0.0 }
    let t = min(max((x - a) / (b - a), 0.0), 1.0)
    return t * t * (3.0 - 2.0 * t)
}

@inline(__always) func lfSmoothstepDerivative(_ x: Double, _ a: Double, _ b: Double) -> Double {
    if b <= a { return 0.0 }
    let t = (x - a) / (b - a)
    if t <= 0 || t >= 1 { return 0.0 }
    return 6.0 * t * (1.0 - t) / (b - a)
}

/// Binary min-heap on (key, index) with ties broken by index (deterministic Dijkstra).
struct LFHeap {
    private var keys: [Double] = []
    private var ids: [Int] = []
    var isEmpty: Bool { keys.isEmpty }
    @inline(__always) private func less(_ a: Int, _ b: Int) -> Bool {
        keys[a] < keys[b] || (keys[a] == keys[b] && ids[a] < ids[b])
    }
    mutating func push(_ key: Double, _ id: Int) {
        keys.append(key); ids.append(id)
        var c = keys.count - 1
        while c > 0 {
            let p = (c - 1) / 2
            if less(c, p) { keys.swapAt(c, p); ids.swapAt(c, p); c = p } else { break }
        }
    }
    mutating func pop() -> (Double, Int) {
        let top = (keys[0], ids[0])
        let lastK = keys.removeLast(), lastI = ids.removeLast()
        if !keys.isEmpty {
            keys[0] = lastK; ids[0] = lastI
            var p = 0
            while true {
                let l = 2 * p + 1, r = l + 1
                var m = p
                if l < keys.count && less(l, m) { m = l }
                if r < keys.count && less(r, m) { m = r }
                if m == p { break }
                keys.swapAt(p, m); ids.swapAt(p, m); p = m
            }
        }
        return top
    }
}

/// Multi-source Dijkstra on an undirected weighted graph; `cost(u, v, len)` is the edge cost.
func lfDijkstra(adjacency: [[(Int, Double)]], sources: [Int], limit: Double = .infinity,
                cost: (Int, Int, Double) -> Double) -> [Double] {
    var dist = [Double](repeating: .infinity, count: adjacency.count)
    var heap = LFHeap()
    for s in sources.sorted() { dist[s] = 0; heap.push(0, s) }
    while !heap.isEmpty {
        let (d, u) = heap.pop()
        if d > dist[u] { continue }
        if d > limit { break }
        for (v, len) in adjacency[u] {
            let nd = d + cost(u, v, len)
            if nd < dist[v] { dist[v] = nd; heap.push(nd, v) }
        }
    }
    return dist
}

/// Includes points on the boundary, so the authored waist edge vertices keep the same chain membership as its interior.
func lfInsidePolygon(_ point: Vec2, _ polygon: [Vec2]) -> Bool {
    guard polygon.count >= 3 else { return false }
    var inside = false
    for i in polygon.indices {
        let a = polygon[i], b = polygon[(i + 1) % polygon.count]
        let ab = b - a, ap = point - a
        if abs(Vec2.cross(ab, ap)) <= 1e-10 && Vec2.dot(ap, ab) >= -1e-10 && Vec2.dot(ap, ab) <= ab.lengthSquared + 1e-10 {
            return true
        }
        if (a.y > point.y) != (b.y > point.y) {
            let x = a.x + (point.y - a.y) * (b.x - a.x) / (b.y - a.y)
            if point.x < x { inside.toggle() }
        }
    }
    return inside
}

// MARK: - Tub law (2.5)

/// Normalised declared cavity response P(lambda) = (T(lambda)/lambda) / (T(lambda_std)/lambda_std) of P3-M (1.x
/// LatexLaw.calibrated, 2D Laplace T/lambda), with its peak, valley and the C-branch return to the peak pressure.
public struct P3LFTub: Sendable {
    public let law: P3LatexLaw
    public let lambdaStd: Double
    public let rawStd: Double
    public let lambdaPeak: Double
    public let lambdaValley: Double
    public let lambdaCBack: Double
    public var pressurePeak: Double { pressure(lambdaPeak) }
    public var pressureValley: Double { pressure(lambdaValley) }

    public init(law: P3LatexLaw = .calibrated, lambdaStd: Double) {
        self.law = law
        self.lambdaStd = lambdaStd
        rawStd = law.tension(lambdaStd) / lambdaStd
        func raw(_ l: Double) -> Double { l <= 1 ? 0 : law.tension(l) / l }
        func draw(_ l: Double) -> Double { l <= 1 ? 0 : (l * law.tensionDerivative(l) - law.tension(l)) / (l * l) }
        func root(_ a: Double, _ b: Double) -> Double {
            var lo = a, hi = b
            let sLo = draw(lo)
            for _ in 0..<200 {
                let mid = 0.5 * (lo + hi)
                if mid <= lo || mid >= hi { break }
                if (draw(mid) > 0) == (sLo > 0) { lo = mid } else { hi = mid }
            }
            return 0.5 * (lo + hi)
        }
        lambdaPeak = root(1.05, 2.2)
        lambdaValley = root(2.2, 4.0)
        let pk = raw(lambdaPeak)
        var lo = lambdaValley, hi = law.clampLambda
        for _ in 0..<200 {
            let mid = 0.5 * (lo + hi)
            if mid <= lo || mid >= hi { break }
            if raw(mid) < pk { lo = mid } else { hi = mid }
        }
        lambdaCBack = 0.5 * (lo + hi)
    }

    @inline(__always) public func pressure(_ lambda: Double) -> Double {
        lambda <= 1 ? 0 : law.tension(lambda) / lambda / rawStd
    }

    @inline(__always) public func pressureDerivative(_ lambda: Double) -> Double {
        lambda <= 1 ? 0 : (lambda * law.tensionDerivative(lambda) - law.tension(lambda)) / (lambda * lambda) / rawStd
    }

    /// lambda on the low branch (1 to the peak) where P = p; p at or above the peak pressure gives the peak.
    public func lowBranchLambda(pressure p: Double) -> Double {
        if p >= pressure(lambdaPeak) { return lambdaPeak }
        var lo = 1.0, hi = lambdaPeak
        for _ in 0..<200 {
            let mid = 0.5 * (lo + hi)
            if mid <= lo || mid >= hi { break }
            if pressure(mid) < p { lo = mid } else { hi = mid }
        }
        return 0.5 * (lo + hi)
    }

    /// lambda on the C branch (above the valley) where P = p; nil when p is below the valley pressure or above the clamp.
    public func cBranchLambda(pressure p: Double) -> Double? {
        if p < pressure(lambdaValley) || p > pressure(law.clampLambda) { return nil }
        var lo = lambdaValley, hi = law.clampLambda
        for _ in 0..<200 {
            let mid = 0.5 * (lo + hi)
            if mid <= lo || mid >= hi { break }
            if pressure(mid) < p { lo = mid } else { hi = mid }
        }
        return 0.5 * (lo + hi)
    }
}

// MARK: - Area tables on triangle sets

/// Signed area of a triangle set along the author raw key-frame path (positions linear D->N on [0, 0.5), N->M on
/// [0.5, 1]): a quadratic in the local parameter on each half, like P3KeyframeAreaCurve but for triangles.
public struct P3LFAreaCurve: Sendable {
    public let pieces: [(Double, Double, Double)]

    public init(triangles: [[Int]], deflated: [Vec2], normal: [Vec2], max: [Vec2]) {
        func coefficients(_ from: [Vec2], _ to: [Vec2]) -> (Double, Double, Double) {
            var c0 = 0.0, c1 = 0.0, c2 = 0.0
            for t in triangles {
                let a0 = from[t[0]], b0 = from[t[1]], d0 = from[t[2]]
                let da = to[t[0]] - a0, db = to[t[1]] - b0, dd = to[t[2]] - d0
                let e1 = b0 - a0, e2 = d0 - a0, g1 = db - da, g2 = dd - da
                c0 += 0.5 * Vec2.cross(e1, e2)
                c1 += 0.5 * (Vec2.cross(e1, g2) + Vec2.cross(g1, e2))
                c2 += 0.5 * Vec2.cross(g1, g2)
            }
            return (c0, c1, c2)
        }
        pieces = [coefficients(deflated, normal), coefficients(normal, max)]
    }

    public init(sum curves: [P3LFAreaCurve]) {
        var p0 = (0.0, 0.0, 0.0), p1 = (0.0, 0.0, 0.0)
        for c in curves {
            p0 = (p0.0 + c.pieces[0].0, p0.1 + c.pieces[0].1, p0.2 + c.pieces[0].2)
            p1 = (p1.0 + c.pieces[1].0, p1.1 + c.pieces[1].1, p1.2 + c.pieces[1].2)
        }
        pieces = [p0, p1]
    }

    @inline(__always) func local(_ fill: Double) -> (Int, Double) {
        let f = min(max(fill, 0.0), 1.0)
        return f < 0.5 ? (0, f / 0.5) : (1, (f - 0.5) / 0.5)
    }

    @inline(__always) public func area(at fill: Double) -> Double {
        let (p, t) = local(fill)
        let c = pieces[p]
        return c.0 + t * (c.1 + t * c.2)
    }

    /// dA/df (right derivative at 0.5).
    @inline(__always) public func derivative(at fill: Double) -> Double {
        let (p, t) = local(fill)
        let c = pieces[p]
        return 2.0 * (c.1 + 2.0 * t * c.2)
    }

    /// Inverse on a strictly increasing table: the f in [0, 1] with A(f) = a (clamped).
    public func fill(forArea a: Double) -> Double {
        if a <= area(at: 0) { return 0 }
        if a >= area(at: 1) { return 1 }
        let p = a < area(at: 0.5) ? 0 : 1
        let c = pieces[p]
        var lo = 0.0, hi = 1.0
        var t = 0.5
        // Newton with bisection safeguard on c0 + c1 t + c2 t^2 = a
        for _ in 0..<100 {
            let g = c.0 + t * (c.1 + t * c.2) - a
            if g < 0 { lo = t } else { hi = t }
            let dg = c.1 + 2 * c.2 * t
            var tn = dg > 0 ? t - g / dg : 0.5 * (lo + hi)
            if !(tn > lo && tn < hi) { tn = 0.5 * (lo + hi) }
            if tn == t || hi - lo <= 1e-17 { break }
            t = tn
        }
        return 0.5 * Double(p) + 0.5 * t
    }

    /// Strictly increasing on both pieces (LF0): the derivative is positive at the piece ends (quadratics are monotone
    /// between two positive end slopes).
    public var isStrictlyIncreasing: Bool {
        pieces.allSatisfy { c in c.1 > 0 && c.1 + 2 * c.2 > 0 }
    }
}

// MARK: - Mesh input

public struct P3LFNeckFrame: Sendable {
    public var origin: Vec2
    public var axis: Vec2
    public var junction: Double      // u_J: the neck is u >= u_J (u = (x - O) . axis on the normal frame)
    public var knotRamp: Double      // u_r
    public var neckVertices: [Int]   // boundary vertices of the SSF neck frame
    /// Q74 chain assets: lower axial end and closed polygon formed by the two authored waist sides.
    public var waistEnd: Double?
    public var waistPolygon: [Int]
    public init(origin: Vec2, axis: Vec2, junction: Double, knotRamp: Double, neckVertices: [Int],
                waistEnd: Double? = nil, waistPolygon: [Int] = []) {
        self.origin = origin; self.axis = axis; self.junction = junction; self.knotRamp = knotRamp
        self.neckVertices = neckVertices; self.waistEnd = waistEnd; self.waistPolygon = waistPolygon
    }
}

/// Registration input: every material vertex (boundary then mean-value interior points) on the three key frames plus
/// M_SSF = max - maxNeckDisplacement (interior points by the same weights), the material triangles, the boundary loops.
public struct P3LFMesh: Sendable {
    public var shape: String
    public var boundaryCount: Int
    public var deflated: [Vec2]
    public var normal: [Vec2]
    public var max: [Vec2]
    public var maxStretch: [Vec2]
    public var triangles: [[Int]]
    public var loops: [[Int]]
    public var lips: (Int, Int)
    public var knot: (Int, Int)
    public var nozzleVertices: [Int]
    public var neckFrame: P3LFNeckFrame?
    public var lambdaStd: Double
    public var lambdaRef: Double
    public var vertexCount: Int { normal.count }
    public init(shape: String, boundaryCount: Int, deflated: [Vec2], normal: [Vec2], max: [Vec2], maxStretch: [Vec2],
                triangles: [[Int]], loops: [[Int]], lips: (Int, Int), knot: (Int, Int), nozzleVertices: [Int],
                neckFrame: P3LFNeckFrame?, lambdaStd: Double, lambdaRef: Double) {
        self.shape = shape; self.boundaryCount = boundaryCount; self.deflated = deflated; self.normal = normal; self.max = max
        self.maxStretch = maxStretch; self.loops = loops; self.lips = lips; self.knot = knot
        self.nozzleVertices = nozzleVertices; self.neckFrame = neckFrame; self.lambdaStd = lambdaStd; self.lambdaRef = lambdaRef
        // orient every triangle counter-clockwise on the normal frame
        self.triangles = triangles.map { t in
            let a = Vec2.cross(normal[t[1]] - normal[t[0]], normal[t[2]] - normal[t[0]])
            return a >= 0 ? t : [t[0], t[2], t[1]]
        }
    }

    @inline(__always) public func rawPosition(_ i: Int, fill: Double) -> Vec2 {
        let f = min(Swift.max(fill, 0.0), 1.0)
        if f <= 0.5 { return deflated[i] + (normal[i] - deflated[i]) * (f / 0.5) }
        return normal[i] + (max[i] - normal[i]) * ((f - 0.5) / 0.5)
    }
}

public enum P3LFError: Error, CustomStringConvertible {
    case invalid(String)
    public var description: String { switch self { case let .invalid(s): return s } }
}

// MARK: - Partition (2.2, setting independent)

public struct P3LFPartition: Sendable {
    public let mesh: P3LFMesh
    /// Euclidean distance of every material vertex to the boundary on the normal frame (inscribed radius field).
    public let inscribed: [Double]
    public let labels: [Int]
    public let regionCount: Int
    public let isNeck: [Bool]
    public let isWaist: [Bool]
    public let neckRegion: Int?
    public var neckRegions: [Int] { isNeck.indices.filter { isNeck[$0] } }
    public var waistRegions: [Int] { isWaist.indices.filter { isWaist[$0] } }
    public let neckRule: String
    public let seeds: [Int]
    public let regionVertices: [[Int]]
    public let regionTriangles: [[Int]]
    /// omega_ik sparse (region, weight), sum 1, region ascending.
    public let omega: [[(Int, Double)]]
    public let adjacency: [[Int]]
    /// Neck width w_neck of each adjacency (a < b).
    public let interfaceWidth: [String: Double]
    public let widthStd: [Double]
    public let centroid: [Vec2]
    public let vertexGraph: [[(Int, Double)]]
    public let triangleRegion: [Int]
    public let vertexTriangles: [[Int]]

    public static func make(mesh: P3LFMesh, parameters: P3LFParameters = P3LFParameters()) throws -> P3LFPartition {
        let n = mesh.vertexCount
        let X = mesh.normal
        // vertex graph from triangle edges (lengths on the normal frame)
        var edgeSet = Set<Int>()
        var graph = [[(Int, Double)]](repeating: [], count: n)
        var vertexTriangles = [[Int]](repeating: [], count: n)
        for (ti, t) in mesh.triangles.enumerated() {
            for k in 0..<3 {
                vertexTriangles[t[k]].append(ti)
                let a = t[k], b = t[(k + 1) % 3]
                let key = Swift.min(a, b) * n + Swift.max(a, b)
                if edgeSet.insert(key).inserted {
                    let len = (X[a] - X[b]).length
                    graph[a].append((b, len)); graph[b].append((a, len))
                }
            }
        }
        for i in 0..<n { graph[i].sort { $0.0 < $1.0 } }
        // inscribed radius: distance to the boundary segments
        var segments: [(Vec2, Vec2)] = []
        for loop in mesh.loops {
            for k in 0..<loop.count { segments.append((X[loop[k]], X[loop[(k + 1) % loop.count]])) }
        }
        var inscribed = [Double](repeating: 0, count: n)
        for i in mesh.boundaryCount..<n {
            var best = Double.infinity
            for (a, b) in segments {
                let ab = b - a
                let t = Swift.min(Swift.max(Vec2.dot(X[i] - a, ab) / ab.lengthSquared, 0), 1)
                best = Swift.min(best, (X[i] - (a + ab * t)).length)
            }
            inscribed[i] = best
        }
        // neck (Q72): SSF neck frame u >= u_J within the lateral extent of the SSF neck vertices; fallback: nozzle vertices
        var neck = [Bool](repeating: false, count: n)
        var neckRule = ""
        if let fr = mesh.neckFrame {
            let perp = fr.axis.perpendicularCCW
            var wMax = 0.0
            for b in fr.neckVertices { wMax = Swift.max(wMax, abs(Vec2.dot(X[b] - fr.origin, perp))) }
            for i in 0..<n {
                let r = X[i] - fr.origin
                if Vec2.dot(r, fr.axis) >= fr.junction && abs(Vec2.dot(r, perp)) <= wMax * (1 + 1e-9) { neck[i] = true }
            }
            for b in mesh.nozzleVertices { neck[b] = true }
            neckRule = "SSF neck frame: u >= u_J (\(String(format: "%.4f", fr.junction)) m) and |w| <= max |w| of the SSF neck vertices"
        } else {
            for b in mesh.nozzleVertices { neck[b] = true }
            neckRule = "fallback: asset nozzle vertices only (no SSF neck frame)"
        }
        // The Q74 sidecar supplies the waist polygon and its axial end. Without both, retain the legacy single-neck
        // partition for older SSF-Q67 assets. Both authored parts are split along the nozzle axis into connected bands.
        var waist = [Bool](repeating: false, count: n)
        var waistEnd: Double? = nil
        if let fr = mesh.neckFrame, let end = fr.waistEnd, end < fr.junction, fr.waistPolygon.count >= 3,
           fr.waistPolygon.allSatisfy({ mesh.boundaryCount > $0 && $0 >= 0 }) {
            let polygon = fr.waistPolygon.map { X[$0] }
            for i in 0..<n where !neck[i] && lfInsidePolygon(X[i], polygon) { waist[i] = true }
            waistEnd = end
        }
        let reserved = (0..<n).map { neck[$0] || waist[$0] }
        let bodyVertices = (0..<n).filter { !reserved[$0] }
        // body clustering: greedy seeds at the deepest uncovered vertex, coverage radius c * inscribed radius
        var covered = [Bool](repeating: false, count: n)
        for i in 0..<n where reserved[i] { covered[i] = true }
        func bodyLen(_ u: Int, _ v: Int, _ len: Double) -> Double { (reserved[u] || reserved[v]) ? .infinity : len }
        // medial candidates: vertices whose inscribed radius is near maximal inside their own inscribed disk (the medial
        // ridge); rim vertices, whose disk always contains a deeper vertex, never seed a region
        let candidates = bodyVertices.filter { v in
            guard inscribed[v] > 0 else { return false }
            let reach = parameters.medialReach * inscribed[v]
            let d = lfDijkstra(adjacency: graph, sources: [v], limit: reach, cost: bodyLen)
            var deepest = 0.0
            for i in bodyVertices where d[i] <= reach { deepest = Swift.max(deepest, inscribed[i]) }
            return inscribed[v] >= parameters.medialRatio * deepest
        }.sorted {
            inscribed[$0] > inscribed[$1] || (inscribed[$0] == inscribed[$1] && $0 < $1)
        }
        var seeds: [Int] = []
        var radius: [Double] = []
        func bodyCost(_ u: Int, _ v: Int, _ len: Double) -> Double { (reserved[u] || reserved[v]) ? .infinity : len }
        // a seed suppresses the candidates whose inscribed circle overlaps its own: d(s, v) <= c (R_s + R_v); along a ridge of
        // constant width the seeds are then about one local width apart (2.2: region diameter about the local width)
        for c in candidates where !covered[c] {
            seeds.append(c)
            radius.append(inscribed[c])
            let limit = parameters.coverageFactor * 2 * inscribed[c]
            let d = lfDijkstra(adjacency: graph, sources: [c], limit: limit, cost: bodyCost)
            for i in candidates where d[i] <= parameters.coverageFactor * (inscribed[c] + inscribed[i]) { covered[i] = true }
        }
        guard !seeds.isEmpty else { throw P3LFError.invalid("\(mesh.shape): no body seed") }
        // power-type geodesic assignment: label = argmin d_k(v) - R_k (distance to the seed's inscribed circle), ties by
        // lower region index; a wide region claims its whole inscribed disk and the cut falls at the narrow part
        var labels = [Int](repeating: -1, count: n)
        var bestScore = [Double](repeating: .infinity, count: n)
        for (k, s) in seeds.enumerated() {
            let d = lfDijkstra(adjacency: graph, sources: [s], cost: bodyCost)
            for i in bodyVertices {
                let sc = d[i] - parameters.powerWeight * radius[k]
                if sc < bestScore[i] { bestScore[i] = sc; labels[i] = k }
            }
        }
        // connectivity: keep the component of the seed, give stray components to the neighbour with most edges
        var changed = true
        var guardCount = 0
        while changed && guardCount < 20 {
            changed = false
            guardCount += 1
            for k in 0..<seeds.count {
                var comp = [Int](repeating: -1, count: n)
                var ncomp = 0
                for v in bodyVertices where labels[v] == k && comp[v] < 0 {
                    var stack = [v]; comp[v] = ncomp
                    while let u = stack.popLast() {
                        for (w, _) in graph[u] where labels[w] == k && comp[w] < 0 { comp[w] = ncomp; stack.append(w) }
                    }
                    ncomp += 1
                }
                if ncomp <= 1 { continue }
                let keep = comp[seeds[k]]
                for v in bodyVertices where labels[v] == k && comp[v] != keep {
                    var votes = [Int: Int]()
                    for (w, _) in graph[v] where labels[w] >= 0 && labels[w] != k { votes[labels[w], default: 0] += 1 }
                    if let best = votes.sorted(by: { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }).first {
                        labels[v] = best.key; changed = true
                    }
                }
            }
        }
        // bulge merge: a leaf region (one body neighbour j) that is much narrower than j, joins it through an interface as wide
        // as itself and is not deeper than its own width is a bulge of j (a boundary bump on a medial branch), not a lobe
        for _ in 0..<50 {
            let present = Array(Set(bodyVertices.map { labels[$0] })).sorted()
            var width = [Int: Double](), nbrs = [Int: Set<Int>](), iface = [String: Double]()
            for v in bodyVertices { width[labels[v]] = Swift.max(width[labels[v]] ?? 0, 2 * inscribed[v]) }
            for u in bodyVertices {
                for (v, _) in graph[u] where !reserved[v] && labels[v] != labels[u] {
                    nbrs[labels[u], default: []].insert(labels[v])
                    let key = "\(labels[u])-\(labels[v])"
                    iface[key] = Swift.max(iface[key] ?? 0, 2 * Swift.max(inscribed[u], inscribed[v]))
                }
            }
            var merged = false
            for k in present {
                guard let nb = nbrs[k], nb.count == 1, let j = nb.first, let wk = width[k], wk > 0, let wj = width[j] else { continue }
                guard wj >= parameters.bulgeWidthRatio * wk, (iface["\(k)-\(j)"] ?? 0) >= parameters.bulgeInterfaceRatio * wk else { continue }
                let members = bodyVertices.filter { labels[$0] == k }
                let border = members.filter { u in graph[u].contains { !reserved[$0.0] && labels[$0.0] == j } }
                let d = lfDijkstra(adjacency: graph, sources: border, cost: { a, b, len in labels[a] == k && labels[b] == k ? len : .infinity })
                let depth = members.map { d[$0] }.max() ?? 0
                if depth <= parameters.bulgeDepthRatio * wk {
                    for v in members { labels[v] = j }
                    merged = true
                    break
                }
            }
            if !merged { break }
        }
        // regions whose vertices own no triangle (majority rule) are merged into the neighbour with most edges
        for _ in 0..<50 {
            var owns = Set<Int>()
            for t in mesh.triangles {
                let l = t.map { reserved[$0] ? -2 : labels[$0] }
                if l[0] == l[1] || l[0] == l[2] { owns.insert(l[0]) } else if l[1] == l[2] { owns.insert(l[1]) } else {
                    let order = t.sorted { inscribed[$0] > inscribed[$1] || (inscribed[$0] == inscribed[$1] && $0 < $1) }
                    owns.insert(reserved[order[0]] ? -2 : labels[order[0]])
                }
            }
            let present = Set(bodyVertices.map { labels[$0] })
            guard let empty = present.sorted().first(where: { !owns.contains($0) }) else { break }
            for v in bodyVertices where labels[v] == empty {
                var votes = [Int: Int]()
                for (w, _) in graph[v] where !reserved[w] && labels[w] != empty { votes[labels[w], default: 0] += 1 }
                if let best = votes.sorted(by: { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }).first {
                    labels[v] = best.key
                }
            }
        }
        // Drop empty body regions, then append the waist from body to neck and the neck from root to lips.
        let used = Set(bodyVertices.map { labels[$0] })
        var remap = [Int](repeating: -1, count: seeds.count)
        var newSeeds: [Int] = []
        for k in 0..<seeds.count where used.contains(k) { remap[k] = newSeeds.count; newSeeds.append(seeds[k]) }
        for i in bodyVertices { labels[i] = remap[labels[i]] }
        var regionCount = newSeeds.count
        var isWaist = [Bool](repeating: false, count: regionCount)
        var isNeck = [Bool](repeating: false, count: regionCount)
        func appendChain(_ vertices: [Int], bands: Int, start: Double, end: Double, neckPart: Bool) {
            guard !vertices.isEmpty else { return }
            let fr = mesh.neckFrame!
            var cells = [[Int]](repeating: [], count: bands)
            for v in vertices {
                let u = Vec2.dot(X[v] - fr.origin, fr.axis)
                let t = (u - start) / (end - start)
                let bin = Swift.min(bands - 1, Swift.max(0, Int(floor(t * Double(bands)))))
                cells[bin].append(v)
            }
            for cell in cells where !cell.isEmpty {
                for v in cell { labels[v] = regionCount }
                newSeeds.append(cell.max { inscribed[$0] < inscribed[$1] || (inscribed[$0] == inscribed[$1] && $0 > $1) }!)
                isWaist.append(!neckPart); isNeck.append(neckPart)
                regionCount += 1
            }
        }
        if let fr = mesh.neckFrame, let end = waistEnd {
            let span = fr.junction - end
            let halfNeckWidth = Swift.max(1e-4, (fr.neckVertices.map { abs(Vec2.dot(X[$0] - fr.origin, fr.axis.perpendicularCCW)) }.max() ?? 0) * 2)
            let bands = Swift.min(8, Swift.max(2, Int(ceil(span / halfNeckWidth))))
            appendChain((0..<n).filter { waist[$0] }, bands: bands, start: end, end: fr.junction, neckPart: false)
        }
        let neckVertices = (0..<n).filter { neck[$0] }
        if let fr = mesh.neckFrame, waistEnd != nil, !neckVertices.isEmpty {
            let tip = Swift.max(fr.junction + 1e-6, neckVertices.map { Vec2.dot(X[$0] - fr.origin, fr.axis) }.max()!)
            let width = Swift.max(1e-4, (fr.neckVertices.map { abs(Vec2.dot(X[$0] - fr.origin, fr.axis.perpendicularCCW)) }.max() ?? 0) * 2)
            let bands = Swift.min(8, Swift.max(2, Int(ceil((tip - fr.junction) / (0.5 * width)))))
            appendChain(neckVertices, bands: bands, start: fr.junction, end: tip, neckPart: true)
            neckRule += "; Q74 chain: waist \(isWaist.filter { $0 }.count) bands, neck \(isNeck.filter { $0 }.count) bands"
        } else if !neckVertices.isEmpty {
            for v in neckVertices { labels[v] = regionCount }
            newSeeds.append(neckVertices.max { inscribed[$0] < inscribed[$1] || (inscribed[$0] == inscribed[$1] && $0 > $1) }!)
            isWaist.append(false); isNeck.append(true)
            regionCount += 1
        }
        let neckRegion = isNeck.firstIndex(of: true)
        var regionVertices = [[Int]](repeating: [], count: regionCount)
        for i in 0..<n { regionVertices[labels[i]].append(i) }
        // triangles: majority label, else the label of the deepest vertex (ties: lower index)
        var triangleRegion = [Int](repeating: 0, count: mesh.triangles.count)
        var regionTriangles = [[Int]](repeating: [], count: regionCount)
        for (ti, t) in mesh.triangles.enumerated() {
            let l = t.map { labels[$0] }
            var r: Int
            if l[0] == l[1] || l[0] == l[2] { r = l[0] } else if l[1] == l[2] { r = l[1] } else {
                let order = t.sorted { inscribed[$0] > inscribed[$1] || (inscribed[$0] == inscribed[$1] && labels[$0] < labels[$1]) }
                r = labels[order[0]]
            }
            triangleRegion[ti] = r
            regionTriangles[r].append(ti)
        }
        for k in 0..<regionCount where regionTriangles[k].isEmpty {
            throw P3LFError.invalid("\(mesh.shape): region \(k) has no triangle")
        }
        // widths, centroids
        var widthStd = [Double](repeating: 0, count: regionCount)
        for i in 0..<n { widthStd[labels[i]] = Swift.max(widthStd[labels[i]], 2 * inscribed[i]) }
        var centroid = [Vec2](repeating: .zero, count: regionCount)
        for k in 0..<regionCount {
            var a = 0.0, c = Vec2.zero
            for ti in regionTriangles[k] {
                let t = mesh.triangles[ti]
                let ar = 0.5 * Vec2.cross(X[t[1]] - X[t[0]], X[t[2]] - X[t[0]])
                a += ar; c += (X[t[0]] + X[t[1]] + X[t[2]]) * (ar / 3)
            }
            centroid[k] = c / a
        }
        for k in 0..<regionCount where widthStd[k] <= 2 * 1e-9 || isNeck[k] {
            // strip regions without an interior vertex (the neck of the current assets): width = area / half the length of
            // its own boundary edges (a strip of width w and length L gives w); kept only when larger than the inscribed value
            let members = Set(regionVertices[k])
            var len = 0.0
            for loop in mesh.loops {
                for q in 0..<loop.count where members.contains(loop[q]) && members.contains(loop[(q + 1) % loop.count]) {
                    len += (X[loop[q]] - X[loop[(q + 1) % loop.count]]).length
                }
            }
            var a = 0.0
            for ti in regionTriangles[k] {
                let t = mesh.triangles[ti]
                a += 0.5 * Vec2.cross(X[t[1]] - X[t[0]], X[t[2]] - X[t[0]])
            }
            if len > 0 { widthStd[k] = Swift.max(widthStd[k], a / (0.5 * len)) }
            if widthStd[k] <= 0 { widthStd[k] = 1e-3 }
        }
        // adjacency and interface widths
        var adj = [Set<Int>](repeating: [], count: regionCount)
        var iface: [String: Double] = [:]
        for u in 0..<n {
            for (v, _) in graph[u] where labels[u] != labels[v] {
                let a = Swift.min(labels[u], labels[v]), b = Swift.max(labels[u], labels[v])
                adj[a].insert(b); adj[b].insert(a)
                let key = "\(a)-\(b)"
                iface[key] = Swift.max(iface[key] ?? 0, 2 * Swift.max(inscribed[u], inscribed[v]))
            }
        }
        let adjacency = adj.map { $0.sorted() }
        // partition of unity omega (2.2): kernel (1 - g / l)^2, g the geodesic distance to region k, l = tau (w_a + w_k)/2
        var omegaRaw = [[(Int, Double)]](repeating: [], count: n)
        let maxWidth = widthStd.max()!
        for k in 0..<regionCount {
            let lMax = parameters.omegaWidth * 0.5 * (maxWidth + widthStd[k])
            let g = lfDijkstra(adjacency: graph, sources: regionVertices[k], limit: lMax, cost: { _, _, len in len })
            for i in 0..<n where g[i] < lMax {
                let l = parameters.omegaWidth * 0.5 * (widthStd[labels[i]] + widthStd[k])
                if labels[i] == k { omegaRaw[i].append((k, 1.0)); continue }
                if g[i] < l {
                    let q = 1 - g[i] / l
                    omegaRaw[i].append((k, q * q))
                }
            }
        }
        let omega: [[(Int, Double)]] = omegaRaw.map { entries in
            let s = entries.reduce(0.0) { $0 + $1.1 }
            return entries.sorted { $0.0 < $1.0 }.map { ($0.0, $0.1 / s) }
        }
        return P3LFPartition(mesh: mesh, inscribed: inscribed, labels: labels, regionCount: regionCount, isNeck: isNeck, isWaist: isWaist,
                             neckRegion: neckRegion, neckRule: neckRule, seeds: newSeeds, regionVertices: regionVertices,
                             regionTriangles: regionTriangles, omega: omega, adjacency: adjacency, interfaceWidth: iface,
                             widthStd: widthStd, centroid: centroid, vertexGraph: graph, triangleRegion: triangleRegion,
                             vertexTriangles: vertexTriangles)
    }

    /// Reference width of the distance rate and the narrowness: the widest body region.
    public var referenceWidth: Double {
        (0..<regionCount).filter { !isNeck[$0] }.map { widthStd[$0] }.max() ?? widthStd.max()!
    }
}

// MARK: - Region pressure law (2.5, 2.14, Q72)

public struct P3LFRegionLaw: Sendable {
    public let tub: P3LFTub
    public let area: P3LFAreaCurve
    public let stretchArea: P3LFAreaCurve
    public let s0: Double, sStd: Double, s1: Double
    /// lambda anchors of the region law at f = 0, 0.5, 1 (piecewise affine in sqrt(stretchArea) between them).
    public let lam0: Double, lamStd: Double, lam1: Double
    /// Whole-curve factor (beta_k, neck alignment, Q71 multiplier of the baseline and beta routes).
    public let scale: Double
    /// Low-branch factor G (kappa route; neck alignment and Q71 multiplier of the kappa route), faded out between
    /// lowFadeStart and lowFadeEnd (lambda).
    public let lowGain: Double
    public let lowFadeStart: Double
    public let lowFadeEnd: Double
    public let isNeck: Bool
    /// kappa route: the low-branch gain of a body region fades out with the global fill like the premiums, so that the
    /// uniform standard state is reached at n_std (gainWeight = 1 - smoothstep(F; 0.40, 0.50), set per segment).
    public let gainFades: Bool
    public var gainWeight = 1.0
    public private(set) var fPeak = 0.0
    public private(set) var fValley = 0.0
    public private(set) var fCBack = 0.0
    public private(set) var hasPeak = false

    init(tub: P3LFTub, area: P3LFAreaCurve, stretchArea: P3LFAreaCurve, lam0: Double, lamStd: Double, lam1: Double,
         scale: Double, lowGain: Double, lowFadeStart: Double, lowFadeEnd: Double, isNeck: Bool, gainFades: Bool = false) {
        self.tub = tub; self.area = area; self.stretchArea = stretchArea
        s0 = stretchArea.area(at: 0).squareRoot(); sStd = stretchArea.area(at: 0.5).squareRoot(); s1 = stretchArea.area(at: 1).squareRoot()
        self.lam0 = lam0; self.lamStd = lamStd; self.lam1 = lam1
        self.scale = scale; self.lowGain = lowGain; self.lowFadeStart = lowFadeStart; self.lowFadeEnd = lowFadeEnd
        self.isNeck = isNeck
        self.gainFades = gainFades
        // characteristic fills: first local max of P(f), the following local min, the C-branch return to the peak pressure
        let m = 8000
        var ps = [Double](repeating: 0, count: m + 1)
        for i in 0...m { ps[i] = pressure(Double(i) / Double(m)) }
        var ipk = -1, iva = -1
        for i in 1..<m where ipk < 0 && ps[i] >= ps[i - 1] && ps[i] > ps[i + 1] { ipk = i }
        if ipk > 0 { for i in (ipk + 1)..<m where iva < 0 && ps[i] <= ps[i - 1] && ps[i] < ps[i + 1] { iva = i } }
        if ipk > 0 && iva > 0 {
            hasPeak = true
            func refine(_ i: Int, max: Bool) -> Double {
                var a = Double(i - 1) / Double(m), b = Double(i + 1) / Double(m)
                for _ in 0..<80 {
                    let c1 = a + (b - a) * 0.382, c2 = a + (b - a) * 0.618
                    let p1 = pressure(c1), p2 = pressure(c2)
                    if (p1 < p2) == max { a = c1 } else { b = c2 }
                }
                return 0.5 * (a + b)
            }
            fPeak = refine(ipk, max: true)
            fValley = refine(iva, max: false)
            let pk = pressure(fPeak)
            var lo = fValley, hi = 1.0
            if pressure(1.0) < pk { fCBack = 1.0 } else {
                for _ in 0..<100 {
                    let mid = 0.5 * (lo + hi)
                    if pressure(mid) < pk { lo = mid } else { hi = mid }
                }
                fCBack = 0.5 * (lo + hi)
            }
        }
    }

    @inline(__always) func sqrtArea(_ f: Double) -> Double { stretchArea.area(at: f).squareRoot() }

    /// Law stretch lambda_k(f) (piecewise affine in sqrt(A~_k) between the anchors).
    @inline(__always) public func lambda(_ f: Double) -> Double {
        let s = sqrtArea(f)
        if f < 0.5 { return lam0 + (lamStd - lam0) * (s - s0) / (sStd - s0) }
        return lamStd + (lam1 - lamStd) * (s - sStd) / (s1 - sStd)
    }

    @inline(__always) func lambdaDerivative(_ f: Double) -> Double {
        let s = sqrtArea(f)
        let ds = stretchArea.derivative(at: f) / (2 * s)
        if f < 0.5 { return (lamStd - lam0) / (sStd - s0) * ds }
        return (lam1 - lamStd) / (s1 - sStd) * ds
    }

    /// Geometric lambda-linear fill f^lambda (section 8 gate unit): sqrt-area linear between the key frames.
    @inline(__always) public func lambdaLinearFill(_ f: Double) -> Double {
        let s = sqrtArea(f)
        if f < 0.5 { return 0.5 * (s - s0) / (sStd - s0) }
        return 0.5 + 0.5 * (s - sStd) / (s1 - sStd)
    }

    /// Geometric stretch of a body region, lambda_std sqrt(A~_k(f) / A~_k(0.5)).
    @inline(__always) public func geometricLambda(_ f: Double) -> Double { tub.lambdaStd * sqrtArea(f) / sStd }

    @inline(__always) var effectiveLowGain: Double { gainFades ? 1.0 + (lowGain - 1.0) * gainWeight : lowGain }

    @inline(__always) func gain(_ lam: Double) -> Double {
        let g0 = effectiveLowGain
        if g0 == 1.0 { return 1.0 }
        return 1.0 + (g0 - 1.0) * (1.0 - lfSmoothstep(lam, lowFadeStart, lowFadeEnd))
    }

    /// Opening threshold: the pressure at the registered peak fill.
    public var peakPressure: Double { hasPeak ? pressure(fPeak) : 0 }

    public func weighted(_ w: Double) -> P3LFRegionLaw {
        var c = self
        c.gainWeight = w
        return c
    }

    @inline(__always) public func pressure(_ f: Double) -> Double {
        let lam = lambda(f)
        return scale * tub.pressure(lam) * gain(lam)
    }

    /// dP/df (right derivative at the 0.5 kink).
    @inline(__always) public func pressureDerivative(_ f: Double) -> Double {
        let lam = lambda(f)
        let g = gain(lam)
        var dg = 0.0
        let g0 = effectiveLowGain
        if g0 != 1.0 { dg = -(g0 - 1.0) * lfSmoothstepDerivative(lam, lowFadeStart, lowFadeEnd) }
        return scale * (tub.pressureDerivative(lam) * g + tub.pressure(lam) * dg) * lambdaDerivative(f)
    }

    /// Opening degree o_k = smoothstep(f; f_pk, f_valley) (2.5).
    @inline(__always) public func openness(_ f: Double) -> Double { hasPeak ? lfSmoothstep(f, fPeak, fValley) : 1.0 }

    /// W_k(f1) - W_k(f0) = integral of P dA (Gauss-Legendre, split at the kink 0.5).
    public func energy(from f0: Double, to f1: Double) -> Double {
        if f0 == f1 { return 0 }
        let a = Swift.min(f0, f1), b = Swift.max(f0, f1)
        var cuts = [a]
        if a < 0.5 && b > 0.5 { cuts.append(0.5) }
        cuts.append(b)
        let nodes: [(Double, Double)] = [(-0.9602898564975363, 0.1012285362903763), (-0.7966664774136267, 0.2223810344533745),
                                         (-0.5255324099163290, 0.3137066458778873), (-0.1834346424956498, 0.3626837833783620),
                                         (0.1834346424956498, 0.3626837833783620), (0.5255324099163290, 0.3137066458778873),
                                         (0.7966664774136267, 0.2223810344533745), (0.9602898564975363, 0.1012285362903763)]
        var s = 0.0
        for i in 0..<(cuts.count - 1) {
            let lo = cuts[i], hi = cuts[i + 1], h = 0.5 * (hi - lo), c = 0.5 * (hi + lo)
            for (x, w) in nodes {
                let f = c + h * x
                s += w * h * pressure(f) * area.derivative(at: f)
            }
        }
        return f1 >= f0 ? s : -s
    }
}

// MARK: - Local-fill map (registration product, 2.2)

public struct P3LFSource: Sendable, Equatable {
    public enum Kind: String, Sendable { case nozzle, cursor, cursorOutsideFallback }
    public var kind: Kind
    /// Barycentric vertex weights of the source point s.
    public var vertices: [Int]
    public var weights: [Double]
    public var point: Vec2
    public var triangle: Int
    public static func == (a: P3LFSource, b: P3LFSource) -> Bool {
        a.kind == b.kind && a.vertices == b.vertices && a.weights == b.weights && a.point.x == b.point.x && a.point.y == b.point.y
    }
}

public enum P3LFMode: Sendable {
    case inflate(P3LFSource)
    case deflate(P3LFSource)
    /// .uniform placement and skin leak: the equal-delta-f rule (2.4).
    case uniform
    case rest
}

public struct P3LFSegment: Sendable {
    public var targetArea: Double
    public var h: Double
    public var mode: P3LFMode
    public init(targetArea: Double, h: Double, mode: P3LFMode) { self.targetArea = targetArea; self.h = h; self.mode = mode }
}

public struct P3LocalFillState: Sendable, Equatable {
    public var fill: [Double]
    public var restPremium: [Double]?
    public var lastSource: P3LFSource?
    /// A_row(n1) of the last committed segment: a later segment with the same target is a segment without gas input
    /// (sum_k A_k(f_k) equals it only to rounding).
    public var committedArea: Double?
    /// The last segment with gas flow was a net venting (review A6): the no-blow-open bound of 2.8 stays on the regions
    /// still on their low branch during the following rest segments, until the next inflation.
    public var ventHold = false
    public init(fill: [Double], restPremium: [Double]? = nil, lastSource: P3LFSource? = nil) {
        self.fill = fill; self.restPremium = restPremium; self.lastSource = lastSource
    }
}

public struct P3LFDiagnostics: Sendable {
    public var lambda = 0.0
    public var bracketWidth = 0.0
    public var residualRelative = 0.0
    public var substeps = 1
    public var quickCheckHit = false
    public var uniformRule = false
    public var premiumPlus: [Double] = []
    public var premiumMinus: [Double] = []
    public var theta: [Double] = []
    public var distance: [Double] = []
    public var globalFill = 0.0
    public var dissipation = 0.0
    public var release = 0.0
    public var convexityMargin = 0.0
    /// Q82 diagnostic graph-flux dissipation; separate from the legacy premium and implicit-area accounting.
    public var transportDissipation = 0.0
}

public enum P3LFFailure: Error, Sendable {
    case invalidTarget
    case nonConvex(region: Int, margin: Double)
    case bracket
}

public struct P3LocalFillMap: Sendable {
    public let partition: P3LFPartition
    public let setting: P3LFSetting
    public let parameters: P3LFParameters
    public let variant: P3LFVariant
    let q82MaterialOmega: [[(Int, Double)]]?
    public let tub: P3LFTub
    public let laws: [P3LFRegionLaw]
    /// mu_k at h_ref (2.6), already scaled.
    public let mu: [Double]
    public let dHalf: Double
    public let dMax: Double
    public let totalArea: P3LFAreaCurve
    public let narrowness: [Double]
    public let beta: [Double]
    public let neckStandardStretchGeometric: Double?
    public let neckStandardStretchUsed: Double?
    /// lambda_neck,std after the Q71 re-anchoring m align P(lambda') = 1 on the low branch (equal to the used value at m = 1).
    public let neckStandardStretchAnchored: Double?
    /// min over f of dP_k/dalpha (the convexity self-check is min slope + 1/(mu_k h) > 0).
    public let minimumSlope: [Double]
    public var regionCount: Int { partition.regionCount }
    public var mesh: P3LFMesh { partition.mesh }
    public var bodyRegions: [Int] { (0..<regionCount).filter { !partition.isNeck[$0] && !partition.isWaist[$0] } }

    public init(partition: P3LFPartition, setting: P3LFSetting, parameters: P3LFParameters = P3LFParameters(),
                variant: P3LFVariant = P3LFVariant()) throws {
        self.partition = partition
        self.setting = setting
        self.parameters = parameters
        self.variant = variant
        let mesh = partition.mesh
        if let materialWidth = variant.q82MaterialOmegaWidth {
            guard materialWidth.isFinite, materialWidth > 0 else {
                throw P3LFError.invalid("\(mesh.shape): invalid Q82 material smoothing width")
            }
            var materialParameters = parameters
            materialParameters.omegaWidth = materialWidth
            let materialPartition = try P3LFPartition.make(mesh: mesh, parameters: materialParameters)
            guard materialPartition.labels == partition.labels,
                  materialPartition.triangleRegion == partition.triangleRegion else {
                throw P3LFError.invalid("\(mesh.shape): Q82 material smoothing changed the gas-region partition")
            }
            q82MaterialOmega = materialPartition.omega
        } else { q82MaterialOmega = nil }
        let tub = P3LFTub(lambdaStd: mesh.lambdaStd)
        self.tub = tub
        let K = partition.regionCount
        let wRef = partition.referenceWidth
        narrowness = (0..<K).map { partition.isNeck[$0] ? 1.0 : Swift.max(0.0, 1.0 - partition.widthStd[$0] / wRef) }
        beta = (0..<K).map { k in
            if partition.isNeck[k] { return 1.0 }
            return 1.0 - parameters.betaDepth * lfSmoothstep(partition.widthStd[k] / wRef, parameters.betaLow, 1.0)
        }
        var laws: [P3LFRegionLaw] = []
        var neckGeo: Double? = nil, neckUsed: Double? = nil, neckAnchored: Double? = nil
        for k in 0..<K {
            let tris = partition.regionTriangles[k].map { mesh.triangles[$0] }
            let area = P3LFAreaCurve(triangles: tris, deflated: mesh.deflated, normal: mesh.normal, max: mesh.max)
            let isNeck = partition.isNeck[k]
            let stretch = isNeck ? area : P3LFAreaCurve(triangles: tris, deflated: mesh.deflated, normal: mesh.normal, max: mesh.maxStretch)
            let s0 = stretch.area(at: 0).squareRoot(), sS = stretch.area(at: 0.5).squareRoot(), s1 = stretch.area(at: 1).squareRoot()
            var lam0 = mesh.lambdaStd * s0 / sS, lamStd = mesh.lambdaStd, lam1 = mesh.lambdaStd * s1 / sS
            // LF0 envelope: a body region whose A~_k(1) exceeds the lambda_ref similarity (the hole rings of treble and donut,
            // decision 274 source flow) keeps lambda_ref as its f = 1 anchor, so its law stays below the hardening clamp
            if lam1 > mesh.lambdaRef { lam1 = mesh.lambdaRef }
            // every region's skin rest is the deflated key frame (Q57, Q72): lambda_k(0) = 1. The design formula
            // lambda_std sqrt(A~_k(f)/A~_k(0.5)) gives lambda_k(0) = 0.91 to 1.41 on the SSF assets where the deflated key frame
            // is not a similarity of the normal one per region (knot ramp, hole rings), which would put a closed region off
            // its rest; the piecewise map pins both ends and is the design formula wherever D is a similarity of N.
            if parameters.anchorRest { lam0 = 1.0 }
            var scale = 1.0, gainLow = 1.0
            var fadeA = tub.lambdaPeak, fadeB = tub.lambdaValley
            let m = setting.neckMultiplier
            if isNeck {
                let geo = sS / s0
                neckGeo = Swift.max(neckGeo ?? 0, geo)
                let used = parameters.neckStandardStretch ?? geo
                neckUsed = Swift.max(neckUsed ?? 0, used)
                lam0 = 1.0; lamStd = used; lam1 = mesh.lambdaRef
                let align = 1.0 / tub.pressure(used)
                if setting.saturation == .kappa && variant.kappaNeckLowBranch {
                    // first version (review A4 diagnostic): alignment and m on the low branch, common C branch
                    gainLow = align * m
                } else {
                    // every route: whole-curve factor align m on the neck (the neck beta times m, i.e. its opening threshold
                    // m align P_pk); kappa acts on the body low branches only. Q71 keeps the standard shape: for m != 1 the
                    // neck standard stretch is re-anchored on its low branch by m align P(lambda') = 1 (as the beta_k
                    // re-anchoring of 2.14); when the lowered threshold is below P_std no low-branch anchor exists (the neck
                    // opens before n_std, Q72 very low) and lambda' stays at the peak (continuous in m).
                    scale = align * m
                    if m != 1.0 && !variant.neckNoReanchor { lamStd = tub.lowBranchLambda(pressure: tub.pressure(used) / m) }
                }
                neckAnchored = Swift.max(neckAnchored ?? 0, lamStd)
            } else {
                if setting.saturation == .kappa || setting.saturation == .combined {
                    gainLow = 1.0 + parameters.kappa * narrowness[k]
                }
                if setting.saturation == .beta || setting.saturation == .combined {
                    scale = beta[k]
                    if beta[k] != 1.0 {
                        guard let l = tub.cBranchLambda(pressure: 1.0 / beta[k]), l < lam1 else {
                            throw P3LFError.invalid("\(mesh.shape): beta_k re-anchoring outside the C branch (region \(k))")
                        }
                        lamStd = l
                    }
                }
                if variant.narrowResistanceInLaw {
                    // R-LF3 (FOLF eta): gain 1 + eta (1 - w/w_ref), faded from the peak to lambda_std
                    gainLow = (gainLow == 1.0 ? 1.0 : gainLow) + parameters.narrowLawEta * narrowness[k]
                    fadeA = tub.lambdaPeak; fadeB = tub.lambdaStd
                }
            }
            laws.append(P3LFRegionLaw(tub: tub, area: area, stretchArea: stretch, lam0: lam0, lamStd: lamStd, lam1: lam1,
                                      scale: scale, lowGain: gainLow, lowFadeStart: fadeA, lowFadeEnd: fadeB, isNeck: isNeck,
                                      gainFades: (setting.saturation == .kappa || setting.saturation == .combined) && !isNeck && gainLow != 1.0 && !variant.kappaNoFade))
        }
        self.laws = laws
        neckStandardStretchGeometric = neckGeo
        neckStandardStretchUsed = neckUsed
        neckStandardStretchAnchored = neckAnchored
        totalArea = P3LFAreaCurve(sum: laws.map(\.area))
        // mu_k: convex bound on the descending branch in alpha
        var mus: [Double] = []
        let weights: [Double] = [0, 0.25, 0.5, 0.75, 1]
        for k in 0..<K {
            let neg = laws[k].gainFades ? weights.map { P3LocalFillMap.maxNegativeSlope(laws[k].weighted($0)) }.max()!
                                        : P3LocalFillMap.maxNegativeSlope(laws[k])
            mus.append(parameters.convexMargin / (parameters.hRef * neg) * parameters.muScale * variant.muOverBound)
        }
        if variant.scalarMu { let mn = mus.min()!; mus = mus.map { _ in mn } }
        mu = mus
        minimumSlope = laws.map { law0 in
          (law0.gainFades ? weights : [1.0]).map { w -> Double in
            let law = law0.gainFades ? law0.weighted(w) : law0
            let m = 8000
            var worst = Double.infinity
            var pPrev = law.pressure(0), aPrev = law.area.area(at: 0)
            for i in 1...m {
                let f = Double(i) / Double(m)
                let p = law.pressure(f), a = law.area.area(at: f)
                worst = Swift.min(worst, (p - pPrev) / (a - aPrev))
                pPrev = p; aPrev = a
            }
            return worst
          }.min()!
        }
        // D_half: median distance from the nozzle over the regions at the deflated uniform state
        let tmpD = P3LocalFillMap.distances(partition: partition, laws: laws, parameters: parameters, fills: [Double](repeating: 0, count: K),
                                            source: P3LocalFillMap.nozzleSource(partition), centerDistance: false)
        let sorted = tmpD.sorted()
        dHalf = sorted.count % 2 == 1 ? sorted[sorted.count / 2] : 0.5 * (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2])
        dMax = sorted.last!
    }

    static func maxNegativeSlope(_ law: P3LFRegionLaw) -> Double {
        let m = 8000
        var neg = 0.0, pos = 0.0
        var pPrev = law.pressure(0), aPrev = law.area.area(at: 0)
        for i in 1...m {
            let f = Double(i) / Double(m)
            let p = law.pressure(f), a = law.area.area(at: f)
            let s = (p - pPrev) / (a - aPrev)
            neg = Swift.max(neg, -s); pos = Swift.max(pos, s)
            pPrev = p; aPrev = a
        }
        return neg > 0 ? neg : 1e-3 * pos
    }

    /// Convexity self-check (2.6): min over f of dP/dalpha + 1/(mu_k h) per region; positive means strictly convex.
    public func convexityMargins(h: Double) -> [Double] {
        (0..<regionCount).map { k in (minimumSlope[k] + 1.0 / (mu[k] * h)) * mu[k] * h }
    }

    // MARK: sources

    public static func nozzleSource(_ p: P3LFPartition) -> P3LFSource {
        let m = p.mesh
        let point = (m.normal[m.lips.0] + m.normal[m.lips.1]) * 0.5
        return P3LFSource(kind: .nozzle, vertices: [m.lips.0, m.lips.1], weights: [0.5, 0.5], point: point, triangle: -1)
    }

    public var nozzle: P3LFSource { P3LocalFillMap.nozzleSource(partition) }

    /// Cursor at a point of the normal frame (2.4): barycentric weights in its triangle; outside the balloon it falls back
    /// to the nozzle (1.x cursorChamber ?? nozzleChamber).
    public func cursor(_ q: Vec2) -> P3LFSource {
        let m = mesh
        for (ti, t) in m.triangles.enumerated() {
            let a = m.normal[t[0]], b = m.normal[t[1]], c = m.normal[t[2]]
            let d = Vec2.cross(b - a, c - a)
            let l1 = Vec2.cross(q - a, c - a) / d
            let l2 = Vec2.cross(b - a, q - a) / d
            let l0 = 1 - l1 - l2
            if l0 >= -1e-12 && l1 >= -1e-12 && l2 >= -1e-12 {
                return P3LFSource(kind: .cursor, vertices: t, weights: [Swift.max(l0, 0), Swift.max(l1, 0), Swift.max(l2, 0)],
                                  point: q, triangle: ti)
            }
        }
        var s = nozzle
        s.kind = .cursorOutsideFallback
        return s
    }

    /// Locate a world-space cursor in the committed material mesh, then use its barycentric material point in the
    /// authored normal frame. An outside or invalid point follows the existing nozzle fallback.
    public func cursor(_ worldPoint: Vec2, in positions: [Vec2]) -> P3LFSource {
        let m = mesh
        if worldPoint.isFinite && positions.count == m.normal.count {
            for (ti, t) in m.triangles.enumerated() {
                let a = positions[t[0]], b = positions[t[1]], c = positions[t[2]]
                let d = Vec2.cross(b - a, c - a)
                if !d.isFinite || d == 0 { continue }
                let l1 = Vec2.cross(worldPoint - a, c - a) / d
                let l2 = Vec2.cross(b - a, worldPoint - a) / d
                let l0 = 1 - l1 - l2
                if l0 >= -1e-12 && l1 >= -1e-12 && l2 >= -1e-12 {
                    let weights = [Swift.max(l0, 0), Swift.max(l1, 0), Swift.max(l2, 0)]
                    let normalPoint = m.normal[t[0]] * weights[0] + m.normal[t[1]] * weights[1] + m.normal[t[2]] * weights[2]
                    return P3LFSource(kind: .cursor, vertices: t, weights: weights,
                                      point: normalPoint, triangle: ti)
                }
            }
        }
        var fallback = nozzle
        fallback.kind = .cursorOutsideFallback
        return fallback
    }

    /// Source weights w_j(s) = sum_i b_i omega_{v_i j}.
    public func sourceWeights(_ s: P3LFSource) -> [Double] {
        var w = [Double](repeating: 0, count: regionCount)
        for (v, b) in zip(s.vertices, s.weights) { for (k, o) in partition.omega[v] { w[k] += b * o } }
        return w
    }

    /// Source-region strength s_j = min(1, w_j(s) / w*) (review A1, A9; the raw w_j with the diagnostic switch).
    public func sourceStrength(_ s: P3LFSource) -> [Double] {
        let w = sourceWeights(s)
        if variant.rawSourceWeights { return w }
        return w.map { Swift.min(1.0, $0 / parameters.sourceRegionWeight) }
    }

    // MARK: distance field (2.4)

    static func regionWidth(_ law: P3LFRegionLaw, widthStd: Double, fill: Double) -> Double {
        widthStd * (law.area.area(at: fill) / law.area.area(at: 0.5)).squareRoot()
    }

    static func distances(partition p: P3LFPartition, laws: [P3LFRegionLaw], parameters: P3LFParameters, fills: [Double],
                          source: P3LFSource, centerDistance: Bool) -> [Double] {
        let K = p.regionCount
        let wRef = p.referenceWidth
        let r = (0..<K).map { k in pow(wRef / regionWidth(laws[k], widthStd: p.widthStd[k], fill: fills[k]), parameters.gamma) }
        if centerDistance {
            // R-LF7: distance to the centre of the region containing s times r_j, plus the region-graph path
            let j = p.labels[zip(source.vertices, source.weights).max { $0.1 < $1.1 || ($0.1 == $1.1 && $0.0 > $1.0) }!.0]
            var adj = [[(Int, Double)]](repeating: [], count: K)
            for a in 0..<K { for b in p.adjacency[a] { adj[a].append((b, (p.centroid[a] - p.centroid[b]).length)) } }
            let g = lfDijkstra(adjacency: adj, sources: [j], cost: { u, v, len in len * 0.5 * (r[u] + r[v]) })
            let d0 = (source.point - p.centroid[j]).length * r[j]
            return g.map { d0 + $0 }
        }
        let n = p.mesh.vertexCount
        var rv = [Double](repeating: 0, count: n)
        for i in 0..<n { for (k, o) in p.omega[i] { rv[i] += o * r[k] } }
        var out = [Double](repeating: 0, count: K)
        for k in 0..<K {
            var core = p.regionVertices[k].filter { v in p.omega[v].contains { $0.0 == k && $0.1 >= 0.5 } }
            if core.isEmpty { core = p.regionVertices[k] }
            let g = lfDijkstra(adjacency: p.vertexGraph, sources: core, cost: { u, v, len in len * 0.5 * (rv[u] + rv[v]) })
            var d = 0.0
            for (v, b) in zip(source.vertices, source.weights) { d += b * g[v] }
            out[k] = d
        }
        return out
    }

    public func distances(fills: [Double], source: P3LFSource) -> [Double] {
        P3LocalFillMap.distances(partition: partition, laws: laws, parameters: parameters, fills: fills, source: source,
                                 centerDistance: variant.centerDistance)
    }

    // MARK: trap weights (2.9)

    /// theta_k = o_k (1 - B_k), B_k the widest path (max-min) from the source regions through the effective openness
    /// o~_j = max(o_j, s_j) of the intermediate regions, s_j the source strength (a source region and its neighbours B = 1).
    public func trapWeights(fills: [Double], source: P3LFSource) -> [Double] {
        let K = regionCount
        let w = sourceStrength(source)
        let o = (0..<K).map { laws[$0].openness(fills[$0]) }
        if variant.binaryTrap {
            let src = partition.labels[zip(source.vertices, source.weights).max { $0.1 < $1.1 || ($0.1 == $1.1 && $0.0 > $1.0) }!.0]
            var reach = [Bool](repeating: false, count: K)
            reach[src] = true
            var stack = [src]
            var visited = [Bool](repeating: false, count: K); visited[src] = true
            while let u = stack.popLast() {
                for v in partition.adjacency[u] {
                    reach[v] = true
                    if !visited[v] && o[v] >= 0.5 { visited[v] = true; stack.append(v) }
                }
            }
            return (0..<K).map { (o[$0] >= 0.5 && !reach[$0]) ? 1.0 : 0.0 }
        }
        let ot = (0..<K).map { Swift.max(o[$0], w[$0]) }
        var arrive = [Double](repeating: 0, count: K)
        for _ in 0...K {
            var changed = false
            for u in 0..<K {
                let out = Swift.max(w[u], Swift.min(arrive[u], ot[u]))
                for v in partition.adjacency[u] where out > arrive[v] { arrive[v] = out; changed = true }
            }
            if !changed { break }
        }
        return (0..<K).map { k in o[k] * (1.0 - Swift.max(w[k], arrive[k])) }
    }

    // MARK: global fill and premiums

    public func globalFill(area a: Double) -> Double { totalArea.fill(forArea: a) }

    func fade(_ F: Double) -> Double { 1.0 - lfSmoothstep(F, parameters.fadeLow, parameters.fadeHigh) }

    func premiumShape(_ D: [Double]) -> [Double] {
        if variant.unsaturatedPremium { return D.map { 0.5 * $0 / dMax / parameters.premiumMax } }
        return D.map { $0 / ($0 + dHalf) }
    }

    // MARK: segment allocation (2.6 to 2.9)

    public func uniformState(fill f: Double) -> P3LocalFillState {
        P3LocalFillState(fill: [Double](repeating: f, count: regionCount))
    }

    public func allocatedArea(_ fills: [Double]) -> Double {
        var s = 0.0
        for k in regionOrder { s += laws[k].area.area(at: fills[k]) }
        return s
    }

    /// Summation and distribution order: region index (R-LF11: hash order of a Set, random per process).
    var regionOrder: [Int] {
        if variant.hashOrder { return Array(Set(0..<regionCount)) }
        return Array(0..<regionCount)
    }

    /// Laws of one (sub)step at the global fill F: the kappa gain of the body regions fades like the premiums.
    public func laws(atGlobalFill F: Double) -> [P3LFRegionLaw] {
        guard laws.contains(where: \.gainFades) else { return laws }
        let w = fade(F)
        return laws.map { $0.gainFades ? $0.weighted(w) : $0 }
    }

    /// Front gating (P3-D2a addition to 2.6, see README): a closed region cannot open before the closed regions on its best
    /// path from the source whose opening threshold T_j = P_pk,j + c_j (peak plus distance premium) is higher than its own.
    /// gate_k = min over paths of the max over the intermediate regions j of (1 - o~_j) (max(0, T_j - T_k) + margin_jk),
    /// margin_jk = gateMargin smoothstep(P_pk,j - P_pk,k; 0, 0.02), each start region j0 entering with (1 - s_j0) times (s the source strength)
    /// the largest value; min and max of continuous functions, so continuous in s and in the state. With equal peaks (the
    /// baseline body regions) the distance premium alone orders the front, as in the design.
    public func gatePremiums(fills: [Double], source: P3LFSource, laws L: [P3LFRegionLaw], premiums c: [Double]) -> [Double] {
        let K = regionCount
        let gateMargin = variant.kappaCursorFrontMargin && source.kind == .cursor &&
            (setting.saturation == .kappa || setting.saturation == .combined) ? 0.03 : parameters.gateMargin
        let w = sourceStrength(source)
        let o = (0..<K).map { L[$0].openness(fills[$0]) }
        let ot = (0..<K).map { Swift.max(o[$0], w[$0]) }
        let pk = (0..<K).map { L[$0].peakPressure }
        let T = (0..<K).map { pk[$0] + c[$0] }
        // A separate, additive body traversal cost leaves the neck and waist timing laws in the original gate. The
        // source admission cost diverges as a barycentric weight tends to zero, so moving a cursor does not introduce
        // a new discontinuous source region. The target region is not charged for its own closed front.
        func bodyTraversal() -> [Double] {
            let raw = sourceWeights(source)
            let step = parameters.bodyFrontStep
            var dist = [Double](repeating: .infinity, count: K)
            for u in 0..<K where raw[u] > 0 { dist[u] = -step * log(raw[u]) }
            var seen = [Bool](repeating: false, count: K)
            for _ in 0..<K {
                guard let u = (0..<K).filter({ !seen[$0] }).min(by: { dist[$0] < dist[$1] }), dist[u].isFinite else { break }
                seen[u] = true
                let measured = variant.bodyProgressRelay ?
                    lfSmoothstep(L[u].lambdaLinearFill(fills[u]), parameters.bodyProgressLow, parameters.bodyProgressHigh) : 0
                let adjacentProgress = variant.bodyConduitRelay ?
                    (partition.adjacency[u].filter { v in
                        !partition.isNeck[v] && !partition.isWaist[v] &&
                        partition.widthStd[u] < parameters.bodyConduitWidthRatio * partition.widthStd[v]
                    }.map { v in
                        lfSmoothstep(L[v].lambdaLinearFill(fills[v]), parameters.bodyProgressLow, parameters.bodyProgressHigh)
                    }.max() ?? 0) : 0
                let passage = partition.isNeck[u] || partition.isWaist[u] ? 0 :
                    step * (1 - Swift.max(o[u], w[u], measured, adjacentProgress))
                for v in partition.adjacency[u] where dist[u] + passage < dist[v] {
                    dist[v] = dist[u] + passage
                }
            }
            return dist
        }
        let traversal = variant.bodySequentialFront ? bodyTraversal() : []
        // The first comparable-width upstream bulb acts as a local relay. Narrow connector regions may transmit gas
        // without themselves visibly inflating, so the relay inspects at most two edges while distance must decline.
        let deflatedDistance = (variant.bodyBulbRelay || variant.bodyPaidNeckRelay || variant.bodyDistalPressureRelay) ?
            distances(fills: [Double](repeating: 0, count: K), source: source) : []
        let bodyIndices = (0..<K).filter { !partition.isNeck[$0] && !partition.isWaist[$0] }
        let farthestBody = (variant.bodyPaidNeckRelay || variant.bodyDistalPressureRelay) ?
            (bodyIndices.map { deflatedDistance[$0] }.max() ?? 0) : 0
        let widestBody = (variant.bodyPaidNeckRelay || variant.bodyDistalPressureRelay) ?
            (bodyIndices.map { partition.widthStd[$0] }.max() ?? 0) : 0
        func isDistalBulb(_ k: Int) -> Bool {
            !partition.isNeck[k] && !partition.isWaist[k] &&
                deflatedDistance[k] >= parameters.bodyRelayDistalFraction * farthestBody &&
                partition.widthStd[k] >= parameters.bodyRelayBulbWidthFraction * widestBody
        }
        func bulbRelay(_ k: Int) -> Double {
            guard (variant.bodyBulbRelay || variant.bodyPaidNeckRelay || variant.bodyDistalPressureRelay),
                  !partition.isNeck[k], !partition.isWaist[k] else { return 0 }
            var candidates = [(Int, Int)]()
            for a in partition.adjacency[k] where deflatedDistance[a] < deflatedDistance[k] {
                candidates.append((a, 1))
                for b in partition.adjacency[a] where deflatedDistance[b] < deflatedDistance[a] { candidates.append((b, 2)) }
            }
            let upstream = candidates.map(\.0).filter { j in
                !partition.isNeck[j] && !partition.isWaist[j] &&
                partition.widthStd[j] >= parameters.bodyBulbWidthRatio * partition.widthStd[k]
            }.max { deflatedDistance[$0] < deflatedDistance[$1] }
            guard let j = upstream else { return 0 }
            return lfSmoothstep(L[j].lambdaLinearFill(fills[j]), parameters.bodyProgressLow, parameters.bodyProgressHigh)
        }
        var out = [Double](repeating: 0, count: K)
        func bottleneck(_ q: [Double], target k: Int) -> Double {
            let big = q.max()!
            if big <= 0 { return 0 }
            let start = (0..<K).map { (1 - w[$0]) * big }
            var arrive = [Double](repeating: .infinity, count: K)
            for _ in 0...K {
                var changed = false
                for u in 0..<K {
                    let leave = Swift.min(start[u], Swift.max(arrive[u], q[u]))
                    for v in partition.adjacency[u] where leave < arrive[v] { arrive[v] = leave; changed = true }
                }
                if !changed { break }
            }
            return Swift.min(start[k], arrive[k])
        }
        for k in 0..<K where o[k] < 1 {
            let q = (0..<K).map { j -> Double in
                if variant.neckTransitFrontGate && partition.isNeck[j] && !partition.isNeck[k] { return 0 }
                // equal peaks (the baseline body regions, equal to rounding of the peak search) are not gated
                if pk[j] <= pk[k] + 1e-9 { return 0 }
                return (1 - ot[j]) * (Swift.max(0, T[j] - T[k]) + gateMargin * lfSmoothstep(pk[j] - pk[k], 0, 0.02))
            }
            var gate = bottleneck(q, target: k)
            if variant.bodyPaidNeckRelay && isDistalBulb(k) {
                let relay = bulbRelay(k)
                if relay > 0 {
                    let afterEntry = q.enumerated().map { partition.isNeck[$0.offset] ? 0 : $0.element }
                    gate = gate * (1 - relay) + bottleneck(afterEntry, target: k) * relay
                }
            }
            if variant.bodyDistalPressureRelay && isDistalBulb(k) {
                let lag = 1 - lfSmoothstep(L[k].lambdaLinearFill(fills[k]),
                                           parameters.bodyTargetReleaseLow, parameters.bodyTargetReleaseHigh)
                gate = Swift.max(0, gate - parameters.bodyDistalCredit * bulbRelay(k) * lag)
            }
            if variant.stackedBodyFrontGate && source.kind == .nozzle &&
                !partition.isNeck[k] && !partition.isWaist[k] {
                let body = q.enumerated().map { partition.isNeck[$0.offset] ? 0 : $0.element }
                gate += bottleneck(body, target: k)
            }
            if variant.bodySequentialFront && !partition.isNeck[k] && !partition.isWaist[k] {
                gate += traversal[k] * (1 - bulbRelay(k))
            }
            out[k] = (1 - o[k]) * gate
        }
        return out
    }

    /// Diagnostic Q71 candidate: kappa raises narrow body opening peaks but leaves the neck peak at m times its original
    /// value. The resulting peak inversion sends gas into the neck at F≈0.05. Add the positive peak gap to neck expansion
    /// only through the standard-fill transition, then fade it smoothly to zero. Very-soft settings (neck peak < 0.3)
    /// intentionally let the neck open first. This is a linear segment cost, so it does not change convexity or keyframes.
    func kappaNeckPremium(F: Double) -> Double {
        guard variant.kappaNeckCompensation, setting.saturation == .kappa || setting.saturation == .combined,
              let minNeck = partition.neckRegions.map({ laws[$0].peakPressure }).min(),
              let maxBody = bodyRegions.map({ laws[$0].peakPressure }).max() else { return 0 }
        let excess = Swift.max(0, maxBody - minNeck + 0.02)
        return excess * lfSmoothstep(minNeck, 0.3, 1.0) * (1 - lfSmoothstep(F, 0.50, 0.65))
    }

    /// Counterfactual only: an open upstream bulb can carry gas through an uninflated narrow connector. The existing
    /// trapped-gas term stays nonnegative, and this local relief vanishes if the upstream bulb has not opened.
    func terminalTrapWeights(_ theta: [Double], fills: [Double], source: P3LFSource,
                             laws L: [P3LFRegionLaw]) -> [Double] {
        guard variant.bodyTerminalTrapRelay else { return theta }
        let K = regionCount
        let distance = distances(fills: [Double](repeating: 0, count: K), source: source)
        let body = (0..<K).filter { !partition.isNeck[$0] && !partition.isWaist[$0] }
        guard let farthest = body.map({ distance[$0] }).max(),
              let widest = body.map({ partition.widthStd[$0] }).max() else { return theta }
        var result = theta
        for k in body where distance[k] >= parameters.bodyRelayDistalFraction * farthest &&
            partition.widthStd[k] >= parameters.bodyRelayBulbWidthFraction * widest {
            var candidates = [Int]()
            for a in partition.adjacency[k] where distance[a] < distance[k] {
                candidates.append(a)
                for b in partition.adjacency[a] where distance[b] < distance[a] { candidates.append(b) }
            }
            let upstream = candidates.filter { j in
                !partition.isNeck[j] && !partition.isWaist[j] &&
                partition.widthStd[j] >= parameters.bodyBulbWidthRatio * partition.widthStd[k]
            }.max { distance[$0] < distance[$1] }
            guard let j = upstream else { continue }
            let upstreamFill = L[j].lambdaLinearFill(fills[j])
            let targetFill = L[k].lambdaLinearFill(fills[k])
            let passage = lfSmoothstep(upstreamFill, parameters.bodyProgressLow, parameters.bodyProgressHigh)
            let lag = 1 - lfSmoothstep(targetFill, 0.55, 0.70)
            let relief = Swift.min(1, Swift.max(0, parameters.bodyTerminalTrapRelief))
            result[k] *= 1 - relief * passage * lag
        }
        return result
    }

    public func allocate(_ state: P3LocalFillState, _ segment: P3LFSegment,
                         diagnostics wantDiagnostics: Bool = false) -> Result<(P3LocalFillState, P3LFDiagnostics), P3LFFailure> {
        let K = regionCount
        let target = segment.targetArea
        let a0 = totalArea.area(at: 0), a1 = totalArea.area(at: 1)
        guard target.isFinite, segment.h > 0, target >= a0 * (1 - 1e-12), target <= a1 * (1 + 1e-12),
              state.fill.count == K else { return .failure(.invalidTarget) }
        var diag = P3LFDiagnostics()
        diag.globalFill = globalFill(area: target)
        // uniform placement and skin leak: equal delta-f rule (2.4)
        if case .uniform = segment.mode, !variant.uniformViaSolve {
            let f1 = equalDeltaFill(state.fill, target: target)
            diag.uniformRule = true
            diag.residualRelative = abs(allocatedArea(f1) - target) / target
            var s = state; s.fill = f1; s.committedArea = target
            s.ventHold = target < allocatedArea(state.fill)
            return .success((s, diag))
        }
        var mode = segment.mode
        if case .uniform = segment.mode { mode = .rest } // R-LF12: uniform through the 2.6 solve with zero premium
        let isUniformSolve: Bool = { if case .uniform = segment.mode { return true } else { return false } }()
        // static quick check (2.6): no input and KKT satisfied at the start point
        if case .rest = mode, !isUniformSolve {
            let current = state.committedArea ?? allocatedArea(state.fill)
            if current == target {
                let F = globalFill(area: target)
                let L = laws(atGlobalFill: F)
                let off = returnOffsets(fills: state.fill, F: F, laws: L)
                let cp = state.restPremium ?? [Double](repeating: parameters.staticFriction, count: K)
                var lo = -Double.infinity, hi = Double.infinity
                for k in 0..<K {
                    let p = L[k].pressure(state.fill[k]) - off[k]
                    if state.fill[k] < 1 && !ventHeld(state, k, L) { hi = Swift.min(hi, p + cp[k]) }
                    if state.fill[k] > 0 { lo = Swift.max(lo, p - parameters.staticFriction) }
                }
                if lo <= hi + 1e-12 * Swift.max(1.0, abs(hi)) {
                    diag.quickCheckHit = true
                    return .success((state, diag))
                }
            }
        }
        let m = variant.noSubsteps ? 1 : Swift.max(1, Int((segment.h / parameters.hRef - 1e-9).rounded(.up)))
        let hs = segment.h / Double(m)
        let margins = convexityMargins(h: hs)
        diag.convexityMargin = margins.min()!
        if let bad = margins.firstIndex(where: { !($0 > 0) }) { return .failure(.nonConvex(region: bad, margin: margins[bad])) }
        diag.substeps = m
        var f = state.fill
        var cRest = state.restPremium
        let startArea = allocatedArea(state.fill)
        let q82Source: P3LFSource? = {
            guard variant.q82ConservativeTransport, !isUniformSolve else { return nil }
            if case let .inflate(source) = mode { return source }
            return nil
        }()
        let q82Solver = q82Source == nil ? nil : P3LFTransportAllocation(map: self, referenceSlitScale: variant.q82ReferenceSlitScale)
        for j in 1...m {
            let aj = j == m ? target : startArea + (target - startArea) * Double(j) / Double(m)
            let F = globalFill(area: aj)
            let L = laws(atGlobalFill: F)
            let fd = variant.noFade ? 1.0 : fade(F)
            let tau = parameters.staticFriction
            var cP = [Double](repeating: tau, count: K), cM = [Double](repeating: tau, count: K)
            var upper = [Double](repeating: 1, count: K), lower = [Double](repeating: 0, count: K)
            var D: [Double] = [], theta: [Double] = []
            switch mode {
            case let .inflate(s):
                D = distances(fills: f, source: s)
                let phi = premiumShape(D)
                theta = variant.noTrap ? [Double](repeating: 0, count: K) : trapWeights(fills: f, source: s)
                theta = terminalTrapWeights(theta, fills: f, source: s, laws: L)
                let base = (0..<K).map { parameters.premiumMax * fd * phi[$0] + tau }
                let gate = variant.noGate ? [Double](repeating: 0, count: K) : gatePremiums(fills: f, source: s, laws: L, premiums: base)
                let neckExtra = kappaNeckPremium(F: F)
                for k in 0..<K {
                    cP[k] = base[k] + fd * gate[k]
                    if partition.isNeck[k] { cP[k] += neckExtra }
                    if variant.binaryTrap { if theta[k] > 0 { upper[k] = f[k] } } else {
                        cP[k] += parameters.trapPremium * fade(F) * theta[k]
                    }
                }
                cRest = cP
            case let .deflate(s):
                D = distances(fills: f, source: s)
                let phi = premiumShape(D)
                theta = variant.noTrap ? [Double](repeating: 0, count: K) : trapWeights(fills: f, source: s)
                for k in 0..<K {
                    cM[k] = parameters.premiumMax * fd * phi[k] + tau
                    if variant.binaryTrap { if theta[k] > 0 { lower[k] = f[k] } } else {
                        cM[k] += parameters.trapPremium * fade(F) * theta[k]
                    }
                    // no blow-open while venting (2.8)
                    if !variant.allowOpenOnDeflate && L[k].hasPeak && f[k] < L[k].fValley { upper[k] = f[k] }
                }
            case .rest:
                if isUniformSolve {
                    cP = [Double](repeating: 0, count: K); cM = cP
                } else if let c = cRest { cP = c }
                // after a net venting the no-blow-open bound stays until the next inflation (review A6)
                if !isUniformSolve && state.ventHold && !variant.noVentHold {
                    for k in 0..<K where L[k].hasPeak && f[k] < L[k].fValley { upper[k] = f[k] }
                }
            case .uniform: break
            }
            if variant.freezeNeck {
                for nk in partition.neckRegions { upper[nk] = f[nk]; lower[nk] = f[nk] }
            }
            let off = isUniformSolve ? [Double](repeating: 0, count: K) : returnOffsets(fills: f, F: F, laws: L)
            let muh = (0..<K).map { mu[$0] * hs }
            let f1: [Double]
            let lam: Double
            let width: Double
            if let source = q82Source, let solver = q82Solver {
                guard let solution = solver.solveOneInflationStep(from: f, targetArea: aj, source: source, h: hs,
                                                                  shellFrontStep: parameters.bodyFrontStep) else {
                    return .failure(.bracket)
                }
                f1 = solution.fill
                lam = solution.sourcePressure
                width = solution.maximumStationarityResidual
                // The Q82 inflation objective omits legacy front and trap premiums, so do not carry those premiums into a
                // later rest segment through this state. The diagnostic path remains opt-in and inflation-only.
                cRest = nil
                if wantDiagnostics { diag.transportDissipation += solution.transport.dissipation }
            } else {
                guard let solution = solve(laws: L, offset: off, f0: f, target: aj, cP: cP, cM: cM, lower: lower, upper: upper,
                                           muh: muh) else {
                    return .failure(.bracket)
                }
                f1 = solution.0
                lam = solution.1
                width = solution.2
            }
            if wantDiagnostics && q82Source == nil {
                var diss = 0.0, rel = 0.0
                var dA = [Double](repeating: 0, count: K)
                for k in 0..<K {
                    dA[k] = L[k].area.area(at: f1[k]) - L[k].area.area(at: f[k])
                    diss += (dA[k] > 0 ? cP[k] : cM[k]) * abs(dA[k]) + dA[k] * dA[k] / (2 * muh[k])
                }
                // allocationRelease = J(alpha_pred) - J(alpha1), alpha_pred puts the increment on the source weights
                var w = [Double](repeating: 1.0 / Double(K), count: K)
                switch mode {
                case let .inflate(s), let .deflate(s): w = sourceWeights(s)
                default: break
                }
                let dTot = aj - allocatedArea(f)
                let base = (0..<K).map { L[$0].area.area(at: f[$0]) + dTot * w[$0] }
                let lowerArea = (0..<K).map { L[$0].area.area(at: lower[$0]) }
                let upperArea = (0..<K).map { L[$0].area.area(at: upper[$0]) }
                // Project the source-weight predictor onto the area-preserving box. A one-way carry can leave a
                // residual at the final region even when earlier regions have room, making release spuriously NaN.
                let bracketTolerance = 1e-12 * max(abs(aj), 1e-12)
                let sumLower = lowerArea.reduce(0, +), sumUpper = upperArea.reduce(0, +)
                let predictorFeasible = aj >= sumLower - bracketTolerance && aj <= sumUpper + bracketTolerance
                let projectedTarget = min(max(aj, sumLower), sumUpper)
                var shiftLo = (0..<K).map { lowerArea[$0] - base[$0] }.min() ?? 0
                var shiftHi = (0..<K).map { upperArea[$0] - base[$0] }.max() ?? 0
                func projected(_ shift: Double) -> [Double] {
                    (0..<K).map { min(max(base[$0] + shift, lowerArea[$0]), upperArea[$0]) }
                }
                if predictorFeasible {
                    for _ in 0..<80 {
                        let mid = 0.5 * (shiftLo + shiftHi)
                        if mid <= shiftLo || mid >= shiftHi { break }
                        if projected(mid).reduce(0, +) < projectedTarget { shiftLo = mid }
                        else { shiftHi = mid }
                    }
                }
                let atLo = projected(shiftLo), atHi = projected(shiftHi)
                let pred = abs(atLo.reduce(0, +) - aj) <= abs(atHi.reduce(0, +) - aj) ? atLo : atHi
                func J(_ fs: [Double]) -> Double {
                    var s = 0.0
                    for k in 0..<K {
                        let d = L[k].area.area(at: fs[k]) - L[k].area.area(at: f[k])
                        s += L[k].energy(from: f[k], to: fs[k]) - off[k] * d + (d > 0 ? cP[k] * d : -cM[k] * d) + d * d / (2 * muh[k])
                    }
                    return s
                }
                let fPred = (0..<K).map { L[$0].area.fill(forArea: pred[$0]) }
                rel = predictorFeasible && abs(pred.reduce(0, +) - aj) <= bracketTolerance
                    ? J(fPred) - J(f1) : .nan
                diag.dissipation += diss
                diag.release += rel
            }
            f = f1
            diag.lambda = lam
            diag.bracketWidth = width
            diag.premiumPlus = cP; diag.premiumMinus = cM; diag.theta = theta; diag.distance = D
        }
        diag.residualRelative = abs(allocatedArea(f) - target) / target
        var out = state
        out.fill = f
        out.restPremium = cRest
        out.committedArea = target
        switch mode {
        case let .inflate(s): out.lastSource = s; out.ventHold = false
        case let .deflate(s): out.lastSource = s; out.ventHold = true
        default: break
        }
        return .success((out, diag))
    }

    /// Region k held by the post-venting no-open bound in a rest segment (review A6).
    @inline(__always) func ventHeld(_ st: P3LocalFillState, _ k: Int, _ L: [P3LFRegionLaw]) -> Bool {
        st.ventHold && !variant.noVentHold && L[k].hasPeak && st.fill[k] < L[k].fValley
    }

    /// Standard-return offset (P3-D2a addition, see README): near and above the standard fill a region still closed on its
    /// low branch gets its pressure lowered by Pi_ret (1 - o_k) smoothstep(F; fadeLow, fadeHigh), a linear term of the
    /// segment problem (convexity unchanged), so that no small region stays stuck on the A branch at n_std. Zero for
    /// open regions and below fadeLow; the neck is exempt (its standard lies on its low branch by Q72).
    func returnOffsets(fills: [Double], F: Double, laws L: [P3LFRegionLaw]) -> [Double] {
        if variant.noReturn { return [Double](repeating: 0, count: regionCount) }
        let w = parameters.returnOffset * lfSmoothstep(F, parameters.fadeLow, parameters.fadeHigh)
        if w == 0 { return [Double](repeating: 0, count: regionCount) }
        return (0..<regionCount).map { k in L[k].isNeck || !L[k].hasPeak ? 0 : w * (1 - L[k].openness(fills[k])) }
    }

    func equalDeltaFill(_ f0: [Double], target: Double) -> [Double] {
        func area(_ d: Double) -> Double {
            var s = 0.0
            for k in regionOrder { s += laws[k].area.area(at: Swift.min(Swift.max(f0[k] + d, 0), 1)) }
            return s
        }
        var lo = -1.0, hi = 1.0
        for _ in 0..<parameters.bisectionIterationsCap {
            let mid = 0.5 * (lo + hi)
            if mid <= lo || mid >= hi { break }
            if area(mid) < target { lo = mid } else { hi = mid }
        }
        let d = abs(area(lo) - target) <= abs(area(hi) - target) ? lo : hi
        return f0.map { Swift.min(Swift.max($0 + d, 0), 1) }
    }

    /// One strictly convex allocation (2.6): bracketed search on Lambda over the monotone total response, safeguarded Newton
    /// per region, then an exact final distribution of the rounding residual over the free regions (index order).
    func solve(laws L: [P3LFRegionLaw], offset off: [Double], f0: [Double], target: Double, cP: [Double], cM: [Double],
               lower: [Double], upper: [Double], muh: [Double]) -> ([Double], Double, Double)? {
        let K = regionCount
        let p0 = (0..<K).map { L[$0].pressure(f0[$0]) - off[$0] }
        let a0 = (0..<K).map { L[$0].area.area(at: f0[$0]) }
        func g(_ k: Int, _ f: Double, _ t: Double) -> Double {
            L[k].pressure(f) - off[k] + (L[k].area.area(at: f) - a0[k]) / muh[k] - t
        }
        func dg(_ k: Int, _ f: Double) -> Double {
            L[k].pressureDerivative(f) + L[k].area.derivative(at: f) / muh[k]
        }
        func root(_ k: Int, _ a: Double, _ b: Double, _ t: Double) -> Double {
            var lo = a, hi = b
            var x = 0.5 * (lo + hi)
            for _ in 0..<100 {
                let gv = g(k, x, t)
                if gv < 0 { lo = x } else { hi = x }
                if hi - lo <= 1e-16 { break }
                let d = dg(k, x)
                var xn = d > 0 ? x - gv / d : 0.5 * (lo + hi)
                if !(xn > lo && xn < hi) { xn = 0.5 * (lo + hi) }
                if xn == x { break }
                x = xn
            }
            return x
        }
        func response(_ k: Int, _ lam: Double) -> Double {
            if lam > p0[k] + cP[k] && f0[k] < upper[k] {
                let t = lam - cP[k]
                if g(k, upper[k], t) <= 0 { return upper[k] }
                return root(k, f0[k], upper[k], t)
            }
            if lam < p0[k] - cM[k] && f0[k] > lower[k] {
                let t = lam + cM[k]
                if g(k, lower[k], t) >= 0 { return lower[k] }
                return root(k, lower[k], f0[k], t)
            }
            return f0[k]
        }
        let order = regionOrder
        func total(_ lam: Double) -> Double {
            var s = 0.0
            for k in order { s += L[k].area.area(at: response(k, lam)) }
            return s
        }
        var lo = Double.infinity, hi = -Double.infinity
        for k in 0..<K {
            lo = Swift.min(lo, g(k, lower[k], 0) - cM[k])
            hi = Swift.max(hi, g(k, upper[k], 0) + cP[k])
        }
        lo -= 1; hi += 1
        var tLo = total(lo), tHi = total(hi)
        if !(tLo <= target * (1 + 1e-13) && tHi >= target * (1 - 1e-13)) { return nil }
        // bracketed Illinois (regula falsi) on the continuous monotone total, with a bisection step every third iteration
        // and a fixed iteration cap; stops at a 1e-13 relative bracket or an exact hit (deterministic, no tolerance race)
        var side = 0
        for it in 0..<parameters.bisectionIterationsCap {
            if hi - lo <= 1e-13 * Swift.max(1.0, abs(lo), abs(hi)) { break }
            var mid: Double
            if it % 3 == 2 || tHi == tLo { mid = 0.5 * (lo + hi) } else {
                mid = lo + (target - tLo) * (hi - lo) / (tHi - tLo)
                if !(mid > lo && mid < hi) { mid = 0.5 * (lo + hi) }
            }
            if mid <= lo || mid >= hi { break }
            let tm = total(mid)
            if tm == target { lo = mid; hi = mid; tLo = tm; tHi = tm; break }
            if tm < target {
                lo = mid; tLo = tm
                if side == -1 { tHi = target + 0.5 * (tHi - target) }
                side = -1
            } else {
                hi = mid; tHi = tm
                if side == 1 { tLo = target - 0.5 * (target - tLo) }
                side = 1
            }
        }
        let lam = 0.5 * (lo + hi)
        var f = (0..<K).map { response($0, lam) }
        // exact constraint: distribute the residual over the regions that respond inside the final bracket
        for _ in 0..<3 {
            var sum = 0.0
            for k in order { sum += L[k].area.area(at: f[k]) }
            let r = target - sum
            if r == 0 { break }
            var free: [Int] = []
            for k in order where f[k] > lower[k] && f[k] < upper[k] && response(k, lo) != response(k, hi) { free.append(k) }
            if free.isEmpty { for k in order where (r > 0 ? f[k] < upper[k] : f[k] > lower[k]) { free.append(k) } }
            if free.isEmpty { break }
            if variant.hashOrder {
                // R-LF11: the whole residual to the first region of the hash order
                let k = free[0]
                f[k] = Swift.min(Swift.max(L[k].area.fill(forArea: L[k].area.area(at: f[k]) + r), lower[k]), upper[k])
                continue
            }
            var ws: [Double] = []
            for k in free {
                let pa = L[k].pressureDerivative(f[k]) / Swift.max(L[k].area.derivative(at: f[k]), 1e-300)
                ws.append(1.0 / Swift.max(pa + 1.0 / muh[k], 1e-300))
            }
            let wsum = ws.reduce(0, +)
            for (i, k) in free.enumerated() {
                let na = L[k].area.area(at: f[k]) + r * ws[i] / wsum
                f[k] = Swift.min(Swift.max(L[k].area.fill(forArea: na), lower[k]), upper[k])
            }
        }
        return (f, lam, hi - lo)
    }

    // MARK: per-vertex fill and uniform shift delta (3.1)

    public struct VertexFill: Sendable {
        public var fills: [Double]
        public var delta: Double
        public var residualRelative: Double
        public var bracketOK: Bool
    }

    public func netArea(vertexFills fv: [Double]) -> Double {
        let m = mesh
        var s = 0.0
        for t in m.triangles {
            let a = m.rawPosition(t[0], fill: fv[t[0]]), b = m.rawPosition(t[1], fill: fv[t[1]]), c = m.rawPosition(t[2], fill: fv[t[2]])
            s += 0.5 * Vec2.cross(b - a, c - a)
        }
        return s
    }

    public func baseVertexFills(_ fills: [Double]) -> [Double] {
        partition.omega.map { entries in entries.reduce(0.0) { $0 + $1.1 * fills[$1.0] } }
    }

    /// f_i = clip(sum_k omega_ik f_k + delta, 0, 1) with delta such that sum_t A_t(X_raw(f)) = target (bisection).
    public func vertexFill(_ fills: [Double], target: Double) -> VertexFill {
        let base = baseVertexFills(fills)
        if variant.noDelta {
            let a = netArea(vertexFills: base)
            return VertexFill(fills: base, delta: 0, residualRelative: abs(a - target) / target, bracketOK: true)
        }
        func S(_ d: Double) -> Double { netArea(vertexFills: base.map { Swift.min(Swift.max($0 + d, 0), 1) }) }
        var lo = -1.0, hi = 1.0
        let ok = S(lo) <= target && S(hi) >= target
        if ok {
            for _ in 0..<200 {
                let mid = 0.5 * (lo + hi)
                if mid <= lo || mid >= hi { break }
                if S(mid) < target { lo = mid } else { hi = mid }
            }
        }
        let d = abs(S(lo) - target) <= abs(S(hi) - target) ? lo : hi
        let fv = base.map { Swift.min(Swift.max($0 + d, 0), 1) }
        return VertexFill(fills: fv, delta: d, residualRelative: abs(netArea(vertexFills: fv) - target) / target, bracketOK: ok)
    }

    public func rawPositions(vertexFills fv: [Double]) -> [Vec2] {
        (0..<mesh.vertexCount).map { mesh.rawPosition($0, fill: fv[$0]) }
    }
}

extension P3LFParameters {
    var bisectionIterationsCap: Int { 200 }
}

// MARK: - Precomputed event table (2.10)

public struct P3LFEvent: Sendable {
    public var region: Int
    /// First time the region passes its own peak half way to the valley (openness o_k >= 0.5): the blow-open.
    public var time: Double
    public var globalFill: Double
    /// First time f^lambda > 0.2 (the gate unit of LF4 to LF6).
    public var timeLambdaFill: Double?
    public var rank: Int
}

public extension P3LocalFillMap {
    /// From the deflated state through the nozzle with a linear area ramp to the standard area in `seconds` (h = 1/240,
    /// then 2 s rest): per region the blow-open time, its global fill and rank. Preview and oracle only; the runtime
    /// always continues from the committed state.
    func eventTable(seconds: Double = 10.0, h: Double = 1.0 / 240.0) -> [P3LFEvent] {
        var st = uniformState(fill: 0)
        let a0 = totalArea.area(at: 0), aS = totalArea.area(at: 0.5)
        let steps = Int((seconds / h).rounded())
        var first = [Double?](repeating: nil, count: regionCount)
        var firstL = [Double?](repeating: nil, count: regionCount)
        var firstF = [Double](repeating: 0, count: regionCount)
        for i in 1...(steps + Int(2.0 / h)) {
            let t = Double(i) * h
            let a = i <= steps ? a0 + (aS - a0) * Double(i) / Double(steps) : aS
            let mode: P3LFMode = i <= steps ? .inflate(nozzle) : .rest
            guard case let .success((s, _)) = allocate(st, P3LFSegment(targetArea: a, h: h, mode: mode)) else { break }
            st = s
            for k in 0..<regionCount {
                if first[k] == nil && laws[k].openness(st.fill[k]) >= 0.5 { first[k] = t; firstF[k] = globalFill(area: a) }
                if firstL[k] == nil && laws[k].lambdaLinearFill(st.fill[k]) > 0.2 { firstL[k] = t }
            }
        }
        let order = (0..<regionCount).sorted {
            let a = first[$0] ?? .infinity, b = first[$1] ?? .infinity
            return a < b || (a == b && $0 < $1)
        }
        return order.enumerated().map { P3LFEvent(region: $0.element, time: first[$0.element] ?? .infinity,
                                                   globalFill: firstF[$0.element], timeLambdaFill: firstL[$0.element], rank: $0.offset) }
    }
}
