import Foundation

/// A caller supplies its existing calibrated cavity capacity and its derivative
/// on these exact vertices. This does not replace calibration with a new area law.
/// No World admission or inventory mutation is performed here.
public enum VariableCapacityHydrostatic {
    public struct Evaluation: Sendable {
        public let reference: HydrostaticEvaluation
        public let depth: Double
        public let waterGradient: [HydroPoint]
        public let totalGradient: [HydroPoint]
        // Same evaluated physical domain, not a second presentation solve.
        var sealVertexIndices: [Int] = []
        public var energy: Double { reference.energy }
    }

    /// Keep all material before the knot, including the neck. Only the
    /// explicitly nozzle-owned outlet arc is replaced by the existing seal.
    /// `crossings`: what to do with an outline the strict seal refuses for a
    /// crossing. `.strictOutline` refuses it; otherwise the knot-sealed outline
    /// is evaluated with the crossings the option admits resolved, shorter side
    /// cut out (LoopFoldResolution). The App's World passes
    /// SelectedWetCavity.crossingResolution.
    public static func evaluateLocallySealed(proposal: LiquidInventoryProposal,
        positions: [HydroPoint], outer: [Int], holes: [[Int]] = [],
        knots: [Int], lips: [Int], nozzleVertices: Set<Int>,
        capacity: Double, capacityGradient: [HydroPoint],
        up: HydroPoint = HydroPoint(0,1), density: Double = 998.21,
        gravity: Double = 9.80665, rt: Double = 2437.384716,
        ambientPressure: Double = 0,
        context:HydrostaticEvaluationContext = .physicalConnectedPools,
        crossings: WetCrossingResolution = .strictOutline, waterFillsCavity: Bool = false) throws -> Evaluation {
        let domain: FixedDepthCavity
        var folds: LoopFoldResolution?
        var foldSeal: [Int]?
        do {
            domain = try FixedDepthCavity.locallySealed(positions: positions,
                outer: outer, holes: holes, knots: knots, lips: lips,
                nozzleVertices: nozzleVertices, depth: .fixed(1))
        } catch HydrostaticRefusal.intersectingBoundary where crossings != .strictOutline {
            let start = DispatchTime.now().uptimeNanoseconds
            defer { if let folds { LoopFoldStatistics.record(folds:folds.folds,
                nanoseconds:DispatchTime.now().uptimeNanoseconds &- start) } }
            // The knot seal, as the strict path's first choice; its loop folds cut out.
            let sealed = try FixedDepthCavity.knotSealedOuter(outer:outer,knots:knots,lips:lips,nozzleVertices:nozzleVertices)
            let resolved = try FixedDepthCavity.resolvingLoopFolds(positions:positions,loops:[sealed]+holes,
                rings:[outer]+holes,resolution:crossings)
            guard resolved.folds > 0 else { throw HydrostaticRefusal.intersectingBoundary }
            domain = try FixedDepthCavity(positions:resolved.positions,outer:resolved.outer,holes:resolved.holes,depth:.fixed(1))
            folds = resolved
            // The seal stays the knot chord, in the orientation the cavity normalized to.
            foldSeal = domain.loops[0] == resolved.outer ? sealed : Array(sealed.reversed())
        }
        try validateCapacity(capacity,gradient:capacityGradient,positionsCount:positions.count)
        let normalizedDomain=try domain.replacingDepth(.fixed(1))
        var result = try evaluateValidated(proposal:proposal,unit:normalizedDomain,
            capacity:capacity,capacityGradient:capacityGradient,
            up:up,density:density,gravity:gravity,rt:rt,
            ambientPressure:ambientPressure,context:context,folds:folds,waterFillsCavity:waterFillsCavity)
        // Loop winding/start normalization does not place the seal at last->first.
        // Identify the actual replacement edge, not an arbitrary material edge.
        // This also retains the locallySealed visible-chord fallback unchanged.
        let originalEdges=Set(outer.indices.map { i -> String in
            let a=outer[i],b=outer[(i+1)%outer.count]
            return "\(min(a,b)):\(max(a,b))"
        })
        let sealed=foldSeal ?? domain.loops[0]
        let replacementEdges=sealed.indices.compactMap { i -> [Int]? in
            let a=sealed[i],b=sealed[(i+1)%sealed.count]
            return originalEdges.contains("\(min(a,b)):\(max(a,b))") ? nil:[a,b]
        }
        guard replacementEdges.count == 1,
              replacementEdges[0].allSatisfy({nozzleVertices.contains($0)}) else {
            throw HydrostaticRefusal.ambiguousSeal
        }
        result.sealVertexIndices = replacementEdges[0]
        return result
    }

    public static func evaluate(proposal: LiquidInventoryProposal,
        positions: [HydroPoint], outer: [Int], holes: [[Int]] = [],
        capacity: Double, capacityGradient: [HydroPoint],
        up: HydroPoint = HydroPoint(0,1), density: Double = 998.21,
        gravity: Double = 9.80665, rt: Double = 2437.384716,
        ambientPressure: Double = 0,
        context:HydrostaticEvaluationContext = .physicalConnectedPools) throws -> Evaluation {
        try validateCapacity(capacity,gradient:capacityGradient,positionsCount:positions.count)
        let unit = try FixedDepthCavity(positions:positions,outer:outer,holes:holes,depth:.fixed(1))
        return try evaluateValidated(proposal:proposal,unit:unit,capacity:capacity,
            capacityGradient:capacityGradient,up:up,density:density,gravity:gravity,
            rt:rt,ambientPressure:ambientPressure,context:context)
    }

    private static func validateCapacity(_ capacity:Double,gradient:[HydroPoint],positionsCount:Int) throws {
        guard capacity.isFinite,capacity>=0,gradient.count==positionsCount,
              gradient.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else {
            throw HydrostaticRefusal.invalidParameters
        }
    }
    // Only values constructed by the complete public geometry validator enter
    // here. One current locally sealed domain serves capacity, pressure, force
    // and water level; no second geometry interpretation or persistent cache.
    // With `folds`, `unit` is the resolved outline over the material positions
    // plus its crossing points; every gradient returns to the material vertices
    // before it meets the material capacity gradient.
    // `waterFillsCavity`: the capacity is the water's own volume, held by a
    // gas-free stock (SelectedWetCavity.makeEvaluationRequest). The depth is
    // the water's own depth over the actual area, rounded up so the cavity
    // holds the exact stock; its level is the top of the cavity.
    private static func evaluateValidated(proposal:LiquidInventoryProposal,unit:FixedDepthCavity,
        capacity:Double,capacityGradient:[HydroPoint],up:HydroPoint,density:Double,
        gravity:Double,rt:Double,ambientPressure:Double,context:HydrostaticEvaluationContext,
        folds:LoopFoldResolution? = nil,waterFillsCavity:Bool = false) throws -> Evaluation {
        let positions=unit.positions
        if capacity == 0 {
            // V(A) is exactly zero at/below the existing deflated reference.
            // An empty accepted body has no hydrostatic level or force to solve.
            // Keep geometric validation above and reject any retained inventory.
            guard proposal.candidate.volume.value == 0,
                  proposal.candidate.gasSpeciesMoles.allSatisfy({$0.moles.value == 0}) else {
                throw HydrostaticRefusal.capacityExceeded
            }
            guard [up.x,up.y,density,gravity,rt,ambientPressure].allSatisfy({$0.isFinite}),
                  abs(HydroPoint.dot(up,up)-1)<1e-12,
                  density>0,gravity>=0,rt>0,ambientPressure>=0 else {
                throw HydrostaticRefusal.invalidParameters
            }
            let zero=Array(repeating:HydroPoint.zero,count:capacityGradient.count)
            let total=capacityGradient.map{$0 * ambientPressure}
            let level=unit.loops.flatMap{$0}.map{HydroPoint.dot(up,positions[$0])}.min()!
            let empty=HydrostaticEvaluation(cavityVolume:0,liquidVolume:0,dryGasVolume:0,
                level:level,hydrostaticEnergy:0,hydrostaticDepthDerivative:0,
                gasAndAmbientEnergy:0,hydrostaticGradient:zero,totalGradient:total,
                gasPressure:nil,wetComponents:0,dryComponents:0)
            return Evaluation(reference:empty,depth:0,waterGradient:zero,totalGradient:total)
        }
        var depth = capacity / unit.area
        var cavity = try unit.replacingDepth(.fixed(depth))
        if waterFillsCavity {
            guard proposal.candidate.volume.value == capacity,
                  proposal.candidate.gasSpeciesMoles.allSatisfy({$0.moles.value == 0}) else {
                throw HydrostaticRefusal.invalidParameters
            }
            // Representation only: the smallest depth whose cavity exceeds the
            // rounded water, hence holds the exact ledger stock.
            while !(cavity.volume > capacity) {
                depth = depth.nextUp
                cavity = try unit.replacingDepth(.fixed(depth))
            }
        }
        let evaluated = try FixedDepthHydrostatic.evaluateWithAreaGradient(proposal: proposal, cavity: cavity,
            up: up, density: density, gravity: gravity, rt: rt, ambientPressure: ambientPressure, context:context)
        var fixed = evaluated.evaluation
        var areaGradient = materialAreaGradient(positions:positions,unitLoops:unit.loops,
            cavityLoops:cavity.loops,fixedGradient:evaluated.areaGradient)
        if let folds {
            fixed = folds.materialEvaluation(fixed)
            areaGradient = folds.materialGradient(areaGradient)
        }
        let depthGradient = zip(capacityGradient,areaGradient).map {
            ($0 - $1 * depth) * (1 / unit.area)
        }
        let water = zip(fixed.hydrostaticGradient,depthGradient).map {
            $0 + $1 * fixed.hydrostaticDepthDerivative
        }
        let pressure = fixed.gasPressure ?? 0
        let total = zip(water,capacityGradient).map { $0 + $1 * (ambientPressure-pressure) }
        guard water.allSatisfy({$0.x.isFinite && $0.y.isFinite}),
              total.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else {
            throw HydrostaticRefusal.numericalResolution
        }
        return Evaluation(reference: fixed, depth: depth, waterGradient: water, totalGradient: total)
    }
    static func materialAreaGradient(positions:[HydroPoint],unitLoops:[[Int]],
                                     cavityLoops:[[Int]],fixedGradient:[HydroPoint]) -> [HydroPoint] {
        if unitLoops == cavityLoops { return fixedGradient }
        // Depth replacement may change material-loop order. Preserve the
        // original VariableCapacity accumulation in that case.
        var original = Array(repeating: HydroPoint(0,0), count: positions.count)
        for loop in unitLoops {
            for k in loop.indices {
                let a = loop[k], b = loop[(k+1) % loop.count]
                let edge = positions[b] - positions[a]
                let contribution = HydroPoint(edge.y, -edge.x) * 0.5
                original[a] = original[a] + contribution
                original[b] = original[b] + contribution
            }
        }
        return original
    }
}
