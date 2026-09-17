import XCTest
@testable import BalloonCore

/// 图案叠加的位置定义（需求1下半的批次3）。
///
/// 这一组钉住三件事：材料坐标的点定位（编辑器唯一需要的新几何函数）、
/// 参考包围盒的宽高比（贴片的高宽比修正要用），以及平摊与弧面之间的换算
/// （它必须与着色器里那一段**逐字一致**，两边各写一份是没办法的事，只能用测试对齐）。
final class OverlayPlacementTests: XCTestCase {

    private func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    private let shapes = ["round", "heart", "treble", "notes", "donut", "bunny", "rabbit-cookie"]

    // MARK: - 点定位

    /// 往返：拿每个顶点自己的标准态位置去查，必须查回它自己的`uv`。
    /// 这是编辑器「用户拖到哪、存下来的就是那一点」的全部保证。
    func testUVRoundTripsAtEveryVertex() throws {
        for name in shapes {
            guard let asset = try? loadAsset(name) else { continue }
            var checked = 0
            for i in 0..<(asset.vertexCount + asset.interior.interiorPoints.count) {
                guard let p = asset.standardPosition(ofVertex: i), i < asset.interior.uv.count else { continue }
                guard let hit = asset.uv(atStandardPoint: p) else {
                    // 边界顶点正好落在三角形的角上，浮点下可能被三条边都判成外侧；
                    // 允许极少数这样的顶点查不到，但不允许成片查不到。
                    continue
                }
                let want = asset.interior.uv[i]
                XCTAssertEqual(hit.uv.x, want.x, accuracy: 1e-6, "\(name) 第\(i)个顶点的u")
                XCTAssertEqual(hit.uv.y, want.y, accuracy: 1e-6, "\(name) 第\(i)个顶点的v")
                XCTAssertEqual(hit.boundaryDistance, asset.interior.boundaryDistance[i], accuracy: 1e-6,
                               "\(name) 第\(i)个顶点的到边界距离")
                checked += 1
            }
            let total = asset.vertexCount + asset.interior.interiorPoints.count
            XCTAssertGreaterThan(Double(checked) / Double(total), 0.9,
                                 "\(name) 只有\(checked)/\(total)个顶点能查回自己")
        }
    }

    /// 球外返回nil：编辑器据此拒绝放置、把手柄吸回球内。
    /// 取包围盒外很远的一点，任何形状都不该命中。
    func testPointsOutsideReturnNil() throws {
        for name in shapes {
            guard let asset = try? loadAsset(name), let box = asset.standardBoundingBox else { continue }
            let far = Vector2(x: box.max.x + (box.max.x - box.min.x), y: box.max.y + (box.max.y - box.min.y))
            XCTAssertNil(asset.uv(atStandardPoint: far), "\(name) 在球外也命中了")
        }
    }

    /// donut的孔里必须是nil：孔上没有球皮，图案落在那儿本来就该被裁掉。
    func testHoleInteriorIsOutside() throws {
        let asset = try loadAsset("donut")
        // 孔环的重心就在孔的中间
        guard let hole = asset.loops.first(where: { $0.kind == .hole }) else {
            return XCTFail("donut 没有孔环")
        }
        var c = Vector2.zero
        for k in 0..<hole.count { c = c + asset.keyframes.standard[hole.start + k] }
        c = c * (1.0 / Double(hole.count))
        XCTAssertNil(asset.uv(atStandardPoint: c), "donut 孔的中心被判成球皮上")
    }

    // MARK: - 包围盒宽高比

    /// 宽高比要和`uv`的归一化口径一致：用两个顶点的位置差与`uv`差反解一遍，
    /// 反解出来的W/H必须等于`bboxAspect`。这一条能抓住「将来谁改了三角化的取点」。
    func testBBoxAspectAgreesWithTheUVTable() throws {
        for name in shapes {
            guard let asset = try? loadAsset(name) else { continue }
            var bestU = 0.0, wOverH = 0.0
            // 找u方向与v方向跨度都足够大的一对顶点，避免除以接近零的差
            let n = Swift.min(asset.vertexCount, asset.interior.uv.count)
            for i in 0..<n {
                for j in stride(from: i + 1, to: n, by: 7) {
                    let du = asset.interior.uv[i].x - asset.interior.uv[j].x
                    let dv = asset.interior.uv[i].y - asset.interior.uv[j].y
                    guard abs(du) > 0.3, abs(dv) > 0.3 else { continue }
                    let dx = asset.keyframes.standard[i].x - asset.keyframes.standard[j].x
                    let dy = asset.keyframes.standard[i].y - asset.keyframes.standard[j].y
                    // uv.y是翻过来的，所以dv与dy反号
                    let w = dx / du, h = -dy / dv
                    if abs(du) > bestU { bestU = abs(du); wOverH = w / h }
                }
            }
            guard bestU > 0 else { continue }
            XCTAssertEqual(asset.bboxAspect, wOverH, accuracy: 1e-6, "\(name) 的包围盒宽高比与uv表不一致")
        }
    }

    /// `uvCentroid` 是弧面映射的中心，编辑器与渲染器必须用同一份。
    /// 有长附肢的形状重心会明显偏离(0.5, 0.5)，这一条顺手把「想当然用0.5」挡住。
    func testUVCentroidIsTheRealCentroid() throws {
        for name in shapes {
            guard let asset = try? loadAsset(name) else { continue }
            var s = Vector2.zero
            for p in asset.interior.uv { s = s + p }
            let want = s * (1.0 / Double(asset.interior.uv.count))
            XCTAssertEqual(asset.uvCentroid.x, want.x, accuracy: 1e-12)
            XCTAssertEqual(asset.uvCentroid.y, want.y, accuracy: 1e-12)
        }
    }

    // MARK: - 平摊与弧面的换算

    /// 手算值钉住公式。改动着色器里那一段时，这一条会先响。
    func testStretchMatchesHandComputedValues() {
        // 重心（到边界距离1）：正对观察者，θ=0，极限是1
        XCTAssertEqual(CurvedSurfaceMapping.stretch(boundaryDistance: 1, curvature: 1), 1.0, accuracy: 1e-12)
        // 轮廓（到边界距离0）：掠射，θ=π/2，比例是π/2
        XCTAssertEqual(CurvedSurfaceMapping.stretch(boundaryDistance: 0, curvature: 1),
                       Double.pi / 2, accuracy: 1e-9)
        // 中途一点：pow(0.5,0.45)=0.732043、sqrt=0.855595、smoothstep=0.943457、acos/sin=1.01928
        XCTAssertEqual(CurvedSurfaceMapping.stretch(boundaryDistance: 0.5, curvature: 1),
                       1.01928, accuracy: 1e-4)
    }

    /// 强度为0时整套映射必须退回平面平铺，一分不差。
    /// 这是「两个开关只会让『为什么花纹是弧面的图案不是』变成一个新bug」那条决定的兜底。
    func testCurvatureZeroIsExactlyFlat() {
        for bd in [0.0, 0.1, 0.5, 0.9, 1.0] {
            XCTAssertEqual(CurvedSurfaceMapping.stretch(boundaryDistance: bd, curvature: 0), 1.0, accuracy: 1e-15)
        }
        let centre = Vector2(x: 0.42, y: 0.58)
        let flat = Vector2(x: 0.2, y: 0.8)
        let a = CurvedSurfaceMapping.anchor(flat: flat, centre: centre, boundaryDistance: 0.1, curvature: 0)
        XCTAssertEqual(a.x, flat.x, accuracy: 1e-15)
        XCTAssertEqual(a.y, flat.y, accuracy: 1e-15)
    }

    /// 单调：越靠轮廓拉得越开。非单调的话图案会在球面上出现折返。
    func testStretchIsMonotonicTowardTheSilhouette() {
        var previous = CurvedSurfaceMapping.stretch(boundaryDistance: 1, curvature: 1)
        for k in stride(from: 0.95, through: 0.0, by: -0.05) {
            let v = CurvedSurfaceMapping.stretch(boundaryDistance: k, curvature: 1)
            XCTAssertGreaterThanOrEqual(v, previous - 1e-12, "到边界距离\(k)处比更靠内的地方拉得还少")
            previous = v
        }
    }

    /// 锚点落在重心上时不该被挪动（k=1），否则「摆在正中」会莫名偏出去。
    func testAnchorAtCentreDoesNotMove() {
        let centre = Vector2(x: 0.5, y: 0.5)
        let a = CurvedSurfaceMapping.anchor(flat: centre, centre: centre, boundaryDistance: 0.3, curvature: 1)
        XCTAssertEqual(a.x, centre.x, accuracy: 1e-15)
        XCTAssertEqual(a.y, centre.y, accuracy: 1e-15)
    }

    /// 越界输入要夹住，不能出NaN：`boundaryDistance`是插值出来的，可能略微越界。
    func testOutOfRangeInputsAreClamped() {
        for bd in [-0.5, 1.5, 2.0] {
            let v = CurvedSurfaceMapping.stretch(boundaryDistance: bd, curvature: 1)
            XCTAssertTrue(v.isFinite, "到边界距离\(bd)出了非有限值")
        }
        for c in [-1.0, 2.0] {
            let v = CurvedSurfaceMapping.stretch(boundaryDistance: 0.3, curvature: c)
            XCTAssertTrue(v.isFinite, "强度\(c)出了非有限值")
        }
    }
}
