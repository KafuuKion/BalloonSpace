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

    private func pinCase(asset: BalloonMeshAsset, ratio: Double) throws
        -> (peakMillimetres: Double, finalMillimetres: Double) {
        var kernel = try World2ProductProbe.makeKernel(asset: asset, latexMass: PhysicsSettings().latex.latexMass)
        kernel.state.velocities = kernel.state.velocities.map { _ in Vec2(x: 0.2, y: 0) }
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
