import XCTest
import Foundation
import BalloonCore
@testable import BalloonSpace

final class CustomShapeStoreTests: XCTestCase {
    private var root: URL!
    private let source = Data("<svg viewBox=\"0 0 1 1\"><path d=\"M0 0 L1 0 L1 1 Z\"/></svg>".utf8)
    private let time = Date(timeIntervalSince1970: 1_800_000_000)
    private let frame = CustomShapePreviewFrame(basis: .svgViewBox, minX: -20, minY: 30, width: 100, height: 200)
    private var project: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }
    private var policy: CustomShapeCertificationPolicy { get throws { try .init(revision: "test-policy/1", requiredGates: ["geometry", "three-state", "neck", "local-fill-mapping"]) } }
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("CustomShapeStoreTests-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        // Project convention: move instead of deleting test artifacts.
        let archived = project.appendingPathComponent("__deprecated/svg-import-foundation-2026-10-01/test-temporaries", isDirectory: true)
        try FileManager.default.createDirectory(at: archived, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.moveItem(at: root, to: archived.appendingPathComponent(root.lastPathComponent)) }
    }
    private func revisionURL(_ record: CustomShapeRecord) -> URL { root.appendingPathComponent(record.id.uuid.uuidString.lowercased()).appendingPathComponent("revisions").appendingPathComponent(record.revision.uuidString.lowercased()) }
    private func pointerURL(_ id: CustomShapeID) -> URL { root.appendingPathComponent(id.uuid.uuidString.lowercased()).appendingPathComponent("current.json") }

    /// Synthetic storage fixture only: no real SVG generation or certification occurs here.
    /// Known mesh bytes exercise decoding/provenance; no fixture is registered with the App.
    private func payload(id: CustomShapeID, options: CustomShapeImportOptions, state: CustomShapeCertificationState = .passed, policyRevision: String = "test-policy/1", expiresAt: Date? = nil, gates: [CustomShapeCertificationGate]? = nil, generation suppliedGeneration: CustomShapeGeneration? = nil) throws -> (Data, CustomShapeGeneration, CustomShapeCertification) {
        var asset = try BalloonMeshAsset.load(Data(contentsOf: project.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        asset.shape = id.rawValue
        asset.sourceSVG = "source.svg"
        asset.sourceSHA256 = CustomShapeDigest.sha256(source)
        let bytes = try asset.jsonData()
        let generation = suppliedGeneration ?? CustomShapeGeneration(pipelineRevision: "synthetic-fixture/1", appliedNeck: .standard, fallbackReason: nil)
        let required = try policy.requiredGates.sorted().map { CustomShapeCertificationGate(name: $0, passed: true, detail: "Synthetic storage fixture") }
        let report = CustomShapeCertification(state: state, policyRevision: policyRevision, sourceSHA256: CustomShapeDigest.sha256(source), assetSHA256: CustomShapeDigest.sha256(bytes), recipeSHA256: try CustomShapeDigest.recipe(options: options, generation: generation), evaluatedAt: time, expiresAt: expiresAt, gates: gates ?? required)
        return (bytes, generation, report)
    }
    private func savePassed(_ store: CustomShapeStore, id: CustomShapeID = CustomShapeID(), state: CustomShapeCertificationState = .passed, policyRevision: String = "test-policy/1", expiresAt: Date? = nil, gates: [CustomShapeCertificationGate]? = nil) throws -> CustomShapeRecord {
        let options = try CustomShapeImportOptions()
        let (bytes, generation, report) = try payload(id: id, options: options, state: state, policyRevision: policyRevision, expiresAt: expiresAt, gates: gates)
        return try store.save(id: id, expectedRevision: nil, displayName: "测试形状", originalFilename: "../original.svg", sourceSVG: source, options: options, generatedAsset: bytes, generation: generation, certification: report, now: time)
    }

    func testSHA256KnownVectors() {
        XCTAssertEqual(CustomShapeDigest.sha256(Data()), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(CustomShapeDigest.sha256(Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(CustomShapeDigest.sha256(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)), "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    }
    func testStableIDSurvivesRenameRevisionAndRestart() throws {
        let id = CustomShapeID()
        let store = CustomShapeStore(root: root)
        let first = try store.save(id: id, expectedRevision: nil, displayName: "甲", originalFilename: "甲.svg", sourceSVG: source, options: CustomShapeImportOptions(), now: time)
        let point = CustomShapePoint(x: 0.2, y: 0.9)
        let options = try CustomShapeImportOptions(neckSelection: .nozzle(base: point, directionX: 0, directionY: 1), neckLengthMultiplier: 1.5, previewFrame: frame)
        let second = try store.save(id: id, expectedRevision: first.revision, displayName: "乙", originalFilename: "已移动.svg", sourceSVG: source, options: options, now: time)
        let recovered = try CustomShapeStore(root: root).inspectAll(policy: policy, now: time)
        XCTAssertEqual(recovered.count, 1)
        XCTAssertEqual(recovered.first?.record, second)
        XCTAssertEqual(second.id, first.id)
        XCTAssertNotEqual(second.revision, first.revision)
        XCTAssertEqual(try Data(contentsOf: revisionURL(first).appendingPathComponent("source.svg")), source)
        XCTAssertEqual(second.options.neckSelection, .nozzle(base: point, directionX: 0, directionY: 1))
        XCTAssertEqual(second.options.previewFrame, frame)
        XCTAssertEqual(CustomShapeID(rawValue: id.rawValue), id)
        XCTAssertNil(CustomShapeID(rawValue: "round"))
        XCTAssertThrowsError(try JSONDecoder().decode(CustomShapeID.self, from: Data("\"round\"".utf8)))
    }
    func testInvalidChoicesAndLengthAreRejectedWithoutClamping() throws {
        XCTAssertEqual(try CustomShapeImportOptions().neckLengthMultiplier, 1)
        for multiplier in [0.59, 1.51, .nan, .infinity] { XCTAssertThrowsError(try CustomShapeImportOptions(neckLengthMultiplier: multiplier)) }
        XCTAssertNoThrow(try CustomShapeImportOptions(neckLengthMultiplier: 0.6))
        XCTAssertNoThrow(try CustomShapeImportOptions(neckLengthMultiplier: 1.5))
        XCTAssertThrowsError(try CustomShapeImportOptions(neckSelection: .nozzle(base: .init(x: 0.4, y: 0.8), directionX: 0, directionY: 0), previewFrame: frame))
        XCTAssertThrowsError(try CustomShapeImportOptions(neckSelection: .nozzle(base: .init(x: 1.1, y: 0.8), directionX: 0, directionY: 1), previewFrame: frame))
        XCTAssertThrowsError(try CustomShapeImportOptions(neckSelection: .preserveSVGNeck(region: [.init(x: 0, y: 0), .init(x: 0.5, y: 0.5), .init(x: 1, y: 1)]), previewFrame: frame))
        XCTAssertThrowsError(try CustomShapeImportOptions(neckSelection: .nozzle(base: .init(x: 0.4, y: 0.8), directionX: 0, directionY: 1)))
        // Synthesized decoding must not let invalid persisted options bypass the store boundary.
        let decoded = try JSONDecoder().decode(CustomShapeImportOptions.self, from: Data("{\"neckSelection\":{\"automaticStandard\":{}},\"neckLengthMultiplier\":2}".utf8))
        XCTAssertThrowsError(try CustomShapeStore(root: root).save(id: CustomShapeID(), expectedRevision: nil, displayName: "坏参数", originalFilename: "a.svg", sourceSVG: source, options: decoded, now: time))
    }
    func testDraftAndPassedReceiptRecoveryRemainDistinct() throws {
        let store = CustomShapeStore(root: root)
        let draft = try store.save(id: CustomShapeID(), expectedRevision: nil, displayName: "草稿", originalFilename: "外部.svg", sourceSVG: source, options: CustomShapeImportOptions(), now: time)
        let passed = try savePassed(store)
        let restored = CustomShapeStore(root: root)
        XCTAssertFalse(try restored.inspect(id: draft.id, policy: policy, now: time).isEligibleForRegistration)
        XCTAssertTrue(try restored.inspect(id: passed.id, policy: policy, now: time).isEligibleForRegistration)
        XCTAssertThrowsError(try restored.loadEligible(id: draft.id, policy: policy, now: time))
        let verified = try restored.loadEligible(id: passed.id, policy: policy, now: time)
        XCTAssertEqual(verified.sourceSVG, source)
        XCTAssertEqual(verified.record, passed)
        XCTAssertEqual(try BalloonMeshAsset.load(verified.generatedAsset).shape, passed.id.rawValue)
        XCTAssertEqual(try restored.inspectAll(policy: policy, now: time).count, 2)
    }
    func testPendingFailedExpiredAndOldPolicyCannotRegister() throws {
        let store = CustomShapeStore(root: root)
        for state in [CustomShapeCertificationState.pending, .failed] {
            let record = try savePassed(store, state: state)
            XCTAssertFalse(try store.inspect(id: record.id, policy: policy, now: time).isEligibleForRegistration)
        }
        let expired = try savePassed(store, expiresAt: time.addingTimeInterval(10))
        let before = try store.inspect(id: expired.id, policy: policy, now: time)
        let atExpiry = try store.inspect(id: expired.id, policy: policy, now: time.addingTimeInterval(10))
        XCTAssertTrue(before.isEligibleForRegistration)
        XCTAssertTrue(atExpiry.issues.contains { $0.code == .staleCertification })
        XCTAssertFalse(atExpiry.isEligibleForRegistration)
        let old = try savePassed(store, policyRevision: "old")
        XCTAssertFalse(try store.inspect(id: old.id, policy: policy, now: time).isEligibleForRegistration)
        XCTAssertFalse(try store.inspect(id: expired.id, policy: policy, now: time.addingTimeInterval(-1)).isEligibleForRegistration)
    }
    func testMissingDuplicateAndFailedRequiredGatesCannotRegister() throws {
        let store = CustomShapeStore(root: root)
        let valid = try policy.requiredGates.sorted().map { CustomShapeCertificationGate(name: $0, passed: true, detail: "fixture") }
        let failing = valid + [CustomShapeCertificationGate(name: "extra", passed: false, detail: "failed")]
        for gates in [Array(valid.dropLast()), valid + [valid[0]], failing] {
            let record = try savePassed(store, gates: gates)
            let result = try store.inspect(id: record.id, policy: policy, now: time)
            XCTAssertTrue(result.issues.contains { $0.code == .certificationGatesFailed })
            XCTAssertFalse(result.isEligibleForRegistration)
        }
        XCTAssertThrowsError(try CustomShapeCertificationPolicy(revision: "x", requiredGates: []))
    }
    func testMissingSourceAndAssetAreReportedByIDWithoutSubstitution() throws {
        let store = CustomShapeStore(root: root)
        let record = try savePassed(store)
        for filename in ["source.svg", "generated.balloonmesh"] { try FileManager.default.moveItem(at: revisionURL(record).appendingPathComponent(filename), to: root.appendingPathComponent("relocated-" + filename)) }
        let result = try CustomShapeStore(root: root).inspect(id: record.id, policy: policy, now: time)
        XCTAssertEqual(result.id, record.id)
        XCTAssertEqual(result.record?.id, record.id)
        XCTAssertTrue(result.issues.contains { $0.code == .missingSource })
        XCTAssertTrue(result.issues.contains { $0.code == .missingAsset })
        XCTAssertFalse(result.isEligibleForRegistration)
    }
    func testChangedSourceAndAssetCannotUseOldCertification() throws {
        let store = CustomShapeStore(root: root)
        let record = try savePassed(store)
        try Data("changed source".utf8).write(to: revisionURL(record).appendingPathComponent("source.svg"))
        try Data("changed asset".utf8).write(to: revisionURL(record).appendingPathComponent("generated.balloonmesh"))
        let result = try store.inspect(id: record.id, policy: policy, now: time)
        XCTAssertTrue(result.issues.contains { $0.code == .changedSource })
        XCTAssertTrue(result.issues.contains { $0.code == .changedAsset })
        XCTAssertTrue(result.issues.contains { $0.code == .invalidAsset })
        XCTAssertFalse(result.isEligibleForRegistration)
    }
    func testManifestDamageIsVisibleAndIsNotAnEmptyLibrary() throws {
        let store = CustomShapeStore(root: root)
        let record = try savePassed(store)
        try Data("{}".utf8).write(to: revisionURL(record).appendingPathComponent("manifest.json"))
        let results = try store.inspectAll(policy: policy, now: time)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].id, record.id)
        XCTAssertTrue(results[0].issues.contains { $0.code == .unreadableRecord })
        XCTAssertFalse(results[0].isEligibleForRegistration)
        XCTAssertThrowsError(try store.save(id: record.id, expectedRevision: record.revision, displayName: "不覆盖", originalFilename: "a.svg", sourceSVG: source, options: CustomShapeImportOptions(), now: time))
    }
    func testRejectedBindingAndStaleEditPreservePreviousRecord() throws {
        let store = CustomShapeStore(root: root)
        let record = try savePassed(store)
        let oldPointer = try Data(contentsOf: pointerURL(record.id))
        let (bytes, generation, report) = try payload(id: record.id, options: CustomShapeImportOptions())
        XCTAssertThrowsError(try store.save(id: record.id, expectedRevision: record.revision, displayName: "修改", originalFilename: "a.svg", sourceSVG: source, options: CustomShapeImportOptions(neckLengthMultiplier: 0.6), generatedAsset: bytes, generation: generation, certification: report, now: time))
        XCTAssertThrowsError(try store.save(id: record.id, expectedRevision: UUID(), displayName: "旧修订", originalFilename: "a.svg", sourceSVG: source, options: CustomShapeImportOptions(), now: time))
        XCTAssertEqual(try Data(contentsOf: pointerURL(record.id)), oldPointer)
        XCTAssertEqual(try store.inspect(id: record.id, policy: policy, now: time).record, record)
        XCTAssertTrue(try store.inspect(id: record.id, policy: policy, now: time).isEligibleForRegistration)
    }
    func testLegacyPseudoHashAndBuiltInAssetAreRejected() throws {
        let store = CustomShapeStore(root: root)
        let id = CustomShapeID()
        let options = try CustomShapeImportOptions()
        let (bytes, generation, _) = try payload(id: id, options: options)
        var asset = try BalloonMeshAsset.load(bytes)
        asset.sourceSHA256 = "bytes=\(source.count)"
        XCTAssertThrowsError(try store.save(id: id, expectedRevision: nil, displayName: "伪hash", originalFilename: "a.svg", sourceSVG: source, options: options, generatedAsset: asset.jsonData(), generation: generation, now: time))
        asset.sourceSHA256 = CustomShapeDigest.sha256(source)
        asset.shape = "round"
        XCTAssertThrowsError(try store.save(id: id, expectedRevision: nil, displayName: "内置替代", originalFilename: "a.svg", sourceSVG: source, options: options, generatedAsset: asset.jsonData(), generation: generation, now: time))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pointerURL(id).path))
    }
    func testFallbackPreservesRequestedRegionAndLength() throws {
        let options = try CustomShapeImportOptions(neckSelection: .preserveSVGNeck(region: [.init(x: 0.4, y: 0.7), .init(x: 0.6, y: 0.7), .init(x: 0.5, y: 1)]), neckLengthMultiplier: 0.6, previewFrame: frame)
        XCTAssertThrowsError(try CustomShapeGeneration(pipelineRevision: "fixture", appliedNeck: .standard, fallbackReason: nil).validate(options: options))
        let generation = CustomShapeGeneration(pipelineRevision: "fixture", appliedNeck: .standard, fallbackReason: "原颈部未通过检查")
        let id = CustomShapeID()
        let (bytes, _, report) = try payload(id: id, options: options, generation: generation)
        let record = try CustomShapeStore(root: root).save(id: id, expectedRevision: nil, displayName: "回退", originalFilename: "a.svg", sourceSVG: source, options: options, generatedAsset: bytes, generation: generation, certification: report, now: time)
        XCTAssertEqual(record.options, options)
        XCTAssertEqual(record.generation, generation)
        XCTAssertEqual(try CustomShapeStore(root: root).inspect(id: id, policy: policy, now: time).record, record)
    }
    private final class FailingDirectoryManager: FileManager, @unchecked Sendable {
        var failCreate = false
        var blockSourceWrite = false
        override func createDirectory(at url: URL, withIntermediateDirectories createIntermediates: Bool, attributes: [FileAttributeKey: Any]? = nil) throws {
            if failCreate { throw CocoaError(.fileWriteNoPermission) }
            try super.createDirectory(at: url, withIntermediateDirectories: createIntermediates, attributes: attributes)
            if blockSourceWrite { try super.createDirectory(at: url.appendingPathComponent("source.svg"), withIntermediateDirectories: false, attributes: nil) }
        }
    }
    func testStorageFailureLeavesOldPointerAndFilesUsable() throws {
        let manager = FailingDirectoryManager()
        let store = CustomShapeStore(root: root, files: manager)
        let record = try savePassed(store)
        let before = try Data(contentsOf: pointerURL(record.id))
        manager.failCreate = true
        XCTAssertThrowsError(try store.save(id: record.id, expectedRevision: record.revision, displayName: "写入失败", originalFilename: "a.svg", sourceSVG: source, options: CustomShapeImportOptions(), now: time))
        XCTAssertEqual(try Data(contentsOf: pointerURL(record.id)), before)
        XCTAssertEqual(try CustomShapeStore(root: root).inspect(id: record.id, policy: policy, now: time).record, record)
        manager.failCreate = false
        manager.blockSourceWrite = true
        XCTAssertThrowsError(try store.save(id: record.id, expectedRevision: record.revision, displayName: "部分写入失败", originalFilename: "a.svg", sourceSVG: source, options: CustomShapeImportOptions(), now: time))
        XCTAssertEqual(try Data(contentsOf: pointerURL(record.id)), before)
        let recovered = try CustomShapeStore(root: root).inspectAll(policy: policy, now: time)
        XCTAssertEqual(recovered.count, 1)
        XCTAssertEqual(recovered[0].record, record)
        XCTAssertTrue(recovered[0].isEligibleForRegistration)
    }
}
