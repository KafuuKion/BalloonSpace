#if BALLOON_DONUT_PRODUCT_PREPARATION
extension SoftBalloon {
    struct OwnedRecoveryPlaneConstruction {
        let pose: [Vector2]
        let changedSupport: Set<Int>
        // Reserved upper bound, not an assertion about the number actually evaluated.
        let chargedPlaneChecks: Int
        let projectedVertexCount: Int
    }

    enum OwnedRecoveryPlaneConstructionFailure: Error, Equatable {
        case invalidInput
        case workEstimateRejected
        case budgetExhausted
        case projectionFailed(vertex: Int)
        case verificationFailed(vertex: Int)

        var reason: String {
            switch self {
            case .invalidInput: return "invalid_input"
            case .workEstimateRejected: return "work_estimate_rejected"
            case .budgetExhausted: return "budget_exhausted"
            case .projectionFailed: return "projection_failed"
            case .verificationFailed: return "verification_failed"
            }
        }
    }

    /// Conservative containment/finite-dot/construction-dot work for one retained list. Every list
    /// is charged even if discovery later finds no violation. No refunds/reset.
    /// Before any quadratic arithmetic, bound m by the transaction work ceiling.
    /// Reserve discovery 2m, initial contains m, construction dots m,
    /// candidate containment m*(m + m*(m-1)/2), and final verification 2m.
    static func ownedRecoveryPlaneCheckCharge(planeCount m: Int) -> Int? {
        guard m >= 0, m <= RestorationWorkBudget.ownedRecoveryPlaneCheckLimit else { return nil }
        if m == 0 { return 0 }
        let (product, productOverflow) = m.multipliedReportingOverflow(by: m - 1)
        guard !productOverflow else { return nil }
        let (candidates, candidateOverflow) = m.addingReportingOverflow(product / 2)
        guard !candidateOverflow else { return nil }
        let (scans, scanOverflow) = candidates.addingReportingOverflow(6)
        guard !scanOverflow else { return nil }
        let (charge, chargeOverflow) = m.multipliedReportingOverflow(by: scans)
        guard !chargeOverflow,
              charge <= RestorationWorkBudget.ownedRecoveryPlaneCheckLimit else { return nil }
        return charge
    }

    /// Construction only. Does not admit a pose, fabricate contact reactions,
    /// spend/reset nonlinear or motion passes, or relax any downstream gate.
    /// Caller must supply the complete retained plane map, not a truncated map.
    static func ownedRecoveryPlaneConstruction(
        pose: [Vector2], retainedPlanes: [Int: [HardContactPlane]],
        budget: RestorationWorkBudget
    ) -> Result<OwnedRecoveryPlaneConstruction, OwnedRecoveryPlaneConstructionFailure> {
        // Bounds metadata traversal, including adversarial empty lists. No plane
        // dot products, containment checks, or projector calls precede the debit.
        guard retainedPlanes.count <= RestorationWorkBudget.ownedRecoveryPlaneCheckLimit else {
            return .failure(.workEstimateRejected)
        }
        var charge = 0
        for (vertex, planes) in retainedPlanes {
            guard pose.indices.contains(vertex) else { return .failure(.invalidInput) }
            guard let itemCharge = ownedRecoveryPlaneCheckCharge(planeCount: planes.count) else {
                return .failure(.workEstimateRejected)
            }
            let (sum, overflow) = charge.addingReportingOverflow(itemCharge)
            guard !overflow, sum <= RestorationWorkBudget.ownedRecoveryPlaneCheckLimit else {
                return .failure(.workEstimateRejected)
            }
            charge = sum
        }
        guard budget.consumeOwnedRecoveryPlaneChecks(charge) else { return .failure(.budgetExhausted) }
        var candidate = pose
        var changedSupport = Set<Int>()
        var projectedVertexCount = 0
        for vertex in retainedPlanes.keys.sorted() {
            guard let planes = retainedPlanes[vertex] else { return .failure(.invalidInput) }
            let input = pose[vertex]
            guard input.x.isFinite, input.y.isFinite else { return .failure(.invalidInput) }
            var violated = false
            for plane in planes {
                guard plane.normal.x.isFinite, plane.normal.y.isFinite,
                      plane.normal.lengthSquared.isFinite, plane.normal.lengthSquared > 0,
                      plane.offset.isFinite,
                      input.dot(plane.normal).isFinite else { return .failure(.invalidInput) }
                if !plane.contains(input) { violated = true }
            }
            // Invoke the existing finite closest-point candidate enumeration only
            // for a real strict closed-halfspace violation. Preserve other bits.
            if violated {
                guard let projected = projectHardContactPoint(input, planes: planes),
                      projected.x.isFinite, projected.y.isFinite else {
                    return .failure(.projectionFailed(vertex: vertex))
                }
                candidate[vertex] = projected
                projectedVertexCount += 1
                if projected != input { changedSupport.insert(vertex) }
            }
            for plane in planes {
                guard candidate[vertex].dot(plane.normal).isFinite,
                      plane.contains(candidate[vertex]) else {
                    return .failure(.verificationFailed(vertex: vertex))
                }
            }
        }
        return .success(OwnedRecoveryPlaneConstruction(pose: candidate,
            changedSupport: changedSupport, chargedPlaneChecks: charge,
            projectedVertexCount: projectedVertexCount))
    }
}
#endif
