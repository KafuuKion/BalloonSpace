import XCTest
import AppKit
import Metal
import BalloonCore
@testable import BalloonSpace

/// 上下双屏（主屏在下、外接屏在上）的复现与回归防护（需求方2026-09-18 实机报告）。
///
/// 两条现象与一条根因：
/// (a) 上屏只渲染了上方一条窄带，气球掉出这条带子就直接出现在下屏；
/// (b) 上屏的气球点不到、也点不出右键菜单，触发位置在它看起来的位置**下方**。
/// 根因是同一条：`LayerManager.makeSurface`把**全局**矩形当`contentRect`传给带`screen:`的
/// `NSWindow`初始化方法，而该方法按文档以**该屏左下角**为原点解释，副屏的覆盖窗口因此被
/// 加了两遍原点。决策179 把它列成「推测甲」，本文件里的`testWindowInitInterpretsContentRectInScreenSpace`
/// 是它的**实测**依据。
///
/// 三处口径必须一致，本文件逐条钉住：
/// 1. 覆盖窗口的`frame`严格等于该屏的全局`frame`（`makeSurface`）；
/// 2. 渲染原点取`Surface.screenFrame`（`render(_:displays:)`）；
/// 3. 命中换算走全局鼠标坐标（`InputRouter.toWorld`），与`DisplayDiagnostics.surfaceWindowOffScreen`同判据。
/// 只要 1 不成立，2 与 3 就各自偏掉一个屏幕原点——那正是 (a) 与 (b)。
final class VerticalDualDisplayTests: XCTestCase {

    // MARK: - 需求方的真实布局（2026-09-18 只读探针实测，见 data/investigations/vertical-dual-display/）

    /// 下方主屏：MacBook Air 内置屏，1710×1112 点、物理宽 290.53 mm、缩放 2。AppKit 里主屏原点恒为 (0,0)。
    static let bottomMain = ScreenProbe(displayID: 1, frame: NSRect(x: 0, y: 0, width: 1710, height: 1112),
                                        visibleFrame: NSRect(x: 0, y: 0, width: 1710, height: 1073),
                                        backingScaleFactor: 2, physicalWidthMillimeters: 290.5284237303463)
    /// 上方外接屏：2560×1440 点、物理宽 710.64 mm、缩放 2，原点 (-462, 1112)（水平居中对齐到主屏）。
    static let topExternal = ScreenProbe(displayID: 2, frame: NSRect(x: -462, y: 1112, width: 2560, height: 1440),
                                         visibleFrame: NSRect(x: -462, y: 1112, width: 2560, height: 1410),
                                         backingScaleFactor: 2, physicalWidthMillimeters: 710.6447980703551)
    static let realLayout = [bottomMain, topExternal]

    /// 同宽上下相接（决策179 死区表里记 0% 的那一格），只用来核对`wideArea`死区。
    static let sameWidthStacked = [
        bottomMain,
        ScreenProbe(displayID: 2, frame: NSRect(x: 0, y: 1112, width: 1710, height: 1112),
                    backingScaleFactor: 2, physicalWidthMillimeters: 290.5284237303463)
    ]

    private func pointsPerMeter(_ screens: [ScreenProbe], displayScale: Double = 1.0 / 8.0) -> Double {
        let main = screens.first { $0.isMain } ?? screens[0]
        return DisplayManager.pointsPerMeter(main: main, displayScale: displayScale).value
    }

    /// 修好之后的口径：覆盖窗口的 frame 就是该屏的全局 frame。
    private func fixedSurfaces(_ screens: [ScreenProbe]) -> [SurfaceProbe] {
        screens.flatMap { s in
            BalloonLayer.allCases.map {
                SurfaceProbe(displayID: s.displayID, layer: $0, screenFrame: s.frame,
                             windowFrame: s.frame, contentsScale: s.backingScaleFactor)
            }
        }
    }

    /// 改之前的口径：带`screen:`的初始化把全局矩形当屏内坐标，原点被加了两遍。
    /// 只用于把缺陷的量钉住（下面`testOldContentRectRuleMissesByExactlyTheScreenOrigin`），产品里已不存在。
    private func brokenSurfaces(_ screens: [ScreenProbe]) -> [SurfaceProbe] {
        screens.flatMap { s in
            BalloonLayer.allCases.map {
                SurfaceProbe(displayID: s.displayID, layer: $0, screenFrame: s.frame,
                             windowFrame: NSRect(x: s.frame.minX * 2, y: s.frame.minY * 2,
                                                 width: s.frame.width, height: s.frame.height),
                             contentsScale: s.backingScaleFactor)
            }
        }
    }

    /// 一只气球在世界里的位置，最终画到屏幕上的哪个点。
    ///
    /// 这是把三处口径串起来的那个量：渲染原点是`screenFrame`（世界点先化成相对该屏左下角的偏移），
    /// 而这块画布实际摆在`windowFrame`上。两者相等时它恒等于「世界点直接换算出的屏幕点」，
    /// 不相等时就整体偏掉一个差值——需求方看到的「画在上面、点在下面」正是这个差值。
    private func renderedPoint(world: Vector2, pointsPerMeter: Double, surface: SurfaceProbe) -> NSPoint {
        let p = NSPoint(x: world.x * pointsPerMeter, y: world.y * pointsPerMeter)
        return NSPoint(x: p.x - surface.screenFrame.minX + surface.windowFrame.minX,
                       y: p.y - surface.screenFrame.minY + surface.windowFrame.minY)
    }

    // MARK: - 实测：`NSWindow(contentRect:…screen:)` 的解释口径

    /// 决策179 推测甲的**实测**：带`screen:`时`contentRect`按该屏坐标系解释。
    ///
    /// 本机是上下双屏，副屏原点非零，这一条能真的跑起来；单屏机器上原点恒为 (0,0)、两种解释重合，
    /// 所以跳过（这正是这条缺陷在单屏上永远复现不了的原因）。
    /// **不显示窗口**：`defer: true`、不`orderFront`，只读回`frame`。
    func testWindowInitInterpretsContentRectInScreenSpace() throws {
        let offOrigin = NSScreen.screens.filter { $0.frame.origin != .zero }
        try XCTSkipIf(offOrigin.isEmpty, "需要一块原点非 (0,0) 的屏幕（单屏机器上两种解释重合）")
        for screen in offOrigin {
            let naive = NSWindow(contentRect: screen.frame, styleMask: [.borderless],
                                 backing: .buffered, defer: true, screen: screen)
            XCTAssertEqual(naive.frame.origin.x, screen.frame.origin.x * 2, accuracy: 0.5,
                           "把全局矩形当 contentRect 传进去，原点被加了两遍（决策179 推测甲）")
            XCTAssertEqual(naive.frame.origin.y, screen.frame.origin.y * 2, accuracy: 0.5)

            let fixed = NSWindow(contentRect: NSRect(origin: .zero, size: screen.frame.size),
                                 styleMask: [.borderless], backing: .buffered, defer: true, screen: screen)
            fixed.setFrame(screen.frame, display: false)
            XCTAssertEqual(fixed.frame, screen.frame, "修好之后窗口 frame 必须严格等于该屏的全局 frame")
        }
    }

    /// 产品路径本身：在**真实**屏幕上走一遍`LayerManager.rebuild`，每张表面的窗口都必须盖在它那块屏上。
    /// 多屏机器上这条就是 (a)(b) 的守门判据；单屏机器上它退化成既有的`DisplayRebuildTests`那条。
    /// 建表面时关掉`orderFrontRegardless`（决策106「测试一律离屏」），窗口不会出现在桌面上。
    func testRebuildPlacesEveryOverlayWindowOnItsOwnScreen() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "没有可用的Metal设备")
        try XCTSkipIf(NSScreen.screens.isEmpty, "没有可用的屏幕")
        LayerManager.suppressesOrderFrontForTesting = true
        defer { LayerManager.suppressesOrderFrontForTesting = false }
        let layers = LayerManager()
        let displays = DisplayManager()
        defer { layers.teardown() }
        displays.mainOnly = false
        displays.refresh()
        layers.rebuild(displays: displays)

        let probes = layers.surfaceProbes
        XCTAssertEqual(probes.count, displays.displays.count * BalloonLayer.allCases.count)
        for p in probes {
            XCTAssertEqual(p.windowFrame, p.screenFrame,
                           "显示器\(p.displayID)／\(p.layer.rawValue)：覆盖窗口没盖在它该盖的屏幕上")
        }
        // 同一份探针交给诊断：不能报出`surfaceWindowOffScreen`。
        var snapshot = DisplayStateSnapshot()
        snapshot.screens = NSScreen.screens.map { screen in
            let id = displays.displayID(of: screen)
            return ScreenProbe(displayID: Int(id), frame: screen.frame, visibleFrame: screen.visibleFrame,
                               backingScaleFactor: Double(screen.backingScaleFactor),
                               physicalWidthMillimeters: Double(CGDisplayScreenSize(id).width))
        }
        snapshot.selectedDisplayIDs = displays.displays.map { $0.id }
        snapshot.regions = displays.regions
        snapshot.surfaces = probes
        snapshot.pointsPerMeter = displays.pointsPerMeter
        snapshot.displayScale = displays.displayScale
        let codes = DisplayDiagnostics.analyze(snapshot).map { $0.code }
        XCTAssertFalse(codes.contains("surfaceWindowOffScreen"), "诊断报出了覆盖窗口不在位：\(codes)")
    }

    /// 真机上的命中往返：屏幕点 → 世界 → 屏幕点，逐屏误差必须小于 0.5 点。
    /// 走的是`InputRouter.toWorld`与`LayerManager.showMarquee`用的同两个函数（`DisplayManager`的）。
    func testScreenToWorldRoundTripOnThisMachine() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "没有可用的屏幕")
        let displays = DisplayManager()
        displays.mainOnly = false
        displays.refresh()
        XCTAssertGreaterThan(displays.pointsPerMeter, 0)
        for info in displays.displays {
            let f = info.frame
            for (fx, fy) in [(0.0, 0.0), (0.5, 0.5), (1.0, 1.0), (0.0, 1.0), (1.0, 0.0), (0.25, 0.75)] {
                let p = NSPoint(x: f.minX + f.width * fx, y: f.minY + f.height * fy)
                let back = displays.toPoints(displays.toWorld(p))
                XCTAssertEqual(back.x, p.x, accuracy: 0.5, "显示器\(info.id) 横向往返超差")
                XCTAssertEqual(back.y, p.y, accuracy: 0.5, "显示器\(info.id) 纵向往返超差")
            }
        }
    }

    // MARK: - 离屏：真实布局的数字（任何机器上都跑）

    /// 修好之后：真实上下布局里，任一世界点画出来的屏幕位置就是它本来的屏幕位置。
    func testFixedSurfacesRenderWhereTheyAreHit() {
        let ppm = pointsPerMeter(Self.realLayout)
        let surfaces = fixedSurfaces(Self.realLayout)
        for screen in Self.realLayout {
            guard let index = surfaces.firstIndex(where: { $0.displayID == screen.displayID && $0.layer == .normal })
            else { return XCTFail("没有该屏的普通层表面") }
            for (fx, fy) in [(0.05, 0.05), (0.5, 0.5), (0.95, 0.95), (0.5, 0.02)] {
                let p = NSPoint(x: screen.frame.minX + screen.frame.width * fx,
                                y: screen.frame.minY + screen.frame.height * fy)
                let world = Vector2(x: Double(p.x) / ppm, y: Double(p.y) / ppm)
                let drawn = renderedPoint(world: world, pointsPerMeter: ppm, surface: surfaces[index])
                XCTAssertEqual(drawn.x, p.x, accuracy: 0.5, "显示器\(screen.displayID)：画出来的位置横向偏了")
                XCTAssertEqual(drawn.y, p.y, accuracy: 0.5, "显示器\(screen.displayID)：画出来的位置纵向偏了")
            }
        }
    }

    /// 缺陷的量：旧口径下「画出来的位置」与「能点到的位置」正好差一个该屏的全局原点。
    /// 上屏是 (-462, +1112)：画得偏左 462 点、偏上 1112 点，所以触发位置在看到的位置**下方** 1112 点、
    /// 右侧 462 点——需求方那句「在屏幕实际位置的下方能找到触发位置」就是这个数。
    func testOldContentRectRuleMissesByExactlyTheScreenOrigin() {
        let ppm = pointsPerMeter(Self.realLayout)
        let broken = brokenSurfaces(Self.realLayout)
        for screen in Self.realLayout {
            guard let index = broken.firstIndex(where: { $0.displayID == screen.displayID && $0.layer == .normal })
            else { return XCTFail("没有该屏的普通层表面") }
            let p = NSPoint(x: screen.frame.midX, y: screen.frame.midY)
            let world = Vector2(x: Double(p.x) / ppm, y: Double(p.y) / ppm)
            let drawn = renderedPoint(world: world, pointsPerMeter: ppm, surface: broken[index])
            XCTAssertEqual(drawn.x - p.x, screen.frame.minX, accuracy: 0.5)
            XCTAssertEqual(drawn.y - p.y, screen.frame.minY, accuracy: 0.5)
        }
        // 上屏的具体数字（下屏原点为 0，不受影响）
        XCTAssertEqual(Self.topExternal.frame.minX, -462, accuracy: 0.5)
        XCTAssertEqual(Self.topExternal.frame.minY, 1112, accuracy: 0.5)
    }

    /// 「上屏只渲染了上方约 1/4」的数字解释：被位移后的覆盖窗口与它那块屏幕的交集。
    /// 交集纵向 328 点（1440 的 22.8%，贴在屏幕顶部），横向 2098 点（2560 的 82.0%），
    /// 面积占该屏 18.7%。窗口在**上**、内容原点仍按真实屏幕算，于是只有真实纵坐标落在
    /// 屏幕下缘那 328 点里的气球才画得出来，而且被画到屏幕顶部那条带子上。
    func testVisibleBandOnTopScreenIsAboutOneQuarter() {
        let screen = Self.topExternal.frame
        let displaced = NSRect(x: screen.minX * 2, y: screen.minY * 2, width: screen.width, height: screen.height)
        let overlap = displaced.intersection(screen)
        XCTAssertEqual(overlap.height, 328, accuracy: 0.5)
        XCTAssertEqual(overlap.width, 2098, accuracy: 0.5)
        XCTAssertEqual(overlap.maxY, screen.maxY, accuracy: 0.5, "可见的那一条贴在屏幕顶部")
        let heightFraction = Double(overlap.height / screen.height)
        XCTAssertEqual(heightFraction, 0.2278, accuracy: 0.001)
        let areaFraction = Double((overlap.width * overlap.height) / (screen.width * screen.height))
        XCTAssertEqual(areaFraction, 0.1867, accuracy: 0.001)
        // 掉出这条带子（真实纵坐标低于屏幕下缘）就换到下屏的表面上，中间没有过渡——
        // 屏幕上看到的就是「从上屏顶部那条带子的下沿直接跳到下屏」。
        XCTAssertEqual(overlap.minY - screen.minY, 1112, accuracy: 0.5,
                       "带子下沿离屏幕下缘 1112 点，正是下屏的高度")
    }

    /// 气球质心在上屏时必须归属到上屏的表面（决策179 已修的「退回第一张」不能再回来）。
    func testBalloonOnTopScreenPicksTopScreenSurface() {
        let ppm = pointsPerMeter(Self.realLayout)
        let surfaces = fixedSurfaces(Self.realLayout)
        for screen in Self.realLayout {
            for (fx, fy) in [(0.02, 0.02), (0.5, 0.5), (0.98, 0.98)] {
                let p = NSPoint(x: screen.frame.minX + screen.frame.width * fx,
                                y: screen.frame.minY + screen.frame.height * fy)
                for layer in BalloonLayer.allCases {
                    let pick = DisplayDiagnostics.surfaceIndex(centerPoints: p, layer: layer, surfaces: surfaces)
                    guard let index = pick.index else { return XCTFail("没挑出表面") }
                    XCTAssertFalse(pick.usedFallback, "屏内的点不该走退回分支")
                    XCTAssertEqual(surfaces[index].displayID, screen.displayID)
                    XCTAssertEqual(surfaces[index].layer, layer)
                }
            }
        }
        _ = ppm
    }

    /// 真实布局的允许区域（米）与`wideArea`死区。
    /// 上下相接**同宽**时死区为 0（决策179 表里那一格）；需求方这块外接屏比主屏宽，
    /// 外接矩形因此比两屏并集多出 14.5%，`wideArea`下气球可能停在那里没有力拉得回来
    /// （决策179 未修的那条，本次不动，只把数字记下来）。
    func testWideAreaDeadZone() {
        let ppmSame = pointsPerMeter(Self.sameWidthStacked)
        let sameRegions = DisplayManager.regions(screens: Self.sameWidthStacked, pointsPerMeter: ppmSame)
        XCTAssertEqual(DisplayDiagnostics.deadZoneArea(regions: sameRegions), 0, accuracy: 1e-9,
                       "上下相接同宽：死区必须是 0")

        let ppmReal = pointsPerMeter(Self.realLayout)
        XCTAssertEqual(ppmReal, 735.7284, accuracy: 0.001)
        let realRegions = DisplayManager.regions(screens: Self.realLayout, pointsPerMeter: ppmReal)
        XCTAssertEqual(realRegions.count, 2)
        XCTAssertEqual(realRegions[0].frame.width, 1710 / ppmReal, accuracy: 1e-9)
        XCTAssertEqual(realRegions[1].frame.minY, 1112 / ppmReal, accuracy: 1e-9)
        let dead = DisplayDiagnostics.deadZoneArea(regions: realRegions)
        let sum = realRegions.reduce(0.0) { $0 + $1.frame.width * $1.frame.height }
        XCTAssertEqual(dead / (dead + sum), 0.1447, accuracy: 0.001, "真实布局的外接矩形死区占比")
    }

    /// 只读探针：把这台机器当下的布局打印出来，方便把回报里的数字与实机对上。
    /// 不建窗口、不改任何状态。
    func testPrintCurrentLayout() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty, "没有可用的屏幕")
        let displays = DisplayManager()
        displays.mainOnly = false
        displays.refresh()
        print("当前屏幕布局（只读探针）：")
        for screen in NSScreen.screens {
            let id = displays.displayID(of: screen)
            print(String(format: "  id=%d 主屏=%@ frame=(%.0f, %.0f, %.0f×%.0f) visible=(%.0f, %.0f, %.0f×%.0f) scale=%.1f 物理宽=%.2f mm",
                         Int(id), screen.frame.origin == .zero ? "是" : "否",
                         screen.frame.minX, screen.frame.minY, screen.frame.width, screen.frame.height,
                         screen.visibleFrame.minX, screen.visibleFrame.minY,
                         screen.visibleFrame.width, screen.visibleFrame.height,
                         screen.backingScaleFactor, CGDisplayScreenSize(id).width))
        }
        print(String(format: "  pointsPerMeter=%.4f displayScale=%.6f 兜底比例=%@",
                     displays.pointsPerMeter, displays.displayScale, displays.usedFallbackScale ? "是" : "否"))
        for info in displays.displays {
            print(String(format: "  区域(米) id=%d x=%.4f y=%.4f w=%.4f h=%.4f",
                         info.id, info.region.frame.minX, info.region.frame.minY,
                         info.region.frame.width, info.region.frame.height))
        }
    }
}
