import Foundation
#if !BALLOON_SHARED_WET_REFERENCE_FUTURE
import BalloonCore
#endif

/// Reuses the current calibrated body reference for scalar volume, while the
/// caller's full sealed cavity remains the domain for water accessibility.
/// It deliberately does not use Region.depth: that helper includes a floor and
/// is not the exact derivative of Region.volume near the deflated endpoint.
public enum CalibratedCavityCapacity {
    public struct Sample {
        public let volume: Double
        public let gradient: [HydroPoint]
    }
    public static func evaluate(reference: BodyGasReference, points: [HydroPoint],
                                calibratedAreaCycles: [[Int]]) throws -> Sample {
        guard !calibratedAreaCycles.isEmpty else { throw HydrostaticRefusal.invalidGeometry }
        var area = 0.0
        var gradient = Array(repeating: HydroPoint(0,0), count: points.count)
        for cycle in calibratedAreaCycles {
            guard cycle.count >= 3, cycle.allSatisfy({points.indices.contains($0)}) else {
                throw HydrostaticRefusal.invalidGeometry
            }
            // Preserve signed hole cycles. Do not reinterpret a material throat
            // label as either a cavity exclusion or another water reservoir.
            for k in cycle.indices {
                let a=cycle[k], b=cycle[(k+1)%cycle.count]
                area += (points[a].x*points[b].y-points[b].x*points[a].y)*0.5
                let edge=points[b]-points[a], n=HydroPoint(edge.y,-edge.x)*0.5
                gradient[a]=gradient[a]+n; gradient[b]=gradient[b]+n
            }
        }
        let input = try BodyInterval(area)
        let volume = try reference.volume(area: input).midpoint
        let derivative = try reference.volumeDerivative(area: input).midpoint
        guard volume.isFinite, volume >= 0, derivative.isFinite, derivative >= 0 else {
            throw HydrostaticRefusal.invalidParameters
        }
        return Sample(volume: volume, gradient: gradient.map{$0*derivative})
    }
}
