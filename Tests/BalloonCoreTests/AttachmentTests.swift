import XCTest
@testable import BalloonCore

/// P1.7：抓住、贴住、橡皮筋、共享气嘴粒子、打结与自动解结。
final class AttachmentTests: XCTestCase {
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

    func testGrabFollowsCursor() throws {
        let (world, obstacles) = makeWorld()
        var snap = try run(world, obstacles, seconds: 0.1, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons[0].id
        let body = try XCTUnwrap(world.body(of: id))
        let c = body.centroid
        let grabPoint = c + Vector2(x: 0.08, y: 0.05)
        let target = grabPoint + Vector2(x: 0.4, y: 0.3)
        snap = try run(world, obstacles, seconds: 1.0, commands: [.grabBegin(id: id, worldPoint: grabPoint), .grabMove(worldPoint: target)])
        XCTAssertTrue(snap.balloons[0].isGrabbed)
        let anchor = SoftAnchor.make(balloon: body, worldPoint: target)
        _ = anchor
        // 锚点附近顶点应在目标附近：取离目标最近顶点距离
        let nearest = body.positions.map { $0.distance(to: target) }.min()!
        XCTAssertLessThan(nearest, 0.05)
        XCTAssertGreaterThan(body.centroid.x, c.x + 0.25)
        snap = try run(world, obstacles, seconds: 0.1, commands: [.grabEnd])
        XCTAssertFalse(snap.balloons[0].isGrabbed)
    }

    func testPinHoldsHeliumBalloonWithoutLockingRotation() throws {
        let (world, obstacles) = makeWorld()
        var snap = try run(world, obstacles, seconds: 0.1, commands: [.addBalloon(shape: .round, color: .rose, count: 1)])
        let id = snap.balloons[0].id
        let body = try XCTUnwrap(world.body(of: id))
        // 换成氦气：上浮
        snap = try run(world, obstacles, seconds: 0.1, commands: [.setGas(id: id, species: .helium)])
        let pinPoint = body.centroid + Vector2(x: 0.0, y: -0.14)  // 底部附近
        snap = try run(world, obstacles, seconds: 3.0, commands: [.pin(id: id, worldPoint: pinPoint)])
        XCTAssertTrue(snap.balloons[0].isPinned)
        let nearest = body.positions.map { $0.distance(to: pinPoint) }.min()!
        XCTAssertLessThan(nearest, 0.02, "pinned point stays put")
        XCTAssertGreaterThan(body.centroid.y, pinPoint.y + 0.1, "helium balloon rises above the pin point")
        XCTAssertLessThan(body.maxSpeed(), 0.5)
        snap = try run(world, obstacles, seconds: 0.1, commands: [.unpin(id: id)])
        XCTAssertFalse(snap.balloons[0].isPinned)
    }

    func testRubberBandIsUnilateralAndConservesMomentum() throws {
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
        XCTAssertEqual(a.positions, pa)
        XCTAssertEqual(b.positions, pb)
        let taut = RubberBand(id: 2, balloonA: 1, endpoint: .balloon(2), restLength: d0 - 0.1, stiffness: 1.0)
        let m0 = a.momentum + b.momentum
        var comA = Vector2.zero, comB = Vector2.zero
        for i in 0..<a.vertexCount { comA += a.positions[i] * a.masses[i]; comB += b.positions[i] * b.masses[i] }
        taut.project(balloonA: a, anchorA: anchorA, balloonB: b, anchorB: anchorB, fixedPoint: nil, dt: 1.0 / 240.0)
        let d1 = anchorA.position(in: a).distance(to: anchorB.position(in: b))
        XCTAssertLessThan(d1, d0)
        XCTAssertGreaterThan(d1, d0 - 0.1, "1 N/m的橡皮筋在一个子步内只应拉近一点")
        // 位置修正的质量加权和为零（等价于动量守恒）
        var comA1 = Vector2.zero, comB1 = Vector2.zero
        for i in 0..<a.vertexCount { comA1 += a.positions[i] * a.masses[i]; comB1 += b.positions[i] * b.masses[i] }
        XCTAssertEqual((comA1 + comB1 - comA - comB).length, 0, accuracy: 1e-12)
        _ = m0
        XCTAssertEqual(a.provenanceCommittedGeneration, 0)
        XCTAssertEqual(b.provenanceCommittedGeneration, 0)
        XCTAssertEqual(a.terminalConstraintCalls, 0)
        XCTAssertEqual(b.terminalConstraintCalls, 0)
    }

    func testSharedNozzleNodeMergesKnotsAndConservesMass() throws {
        let (world, obstacles) = makeWorld()
        var snap = try run(world, obstacles, seconds: 0.1, commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
        let ids = snap.balloons.map { $0.id }
        let a = try XCTUnwrap(world.body(of: ids[0])), b = try XCTUnwrap(world.body(of: ids[1]))
        let massBefore = a.totalMass + b.totalMass
        snap = try run(world, obstacles, seconds: 1.5, commands: [.bindForever(ids: ids)])
        XCTAssertEqual(snap.sharedNozzleNodes.count, 1)
        XCTAssertEqual(snap.sharedNozzleNodes[0].members.sorted(), ids.sorted())
        let ka = a.positions[a.nozzle!.knotA], kb = b.positions[b.nozzle!.knotB]
        XCTAssertLessThan(ka.distance(to: kb), 1e-9, "shared particle: all knot vertices coincide")
        // 顶点质量含随体积变化的附加质量，靠拢挤压后体积略变，放宽到2%
        XCTAssertEqual(a.totalMass + b.totalMass, massBefore, accuracy: massBefore * 0.02)
        XCTAssertLessThan(max(a.maxSpeed(), b.maxSpeed()), 3.0)
        let node = SharedNozzleNode(members: ids)
        let expected = a.masses[a.nozzle!.knotA] + a.masses[a.nozzle!.knotB] + b.masses[b.nozzle!.knotA] + b.masses[b.nozzle!.knotB]
        XCTAssertEqual(node.mass(balloons: [ids[0]: a, ids[1]: b]), expected, accuracy: 1e-12)
        snap = try run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0]], kinds: .all)])
        XCTAssertEqual(snap.sharedNozzleNodes.count, 0)
    }

    /// 决策150：橡皮筋的珠子链要垂坠，且垂坠量随松弛量单调增。
    /// 链是**单向**的（只在拉长时投影），所以松弛量就是垂坠的唯一来源。
    func testRopeSagsAndDeepensWithSlack() throws {
        /// 连一根橡皮筋跑若干秒，返回「中间珠子相对两端连线的最大下垂量」（米）。
        func sag(slack: Double) throws -> Double {
            let (world, obstacles) = makeWorld { $0.rubberBandSlack = slack }
            var snap = try run(world, obstacles, seconds: 0.5, commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
            let ids = snap.balloons.map { $0.id }.sorted()
            XCTAssertEqual(ids.count, 2)
            // 把两只球拉开摆平，免得它们叠在一起
            let a = try XCTUnwrap(world.debugBody(of: ids[0])), b = try XCTUnwrap(world.debugBody(of: ids[1]))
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
            let c = try XCTUnwrap(snap.connections.first)
            XCTAssertFalse(c.points.isEmpty, "快照要带珠子")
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
        XCTAssertGreaterThan(loose, tight, "给了富余就该垂下来")
        XCTAssertGreaterThan(looser, loose, "富余越大垂得越多")
        XCTAssertGreaterThan(looser - tight, 0.05, "0.40与0的差要看得出来")
    }

    /// 决策150的核心承诺：珠子链是单向的，气球轨迹不受它影响。
    /// 同一个种子跑两遍，一遍连橡皮筋一遍不连，气球顶点应当逐位相同。
    func testRopeDoesNotMoveTheBalloons() throws {
        func vertices(connected: Bool) throws -> [SIMD2<Float>] {
            let (world, obstacles) = makeWorld()
            var snap = try run(world, obstacles, seconds: 0.5, commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
            let ids = snap.balloons.map { $0.id }.sorted()
            let commands: [WorldCommand] = connected ? [.connect(idA: ids[0], idB: ids[1])] : []
            snap = try run(world, obstacles, seconds: 2.0, commands: commands)
            return snap.balloons.sorted { $0.id < $1.id }.flatMap { $0.vertices }
        }
        XCTAssertEqual(try vertices(connected: false), try vertices(connected: true),
                       "珠子链不进子步、不推气球，轨迹必须逐位相同")
    }

    /// IF-4：按种类解除。原来`disconnect(id:)`逐球一刀切，
    /// 「解除所有气球与气球的连接」会连同一只球的窗口橡皮筋与「永远在一起」一起抹掉。
    func testDisconnectOnlyRemovesRequestedKinds() throws {
        let (world, _) = makeWorld()
        let window = WindowObstacle(id: 5, frame: BoardRect(x: 2.0, y: 0.05, width: 0.3, height: 0.3), cornerRadius: 0.01)
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))],
                                         windows: [window])
        var snap = try run(world, obstacles, seconds: 0.5, commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
        let ids = snap.balloons.map { $0.id }
        XCTAssertEqual(ids.count, 2)
        snap = try run(world, obstacles, seconds: 0.1, commands: [
            .connect(idA: ids[0], idB: ids[1]),
            .connectToWindow(id: ids[0], windowID: 5, localPoint: Vector2(x: 0.15, y: 0.15)),
            .bindForever(ids: ids),
        ])
        XCTAssertEqual(snap.connections.filter { $0.kind == .rubberBandBalloon }.count, 1)
        XCTAssertEqual(snap.connections.filter { $0.kind == .rubberBandWindow }.count, 1)
        XCTAssertEqual(snap.sharedNozzleNodes.count, 1)

        snap = try run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0]], kinds: .rubberBandBalloon)])
        XCTAssertEqual(snap.connections.filter { $0.kind == .rubberBandBalloon }.count, 0)
        XCTAssertEqual(snap.connections.filter { $0.kind == .rubberBandWindow }.count, 1, "窗口橡皮筋不该被误伤")
        XCTAssertEqual(snap.sharedNozzleNodes.count, 1, "「永远在一起」不该被误伤")

        snap = try run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0]], kinds: .rubberBandWindow)])
        XCTAssertEqual(snap.connections.count, 0)
        XCTAssertEqual(snap.sharedNozzleNodes.count, 1)

        snap = try run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0]], kinds: .sharedNozzle)])
        XCTAssertEqual(snap.sharedNozzleNodes.count, 0)
    }

    func testConfirmedWindowRemovalDropsOnlyItsConnection() throws {
        let (world, base) = makeWorld()
        let window = WindowObstacle(id: 5, frame: BoardRect(x: 2, y: 0.05, width: 0.3, height: 0.3))
        let linked = ObstacleSnapshot(displays: base.displays, windows: [window])
        let born = try run(world, linked, seconds: 0.1, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = try XCTUnwrap(born.balloons.first?.id)
        let connected = try run(world, linked, seconds: 0.1, commands: [
            .connectToWindow(id: id, windowID: 5, localPoint: Vector2(x: 0.15, y: 0.15))])
        XCTAssertEqual(connected.connections.filter { $0.kind == .rubberBandWindow }.count, 1)
        let hidden = try world.step(realElapsed: 1.0 / 60.0,
                                obstacles: ObstacleSnapshot(displays: base.displays), commands: [])
        XCTAssertEqual(hidden.connections.filter { $0.kind == .rubberBandWindow }.count, 1)
        let removed = try world.step(realElapsed: 1.0 / 60.0,
                                 obstacles: ObstacleSnapshot(displays: base.displays, removedWindowIDs: [5]), commands: [])
        XCTAssertFalse(removed.connections.contains { $0.kind == .rubberBandWindow })
    }

    /// 需求方2026-09-16「解除全部连接」：多选执行时要覆盖选区内所有气球的所有连接，
    /// 而且橡皮筋的**两端**都算（只看`balloonA`会漏掉作为对端的那一只）。
    func testDisconnectCoversEverySelectedBalloonAndBothBandEnds() throws {
        let (world, obstacles) = makeWorld()
        var snap = try run(world, obstacles, seconds: 1.0, commands: [.addBalloon(shape: .round, color: .ice, count: 4)])
        let ids = snap.balloons.map { $0.id }.sorted()
        XCTAssertEqual(ids.count, 4)
        snap = try run(world, obstacles, seconds: 0.1, commands: [
            .connect(idA: ids[0], idB: ids[1]),
            .connect(idA: ids[2], idB: ids[3]),
            .bindForever(ids: [ids[0], ids[2]]),
        ])
        XCTAssertEqual(snap.connections.count, 2)
        XCTAssertEqual(snap.sharedNozzleNodes.count, 1)

        // 只点名两根橡皮筋的**对端**：两根都该断，共享气嘴不受影响
        snap = try run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[1], ids[3]], kinds: .all)])
        XCTAssertEqual(snap.connections.count, 0)
        XCTAssertEqual(snap.sharedNozzleNodes.count, 1)

        snap = try run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0], ids[2]], kinds: .all)])
        XCTAssertEqual(snap.sharedNozzleNodes.count, 0)
    }

    func testKnotTiedThenAutoUntiesWhenEmpty() throws {
        let (world, obstacles) = makeWorld()
        var snap = try run(world, obstacles, seconds: 0.2, commands: [.addBalloon(shape: .round, color: .cream, count: 1)])
        let id = snap.balloons[0].id
        let body = try XCTUnwrap(world.body(of: id))
        XCTAssertTrue(snap.balloons[0].nozzle.isTied)
        // 打结后结口保留宽度而不是捏成一个点（决策154）：真实气球打结后是一小团橡胶，
        // 捏成一点之后气嘴只剩一根刺，notes那种共线尖端还会因为零面积而站不住
        let nz = try XCTUnwrap(body.nozzle)
        let gap = body.positions[nz.knotA].distance(to: body.positions[nz.knotB])
        XCTAssertGreaterThan(nz.knotWidthRatio, 0, "资产应当给出结口宽度比例")
        let want = nz.knotWidth(body.positions)
        XCTAssertEqual(gap, want, accuracy: want * 0.05, "打结约束应当把两点稳在结口宽度上")
        // 结口宽度是**比例**而不是固定米数（决策163）：气嘴放空时缩到标准态的约四分之一，
        // 固定米数会把结口撑得比周围的气嘴还宽、区域翻转。
        // **基准由唇宽改成颈根宽**（决策168）：唇端也要能被约束之后，拿唇宽当基准就成了自指。
        let root = nz.rootWidth(body.positions)
        XCTAssertEqual(want / root, nz.knotWidthRatio, accuracy: 1e-9)
        XCTAssertGreaterThan(nz.knotWidthRatio, 0.4, "round实测结口约为颈根宽的0.68倍")
        XCTAssertLessThan(nz.knotWidthRatio, 1.2)
        snap = try run(world, obstacles, seconds: 1.5, commands: [.inflate(id: id, mode: .toEmpty, cursor: nil)])
        // 放空后结口宽度必须跟着气嘴一起缩小，否则会把气嘴撑翻
        if let empty = world.body(of: id), let nz2 = empty.nozzle {
            XCTAssertLessThan(nz2.knotWidth(empty.positions), want,
                              "放空后结口宽度要随唇宽一起缩")
        }
        XCTAssertFalse(snap.balloons[0].nozzle.isTied, "Q24: auto untie below 1% standard moles")
        XCTAssertLessThan(snap.balloons[0].totalMoles, 0.01 * (world.gasNetwork(of: id)?.standardMoles ?? 1))
        snap = try run(world, obstacles, seconds: 0.1, commands: [.tieNozzle(id: id)])
        XCTAssertTrue(snap.balloons[0].nozzle.isTied)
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
    func testKnotTipConstraintIsAvailableButOffByDefault() throws {
        XCTAssertEqual(MeshInstantiation.knotTipRatio, 0,
                       "默认必须关闭，否则notes在外力下会自转（决策170）")

        let (world, obstacles) = makeWorld()
        let snap = try run(world, obstacles, seconds: 0.6,
                       commands: [.addBalloon(shape: .round, color: .cream, count: 1)])
        let body = try XCTUnwrap(world.body(of: snap.balloons[0].id))
        let nz = try XCTUnwrap(body.nozzle)
        XCTAssertGreaterThanOrEqual(nz.rootA, 0, "颈根顶点要给出来，两条宽度约束都以它为基准")
        XCTAssertGreaterThan(nz.knotWidthRatio, 0, "结口宽度（决策154、163）仍然生效")
        XCTAssertEqual(nz.tipWidthRatio, 0, "唇端约束默认不生效")
        XCTAssertEqual(nz.tipWidth(body.positions), 0)

        // 机制本身可用：临时打开就能收出三角。跑完恢复默认值，别污染同进程的其他用例。
        let saved = MeshInstantiation.knotTipRatio
        MeshInstantiation.knotTipRatio = 0.30
        defer { MeshInstantiation.knotTipRatio = saved }
        let (w2, o2) = makeWorld()
        let s2 = try run(w2, o2, seconds: 0.6, commands: [.addBalloon(shape: .round, color: .cream, count: 1)])
        let b2 = try XCTUnwrap(w2.body(of: s2.balloons[0].id))
        let nz2 = try XCTUnwrap(b2.nozzle)
        let knot = b2.positions[nz2.knotA].distance(to: b2.positions[nz2.knotB])
        let tip = b2.positions[nz2.lipA].distance(to: b2.positions[nz2.lipB])
        XCTAssertGreaterThan(nz2.tipWidthRatio, 0)
        XCTAssertLessThan(tip, knot * 0.6, "打开后唇端要明显窄于结口（实测约2.4 mm对10.9 mm）")
    }
}
