#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// Public App-side constructor for the existing empty-birth dry-cycle configuration.
/// This only exposes the already-used Core configuration; the step algorithm is unchanged.
extension PhysicsWorld {
    public static func makeDryZeroStockOwned(settings: PhysicsSettings, rng: RandomSource,
        birthMaterialPolicies: [BalloonShape: OrdinaryBirthMaterialPolicy] = [:],
        selectedDryReferenceBirths: Bool = true,
        selectedEmptyExperimentPolicy: SelectedDryEmptyExperimentPolicy = .completionInstantaneous,
        selectedPresetInflationExperimentPolicy: SelectedDryPresetInflationExperimentPolicy = .quinticCompensatedFromEmpty
    ) -> PhysicsWorld {
        PhysicsWorld(settings: settings, rng: rng, runtimeBackend: .ownedProduction,
            ownedDryCyclePolicy: .elasticEmptyV1, ownedDryBirthInventory: .empty,
            birthMaterialPolicies: birthMaterialPolicies,
            selectedDryReferenceBirths: selectedDryReferenceBirths,
            selectedEmptyExperimentPolicy: selectedEmptyExperimentPolicy,
            selectedPresetInflationExperimentPolicy: selectedPresetInflationExperimentPolicy,
            gasGeometryPolicy: .dryZeroStockTerminalScalarV2)
    }
}
#endif
