#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
import Foundation
import BalloonCore

/// A renderer registration bound to authenticated Core preparation, not a caller-supplied hash.
struct SelectedHoleRegisteredAtlas {
    enum Failure: Error { case mismatch }
    let asset: BalloonMeshAsset
    let atlasIdentity: String
    let referenceIdentity: String
    init(prepared: PreparedApprovedHoleGeometry) throws {
        guard let envelope=try JSONSerialization.jsonObject(with:prepared.content.rawResource) as? [String:Any],
              let payload=envelope["geometry_payload"] as? [String:Any] else {throw Failure.mismatch}
        let asset=try BalloonMeshAsset.load(JSONSerialization.data(withJSONObject:payload,options:[.sortedKeys]))
        try self.init(asset:asset,prepared:prepared)
    }
    init(asset: BalloonMeshAsset, prepared: PreparedApprovedHoleGeometry) throws {
        let c=prepared.content
        func points(_ a:[Vector2],_ b:[Vector2])->Bool {
            a.count==b.count && zip(a,b).allSatisfy { p in p.0.x.bitPattern==p.1.x.bitPattern && p.0.y.bitPattern==p.1.y.bitPattern }
        }
        guard asset.shape==c.family.rawValue,asset.vertexCount==c.frames.standard.count,
              points(asset.keyframes.deflated,c.frames.deflated),points(asset.keyframes.standard,c.frames.standard),points(asset.keyframes.max,c.frames.max),
              asset.loops.count==c.loops.count,
              zip(asset.loops,c.loops).allSatisfy({p in p.0.kind.rawValue==p.1.kind && p.0.start==p.1.start && p.0.count==p.1.count}),
              asset.nozzle.vertices==c.nozzle.vertices,asset.nozzle.knot==c.nozzle.knot,asset.nozzle.lips==c.nozzle.lips,
              asset.interior.triangles==c.mapping.triangles,points(asset.interior.uv,c.mapping.uv),
              asset.interior.boundaryDistance.map(\.bitPattern)==c.mapping.boundaryDistance.map(\.bitPattern),
              asset.interior.meanValueWeights.count==c.mapping.meanValueWeights.count,
              zip(asset.interior.meanValueWeights,c.mapping.meanValueWeights).allSatisfy({p in p.0.indices==p.1.indices && p.0.weights.map(\.bitPattern)==p.1.weights.map(\.bitPattern)})
        else {throw Failure.mismatch}
        self.asset=asset;atlasIdentity=prepared.preparationReceipt.resourceSHA256;referenceIdentity=prepared.referenceIdentity
    }
}
#endif
