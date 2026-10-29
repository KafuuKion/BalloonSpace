#if BALLOON_DONUT_PRODUCT_PREPARATION
/// Bounded value construction only; this creates no certificate or authority.
/// The caller separately authenticates the real early-transfer owner/context.
enum OwnedCertifiedEpochFraction {
    enum Failure: String, Error, CustomStringConvertible {
        case input = "input"
        case fraction = "fraction"
        case nonfinite = "nonfinite"
        case noProgress = "no_represented_progress"
        case repeatedPose = "repeated_pose"
        var description: String { rawValue }
    }
    struct Trial {
        let points: [Vector2]
        let alpha: Double
        let maximumDisplacement: Double
        let unchangedVertices: Int
    }
    /// Capacity fact only, never a debit/reservation or additional allowance.
    /// Probe<=3 + trial<=3 + unchanged terminal/final tail2; trial requires5.
    static func hasMotionCapacity(used: Int, limit: Int, epochProbe: Bool) -> Bool {
        guard limit==14, used>=0, used<=limit else { return false }
        return limit-used >= (epochProbe ? 8 : 5)
    }
    static func eligible(hasOriginalEarlyTransfer: Bool,
                         accounting: OwnedEarlyAcceptedMotionAccounting) -> Bool {
        hasOriginalEarlyTransfer && accounting.physicalEndpointRecoveryReady
    }
    static func construct(epoch: [Vector2], target: [Vector2], alpha: Double,
                          previous: [Vector2]?) throws -> Trial {
        guard (3...256).contains(epoch.count), target.count==epoch.count,
              previous.map({$0.count==epoch.count && $0.allSatisfy(HoleGeometryKernel.finite)}) ?? true,
              epoch.allSatisfy(HoleGeometryKernel.finite), target.allSatisfy(HoleGeometryKernel.finite) else {
            throw Failure.input
        }
        guard alpha.isFinite, alpha>0, alpha<1 else { throw Failure.fraction }
        var points=[Vector2](); points.reserveCapacity(epoch.count)
        var maximum=0.0, unchanged=0
        for i in epoch.indices {
            let direction=target[i]-epoch[i]
            let point=epoch[i]+direction*alpha
            let displacement=point-epoch[i]
            let magnitude=displacement.length
            guard HoleGeometryKernel.finite(direction), HoleGeometryKernel.finite(point),
                  HoleGeometryKernel.finite(displacement), magnitude.isFinite else { throw Failure.nonfinite }
            maximum=Swift.max(maximum,magnitude)
            if point==epoch[i] {unchanged += 1}
            points.append(point)
        }
        // Signed-zero changes and norm underflow cannot count as movement.
        guard maximum>0 else { throw Failure.noProgress }
        if let previous, points==previous { throw Failure.repeatedPose }
        return Trial(points:points,alpha:alpha,maximumDisplacement:maximum,unchangedVertices:unchanged)
    }
}
#endif
