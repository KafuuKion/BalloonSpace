import AppKit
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
    private static var runtimeMutationPending = false
    static var rootURL: URL { required().lease.rootURL }
    static var supportName: String { required().supportName }
    static var lastResult: String { required().lease.lastResult }
    private static func required() -> Context {
        guard let context else { failClosed("Stable storage was not prepared before its first caller") }
        return context
    }
    static func failClosed(_ error: Any) -> Never {
        fputs("NC7 stable storage blocked: \(error)\n", stderr)
        if Thread.isMainThread && !LiquidReleaseBootstrap.isHeadless {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = L("BalloonSpace 无法继续访问它的数据文件夹")
            alert.informativeText = String(describing: error)
            alert.runModal()
        }
        exit(EXIT_FAILURE)
    }
    static func registry() throws {
        // Registry check preserved for stable checkpoint callers; built-in and custom gas species
        // are managed dynamically by `BalloonCore.GasSpecies` and `PhysicsSettings.customGases`.
    }
    static func prepare(root: URL = LiquidReleaseBootstrap.stateRoot) throws {
        if context != nil { return }
        let identity = CandidateJSON.object([
            "schema": .text("balloonspace-v3-stable/1"),
            "archiveSchema": .text("balloonspace-v3-envelope/1"),
        ])
        let lease = try NC7StableLease(root: root, identity: identity) { kind, raw in
            try NC7StableValidation.payload(kind, raw, bindings: [:])
        }
        context = Context(lease: lease, bindings: [:], supportName: LiquidReleaseBootstrap.applicationSupportName)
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
        try commit(required().lease.save("settings.json", kind: "settings", payload: settingsPayload(settings)))
        settingsCommitted(settings)
    }
    /// Curve library JSON this build could not read at launch (for example one
    /// written by a newer build). It is written back unchanged by every settings
    /// save while the in-memory library is still the empty stand-in, so a save
    /// never replaces the user's library with an empty one.
    private static var carriedMaterialCurves: CandidateJSON?
    /// True while the stored curve library could not be read by this build and is
    /// only carried through settings saves. The library UI shows a distinct
    /// message and refuses writes to the library until this is no longer true.
    static var hasUnreadableMaterialCurves: Bool {
        policyLock.lock(); defer { policyLock.unlock() }
        return carriedMaterialCurves != nil
    }
    /// Digest of the carried library the user was already told about; stored
    /// next to it so the launch notice is not repeated for the same library.
    private static let carriedMaterialCurvesNoticeKey = "materialCurvesUnreadableNoticeSHA256"
    private static func settingsPayload(_ settings: AppSettings) throws -> CandidateJSON {
        let raw = try NC7StableValidation.json(settings)
        guard let carried = carriedMaterialCurves, settings.materialCurves == .empty else { return raw }
        return try raw.replacing("materialCurves", with: carried)
            .replacing(carriedMaterialCurvesNoticeKey, with: .text(CandidateDigest.canonical(carried)))
    }
    private static func settingsCommitted(_ settings: AppSettings) {
        currentSettings = settings
        // A library created in this build replaced the carried one; the previous
        // record, carried library included, is the lease's history copy.
        if settings.materialCurves != .empty { carriedMaterialCurves = nil }
    }
    /// Set when the launch notice reported settings fields reset to defaults.
    private static var repairedSettingsPending = false
    /// Called once after the launch notice was shown. Stores the repaired
    /// settings so the same notice does not return on every launch; the stored
    /// bytes it replaces are kept as the lease's history copy, never deleted.
    static func persistRepairedSettingsAfterNotice() {
        policyLock.lock(); defer { policyLock.unlock() }
        guard repairedSettingsPending, let settings = currentSettings else { return }
        repairedSettingsPending = false
        do {
            try saveSettings(settings)
            fputs("BalloonSpace stored data: settings.json repaired and saved; previous bytes kept as a history copy\n", stderr)
        } catch {
            fputs("BalloonSpace stored data: repaired settings were not saved: \(error)\n", stderr)
        }
    }
    /// Caller holds the owned world queue. The frame is a real accepted publication,
    /// not a synthesized legacy SavedWorld or a change to legacy pending state.
    static func readWorld() throws -> WorldPersistence.SavedWorld? {
        policyLock.lock(); defer { policyLock.unlock() }
        try registry()
        guard let raw = try required().lease.payload("world.json", kind: "world") else { return nil }
        let payload = try NC7StableValidation.decode(raw, as: NC7WorldPayload.self)
        return try resolveDecorations(payload, settings: readSettings())
    }

    private static func prepareWorldPayload(_ world: WorldPersistence.SavedWorld,
                                            settings: AppSettings) throws -> NC7WorldPayload {
        try registry(); try NC7StableValidation.settings(settings); try NC7StableValidation.world(world)
        let stamps = world.balloons.map {
            NC7BodyBinding(shape: $0.shape, sourceSHA256: "v3", recipe: "solver-v3/1", render: "metal-v3/1")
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
    static func mutationPending() {
        policyLock.lock(); defer { policyLock.unlock() }; runtimeMutationPending = true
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
        // The live R141 runtime commits through prepareOwnedSettings; this path only
        // runs before it starts, so pending-command and legacy world.json checks
        // would refuse edits for state that is not there.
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
            // References already in the durable settings are kept as they are;
            // a missing or mismatched image only shows as unavailable.
            if previous?.patternImages.contains(where: { $0.id == image.id && $0.sha256 == image.sha256 }) == true {
                continue
            }
            // New references still require their authenticated image on disk.
            guard let p = try readPattern(image.id) else {
                throw NC7StorageFailure(operation: "pattern-reference", reason: "Missing archived image")
            }
            try NC7StableValidation.demand(p.sha256 == image.sha256, "Pattern metadata/content digest")
        }
    }
    /// Messages for the launch alert: records set aside and settings fields reset.
    private(set) static var startupNotices: [String] = []
    /// Every current record was already admitted (or set aside) by the lease.
    /// Only report what was reset; nothing here refuses launch.
    private static func preflightReferences() throws {
        let lease = required().lease
        for record in lease.setAsideRecords {
            startupNotices.append(record.name + " → " + record.keptAs + "\n  " + record.reason)
        }
        if let record = try lease.payload("settings.json", kind: "settings", validating: {
            (raw: $0, admitted: try NC7StableValidation.admittedSettings($0))
        }) {
            let raw = record.raw
            var reset = record.admitted.resetFields
            // An unreadable curve library is kept in the record, not reset; it is
            // reported once per library and then carried through later saves.
            if reset.contains("materialCurves"), let stored = raw["materialCurves"] {
                carriedMaterialCurves = stored
                reset.removeAll { $0 == "materialCurves" }
                if raw[carriedMaterialCurvesNoticeKey] != .text(try CandidateDigest.canonical(stored)) {
                    startupNotices.append("settings.json: " + L("材料曲线库无法由此版本读取，已原样保留在设置文件中，此版本中显示为空。"))
                    repairedSettingsPending = true
                }
            }
            if !reset.isEmpty {
                startupNotices.append("settings.json: " + L("以下设置项无法读取，已恢复默认：")
                    + reset.joined(separator: ", "))
                repairedSettingsPending = true
            }
        }
        for notice in startupNotices { fputs("BalloonSpace stored data: \(notice)\n", stderr) }
        currentSettings = try readSettings()
    }
    static func drain() throws { try required().lease.drain() }
    static func closeAfterDrain() throws {
        guard let context else { return }; try context.lease.closeAfterDrain()
        // Keep the immutable published context. Late workers see a closed lease,
        // avoiding an unsynchronized global-context write during shutdown.
    }
}
