/// Placement and birth preferences for a new balloon. There is no saved gas state.
/// PhysicsWorld initializes its inventory from the current nextGas and prewarms it.
public struct PositionedBalloonBirth: Codable, Equatable, Sendable {
    public var position: Vector2
    public var layer: BalloonLayer
    public var neckSoftnessDefault: Double
    public var sizeScale: Double
    public init(position: Vector2, layer: BalloonLayer, neckSoftnessDefault: Double, sizeScale: Double) {
        self.position = position; self.layer = layer
        self.neckSoftnessDefault = neckSoftnessDefault; self.sizeScale = sizeScale
    }
}
