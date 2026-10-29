import Foundation
import BalloonCore

/// Isolated authoring physics session, not production World registration or certification.
/// Keeps custom:<UUID> identity; never substitutes a built-in family.
final class CustomShapeRuntimeSession {
    enum LoadError: Error { case identityMismatch, provenanceMismatch }
    let shapeID: String
    let sourceSHA256: String
    let assetSHA256: String?
    let body: SoftBalloon
    let gas: GasNetwork

    init(asset: BalloonMeshAsset, expectedShapeID: String, expectedSourceSHA256: String, assetSHA256: String? = nil) throws {
        guard asset.shape == expectedShapeID, expectedShapeID.hasPrefix("custom:") else {
            throw LoadError.identityMismatch
        }
        guard asset.sourceSHA256 == expectedSourceSHA256 else { throw LoadError.provenanceMismatch }
        self.assetSHA256 = assetSHA256
        shapeID = expectedShapeID
        sourceSHA256 = expectedSourceSHA256
        (body, gas) = try MeshInstantiation.makeBalloon(asset: asset)
    }

    /// Existing single-body primitives, caller-supplied environment/options.
    /// No World contacts, renderer, persistence, FPS or admission claim.
    func step(dt: Double, environment: GasEnvironment, settings: PhysicsSettings, options: SolverOptions) throws {
        gas.update(dt: dt, env: environment, settings: settings,
                              tensionScale: options.tensionScale, nozzleOpen: !body.isTied)
        try body.substep(dt: dt, env: environment, options: options)
    }
}
