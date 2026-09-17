import XCTest
import BalloonCore
@testable import BalloonSpace

/// §2「全屏窗口时暂停」判据的离屏单测（决策184排期批三，`docs/power-saving-design.md`§2 +
/// 新增待办一的结论）。只测纯值判据本身（`FullscreenPauseEvaluator`）——真实运行时探测
/// （`NSScreen`/`ObstacleSnapshot`）不在这一批接线范围内，见该类型顶注。
final class FullscreenPauseEvaluatorTests: XCTestCase {

    /// 一块1512×982的屏，菜单栏24点、没有Dock（与`FullscreenCornerAreaTests`同一口径）。
    private let screen = FullscreenPauseEvaluator.Screen(
        frame: BoardRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: BoardRect(x: 0, y: 0, width: 1512, height: 958)
    )

    private let fullyCoveringWindow = BoardRect(x: 0, y: 0, width: 1512, height: 982)

    func testQualifiesWhenWindowFullyCoversFrameAndNoFrontBalloon() {
        let ok = FullscreenPauseEvaluator.screenQualifiesForPause(
            screen: screen, normalWindowFrames: [fullyCoveringWindow],
            balloons: [.init(centroid: Vector2(x: 756, y: 491), layer: .normal)]
        )
        XCTAssertTrue(ok)
    }

    func testDoesNotQualifyWhenNoWindowCoversEnough() {
        // 只盖住一半面积，远低于98%门槛
        let halfWindow = BoardRect(x: 0, y: 0, width: 1512, height: 491)
        let ok = FullscreenPauseEvaluator.screenQualifiesForPause(
            screen: screen, normalWindowFrames: [halfWindow], balloons: []
        )
        XCTAssertFalse(ok)
    }

    func testCoverageComfortablyAboveThresholdQualifies() {
        // 覆盖率99%，明显在98%门槛之上（不测精确边界值，避免浮点比较的脆弱性）。
        let window = BoardRect(x: 0, y: 0, width: 1512, height: 982 * 0.99)
        let ok = FullscreenPauseEvaluator.screenQualifiesForPause(screen: screen, normalWindowFrames: [window], balloons: [])
        XCTAssertTrue(ok)
    }

    func testCoverageComfortablyBelowThresholdDoesNotQualify() {
        // 覆盖率95%，明显在98%门槛之下。
        let window = BoardRect(x: 0, y: 0, width: 1512, height: 982 * 0.95)
        let ok = FullscreenPauseEvaluator.screenQualifiesForPause(screen: screen, normalWindowFrames: [window], balloons: [])
        XCTAssertFalse(ok)
    }

    /// §2需求方接受的例外：前方层有气球时不暂停（前方层画在窗口之上，暂停会被感知到）。
    func testFrontLayerBalloonPreventsQualification() {
        let ok = FullscreenPauseEvaluator.screenQualifiesForPause(
            screen: screen, normalWindowFrames: [fullyCoveringWindow],
            balloons: [.init(centroid: Vector2(x: 756, y: 491), layer: .front)]
        )
        XCTAssertFalse(ok)
    }

    /// behind层气球不受这条例外影响（只有front才不暂停）。
    func testBehindLayerBalloonDoesNotPreventQualification() {
        let ok = FullscreenPauseEvaluator.screenQualifiesForPause(
            screen: screen, normalWindowFrames: [fullyCoveringWindow],
            balloons: [.init(centroid: Vector2(x: 756, y: 491), layer: .behind)]
        )
        XCTAssertTrue(ok)
    }

    /// 新增待办一的兜底：质心落在frame里但visibleFrame外（菜单栏那条留白），
    /// 这只球其实看得见，不能判定"全屏、可以暂停"。
    func testBalloonCentroidInMenuBarStripPreventsQualification() {
        let inMenuBarStrip = Vector2(x: 756, y: 970)   // y=970在[958,982]区间，frame里、visibleFrame外
        XCTAssertTrue(screen.frame.contains(inMenuBarStrip))
        XCTAssertFalse(screen.visibleFrame.contains(inMenuBarStrip))
        let ok = FullscreenPauseEvaluator.screenQualifiesForPause(
            screen: screen, normalWindowFrames: [fullyCoveringWindow],
            balloons: [.init(centroid: inMenuBarStrip, layer: .normal)]
        )
        XCTAssertFalse(ok)
    }

    /// 质心在visibleFrame内（正常可见区域）不触发兜底。
    func testBalloonCentroidInsideVisibleFrameDoesNotPreventQualification() {
        let insideVisible = Vector2(x: 756, y: 491)
        let ok = FullscreenPauseEvaluator.screenQualifiesForPause(
            screen: screen, normalWindowFrames: [fullyCoveringWindow],
            balloons: [.init(centroid: insideVisible, layer: .normal)]
        )
        XCTAssertTrue(ok)
    }

    func testNoNormalWindowsMeansNotQualified() {
        let ok = FullscreenPauseEvaluator.screenQualifiesForPause(screen: screen, normalWindowFrames: [], balloons: [])
        XCTAssertFalse(ok)
    }

    func testDegenerateScreenNeverQualifies() {
        let degenerate = FullscreenPauseEvaluator.Screen(frame: BoardRect(x: 0, y: 0, width: 0, height: 0),
                                                         visibleFrame: BoardRect(x: 0, y: 0, width: 0, height: 0))
        let ok = FullscreenPauseEvaluator.screenQualifiesForPause(screen: degenerate, normalWindowFrames: [], balloons: [])
        XCTAssertFalse(ok)
    }
}
