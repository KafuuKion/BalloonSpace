import Testing
import Foundation
@testable import BalloonCore

/// P1.7：抓住、贴住、橡皮筋、共享气嘴粒子、打结与自动解结。
@Suite final class AttachmentTests {
    func makeWorld(seed: UInt64 = 7, configure: ((inout PhysicsSettings) -> Void)? = nil) -> (PhysicsWorld, ObstacleSnapshot) {
        var s = PhysicsSettings()
        configure?(&s)
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: seed))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))])
        return (world, obstacles)
    }

    func run(_ world: PhysicsWorld, _ obstacles: ObstacleSnapshot, seconds: Double, commands: [WorldCommand] = []) throws -> WorldSnapshot {
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        let frames = Int(seconds * 60) - 1
        for _ in 0..<max(frames, 0) { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        return snap
    }

    @Test func testGrabFollowsCursor() throws {
        let (world, obstacles) = makeWorld()
        var snap = try run(world, obstacles, seconds: 0.1, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons[0].id
        let body = try #require(world.body(of: id))
        let c = body.centroid
        let grabPoint = c + Vector2(x: 0.08, y: 0.05)
        let target = grabPoint + Vector2(x: 0.4, y: 0.3)
        snap = try run(world, obstacles, seconds: 1.0, commands: [.grabBegin(id: id, worldPoint: grabPoint), .grabMove(worldPoint: target)])
        #expect(snap.balloons[0].isGrabbed)
        let anchor = SoftAnchor.make(balloon: body, worldPoint: target)
        _ = anchor
        // 锚点附近顶点应在目标附近：取离目标最近顶点距离
        let nearest = body.positions.map { $0.distance(to: target) }.min()!
        #expect(nearest < 0.05)
        #expect(body.centroid.x > (c.x + 0.25))
        snap = try run(world, obstacles, seconds: 0.1, commands: [.grabEnd])
        #expect(!snap.balloons[0].isGrabbed)
    }

    @Test func testPinHoldsHeliumBalloonWithoutLockingRotation() throws {
        let (world, obstacles) = makeWorld()
        var snap = try run(world, obstacles, seconds: 0.1, commands: [.addBalloon(shape: .round, color: .rose, count: 1)])
        let id = snap.balloons[0].id
        let body = try #require(world.body(of: id))
        // 换成氦气：上浮
        snap = try run(world, obstacles, seconds: 0.1, commands: [.setGas(id: id, species: .helium)])
        let pinPoint = body.centroid + Vector2(x: 0.0, y: -0.14)  // 底部附近
        snap = try run(world, obstacles, seconds: 3.0, commands: [.pin(id: id, worldPoint: pinPoint)])
        #expect(snap.balloons[0].isPinned)
        let nearest = body.positions.map { $0.distance(to: pinPoint) }.min()!
        #expect(nearest < 0.02, "pinned point stays put")
        #expect(body.centroid.y > (pinPoint.y + 0.1), "helium balloon rises above the pin point")
        #expect(body.maxSpeed() < 0.5)
        snap = try run(world, obstacles, seconds: 0.1, commands: [.unpin(id: id)])
        #expect(!snap.balloons[0].isPinned)
    }

    @Test func testRubberBandIsUnilateralAndConservesMomentum() throws {
        let n = 64
        func make(_ c: Vector2) -> SoftBalloon {
            let g = ShapeBuilders.roundWithNozzle(bodyVertexCount: 60, radius: 0.1524, center: c)
            let body = Region(name: "body", kind: .chamber, vertexIDs: g.bodyIDs, standardArea: PolygonMath.signedArea(of: g.points, indices: g.bodyIDs), lambdaStd: BalloonCalibration.lambdaStd)
            let nozzle = Region(name: "nozzle", kind: .throat, vertexIDs: g.nozzleIDs, standardArea: PolygonMath.signedArea(of: g.points, indices: g.nozzleIDs), lambdaStd: 1.15)
            let b = SoftBalloon(positions: g.points, regions: [body, nozzle], nozzle: NozzleDescriptor(regionIndex: 1, chamberIndex: 0, knotA: g.knotA, knotB: g.knotB, lipA: g.lipA, lipB: g.lipB))
            body.moles = 0.6
            b.updateMasses(env: .standardAir, options: SolverOptions())
            return b
        }
        _ = n
        let a = make(.zero)
        let b = make(Vector2(x: 0.5, y: 0))
        // Provisional attachment projection only; neither body enters physics.
        try a.beginExplicitRebuild(reason: "numerical_helper_rubber_band_body_a")
        try b.beginExplicitRebuild(reason: "numerical_helper_rubber_band_body_b")
        let anchorA = SoftAnchor.knotMidpoint(balloon: a)
        let anchorB = SoftAnchor.knotMidpoint(balloon: b)
        let d0 = anchorA.position(in: a).distance(to: anchorB.position(in: b))
        let slack = RubberBand(id: 1, balloonA: 1, endpoint: .balloon(2), restLength: d0 + 0.1, stiffness: 1.0)
        let pa = a.positions, pb = b.positions
        slack.project(balloonA: a, anchorA: anchorA, balloonB: b, anchorB: anchorB, fixedPoint: nil, dt: 1.0 / 240.0)
        #expect(a.positions == pa)
        #expect(b.positions == pb)
        let taut = RubberBand(id: 2, balloonA: 1, endpoint: .balloon(2), restLength: d0 - 0.1, stiffness: 1.0)
        let m0 = a.momentum + b.momentum
        var comA = Vector2.zero, comB = Vector2.zero
        for i in 0..<a.vertexCount { comA += a.positions[i] * a.masses[i]; comB += b.positions[i] * b.masses[i] }
        taut.project(balloonA: a, anchorA: anchorA, balloonB: b, anchorB: anchorB, fixedPoint: nil, dt: 1.0 / 240.0)
        let d1 = anchorA.position(in: a).distance(to: anchorB.position(in: b))
        #expect(d1 < d0)
        #expect(d1 > (d0 - 0.1), "1 N/m的橡皮筋在一个子步内只应拉近一点")
        // 位置修正的质量加权和为零（等价于动量守恒）
        var comA1 = Vector2.zero, comB1 = Vector2.zero
        for i in 0..<a.vertexCount { comA1 += a.positions[i] * a.masses[i]; comB1 += b.positions[i] * b.masses[i] }
        #expect(abs(((comA1 + comB1 - comA - comB).length) - 0) <= 1e-12)
        _ = m0
        #expect(a.provenanceCommittedGeneration == 0)
        #expect(b.provenanceCommittedGeneration == 0)
        #expect(a.terminalConstraintCalls == 0)
        #expect(b.terminalConstraintCalls == 0)
    }

    @Test func testSharedNozzleNodeMergesKnotsAndConservesMass() throws {
        let (world, obstacles) = makeWorld()
        var snap = try run(world, obstacles, seconds: 0.1, commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
        let ids = snap.balloons.map { $0.id }
        let a = try #require(world.body(of: ids[0])), b = try #require(world.body(of: ids[1]))
        let massBefore = a.totalMass + b.totalMass
        snap = try run(world, obstacles, seconds: 1.5, commands: [.bindForever(ids: ids)])
        #expect(snap.sharedNozzleNodes.count == 1)
        #expect((snap.sharedNozzleNodes[0].members.sorted()) == ids.sorted())
        let ka = a.positions[a.nozzle!.knotA], kb = b.positions[b.nozzle!.knotB]
        #expect(ka.distance(to: kb) < (1e-9), "shared particle: all knot vertices coincide")
        // 顶点质量含随体积变化的附加质量，靠拢挤压后体积略变，放宽到2%
        #expect(abs((a.totalMass + b.totalMass) - massBefore) <= massBefore * 0.02)
        #expect((max(a.maxSpeed(), b.maxSpeed())) < 3.0)
        let node = SharedNozzleNode(members: ids)
        let expected = a.masses[a.nozzle!.knotA] + a.masses[a.nozzle!.knotB] + b.masses[b.nozzle!.knotA] + b.masses[b.nozzle!.knotB]
        #expect(abs(node.mass(balloons: [ids[0]: a, ids[1]: b]) - expected) <= 1e-12)
        snap = try run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0]], kinds: .all)])
        #expect(snap.sharedNozzleNodes.count == 0)
    }

    /// 决策150：橡皮筋的珠子链要垂坠，且垂坠量随松弛量单调增。
    /// 链是**单向**的（只在拉长时投影），所以松弛量就是垂坠的唯一来源。
    @Test func testRopeSagsAndDeepensWithSlack() throws {
        /// 连一根橡皮筋跑若干秒，返回「中间珠子相对两端连线的最大下垂量」（米）。
        func sag(slack: Double) throws -> Double {
            let (world, obstacles) = makeWorld { $0.rubberBandSlack = slack }
            var snap = try run(world, obstacles, seconds: 0.5, commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
            let ids = snap.balloons.map { $0.id }.sorted()
            #expect(ids.count == 2)
            // 把两只球拉开摆平，免得它们叠在一起
            let a = try #require(world.debugBody(of: ids[0])), b = try #require(world.debugBody(of: ids[1]))
            try world.translate(id: ids[0], by: Vector2(x: 0.7, y: 1.1) - a.centroid)
            try world.translate(id: ids[1], by: Vector2(x: 1.7, y: 1.1) - b.centroid)
            world.setVelocity(of: ids[0], .zero)
            world.setVelocity(of: ids[1], .zero)
            // 两端都贴住：自然长度是建连那一刻的两端距离，球要是自己飘走，绳子会因为「两端靠近」而松，
            // 那就不是松弛量在起作用了（第一版对照组正是栽在这里：不给富余也垂了146 mm）
            snap = try run(world, obstacles, seconds: 2.0, commands: [
                .pin(id: ids[0], worldPoint: Vector2(x: 0.7, y: 1.1)),
                .pin(id: ids[1], worldPoint: Vector2(x: 1.7, y: 1.1)),
                .connect(idA: ids[0], idB: ids[1]),
            ])
            let c = try #require(snap.connections.first)
            #expect(!c.points.isEmpty, "快照要带珠子")
            let pa = c.endpointA, pb = c.endpointB
            var worst = 0.0
            for (k, p) in c.points.enumerated() {
                let t = Double(k + 1) / Double(c.points.count + 1)
                let chordY = Double(pa.y) + (Double(pb.y) - Double(pa.y)) * t
                worst = Swift.max(worst, chordY - Double(p.y))
            }
            return worst
        }

        let tight = try sag(slack: 0.0)
        let loose = try sag(slack: 0.15)
        let looser = try sag(slack: 0.40)
        #expect(loose > tight, "给了富余就该垂下来")
        #expect(looser > loose, "富余越大垂得越多")
        #expect((looser - tight) > 0.05, "0.40与0的差要看得出来")
    }

    // testRopeDoesNotMoveTheBalloons was retired 2026-12-05 (known-issue review,
    // docs/reviews/known-issues-20261205.md). It pinned decision 150's one-way bead chain: the chain never
    // entered the substeps, so a connected and an unconnected run stayed bit-identical. Ordinary connections
    // now use the live material rope (PhysicsWorld `ensureMaterialRope`: "Ordinary connections use the same
    // live chain before any pointer gesture"), and the current requirement R16
    // (docs/requirements/confirmed-current.md) asks the rope to act on its ends: 「中段拖弯带动两端、松手回弹」.
    // On the App's World connecting two rounds moves them (measured 419 mm centroid difference from the
    // unconnected run after 2 s), as a two-way rope must. R16 is guarded by the test below.

    /// R16「中段拖弯带动两端、松手回弹」on the App's World: drag the middle of the rope between two rounds
    /// 0.25 m sideways and hold it; both balloons must be pulled along, and after release the bend must spring
    /// back (the chord offset of the rope's middle falls below half of the held bend within one second).
    @Test func testRopeMidpointDragPullsBothEndsAndSpringsBack() throws {
        var settings = PhysicsSettings()
        settings.gravity = 0
        let p = try ProductionWorld(settings, seed: 7, display: DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6)))
        let a = try p.spawn(.round, at: Vector2(x: 0.9, y: 0.8))
        let b = try p.spawn(.round, at: Vector2(x: 1.6, y: 0.8))
        for _ in 0..<30 { try p.step() }
        var snap = try p.step([.connect(idA: a, idB: b)])
        for _ in 0..<60 { snap = try p.step() }
        let connection = try #require(snap.connections.first, "the rope was not created")
        let cid = try #require(connection.id)
        func chordOffset() -> Double {
            let pts = p.world.ropeMidpointPositions(connectionID: cid)!
            let e0 = pts.first!, e1 = pts.last!, m = pts[pts.count / 2]
            let d = (e1 - e0).normalized(or: Vector2(x: 1, y: 0))
            let r = m - e0
            return abs(r.x * d.y - r.y * d.x)
        }
        let ca = try p.body(a).centroid, cb = try p.body(b).centroid
        let rope = try #require(p.world.ropeMidpointPositions(connectionID: cid), "no live rope chain")
        let m0 = rope[rope.count / 2]
        let lease = try #require(p.world.beginRopeMidpointDrag(connectionID: cid, materialS: 0.5, pointer: m0))
        var sequence: UInt64 = 0
        for k in 1...60 {
            sequence += 1
            _ = p.world.moveRopeMidpointDrag(lease, pointer: m0 + Vector2(x: 0, y: 0.25 * Swift.min(Double(k) / 30.0, 1.0)),
                                             sequence: sequence)
            try p.step()
        }
        let da = try p.body(a).centroid - ca, db = try p.body(b).centroid - cb
        let held = chordOffset()
        _ = p.world.endRopeMidpointDrag(lease)
        var smallest = held
        for _ in 0..<60 { try p.step(); smallest = Swift.min(smallest, chordOffset()) }
        print("[rope] ends moved A \(da.y * 1000) mm, B \(db.y * 1000) mm; bend held \(held * 1000) mm, smallest within 1 s of release \(smallest * 1000) mm")
        #expect(da.y > 0.05 && db.y > 0.05, "dragging the rope's middle did not pull both ends (A \(da.y * 1000) mm, B \(db.y * 1000) mm)")
        #expect(held > 0.05, "the dragged rope is not bent (\(held * 1000) mm)")
        #expect(smallest < held * 0.5, "the bend did not spring back after release (\(held * 1000) -> \(smallest * 1000) mm)")
    }

    /// IF-4：按种类解除。原来`disconnect(id:)`逐球一刀切，
    /// 「解除所有气球与气球的连接」会连同一只球的窗口橡皮筋与「永远在一起」一起抹掉。
    @Test func testDisconnectOnlyRemovesRequestedKinds() throws {
        let (world, _) = makeWorld()
        let window = WindowObstacle(id: 5, frame: BoardRect(x: 2.0, y: 0.05, width: 0.3, height: 0.3), cornerRadius: 0.01)
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))],
                                         windows: [window])
        var snap = try run(world, obstacles, seconds: 0.5, commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
        let ids = snap.balloons.map { $0.id }
        #expect(ids.count == 2)
        snap = try run(world, obstacles, seconds: 0.1, commands: [
            .connect(idA: ids[0], idB: ids[1]),
            .connectToWindow(id: ids[0], windowID: 5, localPoint: Vector2(x: 0.15, y: 0.15)),
            .bindForever(ids: ids),
        ])
        #expect((snap.connections.filter { $0.kind == .rubberBandBalloon }.count) == 1)
        #expect((snap.connections.filter { $0.kind == .rubberBandWindow }.count) == 1)
        #expect(snap.sharedNozzleNodes.count == 1)

        snap = try run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0]], kinds: .rubberBandBalloon)])
        #expect((snap.connections.filter { $0.kind == .rubberBandBalloon }.count) == 0)
        #expect((snap.connections.filter { $0.kind == .rubberBandWindow }.count) == 1, "窗口橡皮筋不该被误伤")
        #expect(snap.sharedNozzleNodes.count == 1, "「永远在一起」不该被误伤")

        snap = try run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0]], kinds: .rubberBandWindow)])
        #expect(snap.connections.count == 0)
        #expect(snap.sharedNozzleNodes.count == 1)

        snap = try run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0]], kinds: .sharedNozzle)])
        #expect(snap.sharedNozzleNodes.count == 0)
    }

    @Test func testConfirmedWindowRemovalDropsOnlyItsConnection() throws {
        let (world, base) = makeWorld()
        let window = WindowObstacle(id: 5, frame: BoardRect(x: 2, y: 0.05, width: 0.3, height: 0.3))
        let linked = ObstacleSnapshot(displays: base.displays, windows: [window])
        let born = try run(world, linked, seconds: 0.1, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = try #require(born.balloons.first?.id)
        let connected = try run(world, linked, seconds: 0.1, commands: [
            .connectToWindow(id: id, windowID: 5, localPoint: Vector2(x: 0.15, y: 0.15))])
        #expect((connected.connections.filter { $0.kind == .rubberBandWindow }.count) == 1)
        let hidden = try world.step(realElapsed: 1.0 / 60.0,
                                obstacles: ObstacleSnapshot(displays: base.displays), commands: [])
        #expect((hidden.connections.filter { $0.kind == .rubberBandWindow }.count) == 1)
        let removed = try world.step(realElapsed: 1.0 / 60.0,
                                 obstacles: ObstacleSnapshot(displays: base.displays, removedWindowIDs: [5]), commands: [])
        #expect(!(removed.connections.contains { $0.kind == .rubberBandWindow }))
    }

    /// 需求方2026-09-16「解除全部连接」：多选执行时要覆盖选区内所有气球的所有连接，
    /// 而且橡皮筋的**两端**都算（只看`balloonA`会漏掉作为对端的那一只）。
    @Test func testDisconnectCoversEverySelectedBalloonAndBothBandEnds() throws {
        let (world, obstacles) = makeWorld()
        var snap = try run(world, obstacles, seconds: 1.0, commands: [.addBalloon(shape: .round, color: .ice, count: 4)])
        let ids = snap.balloons.map { $0.id }.sorted()
        #expect(ids.count == 4)
        snap = try run(world, obstacles, seconds: 0.1, commands: [
            .connect(idA: ids[0], idB: ids[1]),
            .connect(idA: ids[2], idB: ids[3]),
            .bindForever(ids: [ids[0], ids[2]]),
        ])
        #expect(snap.connections.count == 2)
        #expect(snap.sharedNozzleNodes.count == 1)

        // 只点名两根橡皮筋的**对端**：两根都该断，共享气嘴不受影响
        snap = try run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[1], ids[3]], kinds: .all)])
        #expect(snap.connections.count == 0)
        #expect(snap.sharedNozzleNodes.count == 1)

        snap = try run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0], ids[2]], kinds: .all)])
        #expect(snap.sharedNozzleNodes.count == 0)
    }

    @Test func testKnotTiedThenAutoUntiesWhenEmpty() throws {
        let (world, obstacles) = makeWorld()
        var snap = try run(world, obstacles, seconds: 0.2, commands: [.addBalloon(shape: .round, color: .cream, count: 1)])
        let id = snap.balloons[0].id
        let body = try #require(world.body(of: id))
        #expect(snap.balloons[0].nozzle.isTied)
        // 打结后结口保留宽度而不是捏成一个点（决策154）：真实气球打结后是一小团橡胶，
        // 捏成一点之后气嘴只剩一根刺，notes那种共线尖端还会因为零面积而站不住
        let nz = try #require(body.nozzle)
        let gap = body.positions[nz.knotA].distance(to: body.positions[nz.knotB])
        #expect(nz.knotWidthRatio > 0, "资产应当给出结口宽度比例")
        let want = nz.knotWidth(body.positions)
        #expect(abs(gap - want) <= want * 0.05, "打结约束应当把两点稳在结口宽度上")
        // 结口宽度是**比例**而不是固定米数（决策163）：气嘴放空时缩到标准态的约四分之一，
        // 固定米数会把结口撑得比周围的气嘴还宽、区域翻转。
        // **基准由唇宽改成颈根宽**（决策168）：唇端也要能被约束之后，拿唇宽当基准就成了自指。
        let root = nz.rootWidth(body.positions)
        #expect(abs((want / root) - nz.knotWidthRatio) <= 1e-9)
        #expect(nz.knotWidthRatio > 0.4, "round实测结口约为颈根宽的0.68倍")
        #expect(nz.knotWidthRatio < 1.2)
        snap = try run(world, obstacles, seconds: 1.5, commands: [.inflate(id: id, mode: .toEmpty, cursor: nil)])
        // 放空后结口宽度必须跟着气嘴一起缩小，否则会把气嘴撑翻
        if let empty = world.body(of: id), let nz2 = empty.nozzle {
            #expect(nz2.knotWidth(empty.positions) < want, "放空后结口宽度要随唇宽一起缩")
        }
        #expect(!snap.balloons[0].nozzle.isTied, "Q24: auto untie below 1% standard moles")
        #expect(snap.balloons[0].totalMoles < (0.01 * (world.gasNetwork(of: id)?.standardMoles ?? 1)))
        snap = try run(world, obstacles, seconds: 0.1, commands: [.tieNozzle(id: id)])
        #expect(snap.balloons[0].nozzle.isTied)
    }
}

// MARK: - 结口的软性三角形：机制可用但默认关闭（决策170）

extension AttachmentTests {
    /// 需求方2026-09-17：「结口宽度符合预期，但我没有看到结口处的软性三角形」。
    /// 成因查明：决策154 只让两个**结**顶点分开，结之外的唇端没人管，气压把它撑成平头方桩。
    ///
    /// **用硬位置约束收唇端的做法已经证伪并回退**（决策170）：物理上三角确实做出来了
    /// （颈根16.11 mm、结口10.88 mm、唇端2.42 mm），但它让notes在外力下自转不停
    /// （角动量21倍增长、松手后还继续涨3秒、最后停在-1.68 rad/s）。注入点在**形状匹配的目标改写**，
    /// 那条路径只扣净力、不扣净力矩。所以`knotTipRatio`默认为0，三角改走几何路线（气嘴末端加厚）。
    ///
    /// 这个用例钉的是**当前的真实状态**：机制在、默认关、开启时确实能收出三角。
    @Test func testKnotTipConstraintIsAvailableButOffByDefault() throws {
        #expect(MeshInstantiation.knotTipRatio == 0, "默认必须关闭，否则notes在外力下会自转（决策170）")

        let (world, obstacles) = makeWorld()
        let snap = try run(world, obstacles, seconds: 0.6,
                       commands: [.addBalloon(shape: .round, color: .cream, count: 1)])
        let body = try #require(world.body(of: snap.balloons[0].id))
        let nz = try #require(body.nozzle)
        #expect(nz.rootA >= 0, "颈根顶点要给出来，两条宽度约束都以它为基准")
        #expect(nz.knotWidthRatio > 0, "结口宽度（决策154、163）仍然生效")
        #expect(nz.tipWidthRatio == 0, "唇端约束默认不生效")
        #expect(nz.tipWidth(body.positions) == 0)

        // 机制本身可用：临时打开就能收出三角。跑完恢复默认值，别污染同进程的其他用例。
        let saved = MeshInstantiation.knotTipRatio
        MeshInstantiation.knotTipRatio = 0.30
        defer { MeshInstantiation.knotTipRatio = saved }
        let (w2, o2) = makeWorld()
        let s2 = try run(w2, o2, seconds: 0.6, commands: [.addBalloon(shape: .round, color: .cream, count: 1)])
        let b2 = try #require(w2.body(of: s2.balloons[0].id))
        let nz2 = try #require(b2.nozzle)
        let knot = b2.positions[nz2.knotA].distance(to: b2.positions[nz2.knotB])
        let tip = b2.positions[nz2.lipA].distance(to: b2.positions[nz2.lipB])
        #expect(nz2.tipWidthRatio > 0)
        #expect(tip < (knot * 0.6), "打开后唇端要明显窄于结口（实测约2.4 mm对10.9 mm）")
    }
}
