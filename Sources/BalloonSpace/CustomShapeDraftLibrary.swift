import AppKit
import SwiftUI
import UniformTypeIdentifiers
import BalloonMeshKit

@MainActor
final class CustomShapeDraftLibraryModel: ObservableObject {
    let storageRoot: URL
    @Published private(set) var items: [CustomShapeDraftInspection] = []
    @Published private(set) var isRefreshing = false
    @Published private(set) var isRecoveringSource = false
    @Published var isClosing = false
    @Published var errorMessage: String?
    @Published var localizationRevision = 0
    private var refreshToken = UUID()
    private var reportSourceRecoveryError = false
    private var lastError: Error?
    init(store: CustomShapeStore) { storageRoot = store.root }
    func refresh() async {
        let token = UUID(); refreshToken = token; isRefreshing = true
        let root = storageRoot
        do {
            let result = try await Task.detached(priority: .userInitiated) { try CustomShapeStore(root: root).inspectDrafts() }.value
            guard token == refreshToken else { return }
            items = result.sorted { ($0.record?.savedAt ?? .distantPast) > ($1.record?.savedAt ?? .distantPast) }; errorMessage = nil; lastError = nil
        } catch { if token == refreshToken { lastError = error; errorMessage = CustomShapeDraftWizardModel.message(for: error) } }
        if token == refreshToken { isRefreshing = false }
    }
    func refreshLocalizedInterface() {
        localizationRevision += 1
        if let lastError { errorMessage = CustomShapeDraftWizardModel.message(for: lastError) }
    }
    func discardPendingFeedback() {
        refreshToken = UUID(); isRefreshing = false
        reportSourceRecoveryError = false
    }
    static func recoverableSource(_ item: CustomShapeDraftInspection) -> CustomShapeRecord? {
        #if BALLOONSPACE_SVG_FUTURE
        guard !item.isReadable, item.issues.contains(where: { $0.code == .missingSource }),
              !item.issues.contains(where: {
                  [.unsupportedSchema, .identityMismatch, .invalidOptions].contains($0.code)
              }) else { return nil }
        return item.record
        #else
        return nil
        #endif
    }
    #if BALLOONSPACE_SVG_FUTURE
    func recoverSource(_ record: CustomShapeRecord, from url: URL) async {
        guard !isClosing, !isRecoveringSource else { return }
        isRecoveringSource = true
        reportSourceRecoveryError = true
        defer { isRecoveringSource = false }
        let root = storageRoot
        do {
            try await Task.detached(priority: .userInitiated) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let source = try CustomShapeDraftFile.readSourceForRelinking(from: url)
                try CustomShapeStore(root: root).recoverMissingDraftSource(
                    id: record.id, revision: record.revision, sourceSVG: source)
            }.value
            await refresh()
        } catch {
            guard reportSourceRecoveryError else { return }
            lastError = error
            errorMessage = CustomShapeDraftWizardModel.message(for: error)
        }
    }
    #endif
    static func status(_ item: CustomShapeDraftInspection) -> String {
        guard item.isReadable else { return L("无法读取的草稿") }
        guard let record = item.record else { return L("无法读取的草稿") }
        switch record.certification?.state {
        case .pending: return L("检查未完成，候选可用性见生成结果")
        case .failed: return L("既有检查未通过，候选可用性见生成结果")
        case .passed: return L("已有检查记录，候选可用性见生成结果")
        case nil: return L("未认证")
        }
    }
    static func issueText(_ issue: CustomShapeIssue) -> String {
        // Source/record diagnostics never reveal internal IDs or library implementation paths.
        switch issue.code {
        case .missingRecord, .unreadableRecord: return L("草稿资料无法读取。")
        case .unsupportedSchema: return L("此草稿的资料版本暂不支持。")
        case .identityMismatch: return L("草稿资料与保存记录不一致。")
        case .invalidOptions: return L("保存的气嘴或颈部选择无效。")
        case .missingSource: return L("原SVG缺失或无法读取。")
        case .changedSource: return L("原SVG已改变或损坏。")
        default: return L("已有生成结果或检查记录不可用。")
        }
    }
    static func displayedIssues(_ item: CustomShapeDraftInspection) -> [CustomShapeIssue] {
        let hasPreviousResult = item.record.map { $0.generation != nil || $0.assetSHA256 != nil || $0.certification != nil } ?? false
        return item.issues.filter { issue in
            if issue.code == .uncertified || issue.code == .certificationFailed { return false }
            if issue.code == .missingAsset && !hasPreviousResult { return false }
            return true
        }
    }
}

@MainActor
private struct CustomShapeDraftLibraryView: View {
    @ObservedObject var model: CustomShapeDraftLibraryModel
    let onImport: (CustomShapeDraftWizardModel.FileChoice) -> Void
    let onEdit: (CustomShapeDraftInspection) -> Void
    let onAuthor: (CustomShapeDraftInspection) -> Void
    let onRecoverSource: (CustomShapeRecord) -> Void
    var body: some View {
        let _ = model.localizationRevision
        VStack(alignment: .leading, spacing: 12) {
            Text(L("自定义形状草稿")).font(.title2)
            Text(L("这里保存SVG轮廓和选择；在生成结果中可显式添加可用候选。")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L("导入SVG…")) { onImport(.svg) }
                Button(L("打开形状草稿文件…")) { onImport(.shapeDraft) }
                Button(L("刷新")) { Task { await model.refresh() } }.disabled(model.isRefreshing)
                if model.isRefreshing { ProgressView().controlSize(.small) }
            }
            if let error = model.errorMessage { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if model.items.isEmpty, !model.isRefreshing { Text(L("还没有自定义形状草稿。")).foregroundStyle(.secondary) }
                    ForEach(model.items, id: \.id) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(item.record?.displayName ?? L("无法读取的草稿")).font(.headline)
                                Spacer()
                                Button(L("编辑草稿")) { onEdit(item) }.disabled(!item.isReadable)
                                if let record = CustomShapeDraftLibraryModel.recoverableSource(item) {
                                    Button(L("找回原SVG…")) { onRecoverSource(record) }
                                        .disabled(model.isRecoveringSource)
                                }
                                if CustomShapeAuthoringProvider.availableInProfile {
                                    Button(L("生成/查看结果")) { onAuthor(item) }.disabled(!item.isReadable)
                                }
                            }
                            Text(CustomShapeDraftLibraryModel.status(item)).font(.caption).foregroundStyle(.secondary)
                            if let record = item.record {
                                Text(record.originalFilename).font(.caption).foregroundStyle(.secondary)
                                Text(record.savedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(Array(CustomShapeDraftLibraryModel.displayedIssues(item).enumerated()), id: \.offset) { _, issue in
                                Text(CustomShapeDraftLibraryModel.issueText(issue)).font(.caption).foregroundStyle(item.isReadable ? Color.secondary : .red)
                            }
                        }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding().frame(minWidth: 560, minHeight: 420).disabled(model.isClosing)
    }
}

/// Orders portable draft selections from receipt through the editor attachment.
@MainActor
final class CustomShapePortableOpenSelection {
    private var lastReceived = 0
    private var lastSelected = 0
    private var lastClosed = 0

    func receive(isPortableDraft: Bool) -> Int {
        lastReceived += 1
        if isPortableDraft { lastSelected = lastReceived }
        return lastReceived
    }

    func select(_ request: Int) -> Bool {
        guard isCurrent(request) else { return false }
        lastSelected = request
        return true
    }

    func isCurrent(_ request: Int) -> Bool {
        request > lastClosed && request >= lastSelected
    }

    func close() {
        lastClosed = lastReceived
    }
}

/// An independent draft library. No menus, asset registration, settings or world persistence.
@MainActor
final class CustomShapeDraftLibraryController: NSWindowController, NSWindowDelegate {
    let model: CustomShapeDraftLibraryModel
    var onClosed: () -> Void = {}
    var onUseCandidate: ((CustomShapeCandidateStore.Snapshot) throws -> Void)?
    var onSaved: (CustomShapeRecord) -> Void = { _ in }
    private var editors: [UUID: CustomShapeDraftWizardController] = [:]
    private var closeApproved = false
    private var portableOpenWaitingForClose: CheckedContinuation<Void, Never>?
    private let portableOpenSelection: CustomShapePortableOpenSelection
    private let authoringFactory: CustomShapeAuthoringFactory
    var hasVisibleWindows: Bool { window?.isVisible == true || editors.values.contains { $0.window?.isVisible == true } }
    var hasUnsavedDrafts: Bool { editors.values.contains { $0.model.isDirty } }
    var isSavingDraft: Bool { editors.values.contains { $0.model.isSaving } }
    init(store: CustomShapeStore, portableOpenSelection: CustomShapePortableOpenSelection) {
        self.portableOpenSelection = portableOpenSelection
        model = CustomShapeDraftLibraryModel(store: store)
        let capability = CustomShapeAuthoringCapability(root: store.root)
        authoringFactory = { try await capability.service() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 560), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = L("自定义形状草稿"); window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.moveToActiveSpace)
        super.init(window: window); window.delegate = self
        window.contentViewController = NSHostingController(rootView: CustomShapeDraftLibraryView(
            model: model, onImport: { [weak self] choice in self?.openNewDraft(choice) },
            onEdit: { [weak self] item in self?.openDraft(item) },
            onAuthor: { [weak self] item in self?.openDraft(item, authoring: true) },
            onRecoverSource: { [weak self] record in self?.chooseOriginalSource(for: record) }))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    func show() {
        closeApproved = false
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isVisible != true { window?.center() }
        showWindow(nil); window?.makeKeyAndOrderFront(nil)
        Task { await model.refresh() }
    }
    func refreshLocalizedInterface() {
        window?.title = L("自定义形状草稿"); model.refreshLocalizedInterface()
        for editor in editors.values { editor.refreshLocalizedInterface() }
    }
    private func attach(_ editor: CustomShapeDraftWizardController) {
        let key = UUID(); editors[key] = editor
        editor.model.onUseCandidate = { [weak self] snapshot in
            guard let callback = self?.onUseCandidate else { throw CustomShapeError.unavailable([]) }
            try callback(snapshot)
        }
        editor.model.onSaved = { [weak self] record in
            guard let self else { return }
            self.onSaved(record)
            Task { await self.model.refresh() }
        }
        editor.onClosed = { [weak self] in self?.editors.removeValue(forKey: key); self?.onClosed() }
        editor.show()
    }
    private func canContinuePortableOpen(_ request: Int) async -> Bool {
        // The App document queue waits on one open at a time. A canceled
        // library-close prompt must not consume the new file selection.
        while model.isClosing {
            await withCheckedContinuation { portableOpenWaitingForClose = $0 }
        }
        return portableOpenSelection.isCurrent(request)
    }

    private func finishPortableOpenCloseWait() {
        let waiting = portableOpenWaitingForClose
        portableOpenWaitingForClose = nil
        waiting?.resume()
    }

    func openPortableDraft(_ draft: CustomShapeDraftFile, request: Int) async throws {
        guard await canContinuePortableOpen(request), portableOpenSelection.select(request) else { return }
        if let opened = draft.openedFile,
           let existing = editors.values.first(where: { $0.model.isEditingPortableFile(opened) }) {
            existing.show()
            return
        }
        let draftModel = CustomShapeDraftWizardModel(
            store: CustomShapeStore(root: model.storageRoot), authoringFactory: authoringFactory)
        do { try await draftModel.readPortableDraft(draft) }
        catch {
            guard await canContinuePortableOpen(request) else { return }
            throw error
        }
        guard await canContinuePortableOpen(request) else { return }
        attach(CustomShapeDraftWizardController(model: draftModel))
    }

    private func chooseOriginalSource(for record: CustomShapeRecord) {
        #if BALLOONSPACE_SVG_FUTURE
        guard !model.isClosing, !model.isRecoveringSource, let window, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.svg, CustomShapeDraftWizardModel.shapeDraftType, .json]
        panel.canChooseDirectories = false
        panel.prompt = L("选择原SVG或形状草稿备份")
        panel.message = record.originalFilename
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self, let url = panel.url else { return }
            Task { await self.model.recoverSource(record, from: url) }
        }
        #endif
    }

    private func openNewDraft(_ choice: CustomShapeDraftWizardModel.FileChoice) {
        guard !model.isClosing else { return }
        let editor = CustomShapeDraftWizardController(model: CustomShapeDraftWizardModel(store: CustomShapeStore(root: model.storageRoot), authoringFactory: authoringFactory))
        attach(editor); editor.model.chooseFile(choice)
    }
    private func openDraft(_ item: CustomShapeDraftInspection, authoring: Bool = false) {
        guard !model.isClosing, item.isReadable, item.record != nil else { return }
        let editor: CustomShapeDraftWizardController
        if let existing = editors.values.first(where: { $0.model.id == item.id && !$0.model.isNewImport }) {
            existing.show()
            // A failed read can leave this editor empty even after the original
            // SVG has been recovered. Retry only that editor, never replace a draft in use.
            if existing.model.document != nil || existing.model.isReading {
                if authoring { Task { await existing.model.setAuthoringEnabled(true) } }
                return
            }
            editor = existing
        } else {
            editor = CustomShapeDraftWizardController(model: CustomShapeDraftWizardModel(store: CustomShapeStore(root: model.storageRoot), authoringFactory: authoringFactory))
            // Reserve the requested ID before async restore so repeated clicks reopen this same editor.
            editor.model.prepareRestore(id: item.id)
            attach(editor)
        }
        Task {
            // The list can still show the previous revision immediately after a save.
            await editor.model.restore(id: item.id, expectedRevision: nil)
            if authoring, editor.model.document != nil { await editor.model.setAuthoringEnabled(true) }
        }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if closeApproved { return true }
        guard !model.isClosing else { return false }
        let active = Array(editors.values)
        guard !active.isEmpty else { model.discardPendingFeedback(); return true }
        model.isClosing = true
        for editor in active { editor.setLibraryCloseInProgress(true) }
        confirmEditors(active, index: 0)
        return false
    }
    private func confirmEditors(_ active: [CustomShapeDraftWizardController], index: Int) {
        if index == active.count {
            for editor in active { editor.closeApproved() }
            model.isClosing = false; closeApproved = true; model.discardPendingFeedback(); window?.performClose(nil)
            return
        }
        active[index].confirmClose { [weak self] approved in
            guard let self else { return }
            if approved { confirmEditors(active, index: index + 1) }
            else {
                for editor in active { editor.setLibraryCloseInProgress(false) }
                model.isClosing = false
                finishPortableOpenCloseWait()
                // Show the editor or file picker that still needs the user's attention.
                active[index].show()
            }
        }
    }
    func windowWillClose(_ notification: Notification) {
        portableOpenSelection.close()
        finishPortableOpenCloseWait()
        model.discardPendingFeedback()
        onClosed()
    }
}
