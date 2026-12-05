import Foundation
import BalloonCore

/// Actual daily App normalization, shared with the no-main fixture library.
/// Geometry inputs are values; this helper reads no screen, settings singleton or archive.
enum NC7BirthCommandNormalizer {
    enum Failure: Error { case missingAsset, invalidBirthPreferences }
    static func newBalloon(shape: BalloonShape, color: BalloonColor, decor: BalloonDecor) -> WorldCommand {
        .addBalloon(shape: shape, color: color, decor: decor, count: 1)
    }
    static func defaultBirths(settings: AppSettings, shapes: [BalloonShape], colors: [BalloonColor],
                              resolveDecor: (BalloonShape) -> BalloonDecor) -> [WorldCommand] {
        let count = min(settings.defaultBalloonCount, settings.maxBalloonCount)
        guard count > 0, !shapes.isEmpty, !colors.isEmpty else { return [] }
        return (0..<count).map { k in
            let shape = settings.randomShapeOnLaunch ? shapes[Int.random(in: 0..<shapes.count)] : shapes[k % shapes.count]
            let color = settings.randomColorOnLaunch ? colors[Int.random(in: 0..<colors.count)] : colors[k % colors.count]
            return newBalloon(shape: shape, color: color, decor: resolveDecor(shape))
        }
    }
    /// Reset always requests three new balloons. Core either admits the entire
    /// replacement or returns rejectedCapacity before retiring any old instance.
    static func resetBirths(ids: [BalloonID], shape: BalloonShape, color: BalloonColor,
                            decor: BalloonDecor) -> [WorldCommand] {
        ids.map { .removeBalloon(id: $0) } + [.addBalloon(shape: shape, color: color, decor: decor, count: 3)]
    }
    static func requestedBirthCount(_ commands: [WorldCommand]) -> Int {
        commands.reduce(0) { total, command in
            switch command {
            case let .addBalloon(_, _, _, count): return total + max(count, 0)
            case .positionedBirth: return total + 1
            default: return total
            }
        }
    }
    static func normalize(_ commands: [WorldCommand], assets: [BalloonMeshAsset], settings: PhysicsSettings,
                           obstacles: ObstacleSnapshot, existing: [BalloonSnapshot],
                           resolveDecor: (BalloonShape) -> BalloonDecor,
                           preservingRawBirths: Set<BalloonShape> = []) throws -> [WorldCommand] {
        var occupied = existing.map { balloon -> BoardRect in
            let xs = balloon.vertices.map { Double($0.x) }, ys = balloon.vertices.map { Double($0.y) }
            return BoardRect(x: xs.min() ?? 0, y: ys.min() ?? 0,
                width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0))
        }
        func placement(asset: BalloonMeshAsset, scale: Double, preferred: Vector2?, layer: BalloonLayer,
                       explicit: Bool, retreatDisabled: Bool) -> (position: Vector2, layer: BalloonLayer) {
            let bounds = StartupPlacement.assetBounds(asset: asset, sizeScale: scale)
            let result = StartupPlacement.choose(bounds: bounds, preferred: preferred, layer: layer,
                layerIsExplicit: explicit, retreatDisabled: retreatDisabled, displays: obstacles.displays,
                windows: obstacles.windows, occupied: occupied, index: occupied.count)
            occupied.append(BoardRect(x: result.position.x + bounds.x, y: result.position.y + bounds.y,
                                      width: bounds.width, height: bounds.height))
            return (result.position, result.layer)
        }
        var projectedSettings = settings
        var result: [WorldCommand] = []
        for command in commands {
            switch command {
            case let .applySettings(value):
                projectedSettings = value; result.append(command)
            case let .addBalloon(shape, color, decor, count):
                if preservingRawBirths.contains(shape) { result.append(command); continue }
                guard let asset = assets.first(where: { $0.shape == shape.rawValue }) else { throw Failure.missingAsset }
                let scale = projectedSettings.sizeScale(for: shape.rawValue)
                let softness = projectedSettings.neckSoftnessDefault(for: shape.rawValue)
                guard Ordinary1xSizeContract.admits(scale: scale, multiplier: 1), softness.isFinite else {
                    throw Failure.invalidBirthPreferences
                }
                for _ in 0..<max(count, 0) {
                    let chosen = placement(asset: asset, scale: scale, preferred: nil, layer: .normal,
                                           explicit: false, retreatDisabled: false)
                    result.append(.positionedBirth(shape: shape, color: color,
                        decor: decor == .none ? resolveDecor(shape) : decor,
                        placement: PositionedBalloonBirth(position: chosen.position, layer: chosen.layer,
                            neckSoftnessDefault: softness, sizeScale: scale)))
                }
            case let .restoreBalloon(shape, color, position, fill, species, tied, autoInflating,
                                    layer, decor, explicit, retreatDisabled, softnessOverride,
                                    softnessDefault, sizeScale, multiplier, ordinaryGasArchive, ordinaryMaterialArchive, ordinaryFluidArchive):
                guard let asset = assets.first(where: { $0.shape == shape.rawValue }) else { result.append(command); continue }
                let scale = sizeScale ?? projectedSettings.sizeScale(for: shape.rawValue)
                guard scale.isFinite, scale > 0 else { result.append(command); continue }
                let chosen = placement(asset: asset, scale: scale, preferred: position, layer: layer,
                                       explicit: explicit, retreatDisabled: retreatDisabled)
                // Inventory remains exactly the caller's value, including nil. Core
                // rejects a genuine restore with missing or incompatible inventory.
                result.append(.restoreBalloon(shape: shape, color: color, position: chosen.position, fill: fill,
                    species: species, tied: tied, autoInflating: autoInflating, layer: chosen.layer, decor: decor,
                    layerIsExplicit: explicit, retreatDisabled: retreatDisabled, neckSoftnessOverride: softnessOverride,
                    neckSoftnessDefault: softnessDefault, sizeScale: sizeScale, sizeMultiplier: multiplier,
                    ordinaryGasArchive: ordinaryGasArchive, ordinaryMaterialArchive: ordinaryMaterialArchive, ordinaryFluidArchive: ordinaryFluidArchive))
            default: result.append(command)
            }
        }
        return result
    }
}


/// Retain default launch requests until their legal placement succeeds.
/// Commit each startup birth before trying the next request.
struct NC7DefaultStartupBirths {
    private struct Layout: Equatable {
        struct Window: Equatable {
            let frame: BoardRect
            let layer: BalloonLayer
            let blocksAllLayers: Bool
        }
        let displays: [DisplayRegion]
        let windows: [Window]
        // Accepted individual size edits can open a slot without changing the
        // count. Ongoing movement alone must not retry physical prewarm.
        let bodySizeMultipliers: [Double]
        let requestedScale: Double?

        init(_ obstacles: ObstacleSnapshot, accepted: OwnedWorldFrame, request: WorldCommand, settings: PhysicsSettings) {
            displays = obstacles.displays
            windows = obstacles.windows.map {
                Window(frame: $0.frame, layer: $0.layer, blocksAllLayers: $0.blocksAllBalloonLayers)
            }
            bodySizeMultipliers = accepted.metadata.balloons.map(\.sizeMultiplier)
            if case let .addBalloon(shape, _, _, _) = request {
                requestedScale = settings.sizeScale(for: shape.rawValue)
            } else {
                requestedScale = nil
            }
        }
    }

    private var requests: [WorldCommand]
    private var blockedLayout: Layout?
    var hasPendingRequests: Bool { !requests.isEmpty }
    /// Requests still waiting, in order, for the App's own checkpoint (nil when none).
    var waitingRequests: [WorldCommand]? { requests.isEmpty ? nil : requests }

    init(_ requests: [WorldCommand]) { self.requests = requests }

    /// Resume what a restored checkpoint was still waiting to place. Keeps only
    /// single default births of a shape the current catalog can build (Donut is
    /// born raw by Core), so a saved list never runs other commands or fails the
    /// World over a removed shape. Nothing kept: no waiting births, as before.
    init?(restoring saved: [WorldCommand], assets: [BalloonMeshAsset]) {
        let shapes = Set(assets.map(\.shape))
        let kept = saved.filter { command in
            guard case let .addBalloon(shape, _, _, count) = command, count == 1 else { return false }
            return shape == .donut || shapes.contains(shape.rawValue)
        }
        guard !kept.isEmpty else { return nil }
        self.init(kept)
    }

    mutating func attempt(world: PhysicsWorld, assets: [BalloonMeshAsset], obstacles: ObstacleSnapshot,
                          accepted: OwnedWorldFrame) throws -> OwnedWorldFrame {
        guard let request = requests.first, !world.hasPendingBirths else { return accepted }
        let layout = Layout(obstacles, accepted: accepted, request: request, settings: world.settings)
        guard layout != blockedLayout else { return accepted }
        let births = try NC7BirthCommandNormalizer.normalize([request],
            assets: assets, settings: world.settings, obstacles: obstacles,
            existing: accepted.metadata.balloons, resolveDecor: { _ in .none }, preservingRawBirths: [.donut])
        let frame = try world.stepOwned(realElapsed: 0, obstacles: obstacles, commands: births)
        // Rejected without a throw (no free space for its actual prewarmed bounds): retry when the layout changes.
        if !births.isEmpty, !world.hasPendingBirths, frame.metadata.balloons.count <= accepted.metadata.balloons.count {
            blockedLayout = layout
            return frame
        }
        requests.removeFirst()
        blockedLayout = nil
        return frame
    }
}
