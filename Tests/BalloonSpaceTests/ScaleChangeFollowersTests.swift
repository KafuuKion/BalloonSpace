import XCTest
import AppKit
import BalloonCore
@testable import BalloonSpace

/// 决策184「换算比例变更后三处没跟上」里归属本次修复的两处（第三处`LayerManager.globalLight`
/// 由另一位agent处理，不在这里）。两处都是`displays.pointsPerMeter`变了之后，某个陈旧持有者
/// 没跟着更新，而不是本身算错。全部离屏，不读真实`NSScreen`、不开窗口。
final class ScaleChangeFollowersTests: XCTestCase {

    // MARK: 归1——router.pointsToMeters

    /// `AppDelegate.routerPointsToMeters(pointsPerMeter:)`是从`configureInteraction()`里
    /// 唯一一次赋值抽出来的纯函数（决策184归1）。两个不同的`pointsPerMeter`必须换算出不同的系数，
    /// 且系数应为其倒数——这就是命中判定/拖拽增益在比例变了之后应当跟着变的量。
    func testRouterPointsToMetersFollowsDisplayScale() {
        // 决策183排查记录里实测的两档：出厂1/8 对应642.86，需求方老配置回填后对应450.00
        let before = AppDelegate.routerPointsToMeters(pointsPerMeter: 642.857)
        let after = AppDelegate.routerPointsToMeters(pointsPerMeter: 450.0)
        XCTAssertEqual(before, 1.0 / 642.857, accuracy: 1e-9)
        XCTAssertEqual(after, 1.0 / 450.0, accuracy: 1e-9)
        XCTAssertNotEqual(before, after, "两个不同的pointsPerMeter必须换算出不同的系数，否则比例变了路由器不跟")
        // 换算比例差了约1/0.7，`pointsToMeters`（其倒数）也应当跟着差同样的比例
        XCTAssertEqual(after / before, 642.857 / 450.0, accuracy: 1e-6)
    }

    /// `pointsPerMeter <= 0`（尚未`refresh()`过或读数异常）时不能除零/产生无穷大，退回到裁剪后的下限。
    func testRouterPointsToMetersGuardsAgainstZero() {
        let v = AppDelegate.routerPointsToMeters(pointsPerMeter: 0)
        XCTAssertTrue(v.isFinite)
        XCTAssertGreaterThan(v, 0)
    }

    // MARK: 归2——WindowTracker.previousFrames跨比例变更

    /// 复现决策183排查记录「顺带记下」的第3条：屏幕中心一个静止不动的窗口，比例从642.86变到450，
    /// 若`previousFrames`不清空，差分会把这次纯粹的换算跳变误判成窗口在移动。
    ///
    /// 场景取自`display-regression-0.10.0/README.md`：主屏1512×982pt，窗口400×300pt正中央
    /// （screen center = (756, 491) pt，与窗口自身尺寸无关）。
    func testStaleFrameHistoryProducesFakeVelocityAfterScaleChange() {
        let centerPoints = NSPoint(x: 756, y: 491)
        let oldPPM = 642.857, newPPM = 450.0
        let oldFrame = BoardRect(x: Double(centerPoints.x) / oldPPM - 0.01, y: Double(centerPoints.y) / oldPPM - 0.01,
                                 width: 0.02, height: 0.02)
        let newFrame = BoardRect(x: Double(centerPoints.x) / newPPM - 0.01, y: Double(centerPoints.y) / newPPM - 0.01,
                                 width: 0.02, height: 0.02)
        let elapsed = 1.0 / 60.0  // 默认captureHz=60

        // 改前的行为：历史不清空，差分把比例跳变误判成速度
        let fake = WindowTracker.velocity(from: oldFrame, to: newFrame, elapsed: elapsed)
        XCTAssertGreaterThan(fake.length, 10.0,
                             "不清空历史时，642.86→450这一档换算跳变应当被误判成两位数m/s的假速度")

        // 改后的行为：AppDelegate在displays.refresh()之后调用tracker.resetVelocityHistory()，
        // 下一帧对同一个windowID是previousFrame == nil，速度重新从零起算
        let tracker = WindowTracker()
        tracker.setPreviousFramesForTesting([42: oldFrame])
        XCTAssertFalse(tracker.previousFramesForTesting().isEmpty)
        tracker.resetVelocityHistory()
        XCTAssertTrue(tracker.previousFramesForTesting().isEmpty, "resetVelocityHistory()之后历史必须是空的")
        let real = WindowTracker.velocity(from: tracker.previousFramesForTesting()[42], to: newFrame, elapsed: elapsed)
        XCTAssertEqual(real, .zero, "清空历史之后，比例变化那一帧的速度必须是0，而不是假速度")
    }

    /// `velocity(from:to:elapsed:)`本身的裁剪：任何真实拖动也不能超过`cap`（默认40 m/s）。
    func testVelocityClampsToCap() {
        let previous = BoardRect(x: 0, y: 0, width: 1, height: 1)
        let frame = BoardRect(x: 100, y: 0, width: 1, height: 1)  // 100 m/一次采样，远超真实拖动
        let v = WindowTracker.velocity(from: previous, to: frame, elapsed: 1.0 / 60.0)
        XCTAssertEqual(v.x, 40.0, accuracy: 1e-9)
    }

    /// `previousFrame == nil`（窗口第一次出现，或历史刚被清空）时速度必须是0，不是崩溃或nan。
    func testVelocityWithNoPreviousFrameIsZero() {
        let frame = BoardRect(x: 1, y: 1, width: 1, height: 1)
        let v = WindowTracker.velocity(from: nil, to: frame, elapsed: 1.0 / 60.0)
        XCTAssertEqual(v, .zero)
    }
}
