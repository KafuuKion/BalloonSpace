import Foundation

/// 图案叠加系统的配置数据结构（需求1下半，图案批次4）。
/// 方案见`docs/pattern-overlay-design.md` §5；实现相对方案原文的一处有意偏离记在`OverlaySlot`上，
/// 出处是`PROJECT_STATUS.md`「图案批次3的完成度」一节。

/// 一个RGB颜色值（图案叠加用，方案§4.2）。不含alpha：叠加层自己的不透明度另有`OverlaySlot.opacity`。
struct OverlayRGBA: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// 缺字段回退（决策153同款坑）：默认白色，乘色档下等于不改变原图颜色，蒙版档下就是原图颜色。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        red = try c.decodeIfPresent(Double.self, forKey: .red) ?? 1
        green = try c.decodeIfPresent(Double.self, forKey: .green) ?? 1
        blue = try c.decodeIfPresent(Double.self, forKey: .blue) ?? 1
    }

    static let white = OverlayRGBA(red: 1, green: 1, blue: 1)
}

/// 图案的着色模式（方案§4.1）。与着色器`overlayShape.w`同一口径：0原色、1乘色、2蒙版。
enum OverlayTintMode: String, Codable, CaseIterable {
    case original, multiply, stencil

    var shaderIndex: Float {
        switch self {
        case .original: return 0
        case .multiply: return 1
        case .stencil: return 2
        }
    }
}

/// 随机颜色列表里的一项（方案§4.2）：引用颜色预设的名称，或写死的色值。
enum OverlayTintCandidate: Equatable {
    /// `ColorPreset.name`，与`BalloonColor.key`同一口径：预设改了色值，图案跟着变。
    case preset(String)
    case literal(OverlayRGBA)
}

extension OverlayTintCandidate: Codable {
    private enum CodingKeys: String, CodingKey { case kind, name, red, green, blue }

    /// 手写而不是用合成实现（方案§5.2第4条）：合成的`Codable`能编码带关联值的枚举，
    /// 但格式是嵌套的单键对象，既难读也不便`balloonctl settings`之类的查询与人工改配置。
    /// 编成`{"kind":"preset","name":"..."}`这种扁平形式，容缺解码（不识别的kind退回`literal`白色）。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "literal"
        if kind == "preset" {
            self = .preset(try c.decodeIfPresent(String.self, forKey: .name) ?? "")
        } else {
            let r = try c.decodeIfPresent(Double.self, forKey: .red) ?? 1
            let g = try c.decodeIfPresent(Double.self, forKey: .green) ?? 1
            let b = try c.decodeIfPresent(Double.self, forKey: .blue) ?? 1
            self = .literal(OverlayRGBA(red: r, green: g, blue: b))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .preset(name):
            try c.encode("preset", forKey: .kind)
            try c.encode(name, forKey: .name)
        case let .literal(rgba):
            try c.encode("literal", forKey: .kind)
            try c.encode(rgba.red, forKey: .red)
            try c.encode(rgba.green, forKey: .green)
            try c.encode(rgba.blue, forKey: .blue)
        }
    }
}

/// 一个叠加位的着色来源（方案§4.2）。
enum OverlayTintSource: Equatable {
    /// 固定颜色。
    case fixed(OverlayRGBA)
    /// 从列表里抽一个（需求R5「或指定随机颜色列表」）。
    case randomList([OverlayTintCandidate])
    /// 跟着气球自己的颜色走：印一个「同色系更深」的图案，实物上很常见。`lighten`为掺白比例[0,1]。
    case followBalloon(lighten: Double)
}

extension OverlayTintSource: Codable {
    private enum CodingKeys: String, CodingKey { case kind, red, green, blue, candidates, lighten }

    /// 同`OverlayTintCandidate`，手写扁平格式并容缺解码。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "fixed"
        switch kind {
        case "randomList":
            self = .randomList(try c.decodeIfPresent([OverlayTintCandidate].self, forKey: .candidates) ?? [])
        case "followBalloon":
            self = .followBalloon(lighten: try c.decodeIfPresent(Double.self, forKey: .lighten) ?? 0.3)
        default:
            let r = try c.decodeIfPresent(Double.self, forKey: .red) ?? 1
            let g = try c.decodeIfPresent(Double.self, forKey: .green) ?? 1
            let b = try c.decodeIfPresent(Double.self, forKey: .blue) ?? 1
            self = .fixed(OverlayRGBA(red: r, green: g, blue: b))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .fixed(rgba):
            try c.encode("fixed", forKey: .kind)
            try c.encode(rgba.red, forKey: .red)
            try c.encode(rgba.green, forKey: .green)
            try c.encode(rgba.blue, forKey: .blue)
        case let .randomList(candidates):
            try c.encode("randomList", forKey: .kind)
            try c.encode(candidates, forKey: .candidates)
        case let .followBalloon(lighten):
            try c.encode("followBalloon", forKey: .kind)
            try c.encode(lighten, forKey: .lighten)
        }
    }
}

/// 一个叠加位：一类气球上的一处图案（方案§5.1）。
struct OverlaySlot: Codable, Equatable, Identifiable {
    var id: UUID
    /// 需求R4「为每类气球配置每个叠加图像的名称」。默认取图像名，可改。
    var name: String
    /// 引用`PatternImage.id`（图像库，批次1，`PatternImageLibrary.swift`）。
    var imageID: UUID
    /// 平摊材料坐标系（`uv`）里的锚点。
    ///
    /// **相对方案原文的有意偏离**（`PROJECT_STATUS.md`「图案批次3的完成度」一节记录）：
    /// 方案§3.4写的是「存盘的锚点存弧面坐标」，实现改成了存平摊坐标+锚点处的`boundaryDistance`，
    /// 每次填`Uniforms`时现算弧面量。理由：弧面换算要乘一个与`patternCurvature`有关的系数，
    /// 那是**用户可调的滑杆**；把弧面坐标烘进存档，用户一动滑杆所有人的图案位置就跟着挪。
    /// `BalloonRenderer.TestOverlay`（批次2、3）已经按这个口径实现，本结构体照实现来，不照方案原文。
    var anchorU: Double
    var anchorV: Double
    /// 锚点处到边界的归一化距离（`BalloonMeshAsset.uv(atStandardPoint:)`同一次点定位一并取得），
    /// 弧面换算`CurvedSurfaceMapping.stretch(boundaryDistance:curvature:)`要用。默认1（重心处，k=1）。
    var boundaryDistance: Double
    /// u方向半宽（uv单位）。v方向由图像与包围盒的宽高比算出，不存（方案§3.5）。
    var halfWidth: Double
    /// 旋转，度。
    var rotationDegrees: Double
    /// 整层不透明度，0到1。
    var opacity: Double
    var tintMode: OverlayTintMode
    var tint: OverlayTintSource
    /// 这一位是否启用（需求R1「勾选项」落在这里与类型级`ShapeOverlayConfig.enabled`两处）。
    var enabled: Bool

    init(id: UUID = UUID(), name: String, imageID: UUID, anchorU: Double = 0.5, anchorV: Double = 0.5,
         boundaryDistance: Double = 1, halfWidth: Double = 0.12, rotationDegrees: Double = 0,
         opacity: Double = 1, tintMode: OverlayTintMode = .original,
         tint: OverlayTintSource = .fixed(.white), enabled: Bool = true) {
        self.id = id
        self.name = name
        self.imageID = imageID
        self.anchorU = anchorU
        self.anchorV = anchorV
        self.boundaryDistance = boundaryDistance
        self.halfWidth = halfWidth
        self.rotationDegrees = rotationDegrees
        self.opacity = opacity
        self.tintMode = tintMode
        self.tint = tint
        self.enabled = enabled
    }

    /// 缺字段回退（方案§5.2第1条，决策153/157同款坑）：合成的`Codable`要求每个键都在，
    /// 属性默认值救不了解码。不这样写的话，下次给`OverlaySlot`加一个字段（比如「镜像」开关），
    /// 就会让老配置里的`shapeOverlays`整份解不出来，再被`AppSettings.init(from:)`的`try?`吞掉，
    /// 用户配了半天的图案全没了。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "图案"
        imageID = try c.decodeIfPresent(UUID.self, forKey: .imageID) ?? UUID()
        anchorU = try c.decodeIfPresent(Double.self, forKey: .anchorU) ?? 0.5
        anchorV = try c.decodeIfPresent(Double.self, forKey: .anchorV) ?? 0.5
        boundaryDistance = try c.decodeIfPresent(Double.self, forKey: .boundaryDistance) ?? 1
        halfWidth = try c.decodeIfPresent(Double.self, forKey: .halfWidth) ?? 0.12
        rotationDegrees = try c.decodeIfPresent(Double.self, forKey: .rotationDegrees) ?? 0
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1
        tintMode = try c.decodeIfPresent(OverlayTintMode.self, forKey: .tintMode) ?? .original
        tint = try c.decodeIfPresent(OverlayTintSource.self, forKey: .tint) ?? .fixed(.white)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

/// 一类气球的图案配置（方案§5.1）。
struct ShapeOverlayConfig: Codable, Equatable {
    /// 需求R1的勾选项：这一类气球要不要叠图案。
    var enabled: Bool
    var slots: [OverlaySlot]
    /// 需求R6「生成时可选随机或指定」。
    var selection: OverlaySelection

    init(enabled: Bool = false, slots: [OverlaySlot] = [], selection: OverlaySelection = .all) {
        self.enabled = enabled
        self.slots = slots
        self.selection = selection
    }

    /// 缺字段回退（方案§5.2第1条）：去掉整个`shapeOverlays`键时其余设置不受影响，
    /// 这与`SettingsTests`钉死决策153那个坑是同一件事。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        slots = try c.decodeIfPresent([OverlaySlot].self, forKey: .slots) ?? []
        selection = try c.decodeIfPresent(OverlaySelection.self, forKey: .selection) ?? .all
    }
}

/// 生成时的选择策略（需求R6「生成时可选随机或指定」）。
enum OverlaySelection: Equatable {
    /// 全部启用的叠加位都叠上（印刷气球通常就是固定几处）。
    case all
    /// 随机挑一个。
    case randomOne
    /// 随机挑若干个，数量在[lower, upper]里均匀取。
    case randomSubset(lower: Int, upper: Int)
    /// 指定某几位（按叠加位的id）。右键菜单与菜单栏的「指定」走这一档。
    case fixed([UUID])
}

extension OverlaySelection: Codable {
    private enum CodingKeys: String, CodingKey { case mode, lower, upper, ids }

    /// 手写而不是用合成实现（方案§5.2第4条）：编成`{"mode":"randomSubset","lower":1,"upper":2}`
    /// 这种扁平形式，方便`balloonctl settings`查询输出与人工改配置；容缺解码（不识别的mode退回`all`）。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? "all"
        switch mode {
        case "randomOne":
            self = .randomOne
        case "randomSubset":
            let lower = try c.decodeIfPresent(Int.self, forKey: .lower) ?? 1
            let upper = try c.decodeIfPresent(Int.self, forKey: .upper) ?? Swift.max(lower, 1)
            self = .randomSubset(lower: Swift.max(lower, 0), upper: Swift.max(upper, lower))
        case "fixed":
            self = .fixed(try c.decodeIfPresent([UUID].self, forKey: .ids) ?? [])
        default:
            self = .all
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .all:
            try c.encode("all", forKey: .mode)
        case .randomOne:
            try c.encode("randomOne", forKey: .mode)
        case let .randomSubset(lower, upper):
            try c.encode("randomSubset", forKey: .mode)
            try c.encode(lower, forKey: .lower)
            try c.encode(upper, forKey: .upper)
        case let .fixed(ids):
            try c.encode("fixed", forKey: .mode)
            try c.encode(ids, forKey: .ids)
        }
    }
}
