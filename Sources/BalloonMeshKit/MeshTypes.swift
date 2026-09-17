import Foundation
import BalloonCore

/// 资产管线的几何输入：外环（逆时针，米）、孔环（顺时针，米）、气嘴提示。SVG解析与单位换算属`balloonc`外围。
public struct OutlineInput: Equatable, Sendable {
    public var outer: [Vector2]
    public var holes: [[Vector2]]
    public var nozzle: NozzleHint

    public init(outer: [Vector2], holes: [[Vector2]] = [], nozzle: NozzleHint) {
        self.outer = outer
        self.holes = holes
        self.nozzle = nozzle
    }
}

/// 气嘴提示：结口装饰在轮廓上的基点与朝外方向（Q15：基点最近6个顶点为气嘴区）。
public struct NozzleHint: Equatable, Sendable {
    public var base: Vector2
    public var direction: Vector2
    /// 结口宽度（米，可选）：给出时重采样在基点两侧加密，使6个气嘴顶点覆盖约2倍结口宽的轮廓，而不是均匀间距下的一大片。
    public var width: Double?

    public init(base: Vector2, direction: Vector2, width: Double? = nil) {
        self.base = base
        self.direction = direction
        self.width = width
    }
}

/// 人工覆盖（Q16）：显式喉道（两侧顶点区间）、扇区数、按区域的预拉伸比。
public struct PartitionOverrides: Equatable, Sendable {
    /// 显式喉道：两侧在重采样后外环上的顶点区间（含角点），为nil时自动检测。
    public var throatSides: [[ClosedRange<Int>]]?
    /// 环形腔扇区数（有孔时），默认按顶点数取4或6。
    public var sectorCount: Int?
    /// 强制（或强制不）走扇区划分（决策171）。nil表示按「环形度」自动判定。
    public var forceSectorPartition: Bool?
    /// 按区域名指定预拉伸比（设计5.9第4步），未指定的用默认值。
    public var lambdaStdByRegion: [String: Double]

    public init(throatSides: [[ClosedRange<Int>]]? = nil, sectorCount: Int? = nil,
                forceSectorPartition: Bool? = nil, lambdaStdByRegion: [String: Double] = [:]) {
        self.throatSides = throatSides
        self.sectorCount = sectorCount
        self.forceSectorPartition = forceSectorPartition
        self.lambdaStdByRegion = lambdaStdByRegion
    }

    public static let none = PartitionOverrides()
}

public enum MeshKitError: Error, Equatable {
    case degenerateOutline(String)
    case partitionFailed(String)
    case areaTableNotMonotonic(region: String, index: Int)
    case triangulationFailed(String)
}

public extension BalloonMeshAsset {
    init(shape: String, sourceSVG: String?, sourceSHA256: String?, plan: RegionPlan, keyframes: Keyframes,
         unstretchedEdgeLength: [Double], lambdaMax: Double, areaTables: [AreaTable], interior: InteriorMesh) {
        self.init(shape: shape, sourceSVG: sourceSVG, sourceSHA256: sourceSHA256, vertexCount: plan.positions.count, loops: plan.loops,
                  keyframes: keyframes, unstretchedEdgeLength: unstretchedEdgeLength, lambdaMax: lambdaMax,
                  chambers: plan.chambers, throats: plan.throats, nozzle: plan.nozzle, areaTables: areaTables, interior: interior)
    }
}
