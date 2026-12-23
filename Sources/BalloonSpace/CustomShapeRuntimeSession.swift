import Foundation
import BalloonCore
import BalloonSolverV3

/// Isolated authoring validation session without registering a production asset in the live desktop world.
final class CustomShapeRuntimeSession {
    enum LoadError: Error { case identityMismatch, provenanceMismatch }
    let shapeID: String
    let sourceSHA256: String
    let assetSHA256: String?
    let vertexCount: Int
    private let world: SolverV3RuntimeWorld

    init(asset: BalloonMeshAsset, expectedShapeID: String, expectedSourceSHA256: String, assetSHA256: String? = nil) throws {
        guard asset.shape == expectedShapeID, expectedShapeID.hasPrefix("custom:") else {
            throw LoadError.identityMismatch
        }
        guard asset.sourceSHA256 == expectedSourceSHA256 else { throw LoadError.provenanceMismatch }
        self.assetSHA256 = assetSHA256
        self.shapeID = expectedShapeID
        self.sourceSHA256 = expectedSourceSHA256
        self.vertexCount = asset.vertexCount
        self.world = SolverV3RuntimeWorld(settings: PhysicsSettings())
        _ = self.world.step(dt: 0, obstacles: .empty, commands: [.registerMesh(asset)])
    }

    init(v2Asset: BalloonMeshAssetV2, expectedShapeID: String, expectedSourceSHA256: String? = nil, assetSHA256: String? = nil) throws {
        guard v2Asset.shape == expectedShapeID, expectedShapeID.hasPrefix("custom:") else {
            throw LoadError.identityMismatch
        }
        self.assetSHA256 = assetSHA256
        self.shapeID = expectedShapeID
        self.sourceSHA256 = expectedSourceSHA256 ?? ""
        self.vertexCount = v2Asset.vertexCount
        self.world = SolverV3RuntimeWorld(settings: PhysicsSettings())
        self.world.registerAssetV2(v2Asset)
    }
}
