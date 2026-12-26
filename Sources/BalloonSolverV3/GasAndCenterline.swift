import Foundation
import BalloonCore

/// Single-cavity 3D-equivalent gas model + optional 1D Hagen-Poiseuille axial pressure diffusion
/// (for elongated shapes like `notes`) + hole saddle-curvature pressure coupling & collapse barrier (`donut` / `treble`).
public struct GasCavityModel: Sendable {
    public let cV: Double = PhysicsConstants.areaToVolumeCoefficient
    public let pEnv: Double = PhysicsConstants.standardAtmosphere
    public let rt: Double = PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature
    public let depthEff: Double = 0.08

    /// Saddle-curvature pressure reduction factor on CW hole loops (0..0.35 prevents naive hole collapse).
    public var holePressureCoupling: Double = 0.24
    /// Minimum allowed hole area fraction relative to inflated rest hole area.
    public var minHoleAreaFraction: Double = 0.35
    public var holeBarrierStiffness: Double = 4.0e4
    public var frozenBodyAreaScale: Double = 1.0

    // 1D Centerline Hagen-Poiseuille diffusion state (empty for compact shapes)
    public let centerline: [CenterlineNode]
    public var vertexToNode: [Int]
    public var nodeMoles: [Double]
    public var nodePressures: [Double]
    public var nodeBulkK: [Double]
    public var nodeGradA: [[SIMD2<Double>]]
    public var nodeRefPos: [SIMD2<Double>]
    public var nodeRefDp: [Double]
    public var nodeArea: [Double]
    public var nodeVolumeFrac: [Double]
    public let restVolumeFrac: [Double]

    // Thomas solver scratch
    private var thA: [Double] = []
    private var thB: [Double] = []
    private var thC: [Double] = []
    private var thD: [Double] = []

    public init(vertexCount: Int, centerline: [CenterlineNode], initialMoles: Double) {
        self.centerline = centerline
        let m = centerline.count
        var v2n = [Int](repeating: 0, count: vertexCount)
        for (ni, nd) in centerline.enumerated() {
            for vi in nd.vertexIndices where vi < vertexCount {
                v2n[vi] = ni
            }
        }
        self.vertexToNode = v2n
        if m >= 2 {
            // Distribute initial moles proportionally to rest cross-section r_eff^2
            var weights = [Double](repeating: 1.0, count: m)
            var wSum = 0.0
            for k in 0..<m {
                let r = centerline[k].restRadius
                let w = max(1e-8, r * r)
                weights[k] = w
                wSum += w
            }
            self.nodeMoles = weights.map { initialMoles * ($0 / wSum) }
            let restVF = weights.map { $0 / wSum }
            self.restVolumeFrac = restVF
            self.nodeVolumeFrac = restVF
            self.nodePressures = [Double](repeating: pEnv, count: m)
            self.nodeBulkK = [Double](repeating: 0.0, count: m)
            self.nodeGradA = [[SIMD2<Double>]](repeating: [SIMD2<Double>](repeating: .zero, count: vertexCount), count: m)
            self.nodeRefPos = [SIMD2<Double>](repeating: .zero, count: vertexCount)
            self.nodeRefDp = [Double](repeating: 0.0, count: m)
            self.nodeArea = [Double](repeating: 0.0, count: m)
            self.thA = [Double](repeating: 0.0, count: m)
            self.thB = [Double](repeating: 0.0, count: m)
            self.thC = [Double](repeating: 0.0, count: m)
            self.thD = [Double](repeating: 0.0, count: m)
        } else {
            self.nodeMoles = []
            self.restVolumeFrac = []
            self.nodeVolumeFrac = []
            self.nodePressures = []
            self.nodeBulkK = []
            self.nodeGradA = []
            self.nodeRefPos = []
            self.nodeRefDp = []
            self.nodeArea = []
        }
    }

    public mutating func setTotalMoles(_ total: Double, aroundNode preferredNode: Int? = nil) {
        let m = nodeMoles.count
        guard m >= 2 else { return }
        let curSum = nodeMoles.reduce(0.0, +)
        if let target = preferredNode, target >= 0 && target < m && total > curSum {
            // Inject added gas smoothly into the injection orifice node + immediate neighbor
            let add = total - curSum
            let nbr = target + 1 < m ? target + 1 : (target - 1 >= 0 ? target - 1 : target)
            nodeMoles[target] += 0.60 * add
            nodeMoles[nbr] += 0.40 * add
        } else if curSum > 1e-12 {
            let ratio = total / curSum
            for k in 0..<m { nodeMoles[k] *= ratio }
        } else {
            let share = total / Double(m)
            for k in 0..<m { nodeMoles[k] = share }
        }
    }

    /// Semi-implicit 1D Hagen-Poiseuille pressure diffusion across centerline conduits (`kappa ~ r_eff^4`).
    /// Strictly conserves total moles `sum(nodeMoles) == totalMoles`.
    public mutating func stepDiffusion(
        positions: [SIMD2<Double>],
        outerCount: Int,
        dt: Double,
        totalMoles: Double
    ) {
        let m = centerline.count
        guard m >= 2 else { return }

        // 1. Measure current effective radius `r_eff` & local sub-volume per node
        var rEff = [Double](repeating: 0.002, count: m)
        var cap = [Double](repeating: 1e-7, count: m)
        var sumCap = 0.0
        for k in 0..<m {
            let ids = centerline[k].vertexIndices
            if ids.isEmpty { continue }
            var c = SIMD2<Double>.zero
            for vi in ids { c += positions[vi] }
            c *= 1.0 / Double(ids.count)
            var rSum = 0.0
            for vi in ids {
                let d = positions[vi] - c
                rSum += sqrt(d.x * d.x + d.y * d.y)
            }
            let r = max(0.0007, rSum / Double(ids.count))
            rEff[k] = r
            // Local compliance/volume capacity scales smoothly with cross-sectional area
            let vLocal = max(1e-7, r * r * r)
            cap[k] = vLocal
            sumCap += vLocal
        }
        for k in 0..<m {
            let dynFrac = cap[k] / max(sumCap, 1e-12)
            nodeVolumeFrac[k] = 0.85 * restVolumeFrac[k] + 0.15 * dynFrac
        }

        // 2. Conductance kappa_{k+1/2} proportional to r_eff^4 (smooth orifice/stem floor prevents end-chamber pinch blisters)
        let condScale = 2.0e7
        var kappa = [Double](repeating: 0.0, count: m - 1)
        for k in 0..<(m - 1) {
            let rChan = max(0.011, 0.5 * (rEff[k] + rEff[k + 1]))
            let r4 = rChan * rChan * rChan * rChan
            let dist = max(centerline[k].position.distance(to: Vector2(x: centerline[k + 1].position.x, y: centerline[k + 1].position.y)), 0.005)
            kappa[k] = condScale * (r4 / dist)
        }

        // 3. Semi-implicit backward Euler diffusion on relative density q_k = n_k / vFrac_k:
        // (vFrac_k) * (q_k^{n+1} - q_k^n)/dt = kappa_{k-1/2}(q_{k-1} - q_k) + kappa_{k+1/2}(q_{k+1} - q_k)
        for k in 0..<m {
            let vf = max(nodeVolumeFrac[k], 1e-5)
            let kLeft = k > 0 ? kappa[k - 1] : 0.0
            let kRight = k + 1 < m ? kappa[k] : 0.0
            thA[k] = -dt * kLeft
            thB[k] = vf + dt * (kLeft + kRight)
            thC[k] = -dt * kRight
            thD[k] = nodeMoles[k]
        }

        // Thomas tridiagonal solve
        for k in 1..<m {
            let w = thA[k] / max(thB[k - 1], 1e-15)
            thB[k] -= w * thC[k - 1]
            thD[k] -= w * thD[k - 1]
        }
        var q = [Double](repeating: 0.0, count: m)
        q[m - 1] = thD[m - 1] / max(thB[m - 1], 1e-15)
        for k in stride(from: m - 2, through: 0, by: -1) {
            q[k] = (thD[k] - thC[k] * q[k + 1]) / max(thB[k], 1e-15)
        }

        var sumNew = 0.0
        for k in 0..<m {
            nodeMoles[k] = max(1e-10, q[k] * nodeVolumeFrac[k])
            sumNew += nodeMoles[k]
        }
        if sumNew > 1e-12 {
            let corr = totalMoles / sumNew
            for k in 0..<m { nodeMoles[k] *= corr }
        }
        // Keep nodePressures live so snapshot diagnostics reflect current centerline pressure state.
        let totalVol3D = max(1e-6, sumCap * (4.0 * Double.pi / 3.0))
        if nodePressures.count != m {
            nodePressures = [Double](repeating: pEnv, count: m)
        }
        for k in 0..<m {
            let localV = max(1e-7, totalVol3D * max(nodeVolumeFrac[k], 1e-4))
            let pIdeal = (nodeMoles[k] * rt) / localV
            nodePressures[k] = pIdeal.isFinite ? max(pEnv, pIdeal) : pEnv
        }
        _ = outerCount
    }

}
