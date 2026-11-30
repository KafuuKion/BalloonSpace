#if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
import Foundation
import CryptoKit
@testable import BalloonCore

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
        return supportedVersion && resources == self.resources &&
            (settings == currentSettings || (version == 3 && reconcileCurrentSettings))
    }

    func admittedMeshShapes(ordinary loaded: [String: String],
                            custom loadedCustom: [String: CustomShapeWorldAssetReference],
                            openingUserFile: Bool) throws -> Set<String> {
        var meshes = ordinaryResources ?? [:]
        let directUserFile = openingUserFile && version == 3 && worldState != nil
        if directUserFile {
            // Old saves list the entire installed catalog. Core will require the
            // verified subset below for every body and internally queued birth.
            meshes = meshes.filter { entry in
                guard entry.key.hasPrefix("custom:") else { return true }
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
        if directUserFile,
           let state = worldState,
           let savedMeshes = ordinaryResources,
           savedMeshes.keys.contains(where: { $0.hasPrefix("custom:") && !shapes.contains($0) }) {
            let usage = try JSONDecoder().decode(CheckpointShapeUsage.self, from: state)
            let needed = Set(usage.bodies.map(\.shape) + (usage.state?.births.map(\.shape) ?? []) + queuedBirthShapes)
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
        if directUserFile, let shape = queuedBirthShapes.first(where: { $0.isCustom && !shapes.contains($0.rawValue) }) {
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

    func reconcilingSettings(_ currentSettings: PhysicsSettings, after commands: [WorldCommand],
                             in world: PhysicsWorld) throws -> [WorldCommand] {
        guard version == 3, settings != currentSettings else { return commands }
        let update = WorldCommand.applySettings(currentSettings)
        try preflightOwnedRuntimeCommands([update])
        let next = commands + [update]
        _ = try OrdinaryMaterialCommandAdmission.project(next, from: world.ordinaryMaterialCommandState)
        return next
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
#if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
enum R141OwnedCheckpointStartup {
    static func select(primary: URL, reset: Bool, restore: (URL) throws -> Void,
                       onRefusedPrimary: (Error, URL) -> Void) throws -> (url: URL, restored: Bool) {
        // A recovery checkpoint becomes the working save once it exists.
        // The refused primary stays at its original path.
        let recovery = primary.deletingPathExtension()
            .appendingPathExtension("recovery").appendingPathExtension("json")
        if FileManager.default.fileExists(atPath: recovery.path) {
            if !reset { try restore(recovery) }
            return (recovery, !reset)
        }
        guard !reset, FileManager.default.fileExists(atPath: primary.path) else { return (primary, false) }
        do {
            try restore(primary)
            return (primary, true)
        } catch {
            onRefusedPrimary(error, recovery)
            return (recovery, false)
        }
    }
}
#endif
#if BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE
enum BalloonSpaceOpenDocument: Sendable {
    case world(Data)
    case materialCurves(Data)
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

    static func read(_ url: URL) throws -> Self {
        guard url.isFileURL else { throw OpenError.unsupported }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let file = try BalloonSpaceDocumentLocation.resolvingFinderAlias(url)
        let fileExtension = file.pathExtension
        let suffix = fileExtension.isEmpty ? file.resolvingSymlinksInPath().pathExtension : fileExtension
        switch suffix.lowercased() {
        case R141WorldFile.fileExtension:
            return .world(try worldData(file))
        case MaterialCurveLibraryFile.filenameExtension:
            return .materialCurves(try MaterialCurveLibraryFile.read(file))
        case CustomShapeDraftFile.filenameExtension:
            return .shapeDraft(try CustomShapeDraftFile.read(from: file))
        case "json":
            let data = try R141WorldFile.read(file)
            let header = try JSONDecoder().decode(Header.self, from: data)
            if header.format == MaterialCurveLibrary.format {
                _ = try MaterialCurveLibrary.read(data)
                return .materialCurves(data)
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
        guard relationship == .other, url.pathExtension.lowercased() == fileExtension else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        guard data.count <= maximumBytes else { throw CocoaError(.fileReadTooLarge) }
        try data.write(to: url, options: .atomic)
    }
}
#endif
#endif
