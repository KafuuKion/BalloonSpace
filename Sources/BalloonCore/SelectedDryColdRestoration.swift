import Foundation
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
/// Exact placement remains the Core default. App cold startup opts into the
/// same geometry-aware placement policy as ordinary startup/restoration.
public enum SelectedDryColdPlacementPolicy: Sendable {
    case exact
    case startup
}
/// Metadata accompanying an already strictly decoded selected inventory. This is
/// a cold reconstruction request, not a saved owner or a live mutation command.
public struct SelectedDryColdRestoreBody {
    public let payload: SelectedDryColdPayload
    public let shape: BalloonShape
    public let color: BalloonColor
    public let decor: BalloonDecor
    public let position: Vector2
    public let layer: BalloonLayer
    public let layerIsExplicit: Bool
    public let retreatDisabled: Bool
    public init(payload: SelectedDryColdPayload, shape: BalloonShape, color: BalloonColor,
                decor: BalloonDecor, position: Vector2, layer: BalloonLayer,
                layerIsExplicit: Bool, retreatDisabled: Bool) {
        self.payload = payload; self.shape = shape; self.color = color; self.decor = decor
        self.position = position; self.layer = layer; self.layerIsExplicit = layerIsExplicit
        self.retreatDisabled = retreatDisabled
    }
}
/// Returned only after all bodies and promised connections have an accepted
/// zero-time World publication. No existing World is passed to the constructor.
public struct SelectedDryColdRestoration {
    public let world: PhysicsWorld
    public let birthBatch: Ordinary1xBirthBatch
    public let birthSnapshot: WorldSnapshot
    public let snapshot: WorldSnapshot
    public let orderedIDs: [BalloonID]
    public let connectionCommands: [WorldCommand]
}
#endif
