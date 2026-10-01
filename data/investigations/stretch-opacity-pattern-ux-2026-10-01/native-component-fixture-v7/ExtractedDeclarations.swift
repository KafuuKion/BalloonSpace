import SwiftUI
import AppKit
import Combine
import BalloonCore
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
    /// Current product world is the 1.x PhysicsWorld. The 2.x adapter enables these controls when it can forward Q62
    /// changes to World.setHandRotation; exposing them before then would present switches with no physical effect.
    @Published var handRotationControlsAvailable = false
    /// 默认2.x权威后端消费休眠设置；显式1.x诊断后端不展示无效控制。
    @Published var balloonSleepControlsAvailable = !CommandLine.arguments.contains(World2BackendCandidate.legacyWorld1LaunchArgument)
    @Published var overloadIterationControlAvailable = false
    /// 世界里还装着的内容物名字（IF-5）：气体页签据此禁用「删除」。
    /// 做成闭包而不是`@Published`快照拷贝：设置窗口开着时用户随时会换气体，
    /// 每次画界面现问最新快照比按帧往界面里推一份省事，也不会有推漏的时刻。
    var gasSpeciesInUse: () -> Set<String> = { [] }
    var restartRendering: () -> Void = {}
    var releaseApplicationEnergySource: @MainActor () -> Void = {}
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

struct ValidatedIntField: View {
    let title: String
    @Binding var value: Int
    var range: ClosedRange<Int>
    var suffix: String = ""
    /// 输入框宽度。默认96；窄栏（「图案配置」的左右两栏）里传小一点，
    /// 不然一行排不下、后面的控件整个溢出到可视区之外（需求方2026-09-18实测第3条）。
    var fieldWidth: CGFloat = 96
    @State private var text: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        // 自己排一整行：把标题交给Form当label时，中日文标题会被挤成两三行（本机离屏预览实测）
        HStack(spacing: 8) {
            Text(title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            TextField("", text: $text)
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
    /// 输入框宽度，理由同`ValidatedIntField.fieldWidth`。
    var fieldWidth: CGFloat = 96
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
    /// 标题列宽度。默认150；窄栏里传小一点，理由同`ValidatedIntField.fieldWidth`
    /// （标题150加输入框96就占去246点，「图案配置」的右栏下限只有300点，滑杆会被挤成零宽）。
    var titleWidth: CGFloat = 150
    /// 数字输入框宽度，透传给`ValidatedDoubleField`。
    var fieldWidth: CGFloat = 96

    var body: some View {
        HStack(spacing: 8) {
            Text(title).frame(width: titleWidth, alignment: .leading)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Slider(value: $value, in: range).disabled(!enabled)
            ValidatedDoubleField(title: title, value: $value, range: range, suffix: suffix,
                                 fieldWidth: fieldWidth, showsTitle: false)
                .disabled(!enabled)
        }
        .opacity(enabled ? 1 : 0.5)
    }
}

// MARK: - 通用

enum PatternSettingsLayout {
    /// 左栏宽度区间。上限存在的意义：列表行再长也不许把分栏推宽。
    /// **上限加右栏下限必须落在窗口最小宽度以内**（`SettingsView.minimumWindowWidth`，有单测守着），
    /// 否则窗口一缩到最小，两栏的硬性需求就互相打架，谁也排不下。
    static let leftColumnMinWidth: CGFloat = 240
    static let leftColumnMaxWidth: CGFloat = 300
    /// 左栏内容（去掉两侧`padding(.horizontal)`各12点）能占的最大宽度，也是图像库行宽的上限。
    static let leftRowMaxWidth: CGFloat = leftColumnMaxWidth - 24
    /// 叠加位行的宽度上限：它在气球类型行之下、缩进20点，所以比图像库行再窄20点。
    static let slotRowMaxWidth: CGFloat = leftRowMaxWidth - 20
    /// 叠加位名称的宽度上限。名称是用户自己起的、长度不限，行里还要留下三个按钮的位置。
    static let slotRowNameMaxWidth: CGFloat = slotRowMaxWidth - 90
    /// 右栏最小宽度：画布与属性表都要在这个宽度里排得下。
    static let rightColumnMinWidth: CGFloat = 300
    /// 画布最小边长（方案§6.1原文写360，但那是在没有宽度上限的前提下；
    /// 加了上限之后按右栏最小宽度减去两侧留白取值，需求方在场时可再调）。
    static let canvasMinSide: CGFloat = 260
    /// 画布最大边长（第16条第1、2项同一次实测新加）：`GeometryReader`包着的画布默认会贪婪地
    /// 占满`rightColumn`让给它的全部高度，与标题、属性表这些「按内容定高」的兄弟节点抢空间时，
    /// 窗口矮的时候会把它们的可用高度挤没（620×600下标题整段消失，620×900下正常，逐档试出来的）。
    /// 给一个上限之后画布不再无限长大，右栏整体改包`ScrollView`兜底（见`rightColumn`）。
    static let canvasMaxSide: CGFloat = 420
    /// 属性表里标题列与数字输入框的宽度。默认的150+96在300点的右栏里排不下，
    /// 滑杆被挤成零宽、后面的输入框整个溢出到可视区之外（第3条「属性表显示不全」；
    /// 第16条第6项按620点窗口重新核对过一遍，见`PatternCanvasPreviewTests`）。
    static let formTitleWidth: CGFloat = 86
    static let formFieldWidth: CGFloat = 58
    /// 属性表的最小高度（第16条第5项新加：属性面板持续显示之后，「没有叠加位」的占位提示
    /// 不该比「有叠加位」的表单矮太多，切换时才不突兀）。右栏改整体滚动之后（见`rightColumn`），
    /// 表单本身不再需要一个独立的高度上限与内层`ScrollView`。
    static let propertyPanelMinHeight: CGFloat = 120
    /// 右栏标题区（标题+说明文字）的最小高度：给个下限兜底，配合`rightColumn`整栏可滚，
    /// 双重保证「可视化配置」这行标题不会在窗口矮的时候被挤没（第16条第1、2项）。
    static let rightTitleMinHeight: CGFloat = 92
}

/// 图像库列表的一行（需求方2026-09-18实测第2条）。
///
/// **原来是一整行平铺**：缩略图、名称输入框（`minWidth: 90`）、尺寸（定宽70）、单色判定（定宽90）、
/// 「N个类型引用」（不限宽），加上间距最少要400点上下，而左栏`minWidth`只有300——
/// 行把`HSplitView`的左栏整个撑开，右栏被挤，画布跟着变形。
///
/// 改成两行：第一行名称（可改），第二行尺寸、单色判定、引用数拼成一条`caption`，单行截断；
/// 外层`frame`把这一行的**理想宽度**钉死在上限以内（只给`maxWidth`不够，见下面那条注释），
/// 于是行宽不再随内容变——这正是离屏测试量的那个量。
struct PatternImageLibraryRow: View {
    let image: PatternImage
    let referenceCount: Int
    let rename: (String) -> Void

    var body: some View {
        HStack(spacing: 6) {
            thumbnail.frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                TextField("", text: Binding(get: { image.name }, set: rename))
                    .lineLimit(1)
                    .frame(maxWidth: 200)
                Text(summary)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: 220, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
        // `idealWidth`与`maxWidth`都钉死：只给`maxWidth`时**理想**宽度仍随文字长度走
        // （本机离屏实测：短名182点、长名236点），`HSplitView`看的正是理想宽度，
        // 于是长名字照样把左栏推宽。`minWidth: 0`保证栏被拖窄时行跟着压缩（文字截断）而不是溢出。
        .frame(minWidth: 0,
               idealWidth: PatternSettingsLayout.leftRowMaxWidth,
               maxWidth: PatternSettingsLayout.leftRowMaxWidth,
               alignment: .leading)
    }

    /// 尺寸、单色判定、引用数拼一条。三段各自定宽会再次把行撑开，拼成一条再统一截断最省宽度。
    private var summary: String {
        "\(image.pixelWidth)×\(image.pixelHeight)"
            + " · " + (image.isMonochrome ? L("单色，可换色") : L("多色"))
            + " · \(referenceCount)" + L("个类型引用")
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let ns = NSImage(contentsOf: PatternImageLibrary.fileURL(for: image.id)) {
            Image(nsImage: ns).resizable().aspectRatio(contentMode: .fit)
        } else {
            // 文件被删后加载退回「缺图像」而不是崩（方案§8「导入与落盘」同一口径）
            Image(systemName: "photo").foregroundStyle(.secondary)
        }
    }
}

/// 「图案配置」页签：图像库、逐类型叠加位列表、可视化画布（方案§6.2三块布局）。
///
/// 与「颜色配置」不冲突：材质/花纹是`ColorSettingsTab`管的正交轴，图案是印在球皮外面的图像，
/// 位置按每类气球配置（方案§6.1顶部说明）。第30批第16条七小条实测缺陷（左栏显示不全、
/// 标题在展开菜单时截断、去十字手柄、真管线预览、属性面板常驻、属性面板宽度、颜色可选）
/// 都在这个类型里，逐条改动见各自的注释。
struct PatternSettingsTab: View {
    @ObservedObject var model: SettingsModel
    @State private var selectedShape: BalloonShape = .round
    @State private var selectedImageID: UUID?
    @State private var selectedSlotID: UUID?
    @State private var importError: String?
    @State private var pendingRemoval: PatternImage?
    /// 「预览颜色」（第16条第7项：原来画布上没法选气球颜色看实际渲染效果）。
    /// 默认取「颜色配置」第一个预设；找不到时`requestPreviewRender()`退回`BalloonColor.ice`。
    @State private var previewColorName: String?
    /// 仅作用于当前预览，不写回「颜色配置」里的用户预设。
    @State private var previewCustomColor: BalloonColor?
    /// 真管线离屏渲染结果（第16条第4、7项，`PatternRenderPreview`）。nil时画布退回线稿+2D近似。
    @State private var previewImage: CGImage?
    /// 画布当前的实际尺寸（由`rightColumn`里的`GeometryReader`回填）：渲染纹理要按同一尺寸开，
    /// 与`OverlayCanvasGeometry`用的是同一份`viewSize`，画面与点选命中的相机参数才对得上。
    @State private var canvasSize: CGSize = CGSize(width: PatternSettingsLayout.canvasMinSide,
                                                    height: PatternSettingsLayout.canvasMinSide)

    private enum TintKind: Hashable { case fixed, randomList, followBalloon }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("图案与「颜色配置」里的材质、花纹互不冲突，可自由组合：材质决定球皮的光泽，花纹决定球皮里的体色分布，图案是印在球皮外面的图像。位置按每类气球配置，与颜色无关。"))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal)
            HSplitView {
                // 左栏给上限（第2条）、右栏只给下限：左栏的内容是定宽的列表，右栏的画布越宽越好用。
                leftColumn
                    .frame(minWidth: PatternSettingsLayout.leftColumnMinWidth,
                           maxWidth: PatternSettingsLayout.leftColumnMaxWidth)
                rightColumn.frame(minWidth: PatternSettingsLayout.rightColumnMinWidth)
            }
            // 第16条第1项：`HSplitView`必须真正撑满页签的可用高度，两栏各自的`ScrollView`才会在
            // 内部滚动，而不是把自己的「理想高度」报成内容的全部高度、把整个页签越撑越高——
            // 不加这一条，`shapeListSection`选中形状展开之后，后面的形状行会被推到窗口外面、
            // 永远够不到（需求方2026-09-18实测第1项：SwiftUI的`ScrollView`嵌在`HSplitView`里
            // 若没有显式的`maxHeight`，会向上报告内容高度而不是接受容器给的高度，
            // 于是「有多少内容就要多高」，容器本身反而没有机会对它做内部裁切+滚动）。
            .frame(maxHeight: .infinity)
        }
        .padding(.top, 10)
        .frame(maxHeight: .infinity)
        // 「气球配置」页签的「图案…」按钮跳转过来时选中对应形状（方案§6.1「两处入口，一份数据」）
        .onChange(of: model.patternJumpShape) { _, shape in
            guard let shape else { return }
            selectedShape = shape
            syncSelection()
            model.patternJumpShape = nil
        }
        .onChange(of: selectedShape) { _, _ in syncSelection() }
        .onChange(of: model.settings.shapeOverlays[selectedShape.rawValue]) { _, _ in
            syncSelection()
            requestPreviewRender()
        }
        .onChange(of: previewColorName) { _, _ in requestPreviewRender() }
        .onChange(of: previewCustomColor) { _, _ in requestPreviewRender() }
        .onChange(of: model.settings.colors) { _, _ in requestPreviewRender() }
        .onChange(of: model.settings.patternImages) { _, _ in requestPreviewRender() }
        .onChange(of: model.settings.patternCurvature) { _, _ in requestPreviewRender() }
        .onChange(of: model.settings.overlayInkCoverage) { _, _ in requestPreviewRender() }
        .onChange(of: model.settings.overlayStretchFade) { _, _ in requestPreviewRender() }
        .onChange(of: canvasSize) { _, _ in requestPreviewRender() }
        .onAppear {
            if let shape = model.patternJumpShape {
                selectedShape = shape
                model.patternJumpShape = nil
            }
            if previewColorName == nil { previewColorName = model.settings.colors.first?.name }
            syncSelection()
            requestPreviewRender()
        }
    }

    /// 保证「已叠加」有内容时属性面板总有东西可显示（第16条第5项：属性面板持续显示，
    /// 不再隐藏／出现）：当前选中项若不在这一形状的叠加位里（刚切换了形状、或选中的那位被删了），
    /// 补选第一个叠加位；这一形状压根没有叠加位时才留空（属性面板此时显示既有的占位提示）。
    private func syncSelection() {
        let slots = model.settings.shapeOverlays[selectedShape.rawValue]?.slots ?? []
        if let id = selectedSlotID, slots.contains(where: { $0.id == id }) { return }
        selectedSlotID = slots.first?.id
    }

    /// 请求一次真管线预览（第16条第4、7项）。节流与后台渲染都在`PatternRenderPreview`内部做，
    /// 这里只负责把「当前该渲染什么」拼成一份`Request`；资产还没回填时（`model.meshAssets`
    /// 由`AppDelegate`在打开设置窗口时填，理论上应当已经有）直接清空预览、退回线稿+2D近似。
    private func requestPreviewRender() {
        guard let asset = model.meshAssets[selectedShape.rawValue] else {
            previewImage = nil
            return
        }
        let config = model.settings.shapeOverlays[selectedShape.rawValue] ?? ShapeOverlayConfig()
        let presets = model.settings.colors
        let color = Self.previewColor(custom: previewCustomColor, name: previewColorName, presets: presets)
        let request = PatternRenderPreview.Request(shape: selectedShape, asset: asset, color: color, config: config,
                                                   images: model.settings.patternImages, colorPresets: presets,
                                                   viewSize: canvasSize)
        let requestedShape = selectedShape
        PatternRenderPreview.shared.requestRender(request) { image in
            // 请求发出之后用户可能已经换了形状：那份结果对当前画面已经不适用，丢弃即可，
            // 下一次`requestPreviewRender()`（`selectedShape`的`onChange`触发）会补上正确的一份。
            guard self.selectedShape == requestedShape else { return }
            self.previewImage = image
        }
    }

    static func previewColor(custom: BalloonColor?, name: String?, presets: [ColorPreset]) -> BalloonColor {
        custom ?? presets.first { $0.name == name }?.balloonColor
            ?? presets.first?.balloonColor ?? BalloonColor.ice
    }

    // MARK: 左栏：全局参数、图像库、气球类型

    private var leftColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                globalTuningSection
                Divider()
                imageLibrarySection
                Divider()
                shapeListSection
            }
            .padding(.horizontal)
            .padding(.bottom, 12)
            // 内容宽度钉在左栏上限以内：不钉的话`ScrollView`会把子视图的理想宽度往外报，
            // `HSplitView`照着理想宽度把左栏推宽（第2条的直接表现）。
            .frame(minWidth: 0,
                   idealWidth: PatternSettingsLayout.leftRowMaxWidth,
                   maxWidth: PatternSettingsLayout.leftRowMaxWidth,
                   alignment: .leading)
        }
    }

    /// 弧面映射强度/墨遮盖力/拉伸淡出/层数上限（批次5从`BalloonRenderer`的静态量开放成设置项，见
    /// `AppSettings.patternCurvature`等字段的文档）。
    private var globalTuningSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("全局参数")).font(.headline)
            // 窄栏口径（第2、3条）：默认的150点标题列加96点输入框在左栏里排不下
            SliderWithField(title: L("弧面映射强度"), value: $model.settings.patternCurvature, range: 0...1,
                            titleWidth: PatternSettingsLayout.formTitleWidth,
                            fieldWidth: PatternSettingsLayout.formFieldWidth)
            SliderWithField(title: L("墨的遮盖力"), value: $model.settings.overlayInkCoverage, range: 0...1,
                            titleWidth: PatternSettingsLayout.formTitleWidth,
                            fieldWidth: PatternSettingsLayout.formFieldWidth)
            SliderWithField(title: L("随拉伸淡出"), value: $model.settings.overlayStretchFade, range: 0...1,
                            titleWidth: PatternSettingsLayout.formTitleWidth,
                            fieldWidth: PatternSettingsLayout.formFieldWidth)
            ValidatedIntField(title: L("最多叠几层"), value: $model.settings.maxOverlayLayers, range: 1...4,
                              suffix: L("层"), fieldWidth: PatternSettingsLayout.formFieldWidth)
            SectionResetButton(model: model) { d, s in
                s.patternCurvature = d.patternCurvature
                s.overlayInkCoverage = d.overlayInkCoverage
                s.overlayStretchFade = d.overlayStretchFade
                s.maxOverlayLayers = d.maxOverlayLayers
            }
        }
    }

    private var imageLibrarySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("图像库")).font(.headline)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.settings.patternImages) { image in
                        imageRow(image)
                            .padding(.vertical, 3).padding(.horizontal, 6)
                            .background(selectedImageID == image.id ? Color.accentColor.opacity(0.18) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                            .onTapGesture { selectedImageID = image.id }
                    }
                }
            }
            .frame(minHeight: 110, maxHeight: 160)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.25)))
            HStack {
                Button(L("导入图像…")) { importImage() }
                Button(L("移除")) { requestRemoveSelectedImage() }
                    .disabled(selectedImageID == nil)
                Spacer()
            }
            if let importError {
                Text(importError).font(.caption).foregroundStyle(.red)
            }
            SectionResetButton(model: model) { d, s in s.patternImages = d.patternImages }
        }
        .alert(item: $pendingRemoval) { image in
            let shapes = PatternLibraryEditor.shapesReferencing(image.id, in: model.settings.shapeOverlays)
            return Alert(title: Text(L("移除图像？")),
                         message: Text(shapes.isEmpty ? "" :
                            L("以下类型仍在引用它，一并移除对应叠加位：")
                            + shapes.map { displayName(forShapeRawValue: $0) }.joined(separator: "、")),
                         primaryButton: .destructive(Text(L("移除"))) { removeImage(image) },
                         secondaryButton: .cancel(Text(L("取消"))))
        }
    }

    private func imageRow(_ image: PatternImage) -> some View {
        PatternImageLibraryRow(
            image: image,
            referenceCount: PatternLibraryEditor.shapesReferencing(image.id, in: model.settings.shapeOverlays).count,
            rename: { newValue in
                var images = model.settings.patternImages
                PatternLibraryEditor.rename(&images, id: image.id, to: newValue)
                model.settings.patternImages = images
            })
    }

    private func displayName(forShapeRawValue raw: String) -> String {
        BalloonShape(rawValue: raw)?.displayName ?? raw
    }

    private func importImage() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK else { return }
        var images = model.settings.patternImages
        var errors: [String] = []
        for url in panel.urls {
            switch PatternImageLibrary.importImage(from: url, existing: images) {
            case let .imported(entry):
                images.append(entry)
                selectedImageID = entry.id
            case let .alreadyPresent(entry):
                selectedImageID = entry.id
            case let .failed(message):
                errors.append("\(url.lastPathComponent)：\(message)")
            }
        }
        model.settings.patternImages = images
        // 画布的贴图预览按`PatternImage.id`缓存解码结果；导入会往库目录写新文件，清一次缓存
        // 才能保证「同一个id换了一张图」也跟着变（第4条「参数一变即重绘」的同款要求）。
        OverlayPatternPreview.invalidateCache()
        importError = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }

    private func requestRemoveSelectedImage() {
        guard let id = selectedImageID, let image = model.settings.patternImages.first(where: { $0.id == id }) else { return }
        if PatternLibraryEditor.shapesReferencing(id, in: model.settings.shapeOverlays).isEmpty {
            removeImage(image)
        } else {
            pendingRemoval = image
        }
    }

    private func removeImage(_ image: PatternImage) {
        var images = model.settings.patternImages
        var overlays = model.settings.shapeOverlays
        // 与「删叠加位」同一条删除路径（第6条）：`remove`内部逐位调`OverlaySlotEditor.removeSlot`，
        // `.fixed(ids)`里的死引用也一并清掉；返回被摘掉的叠加位id用来清当前选中项。
        let removedSlotIDs = PatternLibraryEditor.remove(imageID: image.id, images: &images, overlays: &overlays)
        model.settings.patternImages = images
        model.settings.shapeOverlays = overlays
        // 顺手把落盘的PNG也删掉，不然图像库目录只增不减（方案§2.1「图像原文件拷进App Support」）
        try? FileManager.default.removeItem(at: PatternImageLibrary.fileURL(for: image.id))
        OverlayPatternPreview.invalidateCache()
        if selectedImageID == image.id { selectedImageID = nil }
        if let id = selectedSlotID, removedSlotIDs.contains(id) { selectedSlotID = nil }
    }

    // MARK: 气球类型 + 逐类型叠加位列表

    private var shapeListSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("气球类型")).font(.headline)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(BalloonShape.allCases, id: \.self) { shape in
                    shapeRow(shape)
                }
            }
            SectionResetButton(model: model) { d, s in s.shapeOverlays = d.shapeOverlays }
        }
    }

    private func configBinding(for shape: BalloonShape) -> Binding<ShapeOverlayConfig> {
        Binding(
            get: { model.settings.shapeOverlays[shape.rawValue] ?? ShapeOverlayConfig() },
            set: { model.settings.shapeOverlays[shape.rawValue] = $0 })
    }

    @ViewBuilder
    private func shapeRow(_ shape: BalloonShape) -> some View {
        let config = configBinding(for: shape)
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Toggle("", isOn: config.enabled).labelsHidden()
                Button {
                    selectedShape = shape
                    selectedSlotID = nil
                } label: {
                    Text(shape.displayName).fontWeight(selectedShape == shape ? .semibold : .regular)
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                Spacer()
                Text("\(config.wrappedValue.slots.count)" + L("个叠加位"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 2).padding(.horizontal, 4)
            .background(selectedShape == shape ? Color.accentColor.opacity(0.12) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 4))

            if selectedShape == shape {
                selectionPicker(config: config)
                    .padding(.leading, 20)
                // **按值遍历、绑定按id现查**（第5条崩溃的第二道修法）：
                // 原来是`ForEach(config.slots) { $slot in ... }`——绑定集合版的`ForEach`，
                // 它给出的元素绑定按**下标**读数组，删掉一位之后任何一次再读都可能越界。
                // 换成按值遍历（`Identifiable`按id认身份）加`slotBinding(shape:id:)`，
                // 后者查不到就返回nil，删除中间项也不会串到别人那一位。
                ForEach(config.wrappedValue.slots) { slot in
                    if let bound = slotBinding(shape: shape, id: slot.id) {
                        slotRow(config: config, slot: bound)
                            .padding(.leading, 20)
                    }
                }
                HStack {
                    Button(L("添加叠加位")) { addSlot(config: config) }
                        .disabled(model.settings.patternImages.isEmpty)
                    Spacer()
                }
                .padding(.leading, 20)
            }
        }
    }

    private enum SelectionMode: Hashable { case all, randomOne, randomSubset, fixed }

    private func selectionMode(_ s: OverlaySelection) -> SelectionMode {
        switch s {
        case .all: return .all
        case .randomOne: return .randomOne
        case .randomSubset: return .randomSubset
        case .fixed: return .fixed
        }
    }

    private func makeSelection(_ mode: SelectionMode, previous: OverlaySelection, slotCount: Int) -> OverlaySelection {
        switch mode {
        case .all: return .all
        case .randomOne: return .randomOne
        case .randomSubset:
            if case .randomSubset = previous { return previous }
            return .randomSubset(lower: Swift.min(1, slotCount), upper: Swift.max(1, slotCount))
        case .fixed:
            if case .fixed = previous { return previous }
            return .fixed([])
        }
    }

    @ViewBuilder
    private func selectionPicker(config: Binding<ShapeOverlayConfig>) -> some View {
        Picker(L("生成时"), selection: Binding(
            get: { selectionMode(config.wrappedValue.selection) },
            set: { mode in
                config.wrappedValue.selection = makeSelection(mode, previous: config.wrappedValue.selection,
                                                               slotCount: config.wrappedValue.slots.count)
            })) {
            Text(L("全部叠加")).tag(SelectionMode.all)
            Text(L("随机一个")).tag(SelectionMode.randomOne)
            Text(L("随机若干")).tag(SelectionMode.randomSubset)
            Text(L("指定")).tag(SelectionMode.fixed)
        }
        .pickerStyle(.segmented)
        if case let .randomSubset(lower, upper) = config.wrappedValue.selection {
            HStack {
                Text(L("数量范围")).font(.caption)
                Stepper(value: Binding(
                    get: { lower },
                    set: { config.wrappedValue.selection = .randomSubset(lower: $0, upper: Swift.max($0, upper)) }),
                    in: 0...Swift.max(config.wrappedValue.slots.count, 1)) { Text("\(lower)") }
                Text("–")
                Stepper(value: Binding(
                    get: { upper },
                    set: { config.wrappedValue.selection = .randomSubset(lower: Swift.min(lower, $0), upper: $0) }),
                    in: 0...Swift.max(config.wrappedValue.slots.count, 1)) { Text("\(upper)") }
            }
        }
    }

    private func addSlot(config: Binding<ShapeOverlayConfig>) {
        let image = model.settings.patternImages.first { $0.id == selectedImageID } ?? model.settings.patternImages.first
        guard let image else { return }
        var c = config.wrappedValue
        OverlaySlotEditor.addSlot(&c, imageID: image.id, name: image.name)
        config.wrappedValue = c
        selectedSlotID = c.slots.last?.id
    }

    /// 内部可见（不是`private`）：离屏布局测试要单独量它的宽度（第2条，与图像库行同一条判据）。
    @ViewBuilder
    func slotRow(config: Binding<ShapeOverlayConfig>, slot: Binding<OverlaySlot>) -> some View {
        HStack(spacing: 6) {
            if case .fixed = config.wrappedValue.selection {
                Toggle("", isOn: Binding(
                    get: {
                        if case let .fixed(ids) = config.wrappedValue.selection { return ids.contains(slot.wrappedValue.id) }
                        return false
                    },
                    set: { on in
                        guard case var .fixed(ids) = config.wrappedValue.selection else { return }
                        if on { if !ids.contains(slot.wrappedValue.id) { ids.append(slot.wrappedValue.id) } }
                        else { ids.removeAll { $0 == slot.wrappedValue.id } }
                        config.wrappedValue.selection = .fixed(ids)
                    })).labelsHidden()
            }
            // 单行截断加宽度上限：叠加位的名称是用户自己起的、长度不限，
            // 不截断的话它的理想宽度直接把左栏顶开（与图像库行同一个坑，第2条）
            Text(slot.wrappedValue.name.isEmpty ? L("图案") : slot.wrappedValue.name)
                .fontWeight(selectedSlotID == slot.wrappedValue.id ? .semibold : .regular)
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: PatternSettingsLayout.slotRowNameMaxWidth, alignment: .leading)
            Spacer(minLength: 0)
            // 三个按钮的动作都走`OverlaySlotRowAction`：那里先取id再动数组，
            // 写回之后一次都不再读元素绑定（第5条的崩溃点），测试走的是同一条路径。
            Button {
                OverlaySlotRowAction.move(config: config, slot: slot, up: true)
            } label: { Image(systemName: "chevron.up") }.buttonStyle(.plain)
            Button {
                OverlaySlotRowAction.move(config: config, slot: slot, up: false)
            } label: { Image(systemName: "chevron.down") }.buttonStyle(.plain)
            Button {
                OverlaySlotRowAction.delete(config: config, slot: slot, selection: $selectedSlotID)
            } label: { Image(systemName: "trash") }.buttonStyle(.plain)
        }
        .padding(.vertical, 2).padding(.horizontal, 4)
        .background(selectedSlotID == slot.wrappedValue.id ? Color.accentColor.opacity(0.15) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
        .onTapGesture { selectedSlotID = slot.wrappedValue.id }
        // 与图像库行同一条口径：理想宽度钉死，行宽不随名称长度变（第2条）
        .frame(minWidth: 0,
               idealWidth: PatternSettingsLayout.slotRowMaxWidth,
               maxWidth: PatternSettingsLayout.slotRowMaxWidth,
               alignment: .leading)
    }

    // MARK: 右栏：可视化拖拽画布 + 属性面板

    /// **整栏套一层`ScrollView`**（第16条第1、2项同一类问题在右栏的版本，实测确认）：
    /// 最初按`VStack`直接摆标题＋画布（`GeometryReader`包着，天然贪婪、没有上限）＋属性表，
    /// 窗口矮到620×600（最小宽度、常见高度）时标题整段消失不见——不是截断一行，是完全没画出来。
    /// 逐档试高度（620×600不见、620×900能看见）证明这是「总高度不够时`VStack`把最不贪婪的
    /// 标题块压没了」，不是`Picker`展开触发的瞬时重算（那是最初的怀疑，按现在这版实测结果
    /// 应当撤回，但仍然按`rightTitleMinHeight`给标题留一个最小高度兜底，双保险）。
    /// 与`leftColumn`同一个解法：整栏包`ScrollView`，装不下就滚，不再让`VStack`去猜「该压缩谁」。
    private var rightColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("可视化配置")).font(.headline)
                    Text(L("位置按标准充气状态配置；气球充放气与受力变形时，图案随球皮一起拉伸。"))
                        .font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(minHeight: PatternSettingsLayout.rightTitleMinHeight, alignment: .topLeading)
                .padding(.horizontal)

                // 「预览颜色」（第16条第7项）：原来画布上没法选颜色看实际渲染效果，
                // 真管线预览接上之后这里才有意义——2D近似不区分气球本体颜色。
                Picker(L("预览颜色"), selection: Binding(
                    get: { previewColorName },
                    set: {
                        previewCustomColor = nil
                        previewColorName = $0
                    })) {
                    ForEach(model.settings.colors) { preset in
                        Text(preset.name).tag(Optional(preset.name))
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: PatternSettingsLayout.rightColumnMinWidth, alignment: .leading)
                .padding(.horizontal)

                let currentPreviewColor = Self.previewColor(custom: previewCustomColor,
                                                            name: previewColorName,
                                                            presets: model.settings.colors)
                HStack(spacing: 8) {
                    Button {
                        let current = NSColor(srgbRed: currentPreviewColor.red,
                                              green: currentPreviewColor.green,
                                              blue: currentPreviewColor.blue,
                                              alpha: currentPreviewColor.alpha)
                        ColorPickerBridge.shared.pick(current: current) { color in
                            guard let rgb = color.usingColorSpace(.sRGB) else { return }
                            previewCustomColor = BalloonColor(key: "preview-custom",
                                                              red: Double(rgb.redComponent),
                                                              green: Double(rgb.greenComponent),
                                                              blue: Double(rgb.blueComponent),
                                                              alpha: Double(rgb.alphaComponent))
                            previewColorName = nil
                        }
                    } label: {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(.sRGB, red: currentPreviewColor.red, green: currentPreviewColor.green,
                                        blue: currentPreviewColor.blue, opacity: 1))
                            .frame(width: 48, height: 18)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.4)))
                    }
                    .buttonStyle(.plain)
                    Text(L("自定义预览颜色"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal)

                GeometryReader { proxy in
                    OverlayCanvasRepresentable(
                        asset: model.meshAssets[selectedShape.rawValue],
                        slots: configBinding(for: selectedShape).wrappedValue.slots,
                        // 第4条：画布要真的把图画出来，所以图像库与颜色预设都得交给它
                        images: model.settings.patternImages,
                        colorPresets: model.settings.colors,
                        selectedSlotID: selectedSlotID,
                        // 第4、7项：真管线离屏渲染结果，非nil时画布背景整张换成这张图
                        realPreviewImage: previewImage,
                        onSelect: { selectedSlotID = $0 },
                        onDelete: { id in
                            let binding = configBinding(for: selectedShape)
                            var c = binding.wrappedValue
                            OverlaySlotEditor.removeSlot(&c, id: id)
                            binding.wrappedValue = c
                            syncSelection()
                        },
                        onReorder: { id, front in
                            let binding = configBinding(for: selectedShape)
                            var c = binding.wrappedValue
                            if front { OverlaySlotEditor.moveToFront(&c, id: id) } else { OverlaySlotEditor.moveToBack(&c, id: id) }
                            binding.wrappedValue = c
                        })
                        .onAppear { canvasSize = proxy.size }
                        .onChange(of: proxy.size) { _, newSize in canvasSize = newSize }
                }
                    // 给上限（`canvasMaxSide`）而不是任其无限贪婪：`GeometryReader`默认会占满
                    // 父容器让给它的全部空间，与标题、属性表这些「按内容定高」的兄弟节点竞争时
                    // 正是这个无上限的贪婪把它们的可用高度挤没了（本条注释顶部那次实测）。
                    .frame(minWidth: PatternSettingsLayout.canvasMinSide,
                           minHeight: PatternSettingsLayout.canvasMinSide,
                           maxHeight: PatternSettingsLayout.canvasMaxSide)
                    .border(Color.secondary.opacity(0.3))
                    .padding(.horizontal)

                // 第16条第5项：属性面板持续显示，不再随选中状态隐藏／出现——`syncSelection()`
                // 保证只要这一形状还有叠加位，`selectedSlotID`就总有值，这个分支绝大多数时候
                // 走的是`slotPropertyPanel`；真的一位都没有时才落到占位提示，两个分支给同一个
                // 最小高度，切换时不会有明显的「面板忽然变矮」。
                // **不再单独包一层`ScrollView`**：那是矮到装不下时的另一个「局部滚动」方案，
                // 与整栏滚动叠在一起会有两层同向滚动区域抢事件的问题；交给整栏的`ScrollView`
                // 统一处理，装不下就滚整栏，行为更好预测。
                Group {
                    if let id = selectedSlotID, let binding = slotBinding(shape: selectedShape, id: id) {
                        slotPropertyPanel(binding)
                    } else {
                        Text(L("在画布上选中一个叠加位以编辑属性。"))
                            .font(.callout).foregroundStyle(.secondary).padding(.horizontal)
                    }
                }
                .frame(minHeight: PatternSettingsLayout.propertyPanelMinHeight, alignment: .top)
            }
            .padding(.bottom, 12)
        }
    }

    private func slotBinding(shape: BalloonShape, id: UUID) -> Binding<OverlaySlot>? {
        guard model.settings.shapeOverlays[shape.rawValue]?.slots.contains(where: { $0.id == id }) == true else { return nil }
        return Binding(
            get: { model.settings.shapeOverlays[shape.rawValue]?.slots.first { $0.id == id } ?? OverlaySlot(name: "", imageID: UUID()) },
            set: { newValue in
                guard var config = model.settings.shapeOverlays[shape.rawValue],
                      let idx = config.slots.firstIndex(where: { $0.id == id }) else { return }
                config.slots[idx] = newValue
                model.settings.shapeOverlays[shape.rawValue] = config
            })
    }

    /// 内部可见（不是`private`）：离屏布局测试要把它单独塞进`NSHostingView`量宽度，
    /// 这是第3条「属性表在给定宽度内排得下」的唯一可验证判据（排版观感仍要需求方在场看）。
    func slotPropertyPanel(_ slot: Binding<OverlaySlot>) -> some View {
        Form {
            Section {
                TextField(L("名称"), text: slot.name)
                Picker(L("图像"), selection: slot.imageID) {
                    ForEach(model.settings.patternImages) { image in
                        Text(image.name).tag(image.id)
                    }
                }
                // 窄栏口径（第3条）：U/V两个输入框并排，默认96点宽在300点的右栏里必然溢出
                HStack {
                    ValidatedDoubleField(title: L("位置") + " U", value: slot.anchorU, range: 0...1,
                                         fieldWidth: PatternSettingsLayout.formFieldWidth)
                    ValidatedDoubleField(title: "V", value: slot.anchorV, range: 0...1,
                                         fieldWidth: PatternSettingsLayout.formFieldWidth)
                }
                SliderWithField(title: L("大小"), value: slot.halfWidth, range: 0.01...1,
                                titleWidth: PatternSettingsLayout.formTitleWidth,
                                fieldWidth: PatternSettingsLayout.formFieldWidth)
                SliderWithField(title: L("旋转"), value: slot.rotationDegrees, range: -180...180, suffix: "°",
                                titleWidth: PatternSettingsLayout.formTitleWidth,
                                fieldWidth: PatternSettingsLayout.formFieldWidth)
                SliderWithField(title: L("不透明度"), value: slot.opacity, range: 0...1,
                                titleWidth: PatternSettingsLayout.formTitleWidth,
                                fieldWidth: PatternSettingsLayout.formFieldWidth)
                Picker(L("着色"), selection: slot.tintMode) {
                    Text(L("原色")).tag(OverlayTintMode.original)
                    Text(L("乘色")).tag(OverlayTintMode.multiply)
                    Text(L("蒙版")).tag(OverlayTintMode.stencil)
                }
                tintSourceEditor(slot.tint)
                Toggle(L("启用"), isOn: slot.enabled)
            }
        }
        .formStyle(.grouped)
        // 理想宽度钉在右栏最小宽度以内（第3条）：不钉的话`Form`会把内部控件的理想宽度
        // 往外报，`HSplitView`跟着把右栏推宽，画布再次被拉变形。
        .frame(maxWidth: PatternSettingsLayout.rightColumnMinWidth)
    }

    private func tintKind(_ t: OverlayTintSource) -> TintKind {
        switch t {
        case .fixed: return .fixed
        case .randomList: return .randomList
        case .followBalloon: return .followBalloon
        }
    }

    private func makeTint(_ kind: TintKind, previous: OverlayTintSource) -> OverlayTintSource {
        switch kind {
        case .fixed:
            if case .fixed = previous { return previous }
            return .fixed(.white)
        case .randomList:
            if case .randomList = previous { return previous }
            return .randomList([])
        case .followBalloon:
            if case .followBalloon = previous { return previous }
            return .followBalloon(lighten: 0.3)
        }
    }

    @ViewBuilder
    private func tintSourceEditor(_ tint: Binding<OverlayTintSource>) -> some View {
        Picker(L("颜色来源"), selection: Binding(
            get: { tintKind(tint.wrappedValue) },
            set: { kind in tint.wrappedValue = makeTint(kind, previous: tint.wrappedValue) })) {
            Text(L("固定颜色")).tag(TintKind.fixed)
            Text(L("随机颜色列表")).tag(TintKind.randomList)
            Text(L("取气球色")).tag(TintKind.followBalloon)
        }
        if case .fixed = tint.wrappedValue {
            fixedColorSwatch(tint)
        }
        if case .randomList = tint.wrappedValue {
            randomListEditor(tint)
        }
        if case let .followBalloon(lighten) = tint.wrappedValue {
            SliderWithField(title: L("掺白比例"),
                            value: Binding(get: { lighten }, set: { tint.wrappedValue = .followBalloon(lighten: $0) }),
                            range: 0...1,
                            titleWidth: PatternSettingsLayout.formTitleWidth,
                            fieldWidth: PatternSettingsLayout.formFieldWidth)
        }
    }

    @ViewBuilder
    private func fixedColorSwatch(_ tint: Binding<OverlayTintSource>) -> some View {
        if case let .fixed(rgba) = tint.wrappedValue {
            Button {
                let current = NSColor(srgbRed: rgba.red, green: rgba.green, blue: rgba.blue, alpha: 1)
                ColorPickerBridge.shared.pick(current: current) { color in
                    guard let rgb = color.usingColorSpace(.sRGB) else { return }
                    tint.wrappedValue = .fixed(OverlayRGBA(red: Double(rgb.redComponent), green: Double(rgb.greenComponent),
                                                           blue: Double(rgb.blueComponent)))
                }
            } label: {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue, opacity: 1))
                    .frame(width: 48, height: 18)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.4)))
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func randomListEditor(_ tint: Binding<OverlayTintSource>) -> some View {
        if case let .randomList(candidates) = tint.wrappedValue {
            ForEach(Array(candidates.enumerated()), id: \.offset) { idx, candidate in
                candidateRow(candidate, idx: idx, tint: tint)
            }
        }
        addCandidateMenu(tint)
    }

    @ViewBuilder
    private func candidateRow(_ candidate: OverlayTintCandidate, idx: Int, tint: Binding<OverlayTintSource>) -> some View {
        HStack {
            switch candidate {
            case let .preset(name):
                Text(name)
            case let .literal(rgba):
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue, opacity: 1))
                    .frame(width: 24, height: 14)
            }
            Spacer()
            Button {
                if case var .randomList(list) = tint.wrappedValue, idx < list.count {
                    list.remove(at: idx)
                    tint.wrappedValue = .randomList(list)
                }
            } label: { Image(systemName: "xmark.circle") }.buttonStyle(.plain)
        }
    }

    private func appendCandidate(_ candidate: OverlayTintCandidate, to tint: Binding<OverlayTintSource>) {
        guard case var .randomList(list) = tint.wrappedValue else { return }
        list.append(candidate)
        tint.wrappedValue = .randomList(list)
    }

    @ViewBuilder
    private func addCandidateMenu(_ tint: Binding<OverlayTintSource>) -> some View {
        Menu(L("添加候选颜色")) {
            ForEach(model.settings.colors) { preset in
                Button(preset.name) { appendCandidate(.preset(preset.name), to: tint) }
            }
            Button(L("自定颜色…")) {
                ColorPickerBridge.shared.pick(current: .white) { color in
                    guard let rgb = color.usingColorSpace(.sRGB) else { return }
                    appendCandidate(.literal(OverlayRGBA(red: Double(rgb.redComponent), green: Double(rgb.greenComponent),
                                                         blue: Double(rgb.blueComponent))), to: tint)
                }
            }
        }
    }
}


enum ColorNaming {
    private static let hues: [(upper: Double, name: String)] = [
        (15, "红色"), (45, "橙色"), (70, "黄色"), (150, "绿色"), (190, "青色"),
        (250, "蓝色"), (290, "紫色"), (330, "品红色"), (360, "红色")
    ]

    static func name(hue: Double, brightness: Double) -> String {
        let degrees = min(max(hue, 0), 1) * 360
        let hueName = L(hues.first { degrees <= $0.upper }?.name ?? "灰色")
        let level: String
        switch brightness {
        case ..<0.35: level = L("深")
        case ..<0.75: level = ""
        default: level = L("浅")
        }
        return level + hueName
    }
}

/// 取色器桥接：`NSColorPanel`是单例，用一个对象接住回调。
enum PowerLevel: Int, Comparable, CaseIterable, CustomStringConvertible {
    case full
    case reduced
    case idle
    case frozen
    /// 冻结且隐藏覆盖层（§1.1「frozenHidden」）：批三新增，节能模式「冻结并隐藏」落在这一档
    /// （批一二那三条锁屏/休眠/会话切换原样留在`frozen`，见本文件顶注）。
    case frozenHidden
    /// 释放所有资源（§1.1「released」）：批三接上——节能模式「释放所有资源」落在这一档，
    /// 恢复逻辑见`AppDelegate.applyReleaseLifecycleActions(level:)`。
    case released

    static func < (lhs: PowerLevel, rhs: PowerLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    var description: String {
        switch self {
        case .full: return "full"
        case .reduced: return "reduced"
        case .idle: return "idle"
        case .frozen: return "frozen"
        case .frozenHidden: return "frozenHidden"
        case .released: return "released"
        }
    }
}

/// 节能仲裁者（架构§1）：「每一帧（或每次相关事件）：level = max(每条理由此刻要求的档位)；应用level」。
/// 关键是每条理由都是对`State`求值的纯函数，不是一次性事件——状态不再成立时，
/// 它要求的档位下一次求值自然从max里消失，不需要谁去记账「解除」。
struct PowerPolicy: Equatable {
    /// 「设备发热时降低速率」，默认**关**。
    var thermalMitigationEnabled: Bool = false
    /// 「温度阈值」，摄氏度，默认85。
    ///
    /// 依据：常见桌面／笔记本 SoC 的降频区间大致落在 90 到 100 °C 附近，超过就由系统自己开始
    /// 压频率；85 留出约 5 到 15 °C 的余量，让应用**先于**系统降频把自己的负载降下来，
    /// 这才是这条设置存在的意义（等系统降频了再降，画面已经先卡过一轮了）。
    /// 具体机型差异很大，所以做成用户可改（界面范围 40 到 110），不写死。
    var thermalThresholdCelsius: Double = 85
    /// **回退档**：读不到温度时沿用的`ProcessInfo.thermalState`起始档，
    /// `.serious`或`.critical`，默认`.serious`（与2026-09-18变更之前一致）。
    var thermalStartLevel: ProcessInfo.ThermalState = .serious
    /// 「持续多久才生效」，秒，默认30（避免一次短暂的编译把它触发）。
    var thermalPersistenceSeconds: Double = 30
    /// 温度口径的释放迟滞，摄氏度，默认2。只作用于已经进入降速后的释放门限。
    var thermalReleaseHysteresisCelsius: Double = 2

    init(thermalMitigationEnabled: Bool = false, thermalThresholdCelsius: Double = 85,
         thermalStartLevel: ProcessInfo.ThermalState = .serious,
         thermalPersistenceSeconds: Double = 30,
         thermalReleaseHysteresisCelsius: Double = 2) {
        self.thermalMitigationEnabled = thermalMitigationEnabled
        self.thermalThresholdCelsius = thermalThresholdCelsius
        self.thermalStartLevel = thermalStartLevel
        self.thermalPersistenceSeconds = thermalPersistenceSeconds
        self.thermalReleaseHysteresisCelsius = thermalReleaseHysteresisCelsius
    }
}

/// 热压力的「烫了没有」判定加「持续够久了没有」计时（§4，新增待办二，需求方2026-09-18变更）。
///
/// 判据有两套，按「这台机器读不读得到温度」二选一，每次`observe`现判：
/// 1. **温度口径（首选）**：`temperatureSource`给出摄氏度，与`policy.thermalThresholdCelsius`比。
///    这是需求方2026-09-18明确要的那套。
/// 2. **档位口径（回退）**：温度源为 nil 或读不到（无传感器、私有接口失效，见`TemperatureSource`
///    顶注）时，沿用变更之前的`ProcessInfo.thermalState`档位判据（`policy.thermalStartLevel`）。
///
/// 这个类型自己不碰`ProcessInfo`：传入的`state`可以是真实值也可以是测试构造的假值，
/// 温度也从注入的`TemperatureSource`来（单测注`FixedTemperatureSource`），
/// 因此整条判据可以离屏单测（`Tests/BalloonSpaceTests/ThermalPressureMonitorTests.swift`）。
///
/// 不再是`Equatable`：持有的`TemperatureSource`是协议存在值，合成不了`==`，而且全仓没有人比较过它。
final class ColorPickerBridge: NSObject {
    static let shared = ColorPickerBridge()
    private var handler: ((NSColor) -> Void)?

    /// `current`是打开时要回填的当前颜色（需求方2026-09-16：不传的话取色器停在上一次的颜色上，没法微调）。
    func pick(current: NSColor?, _ handler: @escaping (NSColor) -> Void) {
        self.handler = handler
        let panel = NSColorPanel.shared
        panel.showsAlpha = true
        // 先断开回调再回填，否则回填本身会立刻触发一次changed、把当前颜色又写回去（无害但多余）
        panel.setTarget(nil)
        panel.setAction(nil)
        if let current { panel.color = current }
        panel.setTarget(self)
        panel.setAction(#selector(changed(_:)))
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func changed(_ sender: NSColorPanel) { handler?(sender.color) }
}

extension SettingsModel {
    /// 「移除所有气球」按钮（设置界面发通知，由App转成命令，避免界面直接持有世界）。
    static let removeAllBalloons = Notification.Name("BalloonSpaceRemoveAllBalloons")
}

extension BalloonShape {
    var displayName: String {
        switch self {
        case .round: return L("圆形")
        case .heart: return L("心形")
        case .bunny: return L("兔子")
        case .donut: return L("甜甜圈")
        case .treble: return L("高音谱号")
        case .notes: return L("音符")
        case .rabbitCookie: return L("兔子饼干")
        }
    }
}

enum ApplicationEnergyTargets {
    static func normalized(_ identifiers: [String], ownBundleIdentifier: String) -> [String] {
        var seen = Set<String>()
        return identifiers.compactMap {
            let identifier = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !identifier.isEmpty, identifier != ownBundleIdentifier,
                  seen.insert(identifier).inserted else { return nil }
            return identifier
        }
    }

    enum SelectionError: Error, Equatable {
        case notAnApplication, missingIdentifier, ownApplication
    }

    static func identifier(forApplicationAt url: URL, ownBundleIdentifier: String) -> Result<String, SelectionError> {
        guard url.isFileURL, url.pathExtension.lowercased() == "app" else { return .failure(.notAnApplication) }
        guard let bundle = Bundle(url: url),
              bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL",
              let raw = bundle.bundleIdentifier else { return .failure(.missingIdentifier) }
        let identifier = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty else { return .failure(.missingIdentifier) }
        guard identifier != ownBundleIdentifier else { return .failure(.ownApplication) }
        return .success(identifier)
    }
}
enum World2BackendCandidate {
    static let legacyWorld1LaunchArgument = "--legacy-world1-backend"
}
