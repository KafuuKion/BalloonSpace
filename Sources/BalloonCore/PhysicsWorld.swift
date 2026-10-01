import Foundation

/// 一只气球在世界中的实例（世界内部状态）。
final class BalloonInstance {
    let id: BalloonID
    var shape: BalloonShape
    var color: BalloonColor
    /// 图案叠加选择（需求1下半，图案批次4，IF-7）：与`color`同一口径，世界只透传给渲染。
    var decor: BalloonDecor = .none
    var layer: BalloonLayer = .normal
    /// 这一层是不是**用户显式摆的**（右键菜单／IPC 的`setLayer`，决策165／IF-6）。
    ///
    /// 退避、抓取前移、贴住、回普通层都把它清成false。存在的理由只有一个：
    /// 存档要能把「用户手动设的层级」与「退避退出来的层级」分开存、分开恢复
    /// （需求方2026-09-18 的优先缺陷：恢复出来的`.behind`没有退避状态，四条返回判据一条都不进）。
    var layerIsExplicit = false
    var body: SoftBalloon
    var gas: GasNetwork
    var retreat = RetreatStateMachine()
    /// 本次退避是在哪一帧进去的（`PhysicsWorld.tick`）；-1＝当前没有退避。纯诊断量。
    var retreatEnteredTick: Int = -1
    /// 帧首算过的两个触发量，留给诊断读（`balloonctl retreat`）。
    /// 存下来而不是诊断时重算：`applyCrowdingRetreat`每帧本来就对普通层的球算一次，
    /// 重算一遍是白花O(顶点数)。退避中的球帧首不走那一段，诊断时再补算。
    var frameAreaDeficit: Double = 0
    var frameWorstSqueeze: Double = 0
    /// 用户在菜单里给这一只勾了「禁用退避」（需求方2026-09-18菜单变更第2项，IF-9）。
    /// 逐球开关，与全局的「允许向前／后方退避」两个设置是两个轴，随存档持久化。
    var retreatDisabled = false
    /// Q71逐球颈部柔软度覆盖值。P3-D2b接入模型前仅随命令、快照和存档传递。
    var neckSoftnessOverride: Double?
    var neckSoftnessDefault: Double = 50
    var sizeScale: Double = 1
    var sizeMultiplier: Double = 1
    var isSelected = false
    var isRemoving = false
    /// 自动解结的触发臂：气量≥1%标准量时上膛，降到1%以下时解结一次并放下；用户可在未充气状态重新打结（Q24）。
    var autoUntieArmed = true
    /// 本帧窗口与边界接触观测（按窗口去重）。
    var frameContacts: [WindowContactObservation] = []
    /// 本帧接触法向（逐顶点，渲染外投影用）。
    var contactNormals: [Int: ContactNormalSnapshot] = [:]
    /// 本帧开始时的质心（决策181 的单帧位移上限拿它做基准）。
    /// 在`beginFrame`最开头登记，那时`applyCrowdingRetreat`还没换层、子步也还没跑。
    var frameStartCentroid: Vector2 = .zero
    /// 上一帧末的层级。换层要与它比，而不是与帧首层级比：`setLayer`在命令处理阶段就生效，
    /// 那时`beginFrame`还没登记帧首状态。
    var lastFrameEndLayer: BalloonLayer = .normal
    /// 「刚进普通层」的剩余计时，s（决策181）。进普通层是窗口碰撞由关到开的那一刻，
    /// 埋在窗口里的穿透从这一帧起才变成真的，正是决策169 那382 mm 的机理。
    /// 走`returnToNormal`时`retreat.speedLimitRemaining`本来就点着，这一份是给显式`setLayer`用的。
    var normalLayerEntryRemaining: Double = 0
    /// 「出生时留白装不下」的观察窗口还剩几帧（编排者2026-09-18 定案）。
    /// 大于0表示这只球出生时哪一维都塞不进留白，接下来每帧末查一次真自交；
    /// 查出来就换到后方层，查不出来就当它扛得住、留在普通层被压扁。归零即不再查。
    var spawnFitWatchFramesRemaining: Int = 0
    /// 出生时刻（世界时间，s）。窗口接触斜坡的起点要取「窗口首次出现」与它的较晚者：
    /// 决策173 的斜坡只认**新出现的窗口**，而需求方那条复现里窗口早就在、新的是气球，
    /// 于是接触在第0帧全额施加（交接段第十节怀疑2，人为让斜坡生效后首交错帧 0→2或3）。
    let bornAt: Double

    init(id: BalloonID, shape: BalloonShape, color: BalloonColor, body: SoftBalloon, gas: GasNetwork,
         bornAt: Double = 0) {
        self.id = id
        self.shape = shape
        self.color = color
        self.body = body
        self.gas = gas
        self.bornAt = bornAt
    }
}

/// 软体气球世界（开发指引10.1契约）。除`step`外没有任何会改变世界状态的公开方法。
///
/// 每个tick：应用设置（环境类字段过渡）→ 处理命令 → 把Δ = 时间速度×真实经过秒数切成≤1/240 s的子步（上限32）→
/// 每子步固定顺序：气体网络 → 外力与预测 → 接触（边界、窗口、气球间）→ 腔面积 → 逐边 → 形状匹配 → 附着 → 速度回算 →
/// 帧末退避状态机与快照。所有随机来自注入的`RandomSource`。
public final class PhysicsWorld {
    public static let substepDuration: Double = 1.0 / 240.0
    public static let maxSubsteps: Int = 32
    /// P1程序化圆形：主体顶点数（含两个气嘴角点）与半径。
    public static let roundBodyVertexCount = 60
    public static let roundStandardRadius = PhysicsConstants.standardDiameter / 2.0
    /// 气嘴区预拉伸比（算法设计5.9第6步取1.15）。
    public static let nozzleLambdaStd = 1.15
    /// 气嘴区形状匹配刚度倍率：结口比膜硬，避免落地或打结时被揉皱翻折。
    public static let nozzleShapeStiffnessScale = 4.0
    /// 面积约束单子步每顶点最大修正（世界用）。无限大 = 保持零柔度：超容量密排时腔面积必须赢过接触（互相嵌入而不是塌缩），
    /// 曾试过5 mm限幅，60只以上密排在几十帧内塌缩到负面积。
    public static let maxAreaCorrectionPerSubstep = Double.infinity
    /// 喉道区目标面积单子步最大变化倍率（世界用）：越过压力峰值时「脖子鼓起」约0.2 s完成。
    public static var throatTargetGrowthLimit = 1.05
    /// 每tick最多出生的气球数：「新增N只」分多个tick出现，让接触约束有时间推开重叠。
    public static let maxSpawnsPerTick = 2
    /// 外力给足所需的最低气量（相对标准状态）。低于它按比例淡出，见`applySurfaceForce`。
    public static let surfaceForceFullFill = 0.35
    /// 深度重叠判定：两球质心距离小于等效半径之和的该比例时，改用整体（刚体）分离，不做顶点对胶囊接触。
    public static let deepOverlapRatio = 0.85
    /// 深度重叠整体分离的单子步最大位移（每对），m，与每只气球每子步的总位移上限。
    public static let deepOverlapStep = 0.002
    public static let deepOverlapTotalStep = 0.004
    /// L3自动降级（技术架构7.2）：某层气球标准面积之和超过允许区域面积的该比例时，该层气球间碰撞退化为整体分离（包围圆），
    /// 因为顶点对胶囊接触与零柔度面积约束在无处可去时互相拉扯会撕开膜面；200只密排（5.7倍超容量）必然进入此档。
    public static let l3FillFraction = 0.7

    public private(set) var settings: PhysicsSettings
    private var environment: EnvironmentTransition
    private var rng: RandomSource
    /// 球皮拉伸性质造出来的律（决策159）。改动**只对之后出生的气球生效**：
    /// `SoftBalloon`与`GasNetwork`都把它存成`let`，已有气球要重置才会采用新性质。
    private var law = LatexLaw.calibrated
    private var balloons: [BalloonInstance] = []
    private var nextID: BalloonID = 1
    private var tick = 0
    private var simTime = 0.0
    private var isPaused = false
    private var nextGas: GasSpecies = .air
    private var grab: PointAttachment?
    /// 按压/拉扯球皮的当前状态（决策76）。
    private var surfaceForce: SurfaceForceState?
    /// 抓取目标的速度（米每秒，按帧差分）：按住期间的平移阻尼相对它，光标不动才算「按住」。
    private var grabTargetVelocity: Vector2 = .zero
    private var lastGrabTarget: Vector2?
    /// 上一帧的模拟时长（秒），给抓取目标速度做差分用。
    private var lastFrameDuration: Double = 1.0 / 60.0

    struct SurfaceForceState {
        var balloonID: BalloonID
        var mode: SurfaceForceMode
        var normal: Vector2?
        var worldPoint: Vector2
        var boosted: Bool
        /// 按下那一刻的光标世界坐标（决策152）：光标拉扯档用「自按下以来的移动方向」定方向。
        var origin: Vector2?
        var elapsed: Double = 0
        /// 按下瞬间受力点到质心的距离，作为深度上限的基准。
        var referenceRadius: Double?
        /// 受力面顶点与权重，按下时固定；光标移动时清空重取。
        var patch: [(Int, Double)] = []
    }
    private var drag: (id: BalloonID, anchor: SoftAnchor, target: Vector2)?
    private var pins: [BalloonID: PointAttachment] = [:]
    private var rubberBands: [RubberBand] = []
    /// 每根橡皮筋的珠子链，按band编号（决策150）。只影响连接线的画法，不进子步、不推气球。
    private var chains: [Int: RopeChain] = [:]
    private var nextBandID = 1
    private var sharedNodes: [SharedNozzleNode] = []
    private var lastObstacles = ObstacleSnapshot.empty
    /// `lastObstacles`里普通层窗口裁剪到允许区域后的**并集**面积，随窗口表一起更新（见`step`）。
    /// 缓存而不是每次现算：`rectUnionArea`是 O(n² log n)，一帧要读三次。
    private var lastWindowUnionArea: Double = 0
    /// 上一tick见过的窗口矩形：同一障碍物快照被连续两个tick消费（追踪30 Hz、物理60 Hz）时不重复做扫掠。
    private var lastSeenWindowFrames: [Int: BoardRect] = [:]
    /// 诊断口径：自碰撞胶囊半径（m）。用于区分「自交是探测带太窄」还是「修正方向不对」。
    static var diagnosticsCapsuleRadius: Double = 0.003
    /// 自碰撞解缠（决策122）。
    public static var selfCollisionUntangle = true
    public static var untangleRelaxation = 0.10
    public static var untangleMinRing = 8
    /// 接触的法向阻尼（决策141）：相对法向速度按比例扣掉，给接触一点粘性。
    /// 0.5是扫出来的——0.2与0.8都更差（PBD的位置搬运式阻尼过量会反向注入能量）。
    public static var contactNormalDamping = 0.5
    /// 翻转区兜底（决策123）：每子步向静息形状的刚体拟合靠拢的比例，以及触发的面积比门槛。
    public static var unfoldRate = 0.20
    public static var unfoldFloor = 0.03
    /// 被夹住时的刚体速度保留率（每秒）。**实测无效，默认关闭**：窗口以40 mm/s推一只球顶到边界后，
    /// 最大顶点速度涨到3.76 m/s，但质心速度始终只有0.014到0.034 m/s——抖的不是刚体，
    /// 而是顶点42到44那一小撮局部（决策129的否定结论）。开关留着以便再验。
    public static var pinchedRigidDamping = 1.0
    /// 橡皮筋珠子链（决策150）：中间珠子数与每帧的松弛迭代轮数。
    /// 8颗珠子、12轮，代价是每根每帧约108次两点投影，与一只64顶点气球跑一次`projectEdges`同量级。
    public static var ropeBeadCount = 8
    public static var ropeIterations = 12
    /// 抓取弹簧（决策131）：开关、角频率（rad/s，决定跟手时间）、阻尼比、力上限（N）、
    /// 以及合力里「按质量摊到全身」的比例（其余按锚点权重局部施加）。
    public static var grabSpringEnabled = true
    public static var grabAngularFrequency = 26.0
    public static var grabDampingRatio = 0.9
    public static var grabMaxForce = 2.0
    public static var grabBodyShare = 0.6
    /// 拥挤/遮盖退避的驻留时间（s，决策133）。「压到什么程度」的门槛统一走
    /// `settings.squeezeThreshold`（决策134），不再另设硬编码值。
    public static var crowdRetreatDelay = 0.6
    /// 「被压扁」这一条的驻留期（秒，决策169）。**比其他两条长得多，而且必须长**：
    /// 拥挤与遮盖都是结构性条件（这一层装不下、被整个盖住），成立了就该退；
    /// 而「被压扁」在日常使用里**天天发生**——一个窗口扫过去就会把气球压瘪一下，
    /// 那正是需求方想看到的互动，不是要退避的信号。只有**一直**压着不放才说明它被卡住了。
    /// 0.6秒时需求方实测「开启后方退避后窗口完全和气球没有任何互动了」。
    public static var crushRetreatDelay = 3.0
    /// 因「被压扁」退避的球，重叠比例降到这个值以下就回普通层（决策169）。
    /// 不能取0：静止的窗口永远不会完全让开，取0等于球一退避就永远消失
    /// （决策166 之前是靠`driftOutOfCover`碰巧绕开了这件事，而需求方要求关掉那个漂移）。
    /// 也不能「躲够久就无条件回去」：那会回到窗口内部，一帧之内被接触求解弹出382 mm。
    public static var crushReleaseMaxOverlap = 0.25
    /// 自碰撞专用胶囊半径，m（决策122）。
    public static var selfCapsuleRadius = 0.016
    public static var selfRadiusNearRing = 12.0
    public static var selfRadiusFarRing = 26.0
    /// 球皮外力生效期间抓取的跟随比例（决策121）。
    /// 外力生效期间把抓取放软（决策121的想法）。**默认1.0＝关闭，实测这条路走不通**（决策151）：
    /// 它原本写在一段从未执行过的死代码里（决策149），真的接到弹簧路径上之后逐档扫描，
    /// 0.90与0.75与关闭时几乎逐位相同（左耳距比0.5877／0.5881对0.5876），
    /// 0.50直接失稳（质心飞490 mm、转角-77度、耳朵一点没被压到），0.25更糟（腔面积比0.865、喉道λ掉到0.22）。
    /// 也就是说没有可用窗口：有效的档位都会把球甩飞，不甩飞的档位都等于没开。开关留着以便再验。
    public static var grabFollowUnderSurfaceForce = 1.0
    /// 拥挤判据的安全余量（决策117）：空闲面积要能装下最大的那只气球的这个倍数。
    public static var crowdingSafetyFactor = 2.0
    private var contactSolver = ContactSolver()
    private var lastStepDuration = 0.0
    /// 按住持续充放气的状态（需求方2026-09-16）。
    private var inflateHold: (id: BalloonID, deflate: Bool, cursor: Vector2?)?
    /// 「一次单次充气量」对应的按住时长，s。
    public static let inflateHoldPeriod = 0.5

    /// 待出生队列（形状、颜色、图案叠加选择、可选的恢复状态）。
    private var spawnQueue: [(BalloonShape, BalloonColor, BalloonDecor, RestoreState?)] = []
    /// Read only on the world-owning thread, then publish under the App lock.
    public var hasPendingBirths: Bool { !spawnQueue.isEmpty }

    /// 从持久化快照恢复一只气球时要还原的状态（IF-2）。
    struct RestoreState {
        var position: Vector2
        var fill: Double
        var species: GasSpecies
        var tied: Bool
        var autoInflating: Bool
        var layer: BalloonLayer
        /// 见`WorldCommand.restoreBalloon`：false（含老存档）时世界给它一份可返回的退避状态。
        var layerIsExplicit: Bool
        /// 逐球「禁用退避」（IF-9）。存档里没有这个键时为false，与改动前逐位相同。
        var retreatDisabled: Bool = false
        var neckSoftnessOverride: Double? = nil
        var neckSoftnessDefault: Double? = nil
        var sizeScale: Double? = nil
        var sizeMultiplier: Double? = nil
    }
    /// 已登记的资产（按形状）。
    private var meshes: [BalloonShape: BalloonMeshAsset] = [:]

    public init(settings: PhysicsSettings, rng: RandomSource) {
        self.settings = settings
        self.environment = EnvironmentTransition(settings: settings)
        self.rng = rng
        // 出生时也要同步一次（IF-5）：`updateSettings`只在设置**变了**的时候跑，
        // 构造时给进来的自定义气体不会经过它，否则第一条`setGas`就找不到这个名字
        GasSpecies.registerCustomGases(settings.customGases)
        GasSpecies.molarMassOverride = settings.gasMolarMass
    }

    /// 当前有效环境（过渡中的值）。
    public var currentEnvironment: GasEnvironment { environment.environment }

    // MARK: - step

    /// 走一帧。`maxSubsteps`是这一帧的子步数上限（决策192 的建议 hunk）：
    /// 传 nil（默认）＝用全局`PhysicsWorld.maxSubsteps`，与原来逐位相同。
    /// 节能档要的是「世界慢下来」而不是「一帧里补算24个子步」——`delta`一大子步数就顶到封顶，
    /// CPU 反而更高（决策188 量到 idle 档 51%），当时是靠喂固定小 dt 绕开的，这里给一条干净的入口。
    public func step(realElapsed: Double, obstacles: ObstacleSnapshot, commands: [WorldCommand],
                     maxSubsteps: Int? = nil) -> WorldSnapshot {
        let t0 = DispatchTime.now().uptimeNanoseconds
        lastObstacles = obstacles
        let disconnectingWindowIDs = ObstacleSnapshot.disconnectingWindowIDs(
            presentWindowIDs: Set(obstacles.windows.map(\.id)),
            events: obstacles.windowLifecycleEvents,
            removedWindowIDs: obstacles.removedWindowIDs)
        if !disconnectingWindowIDs.isEmpty {
            let removed = Set(disconnectingWindowIDs)
            rubberBands.removeAll { band in
                if case .window(let id, _) = band.endpoint { return removed.contains(id) }
                return false
            }
            pruneChains()
        }
        // 并集面积一帧只算一次：`windowLayerCrowding()`一帧要被读三次
        // （帧首`applyCrowdingRetreat`、帧末`endFrame`、出快照时的诊断），而窗口表一帧只换一次
        if let bounds = obstacles.allowedBounds {
            lastWindowUnionArea = PhysicsWorld.rectUnionArea(
                obstacles.windows.filter { $0.layer == .normal }.map { $0.frame }, clippedTo: bounds)
        } else {
            lastWindowUnionArea = 0
        }
        for c in commands { apply(c) }
        var spawned = 0
        while !spawnQueue.isEmpty && spawned < PhysicsWorld.maxSpawnsPerTick {
            let (shape, color, decor, restore) = spawnQueue.removeFirst()
            if balloons.count + 0 >= settings.maxBalloonCount { spawnQueue.removeAll(); break }
            spawn(shape: shape, color: color, decor: decor, restore: restore)
            spawned += 1
        }
        let scale = settings.effectiveTimeScale
        let delta = max(realElapsed, 0) * scale
        // 按住持续充放气（需求方2026-09-16）：按实际时长连续加减量，速率为每0.5 s一次「单次充气量」
        if let hold = inflateHold, delta > 0, let b = instance(hold.id) {
            let share = delta / PhysicsWorld.inflateHoldPeriod
            let env = currentEnvironment
            let cursorChamber = hold.cursor.flatMap { chamber(of: b.body, containing: $0) }
            if hold.deflate {
                b.gas.removePuff(volume: settings.singleDeflateVolume * share, placement: settings.deflatePlacement,
                                 cursorChamber: cursorChamber, env: env, smoothing: 0)
            } else {
                if settings.autoTieOnInflate && !b.body.isTied {
                    b.body.isTied = true
                    b.autoUntieArmed = false
                }
                b.gas.addPuff(volume: settings.singleInflateVolume * share, species: nextGas,
                              placement: settings.inflatePlacement, cursorChamber: cursorChamber, env: env,
                              smoothing: 0, allowOverInflation: settings.allowOverInflation)
            }
        }
        if !isPaused && delta > 0 {
            var n = Int((delta / PhysicsWorld.substepDuration).rounded(.up))
            n = max(1, min(n, maxSubsteps ?? PhysicsWorld.maxSubsteps))
            let dt = delta / Double(n)
            beginFrame(frameDt: delta)
            for _ in 0..<n { substep(dt: dt) }
            endFrame(frameDt: delta)
            simTime += delta
        }
        tick += 1
        lastStepDuration = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9
        return makeSnapshot()
    }

    // MARK: - 命令

    private func apply(_ command: WorldCommand) {
        switch command {
        case let .addBalloon(shape, color, decor, count):
            for _ in 0..<max(count, 0) { spawnQueue.append((shape, color, decor, nil)) }
        case let .restoreBalloon(shape, color, position, fill, species, tied, autoInflating, layer, decor,
                                 layerIsExplicit, retreatDisabled, neckSoftnessOverride, neckSoftnessDefault, sizeScale,
                                 sizeMultiplier):
            spawnQueue.append((shape, color, decor, RestoreState(position: position, fill: fill, species: species,
                                                          tied: tied, autoInflating: autoInflating, layer: layer,
                                                          layerIsExplicit: layerIsExplicit,
                                                          retreatDisabled: retreatDisabled,
                                                          neckSoftnessOverride: neckSoftnessOverride,
                                                          neckSoftnessDefault: neckSoftnessDefault,
                                                          sizeScale: sizeScale,
                                                          sizeMultiplier: sizeMultiplier)))
        case let .removeBalloon(id):
            if let b = instance(id) {
                b.isRemoving = true
                releaseAttachments(of: id)
            }
        case let .inflate(id, mode, cursor):
            if let b = instance(id) { inflate(b, mode: mode, cursor: cursor) }
        case let .setGas(id, species):
            if let b = instance(id) {
                b.gas.replaceGas(with: species, env: currentEnvironment, tensionScale: currentOptions().tensionScale)
            }
        case let .setNextGas(species):
            nextGas = species
        case let .inflateHoldBegin(id, deflate, cursor):
            if instance(id) != nil { inflateHold = (id, deflate, cursor) }
        case let .inflateHoldSet(deflate):
            if var h = inflateHold { h.deflate = deflate; inflateHold = h }
        case .inflateHoldEnd:
            inflateHold = nil
        case let .autoInflate(id, on):
            if let b = instance(id) {
                b.gas.autoInflateEnabled = on
                b.gas.autoInflateSpecies = nextGas
            }
        case let .openNozzle(id):
            instance(id)?.body.isTied = false
        case let .tieNozzle(id):
            instance(id)?.body.isTied = true
        case let .surfaceForceBegin(id, point, mode, boosted):
            if instance(id) != nil {
                surfaceForce = SurfaceForceState(balloonID: id, mode: mode, worldPoint: point,
                                                 boosted: boosted, origin: point)
            }
        case let .surfaceForceMove(point):
            surfaceForce?.worldPoint = point
            // 法向风格下受力面随光标重选（原行为）；光标风格下**不重选**——
            // 「抓住鼠标位置的那个点」意味着那片球皮从按下起就固定，光标只是它的目标（决策152）
            if settings.surfaceGestureStyle == .normalPress { surfaceForce?.patch = [] }
        case let .surfaceForceSet(mode, boosted):
            // 只换方向与力度：受力面、斜坡进度、参考半径都保留（决策85）
            surfaceForce?.mode = mode
            surfaceForce?.boosted = boosted
        case .surfaceForceEnd:
            if let state = surfaceForce, let b = instance(state.balloonID) { b.body.extraVertexMass = [] }
            // 球皮外力那条路径按下时也会发`grabBegin`（`InputRouter`），所以这里同样要还层级
            if let state = surfaceForce { restoreGrabPromotedLayer(state.balloonID) }
            surfaceForce = nil
        case let .grabBegin(id, point):
            if let b = instance(id) {
                // 点中正在退避的气球就把它提到最前层（需求方2026-09-16）：用户既然点得到它，
                // 就该能直接操作，不该还被压在窗口后面。
                // **前移只能是一次，不能是锁死**（需求方2026-09-17原话「预期行为是，这个前移仅一次，而不锁死」）：
                // 右键点在气球上也会先发`grabBegin`（决策126：按下即弹菜单会吞掉右键拖拽），
                // 于是右键点一下一只已退避的气球，它就被永久提到前层，而前层不与窗口碰撞（决策166），
                // 窗口从此再也碰不到它。原来这里的注释写着「松手之后按原来的条件决定回不回去」，
                // 但`grabEnd`既没有还层级、也没有记住被顶替掉的那一层，那句承诺没有实现。
                if b.layer != .normal && pins[id] == nil {
                    layerBeforeGrabPromotion[id] = b.layer
                    b.layer = .front
                }
                grab = PointAttachment(balloonID: id, kind: .grab, anchor: SoftAnchor.make(balloon: b.body, worldPoint: point), target: point)
                grabTargetVelocity = .zero
                lastGrabTarget = point
                b.body.grabBrakeState = 1.0
            }
        case let .grabMove(point):
            if let last = lastGrabTarget, lastFrameDuration > 0 {
                grabTargetVelocity = (point - last) * (1.0 / lastFrameDuration)
            }
            lastGrabTarget = point
            grab?.target = point
        case .grabEnd:
            // 松手要把动量交还给气球（需求方2026-09-16「让用户可以把气球丢出去，然后让空气阻力do the work」）：
            // 抓取是位置约束，快速拖动时超过单步上限的部分按搬运处理、不进速度回算，
            // 因此松手瞬间气球的速度几乎是零，观感是直接垂直掉下去。
            if let g = grab, let b = instance(g.balloonID), !PhysicsWorld.grabSpringEnabled {
                let throwSpeed = Swift.min(grabTargetVelocity.length, PhysicsWorld.maxThrowSpeed)
                if throwSpeed > 1e-6 {
                    let target = grabTargetVelocity * (throwSpeed / grabTargetVelocity.length)
                    let delta = target - b.body.centerVelocity
                    for i in 0..<b.body.vertexCount {
                        b.body.setVertex(i, velocity: b.body.velocities[i] + delta)
                    }
                }
            }
            if let g = grab { restoreGrabPromotedLayer(g.balloonID) }
            grab = nil
        case let .dragBegin(id, point):
            if let b = instance(id) {
                drag = (id, SoftAnchor.make(balloon: b.body, worldPoint: point), point)
            }
        case let .dragMove(point):
            drag?.target = point
        case .dragEnd:
            drag = nil
        case let .pin(id, point):
            if let b = instance(id) {
                pins[id] = PointAttachment(balloonID: id, kind: .pin, anchor: SoftAnchor.make(balloon: b.body, worldPoint: point), target: point)
                // 贴住是显式摆放层级，放弃抓取前移的归还，否则松手会把贴住那一层撤销
                layerBeforeGrabPromotion.removeValue(forKey: id)
                b.layer = pinnedLayer()
                b.retreat.reset()
                // 贴住那一层是抽签抽出来的、不是用户点的，而且贴住本身不进存档
                // （`WorldPersistence`不存`pins`）。存成「显式」会让下次启动永远留在那一层。
                b.layerIsExplicit = false
                b.retreatEnteredTick = -1
            }
        case let .unpin(id):
            if pins.removeValue(forKey: id) != nil, let b = instance(id) {
                layerBeforeGrabPromotion.removeValue(forKey: id)
                b.layer = .normal
                b.retreat.reset()
                b.layerIsExplicit = false
                b.retreatEnteredTick = -1
            }
        case let .connect(idA, idB):
            connectBalloons(idA, idB)
        case let .connectToWindow(id, windowID, localPoint):
            connectToWindow(id, windowID: windowID, localPoint: localPoint)
        case let .connectToWindowEdge(id, windowID, anchor):
            connectToWindowEdge(id, windowID: windowID, anchor: anchor)
        case let .reconnectConnectionToWindowEdge(connectionID, windowID, anchor):
            reconnectConnectionToWindowEdge(connectionID, windowID: windowID, anchor: anchor)
        case let .bindForever(ids):
            bindForever(ids)
        case let .disconnect(ids, kinds):
            disconnect(ids: ids, kinds: kinds)
        case let .disconnectConnection(id):
            rubberBands.removeAll { $0.id == id }
            pruneChains()
        case let .setLayer(ids, layer, sticky):
            // 用户的显式摆放（IF-6，决策165）：不进退避状态机，所以它会一直留在那一层。
            // 顺手把残留的退避状态清掉，否则下一帧退避的返回判据可能把它拽回普通层。
            for id in ids {
                guard let b = instance(id), !b.isRemoving else { continue }
                // 显式选择优先于抓取前移的归还：菜单里点了层级项就以它为准，
                // 否则松开右键（菜单关闭时才发`grabEnd`）会把用户刚选的层级撤销
                layerBeforeGrabPromotion.removeValue(forKey: id)
                b.retreat.reset()
                b.layer = layer
                // 存档要能把这一层与「退避退出来的层」分开（需求方2026-09-18）：
                // 只有走到这里的层级才是用户点出来的，下次启动照原样摆回去、不归还。
                //
                // 合并时定的口径（退避轨的存档字段 × 菜单轨的两级移动）：**只有 `sticky` 才算显式**。
                // 「仅单次移动」本来就该被退避的返回判据收回去，存成显式层级会让它重启之后
                // 永远留在那一层——正是退避轨这个字段要治的那个毛病。
                b.layerIsExplicit = sticky && (layer != .normal)
                b.retreatEnteredTick = -1
                // 「仅单次移动」（需求方2026-09-18菜单变更第2项）：挪这一次，但不锁定。
                // 登记成一次「用户手动触发的退避」，返回判据与「压扁」同口径，窗口让开就自己回来。
                // 回普通层这一档不登记：`.normal`本来就是返回的终点，再挂一个返回判据没有意义。
                if !sticky && layer != .normal {
                    b.retreat.forceRetreat(blockers: [], crowded: false, manualOnce: true,
                                           speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
                    // 与其余几处 `forceRetreat` 同一口径：进退避就记帧号（诊断量）
                    b.retreatEnteredTick = tick
                }
            }
        case let .setRetreatDisabled(id, disabled):
            // IF-9：逐球「不参与任何退避原因」。触发侧的四处判断见`applyCrowdingRetreat`、
            // `endFrame`（挤压）、出生装不下那条观察窗口、`recoverCollapsedBalloon`。
            guard let b = instance(id), !b.isRemoving else { break }
            b.retreatDisabled = disabled
            // 勾上那一刻正退避中的球要立刻回来，否则它会停在退避层直到用户取消勾选——
            // 退避层不与窗口碰撞，没有任何力推得动它（决策169 那条老坑）。
            // 走`returnToNormal`而不是直接赋值是为了拿到那0.35秒限速：回去的瞬间它可能正埋在窗口里。
            // 显式`setLayer(sticky: true)`摆过的球`isRetreated`为假，这里不动它——显式摆放优先。
            if disabled && b.retreat.isRetreated && pins[id] == nil {
                b.retreat.reset()
                returnToNormal(b)
            }
        case let .setColor(id, color):
            instance(id)?.color = color
        case let .setNeckSoftnessOverride(id, value):
            guard let b = instance(id), !b.isRemoving else { break }
            if let value {
                guard value.isFinite else { break }
                b.neckSoftnessOverride = min(max(value, 0), 100)
            } else {
                b.neckSoftnessOverride = nil
            }
        case let .setSizeMultiplier(id, value):
            if let b = instance(id), !b.isRemoving { resize(b, multiplier: value) }
        case let .setDecor(id, decor):
            // IF-8：只透传，不解析、不校验（下标越界或配置已改时渲染侧自己退回「没有图案」）。
            instance(id)?.decor = decor
        case let .applySettings(newSettings):
            updateSettings(newSettings)
        case .setOverloaded:
            // 1.x世界没有Q65可选容差；2.x适配层消费此命令。
            break
        case let .registerMesh(asset):
            if let shape = BalloonShape(rawValue: asset.shape) { meshes[shape] = asset }
        case .pause:
            isPaused = true
        case .resume:
            isPaused = false
        case let .selectionChanged(ids):
            let set = Set(ids)
            for b in balloons { b.isSelected = set.contains(b.id) }
        }
    }

    /// 设置整包更新（经`WorldCommand.applySettings`）：环境类字段变化触发过渡，其余立即生效。
    private func updateSettings(_ newSettings: PhysicsSettings) {
        if newSettings == settings { return }
        let needsTransition = newSettings.needsEnvironmentTransition(from: settings)
        settings = newSettings
        // 球皮拉伸性质与气体摩尔质量（决策159）：律只对之后出生的气球生效，摩尔质量立刻生效
        law = newSettings.latex.law
        // 先同步注册表再同步覆盖表（IF-5）：覆盖表的setter会按注册表重算摩尔质量缓存
        GasSpecies.registerCustomGases(newSettings.customGases)
        GasSpecies.molarMassOverride = newSettings.gasMolarMass
        // 「下一次充入的气体」可能被用户从设置里删掉了，退回空气而不是留一个悬空的名字
        if !GasSpecies.isRegistered(nextGas.rawValue) { nextGas = .air }
        if needsTransition { environment.retarget(settings: newSettings) }
    }

    /// 这只气球该受哪组边界墙约束：多显示器且非「广域」时按质心归属到最近的显示器。
    private func wallsFor(_ b: BalloonInstance) -> [HalfPlaneWall] {
        if frameWallsPerDisplay.count <= 1 { return frameWalls }
        let c = b.body.centroid
        var best = 0
        var bestDistance = Double.infinity
        for (i, d) in lastObstacles.displays.enumerated() {
            let dx = max(d.frame.minX - c.x, 0, c.x - d.frame.maxX)
            let dy = max(d.frame.minY - c.y, 0, c.y - d.frame.maxY)
            let distance = dx * dx + dy * dy
            if distance < bestDistance { bestDistance = distance; best = i }
        }
        return best < frameWallsPerDisplay.count ? frameWallsPerDisplay[best] : frameWalls
    }

    private func instance(_ id: BalloonID) -> BalloonInstance? {
        balloons.first { $0.id == id }
    }

    private func releaseAttachments(of id: BalloonID) {
        if grab?.balloonID == id { grab = nil }
        if inflateHold?.id == id { inflateHold = nil }
        if surfaceForce?.balloonID == id {
            instance(id)?.body.extraVertexMass = []
            surfaceForce = nil
        }
        if drag?.id == id { drag = nil }
        pins.removeValue(forKey: id)
        disconnect(ids: [id], kinds: .all)
    }

    /// 解除一批气球的连接（IF-4）。按`kinds`筛选种类：橡皮筋两端任一在集合里就断（气球与气球），
    /// 窗口橡皮筋只看气球端，共享气嘴把成员逐个摘掉、成员不足两只的节点整个撤销。
    private func disconnect(ids: [BalloonID], kinds: ConnectionKinds) {
        let set = Set(ids)
        if set.isEmpty || kinds.isEmpty { return }
        rubberBands.removeAll { band in
            switch band.endpoint {
            case let .balloon(other):
                guard kinds.contains(.rubberBandBalloon) else { return false }
                return set.contains(band.balloonA) || set.contains(other)
            case .window:
                guard kinds.contains(.rubberBandWindow) else { return false }
                return set.contains(band.balloonA)
            }
        }
        if kinds.contains(.sharedNozzle) {
            for node in sharedNodes { for id in set { node.remove(id) } }
            sharedNodes.removeAll { $0.members.count < 2 }
        }
        pruneChains()
    }

    /// 只保留还存在的橡皮筋的珠子链。
    private func pruneChains() {
        let alive = Set(rubberBands.map { $0.id })
        if chains.count != alive.count { chains = chains.filter { alive.contains($0.key) } }
    }

    /// 某根橡皮筋两端的世界坐标。窗口端在窗口不在追踪列表时返回nil。
    private func bandAnchors(_ band: RubberBand) -> (a: Vector2, b: Vector2)? {
        guard let a = instance(band.balloonA) else { return nil }
        let pa = SoftAnchor.knotMidpoint(balloon: a.body).position(in: a.body)
        switch band.endpoint {
        case let .balloon(idB):
            guard let bb = instance(idB) else { return nil }
            return (pa, SoftAnchor.knotMidpoint(balloon: bb.body).position(in: bb.body))
        case let .window(wid, offset):
            guard let w = lastObstacles.windows.first(where: { $0.id == wid }) else { return nil }
            guard let pb = windowBandPoint(band, frame: w.frame, offset: offset) else { return nil }
            return (pa, pb)
        }
    }

    private func windowBandPoint(_ band: RubberBand, frame: BoardRect, offset: Vector2) -> Vector2? {
        if let anchor = band.windowEdgeAnchor { return anchor.point(in: frame) }
        return Vector2(x: frame.x + offset.x, y: frame.y + offset.y)
    }

    /// 某根橡皮筋的珠子链中间点，供快照带给渲染层。
    private func ropePoints(_ band: RubberBand) -> [SIMD2<Float>] {
        guard let chain = chains[band.id] else { return [] }
        return chain.beads.map { SIMD2(Float($0.x), Float($0.y)) }
    }

    /// 每帧推进全部珠子链（决策150）。放在帧末、子步之外：绳子只由两端锚点驱动，不参与约束求解。
    private func stepRopes(frameDt: Double) {
        guard frameDt > 0, !rubberBands.isEmpty else { return }
        let env = currentEnvironment
        let opts = currentOptions()
        let gravity = opts.gravityEnabled ? env.gravity : .zero
        let retention = opts.velocityRetentionPerSecond
        for band in rubberBands {
            guard let chain = chains[band.id], let (pa, pb) = bandAnchors(band) else { continue }
            chain.step(anchorA: pa, anchorB: pb, restLength: band.restLength,
                       slack: settings.rubberBandSlack, gravity: gravity, dt: frameDt,
                       retentionPerSecond: retention, iterations: PhysicsWorld.ropeIterations)
        }
    }

    /// 退避后的限速时长，s。
    static let retreatSpeedLimitSeconds = 0.35
    /// 松手时交还给气球的最大速度，m/s（需求方2026-09-16「把气球丢出去」）。
    static let maxThrowSpeed = 4.0

    /// 某个窗口盖住了这只气球的大半（需求方2026-09-16：窗口面积不足以安全容纳它时应当退避）。
    /// 判据是包围盒与窗口的重叠面积占包围盒的比例超过`windowEngulfFraction`：这时它往哪个方向都出不去，
    /// 继续按逐顶点接触解算只会把它撕开（本机复现：窗口覆盖70%时出现那一帧面积比变成-0.086、顶点速度49.85 m/s）。
    /// 返回盖住它的那个窗口编号（没有则nil）。**必须把编号记成致压窗口**：
    /// 帧初的接触表刚被清空，若记成空集，同一帧末的返回判定会认为「没有窗口挡着」而立刻回到普通层，
    /// 层级每帧来回跳、退避等于没生效（本机实测覆盖85%时6只全部留在普通层）。
    private func engulfingWindowID(_ b: BalloonInstance) -> Int? {
        let threshold = Swift.min(Swift.max(settings.retreatCoverageThreshold, 0.05), 1.0)
        let (coverage, id) = windowCoverage(of: b)
        return coverage >= threshold ? id : nil
    }

    /// 单个窗口对这只气球包围盒的最大遮盖比例，以及那个窗口的编号。
    /// 用「单个窗口」而不是并集：这条规则问的是「有没有哪个窗口把它整个盖住了」，
    /// 被两个窗口各盖一半时它仍然有地方可去，属正常挤压。
    private func windowCoverage(of b: BalloonInstance) -> (coverage: Double, windowID: Int?) {
        let box = b.body.boundingBox
        let area = box.width * box.height
        guard area > 1e-12 else { return (0, nil) }
        var best = 0.0
        var bestID: Int?
        for w in lastObstacles.windows where w.layer == .normal {
            let x0 = Swift.max(w.frame.minX, box.minX), x1 = Swift.min(w.frame.maxX, box.maxX)
            let y0 = Swift.max(w.frame.minY, box.minY), y1 = Swift.min(w.frame.maxY, box.maxY)
            guard x1 > x0, y1 > y0 else { continue }
            let ratio = (x1 - x0) * (y1 - y0) / area
            if ratio > best { best = ratio; bestID = w.id }
        }
        return (best, bestID)
    }

    /// 退避到哪一层：被拖动中的气球退到窗口前方（需求方2026-09-16：顶撞窗口时允许退避且不丢拖拽焦点），
    /// 其余按前后方概率抽签。
    private func retreatLayer(for b: BalloonInstance) -> BalloonLayer {
        // 必须尊重「向前方退避」「向后方退避」两个开关（决策138）：原来两处都不看开关——
        // 被拖动中的球直接返回`.front`，其余按概率抽签也只在前后之间选，
        // 于是用户关掉了前方退避，气球照样往前退（需求方2026-09-16）。
        let front = settings.retreatFrontEnabled
        let behind = settings.retreatBehindEnabled
        if front && !behind { return .front }
        if behind && !front { return .behind }
        if !front && !behind { return .normal }   // 两个都关：不该退避，调用方已被`canRetreat`拦住
        if grab?.balloonID == b.id || drag?.id == b.id { return .front }
        return rng.nextUnitDouble() < settings.behindRetreatChance ? .behind : .front
    }

    /// 两个退避方向都关掉时，整套退避都不该发生。
    private var canRetreat: Bool {
        settings.retreatEnabled && (settings.retreatFrontEnabled || settings.retreatBehindEnabled)
    }

    /// 逐只气球的速度上限：气量低时收紧（需求方2026-09-16「未充气或气量少的气球拖到屏幕边缘时边缘异常跳动」）。
    /// 瘪气球的球皮是松弛的，被墙或窗口一顶，边界顶点就在接触面上来回弹；它本身也不该有快的运动。
    /// 气量到`surfaceForceFullFill`以上给足上限，以下按比例收紧，最低到四分之一。
    func vertexSpeedLimit(for b: BalloonInstance) -> Double {
        let base = PhysicsWorld.maxVertexSpeed
        guard base.isFinite, b.gas.standardMoles > 0 else { return base }
        let fill = b.gas.totalMoles / b.gas.standardMoles
        let k = Swift.min(Swift.max(fill / PhysicsWorld.surfaceForceFullFill, 0.25), 1.0)
        return base * k
    }

    /// 不可恢复状态的兜底：退到后方、复位形状、把气体按各腔标准量重新分布（需求方2026-09-16）。
    /// 总气量保持不变，只是重新摊开：翻转的多边形靠约束拉不回来，气体分布也可能已经跑偏。
    private func recoverCollapsedBalloon(_ b: BalloonInstance) {
        let gas = b.gas
        let total = gas.totalMoles
        let species = gas.dominantSpecies.isLiquid ? GasSpecies.air : gas.dominantSpecies
        let standard = gas.standardMolesPerChamber
        let sum = standard.reduce(0.0, +)
        if sum > 1e-18 && total.isFinite && total > 0 {
            for ci in 0..<gas.mixtures.count {
                gas.setMixture(GasMixture(species: species, moles: total * standard[ci] / sum), chamber: ci)
            }
        }
        gas.syncRegions()
        b.body.resetShapeToGoal()
        b.body.rescaleToGas(env: currentEnvironment, options: currentOptions())
        b.body.setUniformVelocity(.zero)
        // 勾了「禁用退避」的球**只复位、不换层**（IF-9，需求原文「不参与任何退避原因」）：
        // 复位是把翻转的多边形救回来，与层级无关；换层才是退避。两件事在这里拆开。
        if pins[b.id] == nil && !b.retreatDisabled {
            b.retreat.forceRetreat(blockers: [], crowded: false,
                                   speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
            b.layer = .behind
            b.layerIsExplicit = false
            b.retreatEnteredTick = tick
        }
        NSLog("BalloonSpace: 气球%d进入不可恢复状态，已复位并退避到后方", b.id)
    }

    /// 让因遮盖而退避的气球滑出致盖窗口，直到遮盖比例降到返回阈值以下。
    /// 速度取退避限速的一半，观感是「被窗口挤到一边」而不是瞬移；被拖动中的气球不干预。
    ///
    /// 注意它改的是**位置**不是速度：`translate`不动`previousPositions`，而`beginSubstep`开头就
    /// `previousPositions = positions`，所以这段位移永远不进速度回算。对一只抛出去的球，它表现为
    /// 「速度读数照常衰减、位置却走不动甚至往回退」——需求方说的「惯性运动不合理、出现路径修正」
    /// 就是这么来的（决策147）。因此下面两道闸都必须有：够不着的方向不推，它自己走得动就不代劳。
    private func driftOutOfCover(_ b: BalloonInstance, windowID: Int?, dt: Double) {
        guard dt > 0, grab?.balloonID != b.id, drag?.id != b.id else { return }
        guard let wid = windowID, let w = lastObstacles.windows.first(where: { $0.id == wid }) else { return }
        let box = b.body.boundingBox
        let c = Vector2(x: box.minX + box.width * 0.5, y: box.minY + box.height * 0.5)
        // 四个方向的脱离距离，取**目标仍在可用区域内**的那些里最短的；目标是让包围盒整体离开窗口矩形。
        // 原来是先取最短、再对「目标出界」整个反向（决策147修正）：窗口铺满整屏时四个方向的目标全都出界，
        // 反向之后既到不了任何出口、又保留着另一条轴算出来的距离，等于每帧把球往回按。
        // 实测窗口盖住屏幕96%时，抛出的球前进103 mm就停死在1.60 m不动、y在706到729 mm之间来回抖。
        // 一个可达方向都没有说明它是真被困住了，这时什么都不做，让它按自己的惯性飞。
        let left = c.x - (w.frame.minX - box.width * 0.5)
        let right = (w.frame.maxX + box.width * 0.5) - c.x
        let down = c.y - (w.frame.minY - box.height * 0.5)
        let up = (w.frame.maxY + box.height * 0.5) - c.y
        let bounds = lastObstacles.allowedBounds
        var dir = Vector2.zero
        var best = Double.infinity
        for (d, v) in [(left, Vector2(x: -1, y: 0)), (right, Vector2(x: 1, y: 0)),
                       (down, Vector2(x: 0, y: -1)), (up, Vector2(x: 0, y: 1))] where d > 0 && d < best {
            if let bounds {
                let target = c + v * d
                if target.x < bounds.minX || target.x > bounds.maxX
                    || target.y < bounds.minY || target.y > bounds.maxY { continue }
            }
            best = d
            dir = v
        }
        guard best.isFinite, best > 0 else { return }
        let speed = Swift.max(settings.retreatMaxSpeed, 1e-3) * 0.5
        // 它自己已经在往这个方向走、而且不比drift慢，就不用代劳（决策147）
        if b.body.rigidVelocity().vc.dot(dir) >= speed { return }
        b.body.translate(by: dir * (speed * dt))
    }

    /// 本帧是否存在方向大致相反的两处接触（被夹住）。
    private func hasOpposingContacts(_ b: BalloonInstance) -> Bool {
        let c = b.frameContacts
        guard c.count >= 2 else { return false }
        for (i, a) in c.enumerated() {
            for j in (i + 1)..<c.count where a.normal.dot(c[j].normal) < -0.55 { return true }
        }
        return false
    }

    // MARK: - 出生时装不下的球：事后自交判定（编排者2026-09-18 定案）

    /// 每帧末查一次：出生时哪一维都塞不进留白的球，是不是真被压出了自交。
    /// 是就换到后方层并记`spawnedBehind`（返回路径沿用`observeSpawnBehindRelease`）；
    /// 观察窗口（`spawnSelfIntersectionCheckFrames`帧）走完还没自交，就当这个形状扛得住，
    /// 留在普通层继续被压扁——需求方已验收的正是这条（决策169）。
    ///
    /// **每只球最多判一次**：换过层或者窗口走完，`spawnFitWatchFramesRemaining`就归零，
    /// 之后再也不进这段。所以 O(n²) 的自交检测每只球最多做`spawnSelfIntersectionCheckFrames`次。
    /// 代价（notes 96 顶点、环距>3 且排除气嘴区）：一帧约 4.3 千对线段求交、10 帧约 4.3 万对，
    /// 只在「出生时装不下」这一支发生；常规出生（找得到空位）连一次都不做。
    ///
    /// 放在退避那一整段**之后**、`clampFrameDisplacement`之前：
    /// 之后，是为了不让本帧的返回判据（`observeSpawnBehindRelease`）在同一帧把它又放回普通层；
    /// 之前，是为了让这次换层和退避换层一样被单帧位移上限看见（决策181）。
    private func applySpawnSelfIntersectionWatch() {
        for b in balloons where b.spawnFitWatchFramesRemaining > 0 {
            b.spawnFitWatchFramesRemaining -= 1
            // 已经被别的路径接管（退避、抓取前移、用户显式摆放、贴住、被删）就不再管它；
            // **手上正抓着或拖着的球也不动**：换层加形状复位发生在用户手里是一种瞬变，
            // 与`driftOutOfCover`不碰被拖动气球是同一条理由（决策147）。
            // `!b.retreatDisabled`：逐球「禁用退避」也盖住这一条（IF-9，它同样是「自动换层」）
            guard !b.isRemoving, b.layer == .normal, !b.retreat.isRetreated, pins[b.id] == nil,
                  !b.retreatDisabled,
                  grab?.balloonID != b.id, drag?.id != b.id, surfaceForce?.balloonID != b.id else {
                b.spawnFitWatchFramesRemaining = 0
                continue
            }
            guard hasTrueSelfIntersection(b.body) else { continue }
            b.spawnFitWatchFramesRemaining = 0
            b.layer = .behind
            b.layerIsExplicit = false
            b.retreat.forceRetreat(blockers: [], crowded: false, spawnedBehind: true,
                                   speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
            b.retreatEnteredTick = tick
            // 换层只是把压力撤掉，**已经形成的交错不会自己散开**——这一点是实测的：
            // 只换层不复位时，后方层里跑满2秒（120帧）之后那2对交错一位不动。
            // 状态文件第十节真因(c) 已经判过：「线穿过环」的拓扑不是局部法向修正能拆的，
            // 出路是「刚体拟合兜底一次性复位」（决策123 那条路）。这里正是它最合适的落点：
            // 球刚出生不到10帧，没有任何用户交互落在它身上，形状复位在观感上等于「它本来就是这样生出来的」，
            // 而`resetShapeToGoal`保持质心、把速度清零，也不会造成位移或者弹开。
            if PhysicsWorld.spawnBehindResetsShape {
                b.body.resetShapeToGoal()
                b.body.rescaleToGas(env: currentEnvironment, options: currentOptions())
                b.body.setUniformVelocity(.zero)
                keepInsideAllowedBounds(b)
            }
            limitRetreatSpeed(b)
            if PhysicsWorld.diagnosticRetreatCountsEnabled { PhysicsWorld.diagnosticSpawnedBehindCount += 1 }
        }
    }

    /// 复位之后把气球整体挪回允许区域内（只平移，不改形状）。
    ///
    /// **为什么必须有**（实测）：`resetShapeToGoal`是围绕**当前质心**把静息形状放回去的，
    /// 而被压扁的球质心常常已经贴到边上——band:0.90 那一档复位后包围盒上沿越过天花板约22 mm，
    /// 下一帧墙把那几个顶点推回来，单帧顶点速度冲到2.6 m/s，第3帧就重新折出2对自交
    /// （`--gravity 0` 对照同样如此，所以不是重力，就是这道墙）。挪回来之后没有这一下。
    /// `translate`不动`previousPositions`，而每个子步开头会把`previousPositions`对齐到`positions`，
    /// 所以这段位移不会变成速度（与决策147 记下的那条性质同源）。
    private func keepInsideAllowedBounds(_ b: BalloonInstance) {
        guard let bounds = lastObstacles.allowedBounds else { return }
        let box = b.body.boundingBox
        var d = Vector2.zero
        if box.maxX > bounds.maxX { d.x = bounds.maxX - box.maxX }
        if box.minX + d.x < bounds.minX { d.x = bounds.minX - box.minX }
        if box.maxY > bounds.maxY { d.y = bounds.maxY - box.maxY }
        if box.minY + d.y < bounds.minY { d.y = bounds.minY - box.minY }
        if d.x != 0 || d.y != 0 { b.body.translate(by: d) }
    }

    /// 轮廓上有没有**真自交**：两条边真正相交（不是靠近）。
    ///
    /// 口径与`scripts/dev/press_main.swift`、`scripts/dev/notes_spawn_main.swift`里的`bodyCrossings`
    /// 完全一致：环距大于`spawnSelfIntersectionMinRing`（相邻边共享顶点，必然「相交」），
    /// 并且排除气嘴区（气嘴被揉在一起是常态，不是缺陷）。
    /// 判到第一对就返回，不数总数——调用方只关心有没有。
    ///
    /// 写在这里而不是`SoftBalloon`/`ContactSolver`上：那两个文件这一轮归别的轨，
    /// 本轨不碰。要挪过去是纯搬运，没有依赖。
    private func hasTrueSelfIntersection(_ b: SoftBalloon) -> Bool {
        let n = b.vertexCount
        guard n > 5 else { return false }
        func isNozzle(_ v: Int) -> Bool {
            let r = b.regionOfVertex[v]
            return r >= 0 && b.regions[r].name == "nozzle"
        }
        let minRing = PhysicsWorld.spawnSelfIntersectionMinRing
        for i in 0..<n where !isNozzle(i) {
            let a1 = b.positions[i], a2 = b.positions[b.nextVertex[i]]
            var j = i + minRing
            while j < n {
                let d = abs(i - j)
                if Swift.min(d, n - d) > minRing, !isNozzle(j),
                   PolygonMath.segmentsIntersect(a1, a2, b.positions[j], b.positions[b.nextVertex[j]]) {
                    return true
                }
                j += 1
            }
        }
        return false
    }

    /// 「把这只球按**静止形状**放回当前位置」的外框（需求方1.1.0 实机第4、5条）。
    ///
    /// 边长取`goalWidth`——未受力时这只球在该轴上的自由宽度，与`observe`里算挤压量用的分母同一个量；
    /// 中心取当前包围盒的中心。取`max(goalWidth, 当前包围盒)`是因为退避层里球虽然舒展，
    /// 但`driftOutOfCover`推着它走时形状仍可能有残余变形，两者取大的那个，框只会更严不会更松。
    ///
    /// 只在`RetreatStateMachine.restShapeReleaseEnabled`打开时被判据真正用到；关着时白算一次
    /// （每帧每只球两次`goalWidth`，退避中的球才走到这里，代价可忽略）。
    private func restReleaseBox(_ b: BalloonInstance) -> BoardRect {
        let box = b.body.boundingBox
        let w = Swift.max(b.body.goalWidth(along: Vector2(x: 1, y: 0)), box.width)
        let h = Swift.max(b.body.goalWidth(along: Vector2(x: 0, y: 1)), box.height)
        let c = box.center
        return BoardRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
    }

    /// 回到普通层（决策169）。**必须和退避那一刻一样限速**：回去的瞬间球可能正埋在窗口里，
    /// 而普通层是与窗口碰撞的，接触求解会在**一帧**里把整个穿透推平——
    /// 实测90%覆盖的场景下单帧质心位移冲到382 mm，屏幕上就是需求方报的
    /// 「移开窗口后气球瞬间拉扯到整个屏幕高度然后瞬移到另一边」。
    /// 复用退避那条限速：0.35秒内把形变速度夹在`retreatMaxSpeed`以内，让它「挤出来」而不是「弹出去」。
    private func returnToNormal(_ b: BalloonInstance) {
        b.layer = .normal
        b.layerIsExplicit = false
        b.retreatEnteredTick = -1
        // 已经自己回到普通层了，抓取前移那笔归还作废（否则松手会把它按原层级又押回去）
        layerBeforeGrabPromotion.removeValue(forKey: b.id)
        b.retreat.beginSpeedLimit(seconds: PhysicsWorld.retreatSpeedLimitSeconds)
        limitRetreatSpeed(b)
    }

    /// 抓取把退避中的气球提到前层之前，它原来在哪一层。
    /// 键不存在＝这只球没有待归还的前移，或者用户已经显式摆过层级（`setLayer`/`pin`/`unpin`会把它清掉）。
    private var layerBeforeGrabPromotion: [BalloonID: BalloonLayer] = [:]
    /// 松手时把抓取前移顶替掉的层级还回去（需求方2026-09-17「这个前移仅一次，而不锁死」）。
    /// 只在「层级还是前移留下的那个`.front`、而且退避仍然成立」时归还：
    /// 期间若退避已经解除（`returnToNormal`会把记录清掉）或用户显式摆过层级，就什么都不做。
    private func restoreGrabPromotedLayer(_ id: BalloonID) {
        guard let original = layerBeforeGrabPromotion.removeValue(forKey: id) else { return }
        guard let b = instance(id), pins[id] == nil, b.layer == .front, b.retreat.isRetreated else { return }
        b.layer = original
    }

    // MARK: - 单帧位移上限（决策181）

    /// 一次「夹住」的来路。这道闸是兜底、不是物理规则，所以每次响都意味着有一条位置修正路径值得看一眼。
    public enum FrameDisplacementCause: String, Sendable {
        /// 这一帧刚退避换层（普通层 → 后方/前方）。
        case retreatLayerChange
        /// 这一帧刚回到普通层（`returnToNormal`，决策169 那条路径）。
        case returnToNormal
        /// 层级没动，但仍在退避的限速窗口内——多半是接触求解或别的位置修正。
        case positionCorrection
        /// 窗口接触把球一口气推了太远（需求方2026-09-18 第10条）。
        /// 与上面三条**不是同一道闸**：这条来自`settings.maxContactTransportPerFrame`，
        /// 作用域是「这一帧与窗口接触过」，与决策181 的两个窄窗口互不重叠。
        case contactTransport
    }

    /// 一次夹住的记录：哪一帧、哪只球、哪条来路、夹掉多少米（决策181 的第三条硬要求）。
    public struct FrameDisplacementClampRecord: Sendable, Equatable {
        /// 帧序号，与`WorldSnapshot.tick`同一口径。
        public var tick: Int
        public var balloonID: BalloonID
        public var cause: FrameDisplacementCause
        /// 夹之前这一帧走过的质心距离，米。
        public var rawDisplacement: Double
        /// 被夹掉的部分，米（＝`rawDisplacement`减去上限）。
        public var clamped: Double
    }

    /// 记录数组的长度上限：这是诊断用的滚动窗口，不能无界增长。
    /// 是`var`只为测试能把它调小去验证截断，产品路径不改它。
    public static var maxFrameDisplacementClampLog = 256
    /// 最近若干次夹住的记录（超出长度时丢最早的）。
    public private(set) var frameDisplacementClampLog: [FrameDisplacementClampRecord] = []
    /// 开机以来一共夹了多少次（快照带出去，应用层日后能读）。
    public private(set) var frameDisplacementClampCount: Int = 0

    /// 帧末把「这一帧质心走过的距离」夹回`settings.maxFrameDisplacement`以内（决策181）。
    ///
    /// **作用域是两个窄窗口，不是全局兜底**：一是「正在退避中」的那0.35秒限速窗口，
    /// 二是「刚进普通层」的0.35秒（后者见循环里的注释）。决策181 原文取的是全局，依据是「正常抛掷25.3 mm/帧、
    /// 40 mm 还留58%余量」——但那只是决策120 一次抛掷的读数，合法运动的峰值此前没人扫过。
    /// 本次实测（`scripts/dev/band_main.swift --dispcap`，真实屏幕口径）：自由落体13.3 mm/帧、
    /// 落地弹跳12.4 mm/帧、参考试验A到E 最大2.13 mm/帧，这些都远在40 mm 以内；
    /// 但抛掷与拖动**会越过**：光标3 m/s 时松手后43.6 mm/帧（握住期49.1），光标6 m/s 时82.9（握住期100.4），
    /// 拖动跟随最高166.3 mm/帧。全局夹40 mm/帧等于给刚体平移加了一道2.4 m/s 的闸，
    /// 而那正是决策147 判过不能加的东西（内核自己的刚体上限`maxVertexSpeed`是6.0 m/s，合100 mm/帧）。
    /// 退避限速窗口内本来就有一道限速（`limitRetreatSpeed`），在那里再加一道位置闸不改变既有契约；
    /// 本次要拦的三处都落在这两个窗口里：退避成立那一帧实测97.5 mm、返回普通层那一帧57.8 mm、
    /// 显式`setLayer`把埋在窗口下的球摆回普通层141.7 mm，改后一律夹到40.0 mm。
    ///
    /// **夹住当作搬运**（决策181 第一条硬要求，也是决策147、169 两次栽的地方）：
    /// `positions`与`previousPositions`一起平移，夹这一下本身不产生假速度。
    /// 本引擎在帧末这个位置上`velocities`已经是`endSubstep`回算好的独立数组，只动`positions`就已经不改速度，
    /// 同步动`previousPositions`是为了守住口径（`beginSubstep`开头会把它覆盖掉，那之前不留下不一致的一对）。
    /// 夹的是**刚体**位移：按顶点整体平移，不改形状、不改相对速度场。
    ///
    /// 放在`recoverCollapsedBalloon`之前：那条是显式复位（`resetShapeToGoal`加重新分布气体），
    /// 它的位移是有意的搬运，不该被这道闸当成异常。
    private func clampFrameDisplacement() {
        let cap = settings.maxFrameDisplacement
        for b in balloons where !b.isRemoving {
            // 层级的帐要先记，且**对每只球都记**（下面的豁免分支不能把它漏掉）。
            // 比的是「上一帧末的层级」而不是帧首层级：`setLayer`在`step`最开头的命令处理里就生效了，
            // 那时`beginFrame`还没跑，拿帧首层级去比永远看不到显式摆放这条（这一版写错过一次，实测就是拦不住）。
            let previousLayer = b.lastFrameEndLayer
            b.lastFrameEndLayer = b.layer
            // 第二道入口：这一帧刚进普通层。进普通层是窗口碰撞由关到开的那一刻，
            // 埋在窗口里的穿透从这一帧起才变成真的，正是决策169 那382 mm 的机理。
            // `returnToNormal`那条已经被限速窗口盖住了，这一份是给**显式`setLayer`**用的——
            // 右键菜单把一只埋在窗口下的球摆回普通层，接触求解同样要在一帧里推平整份穿透（改前实测141.7 mm），
            // 而它`retreat.reset()`过、点不起限速窗口。
            // 只认「进普通层」而不是「任何换层」，是为了不碰抓取那条：`grabBegin`把退避中的球提到`.front`、
            // `restoreGrabPromotedLayer`还回`.behind`/`.front`，两者都不会把层级设成`.normal`，
            // 于是抛掷的刚体运动一如决策147 所要求的，不被这道闸碰到。
            if b.layer == .normal && previousLayer != .normal {
                b.normalLayerEntryRemaining = PhysicsWorld.retreatSpeedLimitSeconds
            }
            guard cap.isFinite, cap > 0 else { continue }
            // 贴住的球跟着窗口走、被抓住或拖动的球跟着光标走，这两种位移都是用户要的，不夹。
            // 尤其是抓取：退避中的球被点中会提到前层，随后的抛掷正是决策147 说的「不该被夹的刚体运动」。
            guard pins[b.id] == nil, grab?.balloonID != b.id, drag?.id != b.id else { continue }
            // 作用域：**正在退避中**的限速窗口，或者刚进普通层的那0.35秒。
            // 「退避中」这个限定不能省：`retreat.speedLimitRemaining`在退避解除之后还会亮着，
            // 而实测有一种同帧内「退避又马上返回」的情形（气量近零的球在空屏幕上就会这样：
            // 亏空恒在门限之上，攒够驻留期就退，退避层里返回判据当场又成立），
            // 它会让限速窗口在一只**完全正常飞行**的球上亮起0.35秒。
            // 不加这个限定时，`press_main.swift --throwtest round --puffs 2` 的抛掷被夹了5帧、
            // 共19.3 mm（速度与方向逐位不变，位置整体偏移19 mm）——那正是决策147 说的不该碰的刚体运动。
            guard isInFrameDisplacementClampScope(b) else { continue }
            let d = b.body.centroid - b.frameStartCentroid
            let len = d.length
            guard len.isFinite, len > cap else { continue }
            let back = d * ((cap - len) / len)
            b.body.translate(by: back)
            for i in 0..<b.body.vertexCount { b.body.shiftPrevious(vertex: i, by: back) }
            let cause: FrameDisplacementCause
            if b.layer == previousLayer {
                cause = .positionCorrection
            } else if b.layer == .normal {
                cause = .returnToNormal
            } else {
                cause = .retreatLayerChange
            }
            recordDisplacementClamp(b, cause: cause, rawDisplacement: len, cap: cap)
        }
    }

    /// 决策181 那道闸的作用域判据，单独抽出来是因为下面那道（接触搬运）要用它来**避开**这一段，
    /// 两道闸的口径必须由同一处定义，不能各写一份、日后改歪。
    private func isInFrameDisplacementClampScope(_ b: BalloonInstance) -> Bool {
        (b.retreat.isRetreated && b.retreat.speedLimitRemaining > 0) || b.normalLayerEntryRemaining > 0
    }

    /// 帧末第二道闸（需求方2026-09-18 第10条）：这一帧**与窗口接触过**的球，质心搬运量夹回
    /// `settings.maxContactTransportPerFrame`。
    ///
    /// **为什么要单开一道，而不是把决策181 那道的作用域放宽**：决策181 的作用域是需求方已经验收过的
    /// 契约（只管换层那一下，抛掷与拖动一律不碰，见`clampFrameDisplacement`顶注列的实测数字：
    /// 光标6 m/s 抛掷82.9 mm/帧、拖动跟随166.3 mm/帧，放宽成全局等于给刚体平移加一道2.4 m/s 的闸，
    /// 正是决策147 判过不能加的东西）。把它改宽会连带改掉那些路径的行为、并使A到E与throwtest 变位。
    /// 这里的「与窗口接触过」是一个**不相交**的窄口径：球在普通层被窗口推着走这一条，
    /// 决策181 那道压根够不着（`retreat.isRetreated`为假、`normalLayerEntryRemaining`为0）。
    ///
    /// 放在`clampFrameDisplacement()`之后：被那道夹过的球位移已经≤40 mm，这里量到的自然在闸内，
    /// 不会被夹第二次、也不会重复记账。
    ///
    /// **实际用的上限是「设定值」与「这一帧接触到的窗口自己走过的距离」取大者**，不是死的40 mm。
    /// 理由：贴着窗口走的球本来就可以跟窗口一样快，这是合法的搬运，不是缺陷；
    /// 要拦的是「位置一口气跳了一大段，而窗口报出来的速度根本没那么快」——采样间搬运的特征正是
    /// 位移远大于`velocity × frameDt`（2 Hz静止档下差15倍）。取大者之后：
    /// - 产品里30 Hz采样、窗口600点每秒时，一次采样的位移是27 mm，本来就在40 mm以内，这道闸不响；
    /// - 静止档2 Hz同样速度时一次采样的位移是204 mm，而`velocity × frameDt`只有6.8 mm，夹到40 mm；
    /// - `WorldTests.testWindowCrossingBetweenSamplesProducesCollisionImpulse`那种构造
    ///   （窗口54 m/s、一帧跨过0.9 m）是决策172 采样间扫掠的既有契约，`velocity × frameDt`＝900 mm，
    ///   上限随之放开，顶点照样被搬到窗口前沿之外，契约不变。
    private func clampContactTransport(frameDt: Double) {
        let cap = settings.maxContactTransportPerFrame
        guard cap.isFinite, cap > 0 else { return }
        for b in balloons where !b.isRemoving {
            // 贴住／抓住／拖动的球跟着用户走，与决策181 同一条豁免。
            guard pins[b.id] == nil, grab?.balloonID != b.id, drag?.id != b.id else { continue }
            // **两道闸严格互斥**：决策181 管得着的那两段（退避限速窗口内、刚进普通层的0.35 s）
            // 一律不插手，哪怕它那一档被用户调成无穷大（等于用户明确关掉了那道闸，
            // 这道闸不能悄悄替它把退避那一下夹住——`FrameDisplacementCapTests` 的
            // `testRetreatOnsetTeleportsWhenCapIsOff`钉的就是这个语义）。
            guard !isInFrameDisplacementClampScope(b) else { continue }
            // 只认窗口接触：`windowID == nil`的那些是屏幕边墙与气球间接触，
            // 边墙把球顶回屏内是合法的刚体运动（自由落体落地那一帧实测12.4 mm，本来也够不着闸）。
            guard b.frameContacts.contains(where: { $0.windowID != nil }) else { continue }
            // 这一帧接触到的窗口自己走了多远（见函数顶注）
            var windowTravel = 0.0
            for c in b.frameContacts {
                guard let wid = c.windowID,
                      let w = lastObstacles.windows.first(where: { $0.id == wid }) else { continue }
                windowTravel = Swift.max(windowTravel, w.velocity.length * Swift.max(frameDt, 0))
            }
            let effectiveCap = Swift.max(cap, windowTravel)
            let d = b.body.centroid - b.frameStartCentroid
            let len = d.length
            guard len.isFinite, len > effectiveCap else { continue }
            let back = d * ((effectiveCap - len) / len)
            // 「夹住当作搬运」：与决策181 同一条口径，`positions`与`previousPositions`一起平移，
            // 夹这一下本身不产生假速度。
            b.body.translate(by: back)
            for i in 0..<b.body.vertexCount { b.body.shiftPrevious(vertex: i, by: back) }
            recordDisplacementClamp(b, cause: .contactTransport, rawDisplacement: len, cap: effectiveCap)
        }
    }

    /// 两道闸共用的记账（决策181 的第三条硬要求：哪一帧、哪只球、哪条来路、夹掉多少米）。
    private func recordDisplacementClamp(_ b: BalloonInstance, cause: FrameDisplacementCause,
                                         rawDisplacement: Double, cap: Double) {
        frameDisplacementClampCount += 1
        // `tick`在`step`末尾才自增，这里加1才与快照里那一帧的编号对得上
        frameDisplacementClampLog.append(FrameDisplacementClampRecord(
            tick: tick + 1, balloonID: b.id, cause: cause,
            rawDisplacement: rawDisplacement, clamped: rawDisplacement - cap))
        if frameDisplacementClampLog.count > PhysicsWorld.maxFrameDisplacementClampLog {
            frameDisplacementClampLog.removeFirst(
                frameDisplacementClampLog.count - PhysicsWorld.maxFrameDisplacementClampLog)
        }
    }

    private func limitRetreatSpeed(_ b: BalloonInstance) {
        // 只夹**形变**速度（决策147）：原来夹的是每个顶点的总速度，于是一只抛出去的球只要触发退避，
        // 刚体速度就被拉到0.9 m/s；而且逐顶点按各自速度缩放不同比例，刚体分量被重新加权、方向也会漂。
        // 这正是决策120在`endSubstep`里修掉的那个形态，退避这条路径上漏了一份。
        // 限速本来要防的是「窗口突然压上来把气球弹出去」（实测顶点30.85 m/s），那是形变速度，夹形变就够；
        // 刚体分量按全局兜底上限`maxVertexSpeed`收着，防整体飞出去。
        b.body.clampSpeeds(deformationMax: Swift.max(settings.retreatMaxSpeed, 1e-3),
                           rigidMax: PhysicsWorld.maxVertexSpeed)
    }

    /// 贴住后所在层级（Q36）：按退避概率设置抽签；两者都未启用时留在普通层。
    private func pinnedLayer() -> BalloonLayer {
        if !settings.retreatEnabled { return .normal }
        return rng.nextUnitDouble() < settings.behindRetreatChance ? .behind : .front
    }

    // MARK: - 出生

    /// 出生与逐球改尺寸共用的参考网格及气量基准。
    private func makeBodyGas(shape: BalloonShape, sizeScale: Double, law: LatexLaw,
                             initialSpecies: GasSpecies) -> (SoftBalloon, GasNetwork) {
        let soft: SoftBalloon
        let gas: GasNetwork
        if let asset = meshes[shape] {
            // 资产几何：区域、簇、气嘴与三帧形态由`MeshInstantiation`建立
            (soft, gas) = MeshInstantiation.makeBalloon(asset: asset, law: law, conductanceScale: settings.gasFlowConductanceScale,
                                                        initialSpecies: initialSpecies,
                                                        sizeScale: sizeScale)
            for r in soft.regions where r.isThroat {
                r.targetGrowthLimitPerSubstep = PhysicsWorld.throatTargetGrowthLimit
                if let nz = soft.nozzle, soft.regions[nz.regionIndex] === r {
                    r.shapeMatchingStiffnessScale = PhysicsWorld.nozzleShapeStiffnessScale
                }
            }
        } else {
            let geometry = ShapeBuilders.roundWithNozzle(bodyVertexCount: PhysicsWorld.roundBodyVertexCount,
                                                         radius: PhysicsWorld.roundStandardRadius * sizeScale)
            let aBody = PolygonMath.signedArea(of: geometry.points, indices: geometry.bodyIDs)
            let aNozzle = PolygonMath.signedArea(of: geometry.points, indices: geometry.nozzleIDs)
            let body = Region(name: "body", kind: .chamber, vertexIDs: geometry.bodyIDs, standardArea: aBody,
                              lambdaStd: BalloonCalibration.lambdaStd)
            let nozzle = Region(name: "nozzle", kind: .throat, vertexIDs: geometry.nozzleIDs, standardArea: aNozzle,
                                lambdaStd: PhysicsWorld.nozzleLambdaStd)
            // 主腔簇不含气嘴顶点（设计5.5「腔簇 = 腔 + 相邻喉道区」针对连接两个腔的喉道；气嘴是末端，
            // 主腔按√(A_eq/A_rest)≈1.3缩放的气嘴目标与气嘴区自身按压差缩放（过充时可达4.6）的目标相差数倍，
            // 对同一批顶点取平均会形成持续拉锯并在共享角点上抖动；两者只经两个角点与膜边耦合）
            body.clusterIDs = geometry.bodyIDs
            nozzle.shapeMatchingStiffnessScale = PhysicsWorld.nozzleShapeStiffnessScale
            nozzle.targetGrowthLimitPerSubstep = PhysicsWorld.throatTargetGrowthLimit
            nozzle.thicknessScale = MeshInstantiation.nozzleThicknessDefault
            nozzle.derivesLambdaStdFromThickness = true
            nozzle.lambdaCapRatio = MeshInstantiation.nozzleMaxStretchRatio
            var descriptor = NozzleDescriptor(regionIndex: 1, chamberIndex: 0, knotA: geometry.knotA, knotB: geometry.knotB,
                                              lipA: geometry.lipA, lipB: geometry.lipB)
            descriptor.transitionLength = geometry.points[geometry.nozzleIDs[0]].distance(to: geometry.points[geometry.nozzleIDs[geometry.nozzleIDs.count - 1]])
                * MeshInstantiation.nozzleTransitionLengthRatio
            // 程序化圆球也要有结口宽度（决策154），否则它与资产气球的气嘴长得不一样。
            // 同决策163：取两个结顶点自身的间距，约束才是中性的
            descriptor.rootA = geometry.nozzleIDs[0]
            descriptor.rootB = geometry.nozzleIDs[geometry.nozzleIDs.count - 1]
            let procRoot = geometry.points[descriptor.rootA].distance(to: geometry.points[descriptor.rootB])
            descriptor.knotWidthRatio = procRoot > 1e-9
                ? geometry.points[geometry.knotA].distance(to: geometry.points[geometry.knotB]) / procRoot
                  * MeshInstantiation.knotWidthRatio : 0
            descriptor.tipWidthRatio = procRoot > 1e-9
                ? geometry.points[geometry.lipA].distance(to: geometry.points[geometry.lipB]) / procRoot
                  * MeshInstantiation.knotTipRatio : 0
            soft = SoftBalloon(positions: geometry.points, regions: [body, nozzle], law: law, nozzle: descriptor)
            gas = GasNetwork(balloon: soft, law: law, conductanceScale: settings.gasFlowConductanceScale,
                             initialSpecies: initialSpecies, initialFill: 1.0)
        }
        return (soft, gas)
    }

    /// Q73：用户调单球尺寸时重建参考网格与气量基准，再把当前形变按同一倍率围绕质心搬过去。
    /// 顶点速度逐个保留；旧气量按各腔标准容量比换算，已有充放气斜坡继续走。
    private func resize(_ b: BalloonInstance, multiplier rawValue: Double) {
        guard rawValue.isFinite else { return }
        let multiplier = min(max(rawValue, 0.25), 4)
        guard multiplier != b.sizeMultiplier, b.sizeMultiplier > 0, b.sizeScale > 0 else { return }
        let sizeScale = b.sizeScale / b.sizeMultiplier * multiplier
        guard sizeScale.isFinite, sizeScale > 0 else { return }
        let oldBody = b.body
        let oldGas = b.gas
        let (body, gas) = makeBodyGas(shape: b.shape, sizeScale: sizeScale, law: oldBody.law,
                                     initialSpecies: oldGas.dominantSpecies.isLiquid ? .air : oldGas.dominantSpecies)
        // 运行期资产若被换成不同顶点/区域拓扑，不能把旧形变与混气逐编号搬到新资产。
        guard body.vertexCount == oldBody.vertexCount,
              body.regions.count == oldBody.regions.count,
              zip(body.regions, oldBody.regions).allSatisfy({ $0.name == $1.name && $0.kind == $1.kind }) else { return }
        let factor = sizeScale / b.sizeScale
        let center = oldBody.centroid
        body.setPositions(oldBody.positions.map { center + ($0 - center) * factor }, resetVelocity: false)
        for i in 0..<body.vertexCount {
            body.setVertex(i, velocity: oldBody.velocities[i])
        }
        body.isTied = oldBody.isTied
        body.extraVertexMass = oldBody.extraVertexMass
        for i in body.regions.indices {
            let previous = oldBody.regions[i]
            let current = body.regions[i]
            current.frozenArea = previous.frozenArea.map { $0 * factor * factor }
            current.targetArea = previous.targetArea.map { $0 * factor * factor }
            current.surfaceTilt = previous.surfaceTilt
            current.surfaceTiltRate = previous.surfaceTiltRate
            current.surfaceWave = previous.surfaceWave * factor
            current.surfaceWaveRate = previous.surfaceWaveRate * factor
            current.lastChamberVelocity = previous.lastChamberVelocity
            current.hasChamberVelocity = previous.hasChamberVelocity
        }
        let env = currentEnvironment
        let opts = currentOptions()
        gas.adoptSizeScaledContents(from: oldGas, env: env, tensionScale: opts.tensionScale)
        body.updateMasses(env: env, options: opts)
        b.body = body
        b.gas = gas
        b.sizeScale = sizeScale
        b.sizeMultiplier = multiplier
        b.contactNormals.removeAll()
        b.frameContacts.removeAll()
    }

    private func spawn(shape: BalloonShape, color: BalloonColor, decor: BalloonDecor = .none, restore: RestoreState? = nil) {
        let sizeMultiplier: Double
        if let value = restore?.sizeMultiplier, value.isFinite {
            sizeMultiplier = min(max(value, 0.25), 4)
        } else {
            sizeMultiplier = 1
        }
        let savedScale = restore?.sizeScale
        let defaultScale = settings.sizeScale(for: shape.rawValue) * sizeMultiplier
        let sizeScale = savedScale.map { $0.isFinite && $0 > 0 ? $0 : defaultScale } ?? defaultScale
        let (soft, gas) = makeBodyGas(shape: shape, sizeScale: sizeScale, law: law,
                                       initialSpecies: nextGas.isLiquid ? .air : nextGas)
        let env = currentEnvironment
        let opts = currentOptions()
        soft.rescaleToGas(env: env, options: opts)
        let box = soft.boundingBox
        // 恢复时用保存的质心，落在允许区域外（换了显示器配置）则退回随机出生位置
        let picked = spawnPosition(halfWidth: box.width / 2, halfHeight: box.height / 2)
        var center = picked.center
        var watchForSelfIntersection = !picked.fits && PhysicsWorld.spawnBehindWhenNoRoom && restore == nil
        if let restore, let bounds = lastObstacles.allowedBounds, bounds.contains(restore.position) {
            center = restore.position
            watchForSelfIntersection = false
        }
        soft.translate(by: center - soft.centroid)
        if let restore {
            // 气量按「相对标准状态的比例」还原，与顶点数和资产版本无关
            let fill = max(restore.fill, 0)
            let species = restore.species.isLiquid ? GasSpecies.air : restore.species
            for ci in 0..<gas.mixtures.count {
                let m = GasMixture(species: species, moles: gas.standardMolesPerChamber[ci] * fill)
                gas.setMixture(m, chamber: ci)
            }
            gas.syncRegions()
            soft.rescaleToGas(env: env, options: opts)
            gas.autoInflateEnabled = restore.autoInflating
        }
        // 预热几个子步让面积约束与形状匹配收敛到与气量一致的形态（无速度）
        for _ in 0..<4 {
            gas.update(dt: PhysicsWorld.substepDuration, env: env, settings: settings, tensionScale: opts.tensionScale, nozzleOpen: false)
            var quiet = opts
            quiet.gravityEnabled = false
            quiet.buoyancyEnabled = false
            soft.substep(dt: PhysicsWorld.substepDuration, env: env, options: quiet)
        }
        soft.setUniformVelocity(.zero)
        let inst = BalloonInstance(id: nextID, shape: shape, color: color, body: soft, gas: gas, bornAt: simTime)
        inst.decor = decor
        inst.sizeScale = sizeScale
        inst.sizeMultiplier = sizeMultiplier
        let defaultValue = restore?.neckSoftnessDefault ?? settings.neckSoftnessDefault(for: shape.rawValue)
        inst.neckSoftnessDefault = defaultValue.isFinite ? min(max(defaultValue, 0), 100) : 50
        if let value = restore?.neckSoftnessOverride, value.isFinite {
            inst.neckSoftnessOverride = min(max(value, 0), 100)
        }
        if let restore {
            inst.layer = restore.layer
            inst.layerIsExplicit = restore.layerIsExplicit && restore.layer != .normal
            soft.isTied = restore.tied
            // **存档恢复的非普通层要带一份可返回的退避状态**（需求方2026-09-18 的优先缺陷，
            // 实测复现：需求方重启后气球一开始就在后层、此后永不返回）。
            //
            // 原来这里只有`inst.layer = restore.layer`一行。`endFrame`里整段返回判定的入口是
            // `else if b.retreat.isRetreated`，而刚恢复的球状态机是全新的（`isRetreated == false`），
            // 于是四条返回判据一条都不进——它被当成决策187 口径里的「用户显式摆的层级」，永不归还。
            // 右键菜单（决策182 之后显示真实层级）照实打勾在「移动到所有窗口后面」上，
            // 需求方看到的正是这一幕。触发它只需要「记住气球数量与类型」开着再重启一次；
            // 节能模式的`released`恢复走的也是同一条（`AppDelegate.reconfigureWorldAfterRelease`
            // 复用`startupBalloonCommands()`），连重启都不用。
            //
            // 借`spawnedBehind`这条原因而不是另立一条：它问的正是「这只球没有致压窗口可记，
            // 等所有普通层窗口让开就回去」（`observeSpawnBehindRelease`，决策196），
            // 与「从存档回来的球不知道当初是被谁压的」是同一件事。
            //
            // 合并时定的口径：这一段**不看`retreatDisabled`**。`retreatDisabled`关的是退避的四个
            // **触发**原因（拥挤／遮盖／压扁、挤压、出生装不下、不可恢复兜底），而这里挂上去的是
            // 一条**返回**路径——存档里那只球已经在后层了，禁用退避不该让它连回来的路都没有
            // （那正是这段代码要治的毛病）。真要构造出「禁用退避且存在非显式的非普通层」还得绕过
            // `setRetreatDisabled`里「勾上就立刻回普通层」那一条。
            if !inst.layerIsExplicit && restore.layer != .normal {
                inst.retreat.forceRetreat(blockers: [], crowded: false, spawnedBehind: true,
                                          speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
                inst.retreatEnteredTick = tick
            }
            // 逐球「禁用退避」随存档回来（IF-9）：旧存档没有这个键时为false，行为逐位不变。
            inst.retreatDisabled = restore.retreatDisabled
        } else if watchForSelfIntersection {
            // 留白装不下：**先照样生在普通层**，只挂一个观察窗口（编排者2026-09-18 定案）。
            //
            // 一开始这里是「装不下就直接生到后方层」，被一条既有验收挡住：
            // `CoveredScreenTests.testOrdinaryWindowCoverageSquashesButDoesNotRetreat`要求
            // 覆盖0.8的居中窗口下20只round「被压扁但一只都不退避」，而那一档留白122×79 mm
            // 同样装不下281 mm的round——纯几何判据会把它们全部送到后层，把需求方已验收的
            // 「窗口压得动气球」又弄没了（决策169 那条回归）。实测两者的排序还是反的：
            // 必须走后层的 notes 0.63 只压掉9%，必须留在普通层的 round 0.8 压掉56%。
            // 真正的区别是**形状扛不扛得住**，那要看结果，不是看留白。
            //
            // 所以判据改成事后的：装不下的球在出生后的前`spawnSelfIntersectionCheckFrames`帧里
            // 每帧末查一次真自交，**自交了才**换到后方层（见`endFrame`里的`applySpawnSelfIntersectionWatch`）。
            inst.spawnFitWatchFramesRemaining = PhysicsWorld.spawnSelfIntersectionCheckFrames
        }
        nextID += 1
        balloons.append(inst)
    }

    /// Q22：允许区域内随机选不与任何被追踪窗口相交的位置（标准包围盒），最多32次，找不到退回全区域随机。
    /// 同时尽量避开已有普通层气球的包围盒（深度重叠出生会超出顶点对胶囊接触的解算范围）；避不开时只避窗口。
    /// 出生兜底扫描的网格分辨率（决策164）。48档在2.3 m宽的屏幕上约48 mm一格，
    /// 每只球出生时只扫一次，代价可以忽略。
    public static var spawnFallbackGridSteps = 48
    /// 「被压扁」退避的面积亏空门限（决策164）：相对标准面积亏空这么多、且持续满驻留期就退避。
    /// 退避后是否还主动往空处漂（决策147加的`driftOutOfCover`）。**默认关闭**（决策166）：
    /// 需求方2026-09-17「退避后气球仍自行逃离到有空间的地方，不符合『已经退避到后层、
    /// 后层没有窗口推着它们走』的认知」。四条返回判据本来就都只看**窗口有没有让开**，
    /// 不需要气球自己挪；留着它还会让前方层的球也跟着跑（那一层压根不与窗口碰撞）。
    /// 决策147当初加它是为了解决「退避后永久回不来」，而那个问题真正的解在返回判据上。
    public static var driftOutOfCoverEnabled = false
    /// 退避判据的诊断计数。**默认关闭**：它是跨实例的静态量，多个世界并行跑时会互相污染，
    /// 产品路径与测试都不该写它。只有`press_main`的`--coverspawn`会打开。
    public static var diagnosticRetreatCountsEnabled = false
    public static var diagnosticRetreatCounts: [String: Int] = [:]
    public static var diagnosticWorstDeficit: Double = 0
    /// 关掉它即退回决策164之前的行为（兜底返回第0次随机点），只给诊断做A/B用。
    public static var spawnLeastOverlapFallback = true
    /// 出生点两段式（交接段第十一节）第二段的惩罚项权重。打分是两个**无量纲**量相加：
    /// 重叠面积比（重叠面积 ÷ 包围盒面积，0到1）＋ 权重 × 装不下的长度比（惩罚长度 ÷ 包围盒对角线）。
    ///
    /// **权重的依据**：这一项要表达「宁可多压掉一点面积，也不要哪一维根本装不下」，
    /// 也就是任何「差一格留白」的点都必须输给「装得下」的点，哪怕后者的重叠比差满一整档。
    /// 网格是`spawnFallbackGridSteps`档（48），2.317×1.506 m 的屏幕上一格约31 mm，
    /// notes 的包围盒对角线约478 mm，于是一格的惩罚差约 31/478 = 0.065，
    /// 而重叠比的最大差是1 → 权重 ≥ 1/0.065 ≈ 15.4，取 **16**。
    /// 网格加密或屏幕尺寸大改时这个数要跟着重算（算式就在上面一行）。
    public static var spawnFitPenaltyWeight = 16.0
    /// 两段式都放不下、**并且出生后真的把自己压出了自交**时，把这只球换到后方层
    /// （与决策166 同口径：后层没有窗口推着它们走，压不穿）。
    /// 关掉它即退回决策164 的行为：一律生在普通层的最小重叠处，压穿了也不管。
    ///
    /// **注意语义**（编排者2026-09-18 定案）：不是「装不下就生到后层」。纯几何判据会把
    /// 覆盖0.8 居中窗口下的 round 也送到后层，与需求方已验收的「窗口压得动气球」冲突，
    /// 理由与数字见`spawn`里的注释与`data/investigations/notes-spawn-two-stage/README.md`。
    public static var spawnBehindWhenNoRoom = true
    /// 「装不下」的球出生后查多少帧真自交（编排者2026-09-18 定案取 **10**）。
    ///
    /// **依据（实测）**：改前在 band:0.82 那一档量的七个形状里，首次真交错最晚的是 bunny 的**第9帧**
    /// （notes/treble/rabbit-cookie 都在第0帧，round/heart/donut 从不），10 帧刚好把它盖住。
    /// 加上出生斜坡之后交错还会再晚一点点出现（0.82 档 notes 由第0帧推到第2帧），仍在窗口内。
    /// 再往后就不该算「出生挤压」了：那时窗口斜坡已满、气球也稳态了，
    /// 那种自交属于运行期问题，归退避那几条判据管。
    public static var spawnSelfIntersectionCheckFrames = 10
    /// 换到后方层的同时把形状复位（决策123 的刚体拟合兜底那一路）。**默认开**：
    /// 只换层不复位时，已经形成的交错在后方层里跑满2秒也一位不动（实测），
    /// 因为那是「线穿过环」的拓扑，局部法向修正拆不开（状态文件第十节真因 c）。
    /// 关掉它即「只换层、交错留着」，给 A/B 用。
    public static var spawnBehindResetsShape = true
    /// 真自交判据的环距下限（与`press_main`／`notes_spawn_main`的`bodyCrossings`同口径）：
    /// 相邻几条边共享顶点、按线段求交必然「相交」，环距要大于它才算数。
    public static var spawnSelfIntersectionMinRing = 3
    /// 诊断：至今有多少只球因为「留白装不下」直接生在了后方层。
    /// 挂在`diagnosticRetreatCountsEnabled`那个开关下、默认不写，理由与它相同：
    /// 这是跨实例的静态量，多个世界并行跑时会互相污染，产品路径与测试都不该依赖它。
    public static var diagnosticSpawnedBehindCount = 0

    /// 出生点与「这个位置放得下吗」。`fits == false` 表示两段式扫完仍然哪一维都塞不进。
    private func spawnPosition(halfWidth: Double, halfHeight: Double) -> (center: Vector2, fits: Bool) {
        guard let bounds = lastObstacles.allowedBounds else { return (.zero, true) }
        let minX = bounds.minX + halfWidth, maxX = max(bounds.maxX - halfWidth, minX)
        let minY = bounds.minY + halfHeight, maxY = max(bounds.maxY - halfHeight, minY)
        let windows = lastObstacles.windows.filter { $0.layer == .normal }
        let others = balloons.filter { $0.layer == .normal && !$0.isRemoving }.map { $0.body.boundingBox }
        var fallback = Vector2(x: minX, y: minY)
        var windowClearCandidate: Vector2? = nil
        func boxAt(_ c: Vector2) -> BoardRect {
            BoardRect(x: c.x - halfWidth, y: c.y - halfHeight, width: 2 * halfWidth, height: 2 * halfHeight)
        }
        for attempt in 0..<64 {
            let c = Vector2(x: rng.nextDouble(in: minX...maxX), y: rng.nextDouble(in: minY...maxY))
            if attempt == 0 { fallback = c }
            let box = boxAt(c)
            if windows.contains(where: { rectsIntersect($0.frame, box) }) { continue }
            if windowClearCandidate == nil { windowClearCandidate = c }
            if others.contains(where: { rectsIntersect($0, box) }) { continue }
            return (c, true)
        }
        // 随机失败后按半格点阵（带随机相位）逐格找空位，避免密集时全部落在重叠处
        let stepX = halfWidth + 0.005, stepY = halfHeight + 0.005
        let nx = max(Int((maxX - minX) / stepX) + 1, 1), ny = max(Int((maxY - minY) / stepY) + 1, 1)
        let phase = rng.nextInt(below: nx * ny)
        for k in 0..<(nx * ny) {
            let idx = (k + phase) % (nx * ny)
            let c = Vector2(x: min(minX + Double(idx % nx) * stepX, maxX), y: min(minY + Double(idx / nx) * stepY, maxY))
            let box = boxAt(c)
            if windows.contains(where: { rectsIntersect($0.frame, box) }) { continue }
            if windowClearCandidate == nil { windowClearCandidate = c }
            if others.contains(where: { rectsIntersect($0, box) }) { continue }
            return (c, true)
        }
        if let clear = windowClearCandidate { return (clear, true) }
        // 一个不压窗口的位置都找不到（屏幕几乎被窗口盖满，决策164）。
        // 原来这里退回的是**第0次随机抽到的那个点**，也就是在整块区域上均匀随机——
        // 覆盖96%时屏幕只剩二十几毫米的边条，而一只标准round球半宽141 mm，
        // 于是气球必然生在窗口正中，实测出生穿透最深736 mm，接触求解下一帧要把它一次推平：
        // 单帧质心位移92 mm、顶点速度8到11 m/s、腔面积被压到标准的0.5%、边λ到57.9，
        // 屏幕上就是需求方报的「高速闪烁」。改为退回「与窗口重叠面积最小」的位置。
        return leastOverlappingSpawn(minX: minX, maxX: maxX, minY: minY, maxY: maxY,
                                     halfWidth: halfWidth, halfHeight: halfHeight,
                                     windows: windows, fallback: fallback)
    }

    /// 出生兜底（决策164，交接段第十一节改成两段式）：在允许区域上扫网格。
    /// 只在`spawnPosition`两轮都找不到空位时才会走到，所以覆盖率不高的常规场景逐位不变。
    ///
    /// **第一段**：找「以该点为中心、包围盒能完整放进的连续空白」（与任何普通层窗口都不重叠）。
    /// 找到就直接返回，与决策164 的老行为逐位相同（老代码在`bestScore <= 0`时也是返回这个点）。
    ///
    /// **第二段**：一个都没有时，打分由「纯重叠面积」改成「重叠面积比 + 权重 × 装不下的长度比」。
    /// 只按重叠面积挑，选出来的往往是「某一维被压掉一大半」的点：交接段第十节量到
    /// 82%覆盖的横带下，307 mm高的气球被生进135 mm的留白里，窗口接触在第0帧就把左杆压穿右头。
    /// 惩罚项 `max(0, 高 - 竖向可用留白) + max(0, 宽 - 横向可用留白)` 让它优先选
    /// 「哪一维都不至于被压掉一半」的点（权重依据见`spawnFitPenaltyWeight`）。
    ///
    /// **第三段**（返回`fits == false`，调用方处理）：连第二段的最优点都还有惩罚，
    /// 说明这块屏幕上**真的没有它的位置**，生在普通层必然被压穿。
    private func leastOverlappingSpawn(minX: Double, maxX: Double, minY: Double, maxY: Double,
                                       halfWidth: Double, halfHeight: Double,
                                       windows: [WindowObstacle], fallback: Vector2) -> (center: Vector2, fits: Bool) {
        guard PhysicsWorld.spawnLeastOverlapFallback, !windows.isEmpty else { return (fallback, true) }
        func overlapArea(_ a: BoardRect, _ b: BoardRect) -> Double {
            let w = Swift.min(a.maxX, b.maxX) - Swift.max(a.minX, b.minX)
            let h = Swift.min(a.maxY, b.maxY) - Swift.max(a.minY, b.minY)
            return w > 0 && h > 0 ? w * h : 0
        }
        let steps = PhysicsWorld.spawnFallbackGridSteps
        func gridPoint(_ ix: Int, _ iy: Int) -> Vector2 {
            Vector2(x: maxX > minX ? minX + (maxX - minX) * Double(ix) / Double(steps) : minX,
                    y: maxY > minY ? minY + (maxY - minY) * Double(iy) / Double(steps) : minY)
        }
        func boxAt(_ c: Vector2) -> BoardRect {
            BoardRect(x: c.x - halfWidth, y: c.y - halfHeight, width: 2 * halfWidth, height: 2 * halfHeight)
        }
        // 第一段：整只放得进去的点。扫描顺序与老代码相同（先y后x，严格小于取先到的），
        // 所以「存在零重叠点」这一支的出生点逐位不变。
        for iy in 0...steps {
            for ix in 0...steps {
                let c = gridPoint(ix, iy)
                let box = boxAt(c)
                var overlap = 0.0
                for w in windows { overlap += overlapArea(w.frame, box) }
                if overlap <= 0 { return (c, true) }
            }
        }
        // 第二段：都放不进去，按「重叠比 + 权重 × 装不下的长度比」挑一个损失最小的
        let boxW = 2 * halfWidth, boxH = 2 * halfHeight
        let boxArea = Swift.max(boxW * boxH, 1e-12)
        let diagonal = Swift.max((boxW * boxW + boxH * boxH).squareRoot(), 1e-12)
        var best = fallback
        var bestScore = Double.infinity
        var bestPenalty = Double.infinity
        for iy in 0...steps {
            for ix in 0...steps {
                let c = gridPoint(ix, iy)
                let box = boxAt(c)
                var overlap = 0.0
                for w in windows { overlap += overlapArea(w.frame, box) }
                let free = freeSpans(at: box, minX: minX - halfWidth, maxX: maxX + halfWidth,
                                     minY: minY - halfHeight, maxY: maxY + halfHeight, windows: windows)
                let penalty = Swift.max(0, boxH - free.y) + Swift.max(0, boxW - free.x)
                let score = overlap / boxArea + PhysicsWorld.spawnFitPenaltyWeight * penalty / diagonal
                if score < bestScore {
                    bestScore = score
                    bestPenalty = penalty
                    best = c
                }
            }
        }
        return (best, bestPenalty <= 0)
    }

    /// 这个候选位置的「可用留白」：以包围盒中心为准，竖向与横向各自那段连续空白的长度（m）。
    ///
    /// 只有**横向与包围盒有重叠**的窗口才挡得住竖向（反之亦然）：一个在屏幕另一半的窗口
    /// 不影响这一列能不能放下气球。区间边界取允许区域（已按半宽半高外扩回原始边界）。
    private func freeSpans(at box: BoardRect, minX: Double, maxX: Double, minY: Double, maxY: Double,
                           windows: [WindowObstacle]) -> (x: Double, y: Double) {
        /// 一维：在[lo, hi]里去掉若干闭区间后，包含`p`的那段连续空白有多长。
        func freeSpan(_ lo: Double, _ hi: Double, _ p: Double, _ blocked: [(Double, Double)]) -> Double {
            var low = lo, high = hi
            for (a, b) in blocked {
                if b <= p { low = Swift.max(low, b) }        // 整段在p下方：抬高下界
                else if a >= p { high = Swift.min(high, a) } // 整段在p上方：压低上界
                else { return 0 }                            // p落在窗口里：这一维没有留白
            }
            return Swift.max(0, high - low)
        }
        let cx = box.minX + box.width / 2, cy = box.minY + box.height / 2
        var blockedY: [(Double, Double)] = []
        var blockedX: [(Double, Double)] = []
        for w in windows {
            if w.frame.minX < box.maxX && box.minX < w.frame.maxX { blockedY.append((w.frame.minY, w.frame.maxY)) }
            if w.frame.minY < box.maxY && box.minY < w.frame.maxY { blockedX.append((w.frame.minX, w.frame.maxX)) }
        }
        return (freeSpan(minX, maxX, cx, blockedX), freeSpan(minY, maxY, cy, blockedY))
    }

    private func rectsIntersect(_ a: BoardRect, _ b: BoardRect) -> Bool {
        a.minX <= b.maxX && b.minX <= a.maxX && a.minY <= b.maxY && b.minY <= a.maxY
    }

    // MARK: - 充放气

    /// 按压/拉扯球皮（决策76）：在离光标最近的球皮处取一段约三指宽的弧，按抬升余弦权重分摊外力，
    /// 方向取受力面两端连线的法向（光标在球外时与「光标到最近边缘的连线」一致），按压向内、拉扯向外；
    /// 力按斜坡时长逐渐加满。整体自平衡：扣掉按质量分摊的净力与净力矩，等价于「整体抓住气球」，
    /// 气球只发生形变、不因这股力平移或自转。
    /// 受力面在按下时固定（光标移动时重取）：每子步按「离光标最近的顶点」重取时，凹陷一旦形成，
    /// 最近顶点会落进凹坑、法向乱跳并向气球注入能量（0.3 N就把气球抖到1.5 m/s，本机实测）。
    /// 受力面推进速度上限（决策79，决策76「推进速度上限」的实现改进）：子步末把受力面沿受力方向的速度
    /// 限到`surfaceForceMaxSpeed`，多出的动量按质量分摊还给整只气球（自平衡，气球不因此平移）。
    /// 原来的反馈式衰减按上一子步的速度调力度，力度大时来不及：膜变硬之后12 N就能在一个子步内把只有两克的受力面
    /// 推出十几厘米，穿过对侧球皮，气球锁死在锯齿状塌缩态、松手也不恢复（本机实测内陷120 mm、面积只剩85%）。
    private func clampSurfaceForceSpeed() {
        guard let state = surfaceForce, let b = instance(state.balloonID), let normal = state.normal else { return }
        let body = b.body
        let vMax = max(settings.surfaceForceMaxSpeed, 1e-3)
        // 限幅只作用于「相对整只气球刚体运动」的那部分速度：直接按世界速度限幅并把动量摊回去，
        // 会连角动量一起改，按压时气球会被这股重分配持续拧转（本机实测20 N下自旋到23 rad/s，决策88）。
        var mTotal = 0.0
        var com = Vector2.zero
        for i in 0..<body.vertexCount { mTotal += body.masses[i]; com += body.positions[i] * body.masses[i] }
        guard mTotal > 1e-12 else { return }
        com *= 1.0 / mTotal
        let vc = body.centerVelocity
        var angular = 0.0, inertia = 0.0
        for i in 0..<body.vertexCount {
            let r = body.positions[i] - com
            let rel = body.velocities[i] - vc
            angular += body.masses[i] * (r.x * rel.y - r.y * rel.x)
            inertia += body.masses[i] * r.lengthSquared
        }
        let omega = inertia > 1e-12 ? angular / inertia : 0
        var removedLinear = Vector2.zero
        var removedAngular = 0.0
        for (i, _) in state.patch {
            let r = body.positions[i] - com
            let rigid = vc + Vector2(x: -r.y, y: r.x) * omega
            let rel = body.velocities[i] - rigid
            let v = rel.dot(normal)
            if v > vMax {
                let cut = normal * (v - vMax)
                body.setVertex(i, velocity: body.velocities[i] - cut)
                removedLinear += cut * body.masses[i]
                removedAngular += body.masses[i] * (r.x * cut.y - r.y * cut.x)
            }
        }
        // 把限幅扣掉的刚体动量补回去：限幅只该压住受力面相对气球的推进速度，不该顺手改变整只气球的平移与自转
        // （受力面有杠杆臂，不补的话按住不放时气球会被持续拧转，本机实测绕锚点4 s转出0.6 rad；决策90）。
        if removedLinear != .zero || removedAngular != 0 {
            let dv = removedLinear * (1.0 / mTotal)
            let dOmega = inertia > 1e-12 ? removedAngular / inertia : 0
            for i in 0..<body.vertexCount {
                let r = body.positions[i] - com
                body.setVertex(i, velocity: body.velocities[i] + dv + Vector2(x: -r.y, y: r.x) * dOmega)
            }
        }
    }

    /// 诊断用：抓取锚点的当前位置与目标。
    func grabDiagnostics() -> (anchor: Vector2, target: Vector2, balloon: BalloonID)? {
        guard let g = grab, let b = instance(g.balloonID) else { return nil }
        return (g.anchor.position(in: b.body), g.target, g.balloonID)
    }

    /// 诊断用：当前受力面（顶点与权重）。
    func surfaceForcePatchForDiagnostics() -> [(Int, Double)] { surfaceForce?.patch ?? [] }

    /// 抓取形变刹车的变化率上限（每秒），**默认关**：候选丙，实测无效，留旗子备查。
    /// 4.0 表示刹车从 1 掉到 0 至少要 0.25 s，稳态值不受影响。
    /// 实测（贴地把最高点压进主腔、深度 0.9、七形状）：bunny 抓点邻域二阶差 1.66→2.08（更差），
    /// rabbit-cookie 0.178→0.266，只有 rabbit-cookie 的 RMS 从 1.10 降到 0.86，其余五个形状一位不变。
    /// 原因是刹车并没有在 0 与 1 之间跳（bunny 刹车<1 的帧占比开关前后都是 0.337），
    /// 它是一条连续曲线，限速只是让它跟不上真实形变。
    public static var grabBrakeSlewEnabled = false
    public static var grabBrakeSlewPerSecond = 4.0

    /// 抓取力上限按自重放大的倍数（0 表示关，默认1倍自重）。见`applyGrabSpring`里那段注释与
    /// `data/investigations/deflated-contact-and-grab/README.md` §6 的水球表。
    public static var grabMaxForceWeightMultiple = 1.0

    /// 抓取合力被打的两道折与限幅后的力（诊断用，只写不读）：形变刹车、自穿透预测衰减、合力（N）。
    /// 每子步由`applyGrabSpring`写入，离屏探针每帧读一次。产品路径不读，逐位不变。
    public static var diagnosticGrabDeformBrake = 1.0
    public static var diagnosticGrabPenFade = 1.0
    public static var diagnosticGrabForce = 0.0

    /// 抓取的有限刚度弹簧（决策131）。
    ///
    /// 硬附着（原来的做法）每子步把「锚点到光标」的误差**归零**，带来两个连锁问题：
    /// 一是拖拽**根本不产生形变**——整只球原样跟着走，谈不上气体转移，拖一只兔耳时另一只既不会
    /// 被撑大、相对质心看还像在缩（需求方多次反馈）；二是它的力没有上限，把球拖向墙时会一路压坏。
    /// 改成弹簧之后：力有上限，拉不动就只能把球拉长，面积约束再把体积挤到别处；拉到上限还跟不上，
    /// 气球就自然从手里滑脱——这正是需求方要的「逐渐脱离鼠标拖拽」，不必再另做一套。
    ///
    /// 刚度按总质量缩放（k = ω²·m），于是轻重气球的跟手时间一致——放空的气球质量小，
    /// 用固定刚度会软得拖不动（需求方2026-09-16「放气后的bunny难以拖拽」）。
    /// 合力按质量摊到全身的那一份让整只球跟着走，按锚点权重施加的那一份制造局部拉伸；两份合计等于弹簧力，
    /// 因此不会凭空注入动量。
    private func applyGrabSpring(dt: Double) {
        guard PhysicsWorld.grabSpringEnabled, dt > 0,
              let g = grab, let b = instance(g.balloonID), pins[g.balloonID] == nil else { return }
        let body = b.body
        var mass = 0.0
        for i in 0..<body.vertexCount { mass += body.masses[i] }
        guard mass > 1e-9 else { return }
        let p = g.anchor.position(in: body)
        var v = Vector2.zero
        for i in 0..<body.vertexCount where g.anchor.weights[i] != 0 {
            v += body.velocities[i] * g.anchor.weights[i]
        }
        let omega = PhysicsWorld.grabAngularFrequency
        let k = omega * omega * mass
        let c = 2.0 * PhysicsWorld.grabDampingRatio * omega * mass
        // 阻尼只针对锚点的**绝对**速度，不减去光标速度：光标一帧内跳一大段时
        // `grabTargetVelocity`会冲到几十m/s，阻尼项反过来变成驱动力，气球被甩飞
        // （`testGrabFollowsCursor`实测锚点偏离目标1.07 m）。跟手由弹簧项负责就够了。
        // 渐进阻力与「外力生效时放软抓取」（决策151）：这两样原本写在一段被`!grabSpringEnabled`
        // 挡着的死代码里（决策149），自决策131开弹簧起就从未执行过——也就是说决策101/144给拖拽的
        // 渐进阻力、以及决策121那个「挤压时别把整只球平移压到墙上」的修复，都还没真正生效过。
        // 搬到弹簧路径上：两者都是**对合力打折**，打完折再过力上限。
        let rawBrake = PhysicsWorld.dragBrakeEnabled
            ? body.deformationBrake(limit: Swift.max(settings.surfaceForceMaxDepthFraction, 0.05)) : 1.0
        var brake = rawBrake
        // 刹车限速（2026-09-18 夜）：`deformationRisk` 是瞬时形状读数，被拖到濒危度门槛附近时
        // 它每个子步都在 `onset` 两侧来回穿，刹车跟着在 0 与 1 之间跳，抓取合力满量程抽动
        // （bunny 贴地把耳朵压进主腔实测刹车<1 的帧占 34%、合力极差 1.98 N）。
        // 这里只限它的**变化率**：稳态值一位不变，只把跳变摊到几十个子步上。
        if PhysicsWorld.grabBrakeSlewEnabled, PhysicsWorld.grabBrakeSlewPerSecond > 0 {
            let step = PhysicsWorld.grabBrakeSlewPerSecond * dt
            let prev = body.grabBrakeState
            brake = Swift.min(Swift.max(brake, prev - step), prev + step)
            body.grabBrakeState = brake
        }
        // 自穿透预测的衰减（2026-09-18 候选乙）：`deformationBrake`读的是整体形变（投影宽度比），
        // 而「贴着墙把一瓣折到另一瓣上」几乎不改变投影宽度——实测首次交错之前刹车一路 1.000。
        // 这个系数由`ContactSolver.project`每子步按「本子步靠近量 vs 剩余间距」算出来写在球上。
        // 自穿透衰减：方向化时只缩「闭合方向」上的那个分量（见`ContactSolver.grabFadeDirectional`），
        // 非方向化时按决策204 乙原样乘在合力上。
        let penFade = ContactSolver.grabPenetrationFade ? body.selfPenetrationFade : 1.0
        let directionalFade = ContactSolver.grabPenetrationFade && ContactSolver.grabFadeDirectional
        if ContactSolver.grabPenetrationFade && !ContactSolver.grabFadeDirectional { brake *= penFade }
        // 诊断读数（只写不读，产品路径的算术一位不变）：把抓取合力被打的两道折分别记下来，
        // 离屏探针据此回答「拖不动是形变刹车还是自穿透衰减造成的」。
        PhysicsWorld.diagnosticGrabDeformBrake = rawBrake
        PhysicsWorld.diagnosticGrabPenFade = body.selfPenetrationFade
        let soft = surfaceForce?.balloonID == g.balloonID ? PhysicsWorld.grabFollowUnderSurfaceForce : 1.0
        var f = ((g.target - p) * k - v * c) * (brake * soft)
        if directionalFade, penFade < 1 {
            let d = body.selfPenetrationFadeDirection
            if d.lengthSquared > 0.25 {
                // d 是分离方向；合力沿 -d 的分量才是在压紧两层膜，只缩它
                let along = f.dot(d)
                if along < 0 { f -= d * (along * (1.0 - penFade)) }
            } else {
                // 没记到方向（理论上不会）：退回乘在合力上，宁可保守
                f = f * penFade
            }
        }
        // 力的上限：超过之后气球跟不上就从手里滑脱，不会被无限用力压进墙里
        let mag = f.length
        // 抓取力上限按**自重**放大（2026-09-19，默认1倍自重）：
        // `grabMaxForce` 2 N 是按空气球标定的（标准态 13.9 到 30.9 g、自重 0.14 到 0.30 N）。
        // 内容物换成液体水之后质量是空气球的 428 到 488 倍（5.93 到 14.97 kg、自重 58.1 到 146.8 N），
        // 2 N 连自重的 1/29 都不到，七个形状实测跟随率 -0.02 到 0.17：拖不动是**质量量级的物理必然**，
        // 与接触、衰减、刹车都无关（合力全程顶在 2.000 N 上限）。
        // 把上限改成 `max(grabMaxForce, 倍数 × m·g)` 就能按自重标定；倍数为 0 表示保持原样。
        var limit = PhysicsWorld.grabMaxForce
        if PhysicsWorld.grabMaxForceWeightMultiple > 0 {
            limit = Swift.max(limit, PhysicsWorld.grabMaxForceWeightMultiple * mass * settings.gravity)
        }
        if mag > limit { f = f * (limit / mag) }
        PhysicsWorld.diagnosticGrabForce = f.length
        let bodyShare = Swift.min(Swift.max(PhysicsWorld.grabBodyShare, 0.0), 1.0)
        for i in 0..<body.vertexCount {
            var fi = f * (bodyShare * body.masses[i] / mass)
            let w = g.anchor.weights[i]
            if w != 0 { fi += f * ((1.0 - bodyShare) * w) }
            body.externalForces[i] += fi
        }
    }

    private func applySurfaceForce(dt: Double) {
        guard var state = surfaceForce, let b = instance(state.balloonID) else { return }
        let body = b.body
        let n = body.vertexCount
        guard n > 2 else { return }
        if state.patch.isEmpty {
            state.patch = makeSurfacePatch(body: body, worldPoint: state.worldPoint)
            state.referenceRadius = nil
            applyHandMass(body: body, patch: state.patch)
        }
        state.elapsed += dt
        guard let first = state.patch.first?.0, let last = state.patch.last?.0 else { return }
        // 受力面的当前位置（按权重平均），光标风格下它是被拉的那个「点」
        var patchCenter = Vector2.zero, patchWeight = 0.0
        for (i, w) in state.patch { patchCenter += body.positions[i] * w; patchWeight += w }
        if patchWeight > 0 { patchCenter *= 1.0 / patchWeight }
        // 方向。法向风格：受力面两端弦的法向（外环逆时针，右转90度朝外），shift切换内外。
        // 光标风格（决策152）：直接指向光标——「之后的鼠标移动是拉扯这个点」，
        // 往球里推就是按压、往外拉就是拉扯，方向隐含在光标怎么走里，不需要shift。
        var normal: Vector2
        var pullScale = 1.0
        switch settings.surfaceGestureStyle {
        case .normalPress:
            let chord = body.positions[last] - body.positions[first]
            normal = Vector2(x: chord.y, y: -chord.x).normalized(or: Vector2(x: 0, y: 1))
            if state.mode == .press { normal = normal * -1 }
        case .cursorPull:
            // 方向取「光标自按下以来走的方向」，而**不是**瞬时的受力面到光标的连线。
            // 后者不行：抓取弹簧会把整只球拖到光标处，受力面往往越过光标一点点，
            // 连线于是翻转成朝内，静止时反而把球皮往里按（本机实测受力面心1.4309对光标1.4272，
            // 内陷4.15 mm）。改成沿拖动方向取**超前量**：球皮落在光标后面才拉，追上了就不再施力。
            let travel = state.worldPoint - (state.origin ?? state.worldPoint)
            let pullDir = travel.normalized(or: Vector2(x: 0, y: 1))
            let lead = (state.worldPoint - patchCenter).dot(pullDir)
            let reference = Swift.max(settings.surfaceForcePatchWidth * 0.5, 1e-4)
            normal = pullDir
            pullScale = Swift.max(0.0, Swift.min(lead / reference, 1.0))
        }
        state.normal = normal
        let centerIndex = state.patch[state.patch.count / 2].0
        let centroidNow = body.centroid
        let rNow = body.positions[centerIndex].distance(to: centroidNow)
        if state.referenceRadius == nil { state.referenceRadius = rNow }
        surfaceForce = state

        let ramp = settings.surfaceForceRampSeconds > 0
            ? min(state.elapsed / settings.surfaceForceRampSeconds, 1.0) : 1.0
        // 深度上限（需求方2026-09-16重做口径）：原来用「受力点到质心的初始距离」做参考，
        // 而`surfaceForceMove`每次都会重建受力面并把参考半径清掉，于是参考值每帧都跟着已经压凹的形状走，
        // 上限永远不触发：7.5 N压在几乎放空的气球上会把球皮压穿、多边形翻转，本机复现到λ 1671、顶点速度1880 m/s。
        // 改用与形变无关的口径：沿受力方向的「当前宽度 / 目标宽度」，目标宽度只随气量变、与凹凸无关。
        var depthFade = 1.0
        let limit = max(settings.surfaceForceMaxDepthFraction, 0)
        if limit > 0 {
            let ratio = body.widthRatio(along: normal)
            // 光标风格下没有「按压还是拉扯」之分（方向隐含在光标怎么走里），压扁与拉长都要衰减
            let travelled = settings.surfaceGestureStyle == .cursorPull
                ? Swift.abs(1.0 - ratio)
                : (state.mode == .press ? (1.0 - ratio) : (ratio - 1.0))
            let t = travelled / limit
            depthFade = t <= 0.8 ? 1.0 : max(0.0, (1.0 - t) / 0.2)
        }
        // 兜底：整只气球已经濒临异常时把外力收掉，不论方向。上面那条只看受力方向，
        // 顶到屏幕边缘或另一只气球时危险方向可能是别的轴。
        depthFade *= body.deformationBrake(limit: max(settings.surfaceForceMaxDepthFraction, 0.05))
        // 速度调节器：受力面沿受力方向的平均速度接近上限时衰减外力，让自碰撞来得及挡住
        var speedFade = 1.0
        let vMax = max(settings.surfaceForceMaxSpeed, 1e-3)
        var vAlong = 0.0, wAll = 0.0
        for (i, w) in state.patch { vAlong += body.velocities[i].dot(normal) * w; wAll += w }
        if wAll > 0 {
            let v = vAlong / wAll
            if v > 0.5 * vMax { speedFade = max(0.0, (vMax - v) / (0.5 * vMax)) }
        }
        // 气量淡出（需求方2026-09-16）：气量很低时球皮松弛、内压几乎为零，整只气球撑不住物理量级的外力。
        // 本机复现：放气18次（气量约5%）时7.5 N把球皮压穿并翻转，面积变负、λ到1671、顶点速度1880 m/s；
        // 同样气量下2 N与4 N都稳定，纯拖动分毫不动。现实里瘪气球本来就是一按就折，不该吃满「按实的手劲」。
        let fill = b.gas.standardMoles > 0 ? b.gas.totalMoles / b.gas.standardMoles : 1.0
        let fillFade = min(max(fill / PhysicsWorld.surfaceForceFullFill, 0.0), 1.0)
        let total = settings.surfaceForceNewtons * (state.boosted ? settings.surfaceForceBoostMultiplier : 1.0)
            * pullScale
            * ramp * depthFade * speedFade * fillFade
        guard total > 0, wAll > 0 else { return }
        var applied = [Vector2](repeating: .zero, count: n)
        let damping = max(settings.surfaceForceDamping, 0)
        // 局部阻尼相对气球自身的速度，不相对世界：按世界速度阻尼时，受力面等于被钉在屏幕上，
        // 按住不放同时拖动气球（需求方2026-09-15）会被这股阻尼刹住（实测光标走300 mm、气球只跟了80 mm）。
        let frameVelocity = body.centerVelocity
        for (i, w) in state.patch {
            applied[i] += normal * (total * w / wAll)
            if damping > 0 { applied[i] -= (body.velocities[i] - frameVelocity) * (damping * body.masses[i] * w) }
        }
        // 自平衡：净力按质量分摊扣回，净力矩按转动惯量分摊扣回。分摊用气球自身的质量分布（扣掉手的附加质量），
        // 否则手的质量占大头时反作用力几乎全部落回受力面，等于没施力。
        var net = Vector2.zero
        for f in applied { net += f }
        let hand = body.extraVertexMass
        @inline(__always) func bodyMass(_ i: Int) -> Double {
            hand.isEmpty ? body.masses[i] : max(body.masses[i] - hand[i], 1e-9)
        }
        var mTotal = 0.0
        for i in 0..<n { mTotal += bodyMass(i) }
        if mTotal > 0 {
            for i in 0..<n { applied[i] -= net * (bodyMass(i) / mTotal) }
        }
        // 力矩要绕质量中心扣，不是绕顶点平均：绕顶点平均扣时Σ(-perp(r)·α·m) = -α·perp(M·(质心 - 顶点平均))不为零，
        // 等于每子步给气球注入一股净力（实测拉扯14 N时气球以1.3 m/s飞出去）。扣完再收一次净力，保证合力严格为零。
        var com = Vector2.zero
        for i in 0..<n { com += body.positions[i] * bodyMass(i) }
        if mTotal > 0 { com *= 1.0 / mTotal }
        var torque = 0.0
        var inertia = 0.0
        for i in 0..<n {
            let r = body.positions[i] - com
            torque += r.x * applied[i].y - r.y * applied[i].x
            inertia += bodyMass(i) * r.lengthSquared
        }
        if inertia > 1e-12 {
            let alpha = torque / inertia
            for i in 0..<n {
                let r = body.positions[i] - com
                applied[i] -= Vector2(x: -r.y, y: r.x) * (alpha * bodyMass(i))
            }
        }
        if mTotal > 0 {
            var residual = Vector2.zero
            for f in applied { residual += f }
            for i in 0..<n { applied[i] -= residual * (bodyMass(i) / mTotal) }
        }
        // 刚体阻尼（决策87、91）：按住期间把整只气球的平移与自转也压住，等价于「手按着球」。只动刚体模态，不碰形变。
        // 刚体模态与力的分布都必须用积分实际用的质量（含手的附加质量），不能用扣掉手的`bodyMass`：
        // 手的附加质量是气球本身的十倍且全压在受力面上，按`bodyMass`分布时同一个「刚体」阻尼场在受力面上
        // 只产生十一分之一的减速度，等于刹住轻的球身、放过重的受力面，凭空造出绕受力面的转动
        // （本机实测按住不放时质心4 s绕锚点走出180 mm，关掉这项阻尼反而不滑；决策91）。
        let bodyDamping = max(settings.surfaceForceBodyDamping, 0)
        if bodyDamping > 0 {
            var mAll = 0.0
            var comAll = Vector2.zero
            for i in 0..<n { mAll += body.masses[i]; comAll += body.positions[i] * body.masses[i] }
            guard mAll > 1e-12 else { return }
            comAll *= 1.0 / mAll
            let vc = body.centerVelocity
            var angular = 0.0, inertiaAll = 0.0
            for i in 0..<n {
                let r = body.positions[i] - comAll
                let rel = body.velocities[i] - vc
                angular += body.masses[i] * (r.x * rel.y - r.y * rel.x)
                inertiaAll += body.masses[i] * r.lengthSquared
            }
            let omega = inertiaAll > 1e-12 ? angular / inertiaAll : 0
            // 自转直接压住；平移压的是「相对抓取目标的速度」：光标不动时等于按住气球，光标移动时不妨碍跟随。
            // 全压平移会把拖动一起刹掉（实测光标走300 mm、气球只跟了66 mm）；完全不压则抓取锚点随凹陷沉进球皮、
            // 抓取每子步把气球往外拽，2 s内滑出150 mm（本机实测）。
            let reference = grab?.balloonID == state.balloonID ? grabTargetVelocity : .zero
            let slip = vc - reference
            // 指数形式：显式的`D·dt`在D较大时会过冲发散（实测bodydamp 600时气球乱甩），这里等价于每子步
            // 保留exp(-D·dt)，对任意D都稳定，小D时与原来的线性阻尼一致。
            let rate = (1.0 - exp(-bodyDamping * dt)) / dt
            for i in 0..<n {
                let r = body.positions[i] - comAll
                applied[i] -= (Vector2(x: -r.y, y: r.x) * omega + slip) * (rate * body.masses[i])
            }
        }
        for i in 0..<n { body.externalForces[i] += applied[i] }
    }

    /// 把「手的有效质量」按权重加到受力面顶点上（决策79）；`patch`为空时清除。
    private func applyHandMass(body: SoftBalloon, patch: [(Int, Double)]) {
        let hand = max(settings.surfaceForceHandMass, 0)
        if patch.isEmpty || hand <= 0 {
            body.extraVertexMass = []
            return
        }
        var wAll = 0.0
        for (_, w) in patch { wAll += w }
        guard wAll > 0 else { body.extraVertexMass = []; return }
        var extra = [Double](repeating: 0, count: body.vertexCount)
        for (i, w) in patch { extra[i] = hand * w / wAll }
        body.extraVertexMass = extra
    }

    /// 受力面：离光标最近的外环顶点两侧各取半个受力宽度的弧，权重为抬升余弦（中心1、两端0）。
    private func makeSurfacePatch(body: SoftBalloon, worldPoint: Vector2) -> [(Int, Double)] {
        let n = body.vertexCount
        let outer = body.loopRanges.first.map { Array($0.start..<($0.start + $0.count)) } ?? Array(0..<n)
        var center = outer[0]
        var best = Double.infinity
        for i in outer {
            let d = body.positions[i].distance(to: worldPoint)
            if d < best { best = d; center = i }
        }
        let half = max(settings.surfaceForcePatchWidth, 1e-4) * 0.5
        var before: [(Int, Double)] = [], after: [(Int, Double)] = []
        for direction in 0..<2 {
            var v = center
            var arc = 0.0
            while arc < half {
                let next = direction == 0 ? body.prevVertex[v] : body.nextVertex[v]
                if next == center { break }
                arc += body.positions[v].distance(to: body.positions[next])
                if arc > half { break }
                let w = 0.5 * (1.0 + cos(Double.pi * arc / half))
                if direction == 0 { before.insert((next, w), at: 0) } else { after.append((next, w)) }
                v = next
            }
        }
        return before + [(center, 1.0)] + after
    }

    private func inflate(_ b: BalloonInstance, mode: InflateMode, cursor: Vector2?) {
        let env = currentEnvironment
        let opts = currentOptions()
        let cursorChamber = cursor.flatMap { chamber(of: b.body, containing: $0) }
        // 充气时自动打结（默认开）：增加气量的操作先打结，避免刚放空自动解结（Q24）的气球一边充一边喷气乱飞
        if settings.autoTieOnInflate {
            switch mode {
            case .once, .toStandard, .toMax:
                if !b.body.isTied {
                    b.body.isTied = true
                    // 解除自动解结的待发状态：刚打结时气量仍在1%以下，不解除的话同一子步末尾又会被解开
                    b.autoUntieArmed = false
                }
            case .deflateOnce, .toEmpty:
                break
            }
        }
        switch mode {
        case .once:
            b.gas.addPuff(volume: settings.singleInflateVolume, species: nextGas,
                          placement: settings.inflatePlacement, cursorChamber: cursorChamber, env: env,
                          smoothing: settings.singlePuffSmoothingDuration, allowOverInflation: settings.allowOverInflation)
        case .deflateOnce:
            b.gas.removePuff(volume: settings.singleDeflateVolume, placement: settings.deflatePlacement,
                             cursorChamber: cursorChamber, env: env, smoothing: settings.singlePuffSmoothingDuration)
        case .toStandard:
            b.gas.rampTotal(to: .standard, species: nextGas, duration: settings.effectiveTransitionDuration, env: env)
        case .toMax:
            if isRigid || !settings.allowOverInflation { return }
            b.gas.rampTotal(to: .maximum, species: nextGas, duration: settings.effectiveTransitionDuration, env: env)
        case .toEmpty:
            if b.gas.autoInflateEnabled { return }
            b.gas.rampTotal(to: .empty, species: .air, duration: settings.effectiveTransitionDuration, env: env)
        }
        _ = opts
    }

    /// 光标所在腔（点在多边形内）。
    private func chamber(of body: SoftBalloon, containing p: Vector2) -> Int? {
        for (ci, region) in body.regions.enumerated() where !region.isThroat {
            if pointInPolygon(p, body.positions, region.vertexIDs) { return ci }
        }
        return nil
    }

    private func pointInPolygon(_ p: Vector2, _ pts: [Vector2], _ ids: [Int]) -> Bool {
        var inside = false
        let n = ids.count
        var j = n - 1
        for i in 0..<n {
            let a = pts[ids[i]], b = pts[ids[j]]
            if (a.y > p.y) != (b.y > p.y) {
                let x = a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x)
                if p.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    // MARK: - 连接

    private func connectBalloons(_ idA: BalloonID, _ idB: BalloonID) {
        guard idA != idB, let a = instance(idA), let b = instance(idB) else { return }
        let pa = SoftAnchor.knotMidpoint(balloon: a.body).position(in: a.body)
        let pb = SoftAnchor.knotMidpoint(balloon: b.body).position(in: b.body)
        rubberBands.append(RubberBand(id: nextBandID, balloonA: idA, endpoint: .balloon(idB),
                                      restLength: pa.distance(to: pb), stiffness: settings.rubberBandStiffness))
        chains[nextBandID] = RopeChain(count: PhysicsWorld.ropeBeadCount, from: pa, to: pb)
        nextBandID += 1
    }

    /// 窗口连接：`localPoint`为点击点相对窗口矩形原点的偏移；锚点取结中点到点击点连线与窗口矩形边界的交点（5.8）。
    private func connectToWindow(_ id: BalloonID, windowID: Int, localPoint: Vector2) {
        guard let a = instance(id), let w = lastObstacles.windows.first(where: { $0.id == windowID }) else { return }
        let knot = SoftAnchor.knotMidpoint(balloon: a.body).position(in: a.body)
        let click = Vector2(x: w.frame.x + localPoint.x, y: w.frame.y + localPoint.y)
        let hit = segmentRectEntry(from: knot, to: click, rect: w.frame) ?? click
        let offset = Vector2(x: hit.x - w.frame.x, y: hit.y - w.frame.y)
        rubberBands.append(RubberBand(id: nextBandID, balloonA: id, endpoint: .window(id: windowID, localOffset: offset),
                                      restLength: knot.distance(to: hit), stiffness: settings.rubberBandStiffness))
        chains[nextBandID] = RopeChain(count: PhysicsWorld.ropeBeadCount, from: knot, to: hit)
        nextBandID += 1
    }

    private func connectToWindowEdge(_ id: BalloonID, windowID: Int, anchor: WindowEdgeAnchor) {
        guard let a = instance(id), let w = lastObstacles.windows.first(where: { $0.id == windowID }),
              let hit = anchor.point(in: w.frame) else { return }
        let knot = SoftAnchor.knotMidpoint(balloon: a.body).position(in: a.body)
        let offset = Vector2(x: hit.x - w.frame.x, y: hit.y - w.frame.y)
        rubberBands.append(RubberBand(id: nextBandID, balloonA: id, endpoint: .window(id: windowID, localOffset: offset),
                                      restLength: knot.distance(to: hit), stiffness: settings.rubberBandStiffness,
                                      windowEdgeAnchor: anchor))
        chains[nextBandID] = RopeChain(count: PhysicsWorld.ropeBeadCount, from: knot, to: hit)
        nextBandID += 1
    }

    /// Replaces only a currently present window rope. The visual chain starts fresh at the new endpoint.
    private func reconnectConnectionToWindowEdge(_ connectionID: Int, windowID: Int, anchor: WindowEdgeAnchor) {
        guard let index = rubberBands.firstIndex(where: { $0.id == connectionID }),
              case let .window(oldWindowID, _) = rubberBands[index].endpoint,
              lastObstacles.windows.contains(where: { $0.id == oldWindowID }),
              let source = instance(rubberBands[index].balloonA),
              let target = lastObstacles.windows.first(where: { $0.id == windowID }),
              !target.blocksAllBalloonLayers, let hit = anchor.point(in: target.frame) else { return }
        let knot = SoftAnchor.knotMidpoint(balloon: source.body).position(in: source.body)
        let restLength = knot.distance(to: hit)
        guard knot.x.isFinite, knot.y.isFinite, restLength.isFinite else { return }
        var replacement = rubberBands[index]
        replacement.endpoint = .window(id: windowID, localOffset: .init(x: hit.x - target.frame.x, y: hit.y - target.frame.y))
        replacement.windowEdgeAnchor = anchor
        replacement.restLength = restLength
        rubberBands[index] = replacement
        chains[connectionID] = RopeChain(count: PhysicsWorld.ropeBeadCount, from: knot, to: hit)
    }

    /// 线段与矩形边界的进入点（起点在矩形外时）。
    private func segmentRectEntry(from a: Vector2, to b: Vector2, rect: BoardRect) -> Vector2? {
        if rect.contains(a) { return a }
        let d = b - a
        var tEntry = 0.0
        var tExit = 1.0
        for axis in 0..<2 {
            let s = axis == 0 ? a.x : a.y
            let dd = axis == 0 ? d.x : d.y
            let lo = axis == 0 ? rect.minX : rect.minY
            let hi = axis == 0 ? rect.maxX : rect.maxY
            if abs(dd) < 1e-12 {
                if s < lo || s > hi { return nil }
                continue
            }
            var t1 = (lo - s) / dd, t2 = (hi - s) / dd
            if t1 > t2 { swap(&t1, &t2) }
            tEntry = max(tEntry, t1)
            tExit = min(tExit, t2)
            if tEntry > tExit { return nil }
        }
        return a + d * tEntry
    }

    private func bindForever(_ ids: [BalloonID]) {
        let valid = ids.filter { instance($0) != nil }
        if valid.count < 2 { return }
        var members = Set(valid)
        // 合并已有节点
        var keep: [SharedNozzleNode] = []
        for node in sharedNodes {
            if node.members.contains(where: { members.contains($0) }) {
                members.formUnion(node.members)
            } else {
                keep.append(node)
            }
        }
        sharedNodes = keep
        let node = SharedNozzleNode(members: valid + members.subtracting(valid).sorted())
        node.arm(balloons: Dictionary(uniqueKeysWithValues: balloons.map { ($0.id, $0.body) }), duration: settings.effectiveTransitionDuration)
        sharedNodes.append(node)
    }

    // MARK: - 帧与子步

    private var isRigid: Bool { environment.softness.value <= 0 }

    /// 由当前有效柔软程度得到求解参数。
    /// 膜跨度与弯曲约束的求解参数（决策79）：产品路径的取值，标定工具可改写。
    /// `bendingScale`为1时按膜线张力F = 2T·D与拉伸模量2T'·D的物理标定；参考试验与资产管线用`SolverOptions`的默认0（关闭）。
    public static var membraneBendingScale: Double = 1.0
    static var maxBendingCorrection: Double = 0.03
    public static var membraneSolver: SolverOptions.MembraneSolver = .iterative
    /// 隐式解的最大跨度（决策97探索用），0为全部跨度。
    public static var implicitMaxStride: Int = 0
    /// 拖拽的渐进阻力开关（诊断用，默认开）。
    public static var dragBrakeEnabled = true
    /// 产品路径的顶点速度上限，m/s（需求方2026-09-16：避免瞬移）。参考试验不走这条路径。
    public static var maxVertexSpeed: Double = 6.0
    /// 产品路径的逐边拉伸上限，相对未拉伸长度（需求方2026-09-16：避免局部被拉到不真实的长度）。
    /// 取λ_max的1.5倍：健康运行时最大边λ在6.5以下，重载荷下会到二三十（决策95），这个值只挡后者。
    public static var maxEdgeStretch: Double = BalloonCalibration.lambdaMax * 1.5
    /// 诊断开关：关掉阻力（只用于定位角动量来源）。
    static var diagnosticsDisableDrag = false
    /// 角动量逐阶段收支的诊断开关（决策91）。默认关闭。
    static var debugAngularBudget = false
    /// 空气阻力不得增大角动量（决策112）。
    public static var dragAngularClamp = true
    /// 喉道目标面积的一阶低通时间常数，s（决策114）。
    public static var throatTargetSmoothing = 0.20
    /// 喉道目标面积重解的压差死区（决策114）。
    public static var throatPressureDeadband = 0.03
    /// 喉道目标λ按腔的充气程度封顶（决策118）。
    public static var throatFollowsChamberInflation = true
    /// 振动阻尼（决策118）。
    public static var vibrationDamping = 0.40
    /// 轮廓环流阻尼（决策142）。**实测更糟，默认关闭**：堆叠抖动由0.20升到0.54、由0.16升到0.45，
    /// 而窗口挤压的热点纹丝不动（3.763对3.761）——那个热点是**局部**切向流动，环上平均切向速度接近0，
    /// 这条判据根本看不见它。开关留着以便再验。
    public static var contourCirculationDamping = 0.0
    public static var vibrationDampingTau = 0.08
    public static var membraneIterations: Int = 4
    /// 膜求解满质量的气球数上限，超过后扫掠次数减半、再超过降到1轮。
    public static var membraneFullQualityCount: Int = 24
    public static var membraneHalfQualityCount: Int = 60
    static var membraneRelax: Double = 0.3
    static var membraneTransport: Double = 0.25

    private func currentOptions() -> SolverOptions {
        var o = SolverOptions()
        let s = environment.softness.value
        if s <= 0 {
            o.shapeMatchingBeta = 1.0
            o.tensionScale = 1.0
        } else if s >= 100 {
            o.shapeMatchingBeta = SoftnessMapping.shapeMatchingBeta(100)
            o.tensionScale = 0.0
        } else {
            o.shapeMatchingBeta = SoftnessMapping.shapeMatchingBeta(s)
            o.tensionScale = SoftnessMapping.tensionScale(s)
        }
        o.velocityRetentionPerSecond = 0.4
        if PhysicsWorld.diagnosticsDisableDrag { o.dragEnabled = false }
        o.maxAreaCorrection = PhysicsWorld.maxAreaCorrectionPerSubstep
        // 膜张力弯曲约束（决策79）：产品路径按物理量级开启；参考试验与资产管线保持v1.3口径（默认0）
        o.membraneBendingScale = PhysicsWorld.membraneBendingScale
        o.dragAngularClamp = PhysicsWorld.dragAngularClamp
        o.throatTargetSmoothing = PhysicsWorld.throatTargetSmoothing
        o.throatPressureDeadband = PhysicsWorld.throatPressureDeadband
        o.throatFollowsChamberInflation = PhysicsWorld.throatFollowsChamberInflation
        o.vibrationDamping = PhysicsWorld.vibrationDamping
        o.contourCirculationDamping = PhysicsWorld.contourCirculationDamping
        o.vibrationDampingTau = PhysicsWorld.vibrationDampingTau
        o.maxBendingCorrection = PhysicsWorld.maxBendingCorrection
        // 膜求解的扫掠次数随气球数降级（架构7.2的L梯度）：局部刚度靠多轮扫掠收敛，代价与轮数成正比
        // （20只时4轮4.85 ms、2轮约3.2 ms、1轮约2.3 ms，实测见data/perf/）。
        // 数量少时保物理量级，数量多时先保帧率，形变会变软但不会发散。
        let count = balloons.count
        // 降级阶梯的下限是2轮，不能降到1轮：一轮时膜约束追不上接触注入的修正，
        // 多球加窗口的场景里会指数发散（本机实测40只加6个窗口，一轮时边λ在15 s内涨到3.5e58，两轮时稳定在41.8）。
        let iterations = count <= PhysicsWorld.membraneFullQualityCount ? PhysicsWorld.membraneIterations
            : (count <= PhysicsWorld.membraneHalfQualityCount ? max(PhysicsWorld.membraneIterations / 2, 2)
                                                              : max(PhysicsWorld.membraneIterations / 4, 2))
        o.membraneIterations = iterations
        o.maxVertexSpeed = PhysicsWorld.maxVertexSpeed
        o.maxEdgeStretch = PhysicsWorld.maxEdgeStretch
        o.membraneSolver = PhysicsWorld.membraneSolver
        o.implicitMaxStride = PhysicsWorld.implicitMaxStride
        o.removeShapeMatchingSpin = true
        o.membraneRelax = PhysicsWorld.membraneRelax
        o.membraneTransport = PhysicsWorld.membraneTransport
        return o
    }

    private var frameCandidates: [ContactCandidate] = []
    /// 本帧处于L3降级的层级（诊断可读）。
    public private(set) var l3ActiveLayers: Set<BalloonLayer> = []
    /// 本帧深度重叠的气球对（数组下标，i<j）。
    private var deepPairs: [(Int, Int)] = []
    /// n×n布尔矩阵（i*n+j），供候选生成的排除闭包无哈希查询。
    private var deepPairMatrix: [Bool] = []
    private var frameWalls: [HalfPlaneWall] = []
    /// 逐显示器的边界墙（多显示器且非「广域」时用；单显示器时与`frameWalls`等价）。
    private var frameWallsPerDisplay: [[HalfPlaneWall]] = []
    /// 判定两个显示器是否相邻的容差，m（约1 mm世界尺度）。
    static let displayTouchTolerance = 1e-3
    private var frameWindows: [(obstacle: WindowObstacle, sdf: RoundedRectSDF, movement: Vector2)] = []
    /// 每个窗口第一次被看到的模拟时刻（决策173）。**刚出现的窗口要把接触修正渐进加上**：
    /// 窗口表是按`captureHz`采样的，一个窗口可能在它第一次出现的那一帧就已经整个盖住气球，
    /// 而那一帧没有`previousFrame`、走不了采样间扫掠，于是`resolveContact`在**一帧之内**
    /// 把每个顶点都推到窗口边界上——气球被压成一条，实测第0帧最小面积比只有**0.059**
    /// （需求方留档：「窗口快照30 Hz导致『出现那一帧就已压进气球』」）。
    /// 渐进加上之后气球有几帧时间挤出去或被推开，而不是当场拍扁。
    private var windowFirstSeen: [Int: Double] = [:]
    private var firstSubstepOfFrame = false
    private var excludedVertexSets: [Set<Int>] = []

    /// 拥挤与包裹的退避判定（需求方2026-09-16）。**必须在子步之前**：判定放在帧末时，
    /// 窗口出现的那一帧气球已经在子步里被压坏了（本机复现：全屏窗口压上来的第一帧面积比掉到0.006、
    /// 甚至多边形翻转成负面积，退避之后也回不来）。这里在任何接触解算之前就把它们挪走。
    private func applyCrowdingRetreat(frameDt: Double) {
        guard canRetreat else { return }
        let crowded = windowLayerCrowding() > 1.0
        // `!b.retreatDisabled`：逐球「禁用退避」在这里拦掉拥挤、遮盖、压扁三条（IF-9）
        for b in balloons where !b.isRemoving && pins[b.id] == nil && b.layer == .normal && !b.retreatDisabled {
            // 被拖动中的气球默认退到窗口前方，且不打断拖拽（需求方2026-09-16）
            let engulfer = engulfingWindowID(b)
            // 遮盖与拥挤都改用**与挤压路径同一个口径**（决策134）：被压掉的宽度比例，
            // 阈值直接取「最大挤压量（窗口）」那条滑块。原来这里用的是「面积亏空≥6%」的硬编码，
            // 6%远早于挤压路径的50%，于是遮盖那条永远先触发，气球还没怎么变形就退走了
            // （需求方2026-09-16「窗口压到气球上，退避前的形变仍然太弱」「阈值需要跟着设置走」）。
            let squeeze = b.body.worstSqueezeFraction()
            let threshold = settings.squeezeThreshold
            let squeezedEnough = threshold.isFinite && squeeze >= threshold
            let covered = engulfer != nil && squeezedEnough
            // 第三条：**持续的面积亏空**（决策164）。前两条都有同一个盲区：
            // 气球被接触求解推到窗口边界上之后处于「半进半出」，单窗口对包围盒的遮盖比只剩0.26到0.56
            // （门限0.90，`engulfer`直接判nil），被压掉的宽度比例只有0.06到0.45（门限0.5），
            // 而这一层的空闲面积又还装得下一只球（`crowded`为false）——三条一条都不成立，
            // 气球于是被窗口与屏幕边界对夹着**永远退不掉**，末态面积只剩标准的一半
            // （需求方2026-09-17「始终退避不成功，被挤压到屏幕边缘的极小空隙中，形态异常」）。
            //
            // 这一条直接量**结果**而不是成因：不管是哪个几何关系造成的，只要球被压掉这么多面积
            // 且持续到驻留期满，就该退避。门限取得很高（默认亏空35%）正是为了不重蹈决策134的覆辙——
            // 当年那条硬编码的「面积亏空6%」远早于挤压路径的50%，于是遮盖那条永远先触发。
            // 实测常规接触远到不了这个数：决策133那组「6只球配90%覆盖的窗口」先压到面积比0.58（亏空42%）
            // 才由挤压路径退避，而本条要在同样的亏空上再等满驻留期。
            let areaDeficit = b.body.standardAreaDeficit()
            b.frameWorstSqueeze = squeeze
            b.frameAreaDeficit = areaDeficit
            let crushed = areaDeficit >= settings.areaDeficitThreshold
            if PhysicsWorld.diagnosticRetreatCountsEnabled {
                PhysicsWorld.diagnosticWorstDeficit = Swift.max(PhysicsWorld.diagnosticWorstDeficit, areaDeficit)
                if crowded { PhysicsWorld.diagnosticRetreatCounts["拥挤成立", default: 0] += 1 }
                if covered { PhysicsWorld.diagnosticRetreatCounts["遮盖成立", default: 0] += 1 }
                if crushed { PhysicsWorld.diagnosticRetreatCounts["压扁成立", default: 0] += 1 }
            }
            guard crowded || covered || crushed else {
                if PhysicsWorld.diagnosticRetreatCountsEnabled {
                    PhysicsWorld.diagnosticRetreatCounts["三条都不成立", default: 0] += 1
                }
                // 施密特触发（决策164）：亏空刚好压在门限上的球会在门限两侧抖，
                // 每次回落一帧都把0.6秒的驻留计时清零，于是永远攒不满、永远退不掉
                // （debug档实测20只里有2只卡在0.353这个位置）。回落到门限的八成以内只是**不再累加**，
                // 不清零；真的松开了才清。
                if areaDeficit < settings.areaDeficitThreshold * 0.8 {
                    b.retreat.decayCrowd(frameDt)
                }
                continue
            }
            // 条件要连续成立一段时间才退避：原来是瞬时触发，窗口一压上来就退，来不及变形
            // 「被压扁」单独用一个长得多的驻留期（决策169）
            let delay = (crushed && !crowded && !covered)
                ? PhysicsWorld.crushRetreatDelay : PhysicsWorld.crowdRetreatDelay
            guard b.retreat.tickCrowd(frameDt, delay: delay) else {
                if PhysicsWorld.diagnosticRetreatCountsEnabled {
                    PhysicsWorld.diagnosticRetreatCounts["驻留期未满", default: 0] += 1
                }
                continue
            }
            if PhysicsWorld.diagnosticRetreatCountsEnabled {
                PhysicsWorld.diagnosticRetreatCounts["真的退避了", default: 0] += 1
            }
            b.retreat.forceRetreat(blockers: engulfer.map { Set([$0]) } ?? [],
                                   crowded: crowded, covered: !crowded && covered,
                                   crushed: !crowded && !covered && crushed,
                                   speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
            b.layer = retreatLayer(for: b)
            b.layerIsExplicit = false
            b.retreatEnteredTick = tick
            limitRetreatSpeed(b)
        }
    }

    private func beginFrame(frameDt: Double) {
        // 单帧位移上限的基准（决策181）：必须在`applyCrowdingRetreat`换层与子步开跑之前登记，
        // 否则帧首那条退避路径造成的位移就落在基准之外、量不到。
        for b in balloons {
            b.frameStartCentroid = b.body.centroid
            b.normalLayerEntryRemaining = Swift.max(0, b.normalLayerEntryRemaining - frameDt)
        }
        applyCrowdingRetreat(frameDt: frameDt)
        // 刚体模式冻结/解冻
        let rigid = isRigid
        for b in balloons {
            for r in b.body.regions where !r.isThroat {
                if rigid { if r.frozenArea == nil { r.frozenArea = r.area } } else { r.frozenArea = nil }
            }
            b.frameContacts.removeAll(keepingCapacity: true)
            b.contactNormals.removeAll(keepingCapacity: true)
        }
        // 边界墙（算法设计5.6的五种多显示器模式）。
        // 「广域」用全部显示器的外接矩形；其余模式逐屏建一组墙，气球按质心归属到某一屏。
        // 「连接」再把「与另一屏相邻且在该方向上有重叠」的那一侧墙去掉，等价于允许区域取矩形并集。
        frameWalls.removeAll(keepingCapacity: true)
        frameWallsPerDisplay.removeAll(keepingCapacity: true)
        let mu = settings.windowFriction
        @inline(__always) func walls(of r: BoardRect, dropping open: (left: Bool, right: Bool, bottom: Bool, top: Bool) = (false, false, false, false)) -> [HalfPlaneWall] {
            var out: [HalfPlaneWall] = []
            if !open.left { out.append(HalfPlaneWall(normal: Vector2(x: 1, y: 0), offset: r.minX, friction: mu)) }
            if !open.right { out.append(HalfPlaneWall(normal: Vector2(x: -1, y: 0), offset: -r.maxX, friction: mu)) }
            if !open.bottom { out.append(HalfPlaneWall(normal: Vector2(x: 0, y: 1), offset: r.minY, friction: mu)) }
            if !open.top { out.append(HalfPlaneWall(normal: Vector2(x: 0, y: -1), offset: -r.maxY, friction: mu)) }
            return out
        }
        if settings.boundaryMode == .wideArea {
            if let bounds = lastObstacles.allowedBounds { frameWalls = walls(of: bounds) }
        } else {
            let regions = lastObstacles.displays
            let touch = PhysicsWorld.displayTouchTolerance
            for (i, d) in regions.enumerated() {
                var open = (left: false, right: false, bottom: false, top: false)
                if settings.boundaryMode == .connected {
                    for (j, o) in regions.enumerated() where j != i {
                        let overlapY = min(d.frame.maxY, o.frame.maxY) - max(d.frame.minY, o.frame.minY)
                        let overlapX = min(d.frame.maxX, o.frame.maxX) - max(d.frame.minX, o.frame.minX)
                        if overlapY > touch {
                            if abs(o.frame.maxX - d.frame.minX) <= touch { open.left = true }
                            if abs(o.frame.minX - d.frame.maxX) <= touch { open.right = true }
                        }
                        if overlapX > touch {
                            if abs(o.frame.maxY - d.frame.minY) <= touch { open.bottom = true }
                            if abs(o.frame.minY - d.frame.maxY) <= touch { open.top = true }
                        }
                    }
                }
                frameWallsPerDisplay.append(walls(of: d.frame, dropping: open))
            }
            // 单显示器时逐屏与外接矩形完全一致，走同一条路径，参考试验逐位不变
            if frameWallsPerDisplay.count == 1 { frameWalls = frameWallsPerDisplay[0] }
        }
        // 窗口SDF与扫掠位移（只对本tick新出现的矩形变化做扫掠）
        // 记下每个窗口第一次被看到的时刻，并丢掉已经消失的（决策173）
        var seenNow = Set<Int>()
        for w in lastObstacles.windows {
            seenNow.insert(w.id)
            if windowFirstSeen[w.id] == nil { windowFirstSeen[w.id] = simTime }
        }
        windowFirstSeen = windowFirstSeen.filter { seenNow.contains($0.key) }
        frameWindows = lastObstacles.windows.map { w in
            var movement = Vector2.zero
            if let prev = w.previousFrame, lastSeenWindowFrames[w.id] != w.frame { movement = w.frame.center - prev.center }
            return (w, w.sdf, movement)
        }
        lastSeenWindowFrames = Dictionary(uniqueKeysWithValues: lastObstacles.windows.map { ($0.id, $0.frame) })
        // 气球间接触候选（按层级分组；共享气嘴成员互相排除气嘴邻域）
        excludedVertexSets = balloons.map { _ in Set<Int>() }
        var nodeOf: [BalloonID: Int] = [:]
        for (ni, node) in sharedNodes.enumerated() { for id in node.members { nodeOf[id] = ni } }
        for (bi, b) in balloons.enumerated() where nodeOf[b.id] != nil {
            if let nz = b.body.nozzle {
                for seed in [nz.knotA, nz.knotB, nz.lipA, nz.lipB] {
                    var f = seed, bk = seed
                    excludedVertexSets[bi].insert(seed)
                    for _ in 0..<2 {
                        f = b.body.nextVertex[f]
                        bk = b.body.prevVertex[bk]
                        excludedVertexSets[bi].insert(f)
                        excludedVertexSets[bi].insert(bk)
                    }
                }
            }
        }
        let bodies = balloons.map { $0.body }
        let layers = balloons.map { $0.layer }
        // 深度重叠对：顶点对胶囊接触只能解算边界附近约3.5 cm的穿透，更深的重叠（出生拥挤、200只密排）用整体分离，
        // 否则被推出的只有靠近对方边界的一圈顶点，气球会被撕开（本机复现）
        deepPairs.removeAll(keepingCapacity: true)
        if deepPairMatrix.count != bodies.count * bodies.count {
            deepPairMatrix = [Bool](repeating: false, count: bodies.count * bodies.count)
        } else {
            for k in 0..<deepPairMatrix.count { deepPairMatrix[k] = false }
        }
        let radii = bodies.map { b -> Double in
            var a = 0.0
            for r in b.regions where !r.isThroat { a += max(r.area, 0) }
            return (a / Double.pi).squareRoot()
        }
        let n = bodies.count
        let centroids = bodies.map { $0.centroid }
        // L3判定：按层统计标准面积填充率
        var fill: [BalloonLayer: Double] = [:]
        let regionArea = lastObstacles.displays.reduce(0.0) { $0 + $1.frame.width * $1.frame.height }
        for (i, b) in balloons.enumerated() where !b.isRemoving {
            var std = 0.0
            for r in b.body.regions where !r.isThroat { std += r.standardArea }
            fill[layers[i], default: 0] += std
        }
        var l3Layers = Set<BalloonLayer>()
        if regionArea > 0 {
            for (layer, a) in fill where a / regionArea > PhysicsWorld.l3FillFraction { l3Layers.insert(layer) }
        }
        l3ActiveLayers = l3Layers
        for i in 0..<n {
            for j in (i + 1)..<n where layers[i] == layers[j] && !balloons[i].isRemoving && !balloons[j].isRemoving {
                let d = centroids[i].distance(to: centroids[j])
                let ratio = l3Layers.contains(layers[i]) ? 1.0 : PhysicsWorld.deepOverlapRatio
                if d < ratio * (radii[i] + radii[j]) {
                    deepPairs.append((i, j))
                    deepPairMatrix[i * n + j] = true
                    deepPairMatrix[j * n + i] = true
                }
            }
        }
        let count = n
        let matrix = deepPairMatrix
        contactSolver.capsuleRadius = PhysicsWorld.diagnosticsCapsuleRadius
        contactSolver.selfCollisionUntangle = PhysicsWorld.selfCollisionUntangle
        contactSolver.untangleRelaxation = PhysicsWorld.untangleRelaxation
        contactSolver.untangleMinRing = PhysicsWorld.untangleMinRing
        contactSolver.contactNormalDamping = PhysicsWorld.contactNormalDamping
        contactSolver.selfCapsuleRadius = PhysicsWorld.selfCapsuleRadius
        contactSolver.selfRadiusNearRing = PhysicsWorld.selfRadiusNearRing
        contactSolver.selfRadiusFarRing = PhysicsWorld.selfRadiusFarRing
        // 自碰撞接触间距的目标形状参照（见`ContactSolver.selfGoalGapBound`）：每帧刷新一次，
        // 子步内只读。关掉修法且没挂诊断口时连这一次都不做，参照留空，求解里的算术与改前逐位相同。
        if ContactSolver.selfGoalGapBound || ContactSolver.diagnosticSelfBarrierHook != nil {
            for b in bodies { b.refreshSelfContactGoal() }
        } else {
            for b in bodies where b.selfContactGoal != nil { b.selfContactGoal = nil }
        }
        frameCandidates = contactSolver.buildCandidates(
            balloons: bodies, layers: layers,
            excluded: { i, j in matrix[i * count + j] },
            excludedVertices: nodeOf.isEmpty ? nil : excludedVertexSets,
            skipLayers: l3Layers,
            frameDt: frameDt)
        firstSubstepOfFrame = true
    }

    private func substep(dt: Double) {
        environment.advance(dt)
        let env = environment.environment
        let opts = currentOptions()
        let bodies = balloons.map { $0.body }
        let byID: [BalloonID: SoftBalloon] = Dictionary(uniqueKeysWithValues: balloons.map { ($0.id, $0.body) })

        // 1. 气体网络（含喷射推力）、喷流对他球、广域吸引
        for b in balloons {
            b.gas.update(dt: dt, env: env, settings: settings, tensionScale: opts.tensionScale, nozzleOpen: !b.body.isTied)
        }
        for b in balloons where b.gas.jet.isActive {
            for other in balloons where other !== b && other.layer == b.layer {
                applyJet(b.gas.jet, onto: other.body, env: env, options: opts)
            }
        }
        if settings.boundaryMode == .wideArea, let bounds = lastObstacles.allowedBounds {
            for b in balloons where !b.isRemoving {
                var minX = bounds.maxX, maxX = bounds.minX
                for d in lastObstacles.displays {
                    minX = min(minX, d.frame.minX); maxX = max(maxX, d.frame.maxX)
                }
                // 单显示器时与边界一致，不触发；多显示器时把屏外顶点吸向最近显示器横向范围
                b.body.accumulateLateralAttraction(minX: minX, maxX: maxX)
            }
        }

        applySurfaceForce(dt: dt)
        applyGrabSpring(dt: dt)
        // 角动量逐阶段收支（诊断用，决策91）：定位「哪个阶段在往气球里注入转动」。
        // 默认关闭，只在`press_main.swift`一类的诊断程序里打开。
        var debugL = 0.0
        if PhysicsWorld.debugAngularBudget, let b = balloons.first { debugL = b.body.angularMomentum(dt: dt) }
        @inline(__always) func noteAngular(_ stage: String) {
            guard PhysicsWorld.debugAngularBudget, let b = balloons.first else { return }
            let now = b.body.angularMomentum(dt: dt)
            print(String(format: "      %@ ΔL=%+.3e", stage, now - debugL))
            debugL = now
        }

        // 2. 预测与积分
        for b in balloons { b.body.beginSubstep(dt: dt, env: env, options: opts) }
        noteAngular("预测+膜")

        // 3. 拖动：整体平移使锚点跟随光标（框架速度 = 光标速度），单子步不超过10 m/s·dt
        if let d = drag, let b = instance(d.id) {
            let cur = d.anchor.position(in: b.body)
            var e = d.target - cur
            let maxStep = 10.0 * dt
            if e.length > maxStep {
                e = e * (maxStep / e.length)
                for i in 0..<b.body.vertexCount { b.body.shiftPrevious(vertex: i, by: e) }
            }
            b.body.translate(by: e)
        }

        // 4. 接触：边界 → 窗口（SDF与扫掠）→ 气球间。L3层（超容量）用包围圆整体推出，不做逐顶点接触
        for b in balloons {
            let dragged = (drag?.id == b.id) || (grab?.balloonID == b.id)
            let skipWalls = b.isRemoving || (settings.boundaryMode == .soft && dragged)
            let rigid = l3ActiveLayers.contains(b.layer)
            if !skipWalls {
                for wall in wallsFor(b) {
                    if rigid { projectWallRigid(wall, on: b, dt: dt) } else { projectWallRecording(wall, on: b, dt: dt) }
                }
            }
            if b.layer == .normal {
                if rigid { projectWindowsRigid(on: b, dt: dt) } else { projectWindows(on: b, dt: dt) }
            }
        }
        if !frameCandidates.isEmpty {
            contactSolver.project(frameCandidates, balloons: bodies, friction: settings.balloonFriction, dt: dt)
            // 把球间接触也记进本帧观测（决策133）：原来只有窗口与墙进得来，于是「气球之间的
            // 最大挤压量」那条设置实际管的是墙，设成100也拦不住真正的触发源（需求方2026-09-16）。
            for (bi, b) in balloons.enumerated() where bi < contactSolver.balloonContactNormals.count {
                for n in contactSolver.balloonContactNormals[bi] {
                    if !b.frameContacts.contains(where: { $0.isBalloon && $0.normal.dot(n) > 0.9 }) {
                        b.frameContacts.append(WindowContactObservation(normal: n, windowID: nil, isBalloon: true))
                    }
                }
            }
        }
        // 缠绕兜底（耳朵吸入，需求方 2026-09-18 缺陷 7 的候选丙；默认关）：
        // 下面那条深重叠判据用的是「质心距 < 0.85 ×（两球等面积圆半径之和）」，而**耳朵伸出质心的距离
        // 远超等效半径**——球被耳朵卷住时实测质心距 183 mm、门限只有 138 mm，永远判不成深重叠对；
        // 逐顶点接触这时也救不了：耳朵把球围成一圈，各顶点的最近墙法向指向四面八方，
        // 每帧几百毫米修正的合力却接近零（实测方向一致度 0.02 到 0.18）。
        // 所以这里按接触求解器认定的「缠绕对」再走一次整体分离，口径与下面那段完全一样（搬运，不注入速度）。
        if ContactSolver.earFixMode == "c" || ContactSolver.earFixMode == "ac",
           !contactSolver.wrappedPairs.isEmpty {
            var shift = [Vector2](repeating: .zero, count: bodies.count)
            let centroids = bodies.map { $0.centroid }
            var seen = Set<Int>()
            for (i, j) in contactSolver.wrappedPairs {
                guard i < bodies.count, j < bodies.count else { continue }
                let key = Swift.min(i, j) * bodies.count + Swift.max(i, j)
                if !seen.insert(key).inserted { continue }
                var dir = centroids[i] - centroids[j]
                let d = dir.length
                if d < 1e-9 {
                    dir = Vector2(x: cos(Double(i * 7 + j)), y: sin(Double(i * 7 + j)))
                } else {
                    dir = dir * (1.0 / d)
                }
                // 方向取「被缠住的那只（顶点方）离开对方质心」的一侧，与 `ContactSolver` 认定时用的一致。
                let ma = bodies[i].totalMass, mb = bodies[j].totalMass
                let fa = mb / Swift.max(ma + mb, 1e-12), fb = ma / Swift.max(ma + mb, 1e-12)
                shift[i] += dir * (PhysicsWorld.deepOverlapStep * fa)
                shift[j] += dir * (-PhysicsWorld.deepOverlapStep * fb)
            }
            for (k, body) in bodies.enumerated() {
                var s = shift[k]
                let len = s.length
                if len <= 0 { continue }
                if len > PhysicsWorld.deepOverlapTotalStep { s = s * (PhysicsWorld.deepOverlapTotalStep / len) }
                for vi in 0..<body.vertexCount { body.shiftPrevious(vertex: vi, by: s) }
                body.translate(by: s)
            }
        }
        // 深度重叠的整体分离：沿质心连线按质量比例把两球推开（当作搬运，不注入速度），每对每子步最多deepOverlapStep，
        // 每只气球累计后限幅到deepOverlapTotalStep
        if !deepPairs.isEmpty {
            var shift = [Vector2](repeating: .zero, count: bodies.count)
            let centroids = bodies.map { $0.centroid }
            for (i, j) in deepPairs {
                let a = bodies[i], b = bodies[j]
                var dir = centroids[j] - centroids[i]
                var d = dir.length
                if d < 1e-9 {
                    dir = Vector2(x: cos(Double(i * 7 + j)), y: sin(Double(i * 7 + j)))
                    d = 0
                } else {
                    dir = dir * (1.0 / d)
                }
                var ra = 0.0, rb = 0.0
                for r in a.regions where !r.isThroat { ra += max(r.area, 0) }
                for r in b.regions where !r.isThroat { rb += max(r.area, 0) }
                let ratio = l3ActiveLayers.contains(balloons[i].layer) ? 1.0 : PhysicsWorld.deepOverlapRatio
                let target = ratio * ((ra / Double.pi).squareRoot() + (rb / Double.pi).squareRoot())
                let gap = target - d
                if gap <= 0 { continue }
                let step = min(gap, PhysicsWorld.deepOverlapStep)
                let ma = a.totalMass, mb = b.totalMass
                let fa = mb / max(ma + mb, 1e-12), fb = ma / max(ma + mb, 1e-12)
                shift[i] += dir * (-step * fa)
                shift[j] += dir * (step * fb)
            }
            for (k, body) in bodies.enumerated() {
                var s = shift[k]
                let len = s.length
                if len <= 0 { continue }
                if len > PhysicsWorld.deepOverlapTotalStep { s = s * (PhysicsWorld.deepOverlapTotalStep / len) }
                for vi in 0..<body.vertexCount { body.shiftPrevious(vertex: vi, by: s) }
                body.translate(by: s)
            }
        }

        // 5. 腔面积 → 逐边 → 形状匹配
        noteAngular("接触")
        for b in balloons { b.body.projectInternalConstraints(dt: dt, env: env, options: opts) }
        noteAngular("面积+边+形状")

        // 6. 附着：贴住、橡皮筋、打结、共享气嘴粒子
        // 抓取不在这里：自决策131改成弹簧之后走的是`applyGrabSpring`（每子步在约束之前施力）。
        // 原来这里还留着一段位置式投影，条件是`!grabSpringEnabled`，也就是从未执行过（决策149）；
        // 它携带的渐进阻力与「外力生效时放软」已搬进`applyGrabSpring`（决策151），这段已删除。
        for (id, pin) in pins.sorted(by: { $0.key < $1.key }) {
            if let b = instance(id) { pin.project(balloon: b.body, dt: dt) }
        }
        for band in rubberBands {
            guard let a = instance(band.balloonA) else { continue }
            let anchorA = SoftAnchor.knotMidpoint(balloon: a.body)
            switch band.endpoint {
            case let .balloon(idB):
                guard let bb = instance(idB) else { continue }
                band.project(balloonA: a.body, anchorA: anchorA, balloonB: bb.body,
                             anchorB: SoftAnchor.knotMidpoint(balloon: bb.body), fixedPoint: nil, dt: dt)
            case let .window(wid, offset):
                guard let w = lastObstacles.windows.first(where: { $0.id == wid }) else { continue }
                guard let p = windowBandPoint(band, frame: w.frame, offset: offset) else { continue }
                band.project(balloonA: a.body, anchorA: anchorA, balloonB: nil, anchorB: nil, fixedPoint: p, dt: dt)
            }
        }
        for b in balloons { b.body.projectKnot(dt: dt) }
        for node in sharedNodes { node.project(balloons: byID, dt: dt) }

        // 6.5 附着之后再夹一次逐边拉伸：`projectInternalConstraints`末尾那道兜底在附着之前，
        // 抓取与按压会把边重新拉开，实测5 N单点按压下notes最大边λ到11.06、treble到16.50（λ_max只有4.5），
        // 被拉长的那段轮廓直接扫过对面的轮廓造成自交，且穿过之后接触的内外判定翻转，再也回不来（决策113）。
        if opts.maxEdgeStretch.isFinite {
            for b in balloons { b.body.clampEdgeStretch(opts.maxEdgeStretch) }
        }
        // 翻转区兜底（决策123）：面积变负后没有任何既有约束救得回来
        if PhysicsWorld.unfoldRate > 0 {
            for b in balloons { b.body.unfoldInvertedRegions(rate: PhysicsWorld.unfoldRate, floor: PhysicsWorld.unfoldFloor) }
        }

        // 7. 速度回算与阻尼
        noteAngular("附着")
        for b in balloons {
            // 速度上限逐只给：气量低的气球收紧，避免松弛的球皮被墙顶得边缘乱跳（需求方2026-09-16）
            var o = opts
            o.maxVertexSpeed = vertexSpeedLimit(for: b)
            o.maxRigidSpeed = PhysicsWorld.maxVertexSpeed
            b.body.endSubstep(dt: dt, options: o)
        }
        clampSurfaceForceSpeed()

        // 8. 自动解结（Q24）：只在气量从≥1%降到<1%标准量的瞬间解结一次
        // 液体按体积记账、摩尔数恒为0（Q8），只看摩尔数的话「换成液体水」这条命令本身就满足「空了」，
        // 气球在换水的那一帧被自动解结（本机复现）；装满水的球不是空球，液体体积也要计进判据。
        for b in balloons {
            let empty = b.gas.totalMoles < 0.01 * b.gas.standardMoles
                && b.gas.totalLiquidVolume < 0.01 * b.gas.standardVolume
            if empty {
                if b.autoUntieArmed {
                    b.body.isTied = false
                    b.autoUntieArmed = false
                }
            } else {
                b.autoUntieArmed = true
            }
        }
        firstSubstepOfFrame = false
    }

    /// 一组矩形裁剪到`bounds`之后的**并集**面积。
    ///
    /// 存在的理由：窗口在真实桌面上**天然层层重叠**（浏览器压着编辑器压着终端），
    /// 按面积求和会把同一块屏幕算好几遍。原来`windowLayerCrowding`就是这么算的，
    /// 注释里写「偏大的估计、判据偏保守、这正是需要的方向」——在大屏上确实只是偏保守，
    /// 在小屏上却会**恒真**：求和一旦越过屏幕面积，可用面积就被夹成0、拥挤度变成无穷大，
    /// 气球常态就待在退避层（需求方2026-09-18 报的「仅主屏时窗口对气球完全不起作用」那台机器，
    /// 主屏是 1512×982 的小屏）。量化见`WindowCrowdingUnionTests`。
    ///
    /// 算法是坐标压缩加逐竖条归并：按所有窗口的 x 边界把区域切成竖条，
    /// 每条里把覆盖它的窗口的 y 区间排序合并，合并后的高度乘条宽就是这一条的并集面积。
    /// 复杂度 O(n² log n)，n 是普通层窗口数（几十），而且一帧只算一次（`lastWindowUnionArea`缓存）。
    public static func rectUnionArea(_ rects: [BoardRect], clippedTo bounds: BoardRect) -> Double {
        var clipped: [BoardRect] = []
        clipped.reserveCapacity(rects.count)
        for r in rects {
            let x0 = Swift.max(r.minX, bounds.minX), x1 = Swift.min(r.maxX, bounds.maxX)
            let y0 = Swift.max(r.minY, bounds.minY), y1 = Swift.min(r.maxY, bounds.maxY)
            if x1 > x0 && y1 > y0 { clipped.append(BoardRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)) }
        }
        if clipped.isEmpty { return 0 }
        if clipped.count == 1 { return clipped[0].width * clipped[0].height }
        var xs: [Double] = []
        xs.reserveCapacity(clipped.count * 2)
        for r in clipped { xs.append(r.minX); xs.append(r.maxX) }
        xs.sort()
        var total = 0.0
        var spans: [(lo: Double, hi: Double)] = []
        spans.reserveCapacity(clipped.count)
        for i in 0..<(xs.count - 1) {
            let xa = xs[i], xb = xs[i + 1]
            let stripWidth = xb - xa
            if stripWidth <= 0 { continue }
            // 取竖条中点判定「这个窗口盖不盖这一条」：中点落在窗口的 x 区间内就盖，
            // 边界重合的情形因此不会两边都算（压缩后同一条要么整条在里、要么整条在外）
            let mid = (xa + xb) * 0.5
            spans.removeAll(keepingCapacity: true)
            for r in clipped where r.minX <= mid && r.maxX >= mid { spans.append((r.minY, r.maxY)) }
            if spans.isEmpty { continue }
            spans.sort { $0.lo < $1.lo }
            var height = 0.0
            var lo = spans[0].lo, hi = spans[0].hi
            for s in spans.dropFirst() {
                if s.lo > hi {
                    height += hi - lo
                    lo = s.lo; hi = s.hi
                } else {
                    hi = Swift.max(hi, s.hi)
                }
            }
            height += hi - lo
            total += stripWidth * height
        }
        return total
    }

    /// 窗口层的拥挤度（需求方2026-09-16）：该层最大那只气球的标准面积（带余量）除以可用面积
    /// （允许区域减去窗口覆盖的**并集**）。超过1即「可用面积装不下这一层的气球」，触发无条件退避。
    /// 窗口覆盖走`rectUnionArea`，同一块屏幕不会因为被几个窗口叠着盖就算好几遍；
    /// 理由与量化见`rectUnionArea`。没有显示器时返回0。
    func windowLayerCrowding() -> Double {
        guard let bounds = lastObstacles.allowedBounds else { return 0 }
        let regionArea = bounds.width * bounds.height
        guard regionArea > 1e-9 else { return 0 }
        let covered = lastWindowUnionArea
        let free = Swift.max(regionArea - Swift.min(covered, regionArea), 0)
        // 需求方的口径是「如果窗口面积不足以安全容纳**任何**气球，则让它们退避」——「任何一只」，
        // 不是「全部一起铺满」。原来按所有气球标准面积之和判定，几只球配一个大窗口就会让全体退避，
        // 而且分母里的已退避者一直计入，判据再也解除不了，气球永久回不到窗口层
        // （需求方2026-09-16「退避后倾向于不回归窗口层」）。改为按最大的那只算，留一倍余量。
        // 仍然把已退避者算进候选集合：只看普通层的话它们一退走判据立刻解除、下一帧又退避，层级每帧来回跳（本机实测）。
        var largest = 0.0
        for b in balloons where !b.isRemoving && pins[b.id] == nil
            && (b.layer == .normal || (b.retreat.isRetreated && b.retreat.isCrowded)) {
            var own = 0.0
            for r in b.body.regions where !r.isThroat { own += r.standardArea }
            largest = Swift.max(largest, own)
        }
        let needed = largest * PhysicsWorld.crowdingSafetyFactor
        if needed <= 0 { return 0 }
        if free <= 1e-9 { return .infinity }
        return needed / free
    }

    private func endFrame(frameDt: Double) {
        stepRopes(frameDt: frameDt)
        // 液面晃荡（水位可视化，IF提案）：每帧一次，只算给快照看，不进任何力
        if PhysicsWorld.liquidSurfacesEnabled {
            let env = environment.environment
            for b in balloons where b.gas.totalLiquidVolume > 0 {
                b.body.advanceLiquidSurfaces(dt: frameDt, env: env)
            }
        }
        // 退避状态机与返回
        let crowded = settings.retreatEnabled && windowLayerCrowding() > 1.0
        for b in balloons where !b.isRemoving && pins[b.id] == nil {
            b.retreat.tickSpeedLimit(frameDt)
            b.retreat.tickRetreated(frameDt)
            if b.layer == .normal {
                // 逐球「禁用退避」与全局两个开关同一个出口：把阈值置为无穷，`observe`就只走`decay`
                // 那一支，计时器不会攒起来（IF-9）。
                let allowed = canRetreat && !b.retreatDisabled
                let threshold = allowed ? settings.squeezeThreshold : Double.infinity
                let balloonThreshold = allowed ? settings.balloonSqueezeThreshold : Double.infinity
                if b.retreat.observe(contacts: b.frameContacts, balloon: b.body, dt: frameDt,
                                     squeezeThreshold: threshold, balloonSqueezeThreshold: balloonThreshold) {
                    b.retreat.forceRetreat(blockers: b.retreat.blockerIDs, crowded: false,
                                           speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
                    b.layer = retreatLayer(for: b)
                    b.layerIsExplicit = false
                    b.retreatEnteredTick = tick
                    limitRetreatSpeed(b)
                }
            } else if b.retreat.isRetreated {
                // 退避只换层级、不挪位置：气球留在窗口下面，三条返回判据（致压窗口离开安全区、遮盖比例降下来、
                // 拥挤解除）没有一条会自己成立，于是永久回不来（需求方2026-09-16「退避后倾向于不回归窗口层」）。
                // 退避层不与窗口碰撞，没有任何力推得动它，必须显式给一个脱离方向。三条路径都要。
                if PhysicsWorld.driftOutOfCoverEnabled {
                    driftOutOfCover(b, windowID: windowCoverage(of: b).windowID, dt: frameDt)
                }
                if b.retreat.isCrowded {
                    if b.retreat.observeCrowdRelease(stillCrowded: crowded) { returnToNormal(b) }
                } else if b.retreat.isCrushed {
                    // 窗口盖住的比例降到门限以下就回普通层。**没有定时重试**：
                    // 决策169 的注释承诺过一条，但它从未实现，而且本轮实测有害（见`observeCrushRelease`）。
                    if b.retreat.observeCrushRelease(windows: lastObstacles.windows,
                                                     boundingBox: b.body.boundingBox,
                                                     restBox: restReleaseBox(b),
                                                     maxOverlap: PhysicsWorld.crushReleaseMaxOverlap) {
                        returnToNormal(b)
                    }
                } else if b.retreat.isCovered {
                    let cover = windowCoverage(of: b)
                    if b.retreat.observeCoverageRelease(coverage: cover.coverage,
                                                        threshold: settings.retreatCoverageThreshold,
                                                        hysteresis: settings.retreatCoverageHysteresis) {
                        returnToNormal(b)
                    }
                } else if b.retreat.isManualOnce {
                    // 「仅单次移动」（需求方2026-09-18菜单变更第2项）：与「出生在后层」同一条判据，
                    // 窗口让开就回普通层。显式锁定（`sticky: true`）的球走不到这里——它`retreat.reset()`过。
                    if b.retreat.observeManualMoveRelease(windows: lastObstacles.windows,
                                                          boundingBox: b.body.boundingBox,
                                                          maxOverlap: PhysicsWorld.crushReleaseMaxOverlap) {
                        returnToNormal(b)
                    }
                } else if b.retreat.isSpawnedBehind {
                    // 出生时留白装不下、直接生在后层的球（交接段第十一节）：窗口让开就回普通层。
                    // 它没有致压窗口可记，所以看的是所有普通层窗口的重叠比，与「压扁」同口径。
                    // 用户显式`setLayer`摆过的球走不到这里：`setLayer`会`retreat.reset()`，
                    // 状态机里不再有任何退避原因，这一整段都跳过（`testSetLayerSticks…`钉的就是这条）。
                    if b.retreat.observeSpawnBehindRelease(windows: lastObstacles.windows,
                                                           boundingBox: b.body.boundingBox,
                                                           maxOverlap: PhysicsWorld.crushReleaseMaxOverlap) {
                        returnToNormal(b)
                    }
                } else if b.retreat.observeRetreated(windows: lastObstacles.windows, boundingBox: b.body.boundingBox,
                                                     restBox: restReleaseBox(b),
                                                     maxOverlap: RetreatStateMachine.squeezeReleaseMaxOverlap) {
                    returnToNormal(b)
                }
            }
            // 被两侧接触夹住时给刚体阻尼（决策129）：夹住的气球没处可去，两侧接触轮流把整只球推来推去，
            // 表现为「没有可见形变、只有整体抖动」（需求方2026-09-16）。实测窗口以40 mm/s推一只球顶到
            // 屏幕边界后，最大顶点速度由0.5一路涨到3.76 m/s——比驱动速度快了近百倍。
            // 决策118的振动阻尼按设计把刚体分量排除在外，压不住这个；这里只在夹住时补一道。
            if PhysicsWorld.pinchedRigidDamping < 1.0, hasOpposingContacts(b) {
                let k = pow(PhysicsWorld.pinchedRigidDamping, frameDt)
                b.body.dampRigidVelocity(factor: k)
            }
            // 退避后的限速：不限时窗口突然压上来会把气球弹出去，观感是瞬移（实测顶点速度到30.85 m/s）
            if b.retreat.speedLimitRemaining > 0 { limitRetreatSpeed(b) }
        }
        // 出生时装不下的球：查真自交，压穿了才换后方层（编排者2026-09-18 定案）
        applySpawnSelfIntersectionWatch()
        // 单帧位移上限（决策181）：放在退避那一整段之后，`driftOutOfCover`的平移也才算得进去
        clampFrameDisplacement()
        // 窗口接触搬运上限（需求方2026-09-18 第10条）：紧跟在上一道之后，口径互不重叠，见函数顶注
        clampContactTransport(frameDt: frameDt)
        // 兜底（需求方2026-09-16）：已经进入不可恢复状态（面积变负、坐标非有限、面积塌到目标的2%以下）的气球，
        // 直接退避到后方、复位形状与气体分布，让用户感知不到这是个bug。
        for b in balloons where !b.isRemoving && b.body.isUnrecoverable {
            recoverCollapsedBalloon(b)
        }

        // 移除中的气球：AABB离开所有显示器后销毁
        balloons.removeAll { b in
            guard b.isRemoving else { return false }
            if lastObstacles.displays.isEmpty { return true }
            let box = b.body.boundingBox
            return !lastObstacles.displays.contains { rectsIntersect($0.frame, box) }
        }
        // 编号可以被新出生的气球复用，待归还的层级要跟着销毁
        let alive = Set(balloons.map { $0.id })
        layerBeforeGrabPromotion = layerBeforeGrabPromotion.filter { alive.contains($0.key) }
    }

    // MARK: - 接触细节

    private func projectWallRecording(_ wall: HalfPlaneWall, on b: BalloonInstance, dt: Double) {
        let body = b.body
        var touched = false
        for i in 0..<body.vertexCount {
            let d = body.positions[i].dot(wall.normal) - wall.offset
            if d < 0 {
                touched = true
                body.resolveContact(vertex: i, penetration: d, normal: wall.normal, bodyVelocity: wall.velocity,
                                    friction: wall.friction, dt: dt)
                b.contactNormals[i] = ContactNormalSnapshot(vertex: i, normal: SIMD2(Float(wall.normal.x), Float(wall.normal.y)), windowID: nil)
            }
        }
        if touched && !b.frameContacts.contains(where: { $0.windowID == nil && $0.normal == wall.normal }) {
            b.frameContacts.append(WindowContactObservation(normal: wall.normal, windowID: nil))
        }
    }

    /// L3：把整只气球当作包围圆（等效半径）沿法向整体推出，位移当作搬运，接近的法向速度改为接触体速度（非弹性）。
    private func pushOutRigid(_ b: BalloonInstance, normal n: Vector2, penetration d: Double, bodyVelocity: Vector2, dt: Double) {
        if d >= 0 { return }
        let body = b.body
        let shift = n * (-d)
        for i in 0..<body.vertexCount {
            body.shiftPrevious(vertex: i, by: shift)
            let vn = (body.velocities[i] - bodyVelocity).dot(n)
            if vn < 0 { body.shiftPrevious(vertex: i, by: n * (vn * dt)) }
        }
        body.translate(by: shift)
    }

    private func equivalentRadius(_ body: SoftBalloon) -> Double {
        var a = 0.0
        for r in body.regions where !r.isThroat { a += max(r.area, 0) }
        return (a / Double.pi).squareRoot()
    }

    private func projectWallRigid(_ wall: HalfPlaneWall, on b: BalloonInstance, dt: Double) {
        let body = b.body
        let c = body.centroid
        let d = c.dot(wall.normal) - wall.offset - equivalentRadius(body)
        if d < 0 {
            pushOutRigid(b, normal: wall.normal, penetration: d, bodyVelocity: wall.velocity, dt: dt)
            if !b.frameContacts.contains(where: { $0.windowID == nil && $0.normal == wall.normal }) {
                b.frameContacts.append(WindowContactObservation(normal: wall.normal, windowID: nil))
            }
        }
    }

    private func projectWindowsRigid(on b: BalloonInstance, dt: Double) {
        let body = b.body
        for (w, sdf, _) in frameWindows where w.layer == b.layer {
            let c = body.centroid
            let (dist, n) = sdf.evaluate(c)
            let d = dist - equivalentRadius(body)
            if d < 0 {
                pushOutRigid(b, normal: n, penetration: d, bodyVelocity: w.velocity, dt: dt)
                if !b.frameContacts.contains(where: { $0.windowID == w.id }) {
                    b.frameContacts.append(WindowContactObservation(normal: n, windowID: w.id))
                }
            }
        }
    }

    /// 刚出现的窗口把接触修正从0渐进到满的时长（秒，决策173）。设0即退回原行为。
    public static var newWindowRampSeconds = 0.25

    /// 这只气球与这个窗口此刻的接触修正倍率：这一对**刚成为一对**时接近0，`newWindowRampSeconds`之后为1。
    ///
    /// 起点取「窗口首次出现」与「气球出生」的**较晚者**（交接段第十一节）。
    /// 原来只看窗口：`previousFrame != nil` 就直接全额，于是需求方那条复现——窗口早就在、
    /// 新的是气球——接触在第0帧全额施加，正是出生交错的入口（交接段第十节怀疑2：
    /// 人为让斜坡生效后首交错帧 0→2或3、峰交错 9→5）。这是**缓解不是根治**，
    /// 与两段式出生点配合才有意义。已经在场的球不受影响（`simTime - bornAt`早就越过斜坡）。
    private func windowContactRamp(_ w: WindowObstacle, bornAt: Double) -> Double {
        let ramp = PhysicsWorld.newWindowRampSeconds
        guard ramp > 0 else { return 1 }
        // 有`previousFrame`说明这个窗口上一次采样就在，不是刚出现的；这时起点只由气球出生时刻决定
        var start = bornAt
        if w.previousFrame == nil, let first = windowFirstSeen[w.id] { start = Swift.max(start, first) }
        return Swift.min(1, Swift.max(0, (simTime - start) / ramp))
    }

    private func projectWindows(on b: BalloonInstance, dt: Double) {
        let body = b.body
        let mu = settings.windowFriction
        for (w, sdf, movement) in frameWindows where w.layer == b.layer {
            let ramp = windowContactRamp(w, bornAt: b.bornAt)
            var touchedNormal: Vector2? = nil
            let sweep = movement.length > 0.01
            let dir = sweep ? movement * (1.0 / movement.length) : .zero
            for i in 0..<body.vertexCount {
                var p = body.positions[i]
                if firstSubstepOfFrame && sweep, let prev = w.previousFrame {
                    // 采样间扫掠：窗口相对顶点的运动轨迹穿过上一矩形 → 把顶点搬到当前矩形沿运动方向的前沿之外
                    if segmentIntersectsRect(from: p, to: p - movement, rect: prev) {
                        if let tFar = rayExit(from: p, dir: dir, rect: w.frame) {
                            let target = p + dir * (tFar + 1e-4)
                            var v = body.velocities[i]
                            let vn = v.dot(dir)
                            let wn = w.velocity.dot(dir)
                            if wn > vn { v += dir * (wn - vn) }
                            body.teleport(vertex: i, to: target, velocity: v, dt: dt)
                            p = target
                            touchedNormal = dir
                            b.contactNormals[i] = ContactNormalSnapshot(vertex: i, normal: SIMD2(Float(dir.x), Float(dir.y)), windowID: w.id)
                            continue
                        }
                    }
                }
                let (d, n) = sdf.evaluate(p)
                if d < 0 {
                    body.resolveContact(vertex: i, penetration: d * ramp, normal: n, bodyVelocity: w.velocity, friction: mu, dt: dt,
                                        fromWindow: true)
                    if touchedNormal == nil { touchedNormal = n }
                    b.contactNormals[i] = ContactNormalSnapshot(vertex: i, normal: SIMD2(Float(n.x), Float(n.y)), windowID: w.id)
                }
            }
            if let n = touchedNormal, !b.frameContacts.contains(where: { $0.windowID == w.id }) {
                b.frameContacts.append(WindowContactObservation(normal: n, windowID: w.id))
            }
        }
    }

    private func segmentIntersectsRect(from a: Vector2, to b: Vector2, rect: BoardRect) -> Bool {
        segmentRectEntry(from: a, to: b, rect: rect) != nil
    }

    /// 射线p + dir·t离开矩形时的t（射线与矩形相交时）；起点在矩形外且射线穿过时返回远交点。
    private func rayExit(from p: Vector2, dir: Vector2, rect: BoardRect) -> Double? {
        var tNear = -Double.infinity
        var tFar = Double.infinity
        for axis in 0..<2 {
            let s = axis == 0 ? p.x : p.y
            let d = axis == 0 ? dir.x : dir.y
            let lo = axis == 0 ? rect.minX : rect.minY
            let hi = axis == 0 ? rect.maxX : rect.maxY
            if abs(d) < 1e-12 {
                if s < lo || s > hi { return nil }
                continue
            }
            var t1 = (lo - s) / d, t2 = (hi - s) / d
            if t1 > t2 { swap(&t1, &t2) }
            tNear = max(tNear, t1)
            tFar = min(tFar, t2)
            if tNear > tFar { return nil }
        }
        if tFar < 0 { return nil }
        return tFar
    }

    /// 喷流对他球（5.2）：半角15°圆锥，轴向速度v(x) = v_jet·min(1, 6d/x)，对锥内迎风顶点施二次阻力。
    private func applyJet(_ jet: JetState, onto target: SoftBalloon, env: GasEnvironment, options: SolverOptions) {
        let tanHalf = tan(15.0 * Double.pi / 180.0)
        let n = target.vertexCount
        for i in 0..<n {
            let r = target.positions[i] - jet.origin
            let x = r.dot(jet.axis)
            if x <= 1e-6 { continue }
            let lateral = (r - jet.axis * x).length
            if lateral > x * tanHalf { continue }
            let v = jet.speed * min(1.0, 6.0 * jet.orificeDiameter / x)
            // 顶点外法向（相邻两边法向平均）朝向喷流来向才受力
            let prev = target.positions[target.prevVertex[i]], next = target.positions[target.nextVertex[i]]
            let e = next - prev
            let outward = Vector2(x: e.y, y: -e.x).normalized(or: jet.axis)
            if outward.dot(jet.axis) >= 0 { continue }
            let rel = v - target.velocities[i].dot(jet.axis)
            if rel <= 0 { continue }
            let owner = target.edgeOwner[i]
            let depth = owner >= 0 ? target.regions[owner].depth() : 0.05
            let len = 0.5 * (prev.distance(to: target.positions[i]) + target.positions[i].distance(to: next))
            let f = 0.5 * env.density * options.dragCoefficient * rel * rel * (0.5 * len) * depth
            target.externalForces[i] += jet.axis * f
        }
    }

    // MARK: - 快照

    /// 水位可视化（IF提案）：算不算每腔液面并放进快照。默认**关**：渲染侧还没有接，
    /// 开着每帧多付一次逐腔的液面求解与一个四标量振子，关着这条路径一行不跑，既有测试与A到E逐位不变。
    public static var liquidSurfacesEnabled = false

    /// 逐腔液面快照：水平液面由静压同一口径求出，法向与驻波由晃荡近似给出（`SoftBalloon.advanceLiquidSurfaces`）。
    private func liquidSurfaces(of body: SoftBalloon, env: GasEnvironment) -> [LiquidSurfaceSnapshot]? {
        let gMag = env.gravity.length
        if gMag <= 0 { return nil }
        let down = env.gravity * (1.0 / gMag)
        let right = Vector2(x: -down.y, y: down.x)
        var out: [LiquidSurfaceSnapshot] = []
        for (ri, region) in body.regions.enumerated() where !region.isThroat && region.liquidVolume > 0 {
            guard let s = body.liquidSurface(region: region, down: down) else { continue }
            let width = body.liquidSurfaceWidth(region: region, down: down, level: s.level)
            // 参考点：水平液面与腔水平中心的交点
            var cx = 0.0
            for i in region.vertexIDs { cx += body.positions[i].dot(right) }
            cx /= Double(max(region.vertexIDs.count, 1))
            let origin = right * cx + (-down) * s.level
            let t = region.surfaceTilt
            // 法向由重力反向绕θ旋转
            let up = -down
            let normal = Vector2(x: up.x * cos(t) - up.y * sin(t), y: up.x * sin(t) + up.y * cos(t))
            let vol = region.volume()
            out.append(LiquidSurfaceSnapshot(
                region: ri,
                origin: SIMD2(Float(origin.x), Float(origin.y)),
                normal: SIMD2(Float(normal.x), Float(normal.y)),
                waveAmplitude: Float(region.surfaceWave),
                waveLength: Float(max(width, 1e-3)),
                fillFraction: Float(vol > 0 ? min(region.liquidVolume / vol, 1.0) : 0)))
        }
        return out.isEmpty ? nil : out
    }

    private func makeSnapshot() -> WorldSnapshot {
        let env = environment.environment
        let opts = currentOptions()
        var out: [BalloonSnapshot] = []
        out.reserveCapacity(balloons.count)
        for b in balloons {
            let body = b.body
            let lams = body.lambdaPerVertex()
            let nz = body.nozzle
            var nozzleSnap = NozzleSnapshot(base: .zero, axis: SIMD2(0, -1), isTied: body.isTied, lipWidth: 0)
            if let nz {
                let knotMid = (body.positions[nz.knotA] + body.positions[nz.knotB]) * 0.5
                let lipMid = (body.positions[nz.lipA] + body.positions[nz.lipB]) * 0.5
                let axis = (lipMid - knotMid).normalized(or: Vector2(x: 0, y: -1))
                nozzleSnap = NozzleSnapshot(base: SIMD2(Float(knotMid.x), Float(knotMid.y)),
                                            axis: SIMD2(Float(axis.x), Float(axis.y)), isTied: body.isTied,
                                            lipWidth: Float(body.positions[nz.lipA].distance(to: body.positions[nz.lipB])))
            }
            let pressure = b.gas.chamberPressures[b.gas.nozzleChamber]
            let c = body.centroid
            var snapshot = BalloonSnapshot(
                id: b.id, shape: b.shape, color: b.color, layer: b.layer,
                vertices: body.positions.map { SIMD2(Float($0.x), Float($0.y)) },
                loopSizes: body.loopRanges.map { $0.count },
                lambdaPerVertex: lams.map { Float($0) },
                regionShape: body.regions.map { Float($0.shapeParameter(law: law)) },
                nozzle: nozzleSnap,
                contactNormals: b.contactNormals.keys.sorted().map { b.contactNormals[$0]! },
                isSelected: b.isSelected,
                isGrabbed: grab?.balloonID == b.id || drag?.id == b.id,
                isPinned: pins[b.id] != nil,
                isAutoInflating: b.gas.autoInflateEnabled,
                pressureDeltaPa: pressure,
                totalMoles: b.gas.totalMoles,
                fillRatio: b.gas.standardMoles > 0 ? b.gas.totalMoles / b.gas.standardMoles : 0,
                dominantSpecies: b.gas.dominantSpecies,
                centroid: SIMD2(Float(c.x), Float(c.y)), decor: b.decor,
                retreatDisabled: b.retreatDisabled,
                neckSoftnessOverride: b.neckSoftnessOverride,
                neckSoftnessDefault: b.neckSoftnessDefault,
                sizeScale: b.sizeScale,
                sizeMultiplier: b.sizeMultiplier)
            snapshot.layerIsExplicit = b.layerIsExplicit
            if PhysicsWorld.liquidSurfacesEnabled, b.gas.totalLiquidVolume > 0 {
                snapshot.liquidSurfaces = liquidSurfaces(of: body, env: env)
            }
            out.append(snapshot)
        }
        var conns: [ConnectionSnapshot] = []
        for band in rubberBands {
            guard let a = instance(band.balloonA) else { continue }
            let pa = SoftAnchor.knotMidpoint(balloon: a.body).position(in: a.body)
            switch band.endpoint {
            case let .balloon(idB):
                guard let bb = instance(idB) else { continue }
                let pb = SoftAnchor.knotMidpoint(balloon: bb.body).position(in: bb.body)
                conns.append(ConnectionSnapshot(kind: .rubberBandBalloon, balloonA: band.balloonA, balloonB: idB, windowID: nil,
                                                endpointA: SIMD2(Float(pa.x), Float(pa.y)), endpointB: SIMD2(Float(pb.x), Float(pb.y)),
                                                isActive: true, points: ropePoints(band), id: band.id))
            case let .window(wid, offset):
                let w = lastObstacles.windows.first { $0.id == wid }
                let pb = w.flatMap { windowBandPoint(band, frame: $0.frame, offset: offset) } ?? pa
                conns.append(ConnectionSnapshot(kind: .rubberBandWindow, balloonA: band.balloonA, balloonB: nil, windowID: wid,
                                                endpointA: SIMD2(Float(pa.x), Float(pa.y)), endpointB: SIMD2(Float(pb.x), Float(pb.y)),
                                                isActive: w != nil, points: w != nil ? ropePoints(band) : [],
                                                windowEdgeAnchor: band.windowEdgeAnchor, id: band.id))
            }
        }
        let byID: [BalloonID: SoftBalloon] = Dictionary(uniqueKeysWithValues: balloons.map { ($0.id, $0.body) })
        let nodes = sharedNodes.map { node -> SharedNozzleNodeSnapshot in
            let p = node.position(balloons: byID)
            return SharedNozzleNodeSnapshot(members: node.members, position: SIMD2(Float(p.x), Float(p.y)))
        }
        _ = env; _ = opts
        // 还被用着的内容物（IF-5）：设置页据此禁用「删除」，避免核心里出现悬空的气体标识
        var inUse: [GasSpecies] = []
        var seenSpecies = Set<String>()
        for b in balloons {
            for s in b.gas.speciesInUse where seenSpecies.insert(s.rawValue).inserted { inUse.append(s) }
        }
        var world = WorldSnapshot(tick: tick, simTime: simTime, balloons: out, connections: conns, sharedNozzleNodes: nodes,
                                  isPaused: isPaused, effectiveTimeScale: isPaused ? 0 : settings.effectiveTimeScale,
                                  stepDuration: lastStepDuration,
                                  frameDisplacementClampCount: frameDisplacementClampCount,
                                  gasSpeciesInUse: inUse)
        world.retreatDiagnostics = makeRetreatDiagnostics()
        return world
    }

    /// 逐只气球的退避诊断（`balloonctl retreat`，需求方2026-09-18）。
    ///
    /// **每条返回判据的量都从产品路径同一批函数取**，不另算一份：诊断与真实判定一分岔，
    /// 这种缺陷就再也抓不到了（这一轮排查里被自己写的另一份算式误导过一次）。
    /// 代价：普通层且没退避的球只做两次矩形求和（O(窗口数)），面积亏空与最坏挤压量直接读
    /// 帧首`applyCrowdingRetreat`存下的那一份；退避中的球才现算那两个 O(顶点数) 的量，
    /// 而退避中的球通常是个位数。
    private func makeRetreatDiagnostics() -> [RetreatDiagnostic] {
        guard !balloons.isEmpty else { return [] }
        let crowding = windowLayerCrowding()
        let coverReleaseLine = RetreatStateMachine.coverageReleaseThreshold(
            threshold: settings.retreatCoverageThreshold, hysteresis: settings.retreatCoverageHysteresis)
        var out: [RetreatDiagnostic] = []
        out.reserveCapacity(balloons.count)
        for b in balloons {
            let zone = b.body.boundingBox.expanded(by: RetreatStateMachine.safetyMargin)
            let zoneArea = Swift.max(zone.width * zone.height, 1e-12)
            var allOverlap = 0.0
            var blockerOverlap = 0.0
            var tracked: [Int] = []
            for w in lastObstacles.windows where w.layer == .normal {
                let x0 = Swift.max(w.frame.minX, zone.minX), x1 = Swift.min(w.frame.maxX, zone.maxX)
                let y0 = Swift.max(w.frame.minY, zone.minY), y1 = Swift.min(w.frame.maxY, zone.maxY)
                let isBlocker = b.retreat.blockerIDs.contains(w.id)
                if isBlocker { tracked.append(w.id) }
                guard x1 > x0, y1 > y0 else { continue }
                let area = (x1 - x0) * (y1 - y0)
                allOverlap += area
                if isBlocker { blockerOverlap += area }
            }
            allOverlap /= zoneArea
            blockerOverlap /= zoneArea
            let coverage = windowCoverage(of: b).coverage
            let retreatedOrOffLayer = b.retreat.isRetreated || b.layer != .normal
            let deficit = retreatedOrOffLayer ? b.body.standardAreaDeficit() : b.frameAreaDeficit
            let squeeze = retreatedOrOffLayer ? b.body.worstSqueezeFraction() : b.frameWorstSqueeze
            var reason = "无"
            var released = false
            if b.retreat.isRetreated {
                if b.retreat.isCrowded {
                    reason = "拥挤"; released = crowding <= 1.0
                } else if b.retreat.isCovered {
                    reason = "遮盖"; released = coverage < coverReleaseLine
                } else if b.retreat.isCrushed {
                    reason = "压扁"; released = allOverlap <= PhysicsWorld.crushReleaseMaxOverlap
                } else if b.retreat.isSpawnedBehind {
                    reason = "后层出生或存档恢复"; released = allOverlap <= PhysicsWorld.crushReleaseMaxOverlap
                } else {
                    reason = "挤压"; released = blockerOverlap <= RetreatStateMachine.squeezeReleaseMaxOverlap
                }
            }
            let pinned = pins[b.id] != nil
            var verdict: String
            if b.layer == .normal {
                verdict = "普通层，正常"
            } else if pinned {
                verdict = "贴住中：层级由贴住决定，不参与退避归还"
            } else if b.layerIsExplicit {
                verdict = "用户显式摆的层级：按设计永不自动归还（右键菜单选「跟随普通窗口」即可放开）"
            } else if !b.retreat.isRetreated {
                verdict = "**异常**：在非普通层却没有任何退避状态，四条返回判据都不会跑，它永远回不来"
            } else if released {
                verdict = "返回判据已成立，下一帧应当回普通层；仍停在这里就是缺陷"
            } else {
                verdict = "窗口还压着，按设计继续留在后层"
            }
            out.append(RetreatDiagnostic(
                id: b.id, shape: b.shape, layer: b.layer, layerIsExplicit: b.layerIsExplicit,
                isPinned: pinned, isRetreated: b.retreat.isRetreated, reason: reason,
                enteredTick: b.retreatEnteredTick, retreatedSeconds: b.retreat.retreatedDuration,
                blockerIDs: b.retreat.blockerIDs.sorted(), blockersStillTracked: tracked.sorted(),
                coverage: coverage, coverageReleaseBelow: coverReleaseLine,
                allWindowOverlap: allOverlap, allWindowOverlapLimit: PhysicsWorld.crushReleaseMaxOverlap,
                blockerOverlap: blockerOverlap, blockerOverlapLimit: RetreatStateMachine.squeezeReleaseMaxOverlap,
                crowding: crowding, crowdingReleaseBelow: 1.0,
                areaDeficit: deficit, worstSqueeze: squeeze,
                speedLimitRemaining: b.retreat.speedLimitRemaining,
                normalLayerEntryRemaining: b.normalLayerEntryRemaining,
                releaseSatisfied: released, verdict: verdict))
        }
        return out
    }

    // MARK: - 诊断入口（公开只读；基准工具与调试用，不改变状态）

    /// 只读访问某只气球的软体（诊断与基准；渲染与UI应只用快照）。
    public func debugBody(of id: BalloonID) -> SoftBalloon? { instance(id)?.body }
    /// 诊断：本帧的接触观测数与是否「被夹住」。
    func debugContactInfo(of id: BalloonID) -> (count: Int, pinched: Bool) {
        guard let b = instance(id) else { return (0, false) }
        return (b.frameContacts.count, hasOpposingContacts(b))
    }
    /// 诊断：本帧**与窗口**的接触观测数（`windowID != nil`）。屏幕边墙与气球间接触不算——
    /// `clampContactTransport`的作用域正是按这个口径划的，测试要能拿到同一个数才能对得上账。
    func debugWindowContactCount(of id: BalloonID) -> Int {
        guard let b = instance(id) else { return 0 }
        return b.frameContacts.filter { $0.windowID != nil }.count
    }
    /// 诊断：某球的退避成因（"挤压"/"遮盖"/"拥挤"/"压扁"/"无"）。
    /// 「压扁」要单列：它与「挤压」的成立条件、驻留期与返回判据三样全都不同，
    /// 混成一类的话诊断输出里分不出是哪一条在触发（排查这一轮缺陷时就被它误导过）。
    func debugRetreatReason(of id: BalloonID) -> String {
        guard let b = instance(id), b.retreat.isRetreated else { return "无" }
        if b.retreat.isCrowded { return "拥挤" }
        if b.retreat.isCovered { return "遮盖" }
        if b.retreat.isCrushed { return "压扁" }
        return "挤压"
    }
    /// 诊断：本帧的接触候选数（用于判断抖动是不是接触引起的）。
    var debugCandidateCount: Int { frameCandidates.count }
    /// 诊断：本帧的接触候选明细。
    var debugCandidates: [ContactCandidate] { frameCandidates }

    // MARK: - 测试与诊断入口（internal）

    public var balloonCount: Int { balloons.count }
    var registeredMeshShapes: [BalloonShape] { meshes.keys.sorted { $0.rawValue < $1.rawValue } }
    func body(of id: BalloonID) -> SoftBalloon? { instance(id)?.body }
    func gasNetwork(of id: BalloonID) -> GasNetwork? { instance(id)?.gas }
    func layer(of id: BalloonID) -> BalloonLayer? { instance(id)?.layer }
    func retreatState(of id: BalloonID) -> RetreatStateMachine? { instance(id)?.retreat }
    /// 「出生时装不下」的自交观察窗口还剩几帧（0＝已经判过或从来没挂过）。
    func spawnFitWatchFrames(of id: BalloonID) -> Int { instance(id)?.spawnFitWatchFramesRemaining ?? 0 }
    var allIDs: [BalloonID] { balloons.map { $0.id } }
    var sharedNodeCount: Int { sharedNodes.count }
    var rubberBandCount: Int { rubberBands.count }
    /// 测试：直接给某只气球设统一速度。
    func setVelocity(of id: BalloonID, _ v: Vector2) { instance(id)?.body.setUniformVelocity(v) }
    /// 测试：直接平移某只气球。
    func translate(id: BalloonID, by d: Vector2) { instance(id)?.body.translate(by: d) }
}
