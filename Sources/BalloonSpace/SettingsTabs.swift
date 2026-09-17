import SwiftUI
import AppKit
import BalloonCore

// MARK: - 颜色配置（需求4.1.4.2）

struct ColorSettingsTab: View {
    @ObservedObject var model: SettingsModel
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("应用按这里配置的颜色给气球着色。指定透明度时只调整气球中间部分，轮廓边缘保持不透明。"))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal)
            HStack(spacing: 8) {
                Text(L("颜色名称")).frame(width: 150, alignment: .leading)
                Text(L("预览")).frame(width: 56, alignment: .leading)
                Text(L("色值")).frame(width: 120, alignment: .leading)
                Text(L("材质")).frame(minWidth: 110, alignment: .leading)
            }
            .font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal)
            // 不用Table也不用List：Table的行值要求Identifiable（拿Binding当行值时一行都画不出来），
            // List在macOS由NSTableView支撑，会把周围的SwiftUI内容挡在离屏截图之外。这里用纯SwiftUI的滚动列表，
            // 选中态自己管（以上都由离屏预览`--settings-preview`实测）。
            ScrollView {
                VStack(spacing: 0) {
                ForEach($model.settings.colors) { $item in
                    HStack(spacing: 8) {
                        TextField("", text: Binding(get: { item.name },
                                                    set: {
                                                        let trimmed = String($0.prefix(100))
                                                        // 用户动过名字就不再自动重算（决策153）
                                                        if trimmed != item.name { item.nameIsCustom = true }
                                                        item.name = trimmed
                                                    }))
                            .frame(width: 150)
                        Button {
                            pickColor(for: item.id)
                        } label: {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color(.sRGB, red: item.red, green: item.green, blue: item.blue, opacity: item.alpha))
                                .frame(width: 48, height: 18)
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.4)))
                        }
                        .buttonStyle(.plain)
                        .frame(width: 56, alignment: .leading)
                        ColorValueField(preset: $item).frame(width: 120)
                        Picker("", selection: $item.material) {
                            Text(L("水晶")).tag(BalloonMaterialKind.crystal)
                            Text(L("珠光")).tag(BalloonMaterialKind.pearl)
                            Text(L("金属")).tag(BalloonMaterialKind.metal)
                            Text(L("哑光")).tag(BalloonMaterialKind.matte)
                        }
                        .labelsHidden()
                        .frame(minWidth: 96)
                        // 花纹与材质是两个正交的轴（决策162）：市面上确实有「哑光玛瑙」，
                        // 挤进一个单选就没法组合，也与需求后半段「图案与材质不冲突」的结构对不上
                        Picker("", selection: $item.pattern) {
                            Text(L("无花纹")).tag(BalloonPatternKind.none)
                            Text(L("玛瑙")).tag(BalloonPatternKind.agate)
                            Text(L("彩云")).tag(BalloonPatternKind.cloud)
                        }
                        .labelsHidden()
                        .frame(minWidth: 96)
                        // 「增加1个此颜色的气球」（决策167，需求方2026-09-17）：
                        // 左键直接用随机形状，右键弹形状菜单。做成一个自绘的`NSView`是因为
                        // SwiftUI的`Button`收不到右键，而这一行要区分左右键。
                        AddOneBalloonButton(preset: item)
                            .frame(width: 24, height: 20)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 3)
                    .padding(.horizontal, 8)
                    .background(selection == item.id ? Color.accentColor.opacity(0.18) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .contentShape(Rectangle())
                    .onTapGesture { selection = item.id }
                }
                }
                .padding(.horizontal, 8)
            }
            .frame(maxHeight: .infinity)
            HStack {
                Button(L("添加颜色")) { addColor() }
                Button(L("移除")) { removeSelected() }
                    .disabled(selection == nil || model.settings.colors.count <= 1)
                Spacer()
            }
            .padding([.horizontal, .bottom])
        }
        .padding(.top, 10)
    }

    /// 添加颜色后以明度加色相生成默认命名（需求4.1.4.2）。
    private func addColor() {
        let hue = Double.random(in: 0..<1)
        let brightness = Double.random(in: 0.55...0.95)
        let color = NSColor(hue: hue, saturation: 0.35, brightness: brightness, alpha: 1).usingColorSpace(.sRGB)!
        // 自动命名的颜色标成「非用户命名」：之后改色值会跟着重算名字（决策153）
        let preset = ColorPreset(name: ColorNaming.name(hue: hue, brightness: brightness),
                                 red: Double(color.redComponent), green: Double(color.greenComponent),
                                 blue: Double(color.blueComponent), nameIsCustom: false)
        model.settings.colors.append(preset)
    }

    private func removeSelected() {
        guard let selection else { return }
        model.settings.colors.removeAll { $0.id == selection }
        self.selection = nil
    }

    private func pickColor(for id: UUID) {
        let now = model.settings.colors.first { $0.id == id }
        let current = now.map {
            NSColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: $0.alpha)
        }
        ColorPickerBridge.shared.pick(current: current) { color in
            guard let index = model.settings.colors.firstIndex(where: { $0.id == id }),
                  let rgb = color.usingColorSpace(.sRGB) else { return }
            model.settings.colors[index].red = Double(rgb.redComponent)
            model.settings.colors[index].green = Double(rgb.greenComponent)
            model.settings.colors[index].blue = Double(rgb.blueComponent)
            model.settings.colors[index].alpha = Double(rgb.alphaComponent)
            model.settings.colors[index].refreshNameIfAutomatic()
        }
    }
}

/// 色值输入（需求4.1.4.2）：6位HEX按RGB、8位HEX按ARGB，都自动补`#`；`rgb()`、`rgba()`、`argb()`原样解析。
struct ColorValueField: View {
    @Binding var preset: ColorPreset
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text)
            .focused($focused)
            .onSubmit(commit)
            .onChange(of: focused) { _, f in if !f { commit() } }
            .onAppear { text = ColorValueParser.format(preset) }
            .onChange(of: preset) { _, p in if !focused { text = ColorValueParser.format(p) } }
    }

    private func commit() {
        if let parsed = ColorValueParser.parse(text) {
            preset.red = parsed.red
            preset.green = parsed.green
            preset.blue = parsed.blue
            preset.alpha = parsed.alpha
            preset.refreshNameIfAutomatic()
        }
        text = ColorValueParser.format(preset)
    }
}

// MARK: - 气球配置（需求4.1.4.3）

struct BalloonSettingsTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            // 子项6：这两个按钮移到面板最开头（需求方2026-09-17）
            Section {
                HStack {
                    Button(L("增加1只气球")) { model.send([.addBalloon(shape: randomShape(), color: randomColor(), count: 1)]) }
                    Button(L("移除所有气球")) { model.send([]) ; removeAll() }
                    Spacer()
                }
            }
            Section {
                ValidatedIntField(title: L("默认气球数量"), value: $model.settings.defaultBalloonCount, range: 0...200, suffix: L("只"))
                ValidatedIntField(title: L("最大气球数量"), value: $model.settings.maxBalloonCount, range: 1...200, suffix: L("只"))
                Toggle(L("启动时重置气球数量"), isOn: $model.settings.resetCountOnLaunch)
                Toggle(L("启动时随机气球颜色"), isOn: $model.settings.randomColorOnLaunch)
                Toggle(L("启动时随机气球类型"), isOn: $model.settings.randomShapeOnLaunch)
                Picker(L("气球大小单位"), selection: $model.settings.sizeUnit) {
                    Text(L("占屏幕宽度的百分比")).tag(BalloonSizeUnit.percentOfScreenWidth)
                }
                ValidatedDoubleField(title: L("默认气球大小"), value: $model.settings.defaultBalloonSizePercent,
                                     range: 0.1...100, suffix: "%")
                SectionResetButton(model: model) { d, s in
                    s.defaultBalloonCount = d.defaultBalloonCount
                    s.maxBalloonCount = d.maxBalloonCount
                    s.resetCountOnLaunch = d.resetCountOnLaunch
                    s.randomColorOnLaunch = d.randomColorOnLaunch
                    s.randomShapeOnLaunch = d.randomShapeOnLaunch
                    s.sizeUnit = d.sizeUnit
                    s.defaultBalloonSizePercent = d.defaultBalloonSizePercent
                }
            }
            Section(L("气量")) {
                Toggle(L("启用过充"), isOn: $model.settings.allowOverInflation)
                // 需求方2026-09-17需求3之三：原来靠「0表示不恢复」表达关闭，不直观，拆成独立开关
                Toggle(L("启用过充恢复"), isOn: $model.settings.overInflationRecoveryEnabled)
                ValidatedDoubleField(title: L("过充恢复时间"), value: $model.settings.overInflationRecoverySeconds,
                                     range: 0.01...86400, suffix: L("秒"))
                    .disabled(!model.settings.overInflationRecoveryEnabled)
                    .opacity(model.settings.overInflationRecoveryEnabled ? 1 : 0.5)
                Picker(L("过充恢复位置"), selection: $model.settings.overInflationRecoveryLocation) {
                    Text(L("球皮（均匀漏气）")).tag(RecoveryLocation.skin)
                    Text(L("气嘴（有气体矢量）")).tag(RecoveryLocation.nozzle)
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
                Toggle(L("充气时自动打结"), isOn: $model.settings.autoTieOnInflate)
                SectionResetButton(model: model) { d, s in
                    s.allowOverInflation = d.allowOverInflation
                    s.overInflationRecoveryEnabled = d.overInflationRecoveryEnabled
                    s.overInflationRecoverySeconds = d.overInflationRecoverySeconds
                    s.overInflationRecoveryLocation = d.overInflationRecoveryLocation
                    s.singleInflateVolumeML = d.singleInflateVolumeML
                    s.singleDeflateVolumeML = d.singleDeflateVolumeML
                    s.inflatePlacement = d.inflatePlacement
                    s.deflatePlacement = d.deflatePlacement
                    s.autoTieOnInflate = d.autoTieOnInflate
                }
            }
            Section(L("漏气与自动充气")) {
                Toggle(L("球皮自然漏气"), isOn: $model.settings.skinLeakEnabled)
                SliderWithField(title: L("球皮漏气速率"), value: $model.settings.skinLeakRateML,
                                range: 0.000001...100, suffix: "mL/s", enabled: model.settings.skinLeakEnabled)
                Toggle(L("气嘴自然漏气"), isOn: $model.settings.nozzleLeakEnabled)
                SliderWithField(title: L("气嘴漏气速率"), value: $model.settings.nozzleLeakRateML,
                                range: 0.000001...100, suffix: "mL/s", enabled: model.settings.nozzleLeakEnabled)
                Picker(L("自动充气位置"), selection: $model.settings.autoInflatePlacement) {
                    Text(L("均匀")).tag(GasPlacement.uniform)
                    Text(L("气嘴")).tag(GasPlacement.nozzle)
                }
                SliderWithField(title: L("自动充气速率"), value: $model.settings.autoInflateRateML,
                                range: 0.000001...5000, suffix: "mL/s")
                SectionResetButton(model: model) { d, s in
                    s.skinLeakEnabled = d.skinLeakEnabled
                    s.skinLeakRateML = d.skinLeakRateML
                    s.nozzleLeakEnabled = d.nozzleLeakEnabled
                    s.nozzleLeakRateML = d.nozzleLeakRateML
                    s.autoInflatePlacement = d.autoInflatePlacement
                    s.autoInflateRateML = d.autoInflateRateML
                }
            }
            Section(L("退避与柔软程度")) {
                SliderWithField(title: L("窗口边界内缩（点）"), value: $model.settings.windowBoundsInset, range: 0...60)
                SliderWithField(title: L("最大挤压量（窗口）"), value: $model.settings.maxSqueeze, range: 0...100)
                // 与上面那条量的不是同一件事：上面是被压掉的宽度比例，这条是面积亏空。
                // 半进半出的气球宽度只被压掉一点点，却已经丢了一半面积（决策164、166）。
                SliderWithField(title: L("最大面积亏空（窗口）"), value: $model.settings.maxAreaDeficit, range: 0...100)
                SliderWithField(title: L("最大挤压量（气球之间）"), value: $model.settings.maxBalloonSqueeze, range: 0...100)
                SliderWithField(title: L("退避遮盖阈值"), value: $model.settings.retreatCoverage, range: 5...100, suffix: "%")
                Text(L("窗口盖住气球的这个比例时它就退避。另有一条无条件规则：窗口层可用面积装不下这些气球时全部退避。"))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                SliderWithField(title: L("单帧位移上限"), value: $model.settings.maxFrameDisplacementMM,
                                range: 1...1000, suffix: "mm")
                Text(L("只在退避换层之后的那零点几秒内生效：那一下气球还带着压强，松开时会一帧跳出去很远。调大即放宽，调到最大等于关掉。"))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle(L("允许向窗口后方退避"), isOn: $model.settings.retreatBehindEnabled)
                SliderWithField(title: L("窗口后方退避概率"), value: $model.settings.retreatBehindProbability, range: 0...100,
                                suffix: "%", enabled: model.settings.retreatBehindEnabled)
                Toggle(L("允许向窗口前方退避"), isOn: $model.settings.retreatFrontEnabled)
                // 两者都勾选时前方由后方实时算出，界面禁用但仍回填（需求4.1.4.3）
                SliderWithField(title: L("窗口前方退避概率"), value: $model.settings.retreatFrontProbability, range: 0...100,
                                suffix: "%",
                                enabled: model.settings.retreatFrontEnabled && !model.settings.retreatBehindEnabled)
                SliderWithField(title: L("全局气球柔软程度"), value: $model.settings.softness, range: 0...100)
                SectionResetButton(model: model) { d, s in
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
            Section(L("按压与拉扯")) {
                Picker(L("球皮手势"), selection: $model.settings.surfaceGestureStyle) {
                    Text(L("拉扯光标处的球皮")).tag(SurfaceGestureStyle.cursorPull)
                    Text(L("沿法向按压或拉扯")).tag(SurfaceGestureStyle.normalPress)
                }
                Text(model.settings.surfaceGestureStyle == .cursorPull
                     ? L("抓住按下时压住的那片球皮，之后鼠标移动就是把它拉向光标；往球里推是按压、往外拉是拉扯，不用再按shift。")
                     : L("力沿受力面法向，按住shift在向内按压与向外拉扯之间切换；受力面随光标移动重新选取。"))
                    .font(.callout).foregroundStyle(.secondary)
                SliderWithField(title: L("按压力度"), value: $model.settings.surfaceForceNewtons, range: 0...20, suffix: "N")
                SliderWithField(title: L("加力键倍率"), value: $model.settings.surfaceForceBoostMultiplier, range: 1...5, suffix: L("倍"))
                SliderWithField(title: L("受力面宽度"), value: $model.settings.surfaceForcePatchWidthMM, range: 1...500, suffix: "mm")
                SliderWithField(title: L("力度斜坡时长"), value: $model.settings.surfaceForceRampSeconds, range: 0...5, suffix: L("秒"))
                SliderWithField(title: L("最大内陷比例"), value: $model.settings.surfaceForceMaxDepthFraction, range: 0.05...0.9)
                SectionResetButton(model: model) { d, s in
                    s.surfaceGestureStyle = d.surfaceGestureStyle
                    s.surfaceForceNewtons = d.surfaceForceNewtons
                    s.surfaceForceBoostMultiplier = d.surfaceForceBoostMultiplier
                    s.surfaceForcePatchWidthMM = d.surfaceForcePatchWidthMM
                    s.surfaceForceRampSeconds = d.surfaceForceRampSeconds
                    s.surfaceForceMaxDepthFraction = d.surfaceForceMaxDepthFraction
                }
            }
            Section(L("鼠标修饰键")) {
                Text(L("左键一律是抓住；下面的修饰键决定按住左键时做什么。"))
                    .font(.callout).foregroundStyle(.secondary)
                ModifierComboRow(title: L("按压"), combo: $model.settings.interactionBindings.press)
                ModifierComboRow(title: L("拉扯"), combo: $model.settings.interactionBindings.pull)
                ModifierComboRow(title: L("加力"), combo: $model.settings.interactionBindings.boost)
                ModifierComboRow(title: L("充气一次"), combo: $model.settings.interactionBindings.inflateOnce)
                ModifierComboRow(title: L("放气一次"), combo: $model.settings.interactionBindings.deflateOnce)
                ModifierComboRow(title: L("右键菜单附加键"), combo: $model.settings.interactionBindings.contextMenu)
                if let clash = model.bindingConflict {
                    Text(clash).font(.callout).foregroundStyle(.orange)
                }
                SectionResetButton(model: model) { d, s in s.interactionBindings = d.interactionBindings }
            }
            Section(L("气球类型配置")) {
                // 子项2：全局尺寸modifier，放在类型配置最上方（需求方2026-09-17）
                SliderWithField(title: L("全局尺寸倍率"), value: $model.settings.globalSizeScale,
                                range: 0.25...4, suffix: L("倍"))
                Text(L("乘在每个类型的尺寸倍率之上；「默认气球大小」只决定基准，不再逐球生效。"))
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(BalloonShape.allCases, id: \.self) { shape in
                    Toggle(isOn: Binding(
                        get: { model.settings.enabledShapes.contains(shape) },
                        set: { on in
                            var set = model.settings.enabledShapes
                            if on { if !set.contains(shape) { set.append(shape) } } else { set.removeAll { $0 == shape } }
                            model.settings.enabledShapes = set.isEmpty ? [shape] : set
                        })) {
                        HStack {
                            Text("\(shape.displayName) (\(shape.rawValue))")
                            if !model.availableShapes.contains(shape) {
                                Text(L("缺少资产")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    SliderWithField(title: L("　尺寸倍率"), value: Binding(
                        get: { model.settings.shapeSizeScale[shape.rawValue] ?? 1.0 },
                        set: { model.settings.shapeSizeScale[shape.rawValue] = $0 }), range: 0.25...4, suffix: L("倍"))
                }
                SectionResetButton(model: model) { d, s in
                    s.globalSizeScale = d.globalSizeScale
                    s.enabledShapes = d.enabledShapes
                    s.shapeSizeScale = d.shapeSizeScale
                }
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

    private func removeAll() { NotificationCenter.default.post(name: SettingsModel.removeAllBalloons, object: nil) }
}

// MARK: - 物理配置（需求4.1.4.4）

struct PhysicsSettingsTab: View {
    @ObservedObject var model: SettingsModel

    /// 自定义气体的颜色标记取色（IF-5）。只给界面认人用，不参与任何物理。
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

    /// 米制字段在界面上用毫米（决策159）：平铺尺寸是几十毫米，用米填会是0.07这种数。
    private func mmBinding(_ path: WritableKeyPath<LatexProperties, Double>) -> Binding<Double> {
        Binding(get: { model.settings.latex[keyPath: path] * 1000 },
                set: { model.settings.latex[keyPath: path] = $0 * 1e-3 })
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    ValidatedDoubleField(title: L("环境重力"), value: $model.settings.gravity, range: -1000...1000, suffix: "m/s²")
                    Button(L("回到地球")) { model.settings.gravity = PhysicsConstants.standardGravity }
                }
                HStack {
                    ValidatedDoubleField(title: L("环境气压"), value: $model.settings.ambientPressure,
                                         range: 0...1e9, suffix: "Pa")
                    Button(L("回到地球")) { model.settings.ambientPressure = PhysicsConstants.standardAtmosphere }
                }
                Picker(L("环境气体类型"), selection: $model.settings.ambientMedium) {
                    ForEach(GasSpecies.allCases, id: \.self) { Text(L($0.displayName)).tag($0) }
                }
                SliderWithField(title: L("时间速度"), value: $model.settings.timeScalePercent, range: 0...1000, suffix: "%")
                SliderWithField(title: L("气球间摩擦力"), value: $model.settings.balloonFriction, range: 0...100)
                SliderWithField(title: L("窗口摩擦力"), value: $model.settings.windowFriction, range: 0...100)
                SectionResetButton(model: model) { d, s in
                    s.gravity = d.gravity
                    s.ambientPressure = d.ambientPressure
                    s.ambientMedium = d.ambientMedium
                    s.timeScalePercent = d.timeScalePercent
                    s.balloonFriction = d.balloonFriction
                    s.windowFriction = d.windowFriction
                }
            }
            Section(L("过渡")) {
                ValidatedDoubleField(title: L("大幅变更过渡时长"), value: $model.settings.majorChangeTransitionSeconds,
                                     range: 0.5...600, suffix: L("秒"))
                ValidatedDoubleField(title: L("单次充气平滑时长"), value: $model.settings.singlePuffSmoothingSeconds,
                                     range: 0...60, suffix: L("秒"))
                SectionResetButton(model: model) { d, s in
                    s.majorChangeTransitionSeconds = d.majorChangeTransitionSeconds
                    s.singlePuffSmoothingSeconds = d.singlePuffSmoothingSeconds
                }
            }
            Section(L("气体类型配置")) {
                Text(L("摩尔质量可改；改了立刻对所有气球生效（压差、浮力与喷流都读这个量）。"))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // 内置五种：只能改摩尔质量，不能删也不能改名（IPC协议、存档与设置键都认它们的名字）
                ForEach(GasSpecies.builtInDefinitions, id: \.id) { d in
                    let species = GasSpecies(rawValue: d.id) ?? .air
                    HStack {
                        Text(L(d.name)).frame(width: 110, alignment: .leading)
                        Text(d.isLiquid ? L("液体") : L("气体")).foregroundStyle(.secondary).frame(width: 48, alignment: .leading)
                        ValidatedDoubleField(title: L("摩尔质量"), value: Binding(
                            get: { model.settings.gasMolarMassGramsPerMole[d.id] ?? d.molarMass * 1000 },
                            set: { model.settings.gasMolarMassGramsPerMole[d.id] = $0 }),
                            range: 0.01...1000, suffix: "g/mol", showsTitle: false)
                        Text(String(format: L("出厂") + " %.2f", species.builtInMolarMass * 1000))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                SectionResetButton(model: model) { d, s in s.gasMolarMassGramsPerMole = d.gasMolarMassGramsPerMole }
            }
            Section(L("自定义气体")) {
                Text(L("名字就是标识：右键菜单、菜单栏与balloonctl的gas --species都用它。还有气球装着的气体不能删、也不能改名。"))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // 用下标做ForEach的身份：名字本身就是标识，拿它当id的话每敲一个字这一行就会被当成新行重建，
                // 输入框当场失去焦点（颜色页那边用的是稳定的UUID，这里没有这样一个东西）
                ForEach(model.settings.customGases.indices, id: \.self) { i in
                    let blocked = model.settings.customGasBlockingReason(at: i, inUse: model.gasSpeciesInUse())
                    let issue = model.settings.customGasNameIssue(at: i)
                    HStack {
                        TextField("", text: Binding(get: { model.settings.customGases[i].name },
                                                    set: { model.settings.customGases[i].name = $0 }))
                            .frame(width: 110)
                            .disabled(blocked != nil)
                        ValidatedDoubleField(title: L("摩尔质量"),
                                             value: $model.settings.customGases[i].molarMassGramsPerMole,
                                             range: 0.01...1000, suffix: "g/mol", showsTitle: false)
                        Toggle(L("颜色标记"), isOn: $model.settings.customGases[i].hasColorTag)
                        Button {
                            pickGasColor(at: i)
                        } label: {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color(.sRGB, red: model.settings.customGases[i].red,
                                            green: model.settings.customGases[i].green,
                                            blue: model.settings.customGases[i].blue, opacity: 1))
                                .frame(width: 32, height: 16)
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.4)))
                        }
                        .buttonStyle(.plain)
                        .disabled(!model.settings.customGases[i].hasColorTag)
                        // 按钮已经按`blocked`禁用了，这里再走一次模型层判据：真正的口径在模型里，
                        // 界面只是把它显示出来（禁用状态是照着上一帧快照算的，中间这一下气体可能又被用上了）
                        Button(L("删除")) { model.settings.removeCustomGas(at: i, inUse: model.gasSpeciesInUse()) }
                            .disabled(blocked != nil)
                        if let text = blocked ?? issue {
                            Text(L(text)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Button(L("新增气体")) { model.settings.addCustomGas() }
            }
            Section(L("光照")) {
                Toggle(L("气球之间的反射与透射光"), isOn: $model.settings.lightingEnabled)
                SliderWithField(title: L("散射光强度"), value: $model.settings.lightingGain, range: 0...1,
                                enabled: model.settings.lightingEnabled)
                SliderWithField(title: L("高光强度"), value: $model.settings.specularGain, range: 0...1)
                HStack {
                    Text(L("每只气球最大光照演算数量")).frame(width: 220, alignment: .leading)
                    ValidatedIntField(title: L("每只气球最大光照演算数量"),
                                      value: $model.settings.maxLightsPerBalloon, range: 0...8, suffix: L("只"))
                        .disabled(!model.settings.lightingEnabled)
                }
                Toggle(L("窗口参与光照计算"), isOn: $model.settings.windowsAsLightSources)
                    .disabled(!model.settings.lightingEnabled)
                Text(L("需要屏幕录制权限：低分辨率捕捉屏幕，取各窗口的平均颜色作为光源。"))
                    .font(.callout).foregroundStyle(.secondary)
                Toggle(L("窗口光照"), isOn: $model.settings.windowLighting)
                    .disabled(!model.settings.lightingEnabled)
                Text(L("把气球的颜色透射到窗口边缘，画在点击穿透的前方叠层上。"))
                    .font(.callout).foregroundStyle(.secondary)
                Toggle(L("EDR高光"), isOn: $model.settings.edrHighlightsEnabled)
                    .disabled(!model.settings.lightingEnabled)
                Text(L("需要HDR显示器；显示侧尚未实机验证，非HDR屏幕或显示器不支持时可能没有可见效果。"))
                    .font(.callout).foregroundStyle(.secondary)
                SectionResetButton(model: model) { d, s in
                    s.lightingEnabled = d.lightingEnabled
                    s.lightingGain = d.lightingGain
                    s.specularGain = d.specularGain
                    s.maxLightsPerBalloon = d.maxLightsPerBalloon
                    s.windowsAsLightSources = d.windowsAsLightSources
                    s.windowLighting = d.windowLighting
                    s.edrHighlightsEnabled = d.edrHighlightsEnabled
                }
            }
            Section(L("球皮拉伸性质")) {
                Text(L("出厂值是2.8 g的12英寸加厚气球实测标定。λ_std、λ_max与未拉伸厚度都由下面几项推出来；改动只对之后出生的气球生效，已有气球要重置才会采用新性质。"))
                    .font(.callout).foregroundStyle(.secondary)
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
                Text(String(format: L("推出：λ_std %.3f，λ_max %.3f，未拉伸厚度 %.3f mm"),
                            model.settings.latex.lambdaStd, model.settings.latex.lambdaMax,
                            model.settings.latex.unstretchedThickness * 1000))
                    .font(.callout).foregroundStyle(.secondary)
                SectionResetButton(model: model) { d, s in s.latex = d.latex }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 快捷键（需求4.1.4.5）

struct HotkeySettingsTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        // 分组并改用与其他页签一致的`Form`加`Section`（需求方2026-09-17需求3之五）：
        // 原来是一整条不分段的`List`，24个动作平铺，密度高且与别的面板长得不一样。
        // 「全局快捷键」原来在`Form`之外，于是它不随列表滚动、上方也没有分段间距
        // （需求方2026-09-17：「无需浮动，正常放在列表最上方即可」）。现在它就是列表的第一段。
        Form {
            Section {
                Toggle(L("全局快捷键"), isOn: $model.settings.globalHotkeys)
                Text(L("勾选后快捷键在任何应用中都响应。开启时会做一次冲突检查，冲突项在下方高亮，本次只注册未冲突的快捷键。"))
                    .font(.callout).foregroundStyle(.secondary)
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
                Section {
                    SectionResetButton(model: model) { d, s in
                        s.globalHotkeys = d.globalHotkeys
                        s.hotkeys = d.hotkeys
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

    /// 由`AppDelegate`在启动时接上：把命令发给世界，并提供当前已注册的形状。
    static var send: ([WorldCommand]) -> Void = { _ in }
    static var shapes: () -> [BalloonShape] = { [] }

    func makeNSView(context: Context) -> NSView { ClickView(preset: preset) }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? ClickView)?.preset = preset
    }

    final class ClickView: NSView {
        var preset: ColorPreset

        init(preset: ColorPreset) {
            self.preset = preset
            super.init(frame: .zero)
            toolTip = L("增加1个此颜色的气球")
        }
        required init?(coder: NSCoder) { nil }

        override func draw(_ dirtyRect: NSRect) {
            let symbol = NSImage(systemSymbolName: "plus.circle", accessibilityDescription: L("增加1个此颜色的气球"))
            symbol?.isTemplate = true
            let side = min(bounds.width, bounds.height) - 2
            let r = NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
            NSColor.secondaryLabelColor.set()
            symbol?.draw(in: r)
        }

        private func add(shape: BalloonShape?) {
            let available = AddOneBalloonButton.shapes()
            let s = shape ?? (available.isEmpty ? .round : available[Int.random(in: 0..<available.count)])
            AddOneBalloonButton.send([.addBalloon(shape: s, color: preset.balloonColor, count: 1)])
        }

        override func mouseDown(with event: NSEvent) { add(shape: nil) }

        override func rightMouseDown(with event: NSEvent) {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for shape in AddOneBalloonButton.shapes() {
                let item = NSMenuItem(title: L(shape.displayName), action: #selector(pick(_:)), keyEquivalent: "")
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
