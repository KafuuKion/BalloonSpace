import Foundation

// `*.balloonmesh`资产的数据类型（技术架构第6节v1.1）与加载为软体的入口。放在`BalloonCore`是为了让世界能直接消费资产
// （`WorldCommand.registerMesh`）；生成算法在`BalloonMeshKit`。

/// 环信息：在顶点数组中的起止。
public struct LoopInfo: Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case outer
        case hole
    }
    public var kind: Kind
    public var start: Int
    public var count: Int

    public init(kind: Kind, start: Int, count: Int) {
        self.kind = kind
        self.start = start
        self.count = count
    }
}

/// 划分出的腔。
public struct PlannedChamber: Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// 团块腔：等效球体积映射。
        case blob
        /// 环形腔扇区（donut）：腔间直接相邻。
        case ringSector
    }
    public var name: String
    public var kind: Kind
    /// 多边形顶点序列（逆时针，含与喉道共享的角点；孔环部分按孔环方向）。
    public var vertexIDs: [Int]
    public var lambdaStd: Double
    /// 相邻喉道名（形状匹配簇 = 腔 + 相邻喉道区，气嘴除外）。
    public var adjacentThroats: [String]
    /// 直接相邻的腔名（环形扇区）。
    public var adjacentChambers: [String]
    /// 球皮厚度因子覆盖（nil = 1.0）。
    public var thicknessScale: Double?
    /// 为true表示`lambdaStd`是人工覆盖值，运行时不再按压力一致推导（决策55）。
    public var lambdaStdExplicit: Bool?
    /// 极限气量对应的λ占λ_max的比例（决策156）。nil时按腔类型取默认：团块0.985、环形扇区
    /// `MeshInstantiation.ringSectorMaxLambdaFraction`。极限与标准的线性尺寸比恒等于
    /// 这个比例乘`λ_max/λ_std`，所以它就是「极限充气尺寸」那条需求的唯一旋钮。
    /// 是可选字段，老资产缺这个键时合成的解码器按nil处理，**不影响既有资产**。
    public var maxLambdaFraction: Double?

    public init(name: String, kind: Kind, vertexIDs: [Int], lambdaStd: Double, adjacentThroats: [String], adjacentChambers: [String]) {
        self.name = name
        self.kind = kind
        self.vertexIDs = vertexIDs
        self.lambdaStd = lambdaStd
        self.adjacentThroats = adjacentThroats
        self.adjacentChambers = adjacentChambers
    }
}

/// 划分出的喉道区。
public struct PlannedThroat: Equatable, Codable, Sendable {
    public var name: String
    /// 多边形顶点序列（逆时针）：两段膜边加两条弦；气嘴区为6个连续顶点。
    public var vertexIDs: [Int]
    /// 两侧膜边区间（含角点）。
    public var sideRanges: [ClosedRange<Int>]
    /// 相邻腔名（气嘴只有一个）。
    public var neighbors: [String]
    public var lambdaStd: Double
    public var isNozzle: Bool
    /// 球皮厚度因子覆盖（nil：普通喉道1.0，气嘴自动定厚）。
    public var thicknessScale: Double?

    public init(name: String, vertexIDs: [Int], sideRanges: [ClosedRange<Int>], neighbors: [String], lambdaStd: Double, isNozzle: Bool) {
        self.name = name
        self.vertexIDs = vertexIDs
        self.sideRanges = sideRanges
        self.neighbors = neighbors
        self.lambdaStd = lambdaStd
        self.isNozzle = isNozzle
    }
}

/// 区域划分结果（设计5.9第1到4步）。
public struct RegionPlan: Equatable, Codable, Sendable {
    /// 重采样后的标准形态顶点（外环 + 孔环），米。
    public var positions: [Vector2]
    public var loops: [LoopInfo]
    public var chambers: [PlannedChamber]
    public var throats: [PlannedThroat]
    /// 气嘴顶点：唇对与结对（外环顶点编号）。
    public var nozzle: NozzleIndices
    /// 每个外环顶点的骨架脚点（内向弦的中点），未充气形态用。
    public var skeletonFeet: [Vector2]
    /// 每个外环顶点的局部宽度（内向弦长），诊断与审阅用。
    public var localWidths: [Double]
    /// 人工可读的警告（细段膜边不足等）。
    public var warnings: [String]

    public init(positions: [Vector2], loops: [LoopInfo], chambers: [PlannedChamber], throats: [PlannedThroat], nozzle: NozzleIndices,
                skeletonFeet: [Vector2], localWidths: [Double], warnings: [String]) {
        self.positions = positions
        self.loops = loops
        self.chambers = chambers
        self.throats = throats
        self.nozzle = nozzle
        self.skeletonFeet = skeletonFeet
        self.localWidths = localWidths
        self.warnings = warnings
    }
}

public struct NozzleIndices: Equatable, Codable, Sendable {
    public var regionName: String
    public var vertices: [Int]
    public var lips: [Int]
    public var knot: [Int]
    public var axis: Vector2
    /// 结口端逐级增厚倍数[结边, 唇边]（相对气嘴区厚度；nil用`MeshInstantiation.nozzleTipThickeningDefault`）。
    public var tipThickening: [Double]?
    /// 气嘴λ上限相对λ_std的倍数（nil用`MeshInstantiation.nozzleMaxStretchRatio`）。
    public var maxStretchRatio: Double?
    /// 颈根过渡带长度，米（nil用颈根宽×`MeshInstantiation.nozzleTransitionLengthRatio`）。
    public var transitionLength: Double?

    public init(regionName: String, vertices: [Int], lips: [Int], knot: [Int], axis: Vector2) {
        self.regionName = regionName
        self.vertices = vertices
        self.lips = lips
        self.knot = knot
        self.axis = axis
    }
}

/// 三帧关键形态与逐区域面积表。
public struct Keyframes: Equatable, Codable, Sendable {
    public var deflated: [Vector2]
    public var standard: [Vector2]
    public var max: [Vector2]

    public init(deflated: [Vector2], standard: [Vector2], max: [Vector2]) {
        self.deflated = deflated
        self.standard = standard
        self.max = max
    }
}

/// 面积表：s_key∈[-1,1]的65点单调采样。
public struct AreaTable: Equatable, Codable, Sendable {
    public static let sampleCount = 65
    public var regionName: String
    public var values: [Double]

    public init(regionName: String, values: [Double]) {
        self.regionName = regionName
        self.values = values
    }

    /// 由目标面积反查s_key（分段线性），越界时截到[-1,1]。
    public func shapeParameter(forArea a: Double) -> Double {
        let n = values.count
        if n < 2 { return 0 }
        if a <= values[0] { return -1 }
        if a >= values[n - 1] { return 1 }
        var lo = 0, hi = n - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if values[mid] <= a { lo = mid } else { hi = mid }
        }
        let f = (a - values[lo]) / max(values[hi] - values[lo], 1e-18)
        let sLo = -1.0 + 2.0 * Double(lo) / Double(n - 1)
        let sHi = -1.0 + 2.0 * Double(hi) / Double(n - 1)
        return sLo + (sHi - sLo) * f
    }
}

/// 内部网格：三角形、内部顶点及其均值坐标权重。
public struct InteriorMesh: Equatable, Codable, Sendable {
    public struct Weights: Equatable, Codable, Sendable {
        public var indices: [Int]
        public var weights: [Double]

        public init(indices: [Int], weights: [Double]) {
            self.indices = indices
            self.weights = weights
        }
    }
    /// 三角索引（边界顶点编号 < vertexCount，内部顶点编号 ≥ vertexCount 按`interiorPoints`顺序）。
    public var triangles: [[Int]]
    /// 内部顶点在标准形态下的位置。
    public var interiorPoints: [Vector2]
    /// 内部顶点对边界顶点的均值坐标权重。
    public var meanValueWeights: [Weights]
    /// 每个顶点（边界 + 内部）到边界的归一化距离（边界为0，最远内部点为1）。
    public var boundaryDistance: [Double]
    /// UV（标准形态包围盒归一化）。
    public var uv: [Vector2]

    public init(triangles: [[Int]], interiorPoints: [Vector2], meanValueWeights: [Weights], boundaryDistance: [Double], uv: [Vector2]) {
        self.triangles = triangles
        self.interiorPoints = interiorPoints
        self.meanValueWeights = meanValueWeights
        self.boundaryDistance = boundaryDistance
        self.uv = uv
    }
}

/// `*.balloonmesh`资产（技术架构第6节v1.1：腔用顶点序列而不是区间，环列表含孔，面积表为65值数组）。
public struct BalloonMeshAsset: Equatable, Codable, Sendable {
    public var schema: String = "balloonmesh/1.1"
    public var shape: String
    public var sourceSVG: String?
    public var sourceSHA256: String?
    /// Opt-in ordinary NC7 geometry recipe. Absent in every legacy asset.
    public var nc7OrdinaryGeometryIdentity: String?
    public var vertexCount: Int
    public var loops: [LoopInfo]
    public var keyframes: Keyframes
    public var unstretchedEdgeLength: [Double]
    public var lambdaMax: Double
    public var chambers: [PlannedChamber]
    public var throats: [PlannedThroat]
    public var nozzle: NozzleIndices
    public var areaTables: [AreaTable]
    public var interior: InteriorMesh
    /// Optional explicit area-weighted UV centroid (set by Schema v2 assets so pattern anchors do not drift).
    public var explicitUVCentroid: Vector2? = nil
    public var units: String = "meters, standard keyframe scaled so the 12in round balloon has diameter 0.3048"

    public init(shape: String, sourceSVG: String?, sourceSHA256: String?, vertexCount: Int, loops: [LoopInfo], keyframes: Keyframes,
                unstretchedEdgeLength: [Double], lambdaMax: Double, chambers: [PlannedChamber], throats: [PlannedThroat],
                nozzle: NozzleIndices, areaTables: [AreaTable], interior: InteriorMesh) {
        self.shape = shape
        self.sourceSVG = sourceSVG
        self.sourceSHA256 = sourceSHA256
        self.vertexCount = vertexCount
        self.loops = loops
        self.keyframes = keyframes
        self.unstretchedEdgeLength = unstretchedEdgeLength
        self.lambdaMax = lambdaMax
        self.chambers = chambers
        self.throats = throats
        self.nozzle = nozzle
        self.areaTables = areaTables
        self.interior = interior
    }

    public func jsonData() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return try enc.encode(self)
    }

    public static func load(_ data: Data) throws -> BalloonMeshAsset {
        try JSONDecoder().decode(BalloonMeshAsset.self, from: data)
    }
}


/// 把资产实例化为P1软体（`BalloonBody`加载，指引P2验收）。
public enum MeshInstantiation {
    /// 由腔、喉道与气嘴定义建立`Region`列表（标准面积按给定顶点位置计算，A_defl = A_std/λ_std²），并按设计5.5配置簇
    /// （腔 + 相邻喉道区，气嘴除外，指引4.1决策38）。
    public static func makeRegions(chambers: [PlannedChamber], throats: [PlannedThroat], nozzle: NozzleIndices,
                                   positions: [Vector2]) -> (regions: [Region], nozzle: NozzleDescriptor?) {
        makeRegions(chambers:chambers,throats:throats,nozzle:nozzle,positions:positions,bodyDomains:[:])
    }
    private static func makeRegions(chambers:[PlannedChamber], throats:[PlannedThroat], nozzle:NozzleIndices,
        positions:[Vector2],bodyDomains:[String:RegionBoundaryDomain],referenceLambdaStd:Double? = nil) -> (regions:[Region],nozzle:NozzleDescriptor?) {
        var regions: [Region] = []
        for ch in chambers {
            let lambdaStd=referenceLambdaStd ?? ch.lambdaStd
            let a = PolygonMath.signedArea(of: positions, indices: ch.vertexIDs)
            let region = Region(name: ch.name, kind: .chamber, vertexIDs: ch.vertexIDs,
                deflatedArea:a/(lambdaStd*lambdaStd),standardArea:a,lambdaStd:lambdaStd,
                boundaryDomain:bodyDomains[ch.name])
            if ch.kind == .ringSector { region.volumeModel = .tube }
            // 极限气量的λ比例（决策156）：资产给了就用资产的，否则按腔类型取默认。
            // `generateMax`与运行期走的是同一条`makeRegions`，所以两边天然一致。
            if let f = ch.maxLambdaFraction {
                region.maxLambdaFraction = f
            } else if ch.kind == .ringSector {
                region.maxLambdaFraction = MeshInstantiation.ringSectorMaxLambdaFraction
            }
            if let t = ch.thicknessScale { region.thicknessScale = t }
            // 只对团块腔按压力一致推导λ_std（决策60）：环形扇区是同一根管子的任意切片，各自推导出略不同的λ_std后
            // 极限轮廓在扇区边界出现台阶（donut极限预览复现），扇区共用标定值或覆盖值。
            region.derivesLambdaStdFromThickness = referenceLambdaStd == nil && ch.kind == .blob && ch.lambdaStdExplicit != true
            regions.append(region)
        }
        var nozzleDescriptor: NozzleDescriptor? = nil
        for th in throats {
            let a = PolygonMath.signedArea(of: positions, indices: th.vertexIDs)
            let region = Region(name: th.name, kind: .throat, vertexIDs: th.vertexIDs, standardArea: a, lambdaStd: th.lambdaStd)
            region.branchLambda = th.lambdaStd  // 资产喉道按自身标准状态所在的分支求λ（决策75）
            region.derivesThicknessFromChamberPressure = !th.isNozzle  // 决策74
            if th.isNozzle {
                region.thicknessScale = th.thicknessScale ?? MeshInstantiation.nozzleThicknessDefault
                region.derivesLambdaStdFromThickness = true
                region.lambdaCapRatio = nozzle.maxStretchRatio ?? MeshInstantiation.nozzleMaxStretchRatio
                // 结口端逐级增厚：角点→结边取1，结→唇边取tip[0]，唇边取tip[1]（边以起点顶点编号标识，气嘴顶点沿环连续）
                let v = th.vertexIDs
                let tip = nozzle.tipThickening ?? MeshInstantiation.nozzleTipThickeningDefault
                if v.count == 6, tip.count >= 2 {
                    var factors: [Int: Double] = [:]
                    if tip[0] != 1 { factors[v[1]] = tip[0]; factors[v[3]] = tip[0] }
                    if tip[1] != 1 { factors[v[2]] = tip[1] }
                    region.edgeThicknessFactors = factors
                }
            } else if let t = th.thicknessScale {
                region.thicknessScale = t
            }
            regions.append(region)
            if th.isNozzle, let chamber = th.neighbors.first, let ci = regions.firstIndex(where: { $0.name == chamber }) {
                var descriptor = NozzleDescriptor(regionIndex: regions.count - 1, chamberIndex: ci,
                                                  knotA: nozzle.knot[0], knotB: nozzle.knot[1],
                                                  lipA: nozzle.lips[0], lipB: nozzle.lips[1])
                let rootWidth = positions[th.vertexIDs[0]].distance(to: positions[th.vertexIDs[th.vertexIDs.count - 1]])
                descriptor.transitionLength = nozzle.transitionLength ?? rootWidth * MeshInstantiation.nozzleTransitionLengthRatio
                // 结口宽度（决策154，口径由需求方2026-09-17改定，见决策163）：
                // 取**两个结顶点自己在参考几何里的间距**，而不是唇宽的某个折算。
                // 需求方口径「打结后的小三角宽度就是气嘴本身的宽度」，而气嘴在结口那个高度上的宽度
                // 正是这两点的间距（合成气嘴把它定在唇宽的0.85倍处）。
                // 这样取还有一个关键好处：约束**恰好是中性的**，不会每子步把结顶点往外撑或往里捏。
                // 实测按唇宽折算时，0.70与1.00两档都会让treble放空的单帧位移从32 mm冲到84到104 mm
                // （越过60 mm的连续性上限），而中性的这一档是32.1 mm。
                // 两条宽度都以**颈根宽**为基准（决策168）：唇端也要被约束之后，
                // 再拿唇宽当基准就成了自指，一收就收到零。颈根这两个顶点不受这两条约束。
                descriptor.rootA = th.vertexIDs[0]
                descriptor.rootB = th.vertexIDs[th.vertexIDs.count - 1]
                let root = positions[descriptor.rootA].distance(to: positions[descriptor.rootB])
                let naturalKnot = positions[nozzle.knot[0]].distance(to: positions[nozzle.knot[1]])
                let naturalTip = positions[nozzle.lips[0]].distance(to: positions[nozzle.lips[1]])
                descriptor.knotWidthRatio = root > 1e-9
                    ? naturalKnot / root * MeshInstantiation.knotWidthRatio : 0
                descriptor.tipWidthRatio = root > 1e-9
                    ? naturalTip / root * MeshInstantiation.knotTipRatio : 0
                // 参考颈根宽（第三十批第2条）：挤压时颈根被撑成喇叭口，结口宽按当前颈根宽算会跟着涨。
                // 记下标准帧这一刻的值，`SoftBalloon.knotWidthBasisClamped` 打开时当上限用。
                descriptor.referenceRootWidth = root
                nozzleDescriptor = descriptor
            }
        }
        // 环形扇区（donut）：每个扇区的形状匹配簇取整环（全部扇区顶点），否则只经径向弦角点耦合的扇区会相互滑动、整环屈曲
        let ringVertices: [Int] = chambers.contains { $0.kind == .ringSector }
            ? chambers.filter { $0.kind == .ringSector }.reduce([Int]()) { ShapeBuilders.mergedCluster($0, $1.vertexIDs) } : []
        for ch in chambers {
            guard let ci = regions.firstIndex(where: { $0.name == ch.name }) else { continue }
            var cluster = ch.kind == .ringSector ? ringVertices : ch.vertexIDs
            for tn in ch.adjacentThroats where tn != nozzle.regionName {
                if let th = throats.first(where: { $0.name == tn }) {
                    cluster = ShapeBuilders.mergedCluster(cluster, th.vertexIDs)
                }
            }
            regions[ci].clusterIDs = cluster
        }
        return (regions, nozzleDescriptor)
    }

    /// 由资产建立软体与气体网络（标准气量，气嘴打结），并装上三帧关键形态与面积表供形状匹配按s_key混合（设计5.5）。
    /// 气嘴默认厚度因子（需求方口径：颈与主体厚度接近，2D近似下取2.5使极限时颈的膨胀比≈主体的1.3倍）：标准λ≈1.02、极限λ≈1.35。覆盖`thicknessByRegion.nozzle`可调。
    public static let nozzleThicknessDefault = 1.0
    /// 结口端逐级增厚默认值[结边, 唇边]：颈根与主体一样鼓起，越靠结口越厚越不鼓，形成梨形过渡。覆盖`nozzleTipThickening`可调。
    public static let nozzleTipThickeningDefault: [Double] = [2.0, 4.0]
    /// 气嘴λ相对λ_std的上限倍数（见`Region.lambdaCap`）。
    public static let nozzleMaxStretchRatio = 2.0
    /// 颈根过渡带长度 = 颈根宽×此倍数（决策61）。覆盖`nozzleTransitionLength`（米）。
    public static let nozzleTransitionLengthRatio = 2.0
    /// 环形扇区（donut、treble）极限气量的λ占λ_max的默认比例。
    /// 0.9是决策47留下的：当年扇区在整λ_max的气量下1.5 s内发散。决策156实测该理由已不成立
    /// （donut在0.985下末速比0.9更小），但treble会顶到`maxEdgeStretch`，所以默认保持0.9，
    /// 逐形状用资产里的`maxLambdaFraction`覆盖。
    public static var ringSectorMaxLambdaFraction: Double = 0.9
    /// 打结后保留的结口宽度，相对**气嘴在结口处自身的宽度**（两个结顶点在参考几何里的间距）的比例。
    /// 需求方2026-09-17口径：「现实中的气球，打结后的小三角宽度就是气嘴本身的宽度」，即1.0；
    /// 同时给了退路「若1难以实现且确认不是算法原理问题，接近1的其他数值（≥0.8）也可接受」。
    /// **取0.90**，理由见决策163：treble放空在**debug档**上于0.95到1.00之间进入混沌
    /// （0.92对32.1 mm、0.95对86.5、0.97对88.2、0.99又回到32.1、1.00对98.9，不单调），
    /// 0.99能过是撞上了混沌边界的好的那一侧，靠不住。0.90是进入混沌区之前留足余量的取值，
    /// 两个构建档位上都稳定在基线的31.9到32.1 mm。视觉上比1.0窄一成，在17 px的小三角上约1.7 px。
    /// 设为0即退回决策154之前「捏成一个点」的原行为。
    public static var knotWidthRatio: Double = 0.90
    /// 打结后**唇端**宽度相对它自己参考几何宽度的比例（决策168）。
    /// 小于1就把唇端收拢，结口宽、唇端窄，中间那一小截就是需求方要的「软性三角形」。
    /// 设为0即不约束唇端，逐位退化成决策163 的行为（那时唇端被气压撑成一个平头方桩）。
    /// **默认0（关闭）**，见决策170：用硬位置约束收唇端会注入角动量。
    /// notes被外力把两腔挤到一起后，角动量21倍增长、松手后还继续涨3秒，
    /// 最后停在-1.68 rad/s自转不停——正是需求方2026-09-17报的「然后开始自动旋转」。
    /// A/B很干净：这一项设0时角动量在松手后衰减到5.6e-07，设0.30时停在-9.9e-04。
    /// 两种速度写法（质量加权平均、纯搬运）都一样，所以注入不在速度写法上，
    /// 而在**形状匹配的目标改写**：那条路径只扣净力、不扣净力矩，改写唇端目标就造出了净力矩。
    /// 三角形改走几何路线（气嘴末端加厚，见决策170），不用运行期约束。
    public static var knotTipRatio: Double = 0

    /// - Parameter sizeScale: 尺寸倍率（Q41，按形状由设置给出）：三帧坐标乘s，面积表乘s²，其余口径不变。
    public static func makeBalloon(asset: BalloonMeshAsset, law: LatexLaw = .calibrated, conductanceScale: Double = 1.0,
                                   initialSpecies: GasSpecies = .air, sizeScale: Double = 1.0,
                                   materialPolicy: OrdinaryBirthMaterialPolicy = .ordinary,
                                   latexMass: Double = PhysicsConstants.latexMass, materialReferenceLambdaStd:Double = BalloonCalibration.lambdaStd, localNeckSoftness: Double = 50, initialFill: Double = 1) throws -> (SoftBalloon, GasNetwork) {
        try makeBalloon(asset: asset, law: law, conductanceScale: conductanceScale,
                        initialSpecies: initialSpecies, sizeScale: sizeScale,
                        materialPolicy: materialPolicy, latexMass: latexMass, materialReferenceLambdaStd:materialReferenceLambdaStd, localNeckSoftness: localNeckSoftness, initialFill: initialFill, constructionObserver: nil)
    }

    // Internal test seam observes the real unpublished construction. Nil in ordinary callers.
    static func makeBalloon(asset: BalloonMeshAsset, law: LatexLaw, conductanceScale: Double,
                            initialSpecies: GasSpecies, sizeScale: Double,
                            materialPolicy: OrdinaryBirthMaterialPolicy,
                            latexMass: Double = PhysicsConstants.latexMass, materialReferenceLambdaStd:Double = BalloonCalibration.lambdaStd, localNeckSoftness: Double = 50, initialFill: Double = 1,
                            constructionObserver: ((String, SoftBalloon, GasNetwork) throws -> Void)?) throws -> (SoftBalloon, GasNetwork) {
        guard latexMass.isFinite, latexMass > 0, initialFill.isFinite, initialFill >= 0 else { throw GasNetwork.ConstructionFailure.invalidInitialInventory }
        if case let .authenticatedLocalNeck(recipe) = materialPolicy {
            try recipe.validateConstruction(.init(registeredAsset: asset, sizeScale: sizeScale, law: law))
        }
        let s = sizeScale.isFinite && sizeScale > 0 ? sizeScale : 1.0
        let standard = s == 1.0 ? asset.keyframes.standard : asset.keyframes.standard.map { $0 * s }
        let deflated = s == 1.0 ? asset.keyframes.deflated : asset.keyframes.deflated.map { $0 * s }
        let maxFrame = s == 1.0 ? asset.keyframes.max : asset.keyframes.max.map { $0 * s }
        let (regions, nozzle) = makeRegions(chambers: asset.chambers, throats: asset.throats, nozzle: asset.nozzle,
                                            positions: standard,bodyDomains:[:],referenceLambdaStd:materialReferenceLambdaStd == BalloonCalibration.lambdaStd ? nil:materialReferenceLambdaStd)
        let loops = asset.loops.map { $0.count }
        let balloon: SoftBalloon
        if case .authenticatedLocalNeck = materialPolicy {
            balloon = SoftBalloon(positions: standard, regions: regions, law: law, latexMass: latexMass, materialReferenceLambdaStd:materialReferenceLambdaStd, nozzle: nozzle,
                                  loops: loops, initialProvenance: .unsealedMaterialBirth)
        } else {
            balloon = SoftBalloon(positions: standard, regions: regions, law: law, latexMass: latexMass, materialReferenceLambdaStd:materialReferenceLambdaStd, nozzle: nozzle, loops: loops)
        }
        try balloon.beginExplicitRebuild(reason: "mesh_asset_compound_creation")
        var tables: [[Double]] = []
        for r in try balloon.legacyRegionReferences() {
            let values = asset.areaTables.first { $0.regionName == r.name }?.values ?? []
            tables.append(s == 1.0 ? values : values.map { $0 * s * s })
        }
        try balloon.setKeyframeSet(KeyframeSet(deflated: deflated, standard: standard, max: maxFrame, areaTables: tables))
        let gas = try GasNetwork(balloon: balloon, law: law, conductanceScale: conductanceScale, initialSpecies: initialSpecies, initialFill: initialFill)
        if case let .authenticatedLocalNeck(recipe) = materialPolicy {
            #if DEBUG
            try constructionObserver?("before_preparation", balloon, gas)
            #endif
            let prepared = try recipe.prepareForInstallation(balloon, sizeScale: s, softness: localNeckSoftness)
            #if DEBUG
            try constructionObserver?("before_installation", balloon, gas)
            #endif
            try balloon.installLocalNeckMaterial(prepared)
            #if DEBUG
            try constructionObserver?("installed_before_seal", balloon, gas)
            #endif
        }
        // Construct/calibrate standard material and standard moles first. An
        // empty reference asset is born in its actual authored D coordinates.
        if initialFill == 0, balloon.runtimeBackend == .reference {
            balloon.setPositions(deflated, resetVelocity: true)
        }
        try balloon.sealColdProvenance(reason: "mesh_asset_compound_creation")
        return (balloon, gas)
    }
    static func makeSelectedDryBalloon(asset: BalloonMeshAsset, recipe: LocalNeckMaterialRecipe,
        law: LatexLaw = .calibrated, conductanceScale: Double = 1,
        initialSpecies: GasSpecies = .air, sizeScale: Double = 1,
        localNeckSoftness: Double = 50, env: GasEnvironment, options: SolverOptions,
        emptyExperimentPolicy: SelectedDryEmptyExperimentPolicy = .current,
        presetInflationExperimentPolicy: SelectedDryPresetInflationExperimentPolicy = .current,
        restoringColdInventory: SelectedDryColdInventoryArchive? = nil,
        initialFill: Double = 1,
        preserveOrdinaryPresetCalibration: Bool = false
    ) throws -> (SoftBalloon, GasNetwork) {
        if let archive=restoringColdInventory {
            try archive.validate()
            try selectedColdRequire(archive.descriptor.sizeScale.bitPattern==sizeScale.bitPattern
                && archive.effectiveSoftness.bitPattern==localNeckSoftness.bitPattern,"cold construction controls")
        }
        try recipe.validateConstruction(.init(registeredAsset:asset,sizeScale:sizeScale,law:law))
        let materialReferenceLambdaStd=recipe.archiveIdentity.effectiveReferenceLambdaStd
        let latexMass = recipe.archiveIdentity.effectiveLatexMass
        let materialPolicy = OrdinaryBirthMaterialPolicy.authenticatedLocalNeck(recipe)
        let s = sizeScale
        let standard = s == 1.0 ? asset.keyframes.standard : asset.keyframes.standard.map { $0 * s }
        let deflated = s == 1.0 ? asset.keyframes.deflated : asset.keyframes.deflated.map { $0 * s }
        let maxFrame = s == 1.0 ? asset.keyframes.max : asset.keyframes.max.map { $0 * s }
        let domain = recipe.archiveIdentity.preservesRegisteredAssetMaterial
            ? try LocalNeckMaterialRecipe.preservedBoundaryDomain(asset) : nil
        let domains = domain.map{[asset.chambers[0].name:$0]} ?? [:]
        let (regions, nozzle) = makeRegions(chambers: asset.chambers, throats: asset.throats, nozzle: asset.nozzle,
                                            positions: standard,bodyDomains:domains,referenceLambdaStd:materialReferenceLambdaStd == BalloonCalibration.lambdaStd ? nil:materialReferenceLambdaStd)
        let loops = asset.loops.map { $0.count }
        let balloon: SoftBalloon
        if case .authenticatedLocalNeck = materialPolicy {
            balloon = SoftBalloon(positions: standard, regions: regions, law: law, latexMass: latexMass, materialReferenceLambdaStd:materialReferenceLambdaStd, nozzle: nozzle,
                                  loops: loops, initialProvenance: .unsealedMaterialBirth)
        } else {
            balloon = SoftBalloon(positions: standard, regions: regions, law: law, latexMass: latexMass, materialReferenceLambdaStd:materialReferenceLambdaStd, nozzle: nozzle, loops: loops)
        }
        try balloon.beginExplicitRebuild(reason: "mesh_asset_compound_creation")
        var tables: [[Double]] = []
        for r in try balloon.legacyRegionReferences() {
            let values = asset.areaTables.first { $0.regionName == r.name }?.values ?? []
            tables.append(s == 1.0 ? values : values.map { $0 * s * s })
        }
        try balloon.setKeyframeSet(KeyframeSet(deflated: deflated, standard: standard, max: maxFrame, areaTables: tables))
        let gas = try GasNetwork.makeAfterReferenceInstallation(balloon:balloon,law:law,
            conductanceScale:conductanceScale,initialSpecies:initialSpecies,initialFill:initialFill,
            preserveOrdinaryPresetCalibration:preserveOrdinaryPresetCalibration,
            prepareAfterInventory: { body, gas in
                if let archive=restoringColdInventory {
                    try gas.installSelectedColdInventory(archive)
                    try body.prepareSelectedColdInventorySeed(env:env,options:options)
                } else {
                    try body.prepareSelectedGasReferenceBirth(env:env,options:options)
                }
            }, installReference: { body in
                let prepared = try recipe.prepareForInstallation(body,sizeScale:s,softness:localNeckSoftness)
                try body.installLocalNeckMaterial(prepared)
                try body.installSelectedDryGasReference()
                try body.installSelectedEmptyExperimentPolicy(emptyExperimentPolicy)
                try body.installSelectedPresetInflationExperimentPolicy(presetInflationExperimentPolicy)
                let legacyRegions=try body.legacyRegionReferences()
                var normal=[Double](repeating:0,count:legacyRegions.count)
                var maximum=normal
                for ci in legacyRegions.indices where !legacyRegions[ci].isThroat {
                    guard let binding=legacyRegions[ci].selectedDryBinding else {
                        throw SelectedDryReferenceFailure.wrongReference
                    }
                    normal[ci] = try BodyReferenceScalarBridge.inventorySeed(reference:binding.evaluator,endpoint:.normal).moles
                    maximum[ci] = try BodyReferenceScalarBridge.inventorySeed(reference:binding.evaluator,endpoint:.maximum).moles
                }
                return GasNetwork.ConstructionStocks(standard:normal,maximum:maximum)
            })
        try balloon.sealColdProvenance(reason:"selected_dry_mesh_birth")
        if let archive=restoringColdInventory {
            var quiet=options;quiet.gravityEnabled=false;quiet.buoyancyEnabled=false
            for _ in 0..<4 { try balloon.substep(dt:PhysicsWorld.substepDuration,env:env,options:quiet) }
            balloon.setUniformVelocity(.zero)
            balloon.isTied=archive.tied
        }
        return (balloon,gas)
    }

}

// MARK: - 材料坐标查询与弧面换算（图案叠加的批次3）

extension BalloonMeshAsset {
    /// 参考三角化里某个顶点在标准形态下的位置。
    /// 编号规则与`interior.triangles`一致：小于`vertexCount`的是边界顶点，取`keyframes.standard`；
    /// 其余的是内部顶点，取`interior.interiorPoints`。
    public func standardPosition(ofVertex index: Int) -> Vector2? {
        if index < 0 { return nil }
        if index < vertexCount {
            return index < keyframes.standard.count ? keyframes.standard[index] : nil
        }
        let k = index - vertexCount
        return k < interior.interiorPoints.count ? interior.interiorPoints[k] : nil
    }

    /// 标准形态的参考包围盒。**只取边界顶点**，与`Triangulator`算`uv`时用的是同一个集合
    /// （`Triangulator.swift`第201行按`positions`求，第253行拿它归一化）。
    /// 内部顶点都在边界以内，算进来不会改变结果，但口径必须写死在一处，
    /// 否则将来谁改了三角化的取点，`uv`与包围盒就会悄悄对不上。
    public var standardBoundingBox: (min: Vector2, max: Vector2)? {
        guard !keyframes.standard.isEmpty else { return nil }
        var lo = keyframes.standard[0], hi = keyframes.standard[0]
        for p in keyframes.standard {
            lo.x = Swift.min(lo.x, p.x); lo.y = Swift.min(lo.y, p.y)
            hi.x = Swift.max(hi.x, p.x); hi.y = Swift.max(hi.y, p.y)
        }
        return (lo, hi)
    }

    /// 参考包围盒的宽高比`W/H`。
    /// `uv`是**包围盒**归一化的，u与v方向的物理尺度不同（除非包围盒恰好是正方形），
    /// 所以任何在`uv`里画的等尺寸图形都要按它修正，不修正的话圆形图案在宽扁形状上会被压成椭圆。
    public var bboxAspect: Double {
        guard let box = standardBoundingBox else { return 1 }
        let h = box.max.y - box.min.y
        guard h > 1e-12 else { return 1 }
        return (box.max.x - box.min.x) / h
    }

    /// 材料坐标系的重心。弧面映射沿「离开它」的方向拉开采样点，所以编辑器与渲染器必须用同一份。
    /// 团块形状的重心落在(0.5, 0.5)附近，但bunny这类有长附肢的会偏开，所以老老实实按`interior.uv`算。
    public var uvCentroid: Vector2 {
        if let explicitUVCentroid { return explicitUVCentroid }
        guard !interior.uv.isEmpty else { return Vector2(x: 0.5, y: 0.5) }
        var s = Vector2.zero
        for p in interior.uv { s = s + p }
        return s * (1.0 / Double(interior.uv.count))
    }

    /// 标准形态下的世界点 → 材料坐标。落在球外返回`nil`（编辑器据此拒绝放置、把手柄吸回球内）。
    ///
    /// 为什么要这个函数：图案的锚点必须存成`uv`量。`uv`是参考三角化包围盒的归一化坐标、
    /// **逐顶点固定不变**，所以存在`uv`里的东西等于「画在橡胶上」，随形变被动拉伸，
    /// 不需要任何额外状态、不需要每帧更新、充放气时也不会跳变。
    /// 而用户在画布上拖的是**世界坐标**，两者之间就差这一次点定位。
    ///
    /// 一并返回`boundaryDistance`：弧面换算要用它算拉开比例，而在这里插值是免费的
    /// （重心权重已经算出来了），让调用方自己再查一遍就会多写一份插值代码、多一处可以对不上的地方。
    ///
    /// 线性扫描：三角形数量在千级，一次拖拽扫一遍完全够用，不值得为它建加速结构。
    public func uv(atStandardPoint point: Vector2) -> (uv: Vector2, boundaryDistance: Double)? {
        guard !interior.triangles.isEmpty else { return nil }
        for t in interior.triangles where t.count >= 3 {
            guard let a = standardPosition(ofVertex: t[0]),
                  let b = standardPosition(ofVertex: t[1]),
                  let c = standardPosition(ofVertex: t[2]) else { continue }
            let v0 = b - a, v1 = c - a, v2 = point - a
            let den = v0.x * v1.y - v1.x * v0.y
            // 退化三角形（三点共线）没有内部，跳过。不跳的话下面要除以零。
            guard abs(den) > 1e-18 else { continue }
            let w1 = (v2.x * v1.y - v1.x * v2.y) / den
            let w2 = (v0.x * v2.y - v2.x * v0.y) / den
            let w0 = 1 - w1 - w2
            // 容差取相对值：顶点位置的量级是米（12寸球直径0.3048），
            // 落在两个三角形公共边上的点在任一侧都该命中，所以允许微小的负重心。
            let eps = -1e-9
            guard w0 >= eps, w1 >= eps, w2 >= eps else { continue }
            guard t[0] < interior.uv.count, t[1] < interior.uv.count, t[2] < interior.uv.count,
                  t[0] < interior.boundaryDistance.count, t[1] < interior.boundaryDistance.count,
                  t[2] < interior.boundaryDistance.count else { continue }
            let uv = interior.uv[t[0]] * w0 + interior.uv[t[1]] * w1 + interior.uv[t[2]] * w2
            let bd = interior.boundaryDistance[t[0]] * w0
                   + interior.boundaryDistance[t[1]] * w1
                   + interior.boundaryDistance[t[2]] * w2
            return (uv, bd)
        }
        return nil
    }
}

/// 平摊的材料坐标与弧面采样坐标之间的换算（决策167 的映射，图案与花纹共用）。
///
/// 为什么必须有一份CPU侧的实现：片元在平摊位置`x`处采样的是`y(x) = c + (x - c)·k(x)`。
/// 想让贴片的中心出现在用户拖到的那个平摊位置`p`，存盘的锚点就得先正向算一遍`c + (p - c)·k(p)`。
/// 这一步是闭式解，不需要迭代求逆。
///
/// **这里的公式必须与着色器里那一段逐字一致**（`BalloonRenderer.shaderSource` 里`stretchShared`那几行）。
/// 两边各写一份是没办法的事（一份是Swift、一份是MSL），所以用单元测试把两边的采样点对齐钉住。
public enum CurvedSurfaceMapping {
    /// MSL的`smoothstep(0, 1, x)`。Swift标准库没有，照抄一份。
    @inlinable
    public static func smoothstep01(_ x: Double) -> Double {
        let t = Swift.min(Swift.max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// 拉开比例`k = θ/sin(θ)`。
    ///
    /// 伪法线的z正好是「视线与表面法线夹角」的余弦：中心处1（正对观察者）、轮廓处0（掠射）。
    /// 于是「曲面弧长 ÷ 投影半径」= θ/sin(θ)，θ = acos(nz)。中心处1、轮廓处π/2≈1.5708。
    ///
    /// `boundaryDistance`来自资产、逐顶点固定不变，所以`k`只是**材料点的函数**，
    /// 与气球当前形状无关——这是整套映射能放在材料坐标系里的前提。
    public static func stretch(boundaryDistance: Double, curvature: Double) -> Double {
        let cn = Swift.min(Swift.max(boundaryDistance, 0), 1)
        let nz = smoothstep01((pow(cn, 0.45)).squareRoot())
        let sinT = Swift.max(1 - nz * nz, 0).squareRoot()
        // θ→0 时是0/0，极限为1，必须显式挡住
        let k = sinT < 1e-3 ? 1 : acos(nz) / sinT
        let strength = Swift.min(Swift.max(curvature, 0), 1)
        return 1 + (k - 1) * strength
    }

    /// 平摊锚点 → 弧面锚点。`centre`用`asset.uvCentroid`。
    public static func anchor(flat: Vector2, centre: Vector2,
                             boundaryDistance: Double, curvature: Double) -> Vector2 {
        let k = stretch(boundaryDistance: boundaryDistance, curvature: curvature)
        return centre + (flat - centre) * k
    }
}

extension BalloonMeshAsset {
    /// One shared cavity for an asset authored as several adjacent chambers of
    /// the same material (the Donut's ring sectors). The chamber union becomes a
    /// single blob chamber whose vertex list walks the outer loop and each hole,
    /// joined at their nearest vertices by bridges that cancel exactly, so the
    /// general single-cavity birth route applies. Area tables of the merged
    /// chambers are summed. Nil when there is nothing to merge or the chambers
    /// differ in material.
    public func singleCavity() -> BalloonMeshAsset? {
        guard chambers.count > 1, let first = chambers.first,
              chambers.allSatisfy({ $0.lambdaStd == first.lambdaStd && $0.thicknessScale == first.thicknessScale
                  && $0.maxLambdaFraction == first.maxLambdaFraction && $0.lambdaStdExplicit == first.lambdaStdExplicit }),
              loops.first?.kind == .outer, loops.dropFirst().allSatisfy({ $0.kind == .hole }) else { return nil }
        let members = Set(chambers.flatMap(\.vertexIDs))
        var cycles = loops.map { loop in (loop.start..<(loop.start + loop.count)).filter { members.contains($0) } }
        guard cycles.allSatisfy({ $0.count >= 3 }), Set(cycles.flatMap { $0 }) == members else { return nil }
        let p = keyframes.standard
        func rotated(_ c: [Int], toward q: Vector2) -> [Int] {
            let k = c.indices.min { (p[c[$0]] - q).lengthSquared < (p[c[$1]] - q).lengthSquared }!
            return Array(c[k...] + c[..<k])
        }
        if cycles.count > 1 {
            cycles[0] = rotated(cycles[0], toward: p[cycles[1][0]])
            for i in 1..<cycles.count { cycles[i] = rotated(cycles[i], toward: p[cycles[0][0]]) }
        }
        // outer, o0, hole1, h1, o0, hole2, h2, o0, ... ; the cyclic wrap closes the last bridge.
        let o0 = cycles[0][0]
        var walk = cycles[0] + (cycles.count > 1 ? [o0] : [])
        for i in 1..<max(cycles.count, 1) where i < cycles.count {
            walk += cycles[i] + [cycles[i][0]]
            if i < cycles.count - 1 { walk.append(o0) }
        }
        let names = Set(chambers.map(\.name))
        var merged = first
        merged.kind = .blob
        merged.vertexIDs = walk
        merged.adjacentChambers = []
        merged.adjacentThroats = Array(Set(chambers.flatMap(\.adjacentThroats))).sorted()
        var copy = self
        copy.chambers = [merged]
        copy.throats = throats.map { t in
            var t = t
            var seen = Set<String>()
            t.neighbors = t.neighbors.map { names.contains($0) ? first.name : $0 }.filter { seen.insert($0).inserted }
            return t
        }
        let tables = areaTables.filter { names.contains($0.regionName) }
        guard tables.count == chambers.count, let n = tables.first?.values.count,
              tables.allSatisfy({ $0.values.count == n }) else { return nil }
        let sum = (0..<n).map { k in tables.reduce(0) { $0 + $1.values[k] } }
        copy.areaTables = areaTables.filter { !names.contains($0.regionName) } + [AreaTable(regionName: first.name, values: sum)]
        return copy
    }
}
