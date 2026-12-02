#if BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation
import BalloonCore
import Darwin

enum NC7StableCheckpoint {
    private struct Context {
        let lease: NC7StableLease
        let bindings: [String: NC7BodyBinding]
        let supportName: String
    }
    private static var context: Context?
    private static let policyLock = NSRecursiveLock()
    private static var currentSettings: AppSettings?
    private static var runtimeWorld: NC7WorldPayload?
    // Kept atomically with runtimeWorld; pending mutations never restamp B.
    private static var runtimePublication: OrdinaryReleaseCoordinator.Publication?
    private static var runtimePayloadDigest: String?
    private static var runtimeMutationPending = true
    static var rootURL: URL { required().lease.rootURL }
    static var supportName: String { required().supportName }
    static var lastResult: String { required().lease.lastResult }
    private static func required() -> Context {
        guard let context else { failClosed("Stable storage was not prepared before its first caller") }
        return context
    }
    static func failClosed(_ error: Any) -> Never {
        fputs("NC7 stable storage blocked: \(error)\n", stderr)
        exit(EXIT_FAILURE)
    }
    static func registry() throws {
        let expected = GasSpecies.builtInDefinitions.filter { OrdinaryFluidAppBridge.registryIDs.contains($0.id) }
        try NC7StableValidation.demand(expected.count == OrdinaryFluidAppBridge.registryIDs.count && GasSpecies.registry == expected
            && GasSpecies.molarMassOverride.isEmpty, "Early fixed gas registry changed")
    }
    // Pure contract factory: native adapter tests can use frozen exports resources
    // without opening NSHomeDirectory or any user archive.
    static func makeContract(resources: URL, assets: [BalloonMeshAsset],
                             materialEnabled: Bool = NC7OrdinaryWorldConstruction.materialCompiled) throws -> (CandidateJSON, [String: NC7BodyBinding]) {
        #if BALLOON_ORDINARY_LIQUID_DIAGNOSTIC
        throw NC7StorageFailure(operation: "contract", reason: "Fluid profile is not accepted by this selected candidate")
        #endif
        #if BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE && (!BALLOONSPACE_SELECTED_DRY_APP_COLD_RESTORE || !BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT)
        throw NC7StorageFailure(operation: "contract", reason: "Lifecycle fixture requires the explicit selected material profile")
        #endif
        #if BALLOONSPACE_SELECTED_DRY_APP_COLD_RESTORE && !BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        throw NC7StorageFailure(operation: "contract", reason: "Selected routing cannot claim a material-off identity")
        #endif
        try NC7StableValidation.demand(materialEnabled == NC7OrdinaryWorldConstruction.materialCompiled,
            "Contract cannot override its actual material profile")
        try NC7Ordinary1xDailyEntry.validateResourceSet(at: resources)
        try registry()
        var bindings = [String: NC7BodyBinding]()
        for asset in assets {
            guard let source = asset.sourceSHA256, let recipe = asset.nc7OrdinaryGeometryIdentity else {
                throw NC7StorageFailure(operation: "catalog", reason: "Missing ordinary asset identity")
            }
            try NC7StableValidation.demand(bindings[asset.shape] == nil, "Duplicate catalog family")
            bindings[asset.shape] = NC7BodyBinding(shape: asset.shape, sourceSHA256: source,
                recipe: recipe, render: "ordinary-accepted-boundary-and-disk/1")
        }
        try NC7StableValidation.demand(Set(bindings.keys) == Set(["round", "heart", "bunny", "rabbit-cookie", "notes"]),
                                       "Five-family admission is incomplete")
        for shape in ["donut", "treble"] {
            let relative = "meshes/\(shape).balloonmesh"
            guard let pin = NC7Ordinary1xDailyEntry.pinnedResources.first(where: { $0.path == relative }) else {
                throw NC7StorageFailure(operation: "catalog", reason: "Missing legacy-hole pin")
            }
            let bytes = try Data(contentsOf: resources.appendingPathComponent(relative))
            let asset = try BalloonMeshAsset.load(bytes)
            try NC7StableValidation.demand(asset.shape == shape && bytes.count == pin.bytes
                && CandidateDigest.sha256(bytes) == pin.sha256, "Legacy-hole identity")
            bindings[shape] = NC7BodyBinding(shape: shape, sourceSHA256: pin.sha256,
                recipe: "legacy1x-bundled-balloonmesh/1", render: "legacy1x-body-and-hole/1")
        }
        try NC7OrdinaryGasProductFactory.validateCompilation()
        if NC7OrdinaryGasProductFactory.compiled {
            bindings = bindings.filter { NC7OrdinaryGasRouteState.families.contains($0.key) }
        }
        let law = LatexLaw.calibrated
        let gas = GasSpecies.builtInDefinitions.filter { OrdinaryFluidAppBridge.registryIDs.contains($0.id) }
            .sorted { Array($0.id.utf8).lexicographicallyPrecedes(Array($1.id.utf8)) }
            .map { CandidateJSON.object(["id": .text($0.id), "molarMassBits": .text(CandidateDigest.bits($0.molarMass)), "isLiquid": .bool($0.isLiquid)]) }
        let sourcePins = try CandidateJSONCodec.decode(Data(NC7StableBuildIdentity.sourcePinsJSON.utf8))
        var identity = CandidateJSON.object([
            "schema": .text("ordinary1x-compatibility/1"),
            "archiveSchema": .text("ordinary1x-stable-envelope/2"),
            "compiledBackend": .text(materialEnabled ? (OrdinaryFluidAppBridge.compiled ? "ordinary1x-local-neck-material-diagnostic-water/1" : "ordinary1x-local-neck-material/1") : "ordinary1x-material-off/1"),
            "birthPolicy": .text(materialEnabled ? (OrdinaryFluidAppBridge.compiled ? "authenticated-five-families;per-neck-effective50;calibrated;diagnostic-water-fluid-startup;legacy-holes-ordinary/1" : "authenticated-five-families;per-neck-effective50;calibrated;gas-only;legacy-holes-ordinary/1") : "ordinary-default-empty-material-selection/1"),
            "fluidPolicy": .text(OrdinaryFluidAppBridge.profileIdentity),
            "canonicalization": .text("candidate-typed-json/1;utf8-byte-keys;int64;ieee754-bits"),
            "catalog": .array(try bindings.keys.sorted().map { try NC7StableValidation.json(bindings[$0]!) }),
            "fixedResources": .array(NC7Ordinary1xDailyEntry.pinnedResources.map {
                .object(["path": .text($0.path), "bytes": .integer(Int64($0.bytes)), "sha256": .text($0.sha256)]) }),
            "law": .object(["c1": .text(CandidateDigest.bits(law.c1)), "c2": .text(CandidateDigest.bits(law.c2)),
                "t0": .text(CandidateDigest.bits(law.t0)), "lambdaMax": .text(CandidateDigest.bits(law.lambdaMax)),
                "hardenExponent": .text(CandidateDigest.bits(law.hardenExponent)),
                "nozzleLambdaStd": .text(CandidateDigest.bits(PhysicsWorld.nozzleLambdaStd))]),
            "gasRegistry": .array(gas), "sourcePins": sourcePins,
            "toolchain": try CandidateJSONCodec.decode(Data(NC7StableBuildIdentity.toolchainPinsJSON.utf8)),
            "restorePolicy": .text("strict-seven-shapes;fenced-batch-terminal-and-world-epoch-publication-admission;whole-batch-capacity-and-topology-preflight-before-retirement;actual-request-ID-and-connection-result-receipts;instant-region-species-inventory-and-auto-inlet;captured-next-gas;archive-no-gas-prewarm;positioned-new-birth-next-gas-and-normal-prewarm;derived-birth-scale;multiple-rope-records;reset-original-three-whole-reject;startup-intent-generation-cancellation;released-raw-configuration-only;required-startup-success-before-ready;missing-window-drop/6"),
            "settingsPolicy": .text(OrdinaryFluidAppBridge.compiled ? "schema9;fixed-latex;four-gases-plus-diagnostic-water;no-molar-overrides;no-login;no-migration/1" : "schema9;fixed-latex;four-gases;no-molar-overrides;no-login;no-migration/1"),
            "draftPolicy": .text("source-only-no-catalog-registration/1"),
            "patternPolicy": .text("canonical-png-content-sha;retain-unreferenced-blobs/1"),
            "crossRecordPolicy": .text("reject-cap-below-current-or-pending-world;stable-slot-UUID-and-configuration-version;reject-in-use-overlay-palette-edits;no-migration/2"),
            "leasePolicy": .text("advisory-flock-cooperating-current-UID;held-pending-inode;post-rename-integrity-recheck;known-current-cannot-be-missing;fsync-not-fullfsync;retained-history-unbounded/2"),
            "selectedRestorePolicyVersion": .integer(1),
            "selectedRestorePolicy": .text(SelectedDryAppInstallGate.compiled
                ? "strict-v3;authenticated-five-family-fresh-cold;exact-current-gas-stock;cancel-pending-ramps;completionInstantaneous;quinticCompensatedFromEmpty;ordered-accepted-links;publication-bound-capture;joined-context;initial-retention-before-correlated-install/1"
                : "selected-v3-and-mislabeled-selected-bytes-refused;ordinary-legacy-semantics-retained/1"),
            "selectedRouteEnabled": .bool(SelectedDryAppInstallGate.compiled),
            "executionScope": .text(compiledExecutionScope),
            "mechanicalAcceptance": .bool(false)
        ])
        #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
        if NC7OrdinaryGasProductFactory.compiled {
            guard case .object(var fields) = identity else {
                throw NC7StorageFailure(operation: "contract", reason: "Invalid identity object")
            }
            // Existing namespace base, bundle, executable and schema numbers stay.
            // An enabled profile gets a new digest; old envelopes cannot migrate.
            fields[CandidateText("ordinaryGasProductRoutingEnabled")] = .bool(true)
            fields[CandidateText("birthPolicy")] = .text("authenticated-five-families;selected-dry;gas-only;hole-owner-pending")
            fields[CandidateText("restorePolicy")] = .text("strict-selected-v3-only;no-legacy-upgrade;joined-replacement;publication-bound-capture")
            fields[CandidateText("ordinaryGasEmptyPolicy")] = .text(NC7OrdinaryGasProductFactory.emptyPolicy.rawValue)
            fields[CandidateText("ordinaryGasOnsetPolicy")] = .text(NC7OrdinaryGasProductFactory.onsetPolicy.rawValue)
            identity = .object(fields)
        }
        #endif
        return (identity, bindings)
    }
    private static var compiledExecutionScope: String {
        #if BALLOON_GAS_PRODUCT_PROFILE
        return "daily-gas-product-source/no-activation-authority;hole-owner-pending"
        #elseif BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE
        return "isolated-lifecycle-fixture-only/no-presentation"
        #else
        return "source-candidate/no-activation-authority"
        #endif
    }
    static func compatibilityNamespace(_ identity: CandidateJSON) throws -> String {
        "BalloonSpace-NC7-Ordinary1x/r141-optical-isolated-20261021/" + (try CandidateDigest.canonical(identity))
    }
    static func prepare(resources: URL, assets: [BalloonMeshAsset]) throws {
        try NC7StableValidation.demand(context == nil, "Already prepared")
        let (identity, bindings) = try makeContract(resources: resources, assets: assets)
        let name = try compatibilityNamespace(identity)
        #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        let root: URL = LiquidReleaseBootstrap.stateRoot
        #elseif BALLOONSPACE_SVG_FUTURE
        let futureBase = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        var root = futureBase.appendingPathComponent("BalloonSpace-SVG-Future/state", isDirectory: true)
        #else
        var root = URL(fileURLWithPath: "~/Documents/Dev/BalloonSpace/data/investigations/native-drawable-normal5-drive-20261020/results/r141-optical-isolated-live-run-20261021/app-state/r141-optical-isolated-20261021", isDirectory: true)
        #endif
        #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE && !BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
        if let path = ProcessInfo.processInfo.environment["BALLOON_R141_STATE_ROOT"] {
            try NC7StableValidation.demand((path as NSString).isAbsolutePath,
                "BALLOON_R141_STATE_ROOT must be an absolute path")
            root = URL(fileURLWithPath: path, isDirectory: true)
        }
        #endif
        let frozenBindings = bindings
        let lease = try NC7StableLease(root: root, identity: identity) {
            try NC7StableValidation.payload($0, $1, bindings: frozenBindings)
        }
        context = Context(lease: lease, bindings: bindings, supportName: name)
        do { try preflightReferences() }
        catch { context = nil; throw error }
    }
    static func readSettings() throws -> AppSettings {
        try registry()
        guard let settings = try required().lease.payload("settings.json", kind: "settings",
                                                          validating: NC7StableValidation.validatedSettings) else {
            let settings = NC7StableValidation.defaults(); try NC7StableValidation.settings(settings); return settings
        }
        return settings
    }
    static func saveSettings(_ settings: AppSettings) throws {
        policyLock.lock(); defer { policyLock.unlock() }
        try registry(); try NC7StableValidation.settings(settings); try checkPatterns(settings)
        try validateSettingsChange(settings)
        try commit(required().lease.save("settings.json", kind: "settings", payload: NC7StableValidation.json(settings)))
        currentSettings = settings
    }
    #if BALLOONSPACE_SVG_FUTURE
    /// Caller holds the owned world queue. The frame is a real accepted publication,
    /// not a synthesized legacy SavedWorld or a change to legacy pending state.
    static func prepareOwnedSettings(_ settings: AppSettings, frame: OwnedWorldFrame,
                                     pending: [WorldCommand]) throws -> [BalloonID: BalloonDecor] {
        policyLock.lock(); defer { policyLock.unlock() }
        try registry(); try NC7StableValidation.settings(settings); try checkPatterns(settings)
        let old = try readSettings()
        try NC7StableValidation.demand(pending.isEmpty || settings.maxBalloonCount >= old.maxBalloonCount,
            "Count change while owned commands are pending")
        // Only commands carrying print slot offsets depend on the old visual configuration.
        if pending.contains(where: { command in
            switch command {
            case .addBalloon, .positionedBirth, .restoreBalloon, .setDecor: return true
            default: return false
            }
        }) {
            let oldGraph = try CandidateJSON.object(["overlays": NC7StableValidation.json(old.shapeOverlays),
                "colors": NC7StableValidation.json(old.colors), "patterns": NC7StableValidation.json(old.patternImages)])
            let newGraph = try CandidateJSON.object(["overlays": NC7StableValidation.json(settings.shapeOverlays),
                "colors": NC7StableValidation.json(settings.colors), "patterns": NC7StableValidation.json(settings.patternImages)])
            try NC7StableValidation.demand(oldGraph == newGraph,
                "Overlay change while owned decoration commands are pending")
        }
        try NC7StableValidation.demand(frame.metadata.balloons.count <= settings.maxBalloonCount,
            "Settings cap conflicts with accepted owned world")
        var remapped: [BalloonID: BalloonDecor] = [:]
        let references = R141OwnedSession.overlayReferences(old)
        for body in frame.metadata.balloons where !body.decor.slots.isEmpty {
            _ = try bindDecoration(shape: body.shape.rawValue, decor: body.decor, settings: old)
            let next = try R141OwnedSession.remapDecor(body.decor, shape: body.shape.rawValue,
                references: references, settings: settings)
            _ = try bindDecoration(shape: body.shape.rawValue, decor: next, settings: settings)
            if next != body.decor { remapped[body.id] = next }
        }
        // Any independently retained legacy archive must also remain recoverable.
        if let raw = try required().lease.payload("world.json", kind: "world") {
            _ = try resolveDecorations(NC7StableValidation.decode(raw, as: NC7WorldPayload.self), settings: settings)
        }
        return remapped
    }
    static func saveOwnedSettings(_ settings: AppSettings, frame: OwnedWorldFrame,
                                  pending: [WorldCommand], appliedFrame: OwnedWorldFrame? = nil) throws {
        policyLock.lock(); defer { policyLock.unlock() }
        let remapped = try prepareOwnedSettings(settings, frame: frame, pending: pending)
        if let appliedFrame {
            try NC7StableValidation.demand(appliedFrame.metadata.balloons.count == frame.metadata.balloons.count,
                "Owned decoration update changed body inventory")
            for oldBody in frame.metadata.balloons {
                guard let current = appliedFrame.metadata.balloons.first(where: { $0.id == oldBody.id }) else {
                    throw NC7StorageFailure(operation: "owned-decor-commit", reason: "Body disappeared")
                }
                try NC7StableValidation.demand(current.shape == oldBody.shape &&
                    current.decor == (remapped[oldBody.id] ?? oldBody.decor), "Owned decoration remap not applied")
            }
        } else {
            try NC7StableValidation.demand(remapped.isEmpty, "Owned decoration update requires queue application")
        }
        try commit(required().lease.save("settings.json", kind: "settings",
            payload: NC7StableValidation.json(settings)))
        currentSettings = settings
    }
    #endif
    static func readWorld() throws -> WorldPersistence.SavedWorld? {
        policyLock.lock(); defer { policyLock.unlock() }
        try registry()
        guard let raw = try required().lease.payload("world.json", kind: "world") else { return nil }
        let payload = try NC7StableValidation.decode(raw, as: NC7WorldPayload.self)
        return try resolveDecorations(payload, settings: readSettings())
    }
    /// Validate the complete legacy archive and final construction envelope.
    /// The entire selected fluid archive is validated before construction or minting.
    static func validateStartupPlan(_ world: WorldPersistence.SavedWorld?, settings: AppSettings) throws {
        policyLock.lock(); defer { policyLock.unlock() }
        try registry(); try NC7StableValidation.settings(settings)
        guard let world else { return }
        try OrdinaryFluidAppBridge.validateArchive(world, settings: settings,
            selection: NC7OrdinaryAppCandidate.preparedWorldSelection)
        try NC7StableValidation.demand(world.balloons.count <= settings.maxBalloonCount,
            "Startup archive exceeds final settings capacity")
        let table = required().bindings
        for body in world.balloons {
            try NC7StableValidation.demand(table[body.shape] != nil, "Startup archive shape is not bound")
            _ = try bindDecoration(body, settings: settings)
        }
        _ = try NC7StableValidation.json(world)
    }

    /// Pure capture phase: no lease or pattern-file access.
    private static func prepareWorldPayload(_ world: WorldPersistence.SavedWorld,
                                            settings: AppSettings) throws -> NC7WorldPayload {
        try registry(); try NC7StableValidation.settings(settings); try NC7StableValidation.world(world)
        try NC7StableValidation.demand(!runtimeMutationPending, "World publication is not fully admitted; old current retained")
        try NC7StableValidation.demand(currentSettings == settings, "World/settings publication version conflict")
        try NC7StableValidation.demand(world.balloons.count <= settings.maxBalloonCount, "World exceeds configured count")
        let table = required().bindings
        let stamps = try world.balloons.map { b -> NC7BodyBinding in
            guard let stamp = table[b.shape] else { throw NC7StorageFailure(operation: "capture", reason: "Unsupported shape") }
            return stamp
        }
        let decorations = try world.balloons.map { try bindDecoration($0, settings: settings) }
        return NC7WorldPayload(world: world, bodyBindings: stamps, decorBindings: decorations)
    }
    static func saveWorld(_ world: WorldPersistence.SavedWorld, settings: AppSettings) throws {
        policyLock.lock(); defer { policyLock.unlock() }
        let payload = try prepareWorldPayload(world, settings: settings)
        try checkPatterns(settings)
        try commit(required().lease.save("world.json", kind: "world", payload: NC7StableValidation.json(payload)))
    }
    /// App-only current-publication save. Success means the lease confirmed durability.
    static func saveWorldOutcome(_ world: WorldPersistence.SavedWorld, settings: AppSettings,
                                 epoch: UUID?, publication: UInt64) -> OrdinaryPersistenceOutcome<Void> {
        policyLock.lock(); defer { policyLock.unlock() }
        return OrdinaryPersistenceBoundary.perform(prepare: {
            guard let retained = runtimeWorld, let receipt = runtimePublication,
                  receipt.epoch == epoch, receipt.publication == publication,
                  receipt.settings == settings, let digest = runtimePayloadDigest else {
                throw NC7StorageFailure(operation: "capture", reason: "Selected snapshot is not the retained publication")
            }
            let payload = try prepareWorldPayload(world, settings: settings)
            var sameWorld = payload.world
            sameWorld.savedAt = retained.world.savedAt
            let samePublication = NC7WorldPayload(world: sameWorld,
                bodyBindings: payload.bodyBindings, decorBindings: payload.decorBindings)
            try NC7StableValidation.demand(try CandidateDigest.canonical(NC7StableValidation.json(samePublication)) == digest,
                "Selected snapshot differs from retained publication")
            return try NC7StableValidation.json(payload)
        }, storage: { raw in
            // Reference reads and every lease entry belong to the uncertain fence.
            try checkPatterns(settings)
            try commit(required().lease.save("world.json", kind: "world", payload: raw))
        })
    }
    static func mutationPending() {
        policyLock.lock(); defer { policyLock.unlock() }; runtimeMutationPending = true
    }
    @discardableResult
    static func observeRuntimeWorld(_ world: WorldPersistence.SavedWorld, admitted: Bool,
                                   provenance: OrdinaryReleaseCoordinator.Publication? = nil) throws -> Bool {
        policyLock.lock(); defer { policyLock.unlock() }
        runtimeMutationPending = true
        #if BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE
        switch lifecycleRetentionFault {
        case .none: break
        case .refuse: return false
        case .throwing: throw NC7StorageFailure(operation: "fixture-retention", reason: "Explicit injected throw")
        }
        #endif
        guard admitted, let settings = currentSettings else { return false }
        // A newly persisted C setting is not evidence that this B publication
        // executed its applySettings command. The App supplies drain-time settings.
        if let provenance, provenance.settings != settings { return false }
        if let provenance, let previous = runtimePublication, provenance.epoch == previous.epoch,
           provenance.publication <= previous.publication { return false }
        try NC7StableValidation.world(world)
        let table = required().bindings
        let bodies = try world.balloons.map { b -> NC7BodyBinding in
            guard let stamp = table[b.shape] else { throw NC7StorageFailure(operation: "runtime", reason: "Unknown body") }; return stamp
        }
        let payload = NC7WorldPayload(world: world, bodyBindings: bodies,
            decorBindings: try world.balloons.map { try bindDecoration($0, settings: settings) })
        let raw = try NC7StableValidation.json(payload)
        try NC7StableValidation.payload("world", raw, bindings: table)
        let digest = try CandidateDigest.canonical(raw)
        runtimeWorld = payload
        runtimePublication = provenance
        runtimePayloadDigest = digest
        runtimeMutationPending = false
        return true
    }
    /// Dedicated cancel-pending release commit. Does not change normal admission,
    /// clear mutationPending, or read a possibly partial latestSnapshot.
    static func commitForRelease(context joined: OrdinaryReleaseCoordinator.JoinedContext,
                                 settings: AppSettings) throws -> WorldPersistence.SavedWorld {
        policyLock.lock(); defer { policyLock.unlock() }
        guard joined.producerJoined else { throw OrdinaryReleaseCoordinator.BlockReason.producerNotJoined }
        guard let payload = runtimeWorld, let publication = runtimePublication,
              let digest = runtimePayloadDigest else { throw OrdinaryReleaseCoordinator.BlockReason.noAcceptedPublication }
        guard publication.epoch == joined.epoch, publication.publication > 0,
              publication.publication <= joined.publication else { throw OrdinaryReleaseCoordinator.BlockReason.stalePublication }
        // Conservative exact equality includes reset preference and pending C
        // configuration. Releasing under another settings version is deferred.
        guard publication.settings == settings, currentSettings == settings,
              try readSettings() == settings else { throw OrdinaryReleaseCoordinator.BlockReason.settingsChanged }
        try registry(); try NC7StableValidation.settings(settings); try checkPatterns(settings)
        let raw = try NC7StableValidation.json(payload)
        try NC7StableValidation.demand(try CandidateDigest.canonical(raw) == digest, "Retained release payload binding changed")
        try NC7StableValidation.payload("world", raw, bindings: required().bindings)
        let resolved = try resolveDecorations(payload, settings: settings)
        try commit(required().lease.save("world.json", kind: "world", payload: raw))
        return resolved
    }
    private static func decorationVersion(_ shape: String, settings: AppSettings) throws -> String {
        guard let overlay = settings.shapeOverlays[shape] else {
            throw NC7StorageFailure(operation: "decor-version", reason: "Missing shape configuration")
        }
        // Order, geometry, images and preset palette all belong to the version.
        let referenced = Set(overlay.slots.map(\.imageID))
        let images = settings.patternImages.filter { referenced.contains($0.id) }.sorted { $0.id.uuidString < $1.id.uuidString }
        return try CandidateDigest.canonical(.object(["overlay": NC7StableValidation.json(overlay),
            "images": NC7StableValidation.json(images), "palette": NC7StableValidation.json(settings.colors)]))
    }
    private static func bindDecoration(_ b: WorldPersistence.SavedBalloon, settings: AppSettings) throws -> NC7DecorBinding {
        try bindDecoration(shape: b.shape, decor: b.decor ?? .none, settings: settings)
    }
    private static func bindDecoration(shape: String, decor d: BalloonDecor, settings: AppSettings) throws -> NC7DecorBinding {
        guard !d.slots.isEmpty else { return NC7DecorBinding(shape: shape, slotIDs: [], configurationSHA256: nil, tints: d.tints, seed: d.seed) }
        guard let config = settings.shapeOverlays[shape], d.slots.allSatisfy({ Int($0) < config.slots.count }) else {
            throw NC7StorageFailure(operation: "decor-capture", reason: "Unrepresentable slot selection; old record retained")
        }
        for (slot, tint) in zip(d.slots, d.tints) {
            if case let .randomList(values) = config.slots[Int(slot)].tint {
                try NC7StableValidation.demand(Int(tint) < values.count, "Unrepresentable tint selection")
            }
        }
        return NC7DecorBinding(shape: shape, slotIDs: d.slots.map { config.slots[Int($0)].id },
            configurationSHA256: try decorationVersion(shape, settings: settings), tints: d.tints, seed: d.seed)
    }
    static func resolveDecorations(_ p: NC7WorldPayload, settings: AppSettings) throws -> WorldPersistence.SavedWorld {
        try NC7StableValidation.demand(p.world.balloons.count <= settings.maxBalloonCount, "Settings cap conflicts with current/pending world")
        try NC7StableValidation.demand(p.decorBindings.count == p.world.balloons.count, "Decoration count")
        var world = p.world
        for i in world.balloons.indices {
            let stamp = p.decorBindings[i]
            guard !stamp.slotIDs.isEmpty else { continue }
            try NC7StableValidation.demand(stamp.configurationSHA256 == decorationVersion(stamp.shape, settings: settings),
                "In-use overlay order/definition/image/palette edit rejected; previous records retained")
            guard let config = settings.shapeOverlays[stamp.shape] else { throw NC7StorageFailure(operation: "decor-restore", reason: "Missing configuration") }
            let offsets = try stamp.slotIDs.map { id -> UInt8 in
                guard let index = config.slots.firstIndex(where: { $0.id == id }), index < 8 else {
                    throw NC7StorageFailure(operation: "decor-restore", reason: "Referenced stable UUID disappeared")
                }
                return UInt8(index)
            }
            world.balloons[i].decor = BalloonDecor(slots: offsets, tints: stamp.tints, seed: stamp.seed)
        }
        return world
    }
    static func validateSettingsChange(_ settings: AppSettings) throws {
        policyLock.lock(); defer { policyLock.unlock() }
        try NC7StableValidation.settings(settings)
        let old = try readSettings()
        let oldGraph = try CandidateJSON.object(["overlays": NC7StableValidation.json(old.shapeOverlays), "colors": NC7StableValidation.json(old.colors), "patterns": NC7StableValidation.json(old.patternImages)])
        let newGraph = try CandidateJSON.object(["overlays": NC7StableValidation.json(settings.shapeOverlays), "colors": NC7StableValidation.json(settings.colors), "patterns": NC7StableValidation.json(settings.patternImages)])
        try NC7StableValidation.demand(!runtimeMutationPending || (settings.maxBalloonCount >= old.maxBalloonCount && oldGraph == newGraph),
            "Count/overlay change while world commands or restoration are pending")
        if let raw = try required().lease.payload("world.json", kind: "world") {
            _ = try resolveDecorations(NC7StableValidation.decode(raw, as: NC7WorldPayload.self), settings: settings)
        }
        if let runtimeWorld { _ = try resolveDecorations(runtimeWorld, settings: settings) }
    }
    static func missingPatternIDs(in images: [PatternImage]) throws -> Set<UUID> {
        let names = Set(try required().lease.recordNames(prefix: "pattern-"))
        return Set(images.lazy.filter { !names.contains(patternName($0.id)) }.map(\.id))
    }

    static func readPattern(_ id: UUID) throws -> NC7PatternPayload? {
        try registry()
        guard let p = try required().lease.payload(patternName(id), kind: "pattern",
                                                   validating: NC7StableValidation.validatedPattern) else { return nil }
        try NC7StableValidation.demand(p.id == id, "Pattern filename identity")
        return p
    }
    static func restoreMissingPattern(id: UUID, png: Data) throws -> Bool {
        policyLock.lock(); defer { policyLock.unlock() }
        let digest = CandidateDigest.sha256(png)
        if let present = try readPattern(id) {
            try NC7StableValidation.demand(present.sha256 == digest, "Pattern metadata/content digest")
            return false
        }
        try NC7StableValidation.demand(try readSettings().patternImages.contains {
            $0.id == id && $0.sha256 == digest
        }, "Pattern restoration does not match the saved image")
        _ = try savePattern(id: id, png: png, requireAbsent: true)
        return true
    }
    static func savePattern(id: UUID, png: Data, requireAbsent: Bool = false) throws -> String {
        try registry()
        let p = NC7PatternPayload(id: id, png: png, sha256: CandidateDigest.sha256(png))
        try NC7StableValidation.pattern(p)
        try commit(required().lease.save(patternName(id), kind: "pattern", payload: NC7StableValidation.json(p),
                                        requireAbsent: requireAbsent))
        return p.sha256
    }
    private static func patternName(_ id: UUID) -> String { "pattern-" + id.uuidString.lowercased() + ".json" }
    private static func draftName(_ id: CustomShapeID) -> String { "draft-" + id.uuid.uuidString.lowercased() + ".json" }
    static func readDraft(_ id: CustomShapeID) throws -> NC7DraftPayload? {
        try registry()
        guard let raw = try required().lease.payload(draftName(id), kind: "draft") else { return nil }
        let p = try NC7StableValidation.decode(raw, as: NC7DraftPayload.self)
        try NC7StableValidation.demand(p.record.id == id, "Draft filename identity")
        return p
    }
    static func saveDraft(id: CustomShapeID, expectedRevision: UUID?, displayName: String,
                          originalFilename: String, sourceSVG: Data, options: CustomShapeImportOptions,
                          now: Date) throws -> CustomShapeRecord {
        try registry()
        // The application-wide draft writer lock surrounds this read/compare/save transaction.
        let previous = try readDraft(id)
        guard previous?.record.revision == expectedRevision else { throw CustomShapeError.conflict }
        let record = CustomShapeRecord(schema: 1, id: id, revision: UUID(), displayName: displayName,
            originalFilename: originalFilename, savedAt: now, options: options,
            sourceSHA256: CandidateDigest.sha256(sourceSVG), assetSHA256: nil, generation: nil, certification: nil)
        let p = NC7DraftPayload(record: record, sourceSVG: sourceSVG); try NC7StableValidation.draft(p)
        try commit(required().lease.save(draftName(id), kind: "draft", payload: NC7StableValidation.json(p)))
        return record
    }
    static func inspectDrafts() throws -> [CustomShapeDraftInspection] {
        try required().lease.recordNames(prefix: "draft-").map { name in
            guard let uuid = UUID(uuidString: String(name.dropFirst(6).dropLast(5))),
                  let p = try readDraft(CustomShapeID(uuid: uuid)) else {
                throw NC7StorageFailure(operation: "draft-inventory", reason: "Invalid/disappeared draft")
            }
            return CustomShapeDraftInspection(id: p.record.id, record: p.record, issues: [], isReadable: true)
        }
    }
    private static func commit(_ result: NC7CommitResult) throws {
        switch result {
        case .durable: return
        case let .committedDurabilityUnknown(reason), let .committedIntegrityRejected(reason):
            throw NC7StorageFailure(operation: "commit", reason: reason)
        }
    }
    private static func checkPatterns(_ settings: AppSettings, preserving saved: AppSettings? = nil) throws {
        let previous = saved ?? currentSettings
        for image in settings.patternImages {
            guard let p = try readPattern(image.id) else {
                // Keep unresolved references already present in durable settings.
                // New references still require their authenticated image on disk.
                guard previous?.patternImages.contains(where: {
                    $0.id == image.id && $0.sha256 == image.sha256
                }) == true else {
                    throw NC7StorageFailure(operation: "pattern-reference", reason: "Missing archived image")
                }
                continue
            }
            try NC7StableValidation.demand(p.sha256 == image.sha256, "Pattern metadata/content digest")
        }
    }
    private static func preflightReferences() throws {
        let settings = try readSettings(); try checkPatterns(settings, preserving: settings)
        currentSettings = settings
        _ = try inspectDrafts()
        for name in try required().lease.recordNames(prefix: "pattern-") {
            guard let id = UUID(uuidString: String(name.dropFirst(8).dropLast(5))),
                  name == patternName(id), try readPattern(id) != nil else {
                throw NC7StorageFailure(operation: "pattern-inventory", reason: "Filename identity rejected")
            }
        }
        if let world = try readWorld() {
            try NC7StableValidation.demand(world.balloons.count <= settings.maxBalloonCount, "Restore exceeds count; no truncation")
        }
    }
    static func drain() throws { try required().lease.drain() }
    static func closeAfterDrain() throws {
        guard let context else { return }; try context.lease.closeAfterDrain()
        // Keep the immutable published context. Late workers see a closed lease,
        // avoiding an unsynchronized global-context write during shutdown.
    }
    #if BALLOONSPACE_SELECTED_DRY_LIFECYCLE_FIXTURE
    private static var lifecycleFixturePrepared = false
    enum LifecycleRetentionFault { case none, refuse, throwing }
    static var lifecycleRetentionFault = LifecycleRetentionFault.none
    static func prepareLifecycleFixture(resources: URL, root: URL,
        fault: ((String) throws -> Void)? = nil) throws {
        policyLock.lock(); defer { policyLock.unlock() }
        let exports = "~/Documents/Dev/BalloonSpace/exports/"
        guard let allowed = ProcessInfo.processInfo.environment["BALLOON_LIFECYCLE_EXPORT_ROOT"] else {
            throw NC7StorageFailure(operation: "fixture-root", reason: "Explicit owned exports root required")
        }
        let parent = URL(fileURLWithPath: allowed, isDirectory: true)
        try NC7StableValidation.demand(parent.path.hasPrefix(exports)
            && parent.standardizedFileURL == parent && parent.resolvingSymlinksInPath() == parent
            && root.isFileURL && root.standardizedFileURL == root
            && root.path.hasPrefix(parent.path + "/") && root.resolvingSymlinksInPath() == root
            && !FileManager.default.fileExists(atPath: root.path)
            && context == nil && !lifecycleFixturePrepared, "Fresh unaliased private fixture root required")
        let selection = try NC7OrdinaryWorldConstruction.prepareDaily(resources: resources)
        let (identity, bindings) = try makeContract(resources: resources, assets: selection.familyAssets)
        let digest = try CandidateDigest.canonical(identity)
        let lease = try NC7StableLease(root: root, identity: identity, fault: fault) {
            try NC7StableValidation.payload($0, $1, bindings: bindings)
        }
        context = Context(lease: lease, bindings: bindings, supportName: "ISOLATED-LIFECYCLE/" + digest)
        lifecycleFixturePrepared = true
        do { try preflightReferences() } catch { try? lease.closeAfterDrain(); throw error }
    }
    static func requireLifecycleFixture(_ root: URL) throws {
        try NC7StableValidation.demand(lifecycleFixturePrepared && context?.lease.rootURL == root,
            "App fixture requires the already admitted isolated lease")
    }
    struct LifecycleRetentionSummary {
        let payload: CandidateJSON?
        let epoch: UUID?
        let publication: UInt64?
        let settings: AppSettings?
        let currentSettings: AppSettings?
        let digest: String?
        let mutationPending: Bool
    }
    static func lifecycleRetentionSummary() throws -> LifecycleRetentionSummary {
        policyLock.lock(); defer { policyLock.unlock() }
        try NC7StableValidation.demand(lifecycleFixturePrepared, "Isolated lease not prepared")
        return LifecycleRetentionSummary(payload: try runtimeWorld.map { try NC7StableValidation.json($0) },
            epoch: runtimePublication?.epoch, publication: runtimePublication?.publication,
            settings: runtimePublication?.settings, currentSettings: currentSettings,
            digest: runtimePayloadDigest, mutationPending: runtimeMutationPending)
    }
    static func finishLifecycleFixture() throws {
        policyLock.lock(); defer { policyLock.unlock() }
        try NC7StableValidation.demand(lifecycleFixturePrepared, "Isolated lease not prepared")
        try required().lease.closeAfterDrain()
        // The context stays closed and immutable; another fixture requires a new process.
    }
    #endif
    #if BALLOON_NC7_STABLE_ADAPTER_FIXTURE
    // Linked only into the no-main fixture library. It cannot select AppSupport.
    static func prepareFixture(resources: URL, root: URL, fault: ((String) throws -> Void)? = nil) throws {
        let allowed = "~/Documents/Dev/BalloonSpace/exports/ordinary-r7-release-retention-candidate-20261008/native-adapter-runs/"
        try NC7StableValidation.demand(root.path.hasPrefix(allowed) && root.standardizedFileURL == root && context == nil,
            "Explicit fresh fixture root required")
        let assets = try NC7OrdinaryAppCandidate.loadFamilyAssets(at: resources.appendingPathComponent("NC7"))
        let (identity, bindings) = try makeContract(resources: resources, assets: assets)
        let lease = try NC7StableLease(root: root, identity: identity, fault: fault) {
            try NC7StableValidation.payload($0, $1, bindings: bindings)
        }
        context = Context(lease: lease, bindings: bindings, supportName: "FIXTURE_ONLY")
        do { try preflightReferences() } catch { context = nil; throw error }
    }
    static func finishFixture() throws {
        policyLock.lock(); defer { policyLock.unlock() }
        try required().lease.closeAfterDrain(); context = nil; currentSettings = nil
        runtimeWorld = nil; runtimePublication = nil; runtimePayloadDigest = nil; runtimeMutationPending = true
    }
    #endif
}
#endif
