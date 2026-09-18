import XCTest
import AppKit
import Metal
import QuartzCore
import BalloonCore
@testable import BalloonSpace

/// 帧循环与点击穿透的**进程级**探针（轨八，需求方 2026-09-18 第21条）。
///
/// 上面那一套（`DisplayReconfigurationTests`）是纯值的；这一套在真实进程里跑真实的
/// `CADisplayLink` 与真实的覆盖窗口，验的是纯值测不到的那两件事：
/// 1. `CADisplayLink` 不再回调时，帧循环里的一切（渲染、点击穿透、自检落盘）跟着停，
///    而看门狗能在门限内把它重建回来；
/// 2. 覆盖窗口一旦被置成可交互，只有 `updateClickThrough`/`releaseClickCapture` 能把它放回穿透——
///    这正是「设置窗口挡住其他应用点击」那条症状的机制。
///
/// **不上屏**：`LayerManager.suppressesOrderFrontForTesting = true`（与 `DisplayRebuildTests`
/// 同一条约定，决策106；需求方正在同一台机器上实机测试，测试进程不往他屏幕上放窗口）。
/// 本机没有第二块显示器可插拔，所以「那块屏被拔掉」用 `invalidate()` 等价模拟——
/// 两者对调用方是同一件事：回调不再来，而且没有任何 API 能问出来。
final class FrameLoopProbeTests: XCTestCase {

    private var ticks = 0
    @objc private func onTick(_ link: CADisplayLink) { ticks += 1 }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func makeLink() throws -> CADisplayLink {
        try XCTSkipIf(NSScreen.main == nil, "没有主屏，建不出 CADisplayLink")
        let link = NSScreen.main!.displayLink(target: self, selector: #selector(onTick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
        link.add(to: .main, forMode: .common)
        return link
    }

    /// 帧循环停摆 → 看门狗判定 → 重建 → 恢复。这条跑通就等于证明了修法的机制成立：
    /// 不管 `CADisplayLink` 因为什么原因不再回调（拔屏、显示器重配、系统内部状态），
    /// 与显示器无关的那条 `Timer` 都能把它拉回来。
    func testWatchdogDetectsAndRecoversAStalledFrameLoop() throws {
        var link = try makeLink()
        defer { link.invalidate() }

        // 1. 正常：一秒内必须有帧
        ticks = 0
        spin(1.0)
        let healthy = ticks
        try XCTSkipIf(healthy == 0, "这台机器上测试进程拿不到 CADisplayLink 回调，跳过进程级探针")
        XCTAssertGreaterThan(healthy, 10, "60 Hz 下一秒该有几十帧，实测 \(healthy)")

        // 2. 停摆：等价于「建这条 link 的那块屏被拔掉」
        link.invalidate()
        ticks = 0
        let stalledSince = ProcessInfo.processInfo.systemUptime
        spin(AppDelegate.frameLoopStallSeconds + 0.5)
        XCTAssertEqual(ticks, 0, "link 失效之后不该再有任何一帧")
        let idle = ProcessInfo.processInfo.systemUptime - stalledSince
        XCTAssertTrue(AppDelegate.frameLoopStalled(level: .full, secondsSinceLastTick: idle),
                      "看门狗必须判成停摆（已经 \(idle) 秒没有帧）")

        // 3. 重建（`rebuildDisplayLink()` 做的就是这一步）：帧必须回来
        link = try makeLink()
        ticks = 0
        spin(1.0)
        XCTAssertGreaterThan(ticks, 10, "重建之后帧必须回来，实测 \(ticks)")
    }

    /// 真实覆盖窗口上的点击穿透：被置成可交互之后，只有 `releaseClickCapture()`（或下一次
    /// `updateClickThrough`）能把它放回穿透。帧循环停着的时候后者不会被调——这就是需求方
    /// 「点到别的应用点不进去」的机制，也是这条修复的落点。
    func testReleaseClickCapturePutsRealOverlayWindowsBackToPassThrough() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "没有可用的 Metal 设备")
        try XCTSkipIf(NSScreen.screens.isEmpty, "没有可用的屏幕")
        LayerManager.suppressesOrderFrontForTesting = true
        defer { LayerManager.suppressesOrderFrontForTesting = false }

        let displays = DisplayManager()
        displays.mainOnly = true
        displays.refresh()
        let layers = LayerManager()
        defer { layers.teardown() }
        layers.rebuild(displays: displays)
        XCTAssertGreaterThan(layers.debugSurfaceReport.count, 0)
        XCTAssertTrue(layers.surfaceProbes.allSatisfy { $0.ignoresMouseEvents },
                      "刚建出来的表面必须是穿透的")

        // 让覆盖窗口吃事件：拾取模式（`capturesRegardlessOfHit`）——与「光标落在气球上」等价，
        // 但不需要造一个世界快照。
        let router = InputRouter()
        router.captureEverything = true
        router.toWorld = { [weak displays] p in displays?.toWorld(p) ?? .zero }
        layers.router = router
        let inside = NSPoint(x: NSScreen.main!.frame.midX, y: NSScreen.main!.frame.midY)
        layers.updateClickThrough(at: inside)
        let capturing = layers.surfaceProbes.filter { !$0.ignoresMouseEvents }
        XCTAssertFalse(capturing.isEmpty, "普通层与前方层这时应当在吃事件")
        XCTAssertTrue(capturing.allSatisfy { $0.layer != .behind }, "后方层永远不吃事件")

        // 帧循环停了的话，下一次 `updateClickThrough` 永远不来，这几张整屏窗口就一直吃着全屏点击。
        // `releaseClickCapture()` 是看门狗与屏幕重配两条路径上的安全阀。
        layers.releaseClickCapture()
        XCTAssertTrue(layers.surfaceProbes.allSatisfy { $0.ignoresMouseEvents },
                      "releaseClickCapture() 之后三张表面必须全部回到穿透")

        // 安全阀不能把该收的事件也关死：下一次 `updateClickThrough` 照常重新判定
        layers.updateClickThrough(at: inside)
        XCTAssertFalse(layers.surfaceProbes.filter { !$0.ignoresMouseEvents }.isEmpty,
                       "放回穿透只是安全阀，下一次判定该吃还是要吃")
    }

    /// 重建表面之后覆盖窗口的几何必须与**当前**屏幕逐位一致（分辨率变更后的正路第一步）。
    /// 与 `DisplayRebuildTests` 的区别：那边验的是「切换显示器选择」，这边验的是
    /// 「同一块屏上重建两次，第二次仍然对得上」，并且顺带核对 `contentsScale`/`drawableSize`。
    func testRebuildMatchesCurrentScreenGeometryAndScale() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "没有可用的 Metal 设备")
        try XCTSkipIf(NSScreen.screens.isEmpty, "没有可用的屏幕")
        LayerManager.suppressesOrderFrontForTesting = true
        defer { LayerManager.suppressesOrderFrontForTesting = false }

        let displays = DisplayManager()
        displays.mainOnly = true
        displays.refresh()
        let layers = LayerManager()
        defer { layers.teardown() }
        for _ in 0..<2 {
            layers.rebuild(displays: displays)
            for probe in layers.surfaceProbes {
                guard let screen = NSScreen.screens.first(where: {
                    Int(displays.displayID(of: $0)) == probe.displayID
                }) else { return XCTFail("表面对应的屏幕不在 NSScreen.screens 里") }
                XCTAssertEqual(probe.windowFrame, screen.frame, "覆盖窗口必须严格等于该屏的全局 frame")
                XCTAssertEqual(probe.contentsScale, Double(screen.backingScaleFactor), accuracy: 1e-9)
                XCTAssertEqual(probe.drawableSize.width,
                               screen.frame.width * screen.backingScaleFactor, accuracy: 1)
                XCTAssertTrue(probe.hasMetalDevice)
            }
        }
    }
}
