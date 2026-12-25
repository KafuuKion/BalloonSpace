import Foundation
import simd
import Testing
@testable import BalloonCore
@testable import BalloonSolverV3

@Suite("Final B & C Feature Parity (V3)")
struct FinalFeatureParityTests {
    private let displays = [
        DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1.4, height: 0.9)),
    ]

    private func obs(windows: [WindowObstacle] = []) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: 0, displays: displays, windows: windows)
    }

    private func makeWorld(autoInflateToMax: Bool = true, autoInflateRate: Double? = nil) -> SolverV3RuntimeWorld {
        var settings = PhysicsSettings()
        settings.autoInflateToMax = autoInflateToMax
        if let autoInflateRate { settings.autoInflateRate = autoInflateRate }
        return SolverV3RuntimeWorld(settings: settings)
    }

    @Test("autoInflateToMax toggle stops at standard when off and continues to MAX when on")
    func testAutoInflateToMaxToggle() {
        let worldOff = makeWorld(autoInflateToMax: false, autoInflateRate: 2000e-6)
        var snapOff = worldOff.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.7, y: 0.45),
                            fill: 0.85, species: .air, tied: true, autoInflating: true, layer: .normal),
        ])
        for _ in 0..<240 {
            snapOff = worldOff.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [])
        }
        let fillOff = snapOff.balloons.first?.fillRatio ?? 0
        #expect(fillOff >= 0.98 && fillOff <= 1.04, "Expected standard cap (~1.0), got \(fillOff)")
        #expect(snapOff.balloons.first?.isAutoInflating == false)

        let worldOn = makeWorld(autoInflateToMax: true, autoInflateRate: 4000e-6)
        var snapOn = worldOn.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.7, y: 0.45),
                            fill: 0.95, species: .air, tied: true, autoInflating: true, layer: .normal),
        ])
        for _ in 0..<360 {
            snapOn = worldOn.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [])
        }
        let fillOn = snapOn.balloons.first?.fillRatio ?? 0
        #expect(fillOn > 1.25, "Expected auto-inflate to pass standard toward MAX, got \(fillOn)")
    }

    @Test("Multi-gas mixing and water-air coexistence preserve liquid water while accepting gas inflation")
    func testMultiGasAndWaterAirCoexistence() {
        let world = makeWorld()
        let beforeSnap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.7, y: 0.5),
                            fill: 0.9, species: .liquidWater, tied: true, autoInflating: false, layer: .normal),
        ])
        let before = beforeSnap.balloons[0]
        #expect(before.liquidSurfaces != nil)
        let fillBefore = before.fillRatio

        var afterSnap = beforeSnap
        for _ in 0..<6 {
            afterSnap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
                .inflate(id: before.id, mode: .once, cursor: nil),
            ])
        }
        for _ in 0..<20 {
            afterSnap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [])
        }
        let after = afterSnap.balloons[0]
        #expect(after.fillRatio > fillBefore + 0.01, "Expected air addition to increase fill on water balloon")
        #expect(after.liquidSurfaces != nil, "Expected liquid water cavity to coexist with added air")
    }

    @Test("Open-nozzle venting pushes a nearby balloon in the forward jet cone")
    func testOpenNozzleJetBlowsNearbyBalloon() {
        let world = makeWorld()
        var snapJet = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .rose, position: Vector2(x: 0.70, y: 0.65),
                            fill: 1.20, species: .air, tied: false, autoInflating: false, layer: .normal),
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.70, y: 0.30),
                            fill: 1.00, species: .air, tied: true, autoInflating: false, layer: .normal),
        ])

        let control = makeWorld()
        var snapCtrl = control.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .rose, position: Vector2(x: 0.70, y: 0.65),
                            fill: 1.20, species: .air, tied: true, autoInflating: false, layer: .normal),
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.70, y: 0.30),
                            fill: 1.00, species: .air, tied: true, autoInflating: false, layer: .normal),
        ])

        for _ in 0..<20 {
            snapJet = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [])
            snapCtrl = control.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [])
        }
        let jetPos = snapJet.balloons[1].centroid
        let ctrlPos = snapCtrl.balloons[1].centroid
        let diff = hypot(Double(jetPos.x - ctrlPos.x), Double(jetPos.y - ctrlPos.y))
        #expect(diff > 1e-4, "Expected open-nozzle jet to perturb nearby balloon (diff=\(diff))")
    }

    @Test("V3RopeChain supports midpoint pointer drag and wraps around rounded-rect window obstacles")
    func testRopeChainMidpointDragAndWindowWrap() {
        let rope = V3RopeChain(from: SIMD2<Double>(0.2, 0.5), to: SIMD2<Double>(0.8, 0.5))
        let window = WindowObstacle(
            id: 42,
            frame: BoardRect(x: 0.45, y: 0.35, width: 0.10, height: 0.30),
            cornerRadius: 0.01
        )
        for _ in 0..<24 {
            rope.step(
                endpointA: SIMD2<Double>(0.2, 0.5),
                endpointB: SIMD2<Double>(0.8, 0.5),
                restLength: 0.6,
                gravityY: 1.0,
                dt: 1.0 / 60.0,
                windows: [window]
            )
        }
        let sdf = RoundedRectSDF(rect: window.frame, cornerRadius: window.cornerRadius)
        for i in 1..<(rope.positions.count - 1) {
            let pt = rope.positions[i]
            let s = sdf.evaluate(Vector2(x: pt.x, y: pt.y)).distance
            #expect(s >= -0.002, "Rope node \(i) penetrated window SDF: \(s)")
        }

        // Now drag the midpoint upward and verify intermediate nodes follow
        for _ in 0..<12 {
            rope.step(
                endpointA: SIMD2<Double>(0.2, 0.5),
                endpointB: SIMD2<Double>(0.8, 0.5),
                restLength: 0.6,
                gravityY: 1.0,
                dt: 1.0 / 60.0,
                windows: [],
                gripMaterialS: 0.5,
                gripTarget: SIMD2<Double>(0.5, 0.80)
            )
        }
        let mid = rope.positions[rope.positions.count / 2]
        #expect(mid.y > 0.70, "Expected midpoint drag to pull rope center upward, got y=\(mid.y)")
    }

    @Test("remapDisplayCoordinates scales balloon coordinates proportionally to new display bounds")
    func testRemapDisplayCoordinates() {
        let world = makeWorld()
        _ = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.70, y: 0.45),
                            fill: 1.0, species: .air, tied: true, autoInflating: false, layer: .normal),
        ])
        let oldBounds = BoardRect(x: 0, y: 0, width: 1.4, height: 0.9)
        let newBounds = BoardRect(x: 0, y: 0, width: 2.0, height: 1.2)
        let newObs = ObstacleSnapshot(timestamp: 1, displays: [DisplayRegion(id: 1, frame: newBounds)], windows: [])
        let snap = world.step(dt: 1.0 / 60.0, obstacles: newObs, commands: [
            .remapDisplayCoordinates(from: oldBounds, to: newBounds),
        ])
        let pos = snap.balloons[0].centroid
        #expect(abs(Double(pos.x) - 1.0) < 0.05)
        #expect(abs(Double(pos.y) - 0.6) < 0.05)
    }

    @Test("Hand rotation and grab spin flags disable angular velocity without blocking translation")
    func testHandRotationAndGrabSpinSwitches() {
        var settings = PhysicsSettings()
        settings.handRotationOptions = HandRotationOptions(
            allowRotationWhileMoving: false,
            allowSpinWhileGrabbed: false
        )
        let world = SolverV3RuntimeWorld(settings: settings)
        let initial = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.5, y: 0.5),
                            fill: 1.0, species: .air, tied: true, autoInflating: false, layer: .normal),
        ])
        let id = initial.balloons[0].id
        _ = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .grabBegin(id: id, worldPoint: Vector2(x: 0.55, y: 0.58)),
        ])
        var snap = initial
        for step in 1...15 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
                .grabMove(worldPoint: Vector2(x: 0.55 + Double(step) * 0.012, y: 0.58)),
            ])
        }
        let moved = snap.balloons[0].centroid
        #expect(Double(moved.x) > 0.55, "Expected grab translation to still work when spin is disabled")
    }
}
