import SwiftUI
import AppKit
import BalloonCore

/// 设置窗口的六个页签（图案批次5新增「图案配置」）。
enum SettingsTabID: Hashable {
    case general, colors, balloons, patterns, physics, hotkeys
}

/// 设置界面的共享状态：包着`SettingsStore`，让SwiftUI能观察变更。
final class SettingsModel: ObservableObject {
    @Published var settings: AppSettings {
        didSet {
            guard !isSyncing, settings != store.settings else { return }
            store.update { $0 = settings }
        }
    }
    /// 快捷键冲突（勾选「全局快捷键」时一次性检查的结果）。
    @Published var conflicts: Set<HotkeyAction> = []
    /// 界面按钮要发的世界命令。
    var send: ([WorldCommand]) -> Void = { _ in }
    /// 出生解析（图案批次5）：设置界面里任何「新增气球」的按钮都要经过它，
    /// 与`AppDelegate.resolveOverlayDecor`同一份`OverlayResolver`调用。
    var resolveDecor: (BalloonShape) -> BalloonDecor = { _ in .none }
    /// 暂停状态与可用形状由App回填。
    @Published var isPaused = false
    @Published var availableShapes: [BalloonShape] = BalloonShape.allCases
    /// 世界里还装着的内容物名字（IF-5）：气体页签据此禁用「删除」。
    /// 做成闭包而不是`@Published`快照拷贝：设置窗口开着时用户随时会换气体，
    /// 每次画界面现问最新快照比按帧往界面里推一份省事，也不会有推漏的时刻。
    var gasSpeciesInUse: () -> Set<String> = { [] }
    var restartRendering: () -> Void = {}
    /// 当前选中的页签（图案批次5：「气球配置」页签的「图案…」按钮要跳转到「图案配置」页签）。
    @Published var selectedTab: SettingsTabID = .general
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
            (L("充气一次"), b.inflateOnce), (L("放气一次"), b.deflateOnce)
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
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
}

/// 设置窗口（需求4.1.4五个页签）。
struct SettingsView: View {
    @ObservedObject var model: SettingsModel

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
        // 不写死尺寸：写死时页签栏与窗口内容区尺寸打架，栏位会错位（需求方2026-09-16）
        .frame(minWidth: 620, minHeight: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 数字输入

/// 需求4.1.4的数字输入行为：全角转半角；小数或异常字符串在回车或离开输入框时丢弃并还原为已设定值。
struct ValidatedIntField: View {
    let title: String
    @Binding var value: Int
    var range: ClosedRange<Int>
    var suffix: String = ""
    @State private var text: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        // 自己排一整行：把标题交给Form当label时，中日文标题会被挤成两三行（本机离屏预览实测）
        HStack(spacing: 8) {
            Text(title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            TextField("", text: $text)
                .multilineTextAlignment(.trailing)
                .frame(width: 96)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            if !suffix.isEmpty {
                Text(suffix).foregroundStyle(.secondary)
                    .frame(minWidth: 52, alignment: .leading)
                    .lineLimit(1)
            }
        }
        .onAppear { text = String(value) }
        .onChange(of: value) { _, v in if !focused { text = String(v) } }
    }

    private func commit() {
        if let v = SettingsInput.integer(text, in: range) { value = v }
        text = String(value)   // 非法输入直接还原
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
    @State private var text: String = ""
    @FocusState private var focused: Bool

    /// 组合控件（滑块加输入框）里只要输入框本身，不要再排一次标题。
    var showsTitle = true

    var body: some View {
        HStack(spacing: 8) {
            if showsTitle {
                Text(title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
            }
            TextField("", text: $text)
                .multilineTextAlignment(.trailing)
                .frame(width: 96)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            if !suffix.isEmpty {
                Text(suffix).foregroundStyle(.secondary)
                    .frame(minWidth: 52, alignment: .leading)
                    .lineLimit(1)
            }
        }
        .onAppear { text = String(format: format, value) }
        .onChange(of: value) { _, v in if !focused { text = String(format: format, v) } }
    }

    private func commit() {
        if let v = SettingsInput.number(text, in: range) { value = v }
        text = String(format: format, value)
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

    var body: some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 150, alignment: .leading)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Slider(value: $value, in: range).disabled(!enabled)
            ValidatedDoubleField(title: title, value: $value, range: range, suffix: suffix, showsTitle: false)
                .disabled(!enabled)
        }
        .opacity(enabled ? 1 : 0.5)
    }
}

// MARK: - 通用

struct GeneralSettingsTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Toggle(L("开机启动"), isOn: $model.settings.launchAtLogin)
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
                Picker(L("窗口追踪模式"), selection: $model.settings.trackingMode) {
                    Text(L("自动")).tag(TrackingModeSetting.auto)
                    Text(L("辅助功能事件")).tag(TrackingModeSetting.event)
                    Text(L("轮询")).tag(TrackingModeSetting.polling)
                }
                SectionResetButton(model: model) { d, s in
                    s.maxRenderFPS = d.maxRenderFPS
                    s.captureHz = d.captureHz
                    s.physicsHz = d.physicsHz
                    s.trackingMode = d.trackingMode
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
                    Text(L("暂停")).tag(PerformanceAction.pause)
                    Text(L("减速")).tag(PerformanceAction.slowDown)
                    Text(L("中止")).tag(PerformanceAction.suspendRender)
                    Text(L("退出")).tag(PerformanceAction.quit)
                }
                SectionResetButton(model: model) { d, s in
                    s.performanceAlertNotify = d.performanceAlertNotify
                    s.performanceAlertBufferSeconds = d.performanceAlertBufferSeconds
                    s.performanceActionNotify = d.performanceActionNotify
                    s.performanceAction = d.performanceAction
                }
            }
            Section {
                HStack {
                    Button(model.isPaused ? L("解除暂停") : L("暂停")) {
                        model.send([model.isPaused ? .resume : .pause])
                    }
                    Button(L("重启渲染")) { model.restartRendering() }
                    Button(L("退出")) { NSApplication.shared.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// 「选定显示器」的多选。
struct DisplayPicker: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading) {
            ForEach(NSScreen.screens.indices, id: \.self) { i in
                let screen = NSScreen.screens[i]
                let id = Int((screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0)
                Toggle(displayName(screen, index: i), isOn: Binding(
                    get: { model.settings.selectedDisplayIDs.contains(id) },
                    set: { on in
                        var ids = Set(model.settings.selectedDisplayIDs)
                        if on { ids.insert(id) } else { ids.remove(id) }
                        model.settings.selectedDisplayIDs = ids.sorted()
                    }))
            }
        }
    }

    private func displayName(_ screen: NSScreen, index: Int) -> String {
        L("显示器") + " \(index + 1)（\(Int(screen.frame.width))×\(Int(screen.frame.height))）"
    }
}
