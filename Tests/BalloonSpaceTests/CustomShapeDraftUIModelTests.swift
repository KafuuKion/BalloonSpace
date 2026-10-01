import XCTest
import Foundation
@testable import BalloonSpace

final class CustomShapeDraftUIModelTests: XCTestCase {
    private let source = Data(#"<svg viewBox="0 0 100 100"><path d="M10 10 L90 10 L90 90 L10 90 Z"/></svg>"#.utf8)
    @MainActor private func withWorkspace(_ body: (URL, URL) async throws -> Void) async throws {
        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent("CustomShapeDraftUIModelTests-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        let sourceURL = workspace.appendingPathComponent("测试轮廓.svg")
        try source.write(to: sourceURL)
        let root = workspace.appendingPathComponent("library", isDirectory: true)
        defer {
            let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            let archive = project.appendingPathComponent("__deprecated/svg-import-draft-ui-2026-10-01/test-temporaries", isDirectory: true)
            try? FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
            try? FileManager.default.moveItem(at: workspace, to: archive.appendingPathComponent(workspace.lastPathComponent))
        }
        try await body(root, sourceURL)
    }
    @MainActor func testCancelledSelectionAndEmptyInventoryDoNotCreateLibrary() async throws {
        try await withWorkspace { root, _ in
            let wizard = CustomShapeDraftWizardModel(store: CustomShapeStore(root: root))
            await wizard.readFile(nil)
            XCTAssertNil(wizard.document); XCTAssertFalse(wizard.isDirty); XCTAssertFalse(wizard.canSave)
            let library = CustomShapeDraftLibraryModel(store: CustomShapeStore(root: root))
            await library.refresh()
            XCTAssertTrue(library.items.isEmpty); XCTAssertNil(library.errorMessage)
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        }
    }
    @MainActor func testAutomaticDraftSaveRestoreAndSourceRecovery() async throws {
        try await withWorkspace { root, sourceURL in
            let wizard = CustomShapeDraftWizardModel(store: CustomShapeStore(root: root))
            await wizard.readFile(sourceURL)
            XCTAssertTrue(wizard.canSave); XCTAssertTrue(wizard.isDirty)
            let saved = await wizard.save()
            let record = try XCTUnwrap(saved)
            XCTAssertFalse(wizard.isDirty); XCTAssertFalse(wizard.canSave)
            XCTAssertNil(record.generation); XCTAssertNil(record.certification); XCTAssertNil(record.assetSHA256)
            XCTAssertEqual(record.options.neckSelection, .automaticStandard)
            // Moving the original file must not affect the library's own SVG snapshot.
            try FileManager.default.moveItem(at: sourceURL, to: sourceURL.appendingPathExtension("moved"))
            let restored = CustomShapeDraftWizardModel(store: CustomShapeStore(root: root))
            restored.prepareRestore(id: record.id)
            await restored.restore(id: record.id, expectedRevision: record.revision)
            XCTAssertEqual(restored.document?.sourceSVG, source)
            XCTAssertEqual(restored.options, wizard.options); XCTAssertEqual(restored.id, record.id)
            XCTAssertEqual(restored.expectedRevision, record.revision); XCTAssertFalse(restored.isDirty)
            let library = CustomShapeDraftLibraryModel(store: CustomShapeStore(root: root))
            await library.refresh()
            XCTAssertEqual(library.items.count, 1); XCTAssertTrue(try XCTUnwrap(library.items.first).isReadable)
            XCTAssertTrue(CustomShapeDraftLibraryModel.displayedIssues(try XCTUnwrap(library.items.first)).isEmpty, "正常未认证草稿不应显示来源或历史结果损坏")
        }
    }
    @MainActor func testCompleteManualSelectionPersistsAndPartialSelectionCannotOverwrite() async throws {
        try await withWorkspace { root, sourceURL in
            let wizard = CustomShapeDraftWizardModel(store: CustomShapeStore(root: root))
            await wizard.readFile(sourceURL)
            let frame = try XCTUnwrap(wizard.document?.frame)
            let options = try CustomShapeImportOptions(neckSelection: .nozzle(base: .init(x: 0.2, y: 0.9), directionX: 0.1, directionY: 0.3), neckLengthMultiplier: 1.23, previewFrame: frame)
            wizard.options = options
            let firstSaved = await wizard.save()
            let first = try XCTUnwrap(firstSaved)
            wizard.options = nil // The real preview publishes nil for an unfinished region or direction.
            XCTAssertTrue(wizard.isDirty); XCTAssertFalse(wizard.canSave)
            let partialSaved = await wizard.save()
            XCTAssertNil(partialSaved)
            let snapshot = try CustomShapeStore(root: root).loadDraft(id: first.id)
            XCTAssertEqual(snapshot.record.revision, first.revision); XCTAssertEqual(snapshot.record.options, options)
            let restored = CustomShapeDraftWizardModel(store: CustomShapeStore(root: root))
            await restored.restore(id: first.id, expectedRevision: first.revision)
            XCTAssertEqual(restored.options, options); XCTAssertFalse(restored.isDirty)
        }
    }
    @MainActor func testSaveConflictPreservesUserInputAndCurrentRevision() async throws {
        try await withWorkspace { root, sourceURL in
            let store = CustomShapeStore(root: root)
            let wizard = CustomShapeDraftWizardModel(store: store)
            await wizard.readFile(sourceURL)
            let firstSaved = await wizard.save()
            let first = try XCTUnwrap(firstSaved)
            let other = try store.save(id: first.id, expectedRevision: first.revision, displayName: "另一处名称", originalFilename: first.originalFilename, sourceSVG: source, options: first.options)
            wizard.displayName = "未保存名称"
            let conflictResult = await wizard.save()
            XCTAssertNil(conflictResult)
            XCTAssertEqual(wizard.displayName, "未保存名称"); XCTAssertTrue(wizard.isDirty)
            XCTAssertEqual(wizard.expectedRevision, first.revision); XCTAssertNotNil(wizard.errorMessage)
            XCTAssertEqual(try store.loadDraft(id: first.id).record, other)
        }
    }
    @MainActor func testReadAndRestoreFailureRetainCurrentDocumentAndEdits() async throws {
        try await withWorkspace { root, sourceURL in
            let wizard = CustomShapeDraftWizardModel(store: CustomShapeStore(root: root))
            await wizard.readFile(sourceURL)
            wizard.displayName = "正在编辑"
            let originalOptions = wizard.options
            let bad = sourceURL.deletingLastPathComponent().appendingPathComponent("bad.svg")
            try Data("<svg viewBox=\"0 0 100 100\"><path d=\"M bad\"/></svg>".utf8).write(to: bad)
            await wizard.readFile(bad)
            XCTAssertEqual(wizard.document?.sourceSVG, source); XCTAssertEqual(wizard.displayName, "正在编辑")
            XCTAssertEqual(wizard.options, originalOptions); XCTAssertTrue(wizard.isDirty); XCTAssertNotNil(wizard.errorMessage)
            await wizard.restore(id: CustomShapeID(), expectedRevision: nil)
            XCTAssertEqual(wizard.document?.sourceSVG, source); XCTAssertEqual(wizard.displayName, "正在编辑")
            XCTAssertEqual(wizard.options, originalOptions); XCTAssertFalse(wizard.isReading)
            XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        }
    }
}
