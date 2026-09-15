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

    public init(base: Vector2, direction: Vector2) {
        self.base = base
        self.direction = direction
    }
}

/// 人工覆盖（Q16）：显式喉道（两侧顶点区间）、扇区数、按区域的预拉伸比。
public struct PartitionOverrides: Equatable, Sendable {
    /// 显式喉道：两侧在重采样后外环上的顶点区间（含角点），为nil时自动检测。
    public var throatSides: [[ClosedRange<Int>]]?
    /// 环形腔扇区数（有孔时），默认按顶点数取4或6。
    public var sectorCount: Int?
    /// 按区域名指定预拉伸比（设计5.9第4步），未指定的用默认值。
    public var lambdaStdByRegion: [String: Double]

    public init(throatSides: [[ClosedRange<Int>]]? = nil, sectorCount: Int? = nil, lambdaStdByRegion: [String: Double] = [:]) {
        self.throatSides = throatSides
        self.sectorCount = sectorCount
        self.lambdaStdByRegion = lambdaStdByRegion
    }

    public static let none = PartitionOverrides()
}

/// 环信息：在顶点数组中的起止。
public struct LoopInfo: Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case outer
        case hole
    }
    public var kind: Kind
    public var start: Int
    public var count: Int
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
}

public struct NozzleIndices: Equatable, Codable, Sendable {
    public var regionName: String
    public var vertices: [Int]
    public var lips: [Int]
    public var knot: [Int]
    public var axis: Vector2
}

/// 三帧关键形态与逐区域面积表。
public struct Keyframes: Equatable, Codable, Sendable {
    public var deflated: [Vector2]
    public var standard: [Vector2]
    public var max: [Vector2]
}

/// 面积表：s_key∈[-1,1]的65点单调采样。
public struct AreaTable: Equatable, Codable, Sendable {
    public static let sampleCount = 65
    public var regionName: String
    public var values: [Double]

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
}

/// `*.balloonmesh`资产（技术架构第6节v1.1：腔用顶点序列而不是区间，环列表含孔，面积表为65值数组）。
public struct BalloonMeshAsset: Equatable, Codable, Sendable {
    public var schema: String = "balloonmesh/1.1"
    public var shape: String
    public var sourceSVG: String?
    public var sourceSHA256: String?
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
    public var units: String = "meters, standard keyframe scaled so the 12in round balloon has diameter 0.3048"

    public init(shape: String, sourceSVG: String?, sourceSHA256: String?, plan: RegionPlan, keyframes: Keyframes,
                unstretchedEdgeLength: [Double], lambdaMax: Double, areaTables: [AreaTable], interior: InteriorMesh) {
        self.shape = shape
        self.sourceSVG = sourceSVG
        self.sourceSHA256 = sourceSHA256
        self.vertexCount = plan.positions.count
        self.loops = plan.loops
        self.keyframes = keyframes
        self.unstretchedEdgeLength = unstretchedEdgeLength
        self.lambdaMax = lambdaMax
        self.chambers = plan.chambers
        self.throats = plan.throats
        self.nozzle = plan.nozzle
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

public enum MeshKitError: Error, Equatable {
    case degenerateOutline(String)
    case partitionFailed(String)
    case areaTableNotMonotonic(region: String, index: Int)
    case triangulationFailed(String)
}
