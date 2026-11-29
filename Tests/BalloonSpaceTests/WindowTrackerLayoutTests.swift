import XCTest
import AppKit
import BalloonCore
@testable import BalloonSpace

/// 窗口坐标换算在任意屏幕布局下的口径（需求方2026-09-18：
/// 「只开『仅在主显示器上运行』时窗口对气球完全不起作用，关掉后一切正常」，上下布局、主屏在下方小屏）。
///
/// 为什么能离屏测：`WindowTracker.refresh()`读的是真实`CGWindowListCopyWindowInfo`，摆不出真窗口；
/// 但「CG窗口坐标（主屏左上、y向下）→ AppKit全局坐标（主屏左下、y向上）→ 米」这一步
/// 已经抽成纯函数（`mainScreenTopPoints`／`pointsFrame`，与决策184 对`velocity`做的一样），
/// 可以喂任意布局逐条验。
final class WindowTrackerLayoutTests: XCTestCase {
    func testWindowLifecycleClassificationDoesNotInferCloseOrMinimizeFromOnscreenAbsence() {
        let known: Set<Int> = [10, 20, 30]
        let visible: Set<Int> = [10]
        XCTAssertEqual(WindowTracker.classifyWindowLifecycles(known: known, visible: visible, fullList: [10, 20, 30]), [
            WindowLifecycleEvent(windowID: 20, reason: .retainedOffscreen),
            WindowLifecycleEvent(windowID: 30, reason: .retainedOffscreen),
        ])
        XCTAssertEqual(WindowTracker.classifyWindowLifecycles(known: known, visible: visible, fullList: [10, 20]), [
            WindowLifecycleEvent(windowID: 20, reason: .retainedOffscreen),
            WindowLifecycleEvent(windowID: 30, reason: .closed),
        ])
        XCTAssertEqual(WindowTracker.classifyWindowLifecycles(known: known, visible: visible, fullList: nil), [
            WindowLifecycleEvent(windowID: 20, reason: .unconfirmed),
            WindowLifecycleEvent(windowID: 30, reason: .unconfirmed),
        ])
        XCTAssertEqual(WindowTracker.classifyWindowLifecycles(known: known, visible: visible, fullList: [10, 20, 30],
                                                              confirmedMinimized: [30]), [
            WindowLifecycleEvent(windowID: 20, reason: .retainedOffscreen),
            WindowLifecycleEvent(windowID: 30, reason: .minimized),
        ])
        XCTAssertEqual(WindowTracker.classifyWindowLifecycles(known: known, visible: visible, fullList: [10, 20],
                                                              confirmedMinimized: [30]), [
            WindowLifecycleEvent(windowID: 20, reason: .retainedOffscreen),
            WindowLifecycleEvent(windowID: 30, reason: .closed),
        ])
        XCTAssertEqual(WindowTracker.classifyWindowLifecycles(known: known, visible: [10, 30], fullList: [10, 20, 30],
                                                              confirmedMinimized: [30]), [
            WindowLifecycleEvent(windowID: 20, reason: .retainedOffscreen),
        ])
        XCTAssertEqual(WindowTracker.classifyWindowLifecycles(known: known, visible: visible, fullList: nil,
                                                              confirmedMinimized: [30]), [
            WindowLifecycleEvent(windowID: 20, reason: .unconfirmed),
            WindowLifecycleEvent(windowID: 30, reason: .minimized),
        ])
    }

    /// 需求方的布局：主屏 1512×982 在**下**，副屏 2560×1440 在**上**。
    /// AppKit 全局坐标里主屏原点恒为 (0,0)，上面那块的 y 从 982 起。
    private var verticalMainBottom: [ScreenProbe] {
        [ScreenProbe(displayID: 1, frame: NSRect(x: 0, y: 0, width: 1512, height: 982)),
         ScreenProbe(displayID: 2, frame: NSRect(x: 0, y: 982, width: 2560, height: 1440))]
    }

    /// 反过来：主屏是上面那块大屏，小屏在下（y 为负）。
    private var verticalMainTop: [ScreenProbe] {
        [ScreenProbe(displayID: 2, frame: NSRect(x: 0, y: 0, width: 2560, height: 1440)),
         ScreenProbe(displayID: 1, frame: NSRect(x: 0, y: -982, width: 1512, height: 982))]
    }

    /// 左右布局：主屏在左。
    private var horizontal: [ScreenProbe] {
        [ScreenProbe(displayID: 1, frame: NSRect(x: 0, y: 0, width: 1512, height: 982)),
         ScreenProbe(displayID: 2, frame: NSRect(x: 1512, y: 0, width: 2560, height: 1440))]
    }

    func testMainScreenTopIsTheMainScreenHeightInEveryLayout() {
        XCTAssertEqual(WindowTracker.mainScreenTopPoints(screens: verticalMainBottom), 982)
        XCTAssertEqual(WindowTracker.mainScreenTopPoints(screens: verticalMainTop), 1440)
        XCTAssertEqual(WindowTracker.mainScreenTopPoints(screens: horizontal), 982)
        XCTAssertEqual(WindowTracker.mainScreenTopPoints(screens: []), 0, "一块屏都没有时给0，别崩")
    }

    /// 没有原点在 (0,0) 的屏时（追踪线程拿到一份怪异的列表），退路不能挑「光标所在的屏」。
    /// 改动前那一行退到 `NSScreen.main`，上下布局里光标一到上面那块大屏，这个常数就从 982 变成 2422，
    /// 整张窗口表上移 1440 pt。
    func testMainScreenTopFallsBackToTheScreenContainingTheOrigin() {
        let weird = [ScreenProbe(displayID: 2, frame: NSRect(x: 0, y: 1, width: 2560, height: 1440)),
                     ScreenProbe(displayID: 1, frame: NSRect(x: -10, y: -10, width: 1512, height: 982))]
        XCTAssertEqual(WindowTracker.mainScreenTopPoints(screens: weird), 972,
                       "退到「包含原点的那块」，不是「最高的那块」，更不是光标所在的那块")
    }

    /// 主屏上的窗口必须落回主屏的允许区域里。这是「仅主屏时窗口不起作用」的判据：
    /// 只留主屏一块区域时，窗口一旦被换算到区域之外，气球永远碰不到它。
    private func assertWindowLandsOnMainRegion(_ screens: [ScreenProbe], line: UInt = #line) {
        let top = WindowTracker.mainScreenTopPoints(screens: screens)
        let main = screens.first { $0.frame.origin == .zero }!
        let pointsPerMeter = 630.0
        let mainRegion = BoardRect(x: Double(main.frame.minX) / pointsPerMeter,
                                   y: Double(main.frame.minY) / pointsPerMeter,
                                   width: Double(main.frame.width) / pointsPerMeter,
                                   height: Double(main.frame.height) / pointsPerMeter)
        // CG 坐标：主屏左上为原点、y 向下。取主屏正中一块 400×300 的窗口。
        let cg = CGRect(x: main.frame.minX + 100,
                        y: (main.frame.height - 982) / 2 + 300,   // 主屏内部，离主屏上沿 300 pt
                        width: 400, height: 300)
        let pts = WindowTracker.pointsFrame(cgBounds: cg, mainScreenTop: top, insetPoints: 0)
        let board = BoardRect(x: Double(pts.minX) / pointsPerMeter, y: Double(pts.minY) / pointsPerMeter,
                              width: Double(pts.width) / pointsPerMeter, height: Double(pts.height) / pointsPerMeter)
        XCTAssertGreaterThanOrEqual(board.minX, mainRegion.minX - 1e-9, "窗口跑到主屏区域左边去了", line: line)
        XCTAssertLessThanOrEqual(board.maxX, mainRegion.maxX + 1e-9, "窗口跑到主屏区域右边去了", line: line)
        XCTAssertGreaterThanOrEqual(board.minY, mainRegion.minY - 1e-9, "窗口跑到主屏区域下面去了", line: line)
        XCTAssertLessThanOrEqual(board.maxY, mainRegion.maxY + 1e-9,
                                 "窗口跑到主屏区域上面去了——「仅主屏时窗口对气球完全不起作用」就是这一幕", line: line)
    }

    func testWindowOnMainScreenStaysInsideMainRegionVerticalMainBottom() {
        assertWindowLandsOnMainRegion(verticalMainBottom)
    }

    func testWindowOnMainScreenStaysInsideMainRegionVerticalMainTop() {
        assertWindowLandsOnMainRegion(verticalMainTop)
    }

    func testWindowOnMainScreenStaysInsideMainRegionHorizontal() {
        assertWindowLandsOnMainRegion(horizontal)
    }

    /// 上面那块副屏上的窗口要落到副屏的区域里（y 高于主屏上沿），不能折回主屏。
    func testWindowOnSecondaryScreenLandsAboveMainRegion() {
        let screens = verticalMainBottom
        let top = WindowTracker.mainScreenTopPoints(screens: screens)
        // 副屏在主屏**上方**：CG 里它的 y 是负的（−1440 到 0）
        let cg = CGRect(x: 100, y: -1000, width: 400, height: 300)
        let pts = WindowTracker.pointsFrame(cgBounds: cg, mainScreenTop: top, insetPoints: 0)
        XCTAssertEqual(pts.minY, 982 + 700, accuracy: 1e-9, "副屏窗口应当落在主屏上沿之上")
        XCTAssertGreaterThan(pts.minY, 982, "不能折回主屏区域，否则两块屏的窗口会叠在一起")
    }

    /// 内缩（决策139）与 y 翻转的先后顺序：先内缩再翻，翻完上下对称。
    func testInsetIsAppliedBeforeTheFlipAndStaysSymmetric() {
        let top: CGFloat = 982
        let cg = CGRect(x: 100, y: 100, width: 400, height: 300)
        let none = WindowTracker.pointsFrame(cgBounds: cg, mainScreenTop: top, insetPoints: 0)
        let inset = WindowTracker.pointsFrame(cgBounds: cg, mainScreenTop: top, insetPoints: 10)
        XCTAssertEqual(inset.width, none.width - 20, accuracy: 1e-9)
        XCTAssertEqual(inset.height, none.height - 20, accuracy: 1e-9)
        XCTAssertEqual(inset.midY, none.midY, accuracy: 1e-9, "内缩不该让矩形整体上下移动")
        XCTAssertEqual(inset.midX, none.midX, accuracy: 1e-9)
        // 内缩到负尺寸时退回原矩形（既有行为）
        let tiny = CGRect(x: 0, y: 0, width: 50, height: 50)
        XCTAssertEqual(WindowTracker.pointsFrame(cgBounds: tiny, mainScreenTop: top, insetPoints: 30).width, 50)
    }

    /// 全屏窗口必须与对应屏幕的位置和尺寸重合。
    func testFullScreenDetectionMatchesEachScreenFrame() {
        let screens = verticalMainBottom
        XCTAssertTrue(WindowTracker.isFullScreen(CGRect(x: 0, y: 0, width: 1512, height: 982), screens: screens))
        XCTAssertTrue(WindowTracker.isFullScreen(CGRect(x: -462, y: -1440, width: 2560, height: 1440), screens: screens))
        XCTAssertFalse(WindowTracker.isFullScreen(CGRect(x: 0, y: -1440, width: 2560, height: 1440), screens: screens))
        XCTAssertFalse(WindowTracker.isFullScreen(CGRect(x: -462, y: -1368, width: 2560, height: 1440), screens: screens))
        XCTAssertFalse(WindowTracker.isFullScreen(CGRect(x: 0, y: 0, width: 1512, height: 900), screens: screens))
        XCTAssertFalse(WindowTracker.isFullScreen(CGRect(x: 0, y: 0, width: 1512, height: 982), screens: []),
                       "屏幕列表为空时不该把任何窗口判成全屏")
    }

    /// 速度差分只看两帧米制矩形，与布局无关；但主屏上沿一变（换布局、插拔屏），
    /// 同一个窗口的米坐标会整体跳一次，`resetVelocityHistory()`必须把历史清掉。
    func testVelocityHistoryResetAvoidsFakeSpeedAfterLayoutChange() {
        let tracker = WindowTracker()
        tracker.setPreviousFramesForTesting([7: BoardRect(x: 0, y: 0, width: 0.5, height: 0.4)])
        XCTAssertEqual(tracker.previousFramesForTesting().count, 1)
        let moved = BoardRect(x: 0, y: 2.3, width: 0.5, height: 0.4)   // 布局变化造成的整体跳变
        let fake = WindowTracker.velocity(from: tracker.previousFramesForTesting()[7], to: moved, elapsed: 1.0 / 60.0)
        XCTAssertGreaterThan(fake.y, 40 - 1e-9, "不清历史时差分出的假速度会顶到截断上限")
        tracker.resetVelocityHistory()
        XCTAssertTrue(tracker.previousFramesForTesting().isEmpty)
        XCTAssertEqual(WindowTracker.velocity(from: nil, to: moved, elapsed: 1.0 / 60.0), .zero)
    }
}
