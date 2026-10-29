#if BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation
import BalloonCore

/// Fresh-only App binding. Runtime capability never enters a command or disk record.
enum OrdinaryFluidAppBridge {
    #if BALLOON_ORDINARY_LIQUID_DIAGNOSTIC
    static let compiled = true
    static let profileIdentity = "diagnostic-water-only;exact-binary64-fluid-v2;fresh-capability;ordered-receipts;no-live-remap/1"
    static let registryIDs = NC7StableValidation.gasIDs.union([Ordinary1xFluidArchive.fixedLiquidSpeciesID])
    #elseif BALLOON_SHARED_WET_REFERENCE_FUTURE
    // This profile uses the owned World's existing opaque checkpoint/ledger,
    // not the unrelated legacy version-2 fluid-startup archive capability.
    static let compiled = false
    static let profileIdentity = "shared-wet-reference;owned-ledger-checkpoint;legacy-fluid-startup-disabled/1"
    static let registryIDs = NC7StableValidation.gasIDs.union([Ordinary1xFluidArchive.fixedLiquidSpeciesID])
    #else
    static let compiled = false
    static let profileIdentity = "gas-only;fluid-refused/1"
    static let registryIDs = NC7StableValidation.gasIDs
    #endif
    static func contentIDs(version: Int) -> Set<String> {
        version == 2 && compiled ? registryIDs : NC7StableValidation.gasIDs
    }
    static func strictEncode(_ archive: Ordinary1xFluidArchive) throws -> Data {
        try archive.validate()
        return try CandidateJSONCodec.encode(NC7StableValidation.json(archive))
    }
    static func strictDecode(_ data: Data) throws -> Ordinary1xFluidArchive {
        let raw = try CandidateJSONCodec.decode(data)
        let value = try NC7StableValidation.decode(raw, as: Ordinary1xFluidArchive.self)
        try value.validate()
        return value
    }
    /// Pure whole-archive preflight; no World, mint, lease or user store is opened.
    static func validateArchive(_ archive: WorldPersistence.SavedWorld, settings: AppSettings,
                                selection: NC7OrdinaryWorldConstruction.Selection) throws {
        try NC7StableValidation.settings(settings)
        try NC7StableValidation.world(archive)
        try NC7StableValidation.demand(archive.balloons.count <= settings.maxBalloonCount,
            "Archive exceeds final constructor capacity")
        guard archive.version == 2 else { return }
        try NC7StableValidation.demand(compiled, "Fluid startup profile is disabled")
        try Ordinary1xFluidArchive.validateRuntimeRegistry()
        let physics = NC7AppliedSettings(settings: settings).physics
        var rampCount = 0
        for body in archive.balloons {
            guard let shape = BalloonShape(rawValue: body.shape),
                  let asset = selection.assets.first(where: { $0.shape == body.shape }),
                  let fluid = body.ordinaryFluidArchive, let scale = body.sizeScale,
                  let multiplier = body.sizeMultiplier, let softness = body.neckSoftnessDefault else {
                throw NC7StorageFailure(operation: "fluid-preflight", reason: "Missing shape, topology or metadata")
            }
            let policy: OrdinaryBirthMaterialPolicy
            if let descriptor = body.ordinaryMaterialArchive {
                #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
                guard case let .authenticatedLocalNeck(recipe)? = selection.policies[shape],
                      descriptor == recipe.archiveIdentity, asset == recipe.sourceBoundAsset else {
                    throw OrdinaryMaterialArchive.Failure.unsupportedIdentity
                }
                try NC7StableValidation.demand((body.neckSoftnessOverride ?? softness) == 50
                    && physics.softness.isFinite && (0...100).contains(physics.softness) && physics.latex.law == .calibrated,
                    "Unsupported local material constructor controls")
                policy = .authenticatedLocalNeck(recipe)
                #else
                throw OrdinaryMaterialArchive.Failure.unsupportedBackend
                #endif
            } else { policy = .ordinary }
            let (_, gas) = try MeshInstantiation.makeBalloon(asset: asset, law: .calibrated,
                conductanceScale: physics.gasFlowConductanceScale, initialSpecies: .air,
                sizeScale: scale, materialPolicy: policy)
            try fluid.validate(regionCount: gas.mixtures.count, actualChambers: gas.chamberIndices)
            try NC7StableValidation.demand(Ordinary1xSizeContract.admits(scale: scale, multiplier: multiplier),
                "Unsupported fluid birth scale")
            for queue in fluid.pendingByRegion {
                try NC7StableValidation.demand(queue.count <= 65_536 - rampCount, "Fluid world ramp limit")
                rampCount += queue.count
            }
        }
    }
    static func mintIfSelected(world: PhysicsWorld, archive: WorldPersistence.SavedWorld?) throws -> Session? {
        guard archive?.version == 2 else { return nil }
        guard compiled else { throw OrdinaryFluidStartupFailure(reason: "fluid_startup_profile_disabled") }
        return Session(capability: try world.makeOrdinaryFluidStartupCapability())
    }
    /// App owns this object under its publication lock, on the physics owner queue.
    final class Session {
        let capability: OrdinaryFluidStartupCapability
        private var birth: (NC7OrdinarySubmission.Prepared, Int)?
        private var connections: ([WorldCommand], UInt64)?
        private var batch: Ordinary1xBirthBatch?
        private var connectionRevision: UInt64?
        private var completionIssued = false
        var isPending: Bool { !completionIssued }
        init(capability: OrdinaryFluidStartupCapability) { self.capability = capability }
        func queueBirth(_ prepared: NC7OrdinarySubmission.Prepared, expectedConnections: Int) {
            precondition(batch == nil && birth == nil && prepared.batch?.purpose == .archive)
            precondition(prepared.commands.count == prepared.batch!.requestedCount + 2)
            birth = (prepared, expectedConnections)
        }
        func queueConnections(_ commands: [WorldCommand], revision: UInt64) {
            precondition(batch != nil && connections == nil && connectionRevision == nil)
            connections = (commands, revision)
        }
        /// Setup drains alone. Birth/connection envelopes cannot inherit a setup prefix.
        func drain(commands: inout [WorldCommand], previous: WorldSnapshot?) -> OrdinaryFluidStartupControl? {
            guard commands.isEmpty else { return nil }
            if let (prepared, count) = birth, let selected = prepared.batch {
                birth = nil; batch = selected; commands = prepared.commands
                return .begin(capability: capability, batch: selected, expectedConnectionCount: count)
            }
            if let (fenced, revision) = connections {
                connections = nil; connectionRevision = revision; commands = fenced
                return .connections(capability: capability, revision: revision)
            }
            if !completionIssued, let snapshot = previous,
               snapshot.ordinaryFluidStartupState == .awaitingCompletion,
               let batch, let receipt = snapshot.ordinaryBirthProgress,
               receipt.batch == batch, receipt.phase == .succeeded,
               receipt.results.count == batch.requestedCount,
               Set(receipt.results.map(\.ordinal)) == Set(0..<batch.requestedCount),
               Set(receipt.results.map(\.id)).count == batch.requestedCount {
                completionIssued = true
                return .complete(capability: capability, birthRevision: batch.revision,
                    orderedBirthIDs: receipt.results.sorted { $0.ordinal < $1.ordinal }.map(\.id),
                    connectionRevision: connectionRevision)
            }
            return nil
        }
    }
}
#endif
