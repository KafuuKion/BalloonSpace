import SwiftUI
import AppKit
import BalloonCore


// MARK: - 图案配置（图案批次5，方案`docs/pattern-overlay-design.md`§6）

struct PatternImageHistory {
    struct Target: Hashable {
        let shape: BalloonShape
        let slotID: UUID
    }

    private struct Change {
        let previous: UUID
        let replacement: UUID
    }

    private struct Actions {
        var undo: [Change] = []
        var redo: [Change] = []
    }

    private var actions: [Target: Actions] = [:]

    mutating func record(_ target: Target, from previous: UUID, to replacement: UUID) {
        actions[target, default: Actions()].undo.append(Change(previous: previous, replacement: replacement))
        actions[target]?.redo.removeAll()
    }

    func canReplay(_ target: Target, undoing: Bool, in settings: AppSettings) -> Bool {
        guard let history = actions[target],
              let change = undoing ? history.undo.last : history.redo.last else { return false }
        let expected = undoing ? change.replacement : change.previous
        let destination = undoing ? change.previous : change.replacement
        return settings.shapeOverlays[target.shape.rawValue]?.slots.first { $0.id == target.slotID }?.imageID == expected
            && settings.patternImages.contains { $0.id == destination }
    }

    mutating func replay(_ target: Target, undoing: Bool, model: SettingsModel) {
        let current = model.settings
        guard canReplay(target, undoing: undoing, in: current), var history = actions[target],
              let change = undoing ? history.undo.last : history.redo.last,
              var config = current.shapeOverlays[target.shape.rawValue],
              let index = config.slots.firstIndex(where: { $0.id == target.slotID }) else { return }
        config.slots[index].imageID = undoing ? change.previous : change.replacement
        model.settings.shapeOverlays[target.shape.rawValue] = config
        guard model.settings.shapeOverlays[target.shape.rawValue] == config else { return }
        if undoing {
            history.undo.removeLast()
            history.redo.append(change)
        } else {
            history.redo.removeLast()
            history.undo.append(change)
        }
        actions[target] = history
    }
}

/// 「图案配置」页签的宽度口径（需求方2026-09-18实测第2、3条：左右两栏都被内容撑开）。
///
/// **写成常量而不是散在各处的字面量**，是因为这一条要能被离屏布局测试直接量：
/// 测试把行视图与属性表塞进`NSHostingView`量`fittingSize`，与这里的上限比。
/// 散成字面量的话测试只能抄一份魔数，改了一处忘了另一处就没人发现。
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
    var imageMissing = false
    let rename: (String) -> String

    var body: some View {
        HStack(spacing: 6) {
            thumbnail.frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                SettingsNameField(name: image.name, apply: rename)
                    .lineLimit(1)
                    .frame(maxWidth: 200)
                Text(imageMissing ? L("图像未加载，可重新导入原图") : summary)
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
        if let bytes = PatternImageLibrary.data(for: image.id), let ns = NSImage(data: bytes) {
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
    @State private var confirmingImageLibraryReset = false
    @State private var imageHistory = PatternImageHistory()
    /// 「预览颜色」（第16条第7项：原来画布上没法选气球颜色看实际渲染效果）。
    /// 默认取「颜色配置」第一个预设；找不到时`requestPreviewRender()`退回`BalloonColor.ice`。
    @State private var previewColorID: UUID?
    /// 仅作用于当前预览，不写回「颜色配置」里的用户预设。
    @State private var previewCustomColor: BalloonColor?
    /// 保留最近两个形状的 Metal 图，切回相同输入时可以立即显示。
    @State private var missingImages: Set<UUID> = []
    @State private var previews: [RenderedPreview] = []
    @State private var previewActivity: PreviewActivity?

    private struct PreviewActivity {
        enum Phase: Equatable { case waiting, rendering, failed }
        let id = UUID()
        let request: PatternRenderPreview.Request
        var phase: Phase
    }

    private struct RenderedPreview {
        let request: PatternRenderPreview.Request
        let image: CGImage
    }
    /// 画布当前的实际尺寸（由`rightColumn`里的`GeometryReader`回填）：渲染纹理要按同一尺寸开，
    /// 与`OverlayCanvasGeometry`用的是同一份`viewSize`，画面与点选命中的相机参数才对得上。
    @State private var canvasSize: CGSize = CGSize(width: PatternSettingsLayout.canvasMinSide,
                                                    height: PatternSettingsLayout.canvasMinSide)

    private enum TintKind: Hashable { case fixed, randomList, followBalloon }

    var body: some View {
        let request = previewRequest
        let image = previews.first { $0.request == request }?.image
        let phase = image == nil && previewActivity?.request == request ? previewActivity?.phase : nil
        Form {
            Section {
                Text(L("图案与「颜色配置」里的材质、花纹互不冲突，可自由组合：材质决定球皮的光泽，花纹决定球皮里的体色分布，图案是印在球皮外面的图像。位置按每类气球配置，与颜色无关。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Picker(L("气球类型"), selection: $selectedShape) {
                    ForEach(model.configurableShapes, id: \.self) { shape in
                        Text(model.configurableShapeName(shape)).tag(shape)
                    }
                }

                HStack(spacing: 8) {
                    Text(L("预览颜色"))
                    Spacer()
                    Picker(L("预览颜色"), selection: Binding<UUID?>(
                        get: {
                            guard previewCustomColor == nil else { return nil }
                            return Self.previewPreset(id: previewColorID, presets: model.settings.colors)?.id
                        },
                        set: { id in
                            guard let id else { return }
                            previewCustomColor = nil
                            previewColorID = id
                        })) {
                        if previewCustomColor != nil {
                            Text(L("自定义预览颜色")).tag(Optional<UUID>.none)
                        }
                        ForEach(model.settings.colors) { preset in
                            Text(Self.previewPresetLabel(preset, presets: model.settings.colors)).tag(Optional(preset.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(maxWidth: 180)

                    let currentPreviewColor = Self.previewColor(custom: previewCustomColor,
                                                                presetID: previewColorID,
                                                                presets: model.settings.colors)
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
                            previewColorID = nil
                        }
                    } label: {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(.sRGB, red: currentPreviewColor.red, green: currentPreviewColor.green,
                                        blue: currentPreviewColor.blue, opacity: 1))
                            .frame(width: 28, height: 18)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.4)))
                    }
                    .buttonStyle(.plain)
                    .help(L("自定义预览颜色"))
                }

                patternCanvasPreview(previewImage: image, previewPhase: phase)

                if let id = selectedSlotID, let binding = slotBinding(shape: selectedShape, id: id) {
                    slotInlineProperties(binding)
                } else {
                    Text(L("在画布上选中一个叠加位以编辑属性。"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text(L("可视化配置"))
            }

            Section {
                ForEach(model.configurableShapes, id: \.self) { shape in
                    shapeRow(shape)
                }
            } header: {
                SettingsSectionHeader(title: L("气球类型"), model: model) { d, s in
                    s.shapeOverlays = d.shapeOverlays
                }
            }

            Section {
                if model.settings.patternImages.isEmpty {
                    Text(L("无图案"))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(model.settings.patternImages) { image in
                        imageRow(image)
                            .padding(.vertical, 2).padding(.horizontal, 4)
                            .background(selectedImageID == image.id ? Color.accentColor.opacity(0.18) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                            .onTapGesture { selectedImageID = image.id }
                    }
                }
                if let importError {
                    Text(importError).font(.caption).foregroundStyle(.red)
                }
            } header: {
                HStack(spacing: 8) {
                    Text(L("图像库"))
                    Spacer()
                    Button(L("导入图像…")) { importImage() }
                        .controlSize(.small)
                    Button(L("移除")) { requestRemoveSelectedImage() }
                        .controlSize(.small)
                        .disabled(selectedImageID == nil)
                    Button(L("恢复默认")) { resetImageLibrary() }
                        .controlSize(.small)
                }
            }
            .alert(L("恢复默认值"), isPresented: $confirmingImageLibraryReset) {
                Button(L("恢复默认值"), role: .destructive) { resetImageLibrary(confirmed: true) }
                Button(L("取消"), role: .cancel) {}
            } message: {
                Text(L("恢复图像库默认值也会移除引用这些图像的叠加位。"))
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

            Section {
                RenderingSettingsSlider(title: L("弧面映射强度"), model: model, key: \.patternCurvature)
                RenderingSettingsSlider(title: L("墨的遮盖力"), model: model, key: \.overlayInkCoverage)
                RenderingSettingsSlider(title: L("随拉伸淡出"), model: model, key: \.overlayStretchFade)
                ValidatedIntField(title: L("最多叠几层"), value: $model.settings.maxOverlayLayers, range: 1...4,
                                  suffix: L("层"))
            } header: {
                SettingsSectionHeader(title: L("全局参数"), model: model) { d, s in
                    s.patternCurvature = d.patternCurvature
                    s.overlayInkCoverage = d.overlayInkCoverage
                    s.overlayStretchFade = d.overlayStretchFade
                    s.maxOverlayLayers = d.maxOverlayLayers
                }
            }
        }
        .formStyle(.grouped)
        // 「气球配置」页签的「图案…」按钮跳转过来时选中对应形状
        .onChange(of: model.patternJumpShape) { _, shape in
            guard let shape else { return }
            selectedShape = shape
            syncSelection()
            model.patternJumpShape = nil
        }
        .onChange(of: selectedShape) { _, _ in syncSelection() }
        .onChange(of: model.settings.shapeOverlays) { _, _ in syncSelection() }
        .onChange(of: model.settings.patternImages) { _, _ in updateMissingImages() }
        .onChange(of: request, initial: true) { _, request in
            requestPreviewRender(request)
        }
        .task(id: previewActivity?.id) {
            guard let activity = previewActivity, activity.phase == .waiting else { return }
            do { try await Task.sleep(for: .milliseconds(250)) }
            catch { return }
            guard !Task.isCancelled, previewActivity?.id == activity.id,
                  previewActivity?.phase == .waiting else { return }
            previewActivity?.phase = .rendering
        }
        .onAppear {
            if let shape = model.patternJumpShape {
                selectedShape = shape
                model.patternJumpShape = nil
            }
            updateMissingImages()
            syncSelection()
        }
    }

    @ViewBuilder
    private func patternCanvasPreview(previewImage: CGImage?, previewPhase: PreviewActivity.Phase?) -> some View {
        GeometryReader { proxy in
            OverlayCanvasRepresentable(
                asset: model.meshAssets[selectedShape.rawValue],
                slots: configBinding(for: selectedShape).wrappedValue.slots,
                images: model.settings.patternImages,
                colorPresets: model.settings.colors,
                selectedSlotID: selectedSlotID,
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
        .frame(maxWidth: .infinity)
        .frame(height: 280)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
        .overlay(alignment: .topLeading) {
            if let previewPhase, previewPhase != .waiting {
                HStack(spacing: 6) {
                    if previewPhase == .rendering {
                        ProgressView().controlSize(.small).accessibilityHidden(true)
                    }
                    Text(L(previewPhase == .rendering ? "正在生成图案预览…" : "图案预览暂不可用"))
                }
                .font(.caption)
                .padding(6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                .padding(8)
                .allowsHitTesting(false)
            }
        }
        if previewPhase == .failed {
            Button(L("重试图案预览")) { requestPreviewRender(previewRequest) }
                .controlSize(.small)
        }
    }

    @ViewBuilder
    private func slotInlineProperties(_ slot: Binding<OverlaySlot>) -> some View {
        Divider()
        TextField(L("名称"), text: slot.name)
        Picker(L("图像"), selection: slot.imageID) {
            ForEach(model.settings.patternImages) { image in
                Text(image.name).tag(image.id)
            }
        }
        if let selectedSlotID {
            let target = PatternImageHistory.Target(shape: selectedShape, slotID: selectedSlotID)
            let canUndo = imageHistory.canReplay(target, undoing: true, in: model.settings)
            let canRedo = imageHistory.canReplay(target, undoing: false, in: model.settings)
            if canUndo || canRedo {
                HStack {
                    Button(L("撤销换图")) { imageHistory.replay(target, undoing: true, model: model) }
                        .disabled(!canUndo)
                    Button(L("重做换图")) { imageHistory.replay(target, undoing: false, model: model) }
                        .disabled(!canRedo)
                }
                .controlSize(.small)
            }
        }
        HStack {
            ValidatedDoubleField(title: L("位置") + " U", value: slot.anchorU, range: 0...1, fieldWidth: 68)
            ValidatedDoubleField(title: "V", value: slot.anchorV, range: 0...1, fieldWidth: 68)
        }
        SliderWithField(title: L("大小"), value: slot.halfWidth, range: 0.01...1)
        SliderWithField(title: L("旋转"), value: slot.rotationDegrees, range: -180...180, suffix: "°")
        SliderWithField(title: L("不透明度"), value: slot.opacity, range: 0...1)
        Picker(L("着色"), selection: slot.tintMode) {
            Text(L("原色")).tag(OverlayTintMode.original)
            Text(L("乘色")).tag(OverlayTintMode.multiply)
            Text(L("蒙版")).tag(OverlayTintMode.stencil)
        }
        tintSourceEditor(slot.tint)
        SettingsSwitchRow(title: L("启用"), isOn: slot.enabled)
    }

    /// 保证「已叠加」有内容时属性面板总有东西可显示（第16条第5项：属性面板持续显示，
    /// 不再隐藏／出现）：当前选中项若不在这一形状的叠加位里（刚切换了形状、或选中的那位被删了），
    /// 补选第一个叠加位；这一形状压根没有叠加位时才留空（属性面板此时显示既有的占位提示）。
    private func syncSelection() {
        let slots = model.settings.shapeOverlays[selectedShape.rawValue]?.slots ?? []
        if let id = selectedSlotID, slots.contains(where: { $0.id == id }) { return }
        selectedSlotID = slots.first?.id
    }

    private var previewRequest: PatternRenderPreview.Request? {
        guard let asset = model.meshAssets[selectedShape.rawValue] else { return nil }
        let settings = model.renderingSettings
        let presets = settings.colors
        let color = Self.previewColor(custom: previewCustomColor, presetID: previewColorID, presets: presets)
        return PatternRenderPreview.Request(
            shape: selectedShape, asset: asset, color: color,
            config: settings.shapeOverlays[selectedShape.rawValue] ?? ShapeOverlayConfig(),
            images: settings.patternImages.filter { !missingImages.contains($0.id) },
            colorPresets: presets, viewSize: canvasSize,
            overlaySettings: PatternOverlayRenderSettings(curvature: Float(settings.patternCurvature),
                                                         inkCoverage: Float(settings.overlayInkCoverage),
                                                         stretchFade: Float(settings.overlayStretchFade)))
    }

    private func requestPreviewRender(_ request: PatternRenderPreview.Request?) {
        guard let request, !previews.contains(where: { $0.request == request }) else {
            previewActivity = nil
            PatternRenderPreview.shared.cancelRender()
            return
        }
        let stillRendering = previewActivity?.phase == .rendering
            && previewActivity?.request.shape == request.shape
            && previewActivity?.request.asset == request.asset
        let activity = PreviewActivity(request: request, phase: stillRendering ? .rendering : .waiting)
        previewActivity = activity
        PatternRenderPreview.shared.requestRender(request) { image in
            let activeRequest = previewRequest
            if previewActivity?.id == activity.id, activeRequest == request {
                if image == nil { previewActivity?.phase = .failed }
                else { previewActivity = nil }
            }
            guard let image, activeRequest?.shape != request.shape || activeRequest == request else { return }
            previews.removeAll { $0.request.shape == request.shape }
            previews.insert(RenderedPreview(request: request, image: image), at: 0)
            if previews.count > 2, let discard = previews.lastIndex(where: { $0.request != activeRequest }) {
                previews.remove(at: discard)
            }
        }
    }

    static func previewPreset(id: UUID?, presets: [ColorPreset]) -> ColorPreset? {
        presets.first { $0.id == id } ?? presets.first
    }

    static func previewColor(custom: BalloonColor?, presetID: UUID?, presets: [ColorPreset]) -> BalloonColor {
        custom ?? previewPreset(id: presetID, presets: presets)?.balloonColor ?? .ice
    }

    static func previewPresetLabel(_ preset: ColorPreset, presets: [ColorPreset]) -> String {
        let namesakes = presets.filter { $0.name == preset.name }
        guard namesakes.count > 1, let index = namesakes.firstIndex(where: { $0.id == preset.id }) else {
            return preset.name
        }
        return "\(preset.name) · \(ColorValueParser.format(preset)) (\(index + 1))"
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
            RenderingSettingsSlider(title: L("弧面映射强度"), model: model, key: \.patternCurvature,
                                    titleWidth: PatternSettingsLayout.formTitleWidth,
                                    fieldWidth: PatternSettingsLayout.formFieldWidth)
            RenderingSettingsSlider(title: L("墨的遮盖力"), model: model, key: \.overlayInkCoverage,
                                    titleWidth: PatternSettingsLayout.formTitleWidth,
                                    fieldWidth: PatternSettingsLayout.formFieldWidth)
            RenderingSettingsSlider(title: L("随拉伸淡出"), model: model, key: \.overlayStretchFade,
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
            Button(L("恢复默认值")) { resetImageLibrary() }
                .controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .alert(L("恢复默认值"), isPresented: $confirmingImageLibraryReset) {
                    Button(L("恢复默认值"), role: .destructive) { resetImageLibrary(confirmed: true) }
                    Button(L("取消"), role: .cancel) {}
                } message: {
                    Text(L("恢复图像库默认值也会移除引用这些图像的叠加位。"))
                }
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

    private func updateMissingImages() {
        missingImages = PatternImageLibrary.missingImageIDs(in: model.settings.patternImages)
    }

    private func imageRow(_ image: PatternImage) -> some View {
        PatternImageLibraryRow(
            image: image,
            referenceCount: PatternLibraryEditor.shapesReferencing(image.id, in: model.settings.shapeOverlays).count,
            imageMissing: missingImages.contains(image.id),
            rename: { newValue in
                if !newValue.isEmpty {
                    var images = model.settings.patternImages
                    PatternLibraryEditor.rename(&images, id: image.id, to: newValue)
                    model.settings.patternImages = images
                }
                return model.settings.patternImages.first(where: { $0.id == image.id })?.name ?? image.name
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
        var importedIDs: [UUID] = []
        for url in panel.urls {
            switch PatternImageLibrary.importImage(from: url, existing: images) {
            case let .imported(entry):
                images.append(entry)
                importedIDs.append(entry.id)
            case let .alreadyPresent(entry), let .restored(entry):
                importedIDs.append(entry.id)
            case let .failed(message):
                errors.append("\(url.lastPathComponent)：\(message)")
            }
        }
        if model.settings.patternImages != images { model.settings.patternImages = images }
        // A refused settings write rolls the library back. Select only a row that exists.
        let acceptedIDs = Set(model.settings.patternImages.map(\.id))
        if let last = importedIDs.reversed().first(where: acceptedIDs.contains) {
            selectedImageID = last
        }
        updateMissingImages()
        // 画布的贴图预览按`PatternImage.id`缓存解码结果；导入会往库目录写新文件，清一次缓存
        // 才能保证「同一个id换了一张图」也跟着变（第4条「参数一变即重绘」的同款要求）。
        OverlayPatternPreview.invalidateCache()
        importError = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }

    private func resetImageLibrary(confirmed: Bool = false) {
        var next = model.settings
        PatternLibraryEditor.resetLibrary(to: AppSettings().patternImages, in: &next)
        if !confirmed, next.shapeOverlays != model.settings.shapeOverlays {
            confirmingImageLibraryReset = true
            return
        }
        model.settings = next
        guard model.settings.patternImages == next.patternImages else { return }
        if let id = selectedImageID, !next.patternImages.contains(where: { $0.id == id }) {
            selectedImageID = nil
        }
        OverlayPatternPreview.invalidateCache()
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
        var next = model.settings
        // Commit the image and its slot references together. The settings
        // store rejects a library with even a transient dangling reference.
        let removedSlotIDs = PatternLibraryEditor.remove(imageID: image.id,
            images: &next.patternImages, overlays: &next.shapeOverlays)
        model.settings = next
        guard !model.settings.patternImages.contains(where: { $0.id == image.id }) else { return }
        // 顺手把落盘的PNG也删掉，不然图像库目录只增不减（方案§2.1「图像原文件拷进App Support」）
        OverlayPatternPreview.invalidateCache()
        if selectedImageID == image.id { selectedImageID = nil }
        if let id = selectedSlotID, removedSlotIDs.contains(id) { selectedSlotID = nil }
    }

    // MARK: 气球类型 + 逐类型叠加位列表

    private var shapeListSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("气球类型")).font(.headline)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(model.configurableShapes, id: \.self) { shape in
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
                    Text(model.configurableShapeName(shape)).fontWeight(selectedShape == shape ? .semibold : .regular)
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
            return .randomSubset(lower: Swift.min(1, slotCount), upper: slotCount)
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
        .pickerStyle(.menu)
        if case let .randomSubset(lower, upper) = config.wrappedValue.selection {
            HStack {
                Text(L("数量范围")).font(.caption)
                Stepper(value: Binding(
                    get: { lower },
                    set: { config.wrappedValue.selection = .randomSubset(lower: $0, upper: Swift.max($0, upper)) }),
                    in: 0...config.wrappedValue.slots.count) { Text("\(lower)") }
                Text("–")
                Stepper(value: Binding(
                    get: { upper },
                    set: { config.wrappedValue.selection = .randomSubset(lower: Swift.min(lower, $0), upper: $0) }),
                    in: 0...config.wrappedValue.slots.count) { Text("\(upper)") }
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
    private func rightColumn(previewImage: CGImage?, previewPhase: PreviewActivity.Phase?) -> some View {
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
                Picker(L("预览颜色"), selection: Binding<UUID?>(
                    get: {
                        guard previewCustomColor == nil else { return nil }
                        return Self.previewPreset(id: previewColorID, presets: model.settings.colors)?.id
                    },
                    set: { id in
                        guard let id else { return }
                        previewCustomColor = nil
                        previewColorID = id
                    })) {
                    if previewCustomColor != nil {
                        Text(L("自定义预览颜色")).tag(Optional<UUID>.none)
                    }
                    ForEach(model.settings.colors) { preset in
                        Text(Self.previewPresetLabel(preset, presets: model.settings.colors)).tag(Optional(preset.id))
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(maxWidth: PatternSettingsLayout.rightColumnMinWidth, alignment: .leading)
                .padding(.horizontal)

                let currentPreviewColor = Self.previewColor(custom: previewCustomColor,
                                                            presetID: previewColorID,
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
                            previewColorID = nil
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
                    .overlay(alignment: .topLeading) {
                        if let previewPhase, previewPhase != .waiting {
                            HStack(spacing: 6) {
                                if previewPhase == .rendering {
                                    ProgressView().controlSize(.small).accessibilityHidden(true)
                                }
                                Text(L(previewPhase == .rendering ? "正在生成图案预览…" : "图案预览暂不可用"))
                            }
                            .font(.caption)
                            .padding(6)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                            .padding(8)
                            .allowsHitTesting(false)
                        }
                    }
                    .padding(.horizontal)

                if previewPhase == .failed {
                    Button(L("重试图案预览")) { requestPreviewRender(previewRequest) }
                        .controlSize(.small)
                        .padding(.horizontal)
                }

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
                let previous = config.slots[idx]
                var edited = newValue
                OverlaySlotEditor.updateAnchorDistance(&edited, previous: previous,
                    asset: model.meshAssets[shape.rawValue])
                config.slots[idx] = edited
                model.settings.shapeOverlays[shape.rawValue] = config
                if previous.imageID != edited.imageID, model.settings.shapeOverlays[shape.rawValue] == config {
                    imageHistory.record(.init(shape: shape, slotID: id), from: previous.imageID, to: edited.imageID)
                }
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
                if let selectedSlotID {
                    let target = PatternImageHistory.Target(shape: selectedShape, slotID: selectedSlotID)
                    let canUndo = imageHistory.canReplay(target, undoing: true, in: model.settings)
                    let canRedo = imageHistory.canReplay(target, undoing: false, in: model.settings)
                    if canUndo || canRedo {
                        HStack {
                            Button(L("撤销换图")) { imageHistory.replay(target, undoing: true, model: model) }
                                .disabled(!canUndo)
                            Button(L("重做换图")) { imageHistory.replay(target, undoing: false, model: model) }
                                .disabled(!canRedo)
                        }
                        .controlSize(.small)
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
            return Self.startingRandomTint(previous)
        case .followBalloon:
            if case .followBalloon = previous { return previous }
            return .followBalloon(lighten: 0.3)
        }
    }

    static func startingRandomTint(_ current: OverlayTintSource, selectedPreset: String? = nil) -> OverlayTintSource {
        switch current {
        case let .fixed(color):
            return .randomList([.literal(color)])
        case .followBalloon:
            guard let selectedPreset else { return current }
            return .randomList([.preset(selectedPreset)])
        case .randomList:
            return current
        }
    }

    @ViewBuilder
    private func tintSourceEditor(_ tint: Binding<OverlayTintSource>) -> some View {
        if case .followBalloon = tint.wrappedValue {
            // This mode varies by balloon, so it has no single color to copy.
            // Leave it alone until the user chooses an explicit first preset.
            LabeledContent(L("颜色来源")) {
                Menu(L("取气球色")) {
                    Button(L("固定颜色")) { tint.wrappedValue = makeTint(.fixed, previous: tint.wrappedValue) }
                    if !model.settings.colors.isEmpty {
                        Menu(L("随机颜色列表")) {
                            ForEach(model.settings.colors) { preset in
                                Button(preset.name) {
                                    guard case .followBalloon = tint.wrappedValue,
                                          let selected = model.settings.colors.first(where: { $0.id == preset.id }) else { return }
                                    tint.wrappedValue = Self.startingRandomTint(tint.wrappedValue, selectedPreset: selected.name)
                                }
                            }
                        }
                    }
                }
            }
            if model.settings.colors.isEmpty {
                Text(L("先添加颜色预设，再建立随机颜色列表。"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else {
            Picker(L("颜色来源"), selection: Binding(
                get: { tintKind(tint.wrappedValue) },
                set: { kind in tint.wrappedValue = makeTint(kind, previous: tint.wrappedValue) })) {
                Text(L("固定颜色")).tag(TintKind.fixed)
                Text(L("随机颜色列表")).tag(TintKind.randomList)
                Text(L("取气球色")).tag(TintKind.followBalloon)
            }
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
                    guard case .fixed = tint.wrappedValue,
                          let rgb = color.usingColorSpace(.sRGB) else { return }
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
                candidateRow(candidate, idx: idx, canRemove: candidates.count > 1, tint: tint)
            }
        }
        addCandidateMenu(tint)
    }

    @ViewBuilder
    private func candidateRow(_ candidate: OverlayTintCandidate, idx: Int, canRemove: Bool,
                              tint: Binding<OverlayTintSource>) -> some View {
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
            if canRemove {
                Button {
                    if case var .randomList(list) = tint.wrappedValue, list.count > 1, list.indices.contains(idx) {
                        list.remove(at: idx)
                        tint.wrappedValue = .randomList(list)
                    }
                } label: { Image(systemName: "xmark.circle") }.buttonStyle(.plain)
            }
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

