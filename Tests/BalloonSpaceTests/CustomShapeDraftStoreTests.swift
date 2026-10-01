import XCTest
import Foundation
import BalloonCore
@testable import BalloonSpace

final class CustomShapeDraftStoreTests: XCTestCase {
    private let source = Data("<svg viewBox=\"0 0 1 1\"><path d=\"M0 0 L1 0 L1 1 Z\"/></svg>".utf8)
    private var root: URL!
    override func setUpWithError() throws {
        try super.setUpWithError()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("CustomShapeDraftStoreTests-\(UUID().uuidString)", isDirectory: true)
    }
    private var project: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
    private func recordDirectory(_ record: CustomShapeRecord) -> URL {
        root.appendingPathComponent(record.id.uuid.uuidString.lowercased(), isDirectory: true)
            .appendingPathComponent("revisions", isDirectory: true)
            .appendingPathComponent(record.revision.uuidString.lowercased(), isDirectory: true)
    }
    private func saveDraft(_ store: CustomShapeStore, id: CustomShapeID = CustomShapeID(), sourceSVG: Data? = nil,
                           expectedRevision: UUID? = nil) throws -> CustomShapeRecord {
        try store.save(id: id, expectedRevision: expectedRevision, displayName: "本地草稿",
                       originalFilename: "original.svg", sourceSVG: sourceSVG ?? source,
                       options: CustomShapeImportOptions())
    }
    private func generatedAsset(id: CustomShapeID, sourceSVG: Data) throws -> (Data, CustomShapeGeneration) {
        var asset = try BalloonMeshAsset.load(Data(contentsOf: project.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        asset.shape = id.rawValue
        asset.sourceSVG = "source.svg"
        asset.sourceSHA256 = CustomShapeDigest.sha256(sourceSVG)
        return (try asset.jsonData(), CustomShapeGeneration(pipelineRevision: "synthetic-fixture/1", appliedNeck: .standard, fallbackReason: nil))
    }

    func testNewStoreEnumeratesAndLoadsCompleteUnauthenticatedSource() throws {
        let store = CustomShapeStore(root: root)
        let record = try saveDraft(store)

        let restarted = CustomShapeStore(root: root)
        let inspections = try restarted.inspectDrafts()
        XCTAssertEqual(inspections.count, 1)
        XCTAssertEqual(inspections[0].id, record.id)
        XCTAssertEqual(inspections[0].record, record)
        XCTAssertTrue(inspections[0].isReadable)
        XCTAssertTrue(inspections[0].issues.contains { $0.code == .missingAsset })
        XCTAssertTrue(inspections[0].issues.contains { $0.code == .uncertified })

        let files = try restarted.loadDraft(id: record.id)
        XCTAssertEqual(files.record, record)
        XCTAssertEqual(files.sourceSVG, source)

        let policy = try CustomShapeCertificationPolicy(revision: "test/1", requiredGates: ["geometry"])
        XCTAssertThrowsError(try restarted.loadEligible(id: record.id, policy: policy))
    }

    func testMissingRootEnumeratesEmptyWithoutCreatingIt() throws {
        let missing = root.appendingPathComponent("not-created", isDirectory: true)
        XCTAssertEqual(try CustomShapeStore(root: missing).inspectDrafts().count, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
    }

    func testChangedSourceAndDamagedManifestAreExplicitlyUnreadable() throws {
        let store = CustomShapeStore(root: root)
        let changed = try saveDraft(store)
        try Data("changed SVG".utf8).write(to: recordDirectory(changed).appendingPathComponent("source.svg"))
        let changedInspection = try XCTUnwrap(CustomShapeStore(root: root).inspectDrafts().first { $0.id == changed.id })
        XCTAssertFalse(changedInspection.isReadable)
        XCTAssertTrue(changedInspection.issues.contains { $0.code == .changedSource })
        XCTAssertThrowsError(try store.loadDraft(id: changed.id))

        let damaged = try saveDraft(store)
        try Data("{".utf8).write(to: recordDirectory(damaged).appendingPathComponent("manifest.json"))
        let damagedInspection = try XCTUnwrap(CustomShapeStore(root: root).inspectDrafts().first { $0.id == damaged.id })
        XCTAssertNil(damagedInspection.record)
        XCTAssertFalse(damagedInspection.isReadable)
        XCTAssertTrue(damagedInspection.issues.contains { $0.code == .unreadableRecord })
        XCTAssertThrowsError(try store.loadDraft(id: damaged.id))
    }

    func testStaleExpectedRevisionIsRejectedAfterAnotherSave() throws {
        let store = CustomShapeStore(root: root)
        let first = try saveDraft(store)
        let second = try saveDraft(store, id: first.id, sourceSVG: Data("<svg/>".utf8), expectedRevision: first.revision)
        XCTAssertNotEqual(first.revision, second.revision)
        XCTAssertThrowsError(try CustomShapeStore(root: root).loadDraft(id: first.id, expectedRevision: first.revision)) {
            XCTAssertEqual($0 as? CustomShapeError, .conflict)
        }
        XCTAssertEqual(try store.loadDraft(id: first.id, expectedRevision: second.revision).sourceSVG, Data("<svg/>".utf8))
    }

    func testBrokenGeneratedAssetDoesNotBlockDraftRecoveryOrNewRevision() throws {
        let store = CustomShapeStore(root: root)
        let id = CustomShapeID()
        let options = try CustomShapeImportOptions()
        let (assetBytes, generation) = try generatedAsset(id: id, sourceSVG: source)
        let first = try store.save(id: id, expectedRevision: nil, displayName: "带历史生成结果", originalFilename: "original.svg",
                                   sourceSVG: source, options: options, generatedAsset: assetBytes,
                                   generation: generation)
        try Data("damaged generated asset".utf8).write(to: recordDirectory(first).appendingPathComponent("generated.balloonmesh"))

        let inspection = try XCTUnwrap(CustomShapeStore(root: root).inspectDrafts().first { $0.id == id })
        XCTAssertTrue(inspection.isReadable)
        XCTAssertTrue(inspection.issues.contains { $0.code == .changedAsset })
        XCTAssertEqual(try store.loadDraft(id: id, expectedRevision: first.revision).sourceSVG, source)

        let second = try saveDraft(store, id: id, expectedRevision: first.revision)
        XCTAssertNotEqual(first.revision, second.revision)
        XCTAssertTrue(FileManager.default.fileExists(atPath: recordDirectory(first).appendingPathComponent("source.svg").path))
        XCTAssertEqual(try Data(contentsOf: recordDirectory(first).appendingPathComponent("source.svg")), source)
        XCTAssertEqual(try Data(contentsOf: recordDirectory(second).appendingPathComponent("source.svg")), source)
    }
}
