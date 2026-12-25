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
        var wSnap = wetWorld.step(dt: 1.0 / 60.0, obstacles: obs, commands: [birth])
        let dID = dSnap.balloons[0].id
        let wID = wSnap.balloons[0].id

        let topDry = dSnap.balloons[0].vertices.max(by: { $0.y < $1.y })!
        let topWet = wSnap.balloons[0].vertices.max(by: { $0.y < $1.y })!
        dSnap = dryWorld.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .pin(id: dID, worldPoint: Vector2(x: Double(topDry.x), y: Double(topDry.y)))
        ])
        wSnap = wetWorld.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .pin(id: wID, worldPoint: Vector2(x: Double(topWet.x), y: Double(topWet.y))),
            .setGas(id: wID, species: .liquidWater),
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
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: -0.18, y: -0.55), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
            .positionedBirth(shape: .round, color: .rose,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.22, y: -0.55), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let wetID = snap.balloons[0].id
        let dryID = snap.balloons[1].id
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .setGas(id: wetID, species: .liquidWater),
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
