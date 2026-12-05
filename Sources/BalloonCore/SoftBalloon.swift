import Foundation
import Synchronization
#if canImport(Accelerate)
import Accelerate
#endif

/// 气嘴描述：气嘴区（按喉道区处理）、所连腔、结顶点对与唇顶点对（Q15）。
public struct NozzleDescriptor: Equatable, Sendable {
    /// 气嘴区在`regions`中的下标。
    public var regionIndex: Int
    /// 气嘴所连腔在`regions`中的下标。
    public var chamberIndex: Int
    public var knotA: Int
    public var knotB: Int
    public var lipA: Int
    public var lipB: Int
    /// 颈根那两个顶点（气嘴区与主体相接处）。结口与唇端的宽度都以它们的间距为基准（决策168）。
    /// -1表示没给，此时两条宽度约束都不生效。
    public var rootA: Int = -1
    public var rootB: Int = -1
    /// 颈根过渡带长度（米，沿外环从气嘴角点向主体两侧量）：带内主体膜边的λ_std从气嘴的λ_std平滑过渡到主体的λ_std（决策61）。0表示不设。
    public var transitionLength: Double = 0
    /// 打结后两个结顶点之间保留的宽度，按**当前唇宽**的比例给（决策154、163）。**0是原行为**：两点投影到同一点。
    /// 真实气球打结后是一小团橡胶、不是一个点；捏成一点之后气嘴只剩一根刺，
    /// 需求方2026-09-16「结口现在只收敛成一个点，需恢复真实气球打结后的小三角形状」。
    ///
    /// **是比例而不是固定米数**（决策163）：气嘴整体在三帧关键形态之间缩放，放空时会缩到标准态的约1/4，
    /// 而固定米数的结口宽度不跟着缩，于是结口被撑得比它周围的气嘴还宽、区域翻转，
    /// 触发决策123的刚体拟合兜底与「不可恢复状态」复位——实测treble放空的单帧位移会从32 mm冲到84 mm，
    /// 越过`AssetRuntimeTests`的60 mm连续性上限。按比例给就自动跟着缩。
    public var knotWidthRatio: Double = 0
    /// 打结后**唇端**保留的宽度，同样相对颈根宽（决策168）。0表示不约束唇端。
    ///
    /// 决策154 只让两个**结**顶点分开，唇端（结之外那一小截）没人管，于是气压把它撑成一个
    /// **平头的方桩**而不是三角形（需求方2026-09-17「没有看到结口处的软性三角形」）。
    /// 真实气球打结后，结之下是一小片被捏扁的橡胶，从结口宽度收到近乎一点。
    /// 把唇端也约束到一个更小的宽度，结口到唇端之间自然就是那个三角。
    public var tipWidthRatio: Double = 0
    /// 参考颈根宽（米）：资产标准帧里那两个颈根顶点的间距（已按 `sizeScale` 缩放）。
    /// `SoftBalloon.knotWidthBasisClamped` 打开时，结口／唇端宽度的基准取「当前值与它的较小者」。
    /// 0 表示没给（程序化几何），此时封顶不生效、逐位退回原行为。
    public var referenceRootWidth: Double = 0

    /// 这一刻的颈根宽（米）：气嘴两端与主体相接的那两个顶点的间距。
    ///
    /// **两个宽度都以它为基准，而不是以唇宽为基准**（决策168）。决策163 当时用的是唇宽，
    /// 那时唇端不受约束所以没问题；现在唇端也要约束，再拿唇宽当基准就成了自指
    /// （唇宽决定结口宽度、结口宽度又决定唇宽），一收就收到零。颈根这两个顶点不受这两条约束，
    /// 是这条链上唯一干净的基准。
    public func rootWidth(_ positions: [Vector2]) -> Double {
        guard rootA >= 0, rootB >= 0, rootA < positions.count, rootB < positions.count else { return 0 }
        let live = positions[rootA].distance(to: positions[rootB])
        // 结口是一小团**固定大小**的橡胶，不该跟着被撑开的颈根一起变宽（需求方1.1.0实机第2条）。
        // 实测 round 从上压 0.90 档颈根 11.0→100.9 mm（+815%），结口宽按这个基准跟着涨到 87.4 mm。
        // 封顶只在「被撑宽」的一侧生效：放气时当前值小于参考值，基准仍是当前值，
        // 决策163「按比例给就自动跟着缩」那条逐位保留。参考值为0（程序化几何）时整条不生效。
        guard SoftBalloon.knotWidthBasisClamped, referenceRootWidth > 1e-12 else { return live }
        return Swift.min(live, referenceRootWidth)
    }

    /// 这一刻的结口保留宽度（米）。
    public func knotWidth(_ positions: [Vector2]) -> Double {
        guard knotWidthRatio > 0 else { return 0 }
        return rootWidth(positions) * knotWidthRatio
    }

    /// 这一刻的唇端保留宽度（米）。
    public func tipWidth(_ positions: [Vector2]) -> Double {
        guard tipWidthRatio > 0 else { return 0 }
        return rootWidth(positions) * tipWidthRatio
    }

    public init(regionIndex: Int, chamberIndex: Int, knotA: Int, knotB: Int, lipA: Int, lipB: Int) {
        self.regionIndex = regionIndex
        self.chamberIndex = chamberIndex
        self.knotA = knotA
        self.knotB = knotB
        self.lipA = lipA
        self.lipB = lipB
    }
}

/// 三帧关键形态与逐区域面积表（设计5.5）：形状匹配目标按区域目标面积在面积表上反查s_key，再对关键形态分段线性插值。
public struct KeyframeSet: Equatable, Sendable {
    public var deflated: [Vector2]
    public var standard: [Vector2]
    public var max: [Vector2]
    /// 与`SoftBalloon.regions`同序的65点面积表（空数组表示该区域退回按√(A_target/A_rest)缩放）。
    public var areaTables: [[Double]]

    public init(deflated: [Vector2], standard: [Vector2], max: [Vector2], areaTables: [[Double]]) {
        self.deflated = deflated
        self.standard = standard
        self.max = max
        self.areaTables = areaTables
    }

    /// 由目标面积反查s_key（分段线性，截到[-1,1]）。
    public static func shapeParameter(table: [Double], area a: Double) -> Double {
        let n = table.count
        if n < 2 { return 0 }
        if a <= table[0] { return -1 }
        if a >= table[n - 1] { return 1 }
        var lo = 0, hi = n - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if table[mid] <= a { lo = mid } else { hi = mid }
        }
        let f = (a - table[lo]) / Swift.max(table[hi] - table[lo], 1e-18)
        let sLo = -1.0 + 2.0 * Double(lo) / Double(n - 1)
        let sHi = -1.0 + 2.0 * Double(hi) / Double(n - 1)
        return sLo + (sHi - sLo) * f
    }

    /// 顶点i在形态参数s处的位置。
    @inline(__always)
    public func position(_ i: Int, s: Double) -> Vector2 {
        if s <= 0 {
            let t = s + 1.0
            return deflated[i] + (standard[i] - deflated[i]) * t
        }
        return standard[i] + (max[i] - standard[i]) * s
    }
}

/// 一只软体气球：顶点环 + 区域（腔与喉道区）+ XPBD子步求解。
///
/// 对应算法设计5.1、5.3、5.4、5.5与试验脚本`xpbd_ring_experiment.py`v5的`Balloon`类。
/// 约束顺序固定：接触 → 腔面积（零柔度，目标A_eq）→ 逐边均匀化到λ_eq与上限 → 分簇形状匹配（质量加权、去动量）→ 附着。
/// 子步拆成`beginSubstep`（预测与积分）、接触投影（由调用方在两段之间完成）、`projectInternalConstraints`、
/// 附着（调用方）、`endSubstep`（速度回算）；`substep`是单气球场景的便捷封装，参考试验用它。
/// 单位SI；只在物理线程上使用。
/// The body as seen from closures that its own provenance objects store (coverage owner,
/// work budget): `body` is nil once the body deinitializes, as `[weak self]` was. A weak
/// reference gives the body a refcount side table, and every retain and release of a body
/// with one takes the slow side-table path (about a tenth of the 20-balloon physics step).
/// Per-thread contact-provenance scope state: observation and projection depths, the first
/// failure reported inside them, and the thread's own `Thread` object. These were three
/// `Thread.current.threadDictionary` entries (bridged String keys) read on every pose write;
/// thread-specific storage keeps the same per-thread values without the dictionary lookups.
final class ProvenanceThreadState {
    var observationDepth = 0
    var projectionDepth = 0
    var observationFailure: String?
    let thread: Thread
    private init() { thread = Thread.current }
    private static let key: pthread_key_t = {
        var key = pthread_key_t()
        let status = pthread_key_create(&key) { Unmanaged<ProvenanceThreadState>.fromOpaque($0).release() }
        precondition(status == 0, "contact provenance thread state key")
        return key
    }()
    static var current: ProvenanceThreadState {
        if let raw = pthread_getspecific(key) { return Unmanaged<ProvenanceThreadState>.fromOpaque(raw).takeUnretainedValue() }
        let state = ProvenanceThreadState()
        pthread_setspecific(key, Unmanaged.passRetained(state).toOpaque())
        return state
    }
}
final class SoftBalloonBackReference {
    unowned(unsafe) var body: SoftBalloon?
    init(_ body: SoftBalloon) { self.body = body }
}
public final class SoftBalloon {
    private var provenanceBackStorage: SoftBalloonBackReference?
    private var provenanceBack: SoftBalloonBackReference {
        if let back = provenanceBackStorage { return back }
        let back = SoftBalloonBackReference(self)
        provenanceBackStorage = back
        return back
    }
    deinit { provenanceBackStorage?.body = nil }
    // Owned construction is internal and unpublished until installation. Once
    // installed these APIs always return accepted values, including after poison.
    public var positions: [Vector2] { workingPositions }
    public var velocities: [Vector2] { workingVelocities }
    public var previousPositions: [Vector2] { workingPreviousPositions }
    public var masses: [Double] { workingMasses }
    public var centroid:Vector2 {
        let q=positions
        var c=Vector2.zero;for p in q {c += p}
        return c*(1.0/Double(vertexCount))
    }
    public var totalMass:Double {masses.reduce(0.0,+)}
    public var momentum:Vector2 {
        let v=velocities,m=masses;var p=Vector2.zero
        for i in 0..<vertexCount {p += v[i]*m[i]};return p
    }
    public var centerVelocity:Vector2 {let m=totalMass;return m>0 ? momentum*(1.0/m) : .zero}
    public var boundingBox:BoardRect {
        var minX=Double.infinity,minY=Double.infinity,maxX = -Double.infinity,maxY = -Double.infinity
        for p in positions {minX=min(minX,p.x);maxX=max(maxX,p.x);minY=min(minY,p.y);maxY=max(maxY,p.y)}
        return BoardRect(x:minX,y:minY,width:maxX-minX,height:maxY-minY)
    }
    public func lambdaPerVertex()->[Double] {ownedAcceptedLambda ?? workingLambdaPerVertex()}
    public func opticalMembraneStretchPerVertex()->[Double] {ownedAcceptedOptical ?? workingOpticalMembraneStretchPerVertex()}
    var solverCentroid:Vector2 {workingCentroid}
    var solverBoundingBox:BoardRect {workingBoundingBox}
    var solverTotalMass:Double {workingTotalMass}
    var solverMomentum:Vector2 {workingMomentum}
    var solverCenterVelocity:Vector2 {workingCenterVelocity}

    // Force inputs are value commands, not physical publication. Mutating a
    // retained local array cannot mutate this storage; each explicit assignment
    // checks serial ownership and invalidates any pending candidate before write.
    public var externalForces: [Vector2] {
        get { workingExternalForces }
        set {
            workingExternalForces=newValue
        }
    }
    public var extraVertexMass: [Double] {
        get { workingExtraVertexMass }
        set {
            workingExtraVertexMass=newValue
        }
    }
    // Internal solver reads are detached COW values; no mutable view escapes.
    var solverPositions: [Vector2] { workingPositions }
    var solverVelocities: [Vector2] { workingVelocities }
    var solverPreviousPositions: [Vector2] { workingPreviousPositions }
    var solverMasses: [Double] { workingMasses }
    var solverRegionAreaSum: Double { regions.reduce(0.0) { $0 + max($1.area,0) } }
    /// The gas/material targets already prepared by this internal step. Contact
    /// reads their aggregate without re-solving the equation of state or replacing
    /// missing/invalid values with the current (possibly compressed) geometry.
    var currentNumericalContactBulkTargetArea: Double {
        regions.reduce(0.0) { $0 + ($1.targetArea ?? $1.standardArea) }
    }

    private(set) var selectedEmptyExperimentPolicy: SelectedDryEmptyExperimentPolicy = .current
    private(set) var selectedPresetInflationExperimentPolicy: SelectedDryPresetInflationExperimentPolicy = .current
    private var selectedPresetInflationPolicyInstalled = false
    private var selectedEmptyPolicyInstalled = false
    private var selectedEmptyFreeContext: (SelectedEmptyFreeContext, UInt64)?
    public private(set) var selectedInstantaneousEmptyFilterCalls = 0


    public private(set) var ordinaryMaterialArchive: OrdinaryMaterialArchive?
    public private(set) var localNeckMaterialIdentity: String?
    public private(set) var localNeckMaterialSizeScale: Double?
    public private(set) var localNeckReservePolicy: String?
    /// Effective physical softness. Historical name retained for readback compatibility.
    public private(set) var localNeckComplianceSoftness: Double?
    // Historical name: this multiplies stiffness/tension, NOT compliance.
    private var localNeckComplianceScale: Double = 1
    private(set) var localNeckStandardStrain: [Int: Double] = [:]
    private(set) var localNeckRestLengths: [Int: Double] = [:]
    private var localNeckKeyframes: KeyframeSet?
    /// Gas load on the free membrane (R13/R14): switch for A/B diagnosis only.
    public static var gasLoadNeckResponse = true
    /// Contact moves without a penetration record, per vertex: bit 0 / 2 = displaced by
    /// a cross-balloon contact / swept by a window in this substep, bit 1 / 3 = in the
    /// previous one (rolled with the penetration record).
    private var gasLoadContactBits: [UInt8] = []
    private static let gasLoadPeerNow: UInt8 = 1, gasLoadSweepNow: UInt8 = 4
    /// Neck geometry derived from the authored standard keyframe (pure function of
    /// immutable keyframes and mouth region; recomputed when either changes).
    struct GasLoadNeck { let weights: [Double]; let rootA: Int; let rootB: Int; let endA: Int; let endB: Int }
    private var gasLoadNeckCache: (key: Int, neck: GasLoadNeck?)?
    /// Gas load (m^2 of free-equilibrium area that contact holds out and the free
    /// membrane carries instead) and the authored-path coordinate it reached.
    public private(set) var gasLoadArea: Double = 0
    public private(set) var gasLoadShapeCoordinate: Double = .nan
    /// This substep's contact-held drive for the load (set by the body goal).
    private var gasLoadHeldNow = false
    private var gasLoadDrive = 0.0
    private var gasLoadHeld = 0.0
    /// Restoring gain g of the current gas state (see gasLoadRestoringGain) and its cache.
    private var gasLoadCompliance = 0.0
    private var gasLoadGainCache: (key: [UInt64], gain: Double)?
    /// Authored path area at s = -1, -0.5, 0, 0.5, 1 (immutable keyframes).
    private var gasLoadPathCache: (key: Int, areas: [Double])?
    /// Load response time: twice the material response time (overdamped with it).
    private static let gasLoadSeconds = 0.24
    /// A vertex within this distance of one of the body's static wall planes rests on it (m).
    private static let gasLoadWallTouch = 0.0005
    /// Anti-windup bound of the load, as a multiple of the area contact holds out. A
    /// balloon boxed in by windows and other balloons has no free membrane to take the
    /// volume, so the integrated load would otherwise grow without limit. 1.5 is the
    /// largest value measured to keep every side-press case at or below its previous
    /// peak overlap (2 raised Round+Heart 0.6 from 1 to 6 pt^2; no cap to 19-23 pt^2).
    private static let gasLoadHeldBound = 1.5
    /// Local fill (Q63/R09, Q82/R10; see `localFillPoints`): switch for A/B diagnosis only.
    public static var localFillEnabled = true
    /// Local fill from the latex pressure response (see `advanceLocalFillPressure`) instead
    /// of the arrival-delay field (public for A/B diagnosis; the arrival model is
    /// `localFillPressureModel = false` with `localFillChainPlacement = false`). Notes nozzle
    /// puffs open LH, LS, BL, BR, RS, RH in turn (lobe stretch crossing half way at 5.2, 5.3,
    /// 5.6, 5.7, 6.0, 6.9 s; arrival model: all within 0.6 s, RH third); the cursor at the right
    /// head opens RH, RS, BR, BL, LS, LH. With chain placement, the edge limit of 0.2 and the
    /// slack ramp no fill frame of the seven families has an outline corner over 60 degrees
    /// beyond the authored one, and the neck-junction teeth (frames over 150 degrees) stay at
    /// the arrival model's count but for one frame of Notes puffs (sidepress-probe reqj cycle,
    /// injectn, inject, injecthold, injectsave). Below standard a part filled first stays fuller
    /// at rest (history, R09); at and above standard the authored path is the rest shape.
    public static var localFillPressureModel = true
    /// How far (coordinate) a part looks for its balance point in one substep: with the
    /// material response time this bounds how fast a part opens or closes (0.5: a whole part,
    /// deflated to standard, takes at least about a quarter second).
    public static var localFillReach = 0.5
    /// Membrane continuity between neighbouring parts the gas has reached (1/s).
    public static var localFillCoupling = 60.0
    /// A cross-section passes gas on once it is this far (in fill from deflated) toward its
    /// own open point (see `localFillPressureTables`).
    public static var localFillOpenFraction = 0.9
    /// Neck weight from which a vertex counts as the gas-carrying tube (A/B; below it the
    /// flare belongs to the body membrane).
    public static var localFillTubeWeight = 1e-9
    /// How strongly a part's stretch at the standard shape depends on its width: 1 = uniform
    /// latex thickness, 0 = uniform stretch. 0.5 measured best (Bunny's ears open, Notes'
    /// head opens late).
    public static var localFillWidthExponent = 0.5
    /// Per-vertex tables of the pressure model (pure function of the immutable keyframes):
    /// pressure each part needs at each coordinate, the reference (widest part) curve the
    /// gas pressure starts from, and the coordinate past which a part passes gas on.
    struct LocalFillPressureTables {
        let conduct: [Bool]; let share: [Double]; let neighbours: [[Int]]
        let pressure: [[Double]]; let reference: [Double]; let openAt: [Double]
        let pStd: Double; let gasStiffness: Double
        let areaD: Double; let areaS: Double; let areaM: Double
    }
    private var localFillPressureCache: (key: Int, tables: LocalFillPressureTables?)?
    private static let localFillTableSteps = 400
    /// Per-vertex authored-path coordinate that lags behind the arriving gas; nil when
    /// settled (the body goal is then exactly the uniform authored shape).
    private var localFillLag: [Double]?
    /// Per-vertex delay (s) for the gas from the latest injection source to arrive; nil
    /// without a source.
    private var localFillDelay: [Double]?
    /// Recent uniform coordinates (local clock s, coordinate) back to the longest delay.
    private var localFillHistory: [Double] = []
    private var localFillClock = 0.0
    /// Seconds since the source was noted without the gas rising (an unused source expires).
    private var localFillSourceIdle = 0.0
    /// Uniform coordinate of the latest body goal and the one the last advance saw.
    private var localFillCoordinate: Double = .nan
    private var localFillLastCoordinate: Double = .nan
    /// Standard-keyframe geometry of the cavity (pure function of the immutable keyframes).
    struct LocalFillGeometry {
        let width: [Double]; let neighbours: [[(Int, Double)]]; let size: Double
        /// Plain lengths of the same graph (outline edges and inscribed-circle chords).
        let lengths: [[(Int, Double)]]
    }
    private var localFillGeometryCache: (key: Int, geometry: LocalFillGeometry?)?
    /// Vertices within `localFillChannelReach` own widths of each vertex through the cavity
    /// (pure function of the geometry and the reach).
    private var localFillReachCache: (key: Int, reach: Double, near: [[Int]])?
    private var localFillScratch: [Vector2] = []
    private var localFillEdgeScratch: [Vector2] = []
    private var localFillWalkCoordinate: [Double] = [], localFillWalkPressure: [Double] = []
    /// Last local-fill goal and the exact inputs it came from (a pure function of them).
    private var localFillGoalCache: (s0: Double, lag: [Double], mode: Int, chain: Bool, edge: Double, region: ObjectIdentifier,
                                     keyframes: [[Vector2]], result: (points: [Vector2], area: Double, offsets: [Double]))?
    /// Time scale of the delay (public for A/B diagnosis only): the gas reaches a vertex
    /// one cavity size (sqrt of the standard area) away, through parts as wide as the
    /// widest part, this much later. It is the user's minimum time for a large gas change
    /// (Q20, 0.5 s). The far end of the Notes chain (about 2.8 sizes) then fills about
    /// 1.4 s after the nozzle, and every part has caught up 1.4 s + a few material
    /// response times after the gas stops (the Q82 short gates asked for near-uniform
    /// progress 2 s after reaching standard). 0.7 s keeps the Notes order; 0.35 s puts
    /// the beam before the left stem (sidepress-probe reqj injectn).
    public static var localFillSeconds = 0.5
    /// Narrow-part resistance (public for A/B diagnosis only): path cost per metre is
    /// w_widest / w (design 2.4 used (w_ref / w_k)^gamma). Exponent 1 is the one the
    /// Notes order needs: 0 (plain distance) puts the beam before the left stem, and 2
    /// delays the far lobes by seconds so that the order is lost.
    public static var localFillNarrowExponent = 1.0
    /// No part follows the arriving gas faster than the membrane itself responds (the
    /// material response time, half of `gasLoadSeconds`): at the source too the goal
    /// moves smoothly, also when a new source starts on a part that was still lagging.
    private static var localFillResponseSeconds: Double { 0.5 * gasLoadSeconds }
    /// Below standard a lagging part keeps at least this share of the cavity's progress
    /// from deflated (public for A/B diagnosis only). Without it a far narrow part of a
    /// long outline (Treble's upper spiral, about 2 s from the nozzle) stayed nearly
    /// deflated through several puffs, crumpled, and once folded across itself (a world
    /// saved then did not restore). With a half (or 0.3) the Notes order and the
    /// cursor/nozzle contrast stay as without it (sidepress-probe reqj inject/injectn).
    public static var localFillLeastShare = 0.5
    /// Largest change of a goal edge, as a share of its uniform length, that the local
    /// fill may make by putting the edge's two ends at different coordinates (public for
    /// A/B diagnosis only; see `localFillLimit`). A fold needs the whole length; 0.25
    /// still left junction teeth while filling from empty (sidepress-probe reqj cycle:
    /// Round 18, Notes 17 frames over 150 degrees), 0.15 has them at the level without
    /// the neck rule, and 0.1 delays the narrow left stem of Notes behind the beam
    /// (nozzle order LH>BL>LS instead of LH>LS>BL).
    public static var localFillEdgeChange = 0.15
    /// The same limit for the pressure model (its parts differ more). With chain placement
    /// 0.2 keeps the Notes order (RH opens 1.6 s after LH; 0.15: 0.85 s) and an inflate-to-
    /// standard ramp from empty without corners over 60 degrees (0.25: one Notes frame at
    /// 71-81 degrees at the neck flare).
    public static var localFillPressureEdgeChange = 0.2
    /// Pressure model: share of the way from deflated to standard over which the goal's
    /// edge-change allowance grows from 0 to its full value (see `localFillPoints`). Without it
    /// the first puff from empty buckled a hook into the slack neck (Bunny cursor puffs: 4
    /// frames over 150 degrees vs 0); 0.25 still left 4, 0.5 and 1 none.
    public static var localFillSlackRamp = 0.5
    static var localFillEdgeNow: Double { localFillPressureModel ? localFillPressureEdgeChange : localFillEdgeChange }
    /// Pressure model goal: how far ahead of the cavity a part may be shown, as a share of
    /// the cavity's own fill (see `localFillPoints`).
    public static var localFillAhead = 1.0
    /// Goal from the coordinate field by chain placement (`localFillPlace`) instead of every
    /// vertex on its own authored path (public for A/B diagnosis only). With the pressure model
    /// the per-vertex goal put Notes' closed right head across the open left stem and added
    /// teeth to fast fills (reqj cycle, frames over 150 degrees: Notes 23 vs 14, Bunny 6 vs 0).
    public static var localFillChainPlacement = true
    /// How the neck tube takes the area-keeping shift (public for A/B diagnosis only; see
    /// `localFillPoints`): 0 like the body, 1 never, 2 only up to the standard shape.
    public static var localFillNeckShiftMode = 2
    /// Internal gas channel (Q82; public for A/B, off by default; see `localFillChannelDelays`):
    /// a part narrower than a wider chamber the gas reaches after it, close by, passes the gas
    /// on and swells only later, by this many `localFillSeconds` per unit of ln(chamber width /
    /// own width). 0 is off. At 2 (with the cap of 3) the Notes nozzle order read on the
    /// authored path (probe p_* columns, crossing 0.62) is LH=LS 2.08 > BL 2.48 > BR 2.85 >
    /// RH 3.12 > RS 3.22 s (base: RS 2.90 before RH 3.23), but with the probe's blend-aligned
    /// lobe progress RS still leads RH by 0.05 s and BL passes LS by 0.03 s, and the cursor-
    /// minus-nozzle contrast falls by 1-5 % in six families (sidepress-probe reqj
    /// inject/injectn). Not the default for that reason.
    public static var localFillChannel = 0.0
    /// How far (multiples of the part's own width, through the cavity) the wider chamber of
    /// `localFillChannel` may lie (public for A/B diagnosis only).
    public static var localFillChannelReach = 1.5
    /// No part waits longer than this multiple of its own arrival delay (0: no cap; public
    /// for A/B diagnosis only): near the source the injected gas is there at once. Without a
    /// cap a cursor in a narrow tip held back the injected part itself (cursor contrast Heart
    /// -21 %, Bunny -12 %, Rabbit-Cookie -15 % at lfchan 2); 3 leaves -1..-5 % (Rabbit-Cookie
    /// +14 %); 1 moved the Notes left stem behind the beam.
    public static var localFillChannelCap = 3.0
    /// The neck tube and flare (`gasLoadNeck` weight > 0) take no channel delay (A/B only;
    /// measured to change little).
    public static var localFillChannelSkipsNeck = false
    /// The lag is dropped once every vertex is within this of the uniform coordinate
    /// (1e-4 of the deflated -> standard path, a few micrometres of outline).
    private static let localFillSettled = 1e-4
    private var localNeckTargetArea: Double?
    private var localNeckTargetLengths: [Int: Double] = [:]
    private var localMaterialBirthWindowOpen = true
    public private(set) var localMaterialFailure: LocalNeckMaterialRecipe.Failure?
    // Dormant selected-reference owner certificate. Only the authenticated
    // unpublished birth factory below can install it; no live migration exists.
    private struct DryReferenceInstallation {
        let bodyIndex: Int
        let descriptor: DryBodyReferenceDescriptor
        let evaluator: BodyGasReference
        let rests: [Double]
        let bodyVertices: [Int]
        let bodyEdges: [Int]
        let localEdges: [Int]
    }
    private var dryReferenceInstallation: DryReferenceInstallation?
    private var selectedTerminalReference: ShortTerminalGeometryReference?
    private struct SelectedReferenceGoal: Codable {
        let area: Double
        let coordinate: Double
        let points: [Vector2]
        let edgeLengths: [Int: Double]
    }
    private var selectedReferenceGoals: [Int: SelectedReferenceGoal] = [:]
    private var selectedDryEnvironment = GasEnvironment.standardAir
    private var selectedBodyGoalMoles: Double?
    // The gas projection resolves this pass's demand once. Later material
    // operators consume that target while solving their own live pose/RHS.
    // This scope ends on every return from projectInternalConstraints.
    private var materialPassUsesPreparedSelectedTargets = false

    // Isolated material-tail adapter. Native default remains disabled.
    private var materialTailRowCandidateEnabled = false
    private var materialTailRowCandidateProfile: UnifiedMaterialProfile?
    private var materialTailRowCandidateRevision: UInt64?
    private var materialTailRowCandidateBodyIndex: Int?

    func setMaterialTailRowCandidateEnabled(_ enabled: Bool) {
        materialTailRowCandidateEnabled = enabled
        materialTailRowCandidateProfile = nil
        materialTailRowCandidateRevision = nil
        materialTailRowCandidateBodyIndex = nil
    }

    /// The constitutive profile is immutable and independent of vertex pose.
    /// Reuse it while this body's existing owner revision and material inputs match.
    private func refreshMaterialTailRowCandidateProfile(options: SolverOptions,
                                                        installed: DryReferenceInstallation) throws -> UnifiedMaterialProfile {
        try provenanceCheckThread()
        guard materialTailRowCandidateEnabled,
              dryReferenceInstallation?.bodyIndex == installed.bodyIndex,
              regions.indices.contains(installed.bodyIndex),
              regions[installed.bodyIndex].hasSelectedDryGasReference,
              provenanceRevision < UInt64.max else {
            throw SelectedDryReferenceFailure.missingGeometry
        }
        let ownerRevision = "\(provenanceIncarnation)"
        let region = regions[installed.bodyIndex]
        if let profile = materialTailRowCandidateProfile,
           materialTailRowCandidateRevision != nil,
           materialTailRowCandidateBodyIndex == installed.bodyIndex,
           profile.ownerRevision == ownerRevision,
           profile.law == law,
           profile.materialScale == options.tensionScale,
           profile.thicknessScale == region.thicknessScale,
           profile.evaluationCeiling == 2 * law.lambdaMax {
            return profile
        }
        let profile = try UnifiedMaterialProfile(
            law: law, kind: .rangePreservingSaturatingC2,
            sourceCanonical: "r13-base-8158b6d55c6db3d41c3e47f85a1fc90b17603097235f3bb963345d9fd3aa1ed7-material-tail-r1",
            ownerRevision: ownerRevision,
            materialScale: options.tensionScale,
            thicknessScale: region.thicknessScale,
            evaluationCeiling: 2 * law.lambdaMax, enabled: true)
        materialTailRowCandidateProfile = profile
        materialTailRowCandidateRevision = provenanceRevision
        materialTailRowCandidateBodyIndex = installed.bodyIndex
        return profile
    }
    private static let selectedCompositionVersion = "rigid-terminal-seam-midpoint-chord-v1"
    private static let selectedShapeFitVersion = "selected-shape-matching-unique-composed-rigid-v1"
    private static let selectedScratchVersion = "selected-mass-translation-scratch-reference-v1"
    // Arithmetic diagnostics only; a completed filter is not a published frame.
    private(set) var selectedPassiveFilterCalls = 0
    private(set) var selectedPassiveFilterCertified = 0
    private(set) var selectedPassiveFilterIdentity = 0
    private(set) var selectedPassiveFilterFailures = 0
    private(set) var selectedPassiveFilterLastReceipt: SelectedPassiveVibrationFilter.Receipt?

    var hasSelectedDryGasReference: Bool { dryReferenceInstallation != nil }
    /// `selectedGasReferenceIdentity != nil`, without building the identity string.
    var hasSelectedGasReferenceIdentity: Bool { dryReferenceInstallation != nil && selectedTerminalReference != nil }
    var selectedGasReferenceIdentity: String? {
        guard let installed = dryReferenceInstallation, let terminal = selectedTerminalReference else { return nil }
        return installed.descriptor.semanticIdentity + "/" + terminal.identity + "/" + Self.selectedCompositionVersion
            + "/" + SelectedPassiveVibrationFilter.version + "/" + Self.selectedShapeFitVersion
            + "/" + Self.selectedScratchVersion
            + (selectedEmptyExperimentPolicy == .current ? "" : "/" + selectedEmptyExperimentPolicy.identity)
            + (selectedPresetInflationExperimentPolicy == .current ? "" : "/" + selectedPresetInflationExperimentPolicy.identity)
    }

    /// Last validated target metadata only. Safe for failure diagnostics: no
    /// inverse, mutation, or claim that the current failed pose is accepted.
    func lastValidatedSelectedDisplayShapeCoordinate(regionIndex: Int) -> Double? {
        guard hasSelectedDryGasReference, regions.indices.contains(regionIndex),
              let goal = selectedReferenceGoals[regionIndex], goal.coordinate.isFinite else { return nil }
        return goal.coordinate
    }

    func validateSelectedReferenceGoals() throws {
        guard let installed = dryReferenceInstallation else { return }
        try checkLocalMaterialFailure()
        guard let nz = nozzle, let bodyGoal = try selectedGoal(installed.bodyIndex),
              let terminalGoal = try selectedGoal(nz.regionIndex),
              selectedBodyGoalMoles == regions[installed.bodyIndex].moles,
              r141MaterialScalarDemand(regions[installed.bodyIndex])?.area == bodyGoal.area,
              bodyGoal.coordinate.isFinite, terminalGoal.coordinate.isFinite,
              bodyGoal.points.count == vertexCount, terminalGoal.points.count == vertexCount else {
            throw SelectedDryReferenceFailure.missingGeometry
        }
    }


    // Explicit failure channel for checked adapter calls. World quarantine owns
    // failure publication; this does not claim rollback of prior metadata.
    func abortSelectedGasReference(_ error: Error) {
        let reason = "selected_dry_reference: \(error)"
        refuseLocalMaterial(.invalidMaterialState(reason))
        abortOpenSubstep(cause: reason)
    }
    func checkSelectedGasReference() throws {
        try provenanceCheckThread()
        try checkLocalMaterialFailure()
    }

    private func refuseLocalMaterial(_ failure: LocalNeckMaterialRecipe.Failure) {
        if localMaterialFailure == nil { localMaterialFailure = failure }
    }
    public func setKeyframeSet(_ value: KeyframeSet?) throws {
        if let frozen = localNeckKeyframes, value != frozen {
            throw LocalNeckMaterialRecipe.Failure.unsupportedControl("keyframes")
        }
        keyframeSet = value
    }
    var localMaterialTargetCache: (area: Double?, lengths: [Int: Double]) {
        (localNeckTargetArea, localNeckTargetLengths)
    }
    private func invalidateLocalMaterialTargets() {
        localNeckTargetArea = nil
        localNeckTargetLengths.removeAll(keepingCapacity: true)
    }
    /// Hot-path check: material identity, rest lengths and references only change
    /// at construction, rebuild and restore, which run the full check below.
    private func checkLocalMaterialFailure() throws {
        if let failure = localMaterialFailure { throw failure }
    }
    private func checkLocalMaterialState() throws {
        if let failure = localMaterialFailure { throw failure }
        guard localNeckMaterialIdentity != nil else {
            guard dryReferenceInstallation == nil,
                  regions.allSatisfy({ if case .legacyFrozen = $0.selectedFluidReference { return true }; return false }) else {
                throw LocalNeckMaterialRecipe.Failure.invalidMaterialState("dry reference without material owner")
            }
            return
        }
        guard let scale = localNeckMaterialSizeScale, scale.isFinite, (0.0625...16).contains(scale),
              localNeckReservePolicy == LocalNeckMaterialRecipe.scalePolicyIdentity,
              (ordinaryMaterialArchive?.recipeIdentity == localNeckMaterialIdentity &&
                 ordinaryMaterialArchive?.scalePolicyIdentity == localNeckReservePolicy &&
                 ordinaryMaterialArchive?.constitutiveLawIdentity == law.materialIdentity &&
                 ordinaryMaterialArchive?.effectiveLatexMass == latexMass && ordinaryMaterialArchive?.effectiveReferenceLambdaStd == materialReferenceLambdaStd &&
                 (ordinaryMaterialArchive?.schemaVersion == 2 || ordinaryMaterialArchive?.preservesRegisteredAssetMaterial == true) &&
                 ordinaryMaterialArchive?.softnessPolicyIdentity == OrdinaryLocalNeckSoftness.identity),
              let softness = localNeckComplianceSoftness,
              localNeckComplianceScale == (try? OrdinaryLocalNeckSoftness.stiffnessGain(softness)),
              keyframeSet == localNeckKeyframes,
              let body = regions.first(where: { !$0.isThroat }),
              let reference = body.localMaterialReference,
              reference == LocalNeckThermodynamicReference(body),
              body.mechanicalPerimeter0 == body.edgeIDs.reduce(0, { $0 + restEdgeLengths[$1] }),
              localNeckRestLengths.allSatisfy({ restEdgeLengths[$0.key] == $0.value }),
              regions.allSatisfy({ ($0.targetArea ?? $0.standardArea).isFinite && ($0.targetArea ?? $0.standardArea) > 0 }) else {
            throw LocalNeckMaterialRecipe.Failure.invalidMaterialState("reference or target changed")
        }
        let selected = regions.indices.filter {
            if case .dryBody = regions[$0].selectedFluidReference { return true }; return false
        }
        if let installed = dryReferenceInstallation {
            guard selected == [installed.bodyIndex], regions.indices.contains(installed.bodyIndex),
                  let terminal = selectedTerminalReference,
                  terminal.identity == installed.descriptor.terminalPressureVersion + "/" + installed.descriptor.terminalGeometryVersion,
                  case let .dryBody(binding) = regions[installed.bodyIndex].selectedFluidReference,
                  binding.evaluator === installed.evaluator,
                  binding.descriptor == installed.descriptor,
                  binding.descriptor.mechanicalMaterialArchive == ordinaryMaterialArchive,
                  binding.descriptor.holeMaterialIdentity == nil,
                  binding.descriptor.sizeScale == localNeckMaterialSizeScale,
                  restEdgeLengths == installed.rests,
                  regions[installed.bodyIndex].vertexIDs == installed.bodyVertices,
                  regions[installed.bodyIndex].edgeIDs == installed.bodyEdges,
                  // keys.sorted() == localEdges, without sorting: localEdges strictly
                  // increasing, same count, and every entry a key.
                  localNeckRestLengths.count == installed.localEdges.count,
                  zip(installed.localEdges, installed.localEdges.dropFirst()).allSatisfy({ $0 < $1 }),
                  installed.localEdges.allSatisfy({ localNeckRestLengths[$0] != nil }),
                  regions.allSatisfy({ $0.selectedFluidStockIsValid }) else {
                throw LocalNeckMaterialRecipe.Failure.invalidMaterialState("selected dry reference binding changed")
            }
            try binding.descriptor.validate(expected: installed.descriptor)
        } else if !selected.isEmpty {
            throw LocalNeckMaterialRecipe.Failure.invalidMaterialState("selected dry reference missing owner certificate")
        }
    }
    // Contact provenance lifecycle: one synchronous owner, never scratch history.
    private enum ProvenancePhase: Equatable { case building, ready, open, quarantined }
    private var provenancePhase: ProvenancePhase = .building
    private var provenanceOwner: SparseContactCoverage?
    private var provenanceBudget: RestorationWorkBudget?
    private var provenancePending: CoverageStage?
    private var provenanceFrameID: UInt64?
    private var provenanceStandaloneMode = false
    private var provenanceStandaloneFrame: UInt64 = 0
    private let provenanceLease = NSRecursiveLock()
    private var provenanceThread: Thread?
    private var provenanceCallback = false
    private var provenanceProjectionCallback = false
    static func withProvenanceObservation<T>(_ action: () -> T) -> T {
        let state = ProvenanceThreadState.current
        let old = state.observationDepth
        if old == 0 && state.projectionDepth == 0 {
            state.observationFailure = nil
        }
        state.observationDepth = old + 1
        defer { state.observationDepth = old }
        return action()
    }
    private var provenanceRevision: UInt64 = 0
    private var provenanceCurrentNodes = 0
    private var provenanceCurrentPair: (Int, Int)?
    private var provenanceStoredWitness: [String:Any]?
    public private(set) var provenanceFirstFailureWitness: [String:Any]? {
        get { provenanceLease.lock(); defer { provenanceLease.unlock() }; return provenanceStoredWitness }
        set { provenanceLease.lock(); defer { provenanceLease.unlock() }; provenanceStoredWitness = newValue }
    }
    private var provenanceStoredFailure: String? {
        // Every non-nil write (first failure, setter, transactional restore) advances the
        // process-wide failure epoch; see `provenanceFailureEpoch`.
        didSet { if provenanceStoredFailure != nil { _ = SoftBalloon.provenanceFailureEpoch.wrappingAdd(1, ordering: .releasing) } }
    }
    /// Count of non-nil writes to any body's stored provenance failure. A body's failure can only
    /// become non-nil through such a write, so bodies all found clean at one epoch value are still
    /// clean while the epoch keeps that value (`PhysicsWorld.checkProvenanceBodyFailures`).
    static let provenanceFailureEpoch = Atomic<UInt64>(0)
    public private(set) var provenanceFailureReason: String? {
        get { provenanceLease.lock(); defer { provenanceLease.unlock() }; return provenanceStoredFailure }
        set { provenanceLease.lock(); defer { provenanceLease.unlock() }; provenanceStoredFailure = newValue }
    }
    public var provenanceIncarnation: UUID {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        return provenanceOwner?.committed?.bodyIncarnation ?? provenanceBuildingID
    }
    public var provenanceCommittedGeneration: UInt64 {
        provenanceLease.lock(); defer { provenanceLease.unlock() }; return provenanceOwner?.committed?.generation ?? 0
    }
    private var provenanceBuildingID = UUID()

    private func provenanceFail(_ reason: String) -> ContactLifecycleFailure {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        let state = ProvenanceThreadState.current
        if (state.observationDepth > 0 || state.projectionDepth > 0), state.observationFailure == nil {
            state.observationFailure = reason
        }
        if provenanceStoredFailure == nil { provenanceStoredFailure = reason }
        let firstReason = provenanceStoredFailure ?? reason
        // A short identification of the first failure. The former multi-MB pose,
        // episode and value-capture dump was serialized here on the refusal path.
        if provenanceFirstFailureWitness == nil {
            provenanceFirstFailureWitness = ["reason":firstReason,"phase":String(describing:provenancePhase),
                "revision":String(provenanceRevision),"frameID":provenanceFrameID.map { String($0) as Any } ?? NSNull()]
        }
        return ContactLifecycleFailure(reason:firstReason,ownerWitness:provenanceFirstFailureWitness)
    }
    private func provenanceCheckThread() throws {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        let state = ProvenanceThreadState.current
        if let owner = provenanceThread, owner !== state.thread {
            throw provenanceFail("contact_provenance_wrong_executor")
        }
        if provenanceCallback || state.observationDepth > 0 {
            throw provenanceFail("contact_provenance_reentrant_mutation")
        }
    }
    private func provenanceCheckLifecycleControl() throws {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        try provenanceCheckThread()
        guard !provenanceProjectionCallback,
              ProvenanceThreadState.current.projectionDepth == 0 else {
            throw provenanceFail("contact_provenance_projection_lifecycle_reentry")
        }
    }
    private func provenanceProject(_ action: () -> Void) {
        provenanceLease.lock(); let old = provenanceProjectionCallback; provenanceProjectionCallback = true; provenanceLease.unlock()
        let state = ProvenanceThreadState.current
        let depth = state.projectionDepth
        if depth == 0 && state.observationDepth == 0 {
            state.observationFailure = nil
        }
        state.projectionDepth = depth + 1
        defer {
            state.projectionDepth = depth
            provenanceLease.lock(); provenanceProjectionCallback = old; provenanceLease.unlock()
        }
        action()
        if let reason = state.observationFailure {
            _ = provenanceFail(reason)
        }
    }
    private func provenancePoseMutationAllowed() -> Bool {
        do {
            try provenanceCheckThread()
            guard provenanceThread != nil, provenanceFailureReason == nil,
                  provenancePhase == .open || provenancePhase == .building else {
                throw provenanceFail("contact_provenance_unowned_pose_write")
            }
            return true
        } catch { return false }
    }
    private func provenanceObserve<T>(_ action: () -> T) -> T {
        provenanceLease.lock(); let old = provenanceCallback; provenanceCallback = true; provenanceLease.unlock()
        defer { provenanceLease.lock(); provenanceCallback = old; provenanceLease.unlock() }
        let result = SoftBalloon.withProvenanceObservation(action)
        if let reason = ProvenanceThreadState.current.observationFailure {
            _ = provenanceFail(reason)
        }
        return result
    }
    private func recordAuthoredDBirthStage(_ name:String) {
        guard runtimeBackend == .reference, terminalConstraintCalls == 0,
              ProcessInfo.processInfo.environment["BALLOON_R141_RUN_PHASE"]?.hasPrefix("authored-d") == true,
              let nz=nozzle, regions[nz.chamberIndex].moles == 0 else { return }
        var row:[String:Any] = ["event":"r141-authored-d-first-stage","stage":name,
            "positions":workingPositions.map{[$0.x,$0.y]},
            "roots":[nz.rootA,nz.rootB],"bodyNeighbors":[prevVertex[nz.rootA],nextVertex[nz.rootB]],
            "regions":regions.map{["name":$0.name,"area":$0.area,
                "targetArea":$0.targetArea as Any? ?? NSNull(),"moles":$0.moles] as [String:Any]}]
        row["localMaterialInstalled"]=localNeckMaterialIdentity != nil
        row["localNeckEdgeCount"]=localNeckRestLengths.count
        row["localNeckTargetArea"]=localNeckTargetArea as Any? ?? NSNull()
        let near=[prevVertex[nz.rootA],nz.rootB]
        row["rootLocalEdges"]=near.map{["edge":$0,"rest":localNeckRestLengths[$0] as Any? ?? NSNull(),
            "target":localNeckTargetLengths[$0] as Any? ?? NSNull()] as [String:Any]}
        row["bendingGoal"]=bendingGoal.map{[$0.x,$0.y]}
        row["bendingScale"]=bendingScale
        if let data=try? JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]) {
            FileHandle.standardError.write(data); FileHandle.standardError.write(Data([10]))
        }
    }
    private let ownedLocalPointObservationEnabled = ProcessInfo.processInfo.environment["BALLOON_R141_LOCAL_POINT_STAGES"] == "1"
    private var ownedLocalPointObservationOrdinal = 0
    private func recordOwnedLocalPointStage(_ name: String) {
        guard ownedLocalPointObservationEnabled, runtimeBackend == .ownedProduction else { return }
        ownedLocalPointObservationOrdinal += 1
        let ids = [44,45,46,149,150,151].filter { $0 < workingPositions.count }
        let points: [[String:Any]] = ids.map { i in
            ["id":i,"position":[workingPositions[i].x,workingPositions[i].y],
             "previous":[workingPreviousPositions[i].x,workingPreviousPositions[i].y]]
        }
        let row: [String:Any] = ["event":"r141-owned-local-point-stage", "stage":name,
            "ordinal":ownedLocalPointObservationOrdinal,"revision":provenanceRevision,
            "points":points]
        if let data=try? JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]) {
            FileHandle.standardError.write(data); FileHandle.standardError.write(Data([10]))
        }
    }
    private func provenanceStageHook(_ name: String) {
        recordOwnedLocalPointStage(name)
        recordAuthoredDBirthStage(name)
        noteReferenceBendingStage(name)
        if let hook = SoftBalloon.diagnosticAnyStageHook { hook(name, self) }
        if runtimeBackend == .ownedProduction { return }
        provenanceObserve { SoftBalloon.diagnosticStageHook?(name,self) }
    }
    private func provenancePoints(_ q: [Vector2]) -> [CoveragePoint] { q.map { CoveragePoint($0.x,$0.y) } }
    private func provenanceBits(_ q: [Vector2]) -> [UInt64] { q.flatMap { [$0.x.bitPattern,$0.y.bitPattern] } }
    // Compare binary64 identity without allocating temporary 2*N words. This
    // is not cached authority: root/policy/receipt/owner checks still run.
    private func provenancePoseBitsEqual(_ bits: [UInt64], _ q: [Vector2]) -> Bool {
        guard bits.count / 2 == q.count, bits.count % 2 == 0 else { return false }
        for i in q.indices {
            if bits[2*i] != q[i].x.bitPattern || bits[2*i+1] != q[i].y.bitPattern { return false }
        }
        return true
    }

    // Immutable eligibility inputs are copied as Swift value arrays. One entry
    // per body; never a cached root, stage, pose, generation or admission grant.
    private struct ProvenanceDomainKey: Equatable {
        let body: ObjectIdentifier
        let owner: ObjectIdentifier
        let incarnation: UUID
        let topologyVersion: UInt64
        let schema: String
        let vertexCount: Int
        let successors: [Int]
        let regionOwners: [Int]
        let regionNames: [String]
        let minimumRing: Int
        let maximumPairCount: Int
    }
    private struct ProvenanceDomainMetadata {
        let key: ProvenanceDomainKey
        let policyRevision: UInt64
        let policy: [UInt8]
        let pairs: [CoveragePair]
    }
    private var provenanceDomainMetadata: ProvenanceDomainMetadata?

    // r22 candidate: immutable transaction-local authority for exactly three
    // selected terminal endpoint scans. This is not physical coverage or a pose cache.
    private enum TerminalEndpointScanFailure: String, Error {
        case policyChanged = "terminal_endpoint_scan_policy_changed"
        case staleDomain = "terminal_endpoint_scan_stale_domain"
        case invalidPose = "terminal_endpoint_scan_invalid_pose"
    }
    private enum TerminalEndpointScanResult {
        case complete([(Int, Int)])
        case refused(TerminalEndpointScanFailure)
    }
    private struct TerminalEndpointDomain {
        let body: ObjectIdentifier
        let owner: SparseContactCoverage
        let root: CoverageRoot
        let metadata: ProvenanceDomainMetadata
        let revision: UInt64
        let frameID: UInt64?
        let executor: Thread
        let budget: RestorationWorkBudget
    }

    private func captureTerminalEndpointDomain(_ expected: [Vector2],
        budget: RestorationWorkBudget) throws -> TerminalEndpointDomain {
        // Enclose existing authentication and capture in the SAME lock scope.
        // Preserve lease -> policy order, including recursive validation locks.
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        SoftBalloon.provenancePolicyLock.lock(); defer { SoftBalloon.provenancePolicyLock.unlock() }
        try provenanceValidateRoot(expected)
        guard let owner = provenanceOwner, let root = owner.committed,
              let metadata = provenanceDomainMetadata, let executor = provenanceThread,
              metadata.key.body == ObjectIdentifier(self),
              metadata.key.owner == ObjectIdentifier(owner),
              metadata.key.incarnation == root.bodyIncarnation,
              metadata.key.topologyVersion == root.topologyVersion,
              metadata.key.schema == "v2-shared-endpoint-exclusion",
              metadata.key.vertexCount == vertexCount,
              metadata.key.successors == nextVertex,
              metadata.key.regionOwners == regionOfVertex,
              metadata.key.regionNames == regions.map({ $0.name }),
              metadata.key.maximumPairCount == SparseContactCoverage.maximumPairCount,
              metadata.pairs == root.pairs, metadata.policy == root.eligibilityPolicy else {
            throw TerminalEndpointScanFailure.staleDomain
        }
        let domain = TerminalEndpointDomain(body: ObjectIdentifier(self), owner: owner,
            root: root, metadata: metadata, revision: provenanceRevision,
            frameID: provenanceFrameID, executor: executor, budget: budget)
        if let failure = terminalEndpointDomainFailure(domain) { throw failure }
        return domain
    }

    private func terminalEndpointDomainFailure(_ domain: TerminalEndpointDomain) -> TerminalEndpointScanFailure? {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        SoftBalloon.provenancePolicyLock.lock(); defer { SoftBalloon.provenancePolicyLock.unlock() }
        // Revision equality rejects same-value writes and A -> B -> A. The
        // unchanged saturating setter remains the sole policy mutation path.
        guard domain.metadata.policyRevision == SoftBalloon.provenanceStoredPolicyRevision,
              domain.metadata.key.minimumRing == SoftBalloon.provenanceStoredMinRing else {
            return .policyChanged
        }
        guard domain.body == ObjectIdentifier(self), provenanceOwner === domain.owner,
              domain.owner.committed === domain.root,
              provenanceRevision == domain.revision, provenancePhase == .open,
              provenanceFrameID == domain.frameID, provenanceBudget === domain.budget,
              provenanceThread === domain.executor, domain.executor === Thread.current,
              !provenanceCallback, !provenanceProjectionCallback,
              ProvenanceThreadState.current.observationDepth == 0,
              ProvenanceThreadState.current.projectionDepth == 0,
              provenanceStoredFailure == nil,
              let current = provenanceDomainMetadata, current.key == domain.metadata.key,
              current.policyRevision == domain.metadata.policyRevision,
              current.policy == domain.metadata.policy, current.pairs == domain.metadata.pairs else {
            return .staleDomain
        }
        return nil
    }

    private func terminalEndpointPairs(in q: [Vector2], domain: TerminalEndpointDomain?) -> TerminalEndpointScanResult {
        // nil only comes from the unchanged non-selected/CCD-disabled branch.
        // A selected capture failure exits its caller; it cannot reach this path.
        guard let domain else { return .complete(countedPairs(in: q)) }
        if let failure = terminalEndpointDomainFailure(domain) { return .refused(failure) }
        guard q.count == domain.metadata.key.vertexCount,
              q.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return .refused(.invalidPose) }
        var result: [(Int, Int)] = []
        // Every authenticated pair, canonical order and directed endpoints.
        // No extra AABB array, sorting, pair pruning, or prior-pose result reuse.
        for pair in domain.metadata.pairs {
            let ids = pair.vertices
            let i = ids[0], j = ids[2]
            let a = q[i], b = q[ids[1]], c = q[j], d = q[ids[3]]
            if Swift.max(a.x, b.x) < Swift.min(c.x, d.x) || Swift.max(c.x, d.x) < Swift.min(a.x, b.x)
                || Swift.max(a.y, b.y) < Swift.min(c.y, d.y) || Swift.max(c.y, d.y) < Swift.min(a.y, b.y) { continue }
            if PolygonMath.segmentsIntersect(a, b, c, d) {
                result.append((i, j))
            }
        }
        // Locks do not span geometry; a policy/lifecycle change is a refusal.
        if let failure = terminalEndpointDomainFailure(domain) { return .refused(failure) }
        return .complete(result)
    }

    private func provenancePolicy() -> [UInt8] {
        SoftBalloon.provenancePolicyLock.lock(); defer { SoftBalloon.provenancePolicyLock.unlock() }
        // Exact policy serialization, including all current eligibility inputs.
        let text = "v2-shared-endpoint-exclusion|\(vertexCount)|\(SoftBalloon.foldSelfIntersectionMinRing)|\(SoftBalloon.provenancePolicyRevision)|\(nextVertex)|\(regionOfVertex)|" +
            regions.map { "\($0.name.utf8.count):\($0.name)" }.joined(separator:"|")
        return Array(text.utf8)
    }
    private func provenancePairs() throws -> [CoveragePair] {
        guard vertexCount >= 2 else { return [] }
        let pairLimit = (ordinaryMaterialArchive?.preservesRegisteredAssetMaterial == true && regions.contains(where: { $0.boundaryDomain != nil }))
            ? max(SparseContactCoverage.maximumPairCount, SelectedHoleContactDomain.hardPairEnvelope)
            : SparseContactCoverage.maximumPairCount
        var result: [CoveragePair] = []
        for i in 0..<(vertexCount-1) { for j in (i+1)..<vertexCount where isTrueSelfIntersectionPair(i,j) {
            guard result.count < pairLimit else { throw CoverageFailure.overflow }
            result.append(CoveragePair(i,nextVertex[i],j,nextVertex[j]))
        } }
        return result
    }
    private func verifyRegisteredHolePublication(_ candidate: [Vector2]) throws {
        if ordinaryMaterialArchive?.preservesRegisteredAssetMaterial == true,
           regions.contains(where:{$0.boundaryDomain != nil}),
           !(useCurrentNumericalEndpoint && provenanceFrameID != nil && currentNumericalPhysicalDomain != nil) {
            try validateRegisteredHoleBoundary(candidate)
        }
    }
    private func provenanceValidateRoot(_ expected: [Vector2]) throws {
        // Match existing commit lock order. Derived metadata never substitutes
        // for dynamic root/pose/owner validation or complete physical coverage.
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        // The root pose and the owner's own epoch check read only this body, which its
        // lease holds; they run outside the shared policy lock (every body validates its
        // root at the same time in the parallel body stages). The checks and their order
        // are unchanged.
        guard let owner = provenanceOwner, let root = owner.committed,
              provenancePoseBitsEqual(root.poseBits, expected) else {
            throw provenanceFail("contact_provenance_stale_root")
        }
        let (key, revision, policy) = try SoftBalloon.withDonutPublicationPolicyLock {
            () throws -> (ProvenanceDomainKey, UInt64, [UInt8]) in
            // The published key is reused when every field equals the key built below (the
            // same comparisons as its ==), without mapping the region names into a new array.
            let key: ProvenanceDomainKey
            if let c = provenanceDomainMetadata?.key, c.body == ObjectIdentifier(self), c.owner == ObjectIdentifier(owner),
               c.incarnation == root.bodyIncarnation, c.topologyVersion == root.topologyVersion,
               c.schema == "v2-shared-endpoint-exclusion", c.vertexCount == vertexCount,
               c.successors == nextVertex, c.regionOwners == regionOfVertex,
               c.regionNames.elementsEqual(regions.lazy.map { $0.name }),
               c.minimumRing == SoftBalloon.provenanceStoredMinRing,
               c.maximumPairCount == SparseContactCoverage.maximumPairCount {
                key = c
            } else {
                key = ProvenanceDomainKey(body: ObjectIdentifier(self), owner: ObjectIdentifier(owner),
                    incarnation: root.bodyIncarnation, topologyVersion: root.topologyVersion,
                    schema: "v2-shared-endpoint-exclusion", vertexCount: vertexCount,
                    successors: nextVertex, regionOwners: regionOfVertex, regionNames: regions.map { $0.name },
                    minimumRing: SoftBalloon.provenanceStoredMinRing,
                    maximumPairCount: SparseContactCoverage.maximumPairCount)
            }
            let cached = provenanceDomainMetadata.flatMap { $0.key == key ? $0 : nil }
            let revision = SoftBalloon.provenanceStoredPolicyRevision
            let policy = cached?.policyRevision == revision ? cached!.policy : provenancePolicy()
            guard root.eligibilityPolicy == policy else {
                throw provenanceFail("contact_provenance_stale_root")
            }
            let pairs: [CoveragePair]
            do { pairs = try cached?.pairs ?? provenancePairs() }
            catch { throw provenanceFail("contact_provenance_topology_capacity_\(error)") }
            guard root.pairs == pairs else { throw provenanceFail("contact_provenance_stale_root") }
            // Publish the root's own policy array (equal to `policy`, checked above), as the
            // pairs below are the root's: the next check then compares one shared buffer.
            return (key, revision, root.eligibilityPolicy)
        }
        _ = try owner.begin(epoch:provenancePoints(expected))
        // Publish only after the unchanged dynamic checks succeed. The policy
        // lock spans snapshot, comparison and publication of one snapshot: the
        // published key, revision and policy are the ones compared above, so a
        // concurrent write cannot create a mixed-revision cache.
        SoftBalloon.withDonutPublicationPolicyLock {
            provenanceDomainMetadata = ProvenanceDomainMetadata(key: key, policyRevision: revision,
                policy: policy, pairs: root.pairs)
        }
    }
    public func beginExplicitRebuild(reason: String) throws {
        try checkLocalMaterialState()
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        try provenanceCheckLifecycleControl()
        guard !reason.isEmpty else { throw provenanceFail("contact_provenance_missing_reset_reason") }
        provenanceThread = Thread.current
        if localNeckMaterialIdentity != nil { invalidateLocalMaterialTargets() }
        provenancePhase = .building; provenanceOwner = nil; provenancePending = nil
        provenanceDomainMetadata = nil
        provenanceBudget = nil; provenanceFailureReason = nil; provenanceBuildingID = UUID()
        guard provenanceRevision < UInt64.max else { throw provenanceFail("contact_provenance_revision_overflow") }
        provenanceRevision += 1
    }
    private func selectedProvenanceCoverage(pose:[CoveragePoint],pairs:[CoveragePair],policy:[UInt8],
        chargeExternalAttempt:(() -> Bool)?,chargeExternalNodes:((Int)->Bool)?) throws -> SparseContactCoverage {
        if ordinaryMaterialArchive?.preservesRegisteredAssetMaterial == true,
           regions.contains(where: { $0.boundaryDomain != nil }) {
            let cap = max(SparseContactCoverage.maximumPairCount, SelectedHoleContactDomain.hardPairEnvelope)
            return try SparseContactCoverage(pose:pose,pairs:pairs,topologyVersion:0,
                eligibilityPolicy:policy,bodyIncarnation:provenanceBuildingID,
                registeredHolePairCapacity:cap,
                chargeExternalAttempt:chargeExternalAttempt,chargeExternalNodes:chargeExternalNodes)
        }
        return try SparseContactCoverage(pose:pose,pairs:pairs,topologyVersion:0,
            eligibilityPolicy:policy,bodyIncarnation:provenanceBuildingID,
            chargeExternalAttempt:chargeExternalAttempt,chargeExternalNodes:chargeExternalNodes)
    }
    public func sealColdProvenance(reason: String) throws {
        localMaterialBirthWindowOpen = false
        try checkLocalMaterialState()
        provenanceLease.lock()
        do { try provenanceCheckLifecycleControl() } catch { provenanceLease.unlock(); throw error }
        if provenanceThread == nil { provenanceThread = Thread.current }
        provenanceLease.unlock()
        defer {
            provenanceLease.lock(); defer { provenanceLease.unlock() }
            if provenanceFrameID == nil { provenanceThread = nil }
        }
        guard provenancePhase == .building, !reason.isEmpty, workingPositions.count == vertexCount else {
            throw provenanceFail("contact_provenance_invalid_build_seal")
        }
        let policy = provenancePolicy()
        let pairs: [CoveragePair]
        do { pairs = try provenancePairs() }
        catch {
            provenancePhase = .quarantined; provenanceBudget = nil
            throw provenanceFail("contact_provenance_initialization_\(error)")
        }
        guard policy == provenancePolicy() else { throw provenanceFail("contact_provenance_policy_changed") }
        let temporary = RestorationWorkBudget()
        provenanceBudget = temporary
        do {
            let back = provenanceBack
            let owner = try selectedProvenanceCoverage(pose:provenancePoints(workingPositions),pairs:pairs,
                policy:policy,
                chargeExternalAttempt:{ back.body?.provenanceBudget?.consumeMotionCall() ?? false },
                chargeExternalNodes:{ n in
                    guard let body = back.body else { return false }; body.provenanceCurrentNodes += n; return true
                })
            let initialPose = workingPositions
            let stage = try owner.propose(provenancePoints(initialPose)) { input in
                SoftBalloon.provenancePhysicalPairCertificate(input,from:initialPose,to:initialPose,
                    successors:self.nextVertex,proved:[])
            }
            provenanceLease.lock(); defer { provenanceLease.unlock() }
            SoftBalloon.provenancePolicyLock.lock(); defer { SoftBalloon.provenancePolicyLock.unlock() }
            guard policy == provenancePolicy(), provenanceFailureReason == nil else {
                owner.discard(stage); throw provenanceFail("contact_provenance_policy_changed")
            }
        try checkLocalMaterialState()
            try verifyRegisteredHolePublication(workingPositions)
            let publishedRoot = try owner.commit(stage,target:provenancePoints(workingPositions),otherGates:true)
            provenanceOwner = owner; provenancePhase = .ready; provenanceBudget = nil
        } catch {
            provenancePhase = .quarantined; provenanceBudget = nil
            throw provenanceFail("contact_provenance_initialization_\(error)")
        }
    }
    public func prepareProvenanceFrame(frameID: UInt64) throws {
        try checkLocalMaterialFailure()
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        try provenanceCheckLifecycleControl()
        guard provenanceFrameID == nil, provenancePhase == .ready, provenanceFailureReason == nil else {
            throw provenanceFail("contact_provenance_frame_not_ready")
        }
        try provenanceValidateRoot(workingPositions)
        provenanceThread = Thread.current; provenanceFrameID = frameID
    }
    public func retireFrameLedger(frameID: UInt64) {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        guard provenanceFrameID == frameID, provenanceThread === Thread.current else { return }
        do { try provenanceCheckLifecycleControl() } catch { return }
        provenanceBudget = nil; provenanceFrameID = nil; provenanceThread = nil; provenanceStandaloneMode = false
    }
    public func abortOpenSubstep(cause: String) {
        if localNeckMaterialIdentity != nil { invalidateLocalMaterialTargets() }
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        do { try provenanceCheckLifecycleControl() } catch { return }
        guard provenancePhase == .open else { return }
        if let pending = provenancePending { provenanceOwner?.discard(pending) }
        provenancePending = nil; provenancePhase = .quarantined
        _ = provenanceFail(cause)
        if provenanceStandaloneMode, let frame = provenanceFrameID { retireFrameLedger(frameID:frame) }
    }
    private func provenanceBeginEpoch() throws {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        try provenanceCheckLifecycleControl()
        var createdStandalone = false
        defer {
            if createdStandalone && provenancePhase != .open, let frame = provenanceFrameID {
                retireFrameLedger(frameID:frame)
            }
        }
        if provenanceFrameID == nil {
            guard provenanceStandaloneFrame < UInt64.max else { throw provenanceFail("contact_provenance_frame_overflow") }
            provenanceStandaloneFrame += 1
            try prepareProvenanceFrame(frameID:provenanceStandaloneFrame)
            provenanceStandaloneMode = true; createdStandalone = true
        }
        guard provenanceFrameID != nil, provenancePhase == .ready, provenanceFailureReason == nil else {
            throw provenanceFail("contact_provenance_epoch_not_ready")
        }
        try provenanceValidateRoot(workingPositions)
        provenancePhase = .open; provenancePending = nil
        let budget = RestorationWorkBudget()
        let back = provenanceBack
        budget.physicalCertifier = { a,b,proved in
            guard let body = back.body else { return RestorationMotionResult(accepted:false,blockedPair:nil,reason:"missing_provenance_owner",nodes:0) }
            return body.provenanceCertify(from:a,to:b,proved:proved)
        }
        provenanceBudget = budget
    }
    private func provenanceCertify(from a: [Vector2], to b: [Vector2], proved: [RestorationPair]) -> RestorationMotionResult {
        provenanceCurrentNodes = 0; provenanceCurrentPair = nil
        do {
            try provenanceValidateRoot(a)
            guard let owner = provenanceOwner else { throw provenanceFail("contact_provenance_missing_owner") }
            if let old = provenancePending { owner.discard(old); provenancePending = nil }
            let stage = try owner.propose(provenancePoints(b)) { input in
                self.provenanceCurrentPair = (input.binding.key.vertices[0],input.binding.key.vertices[2])
                return SoftBalloon.provenancePhysicalPairCertificate(input,from:a,to:b,
                    successors:self.nextVertex,proved:proved)
            }
            provenancePending = stage
            return RestorationMotionResult(accepted:true,blockedPair:nil,reason:"certified",nodes:provenanceCurrentNodes,coverageStage:stage)
        } catch {
            let reason: String
            if case let CoverageFailure.pairRejected(detail) = error { reason = detail }
            else if case CoverageFailure.certificateBudget = error { reason = "terminal_motion_certificate_budget_exhausted" }
            else { reason = "contact_provenance_\(error)" }
            return RestorationMotionResult(accepted:false,blockedPair:provenanceCurrentPair.map { [$0.0, $0.1] },reason:reason,nodes:provenanceCurrentNodes)
        }
    }
    /// Internal composition seam used by the actual complete-coverage callback.
    /// The owner authenticates the root; this also binds the proof to its exact
    /// four material endpoints before recognizing an existing strict-axis proof.
    static func provenancePhysicalPairCertificate(_ input: CoveragePairInput,
        from a: [Vector2], to b: [Vector2], successors: [Int], proved: [RestorationPair]) -> CoveragePairOutput {
        let ids = input.binding.key.vertices
        guard restorationFloatingPointSupported(), !input.binding.eligibilityPolicy.isEmpty,
              (0...36).contains(input.binding.maxDepth), (1...1024).contains(input.binding.maxNodes),
              input.binding.state != nil || input.binding.initializing,
              ids.count == 4,
              ids[0] != ids[1], ids[0] != ids[2], ids[0] != ids[3],
              ids[1] != ids[2], ids[1] != ids[3], ids[2] != ids[3],
              a.count == b.count, successors.count == a.count,
              ids.allSatisfy({ $0 >= 0 && $0 < a.count }),
              successors[ids[0]] == ids[1], successors[ids[2]] == ids[3],
              input.start.count == 4, input.end.count == 4,
              input.start.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              input.end.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              input.binding.startBits.count == 8, input.binding.endBits.count == 8 else {
            return CoveragePairOutput(state:nil,binding:nil,weakCertified:false,weakNodes:0,orderedNodes:0,rejection:"physical_pair_binding")
        }
        // Exact same endpoint and binding comparisons, without temporary bit arrays.
        // The guard above establishes all lengths and endpoint bounds before indexing.
        for k in 0..<4 {
            let id = ids[k], bit = 2 * k
            let sx = input.start[k].x.bitPattern, sy = input.start[k].y.bitPattern
            let ex = input.end[k].x.bitPattern, ey = input.end[k].y.bitPattern
            guard sx == a[id].x.bitPattern, sy == a[id].y.bitPattern,
                  ex == b[id].x.bitPattern, ey == b[id].y.bitPattern,
                  input.binding.startBits[bit] == sx, input.binding.startBits[bit + 1] == sy,
                  input.binding.endBits[bit] == ex, input.binding.endBits[bit + 1] == ey else {
                return CoveragePairOutput(state:nil,binding:nil,weakCertified:false,weakNodes:0,orderedNodes:0,rejection:"physical_pair_binding")
            }
        }
        if case let .ordered(edge,sign)? = input.binding.state,
           !((edge == 0 || edge == 1) && (sign == -1 || sign == 1)) {
            return CoveragePairOutput(state:nil,binding:nil,weakCertified:false,weakNodes:0,orderedNodes:0,rejection:"physical_pair_state")
        }
        // Exact original broad-phase predicate: affine endpoint coordinates stay
        // inside these CLOSED swept boxes. Strict separation proves a contact-free
        // prefix beginning at t=0, including reconciliation of a retained episode.
        func box(_ i: Int, _ j: Int) -> RestorationSweptBox {
            RestorationSweptBox(
                minX: Swift.min(Swift.min(a[i].x,a[j].x),Swift.min(b[i].x,b[j].x)),
                maxX: Swift.max(Swift.max(a[i].x,a[j].x),Swift.max(b[i].x,b[j].x)),
                minY: Swift.min(Swift.min(a[i].y,a[j].y),Swift.min(b[i].y,b[j].y)),
                maxY: Swift.max(Swift.max(a[i].y,a[j].y),Swift.max(b[i].y,b[j].y)))
        }
        if box(ids[0],ids[1]).isStrictlySeparated(from:box(ids[2],ids[3])) {
            return CoveragePairOutput(state:.free,binding:input.binding,weakCertified:true,weakNodes:0,orderedNodes:0)
        }
        if let pair = proved.first(where: { $0.i == ids[0] && $0.j == ids[2] }),
           let normal = restorationFixedAxisNormal(pair,reference:a,successors:successors),
           restorationFixedAxisSeparates(pair,normal:normal,from:a,to:b,successors:successors) {
            // Strict separation on the CLOSED prefix beginning at t=0 explicitly
            // releases even a retained Ordered episode. Touching entry cannot pass.
            return CoveragePairOutput(state:.free,binding:input.binding,weakCertified:true,weakNodes:0,orderedNodes:0)
        }
        return ContactProvenancePair.certify(input)
    }
    private func provenanceCommit(_ q: [Vector2], stage: CoverageStage?, expectedRevision: UInt64) throws {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        SoftBalloon.provenancePolicyLock.lock(); defer { SoftBalloon.provenancePolicyLock.unlock() }
        try provenanceCheckThread()
        guard provenancePhase == .open, provenanceRevision == expectedRevision, provenanceRevision < UInt64.max,
              provenanceFailureReason == nil, let owner = provenanceOwner, let stage,
              stage === provenancePending else { throw provenanceFail("contact_provenance_commit_binding") }
        try provenanceValidateRoot(selfCCDStartPositions)
        try checkLocalMaterialFailure()
        ownedTerminalValueCapture?.record("precommit", ["target":Self.replayPoints(q),
            "expectedRevision":String(expectedRevision),"revision":String(provenanceRevision),
            "pendingStageMatches":stage === provenancePending,
            "usedOuterPasses":provenanceBudget?.nonlinearPasses as Any? ?? NSNull(),
            "usedMotionCalls":provenanceBudget?.motionCalls as Any? ?? NSNull()])
        try verifyRegisteredHolePublication(q)
        let publishedRoot = try owner.commit(stage,target:provenancePoints(q),otherGates:true)
        // No callback or later failure between root and physical-pose installation.
        workingPositions = q; provenancePending = nil; provenancePhase = .ready
    }
    public func translateCommitted(by delta: Vector2, shiftPrevious: Bool, frameID: UInt64,
        hardContactValidator: (([Vector2],[Int])->String?)?) throws {

        try provenanceCheckLifecycleControl()
        guard provenanceFrameID == frameID, provenancePhase == .ready, provenanceFailureReason == nil,
              provenanceBudget != nil, let owner = provenanceOwner else { throw provenanceFail("contact_provenance_transform_owner") }
        try provenanceTranslateOwned(by:delta,shiftPrevious:shiftPrevious,hardContactValidator:hardContactValidator)
    }
    /// Separate one-shot between-frame owner. Never refills a World frame ledger.
    public func translateExternalCommitted(by delta: Vector2, shiftPrevious: Bool,
        hardContactValidator: (([Vector2],[Int])->String?)?) throws {
        try translateBetweenFrames(by: delta, shiftPrevious: shiftPrevious,
            hardContactValidator: hardContactValidator, usesRecordedPlanes: true)
    }

    // The World has chosen an unoccupied destination on a remaining screen.
    // The removed screen's contact planes are not constraints on this relocation.
    func translateAfterDisplayRemoval(by delta: Vector2) throws {
        try translateBetweenFrames(by: delta, shiftPrevious: true,
            hardContactValidator: nil, usesRecordedPlanes: false)
    }

    // A removed body leaves the contact solve and its rigid exit animation
    // moves through the old floor. Keep the pose proof for that animation.
    private func translateBetweenFrames(by delta: Vector2, shiftPrevious: Bool,
        hardContactValidator: (([Vector2],[Int])->String?)?, usesRecordedPlanes: Bool) throws {
        provenanceLease.lock()
        do {
            try provenanceCheckLifecycleControl()
            guard provenanceFrameID == nil, provenanceThread == nil, provenancePhase == .ready,
                  provenanceFailureReason == nil, provenanceBudget == nil else {
                throw provenanceFail("contact_provenance_external_transport_not_ready")
            }
            try provenanceValidateRoot(workingPositions)
            provenanceThread = Thread.current
            provenanceBudget = RestorationWorkBudget(motionCallLimit:1)
            provenanceLease.unlock()
        } catch { provenanceLease.unlock(); throw error }
        defer {
            provenanceLease.lock(); defer { provenanceLease.unlock() }
            provenanceBudget = nil; provenanceThread = nil
        }
        try provenanceTranslateOwned(by: delta, shiftPrevious: shiftPrevious,
            hardContactValidator: hardContactValidator, usesRecordedPlanes: usesRecordedPlanes)
    }
    private func provenanceTranslateOwned(by delta: Vector2, shiftPrevious: Bool,
        hardContactValidator: (([Vector2],[Int])->String?)?, usesRecordedPlanes: Bool = true) throws {
        guard let owner = provenanceOwner, provenanceBudget != nil else {
            throw provenanceFail("contact_provenance_missing_transport_owner")
        }
        try provenanceValidateRoot(workingPositions)
        let target = workingPositions.map { $0 + delta }
        let history = shiftPrevious ? workingPreviousPositions.map { $0 + delta } : workingPreviousPositions
        let revision = provenanceRevision, policy = provenancePolicy()
        do {
            guard history.allSatisfy({$0.x.isFinite && $0.y.isFinite}), countedPairs(in:target).isEmpty else {
                throw provenanceFail("contact_provenance_transform_invalid_geometry")
            }
            for i in target.indices {
                guard restorationCapCheck(i,entry:workingPositions,anchor:workingPositions,candidate:target,primaryVertices:[]).accepted else {
                    throw provenanceFail("contact_provenance_transform_cap")
                }
            }
            if let nz = nozzle, regions.indices.contains(nz.regionIndex) {
                guard let area = SoftBalloon.nozzleOrientationMeasure(target,ids:regions[nz.regionIndex].vertexIDs),
                      area.area > 0, area.floatArea > 0 else { throw provenanceFail("contact_provenance_transform_nozzle") }
            }
            if usesRecordedPlanes {
                guard !invalidHardContactFeature, hardContactPlanes.allSatisfy({ i,planes in
                    target.indices.contains(i) && planes.allSatisfy{$0.contains(target[i])}
                }) else { throw provenanceFail("contact_provenance_transform_plane") }
            }
            let stage: CoverageStage
            if ContactProvenancePair.exactTranslation(from:provenancePoints(workingPositions),to:provenancePoints(target)) {
                stage = try owner.proposeTranslation(provenancePoints(target),certifyExactTranslation:ContactProvenancePair.exactTranslation)
            } else {
                guard provenanceBudget != nil else { throw provenanceFail("contact_provenance_missing_frame_ledger") }
                let source = workingPositions
                stage = try owner.propose(provenancePoints(target)) { input in
                    SoftBalloon.provenancePhysicalPairCertificate(input,from:source,to:target,
                        successors:self.nextVertex,proved:[])
                }
            }
            let rejection = provenanceObserve { hardContactValidator?(target,Array(target.indices)) }
            provenanceLease.lock(); defer { provenanceLease.unlock() }
            SoftBalloon.provenancePolicyLock.lock(); defer { SoftBalloon.provenancePolicyLock.unlock() }
            try provenanceCheckThread()
            guard rejection == nil, provenanceRevision < UInt64.max, provenanceRevision == revision, provenancePolicy() == policy,
                  provenanceFailureReason == nil else {
                owner.discard(stage); throw provenanceFail(rejection ?? "contact_provenance_transform_callback_mutation")
            }
        try checkLocalMaterialFailure()
            try verifyRegisteredHolePublication(target)
            let publishedRoot = try owner.commit(stage,target:provenancePoints(target),otherGates:true)
            workingPositions = target; workingPreviousPositions = history
            updateRegionGeometry()
        } catch {
            throw provenanceFail("contact_provenance_frame_transition_\(error)")
        }
    }

    public let law: LatexLaw
    public let vertexCount: Int
    /// 当前位置，m。
    private var workingPositions: [Vector2] {
        didSet {
            if provenanceRevision < UInt64.max { provenanceRevision += 1 }
            else { _ = provenanceFail("contact_provenance_revision_overflow") }
        }
    }
    /// 速度，m/s。
    private var workingVelocities: [Vector2]
    /// 速度回算的参考位置；膜、接触与附着会搬运它，不能当作几何子步起点。
    private var workingPreviousPositions: [Vector2]
    /// 自碰撞的几何子步起点。预测之前采样，普通投影与速度搬运均不改写。
    /// 与 previousPositions 分开：实测心形落地时搬运参考已交叉，末端夹持反而朝它夹出新交叉。
    private(set) var selfCCDStartPositions: [Vector2]
    /// 形状匹配参考形状（标准形态）。
    public let restPositions: [Vector2]
    /// 各区域在参考形状下的多边形面积。
    public let restAreas: [Double]
    /// 区域列表（腔与喉道区）。
    // Live mutable Region references are private in this isolated source API.
    private var regions: [Region]

    private func requireOwnedRegionAccess(mutating: Bool) throws {
        if runtimeBackend == .reference { return }
        // The current selected construction formulas run while unpublished.
        // No runtime operation may reopen this phase after installation.
        guard provenancePhase == .building, provenanceOwner == nil,
              provenanceFailureReason == nil else {
            throw OwnedRuntimeFailure.uninstalledOwner
        }
        try provenanceCheckLifecycleControl()
    }
    func beginOwnedGasCommandMutation() throws {
        try requireOwnedRegionAccess(mutating:true)
    }
// Capture at a real gas phase boundary and pass the values through that phase.
// Do not turn this into a computed property accessed repeatedly in loop bodies.
// Owner-queue operation; callers must bind this field to their existing live
// pressure lease before entering Core. Nil clears without touching gas stock.
func applyOwnedPressureDepth(_ field: PressureDepthVolumeField?) throws {
    try requireOwnedRegionAccess(mutating: true)
    if field == nil {
        for region in regions {
            region.pressureDepthField = nil; region.pressureDepthDisplacedVolume = 0
            if let wet=region.selectedWetCavity, wet.pressureDepthField != nil {region.selectedWetCavity=wet.withPressureDepth(nil)}
        }
        return
    }
    guard let bodyIndex = dryReferenceInstallation?.bodyIndex ?? regions.firstIndex(where: { !$0.isThroat }) else {
        throw SelectedDryReferenceFailure.wrongReference
    }
    let body = regions[bodyIndex]
    let oldField = body.pressureDepthField, oldVolume = body.pressureDepthDisplacedVolume
    body.pressureDepthField = field
    do {
        try body.refreshPressureDepthVolume(points: workingPositions)
        if let wet=body.selectedWetCavity {body.selectedWetCavity=wet.withPressureDepth(field)}
    }
    catch {
        body.pressureDepthField = oldField; body.pressureDepthDisplacedVolume = oldVolume
        throw error
    }
}

func solverRegionInputs() throws -> [OwnedSolverRegionInput] {
    try requireOwnedRegionAccess(mutating:false)
    return regions.enumerated().map { OwnedSolverRegionInput(index:$0.offset,region:$0.element,law:law) }
}

// Whole batch is checked before the first mutation. The index order is canonical
// and matches the original syncRegions loop; no sorting or species reduction is
// introduced here. GasNetwork creates these values from its existing mixtures.
func applyOwnedGasState(_ batch: [OwnedRegionGasState]) throws {
    try requireOwnedRegionAccess(mutating:true)
    guard batch.count == regions.count else { throw OwnedRegionOperationFailure.invalidBatch }
    for (index,input) in batch.enumerated() {
        guard input.index == index else { throw OwnedRegionOperationFailure.invalidBatch }
        guard input.moles.isFinite, input.moles >= 0,
              input.meanMolarMass.isFinite, input.meanMolarMass >= 0,
              input.liquidVolume.isFinite, input.liquidVolume >= 0 else {
            throw OwnedRegionOperationFailure.nonfiniteInput
        }
        if gasGeometryPolicy == .dryZeroStockTerminalScalarV2 {
            guard input.liquidVolume==0, !regions[index].isThroat || input.moles==0 else {
                throw OwnedRegionOperationFailure.nonfiniteInput
            }
        }
        if regions[index].hasSelectedDryGasReference, input.liquidVolume != 0 {
            throw SelectedDryReferenceFailure.wetState
        }
    }
    for input in batch {
        let region=regions[input.index]
        if region.isThroat {
            // Preserve GasNetwork.syncRegions exactly: this branch only sets
            // moles. It does not silently rewrite the other throat fields.
            region.moles=0
            continue
        }
        region.moles=input.moles
        region.meanMolarMass=input.meanMolarMass
        region.liquidVolume=input.liquidVolume
    }
}

// No selected target is published by a pressure read. The called Region method
// retains the existing private geometry/bulk measurement side effects and EOS.
func evaluateOwnedRegionPressure(index: Int, moles: Double? = nil,
    env: GasEnvironment, tensionScale: Double) throws -> Double {
    try requireOwnedRegionAccess(mutating:true)
    guard regions.indices.contains(index) else { throw OwnedRegionOperationFailure.invalidIndex }
    return try regions[index].checkedEquilibriumPressure(points:workingPositions,moles:moles,
        env:env,law:law,tensionScale:tensionScale)
}


func refreshOwnedRegionGeometry(indices: [Int], kind: OwnedRegionGeometryRefresh) throws {
    try requireOwnedRegionAccess(mutating:true)
    guard indices.allSatisfy({regions.indices.contains($0)}) else {
        throw OwnedRegionOperationFailure.invalidIndex
    }
    for index in indices {
        let region=regions[index]
        switch kind {
        case .areaOnly:
            region.area=region.signedBoundaryArea(in:workingPositions)
        case .areaAndPerimeter:
            region.area=region.signedBoundaryArea(in:workingPositions)
            region.perimeter=regionPerimeter(region)
        case let .selectedDryTrial(provisional):
            if region.hasSelectedDryGasReference {
                try region.prepareSelectedDryGeometry(points:workingPositions,provisional:provisional)
            }
        }
    }
}

func applyOwnedRegionTarget(index: Int, mutation: OwnedRegionTargetMutation) throws {
    try requireOwnedRegionAccess(mutating:true)
    guard regions.indices.contains(index) else { throw OwnedRegionOperationFailure.invalidIndex }
    let region=regions[index]
    switch mutation {
    case let .imposedPressure(value):
        guard value.isFinite else { throw OwnedRegionOperationFailure.nonfiniteInput }
        region.imposedPressure=value
    case let .mechanicalCache(area,pressureReference,tipLambdaScale):
        guard area.map({$0.isFinite && $0 > 0}) ?? true,
              pressureReference.map(\.isFinite) ?? true,
              tipLambdaScale.values.allSatisfy({$0.isFinite && $0 > 0}) else {
            throw OwnedRegionOperationFailure.nonfiniteInput
        }
        region.targetArea=area
        region.targetPressureReference=pressureReference
        region.tipLambdaScale=tipLambdaScale
    }
}

// Explicit API for a request to replace immutable region construction/material.
// A retained external construction alias is detached and therefore cannot get
// here. Actual replacement cannot silently mutate the current owned incarnation.

// Exact existing applyThrust arithmetic and ordering. Keep every call at its
// current GasNetwork location; do not accumulate thrust across phases first.
func accumulateOwnedNozzleThrust(_ magnitude: Double, axis: Vector2) throws {
    try requireOwnedRegionAccess(mutating:true)
    let total=workingTotalMass
    if total <= 0 { return }
    for i in 0..<vertexCount {
        workingExternalForces[i] += axis * (magnitude * workingMasses[i] / total)
    }
}

// Source-only insertion inside SoftBalloon; exact GasNetwork 504-569 body.
// Call once in unpublished construction before local material/reference install.
// Never call this again after cloning installed selected material.
    func calibrateOwnedConstructionGeometry(law: LatexLaw) throws {
        guard provenancePhase == .building,
              localNeckMaterialIdentity == nil, dryReferenceInstallation == nil else {
            throw OwnedRuntimeFailure.unsupportedTransition("late_construction_calibration")
        }
        try provenanceCheckLifecycleControl()
        refreshRegionGeometry()
        // 压力一致的标准状态（决策55、Q43）：以标准面积最大的腔为基准压差p_std，其余允许推导的腔按T(λ)·k_t = p_std·A_r/ℓ_r反推λ_std。
        // 否则同一λ_std下ℓ/A大的小腔标准压差高出数倍，网络一开始就从小腔向大腔猛灌（treble小扇区第一帧发散，本机复现）。
        do {
            let chambersAll = regions.indices.filter { !regions[$0].isThroat }
            if chambersAll.count > 1, let ref = chambersAll.max(by: { regions[$0].standardArea < regions[$1].standardArea }) {
                let refRegion = regions[ref]
                let pStd = refRegion.membranePressure(atLambda: refRegion.lambdaStd, law: law)
                for ci in chambersAll where ci != ref && regions[ci].derivesLambdaStdFromThickness {
                    let r = regions[ci]
                    let lam = r.lambdaAtStandardPressure(pStd, membraneLengthStd: regionPerimeter(r), law: law)
                    if lam.isFinite && lam >= 1.0 { resetLambdaStd(regionIndex: ci, lambda: lam) }
                }
            }
        }
        // 管状扇区按厚度对齐标准压差（决策69，需求方2026-09-15口径「小腔减薄」）：环形扇区共用λ_std（决策60，
        // 各自推导λ_std会让极限轮廓在扇区边界出现台阶），改为按厚度对齐：同一λ下压差与厚度成正比，
        // 细小扇区（ℓ/A大）取更薄的皮，标准状态下与主扇区压差一致，充气时气体不再从小扇区涌向大扇区
        // （treble的s1在极限时反而缩小，面积表不单调）。已由覆盖指定厚度的扇区不动。
        do {
            let tubes = regions.indices.filter { regions[$0].volumeModel == .tube }
            if tubes.count > 1, let ref = tubes.max(by: { regions[$0].standardArea < regions[$1].standardArea }) {
                let refRegion = regions[ref]
                let pRef = refRegion.membranePressure(atLambda: refRegion.lambdaStd, law: law)
                for ci in tubes where ci != ref && regions[ci].thicknessScale == 1.0 {
                    let r = regions[ci]
                    let unit = r.membranePressure(atLambda: r.lambdaStd, law: law)
                    if unit > 0 && pRef > 0 { r.thicknessScale = pRef / unit }
                }
            }
        }
        // 喉道区（耳、脚、腔间细颈，气嘴除外）按厚度对齐标准压差（决策74，与决策69同口径）：
        // 喉道的目标面积由施加压差经`lambda(atPressure:)`反推，用的是自身k0 = ℓ0/A_defl。细长附肢的k0很大，
        // 同一λ_std下所需压差远高于腔的标准压差（bunny耳朵实测λ_eq只有1.07，目标面积只有A_std的6%，
        // 出生时耳朵就只鼓到标准的32%），因此按t = p_基准/dp_自身(λ_std)取更薄的皮，使标准压差下恰为λ_std。
        // 已由资产或覆盖指定厚度的喉道不动。
        do {
            let chambersAll = regions.indices.filter { !regions[$0].isThroat }
            if let ref = chambersAll.max(by: { regions[$0].standardArea < regions[$1].standardArea }) {
                let refRegion = regions[ref]
                let pRef = refRegion.membranePressure(atLambda: refRegion.lambdaStd, law: law)
                let nozzleIndex = nozzle?.regionIndex
                for (ri, r) in regions.enumerated()
                where r.isThroat && ri != nozzleIndex && r.derivesThicknessFromChamberPressure
                    && r.thicknessScale == 1.0 && r.lambdaStd > 1.0 {
                    let unit = r.membranePressure(atLambda: r.lambdaStd, law: law)
                    if unit > 0 && pRef > 0 { r.thicknessScale = pRef / unit }
                }
            }
        }
        if let nz = nozzle {
            let noz = regions[nz.regionIndex]
            let chamber = regions[nz.chamberIndex]
            if noz.derivesLambdaStdFromThickness {
                // 气嘴按厚度反推λ_std：所连腔标准压差下的平衡拉伸比（膜长取当前几何的膜边长之和）
                let pStd = chamber.membranePressure(atLambda: chamber.lambdaStd, law: law)
                let membrane = regionPerimeter(noz)
                let lam = noz.lambdaAtStandardPressure(pStd, membraneLengthStd: membrane, law: law)
                if lam.isFinite && lam >= 1.0 { resetLambdaStd(regionIndex: nz.regionIndex, lambda: lam) }
                if let ratio = noz.lambdaCapRatio, ratio > 1 { noz.lambdaCap = noz.lambdaStd * ratio }
            }
            // 颈根过渡带不在运行时与极限推导中启用：2D环没有弯曲刚度，加长的膜边在极限气压下折成锯齿（round与notes极限预览复现）；
            // 只在未充气形态推导里用（KeyframeGenerator.generateDeflated），见决策61。
        }
    }


    public let runtimeBackend: RuntimeBackend
    let gasGeometryPolicy: OwnedGasGeometryPolicy
    // Temporary evaluation switch, not a permanent second solver family.
    static var ownedPhysicalConflictRecoveryEnabled: Bool {
        return true
    }
    // Narrow, default-off routing-order experiment. Recovery remains separately gated.
    static var ownedEarlyAcceptedMotionRoutingEnabled: Bool {
        return true
    }
    // Temporary coherent-construction replacement at the early transfer ONLY.
    static var ownedCertifiedEpochFractionEnabled: Bool {
        return true
    }
    // Temporary exclusive repair selection before unused QP models are built.
    static var ownedPreQPCertifiedFractionEnabled: Bool {
        return true
    }
    // Temporary direction construction, only on the authenticated pre-QP route.
    static var ownedPlaneProjectedFractionEnabled: Bool {
        return true
    }
    // One reviewed ordinary moving-target normal construction, default off.
    static var ownedNormalClearanceFractionEnabled:Bool {
        return true
    }
    // One simultaneous initialized-invalid-seed target constructor. Default off.
    static var ownedLocalContactConstructionEnabled:Bool {
        return true
    }
    // Investigation-only detached values. No hook, callback, admission or recovery authority.
    private(set) var ownedTerminalFailureObservation: [String: Any]?
    private var ownedTerminalPendingObservation: [String: Any]?
    private(set) var ownedDryCyclePolicy: OwnedDryCyclePolicy = .positiveStockOnly
    private var ownedDryCyclePolicyInstalled = false
    // Synchronous endSubstep invocation only. Never persists across a return,
    // throw, or a second invocation; never reuses legacy provenance receipts.


    private var ownedPrepared: PreparedApprovedHoleGeometry?
    private var ownedAcceptedRegionSnapshots: [OwnedRegionSnapshot]?
    private var ownedAcceptedLambda:[Double]?
    private var ownedAcceptedOptical:[Double]?

    public func legacyRegionReferences() throws -> [Region] {
        guard runtimeBackend == .reference else {
            throw OwnedRuntimeFailure.unsupportedLegacyAccess
        }
        return regions
    }
    /// Detached accepted-state values only. Provisional caches never escape.
    public func regionSnapshots() throws -> [OwnedRegionSnapshot] {
        if runtimeBackend == .reference {
            return regions.map(OwnedRegionSnapshot.init(capturing:))
        }
        guard let result=ownedAcceptedRegionSnapshots else {
            throw OwnedRuntimeFailure.uninstalledOwner
        }
        return result
    }
    /// 未拉伸边长L0_e，m。
    public private(set) var restEdgeLengths: [Double]
    /// 每顶点乳胶质量，kg。
    public private(set) var latexMassPerVertex: [Double]
    /// 乳胶总质量，kg（重算L0时按边长重新分配）。
    public let latexMass: Double
    public let materialReferenceLambdaStd:Double
    /// 每顶点当前惯性质量（乳胶 + 气体份额 + 液体份额 + 附加质量份额），kg。
    private var workingMasses: [Double]
    /// 每条膜边所属区域编号（-1为无归属）。
    public let edgeOwner: [Int]
    /// 每个顶点所属区域编号（共享顶点取后声明的区域，与试验脚本一致）。
    public let regionOfVertex: [Int]
    /// 逐顶点外力累加器（N），每子步清零。
    private var workingExternalForces: [Vector2]
    /// 逐顶点附加惯性质量（kg，决策79）：只进惯性，不受重力与浮力，与附加质量同一口径。
    /// 按压与拉扯时代表「手的有效质量」：外力直接打在只有两克的受力面上时，物理量级的力一个子步就能把它推出十几厘米，
    /// 现实中按下去的是手，不是球皮本身。空数组表示没有附加质量（参考试验与资产管线逐位不变）。
    private var workingExtraVertexMass: [Double] = []
    /// 气嘴（程序化圆形与资产形状都有；纯试验几何可为nil）。
    private var provenanceNozzle: NozzleDescriptor?
    public var nozzle: NozzleDescriptor? {
        get { provenanceLease.lock(); defer { provenanceLease.unlock() }; return provenanceNozzle }
        set {
            provenanceLease.lock(); defer { provenanceLease.unlock() }
            do { try provenanceCheckThread() } catch { return }
            guard provenanceRevision < UInt64.max else { _ = provenanceFail("contact_provenance_revision_overflow"); return }
            provenanceNozzle = newValue; provenanceRevision += 1
        }
    }
    /// 气嘴是否打结。
    private var provenanceTied = true
    public var isTied: Bool {
        get { provenanceLease.lock(); defer { provenanceLease.unlock() }; return provenanceTied }
        set {
            provenanceLease.lock(); defer { provenanceLease.unlock() }
            do { try provenanceCheckThread() } catch { return }
            guard provenanceRevision < UInt64.max else { _ = provenanceFail("contact_provenance_revision_overflow"); return }
            provenanceTied = newValue; provenanceRevision += 1
        }
    }
    /// 三帧关键形态（资产形状）；nil时形状匹配目标为参考形状按√(A_target/A_rest)缩放（程序化形状与参考试验）。
    public private(set) var keyframeSet: KeyframeSet?
    /// 顶点环拓扑：膜边i从顶点i指向`nextVertex[i]`；带孔形状（donut）有多个环，每个环各自闭合。
    public let nextVertex: [Int]
    public let prevVertex: [Int]
    /// 每个顶点所属的环编号与各环的起止（起点、顶点数）。
    public let loopOfVertex: [Int]
    public let loopRanges: [(start: Int, count: Int)]
    /// 弯曲约束的每子步缓冲（逐顶点目标形状、逐顶点膜线张力、逐区域膜线张力），避免每子步分配。
    var bendingGoal: [Vector2] = []
    var bendingLineForce: [Double] = []
    var bendingLineStretch: [Double] = []
    // A numerical internal pass prepares the authored target before edges and
    // consumes it again after shape matching. Only target fields are reused;
    // geometry-dependent constitutive values are refreshed on every call.
    private var bendingTargetReusePassActive = false
    private var bendingTargetsPreparedInPass = false
    var bendingRegionForce: [Double] = []
    var bendingRegionStretch: [Double] = []
    var bendingDelta: [Vector2] = []
    var bendingScale: [Double] = []
    private var bendingGoalOwner:[Int]=[]
    /// Each region's membrane slack fade (0 slack near empty, 1 from 60 % of the standard area).
    private var bendingRegionSlack: [Double] = []
    private var regionBendingStageFacts:[[String:Any]]=[]
    // Full operator geometry is opt-in diagnosis only, never normal use.
    private let regionBendingStageEnabled=ProcessInfo.processInfo.environment["BALLOON_R141_STAGE_GEOMETRY_DIAGNOSTICS"]=="1"
    private var referencePredictedVelocities:[Vector2]=[]
    private var referenceShapeSubstepDT:Double=0
    // Isolated opt-in prototype: physical scalars only, no whole-goal cache.
    private static let r141ReferenceDomainSeparationEnabled =
        ProcessInfo.processInfo.environment["BALLOON_R141_REFERENCE_DOMAIN_SEPARATION"] == "1"
    private var sharedFinalEndpointPrepared=false
    private var ownedSharedGeometryPending=false
    private var ownedSharedContactEntry:[Vector2]=[]
    private var authoredMouthMaterialModeApplied=false
    private var referenceShapeEdgeTargets:[Double]=[]
    // Candidate 2D relaxation scale, shared by area and axial response. It does
    // not change true inventory/equilibrium targets or become a user setting.
    private let referenceConstraintResponseSeconds=0.12
    private func referenceConstraintResponse(dt:Double)->Double {
        1-Foundation.exp(-max(dt,0)/referenceConstraintResponseSeconds)
    }
    /// A finite C1 continuation of the old material curve. lambdaMax is a curve
    /// boundary, not a position clamp for the numerical approximation.
    private func referenceMaterialResponse(_ lambda:Double)->(tension:Double,slope:Double) {
        let join=max(1,law.lambdaMax*0.8),x=max(lambda,1)
        let tangent=law.tensionSlope(at:min(x,join))
        let value=x<=join ? law.tension(x):law.tension(join)+tangent*(x-join)
        return (value,tangent)
    }
    private(set) var referencePredictionAccounting:[String:Any]=[:]
    public static var numericalConstraintResponseDefault: Bool =
        ProcessInfo.processInfo.environment["BALLOON_R141_NUMERICAL_CONSTRAINT_RESPONSE"] == "1"

    private var referenceNetVelocityBlendEnabled:Bool {
        // Selected material identity does not select an earlier, separate
        // numerical integrator. The current endpoint shares one response path.
        Self.numericalConstraintResponseDefault && useCurrentNumericalEndpoint && runtimeBackend == .reference
    }

    // An authored mouth target comes from the asset keyframes, not from the
    // optional local-neck constitutive recipe. Keep the existing material-only
    // fallback while sharing this eligibility across preparation, modes and fit.
    private var referenceChamberMouthTargetEnabled:Bool {
        referenceNetVelocityBlendEnabled && (keyframeSet != nil || !localNeckRestLengths.isEmpty)
    }

    // Share numerical response, not target/frame ownership. The selected owned
    // contour keeps its existing composed goal and final joint contact commit.
    var numericalConstraintResponseEnabled:Bool {
        guard Self.numericalConstraintResponseDefault else { return false }
        if referenceNetVelocityBlendEnabled {return true}
        return runtimeBackend == .ownedProduction
    }

    /// Keep each proposed material displacement in the current static-wall
    /// halfplanes. Outward motion and tangent slip are untouched. This is part
    /// of the material response, not a position/history repair or a sticky pin.
    private func staticWallFeasibleDisplacement(vertex:Int,from q:Vector2,delta:Vector2)->Vector2 {
        guard numericalConstraintResponseEnabled else {return delta}
        var d=delta
        // Display walls form a convex axis-aligned region. One pass suffices;
        // only currently feasible points participate, initial impacts retain
        // the ordinary resolveContact velocity/friction accounting.
        for wall in currentNumericalEndpointWallPlanes {
            let n2=wall.normal.lengthSquared
            guard n2>0 else {continue}
            let gap=q.dot(wall.normal)-wall.offset
            guard gap>=(-1e-12) else {continue}
            let deficit=max(gap,0)+d.dot(wall.normal)
            if deficit<0 {d -= wall.normal*(deficit/n2)}
        }
        return d
    }

    /// Reuse the existing order solve as a normal static-wall contact operator.
    /// Only ordinary reference bodies used this operator before this change.
    func projectStaticWallMaterialOrder() throws {
        guard referenceNetVelocityBlendEnabled else {return}
        var operations:[[String:Any]]=[]
        let candidate=try projectReferenceWallOrder(workingPositions,repairs:&operations)
        if !operations.isEmpty {workingPositions=candidate}
        // Do not copy positions to history: net projection velocity remains the
        // single owner of the resulting deformation/contact response.
    }

    /// One local 2D bend at actual stationary window contact. Net projection
    /// velocity remains the single owner; no extra friction/history writer.
    func projectStaticWindowMaterialBending(normal:Vector2,offset:Double,
        tangentMinimum:Double,tangentMaximum:Double,projectToWindow:(Vector2)->Vector2) {
        guard referenceNetVelocityBlendEnabled,tangentMinimum<tangentMaximum else {return}
        workingPositions=windowMaterialBendingResponse(workingPositions,normal:normal,offset:offset,
            tangentMinimum:tangentMinimum,tangentMaximum:tangentMaximum,projectToWindow:projectToWindow)
    }

    private func referenceFieldRigid(_ field:[Vector2])->(Vector2,Vector2,Double) {
        var mass=0.0,center=Vector2.zero,mean=Vector2.zero
        for i in 0..<vertexCount {let m=workingMasses[i];mass += m;center += workingPositions[i]*m;mean += field[i]*m}
        if mass<=0 {return (.zero,.zero,0)}
        center *= 1/mass;mean *= 1/mass
        var angular=0.0,inertia=0.0
        for i in 0..<vertexCount {let r=workingPositions[i]-center;angular += workingMasses[i]*r.cross(field[i]-mean);inertia += workingMasses[i]*r.lengthSquared}
        return (center,mean,inertia>1e-18 ? angular/inertia:0)
    }
    // Synchronous World end-substep scope only: never retained across a frame,
    // and cleared on success or failure by the wrapper below.
    private var constrainedVelocityWeights: [Double]? = nil

    private func constrainedRigidVelocity(_ field: [Vector2]) -> (Vector2, Vector2, Double)? {
        guard let weights = constrainedVelocityWeights else { return nil }
        var sum = 0.0, center = Vector2.zero, mean = Vector2.zero
        for i in 0..<vertexCount {
            sum += weights[i]; center += workingPositions[i] * weights[i]; mean += field[i] * weights[i]
        }
        center *= 1 / sum; mean *= 1 / sum
        var angular = 0.0, inertia = 0.0
        for i in 0..<vertexCount {
            let r = workingPositions[i] - center
            angular += weights[i] * r.cross(field[i] - mean)
            inertia += weights[i] * r.lengthSquared
        }
        return (center, mean, inertia > 0 ? angular / inertia : 0)
    }

    /// Passive deformation filters must not inject motion into an active body-frame
    /// constraint. Preserve its accepted endpoint velocity, NOT a zero velocity:
    /// contact-induced movement remains, and no accepted position is changed.
    private func preserveConstrainedRigidVelocity(_ accepted: (Vector2, Vector2, Double)?,
        dt: Double, options: SolverOptions) {
        guard let (_, mean, omega) = accepted,
              let (center, filteredMean, filteredOmega) = constrainedRigidVelocity(workingVelocities) else { return }
        let retention = options.velocityRetentionPerSecond < 1
            ? pow(options.velocityRetentionPerSecond, dt) : 1
        var desiredMean = mean * retention
        if options.maxVertexSpeed.isFinite {
            let cap = Swift.max(options.maxRigidSpeed, Swift.max(options.maxVertexSpeed, 1e-3))
            if desiredMean.length > cap { desiredMean *= cap / desiredMean.length }
        }
        let deltaMean = desiredMean - filteredMean
        let deltaOmega = omega * retention - filteredOmega
        for i in 0..<vertexCount {
            let r = workingPositions[i] - center
            let correction = deltaMean + Vector2(x: -deltaOmega * r.y, y: deltaOmega * r.x)
            workingVelocities[i] += correction
            workingPreviousPositions[i] -= correction * dt
        }
    }

    private func referenceFieldSummary(_ field:[Vector2])->[String:Any] {
        let (center,mean,omega)=referenceFieldRigid(field)
        var maximum=0.0,localMaximum=0.0,energy=0.0
        for i in 0..<vertexCount {
            let r=workingPositions[i]-center,local=field[i]-mean-Vector2(x:-omega*r.y,y:omega*r.x)
            maximum=max(maximum,field[i].length);localMaximum=max(localMaximum,local.length)
            energy += workingMasses[i]*field[i].lengthSquared
        }
        return ["max":maximum,"nonRigidMax":localMaximum,"mean":[mean.x,mean.y],"omega":omega,"massWeightedSquared":energy]
    }
    /// Damp the final accepted non-rigid velocity, preserving its rigid motion.
    /// Do not restore predicted deformation that the accepted solve removed.
    private func finishReferenceNetProjectionVelocity(dt:Double) {
        guard numericalConstraintResponseEnabled,dt>0 else {return}
        let change=workingVelocities
        let (center,translation,rotation)=referenceFieldRigid(change)
        if regionBendingStageEnabled {referencePredictionAccounting["legacyReconstructed"]=referenceFieldSummary(workingVelocities)}
        let mix=0.1
        var removed=[Vector2](repeating:.zero,count:vertexCount)
        for i in 0..<vertexCount {
            let r=workingPositions[i]-center
            let nonRigid=change[i]-translation-Vector2(x:-rotation*r.y,y:rotation*r.x)
            removed[i]=nonRigid*(1-mix)
            // Retain accepted translation and rotation, with the same existing
            // nonzero deformation damping. Prediction is not an energy source.
            // History tracks the damped accepted velocity once.
            workingVelocities[i] -= removed[i]
            workingPreviousPositions[i] += removed[i]*dt
        }
        if regionBendingStageEnabled {
            referencePredictionAccounting["projectionBlendFraction"]=mix
            referencePredictionAccounting["removedNetProjectionVelocity"]=referenceFieldSummary(removed)
            referencePredictionAccounting["afterNetProjectionBlend"]=referenceFieldSummary(workingVelocities)
        }
    }

    var membraneDelta: [Vector2] = []
    private var bendingStrideCache: [Int] = []
    var bendingRegionScale: [Double] = []
    /// 环内未拉伸弧长的前缀和与各环总长（弯曲约束按材料长度取参考跨度用），每子步刷新。
    var restArcPrefix: [Double] = []
    var loopRestLength: [Double] = []
    /// 逐顶点到最近喉道区顶点的环距离（决策79）：弯曲约束在交界附近按跨度淡出。
    /// 关键形态在气嘴与喉道交界处与平衡形态有毫米级差异（颈根带折角本来就交渲染阶段平滑，决策72），
    /// 而弯曲约束在这个刚度下几乎是硬约束，毫米级的常驻残差会与面积约束长期对拉（本机实测静置气球抖到11 m/s）。
    public private(set) var bendingThroatDistance: [Int] = []
    /// 交界淡出的顶点数。
    static let bendingFadeVertices = 4
    /// Chamber membrane edges carry tension only (never push a short edge back out
    /// to its target); throat/mouth edges keep two-sided targets. Diagnosis A/B switch.
    public static var chamberEdgesTensionOnly = true
    /// How `updateMasses` spreads a chamber's gas and added mass over its vertices. 0: equally per
    /// vertex (a densely sampled stretch such as the NC7 neck then carries the mass centre: an upright
    /// Round's is ~100 mm below its area centroid). 1: per rest outline length (as the latex).
    /// 2: per share of the enclosed area (fan from the chamber's area centroid) of the current shape,
    /// so the gas mass centre is the area centroid; 3: the same share fixed from the reference
    /// (standard) shape `restPositions`; 4: as 3 with a floor of half the equal share per vertex;
    /// 5: by the nearest-membrane partition of the reference shape, gas weight and buoyancy with
    /// the same shares (`addGasMassByNearestMembrane`). A/B switch.
    public static var gasMassDistribution = 0
    /// Neighbour-span material-order guard in the iterative membrane pass: a vertex
    /// that slid past a neighbour along their chord gets the along-chord part of its
    /// similarity row. Diagnosis A/B switch.
    public static var membraneOrderGuard = true
    /// Diagnosis: call `diagnosticAnyStageHook` after each stride of each iterative membrane sweep.
    public static var diagnosticMembraneStages = false
    /// Diagnosis: Notes uses the shared membrane relax instead of its own 0.2
    /// (`effectiveNotesMembraneOptions`). Without it Notes' first puff folds to 163 deg and
    /// squeeze/hold get jag > 150 frames; a shared 0.2 instead worsens the deep heart
    /// side-press seam (mean 2.7 -> 5.9 mm) and changes drag feel.
    public static var membraneSkipNotesRelax = false
    /// Iterative membrane: relax multiplied by this for strides >= `membraneCoarseRelaxFromStride`
    /// (1 is off). 2/3 from stride 16 with `membraneSkipNotesRelax` replaces the Notes-only relax:
    /// Notes 0 frames over 60 deg in every reqj phase (was 99 in squeeze/hold), all families 1012 ->
    /// 842 frames over 60 deg and 264 -> 201 jag > 150, but gdonut seam means move (see HANDOFF). A/B.
    public static var membraneCoarseRelaxScale = 1.0
    public static var membraneCoarseRelaxFromStride = 16
    /// Iterative membrane: box-average each coarse stride's correction field along the
    /// outline (half width = fraction * stride, for strides >= 2, `passes` times: 2 is a
    /// triangle kernel) before applying it, blended in by (1 - slack) of each vertex's region
    /// when gated. Near empty a stride-32 sweep pushed one Notes neck-junction vertex 1.3 mm
    /// per sweep while its neighbours stayed, folding it to 176 deg within a substep; spread
    /// over a triangle of +-16 vertices it is gone (first puff 42 deg). Ungated, the same
    /// smoothing also changes the taut membrane (gdonut overlap 7 pt2, seam max 20 mm, drag
    /// lag 18.5 -> 10 mm); gated, every probe regression at a taut membrane is bit-identical.
    /// Fraction 0 is off.
    public static var membraneCoarseSmoothFraction = 0.25
    public static var membraneCoarseSmoothPasses = 2
    public static var membraneCoarseSmoothSlackGated = true
    /// 膜跨度与弯曲约束的每子步扫掠次数与Jacobi欠松弛系数（决策79；标定期间可由工具改写）。
    static var bendingIterations = 2
    static var bendingRelax = 0.3
    /// 弯曲修正中当作搬运（不进入速度回算）的比例，0到1。
    static var bendingTransport = 0.5
    /// 交界死区（相对目标跨度长度的比例）。
    static var bendingDeadBand = 0.25
    /// 膜约束按充气程度淡出的阈值：目标面积低于标准面积的这个比例时线性淡出到0（决策79）。
    static let slackAreaFraction = 0.6
    static var debugImplicit = false
    /// 逐阶段诊断钩子（默认nil，产品路径每子步只多几次nil判断）。
    /// 为什么要它：颈根边在接触下顶到兜底线`maxEdgeStretch`，而`projectEdges`里明明已经有一条
    /// λ_max 的硬帽（`len > cap`那一支、柔度为0）。要分清「哪一阶段把边拉过去、哪一阶段又没拉回来」，
    /// 只能在子步内部逐阶段读数——`PhysicsWorld`把各阶段拆开逐球调用，从外面看不到中间态。
    private static var donutStored_diagnosticStageHook: ((String, SoftBalloon) -> Void)?
    public static var diagnosticStageHook: ((String, SoftBalloon) -> Void)? {
        get {
            // Lock-free while no hook is installed (see `PolicyMirror`).
            guard PolicyMirror.stageHookInstalled.load(ordering: .acquiring) else { return nil }
            return withDonutPublicationPolicyLock { donutStored_diagnosticStageHook }
        }
        set { mutateDonutPublicationPolicy { donutStored_diagnosticStageHook = newValue
            PolicyMirror.stageHookInstalled.store(newValue != nil, ordering: .releasing) } }
    }
    /// Per-stage diagnosis hook that also runs on the owned production backend (probe only;
    /// nil in the app, so each stage costs one nil check). Called with the stage name and body.
    public static var diagnosticAnyStageHook: ((String, SoftBalloon) -> Void)?
    var debugMaxEdge = 0.0
    var debugMaxBend = 0.0
    var debugEdgeAt = -1
    var debugBendAt = -1
    /// 覆盖自动跨度序列（仅标定工具用；空表示按环长自动取2的幂）。
    static var bendingStrideOverride: [Int] = []

    /// - Parameter loops: 各环的顶点数，按顶点数组顺序排列；nil表示单环。外环逆时针，孔环顺时针（都使膜的外法向指向气球外部）。
    // Only the authenticated compound factory chooses an unpublished unsealed birth.
    // This is an initial construction choice, never a reopening operation.
    enum InitialProvenance { case sealed, unsealedMaterialBirth }
    public convenience init(positions workingPositions: [Vector2], regions: [Region], law: LatexLaw = .calibrated,
                latexMass: Double = PhysicsConstants.latexMass, materialReferenceLambdaStd:Double = BalloonCalibration.lambdaStd, nozzle: NozzleDescriptor? = nil, loops: [Int]? = nil) {
        self.init(positions: workingPositions, regions: regions, law: law, latexMass: latexMass, materialReferenceLambdaStd:materialReferenceLambdaStd,
                  nozzle: nozzle, loops: loops, initialProvenance: .sealed)
    }
    init(positions workingPositions: [Vector2], regions: [Region], law: LatexLaw = .calibrated,
                latexMass: Double = PhysicsConstants.latexMass, materialReferenceLambdaStd:Double = BalloonCalibration.lambdaStd, nozzle: NozzleDescriptor? = nil, loops: [Int]? = nil, initialProvenance: InitialProvenance,
                runtimeBackend: RuntimeBackend = .reference, gasGeometryPolicy:OwnedGasGeometryPolicy = .legacyEmbeddedPartitions) {
        self.gasGeometryPolicy=gasGeometryPolicy
        self.runtimeBackend = runtimeBackend
        self.law = law
        self.vertexCount = workingPositions.count
        self.workingPositions = workingPositions
        self.workingVelocities = Array(repeating: .zero, count: workingPositions.count)
        self.workingPreviousPositions = workingPositions
        self.selfCCDStartPositions = workingPositions
        self.restPositions = workingPositions
        self.regions = regions
        self.workingExternalForces = Array(repeating: .zero, count: workingPositions.count)
        self.provenanceNozzle = nozzle
        let n = workingPositions.count

        let loopCounts = loops ?? [n]
        precondition(loopCounts.reduce(0, +) == n, "loop vertex counts must sum to the vertex count")
        var next = [Int](repeating: 0, count: n)
        var prev = [Int](repeating: 0, count: n)
        var loopOf = [Int](repeating: 0, count: n)
        var ranges: [(start: Int, count: Int)] = []
        var start = 0
        for (li, count) in loopCounts.enumerated() {
            ranges.append((start, count))
            for k in 0..<count {
                let i = start + k
                next[i] = start + (k + 1) % count
                prev[i] = start + (k - 1 + count) % count
                loopOf[i] = li
            }
            start += count
        }
        self.nextVertex = next
        self.prevVertex = prev
        self.loopOfVertex = loopOf
        self.loopRanges = ranges
        self.lastPenetration = [Double](repeating: 0, count: n)
        self.penetrationNow = [Double](repeating: 0, count: n)
        self.windowPenetrationNow = [Double](repeating: 0, count: n)

        var l0 = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let j = next[i]
            l0[i] = workingPositions[i].distance(to: workingPositions[j])
        }
        var regionOfVertex = [Int](repeating: -1, count: n)
        for (ci, region) in regions.enumerated() {
            for vid in region.vertexIDs { regionOfVertex[vid] = ci }
        }
        var edgeOwner = [Int](repeating: -1, count: n)
        for (ci, region) in regions.enumerated() {
            var edges: [Int] = []
            let ids = region.vertexIDs
            if let domain=region.boundaryDomain {
                precondition((try? domain.validateSuccessors(next)) != nil, "explicit boundary successor mismatch")
                for edge in domain.membraneEdges { edges.append(edge.start); edgeOwner[edge.start]=ci }
            } else { for k in 0..<ids.count {
                let i = ids[k]
                let j = ids[(k + 1) % ids.count]
                if next[i] == j {
                    edges.append(i)
                    edgeOwner[i] = ci
                } else if prev[i] == j && loopOf[i] != 0 {
                    // 孔环在区域多边形里按反向遍历（区域多边形保持逆时针），膜边仍按环方向记为j→i
                    edges.append(j)
                    edgeOwner[j] = ci
                }
            }
            }
            region.edgeIDs = edges
        }
        for region in regions {
            for e in region.edgeIDs {
                let j = next[e]
                l0[e] = workingPositions[e].distance(to: workingPositions[j]) / region.lambdaStd
            }
            region.perimeter0 = region.edgeIDs.reduce(0.0) { $0 + l0[$1] }
        }
        self.restEdgeLengths = l0
        self.edgeOwner = edgeOwner
        self.regionOfVertex = regionOfVertex

        let totalL0 = l0.reduce(0.0, +)
        var latexMasses = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let prevL = l0[prev[i]]
            latexMasses[i] = latexMass * (prevL + l0[i]) / (2.0 * totalL0)
        }
        self.latexMassPerVertex = latexMasses
        self.latexMass = latexMass
        self.materialReferenceLambdaStd=materialReferenceLambdaStd
        self.workingMasses = latexMasses

        var restAreas: [Double] = []
        for region in regions {
            let a = region.signedBoundaryArea(in: workingPositions)
            region.area = a
            restAreas.append(a)
        }
        self.restAreas = restAreas

        // 弯曲约束权重：逐顶点到最近喉道区顶点的环距离（沿环BFS，上限64）。跨度s的约束要求整段跨度都可靠，
        // 权重取clamp((d - s)/fade, 0, 1)：气嘴与喉道的关键形态与平衡形态有毫米级差异，跨过它的约束会把两侧的膜边拉到λ 7以上（本机实测）。
        let maxDist = 64
        var dist = [Int](repeating: maxDist, count: n)
        var frontier: [Int] = []
        for i in 0..<n where regionOfVertex[i] >= 0 && regions[regionOfVertex[i]].isThroat {
            dist[i] = 0
            frontier.append(i)
        }
        var step = 0
        while !frontier.isEmpty && step < maxDist {
            step += 1
            var nextFrontier: [Int] = []
            for v in frontier {
                for u in [next[v], prev[v]] where dist[u] > step {
                    dist[u] = step
                    nextFrontier.append(u)
                }
            }
            frontier = nextFrontier
        }
        self.bendingThroatDistance = dist
        if initialProvenance == .sealed {
        do { try sealColdProvenance(reason: "constructor") } catch { /* explicit initialization failure retained */ }
        }
    }


    /// 扣掉一组顶点位移里的刚体分量（质量加权的整体平移与绕质心的转动）。
    /// 膜约束只该改变形状：不扣转动时，持续偏心的形变会逐子步注入角动量，按压20 N时气球7转每秒地自旋（本机实测45 rad/s）。
    /// 设计5.5原本就写明形状匹配「角动量不作修正、靠阻尼」，膜变硬之后这笔账必须还（决策88）。
    func removeRigidComponent(_ delta: inout [Vector2]) {
        // Same sums in the same order as the four separate passes; the pose and
        // masses are read through local buffers instead of the observed properties.
        let n = vertexCount
        let positions = workingPositions, masses = workingMasses
        positions.withUnsafeBufferPointer { pos in
        masses.withUnsafeBufferPointer { m in
        delta.withUnsafeMutableBufferPointer { delta in
            var mTotal = 0.0
            var com = Vector2.zero
            var linear = Vector2.zero
            for i in 0..<n {
                mTotal += m[i]
                com += pos[i] * m[i]
                linear += delta[i] * m[i]
            }
            guard mTotal > 1e-12 else { return }
            com *= 1.0 / mTotal
            linear *= 1.0 / mTotal
            var torque = 0.0
            var inertia = 0.0
            for i in 0..<n {
                let r = pos[i] - com
                let d = delta[i] - linear
                torque += m[i] * (r.x * d.y - r.y * d.x)
                inertia += m[i] * r.lengthSquared
            }
            let omega = inertia > 1e-12 ? torque / inertia : 0
            for i in 0..<n {
                let r = pos[i] - com
                delta[i] -= linear + Vector2(x: -r.y, y: r.x) * omega
            }
        }
        }
        }
    }

    /// 死区：|c| ≤ band时为0，超出部分线性。
    @inline(__always)
    func deadBand(_ c: Double, _ band: Double) -> Double {
        if band <= 0 { return c }
        if c > band { return c - band }
        if c < -band { return c + band }
        return 0
    }

    /// 跨度序列：由粗到细的2的幂，上限为最长环顶点数的四分之一（决策79）。每个环只用不超过自己
    /// 顶点数四分之一的跨度（`bendingStrides(forLoopCount:)`），带孔物体的短环不再截掉长环的粗跨度。
    /// 单一跨度时长波长模态收敛极慢（凹陷宽度越大越软），多尺度等价于一次多重网格的粗网格修正。
    var bendingStrides: [Int] {
        if !SoftBalloon.bendingStrideOverride.isEmpty { return SoftBalloon.bendingStrideOverride }
        if !bendingStrideCache.isEmpty { return bendingStrideCache }
        let maxLoop = loopRanges.map(\.count).max() ?? vertexCount
        var out: [Int] = []
        var s = 1
        while s * 4 <= maxLoop {
            out.append(s)
            s *= 2
        }
        if out.isEmpty { out = [1] }
        bendingStrideCache = out.reversed()
        return bendingStrideCache
    }
    /// The strides one loop of `count` vertices spans (at least the finest one).
    func bendingStrides(forLoopCount count: Int) -> [Int] {
        let own = bendingStrides.filter { 4 * $0 <= count }
        return own.isEmpty ? [bendingStrides.last ?? 1] : own
    }

    /// 跨度s在顶点i处的可靠权重（交界淡出）。
    @inline(__always)
    private func hasCoherentBendingSpan(_ i:Int,stride:Int)->Bool {
        if hasSelectedDryGasReference {return true}
        guard bendingGoalOwner.count==vertexCount else {return false}
        let owner=bendingGoalOwner[i],range=loopRanges[loopOfVertex[i]]
        guard owner>=0 else {return false}
        for offset in (-stride)...stride {
            let v=range.start+positiveModulo(i-range.start+offset,range.count)
            if bendingGoalOwner[v] != owner {return false}
            if offset<stride && edgeOwner[v] != owner {return false}
        }
        return true
    }
    /// Observation only: the current substep trail is replaced, never a history
    /// proof, search budget, or new acceptance condition.
    func noteReferenceBendingStage(_ name:String) {
        guard regionBendingStageEnabled,runtimeBackend == .reference,
              regions.contains(where:{$0.moles>0}) else {return}
        var pairs:[[Int]]=[]
        for i in workingPositions.indices {
            let ni=nextVertex[i],a=workingPositions[i],z=workingPositions[ni]
            for j in (i+1)..<vertexCount {
                let nj=nextVertex[j]
                if ni==j || nj==i || ni==nj {continue}
                let c=workingPositions[j],d=workingPositions[nj]
                if (z-a).cross(c-a)*(z-a).cross(d-a)<0 && (d-c).cross(a-c)*(d-c).cross(z-c)<0 {
                    pairs.append([i,j])
                }
            }
        }
        var row:[String:Any]=["stage":name,"strictCrossings":pairs,
            "positions":workingPositions.map{[$0.x,$0.y]},
            "regions":regions.map{["area":$0.area,"targetArea":$0.targetArea as Any? ?? NSNull(),"moles":$0.moles] as [String:Any]}]
        row["predictionVelocity"]=referencePredictionAccounting
        if let nz=nozzle,bendingGoalOwner.count==vertexCount,bendingGoal.count==vertexCount {
            row["sharedRoots"]=[nz.rootA,nz.rootB].map{v -> [String:Any] in
                ["vertex":v,"goalOwner":bendingGoalOwner[v],"goal":[bendingGoal[v].x,bendingGoal[v].y],"scale":bendingScale[v]]
            }
        }
        regionBendingStageFacts.append(row)
    }
    func bendingSpanWeight(_ i: Int, stride: Int) -> Double {
        let fade = Double(SoftBalloon.bendingFadeVertices)
        let d = Double(bendingThroatDistance[i] - stride)
        return min(max(d / fade, 0.0), 1.0)
    }

    // MARK: - 几何与质量

    public func updateRegionGeometry() {
        for region in regions {
            region.area = region.signedBoundaryArea(in: workingPositions)
        }
    }

    /// 改某区域的预拉伸比并同步其膜边L0、周长ℓ0与乳胶质量分布（当前位置视为标准形态；只在构造后、首次子步前调用）。
    @discardableResult
    public func resetLambdaStd(regionIndex: Int, lambda: Double) -> Result<Void, Error> {
        guard localNeckMaterialIdentity == nil else { let failure = LocalNeckMaterialRecipe.Failure.unsupportedControl("resetLambdaStd"); refuseLocalMaterial(failure); return .failure(failure) }
        guard provenancePoseMutationAllowed(), provenancePhase == .building,
              provenanceRevision < UInt64.max else {
            return .failure(provenanceFail("contact_provenance_material_setup_requires_build_owner"))
        }
        provenanceRevision += 1
        let region = regions[regionIndex]
        do { try region.resetLambdaStd(lambda) } catch {
            refuseLocalMaterial(.unsupportedControl("region rest"))
            return .failure(error)
        }
        var l0 = restEdgeLengths
        for e in region.edgeIDs { l0[e] = workingPositions[e].distance(to: workingPositions[nextVertex[e]]) / lambda }
        region.perimeter0 = region.edgeIDs.reduce(0.0) { $0 + l0[$1] }
        restEdgeLengths = l0
        let totalL0 = l0.reduce(0.0, +)
        var latexMasses = [Double](repeating: 0, count: vertexCount)
        for i in 0..<vertexCount { latexMasses[i] = latexMass * (l0[prevVertex[i]] + l0[i]) / (2.0 * totalL0) }
        latexMassPerVertex = latexMasses
        workingMasses = latexMasses
        return .success(())
    }

    /// 颈根过渡带：主体在标准形态下并非处处λ_std，靭根附近的乳胶几乎未拉伸（气嘴λ≈1），用统一λ_std会让未充气形态的主体在颈根处缩成比颈还细的柄、
    /// 极限形态在颈根处内收或折叠（round未充气、notes与rabbit-cookie极限预览复现）。带内主体边的λ_e按环距d从气嘴λ_std平滑步过渡到主体λ_std，
    /// L0 = ℓ_std/λ_e；同步区域ℓ0与乳胶质量分布。只在构造后、首次子步前调用（当前位置视为标准形态）。
    @discardableResult
    public func applyNozzleTransition(length: Double) -> Result<Void, Error> {
        guard localNeckMaterialIdentity == nil else { let failure = LocalNeckMaterialRecipe.Failure.unsupportedControl("applyNozzleTransition"); refuseLocalMaterial(failure); return .failure(failure) }
        guard provenancePoseMutationAllowed(), provenancePhase == .building,
              provenanceRevision < UInt64.max else {
            return .failure(provenanceFail("contact_provenance_material_setup_requires_build_owner"))
        }
        provenanceRevision += 1
        guard let nz = nozzle, length > 0 else { return .success(()) }
        let noz = regions[nz.regionIndex]
        let body = regions[nz.chamberIndex]
        let lamN = noz.lambdaStd, lamB = body.lambdaStd
        guard lamB > lamN else { return .success(()) }
        let ids = noz.vertexIDs
        guard ids.count >= 2 else { return .success(()) }
        var l0 = restEdgeLengths
        func blend(_ d: Double) -> Double {
            let t = min(max(d / length, 0.0), 1.0)
            let s = t * t * (3.0 - 2.0 * t)
            return lamN + (lamB - lamN) * s
        }
        // 角点A向prev方向走（边id = 起点），角点B向next方向走
        var d = 0.0
        var v = ids[0]
        while d < length {
            let e = prevVertex[v]
            if edgeOwner[e] != nz.chamberIndex { break }
            let len = workingPositions[e].distance(to: workingPositions[v])
            l0[e] = len / blend(d + 0.5 * len)
            d += len
            v = e
        }
        d = 0.0
        v = ids[ids.count - 1]
        while d < length {
            let e = v
            if edgeOwner[e] != nz.chamberIndex { break }
            let len = workingPositions[e].distance(to: workingPositions[nextVertex[e]])
            l0[e] = len / blend(d + 0.5 * len)
            d += len
            v = nextVertex[e]
        }
        restEdgeLengths = l0
        body.perimeter0 = body.edgeIDs.reduce(0.0) { $0 + l0[$1] }
        let totalL0 = l0.reduce(0.0, +)
        var latexMasses = [Double](repeating: 0, count: vertexCount)
        for i in 0..<vertexCount { latexMasses[i] = latexMass * (l0[prevVertex[i]] + l0[i]) / (2.0 * totalL0) }
        latexMassPerVertex = latexMasses
        workingMasses = latexMasses
        return .success(())
    }

    /// 面积与膜周长一起刷新。构造后各区域perimeter为0，首次子步前的平衡压力读数会把膜张力项当作0（A_eq退化为自由面积、压差≈0）；
    /// 参考试验保持这一行为以逐位对照，产品路径（GasNetwork构造时）先调用本方法。
    public func refreshRegionGeometry() {
        for region in regions {
            region.area = region.signedBoundaryArea(in: workingPositions)
            region.perimeter = regionPerimeter(region)
        }
    }

    /// 乳胶 + 内含气体 + 液体 + 附加质量，按区域顶点均分。液体质量计入惯性但不受重力（重力由静压力承担）。
    /// 气嘴所连腔的份额同时分给气嘴区顶点：气嘴区不记气体，6个顶点只有乳胶质量（约35 mg，为主体顶点的1/14），
    /// 在接触中会承担绝大部分修正而被甩飞；结口在现实中也是厚实的橡胶团。无气嘴的试验几何不受影响。
    public func updateMasses(env: GasEnvironment, options: SolverOptions) {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        do { try provenanceCheckThread() } catch { return }
        guard provenanceRevision < UInt64.max else { _ = provenanceFail("contact_provenance_revision_overflow"); return }
        provenanceRevision += 1
        workingMasses = latexMassPerVertex
        if !workingExtraVertexMass.isEmpty {
            for i in 0..<vertexCount { workingMasses[i] += workingExtraVertexMass[i] }
        }
        // Diagnosis switch (`gasMassDistribution`): gas and added mass not equally per vertex.
        let distribution = SoftBalloon.gasMassDistribution
        if distribution == 5 {
            addGasMassByNearestMembrane(env: env, options: options)
            return
        }
        gasLoadByShare = false
        var skin: [Double] = []
        if distribution == 1 {
            var prev = [Int](repeating: -1, count: vertexCount)
            for i in 0..<vertexCount where nextVertex[i] >= 0 && nextVertex[i] < vertexCount { prev[nextVertex[i]] = i }
            skin = (0..<vertexCount).map { i in 0.5 * (restEdgeLengths[i] + (prev[i] >= 0 ? restEdgeLengths[prev[i]] : restEdgeLengths[i])) }
        }
        for (ri, region) in regions.enumerated() {
            let gasMass = region.gasMass + region.liquidMass
            let addedMass = options.addedMassCoefficient * env.density * region.volume()
            if distribution >= 1 && distribution <= 4 {
                var ids = region.vertexIDs
                if let nz = nozzle, nz.chamberIndex == ri {
                    ids += regions[nz.regionIndex].vertexIDs.filter { !region.vertexIDs.contains($0) }
                }
                var share = [Double](repeating: 0, count: ids.count)
                if distribution == 1 {
                    for (k, vid) in ids.enumerated() { share[k] = skin[vid] }
                } else {
                    // Fan triangles of the outline edges inside this set, from their polygon's area centroid;
                    // half of each triangle's area to each end of its edge.
                    var slot = [Int: Int](minimumCapacity: ids.count)
                    for (k, vid) in ids.enumerated() { slot[vid] = k }
                    let x = distribution >= 3 && restPositions.count == vertexCount ? restPositions : workingPositions
                    var a2 = 0.0, c = Vector2.zero
                    for i in ids {
                        let j = nextVertex[i]
                        guard j >= 0, j < vertexCount, slot[j] != nil else { continue }
                        let cr = x[i].cross(x[j]); a2 += cr; c += (x[i] + x[j]) * cr
                    }
                    if abs(a2) > 1e-12 {
                        c *= 1.0 / (3.0 * a2)
                        for (k, i) in ids.enumerated() {
                            let j = nextVertex[i]
                            guard j >= 0, j < vertexCount, let kj = slot[j] else { continue }
                            let t = Swift.max(0.5 * (x[i] - c).cross(x[j] - c) * (a2 > 0 ? 1 : -1), 0)
                            share[k] += 0.5 * t; share[kj] += 0.5 * t
                        }
                    }
                }
                if distribution == 4 {
                    // Floor at half the equal share, so no vertex (the thin neck) ends up much lighter.
                    let floor = 0.5 * share.reduce(0, +) / Double(Swift.max(share.count, 1))
                    for k in share.indices { share[k] = Swift.max(share[k], floor) }
                }
                let total = share.reduce(0, +)
                if total > 0 {
                    for (k, vid) in ids.enumerated() { workingMasses[vid] += (gasMass + addedMass) * share[k] / total }
                    continue
                }
            }
            if let nz = nozzle, nz.chamberIndex == ri {
                let extra = regions[nz.regionIndex].vertexIDs.filter { !region.vertexIDs.contains($0) }
                let share = (gasMass + addedMass) / Double(region.vertexIDs.count + extra.count)
                for vid in region.vertexIDs { workingMasses[vid] += share }
                for vid in extra { workingMasses[vid] += share }
            } else {
                let share = (gasMass + addedMass) / Double(region.vertexIDs.count)
                for vid in region.vertexIDs { workingMasses[vid] += share }
            }
        }
    }

    /// Gas mass where the gas is (`gasMassDistribution == 5`): every point of a region's enclosed
    /// area belongs to the nearest point of the region's membrane, and its gas (and added air
    /// mass) goes to that membrane edge's two vertices in proportion to where along the edge the
    /// nearest point lies. A vertex thus carries the gas of the area it bounds: a body vertex the
    /// wedge reaching in towards the middle of the body, a neck wall the half-width of the thin
    /// tube it encloses, the mouth the gas at the tube's end. Nothing is floored or tuned; the
    /// latex stays per rest length. The partition is taken once from the reference (standard)
    /// shape, as the gas fills a balloon from its own neck: a pressed-in arc keeps its share.
    /// Gas weight and buoyancy use the same shares (`gasLoadByShare`), so the gas acceleration is
    /// the same at every vertex and the centre of buoyancy is where the gas is.
    private var nearestMembraneGasShares: [Int: [Double]] = [:]
    private(set) var gasLoadByShare = false
    private var gasWeightMassPerVertex: [Double] = []
    private var buoyancyVolumePerVertex: [Double] = []
    private func gasShareSet(_ ri: Int) -> (ids: [Int], polygons: [[Int]]) {
        let region = regions[ri]
        var ids = region.vertexIDs
        var polygons = region.boundaryDomain?.cycles ?? [region.vertexIDs]
        if let nz = nozzle, nz.chamberIndex == ri, regions.indices.contains(nz.regionIndex) {
            let mouth = regions[nz.regionIndex].vertexIDs
            ids += mouth.filter { !region.vertexIDs.contains($0) }
            polygons.append(mouth)
        }
        return (ids, polygons)
    }
    /// Rubber mass where the rubber is (with `gasMassDistribution == 5`): the same total latex,
    /// per edge in proportion to rest length times rest thickness (the region's thickness scale and
    /// the edge's own factor: the knot edges 2x and the rolled lip 4x by default), half to each end.
    /// Per rest length alone the thickened knot and lip weigh like body membrane. A/B switch.
    public static var latexMassByThickness = false
    private var rubberMassPerVertex: [Double] = []
    private func prepareRubberMass() -> [Double] {
        if rubberMassPerVertex.count == vertexCount { return rubberMassPerVertex }
        var weight = [Double](repeating: 0, count: vertexCount)
        var total = 0.0
        for e in 0..<vertexCount {
            let j = nextVertex[e]
            guard j >= 0, j < vertexCount, e < restEdgeLengths.count else { continue }
            var t = 1.0
            let owner = e < edgeOwner.count ? edgeOwner[e] : -1
            if owner >= 0, owner < regions.count {
                t = regions[owner].thicknessScale * (regions[owner].edgeThicknessFactors[e] ?? 1)
            }
            let w = restEdgeLengths[e] * Swift.max(t, 0)
            weight[e] += 0.5 * w; weight[j] += 0.5 * w; total += w
        }
        let latexTotal = latexMassPerVertex.reduce(0, +)
        guard total > 0, latexTotal > 0 else { rubberMassPerVertex = latexMassPerVertex; return rubberMassPerVertex }
        rubberMassPerVertex = weight.map { $0 * latexTotal / total }
        return rubberMassPerVertex
    }
    /// Latex weight per vertex for the gravity pass (rubber where it is when that switch is on).
    private var gravityLatexPerVertex: [Double] {
        SoftBalloon.latexMassByThickness && rubberMassPerVertex.count == vertexCount ? rubberMassPerVertex : latexMassPerVertex
    }
    private func addGasMassByNearestMembrane(env: GasEnvironment, options: SolverOptions) {
        if SoftBalloon.latexMassByThickness {
            let rubber = prepareRubberMass()
            for i in 0..<vertexCount { workingMasses[i] += rubber[i] - latexMassPerVertex[i] }
        }
        let reference = restPositions.count == vertexCount ? restPositions : workingPositions
        if gasWeightMassPerVertex.count != vertexCount {
            gasWeightMassPerVertex = [Double](repeating: 0, count: vertexCount)
            buoyancyVolumePerVertex = [Double](repeating: 0, count: vertexCount)
        } else {
            for i in 0..<vertexCount { gasWeightMassPerVertex[i] = 0; buoyancyVolumePerVertex[i] = 0 }
        }
        for (ri, region) in regions.enumerated() {
            let set = gasShareSet(ri)
            let shares: [Double]
            if let cached = nearestMembraneGasShares[ri], cached.count == set.ids.count { shares = cached }
            else {
                let start = DispatchTime.now().uptimeNanoseconds
                shares = SoftBalloon.nearestMembraneShares(points: reference, ids: set.ids, nextVertex: nextVertex,
                                                           polygons: set.polygons, samples: SoftBalloon.nearestMembraneSamples)
                nearestMembraneGasShares[ri] = shares
                SoftBalloon.diagnosticCounterLock.lock(); SoftBalloon.diagnosticNearestMembraneSeconds += Double(DispatchTime.now().uptimeNanoseconds - start) * 1e-9; SoftBalloon.diagnosticCounterLock.unlock()
            }
            let volume = region.volume()
            let inertial = region.gasMass + region.liquidMass + options.addedMassCoefficient * env.density * volume
            let total = shares.reduce(0, +)
            for (k, vid) in set.ids.enumerated() {
                let f = total > 0 ? shares[k] / total : 1.0 / Double(set.ids.count)
                workingMasses[vid] += inertial * f
                gasWeightMassPerVertex[vid] += region.gasMass * f
                buoyancyVolumePerVertex[vid] += volume * f
            }
        }
        gasLoadByShare = true
    }
    /// Area samples per region for the nearest-membrane partition (once per body).
    public static var nearestMembraneSamples = 6000
    /// Total time spent computing nearest-membrane partitions (write-only diagnosis), s.
    public static var diagnosticNearestMembraneSeconds = 0.0
    /// Nearest-membrane partition of the area inside `polygons` (even-odd over their closed
    /// cycles) onto `ids`: grid cell centres, each to the nearest membrane edge (i, nextVertex[i])
    /// with both ends in `ids`, split between its ends by the nearest point's position.
    static func nearestMembraneShares(points x: [Vector2], ids: [Int], nextVertex: [Int],
                                      polygons: [[Int]], samples: Int) -> [Double] {
        var share = [Double](repeating: 0, count: ids.count)
        var slot = [Int: Int](minimumCapacity: ids.count)
        for (k, v) in ids.enumerated() { slot[v] = k }
        var ea: [Int] = [], eb: [Int] = []
        var ax: [Double] = [], ay: [Double] = [], dx: [Double] = [], dy: [Double] = [], il2: [Double] = []
        for (k, v) in ids.enumerated() {
            guard v >= 0, v < x.count else { continue }
            let j = nextVertex[v]
            guard j >= 0, j < x.count, let kj = slot[j] else { continue }
            let d = x[j] - x[v], l2 = d.lengthSquared
            guard l2 > 1e-18 else { continue }
            ea.append(k); eb.append(kj); ax.append(x[v].x); ay.append(x[v].y); dx.append(d.x); dy.append(d.y); il2.append(1 / l2)
        }
        guard !ea.isEmpty else { return share }
        var segs: [(Vector2, Vector2)] = []
        var area = 0.0, minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
        for poly in polygons where poly.count >= 3 {
            var a2 = 0.0
            for k in poly.indices {
                let p = x[poly[k]], q = x[poly[(k + 1) % poly.count]]
                segs.append((p, q)); a2 += p.cross(q)
                minX = Swift.min(minX, p.x); maxX = Swift.max(maxX, p.x); minY = Swift.min(minY, p.y); maxY = Swift.max(maxY, p.y)
            }
            area += abs(0.5 * a2)
        }
        guard area > 1e-12, samples > 0 else { return share }
        let h = (area / Double(samples)).squareRoot()
        let rows = Int(((maxY - minY) / h).rounded(.up))
        var crossings: [Double] = []
        let m = ea.count
        func nearest(_ px: Double, _ py: Double) -> (d2: Double, e: Int, t: Double) {
            var best = Double.infinity, bk = 0, bt = 0.0
            for e in 0..<m {
                let rx = px - ax[e], ry = py - ay[e]
                let t = Swift.min(Swift.max((rx * dx[e] + ry * dy[e]) * il2[e], 0), 1)
                let ex = rx - t * dx[e], ey = ry - t * dy[e]
                let d2 = ex * ex + ey * ey
                if d2 < best { best = d2; bk = e; bt = t }
            }
            return (best, bk, bt)
        }
        func inside(_ px: Double, _ py: Double) -> Bool {
            var odd = false
            for (p, q) in segs where (p.y > py) != (q.y > py) {
                if px < p.x + (py - p.y) * (q.x - p.x) / (q.y - p.y) { odd.toggle() }
            }
            return odd
        }
        // Near the membrane (and so everywhere in a thin neck) a sample cell is split into
        // 2 x 2 and then 4 x 4 sub-cells, so each short neck edge gets its own samples.
        func add(_ px: Double, _ py: Double, size: Double, weight: Double, level: Int) {
            let n = nearest(px, py)
            if level < 2, n.d2 < 4 * size * size {
                let q = 0.25 * size
                for (ox, oy) in [(-q, -q), (q, -q), (-q, q), (q, q)] where inside(px + ox, py + oy) {
                    add(px + ox, py + oy, size: 0.5 * size, weight: 0.25 * weight, level: level + 1)
                }
                return
            }
            share[ea[n.e]] += (1 - n.t) * weight
            share[eb[n.e]] += n.t * weight
        }
        for r in 0..<rows {
            let y = minY + (Double(r) + 0.5) * h
            crossings.removeAll(keepingCapacity: true)
            for (p, q) in segs where (p.y > y) != (q.y > y) {
                crossings.append(p.x + (y - p.y) * (q.x - p.x) / (q.y - p.y))
            }
            crossings.sort()
            var c = 0
            while c + 1 < crossings.count {
                let x0 = crossings[c], x1 = crossings[c + 1]
                c += 2
                var px = minX + ((x0 - minX) / h).rounded(.down) * h + 0.5 * h
                if px < x0 { px += h }
                while px < x1 {
                    add(px, y, size: h, weight: 1, level: 0)
                    px += h
                }
            }
        }
        let sum = share.reduce(0, +)
        guard sum > 0 else { return share }
        return share.map { $0 * (area / sum) }
    }

    func edgeLength(_ i: Int) -> Double {
        workingPositions[i].distance(to: workingPositions[nextVertex[i]])
    }

    /// 两个顶点沿环的最短步数；不在同一环时返回Int.max。
    public func ringDistance(_ a: Int, _ b: Int) -> Int {
        if loopOfVertex[a] != loopOfVertex[b] { return Int.max }
        let r = loopRanges[loopOfVertex[a]]
        let ia = a - r.start, ib = b - r.start
        let d = positiveModulo(ia - ib, r.count)
        return min(d, r.count - d)
    }

    func regionPerimeter(_ region: Region) -> Double {
        var p = 0.0
        for e in region.edgeIDs { p += edgeLength(e) }
        return p
    }

    /// 每条边的拉伸比。
    func edgeLambdas() -> [Double] {
        (0..<vertexCount).map { edgeLength($0) / restEdgeLengths[$0] }
    }

    func kineticEnergy() -> Double {
        var e = 0.0
        for i in 0..<vertexCount { e += 0.5 * workingMasses[i] * workingVelocities[i].lengthSquared }
        return e
    }

    func maxSpeed() -> Double {
        workingVelocities.reduce(0.0) { max($0, $1.length) }
    }

    /// 顶点位置的算术中心。
    private var workingCentroid: Vector2 {
        var c = Vector2.zero
        for p in workingPositions { c += p }
        return c * (1.0 / Double(vertexCount))
    }

    /// 总惯性质量，kg。
    private var workingTotalMass: Double { workingMasses.reduce(0.0, +) }

    /// 总动量，kg·m/s。
    private var workingMomentum: Vector2 {
        var p = Vector2.zero
        for i in 0..<vertexCount { p += workingVelocities[i] * workingMasses[i] }
        return p
    }

    /// 质量加权质心速度。
    private var workingCenterVelocity: Vector2 {
        let m = workingTotalMass
        return m > 0 ? workingMomentum * (1.0 / m) : .zero
    }

    /// 轴对齐包围盒。
    private var workingBoundingBox: BoardRect {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for p in workingPositions {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// 顶点沿方向n的投影宽度。
    func projectedWidth(along n: Vector2) -> Double {
        var lo = Double.infinity, hi = -Double.infinity
        for p in workingPositions {
            let d = p.dot(n)
            lo = min(lo, d); hi = max(hi, d)
        }
        return hi - lo
    }

    /// 颈根／气嘴区在接触下被撑成喇叭口的修法（2026-09-17）。
    ///
    /// **根因（`--stage` 逐阶段实测，round/top 压到面积比 0.95 的准静态平衡）**：
    /// 接触本身**没有**把颈根边拉长（接触前后 λ颈根 10.596 → 10.596，个别边还被压短了 8.14 → 6.72）。
    /// 真正拉开它的是紧随其后的腔面积零柔度硬约束：窗口把主腔压扁，`projectGasArea` 必须把面积还回来，
    /// 而整只球唯一还能外扩的地方就是颈——一个阶段就把 λ颈根 从 10.6 推到 **33.7**（notes 49.9、treble 18.9）。
    /// `projectEdges` 里本来就有一条 λ_max 的硬帽（`len > cap` 那一支柔度为 0），可它**只扫一遍高斯-赛德尔**：
    /// 在一整串都超限的轮廓上，夹住一条边就把相邻那条拉得更长，实测只从 33.7 收到 **16.3**，
    /// 而且峰值**换了一条边**（边 91 在面积阶段还进不了前五，边阶段之后成了最大的 16.272）。
    /// 于是全流程里唯一收敛的限幅器只剩 `clampEdgeStretch`（8 轮扫掠、带链式传播），
    /// 它的上限却是 1.5×λ_max 的兜底线 8.71——**颈根就停在兜底线上，而不是材料上限上**。
    ///
    /// 修法就是「让 λ ≤ λ_max 这条约束也收敛一次」：复用这里已经写好的链式 8 轮扫掠，
    /// 在兜底那一轮之后，对颈根／气嘴区的边再按 λ_max 硬投影一遍，超出部分按质量分回两端、当作搬运。
    /// `.neck` 只作用于气嘴区顶点沿环外扩 `neckStretchRing` 步围出的那些边，因此
    /// **参考试验 A 到 E（`nozzle` 为 nil）逐位不进这条路**；`.global` 是对全部边做同样的事，留作 A/B。
    public enum NeckStretchClamp: Sendable {
        /// 2026-09-17 之前的行为：只有 1.5×λ_max 的兜底。
        case off
        /// 只夹颈根／气嘴区（默认）。
        case neck
        /// 全部边都夹到 λ_max（A/B 用；会改变 notes 的自由态，它的全球最大边本来就是 6.03 > λ_max）。
        case global
    }
    public static var neckStretchClamp: NeckStretchClamp = .neck
    /// 颈根窗口：从气嘴区顶点沿环再往主体走几步。2 对应探针「站 0 到 4」的口径。
    public static var neckStretchRing = 2
    /// 硬投影的扫掠轮数（决策113 定的 8 轮；标定时可改）。
    public static var clampSweeps = 8
    /// 候选乙：颈根／气嘴区的边约束额外扫几遍（0 为关）。与 `.neck` 独立，可单独 A/B。
    public static var neckEdgeExtraSweeps = 0
    /// 结口／唇端宽度的基准是否对「参考颈根宽」封顶（需求方1.1.0实机第2条，见 `NozzleDescriptor.rootWidth`）。
    public static var knotWidthBasisClamped = true
    /// 颈的横向封顶：逐站给对称顶点对一个宽度上限（需求方1.1.0实机第2、10条）。
    ///
    /// **为什么是横向**：决策186／191 量到窗口挤压时主腔被压掉的面积经「腔面积零柔度硬约束」
    /// 从颈里挤出去，把颈根撑成喇叭口（round 从上压 0.90 档颈根 11.0→100.9 mm、站4颈宽 +766%，
    /// 而沿中线的颈长只 +50%，需求方看到的正是「只加宽、不伸长」）。
    /// 把横向封住之后，那份面积没有别的出口，只能沿轴向走——这就是第10条要的伸长。
    /// 上限由关键形态给（标准帧与极限帧取大者 × `neckWidthAllowance`），所以正常充放气一路都够宽，
    /// 只有被外力撑开时才咬住。`keyframeSet` 或 `nozzle` 为空（参考试验A到E、程序化几何）时整条不执行。
    private static var donutStored_neckWidthClampEnabled = true
    public static var neckWidthClampEnabled: Bool {
        get { PolicyMirror.neckWidthClampEnabled.load(ordering: .acquiring) }
        set { mutateDonutPublicationPolicy(advancesPhysicalProvenance: true) { donutStored_neckWidthClampEnabled = newValue
            PolicyMirror.neckWidthClampEnabled.store(newValue, ordering: .releasing) } }
    }
    /// 上限相对关键形态宽度的倍数。**取 1.20**：这两个参数与边界接触是耦合的，
    /// 1.10 配 6 站时 round 气嘴朝下顶在左下角会激起 359° 的极限环（第3条的同一族），
    /// 站数 4 配余量 1.20 在实测的四形状 × 两落位 × 两朝向上全部安静。
    public static var neckWidthAllowance = 1.20
    /// 从唇往主体数几站（0 唇对、1 结对、2 气嘴区两端，≥3 已在主腔的颈上）。
    /// **取 4**：6 站会把主腔上的弦也封住，与腔面积零柔度硬约束对着推，在边界接触下不稳。
    public static var neckWidthStations = 4
    /// 某一站的关键形态宽度超过颈根站的这个倍数，就不当它是颈（donut 的孔环与 treble 的 S 形笔画
    /// 会让对称配对绕到形状另一头去，`KnotReport.waist` 踩过同一个坑）。
    public static var neckWidthSpanGuard = 3.0
    /// 结口之后那一小片（两个结顶点与两个唇顶点）不膨胀：这四点两两之间的六条距离全部封顶。
    /// 需求方原话「结口之后不膨胀，仅仅是软的」——封顶只挡变大，四个点照样可以整体平移、绕结口转、
    /// 被压弯（六条距离都在上限之内时这条约束一点不动），因此「软」的部分完全保留。
    private static var donutStored_knotBeyondClampEnabled = true
    public static var knotBeyondClampEnabled: Bool {
        get { PolicyMirror.knotBeyondClampEnabled.load(ordering: .acquiring) }
        set { mutateDonutPublicationPolicy(advancesPhysicalProvenance: true) { donutStored_knotBeyondClampEnabled = newValue
            PolicyMirror.knotBeyondClampEnabled.store(newValue, ordering: .releasing) } }
    }
    /// 上限相对关键形态（标准帧与极限帧取大者）的倍数。
    public static var knotBeyondAllowance = 1.02
    /// 颈根到结口那两条「柄」的上限倍数（比四边形宽松：卷边之外的那一小截颈身本来就能鼓一点）。
    public static var knotStemAllowance = 1.25
    /// 腔被压到标准面积以下时，气嘴区的目标面积封顶在标准面积（见 `projectGasArea`）。
    private static var donutStored_nozzleTargetSqueezeCapEnabled = true
    public static var nozzleTargetSqueezeCapEnabled: Bool {
        get { PolicyMirror.nozzleTargetSqueezeCapEnabled.load(ordering: .acquiring) }
        set { mutateDonutPublicationPolicy(advancesPhysicalProvenance: true) { donutStored_nozzleTargetSqueezeCapEnabled = newValue
            PolicyMirror.nozzleTargetSqueezeCapEnabled.store(newValue, ordering: .releasing) } }
    }
    /// 气嘴区只有**真的翻转**（有向面积 ≤ 0）时才走决策123 的翻转兜底，压扁不算（见 `unfoldInvertedRegions`）。
    public static var unfoldSkipsFlatNozzle = true
    /// 翻转兜底跳过本子步正被障碍物压着的顶点（见 `unfoldInvertedRegions`）。
    public static var unfoldSkipsContactedVertices = true
    /// 上面那条跳过**只认边界墙的接触**：被**窗口**压着的顶点照样兜底（决策222，2026-09-19）。
    ///
    /// **为什么要分开**：上面那条原本把「墙」与「窗口」一视同仁地算成「别动它」，
    /// 于是窗口把球压塌时**正需要兜底的那些顶点恰好一个都不动**，主腔一路塌到标准面积的 1% 到 3%
    /// （`retreat_flicker --gap` round 三档 0.013／0.019／0.018，轨三本来是 0.871／0.974／0.997），
    /// 塌到头之后 `PhysicsWorld.recoverCollapsedBalloon` 接手复位，并以**空的 `blockerIDs`** 退避；
    /// 「挤压」那条返回判据查的就是 `blockerIDs`，空集上重叠比恒为 0，于是下一帧无条件把球放回
    /// 那扇没动过的窗口底下（`SqueezeReleaseThresholdTests` 两处断言红的真因）。
    ///
    /// **为什么可以只留墙**：决策215 第3条要治的极限环全部集中在「气嘴顶在**边界墙**上」这一族——
    /// 改前 112 例里越 1 mm 的 8 例全在那里，最大的 round/bl/side 是 137.96 mm。
    /// 实测（`neck_contact_main --corner`，112 例）：分开之后**墙那 42 例（bl／b／br）逐位不变**
    /// （合计 9.57 mm、最大 5.71 notes/bl/down），搁板窗口那 70 例合计 11.57 → 11.38、最大 4.47 不变，
    /// 全表 21.13 → 20.94 mm，需求方图 04 姿态 bunny/bl/down 3.50 mm／0.93° 一位不动。
    /// 也就是这条分家**不花钱**。原始数据 `data/investigations/squeeze-retreat-regression-2026-09-19/`。
    ///
    /// 摁回 false 即决策215 的原始行为（上面那条对墙与窗口一视同仁）。
    public static var unfoldContactSkipWallsOnly = true
    /// 主腔（非喉道）被压到标准面积的这个比例以下时，翻转兜底不再跳过任何顶点。**0＝关（默认）**。
    ///
    /// 与上面那条冲着同一件事，口径是「压扁到什么程度」而不是「谁在压」。
    /// **默认关是实测定的**（同一份原始数据）：取 0.50 时两头都不成——坍塌是连续的，
    /// 等腔掉到一半再放开兜底已经来不及（round 从 0.50 走到 0.030 只用了 7 帧，仍被压到 0.022 到 0.027）；
    /// 而「压扁」退避的触发线是面积比 0.55（`PhysicsSettings.maxAreaDeficitSlider = 45`）比它更早咬住，
    /// `SqueezeReleaseThresholdTests` 的前置退避成因会由「挤压」变成「压扁」，反而多红一处。
    /// 留这个旗子是给将来重标那条线时再评。
    public static var unfoldContactSkipMainAreaFloor: Double = 0
    /// 气嘴那几条上限是否跟着当前形态参数在三帧之间插值（默认 false＝取标准帧与极限帧的较大者）。
    ///
    /// **默认关**：跟着 s_key 走在道理上更干净，但实测它在**自由态**就咬住——
    /// bunny 静置时颈根宽由 9.98 掉到 7.58 mm、notes 由 14.69 掉到 8.05，
    /// 原因是运行时的气嘴本来就比标准关键形态大一截（喉道按压差定目标，标准腔压下 λ_target 已是 1.016 到 1.029，
    /// 而 bunny／notes 的气嘴边超出标准帧三成以上）。取极限帧当上限天然留出这一截余量，
    /// 自由态逐位不动，只在被外力撑开时才咬。留这个旗子是为了将来重标关键形态后再评。
    public static var knotBeyondFollowsShapeParameter = false
    /// 封顶的扫掠轮数：夹住一处会把面积挤给相邻一处，一轮收敛不了。
    public static var neckWidthSweeps = 3
    /// 每轮只收回超出量的这个比例（1 = 一步到位）。**取 0.5**：一步到位是个硬开关，
    /// 在「刚好压到上限附近」的位形上会与接触逐帧对推，实测 round 气嘴朝下顶在左下角、余量 1.15 那一档
    /// 会激起 359° 的极限环；半步收回把它压掉，三轮扫掠合起来仍然收敛到上限的 87.5% 以内。
    public static var neckWidthRelax = 0.5

    /// 候选丙：接触修正在颈根附近按「该顶点所在边的当前 λ」衰减（false 为关）。
    /// λ 到达 `contactFalloffOnset`×λ_max 开始衰减，到 λ_max 时衰减到 0。
    public static var contactLambdaFalloff = false
    public static var contactFalloffOnset = 0.8

    /// 候选丙的衰减系数：取该顶点两条相邻边里更大的那个 λ，越接近 λ_max 推得越少，
    /// 到 λ_max 完全不推（位移就留给别的顶点，相当于把它转给邻居）。1 表示不衰减。
    @inline(__always)
    static func contactFalloff(_ b: SoftBalloon, vertex i: Int) -> Double {
        let lamMax = b.law.lambdaMax
        guard lamMax > 1 else { return 1 }
        let onset = lamMax * SoftBalloon.contactFalloffOnset
        guard lamMax > onset else { return 1 }
        let a = b.restEdgeLengths[i] > 1e-12 ? b.edgeLength(i) / b.restEdgeLengths[i] : 0
        let pi = b.prevVertex[i]
        let c = b.restEdgeLengths[pi] > 1e-12 ? b.edgeLength(pi) / b.restEdgeLengths[pi] : 0
        let lam = Swift.max(a, c)
        if lam <= onset { return 1 }
        if lam >= lamMax { return 0 }
        return 1 - (lam - onset) / (lamMax - onset)
    }

    /// 颈根／气嘴区的边掩码（拓扑量，只随 `nozzle` 与 `neckStretchRing` 变，缓存到本体上）。
    private var neckMaskCache: [Bool] = []
    private var neckMaskRing = -1
    private var neckMaskNozzle: NozzleDescriptor?
    /// 本子步最近一次 `clampEdgeStretch` 用的兜底线（`SolverOptions.maxEdgeStretch`）。
    /// 翻转区兜底之后补夹时要用它当松的那一档，见 `clampNeckStretch`。
    private var lastEdgeStretchLimit = Double.infinity
    func neckClampMask() -> [Bool] {
        if neckMaskRing == SoftBalloon.neckStretchRing, neckMaskNozzle == nozzle,
           neckMaskCache.count == vertexCount { return neckMaskCache }
        var inNeck = [Bool](repeating: false, count: vertexCount)
        if let nz = nozzle {
            if nz.regionIndex >= 0, nz.regionIndex < regions.count {
                for v in regions[nz.regionIndex].vertexIDs where v >= 0 && v < vertexCount { inNeck[v] = true }
            }
            for v in [nz.lipA, nz.lipB, nz.knotA, nz.knotB, nz.rootA, nz.rootB]
            where v >= 0 && v < vertexCount { inNeck[v] = true }
            for _ in 0..<Swift.max(SoftBalloon.neckStretchRing, 0) {
                var next = inNeck
                for v in 0..<vertexCount where inNeck[v] {
                    next[nextVertex[v]] = true
                    next[prevVertex[v]] = true
                }
                inNeck = next
            }
        }
        var mask = [Bool](repeating: false, count: vertexCount)
        for e in 0..<vertexCount where inNeck[e] && inNeck[nextVertex[e]] { mask[e] = true }
        neckMaskCache = mask
        neckMaskRing = SoftBalloon.neckStretchRing
        neckMaskNozzle = nozzle
        return mask
    }

    /// 逐边长度的兜底上限（需求方2026-09-16）：任何一段球皮都不该被拉到不真实的长度。
    /// 在全部约束之后再走两轮硬性回拉，按质量分摊、当作搬运（同步移动子步起点），因此不注入速度。
    func clampEdgeStretch(_ limit: Double) {
        lastEdgeStretchLimit = limit
        // 颈的横向封顶与气嘴不膨胀跟着这一步走：`clampEdgeStretch` 是子步里
        // `projectInternalConstraints` 末尾与 `PhysicsWorld` 6.5（附着之后）各调用一次的那个位置，
        // 也就是「位置还能动、速度尚未回算」的两个点，不必动 `PhysicsWorld`。
        // **放在逐边兜底之前**：这两条封顶会把顶点沿连线挪动，可能把邻边拉过 1.5×λ_max 的兜底线
        // （实测 heart 从上压 0.95 档放在之后时全球最大边 8.71→10.19），让兜底跑在后面才守得住。
        clampNeckWidth()
        // Owned numerical strain already has compliant edges and the coupled
        // implicit material solve. A later Gauss-Seidel pair clamp replaces that
        // continuous field with isolated cap-length spikes (also when World
        // calls this function again after attachments). Keep mouth width logic,
        // but do not add a second hard edge response to this numerical path.
        if runtimeBackend == .ownedProduction && numericalConstraintResponseEnabled {return}
        if numericalConstraintResponseEnabled {
            // Retain the separate broad product stretch bound, but no extra
            // lambdaMax clamp on local neck material rows.
            clampEdgeStretchPass(limit,tightLimit:0,tightMask:nil)
            return
        }
        switch SoftBalloon.neckStretchClamp {
        case .off:
            clampEdgeStretchPass(limit, tightLimit: 0, tightMask: nil)
        case .neck:
            // A 到 E 没有气嘴，掩码全假，这一路等于不存在
            clampEdgeStretchPass(limit, tightLimit: law.lambdaMax,
                                 tightMask: nozzle != nil ? neckClampMask() : nil)
        case .global:
            clampEdgeStretchPass(Swift.min(limit, law.lambdaMax), tightLimit: 0, tightMask: nil)
        }
    }

    /// 颈的横向封顶与结口之后的不膨胀（2026-09-18，第三十批第 2、10 条）。
    ///
    /// 两条都是**距离上限**，做法与 `clampEdgeStretchPass` 完全一致：超出部分沿两点连线按质量分回两端，
    /// 位置与 `previousPositions` 同步搬运。冲量沿连线、等大反向，**线动量与角动量都不变、速度一点不动**，
    /// 因此不会重蹈决策170 那条「收唇端注入角动量、notes 自转不停」的覆辙
    /// （那一条注入在形状匹配的逐顶点目标改写上，不是在这种成对的距离投影上）。
    ///
    /// 上限全部由关键形态导出，只封顶不设下限：放气时几何自己缩小，约束一律不动。
    func clampNeckWidth() {
        guard provenancePoseMutationAllowed() else { return }
        guard SoftBalloon.neckWidthClampEnabled || SoftBalloon.knotBeyondClampEnabled else { return }
        guard nozzle != nil, keyframeSet != nil else { return }
        let caps = neckWidthCaps()
        guard !caps.isEmpty else { return }
        // 气嘴自己那几条（`followsShapeParameter`）按**当前形态参数**取上限：气嘴整体在三帧之间缩放，
        // 拿固定的极限帧当上限会放到 3 倍（实测 round 从上压 0.95 档结后面积仍是标准帧的 2.96 倍），
        // 拿固定的标准帧又会在极限充气时把卷边夹死。s_key 由气嘴区自己的目标面积反查，
        // 而目标面积已被 `nozzleTargetSqueezeCapEnabled` 封在标准面积以内，外力挤压推不动它。
        let sNozzle: Double
        do { sNozzle = try checkedNozzleShapeParameter() }
        catch { abortSelectedGasReference(error); return }
        for _ in 0..<Swift.max(SoftBalloon.neckWidthSweeps, 1) {
            var moved = false
            for c in caps {
                var cap = c.cap
                if c.followsShapeParameter, let kf = keyframeSet {
                    cap = kf.position(c.a, s: sNozzle).distance(to: kf.position(c.b, s: sNozzle)) * c.allowance
                }
                let d = workingPositions[c.b] - workingPositions[c.a]
                let len = d.length
                guard len > cap, len > 1e-12 else { continue }
                let wa = 1.0 / workingMasses[c.a], wb = 1.0 / workingMasses[c.b]
                let w = wa + wb
                guard w > 1e-18 else { continue }
                let n = d * (1.0 / len)
                let excess = (len - cap) * c.relax
                let da = n * (excess * wa / w)
                let db = n * (-excess * wb / w)
                workingPositions[c.a] += da
                workingPreviousPositions[c.a] += da
                workingPositions[c.b] += db
                workingPreviousPositions[c.b] += db
                moved = true
            }
            if !moved { break }
        }
    }

    struct NeckWidthCap {
        var a: Int
        var b: Int
        /// 固定上限（颈那几站用极限帧与标准帧的较大者）。
        var cap: Double
        /// 气嘴自己那几条：上限改按当前形态参数在三帧之间插值。
        var followsShapeParameter = false
        var allowance = 1.0
        /// 每轮收回超出量的比例。颈那几站取 `neckWidthRelax`（半步，防与接触对推），
        /// 气嘴自己那几条取 1（一步到位）：它们不与边界接触耦合，半步收不住
        /// （实测 heart 从上压 0.90 档唇边仍被拉到关键形态上限的 1.76 倍）。
        var relax = 1.0
    }
    private var neckWidthCapCache: [NeckWidthCap] = []
    private var neckWidthCapKey: String = ""

    /// 气嘴区当前的形态参数（与 `projectShapeMatching` 同一套反查）。
    func nozzleShapeParameter() -> Double {
        precondition(selectedTerminalReference == nil, "selected terminal requires checked geometry read")
        guard let nz = nozzle, let kf = keyframeSet,
              nz.regionIndex >= 0, nz.regionIndex < regions.count,
              nz.regionIndex < kf.areaTables.count, kf.areaTables[nz.regionIndex].count >= 2 else { return 0 }
        let r = regions[nz.regionIndex]
        let aGoal = r.targetArea ?? r.deflatedArea
        return KeyframeSet.shapeParameter(table: kf.areaTables[nz.regionIndex],
                                          area: Swift.max(aGoal, r.deflatedArea))
    }

    private func checkedNozzleShapeParameter() throws -> Double {
        if selectedTerminalReference != nil, let nz = nozzle {
            guard let goal = try selectedGoal(nz.regionIndex) else { throw SelectedDryReferenceFailure.missingGeometry }
            return goal.coordinate
        }
        return nozzleShapeParameter()
    }

    /// 上限表（拓扑量＋关键形态，只随 `nozzle`、关键形态与四个静态参数变，缓存在本体上）。
    func neckWidthCaps() -> [NeckWidthCap] {
        guard let nz = nozzle, let kf = keyframeSet else { return [] }
        let key = "\(SoftBalloon.knotBeyondFollowsShapeParameter)|\(SoftBalloon.neckWidthStations)|\(SoftBalloon.neckWidthAllowance)|\(SoftBalloon.neckWidthSpanGuard)|\(SoftBalloon.knotBeyondAllowance)|\(SoftBalloon.knotStemAllowance)|\(SoftBalloon.neckWidthRelax)|\(SoftBalloon.neckWidthClampEnabled)|\(SoftBalloon.knotBeyondClampEnabled)|\(nz.lipA),\(nz.lipB)"
        if key == neckWidthCapKey, !neckWidthCapCache.isEmpty { return neckWidthCapCache }
        var out: [NeckWidthCap] = []
        guard kf.standard.count == vertexCount, kf.max.count == vertexCount else { return [] }
        @inline(__always) func frameWidth(_ a: Int, _ b: Int) -> Double {
            Swift.max(kf.standard[a].distance(to: kf.standard[b]), kf.max[a].distance(to: kf.max[b]))
        }
        if SoftBalloon.neckWidthClampEnabled {
            // 站 j：a = prev^j(lipA)，b = next^j(lipB)。走环表而不是取模，donut／treble 的孔环才不会被串进来。
            var a = nz.lipA, b = nz.lipB
            var rootRef = 0.0
            for j in 0...Swift.max(SoftBalloon.neckWidthStations, 0) {
                if j > 0 {
                    a = prevVertex[a]
                    b = nextVertex[b]
                }
                guard a != b, a >= 0, b >= 0, a < vertexCount, b < vertexCount else { break }
                let w0 = frameWidth(a, b)
                guard w0 > 1e-9 else { continue }
                if j == 2 { rootRef = w0 }                       // 站2＝气嘴区两端，颈根的参照
                if j > 2, rootRef > 1e-9, w0 > rootRef * SoftBalloon.neckWidthSpanGuard { break }
                out.append(NeckWidthCap(a: a, b: b, cap: w0 * SoftBalloon.neckWidthAllowance,
                                        relax: SoftBalloon.neckWidthRelax))
            }
        }
        if SoftBalloon.knotBeyondClampEnabled {
            // 结口之后那一小片：**只封三条边**（结→唇两条与唇边），不封对角线。
            // 边长封住之后这一片的周长长不了，尺寸就长不了；它仍然可以从近乎压平的位形张开成
            // 需求方要的那个小三角，也可以整体平移、绕结口转、被压弯——正是「不膨胀，仅仅是软的」。
            // **对角线不能封**：标准帧里这四个点近乎共线（决策154 记过 notes「四个尖端顶点严格共线、
            // 结口有向面积 0.000」），退化位形上六条距离全封是超定的，高斯-赛德尔会把它整块压塌——
            // 实测 bunny 自由态气嘴区面积由标准帧的 0.96 倍塌到 0.56 倍、heart 0.85 档颈根宽 −71.6%。
            for (a, b) in [(nz.knotA, nz.lipA), (nz.lipA, nz.lipB), (nz.lipB, nz.knotB)] {
                guard a >= 0, b >= 0, a < vertexCount, b < vertexCount, a != b else { continue }
                let w0 = frameWidth(a, b)
                guard w0 > 1e-9 else { continue }
                out.append(NeckWidthCap(a: a, b: b, cap: w0 * SoftBalloon.knotBeyondAllowance,
                                        followsShapeParameter: SoftBalloon.knotBeyondFollowsShapeParameter,
                                        allowance: SoftBalloon.knotBeyondAllowance))
            }
            // 颈根到结口那两条「柄」：结口那一段是预先卷起加厚的实橡胶（决策73 的卷边），
            // 不该被拉成十几毫米的细杆。只封顶不封下限，余量比四边形宽松（默认 1.25）。
            // **不封气嘴区的对角线**：15 条两两距离全封会把气嘴变成刚体，实测 round 从上压 0.95 档
            // 全球最大边 λ 冲到 16.74、bunny 出现自交，接触与面积约束全挤到相邻边上。
            for (a, b) in [(nz.rootA, nz.knotA), (nz.rootB, nz.knotB)] {
                guard a >= 0, b >= 0, a < vertexCount, b < vertexCount else { continue }
                let w0 = frameWidth(a, b)
                guard w0 > 1e-9 else { continue }
                out.append(NeckWidthCap(a: a, b: b, cap: w0 * SoftBalloon.knotStemAllowance,
                                        followsShapeParameter: SoftBalloon.knotBeyondFollowsShapeParameter,
                                        allowance: SoftBalloon.knotStemAllowance))
            }
        }
        neckWidthCapCache = out
        neckWidthCapKey = key
        return out
    }

    /// 颈根／气嘴区那一档单独再夹一次。
    ///
    /// `PhysicsWorld`在 6.5 的逐边兜底**之后**还有一步翻转区兜底（决策123，`unfoldInvertedRegions`），
    /// 它按刚体拟合把翻转的区域拉回参考形状，会重新拉长颈根边——实测 round/top 0.95 档
    /// 「兜底后 5.806 → 翻转兜底之后 6.370」，把 `PhysicsWorld.unfoldRate` 设成 0 时全档回到 5.81，
    /// 是逐位可分离的一项。那一步的调用顺序在 `PhysicsWorld` 里，不归这条轨改，所以在它自己末尾补一次。
    func clampNeckStretch() {
        if numericalConstraintResponseEnabled {
            clampEdgeStretchPass(lastEdgeStretchLimit,tightLimit:0,tightMask:nil)
            return
        }
        switch SoftBalloon.neckStretchClamp {
        case .off:
            return
        case .neck:
            guard nozzle != nil else { return }
            // 两档一起夹：只夹紧的那一档会把超出部分挤到窗口外的邻边上，实测 round/top 的
            // 全球最大边会从 8.71 反而涨到 9.18。`lastEdgeStretchLimit` 是本子步刚用过的兜底线。
            if lastEdgeStretchLimit.isFinite {
                clampEdgeStretchPass(lastEdgeStretchLimit, tightLimit: law.lambdaMax, tightMask: neckClampMask())
            } else {
                clampEdgeStretchPass(law.lambdaMax, tightLimit: 0, tightMask: neckClampMask(), maskedOnly: true)
            }
        case .global:
            clampEdgeStretchPass(law.lambdaMax, tightLimit: 0, tightMask: nil)
        }
    }

    /// 两档上限在**同一组扫掠**里一起夹（而不是先夹松的再夹紧的）。
    /// 分两轮跑过：紧的那一轮把超出部分挤给窗口外的邻边，而松的那一轮已经跑完了，没人再管它——
    /// 实测 round/top 0.95 档颈根回到 5.806，紧挨着窗口外的边 90 却被顶到 **14.677**，
    /// 只是把喇叭口往外挪了一格。合在一起扫，链式传播才会把两档上限同时满足。
    private func clampEdgeStretchPass(_ limit: Double, tightLimit: Double, tightMask: [Bool]?,
                                      maskedOnly: Bool = false) {
        guard provenancePoseMutationAllowed() else { return }
        guard limit.isFinite, limit > 1 else { return }
        let tight = (tightMask != nil && tightLimit > 1) ? tightLimit : 0
        // 链式传播：夹住一条边会把邻边拉长，2轮扫掠在被强拉的轮廓上收敛不了
        // （实测5 N单点按压后notes仍有λ=8.85、treble 11.28，上限本该是6.75）。见决策113。
        for _ in 0..<SoftBalloon.clampSweeps {
            var moved = false
            for i in 0..<vertexCount {
                if maskedOnly, let m = tightMask, !m[i] { continue }
                let j = nextVertex[i]
                let l0 = restEdgeLengths[i]
                guard l0 > 1e-12 else { continue }
                let d = workingPositions[j] - workingPositions[i]
                let len = d.length
                var lim = limit
                if tight > 0, let m = tightMask, m[i] { lim = tight }
                let cap = l0 * lim
                guard len > cap, len > 1e-12 else { continue }
                let wi = 1.0 / workingMasses[i], wj = 1.0 / workingMasses[j]
                let w = wi + wj
                guard w > 1e-18 else { continue }
                let n = d * (1.0 / len)
                let excess = len - cap
                let di = n * (excess * wi / w)
                let dj = n * (-excess * wj / w)
                workingPositions[i] += di
                workingPreviousPositions[i] += di
                workingPositions[j] += dj
                workingPreviousPositions[j] += dj
                moved = true
            }
            if !moved { break }
        }
    }

    /// 是否已经进入不可恢复的状态（需求方2026-09-16的兜底判定）：
    /// 任一腔面积非正（多边形翻转）、出现非有限坐标或速度、或总面积掉到目标的2%以下。
    var isUnrecoverable: Bool {
        for p in workingPositions where !p.x.isFinite || !p.y.isFinite { return true }
        for v in workingVelocities where !v.x.isFinite || !v.y.isFinite { return true }
        var area = 0.0, target = 0.0
        for r in regions where !r.isThroat {
            if r.area <= 0 { return true }
            area += r.area
            target += Swift.max(r.targetArea ?? r.standardArea, 0)
        }
        if target > 1e-12 && area / target < 0.02 { return true }
        // 质点跑到离质心过远的位置：靠约束已经拉不回来了（需求方2026-09-16）
        let c = workingCentroid
        var radius = 0.0
        for p in restPositions { radius = Swift.max(radius, p.distance(to: .zero)) }
        if radius > 1e-9 {
            let limit = radius * 8.0
            for p in workingPositions where p.distance(to: c) > limit { return true }
        }
        return false
    }

    /// 把形状复位成「参考形状按目标面积缩放」，保持当前质心，速度清零（需求方2026-09-16的兜底）。
    /// 已经翻转的多边形靠约束是拉不回来的，只能整体重置。
    public func resetShapeToGoal() {
        guard provenancePoseMutationAllowed(), provenancePhase == .building else {
            _ = provenanceFail("contact_provenance_reset_requires_build_owner"); return
        }
        guard vertexCount > 0 else { return }
        var c = Vector2.zero
        var restCenter = Vector2.zero
        var finite = 0
        for p in workingPositions where p.x.isFinite && p.y.isFinite { c += p; finite += 1 }
        c = finite > 0 ? c * (1.0 / Double(finite)) : Vector2.zero
        for p in restPositions { restCenter += p }
        restCenter *= 1.0 / Double(vertexCount)
        var aGoal = 0.0, aRest = 0.0
        for (ci, r) in regions.enumerated() {
            aGoal += Swift.max(r.targetArea ?? r.standardArea, selectedShapeMinimum(r))
            aRest += restAreas[ci]
        }
        let scale = aRest > 1e-12 ? Swift.max((aGoal / aRest).squareRoot(), 1e-3) : 1.0
        for i in 0..<vertexCount {
            let p = c + (restPositions[i] - restCenter) * scale
            workingPositions[i] = p
            workingPreviousPositions[i] = p
            workingVelocities[i] = .zero
        }
        restartSelfCCDReference()
        updateRegionGeometry()
    }

    /// 沿方向n的「当前宽度 / 目标宽度」。目标宽度与当前凹凸无关（只随气量变），
    /// 因此这是一个不会被自身形变污染的形变口径（需求方2026-09-16）。
    func widthRatio(along n: Vector2) -> Double {
        let goal = goalWidth(along: n)
        guard goal > 1e-9 else { return 1 }
        return projectedWidth(along: n) / goal
    }

    /// **退避判据的统一口径**（决策134）：沿某个方向被压掉的宽度比例，0为没被压、0.5为压掉一半。
    /// 与`RetreatStateMachine.observe`里算的`q`同一个式子；遮盖与拥挤两条路径也改用它，
    /// 以免三条触发各用一套口径、谁先到谁说了算（需求方2026-09-16「需要统一阈值设置方式和口径」）。
    func squeezeFraction(along n: Vector2) -> Double {
        let goal = goalWidth(along: n)
        guard goal > 1e-9 else { return 0 }
        return Swift.max(1.0 - projectedWidth(along: n) / goal, 0)
    }

    /// 两个主轴上被压得最狠的那一个方向的挤压量。没有具体受压方向时（遮盖、拥挤）用它。
    func worstSqueezeFraction() -> Double {
        Swift.max(squeezeFraction(along: Vector2(x: 1, y: 0)), squeezeFraction(along: Vector2(x: 0, y: 1)))
    }

    /// 形变濒危度，0为健康、1为已到异常寸前（需求方2026-09-16）。
    ///
    /// 取两项里更危险的一项：一是x、y两轴上「被压掉的宽度比例」相对`limit`的占比，
    /// 二是各腔面积之和相对目标的亏空（掉到目标的一半就算满格）。
    /// 外力与拖拽都按它做渐进阻力：直接硬限幅会让手感突变，渐进阻力只在濒危时才出现。
    /// 诊断开关：逐区濒危项（决策121）。
    public static var perRegionRiskEnabled = true

    /// 形变濒危度的**宽度项按松弛度淡出**（2026-09-18 夜）。关掉即回到淡出之前的行为，只为 A/B 保留。
    ///
    /// 球皮松弛（气量接近放空）时，2D 剪影上的跨度不再由膜决定，而是由球躺在什么上面决定：
    /// 放气球落在屏幕下沿就会自然摊平，实测 bunny／notes 放气态贴地时 y 轴宽度比只剩 0.79、0.79，
    /// 濒危度的宽度项直接顶满，`deformationBrake` 恒为 0、抓取合力恒为 0（需求方反馈第 6 条）。
    /// 而「摊平」对放气球根本不是危险：它没有气压可失，真正的危险（区域面积过零、多边形翻转）
    /// 由逐区项（`area/deflatedArea < 0.6`）看着，那一项与气量无关。
    /// 淡出用的是`updateBendingGoal`里已经在用的同一条 slack smoothstep（同样的理由、同样的式子）。
    public static var riskWidthSlackFade = true

    /// 球皮松弛度（0＝放空、1＝标准及以上），按非喉道区的标准面积加权。
    /// 与`updateBendingGoal`里逐区的 slack 同一条式子。
    func membraneSlack() -> Double {
        var sum = 0.0, weight = 0.0
        for region in regions where !region.isThroat {
            let span = Swift.max(region.standardArea * SoftBalloon.slackAreaFraction - selectedSlackMinimum(region), 1e-12)
            var s = Swift.min(Swift.max((region.targetArea ?? region.standardArea) - selectedSlackMinimum(region), 0.0) / span, 1.0)
            s = s * s * (3.0 - 2.0 * s)
            let w = Swift.max(region.standardArea, 0)
            sum += s * w
            weight += w
        }
        return weight > 1e-15 ? sum / weight : 1.0
    }

    func deformationRisk(limit: Double) -> Double {
        guard limit > 0 else { return 0 }
        var worst = 0.0
        // 分母用关键形态插值出来的目标宽度（见`deflatedGoalWidthEnabled`）：
        // 放气态的目标形状是未充气关键形态，不是标准形态的等比缩小。
        // 宽度项再按松弛度淡出（见`riskWidthSlackFade`）：球皮松弛时剪影跨度不由膜决定。
        let widthWeight = SoftBalloon.riskWidthSlackFade ? membraneSlack() : 1.0
        if widthWeight > 0 {
            for n in [Vector2(x: 1, y: 0), Vector2(x: 0, y: 1)] {
                let goal = deformationGoalWidth(along: n)
                let ratio = goal > 1e-9 ? projectedWidth(along: n) / goal : 1
                worst = Swift.max(worst, (1.0 - ratio) / limit * widthWeight)
            }
        }
        var area = 0.0, target = 0.0
        for r in regions where !r.isThroat {
            area += Swift.max(r.area, 0)
            target += Swift.max(r.targetArea ?? r.standardArea, 0)
        }
        if target > 1e-12 { worst = Swift.max(worst, (1.0 - area / target) / 0.5) }
        // 逐区最薄弱的一处，**含喉道区**（决策121）：整球的投影宽度与总面积都看不出「某一只耳朵被压瘪」，
        // 而按压恰恰是局部的——实测command+左键挤压兔耳时t0与气嘴区面积直接变负（多边形翻转，λ算出nan），
        // 全局判据全程毫无反应。参照取**未充气面积**而不是目标面积：翻转发生在面积过零处，未充气面积是
        // 自然的标尺；用目标面积会把「打结的气嘴静止时就只有参照的21%」也算成濒危，刹车全程满格、耳朵压不动。
        // 气嘴区本来就被扎住闭合，单独排除。
        // 气嘴区被扎住、静止时本来就只剩未充气面积的两成，而且它翻转的成因是打结约束而非外力，
        // 纳入判据只会让刹车全程满格却拦不住（实测纳入后耳朵完全压不动，气嘴照样翻转），单独排除。
        let nozzleRegion = nozzle?.regionIndex ?? -1
        for (ri, r) in regions.enumerated() where SoftBalloon.perRegionRiskEnabled && ri != nozzleRegion && r.deflatedArea > 1e-12 {
            let ratio = r.area / r.deflatedArea
            if ratio < 0.6 { worst = Swift.max(worst, (0.6 - ratio) / 0.6) }
        }
        return Swift.min(Swift.max(worst, 0), 1)
    }

    /// 交错事后兜底（2026-09-18，候选丙）：见`foldRigidFallbackTick`。默认关，只为 A/B 与守门测试保留。
    public static var foldRigidFallbackEnabled = false
    /// 真自交连续存在多少个**子步**才触发兜底复位。240 Hz 下 24 个子步 = 0.1 秒，
    /// 足够让 CCD 与解缠先自己解开（实测能自解的形状都在两三个子步内解开）。
    public static var foldRigidFallbackSubsteps = 24
    /// 真自交判据的最小环距，与`PhysicsWorld.hasTrueSelfIntersection`同一口径。
    private static let provenancePolicyLock = NSRecursiveLock()
    private static var provenanceStoredMinRing = 3
    private static var provenanceStoredPolicyRevision: UInt64 = 0
    private static var donutStoredPublicationPolicyRevision: UInt64 = 0
    private static var provenancePolicyRevision: UInt64 {
        provenancePolicyLock.lock(); defer { provenancePolicyLock.unlock() }
        return provenanceStoredPolicyRevision
    }
    public static var foldSelfIntersectionMinRing: Int {
        get { provenancePolicyLock.lock(); defer { provenancePolicyLock.unlock() }; return provenanceStoredMinRing }
        set {
            Self.mutateDonutPublicationPolicy(advancesPhysicalProvenance: true) { provenanceStoredMinRing = newValue }
        }
    }
    /// 诊断计数：兜底复位触发了几次。
    public static var diagnosticFoldResets = 0
    /// 真自交已经连续存在几个子步。
    private var foldCrossSubsteps = 0
    /// 兜底夹持的标记缓冲（复用，避免每子步分配）。
    private lazy var clampFlags: [Bool] = [Bool](repeating: false, count: vertexCount)

    /// 候选甲的兜底夹持要检查的自碰撞候选对（顶点, 边），由`ContactSolver.project`每子步递过来。
    /// 每个子步开头清空（`beginSubstep`）。参考试验那条独立的`substep`路径不走接触求解，
    /// 这里永远是空的，所以那条路径逐位不变。
    var selfCCDWatch: [(Int32, Int32)] = []

    /// 候选乙的当前系数（0到1）：本子步自碰撞预测到「继续推就会穿过对侧边」时由
    /// `ContactSolver.project`写入，`deformationBrake`把它乘进抓取／球皮外力的合力里。
    /// 每个子步开头归1（`beginSubstep`），所以读到的永远是「上一子步的预测」，不会跨帧留陈值。
    var selfPenetrationFade: Double = 1.0
    /// 抓取形变刹车的**限速状态**（见`PhysicsWorld.grabBrakeSlewPerSecond`）：上一子步实际用的刹车值。
    /// `grabBegin` 时复位为 1。
    var grabBrakeState: Double = 1.0
    /// 与`selfPenetrationFade`配套的**分离方向**（单位向量，由接触面指向被推的顶点）。
    /// `applyGrabSpring` 的方向化衰减只缩合力在它反向上的分量，见`ContactSolver.grabFadeDirectional`。
    var selfPenetrationFadeDirection: Vector2 = .zero

    /// 濒危度对应的渐进阻力系数，1为不打折、0为完全挡住（需求方2026-09-16）。
    /// 只在`onset`之后才开始介入：阻力要「静默渐进」，正常按压与拖动的手感不能被它削掉
    /// （早先从0就线性介入，按压标定点被削掉15%，5 N内陷由19.89 mm掉到17.83 mm）。
    func deformationBrake(limit: Double, onset: Double = 0.7) -> Double {
        // 本方法是**纯形变口径**：只读濒危度，不再乘候选乙的`selfPenetrationFade`
        // （2026-09-18 集成时按 notes 轨 README §8 的 hunk 搬走了那一乘法）。
        // 自穿透预测的衰减现在显式写在`PhysicsWorld.applyGrabSpring`里，只作用于抓取合力；
        // `applySurfaceForce`也调本方法，搬走之后球皮外力**不再**吃这份衰减。
        let risk = deformationRisk(limit: limit)
        guard risk > onset, onset < 1 else { return 1.0 }
        return Swift.max(0.0, 1.0 - (risk - onset) / (1.0 - onset))
    }

    /// 形变判据的旋转不变化（决策180）。关掉即回到2026-09-17之前的行为，只为A/B保留。
    ///
    /// 为什么要这条：`goalWidth`投的是`restPositions`，也就是**参考朝向下**的静息形状，
    /// 而分子`projectedWidth`投的是当前位置。气球整体转过一个角度，分子换了、分母没换，
    /// **纯刚体旋转**（形变量按定义为零）就被读成「被压扁」。实测treble转90度濒危度由0.000跳到1.000，
    /// 而`PhysicsWorld.applyGrabSpring`把`deformationBrake`整体乘在抓取合力上，合力被乘成零，
    /// 观感就是需求方报的「横躺就拖不动、转回去又抓住」。同一个`goalWidth`也是退避挤压量的分母。
    public static var rotationInvariantWidthEnabled = true

    /// 当前形状相对静息形状的刚体最佳拟合转角，按质量加权的2D Kabsch：
    /// `θ = atan2(Σ m_i (r_i × p_i), Σ m_i (r_i · p_i))`，r、p分别是静息与当前位置相对**各自质心**的偏移。
    /// 返回(cosθ, sinθ)，退化时返回恒等。只做旋转，不含缩放与形变——缩放已由`goalWidth`里的s承担。
    func restFrameRotation() -> (cos: Double, sin: Double) {
        var mSum = 0.0, cNow = Vector2.zero, cRest = Vector2.zero
        for i in 0..<vertexCount {
            let m = workingMasses[i]
            mSum += m
            cNow += workingPositions[i] * m
            cRest += restPositions[i] * m
        }
        guard mSum > 1e-12 else { return (1, 0) }
        cNow *= 1.0 / mSum
        cRest *= 1.0 / mSum
        var dot = 0.0, crs = 0.0
        for i in 0..<vertexCount {
            let r = restPositions[i] - cRest
            let p = workingPositions[i] - cNow
            dot += workingMasses[i] * (r.x * p.x + r.y * p.y)
            crs += workingMasses[i] * (r.x * p.y - r.y * p.x)
        }
        let len = (dot * dot + crs * crs).squareRoot()
        guard len > 1e-18, len.isFinite else { return (1, 0) }
        return (dot / len, crs / len)
    }

    /// 形变判据专用的目标宽度：目标形状取**关键形态插值**而不是静息形状的等比缩放（2026-09-18 夜）。
    ///
    /// **为什么必须分出这一条**（需求方反馈第 6 条「放气态 bunny 拖不动」的真因，实测支持）：
    /// `goalWidth` 把静息（＝标准关键形态）等比缩放 √(A_goal/A_rest) 当目标。放气态的真实目标形状
    /// 是**未充气关键形态**，它不是标准形态的等比缩小：气球放空会摊平。于是放气态即使完好无损，
    /// 两个主轴上的 `widthRatio` 一个远大于 1、一个远小于 1（bunny 躺在屏幕下沿实测 x 轴宽度项 -1.612、
    /// y 轴 +1.150），`deformationRisk` 读成「被压扁到极限」并返回 1，`deformationBrake` 于是恒为 0，
    /// 而 `PhysicsWorld.applyGrabSpring` 把它整体乘在抓取合力上 —— 合力恒为 0，球拖不动。
    /// 实测七个形状里 bunny、donut、notes 的放气态在贴地场景下刹车就是 0.000，跟随率 0.00。
    ///
    /// 改法：目标形状逐区按 `keyframeSet.position(v, s)` 取（s 由该区的目标面积在面积表里反查，
    /// 与 `updateBendingGoal` 的形状匹配目标同一套算法），再整体缩放到目标面积。
    /// 没有关键形态集（程序化几何、参考试验）时原样退回 `goalWidth`，那些路径逐位不变。
    ///
    /// **只给形变判据用**：退避的 `squeezeFraction` 与 `RetreatStateMachine` 仍走 `goalWidth`，
    /// 免得顺手改掉已验收的退避行为（属另一条轨）。两条口径的差别记在
    /// `data/investigations/deflated-contact-and-grab/README.md`。
    public static var deflatedGoalWidthEnabled = true

    /// 自碰撞接触间距的**目标形状参照**（逐顶点，已按面积对齐系数缩放；没有关键形态集时为 nil）。
    ///
    /// 由 `PhysicsWorld` 每帧在 `buildCandidates` 之前刷新一次（见 `refreshSelfContactGoal`），
    /// `ContactSolver.project` 只读：每个自碰撞候选在这份目标形状上量一次「顶点到同球那条边的距离」，
    /// 用它给屏障的平衡间距封顶。为什么要存下来而不是在求解里现算：
    /// `keyframeGoalPositions()` 要遍历全部区域并逐顶点插值，而一帧里每只球有成百上千个自碰撞候选，
    /// 每个候选现算一次等于把那份 O(顶点数) 的插值乘上候选数。
    var selfContactGoal: [Vector2]? = nil

    /// 刷新 `selfContactGoal`。缩放口径与 `deformationGoalWidth` 完全相同：
    /// 关键形态插值出来的形状按 √(目标面积/插值形状面积) 缩放，把插值残差抹掉。
    /// 距离对平移与旋转不变，所以这里不做对齐，只做缩放（缩放会等比改变距离，必须做）。
    public func refreshSelfContactGoal() {
        guard let goal = keyframeGoalPositions() else {
            if selfContactGoal != nil { selfContactGoal = nil }
            return
        }
        var aGoal = 0.0, aShape = 0.0
        for region in regions {
            aGoal += Swift.max(region.targetArea ?? region.area, selectedShapeMinimum(region))
            aShape += Swift.abs(region.signedBoundaryArea(in: goal))
        }
        let s: Double
        s = hasSelectedDryGasReference ? 1.0 : (aShape > 1e-15 ? (aGoal / aShape).squareRoot() : 1.0)
        if s == 1.0 {
            selfContactGoal = goal
        } else {
            selfContactGoal = goal.map { $0 * s }
        }
    }

    /// 关键形态插值出来的目标形状（逐顶点），没有关键形态集时返回 nil。
    func keyframeGoalPositions() -> [Vector2]? {
        do { if let selected = try selectedComposedGoal() { return selected } }
        catch { abortSelectedGasReference(error); return nil }
        guard let kf = keyframeSet, kf.deflated.count == vertexCount,
              kf.standard.count == vertexCount, kf.max.count == vertexCount else { return nil }
        var goal = restPositions
        var used = false
        // 环形扇区共用整环的形态参数，与`updateBendingGoal`同口径（决策47）
        var tubeSum = 0.0, tubeRest = 0.0
        for (ci, region) in regions.enumerated() where region.volumeModel == .tube {
            guard ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 else { continue }
            let aGoal = Swift.max(region.targetArea ?? region.standardArea, selectedShapeMinimum(region))
            tubeSum += KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: aGoal) * restAreas[ci]
            tubeRest += restAreas[ci]
        }
        for (ci, region) in regions.enumerated() {
            do {
                if let selected = try selectedGoal(ci) {
                    for i in region.vertexIDs { goal[i] = selected.points[i] }
                    used = true
                    continue
                }
            } catch { abortSelectedGasReference(error); return nil }
            guard ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 else { continue }
            let aT = Swift.max(region.targetArea ?? region.standardArea, selectedShapeMinimum(region))
            let sk = region.volumeModel == .tube && tubeRest > 0
                ? tubeSum / tubeRest
                : KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: aT)
            for v in region.vertexIDs where v >= 0 && v < vertexCount { goal[v] = kf.position(v, s: sk) }
            used = true
        }
        return used ? goal : nil
    }

    /// 目标形状（关键形态插值）沿方向n的投影宽度。
    func deformationGoalWidth(along n: Vector2) -> Double {
        guard SoftBalloon.deflatedGoalWidthEnabled, let goal = keyframeGoalPositions() else {
            return goalWidth(along: n)
        }
        // 面积对齐：关键形态本身已经接近目标面积，这一步只是把插值残差抹掉
        var aGoal = 0.0, aShape = 0.0
        for region in regions {
            aGoal += Swift.max(region.targetArea ?? region.area, selectedShapeMinimum(region))
            aShape += Swift.abs(region.signedBoundaryArea(in: goal))
        }
        let s: Double
        s = hasSelectedDryGasReference ? 1.0 : (aShape > 1e-15 ? (aGoal / aShape).squareRoot() : 1.0)
        var d = n
        if SoftBalloon.rotationInvariantWidthEnabled {
            let r = rotationTo(goal)
            d = Vector2(x: r.cos * n.x + r.sin * n.y, y: -r.sin * n.x + r.cos * n.y)
        }
        var lo = Double.infinity, hi = -Double.infinity
        for p in goal {
            let t = p.dot(d) * s
            lo = Swift.min(lo, t); hi = Swift.max(hi, t)
        }
        return (hi - lo).isFinite ? hi - lo : goalWidth(along: n)
    }

    /// 当前形状相对给定参考形状的刚体最佳拟合转角（与`restFrameRotation`同一套 2D Kabsch，参考形状可换）。
    func rotationTo(_ reference: [Vector2]) -> (cos: Double, sin: Double) {
        var mSum = 0.0, cNow = Vector2.zero, cRef = Vector2.zero
        for i in 0..<vertexCount {
            let m = workingMasses[i]
            mSum += m
            cNow += workingPositions[i] * m
            cRef += reference[i] * m
        }
        guard mSum > 1e-12 else { return (1, 0) }
        cNow *= 1.0 / mSum
        cRef *= 1.0 / mSum
        var dot = 0.0, crs = 0.0
        for i in 0..<vertexCount {
            let r = reference[i] - cRef
            let p = workingPositions[i] - cNow
            dot += workingMasses[i] * (r.x * p.x + r.y * p.y)
            crs += workingMasses[i] * (r.x * p.y - r.y * p.x)
        }
        let len = (dot * dot + crs * crs).squareRoot()
        guard len > 1e-18, len.isFinite else { return (1, 0) }
        return (dot / len, crs / len)
    }

    /// 形状匹配目标（参考形状按√(ΣA_target/ΣA_rest)缩放）沿方向n的投影宽度，退避挤压量用。
    ///
    /// 探测方向n先被转回静息坐标系（R⁻¹·n）再投影`restPositions`，于是分子分母量的是**同一块材料方向**，
    /// 语义仍是「这个方向相对同一块材料方向被压掉了多少」，旋转不变性由构造保证（决策180）。
    /// 这条口径故意放在`goalWidth`自己身上，而不是放在某个调用者身上：交互侧（`widthRatio`、
    /// `squeezeFraction`、`deformationRisk`）与退避侧（`RetreatStateMachine.observe`直接调本函数）
    /// 因此必然共用同一条口径，不会再出现一边改了一边没改。
    func goalWidth(along n: Vector2) -> Double {
        var aGoal = 0.0
        var aRest = 0.0
        for (ci, region) in regions.enumerated() {
            aGoal += max(region.targetArea ?? region.area, selectedShapeMinimum(region))
            aRest += restAreas[ci]
        }
        let s = aRest > 0 ? (aGoal / aRest).squareRoot() : 1.0
        var d = n
        if SoftBalloon.rotationInvariantWidthEnabled {
            let r = restFrameRotation()
            // R⁻¹·n：按-θ转，R把静息转到当前，所以要反着转回去
            d = Vector2(x: r.cos * n.x + r.sin * n.y, y: -r.sin * n.x + r.cos * n.y)
        }
        var lo = Double.infinity, hi = -Double.infinity
        for p in restPositions {
            let t = p.dot(d) * s
            lo = min(lo, t); hi = max(hi, t)
        }
        return hi - lo
    }

    /// 张力（含柔软程度缩放）。
    @inline(__always)
    func tension(_ lambda: Double, options: SolverOptions) -> Double {
        law.tension(lambda) * options.tensionScale
    }

    /// 绕质量中心的角动量（由子步内的隐含速度(x - x_prev)/dt算，用于逐阶段核对角动量收支）。
    /// 振动阻尼用的慢分量（决策118），只存形变速度，不含刚体运动。
    private var smoothedDeformation: [Vector2] = []

    /// 翻转区的兜底（决策123）：多边形面积变负就没有任何约束能把它拉回来——面积约束只认面积大小、
    /// 接触只在薄带里起作用、渐进阻力只能减小外力却救不了已经翻过去的区。实测边界挤压兔耳时
    /// bunny的耳根t1面积比到-29.9、气嘴区在所有形状上都翻转（λ算出nan，需求方看到的「负宽度」）。
    /// 这里按该区**自身静息形状的刚体最佳拟合**把它逐步掰回来：只解翻转，形状与面积随后由既有约束接管。
    /// 修正当作搬运（同步移动子步起点），不注入速度。
    func unfoldInvertedRegions(rate: Double, floor: Double) {
        guard provenancePoseMutationAllowed() else { return }
        guard rate > 0 else { return }
        var unfolded = false
        // 顺序与 `clampEdgeStretch` 里一致：先横向封顶，再让 λ 那道夹子收尾，
        // 否则封顶把邻边拉过兜底线之后没人再管（实测全球最大边会从 8.71 涨到 10.19）。
        defer { if unfolded { clampNeckWidth(); clampNeckStretch() } }
        for r in regions where r.deflatedArea > 1e-12 {
            let ids = r.vertexIDs
            if ids.count < 3 { continue }
            let area = r.signedBoundaryArea(in: workingPositions)
            // 气嘴区被压在边界上时不走这条兜底（第三十批第3条）。
            //
            // 实测（`neck_contact_main --corner`，round 气嘴朝左顶在左墙上，15 s）：气嘴被压扁之后
            // 面积掉到 `deflatedArea × 0.03` 的门限以下，这条兜底每帧按刚体拟合把它拉回参考形状、
            // 等于把它从墙里顶出来，接触再把它压回去，**7 帧一个周期的极限环**：
            // 气嘴尖相对球心峰峰值 142.6 mm、颈轴角扫过 358.7°、整球转角峰峰值 59.9°、球心速度 RMS 16.3 mm/s。
            // 把 `PhysicsWorld.unfoldRate` 设成 0 整条消失（峰峰值 0.0000、动能 17.9→1.04 µJ），
            // 是逐位可分离的一项。决策123 这条兜底本来就是给「面积变负、约束救不回来」用的，
            // 压扁但没翻转的气嘴不在其列，所以这里对气嘴区把门限收到「真的翻转」。
            var threshold = r.deflatedArea * floor
            if SoftBalloon.unfoldSkipsFlatNozzle, let nz = nozzle, nz.regionIndex >= 0,
               nz.regionIndex < regions.count, regions[nz.regionIndex] === r {
                threshold = 0
            }
            if area > threshold { continue }
            var cNow = Vector2.zero, cRest = Vector2.zero
            for i in ids { cNow += workingPositions[i]; cRest += restPositions[i] }
            let inv = 1.0 / Double(ids.count)
            cNow *= inv
            cRest *= inv
            var sxx = 0.0, sxy = 0.0
            for i in ids {
                let q = restPositions[i] - cRest
                let p = workingPositions[i] - cNow
                sxx += p.x * q.x + p.y * q.y
                sxy += p.y * q.x - p.x * q.y
            }
            let len = (sxx * sxx + sxy * sxy).squareRoot()
            let cs = len > 1e-12 ? sxx / len : 1.0
            let sn = len > 1e-12 ? sxy / len : 0.0
            var skipContacted = SoftBalloon.unfoldSkipsContactedVertices && penetrationNow.count == vertexCount
            // `unfoldContactSkipMainAreaFloor`（默认 0＝关）：腔被压到这条线以下时整条跳过失效。
            if skipContacted, SoftBalloon.unfoldContactSkipMainAreaFloor > 0 {
                var aMain = 0.0, aStd = 0.0
                for m in regions where !m.isThroat {
                    aMain += m.signedBoundaryArea(in: workingPositions)
                    aStd += m.standardArea
                }
                if aStd > 1e-12, aMain / aStd < SoftBalloon.unfoldContactSkipMainAreaFloor { skipContacted = false }
            }
            // 决策222：跳过只认**墙**的接触，被窗口压着的顶点照样兜底。
            let wallsOnly = SoftBalloon.unfoldContactSkipWallsOnly && windowPenetrationNow.count == vertexCount
            for i in ids {
                // 正被障碍物压着的顶点不参加翻转兜底（第三十批第3条）：这条兜底按刚体拟合把区域拉回参考形状，
                // 对贴在墙上的气嘴就是「把它从墙里顶出来」，接触下一步再把它压回去，形成极限环。
                // 只搬没被压着的顶点，兜底仍然能把真的翻转拉正，却不会与接触对着推。
                if skipContacted, penetrationNow[i] > 0, !(wallsOnly && windowPenetrationNow[i] > 0) { continue }
                let q = restPositions[i] - cRest
                let goal = cNow + Vector2(x: cs * q.x - sn * q.y, y: sn * q.x + cs * q.y)
                let d = (goal - workingPositions[i]) * rate
                workingPositions[i] += d
                workingPreviousPositions[i] += d
            }
            unfolded = true
        }
    }

    /// 速度场的刚体分量：质心、质心速度、角速度。
    func rigidVelocity() -> (com: Vector2, vc: Vector2, omega: Double) {
        var mSum = 0.0, com = Vector2.zero, p = Vector2.zero
        for i in 0..<vertexCount { mSum += workingMasses[i]; com += workingPositions[i] * workingMasses[i]; p += workingVelocities[i] * workingMasses[i] }
        guard mSum > 1e-12 else { return (.zero, .zero, 0) }
        com *= 1.0 / mSum
        let vc = p * (1.0 / mSum)
        var l = 0.0, inertia = 0.0
        for i in 0..<vertexCount {
            let r = workingPositions[i] - com
            let v = workingVelocities[i] - vc
            l += workingMasses[i] * (r.x * v.y - r.y * v.x)
            inertia += workingMasses[i] * (r.x * r.x + r.y * r.y)
        }
        return (com, vc, inertia > 1e-12 ? l / inertia : 0)
    }

    /// 轮廓环（由`nextVertex`走出来），首次用到时算一次。
    private var cachedLoops: [[Int]]?
    private var contourLoops: [[Int]] {
        if let c = cachedLoops { return c }
        var seen = [Bool](repeating: false, count: vertexCount)
        var loops: [[Int]] = []
        for start in 0..<vertexCount where !seen[start] {
            var loop: [Int] = []
            var i = start
            while !seen[i] {
                seen[i] = true
                loop.append(i)
                i = nextVertex[i]
                if loop.count > vertexCount { break }
            }
            if loop.count >= 3 { loops.append(loop) }
        }
        cachedLoops = loops
        return loops
    }

    /// 抑制轮廓的「传送带」模态（决策142）。
    ///
    /// 沿闭合环**均匀切向滑动**同时保持所有边长与各腔面积不变——它整个落在边长约束与面积约束的
    /// **零空间**里，唯一能把材料点拴住的是形状匹配，而柔软程度越高它越弱。于是柔软度75时堆叠抖动
    /// 明显加重（0.20到0.40 m/s，需求方2026-09-16），窗口挤压时也会出现「形状不变、网格在流动」的
    /// 局部热点（速度单调涨到3.76 m/s、方向从不翻转、λ全程健康，见决策129）。
    /// 这里按环算质量加权的平均切向速度，再从每个顶点沿其切向扣掉一部分：
    /// 只拿掉整体环流，正常的局部形变（切向速度沿环有正有负、均值接近0）几乎不受影响。
    func dampContourCirculation(_ gamma: Double) {
        let g = Swift.min(Swift.max(gamma, 0.0), 1.0)
        guard g > 0 else { return }
        // 逐顶点的切向滑移（决策142修正）：按环取平均看不见**局部**的快速切向流动
        // （窗口挤压的热点实测环上均值接近0，均值判据完全无感）。这里改量「该顶点相对其两侧邻居
        // 的切向滑移速率」——材料点本该跟着邻居走，滑移就是它在沿轮廓往前蹿。
        // 修正按动量守恒摊回两侧邻居，不凭空改变整体运动。
        for loop in contourLoops {
            let n = loop.count
            var delta = [Vector2](repeating: .zero, count: n)
            for k in 0..<n {
                let i = loop[k], p = loop[(k + n - 1) % n], q = loop[(k + 1) % n]
                let t = (workingPositions[q] - workingPositions[p]).normalized(or: .zero)
                if t.lengthSquared < 0.5 { continue }
                let vn = (workingVelocities[p] + workingVelocities[q]) * 0.5
                let slip = (workingVelocities[i] - vn).dot(t)
                if abs(slip) < 1e-9 { continue }
                let corr = t * (slip * g)
                // 顶点扣掉，邻居各补一半（同一质量口径下动量守恒）
                let mi = workingMasses[i], mp = workingMasses[p], mq = workingMasses[q]
                delta[k] -= corr
                let share = mi * 0.5
                delta[(k + n - 1) % n] += corr * (share / Swift.max(mp, 1e-12))
                delta[(k + 1) % n] += corr * (share / Swift.max(mq, 1e-12))
            }
            for k in 0..<n { workingVelocities[loop[k]] += delta[k] }
        }
    }

    /// 按`factor`衰减速度场的**刚体**分量（平移与转动），形变速度原样保留。
    /// 用在「被两侧接触夹住」的气球上：夹住时两侧接触轮流推整只球，表现为刚体来回跳，
    /// 而决策118的振动阻尼按设计把刚体分量排除在外，压不住它（需求方2026-09-16「只有整体抖动」）。
    /// 只在夹住时生效，自由飞行的抛掷不受影响——否则会把空气阻力的减速也一起抵消（见决策120的教训）。
    func dampRigidVelocity(factor: Double) {
        let f = Swift.min(Swift.max(factor, 0.0), 1.0)
        if f >= 1.0 { return }
        let (com, vc, omega) = rigidVelocity()
        let dvc = vc * (f - 1.0)
        let dOmega = omega * (f - 1.0)
        for i in 0..<vertexCount {
            let r = workingPositions[i] - com
            workingVelocities[i] += dvc + Vector2(x: -dOmega * r.y, y: dOmega * r.x)
        }
    }

    /// 只阻尼形变的高频分量：先扣掉刚体平移与转动，剩下的低通出慢分量、把高频残差按γ扣掉，再把刚体分量原样加回。
    /// **刚体分量必须排除**：直接对总速度做同样的事，滤波的滞后会把空气阻力刚减掉的速度又加回去，
    /// 抛掷后8 s还剩323 mm/s（本机实测，正常应衰减到0.7 mm/s）。
    private func dampVibration(dt: Double, gamma: Double, tau: Double) {
        let (com, vc, omega) = rigidVelocity()
        if smoothedDeformation.count != vertexCount {
            smoothedDeformation = [Vector2](repeating: .zero, count: vertexCount)
            for i in 0..<vertexCount {
                let r = workingPositions[i] - com
                smoothedDeformation[i] = workingVelocities[i] - vc - Vector2(x: -omega * r.y, y: omega * r.x)
            }
            return
        }
        let k = 1.0 - Foundation.exp(-dt / tau)
        let g = Swift.min(Swift.max(gamma, 0.0), 1.0)
        for i in 0..<vertexCount {
            let r = workingPositions[i] - com
            let rigid = vc + Vector2(x: -omega * r.y, y: omega * r.x)
            var def = workingVelocities[i] - rigid
            smoothedDeformation[i] += (def - smoothedDeformation[i]) * k
            def -= (def - smoothedDeformation[i]) * g
            workingVelocities[i] = rigid + def
        }
    }

    /// Selected dynamics only. The numerical velocity filter publishes its two
    /// outputs together; positions, history and the physical epoch are untouched.
    func authorizeSelectedEmptyFreeContext(_ context: SelectedEmptyFreeContext) throws {
        try provenanceCheckLifecycleControl()
        try provenanceCheckThread()
        guard selectedEmptyExperimentPolicy.instantaneousEmpty,
              provenancePhase == .open, !provenanceStandaloneMode,
              context.body == ObjectIdentifier(self), context.incarnation == provenanceIncarnation,
              context.frame == provenanceFrameID, context.generation == provenanceCommittedGeneration,
              context.generation < UInt64.max, provenanceRevision < UInt64.max, provenanceBudget != nil else {
            throw provenanceFail("selected_empty_context_binding")
        }
        try provenanceValidateRoot(selfCCDStartPositions)
        selectedEmptyFreeContext = (context, provenanceRevision)
    }
    private func selectedInstantaneousEmptyApplicable() throws -> Bool {
        guard selectedEmptyExperimentPolicy.instantaneousEmpty,
              let (context, revision) = selectedEmptyFreeContext else { return false }
        try provenanceCheckThread()
        guard provenancePhase == .ready, provenanceFailureReason == nil,
              revision < UInt64.max, provenanceRevision == revision + 1, context.frame == provenanceFrameID,
              context.body == ObjectIdentifier(self), context.incarnation == provenanceIncarnation,
              provenanceCommittedGeneration == context.generation + 1,
              provenanceOwner?.committed?.poseBits == provenanceBits(workingPositions) else {
            throw provenanceFail("selected_empty_context_stale")
        }
        let allowed = provenanceObserve { context.revalidate(selfCCDStartPositions, workingPositions) }
        if let failure = provenanceFailureReason { throw provenanceFail(failure) }
        return allowed
    }
    private func dampSelectedVibration(dt: Double, options: SolverOptions) throws {
        try validateSelectedReferenceGoals()
        guard let installed = dryReferenceInstallation,
              regions.indices.contains(installed.bodyIndex) else {
            throw SelectedDryReferenceFailure.wrongReference
        }
        let body = regions[installed.bodyIndex]
        guard let prepared = body.selectedDryTarget,
              prepared.area.isFinite, body.moles.isFinite, body.moles >= 0 else {
            throw SelectedDryReferenceFailure.missingGeometry
        }
        var protectedAreaCycles: [[[Int]]] = []
        // Exactly the selected empty-area lower constraint's current applicability.
        // This supplies a filter direction constraint, never an area/material floor.
        let implicitAreaEffective = options.membraneSolver == .implicitArea
            && options.membraneBendingScale > 0 && options.tensionScale > 0
            && options.maxBendingCorrection > 0 && dt > 0
        let areaCorrectionEffective = implicitAreaEffective || options.maxAreaCorrection > 0
        if options.areaConstraintEnabled, areaCorrectionEffective,
           body.moles == 0, body.frozenArea == nil,
           prepared.area <= selectedShapeMinimum(body) * (1.0 + 1e-5) {
            let ids = body.vertexIDs
            let areaNow = body.signedBoundaryArea(in: workingPositions)
            guard areaNow.isFinite, ids.count >= 3 else {
                throw SelectedDryReferenceFailure.missingGeometry
            }
            if areaNow <= prepared.area {
                var wsum = 0.0
                if body.boundaryDomain != nil {
                    let gradient=body.boundaryAreaGradient(in:workingPositions)
                    for i in ids { wsum += gradient[i].lengthSquared / workingMasses[i] }
                } else {
                for k in ids.indices {
                    let previous = workingPositions[ids[(k + ids.count - 1) % ids.count]]
                    let next = workingPositions[ids[(k + 1) % ids.count]]
                    let g = Vector2(x: 0.5 * (next.y - previous.y),
                                    y: -0.5 * (next.x - previous.x))
                    wsum += g.lengthSquared / workingMasses[ids[k]]
                }
                }
                guard wsum.isFinite else { throw SelectedDryReferenceFailure.missingGeometry }
                if wsum >= 1e-18 { protectedAreaCycles = [body.boundaryDomain?.cycles ?? [ids]] }
            }
        }
        var instantaneous = false
        if body.moles == 0, body.frozenArea == nil, prepared.area == selectedShapeMinimum(body) {
            instantaneous = try selectedInstantaneousEmptyApplicable()
        }
        let result = try SelectedPassiveVibrationFilter.step(positions: workingPositions,
            velocitiesAfterRetention: workingVelocities, masses: workingMasses,
            memory: smoothedDeformation,
            dt: dt, gamma: options.vibrationDamping, tau: options.vibrationDampingTau,
            protectedAreaCycles: protectedAreaCycles, instantaneous: instantaneous)
        workingVelocities = result.velocities
        smoothedDeformation = result.memory
        if instantaneous { selectedInstantaneousEmptyFilterCalls += 1 }
        selectedPassiveFilterCalls += 1
        selectedPassiveFilterLastReceipt = result.receipt
        if result.receipt.reason == "certified_filter" { selectedPassiveFilterCertified += 1 }
        else { selectedPassiveFilterIdentity += 1 }
    }

    func angularMomentum(dt: Double) -> Double {
        var mSum = 0.0, com = Vector2.zero
        for i in 0..<vertexCount { mSum += workingMasses[i]; com += workingPositions[i] * workingMasses[i] }
        guard mSum > 1e-12, dt > 0 else { return 0 }
        com *= 1.0 / mSum
        var p = Vector2.zero
        for i in 0..<vertexCount { p += (workingPositions[i] - workingPreviousPositions[i]) * (workingMasses[i] / dt) }
        let vc = p * (1.0 / mSum)
        var L = 0.0
        for i in 0..<vertexCount {
            let r = workingPositions[i] - com
            let v = (workingPositions[i] - workingPreviousPositions[i]) * (1.0 / dt) - vc
            L += workingMasses[i] * (r.x * v.y - r.y * v.x)
        }
        return L
    }

    // MARK: - 状态设置

    /// Finish ordinary construction targets from the actual inventory/pose
    /// before the first substep. This never changes material rest calibration.
    func initializeReferenceBirthTargets(env:GasEnvironment,options:SolverOptions) throws {
        guard runtimeBackend == .reference, provenancePoseMutationAllowed(), provenancePhase == .building else { return }
        if hasSelectedDryGasReference { return }
        updateRegionGeometry()
        let empty=regions.filter{!$0.isThroat}.allSatisfy{$0.moles <= 0 && $0.liquidVolume <= 0}
        for region in regions {
            if empty, keyframeSet != nil {
                // Empty assets were explicitly placed in authored D just above.
                region.targetArea=region.area
            } else if let target=region.targetArea, target.isFinite, target > 0 {
                continue
            } else if region.isThroat {
                region.targetArea=region.area(atPressure:region.imposedPressure,law:law,tensionScale:options.tensionScale)
            } else {
                region.targetArea=region.equilibriumArea(perimeterNow:region.perimeter,areaNow:region.area,
                    env:env,law:law,tensionScale:options.tensionScale)
            }
        }
        invalidateLocalMaterialTargets()
        bendingGoal=[];bendingLineForce=[];bendingLineStretch=[];bendingScale=[];bendingDelta=[]
        bendingRegionForce=[];bendingRegionStretch=[];bendingRegionScale=[];restArcPrefix=[];loopRestLength=[]
        prepareBending(options:options)
        if let reason=provenanceFailureReason { throw ContactLifecycleFailure(reason:reason) }
    }

    public func setPositions(_ newPositions: [Vector2], resetVelocity: Bool) {
        guard provenancePoseMutationAllowed(), provenancePhase == .building else {
            _ = provenanceFail("contact_provenance_reset_requires_build_owner"); return
        }
        workingPositions = newPositions
        restartSelfCCDReference()
        if resetVelocity {
            workingVelocities = Array(repeating: .zero, count: vertexCount)
            workingPreviousPositions = workingPositions
        }
        updateRegionGeometry()
    }

    /// 直接设置顶点位置与速度（世界与测试用；平移、抓取等）。
    public func setVertex(_ i: Int, position: Vector2? = nil, velocity: Vector2? = nil) {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        do { try provenanceCheckThread() } catch { return }
        if position != nil && !provenancePoseMutationAllowed() { return }
        if let p = position { workingPositions[i] = p }
        if let v = velocity { workingVelocities[i] = v }
    }

    /// Restore the accepted origin within the existing World-owned frame.
    /// This is position-only; working history and velocity remain owned by the
    /// prepared endpoint. One assignment invalidates the same working-pose
    /// receipts and advances the pose revision once for the whole replacement.
    func restoreSharedContactOrigin(_ origin:[Vector2]) {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        do { try provenanceCheckThread() } catch { return }
        guard provenancePoseMutationAllowed() else { return }
        guard origin.count == vertexCount else {
            _ = provenanceFail("contact_provenance_origin_count_mismatch"); return
        }
        if origin.isEmpty { return }
        workingPositions = origin
    }

    /// 给全部顶点设同一速度（出生、测试用）。
    public func setUniformVelocity(_ v: Vector2) {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        do { try provenanceCheckThread() } catch { return }
        workingVelocities = Array(repeating: v, count: vertexCount)
    }

    /// 整体绕质心均匀缩放，使总面积等于各区域自由面积之和（生成与气量一致的初始状态）。
    public func rescaleToGas(env: GasEnvironment, options: SolverOptions) {
        guard provenancePoseMutationAllowed(), provenancePhase == .building else {
            _ = provenanceFail("contact_provenance_reset_requires_build_owner"); return
        }
        updateRegionGeometry()
        let aNow = regions.reduce(0.0) { $0 + $1.area }
        let aTarget = regions.reduce(0.0) { $0 + max($1.freeArea(env: env), $1.deflatedArea) }
        let s = (aTarget / aNow).squareRoot()
        let c = workingCentroid
        for i in 0..<vertexCount { workingPositions[i] = c + (workingPositions[i] - c) * s }
        restartSelfCCDReference()
        workingVelocities = Array(repeating: .zero, count: vertexCount)
        updateRegionGeometry()
        updateVirialPressure(options: options)
    }

    /// Final rigid placement of an unpublished ordinary birth after its
    /// real prewarm. Material references and inventory remain unchanged.
    func placeUnpublishedReferenceBirth(by delta: Vector2) throws {
        guard runtimeBackend == .reference, delta.x.isFinite, delta.y.isFinite else {
            throw ContactLifecycleFailure(reason: "invalid_unpublished_reference_placement")
        }
        try beginExplicitRebuild(reason: "world_birth_actual_bounds_placement")
        for i in 0..<vertexCount {
            workingPositions[i] += delta
            workingPreviousPositions[i] += delta
        }
        restartSelfCCDReference()
        updateRegionGeometry()
        try sealColdProvenance(reason: "world_birth_actual_bounds_placement")
    }

    public func translate(by delta: Vector2) {
        guard provenancePoseMutationAllowed() else { return }
        for i in 0..<vertexCount { workingPositions[i] += delta }
        updateRegionGeometry()
    }

    /// 整体绕质心旋转（速度一并转）。产品里没有对应命令；探针用它做「把气球翻过来」这种情形。
    public func rotate(by radians: Double) {
        guard provenancePoseMutationAllowed() else { return }
        if radians == 0 { return }
        let c = workingCentroid
        let ca = cos(radians), sa = sin(radians)
        for i in 0..<vertexCount {
            let r = workingPositions[i] - c
            workingPositions[i] = c + Vector2(x: r.x * ca - r.y * sa, y: r.x * sa + r.y * ca)
            let v = workingVelocities[i]
            workingVelocities[i] = Vector2(x: v.x * ca - v.y * sa, y: v.x * sa + v.y * ca)
        }
        updateRegionGeometry()
    }

    // MARK: - 子步

    /// 一个XPBD子步（单气球便捷封装）。`walls`为半平面接触；窗口等其他接触由调用方在`contactProjection`回调中投影。
    public func substep(dt: Double, env: GasEnvironment, options: SolverOptions, walls: [HalfPlaneWall] = [],
                        hardContactValidator: (([Vector2], [Int]) -> String?)? = nil,
                        contactProjection: ((SoftBalloon, Double) -> Void)? = nil) throws {
        try beginSubstep(dt: dt, env: env, options: options)
        defer {
            if provenancePhase == .open { abortOpenSubstep(cause:provenanceFailureReason ?? "incomplete_standalone_substep") }
        }
        for wall in walls {
            projectWall(wall, dt: dt)
            if let reason = provenanceFailureReason { abortOpenSubstep(cause:reason); throw provenanceFail(reason) }
        }
        provenanceProject { contactProjection?(self, dt) }
        if let reason = provenanceFailureReason { abortOpenSubstep(cause:reason); throw ContactLifecycleFailure(reason:reason) }
        projectInternalConstraints(dt: dt, env: env, options: options)
        if let reason = provenanceFailureReason { abortOpenSubstep(cause:reason); throw provenanceFail(reason) }
        // 附着约束位：打结（有气嘴且打结时；参考试验几何无气嘴，不受影响）
        projectKnot(dt: dt)
        if let reason = provenanceFailureReason { abortOpenSubstep(cause:reason); throw provenanceFail(reason) }
        // An opaque contactProjection cannot be certified from walls alone.
        var validator = hardContactValidator
        if validator == nil, contactProjection == nil {
            validator = { q, moved in
                for i in moved {
                    for wall in walls {
                        let distance = q[i].dot(wall.normal) - wall.offset
                        if !distance.isFinite { return "nonfinite_world_hard_wall_distance" }
                        if distance < 0 { return "world_hard_wall_penetration" }
                    }
                }
                return nil
            }
        }
        let features: HardContactFeatureQuery? = contactProjection == nil ? { q, moved in
            var found: [(vertex: Int, normal: Vector2, offset: Double)] = []
            for i in moved {
                for wall in walls {
                    let distance = q[i].dot(wall.normal) - wall.offset
                    if !distance.isFinite { return ([], "nonfinite_world_hard_wall_distance") }
                    if distance < 0 { found.append((i, wall.normal, wall.offset)) }
                }
            }
            return (found, nil)
        } : nil
        try endSubstep(dt: dt, options: options, hardContactValidator: validator,
                   hardContactFeatureQuery: features)
    }

    /// 新几何历元：只在子步开始或整体状态替换／复位时调用。
    /// 清掉旧候选，避免 resetShapeToGoal、setPositions 或 rescaleToGas 之后夹回旧形状。
    /// shiftPrevious、teleport、逐顶点投影与刚体搬运都不调用它。
    private func restartSelfCCDReference() {
        selfCCDStartPositions = workingPositions
        selfCCDWatch.removeAll(keepingCapacity: true)
        hardContactPlanes.removeAll(keepingCapacity: true)
        invalidHardContactFeature = false
    }

    /// 子步第一段：质量更新、外力（重力、浮力、静压、累加外力）、隐式阻力、位置积分。
    /// Fixed iterative membrane gain for authenticated selected-dry Notes owners.
    /// A value copy preserves global options and every other owner's coefficient.
    func effectiveNotesMembraneOptions(_ options: SolverOptions) -> SolverOptions {
        guard options.membraneSolver == .iterative, !Self.membraneSkipNotesRelax,
              hasSelectedDryGasReference,
              let material = ordinaryMaterialArchive,
              let installedRecipe = localNeckMaterialIdentity,
              material.family == "notes",
              material.resourceSHA256 == "84bbf6696a93f645a4f11b499f70c4799494920f27f799fbcb4d7dd1c331781d",
              material.recipeIdentity == installedRecipe else { return options }
        var effective = options
        effective.membraneRelax = 0.2
        return effective
    }

    public func beginSubstep(dt: Double, env: GasEnvironment, options: SolverOptions) throws {
        try beginSubstep(dt:dt,env:env,options:options,preparedWetField:nil)
    }
    func beginSubstep(dt: Double, env: GasEnvironment, options: SolverOptions,
                      preparedWetField: PreparedWetPhysicalField?) throws {
        authoredMouthMaterialModeApplied=false

        selectedDryEnvironment = env
        try checkLocalMaterialFailure()
        try prepareSelectedBodyTarget(env: env, options: options)
        try provenanceBeginEpoch()
        updateMasses(env: env, options: options)
        if let hook = SoftBalloon.diagnosticAnyStageHook { hook("0外力", self) }
        // 候选乙的系数每子步归1：`applyGrabSpring`在本方法**之前**执行，所以外力读到的
        // 永远是上一子步自碰撞求解写下的那份预测，归零点放这里既不跨帧留陈值也不会自己吃掉自己。
        selfPenetrationFade = 1.0
        selfPenetrationFadeDirection = .zero
        restartSelfCCDReference()
        workingPreviousPositions = workingPositions
        recordAuthoredDBirthStage("0种子")
        sharedFinalEndpointPrepared=false
        let predictionInherited=regionBendingStageEnabled ? workingVelocities:[]
        if regionBendingStageEnabled {
            referencePredictionAccounting=["inherited":referenceFieldSummary(workingVelocities),
                "externalInputForceMaxN":workingExternalForces.map{$0.length}.max() ?? 0,
                "gravity":[env.gravity.x,env.gravity.y],"gravityEnabled":options.gravityEnabled,"buoyancyEnabled":options.buoyancyEnabled]
            regionBendingStageFacts=[];noteReferenceBendingStage("0.before-prediction")
        }
        emitTerminalReplay("substep_context", ["terminalCall": terminalConstraintCalls + 1,
            "dt": SoftBalloon.replayBits(dt), "epochPositions": SoftBalloon.replayPoints(workingPositions),
            "epochHistory": SoftBalloon.replayPoints(workingPreviousPositions), "epochVelocities": SoftBalloon.replayPoints(workingVelocities)])
        if let reason = provenanceFailureReason { abortOpenSubstep(cause:reason); throw provenanceFail(reason) }
        if let wet=regions.compactMap({$0.selectedWetCavity}).first {
            // Existing gravity pass already adds latex and gas weight. Water is
            // included only by this shared-domain gradient, never again per region.
            // No water, no water load: with an empty water stock the gradient is
            // identically zero, so the cavity is not evaluated (as lipDischarge:
            // no liquid, no head). An emptied body keeps the dry invariant alone.
            if options.gravityEnabled && wet.stock.volume.value > 0 {
                let evaluation=try wet.evaluate(points:workingPositions,env:env,preparedField:preparedWetField)
                for i in workingExternalForces.indices {
                    workingExternalForces[i] -= Vector2(x:evaluation.waterGradient[i].x,y:evaluation.waterGradient[i].y)
                }
            }
        } else if options.gravityEnabled { accumulateHydrostaticForces(env:env) }
        let loadByShare = gasLoadByShare && gasWeightMassPerVertex.count == vertexCount
        let shareLatex = loadByShare ? gravityLatexPerVertex : []
        for i in 0..<vertexCount {
            let m = workingMasses[i]
            var f = workingExternalForces[i]
            let ri = regionOfVertex[i]
            if loadByShare {
                // Gas weight and buoyancy where the gas is: the same shares as its mass.
                if options.gravityEnabled { f += env.gravity * (shareLatex[i] + gasWeightMassPerVertex[i]) }
                if options.buoyancyEnabled { f -= env.gravity * (env.density * buoyancyVolumePerVertex[i]) }
            } else {
                if options.gravityEnabled {
                    var mGrav = latexMassPerVertex[i]
                    if ri >= 0 {
                        let region = regions[ri]
                        mGrav += region.gasMass / Double(region.vertexIDs.count)
                    }
                    f += env.gravity * mGrav
                }
                if options.buoyancyEnabled && ri >= 0 {
                    let region = regions[ri]
                    f -= env.gravity * (env.density * region.volume() / Double(region.vertexIDs.count))
                }
            }
            workingVelocities[i] += f * (dt / m)
            workingExternalForces[i] = .zero
        }
        let predictionAfterForces=regionBendingStageEnabled ? workingVelocities:[]
        if regionBendingStageEnabled {
            referencePredictionAccounting["forceKick"]=referenceFieldSummary(zip(workingVelocities,predictionInherited).map{$0.0-$0.1})
        }
        if options.dragEnabled { applyDragImplicit(dt: dt, env: env, options: options) }
        if regionBendingStageEnabled {
            referencePredictionAccounting["airDragDelta"]=referenceFieldSummary(zip(workingVelocities,predictionAfterForces).map{$0.0-$0.1})
            referencePredictionAccounting["integratedVelocity"]=referenceFieldSummary(workingVelocities)
        }
        if referenceNetVelocityBlendEnabled {referencePredictedVelocities=workingVelocities;referenceShapeSubstepDT=dt}
        for i in 0..<vertexCount { workingPositions[i] += workingVelocities[i] * dt }
        updateRegionGeometry()
        if let hook = SoftBalloon.diagnosticAnyStageHook { hook("0.5预测", self) }
        // 膜跨度与弯曲（决策79、80）：放在接触之前，让接触与腔面积仍是最后的硬约束。
        // 放在接触之后时，膜会把接触的修正顶回去：0.20 m宽的窗口缝里气球停在0.259 m宽，窗口直接插进球皮3 cm
        // （设计允许的残余穿透只有约8 mm，靠渲染阶段外投影掩盖）。
        noteReferenceBendingStage("0.5.before-membrane")
        var membraneOptions = effectiveNotesMembraneOptions(options)
        if referenceNetVelocityBlendEnabled {membraneOptions.membraneSolver = .implicit}
        if regionBendingStageEnabled {referencePredictionAccounting["membraneSolverChosen"]=String(describing:membraneOptions.membraneSolver)}
        // Numerical reference consumes the actual early contact and shape field
        // in the same single internal-tail solve already used by owned bodies.
        // Do not smooth a prediction that the following contact then replaces.
        // Legacy membrane placement remains unchanged.
        if !referenceNetVelocityBlendEnabled {
            materialPassUsesPreparedSelectedTargets = hasSelectedDryGasReference
            switch membraneOptions.membraneSolver {
            case .iterative: projectMembraneBending(dt: dt, options: membraneOptions)
            case .implicit, .implicitArea: projectMembraneImplicit(dt: dt, options: membraneOptions)
            }
            materialPassUsesPreparedSelectedTargets = false
        }
        provenanceStageHook(referenceNetVelocityBlendEnabled ? "1预测（膜在internal尾）":"1预测+膜")
        if let reason = provenanceFailureReason { abortOpenSubstep(cause:reason); throw ContactLifecycleFailure(reason:reason) }
    }

    /// 子步第二段（接触之后）：腔面积 → 逐边均匀化与上限 → 分簇形状匹配 → 逐边拉伸兜底。
    /// 膜跨度与弯曲（决策79）在`beginSubstep`末尾、接触之前投影，保持既有的优先级：面积 > 接触 > 膜。
    public func projectInternalConstraints(dt: Double, env: GasEnvironment, options: SolverOptions) {
        projectInternalConstraints(dt:dt, env:env, options:options, presetEmpty:false)
    }
    // Per-call mode derived from the existing GasRamp before this substep.
    // No body layout/state, extra persistence, or independent stock owner.
    func projectInternalConstraints(dt:Double, env:GasEnvironment, options:SolverOptions, presetEmpty:Bool) {
        guard provenancePoseMutationAllowed() else { return }
        provenanceStageHook("2接触后")
        guard provenanceFailureReason == nil else { return }
        materialPassUsesPreparedSelectedTargets = hasSelectedDryGasReference
        defer { materialPassUsesPreparedSelectedTargets = false }
        if presetEmpty {
            // User preset transition: same inventory-resolved authored contour,
            // one fitted pose and existing contacts, not a micro-folding solve.
            do {
                try r141PrepareMaterialBodyTarget(env:env, options:options)
            }
            catch { abortSelectedGasReference(error); return }
        } else { projectGasArea(dt: dt, env: env, options: options) }
        provenanceStageHook("3面积后")
        guard provenanceFailureReason == nil else { return }
        // Demand is fixed for this one edges/shape/implicit pass. A missing
        // target still depends on live region.area, so retains both preparations.
        bendingTargetReusePassActive = regions.allSatisfy({ $0.targetArea != nil })
        bendingTargetsPreparedInPass = false
        defer {
            bendingTargetReusePassActive = false
            bendingTargetsPreparedInPass = false
        }
        if usesUnifiedMaterialResponse(options:options,presetEmpty:presetEmpty) {
            projectUnifiedMaterialResponse(dt:dt,env:env,options:effectiveNotesMembraneOptions(options))
            guard provenanceFailureReason == nil else {return}
            provenanceStageHook("4统一材料后")
            clampEdgeStretch(options.maxEdgeStretch)
            if SoftBalloon.foldRigidFallbackEnabled {foldRigidFallbackTick(env:env,options:options)}
            recordOwnedLocalPointStage("internal.before-implicit")
            provenanceStageHook("6兜底后")
            return
        }
        if !presetEmpty { projectEdges(dt: dt, options: options) }
        provenanceStageHook("4边后")
        guard provenanceFailureReason == nil else { return }
        if presetEmpty || options.shapeMatchingBeta > 0 {
            let beforeShape=workingPositions
            projectShapeMatching(beta: presetEmpty ? 1:options.shapeMatchingBeta, env: env, options: options)
            guard provenanceFailureReason == nil else {return}
            if numericalConstraintResponseEnabled {
                var supportShift=Array(repeating:Vector2.zero,count:vertexCount)
                if presetEmpty || referenceNetVelocityBlendEnabled ||
                    (runtimeBackend == .ownedProduction && hasSelectedDryGasReference) {
                    // The selected owned contour has the same single fitted
                    // pose across outer and hole rings. Preserve that response
                    // at walls rather than clipping its outer ring separately.
                    // The fitted author contour is one shape response. When it
                    // meets a display wall, first move that response coherently
                    // with a mass/inertia wall reaction instead of independently cutting
                    // the mouth and the two neck sides at different vertices.
                    // Shape's rigid component was already removed; this common
                    // translation/rotation is wall reaction, not another material
                    // attraction or a second solve.
                    supportShift=materialWallSupportCorrection(from:beforeShape,
                        delta:zip(workingPositions,beforeShape).map {$0-$1})
                }
                for i in 0..<vertexCount {
                    workingPositions[i]=beforeShape[i]+staticWallFeasibleDisplacement(
                        vertex:i,from:beforeShape[i],delta:workingPositions[i]-beforeShape[i]+supportShift[i])
                }
            }
        }
        provenanceStageHook("5形状后")
        guard provenanceFailureReason == nil else { return }
        // 逐边拉伸兜底放在最后：约束系统在重载荷下解不完，个别边会被拉到不真实的长度（需求方2026-09-16）
        clampEdgeStretch(options.maxEdgeStretch)
        if SoftBalloon.foldRigidFallbackEnabled { foldRigidFallbackTick(env: env, options: options) }
        recordOwnedLocalPointStage("internal.before-implicit")
        if numericalConstraintResponseEnabled && !presetEmpty {
            // The one numerical implicit solve consumes the actual early contact,
            // friction and shape response, instead of preceding all of them.
            // Retain the same selected target, masses, history transport and
            // feasible wall direction. Existing shared late contact still runs
            // afterwards; this is not a second solve or an endpoint repair.
            updateRegionGeometry()
            var membraneOptions = effectiveNotesMembraneOptions(options)
            membraneOptions.membraneSolver = .implicit
            projectMembraneImplicit(dt: dt, options: membraneOptions)
        }
        provenanceStageHook("6兜底后")
    }

    /// 本子步新形成的自交，按位移比例往回夹（候选甲的兜底，2026-09-18）。
    ///
    /// **为什么必须放在子步的最末端**：自碰撞求解跑在子步的接触位，而腔面积、逐边、形状匹配、
    /// 附着、逐边拉伸兜底全都跑在它之后。实测（隔离快照的逐阶段读数，
    /// data/investigations/notes-drag-intersection）「2接触后」已经是 0 对、间距 1.14 mm 的子步，
    /// 被紧随其后的 `projectGasArea` 重新压出 2 对——接触求解再怎么加强也管不到它后面的事。
    /// 现在这里只生成末端事务的 scratch 候选；接触/气嘴闭合与完整校验之后，才允许一次位置提交。
    ///
    /// **判据**：候选对里「现在相交、子步起点不相交」的那些，就是本子步新做出来的穿入。
    /// 已经在子步起点就相交的是旧账（真的缠住了），归解缠与候选丙管，这里不碰——
    /// 不然会把解缠刚推开一点的进展也一起夹回去。
    ///
    /// **做法**：在有界 scratch 循环中收缩这四个顶点的位移；完整自交后置检查未通过则拒绝，不提交部分修正。
    /// 起点取独立的 selfCCDStartPositions，不取可搬运的速度参考 previousPositions。
    /// 不动 `previousPositions`，
    /// 修正仍进入原有速度回算；这里只纠正几何参考，不改变搬运／阻尼记账。
    ///
    /// **动量**：单边夹会往球里灌线动量与角动量（决策190 为解缠的单边推付过一次代价），
    /// 每趟保留既有的线/角动量补偿算式。有限 omega 步是保向仿射旋转/缩放，会改变相对边长；
    /// 因此完整拓扑、受影响边上限与接触检查仍是提交条件，不能把它当作精确刚体变换。
    /// Scratch-only legacy contraction. Its full endpoint postcondition is new;
    /// pass exhaustion or uncertified clean-input motion never commits partial work.
    /// Numerical construction only. This translated reference is never a
    /// physical root, historical-side source, or motion-coverage certificate.
    static func selectedComovingContractionReference(epoch: [Vector2], input: [Vector2],
                                                      masses workingMasses: [Double]) -> [Vector2]? {
        guard !epoch.isEmpty, epoch.count == input.count, workingMasses.count == epoch.count else { return nil }
        var mass = 0.0, translation = Vector2.zero
        for i in epoch.indices {
            guard epoch[i].x.isFinite, epoch[i].y.isFinite,
                  input[i].x.isFinite, input[i].y.isFinite,
                  workingMasses[i].isFinite, workingMasses[i] > 0 else { return nil }
            mass += workingMasses[i]
            translation += (input[i] - epoch[i]) * workingMasses[i]
        }
        guard mass.isFinite, mass > 0, translation.x.isFinite, translation.y.isFinite else { return nil }
        translation *= 1 / mass
        guard translation.x.isFinite, translation.y.isFinite else { return nil }
        let reference = epoch.map { $0 + translation }
        return reference.allSatisfy { $0.x.isFinite && $0.y.isFinite } ? reference : nil
    }

    func freshCrossingProposal(from input: [Vector2], workBudget: RestorationWorkBudget? = nil) -> FreshCrossingProposal {
        freshCrossingProposal(from: input, workBudget: workBudget, numericalContractionReference: nil)
    }

    private func freshCrossingProposal(from input: [Vector2], workBudget: RestorationWorkBudget?,
                                      numericalContractionReference: [Vector2]?) -> FreshCrossingProposal {
        let contractionReference = numericalContractionReference ?? selfCCDStartPositions
        let budget = workBudget ?? RestorationWorkBudget()
        var candidate = input
        var flags = [Bool](repeating: false, count: vertexCount), passes = 0

        guard input.count == vertexCount, input.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            return FreshCrossingProposal(points: input, reason: "ccd_nonfinite_input", passes: 0)
        }
        func finalize() -> FreshCrossingProposal {
            guard candidate.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
                return FreshCrossingProposal(points: candidate, reason: "ccd_nonfinite_candidate", passes: passes)
            }

            guard countedPairs(in: candidate).isEmpty else {
                return FreshCrossingProposal(points: candidate, reason: "ccd_residual_body_self_intersection", passes: passes)
            }
            if passes > 0, countedPairs(in: input).isEmpty {
                let motion = budget.certify(from: input, to: candidate, successors: nextVertex, eligible: isTrueSelfIntersectionPair)
                if !motion.accepted {
                    return FreshCrossingProposal(points: candidate, reason: "ccd_" + motion.reason, passes: passes)
                }
            }
            return FreshCrossingProposal(points: candidate, reason: nil, passes: passes)
        }

        if selfCCDWatch.isEmpty { return finalize() }
        for _ in 0..<ContactSolver.selfCCDPasses {
            var any = false
            for k in 0..<vertexCount { flags[k] = false }
            for (vi, ei) in selfCCDWatch {
                let v = Int(vi), e = Int(ei)
                let e1 = nextVertex[e]
                for w in [nextVertex[v], prevVertex[v]] {
                    if v == e || v == e1 || w == e || w == e1 { continue }
                    if !guardsSelfCrossing(vertex: v, neighbor: w, edge: e,
                                           minimumRing: ContactSolver.selfCCDMinRing) { continue }
                    if !PolygonMath.segmentsIntersect(candidate[v], candidate[w],
                                                      candidate[e], candidate[e1]) { continue }
                    if PolygonMath.segmentsIntersect(selfCCDStartPositions[v], selfCCDStartPositions[w],
                                                     selfCCDStartPositions[e], selfCCDStartPositions[e1]) { continue }
                    flags[v] = true; flags[w] = true
                    flags[e] = true; flags[e1] = true
                    any = true
                }
            }

            if !any { return finalize() }
            var netP = Vector2.zero
            var netL = 0.0
            for v in 0..<vertexCount where flags[v] {
                let d = (candidate[v] - contractionReference[v]) * -ContactSolver.selfCCDClampStep
                if d.lengthSquared < 1e-24 { continue }
                candidate[v] += d
                let m = workingMasses[v]
                netP += d * m
                netL += m * (candidate[v].x * d.y - candidate[v].y * d.x)
            }
            if ContactSolver.untangleRigidCompensation {
                var mass = 0.0
                var com = Vector2.zero
                for v in 0..<vertexCount { let m = workingMasses[v]; mass += m; com += candidate[v] * m }
                if mass > 0 {
                    com = com * (1.0 / mass)
                    var inertia = 0.0
                    for v in 0..<vertexCount { inertia += workingMasses[v] * (candidate[v] - com).lengthSquared }
                    let netLc = netL - (com.x * netP.y - com.y * netP.x)
                    let dv = netP * (-1.0 / mass)
                    let omega = inertia > 1e-18 ? netLc / inertia : 0.0
                    for v in 0..<vertexCount {
                        let rv = candidate[v] - com
                        candidate[v] += dv + Vector2(x: omega * rv.y, y: -omega * rv.x)
                    }
                }
            }
            passes += 1
        }
        return finalize()
    }

    /// Focused-test entry point. The production path defers the position commit
    /// until scratch CCD and coupled restoration have passed their joint gates.
    func clampFreshSelfCrossings() {
        guard provenancePoseMutationAllowed() else { return }
        let revision = provenanceRevision
        let proposal = freshCrossingProposal(from: workingPositions)
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        guard provenancePoseMutationAllowed(), provenanceRevision == revision, provenanceRevision < UInt64.max else { return }
        if let reason = proposal.reason {
            terminalCCDRejections[reason, default: 0] += 1; terminalLastReason = reason; return
        }
        guard proposal.passes > 0 else { return }
        workingPositions = proposal.points
        updateRegionGeometry()
        if ContactSolver.diagnosticCounters { ContactSolver.diagnosticCCDClamps += proposal.passes }
    }

    // One local-material domain shared by late response, event limiting and
    // numerical endpoint diagnostics. The source/nozzle eligibility stays intact
    // for nearest-feature queries; do not make those queries select a farther edge.
    static let numericalSelfContactLocalRing: Int = 12

    func isMaterialRemoteSelfIntersectionPair(_ i:Int,_ j:Int,localRing:Int)->Bool {
        guard isTrueSelfIntersectionPair(i,j) else {return false}
        if loopOfVertex[i] != loopOfVertex[j] {return true}
        let ni=nextVertex[i],nj=nextVertex[j]
        let distance=min(min(ringDistance(i,j),ringDistance(i,nj)),
                         min(ringDistance(ni,j),ringDistance(ni,nj)))
        return distance>localRing
    }

    /// Strict selected-hole publication uses every real nonadjacent membrane
    /// pair. Ordinary non-selected bodies retain their existing ring/nozzle
    /// approximation below. Virtual fluid caps never become physical edges.
    func isTrueSelfIntersectionPair(_ i: Int, _ j: Int) -> Bool {
        let n = vertexCount
        guard n > 5 else { return false }
        let nextI = nextVertex[i], nextJ = nextVertex[j]
        guard i != j, i != nextJ, nextI != j, nextI != nextJ else { return false }
        let d = abs(i - j)
        guard Swift.min(d, n - d) > SoftBalloon.foldSelfIntersectionMinRing else { return false }
        for v in [i, j] {
            let ri = regionOfVertex[v]
            if ri >= 0 && regions[ri].name == "nozzle" { return false }
        }
        return true
    }

    /// Preserve the established long-range guard, and also cover every body edge
    /// pair that the post-step invariant counts. Vertex/edge distance alone misses
    /// short body crossings: ordinary heart edges 6->7 and 10->11 have ring gap 4.
    func guardsSelfCrossing(vertex v: Int, edge e: Int, minimumRing: Int) -> Bool {
        ringDistance(v, e) >= minimumRing
            || isTrueSelfIntersectionPair(v, e)
            || isTrueSelfIntersectionPair(prevVertex[v], e)
    }

    /// For the added short-range domain, only the eligible incident edge may be
    /// constrained. Its other, exempt local/nozzle neighbor must stay exempt.
    func guardsSelfCrossing(vertex v: Int, neighbor w: Int, edge e: Int, minimumRing: Int) -> Bool {
        ringDistance(v, e) >= minimumRing
            || isTrueSelfIntersectionPair(w == nextVertex[v] ? v : w, e)
    }

    /// 轮廓上有没有**真自交**（两条边真正相交，不是靠近）。
    /// 口径与`PhysicsWorld.hasTrueSelfIntersection`、`scripts/dev/*_main.swift`的`bodyCrossings`一致：
    /// 环距大于`foldSelfIntersectionMinRing`，并排除气嘴区（气嘴被揉在一起是常态）。
    /// 判到第一对就返回。
    func hasTrueSelfIntersection() -> Bool {
        let n = vertexCount
        guard n > 5 else { return false }
        let minRing = SoftBalloon.foldSelfIntersectionMinRing
        let pairStart = minRing
        for i in 0..<n {
            let a1 = workingPositions[i], a2 = workingPositions[nextVertex[i]]
            var j = i + pairStart
            while j < n {
                if (numericalConstraintResponseEnabled
                    ? isMaterialRemoteSelfIntersectionPair(i,j,localRing:Self.numericalSelfContactLocalRing)
                    : isTrueSelfIntersectionPair(i,j)),
                   PolygonMath.segmentsIntersect(a1, a2, workingPositions[j], workingPositions[nextVertex[j]]) {
                    return true
                }
                j += 1
            }
        }
        return false
    }

    /// 交错的第二道防线（候选丙，2026-09-18）：真自交连续存在超过`foldRigidFallbackSubsteps`个子步，
    /// 就走决策123 的刚体拟合兜底一次性复位——与决策196 给「出生压穿」用的是同一口径
    /// （`resetShapeToGoal` + `rescaleToGas` + 速度清零）。
    ///
    /// 为什么必须是非局部的：状态文件第十节真因(c) 已经判过，「线穿过环」的拓扑原理上不是
    /// 局部法向修正能拆的——决策196 实测只换层不复位时，已形成的 2 对交错在无外力的后方层里
    /// 跑满 2 秒一位不动。所以一旦真的形成，唯一的出路就是整体复位。
    ///
    /// 这是**兜底**不是主修法：正路是 1.5 步的连续碰撞检测先把它拦在外面，
    /// 这里只负责「万一还是漏过去了，不要永久卡死」。默认关，由产品路径显式打开。
    func foldRigidFallbackTick(env: GasEnvironment, options: SolverOptions) {
        if hasTrueSelfIntersection() {
            foldCrossSubsteps += 1
        } else {
            foldCrossSubsteps = 0
            return
        }
        guard foldCrossSubsteps >= SoftBalloon.foldRigidFallbackSubsteps else { return }
        guard provenancePhase == .building, provenancePoseMutationAllowed() else {
            _ = provenanceFail("contact_provenance_in_epoch_rigid_reset_unsupported"); return
        }
        foldCrossSubsteps = 0
        resetShapeToGoal()
        guard provenanceFailureReason == nil else { return }
        rescaleToGas(env: env, options: options)
        guard provenanceFailureReason == nil else { return }
        setUniformVelocity(.zero)
        // `resetShapeToGoal`把`previousPositions`也对齐到新位置，所以这次复位不会变成速度；
        // `rescaleToGas`之后再对齐一次，缩放那一下同样不进速度回算。
        for i in 0..<vertexCount { workingPreviousPositions[i] = workingPositions[i] }
        SoftBalloon.diagnosticFoldResets += 1
    }

    // MARK: - Transactional hard-contact/nozzle orientation closure

    struct HardContactPlane {
        let normal: Vector2
        let offset: Double
        func contains(_ p: Vector2) -> Bool { p.dot(normal) >= offset }
    }
    // Construction feedback only: an actual rounded strict-plane failure may
    // strengthen its represented QP row on the next existing nonlinear pass.
    // This never changes the candidate or the original closed halfspace.
    static func restorationHardPlaneInwardRHS(plane: HardContactPlane,
        candidate: Vector2, delta: Vector2, rhs: Double) -> Double? {
        let projection = candidate.dot(plane.normal)
        let displacement = delta.dot(plane.normal)
        guard rhs.isFinite, plane.offset.isFinite,
              projection.isFinite, displacement.isFinite,
              projection < plane.offset else { return nil }
        let gap = plane.offset - projection
        let stronger = (Swift.max(rhs, displacement) + gap).nextUp
        guard gap.isFinite, gap > 0, stronger.isFinite, stronger > rhs else { return nil }
        return stronger
    }
    private struct RestorationHardPlaneKey: Hashable {
        let vertex: Int
        let normal: Vector2
        let offset: Double
    }
    private var hardContactPlanes: [Int: [HardContactPlane]] = [:]
    private var invalidHardContactFeature = false
    public private(set) var contactOrientationAttempts = 0
    public private(set) var contactOrientationCommits = 0
    public private(set) var contactOrientationRejections: [String: Int] = [:]
    public private(set) var contactOrientationLastReason = "not_attempted"
    public private(set) var contactOrientationMaximumCorrection = 0.0
    public private(set) var contactOrientationLastProposedCorrection = 0.0
    public private(set) var contactOrientationMaximumProposedCorrection = 0.0

    /// Only genuinely applied hard contacts enter this substep-local set.
    /// The caller supplies the actual, unscaled boundary; ramp/falloff are not hardened here.
    func recordHardContact(vertex: Int, normal: Vector2, offset: Double) {
        guard provenancePoseMutationAllowed(), provenanceRevision < UInt64.max else { return }
        provenanceRevision += 1
        guard nozzle != nil else { return }
        guard vertex >= 0, vertex < vertexCount, normal.x.isFinite, normal.y.isFinite,
              normal.lengthSquared.isFinite, normal.lengthSquared > 0, offset.isFinite else {
            invalidHardContactFeature = true
            return
        }
        if hardContactPlanes[vertex]?.contains(where: { $0.normal == normal && $0.offset == offset }) == true { return }
        hardContactPlanes[vertex, default: []].append(HardContactPlane(normal: normal, offset: offset))
    }

    /// Exact 2D closest-point candidates for a convex intersection of half-planes.
    /// Empty/ill-conditioned intersections fail closed; there is no arbitrary fallback.
    static func projectHardContactPoint(_ p: Vector2, planes: [HardContactPlane]) -> Vector2? {
        guard p.x.isFinite, p.y.isFinite else { return nil }
        if planes.allSatisfy({ $0.contains(p) }) { return p }
        var best: Vector2?, bestDistance = Double.infinity
        func consider(_ q: Vector2) {
            guard q.x.isFinite, q.y.isFinite, planes.allSatisfy({ $0.contains(q) }) else { return }
            let d = (q - p).lengthSquared
            if d.isFinite, d < bestDistance { best = q; bestDistance = d }
        }
        for plane in planes {
            let n = plane.normal, n2 = n.lengthSquared
            guard n2.isFinite, n2 > 0 else { return nil }
            consider(p + n * ((plane.offset - p.dot(n)) / n2))
        }
        for i in planes.indices {
            for j in (i + 1)..<planes.count {
                let a = planes[i], b = planes[j]
                let det = a.normal.cross(b.normal)
                if !det.isFinite || det == 0 { continue }
                consider(Vector2(x: (a.offset * b.normal.y - a.normal.y * b.offset) / det,
                                 y: (a.normal.x * b.offset - a.offset * b.normal.x) / det))
            }
        }
        return best
    }

    /// New numerical representation policy, not material thickness or a rest-area target.
    /// E bounds the exact signed-area change under coordinate-wise binary32 rounding.
    /// Evaluate shoelace about one local origin to reduce world-coordinate cancellation.
    static func nozzleOrientationMeasure(_ q: [Vector2], ids: [Int])
        -> (area: Double, floatArea: Double, safeArea: Double)? {
        guard ids.count >= 3, ids.allSatisfy({ q.indices.contains($0) }) else { return nil }
        var f: [Vector2] = [], u: [Vector2] = []
        for i in ids {
            let p = q[i], x = Float(p.x), y = Float(p.y)
            guard p.x.isFinite, p.y.isFinite, x.isFinite, y.isFinite,
                  x.nextUp.isFinite, x.nextDown.isFinite, y.nextUp.isFinite, y.nextDown.isFinite else { return nil }
            f.append(Vector2(x: Double(x), y: Double(y)))
            u.append(Vector2(x: 0.5 * Swift.max(Double(x.nextUp) - Double(x), Double(x) - Double(x.nextDown)),
                             y: 0.5 * Swift.max(Double(y.nextUp) - Double(y), Double(y) - Double(y.nextDown))))
        }
        let origin = q[ids[0]], floatOrigin = f[0]
        var area = 0.0, floatArea = 0.0, error = 0.0
        for k in ids.indices {
            let next = (k + 1) % ids.count, prev = (k + ids.count - 1) % ids.count
            area += (q[ids[k]] - origin).cross(q[ids[next]] - origin)
            floatArea += (f[k] - floatOrigin).cross(f[next] - floatOrigin)
            let g = Vector2(x: 0.5 * (q[ids[next]].y - q[ids[prev]].y),
                            y: 0.5 * (q[ids[prev]].x - q[ids[next]].x))
            error += abs(g.x) * u[k].x + abs(g.y) * u[k].y
                + 0.5 * (u[k].x * u[next].y + u[k].y * u[next].x)
        }
        area *= 0.5; floatArea *= 0.5
        let safe = error + 1e-12
        guard area.isFinite, floatArea.isFinite, safe.isFinite else { return nil }
        return (area, floatArea, safe)
    }

    // BEGIN Scope A numerical kernel. Insert inside SoftBalloon.
    // Contract: binary64 IEEE-754 round-to-nearest, gradual underflow, no fast-math,
    // reassociation, or contraction. Primitive operations are deliberately isolated
    // in non-inlined functions. Native build flags and generated code remain a
    // required target-side check; a cloud-only source port is not that verification.
    // Inputs are immutable snapshots. This kernel changes no state, targets, masses,
    // history, material model, or eligibility rules. A QP success is a numerical
    // selection result only; the caller still owns all strict geometric gates.

    enum RestorationNumericalError: Error {
        case rejected(String)

        var reason: String {
            switch self {
            case .rejected(let reason): return reason
            }
        }
    }

    @inline(never)
    static func restorationRoundedAdd(_ a: Double, _ b: Double) -> Double { a + b }

    @inline(never)
    static func restorationRoundedSubtract(_ a: Double, _ b: Double) -> Double { a - b }

    @inline(never)
    static func restorationRoundedMultiply(_ a: Double, _ b: Double) -> Double { a * b }

    @inline(never)
    static func restorationRoundedDivide(_ a: Double, _ b: Double) -> Double { a / b }

    @inline(never)
    static func restorationRoundedSquareRoot(_ a: Double) -> Double { a.squareRoot() }

    /// Runtime fail-closed check of the arithmetic assumptions used below.
    /// Non-inlined primitives also prevent these checks from being merely a
    /// folded source constant in the normal native compiler configuration.
    static func restorationFloatingPointSupported() -> Bool {
        let tiny = Double.leastNonzeroMagnitude
        let halfULP = restorationRoundedMultiply(Double.ulpOfOne, 0.5)
        let threeHalfULP = restorationRoundedMultiply(Double.ulpOfOne, 1.5)
        return restorationRoundedAdd(tiny, tiny) == tiny.nextUp
            && restorationRoundedMultiply(Double.leastNormalMagnitude, 0.5) > 0
            && restorationRoundedAdd(1, halfULP) == 1
            && restorationRoundedAdd(1, threeHalfULP) == 1.0.nextUp.nextUp
    }

    /// Immutable enclosure of exact real arithmetic on supplied binary64 values.
    /// Throwing operators reject invalid, overflowing, and nonfinite expansions.
    struct RestorationInterval: Sendable {
        let lo: Double
        let hi: Double

        init(_ lo: Double, _ hi: Double? = nil) throws {
            let upper = hi ?? lo
            guard lo.isFinite, upper.isFinite, lo <= upper else {
                throw RestorationNumericalError.rejected("invalid_interval")
            }
            self.lo = lo
            self.hi = upper
        }

        private init(exactZero: Void) {
            lo = 0
            hi = 0
        }

        static let zero = RestorationInterval(exactZero: ())
        var isExactZero: Bool { lo == 0 && hi == 0 }
        // Compatibility aliases for caller-side strict sign tests. Construction
        // and every operation throw before an invalid interval can be returned.
        var lower: Double { lo }
        var upper: Double { hi }
        var isValid: Bool { lo.isFinite && hi.isFinite && lo <= hi }

        static func + (a: Self, b: Self) throws -> Self {
            if a.isExactZero { return b }
            if b.isExactZero { return a }
            let lower = SoftBalloon.restorationRoundedAdd(a.lo, b.lo)
            let upper = SoftBalloon.restorationRoundedAdd(a.hi, b.hi)
            return try Self(lower.nextDown, upper.nextUp)
        }

        static prefix func - (a: Self) throws -> Self {
            try Self(-a.hi, -a.lo)
        }

        static func - (a: Self, b: Self) throws -> Self {
            // Identical nonsingleton intervals must NOT take this shortcut.
            if a.lo == a.hi && b.lo == b.hi && a.lo == b.lo { return .zero }
            let negative = try -b
            return try a + negative
        }

        static func * (a: Self, b: Self) throws -> Self {
            if a.isExactZero || b.isExactZero { return .zero }
            let p00 = SoftBalloon.restorationRoundedMultiply(a.lo, b.lo)
            let p01 = SoftBalloon.restorationRoundedMultiply(a.lo, b.hi)
            let p10 = SoftBalloon.restorationRoundedMultiply(a.hi, b.lo)
            let p11 = SoftBalloon.restorationRoundedMultiply(a.hi, b.hi)
            guard p00.isFinite, p01.isFinite, p10.isFinite, p11.isFinite else {
                throw RestorationNumericalError.rejected("nonfinite_interval_product")
            }
            let lower = Swift.min(Swift.min(p00, p01), Swift.min(p10, p11))
            let upper = Swift.max(Swift.max(p00, p01), Swift.max(p10, p11))
            // Rounded underflow to zero still expands unless an operand above
            // was a proven exact singleton zero.
            return try Self(lower.nextDown, upper.nextUp)
        }

        static func / (a: Self, b: Self) throws -> Self {
            guard b.lo > 0 || b.hi < 0 else {
                throw RestorationNumericalError.rejected("denominator_interval_contains_zero")
            }
            if a.isExactZero { return .zero }
            let p00 = SoftBalloon.restorationRoundedDivide(a.lo, b.lo)
            let p01 = SoftBalloon.restorationRoundedDivide(a.lo, b.hi)
            let p10 = SoftBalloon.restorationRoundedDivide(a.hi, b.lo)
            let p11 = SoftBalloon.restorationRoundedDivide(a.hi, b.hi)
            guard p00.isFinite, p01.isFinite, p10.isFinite, p11.isFinite else {
                throw RestorationNumericalError.rejected("nonfinite_interval_quotient")
            }
            let lower = Swift.min(Swift.min(p00, p01), Swift.min(p10, p11))
            let upper = Swift.max(Swift.max(p00, p01), Swift.max(p10, p11))
            return try Self(lower.nextDown, upper.nextUp)
        }

        /// The reviewed Cholesky policy requires a STRICTLY positive interval.
        /// In particular, sqrt([0,0]) rejects as rank_unresolved.
        func squareRoot() throws -> Self {
            guard lo > 0 else {
                throw RestorationNumericalError.rejected("rank_unresolved")
            }
            let lower = SoftBalloon.restorationRoundedSquareRoot(lo)
            let upper = SoftBalloon.restorationRoundedSquareRoot(hi)
            return try Self(lower.nextDown, upper.nextUp)
        }
    }

    /// sum(coefficients[i] dot delta[i]) >= rhs. Names are diagnostic only.
    struct RestorationRow {
        let coefficients: [Vector2]
        let rhs: Double
        let name: String
    }

    // Temporary, default-off aggregate experiment. No nonlocal profile changes.
    enum OwnedLocalContactQPProfile {
        case localContact
        case aggregateLocalContact(OwnedLocalContactSolveTicket)
    }
    /// One issued call capability, owned by the original terminal reservation.
    /// It stores only ordinal/shape/scalar counters, never numerical buffers.
    final class OwnedLocalContactSolveTicket {
        fileprivate let owner:OwnedLocalContactReservation
        fileprivate let component:Int,vertices:Int,rows:Int
        fileprivate let initialOrdinary:Int,initialIntervals:Int,initialSingletons:Int
        fileprivate var claimed=false,closed=false
        fileprivate init(owner:OwnedLocalContactReservation,component:Int,vertices:Int,rows:Int) {
            self.owner=owner;self.component=component;self.vertices=vertices;self.rows=rows
            initialOrdinary=owner.qpOrdinary;initialIntervals=owner.qpIntervals;initialSingletons=owner.qpSingletons
        }
        fileprivate func claim(massCount:Int,rows input:[RestorationRow])->Bool {
            guard !claimed,!closed,owner.aggregateActiveComponent==component else {return false}
            claimed=true
            guard massCount==vertices,input.count==rows,input.allSatisfy({$0.coefficients.count==vertices}) else {
                closed=true;owner.finishAggregate(component:component,succeeded:false);return false
            }
            return true
        }
        fileprivate func predebit(ordinary:Int,intervals:Int,singletons:Int)->Bool {
            guard claimed,!closed,owner.aggregateActiveComponent==component else {return false}
            return owner.predebitAggregate(ordinary:ordinary,intervals:intervals,singletons:singletons)
        }
        fileprivate func finish(_ work:OwnedLocalContactQPWork,succeeded:Bool)->Bool {
            guard claimed,!closed,owner.aggregateActiveComponent==component else {return false}
            closed=true
            let reconciled=work.ordinaryArithmetic==owner.qpOrdinary-initialOrdinary
                && work.intervalExpressions==owner.qpIntervals-initialIntervals
                && work.intervalSingletons==owner.qpSingletons-initialSingletons
            owner.finishAggregate(component:component,succeeded:succeeded && reconciled)
            return reconciled
        }
    }
    /// Conservative charged operation counts of the one bounded primitive call.
    /// Refusal retains the charge. These are neither literal CPU instructions nor reactions.
    struct OwnedLocalContactQPWork {
        var ordinaryArithmetic=0, intervalExpressions=0, intervalSingletons=0
        var schurCalls=0, maximumActiveRows=0, pivots=0
    }

    struct RestorationQPResult {
        /// Non-nil only on solved. Empty constraints produce a zero displacement.
        let delta: [Vector2]?
        let reason: String
        /// Bounded active-set passes, matching Python's iterations (maximum 128).
        let pivots: Int
        /// Smallest positive certified pivot lower bound seen; nil if none.
        let minCertifiedPivot: Double?
        var rankDiagnostic: [String: Any]? = nil
        var positiveReactionRows: [Int] = []
        var dependentDecisions: [[String: Any]] = []
        var dependentDecisionsDropped = 0
        var dependentPivots = 0
        var rankReleaseCount = 0
        var rankReleases: [[String: Any]] = []
        var rankReleasesDropped = 0
        var diagnosticSelection: [String: Any]? = nil
        var localContactWork: OwnedLocalContactQPWork? = nil
    }

    struct RestorationDependentInsertion {
        let reason: String
        let releasedActiveIndex: Int?
        let diagnostic: [String: Any]
    }

    /// Narrow exact dependence certificate for an incoming inequality. Every
    /// nonzero coordinate must have one isolated active singleton row of +/-1.
    /// The caller has already certified the old working set and nonnegative
    /// computed multipliers. In the isolated block the exact multipliers are d.
    /// Names and vertex identities are deliberately absent from the decision.
    static func restorationDependentInsertion(
        B: [[Double]], d: [Double], active: [Int], incoming: Int
    ) throws -> RestorationDependentInsertion? {
        guard B.count == d.count, B.indices.contains(incoming), !active.contains(incoming),
              Set(active).count == active.count, active.allSatisfy({ B.indices.contains($0) }),
              let dimension = B.first?.count, dimension > 0,
              B.allSatisfy({ $0.count == dimension && $0.allSatisfy({ $0.isFinite }) }),
              d.allSatisfy({ $0.isFinite }) else {
            throw RestorationNumericalError.rejected("invalid_shape")
        }
        let coordinates = B[incoming].indices.filter { B[incoming][$0] != 0 }
        guard !coordinates.isEmpty else { return nil }
        var block: [(activeIndex: Int, row: Int, coordinate: Int, sign: Double, alpha: Double)] = []
        for coordinate in coordinates {
            let owners = active.indices.filter { B[active[$0]][coordinate] != 0 }
            guard owners.count == 1 else { return nil }
            let k = owners[0], row = active[k], sign = B[row][coordinate]
            guard (sign == 1 || sign == -1), B[row].filter({ $0 != 0 }).count == 1,
                  d[row] >= 0 else { return nil }
            // Multiplication by +/-1 is exact on the finite input coefficient.
            let alpha = sign == 1 ? B[incoming][coordinate] : -B[incoming][coordinate]
            block.append((k, row, coordinate, sign, alpha))
        }
        var sum = RestorationInterval.zero
        for item in block {
            sum = try sum + RestorationInterval(item.alpha) * RestorationInterval(d[item.row])
        }
        let gap = try RestorationInterval(d[incoming]) - sum
        var diagnostic: [String: Any] = [
            "certificate": "isolated_unit_coordinate_dependency", "incomingRow": incoming,
            "incomingNormalizedRHS": d[incoming], "gapLower": gap.lo, "gapUpper": gap.hi,
            "blockCount": block.count, "blockTruncated": block.count > 64,
            "block": block.prefix(64).map { item -> [String: Any] in
                ["activeIndex": item.activeIndex, "row": item.row, "component": item.coordinate,
                 "unitCoefficient": item.sign, "alpha": item.alpha, "exactOldMultiplier": d[item.row]]
            }
        ]
        func result(_ reason: String, _ released: Int? = nil) -> RestorationDependentInsertion {
            diagnostic["decision"] = reason
            return RestorationDependentInsertion(reason: reason, releasedActiveIndex: released, diagnostic: diagnostic)
        }
        // A selected numerical violation is not sufficient to certify the exact
        // RHS conflict. Consistent/redundant or uncertain gaps remain unresolved
        // here; ordinary redundant rows normally never reach insertion at all.
        guard gap.lo > 0 else { return result("dependent_gap_unresolved") }
        let blockers = block.indices.filter { block[$0].alpha > 0 }
        guard !blockers.isEmpty else {
            // incoming - sum(alpha_i * old_i) is a nonnegative combination of
            // original inequalities with zero coefficients and a positive RHS.
            return result("dependent_inequality_infeasible")
        }
        // Pick a provisional minimum, then certify it against EVERY blocker.
        // This avoids an order-dependent refusal caused by overlapping losers.
        let zeros = blockers.filter { d[block[$0].row] == 0 }
        var selected: Int
        if let zero = zeros.min(by: { block[$0].row < block[$1].row }) {
            selected = zero
        } else {
            selected = blockers[0]
            for index in blockers.dropFirst() {
                let value = restorationRoundedDivide(d[block[index].row], block[index].alpha)
                let prior = restorationRoundedDivide(d[block[selected].row], block[selected].alpha)
                if value < prior || (value == prior && block[index].row < block[selected].row) { selected = index }
            }
        }
        let chosen = block[selected], numerator = d[chosen.row]
        var chosenRatio = RestorationInterval.zero
        if numerator != 0 {
            chosenRatio = try RestorationInterval(numerator) / RestorationInterval(chosen.alpha)
        }
        for index in blockers where index != selected {
            let other = block[index], otherNumerator = d[other.row]
            let exactTie = (numerator == 0 && otherNumerator == 0)
                || (numerator == otherNumerator && chosen.alpha == other.alpha)
            if exactTie {
                guard chosen.row < other.row else { return result("dependent_ratio_unresolved") }
            } else if numerator == 0 {
                // Positive alpha and positive numerator imply a strictly later
                // exact time even if binary64 division would underflow to zero.
                guard otherNumerator > 0 else { return result("dependent_ratio_unresolved") }
            } else {
                let otherRatio = try RestorationInterval(otherNumerator) / RestorationInterval(other.alpha)
                guard chosenRatio.hi < otherRatio.lo else { return result("dependent_ratio_unresolved") }
            }
        }
        diagnostic["releasedRow"] = chosen.row
        diagnostic["releasedActiveIndex"] = chosen.activeIndex
        diagnostic["blockingRatioLower"] = chosenRatio.lo
        diagnostic["blockingRatioUpper"] = chosenRatio.hi
        // The exact null-dual path mu_old - t*alpha, mu_new=t preserves
        // stationarity and nonnegativity up to this first zero multiplier.
        // Release only that equality. The original inequality remains in B/d.
        return result("dependent_working_set_pivot", chosen.activeIndex)
    }

    /// Isolated signed-unit anchors plus one coupled row with one free coordinate.
    /// Real quotient identities prove dependence; interval signs never prove zero.
    /// Unsupported structures return nil, preserving the ordinary solver path.
    static func restorationAnchoredBlockInsertion(
        B: [[Double]], d: [Double], active: [Int], incoming: Int
    ) throws -> RestorationDependentInsertion? {
        // Finite inspection budget, separate from and never extending QP passes.
        guard !B.isEmpty, B.count <= 256, B.count == d.count,
              let dimension = B.first?.count, dimension > 0, dimension <= 1024,
              B.count * dimension <= 65536, active.count <= 128,
              B.indices.contains(incoming), !active.contains(incoming),
              Set(active).count == active.count, active.allSatisfy({ B.indices.contains($0) }),
              B.allSatisfy({ $0.count == dimension && $0.allSatisfy({ $0.isFinite }) }),
              d.allSatisfy({ $0.isFinite }) else { return nil }
        let supports = active.map { row in B[row].indices.filter { B[row][$0] != 0 } }
        let incomingSupport = B[incoming].indices.filter { B[incoming][$0] != 0 }
        guard !incomingSupport.isEmpty, incomingSupport.count <= 4 else { return nil }
        for axisIndex in active.indices where supports[axisIndex].count >= 2 && supports[axisIndex].count <= 4 {
            let axisRow = active[axisIndex]
            let coordinates = Set(supports[axisIndex] + incomingSupport).sorted()
            guard coordinates.count <= 4 else { continue }
            var anchors: [(index: Int, row: Int, coordinate: Int, sign: Double)] = []
            var free: [Int] = []
            var isolated = true
            for coordinate in coordinates {
                let owners = active.indices.filter { $0 != axisIndex && B[active[$0]][coordinate] != 0 }
                if owners.isEmpty {
                    guard B[axisRow][coordinate] != 0 else { isolated = false; break }
                    free.append(coordinate)
                } else if owners.count == 1 {
                    let k = owners[0], row = active[k], sign = B[row][coordinate]
                    guard supports[k].count == 1, sign == 1 || sign == -1 else { isolated = false; break }
                    anchors.append((k, row, coordinate, sign))
                } else { isolated = false; break }
            }
            guard isolated, free.count == 1 else { continue }
            let p = free[0]
            do {
                let ap = try RestorationInterval(B[axisRow][p])
                let alphaA = try RestorationInterval(B[incoming][p]) / ap
                var z = [Int: RestorationInterval]()
                var axisSum = RestorationInterval.zero
                for anchor in anchors {
                    let zi = try RestorationInterval(anchor.sign) * RestorationInterval(d[anchor.row])
                    z[anchor.coordinate] = zi
                    axisSum = try axisSum + RestorationInterval(B[axisRow][anchor.coordinate]) * zi
                }
                z[p] = try (RestorationInterval(d[axisRow]) - axisSum) / ap
                let muA = try z[p]! / ap
                var block: [(index: Int, row: Int, alpha: RestorationInterval, mu: RestorationInterval)] =
                    [(axisIndex, axisRow, alphaA, muA)]
                for anchor in anchors {
                    let ai = try RestorationInterval(B[axisRow][anchor.coordinate])
                    let ui = try RestorationInterval(anchor.sign)
                    let alpha = try (RestorationInterval(B[incoming][anchor.coordinate]) - alphaA * ai) / ui
                    let mu = try (z[anchor.coordinate]! - ai * muA) / ui
                    block.append((anchor.index, anchor.row, alpha, mu))
                }
                // Initial scope excludes exact-zero/uncertain duals and alphas.
                guard block.allSatisfy({ $0.mu.lo > 0 && ($0.alpha.lo > 0 || $0.alpha.hi < 0) }) else { continue }
                var lhs = RestorationInterval.zero
                for coordinate in coordinates {
                    lhs = try lhs + RestorationInterval(B[incoming][coordinate]) * z[coordinate]!
                }
                let gap = try RestorationInterval(d[incoming]) - lhs
                guard gap.lo > 0 else { continue }
                let blockers = block.indices.filter { block[$0].alpha.lo > 0 }
                guard !blockers.isEmpty else { continue }
                var ratios: [Int: RestorationInterval] = [:]
                for k in blockers { ratios[k] = try block[k].mu / block[k].alpha }
                let winners = blockers.filter { k in blockers.allSatisfy { j in j == k || ratios[k]!.hi < ratios[j]!.lo } }
                guard winners.count == 1 else { continue }
                let chosen = block[winners[0]], ratio = ratios[winners[0]]!
                return RestorationDependentInsertion(
                    reason: "dependent_working_set_pivot", releasedActiveIndex: chosen.index,
                    diagnostic: ["certificate": "isolated_one_free_coordinate_dependency",
                        "decision": "dependent_working_set_pivot", "incomingRow": incoming,
                        "axisRow": axisRow, "axisActiveIndex": axisIndex, "freeCoordinate": p,
                        "coordinates": coordinates, "gapLower": gap.lo, "gapUpper": gap.hi,
                        "releasedRow": chosen.row, "releasedActiveIndex": chosen.index,
                        "blockingRatioLower": ratio.lo, "blockingRatioUpper": ratio.hi,
                        "block": block.map { item -> [String: Any] in
                            ["row": item.row, "activeIndex": item.index,
                             "alphaLower": item.alpha.lo, "alphaUpper": item.alpha.hi,
                             "oldDualLower": item.mu.lo, "oldDualUpper": item.mu.hi]
                        }])
            } catch {
                // No candidate delta or acceptance comes from unresolved algebra.
                continue
            }
        }
        return nil
    }

    // BEGIN additive helper-only zero-free signed-unit circuit certificate.
    // Standalone certified-factor producer remains for isolated proof tests.
    // QP reuses only its own retained factor; no helper candidate or admission.

    /// Existing anchored-block inspection envelope. Check divisions before any
    /// cell multiplication/allocation, including malformed caller input.
    static func restorationUnitCircuitDimension(B: [[Double]], d: [Double], active: [Int]) -> Int? {
        guard restorationFloatingPointSupported(), !B.isEmpty, B.count <= 256,
              d.count == B.count, let dimension = B.first?.count,
              dimension > 0, dimension <= 1024, B.count <= 65536 / dimension,
              !active.isEmpty, active.count <= 128, Set(active).count == active.count,
              active.allSatisfy({ B.indices.contains($0) }),
              B.allSatisfy({ $0.count == dimension && $0.allSatisfy({ $0.isFinite }) }),
              d.allSatisfy({ $0.isFinite }) else { return nil }
        return dimension
    }

    // BEGIN retained-factor adapter request/result API (metadata, no authority).
    struct RestorationUnitCircuitCaptureRequest {
        let fullRowCount: Int
        let dimension: Int
        let sourceActive: [Int]
    }
    struct RestorationSchurSolvePacket {
        let z: [Double]
        let mu: [Double]
        let support: [Double]
        let unitCircuitFactor: RestorationUnitCircuitOldFactor?
    }
    // END retained-factor adapter request/result API.

    /// Opaque immutable factor proof. Both safe producers certify their own input.
    /// Binding is exact binary64 source order/coefficients/RHS, never row names.
    struct RestorationUnitCircuitOldFactor {
        let sourceActive: [Int]
        let sourceRows: [[Double]]
        let sourceRHS: [Double]
        let lowerFactor: [[RestorationInterval]]
        let pivotBounds: [RestorationInterval]
        let minimumPivotLower: Double
        let capturedFullRowCount: Int?
        let capturedDimension: Int?

        private init(sourceActive: [Int], sourceRows: [[Double]], sourceRHS: [Double],
                     lowerFactor: [[RestorationInterval]], pivotBounds: [RestorationInterval],
                     minimumPivotLower: Double,
                     capturedFullRowCount: Int? = nil, capturedDimension: Int? = nil) {
            self.sourceActive = sourceActive; self.sourceRows = sourceRows; self.sourceRHS = sourceRHS
            self.lowerFactor = lowerFactor; self.pivotBounds = pivotBounds
            self.minimumPivotLower = minimumPivotLower
            self.capturedFullRowCount = capturedFullRowCount; self.capturedDimension = capturedDimension
        }


        // BEGIN retained-factor Schur arithmetic owner. Original numerical body
        // moved mechanically; no unchecked arbitrary-factor adoption API.
        static func schurSolve(
            B: [[Double]], d: [Double], minCertifiedPivot: inout Double?,
            pivotFailure: ((String, Int, Double, Double) -> Void)? = nil,
            capture: RestorationUnitCircuitCaptureRequest? = nil
        ) throws -> RestorationSchurSolvePacket {
            let k = B.count
            guard k > 0, d.count == k, let dimension = B.first?.count, dimension > 0,
                  B.allSatisfy({ $0.count == dimension && $0.allSatisfy({ $0.isFinite }) }),
                  d.allSatisfy({ $0.isFinite }) else {
                throw RestorationNumericalError.rejected("invalid_shape")
            }
            var eligibleCapture: RestorationUnitCircuitCaptureRequest?
            if let request = capture, k <= 128, request.sourceActive.count == k,
               request.fullRowCount > 0, request.fullRowCount <= 256,
               request.dimension == dimension, dimension <= 1024,
               request.fullRowCount <= 65536 / dimension,
               Set(request.sourceActive).count == k,
               request.sourceActive.allSatisfy({ $0 >= 0 && $0 < request.fullRowCount }),
               SoftBalloon.restorationFloatingPointSupported() {
                eligibleCapture = request
            }
            // No pivot array/snapshots/probe are created for capture:nil. Existing
            // arithmetic below is the original Schur body in its original order.
            var retainedPivots: [RestorationInterval]? = eligibleCapture == nil ? nil : []
            let intervalRows = try B.map { row in try row.map { try RestorationInterval($0) } }
            var gram = Array(repeating: Array(repeating: RestorationInterval.zero, count: k), count: k)
            var enclosure = Array(repeating: Array(repeating: RestorationInterval.zero, count: k), count: k)
            for i in 0..<k {
                for j in 0..<k {
                    gram[i][j] = try SoftBalloon.restorationIntervalDot(intervalRows[i], intervalRows[j], count: dimension)
                }
            }
            for j in 0..<k {
                let squareSum = try SoftBalloon.restorationIntervalDot(enclosure[j], enclosure[j], count: j)
                let pivot = try gram[j][j] - squareSum
                guard pivot.lo > 0 else {
                    pivotFailure?("interval", j, pivot.lo, pivot.hi)
                    throw RestorationNumericalError.rejected("rank_unresolved")
                }
                if eligibleCapture != nil { retainedPivots?.append(pivot) }
                enclosure[j][j] = try pivot.squareRoot()
                minCertifiedPivot = Swift.min(minCertifiedPivot ?? pivot.lo, pivot.lo)
                if j + 1 < k {
                    for i in (j + 1)..<k {
                        let productSum = try SoftBalloon.restorationIntervalDot(enclosure[i], enclosure[j], count: j)
                        let numerator = try gram[i][j] - productSum
                        enclosure[i][j] = try numerator / enclosure[j][j]
                    }
                }
            }

            var ordinaryGram = Array(repeating: Array(repeating: 0.0, count: k), count: k)
            var factor = Array(repeating: Array(repeating: 0.0, count: k), count: k)
            for i in 0..<k {
                for j in 0..<k { ordinaryGram[i][j] = try SoftBalloon.restorationDot(B[i], B[j]) }
            }
            for j in 0..<k {
                var squareSum = 0.0
                for s in 0..<j {
                    let product = SoftBalloon.restorationRoundedMultiply(factor[j][s], factor[j][s])
                    squareSum = SoftBalloon.restorationRoundedAdd(squareSum, product)
                    _ = try SoftBalloon.restorationFinite(squareSum, reason: "nonfinite_arithmetic")
                }
                let pivot = SoftBalloon.restorationRoundedSubtract(ordinaryGram[j][j], squareSum)
                guard pivot.isFinite, pivot > 0 else {
                    pivotFailure?("ordinary", j, pivot, pivot)
                    throw RestorationNumericalError.rejected("computed_pivot_invalid")
                }
                factor[j][j] = SoftBalloon.restorationRoundedSquareRoot(pivot)
                if j + 1 < k {
                    for i in (j + 1)..<k {
                        var productSum = 0.0
                        for s in 0..<j {
                            let product = SoftBalloon.restorationRoundedMultiply(factor[i][s], factor[j][s])
                            productSum = SoftBalloon.restorationRoundedAdd(productSum, product)
                            _ = try SoftBalloon.restorationFinite(productSum, reason: "nonfinite_arithmetic")
                        }
                        let numerator = SoftBalloon.restorationRoundedSubtract(ordinaryGram[i][j], productSum)
                        factor[i][j] = try SoftBalloon.restorationFinite(
                            SoftBalloon.restorationRoundedDivide(numerator, factor[j][j]), reason: "nonfinite_arithmetic"
                        )
                    }
                }
            }
            var y = Array(repeating: 0.0, count: k)
            for i in 0..<k {
                var sum = 0.0
                for j in 0..<i {
                    let product = SoftBalloon.restorationRoundedMultiply(factor[i][j], y[j])
                    sum = SoftBalloon.restorationRoundedAdd(sum, product)
                    _ = try SoftBalloon.restorationFinite(sum, reason: "nonfinite_arithmetic")
                }
                y[i] = try SoftBalloon.restorationFinite(
                    SoftBalloon.restorationRoundedDivide(SoftBalloon.restorationRoundedSubtract(d[i], sum), factor[i][i]),
                    reason: "nonfinite_arithmetic"
                )
            }
            var mu = Array(repeating: 0.0, count: k)
            for i in stride(from: k - 1, through: 0, by: -1) {
                var sum = 0.0
                if i + 1 < k {
                    for j in (i + 1)..<k {
                        let product = SoftBalloon.restorationRoundedMultiply(factor[j][i], mu[j])
                        sum = SoftBalloon.restorationRoundedAdd(sum, product)
                        _ = try SoftBalloon.restorationFinite(sum, reason: "nonfinite_arithmetic")
                    }
                }
                mu[i] = try SoftBalloon.restorationFinite(
                    SoftBalloon.restorationRoundedDivide(SoftBalloon.restorationRoundedSubtract(y[i], sum), factor[i][i]),
                    reason: "nonfinite_arithmetic"
                )
            }
            var z = Array(repeating: 0.0, count: dimension)
            // Pre-cancellation support includes reconstruction error in z = B^T mu.
            var support = Array(repeating: 0.0, count: dimension)
            for i in 0..<dimension {
                for j in 0..<k {
                    let product = SoftBalloon.restorationRoundedMultiply(B[j][i], mu[j])
                    z[i] = SoftBalloon.restorationRoundedAdd(z[i], product)
                    support[i] = SoftBalloon.restorationRoundedAdd(support[i], abs(product))
                    _ = try SoftBalloon.restorationFinite(support[i], reason: "nonfinite_arithmetic")
                    _ = try SoftBalloon.restorationFinite(z[i], reason: "nonfinite_arithmetic")
                }
            }
            let gamma = try SoftBalloon.restorationGamma(dimension: dimension, activeCount: k)
            for i in 0..<k {
                let residual = try SoftBalloon.restorationResidual(row: B[i], z: z, support: support, rhs: d[i], gamma: gamma)
                guard abs(residual.value) <= residual.allowance else {
                    throw RestorationNumericalError.rejected("backward_residual_unresolved")
                }
            }
            var retainedFactor: Self?
            if let request = eligibleCapture, let pivots = retainedPivots, pivots.count == k,
               let minimum = pivots.map({ $0.lo }).min(), minimum.isFinite, minimum > 0 {
                // The sole retained mint uses this invocation's own certified local
                // enclosure AFTER every original ordinary solve/backward check.
                retainedFactor = Self(sourceActive: request.sourceActive, sourceRows: B, sourceRHS: d,
                    lowerFactor: enclosure, pivotBounds: pivots, minimumPivotLower: minimum,
                    capturedFullRowCount: request.fullRowCount, capturedDimension: request.dimension)
            }
            return RestorationSchurSolvePacket(z: z, mu: mu, support: support, unitCircuitFactor: retainedFactor)
                }
        // END retained-factor Schur arithmetic owner.

        /// Same primitive order and strict pivot policy as SchurCholesky's full
        /// interval proof. Gram/intervalRows die before the consumer runs.
        static func certified(B: [[Double]], d: [Double], active: [Int]) throws -> Self? {
            guard let dimension = SoftBalloon.restorationUnitCircuitDimension(B: B, d: d, active: active) else { return nil }
            let sourceRows = active.map { B[$0] }, sourceRHS = active.map { d[$0] }, k = active.count
            let intervalRows = try sourceRows.map { row in try row.map { try RestorationInterval($0) } }
            var gram = Array(repeating: Array(repeating: RestorationInterval.zero, count: k), count: k)
            var enclosure = Array(repeating: Array(repeating: RestorationInterval.zero, count: k), count: k)
            for i in 0..<k {
                for j in 0..<k {
                    gram[i][j] = try SoftBalloon.restorationIntervalDot(intervalRows[i], intervalRows[j], count: dimension)
                }
            }
            var pivots: [RestorationInterval] = [], minimum = Double.infinity
            pivots.reserveCapacity(k)
            for j in 0..<k {
                let squareSum = try SoftBalloon.restorationIntervalDot(enclosure[j], enclosure[j], count: j)
                let pivot = try gram[j][j] - squareSum
                guard pivot.lo > 0 else { return nil }
                enclosure[j][j] = try pivot.squareRoot()
                pivots.append(pivot); minimum = Swift.min(minimum, pivot.lo)
                if j + 1 < k {
                    for i in (j + 1)..<k {
                        let productSum = try SoftBalloon.restorationIntervalDot(enclosure[i], enclosure[j], count: j)
                        let numerator = try gram[i][j] - productSum
                        enclosure[i][j] = try numerator / enclosure[j][j]
                    }
                }
            }
            guard minimum.isFinite, minimum > 0 else { return nil }
            return Self(sourceActive: active, sourceRows: sourceRows, sourceRHS: sourceRHS,
                lowerFactor: enclosure, pivotBounds: pivots, minimumPivotLower: minimum)
        }
    }

    struct RestorationUnitCircuitAnchor {
        let activeIndex: Int
        let row: Int
        let coordinate: Int
        let sign: Double
        let alpha: Double
    }

    struct RestorationUnitCircuitCertificate {
        let incomingRow: Int
        let releasedActiveIndex: Int
        let releasedRow: Int
        let anchors: [RestorationUnitCircuitAnchor]
        let oldMultiplierBounds: [RestorationInterval]
        let gapBounds: RestorationInterval
        let blockerRatioBounds: [RestorationInterval]
        let blockerActiveIndices: [Int]
        let selectedRatio: RestorationInterval
        let minimumOldPivotLower: Double
    }

    /// Exact signed-unit relation, full old equality-dual enclosure, positive
    /// RHS conflict and strictly unique first blocker. Unsupported/unresolved
    /// input returns nil; any arithmetic error means no certificate. This helper
    /// changes no arrays or inequalities and returns no candidate displacement.
    static func restorationZeroFreeUnitCircuitInsertion(
        B: [[Double]], d: [Double], active: [Int], incoming: Int,
        oldFactor: RestorationUnitCircuitOldFactor
    ) throws -> RestorationUnitCircuitCertificate? {
        guard let dimension = restorationUnitCircuitDimension(B: B, d: d, active: active),
              B.indices.contains(incoming), !active.contains(incoming),
              oldFactor.sourceActive == active else { return nil }
        let k = active.count
        guard oldFactor.sourceRows.count == k, oldFactor.sourceRHS.count == k,
              oldFactor.lowerFactor.count == k, oldFactor.pivotBounds.count == k,
              oldFactor.sourceRows.allSatisfy({ $0.count == dimension }),
              oldFactor.lowerFactor.allSatisfy({ $0.count == k && $0.allSatisfy({ $0.isValid }) }),
              oldFactor.pivotBounds.allSatisfy({ $0.isValid && $0.lo > 0 }),
              oldFactor.minimumPivotLower.isFinite, oldFactor.minimumPivotLower > 0 else { return nil }
        for i in 0..<k {
            guard oldFactor.sourceRHS[i].bitPattern == d[active[i]].bitPattern,
                  oldFactor.lowerFactor[i][i].lo > 0 else { return nil }
            for c in 0..<dimension {
                guard oldFactor.sourceRows[i][c].bitPattern == B[active[i]][c].bitPattern else { return nil }
            }
        }

        var unitOwners: [Int: (index: Int, row: Int, sign: Double)] = [:]
        for i in 0..<k {
            let row = active[i], support = B[row].indices.filter { B[row][$0] != 0 }
            if support.count == 1, let c = support.first, B[row][c] == 1 || B[row][c] == -1 {
                guard unitOwners[c] == nil else { return nil }
                unitOwners[c] = (i, row, B[row][c])
            }
        }
        let incomingSupport = B[incoming].indices.filter { B[incoming][$0] != 0 }
        guard !incomingSupport.isEmpty else { return nil }
        var anchors: [RestorationUnitCircuitAnchor] = []
        anchors.reserveCapacity(Swift.min(k, incomingSupport.count))
        for c in incomingSupport {
            guard let owner = unitOwners[c] else { return nil }
            let alpha = owner.sign == 1 ? B[incoming][c] : -B[incoming][c]
            // Singleton and distinct-coordinate structure proves every other
            // reconstructed component is exactly zero. +/-1 negation is exact.
            let reconstructed = owner.sign == 1 ? alpha : -alpha
            guard alpha.isFinite, alpha != 0, reconstructed.bitPattern == B[incoming][c].bitPattern else { return nil }
            anchors.append(RestorationUnitCircuitAnchor(activeIndex: owner.index, row: owner.row,
                coordinate: c, sign: owner.sign, alpha: alpha))
        }

        let L = oldFactor.lowerFactor
        var y = Array(repeating: RestorationInterval.zero, count: k)
        for i in 0..<k {
            let sum = try restorationIntervalDot(L[i], y, count: i)
            y[i] = try (RestorationInterval(d[active[i]]) - sum) / L[i][i]
        }
        var mu = Array(repeating: RestorationInterval.zero, count: k)
        for i in stride(from: k - 1, through: 0, by: -1) {
            var sum = RestorationInterval.zero
            if i + 1 < k {
                for j in (i + 1)..<k { sum = try sum + L[j][i] * mu[j] }
            }
            mu[i] = try (y[i] - sum) / L[i][i]
        }
        guard mu.allSatisfy({ $0.isValid && $0.lo >= 0 }) else { return nil }
        var contribution = RestorationInterval.zero
        for anchor in anchors {
            contribution = try contribution + RestorationInterval(anchor.alpha) * RestorationInterval(d[anchor.row])
        }
        let gap = try RestorationInterval(d[incoming]) - contribution
        guard gap.isValid, gap.lo > 0 else { return nil }
        var ratios: [RestorationInterval] = [], blockerIndices: [Int] = []
        for anchor in anchors where anchor.alpha > 0 {
            let ratio = try mu[anchor.activeIndex] / RestorationInterval(anchor.alpha)
            guard ratio.isValid, ratio.lo >= 0 else { return nil }
            ratios.append(ratio); blockerIndices.append(anchor.activeIndex)
        }
        guard !ratios.isEmpty else { return nil }
        var winner: Int?
        for i in ratios.indices {
            if ratios.indices.allSatisfy({ $0 == i || ratios[i].hi < ratios[$0].lo }) {
                guard winner == nil else { return nil }
                winner = i
            }
        }
        guard let winner else { return nil }
        let releasedIndex = blockerIndices[winner]
        return RestorationUnitCircuitCertificate(incomingRow: incoming,
            releasedActiveIndex: releasedIndex, releasedRow: active[releasedIndex], anchors: anchors,
            oldMultiplierBounds: mu, gapBounds: gap, blockerRatioBounds: ratios,
            blockerActiveIndices: blockerIndices, selectedRatio: ratios[winner],
            minimumOldPivotLower: oldFactor.minimumPivotLower)
    }
    // END additive helper-only zero-free signed-unit circuit certificate.

    // BEGIN bounded structural-exchange decision; no candidate or rank release.
    static func restorationUnitCircuitDependentDecision(
        proof: RestorationUnitCircuitCertificate, active: [Int], incoming: Int,
        dimension: Int, fullRowCount: Int
    ) -> RestorationDependentInsertion? {
        let k = active.count
        guard k > 0, k <= 128, dimension > 0, dimension <= 1024,
              fullRowCount > 0, fullRowCount <= 256, fullRowCount <= 65536 / dimension,
              active.allSatisfy({ $0 >= 0 && $0 < fullRowCount }), Set(active).count == k,
              incoming >= 0, incoming < fullRowCount, !active.contains(incoming),
              proof.incomingRow == incoming, active.indices.contains(proof.releasedActiveIndex),
              active[proof.releasedActiveIndex] == proof.releasedRow,
              proof.oldMultiplierBounds.count == k,
              proof.oldMultiplierBounds.allSatisfy({ $0.isValid && $0.lo >= 0 }),
              proof.gapBounds.isValid, proof.gapBounds.lo > 0,
              proof.minimumOldPivotLower.isFinite, proof.minimumOldPivotLower > 0,
              !proof.anchors.isEmpty, proof.anchors.count <= k,
              Set(proof.anchors.map { $0.activeIndex }).count == proof.anchors.count,
              Set(proof.anchors.map { $0.coordinate }).count == proof.anchors.count,
              proof.anchors.allSatisfy({
                  active.indices.contains($0.activeIndex) && active[$0.activeIndex] == $0.row
                    && $0.coordinate >= 0 && $0.coordinate < dimension
                    && ($0.sign == 1 || $0.sign == -1) && $0.alpha.isFinite && $0.alpha != 0
              }) else { return nil }
        let blockers = proof.anchors.filter { $0.alpha > 0 }
        guard !blockers.isEmpty, proof.blockerActiveIndices == blockers.map({ $0.activeIndex }),
              proof.blockerRatioBounds.count == blockers.count,
              proof.blockerRatioBounds.allSatisfy({ $0.isValid && $0.lo >= 0 }),
              proof.selectedRatio.isValid, proof.selectedRatio.lo >= 0,
              let selected = proof.blockerActiveIndices.firstIndex(of: proof.releasedActiveIndex),
              proof.selectedRatio.lo.bitPattern == proof.blockerRatioBounds[selected].lo.bitPattern,
              proof.selectedRatio.hi.bitPattern == proof.blockerRatioBounds[selected].hi.bitPattern,
              proof.blockerRatioBounds.indices.allSatisfy({
                  $0 == selected || proof.selectedRatio.hi < proof.blockerRatioBounds[$0].lo
              }), let selectedAnchor = proof.anchors.firstIndex(where: { $0.activeIndex == proof.releasedActiveIndex })
        else { return nil }
        func retainedIndices(count: Int, selected: Int) -> [Int] {
            var retained = Array(0..<Swift.min(64,count))
            if selected >= 64, !retained.isEmpty { retained[retained.count - 1] = selected }
            return retained
        }
        let dualIDs = retainedIndices(count:k,selected:proof.releasedActiveIndex)
        let anchorIDs = retainedIndices(count:proof.anchors.count,selected:selectedAnchor)
        let ratioIDs = retainedIndices(count:blockers.count,selected:selected)
        let witness: [String: Any] = [
            "schema":"zero-free-unit-circuit-exchange/1", "kind":"certified_zero_free_unit_circuit_exchange",
            "certificate":"zero_free_signed_unit_anchored_circuit", "decision":"dependent_working_set_pivot",
            "incomingRow":incoming,"releasedRow":proof.releasedRow,"releasedActiveIndex":proof.releasedActiveIndex,
            "fullRowCount":fullRowCount,"dimension":dimension,"oldActiveRows":active,"oldRowCount":k,
            "sourceBindingRole":"same_successful_full_interval_schur_invocation",
            "allOldDualsComputedAndCertifiedNonnegative":true,"minimumOldPivotLower":proof.minimumOldPivotLower,
            "gapLower":proof.gapBounds.lo,"gapUpper":proof.gapBounds.hi,
            "gapLowerBits":replayBits(proof.gapBounds.lo),"gapUpperBits":replayBits(proof.gapBounds.hi),
            "blockingRatioLower":proof.selectedRatio.lo,"blockingRatioUpper":proof.selectedRatio.hi,
            "blockingRatioLowerBits":replayBits(proof.selectedRatio.lo),"blockingRatioUpperBits":replayBits(proof.selectedRatio.hi),
            "oldDualCount":proof.oldMultiplierBounds.count,"oldDualsTruncated":proof.oldMultiplierBounds.count > 64,
            "anchorCount":proof.anchors.count,"anchorsTruncated":proof.anchors.count > 64,
            "positiveBlockerCount":blockers.count,"blockerRatiosTruncated":blockers.count > 64,
            "evidenceTruncated":k > 64 || proof.anchors.count > 64 || blockers.count > 64,
            "oldDualBounds":dualIDs.map { i -> [String: Any] in
                let value = proof.oldMultiplierBounds[i]
                return ["activeIndex":i,"row":active[i],"lower":value.lo,"upper":value.hi,
                    "lowerBits":replayBits(value.lo),"upperBits":replayBits(value.hi)]
            },
            "anchors":anchorIDs.map { i -> [String: Any] in
                let a = proof.anchors[i]
                return ["activeIndex":a.activeIndex,"row":a.row,"coordinate":a.coordinate,
                    "sign":a.sign,"alpha":a.alpha,"signBits":replayBits(a.sign),"alphaBits":replayBits(a.alpha)]
            },
            "blockerRatios":ratioIDs.map { i -> [String: Any] in
                let value = proof.blockerRatioBounds[i], a = blockers[i]
                return ["activeIndex":a.activeIndex,"row":a.row,"alphaBits":replayBits(a.alpha),
                    "lower":value.lo,"upper":value.hi,"lowerBits":replayBits(value.lo),"upperBits":replayBits(value.hi)]
            }
        ]
        return RestorationDependentInsertion(reason:"dependent_working_set_pivot",
            releasedActiveIndex:proof.releasedActiveIndex,diagnostic:witness)
    }
    // END bounded structural-exchange decision.

    static func restorationFinite(_ value: Double, reason: String) throws -> Double {
        guard value.isFinite else { throw RestorationNumericalError.rejected(reason) }
        return value
    }

    /// Ordered scalar products deliberately avoid SIMD/BLAS/FMA reassociation.
    static func restorationDot(_ a: [Double], _ b: [Double]) throws -> Double {
        guard a.count == b.count else {
            throw RestorationNumericalError.rejected("invalid_shape")
        }
        var sum = 0.0
        for index in a.indices {
            let product = restorationRoundedMultiply(a[index], b[index])
            _ = try restorationFinite(product, reason: "nonfinite_arithmetic")
            sum = restorationRoundedAdd(sum, product)
            _ = try restorationFinite(sum, reason: "nonfinite_arithmetic")
        }
        return sum
    }

    static func restorationIntervalDot(
        _ a: [RestorationInterval], _ b: [RestorationInterval], count: Int
    ) throws -> RestorationInterval {
        guard count >= 0, count <= a.count, count <= b.count else {
            throw RestorationNumericalError.rejected("invalid_shape")
        }
        var sum = RestorationInterval.zero
        for index in 0..<count {
            let product = try a[index] * b[index]
            sum = try sum + product
        }
        return sum
    }

    static func restorationGamma(dimension: Int, activeCount: Int) throws -> Double {
        // Double arithmetic avoids integer overflow in the operation count.
        let twiceD = restorationRoundedMultiply(2, Double(dimension))
        let fourK = restorationRoundedMultiply(4, Double(activeCount))
        let operationCount = restorationRoundedAdd(restorationRoundedAdd(twiceD, fourK), 16)
        let unitRoundoff = 1.1102230246251565e-16 // 2^-53, NOT Double.ulpOfOne.
        let nu = restorationRoundedMultiply(operationCount, unitRoundoff)
        guard nu.isFinite, nu >= 0, nu < 1 else {
            throw RestorationNumericalError.rejected("invalid_residual_policy")
        }
        return try restorationFinite(
            restorationRoundedDivide(nu, restorationRoundedSubtract(1, nu)),
            reason: "invalid_residual_policy"
        )
    }

    static func restorationResidual(
        row: [Double], z: [Double], support: [Double], rhs: Double, gamma: Double
    ) throws -> (value: Double, allowance: Double) {
        guard row.count == z.count, support.count == z.count, support.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw RestorationNumericalError.rejected("invalid_shape")
        }
        let value = try restorationFinite(
            restorationRoundedSubtract(try restorationDot(row, z), rhs),
            reason: "nonfinite_residual"
        )
        var scale = 0.0
        for index in row.indices {
            let reconstructionScale = restorationRoundedAdd(abs(z[index]), support[index])
            let product = restorationRoundedMultiply(abs(row[index]), reconstructionScale)
            _ = try restorationFinite(product, reason: "nonfinite_residual")
            scale = restorationRoundedAdd(scale, product)
            _ = try restorationFinite(scale, reason: "nonfinite_residual")
        }
        scale = restorationRoundedAdd(scale, abs(rhs))
        _ = try restorationFinite(scale, reason: "nonfinite_residual")
        let allowance = try restorationFinite(
            restorationRoundedMultiply(gamma, scale), reason: "nonfinite_residual"
        )
        return (value, allowance)
    }

    struct RestorationCertifiedNegativeRelease {
        let activeIndex: Int
        let multiplierIntervals: [RestorationInterval]
        let unitRows: [Int]
        let remainingRows: [Int]
        let minimumReducedPivot: Double
    }

    /// Exact signed-unit coordinate elimination, followed by outward interval
    /// rank and equality-dual bounds for every active row. This returns only a
    /// uniquely most-negative working-equality index, never a candidate delta.
    /// All original inequalities remain in the caller's full row list.
    static func restorationCertifiedNegativeRelease(B: [[Double]], d: [Double]) throws
        -> RestorationCertifiedNegativeRelease? {
        let k = B.count
        guard k > 0, d.count == k, let dimension = B.first?.count, dimension > 0,
              B.allSatisfy({ $0.count == dimension && $0.allSatisfy({ $0.isFinite }) }),
              d.allSatisfy({ $0.isFinite }) else { return nil }
        var unitRows: [Int] = [], unitCoordinates: [Int] = [], remaining: [Int] = []
        var occupied = Set<Int>()
        // Arrays preserve the original active-row order. Set is membership only.
        for i in 0..<k {
            let support = B[i].indices.filter { B[i][$0] != 0 }
            if support.count == 1, let c = support.first, abs(B[i][c]) == 1 {
                guard occupied.insert(c).inserted else { return nil }
                unitRows.append(i); unitCoordinates.append(c)
            } else { remaining.append(i) }
        }
        guard !unitRows.isEmpty, !remaining.isEmpty else { return nil }
        var fixed: [RestorationInterval] = []
        for s in unitRows.indices {
            let i = unitRows[s], c = unitCoordinates[s], value = try RestorationInterval(d[i])
            if B[i][c] == 1 { fixed.append(value) } else { fixed.append(try -value) }
        }
        var free: [[RestorationInterval]] = [], rhs: [RestorationInterval] = []
        for i in remaining {
            // Projection is an exact coordinate mask, with no new normalization
            // or approximately-zero pruning of the supplied binary64 B.
            free.append(try B[i].indices.map { c in
                if occupied.contains(c) { return .zero }
                return try RestorationInterval(B[i][c])
            })
            let coefficients = try unitCoordinates.map { try RestorationInterval(B[i][$0]) }
            let contribution = try restorationIntervalDot(coefficients, fixed, count: unitRows.count)
            rhs.append(try RestorationInterval(d[i]) - contribution)
        }
        let n = remaining.count
        var gram = Array(repeating: Array(repeating: RestorationInterval.zero, count: n), count: n)
        var factor = Array(repeating: Array(repeating: RestorationInterval.zero, count: n), count: n)
        var minimumPivot = 1.0
        for i in 0..<n {
            for j in 0..<n { gram[i][j] = try restorationIntervalDot(free[i], free[j], count: dimension) }
        }
        for j in 0..<n {
            let product = try restorationIntervalDot(factor[j], factor[j], count: j)
            let pivot = try gram[j][j] - product
            guard pivot.lo > 0 else { return nil }
            factor[j][j] = try pivot.squareRoot()
            minimumPivot = Swift.min(minimumPivot, pivot.lo)
            if j + 1 < n {
                for i in (j + 1)..<n {
                    let sum = try restorationIntervalDot(factor[i], factor[j], count: j)
                    factor[i][j] = try (gram[i][j] - sum) / factor[j][j]
                }
            }
        }
        var y = Array(repeating: RestorationInterval.zero, count: n)
        for i in 0..<n {
            let sum = try restorationIntervalDot(factor[i], y, count: i)
            y[i] = try (rhs[i] - sum) / factor[i][i]
        }
        var mu = Array(repeating: RestorationInterval.zero, count: k)
        for i in stride(from: n - 1, through: 0, by: -1) {
            var sum = RestorationInterval.zero
            if i + 1 < n {
                for j in (i + 1)..<n { sum = try sum + factor[j][i] * mu[remaining[j]] }
            }
            mu[remaining[i]] = try (y[i] - sum) / factor[i][i]
        }
        for s in unitRows.indices {
            let i = unitRows[s], c = unitCoordinates[s]
            var sum = RestorationInterval.zero
            for j in remaining { sum = try sum + RestorationInterval(B[j][c]) * mu[j] }
            let numerator = try fixed[s] - sum
            if B[i][c] == 1 { mu[i] = numerator } else { mu[i] = try -numerator }
        }
        var winner: Int?
        for i in mu.indices where mu[i].hi < 0 {
            if mu.indices.allSatisfy({ $0 == i || mu[i].hi < mu[$0].lo }) {
                guard winner == nil else { return nil }
                winner = i
            }
        }
        guard let winner else { return nil } // Zero, ties and uncertain order fail closed.
        return RestorationCertifiedNegativeRelease(activeIndex: winner, multiplierIntervals: mu,
            unitRows: unitRows, remainingRows: remaining, minimumReducedPivot: minimumPivot)
    }

    /// Certifies rank of the exact supplied normalized binary64 B; solves the
    /// ordinary Cholesky system only after that certificate succeeds.
    static func restorationSchurCholesky(
        B: [[Double]], d: [Double], minCertifiedPivot: inout Double?,
        pivotFailure: ((String, Int, Double, Double) -> Void)? = nil
    ) throws -> (z: [Double], mu: [Double], support: [Double]) {
        let packet = try RestorationUnitCircuitOldFactor.schurSolve(B: B, d: d,
            minCertifiedPivot: &minCertifiedPivot, pivotFailure: pivotFailure, capture: nil)
        return (packet.z, packet.mu, packet.support)
    }

    // Diagnostics only: serialize the already-returned bounded helper report.
    // No arithmetic, context mutation, candidate reconstruction or admission grant.
    static func restorationRefinedFailureDiagnostic(report: RefinedNegativeDual.Report?) -> [String: Any] {
        func counters(_ value: BoundedDyadic.Counters) -> [String: Any] {
            ["attempts": value.attempts, "intervalOperations": value.intervalOperations,
             "tierIntervalOperations": value.tierIntervalOperations, "limbSteps": value.limbSteps,
             "liveIntervalCells": value.liveIntervalCells, "peakIntervalCells": value.peakIntervalCells,
             "peakScratchWords": value.peakScratchWords, "maxDivisionSteps": value.maxDivisionSteps]
        }
        let tiers = (report?.tiers ?? []).prefix(2).map { tier -> [String: Any] in
            ["precision": tier.precision, "refusal": tier.refusal?.rawValue as Any? ?? NSNull(),
             "kernelRefusal": tier.kernelRefusal?.rawValue as Any? ?? NSNull(), "counters": counters(tier.counters)]
        }
        let status = report == nil ? "context_unavailable"
            : (report?.certificate == nil ? "helper_refused" : "adapter_witness_validation_failed")
        return ["schema": "bounded-negative-dual-failure/1", "status": status,
            "contextScope": "one_QP_all_iterations_attempts_and_tiers", "reportAvailable": report != nil,
            "certificateAvailable": report?.certificate != nil,
            "refusal": report?.refusal?.rawValue as Any? ?? NSNull(),
            "kernelRefusal": report?.kernelRefusal?.rawValue as Any? ?? NSNull(),
            "tierCount": report?.tiers.count as Any? ?? NSNull(),
            "tiersTruncated": report.map { $0.tiers.count > 2 } as Any? ?? NSNull(), "tiers": tiers,
            "counters": report.map { counters($0.counters) } as Any? ?? NSNull(),
            "chargedArraySteps": report?.chargedArraySteps as Any? ?? NSNull(),
            "minimumObservedEndpointExponent": report?.minimumObservedEndpointExponent as Any? ?? NSNull(),
            "maximumObservedEndpointExponent": report?.maximumObservedEndpointExponent as Any? ?? NSNull()]
    }

    /// min 1/2 sum_i mass_i * |delta_i|^2, subject to every row g*delta >= rhs.
    /// No diagonal jitter, pseudoinverse, equality pressure row, or model mutation.
    static func solveRestorationQP(masses workingMasses: [Double], rows: [RestorationRow],
        profile: OwnedLocalContactQPProfile? = nil) -> RestorationQPResult {
        var localWork = profile.map { _ in OwnedLocalContactQPWork() }
        var passes = 0
        var minimumPivot: Double?
        var rankDiagnostic: [String: Any]?
        var dependentDecisions: [[String: Any]] = []
        var dependentDecisionsDropped = 0
        var dependentPivots = 0
        var rankReleaseCount = 0
        var rankReleases: [[String: Any]] = []
        var rankReleasesDropped = 0
        let aggregateTicket:OwnedLocalContactSolveTicket?
        if case .aggregateLocalContact(let ticket)? = profile {aggregateTicket=ticket} else {aggregateTicket=nil}
        var aggregateClaimed=false
        func finalizeAggregate(_ result:RestorationQPResult)->RestorationQPResult {
            guard let ticket=aggregateTicket,aggregateClaimed else {return result}
            aggregateClaimed=false
            guard let work=localWork,ticket.finish(work,succeeded:result.delta != nil) else {
                return RestorationQPResult(delta:nil,reason:"local_contact_qp_reconciliation",pivots:passes,
                    minCertifiedPivot:minimumPivot,localContactWork:localWork)
            }
            return result
        }
        func failure(_ reason: String) -> RestorationQPResult {
            finalizeAggregate(RestorationQPResult(delta: nil, reason: reason, pivots: passes, minCertifiedPivot: minimumPivot,
                                rankDiagnostic: rankDiagnostic, dependentDecisions: dependentDecisions,
                                dependentDecisionsDropped: dependentDecisionsDropped, dependentPivots: dependentPivots,
                                rankReleaseCount: rankReleaseCount, rankReleases: rankReleases,
                                rankReleasesDropped: rankReleasesDropped, localContactWork: localWork))
        }
        if let ticket=aggregateTicket {
            // Bounded integer shapes precede the debit; no mass/row floating work does.
            guard ticket.claim(massCount:workingMasses.count,rows:rows) else {
                return failure("local_contact_qp_ticket")
            }
            aggregateClaimed=true
            let dimension=2*workingMasses.count
            let ordinary=4*rows.count*dimension+2*rows.count+workingMasses.count+dimension+8
            guard ticket.predebit(ordinary:ordinary,intervals:0,singletons:0) else {
                return failure("local_contact_qp_work_capacity")
            }
            localWork!.ordinaryArithmetic=ordinary
        } else {
        if profile != nil {
            guard (1...12).contains(workingMasses.count), (0...16).contains(rows.count) else {
                return failure("local_contact_qp_capacity")
            }
            // Fixed operation graph reservation, not an instruction/time counter.
            let dimension=2*workingMasses.count
            localWork!.ordinaryArithmetic=4*rows.count*dimension+2*rows.count+workingMasses.count+dimension+8
        }
        }
        guard restorationFloatingPointSupported() else { return failure("unsupported_floating_point_mode") }
        guard !workingMasses.isEmpty, workingMasses.count <= Int.max / 2,
              workingMasses.allSatisfy({ $0.isFinite && $0 > 0 }),
              rows.allSatisfy({ row in
                  row.coefficients.count == workingMasses.count && row.rhs.isFinite &&
                  row.coefficients.allSatisfy({ $0.x.isFinite && $0.y.isFinite })
              }) else { return failure("invalid_input") }
        do {
            let dimension = workingMasses.count * 2
            var squareRootMasses: [Double] = []
            squareRootMasses.reserveCapacity(dimension)
            for mass in workingMasses {
                let root = restorationRoundedSquareRoot(mass)
                guard root.isFinite, root > 0 else { return failure("invalid_mass") }
                squareRootMasses.append(root)
                squareRootMasses.append(root)
            }
            var B: [[Double]] = []
            var d: [Double] = []
            for row in rows {
                var raw: [Double] = []
                raw.reserveCapacity(dimension)
                for i in workingMasses.indices {
                    raw.append(try restorationFinite(
                        restorationRoundedDivide(row.coefficients[i].x, squareRootMasses[2 * i]),
                        reason: "degenerate_row"
                    ))
                    raw.append(try restorationFinite(
                        restorationRoundedDivide(row.coefficients[i].y, squareRootMasses[2 * i + 1]),
                        reason: "degenerate_row"
                    ))
                }
                let squaredNorm = try restorationDot(raw, raw)
                let norm = restorationRoundedSquareRoot(squaredNorm)
                guard norm.isFinite, norm > 0 else { return failure("degenerate_row") }
                B.append(try raw.map { value in
                    try restorationFinite(restorationRoundedDivide(value, norm), reason: "degenerate_row")
                })
                d.append(try restorationFinite(
                    restorationRoundedDivide(row.rhs, norm), reason: "degenerate_row"
                ))
            }

            // One bounded refinement Context belongs to this whole QP. It
            // survives every active-set iteration, attempt, and precision tier.
            // Created on the first rank failure that needs it, not for every QP.
            lazy var refinedDualContext: BoundedDyadic.Context? = profile == nil ? (try? BoundedDyadic.Context()) : nil
            var active: [Int] = []
            for iteration in 0..<(profile == nil ? 128 : 8) {
                passes = iteration + 1
                if let ticket=aggregateTicket {
                    let k=active.count, d=dimension, r=rows.count
                    guard k<=iteration, k<=7 else {return failure("local_contact_qp_active_capacity")}
                    let triangular=(k*k*k-k)/6
                    var ordinary=r*(7*d+4)+8+r,intervals=0,singletons=0
                    if k>0 {
                        ordinary += 2*k*k*d+2*triangular+3*k*k+8*k+11*k*d+8
                        intervals=2*k*k*d+2*triangular+k*k+k
                        singletons=k*d
                    }
                    // Atomic shared debit before z/support, Schur, residuals or reconstruction.
                    guard ticket.predebit(ordinary:ordinary,intervals:intervals,singletons:singletons) else {
                        return failure("local_contact_qp_work_capacity")
                    }
                    localWork!.ordinaryArithmetic += ordinary
                    localWork!.intervalExpressions += intervals
                    localWork!.intervalSingletons += singletons
                    if k>0 {localWork!.schurCalls += 1}
                    localWork!.maximumActiveRows=Swift.max(localWork!.maximumActiveRows,k)
                    localWork!.pivots=passes
                } else {
                if profile != nil {
                    let k=active.count, d=dimension, r=rows.count
                    guard k<=iteration, k<=7 else {return failure("local_contact_qp_active_capacity")}
                    let triangular=(k*k*k-k)/6
                    localWork!.ordinaryArithmetic += r*(7*d+4)+8+r
                    if k>0 {
                        localWork!.ordinaryArithmetic += 2*k*k*d+2*triangular+3*k*k+8*k+11*k*d+8
                        localWork!.intervalExpressions += 2*k*k*d+2*triangular+k*k+k
                        localWork!.intervalSingletons += k*d
                        localWork!.schurCalls += 1
                    }
                    localWork!.maximumActiveRows=Swift.max(localWork!.maximumActiveRows,k)
                    localWork!.pivots=passes
                    guard localWork!.ordinaryArithmetic<=50000, localWork!.intervalExpressions<=10000,
                          localWork!.intervalSingletons<=1024 else {return failure("local_contact_qp_work_capacity")}
                }
                }
                var oldCircuitFactor: RestorationUnitCircuitOldFactor? = nil
                var z = Array(repeating: 0.0, count: dimension)
                var support = Array(repeating: 0.0, count: dimension)
                var positiveReactionRows: [Int] = []
                var diagnosticMultipliers: [Double] = []
                if !active.isEmpty {
                    let solution: (z: [Double], mu: [Double], support: [Double])
                    do {
                        if profile != nil {
                            solution = try restorationSchurCholesky(B:active.map {B[$0]},d:active.map {d[$0]},
                                minCertifiedPivot:&minimumPivot)
                        } else {
                        let packet = try RestorationUnitCircuitOldFactor.schurSolve(
                        B: active.map { B[$0] }, d: active.map { d[$0] }, minCertifiedPivot: &minimumPivot,
                        pivotFailure: { phase, index, lower, upper in
                            // Diagnostics only: preserve the exact rejected pivot and
                            // bounded active-row provenance, with no rank-policy change.
                            var retained = Array(0..<Swift.min(64, active.count))
                            if index >= 64 { retained[retained.count - 1] = index }
                            rankDiagnostic = ["phase": phase, "pivotIndex": index,
                                "lower": lower.isFinite ? lower as Any : NSNull(),
                                "upper": upper.isFinite ? upper as Any : NSNull(),
                                "activeSetIteration": passes, "activeRowCount": active.count,
                                "rowCount": rows.count, "dimension": dimension,
                                "activeRowsTruncated": active.count > 64,
                                "activeRows": retained.map { k -> [String: Any] in
                                    let r = active[k]
                                    let nonzero = B[r].indices.filter { B[r][$0] != 0 }
                                    return ["activeIndex": k, "index": r, "name": rows[r].name,
                                        "normalizedRHS": d[r], "nonzeroCount": nonzero.count,
                                        "coefficientsTruncated": nonzero.count > 64,
                                        "normalizedCoefficients": nonzero.prefix(64).map { j -> [String: Any] in
                                            ["component": j, "value": B[r][j]]
                                        }]
                                }]
                        }
                    , capture: RestorationUnitCircuitCaptureRequest(fullRowCount: B.count, dimension: dimension, sourceActive: active))
                        solution = (packet.z, packet.mu, packet.support)
                        oldCircuitFactor = packet.unitCircuitFactor
                        }
                    } catch let error as RestorationNumericalError {
                        if profile != nil {throw error}
                        // Both failures discard the ordinary solution. Only the independent
                        // exact-input certificate below may choose a working-equality release.
                        guard error.reason == "rank_unresolved" || error.reason == "backward_residual_unresolved" else { throw error }
                        // The unchanged inexpensive proof remains first.
                        var release = try? restorationCertifiedNegativeRelease(
                            B: active.map { B[$0] }, d: active.map { d[$0] })
                        var refinementMetadata: [String: Any]? = nil
                        var refinementReport: RefinedNegativeDual.Report? = nil
                        if release == nil, let context = refinedDualContext {
                            let report = RefinedNegativeDual.certify(
                                B: active.map { B[$0] }, d: active.map { d[$0] }, context: context)
                            refinementReport = report
                            if let proof = report.certificate,
                               proof.activeIndex >= 0, proof.activeIndex < active.count,
                               proof.multiplierBounds.count == active.count,
                               proof.unitRows.count + proof.remainingRows.count == active.count,
                               !proof.remainingRows.isEmpty,
                               proof.reducedPivotBounds.count == proof.remainingRows.count,
                               proof.multiplierBounds.allSatisfy({
                                   $0.lower.isFinite && $0.upper.isFinite && $0.lower <= $0.upper
                               }),
                               proof.reducedPivotBounds.allSatisfy({
                                   $0.lower.isFinite && $0.upper.isFinite && $0.lower > 0 && $0.lower <= $0.upper
                               }),
                               proof.multiplierBounds[proof.activeIndex].upper < 0,
                               proof.multiplierBounds.indices.allSatisfy({
                                   $0 == proof.activeIndex || proof.multiplierBounds[proof.activeIndex].upper
                                       < proof.multiplierBounds[$0].lower
                               }),
                               let intervals = try? proof.multiplierBounds.map({
                                   try RestorationInterval($0.lower, $0.upper)
                               }), let minimumReducedPivot = proof.reducedPivotBounds.map({ $0.lower }).min() {
                                release = RestorationCertifiedNegativeRelease(activeIndex: proof.activeIndex,
                                    multiplierIntervals: intervals, unitRows: proof.unitRows,
                                    remainingRows: proof.remainingRows, minimumReducedPivot: minimumReducedPivot)
                                refinementMetadata = ["precision": proof.precision,
                                    "contextScope": "one_QP_all_iterations_attempts_and_tiers",
                                    "attempts": report.counters.attempts,
                                    "liveIntervalCells": report.counters.liveIntervalCells,
                                    "intervalOperations": report.counters.intervalOperations,
                                    "tierIntervalOperations": report.counters.tierIntervalOperations,
                                    "limbSteps": report.counters.limbSteps,
                                    "peakIntervalCells": report.counters.peakIntervalCells,
                                    "peakScratchWords": report.counters.peakScratchWords,
                                    "maxDivisionSteps": report.counters.maxDivisionSteps,
                                    "chargedArraySteps": report.chargedArraySteps,
                                    "minimumObservedEndpointExponent": report.minimumObservedEndpointExponent as Any? ?? NSNull(),
                                    "maximumObservedEndpointExponent": report.maximumObservedEndpointExponent as Any? ?? NSNull(),
                                    "reducedPivotBounds": proof.reducedPivotBounds.indices.map { i -> [String: Any] in
                                        ["activeIndex": proof.remainingRows[i],
                                         "lower": proof.reducedPivotBounds[i].lower,
                                         "upper": proof.reducedPivotBounds[i].upper]
                                    }]
                            }
                        }
                        // Every unavailable, malformed, exhausted, or uncertain
                        // refined proof preserves this exact original numerical error.
                        guard let release else {
                            var diagnostic = rankDiagnostic ?? ["originalPivotDiagnosticAvailable": false]
                            diagnostic["boundedRefinementFailure"] = restorationRefinedFailureDiagnostic(report: refinementReport)
                            rankDiagnostic = diagnostic
                            throw error
                        }
                        let released = active[release.activeIndex]
                        let winner = release.multiplierIntervals[release.activeIndex]
                        let otherLower = release.multiplierIntervals.indices.filter { $0 != release.activeIndex }
                            .map { release.multiplierIntervals[$0].lo }.min()!
                        var witness: [String: Any] = ["kind": "independent_certified_negative_dual_release",
                            "activeSetIteration": passes, "activeRowCount": active.count,
                            "releasedActiveIndex": release.activeIndex, "releasedRowIndex": released,
                            "releasedName": rows[released].name, "winnerLower": winner.lo, "winnerUpper": winner.hi,
                            "minimumOtherLower": otherLower, "unitRowCount": release.unitRows.count,
                            "remainingRowCount": release.remainingRows.count,
                            "minimumReducedPivot": release.minimumReducedPivot,
                            "originalPivotFailure": rankDiagnostic.map { $0 as Any } ?? NSNull(),
                            "multiplierIntervalsTruncated": active.count > 64]
                        if error.reason == "backward_residual_unresolved" {
                            witness["originalNumericalFailureReason"] = error.reason
                        }
                        if let refinementMetadata { witness["boundedRefinement"] = refinementMetadata }
                        var retained = Array(0..<Swift.min(64, active.count))
                        if release.activeIndex >= 64 { retained[retained.count - 1] = release.activeIndex }
                        witness["multiplierIntervals"] = retained.map { i -> [String: Any] in
                            ["activeIndex": i, "rowIndex": active[i], "name": rows[active[i]].name,
                             "lower": release.multiplierIntervals[i].lo, "upper": release.multiplierIntervals[i].hi]
                        }
                        rankReleaseCount += 1; rankReleases.append(witness)
                        if rankReleases.count > 4 { rankReleases.remove(at: 1); rankReleasesDropped += 1 }
                        minimumPivot = Swift.min(minimumPivot ?? release.minimumReducedPivot, release.minimumReducedPivot)
                        rankDiagnostic = nil // The resolved failure is preserved only in its release witness.
                        oldCircuitFactor = nil // Invalidate BEFORE every working-set mutation.
                        active.remove(at: release.activeIndex)
                        // Consume this existing active-set iteration. No candidate
                        // delta comes from the unresolved ordinary factorization.
                        // The released inequality remains in B/d and all full-list checks.
                        continue
                    }
                    z = solution.z; support = solution.support
                    if profile == nil && diagnosticTerminalReplayHook != nil { diagnosticMultipliers = solution.mu }
                    if profile == nil {positiveReactionRows = active.indices.filter { solution.mu[$0] > 0 }.map { active[$0] }}
                    // Strictly negative multiplier removal; stable first-index tie.
                    var minimumIndex = 0
                    for i in solution.mu.indices where solution.mu[i] < solution.mu[minimumIndex] {
                        minimumIndex = i
                    }
                    if solution.mu[minimumIndex] < 0 {
                        oldCircuitFactor = nil // Invalidate BEFORE every working-set mutation.
                        active.remove(at: minimumIndex)
                        continue
                    }
                }
                let gamma = try restorationGamma(dimension: dimension, activeCount: active.count)
                // Compute and validate residuals for every row, including active
                // rows, before selecting from inactive rows (as in Python B@z-d).
                var residuals: [(value: Double, allowance: Double)] = []
                residuals.reserveCapacity(rows.count)
                for i in rows.indices {
                    residuals.append(try restorationResidual(row: B[i], z: z, support: support, rhs: d[i], gamma: gamma))
                }
                let activeSet = Set(active)
                var worst: Int?
                var worstScore = 0.0
                var worstValue = 0.0
                var worstAllowance = 0.0
                // Same reviewed selection as Python: minimize residual + allowance
                // among ALL inactive rows, then test that row against -allowance.
                for i in rows.indices where !activeSet.contains(i) {
                    let residual = residuals[i]
                    let score = try restorationFinite(
                        restorationRoundedAdd(residual.value, residual.allowance), reason: "nonfinite_residual"
                    )
                    if worst == nil || score < worstScore {
                        worst = i
                        worstScore = score
                        worstValue = residual.value
                        worstAllowance = residual.allowance
                    }
                }
                if worst == nil || worstValue >= -worstAllowance {
                    var delta: [Vector2] = []
                    delta.reserveCapacity(workingMasses.count)
                    for i in workingMasses.indices {
                        let x = try restorationFinite(
                            restorationRoundedDivide(z[2 * i], squareRootMasses[2 * i]),
                            reason: "nonfinite_solution"
                        )
                        let y = try restorationFinite(
                            restorationRoundedDivide(z[2 * i + 1], squareRootMasses[2 * i + 1]),
                            reason: "nonfinite_solution"
                        )
                        delta.append(Vector2(x: x, y: y))
                    }
                    return finalizeAggregate(RestorationQPResult(
                        delta: delta, reason: "solved", pivots: passes, minCertifiedPivot: minimumPivot,
                        positiveReactionRows: positiveReactionRows, dependentDecisions: dependentDecisions,
                        dependentDecisionsDropped: dependentDecisionsDropped, dependentPivots: dependentPivots,
                        rankReleaseCount: rankReleaseCount, rankReleases: rankReleases,
                        rankReleasesDropped: rankReleasesDropped,
                        diagnosticSelection: profile != nil || diagnosticTerminalReplayHook == nil ? nil : replayQPSelection(
                            B: B, d: d, active: active, mu: diagnosticMultipliers,
                            z: z, support: support, residuals: residuals),
                        localContactWork:localWork
                    ))
                }
                if let index = worst {
                    if profile != nil {
                        // Cold start, exactly one append, and no dependency/refinement path.
                        active.append(index)
                        continue
                    }
                    var insertion = try restorationDependentInsertion(B: B, d: d, active: active, incoming: index)
                    if insertion == nil {
                        insertion = try restorationAnchoredBlockInsertion(B: B, d: d, active: active, incoming: index)
                    }
                    if insertion == nil, let factor = oldCircuitFactor,
                       factor.capturedFullRowCount == B.count, factor.capturedDimension == dimension,
                       let proof = try? restorationZeroFreeUnitCircuitInsertion(
                           B: B, d: d, active: active, incoming: index, oldFactor: factor) {
                        insertion = restorationUnitCircuitDependentDecision(proof: proof, active: active,
                            incoming: index, dimension: dimension, fullRowCount: B.count)
                    }
                    if let decision = insertion {
                        var witness = decision.diagnostic
                        witness["activeSetIteration"] = passes
                        witness["incomingName"] = rows[index].name
                        if let released = decision.releasedActiveIndex { witness["releasedName"] = rows[active[released]].name }
                        dependentDecisions.append(witness)
                        if dependentDecisions.count > 4 { dependentDecisions.remove(at: 1); dependentDecisionsDropped += 1 }
                        if let released = decision.releasedActiveIndex {
                            oldCircuitFactor = nil // Invalidate BEFORE every working-set mutation.
                            active.remove(at: released)
                            dependentPivots += 1
                        } else if decision.reason == "dependent_inequality_infeasible" {
                            return failure(decision.reason)
                        }
                        // A certified structural dependency with ambiguous gap
                        // or ratio retains the old append/factor/reject path.
                    }
                    // Unsupported structure uses the unchanged ordinary path.
                    // A released row remains present in every inactive-row check.
                    oldCircuitFactor = nil // Invalidate BEFORE every working-set mutation.
                    active.append(index)
                }
            }
            return failure("qp_budget")
        } catch let error as RestorationNumericalError {
            return failure(error.reason)
        } catch {
            return failure("numerical_unresolved")
        }
    }

    /// Temporary default-off experiment. Logical value counts are not Array capacity or RSS.
    struct OwnedLocalContactDistribution {
        let componentCount:Int,vertices:Int,rows:Int,denseVector2Cells:Int,pairsUpper:Int
        let ordinaryArithmetic:Int,intervalExpressions:Int,intervalSingletons:Int
        let traceScalars:Int,doubleValues:Int,intervalValues:Int
    }
    static func ownedLocalContactDistribution(vertexCounts:[Int],rowCounts:[Int]) throws -> OwnedLocalContactDistribution {
        guard (1...2).contains(vertexCounts.count),rowCounts.count==vertexCounts.count,
              vertexCounts.allSatisfy({(1...24).contains($0)}),rowCounts.allSatisfy({(0...28).contains($0)}) else {
            throw OwnedLocalContactFailure("distribution_shape")
        }
        func add(_ a:Int,_ b:Int) throws -> Int {
            let (v,overflow)=a.addingReportingOverflow(b)
            guard !overflow else {throw OwnedLocalContactFailure("distribution_overflow")};return v
        }
        func mul(_ a:Int,_ b:Int) throws -> Int {
            let (v,overflow)=a.multipliedReportingOverflow(by:b)
            guard !overflow else {throw OwnedLocalContactFailure("distribution_overflow")};return v
        }
        func sum(_ values:Int...) throws -> Int {
            var result=0;for value in values {result=try add(result,value)};return result
        }
        var vertices=0,rows=0,cells=0,pairs=0,ordinary=0,intervals=0,singletons=0
        for c in vertexCounts.indices {
            let n=vertexCounts[c],r=rowCounts[c],d=try mul(2,n)
            vertices=try add(vertices,n);rows=try add(rows,r)
            cells=try add(cells,mul(n,r));pairs=try add(pairs,r/4)
            var a=try sum(mul(mul(4,r),d),mul(2,r),n,d,8),e=0,t=0
            for iteration in 0..<8 {
                let k=Swift.min(iteration,r),kk=try mul(k,k)
                // k is 0...7, so this exact subtraction cannot underflow.
                let tri=try (mul(kk,k)-k)/6
                a=try sum(a,mul(r,sum(mul(7,d),4)),8,r)
                if k>0 {
                    a=try sum(a,mul(mul(2,kk),d),mul(2,tri),mul(3,kk),mul(8,k),mul(mul(11,k),d),8)
                    e=try sum(e,mul(mul(2,kk),d),mul(2,tri),kk,k)
                    t=try add(t,mul(k,d))
                }
            }
            ordinary=try add(ordinary,a);intervals=try add(intervals,e);singletons=try add(singletons,t)
        }
        guard vertices<=24,rows<=56,cells<=672,pairs<=14 else {throw OwnedLocalContactFailure("distribution_shape")}
        let trace=try sum(160,mul(40,vertexCounts.count),mul(16,vertices),mul(28,rows),mul(8,pairs))
        var doubles=0,intervalValues=0
        for c in vertexCounts.indices {
            let n=vertexCounts[c],r=rowCounts[c]
            let current=try sum(mul(2,cells),mul(3,vertices),mul(mul(2,n),add(r,14)),mul(4,r),119,
                mul(6,rows),mul(mul(2,n),r),14,mul(2,n),128)
            doubles=Swift.max(doubles,current)
            intervalValues=Swift.max(intervalValues,try sum(mul(16,n),128))
        }
        guard ordinary<=100000,intervals<=20000,singletons<=2048 else {throw OwnedLocalContactFailure("distribution_qp_work")}
        guard trace<=2048 else {throw OwnedLocalContactFailure("distribution_trace")}
        guard doubles<=4096 else {throw OwnedLocalContactFailure("distribution_double_values")}
        guard intervalValues<=512 else {throw OwnedLocalContactFailure("distribution_interval_values")}
        return OwnedLocalContactDistribution(componentCount:vertexCounts.count,vertices:vertices,rows:rows,
            denseVector2Cells:cells,pairsUpper:pairs,ordinaryArithmetic:ordinary,intervalExpressions:intervals,
            intervalSingletons:singletons,traceScalars:trace,doubleValues:doubles,intervalValues:intervalValues)
    }
    /// The rounded r3 vector is separate from ordinary-normal and collection work.
    /// A token belongs to the SAME terminal budget; neither refusal nor a caller can reset it.
    final class OwnedLocalContactReservation {
        enum Kernel:Int,CaseIterable {
            case bindingSnapshotVertexVisits,canonicalIDVertexVisits,historyClosureEntryVisits,seedEndpointVisits
            case haloInsertions,incidentEdgeBuilds,localUnorderedPairSlots,strictBranchKernels,capFactAcquisitions
            case boundaryPathSearchVertexEdgeVisits,capPathEdgeVisits,variableBoxKernels,globalBoxAssemblyVisits
            case endpointEnvelopeInternalVertexVisits,rowMarginAndAssemblyKernels,denseCoefficientInitializationCells
            case compactMassPackVisits,reconstructionAndCopyVisits,boxContainmentVertexVisits
            case centeredFloatInternalVertexVisits,exactMidpointKernels,coordinateDifferenceKernels
            case strictRepresentedRowKernels,sourceCapPostcheckKernels,correctionDistanceKernels
            case genuinePlanePostcheckKernels,boundedScalarTraceExports,stableInsertionComparatorLimit
            case strictBranchScreeningKernels,representedRelevanceRowKernels,baseContainmentVertexVisits
        }
        static let kernelLimits=[2048,1536,3456,32,48,48,1128,14,48,72,288,24,256,2560,56,672,24,280,256,2560,2,512,112,48,512,512,2048,57,1128,4512,256]
        static let rounded=[100000,20000,2048,32768,65536,2048]
        let budget:ObjectIdentifier
        private(set) var used=Array(repeating:0,count:31)
        private(set) var authorityCalls=0,authorityVisits=0,massVisits=0,solveCalls=0
        private(set) var qpOrdinary=0,qpIntervals=0,qpSingletons=0
        fileprivate init(budget:RestorationWorkBudget) {self.budget=ObjectIdentifier(budget)}
        private(set) var aggregate24Enabled=false
        private var aggregateShapes:[(vertices:Int,rows:Int)]?=nil
        private var aggregateNextComponent=0,aggregateStopped=false
        fileprivate private(set) var aggregateActiveComponent:Int?=nil
        func enableAggregate24() throws {
            guard !aggregate24Enabled,solveCalls==0,aggregateShapes==nil else {
                throw OwnedLocalContactFailure("aggregate_enable")
            }
            // Existing charges, if any, remain owned by this SAME fixed-limit token.
            aggregate24Enabled=true
        }
        func freezeAggregateComponents(vertexCounts:[Int],rowCounts:[Int]) throws {
            guard aggregate24Enabled,aggregateShapes==nil,solveCalls==0 else {
                throw OwnedLocalContactFailure("aggregate_shape")
            }
            // Scalar-only checked admission precedes every production dense allocation.
            _ = try SoftBalloon.ownedLocalContactDistribution(vertexCounts:vertexCounts,rowCounts:rowCounts)
            aggregateShapes=zip(vertexCounts,rowCounts).map{(vertices:$0.0,rows:$0.1)}
        }
        private var resourceDenseRows=[0,0]
        fileprivate func beginResourceDenseRow(component:Int,vertices:Int) throws {
            guard aggregate24Enabled,solveCalls==0,let shapes=aggregateShapes,
                  shapes.indices.contains(component),shapes[component].vertices==vertices,
                  resourceDenseRows[component]<shapes[component].rows else {
                throw OwnedLocalContactFailure("resource_dense_order")
            }
            // Successful predebits survive all later refusals; there is no reset.
            try spend(.denseCoefficientInitializationCells,vertices)
            resourceDenseRows[component]+=1
        }
        func beginAggregateSolve(component:Int) throws -> OwnedLocalContactSolveTicket {
            guard aggregate24Enabled,!aggregateStopped,aggregateActiveComponent==nil,
                  let shapes=aggregateShapes,shapes.indices.contains(component),
                  component==aggregateNextComponent,solveCalls<2 else {throw OwnedLocalContactFailure("aggregate_solve_order")}
            let shape=shapes[component]
            let ticket=OwnedLocalContactSolveTicket(owner:self,component:component,vertices:shape.vertices,rows:shape.rows)
            aggregateActiveComponent=component;solveCalls+=1
            return ticket
        }
        fileprivate func predebitAggregate(ordinary:Int,intervals:Int,singletons:Int)->Bool {
            // Validate all nonnegative deltas and remaining allowances BEFORE any mutation.
            guard aggregate24Enabled,!aggregateStopped,aggregateActiveComponent != nil,
                  ordinary>=0,intervals>=0,singletons>=0,
                  ordinary<=100000-qpOrdinary,intervals<=20000-qpIntervals,singletons<=2048-qpSingletons else {return false}
            qpOrdinary+=ordinary;qpIntervals+=intervals;qpSingletons+=singletons
            return true
        }
        fileprivate func finishAggregate(component:Int,succeeded:Bool) {
            guard aggregateActiveComponent==component else {aggregateStopped=true;return}
            aggregateActiveComponent=nil
            if succeeded {aggregateNextComponent+=1} else {aggregateStopped=true}
        }
        func spend(_ kernel:Kernel,_ count:Int=1) throws {
            let k=kernel.rawValue
            guard count>=0 else {throw OwnedLocalContactFailure("negative_work")}
            let (next,overflow)=used[k].addingReportingOverflow(count)
            guard !overflow,next<=Self.kernelLimits[k] else {throw OwnedLocalContactFailure("work_\(kernel)")}
            used[k]=next
        }
        func authority(vertices:Int,history:Int,features:Int,regions:Int) throws {
            guard (3...256).contains(vertices),(0...128).contains(history),(0...512).contains(features),
                  (0...8).contains(regions),authorityCalls<2 else {throw OwnedLocalContactFailure("authority_capacity")}
            let count=64*vertices+32*history+4*features+1024
            guard authorityVisits<=65536-count else {throw OwnedLocalContactFailure("authority_work")}
            authorityVisits+=count;authorityCalls+=1
        }
        func mass(_ count:Int) throws {
            guard count>=0,count<=2048,massVisits<=2048-count else {throw OwnedLocalContactFailure("mass_work")}
            massVisits+=count
        }
        func beginSolve() throws {
            guard !aggregate24Enabled else {throw OwnedLocalContactFailure("aggregate_requires_ticket")}
            guard solveCalls<2 else {throw OwnedLocalContactFailure("solve_count")};solveCalls+=1
        }
        func consume(_ work:OwnedLocalContactQPWork) throws {
            guard !aggregate24Enabled else {throw OwnedLocalContactFailure("aggregate_no_postconsume")}
            guard work.ordinaryArithmetic>=0,work.intervalExpressions>=0,work.intervalSingletons>=0,
                  qpOrdinary<=100000-work.ordinaryArithmetic,qpIntervals<=20000-work.intervalExpressions,
                  qpSingletons<=2048-work.intervalSingletons else {throw OwnedLocalContactFailure("qp_work")}
            qpOrdinary+=work.ordinaryArithmetic;qpIntervals+=work.intervalExpressions;qpSingletons+=work.intervalSingletons
        }
    }
    struct OwnedLocalContactFailure:Error,CustomStringConvertible {
        let reason:String
        init(_ reason:String) {self.reason=reason}
        var description:String {reason}
    }
    /// Bounded value-only support seam. No geometry, owner or motion authority.
    struct OwnedLocalContactSupport {
        let vertexCount:Int
        private(set) var groups=[Set<Int>]()
        init(vertexCount:Int) {self.vertexCount=vertexCount}
        private(set) var aggregate24=false
        init(vertexCount:Int,aggregate24:Bool) {self.vertexCount=vertexCount;self.aggregate24=aggregate24}
        private func aggregateCount() throws -> Int {
            guard (3...256).contains(vertexCount),groups.count<=2 else {throw OwnedLocalContactFailure("aggregate_support_shape")}
            var count=0
            // Members are private: empty initialization plus validated add/merge
            // preserve range/disjointness. Read <=2 counts; never rescan all members.
            for group in groups {
                guard !group.isEmpty,group.count<=24 else {throw OwnedLocalContactFailure("aggregate_support_shape")}
                count+=group.count
            }
            guard count<=24 else {throw OwnedLocalContactFailure("vertex_capacity")}
            return count
        }
        mutating func canonicalizeGroups(work:OwnedLocalContactReservation) throws {
            if aggregate24 {_ = try aggregateCount()}
            if groups.count==2 {
                try work.spend(.stableInsertionComparatorLimit,groups[0].count+groups[1].count-1)
                if groups[0].min()!>groups[1].min()! {groups.swapAt(0,1)}
            }
        }
        mutating func add(_ ids:[Int],onlyIfTouching:Bool) throws -> Bool {
            guard (3...256).contains(vertexCount),(1...4).contains(ids.count),
                  ids.allSatisfy({(0..<vertexCount).contains($0)}) else {throw OwnedLocalContactFailure("support_index")}
            let aggregateExisting:Int
            if aggregate24 {aggregateExisting=try aggregateCount()} else {aggregateExisting=0}
            var touched=[Int]()
            for c in groups.indices {if ids.contains(where:{groups[c].contains($0)}) {touched.append(c)}}
            if touched.isEmpty && onlyIfTouching {return false}
            guard !touched.isEmpty || groups.count<2 else {throw OwnedLocalContactFailure("component_capacity")}
            var count=0,new=Set<Int>()
            for c in touched {count+=groups[c].count}
            for id in ids where !touched.contains(where:{groups[$0].contains(id)}) {new.insert(id)}
            if aggregate24 {
                // Include untouched components BEFORE append/merge/union. Failure is atomic.
                guard aggregateExisting+new.count<=24 else {throw OwnedLocalContactFailure("vertex_capacity")}
            } else {
            guard count+new.count<=12 else {throw OwnedLocalContactFailure("vertex_capacity")}
            }
            let c=touched.first ?? groups.count
            if touched.isEmpty {groups.append([])}
            if touched.count==2 {groups[c].formUnion(groups[touched[1]]);groups.remove(at:touched[1])}
            groups[c].formUnion(new)
            return !new.isEmpty || touched.count != 1
        }
        mutating func mergeTouching(_ ids:[Int]) throws {
            guard (1...4).contains(ids.count),ids.allSatisfy({(0..<vertexCount).contains($0)}) else {
                throw OwnedLocalContactFailure("merge_scope")
            }
            let aggregateExisting:Int
            if aggregate24 {aggregateExisting=try aggregateCount()} else {aggregateExisting=0}
            var touched=[Int]()
            for c in groups.indices {if ids.contains(where:{groups[c].contains($0)}) {touched.append(c)}}
            if touched.count==2 {
                if aggregate24 {
                    guard aggregateExisting<=24 else {throw OwnedLocalContactFailure("row_merge_capacity")}
                } else {
                guard groups[0].count+groups[1].count<=12 else {throw OwnedLocalContactFailure("row_merge_capacity")}
                }
                groups[0].formUnion(groups[1]);groups.removeLast()
            }
        }
    }

    // Diagnostic descendant: invocation-owned values, no callback or owner authority.
    private final class OwnedTerminalValueCapture {
        static let byteLimit = 2 * 1024 * 1024
        static let recordLimit = 64
        static let scalarLimit = 262144
        private let terminalCallOrdinal: Int
        init(terminalCallOrdinal: Int) { self.terminalCallOrdinal = terminalCallOrdinal }
        private var records: [[String: Any]] = []
        private var estimatedBytes = 0, scalarCount = 0
        private var overflow = false, declaredTruncation = false
        private var limitReason: String?
        private static let phases: Set<String> = ["model", "begin", "scratch", "proposal_input", "query_result",
            "proposal_ready", "pass_rows", "pass_candidate", "pass_decision", "epoch_target", "precommit"]
        private func cost(_ value: Any, depth: Int = 0) -> Int? {
            guard depth <= 16, scalarCount < Self.scalarLimit else { return nil }
            scalarCount += 1
            if value is NSNull { return 4 }
            if let x = value as? String { return x.utf8.count <= 4096 ? 6 * x.utf8.count + 2 : nil }
            if let x = value as? NSNumber { return x.doubleValue.isFinite ? 32 : nil }
            if let a = value as? [Any] {
                guard a.count <= 65536 else { return nil }; var n = 2
                for v in a { guard let c = cost(v,depth:depth+1), n <= Self.byteLimit-c-1 else { return nil }; n += c+1 }
                return n
            }
            if let d = value as? [String:Any] {
                guard d.count <= 128 else { return nil }; var n = 2
                for k in d.keys.sorted() {
                    if (k == "overflow" || k == "coefficientsTruncated" || k == "truncated"), (d[k] as? Bool) == true { declaredTruncation = true }
                    guard let a = cost(k,depth:depth+1), let b = cost(d[k]!,depth:depth+1), n <= Self.byteLimit-a-b-2 else { return nil }
                    n += a+b+2
                }
                return n
            }
            return nil
        }
        func record(_ phase: String, _ values: @autoclosure () -> [String:Any]) {
            guard Self.phases.contains(phase), !overflow else { return }
            guard records.count < Self.recordLimit else { overflow = true; limitReason = "record_limit"; return }
            var record = values(); record["phase"] = phase; record["terminalCall"] = terminalCallOrdinal
            guard let n = cost(record), estimatedBytes <= Self.byteLimit-n else {
                overflow = true; limitReason = "value_or_conservative_byte_limit"; return
            }
            estimatedBytes += n; records.append(record)
        }
        func snapshot() -> [String:Any] {
            let phases = Set(records.compactMap { $0["phase"] as? String })
            let required = Self.phases
            return ["schema":"owned-terminal-value-context-v1", "scope":"failure-only diagnostic values; no standalone owner replay or admission authority",
                "complete": !overflow && !declaredTruncation && required.isSubset(of:phases), "overflow":overflow,
                "declaredInputTruncation":declaredTruncation, "limitReason":limitReason as Any? ?? NSNull(),
                "estimatedPayloadBytes":estimatedBytes, "payloadByteLimit":Self.byteLimit,
                "terminalCallOrdinal":terminalCallOrdinal, "recordCount":records.count, "recordLimit":Self.recordLimit, "scalarCount":scalarCount, "scalarLimit":Self.scalarLimit,
                "missingRequiredPhases":Array(required.subtracting(phases)).sorted(), "records":records]
        }
    }
    // Optional process-start research trace, not physics/admission state. Normal
    // execution retains the bounded failure witness without collecting every
    // successful terminal payload. An explicit non-"off" value enables the full
    // trace for replay/forensics; absence now selects the inexpensive default.
    private static let runtimeRetainedValueCaptureMode =
        ProcessInfo.processInfo.environment["BALLOON_RUNTIME_VALUE_CAPTURE"]
    private static let runtimeRetainedValueCaptureEnabled =
        runtimeRetainedValueCaptureMode.map { $0 != "off" } ?? false
    private static let runtimeRetainedValueCaptureDisabledReason =
        runtimeRetainedValueCaptureMode == nil ? "default_process_capture_off" : "explicit_process_capture_off"
    private var ownedTerminalValueCapture: OwnedTerminalValueCapture?

    private func ownedTerminalModelValues(dt: Double, options: SolverOptions, correctionLimit: Double) -> [String:Any] {
        let regionRows = regions.prefix(8).map { r -> [String:Any] in
            ["name":r.name, "vertexIDs":Array(r.vertexIDs.prefix(256)), "edgeIDs":Array(r.edgeIDs.prefix(256)),
             "thicknessScale":Self.replayBits(r.thicknessScale),
             "edgeThicknessFactors":r.edgeThicknessFactors.keys.sorted().prefix(256).map { ["edge":$0,"value":Self.replayBits(r.edgeThicknessFactors[$0]!)] as [String:Any] },
             "moles":Self.replayBits(r.moles), "liquidVolume":Self.replayBits(r.liquidVolume),
             "area":Self.replayBits(r.area), "perimeter":Self.replayBits(r.perimeter), "perimeter0":Self.replayBits(r.perimeter0),
             "lambdaMean":Self.replayBits(r.lambdaMean), "virialPressure":Self.replayBits(r.virialPressure), "imposedPressure":Self.replayBits(r.imposedPressure),
             "lambdaCap":Self.replayBits(r.lambdaCap), "deflatedArea":Self.replayBits(r.deflatedArea), "standardArea":Self.replayBits(r.standardArea),
             "standardVolume":Self.replayBits(r.standardVolume), "volumeCoefficient":Self.replayBits(r.volumeCoefficient), "lambdaStd":Self.replayBits(r.lambdaStd),
             "selectedDryTarget":r.selectedDryTarget.map { t -> Any in
                ["area":Self.replayBits(t.area),"pressure":Self.replayBits(t.pressure),"bodyLambda":Self.replayBits(t.bodyLambda),
                 "shapeCoordinate":Self.replayBits(t.shapeCoordinate),"shapeAreaError":Self.replayBits(t.shapeAreaError),
                 "bracketLower":Self.replayBits(t.bracket.lower),"bracketUpper":Self.replayBits(t.bracket.upper),"bracketIterations":t.bracket.iterations] as [String:Any]
             } ?? NSNull(),
             "targetArea":r.targetArea.map { Self.replayBits($0) as Any } ?? NSNull(),
             "targetPressureReference":r.targetPressureReference.map { Self.replayBits($0) as Any } ?? NSNull(),
             "lambdaCapRatio":r.lambdaCapRatio.map { Self.replayBits($0) as Any } ?? NSNull(),
             "branchLambda":r.branchLambda.map { Self.replayBits($0) as Any } ?? NSNull(),
             "overflow":r.vertexIDs.count > 256 || r.edgeIDs.count > 256 || r.edgeThicknessFactors.count > 256]
        }
        var value: [String:Any] = ["dt":Self.replayBits(dt), "correctionLimit":Self.replayBits(correctionLimit),
            "velocities":Self.replayPoints(workingVelocities), "restPositions":Self.replayPoints(restPositions), "filterMemory":Self.replayPoints(smoothedDeformation),
            "stateVectorCounts":["vertexCount":vertexCount,"positions":workingPositions.count,"previousPositions":workingPreviousPositions.count,"velocities":workingVelocities.count,
                "restPositions":restPositions.count,"masses":workingMasses.count,"restEdgeLengths":restEdgeLengths.count,"filterMemory":smoothedDeformation.count],
            "sourceCaps":restEdgeLengths.prefix(256).map { Self.replayBits(law.lambdaMax*$0*0.999) },
            "law":["c1":Self.replayBits(law.c1),"c2":Self.replayBits(law.c2),"t0":Self.replayBits(law.t0),"lambdaMax":Self.replayBits(law.lambdaMax),"hardenExponent":Self.replayBits(law.hardenExponent)],
            "options":["tensionScale":Self.replayBits(options.tensionScale),"vibrationDamping":Self.replayBits(options.vibrationDamping),
                "vibrationDampingTau":Self.replayBits(options.vibrationDampingTau),"contourCirculationDamping":Self.replayBits(options.contourCirculationDamping),
                "velocityRetentionPerSecond":Self.replayBits(options.velocityRetentionPerSecond),"maxVertexSpeed":Self.replayBits(options.maxVertexSpeed),
                "maxRigidSpeed":Self.replayBits(options.maxRigidSpeed),"areaConstraintEnabled":options.areaConstraintEnabled,"membraneSolver":String(reflecting:options.membraneSolver)],
            "regions":regionRows, "successors":Array(nextVertex.prefix(256)), "regionOfVertex":Array(regionOfVertex.prefix(256)), "edgeOwner":Array(edgeOwner.prefix(256)),
            "revision":String(provenanceRevision), "generation":String(provenanceOwner?.committed?.generation ?? 0),
            "frameID":provenanceFrameID.map { String($0) as Any } ?? NSNull(),
            "committedPoseBits":(provenanceOwner?.committed).map { Array($0.poseBits.prefix(512)).map { String($0,radix:16) } } ?? [],
            "epochReference":Self.replayPoints(selfCCDStartPositions),
            "hardFeatureInvalid":invalidHardContactFeature,
            "hardFeatures":Self.replayFeatures(hardContactPlanes.keys.sorted().flatMap { i in hardContactPlanes[i]!.map { (vertex:i,normal:$0.normal,offset:$0.offset) } }),
            "usedOuterPasses":provenanceBudget?.nonlinearPasses as Any? ?? NSNull(),"usedMotionCalls":provenanceBudget?.motionCalls as Any? ?? NSNull(),
            "outerPassLimit":12,"motionCallLimit":provenanceBudget?.motionCallLimit as Any? ?? NSNull(),
            "overflow":[vertexCount,workingPositions.count,workingPreviousPositions.count,workingVelocities.count,restPositions.count,workingMasses.count,restEdgeLengths.count,smoothedDeformation.count].contains(where:{$0 > 256})
                || regions.count > 8 || hardContactPlanes.values.reduce(0,{$0+$1.count}) > 512]
        value["selectedDryEnvironment"] = ["pressure":Self.replayBits(selectedDryEnvironment.pressure),"rt":Self.replayBits(selectedDryEnvironment.rt),
            "temperature":Self.replayBits(selectedDryEnvironment.temperature),"density":Self.replayBits(selectedDryEnvironment.density),
            "gravity":Self.replayPoints([selectedDryEnvironment.gravity])]
        value["gasReferenceIdentity"] = selectedGasReferenceIdentity as Any? ?? NSNull()

        if let nz = nozzle { value["nozzle"] = ["regionIndex":nz.regionIndex,"rootA":nz.rootA,"rootB":nz.rootB,"knotA":nz.knotA,"knotB":nz.knotB,"lipA":nz.lipA,"lipB":nz.lipB] }
        return value
    }

    /// Logging-only, nil by default. The fixture enables this solely in its bounded
    /// capture window. The callback receives value snapshots, never a live body.
    private static var donutStored_diagnosticTerminalReplayHook: ((ObjectIdentifier, String, [String: Any]) -> Void)?
    public static var diagnosticTerminalReplayHook: ((ObjectIdentifier, String, [String: Any]) -> Void)? {
        get {
            // Lock-free while no hook is installed (see `PolicyMirror`).
            guard PolicyMirror.terminalReplayHookInstalled.load(ordering: .acquiring) else { return nil }
            return withDonutPublicationPolicyLock { donutStored_diagnosticTerminalReplayHook }
        }
        set { mutateDonutPublicationPolicy { donutStored_diagnosticTerminalReplayHook = newValue
            PolicyMirror.terminalReplayHookInstalled.store(newValue != nil, ordering: .releasing) } }
    }

    private static func replayBits(_ x: Double) -> String {
        let bits = String(x.bitPattern, radix: 16)
        return String(repeating: "0", count: 16 - bits.count) + bits
    }
    private static func replayPoints(_ q: [Vector2]) -> [[String]] {
        q.prefix(256).map { [replayBits($0.x), replayBits($0.y)] }
    }
    private static func replayFeatures(_ features: [(vertex: Int, normal: Vector2, offset: Double)]) -> [[String: Any]] {
        features.prefix(512).map { ["vertex": $0.vertex, "normal": [replayBits($0.normal.x), replayBits($0.normal.y)],
                                   "offset": replayBits($0.offset)] }
    }
    private static func replayPairs(_ pairs: [RestorationPair]) -> [[String: Any]] {
        pairs.prefix(128).map { ["i": $0.i, "j": $0.j, "edge": $0.edge, "a": $0.a, "b": $0.b,
                                 "sign": replayBits($0.sign)] }
    }
    private static func replayRows(_ rows: [RestorationRow]) -> [[String: Any]] {
        rows.prefix(128).enumerated().map { index, row in
            let nonzero = row.coefficients.indices.filter { row.coefficients[$0].x.bitPattern != 0 || row.coefficients[$0].y.bitPattern != 0 }
            return ["index": index, "name": row.name, "rhs": replayBits(row.rhs),
                    "vertexCount": row.coefficients.count, "nonzeroVertexCount": nonzero.count,
                    "coefficients": nonzero.prefix(256).map { i in
                        ["vertex": i, "x": replayBits(row.coefficients[i].x), "y": replayBits(row.coefficients[i].y)] as [String: Any]
                    }, "coefficientsTruncated": nonzero.count > 256]
        }
    }
    private func emitTerminalReplay(_ phase: String, _ values: @autoclosure () -> [String: Any]) {
        // Value-only owned capture is separate from the unchanged, forbidden product callback path below.
        if Self.runtimeRetainedValueCaptureEnabled, let capture = ownedTerminalValueCapture {
            capture.record(phase, values())
        }
        guard let hook = SoftBalloon.diagnosticTerminalReplayHook else { return }
        var record = values()
        if record["terminalCall"] == nil { record["terminalCall"] = terminalConstraintCalls }
        let declaredOverflow = (record["overflow"] as? Bool) ?? false
        record["overflow"] = declaredOverflow || vertexCount > 256
        record["complete"] = ((record["complete"] as? Bool) ?? true) && !(declaredOverflow || vertexCount > 256)
        record["vertexCount"] = vertexCount; record["vertexLimit"] = 256
        provenanceObserve { hook(ObjectIdentifier(self), phase, record) }
    }

    private static func replayQPSelection(B: [[Double]], d: [Double], active: [Int], mu: [Double],
        z: [Double], support: [Double], residuals: [(value: Double, allowance: Double)]) -> [String: Any] {
        let overflow = B.count > 128 || d.count > 128 || active.count > 128 || mu.count > 128
            || z.count > 512 || support.count > 512 || residuals.count > 128
            || B.contains { $0.count > 512 }
        return ["complete": !overflow, "overflow": overflow,
            "rowCount": B.count, "dimension": z.count, "activeCount": active.count,
            "active": Array(active.prefix(128)), "multipliers": mu.prefix(128).map(replayBits),
            "normalizedRHS": d.prefix(128).map(replayBits), "z": z.prefix(512).map(replayBits),
            "reconstructionSupport": support.prefix(512).map(replayBits),
            "residuals": residuals.prefix(128).map { ["value": replayBits($0.value), "allowance": replayBits($0.allowance)] },
            "normalizedRows": B.prefix(128).enumerated().map { index, row -> [String: Any] in
                let nonzero = row.indices.filter { row[$0].bitPattern != 0 }
                return ["index": index, "componentCount": row.count, "nonzeroCount": nonzero.count,
                    "coefficients": nonzero.prefix(512).map { ["component": $0, "value": replayBits(row[$0])] as [String: Any] },
                    "coefficientsTruncated": nonzero.count > 512]
            }]
    }

    /// One terminal transaction shares its existing numerical work envelope.
    /// Private proposal paths and the physical epoch chord never reset these counts.
    final class RestorationWorkBudget {
        private(set) var frozenPairPreviewReserved = false
        func reserveFrozenPairPreview(vertices n:Int,jointVertices:Int,directions:Int)->Bool {
            guard (3...256).contains(n),(6...512).contains(jointVertices),jointVertices>=n,
                  (1...16).contains(directions),!frozenPairPreviewReserved,consumeNonlinearPass() else{return false}
            frozenPairPreviewReserved=true
            return true
        }
        // One finite candidate search shares this terminal transaction's existing
        // nonlinear-pass allowance. No motion count or pass limit is increased.
        private(set) var rigidContactWork = 0
        func consumeRigidContactWork(vertices n: Int, planes m: Int) -> Bool {
            guard rigidContactWork == 0, (1...4096).contains(n), (1...32).contains(m) else { return false }
            let candidates = 1 + m + m * (m - 1) / 2
            let charge = 16 * candidates + candidates * m + 32 * m + 4 * n + m * m
            guard charge <= 65536, consumeNonlinearPass() else { return false }
            rigidContactWork = charge
            return true
        }
        private(set) var nonlinearPasses = 0
        private(set) var motionCalls = 0
        let motionCallLimit: Int
        init(motionCallLimit: Int = 14) { self.motionCallLimit = motionCallLimit == 1 ? 1 : 14 }
        var exhaustedMotionFallback: (([Vector2],[Vector2])->RestorationMotionResult)?
        var physicalCertifier: (([Vector2],[Vector2],[RestorationPair]) -> RestorationMotionResult)?
        private(set) var physicalConstructionScans = 0
        // Explicit proposal-wide post-first-error work ledger.
        lazy var physicalConflictCollectionBudget = PhysicalConflictCollectionBudget()
        private var physicalConstructionScanLimit: Int?
        func consumePhysicalConstructionScans(_ count:Int, limit:Int) -> Bool {
            guard (1...6).contains(limit), (1...2).contains(count),
                  physicalConstructionScanLimit == nil || physicalConstructionScanLimit == limit,
                  physicalConstructionScans <= limit-count else { return false }
            physicalConstructionScanLimit=limit // Immutable once first charged.
            physicalConstructionScans += count
            return true
        }
        func consumeMotionCall() -> Bool {
            guard motionCalls < motionCallLimit else { return false }; motionCalls += 1; return true
        }
        func certifyPhysical(from a: [Vector2], to b: [Vector2], successors: [Int],
            eligible: (Int,Int)->Bool, proved: [RestorationPair] = []) -> RestorationMotionResult {
            if let physicalCertifier { return physicalCertifier(a,b,proved) }
            return certify(from:a,to:b,successors:successors,eligible:eligible)
        }

        func consumeNonlinearPass() -> Bool {
            guard nonlinearPasses < 256 else { return false }
            nonlinearPasses += 1
            return true
        }

        /// Each rescan consumes the same existing 14-call budget. Only a
        /// retained pair with a strict analytic proof can be skipped. The scan
        /// order and original moving-edge certificate are otherwise unchanged.
        func certifyWithFixedAxes(from a: [Vector2], to b: [Vector2], successors: [Int],
            pairs: [RestorationPair], eligible: (Int, Int) -> Bool, physical: Bool = false,
            proofObserved: ((RestorationPair, Vector2, Int) -> Void)? = nil) -> RestorationMotionResult {
            var proved = Set<RestorationPairKey>()
            while true {
                let result: RestorationMotionResult
                if physical {
                    result = certifyPhysical(from:a,to:b,successors:successors,eligible:eligible,
                        proved:pairs.filter { proved.contains(RestorationPairKey(i:$0.i,j:$0.j)) })
                } else {
                    result = certify(from:a,to:b,successors:successors) { i,j in
                        eligible(i,j) && !proved.contains(RestorationPairKey(i:i,j:j))
                    }
                }
                guard !result.accepted, result.reason == "uncertain_interval",
                      let blocked = result.blockedPair, blocked.count == 2,
                      let pair = pairs.first(where: { $0.i == blocked[0] && $0.j == blocked[1] }),
                      let normal = SoftBalloon.restorationFixedAxisNormal(pair, reference: a, successors: successors),
                      SoftBalloon.restorationFixedAxisSeparates(pair, normal: normal, from: a, to: b,
                                                               successors: successors) else { return result }
                let key = RestorationPairKey(i: pair.i, j: pair.j)
                guard proved.insert(key).inserted else { return result }
                proofObserved?(pair, normal, result.nodes)
            }
        }

        func certify(from a: [Vector2], to b: [Vector2], successors: [Int],
                     eligible: (Int, Int) -> Bool) -> RestorationMotionResult {
            guard consumeMotionCall() else {
                if let exhaustedMotionFallback { return exhaustedMotionFallback(a,b) }
                return RestorationMotionResult(accepted: false, blockedPair: nil,
                    reason: "terminal_motion_certificate_budget_exhausted", nodes: 0)
            }
            return SoftBalloon.certifyBodyMotion(from: a, to: b, successors: successors, eligible: eligible)
        }
    }

    public private(set) var terminalEpochMotionRejections: [String: Int] = [:]
    public private(set) var terminalLastEpochMotionReason = "not_attempted"
    public private(set) var terminalLastSharedNonlinearPasses = 0
    public private(set) var terminalLastMotionCertificates = 0
    public private(set) var terminalEpochMotionCorrections = 0
    public private(set) var terminalLastEpochCorrectionDisplacement = 0.0
    public private(set) var terminalFirstEpochMotionWitness: [String: Any]?
    public private(set) var terminalEpochMotionWitnessesSkipped = 0

    /// First blocked physical-epoch admission only; these copies do no solver work.
    private func recordEpochMotion(reference: [Vector2], input: [Vector2], scratch: [Vector2],
                                   target: [Vector2], primary: Set<Int>,
                                   inheritedHardFeatures: [(vertex: Int, normal: Vector2, offset: Double)],
                                   motion: RestorationMotionResult,
                                   correctionLimit: Double) -> Bool {
        guard terminalFirstEpochMotionWitness == nil else {
            terminalEpochMotionWitnessesSkipped += 1; return false
        }
        let limit = 256
        func number(_ x: Double) -> Any { x.isFinite ? x as Any : String(describing: x) }
        func points(_ q: [Vector2]) -> [[Any]] { q.prefix(limit).map { [number($0.x), number($0.y)] } }
        terminalFirstEpochMotionWitness = [
            "terminalCall": terminalConstraintCalls, "reason": motion.reason,
            "blockedPair": motion.blockedPair.map { $0 as Any } ?? NSNull(), "nodes": motion.nodes,
            "vertexCount": vertexCount, "vertexLimit": limit, "verticesTruncated": vertexCount > limit,
            "referenceCount": reference.count, "inputCount": input.count, "scratchCount": scratch.count,
            "targetCount": target.count, "epochReference": points(reference), "preterminalInput": points(input),
            "originalScratch": points(scratch), "desiredTarget": points(target),
            "velocityHistory": points(workingPreviousPositions), "masses": workingMasses.prefix(limit).map(number),
            "restLengths": restEdgeLengths.prefix(limit).map(number), "successors": Array(nextVertex.prefix(limit)),
            "regionOfVertex": Array(regionOfVertex.prefix(limit)), "edgeOwner": Array(edgeOwner.prefix(limit)),
            "regions": regions.prefix(limit).map { ["name": $0.name, "vertexIDs": Array($0.vertexIDs.prefix(limit))] as [String: Any] },
            "lambdaMax": number(law.lambdaMax), "invalidRecordedHardFeature": invalidHardContactFeature,
            "recordedHardPlanes": hardContactPlanes.keys.sorted().prefix(limit).map { i in
                ["vertex": i, "planes": hardContactPlanes[i]!.prefix(8).map {
                    ["normal": [number($0.normal.x), number($0.normal.y)], "offset": number($0.offset)] as [String: Any]
                }, "planeCount": hardContactPlanes[i]!.count] as [String: Any]
            }, "hardFeatureVertexCount": hardContactPlanes.count, "planesPerVertexLimit": 8,
            "inheritedHardFeatures": inheritedHardFeatures.prefix(512).map {
                ["vertex": $0.vertex, "normal": [number($0.normal.x), number($0.normal.y)], "offset": number($0.offset)] as [String: Any]
            }, "inheritedHardFeatureCount": inheritedHardFeatures.count, "inheritedHardFeatureLimit": 512,
            "inheritedHardFeaturesTruncated": inheritedHardFeatures.count > 512,
            "inheritedPrimaryVertices": Array(primary.sorted().prefix(limit)), "inheritedPrimaryCount": primary.count,
            "correctionLimit": number(correctionLimit),
            "scope": "accepted_epoch_chord; private projector chords are numerical proposals"]
        return true
    }

    struct RestorationMotionResult {
        let accepted: Bool
        /// First unresolved pair in source index order, not earliest collision time.
        let blockedPair: [Int]?
        let reason: String
        let nodes: Int
        let coverageStage: CoverageStage?
        init(accepted: Bool, blockedPair: [Int]?, reason: String, nodes: Int, coverageStage: CoverageStage? = nil) {
            self.accepted=accepted; self.blockedPair=blockedPair; self.reason=reason
            self.nodes=nodes; self.coverageStage=coverageStage
        }
    }

    struct RestorationIntervalVector {
        let x: RestorationInterval
        let y: RestorationInterval

        init(_ point: Vector2) throws {
            x = try RestorationInterval(point.x)
            y = try RestorationInterval(point.y)
        }

        init(x: RestorationInterval, y: RestorationInterval) {
            self.x = x
            self.y = y
        }

        static func - (a: Self, b: Self) throws -> Self {
            let x = try a.x - b.x
            let y = try a.y - b.y
            return Self(x: x, y: y)
        }

        func cross(_ b: Self) throws -> RestorationInterval {
            let first = try x * b.y
            let second = try y * b.x
            return try first - second
        }
    }

    struct RestorationBernstein {
        let c0: RestorationInterval
        let c1: RestorationInterval
        let c2: RestorationInterval

        var bounds: (lo: Double, hi: Double) {
            (Swift.min(c0.lo, Swift.min(c1.lo, c2.lo)), Swift.max(c0.hi, Swift.max(c1.hi, c2.hi)))
        }

        func split() throws -> (left: Self, right: Self) {
            let half = try RestorationInterval(0.5)
            let leftSum = try c0 + c1
            let rightSum = try c1 + c2
            let a = try leftSum * half
            let b = try rightSum * half
            let centerSum = try a + b
            let center = try centerSum * half
            return (
                Self(c0: c0, c1: a, c2: center),
                Self(c0: center, c1: b, c2: c2)
            )
        }
    }

    static func restorationOrientationPolynomial(
        a0: RestorationIntervalVector, b0: RestorationIntervalVector, c0: RestorationIntervalVector,
        a1: RestorationIntervalVector, b1: RestorationIntervalVector, c1: RestorationIntervalVector
    ) throws -> RestorationBernstein {
        // Direct endpoint Bernstein coefficients preserve exact endpoint degeneracy.
        let u0 = try b0 - a0
        let v0 = try c0 - a0
        let u1 = try b1 - a1
        let v1 = try c1 - a1
        let start = try u0.cross(v0)
        let end = try u1.cross(v1)
        let firstMixed = try u0.cross(v1)
        let secondMixed = try u1.cross(v0)
        let mixedSum = try firstMixed + secondMixed
        let middle = try mixedSum * RestorationInterval(0.5)
        return RestorationBernstein(c0: start, c1: middle, c2: end)
    }

    static func restorationCommonWeakSign(
        _ a: (lo: Double, hi: Double), _ b: (lo: Double, hi: Double)
    ) -> Bool {
        (a.lo >= 0 && b.lo >= 0) || (a.hi <= 0 && b.hi <= 0)
    }

    static func restorationOppositeSigns(_ a: RestorationInterval, _ b: RestorationInterval) -> Bool {
        (a.lo > 0 && b.hi < 0) || (a.hi < 0 && b.lo > 0)
    }

    struct RestorationGuardNode {
        let lo: Double
        let hi: Double
        let depth: Int
        let polynomials: [RestorationBernstein]
    }

    static func restorationPairCertificate(
        _ polynomials: [RestorationBernstein]
    ) throws -> (reason: String, nodes: Int) {
        guard polynomials.count == 4 else {
            throw RestorationNumericalError.rejected("invalid_shape")
        }
        let initial = polynomials.map { $0.c0 }
        if restorationOppositeSigns(initial[0], initial[1]) &&
            restorationOppositeSigns(initial[2], initial[3]) {
            return ("input_crossed", 0)
        }
        let firstClean = restorationCommonWeakSign(
            (initial[0].lo, initial[0].hi), (initial[1].lo, initial[1].hi)
        )
        let secondClean = restorationCommonWeakSign(
            (initial[2].lo, initial[2].hi), (initial[3].lo, initial[3].hi)
        )
        guard firstClean || secondClean else { return ("input_ambiguous", 0) }
        var stack = [RestorationGuardNode(lo: 0, hi: 1, depth: 0, polynomials: polynomials)]
        var nodes = 0
        while let node = stack.popLast() {
            nodes += 1
            if nodes > 1024 { return ("work_limit", nodes) }
            let bounds = node.polynomials.map { $0.bounds }
            if restorationCommonWeakSign(bounds[0], bounds[1]) ||
                restorationCommonWeakSign(bounds[2], bounds[3]) { continue }
            if node.depth >= 36 { return ("uncertain_interval", nodes) }
            let halves = try node.polynomials.map { try $0.split() }
            let middle = restorationRoundedMultiply(restorationRoundedAdd(node.lo, node.hi), 0.5)
            // LIFO: append right first, preserving reviewed left-first traversal.
            stack.append(RestorationGuardNode(
                lo: middle, hi: node.hi, depth: node.depth + 1, polynomials: halves.map { $0.right }
            ))
            stack.append(RestorationGuardNode(
                lo: node.lo, hi: middle, depth: node.depth + 1, polynomials: halves.map { $0.left }
            ))
        }
        return ("certified", nodes)
    }

    struct RestorationSweptBox {
        let minX: Double
        let maxX: Double
        let minY: Double
        let maxY: Double

        func isStrictlySeparated(from b: Self) -> Bool {
            maxX < b.minX || b.maxX < minX || maxY < b.minY || b.maxY < minY
        }
    }

    /// Certifies the entire real affine path between the ACTUAL endpoint snapshots.
    /// The source owns the eligibility predicate; all eligible unordered edge pairs
    /// are covered, including static pairs and predecessor edges of moving vertices.
    /// Fixed reviewed budgets: depth 36, 1024 nodes/pair, 100000 total nodes.
    /// Node limits are checked after increment / after a pair, matching Python:
    /// a rejected pair may report 1025 nodes and total may overshoot by one pair.
    /// Only accepted == true permits the caller to apply the whole correction.
    static func certifyBodyMotion(
        from q0: [Vector2], to q1: [Vector2], successors: [Int], eligible: (Int, Int) -> Bool
    ) -> RestorationMotionResult {
        var nodes = 0
        var currentPair: [Int]?
        func failure(_ reason: String) -> RestorationMotionResult {
            RestorationMotionResult(accepted: false, blockedPair: currentPair, reason: reason, nodes: nodes)
        }
        let n = q0.count
        guard restorationFloatingPointSupported() else { return failure("unsupported_floating_point_mode") }
        guard n >= 3, q1.count == n, successors.count == n,
              successors.allSatisfy({ $0 >= 0 && $0 < n }),
              q0.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              q1.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            return failure("invalid_input")
        }
        do {
            let a = try q0.map { try RestorationIntervalVector($0) }
            let z = try q1.map { try RestorationIntervalVector($0) }
            var boxes: [RestorationSweptBox] = []
            boxes.reserveCapacity(n)
            for i in 0..<n {
                let j = successors[i]
                boxes.append(RestorationSweptBox(
                    minX: Swift.min(Swift.min(q0[i].x, q0[j].x), Swift.min(q1[i].x, q1[j].x)),
                    maxX: Swift.max(Swift.max(q0[i].x, q0[j].x), Swift.max(q1[i].x, q1[j].x)),
                    minY: Swift.min(Swift.min(q0[i].y, q0[j].y), Swift.min(q1[i].y, q1[j].y)),
                    maxY: Swift.max(Swift.max(q0[i].y, q0[j].y), Swift.max(q1[i].y, q1[j].y))
                ))
            }
            for i in 0..<(n - 1) {
                for j in (i + 1)..<n {
                    guard eligible(i, j) else { continue }
                    if boxes[i].isStrictlySeparated(from: boxes[j]) { continue }
                    currentPair = [i, j]
                    let ni = successors[i]
                    let nj = successors[j]
                    var polynomials: [RestorationBernstein] = []
                    for vertex in [i, ni] {
                        polynomials.append(try restorationOrientationPolynomial(
                            a0: a[j], b0: a[nj], c0: a[vertex], a1: z[j], b1: z[nj], c1: z[vertex]
                        ))
                    }
                    for vertex in [j, nj] {
                        polynomials.append(try restorationOrientationPolynomial(
                            a0: a[i], b0: a[ni], c0: a[vertex], a1: z[i], b1: z[ni], c1: z[vertex]
                        ))
                    }
                    let result = try restorationPairCertificate(polynomials)
                    nodes += result.nodes
                    if nodes > 100000 { return failure("total_work_limit") }
                    if result.reason != "certified" { return failure(result.reason) }
                }
            }
            return RestorationMotionResult(accepted: true, blockedPair: nil, reason: "certified", nodes: nodes)
        } catch {
            // Every arithmetic exception fails the whole proposal. No partial path
            // is converted into authorization to apply a full row multiplier.
            return failure("nonfinite_interval")
        }
    }
    // END Scope A numerical kernel.

    public typealias HardContactFeatureQuery = ([Vector2], [Int])
        -> (features: [(vertex: Int, normal: Vector2, offset: Double)], rejection: String?)

    public private(set) var terminalCCDRejections: [String: Int] = [:]
    public private(set) var terminalLastReason = "not_attempted"
    /// Enabled only by the mixed-world candidate; ordinary material/solver stay intact.
    public var useCurrentNumericalEndpoint = false
    // Shared by Contact/World and terminal preparation: only bodies entering
    // the new main cross-loop solve surrender their former local repairs.
    var mainCrossLoopContactEnabled:Bool {
        // The reference bridge flag is deliberately false on owned bodies.
        // Include their existing numerical material route in the same handoff.
        ContactSolver.materialRunResponseEnabled && (useCurrentNumericalEndpoint || numericalConstraintResponseEnabled) && loopRanges.count>1
    }
    var currentNumericalEndpointWallPlanes: [(normal:Vector2,offset:Double)] = []
    // Per actual terminal call; observations do not participate in acceptance.
    var currentEndpointConflictScans = 0
    var currentOwnedEndpointDiagnostic: [String:Any] = [:]
    private var currentOwnedEndpointHolds = 0
    public private(set) var currentNumericalEndpointCommits = 0
    public private(set) var currentNumericalEndpointRepairs: [[String:Any]] = []
    public private(set) var currentNumericalEndpointFailure: [String:Any]?
    private var currentNumericalPhysicalDomain: OrientedBoundaryDomain?
    /// The last pose that passed `validateReferenceEndpoint`, with its domain and tolerance.
    private var validatedReferenceEndpoint: (pose: [Vector2], domain: OrientedBoundaryDomain, tolerance: Double)?
    public private(set) var terminalLastCCDDisplacement = 0.0
    public private(set) var terminalLastRestorationDisplacement = 0.0
    public private(set) var terminalLastCombinedDisplacement = 0.0
    // A contact solver's per-projection cap is not a cap on all material,
    // gas and contact displacement accumulated across a terminal update.
    private var terminalDisplacementBudgetDiagnostic: [String:Any]?
    private var terminalDisplacementBudgetRecorded = false
    private func noteTerminalDisplacementBudget(site:String, combined:Double,
        restored:Double?, limit:Double) {
        guard !terminalDisplacementBudgetRecorded,
              combined > limit || (restored.map{$0 > limit} ?? false) else { return }
        terminalDisplacementBudgetRecorded = true
        terminalDisplacementBudgetDiagnostic = ["site":site,
            "maximumFromEntry":combined,"maximumFromOriginalAnchor":restored as Any? ?? NSNull(),
            "contactProjectionLimit":limit,"runtimeBackend":String(describing:runtimeBackend),
            "disposition":"diagnostic_only"]
    }
    public func takeTerminalDisplacementBudgetDiagnostic() -> [String:Any]? {
        defer { terminalDisplacementBudgetDiagnostic = nil }
        return terminalDisplacementBudgetDiagnostic
    }
    public private(set) var terminalMaximumCombinedDisplacement = 0.0
    public private(set) var contactOrientationLastOuterPasses = 0
    public private(set) var contactOrientationLastQPPivots = 0
    public private(set) var contactOrientationLastUnresolvedPriorCaps = 0
    /// Bounded rejection provenance survives later successful attempts.
    public private(set) var terminalCapRejectionWitnesses: [[String: Any]] = []
    public private(set) var restorationRankRejectionWitnesses: [[String: Any]] = []
    public private(set) var terminalCapWitnessesDropped = 0
    public private(set) var restorationRankWitnessesDropped = 0
    public private(set) var restorationDependentPivots = 0
    public private(set) var restorationDependentDecisions: [[String: Any]] = []
    public private(set) var restorationDependentDecisionsDropped = 0
    public private(set) var restorationBudgetRejectionWitnesses: [[String: Any]] = []
    public private(set) var restorationBudgetWitnessesDropped = 0
    public private(set) var terminalConstraintCalls = 0
    public private(set) var terminalResidualCCDSeeds = 0
    public private(set) var terminalFirstResidualCCDWitness: [String: Any]?
    public private(set) var terminalResidualCCDWitnessesSkipped = 0

    struct FreshCrossingProposal {
        var points: [Vector2]
        var reason: String?
        var passes: Int
    }

    func countedPairs(in q: [Vector2]) -> [(Int, Int)] {
        var result: [(Int, Int)] = []
        for i in 0..<vertexCount {
            for j in (i + 1)..<vertexCount where isTrueSelfIntersectionPair(i, j) {
                let a = q[i], b = q[nextVertex[i]], c = q[j], d = q[nextVertex[j]]
                if Swift.max(a.x, b.x) < Swift.min(c.x, d.x) || Swift.max(c.x, d.x) < Swift.min(a.x, b.x)
                    || Swift.max(a.y, b.y) < Swift.min(c.y, d.y) || Swift.max(c.y, d.y) < Swift.min(a.y, b.y) { continue }
                if PolygonMath.segmentsIntersect(a, b, c, d) {
                    result.append((i, j))
                }
            }
        }
        return result
    }

    private static func maximumMovement(_ q: [Vector2], from p: [Vector2]) -> Double {
        guard q.count == p.count else { return .infinity }
        var maximum = 0.0
        for i in q.indices {
            let d = q[i].distance(to: p[i])
            guard d.isFinite else { return .infinity }
            maximum = Swift.max(maximum, d)
        }
        return maximum
    }

    struct RestorationPair {
        let i: Int, j: Int, edge: Int, a: Int, b: Int
        let sign: Double
    }

    /// Original strict interval branch, shared by ordinary dispatch and bounded admission.
    static func restorationStrictPair(_ i:Int,_ j:Int,anchor:[Vector2],successors:[Int]) -> RestorationPair? {
        var best: RestorationPair?, bestSeparation = -Double.infinity
        for (e, a, b) in [(i, j, successors[j]), (j, i, successors[i])] {
            let f = successors[e]
            func side(_ v: Int) throws -> RestorationInterval {
                let x = try RestorationInterval(anchor[f].x) - RestorationInterval(anchor[e].x)
                let y = try RestorationInterval(anchor[f].y) - RestorationInterval(anchor[e].y)
                let px = try RestorationInterval(anchor[v].x) - RestorationInterval(anchor[e].x)
                let py = try RestorationInterval(anchor[v].y) - RestorationInterval(anchor[e].y)
                return try x * py - y * px
            }
            let ca: RestorationInterval, cb: RestorationInterval
            do { ca = try side(a); cb = try side(b) } catch { continue }
            let length = anchor[e].distance(to: anchor[f])
            guard ca.isValid, cb.isValid, length.isFinite, length > 0 else { continue }
            let sign: Double
            if ca.lower > 0 && cb.lower > 0 { sign = 1 }
            else if ca.upper < 0 && cb.upper < 0 { sign = -1 }
            else { continue } // No guessed side for tangency or uncertain/crossed input.
            let da = abs((anchor[f] - anchor[e]).cross(anchor[a] - anchor[e]))
            let db = abs((anchor[f] - anchor[e]).cross(anchor[b] - anchor[e]))
            let separation = Swift.min(da, db) / length
            if separation > bestSeparation {
                bestSeparation = separation
                best = RestorationPair(i: i, j: j, edge: e, a: a, b: b, sign: sign)
            }
        }
        return best
    }

    func restorationPair(_ i: Int, _ j: Int, anchor: [Vector2], strictOnly:Bool = false) -> RestorationPair? {
        var best=Self.restorationStrictPair(i,j,anchor:anchor,successors:nextVertex)
        var bestSeparation = -Double.infinity
        if strictOnly {return best}
        // Strict selection above keeps its original complete priority. Only
        // an otherwise unresolved pair may use one exact-zero determinant.
        if let best { return best }
        for (e, a, b) in [(i, j, nextVertex[j]), (j, i, nextVertex[i])] {
            let f = nextVertex[e]
            func side(_ v: Int) throws -> RestorationInterval {
                let x = try RestorationInterval(anchor[f].x) - RestorationInterval(anchor[e].x)
                let y = try RestorationInterval(anchor[f].y) - RestorationInterval(anchor[e].y)
                let px = try RestorationInterval(anchor[v].x) - RestorationInterval(anchor[e].x)
                let py = try RestorationInterval(anchor[v].y) - RestorationInterval(anchor[e].y)
                return try x * py - y * px
            }
            let ca: RestorationInterval, cb: RestorationInterval
            do { ca = try side(a); cb = try side(b) } catch { continue }
            let length = anchor[e].distance(to: anchor[f])
            guard ca.isValid, cb.isValid, length.isFinite, length > 0,
                  let sign = SoftBalloon.restorationWeakHistoricalSign(ca, cb) else { continue }
            let da = abs((anchor[f] - anchor[e]).cross(anchor[a] - anchor[e]))
            let db = abs((anchor[f] - anchor[e]).cross(anchor[b] - anchor[e]))
            let separation = Swift.min(da, db) / length
            if separation > bestSeparation {
                bestSeparation = separation
                best = RestorationPair(i: i, j: j, edge: e, a: a, b: b, sign: sign)
            }
        }
        if let best { return best }
        guard let owner = provenanceOwner, let root = owner.committed,
              provenancePoseBitsEqual(root.poseBits, anchor), root.eligibilityPolicy == provenancePolicy(),
              let authenticatedPairs = try? provenancePairs(), root.pairs == authenticatedPairs else { return nil }
        let key = CoveragePair(i,nextVertex[i],j,nextVertex[j])
        guard let state = try? owner.state(for:key,in:root), case let .ordered(slot,s) = state else { return nil }
        let e = slot == 0 ? i : j, a = slot == 0 ? j : i, b = nextVertex[a], f = nextVertex[e]
        do {
            let x = try RestorationInterval(anchor[f].x) - RestorationInterval(anchor[e].x)
            let y = try RestorationInterval(anchor[f].y) - RestorationInterval(anchor[e].y)
            guard x.lo > 0 || x.hi < 0 || y.lo > 0 || y.hi < 0 else { return nil }
            let inherited = RestorationPair(i:i,j:j,edge:e,a:a,b:b,sign:Double(s))
            guard restorationPairSideCertified(inherited,in:anchor) else { return nil }
            return inherited
        } catch { return nil }
    }

    /// A strict partner fixes the historical side of an exactly certified
    /// zero determinant. Two zeros, opposite signs and uncertain intervals
    /// cannot select a side. This selects a proposal branch, not acceptance.
    static func restorationWeakHistoricalSign(_ a: RestorationInterval,
        _ b: RestorationInterval) -> Double? {
        if a.isExactZero {
            if b.lo > 0 { return 1 }
            if b.hi < 0 { return -1 }
        }
        if b.isExactZero {
            if a.lo > 0 { return 1 }
            if a.hi < 0 { return -1 }
        }
        return nil
    }

    /// Construction only. Keep the original strict normal whenever available;
    /// an exact weak epoch contact may otherwise orient conservative QP rows.
    /// The strict moving-pair certificate does not call this helper.
    static func restorationFixedAxisConstructionNormal(_ pair: RestorationPair,
        reference: [Vector2], successors: [Int]) -> Vector2? {
        if let strict = restorationFixedAxisNormal(pair, reference: reference, successors: successors) {
            return strict
        }
        guard successors.count == reference.count,
              [pair.i, pair.j, pair.edge, pair.a, pair.b].allSatisfy({ reference.indices.contains($0) }),
              pair.i != pair.j, pair.edge == pair.i || pair.edge == pair.j,
              reference.indices.contains(successors[pair.edge]),
              pair.sign == 1 || pair.sign == -1 else { return nil }
        let opposite = pair.edge == pair.i ? pair.j : pair.i
        guard pair.a == opposite, reference.indices.contains(successors[opposite]),
              pair.b == successors[opposite] else { return nil }
        let edge = reference[successors[pair.edge]] - reference[pair.edge]
        let normal = Vector2(x: -edge.y * pair.sign, y: edge.x * pair.sign)
        guard normal.x.isFinite, normal.y.isFinite, normal.lengthSquared.isFinite,
              normal.lengthSquared > 0 else { return nil }
        do {
            let nx = try RestorationInterval(normal.x), ny = try RestorationInterval(normal.y)
            func gaps(_ v: Int) throws -> [RestorationInterval] {
                try [pair.edge, successors[pair.edge]].map { w in
                    let dx = try RestorationInterval(reference[v].x) - RestorationInterval(reference[w].x)
                    let dy = try RestorationInterval(reference[v].y) - RestorationInterval(reference[w].y)
                    let x = try nx * dx, y = try ny * dy
                    return try x + y
                }
            }
            let a = try gaps(pair.a), b = try gaps(pair.b)
            let aStrict = a.allSatisfy { $0.lo > 0 }, bStrict = b.allSatisfy { $0.lo > 0 }
            let aZero = a.allSatisfy { $0.isExactZero }, bZero = b.allSatisfy { $0.isExactZero }
            guard (aStrict && bZero) || (aZero && bStrict) else { return nil }
            return normal
        } catch { return nil }
    }

    // A declared relative-edge trust domain supplies the quadratic remainder
    // of the squared cap. It changes construction only; original cap and body
    // certificates remain the final authority on the rounded candidate.
    static func restorationCapRadiusSquared(_ radius: Double) -> RestorationInterval? {
        guard radius.isFinite, radius > 0 else { return nil }
        do {
            let r = try RestorationInterval(radius), square = try r * r
            guard square.lo > 0 else { return nil }
            return square
        } catch { return nil }
    }

    // Demand-only construction gates. Reference authentication occurs before
    // proposal registries are populated; these do not authorize acceptance.
    static func restorationSelectiveAxisEligible(invalidSeedMode: Bool, cleanTargetMode: Bool = false,
        representedThisPass: Bool) -> Bool {
        (invalidSeedMode != cleanTargetMode) && representedThisPass
    }
    // Existing callers retain invalid-seed behavior; the clean-target extension
    // uses the same construction model only after its anchor is authenticated.
    static func restorationInvalidCapTrustEligible(invalidSeedMode: Bool, cleanTargetMode: Bool = false,
        hasSelectiveAxes: Bool) -> Bool {
        (invalidSeedMode != cleanTargetMode) && hasSelectiveAxes
    }
    // Additive construction demand for a retained cap's actual rounded failure.
    // The historical selective-axis helper and other modes remain unchanged.
    // No check (unknown candidate), invalid cap or unrepresented row can demand it.
    static func restorationRetainedInvalidCapTrustEligible(invalidSeedMode: Bool, acceptedMotionMode: Bool,
        representedThisPass: Bool, pathCertified: Bool, check: RestorationCapCheck?) -> Bool {
        guard invalidSeedMode, !acceptedMotionMode, representedThisPass, pathCertified,
              let check, check.valid else { return false }
        return !check.accepted
    }
    static func restorationHistoricalCutEligible(acceptedMotionMode: Bool, fixedAxisMode: Bool,
        sideCertified: Bool) -> Bool {
        acceptedMotionMode && fixedAxisMode && !sideCertified
    }
    // Isolate a represented historical-side blocker only after every other
    // current-phase gate passes. This is proposal construction, not admission.
    static func restorationIsolatedHistoryReady(invalidSeedMode: Bool, acceptedMotionMode: Bool,
        representedThisPass: Bool, sideCertified: Bool, pathCertified: Bool,
        newCaps: Bool, featureChanged: Bool, capsFeasible: Bool, domainsFeasible: Bool,
        planesFeasible: Bool, nozzleFeasible: Bool) -> Bool {
        invalidSeedMode && !acceptedMotionMode && representedThisPass && !sideCertified
            && pathCertified && !newCaps && !featureChanged && capsFeasible
            && domainsFeasible && planesFeasible && nozzleFeasible
    }
    static func restorationHistoricalRemainder(_ edgeRadius: Double, _ vertexRadius: Double) -> Double? {
        guard restorationCapTrustHalfWidth(edgeRadius) != nil,
              restorationCapTrustHalfWidth(vertexRadius) != nil else { return nil }
        do {
            let product = try RestorationInterval(edgeRadius) * RestorationInterval(vertexRadius)
            guard product.lo > 0, product.hi.isFinite else { return nil }
            return product.hi
        } catch { return nil }
    }

    static func restorationCapTrustHalfWidth(_ radius: Double) -> Double? {
        guard let square = restorationCapRadiusSquared(radius) else { return nil }
        var h = (radius / sqrt(2.0)).nextDown
        do {
            for _ in 0..<4 {
                guard h.isFinite, h > 0 else { return nil }
                let width = try RestorationInterval(h)
                let twiceWidth = try RestorationInterval(2) * width
                let box = try twiceWidth * width
                if box.hi <= square.lo { return h }
                h = h.nextDown
            }
        } catch { return nil }
        return nil
    }

    /// Construction eligibility only. The caller additionally requires an
    /// actually failed represented cap, certified motion and the existing budget.
    static func restorationPositiveCapOnlyTrustEligible(invalidSeedMode: Bool,
        acceptedMotionMode: Bool, nozzleNeedsRepair: Bool, planeCount: Int,
        pairCount: Int, primaryCount: Int, area: Double, safeArea: Double,
        floatArea: Double) -> Bool {
        !invalidSeedMode && !acceptedMotionMode && !nozzleNeedsRepair
            && planeCount == 0 && pairCount == 0 && primaryCount == 0
            && area.isFinite && safeArea.isFinite && safeArea >= 0
            && floatArea.isFinite && area > safeArea && floatArea > 0
    }

    static func restorationCapCurvatureRadius(from previous: [Vector2], to candidate: [Vector2],
        edge i: Int, successor j: Int) -> Double? {
        guard previous.count == candidate.count, i != j,
              previous.indices.contains(i), previous.indices.contains(j) else { return nil }
        let relative = (candidate[j] - candidate[i]) - (previous[j] - previous[i])
        let radius = relative.length.nextUp
        guard restorationCapRadiusSquared(radius) != nil else { return nil }
        return radius
    }

    static func restorationCapCurvatureDomain(from linearization: [Vector2], to candidate: [Vector2],
        edge i: Int, successor j: Int, radius: Double) -> Bool {
        guard linearization.count == candidate.count, i != j,
              linearization.indices.contains(i), linearization.indices.contains(j),
              let square = restorationCapRadiusSquared(radius) else { return false }
        do {
            let jx = try RestorationInterval(candidate[j].x) - RestorationInterval(linearization[j].x)
            let ix = try RestorationInterval(candidate[i].x) - RestorationInterval(linearization[i].x)
            let jy = try RestorationInterval(candidate[j].y) - RestorationInterval(linearization[j].y)
            let iy = try RestorationInterval(candidate[i].y) - RestorationInterval(linearization[i].y)
            let dx = try jx - ix, dy = try jy - iy
            let xx = try dx * dx, yy = try dy * dy, total = try xx + yy
            return total.hi <= square.lo
        } catch { return false }
    }

    // Fixed-axis cuts are a conservative proposal model, never a replacement
    // for a physical/material law. Strict interval proof owns acceptance.
    static func restorationFixedAxisSeparates(_ pair: RestorationPair, normal: Vector2,
        from reference: [Vector2], to candidate: [Vector2], successors: [Int]) -> Bool {
        guard reference.count == candidate.count, successors.count == reference.count,
              [pair.i, pair.j, pair.edge, pair.a, pair.b].allSatisfy({ reference.indices.contains($0) }),
              pair.i != pair.j, pair.edge == pair.i || pair.edge == pair.j,
              reference.indices.contains(successors[pair.edge]),
              normal.x.isFinite, normal.y.isFinite, normal.lengthSquared.isFinite,
              normal.lengthSquared > 0 else { return false }
        let opposite = pair.edge == pair.i ? pair.j : pair.i
        guard pair.a == opposite, reference.indices.contains(successors[opposite]),
              pair.b == successors[opposite] else { return false }
        do {
            let nx = try RestorationInterval(normal.x), ny = try RestorationInterval(normal.y)
            for q in [reference, candidate] {
                for v in [pair.a, pair.b] {
                    for w in [pair.edge, successors[pair.edge]] {
                        let dx = try RestorationInterval(q[v].x) - RestorationInterval(q[w].x)
                        let dy = try RestorationInterval(q[v].y) - RestorationInterval(q[w].y)
                        let x = try nx * dx, y = try ny * dy
                        let gap = try x + y
                        // Weak overlap/touch is not certified by this branch.
                        guard gap.lo > 0 else { return false }
                    }
                }
            }
            return true
        } catch { return false }
    }

    static func restorationFixedAxisNormal(_ pair: RestorationPair,
        reference: [Vector2], successors: [Int]) -> Vector2? {
        guard successors.count == reference.count, reference.indices.contains(pair.edge),
              reference.indices.contains(successors[pair.edge]), pair.sign == 1 || pair.sign == -1 else { return nil }
        let edge = reference[successors[pair.edge]] - reference[pair.edge]
        let normal = Vector2(x: -edge.y * pair.sign, y: edge.x * pair.sign)
        // The stored, rounded normal itself must separate the immutable epoch.
        guard restorationFixedAxisSeparates(pair, normal: normal, from: reference,
                                            to: reference, successors: successors) else { return nil }
        return normal
    }

    static func restorationFixedAxisRows(_ pair: RestorationPair,
        reference: [Vector2], anchor: [Vector2], successors: [Int]) -> [RestorationRow]? {
        guard reference.count == anchor.count,
              let normal = restorationFixedAxisConstructionNormal(pair, reference: reference, successors: successors) else { return nil }
        return restorationFixedAxisRows(pair, normal: normal, anchor: anchor, successors: successors)
    }

    /// Fresh, instance-authenticated construction only. The old strict/one-zero
    /// helper keeps complete priority and old callers cannot grant Ordered history.
    /// No proof escapes this call, and no motion/admission check consumes it.
    func restorationAuthenticatedFixedAxisRows(_ pair: RestorationPair,
        reference: [Vector2], anchor: [Vector2], successors: [Int]) -> [RestorationRow]? {
        if let rows = SoftBalloon.restorationFixedAxisRows(pair, reference: reference,
            anchor: anchor, successors: successors) { return rows }
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        SoftBalloon.provenancePolicyLock.lock(); defer { SoftBalloon.provenancePolicyLock.unlock() }
        guard reference.count == vertexCount, anchor.count == vertexCount,
              successors == nextVertex, provenanceFailureReason == nil,
              provenancePhase == .ready || provenancePhase == .open,
              provenanceThread == nil || provenanceThread === Thread.current,
              [pair.i, pair.j, pair.edge, pair.a, pair.b].allSatisfy({ reference.indices.contains($0) }),
              pair.i < pair.j, pair.edge == pair.i || pair.edge == pair.j,
              reference.indices.contains(successors[pair.i]), reference.indices.contains(successors[pair.j]),
              pair.sign == 1 || pair.sign == -1,
              let owner = provenanceOwner, let root = owner.committed,
              root.generation > 0, root.bodyIncarnation == provenanceBuildingID, root.topologyVersion == 0,
              provenancePoseBitsEqual(root.poseBits, reference), root.eligibilityPolicy == provenancePolicy(),
              let authenticatedPairs = try? provenancePairs(), root.pairs == authenticatedPairs,
              let current = try? owner.begin(epoch: provenancePoints(reference)), current === root else { return nil }
        let key = CoveragePair(pair.i, successors[pair.i], pair.j, successors[pair.j])
        guard Set(key.vertices).count == 4,
              let state = try? owner.state(for: key, in: root), case let .ordered(slot, sign) = state,
              slot == 0 || slot == 1, sign == 1 || sign == -1 else { return nil }
        let edgeStart = slot == 0 ? pair.i : pair.j, opposite = slot == 0 ? pair.j : pair.i
        guard pair.edge == edgeStart, pair.a == opposite, pair.b == successors[opposite],
              pair.sign == Double(sign),
              let normal = SoftBalloon.restorationExactOverlapConstructionNormal(pair,
                  reference: reference, successors: successors) else { return nil }
        return SoftBalloon.restorationFixedAxisRows(pair, normal: normal, anchor: anchor, successors: successors)
    }


    // BEGIN authenticated exact-zero Ordered-chart proposal guidance.
    // This private proof is acquired from this body's current owner under both
    // leases and consumed within the same call. Neither a caller's pair.sign nor
    // a construction result can grant an Ordered chart or physical admission.
    private struct RestorationOrderedChartProof {
        let owner: SparseContactCoverage
        let root: CoverageRoot
        let e: Int, f: Int, a: Int, b: Int
        let sign: Double
    }

    private func restorationOrderedChartProof(_ pair: RestorationPair,
        reference: [Vector2], successors: [Int]) -> RestorationOrderedChartProof? {
        guard reference.count == vertexCount, successors == nextVertex,
              provenanceFailureReason == nil,
              provenancePhase == .ready || provenancePhase == .open,
              provenanceThread == nil || provenanceThread === Thread.current,
              [pair.i, pair.j, pair.edge, pair.a, pair.b].allSatisfy({ reference.indices.contains($0) }),
              pair.i < pair.j, pair.edge == pair.i || pair.edge == pair.j,
              reference.indices.contains(successors[pair.i]), reference.indices.contains(successors[pair.j]),
              pair.sign == 1 || pair.sign == -1,
              let owner = provenanceOwner, let root = owner.committed,
              root.generation > 0, root.bodyIncarnation == provenanceBuildingID, root.topologyVersion == 0,
              provenancePoseBitsEqual(root.poseBits, reference), root.eligibilityPolicy == provenancePolicy(),
              let authenticatedPairs = try? provenancePairs(), root.pairs == authenticatedPairs,
              let current = try? owner.begin(epoch: provenancePoints(reference)), current === root else { return nil }
        let key = CoveragePair(pair.i, successors[pair.i], pair.j, successors[pair.j])
        guard Set(key.vertices).count == 4,
              let state = try? owner.state(for: key, in: root), case let .ordered(slot, sign) = state,
              slot == 0 || slot == 1, sign == 1 || sign == -1 else { return nil }
        let e = slot == 0 ? pair.i : pair.j, a = slot == 0 ? pair.j : pair.i
        guard pair.edge == e, pair.a == a, pair.b == successors[a], pair.sign == Double(sign),
              SoftBalloon.restorationFixedAxisConstructionNormal(pair,
                  reference: reference, successors: successors) == nil,
              SoftBalloon.restorationExactOverlapConstructionNormal(pair,
                  reference: reference, successors: successors) != nil else { return nil }
        return RestorationOrderedChartProof(owner: owner, root: root,
            e: e, f: successors[e], a: a, b: successors[a], sign: Double(sign))
    }

    /// Construction data only. It contains no provenance grant. Bounds enclose
    /// the exact anchor+delta sum as well as the actual rounded candidate, so the
    /// ULP allowance is used only on its explicitly checked support-coordinate box.
    struct RestorationOrderedChartConstruction {
        let rows: [RestorationRow]
        fileprivate let anchor: [Vector2]
        fileprivate let boxes: [(Int, RestorationInterval, RestorationInterval)]

        func contains(delta: [Vector2], candidate: [Vector2]) -> Bool {
            guard delta.count == anchor.count, candidate.count == anchor.count else { return false }
            do {
                for (i, x, y) in boxes {
                    let sx = try RestorationInterval(anchor[i].x) + RestorationInterval(delta[i].x)
                    let sy = try RestorationInterval(anchor[i].y) + RestorationInterval(delta[i].y)
                    guard sx.lo >= x.lo, sx.hi <= x.hi, sy.lo >= y.lo, sy.hi <= y.hi,
                          candidate[i].x.isFinite, candidate[i].y.isFinite,
                          candidate[i].x >= x.lo, candidate[i].x <= x.hi,
                          candidate[i].y >= y.lo, candidate[i].y <= y.hi else { return false }
                }
                return true
            } catch { return false }
        }
    }

    // Knuth TwoDiff with the original isolated RN/gradual-underflow primitives.
    // A zero residual certifies the stored coefficient difference exactly. No
    // unproved rounded reference gradient is substituted for the epoch tangent.
    private static func restorationExactChartDifference(_ a: Double, _ b: Double) -> Double? {
        let x = restorationRoundedSubtract(a, b)
        let bv = restorationRoundedSubtract(a, x)
        let av = restorationRoundedAdd(x, bv)
        let br = restorationRoundedSubtract(bv, b)
        let ar = restorationRoundedSubtract(a, av)
        let tail = restorationRoundedAdd(ar, br)
        guard [a, b, x, bv, av, br, ar, tail].allSatisfy({ $0.isFinite }), tail == 0 else { return nil }
        return x
    }

    /// Four additional rows for the authenticated exact-zero family only:
    /// immutable epoch tangent and moving endpoint linearization, per vertex.
    /// The old axis-only API still returns its exact original four rows.
    func restorationAuthenticatedOrderedChartRows(_ pair: RestorationPair,
        reference: [Vector2], anchor: [Vector2], linearization: [Vector2],
        successors: [Int], correctionLimit: Double) -> RestorationOrderedChartConstruction? {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        SoftBalloon.provenancePolicyLock.lock(); defer { SoftBalloon.provenancePolicyLock.unlock() }
        guard anchor.count == vertexCount, linearization.count == vertexCount,
              anchor.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              linearization.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              correctionLimit.isFinite, correctionLimit > 0,
              SoftBalloon.restorationFloatingPointSupported(),
              let proof = restorationOrderedChartProof(pair, reference: reference, successors: successors) else { return nil }
        // Proof remains tied to this actual owner/root throughout construction.
        guard provenanceOwner === proof.owner, proof.owner.committed === proof.root else { return nil }
        let e = proof.e, f = proof.f, sign = proof.sign, ids = [e, f, proof.a, proof.b]
        do {
            let radius = try RestorationInterval(2) * RestorationInterval(correctionLimit)
            var boxes: [(Int, RestorationInterval, RestorationInterval)] = []
            var ulps: [Int: Vector2] = [:]
            for i in ids {
                let ax = try RestorationInterval(anchor[i].x), ay = try RestorationInterval(anchor[i].y)
                let xlo = try ax - radius, xhi = try ax + radius
                let ylo = try ay - radius, yhi = try ay + radius
                let x = try RestorationInterval(xlo.lo, xhi.hi), y = try RestorationInterval(ylo.lo, yhi.hi)
                let mx = Swift.max(abs(x.lo), abs(x.hi)).nextUp
                let my = Swift.max(abs(y.lo), abs(y.hi)).nextUp
                guard mx.isFinite, my.isFinite, mx.nextUp.isFinite, my.nextUp.isFinite else { return nil }
                let ux = SoftBalloon.halfULP(mx), uy = SoftBalloon.halfULP(my)
                guard ux.isFinite, uy.isFinite, ux >= 0, uy >= 0 else { return nil }
                boxes.append((i, x, y)); ulps[i] = Vector2(x: ux, y: uy)
            }
            var rows: [RestorationRow] = []
            for v in [proof.a, proof.b] {
                let a0 = try RestorationIntervalVector(reference[e])
                let b0 = try RestorationIntervalVector(reference[f])
                let p0 = try RestorationIntervalVector(reference[v])
                let u0 = try b0 - a0, v0 = try p0 - a0
                guard try u0.cross(v0).isExactZero,
                      let ex = SoftBalloon.restorationExactChartDifference(reference[f].y, reference[v].y),
                      let ey = SoftBalloon.restorationExactChartDifference(reference[v].x, reference[f].x),
                      let fx = SoftBalloon.restorationExactChartDifference(reference[v].y, reference[e].y),
                      let fy = SoftBalloon.restorationExactChartDifference(reference[e].x, reference[v].x),
                      let px = SoftBalloon.restorationExactChartDifference(reference[e].y, reference[f].y),
                      let py = SoftBalloon.restorationExactChartDifference(reference[f].x, reference[e].x) else { return nil }
                var g = [Vector2](repeating: .zero, count: vertexCount)
                g[e] = Vector2(x: ex * sign, y: ey * sign)
                g[f] = Vector2(x: fx * sign, y: fy * sign)
                g[v] = Vector2(x: px * sign, y: py * sign)
                var offset = RestorationInterval.zero, reconstruction = RestorationInterval.zero
                for i in [e, f, v] {
                    let dx = try RestorationInterval(reference[i].x) - RestorationInterval(anchor[i].x)
                    let dy = try RestorationInterval(reference[i].y) - RestorationInterval(anchor[i].y)
                    let gx = try RestorationInterval(g[i].x), gy = try RestorationInterval(g[i].y)
                    let tx = try gx * dx, ty = try gy * dy
                    offset = try offset + tx + ty
                    let rx = try RestorationInterval(abs(g[i].x)) * RestorationInterval(ulps[i]!.x)
                    let ry = try RestorationInterval(abs(g[i].y)) * RestorationInterval(ulps[i]!.y)
                    let allowance = try RestorationInterval(2) * (rx + ry)
                    reconstruction = try reconstruction + allowance
                }
                let boundedRHS = try offset + reconstruction
                rows.append(RestorationRow(coefficients: g, rhs: boundedRHS.hi,
                    name: "self_ordered_tangent_\(pair.i)_\(pair.j)_\(v)"))
                // Exact original historical endpoint-row arithmetic and order.
                // Its sign and endpoint slots come only from the fresh proof.
                let a = linearization[e], b = linearization[f], p = linearization[v]
                var endpoint = [Vector2](repeating: .zero, count: vertexCount)
                endpoint[e] = Vector2(x: b.y - p.y, y: p.x - b.x) * sign
                endpoint[f] = Vector2(x: p.y - a.y, y: a.x - p.x) * sign
                endpoint[v] = Vector2(x: a.y - b.y, y: b.x - a.x) * sign
                var rhs = -sign * (b - a).cross(p - a)
                for i in [e, f, v] { rhs += endpoint[i].dot(linearization[i] - anchor[i]) }
                guard rhs.isFinite, endpoint.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
                rows.append(RestorationRow(coefficients: endpoint, rhs: rhs,
                    name: "self_ordered_endpoint_\(pair.i)_\(pair.j)_\(v)"))
            }
            return RestorationOrderedChartConstruction(rows: rows, anchor: anchor, boxes: boxes)
        } catch { return nil }
    }
    // END authenticated exact-zero Ordered-chart proposal guidance.


    // BEGIN component-only authenticated horizontal longitudinal construction.
    // No production proposal callsite uses this helper in this candidate.
    private struct RestorationLongitudinalDemand: Hashable {
        let edge: Int, successor: Int, coordinate: Int, sign: Int
    }
    private struct RestorationLongitudinalProof {
        let owner: SparseContactCoverage
        let root: CoverageRoot
        let demands: [RestorationLongitudinalDemand]
    }

    // Called only while both actual body leases are held. Requests are material
    // keys, never target-generated RestorationPair.sign or a public proof grant.
    private func restorationHorizontalLongitudinalProof(_ keys: [RestorationPairKey],
        reference: [Vector2], successors: [Int]) -> RestorationLongitudinalProof? {
        guard !keys.isEmpty, keys.count <= 128, reference.count == vertexCount,
              successors.count == reference.count, successors == nextVertex, provenanceFailureReason == nil,
              provenancePhase == .ready || provenancePhase == .open,
              provenanceThread == nil || provenanceThread === Thread.current,
              let owner = provenanceOwner, let root = owner.committed,
              root.generation > 0, root.bodyIncarnation == provenanceBuildingID, root.topologyVersion == 0,
              provenancePoseBitsEqual(root.poseBits, reference), root.eligibilityPolicy == provenancePolicy(),
              let authenticatedPairs = try? provenancePairs(), root.pairs == authenticatedPairs,
              let current = try? owner.begin(epoch: provenancePoints(reference)), current === root else { return nil }
        var demands = Set<RestorationLongitudinalDemand>()
        for key in Set(keys).sorted(by: { $0.i == $1.i ? $0.j < $1.j : $0.i < $1.i }) {
            guard reference.indices.contains(key.i), reference.indices.contains(key.j), key.i < key.j,
                  reference.indices.contains(successors[key.i]), reference.indices.contains(successors[key.j]) else { return nil }
            let material = CoveragePair(key.i, successors[key.i], key.j, successors[key.j])
            guard Set(material.vertices).count == 4,
                  let state = try? owner.state(for: material, in: root),
                  case let .ordered(slot, side) = state, slot == 0, side == 1 else { return nil }
            // Narrow captured family: actual Ordered(slot0,+1), horizontal exact
            // contact, positive x direction on BOTH material edges and overlap.
            // The longitudinal +1 comes from epoch coordinate ordering, not side.
            let pair = RestorationPair(i: key.i, j: key.j, edge: key.i,
                a: key.j, b: successors[key.j], sign: Double(side))
            guard SoftBalloon.restorationFixedAxisConstructionNormal(pair,
                      reference: reference, successors: successors) == nil,
                  SoftBalloon.restorationExactOverlapConstructionNormal(pair,
                      reference: reference, successors: successors) != nil else { return nil }
            do {
                let y = try RestorationInterval(reference[key.i].y)
                for v in material.vertices {
                    let gap = try RestorationInterval(reference[v].y) - y
                    guard gap.isExactZero else { return nil }
                }
                for e in [key.i, key.j] {
                    let f = successors[e]
                    let x = try RestorationInterval(reference[f].x) - RestorationInterval(reference[e].x)
                    guard x.lo > 0 else { return nil }
                    demands.insert(RestorationLongitudinalDemand(edge: e, successor: f, coordinate: 0, sign: 1))
                }
            } catch { return nil }
        }
        let ordered = demands.sorted {
            if $0.edge != $1.edge { return $0.edge < $1.edge }
            if $0.successor != $1.successor { return $0.successor < $1.successor }
            if $0.coordinate != $1.coordinate { return $0.coordinate < $1.coordinate }
            return $0.sign < $1.sign
        }
        guard !ordered.isEmpty, ordered.count <= 128 else { return nil }
        return RestorationLongitudinalProof(owner: owner, root: root, demands: ordered)
    }

    /// Row/domain data only; no owner/root or admission authority escapes.
    struct RestorationLongitudinalConstruction {
        let rows: [RestorationRow]
        fileprivate let reconstruction: RestorationOrderedChartConstruction
        fileprivate let edges: [(Int, Int)]

        func contains(delta: [Vector2], candidate: [Vector2]) -> Bool {
            reconstruction.contains(delta: delta, candidate: candidate)
        }
        func strictPositiveGaps(candidate: [Vector2]) -> Bool {
            guard candidate.count == reconstruction.anchor.count else { return false }
            do {
                for (e, f) in edges {
                    let gap = try RestorationInterval(candidate[f].x) - RestorationInterval(candidate[e].x)
                    guard gap.lo > 0 else { return false }
                }
                return true
            } catch { return false }
        }
    }

    /// Component experiment only, restricted to genuine current Ordered contact.
    /// Exactly +/-1 x gradients and outward anchor offset plus positive ULP reserve.
    func restorationAuthenticatedHorizontalLongitudinalRows(_ keys: [RestorationPairKey],
        reference: [Vector2], anchor: [Vector2], successors: [Int], correctionLimit: Double)
        -> RestorationLongitudinalConstruction? {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        SoftBalloon.provenancePolicyLock.lock(); defer { SoftBalloon.provenancePolicyLock.unlock() }
        guard anchor.count == vertexCount, anchor.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              correctionLimit.isFinite, correctionLimit > 0,
              SoftBalloon.restorationFloatingPointSupported(),
              let proof = restorationHorizontalLongitudinalProof(keys, reference: reference, successors: successors),
              provenanceOwner === proof.owner, proof.owner.committed === proof.root else { return nil }
        do {
            let radius = try RestorationInterval(2) * RestorationInterval(correctionLimit)
            let ids = Set(proof.demands.flatMap { [$0.edge, $0.successor] }).sorted()
            var boxes: [(Int, RestorationInterval, RestorationInterval)] = []
            var ulps: [Int: Double] = [:]
            for i in ids {
                let ax = try RestorationInterval(anchor[i].x), ay = try RestorationInterval(anchor[i].y)
                let xlo = try ax - radius, xhi = try ax + radius
                let ylo = try ay - radius, yhi = try ay + radius
                let x = try RestorationInterval(xlo.lo, xhi.hi), y = try RestorationInterval(ylo.lo, yhi.hi)
                let mx = Swift.max(abs(x.lo), abs(x.hi)).nextUp
                guard mx.isFinite, mx.nextUp.isFinite else { return nil }
                let ulp = SoftBalloon.halfULP(mx)
                guard ulp.isFinite, ulp >= 0 else { return nil }
                boxes.append((i, x, y)); ulps[i] = ulp
            }
            var rows: [RestorationRow] = [], edges: [(Int, Int)] = []
            for demand in proof.demands {
                guard demand.coordinate == 0, demand.sign == 1 else { return nil }
                let e = demand.edge, f = demand.successor
                let sum = try RestorationInterval(ulps[e]!) + RestorationInterval(ulps[f]!)
                let reserve = try RestorationInterval(2) * sum
                guard reserve.hi.isFinite, reserve.hi > 0 else { return nil }
                let offset = try RestorationInterval(anchor[e].x) - RestorationInterval(anchor[f].x)
                let rhs = try offset + RestorationInterval(reserve.hi)
                var g = [Vector2](repeating: .zero, count: vertexCount)
                g[e].x = -1; g[f].x = 1
                rows.append(RestorationRow(coefficients: g, rhs: rhs.hi,
                    name: "self_longitudinal_\(e)_\(f)_x_1"))
                edges.append((e, f))
            }
            let reconstruction = RestorationOrderedChartConstruction(rows: rows, anchor: anchor, boxes: boxes)
            return RestorationLongitudinalConstruction(rows: rows, reconstruction: reconstruction, edges: edges)
        } catch { return nil }
    }
    // END component-only authenticated horizontal longitudinal construction.

    /// Geometry alone supplies no side. Only the authenticated instance caller
    /// may use an existing Ordered chart for these all-four-exact-zero gaps.
    private static func restorationExactOverlapConstructionNormal(_ pair: RestorationPair,
        reference: [Vector2], successors: [Int]) -> Vector2? {
        let f = successors[pair.edge], edge = reference[f] - reference[pair.edge]
        let normal = Vector2(x: -edge.y * pair.sign, y: edge.x * pair.sign)
        guard normal.x.isFinite, normal.y.isFinite, normal.lengthSquared.isFinite,
              normal.lengthSquared > 0 else { return nil }
        do {
            let nx = try RestorationInterval(normal.x), ny = try RestorationInterval(normal.y)
            for v in [pair.a, pair.b] {
                for w in [pair.edge, f] {
                    let dx = try RestorationInterval(reference[v].x) - RestorationInterval(reference[w].x)
                    let dy = try RestorationInterval(reference[v].y) - RestorationInterval(reference[w].y)
                    let x = try nx * dx, y = try ny * dy, gap = try x + y
                    guard gap.isExactZero else { return nil }
                }
            }
            // A common strictly ordered coordinate proves both material edges
            // interval-nondegenerate and their collinear overlap strictly positive.
            // Point touch, disjoint intervals and merely-contains-zero fail closed.
            for component in 0..<2 {
                func coordinate(_ v: Int) throws -> RestorationInterval {
                    try RestorationInterval(component == 0 ? reference[v].x : reference[v].y)
                }
                let e0 = try coordinate(pair.edge), e1 = try coordinate(f)
                let a0 = try coordinate(pair.a), a1 = try coordinate(pair.b)
                let de = try e1 - e0, da = try a1 - a0
                guard (de.lo > 0 || de.hi < 0), (da.lo > 0 || da.hi < 0) else { continue }
                let eLow = de.lo > 0 ? e0 : e1, eHigh = de.lo > 0 ? e1 : e0
                let aLow = da.lo > 0 ? a0 : a1, aHigh = da.lo > 0 ? a1 : a0
                let overlapEA = try eHigh - aLow, overlapAE = try aHigh - eLow
                if overlapEA.lo > 0 && overlapAE.lo > 0 { return normal }
            }
            return nil
        } catch { return nil }
    }

    // Exact original four-row arithmetic/order, shared by legacy and the fresh
    // authenticated construction route. Its normal has already been validated.
    private static func restorationFixedAxisRows(_ pair: RestorationPair,
        normal: Vector2, anchor: [Vector2], successors: [Int]) -> [RestorationRow]? {
        var rows: [RestorationRow] = []
        let u = 1.1102230246251565e-16, gamma8 = 8 * u / (1 - 8 * u)
        for v in [pair.a, pair.b] {
            for w in [pair.edge, successors[pair.edge]] {
                var gradient = [Vector2](repeating: .zero, count: anchor.count)
                gradient[v] = normal; gradient[w] = -normal
                let d = anchor[v] - anchor[w]
                // Construction roundoff only. Zero-gap, cap and full-motion
                // acceptance remain strict and use the actual rounded endpoint.
                let ex = 2 * (halfULP(anchor[v].x) + halfULP(anchor[w].x))
                let ey = 2 * (halfULP(anchor[v].y) + halfULP(anchor[w].y))
                let reconstruction = abs(normal.x) * ex + abs(normal.y) * ey
                let evaluation = gamma8 * (abs(normal.x) * abs(d.x) + abs(normal.y) * abs(d.y))
                let rhs = -normal.dot(d) + reconstruction + evaluation
                guard rhs.isFinite, reconstruction.isFinite, evaluation.isFinite else { return nil }
                rows.append(RestorationRow(coefficients: gradient, rhs: rhs,
                    name: "self_axis_\(pair.i)_\(pair.j)_\(v)_\(w)"))
            }
        }
        return rows
    }

    struct RestorationPairKey: Hashable {
        let i: Int, j: Int
    }

    /// A path exemption needs certified strict intersection, not merely a
    /// cancellation-sensitive raw predicate. Unknown signs fail closed.
    func certifiedCountedPairSet(in q: [Vector2]) -> Set<RestorationPairKey>? {
        guard q.count == vertexCount, q.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        func orientation(_ a: Vector2, _ b: Vector2, _ c: Vector2) throws -> RestorationInterval {
            let x = try RestorationInterval(b.x) - RestorationInterval(a.x)
            let y = try RestorationInterval(b.y) - RestorationInterval(a.y)
            let px = try RestorationInterval(c.x) - RestorationInterval(a.x)
            let py = try RestorationInterval(c.y) - RestorationInterval(a.y)
            return try x * py - y * px
        }
        func opposite(_ a: RestorationInterval, _ b: RestorationInterval) -> Bool {
            (a.lo > 0 && b.hi < 0) || (a.hi < 0 && b.lo > 0)
        }
        var result = Set<RestorationPairKey>()
        for (i, j) in countedPairs(in: q) {
            let a = q[i], b = q[nextVertex[i]], c = q[j], d = q[nextVertex[j]]
            do {
                let ac = try orientation(a, b, c), ad = try orientation(a, b, d)
                let ca = try orientation(c, d, a), cb = try orientation(c, d, b)
                guard opposite(ac, ad), opposite(ca, cb) else { return nil }
            } catch { return nil }
            result.insert(RestorationPairKey(i: i, j: j))
        }
        return result
    }

    /// Strict historical branch selection is separate from its nonlinear final
    /// verification. Linearized QP inequalities alone do not certify these signs.
    func restorationPairSideCertified(_ pair: RestorationPair, in q: [Vector2]) -> Bool {
        guard q.count == vertexCount else { return false }
        let e = pair.edge, f = nextVertex[e]
        for v in [pair.a, pair.b] {
            do {
                let x = try RestorationInterval(q[f].x) - RestorationInterval(q[e].x)
                let y = try RestorationInterval(q[f].y) - RestorationInterval(q[e].y)
                let px = try RestorationInterval(q[v].x) - RestorationInterval(q[e].x)
                let py = try RestorationInterval(q[v].y) - RestorationInterval(q[e].y)
                let determinant = try x * py - y * px
                if pair.sign > 0 {
                    if determinant.lo < 0 { return false }
                } else if determinant.hi > 0 { return false }
            } catch { return false }
        }
        return true
    }

    /// One whole-domain certificate with the original work limits. Only known
    /// proper crossings at the declared start are excluded; ambiguous clean
    /// pairs remain in the domain and must themselves be certified.
    func certifyInitiallyCleanMotion(from a: [Vector2], to b: [Vector2],
                                      crossedAtStart: Set<RestorationPairKey>,
                                      workBudget: RestorationWorkBudget? = nil) -> RestorationMotionResult {
        let budget = workBudget ?? RestorationWorkBudget()
        return budget.certify(from: a, to: b, successors: nextVertex) { i, j in
            isTrueSelfIntersectionPair(i, j) && !crossedAtStart.contains(RestorationPairKey(i: i, j: j))
        }
    }

    /// Diagnostic value snapshots only. The first residual event per body is
    /// bounded independently of solver work and never changes admission policy.
    private func recordResidualCCDSeed(input: [Vector2], seed: [Vector2], reference: [Vector2],
                                       passes: Int, correctionLimit: Double) -> Bool {
        terminalResidualCCDSeeds += 1
        guard terminalFirstResidualCCDWitness == nil else {
            terminalResidualCCDWitnessesSkipped += 1
            return false
        }
        let vertexLimit = 256, watchLimit = 4096
        func number(_ x: Double) -> Any { x.isFinite ? x as Any : String(describing: x) }
        func coordinates(_ q: [Vector2]) -> [[Any]] {
            q.prefix(vertexLimit).map { [number($0.x), number($0.y)] }
        }
        terminalFirstResidualCCDWitness = [
            "terminalCall": terminalConstraintCalls, "residualOrdinal": terminalResidualCCDSeeds,
            "restorationAttemptsBefore": contactOrientationAttempts, "restorationCommitsBefore": contactOrientationCommits,
            "reason": "ccd_residual_body_self_intersection", "vertexCount": vertexCount,
            "vertexLimit": vertexLimit, "verticesTruncated": vertexCount > vertexLimit,
            "inputCount": input.count, "seedCount": seed.count, "referenceCount": reference.count,
            "input": coordinates(input), "seed": coordinates(seed), "reference": coordinates(reference),
            "masses": workingMasses.prefix(vertexLimit).map(number),
            "successors": Array(nextVertex.prefix(vertexLimit)),
            "predecessors": Array(prevVertex.prefix(vertexLimit)),
            "restEdgeLengths": restEdgeLengths.prefix(vertexLimit).map(number),
            "lambdaMax": number(law.lambdaMax), "correctionLimit": number(correctionLimit),
            "watchCount": selfCCDWatch.count, "watchLimit": watchLimit,
            "watchTruncated": selfCCDWatch.count > watchLimit,
            "watch": selfCCDWatch.prefix(watchLimit).map { [Int($0.0), Int($0.1)] },
            "performedCCDPasses": passes, "maximumCCDPasses": ContactSolver.selfCCDPasses,
            "clampStep": number(ContactSolver.selfCCDClampStep),
            "rigidCompensation": ContactSolver.untangleRigidCompensation,
            "minimumRing": ContactSolver.selfCCDMinRing,
            "countedMinimumRing": SoftBalloon.foldSelfIntersectionMinRing,
            "nozzleVertexIDs": nozzle.map { regions[$0.regionIndex].vertexIDs } ?? []]
        return true
    }

    private static func halfULP(_ x: Double) -> Double {
        0.5 * Swift.max(x.nextUp - x, x - x.nextDown)
    }

    /// Numerical construction margin only. Final geometry is checked against
    /// the original cap/representation policy, with no material slack.
    private static func restorationLengthRoundoff(_ a: Vector2, _ b: Vector2) -> Double {
        let ua = Vector2(x: halfULP(a.x), y: halfULP(a.y))
        let ub = Vector2(x: halfULP(b.x), y: halfULP(b.y))
        let e = Double.ulpOfOne, gamma = 5 * e / (1 - 5 * e)
        return ua.length + ub.length + gamma * a.distance(to: b)
    }

    private static func restorationAreaRoundoff(_ q: [Vector2], ids: [Int]) -> Double {
        let n = ids.count, origin = q[ids[0]], e = Double.ulpOfOne
        var error = 0.0, terms = 0.0
        let u = ids.map { Vector2(x: halfULP(q[$0].x), y: halfULP(q[$0].y)) }
        for k in ids.indices {
            let next = (k + 1) % n, prev = (k + n - 1) % n
            let gradient = Vector2(x: 0.5 * (q[ids[next]].y - q[ids[prev]].y),
                                   y: 0.5 * (q[ids[prev]].x - q[ids[next]].x))
            error += abs(gradient.x) * u[k].x + abs(gradient.y) * u[k].y
                + 0.5 * (u[k].x * u[next].y + u[k].y * u[next].x)
            let a = q[ids[k]] - origin, b = q[ids[next]] - origin
            terms += abs(a.x * b.y) + abs(a.y * b.x)
        }
        let operations = Double(3 * n), gamma = operations * e / (1 - operations * e)
        return error + 0.5 * gamma * terms
    }

    /// One policy shared by supporting rows and terminal acceptance. An outside
    /// prior defect is an invariant-preservation bound, never a material target.
    struct RestorationCapCheck {
        let edge: Int, successor: Int
        let isPrimary: Bool
        let sourceCap: Double, entryLength: Double, anchorLength: Double, candidateLength: Double
        let bound: Double
        var valid: Bool {
            sourceCap.isFinite && sourceCap > 0 && entryLength.isFinite && entryLength >= 0
                && anchorLength.isFinite && anchorLength >= 0 && candidateLength.isFinite && candidateLength >= 0
                && bound.isFinite && bound > 0
        }
        var accepted: Bool { valid && candidateLength <= bound }
        var diagnostic: [String: Any] {
            func finite(_ x: Double) -> Any { x.isFinite ? x as Any : NSNull() }
            return ["edge": edge, "successor": successor, "isPrimary": isPrimary,
                "policy": isPrimary ? "strict_primary_source_cap" : "outside_no_new_or_worsened_defect",
                "sourceCapM": finite(sourceCap), "preCCDLengthM": finite(entryLength),
                "postCCDLengthM": finite(anchorLength), "candidateLengthM": finite(candidateLength),
                "preCCDExcessM": finite(Swift.max(0, entryLength - sourceCap)),
                "postCCDExcessM": finite(Swift.max(0, anchorLength - sourceCap)),
                "candidateExcessM": finite(Swift.max(0, candidateLength - sourceCap)),
                "acceptanceBoundM": finite(bound)]
        }
    }

    static func restorationCapCheck(edge: Int, successor: Int, sourceCap: Double,
        entryLength: Double, anchorLength: Double, candidateLength: Double, isPrimary: Bool) -> RestorationCapCheck {
        RestorationCapCheck(edge: edge, successor: successor, isPrimary: isPrimary,
            sourceCap: sourceCap, entryLength: entryLength, anchorLength: anchorLength,
            candidateLength: candidateLength, bound: isPrimary ? sourceCap : Swift.max(sourceCap, entryLength))
    }

    func restorationCapCheck(_ i: Int, entry: [Vector2], anchor: [Vector2], candidate: [Vector2],
                             primaryVertices: Set<Int>) -> RestorationCapCheck {
        let j = nextVertex[i]
        return SoftBalloon.restorationCapCheck(edge: i, successor: j,
            sourceCap: law.lambdaMax * restEdgeLengths[i] * 2.0,
            entryLength: entry[i].distance(to: entry[j]), anchorLength: anchor[i].distance(to: anchor[j]),
            candidateLength: candidate[i].distance(to: candidate[j]),
            isPrimary: primaryVertices.contains(i) || primaryVertices.contains(j))
    }

    private func recordCapRejection(_ witness: RestorationCapCheck, reason: String) {
        var row = witness.diagnostic
        row["attempt"] = contactOrientationAttempts
        row["outerPass"] = contactOrientationLastOuterPasses
        row["reason"] = reason
        terminalCapRejectionWitnesses.append(row)
        if terminalCapRejectionWitnesses.count > 8 {
            terminalCapRejectionWitnesses.remove(at: 1); terminalCapWitnessesDropped += 1
        }
    }

    enum RestorationProposalFailure {
        // Only the historical-side construction refusal may supply this value.
        // It is not a side witness or permission to skip physical coverage.
        case historicalPairSideUnresolved(reference: [Vector2])
    }

    struct CoupledRestorationProposal {
        var points: [Vector2]?
        var attempted: Bool
        var reason: String
        var primaryCapVertices: Set<Int> = []
        var historicalPairs: [RestorationPair] = []
        var retainedHardFeatures: [(vertex: Int, normal: Vector2, offset: Double)] = []
        var coverageStage: CoverageStage? = nil
        var typedFailure: RestorationProposalFailure? = nil
    }

    /// A private numerical path is not the physical accepted motion. Only the
    /// terminal target owner can supply its immutable epoch, and every other
    /// endpoint/material gate must already pass before trying this fallback.
    static func restorationTargetEpochFallbackReady(isTargetMode: Bool,
        isInvalidSeedMode: Bool = false, invalidSeedReferenceMatchesEpoch: Bool = false, hasEpochReference: Bool,
        endpointPairCount: Int, privatePathFailed: Bool, newCaps: Bool, featureChanged: Bool,
        capsFeasible: Bool, capDomainsFeasible: Bool, planesFeasible: Bool, historicalSidesFeasible: Bool,
        nozzleFeasible: Bool) -> Bool {
        (isTargetMode != isInvalidSeedMode) && (!isInvalidSeedMode || invalidSeedReferenceMatchesEpoch)
            && hasEpochReference && endpointPairCount == 0 && privatePathFailed
            && !newCaps && !featureChanged && capsFeasible && capDomainsFeasible && planesFeasible
            && historicalSidesFeasible && nozzleFeasible
    }

    /// Fixed-anchor mass-metric inequality restoration. Nothing in this method
    /// writes positions, velocity history, CCD reference, watch or material data.
    func coupledRestorationProposal(anchor: [Vector2], combinedOrigin: [Vector2],
        correctionLimit: Double, featureQuery: HardContactFeatureQuery?,
        validate: (([Vector2], [Int]) -> String?)?, invalidSeedReference: [Vector2]? = nil,
        acceptedMotionReference: [Vector2]? = nil, initialPrimaryVertices: Set<Int> = [],
        initialMotionPair: [Int]? = nil, originalRestorationAnchor: [Vector2]? = nil,
        workBudget: RestorationWorkBudget? = nil,
        targetEpochAdmissionReference: [Vector2]? = nil,
        requiredHistoricalPairs: [RestorationPair] = [],
        initialHardFeatures: [(vertex: Int, normal: Vector2, offset: Double)] = []) -> CoupledRestorationProposal {
        let invalidSeedMode = invalidSeedReference != nil
        let acceptedMotionMode = acceptedMotionReference != nil
        let budget = workBudget ?? RestorationWorkBudget()
        let diagnosticMode = acceptedMotionMode ? "accepted_motion" : (invalidSeedMode ? "invalid_seed" : "target")
        emitTerminalReplay("proposal_input", ["mode": diagnosticMode, "sharedOuterPasses": budget.nonlinearPasses,
            "motionCalls": budget.motionCalls, "anchor": SoftBalloon.replayPoints(anchor),
            "combinedOrigin": SoftBalloon.replayPoints(combinedOrigin),
            "originalRestorationAnchor": originalRestorationAnchor.map { SoftBalloon.replayPoints($0) as Any } ?? NSNull(),
            "acceptedMotionReference": acceptedMotionReference.map { SoftBalloon.replayPoints($0) as Any } ?? NSNull(),
            "targetEpochAdmissionReference": targetEpochAdmissionReference.map { SoftBalloon.replayPoints($0) as Any } ?? NSNull(),
            "invalidSeedReference": invalidSeedReference.map { SoftBalloon.replayPoints($0) as Any } ?? NSNull(),
            "initialMotionPair": initialMotionPair.map { $0 as Any } ?? NSNull(),
            "initialPrimary": Array(initialPrimaryVertices.sorted().prefix(256)), "initialPrimaryCount": initialPrimaryVertices.count,
            "requiredHistoricalPairs": SoftBalloon.replayPairs(requiredHistoricalPairs), "requiredHistoricalPairCount": requiredHistoricalPairs.count,
            "initialHardFeatures": SoftBalloon.replayFeatures(initialHardFeatures), "initialHardFeatureCount": initialHardFeatures.count,
            "correctionLimit": SoftBalloon.replayBits(correctionLimit),
            "overflow": initialPrimaryVertices.count > 256 || requiredHistoricalPairs.count > 128 || initialHardFeatures.count > 512])
        guard anchor.count == vertexCount, combinedOrigin.count == vertexCount else {
            return CoupledRestorationProposal(points: nil, attempted: false, reason: "invalid_restoration_input_count")
        }
        if acceptedMotionMode {
            for pair in requiredHistoricalPairs {
                guard [pair.i, pair.j, pair.edge, pair.a, pair.b].allSatisfy({ anchor.indices.contains($0) }),
                      nextVertex.indices.contains(pair.i), nextVertex.indices.contains(pair.j),
                      pair.i < pair.j, pair.sign == 1 || pair.sign == -1,
                      isTrueSelfIntersectionPair(pair.i, pair.j) else {
                    return CoupledRestorationProposal(points: nil, attempted: false, reason: "invalid_required_historical_pair")
                }
                guard anchor.indices.contains(nextVertex[pair.i]), anchor.indices.contains(nextVertex[pair.j]) else {
                    return CoupledRestorationProposal(points: nil, attempted: false, reason: "invalid_required_historical_pair")
                }
                let firstEdge = pair.edge == pair.i && pair.a == pair.j && pair.b == nextVertex[pair.j]
                let secondEdge = pair.edge == pair.j && pair.a == pair.i && pair.b == nextVertex[pair.i]
                guard firstEdge || secondEdge else {
                    return CoupledRestorationProposal(points: nil, attempted: false, reason: "invalid_required_historical_pair")
                }
            }
        }
        guard let nz = nozzle, regions.indices.contains(nz.regionIndex) else {
            return CoupledRestorationProposal(points: invalidSeedMode || acceptedMotionMode ? nil : anchor, attempted: false,
                                               reason: acceptedMotionMode ? "accepted_motion_no_nozzle"
                                                   : (invalidSeedMode ? "invalid_seed_no_nozzle" : "no_nozzle"),
                                               primaryCapVertices: initialPrimaryVertices)
        }
        let ids = regions[nz.regionIndex].vertexIDs
        let initial = SoftBalloon.nozzleOrientationMeasure(anchor, ids: ids)
        var planes = hardContactPlanes, invalid = invalidHardContactFeature
        func merge(_ features: [(vertex: Int, normal: Vector2, offset: Double)]) -> Bool {
            var changed = false
            for feature in features {
                let i = feature.vertex, normal = feature.normal, offset = feature.offset
                guard anchor.indices.contains(i), normal.x.isFinite, normal.y.isFinite,
                      normal.lengthSquared.isFinite, normal.lengthSquared > 0, offset.isFinite else {
                    invalid = true; continue
                }
                if let k = planes[i]?.firstIndex(where: { $0.normal == normal }) {
                    if offset > planes[i]![k].offset {
                        planes[i]![k] = HardContactPlane(normal: normal, offset: offset); changed = true
                    }
                } else {
                    planes[i, default: []].append(HardContactPlane(normal: normal, offset: offset)); changed = true
                }
            }
            return changed
        }
        func retainedFeatures() -> [(vertex: Int, normal: Vector2, offset: Double)] {
            planes.keys.sorted().flatMap { i in
                planes[i]!.map { (vertex: i, normal: $0.normal, offset: $0.offset) }
            }
        }
        _ = merge(initialHardFeatures)
        let queryResult = provenanceObserve { featureQuery?(anchor, Array(anchor.indices)) }
        emitTerminalReplay("query_result", ["mode": diagnosticMode, "queryKind": "initial", "pass": 0,
            "queried": featureQuery != nil, "features": SoftBalloon.replayFeatures(queryResult?.features ?? []),
            "featureCount": queryResult?.features.count ?? 0, "rejection": (queryResult?.rejection).map { $0 as Any } ?? NSNull(),
            "overflow": (queryResult?.features.count ?? 0) > 512])
        if let features = queryResult?.features { _ = merge(features) }
        let hardFeasible = planes.allSatisfy { i, ps in ps.allSatisfy { $0.contains(anchor[i]) } }
        // Primary support is geometric provenance, not every nonzero QP component.
        // Supporting no-worsening rows never promote an unrelated old defect.
        var primaryVertices = initialPrimaryVertices
        if let a = initial, a.area <= 0 || a.floatArea <= 0 { primaryVertices.formUnion(ids) }
        for (i, ps) in planes where ps.contains(where: { !$0.contains(anchor[i]) }) { primaryVertices.insert(i) }
        let ccdCapNeedsRepair = anchor.indices.contains { i in
            let j = nextVertex[i]
            return anchor[j] - anchor[i] != combinedOrigin[j] - combinedOrigin[i]
                && !restorationCapCheck(i, entry: combinedOrigin, anchor: anchor, candidate: anchor,
                                        primaryVertices: []).accepted
        }
        // Positive representable already-valid states keep their exact coordinates,
        // even when below the repair-only numerical construction margin.
        if !invalidSeedMode, !acceptedMotionMode, queryResult?.rejection == nil, let a = initial, a.area > 0, a.floatArea > 0,
           hardFeasible, !invalid, !ccdCapNeedsRepair {
            return CoupledRestorationProposal(points: anchor, attempted: false, reason: "already_valid",
                                               primaryCapVertices: [], retainedHardFeatures: retainedFeatures())
        }
        // A free nozzle can invert during internal projection without creating a
        // counted body crossing or hard-contact feature. Route that invalid
        // orientation through the same bounded, fully certified restoration.
        let nozzleNeedsRepair = initial.map { $0.area <= 0 || $0.floatArea <= 0 } ?? false
        guard invalidSeedMode || acceptedMotionMode || nozzleNeedsRepair || !planes.isEmpty || invalid || queryResult?.rejection != nil || ccdCapNeedsRepair else {
            return CoupledRestorationProposal(points: anchor, attempted: false, reason: "free_nozzle_outside_scope")
        }
        contactOrientationAttempts += 1
        contactOrientationLastProposedCorrection = 0
        contactOrientationLastOuterPasses = budget.nonlinearPasses
        if budget.nonlinearPasses == 0 { contactOrientationLastQPPivots = 0 }
        contactOrientationLastUnresolvedPriorCaps = 0
        func reject(_ reason: String) -> CoupledRestorationProposal {
            contactOrientationRejections[reason, default: 0] += 1
            contactOrientationLastReason = reason
            return CoupledRestorationProposal(points: nil, attempted: true, reason: reason)
        }
        if let reason = queryResult?.rejection { return reject(reason) }
        guard initial != nil, !invalid, anchor.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              workingMasses.allSatisfy({ $0.isFinite && $0 > 0 }) else { return reject("nonfinite_or_invalid_input") }
        guard let validate else { return reject("missing_hard_geometry_validator") }
        guard !correctionLimit.isNaN, correctionLimit > 0 else { return reject("invalid_correction_budget") }
        guard !acceptedMotionMode || !invalidSeedMode else { return reject("ambiguous_motion_reference_modes") }
        if let original = originalRestorationAnchor {
            guard original.count == vertexCount, original.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
                return reject("invalid_original_restoration_anchor")
            }
        }
        var caps = Set<Int>(), pairRows: [RestorationPair] = []
        var seedCrossed = Set<RestorationPairKey>()
        if let reference = invalidSeedReference {
            guard reference.count == vertexCount, combinedOrigin.count == vertexCount,
                  reference.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
                  countedPairs(in: reference).isEmpty else { return reject("invalid_historical_topology_reference") }
            guard let certifiedSeed = certifiedCountedPairSet(in: anchor),
                  let originCrossed = certifiedCountedPairSet(in: combinedOrigin) else {
                return reject("initial_crossing_classification_unresolved")
            }
            seedCrossed = certifiedSeed
            guard !seedCrossed.isEmpty else { return reject("invalid_seed_without_counted_crossing") }
            let required = seedCrossed.union(originCrossed).sorted { $0.i == $1.i ? $0.j < $1.j : $0.i < $1.i }
            for key in required {
                guard let pair = restorationPair(key.i, key.j, anchor: reference) else {
                    var failure = reject("historical_pair_side_unresolved")
                    failure.historicalPairs = pairRows
                    failure.primaryCapVertices = primaryVertices
                    // Do not allocate an oversized identity-candidate feature copy.
                    var featureCount = 0
                    for features in planes.values {
                        guard features.count <= 512 - featureCount else { return failure }
                        featureCount += features.count
                    }
                    failure.retainedHardFeatures = retainedFeatures()
                    failure.typedFailure = .historicalPairSideUnresolved(reference: reference)
                    return failure
                }
                pairRows.append(pair)
                primaryVertices.formUnion([key.i, nextVertex[key.i], key.j, nextVertex[key.j]])
            }
        } else {
            guard countedPairs(in: anchor).isEmpty else { return reject("input_counted_crossing_unresolved") }
        }
        if let reference = acceptedMotionReference {
            guard reference.count == vertexCount, combinedOrigin.count == vertexCount,
                  reference.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
                  countedPairs(in: reference).isEmpty else { return reject("invalid_accepted_motion_reference") }
            guard originalRestorationAnchor != nil else { return reject("missing_original_restoration_anchor") }
            guard initialPrimaryVertices.allSatisfy({ anchor.indices.contains($0) }),
                  let initialPair = initialMotionPair, initialPair.count == 2,
                  anchor.indices.contains(initialPair[0]), anchor.indices.contains(initialPair[1]),
                  initialPair[0] < initialPair[1], isTrueSelfIntersectionPair(initialPair[0], initialPair[1]) else {
                return reject("invalid_initial_motion_pair")
            }
            for pair in requiredHistoricalPairs where !pairRows.contains(where: { $0.i == pair.i && $0.j == pair.j }) {
                pairRows.append(pair)
            }
            if !pairRows.contains(where: { $0.i == initialPair[0] && $0.j == initialPair[1] }) {
                guard let pair = restorationPair(initialPair[0], initialPair[1], anchor: reference) else {
                    return reject("accepted_motion_pair_side_unresolved")
                }
                pairRows.append(pair)
            }
            primaryVertices.formUnion([initialPair[0], nextVertex[initialPair[0]], initialPair[1], nextVertex[initialPair[1]]])
        }
        var hardPlaneInwardRHS: [RestorationHardPlaneKey: Double] = [:]
        var linearization = anchor
        // Global fixed-axis mode remains accepted-motion only. The two demand
        // registries are local to this proposal and preserve authenticated sides.
        var fixedAxisMode = false
        var selectiveAxes = Set<RestorationPairKey>()
        var nozzleAreaInwardMargin = 0.0
        // Key-only feedback from the existing failed physical target fallback.
        // It never relabels the private anchor, pairRows or their selected signs.
        var targetLongitudinalDemands = Set<RestorationPairKey>()
        // Key-only accepted-motion feedback for a freshly authenticated Free,
        // horizontally disjoint physical epoch. Never invent RestorationPair.sign
        // or retain owner/root/rows as a physical admission grant.
        var acceptedMotionFreeDisjointDemands = Set<RestorationPairKey>()
        var historicalCuts = Set<RestorationPairKey>()
        var capCurvatureRadii: [Int: Double] = [:]
        var historicalCurvature = Set<RestorationPairKey>()
        var historicalRadii: [RestorationPairKey: Double] = [:]
        func relation(_ i: Int, _ j: Int) -> RestorationPairKey {
            RestorationPairKey(i: Swift.min(i, j), j: Swift.max(i, j))
        }
        func orderedRelations() -> [RestorationPairKey] {
            historicalRadii.keys.sorted { $0.i == $1.i ? $0.j < $1.j : $0.i < $1.i }
        }
        var lastBudgetPassSummary: [String: Any]?
        emitTerminalReplay("proposal_ready", ["mode": diagnosticMode, "sharedOuterPasses": budget.nonlinearPasses,
            "motionCalls": budget.motionCalls, "primary": Array(primaryVertices.sorted().prefix(256)),
            "primaryCount": primaryVertices.count, "planes": SoftBalloon.replayFeatures(retainedFeatures()),
            "planeCount": planes.values.reduce(0) { $0 + $1.count }, "pairs": SoftBalloon.replayPairs(pairRows),
            "pairCount": pairRows.count, "caps": Array(caps.sorted().prefix(256)),
            "overflow": primaryVertices.count > 256 || planes.values.reduce(0, { $0 + $1.count }) > 512 || pairRows.count > 128])
        func checkCap(_ i: Int, _ q: [Vector2]) -> RestorationCapCheck {
            restorationCapCheck(i, entry: combinedOrigin, anchor: anchor, candidate: q,
                                primaryVertices: primaryVertices)
        }
        func closeCaps(_ q: [Vector2]) -> Bool {
            var any = false, again = true
            while again {
                again = false
                // Scan every incident geometry, including neighbors displaced by a
                // supporting row. Only genuine primary closure expands strict scope.
                for i in q.indices {
                    let check = checkCap(i, q)
                    if !check.accepted {
                        if caps.insert(i).inserted { any = true }
                        if check.isPrimary {
                            if primaryVertices.insert(i).inserted { again = true; any = true }
                            if primaryVertices.insert(nextVertex[i]).inserted { again = true; any = true }
                        }
                    }
                }
            }
            return any
        }
        while budget.consumeNonlinearPass() {
            contactOrientationLastOuterPasses = budget.nonlinearPasses
            _ = closeCaps(linearization)
            let capsAtPassStart = caps
            let pairsAtPassStart = Set(pairRows.map { RestorationPairKey(i: $0.i, j: $0.j) })
            var rows: [RestorationRow] = []
            var representedHardPlanes: [(key: RestorationHardPlaneKey, rhs: Double)] = []
            var orderedChartConstructions: [RestorationOrderedChartConstruction] = []
            var targetLongitudinalConstructions: [RestorationLongitudinalConstruction] = []
            var acceptedMotionFreeDisjointConstructions: [RestorationFreeDisjointConstruction] = []
            var physicalRowVertices: [Int: [Int]] = [:]
            var diagnosticPassStage = "rows_pending"
            defer {
                emitTerminalReplay("pass_end", ["mode": diagnosticMode, "pass": budget.nonlinearPasses,
                    "stageReached": diagnosticPassStage, "rowCount": rows.count,
                    "terminalReasonAtReturn": terminalLastReason, "restorationReasonAtReturn": contactOrientationLastReason,
                    "motionCalls": budget.motionCalls])
            }
            func append(_ gradient: [Vector2], _ rhs: Double, _ name: String) {
                rows.append(RestorationRow(coefficients: gradient, rhs: rhs, name: name))
            }
            for i in planes.keys.sorted() {
                for plane in planes[i]! {
                    var g = [Vector2](repeating: .zero, count: vertexCount); g[i] = plane.normal
                    physicalRowVertices[rows.count] = [i]
                    let key = RestorationHardPlaneKey(vertex: i, normal: plane.normal, offset: plane.offset)
                    let baseRHS = plane.offset - anchor[i].dot(plane.normal)
                    let rhs = Swift.max(baseRHS, hardPlaneInwardRHS[key] ?? baseRHS)
                    representedHardPlanes.append((key: key, rhs: rhs))
                    append(g, rhs, "hard_\(i)")
                }
            }
            guard let a = SoftBalloon.nozzleOrientationMeasure(linearization, ids: ids) else { return reject("nonfinite_candidate") }
            var areaGradient = [Vector2](repeating: .zero, count: vertexCount)
            for k in ids.indices {
                let prev = ids[(k + ids.count - 1) % ids.count], next = ids[(k + 1) % ids.count]
                areaGradient[ids[k]] = Vector2(x: 0.5 * (linearization[next].y - linearization[prev].y),
                                              y: 0.5 * (linearization[prev].x - linearization[next].x))
            }
            let areaRoundoff = SoftBalloon.restorationAreaRoundoff(linearization, ids: ids)
            guard areaRoundoff.isFinite, areaRoundoff >= 0 else { return reject("invalid_area_roundoff_bound") }
            var areaRHS = a.safeArea + areaRoundoff - a.area
            for i in anchor.indices { areaRHS += areaGradient[i].dot(linearization[i] - anchor[i]) }
            if nozzleAreaInwardMargin > 0 {
                areaRHS = (areaRHS + nozzleAreaInwardMargin).nextUp
                guard areaRHS.isFinite else { return reject("nonfinite_nozzle_area_feedback") }
            }
            physicalRowVertices[rows.count] = ids
            append(areaGradient, areaRHS, "nozzle_orientation")
            for i in caps.sorted() {
                let j = nextVertex[i], edge = linearization[j] - linearization[i], length = edge.length
                let capCheck = checkCap(i, linearization), acceptanceBound = capCheck.bound
                guard length.isFinite, length > 0, capCheck.valid else {
                    recordCapRejection(capCheck, reason: "invalid_hard_cap")
                    return reject("invalid_hard_cap")
                }
                let direction = edge * (1 / length)
                var g = [Vector2](repeating: .zero, count: vertexCount); g[i] = direction; g[j] = -direction
                let inward = SoftBalloon.restorationLengthRoundoff(linearization[i], linearization[j])
                guard inward.isFinite, inward >= 0, acceptanceBound - inward > 0 else { return reject("invalid_cap_roundoff_bound") }
                var capRHS = length - (acceptanceBound - inward)
                if let radius = capCurvatureRadii[i] {
                    guard let radiusSquared = SoftBalloon.restorationCapRadiusSquared(radius) else {
                        return reject("cap_curvature_radius_unresolved")
                    }
                    let constructionCap = acceptanceBound - inward
                    capRHS = (length * length - constructionCap * constructionCap + radiusSquared.hi) / (2 * length)
                    guard capRHS.isFinite else { return reject("cap_curvature_construction_nonfinite") }
                }
                let rhs = capRHS
                    + g[i].dot(linearization[i] - anchor[i]) + g[j].dot(linearization[j] - anchor[j])
                append(g, rhs, capCheck.isPrimary ? "primary_hard_cap_\(i)" : "outside_no_worsening_\(i)")
            }
            func appendHistoricalRow(_ pair: RestorationPair) {
                let e = pair.edge, f = nextVertex[e], a = linearization[e], b = linearization[f]
                for v in [pair.a, pair.b] {
                    let p = linearization[v], sign = pair.sign
                    var g = [Vector2](repeating: .zero, count: vertexCount)
                    g[e] = Vector2(x: b.y - p.y, y: p.x - b.x) * sign
                    g[f] = Vector2(x: p.y - a.y, y: a.x - p.x) * sign
                    g[v] = Vector2(x: a.y - b.y, y: b.x - a.x) * sign
                    var rhs = -sign * (b - a).cross(p - a)
                    for i in [e, f, v] { rhs += g[i].dot(linearization[i] - anchor[i]) }
                    append(g, rhs, "self_\(pair.i)_\(pair.j)_\(v)")
                }
            }
            for pair in pairRows where !fixedAxisMode
                && !selectiveAxes.contains(RestorationPairKey(i: pair.i, j: pair.j)) {
                appendHistoricalRow(pair)
            }
            // Target and invalid-seed construction enforce the declared box.
            // Accepted-motion cap policy and actual domain checks are unchanged.
            if !acceptedMotionMode {
                for i in capCurvatureRadii.keys.sorted() {
                    let j = nextVertex[i]
                    guard let h = SoftBalloon.restorationCapTrustHalfWidth(capCurvatureRadii[i]!) else {
                        return reject("cap_trust_box_unresolved")
                    }
                    for component in 0..<2 {
                        for sign in [-1.0, 1.0] {
                            var g = [Vector2](repeating: .zero, count: vertexCount)
                            let center: Double, anchored: Double
                            if component == 0 {
                                g[j].x = sign; g[i].x = -sign
                                center = linearization[j].x - linearization[i].x
                                anchored = anchor[j].x - anchor[i].x
                            } else {
                                g[j].y = sign; g[i].y = -sign
                                center = linearization[j].y - linearization[i].y
                                anchored = anchor[j].y - anchor[i].y
                            }
                            append(g, sign * (center - anchored) - h, "cap_trust_\(i)_\(component)_\(sign)")
                        }
                    }
                }
            }
            for pair in pairRows where fixedAxisMode
                || selectiveAxes.contains(RestorationPairKey(i: pair.i, j: pair.j)) {
                // References were authenticated before entering this loop.
                // Clean targets use their anchor, never the physical epoch or
                // targetEpochAdmissionReference; invalid seeds use history.
                let reference = fixedAxisMode ? acceptedMotionReference : (invalidSeedReference ?? anchor)
                guard let reference,
                      let axisRows = restorationAuthenticatedFixedAxisRows(pair, reference: reference,
                          anchor: anchor, successors: nextVertex) else {
                    return reject("fixed_axis_construction_unresolved")
                }
                rows.append(contentsOf: axisRows)
                // Only the privately authenticated exact-zero overlap extension
                // receives chart guidance. Legacy strict/one-zero rows are intact.
                if acceptedMotionMode && fixedAxisMode
                    && SoftBalloon.restorationFixedAxisConstructionNormal(pair,
                        reference: reference, successors: nextVertex) == nil {
                    guard let construction = restorationAuthenticatedOrderedChartRows(pair,
                        reference: reference, anchor: anchor, linearization: linearization,
                        successors: nextVertex, correctionLimit: correctionLimit) else {
                        return reject("ordered_chart_construction_unresolved")
                    }
                    rows.append(contentsOf: construction.rows)
                    orderedChartConstructions.append(construction)
                }
            }
            if acceptedMotionMode && fixedAxisMode {
                for pair in requiredHistoricalPairs where historicalCuts.contains(RestorationPairKey(i: pair.i, j: pair.j)) {
                    appendHistoricalRow(pair)
                }
            }
            // |cross(deltaEdge, deltaVertex)| <= R_edge * R_vertex.
            // Rounded QP rows are only construction guidance: actual interval
            // history and rounded-coordinate domain gates still own acceptance.
            for pair in pairRows where historicalCurvature.contains(RestorationPairKey(i: pair.i, j: pair.j)) {
                let e = pair.edge, f = nextVertex[e]
                if selectiveAxes.contains(RestorationPairKey(i: pair.i, j: pair.j)) {
                    appendHistoricalRow(pair)
                }
                for v in [pair.a, pair.b] {
                    guard let edgeRadius = historicalRadii[relation(e, f)],
                          let vertexRadius = historicalRadii[relation(e, v)],
                          let remainder = SoftBalloon.restorationHistoricalRemainder(edgeRadius, vertexRadius),
                          let index = rows.firstIndex(where: { $0.name == "self_\(pair.i)_\(pair.j)_\(v)" }) else {
                        return reject("historical_curvature_construction_unresolved")
                    }
                    let row = rows[index], rhs = row.rhs + remainder
                    guard rhs.isFinite else { return reject("historical_curvature_construction_nonfinite") }
                    rows[index] = RestorationRow(coefficients: row.coefficients, rhs: rhs, name: row.name)
                }
            }
            for key in orderedRelations() {
                let i = key.i, j = key.j
                guard let h = SoftBalloon.restorationCapTrustHalfWidth(historicalRadii[key]!) else {
                    return reject("historical_trust_box_unresolved")
                }
                for component in 0..<2 {
                    for sign in [-1.0, 1.0] {
                        var g = [Vector2](repeating: .zero, count: vertexCount)
                        let center: Double, anchored: Double
                        if component == 0 {
                            g[j].x = sign; g[i].x = -sign
                            center = linearization[j].x - linearization[i].x
                            anchored = anchor[j].x - anchor[i].x
                        } else {
                            g[j].y = sign; g[i].y = -sign
                            center = linearization[j].y - linearization[i].y
                            anchored = anchor[j].y - anchor[i].y
                        }
                        append(g, sign * (center - anchored) - h, "history_trust_\(i)_\(j)_\(component)_\(sign)")
                    }
                }
            }
            // Separate physical-epoch construction only in the clean target
            // proposal. Authenticate one key at a time: unsupported private pairs
            // cannot suppress a qualifying actual Ordered episode.
            if !acceptedMotionMode && !invalidSeedMode, let epoch = targetEpochAdmissionReference {
                let demands = Set(pairRows.map { RestorationPairKey(i: $0.i, j: $0.j) })
                    .union(targetLongitudinalDemands).sorted { $0.i == $1.i ? $0.j < $1.j : $0.i < $1.i }
                var emitted = Set<RestorationLongitudinalDemand>(), authenticated: [[Int]] = []
                for key in demands {
                    guard let construction = restorationAuthenticatedHorizontalLongitudinalRows([key],
                        reference: epoch, anchor: anchor, successors: nextVertex, correctionLimit: correctionLimit) else { continue }
                    authenticated.append([key.i, key.j])
                    for (row, edge) in zip(construction.rows, construction.edges) {
                        let tuple = RestorationLongitudinalDemand(edge: edge.0, successor: edge.1, coordinate: 0, sign: 1)
                        if emitted.insert(tuple).inserted { rows.append(row) }
                    }
                    targetLongitudinalConstructions.append(construction)
                }
                if !demands.isEmpty {
                    emitTerminalReplay("target_longitudinal_rows", ["mode": diagnosticMode, "pass": budget.nonlinearPasses,
                        "demandKeys": demands.map { [$0.i, $0.j] }, "authenticatedKeys": authenticated,
                        "fallbackDemandKeys": targetLongitudinalDemands.sorted { $0.i == $1.i ? $0.j < $1.j : $0.i < $1.i }.map { [$0.i, $0.j] },
                        "rowCount": emitted.count, "referenceRole": "instance_authenticated_committed_physical_epoch"])
                }
            }
            // Fresh proof/rows on the next existing shared-budget pass only.
            // The originating crossing pass retained bad and did not solve these
            // rows. Existing primary/cap closure ran above on the real endpoints.
            if !acceptedMotionFreeDisjointDemands.isEmpty {
                guard acceptedMotionMode, !invalidSeedMode, let epoch = acceptedMotionReference else {
                    return reject("pair_side_unresolved")
                }
                let keys = acceptedMotionFreeDisjointDemands.sorted { $0.i == $1.i ? $0.j < $1.j : $0.i < $1.i }
                for key in keys {
                    guard let construction = restorationAuthenticatedHorizontalFreeDisjointRows([key],
                        reference: epoch, anchor: anchor, successors: nextVertex, correctionLimit: correctionLimit) else {
                        return reject("pair_side_unresolved")
                    }
                    rows.append(contentsOf: construction.rows)
                    acceptedMotionFreeDisjointConstructions.append(construction)
                }
                // Existing pass_rows captures every new row name/coefficient.
                // Do not introduce unrecognized phases into the frozen collector.
            }
            diagnosticPassStage = "rows_built"
            emitTerminalReplay("pass_rows", ["mode": diagnosticMode, "pass": budget.nonlinearPasses,
                "linearization": SoftBalloon.replayPoints(linearization), "rows": SoftBalloon.replayRows(rows), "rowCount": rows.count,
                "physicalRowVertices": physicalRowVertices.keys.sorted().prefix(128).map { ["row": $0, "vertices": Array(physicalRowVertices[$0]!.prefix(256))] as [String: Any] },
                "primary": Array(primaryVertices.sorted().prefix(256)), "primaryCount": primaryVertices.count,
                "caps": Array(caps.sorted().prefix(256)), "capCount": caps.count,
                "planes": SoftBalloon.replayFeatures(retainedFeatures()), "planeCount": planes.values.reduce(0) { $0 + $1.count },
                "pairs": SoftBalloon.replayPairs(pairRows), "pairCount": pairRows.count,
                "fixedAxisMode": fixedAxisMode,
                "selectiveAxisPairs": pairRows.filter { selectiveAxes.contains(RestorationPairKey(i: $0.i, j: $0.j)) }.prefix(128).map { [$0.i, $0.j] },
                "historicalCutPairs": requiredHistoricalPairs.filter { historicalCuts.contains(RestorationPairKey(i: $0.i, j: $0.j)) }.prefix(128).map { [$0.i, $0.j] },
                "historicalCurvaturePairs": pairRows.filter { historicalCurvature.contains(RestorationPairKey(i: $0.i, j: $0.j)) }.prefix(128).map { [$0.i, $0.j] },
                "historicalCurvatureRadii": orderedRelations().prefix(384).map {
                    ["i": $0.i, "j": $0.j, "radius": SoftBalloon.replayBits(historicalRadii[$0]!)] as [String: Any]
                },
                "capCurvatureRadii": capCurvatureRadii.keys.sorted().prefix(256).map {
                    ["edge": $0, "radius": SoftBalloon.replayBits(capCurvatureRadii[$0]!)] as [String: Any]
                },
                "nozzleArea": SoftBalloon.replayBits(a.area), "nozzleSafeArea": SoftBalloon.replayBits(a.safeArea),
                "nozzleFloatArea": SoftBalloon.replayBits(a.floatArea), "areaRoundoff": SoftBalloon.replayBits(areaRoundoff),
                "areaRHS": SoftBalloon.replayBits(areaRHS),
                "overflow": rows.count > 128 || pairRows.count > 128 || caps.count > 256 || planes.values.reduce(0, { $0 + $1.count }) > 512])
            let solved = SoftBalloon.solveRestorationQP(masses: workingMasses, rows: rows)
            diagnosticPassStage = "qp_returned"
            emitTerminalReplay("pass_result", ["mode": diagnosticMode, "pass": budget.nonlinearPasses,
                "reason": solved.reason, "pivots": solved.pivots,
                "minimumCertifiedPivot": solved.minCertifiedPivot.map { SoftBalloon.replayBits($0) as Any } ?? NSNull(),
                "delta": solved.delta.map { SoftBalloon.replayPoints($0) as Any } ?? NSNull(),
                "positiveReactionRows": Array(solved.positiveReactionRows.prefix(128)),
                "dependentPivots": solved.dependentPivots,
                "dependentDecisions": solved.dependentDecisions,
                "dependentDecisionsDropped": solved.dependentDecisionsDropped,
                "rankReleaseCount": solved.rankReleaseCount, "rankReleases": solved.rankReleases,
                "rankReleasesDropped": solved.rankReleasesDropped,
                "qp_selection": solved.diagnosticSelection.map { $0 as Any } ?? NSNull(),
                "rankDiagnostic": solved.rankDiagnostic.map { $0 as Any } ?? NSNull(),
                "complete": solved.delta != nil && ((solved.diagnosticSelection?["complete"] as? Bool) ?? false),
                "selectionScope": "Final successful QP selection only; failed QP residual state is unavailable",
                "overflow": (solved.diagnosticSelection?["overflow"] as? Bool) ?? false])
            contactOrientationLastQPPivots += solved.pivots
            restorationDependentPivots += solved.dependentPivots
            restorationDependentDecisionsDropped += solved.dependentDecisionsDropped
            for var witness in solved.dependentDecisions {
                witness["attempt"] = contactOrientationAttempts
                witness["outerPass"] = contactOrientationLastOuterPasses
                restorationDependentDecisions.append(witness)
                if restorationDependentDecisions.count > 4 {
                    restorationDependentDecisions.remove(at: 1); restorationDependentDecisionsDropped += 1
                }
            }
            guard let delta = solved.delta else {
                if var witness = solved.rankDiagnostic {
                    witness["attempt"] = contactOrientationAttempts
                    witness["outerPass"] = contactOrientationLastOuterPasses
                    witness["reason"] = solved.reason
                    restorationRankRejectionWitnesses.append(witness)
                    if restorationRankRejectionWitnesses.count > 4 {
                        restorationRankRejectionWitnesses.remove(at: 1); restorationRankWitnessesDropped += 1
                    }
                }
                return reject(solved.reason)
            }
            for r in solved.positiveReactionRows {
                if let vertices = physicalRowVertices[r] { primaryVertices.formUnion(vertices) }
            }
            let q = anchor.indices.map { anchor[$0] + delta[$0] }
            guard orderedChartConstructions.allSatisfy({ $0.contains(delta: delta, candidate: q) }) else {
                return reject("ordered_chart_reconstruction_box_exceeded")
            }
            if !acceptedMotionFreeDisjointConstructions.isEmpty {
                let supported = acceptedMotionFreeDisjointConstructions.allSatisfy { $0.contains(delta: delta, candidate: q) }
                let positive = acceptedMotionFreeDisjointConstructions.allSatisfy { $0.strictPositiveGaps(candidate: q) }
                guard supported, positive else { return reject("accepted_motion_free_disjoint_construction_domain_unresolved") }
            }
            if !targetLongitudinalConstructions.isEmpty {
                let supported = targetLongitudinalConstructions.allSatisfy { $0.contains(delta: delta, candidate: q) }
                let positive = targetLongitudinalConstructions.allSatisfy { $0.strictPositiveGaps(candidate: q) }
                emitTerminalReplay("target_longitudinal_domain", ["mode": diagnosticMode, "pass": budget.nonlinearPasses,
                    "supportContains": supported, "strictPositiveGaps": positive])
                guard supported, positive else { return reject("target_longitudinal_construction_domain_unresolved") }
            }
            diagnosticPassStage = "candidate_built"
            emitTerminalReplay("pass_candidate", ["mode": diagnosticMode, "pass": budget.nonlinearPasses,
                "candidate": SoftBalloon.replayPoints(q), "primary": Array(primaryVertices.sorted().prefix(256))])
            let maximum = SoftBalloon.maximumMovement(q, from: anchor)
            let combined = SoftBalloon.maximumMovement(q, from: combinedOrigin)
            contactOrientationLastProposedCorrection = maximum
            contactOrientationMaximumProposedCorrection = Swift.max(contactOrientationMaximumProposedCorrection, maximum)
            terminalLastRestorationDisplacement = maximum; terminalLastCombinedDisplacement = combined
            guard maximum.isFinite, combined.isFinite else { return reject("contact_correction_budget_exceeded") }
            var originalRestorationDiagnostic: Double?
            if let original = originalRestorationAnchor {
                let originalRestoration = SoftBalloon.maximumMovement(q, from: original)
                originalRestorationDiagnostic = originalRestoration
                guard originalRestoration.isFinite else {
                    return reject("nonfinite_terminal_restoration")
                }
            }
            noteTerminalDisplacementBudget(site:"reference.coupledRestorationProposal",
                combined:combined,restored:originalRestorationDiagnostic,limit:correctionLimit)
            let moved = anchor.indices.filter { q[$0] != anchor[$0] }
            // Nonzero supporting components alone do not expand primary scope.
            var featureChanged = false
            if let query = featureQuery {
                let refreshed = provenanceObserve { query(q,moved) }
                emitTerminalReplay("query_result", ["mode": diagnosticMode, "queryKind": "refresh", "pass": budget.nonlinearPasses,
                    "features": SoftBalloon.replayFeatures(refreshed.features), "featureCount": refreshed.features.count,
                    "queriedVertices": Array(moved.prefix(256)), "rejection": refreshed.rejection.map { $0 as Any } ?? NSNull(),
                    "overflow": refreshed.features.count > 512 || moved.count > 256])
                if let reason = refreshed.rejection { return reject(reason) }
                featureChanged = merge(refreshed.features)
                if invalid { return reject("invalid_refreshed_hard_feature") }
                for (i, ps) in planes where ps.contains(where: { !$0.contains(q[i]) }) { primaryVertices.insert(i) }
            }
            var bad = countedPairs(in: q)
            let endpointPairCount = bad.count
            // This actual QP already contained each pass-start ordinary model.
            // Its counted endpoint crossing requests conservative existing axes
            // only on continuation; newly appended and separate Free keys cannot.
            let endpointFixedAxisNextPass = acceptedMotionMode && !invalidSeedMode && !fixedAxisMode
                && bad.contains { pairsAtPassStart.contains(RestorationPairKey(i: $0.0, j: $0.1)) }
            for (i, j) in bad {
                let key = RestorationPairKey(i: i, j: j)
                if SoftBalloon.restorationSelectiveAxisEligible(invalidSeedMode: invalidSeedMode,
                    cleanTargetMode: !invalidSeedMode && !acceptedMotionMode,
                    representedThisPass: pairsAtPassStart.contains(key)) {
                    selectiveAxes.insert(key)
                }
            }
            var passCoverageStage: CoverageStage?
            var motionSummary = "not_checked_endpoint_crossings"
            if bad.isEmpty {
                let motion: RestorationMotionResult
                var diagnosticFixedAxisProofs: [[String: Any]] = []
                var diagnosticFixedAxisRescanNodes = 0
                if let reference = acceptedMotionReference {
                    if fixedAxisMode {
                        motion = budget.certifyWithFixedAxes(from: reference, to: q, successors: nextVertex,
                            pairs: pairRows, eligible: isTrueSelfIntersectionPair, physical: true, proofObserved: { pair, normal, sweepNodes in
                                if SoftBalloon.diagnosticTerminalReplayHook != nil && diagnosticFixedAxisProofs.count < 14 {
                                    diagnosticFixedAxisRescanNodes += sweepNodes
                                    diagnosticFixedAxisProofs.append(["pair": [pair.i, pair.j],
                                        "normal": [SoftBalloon.replayBits(normal.x), SoftBalloon.replayBits(normal.y)],
                                        "motionCalls": budget.motionCalls, "strictBothEndpoints": true, "sweepNodes": sweepNodes])
                                }
                            })
                    } else {
                        motion = budget.certifyPhysical(from: reference, to: q, successors: nextVertex, eligible: isTrueSelfIntersectionPair)
                    }
                } else if invalidSeedMode {
                    motion = certifyInitiallyCleanMotion(from: anchor, to: q, crossedAtStart: seedCrossed, workBudget: budget)
                } else {
                    motion = budget.certify(from: anchor, to: q, successors: nextVertex, eligible: isTrueSelfIntersectionPair)
                }
                passCoverageStage = motion.coverageStage
                motionSummary = motion.reason
                emitTerminalReplay("pass_motion", ["mode": diagnosticMode, "pass": budget.nonlinearPasses,
                    "accepted": motion.accepted, "reason": motion.reason, "nodes": motion.nodes,
                    "blockedPair": motion.blockedPair.map { $0 as Any } ?? NSNull(), "motionCalls": budget.motionCalls,
                    "fixedAxisMode": fixedAxisMode, "fixedAxisProofs": diagnosticFixedAxisProofs,
                    "totalNodesIncludingRescans": motion.nodes + diagnosticFixedAxisRescanNodes])
                if !motion.accepted {
                    guard let pair = motion.blockedPair, pair.count == 2 else { return reject(motion.reason) }
                    if acceptedMotionMode && !fixedAxisMode && motion.reason == "uncertain_interval"
                        && pairRows.contains(where: { $0.i == pair[0] && $0.j == pair[1] }) {
                        fixedAxisMode = true
                    }
                    bad = [(pair[0], pair[1])]
                }
            }
            for (i, j) in bad where !pairRows.contains(where: { $0.i == i && $0.j == j }) {
                // Original strict/one-zero/Ordered selector retains complete
                // priority and its exact reference/endpoint/sign semantics.
                if let pair = restorationPair(i, j, anchor: acceptedMotionReference ?? invalidSeedReference ?? anchor) {
                    pairRows.append(pair); primaryVertices.formUnion([i, nextVertex[i], j, nextVertex[j]])
                } else {
                    let key = RestorationPairKey(i: i, j: j)
                    guard acceptedMotionMode, !invalidSeedMode, let epoch = acceptedMotionReference,
                          acceptedMotionFreeDisjointDemands.contains(key) || acceptedMotionFreeDisjointDemands.count < 32,
                          restorationAuthenticatedHorizontalFreeDisjointRows([key],
                            reference: epoch, anchor: anchor, successors: nextVertex, correctionLimit: correctionLimit) != nil else {
                        return reject("pair_side_unresolved")
                    }
                    acceptedMotionFreeDisjointDemands.insert(key)
                    primaryVertices.formUnion([i, nextVertex[i], j, nextVertex[j]])
                    // Acquisition is revalidated on the next existing pass;
                    // only this key and ordinary primary provenance survive.
                    // Keep bad/endpointPairCount/motionSummary untouched. These
                    // freshly authenticated rows are NOT applied on this pass.
                }
            }
            // Check the actual rounded candidate against the domain declared
            // before this QP. A failure consumes this same outer pass.
            let failedCapCurvatureDomains = capCurvatureRadii.keys.sorted().filter {
                !SoftBalloon.restorationCapCurvatureDomain(from: linearization, to: q,
                    edge: $0, successor: nextVertex[$0], radius: capCurvatureRadii[$0]!)
            }
            let capCurvatureDomainsFeasible = failedCapCurvatureDomains.isEmpty
            let failedHistoricalDomains = orderedRelations().filter {
                !SoftBalloon.restorationCapCurvatureDomain(from: linearization, to: q,
                    edge: $0.i, successor: $0.j, radius: historicalRadii[$0]!)
            }
            let historicalDomainsFeasible = failedHistoricalDomains.isEmpty
            let newCaps = closeCaps(q)
            let capsFeasible = q.indices.allSatisfy { checkCap($0, q).accepted }
            let planesFeasible = planes.allSatisfy { i, ps in ps.allSatisfy { $0.contains(q[i]) } }
            guard let qa = SoftBalloon.nozzleOrientationMeasure(q, ids: ids) else { return reject("nonfinite_candidate") }
            let historicalSidesFeasible = (!invalidSeedMode || pairRows.allSatisfy { restorationPairSideCertified($0, in: q) })
                && (!acceptedMotionMode || requiredHistoricalPairs.allSatisfy { restorationPairSideCertified($0, in: q) })
            // An endpoint/material-valid internal target may have a blocked
            // private scratch chord, including an initially invalid seed, while
            // its physical epoch chord is safe. Invalid-seed eligibility also
            // binds the supplied epoch to its authenticated historical reference.
            // This never certifies the private path: preserve that failed result.
            let privatePathCertified = !invalidSeedMode && !acceptedMotionMode
                && endpointPairCount == 0 && motionSummary == "certified"
            var targetEpochFallback: [String: Any]?
            if SoftBalloon.restorationTargetEpochFallbackReady(
                isTargetMode: !invalidSeedMode && !acceptedMotionMode,
                isInvalidSeedMode: invalidSeedMode && !acceptedMotionMode,
                invalidSeedReferenceMatchesEpoch: invalidSeedReference != nil
                    && invalidSeedReference == targetEpochAdmissionReference,
                hasEpochReference: targetEpochAdmissionReference != nil,
                endpointPairCount: endpointPairCount, privatePathFailed: !bad.isEmpty,
                newCaps: newCaps, featureChanged: featureChanged, capsFeasible: capsFeasible,
                capDomainsFeasible: capCurvatureDomainsFeasible && historicalDomainsFeasible,
                planesFeasible: planesFeasible, historicalSidesFeasible: historicalSidesFeasible,
                nozzleFeasible: qa.area >= qa.safeArea && qa.floatArea > 0) {
                if let reference = targetEpochAdmissionReference, reference.count == vertexCount,
                   reference.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
                   countedPairs(in: reference).isEmpty {
                    let physical = budget.certifyPhysical(from: reference, to: q, successors: nextVertex,
                                                  eligible: isTrueSelfIntersectionPair)
                    targetEpochFallback = ["attempted": true, "accepted": physical.accepted,
                        "reason": physical.reason, "nodes": physical.nodes,
                        "blockedPair": physical.blockedPair.map { $0 as Any } ?? NSNull(),
                        "motionCalls": budget.motionCalls, "referenceRole": "immutable_physical_epoch"]
                    if physical.accepted { bad = [] }
                    else if !invalidSeedMode && !acceptedMotionMode,
                            let pair = physical.blockedPair, pair.count == 2,
                            reference.indices.contains(pair[0]), reference.indices.contains(pair[1]), pair[0] < pair[1] {
                        // Next existing pass only. This carries no cached chart,
                        // side, root or admission grant; the helper reacquires it.
                        targetLongitudinalDemands.insert(RestorationPairKey(i: pair[0], j: pair[1]))
                        emitTerminalReplay("target_longitudinal_demand", ["mode": diagnosticMode, "pass": budget.nonlinearPasses,
                            "pair": pair, "source": "failed_existing_physical_fallback", "nextPassOnly": true])
                    }
                    // Failure keeps the old private-path feedback and all work
                    // already consumed. No nested solve or new budget is created.
                } else {
                    targetEpochFallback = ["attempted": false, "accepted": false,
                        "reason": "invalid_target_epoch_admission_reference", "motionCalls": budget.motionCalls]
                }
            }
            diagnosticPassStage = "gates_evaluated"
            emitTerminalReplay("pass_decision", ["mode": diagnosticMode, "pass": budget.nonlinearPasses,
                "badPairs": bad.prefix(128).map { [$0.0, $0.1] }, "badPairCount": bad.count,
                "endpointPairCount": endpointPairCount, "motionStatus": motionSummary,
                "privatePathCertified": privatePathCertified,
                "targetEpochFallback": targetEpochFallback.map { $0 as Any } ?? NSNull(),
                "fixedAxisModeNextPass": fixedAxisMode || endpointFixedAxisNextPass,
                "historicalDomainsFeasible": historicalDomainsFeasible,
                "failedHistoricalDomains": failedHistoricalDomains.prefix(384).map { [$0.i, $0.j] },
                "capCurvatureDomainsFeasible": capCurvatureDomainsFeasible,
                "failedCapCurvatureDomains": Array(failedCapCurvatureDomains.prefix(256)),
                "capsFeasible": capsFeasible, "planesFeasible": planesFeasible, "historicalSidesFeasible": historicalSidesFeasible,
                "newCaps": newCaps, "featureChanged": featureChanged,
                "nozzleArea": SoftBalloon.replayBits(qa.area), "nozzleSafeArea": SoftBalloon.replayBits(qa.safeArea),
                "nozzleFloatArea": SoftBalloon.replayBits(qa.floatArea),
                "targetDisplacement": SoftBalloon.replayBits(maximum), "combinedDisplacement": SoftBalloon.replayBits(combined),
                "primary": Array(primaryVertices.sorted().prefix(256)), "primaryCount": primaryVertices.count,
                "caps": Array(caps.sorted().prefix(256)), "capCount": caps.count,
                "planes": SoftBalloon.replayFeatures(retainedFeatures()), "planeCount": planes.values.reduce(0) { $0 + $1.count },
                "pairs": SoftBalloon.replayPairs(pairRows), "pairCount": pairRows.count,
                "overflow": bad.count > 128 || pairRows.count > 128 || planes.values.reduce(0, { $0 + $1.count }) > 512])
            if bad.isEmpty, !newCaps, !featureChanged, capsFeasible, capCurvatureDomainsFeasible, historicalDomainsFeasible, planesFeasible, historicalSidesFeasible,
               qa.area >= qa.safeArea, qa.floatArea > 0 {
                if let reason = provenanceObserve({ validate(q,moved) }) { return reject(reason) }
                for i in q.indices {
                    let check = checkCap(i, q)
                    if !check.accepted {
                        recordCapRejection(check, reason: "unresolved_affected_hard_cap")
                        return reject("unresolved_affected_hard_cap")
                    }
                    if !check.isPrimary, check.candidateLength > check.sourceCap {
                        contactOrientationLastUnresolvedPriorCaps += 1
                    }
                }
                return CoupledRestorationProposal(points: q, attempted: true, reason: "proposed",
                                                   primaryCapVertices: primaryVertices,
                                                   historicalPairs: invalidSeedMode ? pairRows : (acceptedMotionMode ? requiredHistoricalPairs : []),
                                                   retainedHardFeatures: retainedFeatures(), coverageStage: passCoverageStage)
            }
            // Measured endpoint deficit tightens construction on an existing
            // continuation. It grants no acceptance and adds no solver passes.
            if bad.isEmpty, !newCaps, !featureChanged, capsFeasible,
               capCurvatureDomainsFeasible, historicalDomainsFeasible, planesFeasible,
               historicalSidesFeasible, qa.area < qa.safeArea {
                let deficit = qa.safeArea - qa.area
                nozzleAreaInwardMargin = (nozzleAreaInwardMargin + deficit).nextUp
                guard nozzleAreaInwardMargin.isFinite else { return reject("nonfinite_nozzle_area_feedback") }
            }
            // Read-only summary only on the final unsuccessful existing pass.
            // No extra query, geometry evaluation, or solver iteration is run.
            if contactOrientationLastOuterPasses == 12 {
                lastBudgetPassSummary = ["attempt": contactOrientationAttempts,
                    "terminalCall":terminalConstraintCalls, "outerPass": contactOrientationLastOuterPasses, "reason": "terminal_nonlinear_budget_exhausted",
                    "capsFeasible": capsFeasible, "planesFeasible": planesFeasible,
                    "invalidSeedMode": invalidSeedMode, "acceptedMotionMode": acceptedMotionMode,
                    "historicalSidesFeasible": historicalSidesFeasible,
                    "nozzleArea": qa.area, "nozzleSafeArea": qa.safeArea, "nozzleFloatArea": qa.floatArea,
                    "newCaps": newCaps, "featureChanged": featureChanged,
                    "endpointPairCount": endpointPairCount, "motionStatus": motionSummary,
                    "blockedPairs": bad.prefix(8).map { [$0.0, $0.1] }, "blockedPairLimit": 8,
                    "blockedPairsDropped": Swift.max(0, bad.count - 8),
                    "capRowCount": caps.count, "pairConstraintCount": pairRows.count,
                    "hardFeatureVertexCount": planes.count, "primaryVertexCount": primaryVertices.count,
                    "restorationDisplacement": maximum, "combinedDisplacement": combined]
            }
            // Retained cap rows only. Target/invalid-seed curvature requires
            // selective construction; accepted-motion eligibility is unchanged.
            let proposalCapTrust = SoftBalloon.restorationInvalidCapTrustEligible(
                invalidSeedMode: invalidSeedMode, cleanTargetMode: !invalidSeedMode && !acceptedMotionMode,
                hasSelectiveAxes: !selectiveAxes.isEmpty)
                // The newly admitted free-nozzle target can need source-cap
                // curvature even when no historical pair demands an axis.
                || (!invalidSeedMode && !acceptedMotionMode && nozzleNeedsRepair && planes.isEmpty)
                // Positive free cap-only targets need the same conservative
                // curvature model when their retained tangent cap row failed.
                || SoftBalloon.restorationPositiveCapOnlyTrustEligible(
                    invalidSeedMode: invalidSeedMode, acceptedMotionMode: acceptedMotionMode,
                    nozzleNeedsRepair: nozzleNeedsRepair, planeCount: planes.count,
                    pairCount: pairRows.count, primaryCount: primaryVertices.count,
                    area: qa.area, safeArea: qa.safeArea, floatArea: qa.floatArea)
            if acceptedMotionMode || proposalCapTrust, bad.isEmpty, motionSummary == "certified" {
                for i in capsAtPassStart where !checkCap(i, q).accepted {
                    capCurvatureRadii[i] = 0 // replaced below before any next solve
                }
            }
            // The existing selective-axis route above retains exact priority.
            // A represented actual failure may demand the same next-pass model
            // after certified invalid-seed motion even without selective axes.
            if invalidSeedMode, !acceptedMotionMode, !proposalCapTrust,
               bad.isEmpty, motionSummary == "certified" {
                for i in capsAtPassStart {
                    if SoftBalloon.restorationRetainedInvalidCapTrustEligible(
                        invalidSeedMode: invalidSeedMode, acceptedMotionMode: acceptedMotionMode,
                        representedThisPass: capsAtPassStart.contains(i),
                        pathCertified: bad.isEmpty && motionSummary == "certified", check: checkCap(i, q)) {
                        capCurvatureRadii[i] = 0 // replaced below before any next solve
                    }
                }
            }
            if acceptedMotionMode && fixedAxisMode {
                for pair in requiredHistoricalPairs {
                    if SoftBalloon.restorationHistoricalCutEligible(acceptedMotionMode: acceptedMotionMode,
                        fixedAxisMode: fixedAxisMode, sideCertified: restorationPairSideCertified(pair, in: q)) {
                        historicalCuts.insert(RestorationPairKey(i: pair.i, j: pair.j))
                    }
                }
            }
            if invalidSeedMode && !acceptedMotionMode {
                for pair in pairRows {
                    let key = RestorationPairKey(i: pair.i, j: pair.j)
                    if SoftBalloon.restorationIsolatedHistoryReady(invalidSeedMode: invalidSeedMode,
                        acceptedMotionMode: acceptedMotionMode, representedThisPass: pairsAtPassStart.contains(key),
                        sideCertified: restorationPairSideCertified(pair, in: q),
                        pathCertified: bad.isEmpty && motionSummary == "certified",
                        newCaps: newCaps, featureChanged: featureChanged, capsFeasible: capsFeasible,
                        domainsFeasible: capCurvatureDomainsFeasible && historicalDomainsFeasible,
                        planesFeasible: planesFeasible, nozzleFeasible: qa.area >= qa.safeArea && qa.floatArea > 0) {
                        historicalCurvature.insert(key)
                    }
                }
            }
            // Canonical relative-coordinate relations are deduplicated, then
            // rebuilt in deterministic order from this actual rounded step.
            for pair in pairRows where historicalCurvature.contains(RestorationPairKey(i: pair.i, j: pair.j)) {
                let e = pair.edge
                for j in [nextVertex[e], pair.a, pair.b] { historicalRadii[relation(e, j)] = 0 }
            }
            for key in orderedRelations() {
                guard let radius = SoftBalloon.restorationCapCurvatureRadius(from: linearization,
                    to: q, edge: key.i, successor: key.j),
                    SoftBalloon.restorationCapTrustHalfWidth(radius) != nil else {
                    return reject("historical_curvature_radius_unresolved")
                }
                historicalRadii[key] = radius
            }
            // Re-declare using this actual step only on continuation. There is
            // no nested solve or budget extension when a domain was too small.
            for i in capCurvatureRadii.keys.sorted() {
                guard let radius = SoftBalloon.restorationCapCurvatureRadius(from: linearization,
                    to: q, edge: i, successor: nextVertex[i]) else {
                    return reject("cap_curvature_radius_unresolved")
                }
                capCurvatureRadii[i] = radius
            }
            // Only rows represented in this solve receive reconstruction feedback.
            // A refreshed feature with a different offset has a different identity.
            // q remains untouched; the next pass must solve and certify everything.
            for represented in representedHardPlanes {
                let key = represented.key
                let plane = HardContactPlane(normal: key.normal, offset: key.offset)
                if !plane.contains(q[key.vertex]) {
                    guard let rhs = SoftBalloon.restorationHardPlaneInwardRHS(plane: plane,
                        candidate: q[key.vertex], delta: delta[key.vertex], rhs: represented.rhs) else {
                        return reject("hard_plane_reconstruction_tightening_unresolved")
                    }
                    hardPlaneInwardRHS[key] = rhs
                }
            }
            // All current-candidate gates and historical/cap updates are complete.
            // Retain bad/q and the original budget; acquire fresh axes next pass.
            if endpointFixedAxisNextPass { fixedAxisMode = true }
            linearization = q
        }
        if let witness = lastBudgetPassSummary {
            restorationBudgetRejectionWitnesses.append(witness)
            if restorationBudgetRejectionWitnesses.count > 4 {
                restorationBudgetRejectionWitnesses.remove(at: 1); restorationBudgetWitnessesDropped += 1
            }
        }
        for i in linearization.indices {
            let check = checkCap(i, linearization)
            if !check.accepted { recordCapRejection(check, reason: "terminal_nonlinear_budget_exhausted") }
        }
        return reject("terminal_nonlinear_budget_exhausted")
    }
    /// Existing test entry point; the production endSubstep uses the same proposal
    /// inside a single transaction with scratch CCD.
    func repairHardContactOrientation(correctionLimit: Double, featureQuery: HardContactFeatureQuery? = nil,
                                     validate: (([Vector2], [Int]) -> String?)?) {
        guard provenancePoseMutationAllowed() else { return }
        let revision = provenanceRevision
        let proposal = coupledRestorationProposal(anchor: workingPositions, combinedOrigin: workingPositions,
            correctionLimit: correctionLimit, featureQuery: featureQuery, validate: validate)
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        guard provenancePoseMutationAllowed(), provenanceRevision == revision, provenanceRevision < UInt64.max else { return }
        guard let q = proposal.points, proposal.attempted else { return }
        workingPositions = q
        contactOrientationCommits += 1; contactOrientationLastReason = "committed"
        contactOrientationMaximumCorrection = Swift.max(contactOrientationMaximumCorrection, contactOrientationLastProposedCorrection)
    }

    /// One independent selected-contour step: retain the material target and
    /// ordinary local projections, then accept the actual endpoint if its loops,
    /// edge pairs, material bounds, and hard contacts remain usable. If needed,
    /// back off only this step toward its accepted pose and commit that endpoint.
    /// No historical pair rows, interval sweep, or restoration QP is constructed.
    private func finishSelectedCurrentStep(correctionLimit: Double,
        featureQuery: HardContactFeatureQuery?, validate: (([Vector2], [Int]) -> String?)?) {
        terminalConstraintCalls += 1
        let epoch=selfCCDStartPositions, entry=workingPositions
        guard hasSelectedDryGasReference, let owner=provenanceOwner,
              provenancePhase == .open, provenanceFailureReason == nil,
              provenanceRevision < UInt64.max, epoch.count == vertexCount,
              entry.count == vertexCount, let keyframes=localNeckKeyframes,
              provenanceBudget != nil else {
            abortOpenSubstep(cause:"selected_current_step_binding")
            terminalLastReason="selected_current_step_binding"
            return
        }
        func signedArea(_ q:[Vector2],_ ids:[Int])->Double {
            guard let first=ids.first,ids.count>=3,ids.allSatisfy({q.indices.contains($0)}) else{return .nan}
            let origin=q[first];var area=0.0
            for k in ids.indices {
                let a=q[ids[k]]-origin,b=q[ids[(k+1)%ids.count]]-origin
                area += a.cross(b)*0.5
            }
            return area
        }
        func valid(_ q:[Vector2])->Bool {
            guard q.count==vertexCount,q.allSatisfy({$0.x.isFinite && $0.y.isFinite}),
                  Self.maximumMovement(q,from:epoch)<=correctionLimit,
                  countedPairs(in:q).isEmpty,!invalidHardContactFeature,
                  hardContactPlanes.allSatisfy({ i,planes in q.indices.contains(i) && planes.allSatisfy{$0.contains(q[i])} }) else{return false}
            for region in regions {
                guard let domain=region.boundaryDomain else{continue}
                for (loop,ids) in domain.cycles.enumerated() {
                    let area=signedArea(q,ids),authored=signedArea(keyframes.deflated,ids)
                    guard area.isFinite,authored.isFinite else{return false}
                    if loop==0 {guard area>0 else{return false}}
                    else {guard authored<0,area <= -abs(authored)*0.20 else{return false}}
                }
            }
            if let nz=nozzle,regions.indices.contains(nz.regionIndex) {
                guard let orientation=Self.nozzleOrientationMeasure(q,ids:regions[nz.regionIndex].vertexIDs),
                      orientation.area>0,orientation.floatArea>0 else{return false}
            }
            if let query=featureQuery {
                let found=provenanceObserve{query(q,Array(q.indices))}
                guard found.rejection==nil,found.features.allSatisfy({ feature in
                    q.indices.contains(feature.vertex) && feature.normal.lengthSquared.isFinite
                        && feature.normal.lengthSquared>0 && feature.offset.isFinite
                        && HardContactPlane(normal:feature.normal,offset:feature.offset).contains(q[feature.vertex])
                }) else{return false}
            }
            if let validate,provenanceObserve({validate(q,Array(q.indices))}) != nil{return false}
            return true
        }
        do {
            guard valid(epoch) else{throw ContactLifecycleFailure(reason:"selected_current_step_invalid_epoch")}
            var q=entry
            if !valid(entry) {
                var lo=0.0,hi=1.0
                for _ in 0..<16 {
                    let t=(lo+hi)*0.5
                    let trial=zip(epoch,entry).map{a,b in a+(b-a)*t}
                    if valid(trial){lo=t}else{hi=t}
                }
                q=zip(epoch,entry).map{a,b in a+(b-a)*lo}
            }
            guard valid(q),let stage=try? owner.proposeCurrentEndpoint(provenancePoints(q)) else{
                throw ContactLifecycleFailure(reason:"selected_current_step_no_valid_endpoint")
            }
            provenancePending=stage
            try provenanceCommit(q,stage:stage,expectedRevision:provenanceRevision)
            terminalLastCombinedDisplacement=Self.maximumMovement(q,from:entry)
            terminalLastRestorationDisplacement=terminalLastCombinedDisplacement
            terminalLastEpochMotionReason="discrete_endpoint"
            terminalLastReason=q==entry ? "selected_current_step_committed" : "selected_current_step_backed_off"
        } catch {
            let reason="selected_current_step_\(error)"
            abortOpenSubstep(cause:reason);terminalLastReason=reason
        }
    }

    /// Admit the actual discrete endpoint, not an affine sweep/history certificate.
    /// The existing stage is a numerical transaction binding and carries no motion proof.
    private func provenanceCommitCurrentEndpoint(_ q:[Vector2], expectedRevision:UInt64, alreadyValidated: Bool = false) throws {
        try provenanceCheckLifecycleControl()
        guard runtimeBackend == .reference, provenancePhase == .open,
              provenanceRevision == expectedRevision, provenanceFailureReason == nil,
              let owner=provenanceOwner else {throw provenanceFail("current_endpoint_commit_binding")}
        let stage=try owner.stageCurrentNumericalEndpoint(provenancePoints(q)) {
            if alreadyValidated {
                guard q.count == self.vertexCount, q.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
                    throw ContactLifecycleFailure(reason: "current_endpoint_nonfinite")
                }
            } else {
                _ = try self.prepareReferenceEndpointGeometry(q,repair:false)
            }
        }
        provenancePending=stage
        try provenanceCommit(q,stage:stage,expectedRevision:expectedRevision)
    }
    // Wet integration needs a non-crossing material boundary, not display-scale
    // overlap. Keep boundary contact allowed and the existing robust geometry
    // predicates; remove only the display-distance exemption for proper crosses.
    private var referenceEndpointContactTolerance:Double {
        if regions.contains(where:{$0.selectedWetCavity != nil}) {return 0}
        return OrientedBoundaryDomain.numericalSurfaceContactTolerance
    }
    /// Window contact is a two-dimensional bend, not a monotone tangent chain.
    /// One implicit local curvature response includes the free detachment arc;
    /// the actual rounded-window projection supplies the unilateral boundary.
    private func windowMaterialBendingResponse(_ input:[Vector2],normal:Vector2,
        offset:Double,tangentMinimum:Double,tangentMaximum:Double,
        projectToWindow:(Vector2)->Vector2)->[Vector2] {
        let response=referenceConstraintResponse(dt:referenceShapeSubstepDT)
        guard response>0,response<1 else {return input}
        let ratio=response/(1-response),tangent=Vector2(x:normal.y,y:-normal.x)
        let mouth=Set(nozzle.map{[$0.rootA,$0.rootB,$0.knotA,$0.knotB,$0.lipA,$0.lipB]} ?? [])
        var result=input
        for range in loopRanges {
            let loop=Array(range.start..<(range.start+range.count))
            let contact=Set(loop.filter { id in
                let u=input[id].dot(tangent)
                return !mouth.contains(id) && abs(input[id].dot(normal)-offset)<=1e-12
                    && u>=tangentMinimum && u<=tangentMaximum
            })
            guard !contact.isEmpty else {continue}
            // The fourth-order bending stencil reaches two material neighbors.
            // Include them as unknowns instead of pinning the first off-wall
            // vertex and leaving its folded tangent outside the response.
            var active=contact
            for _ in 0..<2 {
                let frontier=active
                for id in frontier {
                    for neighbor in [prevVertex[id],nextVertex[id]] where !mouth.contains(neighbor) {
                        active.insert(neighbor)
                    }
                }
            }
            guard let cut=loop.firstIndex(where:{!active.contains($0)}) else {continue}
            let order=Array(loop[(cut+1)...])+Array(loop[...cut])
            var runs:[(Int,Int)]=[],start:Int?
            for k in order.indices {
                if active.contains(order[k]) {if start==nil {start=k}}
                else if let a=start {runs.append((a,k-1));start=nil}
            }
            if let a=start {runs.append((a,order.count-1))}
            for (a,b) in runs {
                let ids=Array(order[a...b]),count=ids.count
                let slots=Dictionary(uniqueKeysWithValues:ids.enumerated().map{($0.element,$0.offset)})
                var matrix=BandedCholesky(n:count,kd:min(2,count-1))
                var dx=Array(repeating:0.0,count:count),dy=dx
                for k in ids.indices {matrix.addLower(k,k,workingMasses[ids[k]])}
                // Adjacent fixed vertices participate through their current
                // curvature, providing a continuous transition to the free arc.
                for k in (a-1)...(b+1) {
                    let center=order[(k+order.count)%order.count]
                    let left=prevVertex[center],right=nextVertex[center]
                    let vertices=[left,center,right]
                    if vertices.contains(where:{mouth.contains($0)}) {continue}
                    func length(_ edge:Int)->Double {
                        referenceShapeEdgeTargets.count==vertexCount && referenceShapeEdgeTargets[edge]>0
                            ? referenceShapeEdgeTargets[edge]:restEdgeLengths[edge]
                    }
                    let l0=length(left),l1=length(center)
                    guard l0>0,l1>0 else {continue}
                    let h=2/(1/l0+1/l1),c0=h/l0,c2=h/l1
                    let coefficients=[c0,-(c0+c2),c2]
                    let curvature=(input[left]-input[center])*c0+(input[right]-input[center])*c2
                    var inverseMass=0.0
                    for j in 0..<3 {inverseMass += coefficients[j]*coefficients[j]/workingMasses[vertices[j]]}
                    let stiffness=ratio/inverseMass
                    for i in 0..<3 {
                        guard let row=slots[vertices[i]] else {continue}
                        let weight=stiffness*coefficients[i]
                        dx[row]-=weight*curvature.x;dy[row]-=weight*curvature.y
                        for j in 0..<3 {
                            if let col=slots[vertices[j]],row>=col {
                                matrix.addLower(row,col,weight*coefficients[j])
                            }
                        }
                    }
                }
                guard matrix.factorize() else {continue}
                guard matrix.solve(&dx), matrix.solve(&dy) else { continue }
                for k in ids.indices {
                    let id=ids[k],delta=Vector2(x:dx[k],y:dy[k])
                    let candidate=input[id]+staticWallFeasibleDisplacement(vertex:id,from:input[id],delta:delta)
                    result[id]=projectToWindow(candidate)
                }
            }
        }
        return result
    }

    /// PAV on conflict-connected runs at the same actual hard wall. Gaps between
    /// overlapping contact runs retain their original normal coordinates.
    private func projectReferenceWallOrder(_ input:[Vector2],repairs:inout [[String:Any]],
        reference:[Vector2]? = nil) throws -> [Vector2] {
        var q=input
        let previous=reference ?? selfCCDStartPositions
        // The designed six-point knot/lip is not a monotone chamber arc. Keep
        // its current geometry; actual wall normals and mouth/endpoint checks
        // still apply without flattening its designed sharp turns.
        let mouth=Set(nozzle.map{[$0.rootA,$0.rootB,$0.knotA,$0.knotB,$0.lipA,$0.lipB]} ?? [])
        let planes=currentNumericalEndpointWallPlanes
        for plane in planes {
            let length=plane.normal.length
            guard length.isFinite,length>0 else {continue}
            let tangent=Vector2(x:plane.normal.y/length,y:-plane.normal.x/length)
            for range in loopRanges {
                let loop=Array(range.start..<(range.start+range.count))
                let contact=Set(loop.filter{ id in
                    guard !mouth.contains(id),abs(input[id].dot(plane.normal)-plane.offset)<=1e-12*max(1,length) else {return false}
                    return true
                })
                guard contact.count>1 else {continue}
                guard let firstContact=loop.firstIndex(where:{contact.contains($0)}),contact.count<loop.count else {
                    continue
                }
                // A closed contour has no privileged vertex zero. Cut inside the
                // longest free arc, so two neighboring mouth-side contact runs
                // cannot be merged through the entire uncontacted chamber.
                var cut=firstContact,bestFreeSpan = -1.0,freeSpan=0.0
                for step in 1...loop.count {
                    let k=(firstContact+step)%loop.count,prior=(k+loop.count-1)%loop.count
                    if contact.contains(loop[k]) {freeSpan=0;continue}
                    freeSpan += input[loop[k]].distance(to:input[loop[prior]])
                    if freeSpan>bestFreeSpan {bestFreeSpan=freeSpan;cut=k}
                }
                let order=Array(loop[(cut+1)...])+Array(loop[...cut])
                var chains:[(Int,Int)]=[],start:Int?
                for k in order.indices {
                    if contact.contains(order[k]) {if start==nil {start=k}}
                    else if let a=start {chains.append((a,k-1));start=nil}
                }
                if let a=start {chains.append((a,order.count-1))}
                // Never merge disconnected contacts through a free chamber
                // arc or across the six-point mouth. Each material run owns
                // its tangent ordering independently.
                let merged=chains
                for (a,b) in merged {
                    let ids=Array(order[a...b])
                    guard ids.count>1 else {continue}
                    var span=(previous[ids.last!]-previous[ids.first!]).dot(tangent)
                    if abs(span)<=1e-12 {
                        let before=order[(a+order.count-1)%order.count],after=order[(b+1)%order.count]
                        span=(previous[after]-previous[before]).dot(tangent)
                    }
                    // A collapsed local span does not supply a reliable order.
                    // Leave it to normal contact and existing final geometry;
                    // this routine is not a new admission gate.
                    guard abs(span)>1e-12 else {continue}
                    let sign=span>0 ? 1.0:-1.0
                    // Spacing prevents coincident drawable endpoints; it is not a
                    // Float-admission or bit-identity condition.
                    let ulp=ids.map{max(Double(Float(abs(input[$0].x)).ulp),Double(Float(abs(input[$0].y)).ulp))}.max() ?? 0
                    let spacing=max(4e-12,2*ulp)
                    let values=ids.map{sign*input[$0].dot(tangent)}
                    if !(1..<ids.count).contains(where:{values[$0]-values[$0-1]<spacing}) {continue}
                    var sums:[Double]=[],counts:[Int]=[]
                    for k in ids.indices {
                        sums.append(values[k]-Double(k)*spacing);counts.append(1)
                        while sums.count>1 {
                            let j=sums.count-1
                            if sums[j-1]/Double(counts[j-1])<=sums[j]/Double(counts[j]) {break}
                            let total=sums.removeLast(),count=counts.removeLast()
                            sums[sums.count-1]+=total;counts[counts.count-1]+=count
                        }
                    }
                    var fitted:[Double]=[]
                    for k in sums.indices {fitted += Array(repeating:sums[k]/Double(counts[k]),count:counts[k])}
                    for k in ids.indices {
                        let id=ids[k],target=sign*(fitted[k]+Double(k)*spacing)
                        q[id]=input[id]+tangent*(target-input[id].dot(tangent))
                    }
                    // One coherent tangent shift keeps the fitted chain inside
                    // the other wall at a corner, preserving order and spacing.
                    // No alternating wall/PAV iterations or extra friction.
                    var lower = -Double.infinity,upper = Double.infinity
                    for id in ids {for other in currentNumericalEndpointWallPlanes {
                        let slope=tangent.dot(other.normal)
                        guard abs(slope)>1e-12 else {continue}
                        let bound=(other.offset-q[id].dot(other.normal))/slope
                        if slope>0 {lower=max(lower,bound)}else{upper=min(upper,bound)}
                    }}
                    if lower<=upper {
                        let shift=max(lower,min(0,upper))
                        if shift.isFinite && shift != 0 {
                            let inward=shift>0 ? shift.nextUp:shift.nextDown
                            for id in ids {q[id] += tangent*inward}
                        }
                    }
                    repairs.append(["kind":"static-wall-material-order","vertices":ids,
                        "includedNoncontact":ids.filter{!contact.contains($0)},
                        "normal":[plane.normal.x,plane.normal.y],"offset":plane.offset,
                        "spacingM":spacing,"maximumMovementM":ids.map{q[$0].distance(to:input[$0])}.max() ?? 0])
                }
            }
        }
        return q
    }
    /// Current local conflict repair. Each adopted operation removes actual
    /// endpoint conflicts. When one point merely transfers a fold to its neighbor,
    /// the connected material arc uses its accepted local curve and current ends.
    private func projectReferenceEndpointCrossings(_ input:[Vector2],
        domain:OrientedBoundaryDomain,repairs:inout [[String:Any]]) throws -> [Vector2] {
        var q=input
        do {try validateReferenceEndpoint(q,domain:domain);return q}
        catch let conflict as OrientedBoundaryDomain.ValidationConflict {guard case .edges=conflict else {throw conflict}}
        func basics(_ p:[Vector2], referenceCrossings: ((Int, Int) -> Void)? = nil)->Bool {
            guard p.allSatisfy({$0.x.isFinite && $0.y.isFinite}),
                  currentNumericalEndpointWallPlanes.allSatisfy({plane in p.allSatisfy{$0.dot(plane.normal)-plane.offset>=0}}) else {return false}
            if let nz=nozzle,regions.indices.contains(nz.regionIndex) {
                guard referenceNozzleIsNumericalContact(p) ||
                    (Self.nozzleOrientationMeasure(p,ids:regions[nz.regionIndex].vertexIDs)?.area ?? 0)>0 else {return false}
            }
            // Candidate repair uses the same contact semantics as final admission.
            // A legal flattened mouth/wall touch must not veto an unrelated
            // local repair that removes a visible crossing.
            do {try domain.validateReportingConflict(in:p,allowBoundaryContact:true,
                contactTolerance:referenceEndpointContactTolerance,referenceCrossings:referenceCrossings)}
            catch let conflict as OrientedBoundaryDomain.ValidationConflict {guard case .edges=conflict else {return false}}
            catch {return false}
            return true
        }
        let contactTolerance = referenceEndpointContactTolerance
        func crossingPairs(_ pose: [Vector2]) throws -> [(Int, Int)] {
            currentEndpointConflictScans += 1
            return try domain.referenceRepairCrossings(in: pose, contactTolerance: contactTolerance)
        }

        var pairs = try crossingPairs(q)
        while !pairs.isEmpty {
            var best:([Vector2],Double,[(Int,Int)],[String:Any])?
            func consider(_ trial:[Vector2],amount:Double,observation:[String:Any]) throws {
                guard best==nil || amount<best!.1 else {return}
                let remaining: [(Int, Int)]
                if domain.cycles.count == 1, contactTolerance > 0 {
                    var crossings: [(Int, Int)] = []
                    guard basics(trial, referenceCrossings: { crossings.append(($0, $1)) }) else {return}
                    currentEndpointConflictScans += 1
                    remaining = crossings
                } else {
                    guard basics(trial) else {return}
                    remaining = try crossingPairs(trial)
                }
                guard remaining.count<pairs.count else {return}
                var record=observation;record["conflictsBefore"]=pairs.count;record["conflictsAfter"]=remaining.count
                best=(trial,amount,remaining,record)
            }
            for (i,j) in pairs {
                if mainCrossLoopContactEnabled && loopOfVertex[i] != loopOfVertex[j] {continue}
                let ni=nextVertex[i],nj=nextVertex[j]
                for (vertex,other,a,b) in [(i,ni,j,nj),(ni,i,j,nj),(j,nj,i,ni),(nj,j,i,ni)] {
                    let edge=q[b]-q[a],length=edge.length;guard length>1e-12 else {continue}
                    let normal=Vector2(x:-edge.y/length,y:edge.x/length),distance=(q[vertex]-q[a]).dot(normal)
                    let gap=max(1e-12,min(0.00005,0.01*length));var sides:[(Double,String)]=[]
                    let oldEdge=selfCCDStartPositions[b]-selfCCDStartPositions[a],oldLength=oldEdge.length
                    if oldLength>1e-12 {
                        let oldSide=oldEdge.cross(selfCCDStartPositions[vertex]-selfCCDStartPositions[a])/oldLength
                        if abs(oldSide)>1e-12 {sides.append((oldSide>0 ? 1:-1,"accepted-substep"))}
                    }
                    let otherSide=(q[other]-q[a]).dot(normal)
                    if abs(otherSide)>1e-12 {sides.append((otherSide>0 ? 1:-1,"other-current-endpoint"))}
                    var tried:Set<Int>=[]
                    for (side,label) in sides {
                        guard tried.insert(side>0 ? 1:-1).inserted,side*distance<gap else {continue}
                        let movement=side*gap-distance;var trial=q;trial[vertex]+=normal*movement
                        try consider(trial,amount:abs(movement),observation:["kind":"point-edge","pair":[i,j],
                            "vertex":vertex,"oppositeEdge":[a,b],"sideSource":label,"movementM":abs(movement)])
                    }
                }
            }
            if best==nil {
                for (i,j) in pairs {
                    if mainCrossLoopContactEnabled && loopOfVertex[i] != loopOfVertex[j] {continue}
                    for (v,other,a,b) in [(i,nextVertex[i],j,nextVertex[j]),(j,nextVertex[j],i,nextVertex[i])] {
                        let edge=q[b]-q[a],length=edge.length;guard length>1e-12 else {continue}
                        let normal=Vector2(x:-edge.y/length,y:edge.x/length),gap=max(1e-12,min(0.00005,0.01*length))
                        let distances=[v,other].map{(q[$0]-q[a]).dot(normal)}
                        for side in [-1.0,1.0] {
                            let movement=side*max(0,distances.map{gap-side*$0}.max()!);guard movement != 0 else {continue}
                            var trial=q;trial[v]+=normal*movement;trial[other]+=normal*movement
                            try consider(trial,amount:abs(movement),observation:["kind":"point-edge-with-support-neighbor",
                                "pair":[i,j],"vertices":[v,other],"movementM":abs(movement)])
                        }
                    }
                }
            }
            if best==nil {
                var components:[Set<Int>]=[]
                for (i,j) in pairs where loopOfVertex[i]==loopOfVertex[j] {
                    func path(_ start:Int,_ end:Int)->[Int] {
                        var result=[start],k=start
                        while k != end && result.count<=vertexCount {k=nextVertex[k];result.append(k)}
                        return result
                    }
                    let a=path(i,nextVertex[j]),b=path(j,nextVertex[i]),arc=a.count<=b.count ? a:b
                    var support=Set(arc);support.insert(prevVertex[arc.first!]);support.insert(nextVertex[arc.last!])
                    var k=0
                    while k<components.count {
                        if !components[k].isDisjoint(with:support) {support.formUnion(components.remove(at:k));k=0}
                        else {k+=1}
                    }
                    components.append(support)
                }
                for initialSupport in components {
                    var support=initialSupport
                    // A repaired arc may transfer its crossing across a fixed
                    // endpoint. Close over actual incident conflicts instead of
                    // treating the first arbitrary support boundary as final.
                    // Same accepted curve/current endpoint construction, with
                    // all original wall, domain and conflict-decrease checks.
                    while support.count<vertexCount {
                        guard let first=support.first(where:{!support.contains(prevVertex[$0])}),
                              let last=support.first(where:{!support.contains(nextVertex[$0])}) else {break}
                        var ids=[first],k=first
                        while k != last && ids.count<=support.count {k=nextVertex[k];ids.append(k)}
                        guard ids.count==support.count else {break}
                        let old=selfCCDStartPositions[last]-selfCCDStartPositions[first],target=q[last]-q[first],den=old.lengthSquared
                        guard den>1e-24,target.lengthSquared>1e-24 else {break}
                        let real=old.dot(target)/den,imag=old.cross(target)/den;var trial=q
                        for id in ids.dropFirst().dropLast() {
                            let d=selfCCDStartPositions[id]-selfCCDStartPositions[first]
                            trial[id]=q[first]+Vector2(x:real*d.x-imag*d.y,y:imag*d.x+real*d.y)
                        }
                        let amount=ids.map{trial[$0].distance(to:q[$0])}.max() ?? 0
                        // The similarity is fixed by the two end vertices only, so
                        // its error grows with arc extent / end chord. A long arc
                        // over a short chord swings far beyond anything this
                        // substep moved (Notes window press with water: 48-50
                        // vertex arcs, 160-180 mm over a 5-9 mm chord, swung
                        // 34/64/130 mm, then unvalidated zero-velocity commits and
                        // an inward notch). The accepted curve carried by its end
                        // displacements would move no vertex more than twice the
                        // arc's substep motion; a similarity past that bound is not
                        // a repair of this substep and is not offered.
                        let substepMotion=ids.map{q[$0].distance(to:selfCCDStartPositions[$0])}.max() ?? 0
                        if amount<=2*substepMotion {
                            try consider(trial,amount:amount,observation:["kind":"conflict-local-curve","vertices":ids,
                                "fixedEndpoints":[first,last],"reference":"accepted-local-curve/current-endpoints",
                                "maximumMovementM":amount,"scale":hypot(real,imag),
                                "initialSupportCount":initialSupport.count])
                        }
                        if best != nil {break}
                        var expanded=support
                        for (i,j) in try crossingPairs(trial) {
                            let incident=[i,nextVertex[i],j,nextVertex[j]]
                            guard incident.contains(where:{support.contains($0)}),
                                  incident.allSatisfy({loopOfVertex[$0]==loopOfVertex[first]}) else {continue}
                            expanded.formUnion(incident)
                        }
                        guard expanded.count>support.count else {break}
                        support=expanded
                    }
                }
            }
            guard let chosen=best else {throw ContactLifecycleFailure(reason:"current_endpoint_local_conflicts_unresolved")}
            q=chosen.0;pairs=chosen.2;repairs.append(chosen.3)
        }
        try validateReferenceEndpoint(q,domain:domain)
        return q
    }
    /// The endpoint admission check, `validateReportingConflict` with the reference contact
    /// tolerance. It is a pure function of the pose, the domain and the tolerance, so a pose that
    /// already passed it under the same domain and tolerance (bit for bit: the endpoint prepared
    /// before the shared contacts, when they did not move this body) passes again without the scan.
    /// A pose that fails is always checked in full, so every error is the original one.
    private func validateReferenceEndpoint(_ q:[Vector2],domain:OrientedBoundaryDomain) throws {
        let tolerance=referenceEndpointContactTolerance
        if let memo=validatedReferenceEndpoint,memo.tolerance.bitPattern==tolerance.bitPattern,
           Self.poseBitsEqual(memo.pose,q),memo.domain==domain {return}
        try domain.validateReportingConflict(in:q,allowBoundaryContact:true,contactTolerance:tolerance)
        validatedReferenceEndpoint=(q,domain,tolerance)
    }
    private static func poseBitsEqual(_ a:[Vector2],_ b:[Vector2]) -> Bool {
        guard a.count==b.count else {return false}
        return a.withUnsafeBufferPointer { pa in
            b.withUnsafeBufferPointer { pb in
                for i in 0..<pa.count where pa[i].x.bitPattern != pb[i].x.bitPattern || pa[i].y.bitPattern != pb[i].y.bitPattern {
                    return false
                }
                return true
            }
        }
    }

    /// Thin or flattened six-point material is legal surface contact, wherever
    /// the shared solve transported it. No wall-distance or root-axis proxy is
    /// needed. Full boundary and hard-contact checks still follow unchanged.
    private func referenceNozzleIsNumericalContact(_ p:[Vector2])->Bool {
        guard let nz=nozzle else {return false}
        let ids=[nz.rootA,nz.rootB,nz.knotA,nz.knotB,nz.lipA,nz.lipB]
        guard ids.allSatisfy({p.indices.contains($0) && p[$0].x.isFinite && p[$0].y.isFinite}) else {return false}
        let tolerance=referenceEndpointContactTolerance
        let origin=p[ids[0]]
        let axis=ids.map{p[$0]-origin}.max(by:{$0.lengthSquared<$1.lengthSquared}) ?? .zero
        let length=axis.length
        if length<=tolerance {return true}
        let normal=Vector2(x:-axis.y/length,y:axis.x/length)
        let transverse=ids.map{(p[$0]-origin).dot(normal)}
        return (transverse.max()! - transverse.min()!)<=tolerance
    }

    /// Rescue an actually inverted six-point mouth. A positive current mouth
    /// is judged with the real full boundary below, not a global centroid-side
    /// or lip-height proxy that fails when the flexible neck bends sideways.
    private func projectReferenceNozzleIfInverted(_ input:[Vector2],
        repairs:inout [[String:Any]]) throws -> [Vector2] {
        if numericalConstraintResponseEnabled && authoredMouthMaterialModeApplied {return input}
        guard let nz=nozzle,regions.indices.contains(nz.regionIndex) else {return input}
        let roles=[nz.rootA,nz.rootB,nz.knotA,nz.knotB,nz.lipA,nz.lipB]
        guard Set(roles).count==6,roles.allSatisfy({input.indices.contains($0)}) else {
            throw ContactLifecycleFailure(reason:"current_endpoint_nozzle_roles")
        }
        // Missing recovery data does not invalidate the current numerical pose.
        // Final full-boundary/orientation/contact checks judge that pose below.
        guard selfCCDStartPositions.count==input.count else {return input}
        let accepted=selfCCDStartPositions,ids=regions[nz.regionIndex].vertexIDs
        if referenceNozzleIsNumericalContact(input) {return input}
        if let area=Self.nozzleOrientationMeasure(input,ids:ids),area.area>0,area.floatArea>0 {return input}
        func frame(_ p:[Vector2])->(center:Vector2,x:Vector2,y:Vector2,width:Double)? {
            let center=(p[nz.rootA]+p[nz.rootB])*0.5,axis=p[nz.rootB]-p[nz.rootA],width=axis.length
            guard width.isFinite,width>1e-12 else {return nil}
            let x=axis*(1/width)
            return (center,x,Vector2(x:x.y,y:-x.x),width)
        }
        guard let old=frame(accepted),let current=frame(input),
              let area=Self.nozzleOrientationMeasure(accepted,ids:ids),area.area>0,area.floatArea>0 else {
            return input
        }
        var q=input
        let distal=[nz.knotA,nz.knotB,nz.lipA,nz.lipB],widthRatio=current.width/old.width
        for id in distal {
            let delta=accepted[id]-old.center
            q[id]=current.center+current.x*(delta.dot(old.x)*widthRatio)+current.y*delta.dot(old.y)
        }
        repairs.append(["kind":"comoving-nozzle","vertices":distal,
            "fixedRoots":[nz.rootA,nz.rootB],"reference":"accepted-substep",
            "before":distal.map{[input[$0].x,input[$0].y]},"after":distal.map{[q[$0].x,q[$0].y]},
            "maximumMovementM":distal.map{q[$0].distance(to:input[$0])}.max() ?? 0,
            "rootWidthRatio":widthRatio])
        return q
    }

    /// A floor can flatten the mouth and trigger its shape rescue after the
    /// shared wall pass. Preserve the six-point design, moving only its current
    /// local frame inward by the actual hard-wall deficit; no extra friction.
    private func projectReferenceNozzleWallContact(_ input:[Vector2],repairs:inout [[String:Any]]) -> [Vector2] {
        guard let nz=nozzle else {return input}
        let ids=[nz.rootA,nz.rootB,nz.knotA,nz.knotB,nz.lipA,nz.lipB]
        guard ids.allSatisfy({input.indices.contains($0)}) else {return input}
        var q=input
        for wall in currentNumericalEndpointWallPlanes {
            let n2=wall.normal.lengthSquared
            guard n2>0,let distance=ids.map({q[$0].dot(wall.normal)-wall.offset}).min(),distance<0 else {continue}
            let delta=wall.normal*((-distance+1e-12)/n2)
            for id in ids {q[id]+=delta}
            repairs.append(["kind":"current-nozzle-wall-frame","vertices":ids,
                "normal":[wall.normal.x,wall.normal.y],"actualDepthM":(-distance),"translation":[delta.x,delta.y]])
        }
        return q
    }

    private func prepareReferenceEndpointGeometry(_ input:[Vector2],repair:Bool) throws -> [Vector2] {
        var q=input
        guard q.count==vertexCount,q.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else {
            throw ContactLifecycleFailure(reason:"current_endpoint_nonfinite")
        }
        if currentNumericalPhysicalDomain == nil {
            let loops=loopRanges.map{Array($0.start..<($0.start+$0.count))}
            guard let outer=loops.first else {throw ContactLifecycleFailure(reason:"current_endpoint_missing_loop")}
            currentNumericalPhysicalDomain=try OrientedBoundaryDomain(outer:outer,holes:Array(loops.dropFirst()))
        }
        if repair {
            q=try projectReferenceNozzleIfInverted(q,repairs:&currentNumericalEndpointRepairs)
            // Static-wall arc order is already solved in the main contact pass.
            q=projectReferenceNozzleWallContact(q,repairs:&currentNumericalEndpointRepairs)
            // Reference holes need the same current cross-ring normal response
            // as owned holes. Their independent membrane loops can reach this
            // stage with an outside arc; the crossing-only repair otherwise
            // throws holeOutsideOuter before any such response is applied.
            // One current arc translation, followed by all original checks.
            q=normalizeCurrentHoleContact(q,repairs:&currentNumericalEndpointRepairs)
            q=try projectReferenceEndpointCrossings(q,domain:currentNumericalPhysicalDomain!,repairs:&currentNumericalEndpointRepairs)
        } else {try validateReferenceEndpoint(q,domain:currentNumericalPhysicalDomain!)}
        // The complete ordered material boundary has just passed its actual
        // topology/contact check. A mouth flattened by contact can reopen with
        // a reversed six-point root-chord area while its physical boundary is
        // still valid; that artificial closing chord is not a material edge.
        // Do not reject this pose merely because the old local frame/area
        // proxy has no positive reference. Real crossings/walls remain checked.
        return q
    }
    /// Select all terminal shapes while every body is still mutable. Shared
    /// contacts then see these choices (including an owned safe hold) together.
    func prepareEndpointForSharedFinalContact() throws {
        if useCurrentNumericalEndpoint {
            currentNumericalEndpointRepairs=[]
            do {
                workingPositions=try prepareReferenceEndpointGeometry(workingPositions,repair:true)
                sharedFinalEndpointPrepared=true
            } catch {
                // This is only preparation for the upcoming shared projection,
                // not the final geometric admission. Keep finite input and let
                // the original terminal repair/check own the actual final gate.
                guard workingPositions.count==vertexCount,workingPositions.allSatisfy({$0.x.isFinite && $0.y.isFinite}) else {throw error}
                referencePredictionAccounting["deferredSharedPreparation"]=String(describing:error)
                referencePredictionAccounting["preparationRepairAttempts"]=currentNumericalEndpointRepairs.count
                sharedFinalEndpointPrepared=false
                currentNumericalEndpointRepairs=[]
            }
        }
    }

    private func finishReferenceCurrentEndpoint(correctionLimit:Double,
        validate:(([Vector2],[Int])->String?)?) {
        terminalConstraintCalls += 1
        let entry=workingPositions, revision=provenanceRevision
        var q=entry
        if !numericalConstraintResponseEnabled && ContactSolver.selfCCDEnabled && !selfCCDWatch.isEmpty {
            let proposal = freshCrossingProposal(from: q)
            if proposal.passes > 0 && proposal.points.count == vertexCount &&
               proposal.points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) {
                q = proposal.points
            }
        }
        if !sharedFinalEndpointPrepared {currentNumericalEndpointRepairs=[]}
        do {
            if sharedFinalEndpointPrepared {
                do {q=try prepareReferenceEndpointGeometry(q,repair:false)}
                catch {
                    // Shared contact can itself create a true crossing on a
                    // short arc. Keep the existing rescue, without extra search.
                    referencePredictionAccounting["postSharedContactRepair"]=true
                    q=try prepareReferenceEndpointGeometry(q,repair:true)
                }
            } else {q=try prepareReferenceEndpointGeometry(q,repair:true)}
            if let validate,let reason=provenanceObserve({validate(q,Array(q.indices))}) {
                throw ContactLifecycleFailure(reason:reason)
            }
            try provenanceCommitCurrentEndpoint(q,expectedRevision:revision,alreadyValidated:true)
            currentNumericalEndpointCommits += 1
            terminalLastReason="reference_current_endpoint_committed"
            terminalLastEpochMotionReason="discrete_endpoint_no_sweep"
            terminalLastCombinedDisplacement=0;terminalLastRestorationDisplacement=0
        } catch {
            var backedOff: [Vector2]? = nil
            var unvalidated = false
            if !numericalConstraintResponseEnabled, selfCCDStartPositions.count == vertexCount {
                let epoch = selfCCDStartPositions
                // No scale 0.0 step: committing the accepted pose as success froze
                // a folded body (ALGO-AUDIT.md 2.2).
                for scale in [0.5, 0.25, 0.125] {
                    let trial = zip(epoch, q).map { a, b in a + (b - a) * scale }
                    if let repaired = try? prepareReferenceEndpointGeometry(trial, repair: true),
                       (validate == nil || provenanceObserve({ validate!(repaired, Array(repaired.indices)) }) == nil) {
                        backedOff = repaired
                        break
                    }
                }
            }
            // The endpoint check is a diagnostic, not a hold: when no reduced
            // step passes the check, commit the actual proposal unchanged.
            if backedOff == nil, q.count == vertexCount, q.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) {
                backedOff = q
                unvalidated = true
                referencePredictionAccounting["unvalidatedEndpointCommit"] = String(describing: error)
            }
            if let safe = backedOff, (try? provenanceCommitCurrentEndpoint(safe, expectedRevision: revision, alreadyValidated: true)) != nil {
                // Backoff replaces the contact-transported endpoint; align
                // history so that transport does not become a false velocity.
                workingPreviousPositions = safe
                currentNumericalEndpointCommits += 1
                terminalLastReason = unvalidated ? "reference_current_endpoint_unvalidated_" + String(describing: error)
                    : "reference_current_endpoint_committed"
                terminalLastEpochMotionReason = "discrete_endpoint_no_sweep"
                terminalLastCombinedDisplacement = 0; terminalLastRestorationDisplacement = 0
                return
            }
            // Only a nonfinite proposal or a refused provenance commit gets here.
            let reason="reference_current_endpoint_"+String(describing:error)
            var observation:[String:Any]=["reason":reason,
                "positions":q.map{[$0.x,$0.y]},"successors":nextVertex,
                "entry":entry.map{[$0.x,$0.y]},"epoch":selfCCDStartPositions.map{[$0.x,$0.y]},
                "repairs":currentNumericalEndpointRepairs,
                "loops":loopRanges.map{Array($0.start..<($0.start+$0.count))}]
            if let nz=nozzle,regions.indices.contains(nz.regionIndex),
               let area=Self.nozzleOrientationMeasure(q,ids:regions[nz.regionIndex].vertexIDs) {
                observation["nozzle"]=["vertices":regions[nz.regionIndex].vertexIDs,
                    "area":area.area,"floatArea":area.floatArea]
            }
            if let conflict=error as? OrientedBoundaryDomain.ValidationConflict {
                observation["support"]=conflict.vertexIDs
            }
            if regionBendingStageEnabled {observation["stageFacts"]=regionBendingStageFacts}
            currentNumericalEndpointFailure=observation
            abortOpenSubstep(cause:reason);terminalLastReason=reason
        }
    }

    private func finishTerminalConstraints(correctionLimit: Double, featureQuery: HardContactFeatureQuery?,
        validate: (([Vector2], [Int]) -> String?)?) {
        if useCurrentNumericalEndpoint, runtimeBackend == .reference {
            finishReferenceCurrentEndpoint(correctionLimit:correctionLimit,validate:validate)
            return
        }
        if hasSelectedDryGasReference,regions.contains(where:{$0.boundaryDomain != nil}) {
            finishSelectedCurrentStep(correctionLimit:correctionLimit,featureQuery:featureQuery,validate:validate)
            return
        }
        terminalConstraintCalls += 1
        // Four separate roles: epoch topology reference, live cap/budget baseline,
        // original CCD correction anchor, and the desired numerical endpoint.
        let entry = workingPositions, epochReference = selfCCDStartPositions
        let budget = provenanceBudget ?? RestorationWorkBudget()
        let commitRevision = provenanceRevision
        // Distinct candidate provenance: exact root identity, never an invented side.
        var referenceIdentityFailure: String? = nil
        var diagnosticAdmissionAccepted = false, diagnosticAcceptedMotionEntered = false
        emitTerminalReplay("begin", ["epochReference": SoftBalloon.replayPoints(epochReference),
            "preterminalInput": SoftBalloon.replayPoints(entry), "velocityHistory": SoftBalloon.replayPoints(workingPreviousPositions),
            "masses": workingMasses.prefix(256).map(SoftBalloon.replayBits), "restLengths": restEdgeLengths.prefix(256).map(SoftBalloon.replayBits),
            "lambdaMax": SoftBalloon.replayBits(law.lambdaMax), "successors": Array(nextVertex.prefix(256)),
            "watch": selfCCDWatch.prefix(65536).map { [Int($0.0), Int($0.1)] }, "watchCount": selfCCDWatch.count, "watchLimit": 65536,
            "ccdEnabled": ContactSolver.selfCCDEnabled, "ccdPasses": ContactSolver.selfCCDPasses,
            "ccdClampStep": SoftBalloon.replayBits(ContactSolver.selfCCDClampStep),
            "ccdMinRing": ContactSolver.selfCCDMinRing, "rigidCompensation": ContactSolver.untangleRigidCompensation,
            "regionOfVertex": Array(regionOfVertex.prefix(256)), "edgeOwner": Array(edgeOwner.prefix(256)),
            "regions": regions.prefix(256).map { ["name": $0.name, "vertexIDs": Array($0.vertexIDs.prefix(256)),
                "targetArea": $0.targetArea.map { SoftBalloon.replayBits($0) as Any } ?? NSNull(), "area": SoftBalloon.replayBits($0.area)] as [String: Any] },
            "correctionLimit": SoftBalloon.replayBits(correctionLimit), "invalidRecordedHardFeature": invalidHardContactFeature,
            "recordedHardFeatures": SoftBalloon.replayFeatures(hardContactPlanes.keys.sorted().flatMap { i in
                hardContactPlanes[i]!.map { (vertex: i, normal: $0.normal, offset: $0.offset) }
            }), "recordedHardFeatureCount": hardContactPlanes.values.reduce(0) { $0 + $1.count },
            "overflow": hardContactPlanes.values.reduce(0, { $0 + $1.count }) > 512 || selfCCDWatch.count > 65536])
        defer {
            emitTerminalReplay("end", ["acceptedMotionEntered": diagnosticAcceptedMotionEntered,
                "accepted": diagnosticAdmissionAccepted, "terminalReason": terminalLastReason,
                "epochReason": terminalLastEpochMotionReason, "sharedOuterPasses": budget.nonlinearPasses,
                "motionCalls": budget.motionCalls, "liveOutput": SoftBalloon.replayPoints(workingPositions)])
        }
        terminalLastCCDDisplacement = 0; terminalLastRestorationDisplacement = 0; terminalLastCombinedDisplacement = 0
        terminalLastEpochCorrectionDisplacement = 0; terminalLastEpochMotionReason = "not_attempted"
        var epochWitnessCaptured = false
        defer {
            terminalLastSharedNonlinearPasses = budget.nonlinearPasses
            terminalLastMotionCertificates = budget.motionCalls
            if epochWitnessCaptured {
                terminalFirstEpochMotionWitness?["terminalDisposition"] = terminalLastReason
                terminalFirstEpochMotionWitness?["epochDisposition"] = terminalLastEpochMotionReason
                terminalFirstEpochMotionWitness?["sharedNonlinearPasses"] = budget.nonlinearPasses
                terminalFirstEpochMotionWitness?["motionCertificates"] = budget.motionCalls
                terminalFirstEpochMotionWitness?["liveInputRetained"] = workingPositions == entry
                terminalFirstEpochMotionWitness?["liveOutput"] = workingPositions.prefix(256).map { p -> [Any] in
                    [p.x.isFinite ? p.x as Any : String(describing: p.x),
                     p.y.isFinite ? p.y as Any : String(describing: p.y)]
                }
            }
        }
        func reject(_ reason: String) {
            let retainedReason = referenceIdentityFailure ?? reason
            if let original = referenceIdentityFailure {
                emitTerminalReplay("reference_candidate_refused", ["originalFailure": original, "reason": reason])
            }
            abortOpenSubstep(cause:retainedReason)
            terminalLastReason = retainedReason
            contactOrientationRejections[reason, default: 0] += 1
            contactOrientationLastReason = retainedReason
        }
        func rejectEpoch(_ reason: String) {
            terminalLastEpochMotionReason = reason
            terminalEpochMotionRejections[reason, default: 0] += 1
            reject(reason)
        }
        var numericalContractionReference: [Vector2]? = nil
        var terminalEndpointDomain: TerminalEndpointDomain? = nil
        if ContactSolver.selfCCDEnabled, hasSelectedDryGasReference {
            guard selectedGasReferenceIdentity != nil, provenancePhase == .open,
                  provenanceRevision == commitRevision, provenanceFailureReason == nil,
                  let existingBudget = provenanceBudget, existingBudget === budget,
                  budget.physicalCertifier != nil else {
                reject("selected_scratch_missing_owned_epoch"); return
            }
            do {
                try provenanceCheckThread()
                terminalEndpointDomain = try captureTerminalEndpointDomain(epochReference, budget: budget)
            } catch let failure as TerminalEndpointScanFailure {
                reject(failure.rawValue); return
            } catch { reject("selected_scratch_authentication_\(error)"); return }
            guard let reference = Self.selectedComovingContractionReference(epoch: epochReference,
                input: entry, masses: workingMasses) else {
                reject("selected_scratch_nonfinite_reference"); return
            }
            numericalContractionReference = reference
        }
        let terminalInput = entry
        let ccd = ContactSolver.selfCCDEnabled ? freshCrossingProposal(from: terminalInput, workBudget: budget,
            numericalContractionReference: numericalContractionReference)
            : FreshCrossingProposal(points: terminalInput, reason: nil, passes: 0)
        terminalLastCCDDisplacement = SoftBalloon.maximumMovement(ccd.points, from: entry)
        emitTerminalReplay("scratch", ["originalScratch": SoftBalloon.replayPoints(ccd.points),
            "ccdReason": ccd.reason.map { $0 as Any } ?? NSNull(), "ccdPasses": ccd.passes, "motionCalls": budget.motionCalls])
        let invalidSeedMode = ccd.reason == "ccd_residual_body_self_intersection"
        let reference = invalidSeedMode ? epochReference : nil
        let captured = invalidSeedMode && recordResidualCCDSeed(input: entry, seed: ccd.points,
            reference: epochReference, passes: ccd.passes, correctionLimit: correctionLimit)
        defer {
            if captured {
                terminalFirstResidualCCDWitness?["terminalDisposition"] = terminalLastReason
                terminalFirstResidualCCDWitness?["restorationDisposition"] = contactOrientationLastReason
                terminalFirstResidualCCDWitness?["restorationAttemptsAfter"] = contactOrientationAttempts
                terminalFirstResidualCCDWitness?["restorationCommitsAfter"] = contactOrientationCommits
                terminalFirstResidualCCDWitness?["lastRestorationDisplacement"] = terminalLastRestorationDisplacement.isFinite
                    ? terminalLastRestorationDisplacement as Any : String(describing: terminalLastRestorationDisplacement)
                terminalFirstResidualCCDWitness?["lastCombinedDisplacement"] = terminalLastCombinedDisplacement.isFinite
                    ? terminalLastCombinedDisplacement as Any : String(describing: terminalLastCombinedDisplacement)
                terminalFirstResidualCCDWitness?["liveInputRetained"] = workingPositions == entry
                terminalFirstResidualCCDWitness?["liveOutputKind"] = terminalLastReason == "committed" ? "committed_final_pose" : "uncommitted_live_pose"
                terminalFirstResidualCCDWitness?["liveOutput"] = workingPositions.prefix(256).map { p -> [Any] in
                    [p.x.isFinite ? p.x as Any : String(describing: p.x),
                     p.y.isFinite ? p.y as Any : String(describing: p.y)]
                }
            }
        }
        if let reason = ccd.reason, !invalidSeedMode {
            // The scratch contraction chord is numerical, not physical motion.
            // Keep its rejection, but an authenticated full epoch certificate may
            // admit this endpoint to the unchanged remaining terminal gates.
            var physicalScratchAccepted = false
            if reason == "ccd_uncertain_interval", countedPairs(in: ccd.points).isEmpty,
               provenancePhase == .open, provenanceRevision == commitRevision,
               provenanceFailureReason == nil, let existingBudget = provenanceBudget,
               existingBudget === budget, budget.physicalCertifier != nil {
                do {
                    try provenanceCheckThread()
                    try provenanceValidateRoot(epochReference)
                    let physical = budget.certifyPhysical(from: epochReference, to: ccd.points,
                        successors: nextVertex, eligible: isTrueSelfIntersectionPair)
                    physicalScratchAccepted = physical.accepted
                    emitTerminalReplay("scratch_epoch_fallback", ["privateReason": reason,
                        "accepted": physical.accepted, "reason": physical.reason,
                        "nodes": physical.nodes, "motionCalls": budget.motionCalls,
                        "blockedPair": physical.blockedPair.map { $0 as Any } ?? NSNull()])
                } catch {
                    emitTerminalReplay("scratch_epoch_fallback", ["privateReason": reason,
                        "accepted": false, "reason": "authentication_\(error)",
                        "motionCalls": budget.motionCalls])
                }
            }
            if !physicalScratchAccepted {
                terminalCCDRejections[reason, default: 0] += 1; terminalLastReason = reason; return
            }
        }
        if !invalidSeedMode {
            switch terminalEndpointPairs(in: ccd.points, domain: terminalEndpointDomain) {
            case let .complete(pairs):
                guard pairs.isEmpty else {
                    terminalLastReason = "terminal_input_counted_crossing"
                    terminalCCDRejections[terminalLastReason, default: 0] += 1; return
                }
            case let .refused(failure): reject(failure.rawValue); return
            }
        }
        var proposal = coupledRestorationProposal(anchor: ccd.points, combinedOrigin: entry,
            correctionLimit: correctionLimit, featureQuery: featureQuery, validate: validate,
            invalidSeedReference: reference, workBudget: budget,
            targetEpochAdmissionReference: epochReference)
        if proposal.points == nil,
           case let .historicalPairSideUnresolved(failedReference)? = proposal.typedFailure {
            referenceIdentityFailure = proposal.reason
            emitTerminalReplay("reference_candidate_attempt", ["originalFailure": proposal.reason,
                "sharedOuterPasses": budget.nonlinearPasses, "motionCalls": budget.motionCalls])
            // Only this optional route has a fixed evidence/allocation envelope.
            guard vertexCount <= 256, proposal.historicalPairs.count <= 128,
                  proposal.retainedHardFeatures.count <= 512 else {
                reject("reference_candidate_capacity"); return
            }
            guard invalidSeedMode, provenanceBits(failedReference) == provenanceBits(epochReference),
                  epochReference.count == vertexCount,
                  epochReference.allSatisfy({ $0.x.isFinite && $0.y.isFinite }), provenancePhase == .open,
                  provenanceRevision == commitRevision, provenanceFailureReason == nil,
                  let existingBudget = provenanceBudget, existingBudget === budget,
                  budget.physicalCertifier != nil else {
                reject("reference_candidate_binding"); return
            }
            guard budget.consumeNonlinearPass() else {
                reject("reference_candidate_work_budget_exhausted"); return
            }
            do {
                try provenanceCheckThread()
                try provenanceValidateRoot(epochReference)
            } catch { reject("reference_candidate_authentication_\(error)"); return }
            guard validate != nil else { reject("missing_hard_geometry_validator"); return }
            guard let featureQuery else { reject("reference_candidate_missing_feature_query"); return }
            let fresh = provenanceObserve { featureQuery(epochReference, Array(epochReference.indices)) }
            if let reason = fresh.rejection { reject(reason); return }
            guard fresh.features.count <= 512 - proposal.retainedHardFeatures.count else {
                reject("reference_candidate_feature_capacity"); return
            }
            proposal.retainedHardFeatures.append(contentsOf: fresh.features)
            for feature in proposal.retainedHardFeatures {
                guard epochReference.indices.contains(feature.vertex),
                      feature.normal.x.isFinite, feature.normal.y.isFinite,
                      feature.normal.lengthSquared.isFinite, feature.normal.lengthSquared > 0,
                      feature.offset.isFinite,
                      HardContactPlane(normal: feature.normal, offset: feature.offset).contains(epochReference[feature.vertex]) else {
                    reject("reference_candidate_hard_feature"); return
                }
            }
            proposal.points = epochReference
            proposal.primaryCapVertices = Set(epochReference.indices)
            proposal.reason = "authenticated_reference_identity"
        }
        guard var q = proposal.points else { terminalLastReason = proposal.reason; return }
        emitTerminalReplay("epoch_target", ["desiredTarget": SoftBalloon.replayPoints(q),
            "inheritedPrimary": Array(proposal.primaryCapVertices.sorted().prefix(256)), "primaryCount": proposal.primaryCapVertices.count,
            "inheritedHardFeatures": SoftBalloon.replayFeatures(proposal.retainedHardFeatures), "hardFeatureCount": proposal.retainedHardFeatures.count,
            "historicalPairs": SoftBalloon.replayPairs(proposal.historicalPairs), "historicalPairCount": proposal.historicalPairs.count,
            "sharedOuterPasses": budget.nonlinearPasses, "motionCalls": budget.motionCalls,
            "overflow": proposal.retainedHardFeatures.count > 512 || proposal.historicalPairs.count > 128])
        guard epochReference.count == vertexCount,
              epochReference.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            rejectEpoch("invalid_accepted_motion_reference"); return
        }
        switch terminalEndpointPairs(in: epochReference, domain: terminalEndpointDomain) {
        case let .complete(pairs):
            guard pairs.isEmpty else { rejectEpoch("invalid_accepted_motion_reference"); return }
        case let .refused(failure): rejectEpoch(failure.rawValue); return
        }
        // This replaces the old preterminal-input chord gate. The numerical
        // projector target is not the physical start, even though it was live.
        let epochMotion = budget.certifyPhysical(from: epochReference, to: q, successors: nextVertex,
                                         eligible: isTrueSelfIntersectionPair)
        if !epochMotion.accepted {
            if referenceIdentityFailure != nil {
                rejectEpoch("accepted_motion_" + epochMotion.reason); return
            }
            terminalLastEpochMotionReason = epochMotion.reason
            epochWitnessCaptured = recordEpochMotion(reference: epochReference, input: entry,
                scratch: ccd.points, target: q, primary: proposal.primaryCapVertices,
                inheritedHardFeatures: proposal.retainedHardFeatures, motion: epochMotion, correctionLimit: correctionLimit)
            guard let pair = epochMotion.blockedPair, pair.count == 2 else {
                rejectEpoch("accepted_motion_" + epochMotion.reason); return
            }
            let target = q
            diagnosticAcceptedMotionEntered = true
            emitTerminalReplay("epoch_blocker", ["reason": epochMotion.reason, "blockedPair": pair,
                "nodes": epochMotion.nodes, "sharedOuterPasses": budget.nonlinearPasses, "motionCalls": budget.motionCalls])
            let corrected = coupledRestorationProposal(anchor: target, combinedOrigin: entry,
                correctionLimit: correctionLimit, featureQuery: featureQuery, validate: validate,
                acceptedMotionReference: epochReference, initialPrimaryVertices: proposal.primaryCapVertices,
                initialMotionPair: pair, originalRestorationAnchor: ccd.points, workBudget: budget,
                requiredHistoricalPairs: proposal.historicalPairs, initialHardFeatures: proposal.retainedHardFeatures)
            guard let correctedPoints = corrected.points else {
                // The proposal already records its numerical rejection exactly once.
                terminalLastReason = corrected.reason; terminalLastEpochMotionReason = corrected.reason
                terminalEpochMotionRejections[corrected.reason, default: 0] += 1; return
            }
            q = correctedPoints; proposal = corrected
            terminalLastEpochCorrectionDisplacement = SoftBalloon.maximumMovement(q, from: target)
            // The successful accepted-motion proposal has certified this exact
            // epoch, endpoint, successor graph and full eligible domain already.
            terminalLastEpochMotionReason = "corrected_certified"
        } else {
            terminalLastEpochMotionReason = "certified"
        }
        let moved = entry.indices.filter { q[$0] != entry[$0] }
        let combined = SoftBalloon.maximumMovement(q, from: entry)
        let originalRestoration = SoftBalloon.maximumMovement(q, from: ccd.points)
        terminalLastCombinedDisplacement = combined
        terminalLastRestorationDisplacement = originalRestoration
        guard combined.isFinite, originalRestoration.isFinite, !correctionLimit.isNaN,
              correctionLimit > 0 else { reject("invalid_terminal_displacement"); return }
        noteTerminalDisplacementBudget(site:"reference.finishTerminalConstraints",
            combined:combined,restored:originalRestoration,limit:correctionLimit)
        switch terminalEndpointPairs(in: q, domain: terminalEndpointDomain) {
        case let .complete(pairs):
            guard pairs.isEmpty else { reject("terminal_body_self_intersection"); return }
        case let .refused(failure): reject(failure.rawValue); return
        }
        for i in q.indices {
            let check = restorationCapCheck(i, entry: entry, anchor: ccd.points, candidate: q,
                                            primaryVertices: proposal.primaryCapVertices)
            if !check.accepted {
                recordCapRejection(check, reason: "terminal_affected_hard_cap")
                reject("terminal_affected_hard_cap"); return
            }
        }
        if let nz = nozzle, regions.indices.contains(nz.regionIndex) {
            guard let a = SoftBalloon.nozzleOrientationMeasure(q, ids: regions[nz.regionIndex].vertexIDs),
                  a.area > 0, a.floatArea > 0 else { reject("terminal_nozzle_orientation"); return }
        }
        guard !invalidHardContactFeature else { reject("invalid_recorded_hard_feature"); return }
        guard hardContactPlanes.allSatisfy({ i, planes in
            q.indices.contains(i) && planes.allSatisfy { $0.contains(q[i]) }
        }) else { reject("terminal_recorded_hard_penetration"); return }
        // Accepted-endpoint coverage includes untouched vertices. The World
        // callback retains its exact hard/ramp/layer/bypass applicability rules.
        if let validate {
            if let reason = provenanceObserve({ validate(q,Array(q.indices)) }) { reject(reason); return }
        } else if !hardContactPlanes.isEmpty { reject("missing_hard_geometry_validator"); return }
        guard proposal.historicalPairs.allSatisfy({ restorationPairSideCertified($0, in: q) }) else {
            reject("terminal_historical_side_unresolved"); return
        }
        if let originalFailure = referenceIdentityFailure {
            guard provenanceBits(q) == provenanceBits(epochReference), provenanceRevision == commitRevision,
                  proposal.coverageStage == nil, epochMotion.coverageStage != nil else {
                reject("reference_candidate_identity_lost"); return
            }
            // Identity is the proof of unchanged historical geometry. Previously
            // constructed oriented obligations above remain independently required.
            emitTerminalReplay("reference_candidate_gates_passed", ["originalFailure": originalFailure,
                "kind": "authenticated_reference_identity", "sharedOuterPasses": budget.nonlinearPasses,
                "motionCalls": budget.motionCalls])
        }
        do {
            try provenanceCommit(q, stage: proposal.coverageStage ?? epochMotion.coverageStage,
                                 expectedRevision:commitRevision)
        } catch { reject("contact_provenance_final_commit_\(error)"); return }
        // Every success, including no movement and no nozzle, passed the same
        // epoch admission. No history/reference/velocity compensation is written.
        diagnosticAdmissionAccepted = true
        if moved.isEmpty { terminalLastReason = proposal.reason; return }
        terminalLastReason = "committed"
        terminalMaximumCombinedDisplacement = Swift.max(terminalMaximumCombinedDisplacement, combined)
        if terminalLastEpochMotionReason == "corrected_certified" { terminalEpochMotionCorrections += 1 }
        if proposal.attempted {
            contactOrientationCommits += 1; contactOrientationLastReason = "committed"
            contactOrientationMaximumCorrection = Swift.max(contactOrientationMaximumCorrection, originalRestoration)
        }
        if ContactSolver.diagnosticCounters { ContactSolver.diagnosticCCDClamps += ccd.passes }
    }

    /// 子步末段：速度回算、几何与virial读数、可选每秒阻尼（Q29；参考试验不用）。
    /// 关掉即退回决策172 之前的行为（搬运整份驻留穿透），只给诊断做A/B用。
    public static var transportOnlyNewPenetration = true
    /// 上一子步各顶点的穿透深度，与本子步的对比给出「新增穿透」（决策172）。
    var lastPenetration: [Double] = []
    var penetrationNow: [Double] = []
    /// 本子步里**由窗口**造成的穿透深度（`penetrationNow` 的子集：墙的那份不进这里）。
    /// 只有 `SoftBalloon.unfoldContactSkipWallsOnly` 用得到，见 `unfoldInvertedRegions`。
    var windowPenetrationNow: [Double] = []
    /// `mouthSolidAreaFloor` only: the direction of the last contact correction each vertex got
    /// (out of the obstacle) and the substep it was recorded in (`mouthFloorSubstep`).
    var mouthFloorContactNormal: [Vector2] = []
    var mouthFloorContactStamp: [Int] = []
    /// What pressed it: 1 screen wall, 2 window, 3 another balloon.
    var mouthFloorContactKind: [UInt8] = []
    var mouthFloorSubstep = 0


    public func endSubstep(dt: Double, options: SolverOptions, contactCorrectionLimit: Double? = nil,
                           hardContactValidator: (([Vector2], [Int]) -> String?)? = nil,
                           hardContactFeatureQuery: HardContactFeatureQuery? = nil) throws {
        try endSubstep(dt: dt, options: options, contactCorrectionLimit: contactCorrectionLimit,
            hardContactValidator: hardContactValidator, hardContactFeatureQuery: hardContactFeatureQuery,
            deferVelocity: false)
    }
    /// Whether `endSubstep(..., deferVelocity: true)` may stop at the committed pose: not for a
    /// standalone body (its frame ledger retires at the end of the substep), nor under a body-frame
    /// constraint (its weights live only inside the call).
    var canDeferSubstepVelocity: Bool {
        !provenanceStandaloneMode && constrainedVelocityWeights == nil && ownedTerminalValueCapture == nil
    }
    /// With `deferVelocity` the substep stops once the accepted pose is committed and checked, and
    /// `finishDeferredSubstepVelocity` runs the rest (velocity, filters, region geometry) later. That
    /// rest reads and writes only this body and no other body's end of substep reads it, so the world
    /// runs it for all bodies after their commits. Without it, the same statements run in the same order.
    func endSubstep(dt: Double, options: SolverOptions, contactCorrectionLimit: Double?,
                    hardContactValidator: (([Vector2], [Int]) -> String?)?,
                    hardContactFeatureQuery: HardContactFeatureQuery?, deferVelocity: Bool) throws {
        do {
            // Installed-reference goal validation begins with the same material
            // check. No state change occurs between these adjacent calls.
            // Non-selected bodies still require their standalone material check.
            if dryReferenceInstallation == nil { try checkLocalMaterialState() }
            try validateSelectedReferenceGoals()
        }
        catch { abortOpenSubstep(cause: String(describing: error)); throw error }
        try provenanceCheckLifecycleControl()
        guard provenancePhase == .open else { throw provenanceFail("contact_provenance_end_without_epoch") }
        if let reason = provenanceFailureReason { abortOpenSubstep(cause:reason); throw ContactLifecycleFailure(reason:reason) }
        if deferVelocity && !canDeferSubstepVelocity { throw provenanceFail("deferred_substep_velocity_unsupported") }
        // Set once the pose is committed and the velocity is left to `finishDeferredSubstepVelocity`,
        // which then clears the selected empty context (the frame ledger and capture are inactive).
        var velocityDeferred = false
        defer { if !velocityDeferred { selectedEmptyFreeContext = nil } }
        let standaloneFrame = provenanceStandaloneMode ? provenanceFrameID : nil
        defer { if let frame = standaloneFrame { retireFrameLedger(frameID:frame) } }
        provenanceStageHook("7附着+再兜底后")
        if let reason = provenanceFailureReason { abortOpenSubstep(cause:reason); throw provenanceFail(reason) }
        let previousOwnedCapture = ownedTerminalValueCapture
        let effectiveTerminalCorrectionLimit = contactCorrectionLimit ?? ContactSolver().maxCorrectionEffective
        defer { ownedTerminalValueCapture = previousOwnedCapture }
        ownedTerminalValueCapture?.record("model", ownedTerminalModelValues(dt:dt, options:options,
            correctionLimit:effectiveTerminalCorrectionLimit))
        finishTerminalConstraints(correctionLimit: effectiveTerminalCorrectionLimit,
                                  featureQuery: hardContactFeatureQuery, validate: hardContactValidator)
        guard provenancePhase == .ready, provenanceFailureReason == nil else {
            let reason = provenanceFailureReason ?? terminalLastReason
            abortOpenSubstep(cause:reason)
            throw provenanceFail(reason)
        }
        // The existing final-position hook now includes the transactional contact closure.
        provenanceStageHook("7.5夹持后")
        guard provenanceFailureReason == nil else { throw provenanceFail(provenanceFailureReason!) }
        if deferVelocity { velocityDeferred = true; return }
        try finishSubstepVelocity(dt: dt, options: options)
    }
    /// The rest of a substep whose `endSubstep` deferred it, as one body's task.
    func finishDeferredSubstepVelocity(dt: Double, options: SolverOptions) throws {
        defer { selectedEmptyFreeContext = nil }
        try finishSubstepVelocity(dt: dt, options: options)
    }
    /// Velocity from the accepted pose, the passive filters and the region geometry of the substep end.
    private func finishSubstepVelocity(dt: Double, options: SolverOptions) throws {
        // 滚动穿透记录：没接触到的顶点自然归零，接触解除后不会留下陈值
        if lastPenetration.count == vertexCount {
            for i in 0..<vertexCount { lastPenetration[i] = penetrationNow[i]; penetrationNow[i] = 0 }
        }
        if SoftBalloon.mouthSolidAreaFloor > 0 { mouthFloorSubstep &+= 1 }
        if windowPenetrationNow.count == vertexCount {
            for i in 0..<vertexCount { windowPenetrationNow[i] = 0 }
        }
        if gasLoadContactBits.count == vertexCount {
            // This substep's bits become the previous substep's; older ones expire.
            for i in 0..<vertexCount { gasLoadContactBits[i] = (gasLoadContactBits[i] & (Self.gasLoadPeerNow | Self.gasLoadSweepNow)) << 1 }
        }
        advanceGasLoad(dt: dt)
        advanceLocalFill(dt: dt)
        let invDt = 1.0 / dt
        for i in 0..<vertexCount { workingVelocities[i] = (workingPositions[i] - workingPreviousPositions[i]) * invDt }
        let acceptedConstraintVelocity = constrainedRigidVelocity(workingVelocities)
        finishReferenceNetProjectionVelocity(dt:dt)
        if options.velocityRetentionPerSecond < 1.0 {
            let k = pow(options.velocityRetentionPerSecond, dt)
            for i in 0..<vertexCount { workingVelocities[i] *= k }
        }
        // 振动阻尼（决策118）：约束之间解不完的残差会激起一个不衰减的交换模态——
        // bunny两只耳朵的喉道在守恒的腔面积里互相抢，反相振荡7帧一个周期、静置3 s也不停
        // （实测充1次后仍有0.52 m/s）。整体阻尼压不掉它（那会连正常运动一起压），
        // 这里只压「比τ快的那一部分」：低通出慢分量，把高频残差按γ扣掉，刚体运动与慢形变原样保留。
        if options.vibrationDamping > 0, options.vibrationDampingTau > 0, dt > 0 {
            if hasSelectedDryGasReference {
                do { try dampSelectedVibration(dt: dt, options: options) }
                catch { selectedPassiveFilterFailures += 1; abortSelectedGasReference(error); throw error }
            } else {
                dampVibration(dt: dt, gamma: options.vibrationDamping, tau: options.vibrationDampingTau)
            }
        }
        // 顶点速度上限只夹**形变**速度（决策120）：原来夹的是总速度，而上限按气量缩放、低气量时只有1.5 m/s，
        // 于是4 m/s的抛掷在松手那一刻就被夹掉；又因为是逐顶点夹总速度，快慢不同的顶点被夹的比例不同，
        // 速度场被扭曲，观感是「突然减速并向随机方向改向」（需求方2026-09-16）。
        // 刚体平移与转动另按一个固定的绝对上限兜底，防整体飞出去。
        if options.contourCirculationDamping > 0 { dampContourCirculation(options.contourCirculationDamping) }
        if options.maxVertexSpeed.isFinite {
            clampSpeeds(deformationMax: options.maxVertexSpeed, rigidMax: options.maxRigidSpeed)
        }
        preserveConstrainedRigidVelocity(acceptedConstraintVelocity, dt: dt, options: options)
        updateRegionGeometry()
        updateVirialPressure(options: options)
    }

    /// 只夹**形变**速度，刚体平移与转动另按`rigidMax`兜底（决策120的口径）。
    /// 逐顶点夹总速度会按各自的速度大小缩放不同比例，速度场被扭曲，观感是「突然减速并向随机方向改向」。
    /// `endSubstep`与退避限速（决策147）都走这里。
    /// 相对标准面积的亏空比例（0到1）。只算腔，不算喉道（喉道本来就随附肢伸缩）。
    /// 退避的「被压扁」判据用它（决策164）。
    func standardAreaDeficit() -> Double {
        var area = 0.0, std = 0.0
        for r in regions where !r.isThroat { area += r.area; std += r.standardArea }
        guard std > 1e-12 else { return 0 }
        return Swift.max(0, 1 - area / std)
    }

    func clampSpeeds(deformationMax: Double, rigidMax: Double) {
        let vMax = Swift.max(deformationMax, 1e-3)
        let (com, vc, omega) = rigidVelocity()
        let rigidSpeed = vc.length
        var vcClamped = vc
        let cap = Swift.max(rigidMax, vMax)
        if rigidSpeed > cap {
            vcClamped = vc * (cap / rigidSpeed)
        }
        for i in 0..<vertexCount {
            let r = workingPositions[i] - com
            let rigid = vc + Vector2(x: -omega * r.y, y: omega * r.x)
            var def = workingVelocities[i] - rigid
            let speed = def.length
            if speed > vMax {
                def *= vMax / speed
            }
            workingVelocities[i] = vcClamped + Vector2(x: -omega * r.y, y: omega * r.x) + def
        }
    }

    /// 逐边迎风二次阻力，隐式更新v_n ← v_n/(1 + c|v_n|dt)。
    func applyDragImplicit(dt: Double, env: GasEnvironment, options: SolverOptions) {
        let cd = options.dragCoefficient
        // 阻力只作用于「向外运动」的顶点（下面的vn <= 0跳过），这是个单边力场：
        // 外形不规则时，同一转动在一部分边上是向外、另一部分是向内，只damp向外的那半就成了棘轮，
        // 会把气球越转越快（bunny松手8 s后从1 deg/s升到4.7 deg/s，关掉阻力则恒定不变；本机实测）。
        // 静止空气里的阻力不可能增大角动量，这里记下投放前的读数，事后把多出来的部分扣回去（决策112）。
        let lBefore = options.dragAngularClamp ? velocityAngularMomentum() : 0
        for i in 0..<vertexCount {
            let j = nextVertex[i]
            let e = workingPositions[j] - workingPositions[i]
            let len = e.length
            if len < 1e-9 { continue }
            let normal = Vector2(x: e.y / len, y: -e.x / len)  // 逆时针外环（孔环顺时针）的外法向
            let owner = edgeOwner[i]
            let depth = owner >= 0 ? regions[owner].depth() : 0.05
            for vid in [i, j] {
                let vn = workingVelocities[vid].dot(normal)
                if vn <= 0 { continue }
                let c = 0.5 * env.density * cd * (0.5 * len) * depth / workingMasses[vid]
                let vnNew = vn / (1.0 + c * vn * dt)
                workingVelocities[vid] += normal * (vnNew - vn)
            }
        }
        if options.dragAngularClamp { clampAngularMomentum(notBeyond: lBefore) }
    }

    /// 速度场相对质心的角动量（与`angularMomentum(dt:)`同口径，但直接读速度）。
    func velocityAngularMomentum() -> Double {
        var mSum = 0.0, com = Vector2.zero, p = Vector2.zero
        for i in 0..<vertexCount { mSum += workingMasses[i]; com += workingPositions[i] * workingMasses[i]; p += workingVelocities[i] * workingMasses[i] }
        guard mSum > 1e-12 else { return 0 }
        com *= 1.0 / mSum
        let vc = p * (1.0 / mSum)
        var l = 0.0
        for i in 0..<vertexCount {
            let r = workingPositions[i] - com
            let v = workingVelocities[i] - vc
            l += workingMasses[i] * (r.x * v.y - r.y * v.x)
        }
        return l
    }

    /// 把角动量拉回不超过`limit`（同号且更大时拉回limit，反号时拉到0），靠叠加一个刚体转动实现。
    func clampAngularMomentum(notBeyond limit: Double) {
        let now = velocityAngularMomentum()
        let target: Double
        if now * limit < 0 { target = 0 }
        else if abs(now) > abs(limit) { target = limit }
        else { return }
        var mSum = 0.0, com = Vector2.zero
        for i in 0..<vertexCount { mSum += workingMasses[i]; com += workingPositions[i] * workingMasses[i] }
        guard mSum > 1e-12 else { return }
        com *= 1.0 / mSum
        var inertia = 0.0
        for i in 0..<vertexCount {
            let r = workingPositions[i] - com
            inertia += workingMasses[i] * (r.x * r.x + r.y * r.y)
        }
        guard inertia > 1e-12 else { return }
        let dOmega = (target - now) / inertia
        for i in 0..<vertexCount {
            let r = workingPositions[i] - com
            workingVelocities[i] += Vector2(x: -dOmega * r.y, y: dOmega * r.x)
        }
    }

    // MARK: - 外力

    /// 某腔的液面：解液面高度h使多边形h以下的面积等于V_liq/D̄（算法设计5.2）。
    /// `down`是重力方向单位向量；高度坐标沿-down。无液体、顶点不足、面积非正时为nil。
    ///
    /// 由`accumulateHydrostaticForces`原地抽出（求解步骤与迭代次数逐字未动，静压结果逐位不变），
    /// 另供气嘴排水（`GasNetwork`判唇口是否在液面以下并取液柱静压）与快照的水位字段共用。
    func liquidSurface(region: Region, down: Vector2)
        -> (level: Double, meanDepth: Double, hMin: Double, hMax: Double)? {
        let ids = region.vertexIDs
        if ids.count < 3 || region.liquidVolume <= 0 { return nil }
        let meanDepth = region.meanDepth()
        let wetAreaTarget = region.liquidVolume / max(meanDepth, 1e-9)
        let pts = ids.map { workingPositions[$0] }
        let heights = pts.map { -$0.dot(down) }
        guard let hMin = heights.min(), let hMax = heights.max() else { return nil }
        let fullArea = PolygonMath.signedArea(pts)
        if wetAreaTarget >= fullArea { return (hMax, meanDepth, hMin, hMax) }
        var lo = hMin, hi = hMax
        for _ in 0..<28 {
            let mid = 0.5 * (lo + hi)
            let a = PolygonMath.areaBelow(pts, heights: heights, level: mid)
            if a < wetAreaTarget { lo = mid } else { hi = mid }
        }
        return (0.5 * (lo + hi), meanDepth, hMin, hMax)
    }

    /// 同上，直接给重力向量（零重力时无液面，返回nil）。
    func liquidSurface(region: Region, gravity: Vector2)
        -> (level: Double, meanDepth: Double, hMin: Double, hMax: Double)? {
        let g = gravity.length
        if g <= 0 { return nil }
        return liquidSurface(region: region, down: gravity * (1.0 / g))
    }

    /// 液体静压（算法设计5.2）：解液面高度使多边形液面以下面积 = V_liq/D̄，液面以下每条多边形边受ρ_liq·g·(h - y)·L·D̄的外法向力。
    /// 闭合弦也承压，使净力恰等于液体重量（高斯定理）；液体质量计入惯性但不另受重力。
    func accumulateHydrostaticForces(env: GasEnvironment) {
        let gMag = env.gravity.length
        if gMag <= 0 { return }
        let down = env.gravity * (1.0 / gMag)
        for region in regions where region.liquidVolume > 0 && !region.isThroat {
            let ids = region.vertexIDs
            let count = ids.count
            if count < 3 { continue }
            guard let s = liquidSurface(region: region, down: down) else { continue }
            let meanDepth = s.meanDepth
            let level = s.level
            let rho = PhysicsConstants.waterDensity
            for k in 0..<count {
                let i = ids[k]
                let j = ids[(k + 1) % count]
                let a = workingPositions[i], b = workingPositions[j]
                let e = b - a
                let len = e.length
                if len < 1e-12 { continue }
                let outward = Vector2(x: e.y / len, y: -e.x / len)
                // 边上静压沿边线性变化。两端都淹没：平均压差ρg(da+db)/2作用于全长，力对半分配；
                // 一端淹没：只对淹没段积分，平均压差ρg·d_wet/2，作用长度为淹没段，力按2:1偏向淹没端。
                let ha = -a.dot(down), hb = -b.dot(down)
                let da = max(level - ha, 0.0), db = max(level - hb, 0.0)
                if da <= 0 && db <= 0 { continue }
                let rhoG = rho * gMag
                var force: Vector2
                var wa: Double
                if da > 0 && db > 0 {
                    force = outward * (rhoG * 0.5 * (da + db) * len * meanDepth)
                    wa = 0.5
                } else if da > 0 {
                    let frac = da / (da + (hb - level))
                    force = outward * (rhoG * 0.5 * da * len * frac * meanDepth)
                    wa = 2.0 / 3.0
                } else {
                    let frac = db / (db + (ha - level))
                    force = outward * (rhoG * 0.5 * db * len * frac * meanDepth)
                    wa = 1.0 / 3.0
                }
                workingExternalForces[i] += force * wa
                workingExternalForces[j] += force * (1.0 - wa)
            }
        }
    }

    /// 液面晃荡的近似推进（水位可视化，IF提案）。**只作渲染修饰，不进静压力**：
    /// `accumulateHydrostaticForces`仍按水平液面算，因此开关这一段不改变任何力学量。
    ///
    /// 模型（每腔4个标量状态）：自由液面在准静态下垂直于有效重力g_eff = g - a_腔，
    /// 对应的平衡倾角θ_eq = atan2(g_eff沿水平的分量, g_eff沿竖直的分量)；
    /// 真实液面不是瞬时跟上而是以自由液面一阶反对称模的固有频率绕θ_eq振荡，故取阻尼振子
    ///     θ̈ = ω²(θ_eq - θ) - 2ζω·θ̇
    /// ω² = (π·g/L)·tanh(π·h/L)（矩形容器一阶模的经典式，L为液面宽度、h为液深）。
    /// 一阶驻波振幅A同样是一个振子，由竖直方向的有效重力变化驱动：
    ///     Ä = ω₂²(A_eq - A) - 2ζ₂ω₂·Ȧ，A_eq = (a_竖直/g)·L/8，ω₂² = (2π·g/L)·tanh(2π·h/L)
    /// 对每帧固定的目标与频率作精确阻尼振子推进，无半隐式欧拉的频率步长稳定性限制。
    ///
    /// 阻尼取值：光滑刚性容器的真实ζ约0.005到0.02，那样晃十几秒不停；这里取0.15，
    /// 对round（L ≈ 0.30 m、h ≈ 0.15 m、ω = 9.7 rad/s、周期0.65 s）约2 s衰减到十分之一，是观感取值不是实测值。
    /// Exact constant-target damped oscillator frame transition. Inputs must be finite,
    /// with dt, omega and damping nonnegative, and representable state arithmetic.
    /// Damping is not clamped: under-, critical and over-damping retain the same ODE.
    /// Only visual state uses this helper; the caller retains its existing wave cap.
    static func advanceLiquidOscillator(position x: Double, rate v: Double,
                                        target: Double, omega: Double,
                                        damping zeta: Double, dt: Double) -> (Double, Double) {
        // Preserve historical arithmetic for configurations outside the damped
        // finite model, rather than silently clamping a public parameter.
        if !dt.isFinite || dt < 0 || !omega.isFinite || omega < 0
            || !zeta.isFinite || zeta < 0 {
            let nextRate = v + dt * (omega * omega * (target - x) - 2.0 * zeta * omega * v)
            return (x + dt * nextRate, nextRate)
        }
        if dt == 0 { return (x, v) }
        if omega == 0 { return (x + dt * v, v) }
        let t = omega * dt
        let y = x - target
        // Matrix-exponential series avoids subtracting almost equal equilibrium
        // terms at tiny dt. Its dimensionless matrix norm is <= 0.02 here;
        // twelve terms leave a remainder below 2e-32, beneath Double roundoff.
        if t * max(1.0, 2.0 * zeta) < 0.01 {
            var dx = 0.0, dv = 0.0
            var px = dt * v
            var pv = -t * (omega * y + 2.0 * zeta * v)
            dx += px; dv += pv
            for n in 2...12 {
                let nextX = dt * pv / Double(n)
                let nextV = -t * (omega * px + 2.0 * zeta * pv) / Double(n)
                px = nextX; pv = nextV
                dx += px; dv += pv
            }
            return (x + dx, v + dv)
        }
        // Scale before the exponential underflows: a tiny decay coefficient
        // can still produce a representable result when the state is large.
        func decayed(_ exponent: Double, _ coefficient: Double, _ value: Double) -> Double {
            if coefficient == 0 || value == 0 { return 0 }
            if exponent > -700 { return exp(exponent) * coefficient * value }
            let magnitude = exp(exponent + log(abs(coefficient)) + log(abs(value)))
            return (coefficient < 0) != (value < 0) ? -magnitude : magnitude
        }
        if zeta <= 1 {
            let b = ((1.0 - zeta) * (1.0 + zeta)).squareRoot()
            let phase = b * t
            let sinc = phase == 0 ? 1.0 : sin(phase) / phase
            let c = cos(phase)
            let aS = zeta * t * sinc
            let exponent = -zeta * t
            return (target + decayed(exponent, c + aS, y) + decayed(exponent, dt * sinc, v),
                    decayed(exponent, c - aS, v) - decayed(exponent, omega * (t * sinc), y))
        }
        // Decaying roots avoid exp(-zeta*t)*cosh(...). Rationalizing the
        // slow root prevents cancellation; expm1 resolves near-critical roots.
        let b = (zeta - 1.0).squareRoot() * (zeta + 1.0).squareRoot()
        let inverseSum = (1.0 / zeta) / (1.0 + b / zeta)
        let slow = -omega * inverseSum
        let slowExponent = -t * inverseSum
        let fastExponent = -t / inverseSum
        let gap = 2.0 * b * t
        let divided = gap == 0 ? 1.0 : -expm1(-gap) / gap
        let s = gap.isFinite ? dt * divided : (0.5 / b) / omega
        return (target + decayed(slowExponent, 1.0 - slow * s, y) + decayed(slowExponent, s, v),
                decayed(fastExponent, 1.0, v) + decayed(slowExponent, slow * s, v)
                    - decayed(slowExponent, omega * (omega * s), y))
    }

    func advanceLiquidSurfaces(dt: Double, env: GasEnvironment) {
        let gMag = env.gravity.length
        if gMag <= 0 || dt <= 0 { return }
        let down = env.gravity * (1.0 / gMag)
        let right = Vector2(x: -down.y, y: down.x)
        for region in regions where !region.isThroat {
            if region.liquidVolume <= 0 {
                region.surfaceTilt = 0; region.surfaceTiltRate = 0
                region.surfaceWave = 0; region.surfaceWaveRate = 0
                region.hasChamberVelocity = false
                continue
            }
            // 腔加速度：本腔顶点的平均速度对帧的差分
            var v = Vector2.zero
            for i in region.vertexIDs { v += workingVelocities[i] }
            v = v * (1.0 / Double(max(region.vertexIDs.count, 1)))
            var accel = Vector2.zero
            if region.hasChamberVelocity { accel = (v - region.lastChamberVelocity) * (1.0 / dt) }
            region.lastChamberVelocity = v
            region.hasChamberVelocity = true
            guard let s = liquidSurface(region: region, down: down) else { continue }
            // 液面宽度L与液深h
            let width = liquidSurfaceWidth(region: region, down: down, level: s.level)
            let lWidth = max(width, 1e-3)
            let depth = max(s.level - s.hMin, 1e-4)
            let kh = min(Double.pi * depth / lWidth, 20.0)
            let omega = ((Double.pi * gMag / lWidth) * tanh(kh)).squareRoot()
            let omega2 = ((2.0 * Double.pi * gMag / lWidth) * tanh(min(2.0 * kh, 20.0))).squareRoot()
            let zeta = SoftBalloon.liquidSloshDamping
            // 有效重力：g_eff = g - a
            let effDown = env.gravity - accel
            let along = effDown.dot(right)
            let vert = effDown.dot(down)
            let tiltEq = vert > 0 ? atan2(along, vert) : 0
            let tiltClamped = max(min(tiltEq, SoftBalloon.liquidSloshMaxTilt), -SoftBalloon.liquidSloshMaxTilt)
            (region.surfaceTilt, region.surfaceTiltRate) = Self.advanceLiquidOscillator(
                position: region.surfaceTilt, rate: region.surfaceTiltRate,
                target: tiltClamped, omega: omega, damping: zeta, dt: dt)
            let waveEq = (vert / gMag - 1.0) * lWidth / 8.0
            (region.surfaceWave, region.surfaceWaveRate) = Self.advanceLiquidOscillator(
                position: region.surfaceWave, rate: region.surfaceWaveRate,
                target: waveEq, omega: omega2, damping: zeta, dt: dt)
            let cap = 0.25 * depth
            region.surfaceWave = max(min(region.surfaceWave, cap), -cap)
        }
    }

    /// 液面处腔多边形的水平跨度（晃荡模型的容器宽度L）。
    func liquidSurfaceWidth(region: Region, down: Vector2, level: Double) -> Double {
        let right = Vector2(x: -down.y, y: down.x)
        var lo = Double.infinity, hi = -Double.infinity
        let ids = region.vertexIDs
        let n = ids.count
        for k in 0..<n {
            let a = workingPositions[ids[k]], b = workingPositions[ids[(k + 1) % n]]
            let ha = -a.dot(down), hb = -b.dot(down)
            if (ha - level) * (hb - level) > 0 { continue }
            let t = abs(hb - ha) < 1e-12 ? 0.5 : (level - ha) / (hb - ha)
            let p = a + (b - a) * t
            let x = p.dot(right)
            lo = min(lo, x); hi = max(hi, x)
        }
        if !lo.isFinite || hi <= lo { return 0 }
        return hi - lo
    }

    /// 液面晃荡的阻尼比（观感取值，见`advanceLiquidSurfaces`）。
    public static var liquidSloshDamping: Double = 0.15
    /// 液面倾角的上限，rad（默认40°）：拖拽反向那一瞬的加速度能到g的几倍，不夹的话液面会翻过去。
    public static var liquidSloshMaxTilt: Double = 40.0 * Double.pi / 180.0

    /// 广域模式横向吸引：屏外顶点受F = -k·m·(x - x_edge)，k使跨越半屏约`crossingTime`秒（算法设计5.4）。
    public func accumulateLateralAttraction(minX: Double, maxX: Double, crossingTime: Double = 2.0,
                                            displays: [DisplayRegion] = []) {
        let omega = Double.pi / (2.0 * max(crossingTime, 1e-3))
        let k = omega * omega
        let offsetToScreen = displays.count > 1
            ? DisplayRegion.lateralAttractionOffset(for: workingBoundingBox, displays: displays)
            : nil
        for i in 0..<vertexCount {
            let x = workingPositions[i].x
            let offset = offsetToScreen ?? (min(max(x, minX), maxX) - x)
            if offset != 0 {
                workingExternalForces[i].x += k * workingMasses[i] * offset
            }
        }
    }

    // MARK: - 接触

    /// 半平面接触，含库仑摩擦。
    public func projectWall(_ wall: HalfPlaneWall, dt: Double) {
        guard provenancePoseMutationAllowed() else { return }
        let n = wall.normal
        let t = Vector2(x: -n.y, y: n.x)
        for i in 0..<vertexCount {
            let d = workingPositions[i].dot(n) - wall.offset
            if d >= 0 { continue }
            recordHardContact(vertex: i, normal: n, offset: wall.offset)
            workingPositions[i] -= n * d
            let relT = (workingVelocities[i] - wall.velocity).dot(t)
            let slide = relT * dt
            let maxSlide = wall.friction * abs(d)
            let corr: Double
            if wall.friction.isInfinite || abs(slide) <= maxSlide {
                corr = -slide
            } else {
                corr = slide > 0 ? -maxSlide : maxSlide
            }
            workingPositions[i] += t * corr
        }
    }

    /// 通用接触投影（世界用于窗口与边界）：法向修正加库仑摩擦，并限制深穿透修正转化的速度：
    /// 只有抵消相对接近速度所需的那部分位移进入速度回算，其余按「搬运」处理（同步移动子步起点），
    /// 使突然出现或跳变的窗口不会把顶点弹到每秒数十米（无恢复系数的非弹性接触）。
    /// `fromWindow` 只影响 `windowPenetrationNow` 这一份分流记录（决策222），接触本身的解法与它无关。
    /// 默认 false，墙那个调用点不传，逐位不变。
    /// Late normal geometry transport, without another friction/velocity impulse.
    /// Record the same actual normal contact, then move position and history together.
    ///
    /// Window contact friction from the contact's own load (`windowContactFrictionFromLoad`,
    /// probe knob `wload=1`; OFF by default, see below). The transport above leaves every
    /// substep's internal push into a window (the area pass, 4-8 mm per held-squeeze
    /// substep) stored as 0.8-2.3 m/s into it; the next prediction carries the vertex
    /// back in and the early contact flattens it there (the Heart knot lying flat on a
    /// window), and that stored velocity is also what gives the early contact its
    /// penetration and so its friction budget (friction x depth). With the switch on, a
    /// window (obstacle velocity given) keeps no velocity into it, relative to its own
    /// velocity, and applies Coulomb friction bounded by this correction's own normal
    /// load (friction x depth, the position-level normal impulse of this contact) to
    /// the vertex's slide over the substep, on its POSITION (static friction holds the
    /// material; correcting only the history, or no friction, lets a held body crumple
    /// along the face: Heart held squeeze hold jump 11 -> 18-20 mm, release 14 -> 28 mm).
    /// Measured against it on (reqj, 7 families): the Heart knot leaves the window
    /// (knot length lying on it 15.5 -> 3.1 mm held, 15.0 -> 4.9 at neck softness 0),
    /// held-squeeze jumps halve (Heart 11.2 -> 6.2 mm, no frame > 10 mm; unheld Heart
    /// 25.6 -> 14.6 mm), floor feel identical, rescues 0. It is OFF because the squeezed
    /// neck then extrudes further and shape matching leaves 2-4 mm teeth at the
    /// neck/body junction (Heart held 23 -> 109 frames, Donut unheld 26 -> 110), and a
    /// moving window now pushes at its full speed, so a deep side press overlaps more
    /// (Donut gap 0.55: 35 -> 113 pt2).
    /// Re-measured on 57b261c3 (after the hand-orientation grip and the mouth fix; off -> on):
    /// the side press no longer blocks it (peak overlap Donut 0.55 0 -> 2 pt2, 0.6 3 -> 0,
    /// others 0 -> 0; no centroid jump > 10 pt either way), but it has nothing left to win in a
    /// held squeeze: the Heart knot already lies on no window face (0.0 mm in hsqz, hsqz0,
    /// hsqz100) and the hold jumps are 1.4-3.6 mm. It still adds junction teeth there (Heart
    /// hold frames with a > 150 deg turn 1 -> 120 at 3.5 mm, hsqz0 2 -> 85, hsqz100 3 -> 41;
    /// Round, Rabbit-Cookie, Donut 0 -> 5-12 at 1-2 mm), raises those hold jumps (Heart hsqz100
    /// 1.7 -> 4.8 mm, Round hsqz0 0.9 -> 4.0, Rabbit-Cookie 1.6 -> 4.4) and worsens a balloon
    /// pressed against a standing window (wrest press: Notes 3.0 -> 20.0 mm, Bunny 0.4 -> 6.5 mm
    /// with 22 knot folds). Its one gain, the unheld squeeze phase (Heart cycle 25.6 -> 6.1 mm,
    /// Treble 16.3 -> 4.1), is the unheld body rolling between the closing windows (up to 6 deg
    /// per frame), which it turns into a slower roll that carries on through the hold (Heart
    /// cycle hold frames > 5 mm 11 -> 45, Treble hold 7.7 -> 10.8 mm). Still off.
    public static var windowContactFrictionFromLoad = false
    /// With `windowContactFrictionFromLoad`: the velocity into the window that the late pass
    /// removes is measured against `min(window normal velocity, 0)` instead of the window's own
    /// normal velocity (probe knob `wloadabs=1`). The late pass then never gives a vertex the
    /// speed of a window advancing on it (the early contact already makes that contact
    /// inelastic each substep; the late one only re-projects after the internal passes), and
    /// still lets a vertex follow a window moving away. Static windows: identical. Measured
    /// (57b261c3): the same as `windowContactFrictionFromLoad` alone within noise (teeth Heart
    /// hold 120, side press 0-2 pt2), so the teeth come from the static-window part. Off.
    public static var windowContactLoadIgnoresWindowAdvance = false
    /// With `windowContactFrictionFromLoad`: only windows that move (non-zero velocity) get the
    /// load-based late contact; a static window keeps the transport (probe knob `wloadmov=1`).
    /// Measured (57b261c3): the teeth go (Heart hold 120 -> 4) and window rest is unchanged, but
    /// the moment the squeezing windows stop the contact model switches and the hold starts
    /// with a jump (Heart hsqz hold 3.6 -> 8.1 mm, Donut 1.5 -> 8.2, Heart unheld 14.9 -> 32.4).
    /// Off.
    public static var windowContactLoadMovingOnly = false
    func resolveContactPositionOnly(vertex i:Int,penetration d:Double,normal n:Vector2,
                                    fromWindow:Bool=false,hardContactOffset:Double?=nil,
                                    obstacleVelocity:Vector2?=nil,friction:Double=0,dt:Double=0) {
        guard provenancePoseMutationAllowed(),d<0 else {return}
        if let offset=hardContactOffset,!SoftBalloon.contactLambdaFalloff {
            recordHardContact(vertex:i,normal:n,offset:offset)
        }
        let depth = -d
        let shift=n*depth
        workingPositions[i] += shift;workingPreviousPositions[i] += shift
        if SoftBalloon.windowContactFrictionFromLoad, let w=obstacleVelocity, dt>0,
           !(SoftBalloon.windowContactLoadMovingOnly && w == .zero) {
            // No velocity into the obstacle remains (relative to its own velocity).
            let wn=SoftBalloon.windowContactLoadIgnoresWindowAdvance ? Swift.min(w.dot(n),0):w.dot(n)
            let approach=(workingPositions[i]-workingPreviousPositions[i]).dot(n)-wn*dt
            if approach<0 {workingPreviousPositions[i] += n*approach}
            if friction>0 {
                // Coulomb friction bounded by this correction's own normal load.
                let t=Vector2(x: -n.y, y: n.x)
                let slide=(workingPositions[i]-workingPreviousPositions[i]).dot(t)-w.dot(t)*dt
                let limit=friction*depth
                let corr=friction.isInfinite || abs(slide)<=limit ? -slide:(slide>0 ? -limit:limit)
                workingPositions[i] += t*corr
            }
        }
        penetrationNow[i]=max(penetrationNow[i],depth)
        if SoftBalloon.mouthSolidAreaFloor > 0 { noteMouthFloorContact(i, n, kind: fromWindow ? 2 : 1) }
        if fromWindow,windowPenetrationNow.count==vertexCount {
            windowPenetrationNow[i]=max(windowPenetrationNow[i],depth)
        }
    }
    /// Material order on a flat contact face. Per-vertex projection moves each
    /// penetrating vertex straight onto the face; when consecutive vertices were out
    /// of order along it (a sharp knot pushed in along diverging normals, a Z left by
    /// a material pass), the projected run doubles back along the plane (180 deg
    /// turns, the "knot pressed flat" fold). A membrane lying on a face with its gas
    /// on the far side runs along the face in one direction only (gas on the left of
    /// the outline's travel), so each run of consecutive vertices projected onto the
    /// same face keeps that order: the mass-weighted closest ordered placement along
    /// the face (pool-adjacent-violators), tangential only, moved as transport like
    /// the late normal correction. Runs already in order are untouched.
    /// Applied by the World to flat window faces in the early and late window passes
    /// (Heart knot fold on a window 120 -> 19 held-squeeze frames, Rabbit-Cookie neck
    /// on a window 128 -> 1). Screen walls are not included: there the same rule let
    /// friction-held floor vertices slide and changed the tuned floor drag (lag
    /// 19 -> 9 mm) and one side-press frame. The probe knob `ordc=0` turns it off.
    public static var contactOrderOnFlatFaces = true
    /// Vertices resting just off the face next to a run (between two of its contacts or
    /// continuing it at either end) belong to the run: the membrane there lies on the
    /// face and only happened to end a fraction of a millimetre outside it, so it was
    /// not projected. Left out, they keep the fold the rule exists to remove (Heart knot
    /// pressed on a window: vertices 0.3 and 0.4 mm off the face after the last contact
    /// doubled back 2 mm along it, a tooth in 103 held-squeeze frames at neck softness
    /// 0), or split a run in two halves ordered separately. "Just off" is the existing
    /// contact gap floor of two latex layers (`ContactSolver.selfContactGapFloor`,
    /// 0.54 mm). Only chains of such vertices connected to a contact of the same face,
    /// inside its flat span, are added; like the contacts they move along the face
    /// only. The probe knob `ordb=0` turns it off. One that had to be put back in order
    /// (gathered with its neighbours) is also laid on the face (knob `ordl=0` keeps its
    /// offset: Rabbit-Cookie then leaves a 0.3 mm needle at the knot in 87 of 135 frames).
    public static var contactOrderBridgesNearFace = true
    public static var contactOrderLaysBridgedOnFace = true
    func preserveFlatContactOrder(_ contacts: [(vertex: Int, normal: Vector2)], surface: RoundedRectSDF? = nil) {
        guard SoftBalloon.contactOrderOnFlatFaces, contacts.count > 1, provenancePoseMutationAllowed() else { return }
        var normalOf = [Int: Vector2](minimumCapacity: contacts.count)
        for c in contacts { normalOf[c.vertex] = c.normal }
        let gapFloor = ContactSolver.selfContactGapFloor
        // Face offset of each bridged vertex (absent for the contacts themselves).
        var bridgedFace: [Int: Double] = [:]
        if SoftBalloon.contactOrderBridgesNearFace, let surface, gapFloor > 0 {
            var bridged: [Int: (normal: Vector2, offset: Double)] = [:]
            for c in contacts {
                let n = c.normal
                guard let face = ContactSolver.LateWindowSupport(surface: surface, normal: n) else { continue }
                func onFace(_ v: Int) -> Bool {
                    guard normalOf[v] == nil else { return false }
                    let p = workingPositions[v]
                    let gap = p.dot(n) - face.offset
                    let along = n.x == 0 ? p.x : p.y
                    return gap >= 0 && gap <= gapFloor && along > face.tangentMin && along < face.tangentMax
                }
                // Both ways along the outline from this contact, through the vertices
                // resting just off the same face (a contact of another face ends it).
                for forward in [true, false] {
                    var v = forward ? nextVertex[c.vertex] : prevVertex[c.vertex], steps = 0
                    while steps < vertexCount, onFace(v) {
                        if bridged[v] == nil { bridged[v] = (n, face.offset) }
                        v = forward ? nextVertex[v] : prevVertex[v]; steps += 1
                    }
                }
            }
            for (id, f) in bridged where normalOf[id] == nil { normalOf[id] = f.normal; bridgedFace[id] = f.offset }
        }
        // Orientation of the outer loop; authored holes run the other way, so the gas
        // is on the same side of travel on every loop.
        var area = 0.0
        for i in 0..<vertexCount where loopOfVertex[i] == 0 {
            area += workingPositions[i].cross(workingPositions[nextVertex[i]])
        }
        guard area.isFinite, area != 0 else { return }
        let sigma: Double = area > 0 ? 1 : -1
        var visited = Set<Int>(minimumCapacity: contacts.count)
        for c in contacts where !visited.contains(c.vertex) {
            let n = c.normal
            var s = c.vertex, steps = 0
            while steps < vertexCount, let m = normalOf[prevVertex[s]], m == n, prevVertex[s] != c.vertex {
                s = prevVertex[s]; steps += 1
            }
            var run: [Int] = []
            var v = s
            repeat { run.append(v); visited.insert(v); v = nextVertex[v] }
                while normalOf[v] == n && v != s && run.count < vertexCount
            guard run.count > 1 else { continue }
            let t = Vector2(x: n.y, y: -n.x) * sigma
            // Ordered with a tiny gap so no edge collapses to an exact point.
            let gap = 1e-5
            var blocks: [(value: Double, weight: Double, count: Int)] = []
            for (k, id) in run.enumerated() {
                let y = workingPositions[id].dot(t) - Double(k) * gap
                var block = (value: y, weight: workingMasses[id], count: 1)
                while let last = blocks.last, last.value > block.value {
                    blocks.removeLast()
                    let w = last.weight + block.weight
                    block = (value: (last.value * last.weight + block.value * block.weight) / w, weight: w,
                             count: last.count + block.count)
                }
                blocks.append(block)
            }
            guard blocks.count < run.count else { continue }
            var k = 0
            for block in blocks {
                for _ in 0..<block.count {
                    let id = run[k]
                    let delta = block.value + Double(k) * gap - workingPositions[id].dot(t)
                    if delta != 0, delta.isFinite {
                        let shift = t * delta
                        workingPositions[id] += shift; workingPreviousPositions[id] += shift
                    }
                    // A resting vertex that had to be put back in order is laid on the face
                    // with its neighbours, not left standing 0.3 mm off it on a gathered spot
                    // (a needle: a 180 deg turn at the knot).
                    if block.count > 1, SoftBalloon.contactOrderLaysBridgedOnFace, let offset = bridgedFace[id] {
                        let lift = workingPositions[id].dot(n) - offset
                        if lift > 0 {
                            let shift = n * -lift
                            workingPositions[id] += shift; workingPreviousPositions[id] += shift
                        }
                    }
                    k += 1
                }
            }
        }
    }
    public func resolveContact(vertex i: Int, penetration d: Double, normal n: Vector2, bodyVelocity: Vector2,
                               friction: Double, dt: Double, fromWindow: Bool = false,
                               hardContactOffset: Double? = nil) {
        guard provenancePoseMutationAllowed() else { return }
        if d >= 0 { return }
        if let offset = hardContactOffset, !SoftBalloon.contactLambdaFalloff {
            recordHardContact(vertex: i, normal: n, offset: offset)
        }
        var d = d
        if SoftBalloon.contactLambdaFalloff { d *= SoftBalloon.contactFalloff(self, vertex: i) }
        if d >= 0 { return }
        workingPositions[i] -= n * d
        let approach = max(0.0, -(workingVelocities[i] - bodyVelocity).dot(n))
        let allowed = approach * dt
        // 只搬运**本子步新增**的那份穿透（决策172）。
        //
        // 原来搬的是`-d - allowed`，也就是「当前穿透里超出接近速度所需的全部」。
        // 这条规则的本意（见上面的文档注释）是「突然出现或跳变的窗口不要把顶点弹到每秒数十米」，
        // 可是**静置接触的驻留穿透每个子步都满足它**：一只球静静躺在地板上，
        // 每个子步都有一份固定的驻留穿透δ被搬走，速度回算于是读到一个 -δ/dt 的**直流假速度**。
        // 能量审计实测：一只球静置地板20秒，最大顶点速度0.1243 m/s**从第13秒到第20秒每一位都不变**，
        // 而顶点相对质心在10秒里只动了0.101 mm——那0.12 m/s有95%是假的。
        // 需求方2026-09-17「持续接触的过程中持续抖动、弹开，不收敛到相对静止」就是它。
        //
        // 改为只搬「这一子步比上一子步**多陷进去**的那一部分」：静置接触下增量为0，什么都不搬；
        // 窗口跳变时增量就是跳变量，原本要防的事照样防住。
        let depth = -d
        let newlyAdded = SoftBalloon.transportOnlyNewPenetration
            ? Swift.max(0, depth - lastPenetration[i]) : depth
        penetrationNow[i] = Swift.max(penetrationNow[i], depth)
        if SoftBalloon.mouthSolidAreaFloor > 0 { noteMouthFloorContact(i, n, kind: fromWindow ? 2 : 1) }
        if fromWindow, windowPenetrationNow.count == vertexCount {
            windowPenetrationNow[i] = Swift.max(windowPenetrationNow[i], depth)
        }
        let excess = newlyAdded - allowed
        if excess > 0 { workingPreviousPositions[i] += n * excess }
        let t = Vector2(x: -n.y, y: n.x)
        let relT = (workingVelocities[i] - bodyVelocity).dot(t)
        let slide = relT * dt
        let maxSlide = friction * abs(d)
        let corr: Double
        if friction.isInfinite || abs(slide) <= maxSlide {
            corr = -slide
        } else {
            corr = slide > 0 ? -maxSlide : maxSlide
        }
        workingPositions[i] += t * corr
    }

    /// 同步移动子步起点（把一段位移当作搬运而不是速度）。
    @inline(__always)
    public func shiftPrevious(vertex i: Int, by d: Vector2) {
        do { try provenanceCheckThread() } catch { return }
        workingPreviousPositions[i] += d
    }
    /// `shiftPrevious(vertex:by:)` on every vertex in order, with one thread check for the
    /// run: the per-vertex checks repeated the same check with the same outcome (a failed
    /// check records the same first failure however often it is repeated).
    public func shiftPreviousAll(by d: Vector2) {
        let n = vertexCount
        guard n > 0 else { return }
        do { try provenanceCheckThread() } catch { return }
        for i in 0..<n { workingPreviousPositions[i] += d }
    }

    /// 采样间扫掠修正：把顶点搬到新位置，并把子步起点同步搬动，使速度回算只保留`velocity`（不把瞬移当成速度）。
    public func teleport(vertex i: Int, to p: Vector2, velocity v: Vector2, dt: Double) {
        guard provenancePoseMutationAllowed() else { return }
        workingPositions[i] = p
        workingPreviousPositions[i] = p - v * dt
        // A swept window contact moves the vertex here (no penetration record).
        if gasLoadContactBits.count != vertexCount { gasLoadContactBits = [UInt8](repeating: 0, count: vertexCount) }
        gasLoadContactBits[i] |= Self.gasLoadSweepNow
    }

    /// 顶点位移（跨气球接触与附着约束的最小写接口）。
    @inline(__always)
    public func displace(vertex i: Int, by d: Vector2) {
        guard provenancePoseMutationAllowed() else { return }
        workingPositions[i] += d
        if d.x != 0 || d.y != 0 {
            if gasLoadContactBits.count != vertexCount { gasLoadContactBits = [UInt8](repeating: 0, count: vertexCount) }
            gasLoadContactBits[i] |= Self.gasLoadPeerNow
            if SoftBalloon.mouthSolidAreaFloor > 0 { noteMouthFloorContact(i, d * (1 / d.length), kind: 3) }
        }
    }

    // MARK: - 内部约束

    /// 腔面积零柔度硬约束，目标A_eq；喉道区只更新目标面积。
    /// Back off this substep's full pose only as far as needed to keep every
    /// authored boundary loop open with its authored orientation. This repairs
    /// the actual motion transition (including the outer loop), without
    /// reordering loops or asking the legacy terminal sweep/QP/history path to
    /// reconstruct a candidate.
    private func repairSelectedLoopWinding(dt: Double?) -> Bool {
        guard (dt == nil || (dt!.isFinite && dt! > 0)), selfCCDStartPositions.count == workingPositions.count,
              let installed = dryReferenceInstallation,
              installed.bodyIndex >= 0, installed.bodyIndex < regions.count,
              let domain = regions[installed.bodyIndex].boundaryDomain,
              let keyframes = localNeckKeyframes, domain.cycles.count > 1 else { return false }
        let start = selfCCDStartPositions
        func signedArea(_ points: [Vector2], _ ids: [Int]) -> Double {
            guard let first = ids.first, points.indices.contains(first), ids.count >= 3,
                  ids.allSatisfy({ points.indices.contains($0) }) else { return .nan }
            let origin = points[first]
            var area = 0.0
            for k in ids.indices {
                let a = points[ids[k]] - origin
                let b = points[ids[(k + 1) % ids.count]] - origin
                area += a.cross(b) * 0.5
            }
            return area
        }
        guard keyframes.deflated.count == workingPositions.count,
              domain.cycles.allSatisfy({ $0.count >= 3 && $0.allSatisfy({ workingPositions.indices.contains($0) }) }) else { return false }
        let thresholds = domain.cycles.enumerated().map { index, ids -> (Double, Double) in
            let authored = signedArea(keyframes.deflated, ids)
            let epoch = signedArea(start, ids)
            let floor = min(abs(authored) * 0.20, abs(epoch) * 0.98)
            // BoundaryDomain's contract is ordered: cycle zero is the outer
            // loop, every subsequent cycle is a hole. Keyframe vertex order
            // is a shape encoding detail and must not redefine topology.
            return (index == 0 ? 1.0 : -1.0, floor)
        }
        guard thresholds.allSatisfy({ $0.0.isFinite && $0.1.isFinite && $0.1 > 1e-14 }) else { return false }
        func isUsable(_ points: [Vector2]) -> Bool {
            for (index, ids) in domain.cycles.enumerated() {
                let area = signedArea(points, ids)
                let (sign, floor) = thresholds[index]
                if !area.isFinite || area * sign < floor { return false }
            }
            return true
        }
        guard isUsable(start), !isUsable(workingPositions) else { return false }
        var low = 0.0, high = 1.0
        for _ in 0..<28 {
            let alpha = (low + high) * 0.5
            let trial = zip(start, workingPositions).map { a, b in a + (b - a) * alpha }
            if isUsable(trial) { low = alpha } else { high = alpha }
        }
        guard low < 1 else { return false }
        for i in workingPositions.indices {
            let corrected = start[i] + (workingPositions[i] - start[i]) * low
            let shift = corrected - workingPositions[i]
            workingPositions[i] = corrected
            if let dt { workingVelocities[i] = (corrected - start[i]) * (1 / dt) }
            else { workingPreviousPositions[i] += shift }
        }
        return true
    }

    func projectGasArea(dt: Double, env: GasEnvironment, options: SolverOptions) {
        guard provenancePoseMutationAllowed() else { return }
        let repairedWinding = repairSelectedLoopWinding(dt: dt)
        if repairedWinding { updateRegionGeometry() }
        let canReusePreparedBodyTarget: Bool = {
            guard materialPassUsesPreparedSelectedTargets, !repairedWinding,
                  let bodyIdx = dryReferenceInstallation?.bodyIndex,
                  regions.indices.contains(bodyIdx),
                  let targetArea = regions[bodyIdx].targetArea, targetArea > 0,
                  selectedBodyGoalMoles == regions[bodyIdx].moles else { return false }
            return regions[bodyIdx].signedBoundaryArea(in: workingPositions) > 0
        }()
        if !canReusePreparedBodyTarget {
        do { try r141PrepareMaterialBodyTarget(env: env, options: options) }
        catch {
            let bodyIndex = dryReferenceInstallation?.bodyIndex ?? 0
            let cycles = regions.indices.contains(bodyIndex) ? (regions[bodyIndex].boundaryDomain?.cycles ?? []) : []
            func loopAreas(_ points: [Vector2]) -> [Double] {
                cycles.map { ids in
                    guard let first = ids.first, ids.allSatisfy({ points.indices.contains($0) }) else { return .nan }
                    let origin = points[first]
                    var area = 0.0
                    for k in ids.indices {
                        let a = points[ids[k]] - origin, b = points[ids[(k + 1) % ids.count]] - origin
                        area += a.cross(b) * 0.5
                    }
                    return area
                }
            }
            let authored = localNeckKeyframes.map { loopAreas($0.deflated) } ?? []
            let detail = "selected_dry_target_pose underlying=\(error) repaired=\(repairedWinding) liveAreas=\(loopAreas(workingPositions)) epochAreas=\(loopAreas(selfCCDStartPositions)) authoredAreas=\(authored)"
            abortSelectedGasReference(NSError(domain: detail, code: 1))
            return
        }
        }

        // 腔的充气程度（决策118）：喉道按压差定尺寸，而压差在膜的平台段几乎与气量无关——
        // bunny只充到8%时腔压仍有4540 Pa，喉道据此认定自己该是λ=4.52，可腔里的面积只够λ≈2.9。
        // 于是每个喉道都挂着一个永远满足不了的约束，两只耳朵在守恒的腔面积里来回抢，
        // 形成7帧周期的反相振荡（实测bunny充1次后静置3 s仍有0.52 m/s）。这里用腔的充气程度给喉道封顶。
        // 被外力挤压时气嘴不再跟着腔压长（第三十批第2条）：腔被窗口压扁时腔压升高，
        // 气嘴区作为喉道按压差定目标面积，于是「结口之后」也跟着鼓起来（实测 heart 从上压 0.95 档
        // 气嘴目标面积 +287%、s_key 顶到 1.0，也就是被推到极限关键形态）。
        // 现实里打结之后颈里的那点气是封死的，腔压再高也灌不进去。
        // 只在**腔真的被压到标准面积以下**时封顶，正常充气（腔面积 ≥ 标准）一路不受影响，决策73 的
        // 「颈身的额外膨胀主要发生在标准到极限之间」照旧。`nozzle == nil`（参考试验A到E）时不进这条。
        var squeezedBelowStandard = false
        if SoftBalloon.nozzleTargetSqueezeCapEnabled, nozzle != nil, isTied {
            var aNow = 0.0, aStd = 0.0
            for r in regions where !r.isThroat {
                aNow += r.signedBoundaryArea(in: workingPositions)
                aStd += r.standardArea
            }
            squeezedBelowStandard = aStd > 1e-12 && aNow < aStd
        }
        var chamberInflation = 1.0
        if options.throatFollowsChamberInflation {
            var aNow = 0.0, aDefl = 0.0, aStd = 0.0
            for r in regions where !r.isThroat {
                aNow += Swift.max(r.targetArea ?? r.area, selectedShapeMinimum(r))
                aDefl += r.deflatedArea
                aStd += r.standardArea
            }
            if aDefl > 1e-12 && aStd > aDefl {
                let lamNow = (aNow / aDefl).squareRoot()
                let lamStd = (aStd / aDefl).squareRoot()
                // 上限不截（决策155）：截到1.0之后过充时这个量恒为1，下面的封顶就恒等于anchor，
                // 喉道**永远超不过标准面积**——耳朵、脚这类被拉伸的附肢在极限充气时一点也长不大
                chamberInflation = lamStd > 1.0 ? Swift.max((lamNow - 1.0) / (lamStd - 1.0), 0.0) : 1.0
            }
        }
        for region in regions {
            let ids = region.vertexIDs
            let count = ids.count
            let a = region.signedBoundaryArea(in: workingPositions)
            region.area = a
            let p = regionPerimeter(region)
            region.perimeter = p
            if region.isThroat {
                // 压差死区（决策114）：喉道的λ(dp)在λ≈1.5到3.5之间近乎平坦，dλ/dp极大——实测腔压1.8%的
                // 纹波被放大成目标λ 56%的摆动（增益约30倍）。读瞬时压差必然与「目标变→喉道动→腔压变」
                // 构成极限环（rabbit-cookie耳朵一收一放，静置3 s后仍有1.1 m/s）。压差相对上次求解时
                // 变化不超过死区就沿用旧目标，纹波直接被挡在环外；真实的压差变化照样穿过死区。
                var solvePressure:Double
                var target:Double
                solvePressure = region.imposedPressure
                if options.throatPressureDeadband > 0, let ref = region.targetPressureReference,
                   abs(solvePressure - ref) <= options.throatPressureDeadband * Swift.max(abs(ref), 1.0) {
                    solvePressure = ref
                } else {
                    region.targetPressureReference = solvePressure
                }
                if selectedTerminalReference != nil, let nz = nozzle, regions[nz.regionIndex] === region {
                    do { target = try selectedTerminalArea(pressure: solvePressure, options: options) }
                    catch { abortSelectedGasReference(error); return }
                } else { target = region.area(atPressure: solvePressure, law: law, tensionScale: options.tensionScale) }
                // 按腔的充气程度给喉道目标封顶（决策118）：腔瘪着时喉道也该瘪着
                // 只管「被拉伸的附肢」（耳、脚、腔间细颈，锚λ在4上下），气嘴的锚λ只有1.15、走的是低分支，
                // 一起封顶会把它压得更小、反而更不稳（heart的抖动就在气嘴，实测封顶后0.193升到0.447）。
                if options.throatFollowsChamberInflation, region.deflatedArea > 1e-12,
                   let anchor = region.branchLambda, anchor > 2.0 {
                    // 只在腔明显瘪着时才封顶（充气程度0.6起逐步放开），免得影响高气量下的正常形态。
                    // 这里的比例**不再截到1**（决策155）：截了之后「放开」是假的——充气程度到0.6以上
                    // cap就恒等于anchor，也就是恒等于标准面积，过充时喉道被死死按在标准尺寸上。
                    let cap = 1.0 + (anchor - 1.0) * (chamberInflation / 0.6)
                    target = Swift.min(target, region.deflatedArea * cap * cap)
                }
                // 一阶低通（决策114）：喉道的λ(dp)在λ≈1.5到3.5之间近乎平坦，读瞬时压差时dλ/dp极大，
                // 腔压1.2%的纹波会被放大成目标面积80%的摆动；与下面的速率限幅一起就成了bang-bang反馈，
                // 形成5到6帧周期的极限环（耳朵一收一放：rabbit-cookie静置3 s后仍有1.1 m/s，本机实测）。
                // 低通只压高频纹波，持续的压差变化（充放气、挤压）照样跟得上。
                if options.throatTargetSmoothing > 0, dt > 0, let previous = region.targetArea, previous > 0 {
                    let k = 1.0 - Foundation.exp(-dt / options.throatTargetSmoothing)
                    target = previous + (target - previous) * k
                }
                if squeezedBelowStandard, let nz = nozzle, nz.regionIndex >= 0, nz.regionIndex < regions.count,
                   regions[nz.regionIndex] === region {
                    target = Swift.min(target, region.standardArea)
                }
                if region.targetGrowthLimitPerSubstep.isFinite, let previous = region.targetArea, previous > 0 {
                    let limit = region.targetGrowthLimitPerSubstep
                    target = min(max(target, previous / limit), previous * limit)
                }
                region.targetArea = target
                if selectedTerminalReference != nil, let nz = nozzle, regions[nz.regionIndex] === region {
                    do { try storeSelectedTerminalGoal(target) }
                    catch { abortSelectedGasReference(error); return }
                    // Selected pressure geometry already owns terminal target lengths.
                    // Thickness remains in material stiffness; legacy tip targets do not.
                    region.tipLambdaScale.removeAll(keepingCapacity: true)
                    continue
                }
                if !region.edgeThicknessFactors.isEmpty {
                    // 加厚边：按dp/f反推（不限幅），再以cap/√f限幅。T(λ)·k0/λ在λ≈1.5到3.5之间几乎平坦（峰谷差约5%），
                    // 极限气压下整个气嘴都在高分支，若各边共用同一上限则极限时没有锥度；上限随厚度开方递减保证结口端始终比颈根细。
                    let base = region.lambda(atPressure: solvePressure, law: law, tensionScale: options.tensionScale)
                    region.tipLambdaScale.removeAll(keepingCapacity: true)
                    for (e, f) in region.edgeThicknessFactors where f > 0 && f != 1 {
                        let raw = region.lambda(atPressure: region.imposedPressure / f, law: law, tensionScale: options.tensionScale, applyCap: false)
                        let capE = region.lambdaCap.isFinite ? max(region.lambdaCap / f.squareRoot(), 1.0) : .infinity
                        let lamF = min(raw, capE)
                        region.tipLambdaScale[e] = base > 1.0 ? lamF / base : 1.0
                    }
                }
                continue
            }
            let aTarget: Double
            if region.hasSelectedDryGasReference {
                guard let prepared = r141MaterialScalarDemand(region) else { abortSelectedGasReference(SelectedDryReferenceFailure.missingGeometry); return }
                aTarget = prepared.area
            } else { aTarget = region.equilibriumArea(perimeterNow: p, areaNow: max(a, 1e-9), env: env, law: law, tensionScale: options.tensionScale) }
            region.targetArea = aTarget
            if !options.areaConstraintEnabled { continue }
            if numericalConstraintResponseEnabled {
                // The same inventory-derived target already selects the authored
                // shape used by flexible matching, membrane and edge response.
                // A second local area-gradient displacement folds thin soft arcs.
                // Keep actual area/stock/target; allow dynamic area lag and contact.
                if regionBendingStageEnabled {
                    referencePredictionAccounting["areaResponse"]=[
                        "actualArea":a,"equilibriumTarget":aTarget,"error":a-aTarget,
                        "positionResponse":"shared-authored-shape; no local area-gradient projection"]
                }
                continue
            }
            let c = a - aTarget
            if c > 0 && aTarget <= selectedShapeMinimum(region) * (1.0 + 1e-5) { continue }
            // A holed region lists its bridge vertex twice; each occurrence got the vertex's whole
            // boundary gradient, so the push was applied twice there (`gasAreaBridgeVertexOnce`).
            let gIDs: [Int]
            if Self.gasAreaBridgeVertexOnce, let cycles = region.boundaryDomain?.cycles, cycles.count > 1 {
                var seen = Set<Int>()
                gIDs = ids.filter { seen.insert($0).inserted }
            } else { gIDs = ids }
            let gCount = gIDs.count
            let boundaryGradient = region.boundaryAreaGradient(in: workingPositions)
            var grads = [Vector2](repeating: .zero, count: gCount)
            var wsum = 0.0
            for idx in 0..<gCount {
                let g = boundaryGradient[gIDs[idx]]
                grads[idx] = g
                wsum += g.lengthSquared / workingMasses[gIDs[idx]]
            }
            // A holed region's gas area belongs to its outer loop. The hole keeps its
            // material place: pushing the hole loop by the ring's area error is what
            // collapsed and inverted the hole under a window (DONUT-FOLD-DELIVERY F1).
            if let cycles = region.boundaryDomain?.cycles, cycles.count > 1 {
                let outer = Set(cycles[0])
                wsum = 0
                for idx in 0..<gCount {
                    if !outer.contains(gIDs[idx]) { grads[idx] = .zero }
                    wsum += grads[idx].lengthSquared / workingMasses[gIDs[idx]]
                }
            }
            var mouthIDs: [Int] = [], mouthGrads: [Vector2] = []
            if let mouth = mouthOutlineAreaGradient(chamber: region) {
                for (vid, g) in mouth {
                    if let idx = gIDs.firstIndex(of: vid) { grads[idx] += g } else { mouthIDs.append(vid); mouthGrads.append(g) }
                }
                wsum = 0
                for idx in 0..<gCount { wsum += grads[idx].lengthSquared / workingMasses[gIDs[idx]] }
                for k in mouthIDs.indices { wsum += mouthGrads[k].lengthSquared / workingMasses[mouthIDs[k]] }
            }
            if wsum < 1e-18 { continue }
            if SoftBalloon.gasAreaResponseUniform && !referenceNetVelocityBlendEnabled {
                projectGasAreaUniform(ids: gIDs, grads: grads, mouthIDs: mouthIDs, mouthGrads: mouthGrads,
                                      error: c, maxCorrection: options.maxAreaCorrection)
                continue
            }
            let response=referenceNetVelocityBlendEnabled ? referenceConstraintResponse(dt:dt):1.0
            var dl = -c / wsum * response
            if regionBendingStageEnabled,referenceNetVelocityBlendEnabled {
                referencePredictionAccounting["areaResponse"]=["timeSeconds":referenceConstraintResponseSeconds,
                    "fraction":response,"actualArea":a,"equilibriumTarget":aTarget,"error":c]
            }
            if options.maxAreaCorrection.isFinite {
                var maxDisp = 0.0
                for idx in 0..<gCount { maxDisp = max(maxDisp, grads[idx].length * abs(dl) / workingMasses[gIDs[idx]]) }
                for k in mouthIDs.indices { maxDisp = max(maxDisp, mouthGrads[k].length * abs(dl) / workingMasses[mouthIDs[k]]) }
                if maxDisp > options.maxAreaCorrection { dl *= options.maxAreaCorrection / maxDisp }
            }
            for idx in 0..<gCount {
                let vid = gIDs[idx]
                workingPositions[vid] += grads[idx] * (dl / workingMasses[vid])
            }
            for k in mouthIDs.indices {
                let vid = mouthIDs[k]
                workingPositions[vid] += mouthGrads[k] * (dl / workingMasses[vid])
            }
        }
        if SoftBalloon.mouthSolidAreaFloor > 0, SoftBalloon.mouthSolidAreaFloorStages & 1 != 0 { keepMouthSolidArea() }
    }

    /// The chamber area pass as the gas pressure acts: the same normal correction per unit of
    /// membrane length everywhere on the chamber outline (the area gradient itself), not divided
    /// by each vertex's lumped mass.
    ///
    /// The mass-weighted projection (dl * g_i / m_i) is a pressure-like response only while every
    /// vertex weighs about the same. With the gas mass carried where the gas is, the walls of the
    /// thin neck carry 20-40 times less than a body vertex, and the hard area pass put nearly the
    /// whole chamber deficit into them: stage dumps of a held Heart squeeze moved neck vertices
    /// ~100 mm outward per substep, the membrane pass pulled them ~90 mm back before the next one,
    /// and the neck left every substep at ~7 m/s (held-squeeze jumps 4.7/11.2 -> 28.5/68.5 mm).
    /// The lumped vertex masses stand for the gas's inertia in the body's motion; the gas that
    /// fills an area deficit comes from the whole chamber, through the narrow neck, not from the
    /// few milligrams behind a neck wall. The correction keeps the body's momentum and angular
    /// momentum: its mass-weighted translation and rotation are removed (the pressure has no net
    /// force or torque on the body), which leaves the area change unchanged to first order.
    /// With equal vertex masses this is the mass-weighted projection. On by default together
    /// with `gasAreaSmoothHalfWidth` (alone it worsened the mean seam jag; smoothed it does not).
    public static var gasAreaResponseUniform = true
    /// With the uniform area response: the correction field is the area gradient averaged over
    /// the outline neighbours within this many vertices (a smoothed, Sobolev-type gradient),
    /// scaled to remove the same area error. The plain gradient moves a concave corner less
    /// than its two neighbours, whose normals converge on it, so each push deepens the corner
    /// (the swallowtail of an outward offset); averaged, the corner moves with its neighbours.
    /// 0 is the plain gradient. 4 by default: first-puff corners from 64-113 deg to 32-49 deg;
    /// 8 is better still there but worsens the deep heart side-press seam (mean 2.3 -> 4.6 mm).
    public static var gasAreaSmoothHalfWidth = 4
    /// Option (off by default, probe knob `asarc=1`): the averaging window spans
    /// `gasAreaSmoothHalfWidth` mean edge lengths of outline on each side instead of that many
    /// vertices. Counted by vertices, a run of gathered vertices (a crushed neck wall on a
    /// window: Heart v12-v24, Rabbit-Cookie v210-v218, edges 0.01 mm) has no area gradient of
    /// its own and dilutes every window that reaches it, so the gas pressure cannot round the
    /// sharp tip where the neck meets the face.
    public static var gasAreaSmoothByArcLength = false
    /// Default on since 2026-12-05 (user decision; probe knob `areabridge=0` turns it off): a holed chamber's vertex list names
    /// its bridge vertex twice (outer loop -> hole and back), and each occurrence received that
    /// vertex's whole boundary gradient, so the area pass moved it twice (the smoothed field also
    /// counted it twice): about 2.2x its neighbours' push. Over a fast deflation the Donut's
    /// bridge vertex v100 (outer ring, opposite the knot) fell behind its neighbours into a
    /// 6 px needle. With the option every vertex takes its push once.
    public static var gasAreaBridgeVertexOnce = true
    private func projectGasAreaUniform(ids: [Int], grads gradsIn: [Vector2], mouthIDs: [Int], mouthGrads mouthGradsIn: [Vector2],
                                       error c: Double, maxCorrection: Double) {
        var grads = gradsIn, mouthGrads = mouthGradsIn
        var g2 = 0.0
        let h = Self.gasAreaSmoothHalfWidth
        if h > 0 {
            var field = [Vector2](repeating: .zero, count: vertexCount)
            var member = [Bool](repeating: false, count: vertexCount)
            for k in ids.indices { field[ids[k]] += gradsIn[k]; member[ids[k]] = true }
            for k in mouthIDs.indices { field[mouthIDs[k]] += mouthGradsIn[k]; member[mouthIDs[k]] = true }
            func smoothed(_ v: Int) -> Vector2 {
                var sum = field[v], n = 1.0, a = v, b = v
                for _ in 0..<h {
                    a = prevVertex[a]; b = nextVertex[b]
                    if member[a] { sum += field[a]; n += 1 }
                    if member[b] { sum += field[b]; n += 1 }
                }
                return sum * (1.0 / n)
            }
            // Arc-length window (`gasAreaSmoothByArcLength`): each side covers h mean edge lengths
            // of the current outline, the last vertex weighted by the part of its edge inside, and
            // the sum is divided by the covered length in mean edges. With even edges this is the
            // window above; gathered vertices (zero-length edges) neither stretch nor dilute it.
            var meanEdge = 0.0
            if Self.gasAreaSmoothByArcLength {
                var total = 0.0, count = 0
                for v in 0..<vertexCount where member[v] && member[nextVertex[v]] {
                    total += (workingPositions[nextVertex[v]] - workingPositions[v]).length; count += 1
                }
                meanEdge = count > 0 ? total / Double(count) : 0
            }
            let reach = Double(h) * meanEdge
            func smoothedByArc(_ v: Int) -> Vector2 {
                var sum = field[v], covered = 0.0
                for forward in [false, true] {
                    var at = v, arc = 0.0
                    for _ in 0..<vertexCount {
                        let next = forward ? nextVertex[at] : prevVertex[at]
                        guard next != v else { break }
                        let e = (workingPositions[next] - workingPositions[at]).length
                        let w = e > 1e-12 ? Swift.min(1, (reach - arc) / e) : 1
                        if w <= 0 { break }
                        if member[next] { sum += field[next] * w }
                        arc += Swift.min(e, reach - arc); at = next
                        if arc >= reach { break }
                    }
                    covered += arc
                }
                return sum * (1.0 / (1 + covered / meanEdge))
            }
            let smooth: (Int) -> Vector2 = meanEdge > 1e-12 ? smoothedByArc : smoothed
            // The area change per unit step is the plain gradient dotted with the smoothed field.
            for k in ids.indices { grads[k] = smooth(ids[k]); g2 += gradsIn[k].dot(grads[k]) }
            for k in mouthIDs.indices { mouthGrads[k] = smooth(mouthIDs[k]); g2 += mouthGradsIn[k].dot(mouthGrads[k]) }
        } else {
            for g in grads { g2 += g.lengthSquared }
            for g in mouthGrads { g2 += g.lengthSquared }
        }
        guard g2 > 1e-18 else { return }
        var dl = -c / g2
        if maxCorrection.isFinite {
            var maxG = 0.0
            for g in grads { maxG = Swift.max(maxG, g.length) }
            for g in mouthGrads { maxG = Swift.max(maxG, g.length) }
            if maxG * abs(dl) > maxCorrection { dl *= maxCorrection / (maxG * abs(dl)) }
        }
        var mass = 0.0, com = Vector2.zero
        for i in 0..<vertexCount { mass += workingMasses[i]; com += workingPositions[i] * workingMasses[i] }
        guard mass > 0 else { return }
        com *= 1.0 / mass
        var p = Vector2.zero, l = 0.0
        func note(_ vid: Int, _ d: Vector2) {
            let m = workingMasses[vid]
            p += d * m
            l += m * (workingPositions[vid] - com).cross(d)
        }
        for k in ids.indices { note(ids[k], grads[k] * dl) }
        for k in mouthIDs.indices { note(mouthIDs[k], mouthGrads[k] * dl) }
        var inertia = 0.0
        for i in 0..<vertexCount { inertia += workingMasses[i] * (workingPositions[i] - com).lengthSquared }
        let v = p * (1.0 / mass), omega = inertia > 1e-18 ? l / inertia : 0.0
        for k in ids.indices { workingPositions[ids[k]] += grads[k] * dl }
        for k in mouthIDs.indices { workingPositions[mouthIDs[k]] += mouthGrads[k] * dl }
        for i in 0..<vertexCount {
            let r = workingPositions[i] - com
            workingPositions[i] -= v + Vector2(x: -omega * r.y, y: omega * r.x)
        }
    }

    /// The chamber's gas boundary at the mouth is the material outline, not the root chord.
    ///
    /// A chamber polygon closes across the mouth with the root chord (rootA-rootB), an
    /// interface rather than membrane, and the knot and lips are not in it. Its area
    /// gradient put the pressure on that chord onto the two roots alone, so under a
    /// squeeze (large area deficit) the area pass moved the roots 10-19 mm per substep
    /// along the neck axis while the knot and lips stayed: the chord passed them and the
    /// six-point mouth was inside out after every substep (stage dumps, all families).
    /// The endpoint rescue then put the old mouth back by up to 60 mm, as a position-only
    /// snap. With the chord replaced by the mouth's material path (rootA, knot, lips,
    /// rootB) the chamber gradient is that of the outline polygon: the chord terms cancel
    /// against the mouth polygon's gradient, so this adds the mouth polygon's area
    /// gradient. It is the exact gradient of a closed polygon's area: no net force and no
    /// torque, and an area deficit opens the mouth instead of folding it. The constraint
    /// value (chamber area minus target) is unchanged. (Rejected: carrying the knot and
    /// lips rigidly with the roots also stopped the inversion, but it gave the mouth the
    /// roots' push with no reaction, a net force that moved a held Heart 0.36 m.)
    public static var chamberAreaFollowsMouthOutline = true
    func mouthOutlineAreaGradient(chamber region: Region) -> [(Int, Vector2)]? {
        guard SoftBalloon.chamberAreaFollowsMouthOutline, let nz = nozzle, regions.indices.contains(nz.regionIndex) else { return nil }
        let mouth = regions[nz.regionIndex].vertexIDs, ids = region.vertexIDs
        // The chamber's boundary runs rootA -> rootB across the mouth (in its own
        // cycle when it has holes), and the knot and lips are not chamber vertices.
        let cycle = region.boundaryDomain?.cycles.first(where: { $0.contains(nz.rootA) }) ?? ids
        guard mouth.count >= 3, mouth.first == nz.rootA, mouth.last == nz.rootB,
              mouth.allSatisfy({ $0 >= 0 && $0 < vertexCount }),
              let k = cycle.firstIndex(of: nz.rootA), cycle[(k + 1) % cycle.count] == nz.rootB,
              !mouth.dropFirst().dropLast().contains(where: { ids.contains($0) }) else { return nil }
        var out: [(Int, Vector2)] = []
        out.reserveCapacity(mouth.count)
        for j in mouth.indices {
            let next = workingPositions[mouth[(j + 1) % mouth.count]], prev = workingPositions[mouth[(j + mouth.count - 1) % mouth.count]]
            out.append((mouth[j], Vector2(x: 0.5 * (next.y - prev.y), y: 0.5 * (prev.x - next.x))))
        }
        return out
    }

    /// 逐边：拉伸均匀化到平衡拉伸比λ_eq + 极限硬上限。
    /// 隐式膜解（决策80）接管边长之后，这里只保留λ_max硬上限：两者对同一条边给出不同目标（均匀化的目标跟着当前周长走，
    /// 隐式解的目标是目标形状按面积缩放后的长度），两个都是硬约束时会互相拉锯并逐子步放大（本机实测几子步内边λ到50）。
    func projectEdges(dt: Double, options: SolverOptions) {
        if numericalConstraintResponseEnabled {projectReferenceCompliantEdges(dt:dt,options:options);return}
        projectEdgeSweep(dt: dt, options: options, mask: nil)
        // 候选乙：颈根／气嘴区的边约束额外扫几遍（默认0，产品路径不变）。
        // 单遍高斯-赛德尔在一整串超限的轮廓上只会把违约挪给邻边（见`NeckStretchClamp`的注释），
        // 这里让同一条约束在颈根那一段多扫几遍，看它自己能不能收敛。
        if SoftBalloon.neckEdgeExtraSweeps > 0, nozzle != nil {
            let mask = neckClampMask()
            for _ in 0..<SoftBalloon.neckEdgeExtraSweeps {
                projectEdgeSweep(dt: dt, options: options, mask: mask)
            }
        }
    }

    /// One Jacobi pass of tension-only finite springs to the same authored
    /// regional frame used by bending/shape matching. No compression expansion,
    /// duplicate perimeter equalization, zero-compliance row or edge search.
    /// Configuration admission, before either material path changes the pose.
    /// Saturated shape response is a literal hard fit, not a finite spring.
    private func usesUnifiedMaterialResponse(options: SolverOptions, presetEmpty: Bool) -> Bool {
        guard numericalConstraintResponseEnabled,
              (runtimeBackend == .ownedProduction || referenceNetVelocityBlendEnabled),
              !presetEmpty, options.removeShapeMatchingSpin,
              options.shapeMatchingBeta.isFinite, options.shapeMatchingBeta>=0,
              options.shapeMatchingBeta<1 else {return false}
        if options.localNeckRigidMode {return false}
        let response=materialShapeResponse(beta:options.shapeMatchingBeta,usedSelectedGoal:hasSelectedDryGasReference)
        guard response.isFinite,response>=0,response<1 else {return false}
        for region in regions {
            var weight=region.shapeMatchingStiffnessScale
            if weight>1 {weight=1+(weight-1)*min(max(2-region.lambdaMean,0),1)}
            if !weight.isFinite || min(response*weight,1)>=1 {return false}
        }
        return true
    }

    /// One frozen-pose response replaces edge -> fitted shape -> banded modes.
    /// Inventory targets and all endpoint/contact certificates keep their owners.
    private func projectUnifiedMaterialResponse(dt: Double, env: GasEnvironment, options: SolverOptions) {
        guard provenancePoseMutationAllowed(),dt>0 else {return}
        // Full preparation supplies the same goal/owner/neck validity fields as
        // the old implicit tail. No demand-only flag is treated as a full tensor.
        prepareBending(options:options)
        guard provenanceFailureReason == nil else {return}
        let pose=workingPositions, invDt2=1/(dt*dt)
        let shape: PreparedMaterialShape?
        if options.shapeMatchingBeta>0 {shape=prepareMaterialShape(beta:options.shapeMatchingBeta,env:env,options:options)}
        else {shape=nil}
        guard provenanceFailureReason == nil else {return}
        do {
            var response=try FrozenMaterialResponse(masses:workingMasses,dt:dt)
            if let shape {
                for i in 0..<vertexCount where shape.goalCount[i]>0 {
                    let goal=shape.goalSum[i]*(1/Double(shape.goalCount[i]))
                    // The unified material pass moves toward one coherent authored
                    // contour. Legacy per-region shape acceleration (not physical
                    // thickness) made adjacent mouth vertices chase that same goal
                    // at different rates and fold an otherwise valid contour.
                    // Keep one bulk response here; edge/curvature material and
                    // legacy non-unified shapeMatching remain unchanged.
                    try response.addShape(vertex:i,residual:pose[i]-goal,
                        response:shape.response,inertia:workingMasses[i]*invDt2)
                }
            }
            let edgeResponse=referenceConstraintResponse(dt:dt)
            for i in 0..<vertexCount {
                let j=nextVertex[i],edge=pose[j]-pose[i],length=edge.length,rest=restEdgeLengths[i],owner=edgeOwner[i]
                guard length>1e-12,rest>1e-12,owner>=0 else {continue}
                let target=referenceShapeEdgeTargets.count==vertexCount && referenceShapeEdgeTargets[i]>0 ? referenceShapeEdgeTargets[i]:rest
                guard length>max(target,rest) else {continue}
                let material=referenceMaterialResponse(max(length/rest,target/rest)),region=regions[owner]
                var stiffness=2*material.slope*region.depth()/rest*options.tensionScale*region.thicknessScale
                stiffness *= region.edgeThicknessFactors[i] ?? 1
                if localNeckRestLengths[i] != nil {stiffness *= localNeckEffectiveGain(options:options)}
                guard stiffness>0,stiffness.isFinite else {continue}
                let inverseMass=1/workingMasses[i]+1/workingMasses[j]
                let alpha=max(1/stiffness,inverseMass*dt*dt*(1/edgeResponse-1))
                response.addEdge(i:i,j:j,normal:edge*(1/length),residual:length-max(target,rest),stiffness:1/alpha)
            }
            authoredMouthMaterialModeApplied=false
            if options.membraneBendingScale>0,options.tensionScale>0,options.shapeMatchingBeta>0,options.maxBendingCorrection>0 {
                let goal=numericalYieldedCurvatureGoal(bendingGoal)
                let baseline=SoftnessSolverOptions.applying(softness:50,to:SolverOptions()).shapeMatchingBeta
                let rate = -Foundation.log(max(1-min(options.shapeMatchingBeta,1),1e-12)) /
                    max(-Foundation.log(max(1-baseline,1e-12)),1e-12) * dt/(1.0/120.0)
                var mouthRun:[Int]=[],mouthOwner = -1
                let hasMouth=(runtimeBackend == .ownedProduction && hasSelectedDryGasReference) || referenceChamberMouthTargetEnabled
                if hasMouth,let nz=nozzle,regions.indices.contains(nz.regionIndex) {
                    let ids=regions[nz.regionIndex].vertexIDs
                    if ids.count>=3,ids.first==nz.rootA,ids.last==nz.rootB,
                       ids.dropLast().enumerated().allSatisfy({nextVertex[$0.element]==ids[$0.offset+1]}) {
                        mouthRun=ids;mouthOwner=nz.regionIndex
                    }
                }
                let mouthVertices=Set(mouthRun)
                for range in loopRanges where range.count>=4 {
                    let terminalRing = !mouthRun.isEmpty && mouthRun.allSatisfy({$0>=range.start && $0<range.start+range.count})
                    var localRows:[(i:Int,p:Int,q:Int,u:Double,v:Double,stiffness:Double)]=[]
                    for i in range.start..<(range.start+range.count) {
                        let p=prevVertex[i],q=nextVertex[i],ids=[p,i,q],owner=bendingGoalOwner[i]
                        let bodyMode=owner>=0 && !regions[owner].isThroat &&
                            ids.allSatisfy({bendingGoalOwner[$0]==owner}) && edgeOwner[p]==owner && edgeOwner[i]==owner
                        let mouthMode=mouthOwner>=0 && owner==mouthOwner && ids.allSatisfy({mouthVertices.contains($0)}) &&
                            edgeOwner[p]==mouthOwner && edgeOwner[i]==mouthOwner
                        var junction=false
                        if terminalRing,let nz=nozzle,regions.indices.contains(nz.chamberIndex),!regions[nz.chamberIndex].isThroat {
                            let body=nz.chamberIndex
                            junction=ids.allSatisfy({bendingGoalOwner[$0]==body || bendingGoalOwner[$0]==mouthOwner}) &&
                                ids.contains(where:{$0==nz.rootA || $0==nz.rootB}) &&
                                [edgeOwner[p],edgeOwner[i]].allSatisfy({$0==body || $0==mouthOwner}) &&
                                [edgeOwner[p],edgeOwner[i]].contains(body) && [edgeOwner[p],edgeOwner[i]].contains(mouthOwner)
                        }
                        let chord=goal[q]-goal[p],g2=chord.lengthSquared
                        guard bodyMode || mouthMode || junction,g2>1e-18 else {continue}
                        let a=goal[i]-goal[p],u=a.dot(chord)/g2,v=chord.cross(a)/g2
                        // Preserve the existing two-term material compliance.
                        let inverseMass=1/workingMasses[i]+((1-u)*(1-u)+v*v)/workingMasses[p]
                        let stiffness=rate*invDt2/inverseMass
                        guard stiffness>0 else {continue}
                        localRows.append((i,p,q,u,v,stiffness))
                        if mouthMode {authoredMouthMaterialModeApplied=true}
                    }
                    // The same vector-similarity family spans rest-arc scales:
                    // no scalar sagitta/tensile-chord hybrid at the mouth.
                    // Narrow-row admission remains the material/topology owner.
                    let n=range.count,start=range.start
                    var arc=[Double](repeating:0,count:n+1)
                    var admitted=[Bool](repeating:false,count:n)
                    for row in localRows {admitted[row.i-start]=true}
                    var missing=[Int](repeating:0,count:n+1)
                    var coherent=true
                    for k in 0..<n {
                        let i=start+k,rest=restEdgeLengths[i]
                        if nextVertex[i] != start+(k+1)%n || prevVertex[i] != start+(k+n-1)%n || !rest.isFinite || rest<=0 {coherent=false}
                        arc[k+1]=arc[k]+rest
                        missing[k+1]=missing[k]+(admitted[k] ? 0:1)
                    }
                    let length=arc[n]
                    coherent = coherent && length.isFinite && length>0
                    // Interpolate at exact rest-arc coordinates. A bracket is
                    // not the row identity: different radii can share brackets.
                    func upperBound(_ value:Double)->Int {
                        var lo=0,hi=n
                        while lo<hi {let mid=(lo+hi)/2;if arc[mid]<=value {lo=mid+1}else{hi=mid}}
                        return lo
                    }
                    func continuous(_ first:Int,_ last:Int)->Bool {
                        // Unwrapped support indices retain the actual rest-arc
                        // path, including two samples inside the same long edge.
                        if last-first+1>=n {return missing[n]==0}
                        let p=(first%n+n)%n,q=(last%n+n)%n
                        if p<=q {return missing[q+1]-missing[p]==0}
                        return missing[n]-missing[p]+missing[q+1]==0
                    }
                    for row in localRows {
                        // Keep local high-frequency restoration intact.
                        response.addCurvature(i:row.i,p:row.p,q:row.q,u:row.u,v:row.v,stiffness:row.stiffness,positions:pose)
                        var wide:[(terms:[FrozenMaterialResponse.VectorTerm],total:Double)]=[]
                        if coherent {
                            var radius=2*length/Double(n)
                            while radius>0 && radius<=length/4 {
                                var left=arc[row.i-start]-radius,right=arc[row.i-start]+radius
                                let leftTurn=left<0 ? -1:0,rightTurn=right>=length ? 1:0
                                if left<0 {left+=length}
                                if right>=length {right-=length}
                                let p=max(0,upperBound(left)-1),q=max(0,upperBound(right)-1)
                                let pn=(p+1)%n,qn=(q+1)%n
                                let fp=(left-arc[p])/restEdgeLengths[start+p]
                                let fq=(right-arc[q])/restEdgeLengths[start+q]
                                // Include only nonzero support at exact vertices;
                                // interpolation must not bridge an inadmissible chain.
                                let first=p+leftTurn*n+(fp==1 ? 1:0),last=q+rightTurn*n+(fq==0 ? 0:1)
                                if continuous(first,last) {
                                    let gp=goal[start+p]*(1-fp)+goal[start+pn]*fp
                                    let gq=goal[start+q]*(1-fq)+goal[start+qn]*fq
                                    let chord=gq-gp,g2=chord.lengthSquared
                                    if g2>1e-18 {
                                        let a=goal[row.i]-gp,u=a.dot(chord)/g2,v=chord.cross(a)/g2
                                        // Complex/scaled-rotation blocks. Merge repeated
                                        // vertices BEFORE residual, adjoint and row bound.
                                        var merged:[(vertex:Int,coefficient:Vector2)]=[(row.i,Vector2(x:1,y:0))]
                                        merged.reserveCapacity(5)
                                        func add(_ i:Int,_ real:Double,_ imaginary:Double,_ weight:Double) {
                                            if weight != 0 {
                                                let c=Vector2(x:real*weight,y:imaginary*weight)
                                                if let k=merged.firstIndex(where:{$0.vertex==i}) {merged[k].coefficient += c}
                                                else {merged.append((i,Vector2.zero+c))}
                                            }
                                        }
                                        add(start+p,u-1,v,1-fp);add(start+pn,u-1,v,fp)
                                        add(start+q,-u,-v,1-fq);add(start+qn,-u,-v,fq)
                                        merged.sort {$0.vertex<$1.vertex}
                                        let terms=merged.compactMap { entry -> FrozenMaterialResponse.VectorTerm? in
                                            let c=entry.coefficient
                                            return c.x==0 && c.y==0 ? nil:FrozenMaterialResponse.VectorTerm(vertex:entry.vertex,real:c.x,imaginary:c.y)
                                        }
                                        let total=terms.reduce(0.0){$0+hypot($1.real,$1.imaginary)}
                                        if total>0 {wide.append((terms,total))}
                                    }
                                }
                                radius *= 2
                            }
                        }
                        // Near is full strength; supplemental wide rows keep the
                        // prior center trace allocation, now with exact adjoint
                        // interpolation rather than snapped remote point loads.
                        let oldTotal=1+sqrt((row.u-1)*(row.u-1)+row.v*row.v)+sqrt(row.u*row.u+row.v*row.v)
                        let budget=row.stiffness*oldTotal*oldTotal
                        for span in wide {
                            let stiffness=budget/Double(wide.count+1)/(span.total*span.total)
                            response.addVectorRow(terms:span.terms,stiffness:stiffness,positions:pose)
                        }
                    }

                }
            }
            var areaGradient=Array(repeating:Vector2.zero,count:vertexCount)
            for i in 0..<vertexCount {
                let chord=pose[nextVertex[i]]-pose[prevVertex[i]]
                areaGradient[i]=Vector2(x:0.5*chord.y,y:-0.5*chord.x)
            }
            let components=try response.displacement(areaGradient:areaGradient,curvatureCap:options.maxBendingCorrection)
            var delta=components.total
            removeRigidComponent(&delta)
            var shift=Array(repeating:Vector2.zero,count:vertexCount)
            if referenceNetVelocityBlendEnabled || (runtimeBackend == .ownedProduction && hasSelectedDryGasReference) {
                shift=materialWallSupportCorrection(from:pose,delta:delta)
            }
            var candidate=pose,history=workingPreviousPositions
            // Preserve history transport on curvature only. Shape and finite
            // tension still enter the ordinary final velocity reconstruction.
            var curvature=components.curvature
            let transport=options.membraneTransport
            if transport>0 {removeRigidComponent(&curvature)}
            for i in 0..<vertexCount {
                candidate[i] += staticWallFeasibleDisplacement(vertex:i,from:pose[i],delta:delta[i]+shift[i])
                if transport>0 {
                    history[i] += staticWallFeasibleDisplacement(vertex:i,from:pose[i],delta:curvature[i])*transport
                }
                guard candidate[i].x.isFinite,candidate[i].y.isFinite,
                      history[i].x.isFinite,history[i].y.isFinite else {throw FrozenMaterialResponse.Failure.nonfiniteResponse}
            }
            workingPositions=candidate
            if transport>0 {workingPreviousPositions=history}
        } catch {abortSelectedGasReference(error)}
    }

    /// Existing coherent wall reaction, shared by the old fitted shape and the
    /// unified material field. Infeasible opposite-wall spans retain pointwise handling.
    /// Mass/inertia-minimum wall reaction in translation plus one angular DOF.
    /// The scalar solve is linearized; the returned transform uses exact rotation
    /// and re-solves the SAME wall translation bounds before material commit.
    private func materialWallSupportCorrection(from pose: [Vector2], delta: [Vector2]) -> [Vector2] {
        let zero=Array(repeating:Vector2.zero,count:vertexCount)
        guard !currentNumericalEndpointWallPlanes.isEmpty else {return zero}
        let candidate=zip(pose,delta).map{$0+$1}
        var mass=0.0,center=Vector2.zero
        for i in pose.indices {mass += workingMasses[i];center += candidate[i]*workingMasses[i]}
        guard mass.isFinite,mass>0 else {return zero}
        center *= 1/mass
        let radii=candidate.map{$0-center}
        var inertia=0.0
        for i in pose.indices {inertia += workingMasses[i]*radii[i].lengthSquared}
        struct Bound {let value:Double;let slope:Double}
        var lower=[[Bound](),[Bound]()],upper=lower
        for wall in currentNumericalEndpointWallPlanes {
            let n=wall.normal,axis:Int,scale:Double
            if n.y==0,n.x != 0 {axis=0;scale=n.x}
            else if n.x==0,n.y != 0 {axis=1;scale=n.y}
            else {continue}
            for i in pose.indices where pose[i].dot(n)-wall.offset >= -1e-12 {
                let turn=Vector2(x:-radii[i].y,y:radii[i].x)
                let bound=Bound(value:(wall.offset-candidate[i].dot(n))/scale,
                                slope:-turn.dot(n)/scale)
                if scale>0 {lower[axis].append(bound)} else {upper[axis].append(bound)}
            }
        }
        func limits(_ axis:Int,_ angle:Double)->(Double,Double,Double,Double) {
            var lo = -Double.infinity,hi=Double.infinity,ls=0.0,hs=0.0
            for b in lower[axis] {let v=b.value+b.slope*angle;if v>lo {lo=v;ls=b.slope}}
            for b in upper[axis] {let v=b.value+b.slope*angle;if v<hi {hi=v;hs=b.slope}}
            return (lo,hi,ls,hs)
        }
        func translation(_ angle:Double)->(Vector2,Double) {
            var t=Vector2.zero,derivative=inertia*angle
            for axis in 0..<2 {
                let (lo,hi,ls,hs)=limits(axis,angle)
                let v=max(lo,min(0,hi)),s=lo>0 ? ls:(hi<0 ? hs:0)
                if axis==0 {t.x=v} else {t.y=v}
                derivative += mass*v*s
            }
            return (t,derivative)
        }
        // Preserve the original pointwise feasible-displacement path when a
        // whole shape cannot fit rigidly. This is not a new refusal/shape gate.
        func originalShift()->[Vector2] {
            var t=Vector2.zero
            for axis in 0..<2 {
                let (lo,hi,_,_)=limits(axis,0)
                if lo<=hi {if axis==0 {t.x=max(lo,min(0,hi))} else {t.y=max(lo,min(0,hi))}}
            }
            return Array(repeating:t,count:vertexCount)
        }
        guard inertia.isFinite,inertia>0 else {return originalShift()}
        var feasibleLow = -Double.infinity,feasibleHigh=Double.infinity
        for axis in 0..<2 {for l in lower[axis] {for u in upper[axis] {
            let a=l.slope-u.slope,b=u.value-l.value
            if a>0 {feasibleHigh=min(feasibleHigh,b/a)}
            else if a<0 {feasibleLow=max(feasibleLow,b/a)}
            else if b<0 {return originalShift()}
        }}}
        guard feasibleLow<=feasibleHigh else {return originalShift()}
        let initial=max(feasibleLow,min(0,feasibleHigh))
        let initialTranslation=translation(initial).0
        let energy=mass*initialTranslation.lengthSquared+inertia*initial*initial
        guard energy.isFinite else {return originalShift()}
        if energy==0 {return zero}
        let radius=(energy/inertia).squareRoot()
        var lo=max(feasibleLow,-radius),hi=min(feasibleHigh,radius)
        var angle=initial
        if translation(lo).1>=0 {angle=lo}
        else if translation(hi).1<=0 {angle=hi}
        else {
            while true {
                let mid=lo+(hi-lo)*0.5
                if mid==lo || mid==hi {angle=mid;break}
                let derivative=translation(mid).1
                if derivative==0 {angle=mid;break}
                if derivative<0 {lo=mid} else {hi=mid}
            }
        }
        let cs=cos(angle),sn=sin(angle)
        let rotated=radii.map{center+Vector2(x:cs*$0.x-sn*$0.y,y:sn*$0.x+cs*$0.y)}
        var exactLow=Vector2(x:-Double.infinity,y:-Double.infinity)
        var exactHigh=Vector2(x:Double.infinity,y:Double.infinity)
        for wall in currentNumericalEndpointWallPlanes {
            let n=wall.normal
            guard (n.y==0 && n.x != 0) || (n.x==0 && n.y != 0) else {continue}
            for i in pose.indices where pose[i].dot(n)-wall.offset >= -1e-12 {
                if n.x != 0 {
                    let v=(wall.offset-rotated[i].dot(n))/n.x
                    if n.x>0 {exactLow.x=max(exactLow.x,v)} else {exactHigh.x=min(exactHigh.x,v)}
                } else {
                    let v=(wall.offset-rotated[i].dot(n))/n.y
                    if n.y>0 {exactLow.y=max(exactLow.y,v)} else {exactHigh.y=min(exactHigh.y,v)}
                }
            }
        }
        guard exactLow.x<=exactHigh.x,exactLow.y<=exactHigh.y else {return originalShift()}
        let t=Vector2(x:max(exactLow.x,min(0,exactHigh.x)),y:max(exactLow.y,min(0,exactHigh.y)))
        return pose.indices.map{rotated[$0]+t-candidate[$0]}
    }

    private func projectReferenceCompliantEdges(dt:Double,options:SolverOptions) {
        guard provenancePoseMutationAllowed(),dt>0 else {return}
        // This edge pass consumes authored lengths, not the old span tensor.
        // The internal-tail membrane prepares that tensor at its later pose.
        prepareBending(options:options, demandOnly:runtimeBackend == .ownedProduction && hasSelectedDryGasReference)
        guard provenanceFailureReason == nil else {return}
        let response=referenceConstraintResponse(dt:dt),dt2=dt*dt,q=workingPositions
        var delta=Array(repeating:Vector2.zero,count:vertexCount),hits=Array(repeating:0,count:vertexCount)
        var active=0,tail=0,maxLambda=0.0,maxMove=0.0
        for i in 0..<vertexCount {
            let j=nextVertex[i],edge=q[j]-q[i],length=edge.length,rest=restEdgeLengths[i],owner=edgeOwner[i]
            guard length>1e-12,rest>1e-12,owner>=0 else {continue}
            let target=referenceShapeEdgeTargets.count==vertexCount && referenceShapeEdgeTargets[i]>0 ? referenceShapeEdgeTargets[i]:rest
            let lambda=length/rest;maxLambda=max(maxLambda,lambda)
            if lambda>law.lambdaMax {tail += 1}
            guard length>max(target,rest) else {continue}
            let material=referenceMaterialResponse(max(lambda,target/rest)),region=regions[owner]
            var stiffness=2*material.slope*region.depth()/rest*options.tensionScale*region.thicknessScale
            stiffness *= region.edgeThicknessFactors[i] ?? 1
            if localNeckRestLengths[i] != nil {stiffness *= localNeckEffectiveGain(options:options)}
            guard stiffness>0,stiffness.isFinite else {continue}
            let wi=1/workingMasses[i],wj=1/workingMasses[j]
            let alpha=max(1/stiffness,(wi+wj)*dt2*(1/response-1))
            let dl = -(length-max(target,rest))/(wi+wj+alpha/dt2),normal=edge*(1/length)
            delta[i] -= normal*(wi*dl);delta[j] += normal*(wj*dl)
            hits[i] += 1;hits[j] += 1;active += 1
        }
        for i in 0..<vertexCount where hits[i]>0 {
            let d=staticWallFeasibleDisplacement(vertex:i,from:q[i],delta:delta[i]*(1/Double(hits[i])));workingPositions[i] += d;maxMove=max(maxMove,d.length)
        }
        if regionBendingStageEnabled {
            referencePredictionAccounting["edgeResponse"]=["timeSeconds":referenceConstraintResponseSeconds,
                "fraction":response,"active":active,"materialTailEdges":tail,"maxLambdaBefore":maxLambda,
                "maximumMovementM":maxMove,"target":"own regional authored frame; no bulk edge equalization"]
        }
    }

    private func projectEdgeSweep(dt: Double, options: SolverOptions, mask: [Bool]?) {
        guard provenancePoseMutationAllowed() else { return }
        // 隐式膜解只接管它真正约束的边（喉道区与气嘴不在其内）；其余边仍由均匀化负责，
        // 否则气嘴与颈根既没有均匀化也没有隐式解，成为整只气球唯一的自由处，形变全部跑过去（实测边残差26 mm）。
        let implicitOwnsEdges = options.membraneSolver == .implicit && options.membraneBendingScale > 0
            && bendingLineStretch.count == vertexCount
        let dt2 = dt * dt
        var localEdge = [Bool](repeating: false, count: vertexCount)
        for edge in localNeckRestLengths.keys where edge >= 0 && edge < vertexCount { localEdge[edge] = true }
        var slopeMemo: (lambda: Double, slope: Double)?
        for i in 0..<vertexCount {
            if let m = mask, !m[i] { continue }
            let j = nextVertex[i]
            let d = workingPositions[j] - workingPositions[i]
            let len = d.length
            if len < 1e-12 { continue }
            let l0 = restEdgeLengths[i]
            let owner = edgeOwner[i]
            var lamTarget = 1.0
            var depth = 0.05
            if owner >= 0 {
                let region = regions[owner]
                depth = region.depth()
                if region.perimeter0 > 0 {
                    if region.isThroat {
                        let aT = max(region.targetArea ?? region.deflatedArea, region.deflatedArea)
                        lamTarget = (aT / region.deflatedArea).squareRoot()
                        if let sc = region.tipLambdaScale[i] { lamTarget *= sc }
                    } else if region.volumeModel == .tube {
                        // 管状区（环形扇区）的边目标λ与面积目标同口径，都按未充气参考几何（决策67）：
                        // 用当前多边形估λ时，放空过程中扇区变形会让边目标与面积目标互相打架（donut放空时实测发散）。
                        let aT = max(region.targetArea ?? region.deflatedArea, region.deflatedArea)
                        lamTarget = (aT / region.deflatedArea).squareRoot()
                    } else if region.hasSelectedDryGasReference {
                        guard let target = r141MaterialScalarDemand(region) else { abortSelectedGasReference(SelectedDryReferenceFailure.missingGeometry); return }
                        lamTarget = target.bodyLambda
                    } else if runtimeBackend == .reference {
                        // Gas/area sets the material target; wrinkles must not
                        // feed extra perimeter back into a longer edge target.
                        let aT = max(region.targetArea ?? region.area, region.deflatedArea)
                        lamTarget = (aT / region.deflatedArea).squareRoot()
                    } else if let aT = region.targetArea, region.area > 0 {
                        lamTarget = region.perimeter * (aT / region.area).squareRoot() / region.perimeter0
                    } else {
                        lamTarget = region.perimeter / region.perimeter0
                    }
                }
            }
            // An edge without local neck material has no local target (nil, no side effect).
            let localTarget = localEdge[i] ? localNeckTargetLength(edge: i) : nil
            guard provenanceFailureReason == nil else { return }
            var terminalTarget: Double?
            if selectedTerminalReference != nil, let nz = nozzle, owner == nz.regionIndex {
                do {
                    guard let goal = try selectedGoal(owner), let length = goal.edgeLengths[i] else { throw SelectedDryReferenceFailure.missingGeometry }
                    terminalTarget = length
                } catch { abortSelectedGasReference(error); return }
            }
            let geometryTarget = localTarget ?? terminalTarget
            if let target = geometryTarget { lamTarget = target / l0 }
            if materialTailRowCandidateEnabled, len > law.lambdaMax * l0,
               len <= 2 * law.lambdaMax * l0, lamTarget <= 2 * law.lambdaMax,
               mask == nil, geometryTarget == nil, !implicitOwnsEdges,
               let installed = dryReferenceInstallation,
               owner == installed.bodyIndex,
               regions.indices.contains(owner),
               regions[owner].hasSelectedDryGasReference {
                do {
                    let wi = 1.0 / workingMasses[i]
                    let wj = 1.0 / workingMasses[j]
                    let profile = try refreshMaterialTailRowCandidateProfile(options: options,
                        installed: installed)
                    let expectedOwnerRevision = "\(provenanceIncarnation)"
                    guard materialTailRowCandidateRevision != nil,
                          materialTailRowCandidateBodyIndex == installed.bodyIndex,
                          profile.ownerRevision == expectedOwnerRevision else {
                        throw SelectedDryReferenceFailure.missingGeometry
                    }
                    let edgeFactor = regions[owner].edgeThicknessFactors[i] ?? 1
                    let tolerance = max(l0 * 1e-12, max(len.ulp, l0.ulp) * 8)
                    let row = try MaterialTailImplicitRowCandidate.solve(profile: profile,
                        predictorLength: len, targetLambda: lamTarget, rest: l0,
                        depth: depth, dt: dt, inverseMassSum: wi + wj,
                        edgeThicknessFactor: edgeFactor, lengthTolerance: tolerance)
                    let g = d * (1.0 / len)
                    workingPositions[i] -= g * (wi * row.deltaLambda)
                    workingPositions[j] += g * (wj * row.deltaLambda)
                    continue
                } catch {
                    abortSelectedGasReference(error)
                    return
                }
            }
            let wi = 1.0 / workingMasses[i]
            let wj = 1.0 / workingMasses[j]
            let cap = law.lambdaMax * l0 * 0.999
            if implicitOwnsEdges && len <= cap
                && min(bendingLineStretch[i], bendingLineStretch[j]) > 0 { continue }
            let c: Double
            let alpha: Double
            if len > cap {
                c = len - cap
                alpha = 0.0
            } else {
                // A reference may be slack at N. Never turn N/L0 < 1 into
                // an artificial expansion to L0. Constitutive slack is separate.
                // A thin slack reference membrane does not resist axial
                // compression by pushing a short edge back out to L0.
                if runtimeBackend == .reference, geometryTarget == nil, len < l0 { continue }
                let lamBase = geometryTarget == nil ? max(lamTarget, 1.0) : lamTarget
                let restTarget = geometryTarget ?? (l0 * lamBase)
                // A chamber membrane carries tension only. An edge shorter than its
                // target (authored goal length or the region's balanced stretch) is
                // slack; pushing it back out made a held squeeze, whose gas-loaded
                // goal is longer than the space the windows leave, buckle the short
                // neck-junction edges into sharp teeth. Throat/mouth edges keep
                // their two-sided target (their own pressure geometry).
                if SoftBalloon.chamberEdgesTensionOnly, owner >= 0, !regions[owner].isThroat,
                   len < restTarget { continue }
                c = len - restTarget
                // Edges of one region share lamBase; the law is fixed, so reuse its slope.
                let lawSlope: Double
                if geometryTarget != nil && lamBase < 1 { lawSlope = 0 }
                else if let memo = slopeMemo, memo.lambda == lamBase { lawSlope = memo.slope }
                else { lawSlope = law.tensionSlope(at: lamBase); slopeMemo = (lamBase, lawSlope) }
                let slope = lawSlope * options.tensionScale
                var k = max(2.0 * slope * depth / l0, 1e-3)
                if localTarget != nil, owner >= 0 { k *= regions[owner].thicknessScale * localNeckEffectiveGain(options: options) }
                if owner >= 0, let f = regions[owner].edgeThicknessFactors[i] { k *= f }
                alpha = 1.0 / k
            }
            let denom = wi + wj + alpha / dt2
            let dl = -c / denom
            let g = d * (1.0 / len)
            workingPositions[i] -= g * (wi * dl)
            workingPositions[j] += g * (wj * dl)
        }
    }

    /// 膜张力弯曲约束（决策79，Q44）：抵抗局部曲率偏离目标形状的曲率，刚度按膜线张力F = 2T(λ_eq)·D标定。
    ///
    /// 为什么需要：逐边均匀化的目标λ跟着当前周长走（λ_eq = ℓ_now√(A_eq/A_now)/ℓ0），因此「弧长在环上重新分配」
    /// 与「整环周长一起变长」都不花代价，局部凹陷只剩形状匹配那点力（按压2 cm只需0.08 N，相差两个量级）。
    /// 真实球皮抵抗凹陷的主项是张力乘曲率：把顶点从两邻点的弦上移开u，回复力为F(1/ℓ1 + 1/ℓ2)·u，F为膜线张力2T·D。
    /// 这里按同一刚度做成XPBD柔度约束，约束量是顶点相对邻点弦的矢高h，目标取同一个目标形状（关键形态按s_key插值，
    /// 无关键形态时为参考形状）在该处的矢高与弦长之比，乘当前弦长：平移、旋转、缩放不变，平衡态残差为零，
    /// 因此不与腔面积零柔度约束互相拉扯（这正是5.4排除「腔级标量周长约束」与「逐边非线性张力约束」的两个理由所在）。
    /// 投影沿弦法向，权重(1, -1/2, -1/2)，动量守恒。
    private struct IterativeMembraneSpan {
        let vertex: Int
        let previous: Int
        let next: Int
        let targetSagitta: Double
        let targetChord: Double
        let band: Double
        let stretchDenominator: Double
        /// The goal's position of the vertex along its span chord (0 at p, 1 at q).
        let targetAlong: Double
        /// Line force of the row's vertex times its loop's stride weight (fixed for the solve).
        let force: Double
    }

    func projectMembraneBending(dt: Double, options: SolverOptions) {
        guard provenancePoseMutationAllowed() else { return }
        guard options.membraneBendingScale > 0, options.tensionScale > 0, dt > 0 else { return }
        prepareBending(options: options)
        guard provenanceFailureReason == nil else { return }
        let dt2 = dt * dt
        let cap = options.maxBendingCorrection
        let strides = bendingStrides
        // Each loop weighs only the strides it spans (a short hole loop skips the coarse ones).
        let loopPerScale = loopRanges.map { 1.0 / Double(bendingStrides(forLoopCount: $0.count).count) }
        let iterations = max(options.membraneIterations, 0)
        guard iterations > 0 else { return }
        let inverseMasses = workingMasses.map { 1.0 / $0 }
        // The authored pose, masses and span coefficients stay fixed throughout
        // this solve. Only the working contour changes between iterations.
        // The row inputs are read once here (same values and the same arithmetic as
        // `bendingSpanWeight`, `arcLength` and `hasCoherentBendingSpan`, which is true
        // for every vertex of a selected-reference body).
        let selectedReference = hasSelectedDryGasReference
        let fade = Double(SoftBalloon.bendingFadeVertices)
        let deadBandScale = options.membraneDeadBand
        let goal = bendingGoal, goalScale = bendingScale, rowStretch = bendingLineStretch
        let rowForce = bendingLineForce, throatDistance = bendingThroatDistance
        let arcPrefix = restArcPrefix, loopRest = loopRestLength
        let rowLoops = loopRanges, rowLoopOf = loopOfVertex
        let spans = strides.map { stride in
            var rows: [IterativeMembraneSpan] = []
            rows.reserveCapacity(vertexCount)
            for i in 0..<vertexCount {
                let li = rowLoopOf[i]
                let range = rowLoops[li]
                if range.count < 4 * stride { continue }
                let k0 = i - range.start
                // stride <= count / 4, so k0 -+ stride lies within one loop length of
                // [0, count): the positiveModulo / % indices without the divisions.
                let kp = k0 - stride, kq = k0 + stride
                let p = range.start + (kp < 0 ? kp + range.count : kp)
                let q = range.start + (kq >= range.count ? kq - range.count : kq)
                if !selectedReference && !hasCoherentBendingSpan(i, stride: stride) { continue }
                let goalChord = goal[q] - goal[p]
                let goalLength = goalChord.length
                if goalLength < 1e-9 { continue }
                let sigma = goalScale[i]
                let reliability = min(max(Double(throatDistance[i] - stride) / fade, 0.0), 1.0)
                let band = (1.0 - reliability) * deadBandScale * goalLength * sigma
                let goalTangent = goalChord * (1.0 / goalLength)
                let goalNormal = Vector2(x: goalTangent.y, y: -goalTangent.x)
                let goalMidpoint = (goal[p] + goal[q]) * 0.5
                let stretch = rowStretch[i] * loopPerScale[li]
                var restArc = arcPrefix[q] - arcPrefix[p]
                if q - range.start < p - range.start { restArc += loopRest[li] }
                let stretchDenominator = stretch > 0 && restArc > 1e-9
                    ? inverseMasses[p] + inverseMasses[q] + (restArc / stretch) / dt2 : 0
                rows.append(IterativeMembraneSpan(vertex: i, previous: p, next: q,
                    targetSagitta: (goal[i] - goalMidpoint).dot(goalNormal) * sigma,
                    targetChord: goalLength * sigma, band: band, stretchDenominator: stretchDenominator,
                    targetAlong: (goal[i] - goal[p]).dot(goalTangent) / goalLength,
                    force: rowForce[i] * loopPerScale[li]))
            }
            return rows
        }
        // The hole and outer loops of a holed body are the two equators of one tube
        // membrane. A tension-only chord joins each outer vertex to the nearest point
        // of a hole loop in the authored goal, as the span chords join points of one
        // loop; without it the hole followed the outer loop only through the rigid
        // shape fit. The outer end is a vertex, the hole end a point on an edge.
        struct CrossRingChord { let outer: Int, a: Int, b: Int, t: Double, length: Double, denominator: Double }
        var crossRows: [CrossRingChord] = []
        if loopRanges.count > 1, let outer = loopRanges.first {
            let holeEdges = loopRanges.dropFirst().flatMap { range in
                (range.start..<(range.start + range.count)).map { ($0, nextVertex[$0]) } }
            for o in outer.start..<(outer.start + outer.count) {
                var best: (a: Int, b: Int, t: Double, d: Double)?
                for (a, b) in holeEdges {
                    let ga = bendingGoal[a], ab = bendingGoal[b] - ga, l2 = ab.lengthSquared
                    let t = l2 > 0 ? min(max((bendingGoal[o] - ga).dot(ab) / l2, 0), 1) : 0
                    let d = bendingGoal[o].distance(to: ga + ab * t)
                    if best == nil || d < best!.d { best = (a, b, t, d) }
                }
                guard let hit = best, hit.d > 1e-9, bendingLineStretch[o] > 0 else { continue }
                let weightSum = inverseMasses[o] + (1 - hit.t) * (1 - hit.t) * inverseMasses[hit.a] + hit.t * hit.t * inverseMasses[hit.b]
                crossRows.append(CrossRingChord(outer: o, a: hit.a, b: hit.b, t: hit.t, length: hit.d,
                    denominator: weightSum + (hit.d / bendingLineStretch[o]) / dt2))
            }
        }
        // 同一跨度内Jacobi累加后一次施加，并按每个顶点参与的约束数欠松弛：逐个施加（Gauss-Seidel）时，
        // 修正顶点i要把两个邻点往外推，下一个约束再把邻点拉回来并把i往外推，扫掠顺序本身就在激励
        // 波长为2个顶点的锯齿模态（静置气球在2 s内抖到12 m/s、边λ到17，本机复现）。
        // The accumulated corrections live in a local buffer for the whole solve
        // (returned, all zero, on exit); line forces and loop owners are fixed here
        // (each row carries its vertex's line force times the loop's stride weight).
        let relaxBase = options.membraneRelax
        var relax = relaxBase
        let transport = options.membraneTransport
        var delta: [Vector2] = []
        swap(&delta, &bendingDelta)
        defer { swap(&delta, &bendingDelta) }
        func applyBendingDelta() {
            removeRigidComponent(&delta)
            // The pose is written in one access instead of one observed write per
            // moved vertex; the provenance revision still advances once per moved
            // vertex, exactly as those writes did.
            var movedVertices = 0
            for i in 0..<vertexCount where delta[i] != .zero { movedVertices += 1 }
            guard movedVertices > 0 else { return }
            let n = vertexCount
            delta.withUnsafeMutableBufferPointer { delta in
            workingPositions.withUnsafeMutableBufferPointer { positions in
            workingPreviousPositions.withUnsafeMutableBufferPointer { previous in
                for i in 0..<n where delta[i] != .zero {
                    let d = delta[i] * relax
                    positions[i] += d
                    // 一部分修正当作搬运（同步移动子步起点，不进入速度回算）：膜变硬之后凹坑模态约60 Hz、
                    // 阻尼极弱，一次扫掠的近似求解会把能量打进这个模态，按压2 N时顶点持续抖到2.8 m/s（本机实测）。
                    // 乳胶本身是有损材料，这里等价于给膜加模态阻尼。
                    if transport > 0 { previous[i] += d * transport }
                    delta[i] = .zero
                }
            }
            }
            }
            // The single write above advanced the revision once.
            let remaining = UInt64(movedVertices - 1)
            if provenanceRevision <= UInt64.max - remaining { provenanceRevision += remaining }
            else {
                for _ in 0..<remaining {
                    if provenanceRevision < UInt64.max { provenanceRevision += 1 }
                    else { _ = provenanceFail("contact_provenance_revision_overflow") }
                }
            }
        }
        // One Jacobi pass over a span set: the pose is fixed while it accumulates.
        func accumulateSpans(_ rows: [IterativeMembraneSpan], neighbourSpan: Bool) -> Bool {
            let pose = workingPositions
            return pose.withUnsafeBufferPointer { pos in
            inverseMasses.withUnsafeBufferPointer { inverseMasses in
            delta.withUnsafeMutableBufferPointer { bendingDelta in
                var moved = false
                for row in rows {
                    let i = row.vertex, p = row.previous, q = row.next
                    let l1 = pos[i].distance(to: pos[p])
                    let l2 = pos[q].distance(to: pos[i])
                    if l1 < 1e-9 || l2 < 1e-9 { continue }
                    let chord = pos[q] - pos[p]
                    let lc = chord.length
                    if lc < 1e-9 { continue }
                    let t = chord * (1.0 / lc)
                    let nrm = Vector2(x: t.y, y: -t.x)
                    let wi = inverseMasses[i], wp = inverseMasses[p], wq = inverseMasses[q]
                    // 矢高：顶点相对两端弦的法向偏移。
                    let mid = (pos[p] + pos[q]) * 0.5
                    let c = deadBand((pos[i] - mid).dot(nrm) - row.targetSagitta, row.band)
                    let f = row.force
                    if c != 0 && f > 0 {
                        let alpha = 1.0 / (f * (1.0 / l1 + 1.0 / l2))
                        let denom = wi + 0.25 * (wp + wq) + alpha / dt2
                        if denom > 1e-18 {
                            var dl = -c / denom
                            if cap.isFinite {
                                let maxDisp = max(wi, 0.5 * max(wp, wq)) * abs(dl)
                                if maxDisp > cap { dl *= cap / maxDisp }
                            }
                            bendingDelta[i] += nrm * (wi * dl)
                            bendingDelta[p] -= nrm * (0.5 * wp * dl)
                            bendingDelta[q] -= nrm * (0.5 * wq * dl)
                            moved = true
                        }
                    }
                    // Material order: a vertex that has slid past one of its own
                    // neighbours along their chord is a fold (a slack membrane edge
                    // turned back on itself). The sagitta row above only sees the
                    // normal offset, and with the chord reversed it holds the mirror
                    // fold. Only then, the along-chord part of the same similarity row
                    // (same compliance) returns the vertex to the goal's place between
                    // its neighbours. An ordered contour is not touched.
                    if neighbourSpan && f > 0 {
                        let along = (pos[i] - pos[p]).dot(chord) / (lc * lc)
                        if along < 0 || along > 1 {
                            let ug = row.targetAlong
                            let ct = (along - ug) * lc
                            let alpha = 1.0 / (f * (1.0 / l1 + 1.0 / l2))
                            let denom = wi + (1 - ug) * (1 - ug) * wp + ug * ug * wq + alpha / dt2
                            if denom > 1e-18 {
                                var dl = -ct / denom
                                if cap.isFinite {
                                    let maxDisp = max(wi, max(wp, wq)) * abs(dl)
                                    if maxDisp > cap { dl *= cap / maxDisp }
                                }
                                bendingDelta[i] += t * (wi * dl)
                                bendingDelta[p] -= t * ((1 - ug) * wp * dl)
                                bendingDelta[q] -= t * (ug * wq * dl)
                                moved = true
                            }
                        }
                    }
                    // 2) 弦长：跨度两端的距离，目标是目标形状同跨度的弦长乘σ。
                    // 只有逐边均匀化时材料可以在环上长波长地重分配（按压处边λ +10%、对侧-12%，局部曲率却分毫不差，
                    // 于是弯曲项全部满足而气球照样被压扁）；逐边约束本身是硬的，慢的是这个长波长模态的收敛。
                    // 只抗拉不抗压，保留放空气球的松弛响应。
                    let cc = max(deadBand(lc - row.targetChord, row.band), 0.0)
                    let denom = row.stretchDenominator
                    if cc != 0 && denom > 1e-18 {
                        var dl = -cc / denom
                        if cap.isFinite {
                            let maxDisp = max(wp, wq) * abs(dl)
                            if maxDisp > cap { dl *= cap / maxDisp }
                        }
                        bendingDelta[q] += t * (wq * dl)
                        bendingDelta[p] -= t * (wp * dl)
                        moved = true
                    }
                }
                return moved
            }
            }
            }
        }
        // 由粗到细：宽跨度先把大波长的偏离拉回来，再逐级细化。单尺度时局部算子是高通的，宽凹坑属于它的慢模态
        // （每次扫掠只收敛不到两成，实测按压2 cm仍只需0.09 N），多尺度等价于一次V循环的粗网格修正。
        let orderGuard = SoftBalloon.membraneOrderGuard
        // Coarse correction smoothing (option `membraneCoarseSmoothFraction`): a stride-s sweep
        // measures single vertices and moves single vertices, so a local kink near a row's
        // centre comes back as a one-vertex push. Its correction field is box-averaged along
        // the outline (half width fraction * s, `membraneCoarseSmoothPasses` times) before it
        // is applied. The rows and their fixed point are unchanged; a smooth field passes
        // nearly unchanged; only the rough part of a coarse correction is spread.
        var smoothFraction = SoftBalloon.membraneCoarseSmoothFraction
        let smoothPasses = max(SoftBalloon.membraneCoarseSmoothPasses, 1)
        var smoothScratch: [Vector2] = []
        // Slack-gated: the smoothed field is blended in by (1 - slack) of the vertex's region,
        // so a taut membrane keeps the plain coarse response exactly.
        var smoothWeight: [Double] = []
        if smoothFraction > 0 && SoftBalloon.membraneCoarseSmoothSlackGated {
            smoothWeight = (0..<vertexCount).map { v in
                let o = bendingGoalOwner.count == vertexCount ? bendingGoalOwner[v] : -1
                return o >= 0 && o < bendingRegionSlack.count ? 1 - bendingRegionSlack[o] : 0
            }
            if !smoothWeight.contains(where: { $0 > 0 }) { smoothFraction = 0 }
        }
        var smoothOriginal: [Vector2] = []
        func smoothDelta(stride: Int) {
            let h = Int((Double(stride) * smoothFraction).rounded())
            guard stride >= 2, h >= 1 else { return }
            let inv = 1.0 / Double(2 * h + 1)
            if !smoothWeight.isEmpty { smoothOriginal = delta }
            defer {
                if !smoothWeight.isEmpty {
                    for v in 0..<vertexCount { delta[v] = smoothOriginal[v] + (delta[v] - smoothOriginal[v]) * smoothWeight[v] }
                }
            }
            for _ in 0..<smoothPasses {
                smoothScratch = delta
                for range in loopRanges where range.count > 2 * h {
                    let n = range.count, s0 = range.start
                    var sum = Vector2.zero
                    for o in -h...h { sum += smoothScratch[s0 + positiveModulo(o, n)] }
                    for k in 0..<n {
                        delta[s0 + k] = sum * inv
                        sum += smoothScratch[s0 + (k + h + 1) % n] - smoothScratch[s0 + positiveModulo(k - h, n)]
                    }
                }
            }
        }
        for it in 0..<iterations {
            for (k, rows) in spans.enumerated() {
                if !accumulateSpans(rows, neighbourSpan: orderGuard && strides[k] == 1) { continue }
                if smoothFraction > 0 { smoothDelta(stride: strides[k]) }
                relax = strides[k] >= SoftBalloon.membraneCoarseRelaxFromStride ? relaxBase * SoftBalloon.membraneCoarseRelaxScale : relaxBase; if SoftBalloon.membraneEdgeCollapseLimit > 0 { relax = limitMembraneEdgeCollapse(&delta, relax: relax) }
                applyBendingDelta()
                relax = relaxBase
                if SoftBalloon.diagnosticMembraneStages, let hook = SoftBalloon.diagnosticAnyStageHook {
                    hook("1膜 s\(strides[k]) i\(it)", self)
                }
            }
            if !crossRows.isEmpty {
                var moved = false
                for row in crossRows {
                    let o = row.outer, a = row.a, b = row.b, t = row.t
                    let point = workingPositions[a] * (1 - t) + workingPositions[b] * t
                    let chord = point - workingPositions[o], lc = chord.length
                    guard lc > 1e-9 else { continue }
                    let cc = max(lc - row.length, 0.0)
                    guard cc > 0 else { continue }
                    var dl = cc / row.denominator
                    if cap.isFinite {
                        let maxDisp = max(inverseMasses[o], inverseMasses[a], inverseMasses[b]) * dl
                        if maxDisp > cap { dl *= cap / maxDisp }
                    }
                    let n = chord * (1.0 / lc)
                    delta[o] += n * (inverseMasses[o] * dl)
                    delta[a] -= n * ((1 - t) * inverseMasses[a] * dl)
                    delta[b] -= n * (t * inverseMasses[b] * dl)
                    moved = true
                }
                if moved { applyBendingDelta() }
            }
        }
    }


    // MARK: - 膜约束的隐式解（决策80）

    /// 对称带状矩阵的Cholesky分解与回代（下三角带状存储：`ab[j * (kd + 1) + k] = A[j + k][j]`，k为0到`kd`）。
    /// 膜子系统使用对称正定带状矩阵（每个顶点2个自由度，多尺度最大带宽为4s+1），
    /// 一次分解加一次回代就把所有波长解到位，这正是迭代法做不到的：
    /// Jacobi扫掠对长波长模态收敛极慢，稳态刚度只有k_eff = (m/dt²)·γ/(1-γ)，γ是每子步的满足度（Q44）。
    private struct ImplicitMaterialInputs: Equatable {
        let goalBits: [UInt64]
        let massBits: [UInt64]
        let goalOwners: [Int]
        let edgeOwners: [Int]
        let loopOwners: [Int]
        let loopStarts: [Int]
        let loopCounts: [Int]
        let throatRegions: [Bool]
        let mouthRun: [Int]
        let mouthOwner: Int
        let selectedReference: Bool
        let rateBits: UInt64
        let invDt2Bits: UInt64
        func sameOperatorParameters(as other: Self) -> Bool {
            massBits == other.massBits && goalOwners == other.goalOwners &&
            edgeOwners == other.edgeOwners && loopOwners == other.loopOwners &&
            loopStarts == other.loopStarts && loopCounts == other.loopCounts &&
            throatRegions == other.throatRegions && mouthRun == other.mouthRun &&
            mouthOwner == other.mouthOwner && selectedReference == other.selectedReference &&
            rateBits == other.rateBits && invDt2Bits == other.invDt2Bits
        }
    }
    private struct ImplicitMaterialKey: Equatable {
        let inputs: ImplicitMaterialInputs
        let loopIndex: Int
        let cut: Int
        let kd: Int
        let foldedScalarLayout: Bool
        let strides: [Int]
        func sameOperatorParameters(as other: Self) -> Bool {
            loopIndex == other.loopIndex && cut == other.cut && kd == other.kd &&
            foldedScalarLayout == other.foldedScalarLayout && strides == other.strides &&
            inputs.sameOperatorParameters(as: other.inputs)
        }
    }
    private struct ImplicitMaterialStencil {
        let i: Int, p: Int, q: Int
        let k: Int, kp: Int, kq: Int
        let u: Double, v: Double, stiffness: Double
        let px: Vector2, qx: Vector2, py: Vector2, qy: Vector2
        let mouth: Bool
    }
    // Insert inside SoftBalloon beside the existing implicit material helpers.
    // Entries contain u = sqrt(stiffness) * gradient in chain scalar coordinates.
    // baseFactor must already factor the same SPD B used for the initial solve.
    private struct ImplicitPeriodicRow {
        let entries: [(Int, Double)]

        func dot(_ vector: [Double]) -> Double {
            var value: Double = 0
            for entry in entries {
                value += entry.1 * vector[entry.0]
            }
            return value
        }
    }

    private struct ImplicitPeriodicCorrection {
        let rows: [ImplicitPeriodicRow]
        let responses: [[Double]]
        let factor: BandedCholesky

        static func prepare(rows: [ImplicitPeriodicRow],
                            baseFactor: BandedCholesky) -> Self? {
            let dimension: Int = baseFactor.n
            let rank: Int = rows.count
            // Empty U is a valid no-op; avoid a negative bandwidth at rank zero.
            if rank == 0 {
                let emptyFactor = BandedCholesky(n: 0, kd: 0)
                return Self(rows: rows, responses: [], factor: emptyFactor)
            }
            guard dimension > 0 else { return nil }

            var responses: [[Double]] = []
            responses.reserveCapacity(rank)
            for row in rows {
                var response: [Double] = Array(repeating: 0, count: dimension)
                for entry in row.entries {
                    let index: Int = entry.0
                    let value: Double = entry.1
                    guard index >= 0, index < dimension, value.isFinite else {
                        return nil
                    }
                    // Accumulation also handles repeated scalar coordinates.
                    response[index] += value
                }
                guard response.allSatisfy({ $0.isFinite }) else { return nil }
                guard baseFactor.solve(&response) else { return nil }
                guard response.allSatisfy({ $0.isFinite }) else { return nil }
                responses.append(response)
            }

            // S = I + U^T B^-1 U. Store exactly one lower-triangle entry.
            var factor = BandedCholesky(n: rank, kd: rank - 1)
            for i in 0..<rank {
                for j in 0...i {
                    var value: Double = rows[i].dot(responses[j])
                    if i == j { value += 1 }
                    guard value.isFinite else { return nil }
                    factor.addLower(i, j, value)
                }
            }
            guard factor.factorize() else { return nil }
            return Self(rows: rows, responses: responses, factor: factor)
        }

        // Input is x = B^-1 b. All coefficients use that same unmodified x.
        // The caller keeps this correction with the matching base factor/key;
        // changing a live nonlinear matrix requires preparing it again.
        func correct(_ solution: inout [Double]) -> Bool {
            let rank: Int = rows.count
            if rank == 0 { return true }
            let dimension: Int = responses[0].count
            var coefficients: [Double] = Array(repeating: 0, count: rank)
            for i in 0..<rank {
                coefficients[i] = rows[i].dot(solution)
            }
            guard factor.solve(&coefficients) else { return false }

            var correction: [Double] = Array(repeating: 0, count: dimension)
            for column in 0..<rank {
                let coefficient: Double = coefficients[column]
                let response: [Double] = responses[column]
                for coordinate in 0..<dimension {
                    correction[coordinate] += response[coordinate] * coefficient
                }
            }
            for coordinate in 0..<dimension {
                solution[coordinate] -= correction[coordinate]
            }
            return true
        }
    }

    private struct ImplicitMaterialCache {
        let key: ImplicitMaterialKey
        let base: BandedCholesky
        let stencils: [ImplicitMaterialStencil]
        let hasMouthModes: Bool
        let periodicRows: [ImplicitPeriodicRow]
        let cyclicMaterialRowCount: Int
        var factor: BandedCholesky?
        var periodicCorrection: ImplicitPeriodicCorrection?
    }
    // Per-body non-reentrant solve workspace. Active arrays are swapped into
    // independent locals and returned by defer; the property never retains an
    // alias to a buffer being written by the current solve.
    private struct ImplicitMembraneScratch {
        var chain: [Int] = []
        var indexInChain: [Int] = []
        var dofSlot: [Int] = []
        var rhs: [Double] = []
        var modeRHS: [Double] = []
        var materialModeDelta: [Vector2] = []
    }
    private var implicitMembraneScratch = ImplicitMembraneScratch()
    private var implicitMaterialCaches: [ImplicitMaterialCache?] = []
    private let implicitMaterialCacheObservationEnabled = ProcessInfo.processInfo.environment["BALLOON_R141_STAGE_COST"] == "1"

    /// Apply the already-prepared numerical material resolvent to displacement
    /// fields, before contact assembles C/Gram. No pose/history/area write and no
    /// new constitutive preparation or factorization. Contact must use these
    /// same returned fields for both constraints and the final displacement.
    func materialContactResponses(_ fields: [[Vector2]]) -> (fields: [[Vector2]]?, failure: String?) {
        guard numericalConstraintResponseEnabled else {
            return (nil, "material_response_requires_numerical_mode")
        }
        guard fields.allSatisfy({ $0.count == vertexCount && $0.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) }) else {
            return (nil, "material_response_invalid_field")
        }
        if fields.isEmpty { return (fields, nil) }
        guard implicitMaterialCaches.count == loopRanges.count else {
            return (nil, "material_response_cache_unavailable")
        }
        var output = fields
        for (li, range) in loopRanges.enumerated() {
            let m = range.count
            if m < 4 { continue } // Existing operator has no rows for these loops.
            guard let prepared = implicitMaterialCaches[li], let factor = prepared.factor,
                  prepared.key.loopIndex == li,
                  prepared.key.inputs.loopStarts[li] == range.start,
                  prepared.key.inputs.loopCounts[li] == m,
                  prepared.key.inputs.massBits.count == vertexCount,
                  factor.n == 2 * m else {
                return (nil, "material_response_factor_unavailable_loop_\(li)")
            }
            if !prepared.periodicRows.isEmpty && prepared.periodicCorrection == nil {
                return (nil, "material_response_periodic_factor_unavailable_loop_\(li)")
            }
            let invDt2 = Double(bitPattern: prepared.key.inputs.invDt2Bits)
            guard invDt2.isFinite, invDt2 > 0 else {
                return (nil, "material_response_invalid_inertia_loop_\(li)")
            }
            let cut = prepared.key.cut, folded = prepared.key.foldedScalarLayout
            var rhs = [Double](repeating: 0, count: 2 * m)
            for fieldIndex in fields.indices {
                for k in 0..<m {
                    let vertex = range.start + (cut + 1 + k) % m
                    let slot = !folded ? k : (k < (m + 1) / 2 ? 2 * k : 2 * (m - 1 - k) + 1)
                    let inertia = Double(bitPattern: prepared.key.inputs.massBits[vertex]) * invDt2
                    rhs[2 * slot] = fields[fieldIndex][vertex].x * inertia
                    rhs[2 * slot + 1] = fields[fieldIndex][vertex].y * inertia
                }
                guard factor.solve(&rhs), prepared.periodicCorrection?.correct(&rhs) != false,
                      rhs.allSatisfy({ $0.isFinite }) else {
                    return (nil, "material_response_solve_failed_loop_\(li)")
                }
                for k in 0..<m {
                    let vertex = range.start + (cut + 1 + k) % m
                    let slot = !folded ? k : (k < (m + 1) / 2 ? 2 * k : 2 * (m - 1 - k) + 1)
                    output[fieldIndex][vertex] = Vector2(x: rhs[2 * slot], y: rhs[2 * slot + 1])
                }
            }
        }
        return (output, nil)
    }

    struct BandedCholesky {
        let kd: Int
        let n: Int
        let columnStride: Int
        // A column's diagonal and lower band are contiguous. The right-looking
        // update then streams through two adjacent bands instead of n-strides.
        private var ab: [Double]
        // Track every actual assembled lower-band contribution, not a family or
        // stencil limit. Cancellation may conservatively retain a wider band.
        // Stored with the factor, so cached solves retain its matching width.
        private var activeKD: Int = 0

        init(n: Int, kd: Int) {
            self.n = n
            self.kd = kd
            self.columnStride = kd + 1
            self.ab = [Double](repeating: 0, count: (kd + 1) * n)
        }

        /// Only one contribution per unordered pair; callers supply row >= col.
        @inline(__always) mutating func addLower(_ row: Int, _ col: Int, _ value: Double) {
            let k = row - col
            if k > kd || k < 0 { return }
            let index = col * columnStride + k
            ab[index] += value
            if !ab[index].isFinite {
                // Preserve the original full-band path for invalid assembly.
                activeKD = kd
            } else if value != 0 {
                activeKD = Swift.max(activeKD, k)
            }
        }

        // Fixed 2D blocks avoid entries/flat Arrays for every material row.
        // Keep stiffness * rowGradient * columnGradient in the original order.
        @inline(__always) mutating func addDiagonalBlock(_ stiffness: Double, _ k: Int, _ g: Vector2) {
            let x = 2 * k, y = x + 1
            addLower(x, x, stiffness * g.x * g.x)
            addLower(y, x, stiffness * g.y * g.x)
            addLower(y, y, stiffness * g.y * g.y)
        }

        @inline(__always) mutating func addCrossBlock(_ stiffness: Double,
            _ a: (Int, Vector2), _ b: (Int, Vector2)) {
            let row = a.0 > b.0 ? a : b
            let col = a.0 > b.0 ? b : a
            let x = 2 * row.0, y = 2 * col.0
            addLower(x, y, stiffness * row.1.x * col.1.x)
            addLower(x, y + 1, stiffness * row.1.x * col.1.y)
            addLower(x + 1, y, stiffness * row.1.y * col.1.x)
            addLower(x + 1, y + 1, stiffness * row.1.y * col.1.y)
        }

        /// Factor the same lower column-band SPD matrix in place. Accelerate
        /// uses the existing storage directly; the ordinary solve below is shared.
        mutating func factorize() -> Bool {
            let n = self.n, kd = self.activeKD, width = columnStride
#if canImport(Accelerate)
            if n == 0 { return true }
            guard var order = __CLPK_integer(exactly: n),
                  var bandwidth = __CLPK_integer(exactly: kd),
                  var leadingDimension = __CLPK_integer(exactly: width) else { return false }
            var lower: CChar = 76 // LAPACK UPLO = 'L'.
            var info: __CLPK_integer = 0
            return ab.withUnsafeMutableBufferPointer { buffer in
                guard let values = buffer.baseAddress else { return false }
                // AB[row-col, col] already occupies col*(kd+1)+row-col.
                // INFO failure is final: do not perturb/refactor the matrix.
                _ = dpbtrf_(&lower, &order, &bandwidth, values, &leadingDimension, &info)
                guard info == 0 else { return false }
                for j in 0..<n {
                    let diagonal = values[j * width]
                    // The original path rejects the unfactored Schur pivot
                    // <=1e-300. Its successful factor diagonal is sqrt(pivot).
                    guard diagonal.isFinite, diagonal * diagonal > 1e-300 else { return false }
                }
                return true
            }
#else
            // Retain the original right-looking factorization where the
            // platform has no Accelerate module; no backend retry is used.
            return ab.withUnsafeMutableBufferPointer { buffer in
                guard let values = buffer.baseAddress else { return true }
                for j in 0..<n {
                    let column = j * width
                    var ajj = values[column]
                    if ajj <= 1e-300 { return false }
                    ajj = ajj.squareRoot()
                    values[column] = ajj
                    let kn = Swift.min(kd, n - j - 1)
                    if kn <= 0 { continue }
                    let inv = 1.0 / ajj
                    for i in 1...kn { values[column + i] *= inv }
                    for i in 1...kn {
                        let lij = values[column + i]
                        if lij == 0 { continue }
                        let target = (j + i) * width - i
                        for k in i...kn {
                            values[target + k] -= values[column + k] * lij
                        }
                    }
                }
                return true
            }
#endif
        }

        /// Single live RHS, solved in place against the same lower-band L.
        /// False is a synchronous backend/argument failure, never a retry.
        func solve(_ b: inout [Double]) -> Bool {
            precondition(b.count >= n)
            let n = self.n, kd = self.activeKD, width = columnStride
            if n == 0 { return true }
#if canImport(Accelerate)
            guard var order = __CLPK_integer(exactly: n),
                  var bandwidth = __CLPK_integer(exactly: kd),
                  var leadingDimension = __CLPK_integer(exactly: width) else { return false }
            var lower: CChar = 76 // LAPACK UPLO = 'L'.
            var count: __CLPK_integer = 1
            var leadingRHS = order
            var info: __CLPK_integer = 0
            return ab.withUnsafeBufferPointer { band in
                b.withUnsafeMutableBufferPointer { rhs in
                    guard let values = band.baseAddress, let result = rhs.baseAddress else { return false }
                    // DPBTRS reads AB. Only the old CLAPACK declaration omits
                    // const; borrow the cached factor without a mutable CoW copy.
                    _ = dpbtrs_(&lower, &order, &bandwidth, &count,
                        UnsafeMutablePointer(mutating: values), &leadingDimension,
                        result, &leadingRHS, &info)
                    return info == 0
                }
            }
#else
            return ab.withUnsafeBufferPointer { band in
                b.withUnsafeMutableBufferPointer { rhs in
                    guard let values = band.baseAddress, let result = rhs.baseAddress else { return false }
                    for j in 0..<n {
                        var v = result[j]
                        let lo = Swift.max(0, j - kd)
                        for i in lo..<j { v -= values[i * width + j - i] * result[i] }
                        result[j] = v / values[j * width]
                    }
                    for j in stride(from: n - 1, through: 0, by: -1) {
                        var v = result[j]
                        let column = j * width
                        let hi = Swift.min(n - 1, j + kd)
                        if hi > j {
                            for i in (j + 1)...hi { v -= values[column + i - j] * result[i] }
                        }
                        result[j] = v / values[column]
                    }
                    return true
                }
            }
#endif
        }
    }

    /// Resolve a sharp concave authored corner over adjacent material spans.
    /// The target is a material reference, not a rigid polygonal crease. Local
    /// strain gates previously moved one corner while retaining its neighbor,
    /// making the neighboring target turn sharper during release. A shared
    /// bounded stencil regularizes the reference itself; the existing implicit
    /// material/area/contact solve remains the sole owner of actual motion.
    private var numericalCurvatureYieldObservation: [String: Any] = [:]
    private func numericalYieldedCurvatureGoal(_ goal:[Vector2]) -> [Vector2] {
        numericalCurvatureYieldObservation = [:]
        guard numericalConstraintResponseEnabled else { return goal }
        var result=goal
        var eligible=[Bool](repeating:false,count:vertexCount)
        var weights=[Double](repeating:0,count:vertexCount)
        var beforeLength=[Double](repeating:0,count:vertexCount)
        var afterLength=[Double](repeating:0,count:vertexCount)
        for range in loopRanges where range.count>=4 {
            let ids=range.start..<(range.start+range.count)
            var area=0.0
            let origin=goal[range.start]
            for i in ids {area += (goal[i]-origin).cross(goal[nextVertex[i]]-origin)}
            let orientation=area>=0 ? 1.0 : -1.0
            for i in ids {
                let p=prevVertex[i],q=nextVertex[i],owner=bendingGoalOwner[i]
                guard regions.indices.contains(owner),!regions[owner].isThroat,
                      bendingGoalOwner[p]==owner,bendingGoalOwner[q]==owner else {continue}
                let u=goal[i]-goal[p],v=goal[q]-goal[i],lu=u.length,lv=v.length
                guard lu>0,lv>0 else {continue}
                eligible[i]=true;beforeLength[i]=lu;afterLength[i]=lv
                weights[i]=min(1.0,max(0.0,-orientation*u.cross(v)/(lu*lv)))
            }
        }
        // Two adjacent spans share a corner's constitutive support, without
        // crossing throat/region ownership or separate material loops. This is
        // fixed target preparation, not extra simulation substeps or a force.
        for _ in 0..<2 {
            let previous=weights
            for i in 0..<vertexCount where eligible[i] {
                let p=prevVertex[i],q=nextVertex[i]
                if eligible[p] {weights[i]=max(weights[i],previous[p])}
                if eligible[q] {weights[i]=max(weights[i],previous[q])}
            }
        }
        // Four half-Jacobi target steps have finite support and are convex
        // combinations of existing neighbors. Original arc-length weights
        // preserve collinear spans even with nonuniform sampling. Points
        // outside supported neighborhoods and throat points remain unchanged.
        // All cached stencils and the live RHS consume this same target.
        for _ in 0..<4 {
            let previous=result
            for i in 0..<vertexCount where eligible[i] && weights[i]>0 {
                let p=prevVertex[i],q=nextVertex[i]
                let lu=beforeLength[i],lv=afterLength[i]
                let midpoint=(previous[p]*lv+previous[q]*lu)*(1.0/(lu+lv))
                result[i]=previous[i]+(midpoint-previous[i])*(0.5*weights[i])
            }
        }
        return result
    }

    /// 膜跨度与弯曲约束的隐式解（决策80）：每个环切在膜刚度最低的顶点处（通常是气嘴，那里本来就不参与约束），
    /// 组装(M/dt² + Σk∇C∇Cᵀ)δ = -Σk C∇C并直接求解。约束、目标、死区、喉道排除、放空淡出都与迭代版同一套口径。
    /// 每个约束的梯度之和为零，且刚度矩阵的零空间含整体平移，因此解满足Σm·δ = 0，动量守恒。
    func projectMembraneImplicit(dt: Double, options: SolverOptions) {
        authoredMouthMaterialModeApplied=false
        guard provenancePoseMutationAllowed() else { return }
        guard options.membraneBendingScale > 0, options.tensionScale > 0, dt > 0 else { return }
        let withArea = options.membraneSolver == .implicitArea && options.areaConstraintEnabled
        var solvedLoops=0,failedLoops=0,assembledRows=0
        var fixedMaterialCacheHits=0,fixedFactorCacheHits=0,fixedMaterialNonlinearLoops=0
        var resolvedMaterialCacheHits=0
        var cyclicMaterialRows=0,periodicBorderRows=0,periodicFactorHits=0
        let implicitEntry=regionBendingStageEnabled ? workingPositions:[]
        prepareBending(options: options)
        guard provenanceFailureReason == nil else { return }
        let bendingGoal=numericalYieldedCurvatureGoal(self.bendingGoal)
        if implicitMaterialCacheObservationEnabled {
            var changed=0,maximumDelta=0.0
            var corners:[(index:Int,turn:Double)]=[]
            for range in loopRanges where range.count>=4 {
                var area=0.0
                for i in range.start..<(range.start+range.count) {
                    area += self.bendingGoal[i].cross(self.bendingGoal[nextVertex[i]])
                }
                let orientation=area>=0 ? 1.0 : -1.0
                for i in range.start..<(range.start+range.count) {
                    let p=prevVertex[i],q=nextVertex[i],owner=bendingGoalOwner[i]
                    guard regions.indices.contains(owner),!regions[owner].isThroat,
                          bendingGoalOwner[p]==owner,bendingGoalOwner[q]==owner else {continue}
                    let u=self.bendingGoal[i]-self.bendingGoal[p],v=self.bendingGoal[q]-self.bendingGoal[i]
                    let turn=orientation*Foundation.atan2(u.cross(v),u.dot(v))
                    if turn<0 {corners.append((i,turn))}
                    let delta=(bendingGoal[i]-self.bendingGoal[i]).length
                    if delta>0 {changed += 1;maximumDelta=max(maximumDelta,delta)}
                }
            }
            corners.sort {$0.turn<$1.turn}
            func points(_ field:[Vector2],_ ids:[Int])->[[Double]] {
                ids.map {[field[$0].x,field[$0].y]}
            }
            let details:[[String:Any]]=corners.prefix(4).map { corner in
                let i=corner.index,ids=[prevVertex[i],i,nextVertex[i]]
                let p=ids[0],q=ids[2]
                let lu=(self.bendingGoal[i]-self.bendingGoal[p]).length
                let lv=(self.bendingGoal[q]-self.bendingGoal[i]).length
                let chord=lu+lv>0 ? (self.bendingGoal[p]*lv+self.bendingGoal[q]*lu)*(1/(lu+lv)):self.bendingGoal[i]
                let denominator=(chord-self.bendingGoal[i]).length
                let delta=(bendingGoal[i]-self.bendingGoal[i]).length
                return ["vertex":i,"indices":ids,"authoredTurnRadians":corner.turn,
                    "twiceChordFractionTargetShift":denominator>0 ? 2*delta/denominator:0,
                    "preparedGoal":points(self.bendingGoal,ids),
                    "yieldedGoal":points(bendingGoal,ids),
                    "implicitEntry":points(workingPositions,ids)]
            }
            numericalCurvatureYieldObservation=["method":"coherent-concave-four-pass", "vertexCount":vertexCount,
                "changedVertices":changed,"maximumTargetDeltaM":maximumDelta,
                "strongestConcaveCorners":details]
        }
        let invDt2 = 1.0 / (dt * dt)
        // Pressure-independent local material modes, not an authored-position
        // attraction. Replace the former normal-only shortest-span floor: its
        // sagitta has a null mode when an arc doubles back along its own chord.
        // Existing implicit inertia and whole-step relaxation keep these soft.
        var dryBendRate = 0.0
        if numericalConstraintResponseEnabled, options.shapeMatchingBeta > 0 {
            let baseline=SoftnessSolverOptions.applying(softness:50,to:SolverOptions()).shapeMatchingBeta
            dryBendRate = -Foundation.log(max(1-min(options.shapeMatchingBeta,1),1e-12))
                / max(-Foundation.log(max(1-baseline,1e-12)),1e-12)
        }
        if numericalConstraintResponseEnabled {
            // All numerical endpoints share the same elapsed-time material
            // response, independently of their construction backend.
            // Fixed 120 Hz calibration, elapsed-time response. With both K
            // and inertia proportional to dt^-2, the old fixed ratio applied
            // only half as many relaxation steps per second at 60 Hz.
            // K/M now scales with dt, a single backward-Euler relaxation step;
            // this is not two old solves or extra post-contact smoothing.
            dryBendRate *= dt / (1.0 / 120.0)
        }
        let cap = options.maxBendingCorrection
        if membraneDelta.count != vertexCount { membraneDelta = [Vector2](repeating: .zero, count: vertexCount) }
        for i in 0..<vertexCount { membraneDelta[i] = .zero }
        // One matrix/factorization, two forcing components. The authored local
        // similarity modes are exactly linear at the selected target; they do
        // not inherit the nonlinear membrane Newton step's acceptance fraction.
        var chain: [Int] = [], indexInChain: [Int] = [], dofSlot: [Int] = []
        var rhs: [Double] = [], modeRHS: [Double] = []
        var materialModeDelta: [Vector2] = []
        // Curvature relaxation must not spend the bulk recovery just supplied
        // by shape matching. One signed net-area tangent couples all material
        // rings; holes are not independently locked. Gas and contact still
        // determine compression/expansion outside this bending-only solve.
        var materialAreaGradient = [Vector2](repeating: .zero, count: vertexCount)
        var materialAreaResponse = [Vector2](repeating: .zero, count: vertexCount)
        if numericalConstraintResponseEnabled {
            for i in 0..<vertexCount {
                let chord=workingPositions[nextVertex[i]]-workingPositions[prevVertex[i]]
                materialAreaGradient[i]=Vector2(x:0.5*chord.y,y:-0.5*chord.x)
            }
        }
        swap(&chain, &implicitMembraneScratch.chain)
        swap(&indexInChain, &implicitMembraneScratch.indexInChain)
        swap(&dofSlot, &implicitMembraneScratch.dofSlot)
        swap(&rhs, &implicitMembraneScratch.rhs)
        swap(&modeRHS, &implicitMembraneScratch.modeRHS)
        swap(&materialModeDelta, &implicitMembraneScratch.materialModeDelta)
        defer {
            swap(&chain, &implicitMembraneScratch.chain)
            swap(&indexInChain, &implicitMembraneScratch.indexInChain)
            swap(&dofSlot, &implicitMembraneScratch.dofSlot)
            swap(&rhs, &implicitMembraneScratch.rhs)
            swap(&modeRHS, &implicitMembraneScratch.modeRHS)
            swap(&materialModeDelta, &implicitMembraneScratch.materialModeDelta)
        }
        materialModeDelta.removeAll(keepingCapacity: true)
        materialModeDelta.append(contentsOf: repeatElement(Vector2.zero, count: vertexCount))
        // The authored terminal is one open physical material arc, not a
        // pressure-free hole in the local material operator. Its roots may be
        // body-owned; only its interior belongs to the throat region.
        var mouthModeRun:[Int]=[]
        var mouthModeOwner = -1
        // Both numerical paths already prepare a chamber-authored terminal
        // target. Give that entire arc the same material operator; otherwise
        // reference throat samples are excluded from every body-mode stencil.
        let hasAuthoredMouthTarget = (runtimeBackend == .ownedProduction && hasSelectedDryGasReference) || referenceChamberMouthTargetEnabled
        if numericalConstraintResponseEnabled, hasAuthoredMouthTarget,
           dryBendRate>0,cap>0,let nz=nozzle,regions.indices.contains(nz.regionIndex) {
            let ids=regions[nz.regionIndex].vertexIDs
            if ids.count>=3,ids.first==nz.rootA,ids.last==nz.rootB,
               ids.dropLast().enumerated().allSatisfy({ nextVertex[$0.element]==ids[$0.offset+1] }) {
                mouthModeRun=ids;mouthModeOwner=nz.regionIndex
            }
        }
        let mouthModeVertices=Set(mouthModeRun)
        // Share the fixed material operator with the current numerical reference
        // path. Goals/masses are compared by bits; topology, seam, strides and
        // response rate are keyed below. Pose-dependent RHS and nonlinear rows
        // stay live, and any accepted nonlinear row bypasses the cached factor.
        // Legacy reference response retains its original interleaved assembly.
        let materialInputs: ImplicitMaterialInputs?
        if numericalConstraintResponseEnabled &&
            (runtimeBackend == .ownedProduction || referenceNetVelocityBlendEnabled) {
            var goalBits: [UInt64] = []
            goalBits.reserveCapacity(2 * bendingGoal.count)
            for point in bendingGoal {
                goalBits.append(point.x.bitPattern)
                goalBits.append(point.y.bitPattern)
            }
            materialInputs = ImplicitMaterialInputs(
                goalBits: goalBits,
                massBits: workingMasses.map { $0.bitPattern },
                goalOwners: bendingGoalOwner, edgeOwners: edgeOwner,
                loopOwners: loopOfVertex, loopStarts: loopRanges.map { $0.start },
                loopCounts: loopRanges.map { $0.count },
                throatRegions: regions.map { $0.isThroat }, mouthRun: mouthModeRun,
                mouthOwner: mouthModeOwner, selectedReference: hasSelectedDryGasReference,
                rateBits: dryBendRate.bitPattern, invDt2Bits: invDt2.bitPattern)
            if implicitMaterialCaches.count != loopRanges.count {
                implicitMaterialCaches = Array(repeating: nil, count: loopRanges.count)
            }
        } else { materialInputs = nil }

        for (li, range) in loopRanges.enumerated() {
            let m = range.count
            if m < 4 { continue }
            // 切口：取膜线张力最小的顶点（气嘴或喉道处为0），跨切口的约束整体略去
            var cut = 0
            var worst = Double.infinity
            for k in 0..<m {
                let v = range.start + k
                let f = bendingLineForce[v] + bendingLineStretch[v]
                if f < worst { worst = f; cut = k }
            }
            // Complete only the terminal-bearing ring in this neck candidate;
            // other rings retain their successful existing material response.
            let periodicTerminalRing = !mouthModeRun.isEmpty && mouthModeRun.allSatisfy {
                $0 >= range.start && $0 < range.start + range.count
            }
            // Choose a convenient band seam, not a physical material gap.
            // Owned authored similarity rows wrap this seam below. Legacy
            // nonlinear rows keep their existing open-chain treatment.
            if let root=mouthModeRun.last,
               mouthModeRun.allSatisfy({ $0>=range.start && $0<range.start+range.count }) {
                cut=root-range.start
            }
            // 链上的顺序：cut之后的顶点为链首
            chain.removeAll(keepingCapacity: true)
            for k in 0..<m { chain.append(range.start + (cut + 1 + k) % m) }
            // Only area-KKT uses the reverse map. Ordinary implicit solves do
            // not allocate or fill an index that no following row consumes.
            if withArea {
                indexInChain.removeAll(keepingCapacity: true)
                indexInChain.append(contentsOf: repeatElement(-1, count: vertexCount))
                for (k, v) in chain.enumerated() { indexInChain[v] = k }
            }

            // Body and terminal already share one authored coordinate field.
            // Region ownership is a constitutive boundary, not a bending hinge.
            // Admit only continuous spans crossing this terminal's own roots;
            // unrelated chamber boundaries and separate hole loops stay excluded.
            func authoredMouthJunctionSpan(_ start:Int,_ end:Int)->Bool {
                guard periodicTerminalRing,let nz=nozzle else {return false}
                let bodyOwner=nz.chamberIndex
                guard regions.indices.contains(bodyOwner),!regions[bodyOwner].isThroat else {return false}
                var root=false,bodyEdge=false,mouthEdge=false
                for j in start...end {
                    let v=chain[(j+m)%m],owner=bendingGoalOwner[v]
                    guard owner==bodyOwner || owner==mouthModeOwner else {return false}
                    if v==nz.rootA || v==nz.rootB {root=true}
                    if j<end {
                        let edge=edgeOwner[v]
                        guard edge==bodyOwner || edge==mouthModeOwner else {return false}
                        if edge==bodyOwner {bodyEdge=true}
                        if edge==mouthModeOwner {mouthEdge=true}
                    }
                }
                return root && bodyEdge && mouthEdge
            }

            let n = 2 * m
            // 多尺度跨度（决策97）：与迭代版同一套约束定义，只是一次解到底。
            // 跨度s的约束牵连链上k-s到k+s，标量自由度的最大间距是4s+1，带宽随之定。
            let allStrides = bendingStrides
            let limit = options.implicitMaxStride > 0 ? options.implicitMaxStride : Int.max
            let strides = allStrides.filter { $0 <= limit && 4 * $0 <= m }
            // One local curvature scale for the shared numerical material.
            // Finite-edge tension and authored shape response retain large-scale
            // restoration; keep legacy nonlinear material unchanged.
            let usedStrides = materialInputs != nil ? [1] : (strides.isEmpty ? [1] : strides)
            let perScale = 1.0 / Double(usedStrides.count)
            let maxStride = usedStrides.max() ?? 1
            // Fold only scalar storage, never the physical chain/stencil order.
            // 0,m-1,1,m-2,... makes every ring-neighbor slot distance <= 2.
            // A three-vertex row spans at most 2*maxStride ring edges, hence
            // scalar bandwidth <= 2*(4*maxStride)+1, including x/y coupling.
            // Every physical numerical loop is closed, including hole rings.
            // Terminal ownership still controls only the mouth junction rows.
            let periodicMaterialRing = materialInputs != nil
            let foldedScalarLayout = periodicMaterialRing
            dofSlot.removeAll(keepingCapacity: true)
            for k in 0..<m {
                let slot = !foldedScalarLayout ? k :
                    (k < (m + 1) / 2 ? 2 * k : 2 * (m - 1 - k) + 1)
                dofSlot.append(slot)
            }
            let kd = Swift.min((foldedScalarLayout ? 8 : 4) * maxStride + 1, Swift.max(n - 1, 1))
            var preparedMaterial: ImplicitMaterialCache?
            if let inputs = materialInputs {
                let key = ImplicitMaterialKey(inputs: inputs, loopIndex: li,
                    cut: cut, kd: kd, foldedScalarLayout: foldedScalarLayout, strides: usedStrides)
                // Gas/shape preparation remains live. Only the local bending
                // operator may lag by a small dimensionless material resolution.
                // Compare to the actual cached stencil, never to the previous
                // frame: individually small changes cannot accumulate unchecked.
                func resolvedMaterialOperator(_ cached: ImplicitMaterialCache) -> Bool {
                    guard cached.factor != nil, !cached.stencils.isEmpty,
                          cached.key.sameOperatorParameters(as: key) else { return false }
                    let resolution = 1.0 / 256.0
                    // A previously degenerate authored chord may admit a new
                    // stencil. Its absence is not covered by comparing stored
                    // rows, so preserve that original admission boundary.
                    let oldGoal=cached.key.inputs.goalBits
                    for stride in usedStrides where stride <= 8 && m >= 4*stride {
                        for k in 0..<m {
                            let p=chain[(k-stride+m)%m],q=chain[(k+stride)%m]
                            let oldX=Double(bitPattern:oldGoal[2*q])-Double(bitPattern:oldGoal[2*p])
                            let oldY=Double(bitPattern:oldGoal[2*q+1])-Double(bitPattern:oldGoal[2*p+1])
                            if !(oldX*oldX+oldY*oldY>1e-18),
                               (bendingGoal[q]-bendingGoal[p]).lengthSquared>1e-18 { return false }
                        }
                    }
                    for row in cached.stencils {
                        let g=bendingGoal[row.q]-bendingGoal[row.p],g2=g.lengthSquared
                        if !(g2>1e-18) { return false }
                        let a=bendingGoal[row.i]-bendingGoal[row.p]
                        let u=a.dot(g)/g2,v=g.cross(a)/g2
                        if !u.isFinite || !v.isFinite ||
                           abs(u-row.u)>resolution*max(1,abs(row.u)) ||
                           abs(v-row.v)>resolution*max(1,abs(row.v)) { return false }
                    }
                    return true
                }
                let reusable=implicitMaterialCaches[li].map { cached in
                    cached.key == key || resolvedMaterialOperator(cached)
                } ?? false
                if let cached = implicitMaterialCaches[li], reusable {
                    preparedMaterial = cached
                    fixedMaterialCacheHits += 1
                    if cached.key != key { resolvedMaterialCacheHits += 1 }
                } else {
                    var base = BandedCholesky(n: n, kd: kd)
                    for k in 0..<m {
                        let mass = workingMasses[chain[k]] * invDt2, slot = dofSlot[k]
                        base.addLower(2 * slot, 2 * slot, mass)
                        base.addLower(2 * slot + 1, 2 * slot + 1, mass)
                    }
                    var stencils: [ImplicitMaterialStencil] = []
                    var periodicRows: [ImplicitPeriodicRow] = []
                    var cyclicRowCount = 0
                    var mouth = false
                    @inline(__always)
                    func addPreparedRow(_ stiffness: Double,
                        _ chainA: (Int, Vector2), _ chainB: (Int, Vector2), _ chainC: (Int, Vector2)) {
                        let a = (dofSlot[chainA.0], chainA.1)
                        let b = (dofSlot[chainB.0], chainB.1)
                        let c = (dofSlot[chainC.0], chainC.1)
                        let lo = Swift.min(a.0, Swift.min(b.0, c.0))
                        let hi = Swift.max(a.0, Swift.max(b.0, c.0))
                        if 2 * (hi - lo) + 1 > kd {
                            // Store the WHOLE row outside B; retaining only its
                            // in-band entries would change the material mode.
                            let scale = stiffness.squareRoot()
                            let entries: [(Int, Double)] = [
                                (2*a.0, scale*a.1.x), (2*a.0+1, scale*a.1.y),
                                (2*b.0, scale*b.1.x), (2*b.0+1, scale*b.1.y),
                                (2*c.0, scale*c.1.x), (2*c.0+1, scale*c.1.y)]
                            periodicRows.append(ImplicitPeriodicRow(entries: entries))
                            return
                        }
                        base.addDiagonalBlock(stiffness, a.0, a.1)
                        base.addDiagonalBlock(stiffness, b.0, b.1)
                        base.addCrossBlock(stiffness, a, b)
                        base.addDiagonalBlock(stiffness, c.0, c.1)
                        base.addCrossBlock(stiffness, a, c)
                        base.addCrossBlock(stiffness, b, c)
                    }
                    if dryBendRate > 0 {
                        for stride in usedStrides where stride <= 8 {
                            if range.count < 4 * stride { continue }
                            for k in 0..<m {
                                let start = k - stride, end = k + stride
                                if !periodicMaterialRing && (start < 0 || end >= m) { continue }
                                let kp = (start + m) % m, kq = end % m
                                let i = chain[k], p = chain[kp], q = chain[kq]
                                let owner = bendingGoalOwner[i]
                                let bodyMode = owner >= 0 && !regions[owner].isThroat && (start...end).allSatisfy { j in
                                    let v = chain[(j + m) % m]
                                    return bendingGoalOwner[v] == owner && (j == end || edgeOwner[v] == owner)
                                }
                                let mouthMode = owner == mouthModeOwner && mouthModeOwner >= 0 && (start...end).allSatisfy { j in
                                    let v = chain[(j + m) % m]
                                    return mouthModeVertices.contains(v) && (j == end || edgeOwner[v] == mouthModeOwner)
                                }
                                let g = bendingGoal[q] - bendingGoal[p], g2 = g.lengthSquared
                                let junctionMode=authoredMouthJunctionSpan(start,end)
                                if !(bodyMode || mouthMode || junctionMode) || !(g2 > 1e-18) { continue }
                                let a = bendingGoal[i] - bendingGoal[p]
                                let u = a.dot(g) / g2, v = g.cross(a) / g2
                                // Preserve the successful material/mouth response's existing
                                // two-term effective compliance. Its source's line-start
                                // `+(u*u+v*v)/mass[q]` was a separate unused unary expression;
                                // including q only in this cache silently softened the modes.
                                let effectiveModeInverseMass = 1 / workingMasses[i] + ((1-u)*(1-u)+v*v) / workingMasses[p]
                                let stiffness = dryBendRate * invDt2 / effectiveModeInverseMass
                                if mouthMode { mouth = true }
                                // Match the original preserveMode row guard,
                                // including its treatment of zero stiffness.
                                if stiffness <= 0 { continue }
                                if start < 0 || end >= m { cyclicRowCount += 2 }
                                let px = Vector2(x: u-1, y: -v), qx = Vector2(x: -u, y: v)
                                let py = Vector2(x: v, y: u-1), qy = Vector2(x: -v, y: -u)
                                addPreparedRow(stiffness, (k, Vector2(x: 1, y: 0)), (kp, px), (kq, qx))
                                addPreparedRow(stiffness, (k, Vector2(x: 0, y: 1)), (kp, py), (kq, qy))
                                stencils.append(ImplicitMaterialStencil(i: i, p: p, q: q,
                                    k: dofSlot[k], kp: dofSlot[kp], kq: dofSlot[kq], u: u, v: v, stiffness: stiffness,
                                    px: px, qx: qx, py: py, qy: qy, mouth: mouthMode))
                                if mouthMode { mouth = true }
                            }
                        }
                    }
                    let cached = ImplicitMaterialCache(key: key, base: base,
                        stencils: stencils, hasMouthModes: mouth,
                        periodicRows: periodicRows, cyclicMaterialRowCount: cyclicRowCount,
                        factor: nil, periodicCorrection: nil)
                    implicitMaterialCaches[li] = cached
                    preparedMaterial = cached
                }
            }
            if implicitMaterialCacheObservationEnabled {
                var loops=numericalCurvatureYieldObservation["operatorLoops"] as? [[String:Any]] ?? []
                var record:[String:Any]=["loop":li,"preparedOperatorAvailable":preparedMaterial != nil]
                if let prepared=preparedMaterial {
                    let bits=prepared.key.inputs.goalBits
                    record["targetMatchesCurrentYieldedGoal"] = materialInputs.map {bits == $0.goalBits} ?? false
                    record["stencilCount"]=prepared.stencils.count
                    if let corners=numericalCurvatureYieldObservation["strongestConcaveCorners"] as? [[String:Any]] {
                        record["operatorCorners"]=corners.compactMap { corner -> [String:Any]? in
                            guard let i=corner["vertex"] as? Int,i>=range.start,i<range.start+range.count,
                                  let ids=corner["indices"] as? [Int] else {return nil}
                            return ["vertex":i,"operatorGoal":ids.map {
                                [Double(bitPattern:bits[2*$0]),Double(bitPattern:bits[2*$0+1])]
                            }]
                        }
                    }
                }
                loops.append(record);numericalCurvatureYieldObservation["operatorLoops"]=loops
            }
            // Copy-on-write detaches this unfactorized base on its first live
            // nonlinear write. Current nonlinear rows always assemble live;
            // any accepted nonlinear row requires a fresh full factorization.
            var A = preparedMaterial?.base ?? BandedCholesky(n: n, kd: kd)
            rhs.removeAll(keepingCapacity: true)
            rhs.append(contentsOf: repeatElement(0, count: n))
            modeRHS.removeAll(keepingCapacity: true)
            modeRHS.append(contentsOf: repeatElement(0, count: n))
            var hasMaterialModes=false
            var hasMouthModes=false
            var hasNonlinearRows=false
            if let prepared = preparedMaterial {
                cyclicMaterialRows += prepared.cyclicMaterialRowCount
                periodicBorderRows += prepared.periodicRows.count
                hasMaterialModes = !prepared.stencils.isEmpty
                hasMouthModes = prepared.hasMouthModes
                assembledRows += 2 * prepared.stencils.count
                for stencil in prepared.stencils {
                    let chord = workingPositions[stencil.q] - workingPositions[stencil.p]
                    let goal = workingPositions[stencil.p] + chord * stencil.u
                        + Vector2(x: -chord.y, y: chord.x) * stencil.v
                    let residual = workingPositions[stencil.i] - goal
                    @inline(__always)
                    func addModeRHS(_ violation: Double, _ entry: (Int, Vector2)) {
                        let x = 2 * entry.0, g = entry.1
                        modeRHS[x] -= stencil.stiffness * violation * g.x
                        modeRHS[x + 1] -= stencil.stiffness * violation * g.y
                    }
                    addModeRHS(residual.x, (stencil.k, Vector2(x: 1, y: 0)))
                    addModeRHS(residual.x, (stencil.kp, stencil.px))
                    addModeRHS(residual.x, (stencil.kq, stencil.qx))
                    addModeRHS(residual.y, (stencil.k, Vector2(x: 0, y: 1)))
                    addModeRHS(residual.y, (stencil.kp, stencil.py))
                    addModeRHS(residual.y, (stencil.kq, stencil.qy))
                }
            } else {
                for k in 0..<m {
                    let v = chain[k]
                    let mass = workingMasses[v] * invDt2, slot = dofSlot[k]
                    A.addLower(2 * slot, 2 * slot, mass)
                    A.addLower(2 * slot + 1, 2 * slot + 1, mass)
                }
            }

            /// A membrane row has exactly two or three distinct chain vertices.
            /// Fixed gradient blocks preserve the scalar products and RHS order
            /// without allocating entries and flattened scalar Arrays per row.
            @inline(__always)
            func addConstraint(_ stiffness: Double, _ violation: Double,
                _ chainA: (Int, Vector2), _ chainB: (Int, Vector2), _ chainC: (Int, Vector2)? = nil,
                preserveMode: Bool = false) {
                if stiffness <= 0 || (violation == 0 && !preserveMode) { return }
                let a = (dofSlot[chainA.0], chainA.1)
                let b = (dofSlot[chainB.0], chainB.1)
                let c = chainC.map { (dofSlot[$0.0], $0.1) }
                assembledRows += 1
                if !preserveMode { hasNonlinearRows = true }
                @inline(__always)
                func addEntry(_ entry: (Int, Vector2)) {
                    let x = 2 * entry.0, g = entry.1
                    if preserveMode {
                        modeRHS[x] -= stiffness * violation * g.x
                        modeRHS[x + 1] -= stiffness * violation * g.y
                    } else {
                        rhs[x] -= stiffness * violation * g.x
                        rhs[x + 1] -= stiffness * violation * g.y
                    }
                    A.addDiagonalBlock(stiffness, entry.0, g)
                }
                if preserveMode { hasMaterialModes = true }
                addEntry(a)
                addEntry(b)
                A.addCrossBlock(stiffness, a, b)
                if let c = c {
                    addEntry(c)
                    A.addCrossBlock(stiffness, a, c)
                    A.addCrossBlock(stiffness, b, c)
                }
            }

            // All current numerical contours already use authored finite-edge
            // tension and shape response, regardless of asset/backend ownership.
            // Their prepared 2D material modes own this implicit curvature solve;
            // a second live-chord pressure Hessian can lock a folded contour and
            // suppress those same modes. Legacy/no-mode loops keep their rows.
            let authoredMaterialOwnsContour = numericalConstraintResponseEnabled && hasMaterialModes
            for stride in usedStrides {
                if authoredMaterialOwnsContour {continue}
                if range.count < 4 * stride { continue }
                for k in 0..<m {
                    // 跨切口的约束整体略去：切口取在膜刚度最低处（通常是气嘴）
                    let kp = k - stride, kq = k + stride
                    if kp < 0 || kq >= m { continue }
                    let i = chain[k], p = chain[kp], q = chain[kq]
                    // Current author-local similarity coordinates survive
                    // arbitrary translation/rotation/uniform stretch, but not a
                    // material sample escaping along a folded-back chord. Use
                    // both vector components, including when the live chord is
                    // collapsed. No live-normal division or compressed-edge
                    // expansion. 1/2/4/8 is the current local mode candidate,
                    // not a user-specified scale or a new global rigid template.
                    if preparedMaterial == nil, dryBendRate > 0, stride <= 8 {
                        let owner=bendingGoalOwner[i]
                        let bodyMode=owner >= 0 && !regions[owner].isThroat && (kp...kq).allSatisfy { j in
                            let v=chain[j]
                            return bendingGoalOwner[v]==owner && (j==kq || edgeOwner[v]==owner)
                        }
                        let mouthMode=owner==mouthModeOwner && mouthModeOwner>=0 && (kp...kq).allSatisfy { j in
                            let v=chain[j]
                            return mouthModeVertices.contains(v) && (j==kq || edgeOwner[v]==mouthModeOwner)
                        }
                        let coherent=bodyMode || mouthMode || authoredMouthJunctionSpan(kp,kq)
                        let g=bendingGoal[q]-bendingGoal[p],g2=g.lengthSquared
                        if coherent,g2>1e-18 {
                            if mouthMode {hasMouthModes=true}
                            let a=bendingGoal[i]-bendingGoal[p]
                            let u=a.dot(g)/g2,v=g.cross(a)/g2
                            let chord=workingPositions[q]-workingPositions[p]
                            let goal=workingPositions[p]+chord*u+Vector2(x:-chord.y,y:chord.x)*v
                            let residual=workingPositions[i]-goal
                            let inverseMass=1/workingMasses[i]+((1-u)*(1-u)+v*v)/workingMasses[p]
                                +(u*u+v*v)/workingMasses[q]
                            // Each mode has finite mass-balanced compliance;
                            // the shared matrix, not row-count averaging or a
                            // sequence of point writes, resolves overlaps.
                            let stiffness=dryBendRate*invDt2/inverseMass
                            addConstraint(stiffness,residual.x,(k,Vector2(x:1,y:0)),
                                (kp,Vector2(x:u-1,y:-v)),(kq,Vector2(x:-u,y:v)),preserveMode:true)
                            addConstraint(stiffness,residual.y,(k,Vector2(x:0,y:1)),
                                (kp,Vector2(x:v,y:u-1)),(kq,Vector2(x:-v,y:-u)),preserveMode:true)
                        }
                    }
                    // Keep the old owner restriction on nonlinear membrane
                    // rows only; it must not discard the author-coherent modes.
                    if !hasCoherentBendingSpan(i,stride:stride) {continue}
                    let reliability = bendingSpanWeight(i, stride: stride)
                    // 跨度内取一致的σ（决策97）：约束的目标按σ缩放，而跨度两端可能属于σ不同的区域，
                    // 只用中心顶点的σ时目标本身不自洽。迭代版每子步只收敛一部分、这份不自洽被摊掉；
                    // 隐式解一次解到底会把它变成常驻内应力（多扇区形状密排时边λ由5.8涨到17.1，单腔圆形没有这个问题）。
                    let sigma = bendingScale[i]
                    let l1 = workingPositions[i].distance(to: workingPositions[p])
                    let l2 = workingPositions[q].distance(to: workingPositions[i])
                    if l1 < 1e-9 || l2 < 1e-9 { continue }
                    let chord = workingPositions[q] - workingPositions[p]
                    let lc = chord.length
                    if lc < 1e-9 { continue }
                    let t = chord * (1.0 / lc)
                    let nrm = Vector2(x: t.y, y: -t.x)
                    let gChord = bendingGoal[q] - bendingGoal[p]
                    let gl = gChord.length
                    if gl < 1e-9 { continue }
                    let band = (1.0 - reliability) * options.membraneDeadBand * gl * sigma
                    // 1) 矢高（弯曲）
                    let gt = gChord * (1.0 / gl)
                    let gn = Vector2(x: gt.y, y: -gt.x)
                    let gm = (bendingGoal[p] + bendingGoal[q]) * 0.5
                    let mid = (workingPositions[p] + workingPositions[q]) * 0.5
                    let c = deadBand((workingPositions[i] - mid).dot(nrm) - (bendingGoal[i] - gm).dot(gn) * sigma, band)
                    let f = bendingLineForce[i] * perScale
                    if f > 0 {
                        addConstraint(f * (1.0 / l1 + 1.0 / l2), c, (k, nrm), (kp, nrm * -0.5), (kq, nrm * -0.5))
                    }
                    // 2) 跨度弦长（只抗拉）
                    let stretch = bendingLineStretch[i] * perScale
                    let restArc = arcLength(restArcPrefix, loopRestLength, from: p, to: q, in: li)
                    let cc = Swift.max(deadBand(lc - gl * sigma, band), 0.0)
                    if stretch > 0 && restArc > 1e-9 {
                        addConstraint(stretch / restArc, cc, (kq, t), (kp, t * -1))
                    }
                }
            }

            // 腔面积的硬约束行（决策97）：与膜约束放进同一个KKT系统一起解。
            // 单独解时两者互不知情，隐式解把边长与曲率解到「目标形状×σ」、腔面积约束又在同一子步把面积拉回A_eq，
            // 最小二乘的折中表现为凹坑边缘常驻内应力并折叠成锯齿（决策80的阻塞点，实测20 N内陷62.95 mm）。
            // 面积约束的梯度是一行稠密项：解Az = g再按Schur补定乘子，每个腔只多一次回代。
            var areaGradients: [[Double]] = []
            var areaViolations: [Double] = []
            if withArea {
                for region in regions where !region.isThroat {
                    guard let aTarget = region.targetArea else { continue }
                    let ids = region.vertexIDs
                    guard ids.count >= 3 else { continue }
                    // 只接手整条边界都落在本链上的腔；跨环的腔仍由原来的投影负责
                    var chainIdx = [Int]()
                    chainIdx.reserveCapacity(ids.count)
                    var inThisChain = true
                    for v in ids {
                        guard indexInChain.indices.contains(v), indexInChain[v] >= 0 else {
                            inThisChain = false; break
                        }
                        chainIdx.append(indexInChain[v])
                    }
                    guard inThisChain else { continue }
                    let areaNow = region.signedBoundaryArea(in: workingPositions)
                    let c = areaNow - aTarget
                    // 与`projectGasArea`同一跳过口径：已放空且还在胀大时不拉
                    if c > 0 && aTarget <= selectedShapeMinimum(region) * (1.0 + 1e-5) { continue }
                    let boundaryGradient=region.boundaryAreaGradient(in:workingPositions)
                    var g = [Double](repeating: 0, count: n)
                    for idx in 0..<ids.count {
                        let k = dofSlot[chainIdx[idx]],gradient=boundaryGradient[ids[idx]]
                        g[2 * k] += gradient.x
                        g[2 * k + 1] += gradient.y
                    }
                    areaGradients.append(g)
                    areaViolations.append(c)
                }
            }

            if let prepared = preparedMaterial, !hasNonlinearRows, let factor = prepared.factor {
                // Same exact fixed coefficient identity, with no accepted live
                // nonlinear row. Only residual/RHS and geometry are current.
                A = factor
                fixedFactorCacheHits += 1
            } else {
                if !A.factorize() {failedLoops += 1;continue}
                if var prepared = preparedMaterial, !hasNonlinearRows {
                    prepared.factor = A
                    implicitMaterialCaches[li] = prepared
                }
            }
            if preparedMaterial != nil && hasNonlinearRows { fixedMaterialNonlinearLoops += 1 }
            let periodicCorrection: ImplicitPeriodicCorrection?
            if let prepared = preparedMaterial, !prepared.periodicRows.isEmpty {
                if !hasNonlinearRows, let cached = prepared.periodicCorrection {
                    periodicCorrection = cached
                    periodicFactorHits += 1
                } else if let correction = ImplicitPeriodicCorrection.prepare(
                    rows: prepared.periodicRows, baseFactor: A) {
                    periodicCorrection = correction
                    if !hasNonlinearRows, var cached = implicitMaterialCaches[li] {
                        cached.periodicCorrection = correction
                        implicitMaterialCaches[li] = cached
                    }
                } else {
                    failedLoops += 1
                    continue
                }
            } else { periodicCorrection = nil }
            guard A.solve(&rhs) else { failedLoops += 1; continue }
            if hasMaterialModes, !A.solve(&modeRHS) { failedLoops += 1; continue }
            if hasNonlinearRows, let periodicCorrection, !periodicCorrection.correct(&rhs) {
                failedLoops += 1; continue
            }
            if hasMaterialModes, let periodicCorrection, !periodicCorrection.correct(&modeRHS) {
                failedLoops += 1; continue
            }
            if !areaGradients.isEmpty {
                // KKT：Aδ + Gλ = rhs，Gᵀδ = -C  →  δ = y - Σλ_r z_r，S λ = Gᵀy + C，S_rs = g_rᵀz_s
                var zs: [[Double]] = []
                zs.reserveCapacity(areaGradients.count)
                for g in areaGradients {
                    var z = g
                    guard A.solve(&z), periodicCorrection?.correct(&z) != false else { break }
                    zs.append(z)
                }
                guard zs.count == areaGradients.count else { failedLoops += 1; continue }
                let r = areaGradients.count
                var schur = [Double](repeating: 0, count: r * r)
                var b = [Double](repeating: 0, count: r)
                for i in 0..<r {
                    var gy = 0.0
                    for k in 0..<n { gy += areaGradients[i][k] * rhs[k] }
                    b[i] = gy + areaViolations[i]
                    for j in 0..<r {
                        var v = 0.0
                        for k in 0..<n { v += areaGradients[i][k] * zs[j][k] }
                        schur[i * r + j] = v
                    }
                }
                if let lambda = SoftBalloon.solveDense(&schur, &b, r) {
                    for i in 0..<r where lambda[i] != 0 {
                        let l = lambda[i]
                        for k in 0..<n { rhs[k] -= l * zs[i][k] }
                    }
                }
            }
            // Reuse this same factor (including its periodic correction) for
            // the one body-wide scalar Schur direction. This is a constrained
            // material solve, not a second geometry projection or area target.
            if numericalConstraintResponseEnabled, hasMaterialModes, !hasNonlinearRows {
                var areaResponse=[Double](repeating:0,count:n)
                for k in 0..<m {
                    let slot=dofSlot[k],g=materialAreaGradient[chain[k]]
                    areaResponse[2*slot]=g.x;areaResponse[2*slot+1]=g.y
                }
                if A.solve(&areaResponse), periodicCorrection?.correct(&areaResponse) != false,
                   areaResponse.allSatisfy({$0.isFinite}) {
                    for k in 0..<m {
                        let slot=dofSlot[k]
                        materialAreaResponse[chain[k]]=Vector2(x:areaResponse[2*slot],y:areaResponse[2*slot+1])
                    }
                }
            }
            solvedLoops += 1
            if hasMouthModes,modeRHS.allSatisfy({$0.isFinite}) {
                authoredMouthMaterialModeApplied=true
            }
            for k in 0..<m {
                let slot = dofSlot[k]
                var d = Vector2(x: rhs[2 * slot], y: rhs[2 * slot + 1])
                if !d.x.isFinite || !d.y.isFinite { d = .zero }
                membraneDelta[chain[k]] = d
                if hasMaterialModes {
                    let mode=Vector2(x:modeRHS[2*slot],y:modeRHS[2*slot+1])
                    if mode.x.isFinite && mode.y.isFinite {materialModeDelta[chain[k]]=mode}
                }
            }
        }

        // g^T(delta - A^-1 g lambda)=0, summed across outer and hole
        // rings with their existing orientation. Only curvature's first-order
        // area change is removed; this neither enforces exact area nor drives
        // the gas equilibrium. Existing caps/wall response remain unchanged.
        if numericalConstraintResponseEnabled {
            var areaChange=0.0,areaCompliance=0.0
            for i in 0..<vertexCount {
                areaChange += materialAreaGradient[i].dot(materialModeDelta[i])
                areaCompliance += materialAreaGradient[i].dot(materialAreaResponse[i])
            }
            if areaCompliance>0,areaCompliance.isFinite,areaChange.isFinite {
                let multiplier=areaChange/areaCompliance
                if multiplier.isFinite {
                    for i in 0..<vertexCount {materialModeDelta[i] -= materialAreaResponse[i]*multiplier}
                }
            }
        }

        // 逐顶点限幅：整体等比缩放会让单个失控顶点把整块修正throttle掉（实测按压刚度因此softer 40倍）。
        // 限幅破坏的动量由紧接着的刚体分量清零补回。
        if cap.isFinite {
            for i in 0..<vertexCount {
                let mag = membraneDelta[i].length
                if mag > cap { membraneDelta[i] *= cap / mag }
            }
        }
        let transport = options.membraneTransport
        // 欠松弛：一步走满牛顿步在瞬态会过冲成折叠（凹坑边缘交错成锯齿、边长到目标的1.6倍并卡住，本机实测）。
        // 定点x* = F/k与松弛系数无关，只影响收敛速度，因此不损失刚度。
        let response=numericalConstraintResponseEnabled ? referenceConstraintResponse(dt:dt):1.0
        let relax = Swift.max(Swift.min(options.membraneRelax * 2.0, 1.0), 0.05)*response
        for i in 0..<vertexCount {
            // Keep the original nonlinear cap/relax exactly on its component.
            // The local mode still has finite mass regularization and the same
            // displacement cap, but no second Newton under-relaxation. Its K
            // and inertia retain their existing scaling. Numerical modes
            // normalize K/M by elapsed dt above for both construction backends;
            // legacy non-numerical modes retain their per-substep response.
            var mode=materialModeDelta[i]
            if cap.isFinite,mode.length>cap {mode *= cap/mode.length}
            membraneDelta[i]=membraneDelta[i]*relax+mode
        }
        removeRigidComponent(&membraneDelta)
        for i in 0..<vertexCount where membraneDelta[i] != .zero {
            let d = staticWallFeasibleDisplacement(vertex:i,from:workingPositions[i],delta:membraneDelta[i])
            workingPositions[i] += d
            if transport > 0 { workingPreviousPositions[i] += d * transport }
        }
        if implicitMaterialCacheObservationEnabled, materialInputs != nil {
            var cacheRow: [String: Any] = ["event": "r141-implicit-material-cache",
                "backend": runtimeBackend == .ownedProduction ? "ownedProduction" : "reference",
                "revision": provenanceRevision, "loops": solvedLoops,
                "materialHits": fixedMaterialCacheHits, "factorHits": fixedFactorCacheHits,
                "resolvedMaterialHits": resolvedMaterialCacheHits,
                "cyclicMaterialRows":cyclicMaterialRows,"periodicBorderRows":periodicBorderRows,
                "periodicFactorHits":periodicFactorHits,
                "nonlinearLoops": fixedMaterialNonlinearLoops, "failedLoops": failedLoops]
            var yieldObservation=numericalCurvatureYieldObservation
            if let corners=yieldObservation["strongestConcaveCorners"] as? [[String:Any]] {
                yieldObservation["strongestConcaveCorners"]=corners.map { corner -> [String:Any] in
                    var result=corner
                    if let ids=corner["indices"] as? [Int] {
                        result["implicitExit"]=ids.map {[workingPositions[$0].x,workingPositions[$0].y]}
                    }
                    return result
                }
            }
            cacheRow["curvatureYield"]=yieldObservation
            if let data = try? JSONSerialization.data(withJSONObject: cacheRow, options: [.sortedKeys]) {
                FileHandle.standardError.write(data); FileHandle.standardError.write(Data([10]))
            }
        }
        if regionBendingStageEnabled {
            referencePredictionAccounting["implicitMembrane"]=["solvedLoops":solvedLoops,
                "factorizationFailedLoops":failedLoops,"assembledRows":assembledRows,"withHardArea":withArea,
                "fixedMaterialCacheHits":fixedMaterialCacheHits,"fixedFactorCacheHits":fixedFactorCacheHits,
                "fixedMaterialNonlinearLoops":fixedMaterialNonlinearLoops,
                "wholeStepResponse":response,"appliedRelax":relax,
                "maximumMovementM":zip(workingPositions,implicitEntry).map{($0-$1).length}.max() ?? 0]
        }
    }

    /// 小规模稠密线性方程组（腔数量级，通常1到6）：带部分主元的高斯消元。原地修改，返回nil表示奇异。
    static func solveDense(_ a: inout [Double], _ b: inout [Double], _ n: Int) -> [Double]? {
        for col in 0..<n {
            var pivot = col
            var best = abs(a[col * n + col])
            for row in (col + 1)..<n where abs(a[row * n + col]) > best {
                best = abs(a[row * n + col]); pivot = row
            }
            if best < 1e-18 { return nil }
            if pivot != col {
                for k in 0..<n { a.swapAt(col * n + k, pivot * n + k) }
                b.swapAt(col, pivot)
            }
            let d = a[col * n + col]
            for row in (col + 1)..<n {
                let f = a[row * n + col] / d
                if f == 0 { continue }
                for k in col..<n { a[row * n + k] -= f * a[col * n + k] }
                b[row] -= f * b[col]
            }
        }
        var x = [Double](repeating: 0, count: n)
        for row in stride(from: n - 1, through: 0, by: -1) {
            var v = b[row]
            for k in (row + 1)..<n { v -= a[row * n + k] * x[k] }
            let d = a[row * n + row]
            if abs(d) < 1e-18 { return nil }
            x[row] = v / d
            if !x[row].isFinite { return nil }
        }
        return x
    }

    /// 环上从a到b（沿nextVertex方向）的弧长，由前缀和取。
    @inline(__always)
    func arcLength(_ prefix: [Double], _ total: [Double], from a: Int, to b: Int, in loop: Int) -> Double {
        let range = loopRanges[loop]
        var d = prefix[b] - prefix[a]
        if b - range.start < a - range.start { d += total[loop] }
        return d
    }

    /// 弯曲与跨度约束每子步的准备：逐区域的目标形状、缩放比σ、膜线张力F = 2T(λ_eq)·D与拉伸模量2T'(λ_eq)·D。
    func prepareBending(options: SolverOptions, preservingSelectedTargets: Bool = false, demandOnly: Bool = false) {
        if !preservingSelectedTargets && !materialPassUsesPreparedSelectedTargets {
            if repairSelectedLoopWinding(dt: nil) { updateRegionGeometry() }
            do { try prepareSelectedBodyTarget(env: selectedDryEnvironment, options: options) }
            catch {
                let bodyIndex = dryReferenceInstallation?.bodyIndex ?? 0
                let cycles = regions.indices.contains(bodyIndex) ? (regions[bodyIndex].boundaryDomain?.cycles ?? []) : []
                func loopAreas(_ points: [Vector2]) -> [Double] {
                    cycles.map { ids in
                        guard let first = ids.first, ids.allSatisfy({ points.indices.contains($0) }) else { return .nan }
                        let origin = points[first]; var area = 0.0
                        for k in ids.indices { area += (points[ids[k]]-origin).cross(points[ids[(k+1)%ids.count]]-origin)*0.5 }
                        return area
                    }
                }
                let authored = localNeckKeyframes.map { loopAreas($0.deflated) } ?? []
                let detail = "selected_dry_membrane_target underlying=\(error) liveAreas=\(loopAreas(workingPositions)) epochAreas=\(loopAreas(selfCCDStartPositions)) authoredAreas=\(authored)"
                abortSelectedGasReference(NSError(domain: detail, code: 1)); return
            }
        }
        if bendingGoal.count != vertexCount {
            bendingGoal = restPositions
            bendingLineForce = [Double](repeating: 0, count: vertexCount)
            bendingLineStretch = [Double](repeating: 0, count: vertexCount)
            bendingScale = [Double](repeating: 1, count: vertexCount)
            bendingDelta = [Vector2](repeating: .zero, count: vertexCount)
            restArcPrefix = [Double](repeating: 0, count: vertexCount)
            loopRestLength = [Double](repeating: 0, count: loopRanges.count)
        }
        if bendingRegionForce.count != regions.count {
            bendingRegionForce = [Double](repeating: 0, count: regions.count)
            bendingRegionStretch = [Double](repeating: 0, count: regions.count)
            bendingRegionScale = [Double](repeating: 1, count: regions.count)
        }
        if bendingGoalOwner.count != vertexCount {
            bendingGoalOwner=Array(repeating:-1,count:vertexCount)
            for (ci,region) in regions.enumerated() {
                for vertex in region.vertexIDs {
                    let old=bendingGoalOwner[vertex]
                    if old<0 || (regions[old].isThroat && !region.isThroat) {bendingGoalOwner[vertex]=ci}
                }
            }
        }
        let reusePreparedGoals = bendingTargetReusePassActive && bendingTargetsPreparedInPass
        // 环形扇区共用整环的形态参数（与形状匹配同口径，决策47）
        var tubeSKeySum = 0.0, tubeRestSum = 0.0
        if !reusePreparedGoals, let kf = keyframeSet {
            for (ci, region) in regions.enumerated() where region.volumeModel == .tube {
                guard ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 else { continue }
                let aGoal = max(region.targetArea ?? region.area, region.deflatedArea)
                tubeSKeySum += KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: aGoal) * restAreas[ci]
                tubeRestSum += restAreas[ci]
            }
        }
        if numericalConstraintResponseEnabled && !reusePreparedGoals {
            referenceShapeEdgeTargets=Array(repeating:0,count:vertexCount)
        }
        for (ci, region) in regions.enumerated() {
            let aT = max(region.targetArea ?? region.area, selectedShapeMinimum(region))
            if !demandOnly {
            var lam = 1.0
            if region.isThroat || region.volumeModel == .tube {
                lam = (aT / max(region.deflatedArea, 1e-12)).squareRoot()
            } else if region.hasSelectedDryGasReference {
                guard let target = r141MaterialScalarDemand(region) else { abortSelectedGasReference(SelectedDryReferenceFailure.missingGeometry); return }
                lam = target.bodyLambda
            } else if referenceNetVelocityBlendEnabled {
                lam=(aT/max(region.deflatedArea,1e-12)).squareRoot()
            } else if region.perimeter0 > 0 && region.area > 0 {
                lam = region.perimeter * (aT / region.area).squareRoot() / region.perimeter0
            }
            lam = referenceNetVelocityBlendEnabled ? max(lam,1):min(max(lam,1),law.lambdaMax)
            let material=referenceNetVelocityBlendEnabled ? referenceMaterialResponse(lam):(law.tension(lam),law.tensionSlope(at:lam))
            let tension = material.0 * options.tensionScale * region.thicknessScale
            let slope = material.1 * options.tensionScale * region.thicknessScale
            let depth = region.depth()
            // 接近放空时淡出：球皮此时是皱的，2D剪影上的跨度与曲率不再由它决定（真实气球放空后瘪成一团、不保持轮廓）。
            // 不淡出时放空过程会被硬拽向未充气关键形态，bunny单帧位移到0.5 m并且再也充不回去（本机实测）。
            let span = max(region.standardArea * SoftBalloon.slackAreaFraction - selectedSlackMinimum(region), 1e-12)
            var slack = min(max((region.targetArea ?? region.area) - selectedSlackMinimum(region), 0.0) / span, 1.0)
            slack = slack * slack * (3.0 - 2.0 * slack)  // smoothstep：线性淡入在跨过阈值时仍会有一下拽动
            bendingRegionForce[ci] = 2.0 * tension * depth * options.membraneBendingScale * slack
            bendingRegionStretch[ci] = 2.0 * slope * depth * options.membraneBendingScale * slack
            if bendingRegionSlack.count != regions.count { bendingRegionSlack = [Double](repeating: 1, count: regions.count) }
            bendingRegionSlack[ci] = slack
            }
            // Keep force/stretch current after shape changed area/perimeter;
            // only the same authored target construction is redundant here.
            if reusePreparedGoals { continue }
            var regionGoal=bendingGoal
            let selected: SelectedReferenceGoal?
            do { selected = try selectedGoal(ci) } catch { abortSelectedGasReference(error); return }
            if let selected {
                for v in region.vertexIDs { regionGoal[v] = selected.points[v] }
            } else if let kf = keyframeSet, ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 {
                let sk = region.volumeModel == .tube && tubeRestSum > 0
                    ? tubeSKeySum / tubeRestSum
                    : KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: aT)
                for v in region.vertexIDs { regionGoal[v] = kf.position(v, s: sk) }
            } else {
                for v in region.vertexIDs { regionGoal[v] = restPositions[v] }
            }
            // 缩放比σ：把目标形状等比缩放到目标面积。目标形状与σ都与当前多边形的凹凸无关，
            // 这正是Q44要修的关键：逐边均匀化的λ_eq跟着当前周长走，凹陷与整环变长都不花代价。
            for vertex in region.vertexIDs {
                if hasSelectedDryGasReference || bendingGoalOwner[vertex]==ci {bendingGoal[vertex]=regionGoal[vertex]}
            }
            let aGoal = abs(PolygonMath.signedArea(of: regionGoal, indices: region.vertexIDs))
            bendingRegionScale[ci] = ((numericalConstraintResponseEnabled && hasSelectedDryGasReference) || (referenceNetVelocityBlendEnabled && keyframeSet != nil)) ? 1.0:(aGoal > 1e-12 ? (aT/aGoal).squareRoot():1.0)
            if numericalConstraintResponseEnabled {
                for edge in region.edgeIDs where edgeOwner[edge]==ci {
                    referenceShapeEdgeTargets[edge]=regionGoal[edge].distance(to:regionGoal[nextVertex[edge]])*bendingRegionScale[ci]
                }
            }
        }
        if !reusePreparedGoals {
        if referenceChamberMouthTargetEnabled,let nz=nozzle {
            let ci=nz.chamberIndex,region=regions[ci]
            let aT=max(region.targetArea ?? region.area,region.deflatedArea)
            var sk=0.0,scale=1.0
            let keyed=keyframeSet != nil && ci<keyframeSet!.areaTables.count && keyframeSet!.areaTables[ci].count>=2
            if keyed {
                sk=region.volumeModel == .tube && tubeRestSum>0 ? tubeSKeySum/tubeRestSum:
                    KeyframeSet.shapeParameter(table:keyframeSet!.areaTables[ci],area:aT)
            } else {scale=(aT/max(restAreas[ci],1e-12)).squareRoot()}
            func authored(_ v:Int)->Vector2 {keyed ? keyframeSet!.position(v,s:sk):restPositions[v]*scale}
            for v in regions[nz.regionIndex].vertexIDs {bendingGoal[v]=authored(v)}
            bendingRegionScale[nz.regionIndex]=1
            for e in regions[nz.regionIndex].edgeIDs where edgeOwner[e]==nz.regionIndex {
                referenceShapeEdgeTargets[e]=authored(e).distance(to:authored(nextVertex[e]))
            }
        }
        do { if let selected = try selectedComposedGoal() { bendingGoal = selected } }
        catch { abortSelectedGasReference(error); return }
        for (li, range) in loopRanges.enumerated() {
            var accRest = 0.0
            for k in 0..<range.count {
                let v = range.start + k
                restArcPrefix[v] = accRest
                accRest += restEdgeLengths[v]
            }
            loopRestLength[li] = accRest
        }
        }
        if demandOnly {
            // Retain the existing selected local-length validity checks without
            // evaluating unused force, slope, depth and vertex span fields.
            for edge in localNeckRestLengths.keys {
                _ = localNeckTargetLength(edge:edge)
                guard provenanceFailureReason == nil else { return }
            }
            if bendingTargetReusePassActive { bendingTargetsPreparedInPass = true }
            return
        }
        // Constitutive data belong to edges. Each query already returns both
        // force and stretch at this same live pose; compute it once, then share
        // that pair between the edge's two endpoint reductions below. This is
        // one preparation-local field, not a cross-frame material cache.
        var localEdgeMaterial = [(force: Double, stretch: Double)?](repeating: nil, count: vertexCount)
        // An edge without local neck material yields nil with no side effect, so
        // only marked edges are queried; the failure check keeps its outcome (once
        // up front, then after every query that could set it).
        var localEdge = [Bool](repeating: false, count: vertexCount)
        for edge in localNeckRestLengths.keys where edge >= 0 && edge < vertexCount { localEdge[edge] = true }
        if vertexCount > 0 { guard provenanceFailureReason == nil else { return } }
        for edge in 0..<vertexCount where localEdge[edge] {
            localEdgeMaterial[edge] = localNeckConstitutive(edge: edge, options: options)
            guard provenanceFailureReason == nil else { return }
        }
        // Nothing in this loop can record a provenance failure or change the
        // installation, so its per-vertex failure checks reduce to this one.
        if vertexCount > 0 { guard provenanceFailureReason == nil else { return } }
        let selectedReference = hasSelectedDryGasReference
        for i in 0..<vertexCount {
            let a = edgeOwner[prevVertex[i]]
            let b = edgeOwner[i]
            var fa = a >= 0 && !regions[a].isThroat ? bendingRegionForce[a] : 0.0
            var fb = b >= 0 && !regions[b].isThroat ? bendingRegionForce[b] : 0.0
            // 交界处取较弱的一侧（薄的一侧决定局部抗弯与抗拉）；交界淡出按跨度在投影时另乘
            if let value = localEdgeMaterial[prevVertex[i]] { fa = value.force }
            if let value = localEdgeMaterial[i] { fb = value.force }
            bendingLineForce[i] = min(fa, fb)
            var sa = a >= 0 && !regions[a].isThroat ? bendingRegionStretch[a] : 0.0
            var sb = b >= 0 && !regions[b].isThroat ? bendingRegionStretch[b] : 0.0
            if let value = localEdgeMaterial[prevVertex[i]] { sa = value.stretch }
            if let value = localEdgeMaterial[i] { sb = value.stretch }
            bendingLineStretch[i] = min(sa, sb)
            let ga = a >= 0 ? bendingRegionScale[a] : 1.0
            let gb = b >= 0 ? bendingRegionScale[b] : 1.0
            if !selectedReference,bendingGoalOwner[i]>=0 {
                bendingScale[i]=bendingRegionScale[bendingGoalOwner[i]]
            } else {
                bendingScale[i] = 0.5 * (ga + gb)
            }
        }
        // Early failure returns above never publish a reusable target set.
        if bendingTargetReusePassActive { bendingTargetsPreparedInPass = true }
    }

    /// Whether `ids` has no repeated entry, for ids that all lie in `0..<count` (no hashing). False
    /// when an id lies outside; every caller's guard also requires each id to index its arrays, so
    /// that guard fails exactly as it did with `Set(ids).count == ids.count`.
    static func distinctIndices(_ ids: [Int], count: Int) -> Bool {
        guard count > 0 else { return ids.isEmpty }
        return withUnsafeTemporaryAllocation(of: Bool.self, capacity: count) { seen -> Bool in
            seen.initialize(repeating: false)
            defer { seen.deinitialize() }
            for id in ids {
                guard id >= 0, id < count, !seen[id] else { return false }
                seen[id] = true
            }
            return true
        }
    }

    /// 分簇形状匹配：目标 = 参考形状按√(A_target/A_rest)缩放的刚体拟合；质量加权、共享顶点取平均、去整体动量。
    /// A single orientation-preserving rigid fit of a coherent selected target.
    /// Unique vertices carry mass once; this constructs goals, never admissions.
    static func selectedUniqueRigidShapeGoal(positions workingPositions: [Vector2], goal: [Vector2],
        masses workingMasses: [Double], vertexIDs: [Int]) throws -> [Vector2] {
        guard workingPositions.count == goal.count, workingMasses.count == workingPositions.count,
              !vertexIDs.isEmpty, SoftBalloon.distinctIndices(vertexIDs, count: workingPositions.count),
              vertexIDs.allSatisfy({ workingPositions.indices.contains($0) && workingMasses[$0].isFinite && workingMasses[$0] > 0
                  && workingPositions[$0].x.isFinite && workingPositions[$0].y.isFinite
                  && goal[$0].x.isFinite && goal[$0].y.isFinite }) else {
            throw SelectedDryReferenceFailure.missingGeometry
        }
        var mSum = 0.0, c = Vector2.zero, q0 = Vector2.zero
        for i in vertexIDs {
            let m = workingMasses[i]
            mSum += m; c += workingPositions[i] * m; q0 += goal[i] * m
        }
        guard mSum.isFinite, mSum > 0 else { throw SelectedDryReferenceFailure.missingGeometry }
        c *= 1.0 / mSum; q0 *= 1.0 / mSum
        var a11 = 0.0, a12 = 0.0, a21 = 0.0, a22 = 0.0
        for i in vertexIDs {
            let p = workingPositions[i] - c, q = goal[i] - q0, m = workingMasses[i]
            a11 += m * p.x * q.x; a12 += m * p.x * q.y
            a21 += m * p.y * q.x; a22 += m * p.y * q.y
        }
        guard [a11,a12,a21,a22,c.x,c.y,q0.x,q0.y].allSatisfy({ $0.isFinite }) else {
            throw SelectedDryReferenceFailure.missingGeometry
        }
        let numerator = a21 - a12, denominator = a11 + a22
        guard numerator.isFinite, denominator.isFinite else {
            throw SelectedDryReferenceFailure.missingGeometry
        }
        let ang = atan2(numerator, denominator), cs = cos(ang), sn = sin(ang)
        var result = workingPositions
        for i in vertexIDs {
            let q = goal[i] - q0
            result[i] = Vector2(x: c.x + cs * q.x - sn * q.y,
                                y: c.y + sn * q.x + cs * q.y)
        }
        guard result.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            throw SelectedDryReferenceFailure.missingGeometry
        }
        return result
    }

    /// Material-arc mask used ONLY to choose the retained chamber fitting set.
    /// It must not assign a faster response rate to individual neck samples.
    private func referenceNeckResponseWeights(regionIndex ci:Int)->[Int:Double] {
        guard referenceNetVelocityBlendEnabled,let nz=nozzle,
              regions.indices.contains(ci),!regions[ci].isThroat else {return [:]}
        let region=regions[ci],roots:Set<Int>=[nz.rootA,nz.rootB]
        let local=Set(region.edgeIDs.filter{localNeckRestLengths[$0] != nil && edgeOwner[$0]==ci})
        var weights:[Int:Double]=[:]
        for first in local.sorted() where !local.contains(prevVertex[first]) {
            var run=[first],edge=first,total=0.0
            while local.contains(edge) {
                total += restEdgeLengths[edge];edge=nextVertex[edge];run.append(edge)
                if edge==first {break}
            }
            guard total>1e-12,let last=run.last,
                  roots.contains(first) || roots.contains(last) else {continue}
            let rootFirst=roots.contains(first)
            var distance=0.0
            for (k,v) in run.enumerated() {
                let t=max(0,min(distance/total,1)),u=rootFirst ? 1-t:t
                weights[v]=max(weights[v] ?? 0,u*u*(3-2*u))
                if k<run.count-1 {distance += restEdgeLengths[v]}
            }
        }
        return weights
    }

    private struct PreparedMaterialShape {
        let goalSum: [Vector2]
        let goalCount: [Int]
        let goalWeight: [Double]
        let response: Double
    }

    private func materialShapeResponse(beta: Double, usedSelectedGoal: Bool) -> Double {
        // One temporal response for the whole ordinary authored contour.
        // Preserve the softness mapping as a rate ratio. At its default midpoint
        // the prior neck-only .12 s response now applies coherently; soft settings
        // remain slower and beta==0 remains disabled. Rigid beta==1 stays rigid.
        var shapeResponse=beta
        if referenceChamberMouthTargetEnabled && nozzle != nil,beta>0,beta<1 {
            let baseline=SoftnessSolverOptions.applying(softness:50,to:SolverOptions()).shapeMatchingBeta
            let baseRate = -Foundation.log(max(1-baseline,1e-12))
            let rate = -Foundation.log(max(1-beta,1e-12))/max(baseRate,1e-12)
            shapeResponse=1-Foundation.exp(-max(referenceShapeSubstepDT,0)*rate/referenceConstraintResponseSeconds)
        }
        return shapeResponse
    }

    private func prepareMaterialShape(beta: Double, env: GasEnvironment, options: SolverOptions) -> PreparedMaterialShape? {
        guard provenancePoseMutationAllowed() else { return nil }
        var goalSum = [Vector2](repeating: .zero, count: vertexCount)
        var goalCount = [Int](repeating: 0, count: vertexCount)
        var goalWeight = [Double](repeating: 0, count: vertexCount)
        var usedSelectedGoal = false
        // The ordinary mouth uses its chamber's authored target and fitted pose.
        // It does not fit another frame or preserve current stretched height.
        let coupledNozzle:NozzleDescriptor? = referenceChamberMouthTargetEnabled ? nozzle:nil
        if hasSelectedDryGasReference {
            do {
                try validateSelectedReferenceGoals()
                let selectedContour = try selectedComposedGoal()
                guard let composed = selectedContour else {
                    throw SelectedDryReferenceFailure.missingGeometry
                }
                // The clusters must cover exactly the vertex indices (the sorted
                // union equals 0..<n), checked with a coverage mask instead of a Set.
                var covered = [Bool](repeating: false, count: workingPositions.count)
                var clustersInRange = true
                for region in regions {
                    for i in region.clusterIDs {
                        if i >= 0 && i < covered.count { covered[i] = true } else { clustersInRange = false }
                    }
                }
                guard clustersInRange, !covered.contains(false) else {
                    throw SelectedDryReferenceFailure.missingGeometry
                }
                let ids = Array(workingPositions.indices)
                goalSum = try Self.selectedUniqueRigidShapeGoal(positions: workingPositions,
                    goal: composed, masses: workingMasses, vertexIDs: ids)
                goalCount = [Int](repeating: 1, count: vertexCount)
                for region in regions {
                    var w = region.shapeMatchingStiffnessScale
                    if w > 1 {
                        let fade = min(max(2.0 - region.lambdaMean, 0.0), 1.0)
                        w = 1.0 + (w - 1.0) * fade
                    }
                    for i in region.clusterIDs { goalWeight[i] = max(goalWeight[i], w) }
                }
                // A throat's extra shape weight keeps the throat's own authored shape,
                // as per-region shape matching gave it: the (w - 1) part pulls toward the
                // throat's own rigid fit of the same composed goal. Only the unit part
                // ties it to the whole-contour pose, as for every other vertex. Pulling
                // the full w toward the whole-contour pose made the knot-to-body joint
                // about 3.5 times stiffer than the body, so a landing on the knot hardly
                // compressed (24.7 mm, 0.12 s contact) and rebounded 40 mm.
                for region in regions where region.isThroat && region.clusterIDs.count >= 2 {
                    let local = try Self.selectedUniqueRigidShapeGoal(positions: workingPositions,
                        goal: composed, masses: workingMasses, vertexIDs: region.clusterIDs)
                    for i in region.clusterIDs where goalWeight[i] > 1 {
                        let w = goalWeight[i]
                        goalSum[i] = (goalSum[i] + local[i] * (w - 1)) * (1 / w)
                    }
                }
                usedSelectedGoal = true
            } catch { abortSelectedGasReference(error); return nil}
        }
        if !usedSelectedGoal {
        // 环形扇区共用整环簇（决策47）：缩放比与s_key必须按全部扇区的面积之和算，否则每个扇区都用自己的比例去缩放整环，
        // 扇区面积悬殊时（treble：主体0.05 m²对四个0.005 m²的薄片）六个互相矛盾的整环目标在第一子步就把环撕开（本机复现）。
        var tubeGoalSum = 0.0, tubeRestSum = 0.0, tubeSKeySum = 0.0, tubeCount = 0
        for (ci, region) in regions.enumerated() where region.volumeModel == .tube {
            let aGoal: Double
            if region.hasSelectedDryGasReference {
                guard let target = r141MaterialScalarDemand(region) else { abortSelectedGasReference(SelectedDryReferenceFailure.missingGeometry); return nil}
                aGoal = target.area
            } else {
                aGoal = region.targetArea ?? region.equilibriumArea(perimeterNow: max(region.perimeter, 1e-9), areaNow: max(region.area, 1e-9), env: env, law: law, tensionScale: options.tensionScale)
            }
            tubeGoalSum += max(aGoal, region.deflatedArea)
            tubeRestSum += restAreas[ci]
            if let kf = keyframeSet, ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 {
                tubeSKeySum += KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: max(aGoal, region.deflatedArea)) * restAreas[ci]
            }
            tubeCount += 1
        }
        for (ci, region) in regions.enumerated() {
            // A second fitted mouth frame would fight the chamber/root frame.
            // Knot, tip, membrane and real contact constraints still run.
            if let nz=coupledNozzle,ci==nz.regionIndex {continue}
            let ids = region.clusterIDs
            let neckWeights=referenceNeckResponseWeights(regionIndex:ci)
            let retained=ids.filter{neckWeights[$0]==nil}
            // One body pose from the retained chamber drives EVERY c0 sample,
            // including both whole neck arcs. The neck contributes response
            // weights, not a second independently fitted target.
            let fittingIDs=retained.count>=3 ? retained:ids
            // 结口刚度倍率只在气嘴接近未拉伸状态时生效（λ≤1），λ到2时退回1：鼓起的脖子只是膜，
            // 保持4倍刚度会与主体边上限在共享角点上拉锯（0.2 atm下角点抖动到3.8 m/s，本机复现）
            var w = region.shapeMatchingStiffnessScale
            if w > 1 {
                let fade = min(max(2.0 - region.lambdaMean, 0.0), 1.0)
                w = 1.0 + (w - 1.0) * fade
            }
            let aGoal: Double
            if region.hasSelectedDryGasReference {
                guard let target = r141MaterialScalarDemand(region) else { abortSelectedGasReference(SelectedDryReferenceFailure.missingGeometry); return nil}
                aGoal = target.area
            } else if let t = region.targetArea {
                aGoal = t
            } else if region.isThroat {
                aGoal = region.deflatedArea
            } else {
                aGoal = region.equilibriumArea(perimeterNow: max(region.perimeter, 1e-9), areaNow: max(region.area, 1e-9),
                                               env: env, law: law, tensionScale: options.tensionScale)
            }
            // 目标形状：有关键形态时按面积表反查s_key并插值（长度随面积开方，所以在面积表上反查）；否则参考形状按面积比开方缩放
            var scale = 1.0
            var sKey = 0.0
            var useKeyframes = false
            if let kf = keyframeSet, ci < kf.areaTables.count, kf.areaTables[ci].count >= 2 {
                useKeyframes = true
                sKey = region.volumeModel == .tube && tubeRestSum > 0
                    ? tubeSKeySum / tubeRestSum
                    : KeyframeSet.shapeParameter(table: kf.areaTables[ci], area: max(aGoal, region.deflatedArea))
            } else if region.volumeModel == .tube && tubeRestSum > 0 {
                scale = (tubeGoalSum / tubeRestSum).squareRoot()
            } else {
                scale = (max(aGoal, region.deflatedArea) / restAreas[ci]).squareRoot()
            }
            _ = tubeCount
            let selected: SelectedReferenceGoal?
            do { selected = try selectedGoal(ci) } catch { abortSelectedGasReference(error); return nil}
            if selected != nil { scale = 1 }
            @inline(__always) func goalRest(_ i: Int) -> Vector2 {
                if let selected { return selected.points[i] }
                return useKeyframes ? keyframeSet!.position(i, s: sKey) : restPositions[i]
            }
            var mSum = 0.0
            var c = Vector2.zero
            var q0 = Vector2.zero
            for i in fittingIDs {
                let m = workingMasses[i]
                mSum += m
                c += workingPositions[i] * m
                q0 += goalRest(i) * m
            }
            c *= 1.0 / mSum
            q0 *= 1.0 / mSum
            var a11 = 0.0, a12 = 0.0, a21 = 0.0, a22 = 0.0
            for i in fittingIDs {
                let p = workingPositions[i] - c
                let q = (goalRest(i) - q0) * scale
                let m = workingMasses[i]
                a11 += m * p.x * q.x
                a12 += m * p.x * q.y
                a21 += m * p.y * q.x
                a22 += m * p.y * q.y
            }
            let ang = atan2(a21 - a12, a11 + a22)
            let cs = cos(ang)
            let sn = sin(ang)
            for i in ids {
                // A shared root belongs to its authored material domain once;
                // do not average independently fitted body/nozzle frames there.
                if referenceNetVelocityBlendEnabled,bendingGoalOwner.count==vertexCount,
                   bendingGoalOwner[i]>=0,bendingGoalOwner[i] != ci {continue}
                let q = (goalRest(i) - q0) * scale
                let g = Vector2(x: c.x + cs * q.x - sn * q.y, y: c.y + sn * q.x + cs * q.y)
                goalSum[i] += g
                goalCount[i] += 1
                goalWeight[i] = max(goalWeight[i], w)
            }
            if let nz=coupledNozzle,ci==nz.chamberIndex {
                // Same authored chamber parameter, rotation, center and rate for
                // all four distal points. The knot/tip target-width handling
                // below still runs, but axial recovery is no longer omitted.
                for i in [nz.knotA,nz.knotB,nz.lipA,nz.lipB] {
                    let q=(goalRest(i)-q0)*scale
                    goalSum[i]=Vector2(x:c.x+cs*q.x-sn*q.y,y:c.y+sn*q.x+cs*q.y)
                    goalCount[i]=1;goalWeight[i]=w
                }
            }
        }
        } // One per-region fitted target; no secondary neck-frame mixture.
        // Preserve the already validated composed goal after its proper rigid fit.
        // 打结时两个结顶点的目标取平均：参考形状里它们相距12 mm，各自的目标会把被钉在一起的结顶点往两边拉，
        // 再由打结约束合回来，在共享角点上形成每子步的拉锯（0.2 atm下角点抖到约4 m/s，本机复现）
        if isTied, let nz = nozzle, goalCount[nz.knotA] > 0, goalCount[nz.knotB] > 0 {
            let ga = goalSum[nz.knotA] * (1.0 / Double(goalCount[nz.knotA]))
            let gb = goalSum[nz.knotB] * (1.0 / Double(goalCount[nz.knotB]))
            let g = (ga + gb) * 0.5
            // 保留结口宽度时目标也要分开同样的量（决策154），否则形状匹配每子步把两点往一起拽、
            // 打结约束再分开，又变成原来那种拉锯
            var half = Vector2.zero
            let knotWidth = nz.knotWidth(workingPositions)
            if knotWidth > 0 {
                let d = gb - ga
                let len = d.length
                let dir = len > 1e-9 ? d * (1.0 / len) : knotFallbackDirection(nz)
                half = dir * (knotWidth * 0.5)
            }
            goalSum[nz.knotA] = g - half
            goalSum[nz.knotB] = g + half
            goalCount[nz.knotA] = 1
            goalCount[nz.knotB] = 1
        }
        // 唇端同理（决策168）：`projectNozzleTip`把两个唇顶点收到一起，而形状匹配的目标仍在参考形状
        // 那个宽度上，于是每子步一收一放，唇端在屏幕上仍然是个平头方桩——第一版就是漏了这一段，
        // 出图看不出任何变化，查下来是形状匹配每子步把它撑回去。
        if !authoredMouthMaterialModeApplied, isTied, let nz = nozzle, nz.tipWidthRatio > 0,
           goalCount[nz.lipA] > 0, goalCount[nz.lipB] > 0 {
            let ga = goalSum[nz.lipA] * (1.0 / Double(goalCount[nz.lipA]))
            let gb = goalSum[nz.lipB] * (1.0 / Double(goalCount[nz.lipB]))
            let g = (ga + gb) * 0.5
            let d = gb - ga
            let len = d.length
            let dir = len > 1e-9 ? d * (1.0 / len) : knotFallbackDirection(nz)
            let half = dir * (nz.tipWidth(workingPositions) * 0.5)
            goalSum[nz.lipA] = g - half
            goalSum[nz.lipB] = g + half
            goalCount[nz.lipA] = 1
            goalCount[nz.lipB] = 1
        }
        if usedSelectedGoal {
            do { try validateSelectedHoleComposedGeometry(goalSum) }
            catch { abortSelectedGasReference(error); return nil}
        }
        return PreparedMaterialShape(goalSum:goalSum, goalCount:goalCount, goalWeight:goalWeight,
            response:materialShapeResponse(beta:beta, usedSelectedGoal:usedSelectedGoal))
    }

    func projectShapeMatching(beta: Double, env: GasEnvironment, options: SolverOptions) {
        guard let prepared=prepareMaterialShape(beta:beta,env:env,options:options) else {return}
        let goalSum=prepared.goalSum, goalCount=prepared.goalCount, goalWeight=prepared.goalWeight
        let shapeResponse=prepared.response
        var disp = [Vector2](repeating: .zero, count: vertexCount)
        var workingMomentum = Vector2.zero
        var mTotal = 0.0
        for i in 0..<vertexCount where goalCount[i] > 0 {
            let goal = goalSum[i] * (1.0 / Double(goalCount[i]))
            let d = (goal - workingPositions[i]) * min(shapeResponse * goalWeight[i], 1.0)
            disp[i] = d
            workingMomentum += d * workingMasses[i]
            mTotal += workingMasses[i]
        }
        if mTotal <= 0 { return }
        if options.removeShapeMatchingSpin {
            // Retain the existing chamber response and rigid-component removal.
            removeRigidComponent(&disp)
        } else {
            let shift = workingMomentum * (1.0 / mTotal)
            for i in 0..<vertexCount where goalCount[i] > 0 {disp[i] -= shift}
        }
        // No post-fit root transport overwrites distal corrections: the same
        // response field and rigid-component removal now cover body and mouth.
        for i in 0..<vertexCount {workingPositions[i] += disp[i]}
    }

    /// 打结约束：结顶点对零距离（质量加权投影到共同点），并把两者的速度并成质量加权平均（共享粒子语义）。
    /// 只合位置不合速度时，膜边每子步把结顶点拉开半毫米再被投影合回，速度读数会留下约0.1 m/s的伪抖动。属固定顺序中的附着约束位。
    public func projectKnot(dt: Double) {
        guard provenancePoseMutationAllowed() else { return }
        guard isTied, let nz = nozzle else { return }
        let a = nz.knotA, b = nz.knotB
        let ma = workingMasses[a], mb = workingMasses[b]
        let center = (workingPositions[a] * ma + workingPositions[b] * mb) * (1.0 / (ma + mb))
        // 保留结口宽度（决策154）：宽度为0时`half`为零向量，逐位退化成原来的「投影到同一点」。
        // 分开的方向取两点当前连线；退化时退回气嘴轴的法向，免得方向无定义。
        var half = Vector2.zero
        let knotWidth = nz.knotWidth(workingPositions)
        if knotWidth > 0 {
            let d = workingPositions[b] - workingPositions[a]
            let len = d.length
            let dir = len > 1e-9 ? d * (1.0 / len) : knotFallbackDirection(nz)
            half = dir * (knotWidth * 0.5)
        }
        projectNozzleTip(nz, dt: dt)
        let targetA = center - half, targetB = center + half
        if dt > 0 {
            let va = (workingPositions[a] - workingPreviousPositions[a]) * (1.0 / dt)
            let vb = (workingPositions[b] - workingPreviousPositions[b]) * (1.0 / dt)
            let vMean = (va * ma + vb * mb) * (1.0 / (ma + mb))
            workingPreviousPositions[a] = targetA - vMean * dt
            workingPreviousPositions[b] = targetB - vMean * dt
            // 在endSubstep之后调用时velocities已回算完成，同步改写
            workingVelocities[a] = vMean
            workingVelocities[b] = vMean
        }
        workingPositions[a] = targetA
        workingPositions[b] = targetB
    }

    /// 两个结顶点重合时分不出方向，退回「唇连线」，再退回气嘴轴的法向。
    /// 唇端收拢（决策168）：与`projectKnot`同一套做法，把两个唇顶点投影到共同中点两侧各`tipWidth/2`处。
    /// 结口宽、唇端窄，两者之间那一小截就是需求方要的「软性三角形」。
    /// `tipWidthRatio`为0时整条不执行，逐位退化成决策163 的行为。
    private func projectNozzleTip(_ nz: NozzleDescriptor, dt: Double) {
        guard provenancePoseMutationAllowed() else { return }
        // This substep's valid authored mouth modes already own lip shape.
        // Do not expand it again from the instantaneous root width. The real
        // knot binding and existing one-sided width caps remain unchanged.
        if authoredMouthMaterialModeApplied {return}
        let tipWidth = nz.tipWidth(workingPositions)
        guard tipWidth > 0 else { return }
        let a = nz.lipA, b = nz.lipB
        guard a < vertexCount, b < vertexCount else { return }
        let ma = workingMasses[a], mb = workingMasses[b]
        guard ma + mb > 1e-12 else { return }
        let center = (workingPositions[a] * ma + workingPositions[b] * mb) * (1.0 / (ma + mb))
        let d = workingPositions[b] - workingPositions[a]
        let len = d.length
        let dir = len > 1e-9 ? d * (1.0 / len) : knotFallbackDirection(nz)
        let half = dir * (tipWidth * 0.5)
        let targetA = center - half, targetB = center + half
        // **纯搬运：位置与`previousPositions`同步移动，速度一点都不动**（决策170）。
        //
        // 第一版照抄了`projectKnot`那套「速度并成质量加权平均」，结果是每子步把这两个顶点的
        // 相对转动抹掉，而它们离质心有力臂，抹掉的那份角动量算在整只球头上——
        // 实测notes被外力挤压后**角动量21倍增长、松手后还继续涨3秒**，最后稳定在-1.68 rad/s
        // 自转不停（需求方2026-09-17「只要有外力把左右两个腔体推／拉到一起……然后开始自动旋转」）。
        // A/B很干净：把这条关掉，角动量在松手后衰减到5.6e-07；开着则停在-9.9e-04。
        //
        // `projectKnot`用平均速度没出问题，是因为它把两点**分开**到参考几何本来的宽度附近，
        // 每子步的修正量很小；而收拢唇端每子步都要把它们拉近好几毫米，修正量大得多。
        if dt > 0 {
            workingPreviousPositions[a] += targetA - workingPositions[a]
            workingPreviousPositions[b] += targetB - workingPositions[b]
        }
        workingPositions[a] = targetA
        workingPositions[b] = targetB
    }

    private func knotFallbackDirection(_ nz: NozzleDescriptor) -> Vector2 {
        let lip = workingPositions[nz.lipB] - workingPositions[nz.lipA]
        if lip.length > 1e-9 { return lip.normalized(or: Vector2(x: 1, y: 0)) }
        return Vector2(x: 1, y: 0)
    }

    /// 均匀张力virial压差读数与腔平均拉伸比。
    func updateVirialPressure(options: SolverOptions) {
        for region in regions {
            let p = regionPerimeter(region)
            region.perimeter = p
            if region.hasSelectedDryGasReference, let installed = dryReferenceInstallation,
               regions[installed.bodyIndex] === region {
                // One pass, same left-to-right sums as filtering then reducing twice.
                var rest = 0.0, current = 0.0
                let pose = workingPositions
                // Local neck membership as a mask over the vertex range (any other
                // index still asks the dictionary).
                var localEdge = [Bool](repeating: false, count: vertexCount)
                for edge in localNeckRestLengths.keys where edge >= 0 && edge < vertexCount { localEdge[edge] = true }
                for edge in installed.bodyEdges where edge >= 0 && edge < vertexCount ? !localEdge[edge] : localNeckRestLengths[edge] == nil {
                    rest += restEdgeLengths[edge]
                    current += pose[edge].distance(to: pose[nextVertex[edge]])
                }
                guard rest > 0, current.isFinite, region.area.isFinite else { abortSelectedGasReference(SelectedDryReferenceFailure.missingGeometry); return }
                let lam = current / rest
                let d = selectedSlackMinimum(region)
                let span = region.standardArea * SoftBalloon.slackAreaFraction - d
                var h = min(max((region.area - d) / span, 0), 1)
                h = h * h * (3 - 2 * h)
                region.lambdaMean = lam
                region.virialPressure = lam > 1 && region.area > d ? h * law.tension(lam) * options.tensionScale * region.thicknessScale * p / region.area : 0
            } else {
                let lam = region.perimeter0 > 0 ? p / region.perimeter0 : 1.0
                region.lambdaMean = lam
                region.virialPressure = lam > 1.0 ? tension(lam, options: options) * p / max(region.area, 1e-9) : 0.0
            }
        }
    }

    // MARK: - 渲染读数

    /// 逐顶点拉伸比：取所属区域平均λ；喉道区靠近共享角点的3个顶点向相邻腔的λ线性过渡（Q25）；做λ_max截断。
    private func workingOpticalMembraneStretchPerVertex() -> [Double] {
        var out = [Double](repeating: 1.0, count: vertexCount)
        var regionLambda = regions.map { min($0.lambdaMean, law.lambdaMax) }
        // 喉道区用目标λ（施加压差对应）更平滑；无目标时用实际均值
        for (ci, region) in regions.enumerated() where region.isThroat {
            if let aT = region.targetArea, region.deflatedArea > 0 {
                regionLambda[ci] = min((aT / region.deflatedArea).squareRoot(), law.lambdaMax)
            }
        }
        for i in 0..<vertexCount {
            let ri = regionOfVertex[i]
            out[i] = ri >= 0 ? regionLambda[ri] : 1.0
        }
        for (ci, region) in regions.enumerated() where region.isThroat {
            let ids = region.vertexIDs
            // 找出与腔共享的角点及其所属腔
            var corners: [(vertex: Int, chamber: Int)] = []
            for v in ids {
                for (cj, other) in regions.enumerated() where cj != ci && !other.isThroat {
                    if other.vertexIDs.contains(v) { corners.append((v, cj)) }
                }
            }
            for (corner, chamber) in corners {
                let lamC = regionLambda[chamber]
                let lamT = regionLambda[ci]
                out[corner] = lamC
                var forward = corner, backward = corner
                for step in 1...2 {
                    let w = Double(step) / 3.0
                    forward = nextVertex[forward]
                    backward = prevVertex[backward]
                    for v in [forward, backward] {
                        if ids.contains(v) && regionOfVertex[v] == ci {
                            out[v] = lamC * (1.0 - w) + lamT * w
                        }
                    }
                }
            }
        }
        return out
    }

    /// Mechanical edge/readout field retained byte-for-byte after regional preparation.
    private func workingLambdaPerVertex() -> [Double] {
        var out = workingOpticalMembraneStretchPerVertex()
        if localNeckMaterialIdentity != nil {
            for i in 0..<vertexCount where localNeckRestLengths[i] != nil || localNeckRestLengths[prevVertex[i]] != nil {
                let a = prevVertex[i]
                let la = workingPositions[a].distance(to: workingPositions[i]) / restEdgeLengths[a]
                let lb = workingPositions[i].distance(to: workingPositions[nextVertex[i]]) / restEdgeLengths[i]
                out[i] = min(0.5 * (la + lb), law.lambdaMax)
            }
        }
        return out
    }
    /// Applied only by the explicit fresh recipe factory AFTER nozzle finalization.
    /// No live owner/world mutation path is provided.
    func installLocalNeckMaterial(_ prepared: LocalNeckMaterialRecipe.Prepared) throws {
        let expectedGain = try OrdinaryLocalNeckSoftness.stiffnessGain(prepared.softness)
        guard prepared.stiffnessGain == expectedGain,
              (prepared.archiveIdentity.schemaVersion == 2 || prepared.archiveIdentity.preservesRegisteredAssetMaterial),
              prepared.archiveIdentity.softnessPolicyIdentity == OrdinaryLocalNeckSoftness.identity,
              localMaterialBirthWindowOpen, prepared.owner == ObjectIdentifier(self),
              provenancePhase == .building, provenanceOwner == nil,
              localNeckMaterialIdentity == nil, prepared.sizeScale.isFinite,
              (0.0625...16).contains(prepared.sizeScale),
              prepared.reservePolicy == LocalNeckMaterialRecipe.scalePolicyIdentity,
              prepared.archiveIdentity.recipeIdentity == prepared.identity,
              prepared.archiveIdentity.scalePolicyIdentity == prepared.reservePolicy,
              prepared.rest.count == vertexCount,
              prepared.standardLengths.count == vertexCount,
              prepared.localEdges.allSatisfy({ (0..<vertexCount).contains($0) }),
              prepared.rest.allSatisfy({ $0.isFinite && $0 > 0 }),
              regions.count == 2, regions.filter({ !$0.isThroat }).count == 1,
              let bodyIndex = regions.firstIndex(where: { !$0.isThroat }),
              prepared.localEdges.allSatisfy({ edgeOwner[$0] == bodyIndex }),
              prepared.originalRest == restEdgeLengths,
              workingPositions == restPositions else { throw LocalNeckMaterialRecipe.Failure.ownerMismatch }
        guard let keyframes = keyframeSet else { throw LocalNeckMaterialRecipe.Failure.ownerMismatch }
        let total = prepared.rest.reduce(0, +)
        let latexMasses = (0..<vertexCount).map {
            latexMass * (prepared.rest[prevVertex[$0]] + prepared.rest[$0]) / (2 * total)
        }
        guard total.isFinite, total > 0, latexMasses.allSatisfy({ $0.isFinite && $0 > 0 }),
              abs(latexMasses.reduce(0, +) - latexMass) <= latexMass * 1e-12,
              Set(prepared.localEdges).count == prepared.localEdges.count,
              (!prepared.localEdges.isEmpty || prepared.archiveIdentity.preservesRegisteredAssetMaterial),
              prepared.standardLengths.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw LocalNeckMaterialRecipe.Failure.invalidReference
        }
        let body = regions[bodyIndex]
        let reference = LocalNeckThermodynamicReference(body)
        try body.installLocalMaterialReference(reference,
            mechanicalPerimeter: body.edgeIDs.reduce(0) { $0 + prepared.rest[$1] })
        localNeckKeyframes = keyframes
        restEdgeLengths = prepared.rest
        for edge in prepared.localEdges {
            localNeckRestLengths[edge] = prepared.rest[edge]
            localNeckStandardStrain[edge] = prepared.standardLengths[edge] / prepared.rest[edge]
        }

        ordinaryMaterialArchive = prepared.archiveIdentity
        localNeckMaterialIdentity = prepared.identity
        localNeckMaterialSizeScale = prepared.sizeScale
        localNeckReservePolicy = prepared.reservePolicy
        localNeckComplianceSoftness = prepared.softness
        localNeckComplianceScale = prepared.stiffnessGain
        if !prepared.archiveIdentity.preservesRegisteredAssetMaterial { latexMassPerVertex = latexMasses }
        workingMasses = latexMassPerVertex
        // No stale rest-arc, stiffness or implicit ownership cache survives install.
        bendingGoal = []; bendingLineForce = []; bendingLineStretch = []
        bendingRegionForce = []; bendingRegionStretch = []; restArcPrefix = []; loopRestLength = []
        invalidateLocalMaterialTargets()
        prepareBending(options: SolverOptions())
        updateMasses(env: .standardAir, options: SolverOptions())
        try checkLocalMaterialState()
        guard workingMasses.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw LocalNeckMaterialRecipe.Failure.invalidReference
        }
    }



    /// Dormant birth-only adapter. MeshAsset must not call this until every
    /// selected-reference pressure/volume/target consumer has checked dispatch.
    /// Mechanical rest geometry and its schema2 identity remain unchanged.
    func installSelectedDryGasReference() throws {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        try provenanceCheckLifecycleControl()
        try checkLocalMaterialState()
        guard localMaterialBirthWindowOpen, provenancePhase == .building,
              provenanceOwner == nil, dryReferenceInstallation == nil,
              localNeckMaterialIdentity != nil, ordinaryMaterialArchive != nil,
              let scale = localNeckMaterialSizeScale, let keyframes = localNeckKeyframes,
              keyframeSet == keyframes, workingPositions == restPositions,
              regions.filter({ !$0.isThroat }).count == 1,
              let bodyIndex = regions.firstIndex(where: { !$0.isThroat }),
              regions.allSatisfy({ $0.liquidVolume == 0 }), law.admittedMaterialParameters,
              law.hardenExponent > 0 else {
            throw LocalNeckMaterialRecipe.Failure.invalidMaterialState("dry reference birth boundary")
        }
        let body = regions[bodyIndex]
        guard case .legacyFrozen = body.selectedFluidReference,
              body.volumeModel == .blob,
              body.edgeIDs.allSatisfy({ workingPositions.indices.contains($0) && edgeOwner[$0] == bodyIndex }),
              (!localNeckRestLengths.isEmpty || ordinaryMaterialArchive?.preservesRegisteredAssetMaterial == true),
              localNeckRestLengths.keys.allSatisfy({ body.edgeIDs.contains($0) }) else {
            throw LocalNeckMaterialRecipe.Failure.invalidMaterialState("dry reference edge ownership")
        }
        let descriptor:DryBodyReferenceDescriptor
        if let material=ordinaryMaterialArchive {descriptor=try DryBodyReferenceDescriptor(mechanicalMaterialArchive:material,sizeScale:scale)}
        else {throw DryBodyReferenceBindingFailure.invalidDescriptor}
        let local = Set(localNeckRestLengths.keys)
        let edges = body.edgeIDs.map { edge in
            BodyGasReference.Edge(start: edge, end: nextVertex[edge], rest: restEdgeLengths[edge],
                cap: law.lambdaMax * restEdgeLengths[edge] * 0.999, isBody: !local.contains(edge))
        }
        let poses = [keyframes.deflated, keyframes.standard, keyframes.max].map { points in
            points.map { BodyGasReference.Point(x: $0.x, y: $0.y) }
        }
        let environment = GasEnvironment.standardAir
        let evaluator = try BodyGasReference(poses: poses, areaCycles: body.boundaryDomain?.cycles ?? [body.vertexIDs], edges: edges,
            normalVolume: body.standardVolume,
            law: .init(c1: law.c1, c2: law.c2, t0: law.t0, limit: law.lambdaMax, hardenExponent:law.hardenExponent),
            canonicalEnvironment: .init(pressure: environment.pressure, rt: environment.rt), stablePoseArea: false,
            requireAuthoredCaps: ordinaryMaterialArchive?.preservesRegisteredAssetMaterial != true)
        guard let nz = nozzle, regions.indices.contains(nz.regionIndex), nz.chamberIndex == bodyIndex else {
            throw LocalNeckMaterialRecipe.Failure.invalidMaterialState("selected terminal ownership")
        }
        let terminal = regions[nz.regionIndex], terminalIDs = terminal.vertexIDs
        guard terminalIDs.count == 6,
              Set(terminal.clusterIDs).isSubset(of: Set(terminalIDs)),
              terminalIDs.dropLast().allSatisfy({ edgeOwner[$0] == nz.regionIndex }),
              zip(terminalIDs, terminalIDs.dropFirst()).allSatisfy({ nextVertex[$0.0] == $0.1 }) else {
            throw LocalNeckMaterialRecipe.Failure.invalidMaterialState("selected terminal topology")
        }
        func terminalPoints(_ points: [Vector2]) -> [ShortTerminalGeometryReference.Point] {
            terminalIDs.map { .init(x: points[$0].x, y: points[$0].y) }
        }
        let terminalD = terminalPoints(keyframes.deflated), terminalN = terminalPoints(keyframes.standard)
        let terminalM = terminalPoints(keyframes.max)
        let normalPressure = try evaluator.canonical(endpoint: .normal).state.pressure.midpoint
        let maximumPressure = try evaluator.canonical(endpoint: .maximum).state.pressure.midpoint
        let terminalIdentity = ShortTerminalPressureReference.version + "/" + ShortTerminalGeometryReference.version
        let pressureReference = try ShortTerminalPressureReference(identity: terminalIdentity,
            deflated: .init(area: ShortTerminalGeometryReference.area(terminalD), pressure: 0),
            normal: .init(area: ShortTerminalGeometryReference.area(terminalN), pressure: normalPressure),
            maximum: .init(area: ShortTerminalGeometryReference.area(terminalM), pressure: maximumPressure),
            referenceTerminalThickness: terminal.thicknessScale)
        let terminalReference = try ShortTerminalGeometryReference(identity: terminalIdentity,
            pressureReference: pressureReference, vertexIDs: terminalIDs,
            deflated: terminalD, normal: terminalN, maximum: terminalM,
            existingEdgeLengthCaps: Dictionary(uniqueKeysWithValues: terminalIDs.dropLast().map {
                ($0, law.lambdaMax * restEdgeLengths[$0] * 0.999)
            }))
        let installed = DryReferenceInstallation(bodyIndex: bodyIndex, descriptor: descriptor,
            evaluator: evaluator, rests: restEdgeLengths, bodyVertices: body.vertexIDs,
            bodyEdges: body.edgeIDs, localEdges: local.sorted())
        try body.installDryBodyReference(.init(descriptor: descriptor, evaluator: evaluator))
        dryReferenceInstallation = installed
        selectedTerminalReference = terminalReference
        try body.prepareSelectedDryGeometry(points: workingPositions)
        invalidateLocalMaterialTargets()
        try checkLocalMaterialState()
    }

    private func selectedShapeMinimum(_ region: Region) -> Double {
        if let binding = region.selectedDryBinding { return binding.evaluator.deflatedArea.midpoint }
        if let nz = nozzle, regions[nz.regionIndex] === region, let terminal = selectedTerminalReference {
            return terminal.shapeDomainMinimumArea
        }
        return region.deflatedArea
    }
    private func selectedSlackMinimum(_ region: Region) -> Double {
        region.selectedDryBinding?.evaluator.deflatedArea.midpoint ?? region.deflatedArea
    }
    private func selectedGoal(_ ci: Int) throws -> SelectedReferenceGoal? {
        let selected = regions[ci].hasSelectedDryGasReference || (selectedTerminalReference != nil && nozzle?.regionIndex == ci)
        guard selected else { return nil }
        guard let goal = selectedReferenceGoals[ci], regions[ci].targetArea == goal.area else {
            throw LocalNeckMaterialRecipe.Failure.invalidMaterialState("missing or stale selected geometry goal")
        }
        return goal
    }
    /// Compose independent regional demands by a rigid attachment placement.
    /// No terminal scale, pressure-coordinate coupling, or physical-cap change.
    /// Unequal attachment chord widths remain genuine target mismatch.
    private func validateRegisteredHoleBoundary(_ points:[Vector2]) throws {
        guard points.count == vertexCount, let outer=loopRanges.first else {throw SelectedDryReferenceFailure.shapeOutsideDomain}
        let domain: OrientedBoundaryDomain
        if let existing = currentNumericalPhysicalDomain {
            domain = existing
        } else {
            let created = try OrientedBoundaryDomain(outer:Array(outer.start..<(outer.start+outer.count)),
                holes:loopRanges.dropFirst().map{Array($0.start..<($0.start+$0.count))})
            currentNumericalPhysicalDomain = created
            domain = created
        }
        try domain.validate(in:points)
        try domain.validate(in:points.map{Vector2(x:Double(Float($0.x)),y:Double(Float($0.y)))})
    }
    private func validateSelectedHoleComposedGeometry(_ goal: [Vector2]) throws {
        // A holed body on the current numerical endpoint route (registered hole
        // assets and the Donut alike) checks its running shape goal for finite,
        // positive region areas only; the endpoint checks the real loops.
        if ordinaryMaterialArchive?.preservesRegisteredAssetMaterial == true || (useCurrentNumericalEndpoint && provenanceFrameID != nil),
           regions.contains(where:{$0.boundaryDomain != nil}) {
            if provenanceFrameID != nil && !Self.numericalConstraintResponseDefault {
                guard goal.count == vertexCount,
                      goal.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
                      regions.allSatisfy({
                          let area = $0.signedBoundaryArea(in: goal)
                          return area.isFinite && area > 0
                      }) else { throw SelectedDryReferenceFailure.shapeOutsideDomain }
                return
            }
            // Registered hole assets carry their own exact material identity, not
            // the authenticated Donut template. Use the shared topology checker
            // on actual outer/hole loops, including the entire nozzle boundary.
            try validateRegisteredHoleBoundary(goal)
            return
        }

        if regions.contains(where: { $0.boundaryDomain != nil }) {
            throw SelectedDryReferenceFailure.shapeOutsideDomain
        }
    }
    private func selectedComposedGoal() throws -> [Vector2]? {
        guard let installed = dryReferenceInstallation else { return nil }
        guard let nz = nozzle, let body = try selectedGoal(installed.bodyIndex),
              let terminal = try selectedGoal(nz.regionIndex),
              let first = regions[nz.regionIndex].vertexIDs.first,
              let last = regions[nz.regionIndex].vertexIDs.last else {
            throw SelectedDryReferenceFailure.missingGeometry
        }
        var result = body.points
        let ids = regions[nz.regionIndex].vertexIDs
        if terminal.points[first] == body.points[first], terminal.points[last] == body.points[last] {
            for i in ids { result[i] = terminal.points[i] }
            try validateSelectedHoleComposedGeometry(result)
            return result
        }
        let from = terminal.points[last] - terminal.points[first]
        let to = body.points[last] - body.points[first]
        let product = from.length * to.length
        guard product.isFinite, product > 0 else { throw SelectedDryReferenceFailure.shapeOutsideDomain }
        let cosine = from.dot(to) / product
        let sine = (from.x * to.y - from.y * to.x) / product
        let sourceCenter = (terminal.points[first] + terminal.points[last]) * 0.5
        let targetCenter = (body.points[first] + body.points[last]) * 0.5
        for i in ids {
            let d = terminal.points[i] - sourceCenter
            result[i] = targetCenter + Vector2(x: cosine * d.x - sine * d.y,
                                               y: sine * d.x + cosine * d.y)
        }
        guard result.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw SelectedDryReferenceFailure.shapeOutsideDomain }
        try validateSelectedHoleComposedGeometry(result)
            return result
    }
    private func storeSelectedBodyGoal(_ ci: Int, target: SelectedDryTarget, options: SolverOptions) throws {
        guard let keyframes = localNeckKeyframes else { throw SelectedDryReferenceFailure.missingGeometry }
        let region = regions[ci], ids = region.vertexIDs
        var points = (0..<vertexCount).map { keyframes.position($0, s: target.shapeCoordinate) }
        let area = region.signedBoundaryArea(in: points)
        guard area.isFinite, area > 0, target.area.isFinite, target.area > 0 else {
            throw SelectedDryReferenceFailure.shapeOutsideDomain
        }
        // Exact authored inverse inside the path; homothetic MAX continuation
        // outside it. The same resolved points serve every selected consumer.
        localFillCoordinate = target.shapeCoordinate.isFinite ? min(max(target.shapeCoordinate, -1), 1) : .nan
        var shapeArea = area
        var localOffsets: [Double]? = nil
        if let local = localFillPoints(region: region, keyframes: keyframes) {
            points = local.points; shapeArea = local.area; localOffsets = local.offsets
        }
        let scale = (target.area / shapeArea).squareRoot()
        let center = ids.reduce(Vector2.zero) { $0 + points[$1] } / Double(ids.count)
        points = points.map { center + ($0 - center) * scale }
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw SelectedDryReferenceFailure.shapeOutsideDomain }
        gasLoadShapeCoordinate = .nan
        if let loaded = gasLoadedBodyGoal(region: region, free: points, target: target, pathArea: area,
                                          keyframes: keyframes, options: options, localOffsets: localOffsets) {
            points = loaded
        }
        let lengths = Dictionary(uniqueKeysWithValues: region.edgeIDs.map { ($0, points[$0].distance(to: points[nextVertex[$0]])) })
        selectedReferenceGoals[ci] = SelectedReferenceGoal(area: target.area, coordinate: target.shapeCoordinate, points: points, edgeLengths: lengths)
        region.targetArea = target.area
        invalidateLocalMaterialTargets()
    }
    /// Gas load on the free membrane (R13 neck under squeeze, R14 neck softness).
    ///
    /// The selected target is the free equilibrium of the gas amount: it does not see
    /// the live contour, so a balloon held by windows, walls or other balloons lost
    /// area (round: -18 % under a 60 % side squeeze) with no pressure response at
    /// all, and the free neck was only pulled back to its standard tube while the
    /// compressed body bottom folded into it (bulb and teeth).
    ///
    /// Here the held gas pushes the free membrane out: the area that contact (windows,
    /// walls, other balloons; not the neck tube itself) holds inside the fitted
    /// free-equilibrium contour, bounded by the actual area deficit, drives a load area
    /// `gasLoadArea`, integrated once per substep in `advanceGasLoad`: it settles where
    /// the free membrane carries the share g/(1+g) of the held volume that the gas
    /// stiffness and the membrane's own pressure law give (`gasLoadRestoringGain`),
    /// is bounded for a boxed-in balloon (`gasLoadHeldBound`), and relaxes when the
    /// contact ends. The free membrane carries that load along its own authored
    /// inflation path (standard -> MAX), on which the neck lengthens and widens
    /// together and the free body parts bulge. Nothing is added for any family.
    /// Neck softness is the neck's compliance to the load: the neck's own lengthening
    /// on the path (axial, measured from where it flares into the body) is multiplied
    /// by 1/gain (4 at softness 0 -> 0.25, 1 at 50, 0.25 at 100 -> 4, at most the
    /// MAX neck's lengthening); its width follows the path (scaling the width too made
    /// a waist at softness 100 and more teeth at 0).
    /// Without contact the load is zero and the goal is exactly the free equilibrium.
    private func gasLoadedBodyGoal(region: Region, free: [Vector2], target: SelectedDryTarget, pathArea: Double,
                                   keyframes: KeyframeSet, options: SolverOptions, localOffsets: [Double]? = nil) -> [Vector2]? {
        gasLoadHeldNow = false; gasLoadDrive = 0
        guard Self.gasLoadNeckResponse, nozzle != nil,
              target.pressure > 0, region.moles > 0, region.frozenArea == nil,
              options.tensionScale > 0, !options.localNeckRigidMode,
              penetrationNow.count == vertexCount, lastPenetration.count == vertexCount,
              pathArea > 0, target.shapeCoordinate.isFinite else { gasLoadArea = 0; return nil }
        // A holed body's region may list bridge vertices twice; each vertex counts once.
        var seen = [Bool](repeating: false, count: vertexCount)
        let ids = region.vertexIDs.filter { v in defer { seen[v] = true }; return !seen[v] }
        let peer = gasLoadContactBits.count == vertexCount
        let neck = gasLoadNeck(keyframes)
        let walls = currentNumericalEndpointWallPlanes
        // Contact on the cavity: penetration records, peer contact, or resting on one of
        // this body's static wall planes. Contact on the neck tube itself only moves the
        // neck (little gas there) and does not drive the load.
        func held(_ i: Int) -> Bool {
            if let neck, neck.weights[i] >= 1 { return false }
            if penetrationNow[i] > 0 || lastPenetration[i] > 0 || (peer && gasLoadContactBits[i] > 0) { return true }
            let p = workingPositions[i]
            return walls.contains { wall in
                let n = wall.normal.length
                return n > 0 && (p.dot(wall.normal) - wall.offset) / n <= Self.gasLoadWallTouch
            }
        }
        var heldArea = 0.0
        if ids.contains(where: held), let fitted = try? Self.selectedUniqueRigidShapeGoal(positions: workingPositions,
                                                         goal: free, masses: workingMasses, vertexIDs: ids) {
            // Gas-outward normal from each loop's own vertex order: away from the loop
            // interior on the outer loop, into the hole on a hole loop.
            let orientation: [Double] = loopRanges.enumerated().map { li, range in
                var twice = 0.0
                for v in range.start..<(range.start + range.count) { twice += fitted[v].cross(fitted[nextVertex[v]]) }
                return (twice >= 0 ? 1 : -1) * (li == 0 ? 1 : -1)
            }
            for i in ids where held(i) {
                let chord = fitted[nextVertex[i]] - fitted[prevVertex[i]], length = chord.length
                guard length > 1e-12, let li = loopRanges.firstIndex(where: { i >= $0.start && i < $0.start + $0.count }) else { continue }
                let outward = Vector2(x: chord.y, y: -chord.x) * (orientation[li] / length)
                let depth = (fitted[i] - workingPositions[i]).dot(outward)
                if depth > 0 { heldArea += depth * 0.5 * length }
            }
        }
        if gasLoadArea > 0 || heldArea > 0 {
            // Held volume not yet restored drives the load up; free overshoot (live area
            // above the equilibrium, e.g. after release) drives it back to zero.
            let deficit = target.area - region.signedBoundaryArea(in: workingPositions)
            if heldArea.isFinite, deficit.isFinite {
                gasLoadHeldNow = true; gasLoadDrive = min(heldArea, deficit); gasLoadHeld = heldArea
                gasLoadCompliance = gasLoadRestoringGain(region: region, target: target, options: options)
            }
        }
        gasLoadArea = min(gasLoadArea, target.area)
        let load = gasLoadArea
        guard load.isFinite, load > target.area * 1e-6 else { return nil }
        func frame(_ s: Double) -> [Vector2] { (0..<vertexCount).map { keyframes.position($0, s: s) } }
        // The authored path area is exactly quadratic on each keyframe segment; its three
        // samples per segment depend only on the immutable keyframes (cached).
        let pathKey = vertexCount &* 131 &+ (regions.firstIndex { $0 === region } ?? -1)
        if gasLoadPathCache?.key != pathKey {
            gasLoadPathCache = (pathKey, [-1, -0.5, 0, 0.5, 1].map { region.signedBoundaryArea(in: frame($0)) })
        }
        let samples = gasLoadPathCache!.areas
        func solve(_ lo: Double, _ hi: Double, from s: Double, want: Double) -> Double {
            let k = lo < 0 ? 0 : 2
            let a = samples[k], m = samples[k + 1], b = samples[k + 2]
            func value(_ x: Double) -> Double {
                let t = (x - lo) / (hi - lo)
                return a + (4 * m - 3 * a - b) * t + (2 * a + 2 * b - 4 * m) * t * t
            }
            var l = s, h = hi
            if value(h) <= want { return hi }
            for _ in 0..<48 { let mid = 0.5 * (l + h); if value(mid) < want { l = mid } else { h = mid } }
            return 0.5 * (l + h)
        }
        let s0 = min(max(target.shapeCoordinate, -1), 1)
        // Path units: inside the path the free goal is the exact authored shape.
        let want = pathArea * (target.area + load) / target.area
        var sLoad = s0
        if s0 < 0 { sLoad = solve(-1, 0, from: s0, want: want) }
        if sLoad >= 0 && s0 < 1 { sLoad = solve(0, 1, from: max(sLoad, 0), want: want) }
        // A local fill in progress keeps its per-vertex offsets along the loaded path.
        func offsetFrame(_ s: Double, _ d: [Double]) -> [Vector2] {
            guard Self.localFillChainPlacement else { return (0..<vertexCount).map { keyframes.position($0, s: min(max(s + d[$0], -1), 1)) } }
            var points: [Vector2] = []
            localFillPlace(d.map { min(max(s + $0, -1), 1) }, keyframes: keyframes, into: &points)
            return points
        }
        var loaded = localOffsets.map { offsetFrame(sLoad, $0) } ?? frame(sLoad)
        let uniformArea = sLoad == s0 && localOffsets == nil ? pathArea : region.signedBoundaryArea(in: loaded)
        guard uniformArea.isFinite, uniformArea > 0 else { return nil }
        let compliance = 1 / max(localNeckEffectiveGain(options: options), 1e-6)
        if compliance != 1, sLoad > s0, let neck {
            // The neck's growth from the load alone: measured from the same local-fill
            // coordinates at the free coordinate, so the compliance does not also scale
            // a neck vertex's local-fill lead or lag (that folded the flare at neck
            // softness 100 while gas arrived under a load).
            let p0 = localOffsets.map { offsetFrame(s0, $0) } ?? frame(s0)
            let pMax = keyframes.max
            func axis(_ p: [Vector2]) -> (j: Vector2, u: Vector2, length: Double) {
                let k = (p[neck.rootA] + p[neck.rootB]) * 0.5, j = (p[neck.endA] + p[neck.endB]) * 0.5
                let d = k - j, l = d.length
                return (j, l > 1e-12 ? d * (1 / l) : Vector2(x: 0, y: -1), l)
            }
            let a0 = axis(p0), aL = axis(loaded), aM = axis(pMax)
            let lengthening = aL.length - a0.length
            var c = compliance
            if c > 1, lengthening > 1e-12 { c = min(c, max(1, (aM.length - a0.length) / lengthening)) }
            for i in 0..<vertexCount where neck.weights[i] > 0 {
                let grown = (loaded[i] - aL.j).dot(aL.u) - (p0[i] - a0.j).dot(a0.u)
                loaded[i] += aL.u * ((c - 1) * neck.weights[i] * grown)
            }
        }
        let scale = ((target.area + load) / uniformArea).squareRoot()
        let center = ids.reduce(Vector2.zero) { $0 + loaded[$1] } / Double(ids.count)
        loaded = loaded.map { center + ($0 - center) * scale }
        guard scale.isFinite, loaded.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        gasLoadShapeCoordinate = sLoad
        return loaded
    }

    /// g = (dA/dP of the free membrane along its own authored path, from the current
    /// equilibrium toward MAX) x (dP/dA of the enclosed gas, isothermal, at the equilibrium).
    /// Under a held volume the gas pressure rises by its stiffness times the missing
    /// volume and the free membrane takes that pressure with its compliance, so it
    /// carries g / (1 + g) of the held volume. Only the selected reference laws are
    /// used. 0 when the pressure does not rise ahead on the path (the latex plateau,
    /// where the free membrane yields to any excess): the load then restores the whole
    /// held volume, up to the anti-windup bound.
    private func gasLoadRestoringGain(region: Region, target: SelectedDryTarget, options: SolverOptions) -> Double {
        guard let reference = region.selectedDryBinding?.evaluator else { return 0 }
        let env = selectedDryEnvironment
        let s0 = min(max(target.shapeCoordinate, -1), 1)
        let key = [s0.bitPattern, target.area.bitPattern, target.pressure.bitPattern, options.tensionScale.bitPattern,
                   region.thicknessScale.bitPattern, env.pressure.bitPattern, env.rt.bitPattern, region.liquidVolume.bitPattern]
        if let cache = gasLoadGainCache, cache.key == key { return cache.gain }
        var gain = 0.0
        // Chord over the first half of the remaining path to MAX: the response range of a
        // held balloon, short of the steep end of the latex curve at the MAX keyframe.
        if s0 < 1, let environment = try? BodyGasReference.Environment(pressure: env.pressure, rt: env.rt),
           let here = try? reference.evaluatePath(s: s0, environment: environment, tensionScale: options.tensionScale,
                                                  thicknessScale: region.thicknessScale),
           let ahead = try? reference.evaluatePath(s: s0 + 0.5 * (1 - s0), environment: environment,
                                                   tensionScale: options.tensionScale, thicknessScale: region.thicknessScale) {
            let dA = ahead.area.midpoint - here.area.midpoint, dP = ahead.pressure.midpoint - here.pressure.midpoint
            let gasVolume = region.gasVolume(area: target.area), dVdA = region.depth(area: target.area)
            if dA > 0, dP > 0, gasVolume > 0, dVdA > 0 {
                gain = dA / dP * (target.pressure + env.pressure) * dVdA / gasVolume
            }
        }
        if !gain.isFinite || gain < 0 { gain = 0 }
        gasLoadGainCache = (key, gain)
        return gain
    }

    /// Once per substep: integrate the held gas volume into the load (it grows while
    /// contact holds the contour inside its free equilibrium and the volume is not yet
    /// restored, falls when the free membrane overshoots) and relax it without contact.
    private func advanceGasLoad(dt: Double) {
        defer { gasLoadHeldNow = false; gasLoadDrive = 0; gasLoadHeld = 0 }
        guard dt > 0, gasLoadHeldNow else { return }
        // Steady state: load = g * (held volume still missing), i.e. the free membrane
        // carries the fraction g / (1 + g) of the held volume (g = gasLoadCompliance).
        let leak = gasLoadCompliance > 0 ? 1 / gasLoadCompliance : 0
        var rate = gasLoadDrive - leak * gasLoadArea
        // Anti-windup (confined balloon): the load relaxes to at most the bound.
        if gasLoadHeld > 0 { rate = min(rate, Self.gasLoadHeldBound * gasLoadHeld - gasLoadArea) }
        gasLoadArea = max(0, gasLoadArea + rate * dt / Self.gasLoadSeconds)
        let floor = (regions.first(where: { !$0.isThroat })?.standardArea ?? 0) * 1e-7
        if !(gasLoadArea > floor) { gasLoadArea = 0 }
    }

    /// Neck of any registered outline, from its authored standard keyframe: walk both
    /// sides away from the mouth region to where the section first reaches twice its
    /// narrowest width (tube end / flare start); weight 1 up to there, smoothly 0 over
    /// the next half neck length. No family or index tables.
    private func gasLoadNeck(_ keyframes: KeyframeSet) -> GasLoadNeck? {
        guard let nz = nozzle, regions.indices.contains(nz.regionIndex), keyframes.standard.count == vertexCount else { return nil }
        let mouth = regions[nz.regionIndex].vertexIDs
        guard mouth.count >= 2, let first = mouth.first, let last = mouth.last else { return nil }
        let key = keyframes.standard.count &* 31 &+ first &* 7 &+ last
        if let cache = gasLoadNeckCache, cache.key == key { return cache.neck }
        // The mouth runs first -> ... -> last; the neck leaves it in the other direction.
        let forward = nextVertex[first] == mouth[1]
        func awayA(_ v: Int) -> Int { forward ? prevVertex[v] : nextVertex[v] }
        func awayB(_ v: Int) -> Int { forward ? nextVertex[v] : prevVertex[v] }
        let S = keyframes.standard
        var weights = [Double](repeating: 0, count: vertexCount)
        var a = first, b = last, arcA = 0.0, arcB = 0.0, narrowest = Double.infinity, end = 0.0
        var sideA: [(Int, Double)] = [(a, 0)], sideB: [(Int, Double)] = [(b, 0)]
        for step in 0..<(vertexCount / 2) {
            let na = awayA(a), nb = awayB(b)
            guard na != b, nb != a, na != nb else { break }
            arcA += S[a].distance(to: S[na]); arcB += S[b].distance(to: S[nb])
            a = na; b = nb
            sideA.append((a, arcA)); sideB.append((b, arcB))
            let width = S[a].distance(to: S[b])
            narrowest = min(narrowest, width)
            if step >= 2, width >= 2 * narrowest { end = 0.5 * (arcA + arcB); break }
        }
        var neck: GasLoadNeck? = nil
        if end > 0 {
            for (v, arc) in sideA + sideB {
                let t = arc / end
                let f = min(max((t - 1) / 0.5, 0), 1)
                weights[v] = max(weights[v], 1 - f * f * (3 - 2 * f))
            }
            neck = GasLoadNeck(weights: weights, rootA: first, rootB: last, endA: a, endB: b)
        }
        gasLoadNeckCache = (key, neck)
        return neck
    }

    // MARK: Local fill (Q63/R09, Q82/R10)
    //
    // One cavity, one gas amount and one pressure: the gas model is unchanged. Where the
    // gas has arrived is a per-vertex coordinate on the same authored path (deflated ->
    // standard -> MAX) the uniform goal uses. While gas arrives from a source (the
    // nozzle, or the cursor held inside the balloon), each vertex follows the coordinate
    // the cavity had a delay ago: the time the gas takes to get there, proportional to a
    // narrow-weighted distance through the cavity (narrow parts count longer). The body
    // goal keeps exactly the uniform path area (the vertices that have the gas carry
    // what the lagging ones miss), so total gas and volume stay those of the gas model.
    // Once the gas stops every part has caught up after its delay and the goal is the
    // uniform shape again; falling gas (deflation, leak) is followed uniformly.
    // Everything comes from the asset's standard keyframe and nozzle; there is no
    // per-family data or code (a family's fill order follows from its outline).

    /// Gas is being added at `point` (world; a cursor inside this balloon) or through
    /// the nozzle (nil). Sets the source of the lag field; the gas itself is unchanged.
    func noteGasInjection(at point: Vector2?) {
        guard Self.localFillEnabled, let keyframes = localNeckKeyframes,
              let geometry = localFillGeometry(keyframes), workingPositions.count == vertexCount else { return }
        let n = vertexCount
        let widest = geometry.width.max() ?? 0
        func cost(_ w: Double) -> Double { pow(widest / w, Self.localFillNarrowExponent) }
        var distance = [Double](repeating: .infinity, count: n)
        if let p = point {
            // Vertices around the cursor that the gas reaches straight through the cavity:
            // within twice the distance of the nearest one.
            let reach = workingPositions.map { p.distance(to: $0) }
            guard let nearest = reach.min(), nearest.isFinite else { return }
            for i in 0..<n where reach[i] <= 2 * nearest { distance[i] = (reach[i] - nearest) * cost(geometry.width[i]) }
        } else if let neck = gasLoadNeck(keyframes) {
            // Through the nozzle the gas reaches the cavity along the neck tube.
            for i in 0..<n where neck.weights[i] >= 1 { distance[i] = 0 }
        } else if let nz = nozzle, regions.indices.contains(nz.regionIndex) {
            for i in regions[nz.regionIndex].vertexIDs where i < n { distance[i] = 0 }
        }
        guard distance.contains(where: { $0.isFinite }) else { return }
        // Dijkstra over the outline and its inscribed-circle chords (O(n^2), n ~ 300).
        var done = [Bool](repeating: false, count: n)
        for _ in 0..<n {
            var u = -1, best = Double.infinity
            for i in 0..<n where !done[i] && distance[i] < best { best = distance[i]; u = i }
            guard u >= 0 else { break }
            done[u] = true
            for (v, c) in geometry.neighbours[u] where best + c < distance[v] { distance[v] = best + c }
        }
        let arrival = distance.map { $0.isFinite ? Self.localFillSeconds * $0 / geometry.size : 0 }
        localFillDelay = localFillChannelDelays(geometry, arrival: arrival, key: localFillGeometryCache?.key ?? 0) ?? arrival
        localFillSourceIdle = 0
    }

    /// Width of the cavity at every vertex of the standard keyframe (diameter of the
    /// largest inscribed circle touching it, lightly smoothed along the outline) and the
    /// path graph: outline edges plus a chord to where that circle touches the outline
    /// again, each weighted by the narrow-part resistance.
    private func localFillGeometry(_ keyframes: KeyframeSet) -> LocalFillGeometry? {
        let S = keyframes.standard
        let key = S.count &* 31 &+ Int(truncatingIfNeeded: S.first?.x.bitPattern ?? 0)
        if let cache = localFillGeometryCache, cache.key == key { return cache.geometry }
        var geometry: LocalFillGeometry? = nil
        defer { localFillGeometryCache = (key, geometry) }
        let n = vertexCount
        guard S.count == n, n >= 3, let installed = dryReferenceInstallation, regions.indices.contains(installed.bodyIndex) else { return nil }
        let orientation: [Double] = loopRanges.enumerated().map { li, range in
            var twice = 0.0
            for v in range.start..<(range.start + range.count) { twice += S[v].cross(S[nextVertex[v]]) }
            return (twice >= 0 ? 1 : -1) * (li == 0 ? 1 : -1)
        }
        var radius = [Double](repeating: .infinity, count: n), touch = Array(0..<n)
        for i in 0..<n {
            let chord = S[nextVertex[i]] - S[prevVertex[i]], length = chord.length
            guard length > 1e-12, let li = loopRanges.firstIndex(where: { i >= $0.start && i < $0.start + $0.count }) else { continue }
            let inward = Vector2(x: -chord.y, y: chord.x) * (orientation[li] / length)
            for j in 0..<n where j != i {
                let d = S[j] - S[i], dn = d.dot(inward)
                guard dn > 1e-12 else { continue }
                let r = d.dot(d) / (2 * dn)
                if r < radius[i] { radius[i] = r; touch[i] = j }
            }
        }
        var width = radius.map { 2 * $0 }
        guard width.allSatisfy({ $0.isFinite && $0 > 0 }) else { return nil }
        for _ in 0..<2 { width = (0..<n).map { (width[prevVertex[$0]] + 2 * width[$0] + width[nextVertex[$0]]) / 4 } }
        let widest = width.max() ?? 0
        let size = abs(regions[installed.bodyIndex].signedBoundaryArea(in: S)).squareRoot()
        guard widest > 0, size.isFinite, size > 0 else { return nil }
        func cost(_ w: Double) -> Double { pow(widest / w, Self.localFillNarrowExponent) }
        var neighbours = [[(Int, Double)]](repeating: [], count: n), lengths = neighbours
        for i in 0..<n {
            let j = nextVertex[i], l = S[i].distance(to: S[j]), e = l * cost(0.5 * (width[i] + width[j]))
            neighbours[i].append((j, e)); neighbours[j].append((i, e))
            lengths[i].append((j, l)); lengths[j].append((i, l))
            let k = touch[i]
            if k != i {
                let lk = S[i].distance(to: S[k]), c = lk * cost(width[i])
                neighbours[i].append((k, c)); neighbours[k].append((i, c))
                lengths[i].append((k, lk)); lengths[k].append((i, lk))
            }
        }
        geometry = LocalFillGeometry(width: width, neighbours: neighbours, size: size, lengths: lengths)
        return geometry
    }

    /// Internal gas channel (Q82): extra delay (s) before each vertex follows the gas that
    /// has reached it. The arrival itself is unchanged (the gas passes on to the parts beyond
    /// at its own delay); a part narrower than a wider chamber that the gas reaches after it,
    /// within `localFillChannelReach` own widths through the cavity, swells only later, by
    /// `localFillChannel` x `localFillSeconds` x ln(chamber width / own width): the chamber,
    /// which needs less pressure to stretch (Laplace), takes the gas first. Parts with no
    /// wider chamber beyond them (along a narrowing channel, at the far end, at the source)
    /// keep their arrival. Everything comes from the standard keyframe and the source.
    private func localFillChannelDelays(_ geometry: LocalFillGeometry, arrival delay: [Double], key: Int) -> [Double]? {
        let n = vertexCount, reach = Self.localFillChannelReach
        guard Self.localFillChannel > 0, reach > 0, delay.count == n, geometry.width.count == n else { return nil }
        let near: [[Int]]
        if let cache = localFillReachCache, cache.key == key, cache.reach.bitPattern == reach.bitPattern, cache.near.count == n {
            near = cache.near
        } else {
            // Bounded Dijkstra in plain length from every vertex (each touches a few dozen).
            var lists = [[Int]](repeating: [], count: n)
            var distance = [Double](repeating: .infinity, count: n)
            for i in 0..<n {
                let radius = reach * geometry.width[i]
                var open = [i], seen = [i]
                distance[i] = 0
                while let u = open.min(by: { distance[$0] < distance[$1] }) {
                    open.removeAll { $0 == u }
                    for (v, l) in geometry.lengths[u] where distance[u] + l <= radius && distance[u] + l < distance[v] {
                        if distance[v] == .infinity { seen.append(v) }
                        distance[v] = distance[u] + l
                        if !open.contains(v) { open.append(v) }
                    }
                }
                lists[i] = seen
                for v in seen { distance[v] = .infinity }
            }
            near = lists
            localFillReachCache = (key, reach, lists)
        }
        let unit = Self.localFillChannel * Self.localFillSeconds, cap = Self.localFillChannelCap
        // Options (A/B): the neck tube and its flare keep their own timing (neck rules); near
        // the source the injected gas is there at once (no part waits longer than `cap` times
        // the time the gas took to reach it).
        let neck = Self.localFillChannelSkipsNeck ? (localNeckKeyframes.flatMap { gasLoadNeck($0)?.weights } ?? []) : []
        return (0..<n).map { i in
            if i < neck.count, neck[i] > 0 { return delay[i] }
            var chamber = geometry.width[i]
            for j in near[i] where delay[j] > delay[i] { chamber = max(chamber, geometry.width[j]) }
            let wait = unit * log(chamber / geometry.width[i])
            return delay[i] + (cap > 0 ? min(wait, cap * delay[i]) : wait)
        }
    }

    /// The body goal with the local fill: every vertex at its own coordinate (its lag
    /// plus one common shift) so that the outline keeps the uniform path area at the
    /// current coordinate. The neck lags like any other part of the skin (keeping it on
    /// the uniform path made a sharp step at its flare whenever the body next to it
    /// lagged), but it takes the shift only up to the standard shape: the shift carries
    /// the volume the lagging parts miss, and the narrow neck tube holds almost none.
    /// Below standard its authored path hardly moves, so there the shift only keeps it
    /// with the flare; beyond standard the tube lengthens and widens fast, and taking the
    /// shift there threw the knot ahead of the cavity (10-13 mm per frame at the start of
    /// a MAX ramp, 2-3 mm more than without the local fill). Never taking it put the
    /// flare out of step with the tube while filling from empty (more junction teeth).
    /// The tube weight fades into the body over the flare, and the field is limited as
    /// `localFillLimit` says. nil when there is no lag (the uniform goal stays exact).
    private func localFillPoints(region: Region, keyframes: KeyframeSet) -> (points: [Vector2], area: Double, offsets: [Double])? {
        guard Self.localFillEnabled, let state = localFillLag, state.count == vertexCount,
              keyframes.standard.count == vertexCount, localFillCoordinate.isFinite else { return nil }
        let s0 = localFillCoordinate, n = vertexCount
        // Pressure model: the goal shows the state within what the outline can carry without
        // folding: no part more than its own fill ahead of the cavity, none below
        // `localFillLeastShare` of it (the arrival model's bound).
        let lag: [Double]
        if Self.localFillPressureModel {
            let lower = -1 + Self.localFillLeastShare * (min(s0, 0) + 1), upper = s0 + Self.localFillAhead * (s0 + 1)
            lag = state.map { min(max($0, lower), upper) }
        } else { lag = state }
        let mode = Self.localFillNeckShiftMode
        let chain = Self.localFillChainPlacement
        // The goal is rebuilt several times per substep from the same inputs.
        let paths = [keyframes.deflated, keyframes.standard, keyframes.max]
        if let cache = localFillGoalCache, cache.s0.bitPattern == s0.bitPattern, cache.mode == mode, cache.chain == chain,
           cache.edge.bitPattern == Self.localFillEdgeNow.bitPattern, cache.region == ObjectIdentifier(region),
           cache.lag == lag, cache.keyframes == paths { return cache.result }
        if localFillScratch.count != n { localFillScratch = [Vector2](repeating: .zero, count: n) }
        for i in 0..<n { localFillScratch[i] = keyframes.position(i, s: s0) }
        let want = region.signedBoundaryArea(in: localFillScratch)
        guard want.isFinite, want > 0 else { return nil }
        var limits = localFillEdgeLimits(uniform: localFillScratch, keyframes: keyframes)
        // Pressure model: near empty the latex is slack and buckles (neck hooks in the first
        // puff) where the goal asks for different edge lengths, so the edge change it may show
        // grows with the stretch, reaching its full share `localFillSlackRamp` of the way to
        // standard.
        if Self.localFillPressureModel, Self.localFillSlackRamp > 0, s0 < Self.localFillSlackRamp - 1 {
            let scale = max(s0 + 1, 0) / Self.localFillSlackRamp
            for i in 0..<n { limits[i] *= scale }
        }
        let tube = mode != 0 ? (gasLoadNeck(keyframes)?.weights ?? []) : []
        let weight = (0..<n).map { i in i < tube.count ? min(max(tube[i], 0), 1) : 0 }
        // One set of buffers for every evaluation of the bisection.
        var c = [Double](repeating: 0, count: n), lower = c, upper = c
        func field(_ shift: Double) {
            for i in 0..<n {
                let free = lag[i] + shift
                // The tube follows the shift only up to the standard shape (mode 2), where
                // its authored path hardly moves; beyond it, it keeps its own coordinate.
                let tubeCoordinate = mode == 1 ? lag[i] : (shift > 0 ? max(lag[i], min(free, 0)) : free)
                c[i] = min(max(weight[i] * tubeCoordinate + (1 - weight[i]) * free, -1), 1)
            }
            localFillLimit(&c, limits: limits, lower: &lower, upper: &upper)
        }
        func excess(_ shift: Double) -> Double {
            field(shift)
            if chain { localFillPlace(c, keyframes: keyframes, into: &localFillScratch) } else {
                for i in 0..<n { localFillScratch[i] = keyframes.position(i, s: c[i]) }
            }
            return region.signedBoundaryArea(in: localFillScratch) - want
        }
        // The neck does not move with the shift, so the bracket reaches past the
        // largest lag (coordinates are clamped to the path at 1).
        var lo = min(0, s0 - (lag.max() ?? s0)), hi = max(0, s0 - (lag.min() ?? s0)) + 1
        var shift: Double
        var fLo = excess(lo), fHi = fLo < 0 ? excess(hi) : 0
        if !(fLo < 0) { shift = lo } else if !(fHi > 0) { shift = hi } else {
            // The area grows monotonically and smoothly with the shift: bracketed regula
            // falsi (Illinois) needs a handful of evaluations where bisection needed ~35.
            // 1e-10 of the path is far below a micrometre of outline.
            shift = 0.5 * (lo + hi)
            var side = 0
            for _ in 0..<60 where hi - lo > 1e-10 {
                var next = (lo * fHi - hi * fLo) / (fHi - fLo)
                if !(next > lo && next < hi) { next = 0.5 * (lo + hi) }
                let f = excess(next)
                shift = next
                if f == 0 { break }
                if f < 0 {
                    lo = next; fLo = f
                    if side == -1 { fHi *= 0.5 }
                    side = -1
                } else {
                    hi = next; fHi = f
                    if side == 1 { fLo *= 0.5 }
                    side = 1
                }
                if abs(f) <= want * 1e-12 { break }
            }
        }
        field(shift)
        let offsets = (0..<n).map { c[$0] - s0 }
        var points: [Vector2]
        if chain { points = localFillScratch; localFillPlace(c, keyframes: keyframes, into: &points) } else {
            points = (0..<n).map { keyframes.position($0, s: s0 + offsets[$0]) }
        }
        let area = region.signedBoundaryArea(in: points)
        guard area.isFinite, area > 0, shift.isFinite, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        localFillGoalCache = (s0, lag, mode, chain, Self.localFillEdgeNow, ObjectIdentifier(region), paths, (points, area, offsets))
        return (points, area, offsets)
    }

    /// Chain placement of a coordinate field (`localFillChainPlacement`): every outline edge
    /// takes its authored vector at its own coordinate (the mean of its ends) and the
    /// outline is the chain of those edges from the mouth, so a part is carried by the
    /// inflation of the parts between it and the knot and keeps its own fill's shape where
    /// it sits (a closed head hangs, small, at the end of its opened stem instead of at
    /// its own deflated place across that stem). Where the field varies, the two sides of
    /// a part disagree by its width change; that closure is spread over the body edges in
    /// proportion to their length (the mouth and the neck tube keep their authored edges:
    /// spreading it there too put a hook at the knot lip in the first frames from empty,
    /// where the nozzle terminal is fitted to the mouth). A loop without the mouth (a hole)
    /// keeps the mean place of its per-vertex positions. A uniform field gives exactly the
    /// authored shape at that coordinate.
    private func localFillPlace(_ c: [Double], keyframes: KeyframeSet, into points: inout [Vector2]) {
        let n = vertexCount
        guard c.count == n else { return }
        if points.count != n { points = [Vector2](repeating: .zero, count: n) }
        if localFillEdgeScratch.count != n { localFillEdgeScratch = [Vector2](repeating: .zero, count: n) }
        let mouth = nozzle.flatMap { regions.indices.contains($0.regionIndex) ? regions[$0.regionIndex].vertexIDs.first : nil }
        let tube = gasLoadNeck(keyframes)?.weights ?? []
        func share(_ i: Int, _ d: Vector2) -> Double {
            let j = nextVertex[i], w = i < tube.count && j < tube.count ? max(tube[i], tube[j]) : 0
            return d.length * (1 - min(max(w, 0), 1))
        }
        for range in loopRanges where range.count >= 2 {
            let end = range.start + range.count
            let anchored = mouth.map { $0 >= range.start && $0 < end } ?? false
            let a = anchored ? mouth! : range.start
            var closure = Vector2.zero, length = 0.0, i = a
            for _ in 0..<range.count {
                let j = nextVertex[i], s = 0.5 * (c[i] + c[j])
                let d = keyframes.position(j, s: s) - keyframes.position(i, s: s)
                localFillEdgeScratch[i] = d; closure = closure + d; length += share(i, d)
                i = j
            }
            // The mouth and the neck tube keep their authored edges (the nozzle terminal is
            // fitted to the mouth); the closure goes to the body.
            var x = keyframes.position(a, s: c[a])
            i = a
            for _ in 0..<range.count {
                points[i] = x
                let d = localFillEdgeScratch[i]
                x = x + d - closure * (length > 0 ? share(i, d) / length : 1 / Double(range.count))
                i = nextVertex[i]
            }
            if !anchored {
                var mean = Vector2.zero
                for v in range.start..<end { mean = mean + (keyframes.position(v, s: c[v]) - points[v]) }
                mean = mean * (1 / Double(range.count))
                for v in range.start..<end { points[v] = points[v] + mean }
            }
        }
    }

    /// Largest coordinate difference along each edge (edge i -> nextVertex[i]) of the
    /// local-fill field: `localFillEdgeChange` of the edge's uniform goal length over the
    /// faster of its two vertices' authored path displacements (per unit coordinate).
    private func localFillEdgeLimits(uniform: [Vector2], keyframes: KeyframeSet) -> [Double] {
        let n = vertexCount
        var limit = [Double](repeating: .infinity, count: n)
        guard uniform.count == n, Self.localFillEdgeNow > 0 else { return limit }
        func pathSpeed(_ i: Int) -> Double {
            max(keyframes.standard[i].distance(to: keyframes.deflated[i]), keyframes.max[i].distance(to: keyframes.standard[i]))
        }
        for i in 0..<n {
            let j = nextVertex[i], speed = max(pathSpeed(i), pathSpeed(j))
            if speed > 1e-12 { limit[i] = Self.localFillEdgeNow * uniform[i].distance(to: uniform[j]) / speed }
        }
        return limit
    }

    /// The coordinate field as the goal uses it: no goal edge changes by more than
    /// `localFillEdgeChange` of its uniform length because its two ends sit at different
    /// path coordinates. Along a narrow part (the neck, the flare into the body) the
    /// delay rises steeply, and near the end of the path (MAX) the leading parts stop
    /// while a lagging ear still moves, so neighbouring vertices got coordinates far
    /// apart: the goal itself folded (sharp neck-junction vertices during puffs) or
    /// bunched its vertices (an ear fluttering 10-16 mm per frame near MAX). The field is
    /// the mean of its largest lower and smallest upper envelope with the edge slopes of
    /// `localFillEdgeLimits`, so it stays between its own extremes, keeps their order
    /// (monotone in the input) and is unchanged wherever it is already gentle.
    private func localFillLimit(_ field: inout [Double], limits limit: [Double], lower: inout [Double], upper: inout [Double]) {
        let n = vertexCount
        guard field.count == n, limit.count == n, lower.count == n, upper.count == n, Self.localFillEdgeNow > 0 else { return }
        for i in 0..<n { lower[i] = field[i]; upper[i] = field[i] }
        for range in loopRanges where range.count >= 2 {
            // One turn each way from the loop's lowest (highest) value settles the lower
            // (upper) envelope: that value never changes, so no shorter path wraps past it.
            var low = range.start, high = range.start
            for i in range.start..<(range.start + range.count) {
                if field[i] < field[low] { low = i }
                if field[i] > field[high] { high = i }
            }
            var i = low
            for _ in 0..<range.count { let j = nextVertex[i]; lower[j] = min(lower[j], lower[i] + limit[i]); i = j }
            i = low
            for _ in 0..<range.count { let j = prevVertex[i]; lower[j] = min(lower[j], lower[i] + limit[j]); i = j }
            i = high
            for _ in 0..<range.count { let j = nextVertex[i]; upper[j] = max(upper[j], upper[i] - limit[i]); i = j }
            i = high
            for _ in 0..<range.count { let j = prevVertex[i]; upper[j] = max(upper[j], upper[i] - limit[j]); i = j }
        }
        for i in 0..<n { field[i] = 0.5 * (lower[i] + upper[i]) }
    }

    /// Once per substep: while the uniform coordinate rises, every vertex follows the
    /// coordinate it had its own delay ago (the gas arriving there), smoothed by the
    /// material response time and never moving back; when the coordinate falls every
    /// vertex follows it at once. The state is dropped when everything has arrived.
    private func advanceLocalFill(dt: Double) {
        if Self.localFillPressureModel { advanceLocalFillPressure(dt: dt); return }
        let s = localFillCoordinate, previous = localFillLastCoordinate
        localFillLastCoordinate = s
        guard Self.localFillEnabled, dt > 0, s.isFinite else { clearLocalFill(); return }
        let rising = previous.isFinite && s > previous
        let n = vertexCount
        if localFillLag == nil {
            guard let delay = localFillDelay else { return }
            guard rising, delay.count == n else {
                // A source the gas never came from expires after its own longest delay.
                localFillSourceIdle += dt
                if localFillSourceIdle > (delay.max() ?? 0) + Self.localFillResponseSeconds { localFillDelay = nil }
                return
            }
            localFillLag = [Double](repeating: previous, count: n)
            localFillClock = 0; localFillHistory = [0, previous]
        }
        guard var q = localFillLag, q.count == n, localFillHistory.count >= 2 else { clearLocalFill(); return }
        if rising { localFillSourceIdle = 0 }
        let delay = localFillDelay?.count == n ? localFillDelay! : [Double](repeating: 0, count: n)
        localFillClock += dt
        localFillHistory += [localFillClock, s]
        // Keep the history back to the longest delay (one entry at or before it).
        let horizon = localFillClock - (delay.max() ?? 0)
        var first = 0
        while first + 2 < localFillHistory.count, localFillHistory[first + 2] <= horizon { first += 2 }
        if first > 0 { localFillHistory.removeFirst(first) }
        let history = localFillHistory, entries = history.count / 2
        func coordinate(at time: Double) -> Double {
            if time <= history[0] { return history[1] }
            var lo = 0, hi = entries - 1
            if time >= history[2 * hi] { return history[2 * hi + 1] }
            while hi - lo > 1 { let mid = (lo + hi) / 2; if history[2 * mid] <= time { lo = mid } else { hi = mid } }
            let t0 = history[2 * lo], t1 = history[2 * hi]
            let f = t1 > t0 ? (time - t0) / (t1 - t0) : 1
            return history[2 * lo + 1] + (history[2 * hi + 1] - history[2 * lo + 1]) * f
        }
        let follow = -expm1(-dt / Self.localFillResponseSeconds)
        // Below standard no part keeps less than a fixed share of the fill the cavity has.
        let least = -1 + Self.localFillLeastShare * (min(s, 0) + 1)
        var spread = 0.0
        for i in 0..<n {
            let arrived = min(coordinate(at: localFillClock - delay[i]), s)
            if arrived > q[i] { q[i] += (arrived - q[i]) * follow }
            q[i] = min(max(q[i], least), s)
            spread = max(spread, s - q[i])
        }
        let pending = s - coordinate(at: horizon)
        if spread > Self.localFillSettled || pending > Self.localFillSettled { localFillLag = q; return }
        localFillLag = nil; localFillHistory = []; localFillClock = 0
        if !rising { localFillDelay = nil }
    }

    private func clearLocalFill() {
        localFillLag = nil; localFillDelay = nil; localFillHistory = []; localFillClock = 0; localFillSourceIdle = 0
    }

    // MARK: Local fill from the latex pressure response (R09 "narrow-part resistance and the
    // bathtub material response decide the visible order"; user 2026-12-04: LH fills almost
    // completely, the pressure then opens LS, the opened part advances like a neck to RH,
    // which opens quickly while the rest shrinks back a little, then all grow together).
    //
    // Each vertex has a coordinate q on its authored path (-1 deflated, 0 standard, 1 MAX)
    // and is a short latex tube of the cavity width w there (inscribed circle). Below the
    // standard shape it needs the overpressure p = h T(lambda) / (lambda r0) (LatexLaw tension,
    // tube hoop law), which rises to the opening peak near lambda 1.4, dips and rises again
    // (the bathtub); lambda runs from 1 (deflated) to its own standard stretch lambda_i.
    // The approved standard shape balances at one pressure: lambda_i follows from
    // T(lambda_i) = T(lambda_std) (w/W)^a (a = `localFillWidthExponent`), at least past its
    // dip so that the standard shape is a stable rest, and the thickness factor h follows from
    // that balance; each part hardens toward its own MAX. Above the standard shape every part
    // follows the widest part's curve, so once everything is open the authored path is the
    // rest shape at any gas amount.
    //
    // A closed part next to gas opens at the bulge propagation pressure (Maxwell's equal-area
    // pressure of its own curve), not at the peak of an isolated closed tube, and passes the
    // gas on once it is `localFillOpenFraction` of the way to its open point. The gas enters
    // at the neck tube (or the cursor source) and spreads only through open parts; a reached
    // part moves toward its balance with the shared pressure (never past it) and neighbouring
    // reached parts are coupled like one membrane. The shared pressure is the isothermal gas
    // law around the reference curve: where the open membrane cannot take the gas yet, the
    // gas is compressed and the pressure rises (bounded; P_atm / p_std is about 25).
    // The goal shape is `localFillPoints` with these coordinates as the lag.

    private func localFillPressureTables(_ keyframes: KeyframeSet, region: Region) -> LocalFillPressureTables? {
        let S = keyframes.standard, n = vertexCount
        let key = S.count &* 37 &+ Int(truncatingIfNeeded: S.first?.x.bitPattern ?? 0) &+ Int(Self.localFillWidthExponent * 1000) &+ Int(Self.localFillTubeWeight * 1e6)
        if let cache = localFillPressureCache, cache.key == key { return cache.tables }
        var tables: LocalFillPressureTables? = nil
        defer { localFillPressureCache = (key, tables) }
        guard S.count == n, keyframes.deflated.count == n, keyframes.max.count == n,
              let geometry = localFillGeometry(keyframes) else { return nil }
        let width = geometry.width
        let neck = gasLoadNeck(keyframes)
        let conduct = (0..<n).map { i in (neck?.weights[i] ?? 0) >= Self.localFillTubeWeight }
        guard conduct.contains(where: { !$0 }) else { return nil }
        let neighbours = geometry.lengths.map { Array(Set($0.map { $0.0 })).sorted() }
        var share = (0..<n).map { i in 0.25 * width[i] * (S[i].distance(to: S[nextVertex[i]]) + S[i].distance(to: S[prevVertex[i]])) }
        let total = share.reduce(0, +)
        guard total > 0 else { return nil }
        share = share.map { $0 / total }
        let areaD = region.signedBoundaryArea(in: keyframes.deflated), areaS = region.signedBoundaryArea(in: S)
        let areaM = region.signedBoundaryArea(in: keyframes.max)
        guard areaD > 0, areaS > areaD, areaM > areaS else { return nil }
        // Latex law (LatexLaw.calibrated): tension without the 2 t0 factor, hardening toward `limit`.
        let law = LatexLaw.calibrated, lstd = BalloonCalibration.lambdaStd, lmax = law.lambdaMax, ratioMax = lmax / lstd
        func tension(_ l: Double, _ limit: Double) -> Double {
            guard l > 1 else { return 0 }
            let x = min(max((l * l - 1) / (limit * limit - 1), 0), 0.999)
            return (law.c1 + law.c2 * l * l) * (1 - pow(l, -6)) / (1 - pow(x, law.hardenExponent))
        }
        let widest = (0..<n).filter { !conduct[$0] }.map { width[$0] }.max() ?? 0
        guard widest > 0 else { return nil }
        let a = min(max(Self.localFillWidthExponent, 0), 1), tStd = tension(lstd, lmax), pStd = 2 * tStd / widest
        // Smallest standard stretch past the dip of its own curve, plus 5 %.
        var floor = 1.6
        while floor < lstd, tension(floor, floor * ratioMax) / floor <= tension(floor - 0.01, floor * ratioMax) / (floor - 0.01) { floor += 0.005 }
        floor *= 1.05
        let g = Self.localFillTableSteps
        func coordinate(_ k: Int) -> Double { -1 + 2 * Double(k) / Double(g) }
        let reference: [Double] = (0...g).map { k in
            let q = coordinate(k), l = q <= 0 ? 1 + (lstd - 1) * (q + 1) : lstd + (lmax - lstd) * q
            return l <= 1 ? 0 : tension(l, lmax) / (l * widest / 2 / lstd)
        }
        var pressure = [[Double]](repeating: reference, count: n), openAt = [Double](repeating: -1, count: n)
        for i in 0..<n where !conduct[i] {
            let ratio = min(max(width[i], 1e-6), widest) / widest
            var stretch = lstd, limit = lmax
            for _ in 0..<8 {   // the limit depends on the stretch it sets
                var lo = 1.0, hi = limit
                for _ in 0..<60 { let m = 0.5 * (lo + hi); if tension(m, limit) < tStd * pow(ratio, a) { lo = m } else { hi = m } }
                stretch = 0.5 * (lo + hi); limit = stretch * ratioMax
            }
            if stretch < floor { stretch = floor; limit = floor * ratioMax }
            let r0 = max(width[i], 1e-6) / 2 / stretch, thickness = ratio * tStd / tension(stretch, limit)
            var row = reference
            for k in 0...(g / 2) {
                let l = 1 + (stretch - 1) * (coordinate(k) + 1)
                row[k] = l <= 1 ? 0 : thickness * tension(l, limit) / (l * r0)
            }
            // Maxwell propagation pressure between the opening peak and the dip.
            var peak = 0
            for k in 0...(g / 2) where row[k] > row[peak] { peak = k }
            var dip = peak
            for k in peak...(g / 2) where row[k] < row[dip] { dip = k }
            if row[dip] < row[peak] * (1 - 1e-9) {
                func excess(_ p: Double) -> (sum: Double, open: Int) {
                    var lo = 0; while lo < peak && row[lo] < p { lo += 1 }
                    var hi = dip; while hi < g && row[hi] < p { hi += 1 }
                    var sum = 0.0; for k in lo...hi { sum += p - row[k] }
                    return (sum, hi)
                }
                var lo = row[dip], hi = row[peak]
                for _ in 0..<50 { let m = 0.5 * (lo + hi); if excess(m).sum < 0 { lo = m } else { hi = m } }
                let front = 0.5 * (lo + hi), open = excess(front).open
                for k in 0...open { row[k] = min(row[k], front) }
                openAt[i] = coordinate(open)
            } else {
                openAt[i] = stretch > 1.4 ? 0.4 / (stretch - 1) - 1 : 0   // no opening peak before standard
            }
            pressure[i] = row
        }
        let physical = law.sphereOverpressure(lambda: lstd, r0: BalloonCalibration.standardBodyWidth / 2 / lstd)
        guard physical > 0 else { return nil }
        // Gas volume ~ area^1.5: one per cent of area is 1.5 per cent of volume.
        let stiffness = 1.5 * PhysicsConstants.standardAtmosphere / physical
        tables = LocalFillPressureTables(conduct: conduct, share: share, neighbours: neighbours, pressure: pressure,
            reference: reference, openAt: openAt, pStd: pStd, gasStiffness: stiffness, areaD: areaD, areaS: areaS, areaM: areaM)
        return tables
    }

    private static func localFillTable(_ row: [Double], _ q: Double) -> Double {
        let g = Double(localFillTableSteps), x = (min(max(q, -1), 1) + 1) * g / 2
        let k = min(Int(x), localFillTableSteps - 1), t = x - Double(k)
        return row[k] * (1 - t) + row[k + 1] * t
    }

    /// Once per substep (pressure model): advance the per-vertex coordinates under the shared
    /// gas pressure; dropped when every part matches the cavity coordinate.
    private func advanceLocalFillPressure(dt: Double) {
        let s0 = localFillCoordinate, previous = localFillLastCoordinate
        localFillLastCoordinate = s0
        let n = vertexCount
        guard Self.localFillEnabled, dt > 0, s0.isFinite, let keyframes = localNeckKeyframes,
              let installed = dryReferenceInstallation, regions.indices.contains(installed.bodyIndex),
              let tables = localFillPressureTables(keyframes, region: regions[installed.bodyIndex]) else { clearLocalFill(); return }
        let rising = previous.isFinite && s0 > previous
        if localFillDelay != nil {   // the injection source expires a second after the gas stops rising
            if rising { localFillSourceIdle = 0 } else { localFillSourceIdle += dt; if localFillSourceIdle > 1 { localFillDelay = nil } }
        }
        var q: [Double]
        if let lag = localFillLag, lag.count == n { q = lag } else {
            guard rising, localFillDelay != nil else { return }   // only an injection redistributes
            q = [Double](repeating: previous, count: n); localFillClock = 0
        }
        // While the gas leaves, every part above the cavity follows it down at once (as the
        // arrival model does); parts still closed below it wait until it reaches them.
        if previous.isFinite && s0 < previous {
            for i in 0..<n { q[i] = min(q[i], s0) }
            localFillClock = 0
            if (0..<n).allSatisfy({ abs(q[$0] - s0) < Self.localFillSettled }) { clearLocalFill() } else { localFillLag = q }
            return
        }
        // At rest: the cavity holds and nothing has moved for half a second.
        if previous.bitPattern == s0.bitPattern && localFillClock > 0.5 { return }
        func partArea(_ i: Int, _ c: Double) -> Double {
            tables.share[i] * (c <= 0 ? tables.areaD + (tables.areaS - tables.areaD) * (c + 1) : tables.areaS + (tables.areaM - tables.areaS) * c)
        }
        let target = (0..<n).reduce(0.0) { $0 + partArea($1, s0) }
        // Reach: the neck tube and the injection source, then through open parts.
        let source = localFillDelay.map { delay in (0..<n).map { delay.count == n && delay[$0] <= 1e-9 } } ?? [Bool](repeating: false, count: n)
        var reach = [Bool](repeating: false, count: n)
        var stack = (0..<n).filter { tables.conduct[$0] || source[$0] }
        for i in stack { reach[i] = true }
        while let u = stack.popLast() {
            guard tables.conduct[u] || source[u] || q[u] + 1 >= (tables.openAt[u] + 1) * Self.localFillOpenFraction else { continue }
            for v in tables.neighbours[u] where !reach[v] { reach[v] = true; stack.append(v) }
        }
        // A reached part relaxes toward its balance point p(c) = p (never past it) with the
        // material response time; the balance is looked for within `localFillReach` of the
        // part, which bounds how fast it opens (a whole part takes at least a quarter second).
        let pStd = tables.pStd, follow = -expm1(-dt / Self.localFillResponseSeconds), inc = 0.01
        // Each reached part walks from its coordinate in steps of `inc` up and down to the end
        // of its reach and stops before the first step whose pressure crosses the trial
        // pressure. That step is the first where the running maximum (up) or minimum (down) of
        // the pressure crosses it, so the walks are taken once per substep and every trial
        // pressure of the search below is a binary search along them.
        let steps = Int((Self.localFillReach / inc).rounded(.up)) + 2, stride = 2 * steps
        if localFillWalkCoordinate.count < n * stride {
            localFillWalkCoordinate = [Double](repeating: 0, count: n * stride); localFillWalkPressure = localFillWalkCoordinate
        }
        var startPressure = [Double](repeating: 0, count: n), upCount = [Int](repeating: 0, count: n), downCount = upCount
        for i in 0..<n where reach[i] && !tables.conduct[i] {
            let row = tables.pressure[i], c0 = q[i], base = i * stride
            startPressure[i] = Self.localFillTable(row, c0)
            var c = c0, k = 0, running = -Double.infinity
            let top = min(c0 + Self.localFillReach, 1)
            while c < top && k < steps {
                let next = min(c + inc, top)
                running = max(running, Self.localFillTable(row, next))
                localFillWalkCoordinate[base + k] = next; localFillWalkPressure[base + k] = running
                k += 1; c = next
            }
            upCount[i] = k
            c = c0; k = 0; running = .infinity
            let bottom = max(c0 - Self.localFillReach, -1)
            while c > bottom && k < steps {
                let next = max(c - inc, bottom)
                running = min(running, Self.localFillTable(row, next))
                localFillWalkCoordinate[base + steps + k] = next; localFillWalkPressure[base + steps + k] = running
                k += 1; c = next
            }
            downCount[i] = k
        }
        var moved = q
        func advance(_ p: Double) {
            for i in 0..<n {
                // The neck tube carries the gas and follows the cavity with the material response.
                guard reach[i], !tables.conduct[i] else { moved[i] = tables.conduct[i] ? q[i] + (s0 - q[i]) * follow : q[i]; continue }
                let c0 = q[i], up = p > startPressure[i]
                let base = i * stride + (up ? 0 : steps), count = up ? upCount[i] : downCount[i]
                var lo = 0, hi = count   // first step whose running pressure crosses p (count: none)
                while lo < hi {
                    let mid = (lo + hi) / 2, value = localFillWalkPressure[base + mid]
                    if up ? value > p : value < p { hi = mid } else { lo = mid + 1 }
                }
                let c = lo == 0 ? c0 : localFillWalkCoordinate[base + lo - 1]
                moved[i] = c0 + (c - c0) * follow
            }
        }
        let base = Self.localFillTable(tables.reference, s0), stiffness = tables.gasStiffness
        var lo = -2 * pStd, hi = (3 + 4 * stiffness) * pStd
        for _ in 0..<32 {
            let mid = 0.5 * (lo + hi)
            advance(mid)
            let area = (0..<n).reduce(0.0) { $0 + partArea($1, moved[$1]) }
            if mid < base + stiffness * pStd * (target / max(area, 1e-12) - 1) { lo = mid } else { hi = mid }
        }
        advance(0.5 * (lo + hi))
        // Membrane continuity among reached parts (implicit Jacobi, stable for any coupling).
        let a = dt * Self.localFillCoupling, start = moved
        for _ in 0..<10 {
            var next = moved
            for i in 0..<n where reach[i] && !tables.conduct[i] {
                var sum = 0.0, count = 0.0
                for j in tables.neighbours[i] where reach[j] && !tables.conduct[j] { sum += moved[j]; count += 1 }
                if count > 0 { next[i] = (start[i] + a * sum / count) / (1 + a) }
            }
            moved = next
        }
        var change = 0.0
        for i in 0..<n { moved[i] = min(max(moved[i], -1), 1); change = max(change, abs(moved[i] - q[i])) }
        localFillClock = change > 1e-7 ? 0 : localFillClock + dt
        if (0..<n).allSatisfy({ abs(moved[$0] - s0) < Self.localFillSettled }) {
            localFillLag = nil; localFillClock = 0
            if !rising { localFillDelay = nil }
            return
        }
        localFillLag = moved
    }

    private func storeSelectedTerminalGoal(_ area: Double) throws {
        guard let nz = nozzle, let reference = selectedTerminalReference else { return }
        let goal = try reference.geometry(atFilteredTerminalArea: area)
        var points = restPositions
        for (i, point) in goal.positionsByVertex { points[i] = Vector2(x: point.x, y: point.y) }
        selectedReferenceGoals[nz.regionIndex] = SelectedReferenceGoal(area: area, coordinate: goal.coordinate,
            points: points, edgeLengths: goal.lengthsByBoundaryEdge)
        regions[nz.regionIndex].targetArea = area
    }
    private func selectedTerminalArea(pressure: Double, options: SolverOptions) throws -> Double {
        guard let nz = nozzle, let reference = selectedTerminalReference else { throw SelectedDryReferenceFailure.wrongReference }
        let terminal = regions[nz.regionIndex]
        if let fixed = terminal.frozenArea { return fixed }
        if options.localNeckRigidMode { return terminal.area }
        let cap = terminal.deflatedArea * terminal.lambdaCap * terminal.lambdaCap
        if options.tensionScale == 0 {
            // Existing zero-tension mode: no positive membrane resistance.
            // A positive imposed pressure is bounded only by the existing cap.
            return pressure > 0 ? cap : reference.shapeDomainMinimumArea
        }
        return try reference.pressureReference.evaluate(pressure: pressure, mode: .elastic,
            tensionScale: options.tensionScale, terminalThickness: terminal.thicknessScale,
            existingRegionAreaCap: cap).cappedArea
    }
    private func prepareSelectedBodyTarget(env: GasEnvironment, options: SolverOptions) throws {
        guard let installed = dryReferenceInstallation else { return }
        try checkLocalMaterialState()
        selectedDryEnvironment = env
        let body = regions[installed.bodyIndex]
        body.area = body.signedBoundaryArea(in: workingPositions)
        body.perimeter = regionPerimeter(body)
        try body.prepareSelectedDryGeometry(points: workingPositions, provisional: true)
        let target = try body.resolveSelectedDryTarget(points: workingPositions, moles: body.moles, env: env, tensionScale: options.tensionScale)
        try storeSelectedBodyGoal(installed.bodyIndex, target: target, options: options)
        selectedBodyGoalMoles = body.moles
        if let nz = nozzle, selectedReferenceGoals[nz.regionIndex] == nil {
            try storeSelectedTerminalGoal(selectedTerminalArea(pressure: regions[nz.regionIndex].imposedPressure, options: options))
        }
    }
    func installSelectedPresetInflationExperimentPolicy(_ policy: SelectedDryPresetInflationExperimentPolicy) throws {
        try provenanceCheckLifecycleControl()
        guard provenancePhase == .building, provenanceOwner == nil, dryReferenceInstallation != nil,
              !selectedPresetInflationPolicyInstalled else { throw SelectedDryReferenceFailure.wrongReference }
        selectedPresetInflationPolicyInstalled = true
        selectedPresetInflationExperimentPolicy = policy
    }

    func installSelectedEmptyExperimentPolicy(_ policy: SelectedDryEmptyExperimentPolicy) throws {
        try provenanceCheckLifecycleControl()
        guard provenancePhase == .building, provenanceOwner == nil, dryReferenceInstallation != nil, !selectedEmptyPolicyInstalled else {
            throw SelectedDryReferenceFailure.wrongReference
        }
        selectedEmptyPolicyInstalled = true
        selectedEmptyExperimentPolicy = policy
    }

    func prepareSelectedGasReferenceBirth(env: GasEnvironment, options: SolverOptions) throws {
        try provenanceCheckLifecycleControl()
        guard provenancePhase == .building, provenanceOwner == nil, dryReferenceInstallation != nil else {
            throw LocalNeckMaterialRecipe.Failure.invalidMaterialState("selected reference birth preparation")
        }
        try prepareSelectedBodyTarget(env: env, options: options)
        if let installed = dryReferenceInstallation, let nz = nozzle, let target = regions[installed.bodyIndex].selectedDryTarget {
            regions[nz.regionIndex].imposedPressure = target.pressure
            try storeSelectedTerminalGoal(selectedTerminalArea(pressure: target.pressure, options: options))
        }
        prepareBending(options: options)
        try checkLocalMaterialState()
        updateMasses(env: env, options: options)
        try checkLocalMaterialState()
    }

    /// World-only between-frame command. The caller's execution lock serializes
    /// commands; the captured command thread must be the current physical executor.
    /// A closed owner has no persistent thread affinity (ordinary step may migrate).
    func setLocalNeckSoftness(_ value: Double, options: SolverOptions, commandThread: Thread) throws {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        guard commandThread === Thread.current,
              provenanceThread == nil || provenanceThread === Thread.current,
              !provenanceCallback, !provenanceProjectionCallback,
              ProvenanceThreadState.current.observationDepth == 0,
              ProvenanceThreadState.current.projectionDepth == 0,
              provenancePhase == .ready, provenanceOwner != nil,
              provenanceFrameID == nil, provenancePending == nil,
              provenanceFailureReason == nil, localNeckMaterialIdentity != nil else {
            throw LocalNeckMaterialRecipe.Failure.unsupportedControl("local softness command boundary")
        }
        let gain = try OrdinaryLocalNeckSoftness.stiffnessGain(value)
        try checkLocalMaterialState()
        if localNeckComplianceSoftness == value { return }
        // Resolve targets before mutation so cache failure cannot publish a new value.
        for edge in localNeckRestLengths.keys {
            guard localNeckTargetLength(edge: edge) != nil else {
                throw LocalNeckMaterialRecipe.Failure.invalidMaterialState("local softness target")
            }
        }
        let previousThread = provenanceThread
        provenanceThread = commandThread
        defer { provenanceThread = previousThread }
        localNeckComplianceSoftness = value
        localNeckComplianceScale = gain
        // Both iterative and implicit preparation consume these shared arrays.
        // Rebuild synchronously with actual current global options, not defaults.
        prepareBending(options: options)
    }

    /// Authored target-shape edge lengths, not a regional bulk strain. At exact N
    /// this is exactly N_e even when the selected reference is locally slack.
    func localNeckTargetLength(edge: Int) -> Double? {
        // Only the body index is needed; reading it does not copy the installation.
        if localNeckRestLengths[edge] != nil, let bodyIndex = dryReferenceInstallation?.bodyIndex {
            do {
                guard let goal = try selectedGoal(bodyIndex), let length = goal.edgeLengths[edge], length.isFinite, length > 0 else {
                    throw SelectedDryReferenceFailure.missingGeometry
                }
                return length
            } catch { abortSelectedGasReference(error); return nil }
        }
        guard localNeckRestLengths[edge] != nil else { return nil }
        if referenceNetVelocityBlendEnabled,referenceShapeEdgeTargets.count==vertexCount,
           referenceShapeEdgeTargets[edge]>0 {return referenceShapeEdgeTargets[edge]}

        guard let kf = localNeckKeyframes else { refuseLocalMaterial(.invalidMaterialState("missing keyframes")); return nil }
        let ri = edgeOwner[edge], region = regions[ri]
        let aT = max(region.targetArea ?? region.standardArea, selectedShapeMinimum(region))
        guard aT.isFinite && aT > 0 else { refuseLocalMaterial(.invalidMaterialState("invalid target area")); return nil }
        if localNeckTargetArea != aT || localNeckTargetLengths.count != localNeckRestLengths.count {
            localNeckTargetLengths.removeAll(keepingCapacity: true)
            let table = kf.areaTables[ri]
            let sk = KeyframeSet.shapeParameter(table: table, area: aT)
            let goalArea: Double
            if region.boundaryDomain != nil {
                goalArea = abs(region.signedBoundaryArea(in:(0..<vertexCount).map{kf.position($0,s:sk)}))
            } else {
                let goal=region.vertexIDs.map{kf.position($0,s:sk)}
                goalArea=abs(PolygonMath.signedArea(goal))
            }
            let scale = goalArea > 1e-12 ? (aT / goalArea).squareRoot() : 1
            for local in localNeckRestLengths.keys {
                localNeckTargetLengths[local] = kf.position(local, s: sk)
                    .distance(to: kf.position(nextVertex[local], s: sk)) * scale
            }
            localNeckTargetArea = aT
        }
        guard let target = localNeckTargetLengths[edge], target.isFinite, target > 0 else { refuseLocalMaterial(.invalidMaterialState("missing edge target")); return nil }
        return target
    }

    /// Edge-local constitutive ownership is shared by iterative and implicit
    /// bending via their common prepared vertex stiffness arrays.
    func localNeckEffectiveGain(options: SolverOptions) -> Double {
        // Rigid mode preserves the existing neutral mechanics without erasing
        // the selected local material setting used after the mode ends.
        options.localNeckRigidMode ? 1.0 : localNeckComplianceScale
    }

    func localNeckConstitutive(edge: Int, options: SolverOptions) -> (force: Double, stretch: Double)? {
        guard let target = localNeckTargetLength(edge: edge), let l0 = localNeckRestLengths[edge] else { return nil }
        let region = regions[edgeOwner[edge]]
        let lambda = referenceNetVelocityBlendEnabled ? target/l0:min(target/l0,law.lambdaMax)
        let span = max(region.standardArea * SoftBalloon.slackAreaFraction - selectedSlackMinimum(region), 1e-12)
        var slack = min(max((region.targetArea ?? region.standardArea) - selectedSlackMinimum(region), 0) / span, 1)
        slack = slack * slack * (3 - 2 * slack)
        let scale = 2 * region.depth() * options.tensionScale * region.thicknessScale
            * (region.edgeThicknessFactors[edge] ?? 1) * options.membraneBendingScale * slack * localNeckEffectiveGain(options: options)
        let material=referenceNetVelocityBlendEnabled ? referenceMaterialResponse(lambda):(law.tension(lambda),law.tensionSlope(at:lambda))
        return (material.0*scale,(lambda<1 ? 0:material.1)*scale)
    }
    // BEGIN transactional capture (generated by wf5/core/gen.py; Workflow 5 rollback, see eval-txn/README.md)
    /// Copies every stored member; the returned function assigns them back into THIS object.
    func transactionalCapture() -> () -> Void {
        let tx_workingPositions=workingPositions
        let tx_workingVelocities=workingVelocities
        let tx_workingPreviousPositions=workingPreviousPositions
        let tx_workingMasses=workingMasses
        let tx_selectedEmptyExperimentPolicy=selectedEmptyExperimentPolicy;let tx_selectedPresetInflationExperimentPolicy=selectedPresetInflationExperimentPolicy;let tx_selectedPresetInflationPolicyInstalled=selectedPresetInflationPolicyInstalled;let tx_selectedEmptyPolicyInstalled=selectedEmptyPolicyInstalled;let tx_selectedEmptyFreeContext=selectedEmptyFreeContext;let tx_selectedInstantaneousEmptyFilterCalls=selectedInstantaneousEmptyFilterCalls
        let tx_provenancePhase=provenancePhase;let tx_provenanceOwner=provenanceOwner;let tx_provenanceBudget=provenanceBudget;let tx_provenancePending=provenancePending;let tx_provenanceFrameID=provenanceFrameID;let tx_provenanceStandaloneMode=provenanceStandaloneMode
        let tx_provenanceStandaloneFrame=provenanceStandaloneFrame;let tx_provenanceThread=provenanceThread;let tx_provenanceCallback=provenanceCallback;let tx_provenanceProjectionCallback=provenanceProjectionCallback;let tx_provenanceCurrentNodes=provenanceCurrentNodes;let tx_provenanceCurrentPair=provenanceCurrentPair
        let tx_provenanceStoredWitness=provenanceStoredWitness;let tx_provenanceStoredFailure=provenanceStoredFailure;let tx_provenanceBuildingID=provenanceBuildingID;let tx_ownedLocalPointObservationOrdinal=ownedLocalPointObservationOrdinal
        let tx_provenanceDomainMetadata=provenanceDomainMetadata;let tx_selfCCDStartPositions=selfCCDStartPositions;let tx_regions=regions;let tx_restEdgeLengths=restEdgeLengths;let tx_latexMassPerVertex=latexMassPerVertex;let tx_workingExternalForces=workingExternalForces
        let tx_workingExtraVertexMass=workingExtraVertexMass;let tx_provenanceNozzle=provenanceNozzle;let tx_provenanceTied=provenanceTied;let tx_bendingGoal=bendingGoal;let tx_bendingLineForce=bendingLineForce;let tx_bendingLineStretch=bendingLineStretch
        let tx_bendingTargetReusePassActive=bendingTargetReusePassActive;let tx_bendingTargetsPreparedInPass=bendingTargetsPreparedInPass;let tx_bendingRegionForce=bendingRegionForce;let tx_bendingRegionStretch=bendingRegionStretch;let tx_bendingDelta=bendingDelta;let tx_bendingScale=bendingScale
        let tx_bendingGoalOwner=bendingGoalOwner;let tx_regionBendingStageFacts=regionBendingStageFacts;let tx_referencePredictedVelocities=referencePredictedVelocities;let tx_referenceShapeSubstepDT=referenceShapeSubstepDT;let tx_sharedFinalEndpointPrepared=sharedFinalEndpointPrepared;let tx_ownedSharedGeometryPending=ownedSharedGeometryPending
        let tx_ownedSharedContactEntry=ownedSharedContactEntry;let tx_authoredMouthMaterialModeApplied=authoredMouthMaterialModeApplied;let tx_referenceShapeEdgeTargets=referenceShapeEdgeTargets;let tx_referencePredictionAccounting=referencePredictionAccounting;let tx_membraneDelta=membraneDelta;let tx_bendingStrideCache=bendingStrideCache
        let tx_bendingRegionScale=bendingRegionScale;let tx_restArcPrefix=restArcPrefix;let tx_loopRestLength=loopRestLength;let tx_bendingThroatDistance=bendingThroatDistance;let tx_debugMaxEdge=debugMaxEdge;let tx_debugMaxBend=debugMaxBend
        let tx_debugEdgeAt=debugEdgeAt;let tx_debugBendAt=debugBendAt;let tx_neckMaskCache=neckMaskCache;let tx_neckMaskRing=neckMaskRing;let tx_neckMaskNozzle=neckMaskNozzle;let tx_lastEdgeStretchLimit=lastEdgeStretchLimit
        let tx_neckWidthCapCache=neckWidthCapCache;let tx_neckWidthCapKey=neckWidthCapKey;let tx_foldCrossSubsteps=foldCrossSubsteps;let tx_selfCCDWatch=selfCCDWatch;let tx_selfPenetrationFade=selfPenetrationFade;let tx_grabBrakeState=grabBrakeState
        let tx_selfPenetrationFadeDirection=selfPenetrationFadeDirection;let tx_selfContactGoal=selfContactGoal;let tx_smoothedDeformation=smoothedDeformation;let tx_cachedLoops=cachedLoops;let tx_hardContactPlanes=hardContactPlanes;let tx_invalidHardContactFeature=invalidHardContactFeature
        let tx_contactOrientationAttempts=contactOrientationAttempts;let tx_contactOrientationCommits=contactOrientationCommits;let tx_contactOrientationRejections=contactOrientationRejections;let tx_contactOrientationLastReason=contactOrientationLastReason;let tx_contactOrientationMaximumCorrection=contactOrientationMaximumCorrection;let tx_contactOrientationLastProposedCorrection=contactOrientationLastProposedCorrection
        let tx_contactOrientationMaximumProposedCorrection=contactOrientationMaximumProposedCorrection;let tx_ownedTerminalValueCapture=ownedTerminalValueCapture;let tx_terminalEpochMotionRejections=terminalEpochMotionRejections;let tx_terminalLastEpochMotionReason=terminalLastEpochMotionReason;let tx_terminalLastSharedNonlinearPasses=terminalLastSharedNonlinearPasses;let tx_terminalLastMotionCertificates=terminalLastMotionCertificates
        let tx_terminalEpochMotionCorrections=terminalEpochMotionCorrections;let tx_terminalLastEpochCorrectionDisplacement=terminalLastEpochCorrectionDisplacement;let tx_terminalFirstEpochMotionWitness=terminalFirstEpochMotionWitness;let tx_terminalEpochMotionWitnessesSkipped=terminalEpochMotionWitnessesSkipped;let tx_terminalCCDRejections=terminalCCDRejections;let tx_terminalLastReason=terminalLastReason
        let tx_useCurrentNumericalEndpoint=useCurrentNumericalEndpoint;let tx_currentNumericalEndpointWallPlanes=currentNumericalEndpointWallPlanes;let tx_currentEndpointConflictScans=currentEndpointConflictScans;let tx_currentOwnedEndpointDiagnostic=currentOwnedEndpointDiagnostic;let tx_currentOwnedEndpointHolds=currentOwnedEndpointHolds
        let tx_currentNumericalEndpointCommits=currentNumericalEndpointCommits;let tx_currentNumericalEndpointRepairs=currentNumericalEndpointRepairs;let tx_currentNumericalEndpointFailure=currentNumericalEndpointFailure;let tx_currentNumericalPhysicalDomain=currentNumericalPhysicalDomain;let tx_terminalLastCCDDisplacement=terminalLastCCDDisplacement;let tx_terminalLastRestorationDisplacement=terminalLastRestorationDisplacement
        let tx_terminalLastCombinedDisplacement=terminalLastCombinedDisplacement;let tx_terminalDisplacementBudgetDiagnostic=terminalDisplacementBudgetDiagnostic;let tx_terminalDisplacementBudgetRecorded=terminalDisplacementBudgetRecorded;let tx_terminalMaximumCombinedDisplacement=terminalMaximumCombinedDisplacement;let tx_contactOrientationLastOuterPasses=contactOrientationLastOuterPasses;let tx_contactOrientationLastQPPivots=contactOrientationLastQPPivots
        let tx_contactOrientationLastUnresolvedPriorCaps=contactOrientationLastUnresolvedPriorCaps;let tx_terminalCapRejectionWitnesses=terminalCapRejectionWitnesses;let tx_restorationRankRejectionWitnesses=restorationRankRejectionWitnesses;let tx_terminalCapWitnessesDropped=terminalCapWitnessesDropped;let tx_restorationRankWitnessesDropped=restorationRankWitnessesDropped;let tx_restorationDependentPivots=restorationDependentPivots
        let tx_restorationDependentDecisions=restorationDependentDecisions;let tx_restorationDependentDecisionsDropped=restorationDependentDecisionsDropped;let tx_restorationBudgetRejectionWitnesses=restorationBudgetRejectionWitnesses;let tx_restorationBudgetWitnessesDropped=restorationBudgetWitnessesDropped;let tx_terminalConstraintCalls=terminalConstraintCalls;let tx_terminalResidualCCDSeeds=terminalResidualCCDSeeds
        let tx_terminalFirstResidualCCDWitness=terminalFirstResidualCCDWitness;let tx_terminalResidualCCDWitnessesSkipped=terminalResidualCCDWitnessesSkipped;let tx_lastPenetration=lastPenetration;let tx_gasLoadContactBits=gasLoadContactBits;let tx_localFillLag=localFillLag;let tx_localFillDelay=localFillDelay;let tx_localFillHistory=localFillHistory;let tx_localFillClock=localFillClock;let tx_localFillSourceIdle=localFillSourceIdle;let tx_localFillCoordinate=localFillCoordinate;let tx_localFillLastCoordinate=localFillLastCoordinate;let tx_gasLoadArea=gasLoadArea;let tx_gasLoadShapeCoordinate=gasLoadShapeCoordinate;let tx_gasLoadHeldNow=gasLoadHeldNow;let tx_gasLoadDrive=gasLoadDrive;let tx_gasLoadHeld=gasLoadHeld;let tx_gasLoadCompliance=gasLoadCompliance;let tx_penetrationNow=penetrationNow;let tx_windowPenetrationNow=windowPenetrationNow;let tx_implicitMembraneScratch=implicitMembraneScratch
        let tx_implicitMaterialCaches=implicitMaterialCaches;let tx_numericalCurvatureYieldObservation=numericalCurvatureYieldObservation
        let tx_ordinaryMaterialArchive=ordinaryMaterialArchive;let tx_localNeckMaterialIdentity=localNeckMaterialIdentity;let tx_localNeckMaterialSizeScale=localNeckMaterialSizeScale;let tx_localNeckReservePolicy=localNeckReservePolicy;let tx_localNeckComplianceSoftness=localNeckComplianceSoftness;let tx_localNeckComplianceScale=localNeckComplianceScale
        let tx_localNeckStandardStrain=localNeckStandardStrain;let tx_localNeckRestLengths=localNeckRestLengths;let tx_localNeckKeyframes=localNeckKeyframes;let tx_localNeckTargetArea=localNeckTargetArea;let tx_localNeckTargetLengths=localNeckTargetLengths;let tx_localMaterialBirthWindowOpen=localMaterialBirthWindowOpen
        let tx_localMaterialFailure=localMaterialFailure;let tx_dryReferenceInstallation=dryReferenceInstallation;let tx_selectedTerminalReference=selectedTerminalReference;let tx_selectedReferenceGoals=selectedReferenceGoals;let tx_selectedDryEnvironment=selectedDryEnvironment;let tx_selectedBodyGoalMoles=selectedBodyGoalMoles
        let tx_materialPassUsesPreparedSelectedTargets=materialPassUsesPreparedSelectedTargets;let tx_materialTailRowCandidateEnabled=materialTailRowCandidateEnabled;let tx_materialTailRowCandidateProfile=materialTailRowCandidateProfile;let tx_materialTailRowCandidateRevision=materialTailRowCandidateRevision;let tx_materialTailRowCandidateBodyIndex=materialTailRowCandidateBodyIndex;let tx_selectedPassiveFilterCalls=selectedPassiveFilterCalls
        let tx_selectedPassiveFilterCertified=selectedPassiveFilterCertified;let tx_selectedPassiveFilterIdentity=selectedPassiveFilterIdentity;let tx_selectedPassiveFilterFailures=selectedPassiveFilterFailures;let tx_selectedPassiveFilterLastReceipt=selectedPassiveFilterLastReceipt;let tx_keyframeSet=keyframeSet
        let tx_ownedTerminalFailureObservation=ownedTerminalFailureObservation;let tx_ownedTerminalPendingObservation=ownedTerminalPendingObservation;let tx_ownedDryCyclePolicy=ownedDryCyclePolicy;let tx_ownedDryCyclePolicyInstalled=ownedDryCyclePolicyInstalled
        let tx_ownedPrepared=ownedPrepared;let tx_ownedAcceptedRegionSnapshots=ownedAcceptedRegionSnapshots;let tx_ownedAcceptedLambda=ownedAcceptedLambda
        let tx_ownedAcceptedOptical=ownedAcceptedOptical
        let tx_regions_c=regions.map{$0.transactionalCapture()}
        let tx_provenanceOwner_c=provenanceOwner?.transactionalCapture()
        let tx_provenanceRevision=provenanceRevision
        func transactionalRestore() {
            workingPositions=tx_workingPositions
            workingVelocities=tx_workingVelocities
            workingPreviousPositions=tx_workingPreviousPositions
            workingMasses=tx_workingMasses
            selectedEmptyExperimentPolicy=tx_selectedEmptyExperimentPolicy;selectedPresetInflationExperimentPolicy=tx_selectedPresetInflationExperimentPolicy;selectedPresetInflationPolicyInstalled=tx_selectedPresetInflationPolicyInstalled;selectedEmptyPolicyInstalled=tx_selectedEmptyPolicyInstalled;selectedEmptyFreeContext=tx_selectedEmptyFreeContext;selectedInstantaneousEmptyFilterCalls=tx_selectedInstantaneousEmptyFilterCalls
            provenancePhase=tx_provenancePhase;provenanceOwner=tx_provenanceOwner;provenanceBudget=tx_provenanceBudget;provenancePending=tx_provenancePending;provenanceFrameID=tx_provenanceFrameID;provenanceStandaloneMode=tx_provenanceStandaloneMode
            provenanceStandaloneFrame=tx_provenanceStandaloneFrame;provenanceThread=tx_provenanceThread;provenanceCallback=tx_provenanceCallback;provenanceProjectionCallback=tx_provenanceProjectionCallback;provenanceCurrentNodes=tx_provenanceCurrentNodes;provenanceCurrentPair=tx_provenanceCurrentPair
            provenanceStoredWitness=tx_provenanceStoredWitness;provenanceStoredFailure=tx_provenanceStoredFailure;provenanceBuildingID=tx_provenanceBuildingID;ownedLocalPointObservationOrdinal=tx_ownedLocalPointObservationOrdinal
            provenanceDomainMetadata=tx_provenanceDomainMetadata;selfCCDStartPositions=tx_selfCCDStartPositions;regions=tx_regions;restEdgeLengths=tx_restEdgeLengths;latexMassPerVertex=tx_latexMassPerVertex;workingExternalForces=tx_workingExternalForces
            workingExtraVertexMass=tx_workingExtraVertexMass;provenanceNozzle=tx_provenanceNozzle;provenanceTied=tx_provenanceTied;bendingGoal=tx_bendingGoal;bendingLineForce=tx_bendingLineForce;bendingLineStretch=tx_bendingLineStretch
            bendingTargetReusePassActive=tx_bendingTargetReusePassActive;bendingTargetsPreparedInPass=tx_bendingTargetsPreparedInPass;bendingRegionForce=tx_bendingRegionForce;bendingRegionStretch=tx_bendingRegionStretch;bendingDelta=tx_bendingDelta;bendingScale=tx_bendingScale
            bendingGoalOwner=tx_bendingGoalOwner;regionBendingStageFacts=tx_regionBendingStageFacts;referencePredictedVelocities=tx_referencePredictedVelocities;referenceShapeSubstepDT=tx_referenceShapeSubstepDT;sharedFinalEndpointPrepared=tx_sharedFinalEndpointPrepared;ownedSharedGeometryPending=tx_ownedSharedGeometryPending
            ownedSharedContactEntry=tx_ownedSharedContactEntry;authoredMouthMaterialModeApplied=tx_authoredMouthMaterialModeApplied;referenceShapeEdgeTargets=tx_referenceShapeEdgeTargets;referencePredictionAccounting=tx_referencePredictionAccounting;membraneDelta=tx_membraneDelta;bendingStrideCache=tx_bendingStrideCache
            bendingRegionScale=tx_bendingRegionScale;restArcPrefix=tx_restArcPrefix;loopRestLength=tx_loopRestLength;bendingThroatDistance=tx_bendingThroatDistance;debugMaxEdge=tx_debugMaxEdge;debugMaxBend=tx_debugMaxBend
            debugEdgeAt=tx_debugEdgeAt;debugBendAt=tx_debugBendAt;neckMaskCache=tx_neckMaskCache;neckMaskRing=tx_neckMaskRing;neckMaskNozzle=tx_neckMaskNozzle;lastEdgeStretchLimit=tx_lastEdgeStretchLimit
            neckWidthCapCache=tx_neckWidthCapCache;neckWidthCapKey=tx_neckWidthCapKey;foldCrossSubsteps=tx_foldCrossSubsteps;selfCCDWatch=tx_selfCCDWatch;selfPenetrationFade=tx_selfPenetrationFade;grabBrakeState=tx_grabBrakeState
            selfPenetrationFadeDirection=tx_selfPenetrationFadeDirection;selfContactGoal=tx_selfContactGoal;smoothedDeformation=tx_smoothedDeformation;cachedLoops=tx_cachedLoops;hardContactPlanes=tx_hardContactPlanes;invalidHardContactFeature=tx_invalidHardContactFeature
            contactOrientationAttempts=tx_contactOrientationAttempts;contactOrientationCommits=tx_contactOrientationCommits;contactOrientationRejections=tx_contactOrientationRejections;contactOrientationLastReason=tx_contactOrientationLastReason;contactOrientationMaximumCorrection=tx_contactOrientationMaximumCorrection;contactOrientationLastProposedCorrection=tx_contactOrientationLastProposedCorrection
            contactOrientationMaximumProposedCorrection=tx_contactOrientationMaximumProposedCorrection;ownedTerminalValueCapture=tx_ownedTerminalValueCapture;terminalEpochMotionRejections=tx_terminalEpochMotionRejections;terminalLastEpochMotionReason=tx_terminalLastEpochMotionReason;terminalLastSharedNonlinearPasses=tx_terminalLastSharedNonlinearPasses;terminalLastMotionCertificates=tx_terminalLastMotionCertificates
            terminalEpochMotionCorrections=tx_terminalEpochMotionCorrections;terminalLastEpochCorrectionDisplacement=tx_terminalLastEpochCorrectionDisplacement;terminalFirstEpochMotionWitness=tx_terminalFirstEpochMotionWitness;terminalEpochMotionWitnessesSkipped=tx_terminalEpochMotionWitnessesSkipped;terminalCCDRejections=tx_terminalCCDRejections;terminalLastReason=tx_terminalLastReason
            useCurrentNumericalEndpoint=tx_useCurrentNumericalEndpoint;currentNumericalEndpointWallPlanes=tx_currentNumericalEndpointWallPlanes;currentEndpointConflictScans=tx_currentEndpointConflictScans;currentOwnedEndpointDiagnostic=tx_currentOwnedEndpointDiagnostic;currentOwnedEndpointHolds=tx_currentOwnedEndpointHolds
            currentNumericalEndpointCommits=tx_currentNumericalEndpointCommits;currentNumericalEndpointRepairs=tx_currentNumericalEndpointRepairs;currentNumericalEndpointFailure=tx_currentNumericalEndpointFailure;currentNumericalPhysicalDomain=tx_currentNumericalPhysicalDomain;terminalLastCCDDisplacement=tx_terminalLastCCDDisplacement;terminalLastRestorationDisplacement=tx_terminalLastRestorationDisplacement
            terminalLastCombinedDisplacement=tx_terminalLastCombinedDisplacement;terminalDisplacementBudgetDiagnostic=tx_terminalDisplacementBudgetDiagnostic;terminalDisplacementBudgetRecorded=tx_terminalDisplacementBudgetRecorded;terminalMaximumCombinedDisplacement=tx_terminalMaximumCombinedDisplacement;contactOrientationLastOuterPasses=tx_contactOrientationLastOuterPasses;contactOrientationLastQPPivots=tx_contactOrientationLastQPPivots
            contactOrientationLastUnresolvedPriorCaps=tx_contactOrientationLastUnresolvedPriorCaps;terminalCapRejectionWitnesses=tx_terminalCapRejectionWitnesses;restorationRankRejectionWitnesses=tx_restorationRankRejectionWitnesses;terminalCapWitnessesDropped=tx_terminalCapWitnessesDropped;restorationRankWitnessesDropped=tx_restorationRankWitnessesDropped;restorationDependentPivots=tx_restorationDependentPivots
            restorationDependentDecisions=tx_restorationDependentDecisions;restorationDependentDecisionsDropped=tx_restorationDependentDecisionsDropped;restorationBudgetRejectionWitnesses=tx_restorationBudgetRejectionWitnesses;restorationBudgetWitnessesDropped=tx_restorationBudgetWitnessesDropped;terminalConstraintCalls=tx_terminalConstraintCalls;terminalResidualCCDSeeds=tx_terminalResidualCCDSeeds
            terminalFirstResidualCCDWitness=tx_terminalFirstResidualCCDWitness;terminalResidualCCDWitnessesSkipped=tx_terminalResidualCCDWitnessesSkipped;lastPenetration=tx_lastPenetration;gasLoadContactBits=tx_gasLoadContactBits;localFillLag=tx_localFillLag;localFillDelay=tx_localFillDelay;localFillHistory=tx_localFillHistory;localFillClock=tx_localFillClock;localFillSourceIdle=tx_localFillSourceIdle;localFillCoordinate=tx_localFillCoordinate;localFillLastCoordinate=tx_localFillLastCoordinate;gasLoadArea=tx_gasLoadArea;gasLoadShapeCoordinate=tx_gasLoadShapeCoordinate;gasLoadHeldNow=tx_gasLoadHeldNow;gasLoadDrive=tx_gasLoadDrive;gasLoadHeld=tx_gasLoadHeld;gasLoadCompliance=tx_gasLoadCompliance;penetrationNow=tx_penetrationNow;windowPenetrationNow=tx_windowPenetrationNow;implicitMembraneScratch=tx_implicitMembraneScratch
            implicitMaterialCaches=tx_implicitMaterialCaches;numericalCurvatureYieldObservation=tx_numericalCurvatureYieldObservation
            ordinaryMaterialArchive=tx_ordinaryMaterialArchive;localNeckMaterialIdentity=tx_localNeckMaterialIdentity;localNeckMaterialSizeScale=tx_localNeckMaterialSizeScale;localNeckReservePolicy=tx_localNeckReservePolicy;localNeckComplianceSoftness=tx_localNeckComplianceSoftness;localNeckComplianceScale=tx_localNeckComplianceScale
            localNeckStandardStrain=tx_localNeckStandardStrain;localNeckRestLengths=tx_localNeckRestLengths;localNeckKeyframes=tx_localNeckKeyframes;localNeckTargetArea=tx_localNeckTargetArea;localNeckTargetLengths=tx_localNeckTargetLengths;localMaterialBirthWindowOpen=tx_localMaterialBirthWindowOpen
            localMaterialFailure=tx_localMaterialFailure;dryReferenceInstallation=tx_dryReferenceInstallation;selectedTerminalReference=tx_selectedTerminalReference;selectedReferenceGoals=tx_selectedReferenceGoals;selectedDryEnvironment=tx_selectedDryEnvironment;selectedBodyGoalMoles=tx_selectedBodyGoalMoles
            materialPassUsesPreparedSelectedTargets=tx_materialPassUsesPreparedSelectedTargets;materialTailRowCandidateEnabled=tx_materialTailRowCandidateEnabled;materialTailRowCandidateProfile=tx_materialTailRowCandidateProfile;materialTailRowCandidateRevision=tx_materialTailRowCandidateRevision;materialTailRowCandidateBodyIndex=tx_materialTailRowCandidateBodyIndex;selectedPassiveFilterCalls=tx_selectedPassiveFilterCalls
            selectedPassiveFilterCertified=tx_selectedPassiveFilterCertified;selectedPassiveFilterIdentity=tx_selectedPassiveFilterIdentity;selectedPassiveFilterFailures=tx_selectedPassiveFilterFailures;selectedPassiveFilterLastReceipt=tx_selectedPassiveFilterLastReceipt;keyframeSet=tx_keyframeSet
            ownedTerminalFailureObservation=tx_ownedTerminalFailureObservation;ownedTerminalPendingObservation=tx_ownedTerminalPendingObservation;ownedDryCyclePolicy=tx_ownedDryCyclePolicy;ownedDryCyclePolicyInstalled=tx_ownedDryCyclePolicyInstalled
            ownedPrepared=tx_ownedPrepared;ownedAcceptedRegionSnapshots=tx_ownedAcceptedRegionSnapshots;ownedAcceptedLambda=tx_ownedAcceptedLambda
            ownedAcceptedOptical=tx_ownedAcceptedOptical
            
            for f in tx_regions_c {f()}
            tx_provenanceOwner_c?()
            provenanceRevision=tx_provenanceRevision
        }
        return transactionalRestore
    }
    // END transactional capture
}

// BEGIN additive helper-only exact-horizontal Free/disjoint construction.
// This extension must be appended to the exact5f SoftBalloon.swift file: private
// owner/root authentication stays in the source file that owns the actual body.
// No production proposal routing or physical acceptance method calls it.
extension SoftBalloon {
    // Distinct from directed-edge longitudinal demands and RestorationPair.sign.
    fileprivate struct RestorationFreeDisjointDemand: Hashable {
        let i: Int, j: Int, firstEndpoint: Int, secondEndpoint: Int
        let coordinate: Int, signedDirection: Int
    }
    private struct RestorationFreeDisjointProof {
        let owner: SparseContactCoverage
        let root: CoverageRoot
        let demands: [RestorationFreeDisjointDemand]
    }
    struct RestorationFreeDisjointConstruction {
        let rows: [RestorationRow]
        fileprivate let reconstruction: RestorationOrderedChartConstruction
        fileprivate let demands: [RestorationFreeDisjointDemand]

        func contains(delta: [Vector2], candidate: [Vector2]) -> Bool {
            reconstruction.contains(delta: delta, candidate: candidate)
        }
        func strictPositiveGaps(candidate: [Vector2]) -> Bool {
            guard candidate.count == reconstruction.anchor.count else { return false }
            do {
                for d in demands {
                    guard d.coordinate == 0, d.signedDirection == 1 || d.signedDirection == -1,
                          candidate.indices.contains(d.firstEndpoint), candidate.indices.contains(d.secondEndpoint) else { return false }
                    let gap: RestorationInterval
                    if d.signedDirection == 1 {
                        gap = try RestorationInterval(candidate[d.secondEndpoint].x) - RestorationInterval(candidate[d.firstEndpoint].x)
                    } else {
                        gap = try RestorationInterval(candidate[d.firstEndpoint].x) - RestorationInterval(candidate[d.secondEndpoint].x)
                    }
                    guard gap.lo > 0 else { return false }
                }
                return !demands.isEmpty
            } catch { return false }
        }
    }

    // Invoke only with the actual body and policy leases held. A detached owner
    // witness is data and cannot enter this private proof constructor.
    private func restorationHorizontalFreeDisjointProof(_ keys: [RestorationPairKey],
        reference: [Vector2], successors: [Int]) -> RestorationFreeDisjointProof? {
        guard !keys.isEmpty, keys.count <= 32, reference.count == vertexCount,
              reference.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              successors.count == reference.count, successors == nextVertex,
              provenanceFailureReason == nil, provenancePhase == .ready || provenancePhase == .open,
              provenanceThread == nil || provenanceThread === Thread.current,
              let owner = provenanceOwner, let root = owner.committed,
              // A genuine constructor-sealed generation1 Free root is already
              // authenticated. Only missing/uncommitted roots are excluded.
              root.generation > 0, root.bodyIncarnation == provenanceBuildingID,
              root.topologyVersion == 0, provenancePoseBitsEqual(root.poseBits, reference),
              root.eligibilityPolicy == provenancePolicy(), let authenticatedPairs = try? provenancePairs(), root.pairs == authenticatedPairs,
              let current = try? owner.begin(epoch: provenancePoints(reference)), current === root else { return nil }
        var demands = Set<RestorationFreeDisjointDemand>()
        for key in Set(keys).sorted(by: { $0.i == $1.i ? $0.j < $1.j : $0.i < $1.i }) {
            guard reference.indices.contains(key.i), reference.indices.contains(key.j), key.i < key.j,
                  reference.indices.contains(successors[key.i]), reference.indices.contains(successors[key.j]),
                  isTrueSelfIntersectionPair(key.i, key.j) else { return nil }
            let material = CoveragePair(key.i, successors[key.i], key.j, successors[key.j])
            guard Set(material.vertices).count == 4,
                  let state = try? owner.state(for: material, in: root), case .free = state else { return nil }
            do {
                let ids = material.vertices
                let y = try RestorationInterval(reference[ids[0]].y)
                for v in ids {
                    let dy = try RestorationInterval(reference[v].y) - y
                    guard dy.isExactZero else { return nil }
                }
                // Require actual nondegenerate source edges without assuming a
                // positive directed-edge order. All four cross gaps carry order.
                for e in [key.i, key.j] {
                    let dx = try RestorationInterval(reference[successors[e]].x) - RestorationInterval(reference[e].x)
                    guard dx.lo > 0 || dx.hi < 0 else { return nil }
                }
                let a = try RestorationIntervalVector(reference[key.i])
                let b = try RestorationIntervalVector(reference[successors[key.i]])
                let c = try RestorationIntervalVector(reference[key.j])
                let d = try RestorationIntervalVector(reference[successors[key.j]])
                let ab = try b - a, cd = try d - c
                let ca = try c - a, da = try d - a, ac = try a - c, bc = try b - c
                let determinants = try [ab.cross(ca), ab.cross(da), cd.cross(ac), cd.cross(bc)]
                guard determinants.allSatisfy({ $0.isExactZero }) else { return nil }
                var positive = true, negative = true
                for u in [key.i, successors[key.i]] {
                    for v in [key.j, successors[key.j]] {
                        let gap = try RestorationInterval(reference[v].x) - RestorationInterval(reference[u].x)
                        positive = positive && gap.lo > 0
                        negative = negative && gap.hi < 0
                    }
                }
                guard positive != negative else { return nil }
                let sign = positive ? 1 : -1
                for u in [key.i, successors[key.i]] {
                    for v in [key.j, successors[key.j]] {
                        demands.insert(RestorationFreeDisjointDemand(i: key.i, j: key.j,
                            firstEndpoint: u, secondEndpoint: v, coordinate: 0, signedDirection: sign))
                    }
                }
            } catch { return nil }
        }
        let ordered = demands.sorted {
            if $0.i != $1.i { return $0.i < $1.i }
            if $0.j != $1.j { return $0.j < $1.j }
            if $0.firstEndpoint != $1.firstEndpoint { return $0.firstEndpoint < $1.firstEndpoint }
            if $0.secondEndpoint != $1.secondEndpoint { return $0.secondEndpoint < $1.secondEndpoint }
            if $0.coordinate != $1.coordinate { return $0.coordinate < $1.coordinate }
            return $0.signedDirection < $1.signedDirection
        }
        guard !ordered.isEmpty, ordered.count <= 128 else { return nil }
        return RestorationFreeDisjointProof(owner: owner, root: root, demands: ordered)
    }

    // Construction data only. Positive gap/domain checks do not bypass full
    // physical owner admission, other pair/material gates or transaction commit.
    func restorationAuthenticatedHorizontalFreeDisjointRows(_ keys: [RestorationPairKey],
        reference: [Vector2], anchor: [Vector2], successors: [Int], correctionLimit: Double)
        -> RestorationFreeDisjointConstruction? {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        SoftBalloon.provenancePolicyLock.lock(); defer { SoftBalloon.provenancePolicyLock.unlock() }
        guard anchor.count == vertexCount, anchor.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              correctionLimit.isFinite, correctionLimit > 0, SoftBalloon.restorationFloatingPointSupported(),
              let proof = restorationHorizontalFreeDisjointProof(keys, reference: reference, successors: successors),
              provenanceOwner === proof.owner, proof.owner.committed === proof.root else { return nil }
        do {
            let radius = try RestorationInterval(2) * RestorationInterval(correctionLimit)
            let ids = Set(proof.demands.flatMap { [$0.firstEndpoint, $0.secondEndpoint] }).sorted()
            var boxes: [(Int, RestorationInterval, RestorationInterval)] = []
            var halfULPs: [Int: Double] = [:]
            for i in ids {
                let ax = try RestorationInterval(anchor[i].x), ay = try RestorationInterval(anchor[i].y)
                let xlo = try ax - radius, xhi = try ax + radius
                let ylo = try ay - radius, yhi = try ay + radius
                let x = try RestorationInterval(xlo.lo, xhi.hi), y = try RestorationInterval(ylo.lo, yhi.hi)
                let magnitude = Swift.max(abs(x.lo), abs(x.hi)).nextUp
                guard magnitude.isFinite, magnitude.nextUp.isFinite else { return nil }
                let h = SoftBalloon.halfULP(magnitude)
                guard h.isFinite, h >= 0 else { return nil }
                boxes.append((i, x, y)); halfULPs[i] = h
            }
            var rows: [RestorationRow] = []
            for d in proof.demands {
                guard d.coordinate == 0, d.signedDirection == 1 || d.signedDirection == -1,
                      let hu = halfULPs[d.firstEndpoint], let hv = halfULPs[d.secondEndpoint] else { return nil }
                let sum = try RestorationInterval(hu) + RestorationInterval(hv)
                let reserve = try RestorationInterval(2) * sum
                guard reserve.hi.isFinite, reserve.hi > 0 else { return nil }
                let offset: RestorationInterval
                if d.signedDirection == 1 {
                    offset = try RestorationInterval(anchor[d.firstEndpoint].x) - RestorationInterval(anchor[d.secondEndpoint].x)
                } else {
                    offset = try RestorationInterval(anchor[d.secondEndpoint].x) - RestorationInterval(anchor[d.firstEndpoint].x)
                }
                let rhs = try offset + RestorationInterval(reserve.hi)
                var g = [Vector2](repeating: .zero, count: vertexCount)
                g[d.firstEndpoint].x = -Double(d.signedDirection)
                g[d.secondEndpoint].x = Double(d.signedDirection)
                rows.append(RestorationRow(coefficients: g, rhs: rhs.hi,
                    name: "self_free_disjoint_\(d.i)_\(d.j)_\(d.firstEndpoint)_\(d.secondEndpoint)_x_\(d.signedDirection)"))
            }
            guard provenanceOwner === proof.owner, proof.owner.committed === proof.root else { return nil }
            let reconstruction = RestorationOrderedChartConstruction(rows: rows, anchor: anchor, boxes: boxes)
            return RestorationFreeDisjointConstruction(rows: rows, reconstruction: reconstruction, demands: proof.demands)
        } catch { return nil }
    }
}
// END additive helper-only exact-horizontal Free/disjoint construction.

extension SoftBalloon {
    func selectedColdCaptureIdentity() throws -> (DryBodyReferenceDescriptor,String) {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        try provenanceCheckLifecycleControl()
        try selectedColdRequire(provenancePhase == .ready && provenanceFrameID == nil
            && provenancePending == nil && provenanceFailureReason == nil,"cold capture boundary")
        try checkLocalMaterialState(); try provenanceValidateRoot(workingPositions)
        guard let installed=dryReferenceInstallation, let identity=selectedGasReferenceIdentity else {
            throw SelectedDryColdFailure.refused("cold selected identity")
        }
        return (installed.descriptor,identity)
    }
    func demandSelectedColdConstruction(_ archive:SelectedDryColdInventoryArchive) throws {
        try archive.validate(); try provenanceCheckLifecycleControl()
        try selectedColdRequire(provenancePhase == .building && provenanceOwner == nil
            && provenancePending == nil && provenanceFailureReason == nil && localMaterialBirthWindowOpen,
            "cold install requires unpublished construction")
        try checkLocalMaterialState()
        try selectedColdRequire(dryReferenceInstallation?.descriptor == archive.descriptor
            && selectedGasReferenceIdentity == archive.selectedIdentity
            && selectedEmptyExperimentPolicy.rawValue == archive.emptyPolicy
            && selectedPresetInflationExperimentPolicy.rawValue == archive.onsetPolicy
            && localNeckComplianceSoftness?.bitPattern == archive.effectiveSoftness.bitPattern,
            "fresh authenticated recipe does not match archive")
    }
    /// Use the authenticated whole authored path only as a cold candidate seed.
    /// This does not install a body/terminal target, equilibrium, or owner proof.
    /// The canonical stock map is independent of the new query pose; current
    /// environment/controls are applied by the unchanged target preparation below.
    private func selectedColdAuthoredSeed() throws -> [Vector2] {
        guard let installed=dryReferenceInstallation, let keyframes=localNeckKeyframes else {
            throw SelectedDryColdFailure.refused("missing authenticated cold path")
        }
        let stock=regions[installed.bodyIndex].moles
        try selectedColdRequire(stock.isFinite && stock>=0,"cold seed stock")
        if stock==0 { return keyframes.deflated }
        let reference=installed.evaluator
        let normal=try reference.canonical(endpoint:.normal).enclosure
        let maximum=try reference.canonical(endpoint:.maximum).enclosure
        if normal.contains(stock) { return keyframes.standard }
        // M is a geometry candidate at/above its canonical stock enclosure,
        // never a clipped inventory or a claimed authored-path root above M.
        // Fresh current-context target resolution and all physical guards remain.
        if stock>=maximum.lo { return keyframes.max }
        let root:BodyGasReference.Root
        do {
            root=try reference.inversePathStock(target:BodyInterval(stock),
                environment:reference.canonicalEnvironment,tensionScale:1,
                tolerance:0x1p-40,budget:80)
        } catch BodyReferenceError.refused(let reason) {
            // A numerically unresolved seed inverse is not an accepted root.
            // For positive below-normal stock only, D is a deterministic whole
            // authenticated geometry candidate. Stock stays positive and exact;
            // the original positive target query and all physical admission
            // gates below still must succeed. No error outside this pure seed
            // inverse (identity, target, cap, seal or mechanics) is caught here.
            guard stock>0 && stock<normal.lo && reason=="numerically unresolved root" else {
                throw BodyReferenceError.refused(reason)
            }
            return keyframes.deflated
        }
        let coordinate=root.lower*0.5+root.upper*0.5
        try selectedColdRequire(coordinate.isFinite && (-1...1).contains(coordinate),"cold authored seed coordinate")
        return (0..<vertexCount).map { keyframes.position($0,s:coordinate) }
    }
    /// Install only a fresh candidate pose before querying the original live
    /// constitutive/terminal laws. Independent targets are not physical seeds.
    func prepareSelectedColdInventorySeed(env:GasEnvironment,options:SolverOptions) throws {
        try provenanceCheckLifecycleControl()
        try selectedColdRequire(provenancePhase == .building && provenanceOwner == nil
            && provenancePending == nil && provenanceFailureReason == nil && localMaterialBirthWindowOpen,
            "cold seed requires unpublished construction")
        let candidate=try selectedColdAuthoredSeed()
        try selectedColdRequire(candidate.count==vertexCount
            && candidate.allSatisfy { $0.x.isFinite && $0.y.isFinite },"cold finite seed")
        workingPositions=candidate;workingPreviousPositions=candidate
        workingVelocities=Array(repeating:.zero,count:vertexCount)
        restartSelfCCDReference();updateRegionGeometry()
        try prepareSelectedGasReferenceBirth(env:env,options:options)
        try validateSelectedReferenceGoals();try checkLocalMaterialState()
        // All direct caps/orientations are checked under the freshly prepared
        // context immediately before the existing independent physical-pair seal.
        try validateSelectedColdSeed(workingPositions)
    }
    private func validateSelectedColdSeed(_ candidate:[Vector2]) throws {
        try selectedColdRequire(candidate.allSatisfy { $0.x.isFinite && $0.y.isFinite },"cold finite geometry")
        for i in candidate.indices {
            let cap=law.lambdaMax * restEdgeLengths[i] * 0.999
            try selectedColdRequire(candidate[i].distance(to:candidate[nextVertex[i]])<=cap,"cold source edge cap")
        }
        for region in regions {
            try selectedColdRequire(region.signedBoundaryArea(in: candidate) > 0, "cold authenticated region orientation")
        }
        if let nz=nozzle {
            guard let measure=Self.nozzleOrientationMeasure(candidate,ids:regions[nz.regionIndex].vertexIDs),
                  measure.area>0,measure.floatArea>0 else { throw SelectedDryColdFailure.refused("cold nozzle orientation") }
        }
        let nozzleS=try checkedNozzleShapeParameter()
        for c in neckWidthCaps() {
            var cap=c.cap
            if c.followsShapeParameter,let kf=keyframeSet {
                cap=kf.position(c.a,s:nozzleS).distance(to:kf.position(c.b,s:nozzleS))*c.allowance
            }
            try selectedColdRequire(candidate[c.a].distance(to:candidate[c.b])<=cap,"cold neck width cap")
        }
    }

}


extension SoftBalloon {
    /// Shared with ContactSolver's guarded self-CCD property. Getter-only work
    /// must not call World/main/gate entry points while this lock is held.
    static func withDonutPublicationPolicyLock<T>(_ read: () throws -> T) rethrows -> T {
        provenancePolicyLock.lock(); defer { provenancePolicyLock.unlock() }
        return try read()
    }

    /// Atomic mirrors of policy values read by every body on every substep (parallel body
    /// stages): a hook's presence and three clamp switches. Each is stored inside the same
    /// `mutateDonutPublicationPolicy` mutation as its value, so a reader sees a value some locked
    /// read could also have returned; readers no longer queue on the shared policy lock.
    enum PolicyMirror {
        static let stageHookInstalled = Atomic<Bool>(false)
        static let terminalReplayHookInstalled = Atomic<Bool>(false)
        static let neckWidthClampEnabled = Atomic<Bool>(true)
        static let knotBeyondClampEnabled = Atomic<Bool>(true)
        static let nozzleTargetSqueezeCapEnabled = Atomic<Bool>(true)
    }

    /// A setter takes only the policy lock.
    static func mutateDonutPublicationPolicy(advancesPhysicalProvenance: Bool = false, _ mutation: () -> Void) {
        provenancePolicyLock.lock(); defer { provenancePolicyLock.unlock() }
        guard donutStoredPublicationPolicyRevision < UInt64.max,
              !advancesPhysicalProvenance || provenanceStoredPolicyRevision < UInt64.max else { return }
        mutation()
        donutStoredPublicationPolicyRevision += 1
        if advancesPhysicalProvenance { provenanceStoredPolicyRevision += 1 }
    }

}


extension SoftBalloon {
    /// End one substep, with an optional per-vertex weighting of the held body's
    /// velocity constraint (pointer grab). Same endSubstep for every body.
    func endSubstep(dt:Double,options:SolverOptions,constrainedBodyWeights: [Double]?,
        contactCorrectionLimit:Double?,hardContactValidator:(([Vector2],[Int])->String?)?,
        hardContactFeatureQuery:HardContactFeatureQuery?,deferVelocity:Bool=false) throws {
        guard constrainedVelocityWeights == nil else {throw OwnedRuntimeFailure.unsupportedTransition("nested_body_constraint_weights")}
        if let weights = constrainedBodyWeights {
            guard weights.count == vertexCount, weights.allSatisfy({ $0.isFinite && $0 >= 0 }),
                  weights.reduce(0,+).isFinite, weights.reduce(0,+) > 0 else {
                throw OwnedRuntimeFailure.unsupportedTransition("invalid_body_constraint_weights")
            }
            constrainedVelocityWeights = weights
        }
        defer { constrainedVelocityWeights = nil }
        try endSubstep(dt:dt,options:options,contactCorrectionLimit:contactCorrectionLimit,
            hardContactValidator:hardContactValidator,hardContactFeatureQuery:hardContactFeatureQuery,
            deferVelocity:deferVelocity)
    }
    /// Numerical contact can place a short connected hole arc outside the outer
    /// surface or against it. The hole keeps the ball-to-ball contact radius
    /// inside the outer loop: an arc outside it or closer than that moves
    /// together by its deepest deficit; keep the outer surface, material
    /// topology and unrelated hole points.
    private func normalizeCurrentHoleContact(_ input:[Vector2],repairs:inout [[String:Any]]) -> [Vector2] {
        // Cross-loop displacement now belongs to the common material solve,
        // including after final wall/window contact. Keep actual final checks.
        if mainCrossLoopContactEnabled {return input}
        guard loopRanges.count>1,let outerLoop=loopRanges.first else {return input}
        let outer=Array(outerLoop.start..<(outerLoop.start+outerLoop.count))
        guard PolygonMath.signedArea(of:input,indices:outer)>0 else {return input}
        func inside(_ p:Vector2)->Bool {
            var winding=0
            for a in outer {
                let b=nextVertex[a],u=input[a],v=input[b],side=(v-u).cross(p-u)
                if u.y<=p.y && p.y<v.y && side>0 {winding += 1}
                else if v.y<=p.y && p.y<u.y && side<0 {winding -= 1}
            }
            return winding>0
        }
        func nearest(_ p:Vector2)->(point:Vector2,edge:Int,distance:Double) {
            var best=(point:input[outer[0]],edge:outer[0],distance:Double.infinity)
            for a in outer {
                let point=PolygonMath.closestPoint(on:input[a],input[nextVertex[a]],to:p),distance=p.distance(to:point)
                if distance<best.distance {best=(point,a,distance)}
            }
            return best
        }
        let gap=PhysicsWorld.diagnosticsCapsuleRadius
        func deficit(_ p:Vector2)->Double {let d=nearest(p).distance;return inside(p) ? gap-d:gap+d}
        var result=input
        for loop in loopRanges.dropFirst() {
            let ids=Array(loop.start..<(loop.start+loop.count))
            guard PolygonMath.signedArea(of:input,indices:ids)<0 else {continue}
            let outside=ids.map{deficit(input[$0])>0}
            // An entirely lost hole has no retained inside arc; leave it to the
            // actual final hole check, rather than inventing a replacement hole.
            guard let start=outside.firstIndex(of:false),outside.contains(true) else {continue}
            var component:[Int]=[]
            func translateComponent() {
                guard let deepest=component.max(by:{deficit(input[$0])<deficit(input[$1])}) else {return}
                let hit=nearest(input[deepest]),depth=deficit(input[deepest])
                guard depth>OrientedBoundaryDomain.numericalSurfaceContactTolerance else {return}
                let edge=input[nextVertex[hit.edge]]-input[hit.edge],length=edge.length
                guard length>1e-12 else {return}
                let inward=Vector2(x:-edge.y/length,y:edge.x/length)
                let delta=hit.point-input[deepest]+inward*gap
                for v in component {result[v]=input[v]+delta}
                repairs.append(["kind":"current-hole-contact-arc","vertices":component,
                    "translation":[delta.x,delta.y],"deficitM":depth,
                    "outerEdge":[hit.edge,nextVertex[hit.edge]]])
            }
            for k in 1...ids.count {
                let pos=(start+k)%ids.count
                if outside[pos] {component.append(ids[pos])}
                else if !component.isEmpty {translateComponent();component=[]}
            }
        }
        return result
    }
}

extension SoftBalloon {
    func captureSelectedTerminalMechanicalIdentity() throws -> SelectedTerminalMechanicalIdentity {
        guard regions.count==2,let nozzle else {throw DryBodyReferenceBindingFailure.invalidInstallation}
        return .capture(region:regions[1],nozzle:nozzle)
    }
    func selectedConstructionStocks() throws -> GasNetwork.ConstructionStocks {
        guard provenancePhase == .building,
              regions.count==2,let reference=regions[0].selectedDryBinding?.evaluator else {
            throw DryBodyReferenceBindingFailure.invalidInstallation
        }
        return GasNetwork.ConstructionStocks(
            standard:[try BodyReferenceScalarBridge.inventorySeed(reference:reference,endpoint:.normal).moles,0],
            maximum:[try BodyReferenceScalarBridge.inventorySeed(reference:reference,endpoint:.maximum).moles,0])
    }
    // Internal serial-World numerical reads are detached values. Public observers
    // use the cached accepted snapshots; no live Region reference leaves here.
    var worldRegionInputs: [OwnedWorldRegionInput] {
        regions.map { OwnedWorldRegionInput($0,law:law) }
    }
    /// Rigid mode (softness 0, Q4) freezes each chamber's area. Leaving it (Q21)
    /// releases a selected chamber's target area from the frozen value back to its
    /// gas equilibrium over `releaseDuration` (the Q20 transition time) rather than
    /// in one frame; the release clock advances once per frame by `frameDt`.
    func updateWorldFreeze(rigid:Bool, frameDt: Double = 0, releaseDuration: Double = 0) {
        if runtimeBackend == .ownedProduction {
            return
        }
        for r in regions where !r.isThroat {
            if rigid {
                if r.frozenArea==nil {r.frozenArea=r.area}
                r.frozenRelease=nil
            } else if let fixed=r.frozenArea {
                r.frozenArea=nil
                r.frozenRelease = r.hasSelectedDryGasReference && releaseDuration > 0
                    ? Region.FrozenRelease(from:fixed,elapsed:0,duration:releaseDuration) : nil
            } else if var release=r.frozenRelease {
                release.elapsed += frameDt
                r.frozenRelease = release.elapsed < release.duration ? release : nil
            }
        }
    }
    func worldLiquidSurfaces(env: GasEnvironment) -> [LiquidSurfaceSnapshot]? {
        let gMag = env.gravity.length
        if gMag <= 0 { return nil }
        let down = env.gravity * (1.0 / gMag)
        let right = Vector2(x: -down.y, y: down.x)
        var out: [LiquidSurfaceSnapshot] = []
        for (ri, region) in regions.enumerated() where !region.isThroat && region.liquidVolume > 0 {
            guard let s = liquidSurface(region: region, down: down) else { continue }
            let width = liquidSurfaceWidth(region: region, down: down, level: s.level)
            // 参考点：水平液面与腔水平中心的交点
            var cx = 0.0
            for i in region.vertexIDs { cx += workingPositions[i].dot(right) }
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

}

extension SoftBalloon {
    private struct OwnedSavedTarget: Codable {
        let area: Double, pressure: Double, bodyLambda: Double, coordinate: Double
        let lower: Double, upper: Double, shapeError: Double
        let iterations: Int
        init(_ value: SelectedDryTarget) {
            area=value.area;pressure=value.pressure;bodyLambda=value.bodyLambda
            coordinate=value.shapeCoordinate;lower=value.bracket.lower;upper=value.bracket.upper
            iterations=value.bracket.iterations;shapeError=value.shapeAreaError
        }
        var target: SelectedDryTarget {
            .init(area:area,pressure:pressure,bodyLambda:bodyLambda,shapeCoordinate:coordinate,
                  bracket:.init(lower:lower,upper:upper,iterations:iterations),
                  shapeAreaError:shapeError,demandConflictReceipt:nil)
        }
    }
    private struct OwnedSavedRegion: Codable {
        let moles: Double, meanMolarMass: Double, area: Double, perimeter: Double
        let lambdaMean: Double, virialPressure: Double, imposedPressure: Double
        let targetArea: Double?, targetPressure: Double?, displayCoordinate: Double?
        let tipLambda: [Int:Double]
        let target: OwnedSavedTarget?
        let frozenArea: Double?, shapeStiffness: Double?
        /// Absent (nil) unless saved while leaving rigid mode; older saves decode as nil.
        let frozenRelease: Region.FrozenRelease?
        init(_ r: Region) {
            moles=r.moles;meanMolarMass=r.meanMolarMass;area=r.area;perimeter=r.perimeter
            lambdaMean=r.lambdaMean;virialPressure=r.virialPressure;imposedPressure=r.imposedPressure
            targetArea=r.targetArea;targetPressure=r.targetPressureReference
            displayCoordinate=r.lastValidatedDryDisplayShapeCoordinate;tipLambda=r.tipLambdaScale
            target=r.selectedDryTarget.map(OwnedSavedTarget.init)
            frozenArea=r.frozenArea;shapeStiffness=r.shapeMatchingStiffnessScale
            frozenRelease=r.frozenRelease
        }
    }
    private struct OwnedSavedBody: Codable {
        let positions: [Vector2], velocities: [Vector2], previous: [Vector2]
        let masses: [Double], smoothing: [Vector2]
        let regions: [OwnedSavedRegion], goals: [Int:SelectedReferenceGoal]
        let bodyGoalMoles: Double?
        let tied: Bool
        let auxiliary: OwnedSavedAuxiliary?
    }
    private struct OwnedSavedAuxiliary: Codable {
        let backend: String
        let rest: [Vector2], restLengths: [Double], successors: [Int]
        let material: OrdinaryMaterialArchive?
        let localArea: Double?, localLengths: [Int:Double]
        let selfFade: Double, selfFadeDirection: Vector2, grabBrake: Double
        let foldSubsteps: Int, stretchLimitBits: UInt64
        let materialTailEnabled: Bool
        /// Local fill in progress (absent when settled, so settled bodies and older
        /// checkpoints keep their bytes; absent on restore means settled).
        var localFill: OwnedSavedLocalFill? = nil
    }
    private struct OwnedSavedLocalFill: Codable {
        let lag: [Double]?, delay: [Double]?, history: [Double], clock: Double, idle: Double
    }
    private func checkpointAuxiliary() -> OwnedSavedAuxiliary {
        var auxiliary = OwnedSavedAuxiliary(backend:runtimeBackend == .ownedProduction ? "ownedProduction":"reference",
            rest:restPositions,restLengths:restEdgeLengths,successors:nextVertex,
            material:ordinaryMaterialArchive,localArea:localNeckTargetArea,localLengths:localNeckTargetLengths,
            selfFade:selfPenetrationFade,selfFadeDirection:selfPenetrationFadeDirection,
            grabBrake:grabBrakeState,foldSubsteps:foldCrossSubsteps,stretchLimitBits:lastEdgeStretchLimit.bitPattern,
            materialTailEnabled:materialTailRowCandidateEnabled)
        if localFillLag != nil || localFillDelay != nil {
            auxiliary.localFill = OwnedSavedLocalFill(lag: localFillLag, delay: localFillDelay, history: localFillHistory,
                                                      clock: localFillClock, idle: localFillSourceIdle)
        }
        return auxiliary
    }
    /// The uniform coordinate is the saved body goal's; the rest is the saved local fill
    /// (absent: settled, no source).
    private func restoreLocalFill(_ saved: OwnedSavedLocalFill?) {
        let coordinate = dryReferenceInstallation.flatMap { selectedReferenceGoals[$0.bodyIndex] }.map { min(max($0.coordinate, -1), 1) }
        localFillCoordinate = coordinate.flatMap { $0.isFinite ? $0 : nil } ?? .nan
        localFillLastCoordinate = localFillCoordinate
        clearLocalFill()
        let valid = { (v: [Double]?) in v.map { $0.count == self.vertexCount && $0.allSatisfy { $0.isFinite } } ?? true }
        guard let saved, valid(saved.lag), valid(saved.delay), saved.history.count % 2 == 0,
              saved.history.allSatisfy({ $0.isFinite }), saved.clock.isFinite, saved.idle.isFinite,
              saved.lag == nil || saved.history.count >= 2 || Self.localFillPressureModel else { return }
        localFillLag = saved.lag; localFillDelay = saved.delay; localFillHistory = saved.history
        localFillClock = saved.clock; localFillSourceIdle = saved.idle
    }
    func captureOwnedCheckpointBody(frame: UInt64) throws -> Data {
        guard runtimeBackend == .reference,useCurrentNumericalEndpoint,
              provenancePhase == .ready,provenanceFailureReason == nil else {
            throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_reference_body_scope")
        }
        return try JSONEncoder().encode(OwnedSavedBody(positions:workingPositions,
            velocities:workingVelocities,previous:workingPreviousPositions,masses:workingMasses,
            smoothing:smoothedDeformation,regions:regions.map(OwnedSavedRegion.init),
            goals:selectedReferenceGoals,bodyGoalMoles:selectedBodyGoalMoles,tied:isTied,
            auxiliary:checkpointAuxiliary()))
    }
    /// Saved pose, tie state and vertex successors, for installing a saved body
    /// onto a different construction of the same outline.
    struct OwnedCheckpointPose { let positions: [Vector2], velocities: [Vector2], tied: Bool, successors: [Int]? }
    static func checkpointPose(_ data: Data) throws -> OwnedCheckpointPose {
        let saved = try JSONDecoder().decode(OwnedSavedBody.self, from: data)
        guard !saved.positions.isEmpty, saved.velocities.count == saved.positions.count,
              (saved.positions + saved.velocities).allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_body_shape")
        }
        return .init(positions: saved.positions, velocities: saved.velocities, tied: saved.tied, successors: saved.auxiliary?.successors)
    }
    /// Legacy checkpoints already stored selected targets per material region.
    /// This reads the saved construction response, not the current family name.
    static func checkpointHasSelectedReferenceTargets(_ data:Data)throws->Bool {
        try JSONDecoder().decode(OwnedSavedBody.self,from:data).regions.contains{$0.target != nil}
    }
    func restoreOwnedCheckpointBody(_ data: Data, env: GasEnvironment, frame: UInt64 = 0) throws {
        let saved=try JSONDecoder().decode(OwnedSavedBody.self,from:data)
        let vectors=[saved.positions,saved.velocities,saved.previous]
        guard vectors.allSatisfy({$0.count==vertexCount && $0.allSatisfy({$0.x.isFinite && $0.y.isFinite})}),
              saved.masses.count==vertexCount,saved.masses.allSatisfy({$0.isFinite && $0>0}),
              saved.regions.count==regions.count,
              saved.smoothing.isEmpty || (saved.smoothing.count==vertexCount
                && saved.smoothing.allSatisfy({$0.x.isFinite && $0.y.isFinite})) else {
            throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_body_shape")
        }
        if let a=saved.auxiliary {
            guard a.backend==(runtimeBackend == .ownedProduction ? "ownedProduction":"reference"),
                  a.rest==restPositions,a.restLengths==restEdgeLengths,a.successors==nextVertex,
                  a.material==ordinaryMaterialArchive else {
                throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_body_material")
            }
        } else if runtimeBackend != .ownedProduction {
            throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_missing_reference_state")
        }
        // A fresh reference skeleton already has a valid construction root.
        // Install exactly the saved endpoint with the CURRENT numerical
        // transaction. No affine path, old sweep, QP, repair, or time step.
        guard useCurrentNumericalEndpoint else {
            throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_reference_route")
        }
        try prepareProvenanceFrame(frameID:frame)
        defer {retireFrameLedger(frameID:frame)}
        selfCCDStartPositions=workingPositions
        try provenanceBeginEpoch()
        try provenanceCommitCurrentEndpoint(saved.positions,expectedRevision:provenanceRevision)
        workingVelocities=saved.velocities
        workingPreviousPositions=saved.previous;workingMasses=saved.masses
        selfCCDStartPositions=saved.positions;smoothedDeformation=saved.smoothing
        workingExternalForces=Array(repeating:.zero,count:vertexCount);workingExtraVertexMass=[]
        provenanceTied=saved.tied;selectedDryEnvironment=env
        selectedReferenceGoals=saved.goals;selectedBodyGoalMoles=saved.bodyGoalMoles
        if let a=saved.auxiliary {
            localNeckTargetArea=a.localArea;localNeckTargetLengths=a.localLengths
            selfPenetrationFade=a.selfFade;selfPenetrationFadeDirection=a.selfFadeDirection
            grabBrakeState=a.grabBrake;foldCrossSubsteps=a.foldSubsteps
            lastEdgeStretchLimit=Double(bitPattern:a.stretchLimitBits)
            setMaterialTailRowCandidateEnabled(a.materialTailEnabled)
        }
        restoreLocalFill(saved.auxiliary?.localFill)
        for (r,value) in zip(regions,saved.regions) {
            guard value.moles.isFinite,value.moles>=0,value.area.isFinite,
                  value.meanMolarMass.isFinite,value.meanMolarMass>=0 else {
                throw OwnedRuntimeFailure.unsupportedTransition("checkpoint_region_values")
            }
            r.moles=value.moles;r.meanMolarMass=value.meanMolarMass
            r.liquidVolume=r.selectedWetCavity?.stock.volume.value ?? 0
            r.area=value.area;r.perimeter=value.perimeter;r.lambdaMean=value.lambdaMean
            r.virialPressure=value.virialPressure;r.imposedPressure=value.imposedPressure
            if r.hasSelectedDryGasReference {
                try r.prepareSelectedDryGeometry(points:saved.positions,provisional:true)
            }
            r.selectedDryTarget=value.target?.target
            r.targetArea=value.targetArea;r.targetPressureReference=value.targetPressure
            r.tipLambdaScale=value.tipLambda;r.lastValidatedDryDisplayShapeCoordinate=value.displayCoordinate
            r.frozenArea=value.frozenArea;r.frozenRelease=value.frozenRelease
            if let scale=value.shapeStiffness {r.shapeMatchingStiffnessScale=scale}
        }
        try checkLocalMaterialState()
        try checkLocalMaterialState(); try validateSelectedReferenceGoals()
    }
}

extension SoftBalloon {
    /// The selected dry region's material target. (The retired owned runtime kept a
    /// per-substep physical scope here; reference bodies never had one.)
    private func r141MaterialScalarDemand(_ region:Region)->(area:Double,bodyLambda:Double)? {
        region.selectedDryTarget.map{($0.area,$0.bodyLambda)}
    }
    private func r141PrepareMaterialBodyTarget(env:GasEnvironment,options:SolverOptions) throws {
        try prepareSelectedBodyTarget(env:env,options:options)
    }
}

extension SoftBalloon {
    /// Explicit first-water replacement keeps mechanical material and numbering.
    /// The added gas/capacity reference is not permission to change the dry rest.
    func requireSameMechanicalMaterialForFirstWater(as previous:SoftBalloon)throws {
        try checkLocalMaterialState();try previous.checkLocalMaterialState()
        guard runtimeBackend == .reference,previous.runtimeBackend == .reference,
              (ordinaryMaterialArchive == previous.ordinaryMaterialArchive ||
               (ordinaryMaterialArchive?.preservesRegisteredAssetMaterial == true && previous.ordinaryMaterialArchive == nil)),
              ordinaryMaterialArchive != nil,law == previous.law,
              restPositions == previous.restPositions,restEdgeLengths == previous.restEdgeLengths,
              nextVertex == previous.nextVertex,latexMassPerVertex == previous.latexMassPerVertex,
              regions.count == previous.regions.count,
              zip(regions,previous.regions).allSatisfy({$0.vertexIDs == $1.vertexIDs && $0.name == $1.name && $0.kind == $1.kind}) else {
            throw OwnedRuntimeFailure.unsupportedTransition("first_water_mechanical_material_mismatch")
        }
    }
}


// MARK: - Membrane edge-collapse limiter (option, default off)

extension SoftBalloon {
    /// Iterative membrane: largest fraction of an outline edge one stride's applied correction
    /// may take away (0 is off). Near the Notes neck root a coarse row whose far end sits on the
    /// throat can never be satisfied and pushes the last reliable vertices every sweep along a
    /// chord normal that is nearly tangent to the neck wall; at relax 0.3 one application slid
    /// v247 more than half an edge toward v248 and the edge reversed (a 160-179 deg fold), which
    /// the Notes-only relax 0.2 only kept under the threshold. A smooth correction never comes
    /// near this, so a taut or pressed membrane is untouched.
    public static var membraneEdgeCollapseLimit = 0.0
    /// 1: trim only the along-edge part of the offending pair (pair sum and normal parts kept);
    /// 2: scale the whole stride's relax so no edge loses more than the limit.
    public static var membraneEdgeCollapseMode = 1

    /// Applies the limit to one stride's accumulated correction `delta` (applied later as
    /// `delta * relax`); returns the relax to apply.
    func limitMembraneEdgeCollapse(_ delta: inout [Vector2], relax: Double) -> Double {
        let kappa = SoftBalloon.membraneEdgeCollapseLimit
        guard kappa > 0, relax > 0 else { return relax }
        let pos = workingPositions
        if SoftBalloon.membraneEdgeCollapseMode == 2 {
            var worst = 0.0
            for v in 0..<vertexCount {
                let n = nextVertex[v]
                let e = pos[n] - pos[v]
                let l2 = e.lengthSquared
                if l2 < 1e-18 { continue }
                worst = max(worst, -(delta[n] - delta[v]).dot(e) / l2)
            }
            return relax * worst > kappa ? kappa / worst : relax
        }
        for v in 0..<vertexCount {
            let n = nextVertex[v]
            let e = pos[n] - pos[v]
            let l2 = e.lengthSquared
            if l2 < 1e-18 { continue }
            let shrink = -((delta[n] - delta[v]) * relax).dot(e) / l2
            if shrink <= kappa { continue }
            let k = kappa / shrink
            let t = e * (1.0 / l2.squareRoot())
            let m = (delta[n] + delta[v]) * 0.5
            let dn = delta[n] - m, dv = delta[v] - m
            delta[n] = m + dn - t * (dn.dot(t) * (1 - k))
            delta[v] = m + dv - t * (dv.dot(t) * (1 - k))
        }
        return relax
    }
}

// MARK: - Parallel body stages

extension SoftBalloon {
    /// Guards diagnostic counters that per-body stages add to when they run in parallel.
    static let diagnosticCounterLock = NSLock()
    /// Lends this body's provenance executor to the calling worker for one per-body stage
    /// (`PhysicsWorld.parallelBodyStages`); returns the owner to give back afterwards.
    func lendProvenanceExecutor() -> Thread? {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        let owner = provenanceThread
        if owner != nil { provenanceThread = Thread.current }
        return owner
    }
    func returnProvenanceExecutor(_ owner: Thread?) {
        provenanceLease.lock(); defer { provenanceLease.unlock() }
        if provenanceThread === Thread.current { provenanceThread = owner }
    }
}

extension SoftBalloon {
    /// Option (off by default): the throat (knot and mouth, a small stiff piece) leaves a
    /// window as a whole. Per-vertex projection moves each penetrating vertex straight onto
    /// the face; a knot pushed into a window (by its velocity, the chamber area pass and a
    /// shape goal inside the window) is laid out as a line on the face every pass, its area
    /// goes to 0 and no later stage can restore it (Heart two-window squeeze: 52 -> 0 mm2 in
    /// one frame, flat for the whole hold). With this option, after a window pass the throat
    /// vertices are moved by the deepest projection any of them received, along its
    /// direction, so the knot keeps its shape and only its deepest point lies on the face.
    /// The extra shift is transported like the late normal correction.
    public static var throatMovesWholeAtWindow = false

    func throatWindowSnapshot() -> [(Int, Vector2)] {
        guard let nz = nozzle else { return [] }
        var ids: [Int] = []
        for v in [nz.rootA, nz.knotA, nz.lipA, nz.lipB, nz.knotB, nz.rootB] where v >= 0 && v < vertexCount && !ids.contains(v) {
            ids.append(v)
        }
        return ids.map { ($0, workingPositions[$0]) }
    }

    func moveThroatWholeAfterWindow(_ before: [(Int, Vector2)], obstacleVelocity: Vector2, dt: Double) {
        var deepest = 0.0, n = Vector2.zero
        for (v, p0) in before {
            let d = workingPositions[v] - p0
            let l = d.length
            if l > deepest { deepest = l; n = d * (1.0 / l) }
        }
        guard deepest > 1e-9 else { return }
        for (v, p0) in before {
            let extra = deepest - (workingPositions[v] - p0).dot(n)
            if extra > 1e-12 {
                resolveContactPositionOnly(vertex: v, penetration: -extra, normal: n, fromWindow: true,
                                           obstacleVelocity: obstacleVelocity, friction: 0, dt: dt)
            }
        }
    }
}

extension SoftBalloon {
    /// Option (fraction, 0 = off; probe knob `mfloor`): the tied mouth piece (the nozzle's throat
    /// region: rootA, knot, rolled lips, rootB) keeps at least this fraction of its smallest
    /// authored area (the deflated keyframe's; 46 mm2 in every family). It is solid rubber, but no
    /// stage resists crushing it: its edges carry tension only, `knotBeyondClamp` caps growth only,
    /// the area pass only sets its target, and shape matching is a soft pull. Pressed on a window,
    /// each pass lays the knot flat on the face while the roots, not in contact, are not pushed
    /// ahead of it, so the piece goes to zero area within a few frames (Rabbit-Cookie cycle
    /// 46 -> 13 mm2 at f165, Heart 56 -> 0 in two frames) and its free corner stands out as a
    /// needle beside the neck. The floor is a one-sided area constraint on that polygon, solved
    /// along its area gradient by inverse mass; a vertex pressed by a wall, window or another
    /// balloon in this or the previous substep may only move away from what pressed it (no push
    /// into an obstacle). Position correction (its velocity is the reaction), unless
    /// `mouthSolidAreaFloorTransport`. At 1 with the other defaults (vscore scenarios, 7 families):
    /// knot-needle visible frames 1736 -> 316, all visible outward 1869 -> 475, new inward notches
    /// 633 -> 461, feel unchanged; the Rabbit-Cookie wrest press, whose neck lies folded flat on the
    /// window, shows the held knot as a hook (12 px) where the flattened piece was invisible.
    public static var mouthSolidAreaFloor = 0.0
    /// Where: bit 1 at the end of the area pass (after the early contacts), bit 2 after the late
    /// contacts of every substep (probe knob `mfloorat`). Late only (2) left 509 knot-needle
    /// frames on the vscore scenarios, both (3) 342 (option off 1736; without the step cap).
    public static var mouthSolidAreaFloorStages = 3
    /// The floor's correction moves position and history together (probe knob `mfloortr`).
    public static var mouthSolidAreaFloorTransport = false
    /// Linearised projections per application (the area is quadratic in the positions).
    public static var mouthSolidAreaFloorPasses = 3
    /// Arc length (m) over which the neck wall beyond each root follows the root's correction with
    /// a tent weight (0: the roots move alone; probe knob `mfloorsp`, mm). Without it the lifted
    /// root stands out of the neck as a new corner (any-contact scope: knot-needle frames 583,
    /// new inward notches 1495 vs 633 option off); 12 mm frees needles on Rabbit-Cookie neck0/neck100 and worsens
    /// the Heart side-press seam (1.95 vs 1.71 mm at 8).
    public static var mouthSolidAreaFloorSpread = 0.008
    /// The floor leaves a piece whose area is below -this x the floor alone (turned inside out).
    public static var mouthSolidAreaFloorInversionTolerance = 0.1
    /// Largest move (m) of a mouth vertex in one application (0: none; probe knob `mfloormax`, mm):
    /// a large deficit is restored over several substeps. Without it a Heart pressed deep into the
    /// corner of a window and the screen floor was thrown apart (side press gap 0.6: seam max
    /// 352 mm, or the body's own nonpositive-area refusal); 1 mm keeps those runs at their
    /// option-off jumps.
    public static var mouthSolidAreaFloorMaxStep = 0.001
    /// Which contacts make the floor act: 1 windows (default), 2 windows and other balloons, 0 any
    /// contact or none. Screen walls are left out by default for the same reason as the flat-face
    /// order rule: a Round resting on its knot on the screen floor holds its mouth at ~36 mm2
    /// (78 %), and the tuned drop and floor drag depend on that contact (floor 0.8 there: drag
    /// lag 19.2 -> 6.9 mm, rebounds 37.1/18.5/15.6/13.0 -> 42.7/24.1/21.5/20.5 mm). Probe `mfloorscope`.
    public static var mouthSolidAreaFloorScope = 1
    /// Diagnosis: print each application that finds the floor violated (probe env `BS_MFLOORLOG=1`).
    public static var diagnosticMouthFloorLog = false

    func noteMouthFloorContact(_ i: Int, _ n: Vector2, kind: UInt8) {
        if mouthFloorContactNormal.count != vertexCount {
            mouthFloorContactNormal = [Vector2](repeating: .zero, count: vertexCount)
            mouthFloorContactStamp = [Int](repeating: Int.min / 2, count: vertexCount)
            mouthFloorContactKind = [UInt8](repeating: 0, count: vertexCount)
        }
        guard n.x.isFinite, n.y.isFinite, n.lengthSquared > 0 else { return }
        mouthFloorContactNormal[i] = n
        mouthFloorContactStamp[i] = mouthFloorSubstep
        mouthFloorContactKind[i] = kind
    }

    func keepMouthSolidArea() {
        let fraction = Self.mouthSolidAreaFloor
        guard fraction > 0, let nz = nozzle, regions.indices.contains(nz.regionIndex),
              provenancePoseMutationAllowed() else { return }
        let region = regions[nz.regionIndex]
        let ids = region.vertexIDs
        let floor = fraction * region.deflatedArea
        guard floor > 0, ids.count >= 3, ids.allSatisfy({ $0 >= 0 && $0 < vertexCount }) else { return }
        let haveContacts = mouthFloorContactNormal.count == vertexCount
        // Only while the piece is pressed by one of the obstacles in scope (windows by default).
        if Self.mouthSolidAreaFloorScope > 0 {
            guard haveContacts, ids.contains(where: { v in
                mouthFloorContactStamp[v] >= mouthFloorSubstep - 1
                    && (mouthFloorContactKind[v] == 2 || (Self.mouthSolidAreaFloorScope == 2 && mouthFloorContactKind[v] == 3))
            }) else { return }
        }
        // The piece's polygon in its vertex order (rootA ... rootB, closed by the root chord): area
        // relative to its first point, and the exact area gradient of each vertex.
        let count = ids.count
        func pieceArea() -> Double {
            let o = workingPositions[ids[0]]
            var a = 0.0
            for k in 0..<count { a += (workingPositions[ids[k]] - o).cross(workingPositions[ids[(k + 1) % count]] - o) }
            return 0.5 * a
        }
        func pieceGradient(_ k: Int) -> Vector2 {
            let next = workingPositions[ids[(k + 1) % count]], prev = workingPositions[ids[(k + count - 1) % count]]
            return Vector2(x: 0.5 * (next.y - prev.y), y: -0.5 * (next.x - prev.x))
        }
        var dirs = [Vector2](repeating: .zero, count: count), grads = dirs
        for pass in 0..<Swift.max(Self.mouthSolidAreaFloorPasses, 1) {
            let area = pieceArea()
            let deficit = floor - area
            guard deficit > floor * 1e-4 else { return }
            // A crushed piece, not a tangled one: an outline turned inside out (jammed in a corner
            // between a window and the screen floor, vertices tens of mm apart) is not restored by
            // pushing its area back, and doing so threw a pressed Heart 71 mm in one frame.
            guard area > -Self.mouthSolidAreaFloorInversionTolerance * floor else { return }
            if pass == 0, Self.diagnosticMouthFloorLog {
                let pressed = ids.map { haveContacts && mouthFloorContactStamp[$0] >= mouthFloorSubstep - 1 ? "x" : "." }.joined()
                print(String(format: "mfloor sub %d area %.1f floor %.1f mm2 pressed %@", mouthFloorSubstep, (floor - deficit) * 1e6, floor * 1e6, pressed)
                      + ids.map { String(format: " %d:%.2f,%.2f", $0, workingPositions[$0].x * 1000, workingPositions[$0].y * 1000) }.joined()
                      + ids.map { v -> String in
                          guard haveContacts, mouthFloorContactStamp[v] >= mouthFloorSubstep - 1 else { return "" }
                          let n = mouthFloorContactNormal[v]; return String(format: " n%d(%.2f,%.2f)", v, n.x, n.y) }.joined())
            }
            for k in 0..<count { grads[k] = pieceGradient(k) }
            var denom = 0.0
            for (k, v) in ids.enumerated() {
                var d = grads[k]
                if haveContacts, mouthFloorContactStamp[v] >= mouthFloorSubstep - 1 {
                    // Pressed: only the part of the push that leaves the obstacle.
                    let n = mouthFloorContactNormal[v], out = d.dot(n)
                    d = out > 0 ? n * out : .zero
                }
                dirs[k] = d
                denom += d.dot(grads[k]) / workingMasses[v]
            }
            guard denom > 1e-18 else { return }
            var lambda = deficit / denom
            if Self.mouthSolidAreaFloorMaxStep > 0 {
                var most = 0.0
                for (k, v) in ids.enumerated() { most = Swift.max(most, dirs[k].length * lambda / workingMasses[v]) }
                if most > Self.mouthSolidAreaFloorMaxStep { lambda *= Self.mouthSolidAreaFloorMaxStep / most }
            }
            let spread = Self.mouthSolidAreaFloorSpread
            for (k, v) in ids.enumerated() where dirs[k] != .zero {
                let shift = dirs[k] * (lambda / workingMasses[v])
                if spread > 0, v == nz.rootA || v == nz.rootB {
                    // The neck wall beyond the root follows it, tapering to nothing over `spread` of arc.
                    let forward = v == nz.rootB
                    var at = v, s = 0.0
                    for _ in 0..<(vertexCount / 4) {
                        let next = forward ? nextVertex[at] : prevVertex[at]
                        if ids.contains(next) { break }
                        s += (workingPositions[next] - workingPositions[at]).length
                        let w = 1 - s / spread
                        if w <= 0 { break }
                        var d = shift * w
                        if haveContacts, mouthFloorContactStamp[next] >= mouthFloorSubstep - 1 {
                            let n = mouthFloorContactNormal[next], out = d.dot(n)
                            d = out > 0 ? n * out : .zero
                        }
                        workingPositions[next] += d
                        if Self.mouthSolidAreaFloorTransport { workingPreviousPositions[next] += d }
                        at = next
                    }
                }
                workingPositions[v] += shift
                if Self.mouthSolidAreaFloorTransport { workingPreviousPositions[v] += shift }
            }
        }
    }
}

extension SoftBalloon {
    /// Option (degrees, 0 = off, probe knob `vturn`): the visible turn of the outline at a vertex,
    /// the angle between the directions to and from the outline points `visibleTurnArm` of arc
    /// away on each side (the probe's visible spike metric), may differ from the goal shape's
    /// turn over the same span by at most this. The vertex is moved to the offset from its arm
    /// chord that gives the allowed turn (and back inside the chord when it is folded past an
    /// arm end), as transport (position and history together). With `visibleTurnSpreadsCorrection`
    /// the vertices inside the arms follow by a tent weight and the arm points stay; without it the
    /// arm points move the other way at half weight (three point loads, no net momentum, but they
    /// leave sub-arm zig-zags on slack membrane). Gauss-Seidel, `visibleTurnPasses` alternating
    /// sweeps, after every contact pass of a substep; vertices pressed on a wall or window are
    /// left alone (`visibleTurnLeavesContact`). Nothing else in the solver keeps the outline round
    /// at this scale beyond the goal shape. Off: the drag lag moves from 19.2 to 12.6 mm, and the
    /// on-screen gain is not established, see HANDOFF-PROGRESS 2026-12-05 02:00 and 02:15.
    public static var visibleTurnLimit = 0.0
    public static var visibleTurnArm = 0.002
    public static var visibleTurnPasses = 8
    public static var visibleTurnPullsFoldBack = true
    public static var visibleTurnInterpolatesArms = true
    public static var visibleTurnLeavesContact = true
    public static var visibleTurnSpreadsCorrection = true

    func limitVisibleTurns() {
        let limit = Self.visibleTurnLimit * .pi / 180
        guard limit > 0, provenancePoseMutationAllowed(), vertexCount >= 6 else { return }
        let goal = bendingGoal.count == vertexCount ? bendingGoal : restPositions
        guard goal.count == vertexCount else { return }
        let arm = Self.visibleTurnArm
        // The point `arm` of arc away from vertex i along the outline: edge (j, k) at fraction f, as
        // the visible spike metric reads it. Without interpolation it is the first whole vertex at
        // least that far (j == k, f == 0).
        func armPoint(_ i: Int, forward: Bool) -> (j: Int, k: Int, f: Double)? {
            var at = i, acc = 0.0
            for _ in 0..<(vertexCount / 2) {
                let next = forward ? nextVertex[at] : prevVertex[at]
                if next == i { return nil }
                let e = (workingPositions[next] - workingPositions[at]).length
                if acc + e >= arm {
                    return Self.visibleTurnInterpolatesArms ? (at, next, e > 1e-12 ? (arm - acc) / e : 1) : (next, next, 0)
                }
                acc += e; at = next
            }
            return nil
        }
        func point(_ q: [Vector2], _ s: (j: Int, k: Int, f: Double)) -> Vector2 { q[s.j] + (q[s.k] - q[s.j]) * s.f }
        // Gradient of the vertex's offset from its arm chord's midpoint, per moved vertex.
        // Vertices pressed on a wall or window this substep or the last stay where the contact put
        // them: a fold lying flush on a window face shows no spike, and pulling it off the face
        // only makes the window press it back as a row of small bumps.
        let skipContact = Self.visibleTurnLeavesContact
            && penetrationNow.count == vertexCount && lastPenetration.count == vertexCount
        func pressed(_ v: Int) -> Bool { skipContact && (penetrationNow[v] > 0 || lastPenetration[v] > 0) }
        var idx = [Int](repeating: 0, count: 5), grad = [Double](repeating: 0, count: 5), n = 0
        func add(_ v: Int, _ g: Double) {
            guard g != 0, !pressed(v) else { return }
            if let m = idx[0..<n].firstIndex(of: v) { grad[m] += g } else { idx[n] = v; grad[n] = g; n += 1 }
        }
        // Signed turn between the two arms (positive = left turn), as the visible spike metric reads it.
        func turn(_ pa: Vector2, _ p: Vector2, _ pb: Vector2) -> Double {
            let u = p - pa, w = pb - p
            return atan2(u.x * w.y - u.y * w.x, u.dot(w))
        }
        // Offset from the chord (|h|) at which a vertex whose foot splits the chord into d1, d2 turns by
        // `theta` (0 < theta < pi): atan(h/d1) + atan(h/d2) = theta.
        func offset(_ theta: Double, _ d1: Double, _ d2: Double) -> Double {
            let c = d1 + d2, t = tan(theta)
            if abs(theta - .pi / 2) < 1e-6 { return (d1 * d2).squareRoot() }
            let s = (c * c + 4 * t * t * d1 * d2).squareRoot()
            return theta < .pi / 2 ? 2 * d1 * d2 * t / (c + s) : (c + s) / (2 * abs(t))
        }
        var tent: [(Int, Double)] = []
        for pass in 0..<Swift.max(Self.visibleTurnPasses, 1) {
            let order: [Int] = pass % 2 == 0 ? Array(0..<vertexCount) : Array((0..<vertexCount).reversed())
            for i in order where !pressed(i) {
                guard let sa = armPoint(i, forward: false), let sb = armPoint(i, forward: true) else { continue }
                let pa = point(workingPositions, sa), pb = point(workingPositions, sb), p = workingPositions[i]
                let chord = pb - pa, c = chord.length
                guard c > 1e-6 else { continue }
                let dir = chord / c
                let nrm = Vector2(x: -dir.y, y: dir.x)
                let h = (p - (pa + pb) * 0.5).dot(nrm)
                let gt = turn(point(goal, sa), goal[i], point(goal, sb))
                let t = turn(pa, p, pb)
                // Turns near ±180° (a knot tip) wrap: compare on the circle.
                let diff = remainder(t - gt, 2 * .pi)
                guard abs(diff) > limit else { continue }
                let target = Swift.max(-2.97, Swift.min(2.97, remainder(gt + (diff > 0 ? limit : -limit), 2 * .pi)))
                // A left turn puts the vertex on the right of the chord (negative h).
                // A fold-back (the vertex past one arm end, on the chord line) cannot be opened by a
                // sideways move: its foot is also pulled back inside the chord.
                let along = (p - pa).dot(dir)
                let d1 = Swift.max(0.05 * c, Swift.min(0.95 * c, along))
                let goalH = abs(target) < 1e-9 ? 0 : (target > 0 ? -1.0 : 1.0) * offset(abs(target), d1, c - d1)
                let move = nrm * (goalH - h) + (Self.visibleTurnPullsFoldBack ? dir * (d1 - along) : Vector2(x: 0, y: 0))
                if Self.visibleTurnSpreadsCorrection {
                    // Tent: the vertex takes the whole correction, the vertices inside its arms
                    // 1 - (arc to them)/arm of it, the arm points none, so the chord stays and no
                    // new corner forms at the arm ends. Pressed vertices stay.
                    tent.removeAll(keepingCapacity: true)
                    tent.append((i, 1))
                    for side in 0..<2 {
                        let forward = side == 1, end = forward ? sb.j : sa.j
                        var at = i, s = 0.0
                        while at != end {
                            let next = forward ? nextVertex[at] : prevVertex[at]
                            s += (workingPositions[next] - workingPositions[at]).length; at = next
                            tent.append((at, Swift.max(0, 1 - s / arm)))
                        }
                    }
                    for (v, phi) in tent where phi > 0 && !pressed(v) {
                        let d = move * phi
                        workingPositions[v] += d; workingPreviousPositions[v] += d
                    }
                    continue
                }
                n = 0
                add(i, 1)
                add(sa.j, -0.5 * (1 - sa.f)); add(sa.k, -0.5 * sa.f); add(sb.j, -0.5 * (1 - sb.f)); add(sb.k, -0.5 * sb.f)
                var denom = 0.0
                for m in 0..<n { denom += grad[m] * grad[m] / workingMasses[idx[m]] }
                guard denom > 1e-18 else { continue }
                let lambda = move / denom
                // Positions and previous positions move together: the correction carries no velocity.
                for m in 0..<n {
                    let d = lambda * (grad[m] / workingMasses[idx[m]])
                    workingPositions[idx[m]] += d; workingPreviousPositions[idx[m]] += d
                }
            }
        }
    }
}

// MARK: - Free wall gap (default 2.5 mm since 2026-12-05, user decision)

extension SoftBalloon {
    /// Gap floor (metres, 0 = off; probe knob `wallgap` in mm, `wallgap=0` turns it off). Two walls of one outline loop that
    /// face each other across open space (a cleft between ears, lobes or curls) may not close
    /// below min(this, their gap in the goal shape, their gap at the substep start) within a
    /// substep. It is a contact between the walls: the closing motion stops (positions only, so
    /// the approach velocity is gone), nothing is pushed apart beyond where the substep began, and
    /// a pair already crossed is left to the endpoint's own checks: the vertex is on the material
    /// side of the edge, or an edge at the vertex passes through the edge or its neighbours.
    ///
    /// Why: the production endpoint keeps no self-contact rows and admits a same-loop crossing
    /// whose shallowest end is within sqrt(2) px of the other edge as surface contact, so walls
    /// that keep closing (the inertia at the end of a fast deflation; the gas area push, which
    /// moves both walls of a narrow cleft into it, at the first puff from empty) walk through
    /// each other a little every substep. Where they meet above the bottom of the cleft, the
    /// bottom becomes a closed pocket of winding 0, a pinhole in the fill (soft100 Bunny ears,
    /// Notes lobes, Treble waist; Treble's 3 mm empty waist also at the default softness).
    /// A gap the screen cannot show as open (about 2 px) seals the pocket just as well, hence
    /// the floor; walls authored closer than it keep their goal gap.
    ///
    /// Only open-space pairs: a vertex on the material side of the opposite edge (the two walls
    /// of a thin part such as the neck tube, with gas between them) is not a facing pair. The
    /// mouth region (its vertices and edges, so the knot/body crotch too) and vertices pressed
    /// by a wall or window this substep or the last are left alone, as are pairs within
    /// `freeWallGapMinRing` vertices along the loop.
    public static var freeWallGapFloor = 0.0025
    public static var freeWallGapMinRing = 3
    public static var freeWallGapPasses = 2
    /// A facing pair is at least this many floors apart along the outline (probe `wallgaparc`).
    public static var freeWallGapMinArc = 3.0
    /// Diagnosis: corrections applied since the last reset (count, largest metres).
    public static var diagnosticFreeWallGapCount = 0
    public static var diagnosticFreeWallGapMax = 0.0
    /// Diagnosis: corrections per moved vertex since the last reset.
    public static var diagnosticFreeWallGapVertices: [Int: Int] = [:]
    /// Diagnosis: time spent in the pass since the last reset, seconds.
    public static var diagnosticFreeWallGapSeconds = 0.0

    func keepFreeWallGap() {
        let floor = Self.freeWallGapFloor
        let n = vertexCount
        guard floor > 0, n >= 8, provenancePoseMutationAllowed(),
              selfCCDStartPositions.count == n, workingMasses.count == n else { return }
        let goal: [Vector2]? = selfContactGoal.flatMap { $0.count == n ? $0 : nil }
        let pressedKnown = penetrationNow.count == n && lastPenetration.count == n
        let masses = workingMasses, pressNow = penetrationNow, pressLast = lastPenetration
        let mouthRegions = regions.indices.filter { regions[$0].name == "nozzle" }
        var fixed = [Bool](repeating: false, count: n), mouth = [Bool](repeating: false, count: n)
        for v in 0..<n {
            mouth[v] = mouthRegions.contains(regionOfVertex[v])
            if mouth[v] || masses[v] <= 0
                || (pressedKnown && (pressNow[v] > 0 || pressLast[v] > 0)) { fixed[v] = true }
        }
        let start = selfCCDStartPositions
        // Local copy: the stored property costs an exclusivity check per read; written back once.
        var pos = workingPositions, moved = false
        let reach = floor * 1.5
        let minArc = Self.freeWallGapMinArc * floor
        // Broad phase: runs of `chunk` consecutive vertices of a loop, the box of their edges.
        // Two runs are tested pair by pair only if their boxes come within the reach. The same
        // or neighbouring runs also need their edge directions to spread wider than a cone of
        // half-angle acos(reach / minArc): inside such a cone a path of length s spans a chord of
        // at least s * reach / minArc, so no pair along it is both minArc apart along the outline
        // and nearer than the reach.
        let chunk = 8
        var cStart: [Int] = [], cCount: [Int] = [], cLoop: [Int] = []
        for (li, r) in loopRanges.enumerated() {
            var k = 0
            while k < r.count { cStart.append(r.start + k); cCount.append(Swift.min(chunk, r.count - k)); cLoop.append(li); k += chunk }
        }
        let nc = cStart.count
        var unit = [Vector2](repeating: .zero, count: n), edgeLength = [Double](repeating: 0, count: n)
        var bLo = [Vector2](repeating: .zero, count: nc), bHi = [Vector2](repeating: .zero, count: nc)
        var uSum = [Vector2](repeating: .zero, count: nc)
        for c in 0..<nc {
            var lo = pos[cStart[c]], hi = lo, sum = Vector2.zero
            for v in cStart[c]..<(cStart[c] + cCount[c]) {
                let d = pos[nextVertex[v]] - pos[v], l = d.length
                edgeLength[v] = l
                if l > 1e-15 { unit[v] = d * (1 / l) }
                sum += unit[v]
                let q = pos[nextVertex[v]]
                lo = Vector2(x: Swift.min(lo.x, q.x), y: Swift.min(lo.y, q.y))
                hi = Vector2(x: Swift.max(hi.x, q.x), y: Swift.max(hi.y, q.y))
            }
            guard lo.x.isFinite, lo.y.isFinite, hi.x.isFinite, hi.y.isFinite else { return }
            bLo[c] = lo; bHi[c] = hi; uSum[c] = sum
        }
        let coneCos = minArc > reach ? reach / minArc : 2.0   // > 1: every run pair is tested
        func straight(_ c0: Int, _ c1: Int) -> Bool {
            var m = uSum[c0] + (c1 == c0 ? .zero : uSum[c1])
            let ml = m.length
            guard ml > 1e-15 else { return false }
            m = m * (1 / ml)
            for v in cStart[c0]..<(cStart[c0] + cCount[c0]) where unit[v].dot(m) < coneCos { return false }
            if c1 != c0 { for v in cStart[c1]..<(cStart[c1] + cCount[c1]) where unit[v].dot(m) < coneCos { return false } }
            return true
        }
        // Partner runs of each run, ascending (so the pairs come in the order v, then e).
        var runPairs: [(Int, Int)] = []
        for c0 in 0..<nc {
            for c1 in c0..<nc where cLoop[c1] == cLoop[c0] {
                guard bLo[c0].x - bHi[c1].x < reach, bLo[c1].x - bHi[c0].x < reach,
                      bLo[c0].y - bHi[c1].y < reach, bLo[c1].y - bHi[c0].y < reach else { continue }
                let r = loopRanges[cLoop[c0]], runs = (r.count + chunk - 1) / chunk
                let i0 = (cStart[c0] - r.start) / chunk, i1 = (cStart[c1] - r.start) / chunk
                let gap = Swift.min(abs(i0 - i1), runs - abs(i0 - i1))
                if gap <= 1 && straight(c0, c1) { continue }
                runPairs.append((c0, c1))
            }
        }
        var pStart = [Int](repeating: 0, count: nc + 1)
        for (a, b) in runPairs { pStart[a + 1] += 1; if b != a { pStart[b + 1] += 1 } }
        for c in 0..<nc { pStart[c + 1] += pStart[c] }
        var pFill = pStart, pList = [Int](repeating: 0, count: pStart[nc])
        for (a, b) in runPairs { pList[pFill[a]] = b; pFill[a] += 1; if b != a { pList[pFill[b]] = a; pFill[b] += 1 } }
        var runOf = [Int](repeating: 0, count: n)
        for c in 0..<nc { for v in cStart[c]..<(cStart[c] + cCount[c]) { runOf[v] = c } }
        let minRing = Swift.max(Self.freeWallGapMinRing, 2)
        // Arc length along each loop (current pose): a facing pair is far apart along the
        // outline compared with its gap; the two sides of the round bottom of a cleft are not.
        var arcAt = [Double](repeating: 0, count: n), loopLength = [Double](repeating: 0, count: loopRanges.count)
        for (li, r) in loopRanges.enumerated() {
            var acc = 0.0
            for k in 0..<r.count {
                let v = r.start + k
                arcAt[v] = acc
                acc += edgeLength[v]
            }
            loopLength[li] = acc
        }
        for _ in 0..<Swift.max(Self.freeWallGapPasses, 1) {
            var any = false
            for v in 0..<n where !fixed[v] {
                for pi in pStart[runOf[v]]..<pStart[runOf[v] + 1] {
                  let run = pList[pi]
                  let p0 = pos[v], rc = loopRanges[cLoop[run]].count
                  guard p0.x > bLo[run].x - reach, p0.x < bHi[run].x + reach,
                        p0.y > bLo[run].y - reach, p0.y < bHi[run].y + reach else { continue }
                  for e in cStart[run]..<(cStart[run] + cCount[run]) {
                    let f = nextVertex[e]
                    // Same loop, contiguous indices: ring distance without the modulo.
                    let de = abs(v - e), df = abs(v - f)
                    guard f >= 0, !(fixed[e] && fixed[f]), !mouth[e], !mouth[f],
                          Swift.min(de, rc - de) >= minRing, Swift.min(df, rc - df) >= minRing else { continue }
                    let p = pos[v], a = pos[e], b = pos[f]
                    let ab = b - a, l2 = ab.lengthSquared
                    guard l2 > 1e-18 else { continue }
                    let len = l2.squareRoot()
                    let t = Swift.min(Swift.max((p - a).dot(ab) / l2, 0), 1)
                    let q = a + ab * t
                    let rel = p - q, d = rel.length
                    guard d < reach else { continue }
                    do {
                        let L = loopLength[loopOfVertex[v]], sq = arcAt[e] + t * len
                        let da = abs(arcAt[v] - sq)
                        guard Swift.min(da, L - da) >= minArc else { continue }
                    }
                    // Open side of the edge: the right of its direction (outer loops run
                    // counterclockwise, holes clockwise), away from the material.
                    let open = Vector2(x: ab.y / len, y: -ab.x / len)
                    let side = rel.dot(open)
                    // Where the pair stood at the substep start (same edge parameter).
                    let sa = start[e], sb = start[f], sp = start[v]
                    let sab = sb - sa, sl2 = sab.lengthSquared
                    guard sl2 > 1e-18 else { continue }
                    let st = Swift.min(Swift.max((sp - sa).dot(sab) / sl2, 0), 1)
                    let srel = sp - (sa + sab * st)
                    let sOpen = Vector2(x: sab.y, y: -sab.x) * (1 / sl2.squareRoot())
                    guard srel.dot(sOpen) > 0 else { continue }   // not a facing pair at the start
                    var target = Swift.min(floor, srel.length)
                    if let g = goal {
                        target = Swift.min(target, g[v].distance(to: PolygonMath.closestPoint(on: g[e], g[f], to: g[v])))
                    }
                    // Open side only: a vertex on the material side (crossed, or a locally folded
                    // edge whose open side has turned over) is left to the endpoint's own checks.
                    guard side > 0, d < target, d > 1e-12 else { continue }
                    // A pair inside a crossing: an edge at v already passes through the edge or
                    // one of its neighbours, so v is the far end of a crossing (the endpoint admits
                    // local ones), not a facing wall. Pushing it out stretches the crossing deeper
                    // (and fights the endpoint every substep); the crossing stays the endpoint's.
                    do {
                        let pv = pos[prevVertex[v]], nv = pos[nextVertex[v]]
                        let pe = pos[prevVertex[e]], nf = pos[nextVertex[f]]
                        var crossed = false
                        for (s0, s1) in [(pe, a), (a, b), (b, nf)] where !crossed {
                            crossed = PolygonMath.segmentsIntersect(pv, p, s0, s1)
                                || PolygonMath.segmentsIntersect(p, nv, s0, s1)
                        }
                        if crossed { continue }
                    }
                    let dir = rel * (1 / d), c = target - d
                    let wv = fixed[v] ? 0 : 1 / masses[v]
                    let wa = fixed[e] ? 0 : 1 / masses[e], wb = fixed[f] ? 0 : 1 / masses[f]
                    let den = wv + (1 - t) * (1 - t) * wa + t * t * wb
                    guard den > 0, c > 0 else { continue }
                    let lambda = c / den
                    pos[v] += dir * (wv * lambda)
                    pos[e] -= dir * ((1 - t) * wa * lambda)
                    pos[f] -= dir * (t * wb * lambda)
                    any = true; moved = true
                    // The count is read under the lock too: bodies run this pass on several workers.
                    Self.diagnosticCounterLock.lock()
                    if Self.diagnosticFreeWallGapCount >= 0 {
                        Self.diagnosticFreeWallGapCount += 1
                        Self.diagnosticFreeWallGapMax = Swift.max(Self.diagnosticFreeWallGapMax, c)
                        Self.diagnosticFreeWallGapVertices[v, default: 0] += 1
                    }
                    Self.diagnosticCounterLock.unlock()
                  }
                }
            }
            if !any { break }
        }
        if moved { workingPositions = pos }
    }
}
