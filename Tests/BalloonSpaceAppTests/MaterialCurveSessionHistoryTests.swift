import Foundation
import Testing
import BalloonCore
@testable import BalloonSpace

private final class CurveSessionMemoryModel: MaterialCurveLibraryModel {
    var settings = AppSettings()
    var materialCurvesUnreadable = false
    var refuseRestore = false

    func materialCurveEditor(for curve: MaterialCurveConfiguration) -> MaterialCurveSettingsEditor {
        MaterialCurveSettingsEditor(curve: curve, current: { self.settings.materialCurves },
            commit: { self.settings.materialCurves = $0 }, backupRoot: nil)
    }
    func selectMaterialCurve(_ id: String?) throws {
        settings.materialCurves = try MaterialCurveLibrary(configurations: settings.materialCurves.configurations, selectedID: id)
    }
    func restoreMaterialCurveLibrary(_ data: Data, replacing expected: MaterialCurveLibrary) throws {
        try restoreMaterialCurveLibrary(MaterialCurveLibrary.read(data), replacing: expected)
    }
    func restoreMaterialCurveLibrary(_ library: MaterialCurveLibrary, replacing expected: MaterialCurveLibrary) throws {
        if refuseRestore { throw MaterialCurveFailure.staleEditor }
        guard settings.materialCurves == expected else { throw MaterialCurveFailure.staleEditor }
        settings.materialCurves = library
    }
}

@Suite struct MaterialCurveSessionHistoryTests {
    @Test func undoAndRedoSurviveClosingAndReopeningLibrary() throws {
        let model = CurveSessionMemoryModel()
        let session = MaterialCurveLibrarySession(model: model, backupRoot: nil)
        let initial = model.settings.materialCurves
        session.appear()
        session.edit(try MaterialCurveEditorForm.example(name: "Example"))
        let editor = try #require(session.editor)
        try editor.save()
        session.finishEditor(editor, saved: true)
        let saved = model.settings.materialCurves
        #expect(saved != initial)
        session.disappear()
        session.appear()
        #expect(session.canUndoChange)
        session.undoChange()
        #expect(model.settings.materialCurves == initial)
        session.disappear()
        session.appear()
        #expect(session.canRedoChange)
        session.redoChange()
        #expect(model.settings.materialCurves == saved)
    }

    @Test func undoRedoRestoresAppliedSelectionAndKeepsLaterSelection() throws {
        let model = CurveSessionMemoryModel()
        let first = try MaterialCurveEditorForm.example(name: "First")
        model.settings.materialCurves = try MaterialCurveLibrary(configurations: [first], selectedID: first.id)
        let session = MaterialCurveLibrarySession(model: model, backupRoot: nil)
        session.appear()
        session.edit(try MaterialCurveEditorForm.example(name: "Second"))
        let editor = try #require(session.editor)
        try editor.save(applyToFutureBirths: true)
        session.finishEditor(editor, saved: true)
        let saved = model.settings.materialCurves
        session.undoChange()
        #expect(model.settings.materialCurves.selectedID == first.id)
        session.redoChange()
        #expect(model.settings.materialCurves == saved)
        session.select(first)
        session.undoChange()
        session.redoChange()
        #expect(model.settings.materialCurves.selectedID == first.id)
    }

    @Test func failedUndoRemainsAvailableForRetry() throws {
        let model = CurveSessionMemoryModel()
        let session = MaterialCurveLibrarySession(model: model, backupRoot: nil)
        session.appear()
        session.edit(try MaterialCurveEditorForm.example(name: "Example"))
        let editor = try #require(session.editor)
        try editor.save()
        session.finishEditor(editor, saved: true)
        let saved = model.settings.materialCurves
        model.refuseRestore = true
        session.undoChange()
        #expect(model.settings.materialCurves == saved)
        #expect(session.canUndoChange)
        model.refuseRestore = false
        session.undoChange()
        #expect(model.settings.materialCurves == .empty)
        #expect(session.canRedoChange)
    }

    @Test func changedLibraryDoesNotConsumeUndo() throws {
        let model = CurveSessionMemoryModel()
        let session = MaterialCurveLibrarySession(model: model, backupRoot: nil)
        session.appear()
        session.edit(try MaterialCurveEditorForm.example(name: "Example"))
        let editor = try #require(session.editor)
        try editor.save()
        session.finishEditor(editor, saved: true)
        let saved = model.settings.materialCurves
        model.settings.materialCurves = .empty
        session.undoChange()
        #expect(session.canUndoChange)
        model.settings.materialCurves = saved
        session.undoChange()
        #expect(model.settings.materialCurves == .empty)
    }

    @Test func replacementFailureKeepsPreviewAndRetryBacksUpOriginal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let model = CurveSessionMemoryModel()
        let old = try MaterialCurveEditorForm.example(name: "Old")
        let new = try MaterialCurveEditorForm.example(name: "New")
        let original = try MaterialCurveLibrary(configurations: [old], selectedID: old.id)
        let imported = try MaterialCurveLibrary(configurations: [new], selectedID: new.id)
        model.settings.materialCurves = original
        let file = root.appendingPathComponent("import.bscurve")
        try imported.savedData().write(to: file)
        let session = MaterialCurveLibrarySession(model: model, backupRoot: root)
        session.appear()
        let complete = try #require(session.prepareImport())
        complete(.success(file))
        let request = try #require(session.pendingImport)
        model.refuseRestore = true
        session.confirmImport(requestID: request.id)
        #expect(model.settings.materialCurves == original)
        #expect(session.pendingImport?.id == request.id)
        #expect(!session.canUndoChange)
        model.refuseRestore = false
        session.confirmImport(requestID: request.id)
        #expect(model.settings.materialCurves == imported)
        #expect(session.pendingImport == nil)
        let backupDirectory = root.appendingPathComponent("curve-backups")
        let backups = try FileManager.default.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)
        #expect(!backups.isEmpty)
        for backup in backups {
            #expect(try MaterialCurveLibrary.read(Data(contentsOf: backup)) == original)
        }
        session.undoChange()
        #expect(model.settings.materialCurves == original)
        session.redoChange()
        #expect(model.settings.materialCurves == imported)
    }
}
