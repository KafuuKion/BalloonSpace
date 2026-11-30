import SwiftUI
import AppKit
import UniformTypeIdentifiers
import BalloonCore

/// Library-only entry for requirements §4.1.4.4 / Q5: edit monotone T(λ),
/// preview derived spherical pressure. No World commands or physics binding.
struct MaterialCurveLibraryView: View {
    @ObservedObject var model: SettingsModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session: MaterialCurveLibrarySession
    @State private var importing = false
    @State private var exporting = false
    @State private var exportFilename = "material-curves.bscurve"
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
            Text(L("编辑单调张力曲线并预览球形压力。仅保存配置，尚不应用于气球。"))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let request = session.pendingImport {
                importPreview(request)
            } else if let editor = session.editor {
                let duplicateLabel = materialCurveDuplicateLabels(editor.original.configurations)[editor.draft.id]
                MaterialCurveDraftView(editor: editor, duplicateLabel: duplicateLabel) { saved in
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
                    .disabled(model.settings.materialCurves.configurations.count >= 64)
                    Button(L("导入曲线库…")) {
                        importCompletion = session.prepareImport()
                        importing = importCompletion != nil
                    }
                    Button(L("导出已保存的库…")) { beginExport() }
                    Button(L("清除曲线选择")) { session.select(nil) }
                        .disabled(model.settings.materialCurves.selectedID == nil)
                    Spacer()
                    Button(L("关闭")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 640, idealWidth: 720, minHeight: 640, idealHeight: 680)
        .interactiveDismissDisabled(session.editor != nil || session.pendingImport != nil)
        .background(MaterialCurveSheetTerminationPolicy(
            requiresDecision: session.editor != nil || session.pendingImport != nil))
        .onAppear { session.appear() }
        .onDisappear { session.disappear() }
        .fileImporter(isPresented: $importing, allowedContentTypes: MaterialCurveLibraryDocument.readableContentTypes,
                      allowsMultipleSelection: false) { result in
            completeImport?(result.flatMap { urls in
                guard let url = urls.first else { return .failure(CocoaError(.fileReadUnknown)) }
                return .success(url)
            })
        } onCancellation: {
            completeImport?(.failure(CocoaError(.userCancelled)))
        }
        .fileExporter(isPresented: $exporting, document: MaterialCurveLibraryDocument(data: session.exportData),
                      contentTypes: [MaterialCurveLibraryDocument.contentType], defaultFilename: exportFilename) { result in
            completeExport?(result)
        } onCancellation: {
            completeExport?(.failure(CocoaError(.userCancelled)))
        }
    }

    private func importPreview(_ request: MaterialCurveLibrarySession.PendingImport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("导入文件中的曲线？")).font(.headline)
            Text(String(format: L("文件中有 %d 条曲线。添加副本会保留当前库；替换会移除现有曲线。不会启用自定义物理。"),
                        request.count))
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(request.imported.configurations, id: \.id) { curve in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(curve.name)
                            Text(materialCurveImportPreviewDetail(curve))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            HStack {
                Button(L("取消"), role: .cancel) { session.cancelImport(requestID: request.id) }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("添加为副本")) { session.confirmImport(requestID: request.id, appendCopies: true) }
                    .disabled(!request.canAppendCopies)
                Button(L("替换曲线库"), role: .destructive) { session.confirmImport(requestID: request.id) }
            }
        }
    }

    private func beginExport(curveID: String? = nil) {
        guard let completion = session.prepareExport(curveID: curveID) else { return }
        exportCompletion = completion
        exportFilename = curveID == nil ? "material-curves.bscurve" : "material-curve.bscurve"
        exporting = true
    }

    private var library: some View {
        let configurations = model.settings.materialCurves.configurations
        let duplicateLabels = materialCurveDuplicateLabels(configurations)
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if configurations.isEmpty {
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
                        .disabled(selected)
                        .help(L("选择曲线"))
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
final class MaterialCurveLibrarySession: ObservableObject {
    struct PendingImport {
        let id: UUID
        let data: Data
        let original: MaterialCurveLibrary
        let imported: MaterialCurveLibrary

        var count: Int { imported.configurations.count }
        var canAppendCopies: Bool { count > 0 && original.configurations.count + count <= 64 }
    }
    @Published private(set) var editor: MaterialCurveSettingsEditor?
    @Published private(set) var pendingImport: PendingImport?
    @Published private(set) var status = ""
    private(set) var exportData = Data()
    private(set) var isActive = false
    private unowned let model: SettingsModel
    private enum LibraryChange {
        case edit, replace, append

        var actionName: String {
            switch self {
            case .edit: return L("编辑曲线")
            case .replace: return L("替换曲线库")
            case .append: return L("添加为副本")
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
        let data: Data
        let decision: CheckedContinuation<Void, Error>
    }
    private var externalImport: ExternalImport?
    var hasWaitingExternalImport: Bool {
        guard let request = externalImport else { return false }
        return pendingImport?.id != request.id
    }

    init(model: SettingsModel) { self.model = model }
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
        libraryUndoManager.removeAllActions()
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
            if expected.original.configurations.contains(where: { $0.id == expected.draft.id }) {
                if current != expected.original {
                    registerUndo(restoring: expected.original, replacing: current, change: .edit)
                }
            } else {
                libraryUndoManager.removeAllActions()
            }
        }
        status = saved ? L("曲线已保存到库；气球物理未改变。") : ""
        presentExternalImportIfReady()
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
                let data = try MaterialCurveLibraryFile.read(url)
                try self.stageImport(data, id: id, original: original)
            } catch {
                if (error as NSError).domain != NSCocoaErrorDomain || (error as NSError).code != CocoaError.Code.userCancelled.rawValue {
                    self.status = materialCurveMessage(error)
                }
            }
        }
    }
    @MainActor
    func waitForExternalImportDecision(_ data: Data) async throws {
        // The App's document queue owns one external import through dismissal.
        try await withCheckedThrowingContinuation { decision in
            externalImport = ExternalImport(id: UUID(), data: data, decision: decision)
            presentExternalImportIfReady()
        }
    }

    private func presentExternalImportIfReady() {
        guard let request = externalImport, isActive, editor == nil,
              pendingImport == nil, importID == nil, exportID == nil else { return }
        do { try stageImport(request.data, id: request.id, original: model.settings.materialCurves) }
        catch { finishExternalImport(request.id, error: error) }
    }

    private func finishExternalImport(_ id: UUID, error: Error? = nil) {
        guard let request = externalImport, request.id == id else { return }
        externalImport = nil
        if let error { request.decision.resume(throwing: error) }
        else { request.decision.resume() }
    }
    private func stageImport(_ data: Data, id: UUID, original: MaterialCurveLibrary) throws {
        let library = try MaterialCurveLibrary.read(data)
        pendingImport = PendingImport(id: id, data: data, original: original, imported: library)
    }
    func cancelImport(requestID: UUID?) {
        guard let requestID else { return }
        completeImport(requestID)
    }
    private func completeImport(_ requestID: UUID, error: Error? = nil) {
        guard pendingImport?.id == requestID else { return }
        pendingImport = nil
        finishExternalImport(requestID, error: error)
        presentExternalImportIfReady()
    }
    func confirmImport(requestID: UUID?, appendCopies: Bool = false) {
        guard isActive, editor == nil, let requestID, let pending = pendingImport,
              pending.id == requestID else { return }
        var externalError: Error?
        defer { completeImport(requestID, error: externalError) }
        do {
            if appendCopies {
                guard pending.canAppendCopies else { return }
                let updated = try MaterialCurveLibraryFile.appendCopies(from: pending.imported, to: pending.original)
                try model.restoreMaterialCurveLibrary(updated.savedData(), replacing: pending.original)
                registerUndo(restoring: pending.original, replacing: updated, change: .append)
                status = L("曲线副本已添加；原曲线库保持不变。")
            } else {
                try model.restoreMaterialCurveLibrary(pending.data, replacing: pending.original)
                if pending.original != pending.imported {
                    registerUndo(restoring: pending.original, replacing: pending.imported, change: .replace)
                }
                status = L("曲线库已导入；气球物理未改变。")
            }
        } catch {
            let message = materialCurveMessage(error)
            if externalImport?.id == requestID {
                // The document queue adds the original filename to this error.
                status = ""
                externalError = IPCError(message)
            } else {
                status = message
            }
        }
    }
    private var canReplayChange: Bool {
        isActive && editor == nil && pendingImport == nil && importID == nil && exportID == nil
    }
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
            guard current.configurations == applied.configurations else {
                session.status = materialCurveMessage(MaterialCurveFailure.staleEditor)
                return
            }
            do {
                let restored: MaterialCurveLibrary
                switch change {
                case .edit, .append:
                    var selection = current.selectedID
                    if let selected = selection, !previous.configurations.contains(where: { $0.id == selected }) {
                        selection = previous.selectedID
                    }
                    restored = try MaterialCurveLibrary(configurations: previous.configurations, selectedID: selection)
                case .replace:
                    restored = previous
                }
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
        guard isActive, editor == nil, pendingImport == nil else { return nil }
        let current = model.settings.materialCurves
        do {
            if let curveID {
                guard let curve = current.configurations.first(where: { $0.id == curveID }) else {
                    throw MaterialCurveFailure.staleEditor
                }
                exportData = try MaterialCurveLibrary(configurations: [curve], selectedID: curveID).savedData()
            } else {
                exportData = try current.savedData()
            }
        } catch { status = materialCurveMessage(error); return nil }
        let id = UUID(), generation = epoch
        exportID = id
        return { [weak self] result in
            guard let self, self.isActive, self.epoch == generation,
                  self.exportID == id, self.editor == nil else { return }
            self.exportID = nil
            defer { self.presentExternalImportIfReady() }
            switch result {
            case .success:
                self.status = curveID == nil ? L("已导出保存的曲线库。") : L("已导出此曲线。")
            case .failure(let error):
                if (error as NSError).domain != NSCocoaErrorDomain || (error as NSError).code != CocoaError.Code.userCancelled.rawValue {
                    self.status = materialCurveMessage(error)
                }
            }
        }
    }
}

private struct MaterialCurveDraftView: View {
    let editor: MaterialCurveSettingsEditor
    let duplicateLabel: String?
    let onDone: (Bool) -> Void
    @State private var form: MaterialCurveEditorForm
    @State private var status = ""
    @State private var showsEndpointDetail = false

    init(editor: MaterialCurveSettingsEditor, duplicateLabel: String?, onDone: @escaping (Bool) -> Void) {
        self.editor = editor
        self.duplicateLabel = duplicateLabel
        self.onDone = onDone
        // The adapter was constructed only from an already-validated curve.
        _form = State(initialValue: MaterialCurveEditorForm(editor.draft))
    }

    var body: some View {
        let preview = Result {
            let draft = try form.draft()
            let curve = try draft.validatedCurve()
            let uniform = try draft.pressureSamples()
            let sampledStretches = Set(uniform.map(\.stretch))
            // Keep every control knot as well as the existing uniform samples.
            // For linear T on each interval, T/λ is monotone there; any peak
            // or trough lies at a knot and must not be skipped by the plot.
            let knots = try curve.points.filter { !sampledStretches.contains($0.stretch) }
                .map { try curve.pressure($0.stretch) }
            let pressure = (uniform + knots).sorted { $0.stretch < $1.stretch }
            return (tensionKnots: curve.points, pressure: pressure)
        }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(L("曲线名称"))
                TextField(L("曲线名称"), text: $form.name).labelsHidden()
                if let duplicateLabel {
                    Text(duplicateLabel).font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                field(L("最大拉伸比 λ"), text: $form.maximum)
                field(L("未拉伸半径 r₀ (m)"), text: $form.radius)
            }
            HStack {
                field(L("预览环境气压 (Pa)"), text: $form.ambient)
                field(L("预览张力倍率"), text: $form.scale)
            }
            Text(L("控制点按拉伸比递增，张力不得下降。首点固定为 (1, 0)，末点拉伸比跟随上方最大值。"))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("λ").frame(width: 150, alignment: .leading)
                Text("T (N/m)").frame(width: 150, alignment: .leading)
                Spacer()
                Button(L("添加控制点")) {
                    do { try form.insertPoint(); status = "" } catch { status = materialCurveMessage(error) }
                }.disabled(form.rows.count >= 4096 || !isValid(preview))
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
                }
                ScrollView {
                    LazyVStack(spacing: 5) {
                    ForEach($form.rows) { $row in
                        let endpoint = row.id == form.rows.first?.id || row.id == form.rows.last?.id
                        HStack {
                            if row.id == form.rows.last?.id {
                                Text(form.maximum).frame(width: 150, alignment: .leading)
                            } else {
                                TextField("λ", text: $row.stretch)
                                    .frame(width: 150).disabled(row.id == form.rows.first?.id)
                            }
                            TextField("T (N/m)", text: $row.tension).frame(width: 150)
                                .disabled(row.id == form.rows.first?.id)
                            Spacer()
                            Button(L("移除")) { form.removePoint(id: row.id) }.disabled(endpoint)
                        }
                    }
                    }
                }.frame(minHeight: 90, maxHeight: .infinity)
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
                Button(L("取消")) { editor.cancel(); onDone(false) }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("应用于气球（尚不可用）")) {}.disabled(true)
                Button(L("保存到曲线库")) {
                    do {
                        editor.draft = try form.draft()
                        _ = try editor.preview()
                        try editor.save()
                        onDone(true)
                    } catch { status = materialCurveMessage(error) }
                }
                .disabled(!isValid(preview))
                .keyboardShortcut(.defaultAction)
            }
        }
        .onDisappear { editor.cancel() }
    }

    private func field(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption)
            TextField(label, text: text).labelsHidden()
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

private func materialCurveMessage(_ error: Error) -> String {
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
