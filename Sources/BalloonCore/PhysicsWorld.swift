import Foundation
import Synchronization

/// One static-wall contact of a substep's first wall pass (`PhysicsWorld.substepStaticFriction`).
struct HeldWallContact {
    let vertex: Int
    let normal: Vector2
    let offset: Double
    let friction: Double
    /// Penetration the first pass resolved, m.
    let depth: Double
    /// Tangential friction correction applied so far this substep, m (signed along the wall tangent).
    var used: Double
}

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
    /// 逐球颈部柔软度覆盖值；nil采用出生默认值。选定局部材料路径经力学owner准入后应用，
    /// 其它路径可仅保留元数据；该字段本身不代表UI、参数范围或完整生命周期已验收。
    var neckSoftnessOverride: Double?
    var neckSoftnessDefault: Double = 50
    var sizeScale: Double = 1
    var sizeMultiplier: Double = 1
    var isSelected = false
    var isRemoving = false
    var removalVelocity: Vector2? = nil
    /// Rigid exit translation of a removed balloon. Its body keeps the last accepted
    /// outline (no ledger move that could refuse and make it vanish on screen); frames
    /// publish the outline shifted by this until it is off every display.
    var exitOffset = Vector2(x: 0, y: 0)
    /// The outline frames publish: the body's, shifted by the exit translation while leaving.
    var publishedPositions: [Vector2] {
        exitOffset.lengthSquared == 0 ? body.positions : body.positions.map { $0 + exitOffset }
    }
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
    /// `PhysicsWorld.retreatReturnExtrusion`: its speed bound held a window correction back in the last stepped frame
    /// while the balloon ended that frame in the normal layer (`recordFrameEndLayer`). The next `beginFrame` keeps the
    /// normal-layer entry from running out while this holds, whatever that frame's length.
    var returnExtrusionHeldBack = false
    /// `PhysicsWorld.retreatLayerEntryBound` only (stays 0 while the option is off): seconds left of this body's entry into
    /// a front/behind layer (any cause: retreat, `setLayer`, pin, grab restore), armed to `retreatSpeedLimitSeconds`
    /// whenever its layer differs from `lastFrameEndLayer`, cleared on the normal layer.
    var layerEntryBoundRemaining: Double = 0
    /// 「出生时留白装不下」的观察窗口还剩几帧（编排者2026-09-18 定案）。
    /// 大于0表示这只球出生时哪一维都塞不进留白，接下来每帧末查一次真自交；
    /// 查出来就换到后方层，查不出来就当它扛得住、留在普通层被压扁。归零即不再查。
    var spawnFitWatchFramesRemaining: Int = 0
    /// 出生时刻（世界时间，s）。窗口接触斜坡的起点要取「窗口首次出现」与它的较晚者：
    /// 决策173 的斜坡只认**新出现的窗口**，而需求方那条复现里窗口早就在、新的是气球，
    /// 于是接触在第0帧全额施加（交接段第十节怀疑2，人为让斜坡生效后首交错帧 0→2或3）。
    let bornAt: Double
    /// This substep's static-wall contacts of the first wall pass (`PhysicsWorld.substepStaticFriction`): the
    /// vertex, the wall, the penetration it resolved and the tangential friction correction applied so far.
    var heldWallContacts: [HeldWallContact] = []
    /// Per-balloon idle sleep (Q65/R22, see `PhysicsWorld.prepareIdleSleep`): while true the balloon
    /// is left out of the frame's integration and keeps its exact state; frames still publish it.
    var isSleeping = false
    /// Simulated seconds this balloon's proximity group has been still (sleep entry at stillSeconds).
    var sleepQuietSeconds = 0.0
    /// Outline at the end of the last stepped frame, and where the current still stretch began.
    var sleepLastPose: [Vector2] = []
    var sleepQuietAnchor: [Vector2] = []
    /// Largest vertex displacement over the last stepped frame (m); infinity when unknown.
    var sleepLastDisplacement = Double.infinity
    var sleepLastMoles = -1.0
    /// Layer when it fell asleep; any later change (retreat, command, recovery) wakes it.
    var sleepLayer: BalloonLayer = .normal

    init(id: BalloonID, shape: BalloonShape, color: BalloonColor, body: SoftBalloon, gas: GasNetwork,
         bornAt: Double = 0) {
        self.id = id
        self.shape = shape
        self.color = color
        self.body = body
        self.gas = gas
        self.bornAt = bornAt
    }
    // BEGIN transactional capture (generated by wf5/core/gen.py; Workflow 5 rollback, see eval-txn/README.md)
    /// Copies every stored member; the returned function assigns them back into THIS object.
    func transactionalCapture() -> () -> Void {
        let tx_shape=shape;let tx_color=color;let tx_decor=decor;let tx_layer=layer;let tx_layerIsExplicit=layerIsExplicit;let tx_body=body
        let tx_gas=gas;let tx_retreat=retreat;let tx_retreatEnteredTick=retreatEnteredTick;let tx_frameAreaDeficit=frameAreaDeficit;let tx_frameWorstSqueeze=frameWorstSqueeze;let tx_retreatDisabled=retreatDisabled
        let tx_neckSoftnessOverride=neckSoftnessOverride;let tx_neckSoftnessDefault=neckSoftnessDefault;let tx_sizeScale=sizeScale;let tx_sizeMultiplier=sizeMultiplier;let tx_isSelected=isSelected;let tx_isRemoving=isRemoving
        let tx_removalVelocity=removalVelocity;let tx_exitOffset=exitOffset;let tx_autoUntieArmed=autoUntieArmed;let tx_frameContacts=frameContacts;let tx_contactNormals=contactNormals;let tx_frameStartCentroid=frameStartCentroid;let tx_lastFrameEndLayer=lastFrameEndLayer
        let tx_normalLayerEntryRemaining=normalLayerEntryRemaining;let tx_spawnFitWatchFramesRemaining=spawnFitWatchFramesRemaining
        // hand-added (idle sleep; not in gen.py's list)
        let tx_isSleeping=isSleeping;let tx_sleepQuietSeconds=sleepQuietSeconds;let tx_sleepLastPose=sleepLastPose;let tx_sleepQuietAnchor=sleepQuietAnchor
        let tx_sleepLastDisplacement=sleepLastDisplacement;let tx_sleepLastMoles=sleepLastMoles;let tx_sleepLayer=sleepLayer
        let tx_returnExtrusionHeldBack=returnExtrusionHeldBack   // hand-added (return extrusion entry carry)
        // hand-added (`PhysicsWorld.retreatLayerEntryBound`; not in gen.py's list)
        let tx_layerEntryBoundRemaining=layerEntryBoundRemaining
        let tx_body_c=body.transactionalCapture()
        let tx_gas_c=gas.transactionalCapture()
        func transactionalRestore() {
            shape=tx_shape;color=tx_color;decor=tx_decor;layer=tx_layer;layerIsExplicit=tx_layerIsExplicit;body=tx_body
            gas=tx_gas;retreat=tx_retreat;retreatEnteredTick=tx_retreatEnteredTick;frameAreaDeficit=tx_frameAreaDeficit;frameWorstSqueeze=tx_frameWorstSqueeze;retreatDisabled=tx_retreatDisabled
            neckSoftnessOverride=tx_neckSoftnessOverride;neckSoftnessDefault=tx_neckSoftnessDefault;sizeScale=tx_sizeScale;sizeMultiplier=tx_sizeMultiplier;isSelected=tx_isSelected;isRemoving=tx_isRemoving
            removalVelocity=tx_removalVelocity;exitOffset=tx_exitOffset;autoUntieArmed=tx_autoUntieArmed;frameContacts=tx_frameContacts;contactNormals=tx_contactNormals;frameStartCentroid=tx_frameStartCentroid;lastFrameEndLayer=tx_lastFrameEndLayer
            normalLayerEntryRemaining=tx_normalLayerEntryRemaining;spawnFitWatchFramesRemaining=tx_spawnFitWatchFramesRemaining
            isSleeping=tx_isSleeping;sleepQuietSeconds=tx_sleepQuietSeconds;sleepLastPose=tx_sleepLastPose;sleepQuietAnchor=tx_sleepQuietAnchor
            sleepLastDisplacement=tx_sleepLastDisplacement;sleepLastMoles=tx_sleepLastMoles;sleepLayer=tx_sleepLayer
            returnExtrusionHeldBack=tx_returnExtrusionHeldBack
            layerEntryBoundRemaining=tx_layerEntryBoundRemaining
            tx_body_c()
            tx_gas_c()
        }
        return transactionalRestore
    }
    // END transactional capture
}

/// 软体气球世界（开发指引10.1契约）。除`step`外没有任何会改变世界状态的公开方法。
///
/// 每个tick：应用设置（环境类字段过渡）→ 处理命令 → 把Δ = 时间速度×真实经过秒数切成≤1/240 s的子步（上限32）→
/// 每子步固定顺序：气体网络 → 外力与预测 → 接触（边界、窗口、气球间）→ 腔面积 → 逐边 → 形状匹配 → 附着 → 速度回算 →
/// 帧末退避状态机与快照。所有随机来自注入的`RandomSource`。
/// World-only construction receipt. It never certifies physical motion.
struct SelectedEmptyFreeContext {
    let body: ObjectIdentifier
    let incarnation: UUID
    let frame: UInt64
    let generation: UInt64
    let revalidate: ([Vector2], [Vector2]) -> Bool
    fileprivate init(body: SoftBalloon, frame: UInt64,
                     revalidate: @escaping ([Vector2], [Vector2]) -> Bool) {
        self.body = ObjectIdentifier(body); incarnation = body.provenanceIncarnation
        self.frame = frame; generation = body.provenanceCommittedGeneration
        self.revalidate = revalidate
    }
}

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
    /// Upper bound on late peer/environment closure passes per substep; each
    /// pass runs only while some point is still inside its peer. 8 (was 4): one pass moves a
    /// vertex at most `ContactSolver.maxCorrection` (10 mm), and a pair pressed in a corridor
    /// (side press 0.55-0.6) can start the closure 50-60 mm deep. Passes beyond the 4th ran
    /// only there; measured cost unchanged (10-20 balloon scenes, 10-balloon drag).
    public static var latePeerClosurePasses = 8
    /// Centre used by the deep-pair rule (detection, whole-body separation direction and the
    /// sleep reach that mirrors it): 0 the vertex mean (default), 1 the outline's area centroid.
    /// The vertex mean follows how densely the outline is sampled: on the NC7 Round it sits about
    /// 106 mm below the area centroid, by the knot, so whether a pressed pair counted as deep
    /// depended on where the knots pointed (Round+Donut side press 0.6, hold: vertex means
    /// 0.207 m apart with current masses, deep; 0.342 m with gasmass=5, not deep; area centroids
    /// 0.211-0.213 m in both, threshold 0.241-0.247). 1 is not the default: the rule compares
    /// centres with equal-area radii, a round-body test, and on the area centroid a Heart
    /// resting on a Treble sits exactly at the threshold (0.258 m), so the whole-body push
    /// cycles and that pile never sleeps (drag10 layout 4, 160 mm/s after 60 s). The side
    /// press no longer depends on this rule (late peer closure, `ContactSolver`
    /// `closureCancelsApproach`/`seamSeparationAreaCentroid`).
    public static var deepPairCentre = 0
    /// The deep-pair whole-body separation is inelastic (default off): the part of a pair's
    /// push that undoes the pair's approach along the push in this substep (each body's
    /// mass-weighted motion so far) is not transported into the history, so the reconstructed
    /// velocity loses that approach, as the contact rows and the late peer closure
    /// (`ContactSolver.closureCancelsApproach`) do; only the rest is transport. Off: the whole
    /// push is transport. A balloon a deep pair holds up then never loses its fall: it keeps the
    /// terminal speed of gravity against the velocity retention (about 0.25 m/s), the push lifts
    /// it back by the same millimetre every substep, and the prediction drives its knot and
    /// contact corners into the neighbours each substep (20-balloon piles: 0.2-0.5 mm per frame
    /// left, the pile never sleeps). 1: every push; 2: only a push that closes the pair's whole
    /// remaining gap (at most `deepOverlapStep`: a resting support); a deeper overlap, such as a
    /// window driving one balloon into another, stays pure transport (mode 1 there made side
    /// press frames jump: Heart 0.6 max per-frame centroid jump 18.5 -> 27.7 mm). 0: off.
    public static var deepPairCancelsApproach = 0

    static func deepPairCentrePoint(of body: SoftBalloon) -> Vector2 {
        deepPairCentre == 0 ? body.solverCentroid : areaCentroid(of: body)
    }
    /// The deep-pair rule needs the outlines to overlap (default off): outside an L3 layer a pair
    /// whose centres are within the deep-overlap reach is deep only while a vertex of one lies
    /// inside the other's outer loop. The rule exists for overlaps deeper than the per-vertex
    /// contact can undo (crowded births, a window driving one balloon into another); the centre
    /// distance only stands in for that depth and is a round-body test. Non-round bodies that
    /// merely touch reach it: in a resting 10-balloon pile (drag10 layouts 3 and 5) every pair the
    /// rule held had no vertex inside the other outline (vertex means 0.259-0.266 m apart at
    /// thresholds 0.259-0.272 m; area centroids 0.265-0.354 m), and its whole-body push (0.15-2 mm
    /// per substep, pure transport) kept the supported balloon's fall velocity alive (Round
    /// 0.2 m/s, Treble 0.05 m/s hidden, 18-36 mm/s visible): the pile never slept. Contour
    /// contact already holds touching outlines apart. L3 layers keep the disc rule (there it is the
    /// whole ball-ball contact). 1: always; 2: except where a window touched either body in the
    /// last frame (a window driving one balloon into another keeps the centre rule, as before).
    /// 0: off. Probe knob `deepover`.
    public static var deepPairNeedsOverlap = 0
    /// L3 balloon-balloon disc centre (default 0): in an L3 layer the deep-pair rule is the whole
    /// ball-ball contact (ratio 1: two discs of the equal-area radii). 0 centres those discs where
    /// the deep-pair rule does (`deepPairCentre`), 1 on the area centroid, as the L3 wall/window
    /// disc (`l3DiscCentre`). Probe knob `l3pair`.
    public static var l3PairDiscCentre = 0
    /// L3 wall/window contact by the deepest outline vertex (default off): the body is still
    /// pushed out as a whole (`pushOutRigid`), but by how far its deepest outline vertex is past
    /// the wall or into the window, along that vertex's normal, instead of by the equal-area disc
    /// around `l3DiscCentre`. The disc reaches past the outline where the body is not round (the
    /// Heart's lobes 28 mm under the disc's top) and falls short where it sticks out (ears, knot).
    /// Probe knob `l3deep`.
    public static var l3WallByDeepestVertex = false
    /// Diagnostics (default nil): every deep pair of the substep's whole-body separation, with the
    /// centre distance, the target distance (ratio x radii sum), the pair's push (m, 0 when the
    /// pair is held only by the exit band) and, per body, how many of its vertices lie inside the
    /// other's outer loop. Reading only.
    public static var diagnosticDeepPairHook: ((_ a: SoftBalloon, _ b: SoftBalloon, _ distance: Double, _ target: Double,
                                                _ step: Double, _ insideA: Int, _ insideB: Int) -> Void)?
    /// Number of `a`'s vertices inside `b`'s outer loop (diagnostics).
    static func diagnosticVerticesInside(_ a: SoftBalloon, _ b: SoftBalloon) -> Int {
        let host = b.solverPositions, next = b.nextVertex
        let outer = b.loopRanges.first.map { $0.start..<($0.start + $0.count) } ?? 0..<host.count
        var count = 0
        for p in a.solverPositions {
            var inside = false
            for e in outer {
                let q0 = host[e], q1 = host[next[e]]
                if (q0.y > p.y) != (q1.y > p.y), p.x < (q1.x - q0.x) * (p.y - q0.y) / (q1.y - q0.y) + q0.x { inside.toggle() }
            }
            if inside { count += 1 }
        }
        return count
    }
    /// Outward acceleration of a removed balloon when gravity is off (m/s²).
    static let retirementDriftAcceleration = 1.5

    /// The member pairs (i < j) where some vertex of one lies inside the other's
    /// outer loop, among pairs where at least one body is `supported`. Each
    /// body's box is computed once and a sweep along x visits only box-overlapping
    /// pairs, so a large resting pile costs O(N log N) plus its touching pairs,
    /// not O(N²) box scans.
    static func peerVertexInsidePairs(_ bodies: [SoftBalloon], among members: [Int], supported: [Bool]) -> [(Int, Int)] {
        var pairs: [(Int, Int)] = []
        if members.count < 2 { return pairs }
        let boxes = members.map { bodies[$0].solverBoundingBox }
        let order = members.indices.sorted { boxes[$0].minX < boxes[$1].minX }
        for k in order.indices {
            let a = order[k], boxA = boxes[a]
            for b in order[(k + 1)...] {
                let boxB = boxes[b]
                if boxB.minX > boxA.maxX { break }
                if boxB.maxY < boxA.minY || boxB.minY > boxA.maxY { continue }
                let i = members[a], j = members[b]
                if !(supported[i] || supported[j]) { continue }
                if vertexInside(bodies[i], boxA, peer: bodies[j], boxB) || vertexInside(bodies[j], boxB, peer: bodies[i], boxA) {
                    pairs.append((min(i, j), max(i, j)))
                }
            }
        }
        return pairs
    }

    /// Whether any vertex of `a` lies inside `b`'s outer loop (holes count as
    /// solid: another balloon can only reach one by tunnelling through the
    /// material). Only `a`'s vertices inside `b`'s box are tested, so only `b`'s
    /// edges that reach the boxes' common y range and the right of its left side
    /// can toggle their +x rays; the others are skipped (same parity).
    static func vertexInside(_ a: SoftBalloon, _ boxA: BoardRect, peer b: SoftBalloon, _ box: BoardRect) -> Bool {
        let host = b.solverPositions, next = b.nextVertex
        let outer = b.loopRanges.first.map { $0.start..<($0.start + $0.count) } ?? 0..<host.count
        let loY = max(boxA.minY, box.minY), hiY = min(boxA.maxY, box.maxY)
        let loX = max(boxA.minX, box.minX) - 1e-9
        var edges: [Int] = []
        edges.reserveCapacity(outer.count)
        for e in outer {
            let q0 = host[e], q1 = host[next[e]]
            if max(q0.y, q1.y) < loY || min(q0.y, q1.y) > hiY || max(q0.x, q1.x) < loX { continue }
            edges.append(e)
        }
        if edges.isEmpty { return false }
        for p in a.solverPositions where p.x >= box.minX && p.x <= box.maxX && p.y >= box.minY && p.y <= box.maxY {
            var inside = false
            for e in edges {
                let q0 = host[e], q1 = host[next[e]]
                if (q0.y > p.y) != (q1.y > p.y), p.x < (q1.x - q0.x) * (p.y - q0.y) / (q1.y - q0.y) + q0.x { inside.toggle() }
            }
            if inside { return true }
        }
        return false
    }
    /// 深度重叠整体分离的单子步最大位移（每对），m，与每只气球每子步的总位移上限。
    public static let deepOverlapStep = 0.002
    public static let deepOverlapTotalStep = 0.004
    /// A pair that was deep last frame stays deep until its centroid distance exceeds the entry
    /// distance by this much. Without it a loaded resting pile whose equilibrium lies just inside
    /// the entry distance alternates every frame (deep: transported 2 mm apart; next frame not deep:
    /// the load pushes it back), a period-2 jitter of about 1 mm that never comes to rest. The
    /// separation target is unchanged, so inside the band nothing moves unless the pair sinks
    /// back below the entry distance during the frame. Default 2 transport steps.
    public static var deepOverlapExitBand = 0.004
    /// L3自动降级（技术架构7.2）：某层气球标准面积之和超过允许区域面积的该比例时，该层气球间碰撞退化为整体分离（包围圆），
    /// 因为顶点对胶囊接触与零柔度面积约束在无处可去时互相拉扯会撕开膜面；200只密排（5.7倍超容量）必然进入此档。
    public static let l3FillFraction = 0.7
    /// Tests only: this world's L3 fill fraction instead of `l3FillFraction` (a single balloon in L3,
    /// `L3RigidPushCapTests`), per world so it reaches no other test's world; nil (always, in the product) uses it.
    var l3FillFractionForTesting: Double? = nil

    public private(set) var settings: PhysicsSettings
    private var environment: EnvironmentTransition
    private var rng: RandomSource
    /// 球皮拉伸性质造出来的律（决策159）。改动**只对之后出生的气球生效**：
    /// `SoftBalloon`与`GasNetwork`都把它存成`let`，已有气球要重置才会采用新性质。
    private var law = LatexLaw.calibrated
    private var balloons: [BalloonInstance] = []
    private var sharedWetReferenceBirths=false

    private var nextID: BalloonID = 1
    private var tick = 0
    private var simTime = 0.0
    private var isPaused = false { didSet { if isPaused { pressureForce.end() } } }
    // The host's current load is transient. A saved world does not own it.
    package var hostIsOverloaded = false
    private var nextGas: GasSpecies = .air
    private var grabSpinReference: [Vector2]?
    /// Hand-orientation grip state of the grab hold and of the whole-body move hold; reset
    /// whenever their reference pose is captured anew (`applyHandOrientation`).
    private var grabSpinGrip = HandOrientationGrip()
    private var dragSpinGrip = HandOrientationGrip()
    private var grab: PointAttachment? {
        didSet { if grab == nil { pressureForce.end(); grabSpinReference = nil } }
    }
    // Isolated optional future input consumer. Default OFF; owner queue only.
    package private(set) var diagnosticPressureGrabGain = 1.0
    package var pressureGrabDidApply: ((Int, BalloonID, PressureForceLease?) -> Void)?
    private var pressureForce = PressureForceConsumer<BalloonID>()
    package private(set) var pressureDepthLastRefusal: String?
    private var pressureDepthEnabled = false
    private var pendingPressureDepth: (lease: PressureForceLease, target: BalloonID,
        field: PressureDepthVolumeField, sampledAt: Double)?
    private var appliedPressureDepth: (lease: PressureForceLease, target: BalloonID,
        field: PressureDepthVolumeField, sampledAt: Double)?
    @discardableResult
    package func configurePressureDepth(enabled: Bool, maxSampleAge: Double,
                                preservingLease: PressureForceLease? = nil) -> Bool {
        let sameModeLease = pressureDepthEnabled ? preservingLease : nil
        guard pressureForce.configure(enabled: enabled, maxSampleAge: maxSampleAge,
                                      maximumMultiplier: 1, preservingLease: sameModeLease) else { return false }
        let retained = sameModeLease.map { pressureForce.isCurrentLease($0) } ?? false
        pressureDepthEnabled = enabled
        if !retained { pendingPressureDepth = nil } // applied marker clears on the next physical step
        return true
    }
    // The consumed gesture target, not a newly sampled global mouse location.
    package func pressureDepthGrabPoint(_ lease: PressureForceLease, target: BalloonID) -> SIMD2<Double>? {
        guard pressureDepthEnabled, !isPaused, let current = grab,
              current.balloonID == target, pressureForce.currentLease(for: target) == lease else { return nil }
        // Command holds the body frame independently of the clicked material.
        // Depth coexists at that consumed material patch, never at the body anchor.
        if let state = surfaceForce, state.balloonID == target,
           let body = instance(target)?.body, !state.patch.isEmpty {
            var center = Vector2.zero, weight = 0.0
            for (i, w) in state.patch {
                center += body.solverPositions[i] * w
                weight += w
            }
            if weight > 0 { return SIMD2<Double>(center.x / weight, center.y / weight) }
        }
        return SIMD2<Double>(current.target.x, current.target.y)
    }
    @discardableResult
    package func acceptPressureDepth(_ lease: PressureForceLease, target: BalloonID,
                             field: PressureDepthVolumeField, sampledAt: Double) -> Bool {
        guard pressureDepthEnabled, !isPaused, grab?.balloonID == target,
              field.center.x.isFinite, field.center.y.isFinite, field.radius.isFinite,
              field.radius > 0, field.signedDepth.isFinite,
              pressureForce.accept(lease, target: target, grab: 1, command: 1,
                  sampledAt: sampledAt, now: ProcessInfo.processInfo.systemUptime) else { return false }
        pendingPressureDepth = (lease, target, field, sampledAt)
        return true
    }
    // Capture on the World owner queue alongside the corresponding published frame,
    // never by reading a newer UI demand from the rendering queue.
    package func consumedPressureDepth(_ lease: PressureForceLease, target: BalloonID) -> PressureDepthRenderSample? {
        guard !isPaused, pressureDepthEnabled, let used = appliedPressureDepth,
              used.lease == lease, used.target == target,
              pressureForce.sampleIsCurrent(lease, target: target, sampledAt: used.sampledAt,
                  now: used.sampledAt) else { return nil }
        return PressureDepthRenderSample(field: used.field, sampledAt: used.sampledAt,
                                         maximumAge: pressureForce.maximumSampleAge)
    }
    private func applyPressureDepthForSubstep() throws {
        var current = pendingPressureDepth.flatMap { value in
            pressureDepthEnabled && !isPaused && pressureForce.sampleIsCurrent(value.lease,
                target: value.target, sampledAt: value.sampledAt, now: ProcessInfo.processInfo.systemUptime)
                ? value : nil
        }
        // A held event is not a new pressure sample. Rebind only its Command
        // material location at physical consumption, including Begin events that
        // followed the original grab/Demand in the same command batch.
        if var value = current, surfaceForce?.balloonID == value.target,
           let center = pressureDepthGrabPoint(value.lease, target: value.target) {
            value.field = PressureDepthVolumeField(center: center,
                radius: value.field.radius, signedDepth: value.field.signedDepth)
            current = value
        }
        // No body mutation or owner entry when this optional feature has never
        // applied a field. A prior applied marker survives configuration changes
        // solely so the next physical step clears the old capacity exactly once.
        if current == nil && appliedPressureDepth == nil { return }
        pressureDepthLastRefusal = nil
        for b in balloons {
            do { try b.body.applyOwnedPressureDepth(current?.target == b.id ? current?.field : nil) }
            catch SelectedDryReferenceFailure.unavailableEOS {
                // Infeasible depth is an explicit input refusal, not new gas or a
                // reason to stop unrelated simulation. Clearing restores base EOS.
                try b.body.applyOwnedPressureDepth(nil)
                pressureDepthLastRefusal = "depth-exceeds-positive-gas-capacity"
                pendingPressureDepth = nil; current = nil
            } catch PressureDepthVolumeField.Failure.unsupportedZeroExit {
                try b.body.applyOwnedPressureDepth(nil)
                pressureDepthLastRefusal = "depth-zero-exit-capacity-not-yet-connected"
                pendingPressureDepth = nil; current = nil
            }
        }
        appliedPressureDepth = current
    }

    package typealias PressureForceLease = PressureForceConsumer<BalloonID>.Lease
    @discardableResult
    package func configurePressureAmplification(enabled: Bool, maxSampleAge: Double,
                                        maximumMultiplier: Double,
                                        preservingLease: PressureForceLease? = nil) -> Bool {
        let sameModeLease = pressureDepthEnabled ? nil : preservingLease
        let accepted = pressureForce.configure(enabled: enabled, maxSampleAge: maxSampleAge,
                                maximumMultiplier: maximumMultiplier, preservingLease: sameModeLease)
        if accepted { pressureDepthEnabled = false; pendingPressureDepth = nil }
        return accepted
    }
    // At the mapper's zero bridge, change only the pressure consumer. Never
    // synthesize grabBegin or refresh an admitted sample's source timestamp.
    package func transitionPressureMode(_ token: PressureForceLease, target: BalloonID,
        depth: Bool, maxSampleAge: Double, maximumMultiplier: Double) -> PressureForceLease? {
        guard !isPaused, grab?.balloonID == target,
              pressureForce.currentLease(for: target) == token,
              pressureForce.configure(enabled:true,maxSampleAge:maxSampleAge,
                  maximumMultiplier:depth ? 1:maximumMultiplier,preservingLease:token),
              let next = pressureForce.renewModeLease(token,target:target) else { return nil }
        pressureDepthEnabled = depth
        pendingPressureDepth = nil // applied marker still clears the previous field next step
        return next
    }
    // Pressure-only binding after OFF→ON; the real ordinary grab must already
    // exist. No anchor/velocity/layer/ordinary command changes occur here.
    package func beginPressureForCurrentGrab(target:BalloonID,sampledAt:Double) -> PressureForceLease? {
        let now=ProcessInfo.processInfo.systemUptime
        guard !isPaused,grab?.balloonID==target,pressureForce.enabled,!pressureForce.hasActiveLease,
              sampledAt.isFinite,sampledAt>=0,sampledAt<=now,
              now-sampledAt<=pressureForce.maximumSampleAge else {return nil}
        return pressureForce.begin(target:target)
    }
    package func pressureForceLease(for id: BalloonID) -> PressureForceLease? {
        guard !isPaused, grab?.balloonID == id else { return nil }
        return pressureForce.currentLease(for: id)
    }
    @discardableResult
    package func acceptPressureAmplification(_ lease: PressureForceLease, target: BalloonID,
                                     grab gain: Double, command: Double,
                                     sampledAt: Double) -> Bool {
        guard !isPaused, grab?.balloonID == target else { return false }
        return pressureForce.accept(lease, target: target, grab: gain,
            command: command, sampledAt: sampledAt, now: ProcessInfo.processInfo.systemUptime)
    }
    package func neutralizePressureAmplification(_ lease: PressureForceLease, target: BalloonID) {
        pressureForce.neutralize(lease, target: target)
    }
    package func revokePressureAmplification() { pressureForce.end() }
    private func pressureGains(for id: BalloonID) -> (grab: Double, command: Double) {
        guard pressureForce.enabled, !isPaused else { return (1, 1) }
        return pressureForce.gains(for: id, now: ProcessInfo.processInfo.systemUptime)
    }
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
        var clickedPatch: [(Int, Double)] = []
        var originOutward: Vector2? = nil
        var inwardPatchReach = 0.015
        struct InwardContact {
            let pointer: Vector2
            let pointerTangent: Vector2
            let patch: [(Int, Double)]
            let center: Int
        }
        var inwardContact: InwardContact?
        /// Gesture-start material pose; immutable, copied by the existing frame transaction.
        var heldBodyReference: [Vector2] = []
        var heldBodyWeights: [Double] = []
    }
    private var drag: (id: BalloonID, anchor: SoftAnchor, target: Vector2, orientationReference: [Vector2]?)?
    private var pins: [BalloonID: PointAttachment] = [:]
    private var rubberBands: [RubberBand] = []
    /// 每根橡皮筋的珠子链，按band编号（决策150）。只影响连接线的画法，不进子步、不推气球。
    private var chains: [Int: RopeChain] = [:]
    private var materialRopes: [Int: RopeMidpointChain] = [:]
    private struct MaterialRopeGrip {
        let lease: UUID
        let band: RubberBand
        let owners: [ObjectIdentifier]
        let s: Double
        let pointerOrigin: Vector2
        let materialOrigin: Vector2
        var target: Vector2
        var sequence: UInt64
    }
    private var materialRopeGrip: MaterialRopeGrip?
    public private(set) var ropeMidpointLastReaction: RopeMidpointReaction?

    /// Admit against a current connection; stale leases cannot steer a replacement.
    /// Coordinates are world metres. Pointer movement preserves the material grab offset.
    public func beginRopeMidpointDrag(connectionID: Int, materialS: Double, pointer: Vector2) -> UUID? {
        guard materialS.isFinite, (0...1).contains(materialS), pointer.x.isFinite, pointer.y.isFinite,
              let band = rubberBands.first(where: { $0.id == connectionID }),
              let (a,b) = bandAnchors(band) else { return nil }
        guard let chain = try? ensureMaterialRope(band, a:a, b:b) else { return nil }
        let points = chain.positions
        let x = materialS * Double(points.count - 1), i = min(points.count - 2, Int(floor(x))), t = x - Double(i)
        let origin = points[i]*(1-t) + points[i+1]*t
        let lease = UUID()
        materialRopes[band.id] = chain
        materialRopeGrip = .init(lease:lease,band:band,owners:materialRopeOwners(band),s:materialS,pointerOrigin:pointer,materialOrigin:origin,target:origin,sequence:0)
        return lease
    }
    @discardableResult public func moveRopeMidpointDrag(_ lease: UUID, pointer: Vector2, sequence: UInt64) -> Bool {
        guard var grip=materialRopeGrip, grip.lease==lease, sequence>grip.sequence,
              pointer.x.isFinite,pointer.y.isFinite,
              rubberBands.contains(grip.band), materialRopeOwners(grip.band)==grip.owners, bandAnchors(grip.band) != nil else { return false }
        let target=grip.materialOrigin+(pointer-grip.pointerOrigin)
        guard target.x.isFinite,target.y.isFinite else { return false }
        grip.target=target;grip.sequence=sequence;materialRopeGrip=grip;return true
    }
    @discardableResult public func endRopeMidpointDrag(_ lease: UUID) -> Bool {
        guard materialRopeGrip?.lease==lease else {return false}
        materialRopeGrip=nil;return true
    }
    public func ropeMidpointPositions(connectionID:Int) -> [Vector2]? {
        guard rubberBands.contains(where:{$0.id==connectionID}) else {return nil}
        return materialRopes[connectionID]?.positions
    }
    private func materialRopeOwners(_ band: RubberBand) -> [ObjectIdentifier] {
        guard let a=instance(band.balloonA) else {return []}
        if case let .balloon(id)=band.endpoint,let b=instance(id) {return [ObjectIdentifier(a.body),ObjectIdentifier(b.body)]}
        return [ObjectIdentifier(a.body)]
    }
    /// Ordinary connections use the same live chain before any pointer gesture.
    /// Reuse existing state on grab/release; only a new connection is initialized.
    private func ensureMaterialRope(_ band: RubberBand, a:Vector2, b:Vector2) throws -> RopeMidpointChain {
        if let chain=materialRopes[band.id] {return chain}
        let count=RopeMidpointChain.intermediateNodeCount
        let beads=chains[band.id]?.beads
        let interior=(beads?.count == count) ? beads! : (1...count).map {a+(b-a)*(Double($0)/Double(count+1))}
        let chain=try RopeMidpointChain(points:[a]+interior+[b])
        materialRopes[band.id]=chain
        return chain
    }
    private func projectMaterialRope(_ band: RubberBand, dt: Double) throws -> Bool {
        guard let a=instance(band.balloonA),let anchors=bandAnchors(band) else {return false}
        let chain=try ensureMaterialRope(band,a:anchors.a,b:anchors.b)
        var peer:SoftBalloon?;var fixed:Vector2?
        switch band.endpoint {
        case let .balloon(id): guard let b=instance(id) else {return false};peer=b.body
        case .window: guard let anchors=bandAnchors(band) else {return false};fixed=anchors.b
        }
        if let grip=materialRopeGrip,grip.band.id==band.id,(grip.band != band || grip.owners != materialRopeOwners(band)) {materialRopeGrip=nil}
        let grip=materialRopeGrip.flatMap {$0.band==band ? $0:nil}
        let ropeOptions=currentOptions()
        ropeMidpointLastReaction=try chain.project(bodyA:a.body,bodyB:peer,fixedB:fixed,
            restLength:band.restLength*(1+settings.rubberBandSlack),stiffness:band.stiffness,dt:dt,
            materialS:grip?.s,target:grip?.target,
            gravity:ropeOptions.gravityEnabled ? currentEnvironment.gravity:.zero,
            retentionPerSecond:ropeOptions.velocityRetentionPerSecond,
            wallsAtPosition:{ self.wallsForPosition($0) },
            windows:lastObstacles.windows.filter {window in
                guard window.layer==a.layer || window.blocksAllBalloonLayers else {return false}
                if case let .balloon(id)=band.endpoint,let b=instance(id),b.layer != a.layer {return false}
                return true
            })
        return true
    }

    private var nextBandID = 1
    private var sharedNodes: [SharedNozzleNode] = []
    private var lastObstacles = ObstacleSnapshot.empty
    /// Free area inside the actual displays after subtracting ordinary windows.
    private var lastWindowFreeArea: Double?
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
    /// Pin holds the touched membrane where it is instead of pulling its anchor onto the pin
    /// point (see `.pin`). Switch for A/B diagnosis only.
    public static var pinHoldsTouchedMaterial = true
    /// Grab holds the touched material where it is and moves it with the cursor (see `.grabBegin`).
    /// 0: the Gaussian grip's mean is pulled onto the cursor (old; it lies tens of mm from the click
    /// for a click inside the body, so grabbing jerked the balloon). 1: the grip is re-weighted so its
    /// mean is the clicked point (`SoftAnchor.makeHolding`). 2: the Gaussian grip is held where it is
    /// (diagnosis: same start, force at the grip instead of the touch point). Switch for A/B.
    /// Mode 1 removes the grab-start jerk, but it is not the default yet: with gas and added mass
    /// split equally per vertex (`SoftBalloon.updateMasses`) the mass centre of an NC7 Round sits
    /// near its densely sampled neck, ~100 mm below the area centroid, so a sweep held at the true
    /// touch point tips the balloon over (knot trailing) where 1.2.2 stays upright.
    public static var grabHoldsTouchedPoint = 0
    /// Grip prior per outline length instead of per vertex (`SoftAnchor.makeHolding`), modes 1 and 2.
    public static var grabGripBySkinLength = false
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
    private typealias QueuedBirth = (BalloonShape, BalloonColor, BalloonDecor, RestoreState?)
    private var spawnQueue: [QueuedBirth] = []
    private var fluidStartupContext: FluidStartupContext?
    public let ordinaryWorldEpoch = UUID()
    private var ordinaryAppliedCommandRevision: UInt64 = 0
    private var ordinaryPublication: UInt64 = 0
    private var ordinaryStagingBatch: Ordinary1xBirthBatch?
    private var ordinaryStagingRequests: [QueuedBirth] = []
    private var ordinaryStagingInvalid = false
    private var ordinaryDiscardedBatchRevision: UInt64?
    private var ordinaryActiveProgress: Ordinary1xBirthProgress?
    private var ordinaryPublishedProgress: Ordinary1xBirthProgress?
    private var ordinaryStagingConnections: Ordinary1xConnectionReceipt?
    private var ordinaryConnectionReceipt: Ordinary1xConnectionReceipt?
    /// Minted only inside makeSelectedDryColdRestoration on a new unexposed World.
    /// An ordinary restore command cannot create or reuse this one-shot plan.
    private var selectedColdRestorePlan: SelectedColdRestorePlan?
    private struct SelectedColdRestorePlan {
        let bodies: [SelectedDryColdRestoreBody]
        let inventories: [SelectedColdConstructionInventory]
        let placementPolicy: SelectedDryColdPlacementPolicy
    }
    /// Read only on the world-owning thread, then publish under the App lock.
    public var hasPendingBirths: Bool {
        !spawnQueue.isEmpty || ordinaryStagingBatch != nil
            || ordinaryActiveProgress.map { !$0.phase.terminal } == true
    }

    /// 从持久化快照恢复一只气球时要还原的状态（IF-2）。
    struct RestoreState: Codable {
        enum Origin: Equatable, Codable { case archive, positionedBirth, checkpoint }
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
        var ordinaryGasArchive: Ordinary1xGasArchive? = nil
        var ordinaryMaterialArchive: OrdinaryMaterialArchive? = nil
        var ordinaryFluidArchive: Ordinary1xFluidArchive? = nil
        // Placement-only birth reuses metadata handling, never archive gas handling.
        var origin: Origin = .archive
        var ordinaryBatchRevision: UInt64? = nil
        var ordinaryRequestOrdinal: Int? = nil
        var latexMass: Double? = nil
        var referenceLambdaStd:Double? = nil
    }
    /// 已登记的资产（按形状）。
    private var meshes: [BalloonShape: BalloonMeshAsset] = [:]
    private let selectedDryReferenceBirths: Bool
    private let selectedEmptyExperimentPolicy: SelectedDryEmptyExperimentPolicy
    private let selectedPresetInflationExperimentPolicy: SelectedDryPresetInflationExperimentPolicy
    private let birthMaterialPolicies: [BalloonShape: OrdinaryBirthMaterialPolicy]
    #if DEBUG
    var materialBirthConstructionObserver: ((String, SoftBalloon, GasNetwork) throws -> Void)?
    #endif

    #if DEBUG
    struct MaterialPreflightQueueEntry: Equatable {
        let shape: BalloonShape
        let color: BalloonColor
        let decor: BalloonDecor
        let state: RestoreState?
    }
    struct MaterialPreflightRemovalEntry: Equatable {
        let id: BalloonID
        let isRemoving: Bool
    }
    struct MaterialPreflightState: Equatable {
        let pending: [MaterialPreflightQueueEntry]
        let removals: [MaterialPreflightRemovalEntry]
        let activeProgress: Ordinary1xBirthProgress?
    }
    var materialCurrentSolverOptions: SolverOptions { currentOptions() }
    var materialGlobalOptions: (softness: Double, tensionScale: Double, beta: Double, isRigid: Bool) {
        let options = currentOptions()
        return (environment.softness.value, options.tensionScale, options.shapeMatchingBeta, isRigid)
    }
    /// Read-only owner-thread test comparison. Excludes attempt/publication diagnostics.
    var materialPreflightState: MaterialPreflightState {
        .init(pending: spawnQueue.map { .init(shape: $0.0, color: $0.1, decor: $0.2, state: $0.3) },
              removals: balloons.map { .init(id: $0.id, isRemoving: $0.isRemoving) },
              activeProgress: ordinaryActiveProgress)
    }
    #endif

    public let runtimeBackend: RuntimeBackend
    // Immutable construction semantics, separate from numerical reference identity.
    package let gasGeometryPolicy: OwnedGasGeometryPolicy
    public let ownedDryCyclePolicy: OwnedDryCyclePolicy
    public let ownedDryBirthInventory: OwnedDryBirthInventory
    private var ownedExecutorThread: Thread?
    private var ownedFrameOutput: OwnedWorldFrame?
    public private(set) var ownedFailure: String?
    private(set) var ownedTerminalFailureObservations: [[String:Any]] = []

    public convenience init(settings: PhysicsSettings, rng: RandomSource,
                runtimeBackend: RuntimeBackend = .reference,
                ownedDryCyclePolicy: OwnedDryCyclePolicy = .positiveStockOnly,
                ownedDryBirthInventory: OwnedDryBirthInventory = .standard,
                birthMaterialPolicies: [BalloonShape: OrdinaryBirthMaterialPolicy] = [:],
                selectedDryReferenceBirths: Bool = false,
                selectedEmptyExperimentPolicy: SelectedDryEmptyExperimentPolicy = .current,
                selectedPresetInflationExperimentPolicy: SelectedDryPresetInflationExperimentPolicy = .current) {
        self.init(settings:settings,rng:rng,runtimeBackend:runtimeBackend,
            ownedDryCyclePolicy:ownedDryCyclePolicy,ownedDryBirthInventory:ownedDryBirthInventory,
            birthMaterialPolicies:birthMaterialPolicies,selectedDryReferenceBirths:selectedDryReferenceBirths,
            selectedEmptyExperimentPolicy:selectedEmptyExperimentPolicy,
            selectedPresetInflationExperimentPolicy:selectedPresetInflationExperimentPolicy,
            gasGeometryPolicy:.legacyEmbeddedPartitions)
    }
    init(settings: PhysicsSettings, rng: RandomSource,
                runtimeBackend: RuntimeBackend = .reference,
                ownedDryCyclePolicy: OwnedDryCyclePolicy = .positiveStockOnly,
                ownedDryBirthInventory: OwnedDryBirthInventory = .standard,
                birthMaterialPolicies: [BalloonShape: OrdinaryBirthMaterialPolicy] = [:],
                selectedDryReferenceBirths: Bool = false,
                selectedEmptyExperimentPolicy: SelectedDryEmptyExperimentPolicy = .current,
                selectedPresetInflationExperimentPolicy: SelectedDryPresetInflationExperimentPolicy = .current,
                gasGeometryPolicy: OwnedGasGeometryPolicy) {
        self.runtimeBackend=runtimeBackend
        self.gasGeometryPolicy=gasGeometryPolicy
        self.ownedDryCyclePolicy=ownedDryCyclePolicy
        self.ownedDryBirthInventory=ownedDryBirthInventory
        self.selectedDryReferenceBirths = selectedDryReferenceBirths
        self.selectedEmptyExperimentPolicy = selectedEmptyExperimentPolicy
        self.selectedPresetInflationExperimentPolicy = selectedPresetInflationExperimentPolicy
        self.birthMaterialPolicies = birthMaterialPolicies
        self.settings = settings
        self.law = settings.latex.law
        self.environment = EnvironmentTransition(settings: settings)
        self.rng = rng
        // 出生时也要同步一次（IF-5）：`updateSettings`只在设置**变了**的时候跑，
        // 构造时给进来的自定义气体不会经过它，否则第一条`setGas`就找不到这个名字
        if runtimeBackend != .ownedProduction {
            GasSpecies.registerCustomGases(settings.customGases)
            GasSpecies.molarMassOverride = settings.gasMolarMass
        }
    }

    /// 当前有效环境（过渡中的值）。
    public var currentEnvironment: GasEnvironment { environment.environment }

    // MARK: - step

    /// 走一帧。`maxSubsteps`是这一帧的子步数上限（决策192 的建议 hunk）：
    /// 传 nil（默认）＝用全局`PhysicsWorld.maxSubsteps`，与原来逐位相同。
    /// 节能档要的是「世界慢下来」而不是「一帧里补算24个子步」——`delta`一大子步数就顶到封顶，
    /// CPU 反而更高（决策188 量到 idle 档 51%），当时是靠喂固定小 dt 绕开的，这里给一条干净的入口。
    private var localMaterialCommandThread: Thread?

    public func step(realElapsed:Double,obstacles:ObstacleSnapshot,commands:[WorldCommand],
        maxSubsteps:Int?=nil,fluidStartup:OrdinaryFluidStartupControl?=nil,
        captureSelectedDryCold:Bool=false) throws -> WorldSnapshot {
        guard runtimeBackend == .reference else {throw OwnedRuntimeFailure.unsupportedLegacyAccess}
        return try advance(realElapsed:realElapsed,obstacles:obstacles,commands:commands,
            maxSubsteps:maxSubsteps,fluidStartup:fluidStartup,captureSelectedDryCold:captureSelectedDryCold)
    }
    public func stepOwned(realElapsed:Double,obstacles:ObstacleSnapshot,
        commands:[WorldCommand]) throws -> OwnedWorldFrame {
        guard runtimeBackend == .ownedProduction else {throw OwnedRuntimeFailure.unsupportedLegacyAccess}
        provenanceExecutionLock.lock();defer{provenanceExecutionLock.unlock()}
        try txnGuardedAdvance { _ = try advance(realElapsed:realElapsed,obstacles:obstacles,commands:commands) }   // Workflow 5
        guard let output=ownedFrameOutput else {throw OwnedRuntimeFailure.uninstalledOwner}
        return output
    }
    /// Configurable practical 2D integration inside the same 60 Hz frame.
    /// The candidate defaults to two substeps; one is opt-in. The old
    /// four-substep overload stays unchanged for version-1 replay and receipts.
    public func stepOwned(realElapsed: Double, obstacles: ObstacleSnapshot,
        commands: [WorldCommand], substepsPerFrame: Int) throws -> OwnedWorldFrame {
        guard runtimeBackend == .ownedProduction,[1,2,4].contains(substepsPerFrame) else {
            throw OwnedRuntimeFailure.unsupportedTransition("owned_frame_substeps")
        }
        provenanceExecutionLock.lock();defer{provenanceExecutionLock.unlock()}
        try txnGuardedAdvance { _ = try advance(realElapsed:realElapsed,obstacles:obstacles,commands:commands,   // Workflow 5
            maxSubsteps:substepsPerFrame) }
        guard let output=ownedFrameOutput else {throw OwnedRuntimeFailure.uninstalledOwner}
        return output
    }
    // Existing contact capsules are 3mm. A quarter of that spacing is a small
    // endpoint residual for the visual 2D approximation, not a topology tolerance.
    private var terminalContactResidualSlop:Double {contactSolver.capsuleRadius*0.25}
    /// Supplied by the existing App display mapping (world metres per physical pixel).
    public var numericalContactMetersPerPixel:Double=0 {
        didSet {
            if numericalContactMetersPerPixel.isFinite && numericalContactMetersPerPixel>0 {
                // Pair distances are Euclidean: one square physical pixel has
                // a diagonal footprint. Physics contact and drawing cleanup
                // share this resolution; whole-hole/visible-fold checks remain.
                OrientedBoundaryDomain.numericalSurfaceContactTolerance=Double(2).squareRoot()*numericalContactMetersPerPixel
            }
        }
    }
    private func sharedWetNormalPeerOverlap(_ b:BalloonInstance)->Bool {
        let a=b.body.solverPositions
        func inside(_ p:Vector2,_ body:SoftBalloon)->Bool {
            var hit=false
            for loop in body.loopRanges {
                let ids=Array(loop.start..<(loop.start+loop.count))
                if pointInPolygon(p,body.solverPositions,ids) {hit.toggle()}
            }
            return hit
        }
        for other in balloons where other.id != b.id && !other.isRemoving && other.layer == .normal {
            let c=other.body.solverPositions
            if a.contains(where:{inside($0,other.body)}) || c.contains(where:{inside($0,b.body)}) {return true}
            for i in a.indices {for j in c.indices {
                let aa=a[i],az=a[b.body.nextVertex[i]],ca=c[j],cz=c[other.body.nextVertex[j]]
                if (az-aa).cross(ca-aa)*(az-aa).cross(cz-aa)<0 &&
                    (cz-ca).cross(aa-ca)*(cz-ca).cross(az-ca)<0 {return true}
            }}
        }
        return false
    }
    private var ballResidualFramePeak=0.0,previousBallResidualFramePeak=0.0
    private var ballResidualGrowthFrames=0
    private var ballResidualSoftLimit:Double {numericalContactMetersPerPixel>0 ? 2*numericalContactMetersPerPixel:terminalContactResidualSlop}
    private var ballResidualLargeLimit:Double {max(8*numericalContactMetersPerPixel,2*contactSolver.capsuleRadius)}
    // Nil is the disabled flag. Call sites guard before constructing/copying any trace values.
    package var diagnosticConsumedInputObserver: ((OwnedGrabInputTraceRecord) -> Void)?
    private var diagnosticInputSequence=0, diagnosticInputCommandOrdinal=0
    private func advance(realElapsed: Double, obstacles: ObstacleSnapshot, commands: [WorldCommand],
                     maxSubsteps: Int? = nil,
                     fluidStartup: OrdinaryFluidStartupControl? = nil,
                     captureSelectedDryCold: Bool = false) throws -> WorldSnapshot {
        guard runtimeBackend == .ownedProduction ||
              (ownedDryCyclePolicy == .positiveStockOnly && ownedDryBirthInventory == .standard) else {
            throw OwnedRuntimeFailure.unsupportedTransition("owned_dry_configuration_on_reference")
        }
        ballResidualFramePeak=0
        defer {
            if realElapsed>0 {
                let rising=ballResidualFramePeak>ballResidualSoftLimit && previousBallResidualFramePeak>ballResidualSoftLimit
                    && ballResidualFramePeak>previousBallResidualFramePeak+numericalContactMetersPerPixel*0.05
                ballResidualGrowthFrames=rising ? ballResidualGrowthFrames+1:0
                previousBallResidualFramePeak=ballResidualFramePeak
            }
        }
        provenanceExecutionLock.lock()
        defer { provenanceExecutionLock.unlock() }
        if provenanceStepInProgress {
            let failure = ContactLifecycleFailure(reason: "reentrant_world_step")
            provenanceReentryFailure = failure
            throw failure
        }
        if let failure = firstProvenanceFrameFailure { throw failure }
        if let failure=ownedFailure {throw ContactLifecycleFailure(reason:failure)}
        if gasGeometryPolicy.usesRetainedBodyScalars && runtimeBackend != .ownedProduction {
            throw OwnedRuntimeFailure.unsupportedTransition("retained_scalar_backend")
        }
        if runtimeBackend == .ownedProduction {
            guard balloons.filter({$0.body.runtimeBackend == .ownedProduction}).allSatisfy({$0.body.gasGeometryPolicy == gasGeometryPolicy}) else {
                throw OwnedRuntimeFailure.unsupportedTransition("gas_geometry_policy_mismatch")
            }
            try preflightOwnedRuntimeCommands(commands,dryCyclePolicy:ownedDryCyclePolicy,
                allowsReferenceBirth: { $0 == .round || self.meshes[$0] != nil },
                isOwnedBody: { self.instance($0)?.body.runtimeBackend == .ownedProduction },
                allowsReferenceNeckSoftness: { self.instance($0) == nil || self.canAdjustReferenceNeckSoftness($0) },
                allowsWorldGasCatalog: sharedWetReferenceBirths)
            guard ownedDryBirthInventory == .standard || ownedDryCyclePolicy.allowsEmpty else {
                throw OwnedRuntimeFailure.unsupportedTransition("empty_birth_requires_opt_in")
            }
            // Solver dispatch is per body: ordinary numerical reference uses
            // its existing implicit membrane; owned Donut keeps iterative.
            guard fluidStartup==nil,!captureSelectedDryCold,selectedDryReferenceBirths,
                  realElapsed.isFinite,realElapsed>=0 else {
                throw OwnedRuntimeFailure.unsupportedTransition("world_scope")
            }
            let physicalDelta=realElapsed*settings.effectiveTimeScale
            guard physicalDelta.isFinite, physicalDelta >= 0 else {
                throw OwnedRuntimeFailure.unsupportedTransition("four_substep_frame_delta")
            }
            ownedFrameOutput=nil
        }
        guard selectedDryReferenceBirths || (selectedEmptyExperimentPolicy == .current && selectedPresetInflationExperimentPolicy == .current) else {
            throw ContactLifecycleFailure(reason:"empty_experiment_requires_selected_birth")
        }
        _ = try OrdinaryMaterialCommandAdmission.project(commands, from: ordinaryMaterialCommandState)
        let fluidAdmission = try preflightFluidStartup(commands: commands, control: fluidStartup, obstacles: obstacles)
        let holdFluidTime = fluidStartupContext.map { $0.phase != .completed } ?? false
        fluidStartupContext = fluidAdmission
        provenanceStepInProgress = true
        ownedExecutorThread=Thread.current
        defer {provenanceStepInProgress=false;ownedExecutorThread=nil}
        let t0 = DispatchTime.now().uptimeNanoseconds
        let publishedTime = simTime
        var attemptedDelta = holdFluidTime ? 0 : max(realElapsed, 0) * settings.effectiveTimeScale
        guard provenanceAttemptedFrame < UInt64.max else {
            throw ContactLifecycleFailure(reason: "world_frame_identity_exhausted")
        }
        provenanceAttemptedFrame += 1
        if diagnosticConsumedInputObserver != nil {
            diagnosticInputCommandOrdinal=0
            diagnosticRecordGrabInput(.stepBegin,realElapsed:realElapsed,maxSubsteps:maxSubsteps,obstacles:obstacles,commandCount:commands.count)
        }
        provenanceCompletedSubsteps = 0
        provenancePhase = "commands"
        provenanceBody = nil
        provenanceBodyID = nil
        let before = runtimeBackend == .reference ? provenanceGenerationRecords() : []
        defer {
            for body in provenanceFrameBodies { body.retireFrameLedger(frameID: provenanceAttemptedFrame) }
            provenanceFrameBodies.removeAll()
            lastStepDuration = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9
        }
        do {
        let priorDisplayRegions = sharedWetReferenceBirths && didLoseDisplay(in: obstacles.displays)
            ? lastObstacles.displays : nil
        let precedingWindows = lastObstacles.windows
        let precedingDisplays = lastObstacles.displays
        // The settings before this frame's commands (the wake rules compare `.applySettings` against them,
        // and the command loop below has already applied them by the time those rules run).
        let precedingSettings = settings
        lastObstacles = obstacles
        // No rope projection ran while this window was out of the visible obstacle list.
        for band in rubberBands {
            guard case let .window(id, _) = band.endpoint,
                  let chain = materialRopes[band.id],
                  !precedingWindows.contains(where: { $0.id == id }),
                  let anchors = bandAnchors(band) else { continue }
            chain.moveEndpointsAfterAbsence(to: anchors.a, and: anchors.b)
        }
        numericalMergedWindowRegions=makeNumericalMergedWindowRegions(obstacles.windows.filter{$0.layer == .normal})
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
        if let priorDisplayRegions {
            try rehomeAfterDisplayRemoval(on: obstacles, from: priorDisplayRegions)
        }
        // 并集面积一帧只算一次：`windowLayerCrowding()`一帧要被读三次
        // （帧首`applyCrowdingRetreat`、帧末`endFrame`、出快照时的诊断），而窗口表一帧只换一次
        lastWindowFreeArea = Self.freeWindowLayerArea(in: obstacles)
        ordinaryPublication += 1
        localMaterialCommandThread = Thread.current
        defer { localMaterialCommandThread = nil }
        for (commandIndex, c) in commands.enumerated() {
            if diagnosticConsumedInputObserver != nil {diagnosticRecordGrabInput(.commandWillApply,command:c)}
            try apply(c)
            if case let .grabBegin(id, _) = c {
                pressureGrabDidApply?(commandIndex, id, pressureForceLease(for: id))
            }
            if diagnosticConsumedInputObserver != nil {
                diagnosticRecordGrabInput(.commandDidApply,command:c)
                diagnosticInputCommandOrdinal += 1
            }
            for b in balloons { try b.gas.checkSelectedDryAdmission() }
        }
        localMaterialCommandThread = nil
        advanceOrdinaryBirthProgress()
        var spawned = 0
        while !spawnQueue.isEmpty && spawned < PhysicsWorld.maxSpawnsPerTick {
            if ordinaryActiveProgress?.phase == .acceptedWaitingForRetirement { break }
            // An animated exit still occupies a visible slot. Keep ordinary add
            // requests waiting if that exit will bring the count under the limit.
            if balloons.count >= settings.maxBalloonCount,
               spawnQueue[0].3?.ordinaryBatchRevision == nil,
               balloons.lazy.filter({ !$0.isRemoving }).count < settings.maxBalloonCount {
                break
            }
            let (shape, color, decor, restore) = spawnQueue.removeFirst()
            if balloons.count >= settings.maxBalloonCount {
                if let revision = restore?.ordinaryBatchRevision { failOrdinaryBirth(revision: revision) }
                else { spawnQueue.removeAll() }
                break
            }
            let id: BalloonID?
            do { id = try spawn(shape: shape, color: color, decor: decor, restore: restore) }
            catch {
                if let revision = restore?.ordinaryBatchRevision { failOrdinaryBirth(revision: revision) }
                throw error
            }
            if let revision = restore?.ordinaryBatchRevision, let ordinal = restore?.ordinaryRequestOrdinal {
                if let id { recordOrdinaryBirth(revision: revision, ordinal: ordinal, id: id) }
                else { failOrdinaryBirth(revision: revision) }
            }
            spawned += 1
        }
        let scale = settings.effectiveTimeScale
        let delta = holdFluidTime ? 0 : max(realElapsed, 0) * scale
        attemptedDelta = delta // Commands may have changed the effective scale.
        // 按住持续充放气（需求方2026-09-16）：按实际时长连续加减量，速率为每0.5 s一次「单次充气量」
        if let hold = inflateHold, delta > 0, let b = instance(hold.id) {
            let share = delta / PhysicsWorld.inflateHoldPeriod
            let env = currentEnvironment
            let cursorChamber = try hold.cursor.flatMap { try chamber(of: b.body, containing: $0) }
            if hold.deflate {
                b.gas.removePuff(volume: settings.singleDeflateVolume * share, placement: settings.deflatePlacement,
                                 cursorChamber: cursorChamber, env: env, smoothing: 0)
            } else {
                if settings.autoTieOnInflate && !b.body.isTied {
                    b.body.isTied = true
                    b.autoUntieArmed = false
                }
                try prepareFirstSharedWaterInput(b)
                b.gas.addPuff(volume: settings.singleInflateVolume * share, species: nextGas,
                              placement: settings.inflatePlacement, cursorChamber: cursorChamber, env: env,
                              smoothing: 0, allowOverInflation: settings.allowOverInflation)
                noteInflationSource(b, cursor: hold.cursor, cursorChamber: cursorChamber)
            }
        }
        // Idle sleep: wake rules run on every call (zero-time edits included); the result is
        // the set of balloons that stay asleep through this frame.
        let dormant = prepareIdleSleep(commands: commands, precedingSettings: precedingSettings, precedingWindows: precedingWindows,
                                       precedingDisplays: precedingDisplays, delta: isPaused ? 0 : delta)
        if !isPaused && delta > 0 {
            var n = Int((delta / PhysicsWorld.substepDuration).rounded(.up))
            n = max(1, min(n, maxSubsteps ?? PhysicsWorld.maxSubsteps))
            if runtimeBackend == .ownedProduction { n = maxSubsteps ?? 4 }
            if runtimeBackend == .ownedProduction && ![1,2,4].contains(n) {throw OwnedRuntimeFailure.unsupportedTransition("owned_substep_count")}
            let dt = delta / Double(n)
            for b in balloons {
                provenancePhase = "prepare_frame"
                provenanceBodyID = b.id; provenanceBody = b.body
                provenanceFrameBodies.append(b.body)
                if b.body.runtimeBackend == .reference && !b.isRemoving {try b.body.prepareProvenanceFrame(frameID: provenanceAttemptedFrame)}
            }
            // Removal has already released interaction/attachments. Keep its last
            // accepted outline and use a rigid exit animation, not internal membrane
            // integration that can fold an otherwise deleted body and stop live ones.
            let beforeRetirementStep = balloons
            let retiring = balloons.filter { $0.isRemoving }
            // The exit is a published offset, not a ledger move of the body: a ledger move of
            // an already-invalid committed outline (self-crossing, folded ring) used to be
            // refused, and the balloon was then dropped on screen (user Sentinel_9cbc20ea:
            // a removed balloon leaves naturally, never vanishes on screen).
            if !retiring.isEmpty {
                let retirementGravity = currentOptions().gravityEnabled ? currentEnvironment.gravity : .zero
                for b in retiring {
                    let old = b.removalVelocity ?? b.body.solverCenterVelocity
                    var velocity = old + retirementGravity * delta
                    if retirementGravity.lengthSquared == 0 {
                        // Without gravity nothing would carry it off screen. Drift outward
                        // from its display's centre with a gentle acceleration.
                        let c = b.body.solverCentroid + b.exitOffset
                        let host = lastObstacles.displays.first { c.x >= $0.frame.minX && c.x <= $0.frame.maxX && c.y >= $0.frame.minY && c.y <= $0.frame.maxY }
                        let centre = host.map { Vector2(x: $0.frame.minX + $0.frame.width / 2, y: $0.frame.minY + $0.frame.height / 2) } ?? c
                        let out = (c - centre).normalized(or: Vector2(x: 0, y: -1))
                        velocity = velocity + out * (PhysicsWorld.retirementDriftAcceleration * delta)
                    }
                    b.removalVelocity = velocity
                    b.exitOffset = b.exitOffset + velocity * delta
                }
                balloons.removeAll { $0.isRemoving }
            }
            // Sleeping balloons sit this frame out the same way: no integration, no contact
            // (every awake body or changed window near one has woken it), exact state kept.
            let dormantIDs = Set(dormant.map { ObjectIdentifier($0) })
            if !dormant.isEmpty {
                balloons.removeAll { dormantIDs.contains(ObjectIdentifier($0)) }
                sleepingDuringStep = dormant
            }
            defer {
                if !retiring.isEmpty || !dormant.isEmpty {
                    let alive = Set(balloons.map { $0.id }).union(dormant.map { $0.id })
                    let known = dormant.isEmpty ? [] : Set(beforeRetirementStep.map { ObjectIdentifier($0) })
                    let joined = dormant.isEmpty ? [] : balloons.filter { !known.contains(ObjectIdentifier($0)) }
                    sleepingDuringStep = []
                    balloons = beforeRetirementStep.filter { b in
                        if dormantIDs.contains(ObjectIdentifier(b)) { return true }
                        if !b.isRemoving { return alive.contains(b.id) }
                        // Released once wholly off every display. A zero-time step (an edit
                        // while paused) moves nothing, so the balloon waits where it is and
                        // leaves when time runs again; gravity or the drift always carries it.
                        let box = b.body.solverBoundingBox
                        let shifted = BoardRect(x: box.x + b.exitOffset.x, y: box.y + b.exitOffset.y,
                                                width: box.width, height: box.height)
                        return lastObstacles.displays.contains { rectsIntersect($0.frame, shifted) }
                    }
                    if !joined.isEmpty { balloons += joined }
                }
            }
            // The stepped body list changed because a group fell asleep or woke: move the
            // contact solver's per-vertex memory with its bodies. No sleep: untouched.
            let stepped = balloons.map { (id: ObjectIdentifier($0.body), count: $0.body.vertexCount) }
            if !dormant.isEmpty || lastStepHadSleepers {
                let changed = stepped.count != lastSteppedBodies.count
                    || zip(stepped, lastSteppedBodies).contains { $0.id != $1.id || $0.count != $1.count }
                if changed {
                    var slices = sleepPairPenetration
                    for (id, slice) in contactSolver.pairPenetrationSlices(lastSteppedBodies) { slices[id] = slice }
                    contactSolver.setPairPenetration(slices, bodies: stepped)
                    let asleep = Set(dormant.map { ObjectIdentifier($0.body) })
                    sleepPairPenetration = slices.filter { asleep.contains($0.key) }
                }
            } else if !sleepPairPenetration.isEmpty { sleepPairPenetration = [:] }
            lastSteppedBodies = stepped; lastStepHadSleepers = !dormant.isEmpty
            contactRampFrame = (delta, n)
            beginFrame(frameDt: delta)
            for _ in 0..<n {
                try substep(dt: dt)
                provenanceCompletedSubsteps += 1
            }
            try endFrame(frameDt: delta)
            try checkProvenanceBodyFailures(phase: "frame_completion")
            if PhysicsWorld.refuseCollapsedFrameEnd && runtimeBackend == .ownedProduction {
                // Rigid mode: the next frame's gas update evaluates this pose at the frozen area
                // (`selectedDryAreaCollapsed`). Pure reads; softness above 0 takes the numerical check as before.
                let rigid = isRigid
                let gasEnvironment = environment.environment
                let tensionScale = rigid ? currentOptions().tensionScale : 1
                for b in balloons where !b.isRemoving
                    && b.body.selectedDryAreaCollapsed(rigid: rigid, environment: gasEnvironment, tensionScale: tensionScale) {
                    provenancePhase = "frame_end_area"
                    provenanceBodyID = b.id; provenanceBody = b.body
                    throw BodyReferenceError.refused(rigid
                        ? "collapsed at frame end (rigid trial refused at the frozen area)"
                        : "collapsed at frame end (nonpositive numerical area)")
                }
            }
            simTime += delta
        }
        if !isPaused && delta > 0 { commitIdleSleep(delta: delta) }
        try checkProvenanceBodyFailures(phase: "snapshot_publication")
        for b in balloons where b.gas.hasSelectedDryGasReference {
            try b.body.validateSelectedReferenceGoals()
            guard b.body.hasSelectedGasReferenceIdentity else {
                throw ContactLifecycleFailure(reason:"selected_identity_unavailable")
            }
            guard b.body.worldRegionInputs.indices.allSatisfy({
                b.body.lastValidatedSelectedDisplayShapeCoordinate(regionIndex:$0)?.isFinite == true
            }) else { throw ContactLifecycleFailure(reason:"selected_display_unavailable") }
        }
        try finishFluidStartupTick(control: fluidStartup, obstacles: obstacles)
        tick += 1
        // No per-frame Donut chart build: the product world never published it, and a
        // reference Donut is drawn from its asset mesh like every other reference body.
        var snapshot = makeSnapshot()
        if runtimeBackend == .ownedProduction {
            guard snapshot.balloons.map(\.id)==balloons.map(\.id) else {
                throw OwnedRuntimeFailure.unsupportedTransition("frame_binding")
            }
            try checkProvenanceBodyFailures(phase:"direct_publication")
            snapshot.stepDuration=Double(DispatchTime.now().uptimeNanoseconds-t0)/1e9
            ownedFrameOutput=OwnedWorldFrame(metadata:snapshot,physicalBoundaries:balloons.map{$0.publishedPositions})
            if diagnosticConsumedInputObserver != nil {diagnosticRecordGrabInput(.stepAccepted)}
            return snapshot // private driver only; stepOwned returns the direct frame.
        }
        if captureSelectedDryCold {
            // Keep the World lock and reentry fence while retiring body owners.
            // The defer still retires owners on every unsuccessful step path.
            for body in provenanceFrameBodies { body.retireFrameLedger(frameID: provenanceAttemptedFrame) }
            provenanceFrameBodies.removeAll()
            do {
                snapshot.selectedDryColdPublication = try makeSelectedDryColdPublication(snapshot)
            } catch {
                // An ineligible checkpoint does not turn accepted physics into
                // a rollback claim, nor expose any partially captured payloads.
                snapshot.selectedDryColdCaptureFailure = String(describing: error)
            }
            // A hook may swallow a nested step/transport exception. Never let
            // the catch above convert that poisoned lifecycle into a save.
            try checkProvenanceBodyFailures(phase: "selected_cold_capture_publication")
        }
        lastStepDuration = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e9
        snapshot.stepDuration = lastStepDuration
        return snapshot
        } catch {
            if diagnosticConsumedInputObserver != nil {diagnosticRecordGrabInput(.stepFailed,failure:String(describing:error))}
            if runtimeBackend == .ownedProduction {
                let reason=String(describing:error)
                txnNoteRefusal(reason)   // Workflow 5
                if let id=provenanceBodyID,let b=balloons.first(where:{$0.id==id}) {
                    var diagnostic=b.body.takeTerminalDisplacementBudgetDiagnostic() ?? [:]
                    diagnostic["event"]="r141-mixed-first-refusal"
                    diagnostic["bodyID"]=b.id;diagnostic["shape"]=String(describing:b.shape)
                    diagnostic["runtimeBackend"]=String(describing:b.body.runtimeBackend)
                    diagnostic["phase"]=provenancePhase;diagnostic["reason"]=reason
                    diagnostic["terminalReason"]=b.body.terminalLastReason
                    diagnostic["actualEndpointChecks"]="not_completed"
                    if let endpoint=b.body.currentNumericalEndpointFailure {diagnostic["currentEndpoint"]=endpoint}
                    if !txnKeepRefusal(diagnostic),let data=try? JSONSerialization.data(withJSONObject:diagnostic,options:[.sortedKeys]) {   // Workflow 5
                        FileHandle.standardError.write(data);FileHandle.standardError.write(Data([10]))
                    }
                }
                if ownedFailure==nil {ownedFailure=reason}
                // Failure-only detached values before the unchanged abort path.
                // At most one body is admitted by the diagnostic campaign.
                ownedTerminalFailureObservations=balloons.prefix(1).compactMap { b in
                    guard var value=b.body.ownedTerminalFailureObservation,
                          value["terminalReason"] as? String == reason,
                          let binding=value["refusalBinding"] as? [String:String],
                          let capturedBinding=value["binding"] as? [String:String],
                          capturedBinding == binding,
                          binding["frame"] == String(provenanceAttemptedFrame) else {return nil}
                    value["worldAttemptedFrame"]=String(provenanceAttemptedFrame)
                    value["bodyID"]=String(describing:b.id)
                    return value
                }
                ownedFrameOutput=nil
                for b in balloons {b.body.abortOpenSubstep(cause:"owned_world_aborted: "+reason)}
                provenanceBody?.abortOpenSubstep(cause:"owned_world_aborted: "+reason)
                // Already committed peers/metadata remain. This World is poisoned;
                // discard it and explicitly construct a fresh one to resume.
                throw error
            }
            // The first exception exits all remaining shared/contact/frame phases.
            // No rollback of already committed peers or prior metadata is claimed.
            if fluidStartupContext != nil { fluidStartupContext?.phase = .failed }
            let reason = (error as? ContactLifecycleFailure)?.reason ?? String(describing: error)
            for b in balloons { b.body.abortOpenSubstep(cause: "world_aborted: " + reason) }
            provenanceBody?.abortOpenSubstep(cause: "world_aborted: " + reason)
            simTime = publishedTime
            let failure = WorldStepFailure(
                attemptedFrame: provenanceAttemptedFrame, requestedDelta: attemptedDelta,
                publishedTime: publishedTime, completedGlobalSubsteps: provenanceCompletedSubsteps,
                phase: provenancePhase, bodyID: provenanceBodyID,
                bodyIncarnation: provenanceBody?.provenanceIncarnation,
                bodyGeneration: provenanceBody?.provenanceCommittedGeneration,
                reason: reason, before: before, after: provenanceGenerationRecords(),
                diagnosticSnapshot: makeSnapshot(),
                ownerFirstFailureWitness: (error as? ContactLifecycleFailure)?.ownerWitness ?? provenanceBody?.provenanceFirstFailureWitness)
            firstProvenanceFrameFailure = failure
            throw failure
        }
    }

    // This state is confined to the same serial physics executor as the World.
    // A failed World is deliberately not resumable by ordinary step/commands.
    public private(set) var firstProvenanceFrameFailure: WorldStepFailure?
    /// Set only while a checkpoint restores: recipe-era Donuts rebuilt as general Donuts.
    private var migratedRecipeDonuts: Set<BalloonID> = []
    private let provenanceExecutionLock = NSRecursiveLock()
    private var provenanceStepInProgress = false
    private var provenanceReentryFailure: ContactLifecycleFailure?
    /// The failure epoch and the bodies (in balloon order) of the last body-failure scan that found
    /// every body clean. Only a fact about those bodies at that epoch, so it stays valid across a
    /// rollback; any later non-nil failure write moves the epoch and forces the next full scan.
    private var provenanceCleanScan: (epoch: UInt64, bodies: [ObjectIdentifier])?
    private var provenanceAttemptedFrame: UInt64 = 0
    private var provenanceCompletedSubsteps = 0
    private var provenancePhase = "idle"
    private var provenanceBodyID: BalloonID?
    private var provenanceBody: SoftBalloon?
    private var provenanceFrameBodies: [SoftBalloon] = []
    #if DEBUG
    private var selectedColdCaptureObserverStorage: ((BalloonID) -> String?)?
    #endif

    #if DEBUG
    // Isolated failure-injection seam. No callback participates in a pose commit.
    var provenanceFailureInjector: ((String, BalloonID?) -> String?)?
    var provenanceFrameClampProbe: (BalloonID, Vector2)?
    var provenanceTransformRejection: String?
    var provenanceTransformObserver: (() -> Void)?
    var provenanceCheckGateContextParity = false
    private(set) var provenanceGateContextParity: [Bool] = []
    private(set) var provenancePureContextPreservedCaches: [Bool] = []
    private(set) var provenancePhaseEvents: [String] = []
    #endif
    /// Workflow 5 App fixture seam (release builds too). One-shot: the next `begin_substep` of `bodyID` throws
    /// `reason` and clears this. Not part of the transactional snapshot, so the re-step after a rollback does not hit
    /// it again. nil (default): one optional test per call. Only the headless App fixture sets it.
    package var txnFixtureRefusal: (bodyID: BalloonID, reason: String)?
    private func checkProvenanceFailureInjection() throws {
        #if DEBUG
        if provenanceFailureInjector != nil { provenancePhaseEvents.append(provenancePhase) }
        if let reason = SoftBalloon.withProvenanceObservation({ provenanceFailureInjector?(provenancePhase, provenanceBodyID) }) {
            throw ContactLifecycleFailure(reason: reason)
        }
        #endif
        if let fixture = txnFixtureRefusal, provenancePhase == "begin_substep", provenanceBodyID == fixture.bodyID {
            txnFixtureRefusal = nil
            throw ContactLifecycleFailure(reason: fixture.reason)
        }
        if let failure = provenanceReentryFailure { throw failure }
    }

    private struct ExternalWindowGate: Equatable {
        let obstacle: WindowObstacle
        let sdf: RoundedRectSDF
        let movement: Vector2
        let ramp: Double
    }
    private struct ExternalHardGateContext: Equatable {
        let walls: [HalfPlaneWall]
        let windows: [ExternalWindowGate]
        let contactFalloff: Bool
        let rigid: Bool
        let numericalWallRoundoff: Double

        func rejection(_ q: [Vector2], moved: [Int]) -> String? {
            if contactFalloff { return "unsupported_contact_falloff" }
            if rigid { return "unsupported_rigid_contact_path" }
            // Match the desired solver's numerical hard-row precision, plus
            // coordinate-scale accumulation roundoff. Predicate only: no push.
            let coordinateULP = q.reduce(0.0) { max($0, max($1.x.ulp, $1.y.ulp)) }
            for wall in walls {
                let roundoff = max(4 * max(coordinateULP, wall.offset.ulp), numericalWallRoundoff)
                for i in moved {
                    let distance = q[i].dot(wall.normal) - wall.offset
                    if !distance.isFinite { return "nonfinite_world_hard_wall_distance" }
                    if distance < -roundoff { return "world_hard_wall_penetration" }
                }
            }
            for window in windows {
                if window.ramp < 1 { continue }
                if window.movement.lengthSquared != 0 || window.obstacle.velocity.lengthSquared != 0 {
                    return "unsupported_moving_window"
                }
                for i in moved {
                    let distance = window.sdf.evaluate(q[i]).distance
                    if !distance.isFinite { return "nonfinite_world_hard_window_distance" }
                    if distance < 0 { return "world_hard_window_penetration" }
                }
            }
            return nil
        }
    }

    /// Same gap * sqrt(epsilon) precision as the current Contact feasible iterate.
    /// Legacy/nil-desired paths retain their existing coordinate-ULP predicate.
    private func numericalHardWallRoundoff(for body: SoftBalloon) -> Double {
        guard runtimeBackend == .ownedProduction,
              ContactSolver.materialRunResponseEnabled,
              body.numericalConstraintResponseEnabled else { return 0 }
        return min(contactSolver.capsuleRadius, 0.00005) * Double.ulpOfOne.squareRoot()
    }

    /// The hard gate's view of this frame: the same wall, window, ramp and fill
    /// formulas `beginFrame` uses (shared helpers below), evaluated without
    /// writing caches, advancing clocks, marking a window seen, building
    /// candidates, or changing any physical state.
    /// DEBUG parity tests compare this context against the existing frame path.
    private func makeExternalHardGateContext(_ b: BalloonInstance) -> ExternalHardGateContext {
        let (walls, perDisplay) = boundaryWalls()
        var currentWalls = walls
        if let index = displayWallIndex(for: b.body.solverCentroid, displays: perDisplay.count) {
            currentWalls = wallsAtConnectedLedge(perDisplay[index], displayIndex: index,
                                                bodyBounds: b.body.solverBoundingBox)
        }
        let dragged = (drag?.id == b.id) || (grab?.balloonID == b.id)
        if b.isRemoving || (settings.boundaryMode == .soft && dragged) { currentWalls = [] }
        let firstSeen = windowFirstSeenAfterSample()
        var windows: [ExternalWindowGate] = []
        if b.layer == .normal {
            for w in lastObstacles.windows where w.layer == b.layer {
                windows.append(ExternalWindowGate(obstacle: w, sdf: w.sdf, movement: sampledWindowMovement(w),
                                                  ramp: windowContactRamp(w, for: b, firstSeen: firstSeen)))
            }
        }
        let rigid = l3FillLayers().contains(b.layer)
        return ExternalHardGateContext(walls: currentWalls, windows: windows,
            contactFalloff: SoftBalloon.contactLambdaFalloff, rigid: rigid,
            numericalWallRoundoff: numericalHardWallRoundoff(for: b.body))
    }

    #if DEBUG
    func debugExternalHardGate(id: BalloonID, positions: [Vector2]? = nil)
        -> (rejection: String?, walls: Int, windows: Int, ramps: [Double], movements: [Vector2], rigid: Bool, unchanged: Bool)? {
        guard let body = instance(id) else { return nil }
        let savedWalls = frameWalls, savedPerDisplay = frameWallsPerDisplay
        let savedWindows = frameWindows, savedFirst = windowFirstSeen, savedLast = lastSeenWindowFrames
        let savedLayers = l3ActiveLayers
        let savedTime = simTime, savedTick = tick, savedPublication = ordinaryPublication
        let savedClampCount = frameDisplacementClampCount
        let context = makeExternalHardGateContext(body)
        let q = positions ?? body.body.solverPositions
        let unchanged = savedWalls == frameWalls && savedPerDisplay == frameWallsPerDisplay
            && savedWindows.count == frameWindows.count
            && zip(savedWindows, frameWindows).allSatisfy { pair in
                pair.0.obstacle == pair.1.obstacle && pair.0.sdf == pair.1.sdf && pair.0.movement == pair.1.movement
            }
            && savedFirst == windowFirstSeen && savedLast == lastSeenWindowFrames && savedLayers == l3ActiveLayers
            && savedTime == simTime && savedTick == tick && savedPublication == ordinaryPublication
            && savedClampCount == frameDisplacementClampCount
        return (context.rejection(q, moved: Array(q.indices)), context.walls.count, context.windows.count,
                context.windows.map(\.ramp), context.windows.map(\.movement), context.rigid, unchanged)
    }
    #endif

    private func provenanceCallbackFailureReason() -> String? {
        if let failure = provenanceReentryFailure { return failure.reason }
        for b in balloons {
            if let reason = b.body.provenanceFailureReason {
                provenanceBodyID = b.id; provenanceBody = b.body
                return reason
            }
        }
        return nil
    }

    private func checkProvenanceBodyFailures(phase: String) throws {
        if let failure = provenanceReentryFailure { throw failure }
        // Same bodies, no failure write since they were all found clean: still clean, without
        // taking every body's lease lock again (this check runs per body and per wall each substep).
        let epoch = SoftBalloon.provenanceFailureEpoch.load(ordering: .acquiring)
        if let clean = provenanceCleanScan, clean.epoch == epoch, clean.bodies.count == balloons.count {
            var same = true
            for (k, b) in balloons.enumerated() where clean.bodies[k] != ObjectIdentifier(b.body) { same = false; break }
            if same { return }
        }
        for b in balloons {
            if let reason = b.body.provenanceFailureReason {
                provenancePhase = phase; provenanceBodyID = b.id; provenanceBody = b.body
                throw ContactLifecycleFailure(reason: reason)
            }
        }
        provenanceCleanScan = (epoch, balloons.map { ObjectIdentifier($0.body) })
    }

    private func provenanceGenerationRecords() -> [WorldBodyGeneration] {
        balloons.map { WorldBodyGeneration(bodyID: $0.id,
            incarnation: $0.body.provenanceIncarnation,
            generation: $0.body.provenanceCommittedGeneration) }
    }

    private func committedTranslation(_ b: BalloonInstance, by displacement: Vector2,
                                      shiftPrevious: Bool, phase: String) throws {
        provenancePhase = phase; provenanceBodyID = b.id; provenanceBody = b.body
        let dragged = (drag?.id == b.id) || (grab?.balloonID == b.id)
        let skipWalls = b.isRemoving || (settings.boundaryMode == .soft && dragged)
        let walls = skipWalls ? [] : wallsFor(b)
        try checkProvenanceFailureInjection()
        try b.body.translateCommitted(by: displacement, shiftPrevious: shiftPrevious,
            frameID: provenanceAttemptedFrame, hardContactValidator: { [self] q, moved in
                #if DEBUG
                SoftBalloon.withProvenanceObservation { provenanceTransformObserver?() }
                if let failure = provenanceReentryFailure { return failure.reason }
                if let rejection = provenanceTransformRejection { return rejection }
                #endif
                let rejection = validateHardContactCandidate(q, moved: moved, for: b, walls: walls)
                return provenanceCallbackFailureReason() ?? rejection
            })
        try checkProvenanceBodyFailures(phase: phase)
    }

    // MARK: - 命令

    private func queueBirth(_ request: QueuedBirth) {
        if ordinaryStagingBatch != nil { ordinaryStagingRequests.append(request) }
        else { spawnQueue.append(request) }
    }
    /// All requests are staged until their closing fence. Nothing below marks old
    /// bodies for removal until capacity and every request's real topology pass.
    private func finishOrdinaryBirthPreflight(fence: UInt64) throws {
        guard let batch = ordinaryStagingBatch else { return }
        if let plan = selectedColdRestorePlan {
            try finishSelectedColdBirthPreflight(batch, plan: plan)
            return
        }
        let requests = ordinaryStagingRequests
        defer { ordinaryStagingBatch = nil; ordinaryStagingRequests = []; ordinaryStagingInvalid = false }
        func reject(_ phase: Ordinary1xBirthProgress.Phase) {
            ordinaryPublishedProgress = Ordinary1xBirthProgress(batch: batch, phase: phase,
                appliedPublication: ordinaryPublication, completedPublication: ordinaryPublication)
        }
        guard batch.revision == fence, batch.requestedCount >= 0,
              requests.count == batch.requestedCount, !ordinaryStagingInvalid else { reject(.rejectedInvalidRequest); return }
        if !batch.replaceAll, ordinaryActiveProgress.map({ !$0.phase.terminal }) == true { reject(.rejectedBusy); return }
        let required = batch.replaceAll ? requests.count : balloons.count + spawnQueue.count + requests.count
        guard required <= settings.maxBalloonCount else { reject(.rejectedCapacity); return }
        for (shape, _, _, state) in requests {
            guard meshes[shape] != nil, let state,
                  state.position.x.isFinite, state.position.y.isFinite,
                  let scale = state.sizeScale, let multiplier = state.sizeMultiplier,
                  Ordinary1xSizeContract.admits(scale: scale, multiplier: multiplier),
                  let softness = state.neckSoftnessDefault, softness.isFinite, (0...100).contains(softness),
                  (batch.purpose == .archive) == (state.origin == .archive) else { reject(.rejectedInvalidRequest); return }
            if state.ordinaryMaterialArchive != nil {
                provenancePhase = "birth_preflight_material"; provenanceBodyID = nil; provenanceBody = nil
            }
            if state.origin != .archive, case .authenticatedLocalNeck = birthMaterialPolicies[shape] {
                provenancePhase = "birth_preflight_material"; provenanceBodyID = nil; provenanceBody = nil
            }
            _ = try validateMaterialBirth(shape: shape, sizeScale: scale, restore: state)
        }
        // No temporary topology owner exists until every identity/control passes.
        for (shape, _, _, state) in requests {
            guard let state, let scale = state.sizeScale else { reject(.rejectedInvalidRequest); return }
            let materialPolicy = try validateMaterialBirth(shape: shape, sizeScale: scale, restore: state)
            if state.origin == .archive {
                // Preserve the legacy missing-inventory refusal before any owner construction.
                guard state.ordinaryFluidArchive != nil || state.ordinaryGasArchive != nil else {
                    reject(.rejectedInvalidRequest); return
                }
                let (_, gas) = try makeBodyGas(shape: shape, sizeScale: scale, law: law,
                                           initialSpecies: nextGas.isLiquid ? .air : nextGas, materialPolicy: materialPolicy,
                                           localNeckSoftness: state.neckSoftnessOverride ?? state.neckSoftnessDefault ?? settings.neckSoftnessDefault(for: shape.rawValue),
                                           observeConstruction: state.ordinaryFluidArchive == nil, selectDryReference: false)
                if let fluid = state.ordinaryFluidArchive {
                    guard state.ordinaryGasArchive == nil, fluidStartupContext?.batch == batch,
                          fluidStartupContext?.phase == .restoring else { reject(.rejectedInvalidRequest); return }
                    try Ordinary1xFluidArchive.validateRuntimeRegistry()
                    try fluid.validate(regionCount: gas.mixtures.count, actualChambers: gas.chamberIndices)
                } else {
                    guard let archive = state.ordinaryGasArchive else { reject(.rejectedInvalidRequest); return }
                    do { try archive.validate(regionCount: gas.mixtures.count, actualChambers: gas.chamberIndices) }
                    catch { reject(.rejectedInvalidRequest); return }
                }
            }
        }
        let retired = batch.replaceAll ? balloons.map(\.id) : []
        if batch.replaceAll {
            // Explicit replacement supersedes old pending births only after preflight.
            spawnQueue.removeAll()
            for id in retired { try apply(.removeBalloon(id: id)) }
        }
        let phase: Ordinary1xBirthProgress.Phase = retired.isEmpty ? .spawning : .acceptedWaitingForRetirement
        let progress = Ordinary1xBirthProgress(batch: batch, phase: phase, retiredIDs: retired,
                                             appliedPublication: ordinaryPublication)
        ordinaryActiveProgress = progress; ordinaryPublishedProgress = progress
        for (ordinal, request) in requests.enumerated() {
            var state = request.3!
            state.ordinaryBatchRevision = batch.revision; state.ordinaryRequestOrdinal = ordinal
            spawnQueue.append((request.0, request.1, request.2, state))
        }
        advanceOrdinaryBirthProgress()
    }
    private func publishOrdinaryProgress(_ progress: Ordinary1xBirthProgress) {
        ordinaryActiveProgress = progress
        if ordinaryPublishedProgress?.batch.revision == progress.batch.revision { ordinaryPublishedProgress = progress }
    }
    private func advanceOrdinaryBirthProgress() {
        guard var progress = ordinaryActiveProgress, !progress.phase.terminal else { return }
        let alive = Set(balloons.map(\.id))
        if progress.phase == .acceptedWaitingForRetirement {
            guard Set(progress.retiredIDs).isDisjoint(with: alive) else { return }
            progress.phase = .spawning
        }
        if progress.results.count == progress.batch.requestedCount {
            progress.phase = .succeeded; progress.completedPublication = ordinaryPublication
        }
        publishOrdinaryProgress(progress)
    }
    private func recordOrdinaryBirth(revision: UInt64, ordinal: Int, id: BalloonID) {
        guard var progress = ordinaryActiveProgress, progress.batch.revision == revision,
              !progress.phase.terminal else { return }
        guard !progress.results.contains(where: { $0.ordinal == ordinal || $0.id == id }) else {
            failOrdinaryBirth(revision: revision); return
        }
        progress.results.append(Ordinary1xBirthResult(ordinal: ordinal, id: id))
        publishOrdinaryProgress(progress); advanceOrdinaryBirthProgress()
    }
    private func failOrdinaryBirth(revision: UInt64) {
        guard var progress = ordinaryActiveProgress, progress.batch.revision == revision,
              !progress.phase.terminal else { return }
        progress.phase = .failedBirth; progress.completedPublication = ordinaryPublication
        publishOrdinaryProgress(progress)
        spawnQueue.removeAll { $0.3?.ordinaryBatchRevision == revision }
    }

    private func recordOrdinaryConnection(connectionID: Int? = nil, sharedMembers: [BalloonID]? = nil) {
        guard var receipt = ordinaryStagingConnections else { return }
        receipt.results.append(Ordinary1xConnectionResult(ordinal: receipt.results.count,
            connectionID: connectionID, sharedMembers: sharedMembers))
        ordinaryStagingConnections = receipt
    }

    private func apply(_ command: WorldCommand) throws {
        if let discarded = ordinaryDiscardedBatchRevision {
            switch command {
            case let .ordinaryCommandFence(revision) where revision == discarded:
                ordinaryDiscardedBatchRevision = nil
                // A duplicate envelope may close the already staged original, without replaying its requests.
                guard ordinaryStagingBatch?.revision == revision || ordinaryStagingConnections?.revision == revision else { return }
            case let .ordinaryBeginBirthBatch(batch) where batch.revision > ordinaryAppliedCommandRevision
                && ordinaryStagingBatch == nil && ordinaryStagingConnections == nil:
                ordinaryDiscardedBatchRevision = nil
            case let .ordinaryBeginConnectionBatch(revision, _) where revision > ordinaryAppliedCommandRevision
                && ordinaryStagingBatch == nil && ordinaryStagingConnections == nil:
                ordinaryDiscardedBatchRevision = nil
            case let .ordinaryCommandFence(revision) where revision > ordinaryAppliedCommandRevision
                && ordinaryStagingBatch == nil && ordinaryStagingConnections == nil:
                ordinaryDiscardedBatchRevision = nil
            default: return
            }
        }
        switch command {
        case let .ordinaryBeginBirthBatch(batch):
            guard batch.revision > ordinaryAppliedCommandRevision,
                  ordinaryStagingBatch == nil, ordinaryStagingConnections == nil else {
                ordinaryDiscardedBatchRevision = batch.revision; return
            }
            ordinaryStagingBatch = batch; ordinaryStagingRequests = []; ordinaryStagingInvalid = false
        case let .ordinaryBeginConnectionBatch(revision, requestedCount):
            guard revision > ordinaryAppliedCommandRevision,
                  ordinaryStagingBatch == nil, ordinaryStagingConnections == nil else {
                ordinaryDiscardedBatchRevision = revision; return
            }
            ordinaryStagingConnections = Ordinary1xConnectionReceipt(revision: revision, requestedCount: requestedCount)
        case let .ordinaryCommandFence(revision):
            guard revision > ordinaryAppliedCommandRevision else { return }
            if let staged = ordinaryStagingBatch { guard staged.revision == revision else { return } }
            if let staged = ordinaryStagingConnections { guard staged.revision == revision else { return } }
            try finishOrdinaryBirthPreflight(fence: revision)
            if var receipt = ordinaryStagingConnections {
                if receipt.revision == revision {
                    receipt.completedPublication = ordinaryPublication; ordinaryConnectionReceipt = receipt
                }
                ordinaryStagingConnections = nil
            }
            ordinaryAppliedCommandRevision = revision
        case let .addBalloon(shape, color, decor, count):
            for _ in 0..<max(count, 0) { queueBirth((shape, color, decor, nil)) }
        case let .positionedBirth(shape, color, decor, placement):
            guard placement.position.x.isFinite, placement.position.y.isFinite,
                  placement.neckSoftnessDefault.isFinite, placement.initialFill.isFinite, placement.initialFill >= 0,
                  Ordinary1xSizeContract.admits(scale: placement.sizeScale, multiplier: 1) else {
                ordinaryStagingInvalid = ordinaryStagingBatch != nil
                NSLog("Positioned birth rejected: invalid placement/preferences"); return
            }
            queueBirth((shape, color, decor, RestoreState(position: placement.position,
                fill: placement.initialFill, species: .air, tied: true, autoInflating: false, layer: placement.layer,
                layerIsExplicit: false, neckSoftnessDefault: placement.neckSoftnessDefault,
                sizeScale: placement.sizeScale, sizeMultiplier: 1, origin: .positionedBirth)))
        case let .restoreBalloon(shape, color, position, fill, species, tied, autoInflating, layer, decor,
                                 layerIsExplicit, retreatDisabled, neckSoftnessOverride, neckSoftnessDefault, sizeScale,
                                 sizeMultiplier, ordinaryGasArchive, ordinaryMaterialArchive, ordinaryFluidArchive):
            queueBirth((shape, color, decor, RestoreState(position: position, fill: fill, species: species,
                                                          tied: tied, autoInflating: autoInflating, layer: layer,
                                                          layerIsExplicit: layerIsExplicit,
                                                          retreatDisabled: retreatDisabled,
                                                          neckSoftnessOverride: neckSoftnessOverride,
                                                          neckSoftnessDefault: neckSoftnessDefault,
                                                          sizeScale: sizeScale,
                                                          sizeMultiplier: sizeMultiplier,
                                                          ordinaryGasArchive: ordinaryGasArchive,
                                                          ordinaryMaterialArchive: ordinaryMaterialArchive,
                                                          ordinaryFluidArchive: ordinaryFluidArchive)))
        case let .removeBalloon(id):
            if let b = instance(id) {
                b.isRemoving = true
                b.isSelected = false
                releaseAttachments(of: id)
            }
        case let .inflate(id, mode, cursor):
            if let b = instance(id), !b.isRemoving { try inflate(b, mode: mode, cursor: cursor) }
        case let .setGas(id, species):
            if let b = instance(id), !b.isRemoving {
                try b.gas.replaceGasChecked(with: species, env: currentEnvironment, tensionScale: currentOptions().tensionScale)
            }
        case let .setNextGas(species):
            nextGas = species
            // Existing pumps use the current inlet for future work; keep their
            // installed mixture and scheduled transfers. Water auto-fill is
            // not an admitted operation for this runtime.
            if sharedWetReferenceBirths && !species.isLiquid {
                for b in balloons where b.body.runtimeBackend == .reference && b.gas.autoInflateEnabled {
                    b.gas.autoInflateSpecies = species
                }
            }
        case let .inflateHoldBegin(id, deflate, cursor):
            if let balloon = instance(id), !balloon.isRemoving { inflateHold = (id, deflate, cursor) }
        case let .inflateHoldSet(deflate):
            if var h = inflateHold { h.deflate = deflate; inflateHold = h }
        case .inflateHoldEnd:
            inflateHold = nil
        case let .autoInflate(id, on):
            if let b = instance(id), !b.isRemoving {
                // Like a manual puff, starting a pump below standard respects auto-tie.
                // Once running, let the user deliberately open the nozzle and vent.
                if on, !b.gas.autoInflateEnabled, settings.autoTieOnInflate, !b.body.isTied,
                   settings.autoInflateRate > 0, currentEnvironment.pressure > 0, b.gas.needsStandardTopUp {
                    b.body.isTied = true
                    b.autoUntieArmed = false
                }
                b.gas.autoInflateEnabled = on
                // Turning off a pump must not install the next manual-fill substance.
                if on { b.gas.autoInflateSpecies = nextGas }
            }
        case let .openNozzle(id):
            if let b = instance(id), !b.isRemoving { b.body.isTied = false }
        case let .tieNozzle(id):
            if let b = instance(id), !b.isRemoving { b.body.isTied = true }
        case let .surfaceForceBegin(id, point, mode, boosted):
            if let b = instance(id), !b.isRemoving {
                var state = SurfaceForceState(balloonID: id, mode: mode, worldPoint: point,
                                              boosted: boosted, origin: point)
                // Capture the clicked material before a queued Move can change the cursor.
                // The original normal style keeps this material patch; cursor style follows Move.
                state.patch = makeSurfacePatch(body: b.body, worldPoint: point)
                state.clickedPatch = state.patch
                if let first = state.patch.first?.0, let last = state.patch.last?.0 {
                    let (start, end) = state.patch.count == 1 ? (b.body.prevVertex[first], b.body.nextVertex[first]) : (first, last)
                    let chord = b.body.solverPositions[end] - b.body.solverPositions[start]
                    // Contours are oriented with material to their left, including hole rims.
                    let outward = Vector2(x: chord.y, y: -chord.x).normalized(or: .zero)
                    state.originOutward = outward
                    if outward != .zero, let center = state.patch.first(where: { $0.1 == 1 })?.0 {
                        let inward = outward * -1
                        let rayStart = b.body.solverPositions[center] + inward * 1e-6
                        if let exit = ContactSolver.rayExit(from: rayStart, along: inward,
                            edges: Array(0..<b.body.vertexCount), on: b.body) {
                            let pressDepth = max(0, (point - rayStart).dot(inward))
                            state.inwardPatchReach = min(state.inwardPatchReach, max(0, exit.distance * 0.5 - pressDepth))
                        }
                    }
                }
                state.heldBodyReference = b.body.solverPositions
                let bodyMasses = b.body.solverMasses
                let bodyTotal = bodyMasses.reduce(0,+)
                state.heldBodyWeights = bodyTotal > 0 ? bodyMasses.map { $0 / bodyTotal }
                    : Array(repeating: 1.0 / Double(b.body.vertexCount), count: b.body.vertexCount)
                surfaceForce = state
                // Reuse the existing bounded grab spring for the whole body,
                // not the clicked skin. Capture before temporary hand mass.
                if grab?.balloonID == id {
                    let masses = b.body.solverMasses
                    let total = masses.reduce(0, +)
                    let weights = total > 0 ? masses.map { $0 / total }
                        : Array(repeating: 1.0 / Double(b.body.vertexCount), count: b.body.vertexCount)
                    let anchor = SoftAnchor(weights: weights)
                    grab = PointAttachment(balloonID: id, kind: .grab, anchor: anchor,
                        target: anchor.position(in: b.body))
                    grabTargetVelocity = .zero
                    lastGrabTarget = nil
                }
                applyHandMass(body: b.body, patch: state.patch)
            }
        case let .surfaceForceMove(point):
            if var state = surfaceForce {
                let previousPoint = state.worldPoint
                state.worldPoint = point
                if settings.surfaceGestureStyle == .cursorPull, let b = instance(state.balloonID) {
                    retargetCursorPullPatch(body: b.body, state: &state, previousPoint: previousPoint)
                    applyHandMass(body: b.body, patch: state.patch)
                }
                surfaceForce = state
            }
        case let .surfaceForceSet(mode, boosted):
            // 只换方向与力度：受力面、斜坡进度、参考半径都保留（决策85）
            surfaceForce?.mode = mode
            surfaceForce?.boosted = boosted
        case .surfaceForceEnd:
            pressureForce.end()
            if let state = surfaceForce, let b = instance(state.balloonID) { b.body.extraVertexMass = [] }
            // 球皮外力那条路径按下时也会发`grabBegin`（`InputRouter`），所以这里同样要还层级
            if let state = surfaceForce { restoreGrabPromotedLayer(state.balloonID) }
            surfaceForce = nil
        case let .grabBegin(id, point):
            pressureForce.end()
            grabSpinReference = nil
            if let b = instance(id), !b.isRemoving {
                if !isPaused { pressureForce.begin(target: id) }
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
                // Modes 1 and 2: the hand holds the material it touched where it is (as `.pin` does)
                // and moves it with the cursor; it does not first pull the grip onto the click.
                switch PhysicsWorld.grabHoldsTouchedPoint {
                case 1:
                    let anchor = SoftAnchor.makeHolding(balloon: b.body, worldPoint: point,
                        bySkinLength: PhysicsWorld.grabGripBySkinLength).anchor
                    grab = PointAttachment(balloonID: id, kind: .grab, anchor: anchor, target: anchor.position(in: b.body))
                case 2:
                    let anchor = SoftAnchor.make(balloon: b.body, worldPoint: point, bySkinLength: PhysicsWorld.grabGripBySkinLength)
                    grab = PointAttachment(balloonID: id, kind: .grab, anchor: anchor, target: anchor.position(in: b.body))
                default:
                    grab = PointAttachment(balloonID: id, kind: .grab, anchor: SoftAnchor.make(balloon: b.body, worldPoint: point), target: point)
                }
                grabTargetVelocity = .zero
                lastGrabTarget = point
                b.body.grabBrakeState = 1.0
            }
        case let .grabMove(point):
            // Command cursor motion belongs to the local patch, not the body hold.
            if let state = surfaceForce, grab?.balloonID == state.balloonID { break }
            if let last = lastGrabTarget, lastFrameDuration > 0 {
                grabTargetVelocity = (point - last) * (1.0 / lastFrameDuration)
            }
            if PhysicsWorld.grabHoldsTouchedPoint != 0, let last = lastGrabTarget, let g = grab {
                // Move the held material by the cursor's motion (it started where it was).
                grab?.target = g.target + (point - last)
            } else {
                grab?.target = point
            }
            lastGrabTarget = point
        case .grabEnd:
            // 松手要把动量交还给气球（需求方2026-09-16「让用户可以把气球丢出去，然后让空气阻力do the work」）：
            // 抓取是位置约束，快速拖动时超过单步上限的部分按搬运处理、不进速度回算，
            // 因此松手瞬间气球的速度几乎是零，观感是直接垂直掉下去。
            if let g = grab, let b = instance(g.balloonID), !PhysicsWorld.grabSpringEnabled {
                let throwSpeed = Swift.min(grabTargetVelocity.length, PhysicsWorld.maxThrowSpeed)
                if throwSpeed > 1e-6 {
                    let target = grabTargetVelocity * (throwSpeed / grabTargetVelocity.length)
                    let delta = target - b.body.solverCenterVelocity
                    for i in 0..<b.body.vertexCount {
                        b.body.setVertex(i, velocity: b.body.solverVelocities[i] + delta)
                    }
                }
            }
            if let g = grab { restoreGrabPromotedLayer(g.balloonID) }
            grab = nil
        case let .dragBegin(id, point):
            if let b = instance(id), !b.isRemoving {
                drag = (id, SoftAnchor.make(balloon: b.body, worldPoint: point), point, nil)
            }
        case let .dragMove(point):
            drag?.target = point
        case .dragEnd:
            drag = nil
        case let .pin(id, point):
            if let b = instance(id), !b.isRemoving {
                // The point picks the membrane that is held (Gaussian weights around it). The anchor,
                // a weighted mean of outline vertices, is not the point itself (inside the body it lies
                // tens of mm away), so holding it AT the point pulled the body over when pinned. A pin
                // fixes the balloon where it is (Q23): hold the touched material at its own position.
                let anchor = SoftAnchor.make(balloon: b.body, worldPoint: point)
                let target = PhysicsWorld.pinHoldsTouchedMaterial ? anchor.position(in: b.body) : point
                pins[id] = PointAttachment(balloonID: id, kind: .pin, anchor: anchor, target: target)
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
            let before = nextBandID; connectBalloons(idA, idB)
            recordOrdinaryConnection(connectionID: nextBandID == before + 1 ? before : nil)
        case let .connectToWindow(id, windowID, localPoint):
            let before = nextBandID; connectToWindow(id, windowID: windowID, localPoint: localPoint)
            recordOrdinaryConnection(connectionID: nextBandID == before + 1 ? before : nil)
        case let .connectToWindowEdge(id, windowID, anchor):
            let before = nextBandID; connectToWindowEdge(id, windowID: windowID, anchor: anchor)
            recordOrdinaryConnection(connectionID: nextBandID == before + 1 ? before : nil)
        case let .reconnectConnectionToWindowEdge(connectionID, windowID, anchor):
            reconnectConnectionToWindowEdge(connectionID, windowID: windowID, anchor: anchor)
        case let .bindForever(ids):
            bindForever(ids)
            let members = sharedNodes.first { Set($0.members) == Set(ids) }?.members.sorted()
            recordOrdinaryConnection(sharedMembers: members)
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
            if disabled && b.retreat.isRetreated && !b.retreat.isManualOnce && pins[id] == nil {
                b.retreat.reset()
                returnToNormal(b)
            }
        case let .setColor(id, color):
            if let b = instance(id), !b.isRemoving { b.color = color }
        case let .setNeckSoftnessOverride(id, value):
            guard let b = instance(id), !b.isRemoving else { break }
            if let value, !value.isFinite { break }
            let normalized = value.map { min(max($0, 0), 100) }
            if b.body.localNeckMaterialIdentity != nil {
                guard let commandThread = localMaterialCommandThread else {
                    throw LocalNeckMaterialRecipe.Failure.unsupportedControl("local softness outside World commands")
                }
                try b.body.setLocalNeckSoftness(normalized ?? b.neckSoftnessDefault,
                    options: currentOptions(), commandThread: commandThread)
            }
            // Publish metadata only after the mechanical owner accepted the value.
            b.neckSoftnessOverride = normalized
        case let .setSizeMultiplier(id, value):
            if let b = instance(id), !b.isRemoving { try resize(b, multiplier: value) }
        case let .setDecor(id, decor):
            // IF-8：只透传，不解析、不校验（下标越界或配置已改时渲染侧自己退回「没有图案」）。
            if let b = instance(id), !b.isRemoving { b.decor = decor }
        case let .applySettings(newSettings):
            if balloons.contains(where: { $0.body.localNeckMaterialIdentity != nil }),
               !newSettings.softness.isFinite || !(0...100).contains(newSettings.softness) {
                throw LocalNeckMaterialRecipe.Failure.unsupportedControl("global softness outside ordinary range")
            }
            let previousSoftnessTarget=environment.softness.to
            try updateSettings(newSettings)
        case let .setOverloaded(overloaded):
            hostIsOverloaded = overloaded
        case let .registerMesh(asset):
            if let shape = BalloonShape(rawValue: asset.shape) { meshes[shape] = asset }
        case .pause:
            isPaused = true
        case .resume:
            isPaused = false
        case let .selectionChanged(ids):
            let set = Set(ids)
            for b in balloons { b.isSelected = !b.isRemoving && set.contains(b.id) }
        }
    }

    /// 设置整包更新（经`WorldCommand.applySettings`）：环境类字段变化触发过渡，其余立即生效。
    private func updateSettings(_ newSettings: PhysicsSettings) throws {
        if newSettings == settings { return }
        let needsTransition = newSettings.needsEnvironmentTransition(from: settings)
        let previousCustomGases = settings.customGases
        let molarMassChanged = newSettings.gasMolarMass != settings.gasMolarMass
        let surfaceStyleChanged = newSettings.surfaceGestureStyle != settings.surfaceGestureStyle
        if newSettings.effectiveHandRotationOptions.allowSpinWhileGrabbed != settings.effectiveHandRotationOptions.allowSpinWhileGrabbed {
            grabSpinReference = nil
        }
        if newSettings.effectiveHandRotationOptions.allowRotationWhileMoving != settings.effectiveHandRotationOptions.allowRotationWhileMoving {
            drag?.orientationReference = nil
        }
        settings = newSettings
        if surfaceStyleChanged, var state = surfaceForce, let body = instance(state.balloonID)?.body {
            switch settings.surfaceGestureStyle {
            case .normalPress:
                state.inwardContact = nil
                state.patch = state.clickedPatch
            case .cursorPull:
                let previousPoint = state.origin ?? state.worldPoint
                retargetCursorPullPatch(body: body, state: &state, previousPoint: previousPoint)
            }
            state.referenceRadius = nil
            applyHandMass(body: body, patch: state.patch)
            surfaceForce = state
        }
        // 球皮拉伸性质与气体摩尔质量（决策159）：律只对之后出生的气球生效，摩尔质量立刻生效
        law = newSettings.latex.law
        // 先同步注册表再同步覆盖表（IF-5）：覆盖表的setter会按注册表重算摩尔质量缓存
        if sharedWetReferenceBirths && runtimeBackend == .ownedProduction {
            if newSettings.customGases != previousCustomGases {
                let local = try worldGasCatalog(for: newSettings)
                for b in balloons { try b.gas.bindGasCatalog(local, overrides: newSettings.gasMolarMass) }
            } else if molarMassChanged {
                for b in balloons { try b.gas.setFixedSlotMolarMassOverrides(newSettings.gasMolarMass) }
            }
            if !checkpointAcceptsNextGas(nextGas) { nextGas = .air }
        } else {
            GasSpecies.registerCustomGases(newSettings.customGases)
            GasSpecies.molarMassOverride = newSettings.gasMolarMass
            if !GasSpecies.isRegistered(nextGas.rawValue) { nextGas = .air }
        }
        if needsTransition { environment.retarget(settings: newSettings) }
    }

    /// 这只气球该受哪组边界墙约束：多显示器且非「广域」时按质心归属到最近的显示器。
    /// Called on the world queue, against the last accepted layout. A zero-screen
    /// snapshot or a reordering of the same displays isn't a removal.
    public func didLoseDisplay(in displays: [DisplayRegion]) -> Bool {
        !displays.isEmpty && lastObstacles.displays.contains { prior in
            !displays.contains { $0.id == prior.id }
        }
    }

    /// Losing a screen changes the workspace, not the forces between attached bodies.
    private func rehomeAfterDisplayRemoval(on obstacles: ObstacleSnapshot, from priorDisplays: [DisplayRegion]) throws {
        var anchored = Set(pins.keys)
        for band in rubberBands {
            anchored.insert(band.balloonA)
            if case .balloon(let other) = band.endpoint { anchored.insert(other) }
        }
        for node in sharedNodes { anchored.formUnion(node.members) }
        try rehomeStrandedBalloons(on: obstacles, from: priorDisplays, preserving: anchored)
        try rehomeStrandedRopeGroups(on: obstacles, from: priorDisplays)
    }

    private func rehomeStrandedBalloons(on obstacles: ObstacleSnapshot, from priorDisplays: [DisplayRegion],
                                       preserving anchoredBodies: Set<BalloonID>) throws {
        let displays = obstacles.displays
        for (index, balloon) in balloons.enumerated()
            where !balloon.isRemoving && balloon.body.runtimeBackend == .reference
                && !anchoredBodies.contains(balloon.id) {
            let box = balloon.body.solverBoundingBox
            guard !displays.contains(where: { $0.frame.intersects(box) }),
                  let source = priorDisplays.first(where: { $0.frame.contains(box.center) }),
                  !displays.contains(where: { $0.id == source.id }) else { continue }
            // Keep the relative screen position where it fits, then use the
            // same scene placement as restoring a balloon. Never change its layer.
            func distance(to display: DisplayRegion) -> Double {
                let frame = display.frame
                let dx = max(frame.minX - box.center.x, 0, box.center.x - frame.maxX)
                let dy = max(frame.minY - box.center.y, 0, box.center.y - frame.maxY)
                return dx * dx + dy * dy
            }
            guard let destination = displays.min(by: { distance(to: $0) < distance(to: $1) }) else { continue }
            let frame = destination.frame
            let center = balloon.body.solverCentroid
            let preferred = Vector2(
                x: frame.minX + (center.x - source.frame.minX) / source.frame.width * frame.width,
                y: frame.minY + (center.y - source.frame.minY) / source.frame.height * frame.height)
            let relativeBounds = BoardRect(x: box.minX - center.x, y: box.minY - center.y,
                                           width: box.width, height: box.height)
            let occupied = balloons.filter { $0 !== balloon && !$0.isRemoving && $0.layer == balloon.layer }
                .map { $0.body.solverBoundingBox }
            let placement = BalloonStartupPlacement.choose(bounds: relativeBounds, preferred: preferred,
                layer: balloon.layer, layerIsExplicit: true, retreatDisabled: balloon.retreatDisabled,
                displays: displays, windows: obstacles.windows, occupied: occupied, index: index)
            guard placement.fits else { continue }
            try balloon.body.translateAfterDisplayRemoval(by: placement.position - center)
        }
    }

    /// An ordinary connecting rope supplies no fixed point in desktop space.
    /// Restore a wholly stranded component as one pose, never by pulling its
    /// members one at a time to the remaining screen.
    private func rehomeStrandedRopeGroups(on obstacles: ObstacleSnapshot, from priorDisplays: [DisplayRegion]) throws {
        let peerBands = rubberBands.compactMap { band -> (RubberBand, BalloonID)? in
            if case let .balloon(other) = band.endpoint { return (band, other) }
            return nil
        }
        guard !peerBands.isEmpty else { return }

        var fixed = Set(pins.keys)
        for node in sharedNodes { fixed.formUnion(node.members) }
        for band in rubberBands {
            if case .window = band.endpoint { fixed.insert(band.balloonA) }
        }
        var neighbors: [BalloonID: [BalloonID]] = [:]
        for (band, other) in peerBands {
            neighbors[band.balloonA, default: []].append(other)
            neighbors[other, default: []].append(band.balloonA)
        }
        var remaining = Set(neighbors.keys)
        let displays = obstacles.displays
        let removed = priorDisplays.filter { past in !displays.contains { $0.id == past.id } }
        for (index, start) in balloons.enumerated() where remaining.remove(start.id) != nil {
            var members = [start.id]
            var cursor = 0
            while cursor < members.count {
                for peer in neighbors[members[cursor], default: []] where remaining.remove(peer) != nil {
                    members.append(peer)
                }
                cursor += 1
            }
            guard fixed.isDisjoint(with: members) else { continue }
            let group = members.compactMap { instance($0) }
            guard group.count == members.count,
                  group.allSatisfy({ !$0.isRemoving && $0.body.runtimeBackend == .reference }) else { continue }
            let bodyBounds = group.map { $0.body.solverBoundingBox }
            guard bodyBounds.allSatisfy({ box in !displays.contains { $0.frame.intersects(box) } }),
                  let source = removed.first(where: { old in bodyBounds.allSatisfy { old.frame.contains($0.center) } })
            else { continue }

            let inside = Set(members)
            let bands = peerBands.lazy.filter { inside.contains($0.0.balloonA) }.map(\.0)
            var loX = bodyBounds.map(\.minX).min()!, hiX = bodyBounds.map(\.maxX).max()!
            var loY = bodyBounds.map(\.minY).min()!, hiY = bodyBounds.map(\.maxY).max()!
            for band in bands {
                let points = materialRopes[band.id]?.positions ?? chains[band.id]?.beads ?? []
                for p in points {
                    loX = min(loX, p.x); hiX = max(hiX, p.x)
                    loY = min(loY, p.y); hiY = max(hiY, p.y)
                }
            }
            let bounds = BoardRect(x: loX, y: loY, width: hiX - loX, height: hiY - loY)
            let center = bounds.center
            func distance(_ screen: DisplayRegion) -> Double {
                let frame = screen.frame
                let dx = max(frame.minX - center.x, 0, center.x - frame.maxX)
                let dy = max(frame.minY - center.y, 0, center.y - frame.maxY)
                return dx * dx + dy * dy
            }
            guard let destination = displays.min(by: { distance($0) < distance($1) }) else { continue }
            let frame = destination.frame
            let preferred = Vector2(
                x: frame.minX + (center.x - source.frame.minX) / source.frame.width * frame.width,
                y: frame.minY + (center.y - source.frame.minY) / source.frame.height * frame.height)
            let layers = Set(group.map(\.layer))
            // Reuse the real placement geometry with obstruction by any occupied group layer.
            let occupied = balloons.filter { !inside.contains($0.id) && !$0.isRemoving && layers.contains($0.layer) }
                .map { $0.body.solverBoundingBox }
                + obstacles.windows.filter { $0.blocksAllBalloonLayers || layers.contains($0.layer) }.map(\.frame)
            let placement = BalloonStartupPlacement.choose(bounds: bounds, preferred: preferred - center,
                layer: start.layer, layerIsExplicit: true, retreatDisabled: start.retreatDisabled,
                displays: displays, windows: [], occupied: occupied, index: index)
            guard placement.fits else { continue }
            for balloon in group { try balloon.body.translateAfterDisplayRemoval(by: placement.position) }
            for band in bands {
                materialRopes[band.id]?.translateAfterDisplayRemoval(by: placement.position)
                chains[band.id]?.translateAfterDisplayRemoval(by: placement.position)
            }
        }
    }

    private func wallsFor(_ b: BalloonInstance) -> [HalfPlaneWall] {
        guard let index = displayWallIndex(for: b.body.solverCentroid) else { return frameWalls }
        return wallsAtConnectedLedge(frameWallsPerDisplay[index], displayIndex: index,
                                     bodyBounds: b.body.solverBoundingBox)
    }

    private func wallsAtConnectedLedge(_ walls: [HalfPlaneWall], displayIndex: Int,
                                       bodyBounds: @autoclosure () -> BoardRect) -> [HalfPlaneWall] {
        guard settings.boundaryMode == .connected, walls.count < 4 else { return walls }
        let box = bodyBounds()
        let display = lastObstacles.displays[displayIndex].frame
        guard box.minX < display.minX || box.maxX > display.maxX
            || box.minY < display.minY || box.maxY > display.maxY else { return walls }
        // A wall is still solid when none of the skin's tangential extent
        // reaches the real opening. Do not wall off the shared seam itself.
        var resolved = walls
        for opening in Self.commandDisplayEdgeOpenings(displayIndex: displayIndex, displays: lastObstacles.displays) {
            var wall = opening.wall
            let nx = wall.normal.x, ny = wall.normal.y
            let support = nx * (nx > 0 ? box.minX : box.maxX) + ny * (ny > 0 ? box.minY : box.maxY)
            guard support < wall.offset else { continue }
            let tangent = nx == 0 ? box.minX...box.maxX : box.minY...box.maxY
            if !opening.spans.contains(where: { $0.overlaps(tangent) }) {
                wall.friction = settings.windowFriction
                resolved.append(wall)
            }
        }
        return resolved
    }

    private func wallsForPosition(_ c: Vector2) -> [HalfPlaneWall] {
        guard let index = displayWallIndex(for: c) else { return frameWalls }
        return frameWallsPerDisplay[index]
    }

    private func displayWallIndex(for c: Vector2) -> Int? {
        displayWallIndex(for: c, displays: frameWallsPerDisplay.count)
    }

    /// 质心归属的显示器（离质心最近的那块），`displays`是逐屏墙组的个数；只有一组时不分屏。
    private func displayWallIndex(for c: Vector2, displays count: Int) -> Int? {
        guard count > 1 else { return nil }
        var best = 0
        var bestDistance = Double.infinity
        for (i, d) in lastObstacles.displays.enumerated() {
            let dx = max(d.frame.minX - c.x, 0, c.x - d.frame.maxX)
            let dy = max(d.frame.minY - c.y, 0, c.y - d.frame.maxY)
            let distance = dx * dx + dy * dy
            if distance < bestDistance { bestDistance = distance; best = i }
        }
        return best < count ? best : nil
    }

    /// 边界墙（算法设计5.6的五种多显示器模式），`beginFrame`与硬门上下文共用这一份。
    /// 「广域」用全部显示器的外接矩形；其余模式逐屏建一组墙，气球按质心归属到某一屏。
    /// 「连接」再把「与另一屏相邻且在该方向上有重叠」的那一侧墙去掉，等价于允许区域取矩形并集。
    /// 单显示器时逐屏与外接矩形完全一致，走同一条路径。
    private func boundaryWalls() -> (walls: [HalfPlaneWall], perDisplay: [[HalfPlaneWall]]) {
        var current: [HalfPlaneWall] = []
        var perDisplay: [[HalfPlaneWall]] = []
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
            if let bounds = lastObstacles.allowedBounds { current = walls(of: bounds) }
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
                perDisplay.append(walls(of: d.frame, dropping: open))
            }
            if perDisplay.count == 1 { current = perDisplay[0] }
        }
        return (current, perDisplay)
    }

    /// 本次采样之后「每个窗口第一次被看到的模拟时刻」（决策173）：新出现的记为现在，已经消失的丢掉。
    /// `beginFrame`把它写回`windowFirstSeen`，硬门上下文只读结果。
    private func windowFirstSeenAfterSample() -> [Int: Double] {
        var firstSeen = windowFirstSeen
        var seenNow = Set<Int>()
        for w in lastObstacles.windows {
            seenNow.insert(w.id)
            if firstSeen[w.id] == nil { firstSeen[w.id] = simTime }
        }
        return firstSeen.filter { seenNow.contains($0.key) }
    }

    /// 窗口本次采样的扫掠位移：只对本tick新出现的矩形变化做扫掠。
    private func sampledWindowMovement(_ w: WindowObstacle) -> Vector2 {
        if let prev = w.previousFrame, lastSeenWindowFrames[w.id] != w.frame { return w.frame.center - prev.center }
        return .zero
    }

    /// 按层统计标准面积填充率，超过`l3FillFraction`的层整层走刚体模式（L3）。
    private func l3FillLayers() -> Set<BalloonLayer> {
        var fill: [BalloonLayer: Double] = [:]
        let regionArea = lastObstacles.displays.reduce(0.0) { $0 + $1.frame.width * $1.frame.height }
        for b in (sleepingDuringStep.isEmpty ? balloons : balloons + sleepingDuringStep) where !b.isRemoving {
            var std = 0.0
            for r in b.body.worldRegionInputs where !r.isThroat { std += r.standardArea }
            fill[b.layer, default: 0] += std
        }
        var layers = Set<BalloonLayer>()
        if regionArea > 0 {
            let fraction = l3FillFractionForTesting ?? PhysicsWorld.l3FillFraction
            for (layer, a) in fill where a / regionArea > fraction { layers.insert(layer) }
        }
        return layers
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
        materialRopes=materialRopes.filter {alive.contains($0.key)}
        if let grip=materialRopeGrip,!rubberBands.contains(grip.band) {materialRopeGrip=nil}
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
        if let chain=materialRopes[band.id] { return chain.positions.dropFirst().dropLast().map {SIMD2(Float($0.x),Float($0.y))} }
        guard let chain = chains[band.id] else { return [] }
        return chain.beads.map { SIMD2(Float($0.x), Float($0.y)) }
    }

    /// 每帧推进全部珠子链（决策150）。放在帧末、子步之外：绳子只由两端锚点驱动，不参与约束求解。
    private func stepRopes(frameDt: Double) {
        guard frameDt > 0, !rubberBands.isEmpty else { return }
        let alive=Set(rubberBands.map(\.id))
        materialRopes=materialRopes.filter {alive.contains($0.key)}
        if let grip=materialRopeGrip,!rubberBands.contains(grip.band) {materialRopeGrip=nil}
        let env = currentEnvironment
        let opts = currentOptions()
        let gravity = opts.gravityEnabled ? env.gravity : .zero
        let retention = opts.velocityRetentionPerSecond
        for band in rubberBands {
            if materialRopes[band.id] != nil {continue}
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

    /// Connected overlapping windows share one contact obstacle, while coverage uses the occupied area.
    private struct NumericalMergedWindowRegion {
        var frame: BoardRect
        var memberIDs: Set<Int>
        var memberFrames: [BoardRect]
        var representativeID: Int { memberIDs.min() ?? 0 }
    }
    private var numericalMergedWindowRegions: [NumericalMergedWindowRegion] = []

    // User-approved simplification: connected overlapping windows are one large
    // rectangular obstacle. Connectivity uses real member rectangles, not empty
    // corners introduced by their bounding box. Share it with coverage and drift.
    private func makeNumericalMergedWindowRegions(_ windows: [WindowObstacle]) -> [NumericalMergedWindowRegion] {
        var remaining=Array(windows.indices),result:[NumericalMergedWindowRegion]=[]
        while let first=remaining.popLast() {
            var members=[first],cursor=0
            while cursor<members.count {
                let a=windows[members[cursor]].frame
                remaining.removeAll { i in
                    let b=windows[i].frame
                    let overlaps=a.minX<=b.maxX && b.minX<=a.maxX && a.minY<=b.maxY && b.minY<=a.maxY
                    if overlaps {members.append(i)}
                    return overlaps
                }
                cursor += 1
            }
            let minX=members.map{windows[$0].frame.minX}.min()!,maxX=members.map{windows[$0].frame.maxX}.max()!
            let minY=members.map{windows[$0].frame.minY}.min()!,maxY=members.map{windows[$0].frame.maxY}.max()!
            result.append(NumericalMergedWindowRegion(frame:BoardRect(x:minX,y:minY,width:maxX-minX,height:maxY-minY),
                memberIDs:Set(members.map{windows[$0].id}),
                memberFrames:members.map{windows[$0].frame}))
        }
        return result.sorted{$0.representativeID<$1.representativeID}
    }
    private func mergedWindowRegion(containing windowID: Int) -> NumericalMergedWindowRegion? {
        numericalMergedWindowRegions.first{$0.memberIDs.contains(windowID)}
    }
    private func windowCoverage(of b: BalloonInstance) -> (coverage: Double, windowID: Int?) {
        let box=b.body.solverBoundingBox,area=box.width*box.height
        guard area>1e-12 else {return (0,nil)}
        var best=0.0,bestID:Int?
        for region in numericalMergedWindowRegions {
            let frame=region.frame
            let x0=max(frame.minX,box.minX),x1=min(frame.maxX,box.maxX)
            let y0=max(frame.minY,box.minY),y1=min(frame.maxY,box.maxY)
            guard x1>x0,y1>y0 else {continue}
            let coveredArea = region.memberFrames.count == 1
                ? (x1-x0)*(y1-y0) : Self.rectUnionArea(region.memberFrames, clippedTo: box)
            let ratio = coveredArea / area
            if ratio>best {best=ratio;bestID=region.representativeID}
        }
        return (best,bestID)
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
        let drawn: BalloonLayer = rng.nextUnitDouble() < settings.behindRetreatChance ? .behind : .front
        // A layer change moves the outline into another contact set at once. If it
        // already overlaps a member of the drawn layer (legal until now: layers do
        // not collide) and the other retreat layer is free, take that one instead.
        guard PhysicsWorld.retreatAvoidsOccupiedLayer else { return drawn }
        let other: BalloonLayer = drawn == .behind ? .front : .behind
        // A zero-probability side is not an alternative. Keep the original draw
        // and let the existing refusal/recovery path handle an occupied allowed side.
        let otherChance = other == .behind ? settings.behindRetreatChance : 1 - settings.behindRetreatChance
        guard otherChance > 0 else { return drawn }
        return overlapsLayer(b, drawn) && !overlapsLayer(b, other) ? other : drawn
    }
    /// Retreat avoids a layer whose member the ball already overlaps (cover7095
    /// frame 999 refusal). Off = previous draw. Changes the front/behind choice.
    public static var retreatAvoidsOccupiedLayer = true
    private func overlapsLayer(_ b: BalloonInstance, _ layer: BalloonLayer) -> Bool {
        let box = b.body.solverBoundingBox
        func inside(_ p: Vector2, _ body: SoftBalloon) -> Bool {
            var hit = false
            for loop in body.loopRanges where pointInPolygon(p, body.solverPositions, Array(loop.start..<(loop.start + loop.count))) { hit.toggle() }
            return hit
        }
        for o in balloons where o !== b && !o.isRemoving && o.layer == layer {
            let ob = o.body.solverBoundingBox
            guard box.minX <= ob.maxX, ob.minX <= box.maxX, box.minY <= ob.maxY, ob.minY <= box.maxY else { continue }
            if b.body.solverPositions.contains(where: { inside($0, o.body) }) ||
                o.body.solverPositions.contains(where: { inside($0, b.body) }) { return true }
        }
        return false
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
    func recoverCollapsedBalloon(_ b: BalloonInstance) throws {
        if runtimeBackend == .ownedProduction && (ContactSolver.materialRunResponseEnabled || b.body.runtimeBackend == .ownedProduction) {throw OwnedRuntimeFailure.unsupportedTransition("collapsed_recovery")}
        provenancePhase = "collapsed_rebuild"; provenanceBodyID = b.id; provenanceBody = b.body
        if runtimeBackend == .ownedProduction && (ContactSolver.materialRunResponseEnabled || b.body.runtimeBackend == .ownedProduction) {throw OwnedRuntimeFailure.unsupportedTransition("implicit_rebuild")}
        try b.body.beginExplicitRebuild(reason: "world_existing_collapsed_reset")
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
        try b.body.sealColdProvenance(reason: "world_existing_collapsed_reset")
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
    private func driftOutOfCover(_ b: BalloonInstance, windowID: Int?, dt: Double) throws {
        guard dt > 0, grab?.balloonID != b.id, drag?.id != b.id else { return }
        guard let wid=windowID,let region=mergedWindowRegion(containing:wid) else {return}
        let frame=region.frame
        let box = b.body.solverBoundingBox
        let c = Vector2(x: box.minX + box.width * 0.5, y: box.minY + box.height * 0.5)
        // 四个方向的脱离距离，取**目标仍在可用区域内**的那些里最短的；目标是让包围盒整体离开窗口矩形。
        // 原来是先取最短、再对「目标出界」整个反向（决策147修正）：窗口铺满整屏时四个方向的目标全都出界，
        // 反向之后既到不了任何出口、又保留着另一条轴算出来的距离，等于每帧把球往回按。
        // 实测窗口盖住屏幕96%时，抛出的球前进103 mm就停死在1.60 m不动、y在706到729 mm之间来回抖。
        // 一个可达方向都没有说明它是真被困住了，这时什么都不做，让它按自己的惯性飞。
        let left = c.x - (frame.minX - box.width * 0.5)
        let right = (frame.maxX + box.width * 0.5) - c.x
        let down = c.y - (frame.minY - box.height * 0.5)
        let up = (frame.maxY + box.height * 0.5) - c.y
        let bounds = lastObstacles.allowedBounds
        var dir = Vector2.zero
        var best = Double.infinity
        for (d, v) in [(left, Vector2(x: -1, y: 0)), (right, Vector2(x: 1, y: 0)),
                       (down, Vector2(x: 0, y: -1)), (up, Vector2(x: 0, y: 1))] where d > 0 && d < best {
            if let bounds {
                let translation=v*d
                if box.minX+translation.x < bounds.minX || box.maxX+translation.x > bounds.maxX
                    || box.minY+translation.y < bounds.minY || box.maxY+translation.y > bounds.maxY {continue}
            }
            best = d
            dir = v
        }
        guard best.isFinite, best > 0 else { return }
        let speed = Swift.max(settings.retreatMaxSpeed, 1e-3) * 0.5
        // 它自己已经在往这个方向走、而且不比drift慢，就不用代劳（决策147）
        if b.body.rigidVelocity().vc.dot(dir) >= speed { return }
        try committedTranslation(b, by: dir * (speed * dt), shiftPrevious: false, phase: "frame_drift")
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
    /// 放在退避那一整段**之后**、`recordFrameEndLayer`之前：
    /// 之后，是为了不让本帧的返回判据（`observeSpawnBehindRelease`）在同一帧把它又放回普通层；
    /// 之前，是为了让这次换层和退避换层一样在帧末登记层级。
    private func applySpawnSelfIntersectionWatch() throws {
        for b in balloons where b.spawnFitWatchFramesRemaining > 0 {
            // Legacy birth recovery can rebuild shape and change layer. Current
            // numerical endpoints validate their actual physical domain in the
            // substep, so they must not enter that legacy recovery owner. Clear
            // new or restored watches before any layer/retreat mutation.
            if (ContactSolver.materialRunResponseEnabled && b.body.runtimeBackend == .ownedProduction) || b.body.useCurrentNumericalEndpoint {
                b.spawnFitWatchFramesRemaining = 0
                continue
            }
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
            if PhysicsWorld.spawnBehindResetsShape && b.body.runtimeBackend == .reference {
                provenancePhase = "spawn_watch_rebuild"; provenanceBodyID = b.id; provenanceBody = b.body
                if runtimeBackend == .ownedProduction && ContactSolver.materialRunResponseEnabled {throw OwnedRuntimeFailure.unsupportedTransition("implicit_rebuild")}
        try b.body.beginExplicitRebuild(reason: "world_existing_spawn_watch_reset")
                b.body.resetShapeToGoal()
                b.body.rescaleToGas(env: currentEnvironment, options: currentOptions())
                b.body.setUniformVelocity(.zero)
                keepInsideAllowedBounds(b)
                try b.body.sealColdProvenance(reason: "world_existing_spawn_watch_reset")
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
        let box = b.body.solverBoundingBox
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
        if b.numericalConstraintResponseEnabled {return b.hasTrueSelfIntersection()}
        let n = b.vertexCount
        guard n > 5 else { return false }
        func isNozzle(_ v: Int) -> Bool {
            let r = b.regionOfVertex[v]
            return r >= 0 && b.worldRegionInputs[r].name == "nozzle"
        }
        let minRing = PhysicsWorld.spawnSelfIntersectionMinRing
        for i in 0..<n where !isNozzle(i) {
            let a1 = b.solverPositions[i], a2 = b.solverPositions[b.nextVertex[i]]
            var j = i + minRing
            while j < n {
                let d = abs(i - j)
                if Swift.min(d, n - d) > minRing, !isNozzle(j),
                   PolygonMath.segmentsIntersect(a1, a2, b.solverPositions[j], b.solverPositions[b.nextVertex[j]]) {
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
        let box = b.body.solverBoundingBox
        let w = Swift.max(b.body.goalWidth(along: Vector2(x: 1, y: 0)), box.width)
        let h = Swift.max(b.body.goalWidth(along: Vector2(x: 0, y: 1)), box.height)
        let c = box.center
        return BoardRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
    }

    /// Return to the normal layer. During re-entry, corrections against a real window may still be paced.
    /// Once the window clears the membrane, its elastic response proceeds at the solver's natural speed.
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
        guard let b = instance(id), pins[id] == nil, b.layer == .front,
              b.retreat.isRetreated || b.layerIsExplicit else { return }
        b.layer = original
    }

    // MARK: - 单帧位移上限（决策181）

    /// 一次「夹住」的来路。这道闸是兜底、不是物理规则，所以每次响都意味着有一条位置修正路径值得看一眼。
    /// 决策181 的单帧位移上限（原来的另外三条来路）已删，见`recordFrameEndLayer`。
    public enum FrameDisplacementCause: String, Sendable {
        /// 窗口接触把球一口气推了太远（需求方2026-09-18 第10条）：来自`settings.maxContactTransportPerFrame`，
        /// 作用域是「这一帧与窗口接触过」，不含退避限速窗口与刚进普通层窗口。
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

    /// 帧末层级记账：每只球记下本帧末的层级；这一帧刚进普通层的，开始「刚进普通层」的0.35秒
    /// （`normalLayerEntryRemaining`，回普通层的接触斜坡与接触搬运作用域都用它）。
    ///
    /// 原来这里还有决策181 的单帧位移上限（FrameDisplacementCap）：退避限速窗口与刚进普通层窗口内，
    /// 把质心位移夹回`settings.maxFrameDisplacement`。产品的数值端点路线（reference 的当前数值端点、
    /// owned 的材料接触响应）一律跳过它，夹住已在共享接触里解好的位姿会把球推回窗口；2026-11-29 删去
    /// （`interaction-audit-20261129/algo-audit/ALGO-AUDIT.md` 第 0.5 节）。`settings.maxFrameDisplacement`
    /// 仍是窗口覆盖恢复预算（`numericalWindowRecoveryBudget`）的上限。
    private func recordFrameEndLayer(frameDt: Double) {
        for b in balloons where !b.isRemoving {
            // 比的是「上一帧末的层级」而不是帧首层级：`setLayer`在`step`最开头的命令处理里就生效了，
            // 那时`beginFrame`还没跑，拿帧首层级去比永远看不到显式摆放这条。
            let previousLayer = b.lastFrameEndLayer
            // `retreatLayerEntryBound`: a layer changed in this frame's end (the timed squeeze retreat) is armed before
            // the frame-end layer catches up with it.
            if PhysicsWorld.retreatLayerEntryBound != 0 { noteRetreatLayerEntry(b) }
            b.lastFrameEndLayer = b.layer
            // 只认「进普通层」而不是「任何换层」：抓取把退避中的球提到`.front`、还回`.behind`/`.front`，
            // 都不会把层级设成`.normal`。
            if b.layer == .normal && previousLayer != .normal {
                b.normalLayerEntryRemaining = PhysicsWorld.retreatSpeedLimitSeconds
            }
            // `retreatReturnExtrusion`: the entry lasts while its speed bound still held a window correction back; past the
            // 0.35 s the remaining time is a hair above zero, so the ramp factor is about 1 and the bound alone paces it.
            if b.layer == .normal && returnExtrusionCapped.contains(b.id) {
                b.normalLayerEntryRemaining = Swift.max(b.normalLayerEntryRemaining, frameDt * 1.000001)
            }
            // That extension is one frame of this frame's length; a longer next frame (a `timeScale` increase, a
            // cadence switch from 60 to 30 Hz) would end the entry with the cut still there, and the whole remaining
            // cut would land in one frame. The bound holding back is carried instead (`beginFrame`, rolled back with
            // the frame attempt).
            b.returnExtrusionHeldBack = b.layer == .normal && returnExtrusionCapped.contains(b.id)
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
    /// 契约（只管换层那一下，抛掷与拖动一律不碰；那道闸已删，见`recordFrameEndLayer`。当时的实测数字：
    /// 光标6 m/s 抛掷82.9 mm/帧、拖动跟随166.3 mm/帧，放宽成全局等于给刚体平移加一道2.4 m/s 的闸，
    /// 正是决策147 判过不能加的东西）。把它改宽会连带改掉那些路径的行为、并使A到E与throwtest 变位。
    /// 这里的「与窗口接触过」是一个**不相交**的窄口径：球在普通层被窗口推着走这一条，
    /// 决策181 那道压根够不着（`retreat.isRetreated`为假、`normalLayerEntryRemaining`为0）。
    ///
    /// 放在`recordFrameEndLayer()`之后：本帧刚进普通层的球先登记，这里按同一作用域避开它们。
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
    private func clampContactTransport(frameDt: Double) throws {
        let cap = settings.maxContactTransportPerFrame
        guard cap.isFinite, cap > 0 else { return }
        for b in balloons where !b.isRemoving {
            // Preserve the actual shared-contact result, not a centroid budget.
            if (ContactSolver.materialRunResponseEnabled && b.body.runtimeBackend == .ownedProduction) || b.body.useCurrentNumericalEndpoint {continue}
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
            let d = b.body.solverCentroid - b.frameStartCentroid
            let len = d.length
            guard len.isFinite, len > effectiveCap else { continue }
            let back = d * ((effectiveCap - len) / len)
            // 「夹住当作搬运」：与决策181 同一条口径，`positions`与`previousPositions`一起平移，
            // 夹这一下本身不产生假速度。
            try committedClampTranslation(b, by: back, cause: .contactTransport,
                                          rawDisplacement: len, cap: effectiveCap)
        }
    }

    /// 两道闸共用的记账（决策181 的第三条硬要求：哪一帧、哪只球、哪条来路、夹掉多少米）。
    private func committedClampTranslation(_ b: BalloonInstance, by displacement: Vector2,
                                           cause: FrameDisplacementCause,
                                           rawDisplacement: Double, cap: Double) throws {
        // Allocate the rounded-transition's success metadata before Core commits.
        // Core stages positions/root/history. Its success return is followed only
        // by noncallback assignments on this World's exclusive physics executor.
        let stagedCount = frameDisplacementClampCount + 1
        var stagedLog = frameDisplacementClampLog
        stagedLog.append(FrameDisplacementClampRecord(
            tick: tick + 1, balloonID: b.id, cause: cause,
            rawDisplacement: rawDisplacement, clamped: rawDisplacement - cap))
        if stagedLog.count > PhysicsWorld.maxFrameDisplacementClampLog {
            stagedLog.removeFirst(stagedLog.count - PhysicsWorld.maxFrameDisplacementClampLog)
        }
        try committedTranslation(b, by: displacement, shiftPrevious: true, phase: "frame_clamp")
        frameDisplacementClampCount = stagedCount
        frameDisplacementClampLog = stagedLog
    }

    private func limitRetreatSpeed(_ b: BalloonInstance) {
        guard retreatWindowStillReaches(b) else { return }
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
    private func makeBodyGas(shape: BalloonShape, sizeScale: Double, law: LatexLaw, latexMass requestedMass:Double? = nil, referenceLambdaStd requestedReference:Double? = nil,
                             initialSpecies: GasSpecies, materialPolicy: OrdinaryBirthMaterialPolicy,
                             localNeckSoftness: Double = 50, sizeMultiplier: Double = 1,
                             observeConstruction: Bool = true,
                             selectDryReference: Bool? = nil, initialFill: Double = 1,
                             preserveOrdinaryPresetCalibration: Bool? = nil) throws -> (SoftBalloon, GasNetwork) {
        let local = try worldGasCatalog(for: settings)
        let birthSpecies = local?.index(of: initialSpecies) != nil ? GasSpecies.air : initialSpecies
        func configure(_ gas: GasNetwork) throws {
            if let local {
                try gas.bindGasCatalog(local, overrides: settings.gasMolarMass, initialSpecies: initialSpecies)
            }
        }
        let referenceLambdaStd:Double
        if case let .authenticatedLocalNeck(recipe)=materialPolicy {referenceLambdaStd=recipe.archiveIdentity.effectiveReferenceLambdaStd}
        else {referenceLambdaStd=requestedReference ?? settings.latex.lambdaStd}
        guard referenceLambdaStd.isFinite,referenceLambdaStd>1 else {throw OrdinaryMaterialArchive.Failure.unsupportedIdentity}
        let latexMass:Double
        if case let .authenticatedLocalNeck(recipe)=materialPolicy {latexMass=recipe.archiveIdentity.effectiveLatexMass}
        else {latexMass=requestedMass ?? settings.latex.latexMass}
        guard latexMass.isFinite,latexMass>0 else {throw OrdinaryMaterialArchive.Failure.unsupportedIdentity}
        // Archived material owns its birth law independently of new defaults.
        let requestedLaw=law
        let law:LatexLaw
        if case let .authenticatedLocalNeck(recipe)=materialPolicy {
            guard let archived=LatexLaw.materialIdentity(recipe.archiveIdentity.constitutiveLawIdentity) else {throw OrdinaryMaterialArchive.Failure.unsupportedIdentity}
            law=archived
        } else {law=requestedLaw}

        let selectDry:Bool
        // New registered single-cavity assets use the same material-preserving
        // dry/wet construction from birth. Saved explicit construction choices
        // still take precedence, so existing ordinary archives restore unchanged.
        let wetReferenceAvailable:Bool
        if sharedWetReferenceBirths, case .authenticatedLocalNeck = materialPolicy {wetReferenceAvailable=true}
        else if sharedWetReferenceBirths, let asset=meshes[shape],
                LocalNeckMaterialRecipe.supportsPreservedRegisteredAsset(asset) {wetReferenceAvailable=true}
        else {wetReferenceAvailable=false}
        selectDry = selectDryReference ?? (wetReferenceAvailable || (selectedDryReferenceBirths && (runtimeBackend != .ownedProduction || shape == .donut)))
        let soft: SoftBalloon
        let gas: GasNetwork
        if let asset = meshes[shape] {
            // 资产几何：区域、簇、气嘴与三帧形态由`MeshInstantiation`建立
            #if DEBUG
            let observer = observeConstruction ? materialBirthConstructionObserver : nil
            #else
            let observer: ((String, SoftBalloon, GasNetwork) throws -> Void)? = nil
            #endif
            if selectDry {
                let recipe:LocalNeckMaterialRecipe
                if case let .authenticatedLocalNeck(existing)=materialPolicy {recipe=existing}
                else {
                    guard sharedWetReferenceBirths else {throw LocalNeckMaterialRecipe.Failure.unsupportedIdentity}
                    recipe=try LocalNeckMaterialRecipe.preservingRegisteredAsset(asset,family:shape.rawValue)
                }
                (soft, gas) = try MeshInstantiation.makeSelectedDryBalloon(asset:asset,recipe:try recipe.withLaw(law).withMass(latexMass).withReferenceLambdaStd(referenceLambdaStd),law:law,
                    conductanceScale:settings.gasFlowConductanceScale,initialSpecies:birthSpecies,sizeScale:sizeScale,
                    localNeckSoftness:localNeckSoftness,env:currentEnvironment,options:currentOptions(),
                    emptyExperimentPolicy:selectedEmptyExperimentPolicy,
                    presetInflationExperimentPolicy:selectedPresetInflationExperimentPolicy,initialFill:initialFill,
                    preserveOrdinaryPresetCalibration: preserveOrdinaryPresetCalibration ?? {
                        if case .authenticatedLocalNeck = materialPolicy {return false}
                        return true
                    }())
            } else {
            (soft, gas) = try MeshInstantiation.makeBalloon(asset: asset, law: law, conductanceScale: settings.gasFlowConductanceScale,
                                                        initialSpecies: birthSpecies,
                                                        sizeScale: sizeScale,
                                                        materialPolicy: materialPolicy, latexMass:latexMass, materialReferenceLambdaStd:referenceLambdaStd,
                                                        localNeckSoftness: localNeckSoftness, initialFill: initialFill,
                                                        constructionObserver: observer)
            }
            for r in try soft.legacyRegionReferences() where r.isThroat {
                r.targetGrowthLimitPerSubstep = PhysicsWorld.throatTargetGrowthLimit
                if let nz = soft.nozzle, (try soft.legacyRegionReferences())[nz.regionIndex] === r {
                    r.shapeMatchingStiffnessScale = PhysicsWorld.nozzleShapeStiffnessScale
                }
            }
        } else {
            // Missing custom assets must not silently use procedural round geometry.
            if shape.isCustom { throw ContactLifecycleFailure(reason: "custom_mesh_not_registered:" + shape.rawValue) }
            if selectDry { throw LocalNeckMaterialRecipe.Failure.unsupportedIdentity }
            if case .authenticatedLocalNeck = materialPolicy {
                throw LocalNeckMaterialRecipe.Failure.unsupportedIdentity
            }
            let geometry = ShapeBuilders.roundWithNozzle(bodyVertexCount: PhysicsWorld.roundBodyVertexCount,
                                                         radius: PhysicsWorld.roundStandardRadius * sizeScale)
            let aBody = PolygonMath.signedArea(of: geometry.points, indices: geometry.bodyIDs)
            let aNozzle = PolygonMath.signedArea(of: geometry.points, indices: geometry.nozzleIDs)
            let body = Region(name: "body", kind: .chamber, vertexIDs: geometry.bodyIDs, standardArea: aBody,
                              lambdaStd: referenceLambdaStd)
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
            soft = SoftBalloon(positions: geometry.points, regions: [body, nozzle], law: law, latexMass:latexMass, materialReferenceLambdaStd:referenceLambdaStd, nozzle: descriptor)
            provenanceBody = soft
            try soft.beginExplicitRebuild(reason: "world_procedural_compound_creation")
            gas = try GasNetwork(balloon: soft, law: law, conductanceScale: settings.gasFlowConductanceScale,
                             initialSpecies: birthSpecies, initialFill: initialFill)
            try soft.sealColdProvenance(reason: "world_procedural_compound_creation")
        }
        try configure(gas)
        return (soft, gas)
    }

    /// Q73：用户调单球尺寸时重建参考网格与气量基准，再把当前形变按同一倍率围绕质心搬过去。
    /// 顶点速度逐个保留；旧气量按各腔标准容量比换算，已有充放气斜坡继续走。
    private func resize(_ b: BalloonInstance, multiplier rawValue: Double) throws {
        guard rawValue.isFinite else { return }
        let multiplier = min(max(rawValue, 0.25), 4)
        guard multiplier != b.sizeMultiplier, b.sizeMultiplier > 0, b.sizeScale > 0 else { return }
        let sizeScale = b.sizeScale / b.sizeMultiplier * multiplier
        guard Ordinary1xSizeContract.admits(scale: b.sizeScale, multiplier: b.sizeMultiplier),
              Ordinary1xSizeContract.admits(scale: sizeScale, multiplier: multiplier) else {
            NSLog("NC7 resize rejected: unsupported derived birth scale"); return
        }
        guard sizeScale.isFinite, sizeScale > 0 else { return }
        let oldBody = b.body
        let oldGas = b.gas
        // A mixed/reference body must not silently rebuild as the legacy owned
        // dry constructor merely because its containing World is ownedProduction.
        provenancePhase = "resize_build"; provenanceBodyID = b.id; provenanceBody = nil
        let descriptor = oldBody.ordinaryMaterialArchive
        let materialPolicy = try restoredMaterialPolicy(shape: b.shape, descriptor: descriptor,
            sizeScale: sizeScale, multiplier: multiplier, softness: b.neckSoftnessOverride ?? b.neckSoftnessDefault, law: oldBody.law)
        let (body, gas) = try makeBodyGas(shape: b.shape, sizeScale: sizeScale, law: oldBody.law, latexMass:oldBody.latexMass,referenceLambdaStd:oldBody.materialReferenceLambdaStd,
                                     initialSpecies: oldGas.dominantSpecies.isLiquid ? .air : oldGas.dominantSpecies, materialPolicy: materialPolicy,
                                     localNeckSoftness: b.neckSoftnessOverride ?? b.neckSoftnessDefault, sizeMultiplier: multiplier,
                                     selectDryReference: oldGas.hasSelectedDryGasReference,
                                     preserveOrdinaryPresetCalibration:oldGas.preservesOrdinaryPresetCalibration)
        if sharedWetReferenceBirths && !settings.gasMolarMass.isEmpty {
            try gas.setFixedSlotMolarMassOverrides(settings.gasMolarMass)
        }
        // 运行期资产若被换成不同顶点/区域拓扑，不能把旧形变与混气逐编号搬到新资产。
        guard body.vertexCount == oldBody.vertexCount,
              body.worldRegionInputs.count == oldBody.worldRegionInputs.count,
              zip(body.worldRegionInputs, oldBody.worldRegionInputs).allSatisfy({ $0.name == $1.name && $0.kind == $1.kind }) else { return }
        let factor = sizeScale / b.sizeScale
        let center = oldBody.solverCentroid
        provenancePhase = "resize_build"; provenanceBodyID = b.id; provenanceBody = body
        try body.beginExplicitRebuild(reason: "world_resize_replacement")
        body.setPositions(oldBody.solverPositions.map { center + ($0 - center) * factor }, resetVelocity: false)
        for i in 0..<body.vertexCount {
            body.setVertex(i, velocity: oldBody.solverVelocities[i])
        }
        body.velocityCarry = oldBody.velocityCarry
        body.isTied = oldBody.isTied
        body.extraVertexMass = oldBody.extraVertexMass
        for i in body.worldRegionInputs.indices {
            let previous = try oldBody.legacyRegionReferences()[i]
            let current = try body.legacyRegionReferences()[i]
            current.frozenArea = previous.frozenArea.map { $0 * factor * factor }
            current.frozenRelease = previous.frozenRelease.map { var r = $0; r.from *= factor * factor; return r }
            if !gas.hasSelectedDryGasReference { current.targetArea = previous.targetArea.map { $0 * factor * factor } }
            current.surfaceTilt = previous.surfaceTilt
            current.surfaceTiltRate = previous.surfaceTiltRate
            current.surfaceWave = previous.surfaceWave * factor
            current.surfaceWaveRate = previous.surfaceWaveRate * factor
            current.lastChamberVelocity = previous.lastChamberVelocity
            current.hasChamberVelocity = previous.hasChamberVelocity
        }
        let env = currentEnvironment
        let opts=currentOptions()
        try gas.adoptSizeScaledContentsChecked(from:oldGas,env:env,tensionScale:opts.tensionScale)
        if gas.hasSelectedDryGasReference {
            try body.prepareSelectedGasReferenceBirth(env:env,options:opts)
        }
        body.updateMasses(env: env, options: opts)
        try body.sealColdProvenance(reason: "world_resize_replacement")
        body.useCurrentNumericalEndpoint = oldBody.useCurrentNumericalEndpoint
        b.body = body
        b.gas = gas
        b.sizeScale = sizeScale
        b.sizeMultiplier = multiplier
        b.contactNormals.removeAll()
        b.frameContacts.removeAll()
    }

    /// Resolve identity independently of future-birth defaults for archives/resize.
    private func restoredMaterialPolicy(shape: BalloonShape, descriptor: OrdinaryMaterialArchive?,
                                        sizeScale: Double, multiplier: Double,
                                        softness: Double, law: LatexLaw) throws -> OrdinaryBirthMaterialPolicy {
        guard let descriptor else { return .ordinary }
        try descriptor.validate(shape: shape, sizeScale: sizeScale, sizeMultiplier: multiplier,
                                effectiveNeckSoftness: softness)
        if descriptor.preservesRegisteredAssetMaterial {
            guard sharedWetReferenceBirths, let asset=meshes[shape] else {throw OrdinaryMaterialArchive.Failure.unsupportedIdentity}
            let recipe=try LocalNeckMaterialRecipe.preservingRegisteredAsset(asset,family:shape.rawValue)
            guard descriptor.matchesCurrentRecipe(try recipe.withLaw(law).withMass(descriptor.effectiveLatexMass).withReferenceLambdaStd(descriptor.effectiveReferenceLambdaStd).archiveIdentity,effectiveSoftness:softness) else {throw OrdinaryMaterialArchive.Failure.unsupportedIdentity}
            try recipe.withLaw(law).withMass(descriptor.effectiveLatexMass).withReferenceLambdaStd(descriptor.effectiveReferenceLambdaStd).validateConstruction(.init(registeredAsset:asset,sizeScale:sizeScale,law:law))
            return .authenticatedLocalNeck(try recipe.withLaw(law).withMass(descriptor.effectiveLatexMass).withReferenceLambdaStd(descriptor.effectiveReferenceLambdaStd))
        }
        guard case let .authenticatedLocalNeck(recipe) = birthMaterialPolicies[shape],
              descriptor.matchesCurrentRecipe(try recipe.withLaw(law).withMass(descriptor.effectiveLatexMass).withReferenceLambdaStd(descriptor.effectiveReferenceLambdaStd).archiveIdentity, effectiveSoftness: softness) else { throw OrdinaryMaterialArchive.Failure.unsupportedIdentity }
        try recipe.withLaw(law).withMass(descriptor.effectiveLatexMass).withReferenceLambdaStd(descriptor.effectiveReferenceLambdaStd).validateConstruction(.init(registeredAsset: meshes[shape], sizeScale: sizeScale, law: law))
        return .authenticatedLocalNeck(try recipe.withLaw(law).withMass(descriptor.effectiveLatexMass).withReferenceLambdaStd(descriptor.effectiveReferenceLambdaStd))
    }
    private func validateMaterialBirth(shape: BalloonShape, sizeScale: Double, restore: RestoreState?) throws -> OrdinaryBirthMaterialPolicy {
        let referenceLambdaStd=restore?.ordinaryMaterialArchive?.effectiveReferenceLambdaStd ?? restore?.referenceLambdaStd ?? settings.latex.lambdaStd
        guard referenceLambdaStd.isFinite,referenceLambdaStd>1 else {throw OrdinaryMaterialArchive.Failure.unsupportedIdentity}
        let latexMass = restore?.ordinaryMaterialArchive?.effectiveLatexMass ?? restore?.latexMass ?? settings.latex.latexMass
        guard latexMass.isFinite,latexMass>0 else {throw OrdinaryMaterialArchive.Failure.unsupportedIdentity}
        let birthDefaultLaw=law
        let law:LatexLaw
        if restore?.origin == .archive,let descriptor=restore?.ordinaryMaterialArchive {
            guard let archived=LatexLaw.materialIdentity(descriptor.constitutiveLawIdentity) else {throw OrdinaryMaterialArchive.Failure.unsupportedIdentity}
            law=archived
        } else {law=birthDefaultLaw}
        let softness = restore?.neckSoftnessOverride ?? restore?.neckSoftnessDefault ?? settings.neckSoftnessDefault(for: shape.rawValue)
        let policy: OrdinaryBirthMaterialPolicy
        if restore?.origin == .archive {
            policy = try restoredMaterialPolicy(shape: shape, descriptor: restore?.ordinaryMaterialArchive,
                sizeScale: sizeScale, multiplier: restore?.sizeMultiplier ?? 1, softness: softness, law: law)
        } else {
            guard restore?.ordinaryMaterialArchive == nil else { throw OrdinaryMaterialArchive.Failure.unsupportedIdentity }
            policy = birthMaterialPolicies[shape] ?? .ordinary
        }
        if case let .authenticatedLocalNeck(recipe) = policy {
            // A valid effective override must not hide an invalid captured default:
            // clearing that override later must still have a strictly admitted value.
            for stored in [restore?.neckSoftnessOverride, restore?.neckSoftnessDefault].compactMap({ $0 }) {
                guard stored.isFinite, (0...100).contains(stored) else {
                    throw LocalNeckMaterialRecipe.Failure.unsupportedControl("stored local neck softness")
                }
            }
            try recipe.withLaw(law).withMass(latexMass).withReferenceLambdaStd(referenceLambdaStd).validateWorldBirth(.init(
                construction: .init(registeredAsset: meshes[shape], sizeScale: sizeScale, law: law),
                archiveOrigin: restore?.origin == .archive, archiveIdentity: restore?.ordinaryMaterialArchive,
                effectiveSoftness: softness, configuredSoftness: settings.softness,
                currentSoftness: environment.softness.value, configuredLaw: settings.latex.law))
        }
        if case let .authenticatedLocalNeck(recipe)=policy {return .authenticatedLocalNeck(try recipe.withLaw(law).withMass(latexMass).withReferenceLambdaStd(referenceLambdaStd))}
        return policy
    }

    private func spawn(shape: BalloonShape, color: BalloonColor, decor: BalloonDecor = .none, restore: RestoreState? = nil, selectedReferenceConstruction: Bool? = nil, preserveOrdinaryPresetCalibration: Bool? = nil) throws -> BalloonID? {
        // Material archives are strict even on the direct, unfenced core route.
        // Never normalize invalid persisted dimensions/preferences into a new owner.
        if let descriptor = restore?.ordinaryMaterialArchive {
            guard let rawScale = restore?.sizeScale, let rawMultiplier = restore?.sizeMultiplier,
                  let capturedDefault = restore?.neckSoftnessDefault,
                  capturedDefault.isFinite, (0...100).contains(capturedDefault),
                  restore?.neckSoftnessOverride.map({ $0.isFinite && (0...100).contains($0) }) ?? true else {
                throw OrdinaryMaterialArchive.Failure.unsupportedIdentity
            }
            try descriptor.validate(shape: shape, sizeScale: rawScale, sizeMultiplier: rawMultiplier,
                effectiveNeckSoftness: restore?.neckSoftnessOverride ?? capturedDefault)
        }
        let sizeMultiplier: Double
        if let value = restore?.sizeMultiplier, value.isFinite {
            sizeMultiplier = min(max(value, 0.25), 4)
        } else {
            sizeMultiplier = 1
        }
        let savedScale = restore?.sizeScale
        let defaultScale = settings.sizeScale(for: shape.rawValue) * sizeMultiplier
        let sizeScale = savedScale.map { $0.isFinite && $0 > 0 ? $0 : defaultScale } ?? defaultScale
        guard Ordinary1xSizeContract.admits(scale: sizeScale, multiplier: sizeMultiplier) else {
            NSLog("NC7 birth/restore rejected: unsupported size relationship"); return nil
        }
        provenancePhase = "spawn_build"; provenanceBodyID = nextID; provenanceBody = nil
        let materialPolicy = try validateMaterialBirth(shape: shape, sizeScale: sizeScale, restore: restore)
        let (soft, gas) = try makeBodyGas(shape: shape, sizeScale: sizeScale, law: law, latexMass:restore?.latexMass,referenceLambdaStd:restore?.referenceLambdaStd,
                                       initialSpecies: nextGas.isLiquid ? .air : nextGas, materialPolicy: materialPolicy,
                                       localNeckSoftness: restore?.neckSoftnessOverride ?? restore?.neckSoftnessDefault ?? settings.neckSoftnessDefault(for: shape.rawValue), sizeMultiplier: restore?.sizeMultiplier ?? 1,
                                       selectDryReference: selectedReferenceConstruction ?? (restore?.origin == .archive ? false : nil),
                                       initialFill: restore?.origin == .positionedBirth || restore?.origin == .checkpoint ? (restore?.fill ?? 1) : 1,
                                       preserveOrdinaryPresetCalibration:preserveOrdinaryPresetCalibration)
        if sharedWetReferenceBirths && !settings.gasMolarMass.isEmpty {
            try gas.setFixedSlotMolarMassOverrides(settings.gasMolarMass)
        }
        let env = currentEnvironment
        let opts = currentOptions()
        provenancePhase = "spawn_build"; provenanceBodyID = nextID; provenanceBody = soft
        try soft.beginExplicitRebuild(reason: restore == nil ? "world_spawn" : "world_archive_restore")
        // Both owned empty births and initialFill=0 reference assets already
        // chose authored D after standard material/moles calibration.
        let authoredEmptyReference = soft.runtimeBackend == .reference
            && (restore?.origin == .positionedBirth || restore?.origin == .checkpoint) && restore?.fill == 0
            && soft.keyframeSet != nil
        if !(soft.runtimeBackend == .ownedProduction && ownedDryBirthInventory == .empty)
            && !authoredEmptyReference {
            soft.rescaleToGas(env: env, options: opts)
        }
        let box = soft.solverBoundingBox
        // 恢复时用保存的质心，落在允许区域外（换了显示器配置）则退回随机出生位置
        let picked = spawnPosition(halfWidth: box.width / 2, halfHeight: box.height / 2)
        var center = picked.center
        // `spawnPosition` checked a box of this size centred on `picked.center`: put this box there.
        var origin = PhysicsWorld.spawnPlacesCheckedBox ? box.center : soft.solverCentroid
        var watchForSelfIntersection = !picked.fits && PhysicsWorld.spawnBehindWhenNoRoom && restore == nil
        if let restore, let bounds = lastObstacles.allowedBounds, bounds.contains(restore.position) {
            // A saved or requested position is a vertex-mean position
            // (BalloonSnapshot.centroid, BalloonStartupPlacement.assetBounds).
            center = restore.position
            origin = soft.solverCentroid
            watchForSelfIntersection = false
        }
        soft.translate(by: center - origin)
        if let restore, restore.origin == .archive {
            if let fluid = restore.ordinaryFluidArchive {
                guard restore.ordinaryGasArchive == nil,
                      fluidStartupContext?.phase == .restoring,
                      fluidStartupContext?.batch?.revision == restore.ordinaryBatchRevision else {
                    throw OrdinaryFluidStartupFailure(reason: "unadmitted_fluid_spawn")
                }
                try gas.restoreOrdinaryFluidArchive(fluid)
            } else {
                guard let archive = restore.ordinaryGasArchive else {
                    NSLog("NC7 restore rejected: missing region/species gas inventory"); return nil
                }
                do { try gas.restoreOrdinaryArchive(archive) }
                catch { NSLog("NC7 restore rejected: gas inventory/topology conflict %@", String(describing: error)); return nil }
            }
            soft.rescaleToGas(env: env, options: opts)
        }
        if soft.runtimeBackend == .reference {
            try soft.initializeReferenceBirthTargets(env:env,options:opts)
        }
        // Complete the compound geometry setup before ordinary physical prewarm.
        // Prewarming uses the same current-endpoint route as normal mixed World steps.
        soft.useCurrentNumericalEndpoint = runtimeBackend == .ownedProduction && soft.runtimeBackend == .reference
        if soft.runtimeBackend == .reference {try soft.sealColdProvenance(reason: "world_spawn_setup_complete")}
        let prewarmCount = restore?.origin == .checkpoint ? 0 : 4
        for prewarm in 0..<prewarmCount {
            provenancePhase = "spawn_prewarm_\(prewarm)"
            try checkProvenanceFailureInjection()
            // Restore preserves the captured inventory through prewarming. Normal
            // simulation, leak and automatic-inlet updates resume on the next step.
            if restore?.origin != .archive {
                try gas.updateChecked(dt: PhysicsWorld.substepDuration, env: env, settings: settings, tensionScale: opts.tensionScale, nozzleOpen: false)
            }
            var quiet = opts
            quiet.gravityEnabled = false
            quiet.buoyancyEnabled = false
            do { try soft.substep(dt: PhysicsWorld.substepDuration, env: env, options: quiet) }
            catch {
                var observation:[String:Any] = ["event":"r141-birth-prewarm-refusal","bodyID":nextID,
                    "shape":shape.rawValue,"backend":String(describing:soft.runtimeBackend),"prewarm":prewarm,
                    "reason":String(describing:error),"terminalReason":soft.terminalLastReason,
                    "currentEndpointRoute":soft.useCurrentNumericalEndpoint,"totalMoles":gas.totalMoles,
                    "standardMoles":gas.standardMoles,"positions":soft.solverPositions.map{[$0.x,$0.y]}]
                if let endpoint=soft.currentNumericalEndpointFailure {observation["currentEndpoint"]=endpoint}
                if let data=try? JSONSerialization.data(withJSONObject:observation,options:[.sortedKeys]) {
                    FileHandle.standardError.write(data);FileHandle.standardError.write(Data([10]))
                }
                throw error
            }
        }
        // The prewarm can change birth bounds. Use its actual boundary for
        // final positioned-birth placement, keeping the original material scale.
        var birthLayer = restore?.layer ?? .normal
        if let restore, restore.origin == .positionedBirth, soft.runtimeBackend == .reference {
            let actual = soft.solverBoundingBox
            let origin = soft.solverCentroid
            let local = BoardRect(x: actual.x-origin.x, y: actual.y-origin.y,
                width: actual.width, height: actual.height)
            let occupied = balloons.filter { !$0.isRemoving }.map { $0.body.solverBoundingBox }
            var preferred = restore.position
            if let display = lastObstacles.displays.first(where: { $0.frame.contains(preferred) }) {
                let gap = BalloonStartupPlacement.clearance
                let x0 = display.frame.minX + gap - local.minX
                let x1 = display.frame.maxX - gap - local.maxX
                let y0 = display.frame.minY + gap - local.minY
                let y1 = display.frame.maxY - gap - local.maxY
                if x0 <= x1, y0 <= y1 {
                    preferred = Vector2(x: min(max(preferred.x,x0),x1), y: min(max(preferred.y,y0),y1))
                }
            }
            let placed = BalloonStartupPlacement.choose(bounds: local, preferred: preferred,
                layer: restore.layer, layerIsExplicit: restore.layerIsExplicit, retreatDisabled: restore.retreatDisabled,
                displays: lastObstacles.displays, windows: lastObstacles.windows,
                occupied: occupied, index: balloons.count)
            // No room for the actual prewarmed bounds: this birth is not born (nil, like the other rejected
            // births; a batch birth fails through failOrdinaryBirth). Throwing here refused the whole frame.
            guard placed.fits else {
                NSLog("NC7 birth rejected: no_free_space_for_actual_prewarmed_birth"); return nil
            }
            birthLayer = placed.layer
            let delta = placed.position-origin
            try soft.placeUnpublishedReferenceBirth(by: delta)
            let observation:[String:Any] = ["event":"r141-birth-actual-bounds-placement",
                "bodyID":nextID,"shape":shape.rawValue,"totalMoles":gas.totalMoles,
                "actualSizeM":[actual.width,actual.height],
                "translationM":[delta.x,delta.y],"positionM":[placed.position.x,placed.position.y]]
            if let data=try? JSONSerialization.data(withJSONObject:observation,options:[.sortedKeys]) {
                FileHandle.standardError.write(data); FileHandle.standardError.write(Data([10]))
            }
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
            inst.layer = birthLayer
            inst.layerIsExplicit = restore.layerIsExplicit && birthLayer != .normal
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
            if !inst.layerIsExplicit && birthLayer != .normal {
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
        return inst.id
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
    /// Q22 birth placement: `spawnPosition` checks a box of the balloon's size centred on the
    /// chosen point, so the balloon's own bounding box is centred there, and the checked region is
    /// exactly where the outline is born. Off: the vertex mean goes on that point (the old
    /// placement, A/B only). The vertex mean is not the box centre: outlines sample the neck
    /// densely, so the NC7 Round's mean sits about a fifth of its height (79 mm) below its box
    /// centre, the other families' 27 to 48 mm, and the old placement bore balloons into the window
    /// or past the display edge above the checked box (sidepress-probe `birthfit`: 14 of 84 births).
    /// Saved and positioned births keep their vertex-mean positions (see `spawn`).
    public static var spawnPlacesCheckedBox = true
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
        let others = balloons.filter { $0.layer == .normal && !$0.isRemoving }.map { $0.body.solverBoundingBox }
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
        let windowFrames = windows.map(\.frame)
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
                // Only the physically covered part of each candidate matters.
                // A window obscured by another must not charge this spot twice.
                let overlap = windowFrames.count == 1 ? overlapArea(windowFrames[0], box)
                    : Self.rectUnionArea(windowFrames, clippedTo: box)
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
        for i in 0..<body.vertexCount { mTotal += body.solverMasses[i]; com += body.solverPositions[i] * body.solverMasses[i] }
        guard mTotal > 1e-12 else { return }
        com *= 1.0 / mTotal
        let vc = body.solverCenterVelocity
        var angular = 0.0, inertia = 0.0
        for i in 0..<body.vertexCount {
            let r = body.solverPositions[i] - com
            let rel = body.solverVelocities[i] - vc
            angular += body.solverMasses[i] * (r.x * rel.y - r.y * rel.x)
            inertia += body.solverMasses[i] * r.lengthSquared
        }
        let omega = inertia > 1e-12 ? angular / inertia : 0
        var removedLinear = Vector2.zero
        var removedAngular = 0.0
        for (i, _) in state.patch {
            let r = body.solverPositions[i] - com
            let rigid = vc + Vector2(x: -r.y, y: r.x) * omega
            let rel = body.solverVelocities[i] - rigid
            let v = rel.dot(normal)
            if v > vMax {
                let cut = normal * (v - vMax)
                body.setVertex(i, velocity: body.solverVelocities[i] - cut)
                removedLinear += cut * body.solverMasses[i]
                removedAngular += body.solverMasses[i] * (r.x * cut.y - r.y * cut.x)
            }
        }
        // 把限幅扣掉的刚体动量补回去：限幅只该压住受力面相对气球的推进速度，不该顺手改变整只气球的平移与自转
        // （受力面有杠杆臂，不补的话按住不放时气球会被持续拧转，本机实测绕锚点4 s转出0.6 rad；决策90）。
        if removedLinear != .zero || removedAngular != 0 {
            let dv = removedLinear * (1.0 / mTotal)
            let dOmega = inertia > 1e-12 ? removedAngular / inertia : 0
            for i in 0..<body.vertexCount {
                let r = body.solverPositions[i] - com
                body.setVertex(i, velocity: body.solverVelocities[i] + dv + Vector2(x: -r.y, y: r.x) * dOmega)
            }
        }
    }

    /// 诊断用：抓取锚点的当前位置与目标。
    package func grabDiagnostics() -> (anchor: Vector2, target: Vector2, balloon: BalloonID)? {
        guard let g = grab, let b = instance(g.balloonID) else { return nil }
        return (g.anchor.position(in: b.body), g.target, g.balloonID)
    }

    /// 诊断用：当前受力面（顶点与权重）。
    package func surfaceForcePatchForDiagnostics() -> [(Int, Double)] { surfaceForce?.patch ?? [] }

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
    /// Last hand-orientation hold (write-only diagnosis): held-angle error (rad), the angular velocity
    /// it damps (rad/s), the applied angular acceleration (rad/s^2), the demanded torque and its cap
    /// (N m), and the fitted angle from the grab pose (rad; error + grip slip).
    public static var diagnosticHandOrientation = (angle: 0.0, rate: 0.0, load: 0.0, torque: 0.0, cap: 0.0, fitted: 0.0)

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
    private func applyGrabSpring(dt: Double, gravityMagnitude: Double) {
        guard PhysicsWorld.grabSpringEnabled, dt > 0,
              let g = grab, let b = instance(g.balloonID), pins[g.balloonID] == nil else { return }
        // Command's body hold is an existing attachment-stage rigid translation.
        // Do not also apply the mouse-following spring to the same body.
        if surfaceForce?.balloonID == g.balloonID { return }
        let body = b.body
        var mass = 0.0
        for i in 0..<body.vertexCount { mass += body.solverMasses[i] }
        guard mass > 1e-9 else { return }
        // The distributed force has a mixed whole-body/local anchor response.
        // Keep the existing continuous stiffness; use that response only to
        // integrate the spring/damper consistently over this actual substep.
        let bodyShare = Swift.min(Swift.max(PhysicsWorld.grabBodyShare, 0.0), 1.0)
        var inverseResponseMass = 0.0
        for i in 0..<body.vertexCount {
            let mi = body.solverMasses[i], wi = g.anchor.weights[i]
            if mi > 0 {
                let share = bodyShare * mi / mass + (1.0 - bodyShare) * wi
                inverseResponseMass += wi * share / mi
            }
        }
        let anchorResponse = inverseResponseMass.isFinite && inverseResponseMass > 0
            ? inverseResponseMass : 1.0 / mass
        let p = g.anchor.position(in: body)
        var v = Vector2.zero
        for i in 0..<body.vertexCount where g.anchor.weights[i] != 0 {
            v += body.solverVelocities[i] * g.anchor.weights[i]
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
        let pressureGain = pressureGains(for: g.balloonID).grab
        diagnosticPressureGrabGain = pressureGain
        let gain = pressureGain * brake * soft
        let implicitDenominator = 1.0 + gain * (c * dt + k * dt * dt) * anchorResponse
        var f = ((g.target - p) * k - v * (c + k * dt)) * (gain / implicitDenominator)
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
        // Bound the combined spring and damping demand using the existing
        // global velocity limit. At zero position error a moving anchor still
        // receives damping. Preserve the old finite cap only as a fallback
        // when configuration or input cannot produce a finite bound.
        var limit = PhysicsWorld.grabMaxForce
        if PhysicsWorld.grabMaxForceWeightMultiple > 0 {
            limit = Swift.max(limit, PhysicsWorld.grabMaxForceWeightMultiple * mass * gravityMagnitude)
        }
        let dampingRatio = PhysicsWorld.grabDampingRatio
        if !settings.effectiveHandRotationOptions.allowSpinWhileGrabbed {
            if grabSpinReference == nil { grabSpinReference = body.solverPositions; grabSpinGrip = HandOrientationGrip() }
            if let reference = grabSpinReference {
                applyHandOrientation(to: body, reference: reference, anchor: p, mass: mass,
                                     torqueForceLimit: limit, dt: dt, grip: &grabSpinGrip)
            }
        }
        let responseSpeed = omega * (g.target - p).length + 2 * dampingRatio * v.length
        if mass.isFinite, omega.isFinite, omega > 0,
           dampingRatio.isFinite, dampingRatio >= 0, responseSpeed.isFinite,
           PhysicsWorld.maxVertexSpeed.isFinite, PhysicsWorld.maxVertexSpeed > 0 {
            let responseLimit = mass * omega * Swift.min(responseSpeed, PhysicsWorld.maxVertexSpeed)
            if responseLimit.isFinite { limit = responseLimit }
        }
        if mag > limit { f = f * (limit / mag) }
        PhysicsWorld.diagnosticGrabForce = f.length
        if diagnosticConsumedInputObserver != nil {
            diagnosticRecordGrabInput(.grabForceApplied,dt:dt,force:.init(vector:f,limit:limit,rawBrake:rawBrake,penetrationFade:penFade,softening:soft))
        }
        for i in 0..<body.vertexCount {
            var fi = f * (bodyShare * body.solverMasses[i] / mass)
            let w = g.anchor.weights[i]
            if w != 0 { fi += f * ((1.0 - bodyShare) * w) }
            body.externalForces[i] += fi
        }
    }

    private func applyMoveOrientation(dt: Double, gravityMagnitude: Double) {
        let options = settings.effectiveHandRotationOptions
        guard !options.allowRotationWhileMoving,
              let id = drag?.id, let body = instance(id)?.body, pins[id] == nil else { return }
        // An off-center grab with its own orientation hold already owns this torque.
        if !options.allowSpinWhileGrabbed, PhysicsWorld.grabSpringEnabled,
           grab?.balloonID == id, surfaceForce?.balloonID != id { return }
        if drag?.orientationReference == nil { drag?.orientationReference = body.solverPositions; dragSpinGrip = HandOrientationGrip() }
        guard let reference = drag?.orientationReference else { return }
        let mass = body.solverMasses.reduce(0, +)
        let limit = Swift.max(PhysicsWorld.grabMaxForce, PhysicsWorld.grabMaxForceWeightMultiple * mass * gravityMagnitude)
        applyHandOrientation(to: body, reference: reference, anchor: nil, mass: mass,
                             torqueForceLimit: limit, dt: dt, grip: &dragSpinGrip)
    }

    /// Hand-orientation hold rule (Q62 "no spin while grabbed" / "no rotation while moving"). A/B switch,
    /// default 1 (held squeeze: Heart -31 deg / +71 deg with gasmass 5 -> under 1 deg, no spring-back).
    /// 0: bounded implicit P-D torque on the fitted angle, damped by the angular momentum of the stored
    ///    velocity field (the original hold).
    /// 1: grip. The hold damps the rotation the body actually made (the change of the fitted angle over
    ///    the last substep): in contact the stored velocity field is not the motion (window, area and
    ///    history-transport passes leave a field that is never realised; in a held squeeze it reads
    ///    +1.2 rad/s on a static body and a third of a real runaway). It holds with
    ///    `handGripFrequencyScale` x the grab frequency, and its torque is the grip's strength at most:
    ///    when the hold would need more, the grip slips, the held angle follows the body, so the hold
    ///    never stores more twist than its strength and cannot spring the balloon back afterwards.
    public static var handOrientationGrip = 1
    /// Grip stiffness (rule 1) as a multiple of the grab spring's angular frequency.
    public static var handGripFrequencyScale = 4.0
    /// Grip strength (rule 1): multiple of the grab's force bound (mass x grab frequency x vertex speed
    /// limit) applied at the lever.
    public static var handGripStrengthScale = 1.0

    /// Grip integral time (rule 1, s; 0 = off): a held torque that builds up while the held angle
    /// error persists (a hand tightening against a steady twist), bounded by the grip's strength.
    public static var handGripIntegralSeconds = 0.0

    /// Rule 1 state: the fitted angle of the previous substep, the accumulated slip (rad) and the
    /// built-up holding torque (N m).
    struct HandOrientationGrip {
        var previousAngle: Double? = nil
        var slip = 0.0
        var held = 0.0
    }

    /// Q62: hold orientation with a bounded torque, not a fixed pose or a net force.
    /// A whole-body move applies it at the center, without an off-center grab lever.
    private func applyHandOrientation(to body: SoftBalloon, reference: [Vector2],
                                      anchor: Vector2?, mass: Double, torqueForceLimit: Double, dt: Double,
                                      grip: inout HandOrientationGrip) {
        let points = body.solverPositions, masses = body.solverMasses
        guard let fitted = Self.commandBodyRotation(reference: reference, current: points, weights: masses) else { return }
        var center = Vector2.zero
        for i in points.indices { center += points[i] * masses[i] }
        center *= 1 / mass
        var inertia = 0.0, angularMomentum = 0.0
        for i in points.indices {
            let arm = points[i] - center
            inertia += masses[i] * arm.lengthSquared
            angularMomentum += masses[i] * arm.cross(body.solverVelocities[i])
        }
        guard inertia > 0 else { return }
        let lever = anchor?.distance(to: center) ?? 0
        let effectiveInertia = inertia + mass * lever * lever
        let gripRule = PhysicsWorld.handOrientationGrip == 1
        // Rule 1: the grip's strength is the grab's own force bound at the lever, the bound
        // `applyGrabSpring` puts on the grab force (mass x grab frequency x the global vertex speed
        // limit), not its 2 N configuration fallback; never below that fallback.
        var forceBound = torqueForceLimit
        if gripRule {
            let response = mass * PhysicsWorld.grabAngularFrequency * PhysicsWorld.maxVertexSpeed
            if response.isFinite { forceBound = max(forceBound, response) }
            forceBound *= PhysicsWorld.handGripStrengthScale
        }
        let cap = forceBound * max(lever, (inertia / mass).squareRoot())
        let frequency = PhysicsWorld.grabAngularFrequency * (gripRule ? PhysicsWorld.handGripFrequencyScale : 1)
        let stiffness = frequency * frequency * effectiveInertia
        let damping = 2 * PhysicsWorld.grabDampingRatio * frequency * effectiveInertia
        let compliance = (damping + stiffness * dt) / inertia
        var angle = fitted, angularMomentumRead = angularMomentum
        var torque: Double
        if gripRule {
            // Rotation actually made over the last substep, not the stored velocity field.
            if let previous = grip.previousAngle, dt > 0 {
                angularMomentumRead = inertia * remainder(fitted - previous, 2 * .pi) / dt
            }
            grip.previousAngle = fitted
            angle = remainder(fitted - grip.slip, 2 * .pi)
            let holding = stiffness / (1 + dt * compliance)
            let integral = PhysicsWorld.handGripIntegralSeconds
            if integral > 0 {
                grip.held = max(-cap, min(cap, grip.held - holding * angle * dt / integral))
            }
            torque = -(stiffness * angle + angularMomentumRead * compliance) / (1 + dt * compliance) + grip.held
            // Beyond its strength the grip slips: the held angle follows the body so the hold's
            // static demand stays at the strength (no stored twist beyond it, nothing to spring back).
            if abs(torque) > cap, holding > 0 {
                let limit = angle > 0 ? (grip.held + cap) / holding : (grip.held - cap) / holding
                if angle > 0 ? angle > limit : angle < limit {
                    let excess = angle - limit
                    grip.slip = remainder(grip.slip + excess, 2 * .pi)
                    angle -= excess
                }
            }
        } else {
            torque = -(stiffness * sin(angle) + angularMomentum * compliance) / (1 + dt * compliance)
        }
        let angularLoad = max(-cap, min(cap, torque)) / inertia
        PhysicsWorld.diagnosticHandOrientation = (angle, angularMomentumRead / inertia, angularLoad, torque, cap, fitted)
        for i in points.indices {
            let arm = points[i] - center
            body.externalForces[i] += Vector2(x: -arm.y, y: arm.x) * (masses[i] * angularLoad)
        }
    }

    /// Mass-weighted planar Procrustes rotation, with no scale/shear or point freezing.
    static func commandBodyRotation(reference: [Vector2], current: [Vector2], weights: [Double]) -> Double? {
        guard !reference.isEmpty, reference.count == current.count, weights.count == current.count else { return nil }
        let sum = weights.reduce(0,+)
        guard sum.isFinite, sum > 0 else { return nil }
        var rCenter = Vector2.zero, cCenter = Vector2.zero
        for i in reference.indices { rCenter += reference[i] * weights[i]; cCenter += current[i] * weights[i] }
        rCenter *= 1 / sum; cCenter *= 1 / sum
        var dot = 0.0, cross = 0.0
        for i in reference.indices {
            let r = reference[i] - rCenter, c = current[i] - cCenter
            dot += weights[i] * r.dot(c)
            cross += weights[i] * (r.x * c.y - r.y * c.x)
        }
        guard dot.isFinite, cross.isFinite, dot != 0 || cross != 0 else { return nil }
        return atan2(cross, dot)
    }

    // Same existing contact signal and directional rule as applyGrabSpring.
    // This is not a new screen-distance curve or a whole-pose hold implementation.
    static func commandContactAttenuation(_ force: Vector2, enabled: Bool,
        directional: Bool, fade: Double, separationDirection d: Vector2) -> Vector2 {
        guard enabled, fade < 1 else { return force }
        if directional, d.lengthSquared > 0.25 {
            let along = force.dot(d)
            return along < 0 ? force - d * (along * (1 - fade)) : force
        }
        return force * fade
    }

    struct CommandDisplayEdgeOpening {
        let wall: HalfPlaneWall
        let spans: [ClosedRange<Double>]

        func openness(at point: Vector2, responseLength: Double) -> Double {
            let tangent = wall.normal.x == 0 ? point.x : point.y
            var depth = 0.0
            for span in spans {
                depth = max(depth, min(tangent - span.lowerBound, span.upperBound - tangent))
            }
            return PhysicsWorld.commandBoundaryFade(depth / responseLength)
        }
    }

    static func commandDisplayEdgeOpenings(displayIndex: Int, displays: [DisplayRegion]) -> [CommandDisplayEdgeOpening] {
        let frame = displays[displayIndex].frame
        let sides: [(normal: Vector2, offset: Double, facingEdge: KeyPath<BoardRect, Double>)] = [
            (.init(x: 1, y: 0), frame.minX, \.maxX),
            (.init(x: -1, y: 0), -frame.maxX, \.minX),
            (.init(x: 0, y: 1), frame.minY, \.maxY),
            (.init(x: 0, y: -1), -frame.maxY, \.minY)
        ]
        return sides.compactMap { side in
            let vertical = side.normal.x != 0
            let low = vertical ? frame.minY : frame.minX
            let high = vertical ? frame.maxY : frame.maxX
            let sign = side.normal.x + side.normal.y
            var openings: [ClosedRange<Double>] = []
            for (index, display) in displays.enumerated() where index != displayIndex {
                let neighbor = display.frame
                let edgeOffset = sign * neighbor[keyPath: side.facingEdge]
                guard abs(edgeOffset - side.offset) <= displayTouchTolerance else { continue }
                let start = max(low, vertical ? neighbor.minY : neighbor.minX)
                let end = min(high, vertical ? neighbor.maxY : neighbor.maxX)
                if end - start > displayTouchTolerance { openings.append(start...end) }
            }
            guard !openings.isEmpty else { return nil }

            // Merge adjacent openings before tapering their endpoints.
            var merged: [ClosedRange<Double>] = []
            for opening in openings.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                if let last = merged.last, opening.lowerBound <= last.upperBound + displayTouchTolerance {
                    merged[merged.count - 1] = last.lowerBound...max(last.upperBound, opening.upperBound)
                } else {
                    merged.append(opening)
                }
            }
            let spans = merged.map { span in
                let start = span.lowerBound == low ? -Double.infinity : span.lowerBound
                let end = span.upperBound == high ? Double.infinity : span.upperBound
                return start...end
            }
            return CommandDisplayEdgeOpening(wall: .init(normal: side.normal, offset: side.offset), spans: spans)
        }
    }

    private static func commandBoundaryFade(_ fraction: Double) -> Double {
        let t = Swift.max(0, Swift.min(fraction, 1))
        return t * t * (3 - 2 * t)
    }

    /// Fade only the outward load at a display edge. A connected seam opens
    /// just the overlapping span, with the same taper at either end.
    static func commandDisplayBoundaryLoad(_ force: Vector2, at point: Vector2,
        walls: [HalfPlaneWall], responseLength: Double, openings: [CommandDisplayEdgeOpening] = []) -> Vector2 {
        guard responseLength.isFinite, responseLength > 0 else { return force }
        var result = force
        func attenuate(at wall: HalfPlaneWall, opening: CommandDisplayEdgeOpening? = nil) {
            let length = wall.normal.length
            guard length.isFinite, length > 0 else { return }
            let normal = wall.normal / length
            let outward = result.dot(normal)
            guard outward < 0 else { return }
            let clearance = point.dot(normal) - wall.offset / length
            let fade = commandBoundaryFade(clearance / responseLength)
            let blocked = 1 - (opening?.openness(at: point, responseLength: responseLength) ?? 0)
            result -= normal * (outward * (1 - fade) * blocked)
        }
        for wall in walls { attenuate(at: wall) }
        for opening in openings { attenuate(at: opening.wall, opening: opening) }
        return result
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
        for (i, w) in state.patch { patchCenter += body.solverPositions[i] * w; patchWeight += w }
        if patchWeight > 0 { patchCenter *= 1.0 / patchWeight }
        // 方向。法向风格：受力面两端弦的法向（外环逆时针，右转90度朝外），shift切换内外。
        // 光标风格（决策152）：直接指向光标——「之后的鼠标移动是拉扯这个点」，
        // 往球里推就是按压、往外拉就是拉扯，方向隐含在光标怎么走里，不需要shift。
        var normal: Vector2
        var pullScale = 1.0
        switch settings.surfaceGestureStyle {
        case .normalPress:
            // A one-vertex patch still has a local tangent along the contour.
            let (start, end) = state.patch.count == 1 ? (body.prevVertex[first], body.nextVertex[first]) : (first, last)
            let chord = body.solverPositions[end] - body.solverPositions[start]
            normal = Vector2(x: chord.y, y: -chord.x).normalized(or: Vector2(x: 0, y: 1))
            if state.mode == .press { normal = normal * -1 }
        case .cursorPull:
            // 方向取「光标自按下以来走的方向」，而**不是**瞬时的受力面到光标的连线。
            // 后者不行：抓取弹簧会把整只球拖到光标处，受力面往往越过光标一点点，
            // 连线于是翻转成朝内，静止时反而把球皮往里按（本机实测受力面心1.4309对光标1.4272，
            // 内陷4.15 mm）。改成沿拖动方向取**超前量**：球皮落在光标后面才拉，追上了就不再施力。
            let travel = state.worldPoint - (state.origin ?? state.worldPoint)
            // No cursor travel means no pull, not a force pointing up the screen.
            let pullDir = travel.normalized(or: .zero)
            let lead = (state.worldPoint - patchCenter).dot(pullDir)
            let reference = Swift.max(settings.surfaceForcePatchWidth * 0.5, 1e-4)
            normal = pullDir
            pullScale = Swift.max(0.0, Swift.min(lead / reference, 1.0))
        }
        state.normal = normal == .zero ? nil : normal
        let centerIndex = state.patch[state.patch.count / 2].0
        let centroidNow = body.solverCentroid
        let rNow = body.solverPositions[centerIndex].distance(to: centroidNow)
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
        for (i, w) in state.patch { vAlong += body.solverVelocities[i].dot(normal) * w; wAll += w }
        if wAll > 0 {
            let v = vAlong / wAll
            if v > 0.5 * vMax { speedFade = max(0.0, (vMax - v) / (0.5 * vMax)) }
        }
        // 气量淡出（需求方2026-09-16）：气量很低时球皮松弛、内压几乎为零，整只气球撑不住物理量级的外力。
        // 本机复现：放气18次（气量约5%）时7.5 N把球皮压穿并翻转，面积变负、λ到1671、顶点速度1880 m/s；
        // 同样气量下2 N与4 N都稳定，纯拖动分毫不动。现实里瘪气球本来就是一按就折，不该吃满「按实的手劲」。
        let fill = b.gas.committedHandFillFraction
        let fillFade = min(max(fill / PhysicsWorld.surfaceForceFullFill, 0.0), 1.0)
        var maxPatchLambda = 0.0
        for (i, _) in state.patch {
            if i >= 0 && i < n {
                let next = body.nextVertex[i]
                let rest = body.restEdgeLengths[i]
                if next >= 0 && next < n && rest > 1e-12 {
                    let lam = (body.solverPositions[next] - body.solverPositions[i]).length / rest
                    maxPatchLambda = max(maxPatchLambda, lam)
                }
            }
            let prev = body.prevVertex[i]
            if prev >= 0 && prev < n {
                let rest = body.restEdgeLengths[prev]
                if rest > 1e-12 {
                    let lam = (body.solverPositions[i] - body.solverPositions[prev]).length / rest
                    maxPatchLambda = max(maxPatchLambda, lam)
                }
            }
        }
        let lMax = body.law.lambdaMax
        let localStretchFade = (lMax.isFinite && lMax > 1.0 && maxPatchLambda > 0.85 * lMax)
            ? max(0.0, min(1.0, (1.02 * lMax - maxPatchLambda) / (0.17 * lMax)))
            : 1.0
        var globalStretchFade = 1.0
        if body.keyframeSet != nil, lMax.isFinite, lMax > 1.0 {
            var maxBodyLambda = 0.0
            for i in 0..<n {
                let next = body.nextVertex[i]
                let rest = body.restEdgeLengths[i]
                if next >= 0 && next < n && rest > 1e-12 {
                    let lam = (body.solverPositions[next] - body.solverPositions[i]).length / rest
                    maxBodyLambda = max(maxBodyLambda, lam)
                }
            }
            if maxBodyLambda > 1.14 * lMax {
                globalStretchFade = max(0.0, min(1.0, (1.22 * lMax - maxBodyLambda) / (0.08 * lMax)))
            }
        }
        let stretchFade = localStretchFade * globalStretchFade
        let total = settings.surfaceForceNewtons * pressureGains(for: state.balloonID).command
            * (state.boosted ? settings.surfaceForceBoostMultiplier : 1.0)
            * pullScale
            * ramp * depthFade * speedFade * fillFade * stretchFade
        // A force fade ends the applied load, not the damping of existing local motion.
        let constrainedBody = grab?.balloonID == state.balloonID && pins[state.balloonID] == nil
        guard wAll > 0, constrainedBody || total > 0 else { return }
        var applied = [Vector2](repeating: .zero, count: n)
        let damping = max(settings.surfaceForceDamping, 0)
        // 局部阻尼相对气球自身的速度，不相对世界：按世界速度阻尼时，受力面等于被钉在屏幕上，
        // 按住不放同时拖动气球（需求方2026-09-15）会被这股阻尼刹住（实测光标走300 mm、气球只跟了80 mm）。
        let frameVelocity = body.solverCenterVelocity
        // Soft edges exempt whole-balloon drag, not the local pull on a held balloon.
        let dragged = drag?.id == b.id || grab?.balloonID == b.id
        let localizedCursorPull = constrainedBody && settings.surfaceGestureStyle == .cursorPull
        // The hand already handles partial seams with its existing tapered opening.
        let displayWalls = b.isRemoving || (settings.boundaryMode == .soft && dragged && !localizedCursorPull)
            ? [] : wallsForPosition(centroidNow)
        let edgeOpenings: [CommandDisplayEdgeOpening]
        if !b.isRemoving, settings.boundaryMode == .connected, settings.surfaceGestureStyle == .cursorPull,
           displayWalls.count < 4, let index = displayWallIndex(for: centroidNow) {
            edgeOpenings = Self.commandDisplayEdgeOpenings(displayIndex: index, displays: lastObstacles.displays)
        } else {
            edgeOpenings = []
        }
        for (i, w) in state.patch {
            let load = Self.commandDisplayBoundaryLoad(normal * (total * w / wAll),
                at: body.solverPositions[i], walls: displayWalls,
                responseLength: settings.surfaceForcePatchWidth * 0.5, openings: edgeOpenings)
            applied[i] += Self.commandContactAttenuation(load,
                enabled: ContactSolver.grabPenetrationFade,
                directional: ContactSolver.grabFadeDirectional,
                fade: body.selfPenetrationFade,
                separationDirection: body.selfPenetrationFadeDirection)
            if damping > 0 { applied[i] -= (body.solverVelocities[i] - frameVelocity) * (damping * body.solverMasses[i] * w) }
        }
        // 自平衡：净力按质量分摊扣回，净力矩按转动惯量分摊扣回。分摊用气球自身的质量分布（扣掉手的附加质量），
        // 否则手的质量占大头时反作用力几乎全部落回受力面，等于没施力。
        // 被抓取时（constrainedBody）按从结口量起的弧长平滑排除气嘴/颈部，避免反作用力抽打结口；
        // 未抓取（悬空/钉住）保持全周均匀分布与旧刚体阻尼。
        var net = Vector2.zero
        for f in applied { net += f }
        let hand = body.extraVertexMass
        @inline(__always) func bodyMass(_ i: Int) -> Double {
            hand.isEmpty ? body.solverMasses[i] : max(body.solverMasses[i] - hand[i], 1e-9)
        }
        let reactionWeights = constrainedBody ? Self.surfaceForceReactionWeights(body: body, bodyMass: bodyMass) : nil
        var wm = [Double](repeating: 0.0, count: n)
        var mTotal = 0.0
        for i in 0..<n {
            let m = (reactionWeights?[i] ?? 1.0) * bodyMass(i)
            wm[i] = m
            mTotal += m
        }
        if mTotal > 0 {
            for i in 0..<n { applied[i] -= net * (wm[i] / mTotal) }
        }
        // 力矩要绕质量中心扣，不是绕顶点平均：绕顶点平均扣时Σ(-perp(r)·α·m) = -α·perp(M·(质心 - 顶点平均))不为零，
        // 等于每子步给气球注入一股净力（实测拉扯14 N时气球以1.3 m/s飞出去）。扣完再收一次净力，保证合力严格为零。
        var com = Vector2.zero
        for i in 0..<n { com += body.solverPositions[i] * wm[i] }
        if mTotal > 0 { com *= 1.0 / mTotal }
        var torque = 0.0
        var inertia = 0.0
        for i in 0..<n {
            let r = body.solverPositions[i] - com
            torque += r.x * applied[i].y - r.y * applied[i].x
            inertia += wm[i] * r.lengthSquared
        }
        if inertia > 1e-12 {
            let alpha = torque / inertia
            for i in 0..<n {
                let r = body.solverPositions[i] - com
                applied[i] -= Vector2(x: -r.y, y: r.x) * (alpha * wm[i])
            }
        }
        if mTotal > 0 {
            var residual = Vector2.zero
            for f in applied { residual += f }
            for i in 0..<n { applied[i] -= residual * (wm[i] / mTotal) }
        }
        if !constrainedBody {
        // 刚体阻尼（决策87、91）：按住期间把整只气球的平移与自转也压住，等价于「手按着球」。只动刚体模态，不碰形变。
        // 刚体模态与力的分布都必须用积分实际用的质量（含手的附加质量），不能用扣掉手的`bodyMass`：
        // 手的附加质量是气球本身的十倍且全压在受力面上，按`bodyMass`分布时同一个「刚体」阻尼场在受力面上
        // 只产生十一分之一的减速度，等于刹住轻的球身、放过重的受力面，凭空造出绕受力面的转动
        // （本机实测按住不放时质心4 s绕锚点走出180 mm，关掉这项阻尼反而不滑；决策91）。
        let bodyDamping = max(settings.surfaceForceBodyDamping, 0)
        if bodyDamping > 0 {
            var mAll = 0.0
            var comAll = Vector2.zero
            for i in 0..<n { mAll += body.solverMasses[i]; comAll += body.solverPositions[i] * body.solverMasses[i] }
            guard mAll > 1e-12 else { return }
            comAll *= 1.0 / mAll
            let vc = body.solverCenterVelocity
            var angular = 0.0, inertiaAll = 0.0
            for i in 0..<n {
                let r = body.solverPositions[i] - comAll
                let rel = body.solverVelocities[i] - vc
                angular += body.solverMasses[i] * (r.x * rel.y - r.y * rel.x)
                inertiaAll += body.solverMasses[i] * r.lengthSquared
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
                let r = body.solverPositions[i] - comAll
                applied[i] -= (Vector2(x: -r.y, y: r.x) * omega + slip) * (rate * body.solverMasses[i])
            }
        }
        }
        for i in 0..<n { body.externalForces[i] += applied[i] }
    }

    /// Computes per-vertex self-balancing reaction weights for a grabbed body,
    /// smoothly excluding the neck/nozzle by inflated arc length from the knot.
    private static func surfaceForceReactionWeights(body: SoftBalloon,
                                                    bodyMass: (Int) -> Double) -> [Double] {
        let n = body.vertexCount
        var w = [Double](repeating: 1.0, count: n)
        guard let nz = body.nozzle, n > 0 else { return w }
        var s = [Double](repeating: .infinity, count: n)
        var queue: [Int] = []
        var head = 0
        for seed in [nz.knotA, nz.knotB, nz.lipA, nz.lipB] where seed >= 0 && seed < n {
            if s[seed] > 0 {
                s[seed] = 0.0
                queue.append(seed)
            }
        }
        while head < queue.count {
            let u = queue[head]
            head += 1
            let su = s[u]
            if su >= 0.082 { continue }
            let fwd = body.nextVertex[u]
            if fwd >= 0 && fwd < n {
                let cand = su + (body.solverPositions[fwd] - body.solverPositions[u]).length
                if cand < s[fwd] {
                    s[fwd] = cand
                    queue.append(fwd)
                }
            }
            let bwd = body.prevVertex[u]
            if bwd >= 0 && bwd < n {
                let cand = su + (body.solverPositions[u] - body.solverPositions[bwd]).length
                if cand < s[bwd] {
                    s[bwd] = cand
                    queue.append(bwd)
                }
            }
        }
        let regions = body.worldRegionInputs
        var throatVertices = Set<Int>()
        if regions.indices.contains(nz.regionIndex), regions[nz.regionIndex].isThroat {
            throatVertices.formUnion(regions[nz.regionIndex].vertexIDs)
        }
        for i in 0..<n {
            if throatVertices.contains(i) || s[i] <= 0.048 {
                w[i] = 0.0
            } else if s[i] < 0.082 {
                let t = (s[i] - 0.048) / 0.034
                w[i] = t * t * (3.0 - 2.0 * t)
            }
        }
        var rawTotal = 0.0
        var weightedTotal = 0.0
        for i in 0..<n {
            let mi = bodyMass(i)
            rawTotal += mi
            weightedTotal += w[i] * mi
        }
        if weightedTotal < 0.1 * rawTotal {
            for i in 0..<n { w[i] = 1.0 }
        }
        return w
    }

    private func retargetCursorPullPatch(body: SoftBalloon, state: inout SurfaceForceState, previousPoint: Vector2) {
        let point = state.worldPoint
        guard let origin = state.origin, let outward = state.originOutward,
              -(point - origin).dot(outward) > state.inwardPatchReach else {
            state.inwardContact = nil
            state.patch = makeSurfacePatch(body: body, worldPoint: point)
            return
        }

        if state.inwardContact == nil, let center = state.patch.first(where: { $0.1 == 1 })?.0 {
            // Entering a deep push captures the actual direction of the hand. Solver
            // motion or a small angle to the skin normal must not turn a straight push
            // into a slide across the material.
            let inward = outward * -1
            let entryDirection = (point - previousPoint).normalized(or: inward)
            let axis = entryDirection.dot(inward) > 0 ? entryDirection : inward
            state.inwardContact = .init(pointer: point, pointerTangent: .init(x: -axis.y, y: axis.x),
                                        patch: state.patch, center: center)
        }
        guard let contact = state.inwardContact else { return }

        let sideways = (point - contact.pointer).dot(contact.pointerTangent)
        if abs(sideways) < 1e-9 {
            state.patch = contact.patch
        } else {
            // A real change of direction still moves the load along the contacted
            // boundary. Query tangentially from the material anchor, away from the
            // opposite side that the actual pointer can have crossed by now.
            let tangent = Vector2(x: outward.y, y: -outward.x)
            let projected = body.solverPositions[contact.center] + tangent * sideways
            state.patch = makeSurfacePatch(body: body, worldPoint: projected, onLoopContaining: contact.center)
        }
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

    /// 受力面以离光标最近的轮廓为准，两侧各取半个受力宽度，权重为抬升余弦。
    private func makeSurfacePatch(body: SoftBalloon, worldPoint: Vector2,
                                  onLoopContaining vertex: Int? = nil) -> [(Int, Double)] {
        let positions = body.solverPositions
        let contactedLoop = vertex.flatMap { index in
            body.loopRanges.first { $0.start <= index && index < $0.start + $0.count }
        }
        let candidates = contactedLoop.map { $0.start..<($0.start + $0.count) } ?? positions.indices
        var center = candidates.lowerBound
        var best = Double.infinity
        if body.loopRanges.count > 1 {
            // Use edges to compare the hole and outer contours even when their
            // sampling densities differ. Walk the chosen contour via prev/next.
            for i in candidates {
                let next = body.nextVertex[i]
                let closest = PolygonMath.closestPoint(on: positions[i], positions[next], to: worldPoint)
                let distance = (closest - worldPoint).lengthSquared
                if distance < best {
                    best = distance
                    center = (closest - positions[i]).lengthSquared <= (closest - positions[next]).lengthSquared ? i : next
                }
            }
        } else {
            for i in candidates {
                let distance = positions[i].distance(to: worldPoint)
                if distance < best { best = distance; center = i }
            }
        }
        var half = max(settings.surfaceForcePatchWidth, 1e-4) * 0.5
        if let loop = body.loopRanges.first(where: { $0.start <= center && center < $0.start + $0.count }) {
            // A small rim can be shorter than the requested patch.
            // Keep its two arcs local and prevent counting the same vertices twice.
            var perimeter = 0.0
            for i in loop.start..<(loop.start + loop.count) {
                perimeter += positions[i].distance(to: positions[body.nextVertex[i]])
                if perimeter >= 4 * half { break }
            }
            half = min(half, perimeter * 0.25)
        }
        var before: [(Int, Double)] = [], after: [(Int, Double)] = []
        for direction in 0..<2 {
            var v = center
            var arc = 0.0
            while arc < half {
                let next = direction == 0 ? body.prevVertex[v] : body.nextVertex[v]
                if next == center { break }
                arc += body.solverPositions[v].distance(to: body.solverPositions[next])
                if arc > half { break }
                let w = 0.5 * (1.0 + cos(Double.pi * arc / half))
                if direction == 0 { before.insert((next, w), at: 0) } else { after.append((next, w)) }
                v = next
            }
        }
        return before + [(center, 1.0)] + after
    }

    private func inflate(_ b: BalloonInstance, mode: InflateMode, cursor: Vector2?) throws {
        // A disabled maximum-fill action must not seal an already open nozzle.
        if mode == .toMax && (isRigid || !settings.allowOverInflation) { return }
        if mode == .fillToStandard && !b.gas.needsStandardTopUp { return }
        let env = currentEnvironment
        let opts = currentOptions()
        let cursorChamber = try cursor.flatMap { try chamber(of: b.body, containing: $0) }
        // 充气时自动打结（默认开）：增加气量的操作先打结，避免刚放空自动解结（Q24）的气球一边充一边喷气乱飞
        if settings.autoTieOnInflate {
            switch mode {
            case .once, .toStandard, .fillToStandard, .toMax:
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
            try prepareFirstSharedWaterInput(b)
            b.gas.addPuff(volume: settings.singleInflateVolume, species: nextGas,
                          placement: settings.inflatePlacement, cursorChamber: cursorChamber, env: env,
                          smoothing: settings.singlePuffSmoothingDuration, allowOverInflation: settings.allowOverInflation)
            noteInflationSource(b, cursor: cursor, cursorChamber: cursorChamber)
        case .deflateOnce:
            b.gas.removePuff(volume: settings.singleDeflateVolume, placement: settings.deflatePlacement,
                             cursorChamber: cursorChamber, env: env, smoothing: settings.singlePuffSmoothingDuration)
        case .toStandard, .fillToStandard, .toMax:
            let target: GasNetwork.GasTarget = mode == .toMax ? .maximum : .standard
            if sharedWetReferenceBirths, nextGas == .liquidWater, b.gas.presetAddsWater(to: target, env: env) {
                try prepareFirstSharedWaterInput(b)
            }
            b.gas.rampTotal(to: target, species: nextGas, duration: settings.effectiveTransitionDuration, env: env,
                            increasingOnly: mode == .fillToStandard)
            // Preset amounts enter through the nozzle.
            if settings.inflatePlacement == .uniform { b.body.noteUniformGasInjection() }
            else { b.body.noteGasInjection(at: nil) }
        case .toEmpty:
            if b.gas.autoInflateEnabled { return }
            b.gas.rampTotal(to: .empty, species: .air, duration: settings.effectiveTransitionDuration, env: env)
        }
        _ = opts
    }

    /// Local fill source of added gas (Q63): the cursor when gas is placed there and the
    /// cursor is inside the balloon, otherwise the nozzle; none for uniform placement.
    private func noteInflationSource(_ b: BalloonInstance, cursor: Vector2?, cursorChamber: Int?) {
        switch settings.inflatePlacement {
        case .uniform: b.body.noteUniformGasInjection()
        case .cursor: b.body.noteGasInjection(at: cursorChamber != nil ? cursor : nil)
        case .nozzle: b.body.noteGasInjection(at: nil)
        }
    }

    /// Policy-selected interaction hit; the retained scalar does not define a gas interior.
    private func chamber(of body: SoftBalloon, containing p: Vector2) throws -> Int? {
        for (ci, region) in body.worldRegionInputs.enumerated() where !region.isThroat {
            if let domain = region.boundaryDomain {
                if (try? domain.containsInterior(p, in: body.solverPositions)) == true { return ci }
            } else if pointInPolygon(p, body.solverPositions, region.vertexIDs) { return ci }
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
        guard idA != idB, let a = instance(idA), let b = instance(idB), !a.isRemoving, !b.isRemoving else { return }
        let pa = SoftAnchor.knotMidpoint(balloon: a.body).position(in: a.body)
        let pb = SoftAnchor.knotMidpoint(balloon: b.body).position(in: b.body)
        rubberBands.append(RubberBand(id: nextBandID, balloonA: idA, endpoint: .balloon(idB),
                                      restLength: pa.distance(to: pb), stiffness: settings.rubberBandStiffness))
        chains[nextBandID] = RopeChain(count: PhysicsWorld.ropeBeadCount, from: pa, to: pb)
        nextBandID += 1
    }

    /// 窗口连接：`localPoint`为点击点相对窗口矩形原点的偏移；锚点取结中点到点击点连线与窗口矩形边界的交点（5.8）。
    private func connectToWindow(_ id: BalloonID, windowID: Int, localPoint: Vector2) {
        guard let a = instance(id), !a.isRemoving, let w = lastObstacles.windows.first(where: { $0.id == windowID && !$0.blocksAllBalloonLayers }) else { return }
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
        guard let a = instance(id), !a.isRemoving, let w = lastObstacles.windows.first(where: { $0.id == windowID && !$0.blocksAllBalloonLayers }),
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
        materialRopes.removeValue(forKey: connectionID)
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
        let valid = ids.filter { instance($0).map { !$0.isRemoving } ?? false }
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
    public static var membraneRelax: Double = 0.3
    /// Run the per-body prediction (beginSubstep), internal-constraint and shared-endpoint preparation stages one body per
    /// worker. Each stage touches only its own body; the body's provenance executor is lent to the
    /// worker for the stage. Failure checks run after the join in balloon order. Off: serial.
    /// Output is bit-identical either way (all probe modes; thread sanitizer clean); 20 balloons
    /// 32.6 -> 16.8 ms/frame wall on an M1 Pro.
    public static var parallelBodyStages = true
    /// Fewest balloons that use the parallel stages: below it the serial step is far inside the
    /// frame budget (3 balloons 3.6 ms) and waking worker cores would only cost energy.
    public static var parallelBodyStagesMinBalloons = 6
    static var membraneTransport: Double = 0.25
    /// `SolverOptions.storedVelocityExcludesTransport` for every body: each body's `velocities` read its real
    /// motion instead of the solver velocity, which carries the history transport. Readout only: the motion is
    /// bit-identical either way. Default on since 2026-12-06 (the user left it to the developers); off before.
    public static var storedVelocityExcludesTransport = true

    private func currentOptions() -> SolverOptions {
        var o = SolverOptions()
        let s = environment.softness.value
        o=SoftnessSolverOptions.applying(softness:s,to:o)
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
        // Q65. Reuse the existing reduced-quality tier only while opted in and
        // overloaded. Keep the two-pass stability floor and the same physical dt.
        if hostIsOverloaded && settings.effectiveReduceSolverIterationsWhenOverloaded {
            o.membraneIterations = min(iterations, max(2, PhysicsWorld.membraneIterations / 2))
        } else {
            o.membraneIterations = iterations
        }
        o.maxVertexSpeed = PhysicsWorld.maxVertexSpeed
        o.maxEdgeStretch = PhysicsWorld.maxEdgeStretch
        o.membraneSolver = PhysicsWorld.membraneSolver
        o.implicitMaxStride = PhysicsWorld.implicitMaxStride
        o.removeShapeMatchingSpin = true
        o.membraneRelax = PhysicsWorld.membraneRelax
        o.membraneTransport = PhysicsWorld.membraneTransport
        o.storedVelocityExcludesTransport = PhysicsWorld.storedVelocityExcludesTransport
        return o
    }

    private var frameCandidates: [ContactCandidate] = []
    /// 本帧处于L3降级的层级（诊断可读）。
    public private(set) var l3ActiveLayers: Set<BalloonLayer> = []
    /// 本帧深度重叠的气球对（数组下标，i<j）。
    private var deepPairs: [(Int, Int)] = []
    /// n×n布尔矩阵（i*n+j），供候选生成的排除闭包无哈希查询。
    private var deepPairMatrix: [Bool] = []
    /// Balloon-id pairs (smaller id first) that were deep in the last frame (see `deepOverlapExitBand`).
    private var deepPairIDs: Set<DeepPairKey> = []
    struct DeepPairKey: Hashable { let a: BalloonID, b: BalloonID
        init(_ x: BalloonID, _ y: BalloonID) { a = Swift.min(x, y); b = Swift.max(x, y) } }
    private var frameWalls: [HalfPlaneWall] = []
    /// 逐显示器的边界墙（多显示器且非「广域」时用；单显示器时与`frameWalls`等价）。
    private var frameWallsPerDisplay: [[HalfPlaneWall]] = []
    /// 判定两个显示器是否相邻的容差，m（约1 mm世界尺度）。
    static let displayTouchTolerance = 1e-3
    private var frameWindows: [(obstacle: WindowObstacle, sdf: RoundedRectSDF, movement: Vector2)] = []
    // Accepted integration origins for this substep only. A new desktop window
    // may cover them before physics runs; recovery cannot worsen that coverage.
    private var numericalWindowRecoveryOrigins: [BalloonID: [Vector2]] = [:]
    private var numericalWindowRecoverySides: [BalloonID: [Int: (normal: Vector2, offset: Double)]] = [:]
    private var numericalWindowRecoveryRegions: [BalloonID: Set<Int>] = [:]
    private var numericalWindowRecoveryNoExit: Set<BalloonID> = []
    /// 每个窗口第一次被看到的模拟时刻（决策173）。**刚出现的窗口要把接触修正渐进加上**：
    /// 窗口表是按`captureHz`采样的，一个窗口可能在它第一次出现的那一帧就已经整个盖住气球，
    /// 而那一帧没有`previousFrame`、走不了采样间扫掠，于是`resolveContact`在**一帧之内**
    /// 把每个顶点都推到窗口边界上——气球被压成一条，实测第0帧最小面积比只有**0.059**
    /// （需求方留档：「窗口快照30 Hz导致『出现那一帧就已压进气球』」）。
    /// 渐进加上之后气球有几帧时间挤出去或被推开，而不是当场拍扁。
    /// 2026-10-30起`applyCrowdingRetreat`还按「id还不在本表」认出新窗口：压得深的能退避球当帧退避
    /// （`newWindowRetreatEnabled`），不进接触，也就不经过这段渐进；其余的球照旧渐进。
    private var windowFirstSeen: [Int: Double] = [:]
    private var firstSubstepOfFrame = false
    private(set) var sharedNozzleContactExclusions: SharedNozzleContactExclusions?

    /// 拥挤与包裹的退避判定（需求方2026-09-16）。**必须在子步之前**：判定放在帧末时，
    /// 窗口出现的那一帧气球已经在子步里被压坏了（本机复现：全屏窗口压上来的第一帧面积比掉到0.006、
    /// 甚至多边形翻转成负面积，退避之后也回不来）。这里在任何接触解算之前就把它们挪走。
    /// `BALLOON_R141_IMMEDIATE_MOVING_WINDOW_RETREAT=1`, read once at process start (it was read from
    /// the environment every frame).
    private static let immediateMovingWindowRetreat =
        ProcessInfo.processInfo.environment["BALLOON_R141_IMMEDIATE_MOVING_WINDOW_RETREAT"] == "1"
    private func applyCrowdingRetreat(frameDt: Double) {
        guard canRetreat else { return }
        let crowded = windowLayerCrowding() > 1.0
        // Newly appearing or moving normal-layer windows may retreat an eligible ball before
        // per-vertex contact projection can flatten it (user-approved moving-window extension).
        // Keep the existing overlap measure and release policy; thresholds remain tunable diagnostics.
        let immediateMovingRetreat = PhysicsWorld.immediateMovingWindowRetreat
        let directRetreatWindows = PhysicsWorld.newWindowRetreatEnabled
            ? lastObstacles.windows.filter { w in
                w.layer == .normal && (windowFirstSeen[w.id] == nil ||
                    (immediateMovingRetreat && (w.velocity != .zero || (w.previousFrame.map { $0 != w.frame } ?? false))))
            } : []
        // `!b.retreatDisabled`：逐球「禁用退避」在这里拦掉拥挤、遮盖、压扁三条（IF-9）
        for b in balloons where !b.isRemoving && pins[b.id] == nil && b.layer == .normal && !b.retreatDisabled {
            // 被拖动中的气球默认退到窗口前方，且不打断拖拽（需求方2026-09-16）
            let engulfer = engulfingWindowID(b)
            // 被覆盖就直接退避（需求方2026-10-30「如果被覆盖住，直接触发退避，不需要反复计算」）：
            // 包围盒被同一块合并窗口区域盖住、遮盖比达到「遮盖退避阈值」时，本帧在子步之前就换层，
            // 不再等挤压量过阈值（决策134）、不再试预算内的局部出口（2026-10-25），也不等驻留期。
            // 原来这两条都不成立时球留在普通层，每帧对着整块窗口重解接触；挤压那条还要再攒满0.6秒
            // （组合运行记录过「严重卡顿，未到退避计时门」）。
            // 没盖满的球不受影响，仍走下面拥挤、压扁与帧末挤压路径的原驻留期。
            let covered = engulfer != nil
            let region = engulfer.flatMap { mergedWindowRegion(containing: $0) }
            let squeeze = b.body.worstSqueezeFraction()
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
            let crushHold = crushRetreatHold(b, areaDeficit: areaDeficit)
            let crushed = areaDeficit >= settings.areaDeficitThreshold && crushHold != false
            if PhysicsWorld.diagnosticRetreatCountsEnabled {
                PhysicsWorld.diagnosticWorstDeficit = Swift.max(PhysicsWorld.diagnosticWorstDeficit, areaDeficit)
                if crowded { PhysicsWorld.diagnosticRetreatCounts["拥挤成立", default: 0] += 1 }
                if covered { PhysicsWorld.diagnosticRetreatCounts["遮盖成立", default: 0] += 1 }
                if crushed { PhysicsWorld.diagnosticRetreatCounts["压扁成立", default: 0] += 1 }
            }
            // 新窗口深压即退避（需求方2026-10-30「不如直接退避」）：新窗口一出现就压得深，
            // 本帧在子步之前按挤压退避，不在几帧里把球推到边上压扁。压得浅的照旧走决策173 的渐进
            // （修订一：去掉浅压那段渐进会让cover7095/multi退化，与d1同一失败）。
            // 进入与挤压归还同口径（安全区重叠比），之后由`observeRetreated`放回。被盖满的走上面的遮盖。
            if !covered, !directRetreatWindows.isEmpty {
                let zone = b.body.solverBoundingBox.expanded(by: RetreatStateMachine.safetyMargin)
                let hits = directRetreatWindows.filter { $0.frame.intersects(zone) }
                // A moving obstacle must leave the normal layer before its first
                // pointwise projection. The old new-window 0.30 deep-cover gate
                // allowed an already moving window to fold a ball before retreat.
                // Preserve the tested shallow ramp for a new static window only.
                let movingHit = immediateMovingRetreat && hits.contains { w in
                    w.velocity != .zero || (w.previousFrame.map { $0 != w.frame } ?? false)
                }
                let newWindowDeepCover = !hits.isEmpty && RetreatStateMachine.windowOverlapRatio(windows: hits,
                    boundingBox: b.body.solverBoundingBox, include: { _ in true })
                    > PhysicsWorld.newWindowRetreatMinOverlap
                if movingHit || newWindowDeepCover {
                    if PhysicsWorld.diagnosticRetreatCountsEnabled {
                        let reason = hits.contains { windowFirstSeen[$0.id] == nil }
                            ? "新窗口深压退避" : "移动窗口深压退避"
                        PhysicsWorld.diagnosticRetreatCounts[reason, default: 0] += 1
                    }
                    b.retreat.forceRetreat(blockers: Set(hits.map(\.id)), crowded: false,
                                           speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
                    b.layer = retreatLayer(for: b)
                    b.layerIsExplicit = false
                    b.retreatEnteredTick = tick
                    newWindowRetreatTicks = newWindowRetreatTicks.filter { e in
                        balloons.contains { $0.id == e.key && $0.retreatEnteredTick == e.value } }
                    newWindowRetreatTicks[b.id] = tick
                    limitRetreatSpeed(b)
                    continue
                }
            }
            if !covered, !txnIsHeld(b.id),
               let pinch = closingWindowPinch(b) ?? (PhysicsWorld.closingWallPinch != 0 ? closingWallPinch(b) : nil) {
                // Keep the last accepted pose and velocity. Record a top pinch
                // so its return waits for clearance from the real window.
                b.retreat.forceRetreat(blockers: pinch.blockers, crowded: false,
                                       speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
                b.retreat.enteredClosedWindowCorridor = true
                if pinch.atTop {
                    b.retreat.topWindowRelease = .init(floor: b.body.solverBoundingBox.minY)
                }
                b.layer = retreatLayer(for: b)
                b.layerIsExplicit = false
                b.retreatEnteredTick = tick
                continue
            }
            guard crowded || covered || crushed else {
                if PhysicsWorld.diagnosticRetreatCountsEnabled {
                    PhysicsWorld.diagnosticRetreatCounts["三条都不成立", default: 0] += 1
                }
                // 施密特触发（决策164）：亏空刚好压在门限上的球会在门限两侧抖，
                // 每次回落一帧都把0.6秒的驻留计时清零，于是永远攒不满、永远退不掉
                // （debug档实测20只里有2只卡在0.353这个位置）。回落到门限的八成以内只是**不再累加**，
                // 不清零；真的松开了才清。No window holding it (`crushRetreatNeedsWindowHold`) counts as released.
                if areaDeficit < settings.areaDeficitThreshold * 0.8 || crushHold == false {
                    b.retreat.decayCrowd(frameDt)
                }
                continue
            }
            // 拥挤与压扁要连续成立一段时间才退避：原来是瞬时触发，窗口一压上来就退，来不及变形
            // 「被压扁」单独用一个长得多的驻留期（决策169）。被盖满的不等（见上方2026-10-30）。
            let delay = (crushed && !crowded && !covered)
                ? PhysicsWorld.crushRetreatDelay : PhysicsWorld.crowdRetreatDelay
            guard covered || b.retreat.tickCrowd(frameDt, delay: delay) else {
                if PhysicsWorld.diagnosticRetreatCountsEnabled {
                    PhysicsWorld.diagnosticRetreatCounts["驻留期未满", default: 0] += 1
                }
                continue
            }
            if PhysicsWorld.diagnosticRetreatCountsEnabled {
                PhysicsWorld.diagnosticRetreatCounts["真的退避了", default: 0] += 1
            }
            // 同时拥挤又被盖住时记成「遮盖」：按拥挤记的话，拥挤一解除就回普通层，
            // 下一帧又因为仍被盖住立刻退走，还会重新抽一次前后层。遮盖按遮盖比与滞回放回。
            b.retreat.forceRetreat(blockers: region?.memberIDs ?? engulfer.map { Set([$0]) } ?? [],
                                   crowded: crowded && !covered,
                                   covered: covered,
                                   crushed: !crowded && !covered && crushed,
                                   speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
            b.layer = retreatLayer(for: b)
            b.layerIsExplicit = false
            b.retreatEnteredTick = tick
            limitRetreatSpeed(b)
        }
    }

    /// The crush retreat only while a window would hold it (0 off, 1 bodies that hold liquid, 2 every body;
    /// default 2 since the user's 2026-12-06 decision, off before).
    ///
    /// The crush condition measures the area deficit against the standard area, whatever caused it, and its
    /// release (`observeCrushRelease`) asks only whether the normal-layer windows still cover the body. A body
    /// that holds less than its standard contents has that deficit with no window near it: a resting body of
    /// two water puffs, or two air puffs after a full deflate, is at about a quarter of its standard area (a
    /// deficit of about 0.75 against the default threshold 0.45). It crosses the crush dwell (3 s), retreats
    /// to another layer, is released by the same windows test after the shortest stay, returns, and starts
    /// over: a layer change about every 4 s, without end, and never asleep (the dwell and the retreat speed
    /// limit keep it ineligible). With the option the deficit counts only while the crush release would be
    /// blocked now (the same expression), so the crush never admits a retreat that its own release would end
    /// at once; under that condition, no window holding counts as released (the dwell decays).
    public static var crushRetreatNeedsWindowHold = 2
    /// nil: the option does not apply to this body or the deficit is below the Schmitt band (not evaluated);
    /// otherwise whether the crush release would be blocked now.
    private func crushRetreatHold(_ b: BalloonInstance, areaDeficit: Double) -> Bool? {
        switch PhysicsWorld.crushRetreatNeedsWindowHold {
        case 2: break
        case 1: guard b.gas.totalLiquidVolume > 0 else { return nil }
        default: return nil
        }
        guard areaDeficit >= settings.areaDeficitThreshold * 0.8 else { return nil }
        return RetreatStateMachine.crushReleaseBlocked(windows: lastObstacles.windows,
            boundingBox: b.body.solverBoundingBox, restBox: restReleaseBox(b),
            maxOverlap: PhysicsWorld.crushReleaseMaxOverlap)
    }

    // MARK: - Per-balloon idle sleep (Q65/R22 "idle sleep on by default", BalloonSleepOptions)
    //
    // Island rule (as World2's interaction groups): balloons whose bounding boxes come within
    // `sleepProximityMargin` of each other, or whose centroids are within deep-overlap reach
    // (the whole-body transport acts there without outline contact), same layer, form a
    // group. A group falls asleep
    // together once every member has been still for `stillSeconds`: no vertex moved faster than
    // `sleepMaxSpeed` frame to frame, nothing drifted more than `sleepMaxDrift` since the still
    // stretch began, gas amount unchanged, and nothing holds, attaches, retreats or inflates it.
    // A sleeping balloon is left out of the frame entirely (like a retiring one) and keeps its
    // exact state, so a wake resumes the same motion state, no pop. It wakes, with every sleeping
    // balloon near it, on: a command naming it; any settings change or disabled sleep; a display
    // change; a window appearing, disappearing, moving or changing near it; an awake balloon
    // (or an active jet) coming near; its layer or eligibility changing; the gas environment
    // changing. Awake balloons therefore never touch a sleeping one: contact is always solved
    // with both awake, so overlap cannot grow against a frozen body. Not saved: a restored
    // balloon starts awake.
    /// Frame-to-frame vertex speed (m/s) under which a balloon counts as still: 0.17 mm per 60 Hz
    /// frame, under 0.1 pt on screen (resting contact seams jiggle at 0.05-0.1 mm per frame; the
    /// period-2 pile cycle and visible flutters move 1-1.5 mm per frame and stay awake).
    public static var sleepMaxSpeed = 0.010
    /// Largest movement (m) since the still stretch began; slow creep beyond it restarts the clock.
    public static var sleepMaxDrift = 0.002
    /// Still within a jitter band (m; default 0, off): a frame in which some vertex moved faster than
    /// `sleepMaxSpeed` still counts as still while every vertex stays within this distance of the still
    /// anchor (the pose where the still stretch began). A resting pile's remaining motions are bounded
    /// cycles that go nowhere: a knot whose edge, shape, attachment and late contact passes fight each
    /// substep (Notes knot in a 20-balloon pile: those passes move v265/v0/v1 0.6-1.4 mm each way per
    /// substep, net +-5 mm/s; at frame level 0.2-0.33 mm jumps in 1 frame of 7, every vertex within
    /// 0.43 mm of the anchor) keeps the whole group awake for good. Real motion, even slow, leaves the band
    /// (the drift test alone allows `sleepMaxDrift`); a visible period-2 cycle (1-2 mm per frame) does too.
    /// Probe knob `sleepband` (mm).
    public static var sleepJitterBand = 0.0
    /// Bounding-box gap (m) that joins balloons into one sleep group / wakes a sleeping one.
    public static var sleepProximityMargin = 0.015
    /// Balloons asleep through the frame being stepped (counted by world aggregates).
    private var sleepingDuringStep: [BalloonInstance] = []
    private var sleepLastEnvironment: GasEnvironment?
    /// Bodies (in order) of the last stepped frame, whether that frame had sleepers, and the
    /// contact solver's per-vertex peer-penetration memory of the sleeping bodies (see
    /// `ContactSolver.setPairPenetration`), so sleep and wake never shift it onto other bodies.
    private var lastSteppedBodies: [(id: ObjectIdentifier, count: Int)] = []
    private var lastStepHadSleepers = false
    private var sleepPairPenetration: [ObjectIdentifier: [Double]] = [:]
    /// Ids of the balloons currently asleep (diagnostics).
    public var sleepingBalloonIDs: [BalloonID] { balloons.filter { $0.isSleeping }.map { $0.id } }

    private func sleepEligible(_ b: BalloonInstance) -> Bool { sleepIneligibility(b) == nil }

    /// Why a balloon may not sleep (nil: eligible); the reason names feed `diagnosticSleepHook`.
    private func sleepIneligibility(_ b: BalloonInstance) -> String? {
        let id = b.id
        guard !b.isRemoving, b.exitOffset.lengthSquared == 0 else { return "removing" }
        if grab?.balloonID == id || drag?.id == id || surfaceForce?.balloonID == id || inflateHold?.id == id { return "held" }
        if pins[id] != nil { return "pinned" }
        for band in rubberBands {
            if band.balloonA == id { return "band" }
            if case let .balloon(other) = band.endpoint, other == id { return "band" }
        }
        if sharedNodes.contains(where: { $0.members.contains(id) }) { return "shared" }
        if b.gas.jet.isActive || b.gas.hasSharedWetTimedCapacityPreset || b.gas.hasSharedWetPositiveCapacityPreset { return "gas" }
        if PhysicsWorld.liquidSurfacesEnabled && b.gas.totalLiquidVolume > 0 {
            if !PhysicsWorld.liquidSurfaceSleepsSettled { return "liquid" }
            if !b.body.liquidSurfacesSettled(env: environment.environment, maxOffset: PhysicsWorld.sleepMaxSpeed / 60,
                                             maxSpeed: PhysicsWorld.sleepMaxSpeed) { return "liquidSurface" }
        }
        let r = b.retreat
        if r.isRetreated { return "retreated" }
        if r.speedLimitRemaining > 0 { return "retreatSpeed" }
        if r.compressionDuration > 0 { return "compression" }
        if r.crowdDuration > 0 { return "crowd" }
        if b.normalLayerEntryRemaining > 0 { return "layerEntry" }
        if b.spawnFitWatchFramesRemaining > 0 { return "spawnFit" }
        if l3ActiveLayers.contains(b.layer) { return "l3" }
        if departedWindows[id] != nil { return "departedWindow" }
        return nil
    }

    /// Diagnostics (default nil): after each stepped frame, per awake balloon, the largest vertex
    /// move over the frame (m) and its vertex, the largest drift from the still anchor (m; 0 when
    /// no anchor), whether the gas amount changed, the ineligibility reason, and the group's
    /// still seconds. Reading only; the sleep decision is unchanged.
    public static var diagnosticSleepHook: ((_ id: BalloonID, _ moved: Double, _ vertex: Int, _ drift: Double,
                                             _ molesChanged: Bool, _ ineligible: String?, _ quietSeconds: Double) -> Void)?

    private func wakeFromSleep(_ b: BalloonInstance) {
        b.isSleeping = false
        b.sleepQuietSeconds = 0
        b.sleepQuietAnchor = []
        b.sleepLastDisplacement = 0
    }

    private static func expanded(_ r: BoardRect, _ m: Double) -> BoardRect {
        BoardRect(x: r.x - m, y: r.y - m, width: r.width + 2 * m, height: r.height + 2 * m)
    }

    /// Equal-area radius as the deep-overlap test uses it (`beginFrame`).
    private static func sleepRadius(_ b: BalloonInstance) -> Double {
        var a = 0.0
        for r in b.body.worldRegionInputs where !r.isThroat { a += Swift.max(r.area, 0) }
        return (a / Double.pi).squareRoot()
    }
    /// Two same-layer balloons interact when their outlines' boxes are within `extra` of each
    /// other or their centroids within deep-overlap reach (whole-body transport acts there at
    /// a distance, without outline contact), plus `extra`.
    private func sleepCoupled(_ a: BalloonInstance, _ b: BalloonInstance, boxA: BoardRect, boxB: BoardRect,
                              radiusA: Double, radiusB: Double, centroidA: Vector2, centroidB: Vector2, extra: Double) -> Bool {
        guard a.layer == b.layer else { return false }
        if rectsIntersect(PhysicsWorld.expanded(boxA, extra), boxB) { return true }
        let reach = PhysicsWorld.deepOverlapRatio * (radiusA + radiusB) + PhysicsWorld.deepOverlapExitBand + extra
        return centroidA.distance(to: centroidB) < reach
    }

    /// Same-layer proximity groups (indices into `list`).
    private func sleepGroups(_ list: [BalloonInstance]) -> [[Int]] {
        let boxes = list.map { $0.body.solverBoundingBox }, radii = list.map { PhysicsWorld.sleepRadius($0) }
        let centroids = list.map { PhysicsWorld.deepPairCentrePoint(of: $0.body) }
        var parent = Array(list.indices)
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
        for i in list.indices { for j in (i + 1)..<list.count where sleepCoupled(list[i], list[j], boxA: boxes[i], boxB: boxes[j],
                radiusA: radii[i], radiusB: radii[j], centroidA: centroids[i], centroidB: centroids[j], extra: PhysicsWorld.sleepProximityMargin) {
            let a = root(i), b = root(j); if a != b { parent[a] = b }
        } }
        var groups: [Int: [Int]] = [:]
        for i in list.indices { groups[root(i), default: []].append(i) }
        return groups.keys.sorted().map { groups[$0]! }
    }

    /// Wake rules, before the frame's integration. Returns the balloons that stay asleep.
    private func prepareIdleSleep(commands: [WorldCommand], precedingSettings: PhysicsSettings, precedingWindows: [WindowObstacle],
                                  precedingDisplays: [DisplayRegion], delta: Double) -> [BalloonInstance] {
        let sleepers = balloons.filter { $0.isSleeping }
        guard !sleepers.isEmpty else { return [] }
        var wakeAll = !settings.effectiveBalloonSleepOptions.enabled || precedingDisplays != lastObstacles.displays
            || (canRetreat && windowLayerCrowding() > 1.0)
        var wake = Set<BalloonID>()
        // Each `.applySettings` is compared with the settings in force just before it: the frame's commands
        // were applied before these rules run, so `settings` here already holds the last value sent.
        var settingsBeforeCommand = precedingSettings
        for c in commands {
            switch c {
            case let .applySettings(value):
                // Equal settings change nothing (`updateSettings` returns at once): the App sends them again when
                // only a material curve or an App-side preference was saved, which must not wake a still pile.
                // Any real change wakes every sleeper, as before 9ce7ce02.
                if value != settingsBeforeCommand { wakeAll = true }
                settingsBeforeCommand = value
            case .ordinaryBeginConnectionBatch, .disconnectConnection, .reconnectConnectionToWindowEdge:
                wakeAll = true
            case let .removeBalloon(id), let .inflate(id, _, _), let .setGas(id, _), let .inflateHoldBegin(id, _, _),
                 let .autoInflate(id, _), let .openNozzle(id), let .tieNozzle(id), let .surfaceForceBegin(id, _, _, _),
                 let .grabBegin(id, _), let .dragBegin(id, _), let .pin(id, _), let .unpin(id),
                 let .connectToWindow(id, _, _), let .connectToWindowEdge(id, _, _), let .setRetreatDisabled(id, _),
                 let .setNeckSoftnessOverride(id, _), let .setSizeMultiplier(id, _), let .setColor(id, _), let .setDecor(id, _):
                wake.insert(id)
            case let .connect(a, b):
                wake.insert(a); wake.insert(b)
            case let .bindForever(ids), let .disconnect(ids, _), let .setLayer(ids, _, _), let .selectionChanged(ids):
                wake.formUnion(ids)
            default:
                break
            }
        }
        if wakeAll {
            for b in sleepers { wakeFromSleep(b) }
            return []
        }
        for b in sleepers where b.layer != b.sleepLayer || !sleepEligible(b) { wake.insert(b.id) }
        // Windows that appeared, disappeared, moved or changed: their old and new extent.
        let m = PhysicsWorld.sleepProximityMargin
        let before = Dictionary(precedingWindows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var regions: [BoardRect] = []
        func union(_ a: BoardRect, _ b: BoardRect) -> BoardRect {
            let x0 = Swift.min(a.minX, b.minX), y0 = Swift.min(a.minY, b.minY)
            return BoardRect(x: x0, y: y0, width: Swift.max(a.maxX, b.maxX) - x0, height: Swift.max(a.maxY, b.maxY) - y0)
        }
        for w in lastObstacles.windows {
            let p = before[w.id]
            let moving = w.velocity.lengthSquared > 0 || (w.previousFrame.map { $0 != w.frame } ?? false)
            if let p, !moving, p.frame == w.frame, p.layer == w.layer, p.cornerRadius == w.cornerRadius,
               p.blocksAllBalloonLayers == w.blocksAllBalloonLayers { continue }
            var r = w.frame
            if let p { r = union(r, p.frame) }
            if let pf = w.previousFrame { r = union(r, pf) }
            regions.append(PhysicsWorld.expanded(r, m + w.velocity.length * delta * 2))
        }
        let present = Set(lastObstacles.windows.map { $0.id })
        for p in precedingWindows where !present.contains(p.id) { regions.append(PhysicsWorld.expanded(p.frame, m)) }
        let sleeperBoxes = sleepers.map { $0.body.solverBoundingBox }, sleeperRadii = sleepers.map { PhysicsWorld.sleepRadius($0) }
        let sleeperCentroids = sleepers.map { PhysicsWorld.deepPairCentrePoint(of: $0.body) }
        for (k, b) in sleepers.enumerated() where regions.contains(where: { rectsIntersect($0, sleeperBoxes[k]) }) {
            wake.insert(b.id)
        }
        // Awake balloons (newborns included) reaching a sleeping one; an active jet wakes its layer.
        for a in balloons where !a.isSleeping && !a.isRemoving {
            if a.gas.jet.isActive {
                for b in sleepers where b.layer == a.layer { wake.insert(b.id) }
                continue
            }
            let held = grab?.balloonID == a.id || drag?.id == a.id || surfaceForce?.balloonID == a.id
            let moved = a.sleepLastDisplacement.isFinite ? a.sleepLastDisplacement : 0.05
            let box = a.body.solverBoundingBox, radius = PhysicsWorld.sleepRadius(a), centroid = PhysicsWorld.deepPairCentrePoint(of: a.body)
            for (k, b) in sleepers.enumerated() where sleepCoupled(a, b, boxA: box, boxB: sleeperBoxes[k], radiusA: radius,
                    radiusB: sleeperRadii[k], centroidA: centroid, centroidB: sleeperCentroids[k], extra: m + 2 * moved + (held ? 10 * delta : 0)) {
                wake.insert(b.id)
            }
        }
        guard !wake.isEmpty else { return sleepers }
        // A woken balloon wakes every sleeping balloon of its group.
        for group in sleepGroups(sleepers) where group.contains(where: { wake.contains(sleepers[$0].id) }) {
            for k in group { wake.insert(sleepers[k].id) }
        }
        for b in sleepers where wake.contains(b.id) { wakeFromSleep(b) }
        return sleepers.filter { $0.isSleeping }
    }

    /// The stillness count also while idle sleep is off (the App's "静止气球休眠" switched off); nothing falls asleep then.
    /// On by default since Dec 2026 (previously off: the count stopped while idle sleep was off).
    ///
    /// `substepStaticFriction` mode 3 (default) holds a resting dry body by this count (`sleepQuietSeconds` > 0). With
    /// idle sleep off the count never runs, so mode 3 acts as mode 1 and a slack dry body creeps along the floor (two
    /// air puffs after a full deflate: Round 1.60 mm/s, Heart 1.78 mm/s over 6 s; asleep and still with idle sleep on).
    /// With the option the frames up to the first sleep of idle sleep on are the same with idle sleep off; after it the
    /// body keeps stepping under the same hold instead of sleeping.
    public static var quietCountWithoutSleep = true

    /// Stillness bookkeeping after a stepped frame; whole still groups fall asleep.
    private func commitIdleSleep(delta: Double) {
        let options = settings.effectiveBalloonSleepOptions
        let counting = options.enabled || PhysicsWorld.quietCountWithoutSleep
        let env = environment.environment
        let environmentChanged = sleepLastEnvironment.map { $0 != env } ?? false
        sleepLastEnvironment = env
        let live = balloons.filter { !$0.isRemoving }
        var quiet = [Bool](repeating: false, count: live.count)
        for (k, b) in live.enumerated() {
            if b.isSleeping { quiet[k] = true; continue }
            let pose = b.body.positions
            var moved = Double.infinity
            if pose.count == b.sleepLastPose.count {
                moved = 0
                for i in pose.indices { moved = Swift.max(moved, (pose[i] - b.sleepLastPose[i]).length) }
            }
            b.sleepLastDisplacement = moved
            let moles = b.gas.totalMoles
            // `sleepJitterBand`: a fast frame of a balloon that already has a still anchor is judged by the band.
            let band = PhysicsWorld.sleepJitterBand
            let fast = !(moved <= PhysicsWorld.sleepMaxSpeed * delta)
            let banded = band > 0 && fast && b.sleepQuietAnchor.count == pose.count
            var still = counting && !environmentChanged && (!fast || banded)
                && abs(moles - b.sleepLastMoles) <= 1e-9 * Swift.max(abs(moles), 1e-12) && sleepEligible(b)
            if still {
                if b.sleepQuietAnchor.count != pose.count { b.sleepQuietAnchor = pose }
                else {
                    let limit = banded ? Swift.min(band, PhysicsWorld.sleepMaxDrift) : PhysicsWorld.sleepMaxDrift
                    for i in pose.indices where (pose[i] - b.sleepQuietAnchor[i]).length > limit { still = false; break }
                }
            }
            if let hook = PhysicsWorld.diagnosticSleepHook {
                var mv = -1.0, mi = -1, drift = 0.0
                if pose.count == b.sleepLastPose.count {
                    for i in pose.indices { let d = (pose[i] - b.sleepLastPose[i]).length; if d > mv { mv = d; mi = i } }
                }
                if b.sleepQuietAnchor.count == pose.count {
                    for i in pose.indices { drift = Swift.max(drift, (pose[i] - b.sleepQuietAnchor[i]).length) }
                }
                hook(b.id, mv, mi, drift, abs(moles - b.sleepLastMoles) > 1e-9 * Swift.max(abs(moles), 1e-12),
                     sleepIneligibility(b), b.sleepQuietSeconds)
            }
            b.sleepLastPose = pose
            b.sleepLastMoles = moles
            quiet[k] = still
        }
        func restartStillness(_ b: BalloonInstance) {
            if b.isSleeping { wakeFromSleep(b) } else { b.sleepQuietSeconds = 0; b.sleepQuietAnchor = [] }
        }
        if !counting || environmentChanged {
            for b in live { restartStillness(b) }
            return
        }
        for group in sleepGroups(live) {
            if group.allSatisfy({ live[$0].isSleeping }) { continue }
            let mixed = group.contains { live[$0].isSleeping }
            if !mixed && group.allSatisfy({ quiet[$0] }) {
                let duration = group.map { live[$0].sleepQuietSeconds }.min()! + delta
                for k in group { live[k].sleepQuietSeconds = duration }
                if options.enabled && duration >= options.stillSeconds {
                    for k in group { live[k].isSleeping = true; live[k].sleepLayer = live[k].layer }
                }
            } else {
                for k in group { restartStillness(live[k]) }
            }
        }
    }

    private func beginFrame(frameDt: Double) {
        l3RigidPushLargest = 0
        returnExtrusionCapped.removeAll(keepingCapacity: true)
        returnExtrusionExits.removeAll(keepingCapacity: true)
        // 单帧位移上限的基准（决策181）：必须在`applyCrowdingRetreat`换层与子步开跑之前登记，
        // 否则帧首那条退避路径造成的位移就落在基准之外、量不到。
        for b in balloons {
            b.frameStartCentroid = b.body.solverCentroid
            if b.layer == .normal && b.lastFrameEndLayer != .normal {
                b.lastFrameEndLayer = .normal
                b.normalLayerEntryRemaining = PhysicsWorld.retreatSpeedLimitSeconds
            }
            b.normalLayerEntryRemaining = Swift.max(0, b.normalLayerEntryRemaining - frameDt)
            // `retreatReturnExtrusion`: the speed bound held a correction back in the last frame, so the entry does
            // not run out on this one, however long it is; it keeps the hair `recordFrameEndLayer`'s extension leaves
            // at a constant frame length (there the extended entry always stays above this frame's length, so this
            // only acts on a longer frame).
            if b.returnExtrusionHeldBack && b.layer == .normal && b.normalLayerEntryRemaining <= 0 {
                b.normalLayerEntryRemaining = frameDt * 1.000001 - frameDt
            }
        }
        applyCrowdingRetreat(frameDt: frameDt)
        noteDepartedWindows(frameDt: frameDt)
        // `retreatLayerEntryBound`: the entry window runs down by the frame; a layer set since the last frame end (by a
        // command, a pin, a grab restore, the frame-start crowd/covered/crush retreats) arms it for this frame.
        if PhysicsWorld.retreatLayerEntryBound != 0 {
            for b in balloons {
                b.layerEntryBoundRemaining = Swift.max(0, b.layerEntryBoundRemaining - frameDt)
                noteRetreatLayerEntry(b)
            }
        }
        // 刚体模式冻结/解冻
        let rigid = isRigid
        // `deepPairNeedsOverlap` 2: the balloons a window touched in the last frame (read before the reset).
        let windowTouched: Set<BalloonID> = PhysicsWorld.deepPairNeedsOverlap == 2
            ? Set(balloons.filter { $0.frameContacts.contains { $0.windowID != nil } }.map { $0.id }) : []
        for b in balloons {
            b.body.updateWorldFreeze(rigid:rigid, frameDt:frameDt, releaseDuration:settings.effectiveTransitionDuration)
            b.frameContacts.removeAll(keepingCapacity: true)
            b.contactNormals.removeAll(keepingCapacity: true)
        }
        #if DEBUG
        let parityWindows = frameWindows
        let parityFirstSeen = windowFirstSeen
        let parityLastSeen = lastSeenWindowFrames
        let parityTime = simTime
        let parityTick = tick
        let parityContexts = provenanceCheckGateContextParity ? balloons.map { ($0, makeExternalHardGateContext($0)) } : []
        if provenanceCheckGateContextParity {
            provenancePureContextPreservedCaches.append(windowFirstSeen == parityFirstSeen
                && lastSeenWindowFrames == parityLastSeen && frameWindows.count == parityWindows.count
                && zip(frameWindows, parityWindows).allSatisfy { pair in
                    pair.0.obstacle == pair.1.obstacle && pair.0.sdf == pair.1.sdf && pair.0.movement == pair.1.movement
                }
                && simTime == parityTime && tick == parityTick)
        }
        #endif
        // 边界墙（算法设计5.6的五种多显示器模式）。
        // 「广域」用全部显示器的外接矩形；其余模式逐屏建一组墙，气球按质心归属到某一屏。
        // 「连接」再把「与另一屏相邻且在该方向上有重叠」的那一侧墙去掉，等价于允许区域取矩形并集。
        (frameWalls, frameWallsPerDisplay) = boundaryWalls()
        // 窗口SDF与扫掠位移（只对本tick新出现的矩形变化做扫掠）
        // 记下每个窗口第一次被看到的时刻，并丢掉已经消失的（决策173）
        windowFirstSeen = windowFirstSeenAfterSample()
        frameWindows = lastObstacles.windows.map { w in (w, w.sdf, sampledWindowMovement(w)) }
        lastSeenWindowFrames = Dictionary(uniqueKeysWithValues: lastObstacles.windows.map { ($0.id, $0.frame) })
        // 气球间接触候选（按层级分组；共享气嘴成员互相排除气嘴邻域）
        var excludedVertexSets = balloons.map { _ in Set<Int>() }
        var sharedNodeIDs = [Int](repeating: -1, count: balloons.count)
        var nodeOf: [BalloonID: Int] = [:]
        for (ni, node) in sharedNodes.enumerated() { for id in node.members { nodeOf[id] = ni } }
        for (bi, b) in balloons.enumerated() {
            guard let nodeID = nodeOf[b.id] else { continue }
            sharedNodeIDs[bi] = nodeID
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
        sharedNozzleContactExclusions = nodeOf.isEmpty ? nil : SharedNozzleContactExclusions(
            groupIDs: sharedNodeIDs, vertices: excludedVertexSets)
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
            for r in b.worldRegionInputs where !r.isThroat { a += max(r.area, 0) }
            return (a / Double.pi).squareRoot()
        }
        let n = bodies.count
        // L3判定：按层统计标准面积填充率
        let l3Layers = l3FillLayers()
        l3ActiveLayers = l3Layers
        let centroids = deepPairCentres(bodies)
        #if DEBUG
        for (body, expected) in parityContexts {
            let dragged = (drag?.id == body.id) || (grab?.balloonID == body.id)
            let skipWalls = body.isRemoving || (settings.boundaryMode == .soft && dragged)
            let windows = body.layer == .normal ? frameWindows.filter { $0.obstacle.layer == body.layer }.map {
                ExternalWindowGate(obstacle: $0.obstacle, sdf: $0.sdf, movement: $0.movement,
                    ramp: windowContactRamp($0.obstacle, for: body))
            } : []
            let actual = ExternalHardGateContext(walls: skipWalls ? [] : wallsFor(body), windows: windows,
                contactFalloff: SoftBalloon.contactLambdaFalloff, rigid: l3ActiveLayers.contains(body.layer),
                numericalWallRoundoff: numericalHardWallRoundoff(for: body.body))
            provenanceGateContextParity.append(expected == actual)
        }
        #endif
        var nextDeepPairIDs = Set<DeepPairKey>()
        for i in 0..<n {
            for j in (i + 1)..<n where layers[i] == layers[j] && !balloons[i].isRemoving && !balloons[j].isRemoving {
                let d = centroids[i].distance(to: centroids[j])
                let ratio = l3Layers.contains(layers[i]) ? 1.0 : PhysicsWorld.deepOverlapRatio
                let key = DeepPairKey(balloons[i].id, balloons[j].id)
                // Only where a deep pair keeps its contour contact (the default endpoint route);
                // elsewhere deep pairs leave contour contact and the band would remove it early.
                let keepsContour = !ContactSolver.materialRunResponseEnabled && runtimeBackend == .ownedProduction
                    && (bodies[i].runtimeBackend == .reference || bodies[j].runtimeBackend == .reference)
                let band = keepsContour && deepPairIDs.contains(key) ? PhysicsWorld.deepOverlapExitBand : 0
                if d < ratio * (radii[i] + radii[j]) + band,
                   PhysicsWorld.deepPairNeedsOverlap == 0 || l3Layers.contains(layers[i])
                    || (PhysicsWorld.deepPairNeedsOverlap == 2 && (windowTouched.contains(balloons[i].id) || windowTouched.contains(balloons[j].id)))
                    || outlinesOverlap(bodies[i], bodies[j]) {
                    deepPairs.append((i, j))
                    deepPairMatrix[i * n + j] = true
                    deepPairMatrix[j * n + i] = true
                    nextDeepPairIDs.insert(key)
                }
            }
        }
        if !sleepingDuringStep.isEmpty {
            // A sleeping pair keeps its deep memory, so waking it does not restart the cycle.
            let asleep = Set(sleepingDuringStep.map { $0.id })
            for key in deepPairIDs where asleep.contains(key.a) || asleep.contains(key.b) { nextDeepPairIDs.insert(key) }
        }
        deepPairIDs = nextDeepPairIDs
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
        // Establish the endpoint route before candidate construction, rather
        // than only at final commit. Actual cross-body contacts remain shared.
        for b in balloons {b.body.useCurrentNumericalEndpoint = runtimeBackend == .ownedProduction && b.body.runtimeBackend == .reference}
        frameCandidates = contactSolver.buildCandidates(
            balloons: bodies, layers: layers,
            excluded: { i, j in
                // Centroid separation assists deep overlap, but cannot replace
                // contour contact on the default reference endpoint route.
                self.balloons[i].isRemoving || self.balloons[j].isRemoving
                    || (matrix[i * count + j] && (ContactSolver.materialRunResponseEnabled
                        || (!bodies[i].useCurrentNumericalEndpoint && !bodies[j].useCurrentNumericalEndpoint)))
            },
            sharedNozzleExclusions: sharedNozzleContactExclusions,
            skipLayers: l3Layers,
            frameDt: frameDt)
        firstSubstepOfFrame = true
    }

    private func substep(dt: Double) throws {
        let presetEmptyIDs=Set(balloons.filter { $0.gas.hasSharedWetTimedCapacityPreset }.map { $0.id })
        // Retain the accepted pose before gas/prediction/drag write this step.
        // Internal mechanics prepare a desired endpoint, not an already-committed
        // penetrating origin from which late contact must recover in full.
        let trackPreparedPose = runtimeBackend == .ownedProduction &&
            ContactSolver.materialRunResponseEnabled
        let preparedPoseOrigins: [BalloonID: [Vector2]] = trackPreparedPose
            ? Dictionary(uniqueKeysWithValues: balloons.filter {
                // Contact owns the accepted-to-desired path independently of
                // the constitutive material mode. Selected-reference ordinary
                // bodies also prepare a desired endpoint; leaving one at that
                // endpoint mixes time levels with peers reset to their origin
                // and bypasses the joint event limiter for its preparation.
                !l3ActiveLayers.contains($0.layer) &&
                    ($0.body.useCurrentNumericalEndpoint || $0.body.numericalConstraintResponseEnabled)
            }.map { ($0.id, $0.body.solverPositions) }) : [:]
        numericalWindowRecoveryOrigins = preparedPoseOrigins
        numericalWindowRecoverySides.removeAll(keepingCapacity: true)
        numericalWindowRecoveryRegions.removeAll(keepingCapacity: true)
        numericalWindowRecoveryNoExit.removeAll(keepingCapacity: true)
        defer {
            numericalWindowRecoveryOrigins.removeAll(keepingCapacity: true)
            numericalWindowRecoverySides.removeAll(keepingCapacity: true)
            numericalWindowRecoveryRegions.removeAll(keepingCapacity: true)
            numericalWindowRecoveryNoExit.removeAll(keepingCapacity: true)
        }
        contactSolver.discardContactNormalDamping()
        environment.advance(dt)
        let env = environment.environment
        let opts = currentOptions()
        if diagnosticConsumedInputObserver != nil {diagnosticRecordGrabInput(.substepEnvironment,dt:dt,env:env,tensionScale:opts.tensionScale)}
        let bodies = balloons.map { $0.body }
        let byID: [BalloonID: SoftBalloon] = Dictionary(uniqueKeysWithValues: balloons.map { ($0.id, $0.body) })

        try applyPressureDepthForSubstep()
        // Carry successful gas physical fields only through this same substep.
        // The begin consumer rebinds them after its actual geometry preparation.
        var preparedWetFields:[BalloonID:PreparedWetPhysicalField]=[:]
        // 1. 气体网络（含喷射推力）、喷流对他球、广域吸引
        if PhysicsWorld.parallelBodyStages && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons {
            // Each network updates only its own gas, regions and body forces (a shared reference
            // gas memo is locked and pure). The prepared wet fields go to per-body slots first.
            let gases = balloons.map { $0.gas }, nozzleOpen = balloons.map { !$0.body.isTied }
            let settings = self.settings, tensionScale = opts.tensionScale
            var fields = [PreparedWetPhysicalField?](repeating: nil, count: balloons.count)
            let errors = fields.withUnsafeMutableBufferPointer { buffer in
                let slots = buffer
                return forEachBodyConcurrently { _, k in
                    try gases[k].updateChecked(dt: dt, env: env, settings: settings,
                        tensionScale: tensionScale, nozzleOpen: nozzleOpen[k],
                        preparedWetField: { slots[k] = $0 })
                }
            }
            for (k, b) in balloons.enumerated() {
                if let error = errors[k] {
                    // Joined: the first failing body in balloon order, as the serial loop below names it.
                    provenancePhase = "gas_update"; provenanceBodyID = b.id; provenanceBody = b.body
                    throw error
                }
                if let field = fields[k] { preparedWetFields[b.id] = field }
            }
        } else {
        for b in balloons {
            do {
                try b.gas.updateChecked(dt: dt, env: env, settings: settings,
                    tensionScale:opts.tensionScale,nozzleOpen:!b.body.isTied,
                    preparedWetField:{preparedWetFields[b.id]=$0})
            } catch {
                // A refusal in this body's gas update names this body, so recovery retreats it, not the
                // body an earlier phase named last. Nothing is written when no gas update fails.
                provenancePhase = "gas_update"; provenanceBodyID = b.id; provenanceBody = b.body
                throw error
            }
        }
        }
        // A Command patch may move the temporary hand mass in this frame.
        // Prepare the same legal mass field before forces subtract/distribute it,
        // rather than mixing last-substep masses with the new patch allocation.
        if let state = surfaceForce, let b = instance(state.balloonID) {
            b.body.updateMasses(env: env, options: opts)
            try checkProvenanceBodyFailures(phase: "command_mass_preparation")
        }
        for b in balloons where b.gas.jet.isActive {
            for other in balloons where other !== b && other.layer == b.layer {
                applyJet(b.gas.jet, onto: other.body, env: env, options: opts)
            }
        }
        if settings.boundaryMode == .wideArea, let bounds = lastObstacles.allowedBounds {
            for b in balloons where !b.isRemoving {
                b.body.accumulateLateralAttraction(minX: bounds.minX, maxX: bounds.maxX,
                                                   displays: lastObstacles.displays)
            }
        }

        applySurfaceForce(dt: dt)
        let gravityMagnitude = abs(env.gravity.y)
        applyGrabSpring(dt: dt, gravityMagnitude: gravityMagnitude)
        applyMoveOrientation(dt: dt, gravityMagnitude: gravityMagnitude)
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

        let emptyExperimentExternalWork = Dictionary(uniqueKeysWithValues: balloons.map { b in
            (b.id, b.body.externalForces.contains { !$0.x.isFinite || !$0.y.isFinite || $0.x != 0 || $0.y != 0 })
        })
        // Publish the actual static display walls before membrane prediction.
        // No cached contact pose or previous-frame window surface is reused.
        for b in balloons {
            let dragged=(drag?.id == b.id) || (grab?.balloonID == b.id)
            let skip=b.isRemoving || (settings.boundaryMode == .soft && dragged)
            b.body.currentNumericalEndpointWallPlanes=(skip ? []:wallsFor(b))
                .filter{$0.velocity.lengthSquared==0}.map{($0.normal,$0.offset)}
        }
        // `retreatLayerEntryBound` 2: each bounded body's rigid velocity at the start of the substep, before the
        // prediction (the bound after the passes measures from the start carried along it).
        var layerEntryCarry: [BalloonID: Vector2] = [:]
        if PhysicsWorld.retreatLayerEntryBound == 2 {
            for b in balloons where b.layerEntryBoundRemaining > 0 && b.layer != .normal && !b.isRemoving {
                layerEntryCarry[b.id] = b.body.rigidVelocity().vc
            }
        }
        // 2. 预测与积分
        if PhysicsWorld.parallelBodyStages && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons {
            for b in balloons {
                provenancePhase = "begin_substep"; provenanceBodyID = b.id; provenanceBody = b.body
                try checkProvenanceFailureInjection()
            }
            let wet = balloons.map { preparedWetFields[$0.id] }
            let errors = forEachBodyConcurrently { body, k in
                try body.beginSubstep(dt: dt, env: env, options: opts, preparedWetField: wet[k])
            }
            for (k, b) in balloons.enumerated() {
                provenanceBodyID = b.id; provenanceBody = b.body
                if let error = errors[k] { throw error }
                if let failure = provenanceReentryFailure { throw failure }
            }
        } else {
        for b in balloons {
            provenancePhase = "begin_substep"; provenanceBodyID = b.id; provenanceBody = b.body
            try checkProvenanceFailureInjection()
            try b.body.beginSubstep(dt: dt, env: env, options: opts,preparedWetField:preparedWetFields[b.id])
            if let failure = provenanceReentryFailure { throw failure }
        }
        }
        try checkProvenanceBodyFailures(phase: "prediction")
        noteAngular("预测+膜")

        // 3. 拖动：整体平移使锚点跟随光标（框架速度 = 光标速度），单子步不超过10 m/s·dt
        if let d = drag, let b = instance(d.id) {
            let cur = d.anchor.position(in: b.body)
            var e = d.target - cur
            let maxStep = 10.0 * dt
            if e.length > maxStep {
                e = e * (maxStep / e.length)
                b.body.shiftPreviousAll(by: e)
                try checkProvenanceBodyFailures(phase: "history_transport")
            }
            b.body.translate(by: e)
        }

        try checkProvenanceBodyFailures(phase: "drag_projection")
        // Resolve genuine positive-preset growth overlap as whole-body retreat
        // before contact projection can fold either membrane. No tolerance or
        // solver-iteration escalation, and no retreat when the user forbids it.
        if canRetreat {
            for growing in balloons where growing.gas.hasSharedWetPositiveCapacityPreset &&
                !growing.isRemoving && growing.layer == .normal && !growing.layerIsExplicit &&
                !growing.retreatDisabled && pins[growing.id] == nil {
                guard sharedWetNormalPeerOverlap(growing) else {continue}
                growing.retreat.forceRetreat(blockers:[],crowded:true,
                    speedLimitSeconds:PhysicsWorld.retreatSpeedLimitSeconds)
                growing.layer=retreatLayer(for:growing)
                growing.layerIsExplicit=false;growing.retreatEnteredTick=tick
                limitRetreatSpeed(growing)
                let row:[String:Any] = ["event":"shared-wet-growth-retreat","bodyID":growing.id,
                    "tick":tick,"layer":String(describing:growing.layer),
                    "reason":"predicted_positive_growth_polygon_overlap"]
                if let data=try? JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]) {
                    FileHandle.standardError.write(data);FileHandle.standardError.write(Data([10]))
                }
            }
            // Candidates were assembled before prediction; update their layer
            // eligibility after the same whole-body retreat, before solving.
            frameCandidates.removeAll { balloons[$0.vertexBalloon].layer != balloons[$0.edgeBalloon].layer }
        }
        // Midpoint coupling enters before contact and internal membrane recovery. Generalized
        // endpoint motion must be seen by collision handling in the same substep.
        for band in rubberBands {
            _ = try projectMaterialRope(band,dt:dt)
            try checkProvenanceBodyFailures(phase:"material_rope_projection")
        }
        // 4. 接触：边界 → 窗口（SDF与扫掠）→ 气球间。L3层（超容量）用包围圆整体推出，不做逐顶点接触
        // Preserve the exact per-body wall selection made at the contact stage;
        // a later centroid shift must not silently select another display's walls.
        var substepWalls: [BalloonID: [HalfPlaneWall]] = [:]
        for b in balloons {
            let dragged = (drag?.id == b.id) || (grab?.balloonID == b.id)
            let skipWalls = b.isRemoving || (settings.boundaryMode == .soft && dragged)
            let rigid = l3ActiveLayers.contains(b.layer)
            let walls = skipWalls ? [] : wallsFor(b)
            substepWalls[b.id] = walls
            b.body.currentNumericalEndpointWallPlanes=walls.filter{$0.velocity.lengthSquared==0}.map{($0.normal,$0.offset)}
            b.heldWallContacts.removeAll(keepingCapacity: true)
            if !rigid, b.layer != .normal, b.retreat.speedLimitRemaining > 0, !txnIsHeld(b.id),
               (PhysicsWorld.closingWallPinch != 0 && isContactWindowRetreat(b))
                || (PhysicsWorld.recoveryRetreatEasesOut && !PhysicsWorld.recoveryRetreatEasesOutAfterPasses
                    && b.retreat.enteredByRefusalRecovery == true) {
                boundCorridorRetreatRecovery(b, dt: dt)
                if let hook = SoftBalloon.diagnosticAnyStageHook { hook("1.6限幅", b.body) }
            }
            if !skipWalls {
                for wall in walls {
                    if rigid { projectWallRigid(wall, on: b, dt: dt) } else { projectWallRecording(wall, on: b, dt: dt) }
                    try checkProvenanceBodyFailures(phase: "wall_projection")
                }
            }
            if !rigid {try b.body.projectStaticWallMaterialOrder()}
            if b.layer == .normal {
                if !rigid {prepareCoveredWindowRecovery(on:b,walls:walls)}
                if rigid { projectWindowsRigid(on: b, dt: dt) } else { projectWindows(on: b, dt: dt) }
                try checkProvenanceBodyFailures(phase: "window_projection")
            }
            if let hook = SoftBalloon.diagnosticAnyStageHook { hook("1.7墙窗", b.body) }
        }
        func refreshNumericalContactSupport() {
            contactSolver.numericalTranslationEnabled=balloons.map { b in
                pins[b.id] == nil && drag?.id != b.id
            }
            // Current frame observations already include the real wall/window
            // normals. Ball contacts remain in the coupled solver, not supports.
            // Grab is a force spring, so it keeps its finite existing mobility.
            contactSolver.numericalSupportNormals=balloons.map { b in
                b.frameContacts.filter{!$0.isBalloon}.map{$0.normal}
            }
        }
        refreshNumericalContactSupport()
        provenancePhase = "shared_contacts"; provenanceBody = nil; provenanceBodyID = nil
        try checkProvenanceFailureInjection()
        if !frameCandidates.isEmpty {
            contactSolver.project(frameCandidates, balloons: bodies, friction: settings.balloonFriction, dt: dt)
            try checkProvenanceBodyFailures(phase: "shared_contacts")
            if let hook = SoftBalloon.diagnosticAnyStageHook { for b in bodies { hook("1.9球间", b) } }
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
            let centroids = bodies.map { $0.solverCentroid }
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
                let ma = bodies[i].solverTotalMass, mb = bodies[j].solverTotalMass
                let fa = mb / Swift.max(ma + mb, 1e-12), fb = ma / Swift.max(ma + mb, 1e-12)
                shift[i] += dir * (PhysicsWorld.deepOverlapStep * fa)
                shift[j] += dir * (-PhysicsWorld.deepOverlapStep * fb)
            }
            for (k, body) in bodies.enumerated() {
                var s = shift[k]
                let len = s.length
                if len <= 0 { continue }
                if len > PhysicsWorld.deepOverlapTotalStep { s = s * (PhysicsWorld.deepOverlapTotalStep / len) }
                body.shiftPreviousAll(by: s)
                try checkProvenanceBodyFailures(phase: "history_transport")
                body.translate(by: s)
                try checkProvenanceBodyFailures(phase: "shared_transport")
            }
        }
        // 深度重叠的整体分离：沿质心连线按质量比例把两球推开（当作搬运，不注入速度），每对每子步最多deepOverlapStep，
        // 每只气球累计后限幅到deepOverlapTotalStep
        if !deepPairs.isEmpty {
            var shift = [Vector2](repeating: .zero, count: bodies.count)
            let centroids = deepPairCentres(bodies)
            // See `deepPairCancelsApproach`: each paired body's mass-weighted motion so far in
            // this substep, and the history share of its push.
            let inelastic = PhysicsWorld.deepPairCancelsApproach > 0
            var historyShift = inelastic ? [Vector2](repeating: .zero, count: bodies.count) : []
            var motion = inelastic ? [Vector2?](repeating: nil, count: bodies.count) : []
            func bodyMotion(_ k: Int) -> Vector2 {
                if let m = motion[k] { return m }
                let b = bodies[k], x = b.solverPositions, p = b.solverPreviousPositions, w = b.solverMasses
                var s = Vector2.zero, mt = 0.0
                for v in 0..<b.vertexCount { s += (x[v] - p[v]) * w[v]; mt += w[v] }
                let m = mt > 0 ? s * (1.0 / mt) : .zero
                motion[k] = m
                return m
            }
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
                for r in a.worldRegionInputs where !r.isThroat { ra += max(r.area, 0) }
                for r in b.worldRegionInputs where !r.isThroat { rb += max(r.area, 0) }
                let ratio = l3ActiveLayers.contains(balloons[i].layer) ? 1.0 : PhysicsWorld.deepOverlapRatio
                let target = ratio * ((ra / Double.pi).squareRoot() + (rb / Double.pi).squareRoot())
                let gap = target - d
                if let hook = PhysicsWorld.diagnosticDeepPairHook {
                    hook(a, b, d, target, gap <= 0 ? 0 : min(gap, PhysicsWorld.deepOverlapStep),
                         PhysicsWorld.diagnosticVerticesInside(a, b), PhysicsWorld.diagnosticVerticesInside(b, a))
                }
                if gap <= 0 { continue }
                let step = min(gap, PhysicsWorld.deepOverlapStep)
                let ma = a.solverTotalMass, mb = b.solverTotalMass
                let fa = mb / max(ma + mb, 1e-12), fb = ma / max(ma + mb, 1e-12)
                shift[i] += dir * (-step * fa)
                shift[j] += dir * (step * fb)
                if inelastic {
                    // Mode 2: only a push that closes the pair's whole remaining gap (a resting
                    // support) cancels the approach; a deeper overlap stays pure transport.
                    let cancels = PhysicsWorld.deepPairCancelsApproach == 1 || gap <= PhysicsWorld.deepOverlapStep
                    let approach = cancels ? Swift.max(0, -(bodyMotion(j) - bodyMotion(i)).dot(dir)) : 0
                    let kept = Swift.max(0, step - approach)
                    historyShift[i] += dir * (-kept * fa)
                    historyShift[j] += dir * (kept * fb)
                }
            }
            for (k, body) in bodies.enumerated() {
                var s = shift[k]
                let len = s.length
                if len <= 0 { continue }
                var scale = 1.0
                if len > PhysicsWorld.deepOverlapTotalStep { scale = PhysicsWorld.deepOverlapTotalStep / len; s = s * scale }
                let h = inelastic ? historyShift[k] * scale : s
                if !inelastic || h.lengthSquared > 0 {
                    body.shiftPreviousAll(by: h)
                    try checkProvenanceBodyFailures(phase: "history_transport")
                }
                body.translate(by: s)
                try checkProvenanceBodyFailures(phase: "shared_transport")
            }
        }

        // 5. 腔面积 → 逐边 → 形状匹配
        noteAngular("接触")
        // With no command hold, pin, band, shared node, stage hook or angular budget, every step
        // from the internal constraints to the shared endpoint preparation reads and writes only
        // its own body, so each body runs them all in one parallel stage (see
        // `prepareInternalToEndpointConcurrently`).
        let fusedToEndpoint = PhysicsWorld.parallelBodyStages
            && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons
            && runtimeBackend == .ownedProduction && surfaceForce == nil && pins.isEmpty && rubberBands.isEmpty
            && sharedNodes.isEmpty && SoftBalloon.diagnosticAnyStageHook == nil && !PhysicsWorld.debugAngularBudget
        if fusedToEndpoint {
            try prepareInternalToEndpointConcurrently(dt: dt, env: env, options: opts,
                presetEmpty: balloons.map { presetEmptyIDs.contains($0.id) },
                walls: balloons.map { substepWalls[$0.id] ?? [] })
        } else {
        if PhysicsWorld.parallelBodyStages && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons {
            let empty = balloons.map { presetEmptyIDs.contains($0.id) }
            _ = forEachBodyConcurrently { body, k in
                body.projectInternalConstraints(dt: dt, env: env, options: opts, presetEmpty: empty[k])
            }
            try checkProvenanceBodyFailures(phase: "internal_constraints")
        } else {
        for b in balloons {
            b.body.projectInternalConstraints(dt: dt, env: env, options: opts, presetEmpty:presetEmptyIDs.contains(b.id))
            try checkProvenanceBodyFailures(phase: "internal_constraints")
        }
        }
        noteAngular("面积+边+形状")

        // 6. 附着：贴住、橡皮筋、打结、共享气嘴粒子
        // 抓取不在这里：自决策131改成弹簧之后走的是`applyGrabSpring`（每子步在约束之前施力）。
        // 原来这里还留着一段位置式投影，条件是`!grabSpringEnabled`，也就是从未执行过（决策149）；
        // 它携带的渐进阻力与「外力生效时放软」已搬进`applyGrabSpring`（决策151），这段已删除。
        // Command holds the body frame, not each vertex. This is BEFORE late
        // walls/contacts: they may still move it to a safe endpoint. Never snap
        // back after contact acceptance or recapture a drifting hold target.
        if let state = surfaceForce, let g = grab, g.balloonID == state.balloonID,
           let b = instance(state.balloonID), pins[state.balloonID] == nil {
            // Remove only the best-fit rigid rotation. Material deformation remains intact.
            if let angle = Self.commandBodyRotation(reference: state.heldBodyReference,
                current: b.body.solverPositions, weights: state.heldBodyWeights) {
                b.body.rotate(by: -angle)
            }
            var delta = g.target - g.anchor.position(in: b.body)
            let distance = delta.length
            let maximum = g.maxFollowSpeed * dt
            if distance > maximum, distance > 0 { delta *= maximum / distance }
            b.body.translate(by: delta)
            try checkProvenanceBodyFailures(phase: "command_body_attachment")
        }
        for (id, pin) in pins.sorted(by: { $0.key < $1.key }) {
            if let b = instance(id) { pin.project(balloon: b.body, dt: dt) }
            try checkProvenanceBodyFailures(phase: "pin_projection")
        }
        for band in rubberBands {
            if materialRopes[band.id] != nil {continue}
            guard let a = instance(band.balloonA) else { continue }
            let anchorA = SoftAnchor.knotMidpoint(balloon: a.body)
            switch band.endpoint {
            case let .balloon(idB):
                guard let bb = instance(idB) else { continue }
                band.project(balloonA: a.body, anchorA: anchorA, balloonB: bb.body,
                             anchorB: SoftAnchor.knotMidpoint(balloon: bb.body), fixedPoint: nil, dt: dt)
            try checkProvenanceBodyFailures(phase: "rubber_band_projection")
            case let .window(wid, offset):
                guard let w = lastObstacles.windows.first(where: { $0.id == wid }) else { continue }
                guard let p = windowBandPoint(band, frame: w.frame, offset: offset) else { continue }
                band.project(balloonA: a.body, anchorA: anchorA, balloonB: nil, anchorB: nil, fixedPoint: p, dt: dt)
            try checkProvenanceBodyFailures(phase: "rubber_band_projection")
            }
        }
        for b in balloons {
            b.body.projectKnot(dt: dt)
            try checkProvenanceBodyFailures(phase: "knot_projection")
        }
        for node in sharedNodes {
            node.project(balloons: byID, dt: dt)
            try checkProvenanceBodyFailures(phase: "shared_node_projection")
        }

        try checkProvenanceBodyFailures(phase: "attachment_projection")
        // 6.5 附着之后再夹一次逐边拉伸：`projectInternalConstraints`末尾那道兜底在附着之前，
        // 抓取与按压会把边重新拉开，实测5 N单点按压下notes最大边λ到11.06、treble到16.50（λ_max只有4.5），
        // 被拉长的那段轮廓直接扫过对面的轮廓造成自交，且穿过之后接触的内外判定翻转，再也回不来（决策113）。
        if opts.maxEdgeStretch.isFinite {
            for b in balloons {
                b.body.clampEdgeStretch(opts.maxEdgeStretch)
                try checkProvenanceBodyFailures(phase: "edge_clamp")
            }
        }
        // 翻转区兜底（决策123）：面积变负后没有任何既有约束救得回来
        if PhysicsWorld.unfoldRate > 0 {
            for b in balloons {
                b.body.unfoldInvertedRegions(rate: PhysicsWorld.unfoldRate, floor: PhysicsWorld.unfoldFloor)
                try checkProvenanceBodyFailures(phase: "unfold_projection")
            }
        }

        try checkProvenanceBodyFailures(phase: "late_internal_projection")
        if let hook = SoftBalloon.diagnosticAnyStageHook { for b in balloons { hook("6.5附着", b.body) } }
        } // !fusedToEndpoint
        // 7. 速度回算与阻尼
        noteAngular("附着")
        var jointStaticBodyIDs=Set<BalloonID>()
        let recordPeerSupports = runtimeBackend == .ownedProduction &&
            !ContactSolver.materialRunResponseEnabled && bodies.count > 1 && !frameWindows.isEmpty
        var peerSupports = recordPeerSupports
            ? Array(repeating:[Int:[ContactSolver.LateWindowSupport]](),count:bodies.count) : []
        var recoveryTransport:[BalloonID:(normal:Vector2,amount:Double,materialCenter:Vector2)]=[:]
        if runtimeBackend == .ownedProduction {
            // Prepare all local endpoints first. In particular, an owned safe
            // hold must be chosen BEFORE the other body receives shared correction.
            if fusedToEndpoint {
                // Prepared in the per-body stage after the internal constraints.
            } else if PhysicsWorld.parallelBodyStages && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons {
                // Walls and the static material order stay serial (world methods); the per-body
                // endpoint preparation that follows reads only its own body.
                for b in balloons {
                    provenancePhase="shared_endpoint_prepare";provenanceBodyID=b.id;provenanceBody=b.body
                    b.body.currentNumericalEndpointWallPlanes=(substepWalls[b.id] ?? []).filter{$0.velocity.lengthSquared==0}.map{($0.normal,$0.offset)}
                    for wall in substepWalls[b.id] ?? [] {projectWallRecording(wall,on:b,dt:dt,normalOnly:true)}
                    try b.body.projectStaticWallMaterialOrder()
                }
                let errors = forEachBodyConcurrently { body, _ in
                    try body.prepareEndpointForSharedFinalContact()
                    body.noteReferenceBendingStage("6.25.prepared-endpoint")
                }
                for (k, b) in balloons.enumerated() {
                    provenancePhase="shared_endpoint_prepare";provenanceBodyID=b.id;provenanceBody=b.body
                    if let error = errors[k] { throw error }
                }
            } else {
            for b in balloons {
                provenancePhase="shared_endpoint_prepare";provenanceBodyID=b.id;provenanceBody=b.body
                b.body.currentNumericalEndpointWallPlanes=(substepWalls[b.id] ?? []).filter{$0.velocity.lengthSquared==0}.map{($0.normal,$0.offset)}
                for wall in substepWalls[b.id] ?? [] {projectWallRecording(wall,on:b,dt:dt,normalOnly:true)}
                try b.body.projectStaticWallMaterialOrder()
                // Every contact route chooses the terminal shape here, before the
                // late window/wall/peer passes, so contact has the last word. The
                // endpoint repairs (mouth rescue, hole arc, crossings) ran after
                // the late peer closure on the default route: a knot pressed flat
                // against another balloon was rescued back into it every substep.
                try b.body.prepareEndpointForSharedFinalContact()
                b.body.noteReferenceBendingStage("6.25.prepared-endpoint")
            }
            }
            if ContactSolver.materialRunResponseEnabled {
                // Keep all prepared material/drag/attachment motion as one absolute
            // desired endpoint. Every existing late round starts at the previous
            // accepted intermediate pose and chases this SAME endpoint.
            var desiredPositions: [[Vector2]]?
            if !preparedPoseOrigins.isEmpty {
                desiredPositions=balloons.map { instance in
                    let target=instance.body.solverPositions
                    guard let exit=numericalWindowRecoverySides[instance.id]?.values.first else {return target}
                    // Add one rigid recovery component to the prepared material
                    // target, not to the live pose before gas/area preparation.
                    // Outer boundary and holes receive exactly the same delta.
                    let amount=min(target.reduce(0.0){max($0,exit.offset-$1.dot(exit.normal))},
                                   numericalWindowRecoveryBudget(for:instance))
                    let delta=exit.normal*amount
                    if amount>0,!target.isEmpty {
                        recoveryTransport[instance.id]=(exit.normal,amount,
                            target.reduce(Vector2.zero,+)*(1.0/Double(target.count)))
                    }
                    return target.map{$0+delta}
                }
                for b in balloons {
                    guard let origin=preparedPoseOrigins[b.id],origin.count==b.body.vertexCount else {continue}
                    b.body.restoreSharedContactOrigin(origin)
                }
                // Preserve the already prepared history. Contact's desired-pose
                // mode writes positions only, so final-position minus this history
                // gives actual constrained velocity, not a second transport kick.
                try checkProvenanceBodyFailures(phase:"shared_desired_pose_origin")
            }
            // Every body has chosen its terminal shape before these shared solves.
            let count=bodies.count
            func currentSharedContacts()->[ContactCandidate] {
                return contactSolver.buildCandidates(balloons:bodies,layers:balloons.map{$0.layer},
                // The coarse deep-pair transport may assist separation, but
                // cannot remove the numerical bodies from real final contact
                // or from the endpoint validator's current candidate set.
                excluded:{i,j in self.balloons[i].isRemoving || self.balloons[j].isRemoving ||
                    (self.deepPairMatrix[i*count+j]
                    && !bodies[i].useCurrentNumericalEndpoint && !bodies[j].useCurrentNumericalEndpoint)},
                sharedNozzleExclusions:sharedNodes.isEmpty ? nil:sharedNozzleContactExclusions,
                skipLayers:l3ActiveLayers,frameDt:dt,materialInteriors:true,includeSelf:false)
            }
            // Same layer/deep-pair/invalid-speed policy as currentSharedContacts.
            // No distance filter here: the frozen proposal determines its own
            // broad-phase reach, including an initially non-contacting pair.
            let closureSpeeds=bodies.map{$0.maxSpeed()}
            var externalClosurePairs:[(Int,Int)]=[]
            // Removing bodies are already absent from birth occupancy and deep
            // pairs; their exit animation must not enter active material contact.
            for bi in bodies.indices {
                if balloons[bi].isRemoving {continue}
                if !closureSpeeds[bi].isFinite || closureSpeeds[bi]>100 || l3ActiveLayers.contains(balloons[bi].layer) {continue}
                for bj in bodies.indices where bj>bi {
                    if balloons[bj].isRemoving {continue}
                    if !closureSpeeds[bj].isFinite || closureSpeeds[bj]>100 || balloons[bi].layer != balloons[bj].layer {continue}
                    if !bodies[bi].useCurrentNumericalEndpoint && !bodies[bj].useCurrentNumericalEndpoint {continue}
                    if deepPairMatrix[bi*count+bj] && !bodies[bi].useCurrentNumericalEndpoint && !bodies[bj].useCurrentNumericalEndpoint {continue}
                    externalClosurePairs.append((bi,bj))
                }
            }
            refreshNumericalContactSupport()
            // Static position constraints share the SAME material-domain solve
            // as holes and other balloons. Early impact/friction remains above.
            if ContactSolver.materialRunResponseEnabled {
                jointStaticBodyIDs=Set(balloons.filter{!l3ActiveLayers.contains($0.layer)}.map{$0.id})
            }
            func currentStaticSides()->ContactSolver.StaticWindowSides {
                var rows=ContactSolver.StaticWindowSides(vertexCounts:bodies.map{$0.vertexCount})
                // Nonuniform recovery offsets and rounded tangents retain the
                // general raw-plane path. Constant faces share one plane head.
                func add(_ bi:Int,_ vertex:Int,_ normal:Vector2,_ offset:Double,responsePlaneOffset:Double?=nil) {
                    let plane=rows.addPlane(bodyIndex:bi,normal:normal,offset:offset,responsePlaneOffset:responsePlaneOffset)
                    rows.add(vertex:vertex,plane:plane)
                }
                for (bi,instance) in balloons.enumerated() where jointStaticBodyIDs.contains(instance.id) {
                    let body=instance.body,p=body.solverPositions,previous=body.solverPreviousPositions
                    for wall in substepWalls[instance.id] ?? [] where wall.velocity.lengthSquared==0 {
                        let plane=rows.addPlane(bodyIndex:bi,normal:wall.normal,offset:wall.offset)
                        for i in p.indices {rows.add(vertex:i,plane:plane)}
                    }
                    guard instance.layer == .normal else {continue}
                    if numericalWindowRecoveryRegions[instance.id] != nil,
                       let exit=numericalWindowRecoverySides[instance.id]?.values.first {
                        let budget=numericalWindowRecoveryBudget(for:instance)
                        let origin=numericalWindowRecoveryOrigins[instance.id] ?? p
                        for i in p.indices {
                            let offset=min(exit.offset,origin[i].dot(exit.normal)+budget)
                            add(bi,i,exit.normal,offset,responsePlaneOffset:exit.offset)
                        }
                    }
                    for (w,sdf,movement) in frameWindows where w.layer == instance.layer {
                        if numericalWindowRecoveryRegions[instance.id]?.contains(w.id)==true {continue}
                        guard windowContactRamp(w,for:instance)>=1,
                              !SoftBalloon.contactLambdaFalloff,movement.lengthSquared==0,
                              w.velocity.lengthSquared==0 else {continue}
                        let normals=[Vector2(x:-1,y:0),Vector2(x:1,y:0),Vector2(x:0,y:-1),Vector2(x:0,y:1)]
                        let offsets=[-w.frame.minX,w.frame.maxX,-w.frame.minY,w.frame.maxY]
                        let planes=normals.indices.map { side in
                            rows.addPlane(bodyIndex:bi,normal:normals[side],offset:offsets[side])
                        }
                        // Outside the rectangle, the existing legal axis cell
                        // owns this row; neither rounded distance nor normal is
                        // consumed. Keep exact SDF evaluation for the AABB interior
                        // (including rounded-corner cells) and exceptional input.
                        let samples=p.map { point in
                            if point.x.isFinite && point.y.isFinite &&
                                (point.x<w.frame.minX || point.x>w.frame.maxX ||
                                 point.y<w.frame.minY || point.y>w.frame.maxY) {
                                return (distance:0.0,normal:Vector2.zero)
                            }
                            return sdf.evaluate(point)
                        }
                        var costs=Array(repeating:0.0,count:4),entered=Array(repeating:false,count:4)
                        let masses=body.solverMasses
                        for i in p.indices where samples[i].0<0 {
                            var entryTime = -Double.infinity,entrySide:Int?
                            for side in 0..<4 {
                                let gap=p[i].dot(normals[side])-offsets[side]
                                costs[side] += (masses.indices.contains(i) ? masses[i]:1)*gap*gap
                                if previous.indices.contains(i) {
                                    let before=previous[i].dot(normals[side])-offsets[side]
                                    if before>=0 && gap<0 {
                                        let t=before/(before-gap)
                                        if t>entryTime {entryTime=t;entrySide=side}
                                    }
                                }
                            }
                            if let side=entrySide {entered[side]=true}
                            if let contact=instance.contactNormals[i],contact.windowID==w.id {
                                for side in 0..<4 where Double(contact.normal.x)==normals[side].x && Double(contact.normal.y)==normals[side].y {
                                    entered[side]=true
                                }
                            }
                        }
                        // One entering side for this body's complete material
                        // domain, not a separately remembered side for each ring.
                        // A side flush with an opposing display wall has no
                        // exterior room. Do not squeeze a covered body into that
                        // zero-width cell; retain the original costs for exits
                        // with actual display space (no packing search).
                        let openSides=(0..<4).filter { side in
                            !(substepWalls[instance.id] ?? []).contains { wall in
                                wall.normal == normals[side] * -1 && -wall.offset <= offsets[side]
                            }
                        }
                        let available=openSides.isEmpty ? Array(0..<4):openSides
                        let enteredAvailable=available.filter{entered[$0]}
                        let candidates=enteredAvailable.isEmpty ? available:enteredAvailable
                        var side=candidates.min{costs[$0]<costs[$1]} ?? 0
                        if let fixed=numericalWindowRecoverySides[instance.id]?[w.id],
                           let index=normals.firstIndex(of:fixed.normal) {
                            side=index
                        } else if samples.contains(where:{$0.0 < 0}),
                                  let origin=numericalWindowRecoveryOrigins[instance.id],
                                  origin.contains(where:{sdf.evaluate($0).distance < 0}) {
                            // One exit for the complete material domain and all
                            // late continuations; final admission reuses it.
                            numericalWindowRecoverySides[instance.id,default:[:]][w.id]=(normals[side],offsets[side])
                        }
                        for i in p.indices {
                            let gap=p[i].dot(normals[side])-offsets[side]
                            if samples[i].0<0 || (gap>=0 && numericalWindowRecoverySides[instance.id]==nil) {
                                rows.add(vertex:i,plane:planes[side])
                            } else {
                                // Outside the rectangle, one already-legal axis
                                // face is sufficient. Equal axis rows from other
                                // windows then merge through SideKey instead of
                                // manufacturing distinct distant corner tangents.
                                let legalSide=(0..<4).max {
                                    p[i].dot(normals[$0])-offsets[$0] < p[i].dot(normals[$1])-offsets[$1]
                                } ?? side
                                if p[i].dot(normals[legalSide])>=offsets[legalSide] {
                                    rows.add(vertex:i,plane:planes[legalSide])
                                } else {
                                    // Only a point inside the AABB but outside its
                                    // rounded corner needs the actual tangent cell.
                                    let (distance,normal)=samples[i]
                                    add(bi,i,normal,p[i].dot(normal)-distance)
                                }
                            }
                        }
                    }
                }
                rows.finish()
                return rows
            }
            func staticSidesPenetrate(_ rows:ContactSolver.StaticWindowSides)->Bool {
                let p=bodies.map{$0.solverPositions}
                return rows.contains { row in
                    let gap=p[row.bodyIndex][row.vertex].dot(row.normal)-row.offset
                    return gap < -numericalHardWallRoundoff(for:bodies[row.bodyIndex])
                }
            }
            var staticWindowSides=currentStaticSides()
            var windowPending=staticSidesPenetrate(staticWindowSides)
            var actual=currentSharedContacts()
            var materialIterations=0,localGeometryPasses=0
            var localGeometryPending=false
            var crossLoopPending=bodies.contains{$0.mainCrossLoopContactEnabled}
            if desiredPositions != nil || !actual.isEmpty || crossLoopPending || windowPending {
                // At most three current material-domain normal solves; no repeated
                // near-skin shell, alpha/history, or repair search.
                // Normal contact/impact already ran before internal constraints.
                // Final closure corrects actual material overlap, not a second
                // capsule shell that can fold a short valid membrane arc.
                var recoveryPassOrigin=numericalWindowRecoveryRegions.isEmpty ? []:bodies.map{$0.solverPositions}
                crossLoopPending=contactSolver.projectMaterialInteriors(actual,balloons:bodies,
                    classifiedAtCurrentPositions:true,includeCrossLoops:true,
                    externalClosurePairs:externalClosurePairs,
                    closureExcludedVertices:sharedNodes.isEmpty ? nil:sharedNozzleContactExclusions,
                    staticWindowSides:staticWindowSides,
                    desiredPositions:desiredPositions)
                materialIterations=1;localGeometryPasses=1
                try checkProvenanceBodyFailures(phase:"late_shared_normal_contact")
                // An empty external set and no cross-loop rows means the first
                // call wrote nothing; its local-geometry loop also ran zero times.
                // There is no changed geometry to rebuild here. Any nonempty
                // first pass keeps all existing rebuilds and outer rounds.
                windowPending=staticSidesPenetrate(staticWindowSides)
                let furtherSharedPasses=(actual.isEmpty && !crossLoopPending && !localGeometryPending && !windowPending) ? 0:2
                for continuationPass in 0..<furtherSharedPasses {
                    // An unchanged recovery pose cannot benefit from another
                    // identical frozen target in this frame. Keep next-frame input
                    // live. Reuse the same numerical coordinate precision as
                    // Contact's feasible output: roundoff is not useful progress.
                    if !recoveryPassOrigin.isEmpty {
                        if bodies.indices.allSatisfy({ bi in
                            let q=bodies[bi].solverPositions,origin=recoveryPassOrigin[bi]
                            let resolution=numericalHardWallRoundoff(for:bodies[bi])
                            return q.indices.allSatisfy{(q[$0]-origin[$0]).length<=resolution}
                        }) {
                            break
                        }
                        recoveryPassOrigin=bodies.map{$0.solverPositions}
                    }
                    actual=currentSharedContacts()
                    // The submitted static half-spaces remain valid exterior
                    // cells of these unchanged obstacles. Check them before
                    // rebuilding every vertex/window side for a possible solve.
                    // Pass zero follows the just-completed check above. Only
                    // read-only recovery/contact queries intervened; later
                    // passes may have moved geometry and must check again.
                    if continuationPass > 0 {
                        windowPending=staticSidesPenetrate(staticWindowSides)
                    }
                    // Contact owns the same physical recovery resolution for
                    // its rows and this freshly rebuilt cross-body candidate set.
                    let materialPending=contactSolver.hasMaterialRecoveryPending(actual,balloons:bodies)
                    if !materialPending && !localGeometryPending && !crossLoopPending && !windowPending {break}
                    staticWindowSides=currentStaticSides()
                    windowPending=staticSidesPenetrate(staticWindowSides)
                    if materialPending || crossLoopPending || windowPending {
                        crossLoopPending=contactSolver.projectMaterialInteriors(actual,balloons:bodies,
                            classifiedAtCurrentPositions:true,includeCrossLoops:true,
                    externalClosurePairs:externalClosurePairs,
                    closureExcludedVertices:sharedNodes.isEmpty ? nil:sharedNozzleContactExclusions,
                    staticWindowSides:staticWindowSides,
                    desiredPositions:desiredPositions)
                        materialIterations += 1
                    }
                    localGeometryPending=false
                    localGeometryPasses += 1
                    try checkProvenanceBodyFailures(phase:"late_shared_material_contact")
                }
                for (bi,b) in balloons.enumerated() where bi<contactSolver.balloonContactNormals.count {
                    for normal in contactSolver.balloonContactNormals[bi]
                        where !b.frameContacts.contains(where:{$0.isBalloon && $0.normal.dot(normal)>0.9}) {
                        b.frameContacts.append(WindowContactObservation(normal:normal,windowID:nil,isBalloon:true))
                    }
                }
            }
            frameCandidates=actual
            // Only the achieved coherent part beyond the unshifted material target
            // is automatic window recovery. Transport its history by that same amount
            // so it does not become another rigid-velocity kick next frame. Never
            // subtract an unrealized request, drag motion, or moving-window impact.
            for b in balloons {
                guard let recovery=recoveryTransport[b.id] else {continue}
                let achieved=min(recovery.amount,max(0,
                    (b.body.solverCentroid-recovery.materialCenter).dot(recovery.normal)))
                if achieved>0 {
                    let shift=recovery.normal*achieved
                    b.body.shiftPreviousAll(by:shift)
                    try checkProvenanceBodyFailures(phase:"window_recovery_history_transport")
                }
            }
            } // if ContactSolver.materialRunResponseEnabled
            // Joint static sides own their final positions. Only the inherited
            // moving/ramped window path remains an independent late response.
            for (bi,b) in balloons.enumerated() where b.layer == .normal {
                let record: ((Int,ContactSolver.LateWindowSupport)->Void)? = recordPeerSupports
                    ? { vertex, face in peerSupports[bi][vertex,default:[]].append(face) } : nil
                projectWindows(on:b,dt:dt,normalOnly:true,skipJointStatic:jointStaticBodyIDs.contains(b.id),
                    recordWindowSupport:record)
                try checkProvenanceBodyFailures(phase:"late_window_normal_contact")
            }
        }
        if runtimeBackend == .ownedProduction {
            for b in balloons {for wall in substepWalls[b.id] ?? [] {
                if jointStaticBodyIDs.contains(b.id) && wall.velocity.lengthSquared==0 {continue}
                projectWallRecording(wall,on:b,dt:dt,normalOnly:true)
                try checkProvenanceBodyFailures(phase:"owned_terminal_wall_projection")
            }
                try b.body.projectStaticWallMaterialOrder()
            }
        }
        if runtimeBackend == .ownedProduction && !ContactSolver.materialRunResponseEnabled && bodies.count > 1 {
            // A wall can reopen peer penetration after the early response.
            // Keep that contact through the final pose while either body is
            // supported, even when the centroid overlap flag changes.
            let supported = balloons.map { $0.frameContacts.contains { !$0.isBalloon } }
            if supported.contains(true) {
                // The per-body part of the row test, read once per body instead of once per row.
                let peerEligible = balloons.map { $0.body.useCurrentNumericalEndpoint && $0.layer == .normal }
                let compressedPeers = frameCandidates.filter { candidate in
                    let i = candidate.vertexBalloon, j = candidate.edgeBalloon
                    return i != j && peerEligible[i] && peerEligible[j] && (supported[i] || supported[j])
                }
                if !compressedPeers.isEmpty {
                    contactSolver.project(compressedPeers, balloons: bodies, friction: 0, dt: dt,
                        normalPositionOnly:true,windowSupports:recordPeerSupports ? peerSupports : nil)
                    try checkProvenanceBodyFailures(phase: "late_reference_peer_contact")
                }
                if let hook = SoftBalloon.diagnosticAnyStageHook { for b in bodies { hook("6.7后接触", b) } }
                // The rows above come from the frame-start near band, so points that
                // are already deep inside the peer have no row and a squeezed pair
                // stays visibly interpenetrated. Rebuild rows from the current pose
                // (winding-classified interiors included) and alternate the
                // normal-only peer correction with the hard window/wall projection,
                // ending on the environment, until no point is inside its peer.
                let layersNow = balloons.map { $0.layer }
                let excludedNow = sharedNozzleContactExclusions
                let closureMembers = bodies.indices.filter { i in
                    !balloons[i].isRemoving && layersNow[i] == .normal && bodies[i].useCurrentNumericalEndpoint
                }
                for closurePass in 0..<PhysicsWorld.latePeerClosurePasses {
                    // Cheap even-odd pre-check; the full row rebuild runs only on real overlap.
                    let overlapping = PhysicsWorld.peerVertexInsidePairs(bodies, among: closureMembers, supported: supported)
                    if overlapping.isEmpty { break }
                    // Only overlapping pairs have interior rows, and the closure
                    // skips every other peer row, so rows are built for those pairs
                    // alone: bodies in no such pair stay out of the hash (an unused
                    // layer, skipped), other pairs are excluded.
                    let bodyCount = bodies.count
                    var overlappingPair = [Bool](repeating: false, count: bodyCount * bodyCount)
                    var closureLayers = layersNow.map { _ in BalloonLayer.behind }
                    for (i, j) in overlapping {
                        overlappingPair[i * bodyCount + j] = true; overlappingPair[j * bodyCount + i] = true
                        closureLayers[i] = layersNow[i]; closureLayers[j] = layersNow[j]
                    }
                    let rows = contactSolver.buildCandidates(balloons: bodies, layers: closureLayers,
                        excluded: { i, j in
                            self.balloons[i].isRemoving || self.balloons[j].isRemoving
                                || layersNow[i] != .normal || layersNow[j] != .normal
                                || !(bodies[i].useCurrentNumericalEndpoint && bodies[j].useCurrentNumericalEndpoint)
                                || !(supported[i] || supported[j])
                                || !overlappingPair[i * bodyCount + j]
                        },
                        sharedNozzleExclusions: excludedNow, skipLayers: l3ActiveLayers.union([.behind, .front]),
                        frameDt: dt, materialInteriors: true, includeSelf: false)
                    guard rows.contains(where: { $0.materialInterior }) else { break }
                    contactSolver.project(rows, balloons: bodies, friction: 0, dt: dt, normalPositionOnly: true,
                        currentInteriors: true)
                    try checkProvenanceBodyFailures(phase: "late_peer_closure")
                    if let hook = SoftBalloon.diagnosticAnyStageHook { for b in bodies { hook("6.8闭合\(closurePass)", b) } }
                    for (bi, b) in balloons.enumerated() where bi < contactSolver.balloonContactNormals.count {
                        for n in contactSolver.balloonContactNormals[bi]
                            where !b.frameContacts.contains(where: { $0.isBalloon && $0.normal.dot(n) > 0.9 }) {
                            b.frameContacts.append(WindowContactObservation(normal: n, windowID: nil, isBalloon: true))
                        }
                    }
                    for b in balloons where b.layer == .normal {
                        projectWindows(on: b, dt: dt, normalOnly: true, skipJointStatic: jointStaticBodyIDs.contains(b.id))
                        for wall in substepWalls[b.id] ?? []
                            where !(jointStaticBodyIDs.contains(b.id) && wall.velocity.lengthSquared == 0) {
                            projectWallRecording(wall, on: b, dt: dt, normalOnly: true)
                        }
                        try b.body.projectStaticWallMaterialOrder()
                        try checkProvenanceBodyFailures(phase: "late_peer_closure_environment")
                    }
                    if let hook = SoftBalloon.diagnosticAnyStageHook { for b in bodies { hook("6.9环境\(closurePass)", b) } }
                }
            }
        }
        // Final numerical contact uses the geometry after every actual normal
        // projection, before any body's accepted pose is committed.
        // Option, off by default: the tied mouth piece is not crushed below its solid area.
        if SoftBalloon.mouthSolidAreaFloor > 0, SoftBalloon.mouthSolidAreaFloorStages & 2 != 0 {
            for b in balloons { b.body.keepMouthSolidArea() }
            try checkProvenanceBodyFailures(phase: "mouth_solid_area_floor")
        }
        // Option, off by default: a window-pressed tied mouth piece keeps its solid shape.
        if SoftBalloon.mouthSolidCap > 0, SoftBalloon.mouthSolidCapStages & 2 != 0 {
            for b in balloons { b.body.keepMouthSolidCap() }
            try checkProvenanceBodyFailures(phase: "mouth_solid_cap")
        }
        // Option, off by default: cap the outline's visible turn against the goal shape's.
        if SoftBalloon.visibleTurnLimit > 0 {
            for b in balloons { b.body.limitVisibleTurns() }
            try checkProvenanceBodyFailures(phase: "visible_turn_limit")
        }
        // Option, off by default: the membrane keeps a minimum bend radius (extreme turns only).
        if SoftBalloon.membraneBendLimit > 0 {
            for b in balloons { b.body.limitMembraneBend() }
            try checkProvenanceBodyFailures(phase: "membrane_bend_limit")
        }
        // Close any new local self-crossings left by the internal passes or late
        // projections before keepFreeWallGap runs.
        for b in balloons { b.body.resolveLateLocalPressureContacts() }
        try checkProvenanceBodyFailures(phase: "late_local_pressure_contact")
        // Free wall gap (default 2.5 mm since 2026-12-05): facing walls of a cleft stop closing at a visible gap.
        if SoftBalloon.freeWallGapFloor > 0 {
            let wallGapStart = DispatchTime.now().uptimeNanoseconds
            // Each body reads and moves only its own outline (its diagnostic counts are taken under
            // the counter lock); the failure check below follows every body, as before.
            if PhysicsWorld.parallelBodyStages && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons {
                _ = forEachBodyConcurrently { body, _ in body.keepFreeWallGap() }
            } else {
                for b in balloons { b.body.keepFreeWallGap() }
            }
            SoftBalloon.diagnosticCounterLock.lock()
            SoftBalloon.diagnosticFreeWallGapSeconds += Double(DispatchTime.now().uptimeNanoseconds - wallGapStart) * 1e-9
            SoftBalloon.diagnosticCounterLock.unlock()
            try checkProvenanceBodyFailures(phase: "free_wall_gap")
            if let hook = SoftBalloon.diagnosticAnyStageHook { for b in balloons { hook("6.7墙隙", b.body) } }
        }
        // Option, off by default: a retreat the refused-frame recovery forced is bounded over the whole substep, after the
        // last position pass (`recoveryRetreatEasesOutAfterPasses`).
        if PhysicsWorld.recoveryRetreatEasesOutAfterPasses {
            let cap = settings.maxFrameDisplacement / Double(Swift.max(contactRampFrame.substeps, 1))
            if cap.isFinite, cap > 0 {
                for b in balloons where b.retreat.enteredByRefusalRecovery == true && b.layer != .normal
                    && b.retreat.speedLimitRemaining > 0 && !txnIsHeld(b.id) && !l3ActiveLayers.contains(b.layer) {
                    boundCorridorRetreatRecovery(b, dt: dt, cap: cap)
                    try checkProvenanceBodyFailures(phase: "recovery_retreat_bound")
                    if let hook = SoftBalloon.diagnosticAnyStageHook { hook("6.8限幅", b.body) }
                }
            }
        }
        // Option, off by default: every front/behind entry is bounded over the whole substep for its first 0.35 s, after
        // the last position pass (`retreatLayerEntryBound`). A body the bound above already held is not held twice.
        if PhysicsWorld.retreatLayerEntryBound != 0 {
            for b in balloons { noteRetreatLayerEntry(b) }   // a layer set within this frame (substep retreats)
            let cap = settings.maxFrameDisplacement / Double(Swift.max(contactRampFrame.substeps, 1))
            if cap.isFinite, cap > 0 {
                for b in balloons where b.layerEntryBoundRemaining > 0 && b.layer != .normal && !b.isRemoving
                    && !txnIsHeld(b.id) && !l3ActiveLayers.contains(b.layer) {
                    if PhysicsWorld.recoveryRetreatEasesOutAfterPasses && b.retreat.enteredByRefusalRecovery == true
                        && b.retreat.speedLimitRemaining > 0 { continue }
                    var carry: Vector2? = nil
                    if PhysicsWorld.retreatLayerEntryBound == 2, let v = layerEntryCarry[b.id] {
                        carry = layerEntryCarryInsideWalls(b, v * dt)
                    }
                    boundCorridorRetreatRecovery(b, dt: dt, cap: cap, carry: carry)
                    try checkProvenanceBodyFailures(phase: "layer_entry_bound")
                    if let hook = SoftBalloon.diagnosticAnyStageHook { hook("6.9入层限幅", b.body) }
                }
            }
        }
        for b in balloons {b.body.noteReferenceBendingStage("6.5.after-late-normal-contact")}
        // Contact viscosity (decision 141) on the relative velocity this substep leaves, before
        // each body reconstructs and filters its velocity in `endSubstep`.
        contactSolver.applyContactNormalDamping(balloons: bodies, dt: dt)
        try checkProvenanceBodyFailures(phase: "contact_normal_damping")
        // With the parallel body stages, each body's end of substep stops at its committed pose, in
        // balloon order as before (the hard-contact check reads the other bodies' poses), and the
        // velocity part that follows, which reads and writes only its own body, runs for every body
        // after the loop, one body per worker. The final stage hook keeps the whole serial order.
        let deferVelocities = PhysicsWorld.parallelBodyStages
            && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons && SoftBalloon.diagnosticAnyStageHook == nil
        var deferredVelocityOptions = [SolverOptions?](repeating: nil, count: deferVelocities ? balloons.count : 0)
        /// Throws the first failure of the deferred velocity parts of bodies before `limit`, run in
        /// balloon order: in the serial order each of them came before the failure being handled
        /// (a body's own deferred part came before the checks after its `endSubstep`).
        func finishDeferredVelocitiesSerially(before limit: Int) throws {
            for k in 0..<min(limit, deferredVelocityOptions.count) {
                guard let o = deferredVelocityOptions[k] else { continue }
                deferredVelocityOptions[k] = nil
                let b = balloons[k]
                provenancePhase = "end_substep"; provenanceBodyID = b.id; provenanceBody = b.body
                try b.body.finishDeferredSubstepVelocity(dt: dt, options: o)
                try checkProvenanceBodyFailures(phase: "end_substep")
            }
        }
        var endIndex = 0
        do {
        for (bodyIndex, b) in balloons.enumerated() {
            endIndex = bodyIndex
            // 速度上限逐只给：气量低的气球收紧，避免松弛的球皮被墙顶得边缘乱跳（需求方2026-09-16）
            var o = opts
            o.maxVertexSpeed = vertexSpeedLimit(for: b)
            o.maxRigidSpeed = PhysicsWorld.maxVertexSpeed
            // Do not turn rebound from releasing opposed window contacts into a throw.
            if b.retreat.speedLimitRemaining > 0, !txnIsHeld(b.id),
               isContactWindowRetreat(b), retreatWindowStillReaches(b) {
                o.maxRigidSpeed = max(settings.retreatMaxSpeed, 1e-3)
                o.maxVertexSpeed = min(o.maxVertexSpeed, o.maxRigidSpeed)
            }
            provenancePhase = "end_substep"; provenanceBodyID = b.id; provenanceBody = b.body
            try checkProvenanceFailureInjection()
            if b.body.selectedEmptyExperimentPolicy.instantaneousEmpty,
               b.gas.totalMoles == 0, b.gas.pendingMoles == 0,
               b.gas.hasCompletedCurrentSelectedEmptyCommand {
                let copiedWalls = substepWalls[b.id]
                let walls = copiedWalls ?? []
                let externalWork = emptyExperimentExternalWork[b.id] ?? true
                let revalidate: ([Vector2],[Vector2])->Bool = { [self] epoch, q in
                    guard copiedWalls != nil, !externalWork, balloons.count == 1, balloons.first === b,
                          frameWindows.isEmpty, pins.isEmpty, rubberBands.isEmpty,
                          chains.isEmpty, sharedNodes.isEmpty, drag == nil, grab == nil, surfaceForce == nil,
                          b.frameContacts.isEmpty, !b.body.isTied,
                          !b.gas.jet.isActive, !b.gas.autoInflateEnabled,
                          b.gas.totalMoles.isFinite, b.gas.totalMoles == 0,
                          b.gas.pendingMoles.isFinite, b.gas.pendingMoles == 0,
                          !b.gas.hasPositiveUntransferredGasRequest,
                          b.gas.hasCompletedCurrentSelectedEmptyCommand,
                          b.gas.totalLiquidVolume == 0 else { return false }
                    return walls.allSatisfy { wall in
                        wall.velocity.x == 0 && wall.velocity.y == 0
                        && (epoch + q).allSatisfy { point in
                            let distance = point.dot(wall.normal) - wall.offset
                            return distance.isFinite && distance > 0
                        }
                    }
                }
                let receipt=SelectedEmptyFreeContext(body:b.body,frame:provenanceAttemptedFrame,revalidate:revalidate)
                try b.body.authorizeSelectedEmptyFreeContext(receipt)
            }
            b.body.useCurrentNumericalEndpoint = runtimeBackend == .ownedProduction && b.body.runtimeBackend == .reference
            b.body.currentNumericalEndpointWallPlanes = (substepWalls[b.id] ?? []).filter{$0.velocity.lengthSquared==0}.map{($0.normal,$0.offset)}
            b.body.currentEndpointConflictScans=0
            b.body.currentOwnedEndpointDiagnostic=[:]
            let bodyConstraintWeights: [Double]? = {
                guard let state = surfaceForce, state.balloonID == b.id,
                      grab?.balloonID == b.id, pins[b.id] == nil else { return nil }
                return state.heldBodyWeights
            }()
            let deferVelocity = deferVelocities && bodyConstraintWeights == nil && b.body.canDeferSubstepVelocity
            try b.body.endSubstep(dt: dt, options: o,
                              constrainedBodyWeights: bodyConstraintWeights,
                              contactCorrectionLimit: contactSolver.maxCorrectionEffective,
                              hardContactValidator: { [self] q, moved in
                let rejection = validateHardContactCandidate(q, moved: moved, for: b, walls: substepWalls[b.id] ?? [])
                return provenanceCallbackFailureReason() ?? rejection
            }, hardContactFeatureQuery: { [self] q, moved in
                let result = queryHardContactFeatures(q, moved: moved, for: b, walls: substepWalls[b.id] ?? [])
                return (result.features, provenanceCallbackFailureReason() ?? result.rejection)
            }, deferVelocity: deferVelocity)
            if deferVelocity { deferredVelocityOptions[bodyIndex] = o }
            try checkProvenanceBodyFailures(phase: "end_substep")
            if let hook = SoftBalloon.diagnosticAnyStageHook { hook("8终", b.body) }
            if b.body.currentNumericalEndpointCommits == 1 {
                let diagnostic:[String:Any]=["event":"r141-reference-current-endpoint",
                    "bodyID":b.id,"shape":String(describing:b.shape),
                    "runtimeBackend":String(describing:b.body.runtimeBackend),
                    "terminalReason":b.body.terminalLastReason,"legacyQPPivots":b.body.contactOrientationLastQPPivots]
                if let data=try? JSONSerialization.data(withJSONObject:diagnostic,options:[.sortedKeys]) {
                    FileHandle.standardError.write(data);FileHandle.standardError.write(Data([10]))
                }
            }
            // Clear this substep's value so a later refusal reports only its own.
            _ = b.body.takeTerminalDisplacementBudgetDiagnostic()
        }
        } catch {
            try finishDeferredVelocitiesSerially(before: endIndex + 1)
            throw error
        }
        if deferredVelocityOptions.contains(where: { $0 != nil }) {
            let options = deferredVelocityOptions
            let errors = forEachBodyConcurrently { body, k in
                guard let o = options[k] else { return }
                try body.finishDeferredSubstepVelocity(dt: dt, options: o)
            }
            for (k, b) in balloons.enumerated() where options[k] != nil {
                provenancePhase = "end_substep"; provenanceBodyID = b.id; provenanceBody = b.body
                if let error = errors[k] { throw error }
            }
            try checkProvenanceBodyFailures(phase: "end_substep")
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
    /// 复杂度 O(n² log n)，n 是普通层窗口数（几十），而且一帧只算一次（`lastWindowFreeArea`缓存）。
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

    private static func freeWindowLayerArea(in obstacles: ObstacleSnapshot) -> Double? {
        guard let bounds = obstacles.allowedBounds else { return nil }
        let windows = obstacles.windows.filter { $0.layer == .normal }.map(\.frame)
        if obstacles.displays.count == 1 {
            let area = bounds.width * bounds.height
            guard area > 1e-9 else { return nil }
            return max(0, area - rectUnionArea(windows, clippedTo: bounds))
        }
        // The empty corners of a staggered desktop cannot accommodate balloons.
        // Count overlapping windows (or overlapping displays) only once.
        let screens = obstacles.displays.map(\.frame)
        let area = rectUnionArea(screens, clippedTo: bounds)
        guard area > 1e-9 else { return nil }
        let visibleWindowRects = screens.flatMap { screen in
            windows.compactMap { window -> BoardRect? in
                let x0 = max(screen.minX, window.minX), x1 = min(screen.maxX, window.maxX)
                let y0 = max(screen.minY, window.minY), y1 = min(screen.maxY, window.maxY)
                guard x1 > x0, y1 > y0 else { return nil }
                return BoardRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
            }
        }
        return max(0, area - rectUnionArea(visibleWindowRects, clippedTo: bounds))
    }

    /// 窗口层的拥挤度（需求方2026-09-16）：该层最大那只气球的标准面积（带余量）除以可用面积
    /// （允许区域减去窗口覆盖的**并集**）。超过1即「可用面积装不下这一层的气球」，触发无条件退避。
    /// 窗口覆盖走`rectUnionArea`，同一块屏幕不会因为被几个窗口叠着盖就算好几遍；
    /// 理由与量化见`rectUnionArea`。没有显示器时返回0。
    func windowLayerCrowding() -> Double {
        guard let free = lastWindowFreeArea else { return 0 }
        // 需求方的口径是「如果窗口面积不足以安全容纳**任何**气球，则让它们退避」——「任何一只」，
        // 不是「全部一起铺满」。原来按所有气球标准面积之和判定，几只球配一个大窗口就会让全体退避，
        // 而且分母里的已退避者一直计入，判据再也解除不了，气球永久回不到窗口层
        // （需求方2026-09-16「退避后倾向于不回归窗口层」）。改为按最大的那只算，留一倍余量。
        // 仍然把已退避者算进候选集合：只看普通层的话它们一退走判据立刻解除、下一帧又退避，层级每帧来回跳（本机实测）。
        var largest = 0.0
        for b in (sleepingDuringStep.isEmpty ? balloons : balloons + sleepingDuringStep) where !b.isRemoving && pins[b.id] == nil
            && (b.layer == .normal || (b.retreat.isRetreated && b.retreat.isCrowded)) {
            var own = 0.0
            for r in b.body.worldRegionInputs where !r.isThroat { own += r.standardArea }
            largest = Swift.max(largest, own)
        }
        let needed = largest * PhysicsWorld.crowdingSafetyFactor
        if needed <= 0 { return 0 }
        if free <= 1e-9 { return .infinity }
        return needed / free
    }

    private func endFrame(frameDt: Double) throws {
        #if DEBUG
        if let (id, displacement) = provenanceFrameClampProbe, let b = instance(id) {
            try committedClampTranslation(b, by: displacement, cause: .contactTransport,
                                          rawDisplacement: displacement.length, cap: 0)
        }
        #endif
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
                                     squeezeThreshold: threshold, balloonSqueezeThreshold: balloonThreshold,
                                     contactVertices: b.contactNormals, allowPeerOnlySqueeze: true) {
                    b.retreat.forceRetreat(blockers: b.retreat.blockerIDs, crowded: false,
                                           speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
                    // A timed top squeeze can occur with an open side. Record it
                    // so the return checks the real window before changing layers.
                    if !txnIsHeld(b.id), b.body.loopRanges.count == 1,
                       !b.frameContacts.contains(where: \.isBalloon),
                       b.frameContacts.contains(where: { $0.windowID == nil && $0.normal == Vector2(x: 0, y: -1) }),
                       b.frameContacts.contains(where: { $0.windowID != nil && $0.normal == Vector2(x: 0, y: 1) }) {
                        b.retreat.topWindowRelease = .init(floor: b.body.solverBoundingBox.minY)
                    }
                    b.layer = retreatLayer(for: b)
                    b.layerIsExplicit = false
                    b.retreatEnteredTick = tick
                    limitRetreatSpeed(b)
                }
            } else if b.retreat.isRetreated {
                // 退避只换层级、不挪位置：气球留在窗口下面，三条返回判据（致压窗口离开安全区、遮盖比例降下来、
                // 拥挤解除）没有一条会自己成立，于是永久回不来（需求方2026-09-16「退避后倾向于不回归窗口层」）。
                // 退避层不与窗口碰撞，没有任何力推得动它，必须显式给一个脱离方向。三条路径都要。
                let contactWindowRetreat = isContactWindowRetreat(b)
                if PhysicsWorld.driftOutOfCoverEnabled {
                    try driftOutOfCover(b, windowID: windowCoverage(of: b).windowID, dt: frameDt)
                }
                let txnSaved = b.retreat   // Workflow 5: release peer check and flicker record
                if b.retreat.isCrowded {
                    // Reuse crowd retreat, but do not return an actually occupied
                    // wet outline to the normal layer merely because windows fit.
                    let wetGrowthOccupied = b.gas.totalLiquidVolume > 0 &&
                        (b.gas.hasSharedWetPositiveCapacityPreset || sharedWetNormalPeerOverlap(b))
                    if b.retreat.observeCrowdRelease(stillCrowded: crowded || wetGrowthOccupied) {txnReturnToNormal(b, txnSaved)}
                } else if b.retreat.isCrushed {
                    // 窗口盖住的比例降到门限以下就回普通层。**没有定时重试**：
                    // 决策169 的注释承诺过一条，但它从未实现，而且本轮实测有害（见`observeCrushRelease`）。
                    if b.retreat.observeCrushRelease(windows: lastObstacles.windows,
                                                     boundingBox: b.body.solverBoundingBox,
                                                     restBox: restReleaseBox(b),
                                                     maxOverlap: PhysicsWorld.crushReleaseMaxOverlap) {
                        txnReturnToNormal(b, txnSaved)
                    }
                } else if b.retreat.isCovered {
                    let cover = windowCoverage(of: b)
                    if b.retreat.observeCoverageRelease(coverage: cover.coverage,
                                                        threshold: settings.retreatCoverageThreshold,
                                                        hysteresis: settings.retreatCoverageHysteresis) {
                        txnReturnToNormal(b, txnSaved)
                    }
                } else if b.retreat.isManualOnce {
                    // 「仅单次移动」（需求方2026-09-18菜单变更第2项）：与「出生在后层」同一条判据，
                    // 窗口让开就回普通层。显式锁定（`sticky: true`）的球走不到这里——它`retreat.reset()`过。
                    if b.retreat.observeManualMoveRelease(windows: lastObstacles.windows,
                                                          boundingBox: b.body.solverBoundingBox,
                                                          maxOverlap: PhysicsWorld.crushReleaseMaxOverlap) {
                        txnReturnToNormal(b, txnSaved)
                    }
                } else if b.retreat.isSpawnedBehind {
                    // 出生时留白装不下、直接生在后层的球（交接段第十一节）：窗口让开就回普通层。
                    // 它没有致压窗口可记，所以看的是所有普通层窗口的重叠比，与「压扁」同口径。
                    // 用户显式`setLayer`摆过的球走不到这里：`setLayer`会`retreat.reset()`，
                    // 状态机里不再有任何退避原因，这一整段都跳过（`testSetLayerSticks…`钉的就是这条）。
                    if b.retreat.observeSpawnBehindRelease(windows: lastObstacles.windows,
                                                           boundingBox: b.body.solverBoundingBox,
                                                           maxOverlap: PhysicsWorld.crushReleaseMaxOverlap) {
                        txnReturnToNormal(b, txnSaved)
                    }
                } else if newWindowRetreatTicks[b.id] == b.retreatEnteredTick, newWindowReleaseHeld(b) {
                    // Keep newly retreated balls off the normal layer until window and peer occupancy clear.
                } else if contactWindowRetreat, windowSqueezeReturnBlocked(b) {
                    // Returning would put the recovering body back inside a normal window.
                } else if b.retreat.observeRetreated(windows: lastObstacles.windows, boundingBox: b.body.solverBoundingBox,
                                                     restBox: restReleaseBox(b),
                                                     maxOverlap: RetreatStateMachine.squeezeReleaseMaxOverlap) {
                    txnReturnToNormal(b, txnSaved)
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
        try applySpawnSelfIntersectionWatch()
        // 帧末层级记账：这一帧刚进普通层的球开始「刚进普通层」的0.35秒（返回斜坡与接触搬运作用域用）
        recordFrameEndLayer(frameDt: frameDt)
        // 窗口接触搬运上限（需求方2026-09-18 第10条）：紧跟在上一道之后，口径互不重叠，见函数顶注
        try clampContactTransport(frameDt: frameDt)
        for b in balloons where !b.isRemoving {
            var numericalEndpoint=b.body.useCurrentNumericalEndpoint
            numericalEndpoint = numericalEndpoint || b.body.runtimeBackend == .ownedProduction
            if numericalEndpoint {
                // Numerical endpoints already pass the actual physical outer/
                // hole domain and hard-contact checks. Legacy region closures,
                // 2% of a target area, and 8x rest radius are not failure tests
                // for a legitimately deflated/compressed continuous boundary.
                // Do not route these proxies into shape/gas reset. Keep the real
                // finite-state guard, including velocity, after frame-end work.
                let finitePositions=b.body.solverPositions.allSatisfy{$0.x.isFinite && $0.y.isFinite}
                let finiteVelocities=b.body.solverVelocities.allSatisfy{$0.x.isFinite && $0.y.isFinite}
                if !finitePositions || !finiteVelocities {
                    provenancePhase="frame_finite_state"
                    provenanceBodyID=b.id;provenanceBody=b.body
                    let reason=finitePositions ? "current_numerical_frame_nonfinite_velocity":"current_numerical_frame_nonfinite_position"
                    throw ContactLifecycleFailure(reason:reason)
                }
            } else if b.body.isUnrecoverable {
                // Preserve the legacy rebuild lifecycle for nonparticipating bodies.
                try recoverCollapsedBalloon(b)
            }
        }

        // 移除中的气球：AABB离开所有显示器后销毁
        balloons.removeAll { b in
            guard b.isRemoving else { return false }
            if lastObstacles.displays.isEmpty { return true }
            let box = b.body.solverBoundingBox
            return !lastObstacles.displays.contains { rectsIntersect($0.frame, box) }
        }
        // 编号可以被新出生的气球复用，待归还的层级要跟着销毁
        let alive = Set(balloons.map { $0.id }).union(sleepingDuringStep.map { $0.id })
        layerBeforeGrabPromotion = layerBeforeGrabPromotion.filter { alive.contains($0.key) }
    }

    // MARK: - 接触细节

    /// Current genuine hard features only. This uses the same applicability gates
    /// as the final veto; no uncontacted distant support or moving-sweep inference.
    private func queryHardContactFeatures(_ q: [Vector2], moved: [Int], for b: BalloonInstance,
        walls: [HalfPlaneWall]) -> (features: [(vertex: Int, normal: Vector2, offset: Double)], rejection: String?) {
        if SoftBalloon.contactLambdaFalloff { return ([], "unsupported_contact_falloff") }
        if l3ActiveLayers.contains(b.layer) { return ([], "unsupported_rigid_contact_path") }
        var features: [(vertex: Int, normal: Vector2, offset: Double)] = []
        for wall in walls {
            for i in moved {
                let distance = q[i].dot(wall.normal) - wall.offset
                if !distance.isFinite { return ([], "nonfinite_world_hard_wall_distance") }
                if distance < 0 { features.append((i, wall.normal, wall.offset)) }
            }
        }
        if b.layer == .normal {
            for (w, sdf, movement) in frameWindows where w.layer == b.layer {
                if windowContactRamp(w, for: b) < 1 { continue }
                if movement.lengthSquared != 0 || w.velocity.lengthSquared != 0 {
                    if ContactSolver.materialRunResponseEnabled {
                        return ([], "unsupported_moving_window")
                    }
                    continue
                }
                for i in moved {
                    let (distance, normal) = sdf.evaluate(q[i])
                    if !distance.isFinite { return ([], "nonfinite_world_hard_window_distance") }
                    if distance < 0 {
                        let offset = q[i].dot(normal) - distance
                        if !normal.x.isFinite || !normal.y.isFinite || !normal.lengthSquared.isFinite
                            || normal.lengthSquared <= 0 || !offset.isFinite {
                            return ([], "invalid_world_hard_window_feature")
                        }
                        features.append((i, normal, offset))
                    }
                }
            }
        }
        return (features, nil)
    }

    /// Read-only final veto for moved vertices, using this substep's actual world geometry.
    /// It does not invent supports for unrecorded contacts or harden bypassed/soft contacts.
    private func validateHardContactCandidate(_ q: [Vector2], moved: [Int], for b: BalloonInstance,
                                              walls: [HalfPlaneWall]) -> String? {
        if SoftBalloon.contactLambdaFalloff { return "unsupported_contact_falloff" }
        if l3ActiveLayers.contains(b.layer) { return "unsupported_rigid_contact_path" }
        if runtimeBackend == .ownedProduction &&
            !ContactSolver.materialRunResponseEnabled &&
            !b.body.numericalConstraintResponseEnabled {
            for i in moved where !q[i].x.isFinite || !q[i].y.isFinite {
                return "nonfinite_world_hard_wall_distance"
            }
            return nil
        }
        // An empty list already represents the original removing/soft-drag bypass.
        // Use the same coordinate-scale predicate bound as the pure context.
        let coordinateULP = q.reduce(0.0) { max($0, max($1.x.ulp, $1.y.ulp)) }
        let numericalWallRoundoff = numericalHardWallRoundoff(for: b.body)
        for wall in walls {
            let roundoff = max(4 * max(coordinateULP, wall.offset.ulp), numericalWallRoundoff)
            for i in moved {
                let distance = q[i].dot(wall.normal) - wall.offset
                if !distance.isFinite { return "nonfinite_world_hard_wall_distance" }
                if distance < -roundoff { return "world_hard_wall_penetration" }
            }
        }
        if b.layer == .normal {
            for (w, sdf, movement) in frameWindows where w.layer == b.layer {
                if windowContactRamp(w, for: b) < 1 { continue }
                // Current numerical response already consumes moving-window
                // sweep/impact and final normal position response. Motion alone
                // is not penetration: validate the actual endpoint SDF below.
                // Explicit legacy mode retains its static-only admission scope.
                let currentNumericalResponse = runtimeBackend == .ownedProduction &&
                    ContactSolver.materialRunResponseEnabled && b.body.numericalConstraintResponseEnabled
                if !currentNumericalResponse &&
                    (movement.lengthSquared != 0 || w.velocity.lengthSquared != 0) {
                    return "unsupported_moving_window"
                }
                for i in moved {
                    let distance = sdf.evaluate(q[i]).distance
                    if !distance.isFinite { return "nonfinite_world_hard_window_distance" }
                    var minimumDistance = -terminalContactResidualSlop
                    var recoveryRoundoff = 0.0
                    if distance < minimumDistance, currentNumericalResponse,
                       let origin = numericalWindowRecoveryOrigins[b.id], origin.indices.contains(i) {
                        let initialDistance = sdf.evaluate(origin[i]).distance
                        if !initialDistance.isFinite { return "nonfinite_world_hard_window_distance" }
                        // An accepted point already covered by the current
                        // desktop obstacle may recover over successive steps.
                        // Initially exterior points retain the ordinary gate.
                        // Coverage is geometric membership, not the ordinary
                        // residual slop. Even a shallow initially covered point
                        // must follow its material domain's shared free exit.
                        if initialDistance < 0 || numericalWindowRecoveryRegions[b.id]?.contains(w.id)==true {
                            if let exit=numericalWindowRecoverySides[b.id]?[w.id] {
                                // The coherent free exit can differ from the
                                // nearest rectangle face. Do not block its path
                                // merely because nearest-face SDF first deepens.
                                let before=origin[i].dot(exit.normal)-exit.offset
                                let after=q[i].dot(exit.normal)-exit.offset
                                if !before.isFinite || !after.isFinite {return "nonfinite_world_hard_window_distance"}
                                if after < min(0,before)-numericalWallRoundoff {return "world_hard_window_penetration"}
                                continue
                            }
                            minimumDistance = min(minimumDistance, initialDistance)
                            recoveryRoundoff = initialDistance < -terminalContactResidualSlop ? numericalWallRoundoff:0
                        }
                    }
                    if distance < minimumDistance - recoveryRoundoff {return "world_hard_window_penetration"}
                }
            }
        }
        if runtimeBackend == .ownedProduction, b.body.useCurrentNumericalEndpoint,
           let bi=balloons.firstIndex(where:{$0 === b}) {
            func strictlyInside(_ point:Vector2, points:[Vector2], next:[Int])->Bool {
                var inside=false
                for i in points.indices {
                    let a=points[i],z=points[next[i]]
                    if (a.y > point.y) != (z.y > point.y) {
                        let x=a.x+(point.y-a.y)*(z.x-a.x)/(z.y-a.y)
                        if point.x < x {inside.toggle()}
                    }
                }
                return inside
            }
            for c in frameCandidates where c.vertexBalloon != c.edgeBalloon {
                let point:Vector2,host:BalloonInstance,polygon:[Vector2]
                if c.vertexBalloon == bi {
                    point=q[c.vertex];host=balloons[c.edgeBalloon];polygon=host.body.solverPositions
                } else if c.edgeBalloon == bi {
                    point=balloons[c.vertexBalloon].body.solverPositions[c.vertex];host=b;polygon=q
                } else {continue}
                guard strictlyInside(point,points:polygon,next:host.body.nextVertex) else {continue}
                var nearestEdge:Int?,nearestDistance=Double.infinity
                // Actual material penetration is measured to the complete real
                // surface, regardless of the original near-skin candidate band.
                for edge in polygon.indices {
                    let a=polygon[edge],ab=polygon[host.body.nextVertex[edge]]-a,lengthSquared=ab.lengthSquared
                    guard lengthSquared>0,lengthSquared.isFinite else {continue}
                    let t=max(0,min(1,(point-a).dot(ab)/lengthSquared))
                    let distance=point.distance(to:a+ab*t)
                    if distance<nearestDistance {nearestDistance=distance;nearestEdge=edge}
                }
                guard let edge=nearestEdge,nearestDistance>1e-12 else {continue}
                ballResidualFramePeak=max(ballResidualFramePeak,nearestDistance)
                let rising=nearestDistance>ballResidualSoftLimit && previousBallResidualFramePeak>ballResidualSoftLimit
                    && nearestDistance>previousBallResidualFramePeak+numericalContactMetersPerPixel*0.05
                if nearestDistance<=ballResidualSoftLimit ||
                    (nearestDistance<=ballResidualLargeLimit && !(rising && ballResidualGrowthFrames>=2)) {
                    // 1–2px is ordinary soft contact. Larger transient local
                    // residuals continue through the existing next-step solver;
                    // clear large penetration or sustained growth is not success.
                    continue
                }
                let next=host.body.nextVertex[edge]
                let observation:[String:Any]=["event":"r141-cross-body-endpoint-conflict",
                    "bodyID":b.id,"pointBodyID":balloons[c.vertexBalloon].id,
                    "hostBodyID":host.id,"vertex":c.vertex,"edge":[edge,next],
                    "point":[point.x,point.y],"edgePoints":[[polygon[edge].x,polygon[edge].y],[polygon[next].x,polygon[next].y]],
                    "depthM":nearestDistance]
                if let data=try? JSONSerialization.data(withJSONObject:observation,options:[.sortedKeys]) {
                    FileHandle.standardError.write(data);FileHandle.standardError.write(Data([10]))
                }
                return "world_balloon_endpoint_penetration"
            }
        }
        return nil
    }

    private func projectWallRecording(_ wall: HalfPlaneWall, on b: BalloonInstance, dt: Double, normalOnly: Bool = false) {
        let body = b.body
        var touched = false
        let holds = wall.velocity.lengthSquared == 0 && wall.friction > 0 && holdsSubstepStaticFriction(b)
        let orderWall = wall.velocity.lengthSquared == 0 && SoftBalloon.contactOrderOnFlatFaces
            && SoftBalloon.contactOrderOnLoadedWalls && body.hasRecentWindowContact()
        var wallContacts: [(vertex: Int, normal: Vector2)] = []
        let tangent = Vector2(x: -wall.normal.y, y: wall.normal.x)
        for i in 0..<body.vertexCount {
            let point = body.solverPositions[i]
            let distance = point.dot(wall.normal) - wall.offset
            if distance < 0 {
                touched = true
                let inset = normalOnly ? 4 * max(point.x.ulp,point.y.ulp,wall.offset.ulp) : 0
                body.resolveContact(vertex: i, penetration: distance - inset, normal: wall.normal, bodyVelocity: wall.velocity,
                                    friction: normalOnly ? 0 : wall.friction, dt: dt,
                                    hardContactOffset: SoftBalloon.contactLambdaFalloff ? nil : wall.offset); guard body.provenanceFailureReason == nil else { return }
                b.contactNormals[i] = ContactNormalSnapshot(vertex: i, normal: SIMD2(Float(wall.normal.x), Float(wall.normal.y)), windowID: nil)
                if orderWall { wallContacts.append((i, wall.normal)) }
                if holds && !normalOnly {
                    b.heldWallContacts.append(HeldWallContact(vertex: i, normal: wall.normal, offset: wall.offset,
                        friction: wall.friction, depth: -distance, used: (body.solverPositions[i] - point).dot(tangent)))
                }
            }
        }
        if wallContacts.count > 1 { body.preserveFlatContactOrder(wallContacts, wallOffset: wall.offset) }
        if holds && normalOnly { holdStaticWallContacts(wall, on: b) }
        if touched && !b.frameContacts.contains(where: { $0.windowID == nil && $0.normal == wall.normal }) {
            b.frameContacts.append(WindowContactObservation(normal: wall.normal, windowID: nil))
        }
    }

    /// Static friction over the whole substep (0 off, 1 bodies that hold water, 2 every body, 3 bodies that hold water
    /// and every body at rest; default 3 with `substepStaticFrictionPatch` since the user's 2026-12-06 decision, off
    /// before).
    ///
    /// The first wall pass resolves a contact's friction against the vertex's predicted velocity only; the area,
    /// edge, shape and attachment passes that follow move the contact vertices along the wall with no friction.
    /// A load that those passes balance inside the body every substep then slides the contact patch: the
    /// enclosed water's pressure pushes the contact vertices along the floor and the free vertices the other
    /// way (zero net force); friction holds only the first part, so the floor gives the body a net push each
    /// substep, and the body slides at the speed where velocity retention takes that push back (pure water 2-12
    /// mm/s over the seven families, Round 12 mm/s; water and gas 2-9 mm/s; without end and without sleep). Each late
    /// normal wall pass then holds the contacts that touched the static wall in the first pass and still touch it:
    /// their tangential displacement since the substep start is cancelled within the same Coulomb budget (friction
    /// x the penetration the first pass resolved, less the friction correction already applied). A sliding contact
    /// keeps its kinetic friction. 1 leaves every body without water bit-identical; 2 also stops the 1-2 mm/s creep
    /// of a dry body refilled after a full deflate, and changes dry results.
    ///
    /// The same slide moves a slack dry body (about a quarter of its standard area or less, whether refilled after a
    /// full deflate or deflated that far): at rest the membrane pass before the contacts pushes the floor patch along
    /// the floor every substep and the area and shape passes pull it most of the way back (Round, two puffs after a
    /// full deflate: +27 um, -8 um, -13 um per substep, net 6.7 um = 1.6 mm/s); the first pass's friction acts on the
    /// patch's stored velocity, 0.3 mm/s there against its true 1.6 mm/s, so nothing resists the net slide. A taut
    /// body's passes agree on the patch (net 0) and it rests. 3: as 1, and every other body while the sleep logic
    /// counts it still (`sleepQuietSeconds` > 0: eligible, its frame moves under `sleepMaxSpeed`, within
    /// `sleepMaxDrift`); moving, held and newly woken bodies keep the first-pass friction alone, so the drop and drag
    /// feel is unchanged, but resting piles and a window pressing a resting body change (no hold while sleep is off).
    public static var substepStaticFriction = 3
    /// With `substepStaticFriction`: false holds each contact vertex within its own budget; true holds only the
    /// contact patch's mean slide, one shift for all its vertices within the summed budget, and leaves the patch's
    /// deformation along the wall as before (a resting Notes knot corner is not squeezed). Default true since the
    /// user's 2026-12-06 decision.
    public static var substepStaticFrictionPatch = true
    func holdsSubstepStaticFriction(_ b: BalloonInstance) -> Bool {
        switch PhysicsWorld.substepStaticFriction {
        case 2: return true
        case 1: return b.gas.totalLiquidVolume > 0
        case 3: return b.gas.totalLiquidVolume > 0 || b.sleepQuietSeconds > 0
        default: return false
        }
    }
    private func holdStaticWallContacts(_ wall: HalfPlaneWall, on b: BalloonInstance) {
        let body = b.body
        let start = body.selfCCDStartPositions
        guard start.count == body.vertexCount else { return }
        let x = body.solverPositions
        let tangent = Vector2(x: -wall.normal.y, y: wall.normal.x)
        // Contacts of this wall that still touch it: no farther from it than the penetration this substep resolved.
        var held: [(k: Int, slide: Double)] = []
        for k in b.heldWallContacts.indices {
            let c = b.heldWallContacts[k]
            guard c.normal == wall.normal, c.offset == wall.offset else { continue }
            let p = x[c.vertex]
            guard p.dot(wall.normal) - wall.offset <= c.depth else { continue }
            held.append((k, (p - start[c.vertex]).dot(tangent)))
        }
        guard !held.isEmpty else { return }
        if PhysicsWorld.substepStaticFrictionPatch {
            // The patch as a whole: its mean slide is cancelled within the patch's summed budget, one shift for all.
            var used = 0.0, slide = 0.0, budget = 0.0
            for h in held { let c = b.heldWallContacts[h.k]; used += c.used; slide += h.slide; budget += c.friction * c.depth }
            let total = Swift.min(Swift.max(used - slide, -budget), budget)
            let correction = (total - used) / Double(held.count)
            guard correction != 0, correction.isFinite else { return }
            for h in held {
                body.holdWallContact(vertex: b.heldWallContacts[h.k].vertex, by: tangent * correction)
                guard body.provenanceFailureReason == nil else { return }
                b.heldWallContacts[h.k].used += correction
            }
            return
        }
        for h in held {
            let c = b.heldWallContacts[h.k]
            let budget = c.friction * c.depth
            let total = c.friction.isInfinite ? c.used - h.slide : Swift.min(Swift.max(c.used - h.slide, -budget), budget)
            let correction = total - c.used
            guard correction != 0 else { continue }
            body.holdWallContact(vertex: c.vertex, by: tangent * correction); guard body.provenanceFailureReason == nil else { return }
            b.heldWallContacts[h.k].used = total
        }
    }

    /// L3：把整只气球当作包围圆（等效半径）沿法向整体推出，位移当作搬运，接近的法向速度改为接触体速度（非弹性）。
    /// With `l3RigidPushCap` the translation of one call is limited to `l3RigidPushLimit`.
    private func pushOutRigid(_ b: BalloonInstance, normal n: Vector2, penetration d: Double, bodyVelocity: Vector2, dt: Double) {
        if d >= 0 { return }
        let body = b.body
        var depth = -d
        if PhysicsWorld.l3RigidPushCap { depth = Swift.min(depth, l3RigidPushLimit(obstacleVelocity: bodyVelocity, dt: dt)) }
        l3RigidPushLargest = Swift.max(l3RigidPushLargest, depth)
        let shift = n * depth
        for i in 0..<body.vertexCount {
            body.shiftPrevious(vertex: i, by: shift); guard body.provenanceFailureReason == nil else { return }
            let vn = (body.solverVelocities[i] - bodyVelocity).dot(n)
            if vn < 0 { body.shiftPrevious(vertex: i, by: n * (vn * dt)); guard body.provenanceFailureReason == nil else { return } }
        }
        body.translate(by: shift); guard body.provenanceFailureReason == nil else { return }
    }

    /// L3 rigid push cap (on by default since Dec 2026; R15 「退避恢复不把球突然弹开」): the L3 disc push (`pushOutRigid`, from
    /// `projectWallRigid` and `projectWindowsRigid`) translates the body by at most
    /// max(`settings.maxFrameDisplacement` / substeps, the pushing wall's or window's own travel this substep) per
    /// substep (`l3RigidPushLimit`), the effective cap of `clampContactTransport` (setting or the window's travel,
    /// whichever is larger) taken per substep. Off, the push translates the body by the whole disc penetration in one
    /// substep, and neither retreat recovery bound reaches L3 bodies: a Bunny lying on the floor (area centroid about
    /// 60 mm up, disc radius about 120 mm) jumps about 60 mm (estimate, audit BH), and a window appearing over a
    /// ball's centre pushes it by its radius plus the depth, 100-200 mm, in one substep.
    ///
    /// Nothing is stored for the remainder: the disc still penetrates in the next substep and is pushed again, so the
    /// rest is carried to later substeps and frames at the cap (40 mm per frame by default, 2.4 m/s at 60 Hz). The
    /// inelastic velocity change of the push is kept unchanged. Walls stay safe with the cap: L3 bodies are never
    /// joint-static (`jointStaticBodyIDs` leaves L3 layers out), so the owned per-vertex static wall passes (endpoint
    /// preparation and the terminal wall projection, `projectWallRecording` on `substepWalls`) keep every outline
    /// vertex inside the static walls in every substep, and only the disc, not the outline, stays past the wall for a
    /// few substeps. Windows need the travel term: L3 bodies have no joint static window rows, and the disc is their
    /// only whole-body response to a window (the late normal window pass still projects their vertices one by one,
    /// under the new-window ramp), so a window moving faster than the cap still carries the body along at its own
    /// speed. A nonpositive or non-finite `settings.maxFrameDisplacement` leaves the push uncapped. Tests:
    /// `L3RigidPushCapTests` (the largest push of a frame is `l3RigidPushLargest`).
    /// Probe knob `l3cap=1`.
    public static var l3RigidPushCap = true

    /// Largest translation a single L3 disc push (`pushOutRigid`) applied in the current frame attempt, m (diagnosis
    /// and tests; reset in `beginFrame`, part of the frame transaction; read nowhere in the physics).
    private(set) var l3RigidPushLargest = 0.0

    /// The per-substep translation limit of `l3RigidPushCap` against an obstacle moving at `obstacleVelocity`;
    /// infinity when `settings.maxFrameDisplacement` is not a positive finite value.
    private func l3RigidPushLimit(obstacleVelocity: Vector2, dt: Double) -> Double {
        let frameCap = settings.maxFrameDisplacement
        guard frameCap.isFinite, frameCap > 0 else { return .infinity }
        let substepCap = frameCap / Double(Swift.max(contactRampFrame.substeps, 1))
        let travel = obstacleVelocity.length * Swift.max(dt, 0)
        let limit = Swift.max(substepCap, travel)
        return limit.isFinite ? limit : .infinity
    }

    private func equivalentRadius(_ body: SoftBalloon) -> Double {
        var a = 0.0
        for r in body.worldRegionInputs where !r.isThroat { a += max(r.area, 0) }
        return (a / Double.pi).squareRoot()
    }

    /// Centre of the L3 rigid wall/window disc: 1 (default) the outline's area centroid, 0 the
    /// vertex mean (the old centre, A/B only). The disc stands for the body by its area, so it is
    /// centred on that area. The vertex mean follows how densely the outline is sampled: on the
    /// NC7 Round it sits about 105 mm below the area centroid, next to the knot, and its disc
    /// reached below the outline, holding five of the seven families 16 to 47 mm off the floor or
    /// a window they rest on (sidepress-probe `l3crowd`/`birthfit`). On the area centroid no
    /// family is held off the floor; the Heart's disc still reaches 28 mm past its top (151 mm
    /// radius, lobes 123 mm above the area centroid), so a helium Heart stops that far under a
    /// ceiling in L3. Per-vertex hard wall planes keep every outline inside either way.
    public static var l3DiscCentre = 1

    private func l3DiscCentrePoint(of body: SoftBalloon) -> Vector2 {
        PhysicsWorld.l3DiscCentre == 0 ? body.solverCentroid : Self.areaCentroid(of: body)
    }

    /// Whether some vertex of either body lies inside the other's outer loop (`deepPairNeedsOverlap`).
    private func outlinesOverlap(_ a: SoftBalloon, _ b: SoftBalloon) -> Bool {
        let boxA = a.solverBoundingBox, boxB = b.solverBoundingBox
        guard rectsIntersect(boxA, boxB) else { return false }
        return Self.vertexInside(a, boxA, peer: b, boxB) || Self.vertexInside(b, boxB, peer: a, boxA)
    }

    /// Deep-pair rule centres of `bodies` (in `balloons` order): `deepPairCentrePoint`, or in an
    /// L3 layer with `l3PairDiscCentre` 1 the area centroid (see there).
    private func deepPairCentres(_ bodies: [SoftBalloon]) -> [Vector2] {
        guard PhysicsWorld.l3PairDiscCentre != 0, !l3ActiveLayers.isEmpty else { return bodies.map { PhysicsWorld.deepPairCentrePoint(of: $0) } }
        return bodies.indices.map { k in
            k < balloons.count && l3ActiveLayers.contains(balloons[k].layer) ? Self.areaCentroid(of: bodies[k])
                : PhysicsWorld.deepPairCentrePoint(of: bodies[k])
        }
    }

    /// Area centroid of a body's outline: the outer loop minus the holes, whatever their winding
    /// (as `BalloonSnapshot.areaCentroid`); the vertex mean when the outline is degenerate.
    static func areaCentroid(of body: SoftBalloon) -> Vector2 {
        let p = body.solverPositions
        guard let reference = p.first else { return body.solverCentroid }
        var area = 0.0, mx = 0.0, my = 0.0
        for (k, loop) in body.loopRanges.enumerated() where loop.count >= 3 {
            var a = 0.0, cx = 0.0, cy = 0.0
            for i in 0..<loop.count {
                let u = p[loop.start + i] - reference, v = p[loop.start + (i + 1) % loop.count] - reference
                let cross = u.x * v.y - v.x * u.y
                a += cross; cx += (u.x + v.x) * cross; cy += (u.y + v.y) * cross
            }
            let sign = (k == 0 ? 1.0 : -1.0) * (a < 0 ? -1.0 : 1.0)
            area += sign * a / 2; mx += sign * cx / 6; my += sign * cy / 6
        }
        guard area.isFinite, abs(area) > 1e-12, mx.isFinite, my.isFinite else { return body.solverCentroid }
        return Vector2(x: reference.x + mx / area, y: reference.y + my / area)
    }

    private func projectWallRigid(_ wall: HalfPlaneWall, on b: BalloonInstance, dt: Double) {
        let body = b.body
        var d: Double
        if PhysicsWorld.l3WallByDeepestVertex {
            // The deepest outline vertex past the wall (see `l3WallByDeepestVertex`).
            d = .infinity
            for p in body.solverPositions { d = Swift.min(d, p.dot(wall.normal) - wall.offset) }
        } else {
            let c = l3DiscCentrePoint(of: body)
            d = c.dot(wall.normal) - wall.offset - equivalentRadius(body)
        }
        if d < 0 {
            pushOutRigid(b, normal: wall.normal, penetration: d, bodyVelocity: wall.velocity, dt: dt); guard body.provenanceFailureReason == nil else { return }
            if !b.frameContacts.contains(where: { $0.windowID == nil && $0.normal == wall.normal }) {
                b.frameContacts.append(WindowContactObservation(normal: wall.normal, windowID: nil))
            }
        }
    }

    private func projectWindowsRigid(on b: BalloonInstance, dt: Double) {
        let body = b.body
        for (w, sdf, _) in frameWindows where w.layer == b.layer {
            var d: Double, n: Vector2
            if PhysicsWorld.l3WallByDeepestVertex {
                // The outline vertex deepest into the window, along its own normal there.
                d = .infinity; n = .zero
                for p in body.solverPositions {
                    let (dist, normal) = sdf.evaluate(p)
                    if dist < d { d = dist; n = normal }
                }
            } else {
                let c = l3DiscCentrePoint(of: body)
                let (dist, normal) = sdf.evaluate(c)
                d = dist - equivalentRadius(body); n = normal
            }
            if d < 0 {
                pushOutRigid(b, normal: n, penetration: d, bodyVelocity: w.velocity, dt: dt); guard body.provenanceFailureReason == nil else { return }
                if !b.frameContacts.contains(where: { $0.windowID == w.id }) {
                    b.frameContacts.append(WindowContactObservation(normal: n, windowID: w.id))
                }
            }
        }
    }

    /// 刚出现的窗口把接触修正从0渐进到满的时长（秒，决策173）。设0即退回原行为。
    public static var newWindowRampSeconds = 0.25
    /// Legacy diagnostic A/B mode, disabled in the product since 2026-12-12.
    /// A window that disappears, or moves away faster than a bound, while it presses a balloon
    /// is taken away from it at that bound, not at once. While a window holds a squashed
    /// membrane, every substep the membrane pass moves the pressed vertices back towards their
    /// unpressed shape and the window projection puts them back (Bunny pressed 30 mm by a window
    /// over its top, held: 13 mm and 13.5 mm per substep at the pressed vertex; the floor side
    /// the same). With the window gone that whole step lands in the first substep: 21 mm on one
    /// vertex in one frame (17 mm of it shape), and the stored compression launches the body off
    /// the floor (8 cm rise after a 13 mm push-down); a window dragged away at 1 m/s or more does
    /// the same (16-20 mm per frame). With this switch the balloons a window touched in its last
    /// frame keep that frame of it (under its own id, -1 - window id) as an obstacle withdrawing
    /// from them along their mean contact normal at `departedWindowSpeedScale` x
    /// `retreatMaxSpeed` (the user's vertex speed bound for window events; 0.25 x 0.9 =
    /// 0.225 m/s, 3.75 mm per 60 Hz frame, under the 6 mm per frame an appearing window pushes
    /// with), through the moving-window contact path (inelastic against its velocity; not in the
    /// hard gate, joint static solve or material run response). A window still present leaves
    /// one only when its reach towards the balloon fell back by more than that bound this frame;
    /// slower windows keep their own contact. The squashed side follows it at that speed; a
    /// balloon resting on it falls freely, since its fall stays slower than the withdrawal.
    /// Dropped as soon as the balloon no longer touches it, after `departedWindowMaxSeconds`, or
    /// when the balloon leaves the window's layer; no sleep while it lasts; part of the frame
    /// transaction. Probe knob `wgone=0` turns it off, `wgonev=<scale>` sets the speed scale.
    /// Rejected: keeping it in place with its correction fading over the new-window ramp (the
    /// appear ramp reversed): the squashed side came back the same, but a balloon resting on a
    /// window that closed hung for the ramp (1 mm fall after 10 frames instead of 15-21 mm).
    /// Speed scale measured (window over the top pressing 30 mm, then gone; largest per-frame
    /// vertex move / rise above the pre-press rest): 0.25: 3.8-4.5 mm / -3 to 9 mm; 0.4: 6-7 mm /
    /// 4-22 mm; 0.5: 7.5-8.7 mm / 11-23 mm; 1.0: 11.5-15 mm / 19-48 mm (off: 11.5-20.5 / 19-49).
    public static var departedWindowWithdraws = false
    public static var departedWindowSpeedScale = 0.25
    /// Longest a departed window is kept while the balloon still touches it (s): 0.225 m of
    /// withdrawal at the default speed, deeper than any press it can hold.
    public static var departedWindowMaxSeconds = 1.0
    private struct DepartedWindow {
        let original: WindowObstacle
        /// Unit direction away from the balloon (minus its mean contact normal on this window).
        let direction: Vector2
        let goneAt: Double
        /// This frame's position, velocity and translation.
        var current: WindowObstacle
        var movement: Vector2
    }
    /// Windows that disappeared while touching a balloon, per balloon (see `departedWindowWithdraws`).
    private var departedWindows: [BalloonID: [DepartedWindow]] = [:]

    /// Record the windows that disappeared since the last stepped frame while touching a
    /// balloon (its last frame's contacts; a woken sleeper keeps the contacts it fell asleep
    /// with), retire the ones it no longer touches, and move the rest to this frame's position.
    /// Runs at frame start, before the contacts are cleared and `frameWindows` is replaced.
    private func noteDepartedWindows(frameDt: Double) {
        guard PhysicsWorld.departedWindowWithdraws, PhysicsWorld.departedWindowSpeedScale > 0 else {
            if !departedWindows.isEmpty { departedWindows.removeAll() }
            return
        }
        let present = Set(lastObstacles.windows.map(\.id))
        let speed = Swift.max(settings.retreatMaxSpeed, 1e-3) * PhysicsWorld.departedWindowSpeedScale
        var next: [BalloonID: [DepartedWindow]] = [:]
        for b in balloons where !b.isRemoving {
            func touched(_ id: Int) -> Bool { b.frameContacts.contains { $0.windowID == id && !$0.isBalloon } }
            var list = (departedWindows[b.id] ?? []).filter { d in
                d.original.layer == b.layer && touched(d.current.id) &&
                    simTime - d.goneAt + frameDt <= PhysicsWorld.departedWindowMaxSeconds
            }
            for c in b.frameContacts {
                guard let id = c.windowID, id >= 0, !c.isBalloon,
                      departedWindows[b.id]?.contains(where: { $0.original.id == id }) != true,
                      !list.contains(where: { $0.original.id == id }),
                      let last = frameWindows.first(where: { $0.obstacle.id == id })?.obstacle,
                      last.layer == b.layer else { continue }
                var sum = Vector2.zero
                for (_, n) in b.contactNormals where n.windowID == id { sum = sum + Vector2(x: Double(n.normal.x), y: Double(n.normal.y)) }
                if sum.length < 1e-9 { sum = c.normal }
                guard sum.length > 1e-9 else { continue }
                let away = sum * (-1 / sum.length)
                if present.contains(id), let now = lastObstacles.windows.first(where: { $0.id == id }), now.layer == b.layer {
                    // Still there: only when its reach towards the balloon fell back faster than the bound.
                    func reach(_ r: BoardRect) -> Double {
                        Swift.max(-away.x * r.minX, -away.x * r.maxX) + Swift.max(-away.y * r.minY, -away.y * r.maxY)
                    }
                    guard reach(last.frame) - reach(now.frame) > speed * frameDt else { continue }
                }
                var ghost = last; ghost.id = -1 - id
                list.append(DepartedWindow(original: last, direction: away, goneAt: simTime, current: ghost, movement: .zero))
            }
            for k in list.indices {
                let d = list[k], r = d.original.frame
                func shifted(_ t: Double) -> BoardRect {
                    BoardRect(x: r.x + d.direction.x * speed * t, y: r.y + d.direction.y * speed * t, width: r.width, height: r.height)
                }
                let t0 = simTime - d.goneAt, t1 = t0 + frameDt
                var w = d.original
                w.id = d.current.id
                w.frame = shifted(t1); w.previousFrame = shifted(t0); w.velocity = d.direction * speed
                list[k].current = w
                list[k].movement = d.direction * (speed * frameDt)
            }
            if !list.isEmpty { next[b.id] = list }
        }
        departedWindows = next
    }
    /// 新静态窗口深压、移动窗口安全区相交即退避；沿用名称以兼容既有诊断 harness。
    public static var newWindowRetreatEnabled = true
    /// 仅新出现的静态窗口使用此深压重叠比；其余浅压保留既有渐进。
    /// 移动窗口不使用此历史工程阈值，安全区相交即前置退场。
    public static var newWindowRetreatMinOverlap = 0.30
    /// 由新窗口或移动窗口前置退避送走的球与它的退避时刻（`retreatEnteredTick`），两者一致才算数：
    /// 球被别的路径重新退避或放回之后，时刻对不上，这一项自动失效。只有这些球多一道放回前提，其余退避照旧（决策194）。
    private var newWindowRetreatTicks: [BalloonID: Int] = [:]

    /// A compressed membrane can lengthen, and the enclosed gas can compress.
    /// A fixed-perimeter stadium is not a capacity bound on this balloon.
    /// Ordinary two-sided pressure uses the local material sections and dwell
    /// in RetreatStateMachine.observe. Only intercept a closing trap here.
    private func closingWindowPinch(_ b: BalloonInstance) -> (blockers: Set<Int>, atTop: Bool)? {
        let contacts = b.frameContacts
        let threshold = settings.squeezeThreshold
        guard threshold.isFinite, contacts.count >= 2,
              let display = lastObstacles.displays.first(where: {
                  $0.frame.contains(b.body.solverBoundingBox.center)
              })?.frame else { return nil }

        let x = Vector2(x: 1, y: 0), y = Vector2(x: 0, y: 1)
        func window(pushing direction: Vector2) -> WindowObstacle? {
            guard let id = contacts.first(where: { $0.normal == direction && $0.windowID != nil })?.windowID else {
                return nil
            }
            return lastObstacles.windows.first { $0.id == id && $0.layer == .normal }
        }

        // Preserve the top support's blocker set and its return semantics.
        // A stationary or withdrawing support cannot create a new closing slit.
        if contacts.contains(where: { !$0.isBalloon && $0.windowID == nil && $0.normal == y * -1 }),
           let window = window(pushing: y), let before = window.previousFrame,
           window.frame.maxY > before.maxY,
           display.maxY - window.frame.maxY <= (1 - threshold) * b.body.goalWidth(along: y) {
            let span = b.body.goalWidth(along: x)
            let frame = window.frame
            let radius = max(0, min(window.cornerRadius, frame.width / 2, frame.height / 2))
            let center = b.body.solverBoundingBox.center.x
            let fullySupported = center - span / 2 >= frame.minX + radius
                && center + span / 2 <= frame.maxX - radius
            if let blockers = topSupportBlockers(startingAt: window, in: display, escapeWidth: span) {
                return (blockers, true)
            }
            if fullySupported || risingRimSupportsOutline(b, window: window) {
                return ([window.id], true)
            }
        }

        guard !contacts.contains(where: \.isBalloon),
              let left = window(pushing: x), let right = window(pushing: x * -1), left.id != right.id else { return nil }
        let gap = right.frame.minX - left.frame.maxX
        let previousGap = (right.previousFrame ?? right.frame).minX - (left.previousFrame ?? left.frame).maxX
        let closing = previousGap - gap
        // A brief squeeze is allowed. Bypass the dwell only when the slit is
        // closing completely by the next sample and the configured width is lost.
        guard closing > 0, gap <= closing, gap <= (1 - threshold) * b.body.goalWidth(along: x) else { return nil }
        let span = b.body.goalWidth(along: y)
        guard [left, right].allSatisfy({
            $0.frame.minY - display.minY < span && display.maxY - $0.frame.maxY < span
        }) else { return nil }
        return ([left.id, right.id], false)
    }

    /// A window closing a body against the display wall opposite it, on any side (0 off; 1 the gap in the
    /// current sample; 2 the gap one more step of the same closing motion ahead, default since Dec 2026: prevents
    /// Treble refusal crash and wall-pinch pops). Thread V, 2026-12-06 (R15).
    ///
    /// `closingWindowPinch` knows two corridors: the display top over a window that rises, and two windows from left and
    /// right. A window that moves toward a side wall (or lowers onto the floor) over a balloon is neither, and the other
    /// entries are too slow for it: the squeeze dwell is 0.16 s, the crush dwell 3 s, and the moving-window entry is off
    /// in the product. At 0.1 m per frame a large window crushes a Round against the screen edge to area 0.29 in four
    /// frames; only then, flush with the edge, does it cover the body and retreat it, and the body re-inflates in the
    /// other layer against the display wall and slides out at 85-190 mm per frame.
    ///
    /// The window must move toward a display wall from the side it contacted or approached. The corridor is too
    /// narrow when it falls below `1 - squeezeThreshold` of the body's rest width. An established contact spanning
    /// the middle half of the body can look one sample ahead in mode 2. A first contact or a partial-height face
    /// needs a narrow gap and contact with the actual outline in the current sample. A partial-height face also
    /// needs to block exits that the body could clear within the frame displacement budget. This gives ordinary
    /// side pressure and corner contact room to deform or roll out. Retreat uses the existing closing-corridor path.
    public static var closingWallPinch = 2
    /// A retreat the refused-frame recovery forced (`recoverRefusedFrame`) eases out like a closing-corridor retreat:
    /// while its speed limit runs, `boundCorridorRetreatRecovery` bounds each vertex's move per substep. Off by default:
    /// a trade the user decides. A forced retreat keeps the pose of the state before the refused frame, often deeply
    /// squeezed (Treble against the display edge: area 0.17), and re-inflates in the other layer within the re-stepped
    /// frame: its centroid jumped 226 mm, and the deformation speed limit does not touch the rigid motion that leaves
    /// behind (50-75 mm per frame without gravity afterwards).
    /// Measured 2026-12-06 on thread V's 48 slow edge cases (wsweep edge, 8 recovered): the largest move once the window
    /// stopped fell from 82-111 to 9-12 mm with gravity and from 97-226 to 63-121 mm without; the recovered frame itself
    /// still jumps (Round about 55 mm, Treble 121 mm), since the bound runs before the wall projection and later passes
    /// of the substep move the outline further; the bodies stay on the front layer under the covering window instead of
    /// springing out from under it. Cost: visible spike frames while they ease out, 378 -> 421 outward and 113 -> 126
    /// inward over the 48 cases (Heart, gravity, 0.1 m/frame: 10 -> 35, inward peak 1.5 -> 10.4 px). Off: bit-identical
    /// (ident-g); on: the default wsweep 840 and rpop 392 cases are unchanged (none recovers). Probe knob `rcvease`.
    public static var recoveryRetreatEasesOut = false
    /// A retreat the refused-frame recovery forced (`recoveryRetreatEasesOut`'s retreats) eases out under a bound that runs
    /// once per substep after the last position pass (after the free wall gap, before the contact damping and
    /// `endSubstep`), and not before the wall projection: while its speed limit runs, no vertex ends a substep further
    /// from where it began it than its share of `settings.maxFrameDisplacement` (the user's single-frame displacement
    /// limit for the retreat speed-limit window, decision 181: 40 mm per frame, 2.4 m/s), with the factor smoothed along
    /// each loop as in `boundCorridorRetreatRecovery`. Takes the place of `recoveryRetreatEasesOut`'s bound for these
    /// retreats (it needs no other switch). On by default since Dec 2026 (probe knob `rcvend`); thread AT, 2026-12-06 (R15).
    ///
    /// Why after the passes (stage dumps of the recovered frame, wsweep edge, BS_WS_STAGE): the bound before the wall
    /// projection holds only the prediction and the membrane pass. The passes after it re-inflate the squeezed outline
    /// unbounded: Treble (no gravity, 0.02 m/frame, area 0.17 at the refusal), first substep: the gas-area projection
    /// moved vertices up to 117 mm (area 0.18 -> 1.07), the edge pass up to 140 mm, the implicit membrane up to 118 mm,
    /// the free wall gap up to 75 mm; the frame ended at area 0.76, centroid 121 mm away (Round, gravity, 0.1 m/frame:
    /// 55 mm). And it holds the membrane's push into the display wall back to the substep start before the wall can
    /// answer it, so a body re-inflated against the wall stays flattened on it for the whole limit and springs off when
    /// the limit ends (with the bound also after the passes: Notes, no gravity, 23-35 mm/frame at the release).
    /// The start of the substep is the accepted pose, inside every display wall, so a vertex held on the segment from its
    /// start toward its solved position stays inside them.
    /// Why this cap: re-inflating against the wall moves the outline by about half the width it regains (Round about
    /// 110 mm, Treble about 190 mm), so the cap sets how many frames the squeezed outline stays visible, and its folds
    /// with it. New inward notch frames over V's 48 slow edge cases (off: 113): this bound alone at `retreatMaxSpeed`
    /// (15 mm/frame) 160, with a 23-29 mm/frame spring-off at the release; also before the walls at 15, 30 and 60 mm/frame
    /// 160, 136 and 126; this bound alone at 40 mm/frame 117.
    /// Measured (the 48 cases, 8 recovered; off / `recoveryRetreatEasesOut` / this), the recovered frame and the 30 after
    /// it: largest vertex move in a frame 162-304 / 95-249 / 40 mm; largest vertex-mean move 83-101 / 16-22 / 17-25 mm;
    /// area-centroid move of the recovered frame Round 126-132 / 55-56 / 22-23, Heart 78 / 37 / 22, Notes 97-113 /
    /// 43-69 / 31-44, Treble 202-226 / 109-121 / 102-111 (an outline folded to area 0.2-0.3: its area centroid moves
    /// further than any vertex; vertex mean 13-15 mm). Visible spike frames outward 380 / 423 / 403 (knot needles
    /// 284 / 327 / 301: a Round or Heart left resting on the floor, instead of thrown across the screen, shows its resting
    /// knot needle), new inward notches 113 / 127 / 117 (Notes and Treble eased out against the wall: the closed cleft
    /// between two lobes pressed on the wall). Bunny, Donut and Rabbit-Cookie on the same edge set (3 recovered): largest
    /// vertex move 193-286 -> 40 mm, outward 240 -> 260 (all knot needles), new inward 67 -> 73. With `closingWallPinch` 2
    /// none of the 48 recovers and this changes nothing. The other 40 cases, the default wsweep (840) and rpop (392)
    /// matrices, the vscore census and the 1.2.2 feel are unchanged (none recovers); off is bit-identical (ident-g).
    public static var recoveryRetreatEasesOutAfterPasses = true
    /// Every entry into a front/behind layer eases out under `recoveryRetreatEasesOutAfterPasses`'s bound (R15: a retreat
    /// must not suddenly throw a balloon). 0 off (default), 1 on, 2 on and measured from the start carried by the body's
    /// rigid velocity. Probe knob `layerentry`; thread BI, 2026-12-06, not yet measured.
    ///
    /// What it bounds: for `retreatSpeedLimitSeconds` (0.35 s, the retreat speed-limit window) after a body's layer
    /// becomes front or behind, while it is not held (grab, drag) and its layer is not in L3, no vertex ends a substep
    /// further from where it began it than its share of `settings.maxFrameDisplacement` (40 mm per frame), with the factor
    /// smoothed along each loop (`boundCorridorRetreatRecovery`), once per substep after the last position pass (the free
    /// wall gap), before the contact damping and `endSubstep`. Entry is detected generally, whatever moved the layer: the
    /// layer differs from the last frame-end layer (`lastFrameEndLayer`), checked at the frame start after the frame-start
    /// retreats (crowd, covered, crush; commands such as `setLayer`, pin, grab restore and the public `forceRetreat` have
    /// already run), before this bound in every substep (retreats inside a substep) and at the frame end before the
    /// frame-end layer is recorded (the timed squeeze retreat). The counter is `BalloonInstance.layerEntryBoundRemaining`
    /// (in the transactional capture and the owned checkpoint, omitted there while 0).
    /// Why: the audit (thread BH) found the re-inflation of a squeezed body after the squeeze, crowd, covered and crush
    /// retreats unbounded in position. `limitRetreatSpeed` clamps only velocities (`SoftBalloon.clampSpeeds`); the area,
    /// edge, membrane and free-wall-gap passes of the same substep move positions freely: 47 mm per frame at area 0.85,
    /// 85-190 mm per frame for covered-after-crush. `setLayer`, pin/unpin and the grab restore call `retreat.reset()` or
    /// keep no speed limit at all, so a squeezed body moved to the back or front popped out in one frame.
    /// Why not normal-layer entries: entering the normal layer turns window collision on; a vertex pulled back toward its
    /// substep start can land back inside a window (why decision 181's clamp was removed, see `recordFrameEndLayer`).
    /// Those keep `normalLayerEntryRemaining`, the contact ramp and `retreatReturnExtrusion`'s bound.
    /// Relation to `recoveryRetreatEasesOutAfterPasses`: the same bound and cap, for every entry instead of only retreats
    /// the refused-frame recovery forced. With both on, a body that option bounds in this substep is not bounded again
    /// here. `recoveryRetreatEasesOut` and `closingWallPinch`'s bound before the wall projection are unchanged (they act
    /// at another stage; this one holds what the passes after them still move). `closingWallPinch` retreats a body
    /// before the crush, but misses corner-touching windows and windows pressing into a pile; this bounds the retreat
    /// itself, whatever triggered it.
    /// Mode 2 (momentum): the bound measures from the substep start translated by v x dt, v the body's rigid (centre of
    /// mass) velocity before the prediction, shortened so the translated start stays inside the static display walls
    /// (`layerEntryCarryInsideWalls`). A body thrown into a retreat (or released from a grab restore while moving) keeps
    /// its momentum and only the newly created displacement (re-inflation) is capped; mode 1 also caps the carried
    /// motion at 2.4 m/s for the window. Rotation is not carried.
    /// Expected costs (to measure): the visible squeezed outline lasts a few frames longer (like `rcvend`'s 113 -> 117 new
    /// inward notch frames) and a body still squeezed when the 0.35 s end may spring off then. Off: every new path is
    /// gated on it; only the rollback copy and the checkpoint restore touch the counter, which stays 0 (the checkpoint
    /// field is omitted), and the shared bound runs unchanged without a carry, so frames are bit-identical.
    public static var retreatLayerEntryBound = 0
    /// With `closingWallPinch` on: while a body a window retreated (`isContactWindowRetreat`) is under the retreat speed
    /// limit (`retreatSpeedLimitSeconds` after entry), no vertex moves further from where it began the substep than
    /// `retreatMaxSpeed` x substep, before the walls are projected. A retreat keeps the accepted pose, so a body the window
    /// had squeezed (Round to area 0.85 at the allowed squeeze) re-inflated in the other layer within the entry frame,
    /// against the display wall: its centroid jumped 47 mm in one frame. The retreat speed limit already bounds these
    /// bodies' velocities (end of substep); this bounds the same motion where the area projection moves positions
    /// directly, so the body eases back out at that speed (thread U's return extrusion bounds the window push on a return
    /// the same way). The factor is smoothed along each loop: a clamp per vertex left a one-frame 12 px notch (Rabbit-Cookie,
    /// window 0.4 m/frame), and one factor for the whole body held it squashed on the wall for the whole limit and let
    /// it spring off at 49 mm/frame afterwards (measured 2026-12-06, wsweep edge).
    /// `cap` (`recoveryRetreatEasesOutAfterPasses`): the bound per substep instead of `retreatMaxSpeed` x substep.
    /// `carry` (`retreatLayerEntryBound` 2): the bound is measured from the substep start translated by it (nil: from the
    /// start itself, as before).
    private func boundCorridorRetreatRecovery(_ b: BalloonInstance, dt: Double, cap capOverride: Double? = nil,
                                              carry: Vector2? = nil) {
        guard retreatWindowStillReaches(b) else { return }
        let body = b.body
        var start = body.selfCCDStartPositions
        guard start.count == body.vertexCount else { return }
        if let c = carry { for i in 0..<start.count { start[i] += c } }
        let cap = capOverride ?? Swift.max(settings.retreatMaxSpeed, 1e-3) * dt
        let positions = body.solverPositions
        var raw = [Double](repeating: 1, count: body.vertexCount)
        var any = false
        for i in 0..<body.vertexCount {
            let length = (positions[i] - start[i]).length
            if length > cap { raw[i] = cap / length; any = true }
        }
        guard any else { return }
        // A smooth factor along each loop: the minimum over +-k neighbours, then their mean over +-k. Every vertex keeps
        // a factor no larger than its own (each mean term's window holds the vertex), and neighbours share almost the same
        // factor, so a clamped vertex does not lag its neighbours into a notch.
        let k = 6
        for range in body.loopRanges where range.count > 0 {
            let n = range.count
            func at(_ a: [Double], _ j: Int) -> Double { a[range.start + ((j % n) + n) % n] }
            var eroded = [Double](repeating: 1, count: n)
            for j in 0..<n { var m = 1.0; for o in -k...k { m = Swift.min(m, at(raw, j + o)) }; eroded[j] = m }
            for j in 0..<n {
                var sum = 0.0
                for o in -k...k { sum += eroded[((j + o) % n + n) % n] }
                let keep = sum / Double(2 * k + 1) - 1
                let i = range.start + j
                if keep < 0 { body.holdWallContact(vertex: i, by: (positions[i] - start[i]) * keep) }
            }
        }
    }
    /// `retreatLayerEntryBound`: a front/behind layer other than the last frame-end layer (re)arms the entry window for
    /// `retreatSpeedLimitSeconds`; the normal layer ends it (normal-layer entries keep `normalLayerEntryRemaining`).
    private func noteRetreatLayerEntry(_ b: BalloonInstance) {
        if b.layer == .normal { b.layerEntryBoundRemaining = 0 }
        else if b.layer != b.lastFrameEndLayer { b.layerEntryBoundRemaining = PhysicsWorld.retreatSpeedLimitSeconds }
    }
    /// `retreatLayerEntryBound` 2: the carry `d` (rigid velocity x substep) shortened along each static display wall the
    /// substep-start outline would cross if translated by it, so the carried start stays inside those walls (a vertex
    /// held on the segment from it toward a solved position inside them stays inside them). Unit wall normals.
    private func layerEntryCarryInsideWalls(_ b: BalloonInstance, _ d: Vector2) -> Vector2 {
        let start = b.body.selfCCDStartPositions
        guard !start.isEmpty, d.x.isFinite, d.y.isFinite else { return .zero }
        var carry = d
        for wall in wallsFor(b) where wall.velocity.lengthSquared == 0 {
            var room = Double.infinity
            for p in start { room = Swift.min(room, p.dot(wall.normal) - wall.offset) }
            room = Swift.max(room, 0)
            let along = carry.dot(wall.normal)
            if along < -room { carry = carry - wall.normal * (along + room) }
        }
        return carry
    }
    /// With `closingWallPinch` on, two more windows count (0 off, the default; probe knob `wpescape`). Thread AW,
    /// 2026-12-06 (R15).
    ///
    /// A window that reached the body in its current sample counts as touching it, as a window that touched it in the
    /// last accepted frame does: a window that jumps from clear of the body deep into it in one sample has no contact
    /// yet, and the substeps of that very frame carry and squash the body (wsweep edge, Rabbit-Cookie lying on the
    /// floor, 0.4 m in one sample from 2 cm beside it toward the right display edge: area 0.622 in that frame).
    ///
    /// A window that presses only part of the body across the motion (a half-height window) no longer always lets the
    /// body bulge past its end: the body has to move `e` across the motion to clear the nearer open end of the window
    /// (an end with less than the body's rest width between it and the display wall beyond is closed), and at the
    /// user's single-frame displacement limit (`settings.maxFrameDisplacement`, decision 181) that takes `e / limit`
    /// frames. When the same closing motion leaves a corridor narrower than the allowed squeeze within those frames,
    /// the body can only clear the end by being thrown: it retreats now, as a body the face spans does. Without this the
    /// half-height windows of the wsweep edge set at 0.4-2.5 m/frame left the body in the normal layer, carried at the
    /// window's speed and thrown over the window's top at 55-206 mm/frame once it stood flush with the edge.
    /// Same rule for every family; no force, no move.
    public static var closingWallPinchEscape = 0
    private func closingWallPinch(_ b: BalloonInstance) -> (blockers: Set<Int>, atTop: Bool)? {
        let threshold = settings.squeezeThreshold
        guard threshold.isFinite else { return nil }
        let touched = Set(b.frameContacts.compactMap(\.windowID))
        let escape = PhysicsWorld.closingWallPinchEscape != 0
        var displayWalls: [HalfPlaneWall]?
        let box = b.body.solverBoundingBox
        let center = box.center
        let sides = [Vector2(x: 1, y: 0), Vector2(x: -1, y: 0), Vector2(x: 0, y: 1), Vector2(x: 0, y: -1)]
        for w in lastObstacles.windows where w.layer == .normal {
            let touchedWindow = touched.contains(w.id)
            guard let previous = w.previousFrame, previous != w.frame,
                  touchedWindow || w.frame.intersects(box) else { continue }
            let walls = displayWalls ?? wallsFor(b)
            displayWalls = walls
            // A point on the wall opposite d has p.d = -offset.
            func wallAlong(_ d: Vector2) -> Double? { walls.first(where: { $0.normal == d * -1 }).map { -$0.offset } }
            for n in sides {
                // The window's leading and trailing faces along n (now and at the previous sample).
                func face(_ r: BoardRect) -> Double { n.x > 0 ? r.maxX : n.x < 0 ? -r.minX : n.y > 0 ? r.maxY : -r.minY }
                func trailing(_ r: BoardRect) -> Double { n.x > 0 ? r.minX : n.x < 0 ? -r.maxX : n.y > 0 ? r.minY : -r.maxY }
                let now = face(w.frame), before = face(previous)
                // Closing toward that wall, the body ahead of the face it touched, and the window not yet past the body's
                // centre (a thin window that jumped over it in one sample leaves it behind).
                guard now > before, center.dot(n) >= before, center.dot(n) > trailing(w.frame),
                      let wall = walls.first(where: { $0.normal == n * -1 }) else {
                    if PhysicsWorld.diagnosticRetreatCountsEnabled, now > before {
                        PhysicsWorld.diagnosticRetreatCounts[String(format: "wp-ahead c %.3f face %.3f trail %.3f walls %d", center.dot(n), before, trailing(w.frame), walls.count), default: 0] += 1
                    }
                    continue
                }
                // Points p on the wall have p.normal = offset, so p.n = -offset.
                let wallAt = -wall.offset
                // The face presses the middle half of the body's current extent across the motion, so the body cannot
                // roll off the window's end (the squeeze itself spreads it a little past a window just taller than it).
                let (lo, hi) = n.x != 0 ? (w.frame.minY, w.frame.maxY) : (w.frame.minX, w.frame.maxX)
                let (bodyLo, bodyHi) = n.x != 0 ? (box.minY, box.maxY) : (box.minX, box.maxX)
                let quarter = (bodyHi - bodyLo) / 4
                let spansBody = bodyLo + quarter >= lo && bodyHi - quarter <= hi
                let currentGap = wallAt - now
                let squeezeLimit = (1 - threshold) * b.body.goalWidth(along: n)
                let canAnticipate = escape || (touchedWindow && spansBody)
                if !canAnticipate && currentGap >= squeezeLimit { continue }

                var step = PhysicsWorld.closingWallPinch == 2 ? now - before : 0
                if !spansBody {
                    let across = n.x != 0 ? Vector2(x: 0, y: 1) : Vector2(x: 1, y: 0)
                    let rest = b.body.goalWidth(along: across)
                    var clear = Double.infinity
                    if wallAlong(across).map({ $0 - hi >= rest }) ?? true { clear = hi - bodyLo }
                    if wallAlong(across * -1).map({ -$0 <= lo - rest }) ?? true {
                        clear = Swift.min(clear, bodyHi - lo)
                    }
                    if escape {
                        guard clear.isFinite, clear > 0 else { continue }
                        let frames = clear / Swift.max(settings.maxFrameDisplacement, 1e-6)
                        step = Swift.max(step, (now - before) * frames)
                    } else {
                        guard clear > settings.maxFrameDisplacement else { continue }
                    }
                }
                let gap = canAnticipate ? currentGap - step : currentGap
                if PhysicsWorld.diagnosticRetreatCountsEnabled {
                    PhysicsWorld.diagnosticRetreatCounts[String(format: "wp-gap %.3f limit %.3f", gap, squeezeLimit), default: 0] += 1
                }
                guard gap < squeezeLimit else { continue }
                if !canAnticipate {
                    let obstacle = w.sdf
                    guard b.body.solverPositions.contains(where: { obstacle.evaluate($0).distance < 0 }) else { continue }
                }
                return ([w.id], false)
            }
        }
        if PhysicsWorld.diagnosticRetreatCountsEnabled && touched.isEmpty && !escape {
            PhysicsWorld.diagnosticRetreatCounts["wp-nocontact", default: 0] += 1
        }
        return nil
    }

    /// A rounded top can still block descent where the flat top no longer
    /// spans the outline. Check the swept outline against the shoulder where
    /// the curve reaches the vertical side, using the existing contact residual.
    private func risingRimSupportsOutline(_ b: BalloonInstance, window: WindowObstacle) -> Bool {
        guard let outer = b.body.loopRanges.first else { return false }
        let points = b.body.solverPositions
        let top = window.frame.maxY
        var left = Double.infinity, right = -Double.infinity
        for i in outer.start..<(outer.start + outer.count) where points[i].y < top {
            left = min(left, points[i].x)
            right = max(right, points[i].x)
        }
        guard left <= right else { return false }
        let rim = window.sdf
        let shoulder = top - rim.cornerRadius
        return rim.evaluate(Vector2(x: left, y: shoulder)).distance <= terminalContactResidualSlop
            && rim.evaluate(Vector2(x: right, y: shoulder)).distance <= terminalContactResidualSlop
    }

    /// At the support height, neighboring windows can close the same gap as a single wide window.
    private func topSupportBlockers(startingAt contact: WindowObstacle, in display: BoardRect,
                                    escapeWidth: Double) -> Set<Int>? {
        func closesEscape(left: Double, right: Double) -> Bool {
            left - display.minX < escapeWidth && display.maxX - right < escapeWidth
        }
        if closesEscape(left: contact.frame.minX, right: contact.frame.maxX) { return [contact.id] }

        let height = contact.frame.maxY
        let spans = lastObstacles.windows.compactMap { window -> (left: Double, right: Double, id: Int)? in
            let frame = window.frame
            let tolerance = 4 * max(frame.maxY.ulp, height.ulp)
            guard window.layer == .normal, frame.minY <= height,
                  frame.maxY >= height - tolerance else { return nil }
            // The inset keeps the span within the window even at its rounded top or bottom.
            let radius = max(0, min(window.cornerRadius, frame.width / 2, frame.height / 2))
            let left = max(display.minX, frame.minX + radius)
            let right = min(display.maxX, frame.maxX - radius)
            return left < right ? (left, right, window.id) : nil
        }.sorted { $0.left < $1.left }

        var left = 0.0, right = -Double.infinity
        var blockers: Set<Int> = []
        for span in spans {
            if span.left > right {
                if blockers.contains(contact.id) { break }
                left = span.left
                right = span.right
                blockers.removeAll(keepingCapacity: true)
            } else {
                right = max(right, span.right)
            }
            blockers.insert(span.id)
        }
        guard blockers.contains(contact.id), closesEscape(left: left, right: right) else { return nil }
        return blockers
    }

    private func isContactWindowRetreat(_ b: BalloonInstance) -> Bool {
        // Old saves without the entry reason retain their previous return policy.
        let closedCorridor = b.retreat.enteredClosedWindowCorridor ?? (b.retreat.blockerIDs.count == 2)
        return b.retreat.isRetreated && (closedCorridor || b.retreat.topWindowRelease != nil) &&
            !b.retreat.isCrowded && !b.retreat.isCovered && !b.retreat.isCrushed &&
            !b.retreat.isManualOnce && !b.retreat.isSpawnedBehind &&
            newWindowRetreatTicks[b.id] != b.retreatEnteredTick
    }

    /// Bound a window-driven layer transition only while a live obstacle can still reach the accepted membrane.
    private func retreatWindowStillReaches(_ b: BalloonInstance) -> Bool {
        let slop = terminalContactResidualSlop
        let zone = b.body.solverBoundingBox.expanded(by: slop)
        let blockers = b.retreat.blockerIDs
        return lastObstacles.windows.contains { w in
            guard (w.layer == .normal || w.layer == b.layer || w.blocksAllBalloonLayers),
                  (blockers.isEmpty || blockers.contains(w.id)), w.frame.intersects(zone) else { return false }
            let obstacle = w.sdf
            return b.body.solverPositions.contains { obstacle.evaluate($0).distance <= slop }
        }
    }

    private func windowSqueezeReturnBlocked(_ b: BalloonInstance) -> Bool {
        let box = restReleaseBox(b)
        return lastObstacles.windows.contains { window in
            guard window.layer == .normal, window.frame.intersects(box) else { return false }
            let obstacle = window.sdf
            guard obstacle.cornerRadius > 0 else { return true }
            // The rest box can enter an empty rounded corner without any contact.
            let center = window.frame.center
            let closest = Vector2(x: center.x.clamped(to: box.minX...box.maxX),
                                  y: center.y.clamped(to: box.minY...box.maxY))
            return obstacle.evaluate(closest).distance < 0
        }
    }

    /// 前置窗口退避送走的球此刻不放回：
    /// 一、普通层窗口仍接触同一外扩安全区，即使采样速度为零。退避层不与窗口碰撞；这时放回，
    /// 窗口内侧的顶点会被采样间扫掠搬到窗口前沿（dragcorner 第878帧包围盒由0.27 m宽变0.75 m，随后单帧跳0.20 m）。
    /// 二、过了最短停留之后，它的轮廓与普通层的球相交或落在其内。退避层与普通层的球不碰撞，
    /// 它被送走后，被它压扁的邻球会胀回原位；这时放回，下一帧就是球与球的端点穿透，世界拒收（A4 的出现场景）。
    /// 两条都不成立时才轮到`observeRetreated`那条挤压归还判据，判据本身不变。
    private func newWindowReleaseHeld(_ b: BalloonInstance) -> Bool {
        // Use the same safety zone as pre-contact moving-window entry. Testing
        // only the raw bounds released a ball one frame before re-entry.
        let box = b.body.solverBoundingBox.expanded(by: RetreatStateMachine.safetyMargin)
        if lastObstacles.windows.contains(where: { w in w.layer == .normal && w.frame.intersects(box) }) { return true }
        return b.retreat.retreatedDuration >= RetreatStateMachine.minRetreatDwellSeconds && releaseBlockedByNormalPeer(b)
    }

    /// 这只气球与这个窗口此刻的接触修正倍率：这一对**刚成为一对**时接近0，`newWindowRampSeconds`之后为1。
    ///
    /// 起点取「窗口首次出现」与「气球出生」的**较晚者**（交接段第十一节）。
    /// 原来只看窗口：`previousFrame != nil` 就直接全额，于是需求方那条复现——窗口早就在、
    /// 新的是气球——接触在第0帧全额施加，正是出生交错的入口（交接段第十节怀疑2：
    /// 人为让斜坡生效后首交错帧 0→2或3、峰交错 9→5）。这是**缓解不是根治**，
    /// 与两段式出生点配合才有意义。已经在场的球不受影响（`simTime - bornAt`早就越过斜坡）。
    private func windowContactRamp(_ w: WindowObstacle, for b: BalloonInstance) -> Double {
        windowContactRamp(w, for: b, firstSeen: windowFirstSeen)
    }
    /// 同上，窗口首次出现时刻取`firstSeen`（硬门上下文用本次采样之后的表，不写回）。
    private func windowContactRamp(_ w: WindowObstacle, for b: BalloonInstance, firstSeen: [Int: Double]) -> Double {
        let entry = normalEntryContactRamp(b)
        let ramp = PhysicsWorld.newWindowRampSeconds
        guard ramp > 0 else { return entry }
        // The tracker adds a previous frame before a static ordinary window's
        // entry ramp finishes. An actual move or resize uses the existing response.
        let staticOrdinaryWindow = !w.blocksAllBalloonLayers && w.previousFrame == w.frame && w.velocity == .zero
        var start = b.bornAt
        if let first = firstSeen[w.id], w.previousFrame == nil || staticOrdinaryWindow {
            start = Swift.max(start, first)
        }
        return Swift.min(entry, Swift.max(0, (simTime - start) / ramp))
    }

    /// 刚回到普通层的球与每个普通层窗口也是「刚成为一对」：回去那一刻窗口碰撞由关到开，
    /// 返回门限允许窗口仍盖住安全区一部分（压扁、出生在后层、仅移动一次为0.25，挤压为0.30），
    /// 切进轮廓的那一截原来在下一帧整份推平。P1 离屏回放（`interaction-audit-20261129/p1/w2-return-ramp`）：
    /// 单扇窗在重叠比0.249时放回，Heart 单帧推出42 mm、相邻 Donut 被撞开362 pt；渐进后为17 mm、190 pt。
    /// 这里沿用「刚进普通层的0.35秒」（`normalLayerEntryRemaining`，`recordFrameEndLayer`登记）
    /// 把接触修正渐进加满，与新窗口、新出生的球同一条斜坡；返回判据和门限不变。
    private func normalEntryContactRamp(_ b: BalloonInstance) -> Double {
        guard b.normalLayerEntryRemaining > 0 else { return 1 }
        // 每帧推出「剩余切入量 ÷ 剩余帧数」：切进窗口的那截在这 0.35 秒里匀速推平，不在前几帧推完。
        // 倍率逐子步施加，换算成每子步的份额后，一帧合起来正好是这一帧该推的份额。
        // 只按线性斜坡（1 - 剩余/0.35）逐子步施加时，4 个子步复合，前几帧就推掉大半：
        // 回执 `p1/r1/` 的单窗、叠窗返回为 8.8、9.3 点每帧，峰在返回后第 2 到 4 帧。
        let frame = contactRampFrame
        // 零时长的一步（只执行命令）不推进剩余时间，沿用按剩余时间的线性斜坡。
        guard frame.dt > 0 else {
            return Swift.max(0, 1 - b.normalLayerEntryRemaining / PhysicsWorld.retreatSpeedLimitSeconds)
        }
        let share = frame.dt / (b.normalLayerEntryRemaining + frame.dt)
        return 1 - Foundation.pow(1 - share, 1 / Double(Swift.max(frame.substeps, 1)))
    }
    /// 本帧的帧长与子步数，`normalEntryContactRamp`据此把每帧份额换成每子步份额。
    private var contactRampFrame: (dt: Double, substeps: Int) = (0, 1)

    /// Return extrusion (option, off by default; R15 「退避恢复不把球突然弹开」, Decision 169 「挤出来而不是弹出去」):
    /// while a balloon is in its normal-layer entry (`normalLayerEntryRemaining`), the window projection on it (scaled
    /// by `normalEntryContactRamp` as before)
    ///  - moves no vertex further than `settings.retreatMaxSpeed` x substep past where it started the substep (the
    ///    user's vertex speed bound for window events, the bound the return speed limit uses), and the entry lasts
    ///    while that bound still held a correction back (`recordFrameEndLayer`; carried into the next `beginFrame` as
    ///    `returnExtrusionHeldBack`, so a longer next frame does not end it), not only the fixed 0.35 s;
    ///  - pushes a vertex inside a window region to the nearest region side with display room, never to the side
    ///    opposite the body's exit (`returnExtrusionSides`), instead of to the nearest side.
    ///
    /// The time ramp paces a fraction of the cut per frame, which removes the cut when the body follows each partial
    /// push (a window over one side: the body slides out, and the bound never binds). When the material holds the body
    /// against the push (windows on two sides, or a window around it), the cut stays, and per substep the fraction
    /// steps from 0.159 to 1 on the frame the 0.35 s end: that frame applies the whole remaining cut (rpop map: every
    /// pop at +21 frames; two windows left a 0.25 cut, 46 mm in one frame, area 0.961; a covering window 181 mm, area
    /// 0.541). The bound alone spreads that remainder over the following frames (two windows: 23.8 -> 5.2 mm/frame²),
    /// but nearest sides pull a deep cover apart: a Bunny on the floor under a window reaching below it had its bottom
    /// pushed into the floor and its flanks pushed opposite ways, stretched and folded (128.8 -> 44.6 mm/frame², area
    /// 0.949). Rejected: one exit side for every vertex (Bunny 11.7, but two windows squeezed the body into the gap,
    /// area 0.888, 22.0); every side with room (Bunny torn three ways, held at area 0.76). With the sides kept apart
    /// from the exit's opposite: Bunny 11.4 (area 0.996), the start of its slide at the bound; two windows 5.2.
    /// On by default since the user's 2026-12-06 decision ("Yes, turn it on"); off before, which gives the ramp-only
    /// return described above.
    public static var retreatReturnExtrusion = true
    /// Balloons whose extrusion bound held a window correction back in this frame attempt (cleared in `beginFrame`).
    private var returnExtrusionCapped: Set<BalloonID> = []
    /// Tests: one balloon's normal-layer entry (`normalLayerEntryRemaining`, s) and whether the extrusion bound held a
    /// correction back in its last stepped frame (`returnExtrusionHeldBack`); nil for an unknown balloon.
    func returnExtrusionEntry(of id: BalloonID) -> (remaining: Double, heldBack: Bool)? {
        guard let b = instance(id) else { return nil }
        return (remaining: b.normalLayerEntryRemaining, heldBack: b.returnExtrusionHeldBack)
    }
    /// Tests: puts one balloon in the entry state a frame leaves behind (no effect on an unknown balloon).
    func setReturnExtrusionEntryForTesting(_ id: BalloonID, remaining: Double, heldBack: Bool) {
        guard let b = instance(id) else { return }
        b.normalLayerEntryRemaining = remaining
        b.returnExtrusionHeldBack = heldBack
    }
    /// Per balloon in its entry, per window id: the region sides its vertices may be pushed past
    /// (`returnExtrusionSides`), taken on the first projection of the frame attempt (cleared in `beginFrame`).
    private var returnExtrusionExits: [BalloonID: [Int: [(normal: Vector2, offset: Double)]]] = [:]

    /// Per normal-layer window region the body is inside (`numericalMergedWindowRegions`), for each member window: the
    /// region sides with display room (`prepareCoveredWindowRecovery`'s room) except the side opposite the body's exit,
    /// the side with room its inside vertices reach with the shortest travel over its free width along it (the exit
    /// `retreatReturnCut` measures). No entry for a region without a side with room: its vertices keep the nearest side.
    private func returnExtrusionSides(for b: BalloonInstance) -> [Int: [(normal: Vector2, offset: Double)]] {
        if let cached = returnExtrusionExits[b.id] { return cached }
        let points = b.body.solverPositions
        let walls = wallsFor(b)
        let normals = [Vector2(x: -1, y: 0), Vector2(x: 1, y: 0), Vector2(x: 0, y: -1), Vector2(x: 0, y: 1)]
        var widths: [Double?] = [nil, nil, nil, nil]
        var exits: [Int: [(normal: Vector2, offset: Double)]] = [:]
        for region in numericalMergedWindowRegions where region.frame.intersects(b.body.solverBoundingBox) {
            let inside = points.filter { p in
                region.memberFrames.contains { p.x > $0.minX && p.x < $0.maxX && p.y > $0.minY && p.y < $0.maxY }
            }
            guard !inside.isEmpty else { continue }
            let f = region.frame
            let offsets = [-f.minX, f.maxX, -f.minY, f.maxY]
            var best = Double.infinity, chosen: Int?, open: [(normal: Vector2, offset: Double)] = []
            for side in 0..<4 {
                let n = normals[side]
                let room = walls.filter { $0.normal == n * -1 }.map { -$0.offset - offsets[side] }.min() ?? .infinity
                guard room > 0 else { continue }
                open.append((n, offsets[side]))
                if widths[side] == nil { widths[side] = b.body.goalWidth(along: n) }
                let travel = inside.reduce(0.0) { Swift.max($0, offsets[side] - $1.dot(n)) } / Swift.max(widths[side]!, 1e-9)
                if travel < best { best = travel; chosen = side }
            }
            guard let side = chosen else { continue }
            let sides = open.filter { $0.normal != normals[side] * -1 }
            for id in region.memberIDs { exits[id] = sides }
        }
        returnExtrusionExits[b.id] = exits
        return exits
    }

    /// External coverage starts from an accepted material shape. Select its
    /// dominant static cover's free exit without deforming that shape. Other
    /// windows remain constraints of the same late solve, not pointwise writers.
    // Reuse the existing user transport budget before shared contact, never by
    // rolling a resolved pose back into an obstacle afterward. Only the automatic
    // recovery component is bounded; material and deliberate input stay live.
    private func numericalWindowRecoveryBudget(for b:BalloonInstance)->Double {
        if numericalWindowRecoveryNoExit.contains(b.id) {return 0}
        var cap=settings.maxContactTransportPerFrame
        if !cap.isFinite || cap<=0 {cap=Double.infinity}
        if isInFrameDisplacementClampScope(b) {
            let frameCap=settings.maxFrameDisplacement
            if frameCap.isFinite && frameCap>0 {cap=min(cap,frameCap)}
        }
        guard cap.isFinite,let origin=numericalWindowRecoveryOrigins[b.id],!origin.isEmpty else {return cap}
        let center=origin.reduce(Vector2.zero,+)*(1.0/Double(origin.count))
        return max(0,cap-(center-b.frameStartCentroid).length)
    }

    private func prepareCoveredWindowRecovery(on b:BalloonInstance,walls:[HalfPlaneWall]) {
        guard let origin=numericalWindowRecoveryOrigins[b.id],!origin.isEmpty,
              !SoftBalloon.contactLambdaFalloff else {return}
        let windows=frameWindows.filter { w,_,movement in
            w.layer==b.layer && movement.lengthSquared==0 && w.velocity.lengthSquared==0 &&
                windowContactRamp(w,for:b)>=1
        }
        var deepest=terminalContactResidualSlop,seed:Int?
        for i in windows.indices {
            let (w,sdf,_)=windows[i]
            let depth=origin.reduce(0.0) { value,point in
                if point.x<w.frame.minX || point.x>w.frame.maxX ||
                   point.y<w.frame.minY || point.y>w.frame.maxY {return value}
                return max(value,-sdf.evaluate(point).distance)
            }
            if depth>deepest {deepest=depth;seed=i}
        }
        guard let seed else {return}
        // Reuse the same connected-region simplification as retreat, restricted
        // here to static fully-ramped members handled by this contact solve.
        guard let region=makeNumericalMergedWindowRegions(windows.map{$0.0}).first(where:{
            $0.memberIDs.contains(windows[seed].0.id)
        }) else {return}
        let minX=region.frame.minX,maxX=region.frame.maxX
        let minY=region.frame.minY,maxY=region.frame.maxY
        let normals=[Vector2(x:-1,y:0),Vector2(x:1,y:0),Vector2(x:0,y:-1),Vector2(x:0,y:1)]
        let offsets=[-minX,maxX,-minY,maxY]
        let masses=b.body.solverMasses
        var selected:Int?,bestFit = -Double.infinity,bestCost=Double.infinity
        for side in 0..<4 {
            let n=normals[side],offset=offsets[side]
            let room=walls.filter{$0.normal == n * -1}.map{-($0.offset)-offset}.min() ?? Double.infinity
            guard room>0 else {continue}
            let projected=origin.map{$0.dot(n)}
            let span=(projected.max() ?? 0)-(projected.min() ?? 0)
            // Prefer an exit that fits the material span; among equally fitting
            // exits retain the existing least-displacement cost. No packing search.
            let fit=span>0 ? min(1,room/span):1
            let cost=origin.indices.reduce(0.0) { sum,i in
                let gap=max(0,offset-projected[i])
                return sum+(masses.indices.contains(i) ? masses[i]:1)*gap*gap
            }
            if fit>bestFit || (fit==bestFit && cost<bestCost) {
                selected=side;bestFit=fit;bestCost=cost
            }
        }
        // If the whole region touches every display side, preserve the intact
        // accepted pose until the existing retreat paths take it. Do not
        // fall back to destructive pointwise projection or an offscreen target.
        if selected==nil {numericalWindowRecoveryNoExit.insert(b.id)}
        let side=selected ?? 0
        let ids=region.memberIDs
        numericalWindowRecoveryRegions[b.id]=ids
        numericalWindowRecoverySides[b.id]=Dictionary(uniqueKeysWithValues:ids.map{($0,(normal:normals[side],offset:offsets[side]))})
        if !b.frameContacts.contains(where:{$0.windowID==windows[seed].0.id}) {
            b.frameContacts.append(WindowContactObservation(normal:normals[side],windowID:windows[seed].0.id))
        }
    }

    private func projectWindows(on b: BalloonInstance, dt: Double, normalOnly:Bool=false,
                                skipJointStatic:Bool=false,
                                recordWindowSupport:((Int,ContactSolver.LateWindowSupport)->Void)?=nil) {
        let body = b.body
        let mu = normalOnly ? 0:settings.windowFriction
        let departed = departedWindows.isEmpty ? [] : departedWindows[b.id] ?? []
        let windowsHere = departed.isEmpty ? frameWindows
            : frameWindows + departed.map { (obstacle: $0.current, sdf: $0.current.sdf, movement: $0.movement) }
        // `retreatReturnExtrusion`: while the entry lasts, no window correction faster than the speed bound.
        let extrusionCap = PhysicsWorld.retreatReturnExtrusion && b.normalLayerEntryRemaining > 0 && b.layer == .normal
            ? Swift.max(settings.retreatMaxSpeed, 1e-3) * dt : 0
        let exits = extrusionCap > 0 ? returnExtrusionSides(for: b) : [:]
        for (w, sdf, movement) in windowsHere where w.layer == b.layer {
            let ramp = windowContactRamp(w, for: b)
            let exit = exits[w.id]
            // A vertex may leave the window no further than the speed bound past where it started this substep; one
            // that entered during the substep is stopped at the face as always. Relative to the substep start, so the
            // late normal passes of the same substep add nothing beyond the bound.
            func bounded(_ penetration: Double, _ i: Int, _ p: Vector2, _ n: Vector2) -> Double {
                guard extrusionCap > 0, penetration < 0 else { return penetration }
                let start = body.selfCCDStartPositions
                guard i < start.count else { return penetration }
                let move = Swift.min(-penetration, Swift.max(0, start[i].dot(n) + extrusionCap - p.dot(n)))
                if move < -penetration { returnExtrusionCapped.insert(b.id) }
                return -move
            }
            // A covered material domain is prepared intact. Its rigid recovery
            // target and ALL static windows meet in late contact, rather than
            // flattening its rings separately before selected-area evaluation.
            if numericalWindowRecoverySides[b.id]?.isEmpty == false,
               ramp>=1,!SoftBalloon.contactLambdaFalloff,
               movement.lengthSquared==0,w.velocity.lengthSquared==0 {continue}
            // These position rows already participated in the joint material
            // solve. A second pointwise projection would destroy its hole and
            // inter-body relations. Moving/ramped windows keep the old path.
            if skipJointStatic && ramp>=1 && !SoftBalloon.contactLambdaFalloff &&
                movement.lengthSquared==0 && w.velocity.lengthSquared==0 {continue}
            var touchedNormal: Vector2? = nil
            var flatContactNormals:[Vector2]=[]
            var flatFrictionOrigins: [Int: (point: Vector2, normal: Vector2)] = [:]
            var flatFaceContacts: [(vertex: Int, normal: Vector2)] = []
            let trackFrictionOrder = !normalOnly && mu > 0 && ramp >= 1 &&
                movement == .zero && w.velocity == .zero && !SoftBalloon.contactLambdaFalloff
            let sweepMovement: Vector2
            if !normalOnly && firstSubstepOfFrame, movement != .zero, let previous = w.previousFrame {
                sweepMovement = windowSweepTranslation(from: previous, to: w.frame, centerMovement: movement)
            } else {
                sweepMovement = .zero
            }
            let sweepLength = sweepMovement.length
            let sweep = sweepLength > 0.01
            let dir = sweep ? sweepMovement * (1.0 / sweepLength) : .zero
            let limitSweepToTravel = sweep && !w.blocksAllBalloonLayers && w.previousFrame.map {
                $0.width == w.frame.width && $0.height == w.frame.height
            } == true
            // If an ordinary translation did not take the swept path, still
            // evaluate the actual relative entry on the advancing flat face.
            let translatedFlatEntry = !normalOnly && !sweep && !w.blocksAllBalloonLayers &&
                movement != .zero && w.previousFrame.map {
                    $0.width == w.frame.width && $0.height == w.frame.height
                } == true
            let staticFlatEntry = movement == .zero && w.velocity == .zero && w.previousFrame == w.frame
            let throatBefore = SoftBalloon.throatMovesWholeAtWindow ? body.throatWindowSnapshot() : []
            var sweepCarried = false
            var sweepAdvance = 0.0, sweepLo = Double.infinity, sweepHi = -Double.infinity
            if sweep {
                for q in body.solverPositions { let s = q.dot(dir); sweepLo = min(sweepLo, s); sweepHi = max(sweepHi, s) }
            }
            if sweep, let prev = w.previousFrame,
               PhysicsWorld.windowSweepCarry == 2 || (PhysicsWorld.windowSweepCarry == 1 && windowSweepCarryRetry) {
                switch carryWindowSweep(on: b, window: w, sdf: sdf, previous: prev, sweepMovement: sweepMovement,
                                        limitToTravel: limitSweepToTravel, dt: dt) {
                case .failed: return
                case .carried: sweepCarried = true; touchedNormal = dir
                case .notNeeded: break
                }
            }
            for i in 0..<body.vertexCount {
                var p = body.solverPositions[i]
                if sweep, !sweepCarried, let prev = w.previousFrame {
                    // Sweep only the translation shared by opposite edges. The
                    // current SDF below handles the actual resized outline.
                    if segmentIntersectsRoundedWindow(from: p, to: p - sweepMovement, window: w, previous: prev),
                       let boxExit = rayExit(from: p, dir: dir, rect: w.frame) {
                        // At a swept rounded corner the enclosing box can extend past
                        // the original travel. Keep the contact along the same ray.
                        let roundedOvershoot = limitSweepToTravel && boxExit > sweepLength
                        if let exit = roundedOvershoot ? roundedWindowRayExit(from: p, dir: dir, outline: sdf) : boxExit {
                            let clearance = exit + 1e-4
                            let target = p + dir * (limitSweepToTravel ? min(clearance, sweepLength) : clearance)
                            var v = body.solverVelocities[i]
                            let vn = v.dot(dir)
                            let wn = w.velocity.dot(dir)
                            if wn > vn { v += dir * (wn - vn) }
                            body.teleport(vertex: i, to: target, velocity: v, dt: dt); guard body.provenanceFailureReason == nil else { return }
                            sweepAdvance = max(sweepAdvance, (target - p).dot(dir))
                            noteWindowSweepHit(b, advance: sweepAdvance, depth: sweepHi - sweepLo)
                            p = target
                            touchedNormal = dir
                            b.contactNormals[i] = ContactNormalSnapshot(vertex: i, normal: SIMD2(Float(dir.x), Float(dir.y)), windowID: w.id)
                            continue
                        }
                    }
                }
                var (d, n) = sdf.evaluate(p)
                // Nearest side is not necessarily the side this point
                // crossed into the window from during prediction.
                if d < 0, !normalOnly, ramp >= 1, !SoftBalloon.contactLambdaFalloff,
                   staticFlatEntry || translatedFlatEntry,
                   let face = ContactSolver.LateWindowSupport(surface: sdf, normal: -n),
                   staticFlatEntry || movement.dot(face.normal) > 0 {
                    let start = body.selfCCDStartPositions[i]
                    let originRect = sweepMovement == .zero ? w.frame : (w.previousFrame ?? w.frame)
                    // Evaluate the original support plane directly instead of
                    // rebuilding its normal offset from center translation.
                    let originOffset = face.normal.x != 0
                        ? (face.normal.x < 0 ? originRect.minX : originRect.maxX) * face.normal.x
                        : (face.normal.y < 0 ? originRect.minY : originRect.maxY) * face.normal.y
                    let startGap = start.dot(face.normal) - originOffset
                    let endGap = p.dot(face.normal) - face.offset
                    let followsPriorContact: Bool
                    if let contact = b.contactNormals[i] {
                        followsPriorContact = contact.windowID == w.id &&
                            contact.normal.x == Float(face.normal.x) && contact.normal.y == Float(face.normal.y)
                    } else {
                        // Frame start clears contact observations. The unshifted
                        // CCD pose can itself prove this point still starts on
                        // the exact plane; do not reuse a reportedly old face.
                        followsPriorContact = startGap == 0
                    }
                    if followsPriorContact, startGap >= 0, endGap < 0 {
                        let relativeStart = start + sweepMovement
                        let crossing = relativeStart + (p - relativeStart) * (startGap / (startGap - endGap))
                        let tangent = face.normal.x == 0 ? crossing.x : crossing.y
                        if tangent > face.tangentMin && tangent < face.tangentMax {
                            d = endGap
                            n = face.normal
                        }
                    }
                }
                // `retreatReturnExtrusion`: the nearest of the region's allowed sides (the target clears every member).
                if d < 0, let exit, let side = exit.min(by: { $0.offset - p.dot($0.normal) < $1.offset - p.dot($1.normal) }),
                   p.dot(side.normal) < side.offset {
                    d = p.dot(side.normal) - side.offset
                    n = side.normal
                }
                if d < 0 {
                    if touchedNormal == nil { touchedNormal = n }
                    b.contactNormals[i] = ContactNormalSnapshot(vertex: i, normal: SIMD2(Float(n.x), Float(n.y)), windowID: w.id)
                    if exit == nil, !ContactSolver.materialRunResponseEnabled,
                       let merged = mergedWindowRegion(containing: w.id), merged.memberIDs.count > 1 {
                        let target = p - n * (d * ramp)
                        var entersOverlappingWindow = false
                        for (w2, sdf2, _) in frameWindows where w2.layer == b.layer && w2.id != w.id && windowContactRamp(w2, for: b) > 0 {
                            let d2Before = sdf2.evaluate(p).distance
                            let d2After = sdf2.evaluate(target).distance
                            if d2After < min(-1e-5, d2Before) {
                                entersOverlappingWindow = true
                                break
                            }
                        }
                        if entersOverlappingWindow {
                            let m = merged.frame
                            if p.x >= m.minX && p.x <= m.maxX && p.y >= m.minY && p.y <= m.maxY {
                                let candidates: [(Double, Vector2)] = [
                                    (-(p.x - m.minX), Vector2(x: -1, y: 0)),
                                    (-(m.maxX - p.x), Vector2(x: 1, y: 0)),
                                    (-(p.y - m.minY), Vector2(x: 0, y: -1)),
                                    (-(m.maxY - p.y), Vector2(x: 0, y: 1)),
                                ]
                                if let shallowest = candidates.max(by: { $0.0 < $1.0 }), abs(shallowest.0) < abs(d) {
                                    let mergedPenetration = bounded(shallowest.0 * ramp, i, p, shallowest.1)
                                    let mergedTarget = p - shallowest.1 * mergedPenetration
                                    let clean = !frameWindows.contains { w2, sdf2, _ in
                                        w2.layer == b.layer && windowContactRamp(w2, for: b) > 0 && sdf2.evaluate(mergedTarget).distance < -1e-5
                                    }
                                    if clean {
                                        if normalOnly {
                                            body.resolveContactPositionOnly(vertex: i, penetration: mergedPenetration, normal: shallowest.1,
                                                fromWindow: true, hardContactOffset: nil, obstacleVelocity: w.velocity,
                                                friction: settings.windowFriction, dt: dt)
                                        } else {
                                            body.resolveContact(vertex: i, penetration: mergedPenetration, normal: shallowest.1, bodyVelocity: w.velocity,
                                                friction: mu, dt: dt, fromWindow: true, hardContactOffset: nil)
                                        }
                                        guard body.provenanceFailureReason == nil else { return }
                                    }
                                }
                            }
                            continue
                        }
                    }
                    let penetration = bounded(d * ramp, i, p, n)
                    let full = penetration == d * ramp
                    let offset:Double? = ContactSolver.materialRunResponseEnabled && ramp>=1 && full && !SoftBalloon.contactLambdaFalloff
                        && movement.lengthSquared==0 && w.velocity.lengthSquared==0 ? p.dot(n)-d:nil
                    if normalOnly {
                        body.resolveContactPositionOnly(vertex:i,penetration:penetration,normal:n,
                            fromWindow:true,hardContactOffset:offset,obstacleVelocity:w.velocity,
                            friction:settings.windowFriction,dt:dt)
                        if let recordWindowSupport, ramp>=1, full, !SoftBalloon.contactLambdaFalloff,
                           let face=ContactSolver.LateWindowSupport(surface:sdf,normal:n) {
                            recordWindowSupport(i,face)
                        }
                    } else {
                        body.resolveContact(vertex:i,penetration:penetration,normal:n,bodyVelocity:w.velocity,
                            friction:mu,dt:dt,fromWindow:true,hardContactOffset:offset)
                        if trackFrictionOrder && (abs(n.x) == 1 || abs(n.y) == 1) {
                            flatFrictionOrigins[i] = (p,n)
                        }
                    }
                    guard body.provenanceFailureReason == nil else {return}
                    if ramp >= 1, full, (abs(n.x) == 1 && n.y == 0) || (n.x == 0 && abs(n.y) == 1) {
                        flatFaceContacts.append((i, n))
                    }
                }
                // A resting point need not penetrate again to receive material
                // response. Use the actual post-contact flat-plane gap and the
                // same numerical tolerance as projectReferenceWallOrder. This
                // does not apply an impulse, friction or a new contact pass.
                if ContactSolver.materialRunResponseEnabled && ramp>=1 && !SoftBalloon.contactLambdaFalloff,
                   movement.lengthSquared==0 && w.velocity.lengthSquared==0,
                   ((abs(n.x)==1 && n.y==0) || (n.x==0 && abs(n.y)==1)),
                   !flatContactNormals.contains(n) {
                    let flatOffset=n.x != 0
                        ? (n.x<0 ? w.frame.minX:w.frame.maxX)*n.x
                        : (n.y<0 ? w.frame.minY:w.frame.maxY)*n.y
                    if abs(body.solverPositions[i].dot(n)-flatOffset)<=1e-12 {
                        flatContactNormals.append(n)
                    }
                }
            }
            // Adjacent material points on the same flat face can share slip.
            // Independent friction must not reverse the edge between them.
            if flatFrictionOrigins.count > 1 {
                for i in 0..<body.vertexCount {
                    let j = body.nextVertex[i]
                    guard let a = flatFrictionOrigins[i], let b = flatFrictionOrigins[j],
                          a.normal == b.normal else { continue }
                    let tangent = Vector2(x: a.normal.y, y: -a.normal.x)
                    let priorSpan = (b.point - a.point).dot(tangent)
                    let pi = body.solverPositions[i], pj = body.solverPositions[j]
                    guard priorSpan != 0, priorSpan * (pj - pi).dot(tangent) <= 0 else { continue }

                    let slideI = (pi - a.point).dot(tangent)
                    let slideJ = (pj - b.point).dot(tangent)
                    let mi = body.solverMasses[i], mj = body.solverMasses[j]
                    let sharedSlide = (mi * slideI + mj * slideJ) / (mi + mj)
                    body.setVertex(i, position: pi + tangent * (sharedSlide - slideI))
                    body.setVertex(j, position: pj + tangent * (sharedSlide - slideJ))
                    guard body.provenanceFailureReason == nil else { return }
                }
            }
            // Runs of consecutive vertices projected onto one flat window face keep
            // the outline's material order along it (no fold back along the plane).
            // Screen walls keep plain per-vertex projection: the same rule there
            // changed the tuned floor drag (lag 19 -> 9 mm), see SoftBalloon.
            if flatFaceContacts.count > 1 {
                body.preserveFlatContactOrder(flatFaceContacts, surface: sdf)
                guard body.provenanceFailureReason == nil else { return }
            }
            if !throatBefore.isEmpty {
                body.moveThroatWholeAfterWindow(throatBefore, obstacleVelocity: w.velocity, dt: dt)
                guard body.provenanceFailureReason == nil else { return }
            }
            // One local 2D bend spans actual contact and its free transition.
            // The real rounded SDF projects the result; no tangent PAV or extra
            // World contact pass is added.
            if ContactSolver.materialRunResponseEnabled && !flatContactNormals.isEmpty {
                let r=min(w.cornerRadius,min(w.frame.width,w.frame.height)*0.5)
                for n in flatContactNormals {
                    let a:Vector2,b:Vector2
                    if n.x != 0 {
                        let x=n.x<0 ? w.frame.minX:w.frame.maxX
                        a=Vector2(x:x,y:w.frame.minY+r);b=Vector2(x:x,y:w.frame.maxY-r)
                    } else {
                        let y=n.y<0 ? w.frame.minY:w.frame.maxY
                        a=Vector2(x:w.frame.minX+r,y:y);b=Vector2(x:w.frame.maxX-r,y:y)
                    }
                    let tangent=Vector2(x:n.y,y:-n.x),ua=a.dot(tangent),ub=b.dot(tangent)
                    body.projectStaticWindowMaterialBending(normal:n,offset:a.dot(n),
                        tangentMinimum:min(ua,ub),tangentMaximum:max(ua,ub),projectToWindow:{ point in
                            let (distance,normal)=sdf.evaluate(point)
                            return distance<0 ? point-normal*distance:point
                        })
                }
            }
            if let n = touchedNormal, !b.frameContacts.contains(where: { $0.windowID == w.id }) {
                b.frameContacts.append(WindowContactObservation(normal: n, windowID: w.id))
            }
        }
    }

    /// Window sweep carry (2026-12-06). A window whose sampled path crosses a balloon between two
    /// samples puts every crossed vertex on its leading face (the sampling-interval sweep, decision
    /// P1.3: a moving window knocks the balloon ahead, it does not pass through). When the face
    /// travels past the whole band it crossed, as a thin window flicked or snapped across a balloon
    /// in one sample does, that per-vertex projection presses the band onto one line: the outline
    /// collapses (nonpositive area, refused as `selected_dry_reference`); or the endpoint commit
    /// backs off half way toward the substep start (`finishReferenceCurrentEndpoint`) and the window
    /// lands beyond a balloon it never moved past (donut, treble); or, when the window covers only
    /// part of the balloon's height, the outline folds around the window and is left straddling it.
    ///
    /// The carry moves the swept body with the face as one piece by the part of the required
    /// advance beyond `windowSweepCarryCompression` of the body's depth along the sweep, and gives
    /// it the window's speed along the sweep; the per-vertex projection then presses only the rest
    /// onto the face. A sweep that needs no more than that share is left to the per-vertex
    /// projection unchanged. The carry never exceeds the window's own travel, and it uses the same
    /// crossing test and face clearance as the per-vertex sweep. One general rule for every family.
    ///
    /// 0: off, per-vertex sweep only (the behaviour before 2026-12-06).
    /// 1 (default): only to re-step a frame that a transactional World refused after a window
    ///   sweep crossed a balloon in it; every accepted frame is computed exactly as with 0
    ///   (see also `windowSweepCarryOnBackoff`, on since 2026-12-06).
    /// 2: every sweep. Also changes sweeps that are accepted today (the straddling partial-height
    ///   cases); off by default pending the user's decision.
    public static var windowSweepCarry = 1
    /// Share of the swept body's depth along the sweep that the leading face may still press flat
    /// in one sweep before the body is carried. 0 (default) carries every crossed body rigidly by
    /// the whole required advance, so it lands clear ahead of the window's leading face; 0.5 lands
    /// it half pressed and leaves it in the window for a few frames (wsweep matrix 2026-12-06).
    public static var windowSweepCarryCompression = 0.0
    /// Also re-step (once, with the carry) an accepted frame in which a window sweep advanced a body
    /// by at least half its depth along the sweep and that body's endpoint then backed off toward the
    /// substep start (`finishReferenceCurrentEndpoint`). That back-off is how a sweep through a whole
    /// donut or treble is accepted today: the body keeps half of the swept advance, the window lands
    /// beyond it, and it is left behind the window. Needs `windowSweepCarry` 1. Default on since the
    /// user's 2026-12-06 decision (on, provided a big window landing flush with the screen edge over the
    /// body still lets it retreat: wsweep "edge" matrix, 224 cases, no failure or dropped frame either
    /// way, 212 identical); off before (it changes frames that were accepted).
    public static var windowSweepCarryOnBackoff = true
    /// Bodies that a window sweep crossed in the current attempt: their endpoint back-off count when
    /// first crossed, and whether a sweep advanced them by at least half their depth (re-step triggers).
    private var windowSweepHitBodies: [BalloonID: (backoffs: Int, deep: Bool)] = [:]
    private func noteWindowSweepHit(_ b: BalloonInstance, advance: Double, depth: Double) {
        let deep = advance >= 0.5 * depth
        if let hit = windowSweepHitBodies[b.id] {
            if deep && !hit.deep { windowSweepHitBodies[b.id] = (hit.backoffs, true) }
        } else {
            windowSweepHitBodies[b.id] = (b.body.currentNumericalEndpointBackoffs, deep)
        }
    }
    /// A body that a sweep advanced by at least half its depth in this attempt has since had its
    /// endpoint backed off.
    private var windowSweepBackedOff: Bool {
        windowSweepHitBodies.contains { id, hit in
            hit.deep && balloons.contains { $0.id == id && $0.body.currentNumericalEndpointBackoffs > hit.backoffs }
        }
    }
    /// True while a refused frame is re-stepped with the sweep carry (`windowSweepCarry` 1).
    private var windowSweepCarryRetry = false

    private enum WindowSweepCarryResult { case notNeeded, carried, failed }

    /// The carry of `windowSweepCarry` for one window sweep over one body (see there). `.notNeeded`
    /// leaves the body untouched for the per-vertex sweep; `.carried` has done the whole sweep.
    private func carryWindowSweep(on b: BalloonInstance, window w: WindowObstacle, sdf: RoundedRectSDF,
                                  previous prev: BoardRect, sweepMovement: Vector2, limitToTravel: Bool,
                                  dt: Double) -> WindowSweepCarryResult {
        let body = b.body
        let n = body.vertexCount
        let sweepLength = sweepMovement.length
        guard n > 0, sweepLength > 0 else { return .notNeeded }
        let dir = sweepMovement * (1.0 / sweepLength)
        // The per-vertex sweep's own crossing test and target: advance along the sweep to the
        // leading face plus clearance, at most the window's travel. -1: not crossed.
        var advance = [Double](repeating: -1, count: n)
        var need = 0.0, lo = Double.infinity, hi = -Double.infinity
        for i in 0..<n {
            let p = body.solverPositions[i]
            let s = p.dot(dir)
            lo = Swift.min(lo, s); hi = Swift.max(hi, s)
            guard segmentIntersectsRoundedWindow(from: p, to: p - sweepMovement, window: w, previous: prev),
                  let boxExit = rayExit(from: p, dir: dir, rect: w.frame) else { continue }
            let roundedOvershoot = limitToTravel && boxExit > sweepLength
            guard let exit = roundedOvershoot ? roundedWindowRayExit(from: p, dir: dir, outline: sdf) : boxExit else { continue }
            let clearance = exit + 1e-4
            let a = limitToTravel ? Swift.min(clearance, sweepLength) : clearance
            advance[i] = a
            need = Swift.max(need, a)
        }
        if need > 0 { noteWindowSweepHit(b, advance: need, depth: hi - lo) }
        let carry = need - Swift.max(0, PhysicsWorld.windowSweepCarryCompression) * (hi - lo)
        guard carry > 0 else { return .notNeeded }
        let wn = w.velocity.dot(dir)
        let normal = SIMD2(Float(dir.x), Float(dir.y))
        for i in 0..<n {
            let pressed = advance[i] >= carry
            let p = body.solverPositions[i]
            var v = body.solverVelocities[i]
            let vn = v.dot(dir)
            if wn > vn { v += dir * (wn - vn) }
            body.teleport(vertex: i, to: p + dir * (pressed ? advance[i] : carry), velocity: v, dt: dt,
                          marksSweepContact: pressed)
            guard body.provenanceFailureReason == nil else { return .failed }
            if pressed {
                b.contactNormals[i] = ContactNormalSnapshot(vertex: i, normal: normal, windowID: w.id)
            }
        }
        return .carried
    }

    /// A resized edge can move the center while the opposite edge stays put.
    /// Only displacement shared by both edges can sweep the whole old outline.
    private func windowSweepTranslation(from previous: BoardRect, to frame: BoardRect,
                                        centerMovement: Vector2) -> Vector2 {
        func sharedShift(_ a: Double, _ b: Double) -> Double {
            max(0, min(a, b)) + min(0, max(a, b))
        }
        return Vector2(
            x: frame.width == previous.width ? centerMovement.x :
                sharedShift(frame.minX - previous.minX, frame.maxX - previous.maxX),
            y: frame.height == previous.height ? centerMovement.y :
                sharedShift(frame.minY - previous.minY, frame.maxY - previous.maxY)
        )
    }

    private func segmentIntersectsRect(from a: Vector2, to b: Vector2, rect: BoardRect) -> Bool {
        segmentRectEntry(from: a, to: b, rect: rect) != nil
    }

    /// Narrow the sweep from the enclosing rectangle to the actual contact outline.
    /// Test the old window outline in relative coordinates. The two bands and
    /// corner disks cover the same rounded rectangle as the contact SDF.
    private func segmentIntersectsRoundedWindow(from start: Vector2, to end: Vector2,
                                                window: WindowObstacle, previous: BoardRect) -> Bool {
        guard segmentIntersectsRect(from: start, to: end, rect: previous) else { return false }
        let outline = RoundedRectSDF(rect: previous, cornerRadius: window.cornerRadius)
        let initial = outline.evaluate(start)
        // Only a new entry is a sweep hit. A point already in the old
        // outline can be on the trailing face of a withdrawing window;
        // let the current SDF handle any overlap without moving it to the far face.
        guard initial.distance > 0 ||
              (initial.distance == 0 && (end - start).dot(initial.normal) < 0) else { return false }
        let radius = outline.cornerRadius
        guard radius > 0 else { return true }
        let horizontal = BoardRect(x: previous.minX, y: previous.minY + radius,
                                   width: previous.width, height: previous.height - 2 * radius)
        let vertical = BoardRect(x: previous.minX + radius, y: previous.minY,
                                 width: previous.width - 2 * radius, height: previous.height)
        if segmentIntersectsRect(from: start, to: end, rect: horizontal) ||
            segmentIntersectsRect(from: start, to: end, rect: vertical) { return true }

        let motion = end - start
        let lengthSquared = motion.lengthSquared
        guard lengthSquared > 0 else { return outline.evaluate(start).distance <= 0 }
        for x in [vertical.minX, vertical.maxX] {
            for y in [horizontal.minY, horizontal.maxY] {
                let center = Vector2(x: x, y: y)
                let t = min(1, max(0, (center - start).dot(motion) / lengthSquared))
                if (start + motion * t - center).lengthSquared <= radius * radius { return true }
            }
        }
        return false
    }
    /// The same union of two bands and four disks as the rounded entry test.
    private func roundedWindowRayExit(from p: Vector2, dir: Vector2, outline: RoundedRectSDF) -> Double? {
        let rect = outline.rect
        let r = outline.cornerRadius
        if r == 0 { return rayExit(from: p, dir: dir, rect: rect) }
        let horizontal = BoardRect(x: rect.minX, y: rect.minY + r, width: rect.width, height: rect.height - 2 * r)
        let vertical = BoardRect(x: rect.minX + r, y: rect.minY, width: rect.width - 2 * r, height: rect.height)
        var far = max(rayExit(from: p, dir: dir, rect: horizontal) ?? -.infinity,
                      rayExit(from: p, dir: dir, rect: vertical) ?? -.infinity)
        let directionSquared = dir.lengthSquared
        for x in [vertical.minX, vertical.maxX] {
            for y in [horizontal.minY, horizontal.maxY] {
                let delta = Vector2(x: x, y: y) - p
                let across = delta.cross(dir)
                let discriminant = r * r * directionSquared - across * across
                if discriminant >= 0 {
                    far = max(far, (delta.dot(dir) + discriminant.squareRoot()) / directionSquared)
                }
            }
        }
        return far >= 0 ? far : nil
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
            let r = target.solverPositions[i] - jet.origin
            let x = r.dot(jet.axis)
            if x <= 1e-6 { continue }
            let lateral = (r - jet.axis * x).length
            if lateral > x * tanHalf { continue }
            let v = jet.speed * min(1.0, 6.0 * jet.orificeDiameter / x)
            // 顶点外法向（相邻两边法向平均）朝向喷流来向才受力
            let prev = target.solverPositions[target.prevVertex[i]], next = target.solverPositions[target.nextVertex[i]]
            let e = next - prev
            let outward = Vector2(x: e.y, y: -e.x).normalized(or: jet.axis)
            if outward.dot(jet.axis) >= 0 { continue }
            let rel = v - target.solverVelocities[i].dot(jet.axis)
            if rel <= 0 { continue }
            let owner = target.edgeOwner[i]
            let depth = owner >= 0 ? target.worldRegionInputs[owner].depth : 0.05
            let len = 0.5 * (prev.distance(to: target.solverPositions[i]) + target.solverPositions[i].distance(to: next))
            let f = 0.5 * env.density * options.dragCoefficient * rel * rel * (0.5 * len) * depth
            target.externalForces[i] += jet.axis * f
        }
    }

    // MARK: - 快照

    /// 水位可视化（IF提案）：算不算每腔液面并放进快照。默认**关**：渲染侧还没有接，
    /// 开着每帧多付一次逐腔的液面求解与一个四标量振子，关着这条路径一行不跑，既有测试与A到E逐位不变。
    public static var liquidSurfacesEnabled = false
    /// With `liquidSurfacesEnabled`, a body that holds liquid may sleep once every chamber's surface has settled
    /// (default on since the user's 2026-12-06 decision; off: such a body never sleeps, as before).
    ///
    /// A sleeping body sits the frame out, so `endFrame` no longer advances its slosh oscillators
    /// (`SoftBalloon.advanceLiquidSurfaces`): a body that fell asleep with its surface still moving would show
    /// that surface frozen mid-slosh until it wakes. That is why every body with liquid was kept awake while the
    /// surfaces are on. On a still body the oscillators' targets are level (no chamber acceleration) and they
    /// decay towards them; with the option a body is eligible only while every surface is within the sleep
    /// thresholds of level (edge offset at most one still frame's travel, `sleepMaxSpeed / 60`, and edge speed
    /// at most `sleepMaxSpeed`), so the surface it keeps while asleep is the one it shows anyway.
    public static var liquidSurfaceSleepsSettled = true

    /// 逐腔液面快照：水平液面由静压同一口径求出，法向与驻波由晃荡近似给出（`SoftBalloon.advanceLiquidSurfaces`）。
    private func liquidSurfaces(of body:SoftBalloon,env:GasEnvironment)->[LiquidSurfaceSnapshot]? {
        body.worldLiquidSurfaces(env:env)
    }

    private func makeSnapshot() -> WorldSnapshot {
        let env = environment.environment
        let opts = currentOptions()
        var out: [BalloonSnapshot] = []
        out.reserveCapacity(balloons.count)
        var fluidCaptureFailure: OrdinaryFluidCaptureFailure?
        if fluidStartupContext != nil {
            fluidCaptureFailure = Self.ordinaryFluidCaptureAdmission(bodyCount: balloons.count, firstID: balloons.first?.id)
        }
        var fluidRampCount = 0
        // Each body's two per-vertex stretch fields are pure reads of its own pose; with the
        // parallel body stages they are computed one body per worker before the serial assembly.
        let fieldsAhead = PhysicsWorld.parallelBodyStages
            && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons
        var lambdaFields = [[Double]](repeating: [], count: fieldsAhead ? balloons.count : 0)
        var opticalFields = [[Double]](repeating: [], count: fieldsAhead ? balloons.count : 0)
        if fieldsAhead {
            let bodies = balloons.map { $0.body }
            lambdaFields.withUnsafeMutableBufferPointer { lambdaBuffer in
            opticalFields.withUnsafeMutableBufferPointer { opticalBuffer in
                let lambdas = lambdaBuffer, opticals = opticalBuffer
                DispatchQueue.concurrentPerform(iterations: bodies.count) { k in
                    lambdas[k] = bodies[k].lambdaPerVertex()
                    opticals[k] = bodies[k].opticalMembraneStretchPerVertex()
                }
            }}
        }
        for (bodyIndex, b) in balloons.enumerated() {
            let body = b.body
            let regionShapes: [Float]
            if b.gas.hasSelectedDryGasReference {
                let cached = body.worldRegionInputs.indices.map { body.lastValidatedSelectedDisplayShapeCoordinate(regionIndex:$0) }
                // Failure diagnostics may omit malformed/unprepared selected bodies;
                // normal publication checked these caches before entering this function.
                guard body.hasSelectedGasReferenceIdentity, cached.allSatisfy({ $0?.isFinite == true }) else { continue }
                regionShapes = cached.map { Float($0!) }
            } else { regionShapes = body.worldRegionInputs.map { Float($0.shapeParameter) } }
            let lams = fieldsAhead ? lambdaFields[bodyIndex] : body.lambdaPerVertex()
            let nz = body.nozzle
            let positions = b.publishedPositions   // shifted while a removed balloon leaves
            var nozzleSnap = NozzleSnapshot(base: .zero, axis: SIMD2(0, -1), isTied: body.isTied, lipWidth: 0)
            if let nz {
                let knotMid = (positions[nz.knotA] + positions[nz.knotB]) * 0.5
                let lipMid = (positions[nz.lipA] + positions[nz.lipB]) * 0.5
                let axis = (lipMid - knotMid).normalized(or: Vector2(x: 0, y: -1))
                nozzleSnap = NozzleSnapshot(base: SIMD2(Float(knotMid.x), Float(knotMid.y)),
                                            axis: SIMD2(Float(axis.x), Float(axis.y)), isTied: body.isTied,
                                            lipWidth: Float(positions[nz.lipA].distance(to: positions[nz.lipB])))
            }
            let pressure = b.gas.chamberPressures[b.gas.nozzleChamber]
            let c = body.centroid + b.exitOffset
            var snapshot = BalloonSnapshot(
                id: b.id, shape: b.shape, color: b.color, layer: b.layer,
                vertices: positions.map { SIMD2(Float($0.x), Float($0.y)) },
                loopSizes: body.loopRanges.map { $0.count },
                lambdaPerVertex: lams.map { Float($0) },
                regionShape: regionShapes,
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
            snapshot.nonpersistablePhysicalReferenceIdentity = body.selectedGasReferenceIdentity
            // A Donut is an ordinary reference snapshot drawn from its asset mesh;
            // no separate chart consumer is required for it.
            snapshot.opticalMembraneStretchPerVertex = (fieldsAhead ? opticalFields[bodyIndex]
                : body.opticalMembraneStretchPerVertex()).map(Float.init)
            snapshot.opticalMembraneStretchPolicyIdentity = OpticalMembraneStretchPolicy.identity
            snapshot.layerIsExplicit = b.layerIsExplicit
            snapshot.isAsleep = b.isSleeping
            snapshot.normalLayerEntryRemaining = b.normalLayerEntryRemaining
            if fluidStartupContext != nil && !b.gas.hasSelectedDryGasReference {
                if fluidCaptureFailure == nil {
                    do {
                        let count = try b.gas.ordinaryFluidPendingRampCount()
                        guard count <= 65_536 - fluidRampCount else {
                            throw OrdinaryFluidStartupFailure(reason: "world_ramp_capture_limit")
                        }
                        fluidRampCount += count
                        snapshot.ordinaryFluidArchive = try b.gas.captureOrdinaryFluidArchive()
                    } catch {
                        fluidCaptureFailure = .init(bodyID: b.id, reason: String(describing: error))
                    }
                }
            } else if !b.gas.hasSelectedDryGasReference { snapshot.ordinaryGasArchive = b.gas.ordinaryArchive }
            if !b.gas.hasSelectedDryGasReference { snapshot.ordinaryMaterialArchive = body.ordinaryMaterialArchive }
            if PhysicsWorld.liquidSurfacesEnabled, b.gas.totalLiquidVolume > 0 {
                let shift = SIMD2(Float(b.exitOffset.x), Float(b.exitOffset.y))
                snapshot.liquidSurfaces = liquidSurfaces(of: body, env: env)?.map { var l = $0; l.origin += shift; return l }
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
        world.ordinaryNextGasSpeciesID = nextGas.rawValue
        world.ordinaryWorldEpoch = ordinaryWorldEpoch
        world.ordinaryAppliedCommandRevision = ordinaryAppliedCommandRevision
        world.ordinaryPublication = ordinaryPublication
        world.ordinaryBirthProgress = ordinaryPublishedProgress
        world.ordinaryConnectionReceipt = ordinaryConnectionReceipt
        world.ordinaryFluidStartupState = fluidStartupContext?.phase ?? .notSelected
        world.ordinaryFluidCaptureFailure = fluidCaptureFailure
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
            let zone = b.body.solverBoundingBox.expanded(by: RetreatStateMachine.safetyMargin)
            let zoneArea = Swift.max(zone.width * zone.height, 1e-12)
            // 与返回判据同一份并集算式（`RetreatStateMachine.overlapRatio`）：叠放窗口不重复计面积。
            let normal = lastObstacles.windows.filter { $0.layer == .normal }
            let tracked = normal.filter { b.retreat.blockerIDs.contains($0.id) }.map(\.id)
            let allOverlap = PhysicsWorld.rectUnionArea(normal.map(\.frame), clippedTo: zone) / zoneArea
            let blockerOverlap = PhysicsWorld.rectUnionArea(
                normal.filter { b.retreat.blockerIDs.contains($0.id) }.map(\.frame), clippedTo: zone) / zoneArea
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
                // The return gate on the outline's cut (`retreatReturnMaxCut`, off by default) holds it too.
                if released && releaseBlockedByWindowCut(b) { released = false }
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
    public func debugBody(of id: BalloonID) -> SoftBalloon? {
        return instance(id)?.body
    }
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
    /// Diagnostic descendant only: immutable bounded values, never a live body.
    package func body(of id: BalloonID) -> SoftBalloon? {
        return instance(id)?.body
    }
    func gasNetwork(of id: BalloonID) -> GasNetwork? {
        return instance(id)?.gas
    }
    func layer(of id: BalloonID) -> BalloonLayer? { instance(id)?.layer }
    func retreatState(of id: BalloonID) -> RetreatStateMachine? { instance(id)?.retreat }
    /// 「出生时装不下」的自交观察窗口还剩几帧（0＝已经判过或从来没挂过）。
    func spawnFitWatchFrames(of id: BalloonID) -> Int { instance(id)?.spawnFitWatchFramesRemaining ?? 0 }
    var allIDs: [BalloonID] { balloons.map { $0.id } }
    var sharedNodeCount: Int { sharedNodes.count }
    var rubberBandCount: Int { rubberBands.count }
    /// 测试：直接给某只气球设统一速度。
    func setVelocity(of id: BalloonID, _ v: Vector2) {
        do {
            provenanceExecutionLock.lock(); defer { provenanceExecutionLock.unlock() }
            instance(id)?.body.setUniformVelocity(v)
        } catch { return }
    }
    /// Explicit one-shot external translation between frames. It is not a reset,
    /// a simulation step, or an extension of a retired frame's 14-call ledger.
    func translate(id: BalloonID, by d: Vector2) throws {
        provenanceExecutionLock.lock()
        defer { provenanceExecutionLock.unlock() }
        if provenanceStepInProgress {
            let failure = ContactLifecycleFailure(reason: "reentrant_world_external_transport")
            provenanceReentryFailure = failure
            throw failure
        }
        if let failure = firstProvenanceFrameFailure { throw failure }
        guard let b = instance(id) else { return }
        guard provenanceAttemptedFrame < UInt64.max else {
            throw ContactLifecycleFailure(reason: "world_frame_identity_exhausted")
        }
        provenanceAttemptedFrame += 1
        provenanceStepInProgress = true
        defer { provenanceStepInProgress = false }
        provenancePhase = "external_transport"; provenanceBodyID = id; provenanceBody = b.body
        provenanceCompletedSubsteps = 0
        let before = provenanceGenerationRecords()
        let context = makeExternalHardGateContext(b)
        do {
            try b.body.translateExternalCommitted(by: d, shiftPrevious: false,
                hardContactValidator: { [self] q, moved in
                    #if DEBUG
                    SoftBalloon.withProvenanceObservation { provenanceTransformObserver?() }
                    if let failure = provenanceReentryFailure { return failure.reason }
                    if let rejection = provenanceTransformRejection { return rejection }
                    #endif
                    guard context == makeExternalHardGateContext(b) else {
                        return "external_transport_world_context_changed"
                    }
                    let rejection = context.rejection(q, moved: moved)
                    return provenanceCallbackFailureReason() ?? rejection
                })
            try checkProvenanceBodyFailures(phase: "external_transport")
        } catch {
            let reason = (error as? ContactLifecycleFailure)?.reason ?? String(describing: error)
            for peer in balloons { peer.body.abortOpenSubstep(cause: "world_external_transport_aborted: " + reason) }
            let failure = WorldStepFailure(attemptedFrame: provenanceAttemptedFrame, requestedDelta: 0,
                publishedTime: simTime, completedGlobalSubsteps: 0, phase: provenancePhase,
                bodyID: provenanceBodyID, bodyIncarnation: provenanceBody?.provenanceIncarnation,
                bodyGeneration: provenanceBody?.provenanceCommittedGeneration, reason: reason,
                before: before, after: provenanceGenerationRecords(), diagnosticSnapshot: makeSnapshot(),
                ownerFirstFailureWitness: (error as? ContactLifecycleFailure)?.ownerWitness ?? provenanceBody?.provenanceFirstFailureWitness)
            firstProvenanceFrameFailure = failure
            throw failure
        }
    }
    // BEGIN transactional capture (generated by wf5/core/gen.py; Workflow 5 rollback, see eval-txn/README.md)
    /// Copies every stored member; the returned function assigns them back into THIS object.
    func transactionalCapture() -> () -> Void {
        let tx_contactSolver=contactSolver.transactionalMemory()
        let tx_isPaused=isPaused
        let tx_grab=grab;let tx_grabSpinReference=grabSpinReference
        let tx_settings=settings;let tx_environment=environment;let tx_rng=rng;let tx_law=law;let tx_balloons=balloons;let tx_nextID=nextID
        let tx_tick=tick;let tx_simTime=simTime;let tx_nextGas=nextGas;let tx_diagnosticPressureGrabGain=diagnosticPressureGrabGain;let tx_pressureForce=pressureForce;let tx_pressureDepthLastRefusal=pressureDepthLastRefusal
        let tx_pressureDepthEnabled=pressureDepthEnabled;let tx_pendingPressureDepth=pendingPressureDepth;let tx_appliedPressureDepth=appliedPressureDepth;let tx_surfaceForce=surfaceForce;let tx_grabTargetVelocity=grabTargetVelocity;let tx_lastGrabTarget=lastGrabTarget
        let tx_lastFrameDuration=lastFrameDuration;let tx_drag=drag;let tx_pins=pins;let tx_rubberBands=rubberBands;let tx_chains=chains;let tx_materialRopes=materialRopes
        let tx_materialRopeGrip=materialRopeGrip;let tx_ropeMidpointLastReaction=ropeMidpointLastReaction;let tx_nextBandID=nextBandID;let tx_sharedNodes=sharedNodes;let tx_lastObstacles=lastObstacles;let tx_lastWindowFreeArea=lastWindowFreeArea
        let tx_lastSeenWindowFrames=lastSeenWindowFrames;let tx_inflateHold=inflateHold;let tx_spawnQueue=spawnQueue;let tx_fluidStartupContext=fluidStartupContext;let tx_ordinaryAppliedCommandRevision=ordinaryAppliedCommandRevision;let tx_ordinaryPublication=ordinaryPublication
        let tx_ordinaryStagingBatch=ordinaryStagingBatch;let tx_ordinaryStagingRequests=ordinaryStagingRequests;let tx_ordinaryStagingInvalid=ordinaryStagingInvalid;let tx_ordinaryDiscardedBatchRevision=ordinaryDiscardedBatchRevision;let tx_ordinaryActiveProgress=ordinaryActiveProgress;let tx_ordinaryPublishedProgress=ordinaryPublishedProgress
        let tx_ordinaryStagingConnections=ordinaryStagingConnections;let tx_ordinaryConnectionReceipt=ordinaryConnectionReceipt;let tx_meshes=meshes;let tx_ownedFrameOutput=ownedFrameOutput;let tx_ownedFailure=ownedFailure;let tx_ownedTerminalFailureObservations=ownedTerminalFailureObservations
        let tx_ballResidualFramePeak=ballResidualFramePeak;let tx_ballResidualGrowthFrames=ballResidualGrowthFrames;let tx_firstProvenanceFrameFailure=firstProvenanceFrameFailure;let tx_provenanceReentryFailure=provenanceReentryFailure;let tx_numericalMergedWindowRegions=numericalMergedWindowRegions
        let tx_layerBeforeGrabPromotion=layerBeforeGrabPromotion;let tx_frameDisplacementClampLog=frameDisplacementClampLog;let tx_frameDisplacementClampCount=frameDisplacementClampCount;let tx_frameCandidates=frameCandidates;let tx_l3ActiveLayers=l3ActiveLayers;let tx_frameWindows=frameWindows
        let tx_newWindowRetreatTicks=newWindowRetreatTicks;let tx_windowFirstSeen=windowFirstSeen;let tx_previousBallResidualFramePeak=previousBallResidualFramePeak;let tx_txnReleases=txnReleases
        let tx_sharedWetReferenceBirths=sharedWetReferenceBirths
        let tx_selectedColdRestorePlan=selectedColdRestorePlan
        let tx_deepPairIDs=deepPairIDs;let tx_sleepLastEnvironment=sleepLastEnvironment   // hand-added (not in gen.py's list)
        let tx_lastSteppedBodies=lastSteppedBodies;let tx_lastStepHadSleepers=lastStepHadSleepers;let tx_sleepPairPenetration=sleepPairPenetration
        let tx_departedWindows=departedWindows   // hand-added
        let tx_l3RigidPushLargest=l3RigidPushLargest   // hand-added
        let tx_balloons_c=balloons.map{$0.transactionalCapture()}
        let tx_chains_c=chains.values.map{$0.transactionalCapture()}
        let tx_materialRopes_c=materialRopes.values.map{$0.transactionalCapture()}
        let tx_sharedNodes_c=sharedNodes.map{$0.transactionalCapture()}
        func transactionalRestore() {
            isPaused=tx_isPaused
            grab=tx_grab;grabSpinReference=tx_grabSpinReference
            let tx_settingsNow=settings
            settings=tx_settings;environment=tx_environment;rng=tx_rng;law=tx_law;balloons=tx_balloons;nextID=tx_nextID
            tick=tx_tick;simTime=tx_simTime;nextGas=tx_nextGas;diagnosticPressureGrabGain=tx_diagnosticPressureGrabGain;pressureForce=tx_pressureForce;pressureDepthLastRefusal=tx_pressureDepthLastRefusal
            pressureDepthEnabled=tx_pressureDepthEnabled;pendingPressureDepth=tx_pendingPressureDepth;appliedPressureDepth=tx_appliedPressureDepth;surfaceForce=tx_surfaceForce;grabTargetVelocity=tx_grabTargetVelocity;lastGrabTarget=tx_lastGrabTarget
            lastFrameDuration=tx_lastFrameDuration;drag=tx_drag;pins=tx_pins;rubberBands=tx_rubberBands;chains=tx_chains;materialRopes=tx_materialRopes
            materialRopeGrip=tx_materialRopeGrip;ropeMidpointLastReaction=tx_ropeMidpointLastReaction;nextBandID=tx_nextBandID;sharedNodes=tx_sharedNodes;lastObstacles=tx_lastObstacles;lastWindowFreeArea=tx_lastWindowFreeArea
            lastSeenWindowFrames=tx_lastSeenWindowFrames;inflateHold=tx_inflateHold;spawnQueue=tx_spawnQueue;fluidStartupContext=tx_fluidStartupContext;ordinaryAppliedCommandRevision=tx_ordinaryAppliedCommandRevision;ordinaryPublication=tx_ordinaryPublication
            ordinaryStagingBatch=tx_ordinaryStagingBatch;ordinaryStagingRequests=tx_ordinaryStagingRequests;ordinaryStagingInvalid=tx_ordinaryStagingInvalid;ordinaryDiscardedBatchRevision=tx_ordinaryDiscardedBatchRevision;ordinaryActiveProgress=tx_ordinaryActiveProgress;ordinaryPublishedProgress=tx_ordinaryPublishedProgress
            ordinaryStagingConnections=tx_ordinaryStagingConnections;ordinaryConnectionReceipt=tx_ordinaryConnectionReceipt;meshes=tx_meshes;ownedFrameOutput=tx_ownedFrameOutput;ownedFailure=tx_ownedFailure;ownedTerminalFailureObservations=tx_ownedTerminalFailureObservations
            ballResidualFramePeak=tx_ballResidualFramePeak;ballResidualGrowthFrames=tx_ballResidualGrowthFrames;firstProvenanceFrameFailure=tx_firstProvenanceFrameFailure;provenanceReentryFailure=tx_provenanceReentryFailure;numericalMergedWindowRegions=tx_numericalMergedWindowRegions
            layerBeforeGrabPromotion=tx_layerBeforeGrabPromotion;frameDisplacementClampLog=tx_frameDisplacementClampLog;frameDisplacementClampCount=tx_frameDisplacementClampCount;frameCandidates=tx_frameCandidates;l3ActiveLayers=tx_l3ActiveLayers;frameWindows=tx_frameWindows
            newWindowRetreatTicks=tx_newWindowRetreatTicks;windowFirstSeen=tx_windowFirstSeen;previousBallResidualFramePeak=tx_previousBallResidualFramePeak;txnReleases=tx_txnReleases
            sharedWetReferenceBirths=tx_sharedWetReferenceBirths
            selectedColdRestorePlan=tx_selectedColdRestorePlan
            deepPairIDs=tx_deepPairIDs;sleepLastEnvironment=tx_sleepLastEnvironment;sleepingDuringStep=[]
            lastSteppedBodies=tx_lastSteppedBodies;lastStepHadSleepers=tx_lastStepHadSleepers;sleepPairPenetration=tx_sleepPairPenetration
            departedWindows=tx_departedWindows
            l3RigidPushLargest=tx_l3RigidPushLargest
            for f in tx_balloons_c {f()}
            for f in tx_chains_c {f()}
            for f in tx_materialRopes_c {f()}
            for f in tx_sharedNodes_c {f()}
            contactSolver.restoreTransactionalMemory(tx_contactSolver)
            if settings != tx_settingsNow {
                if !sharedWetReferenceBirths {
                    GasSpecies.registerCustomGases(settings.customGases)
                    GasSpecies.molarMassOverride = settings.gasMolarMass
                }
            }
        }
        return transactionalRestore
    }
    // END transactional capture
    // BEGIN transactional frames (Workflow 5 rollback-then-retreat, see eval-txn/README.md sections 2-5)
    /// Opt-in. On: `stepOwned` keeps a pre-frame snapshot while it runs, so a refused frame can be rolled back, and a
    /// refusal writes one line instead of the full JSON (call `recoverRefusedFrame` or `emitRefusalDiagnostic` after it).
    /// Off (default): HEAD. On without a refusal: HEAD physics plus one capture per frame.
    public var transactionalFrames = false
    /// Frame-end admission (on by default since 2026-12-06): a frame that leaves a balloon's selected dry region at a
    /// nonpositive numerical area is refused at its end, attributed to that balloon (phase "frame_end_area"), instead of
    /// being accepted. Every later frame measures its start pose with the same summation and would be refused as
    /// "nonpositive numerical area" from that accepted state, so the forced-retreat recovery could never succeed: the
    /// re-step starts from the collapsed pose too. Thread V's case: a Treble without gravity, a full-height window at
    /// 0.02 m/frame closing against the display wall (`closingWallPinch` off); the window's first hold frame flattened
    /// it to area -0.000 and was accepted, the next 119 frames were all refused and the App fails after 3 s of drops.
    /// Refused at the end instead, the recovery forces the retreat from the pre-frame state (area 0.17): the re-step is
    /// accepted on the front layer and no frame is dropped. The release is the usual forced-retreat pop: the Treble
    /// re-inflates at once (centroid 226 mm that frame, then 50-75 mm per frame without gravity; other forced recoveries
    /// in the same sweep pop 100-200 mm). Read-only check; no frame that ends with a positive area changes (ident-g, the
    /// default wsweep 840 cases and rpop 392 cases identical; of V's 48 slow edge cases only this one changes). Probe knob
    /// `cfend` (0 = the old acceptance); tests CollapsedFrameEndTests.
    /// Rigid mode (softness 0, thread BA, 2026-12-06): the next frame's gas update does not take the numerical path but
    /// prepares the provisional trial of the pose and evaluates it at the frozen area, which also refuses poses with a
    /// positive numerical area (frozen area above the pose's strict upper area, a bad winding, a zero-length edge). The
    /// check then runs that same trial (`SoftBalloon.selectedDryAreaCollapsed(rigid:environment:tensionScale:)`, reason
    /// "rigid trial refused at the frozen area"); softness above 0 keeps the numerical check unchanged. Tests
    /// RigidFrameEndTests (not yet run when written).
    public static var refuseCollapsedFrameEnd = true
    /// Release peer check (README section 5). Default OFF until approved.
    // Return only when the actual normal-layer peer geometry is clear; no timeout-forced overlap.
    public static var releasePeerCheckEnabled = true
    /// Flicker rule (README section 3, step 4); only consulted after a refusal.
    public static var refusalReleaseVetoEnabled = true
    public static var refusalReleaseVetoTicks = 2
    public static var refusalReleaseVetoBaseSeconds = 1.0
    public struct FrameRefusal: Sendable, Equatable {
        public let bodyID: BalloonID?
        public let phase: String
        public let reason: String
        /// The refused attempted frame id (not reused: the re-step gets the next id).
        public let frame: UInt64
        public let tick: Int
    }
    /// The last owned refusal, flag on or off.
    public private(set) var lastRefusal: FrameRefusal?
    public struct RefusalRecoveryEvent: Sendable {
        public struct Forced: Sendable, Equatable {
            public let id: BalloonID
            public let layer: BalloonLayer
            /// "retreat", "partner", "alt", "drop" or "veto".
            public let how: String
            /// The refused ball this one stands in for (partner rule), else its own id.
            public let cause: BalloonID
            public let extraDwell: Double
        }
        public var frame: UInt64 = 0
        public var tick = 0
        public var firstBodyID: BalloonID?
        public var reason = ""
        public var phase = ""
        public var forced: [Forced] = []
        /// The first refusal and every refused re-step, in order.
        public var refusals: [FrameRefusal] = []
        public var reSteps = 0
        /// The App must also end this ball's hold (InputRouter, pointer, connection drag, pressure).
        public var droppedGrab: BalloonID?
        /// "recovered"; "not_recoverable" (nothing changed, handle the error as before); else the pause reason.
        public var outcome = ""
        /// With a pause reason: the world was rolled back to the last accepted state and is not latched.
        public var rolledBack = false
        public var failedAttemptMs = 0.0, rollbackMs = 0.0, reStepMs = 0.0, hitchMs = 0.0
        public var recovered: Bool { outcome == "recovered" }
        public var jsonLine: String {
            func r(_ x: Double) -> Double { x.isFinite ? (x * 1000).rounded() / 1000 : -1 }
            let forcedRows: [[String: Any]] = forced.map {
                ["id": $0.id, "layer": $0.layer.rawValue, "how": $0.how, "cause": $0.cause, "extraDwell": r($0.extraDwell)]
            }
            let refusalRows: [[String: Any]] = refusals.map {
                ["bodyID": $0.bodyID ?? -1, "reason": $0.reason, "phase": $0.phase, "frame": String($0.frame)]
            }
            var row: [String: Any] = ["event": "r141-refusal-recovery", "frame": String(frame), "tick": tick,
                "bodyID": firstBodyID ?? -1, "reason": reason, "phase": phase, "forced": forcedRows,
                "refusals": refusalRows, "reSteps": reSteps, "outcome": outcome,
                "failedAttemptMs": r(failedAttemptMs), "rollbackMs": r(rollbackMs), "reStepMs": r(reStepMs),
                "hitchMs": r(hitchMs)]
            if let droppedGrab { row["droppedGrab"] = droppedGrab }
            guard let data = try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]) else { return "{}" }
            return String(decoding: data, as: UTF8.self)
        }
    }
    private var txnRestore: (() -> Void)?
    private var txnRefusedFrame: UInt64 = 0
    private var txnRecovering = false
    private var txnFailedAttemptMs = 0.0
    private var txnRefusalDiagnostic: [String: Any]?
    /// Release record for the flicker rule. Captured with the snapshot, so a refused frame leaves no record.
    private var txnReleases: [BalloonID: (tick: Int, layer: BalloonLayer)] = [:]
    /// Recovery bookkeeping, deliberately not captured.
    private var txnVetoCount: [BalloonID: Int] = [:]
    private var txnRecoveryTicks: [Int] = []
    /// Accepted frame: the snapshot is the last owner of the buffers the frame replaced, so dropping it frees them
    /// (60-85 us). On: that free runs on a serial utility queue, at most 4 pending (else on this thread).
    /// Safe because nothing a snapshot owns has a deinit with work (README Fix round 1) and ARC is atomic.
    public static var transactionalBackgroundDrop = true
    private final class TxnDropBox: @unchecked Sendable { var restore: (() -> Void)?; init(_ r: (() -> Void)?) { restore = r } }
    private static let txnDropQueue = DispatchQueue(label: "BalloonCore.transactionalDrop", qos: .utility)
    private static let txnDropSlots = DispatchSemaphore(value: 4)
    /// Runs `body` (the `advance` call of `stepOwned`) with a pre-frame snapshot when the flag is on.
    private func txnGuardedAdvance(_ body: () throws -> Void) throws {
        guard transactionalFrames, !txnRecovering, !provenanceStepInProgress, ownedFailure == nil else {
            try body(); return
        }
        var restore: (() -> Void)? = transactionalCapture()
        var frameBefore = provenanceAttemptedFrame
        let t0 = DispatchTime.now().uptimeNanoseconds
        windowSweepHitBodies.removeAll(keepingCapacity: true)
        windowSweepCarryRetry = false
        defer { windowSweepCarryRetry = false }
        while true {
            do {
                try body()
                if PhysicsWorld.windowSweepCarry == 1, PhysicsWorld.windowSweepCarryOnBackoff, !windowSweepCarryRetry,
                   let restore, windowSweepBackedOff {
                    restore()
                    windowSweepCarryRetry = true
                    windowSweepCarryRetries += 1
                    frameBefore = provenanceAttemptedFrame
                    continue
                }
                txnRestore = nil; txnRefusalDiagnostic = nil   // a dropped refused frame's kept JSON is stale now
                if PhysicsWorld.transactionalBackgroundDrop, PhysicsWorld.txnDropSlots.wait(timeout: .now()) == .success {
                    let box = TxnDropBox(restore); restore = nil
                    PhysicsWorld.txnDropQueue.async { box.restore = nil; PhysicsWorld.txnDropSlots.signal() }
                }
                return
            } catch {
                // A preflight throw (before the frame id moves) changed nothing: nothing to roll back.
                let refused = provenanceAttemptedFrame != frameBefore && lastRefusal?.frame == provenanceAttemptedFrame
                // A window sweep crossed a balloon in this refused frame: re-step it once from the
                // same pre-frame state with the sweep carry (`windowSweepCarry` 1).
                if refused, PhysicsWorld.windowSweepCarry == 1, !windowSweepCarryRetry,
                   !windowSweepHitBodies.isEmpty, let restore {
                    restore()
                    windowSweepCarryRetry = true
                    windowSweepCarryRetries += 1
                    frameBefore = provenanceAttemptedFrame
                    continue
                }
                txnRestore = refused ? restore : nil
                txnRefusedFrame = refused ? provenanceAttemptedFrame : 0
                txnFailedAttemptMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
                throw error
            }
        }
    }
    /// Frames re-stepped with the window sweep carry (diagnostics; `windowSweepCarry` 1).
    public private(set) var windowSweepCarryRetries = 0
    /// Owned catch: typed refusal for every owned refusal.
    private func txnNoteRefusal(_ reason: String) {
        lastRefusal = FrameRefusal(bodyID: provenanceBodyID, phase: provenancePhase, reason: reason,
                                   frame: provenanceAttemptedFrame, tick: tick)
        txnRefusalDiagnostic = nil
    }
    /// Owned catch: with the flag on keep the full JSON in memory and write one line; false = write it as before.
    private func txnKeepRefusal(_ diagnostic: [String: Any]) -> Bool {
        guard transactionalFrames else { return false }
        var full = diagnostic
        full["worldAttemptedFrame"] = String(provenanceAttemptedFrame)
        txnRefusalDiagnostic = full
        let line: [String: Any] = ["event": "r141-recoverable-refusal", "frame": String(provenanceAttemptedFrame),
            "bodyID": provenanceBodyID ?? -1, "phase": provenancePhase, "reason": lastRefusal?.reason ?? ""]
        if let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) {
            FileHandle.standardError.write(data); FileHandle.standardError.write(Data([10]))
        }
        return true
    }
    /// Writes the kept full `r141-mixed-first-refusal` JSON (flag on) once. False when none is kept.
    @discardableResult public func emitRefusalDiagnostic() -> Bool {
        provenanceExecutionLock.lock(); defer { provenanceExecutionLock.unlock() }
        guard let diagnostic = txnRefusalDiagnostic else { return false }
        txnRefusalDiagnostic = nil
        guard let data = try? JSONSerialization.data(withJSONObject: diagnostic, options: [.sortedKeys]) else { return false }
        FileHandle.standardError.write(data); FileHandle.standardError.write(Data([10]))
        return true
    }
    /// Restores the pre-frame state of the last refused `stepOwned` (flag on): clears the world latch, the bodies'
    /// quarantine, failure reasons, pending entries and ledgers, because they are all captured members.
    /// The snapshot is kept until the next accepted frame, so calling this again is harmless.
    @discardableResult public func rollbackRefusedFrame() -> Bool {
        provenanceExecutionLock.lock(); defer { provenanceExecutionLock.unlock() }
        guard !provenanceStepInProgress, let restore = txnRestore else { return false }
        restore()
        return true
    }
    /// Why `forceRetreat` would refuse this ball now (nil = eligible).
    private func txnRetreatIneligible(_ b: BalloonInstance) -> String? {
        if !canRetreat { return "retreat_switches_off" }
        if b.isRemoving { return "removing" }
        if pins[b.id] != nil { return "pinned" }
        if b.retreatDisabled { return "retreat_disabled" }
        if b.retreat.isRetreated { return "already_retreated" }
        if b.layerIsExplicit { return "explicit_layer" }
        if b.layer != .normal { return "layer_" + b.layer.rawValue }
        return nil
    }
    /// Retreats a normal-layer ball now (A1 D.1.2), as a crush retreat: dwell-gated, geometric release.
    /// `layer` overrides the draw when its switch is on. Returns the layer used, nil when ineligible.
    @discardableResult public func forceRetreat(_ id: BalloonID, layer: BalloonLayer? = nil) -> BalloonLayer? {
        provenanceExecutionLock.lock(); defer { provenanceExecutionLock.unlock() }
        guard !provenanceStepInProgress, let b = instance(id), txnRetreatIneligible(b) == nil else { return nil }
        b.retreat.forceRetreat(blockers: [], crowded: false, crushed: true,
                               speedLimitSeconds: PhysicsWorld.retreatSpeedLimitSeconds)
        let allowed = layer.map { ($0 == .front && settings.retreatFrontEnabled) || ($0 == .behind && settings.retreatBehindEnabled) } ?? false
        b.layer = allowed ? layer! : retreatLayer(for: b)
        b.layerIsExplicit = false
        b.retreatEnteredTick = tick
        // An owned body refuses writes outside a frame; endFrame applies the same limit while the speed limit runs.
        if b.body.runtimeBackend != .ownedProduction { limitRetreatSpeed(b) }
        return b.layer
    }
    /// Dwell-gated release (crushed, covered, squeeze) of a retreated ball waits `seconds` more from now.
    @discardableResult public func extendRetreatDwell(_ id: BalloonID, seconds: Double) -> Bool {
        provenanceExecutionLock.lock(); defer { provenanceExecutionLock.unlock() }
        guard !provenanceStepInProgress, seconds.isFinite, seconds > 0, let b = instance(id), b.retreat.isRetreated else { return false }
        b.retreat.extendDwell(seconds: seconds)
        return true
    }
    /// endFrame release: peer check (static flag) and the flicker-rule release record (flag on only).
    private func txnReturnToNormal(_ b: BalloonInstance, _ saved: RetreatStateMachine) {
        if PhysicsWorld.releasePeerCheckEnabled && releaseBlockedByNormalPeer(b) {
            b.retreat = saved   // stays retreated, rechecked next frame, never released anyway after a timeout
            return
        }
        if releaseBlockedByWindowCut(b) {
            b.retreat = saved   // the same hold: rechecked next frame, no timeout
            return
        }
        let layer = b.layer
        returnToNormal(b)
        if transactionalFrames {
            if txnReleases.count > 16 { txnReleases = txnReleases.filter { tick - $0.value.tick <= 60 } }
            txnReleases[b.id] = (tick, layer)
        }
    }
    /// Return gate on the outline's actual cut (option, 0 = off, the default): a retreated balloon whose release
    /// criterion has passed still waits, frame by frame and without a timeout, while the normal-layer windows would cut
    /// its current outline deeper than this share of its free width (`retreatReturnCut`).
    ///
    /// The release criteria measure windows against the bounding box (covered: box coverage below 0.75 by default;
    /// squeeze 0.30 and crush 0.25 overlap of the box's safety zone). A box can pass while the material is still deep in
    /// a window: a Bunny tipping over under a static covering window passes coverage 0.744 with 205 vertices inside and
    /// its deepest vertex 181 mm from every edge. Back on the normal layer, the entry ramp scales the pointwise window
    /// projection over 0.35 s, which resolves a shallow cut; a deep one is pulled back by the material every substep,
    /// so the body stays in, and the frame the ramp completes moves the deep vertices up to 184 mm at once: area 0.541
    /// and a 132 mm jump, then about 5 m/s away (R15 「退避恢复不把球突然弹开」). The same release under a slowly
    /// receding window lifts the body back into it and covers it again, a layer change every 1 to 2 s.
    /// This waits until the cut is one the entry ramp resolves (2026-11-27 「条件解除且安全时返回普通层」); every
    /// release path passes here, the criteria themselves are unchanged.
    /// The alternative to `retreatReturnExtrusion` (wait instead of easing out); off (the extrusion is on since
    /// 2026-12-06). Measured, with the extrusion off, at
    /// 0.5 (probe knob `rcut`): the deep covers return once the window has moved on (Bunny 6.8, Donut 4.2, Round 9.1
    /// mm/frame²), but every covered release, which passes at a cut of about 0.74, waits too, and the two-window squeeze
    /// returns at a 0.25 cut and still pops (23.8). Note the cut alone does not separate the pops from clean returns:
    /// one-sided covers returning cleanly read the same 0.7 the Bunny reads.
    public static var retreatReturnMaxCut: Double = 0

    /// Diagnosis: `retreatReturnCut` of a live balloon (nil when absent).
    public func diagnosticRetreatReturnCut(_ id: BalloonID) -> Double? {
        instance(id).map(retreatReturnCut)
    }
    private func releaseBlockedByWindowCut(_ b: BalloonInstance) -> Bool {
        let limit = PhysicsWorld.retreatReturnMaxCut
        return limit > 0 && retreatReturnCut(b) > limit
    }

    /// How far the body would still have to travel out of the normal-layer windows it overlaps if it returned now, as a
    /// share of its free width along that travel (`goalWidth`): per merged window region (`numericalMergedWindowRegions`,
    /// the connected-window simplification coverage and contact share), the shortest move of its vertices inside the
    /// region past one region side that has display room (`prepareCoveredWindowRecovery`'s room); the largest over
    /// regions. 0 when no vertex is inside a normal-layer window, infinity when a region has no side with room.
    func retreatReturnCut(_ b: BalloonInstance) -> Double {
        let points = b.body.solverPositions
        let walls = wallsFor(b)
        let normals = [Vector2(x: -1, y: 0), Vector2(x: 1, y: 0), Vector2(x: 0, y: -1), Vector2(x: 0, y: 1)]
        var widths: [Double?] = [nil, nil, nil, nil]
        var cut = 0.0
        for region in numericalMergedWindowRegions where region.frame.intersects(b.body.solverBoundingBox) {
            let inside = points.filter { p in
                region.memberFrames.contains { p.x > $0.minX && p.x < $0.maxX && p.y > $0.minY && p.y < $0.maxY }
            }
            guard !inside.isEmpty else { continue }
            let f = region.frame
            let offsets = [-f.minX, f.maxX, -f.minY, f.maxY]
            var best = Double.infinity
            for side in 0..<4 {
                let n = normals[side]
                let room = walls.filter { $0.normal == n * -1 }.map { -$0.offset - offsets[side] }.min() ?? .infinity
                guard room > 0 else { continue }
                if widths[side] == nil { widths[side] = b.body.goalWidth(along: n) }
                let travel = inside.reduce(0.0) { Swift.max($0, offsets[side] - $1.dot(n)) }
                best = Swift.min(best, travel / Swift.max(widths[side]!, 1e-9))
            }
            cut = Swift.max(cut, best)
        }
        return cut
    }

    /// True when b's boundary crosses or lies inside a non-removing normal-layer peer (bbox plus safety margin first).
    private func releaseBlockedByNormalPeer(_ b: BalloonInstance) -> Bool {
        let box = b.body.solverBoundingBox.expanded(by: RetreatStateMachine.safetyMargin)
        let a = b.body.solverPositions
        func inside(_ p: Vector2, _ body: SoftBalloon) -> Bool {
            var hit = false
            for loop in body.loopRanges where pointInPolygon(p, body.solverPositions, Array(loop.start..<(loop.start + loop.count))) {
                hit.toggle()
            }
            return hit
        }
        for other in balloons where other.id != b.id && !other.isRemoving && other.layer == .normal &&
            box.intersects(other.body.solverBoundingBox) {
            let c = other.body.solverPositions
            if a.contains(where: { inside($0, other.body) }) || c.contains(where: { inside($0, b.body) }) { return true }
            for i in a.indices { for j in c.indices {
                let aa = a[i], az = a[b.body.nextVertex[i]], ca = c[j], cz = c[other.body.nextVertex[j]]
                if (az - aa).cross(ca - aa) * (az - aa).cross(cz - aa) < 0 &&
                    (cz - ca).cross(aa - ca) * (cz - ca).cross(az - ca) < 0 { return true }
            }}
        }
        return false
    }
    private func txnIsHeld(_ id: BalloonID) -> Bool { grab?.balloonID == id || drag?.id == id }
    /// Partner rule: nearest eligible, unheld normal-layer peer whose boundary is within 0.03 m.
    private func txnPartner(_ b: BalloonInstance, skip: [BalloonID]) -> BalloonID? {
        let a = b.body.solverPositions
        let box = b.body.solverBoundingBox.expanded(by: 0.03)
        var best: (id: BalloonID, d2: Double)?
        for o in balloons where o.id != b.id && !skip.contains(o.id) && !txnIsHeld(o.id) &&
            txnRetreatIneligible(o) == nil && box.intersects(o.body.solverBoundingBox) {
            var d2 = Double.infinity
            for p in o.body.solverPositions { for q in a { d2 = Swift.min(d2, (p - q).lengthSquared) } }
            if d2 < 0.03 * 0.03 && (best == nil || d2 < best!.d2) { best = (o.id, d2) }
        }
        return best?.id
    }
    private struct TxnHold { var grab = false, drag = false, surface = false }
    /// Drop-grab at the snapshot: end b's grab, drag, inflate hold (puff) and surface force (no throw velocity);
    /// the App ends its side.
    private func txnDropHold(_ id: BalloonID) -> TxnHold {
        var held = TxnHold()
        if grab?.balloonID == id { held.grab = true; restoreGrabPromotedLayer(id); grab = nil }
        if drag?.id == id { held.drag = true; drag = nil }
        if inflateHold?.id == id { inflateHold = nil }   // the puff of this hold (InputRouter mouseDown)
        if surfaceForce?.balloonID == id { held.surface = true }
        return held
    }
    /// The re-step commands without the dropped hold; the surface force ends inside the frame (owned writes).
    private func txnWithoutHold(_ commands: [WorldCommand], _ id: BalloonID, _ held: TxnHold)
        -> (commands: [WorldCommand], originalIndices: [Int?]) {
        // Moves and ends have no body ID. A surviving begin starts a new
        // interaction in its command family, even within the refused batch.
        var suppressed = held
        let kept = commands.enumerated().filter { _, c in
            switch c {
            case .grabBegin(let other, _):
                suppressed.grab = other == id
                return !suppressed.grab
            case .dragBegin(let other, _):
                suppressed.drag = other == id
                return !suppressed.drag
            case .surfaceForceBegin(let other, _, _, _):
                suppressed.surface = other == id
                return !suppressed.surface
            case .inflateHoldBegin(let other, _, _): return other != id   // InputRouter re-sends it with every move
            case .grabMove, .grabEnd: return !suppressed.grab
            case .dragMove, .dragEnd: return !suppressed.drag
            case .surfaceForceMove, .surfaceForceSet, .surfaceForceEnd: return !suppressed.surface
            default: return true
            }
        }
        // Keep the caller's command identities: filtering (and the synthetic surface end)
        // changes replay positions, but pressureGrabDidApply is keyed by the original input.
        let replay = kept.map { $0.element }
        let indices = kept.map { Optional($0.offset) }
        return held.surface ? ([.surfaceForceEnd] + replay, [nil] + indices) : (replay, indices)
    }
    private struct TxnForce { let id: BalloonID; var layer: BalloonLayer?; var how: String; let cause: BalloonID; let extra: Double }
    /// The recovery policy (README section 3), called after `stepOwned` threw with the flag on, with the refused
    /// frame's inputs. `frame` non-nil: use it as if `stepOwned` had returned it. nil and `event.outcome` a pause
    /// reason (`event.rolledBack`): the world holds the last accepted state, unlatched, and keeps the full refusal
    /// JSON (`emitRefusalDiagnostic`); drop the frame or pause. nil and "not_recoverable": nothing was changed;
    /// handle the error as before.
    public func recoverRefusedFrame(realElapsed: Double, obstacles: ObstacleSnapshot, commands: [WorldCommand],
                                    substepsPerFrame: Int? = nil) -> (frame: OwnedWorldFrame?, event: RefusalRecoveryEvent) {
        provenanceExecutionLock.lock(); defer { provenanceExecutionLock.unlock() }
        let t0 = DispatchTime.now().uptimeNanoseconds
        var event = RefusalRecoveryEvent()
        func ms(_ since: UInt64) -> Double { Double(DispatchTime.now().uptimeNanoseconds - since) / 1e6 }
        guard transactionalFrames, !provenanceStepInProgress, let restore = txnRestore, let first = lastRefusal,
              first.frame == txnRefusedFrame else {
            event.outcome = "not_recoverable"; return (nil, event)
        }
        event.frame = first.frame; event.firstBodyID = first.bodyID; event.reason = first.reason; event.phase = first.phase
        event.refusals = [first]; event.failedAttemptMs = txnFailedAttemptMs
        let firstDiagnostic = txnRefusalDiagnostic
        txnRecovering = true; defer { txnRecovering = false }
        var forces: [TxnForce] = [], altTried = Set<BalloonID>()
        var dropID: BalloonID?, dropHeld = TxnHold()
        func rollback() { let t = DispatchTime.now().uptimeNanoseconds; restore(); event.rollbackMs += ms(t) }
        func finish(_ outcome: String) -> (frame: OwnedWorldFrame?, event: RefusalRecoveryEvent) {
            event.forced = forces.compactMap { f in
                f.layer.map { RefusalRecoveryEvent.Forced(id: f.id, layer: $0, how: f.how, cause: f.cause, extraDwell: f.extra) }
            }
            event.outcome = outcome; event.hitchMs = event.failedAttemptMs + ms(t0)
            return (nil, event)
        }
        // Not recovered, but rolled back: the world holds the last accepted state and nothing is latched, so the
        // caller can drop this frame and step again, or pause. The full refusal JSON stays kept for the caller.
        func pause(_ why: String) -> (frame: OwnedWorldFrame?, event: RefusalRecoveryEvent) {
            rollback()
            lastRefusal = first; txnRestore = nil
            txnRefusalDiagnostic = firstDiagnostic
            event.rolledBack = true
            return finish(why)
        }
        rollback()
        let tickAtS = tick
        event.tick = tickAtS
        guard let firstID = first.bodyID else { return pause("no_body") }
        guard canRetreat else { return pause("retreat_switches_off") }
        txnRecoveryTicks.removeAll { tickAtS - $0 >= 60 }
        guard txnRecoveryTicks.count < 3 else { return pause("loop_guard_global") }
        let heldAtS = Set(balloons.filter { txnIsHeld($0.id) }.map(\.id))
        // Decides at S how to force the refused ball; applied by `apply`. nil = added, else the pause reason.
        func add(_ id: BalloonID, _ reason: String) -> String? {
            guard forces.count < 3 else { return "loop_guard" }
            guard let b = instance(id) else { return "ineligible_not_in_snapshot" }
            let why = txnRetreatIneligible(b)
            if why == nil, PhysicsWorld.refusalReleaseVetoEnabled, let rel = txnReleases[id],
               tickAtS - rel.tick <= PhysicsWorld.refusalReleaseVetoTicks {
                let n = (txnVetoCount[id] ?? 0) + 1
                txnVetoCount[id] = n
                let extra = Swift.min(8.0, PhysicsWorld.refusalReleaseVetoBaseSeconds * pow(2.0, Double(n - 1)))
                let layer: BalloonLayer = heldAtS.contains(id) && settings.retreatFrontEnabled ? .front : rel.layer
                forces.append(TxnForce(id: id, layer: layer, how: "veto", cause: id, extra: extra)); return nil
            }
            if why == nil { forces.append(TxnForce(id: id, layer: nil, how: "retreat", cause: id, extra: 0)); return nil }
            // Partner rule (A1 D.6), any ineligible ball. Contact is same-layer only, so a partner of a front or behind
            // ball goes to the other side; the retreat draw could put it on b's layer.
            if reason.contains("world_balloon_endpoint_penetration"), let p = txnPartner(b, skip: forces.map(\.id)) {
                let away: BalloonLayer? = b.layer == .front ? .behind : b.layer == .behind ? .front : nil
                forces.append(TxnForce(id: p, layer: away, how: "partner", cause: id, extra: 0)); return nil
            }
            // A held ball may already have retreated before this refused frame.
            // It cannot be forceRetreated again, but the existing no-throw hold
            // cancellation remains applicable. Reuse the same filtered re-step
            // and receipt path; do not move an explicit/pinned/disabled body.
            if why == "already_retreated", heldAtS.contains(id), dropID == nil {
                dropID = id
                return nil
            }
            return "ineligible_" + (why ?? "unknown")
        }
        // At S: drop the hold, then force every ball in order; the first draw of each layer is pinned.
        func apply() -> String? {
            if let dropID { dropHeld = txnDropHold(dropID) }
            for k in forces.indices {
                guard let used = forceRetreat(forces[k].id, layer: forces[k].layer) else { return "reapply_failed" }
                instance(forces[k].id)?.retreat.enteredByRefusalRecovery = true
                forces[k].layer = used
                if forces[k].extra > 0 { extendRetreatDwell(forces[k].id, seconds: forces[k].extra) }
            }
            return nil
        }
        if let stop = add(firstID, first.reason) { return pause(stop) }
        while true {
            guard event.reSteps < 8 else { return pause("loop_guard") }
            if let stop = apply() { return pause(stop) }
            let replay = dropID.map { txnWithoutHold(commands, $0, dropHeld) }
                ?? (commands: commands, originalIndices: commands.indices.map { Optional($0) })
            let frameBefore = provenanceAttemptedFrame
            let ts = DispatchTime.now().uptimeNanoseconds
            event.reSteps += 1
            var output: OwnedWorldFrame?
            do {
                let originalPressureCallback = pressureGrabDidApply
                defer { pressureGrabDidApply = originalPressureCallback }
                if let originalPressureCallback {
                    pressureGrabDidApply = { index, id, lease in
                        if let originalIndex = replay.originalIndices[index] {
                            originalPressureCallback(originalIndex, id, lease)
                        }
                    }
                }
                if let substepsPerFrame {
                    output = try stepOwned(realElapsed: realElapsed, obstacles: obstacles, commands: replay.commands,
                                           substepsPerFrame: substepsPerFrame)
                } else {
                    output = try stepOwned(realElapsed: realElapsed, obstacles: obstacles, commands: replay.commands)
                }
            } catch {}
            event.reStepMs += ms(ts)
            if let output {
                txnRestore = nil; txnRefusalDiagnostic = nil
                txnRecoveryTicks.append(tickAtS)
                event.droppedGrab = dropID
                var result = finish("recovered")
                result.frame = output
                return result
            }
            guard provenanceAttemptedFrame != frameBefore, let again = lastRefusal, again.frame == provenanceAttemptedFrame
            else { return pause("re_step_error") }
            event.refusals.append(again)
            rollback()
            guard let nb = again.bodyID else { return pause("repeat_no_body") }
            if let k = forces.firstIndex(where: { $0.id == nb }) {
                let cur = forces[k].layer ?? .normal, alt: BalloonLayer = cur == .front ? .behind : .front
                // A partner never goes onto its cause ball's layer (the contact the partner rule removed).
                let onCause = forces[k].how == "partner" && instance(forces[k].cause)?.layer == alt
                if !altTried.contains(nb), cur != .normal, !heldAtS.contains(nb), !onCause,
                   settings.retreatFrontEnabled, settings.retreatBehindEnabled {
                    altTried.insert(nb); forces[k].layer = alt; forces[k].how = "alt"; continue
                }
                if heldAtS.contains(nb), dropID == nil, cur == .front, settings.retreatBehindEnabled {
                    dropID = nb; altTried.insert(nb); forces[k].layer = .behind; forces[k].how = "drop"; continue
                }
                return pause(forces[k].how == "veto" ? "veto_refused_again" : forces[k].how == "alt" ? "alt_refused_again" : "repeat")
            }
            if let stop = add(nb, again.reason) { return pause(stop) }
        }
    }
    // END transactional frames
}

#if DEBUG
extension PhysicsWorld.RestoreState: Equatable {}
#endif

// MARK: - One-shot fresh-World diagnostic fluid startup
extension PhysicsWorld {
    private struct FluidStartupContext {
        let capability: OrdinaryFluidStartupCapability
        let constructorSettings: PhysicsSettings
        var phase: OrdinaryFluidStartupState = .setup
        var setupCount = 0
        var setupStage = 0
        var setupSettings = false
        var setupShapes: Set<BalloonShape> = []
        var setupGas = false
        var setupFence = false
        var batch: Ordinary1xBirthBatch?
        var expectedConnectionCount = 0
        var connectionRevision: UInt64?
        var connectionCommands: [WorldCommand] = []
        var connectionPublication: UInt64 = 0
        var connectionWitnesses: [FluidConnectionWitness] = []
    }
    private struct FluidConnectionWitness {
        var rope: RubberBand?
        var beads: [Vector2] = []
        var sharedMembers: [BalloonID] = []
        var sharedPosition: Vector2 = .zero
        var sharedMass: Double = 0
        var sharedSpeed: Double = 0
        var sharedMerged = false
    }

    /// Read on the World owner thread and publish as a value under the App lock.
    public var ordinaryMaterialCommandState: OrdinaryMaterialCommandAdmission.State {
        var selected = Set<BalloonShape>()
        var descriptors: [BalloonShape: OrdinaryMaterialArchive] = [:]
        for (shape, policy) in birthMaterialPolicies {
            if case let .authenticatedLocalNeck(recipe) = policy { selected.insert(shape); descriptors[shape] = recipe.archiveIdentity }
        }
        let targets = balloons.map { b in OrdinaryMaterialCommandAdmission.Target(id: b.id, shape: b.shape,
            material: {
                return b.body.localNeckMaterialIdentity != nil
            }(), capturedDefault: b.neckSoftnessDefault,
            override: b.neckSoftnessOverride, sizeScale: b.sizeScale, multiplier: b.sizeMultiplier, removing: b.isRemoving, descriptor: {
                return b.body.ordinaryMaterialArchive
            }()) }
        func projectBirth(_ request: QueuedBirth) -> OrdinaryMaterialCommandAdmission.Birth { OrdinaryMaterialCommandAdmission.Birth(shape: request.0,
            material: request.3.map { $0.origin == .archive ? $0.ordinaryMaterialArchive != nil : selected.contains(request.0) } ?? selected.contains(request.0),
            capturedDefault: request.3?.neckSoftnessDefault, override: request.3?.neckSoftnessOverride,
            sizeScale: request.3?.sizeScale, multiplier: request.3?.sizeMultiplier ?? 1,
            descriptor: request.3.map { $0.origin == .archive ? $0.ordinaryMaterialArchive : descriptors[request.0] } ?? descriptors[request.0]) }
        var state = OrdinaryMaterialCommandAdmission.State(settings: settings, targets: targets,
            pending: spawnQueue.map(projectBirth), materialShapes: selected, currentSoftness: environment.softness.value, materialDescriptors: descriptors)
        state.staged=ordinaryStagingRequests.map(projectBirth); state.stagingBatch=ordinaryStagingBatch
        state.stagingConnectionRevision=ordinaryStagingConnections?.revision; state.stagingInvalid=ordinaryStagingInvalid
        state.appliedRevision=ordinaryAppliedCommandRevision; state.discardedRevision=ordinaryDiscardedBatchRevision
        return state
    }

    private func requireFluidProfile() throws {
        throw OrdinaryFluidStartupFailure(reason: "fluid_startup_profile_disabled")
    }

    public func makeOrdinaryFluidStartupCapability() throws -> OrdinaryFluidStartupCapability {
        provenanceExecutionLock.lock()
        defer { provenanceExecutionLock.unlock() }
        try requireFluidProfile()
        guard fluidStartupContext == nil, !provenanceStepInProgress,
              firstProvenanceFrameFailure == nil, provenanceReentryFailure == nil,
              provenanceAttemptedFrame == 0, provenanceFrameBodies.isEmpty,
              nextID == 1, tick == 0, simTime == 0, !isPaused,
              balloons.isEmpty, spawnQueue.isEmpty, meshes.isEmpty,
              ordinaryAppliedCommandRevision == 0, ordinaryPublication == 0,
              ordinaryStagingBatch == nil, ordinaryStagingRequests.isEmpty, !ordinaryStagingInvalid,
              ordinaryDiscardedBatchRevision == nil, ordinaryActiveProgress == nil,
              ordinaryPublishedProgress == nil, ordinaryStagingConnections == nil,
              ordinaryConnectionReceipt == nil, rubberBands.isEmpty, sharedNodes.isEmpty,
              chains.isEmpty, nextBandID == 1, grab == nil, drag == nil, surfaceForce == nil,
              pins.isEmpty, inflateHold == nil, lastGrabTarget == nil,
              lastSeenWindowFrames.isEmpty else {
            throw OrdinaryFluidStartupFailure(reason: "fluid_startup_requires_unused_world")
        }
        let capability = OrdinaryFluidStartupCapability(world: ordinaryWorldEpoch)
        fluidStartupContext = FluidStartupContext(capability: capability, constructorSettings: settings)
        return capability
    }

    private func fluidRestoreRequest(_ command: WorldCommand) -> QueuedBirth? {
        guard case let .restoreBalloon(shape, color, position, fill, species, tied, autoInflating,
            layer, decor, explicit, retreatDisabled, softnessOverride, softnessDefault, scale,
            multiplier, gas, material, fluid) = command else { return nil }
        return (shape, color, decor, RestoreState(position: position, fill: fill, species: species,
            tied: tied, autoInflating: autoInflating, layer: layer, layerIsExplicit: explicit,
            retreatDisabled: retreatDisabled, neckSoftnessOverride: softnessOverride,
            neckSoftnessDefault: softnessDefault, sizeScale: scale, sizeMultiplier: multiplier,
            ordinaryGasArchive: gas, ordinaryMaterialArchive: material, ordinaryFluidArchive: fluid))
    }

    /// Returns a prospective state only. Assign it after every check succeeds.
    private func preflightFluidStartup(commands: [WorldCommand], control: OrdinaryFluidStartupControl?,
                                       obstacles: ObstacleSnapshot) throws -> FluidStartupContext? {
        func refuse(_ reason: String) throws -> Never { throw OrdinaryFluidStartupFailure(reason: reason) }
        let containsFluid = commands.contains { fluidRestoreRequest($0)?.3?.ordinaryFluidArchive != nil }
        guard var context = fluidStartupContext else {
            if containsFluid || control != nil { try refuse("fluid_requires_fresh_capability") }
            return nil
        }
        if context.phase == .completed {
            if containsFluid || control != nil { try refuse("fluid_startup_already_consumed") }
            return context
        }
        try requireFluidProfile()
        guard context.phase != .failed, settings == context.constructorSettings else {
            try refuse("fluid_startup_failed_or_settings_changed")
        }
        func matching(_ capability: OrdinaryFluidStartupCapability) -> Bool {
            capability.world == ordinaryWorldEpoch && capability.nonce == context.capability.nonce
        }
        switch control {
        case nil:
            if context.phase != .setup {
                guard commands.isEmpty else { try refuse("fluid_held_commands") }
                return context
            }
            guard commands.count <= 10 - context.setupCount else { try refuse("fluid_setup_count") }
            for command in commands {
                switch command {
                case let .applySettings(value):
                    guard context.setupStage == 0, !context.setupSettings,
                          value == context.constructorSettings, value.customGases.isEmpty,
                          value.gasMolarMass.isEmpty else { try refuse("fluid_setup_settings") }
                    context.setupSettings = true
                case let .registerMesh(asset):
                    guard context.setupStage <= 1, let shape = BalloonShape(rawValue: asset.shape),
                          context.setupShapes.insert(shape).inserted else { try refuse("fluid_setup_mesh") }
                    context.setupStage = 1
                case let .setNextGas(species):
                    guard context.setupStage <= 2, !context.setupGas,
                          Ordinary1xFluidArchive.fixedGasSpeciesIDs.contains(species.rawValue)
                            || species.rawValue == Ordinary1xFluidArchive.fixedLiquidSpeciesID else {
                        try refuse("fluid_setup_species")
                    }
                    context.setupGas = true; context.setupStage = 2
                case let .ordinaryCommandFence(revision):
                    guard !context.setupFence, revision > ordinaryAppliedCommandRevision else {
                        try refuse("fluid_setup_fence")
                    }
                    context.setupFence = true; context.setupStage = 3
                default: try refuse("fluid_setup_command")
                }
                context.setupCount += 1
            }
        case let .begin(capability, batch, expectedConnections):
            guard matching(capability), context.phase == .setup,
                  batch.purpose == .archive, batch.replaceAll,
                  (0...200).contains(batch.requestedCount), batch.requestedCount <= settings.maxBalloonCount,
                  (0...4096).contains(expectedConnections), batch.revision > ordinaryAppliedCommandRevision,
                  commands.count == batch.requestedCount + 2,
                  commands.first == .ordinaryBeginBirthBatch(batch),
                  commands.last == .ordinaryCommandFence(revision: batch.revision),
                  balloons.isEmpty, spawnQueue.isEmpty, ordinaryStagingBatch == nil,
                  ordinaryActiveProgress == nil, ordinaryPublishedProgress == nil,
                  ordinaryStagingRequests.isEmpty, ordinaryStagingConnections == nil,
                  ordinaryConnectionReceipt == nil, rubberBands.isEmpty, sharedNodes.isEmpty else {
                try refuse("fluid_begin_envelope")
            }
            var requests: [QueuedBirth] = []
            var rampTotal = 0
            for command in commands.dropFirst().dropLast() {
                guard let request = fluidRestoreRequest(command), let state = request.3,
                      let fluid = state.ordinaryFluidArchive, state.ordinaryGasArchive == nil,
                      meshes[request.0] != nil, state.position.x.isFinite, state.position.y.isFinite,
                      state.fill.isFinite, (0...1e6).contains(state.fill),
                      Ordinary1xFluidArchive.fixedGasSpeciesIDs.contains(state.species.rawValue)
                        || state.species.rawValue == Ordinary1xFluidArchive.fixedLiquidSpeciesID,
                      state.autoInflating == fluid.autoInflateEnabled,
                      let scale = state.sizeScale, let multiplier = state.sizeMultiplier,
                      Ordinary1xSizeContract.admits(scale: scale, multiplier: multiplier),
                      let softness = state.neckSoftnessDefault, softness.isFinite, (0...100).contains(softness),
                      state.neckSoftnessOverride.map({ $0.isFinite && (0...100).contains($0) }) ?? true else {
                    try refuse("fluid_restore_metadata")
                }
                try fluid.validate()
                for queue in fluid.pendingByRegion {
                    guard queue.count <= 65_536 - rampTotal else { try refuse("fluid_world_ramp_limit") }
                    rampTotal += queue.count
                }
                _ = try validateMaterialBirth(shape: request.0, sizeScale: scale, restore: state)
                requests.append(request)
            }
            // All immutable identity and count checks precede temporary topology construction.
            for request in requests {
                let state = request.3!
                let policy = try validateMaterialBirth(shape: request.0, sizeScale: state.sizeScale!, restore: state)
                let (_, gas) = try makeBodyGas(shape: request.0, sizeScale: state.sizeScale!, law: law,
                    initialSpecies: nextGas.isLiquid ? .air : nextGas, materialPolicy: policy, observeConstruction: false, selectDryReference: false)
                try state.ordinaryFluidArchive!.validate(regionCount: gas.mixtures.count, actualChambers: gas.chamberIndices)
            }
            context.batch = batch; context.expectedConnectionCount = expectedConnections
            context.phase = .restoring
        case let .connections(capability, revision):
            guard matching(capability), context.phase == .awaitingConnections,
                  revision > ordinaryAppliedCommandRevision, context.connectionRevision == nil,
                  commands.count == context.expectedConnectionCount + 2,
                  commands.first == .ordinaryBeginConnectionBatch(revision: revision, requestedCount: context.expectedConnectionCount),
                  commands.last == .ordinaryCommandFence(revision: revision) else {
                try refuse("fluid_connection_envelope")
            }
            let ids = Set(try fluidBirthIDs(context))
            let links = Array(commands.dropFirst().dropLast())
            try validateFluidConnectionRequests(links, ids: ids, obstacles: obstacles)
            context.connectionWitnesses = try makeFluidConnectionWitnesses(links, obstacles: obstacles)
            context.connectionCommands = links; context.connectionRevision = revision
            context.connectionPublication = ordinaryPublication
            context.phase = .awaitingCompletion
        case let .complete(capability, revision, ids, connectionRevision):
            guard matching(capability), context.phase == .awaitingCompletion, commands.isEmpty,
                  context.batch?.revision == revision, try fluidBirthIDs(context) == ids,
                  context.connectionRevision == connectionRevision else { try refuse("fluid_completion_identity") }
            try verifyFluidConnections(context, obstacles: obstacles)
        }
        return context
    }

    private func fluidBirthIDs(_ context: FluidStartupContext) throws -> [BalloonID] {
        guard let batch = context.batch, let progress = ordinaryPublishedProgress,
              progress.batch == batch, progress.phase == .succeeded, progress.retiredIDs.isEmpty,
              let completion = progress.completedPublication,
              completion >= progress.appliedPublication, completion <= ordinaryPublication,
              progress.results.count == batch.requestedCount,
              Set(progress.results.map(\.ordinal)) == Set(0..<batch.requestedCount),
              Set(progress.results.map(\.id)).count == batch.requestedCount,
              Set(balloons.map(\.id)) == Set(progress.results.map(\.id)),
              balloons.allSatisfy({ !$0.isRemoving }), spawnQueue.isEmpty,
              ordinaryStagingBatch == nil, ordinaryStagingRequests.isEmpty,
              ordinaryStagingConnections == nil else {
            throw OrdinaryFluidStartupFailure(reason: "fluid_birth_receipt")
        }
        return progress.results.sorted { $0.ordinal < $1.ordinal }.map(\.id)
    }

    private func validateFluidConnectionRequests(_ commands: [WorldCommand], ids: Set<BalloonID>,
                                                  obstacles: ObstacleSnapshot) throws {
        let disconnecting = Set(ObstacleSnapshot.disconnectingWindowIDs(
            presentWindowIDs: Set(obstacles.windows.map(\.id)), events: obstacles.windowLifecycleEvents,
            removedWindowIDs: obstacles.removedWindowIDs))
        var shared: Set<BalloonID> = []
        for command in commands {
            let valid: Bool
            switch command {
            case let .connect(a, b): valid = a != b && ids.contains(a) && ids.contains(b)
            case let .connectToWindow(id, window, point):
                valid = ids.contains(id) && point.x.isFinite && point.y.isFinite
                    && !disconnecting.contains(window) && obstacles.windows.contains { $0.id == window }
            case let .connectToWindowEdge(id, window, anchor):
                valid = ids.contains(id) && !disconnecting.contains(window)
                    && obstacles.windows.first(where: { $0.id == window }).flatMap { anchor.point(in: $0.frame) } != nil
            case let .bindForever(members):
                guard (2...200).contains(members.count) else {
                    throw OrdinaryFluidStartupFailure(reason: "fluid_shared_member_count")
                }
                let group = Set(members)
                valid = group.count == members.count
                    && group.isSubset(of: ids) && group.isDisjoint(with: shared)
                shared.formUnion(group)
            default: valid = false
            }
            guard valid else { throw OrdinaryFluidStartupFailure(reason: "fluid_connection_request") }
        }
    }

    private func verifyFluidConnections(_ context: FluidStartupContext, obstacles: ObstacleSnapshot) throws {
        func refuse() throws -> Never { throw OrdinaryFluidStartupFailure(reason: "fluid_connection_receipt_or_objects") }
        if context.expectedConnectionCount == 0 {
            guard context.connectionRevision == nil, ordinaryConnectionReceipt == nil,
                  rubberBands.isEmpty, sharedNodes.isEmpty else { try refuse() }
            return
        }
        try validateFluidConnectionRequests(context.connectionCommands, ids: Set(try fluidBirthIDs(context)), obstacles: obstacles)
        guard let receipt = ordinaryConnectionReceipt, receipt.revision == context.connectionRevision,
              receipt.requestedCount == context.expectedConnectionCount,
              receipt.completedPublication > context.connectionPublication,
              receipt.completedPublication <= ordinaryPublication,
              receipt.results.count == context.expectedConnectionCount,
              context.connectionWitnesses.count == context.expectedConnectionCount,
              Set(receipt.results.map(\.ordinal)) == Set(context.connectionCommands.indices) else { try refuse() }
        var ropes = rubberBands
        var groups = sharedNodes.map { Set($0.members) }
        for (ordinal, command) in context.connectionCommands.enumerated() {
            guard let result = receipt.results.first(where: { $0.ordinal == ordinal }) else { try refuse() }
            let witness = context.connectionWitnesses[ordinal]
            if case let .bindForever(ids) = command {
                guard result.connectionID == nil, result.sharedMembers.map({ Set($0) }) == Set(ids),
                      let index = groups.firstIndex(of: Set(ids)) else { try refuse() }
                let node = sharedNodes.first { Set($0.members) == Set(ids) }!
                let bodies = Dictionary(uniqueKeysWithValues: balloons.map { ($0.id, $0.body) })
                guard node.members == witness.sharedMembers,
                      fluidExact(node.position(balloons: bodies), witness.sharedPosition),
                      node.mass(balloons: bodies).bitPattern == witness.sharedMass.bitPattern,
                      node.maxApproachSpeed.isFinite,
                      node.maxApproachSpeed.bitPattern == witness.sharedSpeed.bitPattern,
                      node.isMerged == witness.sharedMerged else { try refuse() }
                groups.remove(at: index); continue
            }
            guard result.sharedMembers == nil, let id = result.connectionID,
                  let index = ropes.firstIndex(where: { $0.id == id }) else { try refuse() }
            let rope = ropes[index]
            guard let expected = witness.rope, rope == expected,
                  rope.restLength.isFinite, rope.restLength.bitPattern == expected.restLength.bitPattern,
                  let chain = chains[rope.id], chain.beads.count == witness.beads.count,
                  zip(chain.beads, witness.beads).allSatisfy({ fluidExact($0, $1) }) else { try refuse() }
            if case let .window(_, actualOffset) = rope.endpoint,
               case let .window(_, expectedOffset) = expected.endpoint {
                guard fluidExact(actualOffset, expectedOffset) else { try refuse() }
            }
            let matches: Bool
            switch (command, rope.endpoint) {
            case let (.connect(a, b), .balloon(actualB)):
                matches = rope.balloonA == a && b == actualB
            case let (.connectToWindow(id, window, _), .window(actualWindow, _)):
                matches = rope.balloonA == id && window == actualWindow && rope.windowEdgeAnchor == nil
            case let (.connectToWindowEdge(id, window, anchor), .window(actualWindow, _)):
                matches = rope.balloonA == id && window == actualWindow && rope.windowEdgeAnchor == anchor
            default: matches = false
            }
            guard matches else { try refuse() }
            ropes.remove(at: index)
        }
        guard ropes.isEmpty, groups.isEmpty else { try refuse() }
    }

    /// Pure admission arithmetic shared with bounded capture-domain boundary controls.
    static func ordinaryFluidCaptureAdmission(bodyCount: Int, firstID: BalloonID?) -> OrdinaryFluidCaptureFailure? {
        if bodyCount > 200, let firstID {
            return .init(bodyID: firstID, reason: "fluid_body_capture_limit")
        }
        return nil
    }

    private func fluidExact(_ a: Vector2, _ b: Vector2) -> Bool {
        a.x.isFinite && a.y.isFinite && a.x.bitPattern == b.x.bitPattern && a.y.bitPattern == b.y.bitPattern
    }

    /// Use the original connection constructors and arithmetic order on temporary values.
    /// Nothing is installed until every projected endpoint, rope and shared node passes.
    private func makeFluidConnectionWitnesses(_ commands: [WorldCommand], obstacles: ObstacleSnapshot) throws -> [FluidConnectionWitness] {
        func finite(_ p: Vector2) -> Bool { p.x.isFinite && p.y.isFinite }
        func refuse() throws -> Never { throw OrdinaryFluidStartupFailure(reason: "fluid_connection_nonfinite_geometry") }
        guard (1...64).contains(Self.ropeBeadCount), nextBandID <= Int.max - commands.count,
              settings.rubberBandStiffness.isFinite else { try refuse() }
        let bodies = Dictionary(uniqueKeysWithValues: balloons.map { ($0.id, $0.body) })
        var next = nextBandID
        var output: [FluidConnectionWitness] = []
        for command in commands {
            if case let .bindForever(ids) = command {
                let node = SharedNozzleNode(members: ids)
                node.arm(balloons: bodies, duration: settings.effectiveTransitionDuration)
                let p = node.position(balloons: bodies), mass = node.mass(balloons: bodies)
                guard finite(p), mass.isFinite, mass > 0, node.maxApproachSpeed.isFinite else { try refuse() }
                output.append(.init(sharedMembers: node.members, sharedPosition: p, sharedMass: mass,
                    sharedSpeed: node.maxApproachSpeed, sharedMerged: node.isMerged))
                continue
            }
            let id: BalloonID
            switch command {
            case let .connect(a, _), let .connectToWindow(a, _, _), let .connectToWindowEdge(a, _, _): id = a
            default: try refuse()
            }
            guard let body = bodies[id] else { try refuse() }
            let a = SoftAnchor.knotMidpoint(balloon: body).position(in: body)
            let b: Vector2
            let endpoint: RubberBand.Endpoint
            var anchor: WindowEdgeAnchor?
            switch command {
            case let .connect(_, other):
                guard let peer = bodies[other] else { try refuse() }
                b = SoftAnchor.knotMidpoint(balloon: peer).position(in: peer); endpoint = .balloon(other)
            case let .connectToWindow(_, window, local):
                guard let w = obstacles.windows.first(where: { $0.id == window }),
                      w.frame.x.isFinite, w.frame.y.isFinite, w.frame.width.isFinite, w.frame.height.isFinite,
                      w.frame.width > 0, w.frame.height > 0, w.frame.maxX.isFinite, w.frame.maxY.isFinite else { try refuse() }
                let click = Vector2(x: w.frame.x + local.x, y: w.frame.y + local.y)
                guard finite(click), finite(click - a) else { try refuse() }
                b = segmentRectEntry(from: a, to: click, rect: w.frame) ?? click
                endpoint = .window(id: window, localOffset: .init(x: b.x - w.frame.x, y: b.y - w.frame.y))
            case let .connectToWindowEdge(_, window, edge):
                guard let w = obstacles.windows.first(where: { $0.id == window }), let hit = edge.point(in: w.frame) else { try refuse() }
                b = hit; endpoint = .window(id: window, localOffset: .init(x: hit.x - w.frame.x, y: hit.y - w.frame.y)); anchor = edge
            default: try refuse()
            }
            let length = a.distance(to: b)
            guard finite(a), finite(b), finite(b - a), length.isFinite else { try refuse() }
            if case let .window(_, offset) = endpoint { guard finite(offset) else { try refuse() } }
            let rope = RubberBand(id: next, balloonA: id, endpoint: endpoint, restLength: length,
                stiffness: settings.rubberBandStiffness, windowEdgeAnchor: anchor)
            let chain = RopeChain(count: Self.ropeBeadCount, from: a, to: b)
            guard chain.beads.allSatisfy(finite) else { try refuse() }
            output.append(.init(rope: rope, beads: chain.beads)); next += 1
        }
        return output
    }

    private func finishFluidStartupTick(control: OrdinaryFluidStartupControl?, obstacles: ObstacleSnapshot) throws {
        guard var context = fluidStartupContext, context.phase != .completed else { return }
        try requireFluidProfile()
        if case .complete = control {
            _ = try fluidBirthIDs(context)
            try verifyFluidConnections(context, obstacles: obstacles)
            context.phase = .completed
        } else if context.phase == .restoring, let progress = ordinaryPublishedProgress {
            if progress.phase == .succeeded {
                _ = try fluidBirthIDs(context)
                context.phase = context.expectedConnectionCount == 0 ? .awaitingCompletion : .awaitingConnections
            } else if progress.phase.terminal { context.phase = .failed }
        }
        fluidStartupContext = context
    }
}

extension PhysicsWorld {
    #if DEBUG
    /// Observation/failure injection only; never a source of capture authority.
    var selectedColdCaptureObserver: ((BalloonID) -> String?)? {
        get { selectedColdCaptureObserverStorage }
        set { selectedColdCaptureObserverStorage = newValue }
    }
    #endif

    private func makeSelectedDryColdPublication(_ snapshot: WorldSnapshot) throws -> SelectedDryColdPublication {
        try selectedColdRequire(provenanceStepInProgress && firstProvenanceFrameFailure == nil
            && provenanceReentryFailure == nil && provenanceFrameBodies.isEmpty,
            "selected publication lifecycle")
        try selectedColdRequire(selectedDryReferenceBirths && fluidStartupContext == nil
            && !hasPendingBirths && ordinaryStagingConnections == nil
            && ordinaryStagingRequests.isEmpty && !ordinaryStagingInvalid
            && ordinaryDiscardedBatchRevision == nil,
            "selected publication pending work")
        for progress in [ordinaryActiveProgress, ordinaryPublishedProgress].compactMap({ $0 }) {
            try selectedColdRequire(progress.phase == .succeeded
                && progress.results.count == progress.batch.requestedCount
                && progress.completedPublication.map { $0 > 0 && $0 <= ordinaryPublication } == true,
                "selected publication birth receipt")
        }
        if let receipt = ordinaryConnectionReceipt {
            try selectedColdRequire(receipt.requestedCount >= 0
                && receipt.completedPublication > 0 && receipt.completedPublication <= ordinaryPublication
                && receipt.results.count == receipt.requestedCount
                && Set(receipt.results.map(\.ordinal)) == Set(0..<receipt.requestedCount),
                "selected publication connection receipt")
            // A failed command still appends a result. Count alone is not
            // success. Historical successful links may since be disconnected;
            // the current exact connection envelope is bound by matches().
            for result in receipt.results {
                let rope = result.connectionID.map { $0 > 0 } == true && result.sharedMembers == nil
                let shared = result.connectionID == nil && result.sharedMembers.map {
                    $0.count >= 2 && Set($0).count == $0.count
                } == true
                try selectedColdRequire(rope || shared, "selected publication failed connection")
            }
        }
        try selectedColdRequire(snapshot.ordinaryWorldEpoch == ordinaryWorldEpoch
            && snapshot.ordinaryPublication == ordinaryPublication
            && snapshot.ordinaryAppliedCommandRevision == ordinaryAppliedCommandRevision
            && snapshot.tick == tick && snapshot.simTime.bitPattern == simTime.bitPattern
            && snapshot.balloons.map(\.id) == balloons.map(\.id),
            "selected publication mismatch")
        var inventories: [BalloonID: SelectedDryColdPayload] = [:]
        for item in balloons {
            try selectedColdRequire(item.gas.hasSelectedDryGasReference && !item.isRemoving,
                "selected publication body")
            let archive = try item.gas.captureSelectedColdInventory(sizeMultiplier: item.sizeMultiplier,
                neckDefault: item.neckSoftnessDefault, neckOverride: item.neckSoftnessOverride,
                emptyPolicy: selectedEmptyExperimentPolicy, onsetPolicy: selectedPresetInflationExperimentPolicy)
            inventories[item.id] = try SelectedDryColdPayload(inventory: archive)
            #if DEBUG
            if let reason = SoftBalloon.withProvenanceObservation({ selectedColdCaptureObserverStorage?(item.id) }) {
                throw SelectedDryColdFailure.refused(reason)
            }
            #endif
        }
        try checkProvenanceBodyFailures(phase: "selected_cold_capture_final")
        try selectedColdRequire(inventories.count == balloons.count, "selected publication inventory coverage")
        return SelectedDryColdPublication(snapshot: snapshot, worldEpoch: ordinaryWorldEpoch,
            attemptedFrame: provenanceAttemptedFrame, settings: settings, inventories: inventories)
    }

    /// Called by a future selected checkpoint adapter only between accepted
    /// frames. Existing snapshots, legacy archives and App routes are unchanged.
    func selectedColdConstructionContext() throws -> (GasEnvironment,SolverOptions) {
        provenanceExecutionLock.lock();defer { provenanceExecutionLock.unlock() }
        try selectedColdRequire(!provenanceStepInProgress && firstProvenanceFrameFailure==nil,"cold context boundary")
        return (currentEnvironment,currentOptions())
    }
    func captureSelectedDryColdInventory(_ id:BalloonID) throws -> SelectedDryColdInventoryArchive {
        provenanceExecutionLock.lock();defer { provenanceExecutionLock.unlock() }
        try selectedColdRequire(!provenanceStepInProgress && firstProvenanceFrameFailure==nil
            && !hasPendingBirths && fluidStartupContext==nil,"cold checkpoint boundary")
        guard let item=instance(id),item.gas.hasSelectedDryGasReference,!item.isRemoving else {
            throw SelectedDryColdFailure.refused("cold selected body")
        }
        return try item.gas.captureSelectedColdInventory(sizeMultiplier:item.sizeMultiplier,
            neckDefault:item.neckSoftnessDefault,neckOverride:item.neckSoftnessOverride,
            emptyPolicy:selectedEmptyExperimentPolicy,onsetPolicy:selectedPresetInflationExperimentPolicy)
    }
}

extension PhysicsWorld {
    /// Fresh-only construction. The caller sees no partial World on any refusal.
    /// Physics is held at dt=0 through the real birth/link receipt publications.
    public static func makeSelectedDryColdRestoration(
        settings: PhysicsSettings, rng: RandomSource,
        assets: [BalloonShape: BalloonMeshAsset], policies: [BalloonShape: OrdinaryBirthMaterialPolicy],
        bodies: [SelectedDryColdRestoreBody], nextGas: GasSpecies, obstacles: ObstacleSnapshot,
        emptyPolicy: SelectedDryEmptyExperimentPolicy,
        onsetPolicy: SelectedDryPresetInflationExperimentPolicy,
        expectedConnectionCount: Int,
        placementPolicy: SelectedDryColdPlacementPolicy = .exact,
        connections: ([BalloonID]) throws -> [WorldCommand]
    ) throws -> SelectedDryColdRestoration {
        try selectedColdRequire(bodies.count <= settings.maxBalloonCount && bodies.count <= 200
            && expectedConnectionCount >= 0 && expectedConnectionCount <= 65_536
            && settings.customGases.isEmpty && settings.gasMolarMass.isEmpty
            && GasSpecies.registry == GasSpecies.builtInDefinitions.filter { !$0.isLiquid }
            && GasSpecies.gasSlots.map(\.rawValue) == SelectedDryColdInventoryArchive.species
            && GasSpecies.molarMassOverride.isEmpty
            && SelectedDryColdInventoryArchive.species.contains(nextGas.rawValue),
            "selected replacement settings/count/registry")
        // Decode every body before allocating a World or a physical owner.
        let inventories = try bodies.map { try $0.payload.decodedConstructionInventory() }
        for (request, archive) in zip(bodies, inventories) {

            guard archive.descriptor.schemaVersion == 1, archive.descriptor.holeMaterialIdentity == nil,
                  let material = archive.descriptor.mechanicalMaterialArchive else {
                throw SelectedDryColdFailure.refused("selected replacement ordinary material")
            }
            try selectedColdRequire(request.shape.rawValue == material.family
                && request.position.x.isFinite && request.position.y.isFinite
                && archive.emptyPolicy == emptyPolicy.rawValue && archive.onsetPolicy == onsetPolicy.rawValue,
                "selected replacement metadata/policy")
            guard let asset = assets[request.shape], asset.shape == request.shape.rawValue,
                  case let .authenticatedLocalNeck(recipe)? = policies[request.shape] else {
                throw SelectedDryColdFailure.refused("selected replacement authenticated asset")
            }
            guard let archivedLaw=LatexLaw.materialIdentity(material.constitutiveLawIdentity) else {throw SelectedDryColdFailure.refused("invalid archived material law")}
            try recipe.withLaw(archivedLaw).withMass(archive.descriptor.mechanicalMaterialArchive!.effectiveLatexMass).withReferenceLambdaStd(archive.descriptor.mechanicalMaterialArchive!.effectiveReferenceLambdaStd).validateWorldBirth(.init(
                construction: .init(registeredAsset: asset, sizeScale: archive.descriptor.sizeScale, law: archivedLaw),
                archiveOrigin: true, archiveIdentity: material,
                effectiveSoftness: archive.effectiveSoftness, configuredSoftness: settings.softness,
                currentSoftness: settings.softness, configuredLaw: settings.latex.law))
        }
        let world = PhysicsWorld(settings: settings, rng: rng, birthMaterialPolicies: policies,
            selectedDryReferenceBirths: true, selectedEmptyExperimentPolicy: emptyPolicy,
            selectedPresetInflationExperimentPolicy: onsetPolicy)
        world.selectedColdRestorePlan = SelectedColdRestorePlan(bodies: bodies, inventories: inventories, placementPolicy: placementPolicy)
        let batch = Ordinary1xBirthBatch(revision: 1, purpose: .archive, requestedCount: bodies.count, replaceAll: false)
        let registrations = assets.keys.sorted { $0.rawValue < $1.rawValue }.map { WorldCommand.registerMesh(assets[$0]!) }
        let birth = try world.step(realElapsed: 0, obstacles: obstacles, commands: registrations + [
            .setNextGas(species: nextGas), .ordinaryBeginBirthBatch(batch), .ordinaryCommandFence(revision: 1)
        ], captureSelectedDryCold: true)
        guard let progress = birth.ordinaryBirthProgress, progress.batch == batch,
              progress.phase == .succeeded, progress.results.count == bodies.count,
              Set(progress.results.map(\.ordinal)) == Set(bodies.indices),
              let capture = birth.selectedDryColdPublication, capture.matches(birth) else {
            throw SelectedDryColdFailure.refused("selected replacement birth publication")
        }
        let ids = progress.results.sorted { $0.ordinal < $1.ordinal }.map(\.id)
        let commands = try connections(ids)
        try selectedColdRequire(commands.count == expectedConnectionCount, "selected replacement connection promise")
        // This existing helper is structural only: IDs, window anchors and disjoint
        // shared groups. It neither selects fluid startup nor mints a capability.
        try world.validateFluidConnectionRequests(commands, ids: Set(ids), obstacles: obstacles)
        let final: WorldSnapshot
        if commands.isEmpty { final = birth }
        else {
            final = try world.step(realElapsed: 0, obstacles: obstacles, commands: [
                .ordinaryBeginConnectionBatch(revision: 2, requestedCount: commands.count)
            ] + commands + [.ordinaryCommandFence(revision: 2)], captureSelectedDryCold: true)
        }
        guard let finalCapture = final.selectedDryColdPublication, finalCapture.matches(final),
              final.selectedDryColdCaptureFailure == nil, !world.hasPendingBirths,
              world.firstProvenanceFrameFailure == nil, final.balloons.map(\.id) == ids else {
            throw SelectedDryColdFailure.refused("selected replacement final publication")
        }
        for (id, inventory) in zip(ids, inventories) {
            try selectedColdRequire(try finalCapture.inventoriesByBalloonID[id]?.decodedConstructionInventory() == inventory,
                "selected replacement exact inventory/control recapture")
        }
        return SelectedDryColdRestoration(world: world, birthBatch: batch, birthSnapshot: birth,
            snapshot: final, orderedIDs: ids, connectionCommands: commands)
    }


    private func finishSelectedColdBirthPreflight(_ batch: Ordinary1xBirthBatch,
                                                plan: SelectedColdRestorePlan) throws {
        defer {
            selectedColdRestorePlan = nil; ordinaryStagingBatch = nil
            ordinaryStagingRequests = []; ordinaryStagingInvalid = false
        }
        try selectedColdRequire(provenanceStepInProgress && ordinaryPublication == 1 && tick == 0 && simTime == 0
            && balloons.isEmpty && spawnQueue.isEmpty && ordinaryActiveProgress == nil
            && ordinaryPublishedProgress == nil && ordinaryConnectionReceipt == nil
            && ordinaryStagingConnections == nil && rubberBands.isEmpty && sharedNodes.isEmpty
            && ordinaryStagingRequests.isEmpty && !ordinaryStagingInvalid && fluidStartupContext == nil
            && batch.revision == 1 && batch.purpose == .archive && !batch.replaceAll
            && batch.requestedCount == plan.bodies.count && plan.inventories.count == plan.bodies.count,
            "selected restoration requires an untouched fresh World")
        let progress = Ordinary1xBirthProgress(batch: batch, phase: .spawning, appliedPublication: ordinaryPublication)
        ordinaryActiveProgress = progress; ordinaryPublishedProgress = progress
        var occupied: [BoardRect] = []
        for (ordinal, request) in plan.bodies.enumerated() {
            let archive = plan.inventories[ordinal]
            let body: SoftBalloon, gas: GasNetwork
            guard case .ordinary(let ordinaryArchive) = archive else { throw SelectedDryColdFailure.refused("cold inventory variant") }
            guard let asset = meshes[request.shape], case let .authenticatedLocalNeck(recipe)? = birthMaterialPolicies[request.shape] else {
                throw SelectedDryColdFailure.refused("selected restoration missing recipe")
            }
            provenancePhase = "selected_cold_build"; provenanceBodyID = nextID
            guard let archivedLaw=archive.descriptor.mechanicalMaterialArchive.flatMap({LatexLaw.materialIdentity($0.constitutiveLawIdentity)}) else {throw SelectedDryColdFailure.refused("invalid archived material law")}
            (body, gas) = try MeshInstantiation.makeSelectedDryBalloon(asset: asset, recipe: try recipe.withLaw(archivedLaw).withMass(archive.descriptor.mechanicalMaterialArchive!.effectiveLatexMass).withReferenceLambdaStd(archive.descriptor.mechanicalMaterialArchive!.effectiveReferenceLambdaStd),
                law: archivedLaw, conductanceScale: settings.gasFlowConductanceScale, initialSpecies: .air,
                sizeScale: archive.descriptor.sizeScale, localNeckSoftness: archive.effectiveSoftness,
                env: currentEnvironment, options: currentOptions(),
                emptyExperimentPolicy: selectedEmptyExperimentPolicy,
                presetInflationExperimentPolicy: selectedPresetInflationExperimentPolicy,
                restoringColdInventory: ordinaryArchive)
            provenanceBody = body
            for region in try body.legacyRegionReferences() where region.isThroat {
                region.targetGrowthLimitPerSubstep = Self.throatTargetGrowthLimit
                if let nozzle = body.nozzle, (try body.legacyRegionReferences())[nozzle.regionIndex] === region {
                    region.shapeMatchingStiffnessScale = Self.nozzleShapeStiffnessScale
                }
            }
            // Placement is construction, before this body enters the World. The
            // existing external-owner API validates its physical root; the full
            // World hard context is checked below, after every peer is present.
            var position = request.position
            var layer = request.layer
            if plan.placementPolicy == .startup {
                // Cold inventory recreates reference geometry, not the saved live
                // deformation. Place its actual bounds, preserving a legal saved
                // centroid and otherwise using the existing startup fallback.
                let center = body.solverCentroid
                let points = body.solverPositions.map { $0 - center }
                guard let first = points.first else {
                    throw SelectedDryColdFailure.refused("selected restoration empty geometry")
                }
                var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
                for point in points.dropFirst() {
                    minX = min(minX, point.x); maxX = max(maxX, point.x)
                    minY = min(minY, point.y); maxY = max(maxY, point.y)
                }
                let bounds = BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                let chosen = BalloonStartupPlacement.choose(bounds: bounds, preferred: position,
                    layer: layer, layerIsExplicit: request.layerIsExplicit,
                    retreatDisabled: request.retreatDisabled, displays: lastObstacles.displays,
                    windows: lastObstacles.windows, occupied: occupied, index: ordinal)
                try selectedColdRequire(chosen.fits, "selected restoration has no legal startup placement")
                position = chosen.position; layer = chosen.layer
                occupied.append(BoardRect(x: position.x + bounds.x, y: position.y + bounds.y,
                    width: bounds.width, height: bounds.height))
            }
            try body.translateExternalCommitted(by: position - body.solverCentroid,
                shiftPrevious: true, hardContactValidator: nil)
            let item = BalloonInstance(id: nextID, shape: request.shape, color: request.color, body: body, gas: gas, bornAt: 0)
            item.decor = request.decor; item.layer = layer
            item.layerIsExplicit = request.layerIsExplicit; item.retreatDisabled = request.retreatDisabled
            item.sizeScale = archive.descriptor.sizeScale; item.sizeMultiplier = archive.sizeMultiplier.value
            item.neckSoftnessDefault = archive.neckDefault.value; item.neckSoftnessOverride = archive.neckOverride?.value
            if !item.layerIsExplicit && item.layer != .normal {
                item.retreat.forceRetreat(blockers: [], crowded: false, spawnedBehind: true,
                    speedLimitSeconds: Self.retreatSpeedLimitSeconds)
                item.retreatEnteredTick = tick
            }
            nextID += 1; balloons.append(item)
            recordOrdinaryBirth(revision: batch.revision, ordinal: ordinal, id: item.id)
        }
        for item in balloons {
            provenancePhase = "selected_cold_world_admission"; provenanceBodyID = item.id; provenanceBody = item.body
            let context = makeExternalHardGateContext(item)
            try item.body.translateExternalCommitted(by: .zero, shiftPrevious: false, hardContactValidator: { [self] q, moved in
                guard context == makeExternalHardGateContext(item) else { return "selected_restore_world_context_changed" }
                return provenanceCallbackFailureReason() ?? context.rejection(q, moved: moved)
            })
            try checkProvenanceBodyFailures(phase: "selected_cold_world_admission")
        }
        advanceOrdinaryBirthProgress()
    }
}


extension PhysicsWorld {
    /// Explicit before-first-step preparation route. App startup remains disabled.
    package func setMaterialTailRowCandidateEnabled(_ enabled: Bool) {
        for balloon in balloons { balloon.body.setMaterialTailRowCandidateEnabled(enabled) }
    }
}

extension PhysicsWorld {
    // Called on the World owner by both command admission and the menu.
    package func canAdjustReferenceNeckSoftness(_ id: BalloonID) -> Bool {
        guard sharedWetReferenceBirths, let body = instance(id)?.body,
              body.runtimeBackend == .reference else { return false }
        return body.ordinaryMaterialArchive?.hasAdjustableNeckMaterial == true
    }

}


extension PhysicsWorld {
    private struct OwnedSavedConstruction: Codable {
        let backend: String, sizeScale: Double, sizeMultiplier: Double
        let neckDefault: Double, neckOverride: Double?, bornAt: Double
        let law: LatexLaw
        // Optional for existing checkpoints; new saves retain the actual route.
        var selectedReferenceConstruction: Bool? = nil
        // Absent means the original selected-reference preset semantics.
        var preservesOrdinaryPresetCalibration: Bool? = nil
        var latexMass:Double? = nil
        var referenceLambdaStd:Double? = nil
        /// "general" for a Donut born on the general single-cavity route; absent
        /// means the dedicated recipe (every Donut saved before that route).
        var donutRoute:String? = nil
    }
    private struct OwnedSavedContact: Codable {
        let vertex: Int, x: Float, y: Float, window: Int?
        init(_ value: ContactNormalSnapshot) {
            vertex=value.vertex;x=value.normal.x;y=value.normal.y;window=value.windowID
        }
        var value: ContactNormalSnapshot {
            .init(vertex:vertex,normal:SIMD2(x,y),windowID:window)
        }
    }
    private struct OwnedSavedInteraction: Codable {
        let retreat: RetreatStateMachine, enteredTick: Int, disabled: Bool
        let removing: Bool, deficit: Double, squeeze: Double
        let startCentroid: Vector2, endLayer: BalloonLayer
        let entryRemaining: Double, fitWatch: Int
        let contacts: [WindowContactObservation], normals: [Int:OwnedSavedContact]
        /// `BalloonInstance.layerEntryBoundRemaining` (`PhysicsWorld.retreatLayerEntryBound`); nil (omitted) while 0.
        var layerEntryBound: Double? = nil
    }
    private struct OwnedSavedInstance: Codable {
        let id: BalloonID, shape: BalloonShape, color: BalloonColor, decor: BalloonDecor
        let layer: BalloonLayer, explicitLayer: Bool, selected: Bool, autoUntieArmed: Bool
        let body: Data, gas: Data
        // Optional only to decode the existing version-1 single-Donut world.
        let construction: OwnedSavedConstruction?
        let interaction: OwnedSavedInteraction?
    }
    private struct OwnedSavedQueuedBirth: Codable {
        let shape: BalloonShape, color: BalloonColor, decor: BalloonDecor, restore: RestoreState?
    }
    private struct OwnedSavedDisplay: Codable {
        let id: Int
        let frame: BoardRect

        var region: DisplayRegion? {
            guard frame.width > 0, frame.height > 0,
                  frame.x.isFinite, frame.y.isFinite, frame.maxX.isFinite, frame.maxY.isFinite else { return nil }
            return .init(id: id, frame: frame)
        }
    }
    private struct OwnedSavedWorldState: Codable {
        let settings: PhysicsSettings, environment: EnvironmentTransition, law: LatexLaw
        let randomState: UInt64, paused: Bool
        let pins: [BalloonID:PointAttachment], bands: [RubberBand], chains: [Int:RopeChain]
        let sharedNodes: [SharedNozzleNode], nextBandID: Int
        let materialRopeStates: [Int:RopeMidpointChain.SavedState]?
        let births: [OwnedSavedQueuedBirth]
        // Optional for existing checkpoints: absent provenance must not be inferred from blockers.
        let newWindowRetreatTicks: [BalloonID:Int]?
        // Optional: older saves cannot identify a temporary grab promotion.
        let layerBeforeGrabPromotion: [BalloonID:BalloonLayer]?
        // Old checkpoints did not know where their displays were. Never guess for them.
        let displayRegions: [OwnedSavedDisplay]?
        let windowFirstSeen: [Int:Double], lastSeenWindows: [Int:BoardRect]
        let frameDuration: Double, residualPeak: Double, residualGrowthFrames: Int
    }
    private struct OwnedSavedWorld: Codable {
        let version: Int, tick: Int, simTime: Double, nextID: BalloonID, nextGas: GasSpecies
        let bodies: [OwnedSavedInstance]
        let state: OwnedSavedWorldState?
    }
    private static func checkpointEncoder() -> JSONEncoder {
        let encoder=JSONEncoder()
        // Existing attachment defaults include +infinity (unarmed approach).
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity:"+Infinity",negativeInfinity:"-Infinity",nan:"NaN")
        return encoder
    }
    private static func checkpointDecoder() -> JSONDecoder {
        let decoder=JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity:"+Infinity",negativeInfinity:"-Infinity",nan:"NaN")
        return decoder
    }
    /// Direct mixed state. Reconstruct fresh owners and their original material;
    /// serialized values never stand in for an owner or an admission certificate.
    public func captureOwnedCheckpoint() throws -> Data {
        provenanceExecutionLock.lock();defer {provenanceExecutionLock.unlock()}
        guard runtimeBackend == .ownedProduction,!provenanceStepInProgress,ownedFailure==nil,
              ordinaryStagingBatch==nil,ordinaryStagingConnections==nil,fluidStartupContext==nil else {
            throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_world_scope")
        }
        provenanceStepInProgress=true;ownedExecutorThread=Thread.current
        defer {provenanceStepInProgress=false;ownedExecutorThread=nil}
        let values=try balloons.map { b in
            OwnedSavedInstance(id:b.id,shape:b.shape,color:b.color,decor:b.decor,layer:b.layer,
                explicitLayer:b.layerIsExplicit,selected:b.isSelected,autoUntieArmed:b.autoUntieArmed,
                body:try b.body.captureOwnedCheckpointBody(frame:provenanceAttemptedFrame),
                gas:try b.gas.captureOwnedCheckpointGas(),
                construction:.init(backend:b.body.runtimeBackend == .ownedProduction ? "ownedProduction":"reference",
                    sizeScale:b.sizeScale,sizeMultiplier:b.sizeMultiplier,neckDefault:b.neckSoftnessDefault,
                    neckOverride:b.neckSoftnessOverride,bornAt:b.bornAt,law:b.body.law,
                    selectedReferenceConstruction:b.gas.hasSelectedDryGasReference,
                    preservesOrdinaryPresetCalibration:b.gas.preservesOrdinaryPresetCalibration,latexMass:b.body.latexMass,referenceLambdaStd:b.body.materialReferenceLambdaStd,
                    donutRoute:b.shape == .donut ? "general" : nil),
                interaction:.init(retreat:b.retreat,enteredTick:b.retreatEnteredTick,disabled:b.retreatDisabled,
                    removing:b.isRemoving,deficit:b.frameAreaDeficit,squeeze:b.frameWorstSqueeze,
                    startCentroid:b.frameStartCentroid,endLayer:b.lastFrameEndLayer,
                    entryRemaining:b.normalLayerEntryRemaining,fitWatch:b.spawnFitWatchFramesRemaining,
                    contacts:b.frameContacts,normals:b.contactNormals.mapValues(OwnedSavedContact.init),
                    layerEntryBound:b.layerEntryBoundRemaining > 0 ? b.layerEntryBoundRemaining : nil))
        }
        let state=OwnedSavedWorldState(settings:settings,environment:environment,law:law,
            randomState:rng.state,paused:isPaused,pins:pins,bands:rubberBands,chains:chains,
            sharedNodes:sharedNodes,nextBandID:nextBandID,
            materialRopeStates:materialRopes.mapValues(\.savedState),
            births:spawnQueue.map {.init(shape:$0.0,color:$0.1,decor:$0.2,restore:$0.3)},
            newWindowRetreatTicks:newWindowRetreatTicks,
            layerBeforeGrabPromotion:layerBeforeGrabPromotion,
            displayRegions:lastObstacles.displays.map { .init(id: $0.id, frame: $0.frame) },
            windowFirstSeen:windowFirstSeen,lastSeenWindows:lastSeenWindowFrames,
            frameDuration:lastFrameDuration,residualPeak:previousBallResidualFramePeak,
            residualGrowthFrames:ballResidualGrowthFrames)
        return try Self.checkpointEncoder().encode(OwnedSavedWorld(version:2,tick:tick,simTime:simTime,
            nextID:nextID,nextGas:nextGas,bodies:values,state:state))
    }
    /// A Donut saved on the retired dedicated recipe, now constructed as a general
    /// Donut: install its saved outline pose when the vertex layout is the same
    /// (same outline loops from the same geometry payload; otherwise it stays at
    /// the saved centroid), its tie state and its saved gas and water. The internal
    /// solver state of the old route is not carried over.
    private func migrateRecipeDonut(_ b: BalloonInstance, body bodyData: Data, gas gasData: Data) throws {
        let body = b.body, gas = b.gas
        let pose = try SoftBalloon.checkpointPose(bodyData)
        provenancePhase = "donut_recipe_migration"; provenanceBodyID = b.id; provenanceBody = body
        try body.beginExplicitRebuild(reason: "world_donut_recipe_migration")
        if pose.positions.count == body.vertexCount, pose.successors == body.nextVertex {
            body.setPositions(pose.positions, resetVelocity: false)
            for i in 0..<body.vertexCount { body.setVertex(i, velocity: pose.velocities[i]) }
        }
        body.isTied = pose.tied
        let env = currentEnvironment, opts = currentOptions()
        try gas.adoptMigratedCheckpointGas(gasData, env: env, tensionScale: opts.tensionScale)
        if gas.hasSelectedDryGasReference { try body.prepareSelectedGasReferenceBirth(env: env, options: opts) }
        body.updateMasses(env: env, options: opts)
        try body.sealColdProvenance(reason: "world_donut_recipe_migration")
        body.useCurrentNumericalEndpoint = true
    }
    /// Version 2 constructs the saved ID/shape skeleton on a fresh, unexposed world.
    /// Version 1 keeps its original already-constructed single-Donut binding.
    private func worldGasCatalog(for settings: PhysicsSettings) throws -> WorldGasCatalog? {
        guard sharedWetReferenceBirths, runtimeBackend == .ownedProduction, !settings.customGases.isEmpty else { return nil }
        guard let catalog = WorldGasCatalog(custom: settings.customGases) else {
            throw OwnedRuntimeFailure.unsupportedTransition("world_gas_definitions")
        }
        return catalog
    }

    private func checkpointAcceptsNextGas(_ species:GasSpecies, settings explicitSettings: PhysicsSettings? = nil)->Bool {
        if sharedWetReferenceBirths && species == .liquidWater {return true}
        if let catalog = try? worldGasCatalog(for: explicitSettings ?? settings) {
            return catalog.index(of: species) != nil
        }
        return GasSpecies.gasSlots.contains(species)
    }

    public struct OwnedCheckpointFileBinding {
        let settings: PhysicsSettings
        let pending: [WorldCommand]
        let shapes: Set<String>
        let tick: Int
        let simTime: Double

        public init(settings: PhysicsSettings, pending: [WorldCommand], shapes: Set<String>, tick: Int, simTime: Double) {
            self.settings = settings
            self.pending = pending
            self.shapes = shapes
            self.tick = tick
            self.simTime = simTime
        }
    }

    public func restoreOwnedCheckpoint(_ data: Data, obstacles: ObstacleSnapshot,
        assets: [BalloonMeshAsset] = [], fileBinding: OwnedCheckpointFileBinding? = nil,
        remapDecor: ((BalloonShape, BalloonDecor) throws -> BalloonDecor)? = nil) throws -> OwnedWorldFrame {
        try restoreOwnedCheckpoint(data, obstacles: obstacles, assets: assets, fileBinding: fileBinding,
                                   remapDecor: remapDecor, pausedSelection: nil)
    }

    package func restoreOwnedCheckpoint(_ data: Data, obstacles: ObstacleSnapshot,
        assets: [BalloonMeshAsset], fileBinding: OwnedCheckpointFileBinding?,
        remapDecor: ((BalloonShape, BalloonDecor) throws -> BalloonDecor)?,
        pausedSelection: Set<BalloonID>?) throws -> OwnedWorldFrame {
        let saved=try Self.checkpointDecoder().decode(OwnedSavedWorld.self,from:data)
        provenanceExecutionLock.lock();defer {provenanceExecutionLock.unlock()}
        let ids=saved.bodies.map(\.id)
        guard runtimeBackend == .ownedProduction,!provenanceStepInProgress,ownedFailure==nil,
              [1,2].contains(saved.version),saved.tick>=1,saved.simTime.isFinite,saved.simTime>=0,
              ids.allSatisfy({$0>0 && $0<Int.max}),Set(ids).count==ids.count,
              saved.nextID>(ids.max() ?? 0),checkpointAcceptsNextGas(saved.nextGas, settings: saved.state?.settings) else {
            throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_world_binding")
        }
        if let fileBinding {
            // A user file cannot use its inner World to bypass the outer settings
            // or mesh checks. A paused capture can still have a queued settings edit.
            // The configured birth limit may be lower than the number already present.
            guard let state = saved.state, saved.tick == fileBinding.tick,
                  saved.simTime == fileBinding.simTime, saved.bodies.count <= 200,
                  state.law.admittedMaterialParameters,
                  saved.bodies.allSatisfy({ $0.construction?.law.admittedMaterialParameters == true }),
                  (saved.bodies.map(\.shape) + state.births.map(\.shape))
                    .allSatisfy({ $0 == .donut || fileBinding.shapes.contains($0.rawValue) }) else {
                throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_file_binding")
            }
            var settings = state.settings
            try preflightOwnedRuntimeCommands([.applySettings(settings)], allowsWorldGasCatalog: sharedWetReferenceBirths)
            for command in fileBinding.pending {
                if case let .applySettings(next) = command {
                    try preflightOwnedRuntimeCommands([command], allowsWorldGasCatalog: sharedWetReferenceBirths)
                    settings = next
                }
            }
            guard settings == fileBinding.settings else {
                throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_file_settings")
            }
        }
        if saved.version==1 {
            guard saved.bodies.count==balloons.count,
                  zip(saved.bodies,balloons).allSatisfy({$0.id==$1.id && $0.shape==$1.shape}) else {
                throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_legacy_body_binding")
            }
            // Its single Donut was born on the retired dedicated recipe; the caller
            // built a general Donut in its place.
            migratedRecipeDonuts=Set(saved.bodies.filter { $0.shape == .donut && $0.construction?.donutRoute != "general" }.map(\.id))
        } else {
            guard balloons.isEmpty,spawnQueue.isEmpty,provenanceAttemptedFrame==0,
                  let state=saved.state,saved.bodies.allSatisfy({$0.construction != nil}) else {
                throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_requires_fresh_world")
            }
            settings=state.settings;environment=state.environment;law=state.law
            for asset in assets {
                if let shape=BalloonShape(rawValue:asset.shape) {meshes[shape]=asset}
            }
        }
        provenanceStepInProgress=true;ownedExecutorThread=Thread.current
        defer {provenanceStepInProgress=false;ownedExecutorThread=nil}
        provenanceAttemptedFrame=UInt64(saved.tick)
        lastObstacles=obstacles
        lastWindowFreeArea=Self.freeWindowLayerArea(in: obstacles)
        if saved.version==2 {
            for value in saved.bodies {
                guard let c=value.construction,c.sizeScale.isFinite,c.sizeScale>0,
                      c.sizeMultiplier.isFinite,(0.25...4).contains(c.sizeMultiplier),
                      c.neckDefault.isFinite,(0...100).contains(c.neckDefault),
                      c.neckOverride.map({$0.isFinite && (0...100).contains($0)}) ?? true,
                      c.bornAt.isFinite,c.bornAt>=0,c.bornAt<=saved.simTime else {
                    throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_construction")
                }
                nextID=value.id;simTime=c.bornAt;law=c.law
                // Construction only: do not require a free placement rectangle
                // for a body whose accepted, deformed pose is installed below.
                var request=RestoreState(position:.zero,fill:0,species:.air,tied:true,
                    autoInflating:false,layer:value.layer,layerIsExplicit:value.explicitLayer,
                    neckSoftnessOverride:c.neckOverride,neckSoftnessDefault:c.neckDefault,
                    sizeScale:c.sizeScale,sizeMultiplier:c.sizeMultiplier,origin:.checkpoint,latexMass:c.latexMass ?? PhysicsConstants.latexMass,referenceLambdaStd:c.referenceLambdaStd ?? BalloonCalibration.lambdaStd)
                var selectedConstruction:Bool?
                selectedConstruction = sharedWetReferenceBirths
                    ? (try c.selectedReferenceConstruction ?? SoftBalloon.checkpointHasSelectedReferenceTargets(value.body)) : nil
                var preserveCalibration:Bool? = c.preservesOrdinaryPresetCalibration ?? false
                // Every Donut is built on the general route. One saved on the retired
                // dedicated recipe is built like a new general Donut at its saved
                // place and fill; its pose and gas are installed below.
                let migrating = value.shape == .donut && c.donutRoute != "general"
                if migrating {
                    let pose = try SoftBalloon.checkpointPose(value.body)
                    let n = Double(pose.positions.count)
                    request.position = Vector2(x: pose.positions.map(\.x).reduce(0, +) / n, y: pose.positions.map(\.y).reduce(0, +) / n)
                    request.fill = min(max(try GasNetwork.checkpointFillRatio(value.gas), 0.05), 1)
                    selectedConstruction = nil; preserveCalibration = nil
                    migratedRecipeDonuts.insert(value.id)
                }
                guard try spawn(shape:value.shape,color:value.color,decor:value.decor,restore:request,
                                selectedReferenceConstruction:selectedConstruction,
                                preserveOrdinaryPresetCalibration:preserveCalibration)==value.id,
                      let body=balloons.last,body.body.runtimeBackend == .reference,
                      c.backend == "reference" || (c.backend == "ownedProduction" && value.shape == .donut) else {
                    throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_body_backend")
                }
            }
        }
        defer {migratedRecipeDonuts=[]}
        for (value,b) in zip(saved.bodies,balloons) {
            b.body.useCurrentNumericalEndpoint=b.body.runtimeBackend == .reference
            let migrated=migratedRecipeDonuts.contains(value.id)
            if migrated {
                try migrateRecipeDonut(b,body:value.body,gas:value.gas)
            } else {
                try b.gas.restoreOwnedCheckpointGas(value.gas)
                try b.body.restoreOwnedCheckpointBody(value.body,env:currentEnvironment,frame:provenanceAttemptedFrame)
            }
            b.color=value.color;b.layer=value.layer
            b.decor = try remapDecor?(value.shape, value.decor) ?? value.decor
            b.layerIsExplicit=value.explicitLayer;b.isSelected=value.selected
            b.autoUntieArmed=value.autoUntieArmed;b.lastFrameEndLayer=value.layer
            if let c=value.construction {
                b.sizeScale=c.sizeScale;b.sizeMultiplier=c.sizeMultiplier
                b.neckSoftnessDefault=c.neckDefault;b.neckSoftnessOverride=c.neckOverride
            }
            if let s=value.interaction {
                b.retreat=s.retreat;b.retreatEnteredTick=s.enteredTick;b.retreatDisabled=s.disabled
                b.isRemoving=s.removing;b.frameAreaDeficit=s.deficit;b.frameWorstSqueeze=s.squeeze
                b.frameStartCentroid=s.startCentroid;b.lastFrameEndLayer=s.endLayer
                b.normalLayerEntryRemaining=s.entryRemaining;b.spawnFitWatchFramesRemaining=s.fitWatch
                b.layerEntryBoundRemaining=s.layerEntryBound ?? 0
                if !migrated {b.frameContacts=s.contacts;b.contactNormals=s.normals.mapValues(\.value)}
            }
            if let pausedSelection { b.isSelected = !b.isRemoving && pausedSelection.contains(b.id) }
        }
        if let s=saved.state {
            law=s.law;rng=RandomSource(seed:s.randomState);isPaused=s.paused
            pins=s.pins;rubberBands=s.bands;chains=s.chains;sharedNodes=s.sharedNodes;nextBandID=s.nextBandID
            materialRopes=try (s.materialRopeStates ?? [:]).filter {key,_ in s.bands.contains(where:{$0.id==key})}.mapValues {try RopeMidpointChain(saved:$0)}
            materialRopeGrip=nil
            spawnQueue = try s.births.map { birth in
                let decor = try remapDecor?(birth.shape, birth.decor) ?? birth.decor
                return (birth.shape, birth.color, decor, birth.restore)
            }
            windowFirstSeen=s.windowFirstSeen;lastSeenWindowFrames=s.lastSeenWindows
            lastFrameDuration=s.frameDuration;previousBallResidualFramePeak=s.residualPeak
            ballResidualGrowthFrames=s.residualGrowthFrames
        }
        // Preserve the direct-window release rule across restart. Legacy checkpoints
        // lack this provenance; retain their prior empty-map behavior, without guessed ticks.
        newWindowRetreatTicks=saved.state?.newWindowRetreatTicks ?? [:]
        tick=saved.tick;simTime=saved.simTime;nextID=saved.nextID;nextGas=saved.nextGas
        // Existing restart semantics: pointer holds end; pin/selection/connection
        // state, gas ramps, material targets and body momentum remain saved.
        layerBeforeGrabPromotion=saved.state?.layerBeforeGrabPromotion ?? [:]
        for id in Array(layerBeforeGrabPromotion.keys) { restoreGrabPromotedLayer(id) }
        grab=nil;drag=nil;surfaceForce=nil;inflateHold=nil
        grabTargetVelocity = .zero;lastGrabTarget=nil
        if sharedWetReferenceBirths, !obstacles.displays.isEmpty,
           let oldDisplays = saved.state?.displayRegions?.compactMap(\.region),
           oldDisplays.contains(where: { prior in !obstacles.displays.contains { $0.id == prior.id } }) {
            try rehomeAfterDisplayRemoval(on: obstacles, from: oldDisplays)
        }
        let snapshot=makeSnapshot()
        let frame=OwnedWorldFrame(metadata:snapshot,
            physicalBoundaries:balloons.map {$0.publishedPositions})
        ownedFrameOutput=frame
        if diagnosticConsumedInputObserver != nil {diagnosticRecordGrabInput(.freshRestore,obstacles:obstacles)}
        return frame
    }
}


extension PhysicsWorld {
    /// Existing shared ContactSolver observations, no new collision calculation.
    public func currentBalloonContactCounts() -> [BalloonID:Int] {
        provenanceExecutionLock.lock();defer {provenanceExecutionLock.unlock()}
        return Dictionary(uniqueKeysWithValues:balloons.map { b in
            (b.id,b.frameContacts.filter{$0.isBalloon}.count)
        })
    }
}

// Narrow consumed-input diagnostic. Reuses the existing Codable WorldCommand
// for grab commands and the scheduler's explicit resume after restore.
package struct OwnedGrabInputTraceRecord: Codable, Equatable {
    package enum Event: String, Codable { case freshRestore, stepBegin, commandWillApply, commandDidApply, substepEnvironment, grabForceApplied, stepAccepted, stepFailed }
    struct Environment: Codable, Equatable {
        let pressure: Double, density: Double, temperature: Double
        let gravity: Vector2
        init(_ e: GasEnvironment) { pressure=e.pressure;density=e.density;temperature=e.temperature;gravity=e.gravity }
    }
    package struct Obstacles: Codable, Equatable {
        struct Display: Codable, Equatable {let id:Int;let frame:BoardRect}
        struct Window: Codable, Equatable {
            let id:Int;let frame:BoardRect;let previousFrame:BoardRect?
            let velocity:Vector2;let layer:BalloonLayer;let cornerRadius:Double;let blocksAllBalloonLayers:Bool
        }
        struct Lifecycle: Codable, Equatable {let windowID:Int;let reason:String}
        let timestamp:Double;let displays:[Display];let windows:[Window]
        let removedWindowIDs:[Int];let lifecycle:[Lifecycle]
        package init(_ o:ObstacleSnapshot) {
            timestamp=o.timestamp;displays=o.displays.map{.init(id:$0.id,frame:$0.frame)}
            windows=o.windows.map{.init(id:$0.id,frame:$0.frame,previousFrame:$0.previousFrame,velocity:$0.velocity,layer:$0.layer,cornerRadius:$0.cornerRadius,blocksAllBalloonLayers:$0.blocksAllBalloonLayers)}
            removedWindowIDs=o.removedWindowIDs; lifecycle=o.windowLifecycleEvents.map{.init(windowID:$0.windowID,reason:String(describing:$0.reason))}
        }
        package var hasLifecycleEvents: Bool { !lifecycle.isEmpty }
        // This fixture has no lifecycle changes. Other lifecycle events are
        // explicitly outside the tested replay contract; never silently drop one.
        func fixtureSnapshot() -> ObstacleSnapshot? {
            guard lifecycle.isEmpty else {return nil}
            return .init(timestamp:timestamp,displays:displays.map{.init(id:$0.id,frame:$0.frame)},
                windows:windows.map{.init(id:$0.id,frame:$0.frame,previousFrame:$0.previousFrame,velocity:$0.velocity,layer:$0.layer,cornerRadius:$0.cornerRadius,blocksAllBalloonLayers:$0.blocksAllBalloonLayers)},removedWindowIDs:removedWindowIDs)
        }
    }
    package struct Interaction: Codable, Equatable {
        let grab:PointAttachment?
        let anchorPosition:Vector2?, anchorVelocity:Vector2?
        let targetVelocity:Vector2, lastTarget:Vector2?
        let frameDuration:Double, bodyGrabBrake:Double?
        let hasDrag:Bool, hasSurfaceForce:Bool, hasInflateHold:Bool
        let promotedFromLayer:BalloonLayer?
        package var covered:Bool {!hasDrag && !hasSurfaceForce && !hasInflateHold}
    }
    package struct Spring: Codable, Equatable {
        let enabled:Bool, brakeSlewEnabled:Bool, penetrationFade:Bool, directionalFade:Bool
        let omega:Double, dampingRatio:Double, maxForce:Double, bodyShare:Double
        let weightMultiple:Double, surfaceSoftening:Double, slewPerSecond:Double, maxThrowSpeed:Double
        let metersPerPixel:Double
    }
    struct Force: Codable, Equatable {
        let vector:Vector2;let limit:Double;let rawBrake:Double;let penetrationFade:Double;let softening:Double
    }
    let schema:Int
    package let sequence:Int
    package let event:Event, attemptedFrame:UInt64
    let tick:Int, simTime:Double
    let commandOrdinal:Int?, command:WorldCommand?
    package let commandCovered:Bool?
    let realElapsed:Double?
    package let requestedSubsteps:Int?
    let commandCount:Int?
    let substepDT:Double?, environment:Environment?, tensionScale:Double?
    package let obstacles:Obstacles?, settings:PhysicsSettings?, spring:Spring?
    package let interaction:Interaction
    let force:Force?, failure:String?
}

extension PhysicsWorld {
    private func diagnosticGrabInteraction() -> OwnedGrabInputTraceRecord.Interaction {
        let body=grab.flatMap{instance($0.balloonID)?.body}
        return .init(grab:grab,anchorPosition:grab.flatMap{g in body.map{g.anchor.position(in:$0)}},
            anchorVelocity:grab.flatMap{g in body.map{g.anchor.velocity(in:$0)}},targetVelocity:grabTargetVelocity,
            lastTarget:lastGrabTarget,frameDuration:lastFrameDuration,bodyGrabBrake:body?.grabBrakeState,
            hasDrag:drag != nil,hasSurfaceForce:surfaceForce != nil,hasInflateHold:inflateHold != nil,
            promotedFromLayer:grab.flatMap{layerBeforeGrabPromotion[$0.balloonID]})
    }
    private func diagnosticRecordGrabInput(_ event:OwnedGrabInputTraceRecord.Event,
        command:WorldCommand?=nil,realElapsed:Double?=nil,maxSubsteps:Int?=nil,
        obstacles:ObstacleSnapshot?=nil,commandCount:Int?=nil,dt:Double?=nil,
        env:GasEnvironment?=nil,tensionScale:Double?=nil,force:OwnedGrabInputTraceRecord.Force?=nil,failure:String?=nil) {
        guard let observer=diagnosticConsumedInputObserver else {return}
        let covered:Bool?=command.map { c in
            switch c {
            case .grabBegin, .grabMove, .grabEnd, .resume: return true
            default: return false
            }
        }
        let inputEvent=event == .freshRestore || event == .stepBegin
        let spring:OwnedGrabInputTraceRecord.Spring?=inputEvent ? .init(enabled:Self.grabSpringEnabled,
            brakeSlewEnabled:Self.grabBrakeSlewEnabled,penetrationFade:ContactSolver.grabPenetrationFade,directionalFade:ContactSolver.grabFadeDirectional,
            omega:Self.grabAngularFrequency,dampingRatio:Self.grabDampingRatio,maxForce:Self.grabMaxForce,bodyShare:Self.grabBodyShare,
            weightMultiple:Self.grabMaxForceWeightMultiple,surfaceSoftening:Self.grabFollowUnderSurfaceForce,slewPerSecond:Self.grabBrakeSlewPerSecond,
            maxThrowSpeed:Self.maxThrowSpeed,metersPerPixel:numericalContactMetersPerPixel):nil
        let record=OwnedGrabInputTraceRecord(schema:1,sequence:diagnosticInputSequence,event:event,
            attemptedFrame:provenanceAttemptedFrame,tick:tick,simTime:simTime,
            commandOrdinal:command == nil ? nil:diagnosticInputCommandOrdinal,command:covered == true ? command:nil,commandCovered:covered,
            realElapsed:realElapsed,requestedSubsteps:maxSubsteps,commandCount:commandCount,substepDT:dt,
            environment:env.map(OwnedGrabInputTraceRecord.Environment.init),tensionScale:tensionScale,
            obstacles:obstacles.map(OwnedGrabInputTraceRecord.Obstacles.init),settings:inputEvent ? settings:nil,spring:spring,
            interaction:diagnosticGrabInteraction(),force:force,failure:failure)
        diagnosticInputSequence += 1
        observer(record)
    }
}

public struct SharedWetAcceptedObservation: Sendable {
    public let balloonID:BalloonID
    public let waterVolumeM3:Double
    public let gasMoles:Double
    public let cavityVolumeM3:Double
    public let absoluteLevelM:Double
    public let up:Vector2
    public let materialRegionIndices:[Int]
    /// Original physical-boundary indices of the actual accepted local seal.
    /// Consumers bind these to the same tick; no knot-line reconstruction.
    public let sealVertexIndices:[Int]
}
public struct SharedWetAcceptedFrame: Sendable {
    public let tick:Int
    public let bodies:[SharedWetAcceptedObservation]
}
/// Captured beside one accepted World frame. Retain that exact frame and the
/// caller's lifecycle epoch; never pair this result with a later World read.
public struct SharedWetAcceptedFrameRequest: Sendable {
    public let tick:Int
    /// Complete captured World order, including dry bodies, for frame pairing.
    public let bodyIDs:[BalloonID]
    fileprivate struct Body: Sendable {
        let balloonID:BalloonID
        let waterVolumeM3:Double
        let gasMoles:Double
        let up:Vector2
        let materialRegionIndices:[Int]
        let field:SelectedWetEvaluationRequest
    }
    // Preparation failures remain in body order: a later admission/capacity
    // error must not overtake an earlier body's full numerical refusal.
    fileprivate let entries:[Result<Body,Error>]

    /// Empty requests have no water geometry or captured failure to evaluate.
    public var requiresEvaluation: Bool { !entries.isEmpty }

    /// Pure evaluation; safe off the World queue; no mutable physics state is
    /// accessed. A body whose capture or evaluation failed is left out, so its
    /// water is not drawn this frame while every other wet balloon still is.
    public func evaluate() throws -> SharedWetAcceptedFrame {
        var rows:[SharedWetAcceptedObservation]=[]
        for entry in entries {
            guard case .success(let body) = entry, let evaluation = try? body.field.evaluate() else { continue }
            rows.append(.init(balloonID:body.balloonID,waterVolumeM3:body.waterVolumeM3,gasMoles:body.gasMoles,
                cavityVolumeM3:evaluation.reference.cavityVolume,absoluteLevelM:evaluation.reference.level,
                up:body.up,materialRegionIndices:body.materialRegionIndices,sealVertexIndices:evaluation.sealVertexIndices))
        }
        return .init(tick:tick,bodies:rows)
    }
}
extension PhysicsWorld {
    /// Explicit future constructor only. Existing dry constructors and release
    /// products continue to use their original birth and gas geometry policies.
    public static func makeSharedWetReferenceFuture(settings:PhysicsSettings,rng:RandomSource,
        birthMaterialPolicies:[BalloonShape:OrdinaryBirthMaterialPolicy],
        selectedEmptyExperimentPolicy:SelectedDryEmptyExperimentPolicy = .current,
        selectedPresetInflationExperimentPolicy:SelectedDryPresetInflationExperimentPolicy = .current) -> PhysicsWorld {
        let world=PhysicsWorld(settings:settings,rng:rng,runtimeBackend:.ownedProduction,
            birthMaterialPolicies:birthMaterialPolicies,selectedDryReferenceBirths:true,
            selectedEmptyExperimentPolicy:selectedEmptyExperimentPolicy,
            selectedPresetInflationExperimentPolicy:selectedPresetInflationExperimentPolicy,
            // Reuse the existing zero-stock terminal geometry policy for the
            // owned dry body. Shared wet/reference bodies keep their own path;
            // this does not change birth inventory, material or gas capacities.
            gasGeometryPolicy:.dryZeroStockTerminalScalarV2)
        world.sharedWetReferenceBirths=true
        return world
    }
    /// Prepare off-world and commit only after exact inventory and cavity checks.
    /// Reuses the existing same-size replacement mechanics without scaling stock.
    private func prepareExistingBodyForFirstWater(_ b:BalloonInstance,asset:BalloonMeshAsset)throws->(SoftBalloon,GasNetwork) {
        var stage="material-policy"
        do {
        let old=b.body,oldGas=b.gas
        let policy=try restoredMaterialPolicy(shape:b.shape,descriptor:old.ordinaryMaterialArchive,
            sizeScale:b.sizeScale,multiplier:b.sizeMultiplier,
            softness:b.neckSoftnessOverride ?? b.neckSoftnessDefault,law:old.law)
        stage="candidate-build"
        let (body,gas)=try makeBodyGas(shape:b.shape,sizeScale:b.sizeScale,law:old.law,latexMass:old.latexMass,referenceLambdaStd:old.materialReferenceLambdaStd,
            initialSpecies:oldGas.dominantSpecies.isLiquid ? .air:oldGas.dominantSpecies,
            materialPolicy:policy,localNeckSoftness:b.neckSoftnessOverride ?? b.neckSoftnessDefault,
            sizeMultiplier:b.sizeMultiplier,observeConstruction:false,selectDryReference:true,initialFill:0,
            preserveOrdinaryPresetCalibration:true)
        stage="mechanical-check"
        try body.requireSameMechanicalMaterialForFirstWater(as:old)
        stage="geometry-transfer"
        try body.beginExplicitRebuild(reason:"explicit_first_water_same_size_replacement")
        body.setPositions(old.solverPositions,resetVelocity:false)
        for i in 0..<body.vertexCount {body.setVertex(i,velocity:old.solverVelocities[i])}
        body.isTied=old.isTied;body.extraVertexMass=old.extraVertexMass
        for (previous,current) in zip(try old.legacyRegionReferences(),try body.legacyRegionReferences()) {
            current.frozenArea=previous.frozenArea;current.frozenRelease=previous.frozenRelease
            current.surfaceTilt=previous.surfaceTilt;current.surfaceTiltRate=previous.surfaceTiltRate
            current.surfaceWave=previous.surfaceWave;current.surfaceWaveRate=previous.surfaceWaveRate
            current.lastChamberVelocity=previous.lastChamberVelocity;current.hasChamberVelocity=previous.hasChamberVelocity
        }
        stage="inventory-transfer"
        try gas.adoptExactContentsForFirstSharedWater(from:oldGas)
        stage="mass-update"
        body.updateMasses(env:currentEnvironment,options:currentOptions())
        stage="seal"
        try body.sealColdProvenance(reason:"explicit_first_water_same_size_replacement")
        let loops=asset.loops.map{Array($0.start..<($0.start+$0.count))},nz=asset.nozzle
        guard !loops.isEmpty else {throw OwnedRuntimeFailure.unsupportedTransition("shared_wet_cavity_missing")}
        stage="wet-install"
        try gas.installSharedWetReference(water:0,outer:loops[0],holes:Array(loops.dropFirst()),
            knots:nz.knot,lips:nz.lips,nozzleVertices:Set(nz.vertices),env:currentEnvironment)
        // Moving the isolated candidate invalidated its birth-time target. Resolve
        // the actual wet target before publishing a zero-time accepted frame.
        // This updates derived target data only, not positions, velocity or stock.
        stage="wet-target-refresh"
        try body.beginExplicitRebuild(reason:"first_water_derived_target")
        try body.prepareSelectedGasReferenceBirth(env:currentEnvironment,options:currentOptions())
        try body.validateSelectedReferenceGoals()
        try body.sealColdProvenance(reason:"first_water_derived_target")
        guard body.solverPositions == old.solverPositions,body.solverVelocities == old.solverVelocities,
              gas.mixtures.map(\.moles) == oldGas.mixtures.map(\.moles),gas.totalLiquidVolume == 0 else {
            throw OwnedRuntimeFailure.unsupportedTransition("first_water_exact_transfer")
        }
        body.useCurrentNumericalEndpoint=old.useCurrentNumericalEndpoint
        return (body,gas)
        } catch {throw OwnedRuntimeFailure.unsupportedTransition("first_water_"+stage+":"+String(describing:error))}
    }
    /// First positive water command uses the existing cavity/ledger construction;
    /// the command remains the only input owner and contributes no extra gas.
    private func prepareFirstSharedWaterInput(_ b:BalloonInstance) throws {
        guard sharedWetReferenceBirths,nextGas == .liquidWater else {return}
        guard b.body.runtimeBackend == .reference else {
            throw OwnedRuntimeFailure.unsupportedTransition("water_input_body_scope")
        }
        let regions=try b.body.legacyRegionReferences()
        if regions.contains(where:{$0.selectedWetCavity != nil}) {return}
        guard let asset=meshes[b.shape] else {
            throw OwnedRuntimeFailure.unsupportedTransition("water_input_body_scope")
        }
        if !b.gas.hasSelectedDryGasReference {
            let (body,gas)=try prepareExistingBodyForFirstWater(b,asset:asset)
            b.body=body;b.gas=gas
            return
        }
        let loops=asset.loops.map{Array($0.start..<($0.start+$0.count))}
        guard !loops.isEmpty else {throw OwnedRuntimeFailure.unsupportedTransition("shared_wet_cavity_missing")}
        let nozzle=asset.nozzle
        try b.gas.installSharedWetReference(water:0,outer:loops[0],holes:Array(loops.dropFirst()),
            knots:nozzle.knot,lips:nozzle.lips,nozzleVertices:Set(nozzle.vertices),env:currentEnvironment)
    }
    /// Queue-local read-only target admission. Unsupported input can be reported
    /// before submission without poisoning an otherwise valid World.
    /// Checks the stock after the input's first piece (GasNetwork.requireRoomForWaterInput).
    public func validateSharedWaterInput(balloonID:BalloonID) throws {
        provenanceExecutionLock.lock();defer {provenanceExecutionLock.unlock()}
        guard sharedWetReferenceBirths,!provenanceStepInProgress,ownedFailure==nil,
              let b=instance(balloonID),b.body.runtimeBackend == .reference else {
            throw OwnedRuntimeFailure.unsupportedTransition("water_input_body_scope")
        }
        let regions=try b.body.legacyRegionReferences()
        let piece=b.gas.firstWaterPuffPiece(settings:settings)
        if let wet=regions.lazy.compactMap(\.selectedWetCavity).first {
            try b.gas.validateSharedWaterInput(wet,env:currentEnvironment,firstPiece:piece)
            return
        }
        guard let asset=meshes[b.shape] else {
            throw OwnedRuntimeFailure.unsupportedTransition("water_input_body_scope")
        }
        if !b.gas.hasSelectedDryGasReference {
            let (body,gas)=try prepareExistingBodyForFirstWater(b,asset:asset)
            if let wet=try body.legacyRegionReferences().lazy.compactMap(\.selectedWetCavity).first {
                try gas.requireRoomForWaterInput(wet,firstPiece:piece,env:currentEnvironment)
            }
            return
        }
        let loops=asset.loops.map{Array($0.start..<($0.start+$0.count))}
        guard !loops.isEmpty else {throw OwnedRuntimeFailure.unsupportedTransition("shared_wet_cavity_missing")}
        let nz=asset.nozzle
        try b.gas.validateSharedWaterInput(outer:loops[0],holes:Array(loops.dropFirst()),knots:nz.knot,
            lips:nz.lips,nozzleVertices:Set(nz.vertices),env:currentEnvironment,firstPiece:piece)
    }
    public func installSharedWetReference(balloonID:BalloonID,waterVolumeM3:Double) throws {
        provenanceExecutionLock.lock();defer {provenanceExecutionLock.unlock()}
        guard sharedWetReferenceBirths,!provenanceStepInProgress,ownedFailure==nil,
              let b=instance(balloonID),b.body.runtimeBackend == .reference,
              let asset=meshes[b.shape] else {
            throw OwnedRuntimeFailure.unsupportedTransition("shared_wet_reference_install_scope")
        }
        let nozzle=asset.nozzle
        let loops=asset.loops.map{Array($0.start..<($0.start+$0.count))}
        guard !loops.isEmpty else {throw OwnedRuntimeFailure.unsupportedTransition("shared_wet_cavity_missing")}
        try b.gas.installSharedWetReference(water:waterVolumeM3,outer:loops[0],holes:Array(loops.dropFirst()),
            knots:nozzle.knot,lips:nozzle.lips,nozzleVertices:Set(nozzle.vertices),env:currentEnvironment)
    }
    /// Read from the actual closed World on its normal queue. The tick binds
    /// this to the accepted World frame; callers must not pair across ticks.
    /// Uses one shared plane for every material region, including the neck.
    public func sharedWetAcceptedFrame() throws -> SharedWetAcceptedFrame {
        try captureSharedWetAcceptedFrame().evaluate()
    }
    /// Capture immediately after stepOwned on its original queue. The lock
    /// protects scope, admission and frozen numerical inputs only; evaluation
    /// on the returned value neither holds this lock nor reads this World.
    public func captureSharedWetAcceptedFrame() throws -> SharedWetAcceptedFrameRequest {
        provenanceExecutionLock.lock();defer {provenanceExecutionLock.unlock()}
        guard !provenanceStepInProgress,ownedFailure==nil else {
            throw OwnedRuntimeFailure.unsupportedTransition("shared_wet_observation_scope")
        }
        var entries:[Result<SharedWetAcceptedFrameRequest.Body,Error>]=[]
        let env=currentEnvironment,g=env.gravity.length
        let up=g>0 ? env.gravity * (-1/g):Vector2(x:0,y:1)
        for b in balloons where b.body.runtimeBackend == .reference {
            do {
                let regions=try b.body.legacyRegionReferences()
                guard let wet=regions.compactMap({$0.selectedWetCavity}).first else {continue}
                try b.gas.checkSelectedDryAdmission()
                let field=try wet.makeEvaluationRequest(points:b.body.positions,env:env)
                entries.append(.success(.init(balloonID:b.id,waterVolumeM3:b.gas.totalLiquidVolume,gasMoles:b.gas.totalMoles,
                    up:up,materialRegionIndices:Array(regions.indices),field:field)))
            } catch {
                // Only this body's water is unavailable this frame; keep the others.
                entries.append(.failure(error))
            }
        }
        return .init(tick:tick,bodyIDs:balloons.map(\.id),entries:entries)
    }
}

extension PhysicsWorld {
    /// Read on the World owner. Retiring bodies may still appear in presentation frames.
    public var retiringBalloonIDs: Set<BalloonID> {
        Set(balloons.lazy.filter(\.isRemoving).map(\.id))
    }
}

// MARK: - Parallel per-body stages (option `parallelBodyStages`)

extension PhysicsWorld {
    /// Runs `stage` for every balloon body, one body per worker; returns each body's error in balloon order.
    func forEachBodyConcurrently(_ stage: (SoftBalloon, Int) throws -> Void) -> [Error?] {
        let bodies = balloons.map { $0.body }
        var errors = [Error?](repeating: nil, count: bodies.count)
        errors.withUnsafeMutableBufferPointer { errs in
            DispatchQueue.concurrentPerform(iterations: bodies.count) { k in
                let body = bodies[k]
                let owner = body.lendProvenanceExecutor()
                defer { body.returnProvenanceExecutor(owner) }
                do { try stage(body, k) } catch { errs[k] = error }
            }
        }
        return errors
    }

    /// The internal constraints, the knot, edge-clamp and unfold projections, the static walls with
    /// the static material order, and the shared endpoint preparation, one body per worker. Used by
    /// `substep` only without command hold, pins, bands, shared nodes, stage hook or angular budget,
    /// where every one of these steps reads and writes only its own body (the walls and the
    /// material order were a serial loop before the endpoint stage, the attachment steps serial
    /// loops). A failure is reported as the serial order reported it: the earliest step at which a
    /// body failed, then the first such body in balloon order; a provenance failure of the first
    /// four steps under the name of the check that followed that step, a thrown error as thrown.
    /// Without a failure the world's provenance phase and body end as the endpoint loop left them.
    private func prepareInternalToEndpointConcurrently(dt: Double, env: GasEnvironment, options opts: SolverOptions,
                                                       presetEmpty: [Bool], walls: [[HalfPlaneWall]]) throws {
        let instances = balloons
        let clampStretch = opts.maxEdgeStretch.isFinite, maxStretch = opts.maxEdgeStretch
        let unfoldRate = PhysicsWorld.unfoldRate, unfoldFloor = PhysicsWorld.unfoldFloor
        // Per body: the step at which it stopped with a failure (Int.max: none).
        var failedStep = [Int](repeating: Int.max, count: instances.count)
        let errors = failedStep.withUnsafeMutableBufferPointer { buffer in
            let steps = buffer
            return forEachBodyConcurrently { body, k in
                body.projectInternalConstraints(dt: dt, env: env, options: opts, presetEmpty: presetEmpty[k])
                if body.provenanceFailureReason != nil { steps[k] = 0; return }
                body.projectKnot(dt: dt)
                if body.provenanceFailureReason != nil { steps[k] = 1; return }
                if clampStretch {
                    body.clampEdgeStretch(maxStretch)
                    if body.provenanceFailureReason != nil { steps[k] = 2; return }
                }
                if unfoldRate > 0 {
                    body.unfoldInvertedRegions(rate: unfoldRate, floor: unfoldFloor)
                    if body.provenanceFailureReason != nil { steps[k] = 3; return }
                }
                body.currentNumericalEndpointWallPlanes = walls[k].filter { $0.velocity.lengthSquared == 0 }
                    .map { ($0.normal, $0.offset) }
                for wall in walls[k] { self.projectWallRecording(wall, on: instances[k], dt: dt, normalOnly: true) }
                // As in the serial loops, a provenance failure from here on is left to the next check;
                // only a thrown error stops the body.
                steps[k] = 4
                try body.projectStaticWallMaterialOrder()
                steps[k] = 5
                try body.prepareEndpointForSharedFinalContact()
                body.noteReferenceBendingStage("6.25.prepared-endpoint")
                steps[k] = Int.max
            }
        }
        var first: (step: Int, body: Int)?
        for k in instances.indices where failedStep[k] != Int.max {
            if first == nil || failedStep[k] < first!.step { first = (failedStep[k], k) }
        }
        if let (step, k) = first {
            let b = instances[k]
            if step < 4 {
                // What `checkProvenanceBodyFailures` would have thrown at that check.
                if let failure = provenanceReentryFailure { throw failure }
                let phase = ["internal_constraints", "knot_projection", "edge_clamp", "unfold_projection"][step]
                provenancePhase = phase; provenanceBodyID = b.id; provenanceBody = b.body
                throw ContactLifecycleFailure(reason: b.body.provenanceFailureReason ?? "")
            }
            provenancePhase = "shared_endpoint_prepare"; provenanceBodyID = b.id; provenanceBody = b.body
            if let error = errors[k] { throw error }
        }
        if let last = instances.last {
            provenancePhase = "shared_endpoint_prepare"; provenanceBodyID = last.id; provenanceBody = last.body
        }
    }
}
