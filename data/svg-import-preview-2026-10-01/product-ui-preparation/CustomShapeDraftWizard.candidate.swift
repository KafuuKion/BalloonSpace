// Review candidate only. Not in Sources and not compiled or run.
import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class CustomShapeDraftWizardModel: ObservableObject {
    let store: CustomShapeStore
    let hasPreviousResult: Bool
    private(set) var id: CustomShapeID
    private(set) var expectedRevision: UUID?
    @Published private(set) var document: CustomShapeImportPreviewDocument?
    @Published private(set) var editorIdentity = UUID()
    @Published var displayName = ""
    @Published var options: CustomShapeImportOptions?
    @Published var errorMessage: String?
    private var baselineName: String?
    private var baselineOptions: CustomShapeImportOptions?
    weak var ownerWindow: NSWindow?
    var onSaved: (CustomShapeRecord) -> Void = { _ in }
    var onCancel: () -> Void = {}

    init(store: CustomShapeStore, restoredDocument: CustomShapeImportPreviewDocument? = nil, restoredRecord: CustomShapeRecord? = nil) throws {
        guard (restoredDocument == nil) == (restoredRecord == nil) else { throw CustomShapeError.invalidInput("草稿来源与资料必须同时提供") }
        self.store = store
        self.hasPreviousResult = restoredRecord?.generation != nil || restoredRecord?.certification != nil || restoredRecord?.assetSHA256 != nil
        self.id = restoredRecord?.id ?? CustomShapeID()
        self.expectedRevision = restoredRecord?.revision
        if let restoredRecord, let restoredDocument {
            guard CustomShapeDigest.sha256(restoredDocument.sourceSVG) == restoredRecord.sourceSHA256 else { throw CustomShapeError.integrity("草稿来源已改变，无法恢复选择") }
            let session = try CustomShapeImportPreviewSession(document: restoredDocument, restoredOptions: restoredRecord.options)
            document = restoredDocument; displayName = restoredRecord.displayName; options = try session.options()
            baselineName = displayName; baselineOptions = options
        }
    }
    var isDirty: Bool { document != nil && (baselineName == nil || displayName != baselineName || options != baselineOptions) }
    var canSave: Bool { document != nil && options != nil && !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && isDirty }
    var isNewImport: Bool { expectedRevision == nil }

    func chooseFile() {
        // Existing drafts reopen their stored source; replacing a source is a later explicit flow.
        guard isNewImport else { return }
        if isDirty {
            let alert = NSAlert(); alert.messageText = L("舍弃未保存的修改？")
            alert.informativeText = L("重新选择文件会舍弃当前未保存的选择。")
            alert.addButton(withTitle: L("舍弃修改")); alert.addButton(withTitle: L("继续编辑"))
            guard let ownerWindow else { return }
            alert.beginSheetModal(for: ownerWindow) { [weak self] response in
                if response == .alertFirstButtonReturn { self?.openFilePanel() }
            }
        } else { openFilePanel() }
    }
    private func openFilePanel() {
        guard let ownerWindow else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.svg]; panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false; panel.canChooseFiles = true
        panel.prompt = L("选择SVG文件")
        panel.beginSheetModal(for: ownerWindow) { [weak self] response in
            guard response == .OK, let self, let url = panel.url else { return }
            do {
                // The current bounded Reader runs synchronously. Review responsiveness before promotion.
                let parsed = try CustomShapeImportPreviewDocument.read(fileURL: url)
                document = parsed
                displayName = url.deletingPathExtension().lastPathComponent
                options = try CustomShapeImportOptions(previewFrame: parsed.frame)
                editorIdentity = UUID(); errorMessage = nil
                baselineName = nil; baselineOptions = nil
            } catch { errorMessage = Self.message(for: error) }
        }
    }
    func save() {
        guard canSave, let document, let options else { return }
        do {
            let record = try store.save(id: id, expectedRevision: expectedRevision, displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines), originalFilename: document.originalFilename, sourceSVG: document.sourceSVG, options: options)
            expectedRevision = record.revision
            displayName = record.displayName; baselineName = displayName; baselineOptions = options
            errorMessage = nil; onSaved(record)
        } catch { errorMessage = Self.message(for: error) }
    }
    static func message(for error: Error) -> String {
        switch error {
        case CustomShapeError.conflict: return L("草稿已在另一处更新。请关闭此编辑并重新打开最新版本。")
        case CustomShapeError.invalidInput(let text), CustomShapeError.integrity(let text): return L(text)
        default: return error.localizedDescription
        }
    }
}

@MainActor
struct CustomShapeDraftWizardView: View {
    @ObservedObject var model: CustomShapeDraftWizardModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("自定义形状草稿")).font(.title2)
            Text(model.hasPreviousResult ? L("本次只保存SVG和选择，不沿用已有生成结果或检查记录。") : L("保存SVG轮廓和气嘴、颈部选择。草稿尚未生成或认证，不能添加为气球。")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.isNewImport { Button(L("选择SVG文件…")) { model.chooseFile() } }
            if let document = model.document {
                Text(document.originalFilename).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                TextField(L("形状名称"), text: $model.displayName)
                editor(for: document).id(model.editorIdentity)
            } else {
                Text(L("选择一个SVG文件开始。取消文件选择不会创建草稿。")).foregroundStyle(.secondary)
                Spacer()
            }
            if let error = model.errorMessage { Text(error).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Text(model.hasPreviousResult ? L("当前尚不支持使用") : L("未认证")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L("关闭")) { model.onCancel() }
                Button(L("保存草稿")) { model.save() }.disabled(!model.canSave)
            }
        }.padding().frame(minWidth: 650, minHeight: 640)
    }
    private func editor(for document: CustomShapeImportPreviewDocument) -> AnyView {
        do {
            return AnyView(try CustomShapeImportPreviewView(document: document, restoredOptions: model.options) { model.options = $0 })
        } catch { return AnyView(Text(CustomShapeDraftWizardModel.message(for: error)).foregroundStyle(.red)) }
    }
}

@MainActor
final class CustomShapeDraftWizardController: NSWindowController, NSWindowDelegate {
    let model: CustomShapeDraftWizardModel
    var onClosed: () -> Void = {}
    private var discardConfirmed = false
    init(model: CustomShapeDraftWizardModel) {
        self.model = model
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 760), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L("自定义形状草稿")
        window.isReleasedWhenClosed = false; window.collectionBehavior.insert(.moveToActiveSpace)
        super.init(window: window)
        window.delegate = self; model.ownerWindow = window
        model.onCancel = { [weak self] in self?.window?.performClose(nil) }
        window.contentViewController = NSHostingController(rootView: CustomShapeDraftWizardView(model: model))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    func show() {
        // Hosting App owns activation-policy restoration across all its ordinary windows.
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isVisible != true { window?.center() }
        showWindow(nil); window?.makeKeyAndOrderFront(nil)
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model.isDirty, !discardConfirmed else { return true }
        let alert = NSAlert(); alert.messageText = L("舍弃未保存的修改？")
        alert.informativeText = L("已保存的草稿会保留，当前未保存的修改会被舍弃。")
        alert.addButton(withTitle: L("继续编辑")); alert.addButton(withTitle: L("舍弃修改"))
        alert.beginSheetModal(for: sender) { [weak self] response in
            guard response == .alertSecondButtonReturn, let self else { return }
            discardConfirmed = true; sender.performClose(nil)
        }
        return false
    }
    func windowWillClose(_ notification: Notification) { onClosed() }
}
