import SwiftUI
import AppKit
import BalloonCore

// MARK: - 颜色配置（需求4.1.4.2）

struct ColorSettingsTab: View {
    @ObservedObject var model: SettingsModel
    @State private var selection: UUID?

    var body: some View {
        VStack(alignment: .leading) {
            Text("应用按这里配置的颜色给气球着色。指定透明度时只调整气球中间部分，轮廓边缘保持不透明。")
                .font(.callout).foregroundStyle(.secondary).padding(.horizontal)
            Table(of: Binding<ColorPreset>.self, selection: $selection) {
                TableColumn("颜色名称") { $item in
                    TextField("", text: Binding(get: { item.name },
                                                set: { item.name = String($0.prefix(100)) }))
                }
                TableColumn("预览") { $item in
                    Button {
                        pickColor(for: item.id)
                    } label: {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(.sRGB, red: item.red, green: item.green, blue: item.blue, opacity: item.alpha))
                            .frame(width: 44, height: 18)
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.4)))
                    }
                    .buttonStyle(.plain)
                }
                TableColumn("色值") { $item in
                    ColorValueField(preset: $item)
                }
                TableColumn("材质") { $item in
                    Picker("", selection: $item.material) {
                        Text("水晶").tag(BalloonMaterialKind.crystal)
                        Text("珠光").tag(BalloonMaterialKind.pearl)
                        Text("金属").tag(BalloonMaterialKind.metal)
                        Text("哑光").tag(BalloonMaterialKind.matte)
                    }
                    .labelsHidden()
                }
            } rows: {
                ForEach($model.settings.colors) { $item in
                    TableRow($item)
                }
            }
            HStack {
                Button("添加颜色") { addColor() }
                Button("移除") { removeSelected() }
                    .disabled(selection == nil || model.settings.colors.count <= 1)
                Spacer()
            }
            .padding([.horizontal, .bottom])
        }
    }

    /// 添加颜色后以明度加色相生成默认命名（需求4.1.4.2）。
    private func addColor() {
        let hue = Double.random(in: 0..<1)
        let brightness = Double.random(in: 0.55...0.95)
        let color = NSColor(hue: hue, saturation: 0.35, brightness: brightness, alpha: 1).usingColorSpace(.sRGB)!
        let preset = ColorPreset(name: ColorNaming.name(hue: hue, brightness: brightness),
                                 red: Double(color.redComponent), green: Double(color.greenComponent),
                                 blue: Double(color.blueComponent))
        model.settings.colors.append(preset)
    }

    private func removeSelected() {
        guard let selection else { return }
        model.settings.colors.removeAll { $0.id == selection }
        self.selection = nil
    }

    private func pickColor(for id: UUID) {
        ColorPickerBridge.shared.pick { color in
            guard let index = model.settings.colors.firstIndex(where: { $0.id == id }),
                  let rgb = color.usingColorSpace(.sRGB) else { return }
            model.settings.colors[index].red = Double(rgb.redComponent)
            model.settings.colors[index].green = Double(rgb.greenComponent)
            model.settings.colors[index].blue = Double(rgb.blueComponent)
            model.settings.colors[index].alpha = Double(rgb.alphaComponent)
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
        }
        text = ColorValueParser.format(preset)
    }
}

// MARK: - 气球配置（需求4.1.4.3）

struct BalloonSettingsTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                ValidatedIntField(title: "默认气球数量", value: $model.settings.defaultBalloonCount, range: 0...200, suffix: "只")
                ValidatedIntField(title: "最大气球数量", value: $model.settings.maxBalloonCount, range: 1...200, suffix: "只")
                Toggle("启动时重置气球数量", isOn: $model.settings.resetCountOnLaunch)
                Toggle("启动时随机气球颜色", isOn: $model.settings.randomColorOnLaunch)
                Toggle("启动时随机气球类型", isOn: $model.settings.randomShapeOnLaunch)
                Picker("气球大小单位", selection: $model.settings.sizeUnit) {
                    Text("占屏幕宽度的百分比").tag(BalloonSizeUnit.percentOfScreenWidth)
                }
                ValidatedDoubleField(title: "默认气球大小", value: $model.settings.defaultBalloonSizePercent,
                                     range: 0.1...100, suffix: "%", format: "%.2f")
            }
            Section("气量") {
                Toggle("启用过充", isOn: $model.settings.allowOverInflation)
                ValidatedDoubleField(title: "过充恢复时间", value: $model.settings.overInflationRecoverySeconds,
                                     range: 0...86400, suffix: "秒（0表示不恢复）", format: "%g")
                Picker("过充恢复位置", selection: $model.settings.overInflationRecoveryLocation) {
                    Text("球皮（均匀漏气）").tag(RecoveryLocation.skin)
                    Text("气嘴（有气体矢量）").tag(RecoveryLocation.nozzle)
                }
                ValidatedDoubleField(title: "单次充气量", value: $model.settings.singleInflateVolumeML,
                                     range: 0.000001...1e6, suffix: "mL")
                ValidatedDoubleField(title: "单次放气量", value: $model.settings.singleDeflateVolumeML,
                                     range: 0.000001...1e6, suffix: "mL")
                Picker("充气位置", selection: $model.settings.inflatePlacement) {
                    Text("气嘴").tag(GasPlacement.nozzle)
                    Text("鼠标位置").tag(GasPlacement.cursor)
                    Text("均匀").tag(GasPlacement.uniform)
                }
                Picker("放气位置", selection: $model.settings.deflatePlacement) {
                    Text("气嘴（凭空移除气体）").tag(DeflatePlacement.nozzleRemove)
                    Text("气嘴（向外放气）").tag(DeflatePlacement.nozzleVent)
                    Text("鼠标位置").tag(DeflatePlacement.cursor)
                    Text("均匀").tag(DeflatePlacement.uniform)
                }
                Toggle("充气时自动打结", isOn: $model.settings.autoTieOnInflate)
            }
            Section("漏气与自动充气") {
                Toggle("球皮自然漏气", isOn: $model.settings.skinLeakEnabled)
                SliderWithField(title: "球皮漏气速率", value: $model.settings.skinLeakRateML,
                                range: 0.000001...100, suffix: "mL/s", enabled: model.settings.skinLeakEnabled)
                Toggle("气嘴自然漏气", isOn: $model.settings.nozzleLeakEnabled)
                SliderWithField(title: "气嘴漏气速率", value: $model.settings.nozzleLeakRateML,
                                range: 0.000001...100, suffix: "mL/s", enabled: model.settings.nozzleLeakEnabled)
                Picker("自动充气位置", selection: $model.settings.autoInflatePlacement) {
                    Text("均匀").tag(GasPlacement.uniform)
                    Text("气嘴").tag(GasPlacement.nozzle)
                }
                SliderWithField(title: "自动充气速率", value: $model.settings.autoInflateRateML,
                                range: 0.000001...5000, suffix: "mL/s")
            }
            Section("退避与柔软程度") {
                SliderWithField(title: "最大挤压量", value: $model.settings.maxSqueeze, range: 0...100)
                Toggle("允许向窗口后方退避", isOn: $model.settings.retreatBehindEnabled)
                SliderWithField(title: "窗口后方退避概率", value: $model.settings.retreatBehindProbability, range: 0...100,
                                suffix: "%", enabled: model.settings.retreatBehindEnabled)
                Toggle("允许向窗口前方退避", isOn: $model.settings.retreatFrontEnabled)
                // 两者都勾选时前方由后方实时算出，界面禁用但仍回填（需求4.1.4.3）
                SliderWithField(title: "窗口前方退避概率", value: $model.settings.retreatFrontProbability, range: 0...100,
                                suffix: "%",
                                enabled: model.settings.retreatFrontEnabled && !model.settings.retreatBehindEnabled)
                SliderWithField(title: "全局气球柔软程度", value: $model.settings.softness, range: 0...100)
            }
            Section("按压与拉扯") {
                SliderWithField(title: "按压力度", value: $model.settings.surfaceForceNewtons, range: 0...20, suffix: "N")
                SliderWithField(title: "加力键倍率", value: $model.settings.surfaceForceBoostMultiplier, range: 1...5, suffix: "倍")
                SliderWithField(title: "受力面宽度", value: $model.settings.surfaceForcePatchWidthMM, range: 1...500, suffix: "mm")
                SliderWithField(title: "力度斜坡时长", value: $model.settings.surfaceForceRampSeconds, range: 0...5, suffix: "秒")
                SliderWithField(title: "最大内陷比例", value: $model.settings.surfaceForceMaxDepthFraction, range: 0.05...0.9)
            }
            Section {
                HStack {
                    Button("增加1只气球") { model.send([.addBalloon(shape: randomShape(), color: randomColor(), count: 1)]) }
                    Button("移除所有气球") { model.send([]) ; removeAll() }
                    Spacer()
                }
            }
            Section("气球类型配置") {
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
                                Text("缺少资产").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    SliderWithField(title: "　尺寸倍率", value: Binding(
                        get: { model.settings.shapeSizeScale[shape.rawValue] ?? 1.0 },
                        set: { model.settings.shapeSizeScale[shape.rawValue] = $0 }), range: 0.25...4, suffix: "倍")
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

    var body: some View {
        Form {
            Section {
                HStack {
                    ValidatedDoubleField(title: "环境重力", value: $model.settings.gravity, range: -1000...1000, suffix: "m/s²")
                    Button("回到地球") { model.settings.gravity = PhysicsConstants.standardGravity }
                }
                HStack {
                    ValidatedDoubleField(title: "环境气压", value: $model.settings.ambientPressure,
                                         range: 0...1e9, suffix: "Pa")
                    Button("回到地球") { model.settings.ambientPressure = PhysicsConstants.standardAtmosphere }
                }
                Picker("环境气体类型", selection: $model.settings.ambientMedium) {
                    ForEach(GasSpecies.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                SliderWithField(title: "时间速度", value: $model.settings.timeScalePercent, range: 0...1000, suffix: "%")
                SliderWithField(title: "气球间摩擦力", value: $model.settings.balloonFriction, range: 0...100)
                SliderWithField(title: "窗口摩擦力", value: $model.settings.windowFriction, range: 0...100)
            }
            Section("过渡") {
                ValidatedDoubleField(title: "大幅变更过渡时长", value: $model.settings.majorChangeTransitionSeconds,
                                     range: 0.5...600, suffix: "秒")
                ValidatedDoubleField(title: "单次充气平滑时长", value: $model.settings.singlePuffSmoothingSeconds,
                                     range: 0...60, suffix: "秒")
            }
            Section("气体类型配置") {
                Text("当前版本提供下列内置气体与液体，参数由物理常数表给出；自定义气体待后续迭代（见口径清单Q46）。")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(GasSpecies.allCases, id: \.self) { species in
                    HStack {
                        Text(species.displayName).frame(width: 120, alignment: .leading)
                        Text(species.isLiquid ? "液体" : "气体").foregroundStyle(.secondary).frame(width: 60, alignment: .leading)
                        Text(String(format: "摩尔质量 %.2f g/mol", species.molarMass * 1000))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("球皮拉伸性质") {
                Text("使用标定后的默认值（2.8 g的12英寸加厚气球）；自定义曲线待后续迭代加入绘图工具。")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - 快捷键（需求4.1.4.5）

struct HotkeySettingsTab: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading) {
            Toggle("全局快捷键", isOn: $model.settings.globalHotkeys)
                .padding(.horizontal)
            Text("勾选后快捷键在任何应用中都响应。开启时会做一次冲突检查，冲突项在下方高亮，本次只注册未冲突的快捷键。")
                .font(.callout).foregroundStyle(.secondary).padding(.horizontal)
            List {
                ForEach(HotkeyAction.allCases, id: \.self) { action in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(action.displayName)
                            if let note = action.note {
                                Text(note).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if model.conflicts.contains(action) {
                            Text("冲突").font(.caption).foregroundStyle(.orange)
                        }
                        HotkeyRecorderView(binding: Binding(
                            get: { model.settings.hotkeys[action.rawValue] },
                            set: { model.settings.hotkeys[action.rawValue] = $0 }))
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
}
