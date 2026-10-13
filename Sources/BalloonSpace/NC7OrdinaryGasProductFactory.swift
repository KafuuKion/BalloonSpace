import Foundation
import BalloonCore

/// Independent DAILY product route. The package profile defaults off.
/// Full native, interaction and seven-family shipping gates remain pending.
enum NC7OrdinaryGasProductFactory {
    #if BALLOONSPACE_ORDINARY_GAS_PRODUCT_ROUTING
    static let requested = true
    #else
    static let requested = false
    #endif
    #if BALLOON_GAS_PRODUCT_PROFILE && BALLOONSPACE_ORDINARY_GAS_PRODUCT_ROUTING && BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_NC7_ORDINARY_FAMILY_EXTENSION && BALLOON_NC7_ORDINARY_APP_CANDIDATE && BALLOON_NC7_LEGACY_GEOMETRY_BACKPORT && BALLOONSPACE_LEGACY_RELEASE && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOONSPACE_SELECTED_DRY_APP_COLD_RESTORE && !BALLOON_ORDINARY_LIQUID_DIAGNOSTIC && !BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE && !BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
    static let compiled = true
    #else
    static let compiled = false
    #endif
    #if BALLOON_GAS_PRODUCT_PROFILE && (!( BALLOON_NC7_ORDINARY_FAMILY_EXTENSION && BALLOON_NC7_ORDINARY_APP_CANDIDATE && BALLOON_NC7_LEGACY_GEOMETRY_BACKPORT && BALLOONSPACE_LEGACY_RELEASE && BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_GAS_PRODUCT_PROFILE && BALLOONSPACE_SELECTED_DRY_APP_COLD_RESTORE && BALLOONSPACE_ORDINARY_GAS_PRODUCT_ROUTING ) || (DEBUG || BALLOON_ORDINARY_LIQUID_DIAGNOSTIC || BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE || BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE || BALLOON_DONUT_RUNTIME_CANDIDATE || BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT || BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT || BALLOON_SELECTED_HOLE_UNPUBLISHED_DYNAMICS_PROBE || BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC || BALLOON_SELECTED_HOLE_RENDER_TRANSPORT_TESTS || BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT || BALLOON_SELECTED_HOLE_FINAL_CONSUMER_TESTS || BALLOON_SELECTED_HOLE_GENERATED_SLOT_PROJECTION_EXPERIMENT || BALLOON_SELECTED_HOLE_SIGNED_PREDICTOR || SELECTED_OWNER_REFINER_75M_EXPERIMENT || SELECTED_OWNER_REFINER_150M_EXPERIMENT || BALLOON_HOLE_V5_LEAF_EXPERIMENT || BALLOON_DONUT_RUNTIME_ROW_PARITY || WORLD_SMALL_QP_192_FALLBACK_EXPERIMENT || BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK || BALLOON_SELECTED_HOLE_MIXED_PHYSICAL_SMOOTHING_RAW_FALLBACK || BALLOON_HOLE_COUPLED_INPUT_CAPTURE || BALLOON_NC7_STABLE_ADAPTER_FIXTURE || HOLE_ADMISSION_LEAF || HOLE_CONTACT_LEAF || HOLE_V2_LEAF || HOLE_V5_LEAF || BALLOON_PRODUCT_LOCAL_FILL))
    #error("DAILY gas product requires the complete Release App profile; fixture/hole capabilities are refused")
    #endif
    static func validateCompilation() throws {
        #if BALLOON_GAS_PRODUCT_PROFILE
        guard NC7GasProductCapabilities.compiled,
              NC7GasProductCapabilities.profileIdentifier == NC7StableBuildIdentity.profileIdentifier,
              NC7GasProductCapabilities.sourceIdentity == NC7StableBuildIdentity.sourceIdentity,
              !NC7GasProductCapabilities.liveHoleOwners,
              !NC7GasProductCapabilities.generatedSlotProjection else {
            throw NC7OrdinaryAppCandidate.Failure("Mixed Core/App gas product identity or unsupported owner capability")
        }
        #endif
        guard !requested || compiled else {
            throw NC7OrdinaryAppCandidate.Failure("Ordinary gas routing requires the exact DAILY selected gas profile; no partial or fixture activation")
        }
    }

    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    static let emptyPolicy: SelectedDryEmptyExperimentPolicy = .completionInstantaneous
    static let onsetPolicy: SelectedDryPresetInflationExperimentPolicy = .quinticCompensatedFromEmpty

    /// Recipes can only be created by the existing strict resource/hash adapter.
    /// Compare every registered value to its recipe; a shape label is insufficient.
    static func validateSelection(_ selection: NC7OrdinaryWorldConstruction.Selection) throws {
        try validateCompilation()
        let names = selection.familyAssets.map(\.shape)
        try NC7StableValidation.demand(names.count == NC7OrdinaryGasRouteState.families.count
            && Set(names) == NC7OrdinaryGasRouteState.families
            && Set(selection.policies.keys.map(\.rawValue)) == NC7OrdinaryGasRouteState.families,
            "Ordinary gas route requires exactly five authenticated recipes")
        for asset in selection.familyAssets {
            guard let shape = BalloonShape(rawValue: asset.shape),
                  case let .authenticatedLocalNeck(recipe)? = selection.policies[shape],
                  recipe.sourceBoundAsset == asset,
                  recipe.archiveIdentity.family == asset.shape else {
                throw NC7StorageFailure(operation: "ordinary-gas-route", reason: "Resource/recipe binding mismatch")
            }
        }
    }
    static func startup(_ archive: WorldPersistence.SavedWorld?, settings: AppSettings,
                        selection: NC7OrdinaryWorldConstruction.Selection) throws -> NC7OrdinaryGasRouteState.Startup {
        try validateCompilation()
        guard compiled else { return .unchanged }
        try NC7StableValidation.settings(settings)
        try validateSelection(selection)
        let route = try NC7OrdinaryGasRouteState.startup(enabled: true, archiveVersion: archive?.version,
            selectedVersion: SelectedDryAppBridge.version, archiveFamilies: archive?.balloons.map(\.shape) ?? [])
        if let archive {
            // Full canonical payload/envelope, policy, inventory and connection
            // checks remain with the existing checkpoint/Core restoration path.
            try NC7StableValidation.demand(try SelectedDryAppInstallGate.routesSelected(archive),
                "Ordinary gas restore requires the accepted selected route")
            try NC7StableValidation.demand(archive.balloons.count <= settings.maxBalloonCount,
                "Ordinary gas restore capacity")
        }
        return route
    }
    static func makeFresh(settings: PhysicsSettings, rng: RandomSource,
                          selection: NC7OrdinaryWorldConstruction.Selection) throws -> PhysicsWorld {
        try validateCompilation()
        try NC7StableValidation.demand(compiled, "Ordinary gas routing is disabled")
        try validateSelection(selection)
        return PhysicsWorld(settings: settings, rng: rng, birthMaterialPolicies: selection.policies,
            selectedDryReferenceBirths: true, selectedEmptyExperimentPolicy: emptyPolicy,
            selectedPresetInflationExperimentPolicy: onsetPolicy)
    }
    static func validateCommands(_ commands: [WorldCommand], selection: NC7OrdinaryWorldConstruction.Selection) throws {
        guard compiled else { return }
        for command in commands {
            switch command {
            case let .addBalloon(shape, _, _, _), let .positionedBirth(shape, _, _, _):
                try NC7OrdinaryGasRouteState.admitFamily(shape.rawValue)
            case .restoreBalloon:
                // v3 is only reconstructed by the joined, payload-authenticated
                // replacement. Legacy fill/inventory commands cannot impersonate it.
                throw NC7StorageFailure(operation: "ordinary-gas-command", reason: "Use accepted v3 cold restoration; legacy live remap refused")
            case let .registerMesh(asset):
                try NC7OrdinaryGasRouteState.admitFamily(asset.shape)
                try NC7StableValidation.demand(selection.familyAssets.contains(asset), "Unbound selected registration")
            case let .setNextGas(species), let .setGas(_, species):
                try NC7StableValidation.demand(NC7StableValidation.gasIDs.contains(species.rawValue),
                    "Ordinary product gas species is outside the fixed registry")
            default: break // Existing material and command admission still runs.
            }
        }
    }
    #endif
}
