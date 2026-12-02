import Foundation
import CryptoKit
import BalloonCore

/// Current numerical checkpoint; legacy version-1 inputs are read once for migration.
/// No prior owner identity or geometry proof is serialized.
struct R141OwnedSession: Codable {
    struct Step: Codable {
        let elapsed: Double
        let commands: [WorldCommand]
    }
    let version: Int
    let resources: [String: String]
    let settings: PhysicsSettings
    let steps: [Step]
    let worldState: Data?
    let pending: [WorldCommand]
    let frameDigest: String
    let tick: Int
    let simTime: Double
    let paused: Bool?
    let ordinaryResources: [String:String]?
    var customAssetReferences: [String: CustomShapeWorldAssetReference]? = nil
    // Optional for old v3 archives. New snapshots bind numeric decor offsets to
    // existing slot UUIDs, so later reorder/delete cannot silently reinterpret them.
    var overlaySlotReferences: [String: [UUID]]? = nil

    func matchesConfiguration(resources: [String: String], settings currentSettings: PhysicsSettings,
                              reconcileCurrentSettings: Bool) -> Bool {
        let supportedVersion = version == 3 || version == 2 || (version == 1 && !steps.isEmpty)
        // The bundled settings catalog is reconciled below, and the Donut recipe
        // only matters to a world that contains or queues a Donut. Core still
        // validates every restored body against the current geometry and material.
        func donutRecipe(_ value: [String: String]) -> [String: String] { value.filter { $0.key != "settings.json" } }
        let donutMatches = !usesShape(.donut) || donutRecipe(resources) == donutRecipe(self.resources)
        return supportedVersion && donutMatches &&
            (settings == currentSettings || (version >= 2 && reconcileCurrentSettings))
    }

    /// Shapes of saved bodies, Core's queued births and queued product births.
    /// Older formats and unreadable payloads count as using every shape.
    private func usesShape(_ shape: BalloonShape) -> Bool {
        guard version == 3, let state = worldState,
              let usage = try? JSONDecoder().decode(CheckpointShapeUsage.self, from: state) else { return true }
        return (usage.bodies.map(\.shape) + (usage.state?.births.map(\.shape) ?? []) + queuedBirthShapes).contains(shape)
    }

    func admittedMeshShapes(ordinary loaded: [String: String],
                            custom loadedCustom: [String: CustomShapeWorldAssetReference]) throws -> Set<String> {
        var meshes = ordinaryResources ?? [:]
        // Saves list the entire installed catalog, at startup and from a file.
        // Only meshes the world uses must still match; a changed or removed
        // unused shape never refuses the world.
        let filtersUnusedMeshes = version == 3 && worldState != nil
        if filtersUnusedMeshes {
            // Core will require the verified subset below for every body and
            // internally queued birth.
            meshes = meshes.filter { entry in
                if !entry.key.hasPrefix("custom:") {
                    // A used entry that is filtered out is refused by `needed` below.
                    return loaded[entry.key] == entry.value
                }
                guard loaded[entry.key] == entry.value,
                      let saved = customAssetReferences?[entry.key],
                      let current = loadedCustom[entry.key] else { return false }
                return saved.hasSameContent(as: current)
            }
        }
        if version == 3 {
            guard ordinaryResources != nil, meshes.allSatisfy({ loaded[$0.key] == $0.value }) else {
                throw IPCError("Mixed session mesh resources differ; saved file retained")
            }
        }
        let shapes = Set(meshes.keys)
        try CustomShapeWorldReferences.validate(shapeIDs: Array(shapes),
            saved: customAssetReferences, loaded: loadedCustom)
        if filtersUnusedMeshes,
           let state = worldState,
           let savedMeshes = ordinaryResources,
           meshes.count != savedMeshes.count {
            let usage = try JSONDecoder().decode(CheckpointShapeUsage.self, from: state)
            let needed = Set(usage.bodies.map(\.shape) + (usage.state?.births.map(\.shape) ?? []) + queuedBirthShapes)
            // A changed built-in mesh is only irrelevant if no saved body or
            // queued birth needs it. Core still validates the complete World.
            guard !needed.contains(where: {
                !$0.isCustom && savedMeshes[$0.rawValue] != nil && !shapes.contains($0.rawValue)
            }) else {
                throw IPCError("Mixed session mesh resources differ; saved file retained")
            }
            let missing = try needed.filter { $0.isCustom && !shapes.contains($0.rawValue) }
                .sorted { $0.rawValue < $1.rawValue }
                .map { shape -> CustomShapeWorldAssetReference in
                    let id = shape.rawValue
                    guard savedMeshes[id] != nil, let reference = customAssetReferences?[id], reference.shapeID == id else {
                        throw CustomShapeWorldRestoreError.missingSavedReference(id)
                    }
                    guard loaded[id] == nil, loadedCustom[id] == nil else {
                        throw CustomShapeWorldRestoreError.changedAssetContent(id)
                    }
                    return reference
                }
            if !missing.isEmpty { throw CustomShapeWorldRestoreError.needsOriginalDrafts(missing) }
        }
        if filtersUnusedMeshes, let shape = queuedBirthShapes.first(where: { $0.isCustom && !shapes.contains($0.rawValue) }) {
            throw CustomShapeWorldRestoreError.missingLoadedAsset(shape.rawValue)
        }
        return shapes
    }

    // Used only to name missing dependencies before asking for the originals.
    // Core still decodes and validates the complete checkpoint for the actual restore.
    private struct CheckpointShapeUsage: Decodable {
        struct Entry: Decodable { let shape: BalloonShape }
        struct State: Decodable { let births: [Entry] }
        let bodies: [Entry]
        let state: State?
    }

    private var queuedBirthShapes: [BalloonShape] {
        pending.compactMap { command in
            switch command {
            case let .addBalloon(shape, _, _, _), let .positionedBirth(shape, _, _, _),
                 let .restoreBalloon(shape, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _):
                return shape
            default: return nil
            }
        }
    }

    static func originalShapeSnapshots(drafts: [CustomShapeDraftFile], backupFolders: [URL] = [],
                                       references: [CustomShapeWorldAssetReference],
                                       candidates: CustomShapeCandidateStore) throws -> [CustomShapeCandidateStore.Snapshot] {
        try references.map { reference in
            for folder in backupFolders {
                if let exact = try? candidates.loadForWorld(reference, fromRevision: folder) { return exact }
                if let exact = try? CustomShapeCandidateStore(root: folder).loadForWorld(reference) { return exact }
                let candidateRoot = folder.appendingPathComponent("candidates", isDirectory: true)
                if let exact = try? CustomShapeCandidateStore(root: candidateRoot).loadForWorld(reference) { return exact }
            }
            if drafts.isEmpty {
                throw CustomShapeError.invalidInput(L("所选文件夹没有此世界使用的原始生成结果。"))
            }
            let matching = drafts.filter { CustomShapeDigest.sha256($0.sourceSVG) == reference.sourceSHA256 }
            guard !matching.isEmpty else { throw CustomShapeError.invalidInput(L("所选草稿不是此世界使用的原始形状。")) }
            guard let snapshot = try? candidates.loadForWorld(reference) else {
                throw CustomShapeError.invalidInput(L("找不到此草稿原先生成的网格。请先恢复原形状的生成结果。"))
            }
            guard matching.contains(where: { $0.options == snapshot.bundle.manifest.recipe.options }) else {
                throw CustomShapeError.invalidInput(L("所选草稿不是此世界使用的原始形状。"))
            }
            return snapshot
        }
    }

    static func recoveredShapeDisplayNames(_ snapshots: [CustomShapeCandidateStore.Snapshot],
                                           drafts: [CustomShapeDraftFile], backupFolders: [URL]) -> [String: String] {
        var names: [String: String] = [:]
        for snapshot in snapshots {
            let manifest = snapshot.bundle.manifest
            if let draft = drafts.first(where: { $0.sourceSVG == snapshot.sourceSVG && $0.options == manifest.recipe.options }) {
                names[manifest.id.rawValue] = draft.displayName
                continue
            }
            for folder in backupFolders {
                let store = CustomShapeStore(root: folder.appendingPathComponent("drafts", isDirectory: true))
                if let draft = try? store.loadDraft(id: manifest.id, expectedRevision: snapshot.sourceDraftRevision),
                   draft.record.sourceSHA256 == manifest.sourceSHA256, draft.record.options == manifest.recipe.options {
                    names[manifest.id.rawValue] = draft.record.displayName
                    break
                }
            }
        }
        return names
    }

    static var admitsWorldGasCatalog: Bool {
        return true
    }

    /// The opened World owns its file definitions; preset edits only replace the
    /// identities the user actually changed. Neither path writes the other owner.
    static func mergingProjectGases(_ project: PhysicsSettings, into preferences: PhysicsSettings,
                                    replacing previousPreferences: PhysicsSettings? = nil) -> PhysicsSettings {
        guard admitsWorldGasCatalog else { return preferences }
        var result = preferences
        if let previousPreferences {
            let prior = Dictionary(uniqueKeysWithValues: previousPreferences.customGases.map { ($0.id, $0) })
            let updated = Dictionary(uniqueKeysWithValues: preferences.customGases.map { ($0.id, $0) })
            let changed = Set(prior.keys).union(updated.keys).filter { prior[$0] != updated[$0] }
            result.customGases = project.customGases.filter { !changed.contains($0.id) }
                + preferences.customGases.filter { changed.contains($0.id) }
        } else {
            let archiveIDs = Set(project.customGases.map(\.id))
            result.customGases = project.customGases + preferences.customGases.filter { !archiveIDs.contains($0.id) }
        }
        return result
    }

    static func applyingPreferenceEdits(_ updated: AppSettings, replacing prior: AppSettings?,
                                        to project: PhysicsSettings) -> PhysicsSettings {
        let previous = prior.map { NC7AppliedSettings.physics($0) }
        // A normal settings edit changes only mapped values the user edited.
        // With no old preferences, preserve the existing full application path.
        let preferences = NC7AppliedSettings.physics(updated,
            over: previous == nil ? PhysicsSettings() : project, replacing: previous)
        return mergingProjectGases(project, into: preferences, replacing: previous)
    }

    static func productCustomGasSpecies(_ raw: String, in settings: PhysicsSettings) -> GasSpecies? {
        guard admitsWorldGasCatalog, settings.customGases.contains(where: { $0.id == raw }) else { return nil }
        return GasSpecies(unchecked: raw)
    }

    func reconcilingSettings(_ currentSettings: PhysicsSettings, after commands: [WorldCommand],
                             in world: PhysicsWorld) throws -> [WorldCommand] {
        guard version >= 2 else { return commands }
        let reconciled = Self.mergingProjectGases(settings, into: currentSettings)
        guard settings != reconciled else { return commands }
        let update = WorldCommand.applySettings(reconciled)
        try preflightOwnedRuntimeCommands([update], allowsWorldGasCatalog: Self.admitsWorldGasCatalog)
        let next = commands + [update]
        _ = try OrdinaryMaterialCommandAdmission.project(next, from: world.ordinaryMaterialCommandState)
        return next
    }

    static func remapPendingDecor(_ commands: [WorldCommand], frame: OwnedWorldFrame,
                                  using remap: (BalloonShape, BalloonDecor) throws -> BalloonDecor) throws -> [WorldCommand] {
        try commands.map { command in
            switch command {
            case let .addBalloon(shape, color, decor, count):
                return .addBalloon(shape: shape, color: color, decor: try remap(shape, decor), count: count)
            case let .positionedBirth(shape, color, decor, placement):
                return .positionedBirth(shape: shape, color: color, decor: try remap(shape, decor), placement: placement)
            case let .setDecor(id, decor):
                guard let body = frame.metadata.balloons.first(where: { $0.id == id }) else { return command }
                return .setDecor(id: id, decor: try remap(body.shape, decor))
            default:
                return command
            }
        }
    }

    static func overlayReferences(_ settings: AppSettings) -> [String: [UUID]] {
        settings.shapeOverlays.mapValues { $0.slots.map(\.id) }
    }
    static func remapDecor(_ decor: BalloonDecor, shape: String,
                          references: [String: [UUID]], settings: AppSettings) throws -> BalloonDecor {
        guard !decor.slots.isEmpty else { return decor }
        guard let prior = references[shape], decor.slots.allSatisfy({ Int($0) < prior.count }) else {
            throw NC7StorageFailure(operation: "owned-decor-restore", reason: "Invalid saved slot identity")
        }
        let current = settings.shapeOverlays[shape]?.slots.map(\.id) ?? []
        var map: [Int: Int?] = [:]
        for (index, id) in prior.enumerated() { map[index] = current.firstIndex(of: id) }
        return OverlaySlotEditor.remapDecor(decor, using: map)
    }


    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    static func frameDigest(_ frame: OwnedWorldFrame) throws -> String {
        // Exclude newly allocated epoch/owner identities; compare actual physical,
        // gas and renderer state reconstructed from the persisted inputs.
        var words: [UInt64] = [UInt64(frame.metadata.tick), frame.metadata.simTime.bitPattern]
        for i in 0..<frame.drawableCount {
            let balloon = frame.metadata.balloons[i]
            words += [UInt64(balloon.id), balloon.totalMoles.bitPattern, balloon.pressureDeltaPa.bitPattern, balloon.fillRatio.bitPattern]
            for point in frame.physicalBoundary(i) { words += [point.x.bitPattern, point.y.bitPattern] }
            guard frame.isOwnedDrawable(i) else {
                words += balloon.lambdaPerVertex.map { UInt64($0.bitPattern) }
                continue
            }
            let draw = try frame.renderData(at: i)
            for point in draw.worldVertices { words += [point.x.bitPattern, point.y.bitPattern] }
            for triangle in draw.triangles { words += triangle.map(UInt64.init) }
            words += draw.logicalOpticalMembraneStretch.map { UInt64($0.bitPattern) }
        }
        return digest(try JSONEncoder().encode(words))
    }
}
enum R141OwnedCheckpointStartup {
    static func select(primary: URL, reset: Bool, restore: (URL) throws -> Void,
                       onRefused: (Error, URL, URL) -> Void) throws -> (url: URL, restored: Bool) {
        let files = FileManager.default
        let directory = primary.deletingLastPathComponent()
        let stem = primary.deletingPathExtension().lastPathComponent + ".recovery"
        func recovery(_ number: Int) -> URL {
            directory.appendingPathComponent(number == 1 ? stem : "\(stem).\(number)").appendingPathExtension("json")
        }
        // The newest recovery is the working save. A refused file stays at its
        // original path, without falling back to an older session on restart.
        let entries = files.fileExists(atPath: directory.path) ? try files.contentsOfDirectory(atPath: directory.path) : []
        let prefix = stem + "."
        let suffix = ".json"
        let numbered = entries.compactMap { name -> Int? in
            guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return nil }
            let ordinal = name.dropFirst(prefix.count).dropLast(suffix.count)
            guard let number = Int(ordinal), number >= 2, String(number) == ordinal else { return nil }
            return number
        }
        let activeNumber = numbered.max() ?? (files.fileExists(atPath: recovery(1).path) ? 1 : 0)
        let active = activeNumber == 0 ? primary : recovery(activeNumber)
        guard !reset, files.fileExists(atPath: active.path) else { return (active, false) }
        do {
            try restore(active)
            return (active, true)
        } catch {
            let (nextNumber, overflow) = activeNumber.addingReportingOverflow(1)
            if overflow { throw error }
            let next = recovery(nextNumber)
            onRefused(error, active, next)
            return (next, false)
        }
    }
}
enum BalloonSpaceOpenDocument: Sendable {
    case world(Data)
    case materialCurves(MaterialCurveLibrary)
    case shapeDraft(CustomShapeDraftFile)

    enum OpenError: LocalizedError {
        case unsupported, wrongWorldType
        var errorDescription: String? {
            switch self {
            case .unsupported: return L("无法识别此 BalloonSpace 文件。")
            case .wrongWorldType: return L("这个文件不是世界存档。")
            }
        }
    }

    private struct Header: Decodable {
        let format: String?
        let schema: String?
        let version: Int?
        let frameDigest: String?

        enum CodingKeys: String, CodingKey { case format, schema, version, frameDigest }
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            format = try? values.decode(String.self, forKey: .format)
            schema = try? values.decode(String.self, forKey: .schema)
            version = try? values.decode(Int.self, forKey: .version)
            frameDigest = try? values.decode(String.self, forKey: .frameDigest)
        }

        var isWorld: Bool { schema == nil && format == nil && version != nil && frameDigest != nil }
    }

    static func read(_ url: URL, worldOnly: Bool = false) throws -> Self {
        guard url.isFileURL else { throw OpenError.unsupported }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if worldOnly { return .world(try worldData(url)) }
        let (file, suffix) = try BalloonSpaceDocumentLocation.fileAndSuffix(url)
        switch suffix {
        case R141WorldFile.fileExtension:
            return .world(try worldData(file))
        case MaterialCurveLibraryFile.filenameExtension:
            return .materialCurves(try MaterialCurveLibraryFile.readLibrary(file))
        case CustomShapeDraftFile.filenameExtension:
            return .shapeDraft(try CustomShapeDraftFile.read(from: file))
        case "json":
            let data = try R141WorldFile.read(file)
            let header = try JSONDecoder().decode(Header.self, from: data)
            if header.format == MaterialCurveLibrary.format {
                return .materialCurves(try MaterialCurveLibrary.read(data))
            }
            if header.schema == CustomShapeDraftFile.currentSchema {
                return .shapeDraft(try CustomShapeDraftFile.read(data, openedFrom: file.resolvingSymlinksInPath()))
            }
            if header.isWorld { return .world(data) }
            throw OpenError.unsupported
        default:
            throw OpenError.unsupported
        }
    }

    static func hasPortableDraftSuffix(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let suffix = (try? BalloonSpaceDocumentLocation.fileAndSuffix(url).1) ?? url.pathExtension.lowercased()
        return suffix == CustomShapeDraftFile.filenameExtension
    }

    static func worldData(_ url: URL) throws -> Data {
        let data = try R141WorldFile.read(url)
        guard (try? JSONDecoder().decode(Header.self, from: data))?.isWorld == true else {
            throw OpenError.wrongWorldType
        }
        return data
    }
}

enum R141WorldFile {
    static let fileExtension = "bssave"
    // The direct checkpoint contains a base64 World payload, with up to 200 bodies.
    private static let maximumBytes = 128 * 1024 * 1024

    static func read(_ url: URL) throws -> Data {
        let fileURL = try BalloonSpaceDocumentLocation.resolvingFinderAlias(url).resolvingSymlinksInPath()
        guard try fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        let file = try FileHandle(forReadingFrom: fileURL)
        defer { try? file.close() }
        var data = Data()
        while let chunk = try file.read(upToCount: min(1_048_576, maximumBytes + 1 - data.count)),
              !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= maximumBytes else { throw CocoaError(.fileReadTooLarge) }
        }
        return data
    }

    static func write(_ data: Data, to url: URL, protecting root: URL) throws {
        var relationship: FileManager.URLRelationship = .other
        try FileManager.default.getRelationship(&relationship, ofDirectoryAt: root,
            toItemAt: url.deletingLastPathComponent().resolvingSymlinksInPath())
        guard relationship == .other else {
            throw IPCError(L("此文件夹用于应用内部存档。请把世界副本保存到其他文件夹。"))
        }
        guard url.pathExtension.lowercased() == fileExtension else {
            throw IPCError(L("世界存档副本需要使用 .bssave 扩展名。"))
        }
        guard data.count <= maximumBytes else { throw CocoaError(.fileReadTooLarge) }
        try data.write(to: url, options: .atomic)
    }
}
