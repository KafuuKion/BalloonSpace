import Foundation

/// 多显示器行为（需求4.1.4，五种模式）。区域计算属App层`DisplayManager`，世界只按模式决定边界约束的施加方式。
public enum BoundaryMode: String, Codable, Sendable, CaseIterable {
    /// 硬边界：允许区域边缘为硬墙。
    case hard
    /// 软边界：同硬边界，但被拖动中的气球不受边界约束。
    case soft
    /// 连接：允许区域为多矩形并集。
    case connected
    /// 广域：外接矩形为区域，屏外顶点受横向吸引力。
    case wideArea
    /// 选定显示器：等同硬边界，区域由App层给出。
    case selectedDisplays
}

/// 充气位置。
public enum GasPlacement: String, Codable, Sendable, CaseIterable {
    case nozzle
    case cursor
    case uniform
}

/// 放气位置（需求：气嘴凭空移除、气嘴向外放气带推力、鼠标位置、均匀）。
public enum DeflatePlacement: String, Codable, Sendable, CaseIterable {
    case nozzleRemove
    case nozzleVent
    case cursor
    case uniform
}

/// 过充恢复的扣减位置。
public enum RecoveryLocation: String, Codable, Sendable, CaseIterable {
    case skin
    case nozzle
}

/// 物理层设置：与技术架构第5节映射表一一对应的值类型，全部SI单位。由`SettingsStore`换算后整包传入`PhysicsWorld.step`，
/// 与上次不同时，环境类字段（气压、重力、柔软程度、介质密度）按「大幅变更过渡时长」线性过渡（Q20、Q21）。
/// 球皮手势的风格（决策152）。
public enum SurfaceGestureStyle: String, Codable, CaseIterable, Sendable {
    /// **新默认**：抓住光标按下时压住的那一片球皮，之后鼠标移动就是**把这个点拉向光标**。
    /// 方向由光标往哪走隐含决定，所以不需要shift再去切「按压／拉扯」。
    case cursorPull
    /// 旧行为：力沿受力面法向，shift切换向内按压与向外拉扯，受力面随光标每次移动重选。
    case normalPress
}

/// 球皮拉伸性质（决策159）：一只气球的几何与材料，λ_std、λ_max、未拉伸厚度都由它们推出来。
/// 默认值＝需求方2026-09-14提供的平铺尺寸与12英寸／16英寸口径，与`BalloonCalibration`逐位一致。
public struct LatexProperties: Equatable, Codable, Sendable {
    /// 平铺主体宽度、长度、含气嘴全长、气嘴宽度，m。
    public var flatBodyWidth: Double = BalloonCalibration.flatBodyWidth
    public var flatBodyLength: Double = BalloonCalibration.flatBodyLength
    public var flatTotalLength: Double = BalloonCalibration.flatTotalLength
    public var flatNeckWidth: Double = BalloonCalibration.flatNeckWidth
    /// 标准与极限状态的主体剪影宽度，m（出厂为12英寸与16英寸）。
    public var standardBodyWidth: Double = BalloonCalibration.standardBodyWidth
    public var maxBodyWidth: Double = BalloonCalibration.maxBodyWidth
    /// 乳胶密度，kg/m³，与整只气球的乳胶质量，kg。
    public var latexDensity: Double = BalloonCalibration.latexDensity
    public var latexMass: Double = PhysicsConstants.latexMass
    /// Mooney-Rivlin两项系数，Pa，以及有限拉伸硬化指数。
    public var c1: Double = 0.18e6
    public var c2: Double = 0.018e6
    public var hardenExponent: Double = 4.0
    /// 可选自定义单调张力曲线（R23）。为nil时使用Mooney-Rivlin参数。
    public var customCurve: MaterialCurveConfiguration? = nil

    public init() {}

    /// 剪影方向的标准与极限拉伸比。
    public var lambdaStd: Double { standardBodyWidth / max(flatBodyWidth, 1e-9) }
    public var lambdaMax: Double { maxBodyWidth / max(flatBodyWidth, 1e-9) }
    /// 未拉伸乳胶双层面积，m²：主体按椭圆、气嘴按矩形（与`BalloonCalibration`同一口径）。
    public var unstretchedAreaTwoLayers: Double {
        let body = Double.pi / 4.0 * flatBodyLength * flatBodyWidth
        let neck = max(flatTotalLength - flatBodyLength, 0) * flatNeckWidth
        return 2.0 * (body + neck)
    }
    public var unstretchedThickness: Double {
        latexMass / max(latexDensity, 1e-9) / max(unstretchedAreaTwoLayers, 1e-12)
    }
    /// 按这组性质造律。全部取默认时与`LatexLaw.calibrated`逐位相同。
    public var law: LatexLaw {
        if let curve = customCurve {
            return LatexLaw(c1: c1, c2: c2, t0: unstretchedThickness, lambdaMax: curve.maxStretch,
                            hardenExponent: hardenExponent, customCurve: curve)
        }
        return LatexLaw(c1: c1, c2: c2, t0: unstretchedThickness, lambdaMax: lambdaMax, hardenExponent: hardenExponent)
    }
}

/// Q62的产品设置值。2.x World适配层把这两个开关转换成原型的`HandRotationSettings`。
public struct HandRotationOptions: Equatable, Codable, Sendable {
    public var allowRotationWhileMoving: Bool
    public var allowSpinWhileGrabbed: Bool

    public init(allowRotationWhileMoving: Bool = true, allowSpinWhileGrabbed: Bool = true) {
        self.allowRotationWhileMoving = allowRotationWhileMoving
        self.allowSpinWhileGrabbed = allowSpinWhileGrabbed
    }
}

/// Q65的用户休眠偏好。是否达到静止及稳定接触入睡由2.x世界配置另行裁决。
public struct BalloonSleepOptions: Equatable, Codable, Sendable {
    public var enabled: Bool
    public var stillSeconds: Double

    public init(enabled: Bool = true, stillSeconds: Double = 3.0) {
        self.enabled = enabled
        self.stillSeconds = stillSeconds
    }
}

public struct PhysicsSettings: Equatable, Codable, Sendable {
    // MARK: 环境（变更时过渡）
    /// 环境气压p_env，Pa，≥0。
    public var ambientPressure: Double = PhysicsConstants.standardAtmosphere
    /// 环境介质。
    public var ambientMedium: GasSpecies = .air
    /// 重力加速度大小（带符号），m/s²；负值翻转上下。
    public var gravity: Double = PhysicsConstants.standardGravity
    /// 全局气球柔软程度s_soft∈[0,100]；0为刚体模式，100为零张力模式。
    public var softness: Double = 50

    // MARK: 时间
    /// 时间速度倍率，0等同暂停，最大10。
    public var timeScale: Double = 1.0

    // MARK: 过渡
    /// 大幅变更过渡时长，s，默认与最低0.5。
    public var majorChangeTransitionDuration: Double = 0.5
    /// 单次充气平滑时长，s，默认0.1，可为0。
    public var singlePuffSmoothingDuration: Double = 0.1

    // MARK: 气量
    /// 启用过充。关闭时一切超过标准状态的充气动作被忽略。
    public var allowOverInflation: Bool = true
    /// 过充恢复速率滑块[0,100]；0不恢复，100为0.2 s从极限回到标准。需求方2026-09-15定默认为「60 s从极限回到标准」，
    /// 按需求的线性映射对应滑块1/3（整数滑块表示不了，见口径清单Q38）。
    public var overInflationRecoverySlider: Double = 100.0 * 0.2 / 60.0
    /// 过充恢复位置。
    public var overInflationRecoveryLocation: RecoveryLocation = .skin
    /// 单次充气量，m³（环境压强口径的体积）。
    public var singleInflateVolume: Double = 771.12e-6
    /// 单次放气量，m³。
    public var singleDeflateVolume: Double = 771.12e-6
    /// 充气位置。
    public var inflatePlacement: GasPlacement = .nozzle
    /// 放气位置。
    public var deflatePlacement: DeflatePlacement = .nozzleRemove
    /// 球皮自然漏气开关与速率，m³/s。
    public var skinLeakEnabled: Bool = false
    public var skinLeakRate: Double = 4.28e-6
    /// 气嘴自然漏气开关与速率，m³/s（带推力）。
    public var nozzleLeakEnabled: Bool = false
    public var nozzleLeakRate: Double = 4.28e-6
    /// 自动充气位置（只用`.uniform`与`.nozzle`）。
    public var autoInflatePlacement: GasPlacement = .nozzle
    /// 自动充气速率，m³/s。
    public var autoInflateRate: Double = 514.08e-6

    // An absent override keeps pre-existing Codable physics settings at 1×.
    public static let continuousInflationRange = 1.0...20.0
    private var continuousInflationOverride: Double?
    public var continuousInflationMaxMultiplier: Double {
        get { Self.checkedInflationMultiplier(continuousInflationOverride ?? 1) }
        set {
            let value = Self.checkedInflationMultiplier(newValue)
            continuousInflationOverride = value == 1 ? nil : value
        }
    }

    public static func checkedInflationMultiplier(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        return min(max(value, continuousInflationRange.lowerBound), continuousInflationRange.upperBound)
    }

    /// Scale only positive continuous input. Endpoints use each body's actual
    /// reference moles (including its size, material, holes and softness).
    public func continuousInflationMultiplier(moles: Double, empty: Double, maximum: Double) -> Double {
        guard let configured = continuousInflationOverride,
              moles.isFinite, empty.isFinite, maximum.isFinite, maximum > empty else { return 1 }
        let fraction = min(1, max(0, (moles - empty) / (maximum - empty)))
        return 1 + (Self.checkedInflationMultiplier(configured) - 1) * fraction
    }

    /// 自动充气持续到极限（MAX）为止；关闭时在标准状态停止。默认开启。
    public var autoInflateToMax: Bool = true
    /// 「气体流动阻力」全局调参量：腔间导通率缩放，1.0对应500 Pa压差下1 s流过四分之一个标准腔气量。
    public var gasFlowConductanceScale: Double = 1.0

    // MARK: 退避
    /// 最大挤压量滑块[0,100]；100永不退避。需求未给默认值，见Q37（暂取50）。
    public var maxSqueezeSlider: Double = 50
    /// 「被压扁」退避的面积亏空滑块[0,100]；100表示这一条永不触发退避（决策164、166）。
    /// 与上面那条的区别：`maxSqueezeSlider`量的是**被压掉的宽度比例**，这一条量的是**面积亏空**，
    /// 两者互不覆盖——半进半出的球宽度只被压掉0.06到0.45，却已经丢了一半面积。
    /// **做成滑块是需求方2026-09-17要求的**：原来它是个写死的0.28，
    /// 于是用户把挤压滑块调到激进值想看气球被压扁时，这一条仍然在28%就把球退避走了。
    public var maxAreaDeficitSlider: Double = 45
    /// 气球之间挤压的最大挤压量滑块[0,100]；100表示球间挤压永不触发退避（需求方2026-09-16）。
    /// 与窗口挤压分开：拖动时球撞球本来就该先变形，用同一个阈值会让它过早退避。默认放宽到80。
    public var maxBalloonSqueezeSlider: Double = 80
    /// 向窗口后方退避：开关与概率[0,100]。需求方2026-09-15确认默认后方90%、前方10%（Q37）。
    public var retreatBehindEnabled: Bool = true
    public var retreatBehindProbability: Double = 90
    /// 向窗口前方退避：开关与概率[0,100]。两者都启用时前方 = 100 - 后方（C3）。
    public var retreatFrontEnabled: Bool = true
    public var retreatFrontProbability: Double = 10
    /// 退避的窗口遮盖阈值[0,1]（需求方2026-09-16）：窗口盖住一只气球包围盒的这个比例时，它就退避。
    /// 0.9表示被盖住九成才退避。这条规则的用意是「窗口面积不足以安全容纳它」，也就是**被整个包住**；
    /// 定得太低会把正常的挤压也判成退避：本机实测阈值0.5时，一个覆盖60%屏幕的窗口就会让3只里2只
    /// 永久停在退避层、再也不与窗口交互（需求方2026-09-16反馈「窗口挤压失效」）。
    /// 介于两者之间的挤压仍由`maxSqueezeSlider`那条负责。
    /// 另有一条无条件规则：该层可用面积（允许区域减去窗口覆盖）装不下这一层的气球时，全部退避
    /// （「窗口面积不足以安全容纳任何气球」）。挤压量`maxSqueezeSlider`那条触发仍然保留，三者取先满足的。
    public var retreatCoverageThreshold: Double = 0.9
    /// 遮盖退避的返回回滞：遮盖比例降到`阈值 - 回滞`以下才回普通层，避免在阈值附近来回跳。
    public var retreatCoverageHysteresis: Double = 0.15
    /// 退避瞬间与随后0.3 s内的顶点速度上限，m/s（需求方2026-09-16）：
    /// 不限时窗口突然压上来会把气球弹出去，观感是瞬移（本机实测顶点速度到30.85 m/s）。
    public var retreatMaxSpeed: Double = 0.9
    /// 单帧质心位移上限，米/帧（决策181，需求方2026-09-17「能否专门针对单帧大量位移设置刚体速度上限？
    /// 正常抛掷不会一帧跳大半个屏幕」）。60 Hz下0.040 m/帧等效2.4 m/s。
    ///
    /// **它只在两个窄窗口内生效**，不是全局兜底：一是「正在退避中」的限速窗口
    /// （与`retreatMaxSpeed`同一个0.35 s窗口），二是「刚进普通层」之后的0.35 s。
    /// 定它为可调是决策181 的硬要求之一：旁边已经有一个可调的同类判据（`retreatMaxSpeed`）时，
    /// 新判据也必须可调，否则它会悄悄盖过用户的设置。取无穷大即关掉这道闸。
    /// 作用域为什么不是全局，见`PhysicsWorld.clampFrameDisplacement`的注释与那里列的实测数字。
    public var maxFrameDisplacement: Double = 0.040
    /// 窗口接触造成的单帧质心搬运上限，米/帧（需求方2026-09-18 第10条）。默认与决策181 同为40 mm。
    ///
    /// **与`maxFrameDisplacement`是两道互不重叠的闸**，故意分成两个可调项：
    /// 决策181 那道的作用域是「退避限速窗口内」与「刚进普通层的0.35 s」两段，为的是拦住**换层**
    /// 那一下；它管不到「球一直在普通层、窗口把它推着走」这条路径，而需求方看到的瞬移正在这条路径上
    /// （窗口快照30 Hz、物理60 Hz，两次采样之间的窗口位移被当成一次搬运一口气施加；节能静止档
    /// 把采样降到2 Hz时再乘15倍）。真正的对策是逐帧插值（`WindowFrameInterpolator`），
    /// 这道闸只是**兜底**——插值管不到的路径（采样真的断了一大段、窗口瞬间跳到别处、
    /// 显示器重排导致窗口表整体平移）仍然会一口气推一大段，这时宁可夹住。
    ///
    /// 只在「这一帧确实与某个窗口接触过」时生效（`frameContacts`里有`windowID != nil`的观测），
    /// 屏幕边墙那种`windowID == nil`的接触不算——那是决策147 明确不该碰的刚体运动的一部分。
    /// 抓取／拖动／贴住的球同样豁免，理由与决策181 那道一致。取无穷大即关掉这道闸。
    public var maxContactTransportPerFrame: Double = 0.040

    // MARK: 数量与边界
    /// 最大气球数量，1到200。
    public static let maximumSupportedBalloonCount = 200
    public var maxBalloonCount: Int = 20
    /// 多显示器行为。
    public var boundaryMode: BoundaryMode = .hard

    // MARK: 摩擦
    /// 气球间摩擦滑块[0,100]，默认80（μ=1.0）。
    public var balloonFrictionSlider: Double = 80
    /// 窗口摩擦滑块[0,100]，默认60（μ=0.375）。
    public var windowFrictionSlider: Double = 60

    // MARK: 连接
    /// 橡皮筋刚度，N/m（Q28：50 mm拉伸产生0.05 N）。
    public var rubberBandStiffness: Double = 1.0

    /// 缺键的旧`applySettings`命令仍需可解码；nil按两项都允许处理。当前 owned World 使用抓取自转选项。
    public var handRotationOptions: HandRotationOptions? = nil

    public var effectiveHandRotationOptions: HandRotationOptions { handRotationOptions ?? HandRotationOptions() }

    public var balloonSleepOptions: BalloonSleepOptions? = nil

    public var effectiveBalloonSleepOptions: BalloonSleepOptions { balloonSleepOptions ?? BalloonSleepOptions() }

    public init() {}

    // MARK: 派生量

    /// 气球间摩擦系数μ。
    public var balloonFriction: Double { SoftnessMapping.frictionCoefficient(balloonFrictionSlider) }
    /// 窗口摩擦系数μ。
    public var windowFriction: Double { SoftnessMapping.frictionCoefficient(windowFrictionSlider) }

    // MARK: 按压与拉扯（需求方2026-09-15）
    /// 1倍力度的外力大小，N。早先的默认按「round标准形态在主体侧面按压时内陷约2 cm」标定（决策76的标定基准），现行默认见下。
    /// 按压与拉扯共用这一项，加力键按`surfaceForceBoostMultiplier`倍。
    /// 2026-12-06（用户：「需要调整默认设置，以及设置允许的范围到你推荐的值……我们可以不为了这个功能而重做物理」）由5 N改为30 N，
    /// 设置范围0到50 N。App世界（`ProductionWorld`、无重力、按住4 s）在**轮廓最宽的顶点**处实测：Round 5 N 0.2 mm、
    /// 20 N 0.9 mm、50 N 2.1 mm、100 N 4.4 mm、270 N 12.0 mm（2 cm约需450 N），notes 50 N 13.7 mm；
    /// 七个形状在按压、拉扯、光标往里与往外四种动作下50 N结口都不起折，70 N起拉扯时结口出现1到2 mm的折，
    /// 270 N按压时结口缠成4到5 mm的折（可见尖刺）。故默认30 N（加力键1.5倍为45 N，仍在无折范围）、上限50 N；
    /// 要在1倍力度上达到早先的2 cm标定，须先修按住时结口受到的整体惯性（见2026-12-06的需求记录）。
    /// 以下为历史口径（参考世界、按压点在顶点平均质心的侧方）：
    /// 2026-09-15随局部刚度修复（决策79、Q44）由0.08 N重新标定为5 N：修复前的膜可以把弧长在环上自由重分配，
    /// 局部凹陷几乎不花力气。数量级也随之进入按膜张力估算的区间（T≈310 N/m、D≈0.3 m时2 cm量级为数十牛顿）。
    /// 实测口径是产品手势（左键一律抓住、光标落在球面上、按压同时抓着，`press_main.swift --quasi --grab`）：
    /// 4 N内陷16.7 mm、5 N内陷19.9 mm、6 N内陷23.1 mm、8 N内陷29.2 mm，20 N以上向深度上限饱和而不穿透；
    /// 拉扯6 N外凸13.6 mm。设置界面（P5）的取值范围当时建议0到20 N（2026-12-06起为0到50 N，见上）。
    /// 数值比早先记的20 N小，是因为那次测量里有很大一部分力被虚假自转吃掉了（决策88修掉之后同样的力形变更大）。
    public var surfaceForceNewtons: Double = 30.0
    /// 加力键（默认option）的力度倍率。1.5：默认30 N × 1.5 = 45 N，仍在结口不起折的50 N以内（2026-12-06）；
    /// 早先取1.5而不是2.0的理由是5 N × 1.5 = 7.5 N已到2.6 cm（参考世界、旧按压点口径）。
    public var surfaceForceBoostMultiplier: Double = 1.5
    /// 外力斜坡时长，s：力不是瞬时加满，与现实一致。
    public var surfaceForceRampSeconds: Double = 0.15
    /// 受力面宽度，m（约三指并拢）。沿球皮弧长分布，中心最强、两端归零。
    public var surfaceForcePatchWidth: Double = 0.06
    /// 内陷（或外凸）深度上限，相对受力点到质心的初始距离。现实里手指按到一定深度就碰到对侧球皮。
    /// 接近上限时力平滑衰减到零。（决策79给膜加上局部刚度之前，不设上限时0.75 N就把球皮推穿、面积塌到4%。）
    /// 渐进阻力的深度口径（决策144）：被压掉这个比例的宽度时阻力开始明显介入。
    /// 由0.45收到0.20——需求方2026-09-16「考虑加重那个让气球逐渐脱离鼠标拖拽的机制」。
    /// 实测按压+拖拽下的腔间自交累计由8699降到1612（treble 5658→150、donut 1193→90）。
    /// 代价：5 N那一档的内陷一字未动（19.89 mm，仍是守门值），但**20 N那一档由58.44掉到52.08 mm**
    /// （-10.9%，质心漂移同时由134.86降到88.94 mm）——决策144原记的「20 N 58.44 mm一字不差」有误，
    /// 已在决策149更正。内陷变浅、漂移变小正是加重阻力想要的方向，不是回归。
    public var surfaceForceMaxDepthFraction: Double = 0.20
    /// 球皮拉伸性质（决策159，需求方2026-09-17需求6）。默认值就是2026-09-14按实测平铺尺寸做的标定，
    /// 所以不改任何一项时与`LatexLaw.calibrated`逐位相同、参考对照不动。
    public var latex = LatexProperties()
    /// 逐气体的摩尔质量覆盖（决策159），kg/mol。键为`GasSpecies.rawValue`，缺省用内置值。
    public var gasMolarMass: [String: Double] = [:]
    /// 用户自定义的气体（IF-5）。世界在`updateSettings`里同步进`GasSpecies`的注册表，
    /// 之后命令、快照与IPC都能用这些名字；空表示只有内置五种。
    public var customGases: [GasDefinition] = []
    /// 球皮手势的风格（决策152，需求方2026-09-16「command+左键按压改成选项」）。
    public var surfaceGestureStyle: SurfaceGestureStyle = .cursorPull
    /// 橡皮筋的松弛量（决策150）：链长相对自然长度的富余，决定垂坠幅度。
    /// 自然长度取的是建连那一刻的两端距离，不给富余的话新建出来是一条绷直的线。
    /// 0.15是**代理定的初值，待需求方确认**：给大了两球靠近时绳子会垂出一大坨。
    public var rubberBandSlack: Double = 0.15
    /// 受力面推进速度上限，m/s：超过时外力平滑衰减到零，且子步末直接把受力面沿受力方向的速度限到这个值
    /// （多出的动量按质量还给整只气球，决策79）。自碰撞的接触半径是3 mm，受力面每子步推进超过这个尺度
    /// 就会直接穿过对侧球皮。静止时不起作用，因此不改变稳态内陷深度。
    public var surfaceForceMaxSpeed: Double = 0.8
    /// 受力面的「手的有效质量」，kg（决策79）：按压与拉扯时把这个质量按权重加到受力面顶点的惯性上（只进惯性，不受重力）。
    /// 受力面本身只有约两克，物理量级的力（2 cm内陷需要20 N）直接作用其上时一个子步就给它几十米每秒的速度增量：
    /// 按压会穿过对侧球皮，拉扯会把球皮反复拽出又弹回，靠不对称的迎风阻力把整只气球「游」出去（实测质心到6 m/s）。
    /// 现实中被推动的是手臂而不是球皮。静力平衡与质量无关，因此它只改变瞬态、不改变内陷深度与力度的关系。
    /// 0.3 kg是实测的折中：再小则拉扯不稳，再大则自平衡的反作用力过多落在其余顶点上、气球会从「手」下面滑开。
    public var surfaceForceHandMass: Double = 0.3
    /// 按住期间整只气球的刚体阻尼，1/s（决策87、88、91）：手按着球皮时，球不会自己转起来、也不会自己滑走。
    /// 只作用于刚体模态，不碰形变；松手即失效。自转直接压住，平移压的是「相对抓取目标」的速度，
    /// 因此不妨碍用户拖动，反而让气球贴着光标走（本机实测光标走300 mm，跟随率由0.872升到0.988）。
    /// 没有它时，按压20 N会让气球自旋到23 rad/s（本机实测；膜约束与形状匹配的刚体分量已按决策88扣掉，这是剩下的部分）。
    /// 决策91把默认值由12提到300：抓取与按压作用在同一点时，按压每子步把球皮压凹、抓取又把整只球拽回来，
    /// 形成一股恒定的爬行注入，稳态速度与本系数成反比。实测按住4 s的质心位移：12为117 mm、60为32 mm、300为9 mm
    /// （屏上约1 mm，已不可见）。阻尼按指数形式施加，对任意系数都稳定。
    public var surfaceForceBodyDamping: Double = 300.0
    /// 受力面局部阻尼系数，1/s：外力只经位置约束反抗，瞬态会过冲并把球皮推穿（0.75 N时面积塌到7%，本机实测）。
    /// 阻尼在静止时为零，不改变稳态内陷深度，只压掉过冲。
    public var surfaceForceDamping: Double = 60.0

    /// 充气时自动打结（需求方2026-09-15确认，默认开）：对任何增加气量的充气操作，先把气嘴打结再进气。
    /// 关掉时保持气嘴当前状态，放空到1%以下自动解结（Q24）后再充气，气会边充边从气嘴喷出、气球被推力带飞。
    public var autoTieOnInflate: Bool = true

    /// 按形状的尺寸倍率（Q41，需求方2026-09-15确认）：键为`BalloonShape.rawValue`，缺省1.0；限制在0.25到4。出生时作用于资产三帧与面积表。
    public var shapeSizeScale: [String: Double] = [:]
    /// Q71：每种形状的新球颈部柔软度默认值。出生时复制；物理映射待P3-D2b接入。
    public var shapeNeckSoftnessDefault: [String: Double] = [:]
    public func neckSoftnessDefault(for shape: String) -> Double {
        let value = shapeNeckSoftnessDefault[shape] ?? 50
        return value.isFinite ? min(max(value, 0), 100) : 50
    }
    /// 全局尺寸倍率（需求方2026-09-17需求3之二）：乘在逐形状倍率之上，同样限制在0.25到4。
    public var globalSizeScale: Double = 1.0
    public func sizeScale(for shape: String) -> Double {
        let s = shapeSizeScale[shape] ?? 1.0
        let g = globalSizeScale.isFinite ? min(max(globalSizeScale, 0.25), 4.0) : 1.0
        let perShape = s.isFinite ? min(max(s, 0.25), 4.0) : 1.0
        // 合成之后再夹一次：两个都取到4倍时会到16倍，出生几何会大到离谱
        return min(max(perShape * g, 0.25), 4.0)
    }
    /// 退避挤压门限q_th = 滑块/100；滑块100永不退避（返回无限大）。
    /// 球间挤压的退避阈值（决策125）。
    public var balloonSqueezeThreshold: Double {
        maxBalloonSqueezeSlider >= 100 ? Double.infinity : max(0.0, maxBalloonSqueezeSlider) / 100.0
    }

    public var squeezeThreshold: Double {
        maxSqueezeSlider >= 100 ? Double.infinity : max(0.0, maxSqueezeSlider) / 100.0
    }

    /// 「被压扁」退避的面积亏空门限[0,1]；滑块100时为无穷大（这一条关掉）。
    public var areaDeficitThreshold: Double {
        maxAreaDeficitSlider >= 100 ? Double.infinity : max(0.0, maxAreaDeficitSlider) / 100.0
    }
    /// 有效过渡时长（最低0.5 s）。
    public var effectiveTransitionDuration: Double { max(0.5, majorChangeTransitionDuration) }
    /// 有效时间倍率（裁剪到[0,10]）。
    public var effectiveTimeScale: Double { min(max(timeScale, 0.0), 10.0) }
    /// 后方退避概率[0,1]（两者都启用时前方 = 100 - 后方）。
    public var behindRetreatChance: Double {
        if !retreatBehindEnabled && !retreatFrontEnabled { return 0 }
        if retreatBehindEnabled && !retreatFrontEnabled { return 1 }
        if !retreatBehindEnabled && retreatFrontEnabled { return 0 }
        return min(max(retreatBehindProbability, 0), 100) / 100.0
    }
    /// 是否有任一退避方向启用。
    public var retreatEnabled: Bool { retreatBehindEnabled || retreatFrontEnabled }

    /// For the active medium use this World's definition, never a registration
    /// or molar override belonging to a different World.
    var localAmbientMolarMass: Double? {
        guard !ambientMedium.isLiquid else { return nil }
        return gasMolarMass[ambientMedium.rawValue]
            ?? customGases.first(where: { $0.id == ambientMedium.rawValue })?.molarMass
    }

    /// 环境类字段是否需要过渡（与另一份设置相比）。
    public func needsEnvironmentTransition(from other: PhysicsSettings) -> Bool {
        let ordinary = ambientPressure != other.ambientPressure || gravity != other.gravity || softness != other.softness
            || ambientMedium != other.ambientMedium
        return ordinary || localAmbientMolarMass != other.localAmbientMolarMass
    }
}
