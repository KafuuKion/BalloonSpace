import SwiftUI
import AppKit
import UniformTypeIdentifiers
import BalloonCore

/// Library-only entry for requirements §4.1.4.4 / Q5: edit monotone T(λ),
/// preview derived spherical pressure and choose a curve for future balloons.
struct MaterialCurveLibraryView: View {
    @ObservedObject var model: SettingsModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session: MaterialCurveLibrarySession
    @State private var importing = false
    @State private var exporting = false
    @State private var importCompletion: ((Result<URL, Error>) -> Void)?
    @State private var exportCompletion: ((Result<URL, Error>) -> Void)?

    init(model: SettingsModel, session: MaterialCurveLibrarySession? = nil) {
        self.model = model
        _session = StateObject(wrappedValue: session ?? model.materialCurveLibrarySession)
    }

    var body: some View {
        // Capture the completion belonging to this rendered request. Later renders
        // must not retarget an already-running panel's result to another request.
        let completeImport = importCompletion
        let completeExport = exportCompletion
        return VStack(alignment: .leading, spacing: 12) {
            Text(L("材料曲线库")).font(.title2)
            Text(L("编辑单调张力曲线并预览球形压力；选中后应用于后续新增气球。"))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let request = session.pendingImport {
                importPreview(request)
            } else if let editor = session.editor {
                let duplicateLabel = materialCurveDuplicateLabels(editor.original.configurations)[editor.draft.id]
                MaterialCurveDraftView(editor: editor, duplicateLabel: duplicateLabel,
                                       currentAmbientPressurePa: model.settings.ambientPressure) { saved in
                    session.finishEditor(editor, saved: saved)
                }
                .id(ObjectIdentifier(editor))
            } else {
                library
                if !session.status.isEmpty { Text(session.status).font(.callout).textSelection(.enabled) }
                if session.canUndoChange || session.canRedoChange {
                    HStack {
                        Button(L("撤销曲线库更改")) { session.undoChange() }
                            .disabled(!session.canUndoChange)
                            .keyboardShortcut("z", modifiers: .command)
                        Button(L("重做曲线库更改")) { session.redoChange() }
                            .disabled(!session.canRedoChange)
                            .keyboardShortcut("z", modifiers: [.command, .shift])
                    }
                }
                HStack {
                    Button(L("新建示例曲线")) { session.newExample() }
                    .disabled(model.settings.materialCurves.configurations.count >= 64 || model.materialCurvesUnreadable)
                    Button(L("导入曲线库或 CSV…")) {
                        importCompletion = session.prepareImport()
                        importing = importCompletion != nil
                    }
                    .disabled(model.materialCurvesUnreadable)
                    // Unreadable: the saved library in memory is the empty stand-in, so an export would write an
                    // empty file under the ordinary library name (the stored bytes stay untouched on disk).
                    Button(L("导出已保存的库…")) { beginExport() }
                    .disabled(model.materialCurvesUnreadable)
                    Button(L("清除曲线选择")) { session.select(nil) }
                        .disabled(model.settings.materialCurves.selectedID == nil)
                    Spacer()
                    Button(L("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 740, idealWidth: 800, minHeight: 640, idealHeight: 680)
        .interactiveDismissDisabled(session.editor != nil || session.pendingImport != nil)
        .background(MaterialCurveSheetTerminationPolicy(
            requiresDecision: session.editor != nil || session.pendingImport != nil))
        .onAppear { session.appear() }
        .onDisappear { session.disappear() }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: MaterialCurveLibraryDocument.readableContentTypes + [.commaSeparatedText],
                      allowsMultipleSelection: false) { result in
            completeImport?(result.flatMap { urls in
                guard let url = urls.first else { return .failure(CocoaError(.fileReadUnknown)) }
                return .success(url)
            })
        } onCancellation: {
            completeImport?(.failure(CocoaError(.userCancelled)))
        }
        .fileExporter(isPresented: $exporting, document: MaterialCurveLibraryDocument(data: session.exportData),
                      contentTypes: [MaterialCurveLibraryDocument.contentType], defaultFilename: session.exportFilename) { result in
            completeExport?(result)
        } onCancellation: {
            completeExport?(.failure(CocoaError(.userCancelled)))
        }
    }

    private func importPreview(_ request: MaterialCurveLibrarySession.PendingImport) -> some View {
        let configurations = request.imported.configurations
        let duplicateLabels = materialCurveDuplicateLabels(configurations)
        return VStack(alignment: .leading, spacing: 8) {
            Text(L("导入文件中的曲线？")).font(.headline)
            Text(String(format: L("文件中有 %d 条曲线。勾选只影响添加副本；替换会导入文件中的整个曲线库及其曲线选择。"),
                        request.count))
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            if let note = request.note {
                Text(note).font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(configurations, id: \.id) { curve in
                        Toggle(isOn: Binding(
                            get: { request.copyIDs.contains(curve.id) },
                            set: { session.selectImportCopy(curve.id, included: $0, requestID: request.id) }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(curve.name)
                                if let duplicateLabel = duplicateLabels[curve.id] {
                                    Text(duplicateLabel).font(.caption).foregroundStyle(.secondary)
                                }
                                Text(materialCurveImportPreviewDetail(curve))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            if !session.status.isEmpty {
                Text(session.status).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            HStack {
                Button(L("取消"), role: .cancel) { session.cancelImport(requestID: request.id) }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("添加为副本")) { session.confirmImport(requestID: request.id, appendCopies: true) }
                    .disabled(!request.canAppendCopies)
                Button(L("替换曲线库"), role: .destructive) { session.confirmImport(requestID: request.id) }
                    .disabled(request.note != nil)
            }
        }
    }

    private func beginExport(curveID: String? = nil) {
        guard let completion = session.prepareExport(curveID: curveID) else { return }
        exportCompletion = completion
        exporting = true
    }

    private var library: some View {
        let configurations = model.settings.materialCurves.configurations
        let duplicateLabels = materialCurveDuplicateLabels(configurations)
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if model.materialCurvesUnreadable {
                    Text(L("曲线库无法读取，此版本无法显示其中的曲线。文件保持原样，未被改动；为避免覆盖，已禁止修改曲线库。"))
                        .foregroundStyle(.orange).padding(.vertical, 24)
                        .fixedSize(horizontal: false, vertical: true)
                } else if configurations.isEmpty {
                    Text(L("曲线库为空。新建示例或导入已有曲线库。"))
                        .foregroundStyle(.secondary).padding(.vertical, 24)
                }
                ForEach(configurations, id: \.id) { curve in
                    let selected = model.settings.materialCurves.selectedID == curve.id
                    let duplicateLabel = duplicateLabels[curve.id]
                    let accessibleName = duplicateLabel.map { curve.name + ", " + $0 } ?? curve.name
                    HStack {
                        Button {
                            session.select(curve)
                        } label: {
                            Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        }
                        .buttonStyle(.borderless)
                        .disabled(model.materialCurvesUnreadable)
                        .help(L("选择此曲线应用于后续新增气球"))
                        .accessibilityLabel(L(selected ? "已选曲线" : "选择曲线") + " " + accessibleName)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(curve.name).lineLimit(2)
                            if let duplicateLabel {
                                Text(duplicateLabel).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(String(format: L("%d 个控制点 · 最大拉伸比 %.4g · 未认证"), curve.points.count, curve.maxStretch))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L("编辑曲线")) { session.edit(curve) }
                            .accessibilityLabel(L("编辑曲线") + " " + accessibleName)
                        Button(L("导出此曲线…")) { beginExport(curveID: curve.id) }
                            .accessibilityLabel(L("导出此曲线…") + " " + accessibleName)
                    }
                    .padding(10)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    .contextMenu {
                        Button(L("移除此曲线"), role: .destructive) { session.remove(curve) }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

/// Disambiguate imported copies in display order without changing archived names.
private func materialCurveDuplicateLabels(_ configurations: [MaterialCurveConfiguration]) -> [String: String] {
    let groups = Dictionary(grouping: configurations, by: \.name)
    let format = L("同名曲线 %d/%d")
    let pairs = groups.values.filter { $0.count > 1 }.flatMap { sameName in
        sameName.enumerated().map { index, curve in
            (curve.id, String(format: format, index + 1, sameName.count))
        }
    }
    return Dictionary(uniqueKeysWithValues: pairs)
}

private func materialCurveImportPreviewDetail(_ curve: MaterialCurveConfiguration) -> String {
    let pressure = curve.pressurePreview.ambientPressurePa.formatted(.number.precision(.fractionLength(0...6)))
    return String(format: L("参考压 %@ Pa · %d 个控制点"), pressure, curve.points.count)
}

/// Ephemeral UI ownership for one appearance and one panel request. The durable
/// model and custom-physics quarantine are unchanged. The callback factories are
/// also the explicit offscreen injection boundary; they never create file panels.
protocol MaterialCurveLibraryModel: AnyObject {
    var settings: AppSettings { get }
    var materialCurvesUnreadable: Bool { get }
    func materialCurveEditor(for curve: MaterialCurveConfiguration) -> MaterialCurveSettingsEditor
    func selectMaterialCurve(_ id: String?) throws
    func restoreMaterialCurveLibrary(_ data: Data, replacing expected: MaterialCurveLibrary) throws
    func restoreMaterialCurveLibrary(_ library: MaterialCurveLibrary, replacing expected: MaterialCurveLibrary) throws
}

extension SettingsModel: MaterialCurveLibraryModel {}

final class MaterialCurveLibrarySession: ObservableObject {
    struct PendingImport {
        let id: UUID
        let original: MaterialCurveLibrary
        let imported: MaterialCurveLibrary
        var copyIDs: Set<String>
        /// Set for a CSV import: how the knots were read. Such a file is only added as a copy.
        var note: String? = nil

        var count: Int { imported.configurations.count }
        var canAppendCopies: Bool { !copyIDs.isEmpty && original.configurations.count + copyIDs.count <= 64 }
    }
    @Published private(set) var editor: MaterialCurveSettingsEditor?
    @Published private(set) var pendingImport: PendingImport?
    @Published private(set) var status = ""
    private(set) var exportData = Data()
    private(set) var exportFilename = MaterialCurveLibraryFile.libraryExportFilename
    private(set) var isActive = false
    private unowned let model: any MaterialCurveLibraryModel
    private let backupRoot: URL?
    private enum LibraryChange {
        case edit, replace, append, remove

        var actionName: String {
            switch self {
            case .edit: return L("编辑曲线")
            case .replace: return L("替换曲线库")
            case .append: return L("添加为副本")
            case .remove: return L("移除此曲线")
            }
        }
    }
    private let libraryUndoManager: UndoManager = {
        let manager = UndoManager()
        manager.groupsByEvent = false
        return manager
    }()
    private var needsHistoryRewind = false
    private var epoch = UUID()
    private var importID: UUID?
    private var exportID: UUID?
    private struct ExternalImport {
        let id: UUID
        let library: MaterialCurveLibrary
        /// true once the sheet handled it; false when the sheet never became active.
        let decision: CheckedContinuation<Bool, Never>
    }
    private var externalImport: ExternalImport?
    var hasWaitingExternalImport: Bool {
        guard let request = externalImport else { return false }
        return pendingImport?.id != request.id
    }

    init(model: any MaterialCurveLibraryModel, backupRoot: URL? = LiquidReleaseBootstrap.dataRoot) {
        self.model = model
        self.backupRoot = backupRoot
    }
    func appear() {
        guard !isActive else { return }
        epoch = UUID(); isActive = true; status = ""
        presentExternalImportIfReady()
    }
    func disappear() {
        guard isActive else { return }
        isActive = false; epoch = UUID()
        // A file still waiting behind a local panel belongs to this appearance too.
        if let request = externalImport { finishExternalImport(request.id) }
        invalidateRequests()
        editor?.cancel(); editor = nil
    }
    private func invalidateRequests() {
        importID = nil; exportID = nil; pendingImport = nil
    }
    func newExample() {
        guard isActive else { return }
        do { edit(try MaterialCurveEditorForm.example(name: L("未标定示例"))) }
        catch { status = materialCurveMessage(error) }
    }
    func select(_ curve: MaterialCurveConfiguration?) {
        guard isActive, editor == nil, pendingImport == nil else { return }
        do {
            try model.selectMaterialCurve(curve?.id)
            status = ""
        } catch { status = materialCurveMessage(error) }
    }
    func edit(_ curve: MaterialCurveConfiguration) {
        guard isActive, pendingImport == nil else { return }
        invalidateRequests(); editor?.cancel()
        editor = model.materialCurveEditor(for: curve); status = ""
    }
    func finishEditor(_ expected: MaterialCurveSettingsEditor, saved: Bool) {
        guard isActive, editor === expected else { return }
        editor = nil
        if saved {
            let current = model.settings.materialCurves
            if current != expected.original {
                registerUndo(restoring: expected.original, replacing: current, change: .edit)
            }
        }
        status = saved
            ? (expected.appliedToFutureBirths
                ? (expected.lastBackup.map { L("原曲线库已自动备份：") + $0 } ?? "")
                : L("曲线已保存到库。") + (expected.lastBackup.map { " " + L("原曲线库已自动备份：") + $0 } ?? ""))
            : ""
        presentExternalImportIfReady()
    }
    /// Undo lives for the settings model's lifetime, including sheet reopenings. Before a remove, a replace or
    /// an edit that overwrites a curve, keep the previous library as an
    /// automatic .bscurve backup (newest 10) so long-term curves are never lost
    /// for good. Returns the backup's file name.
    private func backupLibrary(_ library: MaterialCurveLibrary) -> String? {
        MaterialCurveLibraryFile.backup(library, root: backupRoot)
    }
    func remove(_ curve: MaterialCurveConfiguration) {
        guard canReplayChange else { return }
        let current = model.settings.materialCurves
        guard current.configurations.contains(curve) else { return }
        let backup = backupLibrary(current)
        do {
            let updated = try MaterialCurveLibrary(
                configurations: current.configurations.filter { $0.id != curve.id },
                selectedID: current.selectedID == curve.id ? nil : current.selectedID)
            try model.restoreMaterialCurveLibrary(updated, replacing: current)
            registerUndo(restoring: current, replacing: updated, change: .remove)
            status = L("曲线已从库中移除，可撤销。") + (backup.map { " " + L("原曲线库已自动备份：") + $0 } ?? "")
        } catch { status = materialCurveMessage(error) }
    }

    func prepareImport() -> ((Result<URL, Error>) -> Void)? {
        guard isActive, editor == nil, pendingImport == nil else { return nil }
        let id = UUID(), generation = epoch, original = model.settings.materialCurves
        importID = id; pendingImport = nil
        return { [weak self] result in
            guard let self, self.isActive, self.epoch == generation,
                  self.importID == id, self.editor == nil else { return }
            self.importID = nil
            defer { self.presentExternalImportIfReady() }
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if url.pathExtension.lowercased() == "csv" {
                    let csv = try MaterialCurveCSV.read(url)
                    self.stageImport(csv.library, id: id, original: original, note: materialCurveCSVNote(csv))
                } else {
                    let library = try MaterialCurveLibraryFile.readLibrary(url)
                    self.stageImport(library, id: id, original: original)
                }
            } catch {
                if (error as NSError).domain != NSCocoaErrorDomain || (error as NSError).code != CocoaError.Code.userCancelled.rawValue {
                    self.status = materialCurveMessage(error)
                }
            }
        }
    }
    /// The App's document queue owns one external import through dismissal.
    /// Returns false when the curve sheet did not become active within
    /// `activationSeconds`: the import is then dropped unshown, so later
    /// document opens are not held behind a sheet that never appeared.
    @MainActor
    func waitForExternalImportDecision(_ library: MaterialCurveLibrary, activationSeconds: UInt64) async -> Bool {
        let id = UUID()
        return await withCheckedContinuation { decision in
            externalImport = ExternalImport(id: id, library: library, decision: decision)
            presentExternalImportIfReady()
            // Holds the session until the deadline so the waiting caller is always resumed.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: activationSeconds * 1_000_000_000)
                self.abandonExternalImportIfNeverActive(id)
            }
        }
    }

    private func abandonExternalImportIfNeverActive(_ id: UUID) {
        // Once the sheet is active, its dismissal finishes the import.
        guard let request = externalImport, request.id == id, !isActive else { return }
        externalImport = nil
        request.decision.resume(returning: false)
    }

    private func presentExternalImportIfReady() {
        guard let request = externalImport, isActive, editor == nil,
              pendingImport == nil, importID == nil, exportID == nil else { return }
        stageImport(request.library, id: request.id, original: model.settings.materialCurves)
    }

    private func finishExternalImport(_ id: UUID) {
        guard let request = externalImport, request.id == id else { return }
        externalImport = nil
        request.decision.resume(returning: true)
    }
    private func stageImport(_ library: MaterialCurveLibrary, id: UUID, original: MaterialCurveLibrary,
                             note: String? = nil) {
        status = ""
        pendingImport = PendingImport(id: id, original: original, imported: library,
                                      copyIDs: Set(library.configurations.map(\.id)), note: note)
    }
    func selectImportCopy(_ curveID: String, included: Bool, requestID: UUID) {
        guard var request = pendingImport, request.id == requestID else { return }
        if included { request.copyIDs.insert(curveID) } else { request.copyIDs.remove(curveID) }
        pendingImport = request
    }
    func cancelImport(requestID: UUID?) {
        guard let requestID, pendingImport?.id == requestID else { return }
        status = ""
        completeImport(requestID)
    }
    private func completeImport(_ requestID: UUID) {
        guard pendingImport?.id == requestID else { return }
        pendingImport = nil
        finishExternalImport(requestID)
        presentExternalImportIfReady()
    }
    func confirmImport(requestID: UUID?, appendCopies: Bool = false) {
        guard isActive, editor == nil, let requestID, let pending = pendingImport,
              pending.id == requestID else { return }
        do {
            if appendCopies || pending.note != nil {
                guard pending.canAppendCopies else { return }
                let outcome = try MaterialCurveLibraryFile.appendNewCopies(from: pending.imported, to: pending.original,
                                                                          selecting: pending.copyIDs)
                if outcome.added.isEmpty {
                    // Identical content is already stored: nothing is written, nothing stacks up.
                    status = materialCurveAlreadyPresentMessage(outcome.alreadyPresent)
                } else {
                    try model.restoreMaterialCurveLibrary(outcome.library, replacing: pending.original)
                    registerUndo(restoring: pending.original, replacing: outcome.library, change: .append)
                    status = L("曲线副本已添加；原曲线库保持不变。")
                    if !outcome.alreadyPresent.isEmpty {
                        status += " " + materialCurveAlreadyPresentMessage(outcome.alreadyPresent)
                    }
                }
            } else {
                let backup = pending.original != pending.imported ? backupLibrary(pending.original) : nil
                try model.restoreMaterialCurveLibrary(pending.imported, replacing: pending.original)
                if pending.original != pending.imported {
                    registerUndo(restoring: pending.original, replacing: pending.imported, change: .replace)
                }
                status = L("曲线库已导入。") + (backup.map { " " + L("原曲线库已自动备份：") + $0 } ?? "")
            }
            completeImport(requestID)
        } catch {
            // Leave either preview open so the user can retry a refused write or cancel.
            status = materialCurveMessage(error)
        }
    }
    private var canReplayChange: Bool {
        isActive && editor == nil && pendingImport == nil && importID == nil && exportID == nil
    }
    var ownsLibraryUndo: Bool { isActive && editor == nil && pendingImport == nil }
    var canUndoChange: Bool { canReplayChange && libraryUndoManager.canUndo }
    var canRedoChange: Bool { canReplayChange && libraryUndoManager.canRedo }

    func undoChange() {
        guard canUndoChange else { return }
        replayHistory(undoing: true)
    }

    func redoChange() {
        guard canRedoChange else { return }
        replayHistory(undoing: false)
    }

    private func replayHistory(undoing: Bool) {
        let manager = libraryUndoManager
        if undoing { manager.undo() } else { manager.redo() }
        guard needsHistoryRewind else { return }
        needsHistoryRewind = false
        // Return the failed action to its original stack without retrying disk I/O.
        if undoing { manager.redo() } else { manager.undo() }
    }

    private func registerUndo(restoring previous: MaterialCurveLibrary, replacing applied: MaterialCurveLibrary, change: LibraryChange) {
        let manager = libraryUndoManager
        let opensGroup = !manager.isUndoing && !manager.isRedoing
        if opensGroup { manager.beginUndoGrouping() }
        manager.registerUndo(withTarget: self) { session in
            let current = session.model.settings.materialCurves
            // A different selection is safe to capture for redo; changed presets are not.
            do {
                guard current.configurations == applied.configurations else {
                    throw MaterialCurveFailure.staleEditor
                }
                var selection = current.selectedID
                if selection == applied.selectedID {
                    selection = previous.selectedID
                }
                if let selected = selection, !previous.configurations.contains(where: { $0.id == selected }) {
                    selection = previous.selectedID
                }
                let restored = try MaterialCurveLibrary(configurations: previous.configurations, selectedID: selection)
                try session.model.restoreMaterialCurveLibrary(restored.savedData(), replacing: current)
                session.registerUndo(restoring: current, replacing: restored, change: change)
                session.status = ""
            } catch {
                session.status = materialCurveMessage(error)
                session.libraryUndoManager.registerUndo(withTarget: session) { target in
                    target.registerUndo(restoring: previous, replacing: applied, change: change)
                }
                session.needsHistoryRewind = true
            }
        }
        manager.setActionName(change.actionName)
        if opensGroup { manager.endUndoGrouping() }
    }

    func prepareExport(curveID: String? = nil) -> ((Result<URL, Error>) -> Void)? {
        guard isActive, editor == nil, pendingImport == nil, exportID == nil, !model.materialCurvesUnreadable else { return nil }
        let current = model.settings.materialCurves
        do {
            if let curveID {
                guard let curve = current.configurations.first(where: { $0.id == curveID }) else {
                    throw MaterialCurveFailure.staleEditor
                }
                exportData = try MaterialCurveLibrary(configurations: [curve], selectedID: curveID).savedData()
                exportFilename = MaterialCurveLibraryFile.singleExportFilename(for: curve)
            } else {
                exportData = try current.savedData()
                exportFilename = MaterialCurveLibraryFile.libraryExportFilename
            }
        } catch { status = materialCurveMessage(error); return nil }
        status = ""
        let id = UUID(), generation = epoch
        exportID = id
        return { [weak self] result in
            guard let self, self.isActive, self.epoch == generation,
                  self.exportID == id, self.editor == nil else { return }
            self.exportID = nil
            defer { self.presentExternalImportIfReady() }
            switch result {
            case .success(let url):
                let message = curveID == nil ? L("已导出保存的曲线库。") : L("已导出此曲线。")
                self.status = message + "\n" + url.lastPathComponent
            case .failure(let error):
                if (error as NSError).domain != NSCocoaErrorDomain || (error as NSError).code != CocoaError.Code.userCancelled.rawValue {
                    self.status = materialCurveMessage(error)
                }
            }
        }
    }
}

private struct MaterialCurveDraftView: View {
    private enum Field: Hashable {
        case name, maximum, radius, ambient, scale
        case stretch(UUID), tension(UUID)
    }

    let editor: MaterialCurveSettingsEditor
    let duplicateLabel: String?
    let currentAmbientPressurePa: Double
    let onDone: (Bool) -> Void
    @State private var form: MaterialCurveEditorForm
    @State private var status = ""
    @State private var showsEndpointDetail = false
    @State private var lastInsertedPoint: UUID?
    @State private var confirmsDiscard = false
    @State private var editBaseline: MaterialCurveEditorForm.Snapshot?
    @FocusState private var focusedField: Field?

    init(editor: MaterialCurveSettingsEditor, duplicateLabel: String?,
         currentAmbientPressurePa: Double, onDone: @escaping (Bool) -> Void) {
        self.editor = editor
        self.duplicateLabel = duplicateLabel
        self.currentAmbientPressurePa = currentAmbientPressurePa
        self.onDone = onDone
        // The adapter was constructed only from an already-validated curve.
        _form = State(initialValue: MaterialCurveEditorForm(editor.draft))
    }

    var body: some View {
        let preview = Result { try form.preview() }
        let resolvedPreview = try? preview.get()
        let controlPressure = resolvedPreview?.controlPressure ?? [:]
        let controlOverpressure = resolvedPreview?.controlOverpressure ?? [:]
        let canInsertPoint = form.rows.count < 4096 && isValid(preview)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("曲线名称"))
                TextField(L("曲线名称"), text: $form.name)
                    .labelsHidden()
                    .focused($focusedField, equals: .name)
                if let duplicateLabel {
                    Text(duplicateLabel).font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                field(L("最大拉伸比 λ"), text: $form.maximum, focus: .maximum)
                field(L("未拉伸半径 r₀ (m)"), text: $form.radius, focus: .radius)
            }
            HStack(alignment: .bottom) {
                field(L("预览环境气压 (Pa)"), text: $form.ambient, focus: .ambient)
                Button(L("使用当前环境气压")) {
                    commitPendingEdit(resigningFocus: true)
                    form.setAmbientPressure(currentAmbientPressurePa)
                    status = ""
                }
                field(L("预览张力倍率"), text: $form.scale, focus: .scale)
            }
            Text(L("控制点按拉伸比递增，张力不得下降。首点固定为 (1, 0)，末点拉伸比跟随上方最大值。"))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("λ").frame(width: 115, alignment: .leading)
                Text("T (N/m)").frame(width: 115, alignment: .leading)
                Text(L("球形绝对压力 (Pa)")).frame(width: 135, alignment: .leading)
                Text(L("球形超压 ΔP (Pa)")).frame(width: 135, alignment: .leading)
                Spacer()
                Button(L("添加控制点")) { insertPoint() }.disabled(!canInsertPoint)
            }
            ScrollViewReader { proxy in
                HStack {
                    Button(L("前往首个控制点")) {
                        if let id = form.rows.first?.id {
                            proxy.scrollTo(id, anchor: .top)
                        }
                    }
                    Button(L("前往末端控制点")) {
                        if let id = form.rows.dropLast().last?.id {
                            proxy.scrollTo(id, anchor: .top)
                        }
                    }
                    Spacer()
                    Button(L("撤销编辑")) {
                        commitPendingEdit(resigningFocus: true)
                        lastInsertedPoint = form.undoPointEdit()
                        status = ""
                    }.disabled(!form.canUndoPointEdit)
                    Button(L("重做编辑")) {
                        commitPendingEdit(resigningFocus: true)
                        lastInsertedPoint = form.redoPointEdit()
                        status = ""
                    }.disabled(!form.canRedoPointEdit)
                }
                ScrollView {
                    LazyVStack(spacing: 5) {
                    ForEach($form.rows) { $row in
                        let endpoint = row.id == form.rows.first?.id || row.id == form.rows.last?.id
                        HStack {
                            if row.id == form.rows.last?.id {
                                Text(form.maximum).frame(width: 115, alignment: .leading)
                            } else {
                                TextField("λ", text: $row.stretch)
                                    .frame(width: 115)
                                    .focused($focusedField, equals: .stretch(row.id))
                                    .disabled(row.id == form.rows.first?.id)
                            }
                            TextField("T (N/m)", text: $row.tension)
                                .frame(width: 115)
                                .focused($focusedField, equals: .tension(row.id))
                                .disabled(row.id == form.rows.first?.id)
                            Text(controlPressure[row.id]?.formatted(.number.precision(.fractionLength(0...3))) ?? "—")
                                .monospacedDigit()
                                .frame(width: 135, alignment: .leading)
                            Text(controlOverpressure[row.id]?.formatted(.number.precision(.fractionLength(0...3))) ?? "—")
                                .monospacedDigit()
                                .frame(width: 135, alignment: .leading)
                            Spacer()
                            Button { insertPoint(after: row.id) } label: {
                                Image(systemName: "plus")
                            }
                            .help(L("在此点之后添加控制点"))
                            .accessibilityLabel(L("在此点之后添加控制点"))
                            .disabled(!canInsertPoint || row.id == form.rows.last?.id)
                            Button(L("移除")) {
                                commitPendingEdit(resigningFocus: true)
                                form.removePoint(id: row.id)
                                status = ""
                            }.disabled(endpoint)
                        }
                    }
                    }
                }
                .frame(minHeight: 90, maxHeight: .infinity)
                .onChange(of: lastInsertedPoint) { _, id in
                    if let id { proxy.scrollTo(id, anchor: .center) }
                }
            }
            switch preview {
            case .success(let plot):
                MaterialCurvePreviewPlots(tension: plot.tensionKnots, pressure: plot.pressure,
                                          showsEndpointDetail: $showsEndpointDetail)
            case .failure(let error):
                Text(materialCurveMessage(error)).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(L("压力仅为均匀球形预览：p = 环境气压 + 2T × 倍率 / (λr₀)。有限端点与示例未经物理认证。"))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !status.isEmpty { Text(status).foregroundStyle(.red).font(.callout) }
            HStack {
                Button(L("取消")) {
                    if form.isDirty { confirmsDiscard = true } else { editor.cancel(); onDone(false) }
                }.keyboardShortcut(.cancelAction)
                Button(L("还原到已保存")) {
                    editBaseline = nil
                    focusedField = nil
                    form.revert()
                    lastInsertedPoint = nil
                    status = ""
                }
                    .disabled(!form.isDirty)
                Spacer()
                Button(L("应用于气球")) { save(asNewCurve: false, applyToFutureBirths: true) }
                    .disabled(!isValid(preview))
                Button(L("另存为新曲线")) { save(asNewCurve: true) }
                    .disabled(!isValid(preview) || editor.original.configurations.count >= 64)
                Button(L("保存到曲线库")) { save(asNewCurve: false) }
                .disabled(!isValid(preview))
                .keyboardShortcut(.defaultAction)
            }
        }
        .onSubmit {
            commitPendingEdit(resigningFocus: false)
        }
        .onChange(of: focusedField) { _, _ in
            commitPendingEdit(resigningFocus: false)
        }
        .alert(L("放弃未保存的修改？"), isPresented: $confirmsDiscard) {
            Button(L("放弃修改"), role: .destructive) { editor.cancel(); onDone(false) }
            Button(L("继续编辑"), role: .cancel) {}
        }
        .onDisappear { editor.cancel() }
    }

    private func commitPendingEdit(resigningFocus: Bool) {
        if let baseline = editBaseline {
            form.recordEdit(from: baseline)
        }
        if resigningFocus {
            editBaseline = nil
            focusedField = nil
        } else {
            editBaseline = focusedField == nil ? nil : form.captureSnapshot()
        }
    }

    private func save(asNewCurve: Bool, applyToFutureBirths: Bool = false) {
        commitPendingEdit(resigningFocus: true)
        do {
            editor.draft = try form.draft()
            _ = try editor.preview()
            try editor.save(applyToFutureBirths: applyToFutureBirths, asNewCurve: asNewCurve)
            onDone(true)
        } catch { status = materialCurveMessage(error) }
    }

    private func insertPoint(after rowID: UUID? = nil) {
        commitPendingEdit(resigningFocus: true)
        do {
            lastInsertedPoint = try form.insertPoint(after: rowID)
            status = ""
        } catch { status = materialCurveMessage(error) }
    }

    private func field(_ label: String, text: Binding<String>, focus: Field) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption)
            TextField(label, text: text)
                .labelsHidden()
                .focused($focusedField, equals: focus)
        }.frame(maxWidth: .infinity)
    }
    private func isValid<Value>(_ result: Result<Value, Error>) -> Bool {
        if case .success = result { return true }; return false
    }
}

private struct MaterialCurvePreviewPlots: View {
    let tension: [MaterialCurvePoint]
    let pressure: [MaterialPressureSample]
    @Binding var showsEndpointDetail: Bool

    var body: some View {
        let canFocusEndpoint = tension.count > 3
        let lowerStretch = canFocusEndpoint && showsEndpointDetail ? tension.suffix(3).first?.stretch : nil
        VStack(alignment: .leading, spacing: 6) {
            if canFocusEndpoint {
                Toggle(L("放大末端两个区间"), isOn: $showsEndpointDetail)
                    .toggleStyle(.checkbox)
            }
            HStack(spacing: 16) {
                MaterialCurvePlot(title: L("张力 T (N/m)"),
                    points: tension.map { ($0.stretch, $0.tensionNPerM) }, lowerStretch: lowerStretch)
                MaterialCurvePlot(title: L("球形绝对压力 (Pa)"),
                    points: pressure.map { ($0.stretch, $0.absolutePressurePa) }, lowerStretch: lowerStretch,
                    overviewBaseline: pressure.first?.absolutePressurePa)
            }.frame(height: 120)
        }
    }
}

private struct MaterialCurvePlot: View {
    let title: String
    let points: [(Double, Double)]
    let lowerStretch: Double?
    var overviewBaseline: Double? = nil

    var body: some View {
        let lower = lowerStretch ?? 1
        let visible = lowerStretch == nil ? points : points.filter { $0.0 >= lower }
        let upper = visible.last?.0 ?? 2
        let values = visible.map { $0.1 }
        let minimum = lowerStretch == nil ? overviewBaseline ?? 0 : values.min() ?? 0
        let maximum = lowerStretch == nil && overviewBaseline == nil
            ? max(values.max() ?? 0, 1) : values.max() ?? minimum
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption)
            Text(lowerStretch == nil && overviewBaseline == nil ? String(format: "0 … %.4g", maximum)
                : axisLabels(minimum, maximum))
                .font(.caption2).foregroundStyle(.secondary)
            GeometryReader { area in
                Path { path in
                    for (index, point) in visible.enumerated() {
                        let relativeValue = maximum > minimum ? (point.1 - minimum) / (maximum - minimum) : 0.5
                        let p = CGPoint(x: CGFloat((point.0 - lower) / (upper - lower)) * area.size.width,
                                        y: CGFloat(1 - relativeValue) * area.size.height)
                        if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                }
                .stroke(Color.accentColor, lineWidth: 1.5)
                .background(Color.secondary.opacity(0.06))
                .overlay(Rectangle().stroke(Color.secondary.opacity(0.25)))
            }
            Text(lowerStretch == nil ? String(format: "λ: 1 … %.4g", upper)
                : "λ: " + axisLabels(lower, upper))
                .font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func axisLabels(_ lower: Double, _ upper: Double) -> String {
        let first = String(format: "%.8g", lower), last = String(format: "%.8g", upper)
        if lower == upper { return first }
        if first == last { return "\(lower) … \(upper)" }
        return "\(first) … \(last)"
    }
}

private struct MaterialCurveLibraryDocument: FileDocument {
    static let contentType = UTType(exportedAs: "dev.kion.balloonspace.material-curve-library", conformingTo: .json)
    static var readableContentTypes: [UTType] { [contentType, .json] }
    static var writableContentTypes: [UTType] { [contentType] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw MaterialCurveFailure.corruptArchive }
        _ = try MaterialCurveLibrary.read(data)
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Names the curves skipped because identical content is already in the library.
func materialCurveAlreadyPresentMessage(_ names: [String]) -> String {
    let list = names.map { "「" + $0 + "」" }.joined(separator: "、")
    return String(format: L("%@ 已在曲线库中（内容相同），未重复添加。"), list)
}

private func materialCurveMessage(_ error: Error) -> String {
    if error is MaterialCurveLibraryUnreadable {
        return L("曲线库无法读取，文件保持原样、未被改动；为避免覆盖，此版本不会修改曲线库。")
    }
    if let error = error as? MaterialCurveCSV.Failure {
        switch error {
        case .header: return L("CSV 首行须含 lambda 与 dP_Pa 列（可选 T_N_per_m）。原文件未改变。")
        case .row(let line, _):
            return String(format: L("CSV 第 %d 行无效：须为有限数字，λ ≥ 1 且递增，张力不得下降。原文件未改变。"), line)
        case .pressureMismatch(let line, let relative):
            return String(format: L("CSV 第 %d 行的 ΔP 与 2T × 倍率 / (λr₀) 相差 %.3g（允许 %.0e）。未导入。"),
                          line, relative, MaterialCurveCSV.pressureTolerance)
        }
    }
    if error is MaterialCurveEditorForm.InputFailure {
        return L("请输入有限数字；添加点前请先修正曲线。")
    }
    if let error = error as? MaterialCurveFailure {
        switch error {
        case .staleEditor: return L("曲线库已在另一处更新。请取消并重新打开最新版本。")
        case .candidateDisabled: return L("自定义曲线尚不能应用于气球。")
        case .invalidConfiguration: return L("请检查名称、最大拉伸比、单调控制点及预览参数。")
        case .invalidStretch, .unrepresentablePressure: return L("当前参数无法生成有限的球形压力预览。")
        case .unsupportedVersion: return L("此曲线库版本暂不支持。")
        default: return L("曲线库文件无效或超过 1 MiB。原有库未改变。")
        }
    }
    return error.localizedDescription
}

/// Shown in the import preview: what was kept, what was derived and how ΔP was checked.
func materialCurveCSVNote(_ csv: MaterialCurveCSV.Result) -> String {
    let preview = csv.curve.pressurePreview
    var note = String(format: L("CSV：逐行保留 %d 个节点，未重采样或平滑。"), csv.fileKnots)
    if csv.addedStartKnot { note += " " + L("另补固定首点 λ = 1, T = 0。") }
    if csv.tensionFromFile {
        note += " " + String(format: L("T 取自文件。由各行得出 r₀/倍率 = %.9g m；采用 r₀ = %.9g m、倍率 %.9g。ΔP 与 2T × 倍率 / (λr₀) 最大相对偏差 %.3g。"),
                             csv.derivedRadiusPerScale ?? preview.unstretchedRadiusM, preview.unstretchedRadiusM,
                             preview.tensionScale, csv.maxRelativePressureError ?? 0)
    } else {
        note += " " + String(format: L("文件无 T 列：按 T = ΔP × λ × r₀ / (2 × 倍率) 换算，r₀ = %.9g m、倍率 %.9g。"),
                             preview.unstretchedRadiusM, preview.tensionScale)
    }
    return note + " " + L("只能添加为副本。")
}

/// A saved library browser has no unsaved document to protect. AppKit otherwise
/// blocks termination before consulting AppDelegate for an open modal sheet.
/// Restrict this policy to our own sheet; unfinished editing/import confirmation
/// retain the normal protection and are never silently discarded by Quit.
private struct MaterialCurveSheetTerminationPolicy: NSViewRepresentable {
    let requiresDecision: Bool
    final class PolicyView: NSView {
        var requiresDecision = true { didSet { applyPolicy() } }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); applyPolicy() }
        private func applyPolicy() {
            guard let window, window.sheetParent != nil else { return }
            window.preventsApplicationTerminationWhenModal = requiresDecision
        }
    }
    func makeNSView(context: Context) -> PolicyView { PolicyView() }
    func updateNSView(_ view: PolicyView, context: Context) {
        view.requiresDecision = requiresDecision
    }
}
