import XCTest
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
}
