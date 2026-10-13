import XCTest
@testable import BalloonCore

/// 隐式求解器的探索路径（决策97）：默认关闭，这里守住「打开时能跑、比迭代更硬、且不发散」。
/// 数字口径见指引4.1决策97；这里只做不会随机器波动的定性断言。
final class ImplicitSolverTests: XCTestCase {
    private func makeWorld(_ solver: SolverOptions.MembraneSolver, maxStride: Int) throws -> (PhysicsWorld, BalloonID, ObstacleSnapshot) {
        PhysicsWorld.membraneSolver = solver
        PhysicsWorld.implicitMaxStride = maxStride
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.gravity = 0
        // 这一组量的是膜求解器的刚度，探针是「光标钉死不动的法向按压」，与手势风格无关，
        // 因此显式钉在旧档（决策152）。默认的光标拉扯档下光标不动就没有超前量、也就没有内陷。
        s.surfaceGestureStyle = .normalPress
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        var snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        try world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - world.body(of: id)!.centroid)
        world.setVelocity(of: id, .zero)
        for _ in 0..<120 { snap = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        return (world, id, obstacles)
    }

    private func restoreDefaults() {
        PhysicsWorld.membraneSolver = .iterative
        PhysicsWorld.implicitMaxStride = 0
    }

    /// 稳态按压的结果按配置缓存：几条测试用的是同一批配置，跑一次就够（整套按压要几十秒）。
    private static var indentCache: [String: Double] = [:]

    private func indent(_ solver: SolverOptions.MembraneSolver, maxStride: Int) throws -> Double {
        let key = "\(solver.rawValue)/\(maxStride)"
        if let cached = ImplicitSolverTests.indentCache[key] { return cached }
        let value = try measureIndent(solver, maxStride: maxStride)
        ImplicitSolverTests.indentCache[key] = value
        return value
    }

    /// 按住不动按压到稳态，返回受力点相对质心的内陷深度（米）。
    private func measureIndent(_ solver: SolverOptions.MembraneSolver, maxStride: Int) throws -> Double {
        let (world, id, obstacles) = try makeWorld(solver, maxStride: maxStride)
        defer { restoreDefaults() }
        let body = world.body(of: id)!
        let c0 = body.centroid
        var best = -Double.infinity
        for i in 0..<body.vertexCount { best = max(best, (body.positions[i] - c0).x) }
        let point = c0 + Vector2(x: best - 0.005, y: 0)
        var probe = 0, pd = Double.infinity
        for i in 0..<body.vertexCount where body.positions[i].distance(to: point) < pd {
            pd = body.positions[i].distance(to: point); probe = i
        }
        let r0 = body.positions[probe].distance(to: body.centroid)
        var commands: [WorldCommand] = [.surfaceForceBegin(id: id, worldPoint: point, mode: .press, boosted: false)]
        for _ in 0..<420 {
            _ = try world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
            commands = []
        }
        let b = world.body(of: id)!
        return r0 - b.positions[probe].distance(to: b.centroid)
    }

    /// 多尺度跨度是隐式解刚度的来源（决策97推翻决策80的诊断）：只有跨度1时比迭代软得多，
    /// 补上全部跨度之后比迭代更硬。
    func testMultiScaleSpansAreTheSourceOfStiffness() throws {
        let iterative = try indent(.iterative, maxStride: 0)
        let singleScale = try indent(.implicit, maxStride: 1)
        let multiScale = try indent(.implicit, maxStride: 0)
        XCTAssertGreaterThan(singleScale, iterative * 1.3,
                             "只有跨度1的隐式解应当明显更软（\(singleScale * 1000) mm对\(iterative * 1000) mm）")
        XCTAssertLessThan(multiScale, iterative * 0.8,
                          "补上多尺度跨度后应当比迭代更硬（\(multiScale * 1000) mm对\(iterative * 1000) mm）")
        XCTAssertTrue(multiScale.isFinite && multiScale > 0)
    }

    /// 腔面积并入同一KKT系统：能跑、结果有界，且与分开解在同一量级（收益中性，决策97）。
    func testAreaInSameSystemStaysBounded() throws {
        let separate = try indent(.implicit, maxStride: 0)
        let together = try indent(.implicitArea, maxStride: 0)
        XCTAssertTrue(together.isFinite && together > 0)
        XCTAssertEqual(together, separate, accuracy: separate * 0.6,
                       "并入同一系统与分开解应在同一量级（\(together * 1000) mm对\(separate * 1000) mm）")
    }

    /// 小规模稠密解（Schur补用）：解已知方程组。
    func testDenseSolver() throws {
        var a = [2.0, 1.0, 1.0, 3.0]
        var b = [3.0, 5.0]
        let x = try XCTUnwrap(SoftBalloon.solveDense(&a, &b, 2))
        XCTAssertEqual(x[0], 0.8, accuracy: 1e-12)
        XCTAssertEqual(x[1], 1.4, accuracy: 1e-12)
        var singular = [1.0, 2.0, 2.0, 4.0]
        var rhs = [1.0, 2.0]
        XCTAssertNil(SoftBalloon.solveDense(&singular, &rhs, 2), "奇异矩阵应返回nil")
    }
}
