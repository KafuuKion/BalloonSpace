import Foundation
import BalloonCore

extension CustomShapeRuntimeSession {
    /// CandidateStore already verifies the four-role bundle. Bind this exact snapshot's
    /// mesh bytes again before constructing a session; this is not catalog admission.
    convenience init(snapshot: CustomShapeCandidateStore.Snapshot) throws {
        let manifest = snapshot.bundle.manifest
        guard let file = snapshot.bundle.files.first(where: { $0.role == .mesh }),
              CustomShapeDigest.sha256(file.bytes) == manifest.assetSHA256,
              CustomShapeDigest.sha256(snapshot.sourceSVG) == manifest.sourceSHA256 else {
            throw LoadError.provenanceMismatch
        }
        if let native = CustomShapeAuthoringProvider.assetV2(from: snapshot) {
            try self.init(v2Asset: native, expectedShapeID: manifest.id.rawValue,
                          expectedSourceSHA256: manifest.sourceSHA256, assetSHA256: manifest.assetSHA256)
            return
        }
        guard manifest.recipe.generation.pipelineRevision != CustomShapeAuthoringProvider.pipelineRevision else {
            throw LoadError.provenanceMismatch
        }
        let asset = try BalloonMeshAsset.load(file.bytes)
        try self.init(asset: asset, expectedShapeID: manifest.id.rawValue,
                      expectedSourceSHA256: manifest.sourceSHA256, assetSHA256: manifest.assetSHA256)
    }
}
