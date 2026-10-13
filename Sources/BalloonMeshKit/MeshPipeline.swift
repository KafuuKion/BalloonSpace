import Foundation
import BalloonCore

/// 资产管线核心的一站式入口：划分 → 三帧形态 → 面积表 → 内部网格 → `BalloonMeshAsset`。SVG解析与写文件属外围。
public enum MeshPipeline {
    public struct Result {
        public var asset: BalloonMeshAsset
        public var plan: RegionPlan
    }

    public static func build(shape: String, input: OutlineInput, overrides: PartitionOverrides = .none,
                             partition: Partitioner.Options = Partitioner.Options(),
                             keyframes kfOptions: KeyframeGenerator.Options = KeyframeGenerator.Options(),
                             triangulation: Triangulator.Options = Triangulator.Options(),
                             law: LatexLaw = .calibrated, sourceSVG: String? = nil, sourceSHA256: String? = nil) throws -> Result {
        let plan = try Partitioner.partition(input, overrides: overrides, options: partition)
        let kf = try KeyframeGenerator.generate(plan: plan, law: law, options: kfOptions)
        let tables = try AreaTableBuilder.build(plan: plan, keyframes: kf)
        let interior = try Triangulator.build(positions: plan.positions, loops: plan.loops, options: triangulation)
        let (balloon, _) = try KeyframeGenerator.makeBalloon(plan: plan, law: law)
        let asset = BalloonMeshAsset(shape: shape, sourceSVG: sourceSVG, sourceSHA256: sourceSHA256, plan: plan, keyframes: kf,
                                     unstretchedEdgeLength: balloon.restEdgeLengths, lambdaMax: law.lambdaMax,
                                     areaTables: tables, interior: interior)
        return Result(asset: asset, plan: plan)
    }
}

/// 资产的划分视图（外围审阅与预览用）。
public extension MeshInstantiation {
    static func plan(from asset: BalloonMeshAsset) -> RegionPlan {
        RegionPlan(positions: asset.keyframes.standard, loops: asset.loops, chambers: asset.chambers, throats: asset.throats,
                   nozzle: asset.nozzle, skeletonFeet: [], localWidths: [], warnings: [])
    }
}
