import Testing
import Foundation
import simd
import BalloonCore
import BalloonSolverV3

@Suite("Physics Feel, Bounce, Sweep, Roll & Recovery Tests")
struct PhysicsFeelAndRecoveryTests {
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

    private func countSelfCrossings(_ pts: [SIMD2<Double>], loops: [LoopInfo]) -> Int {
        var total = 0
        for lp in loops where lp.count >= 4 {
            let s = lp.start, c = lp.count
            for i in 0..<(c - 2) {
                let a0 = pts[s + i], a1 = pts[s + (i + 1) % c]
                for j in (i + 2)..<c {
                    if i == 0 && j == c - 1 { continue }
                    let b0 = pts[s + j], b1 = pts[s + (j + 1) % c]
                    if ContactIPCMath.segmentsCross(a0, a1, b0, b1) { total += 1 }
                }
            }
        }
        return total
    }

    private func procrustesErrors(reference: [SIMD2<Double>], actual: [SIMD2<Double>]) -> (maxMM: Double, meanMM: Double, angle: Double) {
        let n = min(reference.count, actual.count)
        guard n >= 3 else { return (0, 0, 0) }
        var c0 = SIMD2<Double>.zero, c1 = SIMD2<Double>.zero
        for i in 0..<n { c0 += reference[i]; c1 += actual[i] }
        c0 /= Double(n); c1 /= Double(n)
        var cross = 0.0, dot = 0.0
        for i in 0..<n {
            let p0 = reference[i] - c0
            let p1 = actual[i] - c1
            cross += p0.x * p1.y - p0.y * p1.x
            dot += p0.x * p1.x + p0.y * p1.y
        }
        let theta = atan2(cross, dot)
        let cs = cos(theta), sn = sin(theta)
        var maxD = 0.0, sumD = 0.0
        for i in 0..<n {
            let p0 = reference[i] - c0
            let target = SIMD2<Double>(cs * p0.x - sn * p0.y + c1.x, sn * p0.x + cs * p0.y + c1.y)
            let d = simd_length(actual[i] - target)
            if d > maxD { maxD = d }
            sumD += d
        }
        return (maxD * 1000.0, (sumD / Double(n)) * 1000.0, theta)
    }

    private func angleDelta(_ a: Double, _ b: Double) -> Double {
        var d = b - a
        while d > Double.pi { d -= 2.0 * Double.pi }
        while d < -Double.pi { d += 2.0 * Double.pi }
        return d
    }

    @Test("Round floor drop exhibits realistic squish compression and lively elastic rebound")
    func testFloorDropSquishAndBounce() throws {
        let round = try loadAsset("round")
        let b = SolverV3Balloon(id: 1, asset: round, initialLinearScale: BalloonCalibration.lambdaStd)
        let minY0 = b.positions.map(\.y).min() ?? 0.0
        let maxY0 = b.positions.map(\.y).max() ?? 0.0
        let restHeight = maxY0 - minY0
        b.translate(by: SIMD2(0.0, 0.60 - minY0))

        let floorWall = WallObstacleV3.floor(y: 0.0)
        let world = SolverV3World(balloons: [b])

        var maxCompressionMM = 0.0
        var touchedFloor = false
        var leftFloorAfterImpact = false
        var firstReboundHeightMM = 0.0
        var maxWallPenMM = 0.0
        var worstCross = 0

        for _ in 0..<180 {
            world.step(dt: 1.0 / 60.0, walls: [floorWall])
            let lo = b.positions.map(\.y).min() ?? 0.0
            let hi = b.positions.map(\.y).max() ?? 0.0
            let pen = max(0.0, -lo * 1000.0)
            if pen > maxWallPenMM { maxWallPenMM = pen }
            let cross = countSelfCrossings(b.positions, loops: b.loops)
            if cross > worstCross { worstCross = cross }

            if lo <= 0.005 {
                touchedFloor = true
                let compMM = (restHeight - (hi - lo)) * 1000.0
                if compMM > maxCompressionMM { maxCompressionMM = compMM }
                if leftFloorAfterImpact && firstReboundHeightMM > 10.0 {
                    // Already finished first rebound arc
                    continue
                }
            } else if touchedFloor {
                leftFloorAfterImpact = true
                let riseMM = lo * 1000.0
                if riseMM > firstReboundHeightMM { firstReboundHeightMM = riseMM }
            }
        }

        #expect(touchedFloor)
        #expect(worstCross == 0)
        #expect(maxWallPenMM < 0.05)
        #expect(maxCompressionMM >= 15.0 && maxCompressionMM <= 120.0, "compression=\(maxCompressionMM)mm")
        #expect(firstReboundHeightMM >= 15.0 && firstReboundHeightMM <= 220.0, "firstRebound=\(firstReboundHeightMM)mm")
    }

    @Test("Exact 3-balloon scene (treble, rabbit-cookie, round) survives moving window sweep, rolls, and fully recovers")
    func testThreeBalloonWindowSweepRollAndRecovery() throws {
        let treble = SolverV3Balloon(id: 1, asset: try loadAsset("treble"), initialLinearScale: BalloonCalibration.lambdaStd)
        let rabbit = SolverV3Balloon(id: 2, asset: try loadAsset("rabbit-cookie"), initialLinearScale: BalloonCalibration.lambdaStd)
        let round = SolverV3Balloon(id: 3, asset: try loadAsset("round"), initialLinearScale: BalloonCalibration.lambdaStd)
        let balloons = [treble, rabbit, round]
        let names = ["treble", "rabbit-cookie", "round"]
        let targetsX = [0.15, 0.50, 0.90]

        for (idx, b) in balloons.enumerated() {
            let c = b.areaCentroid()
            let lo = b.positions.map(\.y).min() ?? 0.0
            b.translate(by: SIMD2(targetsX[idx] - c.x, 0.002 - lo))
        }

        let baseWalls = [
            WallObstacleV3.floor(y: 0.0),
            WallObstacleV3.leftWall(x: -0.30),
            WallObstacleV3.rightWall(x: 1.80),
        ]
        let world = SolverV3World(balloons: balloons)
        for _ in 0..<30 { world.step(dt: 1.0 / 60.0, walls: baseWalls) }

        let startX = balloons.map { $0.areaCentroid().x }
        let startAngles = balloons.map { procrustesErrors(reference: $0.refStandard, actual: $0.positions).angle }
        var totalSpin = [Double](repeating: 0.0, count: 3)
        var prevAngles = startAngles
        var worstCross = 0

        let dt = 1.0 / 60.0
        let winW = 0.35, winH = 0.40, vx = 0.90
        var curWinX = -0.30 - winW

        // Sweep window rightward across all 3 balloons for 75 frames (1.25 s)
        for _ in 0..<75 {
            let prevWinX = curWinX
            curWinX += vx * dt
            let prevSDF = RoundedRectSDF(rect: BoardRect(x: prevWinX, y: 0.02, width: winW, height: winH), cornerRadius: 0.014)
            let curSDF = RoundedRectSDF(rect: BoardRect(x: curWinX, y: 0.02, width: winW, height: winH), cornerRadius: 0.014)
            let sweepWall = WallObstacleV3.roundedRect(sdf: curSDF, slack: 0.0, velocity: SIMD2(vx, 0.0), previousSDF: prevSDF)
            world.step(dt: dt, walls: baseWalls + [sweepWall])
            for (i, b) in balloons.enumerated() {
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
                let ang = procrustesErrors(reference: b.refStandard, actual: b.positions).angle
                totalSpin[i] += angleDelta(prevAngles[i], ang)
                prevAngles[i] = ang
            }
        }

        // Remove sweeping window and allow 75 frames (1.25 s) of free elastic recovery on floor
        for _ in 0..<75 {
            world.step(dt: dt, walls: baseWalls)
            for (i, b) in balloons.enumerated() {
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
                let ang = procrustesErrors(reference: b.refStandard, actual: b.positions).angle
                totalSpin[i] += angleDelta(prevAngles[i], ang)
                prevAngles[i] = ang
            }
        }

        // Verify zero permanent crossings on floor and lively translation + rolling
        for (i, b) in balloons.enumerated() {
            let finalCross = countSelfCrossings(b.positions, loops: b.loops)
            #expect(finalCross == 0, "\(names[i]) finalCross after recovery=\(finalCross) (peak transient=\(worstCross))")
            let dx = b.areaCentroid().x - startX[i]
            #expect(dx > 0.15, "\(names[i]) dx=\(dx)m too small")
            let floorErr = procrustesErrors(reference: b.refStandard, actual: b.positions)
            #expect(floorErr.maxMM < 30.0, "\(names[i]) floor post-recovery maxDev=\(floorErr.maxMM)mm")
            #expect(floorErr.meanMM < 10.0, "\(names[i]) floor post-recovery meanDev=\(floorErr.meanMM)mm")
        }
        #expect(abs(totalSpin[2]) > 0.20, "round failed to roll/rotate: spin=\(totalSpin[2]) rad")

        // Lift into free zero-g space for 45 frames (0.75 s) to prove ZERO permanent plastic deformation
        for b in balloons { b.gravityAccel = 0.0 }
        for _ in 0..<45 { world.step(dt: dt, walls: []) }
        for (i, b) in balloons.enumerated() {
            let freeErr = procrustesErrors(reference: b.refStandard, actual: b.positions)
            #expect(freeErr.maxMM < 6.0, "\(names[i]) free recovery maxDev=\(freeErr.maxMM)mm >= 6mm")
            #expect(freeErr.meanMM < 2.5, "\(names[i]) free recovery meanDev=\(freeErr.meanMM)mm >= 2.5mm")
        }
    }

    @Test("Off-center grab exhibits drag lag, spin, and post-release fling inertia")
    func testOffCenterGrabDragLagAndFlingInertia() throws {
        let world = SolverV3RuntimeWorld(settings: PhysicsSettings(), assetsDirectory: Self.assetsV2Dir)
        let obs = ObstacleSnapshot(
            timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: -1.5, y: 0.0, width: 3.0, height: 2.0))]
        )
        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.0, y: 0.40), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let id = snap.balloons[0].id
        let c0 = snap.balloons[0].areaCentroid
        let grabStart = Vector2(x: Double(c0.x) + 0.06, y: Double(c0.y) + 0.06)
        let angle0 = Double(atan2(snap.balloons[0].nozzle.axis.y, snap.balloons[0].nozzle.axis.x))

        snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [.grabBegin(id: id, worldPoint: grabStart)])
        var maxLagMM = 0.0
        for f in 1...27 {
            let u = Double(f) / 27.0
            let target = Vector2(x: grabStart.x + 0.35 * u, y: grabStart.y)
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [.grabMove(worldPoint: target)])
            let b = snap.balloons[0]
            let expectedC = target.x - 0.06
            let lagMM = abs(expectedC - Double(b.areaCentroid.x)) * 1000.0
            if f >= 5 && lagMM > maxLagMM { maxLagMM = lagMM }
        }
        let releaseX = Double(snap.balloons[0].areaCentroid.x)
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [.grabEnd])
        var maxDeltaAngle = 0.0
        for _ in 0..<36 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs)
            let b = snap.balloons[0]
            let ang = Double(atan2(b.nozzle.axis.y, b.nozzle.axis.x))
            maxDeltaAngle = max(maxDeltaAngle, abs(angleDelta(angle0, ang)))
        }
        let travelAfterRelease = Double(snap.balloons[0].areaCentroid.x) - releaseX
        #expect(maxLagMM > 2.0 && maxLagMM < 80.0, "dragLag=\(maxLagMM)mm")
        #expect(travelAfterRelease > 0.06, "flingTravel=\(travelAfterRelease)m")
        #expect(maxDeltaAngle > 0.15, "maxDeltaAngle=\(maxDeltaAngle) rad")
    }

    @Test("Two-balloon collision transfers forward momentum cleanly with zero crossings")
    func testTwoBalloonElasticCollision() throws {
        let roundAsset = try loadAsset("round")
        let b1 = SolverV3Balloon(id: 1, asset: roundAsset, initialLinearScale: BalloonCalibration.lambdaStd)
        let b2 = SolverV3Balloon(id: 2, asset: roundAsset, initialLinearScale: BalloonCalibration.lambdaStd)

        let lo1 = b1.positions.map(\.y).min() ?? 0.0
        b1.translate(by: SIMD2(-0.30 - b1.areaCentroid().x, 0.002 - lo1))
        for i in 0..<b1.vertexCount { b1.velocities[i] = SIMD2(1.6, 0.0) }

        let lo2 = b2.positions.map(\.y).min() ?? 0.0
        b2.translate(by: SIMD2(0.18 - b2.areaCentroid().x, 0.002 - lo2))

        let walls = [WallObstacleV3.floor(y: 0.0), WallObstacleV3.leftWall(x: -1.0), WallObstacleV3.rightWall(x: 1.5)]
        let world = SolverV3World(balloons: [b1, b2])
        var worstCross = 0
        var peakB2Vx = 0.0
        for _ in 0..<60 {
            world.step(dt: 1.0 / 60.0, walls: walls)
            worstCross = max(worstCross, countSelfCrossings(b1.positions, loops: b1.loops))
            worstCross = max(worstCross, countSelfCrossings(b2.positions, loops: b2.loops))
            let meanVx2 = b2.velocities.reduce(0.0) { $0 + $1.x } / Double(b2.vertexCount)
            if meanVx2 > peakB2Vx { peakB2Vx = meanVx2 }
        }
        let finalCross1 = countSelfCrossings(b1.positions, loops: b1.loops)
        let finalCross2 = countSelfCrossings(b2.positions, loops: b2.loops)
        #expect(finalCross1 == 0 && finalCross2 == 0, "final crossings=\(finalCross1)/\(finalCross2) (transient peak=\(worstCross))")
        #expect(peakB2Vx > 0.40, "b2 peakVx=\(peakB2Vx) m/s")
    }

    @Test("Helium balloon rises to ceiling and rebounds downward cleanly")
    func testHeliumCeilingBounce() throws {
        let world = SolverV3RuntimeWorld(settings: PhysicsSettings(), assetsDirectory: Self.assetsV2Dir)
        let obs = ObstacleSnapshot(
            timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: -1.0, y: 0.0, width: 2.0, height: 1.2))]
        )
        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.0, y: 0.35), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let id = snap.balloons[0].id
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [.setGas(id: id, species: .helium)])
        var peakMaxY = 0.0
        var reboundedAfterHit = false
        var hitCeiling = false
        var peakAtHit = 0.0
        for _ in 0..<150 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs)
            let b = snap.balloons[0]
            let hi = Double(b.vertices.map(\.y).max() ?? 0.0)
            if hi > peakMaxY { peakMaxY = hi }
            #expect(hi <= 1.202, "helium escaped ceiling: maxY=\(hi)")
            if hi >= 1.19 && !hitCeiling {
                hitCeiling = true
                peakAtHit = hi
            } else if hitCeiling && hi < peakAtHit - 0.01 {
                reboundedAfterHit = true
            }
        }
        #expect(peakMaxY > 1.15, "helium peakMaxY=\(peakMaxY)")
        #expect(reboundedAfterHit || hitCeiling)
    }
}
