import AppKit
import SwiftUI
import UniformTypeIdentifiers
import BalloonMeshKit

/// A value transfer between the isolated reader task and the main actor. No AppKit objects cross.
struct CustomShapeDraftDocumentTransfer: Sendable {
    struct Point: Sendable { let x: Double; let y: Double }
    let source: Data
    let filename: String
    let frame: CustomShapePreviewFrame
    let outer: [Point]
    let holes: [[Point]]
    let suggestion: CustomShapeNeckSelection?
    init(_ document: CustomShapeImportPreviewDocument) {
        source = document.sourceSVG; filename = document.originalFilename; frame = document.frame
        outer = document.outer.map { Point(x: $0.x, y: $0.y) }
        holes = document.holes.map { $0.map { Point(x: $0.x, y: $0.y) } }
        suggestion = document.suggestedNozzle
    }
    static func restore(sourceSVG: Data, originalFilename: String, options: CustomShapeImportOptions) throws
        -> (Self, CustomShapeImportOptions) {
        let document = try CustomShapeImportPreviewDocument.read(data: sourceSVG, originalFilename: originalFilename)
        let session = try CustomShapeImportPreviewSession(document: document, restoredOptions: options)
        return (Self(document), try session.options())
    }
    @MainActor func document() -> CustomShapeImportPreviewDocument {
        .init(sourceSVG: source, originalFilename: filename, frame: frame, outer: outer.map { CGPoint(x: $0.x, y: $0.y) }, holes: holes.map { $0.map { CGPoint(x: $0.x, y: $0.y) } }, suggestedNozzle: suggestion)
    }
}

@MainActor
final class CustomShapeDraftWizardModel: ObservableObject {
    enum FileChoice { case svg, shapeDraft, either }
    nonisolated static let shapeDraftType = UTType(exportedAs: "dev.kion.balloonspace.custom-shape-draft", conformingTo: .json)

    let storageRoot: URL
    private(set) var id: CustomShapeID
    private(set) var expectedRevision: UUID?
    private(set) var restoringExistingDraft = false
    @Published private(set) var document: CustomShapeImportPreviewDocument?
    @Published private(set) var openedDraftURL: URL?
    private var openedDraftName: String?
    var portableLibraryStatus: String {
        expectedRevision == nil ? L("此文件已打开编辑。保存后才会加入草稿库。") : L("此草稿已加入草稿库。")
    }
    private var knownDraftFiles: [String: CustomShapeDraftFile.FileSnapshot] = [:]
    @Published private(set) var editorIdentity = UUID()
    /// Restored parameters used only when establishing the editor's identity, never on every redraw.
    private(set) var editorInitialOptions: CustomShapeImportOptions?
    @Published var displayName = ""
    @Published var options: CustomShapeImportOptions?
    @Published private(set) var isReading = false
    @Published private(set) var isSaving = false
    @Published var errorMessage: String?
    @Published var localizationRevision = 0
    @Published var libraryCloseInProgress = false
    private enum DraftNotice {
        case saved
        case exported(String)
        case candidateAdded

        var text: String {
            switch self {
            case .saved: return L("草稿已保存，尚不能添加为气球。")
            case .exported(let name): return String(format: L("已导出形状草稿副本：%@"), name)
            case .candidateAdded: return L("已添加候选气球，可从现有新增气球菜单再次选择。")
            }
        }
    }
    @Published private var notice: DraftNotice?
    var saveNotice: String? { notice?.text }
    private(set) var hasPreviousResult = false
    private var baselineName: String?
    private var baselineOptions: CustomShapeImportOptions?
    private var readToken = UUID()
    private var lastError: Error?
    private let authoringFactory: CustomShapeAuthoringFactory
    private var authoringService: CustomShapeAuthoringService?
    private var savedRecord: CustomShapeRecord?
    private var authoringToken = UUID()
    private(set) var editorClosed = false
    private let draftLoader: @Sendable (URL, CustomShapeID, UUID?) async throws -> CustomShapeDraftFiles
    private var generationTask: Task<Void, Never>?
    @Published private(set) var authoringEnabled = false
    @Published private(set) var authoringStatus = CustomShapeAuthoringStatus.idle
    @Published private(set) var generationResult: CustomShapeCandidateStore.Snapshot?
    @Published private(set) var generatedPreview: CustomShapeGeneratedPreview?
    @Published private(set) var generationStartedAt: Date?
    @Published private(set) var rejectedNozzleLocation: CGPoint?
    @Published var transitionHeightMillimeters = CustomShapeImportOptions.StandardNeckConnection.defaults.transitionHeightMeters * 1000
    private var generatedFallbackHeightMillimeters: Double?
    private var fallbackTransitionHeightWasEdited = false
    private var defaultTransitionHeightMillimeters: Double {
        CustomShapeImportOptions.StandardNeckConnection.defaults.transitionHeightMeters * 1000
    }
    var usesAutomaticTransitionHeight: Bool {
        usesFallbackTransitionHeight && !fallbackTransitionHeightWasEdited &&
            transitionHeightMillimeters == defaultTransitionHeightMillimeters
    }
    func editFallbackTransitionHeight(_ height: Double) {
        fallbackTransitionHeightWasEdited = true
        transitionHeightMillimeters = height
    }
    func useAutomaticTransitionHeight() {
        fallbackTransitionHeightWasEdited = false
        transitionHeightMillimeters = defaultTransitionHeightMillimeters
    }
    weak var ownerWindow: NSWindow?
    var onSaved: (CustomShapeRecord) -> Void = { _ in }
    var onCancel: () -> Void = {}
    var confirmDiscardBeforeImport: (@escaping (Bool) -> Void) -> Void = { $0(false) }
    var onUseCandidate: ((CustomShapeCandidateStore.Snapshot) throws -> Void)?
    var canUseCandidate: Bool {
        resultIsCurrent && !isBusy && onUseCandidate != nil && candidateAdmissionIssue == nil
    }
    var candidateAdmissionIssue: String? {
        guard resultIsCurrent else { return nil }
        guard let preview = generatedPreview, preview.usesRuntimeBody else {
            return L("候选的物理体加载失败。请调整SVG或气嘴、颈部设置后重新生成。")
        }
        if preview.validationReport == nil {
            return L("此候选缺少当前版本的静态和V3充气检查记录。请重新生成。")
        }
        return nil
    }
    func useCandidate() {
        guard canUseCandidate, let snapshot = generationResult, let onUseCandidate else { return }
        do { try onUseCandidate(snapshot); notice = .candidateAdded }
        catch { lastError = error; errorMessage = Self.message(for: error) }
    }

    init(store: CustomShapeStore, authoringFactory: CustomShapeAuthoringFactory? = nil,
         draftLoader: (@Sendable (URL, CustomShapeID, UUID?) async throws -> CustomShapeDraftFiles)? = nil) {
        storageRoot = store.root; id = CustomShapeID()
        let capability = CustomShapeAuthoringCapability(root: store.root)
        self.authoringFactory = authoringFactory ?? { try await capability.service() }
        self.draftLoader = draftLoader ?? { root, id, revision in
            try await Task.detached(priority: .userInitiated) {
                try CustomShapeStore(root: root).loadDraft(id: id, expectedRevision: revision)
            }.value
        }
    }
    var isGenerating: Bool { generationTask != nil }
    var isCheckingProvider: Bool { authoringStatus == .loading }
    var isBusy: Bool { editorClosed || isReading || isSaving || libraryCloseInProgress || isGenerating || isCheckingProvider }
    var usesFallbackTransitionHeight: Bool {
        guard let options, options.standardNeckConnection == nil else { return false }
        if case .preserveSVGNeck = options.neckSelection { return false }
        return true
    }
    var canGenerate: Bool { authoringEnabled && authoringService != nil && savedRecord != nil && !isBusy && !isDirty &&
        (!usesFallbackTransitionHeight ||
            (transitionHeightMillimeters.isFinite && transitionHeightMillimeters > 0 && transitionHeightMillimeters <= 1000)) }
    var resultIsCurrent: Bool { resultMatchesDraft && !resultUsesPreviousTransitionHeight }
    var resultUsesPreviousTransitionHeight: Bool {
        guard resultMatchesDraft, usesFallbackTransitionHeight, let generatedFallbackHeightMillimeters,
              let bundle = generationResult?.bundle else { return false }
        return transitionHeightMillimeters != generatedFallbackHeightMillimeters ||
            usesAutomaticTransitionHeight != bundle.requestedAutomaticTransitionHeight
    }
    var fittedTransitionHeightMillimeters: Double? {
        guard resultIsCurrent, let bundle = generationResult?.bundle,
              let applied = bundle.recordedTransitionHeightMeters,
              let requested = bundle.requestedTransitionHeightMeters, applied < requested else { return nil }
        return applied * 1000
    }
    private var resultMatchesDraft: Bool {
        guard !isDirty, let savedRecord, let generationResult else { return false }
        let manifest = generationResult.bundle.manifest
        // A cosmetic save changes the draft revision, not the generator inputs.
        // Leave the immutable generated result and its original provenance alone.
        return manifest.id == savedRecord.id && manifest.sourceSHA256 == savedRecord.sourceSHA256 &&
            manifest.recipe.options == savedRecord.options
    }
    func setAuthoringEnabled(_ enabled: Bool) async {
        guard !editorClosed, !isGenerating, !isCheckingProvider, !isReading, !isSaving, !libraryCloseInProgress else { return }
        guard enabled else { authoringEnabled = false; authoringStatus = .idle; return }
        authoringEnabled = true; authoringStatus = .loading; authoringService = nil
        let token = UUID(); authoringToken = token
        do {
            let service = try await authoringFactory()
            guard !editorClosed, authoringToken == token else { return }
            if let savedRecord {
                let result = try await service.load(savedRecord)
                guard !editorClosed, authoringToken == token else { return }
                if let result {
                    acceptResult(result, restoreHeight: generationResult == nil)
                    authoringStatus = .completed
                }
                else { authoringStatus = .ready }
            } else { authoringStatus = .ready }
            authoringService = service
        } catch {
            guard !editorClosed, authoringToken == token else { return }
            authoringStatus = .refused(CustomShapeAuthoringStatus.refusalCode(for: error))
        }
    }
    func startGeneration() {
        guard canGenerate, let savedRecord, let service = authoringService else { return }
        let token = UUID(); authoringToken = token
        let height = usesFallbackTransitionHeight ? transitionHeightMillimeters / 1000
            : savedRecord.options.standardNeckConnection?.transitionHeightMeters ?? CustomShapeImportOptions.StandardNeckConnection.defaults.transitionHeightMeters
        let request = CustomShapeAuthoringService.Request(record: savedRecord, transitionHeightMeters: height,
            previousCandidateRevision: generationResult?.revision,
            automaticallyFitTransitionHeight: usesAutomaticTransitionHeight)
        rejectedNozzleLocation = nil
        authoringStatus = .running; generationStartedAt = Date()
        generationTask = Task { [weak self] in
            do {
                let result = try await service.generate(request)
                guard let self, self.authoringToken == token else { return }
                guard result.stage == .generatedUncertified, result.sourceDraftRevision == savedRecord.revision,
                      result.bundle.manifest.id == savedRecord.id, result.bundle.manifest.sourceSHA256 == savedRecord.sourceSHA256,
                      result.bundle.manifest.recipe.options == savedRecord.options else { throw CustomShapeError.conflict }
                // A successful return means publication already happened. Late cancellation
                // must not relabel that result as cancelled or remove it.
                self.acceptResult(result, restoreHeight: true); self.authoringStatus = .completed
            } catch {
                guard let self, self.authoringToken == token else { return }
                if error is CancellationError {
                    self.authoringStatus = .cancelled
                } else {
                    let code = CustomShapeAuthoringStatus.refusalCode(for: error)
                    self.authoringStatus = .refused(code)
                    if code == "cut_too_narrow" || code == "neck_order",
                       case let .nozzle(base, _, _) = savedRecord.options.neckSelection,
                       let frame = savedRecord.options.previewFrame {
                        self.rejectedNozzleLocation = CGPoint(x: frame.minX + base.x * frame.width,
                                                              y: frame.minY + base.y * frame.height)
                    }
                }
            }
            guard let self, self.authoringToken == token else { return }
            self.generationTask = nil; self.generationStartedAt = nil
        }
    }
    func cancelGeneration() {
        guard let generationTask else { return }
        authoringStatus = .cancelling; generationTask.cancel()
    }
    func waitForGeneration() async { await generationTask?.value }
    /// Closing cancels owned work and invalidates callbacks for this editor session.
    func closeAuthoringSession() {
        authoringToken = UUID(); generationTask?.cancel(); generationTask = nil
        generationStartedAt = nil; authoringStatus = .idle; authoringEnabled = false
        rejectedNozzleLocation = nil
    }
    /// A controller's real close is terminal; library reopen creates a new editor.
    /// Resetting authoring during restore remains separate from closing the editor.
    func closeEditorSession() {
        editorClosed = true
        cancelPendingRead()
        closeAuthoringSession()
        authoringService = nil
    }
    private func recordResult(_ result: CustomShapeCandidateStore.Snapshot, restoreHeight: Bool) {
        generationResult = result
        generatedFallbackHeightMillimeters = result.bundle.requestedTransitionHeightMeters.map { $0 * 1000 }
        if restoreHeight, resultMatchesDraft, usesFallbackTransitionHeight, let generatedFallbackHeightMillimeters {
            transitionHeightMillimeters = generatedFallbackHeightMillimeters
            // Older recipes did not identify the mode. Preserve their saved height as a fixed setting.
            fallbackTransitionHeightWasEdited = !result.bundle.requestedAutomaticTransitionHeight
        }
    }
    private func acceptResult(_ result: CustomShapeCandidateStore.Snapshot, restoreHeight: Bool) {
        recordResult(result, restoreHeight: restoreHeight)
        // Construct once on result load, not on Canvas redraw. This is isolated body
        // loading only; no automatic simulation, production registration or new UI.
        // Construction failure preserves the existing standard-preview route.
        if let session = try? CustomShapeRuntimeSession(snapshot: result),
           let preview = try? CustomShapeGeneratedPreview(snapshot: result, runtimeSession: session) {
            generatedPreview = preview
        } else {
            generatedPreview = try? CustomShapeGeneratedPreview(snapshot: result)
        }
    }
    var isDirty: Bool { document != nil && (baselineName == nil || displayName != baselineName || options != baselineOptions) }
    private var draftName: String { displayName.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canExport: Bool { !isBusy && document != nil && options != nil && !draftName.isEmpty }
    var canSave: Bool { canExport && (isDirty || isNewImport) }
    var isNewImport: Bool { expectedRevision == nil && !restoringExistingDraft }
    func refreshLocalizedInterface() {
        localizationRevision += 1
        if let lastError { errorMessage = Self.message(for: lastError) }
    }
    func prepareRestore(id: CustomShapeID) { guard !editorClosed else { return }; self.id = id; restoringExistingDraft = true }
    func cancelPendingRead() { readToken = UUID(); isReading = false }

    /// Cancelling a picker is represented by nil and has no storage side effect.
    func readFile(_ url: URL?) async {
        guard let url else { return }
        try? await readImport {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let file = try BalloonSpaceDocumentLocation.resolvingFinderAlias(url)
            let suffix = file.pathExtension.lowercased()
            if suffix == CustomShapeDraftFile.filenameExtension || suffix == "json" {
                return try Self.portableDraft(CustomShapeDraftFile.read(from: file))
            }
            let document = try CustomShapeImportPreviewDocument.read(fileURL: file)
            return (CustomShapeDraftDocumentTransfer(document), file.deletingPathExtension().lastPathComponent,
                    try CustomShapeImportOptions(previewFrame: document.frame), false, nil)
        }
    }

    func isEditingPortableFile(_ snapshot: CustomShapeDraftFile.FileSnapshot) -> Bool {
        isNewImport && openedDraftURL == snapshot.url && knownDraftFiles[snapshot.url.path] == snapshot
    }

    func readPortableDraft(_ draft: CustomShapeDraftFile) async throws {
        try await readImport { try Self.portableDraft(draft) }
    }

    private typealias ImportedDraft = (transfer: CustomShapeDraftDocumentTransfer, name: String,
                                       options: CustomShapeImportOptions, isPortable: Bool, openedFile: CustomShapeDraftFile.FileSnapshot?)

    private nonisolated static func portableDraft(_ draft: CustomShapeDraftFile) throws -> ImportedDraft {
        let (transfer, options) = try CustomShapeDraftDocumentTransfer.restore(
            sourceSVG: draft.sourceSVG, originalFilename: draft.originalFilename, options: draft.options)
        return (transfer, draft.displayName, options, true, draft.openedFile)
    }

    private func readImport(_ read: @escaping @Sendable () throws -> ImportedDraft) async throws {
        guard !editorClosed, !isSaving, !isGenerating, isNewImport else { throw CocoaError(.userCancelled) }
        let token = UUID(); readToken = token; isReading = true; errorMessage = nil; lastError = nil
        defer { if token == readToken { isReading = false } }
        do {
            let result = try await Task.detached(priority: .userInitiated, operation: read).value
            guard token == readToken else { throw CocoaError(.userCancelled) }
            if isDirty {
                let confirmed: Bool = await withCheckedContinuation { continuation in
                    confirmDiscardBeforeImport { continuation.resume(returning: $0) }
                }
                guard confirmed, token == readToken else { throw CocoaError(.userCancelled) }
            }
            if result.isPortable {
                closeAuthoringSession()
                authoringService = nil
            }
            document = result.transfer.document(); displayName = result.name; options = result.options
            // A replacement draft does not inherit the previous draft's unsaved generator height.
            fallbackTransitionHeightWasEdited = false
            transitionHeightMillimeters = CustomShapeImportOptions.StandardNeckConnection.defaults.transitionHeightMeters * 1000
            resetKnownDraftFiles(opened: result.openedFile)
            editorInitialOptions = options; editorIdentity = UUID()
            // A portable draft is already saved as a file, even before it joins the library.
            baselineName = result.isPortable ? displayName : nil
            baselineOptions = result.isPortable ? options : nil
            notice = nil; hasPreviousResult = false
        } catch let cancellation as CocoaError where cancellation.code == .userCancelled {
            throw cancellation
        } catch {
            if token == readToken { lastError = error; errorMessage = Self.message(for: error) }
            throw error
        }
    }
    func restore(id: CustomShapeID, expectedRevision: UUID?) async {
        guard !editorClosed, !isSaving, !isGenerating else { return }
        closeAuthoringSession()
        if self.id != id {
            generationResult = nil; generatedPreview = nil; savedRecord = nil; generatedFallbackHeightMillimeters = nil
            fallbackTransitionHeightWasEdited = false
            transitionHeightMillimeters = CustomShapeImportOptions.StandardNeckConnection.defaults.transitionHeightMeters * 1000
        }
        let token = UUID(); readToken = token; isReading = true; errorMessage = nil; lastError = nil
        let root = storageRoot
        do {
            let files = try await draftLoader(root, id, expectedRevision)
            guard !editorClosed, token == readToken else { return }
            let result = try await Task.detached(priority: .userInitiated) {
                try CustomShapeDraftDocumentTransfer.restore(sourceSVG: files.sourceSVG,
                    originalFilename: files.record.originalFilename, options: files.record.options)
            }.value
            guard token == readToken else { return }
            self.id = files.record.id; self.expectedRevision = files.record.revision
            savedRecord = files.record
            document = result.0.document(); displayName = files.record.displayName; options = result.1
            resetKnownDraftFiles(opened: nil)
            editorInitialOptions = result.1; editorIdentity = UUID()
            baselineName = displayName; baselineOptions = options; notice = nil
            hasPreviousResult = files.record.assetSHA256 != nil || files.record.certification != nil || files.record.generation != nil
        } catch { if token == readToken { lastError = error; errorMessage = Self.message(for: error) } }
        if token == readToken { isReading = false }
    }
    @discardableResult func save() async -> CustomShapeRecord? {
        guard canSave, let document, let options else { return nil }
        notice = nil
        isSaving = true; errorMessage = nil; lastError = nil
        let root = storageRoot, id = self.id, revision = expectedRevision
        let name = draftName
        let source = document.sourceSVG, filename = document.originalFilename
        defer { isSaving = false }
        do {
            let record = try await Task.detached(priority: .userInitiated) {
                try CustomShapeStore(root: root).save(id: id, expectedRevision: revision, displayName: name, originalFilename: filename, sourceSVG: source, options: options)
            }.value
            expectedRevision = record.revision; displayName = record.displayName
            savedRecord = record
            baselineName = displayName; baselineOptions = options; hasPreviousResult = false
            notice = .saved; onSaved(record)
            return record
        } catch { lastError = error; errorMessage = Self.message(for: error); return nil }
    }
    /// Fork: the same SVG and current mouth/neck selection under a new shape
    /// identity. A shape already in use keeps its content (live balloons and
    /// saves reference it), so an edited mouth becomes a separate shape that is
    /// then generated and added on its own.
    var canSaveAsNewShape: Bool { canExport && !isNewImport }
    @discardableResult func saveAsNewShape() async -> CustomShapeRecord? {
        guard canSaveAsNewShape else { return nil }
        let previous = (id, expectedRevision, restoringExistingDraft, displayName)
        id = CustomShapeID(); expectedRevision = nil; restoringExistingDraft = false
        displayName = draftName + L("（新形状）")
        if let record = await save() {
            // The earlier candidate belongs to the original shape; generate this one anew.
            generationResult = nil; generatedPreview = nil; generatedFallbackHeightMillimeters = nil
            hasPreviousResult = false
            return record
        }
        (id, expectedRevision, restoringExistingDraft, displayName) = previous
        return nil
    }
    func chooseFile(_ choice: FileChoice = .either) {
        guard isNewImport, !isBusy, let ownerWindow, ownerWindow.attachedSheet == nil else { return }
        // A picker does not replace a draft. Confirm once, after readImport
        // has parsed a valid replacement and just before it changes the editor.
        let panel = NSOpenPanel()
        switch choice {
        case .svg: panel.allowedContentTypes = [.svg]; panel.prompt = L("选择SVG文件")
        case .shapeDraft: panel.allowedContentTypes = [Self.shapeDraftType, .json]
        case .either: panel.allowedContentTypes = [.svg, Self.shapeDraftType, .json]
        }
        panel.allowsMultipleSelection = false; panel.canChooseDirectories = false; panel.canChooseFiles = true
        panel.beginSheetModal(for: ownerWindow) { [weak self] response in
            guard response == .OK, let self else { return }
            Task { await self.readFile(panel.url) }
        }
    }
    var suggestedExportFilename: String {
        let name = draftName
        let stem = name == openedDraftName
            ? openedDraftURL?.deletingPathExtension().lastPathComponent ?? name
            : name
        return stem.replacingOccurrences(of: "/", with: "-") + "." + CustomShapeDraftFile.filenameExtension
    }
    func chooseExportLocation() {
        guard canExport, let ownerWindow, ownerWindow.attachedSheet == nil else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.shapeDraftType]
        panel.nameFieldStringValue = suggestedExportFilename
        panel.canCreateDirectories = true
        panel.beginSheetModal(for: ownerWindow) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.exportDraft(to: url)
        }
    }
    private func resetKnownDraftFiles(opened: CustomShapeDraftFile.FileSnapshot?) {
        openedDraftURL = opened?.url
        openedDraftName = opened == nil ? nil : draftName
        knownDraftFiles = opened.map { [$0.url.path: $0] } ?? [:]
    }

    func exportDraft(to url: URL) {
        guard canExport, let document, let options else { return }
        notice = nil
        do {
            let export = CustomShapeDraftFile(displayName: draftName, document: document, options: options)
            let written = try export.write(to: url, knownFiles: knownDraftFiles)
            knownDraftFiles[written.url.path] = written
            // The first portable save of a new SVG establishes its external document.
            // Exporting a copy of an existing document does not save that document.
            if isNewImport && (openedDraftURL == nil || written.url.path == openedDraftURL?.path) {
                openedDraftURL = written.url
                displayName = export.displayName
                openedDraftName = displayName
                baselineName = displayName
                baselineOptions = options
            }
            lastError = nil; errorMessage = nil
            notice = .exported(url.lastPathComponent)
        } catch { lastError = error; errorMessage = Self.message(for: error) }
    }
    nonisolated static func message(for error: Error) -> String {
        if let svgError = error as? SVGOutlineError {
            switch svgError {
            case .inputTooLarge: return L("SVG文件超过当前读取上限。")
            case .geometryTooLarge: return L("SVG轮廓点数过多，请简化轮廓后重试。")
            case .nestingTooDeep: return L("SVG层级过深，请简化文件后重试。")
            case .malformedXML: return L("SVG文件格式无效，请检查文件是否完整。")
            case .malformedPath: return L("SVG轮廓绘制指令无效。")
            case .unsupportedPathCommand(let command): return String(format: L("此SVG绘制指令暂不支持：%@。"), command)
            case .malformedTransform: return L("SVG变换参数无效。")
            case .unsupportedTransform(let name): return String(format: L("此SVG变换暂不支持：%@。"), name)
            case .invalidViewBox: return L("SVG预览范围无效，宽度和高度必须大于0。")
            case .nonFiniteGeometry: return L("SVG坐标超出可读取范围。")
            case .invalidGeometry: return L("SVG轮廓无效，请检查主体和孔洞是否完整。")
            }
        }
        switch error {
        case CustomShapeError.conflict: return L("草稿已在另一处更新。请关闭此编辑并重新打开最新版本。")
        case CustomShapeError.invalidInput(let text): return L(text)
        case CustomShapeError.integrity: return L("草稿资料或来源已改变，无法继续读取或保存。")
        case CustomShapeError.unavailable: return L("草稿资料或原SVG无法读取，请刷新列表查看原因。")
        default: return L(error.localizedDescription)
        }
    }
}

@MainActor
struct CustomShapeDraftWizardView: View {
    @ObservedObject var model: CustomShapeDraftWizardModel
    var body: some View {
        let _ = model.localizationRevision
        VStack(alignment: .leading, spacing: 12) {
            Text(L("自定义形状草稿")).font(.title2)
            Text(model.hasPreviousResult ? L("本次只保存SVG和选择，不沿用已有生成结果或检查记录。") : L("保存SVG轮廓和气嘴、颈部选择。草稿尚未生成或认证，不能添加为气球。")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.isNewImport { Button(L("选择形状文件…")) { model.chooseFile() }.disabled(model.isBusy) }
            if model.isReading || model.isSaving { ProgressView(model.isSaving ? L("正在保存草稿…") : L("正在读取形状文件…")) }
            ScrollView {
                if let document = model.document {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(document.originalFilename).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        if let url = model.openedDraftURL {
                            Text(String(format: L("打开的草稿：%@"), url.path))
                                .font(.caption).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                                .textSelection(.enabled).help(url.path)
                            Text(model.portableLibraryStatus).font(.caption).foregroundStyle(.secondary)
                        }
                        TextField(L("形状名称"), text: $model.displayName)
                        editor(for: document).id(model.editorIdentity)
                    }.disabled(model.isBusy)
                } else if !model.isReading { Text(model.isNewImport ? L("选择SVG或形状草稿文件开始。") : L("草稿无法恢复，请关闭并从列表重新打开。")).foregroundStyle(.secondary) }
            }
            if model.options == nil, model.document != nil { Text(L("请完成气嘴方向或颈部区域，或选择自动气嘴，再保存草稿。")).font(.caption).foregroundStyle(.secondary) }
            if let error = model.errorMessage { Text(error).foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            if let notice = model.saveNotice { Text(notice).font(.caption).foregroundStyle(.secondary) }
            if CustomShapeAuthoringProvider.availableInProfile {
                Toggle(L("启用草稿生成"), isOn: Binding(get: { model.authoringEnabled }, set: { enabled in Task { await model.setAuthoringEnabled(enabled) } }))
                    .disabled(model.isBusy)
                if model.authoringEnabled {
                    Text(model.authoringStatus.text).font(.caption).fixedSize(horizontal: false, vertical: true)
                    if let location = model.rejectedNozzleLocation, case .refused = model.authoringStatus {
                        Text(String(format: L("上次生成的嘴位在 SVG 中为 (%.4g, %.4g)。若原 SVG 已有完整颈部，可选择「保留原颈部」，圈出颈部后另存。"),
                                    Double(location.x), Double(location.y)))
                            .font(.caption).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        if model.usesFallbackTransitionHeight {
                            transitionHeightControls
                        }
                        Button(L("生成并检查候选")) { model.startGeneration() }.disabled(!model.canGenerate)
                        Button(L("取消生成")) { model.cancelGeneration() }.disabled(!model.isGenerating)
                    }
                    if model.isGenerating, let started = model.generationStartedAt {
                        HStack { ProgressView().controlSize(.small); Text(started, style: .timer).monospacedDigit() }
                    }
                    Text(L("关闭将取消正在进行的生成；已经发布的结果保留。")).font(.caption).foregroundStyle(.secondary)
                    if model.generationResult != nil {
                        if model.resultIsCurrent, model.generatedPreview?.validationReport != nil {
                            Text(L("候选已通过静态轮廓、孔洞、网格及V3充气检查。")).font(.caption)
                        }
                        Button(L("添加此候选气球")) { model.useCandidate() }.disabled(!model.canUseCandidate)
                        if model.resultUsesPreviousTransitionHeight {
                            Text(L("过渡高度设置已更改，请重新生成候选。")).font(.caption).foregroundStyle(.secondary)
                        } else if !model.resultIsCurrent {
                            Text(L("此结果属于先前保存的草稿。保存修改后可重新生成。")).font(.caption).foregroundStyle(.secondary)
                        } else if let issue = model.candidateAdmissionIssue {
                            Text(issue).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                        }
                        if let height = model.fittedTransitionHeightMillimeters {
                            Text(String(format: L("实际连接过渡高度为%.1f毫米。"), locale: Locale.current, height))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let preview = model.generatedPreview { CustomShapeGeneratedPreviewView(preview: preview) }
                        else { Text(L("此候选不提供轮廓预览。")).font(.caption) }
                    }
                }
            }
            HStack {
                Text(model.hasPreviousResult ? L("候选状态见生成结果") : L("未认证")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L("关闭")) { model.onCancel() }.disabled(model.isSaving)
                Button(L("另存为 .bsshape…")) { model.chooseExportLocation() }.disabled(!model.canExport)
                Button(L("另存为新形状")) { Task { await model.saveAsNewShape() } }.disabled(!model.canSaveAsNewShape)
                Button(L("保存草稿")) { Task { await model.save() } }.disabled(!model.canSave)
            }
        }.padding().frame(minWidth: 650, minHeight: 640).disabled(model.libraryCloseInProgress)
    }
    @ViewBuilder private var transitionHeightControls: some View {
        if model.usesAutomaticTransitionHeight {
            Button(L("手动设定过渡高度")) { model.editFallbackTransitionHeight(model.transitionHeightMillimeters) }
                .disabled(model.isBusy)
        } else {
            Text(L("连接过渡高度（毫米）"))
            TextField("", value: Binding(get: { model.transitionHeightMillimeters },
                set: { model.editFallbackTransitionHeight($0) }), format: .number)
                .frame(width: 70).disabled(model.isBusy)
            Button(L("恢复自动过渡高度")) { model.useAutomaticTransitionHeight() }
                .disabled(model.isBusy)
        }
    }
    private func editor(for document: CustomShapeImportPreviewDocument) -> AnyView {
        do {
            return AnyView(try CustomShapeImportPreviewView(
                document: document, restoredOptions: model.editorInitialOptions,
                fallbackTransitionHeightMeters: model.transitionHeightMillimeters / 1000
            ) { model.options = $0 })
        }
        catch { return AnyView(Text(CustomShapeDraftWizardModel.message(for: error)).foregroundStyle(.red)) }
    }
}

@MainActor
final class CustomShapeDraftWizardController: NSWindowController, NSWindowDelegate {
    let model: CustomShapeDraftWizardModel
    var onClosed: () -> Void = {}
    private var discardConfirmed = false
    private var isConfirming = false
    init(model: CustomShapeDraftWizardModel) {
        self.model = model
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 760), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = L("自定义形状草稿"); window.isReleasedWhenClosed = false
        window.collectionBehavior.insert(.moveToActiveSpace)
        super.init(window: window)
        window.delegate = self; model.ownerWindow = window
        model.onCancel = { [weak self] in self?.window?.performClose(nil) }
        model.confirmDiscardBeforeImport = { [weak self] completion in
            guard let self else { completion(false); return }
            self.confirmClose(completion)
        }
        window.contentViewController = NSHostingController(rootView: CustomShapeDraftWizardView(model: model))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    func refreshLocalizedInterface() { window?.title = L("自定义形状草稿"); model.refreshLocalizedInterface() }
    func setLibraryCloseInProgress(_ active: Bool) { model.libraryCloseInProgress = active }
    func show() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
        if window?.isVisible != true { window?.center() }
        showWindow(nil); window?.makeKeyAndOrderFront(nil)
    }
    /// Used by the owning library to gather all approvals before closing any editor.
    func confirmClose(_ completion: @escaping (Bool) -> Void) {
        guard !model.isSaving, !isConfirming, let window else { completion(false); return }
        // A file picker must finish first. performClose cannot close its parent yet;
        // approving here would let the library disappear and leave a frozen editor.
        guard window.attachedSheet == nil else { completion(false); return }
        guard model.isDirty else { completion(true); return }
        isConfirming = true
        let alert = NSAlert(); alert.messageText = L("舍弃未保存的修改？")
        alert.informativeText = L("已保存的草稿会保留，当前未保存的修改会被舍弃。")
        alert.addButton(withTitle: L("继续编辑")); alert.addButton(withTitle: L("舍弃修改"))
        alert.beginSheetModal(for: window) { [weak self] response in
            // AppKit still has the sheet attached during its completion callback.
            // Wait for sheet teardown before performClose or another editor's alert.
            DispatchQueue.main.async {
                self?.isConfirming = false; completion(response == .alertSecondButtonReturn)
            }
        }
    }
    func closeApproved() { discardConfirmed = true; model.closeEditorSession(); window?.performClose(nil) }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if discardConfirmed { return true }
        if model.libraryCloseInProgress { return false }
        guard !model.isSaving else { return false }
        if !model.isDirty { model.closeEditorSession(); return true }
        confirmClose { [weak self] approved in if approved { self?.closeApproved() } }
        return false
    }
    func windowWillClose(_ notification: Notification) { model.closeEditorSession(); onClosed() }
}
