#if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
import Foundation
import BalloonCore

/// Explicit diagnostic entry point after composition. No production callers,
/// store access, backend activation, settings normalization or archive migration.
enum NC7SelectedColdCompatibility {
    struct Checked {
        let archive: WorldPersistence.SavedWorld?
        let settings: AppSettings
        let selection: NC7OrdinaryWorldConstruction.Selection
        let compatibilitySHA256: String
        let route: NC7OrdinaryGasRouteState.Startup
        fileprivate init(archive: WorldPersistence.SavedWorld?, settings: AppSettings,
            selection: NC7OrdinaryWorldConstruction.Selection, compatibilitySHA256: String,
            route: NC7OrdinaryGasRouteState.Startup) {
            self.archive = archive; self.settings = settings; self.selection = selection
            self.compatibilitySHA256 = compatibilitySHA256; self.route = route
        }
    }

    /// nil means a genuinely absent checkpoint. Corrupt bytes never mean fresh.
    /// This reuses exact decoration UUID/configuration resolution against settings
    /// without reading pattern files. Native integration retains reference preflight.
    static func check(envelope: Data?, settings: AppSettings, resources: URL) throws -> Checked {
        try NC7OrdinaryGasProductFactory.validateCompilation()
        try NC7StableValidation.demand(NC7OrdinaryGasProductFactory.compiled,
            "Cold compatibility requires the exact enabled ordinary selected gas profile")
        try NC7StableValidation.settings(settings)
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: resources)
        try NC7OrdinaryGasProductFactory.validateSelection(selection)
        let (identity, bindings) = try NC7StableCheckpoint.makeContract(resources: resources,
            assets: selection.familyAssets)
        let archive: WorldPersistence.SavedWorld?
        if let bytes = envelope {
            let raw = try NC7ColdCompatibilityEnvelope.worldPayload(bytes, expectedIdentity: identity)
            try NC7StableValidation.payload("world", raw, bindings: bindings)
            let decoded = try NC7StableValidation.decode(raw, as: NC7WorldPayload.self)
            try NC7ColdCompatibilityEnvelope.requireOrdinaryFamilies(decoded.world.balloons.map(\.shape))
            archive = try NC7StableCheckpoint.resolveDecorations(decoded, settings: settings)
        } else {
            archive = nil
        }
        let route = try NC7OrdinaryGasProductFactory.startup(archive, settings: settings, selection: selection)
        return Checked(archive: archive, settings: settings, selection: selection,
            compatibilitySHA256: try CandidateDigest.canonical(identity), route: route)
    }

    /// Fresh empty construction still uses the existing product factory/policies.
    static func makeFresh(_ checked: Checked, rng: RandomSource, producerJoined: Bool) throws -> PhysicsWorld {
        try NC7StableValidation.demand(producerJoined, "Fresh cold diagnostic requires a joined producer")
        try NC7StableValidation.demand(checked.archive == nil && checked.route == .freshSelected,
            "A checkpoint cannot be silently treated as a fresh world")
        return try NC7OrdinaryGasProductFactory.makeFresh(
            settings: NC7AppliedSettings(settings: checked.settings).physics,
            rng: rng, selection: checked.selection)
    }

    static func prepare(_ checked: Checked, obstacles: ObstacleSnapshot, rng: RandomSource,
                        producerJoined: Bool) throws -> SelectedDryAppReplacement.Prepared {
        guard let archive = checked.archive, checked.route == .restoreSelected else {
            throw NC7StorageFailure(operation: "cold-compatibility", reason: "No checked selected v3 archive")
        }
        return try SelectedDryAppReplacement.prepare(archive: archive, settings: checked.settings,
            selection: checked.selection, obstacles: obstacles, rng: rng, producerJoined: producerJoined,
            emptyPolicy: NC7OrdinaryGasProductFactory.emptyPolicy,
            onsetPolicy: NC7OrdinaryGasProductFactory.onsetPolicy)
    }

    /// Caller owns the same App publication lock through prepare/retain/install.
    /// Retention is explicit; all failure paths use the existing install gate.
    static func perform(_ checked: Checked, expected: SelectedDryAppInstallGate.Context,
        current: () -> SelectedDryAppInstallGate.Context, rng: RandomSource,
        retain: (SelectedDryAppReplacement.Prepared) throws -> Bool,
        install: (SelectedDryAppReplacement.Prepared) -> Void) throws {
        try NC7StableValidation.demand(expected.settings == checked.settings,
            "Cold compatibility settings changed before preparation")
        try SelectedDryAppInstallGate.perform(expected: expected, current: current, prepare: {
            try prepare(checked, obstacles: expected.obstacles, rng: rng, producerJoined: expected.producerJoined)
        }, validateCandidate: { candidate in
            let snapshot = candidate.core.snapshot
            let physics = NC7AppliedSettings(settings: checked.settings).physics
            try NC7StableValidation.demand(candidate.admission.canCommit
                && candidate.admission.terminalFailure == nil
                && candidate.settings == checked.settings
                && candidate.core.world.ordinaryWorldEpoch != expected.epoch
                && snapshot.ordinaryWorldEpoch == candidate.core.world.ordinaryWorldEpoch
                && candidate.core.world.settings == physics
                && !candidate.core.world.hasPendingBirths
                && candidate.core.world.firstProvenanceFrameFailure == nil
                && candidate.archive.version == SelectedDryAppBridge.version
                && SelectedDryAppBridge.settingsMatch(snapshot, physics: physics),
                "Cold compatibility candidate is not fully admitted")
        }, retain: retain, install: install)
    }
}
#endif
