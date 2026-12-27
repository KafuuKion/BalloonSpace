import BalloonCore
import simd
import Testing
@testable import BalloonSolverV3

@Suite("Force Touch amplification")
struct PressureAmplificationRegressionTests {
    private let obstacles = ObstacleSnapshot(
        timestamp: 0,
        displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1.4, height: 0.9))],
        windows: []
    )
    private let pressPoint = Vector2(x: 0.85, y: 0.45)

    private func makeWorld(style: SurfaceGestureStyle) -> SolverV3RuntimeWorld {
        var settings = PhysicsSettings()
        settings.surfaceGestureStyle = style
        settings.surfaceForceRampSeconds = 0
        let world = SolverV3RuntimeWorld(settings: settings)
        world.step(dt: 0, obstacles: obstacles, commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.7, y: 0.45),
                            fill: 1, species: .air, tied: true, autoInflating: false, layer: .normal),
        ])
        return world
    }

    private func prepareForces(_ world: SolverV3RuntimeWorld) {
        world.prepareBodyForcesAndAnchors(dt: 1.0 / 60, gravity: 0, ambientDensity: 0, obstacles: obstacles)
    }

    private func surfaceForceMagnitude(_ body: SolverV3Balloon) -> Double {
        body.externalForces.reduce(0.0) { $0 + simd_length($1) }
    }

    @Test(arguments: SurfaceGestureStyle.allCases)
    func commandHoldAmplifiesGrabAndLocalForce(style: SurfaceGestureStyle) throws {
        let world = makeWorld(style: style)
        let entry = try #require(world.entries.first)
        let body = entry.body
        let id = entry.id
        world.step(dt: 0, obstacles: obstacles, commands: [
            .grabBegin(id: id, worldPoint: pressPoint),
            .surfaceForceBegin(id: id, worldPoint: pressPoint, mode: .press, boosted: false),
        ])

        // Measure a small, repeatable spring error below the existing force limit.
        let weights = try #require(world.activeGrab?.weights)
        let anchor = body.positions.indices.reduce(SIMD2<Double>.zero) {
            $0 + body.positions[$1] * weights[$1]
        }
        world.step(dt: 0, obstacles: obstacles, commands: [
            .grabMove(worldPoint: Vector2(x: anchor.x + 0.002, y: anchor.y)),
        ])
        let springWorld = SolverV3World(balloons: [body])
        func sample() -> (localForce: Double, grabImpulse: Double) {
            body.velocities = Array(repeating: .zero, count: body.vertexCount)
            prepareForces(world)
            springWorld.applyGrabSpring(bodyIndex: 0, walls: [], dt: 1.0 / 240)
            let momentum = body.velocities.indices.reduce(SIMD2<Double>.zero) {
                $0 + body.masses[$1] * body.velocities[$1]
            }
            return (surfaceForceMagnitude(body), simd_length(momentum))
        }

        let baseline = sample()
        #expect(baseline.localForce > 0)
        #expect(baseline.grabImpulse > 0)
        world.step(dt: 0, obstacles: obstacles, commands: [
            .clearPressureDepth(id: id),
            .setGrabForceMultiplier(id: id, multiplier: 3),
        ])
        let amplified = sample()
        #expect(abs(amplified.localForce - 3 * baseline.localForce) < 1e-9)
        #expect(amplified.grabImpulse > baseline.grabImpulse)

        world.step(dt: 0, obstacles: obstacles, commands: [.clearPressureDepth(id: id)])
        let neutral = sample()
        #expect(abs(neutral.localForce - baseline.localForce) < 1e-9)
        #expect(abs(neutral.grabImpulse - baseline.grabImpulse) < 1e-9)
        #expect(world.activeGrab != nil)
        #expect(world.activeSurfaceForce != nil)

        world.step(dt: 0, obstacles: obstacles, commands: [
            .setGrabForceMultiplier(id: id, multiplier: 3),
            .surfaceForceEnd,
            .grabEnd,
        ])
        let released = sample()
        #expect(released.localForce == 0)
        #expect(released.grabImpulse == 0)
        #expect(body.grabForceMultiplier == 1)
    }

    @Test(arguments: SurfaceGestureStyle.allCases)
    func shiftReversesOnlyTheDepthForce(style: SurfaceGestureStyle) throws {
        let world = makeWorld(style: style)
        let entry = try #require(world.entries.first)
        func sample(_ depth: Double) -> [SIMD2<Double>] {
            world.step(dt: 0, obstacles: obstacles, commands: [
                .setPressureDepth(id: entry.id, worldPoint: pressPoint, normalizedDepth: depth, forceNewtons: 3)
            ])
            prepareForces(world)
            return entry.body.externalForces
        }
        let forward = sample(0.5)
        try #require(surfaceForceMagnitude(entry.body) > 0)
        let reversed = sample(-0.5)
        #expect(zip(forward, reversed).allSatisfy { simd_length($0 + $1) < 1e-10 })
        #expect(sample(0).allSatisfy { $0 == .zero })
        #expect(world.activePressureDepths.isEmpty)
    }

    @Test
    func grabAmplificationDoesNotCreateOrScaleDepthPressure() throws {
        let world = makeWorld(style: .normalPress)
        let entry = try #require(world.entries.first)
        let id = entry.id
        let body = entry.body
        world.step(dt: 0, obstacles: obstacles, commands: [
            .grabBegin(id: id, worldPoint: pressPoint),
            .setGrabForceMultiplier(id: id, multiplier: 3),
        ])
        prepareForces(world)
        #expect(surfaceForceMagnitude(body) == 0)

        world.step(dt: 0, obstacles: obstacles, commands: [
            .setPressureDepth(id: id, worldPoint: pressPoint, normalizedDepth: 0.5, forceNewtons: 3),
        ])
        prepareForces(world)
        let depthForce = surfaceForceMagnitude(body)
        #expect(depthForce > 0)

        world.step(dt: 0, obstacles: obstacles, commands: [
            .setGrabForceMultiplier(id: id, multiplier: 1),
        ])
        prepareForces(world)
        #expect(abs(surfaceForceMagnitude(body) - depthForce) < 1e-9)
    }
}
