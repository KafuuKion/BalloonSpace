import Foundation

/// 内容物的颜色标记（IF-5）：只给界面认人用，**不参与任何物理**，也不影响气球本身的颜色。
public struct GasColorTag: Equatable, Hashable, Codable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

/// 一种内容物的定义（IF-5「新增气体种类」）。
///
/// 原来`GasSpecies`是枚举，种类写死在类型里；要让用户加气体，种类必须变成**数据**。
/// 这个结构体就是那份数据，`GasSpecies`退化成「指向它的稳定标识」。
public struct GasDefinition: Equatable, Codable, Sendable {
    /// 稳定标识。IPC协议、存档与设置键都用它，所以内置五种的取值必须与原枚举的`rawValue`逐字节一致。
    public var id: String
    /// 菜单与设置里显示的名字。内置气体给的是中文名（界面上再过`L()`），自定义气体就是用户输入的那一串。
    public var name: String
    /// 摩尔质量，kg/mol。
    public var molarMass: Double
    /// 液体按体积记账，不占`GasMixture.moles`的槽位。自定义内容物一律是气体（需求只要「新增气体种类」）。
    public var isLiquid: Bool
    /// 可选颜色标记。
    public var colorTag: GasColorTag?
    /// 内置五种不可改也不可删。
    public var isBuiltIn: Bool

    public init(id: String, name: String, molarMass: Double, isLiquid: Bool = false,
                colorTag: GasColorTag? = nil, isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.molarMass = molarMass
        self.isLiquid = isLiquid
        self.colorTag = colorTag
        self.isBuiltIn = isBuiltIn
    }
}

/// 气体与液体物种（IF-5之后是**值类型**，不再是枚举）。
///
/// 只存一个稳定标识，摩尔质量、显示名、是否液体全部到注册表里查。这么做的理由：
/// - `rawValue`、`Codable`（单值容器里的一个字符串）与`init?(rawValue:)`的语义与原枚举逐字节相同，
///   所以`balloonctl`的IPC协议、`world.json`存档、`settings.json`里以`rawValue`为键的表都不用动；
/// - 种类变成数据之后，「新增气体」只是往注册表里加一条，命令、快照与设置项都不必再改。
///
/// 解码**不校验**注册表：存档里可能有本次启动还没注册的名字（用户删掉了自定义气体），
/// 那一步要容缺而不是让整份存档解不出来，归一到哪个气体由上层决定（见`WorldPersistence`）。
public struct GasSpecies: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    /// 只接受**已注册**的名字——这正是原枚举`init?(rawValue:)`的语义，IPC与菜单靠它挡掉拼错的气体名。
    public init?(rawValue: String) {
        guard GasSpecies.definitionsByID[rawValue] != nil else { return nil }
        self.rawValue = rawValue
    }

    /// 不查注册表的内部构造：内置常量、存档容缺与`GasMixture`的槽位表用它。
    package init(unchecked id: String) { rawValue = id }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }

    // MARK: 内置五种（名字与原枚举的case同名同rawValue）

    public static let air = GasSpecies(unchecked: "air")
    public static let helium = GasSpecies(unchecked: "helium")
    public static let hydrogen = GasSpecies(unchecked: "hydrogen")
    public static let carbonDioxide = GasSpecies(unchecked: "carbonDioxide")
    public static let liquidWater = GasSpecies(unchecked: "liquidWater")

    /// 内置定义。摩尔质量与显示名逐字沿用原枚举的`builtInMolarMass`与`displayName`。
    public static let builtInDefinitions: [GasDefinition] = [
        GasDefinition(id: "air", name: "地球大气（空气）", molarMass: 28.97e-3, isBuiltIn: true),
        GasDefinition(id: "helium", name: "氦气", molarMass: 4.0026e-3, isBuiltIn: true),
        GasDefinition(id: "hydrogen", name: "氢气", molarMass: 2.016e-3, isBuiltIn: true),
        GasDefinition(id: "carbonDioxide", name: "二氧化碳", molarMass: 44.01e-3, isBuiltIn: true),
        GasDefinition(id: "liquidWater", name: "液体水", molarMass: 18.015e-3, isLiquid: true, isBuiltIn: true)
    ]

    // MARK: 注册表

    /// 当前注册表：内置五种在前，自定义若干在后（注册顺序）。
    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    #if BALLOON_ORDINARY_LIQUID_DIAGNOSTIC || BALLOON_SHARED_WET_REFERENCE_FUTURE
    // Explicit future wet capability. No custom species or gas slots change.
    private static let runtimeBuiltIns = builtInDefinitions.filter { !$0.isLiquid || ($0.id == "liquidWater" && $0.isBuiltIn) }
    #else
    private static let runtimeBuiltIns = builtInDefinitions.filter { !$0.isLiquid }
    #endif
    #else
    private static let runtimeBuiltIns = builtInDefinitions
    #endif
    public private(set) static var registry: [GasDefinition] = GasSpecies.runtimeBuiltIns
    private static var definitionsByID: [String: GasDefinition] =
        Dictionary(uniqueKeysWithValues: GasSpecies.runtimeBuiltIns.map { ($0.id, $0) })
    private static var currentCustom: [GasDefinition] = []

    /// `GasMixture.moles`的槽位表（只含气体，液体不占槽）。
    ///
    /// **只增不减**：`moles`是按下标存的定长向量，删掉一种气体如果把后面的下标全部前移，
    /// 已经存在的混合物就会集体错位（第5槽的气突然变成第4种气）。所以删除只从`registry`里去掉，
    /// 槽位原样留着，那一格此后恒为0、不参与任何判断。进程重启后槽位按注册表重建，
    /// 而摩尔向量本来就不持久化（存档只存主内容物），所以留下的空槽活不过这次运行。
    public private(set) static var gasSlots: [GasSpecies] =
        GasSpecies.builtInDefinitions.filter { !$0.isLiquid }.map { GasSpecies(unchecked: $0.id) }
    private static var slotIndexByID: [String: Int] = {
        var m: [String: Int] = [:]
        for (i, d) in GasSpecies.builtInDefinitions.filter({ !$0.isLiquid }).enumerated() { m[d.id] = i }
        return m
    }()
    /// 与`gasSlots`同序的摩尔质量缓存，kg/mol。`meanMolarMass`每子步每腔都要读，
    /// 走这张表就不必在热路径上反复做字符串哈希；覆盖表或注册表一变就重算。
    static var slotMolarMass: [Double] =
        GasSpecies.builtInDefinitions.filter { !$0.isLiquid }.map { $0.molarMass }

    private static var overrideStorage: [String: Double] = [:]

    /// 逐气体的摩尔质量覆盖（决策159，需求方2026-09-17需求6「气体类型配置」），kg/mol。
    /// 键为`rawValue`。由`PhysicsWorld.updateSettings`从设置同步过来；非法值忽略。
    /// 做成静态而不是逐次传参，是因为`GasMixture.meanMolarMass`是值类型上的计算属性、
    /// 被压差、喷流、质量份额等多处直接读，逐处传表会把这条改动摊到整个气体子系统上。
    public static var molarMassOverride: [String: Double] {
        get { overrideStorage }
        set {
            #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
            precondition(newValue.isEmpty, "Stable daily registry rejects molar mass overrides")
            #endif
            overrideStorage = newValue
            refreshMolarMassCache()
        }
    }

    /// 用设置里的自定义气体重建注册表（IF-5）。内置五种不可改不可删。
    /// 返回真正被接受的那些；被丢掉的是：名字为空、与内置或前面的自定义重名、摩尔质量非正或非有限。
    @discardableResult
    public static func registerCustomGases(_ custom: [GasDefinition]) -> [GasDefinition] {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        precondition(custom.isEmpty, "Stable daily registry rejects custom gases")
        return []
        #else
        var accepted: [GasDefinition] = []
        var seen = Set(builtInDefinitions.map { $0.id })
        for var d in custom {
            let id = d.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !seen.contains(id), d.molarMass.isFinite, d.molarMass > 0 else { continue }
            seen.insert(id)
            d.id = id
            d.isBuiltIn = false
            // 自定义内容物一律按气体处理：液体是另一套记账（按体积），需求没有要求用户新增液体
            d.isLiquid = false
            if d.name.isEmpty { d.name = id }
            accepted.append(d)
        }
        if accepted == currentCustom { return accepted }
        currentCustom = accepted
        registry = builtInDefinitions + accepted
        definitionsByID = Dictionary(uniqueKeysWithValues: registry.map { ($0.id, $0) })
        for d in accepted where slotIndexByID[d.id] == nil {
            slotIndexByID[d.id] = gasSlots.count
            gasSlots.append(GasSpecies(unchecked: d.id))
        }
        refreshMolarMassCache()
        return accepted
        #endif
    }

    private static func refreshMolarMassCache() {
        slotMolarMass = gasSlots.map { $0.molarMass }
    }

    /// 注册表里的定义；没注册时为nil。
    public var definition: GasDefinition? { GasSpecies.definitionsByID[rawValue] }

    /// 这个名字当前是否在注册表里。
    public static func isRegistered(_ id: String) -> Bool { definitionsByID[id] != nil }

    /// 容缺解析：未注册的名字退到空气（存档与旧设置文件走这条）。
    public static func resolved(_ id: String) -> GasSpecies { GasSpecies(rawValue: id) ?? .air }

    /// `moles`里的槽位下标；液体与未注册的气体为nil。
    public static func slotIndex(of species: GasSpecies) -> Int? { slotIndexByID[species.rawValue] }

    /// 当前注册表里的全部内容物。语义与原枚举的`CaseIterable.allCases`一致，只是内容会随设置变。
    public static var allCases: [GasSpecies] { registry.map { GasSpecies(unchecked: $0.id) } }

    #if BALLOON_SHARED_WET_REFERENCE_FUTURE
    /// Liquid can edit the masses of its four fixed gas slots, without changing registry identity.
    public static func admitsFixedSlotMolarMassOverrides(_ values: [String: Double]) -> Bool {
        values.allSatisfy { id, mass in
            builtInDefinitions.contains { !$0.isLiquid && $0.id == id } && mass.isFinite && mass > 0
        }
    }
    #endif

    // MARK: 逐气体性质

    /// 摩尔质量，kg/mol。液态水按H2O摩尔质量记，但作为内容物时按体积记账。
    public var molarMass: Double {
        if let v = GasSpecies.overrideStorage[rawValue], v.isFinite, v > 0 { return v }
        return builtInMolarMass
    }

    /// 标称值（不受`molarMassOverride`影响，界面上要能显示「出厂值」）。
    /// 自定义气体的标称值就是它自己定义里的那一项。
    public var builtInMolarMass: Double {
        GasSpecies.definitionsByID[rawValue]?.molarMass ?? PhysicsConstants.molarMassAir
    }

    public var isLiquid: Bool { GasSpecies.definitionsByID[rawValue]?.isLiquid ?? false }

    /// 颜色标记（IF-5）；没有标记时为nil。
    public var colorTag: GasColorTag? { GasSpecies.definitionsByID[rawValue]?.colorTag }

    /// 作为环境介质时的密度，kg/m³。气体按理想气体律随环境压强变化。
    public func environmentDensity(pressure: Double, temperature: Double) -> Double {
        if isLiquid { return PhysicsConstants.waterDensity }
        return pressure * molarMass / (PhysicsConstants.gasConstant * temperature)
    }
}

extension GasSpecies: CaseIterable {
    public typealias AllCases = [GasSpecies]
}

/// A simulation's definitions are values, never registrations in the process table.
/// Built-in coordinates do not move; custom identities use the existing trimmed name.
struct WorldGasCatalog {
    let slots: [GasSpecies]
    private let molarMasses: [Double]
    private let indices: [String: Int]

    init?(custom: [GasDefinition]) {
        let builtIns = GasSpecies.builtInDefinitions
        var seen = Set(builtIns.map(\.id))
        for definition in custom {
            let id = definition.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, id == definition.id, seen.insert(id).inserted,
                  !definition.isLiquid, definition.molarMass.isFinite, definition.molarMass > 0 else { return nil }
        }
        let gas = builtIns.filter { !$0.isLiquid } + custom.sorted { $0.id < $1.id }
        slots = gas.map { GasSpecies(unchecked: $0.id) }
        molarMasses = gas.map(\.molarMass)
        indices = Dictionary(uniqueKeysWithValues: gas.enumerated().map { ($0.element.id, $0.offset) })
    }

    func index(of species: GasSpecies) -> Int? { indices[species.rawValue] }

    func masses(overrides: [String: Double]) -> [Double] {
        if overrides.isEmpty { return molarMasses }
        return slots.enumerated().map { overrides[$0.element.rawValue] ?? molarMasses[$0.offset] }
    }
}
