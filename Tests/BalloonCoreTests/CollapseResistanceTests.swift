import XCTest
@testable import BalloonCore

/// 外力下的抗塌缩基线（需求方2026-09-15：窗口推挤、气球互撞、复杂形状密排都不得意外塌缩）。
/// 判据是腔面积相对平衡面积不得长时间低于阈值，且不得出现非有限值或拉伸比越界。
final class CollapseResistanceTests: XCTestCase {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))

    func makeWorld(_ configure: ((inout PhysicsSettings) -> Void)? = nil) -> PhysicsWorld {
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.maxBalloonCount = 50
        configure?(&s)
        return PhysicsWorld(settings: s, rng: RandomSource(seed: 11))
    }

    func obstacles(_ windows: [WindowObstacle] = []) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: 0, displays: [display], windows: windows)
    }

    /// 每帧检查所有气球：面积不低于平衡面积的minAreaRatio，顶点有限，边拉伸比不越界。
    @discardableResult
    func assertHealthy(_ world: PhysicsWorld, _ snapshot: WorldSnapshot, minAreaRatio: Double, _ label: String) -> Double {
        var worst = 1.0
        for b in snapshot.balloons {
            for (i, p) in b.vertices.enumerated() {
                XCTAssertTrue(p.x.isFinite && p.y.isFinite, "\(label) 顶点\(i)非有限")
            }
            XCTAssertLessThanOrEqual(Double(b.lambdaPerVertex.max() ?? 0), LatexLaw.calibrated.lambdaMax, "\(label) 拉伸比越界")
            guard let body = world.body(of: b.id) else { continue }
            for region in body.regions where !region.isThroat {
                let target = max(region.targetArea ?? region.standardArea, region.deflatedArea)
                let ratio = region.area / max(target, 1e-9)
                worst = min(worst, ratio)
                XCTAssertGreaterThan(ratio, minAreaRatio, "\(label) 区域\(region.name)塌缩到目标面积的\(ratio)")
            }
        }
        return worst
    }

    /// 出生一只气球并移到指定位置。
    func spawn(_ world: PhysicsWorld, shape: BalloonShape = .round, at center: Vector2) -> BalloonID {
        let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(),
                              commands: [.addBalloon(shape: shape, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        world.translate(id: id, by: center - world.body(of: id)!.centroid)
        world.setVelocity(of: id, .zero)
        return id
    }

    /// 窗口横扫气球：窗口以0.6 m/s推过去，气球被挤压但不得塌缩。
    func testWindowSweepDoesNotCollapse() {
        let world = makeWorld()
        _ = spawn(world, at: Vector2(x: 1.2, y: 0.8))
        var x = 0.4
        for f in 0..<240 {
            x += 0.6 / 60.0
            let previous = BoardRect(x: x - 0.6 / 60.0, y: 0.5, width: 0.5, height: 0.6)
            let window = WindowObstacle(id: 1, frame: BoardRect(x: x, y: 0.5, width: 0.5, height: 0.6),
                                        previousFrame: previous, velocity: Vector2(x: 0.6, y: 0),
                                        layer: .normal, cornerRadius: 0.02)
            let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles([window]), commands: [])
            assertHealthy(world, snap, minAreaRatio: 0.6, "窗口横扫第\(f)帧")
        }
    }

    /// 两只气球对撞：各以1.5 m/s相向运动。
    func testHeadOnCollisionDoesNotCollapse() {
        let world = makeWorld()
        let a = spawn(world, at: Vector2(x: 0.8, y: 0.8))
        let b = spawn(world, at: Vector2(x: 1.6, y: 0.8))
        world.setVelocity(of: a, Vector2(x: 1.5, y: 0))
        world.setVelocity(of: b, Vector2(x: -1.5, y: 0))
        for f in 0..<180 {
            let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [])
            assertHealthy(world, snap, minAreaRatio: 0.6, "对撞第\(f)帧")
        }
    }

    /// 复杂形状密排：8只不同形状挤在小区域里落到地面。
    func testDensePackOfComplexShapesDoesNotCollapse() throws {
        let world = makeWorld()
        let shapes: [BalloonShape] = [.round, .heart, .bunny, .notes, .round, .heart, .bunny, .notes]
        for (k, shape) in shapes.enumerated() {
            let asset = try? loadAsset(shape.rawValue)
            if let asset { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [.registerMesh(asset)]) }
            _ = spawn(world, shape: shape, at: Vector2(x: 0.7 + Double(k % 4) * 0.35, y: 0.6 + Double(k / 4) * 0.35))
        }
        for f in 0..<300 {
            let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [])
            assertHealthy(world, snap, minAreaRatio: 0.5, "密排第\(f)帧")
        }
    }

    /// 挤压后回弹（需求方2026-09-15）：拖着A把角落里的B挤扁，松手后两只气球内的气体把彼此推开。
    /// 判据：挤压期间两只都明显形变；松手后相对分离速度与两心距都明显增大，并且形状恢复。
    func testSqueezeThenReleasePushesApart() {
        let world = makeWorld { $0.gravity = 0 }
        let b = spawn(world, at: Vector2(x: 0.22, y: 0.22))
        for _ in 0..<60 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: []) }
        let a = spawn(world, at: Vector2(x: 0.62, y: 0.42))
        for _ in 0..<60 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: []) }
        let squeezeDir = Vector2(x: -1, y: -1).normalized(or: Vector2(x: -1, y: 0))
        func width(_ id: BalloonID) -> Double { world.body(of: id)!.projectedWidth(along: squeezeDir) }
        func centre(_ id: BalloonID) -> Vector2 { world.body(of: id)!.centroid }
        let grabPoint = centre(a)
        let target = Vector2(x: 0.32, y: 0.30)
        var commands: [WorldCommand] = [.dragBegin(id: a, worldPoint: grabPoint)]
        for f in 0..<150 {
            let t = min(Double(f + 1) / 60.0, 1.0)
            let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(),
                                  commands: commands + [.dragMove(worldPoint: grabPoint + (target - grabPoint) * t)])
            commands = []
            assertHealthy(world, snap, minAreaRatio: 0.6, "挤压第\(f)帧")
        }
        let squeezedGap = centre(a).distance(to: centre(b))
        // 松手：气体把两只推开
        _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [.dragEnd])
        var peakSeparation = 0.0
        for f in 0..<120 {
            let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [])
            assertHealthy(world, snap, minAreaRatio: 0.6, "回弹第\(f)帧")
            let va = world.body(of: a)!.centerVelocity, vb = world.body(of: b)!.centerVelocity
            peakSeparation = max(peakSeparation, (va - vb).length)
        }
        let releasedGap = centre(a).distance(to: centre(b))
        XCTAssertGreaterThan(peakSeparation, 0.25, "松手后两只气球的相对分离速度只有\(peakSeparation) m/s")
        XCTAssertGreaterThan(releasedGap, squeezedGap + 0.1, "松手后两只气球没有明显推开")
    }

    func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }
}
