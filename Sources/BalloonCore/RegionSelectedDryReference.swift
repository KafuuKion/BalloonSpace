import Foundation
/// Homothetic-demand diagnostics over the certified root bracket only.
/// Neither actual-pose caps nor the separately generated authored-path target
/// are certified by this receipt; physical owner acceptance remains separate.
struct SelectedDryDemandConflictReceipt {
    let domainVersion: String
    let capDiagnostics: [BodyGasReference.DemandEdgeDiagnostic]
}
struct SelectedDryTarget {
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
        } else if frozenArea != nil {
            // Rigid: a pose with no trial domain keeps its numerical bulk demand instead, on which
            // `BodyGasReference.rigidState` evaluates the frozen area.
            selectedDryGeometry = try binding.evaluator.prepareRigidTrial(points:p,provisional:provisional)
            if selectedDryGeometry == nil { selectedDryBulkDemand = try binding.evaluator.prepareBulkDemand(points:p) }
        } else {
            selectedDryGeometry = try provisional ? binding.evaluator.prepareProvisionalTrial(points:p)
                                                 : binding.evaluator.prepareTrial(points:p)
        }
        selectedDryGeometryPoints = points
    }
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
    /// Material limit (Q3/R12): the membrane is not inflated past its limit form,
    /// the authored MAX keyframe, at any softness. The free equilibrium is the root
    /// of the gas stock against the scaled membrane law; with zero tension that law
    /// is ambient pressure alone and has no bound of its own, so the shape grew
    /// without limit. Once the gas exceeds what the free membrane holds at the limit
    /// area, the area stays there (shape coordinate 1) and the further gas raises
    /// the pressure, as a limp membrane does once it is taut at its limit. Returns
    /// nil while the stock fits below the limit; the free inverse then runs unchanged.
    private func limitTarget(reference: BodyGasReference, moles n: Double,
                             environment: BodyGasReference.Environment, tensionScale: Double,
                             demand: BodyGasReference.BulkDemandSnapshot?,
                             geometry: BodyGasReference.TrialSnapshot?,
                             receiptBulk: BodyGasReference.BulkDemandSnapshot?,
                             displacedVolume: Double = 0) throws -> SelectedDryTarget? {
        let limit = reference.maximumArea
        func state(_ area: Double) throws -> BodyGasReference.State? {
            if let demand {
                return try reference.evaluateBulkDemandState(demand, area: area, environment: environment,
                    tensionScale: tensionScale, thicknessScale: thicknessScale)
            }
            if let geometry, area <= geometry.strictUpperArea {
                return try reference.evaluateTrial(geometry, area: area, environment: environment,
                    tensionScale: tensionScale, thicknessScale: thicknessScale)
            }
            return nil
        }
        guard n > 0, let free = try state(limit.hi) else { return nil }
        // Gas the free membrane holds at the limit (upper bound): (Pambient + Plaw)(V - displaced)/RT.
        let held = displacedVolume == 0 ? free.stock.hi
            : (environment.pressure + free.pressure.hi) * (free.volume.hi - displacedVolume) / environment.rt
        guard held.isFinite, n > held else { return nil }
        let root = BodyGasReference.Root(lower: limit.lo, upper: limit.hi, iterations: 0)
        let scalar = try BodyReferenceScalarBridge.areaRepresentative(root, authoredMaximumArea: limit)
        guard let atLimit = try state(scalar.area) else { return nil }
        let pressure = try BodyReferenceScalarBridge.limitPressureRepresentative(reference: reference, actualMoles: n,
            area: scalar, membranePressureAtRepresentative: atLimit.pressure, displacedVolume: displacedVolume,
            environment: environment)
        let coordinate = try dryCoordinate(reference: reference, bracket: root, area: scalar.area)
        let receipt: SelectedDryDemandConflictReceipt?
        if let actual = receiptBulk {
            let enclosed = try reference.encloseBulkDemand(actual, area: BodyInterval(lo: root.lower, hi: root.upper),
                environment: environment, tensionScale: tensionScale, thicknessScale: thicknessScale)
            receipt = SelectedDryDemandConflictReceipt(domainVersion: actual.domainVersion, capDiagnostics: enclosed.capDiagnostics)
        } else { receipt = nil }
        return SelectedDryTarget(area: scalar.area, pressure: pressure.gaugePressure, bodyLambda: atLimit.bodyLambda.midpoint,
            shapeCoordinate: coordinate.0, bracket: root, shapeAreaError: coordinate.1, demandConflictReceipt: receipt)
    }
    /// The wet cavity whose shared wet target (`resolveSharedWetTarget`) `resolveSelectedDryTarget` resolves for the gas
    /// stock `n`: a wet cavity holding gas or water. An explicitly completed empty exchange (no gas, no water) reuses
    /// the existing dry zero-stock target, retaining the wet ledger and its history. The wet target holds its own
    /// volume and admits no frozen area, so rigid mode does not freeze such a region (`SoftBalloon.updateWorldFreeze`).
    func sharedWetTargetCavity(moles n: Double) -> SelectedWetCavity? {
        guard let wet=selectedWetCavity, n != 0 || wet.stock.volume.value != 0 else { return nil }
        return wet
    }
    func resolveSelectedDryTarget(points: [Vector2], moles n: Double, env: GasEnvironment, tensionScale: Double,
                                  publishTarget: Bool = true) throws -> SelectedDryTarget {
        if let wet=sharedWetTargetCavity(moles:n) {
            let target=try resolveSharedWetTarget(wet:wet,points:points,moles:n,env:env,tensionScale:tensionScale)
            if publishTarget { selectedDryTarget=target;lastValidatedDryDisplayShapeCoordinate=target.shapeCoordinate }
            return target
        }

        var geometry=selectedDryGeometry, bulk=selectedDryBulkDemand
        // Preserve inherited measurement side effects even if a later guard throws.
        defer { selectedDryGeometry=geometry; selectedDryBulkDemand=bulk }
        var result=try evaluateDryTarget(points:points,moles:n,env:env,tensionScale:tensionScale,
            fixedArea:frozenArea,geometry:&geometry,bulk:&bulk,measurementPoints:selectedDryGeometryPoints,
            provisional:selectedDryGeometryProvisional)
        if frozenArea == nil, let release = frozenRelease {
            result = try releasedDryTarget(result, release: release, moles: n, env: env)
        }
        if publishTarget { selectedDryTarget=result;lastValidatedDryDisplayShapeCoordinate=result.shapeCoordinate }
        return result
    }
    /// Leaving rigid mode (Q21, Q4): the frozen area returns to the gas equilibrium
    /// over the settings transition time (Q20) instead of in one frame. No gas is
    /// added or removed: the target area moves linearly in time from the frozen value
    /// to the equilibrium `free` of the actual stock, and the pressure is that stock's
    /// EOS pressure at the current target area, as in rigid mode. The shape follows
    /// the authored path at that area; the bulk strain scales with it.
    private func releasedDryTarget(_ free: SelectedDryTarget, release: FrozenRelease, moles n: Double,
                                   env: GasEnvironment) throws -> SelectedDryTarget {
        guard let binding = selectedDryBinding, release.duration > 0 else { return free }
        let f = min(max(release.elapsed / release.duration, 0), 1)
        guard f < 1 else { return free }
        let reference = binding.evaluator
        var area = release.from + (free.area - release.from) * f
        // Empty-end profile (BS_KNOBS emptyease, `EmptyEndProfile`): the same visible
        // coordinate as the gas ramps, on the stock fraction this area holds at low
        // pressure (V ∝ ((A - A_deflated) / (A_normal - A_deflated))^1.5, `volume(area:)`),
        // so a release towards the empty shape slows into it instead of stopping at speed.
        let ad = reference.deflatedArea.midpoint, span = reference.normalArea.midpoint - ad
        if GasNetwork.emptyEndProfileMode > 0, span > 0, release.from >= ad, free.area >= ad {
            func fraction(_ a: Double) -> Double { let x = (a - ad) / span; return x * x.squareRoot() }
            let x0 = fraction(release.from), x1 = fraction(free.area)
            if let p = EmptyEndProfile(start: x0, delta: x1 - x0, knee: 1, mode: GasNetwork.emptyEndProfileMode) {
                let x = max(x0 + (x1 - x0) * (1 - p.remaining(f, delta: x1 - x0)), 0)
                let eased = ad + span * Foundation.pow(x, 2.0 / 3.0)
                if eased.isFinite { area = eased }
            }
        }
        guard area.isFinite, area > 0, free.area > 0 else { throw SelectedDryReferenceFailure.unavailableEOS }
        // A frozen area below the deflated anchor (a squeezed empty body) names the
        // deflated shape; the goal is scaled to the target area by its owner.
        let shapeArea = max(area, reference.deflatedArea.hi)
        let coordinate = try dryCoordinate(reference: reference,
            bracket: BodyGasReference.Root(lower: shapeArea, upper: shapeArea, iterations: 0), area: shapeArea)
        let pressure: Double
        if n == 0 { pressure = 0 }
        else {
            let capacity = try reference.volume(area: BodyInterval(area)).midpoint - pressureDepthDisplacedVolume
            guard capacity > 0 else { throw SelectedDryReferenceFailure.unavailableEOS }
            pressure = n*env.rt/capacity-env.pressure
            guard pressure.isFinite else { throw SelectedDryReferenceFailure.unavailableEOS }
        }
        return SelectedDryTarget(area: area, pressure: pressure, bodyLambda: free.bodyLambda * (area / free.area).squareRoot(),
            shapeCoordinate: coordinate.0, bracket: BodyGasReference.Root(lower: area, upper: area, iterations: 0),
            shapeAreaError: coordinate.1, demandConflictReceipt: nil)
    }
    func evaluateDryTarget(points: [Vector2], moles n: Double, env: GasEnvironment, tensionScale: Double,
                                  fixedArea: Double?, geometry: inout BodyGasReference.TrialSnapshot?,
                                  bulk: inout BodyGasReference.BulkDemandSnapshot?,
                                  measurementPoints: [Vector2], provisional: Bool) throws -> SelectedDryTarget {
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
            } else if fixedArea != nil {
                geometry = try reference.prepareRigidTrial(points:p,provisional:provisional)
            } else {
                geometry = try provisional
                    ? reference.prepareProvisionalTrial(points:p) : reference.prepareTrial(points:p)
            }
        }
        if pressureDepthDisplacedVolume != 0, fixedArea == nil, n > 0 {
            // The existing authored material law remains the recovery law. Only its
            // gas capacity includes the same-step imposed height displacement.
            let demand = try reference.prepareAuthoredNormalBulkDemand()
            if let limited = try limitTarget(reference: reference, moles: n, environment: environment,
                    tensionScale: tensionScale, demand: demand, geometry: nil, receiptBulk: bulk,
                    displacedVolume: pressureDepthDisplacedVolume) {
                return limited
            }
            let solved = try PressureDepthReference.resolve(reference: reference, demand: demand,
                moles: n, environment: environment, tensionScale: tensionScale,
                thicknessScale: thicknessScale, displacedVolume: pressureDepthDisplacedVolume)
            let root = BodyGasReference.Root(lower: solved.lowerArea, upper: solved.upperArea,
                                             iterations: solved.iterations)
            let state = try reference.evaluateBulkDemand(demand, area: solved.area,
                environment: environment, tensionScale: tensionScale, thicknessScale: thicknessScale).state
            let coordinate = try dryCoordinate(reference: reference, bracket: root, area: solved.area)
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
        if let frozen = fixedArea {
            // Preserve explicit rigid area/EOS behavior; this is not a membrane root.
            guard frozen.isFinite, frozen > 0 else { throw SelectedDryReferenceFailure.unavailableEOS }
            // The trial snapshot inside its domain; otherwise (above it, or no domain) the pose's bulk demand.
            let (fixed, state) = try reference.rigidState(frozen:frozen,trial:geometry,bulk:bulk,
                points:points.map { BodyGasReference.Point(x:$0.x,y:$0.y) },environment:environment,
                tensionScale:tensionScale,thicknessScale:thicknessScale)
            let root = BodyGasReference.Root(lower:fixed,upper:fixed,iterations:0)
            let coordinate = try dryCoordinate(reference:reference,bracket:root,area:fixed)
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
            if let limited = try limitTarget(reference: reference, moles: n, environment: environment,
                    tensionScale: tensionScale, demand: recoveryBulk, geometry: geometry, receiptBulk: bulk) {
                return limited
            }
            var tolerance = reference.maximumArea.lo*0x1p-34
            var refinementsRemaining = 12 // aggregate inverse work is bounded
            while true {
                guard refinementsRemaining > 0 else { throw BodyReferenceError.refused("equilibrium refinement budget exhausted") }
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
                    let coordinate = try dryCoordinate(reference:reference,bracket:root,area:scalar.area)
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
            return cached.target
        }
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
        let pressure:Double
        if n == 0 {
            // Water alone holds its own volume at this area; its pressure is the
            // membrane's (the n -> 0 limit of n*RT/V - p_env on the same root).
            pressure=state.pressure.midpoint
            guard pressure.isFinite else {throw SelectedDryReferenceFailure.unavailableEOS}
        } else {
            guard volume>0 else {throw SelectedDryReferenceFailure.unavailableEOS}
            pressure=n*env.rt/volume-env.pressure
        }
        let coordinate=try dryCoordinate(reference:ref,bracket:root,area:scalar.area)
        let result=SelectedDryTarget(area:scalar.area,pressure:pressure,bodyLambda:state.bodyLambda.midpoint,
            shapeCoordinate:coordinate.0,bracket:root,shapeAreaError:coordinate.1,demandConflictReceipt:nil)
        wet.resolvedMaterialDemand=(demandKey,result)
        return result
    }
}
