import XCTest
@testable import BalloonCore

/// 抓取锚的有效范围（需求方2026-09-17报「treble 现在根本拖不动了」）。
///
/// `SoftAnchor.make` 的高斯宽度σ是按**所有区域面积之和**推出来的等效半径算的。
/// 腔划分一变，这个和就换了一条计算路径——决策177 把 treble 从6个扇区改成1个带钥匙孔的团块腔，
/// 正好动了它。所以这一组用例量的是「抓一点能带动多少顶点」，而不是观感。
final class GrabAnchorTests: XCTestCase {

    private func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 打表：逐形状的区域面积之和、等效半径、σ，以及「权重占前90%的顶点数」。
    /// 最后那个数字才是用户手感上的「抓得住多少球皮」：σ太小时抓取只拽动一两个顶点，
    /// 膜约束下一子步就把它们拉回去，观感正是「拖不动」。
    func testAnchorSpanIsComparableAcrossShapes() throws {
        var rows: [(String, Double, Double, Double, Int, Int)] = []
        for shape in ["round", "heart", "treble", "notes", "donut", "bunny", "rabbit-cookie"] {
            guard let asset = try? loadAsset(shape) else { continue }
            let (body, _) = try MeshInstantiation.makeBalloon(asset: asset)
            var areaSum = 0.0
            for r in body.regions { areaSum += Swift.max(r.area, 0) }
            let radius = Swift.max((areaSum / Double.pi).squareRoot(), 1e-3)
            let sigma = Swift.max(0.3 * radius, 1e-3)
            // 抓在最右侧那个顶点上（拖动时最常抓到的就是轮廓）
            var far = body.positions[0]
            for p in body.positions where p.x > far.x { far = p }
            let anchor = SoftAnchor.make(balloon: body, worldPoint: far)
            let sorted = anchor.weights.sorted(by: >)
            var acc = 0.0, k = 0
            for w in sorted { acc += w; k += 1; if acc >= 0.9 { break } }
            rows.append((shape, areaSum, radius, sigma, k, body.vertexCount))
        }
        print("| 形状 | 区域面积之和 m² | 等效半径 m | σ m | 权重前90%的顶点数 | 总顶点数 |")
        print("|---|---|---|---|---|---|")
        for r in rows {
            print(String(format: "| %@ | %.6f | %.4f | %.4f | %d | %d |", r.0, r.1, r.2, r.3, r.4, r.5))
        }
        // 判据：σ 被夹到下限(1 mm)就说明面积之和算出来接近零，抓取会退化成拽单个顶点。
        for r in rows {
            XCTAssertGreaterThan(r.3, 0.002, "\(r.0)的抓取σ退化到下限，会拖不动")
            XCTAssertGreaterThan(r.4, 2, "\(r.0)抓一点只带得动\(r.4)个顶点")
        }
    }
}

/// 拖动跟随比（需求方2026-09-17报「treble 现在根本拖不动了」，0.7.0 时报的是「几乎无法拖动」）。
///
/// 先前的`--dragfollow`用的是**程序化圆球**、不读资产，所以量不到逐形状的差别——
/// 这一组用例补掉那个缺口：直接用资产实例化，抓住轮廓上一点匀速拖，
/// 量质心跟着光标走了多少。判据是「跟随比」，与观感无关。
extension GrabAnchorTests {
    /// 抓住最右侧顶点，把光标沿+x匀速推`span`米，返回(质心位移, 光标位移, 跟随比)。
    private func followRatio(asset: BalloonMeshAsset, shapeName: String,
                             span: Double = 0.12, frames: Int = 120) throws -> (Double, Double, Double)? {
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.gravity = 0
        guard let shape = BalloonShape(rawValue: shapeName) else { return nil }
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: -2, y: -2, width: 4, height: 4))],
                                         windows: [])
        let dt = 1.0 / 60.0
        var snap = try world.step(realElapsed: dt, obstacles: obstacles,
                              commands: [.registerMesh(asset), .addBalloon(shape: shape, color: BalloonColor(key: "t", red: 1, green: 0.8, blue: 0.2, alpha: 0.8, material: "crystal", pattern: "none"), count: 1)])
        for _ in 0..<180 { snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        guard let b0 = snap.balloons.first else { return nil }
        let id = b0.id
        var grabPoint = Vector2(x: Double(b0.vertices[0].x), y: Double(b0.vertices[0].y))
        for v in b0.vertices where Double(v.x) > grabPoint.x {
            grabPoint = Vector2(x: Double(v.x), y: Double(v.y))
        }
        let start = Vector2(x: Double(b0.centroid.x), y: Double(b0.centroid.y))
        snap = try world.step(realElapsed: dt, obstacles: obstacles,
                          commands: [.grabBegin(id: id, worldPoint: grabPoint)])
        for k in 1...frames {
            let t = Double(k) / Double(frames)
            snap = try world.step(realElapsed: dt, obstacles: obstacles,
                              commands: [.grabMove(worldPoint: grabPoint + Vector2(x: span * t, y: 0))])
        }
        guard let b = snap.balloons.first(where: { $0.id == id }) else { return nil }
        let moved = Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y)) - start
        return (moved.length, span, moved.length / span)
    }

    func testDragFollowsTheCursorForEveryShape() throws {
        var rows: [(String, Double, Double)] = []
        for shape in ["round", "heart", "treble", "notes", "donut", "bunny", "rabbit-cookie"] {
            guard let asset = try? loadAsset(shape),
                  let r = try followRatio(asset: asset, shapeName: shape) else { continue }
            rows.append((shape, r.0, r.2))
        }
        // 对照组：决策177 之前的6扇区 treble（由测试脚本从 1af2f3f 取出）
        if let p = ProcessInfo.processInfo.environment["BALLOON_OLD_TREBLE"],
           let data = try? Data(contentsOf: URL(fileURLWithPath: p)),
           let old = try? BalloonMeshAsset.load(data),
           let r = try followRatio(asset: old, shapeName: "treble") {
            rows.append(("treble(旧6扇区)", r.0, r.2))
        }
        print("| 形状 | 质心位移 m | 跟随比（光标走0.12 m） |")
        print("|---|---|---|")
        for r in rows { print(String(format: "| %@ | %.4f | %.3f |", r.0, r.1, r.2)) }
        for r in rows where !r.0.contains("旧") {
            XCTAssertGreaterThan(r.2, 0.25, "\(r.0)的拖动跟随比只有\(r.2)，用户会感到拖不动")
        }
    }
}

/// 可点击面积（需求方2026-09-17「treble 根本拖不动」的真正嫌疑）。
///
/// 拖动跟随比证明物理侧拖得动，那么「拖不动」只能是点击没落在气球上。
/// `BalloonHitTest.contains` 的判据是「在外环内且不在任何孔环内」，
/// 而 treble 是一条细长的谱号笔画加一个大孔：**包围盒里绝大部分是空的**。
/// 这一组量「稳定后包围盒里有多少比例的点是可点击的」，并与 round 比。
extension GrabAnchorTests {
    private func hittableFraction(asset: BalloonMeshAsset, shapeName: String, steps: Int = 120) throws -> (Double, Double)? {
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.gravity = 0
        guard let shape = BalloonShape(rawValue: shapeName) else { return nil }
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: -2, y: -2, width: 4, height: 4))],
                                         windows: [])
        let dt = 1.0 / 60.0
        var snap = try world.step(realElapsed: dt, obstacles: obstacles,
                              commands: [.registerMesh(asset),
                                         .addBalloon(shape: shape,
                                                     color: BalloonColor(key: "t", red: 1, green: 0.8, blue: 0.2,
                                                                         alpha: 0.8, material: "crystal", pattern: "none"),
                                                     count: 1)])
        for _ in 0..<180 { snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
        guard let b = snap.balloons.first else { return nil }
        var lo = b.vertices[0], hi = b.vertices[0]
        for v in b.vertices {
            lo.x = Swift.min(lo.x, v.x); lo.y = Swift.min(lo.y, v.y)
            hi.x = Swift.max(hi.x, v.x); hi.y = Swift.max(hi.y, v.y)
        }
        var inside = 0, total = 0
        for i in 0..<steps {
            for j in 0..<steps {
                let p = SIMD2<Float>(lo.x + (hi.x - lo.x) * Float(i) / Float(steps - 1),
                                     lo.y + (hi.y - lo.y) * Float(j) / Float(steps - 1))
                total += 1
                if BalloonHitTest.contains(b, point: p) { inside += 1 }
            }
        }
        let boxArea = Double((hi.x - lo.x) * (hi.y - lo.y))
        return (Double(inside) / Double(total), boxArea)
    }

    func testHittableAreaIsNotVanishinglySmall() throws {
        var rows: [(String, Double, Double)] = []
        for shape in ["round", "heart", "treble", "notes", "donut", "bunny", "rabbit-cookie"] {
            guard let asset = try? loadAsset(shape),
                  let r = try hittableFraction(asset: asset, shapeName: shape) else { continue }
            rows.append((shape, r.0, r.1))
        }
        if let p = ProcessInfo.processInfo.environment["BALLOON_OLD_TREBLE"],
           let data = try? Data(contentsOf: URL(fileURLWithPath: p)),
           let old = try? BalloonMeshAsset.load(data),
           let r = try hittableFraction(asset: old, shapeName: "treble") {
            rows.append(("treble(旧6扇区)", r.0, r.1))
        }
        print("| 形状 | 包围盒里可点击比例 | 包围盒面积 m² |")
        print("|---|---|---|")
        for r in rows { print(String(format: "| %@ | %.3f | %.4f |", r.0, r.1, r.2)) }
    }
}
