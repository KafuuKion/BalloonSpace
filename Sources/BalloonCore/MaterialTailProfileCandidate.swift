import Foundation

// Isolated proposal only. This file is not imported by BalloonCore.
// The finite upper end is an evaluation domain for the experiment, not a new
// product material cap or a geometry admission rule.
enum TailCandidateError: Error, CustomStringConvertible {
    case invalid(String), outsideDomain(String), nonfinite(String), profileMismatch
    var description: String {
        switch self {
        case .invalid(let s): return "invalid: \(s)"
        case .outsideDomain(let s): return "outside-domain: \(s)"
        case .nonfinite(let s): return "nonfinite: \(s)"
        case .profileMismatch: return "profile-mismatch"
        }
    }
}

struct TailProfileID: Hashable, Codable {
    let lawSource: String
    let version: String
    let spliceBits: String
    let evaluationCeilingBits: String
    let c1Bits: String
    let c2Bits: String
    let t0Bits: String
    let lambdaMaxBits: String
    let hardenExponentBits: String
    let materialScaleBits: String
    let thicknessScaleBits: String
    let ownerRevision: String
    let scalePolicy: String
}

struct TailRange: Codable {
    let lo: Double
    let hi: Double
    init(_ lo: Double, _ hi: Double) throws {
        guard lo.isFinite, hi.isFinite, lo <= hi else { throw TailCandidateError.invalid("range") }
        self.lo = lo; self.hi = hi
    }
}

struct TailResponse {
    let tension: Double
    let tangent: Double
    let tailActive: Bool
}

struct TailIntervalResponse: Codable {
    let profile: TailProfileID
    let tension: TailRange
    let experimentalOutwardRounding: Bool
    let formulaEnclosedWithOutwardArithmetic: Bool
    let enclosureMethod: String
    let independentlyCertified: Bool
}

/// One profile owns the point force, its derivative/primitive, interval demand
/// reference, and eventual admission identity. Construction is default-off.
struct MaterialTailProfile {
    let law: LatexLaw
    let id: TailProfileID
    let splice: Double
    let evaluationCeiling: Double
    let enabled: Bool
    let materialScale: Double
    let thicknessScale: Double
    let ownerRevision: String
    private let ts: Double
    private let ks: Double
    private let rate: Double

    init(law: LatexLaw, sourceCanonical: String, materialScale: Double = 1,
         thicknessScale: Double = 1, ownerRevision: String = "unbound",
         enabled: Bool = false) throws {
        guard [law.c1, law.c2, law.t0, law.lambdaMax, law.hardenExponent].allSatisfy({ $0.isFinite }),
              law.c1 >= 0, law.c2 >= 0, law.c1 + law.c2 > 0, law.t0 > 0,
              law.lambdaMax > 1, law.hardenExponent == 4,
              materialScale.isFinite, materialScale >= 0,
              thicknessScale.isFinite, thicknessScale >= 0,
              !sourceCanonical.isEmpty, !ownerRevision.isEmpty else {
            throw TailCandidateError.invalid("unsupported baseline law")
        }
        let s = 0.999 * law.lambdaMax
        let ceiling = 1.01 * law.lambdaMax
        let derivatives = Self.activeDerivatives(law, s)
        let t = law.tension(s)
        guard s > 1, ceiling.isFinite, t.isFinite, t > 0,
              derivatives.0.isFinite, derivatives.0 > 0,
              derivatives.1.isFinite, derivatives.1 > 0 else {
            throw TailCandidateError.invalid("unsupported splice")
        }
        let bits: (Double) -> String = { String($0.bitPattern, radix: 16) }
        self.law = law; splice = s; evaluationCeiling = ceiling; self.enabled = enabled
        self.materialScale=materialScale; self.thicknessScale=thicknessScale; self.ownerRevision=ownerRevision
        ts = t; ks = derivatives.0; rate = derivatives.1 / derivatives.0
        id = TailProfileID(lawSource: sourceCanonical, version: "exp-c2-v1",
                           spliceBits: bits(s), evaluationCeilingBits: bits(ceiling),
                           c1Bits:bits(law.c1),c2Bits:bits(law.c2),t0Bits:bits(law.t0),
                           lambdaMaxBits:bits(law.lambdaMax),hardenExponentBits:bits(law.hardenExponent),
                           materialScaleBits:bits(materialScale),thicknessScaleBits:bits(thicknessScale),
                           ownerRevision:ownerRevision,
                           scalePolicy: "edge-gain=2*depth*regionScale*thicknessScale-v1")
    }

    private static func activeDerivatives(_ law: LatexLaw, _ l: Double) -> (Double, Double) {
        let den = law.lambdaMax * law.lambdaMax - 1
        let x = (l*l - 1) / den, xp = 2*l/den, xpp = 2/den
        let u = pow(x, 4), up = 4*pow(x, 3)*xp
        let upp = 12*x*x*xp*xp + 4*pow(x, 3)*xpp
        let h = 1/(1-u), hp = up/pow(1-u, 2)
        let hpp = upp*h*h + 2*up*up*h*h*h
        let a = (law.c1 + law.c2*l*l) * (1-pow(l, -6))
        let ap = 2*law.c2*l*(1-pow(l, -6)) + (law.c1+law.c2*l*l)*6*pow(l, -7)
        let app = 2*law.c2*(1-pow(l, -6)) + 24*law.c2*pow(l, -6) - 42*(law.c1+law.c2*l*l)*pow(l, -8)
        return (2*law.t0*(ap*h+a*hp), 2*law.t0*(app*h+2*ap*hp+a*hpp))
    }

    func evaluate(_ lambda: Double) throws -> TailResponse {
        guard lambda.isFinite else { throw TailCandidateError.invalid("nonfinite stretch") }
        // Default-off is exactly the source law and source sampled slope.
        if !enabled {
            let t = law.tension(lambda), k = law.tensionSlope(at: lambda)
            guard t.isFinite, k.isFinite else { throw TailCandidateError.nonfinite("native response") }
            return TailResponse(tension: t, tangent: k, tailActive: false)
        }
        if lambda <= splice {
            let t = law.tension(lambda), k = law.tensionSlope(at: lambda)
            guard t.isFinite, k.isFinite else { throw TailCandidateError.nonfinite("baseline branch") }
            return TailResponse(tension: t, tangent: k, tailActive: false)
        }
        guard lambda <= evaluationCeiling else { throw TailCandidateError.outsideDomain("stretch exceeds profile evaluation ceiling") }
        let z = rate*(lambda-splice)
        let e = exp(z)
        let t = ts + ks/rate*expm1(z), k = ks*e
        guard z.isFinite, t.isFinite, k.isFinite, t > 0, k > 0 else { throw TailCandidateError.nonfinite("tail response") }
        return TailResponse(tension: t, tangent: k, tailActive: true)
    }

    /// The source law and the exponential continuation are monotone on this
    /// domain. nextDown/nextUp are diagnostic padding only; libm-directed
    /// rounding and a formal interval proof are still required for admission.
    func encloseTension(_ range: TailRange) throws -> TailIntervalResponse {
        guard range.lo >= 0, range.hi <= evaluationCeiling else { throw TailCandidateError.outsideDomain("interval leaves profile domain") }
        let a = try evaluate(range.lo).tension, b = try evaluate(range.hi).tension
        guard a.isFinite, b.isFinite, a <= b else { throw TailCandidateError.nonfinite("interval force endpoints") }
        return TailIntervalResponse(profile: id,
            tension: try TailRange(max(0, a.nextDown), b.nextUp),
            experimentalOutwardRounding: true, formulaEnclosedWithOutwardArithmetic:false,
            enclosureMethod:"monotone-endpoint-nextDown-nextUp-diagnostic-v1", independentlyCertified: false)
    }

    func primitiveIncrementAboveSplice(_ lambda: Double) throws -> Double {
        guard enabled, lambda.isFinite, lambda >= splice, lambda <= evaluationCeiling else {
            throw TailCandidateError.outsideDomain("primitive is only defined for enabled tail domain")
        }
        let d = lambda-splice, z = rate*d
        let remainder: Double
        if abs(z) < 1e-3 {
            var term = z*z/2
            var sum = term
            for n in 3...11 { term *= z/Double(n); sum += term }
            remainder = sum
        } else { remainder = expm1(z)-z }
        let value = ts*d + ks/(rate*rate)*remainder
        guard value.isFinite else { throw TailCandidateError.nonfinite("tail primitive") }
        return value
    }
}

struct PositiveRange: Codable {
    let lo: Double; let hi: Double
    init(_ lo: Double, _ hi: Double) throws {
        guard lo.isFinite, hi.isFinite, lo > 0, hi >= lo else { throw TailCandidateError.invalid("positive range") }
        self.lo=lo; self.hi=hi
    }
    func multiplied(by x: PositiveRange) throws -> PositiveRange {
        try PositiveRange((lo*x.lo).nextDown, (hi*x.hi).nextUp)
    }
    func divided(by x: PositiveRange) throws -> PositiveRange {
        try PositiveRange(max(Double.leastNonzeroMagnitude, (lo/x.hi).nextDown), (hi/x.lo).nextUp)
    }
}

struct StockDemandInput {
    let profile: TailProfileID
    let lambda: TailRange
    let smoothFill: PositiveRange
    let fullPerimeter: PositiveRange
    let area: PositiveRange
    let volume: PositiveRange
    let ambientPressure: PositiveRange
    let materialScale: PositiveRange
    let thicknessScale: PositiveRange
    let gasRT: PositiveRange
}

struct StockDemandEnvelope: Codable {
    let profile: TailProfileID
    let requiredMoles: PositiveRange
    let certified: Bool
}

struct CandidatePhysicalReceipts {
    let ownerAndRevisionMatch: Bool
    let allEdgeGeometryFiniteAndPositive: Bool
    let topologyAndCollisionPass: Bool
    let contentMolesBefore: Double
    let contentMolesAfter: Double
    let independentGeometryCeiling: Double
}

struct CandidateAdmission {
    let admitted: Bool
    let refusal: String?
}

extension MaterialTailProfile {
    /// Mirrors the material-pressure term used in BodyGasReference's stock
    /// formula, but binds it to this exact profile. It is diagnostic until the
    /// interval arithmetic receives independent certification.
    func stockDemand(_ x: StockDemandInput) throws -> StockDemandEnvelope {
        guard enabled, x.profile == id,
              x.materialScale.lo == materialScale, x.materialScale.hi == materialScale,
              x.thicknessScale.lo == thicknessScale, x.thicknessScale.hi == thicknessScale else {
            throw TailCandidateError.profileMismatch
        }
        let tension = try encloseTension(x.lambda)
        let material = try PositiveRange(tension.tension.lo, tension.tension.hi)
        let coefficient = try x.materialScale.multiplied(by: x.thicknessScale)
        let shaped = try coefficient.multiplied(by: x.smoothFill)
        let pressurePart = try shaped.multiplied(by: material)
            .multiplied(by: x.fullPerimeter).divided(by: x.area)
        let pressure = try PositiveRange((x.ambientPressure.lo+pressurePart.lo).nextDown,
                                         (x.ambientPressure.hi+pressurePart.hi).nextUp)
        let moles = try pressure.multiplied(by: x.volume).divided(by: x.gasRT)
        return StockDemandEnvelope(profile: id, requiredMoles: moles, certified: false)
    }

    /// Model-level guard proposal. Independent World checks must produce the
    /// receipts; this method does not calculate geometry, CCD, topology, owner,
    /// or conservation itself. A diagnostic interval envelope cannot authorize
    /// an admitted state.
    func admitFinal(stretch: Double, receipts: CandidatePhysicalReceipts,
                    stock: StockDemandEnvelope) -> CandidateAdmission {
        guard enabled else { return CandidateAdmission(admitted: false, refusal: "default-off") }
        guard stock.profile == id else { return CandidateAdmission(admitted: false, refusal: "stock-profile-mismatch") }
        guard stock.certified else { return CandidateAdmission(admitted: false, refusal: "interval-stock-not-independently-certified") }
        guard receipts.ownerAndRevisionMatch else { return CandidateAdmission(admitted: false, refusal: "owner-revision") }
        guard receipts.allEdgeGeometryFiniteAndPositive else { return CandidateAdmission(admitted: false, refusal: "geometry") }
        guard receipts.topologyAndCollisionPass else { return CandidateAdmission(admitted: false, refusal: "topology-collision") }
        guard receipts.contentMolesBefore.isFinite, receipts.contentMolesAfter.isFinite,
              receipts.contentMolesBefore == receipts.contentMolesAfter else { return CandidateAdmission(admitted: false, refusal: "content-not-conserved") }
        guard stretch.isFinite, receipts.independentGeometryCeiling.isFinite,
              receipts.independentGeometryCeiling > 0,
              stretch > 0, stretch <= receipts.independentGeometryCeiling,
              stretch <= evaluationCeiling else { return CandidateAdmission(admitted: false, refusal: "independent-geometry-or-profile-domain") }
        return CandidateAdmission(admitted: true, refusal: nil)
    }
}
