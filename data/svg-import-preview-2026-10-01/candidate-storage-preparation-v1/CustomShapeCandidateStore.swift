import Foundation

/// Root's 2026-10-01 candidate-only persistence decision. Explicit root, single-process
/// shared lock, immutable revisions and one atomic pointer. No AppSupport access, App hook,
/// schema-1 migration, registration eligibility, generator or certification implementation.
final class CustomShapeCandidateStore {
    typealias Bundle = CustomShapeCandidateBundle
    struct Request: Sendable {
        let id: CustomShapeID
        let sourceDraftRevision: UUID
        let sourceSHA256: String
        let options: CustomShapeImportOptions
        let generation: CustomShapeGeneration
        let dependencies: [Bundle.Dependency]
        let bundleSHA256: String
    }
    struct Snapshot: Equatable, Sendable {
        let revision: UUID
        let sourceDraftRevision: UUID
        let sourceSVG: Data
        let bundle: Bundle.Prepared
        var stage: Bundle.Stage { .integrityPrepared }
        var futureReport: Bundle.FutureReport { .pending }
        var semanticValidation: Bundle.SemanticValidation { .unvalidated }
    }
    enum StoreError: Error, Equatable {
        case missingCurrent, conflict, invalidRecord, requestMismatch, readbackMismatch
    }
    private static let writerLock = NSLock()
    private static let pointerFormat = "custom-shape-candidate-current-v1"
    private static let revisionFormat = "custom-shape-candidate-revision-v1"
    private struct Current: Codable {
        let format: String
        let id: CustomShapeID
        let revision: UUID
        let revisionSHA256: String
        let manifestSHA256: String
        let bundleSHA256: String
    }
    private struct Envelope: Codable {
        let format: String
        let id: CustomShapeID
        let revision: UUID
        let sourceDraftRevision: UUID
        let sourceSHA256: String
        let manifestSHA256: String
        let bundleSHA256: String
    }
    private struct Metadata {
        let current: Current
        let envelope: Envelope
        let manifestBytes: Data
        let manifest: Bundle.Manifest
    }
    let root: URL
    private let files: FileManager
    init(root: URL, files: FileManager = .default) { self.root = root; self.files = files }
    private func directory(_ id: CustomShapeID) -> URL { root.appendingPathComponent(id.uuid.uuidString.lowercased(), isDirectory: true) }
    private func revisions(_ id: CustomShapeID) -> URL { directory(id).appendingPathComponent("revisions", isDirectory: true) }
    private func revisionDirectory(_ id: CustomShapeID, _ revision: UUID) -> URL { revisions(id).appendingPathComponent(revision.uuidString.lowercased(), isDirectory: true) }
    private func pointer(_ id: CustomShapeID) -> URL { directory(id).appendingPathComponent("current.json") }

    /// New ID requires nil; replacement requires the last loaded candidate revision.
    /// Failed writes leave an unreferenced revision directory and retain the old pointer.
    @discardableResult
    func save(prepared: Bundle.Prepared, sourceSVG: Data, request: Request, expectedRevision: UUID?) throws -> Snapshot {
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        // Prepared's memberwise initializer is available inside the module. Ignore its
        // manifest object and verify the actual manifestBytes/files against the caller.
        let validated = try verify(prepared.manifestBytes, source: sourceSVG, request: request, bundleFiles: prepared.files)
        let currentURL = pointer(request.id)
        try checkOwnedDirectories(request.id)
        let previous: Metadata?
        if files.fileExists(atPath: currentURL.path) {
            previous = try metadataUnlocked(id: request.id)
            // Verify the existing revision with its stored bindings before replacing its
            // pointer. This is a private unlocked path, never a recursive public load().
            if let previous {
                let recipe = previous.manifest.recipe
                let oldRequest = Request(id: request.id, sourceDraftRevision: previous.envelope.sourceDraftRevision,
                                         sourceSHA256: previous.envelope.sourceSHA256, options: recipe.options,
                                         generation: recipe.generation, dependencies: recipe.dependencies,
                                         bundleSHA256: previous.current.bundleSHA256)
                _ = try snapshotUnlocked(metadata: previous, request: oldRequest)
            }
        } else { previous = nil }
        guard previous?.current.revision == expectedRevision else { throw StoreError.conflict }
        let revision = UUID()
        let destination = revisionDirectory(request.id, revision)
        guard !files.fileExists(atPath: destination.path) else { throw StoreError.conflict }
        let manifestHash = CustomShapeDigest.sha256(validated.manifestBytes)
        let envelope = Envelope(format: Self.revisionFormat, id: request.id, revision: revision,
                                sourceDraftRevision: request.sourceDraftRevision, sourceSHA256: request.sourceSHA256,
                                manifestSHA256: manifestHash, bundleSHA256: request.bundleSHA256)
        let envelopeBytes = try CustomShapeDigest.encode(envelope)
        let current = Current(format: Self.pointerFormat, id: request.id, revision: revision,
                              revisionSHA256: CustomShapeDigest.sha256(envelopeBytes),
                              manifestSHA256: manifestHash, bundleSHA256: request.bundleSHA256)
        try files.createDirectory(at: destination, withIntermediateDirectories: true)
        try checkOwnedDirectories(request.id)
        try rejectSymbolicLink(destination)
        try writeAndRead(sourceSVG, at: destination.appendingPathComponent("source.svg"))
        try writeAndRead(validated.manifestBytes, at: destination.appendingPathComponent("bundle.manifest.json"))
        for file in validated.files { try writeAndRead(file.bytes, at: destination.appendingPathComponent(file.relativePath)) }
        try writeAndRead(envelopeBytes, at: destination.appendingPathComponent("revision.json"))
        // Reopen every final file as a complete revision and run Bundle.verify again.
        let newMetadata = try metadataUnlocked(id: request.id, current: current)
        let snapshot = try snapshotUnlocked(metadata: newMetadata, request: request)
        try rejectSymbolicLink(currentURL)
        try CustomShapeDigest.encode(current).write(to: currentURL, options: .atomic)
        return snapshot
    }

    /// Read-only. Missing roots/current pointers never create a directory. The caller
    /// must provide current request/dependency bindings, including source draft revision.
    func load(request: Request) throws -> Snapshot {
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        return try snapshotUnlocked(metadata: metadataUnlocked(id: request.id), request: request)
    }

    private func metadataUnlocked(id: CustomShapeID, current supplied: Current? = nil) throws -> Metadata {
        try checkOwnedDirectories(id)
        let current: Current
        if let supplied { current = supplied } else {
            guard files.fileExists(atPath: pointer(id).path) else { throw StoreError.missingCurrent }
            let bytes = try read(pointer(id))
            current = try JSONDecoder().decode(Current.self, from: bytes)
            guard try CustomShapeDigest.encode(current) == bytes else { throw StoreError.invalidRecord }
        }
        guard current.format == Self.pointerFormat, current.id == id,
              validSHA(current.revisionSHA256), validSHA(current.manifestSHA256), validSHA(current.bundleSHA256) else { throw StoreError.invalidRecord }
        let destination = revisionDirectory(id, current.revision)
        try rejectSymbolicLink(destination)
        let envelopeBytes = try read(destination.appendingPathComponent("revision.json"))
        guard CustomShapeDigest.sha256(envelopeBytes) == current.revisionSHA256 else { throw StoreError.invalidRecord }
        let envelope = try JSONDecoder().decode(Envelope.self, from: envelopeBytes)
        guard try CustomShapeDigest.encode(envelope) == envelopeBytes,
              envelope.format == Self.revisionFormat, envelope.id == id, envelope.revision == current.revision,
              validSHA(envelope.sourceSHA256), envelope.manifestSHA256 == current.manifestSHA256,
              envelope.bundleSHA256 == current.bundleSHA256 else { throw StoreError.invalidRecord }
        let manifestBytes = try read(destination.appendingPathComponent("bundle.manifest.json"))
        guard CustomShapeDigest.sha256(manifestBytes) == current.manifestSHA256 else { throw StoreError.invalidRecord }
        let manifest = try JSONDecoder().decode(Bundle.Manifest.self, from: manifestBytes)
        guard manifest.id == id, manifest.sourceSHA256 == envelope.sourceSHA256,
              manifest.bundleSHA256 == current.bundleSHA256,
              manifest.files.allSatisfy({ $0.relativePath == $0.role.relativePath }) else { throw StoreError.invalidRecord }
        return Metadata(current: current, envelope: envelope, manifestBytes: manifestBytes, manifest: manifest)
    }
    private func snapshotUnlocked(metadata: Metadata, request: Request) throws -> Snapshot {
        let envelope = metadata.envelope
        guard envelope.id == request.id, envelope.sourceDraftRevision == request.sourceDraftRevision,
              envelope.sourceSHA256 == request.sourceSHA256, envelope.bundleSHA256 == request.bundleSHA256 else { throw StoreError.requestMismatch }
        let destination = revisionDirectory(request.id, envelope.revision)
        let source = try read(destination.appendingPathComponent("source.svg"))
        // Use enum-defined filenames, never descriptor.relativePath from disk. Bundle.verify
        // subsequently rejects any descriptor role/path/version/hash or byte-length drift.
        let bundleFiles = try metadata.manifest.files.map { descriptor in
            Bundle.File(role: descriptor.role, version: descriptor.version,
                        bytes: try read(destination.appendingPathComponent(descriptor.role.relativePath)))
        }
        let verified = try verify(metadata.manifestBytes, source: source, request: request, bundleFiles: bundleFiles)
        return Snapshot(revision: envelope.revision, sourceDraftRevision: envelope.sourceDraftRevision, sourceSVG: source, bundle: verified)
    }
    private func verify(_ bytes: Data, source: Data, request: Request, bundleFiles: [Bundle.File]) throws -> Bundle.Prepared {
        try Bundle.verify(manifestBytes: bytes, sourceSVG: source, expectedID: request.id,
                          expectedSourceSHA256: request.sourceSHA256, expectedOptions: request.options,
                          expectedGeneration: request.generation, expectedDependencies: request.dependencies,
                          expectedBundleSHA256: request.bundleSHA256, files: bundleFiles)
    }
    private func validSHA(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    private func checkOwnedDirectories(_ id: CustomShapeID) throws {
        for url in [root, directory(id), revisions(id)] { try rejectSymbolicLink(url) }
    }
    private func rejectSymbolicLink(_ url: URL) throws {
        do {
            let attributes = try files.attributesOfItem(atPath: url.path)
            if attributes[.type] as? FileAttributeType == .typeSymbolicLink { throw StoreError.invalidRecord }
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) {
            // A missing owned path is allowed during preparation; load handles absence.
        }
    }
    private func read(_ url: URL) throws -> Data {
        try rejectSymbolicLink(url)
        return try Data(contentsOf: url)
    }
    private func writeAndRead(_ bytes: Data, at url: URL) throws {
        try rejectSymbolicLink(url)
        try bytes.write(to: url, options: .atomic)
        let actual = try read(url)
        guard actual == bytes, CustomShapeDigest.sha256(actual) == CustomShapeDigest.sha256(bytes) else { throw StoreError.readbackMismatch }
    }
}
