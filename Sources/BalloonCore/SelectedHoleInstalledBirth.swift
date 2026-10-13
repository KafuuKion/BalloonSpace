#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
import Foundation
struct SelectedHoleTerminalFinalizationWitness {
    let owner:ObjectIdentifier
    let mechanics:SelectedTerminalMechanicalIdentity
    let restBits:[UInt64]
    fileprivate init(owner:SoftBalloon) throws {
        guard owner.regions.count==2,let nozzle=owner.nozzle else {throw DryBodyReferenceBindingFailure.invalidInstallation}
        self.owner=ObjectIdentifier(owner);mechanics = .capture(region:owner.regions[1],nozzle:nozzle)
        restBits=owner.restEdgeLengths.map{$0.bitPattern}
    }
}
extension SelectedHoleBirthPreparation {
    /// Staged, unpublished construction only. No world registration or provenance seal.
    /// On any error discard the entire pair; failure is not transactional publication.
    func makeInstalledUnpublishedBirth() throws -> (SoftBalloon,GasNetwork) {
        let c=geometry.content,regions=try makeUnpublishedRegions(),nozzle=try makeUnpublishedNozzle()
        let body=SoftBalloon(positions:c.frames.standard,regions:regions,law:.calibrated,nozzle:nozzle,loops:c.loops.map{$0.count},initialProvenance:.unsealedMaterialBirth)
        try body.beginExplicitRebuild(reason:"selected_hole_unpublished_birth")
        try body.setKeyframeSet(KeyframeSet(deflated:c.frames.deflated,standard:c.frames.standard,max:c.frames.max,areaTables:c.areaTables.map{$0.values}))
        let gas=try GasNetwork.makeAfterReferenceInstallation(balloon:body,initialSpecies:.air,initialFill:1,
            prepareAfterInventory:{ b,g in
                // No geometry goal composition or live solver work in this staged seam.
                try b.checkSelectedGasReference();try g.checkSelectedDryAdmission()
                _=try self.validateActualFinalBoundary(b.positions)
            },installReference:{ b in
                let witness=try SelectedHoleTerminalFinalizationWitness(owner:b)
                try b.installSelectedHoleMaterial(self,terminalWitness:witness)
                try b.installSelectedDryGasReference()
                guard let reference=b.regions[0].selectedDryBinding?.evaluator else {throw DryBodyReferenceBindingFailure.invalidInstallation}
                return GasNetwork.ConstructionStocks(standard:[try BodyReferenceScalarBridge.inventorySeed(reference:reference,endpoint:.normal).moles,0],maximum:[try BodyReferenceScalarBridge.inventorySeed(reference:reference,endpoint:.maximum).moles,0])
            })
        return (body,gas)
    }
}
#endif
#endif
