import Foundation
import BalloonCore

/// 应用语言（需求4.1.4.1）。
enum AppLanguage: String, Codable, CaseIterable {
    case system, zh, en, ja
}

/// 气球大小单位（需求4.1.4.3当前只列出一种）。
enum BalloonSizeUnit: String, Codable, CaseIterable {
    /// 逻辑分辨率占屏幕宽度的百分比。
    case percentOfScreenWidth
}

/// 球皮材质（需求4.1.4.2）。渲染用；P7光照落地前只影响高光强度。
enum BalloonMaterialKind: String, Codable, CaseIterable {
    case crystal, pearl, metal, matte
}

/// 气球花纹（决策162，需求方2026-09-17确认）。**与材质正交**：
/// 珠光、哑光、金属、水晶是表面处理（工厂配方与表面粗糙度），玛瑙、彩云是花纹
/// （浸胶时多色乳胶混流，改的是球皮里的体色分布）。工艺上是不同工序，
/// 市面上确实有「哑光玛瑙」「珠光玛瑙」，所以它们不能挤在一个单选里。
/// 彩云就是多色玛瑙，中文商品名里两个词常常并列出现（「加厚玛瑙彩云气球」）。
enum BalloonPatternKind: String, Codable, CaseIterable {
    case none, agate, cloud
}

/// 性能警报后行为（需求4.1.4.1）。
enum PerformanceAction: String, Codable, CaseIterable {
    /// 暂停（同右键菜单）。
    case pause
    /// 减速：整个场景的模拟时间减半，渲染、捕获、演算频率也减半，可多次触发（Q65）。
    case slowDown
    /// 中止：关闭渲染窗口释放内存，只留主进程与设置窗口。
    case suspendRender
    /// 退出。
    case quit
    /// 无：性能警报后什么都不执行（第三十批第19条）。警报本身的通知（`performanceAlertNotify`）
    /// 不受这一项影响，仍按原开关走；只是到期后不再触发任何动作。新增case、旧存档没有这个
    /// 取值时`init(from:)`按缺省的`.pause`回退（老字段不受影响），持久化因此向后兼容。
    case none
}

/// 窗口追踪模式（Q31）。需求方2026-09-15确认默认用事件模式。
enum TrackingModeSetting: String, Codable, CaseIterable {
    case auto, event, polling
}

/// 热压力「从哪一档开始」（`docs/power-saving-design.md`§4新增待办二）。
/// `ProcessInfo.ThermalState`本身不是`Codable`（系统枚举），这里自己包一层能持久化的版本，
/// 使用处按需要换算成`ProcessInfo.ThermalState`（`SettingsStore.powerPolicy`）。
enum ThermalStartLevel: String, Codable, CaseIterable {
    case serious, critical

    var processInfoValue: ProcessInfo.ThermalState {
        switch self {
        case .serious: return .serious
        case .critical: return .critical
        }
    }
}

/// 节能模式启用时的「四选一」行为（`docs/power-saving-design.md`§5，需求方定案单选而不是并列勾选）。
enum EnergySavingBehavior: String, Codable, CaseIterable {
    /// 降低速率：展开三个数字框（渲染fps/演算Hz/捕获Hz）。
    case reduced
    /// 冻结当前状态：画面停在最后一帧，一切计算停止。
    case freeze
    /// 冻结并隐藏：同上，另把覆盖层隐藏。
    case freezeHidden
    /// 释放所有资源：退出渲染、销毁表面、丢弃世界（界面文案「等同于重新启动一次应用」，§7第1点）。
    case release

    /// 到`PowerGovernor.PowerLevel`的映射——`PowerGovernor.swift`因此不需要认识`AppSettings`。
    var powerLevel: PowerLevel {
        switch self {
        case .reduced: return .reduced
        case .freeze: return .frozen
        case .freezeHidden: return .frozenHidden
        case .release: return .released
        }
    }
}

/// 窗口障碍物过滤（Q32）：哪些窗口参与物理。自身表面始终排除。
struct WindowObstacleFilter: Codable, Equatable {
    /// 普通应用窗口。
    var normalWindows = true
    /// 浮动窗口（面板、工具窗）。
    var floatingWindows = true
    /// 桌面图标层与桌面部件。
    var desktopWidgets = false
    /// 全屏窗口。
    var fullScreenWindows = false
    /// 菜单与系统UI（**不含Dock**，Dock自决策157起单列）。
    var systemUI = false
    /// Dock（需求方2026-09-17需求3之一：「把Dock拆成单独开关」）。
    /// 默认开：Dock是屏幕上最显眼的常驻元素，需求方明确要求气球能与它交互，
    /// 包括自动隐藏时被唤起或收回的那一下——追踪线程每帧读窗口表，Dock滑入滑出时
    /// 它的矩形在动，扫掠逻辑照常生效。
    var dock = true

    init() {}

    /// 缺字段回退（决策157）：合成的Codable**要求每个键都在**，属性默认值救不了解码。
    /// 直接加`dock`会让老配置里的`windowObstacleFilter`整份解不出来，再被
    /// `AppSettings.init(from:)`的`try?`吞掉、退回全套默认——用户自己调过的过滤开关就全没了。
    /// 这是`ColorPreset`（决策153）踩过的同一个坑。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = WindowObstacleFilter()
        normalWindows = try c.decodeIfPresent(Bool.self, forKey: .normalWindows) ?? d.normalWindows
        floatingWindows = try c.decodeIfPresent(Bool.self, forKey: .floatingWindows) ?? d.floatingWindows
        desktopWidgets = try c.decodeIfPresent(Bool.self, forKey: .desktopWidgets) ?? d.desktopWidgets
        fullScreenWindows = try c.decodeIfPresent(Bool.self, forKey: .fullScreenWindows) ?? d.fullScreenWindows
        systemUI = try c.decodeIfPresent(Bool.self, forKey: .systemUI) ?? d.systemUI
        // 老配置没有这个键，按新默认（开）处理：需求方要的就是「Dock要与气球有交互」
        dock = try c.decodeIfPresent(Bool.self, forKey: .dock) ?? d.dock
    }
}

/// 一种用户自定义的气体（IF-5，需求方2026-09-17需求6「气体类型配置」里的「新增气体种类」）。
///
/// **名字就是标识**：`balloonctl gas --species <名字>`、存档里的气体名、核心注册表的键用的都是它。
/// 因此改名等价于「删掉一种、新增一种」，界面上在它还被气球用着时既不让改名也不让删
/// （判据见`AppSettings.customGasBlockingReason`），免得核心里留下悬空的气体标识。
struct CustomGas: Codable, Equatable {
    /// 名字（同时是标识）。去首尾空白、长度≤40、不能与内置五种或别的自定义气体重名。
    var name: String
    /// 摩尔质量，g/mol（界面口径；映射到物理时乘1e-3）。
    var molarMassGramsPerMole: Double
    /// 颜色标记（只给界面认人用，不参与物理，也不是气球的颜色）。
    var hasColorTag: Bool
    var red: Double
    var green: Double
    var blue: Double

    init(name: String, molarMassGramsPerMole: Double, hasColorTag: Bool = false,
         red: Double = 0.55, green: Double = 0.72, blue: Double = 0.88) {
        self.name = name
        self.molarMassGramsPerMole = molarMassGramsPerMole
        self.hasColorTag = hasColorTag
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// 缺字段回退（同`ColorPreset`的理由）：合成的`Codable`要求每个键都在，属性默认值救不了解码，
    /// 少一个键会让整份`customGases`解不出来、又被`AppSettings.init(from:)`的`try?`吞掉。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        molarMassGramsPerMole = try c.decodeIfPresent(Double.self, forKey: .molarMassGramsPerMole) ?? 28.97
        hasColorTag = try c.decodeIfPresent(Bool.self, forKey: .hasColorTag) ?? false
        red = try c.decodeIfPresent(Double.self, forKey: .red) ?? 0.55
        green = try c.decodeIfPresent(Double.self, forKey: .green) ?? 0.72
        blue = try c.decodeIfPresent(Double.self, forKey: .blue) ?? 0.88
    }

    /// 核心注册表用的定义（摩尔质量换算成kg/mol）。
    var definition: GasDefinition {
        GasDefinition(id: name.trimmingCharacters(in: .whitespacesAndNewlines),
                      name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                      molarMass: molarMassGramsPerMole * 1e-3,
                      isLiquid: false,
                      colorTag: hasColorTag ? GasColorTag(red: red, green: green, blue: blue) : nil)
    }
}

extension AppSettings {
    /// 自定义气体名字的毛病（IF-5）；nil表示可用。**模型层判据**，界面只负责把它显示出来。
    func customGasNameIssue(at index: Int) -> String? {
        guard customGases.indices.contains(index) else { return nil }
        let name = customGases[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "名字不能为空" }
        if GasSpecies.builtInDefinitions.contains(where: { $0.id == name }) { return "与内置气体重名" }
        for (i, g) in customGases.enumerated()
        where i != index && g.name.trimmingCharacters(in: .whitespacesAndNewlines) == name {
            return "与另一种自定义气体重名"
        }
        return nil
    }

    /// 不能删除（也不能改名）的理由（IF-5）；nil表示可以。`inUse`是世界里还装着的气体名。
    ///
    /// 编排者定的口径：**禁止删除仍被使用的气体**。删掉还在用的气体会让核心里留下一个
    /// 谁都查不到定义的标识，主内容物、摩尔质量与菜单勾选全都对不上人。
    func customGasBlockingReason(at index: Int, inUse: Set<String>) -> String? {
        guard customGases.indices.contains(index) else { return nil }
        let name = customGases[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
        if inUse.contains(name) { return "还有气球装着这种气体" }
        if ambientMedium.rawValue == name { return "正被用作环境介质" }
        return nil
    }

    /// 删除一种自定义气体；仍被使用时拒绝并返回理由（IF-5）。
    @discardableResult
    mutating func removeCustomGas(at index: Int, inUse: Set<String>) -> String? {
        guard customGases.indices.contains(index) else { return nil }
        if let reason = customGasBlockingReason(at: index, inUse: inUse) { return reason }
        customGases.remove(at: index)
        return nil
    }

    /// A view edits the draft locally; only a complete accepted name becomes a gas ID.
    @discardableResult
    mutating func renameCustomGas(at index: Int, to draft: String, inUse: Set<String>) -> String? {
        guard customGases.indices.contains(index) else { return nil }
        let name = String(draft.prefix(40)).trimmingCharacters(in: .whitespacesAndNewlines)
        let accepted = customGases[index].name
        if name == accepted.trimmingCharacters(in: .whitespacesAndNewlines) { return nil }
        if let reason = customGasBlockingReason(at: index, inUse: inUse) { return reason }
        customGases[index].name = name
        if let reason = customGasNameIssue(at: index) {
            customGases[index].name = accepted
            return reason
        }
        return nil
    }

    /// 新增一种自定义气体，名字自动避开已有的（IF-5）。
    mutating func addCustomGas() {
        let taken = Set(GasSpecies.builtInDefinitions.map { $0.id })
            .union(customGases.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) })
        var name = L("新气体")
        var n = 2
        while taken.contains(name) {
            name = L("新气体") + "\(n)"
            n += 1
        }
        customGases.append(CustomGas(name: name, molarMassGramsPerMole: 28.97))
    }
}

enum ColorPresetTintLinkError: Error {
    case ambiguousName
}

extension AppSettings {
    /// Keep a live balloon's stored random tint index stable: a deleted
    /// candidate falls through to the next available color in list order.
    mutating func removeColorPresetKeepingTintLinks(_ id: UUID) {
        guard let index = colors.firstIndex(where: { $0.id == id }) else { return }
        let name = colors.remove(at: index).name
        guard !colors.contains(where: { $0.name == name }) else { return }
        for (shape, saved) in shapeOverlays {
            var overlay = saved
            for i in overlay.slots.indices {
                guard case var .randomList(candidates) = overlay.slots[i].tint,
                      candidates.contains(.preset(name)) else { continue }
                if var next = candidates.first(where: { $0 != .preset(name) }) {
                    for j in candidates.indices.reversed() {
                        if candidates[j] == .preset(name) { candidates[j] = next }
                        else { next = candidates[j] }
                    }
                    overlay.slots[i].tint = .randomList(candidates)
                } else {
                    overlay.slots[i].tint = .followBalloon(lighten: 0.3)
                }
            }
            if overlay != saved { shapeOverlays[shape] = overlay }
        }
    }

    /// The saved tint format links by name and resolves the first matching
    /// preset. Preserve those links in the same settings edit as a rename.
    mutating func updateColorPresetKeepingTintLinks(_ edited: ColorPreset) throws {
        guard let index = colors.firstIndex(where: { $0.id == edited.id }), colors[index] != edited else { return }
        let oldName = colors[index].name
        let newName = edited.name
        guard oldName != newName else { colors[index] = edited; return }

        let followsOld = colors.first { $0.name == oldName }?.id == edited.id
        let priorNewID = colors.first { $0.name == newName }?.id
        var next = self
        next.colors[index] = edited
        let newID = next.colors.first { $0.name == newName }?.id
        for (shape, saved) in shapeOverlays {
            var overlay = saved
            for i in overlay.slots.indices {
                guard case let .randomList(candidates) = overlay.slots[i].tint else { continue }
                let updated = try candidates.map { candidate -> OverlayTintCandidate in
                    guard case let .preset(name) = candidate else { return candidate }
                    if name == oldName, followsOld {
                        guard newID == edited.id else { throw ColorPresetTintLinkError.ambiguousName }
                        return .preset(newName)
                    }
                    // A duplicate name must not quietly change another tint's source.
                    if name == newName, let priorNewID, newID != priorNewID {
                        throw ColorPresetTintLinkError.ambiguousName
                    }
                    return candidate
                }
                if updated != candidates { overlay.slots[i].tint = .randomList(updated) }
            }
            if overlay != saved { next.shapeOverlays[shape] = overlay }
        }
        self = next
    }
}

/// 一条颜色配置（需求4.1.4.2）。
struct ColorPreset: Codable, Equatable, Identifiable {
    var id = UUID()
    /// 用户可改的名称，长度≤100。
    var name: String
    /// sRGB分量[0,1]与透明度。透明度只作用于气球中间部分（需求4.1.4.2），轮廓边缘保持不透明。
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double
    var material: BalloonMaterialKind
    /// 花纹（决策162）。与`material`正交，可自由组合。
    var pattern: BalloonPatternKind
    /// 名称是不是用户自己起的（决策153，需求方2026-09-16）。
    /// 自动生成的名称在色值改动后要跟着重算，用户自己改过的就不再动。
    /// 出厂预设的名称是手写的（「暖黄」不是任何算法能生成的），所以一律算用户命名。
    var nameIsCustom: Bool

    init(id: UUID = UUID(), name: String, red: Double, green: Double, blue: Double,
         alpha: Double = 1.0, material: BalloonMaterialKind = .crystal,
         pattern: BalloonPatternKind = .none, nameIsCustom: Bool = true) {
        self.id = id
        self.name = name
        self.nameIsCustom = nameIsCustom
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
        self.material = material
        self.pattern = pattern
    }

    /// 缺字段回退（决策153）：合成的Codable**要求每个键都在**，属性默认值救不了解码。
    /// 老配置里没有`nameIsCustom`，若直接用合成实现，整份`colors`解不出来，
    /// 又会被`AppSettings.init(from:)`的`try?`吞掉，用户的全部颜色配置就没了
    /// （`InteractionBindings`至今还留着同一个隐患，加字段前务必先补这个）。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        red = try c.decode(Double.self, forKey: .red)
        green = try c.decode(Double.self, forKey: .green)
        blue = try c.decode(Double.self, forKey: .blue)
        alpha = try c.decodeIfPresent(Double.self, forKey: .alpha) ?? 1.0
        material = try c.decodeIfPresent(BalloonMaterialKind.self, forKey: .material) ?? .crystal
        pattern = try c.decodeIfPresent(BalloonPatternKind.self, forKey: .pattern) ?? .none
        // 老配置里的名称一律当作用户命名：分不清是手起的还是自动生成的，
        // 保守起见不去动它，免得用户下次调色时名字突然变了
        nameIsCustom = try c.decodeIfPresent(Bool.self, forKey: .nameIsCustom) ?? true
    }

    /// 改完色值之后按新的色相与明度重算名称；用户自己命名过的不动（需求方2026-09-16，决策153）。
    mutating func refreshNameIfAutomatic() {
        guard !nameIsCustom else { return }
        // 不用NSColor：这个文件是纯模型层、不引AppKit。HSB的色相与明度换算就几行。
        let maxC = Swift.max(red, Swift.max(green, blue))
        let minC = Swift.min(red, Swift.min(green, blue))
        let delta = maxC - minC
        var hue = 0.0
        if delta > 1e-9 {
            if maxC == red { hue = (green - blue) / delta }
            else if maxC == green { hue = 2 + (blue - red) / delta }
            else { hue = 4 + (red - green) / delta }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        name = ColorNaming.name(hue: hue, brightness: maxC)
    }

    /// 传给世界与渲染的颜色。`key`用名称，保证快照里能回指到这条配置。
    var balloonColor: BalloonColor {
        BalloonColor(key: name, red: red, green: green, blue: blue, alpha: alpha,
                     material: material.rawValue, pattern: pattern.rawValue)
    }

    /// 默认三色（需求4.1.4.2「默认颜色为当前素材库中的3种颜色」）。色相沿用素材库的青、粉、暖黄，
    /// 但饱和度与明度按需求方2026-09-16的意见提高：素材库原色（#BBDDE3、#E6BBCD、#E3D9C6）饱和度只有一成多，
    /// 经球皮的厚度透明度与边缘压暗之后在屏幕上显得灰暗。
    /// 首发时的出厂三色（素材库原色）。迁移时用它判断「用户有没有改过颜色」。
    static let legacyDefaults: [(Double, Double, Double)] = [
        (0xBB / 255.0, 0xDD / 255.0, 0xE3 / 255.0),
        (0xE6 / 255.0, 0xBB / 255.0, 0xCD / 255.0),
        (0xE3 / 255.0, 0xD9 / 255.0, 0xC6 / 255.0)
    ]

    /// 这批颜色是否原封不动就是首发的出厂三色。
    static func matchesLegacyDefaults(_ colors: [ColorPreset]) -> Bool {
        guard colors.count == legacyDefaults.count else { return false }
        for (c, old) in zip(colors, legacyDefaults) {
            if abs(c.red - old.0) > 1e-6 || abs(c.green - old.1) > 1e-6 || abs(c.blue - old.2) > 1e-6 {
                return false
            }
        }
        return true
    }

    /// 后四色由需求方2026-09-16追加：蓝、紫、红，以及`#39c5bb`的色相。
    /// 取值口径是「照现有三色的饱和度与明度」：三色的HSB均值为饱和度0.546、明度0.975，
    /// 色相分别取蓝220度、紫275度、红0度、青绿175.7度（`#39c5bb`实测色相）。
    /// 青绿没叫「青色」是因为前面已经有一个，命名表里175.7度也落在青色那一档。
    /// 需求方2026-09-16追加四色之前的出厂三色。迁移时用它判断「用户有没有增删改过颜色表」。
    static func matchesThreeColourDefaults(_ colors: [ColorPreset]) -> Bool {
        let three = Array(ColorPreset.defaults.prefix(3))
        guard colors.count == three.count else { return false }
        for (c, d) in zip(colors, three) {
            if abs(c.red - d.red) > 1e-6 || abs(c.green - d.green) > 1e-6 || abs(c.blue - d.blue) > 1e-6 {
                return false
            }
        }
        return true
    }

    static let defaults: [ColorPreset] = [
        ColorPreset(name: "青色", red: 0x5C / 255.0, green: 0xD2 / 255.0, blue: 0xEC / 255.0),
        ColorPreset(name: "粉色", red: 0xFF / 255.0, green: 0x92 / 255.0, blue: 0xBE / 255.0),
        ColorPreset(name: "暖黄", red: 0xFF / 255.0, green: 0xD1 / 255.0, blue: 0x66 / 255.0),
        ColorPreset(name: "蓝色", red: 0x71 / 255.0, green: 0x9E / 255.0, blue: 0xF9 / 255.0),
        ColorPreset(name: "紫色", red: 0xC0 / 255.0, green: 0x71 / 255.0, blue: 0xF9 / 255.0),
        ColorPreset(name: "红色", red: 0xF9 / 255.0, green: 0x71 / 255.0, blue: 0x71 / 255.0),
        ColorPreset(name: "青绿", red: 0x71 / 255.0, green: 0xF9 / 255.0, blue: 0xEF / 255.0)
    ]
}

/// 可绑定快捷键的动作（需求4.1.4.5逐项，默认全部留空）。
enum HotkeyAction: String, Codable, CaseIterable {
    case addRandomBalloon
    case addSelectedCountBalloons
    case removeRandomBalloon
    case removeSelectedBalloons
    case inflateRandomOnce
    case inflateSelectedOnce
    case inflateSelectedToStandard
    case inflateAllToStandard
    case inflateRandomToMax
    case inflateSelectedToMax
    case inflateAllToMax
    case deflateRandomOnce
    case deflateSelectedOnce
    case connectSelected
    case bindSelectedForever
    case disconnectAll
    case disconnectAllBalloonToBalloon
    case disconnectAllBalloonToWindow
    case openRandomNozzle
    case openSelectedNozzle
    case openAllNozzles
    case autoInflateRandom
    case autoInflateSelected
    case autoInflateAll
}

/// 一个快捷键绑定。`keyCode`为虚拟键码，`modifiers`为`NSEvent.ModifierFlags.rawValue`的子集。
struct HotkeyBinding: Codable, Equatable {
    var keyCode: UInt16
    var modifiers: UInt
}

/// 持久化的触摸板压力校准状态（R05–R07）。仅保存标定范围与用户偏好；非法项在 `clamped()` 中过滤。
struct PersistedPressureCalibration: Codable, Equatable {
    var enabled: Bool = false
    var ranges: [Int: StageRange] = [:]
    var multiplier: Double = 1.0

    init(enabled: Bool = false, ranges: [Int: StageRange] = [:], multiplier: Double = 1.0) {
        self.enabled = enabled
        self.ranges = ranges
        self.multiplier = multiplier
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        ranges = try c.decodeIfPresent([Int: StageRange].self, forKey: .ranges) ?? [:]
        multiplier = try c.decodeIfPresent(Double.self, forKey: .multiplier) ?? 1.0
    }
}

/// 应用层设置（需求4.1.4五个页签）。物理相关字段经`SettingsStore.physicsSettings`换算成`PhysicsSettings`。
/// 全部字段都有默认值，且`Codable`解码时缺字段回退到默认值，因此旧配置文件可以直接读。
struct AppSettings: Codable, Equatable {
    /// 配置结构版本。**新增一条「需要改写已有配置」的默认值时要加一版**，并在`SettingsStore`里写迁移：
    /// 只改结构体里的默认值对已经存过盘的用户不生效（默认气球尺寸缩小30%时就踩到过，界面上仍是旧值）。
    /// 1：首发。2：默认气球尺寸在1:8基础上整体缩小30%。3：预设颜色提高饱和度与明度（均为需求方2026-09-16）。
    /// 4：渐进阻力深度口径由0.45收到0.20（决策144）。5：球皮手势默认改为「拉扯光标处的点」（决策152）。
    /// 6：出厂预设颜色由三色扩到七色（决策153）。7：过充恢复拆成独立开关（决策157）。
    /// 8：把被`clamped()`钉在下限0.1%的「默认气球大小」放回哨兵值重新回填（决策183，0.10.0 的显示回归）。
    /// 9：Q65把旧的「只降频」改为放慢模拟时间，新默认性能动作改为减速。
    /// 10：按压力度默认5 N改为30 N、允许范围0到20 N改为0到50 N（用户2026-12-06）。
    /// 11：重置外接大屏留下的非0.1步进自动回填过小默认气球百分比；旧的自动暂停性能动作迁移为减速。
    /// 12：气球尺寸改为按逻辑分辨率缩放（不再依赖外接显示器物理尺寸mm）；重置旧版非0.1步进自动回填值。
    static let currentSchemaVersion = 12
    var schemaVersion = AppSettings.currentSchemaVersion

    // MARK: 通用
    var launchAtLogin = false
    var showDockIcon = false
    var showMenuBarIcon = true
    var language: AppLanguage = .system
    /// 最大渲染帧率，1到1000，默认60（需求方2026-09-15：60 Hz为基准与默认）。
    var maxRenderFPS = 60
    /// 窗口捕获频率，1到1000，默认60。
    var captureHz = 60
    /// 物理演算频率，1到1000，默认60。
    var physicsHz = 60
    /// 仅在主显示器上渲染与演算（需求方2026-09-16追加，默认开）：关掉后其他显示器才加入渲染范围，
    /// 此时「多显示器行为」的五种模式才真正起作用。
    var mainDisplayOnly = true
    var multiDisplayMode: BoundaryMode = .hard
    /// 「选定显示器」模式下参与的显示器ID；空表示全部。
    var selectedDisplayIDs: [Int] = []
    var performanceAlertNotify = true
    /// 性能警报缓冲时间，秒，≥0，默认5。
    var performanceAlertBufferSeconds = 5
    var performanceActionNotify = true
    var performanceAction: PerformanceAction = .slowDown
    /// Q65：2.x世界的孤岛休眠偏好。当前1.x世界不消费，且静止阈值未定，不能实际启用。
    var balloonSleepEnabled = true
    var balloonSleepAfterSeconds: Double = 3.0
    /// 启动时自动检查新版本（每日最多一次）。
    var autoCheckUpdates = true
    /// 窗口追踪模式（Q31，默认采用低开销、零延迟的轮询模式）。
    var trackingMode: TrackingModeSetting = .polling
    /// 窗口障碍物过滤（Q32）。
    var windowObstacleFilter = WindowObstacleFilter()

    // MARK: 节能设置（`docs/power-saving-design.md`§6，排期批三）
    //
    // 命名前缀区分两组独立的机制（方案§1「全局节能逻辑」与「节能模式」是两件事，见方案§6理由1）：
    // `powerSaving*`是"空闲时自动节能"总开关下的逐项开关（默认全部true=与批一二行为逐位相同，
    // 用户可感知不到）；`energySaving*`是"节能模式"（用户可感知，默认全部关闭/三个触发默认关）。

    /// 「空闲时自动节能」总开关（§6顶层）：关闭时下面六个子开关全部不生效
    /// （`AppDelegate.reevaluatePower()`在写`PowerGovernor.State`前会先跟这个总开关相与）。
    var idlePowerSavingEnabled = true
    /// 「没有气球时暂停」。
    var powerSavingNoBalloonsEnabled = true
    /// 「锁屏或显示器休眠时暂停」。
    var powerSavingScreenLockEnabled = true
    /// 「有窗口铺满屏幕时暂停」（§2，判据见`FullscreenPauseEvaluator`；R141路线已接线）。
    var powerSavingFullscreenEnabled = true
    /// 「气球静止时降低演算频率」。
    var powerSavingQuietMotionEnabled = true
    /// 「切到其他Space时暂停渲染」。
    var powerSavingSpaceHiddenEnabled = true
    /// 「设备发热时降低速率」，默认**关**（§4/新增待办二定案）。
    var powerSavingThermalEnabled = false
    /// 热压力「温度阈值」，摄氏度，默认85（需求方2026-09-18变更：改为用户输入明确的温度数值）。
    /// 依据与范围见`PowerPolicy.thermalThresholdCelsius`；`clamped()`夹到40到110。
    var powerSavingThermalThresholdCelsius: Double = 85
    /// 温度降到「阈值减去该值」以下才释放降速，摄氏度，默认2，范围0到10。
    var thermalReleaseHysteresisCelsius: Double = 2
    /// 热压力**回退档**：本机读不到温度时沿用的`ProcessInfo.thermalState`起始档，默认`.serious`。
    /// 2026-09-18变更前它是主判据（「从哪一档开始」），变更后降级成回退，字段保留、**不改名**，
    /// 旧配置文件里存的值继续有效（schemaVersion因此不升）。
    var powerSavingThermalStartLevel: ThermalStartLevel = .serious
    /// 热压力「持续多久才生效」，秒，默认30（新增待办二定案）。
    var powerSavingThermalPersistenceSeconds: Double = 30
    /// 「气球静止」判据的持续时间阈值，秒（§3，默认2，与`QuietMotionDetector`原先写死的
    /// 编排者口径一致——开放成设置项不改变默认行为）。
    var quietMotionPersistenceSeconds: Double = 2.0

    /// 「立即启用」（节能模式手动触发，菜单栏「节能模式」勾选镜像它）。
    var energySavingModeManualEnabled = false
    /// 「使用电池时自动启用」（菜单栏第二项镜像它）。
    var energySavingModeOnBatteryEnabled = false
    /// 「系统低电量模式时自动启用」。
    var energySavingModeLowPowerEnabled = false
    /// 启用时的行为（§5单选）。
    var energySavingBehavior: EnergySavingBehavior = .reduced
    /// D2：由目标应用单独触发的节能来源，不复用手动/电池/低电量共用行为。
    var applicationEnergySavingTargetBundleIdentifiers: [String] = []
    var applicationEnergySavingBehavior: EnergySavingBehavior = .reduced
    /// 默认最后目标退出时停用。关闭后，检测到目标运行即持久保留到手动解除。
    var applicationEnergySourceAutoDeactivate = true
    var applicationEnergySourceRetained = false
    /// 「降低速率」展开的三个数字框，默认15/20/10（§5建议值）。
    var energySavingReducedRenderFPS = 15
    var energySavingReducedPhysicsHz = 20
    var energySavingReducedCaptureHz = 10
    /// 「降低速率」附带的三项降级，**每项默认关**，用户手动开启（§5/定案）。
    var energySavingReducedDisableLighting = false
    var energySavingReducedLowerSubdivision = false
    var energySavingReducedFixedSweep = false

    // MARK: 颜色
    var colors: [ColorPreset] = ColorPreset.defaults

    // MARK: 图案（需求1下半部分）
    /// 导入的图案图像库（批次1，决策176，`PatternImageLibrary.swift`）。
    /// **补批次1遗留的接入缺口**：批次1做出了`PatternImage`／`PatternImageLibrary`本身，
    /// 但没有把库的元数据挂到`AppSettings`上——`name`（用户可改）、`isMonochrome`等统计量
    /// 不是从PNG文件本身能全部推回来的（`name`尤其不能），不挂在这里就没地方持久化。
    /// 图案批次4需要这份库来解析生成时的选择，本批次一并补上。
    var patternImages: [PatternImage] = []
    /// 逐气球类型的图案配置，键为`BalloonShape.rawValue`（图案批次4，方案§5.1）。
    var shapeOverlays: [String: ShapeOverlayConfig] = [:]
    /// 弧面映射强度（决策167）：与花纹共用同一个开关（方案§3.4）。批次5把它从
    /// `BalloonRenderer.patternCurvature`那个静态量开放成设置项，默认值就是原来的静态量初值，
    /// 因此新装的这批用户看到的行为与批次4之前逐位相同。`settingsChanged`里同步回渲染器。
    var patternCurvature: Double = 1.0
    /// 墨的遮盖力（Q50需求方定案的初值0.75，代理定的，需要实机再看一眼）。默认值同样取原静态量
    /// `BalloonRenderer.overlayInkCoverage`。
    var overlayInkCoverage: Double = 0.75
    /// 墨随拉伸淡出的系数（Q50，与花纹同口径）。默认值取原静态量`BalloonRenderer.overlayStretchFade`。
    var overlayStretchFade: Double = 0.35
    /// 一只气球最多叠几层图案。
    ///
    /// **方案§5.1原文写的是1到8，这里开放成1到4**：`BalloonRenderer.Uniforms`的
    /// `overlayPlacement`/`overlayShape`/`overlayTint`三个字段都是定长4元组（决策178：
    /// 「必须是定长元组，不能用数组」），渲染路径物理上只能处理4层，界面上给到8只会出现
    /// 「调到5层，第5层永远不生效」这种查不出原因的偶发问题。真要撑到8层需要同时改
    /// `Uniforms`布局与MSL的循环展开，是比这一批更大的改动，留给以后。默认值取原静态量
    /// `OverlayResolver.defaultMaxLayers`（=4）。
    var maxOverlayLayers: Int = 4

    // MARK: 气球
    /// 默认气球数量，≥0，默认3。超过最大数量时静默截断。
    var defaultBalloonCount = 3
    /// 最大气球数量，1到200，默认20。
    var maxBalloonCount = 20
    /// 启动时重置气球数量；不勾选时从上次退出的快照恢复。
    var resetCountOnLaunch = true
    var randomColorOnLaunch = true
    var randomShapeOnLaunch = true
    var sizeUnit: BalloonSizeUnit = .percentOfScreenWidth
    /// 默认气球大小：占屏幕宽度的百分比。默认值由1:8显示比例反推（`SettingsStore.defaultBalloonSizePercent`）。
    var defaultBalloonSizePercent: Double = 0
    var allowOverInflation = true
    /// 过充恢复：从极限回到标准所需秒数，0表示不恢复（Q40需求方确认改用秒数输入）。默认60 s。
    /// 过充是否会自行恢复（需求方2026-09-17需求3之三：原来靠「恢复时间为0」表达关闭，不直观）。
    var overInflationRecoveryEnabled = true
    var overInflationRecoverySeconds: Double = 60
    var overInflationRecoveryLocation: RecoveryLocation = .skin
    /// 单次充气量，mL。
    var singleInflateVolumeML: Double = 771.12
    /// 单次放气量，mL。
    var singleDeflateVolumeML: Double = 771.12
    /// 是否在快照中计算并显示液体水位。
    var liquidSurfaceVisible = true
    var inflatePlacement: GasPlacement = .nozzle
    var deflatePlacement: DeflatePlacement = .nozzleRemove
    var skinLeakEnabled = false
    /// 球皮自然漏气速率，mL/s。
    var skinLeakRateML: Double = 4.28
    var nozzleLeakEnabled = false
    var nozzleLeakRateML: Double = 4.28
    var autoInflatePlacement: GasPlacement = .nozzle
    /// 自动充气速率，mL/s。
    var autoInflateRateML: Double = 514.08
    var continuousInflationMaxMultiplier: Double = 1
    /// 自动充气持续到极限（MAX）为止；关闭时停在标准状态。默认开启。
    var autoInflateToMax = true
    /// 窗口边界内缩，点（需求方2026-09-16）：系统给的窗口边界含一圈透明的阴影留白，
    /// 内缩之后接触才发生在看得见的边缘上。0为按系统边界原样用。
    var windowBoundsInset: Double = 0
    /// 最大挤压量，0到100。
    var maxSqueeze: Double = 50
    /// 「被压扁」退避的面积亏空滑块（决策166，需求方2026-09-17要求做成可调）。100表示这一条不触发退避。
    var maxAreaDeficit: Double = 45
    /// 气球之间的最大挤压量，0到100（需求方2026-09-16）：与窗口挤压分开，
    /// 拖动时球撞球本来就该先变形，用同一阈值会让它过早退避。100表示球间挤压永不退避。
    var maxBalloonSqueeze: Double = 80
    /// 退避的窗口遮盖阈值，0到100（需求方2026-09-16）：窗口盖住一只气球这个比例时它就退避。
    var retreatCoverage: Double = 90
    /// 单帧位移上限，毫米/帧（决策181）。只在退避换层后的限速窗口内生效，60 Hz下40 mm/帧等效2.4 m/s。
    /// 界面用毫米是因为需求方看的就是「一帧跳了多远」；内核那边是米（`PhysicsSettings.maxFrameDisplacement`）。
    var maxFrameDisplacementMM: Double = 40
    var retreatBehindEnabled = true
    var retreatBehindProbability: Double = 90
    var retreatFrontEnabled = true
    var retreatFrontProbability: Double = 10
    /// 全局气球柔软程度，0到100。
    var softness: Double = 50
    /// 充气时自动打结（决策71）。
    var autoTieOnInflate = true
    /// 启用的气球类型；空表示全部启用。
    var enabledShapes: [BalloonShape] = BalloonShape.allCases
    /// 按形状的尺寸倍率（Q41），键为`BalloonShape.rawValue`，范围0.25到4。
    var shapeSizeScale: [String: Double] = [:]
    /// Q71：每种形状的新球颈部柔软度默认值；缺省50。已有气球保留出生时继承的值。
    var shapeNeckSoftnessDefault: [String: Double] = [:]

    // MARK: 物理
    /// 环境重力，m/s²，允许负值。
    var gravity: Double = PhysicsConstants.standardGravity
    /// 环境气压，Pa，≥0。
    var ambientPressure: Double = PhysicsConstants.standardAtmosphere
    var ambientMedium: GasSpecies = .air
    /// 时间速度，百分比，0到1000。
    var timeScalePercent: Double = 100
    /// 气球间摩擦力，0到100。
    var balloonFriction: Double = 80
    /// 窗口摩擦力，0到100。
    var windowFriction: Double = 60
    /// 大幅变更过渡时长，s（架构5节新增设置项），最低0.5。
    var majorChangeTransitionSeconds: Double = 0.5
    /// 单次充气平滑时长，s（架构5节新增设置项），可为0。
    var singlePuffSmoothingSeconds: Double = 0.1

    // MARK: 按压与拉扯（需求方2026-09-15的交互澄清，默认值见决策76、79、91；力度默认与范围见用户2026-12-06）
    /// 1倍力度的外力大小，N。0到50。默认30 N：App的球皮局部很硬，5 N在Round最宽处只压进0.2 mm；
    /// 30 N约1.3 mm、加力键1.5倍约2 mm。上限50 N是现有物理下结口不起折的上限（App世界实测，七个形状、
    /// 按压／拉扯／光标两向，50 N都无折、70 N起拉扯时结口出现1到2 mm的折）。见`PhysicsSettings.surfaceForceNewtons`。
    var surfaceForceNewtons: Double = 30.0
    /// 加力键的力度倍率，1到5。
    var surfaceForceBoostMultiplier: Double = 1.5
    /// 受力面宽度，mm（约三指并拢）。
    var surfaceForcePatchWidthMM: Double = 60
    /// 力度斜坡时长，s：力不是瞬时加满。
    var surfaceForceRampSeconds: Double = 0.15
    /// 内陷或外凸的深度上限，相对受力点到质心的初始距离，0到0.9。
    /// 渐进阻力的深度口径（决策144）：0.20，需求方2026-09-16要求加重「逐渐脱离拖拽」的机制。
    var surfaceForceMaxDepthFraction: Double = 0.20
    /// 球皮拉伸性质（需求方2026-09-17需求6）。默认值就是2026-09-14的实测标定。
    var latex = LatexProperties()
    /// Editor library only; never bound to live or future balloon physics in this stage.
    var materialCurves = MaterialCurveLibrary.empty
    /// 逐气体摩尔质量覆盖（需求方2026-09-17需求6），g/mol。键为`GasSpecies.rawValue`；
    /// 界面用g/mol、映射到物理时换算成kg/mol。缺省或非法时用出厂值。
    /// **只给内置五种用**：自定义气体的摩尔质量直接存在`customGases`里，
    /// 否则改名之后这张表里会留下一条对不上人的孤儿记录。
    var gasMolarMassGramsPerMole: [String: Double] = [:]
    /// 用户自定义的气体（IF-5）。空表示只有内置五种。
    var customGases: [CustomGas] = []
    /// 全局尺寸倍率（需求方2026-09-17需求3之二）。乘在每个类型的`shapeSizeScale`之上。
    /// 原来「默认气球大小」那一项被锁在0.10%且**不生效**，现在它只作为基准口径，逐球缩放由这里给。
    var globalSizeScale: Double = 1.0
    /// 球皮手势（决策152，需求方2026-09-16「command+左键按压改成选项」）。
    /// `cursorPull`是新默认：抓住光标按下时压住的那片球皮，之后鼠标移动就是把它拉向光标，
    /// 方向隐含在光标怎么走里，因此这一档下shift不再切换按压与拉扯。
    var surfaceGestureStyle: SurfaceGestureStyle = .cursorPull
    var pressureModePreference: PressureMode = .depthPress
    var pressureCalibration: PersistedPressureCalibration = .init()
    /// Q62：2.x移动输入是否允许气球随迎风阻力转向；缺键与出厂默认均为允许。
    var allowRotationWhileMoving = true
    /// Q62：2.x抓取输入是否允许气球绕抓取点自转；缺键与出厂默认均为允许。
    var allowSpinWhileGrabbed = true
    /// 鼠标交互的修饰键绑定（决策76、84、86）。
    var interactionBindings = InteractionBindings()

    // MARK: 光照（需求4.2.3.3，P7）
    /// 气球之间的反射与透射光。默认开。
    var lightingEnabled = true
    /// 散射光强度倍率，0到1。0.5对应实际散射增益0.18（需求方2026-09-16实测的合适值）。
    var lightingGain: Double = 0.5
    /// 镜面高光强度倍率，0到1（需求方2026-09-16：与散射分开控制）。
    var specularGain: Double = 0.45
    /// 每只气球上最多参与光照演算的光源数，0到8。需求要求实测后给默认值：
    /// 本机60只时GPU无差别（0.178对0.182 ms），CPU每帧装配1.14到1.62 ms，取4为默认。
    var maxLightsPerBalloon = 4
    /// 高级：窗口参与光照计算（低分辨率屏幕捕捉，把窗口当作光源）。默认关。
    var windowsAsLightSources = false
    /// 窗口光源的强度倍率（第三十批第13条，需求方：即使浅色窗口也不明显，除了调高默认值
    /// 还要加一个倍率滑块）。范围0.5到6，默认5（`WindowLightSampler.lights`按这个值放大
    /// 窗口光的`intensity`，见该类型文档注释里的实测表）。**只影响窗口光**，不改
    /// `lightingGain`/`maxLightsPerBalloon`：那两项是气球间散射光与窗口光共用的总闸，
    /// 调它们会连带改变气球互相打光的观感，不是需求方要的「只加窗口光的份量」。
    var windowLightingMultiplier: Double = 5.0
    /// 高级：窗口光照（气球颜色透射到窗口边缘）。默认关。
    var windowLighting = false
    /// EDR高光（需求方2026-09-16排队，决策184渲染侧待办）：开启后镜面高光可以亮过白色上限，
    /// 像素格式改用`.rgba16Float`并让`CAMetalLayer`打开`wantsExtendedDynamicRangeContent`。
    /// **默认关**：显示侧（透明覆盖窗口合成到桌面时头空间是否保留、非HDR屏上的实际表现）
    /// 今晚没有屏幕可看、无法实机验证，1.0.0前要交给需求方在真机上确认，不能冒「覆盖窗口变黑」的险。
    var edrHighlightsEnabled = false
    /// 高光微闪（Sparkle，R21）：在镜面与轮廓高光区域叠加细腻的程序化微闪亮点。默认关。
    var sparkleHighlightsEnabled = false

    // MARK: 快捷键
    var globalHotkeys = false
    var hotkeys: [String: HotkeyBinding] = [:]

    init() {}

    /// 缺字段回退到默认值：设置项会随版本增加，旧配置文件必须仍可读。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var d = AppSettings()
        func get<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            do { return try c.decodeIfPresent(T.self, forKey: key) ?? fallback }
            catch {
                (decoder.userInfo[.settingsDecodeIssues] as? SettingsDecodeIssues)?.fields.append(key.stringValue)
                return fallback
            }
        }
        // 缺这个键说明是首发时存的配置，按1处理，交给`SettingsStore`迁移
        d.schemaVersion = get(.schemaVersion, 1)
        d.launchAtLogin = get(.launchAtLogin, d.launchAtLogin)
        d.showDockIcon = get(.showDockIcon, d.showDockIcon)
        d.showMenuBarIcon = get(.showMenuBarIcon, d.showMenuBarIcon)
        d.language = get(.language, d.language)
        d.maxRenderFPS = get(.maxRenderFPS, d.maxRenderFPS)
        d.captureHz = get(.captureHz, d.captureHz)
        d.physicsHz = get(.physicsHz, d.physicsHz)
        d.mainDisplayOnly = get(.mainDisplayOnly, d.mainDisplayOnly)
        d.multiDisplayMode = get(.multiDisplayMode, d.multiDisplayMode)
        d.selectedDisplayIDs = get(.selectedDisplayIDs, d.selectedDisplayIDs)
        d.performanceAlertNotify = get(.performanceAlertNotify, d.performanceAlertNotify)
        d.performanceAlertBufferSeconds = get(.performanceAlertBufferSeconds, d.performanceAlertBufferSeconds)
        d.performanceActionNotify = get(.performanceActionNotify, d.performanceActionNotify)
        d.performanceAction = get(.performanceAction, d.performanceAction)
        d.balloonSleepEnabled = get(.balloonSleepEnabled, d.balloonSleepEnabled)
        d.balloonSleepAfterSeconds = get(.balloonSleepAfterSeconds, d.balloonSleepAfterSeconds)
        d.autoCheckUpdates = get(.autoCheckUpdates, d.autoCheckUpdates)
        d.trackingMode = get(.trackingMode, d.trackingMode)
        d.windowObstacleFilter = get(.windowObstacleFilter, d.windowObstacleFilter)
        d.idlePowerSavingEnabled = get(.idlePowerSavingEnabled, d.idlePowerSavingEnabled)
        d.powerSavingNoBalloonsEnabled = get(.powerSavingNoBalloonsEnabled, d.powerSavingNoBalloonsEnabled)
        d.powerSavingScreenLockEnabled = get(.powerSavingScreenLockEnabled, d.powerSavingScreenLockEnabled)
        d.powerSavingFullscreenEnabled = get(.powerSavingFullscreenEnabled, d.powerSavingFullscreenEnabled)
        d.powerSavingQuietMotionEnabled = get(.powerSavingQuietMotionEnabled, d.powerSavingQuietMotionEnabled)
        d.powerSavingSpaceHiddenEnabled = get(.powerSavingSpaceHiddenEnabled, d.powerSavingSpaceHiddenEnabled)
        d.powerSavingThermalEnabled = get(.powerSavingThermalEnabled, d.powerSavingThermalEnabled)
        d.powerSavingThermalThresholdCelsius = get(.powerSavingThermalThresholdCelsius, d.powerSavingThermalThresholdCelsius)
        d.thermalReleaseHysteresisCelsius = get(.thermalReleaseHysteresisCelsius, d.thermalReleaseHysteresisCelsius)
        d.powerSavingThermalStartLevel = get(.powerSavingThermalStartLevel, d.powerSavingThermalStartLevel)
        d.powerSavingThermalPersistenceSeconds = get(.powerSavingThermalPersistenceSeconds, d.powerSavingThermalPersistenceSeconds)
        d.quietMotionPersistenceSeconds = get(.quietMotionPersistenceSeconds, d.quietMotionPersistenceSeconds)
        d.energySavingModeManualEnabled = get(.energySavingModeManualEnabled, d.energySavingModeManualEnabled)
        d.energySavingModeOnBatteryEnabled = get(.energySavingModeOnBatteryEnabled, d.energySavingModeOnBatteryEnabled)
        d.energySavingModeLowPowerEnabled = get(.energySavingModeLowPowerEnabled, d.energySavingModeLowPowerEnabled)
        d.energySavingBehavior = get(.energySavingBehavior, d.energySavingBehavior)
        d.applicationEnergySavingTargetBundleIdentifiers = get(.applicationEnergySavingTargetBundleIdentifiers, d.applicationEnergySavingTargetBundleIdentifiers)
        d.applicationEnergySavingBehavior = get(.applicationEnergySavingBehavior, d.applicationEnergySavingBehavior)
        d.applicationEnergySourceAutoDeactivate = get(.applicationEnergySourceAutoDeactivate, d.applicationEnergySourceAutoDeactivate)
        d.applicationEnergySourceRetained = get(.applicationEnergySourceRetained, d.applicationEnergySourceRetained)
        d.energySavingReducedRenderFPS = get(.energySavingReducedRenderFPS, d.energySavingReducedRenderFPS)
        d.energySavingReducedPhysicsHz = get(.energySavingReducedPhysicsHz, d.energySavingReducedPhysicsHz)
        d.energySavingReducedCaptureHz = get(.energySavingReducedCaptureHz, d.energySavingReducedCaptureHz)
        d.energySavingReducedDisableLighting = get(.energySavingReducedDisableLighting, d.energySavingReducedDisableLighting)
        d.energySavingReducedLowerSubdivision = get(.energySavingReducedLowerSubdivision, d.energySavingReducedLowerSubdivision)
        d.energySavingReducedFixedSweep = get(.energySavingReducedFixedSweep, d.energySavingReducedFixedSweep)
        d.colors = get(.colors, d.colors)
        d.patternImages = get(.patternImages, d.patternImages)
        d.shapeOverlays = get(.shapeOverlays, d.shapeOverlays)
        d.patternCurvature = get(.patternCurvature, d.patternCurvature)
        d.overlayInkCoverage = get(.overlayInkCoverage, d.overlayInkCoverage)
        d.overlayStretchFade = get(.overlayStretchFade, d.overlayStretchFade)
        d.maxOverlayLayers = get(.maxOverlayLayers, d.maxOverlayLayers)
        d.defaultBalloonCount = get(.defaultBalloonCount, d.defaultBalloonCount)
        d.maxBalloonCount = get(.maxBalloonCount, d.maxBalloonCount)
        d.resetCountOnLaunch = get(.resetCountOnLaunch, d.resetCountOnLaunch)
        d.randomColorOnLaunch = get(.randomColorOnLaunch, d.randomColorOnLaunch)
        d.randomShapeOnLaunch = get(.randomShapeOnLaunch, d.randomShapeOnLaunch)
        d.sizeUnit = get(.sizeUnit, d.sizeUnit)
        d.defaultBalloonSizePercent = get(.defaultBalloonSizePercent, d.defaultBalloonSizePercent)
        d.allowOverInflation = get(.allowOverInflation, d.allowOverInflation)
        d.overInflationRecoveryEnabled = get(.overInflationRecoveryEnabled, d.overInflationRecoveryEnabled)
        d.overInflationRecoverySeconds = get(.overInflationRecoverySeconds, d.overInflationRecoverySeconds)
        d.overInflationRecoveryLocation = get(.overInflationRecoveryLocation, d.overInflationRecoveryLocation)
        d.singleInflateVolumeML = get(.singleInflateVolumeML, d.singleInflateVolumeML)
        d.singleDeflateVolumeML = get(.singleDeflateVolumeML, d.singleDeflateVolumeML)
        d.liquidSurfaceVisible = get(.liquidSurfaceVisible, d.liquidSurfaceVisible)
        d.inflatePlacement = get(.inflatePlacement, d.inflatePlacement)
        d.deflatePlacement = get(.deflatePlacement, d.deflatePlacement)
        d.skinLeakEnabled = get(.skinLeakEnabled, d.skinLeakEnabled)
        d.skinLeakRateML = get(.skinLeakRateML, d.skinLeakRateML)
        d.nozzleLeakEnabled = get(.nozzleLeakEnabled, d.nozzleLeakEnabled)
        d.nozzleLeakRateML = get(.nozzleLeakRateML, d.nozzleLeakRateML)
        d.autoInflatePlacement = get(.autoInflatePlacement, d.autoInflatePlacement)
        d.autoInflateRateML = get(.autoInflateRateML, d.autoInflateRateML)
        d.continuousInflationMaxMultiplier = get(.continuousInflationMaxMultiplier, d.continuousInflationMaxMultiplier)
        d.autoInflateToMax = get(.autoInflateToMax, d.autoInflateToMax)
        d.windowBoundsInset = get(.windowBoundsInset, d.windowBoundsInset)
        d.maxSqueeze = get(.maxSqueeze, d.maxSqueeze)
        d.maxAreaDeficit = get(.maxAreaDeficit, d.maxAreaDeficit)
        d.maxBalloonSqueeze = get(.maxBalloonSqueeze, d.maxBalloonSqueeze)
        d.retreatCoverage = get(.retreatCoverage, d.retreatCoverage)
        d.maxFrameDisplacementMM = get(.maxFrameDisplacementMM, d.maxFrameDisplacementMM)
        d.retreatBehindEnabled = get(.retreatBehindEnabled, d.retreatBehindEnabled)
        d.retreatBehindProbability = get(.retreatBehindProbability, d.retreatBehindProbability)
        d.retreatFrontEnabled = get(.retreatFrontEnabled, d.retreatFrontEnabled)
        d.retreatFrontProbability = get(.retreatFrontProbability, d.retreatFrontProbability)
        d.softness = get(.softness, d.softness)
        d.autoTieOnInflate = get(.autoTieOnInflate, d.autoTieOnInflate)
        d.enabledShapes = get(.enabledShapes, d.enabledShapes)
        d.shapeSizeScale = get(.shapeSizeScale, d.shapeSizeScale)
        d.shapeNeckSoftnessDefault = get(.shapeNeckSoftnessDefault, d.shapeNeckSoftnessDefault)
        d.gravity = get(.gravity, d.gravity)
        d.ambientPressure = get(.ambientPressure, d.ambientPressure)
        d.ambientMedium = get(.ambientMedium, d.ambientMedium)
        d.timeScalePercent = get(.timeScalePercent, d.timeScalePercent)
        d.balloonFriction = get(.balloonFriction, d.balloonFriction)
        d.windowFriction = get(.windowFriction, d.windowFriction)
        d.majorChangeTransitionSeconds = get(.majorChangeTransitionSeconds, d.majorChangeTransitionSeconds)
        d.singlePuffSmoothingSeconds = get(.singlePuffSmoothingSeconds, d.singlePuffSmoothingSeconds)
        d.lightingEnabled = get(.lightingEnabled, d.lightingEnabled)
        d.lightingGain = get(.lightingGain, d.lightingGain)
        d.specularGain = get(.specularGain, d.specularGain)
        d.maxLightsPerBalloon = get(.maxLightsPerBalloon, d.maxLightsPerBalloon)
        d.windowsAsLightSources = get(.windowsAsLightSources, d.windowsAsLightSources)
        d.windowLightingMultiplier = get(.windowLightingMultiplier, d.windowLightingMultiplier)
        d.windowLighting = get(.windowLighting, d.windowLighting)
        d.edrHighlightsEnabled = get(.edrHighlightsEnabled, d.edrHighlightsEnabled)
        d.sparkleHighlightsEnabled = get(.sparkleHighlightsEnabled, d.sparkleHighlightsEnabled)
        d.surfaceForceNewtons = get(.surfaceForceNewtons, d.surfaceForceNewtons)
        d.surfaceForceBoostMultiplier = get(.surfaceForceBoostMultiplier, d.surfaceForceBoostMultiplier)
        d.surfaceForcePatchWidthMM = get(.surfaceForcePatchWidthMM, d.surfaceForcePatchWidthMM)
        d.surfaceForceRampSeconds = get(.surfaceForceRampSeconds, d.surfaceForceRampSeconds)
        d.surfaceForceMaxDepthFraction = get(.surfaceForceMaxDepthFraction, d.surfaceForceMaxDepthFraction)
        d.latex = get(.latex, d.latex)
        // A curve library this build cannot read must not make every other
        // setting unreadable. The stored bytes stay in the settings record.
        d.materialCurves = get(.materialCurves, d.materialCurves)
        if (try? d.materialCurves.savedData()) == nil { d.materialCurves = .empty }
        d.gasMolarMassGramsPerMole = get(.gasMolarMassGramsPerMole, d.gasMolarMassGramsPerMole)
        d.customGases = get(.customGases, d.customGases)
        d.globalSizeScale = get(.globalSizeScale, d.globalSizeScale)
        d.surfaceGestureStyle = get(.surfaceGestureStyle, d.surfaceGestureStyle)
        d.pressureModePreference = get(.pressureModePreference, d.pressureModePreference)
        d.pressureCalibration = get(.pressureCalibration, d.pressureCalibration)
        d.allowRotationWhileMoving = get(.allowRotationWhileMoving, d.allowRotationWhileMoving)
        d.allowSpinWhileGrabbed = get(.allowSpinWhileGrabbed, d.allowSpinWhileGrabbed)
        d.interactionBindings = get(.interactionBindings, d.interactionBindings)
        d.globalHotkeys = get(.globalHotkeys, d.globalHotkeys)
        d.hotkeys = get(.hotkeys, d.hotkeys)
        self = d.clamped()
    }

    /// 全部数值字段夹到合法范围。读配置文件与接受输入后都要走一遍。
    func clamped() -> AppSettings {
        var s = self
        s.maxRenderFPS = min(max(s.maxRenderFPS, 1), 1000)
        s.captureHz = min(max(s.captureHz, 1), 1000)
        s.physicsHz = min(max(s.physicsHz, 1), 1000)
        s.performanceAlertBufferSeconds = max(s.performanceAlertBufferSeconds, 0)
        s.balloonSleepAfterSeconds = s.balloonSleepAfterSeconds.isFinite
            ? min(max(s.balloonSleepAfterSeconds, 0.5), 60) : 3.0
        s.powerSavingThermalPersistenceSeconds = max(s.powerSavingThermalPersistenceSeconds, 0)
        // 温度阈值夹到40到110：低于40的阈值在室温下就长期成立（等于把降速变成常开），
        // 高于110已经越过常见的硬件保护温度，设了也不会先于系统降频生效。
        s.powerSavingThermalThresholdCelsius = min(max(s.powerSavingThermalThresholdCelsius, 40), 110)
        s.thermalReleaseHysteresisCelsius = min(max(s.thermalReleaseHysteresisCelsius, 0), 10)
        s.quietMotionPersistenceSeconds = min(max(s.quietMotionPersistenceSeconds, 0.1), 3600)
        s.applicationEnergySavingTargetBundleIdentifiers = ApplicationEnergyTargets.normalized(
            s.applicationEnergySavingTargetBundleIdentifiers, ownBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        if s.applicationEnergySavingTargetBundleIdentifiers.isEmpty || s.applicationEnergySourceAutoDeactivate {
            s.applicationEnergySourceRetained = false
        }
        s.energySavingReducedRenderFPS = min(max(s.energySavingReducedRenderFPS, 1), 1000)
        s.energySavingReducedPhysicsHz = min(max(s.energySavingReducedPhysicsHz, 1), 1000)
        s.energySavingReducedCaptureHz = min(max(s.energySavingReducedCaptureHz, 1), 1000)
        s.maxBalloonCount = min(max(s.maxBalloonCount, 1), 200)
        s.defaultBalloonCount = max(s.defaultBalloonCount, 0)
        s.overInflationRecoverySeconds = max(s.overInflationRecoverySeconds, 0.01)
        s.singleInflateVolumeML = max(s.singleInflateVolumeML, 1e-6)
        s.singleDeflateVolumeML = max(s.singleDeflateVolumeML, 1e-6)
        s.skinLeakRateML = max(s.skinLeakRateML, 1e-6)
        s.nozzleLeakRateML = max(s.nozzleLeakRateML, 1e-6)
        s.autoInflateRateML = max(s.autoInflateRateML, 1e-6)
        s.continuousInflationMaxMultiplier = PhysicsSettings.checkedInflationMultiplier(s.continuousInflationMaxMultiplier)
        s.windowBoundsInset = min(max(s.windowBoundsInset, 0), 60)
        s.maxSqueeze = min(max(s.maxSqueeze, 0), 100)
        s.maxAreaDeficit = min(max(s.maxAreaDeficit, 0), 100)
        s.maxBalloonSqueeze = min(max(s.maxBalloonSqueeze, 0), 100)
        s.retreatCoverage = min(max(s.retreatCoverage, 5), 100)
        s.maxFrameDisplacementMM = min(max(s.maxFrameDisplacementMM, 1), 1000)
        s.retreatBehindProbability = min(max(s.retreatBehindProbability, 0), 100)
        s.retreatFrontProbability = min(max(s.retreatFrontProbability, 0), 100)
        s.softness = min(max(s.softness, 0), 100)
        s.ambientPressure = max(s.ambientPressure, 0)
        s.timeScalePercent = min(max(s.timeScalePercent, 0), 1000)
        s.balloonFriction = min(max(s.balloonFriction, 0), 100)
        s.windowFriction = min(max(s.windowFriction, 0), 100)
        s.majorChangeTransitionSeconds = max(s.majorChangeTransitionSeconds, 0.5)
        s.singlePuffSmoothingSeconds = max(s.singlePuffSmoothingSeconds, 0)
        // **0是「还没回填」的哨兵值，不能被夹到下限**（决策183）。原来这里无条件夹，
        // 而`SettingsStore.load`是`migrate(...).clamped()`：`migrate`刚把哨兵置0，
        // `clamped()`当场把它抬到0.1，于是`AppDelegate.backfillDefaultBalloonSize`的
        // 「<=0才回填」判据对**任何已经有settings.json的用户**永远不成立，百分比被钉死在0.1%。
        // 0.9.0／0.10.1 启动时不调`applyDisplayScale`，这个0.1%一直是死的；
        // 0.10.0 把它挪到启动路径上，0.1%当场变成pointsPerMeter 4.96、一只球1.5点宽——
        // 需求方报的「一只气球都看不到」。设置界面「恢复默认」也走同一条路（写回0）。
        s.defaultBalloonSizePercent = s.defaultBalloonSizePercent > 0
            ? min(max(s.defaultBalloonSizePercent, 0.1), 100) : 0
        s.lightingGain = min(max(s.lightingGain, 0), 1)
        s.specularGain = min(max(s.specularGain, 0), 1)
        s.maxLightsPerBalloon = min(max(s.maxLightsPerBalloon, 0), 8)
        s.windowLightingMultiplier = min(max(s.windowLightingMultiplier, 0.5), 6.0)
        s.surfaceForceNewtons = min(max(s.surfaceForceNewtons, 0), 50)
        s.surfaceForceBoostMultiplier = min(max(s.surfaceForceBoostMultiplier, 1), 5)
        s.surfaceForcePatchWidthMM = min(max(s.surfaceForcePatchWidthMM, 1), 500)
        s.surfaceForceRampSeconds = min(max(s.surfaceForceRampSeconds, 0), 5)
        s.surfaceForceMaxDepthFraction = min(max(s.surfaceForceMaxDepthFraction, 0.05), 0.9)
        s.patternCurvature = min(max(s.patternCurvature, 0), 1)
        s.overlayInkCoverage = min(max(s.overlayInkCoverage, 0), 1)
        s.overlayStretchFade = min(max(s.overlayStretchFade, 0), 1)
        // 硬顶4（见上面字段的注释：`Uniforms`的三个逐层字段是定长4元组）
        s.maxOverlayLayers = min(max(s.maxOverlayLayers, 1), 4)
        s.colors = s.colors.map { c in
            var c = c
            c.name = String(c.name.prefix(100))
            c.red = min(max(c.red, 0), 1)
            c.green = min(max(c.green, 0), 1)
            c.blue = min(max(c.blue, 0), 1)
            c.alpha = min(max(c.alpha, 0), 1)
            return c
        }
        if s.colors.isEmpty { s.colors = ColorPreset.defaults }
        if s.enabledShapes.isEmpty { s.enabledShapes = BalloonShape.allCases }
        s.shapeSizeScale = s.shapeSizeScale.mapValues { min(max($0.isFinite ? $0 : 1, 0.25), 4) }
        s.shapeNeckSoftnessDefault = s.shapeNeckSoftnessDefault.mapValues { min(max($0.isFinite ? $0 : 50, 0), 100) }
        // 模式迁移：.event模式在macOS拖窗时不发AX通知且有跨线程注销隐患，历史旧存档统一升级为零延迟.polling
        if s.trackingMode == .event { s.trackingMode = .polling }
        // 自定义气体（IF-5）：**只夹范围、不删行**。名字空了或重名了是界面上要提示的事，
        // 在这里顺手删掉会把用户正在改名的那一行吞掉（每敲一个字都会走一遍`clamped()`）；
        // 非法的行由`GasSpecies.registerCustomGases`在同步注册表时忽略。
        s.customGases = s.customGases.map { g in
            var g = g
            g.name = String(g.name.prefix(40))
            let m = g.molarMassGramsPerMole
            g.molarMassGramsPerMole = min(max(m.isFinite ? m : 28.97, 0.01), 1000)
            g.red = min(max(g.red, 0), 1)
            g.green = min(max(g.green, 0), 1)
            g.blue = min(max(g.blue, 0), 1)
            return g
        }
        // 环境介质可能指向一种已经被删掉的气体，容缺退回空气（存档那条路见`WorldPersistence`）。
        // 判据取「内置五种加这份设置自己的自定义气体」而不是核心注册表：`clamped()`在读配置文件时
        // 就要跑，那时注册表还没同步过，问注册表会把用户自己设的环境介质当成非法值抹掉。
        let knownGases = Set(GasSpecies.builtInDefinitions.map { $0.id })
            .union(s.customGases.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) })
        if !knownGases.contains(s.ambientMedium.rawValue) { s.ambientMedium = .air }
        let pressureMultiplier = s.pressureCalibration.multiplier
        s.pressureCalibration.multiplier = pressureMultiplier.isFinite
            ? min(max(pressureMultiplier, PressureConfiguration.multiplierRange.lowerBound),
                  PressureConfiguration.multiplierRange.upperBound)
            : 1.0
        s.pressureCalibration.ranges = s.pressureCalibration.ranges.filter { stage, r in
            stage > 0 && r.baseline.isFinite && r.saturation.isFinite && r.hysteresis.isFinite
                && r.baseline >= 0 && r.saturation > r.baseline
                && r.hysteresis > 0 && r.hysteresis < r.saturation - r.baseline
        }
        if s.pressureCalibration.ranges.isEmpty {
            s.pressureCalibration.enabled = false
        }
        // 「后方」与「前方」都勾选时，前方概率由后方实时算出（需求4.1.4.3）
        if s.retreatBehindEnabled && s.retreatFrontEnabled {
            s.retreatFrontProbability = 100 - s.retreatBehindProbability
        }
        return s
    }
}

/// 输入校验（需求4.1.4「如输入全角，转换到半角数字读取；如输入小数或其他异常字符串，
/// 用户回车或离开输入框时，丢弃输入，将输入框还原为最新已设定的数值」）。
/// 返回nil表示这次输入无效，调用方把输入框回填成当前已设定的值。
enum SettingsInput {
    /// 全角数字、标点和正负号转半角，保留分隔符供各调用方解析。
    static func normalize(_ text: String) -> String {
        var out = ""
        for ch in text.trimmingCharacters(in: .whitespacesAndNewlines) {
            switch ch {
            case "\u{FF10}"..."\u{FF19}":  // ０到９
                let v = ch.unicodeScalars.first!.value - 0xFF10
                out.append(Character(UnicodeScalar(48 + v)!))
            case "\u{FF0E}", "\u{3002}": out.append(".")   // ．。
            case "\u{FF0D}", "\u{2212}": out.append("-")   // －−
            case "\u{FF0B}": out.append("+")               // ＋
            case "\u{FF0C}": out.append(",")
            default: out.append(ch)
            }
        }
        return out
    }

    static func integer(_ text: String, in range: ClosedRange<Int>, locale: Locale = .current) -> Int? {
        guard let normalized = decimalText(text, locale: locale, allowsFraction: false),
              let value = Int(normalized), range.contains(value) else { return nil }
        return value
    }

    static func number(_ text: String, in range: ClosedRange<Double>, locale: Locale = .current) -> Double? {
        guard let normalized = decimalText(text, locale: locale, allowsFraction: true),
              let value = Double(normalized), value.isFinite, range.contains(value) else { return nil }
        return value
    }

    static func formatNumber(_ value: Double, format: String = "%.2f", locale: Locale = .current) -> String {
        String(format: format, value).replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
    }

    private static func decimalText(_ text: String, locale: Locale, allowsFraction: Bool) -> String? {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        var mantissa = normalize(text)
        if let minus = formatter.minusSign, !minus.isEmpty, minus != "-" {
            mantissa = mantissa.replacingOccurrences(of: minus, with: "-")
        }
        if let plus = formatter.plusSign, !plus.isEmpty, plus != "+" {
            mantissa = mantissa.replacingOccurrences(of: plus, with: "+")
        }
        mantissa = mantissa.unicodeScalars.map { scalar in
            if CharacterSet.decimalDigits.contains(scalar), let digit = Character(String(scalar)).wholeNumberValue {
                return String(digit)
            }
            return String(scalar)
        }.joined()

        var exponent = ""
        if allowsFraction, let index = mantissa.firstIndex(where: { $0 == "e" || $0 == "E" }) {
            exponent = String(mantissa[index...])
            mantissa.removeSubrange(index...)
        }
        let sign = mantissa.first == "-" || mantissa.first == "+" ? String(mantissa.removeFirst()) : ""
        let decimal = formatter.decimalSeparator ?? "."
        let parts = mantissa.components(separatedBy: decimal)
        guard parts.count == 1 || (allowsFraction && parts.count == 2) else { return nil }
        let grouping = formatter.groupingSeparator ?? ""
        let groups = grouping.isEmpty ? [parts[0]] : parts[0].components(separatedBy: grouping)
        if groups.count > 1 {
            let primary = formatter.groupingSize
            let secondary = formatter.secondaryGroupingSize > 0 ? formatter.secondaryGroupingSize : primary
            guard primary > 0, groups.last?.count == primary,
                  (1...secondary).contains(groups[0].count),
                  groups.dropFirst().dropLast().allSatisfy({ $0.count == secondary }) else { return nil }
        }
        let whole = groups.joined()
        let fraction = parts.count == 2 ? parts[1] : ""
        guard !whole.isEmpty || !fraction.isEmpty,
              (whole + fraction).utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return sign + whole + (parts.count == 2 ? "." + fraction : "") + exponent
    }
}

/// Per-decode diagnostics, kept local to the caller. Missing legacy keys are not errors.
final class SettingsDecodeIssues: @unchecked Sendable { var fields: [String] = [] }
extension CodingUserInfoKey {
    static let settingsDecodeIssues = CodingUserInfoKey(rawValue: "BalloonSpace.settingsDecodeIssues")!
}
