/// Placement and birth preferences for a new balloon. There is no saved gas state.
/// PhysicsWorld initializes its inventory from the current nextGas and prewarms it.
public struct PositionedBalloonBirth: Codable, Equatable, Sendable {
    public var position: Vector2
    public var layer: BalloonLayer
    public var neckSoftnessDefault: Double
    public var sizeScale: Double
    /// Initial inventory relative to calibrated standard moles; zero is real empty inventory.
    public var initialFill: Double
    public init(position: Vector2, layer: BalloonLayer, neckSoftnessDefault: Double, sizeScale: Double, initialFill: Double = 1) {
        self.position = position; self.layer = layer
        self.neckSoftnessDefault = neckSoftnessDefault; self.sizeScale = sizeScale; self.initialFill = initialFill
    }
    private enum CodingKeys: String, CodingKey { case position, layer, neckSoftnessDefault, sizeScale, initialFill }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        position = try c.decode(Vector2.self, forKey: .position)
        layer = try c.decode(BalloonLayer.self, forKey: .layer)
        neckSoftnessDefault = try c.decode(Double.self, forKey: .neckSoftnessDefault)
        sizeScale = try c.decode(Double.self, forKey: .sizeScale)
        initialFill = try c.decodeIfPresent(Double.self, forKey: .initialFill) ?? 1
    }
}
