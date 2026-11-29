import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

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
        let stage: Bundle.Stage
        init(id: CustomShapeID, sourceDraftRevision: UUID, sourceSHA256: String,
             options: CustomShapeImportOptions, generation: CustomShapeGeneration,
             dependencies: [Bundle.Dependency], bundleSHA256: String,
             stage: Bundle.Stage = .integrityPrepared) {
            self.id = id; self.sourceDraftRevision = sourceDraftRevision
            self.sourceSHA256 = sourceSHA256; self.options = options; self.generation = generation
            self.dependencies = dependencies; self.bundleSHA256 = bundleSHA256; self.stage = stage
        }
    }
    struct Snapshot: Equatable, Sendable {
        let revision: UUID
        let sourceDraftRevision: UUID
        let sourceSVG: Data
        let bundle: Bundle.Prepared
        var stage: Bundle.Stage { bundle.manifest.stage }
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
        let directory: URL
        let current: Current
        let envelope: Envelope
        let manifestBytes: Data
        let manifest: Bundle.Manifest
    }
    let root: URL
    private let files: FileManager
    /// Deterministic read-growth test seam; production callers leave this nil.
    private let afterBoundedRead: (@Sendable (URL) throws -> Void)?
    init(root: URL, files: FileManager = .default, afterBoundedRead: (@Sendable (URL) throws -> Void)? = nil) {
        self.root = root; self.files = files; self.afterBoundedRead = afterBoundedRead
    }
    private func directory(_ id: CustomShapeID) -> URL { root.appendingPathComponent(id.uuid.uuidString.lowercased(), isDirectory: true) }
    private func revisions(_ id: CustomShapeID) -> URL { directory(id).appendingPathComponent("revisions", isDirectory: true) }
    private func revisionDirectory(_ id: CustomShapeID, _ revision: UUID) -> URL { revisions(id).appendingPathComponent(revision.uuidString.lowercased(), isDirectory: true) }
    private func pointer(_ id: CustomShapeID) -> URL { directory(id).appendingPathComponent("current.json") }

    /// New ID requires nil; replacement requires the last loaded candidate revision.
    /// Failed writes leave an unreferenced revision directory and retain the old pointer.
    @discardableResult
    func save(prepared: Bundle.Prepared, sourceSVG: Data, request: Request, expectedRevision: UUID?, beforePublishing: (() throws -> Void)? = nil) throws -> Snapshot {
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY && !BALLOONSPACE_SVG_FUTURE
        guard request.stage == .integrityPrepared else {
            throw CustomShapeError.invalidInput("稳定专用存档不支持未来生成候选")
        }
        #endif
        // Prepared's memberwise initializer is available inside the module. Ignore its
        // manifest object and verify the actual manifestBytes/files against the caller.
        let validated = try verify(prepared.manifestBytes, source: sourceSVG, request: request, bundleFiles: prepared.files)
        let currentURL = pointer(request.id)
        try checkOwnedDirectories(request.id)
        let previous: Metadata?
        if files.fileExists(atPath: currentURL.path) {
            previous = try metadataUnlocked(id: request.id, boundedGeneratedRead: request.stage == .generatedUncertified)
            // Verify the existing revision with its stored bindings before replacing its
            // pointer. This is a private unlocked path, never a recursive public load().
            if let previous {
                let recipe = previous.manifest.recipe
                let oldRequest = Request(id: request.id, sourceDraftRevision: previous.envelope.sourceDraftRevision,
                                         sourceSHA256: previous.envelope.sourceSHA256, options: recipe.options,
                                         generation: recipe.generation, dependencies: recipe.dependencies,
                                         bundleSHA256: previous.current.bundleSHA256, stage: previous.manifest.stage)
                _ = try snapshotUnlocked(metadata: previous, request: oldRequest, boundedGeneratedRead: request.stage == .generatedUncertified)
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
        let generated = request.stage == .generatedUncertified
        try writeAndRead(sourceSVG, at: destination.appendingPathComponent("source.svg"), maximum: generated ? 100_000 : nil)
        try writeAndRead(validated.manifestBytes, at: destination.appendingPathComponent("bundle.manifest.json"), maximum: generated ? 1024 * 1024 : nil)
        guard !generated || Bundle.fitsGeneratedPayload(validated.files.map { $0.bytes.count }) else { throw StoreError.invalidRecord }
        for file in validated.files {
            try writeAndRead(file.bytes, at: destination.appendingPathComponent(file.relativePath),
                             maximum: generated ? file.bytes.count : nil)
        }
        try writeAndRead(envelopeBytes, at: destination.appendingPathComponent("revision.json"), maximum: generated ? 4 * 1024 : nil)
        // Reopen every final file as a complete revision and run Bundle.verify again.
        let newMetadata = try metadataUnlocked(id: request.id, current: current, boundedGeneratedRead: request.stage == .generatedUncertified)
        let snapshot = try snapshotUnlocked(metadata: newMetadata, request: request, boundedGeneratedRead: request.stage == .generatedUncertified)
        try rejectSymbolicLink(currentURL)
        let currentBytes = try CustomShapeDigest.encode(current)
        try beforePublishing?()
        try currentBytes.write(to: currentURL, options: .atomic)
        return snapshot
    }

    /// Read-only. Missing roots/current pointers never create a directory. The caller
    /// must provide current request/dependency bindings, including source draft revision.
    func load(request: Request) throws -> Snapshot {
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        return try snapshotUnlocked(metadata: metadataUnlocked(id: request.id, boundedGeneratedRead: request.stage == .generatedUncertified), request: request, boundedGeneratedRead: request.stage == .generatedUncertified)
    }

    /// Reopen a verified prior generated result for this shape and provider. The UI
    /// separately labels an older draft binding, and uses its revision for replacement.
    /// Uses the same metadata/readback path and never creates a second source pointer.
    func loadGenerated(draft: CustomShapeRecord, dependencies: [Bundle.Dependency], previousDependencies: [[Bundle.Dependency]] = []) throws -> Snapshot? {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY && !BALLOONSPACE_SVG_FUTURE
        throw CustomShapeError.invalidInput("稳定专用NC7检查点不支持未来生成候选。")
        #else
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        guard files.fileExists(atPath: pointer(draft.id).path) else { return nil }
        let metadata = try metadataUnlocked(id: draft.id, boundedGeneratedRead: true)
        let manifest = metadata.manifest
        guard manifest.stage == .generatedUncertified else { throw StoreError.requestMismatch }
        let recorded = manifest.recipe.dependencies
        guard recorded == dependencies || previousDependencies.contains(recorded) else { throw StoreError.requestMismatch }
        return try snapshotUnlocked(metadata: metadata, request: Request(id: draft.id, sourceDraftRevision: metadata.envelope.sourceDraftRevision,
            sourceSHA256: manifest.sourceSHA256, options: manifest.recipe.options, generation: manifest.recipe.generation, dependencies: recorded, bundleSHA256: manifest.bundleSHA256, stage: .generatedUncertified), boundedGeneratedRead: true)
        #endif
    }

    /// An explicit selected immutable revision, independent of current.json.
    struct Selection: Codable, Equatable, Sendable {
        let id: CustomShapeID
        let revision: UUID
        let revisionSHA256: String
        let manifestSHA256: String
        let bundleSHA256: String
    }
    func selection(for snapshot: Snapshot) throws -> Selection {
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        let id = snapshot.bundle.manifest.id
        try checkOwnedDirectories(id)
        let destination = revisionDirectory(id, snapshot.revision)
        try rejectSymbolicLink(destination)
        let bytes = try read(destination.appendingPathComponent("revision.json"), maximum: 4 * 1024)
        let selection = Selection(id: id, revision: snapshot.revision,
            revisionSHA256: CustomShapeDigest.sha256(bytes),
            manifestSHA256: CustomShapeDigest.sha256(snapshot.bundle.manifestBytes),
            bundleSHA256: snapshot.bundle.manifest.bundleSHA256)
        let actual = try loadSelectionUnlocked(selection)
        guard actual == snapshot else { throw StoreError.requestMismatch }
        return selection
    }
    func load(selection: Selection) throws -> Snapshot {
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        return try loadSelectionUnlocked(selection)
    }
    /// A World carries the immutable revision locator and the exact source/mesh content.
    func loadForWorld(_ reference: CustomShapeWorldAssetReference, fromRevision folderOverride: URL? = nil) throws -> Snapshot {
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        guard let id = CustomShapeID(rawValue: reference.shapeID) else { throw StoreError.requestMismatch }
        if folderOverride == nil { try checkOwnedDirectories(id) }
        let folder = folderOverride ?? revisionDirectory(id, reference.candidateRevision)
        try rejectSymbolicLink(folder)
        let bytes = try read(folder.appendingPathComponent("revision.json"), maximum: 4 * 1024)
        let envelope = try JSONDecoder().decode(Envelope.self, from: bytes)
        let snapshot = try loadSelectionUnlocked(.init(
            id: id, revision: reference.candidateRevision, revisionSHA256: CustomShapeDigest.sha256(bytes),
            manifestSHA256: envelope.manifestSHA256, bundleSHA256: envelope.bundleSHA256), in: folderOverride)
        let manifest = snapshot.bundle.manifest
        guard manifest.sourceSHA256 == reference.sourceSHA256, manifest.assetSHA256 == reference.assetSHA256 else {
            throw StoreError.requestMismatch
        }
        return snapshot
    }

    /// Keep a verified backup revision without replacing any current authoring result.
    func retainWorldBackup(_ snapshot: Snapshot) throws {
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        let manifest = snapshot.bundle.manifest
        let id = manifest.id
        try checkOwnedDirectories(id)
        let destination = revisionDirectory(id, snapshot.revision)
        try rejectSymbolicLink(destination)
        let manifestHash = CustomShapeDigest.sha256(snapshot.bundle.manifestBytes)
        let envelope = Envelope(format: Self.revisionFormat, id: id, revision: snapshot.revision,
            sourceDraftRevision: snapshot.sourceDraftRevision, sourceSHA256: manifest.sourceSHA256,
            manifestSHA256: manifestHash, bundleSHA256: manifest.bundleSHA256)
        let bytes = try CustomShapeDigest.encode(envelope)
        let selection = Selection(id: id, revision: snapshot.revision, revisionSHA256: CustomShapeDigest.sha256(bytes),
            manifestSHA256: manifestHash, bundleSHA256: manifest.bundleSHA256)
        if files.fileExists(atPath: destination.path) {
            guard try loadSelectionUnlocked(selection) == snapshot else { throw StoreError.conflict }
            return
        }

        let staging = revisions(id).appendingPathComponent(".restore-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { if files.fileExists(atPath: staging.path) { try? files.removeItem(at: staging) } }
        try checkOwnedDirectories(id)
        try writeAndRead(bytes, at: staging.appendingPathComponent("revision.json"), maximum: 4 * 1024)
        try writeAndRead(snapshot.bundle.manifestBytes, at: staging.appendingPathComponent("bundle.manifest.json"), maximum: 1024 * 1024)
        try writeAndRead(snapshot.sourceSVG, at: staging.appendingPathComponent("source.svg"), maximum: 100_000)
        for file in snapshot.bundle.files {
            try writeAndRead(file.bytes, at: staging.appendingPathComponent(file.role.relativePath), maximum: file.bytes.count)
        }
        guard try loadSelectionUnlocked(selection, in: staging) == snapshot else { throw StoreError.readbackMismatch }
        try files.moveItem(at: staging, to: destination)
    }

    private func loadSelectionUnlocked(_ selection: Selection, in folder: URL? = nil) throws -> Snapshot {
        let current = Current(format: Self.pointerFormat, id: selection.id, revision: selection.revision,
            revisionSHA256: selection.revisionSHA256, manifestSHA256: selection.manifestSHA256,
            bundleSHA256: selection.bundleSHA256)
        let metadata = try metadataUnlocked(id: selection.id, current: current, boundedGeneratedRead: true, in: folder)
        let manifest = metadata.manifest
        return try snapshotUnlocked(metadata: metadata, request: Request(id: selection.id,
            sourceDraftRevision: metadata.envelope.sourceDraftRevision,
            sourceSHA256: manifest.sourceSHA256, options: manifest.recipe.options,
            generation: manifest.recipe.generation, dependencies: manifest.recipe.dependencies,
            bundleSHA256: manifest.bundleSHA256, stage: manifest.stage), boundedGeneratedRead: true)
    }

    private func metadataUnlocked(id: CustomShapeID, current supplied: Current? = nil,
                                  boundedGeneratedRead: Bool = false, in folder: URL? = nil) throws -> Metadata {
        if folder == nil { try checkOwnedDirectories(id) }
        let current: Current
        if let supplied { current = supplied } else {
            guard files.fileExists(atPath: pointer(id).path) else { throw StoreError.missingCurrent }
            let bytes = try read(pointer(id), maximum: boundedGeneratedRead ? 4 * 1024 : nil)
            current = try JSONDecoder().decode(Current.self, from: bytes)
            guard try CustomShapeDigest.encode(current) == bytes else { throw StoreError.invalidRecord }
        }
        guard current.format == Self.pointerFormat, current.id == id,
              validSHA(current.revisionSHA256), validSHA(current.manifestSHA256), validSHA(current.bundleSHA256) else { throw StoreError.invalidRecord }
        let destination = folder ?? revisionDirectory(id, current.revision)
        try rejectSymbolicLink(destination)
        let envelopeBytes = try read(destination.appendingPathComponent("revision.json"), maximum: boundedGeneratedRead ? 4 * 1024 : nil)
        guard CustomShapeDigest.sha256(envelopeBytes) == current.revisionSHA256 else { throw StoreError.invalidRecord }
        let envelope = try JSONDecoder().decode(Envelope.self, from: envelopeBytes)
        guard try CustomShapeDigest.encode(envelope) == envelopeBytes,
              envelope.format == Self.revisionFormat, envelope.id == id, envelope.revision == current.revision,
              validSHA(envelope.sourceSHA256), envelope.manifestSHA256 == current.manifestSHA256,
              envelope.bundleSHA256 == current.bundleSHA256 else { throw StoreError.invalidRecord }
        let manifestBytes = try read(destination.appendingPathComponent("bundle.manifest.json"), maximum: boundedGeneratedRead ? 1024 * 1024 : nil)
        guard CustomShapeDigest.sha256(manifestBytes) == current.manifestSHA256 else { throw StoreError.invalidRecord }
        let manifest = try JSONDecoder().decode(Bundle.Manifest.self, from: manifestBytes)
        guard manifest.id == id, manifest.sourceSHA256 == envelope.sourceSHA256,
              manifest.bundleSHA256 == current.bundleSHA256,
              manifest.files.allSatisfy({ $0.relativePath == $0.role.relativePath }) else { throw StoreError.invalidRecord }
        return Metadata(directory: destination, current: current, envelope: envelope, manifestBytes: manifestBytes, manifest: manifest)
    }
    private func snapshotUnlocked(metadata: Metadata, request: Request, boundedGeneratedRead: Bool = false) throws -> Snapshot {
        let envelope = metadata.envelope
        guard envelope.id == request.id, envelope.sourceDraftRevision == request.sourceDraftRevision,
              envelope.sourceSHA256 == request.sourceSHA256, envelope.bundleSHA256 == request.bundleSHA256 else { throw StoreError.requestMismatch }
        // Bound the number of reads as well as each file's bytes. Reuse the bundle's
        // four-role contract before mapping untrusted descriptors to any payload.
        // Legacy v1 keeps its existing validation order.
        if boundedGeneratedRead || request.stage == .generatedUncertified || metadata.manifest.stage == .generatedUncertified {
            try Bundle.validateRoles(metadata.manifest.files.map(\.role))
        }
        guard !boundedGeneratedRead || Bundle.fitsGeneratedPayload(metadata.manifest.files.map(\.byteCount)) else {
            throw StoreError.invalidRecord
        }
        let destination = metadata.directory
        let source = try read(destination.appendingPathComponent("source.svg"), maximum: boundedGeneratedRead ? 100_000 : nil)
        // Use enum-defined filenames, never descriptor.relativePath from disk. Bundle.verify
        // subsequently rejects any descriptor role/path/version/hash or byte-length drift.
        let bundleFiles = try metadata.manifest.files.map { descriptor in
            let bytes = try read(destination.appendingPathComponent(descriptor.role.relativePath),
                                 maximum: boundedGeneratedRead ? descriptor.byteCount : nil)
            guard !boundedGeneratedRead || bytes.count == descriptor.byteCount else { throw StoreError.invalidRecord }
            return Bundle.File(role: descriptor.role, version: descriptor.version, bytes: bytes)
        }
        let verified = try verify(metadata.manifestBytes, source: source, request: request, bundleFiles: bundleFiles)
        return Snapshot(revision: envelope.revision, sourceDraftRevision: envelope.sourceDraftRevision, sourceSVG: source, bundle: verified)
    }
    private func verify(_ bytes: Data, source: Data, request: Request, bundleFiles: [Bundle.File]) throws -> Bundle.Prepared {
        try Bundle.verify(manifestBytes: bytes, sourceSVG: source, expectedID: request.id,
                          expectedSourceSHA256: request.sourceSHA256, expectedOptions: request.options,
                          expectedGeneration: request.generation, expectedDependencies: request.dependencies,
                          expectedBundleSHA256: request.bundleSHA256, files: bundleFiles, expectedStage: request.stage)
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
    private func read(_ url: URL, maximum: Int? = nil) throws -> Data {
        try rejectSymbolicLink(url)
        guard let maximum else { return try Data(contentsOf: url) }
        // Inspect the descriptor we actually read. NOFOLLOW rejects a replaced final
        // symlink; NONBLOCK lets a replaced FIFO be rejected instead of hanging open.
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw StoreError.invalidRecord }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var before = stat()
        guard fstat(fd, &before) == 0, before.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              before.st_size >= 0, before.st_size <= Int64(maximum) else { throw StoreError.invalidRecord }
        let bytes = try handle.read(upToCount: Int(before.st_size) + 1) ?? Data()
        try afterBoundedRead?(url)
        var after = stat()
        guard fstat(fd, &after) == 0, after.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              after.st_size == before.st_size, after.st_size <= Int64(maximum),
              bytes.count == Int(before.st_size), bytes.count <= maximum else { throw StoreError.invalidRecord }
        return bytes
    }
    private func writeAndRead(_ bytes: Data, at url: URL, maximum: Int? = nil) throws {
        try rejectSymbolicLink(url)
        try bytes.write(to: url, options: .atomic)
        let actual = try read(url, maximum: maximum)
        guard actual == bytes, CustomShapeDigest.sha256(actual) == CustomShapeDigest.sha256(bytes) else { throw StoreError.readbackMismatch }
    }
}
