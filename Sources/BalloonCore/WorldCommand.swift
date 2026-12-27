import Foundation

/// 气球形状（与`balloon-assets/manifest.json`的shape键一致）。P1只有程序化圆形几何，其余形状在P2由资产管线提供。
public enum BalloonShape: Hashable, Codable, Sendable, CaseIterable, RawRepresentable {
    case round, heart, bunny, donut, treble, notes, rabbitCookie
    /// Exact authored identity, never a built-in geometry alias.
    case custom(String)

    public static let allCases: [BalloonShape] = [.round, .heart, .bunny, .donut, .treble, .notes, .rabbitCookie]
    public init?(rawValue: String) {
        switch rawValue {
        case "round": self = .round
        case "heart": self = .heart
        case "bunny": self = .bunny
        case "donut": self = .donut
        case "treble": self = .treble
        case "notes": self = .notes
        case "rabbit-cookie": self = .rabbitCookie
        default:
            guard rawValue.hasPrefix("custom:"), UUID(uuidString: String(rawValue.dropFirst(7))) != nil else { return nil }
            self = .custom(rawValue)
        }
    }
    public var rawValue: String {
        switch self {
        case .round: return "round"
        case .heart: return "heart"
        case .bunny: return "bunny"
        case .donut: return "donut"
        case .treble: return "treble"
        case .notes: return "notes"
        case .rabbitCookie: return "rabbit-cookie"
        case .custom(let identity): return identity
        }
    }
    public var isCustom: Bool { if case .custom = self { return true }; return false }
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = try c.decode(String.self)
        guard let value = Self(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unknown balloon shape identity")
        }
        self = value
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }
}

/// 气球颜色：预设键、sRGB分量[0,1]、透明度、材质与花纹。世界只透传给渲染（IF-1）。
/// 透明度按需求4.1.4.2只作用于气球中间部分，轮廓边缘保持不透明，这一分配在渲染层完成。
///
/// **材质与花纹是两个正交的轴**（决策162，需求方2026-09-17确认）：
/// 珠光、哑光、金属、水晶是**表面处理**（工厂配方与表面粗糙度），玛瑙、彩云是**花纹**
/// （浸胶时多色乳胶混流，改的是球皮里的体色分布）。工艺上是不同工序，
/// 市面上确实有「哑光玛瑙」「珠光玛瑙」，所以它们不能挤在一个单选里。
/// - `material`：crystal、pearl、metal、matte
/// - `pattern`：none、agate（玛瑙）、cloud（彩云，即多色玛瑙）
public struct BalloonColor: Equatable, Hashable, Codable, Sendable {
    public var key: String
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double
    public var material: String
    public var pattern: String

    public init(key: String, red: Double, green: Double, blue: Double,
                alpha: Double = 1.0, material: String = "crystal", pattern: String = "none") {
        self.key = key
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
        self.material = material
        self.pattern = pattern
    }

    /// 缺字段回退到默认值：旧快照与旧配置文件仍可解码。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        red = try c.decode(Double.self, forKey: .red)
        green = try c.decode(Double.self, forKey: .green)
        blue = try c.decode(Double.self, forKey: .blue)
        alpha = try c.decodeIfPresent(Double.self, forKey: .alpha) ?? 1.0
        material = try c.decodeIfPresent(String.self, forKey: .material) ?? "crystal"
        pattern = try c.decodeIfPresent(String.self, forKey: .pattern) ?? "none"
    }

    public static let ice = BalloonColor(key: "ice", red: 0xBB / 255.0, green: 0xDD / 255.0, blue: 0xE3 / 255.0)
    public static let rose = BalloonColor(key: "rose", red: 0xE6 / 255.0, green: 0xBB / 255.0, blue: 0xCD / 255.0)
    public static let cream = BalloonColor(key: "cream", red: 0xE3 / 255.0, green: 0xD9 / 255.0, blue: 0xC6 / 255.0)
}

/// 气球编号，由世界分配，单调递增，不复用。
public typealias BalloonID = Int

/// 球皮外力方向（需求方2026-09-15）。
public enum SurfaceForceMode: String, Codable, Sendable, CaseIterable {
    /// 按压：从外向内。
    case press
    /// 拉扯：从内向外。
    case pull
}

/// 充放气模式。
public enum InflateMode: String, Codable, Sendable, CaseIterable {
    /// 充气一次（按单次充气量与平滑时长）。
    case once
    /// 标准充气（过渡）。
    case toStandard
    /// Fill to the standard capacity without deflating an already full balloon.
    case fillToStandard
    /// 完全充气到极限（过渡；刚体模式下禁用）。
    case toMax
    /// 放气一次。
    case deflateOnce
    /// 完全放气到未充气（过渡）。
    case toEmpty
}

/// UI层与IPC层向世界发出的命令。UI不得绕过命令直接改状态（开发指引10.1）。
public enum WorldCommand: Equatable, Codable, Sendable {
    /// `decor`：图案叠加系统的出生解析结果（需求1下半，图案批次4，IF-7）。默认`.none`，
    /// 既有构造点不受影响；世界只透传给渲染，不参与任何物理计算。
    case addBalloon(shape: BalloonShape, color: BalloonColor, decor: BalloonDecor = .none, count: Int)
    /// New birth after App placement. It cannot carry or impersonate an archive.
    case positionedBirth(shape: BalloonShape, color: BalloonColor, decor: BalloonDecor = .none, placement: PositionedBalloonBirth)
    /// 从上次退出保存的世界快照恢复一只气球（P5持久化，架构4.3；IF-2）。
    /// `fill`是总气量相对标准状态的比例，与顶点数无关，换资产版本后仍可用；`position`是质心的目标世界坐标。
    /// `decor`同上（IF-7）：恢复时不重新解析，原样使用存档里的选择，这是「重启后图案与颜色一字不变」的机制。
    ///
    /// `layerIsExplicit` 区分「这一层是用户在右键菜单里显式选的」与「这一层是退避退出来的」
    /// （需求方2026-09-18 的优先缺陷）。存档里只存层级、不存这个区别时，恢复出来的 `.behind`
    /// 气球没有任何退避状态，`endFrame` 的四条返回判据一条都不进（那一整段的入口是
    /// `b.retreat.isRetreated`），于是它被当成「用户手动摆的层级」永远留在窗口后面。
    /// `true` 时照旧：用户显式摆的层级不归还。`false`（含老存档的缺省）时世界会给它
    /// 一份可返回的退避状态，按 `observeSpawnBehindRelease` 的口径等窗口让开。
    /// 默认值让既有调用点（`RenderPreview` 的离屏出图）不必改。
    ///
    /// `retreatDisabled`同为容缺字段（IF-9）：逐球「禁用退避」随存档往返，默认false＝旧存档行为不变。
    /// 与`layerIsExplicit`是两个独立的轴，合并时按声明顺序并排放在最后（都有默认值，既有调用点不受影响）。
    case restoreBalloon(shape: BalloonShape, color: BalloonColor, position: Vector2, fill: Double,
                        species: GasSpecies, tied: Bool, autoInflating: Bool, layer: BalloonLayer,
                        decor: BalloonDecor = .none, layerIsExplicit: Bool = false,
                        retreatDisabled: Bool = false, neckSoftnessOverride: Double? = nil,
                        neckSoftnessDefault: Double? = nil, sizeScale: Double? = nil,
                        sizeMultiplier: Double? = nil, contents: BalloonContents? = nil)
    case removeBalloon(id: BalloonID)
    /// `cursor`为「鼠标位置」充放气所需的世界坐标；其他位置模式忽略。
    case inflate(id: BalloonID, mode: InflateMode, cursor: Vector2?)
    case setGas(id: BalloonID, species: GasSpecies)
    case setNextGas(species: GasSpecies)
    /// 按住持续充放气（需求方2026-09-16，IF-3）：按下时开始、松开时结束，速率为每0.5 s一次「单次充气量」。
    /// 与`inflate(mode:.once)`的区别是它是连续的：每帧按实际时长加量，不再是一步一跳。
    case inflateHoldBegin(id: BalloonID, deflate: Bool, cursor: Vector2?)
    /// 按住期间切换充放气方向（shift的按下与松开）。
    case inflateHoldSet(deflate: Bool)
    case inflateHoldEnd
    case autoInflate(id: BalloonID, on: Bool)
    case openNozzle(id: BalloonID)
    case tieNozzle(id: BalloonID)
    /// 按压或拉扯球皮：在光标最近的球皮处施加一片外力，整体自平衡（净力与净力矩为零）使气球不因此移动。
    case surfaceForceBegin(id: BalloonID, worldPoint: Vector2, mode: SurfaceForceMode, boosted: Bool)
    case surfaceForceMove(worldPoint: Vector2)
    /// 手势进行中改方向或加力（需求方2026-09-15：按住左键期间按下或松开shift切换按压与拉扯，option切换加力）。
    /// 不重开手势：受力面与斜坡进度都保留，只换方向与力度倍率（决策85）。
    case surfaceForceSet(mode: SurfaceForceMode, boosted: Bool)
    case surfaceForceEnd
    case grabBegin(id: BalloonID, worldPoint: Vector2)
    case grabMove(worldPoint: Vector2)
    case grabEnd
    case dragBegin(id: BalloonID, worldPoint: Vector2)
    case dragMove(worldPoint: Vector2)
    case dragEnd
    case pin(id: BalloonID, worldPoint: Vector2)
    case unpin(id: BalloonID)
    case connect(idA: BalloonID, idB: BalloonID)
    case connectToWindow(id: BalloonID, windowID: Int, localPoint: Vector2)
    /// Exact fixed edge and normalized position; the legacy click command retains its offset behavior.
    case connectToWindowEdge(id: BalloonID, windowID: Int, anchor: WindowEdgeAnchor)
    case bindForever(ids: [BalloonID])
    /// 解除连接（IF-4）：一次给一批气球，`kinds`筛选要解除的连接种类。
    case disconnect(ids: [BalloonID], kinds: ConnectionKinds)
    /// Remove exactly one ordinary rope by its current world's band ID; missing IDs are a no-op.
    case disconnectConnection(id: Int)
    /// Atomically replace one active window rope's endpoint, retaining its ID. Invalid/stale targets are no-ops.
    case reconnectConnectionToWindowEdge(connectionID: Int, windowID: Int, anchor: WindowEdgeAnchor)
    /// Rope midpoint drag lifecycle (R16): grip an existing rubber-band chain at normalized arc parameter `materialS`.
    case connectionDragBegin(connectionID: Int, materialS: Double, worldPoint: Vector2)
    case connectionDragMove(worldPoint: Vector2)
    case connectionDragEnd
    /// Trackpad depth is signed (negative pulls outward). Force is a nonnegative magnitude.
    case setPressureDepth(id: BalloonID, worldPoint: Vector2, normalizedDepth: Double, forceNewtons: Double)
    case clearPressureDepth(id: BalloonID)
    /// Remap all balloons & connections cleanly across display topology changes.
    case remapDisplayCoordinates(from: BoardRect, to: BoardRect)
    /// 手动把气球放到指定层级（IF-6，需求方2026-09-17「在气球右键菜单中添加：移动到所有窗口后面／前面」）。
    ///
    /// 与退避的区别：退避是世界自己按拥挤、遮盖、压扁三条判据做的，会在条件解除后自己回来；
    /// 这条是**用户的显式摆放**，不进退避状态机，所以它会一直留在那一层，
    /// 直到用户再选一次（同层再选一次即回到普通层）或退避把它接管。
    ///
    /// `sticky`（需求方2026-09-18菜单变更第2项，IF-9）区分两种语义，默认`true`＝上面那段原有行为：
    /// - `true`「保持在前／后方」：显式锁定。`PhysicsWorld`会`retreat.reset()`，此后没有任何
    ///   自动逻辑能把它挪回来（`CoveredScreenTests.testSetLayerSticksAndIsNotUndoneByRetreat`钉着）。
    /// - `false`「仅单次移动」：只挪这一次，**不**标记为显式锁定。世界把它登记成一次
    ///   「用户手动触发的退避」（`RetreatStateMachine.isManualOnce`），于是退避与返回逻辑照常——
    ///   窗口让开到与「压扁」同一口径的重叠比以下时，它自己回普通层。
    ///   做成「借用退避状态机」而不是「什么都不记」是因为后者会让球永久停在那一层：
    ///   `applyCrowdingRetreat`只看普通层的球，四条返回判据又都要求`isRetreated`，
    ///   两头都够不着，「之后退避与返回逻辑照常」这句话就落不了地。
    case setLayer(ids: [BalloonID], layer: BalloonLayer, sticky: Bool = true)
    /// 逐球「禁用退避」（需求方2026-09-18菜单变更第2项，**IF-9**）。
    ///
    /// 勾上之后这一只**不参与任何退避原因**：挤压（`RetreatStateMachine.observe`）、拥挤、遮盖、
    /// 压扁（`applyCrowdingRetreat`三条）、出生时装不下转后层（决策196）、以及不可恢复状态的兜底退避
    /// （`recoverCollapsedBalloon`，那条仍会复位形状，只是不再换层）全部跳过。
    /// 勾上那一刻若正退避中，立即按`returnToNormal`的限速路径回普通层（不瞬移，理由见决策169）。
    ///
    /// **与设置里的「允许向窗口前／后方退避」是两个轴**：那两个开关是全局的，这条是逐球的，
    /// 两者都不允许退避时以「不退避」为准。逐球状态随存档持久化（`WorldPersistence`，容缺）。
    /// 一次一只，与`setColor`／`setDecor`／`autoInflate`同一口径；多选或「全部」由调用方发多条。
    case setRetreatDisabled(id: BalloonID, disabled: Bool)
    /// 逐球保存的颈部柔软度覆盖值，nil采用出生默认值；物理应用遵循所选backend的准入合同。
    case setNeckSoftnessOverride(id: BalloonID, value: Double?)
    /// Q73：只改目标气球的线性尺寸；0.25到4倍，乘在该球出生时的全局与形状倍率之上。
    case setSizeMultiplier(id: BalloonID, value: Double)
    case setColor(id: BalloonID, color: BalloonColor)
    /// 更换已出生气球的图案叠加（需求1下半，图案批次6，**IF-8**）。
    ///
    /// 起因：批次5把叠加位的上移/下移/置顶/置底做成了纯粹的「编辑配置」，**不会**修正已出生气球
    /// `BalloonDecor.slots`里存的下标（那是按`ShapeOverlayConfig.slots`数组下标记的，配置重排后
    /// 下标指向的叠加位就变了，见`docs/pattern-overlay-design.md` §5.3「叠加位重排让已有气球错位」
    /// 与决策197「批次6要接的口」）。本命令补上应用层用来修正下标、以及右键菜单「更换图案」共用的落点。
    ///
    /// 与`setColor`同一口径：世界只替换该气球的`decor`字段，原样透传给下一帧快照，不解析、不校验、
    /// 不参与物理——挑叠加位、抽颜色下标这些解析工作都在应用层的`OverlayResolver`（核心不认识
    /// `ShapeOverlayConfig`，那是`BalloonSpace`模块的类型）。走`Codable`是因为`balloonctl`的IPC要用。
    case setDecor(id: BalloonID, decor: BalloonDecor)
    /// 设置整包更新（由`SettingsStore`换算后传入）；环境类字段变化触发过渡，其余立即生效。
    case applySettings(PhysicsSettings)
    /// Q65的原始性能过载边沿；2.x适配层将其转成World.setOverloaded。
    case setOverloaded(Bool)
    /// 登记某形状的`balloonmesh`资产；之后`addBalloon`该形状用资产几何（未登记的形状退回程序化圆形）。
    case registerMesh(BalloonMeshAsset)
    case pause
    case resume
    case selectionChanged(ids: [BalloonID])
    /// Per-display multi-screen topology remap (maps each balloon from its owning display ID, falling back to main only when disconnected).
    case remapDisplayRegions(from: [DisplayRegion], to: [DisplayRegion])
    /// Trackpad Force Touch `.amplify` mode: scales grab spring strength cleanly without routing into `.press` surface indentation.
    case setGrabForceMultiplier(id: BalloonID, multiplier: Double)
    /// Restores connections and pin flags for the immediately preceding `balloonCount` restored balloons.
    case restoreSessionState(balloonCount: Int, pinnedIndices: [Int], connections: [RestoredConnectionSpec])
}

public struct RestoredConnectionSpec: Equatable, Codable, Sendable {
    public var kind: String
    public var indexA: Int
    public var indexB: Int?
    public var memberIndices: [Int]?
    public var windowID: Int?
    public var windowEdge: WindowEdge?
    public var windowEdgeT: Double?
    public var windowLocalX: Double?
    public var windowLocalY: Double?

    public init(kind: String, indexA: Int, indexB: Int? = nil, memberIndices: [Int]? = nil,
                windowID: Int? = nil, windowEdge: WindowEdge? = nil, windowEdgeT: Double? = nil,
                windowLocalX: Double? = nil, windowLocalY: Double? = nil) {
        self.kind = kind
        self.indexA = indexA
        self.indexB = indexB
        self.memberIndices = memberIndices
        self.windowID = windowID
        self.windowEdge = windowEdge
        self.windowEdgeT = windowEdgeT
        self.windowLocalX = windowLocalX
        self.windowLocalY = windowLocalY
    }
}

public extension WorldCommand {
    /// Must still apply when its frame was refused and dropped (rolled back): hold ends, settings, pause/resume and
    /// removals are re-submitted on the next frame, so no balloon stays held by a released pointer. Begins and moves
    /// of the dropped frame are not.
    var survivesDroppedFrame: Bool {
        switch self {
        case .grabEnd, .dragEnd, .inflateHoldEnd, .surfaceForceEnd, .connectionDragEnd, .clearPressureDepth, .applySettings, .pause, .resume, .removeBalloon:
            return true
        default: return false
        }
    }
}

/// 解除连接时要覆盖的连接种类（IF-4）。
///
/// 原来的`disconnect(id:)`按气球一刀切，三个「解除所有…」热键只能靠在应用层挑气球来近似，
/// 结果「解除所有气球与气球的连接」会把同一只球的窗口橡皮筋与「永远在一起」一并抹掉。
public struct ConnectionKinds: OptionSet, Equatable, Hashable, Codable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    /// 气球与气球之间的橡皮筋。
    public static let rubberBandBalloon = ConnectionKinds(rawValue: 1 << 0)
    /// 气球与窗口之间的橡皮筋。
    public static let rubberBandWindow = ConnectionKinds(rawValue: 1 << 1)
    /// 「永远在一起」的共享气嘴。
    public static let sharedNozzle = ConnectionKinds(rawValue: 1 << 2)
    /// 全部三类。
    public static let all: ConnectionKinds = [.rubberBandBalloon, .rubberBandWindow, .sharedNozzle]
}

public extension BalloonColor {
    /// 出厂预设颜色（P5「颜色配置」的初始内容；用户可增删改）。
    static let presets: [BalloonColor] = [.ice, .rose, .cream]
}

public extension BalloonShape {
    /// 菜单与设置里显示的名称。
    var displayName: String {
        switch self {
        case .round: return "圆形"
        case .heart: return "心形"
        case .bunny: return "兔子"
        case .donut: return "甜甜圈"
        case .treble: return "高音谱号"
        case .notes: return "音符"
        case .rabbitCookie: return "兔子饼干"
        case .custom: return "自定义形状"
        }
    }
}

public extension GasSpecies {
    /// 用户可选的内容物（需求4.1.3「更换气体」二级菜单）。IF-5之后是「当前注册表」，
    /// 内置五种加用户自定义的若干；菜单与设置页都按它生成。
    static var selectable: [GasSpecies] { allCases }

    /// 菜单与设置里显示的名称。内置气体是中文名（界面再过`L()`），自定义气体是用户输入的原文；
    /// 未注册的名字（存档里留下的）退到显示它自己，免得菜单上出现空白项。
    var displayName: String { definition?.name ?? rawValue }
}
