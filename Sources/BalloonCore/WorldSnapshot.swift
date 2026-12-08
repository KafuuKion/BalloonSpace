import Foundation

/// 气嘴框架（渲染结口装饰与喷流方向用）。
public struct NozzleSnapshot: Equatable, Sendable {
    /// 结顶点对中点，米。
    public var base: SIMD2<Float>
    /// 结中点指向唇中点的单位向量。
    public var axis: SIMD2<Float>
    /// 是否打结。
    public var isTied: Bool
    /// 唇顶点对距离，米。
    public var lipWidth: Float

    public init(base: SIMD2<Float>, axis: SIMD2<Float>, isTied: Bool, lipWidth: Float) {
        self.base = base
        self.axis = axis
        self.isTied = isTied
        self.lipWidth = lipWidth
    }
}

/// 本帧与窗口或边界接触的顶点及外法向。legacy渲染据此外投影；物理已解边界保留这些接触数据而不再投影。
public struct ContactNormalSnapshot: Equatable, Sendable {
    public var vertex: Int
    public var normal: SIMD2<Float>
    /// 接触的窗口编号；边界接触为nil。
    public var windowID: Int?

    public init(vertex: Int, normal: SIMD2<Float>, windowID: Int?) {
        self.vertex = vertex
        self.normal = normal
        self.windowID = windowID
    }
}

/// 一个腔的液面（水位可视化，**IF提案：编号由编排者登记**）。世界坐标，米。
///
/// 着色器判「在水下」只要一句：`d = dot(p - origin, normal) - amplitude·cos(2π·dot(p - origin, tangent)/waveLength)`，
/// `d < 0`即在水下。`tangent`是`normal`逆时针转90°，不单独占字段。
/// 静止时`normal`等于重力反向、`amplitude`为0，退化成一条水平线；
/// 晃荡时`normal`随有效重力（g减去腔加速度）倾斜、`amplitude`给一阶驻波，见`Region.advanceLiquidSurface`。
///
/// 只作渲染修饰：静压力仍按水平液面算（`SoftBalloon.accumulateHydrostaticForces`未改），
/// 因此开关它不影响任何力学量。
public struct LiquidSurfaceSnapshot: Equatable, Sendable {
    /// 该腔在`BalloonSnapshot.regionShape`（与`SoftBalloon.regions`同序）里的下标。
    public var region: Int
    /// 液面上的参考点：水平液面与腔水平中心的交点。
    public var origin: SIMD2<Float>
    /// 液面法向（由液体指向气体，单位向量）。
    public var normal: SIMD2<Float>
    /// 一阶驻波振幅，米（0为平的）。
    public var waveAmplitude: Float
    /// 一阶驻波的波长，米（取腔在液面处的宽度的2倍）。
    public var waveLength: Float
    /// 液体占该腔等效体积的比例，0到1。
    public var fillFraction: Float

    public init(region: Int, origin: SIMD2<Float>, normal: SIMD2<Float>,
                waveAmplitude: Float, waveLength: Float, fillFraction: Float) {
        self.region = region
        self.origin = origin
        self.normal = normal
        self.waveAmplitude = waveAmplitude
        self.waveLength = waveLength
        self.fillFraction = fillFraction
    }
}

/// 单只气球的渲染与UI快照。不可变值类型，米，世界坐标。
public struct BalloonSnapshot: Equatable, Sendable {
    public var id: BalloonID
    public var shape: BalloonShape
    public var color: BalloonColor
    public var layer: BalloonLayer
    /// 这一层是不是用户在右键菜单／IPC 里显式选的（IF-6）。存档要用它把「用户摆的层级」
    /// 与「退避退出来的层级」分开存（需求方2026-09-18）。默认值让既有构造点不必改。
    public var layerIsExplicit: Bool = false
    /// 外环顶点（逆时针）。带孔形状的孔环顶点接在后面，分段见`loopSizes`。
    public var vertices: [SIMD2<Float>]
    /// 各环的顶点数（外环在前，孔环在后；单环形状为[顶点数]）。命中测试要用它把孔挖掉（10.1 v1.2）。
    public var loopSizes: [Int]
    /// 原始拉伸读数：legacy路径采用区域/喉道混合值；选定局部颈材料路径以相邻轴向边拉伸覆盖局部值，均做λ_max截断。
    /// 需要光学语义的呈现路径使用独立认证的opticalMembraneStretchPerVertex。
    public var lambdaPerVertex: [Float]
    /// Current-owner presentation readout; raw mechanical lambdaPerVertex is unchanged.
    /// Nil only for legacy/manual snapshots; never substitutes for product authority.
    public internal(set) var opticalMembraneStretchPerVertex: [Float]? = nil
    public internal(set) var opticalMembraneStretchPolicyIdentity: String? = nil
    /// 各区域形态参数s_key∈[-1,1]（-1未充气、0标准、1极限）。
    public var regionShape: [Float]
    public var nozzle: NozzleSnapshot
    public var contactNormals: [ContactNormalSnapshot]
    /// 当前快照的边界已包含物理求解的窗口接触几何，渲染不得按更新的窗口表再次稀疏外投影。
    /// 这不保证边界已追上渲染时的实时窗口；暂时重叠须由后续物理求解处理。legacy默认仍做外投影。
    public var windowContactGeometrySolved: Bool = false
    /// Remaining normal-layer entry window (s) after returning from a retreated layer; when positive,
    /// `BalloonMeshBuffers.build` skips legacy window projection so eased retreat return is not snapped.
    public var normalLayerEntryRemaining: Double = 0
    public var isSelected: Bool
    public var isGrabbed: Bool
    public var isPinned: Bool
    public var isAutoInflating: Bool
    /// 显示用平衡压差（气嘴所连腔），Pa。
    public var pressureDeltaPa: Double
    /// 总气体摩尔数（UI启用状态判断用）。
    public var totalMoles: Double
    /// 总气量相对标准状态的比例（IF-2）：持久化存它而不是摩尔数，换资产版本或尺寸倍率后仍然可用。
    public var fillRatio: Double
    /// 主要内容物种（摩尔数最大者；只有液体时为液态水）。
    public var dominantSpecies: GasSpecies
    /// 顶点算术中心。NOT the body's centre: outlines sample the neck densely, so on the
    /// NC7 Round (166 vertices) this sits about 106 mm below the area centroid, next to
    /// the knot. Kept as the vertex mean because persistence, restore placement and
    /// relative-motion checks use it as a stable reference; use `areaCentroid` for the
    /// body's centre (shading, lights, a default pin point).
    public var centroid: SIMD2<Float>
    /// Centre of the outline's area (outer loop minus holes), computed from `vertices`
    /// and `loopSizes` at construction; `centroid` when the outline is degenerate.
    /// Code that moves `vertices` afterwards must move this too.
    public var areaCentroid: SIMD2<Float>
    /// 图案叠加选择（需求1下半，图案批次4，IF-7）。世界只透传给渲染，与`color`并列。
    /// 默认`.none`：既有构造点（世界自己造快照、既有单元测试）不受影响。
    public var decor: BalloonDecor
    /// 这一只被用户禁用了退避（需求方2026-09-18菜单变更第2项，IF-9）。
    /// 右键菜单的勾选项读的就是它——菜单只认快照，不问世界内部状态（指引10.1）。
    /// 默认`false`让既有构造点不必改。
    public var retreatDisabled: Bool = false
    /// 逐球颈部柔软度覆盖值；nil采用出生默认值。选定局部材料路径经力学owner准入后应用，
    /// 其它路径可仅保留元数据；该字段本身不代表UI、参数范围或完整生命周期已验收。
    public var neckSoftnessOverride: Double? = nil
    /// Q71：出生时从该形状设置复制的默认值。之后形状默认值改变时，已有球保持此值。
    public var neckSoftnessDefault: Double = 50
    /// Q73：建模时采用的有效线性尺寸倍率。旧快照的构造点默认为1。
    public var sizeScale: Double = 1
    /// Q73：右键滑块值，乘在出生时的全局与形状倍率之上。
    public var sizeMultiplier: Double = 1
    public var ordinaryFluidArchive: Ordinary1xFluidArchive? = nil
    public var ordinaryGasArchive: Ordinary1xGasArchive? = nil
    public var ordinaryMaterialArchive: OrdinaryMaterialArchive? = nil
    /// Diagnostic-only selected body+terminal semantic identity. Any nonnil value
    /// forbids legacy capture/restore serialization; it is never restore authority.
    /// Nil preserves the existing legacy snapshot and persistence behavior.
    public var nonpersistablePhysicalReferenceIdentity: String? = nil
    public internal(set) var selectedHoleRenderPayload: SelectedHoleRenderPayload? = nil
    /// 各腔的液面（水位可视化，**IF提案**）。`nil`＝没算（特性关着，`PhysicsWorld.liquidSurfacesEnabled`默认false）
    /// 或这只球里没有液体；空数组不会出现。默认`nil`让既有构造点与旧存档、旧快照逐字段不变。
    public var liquidSurfaces: [LiquidSurfaceSnapshot]?
    /// Idle sleep (Q65/R22): this balloon is asleep, left out of the physics step with its exact
    /// state kept until a wake rule fires (`PhysicsWorld.prepareIdleSleep`). Diagnostics and the
    /// control tool only; rendering ignores it. Default false keeps existing construction sites.
    public var isAsleep: Bool = false

    /// 逐字段构造（IF-2）：世界自己构造快照不需要它，渲染与光照的单元测试要能造出可控的输入。
    public init(id: BalloonID, shape: BalloonShape, color: BalloonColor, layer: BalloonLayer,
                vertices: [SIMD2<Float>], loopSizes: [Int], lambdaPerVertex: [Float], regionShape: [Float],
                nozzle: NozzleSnapshot, contactNormals: [ContactNormalSnapshot],
                isSelected: Bool, isGrabbed: Bool, isPinned: Bool, isAutoInflating: Bool,
                pressureDeltaPa: Double, totalMoles: Double, fillRatio: Double,
                dominantSpecies: GasSpecies, centroid: SIMD2<Float>, decor: BalloonDecor = .none,
                retreatDisabled: Bool = false, neckSoftnessOverride: Double? = nil,
                neckSoftnessDefault: Double = 50, sizeScale: Double = 1,
                sizeMultiplier: Double = 1) {
        self.retreatDisabled = retreatDisabled
        self.neckSoftnessOverride = neckSoftnessOverride
        self.neckSoftnessDefault = neckSoftnessDefault
        self.sizeScale = sizeScale
        self.sizeMultiplier = sizeMultiplier
        self.id = id
        self.shape = shape
        self.color = color
        self.layer = layer
        self.vertices = vertices
        self.loopSizes = loopSizes
        self.lambdaPerVertex = lambdaPerVertex
        self.regionShape = regionShape
        self.nozzle = nozzle
        self.contactNormals = contactNormals
        self.isSelected = isSelected
        self.isGrabbed = isGrabbed
        self.isPinned = isPinned
        self.isAutoInflating = isAutoInflating
        self.pressureDeltaPa = pressureDeltaPa
        self.totalMoles = totalMoles
        self.fillRatio = fillRatio
        self.dominantSpecies = dominantSpecies
        self.centroid = centroid
        self.areaCentroid = BalloonSnapshot.areaCentroid(vertices: vertices, loopSizes: loopSizes) ?? centroid
        self.decor = decor
    }

    /// Area centroid of an outline: the outer loop (first) minus the hole loops after it,
    /// independent of each loop's winding. Nil when the loops do not match `vertices` or the
    /// net area is negligible.
    public static func areaCentroid(vertices: [SIMD2<Float>], loopSizes: [Int]) -> SIMD2<Float>? {
        let sizes = loopSizes.isEmpty ? [vertices.count] : loopSizes
        guard let reference = vertices.first, sizes.reduce(0, +) == vertices.count else { return nil }
        let rx = Double(reference.x), ry = Double(reference.y)
        var area = 0.0, mx = 0.0, my = 0.0, start = 0
        for (k, size) in sizes.enumerated() {
            defer { start += size }
            guard size >= 3 else { continue }
            var a = 0.0, cx = 0.0, cy = 0.0
            for i in 0..<size {
                let p = vertices[start + i], q = vertices[start + (i + 1) % size]
                let px = Double(p.x) - rx, py = Double(p.y) - ry
                let qx = Double(q.x) - rx, qy = Double(q.y) - ry
                let cross = px * qy - qx * py
                a += cross; cx += (px + qx) * cross; cy += (py + qy) * cross
            }
            // Outer loop adds its area, holes remove theirs, whatever their winding.
            let sign = (k == 0 ? 1.0 : -1.0) * (a < 0 ? -1.0 : 1.0)
            area += sign * a / 2; mx += sign * cx / 6; my += sign * cy / 6
        }
        guard area.isFinite, abs(area) > 1e-12, mx.isFinite, my.isFinite else { return nil }
        return SIMD2(Float(rx + mx / area), Float(ry + my / area))
    }
}

/// 逐只气球的退避诊断（需求方2026-09-18：「下次复现时一条命令就能抓到状态」）。
///
/// 为什么走快照而不是给`PhysicsWorld`开一个公开读方法：世界只在物理线程上被碰，
/// 应用层与IPC都在别的线程；既有的一切跨线程读都走`WorldSnapshot`（IF-2），这条跟随。
/// 便宜的量（矩形相交）对每只球都算，贵的量（面积亏空、最坏挤压量）只对**非普通层或退避中**
/// 的球现算，普通层的球直接读帧首`applyCrowdingRetreat`已经算过的那一份，不重复花钱。
public struct RetreatDiagnostic: Equatable, Sendable {
    public var id: BalloonID
    public var shape: BalloonShape
    public var layer: BalloonLayer
    /// 用户显式摆的层级：这种不归还是**设计**，不是缺陷。
    public var layerIsExplicit: Bool
    public var isPinned: Bool
    public var isRetreated: Bool
    /// 「无」「拥挤」「遮盖」「压扁」「挤压」「后层出生或存档恢复」。
    public var reason: String
    /// 进入本次退避的帧号（`WorldSnapshot.tick`同一口径）；-1＝当前没有退避。
    public var enteredTick: Int
    public var retreatedSeconds: Double
    /// 记下的致压窗口，与其中还留在窗口表里的那些。
    public var blockerIDs: [Int]
    public var blockersStillTracked: [Int]
    /// 各返回判据当前的量与它们各自的门限。
    public var coverage: Double
    public var coverageReleaseBelow: Double
    public var allWindowOverlap: Double
    public var allWindowOverlapLimit: Double
    public var blockerOverlap: Double
    public var blockerOverlapLimit: Double
    public var crowding: Double
    public var crowdingReleaseBelow: Double
    public var areaDeficit: Double
    public var worstSqueeze: Double
    public var speedLimitRemaining: Double
    public var normalLayerEntryRemaining: Double
    /// 当前这条原因对应的返回判据是不是已经成立。true 却还留在非普通层＝有别的东西挡着，是缺陷信号。
    public var releaseSatisfied: Bool
    /// 一句话结论，直接打给需求方看。
    public var verdict: String

    public init(id: BalloonID, shape: BalloonShape, layer: BalloonLayer, layerIsExplicit: Bool,
                isPinned: Bool, isRetreated: Bool, reason: String, enteredTick: Int,
                retreatedSeconds: Double, blockerIDs: [Int], blockersStillTracked: [Int],
                coverage: Double, coverageReleaseBelow: Double,
                allWindowOverlap: Double, allWindowOverlapLimit: Double,
                blockerOverlap: Double, blockerOverlapLimit: Double,
                crowding: Double, crowdingReleaseBelow: Double,
                areaDeficit: Double, worstSqueeze: Double,
                speedLimitRemaining: Double, normalLayerEntryRemaining: Double,
                releaseSatisfied: Bool, verdict: String) {
        self.id = id
        self.shape = shape
        self.layer = layer
        self.layerIsExplicit = layerIsExplicit
        self.isPinned = isPinned
        self.isRetreated = isRetreated
        self.reason = reason
        self.enteredTick = enteredTick
        self.retreatedSeconds = retreatedSeconds
        self.blockerIDs = blockerIDs
        self.blockersStillTracked = blockersStillTracked
        self.coverage = coverage
        self.coverageReleaseBelow = coverageReleaseBelow
        self.allWindowOverlap = allWindowOverlap
        self.allWindowOverlapLimit = allWindowOverlapLimit
        self.blockerOverlap = blockerOverlap
        self.blockerOverlapLimit = blockerOverlapLimit
        self.crowding = crowding
        self.crowdingReleaseBelow = crowdingReleaseBelow
        self.areaDeficit = areaDeficit
        self.worstSqueeze = worstSqueeze
        self.speedLimitRemaining = speedLimitRemaining
        self.normalLayerEntryRemaining = normalLayerEntryRemaining
        self.releaseSatisfied = releaseSatisfied
        self.verdict = verdict
    }
}

/// 连接快照。
public struct ConnectionSnapshot: Equatable, Sendable {
    /// The actual band's runtime ID. Old/synthetic snapshots may omit it: draw them, but do not target them by index.
    public var id: Int?
    public enum Kind: String, Codable, Sendable {
        case rubberBandBalloon
        case rubberBandWindow
    }
    public var kind: Kind
    public var balloonA: BalloonID
    public var balloonB: BalloonID?
    public var windowID: Int?
    public var windowEdgeAnchor: WindowEdgeAnchor?
    public var endpointA: SIMD2<Float>
    public var endpointB: SIMD2<Float>
    /// 珠子链的中间点（决策150），不含两端；空表示按直线画。
    public var points: [SIMD2<Float>] = []
    /// 当前是否施力（窗口不在追踪列表时保留连接但不施力，Q10）。
    public var isActive: Bool

    /// 逐字段构造（IF-2）：单元测试要能造可控的连接快照。
    public init(kind: Kind, balloonA: BalloonID, balloonB: BalloonID?, windowID: Int?,
                endpointA: SIMD2<Float>, endpointB: SIMD2<Float>, isActive: Bool,
                points: [SIMD2<Float>] = [], windowEdgeAnchor: WindowEdgeAnchor? = nil, id: Int? = nil) {
        self.id = id
        self.points = points
        self.kind = kind
        self.balloonA = balloonA
        self.balloonB = balloonB
        self.windowID = windowID
        self.windowEdgeAnchor = windowEdgeAnchor
        self.endpointA = endpointA
        self.endpointB = endpointB
        self.isActive = isActive
    }
}

/// 「永远在一起」共享气嘴粒子快照。
public struct SharedNozzleNodeSnapshot: Equatable, Sendable {
    public var members: [BalloonID]
    public var position: SIMD2<Float>

    public init(members: [BalloonID], position: SIMD2<Float>) {
        self.members = members
        self.position = position
    }
}

/// 世界快照：物理线程每tick产出一份，渲染与UI只读。
public struct WorldSnapshot: Equatable, Sendable {
    /// Filled only by opt-in successful World.step publication, never by the
    /// generic snapshot builder used in failure diagnostics.
    public internal(set) var selectedDryColdPublication: SelectedDryColdPublication? = nil
    public internal(set) var selectedDryColdCaptureFailure: String? = nil
    public var ordinaryFluidStartupState: OrdinaryFluidStartupState = .notSelected
    public var ordinaryFluidCaptureFailure: OrdinaryFluidCaptureFailure? = nil
    public var ordinaryWorldEpoch: UUID? = nil
    public var ordinaryAppliedCommandRevision: UInt64 = 0
    public var ordinaryPublication: UInt64 = 0
    public var ordinaryBirthProgress: Ordinary1xBirthProgress? = nil
    public var ordinaryConnectionReceipt: Ordinary1xConnectionReceipt? = nil
    public var tick: Int
    public var simTime: Double
    public var balloons: [BalloonSnapshot]
    public var connections: [ConnectionSnapshot]
    /// nil is a legacy snapshot; 2.x publishes the window IDs committed to its command table, including an empty table.
    public var connectionWindowIDs: [Int]? = nil
    public var sharedNozzleNodes: [SharedNozzleNodeSnapshot]
    public var isPaused: Bool
    /// 有效时间倍率（子步数触顶时低于设置值）。
    public var effectiveTimeScale: Double
    /// 本tick物理耗时，秒（性能监视用，不影响确定性）。
    public var stepDuration: Double
    /// 开机以来「单帧位移上限」一共夹住过多少次（决策181）。
    /// 这道闸是兜底不是物理规则，每次响都意味着有一条我们还不知道的位置修正路径，
    /// 所以计数要能被应用层读到；逐次的明细（哪一帧、哪只球、哪条来路、夹掉多少米）在
    /// `PhysicsWorld.frameDisplacementClampLog`里。默认值让既有的构造点不必改。
    public var frameDisplacementClampCount: Int = 0
    /// 当前世界里还有气球装着的内容物（IF-5），按`GasSpecies.gasSlots`的顺序去重。
    /// 设置页据此禁止删除仍在使用的自定义气体：主内容物不够用，混气时的少数派也算在内。
    /// 默认值让既有的构造点不必改。
    public var gasSpeciesInUse: [GasSpecies] = []
    public var ordinaryNextGasSpeciesID: String? = nil
    /// 逐只气球的退避诊断（`balloonctl retreat`，需求方2026-09-18）。默认空让既有构造点不必改。
    public var retreatDiagnostics: [RetreatDiagnostic] = []
    /// 逐字段构造（IF-2）：世界自己构造快照不需要它，界面与菜单的单元测试要能造可控输入。
    public init(tick: Int, simTime: Double, balloons: [BalloonSnapshot], connections: [ConnectionSnapshot],
                sharedNozzleNodes: [SharedNozzleNodeSnapshot], isPaused: Bool,
                effectiveTimeScale: Double, stepDuration: Double,
                frameDisplacementClampCount: Int = 0, gasSpeciesInUse: [GasSpecies] = []) {
        self.gasSpeciesInUse = gasSpeciesInUse
        self.tick = tick
        self.simTime = simTime
        self.balloons = balloons
        self.connections = connections
        self.sharedNozzleNodes = sharedNozzleNodes
        self.isPaused = isPaused
        self.effectiveTimeScale = effectiveTimeScale
        self.stepDuration = stepDuration
        self.frameDisplacementClampCount = frameDisplacementClampCount
    }

}
