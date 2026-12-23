import Foundation
import BalloonCore

/// View over a saved partition for inspection/UI previews.
public extension MeshInstantiation {
    static func plan(from asset: BalloonMeshAsset) -> RegionPlan {
        RegionPlan(positions: asset.keyframes.standard, loops: asset.loops, chambers: asset.chambers, throats: asset.throats,
                   nozzle: asset.nozzle, skeletonFeet: [], localWidths: [], warnings: [])
    }
}
