import Foundation

/// Explicit user selections only. This file points to immutable candidate revisions;
/// it never scans drafts or follows the candidate store's moving current pointer.
final class CustomShapeSelectedAssetsStore {
    private struct Record: Codable {
        let format: String
        var selections: [CustomShapeCandidateStore.Selection]
        var recoveredNames: [String: String]?

        mutating func update(_ incoming: [CustomShapeCandidateStore.Selection], recoveredNames names: [String: String]) {
            for selection in incoming {
                let key = selection.id.rawValue
                if let index = selections.firstIndex(where: { $0.id == selection.id }) {
                    if selections[index] != selection { recoveredNames?.removeValue(forKey: key) }
                    selections[index] = selection
                } else { selections.append(selection) }
                if let name = names[key] {
                    if recoveredNames == nil { recoveredNames = [:] }
                    recoveredNames?[key] = name
                }
            }
        }
    }
    private static let lock = NSLock()
    private static let format = "custom-shape-selected-assets-v1"
    private let url: URL
    private let candidates: CustomShapeCandidateStore
    private let historicalCandidates: CustomShapeCandidateStore?
    private let files: FileManager
    init(url: URL, candidates: CustomShapeCandidateStore, historicalCandidates: CustomShapeCandidateStore? = nil,
         files: FileManager = .default) {
        self.url = url; self.candidates = candidates; self.historicalCandidates = historicalCandidates; self.files = files
    }
    convenience init(root: URL) {
        let authoring = root.deletingLastPathComponent().appendingPathComponent("custom-shape-authoring", isDirectory: true)
        self.init(url: authoring.appendingPathComponent("selected-assets.json"),
                  candidates: CustomShapeCandidateStore(root: CustomShapeAuthoringProvider.candidateDirectory(in: root)),
                  historicalCandidates: CustomShapeCandidateStore(root: authoring.appendingPathComponent("candidates")))
    }
    /// The caller first checks any currently living body's existing content reference.
    /// Selection changes future startup choices, not an already instantiated body.
    func select(_ snapshot: CustomShapeCandidateStore.Snapshot) throws {
        try select([snapshot])
    }
    func select(_ snapshots: [CustomShapeCandidateStore.Snapshot], recoveredNames: [String: String] = [:]) throws {
        let selections = try snapshots.map { snapshot in
            do { return try candidates.selection(for: snapshot) }
            catch {
                if let historicalCandidates, let selection = try? historicalCandidates.selection(for: snapshot) {
                    return selection
                }
                throw error
            }
        }
        Self.lock.lock(); defer { Self.lock.unlock() }
        var record = try readRecord()
        record.update(selections, recoveredNames: recoveredNames)
        let parent = url.deletingLastPathComponent()
        try rejectSymbolicLink(parent)
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        try rejectSymbolicLink(parent); try rejectSymbolicLink(url)
        let bytes = try CustomShapeDigest.encode(record)
        try bytes.write(to: url, options: .atomic)
        guard try Data(contentsOf: url) == bytes else {
            throw CustomShapeCandidateStore.StoreError.readbackMismatch
        }
    }
    /// Selections whose candidate revision cannot be read are skipped and logged;
    /// the record and the candidate files are left as they are.
    func loadSelected() throws -> [CustomShapeCandidateStore.Snapshot] {
        Self.lock.lock(); defer { Self.lock.unlock() }
        return try readRecord().selections.compactMap { selection in
            do { return try load(selection) }
            catch {
                NSLog("BalloonSpace: 已选自定义形状 %@ 无法读取，本次启动跳过：%@", selection.id.rawValue, String(describing: error))
                return nil
            }
        }
    }
    private func load(_ selection: CustomShapeCandidateStore.Selection) throws -> CustomShapeCandidateStore.Snapshot {
        do { return try candidates.load(selection: selection) }
        catch {
            // An immutable selection verifies its revision and all file digests
            // under either location, including results selected in older versions.
            if let historicalCandidates, let snapshot = try? historicalCandidates.load(selection: selection) {
                return snapshot
            }
            throw error
        }
    }
    func loadRecoveredNames() throws -> [String: String] {
        Self.lock.lock(); defer { Self.lock.unlock() }
        return try readRecord().recoveredNames ?? [:]
    }
    private func readRecord() throws -> Record {
        try rejectSymbolicLink(url.deletingLastPathComponent()); try rejectSymbolicLink(url)
        guard files.fileExists(atPath: url.path) else { return Record(format: Self.format, selections: []) }
        let bytes = try Data(contentsOf: url)
        let record = try JSONDecoder().decode(Record.self, from: bytes)
        guard record.format == Self.format,
              Set(record.selections.map(\.id)).count == record.selections.count else {
            throw CustomShapeCandidateStore.StoreError.invalidRecord
        }
        return record
    }
    private func rejectSymbolicLink(_ path: URL) throws {
        guard files.fileExists(atPath: path.path) else { return }
        let attributes = try files.attributesOfItem(atPath: path.path)
        guard attributes[.type] as? FileAttributeType != .typeSymbolicLink else {
            throw CustomShapeCandidateStore.StoreError.invalidRecord
        }
    }
}
