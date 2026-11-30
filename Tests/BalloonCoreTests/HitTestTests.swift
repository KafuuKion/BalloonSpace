import XCTest
@testable import BalloonCore

/// 命中测试与修饰键绑定（P4交互，需求4.1.1与决策76）。
final class HitTestTests: XCTestCase {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))

    func makeWorld(_ configure: ((inout PhysicsSettings) -> Void)? = nil) -> PhysicsWorld {
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.gravity = 0
        configure?(&s)
        return PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
    }

    func obstacles() -> ObstacleSnapshot { ObstacleSnapshot(timestamp: 0, displays: [display], windows: []) }

    /// 圆气球：质心命中、远处不命中、外接盒角落（在盒内但在轮廓外）不命中。
    func testContainsUsesOutline() throws {
        let world = makeWorld()
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(),
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        try world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - world.body(of: id)!.centroid)
        world.setVelocity(of: id, .zero)
        for _ in 0..<120 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: []) }
        let b = snap.balloons[0]
        XCTAssertTrue(BalloonHitTest.contains(b, point: b.centroid), "质心应命中")
        XCTAssertNil(BalloonHitTest.topmost(in: snap.balloons, point: SIMD2(0.1, 0.1)), "远处不应命中")
        // 外接盒的角：在盒内、在轮廓外
        var minX = Float.infinity, minY = Float.infinity, maxX = -Float.infinity, maxY = -Float.infinity
        for v in b.vertices {
            minX = min(minX, v.x); maxX = max(maxX, v.x); minY = min(minY, v.y); maxY = max(maxY, v.y)
        }
        let corner = SIMD2<Float>(minX + 0.002, minY + 0.002)
        XCTAssertFalse(BalloonHitTest.contains(b, point: corner), "外接盒角落不应命中（说明用的是轮廓不是包围盒）")
        XCTAssertEqual(BalloonHitTest.topmost(in: snap.balloons, point: b.centroid), id)
    }

    /// 带孔形状：孔里不命中。
    func testHolesAreNotHit() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/donut.balloonmesh")
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("缺少donut资产") }
        let asset = try BalloonMeshAsset.load(try Data(contentsOf: url))
        let world = makeWorld()
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(),
                              commands: [.registerMesh(asset), .addBalloon(shape: .donut, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        try world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - world.body(of: id)!.centroid)
        world.setVelocity(of: id, .zero)
        for _ in 0..<180 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: []) }
        let b = snap.balloons[0]
        XCTAssertGreaterThan(b.loops.count, 1, "甜甜圈应有孔环")
        // 孔环的中心
        let hole = b.loops[1]
        var c = SIMD2<Float>(0, 0)
        for i in hole { c += b.vertices[i] }
        c /= Float(hole.count)
        XCTAssertFalse(BalloonHitTest.contains(b, point: c), "孔里不应命中")
        // 孔心到某个外环顶点的四分之三处：在孔外、在外环内，属于环体材料
        let outer = b.loops[0]
        var hit = false
        for i in outer {
            let p = c + (b.vertices[i] - c) * 0.75
            if BalloonHitTest.contains(b, point: p) { hit = true; break }
        }
        XCTAssertTrue(hit, "环体上应命中")
    }

    /// 矩形选框选中相交的气球。
    func testMarqueeSelection() throws {
        let world = makeWorld { $0.maxBalloonCount = 10 }
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(),
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let a = snap.balloons.last!.id
        try world.translate(id: a, by: Vector2(x: 0.5, y: 0.8) - world.body(of: a)!.centroid)
        snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(),
                          commands: [.addBalloon(shape: .round, color: .rose, count: 1)])
        let b = snap.balloons.last!.id
        try world.translate(id: b, by: Vector2(x: 1.9, y: 0.8) - world.body(of: b)!.centroid)
        for _ in 0..<60 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: []) }
        let left = BoardRect(x: 0.2, y: 0.5, width: 0.7, height: 0.7)
        let ids = BalloonHitTest.selection(in: snap.balloons, rect: left)
        XCTAssertTrue(ids.contains(a), "左侧气球应被选中")
        XCTAssertFalse(ids.contains(b), "右侧气球不应被选中")

        let balloon = try XCTUnwrap(snap.balloons.first { $0.id == a })
        let center = balloon.centroid
        let nearest = try XCTUnwrap(balloon.vertices.map { max(abs($0.x - center.x), abs($0.y - center.y)) }.min())
        XCTAssertGreaterThan(nearest, 0)
        let half = Double(nearest) / 4
        let interior = BoardRect(x: Double(center.x) - half, y: Double(center.y) - half,
                                 width: 2 * half, height: 2 * half)
        XCTAssertEqual(BalloonHitTest.selection(in: snap.balloons, rect: interior), [a],
                       "完全位于球皮内的选框仍应选中")
    }

    /// 修饰键绑定（决策76默认值）：command按压、shift+command拉扯、加option是加力。
    func testInteractionBindings() {
        let bindings = InteractionBindings()
        XCTAssertEqual(bindings.surfaceForceMode(modifiers: InteractionModifiers(command: true)), .press)
        XCTAssertEqual(bindings.surfaceForceMode(modifiers: InteractionModifiers(command: true, shift: true)), .pull)
        XCTAssertEqual(bindings.surfaceForceMode(modifiers: InteractionModifiers(command: true, option: true)), .press)
        XCTAssertNil(bindings.surfaceForceMode(modifiers: InteractionModifiers()))
        XCTAssertNil(bindings.surfaceForceMode(modifiers: InteractionModifiers(shift: true)))
        XCTAssertTrue(bindings.isBoosted(modifiers: InteractionModifiers(command: true, option: true)))
        XCTAssertFalse(bindings.isBoosted(modifiers: InteractionModifiers(command: true)))
    }
}
