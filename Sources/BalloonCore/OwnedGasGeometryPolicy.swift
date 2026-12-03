import Foundation

/// Internal, immutable experiment selection. This changes geometric obligations,
/// never the calibrated c0 gas capacity, its gradient, or the stock/material laws.
package enum OwnedGasGeometryPolicy: String, Equatable, Sendable {
    case legacyEmbeddedPartitions
    case dryRetainedBodyScalarV1
    case dryZeroStockTerminalScalarV2

    var usesRetainedBodyScalars: Bool { self != .legacyEmbeddedPartitions }

    /// Numerical construction only: no simplicity, containment or occupancy claim.
    /// The actual physical boundary is independently validated by every caller.
    func validateScalarCycles(_ domain: OrientedBoundaryDomain, in points: [Vector2]) throws {
        guard self != .dryZeroStockTerminalScalarV2 else {
            throw OwnedRuntimeFailure.unsupportedTransition("untyped_terminal_scalar_domain")
        }
        let tolerance=PreparedApprovedHoleGeometry.areaTolerance
        guard try domain.signedMeasure(in:points).area > tolerance else {
            throw OrientedBoundaryDomain.Failure.nonpositiveArea
        }
        for cycle in domain.cycles {
            let numericalCycle=try OrientedBoundaryDomain(outer:cycle.vertexIDs)
            let area=try numericalCycle.signedMeasure(in:points).area
            guard (cycle.role == .outer ? area > tolerance : area < -tolerance) else {
                throw OrientedBoundaryDomain.Failure.wrongWinding
            }
        }
        _ = try domain.areaGradient(in:points)
    }
}
