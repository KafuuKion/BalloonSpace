import XCTest
@testable import BalloonCore

/// 隐式求解器的探索路径（决策97）：默认关闭，这里守住「打开时能跑、比迭代更硬、且不发散」。
/// 数字口径见指引4.1决策97；这里只做不会随机器波动的定性断言。
final class ImplicitSolverTests: XCTestCase {
    private func makeWorld(_ solver: SolverOptions.MembraneSolver, maxStride: Int, sigmaAverage: Bool) -> (PhysicsWorld, BalloonID, ObstacleSnapshot) {
        PhysicsWorld.membraneSolver = solver
        PhysicsWorld.implicitMaxStride = maxStride
        PhysicsWorld.implicitSpanSigmaAverage = sigmaAverage
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.gravity = 0
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
        let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])
        var snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles,
                              commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - world.body(of: id)!.centroid)
        world.setVelocity(of: id, .zero)
        for _ in 0..<120 { snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: []) }
        return (world, id, obstacles)
    }

    private func restoreDefaults() {
        PhysicsWorld.membraneSolver = .iterative
        PhysicsWorld.implicitMaxStride = 0
        PhysicsWorld.implicitSpanSigmaAverage = false
    }

    /// 稳态按压的结果按配置缓存：几条测试用的是同一批配置，跑一次就够（整套按压要几十秒）。
    private static var indentCache: [String: Double] = [:]

    private func indent(_ solver: SolverOptions.MembraneSolver, maxStride: Int, sigmaAverage: Bool = false) -> Double {
        let key = "\(solver.rawValue)/\(maxStride)/\(sigmaAverage)"
        if let cached = ImplicitSolverTests.indentCache[key] { return cached }
        let value = measureIndent(solver, maxStride: maxStride, sigmaAverage: sigmaAverage)
        ImplicitSolverTests.indentCache[key] = value
        return value
    }

    /// 按住不动按压到稳态，返回受力点相对质心的内陷深度（米）。
    private func measureIndent(_ solver: SolverOptions.MembraneSolver, maxStride: Int, sigmaAverage: Bool) -> Double {
        let (world, id, obstacles) = makeWorld(solver, maxStride: maxStride, sigmaAverage: sigmaAverage)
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
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles, commands: commands)
            commands = []
        }
        let b = world.body(of: id)!
        return r0 - b.positions[probe].distance(to: b.centroid)
    }

    /// 多尺度跨度是隐式解刚度的来源（决策97推翻决策80的诊断）：只有跨度1时比迭代软得多，
    /// 补上全部跨度之后比迭代更硬。
    func testMultiScaleSpansAreTheSourceOfStiffness() {
        let iterative = indent(.iterative, maxStride: 0)
        let singleScale = indent(.implicit, maxStride: 1)
        let multiScale = indent(.implicit, maxStride: 0)
        XCTAssertGreaterThan(singleScale, iterative * 1.3,
                             "只有跨度1的隐式解应当明显更软（\(singleScale * 1000) mm对\(iterative * 1000) mm）")
        XCTAssertLessThan(multiScale, iterative * 0.8,
                          "补上多尺度跨度后应当比迭代更硬（\(multiScale * 1000) mm对\(iterative * 1000) mm）")
        XCTAssertTrue(multiScale.isFinite && multiScale > 0)
    }

    /// 腔面积并入同一KKT系统：能跑、结果有界，且与分开解在同一量级（收益中性，决策97）。
    func testAreaInSameSystemStaysBounded() {
        let separate = indent(.implicit, maxStride: 0)
        let together = indent(.implicitArea, maxStride: 0)
        XCTAssertTrue(together.isFinite && together > 0)
        XCTAssertEqual(together, separate, accuracy: separate * 0.6,
                       "并入同一系统与分开解应在同一量级（\(together * 1000) mm对\(separate * 1000) mm）")
    }

    /// σ取跨度均值对刚度中性（决策97：它修的是多扇区形状的目标不自洽，不该拿走刚度）。
    func testSigmaAverageIsStiffnessNeutralAtFullStrides() {
        let plain = indent(.implicit, maxStride: 0)
        let averaged = indent(.implicit, maxStride: 0, sigmaAverage: true)
        XCTAssertEqual(averaged, plain, accuracy: plain * 0.2)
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
