import SwiftUI
import AppKit
import BalloonCore

// MARK: - 外观与颜色

struct ColorSettingsTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Text(L("应用按这里配置的颜色给气球着色。指定透明度时只调整气球中间部分，轮廓边缘保持不透明。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach($model.settings.colors) { $item in
                    let id = item.id
                    HStack(spacing: 8) {
                        Button {
                            pickColor(for: id)
                        } label: {
                            RoundedRectangle(cornerRadius: 5)
                                .fill(Color(.sRGB, red: item.red, green: item.green, blue: item.blue, opacity: item.alpha))
                                .frame(width: 28, height: 20)
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(.secondary.opacity(0.4)))
                        }
                        .buttonStyle(.plain)

                        SettingsNameField(name: item.name) { renameColorPreset(id, to: $0) }
                            .frame(minWidth: 96, maxWidth: 132)

                        ColorValueField(preset: Binding(get: { item }, set: updateColorPreset))
                            .frame(width: 96)

                        Picker("", selection: $item.material) {
                            Text(L("水晶")).tag(BalloonMaterialKind.crystal)
                            Text(L("珠光")).tag(BalloonMaterialKind.pearl)
                            Text(L("金属")).tag(BalloonMaterialKind.metal)
                            Text(L("哑光")).tag(BalloonMaterialKind.matte)
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 78)

                        Picker("", selection: $item.pattern) {
                            Text(L("无花纹")).tag(BalloonPatternKind.none)
                            Text(L("玛瑙")).tag(BalloonPatternKind.agate)
                            Text(L("彩云")).tag(BalloonPatternKind.cloud)
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 82)

                        Spacer(minLength: 0)

                        AddOneBalloonButton(preset: item, shapeName: model.configurableShapeName)
                            .frame(width: 22, height: 20)

                        Button {
                            removeColor(id)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(model.settings.colors.count <= 1 ? .tertiary : .secondary)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.settings.colors.count <= 1)
                        .help(L("移除"))
                    }
                    .padding(.vertical, 1)
                }
            } header: {
                HStack(spacing: 8) {
                    Text(L("颜色预设"))
                    Spacer()
                    Button(L("添加颜色")) { addColor() }
                        .controlSize(.small)
                }
            }

            Section {
                SettingsSwitchRow(title: L("气球之间的反射与透射光"), isOn: $model.settings.lightingEnabled)
                RenderingSettingsSlider(title: L("散射光强度"), model: model, key: \.lightingGain,
                                        enabled: model.settings.lightingEnabled)
                RenderingSettingsSlider(title: L("高光强度"), model: model, key: \.specularGain)
                ValidatedIntField(title: L("每只气球最大光照演算数量"),
                                  value: $model.settings.maxLightsPerBalloon, range: 0...8, suffix: L("只"))
                    .disabled(!model.settings.lightingEnabled)
                    .opacity(model.settings.lightingEnabled ? 1 : 0.5)
                SettingsSwitchRow(
                    title: L("窗口参与光照计算"),
                    isOn: $model.settings.windowsAsLightSources,
                    subtitle: L("需要屏幕录制权限：低分辨率捕捉屏幕，取各窗口的平均颜色作为光源。")
                )
                .disabled(!model.settings.lightingEnabled)
                .opacity(model.settings.lightingEnabled ? 1 : 0.5)
                if model.settings.windowsAsLightSources {
                    SliderWithField(title: L("窗口光源倍率"), value: $model.settings.windowLightingMultiplier, range: 0.5...6,
                                    enabled: model.settings.lightingEnabled)
                    Text(L("浅色窗口效果不明显时调大；只放大窗口光自己的份量，不影响气球之间的光照。"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SettingsSwitchRow(
                    title: L("窗口光照"),
                    isOn: $model.settings.windowLighting,
                    subtitle: L("把气球的颜色透射到窗口边缘，画在点击穿透的前方叠层上。")
                )
                .disabled(!model.settings.lightingEnabled)
                .opacity(model.settings.lightingEnabled ? 1 : 0.5)
                SettingsSwitchRow(
                    title: L("EDR高光"),
                    isOn: $model.settings.edrHighlightsEnabled,
                    subtitle: L("可用高光亮度取决于显示器和当前亮度条件。支持扩展亮度时，受光部分可超过普通白色；其余部分保持原有颜色和亮度。")
                )
                .disabled(!model.settings.lightingEnabled)
                .opacity(model.settings.lightingEnabled ? 1 : 0.5)
                SettingsSwitchRow(title: L("高光微闪（Sparkle）"), isOn: $model.settings.sparkleHighlightsEnabled)
                    .disabled(!model.settings.lightingEnabled)
                    .opacity(model.settings.lightingEnabled ? 1 : 0.5)
            } header: {
                SettingsSectionHeader(title: L("光照与高光"), model: model) { d, s in
                    s.lightingEnabled = d.lightingEnabled
                    s.lightingGain = d.lightingGain
                    s.specularGain = d.specularGain
                    s.maxLightsPerBalloon = d.maxLightsPerBalloon
                    s.windowsAsLightSources = d.windowsAsLightSources
                    s.windowLightingMultiplier = d.windowLightingMultiplier
                    s.windowLighting = d.windowLighting
                    s.edrHighlightsEnabled = d.edrHighlightsEnabled
                    s.sparkleHighlightsEnabled = d.sparkleHighlightsEnabled
                }
            }
        }
        .formStyle(.grouped)
    }

    private func addColor() {
        let hue = Double.random(in: 0..<1)
        let brightness = Double.random(in: 0.55...0.95)
        let color = NSColor(hue: hue, saturation: 0.35, brightness: brightness, alpha: 1).usingColorSpace(.sRGB)!
        let preset = ColorPreset(name: ColorNaming.name(hue: hue, brightness: brightness),
                                 red: Double(color.redComponent), green: Double(color.greenComponent),
                                 blue: Double(color.blueComponent), nameIsCustom: false)
        model.settings.colors.append(preset)
    }

    private func removeColor(_ id: UUID) {
        guard model.settings.colors.count > 1 else { return }
        model.settings.removeColorPresetKeepingTintLinks(id)
    }

    private func pickColor(for id: UUID) {
        let now = model.settings.colors.first { $0.id == id }
        let current = now.map {
            NSColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: $0.alpha)
        }
        ColorPickerBridge.shared.pick(current: current) { color in
            guard let index = model.settings.colors.firstIndex(where: { $0.id == id }),
                  let rgb = color.usingColorSpace(.sRGB) else { return }
            var edited = model.settings.colors[index]
            edited.red = Double(rgb.redComponent)
            edited.green = Double(rgb.greenComponent)
            edited.blue = Double(rgb.blueComponent)
            edited.alpha = Double(rgb.alphaComponent)
            edited.refreshNameIfAutomatic()
            updateColorPreset(edited)
        }
    }

    private func renameColorPreset(_ id: UUID, to name: String) -> String {
        guard var edited = model.settings.colors.first(where: { $0.id == id }) else { return "" }
        if edited.name != name {
            edited.nameIsCustom = true
            edited.name = name
            updateColorPreset(edited)
        }
        return model.settings.colors.first(where: { $0.id == id })?.name ?? ""
    }

    private func updateColorPreset(_ edited: ColorPreset) {
        var next = model.settings
        do {
            try next.updateColorPresetKeepingTintLinks(edited)
            if next != model.settings { model.settings = next }
        } catch {
            model.settingsSaveError = L("此名称会改变现有图案的取色来源，请使用不同的颜色名称。")
        }
    }
}

/// Commit the complete name while editing a draft locally.
struct SettingsNameField: View {
    let name: String
    let apply: (String) -> String
    @State private var draft = ""
    @State private var displayed = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $draft)
            .textFieldStyle(.plain)
            .multilineTextAlignment(.leading)
            .focused($focused)
            .onSubmit(commit)
            .onChange(of: focused) { _, f in if !f { commit() } }
            .onAppear { display(name) }
            .onChange(of: name) { _, value in if !focused { display(value) } }
    }

    private func display(_ accepted: String) {
        displayed = accepted
        draft = accepted
    }

    private func commit() {
        guard draft != displayed else { display(name); return }
        display(apply(String(draft.prefix(100))))
    }
}

/// 色值输入：6位HEX按RGB、8位HEX按ARGB，都自动补`#`；`rgb()`、`rgba()`、`argb()`原样解析。
struct ColorValueField: View {
    @Binding var preset: ColorPreset
    @State private var draft = SettingsNumericDraft()
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $draft.text)
            .monospacedDigit()
            .focused($focused)
            .onSubmit(commit)
            .onChange(of: focused) { _, f in if !f { commit() } }
            .onAppear { draft.display(ColorValueParser.format(preset)) }
            .onChange(of: preset) { _, p in if !focused { draft.display(ColorValueParser.format(p)) } }
    }

    private func commit() {
        if let text = draft.editedText, let parsed = ColorValueParser.parse(text) {
            var edited = preset
            edited.red = parsed.red
            edited.green = parsed.green
            edited.blue = parsed.blue
            edited.alpha = parsed.alpha
            edited.refreshNameIfAutomatic()
            if edited != preset { preset = edited }
        }
        draft.display(ColorValueParser.format(preset))
    }
}

// MARK: - 气球与互动

struct BalloonSettingsTab: View {
    @ObservedObject var model: SettingsModel
    @State private var showAdvancedRetreat = false
    @State private var showFineForceParams = false

    private var surfaceGestureDescription: String {
        if model.settings.surfaceGestureStyle == .cursorPull {
            return L("按住⌘点击固定整只气球，局部施力随指针移动。")
        }
        return L("按住⌘点击固定整只气球，在最初点击处沿法向按压；按住Shift向外拉。")
    }

    var body: some View {
        Form {
            Section(L("快速操作")) {
                HStack(spacing: 8) {
                    Button(L("增加1只气球")) {
                        let shape = randomShape()
                        model.send([.addBalloon(shape: shape, color: randomColor(),
                                                decor: model.resolveDecor(shape), count: 1)])
                    }
                    Button(L("移除所有气球")) { model.removeAllBalloons() }
                    Spacer()
                    Button(L("自定义形状草稿") + "…") { model.openCustomShapeDrafts() }
                }
            }

            Section {
                ValidatedIntField(title: L("默认气球数量"), value: $model.settings.defaultBalloonCount, range: 0...Int.max, suffix: L("只"))
                ValidatedIntField(title: L("最大气球数量"), value: $model.settings.maxBalloonCount, range: 1...200, suffix: L("只"))
                if model.settings.resetCountOnLaunch && model.settings.defaultBalloonCount > model.settings.maxBalloonCount {
                    Text(String(format: L("启动时最多生成%d只气球。"), model.settings.maxBalloonCount))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(L("调低上限会保留已有气球，数量低于上限后才能新增。"))
                    .font(.caption).foregroundStyle(.secondary)
                SettingsSwitchRow(title: L("启动时重置气球数量"), isOn: $model.settings.resetCountOnLaunch)
                ValidatedDoubleField(title: L("默认气球大小"), value: $model.settings.defaultBalloonSizePercent,
                                     range: 0.1...100, suffix: "%")
                if model.usesDisplayScaleFallback {
                    Text(L("无法读取主显示器的物理尺寸，当前按屏幕宽度百分比估算气球大小。"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SliderWithField(title: L("全局尺寸倍率"), value: $model.settings.globalSizeScale,
                                range: 0.25...4, suffix: L("倍"))
                Text(L("乘在每个类型的尺寸倍率之上；「默认气球大小」只决定基准，不再逐球生效。"))
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                SettingsSectionHeader(title: L("数量与尺寸"), model: model) { d, s in
                    s.defaultBalloonCount = d.defaultBalloonCount
                    s.maxBalloonCount = d.maxBalloonCount
                    s.resetCountOnLaunch = d.resetCountOnLaunch
                    s.defaultBalloonSizePercent = d.defaultBalloonSizePercent
                    s.globalSizeScale = d.globalSizeScale
                }
            }

            Section {
                Text(L("默认颈部柔软度只影响新气球。数值越高，颈部越容易在受力时变形。"))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(model.configurableShapes, id: \.self) { shape in
                    BalloonShapeConfigRow(model: model, shape: shape)
                }
            } header: {
                SettingsSectionHeader(title: L("气球类型配置"), model: model) { d, s in
                    s.enabledShapes = d.enabledShapes
                    s.shapeSizeScale = d.shapeSizeScale
                    for shape in BalloonShape.allCases {
                        s.shapeNeckSoftnessDefault[shape.rawValue] = d.shapeNeckSoftnessDefault[shape.rawValue]
                    }
                }
            }

            Section {
                SettingsSwitchRow(title: L("启用过充"), isOn: $model.settings.allowOverInflation)
                SettingsSwitchRow(title: L("启用过充恢复"), isOn: $model.settings.overInflationRecoveryEnabled)
                if model.settings.overInflationRecoveryEnabled {
                    ValidatedDoubleField(title: L("过充恢复时间"), value: $model.settings.overInflationRecoverySeconds,
                                         range: 0.01...86400, suffix: L("秒"))
                    Picker(L("过充恢复位置"), selection: $model.settings.overInflationRecoveryLocation) {
                        Text(L("球皮（均匀漏气）")).tag(RecoveryLocation.skin)
                        Text(L("气嘴（有气体矢量）")).tag(RecoveryLocation.nozzle)
                    }
                }
                ValidatedDoubleField(title: L("单次充气量"), value: $model.settings.singleInflateVolumeML,
                                     range: 0.000001...1e6, suffix: "mL")
                ValidatedDoubleField(title: L("单次放气量"), value: $model.settings.singleDeflateVolumeML,
                                     range: 0.000001...1e6, suffix: "mL")
                Picker(L("充气位置"), selection: $model.settings.inflatePlacement) {
                    Text(L("气嘴")).tag(GasPlacement.nozzle)
                    Text(L("鼠标位置")).tag(GasPlacement.cursor)
                    Text(L("均匀")).tag(GasPlacement.uniform)
                }
                Picker(L("放气位置"), selection: $model.settings.deflatePlacement) {
                    Text(L("气嘴（凭空移除气体）")).tag(DeflatePlacement.nozzleRemove)
                    Text(L("气嘴（向外放气）")).tag(DeflatePlacement.nozzleVent)
                    Text(L("鼠标位置")).tag(DeflatePlacement.cursor)
                    Text(L("均匀")).tag(DeflatePlacement.uniform)
                }
                SettingsSwitchRow(title: L("充气时自动打结"), isOn: $model.settings.autoTieOnInflate)
                SettingsSwitchRow(title: L("显示水位"), isOn: $model.settings.liquidSurfaceVisible)
            } header: {
                SettingsSectionHeader(title: L("充放气"), model: model) { d, s in
                    s.allowOverInflation = d.allowOverInflation
                    s.overInflationRecoveryEnabled = d.overInflationRecoveryEnabled
                    s.overInflationRecoverySeconds = d.overInflationRecoverySeconds
                    s.overInflationRecoveryLocation = d.overInflationRecoveryLocation
                    s.singleInflateVolumeML = d.singleInflateVolumeML
                    s.singleDeflateVolumeML = d.singleDeflateVolumeML
                    s.liquidSurfaceVisible = d.liquidSurfaceVisible
                    s.inflatePlacement = d.inflatePlacement
                    s.deflatePlacement = d.deflatePlacement
                    s.autoTieOnInflate = d.autoTieOnInflate
                }
            }

            Section {
                SettingsSwitchRow(title: L("球皮自然漏气"), isOn: $model.settings.skinLeakEnabled)
                if model.settings.skinLeakEnabled {
                    SliderWithField(title: L("球皮漏气速率"), value: $model.settings.skinLeakRateML,
                                    range: 0.000001...100, suffix: "mL/s", numericFormat: "%.8g")
                }
                SettingsSwitchRow(title: L("气嘴自然漏气"), isOn: $model.settings.nozzleLeakEnabled)
                if model.settings.nozzleLeakEnabled {
                    SliderWithField(title: L("气嘴漏气速率"), value: $model.settings.nozzleLeakRateML,
                                    range: 0.000001...100, suffix: "mL/s", numericFormat: "%.8g")
                }
                Picker(L("自动充气位置"), selection: $model.settings.autoInflatePlacement) {
                    Text(L("均匀")).tag(GasPlacement.uniform)
                    Text(L("气嘴")).tag(GasPlacement.nozzle)
                }
                SliderWithField(title: L("自动充气速率"), value: $model.settings.autoInflateRateML,
                                range: 0.000001...5000, suffix: "mL/s")
                SliderWithField(title: L("持续充气倍率（MAX）"), value: $model.settings.continuousInflationMaxMultiplier,
                                range: PhysicsSettings.continuousInflationRange, suffix: "×")
                Text(L("按住充气和自动充气从放空时的1倍逐渐加速，到极限气量时达到设定倍率。"))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                SettingsSwitchRow(
                    title: L("自动充气持续到极限（MAX）"),
                    isOn: $model.settings.autoInflateToMax,
                    subtitle: L("关闭时自动充气在标准大小停止。")
                )
            } header: {
                SettingsSectionHeader(title: L("漏气与自动充气"), model: model) { d, s in
                    s.skinLeakEnabled = d.skinLeakEnabled
                    s.skinLeakRateML = d.skinLeakRateML
                    s.nozzleLeakEnabled = d.nozzleLeakEnabled
                    s.nozzleLeakRateML = d.nozzleLeakRateML
                    s.autoInflatePlacement = d.autoInflatePlacement
                    s.autoInflateRateML = d.autoInflateRateML
                    s.continuousInflationMaxMultiplier = d.continuousInflationMaxMultiplier
                    s.autoInflateToMax = d.autoInflateToMax
                }
            }

            Section {
                SliderWithField(title: L("全局气球柔软程度"), value: $model.settings.softness, range: 0...100)
                SliderWithField(title: L("窗口边界内缩（点）"), value: $model.settings.windowBoundsInset, range: 0...60)
                SliderWithField(title: L("最大挤压量（窗口）"), value: $model.settings.maxSqueeze, range: 0...100)
                SliderWithField(title: L("退避遮盖阈值"), value: $model.settings.retreatCoverage, range: 5...100, suffix: "%")
                Text(L("窗口盖住气球的这个比例时它就退避。另有一条无条件规则：窗口层可用面积装不下这些气球时全部退避。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                SettingsSwitchRow(title: L("允许向窗口后方退避"), isOn: $model.settings.retreatBehindEnabled)
                if model.settings.retreatBehindEnabled {
                    SliderWithField(title: L("窗口后方退避概率"), value: $model.settings.retreatBehindProbability, range: 0...100,
                                    suffix: "%")
                }
                SettingsSwitchRow(title: L("允许向窗口前方退避"), isOn: $model.settings.retreatFrontEnabled)
                if model.settings.retreatFrontEnabled {
                    SliderWithField(title: L("窗口前方退避概率"), value: $model.settings.retreatFrontProbability, range: 0...100,
                                    suffix: "%", enabled: !model.settings.retreatBehindEnabled)
                }
                DisclosureGroup(L("高级避让参数"), isExpanded: $showAdvancedRetreat) {
                    SliderWithField(title: L("最大面积亏空（窗口）"), value: $model.settings.maxAreaDeficit, range: 0...100)
                    SliderWithField(title: L("球间最大挤压量"), value: $model.settings.maxBalloonSqueeze, range: 0...100)
                    SliderWithField(title: L("退避与窗口遮盖恢复步长上限"), value: $model.settings.maxFrameDisplacementMM,
                                    range: 1...1000, suffix: "mm")
                    Text(L("仅限制退避和窗口遮盖恢复时自动移动的距离。窗口推动、拖动等实际位移可能更大。"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                SettingsSectionHeader(title: L("窗口避让与柔软度"), model: model) { d, s in
                    s.windowBoundsInset = d.windowBoundsInset
                    s.maxSqueeze = d.maxSqueeze
                    s.maxAreaDeficit = d.maxAreaDeficit
                    s.maxBalloonSqueeze = d.maxBalloonSqueeze
                    s.retreatCoverage = d.retreatCoverage
                    s.maxFrameDisplacementMM = d.maxFrameDisplacementMM
                    s.retreatBehindEnabled = d.retreatBehindEnabled
                    s.retreatBehindProbability = d.retreatBehindProbability
                    s.retreatFrontEnabled = d.retreatFrontEnabled
                    s.retreatFrontProbability = d.retreatFrontProbability
                    s.softness = d.softness
                }
            }

            Section {
                Picker(L("球皮手势"), selection: $model.settings.surfaceGestureStyle) {
                    Text(L("拉扯光标处的球皮")).tag(SurfaceGestureStyle.cursorPull)
                    Text(L("沿法向按压或拉扯")).tag(SurfaceGestureStyle.normalPress)
                }
                Text(surfaceGestureDescription)
                    .font(.caption).foregroundStyle(.secondary)
                SettingsSwitchRow(title: L("移动时允许气球旋转"), isOn: $model.settings.allowRotationWhileMoving)
                SettingsSwitchRow(title: L("抓取时允许绕抓点自转"), isOn: $model.settings.allowSpinWhileGrabbed)
                SliderWithField(title: L("按压力度"), value: $model.settings.surfaceForceNewtons, range: 0...50, suffix: "N")
                SliderWithField(title: L("加力键倍率"), value: $model.settings.surfaceForceBoostMultiplier, range: 1...5, suffix: L("倍"))
                DisclosureGroup(L("精细施力参数"), isExpanded: $showFineForceParams) {
                    SliderWithField(title: L("受力面宽度"), value: $model.settings.surfaceForcePatchWidthMM, range: 1...500, suffix: "mm")
                    SliderWithField(title: L("力度斜坡时长"), value: $model.settings.surfaceForceRampSeconds, range: 0...5, suffix: L("秒"))
                    SliderWithField(title: L("最大内陷比例"), value: $model.settings.surfaceForceMaxDepthFraction, range: 0.05...0.9)
                }
                Divider()
                Text(L("左键一律是抓住；下面的修饰键决定按住左键时做什么。"))
                    .font(.caption).foregroundStyle(.secondary)
                ModifierComboRow(title: L("按压"), combo: $model.settings.interactionBindings.press)
                ModifierComboRow(title: L("拉扯"), combo: $model.settings.interactionBindings.pull)
                ModifierComboRow(title: L("加力"), combo: $model.settings.interactionBindings.boost)
                ModifierComboRow(title: L("充气一次"), combo: $model.settings.interactionBindings.inflateOnce)
                ModifierComboRow(title: L("放气一次"), combo: $model.settings.interactionBindings.deflateOnce)
                ModifierComboRow(title: L("右键菜单附加键"), combo: $model.settings.interactionBindings.contextMenu)
                if let clash = model.bindingConflict {
                    Text(clash).font(.caption).foregroundStyle(.orange)
                }
            } header: {
                SettingsSectionHeader(title: L("球皮交互与修饰键"), model: model) { d, s in
                    s.surfaceGestureStyle = d.surfaceGestureStyle
                    s.allowRotationWhileMoving = d.allowRotationWhileMoving
                    s.allowSpinWhileGrabbed = d.allowSpinWhileGrabbed
                    s.surfaceForceNewtons = d.surfaceForceNewtons
                    s.surfaceForceBoostMultiplier = d.surfaceForceBoostMultiplier
                    s.surfaceForcePatchWidthMM = d.surfaceForcePatchWidthMM
                    s.surfaceForceRampSeconds = d.surfaceForceRampSeconds
                    s.surfaceForceMaxDepthFraction = d.surfaceForceMaxDepthFraction
                    s.interactionBindings = d.interactionBindings
                }
            }

            Section {
                HStack {
                    Text(L(model.pressureCalibrationMessageKey))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(L("校准当前气球画布")) { model.preparePressureCalibration() }
                        .controlSize(.small)
                }
                if let controller = model.pressureCalibrationController {
                    PressureCalibrationPane(controller: controller)
                        .frame(minHeight: 240)
                }
            } header: {
                Text(L("触控板压力与校准"))
            }
        }
        .formStyle(.grouped)
    }

    private func randomShape() -> BalloonShape {
        let shapes = model.availableShapes.filter { model.settings.enabledShapes.contains($0) }
        return shapes.isEmpty ? .round : shapes[Int.random(in: 0..<shapes.count)]
    }

    private func randomColor() -> BalloonColor {
        let colors = model.settings.colors
        return colors.isEmpty ? .ice : colors[Int.random(in: 0..<colors.count)].balloonColor
    }
}

/// 单类气球折叠配置行：默认紧凑展示启用开关、名称、当前倍率、图案跳转，展开后调节尺寸倍率与颈部柔软度。
private struct BalloonShapeConfigRow: View {
    @ObservedObject var model: SettingsModel
    let shape: BalloonShape
    @State private var expanded = false

    private var sizeScale: Double { model.settings.shapeSizeScale[shape.rawValue] ?? 1.0 }
    private var neckSoftness: Double { model.settings.shapeNeckSoftnessDefault[shape.rawValue] ?? 50 }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            SliderWithField(title: L("尺寸倍率"), value: Binding(
                get: { model.settings.shapeSizeScale[shape.rawValue] ?? 1.0 },
                set: { model.settings.shapeSizeScale[shape.rawValue] = $0 }), range: 0.25...4, suffix: L("倍"))
            SliderWithField(title: L("颈部柔软度"), value: Binding(
                get: { model.settings.shapeNeckSoftnessDefault[shape.rawValue] ?? 50 },
                set: { model.settings.shapeNeckSoftnessDefault[shape.rawValue] = $0 }), range: 0...100, enabled: !shape.isCustom)
        } label: {
            HStack(spacing: 8) {
                Toggle("", isOn: Binding(
                    get: { model.settings.enabledShapes.contains(shape) },
                    set: { on in
                        var set = model.settings.enabledShapes
                        if on { if !set.contains(shape) { set.append(shape) } } else { set.removeAll { $0 == shape } }
                        model.settings.enabledShapes = set.isEmpty ? [shape] : set
                    }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.mini)
                Text(model.configurableShapeName(shape))
                if !model.availableShapes.contains(shape) {
                    Text(L("缺少资产")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(String(format: "%.2f× · %@ %.0f", sizeScale, L("颈部"), neckSoftness))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button(L("图案") + "…") {
                    model.patternJumpShape = shape
                    model.selectedTab = .patterns
                }
                .buttonStyle(.link)
                .controlSize(.small)
            }
        }
    }
}

// MARK: - 物理与材质

struct PhysicsSettingsTab: View {
    @ObservedObject var model: SettingsModel
    @State private var showAdvancedMaterial = false

    private func pickGasColor(at index: Int) {
        guard model.settings.customGases.indices.contains(index) else { return }
        let g = model.settings.customGases[index]
        ColorPickerBridge.shared.pick(current: NSColor(srgbRed: g.red, green: g.green, blue: g.blue, alpha: 1)) { color in
            guard model.settings.customGases.indices.contains(index),
                  let rgb = color.usingColorSpace(.sRGB) else { return }
            model.settings.customGases[index].red = Double(rgb.redComponent)
            model.settings.customGases[index].green = Double(rgb.greenComponent)
            model.settings.customGases[index].blue = Double(rgb.blueComponent)
        }
    }

    private var gravityRange: ClosedRange<Double> { NC7StableValidation.gravityRange }

    private func mmBinding(_ path: WritableKeyPath<LatexProperties, Double>) -> Binding<Double> {
        Binding(get: { model.settings.latex[keyPath: path] * 1000 },
                set: { model.settings.latex[keyPath: path] = $0 * 1e-3 })
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 8) {
                    ValidatedDoubleField(title: L("环境重力"), value: $model.settings.gravity, range: gravityRange, suffix: "m/s²")
                    Button(L("回到地球")) { model.settings.gravity = PhysicsConstants.standardGravity }
                        .controlSize(.small)
                }
                HStack(spacing: 8) {
                    ValidatedDoubleField(title: L("环境气压"), value: $model.settings.ambientPressure,
                                         range: 0...1e9, suffix: "Pa")
                    Button(L("回到地球")) { model.settings.ambientPressure = PhysicsConstants.standardAtmosphere }
                        .controlSize(.small)
                }
                Picker(L("环境气体类型"), selection: $model.settings.ambientMedium) {
                    ForEach(GasSpecies.allCases, id: \.self) { Text(L($0.displayName)).tag($0) }
                    let physics = NC7AppliedSettings(settings: model.settings).physics
                    ForEach(physics.customGases, id: \.id) { definition in
                        if let species = GasSpecies(rawValue: definition.id) {
                            Text(definition.name).tag(species)
                        }
                    }
                }
                SliderWithField(title: L("时间速度"), value: $model.settings.timeScalePercent, range: 0...1000, suffix: "%")
                if let scale = model.effectiveTimeScale {
                    Text(String(format: L("有效模拟速度：%@%%"), SettingsInput.formatNumber(scale * 100, format: "%.2f")))
                        .font(.caption).foregroundStyle(.secondary)
                }
                SliderWithField(title: L("气球间摩擦力"), value: $model.settings.balloonFriction, range: 0...100)
                SliderWithField(title: L("窗口摩擦力"), value: $model.settings.windowFriction, range: 0...100)
            } header: {
                SettingsSectionHeader(title: L("物理环境"), model: model) { d, s in
                    s.gravity = d.gravity
                    s.ambientPressure = d.ambientPressure
                    s.ambientMedium = d.ambientMedium
                    s.timeScalePercent = d.timeScalePercent
                    s.balloonFriction = d.balloonFriction
                    s.windowFriction = d.windowFriction
                }
            }

            Section {
                HStack(spacing: 8) {
                    Button(L("材料曲线库…")) { model.showsMaterialCurveLibrary = true }
                    Spacer()
                    Text(String(format: L("推出：λ_std %.3f，λ_max %.3f，未拉伸厚度 %.3f mm"),
                                model.settings.latex.lambdaStd, model.settings.latex.lambdaMax,
                                model.settings.latex.unstretchedThickness * 1000))
                        .font(.caption).foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Text(L("编辑单调张力曲线并预览球形压力；选中后应用于后续新增气球。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                DisclosureGroup(L("高级材料与过渡参数"), isExpanded: $showAdvancedMaterial) {
                    Text(L("以下尺寸是球皮材料的标定参考，用于推导标准与极限参考拉伸比和未拉伸厚度；不直接改变各形状的轮廓尺寸。修改仅作用于之后出生的气球，已有气球保留出生参数。"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    ValidatedDoubleField(title: L("平铺主体宽度"), value: mmBinding(\.flatBodyWidth), range: 1...2000, suffix: "mm")
                    ValidatedDoubleField(title: L("平铺主体长度"), value: mmBinding(\.flatBodyLength), range: 1...2000, suffix: "mm")
                    ValidatedDoubleField(title: L("平铺全长（含气嘴）"), value: mmBinding(\.flatTotalLength), range: 1...2000, suffix: "mm")
                    ValidatedDoubleField(title: L("平铺气嘴宽度"), value: mmBinding(\.flatNeckWidth), range: 0.1...2000, suffix: "mm")
                    ValidatedDoubleField(title: L("标准状态主体宽度"), value: mmBinding(\.standardBodyWidth), range: 1...5000, suffix: "mm")
                    ValidatedDoubleField(title: L("极限状态主体宽度"), value: mmBinding(\.maxBodyWidth), range: 1...5000, suffix: "mm")
                    ValidatedDoubleField(title: L("乳胶质量"), value: Binding(
                        get: { model.settings.latex.latexMass * 1000 },
                        set: { model.settings.latex.latexMass = $0 * 1e-3 }), range: 0.01...1000, suffix: "g")
                    ValidatedDoubleField(title: L("乳胶密度"), value: $model.settings.latex.latexDensity,
                                         range: 100...5000, suffix: "kg/m³")
                    ValidatedDoubleField(title: L("Mooney-Rivlin C1"), value: Binding(
                        get: { model.settings.latex.c1 / 1e6 },
                        set: { model.settings.latex.c1 = $0 * 1e6 }), range: 0.001...100, suffix: "MPa")
                    ValidatedDoubleField(title: L("Mooney-Rivlin C2"), value: Binding(
                        get: { model.settings.latex.c2 / 1e6 },
                        set: { model.settings.latex.c2 = $0 * 1e6 }), range: 0.0001...100, suffix: "MPa")
                    ValidatedDoubleField(title: L("有限拉伸硬化指数"), value: $model.settings.latex.hardenExponent,
                                         range: 1...20)
                    Divider()
                    ValidatedDoubleField(title: L("大幅变更过渡时长"), value: $model.settings.majorChangeTransitionSeconds,
                                         range: 0.5...Double.greatestFiniteMagnitude, suffix: L("秒"))
                    ValidatedDoubleField(title: L("单次充气平滑时长"), value: $model.settings.singlePuffSmoothingSeconds,
                                         range: 0...60, suffix: L("秒"))
                }
            } header: {
                SettingsSectionHeader(title: L("乳胶与材料曲线"), model: model) { d, s in
                    s.latex = d.latex
                    s.majorChangeTransitionSeconds = d.majorChangeTransitionSeconds
                    s.singlePuffSmoothingSeconds = d.singlePuffSmoothingSeconds
                }
            }

            Section {
                Text(L("摩尔质量可改；改了立刻对所有气球生效（压差、浮力与喷流都读这个量）。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(GasSpecies.builtInDefinitions, id: \.id) { d in
                    let species = GasSpecies(rawValue: d.id) ?? .air
                    HStack(spacing: 8) {
                        Text(L(d.name)).frame(width: 96, alignment: .leading)
                        Text(d.isLiquid ? L("液体") : L("气体"))
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(width: 42, alignment: .leading)
                        Spacer(minLength: 4)
                        ValidatedDoubleField(title: L("摩尔质量"), value: Binding(
                            get: { model.settings.gasMolarMassGramsPerMole[d.id] ?? d.molarMass * 1000 },
                            set: { model.settings.gasMolarMassGramsPerMole[d.id] = $0 }),
                            range: 0.01...1000, suffix: "g/mol", fieldWidth: 74, showsTitle: false)
                        Text(String(format: L("出厂") + " %.2f", species.builtInMolarMass * 1000))
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            .frame(width: 78, alignment: .trailing)
                    }
                }
            } header: {
                SettingsSectionHeader(title: L("内置气体"), model: model) { d, s in
                    s.gasMolarMassGramsPerMole = d.gasMolarMassGramsPerMole
                }
            }

            Section {
                Text(L("名字将显示在菜单与存档中；还有气球装着的气体不能删除或改名。"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(model.settings.customGases.indices, id: \.self) { i in
                    let blocked = model.settings.customGasBlockingReason(at: i, inUse: model.gasSpeciesInUse())
                    let issue = model.settings.customGasNameIssue(at: i)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            SettingsNameField(name: model.settings.customGases[i].name) { draft in
                                guard model.settings.customGases.indices.contains(i) else { return "" }
                                var next = model.settings
                                if let reason = next.renameCustomGas(at: i, to: draft, inUse: model.gasSpeciesInUse()) {
                                    model.settingsSaveError = L(reason)
                                } else if next != model.settings {
                                    model.settings = next
                                }
                                return model.settings.customGases.indices.contains(i) ? model.settings.customGases[i].name : ""
                            }
                            .frame(width: 100)
                            .disabled(blocked != nil)
                            ValidatedDoubleField(title: L("摩尔质量"),
                                                 value: $model.settings.customGases[i].molarMassGramsPerMole,
                                                 range: 0.01...1000, suffix: "g/mol", fieldWidth: 72, showsTitle: false)
                            Toggle(L("颜色标记"), isOn: $model.settings.customGases[i].hasColorTag)
                                .toggleStyle(.checkbox)
                            Button {
                                pickGasColor(at: i)
                            } label: {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color(.sRGB, red: model.settings.customGases[i].red,
                                                green: model.settings.customGases[i].green,
                                                blue: model.settings.customGases[i].blue, opacity: 1))
                                    .frame(width: 28, height: 16)
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.4)))
                            }
                            .buttonStyle(.plain)
                            .disabled(!model.settings.customGases[i].hasColorTag)
                            Spacer(minLength: 0)
                            Button {
                                model.settings.removeCustomGas(at: i, inUse: model.gasSpeciesInUse())
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(blocked != nil ? .tertiary : .secondary)
                            }
                            .buttonStyle(.plain)
                            .disabled(blocked != nil)
                            .help(L("删除"))
                        }
                        if let text = blocked ?? issue {
                            Text(L(text)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                HStack(spacing: 8) {
                    Text(L("自定义气体"))
                    Spacer()
                    Button(L("新增气体")) { model.settings.addCustomGas() }
                        .controlSize(.small)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 快捷键

struct HotkeySettingsTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                SettingsSwitchRow(
                    title: L("全局快捷键"),
                    isOn: $model.settings.globalHotkeys,
                    subtitle: L("勾选后快捷键在任何应用中都响应。开启时会做一次冲突检查，冲突项在下方高亮，本次只注册未冲突的快捷键。")
                )
            } header: {
                SettingsSectionHeader(title: L("快捷键"), model: model) { d, s in
                    s.globalHotkeys = d.globalHotkeys
                    s.hotkeys = d.hotkeys
                }
            }
            ForEach(HotkeyAction.Category.allCases, id: \.self) { category in
                Section(L(category.rawValue)) {
                    ForEach(HotkeyAction.allCases.filter { $0.category == category }, id: \.self) { action in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(action.displayName)
                                if let note = action.note {
                                    Text(note).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if model.conflicts.contains(action) {
                                Text(L("冲突")).font(.caption).foregroundStyle(.orange)
                            }
                            HotkeyRecorderView(binding: Binding(
                                get: { model.settings.hotkeys[action.rawValue] },
                                set: { model.settings.hotkeys[action.rawValue] = $0 }))
                                .frame(width: 118, height: 22)
                            Button {
                                model.settings.hotkeys[action.rawValue] = nil
                            } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .disabled(model.settings.hotkeys[action.rawValue] == nil)
                        }
                        .padding(.vertical, 1)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}


/// 一行修饰键组合（需求方2026-09-15：交互修饰键需可在设置里修改）。
struct ModifierComboRow: View {
    let title: String
    @Binding var combo: ModifierCombo

    var body: some View {
        HStack {
            Text(title).frame(width: 130, alignment: .leading)
            Toggle("⌘", isOn: $combo.command).toggleStyle(.checkbox)
            Toggle("⇧", isOn: $combo.shift).toggleStyle(.checkbox)
            Toggle("⌥", isOn: $combo.option).toggleStyle(.checkbox)
            Toggle("⌃", isOn: $combo.control).toggleStyle(.checkbox)
            Spacer()
            if combo.isEmpty {
                Text(L("未设置")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}


// MARK: - 颜色配置每行的「增加1个此颜色的气球」（决策167）

/// 左键新增一只随机形状、右键弹出形状菜单。
/// 用`NSViewRepresentable`而不是SwiftUI的`Button`：`Button`只认左键，收不到`rightMouseDown`。
struct AddOneBalloonButton: NSViewRepresentable {
    let preset: ColorPreset
    let shapeName: (BalloonShape) -> String

    /// 由`AppDelegate`在启动时接上：把命令发给世界，并提供当前已注册的形状。
    static var send: ([WorldCommand]) -> Void = { _ in }
    static var shapes: () -> [BalloonShape] = { [] }
    /// 出生解析（图案批次5）：与`ContextMenuController.resolveDecor`同一份`OverlayResolver`调用。
    static var resolveDecor: (BalloonShape) -> BalloonDecor = { _ in .none }

    func makeNSView(context: Context) -> NSView { ClickView(preset: preset, shapeName: shapeName) }

    func updateNSView(_ view: NSView, context: Context) {
        guard let clickView = view as? ClickView else { return }
        clickView.preset = preset
        clickView.shapeName = shapeName
    }

    final class ClickView: NSView {
        var preset: ColorPreset
        var shapeName: (BalloonShape) -> String

        init(preset: ColorPreset, shapeName: @escaping (BalloonShape) -> String) {
            self.preset = preset
            self.shapeName = shapeName
            super.init(frame: .zero)
            toolTip = L("增加1个此颜色的气球")
        }
        required init?(coder: NSCoder) { nil }

        override func draw(_ dirtyRect: NSRect) {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                let symbol = NSImage(systemSymbolName: "plus.circle", accessibilityDescription: L("增加1个此颜色的气球"))
                symbol?.isTemplate = true
                let side = min(bounds.width, bounds.height) - 2
                let r = NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
                NSColor.secondaryLabelColor.set()
                symbol?.draw(in: r)
            }
        }

        private func add(shape: BalloonShape?) {
            let available = AddOneBalloonButton.shapes()
            let s = shape ?? (available.isEmpty ? .round : available[Int.random(in: 0..<available.count)])
            AddOneBalloonButton.send([.addBalloon(shape: s, color: preset.balloonColor,
                                                  decor: AddOneBalloonButton.resolveDecor(s), count: 1)])
        }

        override func mouseDown(with event: NSEvent) { add(shape: nil) }

        override func rightMouseDown(with event: NSEvent) {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for shape in AddOneBalloonButton.shapes() {
                let item = NSMenuItem(title: shapeName(shape), action: #selector(pick(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = shape.rawValue
                menu.addItem(item)
            }
            if menu.items.isEmpty { return }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height), in: self)
        }

        @objc private func pick(_ sender: NSMenuItem) {
            guard let raw = sender.representedObject as? String else { return }
            add(shape: BalloonShape(rawValue: raw))
        }
    }
}
