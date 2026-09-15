import XCTest
@testable import BalloonCore

/// 按压与拉扯球皮（需求方2026-09-15，指引4.1决策76）。
final class SurfaceForceTests: XCTestCase {
    let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))
    func obstacles() -> ObstacleSnapshot { ObstacleSnapshot(timestamp: 0, displays: [display], windows: []) }

    /// 造一只悬停的标准圆气球，返回世界与id。
    func makeFloating(_ configure: ((inout PhysicsSettings) -> Void)? = nil) -> (PhysicsWorld, BalloonID) {
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.gravity = 0
        configure?(&s)
        let world = PhysicsWorld(settings: s, rng: RandomSource(seed: 3))
        let snap = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        let id = snap.balloons.last!.id
        let body = world.body(of: id)!
        world.translate(id: id, by: Vector2(x: 1.2, y: 0.8) - body.centroid)
        world.setVelocity(of: id, .zero)
        for _ in 0..<120 { _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: []) }
        return (world, id)
    }

    /// 侧面某点到质心的距离（球皮半径），用于定位受力点。
    func radius(_ world: PhysicsWorld, _ id: BalloonID, towards dir: Vector2) -> Double {
        let body = world.body(of: id)!
        let c = body.centroid
        var best = -Double.infinity
        for i in 0..<body.vertexCount {
            let r = body.positions[i] - c
            let along = r.dot(dir)
            if along > best { best = along }
        }
        return best
    }

    /// 离世界点最近的顶点，作为量内陷深度的探针（整体轮廓会因鼓包而不变，必须量受力点本身）。
    func probe(_ world: PhysicsWorld, _ id: BalloonID, near point: Vector2) -> Int {
        let body = world.body(of: id)!
        var best = 0, bestD = Double.infinity
        for i in 0..<body.vertexCount {
            let d = body.positions[i].distance(to: point)
            if d < bestD { bestD = d; best = i }
        }
        return best
    }

    /// 施加一段时间外力后，受力点相对质心的径向位移（按压为正）。
    func indent(force mode: SurfaceForceMode, boosted: Bool = false, frames: Int = 120,
                release: Int = 0) -> (depth: Double, drift: Double, area: Double) {
        let (world, id) = makeFloating()
        let dir = Vector2(x: 1, y: 0)
        let body = world.body(of: id)!
        let c0 = body.centroid
        let point = c0 + dir * (radius(world, id, towards: dir) + 0.02)
        let p = probe(world, id, near: point)
        let r0 = body.positions[p].distance(to: body.centroid)
        var commands: [WorldCommand] = [.surfaceForceBegin(id: id, worldPoint: point, mode: mode, boosted: boosted)]
        for _ in 0..<frames {
            _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: commands)
            commands = []
        }
        if release > 0 {
            commands = [.surfaceForceEnd]
            for _ in 0..<release {
                _ = world.step(realElapsed: 1.0 / 60.0, obstacles: obstacles(), commands: commands)
                commands = []
            }
        }
        let b = world.body(of: id)!
        let r = b.positions[p].distance(to: b.centroid)
        return (r0 - r, b.centroid.distance(to: c0), b.regions[0].area / b.regions[0].standardArea)
    }

    /// 1倍力度在标准形态侧面按压，受力点内陷约2 cm（需求方给的标定基准，允许±0.8 cm）。
    func testPressIndentsAboutTwoCentimetres() {
        let r = indent(force: .press)
        XCTAssertEqual(r.depth, 0.02, accuracy: 0.008, "1倍力度按压内陷\(r.depth * 1000) mm")
        XCTAssertEqual(r.area, 1.0, accuracy: 0.05, "按压时腔面积异常")
    }

    /// 加力键把内陷明显加深。
    func testBoostDeepensIndentation() {
        XCTAssertGreaterThan(indent(force: .press, boosted: true).depth, indent(force: .press).depth * 1.3)
    }

    /// 拉扯让受力点向外凸。
    func testPullBulgesOutward() {
        XCTAssertLessThan(indent(force: .pull).depth, -0.004)
    }

    /// 整体抓住：外力不让气球整体飞出去（无重力下2 s内的质心位移与内陷深度同量级，而不是被力度直接推走）。
    /// 上限由0.02 m放宽到0.07 m（决策79）：力度按物理量级重标到20 N（加力30 N）之后，
    /// 自平衡只保证合力与合力矩为零，受力面被「手的质量」压住、其余顶点承担反作用力，气球会沿受力方向慢慢挪动。
    /// 30 N持续2 s实测约48 mm，屏幕上约6 mm；不加自平衡时同样的力会在同样时间里把气球推出几米。
    func testForceDoesNotMoveBalloon() {
        let r = indent(force: .press, boosted: true)
        XCTAssertLessThan(r.drift, 0.07, "外力使气球整体平移\(r.drift * 1000) mm")
    }

    /// 力按斜坡加满：一帧时的内陷远小于加满后。
    func testForceRampsUp() {
        XCTAssertLessThan(indent(force: .press, frames: 1).depth, indent(force: .press).depth * 0.5)
    }

    /// 松开后形状回弹。
    func testReleaseRestoresShape() {
        XCTAssertEqual(indent(force: .press, frames: 120, release: 240).depth, 0.0, accuracy: 0.005)
    }
}
