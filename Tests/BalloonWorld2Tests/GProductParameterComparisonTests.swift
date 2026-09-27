import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

/// Opt-in physical comparison for the still-unset G damping parameters. Values are diagnostic candidates, not defaults.
final class GProductParameterComparisonTests: XCTestCase {
    private func roundAsset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }

    private func bandCase(asset: BalloonMeshAsset, ratio: Double, threshold: Double) throws
        -> (peakMillimetres: Double, finalMillimetres: Double, turns: Int) {
        let first = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        var second = first
        second.state.positions = second.state.positions.map { $0 + Vec2(x: 0.6, y: 0) }
        second.state.velocities = second.state.velocities.map { _ in Vec2(x: 0.2, y: 0) }
        var world = try World(bodies: [first, second])
        let knot = asset.nozzle.knot
        let a = WorldNozzleAnchor(body: 0, knot: (knot[0], knot[1]))
        let b = WorldNozzleAnchor(body: 1, knot: (knot[0], knot[1]))
        try world.connectBalloons(a, b, stiffness: 1, dampingRatio: ratio, activationLength: threshold)
        let initial = (world.nozzlePosition(a, positions: world.bodies.map { $0.kernel.state.positions })
            - world.nozzlePosition(b, positions: world.bodies.map { $0.kernel.state.positions })).length
        var peak = 0.0
        var final = 0.0
        var turns = 0
        var previous = 0.0
        var previousDirection = 0
        for _ in 0..<80 {
            let result = world.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
            XCTAssertNil(result.failure)
            if result.failure != nil { break }
            let length = (world.nozzlePosition(a, positions: world.bodies.map { $0.kernel.state.positions })
                - world.nozzlePosition(b, positions: world.bodies.map { $0.kernel.state.positions })).length
            final = (length - initial) * 1_000
            peak = max(peak, final)
            let direction = final > previous + 1e-8 ? 1 : (final < previous - 1e-8 ? -1 : 0)
            if direction != 0, previousDirection != 0, direction != previousDirection { turns += 1 }
            if direction != 0 { previousDirection = direction }
            previous = final
        }
        return (peak, final, turns)
    }

    private func pinCase(asset: BalloonMeshAsset, ratio: Double, speed: Double = 0.2) throws
        -> (peakMillimetres: Double, finalMillimetres: Double) {
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        kernel.state.velocities = kernel.state.velocities.map { _ in Vec2(x: speed, y: 0) }
        var world = try World(bodies: [kernel])
        let target = world.bodies[0].kernel.state.positions[asset.nozzle.knot[0]]
        try world.pin(body: 0, at: target, dampingRatio: ratio)
        let pin = try XCTUnwrap(world.connections.pins[0])
        var peak = 0.0
        var final = 0.0
        for _ in 0..<80 {
            let result = world.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
            XCTAssertNil(result.failure)
            if result.failure != nil { break }
            let positions = world.bodies[0].kernel.state.positions
            let anchor = zip(pin.particles, pin.weights).reduce(Vec2.zero) { $0 + positions[$1.0] * $1.1 }
            final = (anchor - target).length * 1_000
            peak = max(peak, final)
        }
        return (peak, final)
    }

    private func movingWindowHeliumCase(asset: BalloonMeshAsset, ratio: Double) throws
        -> (peakStretchMillimetres: Double, finalStretchMillimetres: Double,
            largestKnotStepMillimetres: Double, heightChangeMillimetres: Double) {
        var settings = PhysicsSettings()
        settings.gravity = 9.81
        let scale = settings.sizeScale(for: BalloonShape.round.rawValue)
        let gas = World2FixedScene.InitialBody.RestoredGas(
            fillRatio: 1, components: [.init(speciesID: GasSpecies.helium.rawValue, moleFraction: 1)],
            tied: true, autoInflating: false, autoInflateSpeciesID: GasSpecies.helium.rawValue,
            birthScale: scale, sizeMultiplier: 1)
        let initialWindow = BoardRect(x: 0.35, y: -1.5, width: 0.1, height: 0.1)
        let scene = try World2FixedScene(
            bodies: [.init(id: 1, asset: asset, restoredGas: gas)], settings: settings,
            obstacles: ObstacleSnapshot(windows: [WindowObstacle(id: 31, frame: initialWindow)]),
            connectionTuning: .init(stiffness: 1, dampingRatio: ratio,
                                    activationLength: 0.001, bindDuration: 1))
        _ = try scene.step(realElapsed: 0, commands: [
            .connectToWindow(id: 1, windowID: 31, localPoint: Vector2(x: 0.05, y: 0.05))])
        let initialLink = try XCTUnwrap(scene.renderSnapshotConnections().connections.first)
        let initialSpan = hypot(Double(initialLink.endpointA.x - initialLink.endpointB.x),
                                Double(initialLink.endpointA.y - initialLink.endpointB.y))
        let initialHeight = scene.snapshot().bodies[0].massCentroid.y
        var priorWindow = initialWindow
        var priorKnot = initialLink.endpointA
        var peak = 0.0
        var final = 0.0
        var largestStep = 0.0
        for frame in 1...60 {
            let current = BoardRect(x: 0.35 + Double(frame) * 0.2 / 240, y: -1.5,
                                    width: 0.1, height: 0.1)
            _ = try scene.step(realElapsed: 1.0 / 240.0,
                               obstacles: ObstacleSnapshot(windows: [
                                WindowObstacle(id: 31, frame: current, previousFrame: priorWindow)]))
            let link = try XCTUnwrap(scene.renderSnapshotConnections().connections.first)
            XCTAssertEqual(link.windowID, 31)
            XCTAssertTrue(link.isActive)
            let span = hypot(Double(link.endpointA.x - link.endpointB.x),
                             Double(link.endpointA.y - link.endpointB.y))
            final = (span - initialSpan) * 1_000
            peak = max(peak, final)
            largestStep = max(largestStep,
                              hypot(Double(link.endpointA.x - priorKnot.x),
                                    Double(link.endpointA.y - priorKnot.y)) * 1_000)
            priorWindow = current
            priorKnot = link.endpointA
        }
        return (peak, final, largestStep,
                (scene.snapshot().bodies[0].massCentroid.y - initialHeight) * 1_000)
    }

    func testMovingWindowHeliumComparison() throws {
        guard ProcessInfo.processInfo.environment["G_PRODUCT_COMPARE_WINDOW"] == "1" else {
            throw XCTSkip("Run explicitly with G_PRODUCT_COMPARE_WINDOW=1")
        }
        let asset = try roundAsset()
        for ratio in [0.0, 0.5, 0.9, 1.5] {
            let result = try movingWindowHeliumCase(asset: asset, ratio: ratio)
            print("G_COMPARE window_helium zeta=\(ratio) peak_stretch_mm=\(result.peakStretchMillimetres) final_stretch_mm=\(result.finalStretchMillimetres) largest_knot_step_mm=\(result.largestKnotStepMillimetres) height_change_mm=\(result.heightChangeMillimetres)")
        }
    }

    private func tugCase(asset: BalloonMeshAsset, ratio: Double)
        throws -> (peakStretchMillimetres: Double, followerDisplacementMillimetres: Double,
                   tailStretchMillimetres: Double, largestKnotStepMillimetres: Double) {
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(
            bodies: [.init(id: 1, asset: asset), .init(id: 2, asset: asset, offset: Vector2(x: 0.6, y: 0))],
            settings: settings, connectionTuning: .init(stiffness: 1, dampingRatio: ratio,
                                                        activationLength: 0.001, bindDuration: 1))
        _ = try scene.step(realElapsed: 0, commands: [.connect(idA: 1, idB: 2)])
        let firstLink = try XCTUnwrap(scene.renderSnapshotConnections().connections.first)
        let restSpan = hypot(Double(firstLink.endpointA.x - firstLink.endpointB.x),
                             Double(firstLink.endpointA.y - firstLink.endpointB.y))
        let firstPoint = try XCTUnwrap(scene.snapshot().bodies[0].boundaryPositions.first)
        let followerStart = scene.snapshot().bodies[1].massCentroid.x
        _ = try scene.step(realElapsed: 0, commands: [.grabBegin(id: 1, worldPoint: firstPoint)])
        var peak = 0.0
        var tail = 0.0
        var largestStep = 0.0
        var priorKnot = firstLink.endpointA
        for frame in 1...80 {
            let commands: [WorldCommand]
            if frame <= 40 {
                commands = [.grabMove(worldPoint: Vector2(x: firstPoint.x - Double(frame) * 0.5 / 240,
                                                          y: firstPoint.y))]
            } else if frame == 41 {
                commands = [.grabEnd]
            } else { commands = [] }
            _ = try scene.step(realElapsed: 1.0 / 240.0, commands: commands)
            let link = try XCTUnwrap(scene.renderSnapshotConnections().connections.first)
            let stretch = (hypot(Double(link.endpointA.x - link.endpointB.x),
                                 Double(link.endpointA.y - link.endpointB.y)) - restSpan) * 1_000
            peak = max(peak, stretch)
            tail = stretch
            largestStep = max(largestStep,
                              hypot(Double(link.endpointA.x - priorKnot.x),
                                    Double(link.endpointA.y - priorKnot.y)) * 1_000)
            priorKnot = link.endpointA
        }
        return (peak, (scene.snapshot().bodies[1].massCentroid.x - followerStart) * 1_000,
                tail, largestStep)
    }

    func testBalloonTugComparison() throws {
        guard ProcessInfo.processInfo.environment["G_PRODUCT_COMPARE_TUG"] == "1" else {
            throw XCTSkip("Run explicitly with G_PRODUCT_COMPARE_TUG=1")
        }
        let asset = try roundAsset()
        for ratio in [0.0, 0.5, 0.9, 1.5] {
            let result = try tugCase(asset: asset, ratio: ratio)
            print("G_COMPARE tug zeta=\(ratio) peak_stretch_mm=\(result.peakStretchMillimetres) follower_dx_mm=\(result.followerDisplacementMillimetres) tail_stretch_mm=\(result.tailStretchMillimetres) largest_knot_step_mm=\(result.largestKnotStepMillimetres)")
        }
    }

    func testMovingPinComparison() throws {
        guard ProcessInfo.processInfo.environment["G_PRODUCT_COMPARE_PIN"] == "1" else {
            throw XCTSkip("Run explicitly with G_PRODUCT_COMPARE_PIN=1")
        }
        let asset = try roundAsset()
        for ratio in [0.0, 0.5, 0.9, 1.5] {
            let result = try pinCase(asset: asset, ratio: ratio, speed: 0.5)
            XCTAssertGreaterThan(result.peakMillimetres, 0, "the pin must not teleport the moving balloon")
            print("G_COMPARE moving_pin speed_mps=0.5 zeta=\(ratio) peak_mm=\(result.peakMillimetres) final_mm=\(result.finalMillimetres)")
        }
    }

    func testDiagnosticComparison() throws {
        guard ProcessInfo.processInfo.environment["G_PRODUCT_COMPARE"] == "1" else {
            throw XCTSkip("Run explicitly with G_PRODUCT_COMPARE=1; product parameters are not selected")
        }
        let asset = try roundAsset()
        for (ratio, threshold) in [(0.0, 0.001), (0.5, 0.001), (0.9, 0.001),
                                   (1.5, 0.001), (0.9, 0.005), (0.9, 0.02)] {
            let result = try bandCase(asset: asset, ratio: ratio, threshold: threshold)
            print("G_COMPARE band zeta=\(ratio) delta_m=\(threshold) peak_mm=\(result.peakMillimetres) final_mm=\(result.finalMillimetres) turns=\(result.turns)")
        }
        for ratio in [0.0, 0.5, 0.9, 1.5] {
            let result = try pinCase(asset: asset, ratio: ratio)
            print("G_COMPARE pin zeta=\(ratio) peak_mm=\(result.peakMillimetres) final_mm=\(result.finalMillimetres)")
        }
    }
}
