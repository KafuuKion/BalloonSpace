import Foundation
import simd
import Testing
@testable import BalloonCore
@testable import BalloonSolverV3

@Suite("Neon Audit P0/P1 Physics & Stability Regressions")
struct AuditFixesRegressionTests {
    private let displays = [
        DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1.6, height: 1.0)),
    ]

    private func obs(displays: [DisplayRegion]? = nil, windows: [WindowObstacle] = []) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: 0, displays: displays ?? self.displays, windows: windows)
    }

    @Test("P0-6: Low-index untied balloon symmetrically blows high-index neighbor (externalForces pre-pass)")
    func testLowIndexBalloonBlowsHighIndexNeighbor() {
        let world = SolverV3RuntimeWorld(settings: PhysicsSettings())
        // Spawn emitter FIRST (index 0) above target (index 1) so downward nozzle blows directly onto target
        var snapJet = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .rose, position: Vector2(x: 0.80, y: 0.72),
                            fill: 1.35, species: .air, tied: false, autoInflating: false, layer: .normal),
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.80, y: 0.36),
                            fill: 1.00, species: .air, tied: true, autoInflating: false, layer: .normal),
        ])
        let control = SolverV3RuntimeWorld(settings: PhysicsSettings())
        var snapCtrl = control.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .rose, position: Vector2(x: 0.80, y: 0.72),
                            fill: 1.35, species: .air, tied: true, autoInflating: false, layer: .normal),
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.80, y: 0.36),
                            fill: 1.00, species: .air, tied: true, autoInflating: false, layer: .normal),
        ])
        for _ in 0..<18 {
            snapJet = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [])
            snapCtrl = control.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [])
        }
        // Emitter at index 0 must push target at index 1 downward noticeably relative to control
        let dy = Double(snapCtrl.balloons[1].centroid.y - snapJet.balloons[1].centroid.y)
        #expect(dy > 5e-4, "Expected index-0 emitter to blow index-1 target downward, got dy=\(dy)")
    }

    @Test("P0-7: Shared nozzle pressure equalization transfers real donor gas and never injects global nextGas")
    func testSharedNozzleNeverUsesGlobalNextGas() {
        let world = SolverV3RuntimeWorld(settings: PhysicsSettings())
        let s0 = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .rose, position: Vector2(x: 0.6, y: 0.5),
                            fill: 1.30, species: .air, tied: true, autoInflating: false, layer: .normal),
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.9, y: 0.5),
                            fill: 0.60, species: .air, tied: true, autoInflating: false, layer: .normal),
        ])
        let idA = s0.balloons[0].id
        let idB = s0.balloons[1].id
        // Switch global nextGas to liquidWater BEFORE binding two air balloons
        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .setNextGas(species: .liquidWater),
            .bindForever(ids: [idA, idB]),
        ])
        for _ in 0..<30 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [])
        }
        #expect(snap.balloons[0].dominantSpecies == .air)
        #expect(snap.balloons[1].dominantSpecies == .air)
        #expect(snap.balloons[0].liquidSurfaces == nil)
        #expect(snap.balloons[1].liquidSurfaces == nil)
    }

    @Test("P0-8: NaN velocity or force injection into SolverV3World recovers cleanly without trapping")
    func testNaNGuardNoTrap() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let v2 = try BalloonMeshAssetV2.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes-v2/round.balloonmesh2")))
        let body = SolverV3Balloon(id: 1, asset: v2)
        body.velocities[0] = SIMD2<Double>(.nan, .infinity)
        body.externalForces[1] = SIMD2<Double>(.nan, -.infinity)
        body.neckCompressionLoad = Double.nan
        let world = SolverV3World(balloons: [body])
        for _ in 0..<5 {
            world.step(dt: 1.0 / 60.0, walls: [])
        }
        #expect(body.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        #expect(body.velocities.allSatisfy { $0.x.isFinite && $0.y.isFinite })
    }

    @Test("P1-4: Scaling water balloon scales waterArea by ratio^2, and switching to helium clears water")
    func testWaterScalingAndSwitchClearsWater() {
        let world = SolverV3RuntimeWorld(settings: PhysicsSettings())
        let s0 = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.8, y: 0.5),
                            fill: 1.0, species: .liquidWater, tied: true, autoInflating: false, layer: .normal),
        ])
        let id = s0.balloons[0].id
        let waterBefore = world.entries[0].body.waterArea
        #expect(waterBefore > 1e-4)

        _ = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .setSizeMultiplier(id: id, value: 0.5),
        ])
        let waterAfterScale = world.entries[0].body.waterArea
        #expect(abs(waterAfterScale - waterBefore * 0.25) < waterBefore * 0.05,
                "Expected waterArea to scale by 0.25x, before=\(waterBefore) after=\(waterAfterScale)")

        // Switch to helium even if air was dominant: must clear waterArea completely
        _ = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .setGas(id: id, species: .helium),
        ])
        #expect(world.entries[0].body.waterArea == 0.0)
    }

    @Test("P1-5: Two-peer sandwich squeeze preserves opposing unit normals in peerContactNormals")
    func testTwoPeerSandwichPreservesOpposingNormals() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let v2 = try BalloonMeshAssetV2.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes-v2/round.balloonmesh2")))
        let left = SolverV3Balloon(id: 1, asset: v2)
        let mid = SolverV3Balloon(id: 2, asset: v2)
        let right = SolverV3Balloon(id: 3, asset: v2)
        left.translate(by: SIMD2<Double>(0.42, 0.50))
        mid.translate(by: SIMD2<Double>(0.70, 0.50))
        right.translate(by: SIMD2<Double>(0.98, 0.50))
        let world = SolverV3World(balloons: [left, mid, right])
        for _ in 0..<8 {
            world.step(dt: 1.0 / 60.0, walls: [])
        }
        let normals = world.peerContactNormals(forBodyIndex: 1)
        #expect(normals.count == 2, "Expected 2 distinct peer contact normals, got \(normals.count)")
        if normals.count == 2 {
            let dotVal = simd_dot(normals[0], normals[1])
            #expect(dotVal < -0.55, "Expected opposing peer normals in sandwich, got dot=\(dotVal)")
        }
    }

    @Test("P1-8: Per-display remapping keeps secondary-screen balloon on its own screen and migrates only on disconnect")
    func testPerDisplayRemapKeepsSecondaryScreenBalloon() {
        let main1 = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 1.5, height: 0.9))
        let ext1 = DisplayRegion(id: 2, frame: BoardRect(x: 1.5, y: 0, width: 1.5, height: 0.9))
        let world = SolverV3RuntimeWorld(settings: PhysicsSettings())
        _ = world.step(dt: 1.0 / 60.0, obstacles: obs(displays: [main1, ext1]), commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 2.25, y: 0.45),
                            fill: 1.0, species: .air, tied: true, autoInflating: false, layer: .normal),
        ])

        // Secondary display widens slightly: balloon must remain on secondary display (id 2), NOT clamped to main!
        let ext2 = DisplayRegion(id: 2, frame: BoardRect(x: 1.5, y: 0, width: 2.0, height: 1.0))
        let snapResized = world.step(dt: 1.0 / 60.0, obstacles: obs(displays: [main1, ext2]), commands: [
            .remapDisplayRegions(from: [main1, ext1], to: [main1, ext2]),
        ])
        let xAfterResize = Double(snapResized.balloons[0].centroid.x)
        #expect(xAfterResize > 2.3 && xAfterResize < 2.7, "Expected balloon to stay centered on display 2 (~2.5), got \(xAfterResize)")

        // Now disconnect display 2: balloon migrates cleanly onto main display (id 1)
        let snapDisconnected = world.step(dt: 1.0 / 60.0, obstacles: obs(displays: [main1]), commands: [
            .remapDisplayRegions(from: [main1, ext2], to: [main1]),
        ])
        let xAfterDisconnect = Double(snapDisconnected.balloons[0].centroid.x)
        #expect(xAfterDisconnect > 0.1 && xAfterDisconnect < 1.4, "Expected balloon to migrate to main display, got \(xAfterDisconnect)")
    }

    @Test("P1-9: restoreSessionState restores rubber-band connections, shared nozzles, and pin state")
    func testRestoreSessionStateRebuildsConnectionsAndPins() {
        let world = SolverV3RuntimeWorld(settings: PhysicsSettings())
        let snap = world.step(dt: 1.0 / 60.0, obstacles: obs(), commands: [
            .restoreBalloon(shape: .round, color: .rose, position: Vector2(x: 0.5, y: 0.5),
                            fill: 1.0, species: .air, tied: true, autoInflating: false, layer: .normal),
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0.9, y: 0.5),
                            fill: 1.0, species: .air, tied: true, autoInflating: false, layer: .normal),
            .restoreSessionState(
                balloonCount: 2,
                pinnedIndices: [0],
                connections: [
                    RestoredConnectionSpec(kind: ConnectionSnapshot.Kind.rubberBandBalloon.rawValue, indexA: 0, indexB: 1),
                    RestoredConnectionSpec(kind: "sharedNozzle", indexA: 0, indexB: 1, memberIndices: [0, 1]),
                ]
            ),
        ])
        #expect(snap.balloons.count == 2)
        #expect(snap.balloons[0].isPinned == true)
        #expect(snap.balloons[1].isPinned == false)
        #expect(snap.connections.count == 1)
        #expect(snap.sharedNozzleNodes.count == 1)
    }
}
