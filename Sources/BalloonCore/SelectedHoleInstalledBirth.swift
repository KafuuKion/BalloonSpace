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
    func makeInstalledUnpublishedBirth(policyExtensionSourceIdentity:String? = nil, initialSpecies:GasSpecies = .air, conductanceScale:Double = 1, law:LatexLaw = .calibrated) throws -> (SoftBalloon,GasNetwork) {
        guard law.admittedMaterialParameters, law == materialLaw, !initialSpecies.isLiquid, conductanceScale.isFinite, conductanceScale >= 0 else { throw DryBodyReferenceBindingFailure.invalidInstallation }
        if let identity=policyExtensionSourceIdentity {
            throw DryBodyReferenceBindingFailure.invalidInstallation
        }
        let c=geometry.content,regions=try makeUnpublishedRegions(),nozzle=try makeUnpublishedNozzle()
        let body=SoftBalloon(positions:c.frames.standard,regions:regions,law:law,latexMass:latexMass,materialReferenceLambdaStd:referenceLambdaStd,nozzle:nozzle,loops:c.loops.map{$0.count},initialProvenance:.unsealedMaterialBirth,runtimeBackend:.reference,gasGeometryPolicy:.legacyEmbeddedPartitions)
        try body.beginExplicitRebuild(reason:"selected_hole_unpublished_birth")
        try body.setKeyframeSet(KeyframeSet(deflated:c.frames.deflated,standard:c.frames.standard,max:c.frames.max,areaTables:c.areaTables.map{$0.values}))
        let gas=try GasNetwork.makeAfterReferenceInstallation(balloon:body,law:law,conductanceScale:conductanceScale,initialSpecies:initialSpecies,initialFill:1,
            prepareAfterInventory:{ b,g in
                // No geometry goal composition or live solver work in this staged seam.
                try b.checkSelectedGasReference();try g.checkSelectedDryAdmission()
                _=try self.validateActualFinalBoundary(b.positions)
            },installReference:{ b in
                let witness=try SelectedHoleTerminalFinalizationWitness(owner:b)
                try b.installSelectedHoleMaterial(self,terminalWitness:witness)
                try b.installSelectedDryGasReference()
                // Nil preserves legacy construction, including its untouched
                // policy-installed bits. Explicit bound fixture pair only.
                if policyExtensionSourceIdentity != nil {
                }
                return try b.selectedConstructionStocks()
            })
        return (body,gas)
    }
}
