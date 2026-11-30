import Foundation

/// Explicit user selections only. This file points to immutable candidate revisions;
/// it never scans drafts or follows the candidate store's moving current pointer.
final class CustomShapeSelectedAssetsStore {
    private struct Record: Codable {
        let format: String
        var selections: [CustomShapeCandidateStore.Selection]
    }
    private static let lock = NSLock()
    private static let format = "custom-shape-selected-assets-v1"
    private let url: URL
    private let candidates: CustomShapeCandidateStore
    private let files: FileManager
    init(url: URL, candidates: CustomShapeCandidateStore, files: FileManager = .default) {
        self.url = url; self.candidates = candidates; self.files = files
    }
    convenience init(root: URL) {
        let authoring = root.deletingLastPathComponent().appendingPathComponent("custom-shape-authoring", isDirectory: true)
        self.init(url: authoring.appendingPathComponent("selected-assets.json"),
                  candidates: CustomShapeCandidateStore(root: authoring.appendingPathComponent("candidates")))
    }
    /// The caller first checks any currently living body's existing content reference.
    /// Selection changes future startup choices, not an already instantiated body.
    func select(_ snapshot: CustomShapeCandidateStore.Snapshot) throws {
        try select([snapshot])
    }
    func select(_ snapshots: [CustomShapeCandidateStore.Snapshot]) throws {
        let selections = try snapshots.map { try candidates.selection(for: $0) }
        Self.lock.lock(); defer { Self.lock.unlock() }
        var record = try readRecord()
        for selection in selections {
            if let index = record.selections.firstIndex(where: { $0.id == selection.id }) {
                record.selections[index] = selection
            } else { record.selections.append(selection) }
        }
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
    func loadSelected() throws -> [CustomShapeCandidateStore.Snapshot] {
        Self.lock.lock(); defer { Self.lock.unlock() }
        return try readRecord().selections.map { try candidates.load(selection: $0) }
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
