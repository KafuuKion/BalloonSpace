import XCTest
import BalloonCore
@testable import BalloonSpace

/// 「仅在主显示器上运行」开着时边界一律按硬边界（需求方2026-09-18）。
///
/// 病征：用户先在「多显示器行为」里选了软边界，再打开「仅在主显示器上运行」。
/// 设置界面那一栏这时是灰的（`SettingsView`的`.disabled(model.settings.mainDisplayOnly)`），
/// 但**存下来的值还在**，`displays.mode`与世界的`PhysicsSettings.boundaryMode`照抄它，
/// 于是屏幕边缘仍然按软边界走——拖动中的气球不受边界约束，能被拖出屏幕再也拿不回来。
final class MainDisplayOnlyBoundaryTests: XCTestCase {
    func testMainDisplayOnlyForcesHardBoundary() {
        var s = AppSettings()
        s.mainDisplayOnly = true
        for mode in [BoundaryMode.soft, .connected, .wideArea, .selectedDisplays, .hard] {
            s.multiDisplayMode = mode
            XCTAssertEqual(AppDelegate.effectiveBoundaryMode(s), .hard,
                           "仅主屏时「\(mode.rawValue)」也要按硬边界：只有一块允许区域，软边界没有去处")
        }
    }

    func testBoundaryFollowsSettingWhenMainDisplayOnlyIsOff() {
        var s = AppSettings()
        s.mainDisplayOnly = false
        for mode in [BoundaryMode.soft, .connected, .wideArea, .selectedDisplays, .hard] {
            s.multiDisplayMode = mode
            XCTAssertEqual(AppDelegate.effectiveBoundaryMode(s), mode,
                           "关掉仅主屏之后「多显示器行为」才真正起作用")
        }
    }

    /// 需求方那条具体路径：先选软边界、再打开仅主屏。
    func testSoftThenMainDisplayOnlyEndsUpHard() {
        var s = AppSettings()
        s.multiDisplayMode = .soft
        s.mainDisplayOnly = false
        XCTAssertEqual(AppDelegate.effectiveBoundaryMode(s), .soft)
        s.mainDisplayOnly = true
        XCTAssertEqual(AppDelegate.effectiveBoundaryMode(s), .hard)
        s.mainDisplayOnly = false
        XCTAssertEqual(AppDelegate.effectiveBoundaryMode(s), .soft, "关回去要还原用户选的那一档，不能被钉死")
    }

    /// 诊断不该把「仅主屏强制硬边界」报成异常（`DisplayDiagnostics.analyze`的`boundaryModeMismatch`）。
    func testDiagnosticsDoNotFlagForcedHardBoundary() {
        var snapshot = DisplayStateSnapshot()
        snapshot.mainDisplayOnly = true
        snapshot.multiDisplayMode = .soft
        snapshot.boundaryMode = .hard
        XCTAssertFalse(DisplayDiagnostics.analyze(snapshot).contains { $0.code == "boundaryModeMismatch" },
                       "仅主屏时世界用硬边界是有意的，不是漂移")

        snapshot.boundaryMode = .soft
        XCTAssertTrue(DisplayDiagnostics.analyze(snapshot).contains { $0.code == "boundaryModeMismatch" },
                      "仅主屏时世界却在用软边界，这才是漂移")
    }
}
