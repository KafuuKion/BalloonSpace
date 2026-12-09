import Testing
import Foundation
import BalloonCore
@testable import BalloonSpace

/// Material-curve editing gaps (BACKLOG 材料编辑与长期曲线): CSV import of the
/// real long curve, no silent loss of an edited draft, backup before an edit
/// overwrites a curve, and save-as. Library logic only; never runs the App or
/// touches ~/Library. Temporary files live under the system temp directory.
@Suite struct MaterialCurveGapTests {
    static let realCSV = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("data/physics/pressure-curve.csv")

    private func temporaryRoot() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("balloonspace-material-gap-tests-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func curve(id: String = "curve-a", name: String = "A") throws -> MaterialCurveConfiguration {
        try MaterialCurveConfiguration(id: id, name: name, maxStretch: 3,
            points: [.init(stretch: 1, tensionNPerM: 0), .init(stretch: 2, tensionNPerM: 10),
                     .init(stretch: 3, tensionNPerM: 30)],
            pressurePreview: .init(unstretchedRadiusM: 0.035))
    }

    @Test func realCSVImportKeepsEveryKnotAndRoundTrips() throws {
        let before = try Data(contentsOf: Self.realCSV)
        let csv = try MaterialCurveCSV.read(Self.realCSV)
        let rows = String(decoding: before, as: UTF8.self).split(separator: "\n").dropFirst()
            .map { $0.split(separator: ",").map { Double(String($0).trimmingCharacters(in: .whitespaces))! } }

        // λ = 1.005 … 5.795 in steps of 0.005; the file has no trailing newline, so `wc -l` shows 959.
        #expect(rows.count == 959)
        #expect(csv.fileKnots == 959)
        #expect(csv.addedStartKnot && csv.tensionFromFile)
        let points = csv.curve.points
        #expect(points.count == 960)
        #expect(points[0].stretch == 1 && points[0].tensionNPerM == 0)
        #expect(zip(points.dropFirst(), rows).allSatisfy { $0.stretch == $1[0] && $0.tensionNPerM == $1[2] })
        #expect(csv.curve.maxStretch == rows.last![0])

        // The file's r₀/scale is 0.035 m; ΔP agrees with 2T·scale/(λr₀) to ~3e-6.
        #expect(csv.curve.pressurePreview.unstretchedRadiusM == 0.035)
        #expect(csv.curve.pressurePreview.tensionScale == 1)
        #expect(abs(csv.derivedRadiusPerScale! / 0.035 - 1) < 1e-6)
        #expect(csv.maxRelativePressureError! < 1e-5)
        for (point, row) in zip(points.dropFirst(), rows) {
            let p = try csv.curve.pressure(point.stretch)
            #expect(abs(p.overpressurePa - row[1]) / row[1] < 1e-5)
        }

        // Added as a copy, then saved and read back through the library file path.
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let existing = try MaterialCurveLibrary(configurations: [curve()], selectedID: "curve-a")
        let library = try MaterialCurveLibraryFile.appendCopies(from: csv.library, to: existing)
        let saved = root.appendingPathComponent("library.bscurve")
        try library.savedData().write(to: saved)
        let read = try MaterialCurveLibraryFile.readLibrary(saved)
        #expect(read == library)
        #expect(read.configurations.count == 2 && read.selectedID == "curve-a")
        #expect(read.configurations[1].points == points)

        #expect(try Data(contentsOf: Self.realCSV) == before)
        #expect(!materialCurveCSVNote(csv).isEmpty)
    }

    @Test func badCSVRowsAreRejectedWithTheirLine() throws {
        // ΔP and T agree on every row, but T falls on line 4.
        let nonmonotone = "lambda,dP_Pa,T_N_per_m\n1.1,100,1.925\n1.2,200,4.2\n1.3,0,0\n"
        #expect(throws: MaterialCurveCSV.Failure.row(line: 4, reason: "nonmonotone")) {
            try MaterialCurveCSV.parse(nonmonotone, name: "x", radius: 0.035, scale: 1)
        }
        let dpOnlyNonmonotone = "lambda,dP_Pa\n1.1,100\n1.2,200\n1.3,10\n"
        #expect(throws: MaterialCurveCSV.Failure.row(line: 4, reason: "nonmonotone")) {
            try MaterialCurveCSV.parse(dpOnlyNonmonotone, name: "x", radius: 0.035, scale: 1)
        }
        #expect(throws: MaterialCurveCSV.Failure.row(line: 3, reason: "number")) {
            try MaterialCurveCSV.parse("lambda,dP_Pa\n1.1,100\n1.2,abc\n", name: "x", radius: 0.035, scale: 1)
        }
        #expect(throws: MaterialCurveCSV.Failure.row(line: 2, reason: "range")) {
            try MaterialCurveCSV.parse("lambda,dP_Pa\n0.9,100\n", name: "x", radius: 0.035, scale: 1)
        }
        #expect(throws: MaterialCurveCSV.Failure.header) {
            try MaterialCurveCSV.parse("stretch,tension\n1.1,1\n", name: "x", radius: 0.035, scale: 1)
        }
        // A T column that disagrees with ΔP is refused, not silently preferred.
        #expect(throws: MaterialCurveCSV.Failure.self) {
            try MaterialCurveCSV.parse("lambda,dP_Pa,T_N_per_m\n1.1,100,1.925\n1.2,200,4.2\n1.3,300,9\n",
                                       name: "x", radius: 0.035, scale: 1)
        }
    }

    @Test func pressureOnlyCSVConvertsWithFormRadiusAndScale() throws {
        let rows: [(Double, Double)] = [(1.1, 100), (1.5, 300), (2.25, 410.5)]
        let text = "lambda,dP_Pa\n" + rows.map { "\($0.0),\($0.1)" }.joined(separator: "\n")
        let csv = try MaterialCurveCSV.parse(text, name: "dp", radius: 0.05, scale: 2)
        #expect(!csv.tensionFromFile && csv.addedStartKnot && csv.fileKnots == 3)
        #expect(csv.curve.pressurePreview.unstretchedRadiusM == 0.05 && csv.curve.pressurePreview.tensionScale == 2)
        for (point, row) in zip(csv.curve.points.dropFirst(), rows) {
            #expect(point.stretch == row.0)
            #expect(point.tensionNPerM == row.1 * row.0 * 0.05 / (2 * 2))
            #expect(abs(try csv.curve.pressure(row.0).overpressurePa - row.1) / row.1 < 1e-12)
        }
        #expect(materialCurveCSVNote(csv).contains("T = ΔP"))
    }

    @Test func formIsDirtyOnlyAfterRealChangesAndRevertRestores() throws {
        var form = MaterialCurveEditorForm(try curve())
        #expect(!form.isDirty)
        form.name = "B"
        #expect(form.isDirty)
        form.name = "A"
        #expect(!form.isDirty)
        form.rows[1].tension = "12"
        #expect(form.isDirty)
        form.revert()
        #expect(!form.isDirty && form.rows[1].tension == String(10.0))
        _ = try form.insertPoint()
        #expect(form.isDirty && form.canUndoPointEdit)
        form.maximum = "not a number"
        #expect(form.isDirty)
        form.revert()
        #expect(!form.isDirty && !form.canUndoPointEdit && form.rows.count == 3)
    }

    @Test func savingAnEditBacksUpTheOriginalLibrary() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = try MaterialCurveLibrary(configurations: [curve()], selectedID: "curve-a")
        var stored = original
        let editor = MaterialCurveSettingsEditor(curve: original.configurations[0], current: { stored },
                                                 commit: { stored = $0 }, backupRoot: root)
        var form = MaterialCurveEditorForm(editor.draft)
        form.rows[1].tension = "12"
        editor.draft = try form.draft()
        try editor.save()

        #expect(stored.configurations[0].points[1].tensionNPerM == 12)
        let name = try #require(editor.lastBackup)
        let backup = root.appendingPathComponent("curve-backups").appendingPathComponent(name)
        #expect(try MaterialCurveLibraryFile.readLibrary(backup) == original)
    }

    @Test func saveAsAddsANewCurveAndLeavesTheOriginal() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = try MaterialCurveLibrary(configurations: [curve()], selectedID: "curve-a")
        var stored = original
        let editor = MaterialCurveSettingsEditor(curve: original.configurations[0], current: { stored },
                                                 commit: { stored = $0 }, backupRoot: root)
        var form = MaterialCurveEditorForm(editor.draft)
        form.name = "A copy"
        form.rows[1].tension = "12"
        editor.draft = try form.draft()
        try editor.save(asNewCurve: true)

        #expect(stored.configurations.count == 2)
        #expect(stored.configurations[0] == original.configurations[0])
        #expect(stored.selectedID == "curve-a")
        let added = stored.configurations[1]
        #expect(added.id != "curve-a" && added.name == "A copy" && added.points[1].tensionNPerM == 12)
        #expect(editor.lastBackup == nil)
        // A closed editor cannot save twice.
        #expect(throws: MaterialCurveFailure.staleEditor) { try editor.save(asNewCurve: true) }
    }

    // MARK: Repeated import and an unreadable stored library

    @Test func importingIdenticalContentAgainDoesNotStackADuplicate() throws {
        let existing = try curve(id: "curve-a", name: "A")
        let original = try MaterialCurveLibrary(configurations: [existing], selectedID: "curve-a")
        // Same content under a fresh id, as every re-import of the same file produces.
        let again = try MaterialCurveLibrary(configurations: [try curve(id: "other-id", name: "A")])
        let outcome = try MaterialCurveLibraryFile.appendNewCopies(from: again, to: original)
        #expect(outcome.added.isEmpty)
        #expect(outcome.alreadyPresent == ["A"])
        #expect(outcome.library == original)
        #expect(materialCurveAlreadyPresentMessage(outcome.alreadyPresent).contains("「A」"))

        // Different content under the same name is still added as a copy.
        let changed = try MaterialCurveConfiguration(id: "c3", name: "A", maxStretch: 3,
            points: [.init(stretch: 1, tensionNPerM: 0), .init(stretch: 2, tensionNPerM: 11),
                     .init(stretch: 3, tensionNPerM: 30)],
            pressurePreview: .init(unstretchedRadiusM: 0.035))
        let mixed = try MaterialCurveLibrary(configurations: [try curve(id: "x", name: "A"), changed])
        let second = try MaterialCurveLibraryFile.appendNewCopies(from: mixed, to: original)
        #expect(second.added.count == 1 && second.added[0].name == "A" && second.added[0].points[1].tensionNPerM == 11)
        #expect(second.alreadyPresent == ["A"])
        #expect(second.library.configurations.count == 2 && second.library.configurations[0] == existing)
        #expect(second.library.selectedID == "curve-a")

        // A file that repeats the same curve twice adds it once.
        let twice = try MaterialCurveLibrary(configurations: [try curve(id: "p", name: "B"), try curve(id: "q", name: "B")])
        let third = try MaterialCurveLibraryFile.appendNewCopies(from: twice, to: original)
        #expect(third.added.count == 1 && third.alreadyPresent == ["B"])

        // The plain append used by tests and exports is unchanged.
        #expect(try MaterialCurveLibraryFile.appendCopies(from: again, to: original).configurations.count == 2)
    }

    @Test func anUnreadableStoredLibraryRefusesSavesAndStaysUntouched() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = try MaterialCurveLibrary(configurations: [curve()], selectedID: "curve-a")
        var stored = original
        var committed = 0
        let editor = MaterialCurveSettingsEditor(curve: original.configurations[0], current: { stored },
                                                 commit: { stored = $0; committed += 1 }, backupRoot: root,
                                                 libraryUnreadable: { true })
        var form = MaterialCurveEditorForm(editor.draft)
        form.rows[1].tension = "12"
        editor.draft = try form.draft()
        #expect(throws: MaterialCurveLibraryUnreadable.self) { try editor.save() }
        #expect(throws: MaterialCurveLibraryUnreadable.self) { try editor.save(asNewCurve: true) }
        #expect(committed == 0 && stored == original && editor.lastBackup == nil)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("curve-backups").path))

        #expect(throws: MaterialCurveLibraryUnreadable.self) {
            try MaterialCurveLibraryUnreadable.refuseWriteIfUnreadable(true)
        }
        #expect(throws: Never.self) { try MaterialCurveLibraryUnreadable.refuseWriteIfUnreadable(false) }
    }

    @Test func unreadableLibraryMessagesAreDistinctFromTheEmptyLibraryMessage() {
        let empty = "曲线库为空。新建示例或导入已有曲线库。"
        let unreadable = "曲线库无法读取，此版本无法显示其中的曲线。文件保持原样，未被改动；为避免覆盖，已禁止修改曲线库。"
        #expect(empty != unreadable)
        let previous = Localization.current
        defer { Localization.current = previous }
        for language in [AppLanguage.en, .ja] {
            Localization.current = language
            #expect(L(unreadable) != L(empty) && L(unreadable) != unreadable)
        }
    }

    // MARK: Editor preview overpressure, ambient shortcut, and edit undo/redo

    @Test func previewControlOverpressureMatchesOverpressureAtEveryKnot() throws {
        let c = try curve()
        let form = MaterialCurveEditorForm(c)
        let preview = try form.preview()
        #expect(preview.controlPressure.count == form.rows.count)
        #expect(preview.controlOverpressure.count == form.rows.count)

        let ambient = c.pressurePreview.ambientPressurePa
        for (row, knot) in zip(form.rows, preview.tensionKnots) {
            let sample = try c.pressure(knot.stretch)
            let absolute = try #require(preview.controlPressure[row.id])
            let overpressure = try #require(preview.controlOverpressure[row.id])
            #expect(absolute == sample.absolutePressurePa)
            #expect(overpressure == sample.overpressurePa)
            #expect(abs((absolute - ambient) - overpressure) < 1e-9)
        }
        #expect(preview.controlOverpressure[form.rows[0].id] == 0)
    }

    @Test func setAmbientPressureUpdatesPreviewAndParticipatesInUndoRedo() throws {
        var form = MaterialCurveEditorForm(try curve())
        let rowID = form.rows[1].id
        let initialPreview = try form.preview()
        let initialAbsolute = try #require(initialPreview.controlPressure[rowID])
        let initialOverpressure = try #require(initialPreview.controlOverpressure[rowID])

        form.setAmbientPressure(85_000)
        #expect(form.ambient == String(85_000.0))
        #expect(form.canUndoPointEdit && !form.canRedoPointEdit)
        let updatedPreview = try form.preview()
        let updatedAbsolute = try #require(updatedPreview.controlPressure[rowID])
        let updatedOverpressure = try #require(updatedPreview.controlOverpressure[rowID])
        #expect(updatedOverpressure == initialOverpressure)
        #expect(abs((initialAbsolute - updatedAbsolute) - (101_325 - 85_000)) < 1e-9)

        // Repeating the same ambient value is a no-op in history.
        form.setAmbientPressure(85_000)
        #expect(form.undoPointEdit() == nil)
        #expect(form.ambient == String(101_325.0))
        #expect(!form.canUndoPointEdit && form.canRedoPointEdit)
        #expect((try form.preview()).controlPressure[rowID] == initialAbsolute)

        #expect(form.redoPointEdit() == nil)
        #expect(form.ambient == String(85_000.0))
        #expect(form.canUndoPointEdit && !form.canRedoPointEdit)
        #expect((try form.preview()).controlPressure[rowID] == updatedAbsolute)
    }

    @Test func committedTextEditsAndRowEditsUndoAndRedoTogether() throws {
        var form = MaterialCurveEditorForm(try curve())

        // No-op commit leaves history empty.
        let noop = form.captureSnapshot()
        form.recordEdit(from: noop)
        #expect(!form.canUndoPointEdit && !form.canRedoPointEdit)

        let beforeName = form.captureSnapshot()
        form.name = "Renamed"
        form.recordEdit(from: beforeName)

        let beforeMax = form.captureSnapshot()
        form.maximum = "4"
        form.rows[2].tension = "40"
        form.recordEdit(from: beforeMax)

        let beforeTension = form.captureSnapshot()
        form.rows[1].tension = "15"
        form.recordEdit(from: beforeTension)

        let insertedID = try form.insertPoint(after: form.rows[0].id)
        #expect(form.rows.count == 4)
        form.removePoint(id: insertedID)
        #expect(form.rows.count == 3)

        // Undo remove -> restores inserted row and returns its ID for scrolling.
        #expect(form.undoPointEdit() == insertedID)
        #expect(form.rows.count == 4 && form.rows.contains(where: { $0.id == insertedID }))

        // Undo insert -> removes inserted row, keeps earlier text edit.
        #expect(form.undoPointEdit() == nil)
        #expect(form.rows.count == 3 && form.rows[1].tension == "15")

        // Undo tension, maximum+tension, and name edits in reverse order.
        #expect(form.undoPointEdit() == nil)
        #expect(form.rows[1].tension == String(10.0))

        #expect(form.undoPointEdit() == nil)
        #expect(form.maximum == String(3.0) && form.rows[2].tension == String(30.0))

        #expect(form.undoPointEdit() == nil)
        #expect(form.name == "A" && !form.canUndoPointEdit && !form.isDirty)
        #expect(form.canRedoPointEdit)

        // Redo all 5 edits back to the removed state.
        #expect(form.redoPointEdit() == nil)
        #expect(form.name == "Renamed")

        #expect(form.redoPointEdit() == nil)
        #expect(form.maximum == "4" && form.rows[2].tension == "40")

        #expect(form.redoPointEdit() == nil)
        #expect(form.rows[1].tension == "15")

        #expect(form.redoPointEdit() == insertedID)
        #expect(form.rows.count == 4 && form.rows.contains(where: { $0.id == insertedID }))

        #expect(form.redoPointEdit() == nil)
        #expect(form.rows.count == 3 && !form.canRedoPointEdit)

        form.revert()
        #expect(!form.canUndoPointEdit && !form.canRedoPointEdit && !form.isDirty)
    }

    // MARK: Applying selected curve to future births and physics plumbing

    @Test func saveApplyingToFutureBirthsSelectsSavedCurve() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try curve(id: "curve-a", name: "A")
        let second = try curve(id: "curve-b", name: "B")
        let original = try MaterialCurveLibrary(configurations: [first, second], selectedID: nil)
        var stored = original
        let editor = MaterialCurveSettingsEditor(curve: second, current: { stored },
                                                 commit: { stored = $0 }, backupRoot: root)
        var form = MaterialCurveEditorForm(editor.draft)
        form.rows[1].tension = "14"
        editor.draft = try form.draft()
        try editor.save(applyToFutureBirths: true)

        #expect(editor.appliedToFutureBirths)
        #expect(stored.selectedID == "curve-b")
        #expect(stored.configurations[1].points[1].tensionNPerM == 14)
        #expect(editor.lastBackup != nil)
    }

    @Test func selectedMaterialCurveMapsIntoPhysicsSettingsAndClearsWhenUnselected() throws {
        let first = try curve(id: "curve-a", name: "A")
        let second = try curve(id: "curve-b", name: "B")
        var settings = AppSettings()
        settings.materialCurves = try MaterialCurveLibrary(configurations: [first, second], selectedID: "curve-b")
        try NC7StableValidation.settings(settings)

        let applied = NC7AppliedSettings.physics(settings)
        #expect(applied.latex.customCurve == second)
        try NC7StableValidation.latexProperties(applied.latex)

        settings.materialCurves = try MaterialCurveLibrary(configurations: [first, second], selectedID: nil)
        try NC7StableValidation.settings(settings)

        let cleared = NC7AppliedSettings.physics(settings)
        #expect(cleared.latex.customCurve == nil)
        let incrementalCleared = NC7AppliedSettings.physics(settings, over: applied, replacing: applied)
        #expect(incrementalCleared.latex.customCurve == nil)
        try NC7StableValidation.latexProperties(cleared.latex)
    }
}
