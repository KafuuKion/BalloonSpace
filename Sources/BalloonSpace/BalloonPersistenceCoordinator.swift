import AppKit
import Foundation
import UniformTypeIdentifiers
import BalloonCore

/// Clean v3 world session archive (`version = 3`) with graceful fallback from legacy `WorldPersistence.SavedWorld`.
struct WorldSessionArchive: Codable, Equatable {
    struct BalloonEntry: Codable, Equatable {
        var shape: String
        var color: BalloonColor
        var decor: BalloonDecor
        var x: Double
        var y: Double
        var fill: Double
        var species: GasSpecies
        var tied: Bool
        var autoInflating: Bool
        var layer: BalloonLayer
        var layerIsExplicit: Bool
        var retreatDisabled: Bool
        var neckSoftnessOverride: Double?
        var neckSoftnessDefault: Double
        var sizeScale: Double
        var sizeMultiplier: Double
    }

    struct ConnectionEntry: Codable, Equatable {
        var kind: String
        var indexA: Int
        var indexB: Int?
        var memberIndices: [Int]?
        var windowID: Int?
        var windowEdge: WindowEdge?
        var windowEdgeT: Double?
        var windowLocalX: Double?
        var windowLocalY: Double?
    }

    var version: Int = 3
    var savedAt: Date = Date()
    var balloons: [BalloonEntry] = []
    var connections: [ConnectionEntry] = []
    var nextGasSpeciesID: String = GasSpecies.air.rawValue
    var customAssetReferences: [String: CustomShapeWorldAssetReference]? = nil
}

/// Compatibility shim keeping `OperationalPreferenceTests` passing cleanly.
enum R141OwnedSession {
    static func applyingPreferenceEdits(_ updated: AppSettings, replacing prior: AppSettings?,
                                        to project: PhysicsSettings) -> PhysicsSettings {
        BalloonPersistenceCoordinator.applyingPreferenceEdits(updated, replacing: prior, to: project)
    }

    static func overlayReferences(_ settings: AppSettings) -> [String: [UUID]] {
        settings.shapeOverlays.mapValues { $0.slots.map(\.id) }
    }

    static func remapDecor(_ decor: BalloonDecor, shape: String,
                           references: [String: [UUID]], settings: AppSettings) throws -> BalloonDecor {
        guard !decor.slots.isEmpty else { return decor }
        guard let prior = references[shape], decor.slots.allSatisfy({ Int($0) < prior.count }) else {
            throw NC7StorageFailure(operation: "decor-restore", reason: "Invalid saved slot identity")
        }
        let current = settings.shapeOverlays[shape]?.slots.map(\.id) ?? []
        var map: [Int: Int?] = [:]
        for (index, id) in prior.enumerated() { map[index] = current.firstIndex(of: id) }
        return OverlaySlotEditor.remapDecor(decor, using: map)
    }
}

enum BalloonWorldFile {
    static let fileExtension = "bssave"
    private static let maximumBytes = 128 * 1024 * 1024

    static func read(_ url: URL) throws -> Data {
        let fileURL = try BalloonSpaceDocumentLocation.resolvingFinderAlias(url).resolvingSymlinksInPath()
        guard try fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        let file = try FileHandle(forReadingFrom: fileURL)
        defer { try? file.close() }
        var data = Data()
        while let chunk = try file.read(upToCount: min(1_048_576, maximumBytes + 1 - data.count)), !chunk.isEmpty {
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

typealias R141WorldFile = BalloonWorldFile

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
    }

    static func read(_ url: URL, worldOnly: Bool = false) throws -> Self {
        guard url.isFileURL else { throw OpenError.unsupported }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if worldOnly { return .world(try worldData(url)) }
        let (file, suffix) = try BalloonSpaceDocumentLocation.fileAndSuffix(url)
        switch suffix {
        case BalloonWorldFile.fileExtension:
            return .world(try worldData(file))
        case MaterialCurveLibraryFile.filenameExtension:
            return .materialCurves(try MaterialCurveLibraryFile.readLibrary(file))
        case CustomShapeDraftFile.filenameExtension:
            return .shapeDraft(try CustomShapeDraftFile.read(from: file))
        case "json":
            let data = try BalloonWorldFile.read(file)
            if let header = try? JSONDecoder().decode(Header.self, from: data) {
                if header.format == MaterialCurveLibrary.format {
                    return .materialCurves(try MaterialCurveLibrary.read(data))
                }
                if header.schema == CustomShapeDraftFile.currentSchema {
                    return .shapeDraft(try CustomShapeDraftFile.read(data, openedFrom: file.resolvingSymlinksInPath()))
                }
                if header.version != nil { return .world(data) }
            }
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
        let data = try BalloonWorldFile.read(url)
        let decoder = JSONDecoder()
        if (try? decoder.decode(WorldSessionArchive.self, from: data)) != nil
            || (try? decoder.decode(WorldPersistence.SavedWorld.self, from: data)) != nil {
            return data
        }
        throw OpenError.wrongWorldType
    }
}

/// Owns V3 world session persistence (`world-v3.json`), legacy fallback migration, 60s autosave,
/// Finder `.bssave`/`.bscurve`/`.bsshape` open queue, and incremental `PhysicsSettings` diffs.
final class BalloonPersistenceCoordinator {
    static let worldFileType = UTType(exportedAs: "dev.kion.balloonspace.world-save", conformingTo: .json)

    private let ioQueue = DispatchQueue(label: "dev.kion.balloonspace.persistence", qos: .utility)
    private let archiveURL: URL
    private var autosaveTimer: Timer?
    private var queuedOpenURLs: [URL] = []

    init(directory: URL? = nil) {
        let dir = directory ?? NC7StableCheckpoint.rootURL
        self.archiveURL = dir.appendingPathComponent("world-v3.json")
    }

    // MARK: - Preference Diffing

    static func applyingPreferenceEdits(_ updated: AppSettings, replacing prior: AppSettings?,
                                        to project: PhysicsSettings) -> PhysicsSettings {
        let previous = prior.map { NC7AppliedSettings.physics($0) }
        var preferences = NC7AppliedSettings.physics(updated,
            over: previous == nil ? PhysicsSettings() : project, replacing: previous)
        if let prior {
            let mappedUpdated = NC7AppliedSettings.physics(updated).customGases
            let oldByName = Dictionary(uniqueKeysWithValues: prior.customGases.map { ($0.name, $0) })
            let newByName = Dictionary(uniqueKeysWithValues: updated.customGases.map { ($0.name, $0) })
            let changedNames = Set(oldByName.keys).union(newByName.keys).filter { oldByName[$0] != newByName[$0] }
            preferences.customGases = project.customGases.filter { !changedNames.contains($0.id) }
                + mappedUpdated.filter { changedNames.contains($0.id) }
        } else {
            let existing = Set(project.customGases.map(\.id))
            let mappedUpdated = NC7AppliedSettings.physics(updated).customGases
            preferences.customGases = project.customGases + mappedUpdated.filter { !existing.contains($0.id) }
        }
        return preferences
    }

    // MARK: - Encode / Decode

    static func archive(from snapshot: WorldSnapshot, windows: [WindowObstacle] = []) -> WorldSessionArchive {
        var indexByID: [BalloonID: Int] = [:]
        var balloons: [WorldSessionArchive.BalloonEntry] = []
        balloons.reserveCapacity(snapshot.balloons.count)
        for b in snapshot.balloons {
            indexByID[b.id] = balloons.count
            balloons.append(WorldSessionArchive.BalloonEntry(
                shape: b.shape.rawValue,
                color: b.color,
                decor: b.decor,
                x: Double(b.centroid.x),
                y: Double(b.centroid.y),
                fill: b.fillRatio,
                species: b.dominantSpecies,
                tied: b.nozzle.isTied,
                autoInflating: b.isAutoInflating,
                layer: b.layer,
                layerIsExplicit: b.layerIsExplicit,
                retreatDisabled: b.retreatDisabled,
                neckSoftnessOverride: b.neckSoftnessOverride,
                neckSoftnessDefault: b.neckSoftnessDefault,
                sizeScale: b.sizeScale,
                sizeMultiplier: b.sizeMultiplier
            ))
        }

        var conns: [WorldSessionArchive.ConnectionEntry] = snapshot.connections.compactMap { c in
            guard let a = indexByID[c.balloonA] else { return nil }
            switch c.kind {
            case .rubberBandBalloon:
                guard let bID = c.balloonB, let b = indexByID[bID] else { return nil }
                return .init(kind: c.kind.rawValue, indexA: a, indexB: b, memberIndices: nil,
                             windowID: nil, windowEdge: nil, windowEdgeT: nil, windowLocalX: nil, windowLocalY: nil)
            case .rubberBandWindow:
                guard let winID = c.windowID else { return nil }
                if let anchor = c.windowEdgeAnchor, anchor.isValid {
                    return .init(kind: c.kind.rawValue, indexA: a, indexB: nil, memberIndices: nil,
                                 windowID: winID, windowEdge: anchor.edge, windowEdgeT: anchor.t,
                                 windowLocalX: nil, windowLocalY: nil)
                }
                guard let w = windows.first(where: { $0.id == winID }) else { return nil }
                return .init(kind: c.kind.rawValue, indexA: a, indexB: nil, memberIndices: nil,
                             windowID: winID, windowEdge: nil, windowEdgeT: nil,
                             windowLocalX: Double(c.endpointB.x) - w.frame.x,
                             windowLocalY: Double(c.endpointB.y) - w.frame.y)
            }
        }
        for grp in snapshot.sharedNozzleNodes {
            let members = grp.members.compactMap { indexByID[$0] }
            guard members.count >= 2 else { continue }
            conns.append(.init(kind: "sharedNozzle", indexA: members[0], indexB: members[1],
                              memberIndices: members, windowID: nil, windowEdge: nil, windowEdgeT: nil,
                              windowLocalX: nil, windowLocalY: nil))
        }

        return WorldSessionArchive(
            version: 3,
            savedAt: Date(),
            balloons: balloons,
            connections: conns,
            nextGasSpeciesID: snapshot.ordinaryNextGasSpeciesID ?? GasSpecies.air.rawValue
        )
    }

    static func restoreCommands(from archive: WorldSessionArchive, limit: Int) -> [WorldCommand] {
        var cmds: [WorldCommand] = []
        if let species = GasSpecies(rawValue: archive.nextGasSpeciesID) {
            cmds.append(.setNextGas(species: species))
        }
        for b in archive.balloons.prefix(max(0, limit)) {
            let shape = BalloonShape(rawValue: b.shape) ?? .round
            cmds.append(.restoreBalloon(
                shape: shape,
                color: b.color,
                position: Vector2(x: b.x, y: b.y),
                fill: b.fill,
                species: b.species,
                tied: b.tied,
                autoInflating: b.autoInflating,
                layer: b.layer,
                decor: b.decor,
                layerIsExplicit: b.layerIsExplicit,
                retreatDisabled: b.retreatDisabled,
                neckSoftnessOverride: b.neckSoftnessOverride,
                neckSoftnessDefault: b.neckSoftnessDefault,
                sizeScale: b.sizeScale,
                sizeMultiplier: b.sizeMultiplier
            ))
        }
        return cmds
    }

    func loadArchive() -> WorldSessionArchive? {
        ioQueue.sync {
            if let data = try? Data(contentsOf: archiveURL),
               let archive = try? JSONDecoder().decode(WorldSessionArchive.self, from: data) {
                return archive
            }
            if let legacy = WorldPersistence.shared.load() {
                let converted = legacy.balloons.map { b in
                    WorldSessionArchive.BalloonEntry(
                        shape: b.shape,
                        color: b.color,
                        decor: b.decor ?? .none,
                        x: b.x,
                        y: b.y,
                        fill: b.fill,
                        species: b.species,
                        tied: b.tied,
                        autoInflating: b.autoInflating,
                        layer: BalloonLayer(rawValue: b.layer) ?? .normal,
                        layerIsExplicit: b.layerIsExplicit ?? false,
                        retreatDisabled: b.retreatDisabled ?? false,
                        neckSoftnessOverride: b.neckSoftnessOverride,
                        neckSoftnessDefault: b.neckSoftnessDefault ?? 50,
                        sizeScale: b.sizeScale ?? 1.0,
                        sizeMultiplier: b.sizeMultiplier ?? 1.0
                    )
                }
                return WorldSessionArchive(
                    version: 3,
                    savedAt: legacy.savedAt,
                    balloons: converted,
                    connections: legacy.connections.map {
                        .init(kind: $0.kind, indexA: $0.indexA, indexB: $0.indexB,
                              memberIndices: $0.memberIndices, windowID: $0.windowID,
                              windowEdge: $0.windowEdge, windowEdgeT: $0.windowEdgeT,
                              windowLocalX: $0.windowLocalX, windowLocalY: $0.windowLocalY)
                    },
                    nextGasSpeciesID: legacy.nextGasSpeciesID ?? GasSpecies.air.rawValue
                )
            }
            return nil
        }
    }

    func startupCommands(settings: AppSettings, availableShapes: [BalloonShape],
                         resolveDecor: (BalloonShape) -> BalloonDecor,
                         random: inout RandomSource) -> [WorldCommand] {
        if !settings.resetCountOnLaunch, let archive = loadArchive(), !archive.balloons.isEmpty {
            return Self.restoreCommands(from: archive, limit: settings.maxBalloonCount)
        }
        let count = max(0, min(settings.defaultBalloonCount, settings.maxBalloonCount))
        guard count > 0, !availableShapes.isEmpty else { return [] }
        let colors = settings.colors.map(\.balloonColor)
        return (0..<count).map { _ in
            let s = availableShapes[random.nextInt(below: availableShapes.count)]
            let c = colors.isEmpty ? .ice : colors[random.nextInt(below: colors.count)]
            return .addBalloon(shape: s, color: c, decor: resolveDecor(s), count: 1)
        }
    }

    func saveNow(snapshot: WorldSnapshot?, windows: [WindowObstacle]) {
        guard let snapshot else { return }
        let archive = Self.archive(from: snapshot, windows: windows)
        let url = archiveURL
        ioQueue.sync {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            guard let data = try? encoder.encode(archive) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    func scheduleAutosave(interval: TimeInterval = 60, provider: @escaping () -> (WorldSnapshot?, [WindowObstacle])) {
        autosaveTimer?.invalidate()
        autosaveTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            let (snap, windows) = provider()
            self?.saveNow(snapshot: snap, windows: windows)
        }
    }

    func stopAutosave() {
        autosaveTimer?.invalidate()
        autosaveTimer = nil
    }

    func queueDocumentOpens(_ urls: [URL]) {
        queuedOpenURLs.append(contentsOf: urls)
    }

    func drainQueuedDocumentOpens() -> [URL] {
        defer { queuedOpenURLs.removeAll() }
        return queuedOpenURLs
    }
}
