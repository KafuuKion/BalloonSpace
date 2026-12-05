import Testing
import Foundation
@testable import BalloonCore

/// P1.6：Spike A的5项回归迁到软体`PhysicsWorld`（米单位、命令接口），加确定性与出生规则。
@Suite final class WorldTests {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))

    func makeWorld(seed: UInt64 = 1, configure: ((inout PhysicsSettings) -> Void)? = nil) -> PhysicsWorld {
        var s = PhysicsSettings()
        s.maxBalloonCount = 200
        configure?(&s)
        return PhysicsWorld(settings: s, rng: RandomSource(seed: seed))
    }

    func obstacles(_ windows: [WindowObstacle] = []) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: 0, displays: [display], windows: windows)
    }

    /// 出生一只气球并把它移到指定质心。
    func spawn(_ world: PhysicsWorld, at center: Vector2, velocity: Vector2 = .zero) throws -> BalloonID {
        let snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        let body = world.body(of: id)!
        try world.translate(id: id, by: center - body.centroid)
        world.setVelocity(of: id, velocity)
        return id
    }

    func step(_ world: PhysicsWorld, _ obs: ObstacleSnapshot, frames: Int, commands: [WorldCommand] = []) throws -> WorldSnapshot {
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: commands)
        for _ in 1..<max(frames, 1) { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obs, commands: []) }
        return snap
    }

    // 1. 边界反弹
    @Test func testBalloonBouncesAtBoardEdge() throws {
        let world = makeWorld { $0.gravity = 0 }
        let id = try spawn(world, at: Vector2(x: 0.25, y: 0.8), velocity: Vector2(x: -1.0, y: 0))
        let body = world.body(of: id)!
        var minX = Double.infinity
        var bounced = false
        for _ in 0..<90 {
            _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [])
            minX = min(minX, body.positions.map { $0.x }.min()!)
            if body.centerVelocity.x > 0.05 { bounced = true }
        }
        #expect(minX > (-0.012), "no deep penetration of the board edge")
        #expect(bounced, "balloon should rebound from the edge")
    }

    // 2. 窗口碰撞推开
    @Test func testWindowCollisionPushesBalloonAway() throws {
        let world = makeWorld { $0.gravity = 0 }
        let id = try spawn(world, at: Vector2(x: 0.6, y: 0.8), velocity: Vector2(x: 1.0, y: 0))
        let body = world.body(of: id)!
        let window = WindowObstacle(id: 10, frame: BoardRect(x: 0.85, y: 0.5, width: 0.4, height: 0.6), cornerRadius: 0.01)
        var pushedBack = false
        var maxX = -Double.infinity
        var snap = WorldSnapshot(tick: 0, simTime: 0, balloons: [], connections: [], sharedNozzleNodes: [], isPaused: false, effectiveTimeScale: 1, stepDuration: 0)
        for _ in 0..<90 {
            snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles([window]), commands: [])
            maxX = max(maxX, body.positions.map { $0.x }.max()!)
            if body.centerVelocity.x < -0.05 { pushedBack = true }
        }
        #expect(pushedBack)
        #expect(maxX < (0.85 + 0.012))
        #expect(snap.balloons[0].layer == .normal)
    }

    // 3. 单次深度采样不立即退避
    // testSingleDeepSampleDoesNotImmediatelyRetreat moved to the App's construction (2026-12-05, known-issue
    // review, docs/reviews/known-issues-20261205.md). On the reference backend the single sample retreats the
    // balloon at once (layer .front, reason 挤压, overlap 0.316); the App's World keeps it on the normal layer
    // (overlap 0.281, reason 无) for that frame and the next ten. The same scenario runs in
    // ProductionReproTests.prodSingleDeepSampleDoesNotImmediatelyRetreat (Q12: an anti-false-retreat delay is
    // required for a single deep sample).

    // 4. 采样间穿越产生碰撞冲量
    /// 决策172：两次采样之间整段扫过气球的窗口（0.9 m 一帧，60 Hz 采样下的快速甩窗）要把气球推到窗口前方，
    /// 不能从球里穿过去。
    /// (Rewritten 2026-12-05 on the App's World, known-issue review, docs/reviews/known-issues-20261205.md.
    /// The window used to span y 0.6..1.0, sized for an older, smaller round. Today's round is 0.38 m tall
    /// (y 0.688..1.070 at this centroid on the App's World, 0.58..0.97 after the step on the reference), so its
    /// top lay outside the window's path and "every vertex past the window" was not a defined outcome. The
    /// window now spans the balloon's whole height with 5 cm to spare; the expectations are unchanged.
    /// Fixed 2026-12-06: with the whole-height window the per-vertex sweep pressed the whole outline onto the
    /// window's leading face and `stepOwned` threw selected_dry_reference (refused "nonpositive numerical area").
    /// That refused frame is now re-stepped with the window sweep carry (`PhysicsWorld.windowSweepCarry`,
    /// default 1, `windowSweepCarryCompression` 0): the body moves with the face as one piece and lands clear
    /// ahead of it.)
    @Test func testWindowCrossingBetweenSamplesProducesCollisionImpulse() throws {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 200
        settings.gravity = 0
        let p = try ProductionWorld(settings, seed: 1, display: display)
        let centre = Vector2(x: 1.2, y: 0.8)
        let id = try p.spawn(.round, at: centre)
        try p.world.translate(id: id, by: centre - p.body(id).centroid)
        p.world.setVelocity(of: id, .zero)
        let box = try p.body(id).boundingBox
        let crossing = WindowObstacle(id: 20, frame: BoardRect(x: 1.5, y: box.minY - 0.05, width: 0.06, height: box.height + 0.1),
                                      previousFrame: BoardRect(x: 0.6, y: box.minY - 0.05, width: 0.06, height: box.height + 0.1),
                                      velocity: Vector2(x: 54, y: 0))
        let snap = try p.step([], p.obstacles([crossing]))
        let body = try p.body(id)
        #expect(body.centerVelocity.x > 0.1)
        #expect(snap.balloons[0].layer == .normal)
        // 顶点被搬到窗口前沿之外
        #expect((body.positions.map { $0.x }.min()!) > 1.5)
    }

    /// Every family, both directions, on the App's World: a thin window spanning the balloon's height is
    /// flicked across it within one 60 Hz sample (0.9 m, 54 m/s), then stands still. Per R15 「连续窗口路径」
    /// and the v1 overview 「窗口的存在和运动会弹走气球」 the window knocks the balloon ahead; it neither passes
    /// through nor makes the World refuse the frame (before 2026-12-06 Round, Heart, Bunny, Notes and
    /// Rabbit-Cookie threw selected_dry_reference here). The balloon rests 20 frames first. It stays on the
    /// normal layer with a whole outline, wholly past the window and moving away from it; on the next frame
    /// no vertex is more than 1 mm inside the window. It then bounces off the screen edge back onto the
    /// still window at about 1 m/s; that impact sinks Bunny and Donut up to 2.2 mm for two frames (static
    /// window contact, not the sweep), so the rest of the second allows 3 mm.
    /// Open with the defaults: Donut and Treble never threw; their endpoint commit backs off half way
    /// toward the substep start, so they move about 0.35 m and the window lands beyond them (left behind).
    /// `PhysicsWorld.windowSweepCarryOnBackoff` (off, pending the user's decision) re-steps that frame with
    /// the carry; the next test checks it.
    @Test func testWindowFlickAcrossEveryFamilyKnocksItAhead() throws {
        try flickWindowAcrossEveryFamily(leftBehindByDefault: [.donut, .treble])
    }

    /// The same flick with `PhysicsWorld.windowSweepCarryOnBackoff` on: every family is knocked ahead.
    @Test func testWindowFlickAcrossEveryFamilyWithBackoffCarry() throws {
        let saved = PhysicsWorld.windowSweepCarryOnBackoff
        PhysicsWorld.windowSweepCarryOnBackoff = true
        defer { PhysicsWorld.windowSweepCarryOnBackoff = saved }
        try flickWindowAcrossEveryFamily(leftBehindByDefault: [])
    }

    private func flickWindowAcrossEveryFamily(leftBehindByDefault: Set<BalloonShape>) throws {
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 200
        settings.gravity = 0
        func area(_ p: [Vector2]) -> Double {
            var a = 0.0
            for i in p.indices { let q = p[(i + 1) % p.count]; a += p[i].x * q.y - q.x * p[i].y }
            return 0.5 * a
        }
        for shape in BalloonShape.allCases {
            for dir in [1.0, -1.0] {
                let p = try ProductionWorld(settings, seed: 1, display: display)
                let centre = Vector2(x: 1.2, y: 0.8)
                let id = try p.spawn(shape, at: centre)
                try p.world.translate(id: id, by: centre - p.body(id).centroid)
                p.world.setVelocity(of: id, .zero)
                for _ in 0..<20 { try p.step() }
                let before = try p.body(id)
                let box = before.boundingBox
                let outer = before.loopRanges[0]
                let area0 = area(Array(before.positions[outer.start..<(outer.start + outer.count)]))
                let width = 0.06
                let start = dir > 0 ? box.minX - 0.02 - width : box.maxX + 0.02
                func rect(_ x: Double) -> BoardRect { BoardRect(x: x, y: box.minY - 0.05, width: width, height: box.height + 0.1) }
                let landed = rect(start + dir * 0.9)
                let flick = WindowObstacle(id: 20, frame: landed, previousFrame: rect(start), velocity: Vector2(x: 54 * dir, y: 0))
                let label = "\(shape.rawValue) dir \(dir)"
                let snap = try p.step([], p.obstacles([flick]))
                let body = try p.body(id)
                let xs = body.positions.map(\.x)
                let velocity = body.centerVelocity.x * dir
                #expect(snap.balloons[0].layer == .normal, "\(label)")
                let ratio = area(Array(body.positions[outer.start..<(outer.start + outer.count)])) / area0
                #expect(ratio > 0.8, "\(label): outer area ratio \(ratio)")
                let still = WindowObstacle(id: 20, frame: landed, previousFrame: landed)
                for k in 1...60 {
                    let frame = try p.step([], p.obstacles([still]))
                    guard frame.balloons[0].layer == .normal else { continue }
                    let depth = try p.body(id).positions.map {
                        min($0.x - landed.minX, landed.maxX - $0.x, $0.y - landed.minY, landed.maxY - $0.y)
                    }.max()!
                    #expect(depth <= (k == 1 ? 0.001 : 0.003), "\(label): \(depth * 1000) mm inside the window at frame \(k)")
                }
                if leftBehindByDefault.contains(shape) {
                    withKnownIssue("Open, defaults: the endpoint back-off leaves \(shape.rawValue) behind a window flicked across it (PhysicsWorld.windowSweepCarryOnBackoff off; docs/reviews/known-issues-20261205.md)") {
                        #expect(dir > 0 ? xs.min()! > landed.minX : xs.max()! < landed.maxX, "\(label): outline left behind the window")
                    }
                } else {
                    #expect(dir > 0 ? xs.min()! > landed.minX : xs.max()! < landed.maxX, "\(label): outline left behind the window")
                    #expect(velocity > 0.1, "\(label): velocity along the flick \(velocity)")
                }
            }
        }
    }

    // 5. 持续挤压退避后返回
    /// 现行需求：用户 2026-10-30「被覆盖就直接触发退避」——两扇窗口在第一帧就出现并深压，属新窗口，
    /// 当帧就退避，不再等定时挤压；决策216 的最短停留 `minRetreatDwellSeconds` 是内部防闪机制，
    /// 从**进入退避那一帧**起算，仍须遵守；窗口挪走后回普通层。
    /// （2026-12-05 改判据：原用例在固定的第 20 帧才挪窗、再隔 2 帧断言仍在后层，
    /// 默认了旧的约 0.16 s 定时挤压入口；入口提前到第 1 帧后停留早已走满。现在挪窗紧接在进入退避之后。）
    @Test func testSustainedCompressionRetreatsThenReturns() throws {
        let world = makeWorld { s in
            s.gravity = 0
            s.maxSqueezeSlider = 20
            s.retreatBehindEnabled = true
            s.retreatBehindProbability = 100
            s.retreatFrontEnabled = false
        }
        let id = try spawn(world, at: Vector2(x: 1.15, y: 0.8))
        let left = WindowObstacle(id: 41, frame: BoardRect(x: 0.9, y: 0.5, width: 0.15, height: 0.6))
        let right = WindowObstacle(id: 42, frame: BoardRect(x: 1.25, y: 0.5, width: 0.15, height: 0.6))
        var entryFrame = -1
        for f in 1...60 {
            let snap = try step(world, obstacles([left, right]), frames: 1)
            if snap.balloons[0].layer == .behind { entryFrame = f; break }
            #expect(snap.balloons[0].layer == .normal, "第 \(f) 帧换到了 \(snap.balloons[0].layer)")
        }
        try #require(entryFrame > 0, "两窗夹住 60 帧仍未退到后方层")
        #expect((world.retreatState(of: id)!.blockerIDs) == ([41, 42]))

        let movedLeft = WindowObstacle(id: 41, frame: BoardRect(x: 0.1, y: 1.2, width: 0.15, height: 0.3))
        let movedRight = WindowObstacle(id: 42, frame: BoardRect(x: 2.0, y: 1.2, width: 0.15, height: 0.3))
        let dwell = RetreatStateMachine.minRetreatDwellSeconds
        let dt = 1.0 / 60.0
        var returnFrame = -1
        for f in 1...(Int((dwell / dt).rounded(.up)) + 60) {
            let snap = try step(world, obstacles([movedLeft, movedRight]), frames: 1)
            if snap.balloons[0].layer == .normal { returnFrame = f; break }
            #expect(snap.balloons[0].layer == .behind, "退避后第 \(f) 帧换到了 \(snap.balloons[0].layer)")
        }
        print("[world] sustained compression: entry frame \(entryFrame), return \(returnFrame) frames after entry")
        try #require(returnFrame > 0, "窗口挪走后仍没回到普通层")
        // 退避在进入那一帧的帧首（子步之前）生效，回层在回层那一帧的帧末判定，
        // 所以在后层模拟过的时间是进入帧本身加之后的 returnFrame 帧。
        #expect(Double(returnFrame + 1) * dt >= dwell - 1e-9,
                "最短停留 \(dwell) s 未满就回了普通层（进入后第 \(returnFrame) 帧）")
    }

    // 确定性：同一命令与障碍物序列产生逐位相同的快照
    //
    // Runs on the App's World (ProductionWorld, moved 2026-12-05, known-issue review,
    // docs/reviews/known-issues-20261205.md): the reference backend rejects the moving window at frame 17
    // (unsupported_moving_window), a hard gate the App's `.ownedProduction` World does not have. Same seed,
    // window path and commands (helium, one puff, a connection). Births are the App's positioned births at
    // fixed spots. Besides the wall-clock `stepDuration`, each World carries its own random
    // `ordinaryWorldEpoch` identity token (PhysicsWorld: `public let ordinaryWorldEpoch = UUID()`), which is
    // not simulation state; both are equalised before comparing.
    @Test func testDeterministicTrajectories() throws {
        func run() throws -> WorldSnapshot {
            var settings = PhysicsSettings()
            settings.maxBalloonCount = 200
            let p = try ProductionWorld(settings, seed: 99, display: DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6)))
            let window = WindowObstacle(id: 5, frame: BoardRect(x: 1.0, y: 0.2, width: 0.5, height: 0.5), cornerRadius: 0.01)
            var ids: [BalloonID] = []
            for x in [0.5, 1.2, 1.8, 2.1] { ids.append(try p.spawn(.round, at: Vector2(x: x, y: 1.1), obstacles: p.obstacles([window]))) }
            #expect(ids.count == 4)
            var snap = try p.step([.setGas(id: ids[0], species: .helium), .inflate(id: ids[1], mode: .once, cursor: nil),
                                   .connect(idA: ids[2], idB: ids[3])], p.obstacles([window]))
            var prev = window.frame
            for f in 0..<120 {
                let frame = BoardRect(x: 1.0 + 0.002 * Double(f + 1), y: 0.2, width: 0.5, height: 0.5)
                let w = WindowObstacle(id: 5, frame: frame, previousFrame: prev, velocity: Vector2(x: 0.12, y: 0), cornerRadius: 0.01)
                prev = frame
                snap = try p.step([], p.obstacles([w], timestamp: Double(f) / 60.0))
            }
            return snap
        }
        var a = try run(), b = try run()
        // stepDuration是墙上时钟耗时，不参与确定性比较；ordinaryWorldEpoch是每个世界实例自己的随机身份
        a.stepDuration = 0
        b.stepDuration = 0
        b.ordinaryWorldEpoch = a.ordinaryWorldEpoch
        #expect(a == b)
        #expect(a.balloons.count == 4)
        for bl in a.balloons { #expect(bl.lambdaPerVertex.allSatisfy { $0.isFinite && $0 <= Float(BalloonCalibration.lambdaMax) + 1e-4 }) }
    }

    // Q22：出生位置避开窗口，包围盒不与窗口相交；零初速度；标准气量
    @Test func testSpawnAvoidsWindowsAndStartsAtRest() throws {
        let world = makeWorld(seed: 3)
        let big = WindowObstacle(id: 7, frame: BoardRect(x: 0, y: 0, width: 1.4, height: 1.6))
        var snap = try world.step(realElapsed: 0, obstacles: obstacles([big]), commands: [.addBalloon(shape: .round, color: .rose, count: 6)])
        #expect(snap.balloons.count == 2, "at most two balloons spawn per tick")
        for _ in 0..<2 { snap = try world.step(realElapsed: 0, obstacles: obstacles([big]), commands: []) }
        #expect(snap.balloons.count == 6)
        for b in snap.balloons {
            let minX = b.vertices.map { Double($0.x) }.min()!
            #expect(minX > (1.4 - 1e-6), "balloon \(b.id) spawned inside the window")
            let body = world.body(of: b.id)!
            #expect(abs(body.maxSpeed() - 0) <= 1e-12)
            let gas = world.gasNetwork(of: b.id)!
            #expect(abs(gas.totalMoles - gas.standardMoles) <= gas.standardMoles * 1e-9)
        }
    }

    // 最大数量限制与移除
    @Test func testMaxCountAndRemoval() throws {
        let world = makeWorld { $0.maxBalloonCount = 3 }
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [.addBalloon(shape: .round, color: .ice, count: 5)])
        for _ in 0..<3 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: []) }
        #expect(snap.balloons.count == 3, "queue is dropped at the maximum count")
        let id = snap.balloons[0].id
        // 移除：解除边界后掉出显示器才销毁；这里直接把它搬到显示器外
        snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [.removeBalloon(id: id)])
        try world.translate(id: id, by: Vector2(x: 0, y: -5))
        snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [])
        #expect(snap.balloons.count == 2)
        #expect(!(snap.balloons.contains { $0.id == id }))
    }

    // 暂停与时间速度
    @Test func testPauseAndTimeScale() throws {
        let world = makeWorld { $0.gravity = 0 }
        let id = try spawn(world, at: Vector2(x: 1.2, y: 0.8), velocity: Vector2(x: 0.5, y: 0))
        let body = world.body(of: id)!
        let x0 = body.centroid.x
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [.pause])
        #expect(snap.isPaused)
        #expect(abs(body.centroid.x - x0) <= 1e-12)
        snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [.resume])
        #expect(!snap.isPaused)
        #expect(body.centroid.x > x0)
        #expect(snap.simTime > 0)
    }

    // 设置整包经命令传入：环境气压过渡后气球膨胀，过渡期间不爆散
    @Test func testApplySettingsTransitionsAmbientPressure() throws {
        let world = makeWorld { $0.gravity = 0 }
        let id = try spawn(world, at: Vector2(x: 1.2, y: 0.8))
        let body = world.body(of: id)!
        let a0 = body.regions[0].area
        var low = world.settings
        low.ambientPressure = 20_000
        low.majorChangeTransitionDuration = 1.0
        var snap = try step(world, obstacles(), frames: 1, commands: [.applySettings(low)])
        #expect(world.settings.ambientPressure == 20_000)
        #expect(world.currentEnvironment.pressure > 90_000, "transition has just begun")
        var maxBodyV = 0.0
        var maxNozzleV = 0.0
        let bodyIDs = Set(body.regions[0].vertexIDs)
        for _ in 0..<90 {
            snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [])
            for i in 0..<body.vertexCount {
                let v = body.velocities[i].length
                if bodyIDs.contains(i) { maxBodyV = max(maxBodyV, v) } else { maxNozzleV = max(maxNozzleV, v) }
            }
        }
        #expect(abs(world.currentEnvironment.pressure - 20_000) <= 1e-6)
        #expect(body.regions[0].area > (a0 * 1.3), "balloon expands at 0.2 atm")
        #expect(maxBodyV < 1.5, "body vertices stay within the 3.3 transition tolerance")
        // 气嘴区在0.2 atm下鼓成20倍面积的球，P1把结下的唇部也算进同一目标（见指引4.1决策37），允许更快的瞬态
        #expect(maxNozzleV < 5.0)
        #expect((snap.balloons[0].lambdaPerVertex.max()!) <= (Float(BalloonCalibration.lambdaMax) + 1e-4))
    }

    // 快照字段合理：逐顶点λ截断、s_key范围、接触法向存在
    @Test func testSnapshotFields() throws {
        let world = makeWorld()
        _ = try spawn(world, at: Vector2(x: 0.16, y: 0.8), velocity: Vector2(x: -0.5, y: 0))
        // 贴边界期间报告过接触法向即可：膜有了局部刚度之后（决策79）气球撞墙不再摊平，弹开得更早，
        // 固定在第10帧读数会正好落在已经离开墙面的时刻。
        var sawContact = 0
        var snap = try step(world, obstacles(), frames: 1)
        for _ in 0..<12 {
            snap = try step(world, obstacles(), frames: 1)
            sawContact = max(sawContact, snap.balloons[0].contactNormals.count)
        }
        let b = snap.balloons[0]
        #expect(b.vertices.count == 64)
        #expect(b.lambdaPerVertex.count == 64)
        #expect(b.regionShape.count == 2)
        for l in b.lambdaPerVertex { #expect(l <= Float(BalloonCalibration.lambdaMax)) }
        for s in b.regionShape { #expect(s >= -1 && s <= 1) }
        #expect(abs(b.regionShape[0] - 0) <= 0.15, "standard balloon has s_key near 0")
        #expect(sawContact > 0, "touching the left edge should report contact normals")
        #expect(b.pressureDeltaPa > 3000)
        #expect(b.pressureDeltaPa < 6000)
    }
    /// 充气时自动打结（需求方2026-09-15，默认开）：放空到自动解结后再充气会先打结；关掉设置则保持解结。
    @Test func testAutoTieOnInflate() throws {
        for autoTie in [true, false] {
            let world = makeWorld { $0.autoTieOnInflate = autoTie }
            let id = try spawn(world, at: Vector2(x: 1.2, y: 0.8))
            _ = try step(world, obstacles(), frames: 240, commands: [.inflate(id: id, mode: .toEmpty, cursor: nil)])
            #expect(!(world.body(of: id)!.isTied), "放空后应按Q24自动解结（autoTie \(autoTie)）")
            _ = try step(world, obstacles(), frames: 2, commands: [.inflate(id: id, mode: .toStandard, cursor: nil)])
            #expect((world.body(of: id)!.isTied) == autoTie, "充气时自动打结设置未生效（autoTie \(autoTie)）")
        }
    }

    /// 放空后开着气嘴充气会边充边喷气（设计行为）；自动打结开启时气量应能充回标准附近。
    @Test func testAutoTieKeepsGasIn() throws {
        let world = makeWorld { $0.autoTieOnInflate = true }
        let id = try spawn(world, at: Vector2(x: 1.2, y: 0.8))
        _ = try step(world, obstacles(), frames: 240, commands: [.inflate(id: id, mode: .toEmpty, cursor: nil)])
        let snap = try step(world, obstacles(), frames: 240, commands: [.inflate(id: id, mode: .toStandard, cursor: nil)])
        let b = snap.balloons.first { $0.id == id }!
        #expect(b.totalMoles > (0.5 * world.body(of: id)!.regions[0].standardVolume * PhysicsConstants.standardAtmosphere / (PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature)), "自动打结后应能充回标准气量量级")
    }

}
