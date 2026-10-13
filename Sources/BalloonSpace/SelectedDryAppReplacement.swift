#if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
import Foundation
import BalloonCore

/// All work is confined to an unexposed replacement. The live App installs the
/// returned value under its lock only after joining the previous producer.
/// No call here reads/writes a checkpoint, changes settings, or selects a backend.
enum SelectedDryAppReplacement {
    #if BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE
    static var lifecycleConnectionPreflightInjection = false
    #endif
    struct Prepared {
        let core: SelectedDryColdRestoration
        let settings: AppSettings
        let archive: WorldPersistence.SavedWorld
        let admission: NC7RestoreAdmission
        let nextGas: GasSpecies
    }
    static func prepare(archive: WorldPersistence.SavedWorld, settings: AppSettings,
                        selection: NC7OrdinaryWorldConstruction.Selection,
                        obstacles: ObstacleSnapshot, rng: RandomSource,
                        producerJoined: Bool,
                        emptyPolicy: SelectedDryEmptyExperimentPolicy,
                        onsetPolicy: SelectedDryPresetInflationExperimentPolicy) throws -> Prepared {
        // Joining is required before constructing another World because legacy
        // gas-registry caches are process-global, even in this fixed gas profile.
        try NC7StableValidation.demand(producerJoined, "Selected replacement requires a joined producer")
        if NC7OrdinaryGasProductFactory.compiled {
            _ = try NC7OrdinaryGasProductFactory.startup(archive, settings: settings, selection: selection)
            try NC7StableValidation.demand(emptyPolicy == NC7OrdinaryGasProductFactory.emptyPolicy
                && onsetPolicy == NC7OrdinaryGasProductFactory.onsetPolicy,
                "Ordinary gas restore/fresh policy mismatch")
        }
        try NC7StableValidation.settings(settings)
        try NC7StableValidation.world(archive)
        try NC7StableValidation.demand(archive.version == SelectedDryAppBridge.version
            && archive.balloons.count <= settings.maxBalloonCount, "Selected replacement version/capacity")
        let promise = try WorldPersistence.StartupConnectionPromise(archive: archive, windows: obstacles.windows)
        let rows = try archive.balloons.map { body -> SelectedDryColdRestoreBody in
            try SelectedDryAppBridge.validate(body)
            guard let data = body.selectedDryColdPayloadJSON,
                  let shape = BalloonShape(rawValue: body.shape), let layer = BalloonLayer(rawValue: body.layer) else {
                throw NC7StorageFailure(operation: "selected-restore", reason: "Missing selected metadata")
            }
            return SelectedDryColdRestoreBody(payload: try SelectedDryColdPayload.decode(data),
                shape: shape, color: body.color, decor: body.decor ?? .none,
                position: Vector2(x: body.x, y: body.y), layer: layer,
                layerIsExplicit: body.layerIsExplicit ?? false, retreatDisabled: body.retreatDisabled ?? false)
        }
        var assets: [BalloonShape: BalloonMeshAsset] = [:]
        for asset in selection.familyAssets {
            guard let shape = BalloonShape(rawValue: asset.shape), assets[shape] == nil else {
                throw NC7StorageFailure(operation: "selected-restore", reason: "Duplicate/unknown selected resource")
            }
            assets[shape] = asset
        }
        guard let next = archive.nextGasSpeciesID.flatMap({ GasSpecies(rawValue: $0) }) else {
            throw NC7StorageFailure(operation: "selected-restore", reason: "Missing next gas")
        }
        let physics = NC7AppliedSettings(settings: settings).physics
        let result = try PhysicsWorld.makeSelectedDryColdRestoration(settings: physics, rng: rng,
            assets: assets, policies: selection.policies, bodies: rows, nextGas: next, obstacles: obstacles,
            emptyPolicy: emptyPolicy, onsetPolicy: onsetPolicy, expectedConnectionCount: promise.expectedCount, placementPolicy: .startup,
            connections: { ids in
                var commands = try promise.bind(orderedBirthIDs: ids, windows: obstacles.windows)
                #if BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE
                if lifecycleConnectionPreflightInjection, !commands.isEmpty, let first = ids.first {
                    commands[commands.count - 1] = .connect(idA: first, idB: first + 1000)
                }
                #endif
                return commands
            })

        // Reuse the actual ordinary batch/connection causal admission. No count-
        // only shortcut and no synthetic owner certificate is substituted.
        var admission = NC7RestoreAdmission()
        admission.begin(count: rows.count, connections: promise.expectedCount > 0,
            epoch: result.world.ordinaryWorldEpoch, publication: 0)
        admission.submitted(.init(commands: [], batch: result.birthBatch), revision: result.birthBatch.revision,
            epoch: result.world.ordinaryWorldEpoch, publication: 0)
        if !result.connectionCommands.isEmpty {
            admission.connectionsQueued(after: result.birthSnapshot.ordinaryPublication,
                revision: 2, commands: result.connectionCommands)
        }
        admission.observe(result.snapshot, deferred: false, births: result.world.hasPendingBirths,
            queuedCommands: false, pendingConnections: false, windows: obstacles.windows)
        try NC7StableValidation.demand(admission.canCommit && admission.terminalFailure == nil
            && SelectedDryAppBridge.settingsMatch(result.snapshot, physics: physics),
            "Selected replacement is not fully admitted")
        let captured = try WorldPersistence.savedForOrdinaryCapture(from: result.snapshot, windows: obstacles.windows)
        return Prepared(core: result, settings: settings, archive: captured, admission: admission, nextGas: next)
    }

    /// A single nonthrowing install callback runs only after prepare has returned
    /// a completely admitted replacement. Caller owns the App publication lock
    /// and must compare its joined context/settings again before assigning state.
    static func transaction(prepare: () throws -> Prepared, install: (Prepared) -> Void) rethrows {
        let replacement = try prepare()
        install(replacement)
    }
}
#endif
