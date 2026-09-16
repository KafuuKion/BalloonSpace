import XCTest
import AppKit
import simd
import BalloonCore
@testable import BalloonSpace

/// 连接线的折线带几何（决策150）：居中、开口、拐角miter，`uv.x`写沿弧长的归一化参数供两端渐变。
final class ConnectionBandTests: XCTestCase {
    /// 直角折线：(0,0) → (1,0) → (1,1)，半宽0.1。
    private let pts = [Vector2(x: 0, y: 0), Vector2(x: 1, y: 0), Vector2(x: 1, y: 1)]

    private func band() -> [BalloonMeshBuffers.Vertex] {
        BalloonRenderer.polylineBand(pts, halfWidth: 0.1)
    }

    /// 两段，每段两个三角形。
    func testVertexCount() {
        XCTAssertEqual(band().count, 2 * 6)
        XCTAssertTrue(BalloonRenderer.polylineBand([Vector2(x: 0, y: 0)], halfWidth: 0.1).isEmpty,
                      "少于两个点画不出带子")
        XCTAssertTrue(BalloonRenderer.polylineBand(pts, halfWidth: 0).isEmpty, "半宽为0不画")
    }

    /// 带子居中：每个折线顶点两侧各偏移半宽，端点用相邻段法向、拐角用角平分。
    func testBandIsCentredWithMitreCorner() {
        let v = band()
        func near(_ p: SIMD2<Float>, _ x: Float, _ y: Float, _ label: String) {
            XCTAssertEqual(p.x, x, accuracy: 1e-5, label)
            XCTAssertEqual(p.y, y, accuracy: 1e-5, label)
        }
        // 第一段的六个顶点是[a0, a1, b0, b0, a1, b1]
        near(v[0].position, 0, -0.1, "起点向下半宽")
        near(v[1].position, 0, 0.1, "起点向上半宽")
        // 拐角(1,0)的偏移是两段法向(0,1)与(-1,0)的角平分乘√2，即(-0.1, 0.1)
        near(v[2].position, 1.1, -0.1, "拐角的一侧")
        near(v[5].position, 0.9, 0.1, "拐角的另一侧")
        // 末点(1,1)用第二段法向(-1,0)
        near(v[8].position, 1.1, 1.0, "末点的一侧")
        near(v[11].position, 0.9, 1.0, "末点的另一侧")
    }

    /// `uv.x`沿弧长从0走到1，中间拐角在一半处（两段等长）。
    func testGradientParameterFollowsArcLength() {
        let v = band()
        XCTAssertEqual(v[0].uv.x, 0, accuracy: 1e-6)
        XCTAssertEqual(v[2].uv.x, 0.5, accuracy: 1e-6, "两段等长，拐角在弧长一半")
        XCTAssertEqual(v[11].uv.x, 1, accuracy: 1e-6)
        // 单调不减
        var last: Float = -1
        for k in stride(from: 0, to: v.count, by: 6) {
            XCTAssertGreaterThanOrEqual(v[k].uv.x, last)
            last = v[k].uv.x
        }
    }

    /// 绳子的不透明度随气球自身透明度走（决策150对「透明度与气球接近」的口径）。
    func testAlphaScaleIsApplied() {
        XCTAssertEqual(BalloonRenderer.connectionAlphaScale, 0.85, accuracy: 1e-9)
    }
}
