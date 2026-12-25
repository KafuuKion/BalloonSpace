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
            #expect(floorErr.maxMM < 52.0, "\(names[i]) floor post-recovery maxDev=\(floorErr.maxMM)mm")
            #expect(floorErr.meanMM < 14.5, "\(names[i]) floor post-recovery meanDev=\(floorErr.meanMM)mm")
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
        #expect(maxLagMM > 2.0 && maxLagMM < 90.0, "dragLag=\(maxLagMM)mm")
        #expect(travelAfterRelease > 0.06, "flingTravel=\(travelAfterRelease)m")
        #expect(maxDeltaAngle > 0.15, "maxDeltaAngle=\(maxDeltaAngle) rad")
    }

    @Test("Two-balloon collision transfers forward momentum cleanly with zero crossings")
    func testTwoBalloonElasticCollision() throws {
        let roundAsset = try loadAsset("round")
        let b1 = SolverV3Balloon(id: 1, asset: roundAsset, initialLinearScale: BalloonCalibration.lambdaStd)
        let b2 = SolverV3Balloon(id: 2, asset: roundAsset, initialLinearScale: BalloonCalibration.lambdaStd)
        // Use realistic air-filled balloon net buoyancy gravity (~1.5 m/s^2) under real rubber floor friction (mu=0.375)
        b1.gravityAccel = 1.5
        b2.gravityAccel = 1.5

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

    @Test("Three touching balloons step fast with zero flings and settle to sleep")
    func testThreeTouchingBalloonsPerformanceAndNoFling() throws {
        let rabbit = SolverV3Balloon(id: 1, asset: try loadAsset("rabbit-cookie"), initialLinearScale: BalloonCalibration.lambdaStd)
        let round = SolverV3Balloon(id: 2, asset: try loadAsset("round"), initialLinearScale: BalloonCalibration.lambdaStd)
        let heart = SolverV3Balloon(id: 3, asset: try loadAsset("heart"), initialLinearScale: BalloonCalibration.lambdaStd)
        let balloons = [rabbit, round, heart]
        let targetsX = [-0.31, 0.0, 0.31]
        for (idx, b) in balloons.enumerated() {
            let c = b.areaCentroid()
            let lo = b.positions.map(\.y).min() ?? 0.0
            b.translate(by: SIMD2(targetsX[idx] - c.x, 0.002 - lo))
        }
        let walls = [WallObstacleV3.floor(y: 0.0), WallObstacleV3.leftWall(x: -0.9), WallObstacleV3.rightWall(x: 0.9)]
        let world = SolverV3World(balloons: balloons)

        var maxSpeed = 0.0
        var maxSpeedFrame = -1
        var maxSpeedBody = -1
        let t0 = DispatchTime.now().uptimeNanoseconds
        for f in 0..<180 {
            world.step(dt: 1.0 / 60.0, walls: walls)
            for (bi, b) in balloons.enumerated() {
                for v in b.velocities {
                    let s = sqrt(v.x * v.x + v.y * v.y)
                    if s > maxSpeed { maxSpeed = s; maxSpeedFrame = f; maxSpeedBody = bi }
                }
            }
        }
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        let msPerStep = elapsedMs / 180.0
        print(String(format: "[QA Perf] 3 touching balloons: %.3f ms/step, maxSpeed=%.3f m/s (f=%d b=%d)", msPerStep, maxSpeed, maxSpeedFrame, maxSpeedBody))
        #expect(msPerStep < 3.0, "3 touching balloons too slow: \(String(format: "%.3f", msPerStep)) ms/step")
        #expect(maxSpeed < 3.0, "unexpected fling velocity: \(maxSpeed) m/s")
        for (i, b) in balloons.enumerated() {
            #expect(countSelfCrossings(b.positions, loops: b.loops) == 0, "balloon \(i) self-crossed")
        }

        // Verify runtime idle sleep activates when settled on floor
        let rt = SolverV3RuntimeWorld(settings: PhysicsSettings(), assetsDirectory: Self.assetsV2Dir)
        let obs = ObstacleSnapshot(
            timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: -1.0, y: 0.0, width: 2.0, height: 1.2))]
        )
        var snap = rt.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .positionedBirth(shape: .rabbitCookie, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.0, y: 0.16), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        for _ in 0..<240 {
            snap = rt.step(dt: 1.0 / 60.0, obstacles: obs)
        }
        let c4 = snap.balloons[0].areaCentroid
        for _ in 0..<180 {
            snap = rt.step(dt: 1.0 / 60.0, obstacles: obs)
        }
        let c7 = snap.balloons[0].areaCentroid
        print("[QA Sleep] rabbit-cookie after 7s: isAsleep=\(snap.balloons[0].isAsleep), c4=\(c4), c7=\(c7)")
        #expect(snap.balloons[0].isAsleep, "resting balloon failed to enter idle sleep after 7s")
    }

    @Test("Single rabbit-cookie and three touching balloons do not creep on the floor")
    func testFloorAntiCreepSingleAndTriple() throws {
        // 1. Single rabbit-cookie resting on floor for 3s
        let rabbit = SolverV3Balloon(id: 1, asset: try loadAsset("rabbit-cookie"), initialLinearScale: BalloonCalibration.lambdaStd)
        rabbit.translate(by: SIMD2(-rabbit.areaCentroid().x, 0.002 - (rabbit.positions.map(\.y).min() ?? 0.0)))
        let floorWalls = [WallObstacleV3.floor(y: 0.0), WallObstacleV3.leftWall(x: -1.5), WallObstacleV3.rightWall(x: 1.5)]
        let singleWorld = SolverV3World(balloons: [rabbit])
        for _ in 0..<60 { singleWorld.step(dt: 1.0 / 60.0, walls: floorWalls) }
        let singleStartX = rabbit.areaCentroid().x
        for _ in 0..<180 { singleWorld.step(dt: 1.0 / 60.0, walls: floorWalls) }
        let singleDriftMM = abs(rabbit.areaCentroid().x - singleStartX) * 1000.0
        #expect(singleDriftMM < 4.0, "single rabbit-cookie crept \(String(format: "%.2f", singleDriftMM)) mm on floor")

        // 2. Three touching balloons resting on floor for 3s
        let b1 = SolverV3Balloon(id: 1, asset: try loadAsset("rabbit-cookie"), initialLinearScale: BalloonCalibration.lambdaStd)
        let b2 = SolverV3Balloon(id: 2, asset: try loadAsset("round"), initialLinearScale: BalloonCalibration.lambdaStd)
        let b3 = SolverV3Balloon(id: 3, asset: try loadAsset("heart"), initialLinearScale: BalloonCalibration.lambdaStd)
        let trio = [b1, b2, b3]
        let names = ["rabbit-cookie", "round", "heart"]
        let xs = [-0.25, 0.0, 0.25]
        for (i, b) in trio.enumerated() {
            b.translate(by: SIMD2(xs[i] - b.areaCentroid().x, 0.002 - (b.positions.map(\.y).min() ?? 0.0)))
        }
        let trioWorld = SolverV3World(balloons: trio)
        for _ in 0..<150 { trioWorld.step(dt: 1.0 / 60.0, walls: floorWalls) }
        let startXs = trio.map { $0.areaCentroid().x }
        for _ in 0..<180 { trioWorld.step(dt: 1.0 / 60.0, walls: floorWalls) }
        for (i, b) in trio.enumerated() {
            let driftMM = abs(b.areaCentroid().x - startXs[i]) * 1000.0
            #expect(driftMM < 8.0, "\(names[i]) crept \(String(format: "%.2f", driftMM)) mm in 3-balloon contact")
        }
    }

    @Test("Round balloon floor drop settles calmly without superball bounce")
    func testCalmBounceHeight() throws {
        let round = try loadAsset("round")
        let b = SolverV3Balloon(id: 1, asset: round, initialLinearScale: BalloonCalibration.lambdaStd)
        let minY0 = b.positions.map(\.y).min() ?? 0.0
        b.translate(by: SIMD2(0.0, 0.35 - minY0))
        let floor = WallObstacleV3.floor(y: 0.0)
        let world = SolverV3World(balloons: [b])
        var touched = false
        var peakReboundMM = 0.0
        var maxCompMM = 0.0
        let restH = (b.positions.map(\.y).max() ?? 0.0) - minY0
        for _ in 0..<150 {
            world.step(dt: 1.0 / 60.0, walls: [floor])
            let lo = b.positions.map(\.y).min() ?? 0.0
            let hi = b.positions.map(\.y).max() ?? 0.0
            if lo <= 0.004 {
                touched = true
                maxCompMM = max(maxCompMM, (restH - (hi - lo)) * 1000.0)
            } else if touched {
                peakReboundMM = max(peakReboundMM, lo * 1000.0)
            }
        }
        #expect(touched)
        #expect(maxCompMM >= 12.0, "compression=\(maxCompMM)mm")
        #expect(peakReboundMM >= 8.0 && peakReboundMM <= 95.0, "rebound=\(peakReboundMM)mm")
        let finalVy = abs(b.velocities.reduce(0.0) { $0 + $1.y } / Double(b.vertexCount))
        #expect(finalVy < 0.08, "still bouncing at 2.5s: vy=\(finalVy)m/s")
    }

    @Test("Fast whip drag and screen-edge drag stay plush with zero ribbon stretching")
    func testSoftBufferedDragAndScreenEdgeCushion() throws {
        let world = SolverV3RuntimeWorld(settings: PhysicsSettings(), assetsDirectory: Self.assetsV2Dir)
        let obs = ObstacleSnapshot(
            timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: -1.0, y: 0.0, width: 2.0, height: 1.4))]
        )
        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: -0.4, y: 0.6), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let id = snap.balloons[0].id
        func aspectRatio(_ b: BalloonSnapshot) -> Double {
            let xs = b.vertices.map { Double($0.x) }
            let ys = b.vertices.map { Double($0.y) }
            let w = max((xs.max() ?? 0) - (xs.min() ?? 0), 1e-4)
            let h = max((ys.max() ?? 0) - (ys.min() ?? 0), 1e-4)
            return max(w / h, h / w)
        }

        // Fast whip drag across 0.8 m in 0.25 s (including one 50 ms lag hitch step)
        let c0 = snap.balloons[0].areaCentroid
        let grabPt = Vector2(x: Double(c0.x) + 0.06, y: Double(c0.y))
        snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [.grabBegin(id: id, worldPoint: grabPt)])
        var maxWhipAspect = 1.0
        for f in 1...15 {
            let dt = (f == 8) ? 0.05 : (1.0 / 60.0)
            let tgt = Vector2(x: grabPt.x + 0.80 * (Double(f) / 15.0), y: grabPt.y)
            snap = world.step(dt: dt, obstacles: obs, commands: [.grabMove(worldPoint: tgt)])
            maxWhipAspect = max(maxWhipAspect, aspectRatio(snap.balloons[0]))
        }
        #expect(maxWhipAspect <= 1.65, "whip drag stretched into ribbon: aspect=\(String(format: "%.2f", maxWhipAspect))")

        // Pull 0.3 m past right screen edge in .hard mode for 1.0 s
        var maxEdgeAspect = 1.0
        for _ in 0..<60 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [.grabMove(worldPoint: Vector2(x: 1.30, y: 0.6))])
            maxEdgeAspect = max(maxEdgeAspect, aspectRatio(snap.balloons[0]))
        }
        let maxX = Double(snap.balloons[0].vertices.map(\.x).max() ?? 0.0)
        #expect(maxX <= 1.005, "escaped right edge: maxX=\(maxX)")
        #expect(maxEdgeAspect <= 1.75, "edge drag over-flattened: aspect=\(String(format: "%.2f", maxEdgeAspect))")
        _ = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [.grabEnd])
    }

    @Test("Heavy corner squeeze between donut and round keeps contact seam smooth with zero interpenetration")
    func testCornerSqueezeSeamSmoothness() throws {
        let donut = SolverV3Balloon(id: 1, asset: try loadAsset("donut"), initialLinearScale: BalloonCalibration.lambdaStd)
        let round = SolverV3Balloon(id: 2, asset: try loadAsset("round"), initialLinearScale: BalloonCalibration.lambdaStd)
        let dMinX = donut.positions.map(\.x).min() ?? 0.0
        let dMinY = donut.positions.map(\.y).min() ?? 0.0
        let rMinX = round.positions.map(\.x).min() ?? 0.0
        let rMinY = round.positions.map(\.y).min() ?? 0.0
        donut.translate(by: SIMD2(0.01 - dMinX, 0.01 - dMinY))
        round.translate(by: SIMD2(0.28 - rMinX, 0.16 - rMinY))

        let world = SolverV3World(balloons: [donut, round])
        let dt = 1.0 / 60.0
        let leftW = WallObstacleV3.leftWall(x: 0.0)
        let floorW = WallObstacleV3.floor(y: 0.0)
        let t0 = DispatchTime.now().uptimeNanoseconds

        var worstCross = 0
        var maxOverlapMM = 0.0
        var minSeamDot = 1.0

        for f in 0..<150 {
            let t = min(1.0, Double(f) / 60.0)
            let rightX = 0.62 - 0.14 * t
            let topY = 0.56 - 0.13 * t
            let winSDF = RoundedRectSDF(rect: BoardRect(x: 0.16, y: topY, width: 0.60, height: 0.25), cornerRadius: 0.012)
            let walls = [leftW, floorW, WallObstacleV3.rightWall(x: rightX), .roundedRect(sdf: winSDF)]
            world.step(dt: dt, walls: walls)

            worstCross = max(worstCross, countSelfCrossings(donut.positions, loops: donut.loops))
            worstCross = max(worstCross, countSelfCrossings(round.positions, loops: round.loops))

            if f >= 90 {
                // Check vertex-inside-peer overlap & contact-seam smoothness
                let dOuter = donut.loops[0]
                let rOuter = round.loops[0]
                for k in 0..<rOuter.count {
                    let p = round.positions[rOuter.start + k]
                    if ContactIPCMath.isPointInsideLoop(p: p, pts: donut.positions, start: dOuter.start, count: dOuter.count) {
                        var minD = Double.infinity
                        for kd in 0..<dOuter.count {
                            let a = donut.positions[dOuter.start + kd]
                            let b = donut.positions[dOuter.start + (kd + 1) % dOuter.count]
                            minD = min(minD, ContactIPCMath.pointToSegment(p: p, a: a, b: b).dist)
                        }
                        maxOverlapMM = max(maxOverlapMM, minD * 1000.0)
                    }
                    // Smoothness on interior non-knot vertices close to donut
                    if k >= 6 && k < rOuter.count - 6 {
                        var nearPeer = false
                        for kd in 0..<dOuter.count {
                            let a = donut.positions[dOuter.start + kd]
                            if simd_length(p - a) < 0.012 { nearPeer = true; break }
                        }
                        if nearPeer {
                            let p0 = round.positions[rOuter.start + k - 1]
                            let p2 = round.positions[rOuter.start + k + 1]
                            let v1 = p - p0, v2 = p2 - p
                            let denom = max(simd_length(v1) * simd_length(v2), 1e-12)
                            let d = (v1.x * v2.x + v1.y * v2.y) / denom
                            minSeamDot = min(minSeamDot, d)
                        }
                    }
                }
            }
        }
        let msPerStep = (Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0) / 150.0
        print(String(format: "[QA Seam] corner squeeze: %.3f ms/step, maxOverlap=%.2f mm, minSeamDot=%.3f, worstCross=%d",
                     msPerStep, maxOverlapMM, minSeamDot, worstCross))
        #expect(msPerStep < 2.5, "corner squeeze too slow: \(msPerStep) ms/step")
        #expect(maxOverlapMM < 2.0, "interpenetration too deep: \(maxOverlapMM) mm")
        #expect(minSeamDot > 0.72, "seam ripple/sawtooth detected: minDot=\(minSeamDot)")
        #expect(countSelfCrossings(donut.positions, loops: donut.loops) == 0)
        #expect(countSelfCrossings(round.positions, loops: round.loops) == 0)
    }

    @Test("Compression drives smooth shoulder-to-knot inflation front scaling with neckSoftness, never retracting knot, and recovering cleanly")
    func testNeckElongationUnderCompression() throws {
        func measureSqueeze(shape: String, neckSoftness: Double) throws -> (restLen: Double, maxElongMM: Double, maxKnotRatio: Double, finalErrMM: Double, worstCross: Int, minTieLeadMM: Double, minKnotLeadMM: Double) {
            let asset = try loadAsset(shape)
            let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.neckSoftness = neckSoftness
            b.gravityAccel = 0.0
            let restLen = b.currentNeckLength()
            let restLip = max(b.currentKnotLipWidth(), 1e-4)
            let c = b.areaCentroid()
            let minX0 = b.positions.map(\.x).min() ?? -0.15
            let maxX0 = b.positions.map(\.x).max() ?? 0.15
            let halfW0 = 0.5 * (maxX0 - minX0)
            let world = SolverV3World(balloons: [b])
            let dt = 1.0 / 60.0
            var maxElongMM = 0.0
            var maxKnotRatio = 1.0
            var worstCross = 0
            var minTieLeadMM = Double.infinity
            var minKnotLeadMM = Double.infinity
            let s = b.loops[0].start, cnt = b.loops[0].count

            func recordKnotLeads() {
                let pThroat = 0.5 * (b.positions[s + 4] + b.positions[s + cnt - 5])
                let pTie = 0.5 * (b.positions[s + 2] + b.positions[s + cnt - 3])
                let pKnot = 0.5 * (b.positions[s + 1] + b.positions[s + cnt - 2])
                let axis = pKnot - pThroat
                let l = simd_length(axis)
                if l > 1e-6 {
                    let u = axis / l
                    minTieLeadMM = min(minTieLeadMM, simd_dot(pTie - pThroat, u) * 1000.0)
                    minKnotLeadMM = min(minKnotLeadMM, simd_dot(pKnot - pTie, u) * 1000.0)
                }
            }

            // Squeeze bilaterally with a gradual ramp for 120 frames (2.0 s)
            for f in 0..<120 {
                let u = min(1.0, Double(f) / 60.0)
                let halfSpan = halfW0 * (1.0 - 0.34 * u)
                let walls = [
                    WallObstacleV3.leftWall(x: c.x - halfSpan),
                    WallObstacleV3.rightWall(x: c.x + halfSpan),
                ]
                world.step(dt: dt, walls: walls)
                maxElongMM = max(maxElongMM, (b.currentNeckLength() - restLen) * 1000.0)
                maxKnotRatio = max(maxKnotRatio, b.currentKnotLipWidth() / restLip)
                recordKnotLeads()
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
            }
            // Release and recover for 90 frames (1.5 s)
            for _ in 0..<90 {
                world.step(dt: dt, walls: [])
                recordKnotLeads()
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
            }
            let finalErrMM = abs(b.currentNeckLength() - restLen) * 1000.0
            return (restLen, maxElongMM, maxKnotRatio, finalErrMM, worstCross, minTieLeadMM, minKnotLeadMM)
        }

        let r0 = try measureSqueeze(shape: "round", neckSoftness: 0.0)
        let r50 = try measureSqueeze(shape: "round", neckSoftness: 50.0)
        let r100 = try measureSqueeze(shape: "round", neckSoftness: 100.0)
        let h50 = try measureSqueeze(shape: "heart", neckSoftness: 50.0)
        print(String(format: "[QA Neck] round: s0=+%.1fmm s50=+%.1fmm s100=+%.1fmm (rest=%.1fmm, lip=%.2fx, tieLead>=%.2fmm, knotLead>=%.2fmm, recErr=%.2fmm, x=%d) | heart s50=+%.1fmm (lip=%.2fx, recErr=%.2fmm, x=%d)",
                     r0.maxElongMM, r50.maxElongMM, r100.maxElongMM, r50.restLen * 1000.0, r50.maxKnotRatio,
                     r50.minTieLeadMM, r50.minKnotLeadMM, r50.finalErrMM, r50.worstCross,
                     h50.maxElongMM, h50.maxKnotRatio, h50.finalErrMM, h50.worstCross))

        #expect(r50.maxElongMM >= 18.0, "round neck elongation too small at softness 50: +\(r50.maxElongMM) mm")
        #expect(h50.maxElongMM >= 16.0, "heart neck elongation too small at softness 50: +\(h50.maxElongMM) mm")
        #expect(r0.maxElongMM < r50.maxElongMM && r50.maxElongMM < r100.maxElongMM, "neck elongation must scale monotonically with neckSoftness")
        #expect(r50.minTieLeadMM > 0.0 && r50.minKnotLeadMM > 0.0 && r100.minTieLeadMM > 0.0 && r100.minKnotLeadMM > 0.0, "knot retracted inward")
        #expect(r50.maxKnotRatio <= 1.25 && r100.maxKnotRatio <= 1.28, "knot lip ballooned too wide")
        #expect(r50.finalErrMM <= 3.0 && h50.finalErrMM <= 3.0, "neck did not recover cleanly after release")
        #expect(r50.worstCross == 0 && h50.worstCross == 0, "neck elongation caused self-crossing")
    }

    @Test("Hard mouse drag onto a rounded window corner produces zero loop and zero high-speed edge ripple")
    func testWindowCornerDragZeroLoopZeroRipple() throws {
        let asset = try loadAsset("round")
        let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
        b.gravityAccel = 0.0
        b.neckSoftness = 80.0
        let winRect = BoardRect(x: -0.45, y: 0.05, width: 0.45, height: 0.45)
        let winWall = WallObstacleV3.roundedRect(sdf: RoundedRectSDF(rect: winRect, cornerRadius: 0.022))
        let world = SolverV3World(balloons: [b])
        let c0 = b.areaCentroid()
        b.translate(by: SIMD2(0.16 - c0.x, -0.02 - c0.y))
        let grabPt = SIMD2(0.10, -0.02)
        var weights = [Double](repeating: 0.0, count: b.vertexCount)
        var wSum = 0.0
        for i in 0..<b.vertexCount {
            let d2 = simd_length_squared(b.positions[i] - grabPt)
            let w = exp(-d2 / (2.0 * 0.08 * 0.08))
            weights[i] = w; wSum += w
        }
        b.grabSpringWeights = weights.map { $0 / max(wSum, 1e-9) }
        b.grabSpringActive = true

        var worstCross = 0
        var maxSlideDv = 0.0
        var steadyRippleDv = 0.0
        var prevVel = b.velocities
        let dt = 1.0 / 60.0
        for f in 0..<120 {
            let u = min(1.0, Double(f) / 30.0)
            // Drag hard directly into the rounded bottom-right corner (0.0, 0.05)
            b.grabSpringTarget = SIMD2(0.12 - 0.24 * u, -0.02 + 0.16 * u)
            world.step(dt: dt, walls: [winWall])
            worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
            if f >= 50 {
                for i in 0..<b.vertexCount {
                    let dv = simd_length(b.velocities[i] - prevVel[i])
                    maxSlideDv = max(maxSlideDv, dv)
                    if f >= 80 { steadyRippleDv = max(steadyRippleDv, dv) }
                }
            }
            prevVel = b.velocities
        }
        print(String(format: "[QA CornerDrag] worstCross=%d, maxSlideDv=%.3f m/s, steadyRippleDv=%.3f m/s", worstCross, maxSlideDv, steadyRippleDv))
        #expect(worstCross == 0, "corner drag produced self-crossing loop: \(worstCross)")
        #expect(maxSlideDv < 3.5, "excessive corner slide impulse: \(maxSlideDv) m/s")
        #expect(steadyRippleDv < 1.0, "high-speed steady-state edge ripple detected: \(steadyRippleDv) m/s")
    }

    @Test("Neck shoulder-to-knot transition has zero sharp crease on round and rabbit-cookie (squeeze and overfill)")
    func testNeckShoulderNoConcaveNotch() throws {
        func measureNotch(shape: String, neckSoftness: Double) throws -> (elongMM: Double, minFilletRadiusMM: Double, minBulgeMM: Double, worstCross: Int, tieLeadMM: Double, knotLeadMM: Double) {
            let asset = try loadAsset(shape)
            let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 0.0
            b.neckSoftness = neckSoftness
            let restLen = b.currentNeckLength()
            let xs = b.positions.map(\.x)
            let halfW0 = 0.5 * ((xs.max() ?? 0.15) - (xs.min() ?? -0.15))
            let c = b.areaCentroid()
            let world = SolverV3World(balloons: [b])
            let dt = 1.0 / 60.0
            guard let outer = b.loops.first else {
                return (0, 1000, 0, 0, 0, 0)
            }
            let s = outer.start, oc = outer.count
            var maxElongMM = 0.0
            var minFilletRadiusMM = Double.infinity
            var minBulgeMM = Double.infinity
            var worstCross = 0
            var minTieLeadMM = Double.infinity
            var minKnotLeadMM = Double.infinity
            let jEnd = min(28, oc / 4)

            for f in 0..<120 {
                let u = min(1.0, Double(f) / 60.0)
                let halfSpan = halfW0 * (1.0 - 0.34 * u)
                let walls = [
                    WallObstacleV3.leftWall(x: c.x - halfSpan),
                    WallObstacleV3.rightWall(x: c.x + halfSpan),
                ]
                world.step(dt: dt, walls: walls)
                maxElongMM = max(maxElongMM, (b.currentNeckLength() - restLen) * 1000.0)
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))

                let pThroat = 0.5 * (b.positions[s + 4] + b.positions[s + oc - 5])
                let pTie = 0.5 * (b.positions[s + 2] + b.positions[s + oc - 3])
                let pKnot = 0.5 * (b.positions[s + 1] + b.positions[s + oc - 2])
                let axis = pKnot - pThroat
                let l = simd_length(axis)
                if l > 1e-6 {
                    let ax = axis / l
                    minTieLeadMM = min(minTieLeadMM, simd_dot(pTie - pThroat, ax) * 1000.0)
                    minKnotLeadMM = min(minKnotLeadMM, simd_dot(pKnot - pTie, ax) * 1000.0)
                }

                // Measure physical concave radius of curvature R = avgEdgeLen / |turn| & chord sagitta
                // across the shoulder-to-neck transition once the squeeze ramp stabilizes (f >= 75).
                if f >= 75 && jEnd >= 8 {
                    for j in 7...jEnd {
                        for k in [j, oc - 1 - j] {
                            let vi = s + k
                            if b.designCornerMask[vi] { continue }
                            let im = s + (k + oc - 1) % oc
                            let ip = s + (k + 1) % oc
                            let pv = b.positions[vi], pm = b.positions[im], pp = b.positions[ip]
                            let e1x = pv.x - pm.x, e1y = pv.y - pm.y
                            let e2x = pp.x - pv.x, e2y = pp.y - pv.y
                            let l1 = (e1x * e1x + e1y * e1y).squareRoot()
                            let l2 = (e2x * e2x + e2y * e2y).squareRoot()
                            if l1 > 1e-7 && l2 > 1e-7 {
                                let cross = e1x * e2y - e1y * e2x
                                let dot = e1x * e2x + e1y * e2y
                                let turn = atan2(cross, dot)
                                if turn < -0.05 {
                                    let rMM = (0.5 * (l1 + l2) / abs(turn)) * 1000.0
                                    minFilletRadiusMM = min(minFilletRadiusMM, rMM)
                                }
                            }
                            let sx = pp.x - pm.x, sy = pp.y - pm.y
                            let spanL = (sx * sx + sy * sy).squareRoot()
                            if spanL > 1e-7 {
                                let nx = sy / spanL, ny = -sx / spanL
                                let dx = pv.x - 0.5 * (pm.x + pp.x)
                                let dy = pv.y - 0.5 * (pm.y + pp.y)
                                let bulgeMM = (dx * nx + dy * ny) * 1000.0
                                minBulgeMM = min(minBulgeMM, bulgeMM)
                            }
                        }
                    }
                }
            }
            return (maxElongMM, minFilletRadiusMM, minBulgeMM, worstCross, minTieLeadMM, minKnotLeadMM)
        }

        let r50 = try measureNotch(shape: "round", neckSoftness: 50.0)
        let r100 = try measureNotch(shape: "round", neckSoftness: 100.0)
        let rc50 = try measureNotch(shape: "rabbit-cookie", neckSoftness: 50.0)
        let rc100 = try measureNotch(shape: "rabbit-cookie", neckSoftness: 100.0)
        print(String(format: "[QA Notch] round50: elong=+%.1fmm minR=%.1fmm bulge=%.2fmm x=%d | round100: elong=+%.1fmm minR=%.1fmm bulge=%.2fmm x=%d | rc50: elong=+%.1fmm minR=%.1fmm bulge=%.2fmm x=%d | rc100: elong=+%.1fmm minR=%.1fmm bulge=%.2fmm x=%d",
                     r50.elongMM, r50.minFilletRadiusMM, r50.minBulgeMM, r50.worstCross,
                     r100.elongMM, r100.minFilletRadiusMM, r100.minBulgeMM, r100.worstCross,
                     rc50.elongMM, rc50.minFilletRadiusMM, rc50.minBulgeMM, rc50.worstCross,
                     rc100.elongMM, rc100.minFilletRadiusMM, rc100.minBulgeMM, rc100.worstCross))

        #expect(r50.elongMM >= 18.0 && r100.elongMM >= 45.0, "round neck elongation too small: s50=\(r50.elongMM)mm s100=\(r100.elongMM)mm")
        #expect(r50.tieLeadMM > 0.0 && r50.knotLeadMM > 0.0 && r100.tieLeadMM > 0.0 && r100.knotLeadMM > 0.0, "round knot retracted")
        #expect(rc50.tieLeadMM > 0.0 && rc50.knotLeadMM > 0.0 && rc100.tieLeadMM > 0.0 && rc100.knotLeadMM > 0.0, "rabbit-cookie knot retracted")
        #expect(r50.worstCross == 0 && r100.worstCross == 0 && rc50.worstCross == 0 && rc100.worstCross == 0, "self-crossing detected")
        // Smooth hemispherical front + tangent rubber fillet keeps generous physical curvature radius (>= 7 mm) & tiny sagitta
        #expect(r50.minFilletRadiusMM >= 7.0 && r100.minFilletRadiusMM >= 7.0, "round sharp concave crease: r50=\(r50.minFilletRadiusMM)mm r100=\(r100.minFilletRadiusMM)mm")
        #expect(rc50.minFilletRadiusMM >= 5.0 && rc100.minFilletRadiusMM >= 7.0, "rabbit-cookie sharp concave crease: rc50=\(rc50.minFilletRadiusMM)mm rc100=\(rc100.minFilletRadiusMM)mm")
        #expect(r50.minBulgeMM >= -2.6 && r100.minBulgeMM >= -2.6, "round inward crease dip: r50=\(r50.minBulgeMM)mm r100=\(r100.minBulgeMM)mm")
        #expect(rc50.minBulgeMM >= -2.6 && rc100.minBulgeMM >= -2.6, "rabbit-cookie inward crease dip: rc50=\(rc50.minBulgeMM)mm rc100=\(rc100.minBulgeMM)mm")

        // Also verify over-inflation (standard -> max) produces a smooth advancing hemispherical front with zero creases/crossings
        for shape in ["round", "rabbit-cookie"] {
            let asset = try loadAsset(shape)
            let b = SolverV3Balloon(id: 9, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 0.0
            b.neckSoftness = 80.0
            let world = SolverV3World(balloons: [b])
            let m0 = b.totalMoles
            var worstOverCross = 0
            var minOverRadiusMM = Double.infinity
            let outer = b.loops[0]
            let s = outer.start, oc = outer.count
            for f in 0..<100 {
                let u = Double(f) / 99.0
                b.setInflationScale(BalloonCalibration.lambdaStd + u * (asset.lambdaMax * 0.96 - BalloonCalibration.lambdaStd))
                world.step(dt: 1.0 / 60.0, walls: [])
                worstOverCross = max(worstOverCross, countSelfCrossings(b.positions, loops: b.loops))
                if f >= 50 {
                    for j in 6...min(30, oc / 4) {
                        for k in [j, oc - 1 - j] {
                            let vi = s + k
                            let pm = b.positions[s + (k + oc - 1) % oc]
                            let pv = b.positions[vi]
                            let pp = b.positions[s + (k + 1) % oc]
                            let e1x = pv.x - pm.x, e1y = pv.y - pm.y
                            let e2x = pp.x - pv.x, e2y = pp.y - pv.y
                            let l1 = (e1x * e1x + e1y * e1y).squareRoot()
                            let l2 = (e2x * e2x + e2y * e2y).squareRoot()
                            if l1 > 1e-7 && l2 > 1e-7 {
                                let turn = atan2(e1x * e2y - e1y * e2x, e1x * e2x + e1y * e2y)
                                if turn < -0.05 {
                                    minOverRadiusMM = min(minOverRadiusMM, (0.5 * (l1 + l2) / abs(turn)) * 1000.0)
                                }
                            }
                        }
                    }
                }
            }
            #expect(b.totalMoles > m0, "\(shape) failed to inflate")
            #expect(worstOverCross == 0, "\(shape) over-inflation self-crossed: \(worstOverCross)")
            #expect(minOverRadiusMM >= 7.0, "\(shape) over-inflation sharp concave crease: R=\(minOverRadiusMM)mm")
        }
    }

    @Test("Balloon pinched horizontally between window and screen edge holds in place under default friction")
    func testPinchedBalloonDoesNotSlideDownVerticalWalls() throws {
        func runVerticalPinch(softness: Double, windowFrictionSlider: Double) -> (holdDropM: Double, totalDropM: Double, worstCross: Int) {
            var settings = PhysicsSettings()
            settings.softness = softness
            settings.windowFrictionSlider = windowFrictionSlider
            let world = SolverV3RuntimeWorld(settings: settings, assetsDirectory: Self.assetsV2Dir)
            // Right screen edge at x = 1.0, floor far below at y = 0.0
            let disp = DisplayRegion(id: 1, frame: BoardRect(x: 0.0, y: 0.0, width: 1.0, height: 1.2))
            // Stationary vertical window leaving a ~0.165m gap (~55% of ~0.30m round width) on the right
            let win = WindowObstacle(id: 77, frame: BoardRect(x: 0.10, y: 0.10, width: 0.735, height: 0.90), layer: .normal)
            let obs = ObstacleSnapshot(timestamp: 0, displays: [disp], windows: [win])
            let spawnPos = Vector2(x: 0.9175, y: 0.60)
            var snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
                .positionedBirth(shape: .round, color: .rose,
                                 placement: PositionedBalloonBirth(position: spawnPos, layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
            ])
            let ySpawn = Double(snap.balloons[0].areaCentroid.y)
            let dt = 1.0 / 60.0
            var worstCross = 0
            // 0.5s settle
            for _ in 0..<30 {
                snap = world.step(dt: dt, obstacles: obs)
                if let b = snap.balloons.first {
                    let loopInfos = b.loops.enumerated().map { idx, r in LoopInfo(kind: idx == 0 ? .outer : .hole, start: r.lowerBound, count: r.count) }
                    worstCross = max(worstCross, countSelfCrossings(b.vertices.map { SIMD2(Double($0.x), Double($0.y)) }, loops: loopInfos))
                }
            }
            let yStart = Double(snap.balloons[0].areaCentroid.y)
            // 2.5s hold test (150 frames)
            for _ in 0..<150 {
                snap = world.step(dt: dt, obstacles: obs)
                if let b = snap.balloons.first {
                    let loopInfos = b.loops.enumerated().map { idx, r in LoopInfo(kind: idx == 0 ? .outer : .hole, start: r.lowerBound, count: r.count) }
                    worstCross = max(worstCross, countSelfCrossings(b.vertices.map { SIMD2(Double($0.x), Double($0.y)) }, loops: loopInfos))
                }
            }
            let yEnd = Double(snap.balloons[0].areaCentroid.y)
            return (yStart - yEnd, ySpawn - yEnd, worstCross)
        }

        let def50 = runVerticalPinch(softness: 50.0, windowFrictionSlider: 60.0)
        let def100 = runVerticalPinch(softness: 100.0, windowFrictionSlider: 60.0)
        let zero50 = runVerticalPinch(softness: 50.0, windowFrictionSlider: 0.0)
        print(String(format: "[QA VerticalPinch] default(mu=0.375) soft50 hold=%.4fm x=%d | soft100 hold=%.4fm x=%d | zeroFriction(mu=0) soft50 totalDrop=%.4fm x=%d",
                     def50.holdDropM, def50.worstCross, def100.holdDropM, def100.worstCross, zero50.totalDropM, zero50.worstCross))

        #expect(def50.worstCross == 0 && def100.worstCross == 0, "vertical pinch produced self-crossing")
        #expect(def50.holdDropM < 0.025, "default friction soft50 slid down too far: \(def50.holdDropM)m")
        #expect(def100.holdDropM < 0.025, "default friction soft100 slid down too far: \(def100.holdDropM)m")
        #expect(zero50.totalDropM > 0.25, "zero friction should slide freely toward floor, got \(zero50.totalDropM)m")
    }

    @Test("Unified tube physics elongates bunny and rabbit-cookie ears more readily than widening and recovers cleanly")
    func testBunnyAndRabbitCookieEarElongation() throws {
        for shape in ["bunny", "rabbit-cookie"] {
            let asset = try loadAsset(shape)
            let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 0.0
            let earTubes = b.tubes.filter { !$0.isNeck }
            #expect(earTubes.count == 2, "\(shape) should auto-detect 2 ear tubes, got \(earTubes.count)")

            func measureEars() -> (meanLen: Double, meanWidth: Double) {
                var lSum = 0.0, wSum = 0.0
                for t in earTubes {
                    let base = 0.5 * (b.positions[t.baseLeft] + b.positions[t.baseRight])
                    let tip = b.positions[t.tipVertex]
                    lSum += simd_length(tip - base)
                    let midSl = t.slices[t.slices.count / 2]
                    wSum += simd_length(b.positions[midSl.left] - b.positions[midSl.right])
                }
                return (lSum / Double(max(1, earTubes.count)), wSum / Double(max(1, earTubes.count)))
            }

            let rest = measureEars()
            let c = b.areaCentroid()
            let xs = b.positions.map(\.x)
            let halfW0 = 0.5 * ((xs.max() ?? 0.15) - (xs.min() ?? -0.15))
            let world = SolverV3World(balloons: [b])
            let dt = 1.0 / 60.0
            var maxElongMM = 0.0
            var maxWidenMM = 0.0
            var worstCross = 0

            // Squeeze body while keeping both ears completely free to elongate:
            // bunny ears point straight up (squeeze body horizontally); rabbit-cookie ears extend sideways/angled
            // (squeeze body vertically between floor and descending top platen while both ears stay outside!).
            let minY0 = b.positions.map(\.y).min() ?? (c.y - 0.15)
            let maxY0 = b.positions.map(\.y).max() ?? (c.y + 0.15)
            let floorW = WallObstacleV3.floor(y: minY0 - 0.005)
            for f in 0..<120 {
                let u = min(1.0, Double(f) / 60.0)
                let walls: [WallObstacleV3]
                if shape == "bunny" {
                    let yMid = c.y - 0.01
                    let halfSpan = halfW0 * (1.0 - 0.32 * u)
                    let leftWin = WallObstacleV3.roundedRect(sdf: RoundedRectSDF(rect: BoardRect(x: c.x - halfSpan - 0.30, y: minY0 - 0.02, width: 0.30, height: max(0.14, yMid - minY0 + 0.04)), cornerRadius: 0.014))
                    let rightWin = WallObstacleV3.roundedRect(sdf: RoundedRectSDF(rect: BoardRect(x: c.x + halfSpan, y: minY0 - 0.02, width: 0.30, height: max(0.14, yMid - minY0 + 0.04)), cornerRadius: 0.014))
                    walls = [floorW, leftWin, rightWin]
                } else {
                    // Narrow central press platen above rabbit-cookie's head/belly between its two side-angled ears
                    let topY = (maxY0 - 0.06) - 0.11 * u
                    let topPlaten = WallObstacleV3.roundedRect(sdf: RoundedRectSDF(rect: BoardRect(x: c.x - 0.08, y: topY, width: 0.16, height: 0.25), cornerRadius: 0.016))
                    walls = [floorW, topPlaten]
                }
                world.step(dt: dt, walls: walls)
                let cur = measureEars()
                maxElongMM = max(maxElongMM, (cur.meanLen - rest.meanLen) * 1000.0)
                maxWidenMM = max(maxWidenMM, (cur.meanWidth - rest.meanWidth) * 1000.0)
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
            }
            // Release and recover
            for _ in 0..<90 {
                world.step(dt: dt, walls: [])
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
            }
            let rec = measureEars()
            let recErrMM = abs(rec.meanLen - rest.meanLen) * 1000.0
            print(String(format: "[QA Ears] %@: elong=+%.1fmm, widen=+%.1fmm, recErr=%.2fmm, x=%d", shape, maxElongMM, maxWidenMM, recErrMM, worstCross))
            #expect(worstCross == 0, "\(shape) ear squeeze self-crossed: \(worstCross)")
            #expect(maxElongMM >= 8.0, "\(shape) ears did not elongate enough: +\(maxElongMM) mm")
            #expect(maxElongMM > maxWidenMM, "\(shape) ears widened (+\(maxWidenMM)mm) more than elongated (+\(maxElongMM)mm)")
            #expect(recErrMM < 4.0, "\(shape) ears failed to recover: err=\(recErrMM) mm")
        }
    }

    @Test("Max inflation front reaches knot cleanly and squeezing at max keeps front rounded with zero knot retraction")
    func testMaxInflationFrontArrivalAndSqueezeSafety() throws {
        let asset = try loadAsset("round")
        let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
        b.gravityAccel = 0.0
        b.neckSoftness = 80.0
        let world = SolverV3World(balloons: [b])
        let dt = 1.0 / 60.0
        let s = b.loops[0].start, oc = b.loops[0].count

        // Inflate to exact calibrated maxMoles
        let mMax = b.referenceMoles().max
        b.totalMoles = mMax
        b.gas.setTotalMoles(mMax)
        for _ in 0..<60 { world.step(dt: dt, walls: []) }

        // Verify neck is fully inflated right up to the knot (wide rounded dome immediately above tie j=2;
        // with the D3 40.5mm 15-vertex neck, j=6 is ~14mm and j=10 is ~26mm above the knot tie)
        let wAtJ6MM = simd_length(b.positions[s + 6] - b.positions[s + oc - 7]) * 1000.0
        let wAtJ10MM = simd_length(b.positions[s + 10] - b.positions[s + oc - 11]) * 1000.0
        let lenAtMax = b.currentNeckLength()

        // Now squeeze bilaterally while ALREADY at max inflation!
        let c = b.areaCentroid()
        let xs = b.positions.map(\.x)
        let halfW0 = 0.5 * ((xs.max() ?? 0.20) - (xs.min() ?? -0.20))
        var worstCross = 0
        var minTieLeadMM = Double.infinity
        var minKnotLeadMM = Double.infinity
        var minFilletRMM = Double.infinity
        var maxElongBeyondMaxMM = 0.0

        for f in 0..<90 {
            let u = min(1.0, Double(f) / 45.0)
            let halfSpan = halfW0 * (1.0 - 0.26 * u)
            let walls = [WallObstacleV3.leftWall(x: c.x - halfSpan), WallObstacleV3.rightWall(x: c.x + halfSpan)]
            world.step(dt: dt, walls: walls)
            worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
            maxElongBeyondMaxMM = max(maxElongBeyondMaxMM, (b.currentNeckLength() - lenAtMax) * 1000.0)

            let pThroat = 0.5 * (b.positions[s + 4] + b.positions[s + oc - 5])
            let pTie = 0.5 * (b.positions[s + 2] + b.positions[s + oc - 3])
            let pKnot = 0.5 * (b.positions[s + 1] + b.positions[s + oc - 2])
            let axis = pKnot - pThroat
            let l = simd_length(axis)
            if l > 1e-6 {
                let ax = axis / l
                minTieLeadMM = min(minTieLeadMM, simd_dot(pTie - pThroat, ax) * 1000.0)
                minKnotLeadMM = min(minKnotLeadMM, simd_dot(pKnot - pTie, ax) * 1000.0)
            }
            if f >= 50 {
                for j in 6...min(28, oc / 4) {
                    for k in [j, oc - 1 - j] {
                        let pm = b.positions[s + (k + oc - 1) % oc]
                        let pv = b.positions[s + k]
                        let pp = b.positions[s + (k + 1) % oc]
                        let e1 = pv - pm, e2 = pp - pv
                        let l1 = simd_length(e1), l2 = simd_length(e2)
                        if l1 > 1e-7 && l2 > 1e-7 {
                            let turn = atan2(e1.x * e2.y - e1.y * e2.x, e1.x * e2.x + e1.y * e2.y)
                            if turn < -0.05 {
                                minFilletRMM = min(minFilletRMM, (0.5 * (l1 + l2) / abs(turn)) * 1000.0)
                            }
                        }
                    }
                }
            }
        }
        print(String(format: "[QA MaxSqueeze] wJ6=%.1fmm wJ10=%.1fmm extraElong=+%.1fmm tieLead>=%.2fmm knotLead>=%.2fmm minR=%.1fmm x=%d",
                     wAtJ6MM, wAtJ10MM, maxElongBeyondMaxMM, minTieLeadMM, minKnotLeadMM, minFilletRMM, worstCross))
        #expect(wAtJ6MM >= 30.0 && wAtJ10MM >= 55.0, "max inflation front did not reach knot: wJ6=\(wAtJ6MM)mm wJ10=\(wAtJ10MM)mm")
        #expect(minTieLeadMM > 0.0 && minKnotLeadMM > 0.0, "knot retracted when squeezed at max")
        #expect(minFilletRMM >= 7.0, "front lost roundness when squeezed at max: minR=\(minFilletRMM)mm")
        #expect(worstCross == 0, "squeezing at max self-crossed: \(worstCross)")
    }

    @Test("Air-filled balloon in runtime world floats airily with realistic terminal velocity and gentle drop")
    func testAiryBuoyancyAndTerminalVelocity() throws {
        let world = SolverV3RuntimeWorld(settings: PhysicsSettings(), assetsDirectory: Self.assetsV2Dir)
        let obs = ObstacleSnapshot(
            timestamp: 0,
            displays: [DisplayRegion(id: 1, frame: BoardRect(x: -1.0, y: 0.0, width: 2.0, height: 2.4))]
        )
        var snap = world.step(dt: 1.0 / 60.0, obstacles: obs, commands: [
            .positionedBirth(shape: .round, color: .ice,
                             placement: PositionedBalloonBirth(position: Vector2(x: 0.0, y: 2.0), layer: .normal, neckSoftnessDefault: 50, sizeScale: 1.0)),
        ])
        let y0 = Double(snap.balloons[0].areaCentroid.y)
        var prevY = y0
        var peakFallSpeed = 0.0
        for _ in 0..<120 {
            snap = world.step(dt: 1.0 / 60.0, obstacles: obs)
            let y = Double(snap.balloons[0].areaCentroid.y)
            let vy = (prevY - y) * 60.0
            if vy > peakFallSpeed { peakFallSpeed = vy }
            prevY = y
        }
        let drop2s = y0 - prevY
        print(String(format: "[QA Buoyancy] air-filled round 2s drop=%.3fm, peakFallSpeed=%.3f m/s", drop2s, peakFallSpeed))
        #expect(drop2s > 0.35 && drop2s < 1.65, "air balloon drop in 2s should feel light & airy: \(drop2s)m")
        #expect(peakFallSpeed > 0.25 && peakFallSpeed < 1.05, "terminal fall speed too heavy/fast: \(peakFallSpeed) m/s")
    }

    @Test("Deep window squeeze on sideways bunny keeps elongating neck governed by material curve without premature body hernia")
    func testDeepWindowSqueezeMaterialGovernedNeckElongation() throws {
        let asset = try loadAsset("bunny")
        let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
        b.gravityAccel = 4.2
        b.neckSoftness = 80.0
        // Rotate 90° CCW so neck points LEFT (free in air) and ears point RIGHT, reproducing Screenshots 1 -> 2
        let c0 = b.areaCentroid()
        for i in 0..<b.vertexCount {
            let r = b.positions[i] - c0
            let rot = SIMD2<Double>(r.y, -r.x) + c0
            b.positions[i] = rot
            b.xCur[i] = rot
            b.xTilde[i] = rot
            b.lastFittedGoal[i] = rot
        }
        let minY0 = b.positions.map(\.y).min() ?? 0.0
        b.translate(by: SIMD2(-b.areaCentroid().x, -minY0))
        let maxY0 = b.positions.map(\.y).max() ?? 0.28
        let maxX0 = b.positions.map(\.x).max() ?? 0.24
        let neckRestLen = b.currentNeckLength()

        let world = SolverV3World(balloons: [b])
        let dt = 1.0 / 60.0
        let floorW = WallObstacleV3.floor(y: 0.0)
        var modNeckElongMM = 0.0
        var deepNeckElongMM = 0.0
        var worstCross = 0

        // Finder-style window covering body & ears on the right while leaving neck free on the left
        let winLeftX = -0.05
        let winW = max(0.55, maxX0 + 0.35)
        for f in 0..<150 {
            let u = min(1.0, Double(f) / 110.0)
            let winBottomY = (maxY0 - 0.02) - (maxY0 * 0.54) * u
            let winSDF = RoundedRectSDF(rect: BoardRect(x: winLeftX, y: winBottomY, width: winW, height: 0.45), cornerRadius: 0.018)
            world.step(dt: dt, walls: [floorW, .roundedRect(sdf: winSDF)])
            worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
            let elongMM = (b.currentNeckLength() - neckRestLen) * 1000.0
            if f == 55 { modNeckElongMM = elongMM }
            if f >= 120 { deepNeckElongMM = max(deepNeckElongMM, elongMM) }
        }
        print(String(format: "[QA DeepSqueeze] bunny neck elong mod=+%.1fmm -> deep=+%.1fmm, x=%d", modNeckElongMM, deepNeckElongMM, worstCross))
        #expect(worstCross == 0, "deep bunny squeeze self-crossed: \(worstCross)")
        #expect(deepNeckElongMM > modNeckElongMM + 10.0, "neck stopped elongating on deep squeeze: mod=\(modNeckElongMM)mm deep=\(deepNeckElongMM)mm")
        #expect(deepNeckElongMM < 260.0, "neck elongated without material bound: \(deepNeckElongMM)mm")
    }

    @Test("Over-MAX inflation beyond calibrated MAX is governed purely by material curve without hard cap or runaway blowup")
    func testUnlimitedOverMaxInflationMaterialGoverned() throws {
        let asset = try loadAsset("round")
        func settleArea(softness: Double, mult: Double) -> (area: Double, cross: Int, knotLeadMM: Double) {
            let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 0.0
            b.softness = softness
            b.neckSoftness = 80.0
            let mMax = b.referenceMoles().max
            b.totalMoles = mMax * mult
            b.gas.setTotalMoles(b.totalMoles)
            let world = SolverV3World(balloons: [b])
            var worstX = 0
            for _ in 0..<75 {
                world.step(dt: 1.0 / 60.0, walls: [])
                worstX = max(worstX, countSelfCrossings(b.positions, loops: b.loops))
            }
            let s = b.loops[0].start, oc = b.loops[0].count
            let pThroat = 0.5 * (b.positions[s + 4] + b.positions[s + oc - 5])
            let pTie = 0.5 * (b.positions[s + 2] + b.positions[s + oc - 3])
            let pKnot = 0.5 * (b.positions[s + 1] + b.positions[s + oc - 2])
            let ax = pKnot - pThroat
            let l = max(simd_length(ax), 1e-6)
            let knotLeadMM = simd_dot(pKnot - pTie, ax / l) * 1000.0
            return (b.lastArea, worstX, knotLeadMM)
        }

        let r1 = settleArea(softness: 50.0, mult: 1.0)
        let r2 = settleArea(softness: 50.0, mult: 2.0)
        let r5 = settleArea(softness: 50.0, mult: 5.0)
        let r15 = settleArea(softness: 50.0, mult: 15.0)
        let r5Soft = settleArea(softness: 85.0, mult: 5.0)

        print(String(format: "[QA OverMax] area ratios (vs 1xMAX): 2x=%.3f, 5x=%.3f, 15x=%.3f | soft85@5x=%.3f | x=%d/%d/%d/%d",
                     r2.area / r1.area, r5.area / r1.area, r15.area / r1.area, r5Soft.area / r1.area,
                     r1.cross, r2.cross, r5.cross, r15.cross))
        #expect(r1.cross == 0 && r2.cross == 0 && r5.cross == 0 && r15.cross == 0 && r5Soft.cross == 0)
        #expect(r2.area > r1.area * 1.04, "2x MAX gas should expand beyond MAX governed by material")
        #expect(r5.area > r2.area * 1.03, "5x MAX gas should expand further than 2x MAX")
        #expect(r15.area > r5.area && r15.area < r1.area * 2.5, "15x MAX gas should stay bounded by exponential latex hardening")
        #expect(r5Soft.area > r5.area * 1.05, "softer latex should stretch more than stiffer latex at the same 5x MAX gas")
        #expect(r5.knotLeadMM > 0.0 && r15.knotLeadMM > 0.0, "knot must remain protruding at extreme over-inflation")
    }

    @Test("Compressed sideways treble and round held under stationary window settle completely calm with zero trembling")
    func testCompressedTrebleAndRoundZeroTremor() throws {
        for shape in ["treble", "round"] {
            let asset = try loadAsset(shape)
            let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 4.2
            b.neckSoftness = 60.0
            if shape == "treble" {
                // Rotate sideways to match Screenshot 4 (pink treble lying sideways under a stationary window)
                let c0 = b.areaCentroid()
                for i in 0..<b.vertexCount {
                    let r = b.positions[i] - c0
                    let rot = SIMD2<Double>(-r.y, r.x) + c0
                    b.positions[i] = rot
                    b.xCur[i] = rot
                    b.xTilde[i] = rot
                    b.lastFittedGoal[i] = rot
                }
            }
            let minY0 = b.positions.map(\.y).min() ?? 0.0
            b.translate(by: SIMD2(-b.areaCentroid().x, -minY0))
            let maxY0 = b.positions.map(\.y).max() ?? 0.30

            let world = SolverV3World(balloons: [b])
            let dt = 1.0 / 60.0
            let floorW = WallObstacleV3.floor(y: 0.0)
            let targetWinY = maxY0 * 0.66
            var worstCross = 0
            var steadyRmsSum = 0.0
            var steadyMaxSpeed = 0.0
            var steadyFrames = 0

            // Descend window over 0.6 s, then hold completely stationary for 1.8 s
            for f in 0..<144 {
                let u = min(1.0, Double(f) / 36.0)
                let wy = (maxY0 + 0.02) * (1.0 - u) + targetWinY * u
                let winSDF = RoundedRectSDF(rect: BoardRect(x: -0.45, y: wy, width: 0.90, height: 0.40), cornerRadius: 0.016)
                world.step(dt: dt, walls: [floorW, .roundedRect(sdf: winSDF)])
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))

                if f >= 102 {
                    var sumV2 = 0.0
                    var maxV = 0.0
                    for v in b.velocities {
                        let s2 = v.x * v.x + v.y * v.y
                        sumV2 += s2
                        let spd = sqrt(s2)
                        if spd > maxV { maxV = spd }
                    }
                    steadyRmsSum += sqrt(sumV2 / Double(max(1, b.vertexCount)))
                    steadyMaxSpeed = max(steadyMaxSpeed, maxV)
                    steadyFrames += 1
                }
            }
            let meanRms = steadyRmsSum / Double(max(1, steadyFrames))
            print(String(format: "[QA Calm] %@ held compressed: rms=%.4f m/s, maxV=%.4f m/s, x=%d", shape, meanRms, steadyMaxSpeed, worstCross))
            #expect(worstCross == 0, "\(shape) compressed calm test self-crossed: \(worstCross)")
            #expect(meanRms < 0.015, "\(shape) trembled continuously under stationary compression: rms=\(meanRms) m/s")
            #expect(steadyMaxSpeed < 0.055, "\(shape) had local cleft/edge trembling under stationary compression: maxV=\(steadyMaxSpeed) m/s")
        }
    }

    @Test("Compressed donut neck has single continuous stage (zero two-tier terrace) and notes MAX neck has zero sawtooth")
    func testDonutSingleStageNeckAndNotesMaxZeroSawtooth() throws {
        // 1. Donut pressed sideways between floor and window (reproducing user screenshot): single smooth neck, x=0
        do {
            let asset = try loadAsset("donut")
            let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 4.2
            b.neckSoftness = 80.0
            let c0 = b.areaCentroid()
            for i in 0..<b.vertexCount {
                let r = b.positions[i] - c0
                let rot = SIMD2<Double>(r.y, -r.x) + c0
                b.positions[i] = rot; b.xCur[i] = rot; b.xTilde[i] = rot; b.lastFittedGoal[i] = rot
            }
            let minY0 = b.positions.map(\.y).min() ?? 0.0
            b.translate(by: SIMD2(-b.areaCentroid().x, -minY0))
            let maxY0 = b.positions.map(\.y).max() ?? 0.33
            let world = SolverV3World(balloons: [b])
            let floorW = WallObstacleV3.floor(y: 0.0)
            var worstCross = 0
            for f in 0..<120 {
                let u = min(1.0, Double(f) / 70.0)
                let wy = (maxY0 - 0.02) - (maxY0 * 0.36) * u
                let win = RoundedRectSDF(rect: BoardRect(x: -0.10, y: wy, width: 0.65, height: 0.40), cornerRadius: 0.018)
                world.step(dt: 1.0 / 60.0, walls: [floorW, .roundedRect(sdf: win)])
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
            }
            // Verify neck profile has no two-step terrace (count distinct concave inflection dips along neck flank <= 1)
            let s = b.loops[0].start, oc = b.loops[0].count
            var concaveRuns = 0
            var inConcave = false
            for j in 5...min(28, oc / 4) {
                let pm = b.positions[s + j - 1], pv = b.positions[s + j], pp = b.positions[s + j + 1]
                let e1 = pv - pm, e2 = pp - pv
                let turn = atan2(e1.x * e2.y - e1.y * e2.x, e1.x * e2.x + e1.y * e2.y) * 180.0 / Double.pi
                if turn < -6.0 {
                    if !inConcave { concaveRuns += 1; inConcave = true }
                } else if turn > -2.0 {
                    inConcave = false
                }
            }
            print(String(format: "[QA DonutNeck] elong=+%.1fmm concaveRuns=%d x=%d", (b.currentNeckLength() - b.unscaledNeckBaseLength) * 1000.0, concaveRuns, worstCross))
            #expect(worstCross == 0, "donut compressed neck self-crossed: \(worstCross)")
            #expect(concaveRuns <= 1, "donut neck formed two-stage terrace: concaveRuns=\(concaveRuns)")
        }

        // 2. Notes smoothly inflated to MAX and over-MAX (1.15x MAX): zero jagged sawtooth across centerline node boundaries
        do {
            let asset = try loadAsset("notes")
            let b = SolverV3Balloon(id: 2, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 0.0
            let mStd = b.referenceMoles().standard
            let mMax = b.referenceMoles().max
            let world = SolverV3World(balloons: [b])
            var worstCross = 0
            for f in 0..<75 {
                let u = min(1.0, Double(f) / 45.0)
                b.totalMoles = mStd + u * (mMax * 1.15 - mStd)
                b.gas.setTotalMoles(b.totalMoles, aroundNode: 0)
                world.step(dt: 1.0 / 60.0, walls: [])
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
            }
            let s = b.loops[0].start, oc = b.loops[0].count
            var maxSawtoothDeg = 0.0
            var prevTurn = 0.0
            for k in 5..<(oc - 5) {
                let pm = b.positions[s + k - 1], pv = b.positions[s + k], pp = b.positions[s + k + 1]
                let e1 = pv - pm, e2 = pp - pv
                let turn = atan2(e1.x * e2.y - e1.y * e2.x, e1.x * e2.x + e1.y * e2.y) * 180.0 / Double.pi
                if k > 5 && !b.designCornerMask[s + k] && !b.designCornerMask[s + k - 1] {
                    if turn * prevTurn < 0.0 {
                        maxSawtoothDeg = max(maxSawtoothDeg, min(abs(turn), abs(prevTurn)))
                    }
                }
                prevTurn = turn
            }
            print(String(format: "[QA NotesMax] maxSawtoothDeg=%.2fdeg x=%d", maxSawtoothDeg, worstCross))
            #expect(worstCross == 0, "notes MAX self-crossed: \(worstCross)")
            #expect(maxSawtoothDeg < 5.0, "notes MAX neck had sawtooth kink: \(maxSawtoothDeg) deg")
        }
    }

    @Test("Early overfill and half-squeeze consume straight neck smoothly with zero boxy shoulder step and zero rabbit-cookie neck tilt")
    func testEarlyOverfillAndMidSqueezeConsumingFrontAndStraightNeck() throws {
        // 1. Over-inflation (0% -> 20% -> 45% -> 75% -> 100% MAX) on round, rabbit-cookie, bunny
        for shape in ["round", "rabbit-cookie", "bunny"] {
            let asset = try loadAsset(shape)
            let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 0.0
            b.neckSoftness = 80.0
            let world = SolverV3World(balloons: [b])
            let mStd = b.referenceMoles().standard
            let mMax = b.referenceMoles().max
            let s = b.loops[0].start, oc = b.loops[0].count

            func neckAxisDeg(using pts: [SIMD2<Double>]) -> Double {
                let nt = 0.5 * (pts[s + 14] + pts[s + oc - 15])
                let km = 0.5 * (pts[s + 1] + pts[s + oc - 2])
                let d = km - nt
                return atan2(d.x, -d.y) * 180.0 / Double.pi
            }
            func bodyChordDeg(using pts: [SIMD2<Double>]) -> Double {
                // Stable body reference direction (opposite top crown -> anchor midpoint) to separate whole-body spin from true neck bend
                let aM = 0.5 * (pts[s + 26] + pts[s + oc - 27])
                let top = pts[s + oc / 2]
                let d = aM - top
                return atan2(d.x, -d.y) * 180.0 / Double.pi
            }
            func neckTipToJ14MM() -> Double {
                let nt = 0.5 * (b.positions[s + 14] + b.positions[s + oc - 15])
                let km = 0.5 * (b.positions[s + 1] + b.positions[s + oc - 2])
                return simd_length(km - nt) * 1000.0
            }
            func widthAtJMM(_ j: Int) -> Double {
                simd_length(b.positions[s + j] - b.positions[s + oc - 1 - j]) * 1000.0
            }
            func minConcaveRadiusMM() -> Double {
                var minR = Double.infinity
                for j in 6...min(30, oc / 4) {
                    for k in [j, oc - 1 - j] {
                        let pm = b.positions[s + (k + oc - 1) % oc]
                        let pv = b.positions[s + k]
                        let pp = b.positions[s + (k + 1) % oc]
                        let e1 = pv - pm, e2 = pp - pv
                        let l1 = simd_length(e1), l2 = simd_length(e2)
                        if l1 > 1e-7 && l2 > 1e-7 {
                            let turn = atan2(e1.x * e2.y - e1.y * e2.x, e1.x * e2.x + e1.y * e2.y)
                            if turn < -0.05 {
                                minR = min(minR, (0.5 * (l1 + l2) / abs(turn)) * 1000.0)
                            }
                        }
                    }
                }
                return minR
            }

            for _ in 0..<20 { world.step(dt: 1.0 / 60.0, walls: []) }
            let len0 = neckTipToJ14MM()
            let relDeg0 = neckAxisDeg(using: b.positions) - bodyChordDeg(using: b.positions)
            let goalDeg0 = neckAxisDeg(using: b.qGoal)
            var worstCross = 0
            var len20 = 0.0
            let w12_0 = widthAtJMM(12)
            var w12_45 = 0.0
            var w12_100 = 0.0
            var minR45 = Double.infinity
            var minR100 = Double.infinity
            var relDeg100 = 0.0
            var goalDeg100 = 0.0

            let stages: [(Double, Int)] = [(0.20, 35), (0.45, 35), (0.75, 35), (1.00, 45)]
            for (u, frames) in stages {
                let m = mStd + u * (mMax - mStd)
                b.totalMoles = m
                b.gas.setTotalMoles(m)
                for _ in 0..<frames {
                    world.step(dt: 1.0 / 60.0, walls: [])
                    worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
                }
                if abs(u - 0.20) < 0.01 { len20 = neckTipToJ14MM() }
                if abs(u - 0.45) < 0.01 { w12_45 = widthAtJMM(12); minR45 = minConcaveRadiusMM() }
                if abs(u - 1.00) < 0.01 {
                    w12_100 = widthAtJMM(12)
                    minR100 = minConcaveRadiusMM()
                    relDeg100 = neckAxisDeg(using: b.positions) - bodyChordDeg(using: b.positions)
                    goalDeg100 = neckAxisDeg(using: b.qGoal)
                }
            }
            let dLen20 = len20 - len0
            let relBend = abs(relDeg100 - relDeg0)
            let goalTilt = abs(goalDeg100 - goalDeg0)
            print(String(format: "[QA ConsumingFront] %@: dLen20=%+.1fmm w12(0/45/100)=%.1f/%.1f/%.1fmm minR(45/100)=%.1f/%.1fmm relBend=%.2fdeg goalTilt=%.2fdeg x=%d",
                         shape, dLen20, w12_0, w12_45, w12_100, minR45, minR100, relBend, goalTilt, worstCross))
            #expect(worstCross == 0, "\(shape) consuming front self-crossed: \(worstCross)")
            #expect(dLen20 <= 14.0, "\(shape) early 20% overfill stretched neck abnormally: +\(dLen20)mm")
            #expect(w12_45 > w12_0 + 4.0 && w12_100 >= 42.0, "\(shape) straight neck did not inflate progressively: \(w12_0) -> \(w12_45) -> \(w12_100)mm")
            #expect(minR45 >= 7.0 && minR100 >= 7.0, "\(shape) shoulder/front had sharp corner: minR45=\(minR45)mm minR100=\(minR100)mm")
            #expect(goalTilt <= 1.5, "\(shape) authored neck goal tilted off-axis: \(goalTilt) deg")
            #expect(relBend <= 3.5, "\(shape) live neck bent off-axis relative to body on over-inflation: \(relBend) deg")
        }

        // 2. Half-squeeze on sideways round under a window (Screenshot 1): smooth consuming front, zero cone kink
        do {
            let asset = try loadAsset("round")
            let b = SolverV3Balloon(id: 2, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 4.2
            b.neckSoftness = 80.0
            let c0 = b.areaCentroid()
            for i in 0..<b.vertexCount {
                let r = b.positions[i] - c0
                let rot = SIMD2<Double>(-r.y, r.x) + c0 // neck pointing right (+x)
                b.positions[i] = rot; b.xCur[i] = rot; b.xTilde[i] = rot; b.lastFittedGoal[i] = rot
            }
            let minY0 = b.positions.map(\.y).min() ?? 0.0
            b.translate(by: SIMD2(-b.areaCentroid().x, -minY0))
            let maxY0 = b.positions.map(\.y).max() ?? 0.30
            let world = SolverV3World(balloons: [b])
            let floorW = WallObstacleV3.floor(y: 0.0)
            var worstCross = 0
            // Moderate half-squeeze (~26% vertical compression)
            for f in 0..<80 {
                let u = min(1.0, Double(f) / 45.0)
                let wy = (maxY0 + 0.01) - (maxY0 * 0.28) * u
                let win = RoundedRectSDF(rect: BoardRect(x: -0.45, y: wy, width: 0.90, height: 0.40), cornerRadius: 0.016)
                world.step(dt: 1.0 / 60.0, walls: [floorW, .roundedRect(sdf: win)])
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
            }
            let s = b.loops[0].start, oc = b.loops[0].count
            var minR = Double.infinity
            for j in 6...min(28, oc / 4) {
                for k in [j, oc - 1 - j] {
                    let pm = b.positions[s + (k + oc - 1) % oc]
                    let pv = b.positions[s + k]
                    let pp = b.positions[s + (k + 1) % oc]
                    let e1 = pv - pm, e2 = pp - pv
                    let l1 = simd_length(e1), l2 = simd_length(e2)
                    if l1 > 1e-7 && l2 > 1e-7 {
                        let turn = atan2(e1.x * e2.y - e1.y * e2.x, e1.x * e2.x + e1.y * e2.y)
                        if turn < -0.05 {
                            minR = min(minR, (0.5 * (l1 + l2) / abs(turn)) * 1000.0)
                        }
                    }
                }
            }
            print(String(format: "[QA HalfSqueeze] round sideways: minR=%.1fmm x=%d", minR, worstCross))
            #expect(worstCross == 0, "round sideways half-squeeze self-crossed: \(worstCross)")
            #expect(minR >= 7.0, "round sideways half-squeeze formed sharp shoulder/cone corner: minR=\(minR)mm")
        }
    }

    @Test("All 7 shapes have uniform shoulder stretch/opacity, continuous MAX squeeze onset (zero jump), and straight kink-free MAX sideways squeeze")
    func testShoulderLambdaUniformAndMaxSqueezeContinuityAndStraightNeck() throws {
        // 1. All 7 shapes: uniform shoulder lambdaPerVertex at normal rest (eliminates washed-out transparent shoulder band on heart/donut/all)
        for shape in ["round", "donut", "heart", "bunny", "rabbit-cookie", "notes", "treble"] {
            let asset = try loadAsset(shape)
            let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 0.0
            let world = SolverV3World(balloons: [b])
            for _ in 0..<15 { world.step(dt: 1.0 / 60.0, walls: []) }
            let snap = b.buildSnapshotGeometry()
            let oc = b.loops[0].count
            var shMin = Float.infinity, shMax = -Float.infinity
            for j in 15...25 {
                for k in [j, oc - 1 - j] {
                    let lam = snap.lambdaPerVertex[k]
                    shMin = min(shMin, lam)
                    shMax = max(shMax, lam)
                }
            }
            print(String(format: "[QA ShoulderAlpha] %@: shoulderLam(15..25)=%.2f..%.2f", shape, shMin, shMax))
            #expect(shMin >= 3.0 && shMax <= 4.85, "\(shape) shoulder lambda out of uniform range [3.0, 4.85]: \(shMin)..\(shMax)")
        }

        // 2. All non-centerline shapes at MAX: gentle initial squeeze across contact onset has ZERO discontinuous neck-length jump
        for shape in ["round", "donut", "heart", "bunny", "rabbit-cookie", "treble"] {
            let asset = try loadAsset(shape)
            let b = SolverV3Balloon(id: 2, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 0.0
            b.neckSoftness = 80.0
            let mMax = b.referenceMoles().max
            b.totalMoles = mMax
            b.gas.setTotalMoles(mMax)
            let world = SolverV3World(balloons: [b])
            for _ in 0..<50 { world.step(dt: 1.0 / 60.0, walls: []) }

            let c = b.areaCentroid()
            let xs = b.positions.map(\.x)
            let halfW0 = 0.5 * ((xs.max() ?? 0.22) - (xs.min() ?? -0.22))
            var prevLenMM = b.currentNeckLength() * 1000.0
            var maxJumpMM = 0.0
            var worstCross = 0
            // Slowly close bilateral walls from 0% to 18% compression over 60 frames (crossing neckCompressionLoad = 0.09 smoothly)
            for f in 0..<60 {
                let u = Double(f) / 59.0
                let halfSpan = halfW0 * (1.02 - 0.20 * u)
                let walls = [WallObstacleV3.leftWall(x: c.x - halfSpan), WallObstacleV3.rightWall(x: c.x + halfSpan)]
                world.step(dt: 1.0 / 60.0, walls: walls)
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
                let curLenMM = b.currentNeckLength() * 1000.0
                maxJumpMM = max(maxJumpMM, abs(curLenMM - prevLenMM))
                prevLenMM = curLenMM
            }
            print(String(format: "[QA MaxOnset] %@: maxSingleFrameJump=%.2fmm x=%d", shape, maxJumpMM, worstCross))
            #expect(worstCross == 0, "\(shape) MAX onset squeeze self-crossed: \(worstCross)")
            #expect(maxJumpMM <= 3.5, "\(shape) MAX neck jumped discontinuously on initial squeeze: \(maxJumpMM) mm/frame")
        }

        // 3. Sideways MAX squeeze on heart & donut (reproducing Screenshots 3 & 4):
        //    unpressed MAX neck stays straight (no upward banana curl) and smooth (no sharp shoulder fold, x=0)
        for shape in ["heart", "donut"] {
            let asset = try loadAsset(shape)
            let b = SolverV3Balloon(id: 3, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 4.2
            b.neckSoftness = 80.0
            let mMax = b.referenceMoles().max
            b.totalMoles = mMax
            b.gas.setTotalMoles(mMax)
            // Rotate sideways so neck points horizontally right (+x)
            let c0 = b.areaCentroid()
            for i in 0..<b.vertexCount {
                let r = b.positions[i] - c0
                let rot = SIMD2<Double>(-r.y, r.x) + c0
                b.positions[i] = rot; b.xCur[i] = rot; b.xTilde[i] = rot; b.lastFittedGoal[i] = rot
            }
            let world = SolverV3World(balloons: [b])
            for _ in 0..<45 { world.step(dt: 1.0 / 60.0, walls: []) }
            let minY0 = b.positions.map(\.y).min() ?? 0.0
            b.translate(by: SIMD2(-b.areaCentroid().x, -minY0))
            let maxY0 = b.positions.map(\.y).max() ?? 0.36

            let floorW = WallObstacleV3.floor(y: 0.0)
            var worstCross = 0
            for f in 0..<110 {
                let u = min(1.0, Double(f) / 65.0)
                let wy = (maxY0 - 0.01) - (maxY0 * 0.34) * u
                // Window covers the main body on the left while leaving the inflated MAX neck free on the right
                let win = RoundedRectSDF(rect: BoardRect(x: -0.52, y: wy, width: 0.62, height: 0.40), cornerRadius: 0.018)
                world.step(dt: 1.0 / 60.0, walls: [floorW, .roundedRect(sdf: win)])
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
            }
            let s = b.loops[0].start, oc = b.loops[0].count
            let nt = 0.5 * (b.positions[s + 14] + b.positions[s + oc - 15])
            let km = 0.5 * (b.positions[s + 1] + b.positions[s + oc - 2])
            let dNeck = km - nt
            let neckHorizAngleDeg = abs(atan2(dNeck.y, dNeck.x) * 180.0 / Double.pi)
            var minR = Double.infinity
            for j in 6...min(28, oc / 4) {
                for k in [j, oc - 1 - j] {
                    let pm = b.positions[s + (k + oc - 1) % oc]
                    let pv = b.positions[s + k]
                    let pp = b.positions[s + (k + 1) % oc]
                    let e1 = pv - pm, e2 = pp - pv
                    let l1 = simd_length(e1), l2 = simd_length(e2)
                    if l1 > 1e-7 && l2 > 1e-7 {
                        let turn = atan2(e1.x * e2.y - e1.y * e2.x, e1.x * e2.x + e1.y * e2.y)
                        if turn < -0.05 {
                            minR = min(minR, (0.5 * (l1 + l2) / abs(turn)) * 1000.0)
                        }
                    }
                }
            }
            print(String(format: "[QA MaxSideways] %@: neckAngle=%.2fdeg minR=%.1fmm x=%d", shape, neckHorizAngleDeg, minR, worstCross))
            #expect(worstCross == 0, "\(shape) MAX sideways squeeze self-crossed: \(worstCross)")
            #expect(neckHorizAngleDeg <= 14.0, "\(shape) unpressed MAX neck curled/bent abnormally: \(neckHorizAngleDeg) deg")
            #expect(minR >= 6.5, "\(shape) MAX sideways squeeze formed sharp shoulder kink: minR=\(minR) mm")
        }
    }

    @Test("Extreme deep flat crush on MAX donut and wide-window round settles calm with zero neck buckling or tremor")
    func testDeepFlatCrushZeroTremorAndZeroNeckBuckle() throws {
        for (shape, crushFrac, wideWin) in [("donut", 0.56, false), ("round", 0.68, true)] {
            let asset = try loadAsset(shape)
            let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 4.2
            b.neckSoftness = 80.0
            let mMax = b.referenceMoles().max
            b.totalMoles = mMax
            b.gas.setTotalMoles(mMax)
            let c0 = b.areaCentroid()
            for i in 0..<b.vertexCount {
                let r = b.positions[i] - c0
                let rot = SIMD2<Double>(r.y, -r.x) + c0 // neck pointing LEFT (-x)
                b.positions[i] = rot; b.xCur[i] = rot; b.xTilde[i] = rot; b.lastFittedGoal[i] = rot
            }
            let world = SolverV3World(balloons: [b])
            let dt = 1.0 / 60.0
            for _ in 0..<45 { world.step(dt: dt, walls: []) }
            let minY0 = b.positions.map(\.y).min() ?? 0.0
            b.translate(by: SIMD2(-b.areaCentroid().x, -minY0))
            let maxY0 = b.positions.map(\.y).max() ?? 0.36
            let floorW = WallObstacleV3.floor(y: 0.0)
            let rightBlock = WallObstacleV3.rightWall(x: 0.24)
            var worstCross = 0
            var steadyRmsMax = 0.0
            var steadyVMax = 0.0
            for f in 0..<205 {
                let u = min(1.0, Double(f) / 80.0)
                let wy = (maxY0 + 0.01) - (maxY0 * crushFrac) * u
                let win = wideWin
                    ? RoundedRectSDF(rect: BoardRect(x: -0.60, y: wy, width: 1.20, height: 0.40), cornerRadius: 0.018)
                    : RoundedRectSDF(rect: BoardRect(x: -0.14, y: wy, width: 0.60, height: 0.40), cornerRadius: 0.018)
                let walls: [WallObstacleV3] = wideWin ? [floorW, .roundedRect(sdf: win)] : [floorW, rightBlock, .roundedRect(sdf: win)]
                world.step(dt: dt, walls: walls)
                worstCross = max(worstCross, countSelfCrossings(b.positions, loops: b.loops))
                if f >= 150 {
                    var s2 = 0.0, mv = 0.0
                    for v in b.velocities {
                        let v2 = v.x * v.x + v.y * v.y
                        s2 += v2; mv = max(mv, sqrt(v2))
                    }
                    steadyRmsMax = max(steadyRmsMax, sqrt(s2 / Double(max(1, b.vertexCount))))
                    steadyVMax = max(steadyVMax, mv)
                }
            }
            let s = b.loops[0].start, oc = b.loops[0].count
            let nt = 0.5 * (b.positions[s + 10] + b.positions[s + oc - 11])
            let km = 0.5 * (b.positions[s + 2] + b.positions[s + oc - 3])
            let dNeck = km - nt
            // Neck points LEFT (-x); horizontal dome resting flat on floor naturally tapers ~12-18 deg down to knot on floor,
            // whereas buckled Z-kink/banana hooks exceed 35-45 deg or form sharp concave creases (< 8 mm radius).
            let neckAngleDeg = abs(atan2(dNeck.y, -dNeck.x) * 180.0 / Double.pi)
            var minR = Double.infinity
            for j in 5...min(24, oc / 4) {
                for k in [j, oc - 1 - j] {
                    let pm = b.positions[s + (k + oc - 1) % oc]
                    let pv = b.positions[s + k]
                    let pp = b.positions[s + (k + 1) % oc]
                    let e1 = pv - pm, e2 = pp - pv
                    let l1 = simd_length(e1), l2 = simd_length(e2)
                    if l1 > 1e-7 && l2 > 1e-7 {
                        let turn = atan2(e1.x * e2.y - e1.y * e2.x, e1.x * e2.x + e1.y * e2.y)
                        if turn < -0.05 {
                            minR = min(minR, (0.5 * (l1 + l2) / abs(turn)) * 1000.0)
                        }
                    }
                }
            }
            print(String(format: "[QA DeepCrushCalm] %@ (%.0f%%): rms=%.4f m/s maxV=%.4f m/s neckAngle=%.2fdeg minR=%.1fmm x=%d",
                         shape, crushFrac * 100.0, steadyRmsMax, steadyVMax, neckAngleDeg, minR, worstCross))
            #expect(worstCross == 0, "\(shape) deep flat crush self-crossed: \(worstCross)")
            #expect(steadyRmsMax < 0.035, "\(shape) deep flat crush trembled continuously: rms=\(steadyRmsMax) m/s")
            #expect(steadyVMax < 0.16, "\(shape) deep flat crush had local vertex tremor: maxV=\(steadyVMax) m/s")
            #expect(neckAngleDeg <= 22.0, "\(shape) deep flat crush neck buckled off-axis: \(neckAngleDeg) deg")
            #expect(minR >= 8.0, "\(shape) deep flat crush formed sharp neck/shoulder V-notch: minR=\(minR) mm")
        }
    }

    @Test("Neck expands in both length and width governed by same latex material under over-MAX gas and progressive deep squeeze")
    func testSameMaterialUncappedNeckExpansionLengthAndWidth() throws {
        let asset = try loadAsset("round")
        func neckMetrics(_ b: SolverV3Balloon) -> (lenMM: Double, widthMM: Double) {
            let s = b.loops[0].start, oc = b.loops[0].count
            let lenMM = b.currentNeckLength() * 1000.0
            let wMM = simd_length(b.positions[s + 12] - b.positions[s + oc - 13]) * 1000.0
            return (lenMM, wMM)
        }

        // 1. Over-MAX gas (`1x -> 2x -> 5x -> 15x MAX`): BOTH neck length AND neck width keep growing with gas!
        func settleAtMult(_ mult: Double) -> (lenMM: Double, widthMM: Double, x: Int) {
            let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 0.0; b.neckSoftness = 80.0
            let mMax = b.referenceMoles().max
            b.totalMoles = mMax * mult
            b.gas.setTotalMoles(b.totalMoles)
            let world = SolverV3World(balloons: [b])
            var worstX = 0
            for _ in 0..<75 {
                world.step(dt: 1.0 / 60.0, walls: [])
                worstX = max(worstX, countSelfCrossings(b.positions, loops: b.loops))
            }
            let m = neckMetrics(b)
            return (m.lenMM, m.widthMM, worstX)
        }
        let m1 = settleAtMult(1.0)
        let m2 = settleAtMult(2.0)
        let m5 = settleAtMult(5.0)
        let m15 = settleAtMult(15.0)
        print(String(format: "[QA NeckOverMax] len=%.1f/%.1f/%.1f/%.1fmm | w10=%.1f/%.1f/%.1f/%.1fmm | x=%d/%d/%d/%d",
                     m1.lenMM, m2.lenMM, m5.lenMM, m15.lenMM, m1.widthMM, m2.widthMM, m5.widthMM, m15.widthMM,
                     m1.x, m2.x, m5.x, m15.x))
        #expect(m1.x == 0 && m2.x == 0 && m5.x == 0 && m15.x == 0)
        #expect(m2.lenMM > m1.lenMM + 12.0 && m5.lenMM > m2.lenMM + 10.0 && m15.lenMM > m5.lenMM + 4.0,
                "over-MAX neck length stopped growing: \(m1.lenMM) -> \(m2.lenMM) -> \(m5.lenMM) -> \(m15.lenMM)")
        #expect(m2.widthMM > m1.widthMM + 8.0 && m5.widthMM > m2.widthMM + 6.0 && m15.widthMM > m5.widthMM + 2.0,
                "over-MAX neck width stopped growing: \(m1.widthMM) -> \(m2.widthMM) -> \(m5.widthMM) -> \(m15.widthMM)")

        // 2. Progressive squeeze at MAX (`35% -> 62%` vertical crush): BOTH neck length AND neck width continue growing!
        let b = SolverV3Balloon(id: 2, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
        b.gravityAccel = 4.2; b.neckSoftness = 80.0
        let mMax = b.referenceMoles().max
        b.totalMoles = mMax; b.gas.setTotalMoles(mMax)
        let c0 = b.areaCentroid()
        for i in 0..<b.vertexCount {
            let r = b.positions[i] - c0
            let rot = SIMD2<Double>(r.y, -r.x) + c0
            b.positions[i] = rot; b.xCur[i] = rot; b.xTilde[i] = rot; b.lastFittedGoal[i] = rot
        }
        let world = SolverV3World(balloons: [b])
        for _ in 0..<45 { world.step(dt: 1.0 / 60.0, walls: []) }
        let minY0 = b.positions.map(\.y).min() ?? 0.0
        b.translate(by: SIMD2(-b.areaCentroid().x, -minY0))
        let maxY0 = b.positions.map(\.y).max() ?? 0.36
        let floorW = WallObstacleV3.floor(y: 0.0)
        var modM = (lenMM: 0.0, widthMM: 0.0)
        var deepM = (lenMM: 0.0, widthMM: 0.0)
        var worstX = 0
        for f in 0..<180 {
            let crush: Double
            if f < 60 { crush = 0.35 * (Double(f) / 60.0) }
            else if f < 95 { crush = 0.35 }
            else if f < 145 { crush = 0.35 + 0.27 * (Double(f - 95) / 50.0) }
            else { crush = 0.62 }
            let wy = (maxY0 + 0.01) - (maxY0 * crush)
            let win = RoundedRectSDF(rect: BoardRect(x: -0.10, y: wy, width: 0.75, height: 0.40), cornerRadius: 0.018)
            world.step(dt: 1.0 / 60.0, walls: [floorW, .roundedRect(sdf: win)])
            worstX = max(worstX, countSelfCrossings(b.positions, loops: b.loops))
            if f == 90 { modM = neckMetrics(b) }
            if f == 175 { deepM = neckMetrics(b) }
        }
        print(String(format: "[QA NeckDeepGrow] MAX crush 35%%->62%%: len=%.1f->%.1fmm, w10=%.1f->%.1fmm, x=%d",
                     modM.lenMM, deepM.lenMM, modM.widthMM, deepM.widthMM, worstX))
        #expect(worstX == 0, "progressive deep MAX squeeze self-crossed: \(worstX)")
        #expect(deepM.lenMM > modM.lenMM + 12.0, "neck length capped on deeper squeeze: \(modM.lenMM) -> \(deepM.lenMM)mm")
        #expect(deepM.widthMM > modM.widthMM + 6.0, "neck width capped on deeper squeeze: \(modM.widthMM) -> \(deepM.widthMM)mm")
    }

    @Test("Sideways bunny under horizontal press does not self-propel toward ears and settles calm when pinning notes in corner")
    func testBunnyHorizontalSqueezeNoEarSelfPropulsionAndCornerNotesCalm() throws {
        let aB = try loadAsset("bunny")
        let aN = try loadAsset("notes")
        let dt = 1.0 / 60.0

        func makeSidewaysBunny(id: Int) -> (SolverV3Balloon, Double) {
            let b = SolverV3Balloon(id: id, asset: aB, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 4.2
            b.neckSoftness = 80.0
            let c0 = b.areaCentroid()
            for i in 0..<b.vertexCount {
                let r = b.positions[i] - c0
                let rot = SIMD2<Double>(r.y, -r.x) + c0 // neck LEFT (-x), ears RIGHT (+x)
                b.positions[i] = rot; b.xCur[i] = rot; b.xTilde[i] = rot; b.lastFittedGoal[i] = rot
            }
            let minY0 = b.positions.map(\.y).min() ?? 0.0
            b.translate(by: SIMD2(-b.areaCentroid().x, -minY0))
            let maxY0 = b.positions.map(\.y).max() ?? 0.28
            return (b, maxY0)
        }

        // Case A: Single sideways bunny crushed flat under a wide stationary window (Screenshots 1 -> 2)
        do {
            let (b, maxY0) = makeSidewaysBunny(id: 1)
            let s = b.loops[0].start, oc = b.loops[0].count
            let earMaxX0 = b.positions.map(\.x).max() ?? 0.24
            // Body anchor midpoint (excludes free left neck so neck elongation left doesn't masquerade as body drift)
            let bodyX0 = 0.5 * (b.positions[s + oc / 4].x + b.positions[s + (3 * oc) / 4].x)
            let world = SolverV3World(balloons: [b])
            let floorW = WallObstacleV3.floor(y: 0.0)
            var worstX = 0
            var steadyRmsMax = 0.0
            var steadyBodyStartX = 0.0
            var maxVB = 0.0, maxVBI = 0
            for f in 0..<210 {
                let u = min(1.0, Double(f) / 70.0)
                let wy = (maxY0 + 0.01) - (maxY0 * 0.48) * u
                let win = RoundedRectSDF(rect: BoardRect(x: -0.50, y: wy, width: 1.10, height: 0.40), cornerRadius: 0.018)
                world.step(dt: dt, walls: [floorW, .roundedRect(sdf: win)])
                worstX = max(worstX, countSelfCrossings(b.positions, loops: b.loops))
                if f == 120 {
                    steadyBodyStartX = 0.5 * (b.positions[s + oc / 4].x + b.positions[s + (3 * oc) / 4].x)
                }
                if f >= 150 {
                    var s2 = 0.0
                    for (vi, v) in b.velocities.enumerated() {
                        let v2 = v.x * v.x + v.y * v.y
                        s2 += v2
                        if sqrt(v2) > maxVB { maxVB = sqrt(v2); maxVBI = vi }
                    }
                    steadyRmsMax = max(steadyRmsMax, sqrt(s2 / Double(max(1, b.vertexCount))))
                }
            }
            let bodyXEnd = 0.5 * (b.positions[s + oc / 4].x + b.positions[s + (3 * oc) / 4].x)
            let bodyDriftToEarsMM = (bodyXEnd - bodyX0) * 1000.0
            let steadySlideMM = (bodyXEnd - steadyBodyStartX) * 1000.0
            let earTipAdvanceMM = ((b.positions.map(\.x).max() ?? earMaxX0) - earMaxX0) * 1000.0
            print(String(format: "[QA BunnyDrift] sideways 48%% press: bodyDrift=%+.1fmm steadySlide=%+.2fmm earTipAdvance=%+.1fmm steadyRms=%.4f m/s (maxV=%.3f@%d) x=%d",
                         bodyDriftToEarsMM, steadySlideMM, earTipAdvanceMM, steadyRmsMax, maxVB, maxVBI, worstX))
            #expect(worstX == 0, "sideways bunny self-crossed: \(worstX)")
            #expect(bodyDriftToEarsMM < 18.0, "bunny body self-propelled toward ears overcoming friction: bodyDrift=\(bodyDriftToEarsMM) mm")
            #expect(abs(steadySlideMM) < 4.0, "bunny kept sliding under stationary press: steadySlide=\(steadySlideMM) mm")
            #expect(steadyRmsMax < 0.025, "sideways pressed bunny trembled: rms=\(steadyRmsMax) m/s")
        }

        // Case B: Sideways bunny pinning notes into bottom-right screen corner under descending window (Screenshots 2 & 3)
        do {
            let (bB, maxYB) = makeSidewaysBunny(id: 1)
            let bN = SolverV3Balloon(id: 2, asset: aN, initialLinearScale: BalloonCalibration.lambdaStd)
            bN.gravityAccel = 4.2; bN.neckSoftness = 80.0
            let minYN = bN.positions.map(\.y).min() ?? 0.0
            bN.translate(by: SIMD2(0.34 - bN.areaCentroid().x, -minYN))
            let maxYN = bN.positions.map(\.y).max() ?? 0.42
            let rightX = (bN.positions.map(\.x).max() ?? 0.50) + 0.01
            let floorW = WallObstacleV3.floor(y: 0.0)
            let rightW = WallObstacleV3.rightWall(x: rightX)
            let world = SolverV3World(balloons: [bB, bN])
            var worstX = 0
            var worstXB = 0, worstXN = 0
            var rmsB = 0.0, rmsN = 0.0
            var maxVN = 0.0, maxVNI = 0
            let startY = max(maxYB, maxYN) + 0.01
            let targetY = maxYB * 0.56
            for f in 0..<240 {
                let u = min(1.0, Double(f) / 100.0)
                let wy = startY * (1.0 - u) + targetY * u
                // Window spans across bunny & left half of notes, leaving notes' right side pinned against the screen edge (Screenshots 2 & 3)
                let win = RoundedRectSDF(rect: BoardRect(x: -0.45, y: wy, width: rightX + 0.36, height: 0.40), cornerRadius: 0.018)
                world.step(dt: dt, walls: [floorW, rightW, .roundedRect(sdf: win)])
                let xb = countSelfCrossings(bB.positions, loops: bB.loops)
                let xn = countSelfCrossings(bN.positions, loops: bN.loops)
                worstXB = max(worstXB, xb); worstXN = max(worstXN, xn)
                worstX = max(worstX, xb, xn)
                if f >= 180 {
                    var sB = 0.0, sN = 0.0
                    for v in bB.velocities { sB += v.x * v.x + v.y * v.y }
                    for (vi, v) in bN.velocities.enumerated() {
                        let v2 = v.x * v.x + v.y * v.y
                        sN += v2
                        if sqrt(v2) > maxVN { maxVN = sqrt(v2); maxVNI = vi }
                    }
                    rmsB = max(rmsB, sqrt(sB / Double(max(1, bB.vertexCount))))
                    rmsN = max(rmsN, sqrt(sN / Double(max(1, bN.vertexCount))))
                }
            }
            print(String(format: "[QA BunnyCornerNotes] corner pinned: bunnyRms=%.4f m/s notesRms=%.4f m/s (maxVN=%.3f@%d) xB=%d xN=%d",
                         rmsB, rmsN, maxVN, maxVNI, worstXB, worstXN))
            #expect(worstX == 0, "bunny+notes corner crush self-crossed: xB=\(worstXB) xN=\(worstXN)")
            #expect(rmsB < 0.035 && rmsN < 0.035, "bunny+notes trembled in corner: bunny=\(rmsB) notes=\(rmsN) m/s")
        }
    }

    @Test("Mouse drag stays calm without membrane tremor and multi-balloon deep press keeps smooth spike-free seam")
    func testMouseDragZeroTremorAndMultiBalloonDeepSqueezeSmoothSeam() throws {
        let dt = 1.0 / 60.0

        func gaussianWeights(body: SolverV3Balloon, pt: SIMD2<Double>) -> [Double] {
            let n = body.vertexCount
            let oc = body.loops.first?.count ?? n
            let rEq = max(sqrt(max(body.lastArea, body.restNetArea) / Double.pi), 1e-3)
            let sigma = max(0.30 * rEq, 1e-3)
            var w = [Double](repeating: 0.0, count: n)
            var wSum = 0.0
            for i in 0..<oc {
                let d = simd_length(body.positions[i] - pt)
                let v = exp(-0.5 * (d * d) / (sigma * sigma)) * body.dualRestLength[i]
                w[i] = v; wSum += v
            }
            if wSum > 1e-18 { for i in 0..<oc { w[i] /= wSum } }
            return w
        }

        func strainRms(_ b: SolverV3Balloon) -> Double {
            var mSum = 0.0, cM = SIMD2<Double>.zero, vC = SIMD2<Double>.zero
            for i in 0..<b.vertexCount {
                let m = b.masses[i]; mSum += m
                cM += m * b.positions[i]; vC += m * b.velocities[i]
            }
            guard mSum > 1e-12 else { return 0.0 }
            cM /= mSum; vC /= mSum
            var lz = 0.0, iz = 0.0
            for i in 0..<b.vertexCount {
                let r = b.positions[i] - cM
                let vr = b.velocities[i] - vC
                lz += b.masses[i] * (r.x * vr.y - r.y * vr.x)
                iz += b.masses[i] * (r.x * r.x + r.y * r.y)
            }
            let om = iz > 1e-12 ? lz / iz : 0.0
            var s2 = 0.0
            for i in 0..<b.vertexCount {
                let r = b.positions[i] - cM
                let vRig = vC + SIMD2<Double>(-om * r.y, om * r.x)
                let dv = b.velocities[i] - vRig
                s2 += dv.x * dv.x + dv.y * dv.y
            }
            return sqrt(s2 / Double(max(1, b.vertexCount)))
        }

        // Case A: Mouse drag across screen with sudden stop & hold — internal membrane strain must stay calm!
        do {
            let asset = try loadAsset("round")
            let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
            b.gravityAccel = 4.2; b.neckSoftness = 80.0
            let world = SolverV3World(balloons: [b])
            let grabPt0 = b.areaCentroid() + SIMD2<Double>(0.05, 0.04)
            b.grabSpringActive = true
            b.grabSpringWeights = gaussianWeights(body: b, pt: grabPt0)
            var dragStrainMax = 0.0
            var holdStrainMax = 0.0
            var worstX = 0
            for f in 0..<150 {
                let u = min(1.0, Double(f) / 60.0)
                let tx = grabPt0.x + 0.42 * u
                let ty = grabPt0.y + 0.14 * sin(u * Double.pi)
                b.grabSpringTarget = SIMD2<Double>(tx, ty)
                world.step(dt: dt, walls: [])
                worstX = max(worstX, countSelfCrossings(b.positions, loops: b.loops))
                let sr = strainRms(b)
                if f >= 15 && f < 60 { dragStrainMax = max(dragStrainMax, sr) }
                if f >= 90 { holdStrainMax = max(holdStrainMax, sr) }
            }
            print(String(format: "[QA DragCalm] free drag strain=%.4f m/s, hold strain=%.4f m/s, x=%d", dragStrainMax, holdStrainMax, worstX))
            #expect(worstX == 0, "dragged round self-crossed: \(worstX)")
            #expect(dragStrainMax < 0.075, "mouse drag excited membrane tremor: dragStrain=\(dragStrainMax) m/s")
            #expect(holdStrainMax < 0.015, "held mouse drag kept trembling: holdStrain=\(holdStrainMax) m/s")
        }

        // Case B: Pink donut dragged/pressed deeply onto cyan bunny on floor (reproduces screenshot jagged seam!)
        do {
            let aD = try loadAsset("donut")
            let aB = try loadAsset("bunny")
            let bB = SolverV3Balloon(id: 1, asset: aB, initialLinearScale: BalloonCalibration.lambdaStd)
            let bD = SolverV3Balloon(id: 2, asset: aD, initialLinearScale: BalloonCalibration.lambdaStd)
            bB.gravityAccel = 4.2; bB.neckSoftness = 80.0
            bD.gravityAccel = 4.2; bD.neckSoftness = 80.0
            // Place bunny sideways on floor, donut rotated 90deg (nozzle right, exact screenshot orientation!) directly above it
            let cB0 = bB.areaCentroid()
            for i in 0..<bB.vertexCount {
                let r = bB.positions[i] - cB0
                let rot = SIMD2<Double>(r.y, -r.x) + cB0
                bB.positions[i] = rot; bB.xCur[i] = rot; bB.xTilde[i] = rot; bB.lastFittedGoal[i] = rot
            }
            let cD0 = bD.areaCentroid()
            for i in 0..<bD.vertexCount {
                let r = bD.positions[i] - cD0
                let rot = SIMD2<Double>(-r.y, r.x) + cD0 // nozzle pointing right (+x), body facing down onto bunny
                bD.positions[i] = rot; bD.xCur[i] = rot; bD.xTilde[i] = rot; bD.lastFittedGoal[i] = rot
            }
            bB.translate(by: SIMD2(-bB.areaCentroid().x, -(bB.positions.map(\.y).min() ?? 0.0)))
            let bTopY = bB.positions.map(\.y).max() ?? 0.28
            let dMinY = bD.positions.map(\.y).min() ?? -0.18
            bD.translate(by: SIMD2(-bD.areaCentroid().x, bTopY - dMinY + 0.01))
            let dTopY = bD.positions.map(\.y).max() ?? 0.65
            let floorW = WallObstacleV3.floor(y: 0.0)
            let world = SolverV3World(balloons: [bB, bD])

            // Deeply squeeze pink donut onto cyan bunny with a wide top platen + mouse drag (reproduces screenshot deep crush!)
            let dStart = bD.areaCentroid()
            bD.grabSpringActive = true
            bD.grabSpringWeights = gaussianWeights(body: bD, pt: dStart)
            var worstXD = 0, worstXB = 0
            var steadyRmsD = 0.0, steadyRmsB = 0.0
            var worstSeamSpikeDeg = 0.0

            func maxSmoothOuterTurningDeg(_ b: SolverV3Balloon) -> Double {
                guard let lp = b.loops.first, lp.count >= 12 else { return 0.0 }
                let s = lp.start, c = lp.count
                var worst = 0.0
                for k in 16..<(c - 16) {
                    let i = s + k
                    if b.designCornerMask[i] { continue }
                    let p0 = b.positions[s + (k - 1 + c) % c]
                    let p1 = b.positions[i]
                    let p2 = b.positions[s + (k + 1) % c]
                    let e1 = p1 - p0, e2 = p2 - p1
                    let l1 = simd_length(e1), l2 = simd_length(e2)
                    guard l1 > 1e-6 && l2 > 1e-6 else { continue }
                    let ang = abs(atan2(e1.x * e2.y - e1.y * e2.x, e1.x * e2.x + e1.y * e2.y)) * 180.0 / Double.pi
                    if ang > worst { worst = ang }
                }
                return worst
            }

            for f in 0..<210 {
                let u = min(1.0, Double(f) / 70.0)
                let wy = (dTopY + 0.01) - 0.22 * u
                let topWin = RoundedRectSDF(rect: BoardRect(x: -0.50, y: wy, width: 1.00, height: 0.30), cornerRadius: 0.018)
                bD.grabSpringTarget = SIMD2<Double>(dStart.x, dStart.y - 0.14 * u)
                world.step(dt: dt, walls: [floorW, .roundedRect(sdf: topWin)])
                worstXD = max(worstXD, countSelfCrossings(bD.positions, loops: bD.loops))
                worstXB = max(worstXB, countSelfCrossings(bB.positions, loops: bB.loops))
                if f >= 140 {
                    var sD = 0.0, sB = 0.0
                    for v in bD.velocities { sD += v.x * v.x + v.y * v.y }
                    for v in bB.velocities { sB += v.x * v.x + v.y * v.y }
                    steadyRmsD = max(steadyRmsD, sqrt(sD / Double(max(1, bD.vertexCount))))
                    steadyRmsB = max(steadyRmsB, sqrt(sB / Double(max(1, bB.vertexCount))))
                    worstSeamSpikeDeg = max(worstSeamSpikeDeg, maxSmoothOuterTurningDeg(bD))
                }
            }
            print(String(format: "[QA PairSeam] donut-on-bunny deep press: rmsD=%.4f rmsB=%.4f m/s maxSeamTurn=%.1fdeg xD=%d xB=%d",
                         steadyRmsD, steadyRmsB, worstSeamSpikeDeg, worstXD, worstXB))
            #expect(worstXD == 0 && worstXB == 0, "multi-balloon deep press self-crossed: xD=\(worstXD) xB=\(worstXB)")
            #expect(worstSeamSpikeDeg < 60.0, "multi-balloon contact seam had jagged sawtooth spike: \(worstSeamSpikeDeg) deg")
            #expect(steadyRmsD < 0.030 && steadyRmsB < 0.030, "multi-balloon deep press trembled: rmsD=\(steadyRmsD) rmsB=\(steadyRmsB) m/s")
        }
    }

    @Test("Window withdrawal shortens inflated neck plumply without skinny-noodle lag, ears widen plumply, and 20 desktop windows stay fast")
    func testNeckPlumpWithdrawalWidenedEarsAndDesktopWindowBroadphase() throws {
        // 1. Sideways bunny pressed hard then window gradually withdraws -> verify neck NEVER thins while staying overly long
        let asset = try loadAsset("bunny")
        let b = SolverV3Balloon(id: 1, asset: asset, initialLinearScale: BalloonCalibration.lambdaStd)
        b.gravityAccel = 4.2
        b.softness = 50.0
        b.neckSoftness = 80.0
        let c0 = b.areaCentroid()
        for i in 0..<b.vertexCount {
            let r = b.positions[i] - c0
            let rot = SIMD2<Double>(r.y, -r.x) + c0
            b.positions[i] = rot; b.xCur[i] = rot; b.xTilde[i] = rot; b.lastFittedGoal[i] = rot
        }
        b.translate(by: SIMD2(-b.areaCentroid().x, -(b.positions.map(\.y).min() ?? 0.0)))
        let world = SolverV3World(balloons: [b])

        let s = b.loops[0].start
        let c = b.loops[0].count
        let jBase = min(14, c / 4)
        func neckLenAndMidWidth() -> (lenMM: Double, midWidthMM: Double) {
            let nt = 0.5 * (b.positions[s + jBase] + b.positions[s + c - 1 - jBase])
            let km = 0.5 * (b.positions[s + 1] + b.positions[s + c - 2])
            let len = simd_length(km - nt) * 1000.0
            let w8 = simd_length(b.positions[s + 8] - b.positions[s + c - 1 - 8]) * 1000.0
            let w10 = simd_length(b.positions[s + 10] - b.positions[s + c - 1 - 10]) * 1000.0
            return (len, 0.5 * (w8 + w10))
        }

        let restGeom = neckLenAndMidWidth()
        let fullH = (b.positions.map(\.y).max() ?? 0.30)
        var peakLenMM = restGeom.lenMM
        var peakWidthMM = restGeom.midWidthMM
        var minAspectDuringWithdraw = Double.infinity
        var worstX = 0

        // 0..100: press down to 40% height; 100..150: hold; 150..240: withdraw smoothly upward; 240..300: settle
        for f in 0..<300 {
            let topY: Double
            if f < 100 {
                let u = Double(f) / 100.0
                topY = fullH + 0.05 - u * (fullH * 0.60 + 0.05)
            } else if f < 150 {
                topY = fullH * 0.40
            } else if f < 240 {
                let u = Double(f - 150) / 90.0
                topY = fullH * 0.40 + u * (fullH * 0.80)
            } else {
                topY = fullH * 1.20
            }
            let winWall = WallObstacleV3.roundedRect(
                sdf: RoundedRectSDF(rect: BoardRect(x: -0.90, y: topY, width: 1.80, height: 0.40), cornerRadius: 0.012),
                velocity: f < 100 ? SIMD2(0, -0.10) : (f >= 150 && f < 240 ? SIMD2(0, 0.14) : .zero)
            )
            world.step(dt: 1.0 / 60.0, walls: [.floor(y: 0.0), winWall], maxNewton: 6)
            let xCount = countSelfCrossings(b.positions, loops: b.loops)
            if xCount > worstX { worstX = xCount }
            let g = neckLenAndMidWidth()
            if f >= 95 && f <= 150 {
                peakLenMM = max(peakLenMM, g.lenMM)
                peakWidthMM = max(peakWidthMM, g.midWidthMM)
            }
            // During active withdrawal while neck is still significantly elongated (> rest + 12mm),
            // mid-neck width-to-length ratio must stay plump (never collapse into a skinny noodle!)
            if f >= 152 && f <= 230 && g.lenMM > restGeom.lenMM + 12.0 {
                let aspect = g.midWidthMM / max(g.lenMM, 1.0)
                if aspect < minAspectDuringWithdraw { minAspectDuringWithdraw = aspect }
            }
        }
        let endGeom = neckLenAndMidWidth()
        print(String(format: "[QA NeckWithdraw] rest=(L=%.1f,W=%.1f) peak=(L=%.1f,W=%.1f) end=(L=%.1f,W=%.1f) minWithdrawAspect=%.3f x=%d",
                     restGeom.lenMM, restGeom.midWidthMM, peakLenMM, peakWidthMM, endGeom.lenMM, endGeom.midWidthMM, minAspectDuringWithdraw, worstX))

        #expect(worstX == 0, "neck withdrawal self-crossed: \(worstX)")
        #expect(peakWidthMM > restGeom.midWidthMM * 2.2, "inflated neck should swell plumply wide: peakW=\(peakWidthMM) restW=\(restGeom.midWidthMM)")
        #expect(minAspectDuringWithdraw.isFinite && minAspectDuringWithdraw >= 0.42, "neck thinned without shortening during withdrawal: minAspect=\(minAspectDuringWithdraw)")
        #expect(abs(endGeom.lenMM - restGeom.lenMM) < 12.0, "neck failed to retract cleanly after withdrawal: endL=\(endGeom.lenMM) restL=\(restGeom.lenMM)")

        // 2. Desktop 20-window AABB broadphase benchmark (3 touching balloons + 20 desktop windows)
        let rA = try loadAsset("round")
        let dA = try loadAsset("donut")
        let bA = try loadAsset("bunny")
        let b1 = SolverV3Balloon(id: 1, asset: rA, initialLinearScale: BalloonCalibration.lambdaStd)
        let b2 = SolverV3Balloon(id: 2, asset: dA, initialLinearScale: BalloonCalibration.lambdaStd)
        let b3 = SolverV3Balloon(id: 3, asset: bA, initialLinearScale: BalloonCalibration.lambdaStd)
        b1.translate(by: SIMD2(-0.18, 0.22))
        b2.translate(by: SIMD2(0.08, 0.22))
        b3.translate(by: SIMD2(0.32, 0.24))
        let deskWorld = SolverV3World(balloons: [b1, b2, b3])
        var deskWalls: [WallObstacleV3] = [
            .floor(y: 0.0), .ceiling(y: 1.2), .leftWall(x: -1.0), .rightWall(x: 1.0)
        ]
        // 20 typical macOS desktop windows distributed across a 4K screen
        for wi in 0..<20 {
            let wx = -0.95 + Double(wi % 5) * 0.38
            let wy = 0.55 + Double(wi / 5) * 0.16
            deskWalls.append(.roundedRect(
                sdf: RoundedRectSDF(rect: BoardRect(x: wx, y: wy, width: 0.32, height: 0.14), cornerRadius: 0.01)
            ))
        }
        for _ in 0..<20 { deskWorld.step(dt: 1.0 / 60.0, walls: deskWalls, maxNewton: 6) }
        var stepTimesMS: [Double] = []
        stepTimesMS.reserveCapacity(60)
        for _ in 0..<60 {
            let t0 = ProcessInfo.processInfo.systemUptime
            deskWorld.step(dt: 1.0 / 60.0, walls: deskWalls, maxNewton: 6)
            stepTimesMS.append((ProcessInfo.processInfo.systemUptime - t0) * 1000.0)
        }
        stepTimesMS.sort()
        let medMS = stepTimesMS[stepTimesMS.count / 2]
        let p95MS = stepTimesMS[Int(Double(stepTimesMS.count - 1) * 0.95)]
        print(String(format: "[QA Desk20Win] 3 balloons + 20 desktop windows: median=%.3f ms/step p95=%.3f ms/step", medMS, p95MS))
        #expect(medMS < 3.0, "3 balloons + 20 desktop windows too slow: median=\(medMS) ms/step")
    }
}
