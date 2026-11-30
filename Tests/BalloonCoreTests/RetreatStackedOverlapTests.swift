import XCTest
@testable import BalloonCore

/// W1（P1，2026-11-29）：叠放的普通窗口按一个合并障碍量重叠比，不把同一块面积算两次。
final class RetreatStackedOverlapTests: XCTestCase {
    private func window(_ id: Int, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> WindowObstacle {
        let frame = BoardRect(x: x, y: y, width: w, height: h)
        return WindowObstacle(id: id, frame: frame, previousFrame: frame, velocity: .zero)
    }

    func testStackedWindowsCountTheirSharedAreaOnce() {
        let box = BoardRect(x: 0, y: 0, width: 0.3, height: 0.3)
        let zone = box.expanded(by: RetreatStateMachine.safetyMargin)
        let area = zone.width * zone.height
        let a = window(1, -0.5, -0.5, 0.6, 1.0)          // 盖住安全区左侧
        let b = window(2, -0.49, -0.49, 0.6, 1.0)        // 同一扇窗错开 1 cm 叠放
        let single = RetreatStateMachine.windowOverlapRatio(windows: [a], boundingBox: box) { _ in true }
        let stacked = RetreatStateMachine.windowOverlapRatio(windows: [a, b], boundingBox: box) { _ in true }
        let expectedSingle = (0.1 - zone.minX) * zone.height / area
        XCTAssertEqual(single, expectedSingle, accuracy: 1e-12, "只有一扇窗时与逐窗求和相同")
        let expectedUnion = (0.11 - zone.minX) * zone.height / area
        XCTAssertEqual(stacked, expectedUnion, accuracy: 1e-12, "叠窗取并集，只多出错开的 1 cm")
        XCTAssertLessThan(stacked, 2 * single - 1e-6, "逐窗求和会接近单窗的两倍")
    }
}
