#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
import Foundation
import Metal
import BalloonCore

/// Per-snapshot final geometry. No shape-cache topology, mutable mesh install seam or owner mutation.
struct SelectedHoleFinalRenderGeometry {
    enum Failure: Error { case publication, atlas, lineage, allocation }
    let vertices:[BalloonMeshBuffers.Vertex]
    let indices:[UInt32]
    let visualLoops:[[Int]]
    let physicalBoundary:[SIMD2<Float>]
    let indexBuffer:MTLBuffer
    let inputTransportDigest:String
    let visualDigest:String
    let worldCertificate:SelectedHoleFinalVisualCertificate.Receipt
    let uvCertificate:SelectedHoleFinalVisualCertificate.Receipt
    init(snapshot:BalloonSnapshot,atlas:SelectedHoleRegisteredAtlas,device:MTLDevice) throws {
        guard let payload=snapshot.selectedHoleRenderPayload,
              let expected=snapshot.selectedHoleRenderExpectedBinding,
              payload.binding==expected,expected.sourceIdentity==SelectedHoleRenderBuildIdentity.sourceIdentity,
              let physicalReference=snapshot.selectedHoleRenderExpectedPhysicalReference,
              snapshot.nonpersistablePhysicalReferenceIdentity == physicalReference else {throw Failure.publication}
        guard expected.atlasIdentity==atlas.atlasIdentity,expected.referenceIdentity==atlas.referenceIdentity,
              snapshot.shape.rawValue==atlas.asset.shape else {throw Failure.atlas}
        guard let geometric=payload.geometricLineage,geometric.geometryDigest==expected.geometryDigest else {throw Failure.lineage}
        let raw=try payload.meshBuffers(expected:expected,balloonID:snapshot.id,shape:snapshot.shape.rawValue,
            physicalBoundary:snapshot.vertices,loopSizes:snapshot.loopSizes,layer:snapshot.layer)
        let lineage=try JSONDecoder().decode(SelectedHoleFinalVisualAdapter.Lineage.self,from:geometric.encodedActions)
        let final=try SelectedHoleFinalVisualAdapter().make(vertices:raw.vertices,indices:raw.indices,
            asset:atlas.asset,lineage:lineage,contacts:Set(snapshot.contactNormals.map(\.vertex)))
        let bytes=try SelectedHoleRenderPayload.checkedBytes(count:final.indices.count,stride:MemoryLayout<UInt32>.stride)
        guard let buffer=device.makeBuffer(bytes:final.indices,length:bytes,options:.storageModeShared) else {throw Failure.allocation}
        vertices=final.vertices;indices=final.indices;visualLoops=final.loops;physicalBoundary=snapshot.vertices
        indexBuffer=buffer;inputTransportDigest=payload.finalVisualTransportDigest;visualDigest=final.digest
        worldCertificate=final.worldCertificate;uvCertificate=final.uvCertificate
    }
    /// Experimental selection uses the exact certified fill loops, including inserted IDs.
    var outlineVertices:[SIMD2<Float>] {visualLoops.flatMap{$0.map{vertices[$0].position}}}
    var outlineLoopSizes:[Int] {visualLoops.map(\.count)}
}
#endif
