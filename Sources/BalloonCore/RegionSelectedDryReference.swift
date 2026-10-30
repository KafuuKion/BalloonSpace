import Foundation
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
/// Homothetic-demand diagnostics over the certified root bracket only.
/// Neither actual-pose caps nor the separately generated authored-path target
/// are certified by this receipt; physical owner acceptance remains separate.
struct SelectedDryDemandConflictReceipt {
    let domainVersion: String
    let capDiagnostics: [BodyGasReference.DemandEdgeDiagnostic]
}
struct SelectedDryTarget {
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
    var donutExitSupport: DonutZeroExitSupportedGeometry? = nil
#endif
    let area: Double
    let pressure: Double
    let bodyLambda: Double
    let shapeCoordinate: Double
    let bracket: BodyGasReference.Root
    let shapeAreaError: Double
    let demandConflictReceipt: SelectedDryDemandConflictReceipt?
}
enum SelectedDryReferenceFailure: Error {
    case staleGeometry, missingGeometry, wrongReference, wetState, invalidStock, unavailableEOS, shapeOutsideDomain
}
extension Region {
    var hasSelectedDryGasReference: Bool {
        if case .dryBody = selectedFluidReference { return true }; return false
    }
    var selectedDryBinding: DryBodyReferenceBinding? {
        if case .dryBody(let binding) = selectedFluidReference { return binding }; return nil
    }
    func prepareSelectedDryGeometry(points: [Vector2], provisional: Bool = false) throws {
        guard let binding = selectedDryBinding else { throw SelectedDryReferenceFailure.wrongReference }
        guard selectedFluidStockIsValid else { throw SelectedDryReferenceFailure.wetState }
        try refreshPressureDepthVolume(points: points)
        let p = points.map { BodyGasReference.Point(x: $0.x, y: $0.y) }
        selectedDryTarget = nil
        selectedDryGeometry = nil
        selectedDryBulkDemand = nil
        selectedDryEmptyMeasurement = nil
        selectedDryGeometryPoints = []
        selectedDryGeometryProvisional = provisional
        if moles == 0 && frozenArea == nil {
            selectedDryEmptyMeasurement = try binding.evaluator.measureFinitePose(points:p,requireCurrentCaps:!provisional)
        } else if provisional && frozenArea == nil {
            selectedDryBulkDemand = try binding.evaluator.prepareBulkDemand(points:p)
        } else {
            selectedDryGeometry = try provisional ? binding.evaluator.prepareProvisionalTrial(points:p)
                                                 : binding.evaluator.prepareTrial(points:p)
        }
        selectedDryGeometryPoints = points
    }
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
    private func dryCoordinate(reference: BodyGasReference, bracket: BodyGasReference.Root,
                               area: Double, budget workBudget: DonutZeroExitWorkBudget? = nil) throws -> (Double, Double) {
        let budget = (reference.maximumArea.lo * 0x1p-32).nextDown
        for (s, anchor) in [(-1.0,reference.deflatedArea),(0.0,reference.normalArea),(1.0,reference.maximumArea)] {
            let displacement = max(abs(bracket.lower-anchor.hi),abs(bracket.upper-anchor.lo)).nextUp
            if displacement <= budget { return (s,displacement) }
        }
        // Above MAX, coordinate 1 names the authored MAX shape; owner scales it
        // homothetically to target area. Physical stock/area remains unclipped.
        if bracket.lower >= reference.maximumArea.hi { return (1,0) }
        guard area > reference.deflatedArea.hi, area < reference.maximumArea.lo else {
            throw SelectedDryReferenceFailure.shapeOutsideDomain
        }
        var tolerance = 0x1p-34
        var refinementsRemaining = 12 // at most 960 inverse iterations per query
        while true {
            guard refinementsRemaining > 0 else { throw BodyReferenceError.refused("shape refinement budget exhausted") }
            try workBudget?.chargeShapeInverse()
            refinementsRemaining -= 1
            let root = try reference.inversePathArea(target: BodyInterval(area), tolerance:tolerance,budget:80)
            let s = root.lower*0.5 + root.upper*0.5
            let pathArea = try reference.evaluatePath(s:s,environment:reference.canonicalEnvironment,tensionScale:1).area
            let displacement = max(abs(bracket.lower-pathArea.hi),abs(bracket.upper-pathArea.lo)).nextUp
            if displacement <= budget { return (s,displacement) }
            let next = tolerance/4
            guard next > 0, next < tolerance else { throw BodyReferenceScalarBridge.Failure.exceedsBudget }
            tolerance = next
        }
    }
#else
    private func dryCoordinate(reference: BodyGasReference, bracket: BodyGasReference.Root,
                               area: Double) throws -> (Double, Double) {
        let budget = (reference.maximumArea.lo * 0x1p-32).nextDown
        for (s, anchor) in [(-1.0,reference.deflatedArea),(0.0,reference.normalArea),(1.0,reference.maximumArea)] {
            let displacement = max(abs(bracket.lower-anchor.hi),abs(bracket.upper-anchor.lo)).nextUp
            if displacement <= budget { return (s,displacement) }
        }
        // Above MAX, coordinate 1 names the authored MAX shape; owner scales it
        // homothetically to target area. Physical stock/area remains unclipped.
        if bracket.lower >= reference.maximumArea.hi { return (1,0) }
        guard area > reference.deflatedArea.hi, area < reference.maximumArea.lo else {
            throw SelectedDryReferenceFailure.shapeOutsideDomain
        }
        var tolerance = 0x1p-34
        var refinementsRemaining = 12 // at most 960 inverse iterations per query
        while true {
            guard refinementsRemaining > 0 else { throw BodyReferenceError.refused("shape refinement budget exhausted") }
            refinementsRemaining -= 1
            let root = try reference.inversePathArea(target: BodyInterval(area), tolerance:tolerance)
            let s = root.lower*0.5 + root.upper*0.5
            let pathArea = try reference.evaluatePath(s:s,environment:reference.canonicalEnvironment,tensionScale:1).area
            let displacement = max(abs(bracket.lower-pathArea.hi),abs(bracket.upper-pathArea.lo)).nextUp
            if displacement <= budget { return (s,displacement) }
            let next = tolerance/4
            guard next > 0, next < tolerance else { throw BodyReferenceScalarBridge.Failure.exceedsBudget }
            tolerance = next
        }
    }
#endif
#if BALLOON_DONUT_ZERO_EXIT_CONTINUATION
    func resolveSelectedDryTarget(points: [Vector2], moles n: Double, env: GasEnvironment, tensionScale: Double,
                                  publishTarget: Bool = true) throws -> SelectedDryTarget {
        #if BALLOON_SHARED_WET_REFERENCE_FUTURE
        // An explicitly completed empty exchange reuses the existing dry
        // zero-stock target, retaining the wet ledger and its history.
        if let wet=selectedWetCavity, n != 0 || wet.stock.volume.value != 0 {
            let target=try resolveSharedWetTarget(wet:wet,points:points,moles:n,env:env,tensionScale:tensionScale)
            if publishTarget { selectedDryTarget=target;lastValidatedDryDisplayShapeCoordinate=target.shapeCoordinate }
            return target
        }
        #endif

        if let owner = donutZeroExitOwner, owner.donutZeroExitSupportActive {
            return try owner.resolveDonutZeroExitTarget(region:self,points:points,moles:n,env:env,
                tensionScale:tensionScale,publishTarget:publishTarget)
        }
        var geometry=selectedDryGeometry, bulk=selectedDryBulkDemand
        // Preserve inherited measurement side effects even if a later guard throws.
        defer { selectedDryGeometry=geometry; selectedDryBulkDemand=bulk }
        let result=try evaluateDonutExitDryTarget(points:points,moles:n,env:env,tensionScale:tensionScale,
            fixedArea:frozenArea,geometry:&geometry,bulk:&bulk,measurementPoints:selectedDryGeometryPoints,
            provisional:selectedDryGeometryProvisional,budget:nil)
        if publishTarget { selectedDryTarget=result;lastValidatedDryDisplayShapeCoordinate=result.shapeCoordinate }
        return result
    }
    func evaluateDonutExitDryTarget(points: [Vector2], moles n: Double, env: GasEnvironment, tensionScale: Double,
                                  fixedArea: Double?, geometry: inout BodyGasReference.TrialSnapshot?,
                                  bulk: inout BodyGasReference.BulkDemandSnapshot?,
                                  measurementPoints: [Vector2], provisional: Bool,
                                  budget: DonutZeroExitWorkBudget?) throws -> SelectedDryTarget {
        guard let binding = selectedDryBinding, geometry != nil || bulk != nil || selectedDryEmptyMeasurement != nil else {
            throw SelectedDryReferenceFailure.missingGeometry
        }
        guard points.count == measurementPoints.count,
              zip(points,measurementPoints).allSatisfy({ $0.x == $1.x && $0.y == $1.y }) else {
            throw SelectedDryReferenceFailure.staleGeometry
        }
        guard selectedFluidStockIsValid else { throw SelectedDryReferenceFailure.wetState }
        guard n.isFinite, n >= 0 else { throw SelectedDryReferenceFailure.invalidStock }
        let reference = binding.evaluator
        let environment = try BodyGasReference.Environment(pressure:env.pressure,rt:env.rt)
        guard tensionScale.isFinite, tensionScale >= 0, thicknessScale.isFinite, thicknessScale >= 0 else {
            throw BodyReferenceError.refused("invalid runtime control")
        }
        // Measurement never authorizes a positive root. Provisional queries use
        // the explicitly versioned bulk-demand domain; strict/rigid uses trial.
        if (fixedArea != nil && geometry == nil)
            || (n > 0 && geometry == nil && bulk == nil) {
            let p=points.map { BodyGasReference.Point(x:$0.x,y:$0.y) }
            if provisional && fixedArea == nil {
                bulk = try reference.prepareBulkDemand(points:p)
            } else {
                geometry = try provisional
                    ? reference.prepareProvisionalTrial(points:p) : reference.prepareTrial(points:p)
            }
        }
        if pressureDepthDisplacedVolume != 0, fixedArea == nil, n > 0 {
            // The existing authored material law remains the recovery law. Only its
            // gas capacity includes the same-step imposed height displacement.
            let demand = try reference.prepareAuthoredNormalBulkDemand()
            let solved = try PressureDepthReference.resolve(reference: reference, demand: demand,
                moles: n, environment: environment, tensionScale: tensionScale,
                thicknessScale: thicknessScale, displacedVolume: pressureDepthDisplacedVolume)
            let root = BodyGasReference.Root(lower: solved.lowerArea, upper: solved.upperArea,
                                             iterations: solved.iterations)
            let state = try reference.evaluateBulkDemand(demand, area: solved.area,
                environment: environment, tensionScale: tensionScale, thicknessScale: thicknessScale).state
            let coordinate = try dryCoordinate(reference: reference, bracket: root, area: solved.area, budget: budget)
            let receipt: SelectedDryDemandConflictReceipt?
            if let actual = bulk {
                let enclosed = try reference.encloseBulkDemand(actual, area: BodyInterval(lo: root.lower, hi: root.upper),
                    environment: environment, tensionScale: tensionScale, thicknessScale: thicknessScale)
                receipt = SelectedDryDemandConflictReceipt(domainVersion: actual.domainVersion, capDiagnostics: enclosed.capDiagnostics)
            } else { receipt = nil }
            return SelectedDryTarget(area: solved.area, pressure: solved.gaugePressure,
                bodyLambda: state.bodyLambda.midpoint, shapeCoordinate: coordinate.0, bracket: root,
                shapeAreaError: coordinate.1, demandConflictReceipt: receipt)
        }
        let result: SelectedDryTarget
        if let fixed = fixedArea {
            guard let geometry = geometry else { throw SelectedDryReferenceFailure.missingGeometry }
            // Preserve explicit rigid area/EOS behavior; this is not a membrane root.
            guard fixed.isFinite, fixed > 0 else { throw SelectedDryReferenceFailure.unavailableEOS }
            let root = BodyGasReference.Root(lower:fixed,upper:fixed,iterations:0)
            let coordinate = try dryCoordinate(reference:reference,bracket:root,area:fixed,budget:budget)
            let state = try reference.evaluateTrial(geometry,area:fixed,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale)
            let pressure: Double
            if n == 0 { pressure = 0 }
            else {
                let capacity = state.volume.midpoint - pressureDepthDisplacedVolume
                guard capacity > 0 else { throw SelectedDryReferenceFailure.unavailableEOS }
                pressure = n*env.rt/capacity-env.pressure
                guard pressure.isFinite else { throw SelectedDryReferenceFailure.unavailableEOS }
            }
            result = SelectedDryTarget(area:fixed,pressure:pressure,bodyLambda:state.bodyLambda.midpoint,
                shapeCoordinate:coordinate.0,bracket:root,shapeAreaError:coordinate.1,demandConflictReceipt:nil)
        } else if n == 0 {
            let d = reference.deflatedArea
            let root = BodyGasReference.Root(lower:d.lo,upper:d.hi,iterations:0)
            let measuredArea: BodyInterval
            let measuredLambda: BodyInterval
            if let measured = selectedDryEmptyMeasurement {
                measuredArea = measured.area; measuredLambda = measured.bodyLambda
            } else if let demand = bulk {
                measuredArea = demand.area; measuredLambda = demand.bodyLambda
            } else if let geometry = geometry {
                measuredArea = geometry.area; measuredLambda = geometry.bodyLambda
            } else { throw SelectedDryReferenceFailure.missingGeometry }
            let lambda = measuredLambda.midpoint * (d.midpoint/measuredArea.midpoint).squareRoot()
            guard lambda.isFinite, lambda > 0 else { throw SelectedDryReferenceFailure.missingGeometry }
            result = SelectedDryTarget(area:d.midpoint,pressure:0,bodyLambda:lambda,
                                       shapeCoordinate:-1,bracket:root,shapeAreaError:d.width,demandConflictReceipt:nil)
        } else {
            guard geometry != nil || bulk != nil else { throw SelectedDryReferenceFailure.missingGeometry }
            // The live contour remains the measurement/cap diagnostic. Its
            // compression must not redefine the free recovery equilibrium.
            // Strict trial, rigid and empty-stock semantics stay unchanged.
            let recoveryBulk: BodyGasReference.BulkDemandSnapshot? = try bulk == nil
                ? nil : reference.prepareAuthoredNormalBulkDemand()
            var tolerance = reference.maximumArea.lo*0x1p-34
            var refinementsRemaining = 12 // aggregate inverse work is bounded
            while true {
                guard refinementsRemaining > 0 else { throw BodyReferenceError.refused("equilibrium refinement budget exhausted") }
                try budget?.chargeFreeRefinement()
                refinementsRemaining -= 1
                let root: BodyGasReference.Root
                if let demand = recoveryBulk {
                    root = try reference.inverseBulkDemandStock(demand,target:BodyInterval(n),environment:environment,
                        tensionScale:tensionScale,thicknessScale:thicknessScale,tolerance:tolerance,budget:80)
                } else if let geometry = geometry {
                    root = try reference.inverseTrialStock(geometry,target:BodyInterval(n),environment:environment,
                        tensionScale:tensionScale,thicknessScale:thicknessScale,tolerance:tolerance,budget:80)
                } else { throw SelectedDryReferenceFailure.missingGeometry }
                do {
                    let scalar = try BodyReferenceScalarBridge.areaRepresentative(root,authoredMaximumArea:reference.maximumArea)
                    let state: BodyGasReference.State
                    if let demand = recoveryBulk {
                        state = try reference.evaluateBulkDemand(demand,area:scalar.area,environment:environment,
                            tensionScale:tensionScale,thicknessScale:thicknessScale).state
                    } else if let geometry = geometry {
                        state = try reference.evaluateTrial(geometry,area:scalar.area,environment:environment,
                            tensionScale:tensionScale,thicknessScale:thicknessScale)
                    } else { throw SelectedDryReferenceFailure.missingGeometry }
                    let pressure = try BodyReferenceScalarBridge.pressureRepresentative(reference:reference,actualMoles:n,
                        area:scalar,membranePressureAtRepresentative:state.pressure,environment:environment)
                    let coordinate = try dryCoordinate(reference:reference,bracket:root,area:scalar.area,budget:budget)
                    let receipt: SelectedDryDemandConflictReceipt?
                    if let demand = bulk {
                        let enclosed = try reference.encloseBulkDemand(demand,area:BodyInterval(lo:root.lower,hi:root.upper),environment:environment,
                            tensionScale:tensionScale,thicknessScale:thicknessScale)
                        receipt = SelectedDryDemandConflictReceipt(domainVersion:demand.domainVersion,capDiagnostics:enclosed.capDiagnostics)
                    } else { receipt = nil }
                    result = SelectedDryTarget(area:scalar.area,pressure:pressure.gaugePressure,bodyLambda:state.bodyLambda.midpoint,
                        shapeCoordinate:coordinate.0,bracket:root,shapeAreaError:coordinate.1,demandConflictReceipt:receipt)
                    break
                } catch BodyReferenceScalarBridge.Failure.exceedsBudget, BodyReferenceScalarBridge.Failure.unavailableEOS {
                    let next = tolerance/4
                    guard next > 0, next < tolerance else { throw BodyReferenceScalarBridge.Failure.exceedsBudget }
                    tolerance = next
                }
            }
        }
        return result
    }
#else
    func resolveSelectedDryTarget(points: [Vector2], moles n: Double, env: GasEnvironment, tensionScale: Double,
                                  publishTarget: Bool = true) throws -> SelectedDryTarget {
        #if BALLOON_SHARED_WET_REFERENCE_FUTURE
        // An explicitly completed empty exchange reuses the existing dry
        // zero-stock target, retaining the wet ledger and its history.
        if let wet=selectedWetCavity, n != 0 || wet.stock.volume.value != 0 {
            let target=try resolveSharedWetTarget(wet:wet,points:points,moles:n,env:env,tensionScale:tensionScale)
            if publishTarget { selectedDryTarget=target;lastValidatedDryDisplayShapeCoordinate=target.shapeCoordinate }
            return target
        }
        #endif

        guard let binding = selectedDryBinding, selectedDryGeometry != nil || selectedDryBulkDemand != nil || selectedDryEmptyMeasurement != nil else {
            throw SelectedDryReferenceFailure.missingGeometry
        }
        guard points.count == selectedDryGeometryPoints.count,
              zip(points,selectedDryGeometryPoints).allSatisfy({ $0.x == $1.x && $0.y == $1.y }) else {
            throw SelectedDryReferenceFailure.staleGeometry
        }
        guard selectedFluidStockIsValid else { throw SelectedDryReferenceFailure.wetState }
        guard n.isFinite, n >= 0 else { throw SelectedDryReferenceFailure.invalidStock }
        let reference = binding.evaluator
        let environment = try BodyGasReference.Environment(pressure:env.pressure,rt:env.rt)
        guard tensionScale.isFinite, tensionScale >= 0, thicknessScale.isFinite, thicknessScale >= 0 else {
            throw BodyReferenceError.refused("invalid runtime control")
        }
        // Measurement never authorizes a positive root. Provisional queries use
        // the explicitly versioned bulk-demand domain; strict/rigid uses trial.
        if (frozenArea != nil && selectedDryGeometry == nil)
            || (n > 0 && selectedDryGeometry == nil && selectedDryBulkDemand == nil) {
            let p=points.map { BodyGasReference.Point(x:$0.x,y:$0.y) }
            if selectedDryGeometryProvisional && frozenArea == nil {
                selectedDryBulkDemand = try reference.prepareBulkDemand(points:p)
            } else {
                selectedDryGeometry = try selectedDryGeometryProvisional
                    ? reference.prepareProvisionalTrial(points:p) : reference.prepareTrial(points:p)
            }
        }
        let result: SelectedDryTarget
        if let fixed = frozenArea {
            guard let geometry = selectedDryGeometry else { throw SelectedDryReferenceFailure.missingGeometry }
            // Preserve explicit rigid area/EOS behavior; this is not a membrane root.
            guard fixed.isFinite, fixed > 0 else { throw SelectedDryReferenceFailure.unavailableEOS }
            let root = BodyGasReference.Root(lower:fixed,upper:fixed,iterations:0)
            let coordinate = try dryCoordinate(reference:reference,bracket:root,area:fixed)
            let state = try reference.evaluateTrial(geometry,area:fixed,environment:environment,tensionScale:tensionScale,thicknessScale:thicknessScale)
            let pressure: Double
            if n == 0 { pressure = 0 }
            else {
                guard state.volume.lo > 0 else { throw SelectedDryReferenceFailure.unavailableEOS }
                pressure = n*env.rt/state.volume.midpoint-env.pressure
                guard pressure.isFinite else { throw SelectedDryReferenceFailure.unavailableEOS }
            }
            result = SelectedDryTarget(area:fixed,pressure:pressure,bodyLambda:state.bodyLambda.midpoint,
                shapeCoordinate:coordinate.0,bracket:root,shapeAreaError:coordinate.1,demandConflictReceipt:nil)
        } else if n == 0 {
            let d = reference.deflatedArea
            let root = BodyGasReference.Root(lower:d.lo,upper:d.hi,iterations:0)
            let measuredArea: BodyInterval
            let measuredLambda: BodyInterval
            if let measured = selectedDryEmptyMeasurement {
                measuredArea = measured.area; measuredLambda = measured.bodyLambda
            } else if let demand = selectedDryBulkDemand {
                measuredArea = demand.area; measuredLambda = demand.bodyLambda
            } else if let geometry = selectedDryGeometry {
                measuredArea = geometry.area; measuredLambda = geometry.bodyLambda
            } else { throw SelectedDryReferenceFailure.missingGeometry }
            let lambda = measuredLambda.midpoint * (d.midpoint/measuredArea.midpoint).squareRoot()
            guard lambda.isFinite, lambda > 0 else { throw SelectedDryReferenceFailure.missingGeometry }
            result = SelectedDryTarget(area:d.midpoint,pressure:0,bodyLambda:lambda,
                                       shapeCoordinate:-1,bracket:root,shapeAreaError:d.width,demandConflictReceipt:nil)
        } else {
            guard selectedDryGeometry != nil || selectedDryBulkDemand != nil else { throw SelectedDryReferenceFailure.missingGeometry }
            // The live contour remains the measurement/cap diagnostic. Its
            // compression must not redefine the free recovery equilibrium.
            // Strict trial, rigid and empty-stock semantics stay unchanged.
            let recoveryBulk: BodyGasReference.BulkDemandSnapshot? = try selectedDryBulkDemand == nil
                ? nil : reference.prepareAuthoredNormalBulkDemand()
            var tolerance = reference.maximumArea.lo*0x1p-34
            var refinementsRemaining = 12 // aggregate inverse work is bounded
            while true {
                guard refinementsRemaining > 0 else { throw BodyReferenceError.refused("equilibrium refinement budget exhausted") }
                refinementsRemaining -= 1
                let root: BodyGasReference.Root
                if let demand = recoveryBulk {
                    root = try reference.inverseBulkDemandStock(demand,target:BodyInterval(n),environment:environment,
                        tensionScale:tensionScale,thicknessScale:thicknessScale,tolerance:tolerance)
                } else if let geometry = selectedDryGeometry {
                    root = try reference.inverseTrialStock(geometry,target:BodyInterval(n),environment:environment,
                        tensionScale:tensionScale,thicknessScale:thicknessScale,tolerance:tolerance)
                } else { throw SelectedDryReferenceFailure.missingGeometry }
                do {
                    let scalar = try BodyReferenceScalarBridge.areaRepresentative(root,authoredMaximumArea:reference.maximumArea)
                    let state: BodyGasReference.State
                    if let demand = recoveryBulk {
                        state = try reference.evaluateBulkDemand(demand,area:scalar.area,environment:environment,
                            tensionScale:tensionScale,thicknessScale:thicknessScale).state
                    } else if let geometry = selectedDryGeometry {
                        state = try reference.evaluateTrial(geometry,area:scalar.area,environment:environment,
                            tensionScale:tensionScale,thicknessScale:thicknessScale)
                    } else { throw SelectedDryReferenceFailure.missingGeometry }
                    let pressure = try BodyReferenceScalarBridge.pressureRepresentative(reference:reference,actualMoles:n,
                        area:scalar,membranePressureAtRepresentative:state.pressure,environment:environment)
                    let coordinate = try dryCoordinate(reference:reference,bracket:root,area:scalar.area)
                    let receipt: SelectedDryDemandConflictReceipt?
                    if let demand = selectedDryBulkDemand {
                        let enclosed = try reference.encloseBulkDemand(demand,area:BodyInterval(lo:root.lower,hi:root.upper),environment:environment,
                            tensionScale:tensionScale,thicknessScale:thicknessScale)
                        receipt = SelectedDryDemandConflictReceipt(domainVersion:demand.domainVersion,capDiagnostics:enclosed.capDiagnostics)
                    } else { receipt = nil }
                    result = SelectedDryTarget(area:scalar.area,pressure:pressure.gaugePressure,bodyLambda:state.bodyLambda.midpoint,
                        shapeCoordinate:coordinate.0,bracket:root,shapeAreaError:coordinate.1,demandConflictReceipt:receipt)
                    break
                } catch BodyReferenceScalarBridge.Failure.exceedsBudget, BodyReferenceScalarBridge.Failure.unavailableEOS {
                    let next = tolerance/4
                    guard next > 0, next < tolerance else { throw BodyReferenceScalarBridge.Failure.exceedsBudget }
                    tolerance = next
                }
            }
        }
        if publishTarget {
            selectedDryTarget = result
            lastValidatedDryDisplayShapeCoordinate = result.shapeCoordinate
        }
        return result
    }
#endif
    // nil is an explicitly unavailable instantaneous 0/0 diagnostic, never force pressure.
    func checkedSelectedDryInstantaneousPressure(env: GasEnvironment) throws -> Double? {
        guard hasSelectedDryGasReference, moles.isFinite, moles >= 0, selectedFluidStockIsValid,
              env.pressure.isFinite, env.pressure > 0, env.rt.isFinite, env.rt > 0 else {
            throw SelectedDryReferenceFailure.invalidStock
        }
        let v = volume() - liquidVolume
        guard v.isFinite, v >= 0 else { throw SelectedDryReferenceFailure.unavailableEOS }
        if v == 0 {
            if moles == 0 { return nil }
            throw SelectedDryReferenceFailure.unavailableEOS
        }
        let pressure = moles*env.rt/v-env.pressure
        guard pressure.isFinite else { throw SelectedDryReferenceFailure.unavailableEOS }
        return pressure
    }

    func checkedSelectedDryShapeCoordinate() throws -> Double {
        guard hasSelectedDryGasReference, let target = selectedDryTarget else {
            throw SelectedDryReferenceFailure.missingGeometry
        }
        return target.shapeCoordinate
    }
    func checkedEquilibriumArea(points: [Vector2], env: GasEnvironment, law: LatexLaw, tensionScale: Double) throws -> Double {
        if hasSelectedDryGasReference { return try resolveSelectedDryTarget(points:points,moles:moles,env:env,tensionScale:tensionScale).area }
        return equilibriumArea(perimeterNow:max(perimeter,1e-9),areaNow:max(area,1e-9),env:env,law:law,tensionScale:tensionScale)
    }
    func checkedEquilibriumPressure(points: [Vector2], moles n: Double? = nil, env: GasEnvironment, law: LatexLaw,
                                    tensionScale: Double) throws -> Double {
        if hasSelectedDryGasReference {
            return try resolveSelectedDryTarget(points:points,moles:n ?? moles,env:env,tensionScale:tensionScale,publishTarget:false).pressure
        }
        if let n { return equilibriumPressure(moles:n,env:env,law:law,tensionScale:tensionScale) }
        return equilibriumPressure(env:env,law:law,tensionScale:tensionScale)
    }
}
#else
extension Region {
    func checkedEquilibriumArea(points: [Vector2], env: GasEnvironment, law: LatexLaw, tensionScale: Double) throws -> Double {
        equilibriumArea(perimeterNow:max(perimeter,1e-9),areaNow:max(area,1e-9),env:env,law:law,tensionScale:tensionScale)
    }
    func checkedEquilibriumPressure(points: [Vector2], moles n: Double? = nil, env: GasEnvironment, law: LatexLaw,
                                    tensionScale: Double) throws -> Double {
        if let n { return equilibriumPressure(moles:n,env:env,law:law,tensionScale:tensionScale) }
        return equilibriumPressure(env:env,law:law,tensionScale:tensionScale)
    }
}
#endif

#if BALLOON_SHARED_WET_REFERENCE_FUTURE && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
extension Region {
    private func resolveSharedWetTarget(wet: SelectedWetCavity, points:[Vector2],moles n:Double,
        env:GasEnvironment,tensionScale:Double) throws -> SelectedDryTarget {
        guard wet.validates(region:self), n==moles, frozenArea==nil,
              let binding=selectedDryBinding, binding.evaluator === wet.reference else {
            throw SelectedDryReferenceFailure.invalidStock
        }
        // The complete live stock/reference/frozen-area admission above is
        // still performed on every query. This solver does not consume points:
        // its only variable inputs are these six scalar bit patterns. Keep
        // reference ownership in the immutable cavity, and never cache failure.
        let displaced=try wet.pressureDisplacement(points:points)
        let demandKey=[n.bitPattern,liquidVolume.bitPattern,displaced.bitPattern,env.pressure.bitPattern,
            env.rt.bitPattern,tensionScale.bitPattern,thicknessScale.bitPattern]
        if let cached=wet.resolvedMaterialDemand,cached.key == demandKey {
            let observation=NC7PerformanceObservation.begin("wet.material-demand-cache-hit")
            NC7PerformanceObservation.end(observation)
            return cached.target
        }
        let observation=NC7PerformanceObservation.begin("wet.material-demand-cache-miss")
        defer { NC7PerformanceObservation.end(observation) }
        let ref=wet.reference
        let demand=try ref.prepareAuthoredNormalBulkDemand()
        let environment=try BodyGasReference.Environment(pressure:env.pressure,rt:env.rt)
        let target=try WetBulkDemand.target(reference:ref,snapshot:demand,gasMoles:n,
            liquidVolume:liquidVolume,displacedVolume:displaced,environment:environment,tensionScale:tensionScale,
            thicknessScale:thicknessScale,tolerance:ref.maximumArea.lo*0x1p-36)
        let root=BodyGasReference.Root(lower:target.lowerArea,upper:target.upperArea,iterations:target.iterations)
        let scalar=try BodyReferenceScalarBridge.areaRepresentative(root,authoredMaximumArea:ref.maximumArea)
        let state=try ref.evaluateBulkDemand(demand,area:scalar.area,environment:environment,
            tensionScale:tensionScale,thicknessScale:thicknessScale).state
        let volume=try ref.volume(area:BodyInterval(scalar.area)).midpoint-liquidVolume-displaced
        guard volume>0 else {throw SelectedDryReferenceFailure.unavailableEOS}
        let pressure=n*env.rt/volume-env.pressure
        let coordinate=try dryCoordinate(reference:ref,bracket:root,area:scalar.area)
        let result=SelectedDryTarget(area:scalar.area,pressure:pressure,bodyLambda:state.bodyLambda.midpoint,
            shapeCoordinate:coordinate.0,bracket:root,shapeAreaError:coordinate.1,demandConflictReceipt:nil)
        wet.resolvedMaterialDemand=(demandKey,result)
        return result
    }
}
#endif
