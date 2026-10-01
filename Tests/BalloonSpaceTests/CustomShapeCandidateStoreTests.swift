import XCTest
import Foundation
import BalloonCore
@testable import BalloonSpace

final class CustomShapeCandidateStoreTests: XCTestCase {
    private typealias Bundle = CustomShapeCandidateBundle
    private typealias Store = CustomShapeCandidateStore
    private var sandbox: URL!
    private let id = CustomShapeID(uuid: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!)
    private let source = Data(#"<svg viewBox="0 0 100 80"><path d="M0 0 L100 0 L100 80 L0 80 Z"/></svg>"#.utf8)
    private let draftRevision = UUID(uuidString: "20000000-0000-0000-0000-000000000002")!
    private var root: URL { sandbox.appendingPathComponent("candidates", isDirectory: true) }
    override func setUpWithError() throws {
        // Each test owns a unique temporary path. No directory is created here and no
        // test artifact is deleted; evidence remains available after the test run.
        sandbox = FileManager.default.temporaryDirectory.appendingPathComponent("CustomShapeCandidateStoreTests-" + UUID().uuidString, isDirectory: true)
    }
    private func fixture(mapping: Bundle.Role = .localFillMapping, suffix: String = "", sourceDraftRevision: UUID? = nil) throws -> (bundle: Bundle.Prepared, request: Store.Request) {
        // Hand-made triangle bytes only. No built-in round, generator, certification,
        // valid three-state claim or App registration is involved in these fixtures.
        let options = try CustomShapeImportOptions()
        let input = try CustomShapeGeometryInput.prepare(id: id, sourceSVG: source, expectedSourceSHA256: CustomShapeDigest.sha256(source), options: options)
        let points = [Vector2(x: 0, y: 0), .init(x: 0.1, y: 0), .init(x: 0, y: 0.1)]
        let mesh = BalloonMeshAsset(shape: id.rawValue, sourceSVG: "source.svg", sourceSHA256: input.sourceSHA256, vertexCount: 3,
                                    loops: [.init(kind: .outer, start: 0, count: 3)], keyframes: .init(deflated: points, standard: points, max: points),
                                    unstretchedEdgeLength: [0.1, sqrt(0.02), 0.1], lambdaMax: 2, chambers: [], throats: [],
                                    nozzle: .init(regionName: "synthetic", vertices: [], lips: [], knot: [], axis: .init(x: 0, y: -1)), areaTables: [],
                                    interior: .init(triangles: [[0, 1, 2]], interiorPoints: [], meanValueWeights: [], boundaryDistance: [0, 0, 0], uv: points))
        let generation = CustomShapeGeneration(pipelineRevision: "synthetic-v1", appliedNeck: .standard, fallbackReason: nil)
        let dependencies: [Bundle.Dependency] = [.init(name: "generator", revision: "synthetic-v1", sha256: String(repeating: "a", count: 64)),
                                                .init(name: "standard-neck-reference", revision: "neck-v1", sha256: String(repeating: "b", count: 64)),
                                                .init(name: "certifier", revision: "certifier-v1", sha256: String(repeating: "c", count: 64))]
        let files: [Bundle.File] = [.init(role: .mesh, version: mesh.schema, bytes: try mesh.jsonData()),
                                    .init(role: .ssfSidecar, version: "opaque-v1", bytes: Data("synthetic SSF delta bytes".utf8)),
                                    .init(role: mapping, version: "opaque-v1", bytes: Data("synthetic mapping bytes".utf8)),
                                    .init(role: .materialRegions, version: "opaque-v1", bytes: Data(("synthetic material bytes" + suffix).utf8))]
        let bundle = try Bundle.prepare(input: input, generation: generation, dependencies: dependencies, files: files)
        let request = Store.Request(id: id, sourceDraftRevision: sourceDraftRevision ?? draftRevision, sourceSHA256: input.sourceSHA256,
                                    options: options, generation: generation, dependencies: dependencies, bundleSHA256: bundle.manifest.bundleSHA256)
        return (bundle, request)
    }
    private func request(_ original: Store.Request, draft: UUID? = nil, sourceSHA: String? = nil, options: CustomShapeImportOptions? = nil,
                         generation: CustomShapeGeneration? = nil, dependencies: [Bundle.Dependency]? = nil, bundleSHA: String? = nil) -> Store.Request {
        .init(id: original.id, sourceDraftRevision: draft ?? original.sourceDraftRevision, sourceSHA256: sourceSHA ?? original.sourceSHA256,
              options: options ?? original.options, generation: generation ?? original.generation,
              dependencies: dependencies ?? original.dependencies, bundleSHA256: bundleSHA ?? original.bundleSHA256)
    }
    private func pointer() -> URL { root.appendingPathComponent(id.uuid.uuidString.lowercased()).appendingPathComponent("current.json") }
    private func revisions() -> URL { pointer().deletingLastPathComponent().appendingPathComponent("revisions") }
    private func directory(_ snapshot: Store.Snapshot) -> URL { revisions().appendingPathComponent(snapshot.revision.uuidString.lowercased()) }
    private func files(_ snapshot: Store.Snapshot) throws -> [String: Data] {
        let names = ["source.svg", "bundle.manifest.json", "revision.json"] + snapshot.bundle.files.map(\.relativePath)
        return try Dictionary(uniqueKeysWithValues: names.map { ($0, try Data(contentsOf: directory(snapshot).appendingPathComponent($0))) })
    }
    private func object(_ data: Data) throws -> [String: Any] { try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]) }
    private func encode(_ object: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) }

    func testRestartReadsAllBytesPendingAndLeavesSchemaOneDraftUntouched() throws {
        let draftRoot = sandbox.appendingPathComponent("drafts")
        let drafts = CustomShapeStore(root: draftRoot)
        let draft = try drafts.save(id: id, expectedRevision: nil, displayName: "synthetic draft", originalFilename: "original.svg", sourceSVG: source, options: CustomShapeImportOptions())
        let draftPointer = draftRoot.appendingPathComponent(id.uuid.uuidString.lowercased()).appendingPathComponent("current.json")
        let originalDraftPointer = try Data(contentsOf: draftPointer)
        let originalDraft = try drafts.loadDraft(id: id, expectedRevision: draft.revision)
        let fixture = try fixture(sourceDraftRevision: draft.revision)
        let saved = try Store(root: root).save(prepared: fixture.bundle, sourceSVG: source, request: fixture.request, expectedRevision: nil)
        let reopened = try Store(root: root).load(request: fixture.request)
        XCTAssertEqual(reopened, saved)
        XCTAssertEqual(reopened.sourceDraftRevision, draft.revision)
        XCTAssertEqual(reopened.sourceSVG, source)
        XCTAssertEqual(reopened.bundle.files, fixture.bundle.files)
        XCTAssertEqual(reopened.stage, .integrityPrepared)
        XCTAssertEqual(reopened.futureReport, .pending)
        XCTAssertEqual(reopened.semanticValidation, .unvalidated)
        XCTAssertEqual(try files(saved).count, 7)
        XCTAssertEqual(try Data(contentsOf: draftPointer), originalDraftPointer)
        let restoredDraft = try CustomShapeStore(root: draftRoot).loadDraft(id: id, expectedRevision: draft.revision)
        XCTAssertEqual(restoredDraft.record, originalDraft.record)
        XCTAssertEqual(restoredDraft.sourceSVG, originalDraft.sourceSVG)
    }

    func testTwoInstancesRejectStaleExpectedRevisionWithoutCreatingAnotherRevision() throws {
        let first = Store(root: root), second = Store(root: root)
        let old = try fixture(), new = try fixture(suffix: " updated")
        let initial = try first.save(prepared: old.bundle, sourceSVG: source, request: old.request, expectedRevision: nil)
        let updated = try second.save(prepared: new.bundle, sourceSVG: source, request: new.request, expectedRevision: initial.revision)
        let pointerBytes = try Data(contentsOf: pointer())
        XCTAssertThrowsError(try first.save(prepared: old.bundle, sourceSVG: source, request: old.request, expectedRevision: initial.revision)) { XCTAssertEqual($0 as? Store.StoreError, .conflict) }
        XCTAssertEqual(try Data(contentsOf: pointer()), pointerBytes)
        XCTAssertEqual(try second.load(request: new.request), updated)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: revisions().path).count, 2)
    }

    func testReplacementPreservesEveryOldRevisionFile() throws {
        let old = try fixture(), new = try fixture(mapping: .mappingRecipe, suffix: " updated")
        let store = Store(root: root)
        let initial = try store.save(prepared: old.bundle, sourceSVG: source, request: old.request, expectedRevision: nil)
        let oldFiles = try files(initial)
        let updated = try store.save(prepared: new.bundle, sourceSVG: source, request: new.request, expectedRevision: initial.revision)
        XCTAssertNotEqual(updated.revision, initial.revision)
        XCTAssertEqual(try files(initial), oldFiles)
        XCTAssertEqual(try Store(root: root).load(request: new.request), updated)
        XCTAssertTrue(updated.bundle.files.contains { $0.role == .mappingRecipe })
    }

    func testChangedOrMissingSourceMeshSidecarMappingMaterialManifestAndEnvelopeRejectLoad() throws {
        let fixture = try fixture()
        let store = Store(root: root)
        let snapshot = try store.save(prepared: fixture.bundle, sourceSVG: source, request: fixture.request, expectedRevision: nil)
        let originals = try files(snapshot)
        for (name, bytes) in originals {
            let url = directory(snapshot).appendingPathComponent(name)
            try (bytes + Data("\nchanged".utf8)).write(to: url, options: .atomic)
            XCTAssertThrowsError(try Store(root: root).load(request: fixture.request), name)
            try bytes.write(to: url, options: .atomic)
            let held = directory(snapshot).appendingPathComponent("held-" + name)
            try FileManager.default.moveItem(at: url, to: held)
            XCTAssertThrowsError(try store.load(request: fixture.request), name)
            try FileManager.default.moveItem(at: held, to: url)
        }
        XCTAssertEqual(try store.load(request: fixture.request), snapshot)
    }

    func testLoadChecksCallerDraftRevisionSourceOptionsGenerationDependenciesAndBundleSHA() throws {
        let fixture = try fixture()
        let store = Store(root: root)
        _ = try store.save(prepared: fixture.bundle, sourceSVG: source, request: fixture.request, expectedRevision: nil)
        var changedDependencies = fixture.request.dependencies
        changedDependencies[1] = .init(name: changedDependencies[1].name, revision: "neck-v2", sha256: String(repeating: "d", count: 64))
        let requests = [request(fixture.request, draft: UUID()), request(fixture.request, sourceSHA: String(repeating: "0", count: 64)),
                        request(fixture.request, options: try CustomShapeImportOptions(neckLengthMultiplier: 1.5)),
                        request(fixture.request, generation: .init(pipelineRevision: "other-v1", appliedNeck: .standard, fallbackReason: nil)),
                        request(fixture.request, dependencies: changedDependencies), request(fixture.request, bundleSHA: String(repeating: "0", count: 64))]
        for changed in requests { XCTAssertThrowsError(try store.load(request: changed)) }
        let new = try self.fixture(suffix: " next")
        let saved = try store.load(request: fixture.request)
        _ = try store.save(prepared: new.bundle, sourceSVG: source, request: new.request, expectedRevision: saved.revision)
        XCTAssertThrowsError(try store.load(request: fixture.request))
    }

    func testConstructedPreparedValuesRequireActualManifestAndFileVerification() throws {
        let fixture = try fixture()
        var changedFiles = fixture.bundle.files
        let index = try XCTUnwrap(changedFiles.firstIndex { $0.role == .materialRegions })
        changedFiles[index] = .init(role: .materialRegions, version: "opaque-v1", bytes: Data("forged material bytes".utf8))
        let forgedFiles = Bundle.Prepared(manifest: fixture.bundle.manifest, manifestBytes: fixture.bundle.manifestBytes, files: changedFiles)
        XCTAssertThrowsError(try Store(root: root).save(prepared: forgedFiles, sourceSVG: source, request: fixture.request, expectedRevision: nil))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        var alteredManifestObject = try object(fixture.bundle.manifestBytes)
        alteredManifestObject["bundleSHA256"] = String(repeating: "0", count: 64)
        let alteredManifestBytes = try encode(alteredManifestObject)
        let alteredManifest = try JSONDecoder().decode(Bundle.Manifest.self, from: alteredManifestBytes)
        let forgedBytes = Bundle.Prepared(manifest: fixture.bundle.manifest, manifestBytes: alteredManifestBytes, files: fixture.bundle.files)
        XCTAssertThrowsError(try Store(root: root).save(prepared: forgedBytes, sourceSVG: source, request: fixture.request, expectedRevision: nil))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        // An untrusted in-memory manifest object cannot override correct measured bytes.
        let misleadingObject = Bundle.Prepared(manifest: alteredManifest, manifestBytes: fixture.bundle.manifestBytes, files: fixture.bundle.files)
        let saved = try Store(root: root).save(prepared: misleadingObject, sourceSVG: source, request: fixture.request, expectedRevision: nil)
        XCTAssertEqual(saved.bundle, fixture.bundle)
    }

    func testPointerEnvelopeFormatUUIDHashAndManifestPathDamageRejectLoad() throws {
        let fixture = try fixture(), store = Store(root: root)
        let snapshot = try store.save(prepared: fixture.bundle, sourceSVG: source, request: fixture.request, expectedRevision: nil)
        let pointerBytes = try Data(contentsOf: pointer())
        let originalPointer = try object(pointerBytes)
        for (field, value) in ["format": "old-v0", "id": "custom:20000000-0000-0000-0000-000000000099", "revision": "../outside", "manifestSHA256": String(repeating: "0", count: 64), "bundleSHA256": String(repeating: "0", count: 64), "revisionSHA256": String(repeating: "0", count: 64)] {
            var changed = originalPointer
            changed[field] = value
            try encode(changed).write(to: pointer(), options: .atomic)
            XCTAssertThrowsError(try store.load(request: fixture.request), field)
            try pointerBytes.write(to: pointer(), options: .atomic)
        }
        let envelopeURL = directory(snapshot).appendingPathComponent("revision.json")
        let envelopeBytes = try Data(contentsOf: envelopeURL)
        let originalEnvelope = try object(envelopeBytes)
        for (field, value) in ["format": "old-v0", "id": "custom:20000000-0000-0000-0000-000000000099", "revision": UUID().uuidString] {
            var changedEnvelope = originalEnvelope
            changedEnvelope[field] = value
            let bytes = try encode(changedEnvelope)
            var changedPointer = originalPointer
            changedPointer["revisionSHA256"] = CustomShapeDigest.sha256(bytes)
            try bytes.write(to: envelopeURL, options: .atomic)
            try encode(changedPointer).write(to: pointer(), options: .atomic)
            XCTAssertThrowsError(try store.load(request: fixture.request), field)
            try envelopeBytes.write(to: envelopeURL, options: .atomic)
            try pointerBytes.write(to: pointer(), options: .atomic)
        }
        // Recompute every outer byte hash; a descriptor still cannot escape fixed paths.
        let manifestURL = directory(snapshot).appendingPathComponent("bundle.manifest.json")
        var changedManifest = try object(snapshot.bundle.manifestBytes)
        var descriptors = changedManifest["files"] as! [[String: Any]]
        descriptors[0]["relativePath"] = "../../outside"
        changedManifest["files"] = descriptors
        let manifestBytes = try encode(changedManifest)
        var envelope = originalEnvelope, current = originalPointer
        envelope["manifestSHA256"] = CustomShapeDigest.sha256(manifestBytes)
        current["manifestSHA256"] = CustomShapeDigest.sha256(manifestBytes)
        let modifiedEnvelope = try encode(envelope)
        current["revisionSHA256"] = CustomShapeDigest.sha256(modifiedEnvelope)
        try manifestBytes.write(to: manifestURL, options: .atomic)
        try modifiedEnvelope.write(to: envelopeURL, options: .atomic)
        try encode(current).write(to: pointer(), options: .atomic)
        XCTAssertThrowsError(try store.load(request: fixture.request))
    }

    private final class SSFBlockingFileManager: FileManager, @unchecked Sendable {
        var blockedRevision: URL?
        override func createDirectory(at url: URL, withIntermediateDirectories createIntermediates: Bool, attributes: [FileAttributeKey: Any]? = nil) throws {
            try super.createDirectory(at: url, withIntermediateDirectories: createIntermediates, attributes: attributes)
            if url.deletingLastPathComponent().lastPathComponent == "revisions" {
                blockedRevision = url
                try super.createDirectory(at: url.appendingPathComponent("ssf.json"), withIntermediateDirectories: false, attributes: nil)
            }
        }
    }
    func testActualMiddleWriteFailureRetainsOldPointerAndReadableOldRevision() throws {
        let old = try fixture(), new = try fixture(suffix: " next")
        let first = try Store(root: root).save(prepared: old.bundle, sourceSVG: source, request: old.request, expectedRevision: nil)
        let oldPointer = try Data(contentsOf: pointer()), oldFiles = try files(first)
        let blocking = SSFBlockingFileManager()
        XCTAssertThrowsError(try Store(root: root, files: blocking).save(prepared: new.bundle, sourceSVG: source, request: new.request, expectedRevision: first.revision))
        let partial = try XCTUnwrap(blocking.blockedRevision)
        XCTAssertTrue(FileManager.default.fileExists(atPath: partial.appendingPathComponent("source.svg").path))
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: partial.appendingPathComponent("ssf.json").path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
        XCTAssertEqual(try Data(contentsOf: pointer()), oldPointer)
        XCTAssertEqual(try files(first), oldFiles)
        XCTAssertEqual(try Store(root: root).load(request: old.request), first)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: revisions().path).count, 2)
    }

    func testMissingRootLoadAndInitialConflictNeverCreateDirectories() throws {
        let fixture = try fixture(), store = Store(root: root)
        XCTAssertThrowsError(try store.load(request: fixture.request)) { XCTAssertEqual($0 as? Store.StoreError, .missingCurrent) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: sandbox.path))
        XCTAssertThrowsError(try store.save(prepared: fixture.bundle, sourceSVG: source, request: fixture.request, expectedRevision: UUID())) { XCTAssertEqual($0 as? Store.StoreError, .conflict) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }

    func testSymbolicLinkFileAndPointerAreRejectedEvenWithIdenticalBytes() throws {
        let fixture = try fixture(), store = Store(root: root)
        let saved = try store.save(prepared: fixture.bundle, sourceSVG: source, request: fixture.request, expectedRevision: nil)
        let mapping = directory(saved).appendingPathComponent("local-fill-mapping.bin")
        let heldMapping = directory(saved).appendingPathComponent("held-mapping")
        try FileManager.default.moveItem(at: mapping, to: heldMapping)
        try FileManager.default.createSymbolicLink(at: mapping, withDestinationURL: heldMapping)
        XCTAssertThrowsError(try store.load(request: fixture.request)) { XCTAssertEqual($0 as? Store.StoreError, .invalidRecord) }
        let heldPointer = pointer().deletingLastPathComponent().appendingPathComponent("held-current")
        try FileManager.default.moveItem(at: pointer(), to: heldPointer)
        try FileManager.default.createSymbolicLink(at: pointer(), withDestinationURL: heldPointer)
        XCTAssertThrowsError(try store.load(request: fixture.request)) { XCTAssertEqual($0 as? Store.StoreError, .invalidRecord) }
    }
}
