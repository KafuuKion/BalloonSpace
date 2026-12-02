import SwiftUI
import AppKit
import Combine
import BalloonCore
import UniformTypeIdentifiers

/// 设置窗口的六个页签（图案批次5新增「图案配置」）。
enum SettingsTabID: Hashable {
    case general, colors, balloons, patterns, physics, hotkeys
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
                #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
                if settings.softness == 0,
                   case .unsupportedCommand("owned_settings_transition")? = error as? OwnedRuntimeFailure {
                    settingsSaveError = L("此版本不支持将全局柔软度设为 0（刚体模式）；已保留原设置。")
                } else {
                    settingsSaveError = String(describing: error)
                }
                #else
                settingsSaveError = String(describing: error)
                #endif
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
    /// 出生解析（图案批次5）：设置界面里任何「新增气球」的按钮都要经过它，
    /// 与`AppDelegate.resolveOverlayDecor`同一份`OverlayResolver`调用。
    var resolveDecor: (BalloonShape) -> BalloonDecor = { _ in .none }
    /// 暂停状态与可用形状由App回填。
    @Published var isPaused = false
    @Published var isWorldReleased = false
    #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
    @Published var effectiveTimeScale: Double?
    #endif
    /// Returns whether the active runtime handled the toggle.
    var tryTogglePause: () -> Bool = { false }
    @Published var availableShapes: [BalloonShape] = BalloonShape.allCases
    @Published var customShapeNames: [String: String] = [:]
    var configurableShapes: [BalloonShape] {
        #if BALLOONSPACE_SVG_FUTURE
        let builtins = BalloonShape.allCases
        let known = Set(builtins)
        return builtins + Array(Set(availableShapes).subtracting(known)).sorted { $0.rawValue < $1.rawValue }
        #else
        return BalloonShape.allCases
        #endif
    }
    func configurableShapeName(_ shape: BalloonShape) -> String {
        Self.configurableShapeName(shape, among: availableShapes, names: customShapeNames)
    }

    static func configurableShapeName(_ shape: BalloonShape, among availableShapes: [BalloonShape],
                                      names customShapeNames: [String: String]) -> String {
        #if BALLOONSPACE_SVG_FUTURE
        if case .custom = shape {
            let name = customShapeNames[shape.rawValue]
            let hasSameName = availableShapes.contains { other in
                other != shape && other.isCustom && customShapeNames[other.rawValue] == name
            }
            if let name, !hasSameName,
               !BalloonShape.allCases.contains(where: { $0.displayName == name }) { return name }
            return (name ?? shape.displayName) + " (" + String(shape.rawValue.suffix(8)) + ")"
        }
        #endif
        return shape.displayName
    }
    /// Availability follows the active physical owner's actual capability.
    @Published var handRotationControlsAvailable = false
    @Published var grabSpinControlAvailable = false
    /// 「气球休眠」一节暂时隐藏，应用稳定后加回休眠功能（用户2026-11-30决定）。设置字段、存储键、选项与本地化文字都保留。
    /// 加回时把右侧换回原条件`!CommandLine.arguments.contains(World2BackendCandidate.legacyWorld1LaunchArgument)`
    /// （默认2.x权威后端消费休眠设置；显式1.x诊断后端不展示无效控制）。
    @Published var balloonSleepControlsAvailable = false
    @Published var overloadIterationControlAvailable = false
    /// 世界里还装着的内容物名字（IF-5）：气体页签据此禁用「删除」。
    /// 做成闭包而不是`@Published`快照拷贝：设置窗口开着时用户随时会换气体，
    /// 每次画界面现问最新快照比按帧往界面里推一份省事，也不会有推漏的时刻。
    var gasSpeciesInUse: () -> Set<String> = { [] }
    var restartRendering: () -> Void = {}
    var openCustomShapeDrafts: @MainActor () -> Void = {}
    var preparePressureCalibration: @MainActor () -> Void = {}
    @Published var pressureCalibrationController: PressureCalibrationViewController? = nil
    @Published var pressureCalibrationMessageKey = "默认关闭；校准不会自动开启。仅当前已存在的气球画布可绑定。"
    var releaseApplicationEnergySource: @MainActor () -> Void = {}
    /// 当前选中的页签（图案批次5：「气球配置」页签的「图案…」按钮要跳转到「图案配置」页签）。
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
            // Provider completion is asynchronous; the actual drop order owns delivery.
            while let ready = self.pendingFileDrops.first?.files {
                self.pendingFileDrops.removeFirst()
                open(ready)
            }
        }
    }
    /// 跳转目标形状：非nil时`PatternSettingsTab`据此选中对应的形状行，用完立刻清空，
    /// 不然下次单纯点开「图案配置」页签也会被强制跳一次选中。
    @Published var patternJumpShape: BalloonShape?
    /// 已注册的资产，键为`BalloonShape.rawValue`（图案批次5）：`OverlayCanvasView`画标准态轮廓要用，
    /// 由`AppDelegate`在打开设置窗口时回填（与`availableShapes`同一个来源，只是多带了顶点数据）。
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

    // Keep curve writes on the checked durable adapter, never the auto-saving binding.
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

/// 设置窗口（需求4.1.4五个页签）。
struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    /// 设置窗口的最小宽度。抽成常量是因为「图案配置」的左右两栏各有宽度下限，
    /// 两者之和不许超过它（`PatternSettingsLayout`，有单测守着，需求方2026-09-18实测第2、3条）。
    static let minimumWindowWidth: CGFloat = 620
    static let minimumWindowHeight: CGFloat = 520

    var body: some View {
        // `selection`绑到`model.selectedTab`：批次5要让「气球配置」页签的「图案…」按钮能跳转到
        // 「图案配置」页签，原来的`TabView`没有绑定选择，程序没法切页签。
        TabView(selection: $model.selectedTab) {
            GeneralSettingsTab(model: model).tabItem { Label(L("通用"), systemImage: "gearshape") }
                .tag(SettingsTabID.general)
            ColorSettingsTab(model: model).tabItem { Label(L("颜色配置"), systemImage: "paintpalette") }
                .tag(SettingsTabID.colors)
            // 新增页签：「图案配置」，排在「颜色配置」之后、「气球配置」之前（方案§6.1：
            // 可视化编辑器需要一整块面积，塞进「气球配置」已有的八个Section会滚动过长；
            // 图案与颜色配置里的材质/花纹并列成气球外观的两个维度，独立页签与需求原文一致）。
            PatternSettingsTab(model: model).tabItem { Label(L("图案配置"), systemImage: "photo.on.rectangle") }
                .tag(SettingsTabID.patterns)
            BalloonSettingsTab(model: model).tabItem { Label(L("气球配置"), systemImage: "balloon") }
                .tag(SettingsTabID.balloons)
            PhysicsSettingsTab(model: model).tabItem { Label(L("物理配置"), systemImage: "atom") }
                .tag(SettingsTabID.physics)
            HotkeySettingsTab(model: model).tabItem { Label(L("快捷键"), systemImage: "keyboard") }
                .tag(SettingsTabID.hotkeys)
        }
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
        // 不写死尺寸：写死时页签栏与窗口内容区尺寸打架，栏位会错位（需求方2026-09-16）
        .frame(minWidth: SettingsView.minimumWindowWidth, minHeight: SettingsView.minimumWindowHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

/// 需求4.1.4的数字输入行为：全角转半角；小数或异常字符串在回车或离开输入框时丢弃并还原为已设定值。
struct ValidatedIntField: View {
    let title: String
    @Binding var value: Int
    var range: ClosedRange<Int>
    var suffix: String = ""
    /// 输入框宽度。默认96；窄栏（「图案配置」的左右两栏）里传小一点，
    /// 不然一行排不下、后面的控件整个溢出到可视区之外（需求方2026-09-18实测第3条）。
    var fieldWidth: CGFloat = 96
    @State private var draft = SettingsNumericDraft()
    @FocusState private var focused: Bool

    var body: some View {
        // 自己排一整行：把标题交给Form当label时，中日文标题会被挤成两三行（本机离屏预览实测）
        HStack(spacing: 8) {
            Text(title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            TextField("", text: $draft.text)
                .multilineTextAlignment(.trailing)
                .frame(width: fieldWidth)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            if !suffix.isEmpty {
                Text(suffix).foregroundStyle(.secondary)
                    .frame(minWidth: 52, alignment: .leading)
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
    /// 浮点一律两位小数（需求方2026-09-17需求3之四：「浮点数配置位数太多」）。
    /// 个别需要更多位的（例如很小的速率）可以单独传format覆盖。
    var format: String = "%.2f"
    /// 输入框宽度，理由同`ValidatedIntField.fieldWidth`。
    var fieldWidth: CGFloat = 96
    @State private var draft = SettingsNumericDraft()
    @FocusState private var focused: Bool

    /// 组合控件（滑块加输入框）里只要输入框本身，不要再排一次标题。
    var showsTitle = true

    var body: some View {
        HStack(spacing: 8) {
            if showsTitle {
                Text(title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
            }
            TextField("", text: $draft.text)
                .multilineTextAlignment(.trailing)
                .frame(width: fieldWidth)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            if !suffix.isEmpty {
                Text(suffix).foregroundStyle(.secondary)
                    .frame(minWidth: 52, alignment: .leading)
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

/// 「恢复默认值」按钮（需求方2026-09-17需求3之七）：**只**还原本段的字段，其余一律不动。
///
/// 每一段自己列出要还原哪些字段（`apply`把一份出厂设置里的对应值抄过来），
/// 这样加了新字段忘记登记时最坏是「这一项还原不到」，而不是把别的段一起改掉。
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

/// 滑块加数字输入的组合（需求里多处用到）。
struct SliderWithField: View {
    let title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var suffix: String = ""
    var enabled = true
    /// 标题列宽度。默认150；窄栏里传小一点，理由同`ValidatedIntField.fieldWidth`
    /// （标题150加输入框96就占去246点，「图案配置」的右栏下限只有300点，滑杆会被挤成零宽）。
    var titleWidth: CGFloat = 150
    /// 数字输入框宽度，透传给`ValidatedDoubleField`。
    var fieldWidth: CGFloat = 96
    var sliderValue: Binding<Double>? = nil
    var onSliderEditingChanged: (Bool) -> Void = { _ in }
    var numericFormat: String = "%.2f"

    var body: some View {
        HStack(spacing: 8) {
            Text(title).frame(width: titleWidth, alignment: .leading)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Slider(value: sliderValue ?? $value, in: range, onEditingChanged: onSliderEditingChanged)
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
    var fieldWidth: CGFloat = 96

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

    static func mouseSurfaceInstructions(_ settings: AppSettings) -> [String] {
        let bindings = settings.interactionBindings
        let followsPointer = settings.surfaceGestureStyle == .cursorPull

        func instruction(_ mode: SurfaceForceMode, keys: ModifierCombo, boosted: Bool) -> String? {
            guard !keys.isEmpty else { return nil }
            let boost = boosted ? bindings.boost : ModifierCombo()
            let flags = InteractionModifiers(command: keys.command || boost.command,
                                             shift: keys.shift || boost.shift,
                                             option: keys.option || boost.option,
                                             control: keys.control || boost.control)
            guard bindings.surfaceForceMode(modifiers: flags) == mode,
                  bindings.isBoosted(modifiers: flags) == boosted else { return nil }
            let symbols = (flags.control ? "⌃" : "") + (flags.option ? "⌥" : "")
                + (flags.shift ? "⇧" : "") + (flags.command ? "⌘" : "")
            let title = followsPointer ? L("拉扯光标处的球皮") : (mode == .press ? L("按压") : L("拉扯"))
            let format = boosted ? "%1$@并加力：按住%2$@，在气球上按住左键。" : "%1$@：按住%2$@，在气球上按住左键。"
            return String(format: L(format), title, symbols)
        }

        return [false, true].flatMap { boosted -> [String] in
            let press = instruction(.press, keys: bindings.press, boosted: boosted)
            let pull = instruction(.pull, keys: bindings.pull, boosted: boosted)
            return followsPointer ? [press ?? pull].compactMap { $0 } : [press, pull].compactMap { $0 }
        }
    }

    var body: some View {
        Form {
            Section(L("触摸板压力")) {
                Button(L("校准当前气球画布")) { model.preparePressureCalibration() }
                Text(L(model.pressureCalibrationMessageKey)).font(.caption)
                #if BALLOONSPACE_R141_INTERACTIVE_CANDIDATE
                let instructions = Self.mouseSurfaceInstructions(model.settings)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L(instructions.isEmpty
                        ? "未设置可用的球皮施力组合。"
                        : "压力关闭或不可用时，可用鼠标和修饰键对球皮施力。"))
                    ForEach(instructions, id: \.self) { Text($0) }
                    Button(L("在气球配置中设置鼠标修饰键")) { model.selectedTab = .balloons }
                }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                #endif
                if let controller = model.pressureCalibrationController {
                    PressureCalibrationPane(controller: controller).frame(minHeight: 440)
                }
            }
            Section {
                Toggle(L("开机启动"), isOn: $model.settings.launchAtLogin)
                #if BALLOONSPACE_SELF_CONTAINED_LIQUID_RELEASE
                if model.settings.launchAtLogin && SettingsStore.shared.loginItemNeedsAttention {
                    Text(L("开机启动尚未生效。请在系统设置的登录项里批准；若没有此项，先关闭再重新开启。"))
                        .font(.callout)
                }
                #endif
                Toggle(L("显示Dock栏图标"), isOn: $model.settings.showDockIcon)
                Toggle(L("显示菜单栏图标"), isOn: $model.settings.showMenuBarIcon)
                Picker(L("应用语言"), selection: $model.settings.language) {
                    Text(L("跟随系统")).tag(AppLanguage.system)
                    Text(L("中文")).tag(AppLanguage.zh)
                    Text("English").tag(AppLanguage.en)
                    Text(L("日本語")).tag(AppLanguage.ja)
                }
                SectionResetButton(model: model) { d, s in
                    s.launchAtLogin = d.launchAtLogin
                    s.showDockIcon = d.showDockIcon
                    s.showMenuBarIcon = d.showMenuBarIcon
                    s.language = d.language
                }
            }
            Section {
                ValidatedIntField(title: L("最大渲染帧率"), value: $model.settings.maxRenderFPS, range: 1...1000, suffix: "FPS")
                ValidatedIntField(title: L("窗口捕获频率"), value: $model.settings.captureHz, range: 1...1000, suffix: "Hz")
                ValidatedIntField(title: L("物理演算频率"), value: $model.settings.physicsHz, range: 1...1000, suffix: "Hz")
                LabeledContent(L("窗口追踪模式"), value: L("轮询"))
                SectionResetButton(model: model) { d, s in
                    s.maxRenderFPS = d.maxRenderFPS
                    s.captureHz = d.captureHz
                    s.physicsHz = d.physicsHz
                }
            }
            Section(L("多显示器行为")) {
                Toggle(L("仅在主显示器上运行"), isOn: $model.settings.mainDisplayOnly)
                Text(L("关掉后其他显示器才加入渲染范围，下面的模式也才真正起作用。"))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("", selection: $model.settings.multiDisplayMode) {
                    Text(L("硬边界")).tag(BoundaryMode.hard)
                    Text(L("软边界")).tag(BoundaryMode.soft)
                    Text(L("连接")).tag(BoundaryMode.connected)
                    Text(L("广域")).tag(BoundaryMode.wideArea)
                    Text(L("选定显示器")).tag(BoundaryMode.selectedDisplays)
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .disabled(model.settings.mainDisplayOnly)
                if !model.settings.mainDisplayOnly && model.settings.multiDisplayMode == .selectedDisplays {
                    DisplayPicker(model: model)
                    Text(L("没有可用的所选显示器时，仅在主显示器上运行。"))
                        .font(.callout).foregroundStyle(.secondary)
                }
                SectionResetButton(model: model) { d, s in
                    s.mainDisplayOnly = d.mainDisplayOnly
                    s.multiDisplayMode = d.multiDisplayMode
                    s.selectedDisplayIDs = d.selectedDisplayIDs
                }
            }
            Section(L("窗口障碍物过滤")) {
                Toggle(L("普通应用窗口"), isOn: $model.settings.windowObstacleFilter.normalWindows)
                Toggle(L("浮动窗口与面板"), isOn: $model.settings.windowObstacleFilter.floatingWindows)
                Toggle(L("桌面部件"), isOn: $model.settings.windowObstacleFilter.desktopWidgets)
                Toggle(L("全屏窗口"), isOn: $model.settings.windowObstacleFilter.fullScreenWindows)
                Toggle(L("Dock"), isOn: $model.settings.windowObstacleFilter.dock)
                Toggle(L("菜单与系统界面"), isOn: $model.settings.windowObstacleFilter.systemUI)
                SectionResetButton(model: model) { d, s in s.windowObstacleFilter = d.windowObstacleFilter }
            }
            Section(L("性能警报")) {
                Toggle(L("性能警报通知"), isOn: $model.settings.performanceAlertNotify)
                ValidatedIntField(title: L("性能警报缓冲时间"), value: $model.settings.performanceAlertBufferSeconds,
                                  range: 0...86400, suffix: L("秒"))
                Toggle(L("性能警报后行为通知"), isOn: $model.settings.performanceActionNotify)
                Picker(L("性能警报后行为"), selection: $model.settings.performanceAction) {
                    Text(L("无")).tag(PerformanceAction.none)
                    Text(L("暂停")).tag(PerformanceAction.pause)
                    Text(L("减速")).tag(PerformanceAction.slowDown)
                    Text(L("中止")).tag(PerformanceAction.suspendRender)
                    Text(L("退出")).tag(PerformanceAction.quit)
                }
                if model.settings.performanceAction == .slowDown {
                    Text(L("减速时整个场景以慢动作运行，气球与窗口保持同步。"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if model.overloadIterationControlAvailable {
                    Toggle(L("过载时可选削减求解迭代"), isOn: $model.settings.reduceSolverIterationsWhenOverloaded)
                    Text(L("此选项可能改变回弹与能量。旧版削减预算原型曾测得恢复系数升高20%至47%；当前容差方案尚未测量。"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                SectionResetButton(model: model) { d, s in
                    s.performanceAlertNotify = d.performanceAlertNotify
                    s.performanceAlertBufferSeconds = d.performanceAlertBufferSeconds
                    s.performanceActionNotify = d.performanceActionNotify
                    s.performanceAction = d.performanceAction
                    s.reduceSolverIterationsWhenOverloaded = d.reduceSolverIterationsWhenOverloaded
                }
            }
            if model.balloonSleepControlsAvailable {
                Section(L("气球休眠")) {
                    Toggle(L("静止气球休眠"), isOn: $model.settings.balloonSleepEnabled)
                    ValidatedDoubleField(title: L("静止多久后休眠"), value: $model.settings.balloonSleepAfterSeconds,
                                         range: 0.5...60, suffix: L("秒"), format: "%.1f")
                        .disabled(!model.settings.balloonSleepEnabled)
                    Text(L("休眠后气球停止演算；被推动或操作时唤醒，站在气嘴上的气球可能不会慢慢倒下。"))
                        .font(.caption).foregroundStyle(.secondary)
                    SectionResetButton(model: model) { d, s in
                        s.balloonSleepEnabled = d.balloonSleepEnabled
                        s.balloonSleepAfterSeconds = d.balloonSleepAfterSeconds
                    }
                }
            }
            IdlePowerSavingSection(model: model)
            EnergySavingModeSection(model: model)
            Section {
                HStack {
                    Button(model.isPaused ? L("解除暂停") : L("暂停")) {
                        if !model.tryTogglePause() {
                            model.send([model.isPaused ? .resume : .pause])
                        }
                    }
                    .disabled(model.isWorldReleased)
                    Button(model.isWorldReleased ? MenuStructure.startRenderingTitle : L("重启渲染")) {
                        model.restartRendering()
                    }
                    Button(L("退出")) { model.requestQuit() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 节能设置（`docs/power-saving-design.md`§6，排期批三）

/// 「空闲时自动节能」：批一二那几条全局节能逻辑的总开关加逐项开关（§6理由5：保留逐项开关）。
/// 六个子项默认全部开着——关闭总开关或某个子项，只是让对应的`PowerGovernor.Reason`不再参与
/// 仲裁，行为回退到"批一二这些设置项还不存在"时的样子。
struct IdlePowerSavingSection: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Section(L("空闲时自动节能")) {
            Toggle(L("空闲时自动节能"), isOn: $model.settings.idlePowerSavingEnabled)
            Text(L("没有气球、锁屏、显示器休眠或气球静止时自动降低能耗，不影响观感。"))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Group {
                Toggle(L("没有气球时暂停"), isOn: $model.settings.powerSavingNoBalloonsEnabled)
                Toggle(L("锁屏或显示器休眠时暂停"), isOn: $model.settings.powerSavingScreenLockEnabled)
                // §2判据仍是骨架（未接运行时探测，见`FullscreenPauseEvaluator`顶注）：开关先留着，
                // 打开也暂时不会有可感知的行为变化。
                Toggle(L("有窗口铺满屏幕时暂停"), isOn: $model.settings.powerSavingFullscreenEnabled)
                Toggle(L("气球静止时降低演算频率"), isOn: $model.settings.powerSavingQuietMotionEnabled)
                ValidatedDoubleField(title: L("静止判定所需持续时间"), value: $model.settings.quietMotionPersistenceSeconds,
                                    range: 0.1...3600, suffix: L("秒"))
                    .disabled(!model.settings.powerSavingQuietMotionEnabled)
                    .opacity(model.settings.powerSavingQuietMotionEnabled ? 1 : 0.5)
                Toggle(L("切到其他Space时暂停渲染"), isOn: $model.settings.powerSavingSpaceHiddenEnabled)
                Toggle(L("设备发热时降低速率"), isOn: $model.settings.powerSavingThermalEnabled)
                // 需求方2026-09-18变更：主判据从「从哪一档开始」改成用户输入的温度数值。
                // 下面的回退档选择器保留：本机读不到温度时仍按系统档位判断（见`CurrentTemperatureRow`）。
                // 一位小数而不是默认的两位：这是个摄氏度，「85.00」比「85.0」多出来的那位没有意义
                // （需求方2026-09-17需求3之四「浮点数配置位数太多」的同一条口径）。
                ValidatedDoubleField(title: L("温度阈值"), value: $model.settings.powerSavingThermalThresholdCelsius,
                                     range: 40...110, suffix: "°C", format: "%.1f")
                    .disabled(!model.settings.powerSavingThermalEnabled)
                    .opacity(model.settings.powerSavingThermalEnabled ? 1 : 0.5)
                ValidatedDoubleField(title: L("释放迟滞"), value: $model.settings.thermalReleaseHysteresisCelsius,
                                     range: 0...10, suffix: "°C", format: "%.1f")
                    .disabled(!model.settings.powerSavingThermalEnabled)
                    .opacity(model.settings.powerSavingThermalEnabled ? 1 : 0.5)
                CurrentTemperatureRow()
                Picker(L("读不到温度时的起始档"), selection: $model.settings.powerSavingThermalStartLevel) {
                    Text(L("较热")).tag(ThermalStartLevel.serious)
                    Text(L("很热")).tag(ThermalStartLevel.critical)
                }
                .disabled(!model.settings.powerSavingThermalEnabled)
                .opacity(model.settings.powerSavingThermalEnabled ? 1 : 0.5)
                ValidatedDoubleField(title: L("持续多久才生效"), value: $model.settings.powerSavingThermalPersistenceSeconds,
                                    range: 0...86400, suffix: L("秒"))
                    .disabled(!model.settings.powerSavingThermalEnabled)
                    .opacity(model.settings.powerSavingThermalEnabled ? 1 : 0.5)
            }
            .disabled(!model.settings.idlePowerSavingEnabled)
            .opacity(model.settings.idlePowerSavingEnabled ? 1 : 0.5)
            SectionResetButton(model: model) { d, s in
                s.idlePowerSavingEnabled = d.idlePowerSavingEnabled
                s.powerSavingNoBalloonsEnabled = d.powerSavingNoBalloonsEnabled
                s.powerSavingScreenLockEnabled = d.powerSavingScreenLockEnabled
                s.powerSavingFullscreenEnabled = d.powerSavingFullscreenEnabled
                s.powerSavingQuietMotionEnabled = d.powerSavingQuietMotionEnabled
                s.quietMotionPersistenceSeconds = d.quietMotionPersistenceSeconds
                s.powerSavingSpaceHiddenEnabled = d.powerSavingSpaceHiddenEnabled
                s.powerSavingThermalEnabled = d.powerSavingThermalEnabled
                s.powerSavingThermalThresholdCelsius = d.powerSavingThermalThresholdCelsius
                s.thermalReleaseHysteresisCelsius = d.thermalReleaseHysteresisCelsius
                s.powerSavingThermalStartLevel = d.powerSavingThermalStartLevel
                s.powerSavingThermalPersistenceSeconds = d.powerSavingThermalPersistenceSeconds
            }
        }
    }
}

/// Target-app selector and independently configured energy behavior.
@MainActor
struct ApplicationEnergySourceSettings: View {
    @ObservedObject var model: SettingsModel
    @State private var selectionError: String?

    var body: some View {
        Group {
            Divider()
            Text(L("指定应用")).font(.headline)
            Text(L("指定应用运行时，按此处单独选择的行为节能。移除所有应用后停用此来源，不影响其他节能条件。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(model.settings.applicationEnergySavingTargetBundleIdentifiers, id: \.self) { identifier in
                let name = appName(identifier)
                HStack(spacing: 8) {
                    if let icon = appIcon(identifier) {
                        Image(nsImage: icon).resizable().frame(width: 24, height: 24)
                    } else {
                        Image(systemName: "app").frame(width: 24, height: 24)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        if let name {
                            Text(name)
                        } else {
                            Text(L("找不到此应用，可保留或移除"))
                            Text(identifier).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(L("移除")) {
                        model.settings.applicationEnergySavingTargetBundleIdentifiers.removeAll { $0 == identifier }
                    }.accessibilityLabel(L("移除") + " " + (name ?? identifier))
                }
            }
            HStack {
                Button(L("添加应用…"), action: chooseApplications)
                Picker(L("指定应用运行时"), selection: $model.settings.applicationEnergySavingBehavior) {
                    Text(L("降低速率")).tag(EnergySavingBehavior.reduced)
                    Text(L("冻结当前状态")).tag(EnergySavingBehavior.freeze)
                    Text(L("冻结并隐藏")).tag(EnergySavingBehavior.freezeHidden)
                    Text(L("释放所有资源")).tag(EnergySavingBehavior.release)
                }
            }
            Toggle(L("最后一个目标应用退出后自动停用"), isOn: $model.settings.applicationEnergySourceAutoDeactivate)
            if !model.settings.applicationEnergySourceAutoDeactivate {
                Text(L("关闭后，应用退出时继续保持此节能状态，重新启动BalloonSpace也会保留。可手动解除；目标应用仍在运行时会继续生效。"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if model.settings.applicationEnergySourceRetained {
                Button(L("解除保留的应用节能"), action: model.releaseApplicationEnergySource)
            }
        }
        .alert(L("无法添加此应用"), isPresented: Binding(get: { selectionError != nil }, set: { if !$0 { selectionError = nil } })) {
            Button(L("好"), role: .cancel) { selectionError = nil }
        } message: {
            Text(selectionError ?? "")
        }
    }

    private func chooseApplications() {
        let panel = NSOpenPanel()
        panel.title = L("选择应用")
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK else { return }
        var ids = model.settings.applicationEnergySavingTargetBundleIdentifiers
        var invalid: [String] = []
        for url in panel.urls {
            switch ApplicationEnergyTargets.identifier(forApplicationAt: url, ownBundleIdentifier: Bundle.main.bundleIdentifier ?? "") {
            case .success(let identifier):
                ids.append(identifier)
            case .failure(.ownApplication):
                invalid.append(L("不能选择BalloonSpace自身。"))
            case .failure(.notAnApplication), .failure(.missingIdentifier):
                invalid.append(L("无法识别所选应用：") + url.lastPathComponent)
            }
        }
        model.settings.applicationEnergySavingTargetBundleIdentifiers = ApplicationEnergyTargets.normalized(ids, ownBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        if !invalid.isEmpty { selectionError = invalid.joined(separator: "\n") }
    }

    private func appBundleURL(_ identifier: String) -> URL? {
        NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == identifier })?.bundleURL
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
    }

    private func appName(_ identifier: String) -> String? {
        if let name = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == identifier })?.localizedName { return name }
        guard let url = appBundleURL(identifier) else { return nil }
        return Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
    }

    private func appIcon(_ identifier: String) -> NSImage? {
        if let icon = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == identifier })?.icon { return icon }
        guard let url = appBundleURL(identifier) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}

/// 「当前温度」一行（需求方2026-09-18变更）：让用户当场看见这台机器读不读得到温度，
/// 读得到就知道自己填的阈值离现在有多远，读不到就知道设的阈值不会生效、走的是档位回退。
///
/// 刻意**不**跟着「设备发热时降低速率」开关走：开关关着的时候用户也需要这条信息才判断得了
/// 「打开它对我有没有用」。温度来源与`AppDelegate`的热压力轮询共用同一个
/// `HIDTemperatureSource.shared`，不另开一个`IOHIDEventSystemClient`。
///
/// 采样只在设置窗口开着时跑，间隔与`AppDelegate.thermalPollIntervalSeconds`一样是5秒
/// （为什么不更高频见`HIDTemperatureSource`的说明：一次采样要跨进程把几十个传感器事件
/// 各拷一遍，而这是个**省电**功能，为了看一个数字反复唤醒 CPU 说不过去）。
struct CurrentTemperatureRow: View {
    /// 定时器做成存储属性而不是在`body`里现建：`Timer.publish(...).autoconnect()`每次求值
    /// 都会产生一个新的发布者，写在`body`里等于每次重绘都换一条订阅（SwiftUI 的经典坑）。
    private let ticker = Timer.publish(every: 5, on: .main, in: .common).autoconnect()
    @State private var celsius: Double?

    var body: some View {
        Group {
            if let celsius {
                Text(L("当前温度：") + String(format: "%.1f", celsius) + " °C")
            } else {
                Text(L("本机无法读取温度，按系统档位判断"))
            }
        }
        .font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { celsius = HIDTemperatureSource.shared.currentTemperatureCelsius() }
        .onReceive(ticker) { _ in celsius = HIDTemperatureSource.shared.currentTemperatureCelsius() }
    }
}

/// 「节能模式」：三个触发条件（可同时成立，方案§6理由2）加「启用时」四选一（方案§6理由3：
/// 互斥，单选而不是并列勾选）。菜单栏两项镜像前两个触发（`AppDelegate.systemActionItems()`）。
struct EnergySavingModeSection: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Section(L("节能模式")) {
            Toggle(L("立即启用"), isOn: $model.settings.energySavingModeManualEnabled)
            // 文案与菜单栏那一项完全同名（方案§6理由4：「镜像同名勾选」），
            // 不是"使用电池时自动启用"这个更短的写法——两处一字不差才谈得上"同名"。
            Toggle(L("使用电池时启用节能模式"), isOn: $model.settings.energySavingModeOnBatteryEnabled)
            Toggle(L("系统低电量模式时自动启用"), isOn: $model.settings.energySavingModeLowPowerEnabled)
            Picker(L("启用时"), selection: $model.settings.energySavingBehavior) {
                Text(L("降低速率")).tag(EnergySavingBehavior.reduced)
                Text(L("冻结当前状态")).tag(EnergySavingBehavior.freeze)
                Text(L("冻结并隐藏")).tag(EnergySavingBehavior.freezeHidden)
                Text(L("释放所有资源")).tag(EnergySavingBehavior.release)
            }
            ApplicationEnergySourceSettings(model: model)
            if model.settings.energySavingBehavior == .reduced || model.settings.applicationEnergySavingBehavior == .reduced {
                Text(L("所有降低速率的节能条件共用以下速率设置。"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ValidatedIntField(title: L("渲染帧率"), value: $model.settings.energySavingReducedRenderFPS, range: 1...1000, suffix: "FPS")
                ValidatedIntField(title: L("演算频率"), value: $model.settings.energySavingReducedPhysicsHz, range: 1...1000, suffix: "Hz")
                ValidatedIntField(title: L("捕获频率"), value: $model.settings.energySavingReducedCaptureHz, range: 1...1000, suffix: "Hz")
                Text(L("以下三项默认关闭，都不影响「物理符合认知、气球完好」，可按需单独开启："))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle(L("关闭气球间的反射与透射光"), isOn: $model.settings.energySavingReducedDisableLighting)
                Toggle(L("降低轮廓细分级别"), isOn: $model.settings.energySavingReducedLowerSubdivision)
                Toggle(L("膜约束扫掠固定在下限"), isOn: $model.settings.energySavingReducedFixedSweep)
            }
            if model.settings.energySavingBehavior == .release || model.settings.applicationEnergySavingBehavior == .release {
                Text(L("释放所有资源等同于重新启动一次应用：若「气球配置」页签的「启动时重置气球数量」未勾选，退出节能模式后会按退出前的记录恢复；已勾选则按启动默认重新出生。"))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            SectionResetButton(model: model) { d, s in
                s.energySavingModeManualEnabled = d.energySavingModeManualEnabled
                s.energySavingModeOnBatteryEnabled = d.energySavingModeOnBatteryEnabled
                s.energySavingModeLowPowerEnabled = d.energySavingModeLowPowerEnabled
                s.energySavingBehavior = d.energySavingBehavior
                s.applicationEnergySavingTargetBundleIdentifiers = d.applicationEnergySavingTargetBundleIdentifiers
                s.applicationEnergySavingBehavior = d.applicationEnergySavingBehavior
                s.applicationEnergySourceAutoDeactivate = d.applicationEnergySourceAutoDeactivate
                s.applicationEnergySourceRetained = d.applicationEnergySourceRetained
                s.energySavingReducedRenderFPS = d.energySavingReducedRenderFPS
                s.energySavingReducedPhysicsHz = d.energySavingReducedPhysicsHz
                s.energySavingReducedCaptureHz = d.energySavingReducedCaptureHz
                s.energySavingReducedDisableLighting = d.energySavingReducedDisableLighting
                s.energySavingReducedLowerSubdivision = d.energySavingReducedLowerSubdivision
                s.energySavingReducedFixedSweep = d.energySavingReducedFixedSweep
            }
        }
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
        VStack(alignment: .leading) {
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
            let number = L("显示器") + " \(index + 1)"
            let name = screen.localizedName.isEmpty ? number : "\(number)：\(screen.localizedName)"
            return DisplayChoice(id: id, title: "\(name)（\(Int(screen.frame.width))×\(Int(screen.frame.height))）")
        }
    }
}
