import Foundation

/// Successful gas-phase physical field, carried only on the World substep stack.
/// The cavity owns immutable stock/reference/domain values. Any changed cavity,
/// actual geometry or environment must use the complete evaluator again.
struct PreparedWetPhysicalField {
    private let cavity: SelectedWetCavity
    private let points: [Vector2]
    private let environment: GasEnvironment
    private let evaluation: VariableCapacityHydrostatic.Evaluation
    init(cavity: SelectedWetCavity, points: [Vector2], env: GasEnvironment,
         evaluation: VariableCapacityHydrostatic.Evaluation) {
        self.cavity=cavity;self.points=points;self.environment=env;self.evaluation=evaluation
    }
    func matching(cavity: SelectedWetCavity, points: [Vector2],
                  env: GasEnvironment) -> VariableCapacityHydrostatic.Evaluation? {
        guard cavity === self.cavity, points.count == self.points.count,
              env.pressure.bitPattern == environment.pressure.bitPattern,
              env.density.bitPattern == environment.density.bitPattern,
              env.temperature.bitPattern == environment.temperature.bitPattern,
              env.gravity.x.bitPattern == environment.gravity.x.bitPattern,
              env.gravity.y.bitPattern == environment.gravity.y.bitPattern else {return nil}
        for i in points.indices {
            guard points[i].x.bitPattern == self.points[i].x.bitPattern,
                  points[i].y.bitPattern == self.points[i].y.bitPattern else {return nil}
        }
        return evaluation
    }
}

/// Frozen numerical inputs only. Evaluation never reads a cavity, calibrated
/// reference, Region, body, owner, or World, so the next step may proceed.
struct SelectedWetEvaluationRequest: Sendable {
    let proposal: LiquidInventoryProposal
    let positions: [HydroPoint]
    let outer: [Int]
    let holes: [[Int]]
    let knots: [Int]
    let lips: [Int]
    let nozzleVertices: Set<Int>
    let capacity: Double
    let capacityGradient: [HydroPoint]
    let up: HydroPoint
    let density: Double
    let gravity: Double
    let rt: Double
    let ambientPressure: Double
    let context: HydrostaticEvaluationContext
    let crossingResolution: WetCrossingResolution
    /// `capacity` is the water's own volume (SelectedWetCavity.makeEvaluationRequest).
    let waterFillsCavity: Bool

    func evaluate() throws -> VariableCapacityHydrostatic.Evaluation {
        try VariableCapacityHydrostatic.evaluateLocallySealed(proposal:proposal,
            positions:positions,outer:outer,holes:holes,knots:knots,lips:lips,nozzleVertices:nozzleVertices,
            capacity:capacity,capacityGradient:capacityGradient,up:up,
            density:density,gravity:gravity,rt:rt,ambientPressure:ambientPressure,context:context,
            crossings:crossingResolution,waterFillsCavity:waterFillsCavity)
    }
}

/// Explicit future wet binding. The dry binding below is reused only for its
/// immutable calibrated material reference; its dry inventory law is replaced.
/// One stock, one locally sealed cavity, no region water reservoirs.
final class SelectedWetCavity {
    let pressureDepthField: PressureDepthVolumeField?
    let stock: LiquidInventory
    let reference: BodyGasReference
    let bodyIndices: [Int]
    let calibratedAreaCycles: [[Int]]
    let outer: [Int]
    let holes: [[Int]]
    let knots: [Int]
    let lips: [Int]
    let nozzleVertices: Set<Int>
    // Future 2D single-inventory cavity: use one reference water level across
    // all intervals, including contact-separated low pockets. This engineering
    // approximation does not simulate independent trapped-pool hydraulics.
    // No command-end context switch or second stock owner.
    let evaluationContext:HydrostaticEvaluationContext
    /// What the wet cavity does with a crossing of its outline. `.withinLoop`:
    /// every crossing within one material loop is resolved, shorter side cut
    /// out at the crossing point (LoopFoldResolution); a crossing between loops
    /// refuses. This goes beyond the dry membrane's invariant (only crossings at
    /// most SoftBalloon.numericalSelfContactLocalRing edges apart), because a
    /// body pressed flat under water (a window onto the floor) can carry a
    /// remote crossing of one loop for a substep (Notes: ring 13-30).
    /// `.localRing(_:)` limits the resolution to that ring; `.strictOutline`
    /// keeps the strict simple-outline cavity only.
    static var crossingResolution: WetCrossingResolution = .withinLoop
    // One exact memo of a pure inventory/material demand, not live geometry.
    // Replacing stock/reference creates a new cavity and an empty memo.
    var resolvedMaterialDemand: (key: [UInt64], target: SelectedDryTarget)?
    init(stock: LiquidInventory, reference: BodyGasReference, bodyIndices: [Int],
         outer: [Int], holes: [[Int]], knots: [Int], lips: [Int], nozzleVertices: Set<Int>,
         calibratedAreaCycles: [[Int]]? = nil,
         evaluationContext:HydrostaticEvaluationContext = .uniformSharedCavityApproximation,
         pressureDepthField:PressureDepthVolumeField? = nil) {
        self.pressureDepthField=pressureDepthField
        self.calibratedAreaCycles=calibratedAreaCycles ?? [bodyIndices]
        self.stock=stock; self.reference=reference; self.bodyIndices=bodyIndices
        self.outer=outer; self.holes=holes; self.knots=knots; self.lips=lips
        self.nozzleVertices=nozzleVertices;self.evaluationContext=evaluationContext
    }
    func replacingStock(_ value: LiquidInventory) -> SelectedWetCavity {
        SelectedWetCavity(stock:value,reference:reference,bodyIndices:bodyIndices,outer:outer,
            holes:holes,knots:knots,lips:lips,nozzleVertices:nozzleVertices,calibratedAreaCycles:calibratedAreaCycles,evaluationContext:evaluationContext,pressureDepthField:pressureDepthField)
    }
    func withEvaluationContext(_ context:HydrostaticEvaluationContext)->SelectedWetCavity {
        SelectedWetCavity(stock:stock,reference:reference,bodyIndices:bodyIndices,outer:outer,
            holes:holes,knots:knots,lips:lips,nozzleVertices:nozzleVertices,calibratedAreaCycles:calibratedAreaCycles,evaluationContext:context,pressureDepthField:pressureDepthField)
    }
    func withPressureDepth(_ field:PressureDepthVolumeField?) -> SelectedWetCavity {
        SelectedWetCavity(stock:stock,reference:reference,bodyIndices:bodyIndices,outer:outer,
            holes:holes,knots:knots,lips:lips,nozzleVertices:nozzleVertices,calibratedAreaCycles:calibratedAreaCycles,
            evaluationContext:evaluationContext,pressureDepthField:field)
    }
    func pressureDisplacement(points:[Vector2]) throws -> Double {
        guard let field=pressureDepthField else {return 0}
        return try field.displacedVolume(orientedLoops:calibratedAreaCycles.map{cycle in cycle.map{SIMD2(points[$0].x,points[$0].y)}})
    }
    func evaluate(points: [Vector2], env: GasEnvironment,
                  preparedField: PreparedWetPhysicalField?) throws -> VariableCapacityHydrostatic.Evaluation {
        if let value=preparedField?.matching(cavity:self,points:points,env:env) {
            return value
        }
        return try evaluate(points:points,env:env)
    }
    func evaluate(points: [Vector2], env: GasEnvironment) throws -> VariableCapacityHydrostatic.Evaluation {
        try makeEvaluationRequest(points:points,env:env).evaluate()
    }
    /// Called on the original owner queue. All reference/cavity access and
    /// capacity preparation finishes before the detached value is returned.
    func makeEvaluationRequest(points: [Vector2], env: GasEnvironment) throws -> SelectedWetEvaluationRequest {
        let p=points.map{HydroPoint($0.x,$0.y)}
        let capacity=try CalibratedCavityCapacity.evaluate(reference:reference,points:p,calibratedAreaCycles:calibratedAreaCycles)
        let displaced=try pressureDisplacement(points:points)
        let volume=capacity.volume-displaced
        guard volume>=0 else {throw SelectedDryReferenceFailure.unavailableEOS}
        var gradient=capacity.gradient
        if let field=pressureDepthField {
            let d=try field.displacedGradient(points:points,cycles:calibratedAreaCycles)
            for i in gradient.indices {gradient[i].x -= d[i].x;gradient[i].y -= d[i].y}
        }
        // At the exactly collapsed dry reference the calibrated capacity is
        // zero. A newly requested gas stock first opens the existing material
        // target; no finite hydrostatic gas pressure exists at that instant.
        // Suppress only that evaluation, not the actual gas inventory/ledger.
        // Positive capacity resumes the unchanged full gas/water EOS immediately.
        //
        // The same instant with water: the water holds its own volume. Where
        // the geometry's capacity is not above the water, the water fills the
        // cavity and leaves no dry room, so any gas has no finite pressure at
        // that instant. The evaluation sees the water alone in a cavity of its
        // own volume (no geometric capacity derivative); the material target,
        // which holds the gas and the water, opens the body. An emptied body
        // filled with water holds it.
        let water=stock.volume.value
        let fills=water > 0 && volume <= water
        let evaluationStock = (volume == 0 && water == 0) || fills
            ? try stock.replacingGasSpecies([]) : stock
        if fills { gradient=Array(repeating:.zero,count:gradient.count) }
        let proposal=try evaluationStock.proposeBookkeepingPiece(pump:.zero,requestedOutput:.zero,
            unverifiedCavityCapacity:fills ? Self.waterHeldCapacity:CubicMetres(volume))
        let gravity=env.gravity.length
        // Zero-gravity level has no unique physical orientation. Retain a finite
        // reference plane but its hydrostatic force/energy is exactly zero.
        let up=gravity>0 ? HydroPoint(-env.gravity.x/gravity,-env.gravity.y/gravity):HydroPoint(0,1)
        return SelectedWetEvaluationRequest(proposal:proposal,
            positions:p,outer:outer,holes:holes,knots:knots,lips:lips,nozzleVertices:nozzleVertices,
            capacity:fills ? water:volume,capacityGradient:gradient,up:up,
            density:PhysicsConstants.waterDensity,gravity:gravity,rt:env.rt,ambientPressure:env.pressure,context:evaluationContext,
            crossingResolution:Self.crossingResolution,waterFillsCavity:fills)
    }
    /// Ledger capacity for a water piece of this cavity's stock. The water
    /// holds its own volume (makeEvaluationRequest): the cavity is never
    /// smaller than the water in it, so the ledger's capacity check does not
    /// bind; the physical evaluation of the candidate stock decides.
    static let waterHeldCapacity=try! CubicMetres(Double.greatestFiniteMagnitude)
    func validates(region: Region) -> Bool {
        region.liquidVolume == stock.volume.value &&
        region.moles == stock.gasSpeciesMoles.reduce(0){$0+$1.moles.value}
    }
}

/// The existing GasNetwork checkpoint already owns exact mixture/ramp values.
/// This optional marker selects the matching material/cavity reconstruction; it
/// is not a second inventory archive or an alternate gas-species registry.
struct SharedWetReferenceArchive: Codable {
    let version: String
    let material: DryBodyReferenceDescriptor
    let ledger: LiquidInventory?
}
