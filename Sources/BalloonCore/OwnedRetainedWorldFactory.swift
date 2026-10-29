#if BALLOON_DONUT_PRODUCT_PREPARATION && !BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
import Foundation

extension PhysicsWorld {
    /// Source-preparation entry for the existing retained-body owned policy.
    /// Asset registration, approved birth preparation, neck/material commands and
    /// command preflight remain on their existing paths. No settings are replaced.
    public static func makeRetainedOwned(settings: PhysicsSettings, rng: RandomSource,
        ownedDryCyclePolicy: OwnedDryCyclePolicy = .positiveStockOnly,
        ownedDryBirthInventory: OwnedDryBirthInventory = .standard,
        birthMaterialPolicies: [BalloonShape: OrdinaryBirthMaterialPolicy] = [:],
        selectedDryReferenceBirths: Bool = false,
        selectedEmptyExperimentPolicy: SelectedDryEmptyExperimentPolicy = .current,
        selectedPresetInflationExperimentPolicy: SelectedDryPresetInflationExperimentPolicy = .current
    ) -> PhysicsWorld {
        PhysicsWorld(settings: settings, rng: rng, runtimeBackend: .ownedProduction,
            ownedDryCyclePolicy: ownedDryCyclePolicy, ownedDryBirthInventory: ownedDryBirthInventory,
            birthMaterialPolicies: birthMaterialPolicies, selectedDryReferenceBirths: selectedDryReferenceBirths,
            selectedEmptyExperimentPolicy: selectedEmptyExperimentPolicy,
            selectedPresetInflationExperimentPolicy: selectedPresetInflationExperimentPolicy,
            gasGeometryPolicy: .dryRetainedBodyScalarV1)
    }
}
#endif
