import XCTest
@testable import BalloonCore

/// P1.3窗口接触与P1.8气球间碰撞：圆角矩形接触不穿透；两球正碰动量守恒（阻尼关闭）；不同层级不产生接触。
final class ContactTests: XCTestCase {
    static let law = LatexLaw.calibrated

    func makeStandardRound(center: Vector2) -> SoftBalloon {
        let n = 64
        let pts = ShapeBuilders.circle(vertexCount: n, radius: 0.1524, center: center)
        let region = Region(name: "body", kind: .chamber, vertexIDs: Array(0..<n),
                            standardArea: PolygonMath.signedArea(pts), lambdaStd: BalloonCalibration.lambdaStd)
        let env = GasEnvironment.standardAir
        region.moles = env.pressure * region.standardVolume / env.rt
        let balloon = SoftBalloon(positions: pts, regions: [region], law: Self.law)
        var opts = SolverOptions()
        opts.gravityEnabled = false
        opts.buoyancyEnabled = false
        balloon.rescaleToGas(env: env, options: opts)
        return balloon
    }

    func quietOptions() -> SolverOptions {
        var opts = SolverOptions()
        opts.gravityEnabled = false
        opts.buoyancyEnabled = false
        opts.dragEnabled = false
        opts.shapeMatchingBeta = 0.05
        // 附加质量随腔体积变化，会让Σm·v在挤压瞬态中变化；关闭后顶点质量恒定，动量守恒可精确检验
        opts.addedMassCoefficient = 0
        return opts
    }

    func testRoundedRectContactKeepsVerticesOutside() {
        let env = GasEnvironment.standardAir
        let opts = quietOptions()
        let balloon = makeStandardRound(center: Vector2(x: 0.3, y: 0.3))
        let window = WindowObstacle(id: 1, frame: BoardRect(x: 0.35, y: 0.0, width: 0.4, height: 0.6), cornerRadius: 0.01)
        let sdf = window.sdf
        let dt = 1.0 / 240.0
        for _ in 0..<240 {
            balloon.substep(dt: dt, env: env, options: opts) { b, dt in
                for i in 0..<b.vertexCount {
                    let (d, n) = sdf.evaluate(b.positions[i])
                    if d < 0 { b.resolveContact(vertex: i, penetration: d, normal: n, bodyVelocity: .zero, friction: 0.375, dt: dt) }
                }
            }
        }
        var worst = 0.0
        for p in balloon.positions { worst = min(worst, sdf.evaluate(p).distance) }
        // 接触在前，面积与形状匹配在后会留下毫米级残余穿透（设计5.4口径≤12 mm）
        XCTAssertGreaterThan(worst, -0.012)
        XCTAssertGreaterThan(balloon.regions[0].area, 0.8 * balloon.restAreas[0])
        // 被推离窗口：质心左移
        XCTAssertLessThan(balloon.centroid.x, 0.3)
    }

    func testHeadOnCollisionConservesMomentum() {
        let env = GasEnvironment.standardAir
        let opts = quietOptions()
        let a = makeStandardRound(center: Vector2(x: -0.2, y: 0))
        let b = makeStandardRound(center: Vector2(x: 0.2, y: 0))
        a.setUniformVelocity(Vector2(x: 0.6, y: 0))
        b.setUniformVelocity(Vector2(x: -0.6, y: 0.1))
        a.updateMasses(env: env, options: opts)
        b.updateMasses(env: env, options: opts)
        let p0 = a.momentum + b.momentum
        var solver = ContactSolver()
        let frameDt = 1.0 / 60.0
        let dt = frameDt / 4.0
        var touched = 0
        for _ in 0..<60 {
            let cands = solver.buildCandidates(balloons: [a, b], layers: [.normal, .normal], frameDt: frameDt)
            if !cands.isEmpty { touched += 1 }
            for _ in 0..<4 {
                a.beginSubstep(dt: dt, env: env, options: opts)
                b.beginSubstep(dt: dt, env: env, options: opts)
                solver.project(cands, balloons: [a, b], friction: 1.0, dt: dt)
                a.projectInternalConstraints(dt: dt, env: env, options: opts)
                b.projectInternalConstraints(dt: dt, env: env, options: opts)
                a.endSubstep(dt: dt, options: opts)
                b.endSubstep(dt: dt, options: opts)
            }
        }
        XCTAssertGreaterThan(touched, 5, "balloons should have collided")
        let p1 = a.momentum + b.momentum
        XCTAssertEqual(p1.x, p0.x, accuracy: 1e-6 + abs(p0.x) * 1e-6)
        XCTAssertEqual(p1.y, p0.y, accuracy: 1e-6 + abs(p0.y) * 1e-6)
        // 正碰后分开：a向左、b向右
        XCTAssertLessThan(a.centerVelocity.x, 0)
        XCTAssertGreaterThan(b.centerVelocity.x, 0)
        // 不穿透：两球质心距离不小于直径的大半
        XCTAssertGreaterThan(a.centroid.distance(to: b.centroid), 0.25)
    }

    func testDifferentLayersDoNotContact() {
        let a = makeStandardRound(center: Vector2(x: 0, y: 0))
        let b = makeStandardRound(center: Vector2(x: 0.2, y: 0))  // 重叠
        var solver = ContactSolver()
        let same = solver.buildCandidates(balloons: [a, b], layers: [.normal, .normal], frameDt: 1.0 / 60.0)
        XCTAssertGreaterThan(same.count, 0)
        let different = solver.buildCandidates(balloons: [a, b], layers: [.normal, .front], frameDt: 1.0 / 60.0)
        XCTAssertEqual(different.count, 0)
    }

    func testSelfCollisionExcludesNeighbors() {
        let a = makeStandardRound(center: .zero)
        var solver = ContactSolver()
        let cands = solver.buildCandidates(balloons: [a], layers: [.normal], frameDt: 1.0 / 60.0)
        XCTAssertEqual(cands.count, 0, "a convex circle has no self contacts")
    }
}
