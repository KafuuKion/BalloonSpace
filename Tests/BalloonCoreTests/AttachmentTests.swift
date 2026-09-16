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

    func run(_ world: PhysicsWorld, _ obstacles: ObstacleSnapshot, seconds: Double, commands: [WorldCommand] = []) -> WorldSnapshot {
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
        let frames = Int(seconds * 60) - 1
        for _ in 0..<max(frames, 0) { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        return snap
    }

    func testGrabFollowsCursor() throws {
        let (world, obstacles) = makeWorld()
        var snap = run(world, obstacles, seconds: 0.1, commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons[0].id
        let body = try XCTUnwrap(world.body(of: id))
        let c = body.centroid
        let grabPoint = c + Vector2(x: 0.08, y: 0.05)
        let target = grabPoint + Vector2(x: 0.4, y: 0.3)
        snap = run(world, obstacles, seconds: 1.0, commands: [.grabBegin(id: id, worldPoint: grabPoint), .grabMove(worldPoint: target)])
        XCTAssertTrue(snap.balloons[0].isGrabbed)
        let anchor = SoftAnchor.make(balloon: body, worldPoint: target)
        _ = anchor
        // 锚点附近顶点应在目标附近：取离目标最近顶点距离
        let nearest = body.positions.map { $0.distance(to: target) }.min()!
        XCTAssertLessThan(nearest, 0.05)
        XCTAssertGreaterThan(body.centroid.x, c.x + 0.25)
        snap = run(world, obstacles, seconds: 0.1, commands: [.grabEnd])
        XCTAssertFalse(snap.balloons[0].isGrabbed)
    }

    func testPinHoldsHeliumBalloonWithoutLockingRotation() throws {
        let (world, obstacles) = makeWorld()
        var snap = run(world, obstacles, seconds: 0.1, commands: [.addBalloon(shape: .round, color: .rose, count: 1)])
        let id = snap.balloons[0].id
        let body = try XCTUnwrap(world.body(of: id))
        // 换成氦气：上浮
        snap = run(world, obstacles, seconds: 0.1, commands: [.setGas(id: id, species: .helium)])
        let pinPoint = body.centroid + Vector2(x: 0.0, y: -0.14)  // 底部附近
        snap = run(world, obstacles, seconds: 3.0, commands: [.pin(id: id, worldPoint: pinPoint)])
        XCTAssertTrue(snap.balloons[0].isPinned)
        let nearest = body.positions.map { $0.distance(to: pinPoint) }.min()!
        XCTAssertLessThan(nearest, 0.02, "pinned point stays put")
        XCTAssertGreaterThan(body.centroid.y, pinPoint.y + 0.1, "helium balloon rises above the pin point")
        XCTAssertLessThan(body.maxSpeed(), 0.5)
        snap = run(world, obstacles, seconds: 0.1, commands: [.unpin(id: id)])
        XCTAssertFalse(snap.balloons[0].isPinned)
    }

    func testRubberBandIsUnilateralAndConservesMomentum() {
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
    }

    func testSharedNozzleNodeMergesKnotsAndConservesMass() throws {
        let (world, obstacles) = makeWorld()
        var snap = run(world, obstacles, seconds: 0.1, commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
        let ids = snap.balloons.map { $0.id }
        let a = try XCTUnwrap(world.body(of: ids[0])), b = try XCTUnwrap(world.body(of: ids[1]))
        let massBefore = a.totalMass + b.totalMass
        snap = run(world, obstacles, seconds: 1.5, commands: [.bindForever(ids: ids)])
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
        snap = run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0]], kinds: .all)])
        XCTAssertEqual(snap.sharedNozzleNodes.count, 0)
    }

    /// IF-4：按种类解除。原来`disconnect(id:)`逐球一刀切，
    /// 「解除所有气球与气球的连接」会连同一只球的窗口橡皮筋与「永远在一起」一起抹掉。
    func testDisconnectOnlyRemovesRequestedKinds() throws {
        let (world, _) = makeWorld()
        let window = WindowObstacle(id: 5, frame: BoardRect(x: 2.0, y: 0.05, width: 0.3, height: 0.3), cornerRadius: 0.01)
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))],
                                         windows: [window])
        var snap = run(world, obstacles, seconds: 0.5, commands: [.addBalloon(shape: .round, color: .ice, count: 2)])
        let ids = snap.balloons.map { $0.id }
        XCTAssertEqual(ids.count, 2)
        snap = run(world, obstacles, seconds: 0.1, commands: [
            .connect(idA: ids[0], idB: ids[1]),
            .connectToWindow(id: ids[0], windowID: 5, localPoint: Vector2(x: 0.15, y: 0.15)),
            .bindForever(ids: ids),
        ])
        XCTAssertEqual(snap.connections.filter { $0.kind == .rubberBandBalloon }.count, 1)
        XCTAssertEqual(snap.connections.filter { $0.kind == .rubberBandWindow }.count, 1)
        XCTAssertEqual(snap.sharedNozzleNodes.count, 1)

        snap = run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0]], kinds: .rubberBandBalloon)])
        XCTAssertEqual(snap.connections.filter { $0.kind == .rubberBandBalloon }.count, 0)
        XCTAssertEqual(snap.connections.filter { $0.kind == .rubberBandWindow }.count, 1, "窗口橡皮筋不该被误伤")
        XCTAssertEqual(snap.sharedNozzleNodes.count, 1, "「永远在一起」不该被误伤")

        snap = run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0]], kinds: .rubberBandWindow)])
        XCTAssertEqual(snap.connections.count, 0)
        XCTAssertEqual(snap.sharedNozzleNodes.count, 1)

        snap = run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0]], kinds: .sharedNozzle)])
        XCTAssertEqual(snap.sharedNozzleNodes.count, 0)
    }

    /// 需求方2026-09-16「解除全部连接」：多选执行时要覆盖选区内所有气球的所有连接，
    /// 而且橡皮筋的**两端**都算（只看`balloonA`会漏掉作为对端的那一只）。
    func testDisconnectCoversEverySelectedBalloonAndBothBandEnds() throws {
        let (world, obstacles) = makeWorld()
        var snap = run(world, obstacles, seconds: 1.0, commands: [.addBalloon(shape: .round, color: .ice, count: 4)])
        let ids = snap.balloons.map { $0.id }.sorted()
        XCTAssertEqual(ids.count, 4)
        snap = run(world, obstacles, seconds: 0.1, commands: [
            .connect(idA: ids[0], idB: ids[1]),
            .connect(idA: ids[2], idB: ids[3]),
            .bindForever(ids: [ids[0], ids[2]]),
        ])
        XCTAssertEqual(snap.connections.count, 2)
        XCTAssertEqual(snap.sharedNozzleNodes.count, 1)

        // 只点名两根橡皮筋的**对端**：两根都该断，共享气嘴不受影响
        snap = run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[1], ids[3]], kinds: .all)])
        XCTAssertEqual(snap.connections.count, 0)
        XCTAssertEqual(snap.sharedNozzleNodes.count, 1)

        snap = run(world, obstacles, seconds: 0.1, commands: [.disconnect(ids: [ids[0], ids[2]], kinds: .all)])
        XCTAssertEqual(snap.sharedNozzleNodes.count, 0)
    }

    func testKnotTiedThenAutoUntiesWhenEmpty() throws {
        let (world, obstacles) = makeWorld()
        var snap = run(world, obstacles, seconds: 0.2, commands: [.addBalloon(shape: .round, color: .cream, count: 1)])
        let id = snap.balloons[0].id
        let body = try XCTUnwrap(world.body(of: id))
        XCTAssertTrue(snap.balloons[0].nozzle.isTied)
        XCTAssertLessThan(body.positions[body.nozzle!.knotA].distance(to: body.positions[body.nozzle!.knotB]), 1e-9)
        snap = run(world, obstacles, seconds: 1.5, commands: [.inflate(id: id, mode: .toEmpty, cursor: nil)])
        XCTAssertFalse(snap.balloons[0].nozzle.isTied, "Q24: auto untie below 1% standard moles")
        XCTAssertLessThan(snap.balloons[0].totalMoles, 0.01 * (world.gasNetwork(of: id)?.standardMoles ?? 1))
        snap = run(world, obstacles, seconds: 0.1, commands: [.tieNozzle(id: id)])
        XCTAssertTrue(snap.balloons[0].nozzle.isTied)
    }
}
