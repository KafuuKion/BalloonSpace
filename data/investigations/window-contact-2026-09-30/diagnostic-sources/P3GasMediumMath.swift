import Foundation

// Phase 3 P3-M pure math, gas and medium side (design docs/handoff/v2-world-phase3-design-2026-09-23.md D.2, E.2, F.2,
// M7, M13, C12 to C14). Not wired into World: a later batch (P3-D1, P3-E2) builds these values per cell at asset
// registration and per segment. Compiled together with Kernel.swift for Vec2.

public enum P3GasConstants {
    public static let gasConstant = 8.314_462_618 // J/(mol K), 1.x PhysicsConstants.gasConstant
    public static let temperature = 293.15 // K, 1.x PhysicsConstants.environmentTemperature
    public static let standardAtmosphere = 101_325.0 // Pa
    /// Constant reference of the chemical potential mu = RT ln(P / p_ref); differences never depend on it (C12).
    public static let referencePressure = 101_325.0 // Pa
    /// Uniform fill grid of the table (65 points, the 1.x area table resolution); breakpoints are added to it.
    public static let tableIntervals = 64
    /// Relative half width delta_s of the Hermite band that makes g_k(n) C1 at the limit moles N_k(1) (M13).
    public static let limitBlendFraction = 0.02
    /// Declared lower bound of the gas volume of a chamber that liquid fills to its limit volume (D.2).
    public static let minimumGasVolumeFraction = 1e-3
    public static var rt: Double { gasConstant * temperature }
}

/// 1.x membrane tension law T(lambda) (LatexLaw.tension with hardeningClamped) and its derivative.
public struct P3LatexLaw: Sendable, Equatable {
    public var c1: Double
    public var c2: Double
    public var t0: Double
    public var lambdaMax: Double
    public var hardenExponent: Double
    public static let hardeningClamp = 0.999

    public init(c1: Double, c2: Double, t0: Double, lambdaMax: Double, hardenExponent: Double) {
        self.c1 = c1
        self.c2 = c2
        self.t0 = t0
        self.lambdaMax = lambdaMax
        self.hardenExponent = hardenExponent
    }

    /// Same calibration as 1.x LatexLaw.calibrated (BalloonCalibration: 2.8 g latex, 930 kg/m^3, 70 x 75 mm flat body,
    /// 135 mm total length, 24 mm neck, 12 to 16 inch silhouette).
    public static var calibrated: P3LatexLaw {
        let bodyWidth = 0.070, bodyLength = 0.075, totalLength = 0.135, neckWidth = 0.024
        let unstretchedAreaTwoLayers = 2.0 * (Double.pi / 4.0 * bodyLength * bodyWidth + (totalLength - bodyLength) * neckWidth)
        return P3LatexLaw(c1: 0.18e6, c2: 0.018e6, t0: 2.8e-3 / 930.0 / unstretchedAreaTwoLayers,
                          lambdaMax: 16.0 * 0.0254 / bodyWidth, hardenExponent: 4.0)
    }

    /// Stretch at which the hardening argument reaches the clamp; T is only C0 there.
    public var clampLambda: Double { sqrt(1.0 + Self.hardeningClamp * (lambdaMax * lambdaMax - 1.0)) }

    public func tension(_ lambda: Double) -> Double {
        if lambda <= 1.0 { return 0.0 }
        return 2.0 * t0 * (c1 + c2 * lambda * lambda) * (1.0 - pow(lambda, -6.0)) * hardening(lambda)
    }

    /// dT/dlambda; the right derivative at the kinks lambda = 1 and the hardening clamp.
    public func tensionDerivative(_ lambda: Double) -> Double {
        if lambda <= 1.0 { return 0.0 }
        let span = lambdaMax * lambdaMax - 1.0
        let x = (lambda * lambda - 1.0) / span
        let h = hardening(lambda)
        var dh = 0.0
        if x > 0.0 && x < Self.hardeningClamp {
            let xm = pow(x, hardenExponent)
            dh = hardenExponent * pow(x, hardenExponent - 1.0) * (2.0 * lambda / span) / ((1.0 - xm) * (1.0 - xm))
        }
        let a = c1 + c2 * lambda * lambda
        let b = 1.0 - pow(lambda, -6.0)
        return 2.0 * t0 * (2.0 * c2 * lambda * b * h + a * 6.0 * pow(lambda, -7.0) * h + a * b * dh)
    }

    private func hardening(_ lambda: Double) -> Double {
        var x = (lambda * lambda - 1.0) / (lambdaMax * lambdaMax - 1.0)
        if x <= 0 { return 1.0 }
        x = min(x, Self.hardeningClamp)
        return 1.0 / (1.0 - pow(x, hardenExponent))
    }
}

/// Response tension ratio k_r(s) = 10^((50 - s)/25) (1 - smoothstep((s - 95)/5)) of design F.2: 1 at s = 50, 0 at s = 100.
public enum P3SoftnessResponse {
    public static let freezeThreshold = 5.0
    public static let rigidMaterialRatio = 100.0

    public static func responseTensionRatio(_ softness: Double) -> Double {
        let x = min(max((softness - 95.0) / 5.0, 0.0), 1.0)
        return pow(10.0, (50.0 - softness) / 25.0) * (1.0 - x * x * (3.0 - 2.0 * x))
    }

    /// The Q27 curve, normalized to one at the legacy s=50 state.
    public static func materialModulusRatio(_ softness: Double) -> Double {
        pow(10.0, (50.0 - softness) / 100.0)
    }

    /// Continuous target for the command-time frozen reference.
    public static func frozenMix(_ softness: Double) -> Double {
        let x = min(max((freezeThreshold - softness) / freezeThreshold, 0.0), 1.0)
        return x * x * (3.0 - 2.0 * x)
    }
}

/// Signed area along the author raw keyframe path (Kernel InflationReferenceGeometry.positions): positions interpolate
/// linearly deflated to normal on f in [0, 0.5) and normal to max on [0.5, 1], so the area of every loop set is a
/// quadratic in the local parameter t on each piece.
public struct P3KeyframeAreaCurve: Sendable {
    /// (c0, c1, c2) per piece, A = c0 + c1 t + c2 t^2.
    public let pieces: [(Double, Double, Double)]

    /// `loops` are oriented index loops (counter-clockwise positive); a chamber polygon is one loop of its vertex IDs,
    /// a whole cell is its outer ring and holes (holes clockwise).
    public init(deflated: [Vec2], normal: [Vec2], max: [Vec2], loops: [[Int]]) {
        func coefficients(_ from: [Vec2], _ to: [Vec2]) -> (Double, Double, Double) {
            var c0 = 0.0, c1 = 0.0, c2 = 0.0
            for loop in loops {
                for k in loop.indices {
                    let i = loop[k], j = loop[(k + 1) % loop.count]
                    let pi = from[i], pj = from[j]
                    let di = to[i] - pi, dj = to[j] - pj
                    c0 += pi.x * pj.y - pj.x * pi.y
                    c1 += Vec2.cross(pi, dj) + Vec2.cross(di, pj)
                    c2 += Vec2.cross(di, dj)
                }
            }
            return (0.5 * c0, 0.5 * c1, 0.5 * c2)
        }
        pieces = [coefficients(deflated, normal), coefficients(normal, max)]
    }

    private func local(_ fill: Double) -> (Int, Double) {
        let f = min(max(fill, 0.0), 1.0)
        return f < 0.5 ? (0, f / 0.5) : (1, (f - 0.5) / 0.5)
    }

    public func area(at fill: Double) -> Double {
        let (p, t) = local(fill)
        let c = pieces[p]
        return c.0 + t * (c.1 + t * c.2)
    }

    /// dA/df (the right derivative at f = 0.5, where the raw path has a kink).
    public func derivative(at fill: Double) -> Double {
        let (p, t) = local(fill)
        let c = pieces[p]
        return 2.0 * (c.1 + 2.0 * t * c.2)
    }

    /// Fill values in (0, 1) where the area equals `value` (roots of the two quadratics).
    public func fills(whereAreaIs value: Double) -> [Double] {
        var out: [Double] = []
        for (p, c) in pieces.enumerated() {
            let a = c.2, b = c.1, cc = c.0 - value
            var roots: [Double] = []
            if abs(a) < 1e-300 {
                if abs(b) > 0 { roots.append(-cc / b) }
            } else {
                let disc = b * b - 4.0 * a * cc
                if disc >= 0 {
                    let q = -0.5 * (b + (b >= 0 ? 1.0 : -1.0) * sqrt(disc))
                    if q != 0 { roots.append(cc / q) }
                    roots.append(q / a)
                }
            }
            for t in roots where t > 0 && t < 1 { out.append(0.5 * Double(p) + 0.5 * t) }
        }
        return out.sorted()
    }
}

/// 1.x Region area-to-volume models (Region.volume): blob V = c'(A - A_defl)^1.5, tube V = pi/2 (A - A_defl)^2 / l_std.
public enum P3VolumeModel: Sendable {
    case blob(coefficient: Double)
    case tube(standardMembraneLength: Double)
}

/// Declared response constants of one cell (the 1.x chamber that holds its gas) plus the 2.x cell target area.
/// The constants are the 1.x construction values (MeshInstantiation.makeRegions and GasNetwork.init: A_defl, l0,
/// thickness alignment, volume model); porting their derivation into asset registration is P3-D1.
///
/// SSF-Q67 batch (local-fill design 2.13, gate LF0c): `stretchArea` is the chamber area table A~(f) on the key frames
/// (D, N, M_SSF) without the Q67 neck term (M_SSF = max - maxNeckDisplacement); it equals `chamberArea` bitwise for
/// f <= 0.5 and for an asset without the neck term (the default when it is not given). The membrane pressure is taken
/// entirely on A~: lambda(f) = sqrt(A~(f) / A_defl), perimeter l0 lambda and the Laplace denominator A~(f), so dP(f) is
/// the one of the asset without the neck term; the volume and the chamber / cell area rows keep the actual areas
/// (`chamberArea`, `targetArea`). The fill interfaces (`lambda(fill:)`, `membranePressure(fill:)`) are the ones to use,
/// since one fill has two areas; the area interfaces stay for the 1.x comparisons.
public struct P3ChamberResponse: Sendable {
    public var chamberArea: P3KeyframeAreaCurve
    /// A~(f): the chamber area without the Q67 neck term (pressure side); equal to `chamberArea` when not given.
    public var stretchArea: P3KeyframeAreaCurve
    public var targetArea: P3KeyframeAreaCurve
    public var deflatedArea: Double
    public var perimeter0: Double
    public var thicknessScale: Double
    public var volumeModel: P3VolumeModel
    public var law: P3LatexLaw

    public init(chamberArea: P3KeyframeAreaCurve, targetArea: P3KeyframeAreaCurve, deflatedArea: Double,
                perimeter0: Double, thicknessScale: Double, volumeModel: P3VolumeModel, law: P3LatexLaw,
                stretchArea: P3KeyframeAreaCurve? = nil) {
        self.chamberArea = chamberArea
        self.stretchArea = stretchArea ?? chamberArea
        self.targetArea = targetArea
        self.deflatedArea = deflatedArea
        self.perimeter0 = perimeter0
        self.thicknessScale = thicknessScale
        self.volumeModel = volumeModel
        self.law = law
    }

    /// Reference self-similar stretch lambda = sqrt(A / A_defl) (1.x molesForEquilibrium and tube equilibriumArea).
    public func lambda(area: Double) -> Double { (area / deflatedArea).squareRoot() }

    /// lambda(f) = sqrt(A~(f) / A_defl) on the table without the neck term (SSF-Q67).
    public func lambda(fill: Double) -> Double { lambda(area: stretchArea.area(at: fill)) }

    /// Membrane overpressure at the fill f, taken on A~(f) (SSF-Q67): T(lambda(f)) k_t l0 lambda(f) / A~(f), Pa.
    public func membranePressure(fill: Double) -> Double { membranePressure(area: stretchArea.area(at: fill)) }

    /// d(membranePressure(fill:))/df = (dP/dA)(A~(f)) dA~/df, the right derivative at f = 0.5.
    public func membranePressureFillDerivative(fill: Double) -> Double {
        membranePressureDerivative(area: stretchArea.area(at: fill)) * stretchArea.derivative(at: fill)
    }

    /// Membrane overpressure T(lambda) k_t l0 lambda / A at the chamber area A (1.x membranePressure), Pa.
    public func membranePressure(area: Double) -> Double {
        let lam = lambda(area: area)
        if lam <= 1.0 { return 0.0 }
        return law.tension(lam) * thicknessScale * (perimeter0 * lam) / area
    }

    /// d(membranePressure)/dA = k_t l0 lambda (lambda T' - T) / (2 A^2).
    public func membranePressureDerivative(area: Double) -> Double {
        let lam = lambda(area: area)
        if lam <= 1.0 { return 0.0 }
        return thicknessScale * perimeter0 * lam * (lam * law.tensionDerivative(lam) - law.tension(lam)) / (2.0 * area * area)
    }

    public func volume(area: Double) -> Double {
        switch volumeModel {
        case let .blob(coefficient): return coefficient * pow(max(area - deflatedArea, 0.0), 1.5)
        case let .tube(length):
            let d = max(area - deflatedArea, 0.0)
            return Double.pi / 2.0 * d * d / length
        }
    }

    public func volumeDerivative(area: Double) -> Double {
        let d = max(area - deflatedArea, 0.0)
        switch volumeModel {
        case let .blob(coefficient): return 1.5 * coefficient * d.squareRoot()
        case let .tube(length): return Double.pi * d / length
        }
    }

    public func volume(fill: Double) -> Double { volume(area: chamberArea.area(at: fill)) }

    /// N_k(f) = P_eq(f) (V_k(f) - V_L) / RT for given conditions (no branch logic).
    public func equilibriumMoles(fill: Double, tensionRatio: Double, ambientPressure: Double, liquidVolume: Double) -> Double {
        let a = chamberArea.area(at: fill)
        return (ambientPressure + tensionRatio * membranePressure(fill: fill)) * (volume(area: a) - liquidVolume) / P3GasConstants.rt
    }

    /// Fixed standard moles n_std = N_k(0.5; s = 50, standard air, V_L = 0) (C14, 1.x standardMolesPerChamber).
    public var standardMoles: Double {
        equilibriumMoles(fill: 0.5, tensionRatio: 1.0, ambientPressure: P3GasConstants.standardAtmosphere, liquidVolume: 0)
    }

    /// Fixed limit moles n_max = N_k(1; s = 50, standard air, V_L = 0) (C14).
    public var limitMoles: Double {
        equilibriumMoles(fill: 1.0, tensionRatio: 1.0, ambientPressure: P3GasConstants.standardAtmosphere, liquidVolume: 0)
    }

    /// V_k(0.5), the standard volume of the occupancy measure (1.x targetVolume(.standard)).
    public var standardVolume: Double { volume(fill: 0.5) }

    /// Fill breakpoints where the response has a kink: lambda = 1 and the hardening clamp (on A~, SSF-Q67).
    func kinkFills() -> [Double] {
        let clamp = law.clampLambda
        return stretchArea.fills(whereAreaIs: deflatedArea) + stretchArea.fills(whereAreaIs: deflatedArea * clamp * clamp)
    }
}

public enum P3GasBranch: String, Sendable {
    /// n < N_k(f_L): the membrane stays at f_L, gas at fixed volume V_k(f_L) - V_L.
    case belowDeflated
    /// N_k(f_L) <= n <= N_k(1): f = Phi_k(n), P = P_eq(f).
    case normal
    /// n > N_k(1): the membrane stops at the limit form, fixed-volume ideal gas.
    case limit
}

public struct P3CellGasState: Sendable {
    public var branch: P3GasBranch
    public var fill: Double
    /// Total gas pressure P_k(n), Pa.
    public var pressure: Double
    /// mu_k^eq(n) = RT ln(P_k / p_ref), J/mol.
    public var chemicalPotential: Double
    /// d mu / dn, J/mol^2.
    public var chemicalPotentialDerivative: Double
    /// Cell target area g_k(n), m^2 (Hermite-blended to the limit area near N_k(1)).
    public var targetArea: Double
    /// d g_k / dn, m^2/mol.
    public var targetAreaDerivative: Double
    /// Cell potential G_k(n) with G_k' = mu_k^eq, J (constant chosen as G_k(0) = 0 where n = 0 is reachable).
    public var potential: Double
}

/// Declared fill response map of one cell for given softness, ambient pressure and liquid volume (design D.2 and M13):
/// the table of N_k(f), its inverse Phi_k, the three branches, the chemical potential and the cell potential G_k.
public struct P3FillMap: Sendable {
    public let response: P3ChamberResponse
    public let tensionRatio: Double
    public let ambientPressure: Double
    public let liquidVolume: Double
    /// Lower end f_L of the normal branch: the largest fill whose chamber volume does not exceed V_L.
    public let liquidFill: Double
    public let nodes: [Double]
    public let nodeMoles: [Double]
    /// G at the nodes (cumulative Gauss-Legendre quadrature of mu dN).
    public let nodePotential: [Double]
    /// Gas volume of the below-deflated branch, nil when that branch is empty (N_k(f_L) = 0).
    public let belowGasVolume: Double?
    public let limitGasVolume: Double
    public let blendStart: Double
    public let blendEnd: Double
    private let blendStartArea: Double
    private let blendStartSlope: Double
    private let limitArea: Double

    public var lowerMoles: Double { nodeMoles[0] }
    public var limitMoles: Double { nodeMoles[nodeMoles.count - 1] }

    public init(response: P3ChamberResponse, softness: Double, ambientPressure: Double, liquidVolume: Double) {
        self.init(response: response, tensionRatio: P3SoftnessResponse.responseTensionRatio(softness),
                  ambientPressure: ambientPressure, liquidVolume: liquidVolume)
    }

    public init(response: P3ChamberResponse, tensionRatio: Double, ambientPressure: Double, liquidVolume: Double) {
        self.response = response
        self.tensionRatio = tensionRatio
        self.ambientPressure = ambientPressure
        self.liquidVolume = liquidVolume
        // f_L: V_k(f) is nondecreasing on the raw path, so bisect V(f) <= V_L.
        let fL: Double
        if response.volume(fill: 1.0) <= liquidVolume {
            fL = 1.0
        } else if response.volume(fill: 0.0) > liquidVolume {
            fL = 0.0
        } else {
            var lo = 0.0, hi = 1.0
            for _ in 0..<200 {
                let mid = 0.5 * (lo + hi)
                if mid <= lo || mid >= hi { break }
                if response.volume(fill: mid) <= liquidVolume { lo = mid } else { hi = mid }
            }
            fL = lo
        }
        liquidFill = fL
        var grid = Set<Double>()
        grid.insert(fL)
        grid.insert(1.0)
        for i in 0...P3GasConstants.tableIntervals {
            let f = Double(i) / Double(P3GasConstants.tableIntervals)
            if f > fL { grid.insert(f) }
        }
        for f in response.kinkFills() where f > fL && f < 1.0 { grid.insert(f) }
        let sortedNodes = grid.sorted()
        nodes = sortedNodes
        let moles = sortedNodes.map { f -> Double in
            max(response.equilibriumMoles(fill: f, tensionRatio: tensionRatio, ambientPressure: ambientPressure,
                                          liquidVolume: liquidVolume), 0.0)
        }
        nodeMoles = moles
        let lowVolume = response.volume(fill: fL) - liquidVolume
        belowGasVolume = moles[0] > 0 && lowVolume > 0 ? lowVolume : nil
        let limitVolume = response.volume(fill: 1.0) - liquidVolume
        limitGasVolume = limitVolume > 0 ? limitVolume : P3GasConstants.minimumGasVolumeFraction * response.volume(fill: 1.0)
        // Cumulative G over the normal branch: G(N_L) is the below-deflated value (0 at n = 0).
        var potential = [Double](repeating: 0, count: sortedNodes.count)
        if let v = belowGasVolume {
            potential[0] = Self.idealGasPotential(moles: moles[0], gasVolume: v)
        }
        for k in 1..<sortedNodes.count {
            potential[k] = potential[k - 1] + Self.normalPotentialIncrement(
                response: response, tensionRatio: tensionRatio, ambientPressure: ambientPressure,
                liquidVolume: liquidVolume, from: sortedNodes[k - 1], to: sortedNodes[k])
        }
        nodePotential = potential
        // Hermite band [N1(1 - delta), N1(1 + delta)] from the normal branch to the constant limit area (M13).
        let n1 = moles[moles.count - 1]
        limitArea = response.targetArea.area(at: 1.0)
        if n1 > 0 {
            let start = max(n1 * (1.0 - P3GasConstants.limitBlendFraction), moles[0])
            blendStart = start
            blendEnd = n1 * (1.0 + P3GasConstants.limitBlendFraction)
            let fa = Self.invert(nodes: sortedNodes, nodeMoles: moles, target: start, response: response,
                                 tensionRatio: tensionRatio, ambientPressure: ambientPressure, liquidVolume: liquidVolume)
            blendStartArea = response.targetArea.area(at: fa)
            let dn = Self.molesDerivative(response: response, fill: fa, tensionRatio: tensionRatio,
                                          ambientPressure: ambientPressure, liquidVolume: liquidVolume)
            blendStartSlope = dn > 0 ? response.targetArea.derivative(at: fa) / dn : 0.0
        } else {
            blendStart = 0
            blendEnd = 0
            blendStartArea = limitArea
            blendStartSlope = 0
        }
    }

    /// N_k(f) with the same guards as the table.
    public func moles(atFill fill: Double) -> Double {
        max(response.equilibriumMoles(fill: fill, tensionRatio: tensionRatio, ambientPressure: ambientPressure,
                                      liquidVolume: liquidVolume), 0.0)
    }

    public func equilibriumPressure(atFill fill: Double) -> Double {
        ambientPressure + tensionRatio * response.membranePressure(fill: fill)
    }

    public func molesDerivative(atFill fill: Double) -> Double {
        Self.molesDerivative(response: response, fill: fill, tensionRatio: tensionRatio,
                             ambientPressure: ambientPressure, liquidVolume: liquidVolume)
    }

    /// Phi_k(n) on the normal branch (clamped to [f_L, 1] outside it).
    public func fill(forMoles n: Double) -> Double {
        if n <= nodeMoles[0] { return liquidFill }
        if n >= limitMoles { return 1.0 }
        return Self.invert(nodes: nodes, nodeMoles: nodeMoles, target: n, response: response, tensionRatio: tensionRatio,
                           ambientPressure: ambientPressure, liquidVolume: liquidVolume)
    }

    public func state(moles n: Double) -> P3CellGasState {
        let rt = P3GasConstants.rt
        let pRef = P3GasConstants.referencePressure
        let branch: P3GasBranch
        let f: Double
        let pressure: Double
        let dPressure: Double
        let potential: Double
        if n < nodeMoles[0], let v = belowGasVolume {
            branch = .belowDeflated
            f = liquidFill
            pressure = n * rt / v
            dPressure = rt / v
            potential = Self.idealGasPotential(moles: n, gasVolume: v)
        } else if n > limitMoles || (n >= limitMoles && limitMoles <= nodeMoles[0]) {
            branch = .limit
            f = 1.0
            pressure = n * rt / limitGasVolume
            dPressure = rt / limitGasVolume
            potential = nodePotential[nodePotential.count - 1] + Self.idealGasPotential(moles: n, gasVolume: limitGasVolume)
                - Self.idealGasPotential(moles: limitMoles, gasVolume: limitGasVolume)
        } else {
            branch = .normal
            f = fill(forMoles: n)
            pressure = equilibriumPressure(atFill: f)
            let dn = molesDerivative(atFill: f)
            let a = response.stretchArea.area(at: f)
            let dp = tensionRatio * response.membranePressureDerivative(area: a) * response.stretchArea.derivative(at: f)
            dPressure = dn > 0 ? dp / dn : 0.0
            potential = normalPotential(fill: f)
        }
        let (g, dg) = target(moles: n, fill: f, branch: branch)
        return P3CellGasState(
            branch: branch, fill: f, pressure: pressure,
            chemicalPotential: rt * log(pressure / pRef),
            chemicalPotentialDerivative: rt * dPressure / pressure,
            targetArea: g, targetAreaDerivative: dg, potential: potential
        )
    }

    private func target(moles n: Double, fill f: Double, branch: P3GasBranch) -> (Double, Double) {
        if blendEnd > blendStart && n >= blendStart {
            if n >= blendEnd { return (limitArea, 0.0) }
            let h = blendEnd - blendStart
            let t = (n - blendStart) / h
            let t2 = t * t, t3 = t2 * t
            let value = (2.0 * t3 - 3.0 * t2 + 1.0) * blendStartArea + (t3 - 2.0 * t2 + t) * h * blendStartSlope
                + (-2.0 * t3 + 3.0 * t2) * limitArea
            let slope = (6.0 * t2 - 6.0 * t) / h * blendStartArea + (3.0 * t2 - 4.0 * t + 1.0) * blendStartSlope
                + (-6.0 * t2 + 6.0 * t) / h * limitArea
            return (value, slope)
        }
        switch branch {
        case .belowDeflated: return (response.targetArea.area(at: liquidFill), 0.0)
        case .limit: return (limitArea, 0.0)
        case .normal:
            let dn = molesDerivative(atFill: f)
            return (response.targetArea.area(at: f), dn > 0 ? response.targetArea.derivative(at: f) / dn : 0.0)
        }
    }

    private func normalPotential(fill f: Double) -> Double {
        var lo = 0, hi = nodes.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if nodes[mid] <= f { lo = mid } else { hi = mid }
        }
        return nodePotential[lo] + Self.normalPotentialIncrement(
            response: response, tensionRatio: tensionRatio, ambientPressure: ambientPressure,
            liquidVolume: liquidVolume, from: nodes[lo], to: f)
    }

    /// Integral of mu dN over [a, b] on the normal branch, by parts: [mu N] - integral of N dmu/df df. The by-parts
    /// integrand N (RT P'/P) has no square-root endpoint behavior (N ~ V ~ (A - A_defl)^1.5 while dN/df ~ (A - A_defl)^0.5),
    /// so 10-point Gauss-Legendre per table interval stays accurate next to f_L.
    static func normalPotentialIncrement(response: P3ChamberResponse, tensionRatio: Double, ambientPressure: Double,
                                         liquidVolume: Double, from a: Double, to b: Double) -> Double {
        let rt = P3GasConstants.rt
        func pressure(_ f: Double) -> Double {
            ambientPressure + tensionRatio * response.membranePressure(fill: f)
        }
        func moles(_ f: Double) -> Double {
            max(response.equilibriumMoles(fill: f, tensionRatio: tensionRatio, ambientPressure: ambientPressure,
                                          liquidVolume: liquidVolume), 0.0)
        }
        func muTimesMoles(_ f: Double) -> Double {
            let n = moles(f), p = pressure(f)
            return n > 0 && p > 0 ? rt * log(p / P3GasConstants.referencePressure) * n : 0.0
        }
        let parts = gaussLegendre(from: a, to: b) { f in
            let p = pressure(f)
            guard p > 0 else { return 0.0 }
            let area = response.stretchArea.area(at: f)
            let dp = tensionRatio * response.membranePressureDerivative(area: area) * response.stretchArea.derivative(at: f)
            return moles(f) * rt * dp / p
        }
        return muTimesMoles(b) - muTimesMoles(a) - parts
    }

    /// RT (n ln(n RT / (V p_ref)) - n), the antiderivative of the fixed-volume ideal-gas chemical potential (0 at n = 0).
    static func idealGasPotential(moles n: Double, gasVolume v: Double) -> Double {
        if n <= 0 { return 0 }
        let rt = P3GasConstants.rt
        return rt * (n * log(n * rt / (v * P3GasConstants.referencePressure)) - n)
    }

    static func molesDerivative(response: P3ChamberResponse, fill f: Double, tensionRatio: Double,
                                ambientPressure: Double, liquidVolume: Double) -> Double {
        let a = response.chamberArea.area(at: f)
        let da = response.chamberArea.derivative(at: f)
        // SSF-Q67: the pressure on A~, the volume on the actual chamber area
        let s = response.stretchArea.area(at: f)
        let p = ambientPressure + tensionRatio * response.membranePressure(area: s)
        let dp = tensionRatio * response.membranePressureDerivative(area: s) * response.stretchArea.derivative(at: f)
        let v = response.volume(area: a) - liquidVolume
        let dv = response.volumeDerivative(area: a) * da
        return (dp * v + p * dv) / P3GasConstants.rt
    }

    /// Safeguarded Newton on the continuous N_k(f) inside the bracketing table interval.
    static func invert(nodes: [Double], nodeMoles: [Double], target n: Double, response: P3ChamberResponse,
                       tensionRatio: Double, ambientPressure: Double, liquidVolume: Double) -> Double {
        var lo = 0, hi = nodes.count - 1
        if n <= nodeMoles[0] { return nodes[0] }
        if n >= nodeMoles[hi] { return nodes[hi] }
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if nodeMoles[mid] <= n { lo = mid } else { hi = mid }
        }
        var a = nodes[lo], b = nodes[hi]
        func value(_ f: Double) -> Double {
            response.equilibriumMoles(fill: f, tensionRatio: tensionRatio, ambientPressure: ambientPressure,
                                      liquidVolume: liquidVolume) - n
        }
        var x = a + (b - a) * (n - nodeMoles[lo]) / max(nodeMoles[hi] - nodeMoles[lo], 1e-300)
        for _ in 0..<100 {
            let r = value(x)
            if r == 0 { return x }
            if r < 0 { a = x } else { b = x }
            let d = molesDerivative(response: response, fill: x, tensionRatio: tensionRatio,
                                    ambientPressure: ambientPressure, liquidVolume: liquidVolume)
            var next = d > 0 ? x - r / d : 0.5 * (a + b)
            if !(next > a && next < b) { next = 0.5 * (a + b) }
            if abs(next - x) <= 1e-17 || b - a <= 2e-16 { return next }
            x = next
        }
        return x
    }

    private static let gaussNodes: [(Double, Double)] = {
        // 10-point Gauss-Legendre on [-1, 1] by Newton on the Legendre polynomial.
        let n = 10
        var out: [(Double, Double)] = []
        for i in 1...n {
            var x = cos(Double.pi * (Double(i) - 0.25) / (Double(n) + 0.5))
            var dp = 0.0
            for _ in 0..<100 {
                var p0 = 1.0, p1 = x
                for k in 2...n {
                    let p2 = ((2.0 * Double(k) - 1.0) * x * p1 - (Double(k) - 1.0) * p0) / Double(k)
                    p0 = p1
                    p1 = p2
                }
                dp = Double(n) * (x * p1 - p0) / (x * x - 1.0)
                let dx = p1 / dp
                x -= dx
                if abs(dx) < 1e-16 { break }
            }
            out.append((x, 2.0 / ((1.0 - x * x) * dp * dp)))
        }
        return out
    }()

    static func gaussLegendre(from a: Double, to b: Double, _ f: (Double) -> Double) -> Double {
        if b == a { return 0 }
        let half = 0.5 * (b - a), mid = 0.5 * (a + b)
        var sum = 0.0
        for (x, w) in gaussNodes { sum += w * f(mid + half * x) }
        return half * sum
    }
}

// MARK: - Hydrostatic liquid potential (design E.2 with the M7 overflow form)

public struct P3HydrostaticEvaluation: Sendable {
    public var energy: Double
    public var gradient: [Vec2]
    /// Liquid level l (not full) or l_top (full).
    public var level: Double
    public var isFull: Bool
    /// Area of the cavity below the level (A_L when not full, A when full).
    public var wetArea: Double
    public var cavityArea: Double
}

/// E_liq = w [G(x; l*) + l* A_L], G(x; l) = integral over the cavity of min(eta - l, 0), eta = up . x + offset,
/// w = rho |g| D. Not full (A >= A_L): l* solves wet area = A_L, so E = w integral of eta over the wet region and the
/// gradient is w dG/dx at fixed l (envelope). Full (A < A_L): l* = l_top = max vertex eta, which is
/// w [integral of eta dA + l_top (A_L - A)], gradient w [dG/dx + (A_L - A) grad l_top]. All integrals are exact
/// Green boundary integrals of piecewise polynomials along the loop edges, valid for non-convex loops and holes.
public enum P3Hydrostatic {
    public static func evaluate(positions: [Vec2], loops: [[Int]], up: Vec2, heightOffset: Double,
                                weightPerArea w: Double, liquidArea: Double) -> P3HydrostaticEvaluation {
        let eta = positions.map { Vec2.dot(up, $0) + heightOffset }
        var top = -Double.infinity, bottom = Double.infinity, topVertex = -1
        for loop in loops {
            for i in loop {
                if eta[i] > top { top = eta[i]; topVertex = i }
                bottom = min(bottom, eta[i])
            }
        }
        let area = wetArea(positions: positions, loops: loops, eta: eta, up: up, level: top)
        let isFull = area < liquidArea
        let level = isFull ? top : solveLevel(positions: positions, loops: loops, eta: eta, up: up, target: liquidArea,
                                               bottom: bottom, top: top)
        var gradient = [Vec2](repeating: .zero, count: positions.count)
        var g = 0.0
        for loop in loops {
            for k in loop.indices {
                let a = loop[k], b = loop[(k + 1) % loop.count]
                let e = positions[b] - positions[a]
                let normal = Vec2(x: e.y, y: -e.x)
                let da = eta[a] - level, db = eta[b] - level
                g += Vec2.dot(up, normal) * edgeIntegral(da, db, power: 2)
                let (wa, wb) = weightedEdgeIntegrals(da, db)
                gradient[a] += normal * wa
                gradient[b] += normal * wb
            }
        }
        if isFull { gradient[topVertex] += up * (liquidArea - area) }
        return P3HydrostaticEvaluation(
            energy: w * (g + level * liquidArea), gradient: gradient.map { $0 * w }, level: level, isFull: isFull,
            wetArea: isFull ? area : wetArea(positions: positions, loops: loops, eta: eta, up: up, level: level),
            cavityArea: area
        )
    }

    /// Integral over the cavity of the indicator eta < level (the net cavity area when level >= max eta).
    static func wetArea(positions: [Vec2], loops: [[Int]], eta: [Double], up: Vec2, level: Double) -> Double {
        var sum = 0.0
        for loop in loops {
            for k in loop.indices {
                let a = loop[k], b = loop[(k + 1) % loop.count]
                let e = positions[b] - positions[a]
                sum += Vec2.dot(up, Vec2(x: e.y, y: -e.x)) * edgeIntegral(eta[a] - level, eta[b] - level, power: 1)
            }
        }
        return sum
    }

    /// d(wet area)/d level: the wet chord length.
    static func wetChord(positions: [Vec2], loops: [[Int]], eta: [Double], up: Vec2, level: Double) -> Double {
        var sum = 0.0
        for loop in loops {
            for k in loop.indices {
                let a = loop[k], b = loop[(k + 1) % loop.count]
                let e = positions[b] - positions[a]
                sum -= Vec2.dot(up, Vec2(x: e.y, y: -e.x)) * edgeIntegral(eta[a] - level, eta[b] - level, power: 0)
            }
        }
        return sum
    }

    static func solveLevel(positions: [Vec2], loops: [[Int]], eta: [Double], up: Vec2, target: Double,
                           bottom: Double, top: Double) -> Double {
        var lo = bottom, hi = top
        var x = bottom + (top - bottom) * 0.5
        for _ in 0..<200 {
            let r = wetArea(positions: positions, loops: loops, eta: eta, up: up, level: x) - target
            if r == 0 { return x }
            if r < 0 { lo = x } else { hi = x }
            let d = wetChord(positions: positions, loops: loops, eta: eta, up: up, level: x)
            var next = d > 0 ? x - r / d : 0.5 * (lo + hi)
            if !(next > lo && next < hi) { next = 0.5 * (lo + hi) }
            if abs(next - x) <= 1e-16 * max(abs(x), 1.0) || hi - lo <= 1e-16 * max(abs(x), 1.0) { return next }
            x = next
        }
        return x
    }

    /// Integral over sigma in [0, 1] of Psi_k(d(sigma)), Psi_k(d) = min(d, 0)^k / k! (Psi_0 = indicator d < 0),
    /// d linear from da to db; written without the divided difference so that nearly level edges stay exact.
    static func edgeIntegral(_ da: Double, _ db: Double, power: Int) -> Double {
        func full(_ a: Double, _ b: Double) -> Double {
            switch power {
            case 0: return 1.0
            case 1: return 0.5 * (a + b)
            default: return (a * a + a * b + b * b) / 6.0
            }
        }
        if da >= 0 && db >= 0 { return 0.0 }
        if da <= 0 && db <= 0 { return full(da, db) }
        // One end below: the wet part has length s and the wet end value d0; Psi_k integrates to s d0^k / (k! (k+1)).
        let (d0, s) = da < 0 ? (da, da / (da - db)) : (db, db / (db - da))
        switch power {
        case 0: return s
        case 1: return s * d0 / 2.0
        default: return s * d0 * d0 / 6.0
        }
    }

    /// Integrals over sigma of min(d, 0) (1 - sigma) and min(d, 0) sigma (the hat-weighted edge moments).
    static func weightedEdgeIntegrals(_ da: Double, _ db: Double) -> (Double, Double) {
        if da >= 0 && db >= 0 { return (0.0, 0.0) }
        if da <= 0 && db <= 0 { return (da / 3.0 + db / 6.0, da / 6.0 + db / 3.0) }
        if da < 0 {
            let s = da / (da - db)
            return (da * (s / 2.0 - s * s / 6.0), da * s * s / 6.0)
        }
        let t = db / (db - da)
        return (db * t * t / 6.0, db * (t / 2.0 - t * t / 6.0))
    }
}
