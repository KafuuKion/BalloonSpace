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
        XCTAssertEqual(lights[0].position, near.centroid, "最近的排在前面")
        XCTAssertEqual(lights[1].position, mid.centroid)
        XCTAssertFalse(lights.contains { $0.position == far.centroid }, "远处的应被剔除")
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
        XCTAssertEqual(glows.count, 1)
        XCTAssertGreaterThanOrEqual(min(glows[0].a.y, glows[0].b.y), w.frame.minY - 1e-9)
        XCTAssertLessThanOrEqual(max(glows[0].a.y, glows[0].b.y), w.frame.maxY + 1e-9)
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
    /// 柔和光斑给出的是「峰值 ÷ 斑的像素跨度」这个量级的小数。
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
        var peak = 0.0, outsideMax = 0.0, insideJump = 0.0
        for y in 0..<side {
            for x in 0..<side {
                let a = Double(raw[(y * side + x) * 4 + 3]) / 255
                let p = world(x, y)
                let margin = 2.5 / Double(side)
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
                } else if p.x < frame.minX - margin || p.x > frame.maxX + margin
                       || p.y < frame.minY - margin || p.y > frame.maxY + margin {
                    outsideMax = Swift.max(outsideMax, a)
                }
            }
        }
        print(String(format: "[光斑] 峰值alpha %.4f，窗口内相邻像素最大alpha跳变 %.5f，窗口外最大alpha %.5f",
                     peak, insideJump, outsideMax))
        XCTAssertGreaterThan(peak, 0.02, "光斑本身要看得见")
        XCTAssertEqual(outsideMax, 0, accuracy: 1.0 / 255, "一点都不该漏到窗口外")
        // 改前整块是恒定alpha，边上的跳变等于峰值本身；柔和光斑的逐像素跳变要小一个量级以上
        XCTAssertLessThan(insideJump, peak * 0.1, "相邻像素跳变说明还有硬边")
    }
}
