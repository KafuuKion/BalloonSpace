#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
struct SelectedHoleTerminalFinalizationWitness {
    let owner:ObjectIdentifier
    let mechanics:SelectedTerminalMechanicalIdentity
    let restBits:[UInt64]
    fileprivate init(owner:SoftBalloon) throws {
        self.owner=ObjectIdentifier(owner);mechanics = try owner.captureSelectedTerminalMechanicalIdentity()
        restBits=owner.restEdgeLengths.map{$0.bitPattern}
    }
}
extension SelectedHoleBirthPreparation {
    /// Staged, unpublished construction only. No world registration or provenance seal.
    /// On any error discard the entire pair; failure is not transactional publication.
    func makeInstalledUnpublishedBirth(policyExtensionSourceIdentity:String? = nil, initialSpecies:GasSpecies = .air, conductanceScale:Double = 1, law:LatexLaw = .calibrated, runtimeBackend:RuntimeBackend = .reference, gasGeometryPolicy:OwnedGasGeometryPolicy = .legacyEmbeddedPartitions, dryCyclePolicy:OwnedDryCyclePolicy = .positiveStockOnly, birthInventory:OwnedDryBirthInventory = .standard) throws -> (SoftBalloon,GasNetwork) {
        guard gasGeometryPolicy == .legacyEmbeddedPartitions || runtimeBackend == .ownedProduction else { throw DryBodyReferenceBindingFailure.invalidInstallation }
        guard law.admittedMaterialParameters, law == materialLaw, !initialSpecies.isLiquid, conductanceScale.isFinite, conductanceScale >= 0 else { throw DryBodyReferenceBindingFailure.invalidInstallation }
        if let identity=policyExtensionSourceIdentity {
            #if BALLOON_SELECTED_HOLE_C1_POLICY_FIXTURE
            guard identity==SelectedHoleRenderBuildIdentity.sourceIdentity else {throw DryBodyReferenceBindingFailure.invalidInstallation}
            #else
            throw DryBodyReferenceBindingFailure.invalidInstallation
            #endif
        }
        guard birthInventory == .standard || (runtimeBackend == .ownedProduction && dryCyclePolicy.allowsEmpty),
              runtimeBackend == .ownedProduction || dryCyclePolicy == .positiveStockOnly else {
            throw OwnedRuntimeFailure.unsupportedTransition("dry_birth_policy")
        }
        let c=geometry.content,regions=try makeUnpublishedRegions(),nozzle=try makeUnpublishedNozzle()
        let body=SoftBalloon(positions:c.frames.standard,regions:regions,law:law,latexMass:latexMass,materialReferenceLambdaStd:referenceLambdaStd,nozzle:nozzle,loops:c.loops.map{$0.count},initialProvenance:.unsealedMaterialBirth,runtimeBackend:runtimeBackend,gasGeometryPolicy:gasGeometryPolicy)
        try body.beginExplicitRebuild(reason:"selected_hole_unpublished_birth")
        if runtimeBackend == .ownedProduction {try body.installOwnedDryCyclePolicy(dryCyclePolicy)}
        try body.setKeyframeSet(KeyframeSet(deflated:c.frames.deflated,standard:c.frames.standard,max:c.frames.max,areaTables:c.areaTables.map{$0.values}))
        let gas=try GasNetwork.makeAfterReferenceInstallation(balloon:body,law:law,conductanceScale:conductanceScale,initialSpecies:initialSpecies,initialFill:birthInventory == .empty ? 0 : 1,
            prepareAfterInventory:{ b,g in
                // No geometry goal composition or live solver work in this staged seam.
                try b.checkSelectedGasReference();try g.checkSelectedDryAdmission()
                if birthInventory == .empty {try b.selectOwnedEmptyBirthPose(c.frames.deflated)}
                _=try self.validateActualFinalBoundary(b.positions)
            },installReference:{ b in
                let witness=try SelectedHoleTerminalFinalizationWitness(owner:b)
                try b.installSelectedHoleMaterial(self,terminalWitness:witness)
                try b.installSelectedDryGasReference()
                // Nil preserves legacy construction, including its untouched
                // policy-installed bits. Explicit bound fixture pair only.
                if policyExtensionSourceIdentity != nil {
                    #if BALLOON_SELECTED_HOLE_C1_POLICY_FIXTURE
                    try b.installSelectedEmptyExperimentPolicy(.completionInstantaneous)
                    try b.installSelectedPresetInflationExperimentPolicy(.quinticCompensatedFromEmpty)
                    #endif
                }
                return try b.selectedConstructionStocks()
            })
        return (body,gas)
    }
}
#endif
#endif
