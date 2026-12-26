import SwiftUI
import AppKit
import Combine
import BalloonCore
import UniformTypeIdentifiers

/// 设置窗口侧栏分类（macOS 26/27 Liquid Glass NavigationSplitView）。
enum SettingsTabID: String, CaseIterable, Identifiable, Hashable {
    case general
    case colors
    case patterns
    case balloons
    case physics
    case power
    case hotkeys

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .general: return "通用"
        case .colors: return "外观与颜色"
        case .patterns: return "图案"
        case .balloons: return "气球与互动"
        case .physics: return "物理与材质"
        case .power: return "性能与节能"
        case .hotkeys: return "快捷键"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .colors: return "paintpalette"
        case .patterns: return "photo.on.rectangle"
        case .balloons: return "balloon"
        case .physics: return "atom"
        case .power: return "bolt.fill"
        case .hotkeys: return "keyboard"
        }
    }
}

/// 设置界面的共享状态：包着`SettingsStore`，让SwiftUI能观察变更。
final class SettingsModel: ObservableObject {
    @Published var settings: AppSettings {
        didSet {
            guard !isSyncing, settings != store.settings else { return }
            do {
                try store.updateAdmitted { $0 = settings }
                settingsSaveError = nil
            } catch {
                settingsSaveError = String(describing: error)
            }
            // Admission/storage can reject or normalize the proposal. The controls
            // must show the actual accepted value, never an unsaved optimistic value.
            if settings != store.settings {
                isSyncing = true
                settings = store.settings
                isSyncing = false
            }
        }
    }
    @Published var settingsSaveError: String?
    @Published var usesDisplayScaleFallback = false
    @Published private var renderingSliderValue: Double?
    private var renderingSliderKey: WritableKeyPath<AppSettings, Double>?
    private var renderingSliderCancelled = false
    var applyRenderingSliderPreview: (AppSettings) -> Void = { _ in }

    var isPreviewingRenderingSlider: Bool { renderingSliderKey != nil && !renderingSliderCancelled }

    var renderingSettings: AppSettings {
        var result = settings
        if let key = renderingSliderKey, let value = renderingSliderValue {
            result[keyPath: key] = value
        }
        return result
    }

    func beginRenderingSlider(_ key: WritableKeyPath<AppSettings, Double>) {
        guard renderingSliderKey != key else { return }
        cancelRenderingSlider()
        renderingSliderKey = key
    }

    func setRenderingSlider(_ key: WritableKeyPath<AppSettings, Double>, to value: Double) {
        guard renderingSliderKey == key else {
            settings[keyPath: key] = value
            return
        }
        guard !renderingSliderCancelled else { return }
        renderingSliderValue = value
        applyRenderingSliderPreview(renderingSettings)
    }

    func finishRenderingSlider(_ key: WritableKeyPath<AppSettings, Double>) {
        guard renderingSliderKey == key else { return }
        let proposed = renderingSliderValue
        renderingSliderKey = nil
        renderingSliderCancelled = false
        renderingSliderValue = nil
        guard let proposed else { return }
        settings[keyPath: key] = proposed
        if settings[keyPath: key] != proposed { applyRenderingSliderPreview(settings) }
    }

    func cancelRenderingSlider(_ key: WritableKeyPath<AppSettings, Double>? = nil, untilDragEnds: Bool = false) {
        guard let active = renderingSliderKey, key == nil || key == active else { return }
        // Escape cancels the preview, not the control’s still-active mouse drag.
        renderingSliderCancelled = untilDragEnds
        if !untilDragEnds { renderingSliderKey = nil }
        renderingSliderValue = nil
        applyRenderingSliderPreview(settings)
    }
    /// 快捷键冲突（勾选「全局快捷键」时一次性检查的结果）。
    @Published var conflicts: Set<HotkeyAction> = []
    /// 界面按钮要发的世界命令。
    var send: ([WorldCommand]) -> Void = { _ in }
    var removeAllBalloons: () -> Void = {}
    var requestQuit: () -> Void = {}
    /// 出生解析：设置界面里任何「新增气球」的按钮都要经过它。
    var resolveDecor: (BalloonShape) -> BalloonDecor = { _ in .none }
    /// 暂停状态与可用形状由App回填。
    @Published var isPaused = false
    @Published var isWorldReleased = false
    @Published var effectiveTimeScale: Double?
    /// Returns whether the active runtime handled the toggle.
    var tryTogglePause: () -> Bool = { false }
    @Published var availableShapes: [BalloonShape] = BalloonShape.allCases
    @Published var customShapeNames: [String: String] = [:]
    var configurableShapes: [BalloonShape] {
        let builtins = BalloonShape.allCases
        let known = Set(builtins)
        return builtins + Array(Set(availableShapes).subtracting(known)).sorted { $0.rawValue < $1.rawValue }
    }
    func configurableShapeName(_ shape: BalloonShape) -> String {
        Self.configurableShapeName(shape, among: availableShapes, names: customShapeNames)
    }

    static func configurableShapeName(_ shape: BalloonShape, among availableShapes: [BalloonShape],
                                      names customShapeNames: [String: String]) -> String {
        if case .custom = shape {
            let name = customShapeNames[shape.rawValue]
            let hasSameName = availableShapes.contains { other in
                other != shape && other.isCustom && customShapeNames[other.rawValue] == name
            }
            if let name, !hasSameName,
               !BalloonShape.allCases.contains(where: { $0.displayName == name }) { return name }
            return (name ?? shape.displayName) + " (" + String(shape.rawValue.suffix(8)) + ")"
        }
        return shape.displayName
    }
    /// Availability follows the active physical owner's actual capability.
    @Published var handRotationControlsAvailable = false
    @Published var grabSpinControlAvailable = false
    var overloadIterationControlAvailable: Bool { false }
    /// 世界里还装着的内容物名字：气体页签据此禁用「删除」。
    var gasSpeciesInUse: () -> Set<String> = { [] }
    var restartRendering: () -> Void = {}
    var openCustomShapeDrafts: @MainActor () -> Void = {}
    var preparePressureCalibration: @MainActor () -> Void = {}
    var checkForUpdates: @MainActor () -> Void = {}
    @Published var pressureCalibrationController: PressureCalibrationViewController? = nil
    @Published var pressureCalibrationMessageKey = "默认关闭；校准不会自动开启。仅当前已存在的气球画布可绑定。"
    var releaseApplicationEnergySource: @MainActor () -> Void = {}
    /// 当前选中的侧栏分类。
    @Published var selectedTab: SettingsTabID = .general
    @Published var showsMaterialCurveLibrary = false
    lazy var materialCurveLibrarySession = MaterialCurveLibrarySession(model: self)
    var openDroppedBalloonSpaceFiles: (@MainActor ([URL]) -> Void)?
    private var pendingFileDrops: [(id: UUID, files: [URL]?)] = []

    @MainActor
    func beginDroppedBalloonSpaceFiles() -> (@MainActor ([URL]) -> Void)? {
        guard let open = openDroppedBalloonSpaceFiles else { return nil }
        let id = UUID()
        pendingFileDrops.append((id, nil))
        return { [weak self] files in
            guard let self, let index = self.pendingFileDrops.firstIndex(where: { $0.id == id }) else { return }
            self.pendingFileDrops[index].files = files
            while let ready = self.pendingFileDrops.first?.files {
                self.pendingFileDrops.removeFirst()
                open(ready)
            }
        }
    }
    /// 跳转目标形状：非nil时`PatternSettingsTab`据此选中对应的形状行，用完立刻清空。
    @Published var patternJumpShape: BalloonShape?
    /// 已注册的资产，键为`BalloonShape.rawValue`：`OverlayCanvasView`画标准态轮廓要用。
    @Published var meshAssets: [String: BalloonMeshAsset] = [:]

    /// 修饰键绑定的冲突说明（两项设成同一组合时给出，nil表示没有冲突）。
    var bindingConflict: String? {
        let b = settings.interactionBindings
        let named: [(String, ModifierCombo)] = [
            (L("按压"), b.press), (L("拉扯"), b.pull),
            (L("充气一次"), b.inflateOnce), (L("放气一次"), b.deflateOnce),
            (L("右键菜单附加键"), b.contextMenu)
        ]
        for i in 0..<named.count {
            for j in (i + 1)..<named.count where !named[i].1.isEmpty && named[i].1 == named[j].1 {
                return L("修饰键冲突：") + named[i].0 + " / " + named[j].0
            }
        }
        return nil
    }

    private let store: SettingsStore
    private var isSyncing = false
    private var observer: NSObjectProtocol?

    init(store: SettingsStore = .shared) {
        self.store = store
        self.settings = store.settings
        observer = NotificationCenter.default.addObserver(forName: SettingsStore.didChange, object: nil,
                                                          queue: .main) { [weak self] _ in
            guard let self else { return }
            self.isSyncing = true
            self.settings = self.store.settings
            self.isSyncing = false
            self.cancelRenderingSlider()
        }
    }

    var materialCurvesUnreadable: Bool { NC7StableCheckpoint.hasUnreadableMaterialCurves }

    func materialCurveEditor(for curve: MaterialCurveConfiguration) -> MaterialCurveSettingsEditor {
        MaterialCurveSettingsEditor(store: store, curve: curve)
    }

    func selectMaterialCurve(_ id: String?) throws {
        try MaterialCurveSettingsEditor.select(id, in: store)
    }

    func restoreMaterialCurveLibrary(_ data: Data, replacing expected: MaterialCurveLibrary) throws {
        guard store.settings.materialCurves == expected else { throw MaterialCurveFailure.staleEditor }
        try MaterialCurveSettingsEditor.restore(data, into: store)
    }

    func restoreMaterialCurveLibrary(_ library: MaterialCurveLibrary, replacing expected: MaterialCurveLibrary) throws {
        guard store.settings.materialCurves == expected else { throw MaterialCurveFailure.staleEditor }
        try store.commitMaterialCurves(library)
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
}

/// 设置主界面：原生 macOS 26/27 NavigationSplitView 侧栏布局，自动承接系统 Liquid Glass。
struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    /// 详情栏（尤其是「图案」页签左右双栏）的最小宽度。
    static let minimumDetailWidth: CGFloat = 600
    /// 整个设置窗口最小宽度（184pt 侧栏 + 600pt 详情栏 ≈ 784pt）。
    static let minimumWindowWidth: CGFloat = 780
    static let minimumWindowHeight: CGFloat = 520

    private static var versionCaption: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        if let short, let build, !short.isEmpty, !build.isEmpty {
            return "v\(short) (\(build))"
        }
        if let short, !short.isEmpty { return "v\(short)" }
        return "BalloonSpace"
    }

    var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            List(SettingsTabID.allCases, selection: $model.selectedTab) { tab in
                HStack(spacing: 8) {
                    Label(L(tab.titleKey), systemImage: tab.symbolName)
                    Spacer(minLength: 0)
                    if tab == .hotkeys && !model.conflicts.isEmpty {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 7, height: 7)
                    } else if tab == .balloons && model.bindingConflict != nil {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 7, height: 7)
                    }
                }
                .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 172, ideal: 184, max: 210)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                sidebarFooter
            }
            .toolbar(removing: .sidebarToggle)
        } detail: {
            detailContent(model.selectedTab)
                .id(model.selectedTab)
                .navigationTitle(L(model.selectedTab.titleKey))
        }
        .navigationSplitViewStyle(.balanced)
        .onExitCommand(perform: model.isPreviewingRenderingSlider
                       ? { model.cancelRenderingSlider(untilDragEnds: true) } : nil)
        .sheet(isPresented: $model.showsMaterialCurveLibrary, onDismiss: {
            if model.materialCurveLibrarySession.hasWaitingExternalImport {
                model.showsMaterialCurveLibrary = true
            }
        }) { MaterialCurveLibraryView(model: model) }
        .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            let files = providers.filter { $0.canLoadObject(ofClass: NSURL.self) }
            guard !files.isEmpty, let deliver = model.beginDroppedBalloonSpaceFiles() else { return false }
            let reads = DispatchGroup()
            var ordered = [URL?](repeating: nil, count: files.count)
            for (index, file) in files.enumerated() {
                reads.enter()
                _ = file.loadObject(ofClass: NSURL.self) { object, _ in
                    let url = object as? URL
                    DispatchQueue.main.async {
                        if let url, url.isFileURL { ordered[index] = url }
                        reads.leave()
                    }
                }
            }
            reads.notify(queue: .main) { deliver(ordered.compactMap { $0 }) }
            return true
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let message = model.settingsSaveError {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("设置未保存，已恢复实际值。"))
                        .font(.callout.bold())
                    Text(message).font(.caption).textSelection(.enabled)
                }
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
            }
        }
        .frame(minWidth: SettingsView.minimumWindowWidth, minHeight: SettingsView.minimumWindowHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            HStack(spacing: 8) {
                Text(L("物理模拟"))
                    .font(.caption)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Toggle("", isOn: Binding(
                    get: { !model.isPaused && !model.isWorldReleased },
                    set: { wantRunning in
                        if model.isWorldReleased {
                            if wantRunning { model.restartRendering() }
                        } else if wantRunning == model.isPaused {
                            if !model.tryTogglePause() {
                                model.send([wantRunning ? .resume : .pause])
                            }
                        }
                    }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.mini)
            }
            Text(Self.versionCaption)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(10)
    }

    @ViewBuilder
    private func detailContent(_ tab: SettingsTabID) -> some View {
        switch tab {
        case .general:
            GeneralSettingsTab(model: model)
        case .colors:
            ColorSettingsTab(model: model)
        case .patterns:
            PatternSettingsTab(model: model)
        case .balloons:
            BalloonSettingsTab(model: model)
        case .physics:
            PhysicsSettingsTab(model: model)
        case .power:
            PowerSettingsTab(model: model)
        case .hotkeys:
            HotkeySettingsTab(model: model)
        }
    }
}

// MARK: - 通用行控件与分段标题

/// macOS 26/27 紧凑开关行（对标 reference-mac-app：左标题、右迷你开关）。
struct SettingsSwitchRow: View {
    let title: String
    @Binding var isOn: Bool
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(title)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Toggle("", isOn: $isOn)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.mini)
            }
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 分段标题栏：左侧标题，右侧可选「恢复默认」小按钮，避免每段底部多占一行。
struct SettingsSectionHeader: View {
    let title: String
    @ObservedObject var model: SettingsModel
    var applyReset: ((AppSettings, inout AppSettings) -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
            Spacer()
            if let applyReset {
                Button(L("恢复默认")) {
                    var s = model.settings
                    applyReset(AppSettings(), &s)
                    model.settings = s
                }
                .controlSize(.small)
            }
        }
    }
}

// MARK: - 数字输入

struct SettingsNumericDraft {
    var text = ""
    private var displayedText = ""

    var editedText: String? { text == displayedText ? nil : text }

    mutating func display(_ formatted: String) {
        text = formatted
        displayedText = formatted
    }
}

/// 数字输入：全角转半角；非法输入在回车或失焦时还原为已设定值。
struct ValidatedIntField: View {
    let title: String
    @Binding var value: Int
    var range: ClosedRange<Int>
    var suffix: String = ""
    var fieldWidth: CGFloat = 84
    @State private var draft = SettingsNumericDraft()
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            TextField("", text: $draft.text)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: fieldWidth)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            if !suffix.isEmpty {
                Text(suffix).foregroundStyle(.secondary)
                    .font(.caption)
                    .frame(minWidth: 38, alignment: .leading)
                    .lineLimit(1)
            }
        }
        .onAppear { draft.display(String(value)) }
        .onChange(of: value) { _, v in if !focused { draft.display(String(v)) } }
    }

    private func commit() {
        if let text = draft.editedText, let parsed = SettingsInput.integer(text, in: range) { value = parsed }
        draft.display(String(value))
    }
}

struct ValidatedDoubleField: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var suffix: String = ""
    var format: String = "%.2f"
    var fieldWidth: CGFloat = 84
    @State private var draft = SettingsNumericDraft()
    @FocusState private var focused: Bool
    var showsTitle = true

    var body: some View {
        HStack(spacing: 8) {
            if showsTitle {
                Text(title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
            }
            TextField("", text: $draft.text)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: fieldWidth)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            if !suffix.isEmpty {
                Text(suffix).foregroundStyle(.secondary)
                    .font(.caption)
                    .frame(minWidth: 38, alignment: .leading)
                    .lineLimit(1)
            }
        }
        .onAppear { draft.display(SettingsInput.formatNumber(value, format: format)) }
        .onChange(of: value) { _, v in if !focused { draft.display(SettingsInput.formatNumber(v, format: format)) } }
    }

    private func commit() {
        if let text = draft.editedText, let parsed = SettingsInput.number(text, in: range) { value = parsed }
        draft.display(SettingsInput.formatNumber(value, format: format))
    }
}

/// 独立段落底部「恢复默认值」按钮（供图案编辑器等非 Form 分段使用）。
struct SectionResetButton: View {
    @ObservedObject var model: SettingsModel
    let apply: (AppSettings, inout AppSettings) -> Void

    var body: some View {
        HStack {
            Spacer()
            Button(L("恢复默认值")) {
                var s = model.settings
                apply(AppSettings(), &s)
                model.settings = s
            }
            .controlSize(.small)
        }
    }
}

/// 滑块加数字输入组合。
struct SliderWithField: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var suffix: String = ""
    var enabled = true
    var titleWidth: CGFloat = 150
    var fieldWidth: CGFloat = 76
    var sliderValue: Binding<Double>? = nil
    var onSliderEditingChanged: (Bool) -> Void = { _ in }
    var numericFormat: String = "%.2f"

    var body: some View {
        HStack(spacing: 8) {
            Text(title).frame(width: titleWidth, alignment: .leading)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Slider(value: sliderValue ?? $value, in: range, onEditingChanged: onSliderEditingChanged)
                .controlSize(.small)
                .disabled(!enabled)
            ValidatedDoubleField(title: title, value: $value, range: range, suffix: suffix,
                                 format: numericFormat, fieldWidth: fieldWidth, showsTitle: false)
                .disabled(!enabled)
        }
        .opacity(enabled ? 1 : 0.5)
    }
}

/// Drag previews render-only settings. The numeric field keeps its direct commit.
struct RenderingSettingsSlider: View {
    let title: String
    @ObservedObject var model: SettingsModel
    let key: WritableKeyPath<AppSettings, Double>
    var enabled = true
    var titleWidth: CGFloat = 150
    var fieldWidth: CGFloat = 76

    var body: some View {
        let field = Binding(get: { model.renderingSettings[keyPath: key] },
                            set: { model.settings[keyPath: key] = $0 })
        let slider = Binding(get: { model.renderingSettings[keyPath: key] },
                             set: { model.setRenderingSlider(key, to: $0) })
        SliderWithField(title: title, value: field, range: 0...1, enabled: enabled,
                        titleWidth: titleWidth, fieldWidth: fieldWidth, sliderValue: slider,
                        onSliderEditingChanged: { editing in
                            if editing { model.beginRenderingSlider(key) }
                            else { model.finishRenderingSlider(key) }
                        })
            .onDisappear { model.cancelRenderingSlider(key) }
    }
}

// MARK: - 通用

struct GeneralSettingsTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Picker(L("应用语言"), selection: $model.settings.language) {
                    Text(L("跟随系统")).tag(AppLanguage.system)
                    Text(L("中文")).tag(AppLanguage.zh)
                    Text("English").tag(AppLanguage.en)
                    Text(L("日本語")).tag(AppLanguage.ja)
                }
                SettingsSwitchRow(title: L("开机启动"), isOn: $model.settings.launchAtLogin)
                if model.settings.launchAtLogin && SettingsStore.shared.loginItemNeedsAttention {
                    Text(L("开机启动尚未生效。请在系统设置的登录项里批准；若没有此项，先关闭再重新开启。"))
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SettingsSwitchRow(title: L("显示Dock栏图标"), isOn: $model.settings.showDockIcon)
                SettingsSwitchRow(title: L("显示菜单栏图标"), isOn: $model.settings.showMenuBarIcon)
                SettingsSwitchRow(title: L("自动检查更新"), isOn: $model.settings.autoCheckUpdates)
                HStack {
                    Text(L("软件更新"))
                    Spacer()
                    Button(L("立即检查更新…")) { model.checkForUpdates() }
                }
            } header: {
                SettingsSectionHeader(title: L("应用与显示"), model: model) { d, s in
                    s.launchAtLogin = d.launchAtLogin
                    s.showDockIcon = d.showDockIcon
                    s.showMenuBarIcon = d.showMenuBarIcon
                    s.autoCheckUpdates = d.autoCheckUpdates
                    s.language = d.language
                }
            }

            Section {
                SettingsSwitchRow(
                    title: L("仅在主显示器上运行"),
                    isOn: $model.settings.mainDisplayOnly,
                    subtitle: L("关掉后其他显示器才加入渲染范围，下面的模式也才真正起作用。")
                )
                if !model.settings.mainDisplayOnly {
                    Picker(L("边界模式"), selection: $model.settings.multiDisplayMode) {
                        Text(L("硬边界")).tag(BoundaryMode.hard)
                        Text(L("软边界")).tag(BoundaryMode.soft)
                        Text(L("连接")).tag(BoundaryMode.connected)
                        Text(L("广域")).tag(BoundaryMode.wideArea)
                        Text(L("选定显示器")).tag(BoundaryMode.selectedDisplays)
                    }
                    if model.settings.multiDisplayMode == .selectedDisplays {
                        DisplayPicker(model: model)
                        Text(L("没有可用的所选显示器时，仅在主显示器上运行。"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                SettingsSectionHeader(title: L("多显示器行为"), model: model) { d, s in
                    s.mainDisplayOnly = d.mainDisplayOnly
                    s.multiDisplayMode = d.multiDisplayMode
                    s.selectedDisplayIDs = d.selectedDisplayIDs
                }
            }

            Section {
                SettingsSwitchRow(title: L("普通应用窗口"), isOn: $model.settings.windowObstacleFilter.normalWindows)
                SettingsSwitchRow(title: L("浮动窗口与面板"), isOn: $model.settings.windowObstacleFilter.floatingWindows)
                SettingsSwitchRow(title: L("桌面部件"), isOn: $model.settings.windowObstacleFilter.desktopWidgets)
                SettingsSwitchRow(title: L("全屏窗口"), isOn: $model.settings.windowObstacleFilter.fullScreenWindows)
                SettingsSwitchRow(title: L("Dock"), isOn: $model.settings.windowObstacleFilter.dock)
                SettingsSwitchRow(title: L("菜单与系统界面"), isOn: $model.settings.windowObstacleFilter.systemUI)
            } header: {
                SettingsSectionHeader(title: L("窗口障碍物过滤"), model: model) { d, s in
                    s.windowObstacleFilter = d.windowObstacleFilter
                }
            }

            Section(L("运行控制")) {
                HStack(spacing: 8) {
                    Button(model.isPaused ? L("解除暂停") : L("暂停")) {
                        if !model.tryTogglePause() {
                            model.send([model.isPaused ? .resume : .pause])
                        }
                    }
                    .disabled(model.isWorldReleased)
                    Button(model.isWorldReleased ? MenuStructure.startRenderingTitle : L("重启渲染")) {
                        model.restartRendering()
                    }
                    Spacer()
                    Button(L("退出")) { model.requestQuit() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 性能与节能

struct PowerSettingsTab: View {
    @ObservedObject var model: SettingsModel
    @State private var currentTemperatureC: Double?

    var body: some View {
        Form {
            Section {
                ValidatedIntField(title: L("最大渲染帧率"), value: $model.settings.maxRenderFPS, range: 1...1000, suffix: "FPS")
                ValidatedIntField(title: L("物理演算频率"), value: $model.settings.physicsHz, range: 1...1000, suffix: "Hz")
                ValidatedIntField(title: L("窗口捕获频率"), value: $model.settings.captureHz, range: 1...1000, suffix: "Hz")
            } header: {
                SettingsSectionHeader(title: L("帧率与采样频率"), model: model) { d, s in
                    s.maxRenderFPS = d.maxRenderFPS
                    s.captureHz = d.captureHz
                    s.physicsHz = d.physicsHz
                }
            }

            Section {
                SettingsSwitchRow(
                    title: L("静止气球休眠"),
                    isOn: $model.settings.balloonSleepEnabled,
                    subtitle: L("休眠后气球停止演算；被推动或操作时唤醒，站在气嘴上的气球可能不会慢慢倒下。")
                )
                if model.settings.balloonSleepEnabled {
                    ValidatedDoubleField(title: L("静止多久后休眠"), value: $model.settings.balloonSleepAfterSeconds,
                                         range: 0.5...60, suffix: L("秒"), format: "%.1f")
                }
            } header: {
                SettingsSectionHeader(title: L("气球休眠"), model: model) { d, s in
                    s.balloonSleepEnabled = d.balloonSleepEnabled
                    s.balloonSleepAfterSeconds = d.balloonSleepAfterSeconds
                }
            }

            Section {
                SettingsSwitchRow(
                    title: L("空闲时自动节能"),
                    isOn: $model.settings.idlePowerSavingEnabled,
                    subtitle: L("没有气球、锁屏、显示器休眠或气球静止时自动降低能耗，不影响观感。")
                )
                if model.settings.idlePowerSavingEnabled {
                    SettingsSwitchRow(title: L("没有气球时暂停"), isOn: $model.settings.powerSavingNoBalloonsEnabled)
                    SettingsSwitchRow(title: L("锁屏或显示器休眠时暂停"), isOn: $model.settings.powerSavingScreenLockEnabled)
                    SettingsSwitchRow(title: L("有窗口铺满屏幕时暂停"), isOn: $model.settings.powerSavingFullscreenEnabled)
                    SettingsSwitchRow(title: L("切到其他Space时暂停渲染"), isOn: $model.settings.powerSavingSpaceHiddenEnabled)
                    SettingsSwitchRow(title: L("气球静止时降低演算频率"), isOn: $model.settings.powerSavingQuietMotionEnabled)
                }
            } header: {
                SettingsSectionHeader(title: L("空闲时自动节能"), model: model) { d, s in
                    s.idlePowerSavingEnabled = d.idlePowerSavingEnabled
                    s.powerSavingNoBalloonsEnabled = d.powerSavingNoBalloonsEnabled
                    s.powerSavingScreenLockEnabled = d.powerSavingScreenLockEnabled
                    s.powerSavingFullscreenEnabled = d.powerSavingFullscreenEnabled
                    s.powerSavingQuietMotionEnabled = d.powerSavingQuietMotionEnabled
                    s.powerSavingSpaceHiddenEnabled = d.powerSavingSpaceHiddenEnabled
                }
            }

            Section {
                SettingsSwitchRow(title: L("立即启用"), isOn: $model.settings.energySavingModeManualEnabled)
                SettingsSwitchRow(title: L("使用电池时启用节能模式"), isOn: $model.settings.energySavingModeOnBatteryEnabled)
                SettingsSwitchRow(title: L("系统低电量模式时自动启用"), isOn: $model.settings.energySavingModeLowPowerEnabled)
                Picker(L("启用时"), selection: $model.settings.energySavingBehavior) {
                    Text(L("降低速率")).tag(EnergySavingBehavior.reduced)
                    Text(L("冻结当前状态")).tag(EnergySavingBehavior.freeze)
                    Text(L("冻结并隐藏")).tag(EnergySavingBehavior.freezeHidden)
                    Text(L("释放所有资源")).tag(EnergySavingBehavior.release)
                }
                if model.settings.energySavingBehavior == .reduced {
                    ValidatedIntField(title: L("渲染帧率"), value: $model.settings.energySavingReducedRenderFPS, range: 1...1000, suffix: "FPS")
                    ValidatedIntField(title: L("演算频率"), value: $model.settings.energySavingReducedPhysicsHz, range: 1...1000, suffix: "Hz")
                }
                if model.settings.energySavingBehavior == .release {
                    Text(L("释放所有资源等同于重新启动一次应用：若「气球与互动」页签的「启动时重置气球数量」未勾选，退出节能模式后会按退出前的记录恢复；已勾选则按启动默认重新出生。"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                SettingsSectionHeader(title: L("节能模式"), model: model) { d, s in
                    s.energySavingModeManualEnabled = d.energySavingModeManualEnabled
                    s.energySavingModeOnBatteryEnabled = d.energySavingModeOnBatteryEnabled
                    s.energySavingModeLowPowerEnabled = d.energySavingModeLowPowerEnabled
                    s.energySavingBehavior = d.energySavingBehavior
                    s.energySavingReducedRenderFPS = d.energySavingReducedRenderFPS
                    s.energySavingReducedPhysicsHz = d.energySavingReducedPhysicsHz
                }
            }

            Section {
                Text(L("指定应用运行时，按此处单独选择的行为节能。移除所有应用后停用此来源，不影响其他节能条件。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Picker(L("指定应用运行时"), selection: $model.settings.applicationEnergySavingBehavior) {
                    Text(L("降低速率")).tag(EnergySavingBehavior.reduced)
                    Text(L("冻结当前状态")).tag(EnergySavingBehavior.freeze)
                    Text(L("冻结并隐藏")).tag(EnergySavingBehavior.freezeHidden)
                    Text(L("释放所有资源")).tag(EnergySavingBehavior.release)
                }
                SettingsSwitchRow(
                    title: L("目标应用全部退出后自动关闭"),
                    isOn: $model.settings.applicationEnergySourceAutoDeactivate
                )
                if model.settings.applicationEnergySourceRetained {
                    HStack {
                        Text(L("应用节能来源仍在保持中"))
                            .font(.caption).foregroundStyle(.orange)
                        Spacer()
                        Button(L("手动解除")) { model.releaseApplicationEnergySource() }
                            .controlSize(.small)
                    }
                }
                ForEach(model.settings.applicationEnergySavingTargetBundleIdentifiers, id: \.self) { bundleID in
                    HStack {
                        Text(bundleID).font(.caption).monospaced()
                        Spacer()
                        Button {
                            model.settings.applicationEnergySavingTargetBundleIdentifiers.removeAll { $0 == bundleID }
                        } label: {
                            Image(systemName: "trash").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    Button(L("添加应用…")) { pickEnergySavingApplication() }
                        .controlSize(.small)
                    Spacer()
                }
            } header: {
                SettingsSectionHeader(title: L("指定应用"), model: model) { d, s in
                    s.applicationEnergySavingTargetBundleIdentifiers = d.applicationEnergySavingTargetBundleIdentifiers
                    s.applicationEnergySavingBehavior = d.applicationEnergySavingBehavior
                    s.applicationEnergySourceAutoDeactivate = d.applicationEnergySourceAutoDeactivate
                }
            }

            Section {
                SettingsSwitchRow(title: L("设备发热时降低速率"), isOn: $model.settings.powerSavingThermalEnabled)
                if model.settings.powerSavingThermalEnabled {
                    SliderWithField(title: L("温度阈值"), value: $model.settings.powerSavingThermalThresholdCelsius,
                                    range: 40...110, suffix: "°C")
                    if let temp = currentTemperatureC {
                        Text(String(format: L("当前读取温度：%.1f °C"), temp))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                SettingsSectionHeader(title: L("热压保护"), model: model) { d, s in
                    s.powerSavingThermalEnabled = d.powerSavingThermalEnabled
                    s.powerSavingThermalThresholdCelsius = d.powerSavingThermalThresholdCelsius
                }
            }
            .task(id: model.settings.powerSavingThermalEnabled) {
                guard model.settings.powerSavingThermalEnabled else {
                    currentTemperatureC = nil
                    return
                }
                while !Task.isCancelled {
                    let sampled = await Task.detached(priority: .utility) {
                        HIDTemperatureSource.shared.currentTemperatureCelsius()
                    }.value
                    if Task.isCancelled { break }
                    currentTemperatureC = sampled
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
            }

            Section {
                Text(L("近5秒物理平均帧率低于30 fps时（入睡、节能、减速等有意降低的节奏不算），或GPU一帧耗时超过帧间隔时，进入性能警报。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                SettingsSwitchRow(title: L("性能警报通知"), isOn: $model.settings.performanceAlertNotify)
                ValidatedIntField(title: L("性能警报缓冲时间"), value: $model.settings.performanceAlertBufferSeconds,
                                  range: 0...86400, suffix: L("秒"))
                SettingsSwitchRow(title: L("性能警报后行为通知"), isOn: $model.settings.performanceActionNotify)
                Picker(L("性能警报后行为"), selection: $model.settings.performanceAction) {
                    Text(L("无")).tag(PerformanceAction.none)
                    Text(L("减速")).tag(PerformanceAction.slowDown)
                    Text(L("退出")).tag(PerformanceAction.quit)
                }
                if model.settings.performanceAction == .slowDown {
                    Text(L("减速时整个场景以慢动作运行，气球与窗口保持同步。"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                SettingsSectionHeader(title: L("性能警报"), model: model) { d, s in
                    s.performanceAlertNotify = d.performanceAlertNotify
                    s.performanceAlertBufferSeconds = d.performanceAlertBufferSeconds
                    s.performanceActionNotify = d.performanceActionNotify
                    s.performanceAction = d.performanceAction
                }
            }
        }
        .formStyle(.grouped)
    }

    private func pickEnergySavingApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK else { return }
        let ownID = Bundle.main.bundleIdentifier ?? ""
        var list = model.settings.applicationEnergySavingTargetBundleIdentifiers
        for url in panel.urls {
            if case let .success(bid) = ApplicationEnergyTargets.identifier(forApplicationAt: url, ownBundleIdentifier: ownID),
               !list.contains(bid) {
                list.append(bid)
            }
        }
        model.settings.applicationEnergySavingTargetBundleIdentifiers = list
    }
}

/// 「选定显示器」的多选。
struct DisplayPicker: View {
    @ObservedObject var model: SettingsModel
    @State private var displays: [DisplayChoice] = []

    private struct DisplayChoice: Identifiable {
        let id: Int
        let title: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(displays) { display in
                Toggle(display.title, isOn: Binding(
                    get: { model.settings.selectedDisplayIDs.contains(display.id) },
                    set: { on in
                        var ids = Set(model.settings.selectedDisplayIDs)
                        if on { ids.insert(display.id) } else { ids.remove(display.id) }
                        model.settings.selectedDisplayIDs = ids.sorted()
                    }))
            }
        }
        .onAppear(perform: refreshDisplays)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            refreshDisplays()
        }
    }

    private func refreshDisplays() {
        var seen = Set<Int>()
        displays = NSScreen.screens.enumerated().compactMap { index, screen in
            let id = Int((screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID())
            guard seen.insert(id).inserted else { return nil }
            let number = "\(L("显示器")) \(index + 1)"
            let label = screen.localizedName.isEmpty ? number : "\(number) - \(screen.localizedName)"
            let title = String(format: L("%@: %d × %d (%@)"),
                               label, Int(screen.frame.width), Int(screen.frame.height),
                               screen.frame.origin == .zero ? L("主屏") : L("副屏"))
            return DisplayChoice(id: id, title: title)
        }
    }
}
