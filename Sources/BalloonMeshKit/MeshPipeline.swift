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
        let kf = KeyframeGenerator.generate(plan: plan, law: law, options: kfOptions)
        let tables = try AreaTableBuilder.build(plan: plan, keyframes: kf)
        let interior = try Triangulator.build(positions: plan.positions, loops: plan.loops, options: triangulation)
        let (balloon, _) = KeyframeGenerator.makeBalloon(plan: plan, law: law)
        let asset = BalloonMeshAsset(shape: shape, sourceSVG: sourceSVG, sourceSHA256: sourceSHA256, plan: plan, keyframes: kf,
                                     unstretchedEdgeLength: balloon.restEdgeLengths, lambdaMax: law.lambdaMax,
                                     areaTables: tables, interior: interior)
        return Result(asset: asset, plan: plan)
    }
}

/// 把资产实例化为P1软体（`BalloonBody`加载，指引P2验收）。
public enum MeshInstantiation {
    public static func plan(from asset: BalloonMeshAsset) -> RegionPlan {
        RegionPlan(positions: asset.keyframes.standard, loops: asset.loops, chambers: asset.chambers, throats: asset.throats,
                   nozzle: asset.nozzle, skeletonFeet: [], localWidths: [], warnings: [])
    }

    /// 由资产建立软体与气体网络，并装上三帧关键形态与面积表供形状匹配按s_key混合（设计5.5）。
    public static func makeBalloon(asset: BalloonMeshAsset, law: LatexLaw = .calibrated) -> (SoftBalloon, GasNetwork) {
        let p = plan(from: asset)
        let (balloon, gas) = KeyframeGenerator.makeBalloon(plan: p, law: law)
        var tables: [[Double]] = []
        for r in balloon.regions {
            tables.append(asset.areaTables.first { $0.regionName == r.name }?.values ?? [])
        }
        balloon.keyframeSet = KeyframeSet(deflated: asset.keyframes.deflated, standard: asset.keyframes.standard,
                                          max: asset.keyframes.max, areaTables: tables)
        return (balloon, gas)
    }
}
