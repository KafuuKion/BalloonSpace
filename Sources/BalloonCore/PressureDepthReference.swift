import Foundation

/// Adapter to the actual current authored material law and its V(A), not a
/// synthetic pressure spring or an inventory increment.
enum PressureDepthReference {
    static func resolve(reference: BodyGasReference, demand: BodyGasReference.BulkDemandSnapshot,
                        moles: Double, environment: BodyGasReference.Environment,
                        tensionScale: Double, thicknessScale: Double = 1,
                        displacedVolume: Double) throws -> PressureDepthEquilibrium.Result {
        let ambientCapacity = moles*environment.rt/environment.pressure+displacedVolume
        guard ambientCapacity>0 else { throw PressureDepthEquilibrium.Failure.noPositiveCapacityRoot }
        let minimum = reference.deflatedArea.hi
        let span = reference.normalArea.midpoint-reference.deflatedArea.midpoint
        // Existing selected-body V(A) inverse gives the ideal-gas upper bracket;
        // nonnegative membrane pressure can only put the actual root below it.
        let upper = (reference.deflatedArea.midpoint+span*pow(ambientCapacity/reference.normalVolume,2.0/3.0)).nextUp
        return try PressureDepthEquilibrium.solve(moles:moles,rt:environment.rt,
            ambientPressure:environment.pressure,displacedVolume:displacedVolume,
            minimumArea:minimum,upperArea:upper,areaTolerance:reference.maximumArea.lo*0x1p-34) { area in
                let state = try reference.evaluateBulkDemand(demand,area:area,environment:environment,
                    tensionScale:tensionScale,thicknessScale:thicknessScale).state
                return (state.volume.midpoint,state.pressure.midpoint)
            }
    }
}
