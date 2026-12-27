import Testing
import Foundation
import simd
import BalloonCore
@testable import BalloonSolverV3

@Suite("BalloonSolverV3 Wet-Cavity Hydrostatics Tests")
struct WetHydrostaticsTests {
    private static var assetsV2Dir: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes-v2", isDirectory: true)
    }

    private func loadAsset(_ name: String) throws -> BalloonMeshAssetV2 {
        let data = try Data(contentsOf: Self.assetsV2Dir.appendingPathComponent("\(name).balloonmesh2"))
        return try BalloonMeshAssetV2.load(data)
    }

    private func screenObs() -> ObstacleSnapshot {
        ObstacleSnapshot(
            timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: -1.5, y: -1.0, width: 3.0, height: 2.0))]
        )
    }

    @Test("Water replaces the current round or holed cavity once, with its actual weight and no residual gas")
    func testEqualVolumeReplacement() throws {
        for (shape, fill, scale) in [(BalloonShape.round, 0.3, 1.0), (.round, 1.0, 1.0), (.donut, 0.7, 0.65)] {
            let world = SolverV3RuntimeWorld()
            world.step(dt: 0, commands: [
                .restoreBalloon(shape: shape, color: .ice, position: .zero, fill: fill,
                                species: .air, tied: true, autoInflating: false, layer: .normal, sizeScale: scale)
            ])
            let b = try #require(world.entries.first?.body)
            let id = world.balloonIDs[0]
            // Deform the live cavity independently of its nominal fill and cached areas.
            for i in b.positions.indices { b.positions[i].x *= 0.90 }
            let original = b.buildSnapshotGeometry()
            let equivalentFill = b.totalMoles
            let replace = WorldCommand.setGas(id: id, species: .liquidWater)
            world.step(dt: 0, commands: [replace, replace])
            #expect(world.entries[0].gasMoles.isEmpty)
            #expect(world.totalGasMass(for: world.entries[0]) == 0)
            #expect(b.totalMoles == equivalentFill)
            #expect(b.waterArea == original.netArea)
            #expect(b.waterVolumeM3 == original.volume3D)
            #expect(b.lastWaterFillFraction == 1)
            let expectedMass = b.waterDensity * original.volume3D
            let waterMass = b.masses.reduce(0, +) - b.baseMasses.reduce(0, +)
            #expect(abs(waterMass - expectedMass) < 1e-9)
            let force = b.externalForces.reduce(SIMD2<Double>.zero, +)
            #expect(abs(force.x) < 1e-8)
            #expect(abs(force.y + expectedMass * world.environment.gravity.value) < 1e-8)

            world.step(dt: 0, commands: [.setSizeMultiplier(id: id, value: 0.5)])
            #expect(abs((b.waterVolumeM3 ?? 0) - original.volume3D / 8) < 1e-12)
            #expect(abs(b.waterArea - original.netArea / 4) < 1e-12)
            let gas = world.step(dt: 0, commands: [.setGas(id: id, species: .helium)])
            #expect(b.waterVolumeM3 == nil && b.waterArea == 0)
            #expect(b.masses == b.baseMasses)
            #expect(gas.balloons[0].liquidSurfaces == nil)
            #expect(world.entries[0].gasMoles == [.helium: b.totalMoles])
        }
    }

    @Test("Pumping adds water or gas independently, and deflating a replacement drains the liquid")
    func testPumpingAfterReplacement() throws {
        var settings = PhysicsSettings()
        settings.singlePuffSmoothingDuration = 0
        let world = SolverV3RuntimeWorld(settings: settings)
        world.step(dt: 0, commands: [
            .restoreBalloon(shape: .round, color: .ice, position: .zero, fill: 0.5,
                            species: .air, tied: true, autoInflating: false, layer: .normal)
        ])
        let b = try #require(world.entries.first?.body)
        let id = world.balloonIDs[0]
        let pump = WorldCommand.inflate(id: id, mode: .once, cursor: nil)
        let air = world.entries[0].gasMoles
        world.step(dt: 0, commands: [.setNextGas(species: .liquidWater), pump])
        #expect(b.waterArea > 0 && b.waterArea < b.buildSnapshotGeometry().netArea)
        #expect(world.entries[0].gasMoles == air)
        world.step(dt: 0, commands: [.setGas(id: id, species: .liquidWater)])
        let replaced = try #require(b.waterVolumeM3)
        world.step(dt: 0, commands: [pump])
        let pumped = try #require(b.waterVolumeM3)
        #expect(abs(pumped - replaced - settings.singleInflateVolume) < 1e-12)
        #expect(world.entries[0].gasMoles.isEmpty)
        world.step(dt: 0, commands: [.setNextGas(species: .helium), pump])
        #expect(world.entries[0].gasMoles[.helium] != nil)
        #expect(b.waterVolumeM3 == pumped && !b.isPureWater)
        world.step(dt: 0, commands: [.inflate(id: id, mode: .toEmpty, cursor: nil)])
        for _ in 0..<120 where b.waterVolumeM3 != nil {
            world.advanceGasInventories(dt: 1.0 / 60, ambientPressure: world.environment.pressure.value)
        }
        #expect(b.waterArea == 0 && b.waterVolumeM3 == nil)
        #expect(b.masses == b.baseMasses)
    }

    @Test("An all-water donor cannot create gas through a shared nozzle")
    func testSharedNozzleWithWaterDonor() throws {
        let world = SolverV3RuntimeWorld()
        world.step(dt: 0, commands: [
            .restoreBalloon(shape: .round, color: .ice, position: .zero, fill: 1,
                            species: .air, tied: true, autoInflating: false, layer: .normal),
            .restoreBalloon(shape: .round, color: .rose, position: Vector2(x: 0.5, y: 0), fill: 0.3,
                            species: .helium, tied: true, autoInflating: false, layer: .normal)
        ])
        let ids = world.balloonIDs
        world.step(dt: 0, commands: [.setGas(id: ids[0], species: .liquidWater), .bindForever(ids: ids)])
        let volume = try #require(world.entries[0].body.waterVolumeM3)
        let helium = world.entries[1].gasMoles
        world.advanceGasInventories(dt: 1.0 / 60, ambientPressure: world.environment.pressure.value)
        #expect(world.entries[0].body.waterVolumeM3 == volume)
        #expect(world.entries[0].gasMoles.isEmpty)
        #expect(world.entries[1].gasMoles == helium)
    }

    @Test("A full water balloon hits the floor without penetration or loss of water over 90 frames")
    func testFullWaterFloorContact() throws {
        let world = SolverV3RuntimeWorld()
        let obs = screenObs()
        world.step(dt: 0, obstacles: obs, commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: 0, y: -0.55), fill: 1,
                            species: .air, tied: true, autoInflating: false, layer: .normal)
        ])
        let b = try #require(world.entries.first?.body)
        let volume = b.buildSnapshotGeometry().volume3D
        let replace = WorldCommand.setGas(id: world.balloonIDs[0], species: .liquidWater)
        world.step(dt: 0, obstacles: obs, commands: [replace])
        var hitFloor = false
        for frame in 0..<90 {
            let snap = world.step(dt: 1.0 / 60, obstacles: obs, commands: frame == 45 ? [replace] : [])
            let wet = try #require(snap.balloons.first)
            let bottom = try #require(wet.vertices.map(\.y).min())
            hitFloor = hitFloor || bottom < -0.995
            #expect(bottom >= -1.0015)
            #expect(wet.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            #expect(wet.liquidSurfaces?.first?.fillFraction == 1)
            #expect(b.waterVolumeM3 == volume)
            let waterMass = b.masses.reduce(0, +) - b.baseMasses.reduce(0, +)
            #expect(abs(waterMass - b.waterDensity * volume) < 1e-9)
        }
        #expect(hitFloor)
    }

    @Test("Submerged area bisection & Divergence-Theorem net weight hold on round and donut")
    func testSubmergedAreaAndHydrostaticNetWeight() throws {
        for name in ["round", "donut"] {
            let asset = try loadAsset(name)
            let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: 4.2)
            let geo = b.buildSnapshotGeometry()
            let targetFill = 0.48
            b.waterArea = targetFill * geo.netArea
            b.sloshTilt = 0.14
            for i in 0..<b.vertexCount { b.externalForces[i] = .zero }
            b.updateHydrostaticsAndMasses(dt: 0.0, gravity: PhysicsConstants.standardGravity)

            #expect(abs(b.lastWaterFillFraction - targetFill) < 0.005, "\(name) fill=\(b.lastWaterFillFraction)")
            #expect(b.lastWaterlineOrigin.x.isFinite && b.lastWaterlineOrigin.y.isFinite)
            #expect(abs(simd_length(b.lastWaterlineNormal) - 1.0) < 1e-6)
            #expect(b.lastWaterlineWidth > 0.02)

            // Divergence Theorem check: total outward hydrostatic boundary force equals -M_w * g * nUp
            var fSum = SIMD2<Double>.zero
            for f in b.externalForces { fSum += f }
            let waterMass = b.masses.reduce(0.0, +) - b.baseMasses.reduce(0.0, +)
            let expectedF = -waterMass * PhysicsConstants.standardGravity * b.lastWaterlineNormal
            #expect(simd_length(fSum - expectedF) < 0.25, "\(name) div-thm residual=\(simd_length(fSum - expectedF))")
        }
    }

    @Test("Pinned-top water balloon exhibits stable downward pear sag within lambdaMax")
    func testPinnedTopPearSagAndBoundedStretch() throws {
        let round = try loadAsset("round")
        let dryWorld = SolverV3RuntimeWorld()
        let wetWorld = SolverV3RuntimeWorld()
        let obs = screenObs()

        let birth = WorldCommand.positionedBirth(
            shape: .round,
            color: .ice,
            placement: PositionedBalloonBirth(position: Vector2(x: 0.0, y: 0.35), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)
        )
        var dSnap = dryWorld.step(dt: 1.0 / 60.0, obstacles: obs, commands: [birth])
        // Use identical placement and pin coordinates for the dry and partly wet
        // balls. Archive restore uses a vertex mean, not the area centroid.
        var wSnap = wetWorld.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .setNextGas(species: .liquidWater), birth
        ])
        let dID = dSnap.balloons[0].id
        let wID = wSnap.balloons[0].id

        let topDry = dSnap.balloons[0].vertices.max(by: { $0.y < $1.y })!
        let topWet = wSnap.balloons[0].vertices.max(by: { $0.y < $1.y })!
        dSnap = dryWorld.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .pin(id: dID, worldPoint: Vector2(x: Double(topDry.x), y: Double(topDry.y)))
        ])
        wSnap = wetWorld.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .pin(id: wID, worldPoint: Vector2(x: Double(topWet.x), y: Double(topWet.y))),
        ])

        for _ in 0..<90 {
            dSnap = dryWorld.step(dt: 1.0 / 60.0, obstacles: obs)
            wSnap = wetWorld.step(dt: 1.0 / 60.0, obstacles: obs)
        }

        let bd = dSnap.balloons[0]
        let bw = wSnap.balloons[0]
        // Wet balloon hangs lower and stays strictly below lambdaMax with clean vertices
        #expect(bw.areaCentroid.y < bd.areaCentroid.y - 0.015)
        #expect(bw.vertices.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        #expect((bw.lambdaPerVertex.max() ?? 0.0) < Float(round.lambdaMax))
        // Liquid surfaces published for Metal shader
        let surf = try #require(bw.liquidSurfaces?.first)
        #expect(surf.fillFraction > 0.35 && surf.fillFraction < 0.70)
        #expect(surf.normal.y > 0.90)
        #expect(surf.waveLength > 0.05)

        // Switching back to .air clears liquidSurfaces cleanly
        let backToAir = wetWorld.step(dt: 1.0 / 60.0, obstacles: obs, commands: [.setGas(id: wID, species: .air)])
        #expect(backToAir.balloons[0].liquidSurfaces == nil)
    }

    @Test("Free-falling water balloon settles on floor with horizontal waterline and bilateral dry contact")
    func testFloorSettleLevelWaterlineAndDryContact() throws {
        let world = SolverV3RuntimeWorld()
        let obs = screenObs()

        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .restoreBalloon(shape: .round, color: .ice, position: Vector2(x: -0.18, y: -0.55),
                            fill: 1, species: .liquidWater, tied: true, autoInflating: false, layer: .normal),
            .positionedBirth(shape: .round, color: .rose,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.22, y: -0.55), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let wetID = snap.balloons[0].id
        let dryID = snap.balloons[1].id
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .setGas(id: dryID, species: .air),
        ])

        // Let both fall onto floor first, then nudge the dry balloon gently against the water balloon into resting contact
        for _ in 0..<70 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs)
        }
        if let dryNow = snap.balloons.first(where: { $0.id == dryID }),
           let wetNow = snap.balloons.first(where: { $0.id == wetID }) {
            let startC = Vector2(x: Double(dryNow.areaCentroid.x), y: Double(dryNow.areaCentroid.y))
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [.grabBegin(id: dryID, worldPoint: startC)])
            let targetX = Double(wetNow.areaCentroid.x) + 0.24
            for k in 1...40 {
                let u = Double(k) / 40.0
                let cx = startC.x + (targetX - startC.x) * u
                snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [.grabMove(worldPoint: Vector2(x: cx, y: startC.y))])
            }
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [.grabEnd])
        }
        for _ in 0..<30 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs)
        }

        let bWet = snap.balloons.first(where: { $0.id == wetID })!
        let bDry = snap.balloons.first(where: { $0.id == dryID })!
        // Rests cleanly on floor y = -1.0 without penetration
        #expect(Double(bWet.vertices.map(\.y).min()!) >= -1.0015)
        // Waterline relaxes nearly horizontal after floor impact
        let surf = try #require(bWet.liquidSurfaces?.first)
        #expect(surf.normal.y > 0.96)
        #expect(abs(surf.waveAmplitude) < 0.01)

        // Zero crossing penetration between wet balloon and neighboring dry balloon
        func segsCross(_ p1: SIMD2<Float>, _ p2: SIMD2<Float>, _ q1: SIMD2<Float>, _ q2: SIMD2<Float>) -> Bool {
            func orient(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Float {
                (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            }
            let d1 = orient(p1, p2, q1), d2 = orient(p1, p2, q2)
            let d3 = orient(q1, q2, p1), d4 = orient(q1, q2, p2)
            return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
        }
        var crossings = 0
        let ocA = bWet.loopSizes.first ?? bWet.vertices.count
        let ocB = bDry.loopSizes.first ?? bDry.vertices.count
        for i in 0..<ocA {
            let p1 = bWet.vertices[i], p2 = bWet.vertices[(i + 1) % ocA]
            for j in 0..<ocB {
                if segsCross(p1, p2, bDry.vertices[j], bDry.vertices[(j + 1) % ocB]) { crossings += 1 }
            }
        }
        #expect(crossings == 0)
    }
}
