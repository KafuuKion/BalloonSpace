import XCTest
import AppKit
import Metal
import BalloonCore
@testable import BalloonSpace

/// P7光照：光源选取、窗口边缘辉光的几何。
final class LightingTests: XCTestCase {

    private func balloon(id: BalloonID, at p: SIMD2<Float>, radius: Float, color: BalloonColor) -> BalloonSnapshot {
        // 一圈顶点，等效半径正好是radius
        var vertices: [SIMD2<Float>] = []
        for k in 0..<16 {
            let a = Float(k) / 16 * 2 * .pi
            vertices.append(p + SIMD2(cos(a) * radius, sin(a) * radius))
        }
        return BalloonSnapshot(id: id, shape: .round, color: color, layer: .normal, vertices: vertices,
                               loopSizes: [vertices.count], lambdaPerVertex: Array(repeating: 1, count: vertices.count),
                               regionShape: [0], nozzle: NozzleSnapshot(base: p, axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
                               contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
                               isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
                               dominantSpecies: .air, centroid: p)
    }

    func testEquivalentRadius() {
        let b = balloon(id: 1, at: SIMD2(0, 0), radius: 0.2, color: .ice)
        XCTAssertEqual(BalloonRenderer.equivalentRadius(b), 0.2, accuracy: 1e-5)
    }

    func testLightSelectionPrefersNearestAndRespectsCap() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        renderer.lightingGain = 0.55
        renderer.maxLightsPerBalloon = 2
        let me = balloon(id: 1, at: SIMD2(0, 0), radius: 0.1, color: .ice)
        let near = balloon(id: 2, at: SIMD2(0.15, 0), radius: 0.1, color: .rose)
        let mid = balloon(id: 3, at: SIMD2(0, 0.25), radius: 0.1, color: .cream)
        let far = balloon(id: 4, at: SIMD2(3, 3), radius: 0.1, color: .rose)
        let lights = renderer.lights(for: me, among: [me, near, mid, far])
        XCTAssertEqual(lights.count, 2, "上限应生效")
        // Lights sit at each body's area centroid (the vertex mean drifts to a densely sampled neck).
        XCTAssertEqual(lights[0].position, near.areaCentroid, "最近的排在前面")
        XCTAssertEqual(lights[1].position, mid.areaCentroid)
        XCTAssertFalse(lights.contains { $0.position == far.areaCentroid }, "远处的应被剔除")
        XCTAssertEqual(near.areaCentroid.x, near.centroid.x, accuracy: 1e-6)
        XCTAssertEqual(near.areaCentroid.y, near.centroid.y, accuracy: 1e-6)
    }

    func testLightingDisabledYieldsNoLights() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        let me = balloon(id: 1, at: SIMD2(0, 0), radius: 0.1, color: .ice)
        let other = balloon(id: 2, at: SIMD2(0.15, 0), radius: 0.1, color: .rose)
        renderer.lightingGain = 0
        renderer.maxLightsPerBalloon = 4
        XCTAssertTrue(renderer.lights(for: me, among: [me, other]).isEmpty, "强度为0时不出光源")
        renderer.lightingGain = 0.55
        renderer.maxLightsPerBalloon = 0
        XCTAssertTrue(renderer.lights(for: me, among: [me, other]).isEmpty, "上限为0时不出光源")
    }

    func testExtraLightsJoinTheList() throws {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("没有可用的Metal设备") }
        renderer.lightingGain = 0.55
        renderer.maxLightsPerBalloon = 4
        renderer.extraLights = [(Vector2(x: 0.05, y: 0), 0.3, 0.8, SIMD3(1, 0, 0))]
        let me = balloon(id: 1, at: SIMD2(0, 0), radius: 0.1, color: .ice)
        let lights = renderer.lights(for: me, among: [me])
        XCTAssertEqual(lights.count, 1, "窗口光源也应进入列表")
        XCTAssertEqual(lights[0].color, SIMD3(1, 0, 0))
    }

    // MARK: 全局光源的单位（决策185 末段甲案，需求方2026-09-18 定案接受）
    //
    // 这两条昨夜写出来又撤回（当时决定不替不在场的需求方改观感）。现在修正已定案，加回来。
    // 判据就是「米，不是点」：着色器的`falloff = 1/(1+(distance/radius)^2)`在世界坐标里算，
    // 拿屏幕点当米会把衰减尺度放大`pointsPerMeter`倍，衰减实质失效、等于一盏均匀光。

    /// 纯几何：光源在区域左上角，半径是区域对角线，单位全程是米。
    /// 本机主屏区域 2.3242 × 1.5114 m（1710×1112 点 ÷ 735.7284 pt/m）：
    /// 改后位置 (0, 1.5114) m、半径 2.7724 m；改前是把点当米，位置 (0, 1112)、半径 2039.8。
    func testGlobalLightGeometryIsInMeters() {
        let ppm = 735.7284
        let region = BoardRect(x: 0, y: 0, width: 1710 / ppm, height: 1112 / ppm)
        let light = LayerManager.globalLight(regionFrame: region, intensity: 0.9)
        XCTAssertEqual(light.position.x, 0, accuracy: 1e-6)
        XCTAssertEqual(light.position.y, 1.5114, accuracy: 1e-3, "光源在区域左上角（米）")
        XCTAssertEqual(light.radius, 2.7724, accuracy: 1e-3, "半径是区域对角线（米）")
        XCTAssertEqual(light.intensity, 0.9, accuracy: 1e-12)
        // 改前那组数字（点当米）在这里必须是错的：差了整整一个 pointsPerMeter 倍
        XCTAssertEqual(light.radius * ppm, 2039.8, accuracy: 0.5, "改前的 2039.8「米」就是这个数")
        // 衰减真的起作用了：距离等于半径处 falloff = 0.5（改前 2039.8 m 半径下整屏恒等于 1）
        let corner = Vector2(x: region.maxX, y: region.minY)
        let d = (corner - light.position).length
        XCTAssertEqual(1.0 / (1.0 + (d / light.radius) * (d / light.radius)), 0.5, accuracy: 1e-6,
                       "对角线那头正好半亮，这就是需求方接受的观感变化")
    }

    /// 走产品路径：`LayerManager.globalLight(displays:)`必须读`DisplayInfo.region.frame`（米），
    /// 不是`DisplayInfo.frame`（点）。判据不依赖某台机器的分辨率——半径必须与米制区域的对角线一致，
    /// 而不是与点制矩形的对角线一致。
    func testGlobalLightUsesMeterRegionNotScreenPoints() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "没有可用的屏幕")
        let displays = DisplayManager()
        displays.mainOnly = true
        displays.refresh()
        guard let first = displays.displays.first else { throw XCTSkip("没挑出显示器") }
        let layers = LayerManager()
        layers.globalLightEnabled = true
        layers.globalLightIntensity = 0.9
        let lights = layers.globalLight(displays: displays)
        XCTAssertEqual(lights.count, 1)
        let f = first.region.frame
        let expected = (f.width * f.width + f.height * f.height).squareRoot()
        XCTAssertEqual(lights[0].radius, expected, accuracy: 1e-9, "半径必须是米制区域的对角线")
        XCTAssertEqual(lights[0].position.y, f.maxY, accuracy: 1e-9)
        let points = first.frame
        let pointDiagonal = Double((points.width * points.width + points.height * points.height).squareRoot())
        XCTAssertLessThan(lights[0].radius, pointDiagonal / 10, "半径不能是点制对角线（改前的错误）")
        layers.globalLightEnabled = false
        XCTAssertTrue(layers.globalLight(displays: displays).isEmpty, "关掉全局光时不出光源")
    }

    // MARK: 窗口边缘辉光

    private func window(_ rect: BoardRect) -> WindowObstacle {
        WindowObstacle(id: 1, frame: rect, previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.01)
    }

    func testGlowAppearsOnNearestEdge() {
        let w = window(BoardRect(x: 1, y: 1, width: 1, height: 1))
        // 气球在窗口左侧外面，最近的是左边（x = 1）
        let b = balloon(id: 1, at: SIMD2(0.9, 1.5), radius: 0.1, color: .rose)
        let glows = WindowEdgeLighting.glows(balloons: [b], windows: [w], reach: 0.3)
        XCTAssertEqual(glows.count, 1)
        XCTAssertEqual(glows[0].a.x, 1.0, accuracy: 1e-9, "辉光应贴在左边")
        XCTAssertEqual(glows[0].b.x, 1.0, accuracy: 1e-9)
        XCTAssertEqual(glows[0].color.x, Float(BalloonColor.rose.red), accuracy: 1e-6, "颜色取自气球")
        XCTAssertGreaterThan(glows[0].color.w, 0, "近处应有不透明度")
    }

    func testGlowFadesWithDistanceAndDisappearsBeyondReach() {
        let w = window(BoardRect(x: 1, y: 1, width: 1, height: 1))
        let near = balloon(id: 1, at: SIMD2(0.95, 1.5), radius: 0.1, color: .rose)
        let far = balloon(id: 2, at: SIMD2(0.8, 1.5), radius: 0.1, color: .rose)
        let g1 = WindowEdgeLighting.glows(balloons: [near], windows: [w], reach: 0.3)
        let g2 = WindowEdgeLighting.glows(balloons: [far], windows: [w], reach: 0.3)
        XCTAssertGreaterThan(g1[0].color.w, g2[0].color.w, "越近越亮")
        XCTAssertTrue(WindowEdgeLighting.glows(balloons: [balloon(id: 3, at: SIMD2(0.2, 1.5), radius: 0.1, color: .rose)],
                                               windows: [w], reach: 0.3).isEmpty, "超出范围不发光")
    }

    func testGlowClampsToWindowEdge() {
        let w = window(BoardRect(x: 1, y: 1, width: 1, height: 1))
        // 气球贴着窗口左下角外侧：辉光段应被夹在窗口边界内
        let b = balloon(id: 1, at: SIMD2(0.95, 1.02), radius: 0.3, color: .ice)
        let glows = WindowEdgeLighting.glows(balloons: [b], windows: [w], reach: 0.3)
        XCTAssertFalse(glows.isEmpty)
        for glow in glows {
            XCTAssertGreaterThanOrEqual(min(glow.a.y, glow.b.y), w.frame.minY - 1e-9)
            XCTAssertLessThanOrEqual(max(glow.a.y, glow.b.y), w.frame.maxY + 1e-9)
        }
    }

    /// C4：靠近窗口角时，左右两条同样近的可见边都应分到连续的一部分光，不能因
    /// `dx >= dy` 的二选一规则在跨对角线时整条换边。改前这里只有一条边，此断言会红。
    func testGlowSplitsContinuouslyAcrossEquidistantVisibleEdges() {
        let frame = BoardRect(x: 1, y: 1, width: 1, height: 1)
        let b = balloon(id: 1, at: SIMD2(1.03, 1.03), radius: 0.06, color: .rose)
        let glows = WindowEdgeLighting.glows(balloons: [b], windows: [window(frame)], reach: 0.3)
        XCTAssertEqual(glows.count, 2, "左下角距左、下两条边相同，光应在两边连续分摊")
        let vertical = glows.first { abs($0.a.x - $0.b.x) < 1e-9 }
        let horizontal = glows.first { abs($0.a.y - $0.b.y) < 1e-9 }
        let left = try? XCTUnwrap(vertical)
        let bottom = try? XCTUnwrap(horizontal)
        XCTAssertNotNil(left)
        XCTAssertNotNil(bottom)
        if let left, let bottom {
            XCTAssertEqual(left.color.w, bottom.color.w, accuracy: 1e-6,
                           "等距两边应按相同权重分光，不应有方向优先级")
        }
    }

    /// C4：不同窗口原本各自出光。两扇不重叠窗口等距时，每扇都应保留自己的峰值，
    /// 不能因跨窗口归一化把两边各减半。
    func testGlowKeepsPerWindowBrightnessForEquidistantWindows() {
        let left = WindowObstacle(id: 1, frame: BoardRect(x: 1, y: 1, width: 1, height: 1),
                                  previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.01)
        let right = WindowObstacle(id: 2, frame: BoardRect(x: 2.2, y: 1, width: 1, height: 1),
                                   previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.01)
        let b = balloon(id: 1, at: SIMD2(2.1, 1.5), radius: 0.06, color: .rose)
        let glows = WindowEdgeLighting.glows(balloons: [b], windows: [left, right], reach: 0.3)
        XCTAssertEqual(glows.count, 2)
        let expected = Float(0.35 * pow(1.0 - 0.1 / 0.3, 2))
        XCTAssertEqual(glows[0].color.w, expected, accuracy: 1e-6, "左窗应保留原独立亮度")
        XCTAssertEqual(glows[1].color.w, expected, accuracy: 1e-6, "右窗应保留原独立亮度")
    }

    /// C4：`windows`来自`CGWindowListCopyWindowInfo`，前者在前。后窗右边被前窗完全盖住
    /// 的中段不该再产生光斑，否则前窗中间会看到后窗的边缘光。改前会返回x=2这条后窗边。
    func testGlowOmitsBackWindowEdgeCoveredByFrontWindow() {
        let front = WindowObstacle(id: 10, frame: BoardRect(x: 1.5, y: 1, width: 0.6, height: 1),
                                   previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.01)
        let back = WindowObstacle(id: 20, frame: BoardRect(x: 1, y: 1, width: 1, height: 1),
                                  previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.01)
        let b = balloon(id: 1, at: SIMD2(2.05, 1.5), radius: 0.06, color: .rose)
        let glows = WindowEdgeLighting.glows(balloons: [b], windows: [front, back], reach: 0.3)
        XCTAssertFalse(glows.contains { abs($0.a.x - 2.0) < 1e-9 && abs($0.b.x - 2.0) < 1e-9 },
                       "被前窗覆盖的后窗右边中段不能发光")
        XCTAssertTrue(glows.contains { abs($0.a.x - 2.1) < 1e-9 && abs($0.b.x - 2.1) < 1e-9 },
                       "前窗自己的可见右边仍应保留，不能因遮挡过滤把可见光一并删掉")
    }

    /// C4：前窗完全在后窗内部时，它不盖住后窗左边的「源线」，但会盖住向内扩展的光斑面。
    /// 改前后窗左边仍按0.11m深度出斑，越过前窗x=1.07；应当截到前窗入口距离0.07m。
    func testGlowCapsDepthBeforeContainedFrontWindow() throws {
        let back = WindowObstacle(id: 20, frame: BoardRect(x: 1, y: 1, width: 1, height: 1),
                                  previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.01)
        let front = WindowObstacle(id: 10, frame: BoardRect(x: 1.07, y: 1.3, width: 0.25, height: 0.4),
                                   previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.01)
        let b = balloon(id: 1, at: SIMD2(0.95, 1.5), radius: 0.06, color: .rose)
        let glows = WindowEdgeLighting.glows(balloons: [b], windows: [front, back], reach: 0.3)
        let backLeft = try XCTUnwrap(glows.first {
            abs($0.a.x - 1.0) < 1e-9 && abs($0.b.x - 1.0) < 1e-9
                && (($0.a.y + $0.b.y) * 0.5 > 1.3 && ($0.a.y + $0.b.y) * 0.5 < 1.7)
        })
        XCTAssertLessThanOrEqual(backLeft.halfWidth, 0.07 + 1e-9,
                                 "后窗左边的光斑面不能穿进前窗内部")
    }

    // MARK: 窗口光斑的几何与柔和度（需求方1.0.0实机第11条「照到窗口上的光是矩形块」）

    /// 光斑的四个角（长轴两端 × 进深两端）必须全部落在窗口内：
    /// 「裁到窗口内」是`WindowEdgeLighting`构造出来的，渲染器不再做第二次裁剪，所以这一条是唯一防线。
    func testGlowSpotIsFullyContainedInTheWindow() {
        let frame = BoardRect(x: 1, y: 1, width: 0.8, height: 0.5)
        let w = window(frame)
        var checked = 0
        for dx in stride(from: -0.25, through: 1.05, by: 0.05) {
            for dy in stride(from: -0.25, through: 0.75, by: 0.05) {
                let p = SIMD2(Float(frame.minX + dx), Float(frame.minY + dy))
                let b = balloon(id: 1, at: p, radius: 0.06, color: .rose)
                for g in WindowEdgeLighting.glows(balloons: [b], windows: [w], reach: 0.3) {
                    let axis = g.b - g.a
                    let length = axis.length
                    XCTAssertGreaterThan(length, 1e-9)
                    let t = axis * (1.0 / length)
                    let n = Vector2(x: -t.y, y: t.x)
                    for corner in [g.a, g.b, g.a + n * g.halfWidth, g.b + n * g.halfWidth] {
                        XCTAssertGreaterThanOrEqual(corner.x, frame.minX - 1e-9, "光斑漏出窗口左边 \(p)")
                        XCTAssertLessThanOrEqual(corner.x, frame.maxX + 1e-9, "光斑漏出窗口右边 \(p)")
                        XCTAssertGreaterThanOrEqual(corner.y, frame.minY - 1e-9, "光斑漏出窗口下边 \(p)")
                        XCTAssertLessThanOrEqual(corner.y, frame.maxY + 1e-9, "光斑漏出窗口上边 \(p)")
                    }
                    // 内法向必须真的指向窗口内部（a→b的次序就是靠这一条约定的）
                    let toCenter = frame.center - (g.a + g.b) * 0.5
                    XCTAssertGreaterThan(n.x * toCenter.x + n.y * toCenter.y, -1e-9,
                                         "rot90CCW(b-a)应当指向窗口内部 \(p)")
                    checked += 1
                }
            }
        }
        XCTAssertGreaterThan(checked, 100, "扫描应当真的覆盖到不少位置")
    }

    /// 光斑尺度随「气球半径 + 距离」走：越远越大越淡（有尺寸的光源在距离外投出的半影）。
    func testGlowSpotGrowsWithDistance() {
        let w = window(BoardRect(x: 1, y: 0, width: 1, height: 2))
        let near = balloon(id: 1, at: SIMD2(0.96, 1.0), radius: 0.05, color: .rose)
        let far = balloon(id: 2, at: SIMD2(0.86, 1.0), radius: 0.05, color: .rose)
        let g1 = WindowEdgeLighting.glows(balloons: [near], windows: [w], reach: 0.3)[0]
        let g2 = WindowEdgeLighting.glows(balloons: [far], windows: [w], reach: 0.3)[0]
        XCTAssertLessThan(g1.a.distance(to: g1.b), g2.a.distance(to: g2.b), "远的斑更大")
        XCTAssertLessThan(g1.halfWidth, g2.halfWidth, "远的斑进深也更大")
        XCTAssertGreaterThan(g1.color.w, g2.color.w, "远的斑更淡")
    }

    func testSpotFalloffLandsSoftlyOnTheRim() {
        XCTAssertEqual(BalloonRenderer.spotFalloff(0), 1.0, accuracy: 1e-12)
        XCTAssertEqual(BalloonRenderer.spotFalloff(1), 0.0, accuracy: 1e-12)
        XCTAssertEqual(BalloonRenderer.spotFalloff(1.7), 0.0, accuracy: 1e-12, "超出范围仍然是0")
        // 缘上一阶导为0：距离缘 1% 处的值应当是 O(1e-4)，不是 O(1e-2)
        XCTAssertLessThan(BalloonRenderer.spotFalloff(0.99), 4e-4)
        XCTAssertTrue(BalloonRenderer.spotFalloff(0.3) > BalloonRenderer.spotFalloff(0.6))
    }

    /// `boundaryDistance`里存的是`f^(1/0.45)`，因为着色器读的是`pow(boundaryDistance, 0.45)`。
    /// 这一条把「转译」钉死：写进去再按着色器的算法读出来，必须等于原始的淡出系数。
    func testSpotBoundaryDistanceRoundTripsThroughTheShaderCurve() {
        for f in [0.0, 0.1, 0.25, 0.5, 0.75, 1.0] {
            let stored = Double(BalloonRenderer.spotBoundaryDistance(fade: f))
            XCTAssertEqual(pow(stored, 0.45), f, accuracy: 2e-6, "淡出系数 \(f) 没有原样还原")
        }
    }

    func testSpotMeshPeaksAtTheIncidentEdgeAndFadesToZero() {
        let mesh = BalloonRenderer.spotMesh(center: Vector2(x: 0, y: 0), tangent: Vector2(x: 1, y: 0),
                                            normal: Vector2(x: 0, y: 1), halfLength: 0.2, depth: 0.15)
        XCTAssertFalse(mesh.isEmpty)
        let peak = mesh.max { Double($0.boundaryDistance) < Double($1.boundaryDistance) }!
        XCTAssertEqual(pow(Double(peak.boundaryDistance), 0.45), 1.0, accuracy: 1e-5, "斑心淡出系数为1")
        XCTAssertEqual(peak.position.x, 0, accuracy: 1e-6)
        XCTAssertEqual(peak.position.y, 0, accuracy: 1e-6, "斑心落在窗口边上（入射点）")
        XCTAssertEqual(mesh.min { Double($0.boundaryDistance) < Double($1.boundaryDistance) }!.boundaryDistance,
                       0, accuracy: 1e-9, "外缘淡到0")
        for v in mesh {
            XCTAssertGreaterThanOrEqual(Double(v.position.y), -1e-6, "不该铺到窗口边的外侧")
            XCTAssertLessThanOrEqual(Double(v.position.y), 0.15 + 1e-6)
        }
    }

    /// 离屏把光斑真画一遍，验「柔和」这件事本身：
    /// 恒定不透明度的矩形在它自己的边上会给出一个等于峰值的alpha跳变（改前就是这样），
    /// 柔和光斑给出的是「峰值 ÷ 斑的像素跨度」这个量级的小数——这条对窗口内、窗口外两侧都成立。
    ///
    /// **判据改动说明（第三十批第14条）**：这条测试原来断言「窗口外必须一点都不漏
    /// （`outsideMax == 0`）」，那是决策201时的口径（`WindowEdgeLighting.glows`整块裁在窗口内）。
    /// 需求方第14条明确说效果应当读作「落在窗口边缘」而不是「整块塞在窗口内部」，
    /// `BalloonRenderer.spotOutwardFraction`因此故意让光斑跨过边线、往窗口外铺出一段
    /// （`WindowLighting.swift`里`WindowEdgeLighting.glows`的文档注释与
    /// `data/investigations/window-lighting-visibility/README.md`有完整论证）。断言换成
    /// 「边缘外`outward`那一段应当连续柔和地从接近峰值衰减、不超过窗口内的峰值；
    /// `outward`再往外必须严格回到0」，把「贴边」与「不会无限泄漏出去」两件事都钉住。
    func testRenderedGlowHasNoHardEdge() throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("没有可用的Metal设备")
        }
        let side = 400
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                  width: side, height: side, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw XCTSkip("建不出纹理") }
        let frame = BoardRect(x: 0.3, y: 0.2, width: 0.5, height: 0.6)
        let w = window(frame)
        let b = balloon(id: 1, at: SIMD2(0.24, 0.5), radius: 0.06, color: .rose)
        let glows = WindowEdgeLighting.glows(balloons: [b], windows: [w], reach: 0.25)
        XCTAssertEqual(glows.count, 1)
        // 气球在窗口左侧外面（0.24 < frame.minX=0.3），最近边是左边——`outward`只该往左边那一侧铺
        let outward = glows[0].halfWidth * BalloonRenderer.spotOutwardFraction
        // 只画辉光，不画气球：这样读到的alpha就是光斑自己的
        XCTAssertTrue(renderer.render(texture: texture, balloons: [], windows: [w],
                                      origin: Vector2(x: 0, y: 0), sizeMeters: Vector2(x: 1, y: 1),
                                      glows: glows))
        var raw = [UInt8](repeating: 0, count: side * side * 4)
        raw.withUnsafeMutableBytes { buffer in
            texture.getBytes(buffer.baseAddress!, bytesPerRow: side * 4,
                             from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        }
        func world(_ x: Int, _ y: Int) -> Vector2 {
            Vector2(x: (Double(x) + 0.5) / Double(side), y: (Double(side - 1 - y) + 0.5) / Double(side))
        }
        var peak = 0.0, insideJump = 0.0
        var bleedMax = 0.0, bleedJump = 0.0, farOutsideMax = 0.0
        let margin = 2.5 / Double(side)
        for y in 0..<side {
            for x in 0..<side {
                let a = Double(raw[(y * side + x) * 4 + 3]) / 255
                let p = world(x, y)
                let inside = p.x > frame.minX + margin && p.x < frame.maxX - margin
                          && p.y > frame.minY + margin && p.y < frame.maxY - margin
                if inside {
                    peak = Swift.max(peak, a)
                    if x + 1 < side {
                        insideJump = Swift.max(insideJump, abs(a - Double(raw[(y * side + x + 1) * 4 + 3]) / 255))
                    }
                    if y + 1 < side {
                        insideJump = Swift.max(insideJump, abs(a - Double(raw[((y + 1) * side + x) * 4 + 3]) / 255))
                    }
                    continue
                }
                // 只看左边那条边外侧、与窗口同一段y范围内的带状区域，避开另外三条边与角上的效应
                guard p.y > frame.minY - margin, p.y < frame.maxY + margin else { continue }
                if p.x < frame.minX - margin, p.x > frame.minX - outward + margin {
                    bleedMax = Swift.max(bleedMax, a)
                    if x + 1 < side {
                        bleedJump = Swift.max(bleedJump, abs(a - Double(raw[(y * side + x + 1) * 4 + 3]) / 255))
                    }
                } else if p.x < frame.minX - outward - margin * 4 {
                    farOutsideMax = Swift.max(farOutsideMax, a)
                }
            }
        }
        print(String(format: "[光斑] 峰值alpha %.4f，窗口内相邻像素最大alpha跳变 %.5f，"
                            + "边外%.1fpx以内最大alpha %.5f、跳变 %.5f，再往外最大alpha %.5f",
                     peak, insideJump, outward * Double(side), bleedMax, bleedJump, farOutsideMax))
        XCTAssertGreaterThan(peak, 0.02, "光斑本身要看得见")
        // 改前整块是恒定alpha，边上的跳变等于峰值本身；柔和光斑的逐像素跳变要小一个量级以上
        XCTAssertLessThan(insideJump, peak * 0.1, "窗口内相邻像素跳变说明还有硬边")
        XCTAssertGreaterThan(bleedMax, peak * 0.3, "第14条：边缘外必须真的看得到光，不能整块塞在窗口内部")
        XCTAssertLessThanOrEqual(bleedMax, peak + 1.0 / 255, "边缘外不该比窗口内的峰值更亮")
        XCTAssertLessThan(bleedJump, peak * 0.1, "边缘外这一小段也要柔和，不能是硬边")
        XCTAssertEqual(farOutsideMax, 0, accuracy: 1.0 / 255, "outward以外必须严格回到0，不能无限泄漏")
    }

    // MARK: 第三十批第14条：四个探针位置的连续性（离屏出图见data/investigations/window-lighting-visibility/）

    /// 改前（决策201版本）的公式逐字照抄，**只用来在这条测试里生成「改前」对照数字，不是被测代码**：
    /// 质心到窗口矩形的距离先夹再量，质心一旦落进窗口内部（含恰好压在边线上，这时clamp是恒等函数、
    /// 距离恰好为0）就被`guard distance > 1e-6`整个挡掉。
    private func legacyGlowAlpha(balloonCentroid c: Vector2, window w: WindowObstacle, reach: Double) -> Double? {
        let clampedX = Swift.min(Swift.max(c.x, w.frame.minX), w.frame.maxX)
        let clampedY = Swift.min(Swift.max(c.y, w.frame.minY), w.frame.maxY)
        let distance = Vector2(x: clampedX, y: clampedY).distance(to: c)
        guard distance < reach, distance > 1e-6 else { return nil }
        let fade = 1.0 - distance / reach
        return 0.35 * fade * fade
    }

    /// 离屏画一张场景图：窗口画成浅灰矩形（描边框），气球与辉光按真实渲染管线画在上面，供人工核对。
    /// 这条测试用的`renderer`没有`register(asset:)`过任何形状，所以`balloons:`参数传进
    /// `BalloonRenderer.render`并不会真的画出气球（`draw()`里`guard let resources = shapes[...]`
    /// 找不到网格直接跳过），跟`testRenderedGlowHasNoHardEdge`故意传`balloons: []`是同一回事，
    /// 为了不引入资产加载。为了让PNG本身能看出气球在哪，这里手画一圈细描边当标记，
    /// 不填充、不参与alpha合成，不会影响辉光本身的读数。
    private func markBalloon(center: Vector2, radius: Double, viewport: BoardRect, side: Int, rgba: inout [UInt8]) {
        func worldOf(_ x: Int, _ y: Int) -> Vector2 {
            Vector2(x: viewport.minX + (Double(x) + 0.5) / Double(side) * viewport.width,
                    y: viewport.minY + (Double(side - 1 - y) + 0.5) / Double(side) * viewport.height)
        }
        let ringWidth = viewport.width / Double(side) * 1.5
        for y in 0..<side {
            for x in 0..<side {
                let p = worldOf(x, y)
                let d = (p - center).length
                guard abs(d - radius) < ringWidth else { continue }
                let i = y * side + x
                rgba[4 * i] = 140; rgba[4 * i + 1] = 30; rgba[4 * i + 2] = 60
            }
        }
    }

    private func writeSceneImage(frames: [BoardRect], balloon b: BalloonSnapshot,
                                 glows: [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)],
                                 renderer: BalloonRenderer, device: MTLDevice, viewport: BoardRect, to url: URL,
                                 glowOutwardFraction: Double = BalloonRenderer.spotOutwardFraction) {
        let side = 480
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                  width: side, height: side, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return }
        _ = renderer.render(texture: texture, balloons: [b], windows: [],
                            origin: Vector2(x: viewport.minX, y: viewport.minY),
                            sizeMeters: Vector2(x: viewport.width, y: viewport.height), glows: glows,
                            glowOutwardFraction: glowOutwardFraction)
        var raw = [UInt8](repeating: 0, count: side * side * 4)
        raw.withUnsafeMutableBytes { buf in
            texture.getBytes(buf.baseAddress!, bytesPerRow: side * 4,
                             from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        }
        func worldOf(_ x: Int, _ y: Int) -> Vector2 {
            Vector2(x: viewport.minX + (Double(x) + 0.5) / Double(side) * viewport.width,
                    y: viewport.minY + (Double(side - 1 - y) + 0.5) / Double(side) * viewport.height)
        }
        var rgba = [UInt8](repeating: 255, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                let i = y * side + x
                let bch = Double(raw[4 * i]) / 255, gch = Double(raw[4 * i + 1]) / 255
                let rch = Double(raw[4 * i + 2]) / 255, a = Double(raw[4 * i + 3]) / 255
                let p = worldOf(x, y)
                let inside = frames.contains { frame in
                    p.x >= frame.minX && p.x <= frame.maxX && p.y >= frame.minY && p.y <= frame.maxY
                }
                let base = inside ? 0.82 : 1.0
                rgba[4 * i] = UInt8(Swift.max(0, Swift.min(255, (rch + base * (1 - a)) * 255)))
                rgba[4 * i + 1] = UInt8(Swift.max(0, Swift.min(255, (gch + base * (1 - a)) * 255)))
                rgba[4 * i + 2] = UInt8(Swift.max(0, Swift.min(255, (bch + base * (1 - a)) * 255)))
                rgba[4 * i + 3] = 255
            }
        }
        let px = viewport.width / Double(side)
        for y in 0..<side {
            for x in 0..<side {
                let p = worldOf(x, y)
                let onFrame = frames.contains { frame in
                    let onX = (abs(p.x - frame.minX) < px || abs(p.x - frame.maxX) < px)
                            && p.y >= frame.minY - px && p.y <= frame.maxY + px
                    let onY = (abs(p.y - frame.minY) < px || abs(p.y - frame.maxY) < px)
                            && p.x >= frame.minX - px && p.x <= frame.maxX + px
                    return onX || onY
                }
                guard onFrame else { continue }
                let i = y * side + x
                rgba[4 * i] = 120; rgba[4 * i + 1] = 120; rgba[4 * i + 2] = 120
            }
        }
        markBalloon(center: Vector2(x: Double(b.centroid.x), y: Double(b.centroid.y)),
                   radius: Double(BalloonRenderer.equivalentRadius(b)), viewport: viewport, side: side, rgba: &rgba)
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let cgImage = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                                    bytesPerRow: side * 4, space: cs,
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: false,
                                    intent: .defaultIntent) else { return }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: url)
    }

    /// C4离屏验收：角落两侧的总光量相等，且两窗重叠时被前窗完整盖住的后窗边没有残余像素。
    /// 同时把B8要求的0.25、0.5、1.0外铺比例写成可人工比较的PNG，产品默认仍取0.5。
    func testWindowLightingContinuityAndOverlapOffscreen() throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("没有可用的Metal设备")
        }
        let side = 360
        let viewport = BoardRect(x: 0.85, y: 0.85, width: 1.4, height: 1.3)
        func renderRaw(balloon b: BalloonSnapshot,
                       glows: [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)],
                       fraction: Double = BalloonRenderer.spotOutwardFraction) -> [UInt8] {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                      width: side, height: side, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .shared
            guard let texture = device.makeTexture(descriptor: descriptor) else { return [] }
            XCTAssertTrue(renderer.render(texture: texture, balloons: [b], windows: [],
                                          origin: Vector2(x: viewport.minX, y: viewport.minY),
                                          sizeMeters: Vector2(x: viewport.width, y: viewport.height), glows: glows,
                                          glowOutwardFraction: fraction))
            var raw = [UInt8](repeating: 0, count: side * side * 4)
            raw.withUnsafeMutableBytes { buffer in
                texture.getBytes(buffer.baseAddress!, bytesPerRow: side * 4,
                                 from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            }
            return raw
        }
        func alpha(_ raw: [UInt8], at p: Vector2) -> Double {
            let x = Swift.max(0, Swift.min(side - 1, Int((p.x - viewport.minX) / viewport.width * Double(side))))
            let yFromBottom = Swift.max(0, Swift.min(side - 1, Int((p.y - viewport.minY) / viewport.height * Double(side))))
            return Double(raw[((side - 1 - yFromBottom) * side + x) * 4 + 3]) / 255
        }
        func alphaSum(_ raw: [UInt8]) -> Double {
            stride(from: 3, to: raw.count, by: 4).reduce(0.0) { $0 + Double(raw[$1]) / 255 }
        }

        let back = WindowObstacle(id: 20, frame: BoardRect(x: 1, y: 1, width: 1, height: 1),
                                  previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.01)
        let front = WindowObstacle(id: 10, frame: BoardRect(x: 1.5, y: 1, width: 0.6, height: 1),
                                   previousFrame: nil, velocity: .zero, layer: .normal, cornerRadius: 0.01)
        let hidden = balloon(id: 1, at: SIMD2(2.05, 1.5), radius: 0.06, color: .rose)
        let overlapGlows = WindowEdgeLighting.glows(balloons: [hidden], windows: [front, back], reach: 0.3)
        let overlapRaw = renderRaw(balloon: hidden, glows: overlapGlows)
        // 同一像素仍有MSAA在前窗外铺的尾缘，不能把它误判成后窗光；与未裁的后窗边峰值对照。
        let unoccludedGlows = WindowEdgeLighting.glows(balloons: [hidden], windows: [front], reach: 0.3)
            + WindowEdgeLighting.glows(balloons: [hidden], windows: [back], reach: 0.3)
        let unoccludedRaw = renderRaw(balloon: hidden, glows: unoccludedGlows)
        let coveredAlpha = alpha(overlapRaw, at: Vector2(x: 2.0, y: 1.5))
        let legacyAlpha = alpha(unoccludedRaw, at: Vector2(x: 2.0, y: 1.5))
        XCTAssertLessThan(coveredAlpha, legacyAlpha * 0.1,
                          "前窗遮住后，后窗右边中心的亮度应至少下降90%")

        let cornerFrame = BoardRect(x: 1, y: 1, width: 1, height: 1)
        let cornerA = balloon(id: 2, at: SIMD2(1.029, 1.031), radius: 0.06, color: .rose)
        let cornerB = balloon(id: 3, at: SIMD2(1.031, 1.029), radius: 0.06, color: .rose)
        let rawA = renderRaw(balloon: cornerA,
                             glows: WindowEdgeLighting.glows(balloons: [cornerA], windows: [window(cornerFrame)], reach: 0.3))
        let rawB = renderRaw(balloon: cornerB,
                             glows: WindowEdgeLighting.glows(balloons: [cornerB], windows: [window(cornerFrame)], reach: 0.3))
        XCTAssertEqual(alphaSum(rawA), alphaSum(rawB), accuracy: 4.0,
                       "跨过角平分线前后总光量应连续，不应整条换边")

        let dir = ProcessInfo.processInfo.environment["BALLOON_WINDOW_LIGHTING_OUTPUT_DIR"]
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("balloon-window-lighting-continuity").path
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let frames = [back.frame, front.frame]
        writeSceneImage(frames: frames, balloon: hidden, glows: overlapGlows, renderer: renderer, device: device,
                        viewport: viewport, to: URL(fileURLWithPath: "\(dir)/c4-overlap-hidden-back-edge.png"))
        writeSceneImage(frames: [cornerFrame], balloon: cornerA,
                        glows: WindowEdgeLighting.glows(balloons: [cornerA], windows: [window(cornerFrame)], reach: 0.3),
                        renderer: renderer, device: device, viewport: viewport,
                        to: URL(fileURLWithPath: "\(dir)/c4-corner-boundary.png"))
        for fraction in [0.25, 0.5, 1.0] {
            writeSceneImage(frames: frames, balloon: hidden, glows: overlapGlows, renderer: renderer, device: device,
                            viewport: viewport, to: URL(fileURLWithPath: "\(dir)/b8-outward-\(fraction).png"),
                            glowOutwardFraction: fraction)
        }
        print(String(format: "[C4] 遮挡后窗边中心alpha %.4f（未遮挡 %.4f），角线两侧总alpha %.1f / %.1f",
                     coveredAlpha, legacyAlpha, alphaSum(rawA), alphaSum(rawB)))
    }

    /// 第14条要求的四个探针位置：窗口外侧10 mm、跨边缘、窗口内侧10 mm、完全被盖住（远超`reach`）。
    /// 同时生成改前／改后的数字对照表（打印到stdout，README摘抄）与离屏PNG（人工核对用）。
    func testWindowLightingVisibilityFourScenarios() throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("没有可用的Metal设备")
        }
        let frame = BoardRect(x: 0, y: 0, width: 0.3, height: 0.24)
        let w = window(frame)
        let reach = 0.02
        let radius: Float = 0.04
        let scenarios: [(name: String, x: Double)] = [
            ("窗口外侧10mm", frame.minX - 0.01),
            ("跨边缘", frame.minX),
            ("窗口内侧10mm", frame.minX + 0.01),
            ("完全被盖住", frame.center.x)
        ]
        let outputRoot = ProcessInfo.processInfo.environment["BALLOON_WINDOW_LIGHTING_OUTPUT_DIR"]
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("balloon-window-lighting-continuity").path
        let dir = "\(outputRoot)/visibility-four-scenarios"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let viewport = BoardRect(x: frame.minX - 0.08, y: frame.minY - 0.04,
                                 width: frame.width + 0.16, height: frame.height + 0.08)
        var rows: [(name: String, legacy: Double?, current: Double?)] = []
        for (name, x) in scenarios {
            let c = Vector2(x: x, y: frame.center.y)
            let b = balloon(id: 1, at: SIMD2(Float(x), Float(frame.center.y)), radius: radius, color: .rose)
            let glows = WindowEdgeLighting.glows(balloons: [b], windows: [w], reach: reach)
            let current = glows.first.map { Double($0.color.w) }
            let legacy = legacyGlowAlpha(balloonCentroid: c, window: w, reach: reach)
            rows.append((name, legacy, current))
            writeSceneImage(frames: [frame], balloon: b, glows: glows, renderer: renderer, device: device,
                           viewport: viewport, to: URL(fileURLWithPath: "\(dir)/\(name).png"))
        }
        print("\n| 场景 | 改前alpha | 改后alpha |")
        print("|---|---|---|")
        for r in rows {
            print("| \(r.name) | \(r.legacy.map { String(format: "%.4f", $0) } ?? "无光斑") "
                + "| \(r.current.map { String(format: "%.4f", $0) } ?? "无光斑") |")
        }
        guard let outsideA = rows[0].current, let crossingA = rows[1].current, let insideA = rows[2].current else {
            return XCTFail("改后「窗口外侧10mm」「跨边缘」「窗口内侧10mm」三档都应产生光斑")
        }
        // 改前的bug：质心一进窗口（或恰好压线）就直接判空——这正是第14条「投在内部」与
        // 「突然出现」的根因，用改前公式复现一遍钉住，不依赖改后代码
        XCTAssertNil(rows[1].legacy, "改前：恰好压线时距离判0，直接判空——「跨边缘」这一刻凭空消失")
        XCTAssertNil(rows[2].legacy, "改前：窗口内侧完全没有光斑，这就是「投在内部」的反面（其实是「内部没有」）")
        XCTAssertNotNil(rows[0].legacy, "改前：窗口外侧本来就能出光斑，第14条的问题不在这一侧")
        XCTAssertNil(rows[3].legacy)
        XCTAssertNil(rows[3].current, "完全被盖住（远超reach）不该有光斑：两版本一致，是正常的物理边界，不是bug")
        XCTAssertGreaterThan(outsideA, 0)
        XCTAssertGreaterThan(insideA, 0, "第14条：窗口内侧也必须连续地有光，不能一进窗口就消失")
        XCTAssertEqual(crossingA, 0.35, accuracy: 0.02, "峰值应落在边线上，即「投在边缘」")
        XCTAssertEqual(outsideA, insideA, accuracy: 1e-9, "对称：改后的距离是无符号的box SDF，边线两侧同样10mm应给出相同的alpha")

        // 精细扫描：以1mm步长从外侧15mm走到内侧15mm，逐步比较相邻alpha——
        // 改前在跨过边界(x=frame.minX)那一步会从接近峰值直接摔到0（下面单独钉住这个反例）；
        // 改后每一步的变化都应当被同一条二次曲线的最大斜率夹住，不存在这种摔落。
        var maxStep = 0.0
        var previous: Double?
        for mm in stride(from: -15, through: 15, by: 1) {
            let x = frame.minX + Double(mm) / 1000.0
            let b = balloon(id: 1, at: SIMD2(Float(x), Float(frame.center.y)), radius: radius, color: .rose)
            let a = WindowEdgeLighting.glows(balloons: [b], windows: [w], reach: reach).first.map { Double($0.color.w) } ?? 0
            if let previous { maxStep = Swift.max(maxStep, abs(a - previous)) }
            previous = a
        }
        // 1mm步长、reach=20mm时，二次曲线`0.35×(1-d/reach)²`单步理论最大变化在d=0附近，约0.35×2/20=0.035；
        // 留有余量夹到0.06。改前的「摔落」是完整的0.35（峰值到0），远超这个上限，两者差一个量级以上。
        XCTAssertLessThan(maxStep, 0.06, "逐毫米扫描不该有台阶（改前跨界那一步会摔落整个峰值0.35）")

        var legacyMaxStep = 0.0
        var legacyPrevious: Double?
        for mm in stride(from: -15, through: 15, by: 1) {
            let x = frame.minX + Double(mm) / 1000.0
            let a = legacyGlowAlpha(balloonCentroid: Vector2(x: x, y: frame.center.y), window: w, reach: reach) ?? 0
            if let legacyPrevious { legacyMaxStep = Swift.max(legacyMaxStep, abs(a - legacyPrevious)) }
            legacyPrevious = a
        }
        XCTAssertGreaterThan(legacyMaxStep, 0.3, "改前的同一次扫描应当摔落，佐证「突然出现/消失」不是推断而是可复现的台阶")
        print(String(format: "逐毫米扫描（-15到+15mm，共31步）最大单步变化：改前 %.4f，改后 %.4f", legacyMaxStep, maxStep))
    }
}
