import Foundation
import BalloonCore

/// Independent DAILY product route. The package profile defaults off.
/// Full native, interaction and seven-family shipping gates remain pending.
enum NC7OrdinaryGasProductFactory {
    static let requested = false
    static let compiled = false
    static func validateCompilation() throws {
        guard !requested || compiled else {
            throw NC7OrdinaryAppCandidate.Failure("Ordinary gas routing requires the exact DAILY selected gas profile; no partial or fixture activation")
        }
    }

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
}
