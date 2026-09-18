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

/// 本帧与窗口或边界接触的顶点及外法向，渲染阶段据此对顶点做窗口矩形外投影（开发指引3.2第12条）。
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

/// 单只气球的渲染与UI快照。不可变值类型，米，世界坐标。
public struct BalloonSnapshot: Equatable, Sendable {
    public var id: BalloonID
    public var shape: BalloonShape
    public var color: BalloonColor
    public var layer: BalloonLayer
    /// 外环顶点（逆时针）。带孔形状的孔环顶点接在后面，分段见`loopSizes`。
    public var vertices: [SIMD2<Float>]
    /// 各环的顶点数（外环在前，孔环在后；单环形状为[顶点数]）。命中测试要用它把孔挖掉（10.1 v1.2）。
    public var loopSizes: [Int]
    /// 逐顶点拉伸比（喉道两侧各3个顶点线性插值，已做λ_max截断）。
    public var lambdaPerVertex: [Float]
    /// 各区域形态参数s_key∈[-1,1]（-1未充气、0标准、1极限）。
    public var regionShape: [Float]
    public var nozzle: NozzleSnapshot
    public var contactNormals: [ContactNormalSnapshot]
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
    /// 顶点算术中心。
    public var centroid: SIMD2<Float>
    /// 图案叠加选择（需求1下半，图案批次4，IF-7）。世界只透传给渲染，与`color`并列。
    /// 默认`.none`：既有构造点（世界自己造快照、既有单元测试）不受影响。
    public var decor: BalloonDecor
    /// 这一只被用户禁用了退避（需求方2026-09-18菜单变更第2项，IF-9）。
    /// 右键菜单的勾选项读的就是它——菜单只认快照，不问世界内部状态（指引10.1）。
    /// 默认`false`让既有构造点不必改。
    public var retreatDisabled: Bool = false

    /// 逐字段构造（IF-2）：世界自己构造快照不需要它，渲染与光照的单元测试要能造出可控的输入。
    public init(id: BalloonID, shape: BalloonShape, color: BalloonColor, layer: BalloonLayer,
                vertices: [SIMD2<Float>], loopSizes: [Int], lambdaPerVertex: [Float], regionShape: [Float],
                nozzle: NozzleSnapshot, contactNormals: [ContactNormalSnapshot],
                isSelected: Bool, isGrabbed: Bool, isPinned: Bool, isAutoInflating: Bool,
                pressureDeltaPa: Double, totalMoles: Double, fillRatio: Double,
                dominantSpecies: GasSpecies, centroid: SIMD2<Float>, decor: BalloonDecor = .none,
                retreatDisabled: Bool = false) {
        self.retreatDisabled = retreatDisabled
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
        self.decor = decor
    }
}

/// 连接快照。
public struct ConnectionSnapshot: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case rubberBandBalloon
        case rubberBandWindow
    }
    public var kind: Kind
    public var balloonA: BalloonID
    public var balloonB: BalloonID?
    public var windowID: Int?
    public var endpointA: SIMD2<Float>
    public var endpointB: SIMD2<Float>
    /// 珠子链的中间点（决策150），不含两端；空表示按直线画。
    public var points: [SIMD2<Float>] = []
    /// 当前是否施力（窗口不在追踪列表时保留连接但不施力，Q10）。
    public var isActive: Bool

    /// 逐字段构造（IF-2）：单元测试要能造可控的连接快照。
    public init(kind: Kind, balloonA: BalloonID, balloonB: BalloonID?, windowID: Int?,
                endpointA: SIMD2<Float>, endpointB: SIMD2<Float>, isActive: Bool,
                points: [SIMD2<Float>] = []) {
        self.points = points
        self.kind = kind
        self.balloonA = balloonA
        self.balloonB = balloonB
        self.windowID = windowID
        self.endpointA = endpointA
        self.endpointB = endpointB
        self.isActive = isActive
    }
}

/// 「永远在一起」共享气嘴粒子快照。
public struct SharedNozzleNodeSnapshot: Equatable, Sendable {
    public var members: [BalloonID]
    public var position: SIMD2<Float>
}

/// 世界快照：物理线程每tick产出一份，渲染与UI只读。
public struct WorldSnapshot: Equatable, Sendable {
    public var tick: Int
    public var simTime: Double
    public var balloons: [BalloonSnapshot]
    public var connections: [ConnectionSnapshot]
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
