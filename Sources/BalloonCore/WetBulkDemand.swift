import Foundation

/// The existing calibrated gas/material demand with incompressible water volume
/// excluded from gas capacity. This is not a hydrostatic shape equilibrium and
/// does not by itself authorize an owned wet body or change a material cap.
public enum WetBulkDemand {
    public struct Target {
        public let lowerArea: Double
        public let upperArea: Double
        public let iterations: Int
    }
    public static func gasMoles(reference: BodyGasReference,
        snapshot: BodyGasReference.BulkDemandSnapshot, area: Double,
        liquidVolume: Double, displacedVolume:Double = 0, environment: BodyGasReference.Environment,
        tensionScale: Double, thicknessScale: Double = 1) throws -> Double {
        guard liquidVolume.isFinite, liquidVolume >= 0, displacedVolume.isFinite else { throw HydrostaticRefusal.invalidParameters }
        let state = try reference.evaluateBulkDemand(snapshot, area: area,
            environment: environment, tensionScale: tensionScale, thicknessScale: thicknessScale).state
        let dry = state.volume.midpoint - liquidVolume - displacedVolume
        guard dry >= 0 else { throw HydrostaticRefusal.capacityExceeded }
        return (environment.pressure + state.pressure.midpoint) * dry / environment.rt
    }
    public static func target(reference: BodyGasReference,
        snapshot: BodyGasReference.BulkDemandSnapshot, gasMoles: Double,
        liquidVolume: Double, displacedVolume:Double = 0, environment: BodyGasReference.Environment,
        tensionScale: Double, thicknessScale: Double = 1,
        tolerance: Double = 1e-9, budget: Int = 80) throws -> Target {
        guard gasMoles.isFinite, gasMoles >= 0, liquidVolume.isFinite, liquidVolume >= 0, displacedVolume.isFinite,
              gasMoles > 0 || liquidVolume > 0, tolerance.isFinite, tolerance > 0, budget > 0 else {
            throw HydrostaticRefusal.invalidParameters
        }
        var lo = reference.deflatedArea.hi, hi = snapshot.strictUpperArea
        func demand(_ a:Double) throws -> Double {
            let volume = try reference.volume(area: BodyInterval(a)).midpoint
            // Below the minimum area capable of holding the specified water,
            // no positive gas stock fits. This is a root lower bound only;
            // it is never published as a physical liquid state.
            if volume <= liquidVolume+displacedVolume { return 0 }
            return try Self.gasMoles(reference: reference, snapshot: snapshot, area: a,
                liquidVolume: liquidVolume, displacedVolume:displacedVolume, environment: environment,
                tensionScale: tensionScale, thicknessScale: thicknessScale)
        }
        // Without gas, the n -> 0 limit of the same root: the water holds its
        // own volume, so the target is the smallest area whose capacity holds
        // the water (and the displaced volume).
        func below(_ a:Double) throws -> Bool { gasMoles > 0 ? try demand(a) < gasMoles : try demand(a) <= 0 }
        guard try demand(lo) <= gasMoles, gasMoles > 0 ? try demand(hi) >= gasMoles : try demand(hi) > 0 else {
            throw HydrostaticRefusal.capacityExceeded
        }
        var count = 0
        while count < budget && hi-lo > tolerance * max(1,abs(lo),abs(hi)) {
            let mid=lo*0.5+hi*0.5
            if !(lo < mid && mid < hi) { break }
            if try below(mid) { lo=mid } else { hi=mid }
            count += 1
        }
        return Target(lowerArea: lo, upperArea: hi, iterations: count)
    }
}
