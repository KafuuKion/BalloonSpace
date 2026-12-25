import Foundation
import BalloonCore

struct PressureDepthVolumeField: Equatable, Sendable {
    let center: SIMD2<Double>
    let radius: Double
    let signedDepth: Double
}

/// Explicit replaceable engineering mapping, not user-fixed dimensions or a
/// hardware force claim. No defaults; product depth UI remains unavailable.
struct PressureDepthMapping {
    let radiusMeters: Double
    let depthMetersPerRelativeUnit: Double
    init?(radiusMeters: Double, depthMetersPerRelativeUnit: Double) {
        guard radiusMeters.isFinite, radiusMeters > 0,
              depthMetersPerRelativeUnit.isFinite, depthMetersPerRelativeUnit > 0 else { return nil }
        self.radiusMeters = radiusMeters
        self.depthMetersPerRelativeUnit = depthMetersPerRelativeUnit
    }
    func field(center: SIMD2<Double>, relativeDepth: Double) -> PressureDepthVolumeField? {
        let depth = relativeDepth * depthMetersPerRelativeUnit
        guard relativeDepth.isFinite, depth.isFinite, center.x.isFinite, center.y.isFinite else { return nil }
        return PressureDepthVolumeField(center: center, radius: radiusMeters, signedDepth: depth)
    }
}
