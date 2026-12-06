import Foundation

/// 环境介质状态：压强、密度、温度、重力。全部SI。
public struct GasEnvironment: Equatable, Sendable {
    /// 环境压强p_env，Pa，允许为0。
    public var pressure: Double
    /// 环境介质密度ρ_env，kg/m³。
    public var density: Double
    /// 温度，K。
    public var temperature: Double
    /// 重力加速度向量，m/s²。默认(0, -g)。负重力设置由调用方翻转。
    public var gravity: Vector2

    public init(pressure: Double, density: Double, temperature: Double = PhysicsConstants.environmentTemperature,
                gravity: Vector2 = Vector2(x: 0, y: -PhysicsConstants.standardGravity)) {
        self.pressure = pressure
        self.density = density
        self.temperature = temperature
        self.gravity = gravity
    }

    /// 20°C、1 atm空气。
    public static let standardAir = GasEnvironment(
        pressure: PhysicsConstants.standardAtmosphere,
        density: PhysicsConstants.airDensityStandard
    )

    /// 由介质种类与压强构造，密度按理想气体律或液体常数。
    public static func make(medium: GasSpecies, pressure: Double, gravity: Double = PhysicsConstants.standardGravity) -> GasEnvironment {
        GasEnvironment(
            pressure: pressure,
            density: medium.environmentDensity(pressure: pressure, temperature: PhysicsConstants.environmentTemperature),
            gravity: Vector2(x: 0, y: -gravity)
        )
    }

    /// R·T，J/mol。
    public var rt: Double { PhysicsConstants.gasConstant * temperature }
}

/// 软体求解的运行参数（每子步不变的部分）。
public struct SolverOptions: Equatable, Sendable {
    /// Actual current global rigid mode, not a requested transition endpoint.
    var localNeckRigidMode: Bool = false
    /// 形状匹配每子步推进比例β。
    public var shapeMatchingBeta: Double = 0.05
    /// 重力开关（试验与调试用）。
    public var gravityEnabled: Bool = true
    /// 浮力开关。
    public var buoyancyEnabled: Bool = true
    /// 阻力开关。
    public var dragEnabled: Bool = true
    /// 阻力系数。
    public var dragCoefficient: Double = PhysicsConstants.dragCoefficientSphere
    /// 附加质量系数。
    public var addedMassCoefficient: Double = PhysicsConstants.addedMassCoefficientSphere
    /// 张力缩放k(s)（柔软程度滑块）；0表示零张力模式。
    public var tensionScale: Double = 1.0
    /// 速度每秒保留比例（Q29：0.4，即0.985^60）；1.0为不加阻尼（参考试验用）。
    public var velocityRetentionPerSecond: Double = 1.0
    /// 逐边长度相对未拉伸长度的硬上限（需求方2026-09-16：避免局部被拉到不真实的长度）。
    /// 默认无限大，参考试验因此逐位不变；世界按产品值注入。约束系统在重载荷下解不完，
    /// 个别边会被拉到λ二三十（口径见决策95），观感是球皮被扯出一条线。
    public var maxEdgeStretch: Double = .infinity
    /// 顶点速度上限，m/s（需求方2026-09-16：避免瞬移）。默认无限大，参考试验因此逐位不变；世界按产品值注入。
    /// 气球本身是轻的、受阻力限制的，正常运动远低于这个量级（挤压回弹的峰值只有0.58 m/s）；
    /// 会冲到十几二十米每秒的只有「窗口突然压上来」这类瞬态，观感就是瞬移。
    /// 轮廓环流阻尼（决策142）：每子步扣掉环上平均切向速度的这个比例。0为关闭；参考试验保持0。
    public var contourCirculationDamping: Double = 0
    /// 振动阻尼强度（决策118）：每子步扣掉高频残差的这个比例。0为关闭；参考试验与资产管线保持0。
    public var vibrationDamping: Double = 0
    /// 振动阻尼的低通时间常数，s（决策118）。比它慢的运动原样保留。
    public var vibrationDampingTau: Double = 0.08
    /// 喉道目标λ按相邻腔的充气程度封顶（决策118）。参考试验与资产管线保持false。
    public var throatFollowsChamberInflation: Bool = false
    /// 喉道目标面积重解的压差死区（相对值，决策114）。0为关闭；参考试验与资产管线保持0。
    public var throatPressureDeadband: Double = 0
    /// 喉道目标面积的一阶低通时间常数，s（决策114）。0为关闭；参考试验与资产管线保持0。
    public var throatTargetSmoothing: Double = 0
    /// 空气阻力不得增大角动量（决策112）。参考试验与资产管线保持false，产品路径开启。
    public var dragAngularClamp: Bool = false
    public var maxVertexSpeed: Double = .infinity
    /// 刚体运动的绝对速度上限，m/s（决策120）：顶点上限只夹形变，整体平移另按这个兜底。
    public var maxRigidSpeed: Double = .infinity
    /// 腔面积约束开关（默认开；资产管线的未充气松弛只用膜边与弯曲平滑时关闭）。
    public var areaConstraintEnabled: Bool = true
    /// 腔面积约束单子步每顶点最大修正位移，m（无限大为不限制，参考试验用）。密排深度重叠时面积误差可达一半，
    /// 一次投影会把每个顶点推出几厘米并与接触互相拉扯到发散；限幅后面积在多个子步内恢复，正常运行时远不触及。
    public var maxAreaCorrection: Double = .infinity
    /// 膜张力弯曲约束的强度倍率（决策79）：0为关闭（参考试验与资产管线的松弛路径保持v1.3口径），
    /// 1为按膜线张力F = 2T(λ_eq)·D标定。见`SoftBalloon.projectMembraneBending`与Q44。
    public var membraneBendingScale: Double = 0
    /// 膜跨度与弯曲约束单子步每顶点最大修正位移，m。深度重叠或窗口突跳时目标与当前形状可能相差几厘米，
    /// 不限幅会在一个子步内把顶点甩出去。
    public var maxBendingCorrection: Double = 0.03
    /// 膜约束求解器（决策80）：`.iterative`为多尺度Jacobi扫掠（决策79），`.implicit`为带状Cholesky直接解。
    /// 膜子系统的求解方式。`implicitArea`把腔面积作为硬约束行并入同一线性系统（决策97，首发后的求解器探索）。
    public enum MembraneSolver: String, Equatable, Sendable { case iterative, implicit, implicitArea }
    public var membraneSolver: MembraneSolver = .iterative
    /// 隐式解组装的最大跨度（决策97）：0表示与迭代版同样用全部跨度。带宽为4×跨度+1，
    /// 因此这是「刚度对每子步耗时」的旋钮：单尺度算子是高通的，宽凹坑是它的慢模态，必须有粗跨度才压得住。
    public var implicitMaxStride: Int = 0
    /// 迭代求解器每子步的扫掠次数（一次扫掠 = 由粗到细走一遍全部跨度）。
    public var membraneIterations: Int = 4
    /// 同一跨度内Jacobi累加后施加的欠松弛系数。
    public var membraneRelax: Double = 0.3
    /// 修正中当作搬运（同步移动子步起点、不进入速度回算）的比例，相当于给膜的形变模态加阻尼。
    public var membraneTransport: Double = 0.25
    /// The stored velocity reads the real motion: the history transport of each substep is kept apart from it
    /// (option, default false; see `SoftBalloon.velocityCarry`). The motion is the same either way.
    public var storedVelocityExcludesTransport: Bool = false
    /// 形状匹配也扣掉转动分量（决策88）：设计5.5只扣了平移，转动「靠阻尼」。膜变硬、力度到物理量级之后，
    /// 持续偏心的形变会逐子步注入角动量，按压时气球会自旋。默认false保持参考试验逐位不变，世界设true。
    public var removeShapeMatchingSpin: Bool = false
    /// 交界死区，相对目标跨度长度：气嘴与喉道交界附近关键形态与平衡形态有毫米级差异，容忍这个比例内的偏差。
    public var membraneDeadBand: Double = 0.25

    public init() {}
}

/// 半平面墙：满足n·x ≥ offset为自由区。用于屏幕边界与试验中的墙。
public struct HalfPlaneWall: Equatable, Sendable {
    public var normal: Vector2
    public var offset: Double
    public var velocity: Vector2
    public var friction: Double

    public init(normal: Vector2, offset: Double, velocity: Vector2 = .zero, friction: Double = 0.6) {
        self.normal = normal
        self.offset = offset
        self.velocity = velocity
        self.friction = friction
    }
}
