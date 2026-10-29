import Foundation

enum MaterialTailImplicitRowError: Error, CustomStringConvertible {
    case invalidInput
    case nonFinite
    case outsideDomain
    case unbracketed
    case nonMonotoneTangent
    case resolutionExhausted
    case workBudgetExhausted

    var description: String {
        switch self {
        case .invalidInput: return "invalid implicit-row inputs"
        case .nonFinite: return "nonfinite implicit-row arithmetic"
        case .outsideDomain: return "implicit-row input outside profile domain"
        case .unbracketed: return "implicit-row root not bracketed"
        case .nonMonotoneTangent: return "implicit-row tangent is not monotone"
        case .resolutionExhausted: return "implicit-row binary64 resolution exhausted"
        case .workBudgetExhausted: return "implicit-row work budget exhausted"
        }
    }
}

struct MaterialTailImplicitRowResult {
    let correctedLength: Double
    let deltaLambda: Double
    let lowerLength: Double
    let upperLength: Double
    let iterations: Int
    let residualNewtons: Double
}

/// Solves the fixed-direction, fixed-target finite-step edge equation. This is
/// still a local row model: later Gauss-Seidel rows can change its geometry.
enum MaterialTailImplicitRowCandidate {
    static func solve(profile: UnifiedMaterialProfile,
                      predictorLength: Double,
                      targetLambda: Double,
                      rest: Double,
                      depth: Double,
                      dt: Double,
                      inverseMassSum: Double,
                      edgeThicknessFactor: Double,
                      lengthTolerance: Double,
                      iterationBudget: Int = 80) throws -> MaterialTailImplicitRowResult {
        guard [predictorLength, targetLambda, rest, depth, dt, inverseMassSum,
               edgeThicknessFactor, lengthTolerance].allSatisfy(\.isFinite),
              predictorLength > 0, targetLambda >= 0, rest > 0, depth > 0,
              dt > 0, inverseMassSum > 0, edgeThicknessFactor >= 0,
              lengthTolerance > 0, (1...256).contains(iterationBudget) else {
            throw MaterialTailImplicitRowError.invalidInput
        }
        let upper = rest * profile.evaluationCeiling
        let dt2 = dt * dt
        let gain = 2 * depth * profile.materialScale * profile.thicknessScale
        guard upper.isFinite, upper > 0, dt2.isFinite, dt2 > 0 else {
            throw MaterialTailImplicitRowError.nonFinite
        }
        guard gain.isFinite else { throw MaterialTailImplicitRowError.nonFinite }
        guard
              predictorLength <= upper, targetLambda <= profile.evaluationCeiling else {
            throw MaterialTailImplicitRowError.outsideDomain
        }
        // Cache the fixed target constitutive response. Root iterations only
        // need force/tangent; energy is evaluated by the dynamic caller only
        // at its final state, avoiding primitive integration per row.
        let targetResponse = try profile.evaluate(targetLambda)
        guard targetResponse.tension.isFinite, targetResponse.tangent.isFinite else {
            throw MaterialTailImplicitRowError.nonFinite
        }
        guard targetResponse.tangent >= 0 else {
            throw MaterialTailImplicitRowError.nonMonotoneTangent
        }

        // Minimize Phi(ell) = (ell-ell_p)^2/(2 W dt^2) + edgeFactor*U(ell).
        // Its stationarity condition is (ell-ell_p)/(W dt^2) + edgeFactor*F(ell)=0.
        // U and F are the same profile primitive/force; the target stays fixed.
        func sample(_ length: Double) throws -> Double {
            // Preserve the declared closed upper endpoint despite a possible
            // final-ulp multiply/divide round trip at rest*evaluationCeiling.
            let lambda = length == upper ? profile.evaluationCeiling : length / rest
            let response = try profile.evaluate(lambda)
            let force = (gain * (response.tension - targetResponse.tension)) * edgeThicknessFactor
            let inertia = (length - predictorLength) / (inverseMassSum * dt2)
            let residual = inertia + force
            guard response.tangent.isFinite, force.isFinite, inertia.isFinite,
                  residual.isFinite else {
                throw MaterialTailImplicitRowError.nonFinite
            }
            guard response.tangent >= 0 else { throw MaterialTailImplicitRowError.nonMonotoneTangent }
            return residual
        }

        var lo = 0.0
        var hi = upper
        var flo = try sample(lo)
        var fhi = try sample(hi)
        guard flo <= 0, fhi >= 0 else { throw MaterialTailImplicitRowError.unbracketed }

        for count in 0...iterationBudget {
            let width = hi - lo
            guard width.isFinite else { throw MaterialTailImplicitRowError.nonFinite }
            if width <= lengthTolerance {
                let root = lo * 0.5 + hi * 0.5
                let residual = try sample(root)
                let deltaLambda = (root - predictorLength) / inverseMassSum
                guard deltaLambda.isFinite else { throw MaterialTailImplicitRowError.nonFinite }
                return MaterialTailImplicitRowResult(correctedLength: root,
                    deltaLambda: deltaLambda, lowerLength: lo, upperLength: hi,
                    iterations: count, residualNewtons: residual)
            }
            let mid = lo * 0.5 + hi * 0.5
            guard lo < mid, mid < hi else { throw MaterialTailImplicitRowError.resolutionExhausted }
            let fm = try sample(mid)
            if fm == 0 {
                lo = mid; hi = mid; flo = 0; fhi = 0
            } else if fm < 0 {
                lo = mid; flo = fm
            } else {
                hi = mid; fhi = fm
            }
            guard flo <= 0, fhi >= 0 else { throw MaterialTailImplicitRowError.unbracketed }
        }
        throw MaterialTailImplicitRowError.workBudgetExhausted
    }
}
