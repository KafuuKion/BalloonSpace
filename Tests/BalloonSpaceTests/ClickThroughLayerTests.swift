import XCTest
import AppKit
import BalloonCore
@testable import BalloonSpace

/// 点击穿透的分层判据（需求方2026-09-18 第6条：「后层退避中的气球仍抢前方窗口的点击：
/// 被临时提到前台挡住窗口、松开即回」）。
///
/// 缺陷机理：`InputRouter.shouldCapture`只答「光标下有没有球」，不看那只球在哪一层。
/// `BalloonHitTest.topmost`的层序是前 → 普通 → 后，**后方层的球照样算命中**；
/// `LayerManager.updateClickThrough`拿到这个true就把普通层与前层两张表面的`ignoresMouseEvents`
/// 一起关掉，而这两张表面盖在窗口**之上**，点击于是被它们吃掉、进`mouseDown`、
/// `grabBegin`把球提到`.front`挡住窗口，松开才还回去。
///
/// 这里测的是抽出来的纯值判据`LayerManager.clickThroughFlags`：输入是表面探针数组、光标的屏幕点
/// 与世界点、命中层级、普通层窗口表，输出是每张表面新的`ignoresMouseEvents`。
/// 不需要真的建`NSWindow`，因此锁屏、无显示器时也能跑。
final class ClickThroughLayerTests: XCTestCase {

    /// 一块13.6英寸主屏，与`MultiDisplayTests.main13`同口径。
    private let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)

    /// 三张表面（后方／普通／前方），出厂状态都是穿透。
    private func surfaces(displayID: Int = 1) -> [SurfaceProbe] {
        BalloonLayer.allCases.map {
            SurfaceProbe(displayID: displayID, layer: $0, screenFrame: screen, ignoresMouseEvents: true)
        }
    }

    /// 世界坐标里一个普通层窗口：屏幕中央一块，覆盖住待测的光标点。
    private func window(_ frame: BoardRect, layer: BalloonLayer = .normal) -> WindowObstacle {
        WindowObstacle(id: 900, frame: frame, previousFrame: nil, velocity: .zero,
                       layer: layer, cornerRadius: 0.0012)
    }

    private let covering = BoardRect(x: 0.5, y: 0.5, width: 1.0, height: 0.6)
    /// 落在`covering`里的世界点，与下面的屏幕点是同一个位置的两种表示（判据不换算，各喂各的）。
    private let insideWindow = Vector2(x: 1.0, y: 0.8)
    private let outsideWindow = Vector2(x: 0.1, y: 0.1)
    private let cursor = NSPoint(x: 700, y: 500)

    private func flags(hit: BalloonLayer?, world: Vector2, windows: [WindowObstacle],
                       forced: Bool = false, point: NSPoint? = nil,
                       dockRegions: [NSRect] = [], dockEdge: DockGeometry.Edge = .bottom) -> [BalloonLayer: Bool] {
        let s = surfaces()
        let out = LayerManager.clickThroughFlags(surfaces: s, screenPoint: point ?? cursor,
                                                 worldPoint: world, hitLayer: hit, windows: windows,
                                                 capturesRegardlessOfHit: forced,
                                                 dockRegions: dockRegions, dockEdge: dockEdge)
        return Dictionary(uniqueKeysWithValues: zip(s.map { $0.layer }, out))
    }

    // MARK: - 缺陷本身

    /// 主判据：后方层的球在窗口下面被点到时，三张表面全部保持穿透，点击原样落到窗口上。
    func testBehindLayerBalloonUnderWindowKeepsAllSurfacesTransparent() {
        let f = flags(hit: .behind, world: insideWindow, windows: [window(covering)])
        XCTAssertEqual(f[.behind], true, "后方层表面本来就不接受交互")
        XCTAssertEqual(f[.normal], true, "普通层表面盖在窗口之上，开了就等于抢走窗口的点击")
        XCTAssertEqual(f[.front], true, "前方层表面同理")
    }

    /// 反证：同一只后方层的球，光标点**不在**任何窗口里时照旧可点——
    /// 不能因为修这条缺陷把「桌面上点得到退避中的球」一并修没了。
    func testBehindLayerBalloonOutsideAnyWindowStillCaptures() {
        let f = flags(hit: .behind, world: outsideWindow, windows: [window(covering)])
        XCTAssertEqual(f[.normal], false, "窗口没挡着时后方层的球仍然要能点")
        XCTAssertEqual(f[.front], true, "后层命中由普通表面代理，不应开启空前层")
        XCTAssertEqual(f[.behind], true, "后方层表面在任何情况下都不收事件（既有约定）")
    }

    /// 窗口表为空（还没拿到第一份采样、或全被设置过滤掉）时不否决任何东西，等于回到改前行为。
    func testEmptyWindowTableDoesNotBlockCapture() {
        let f = flags(hit: .behind, world: insideWindow, windows: [])
        XCTAssertEqual(f[.normal], false)
    }

    func testBehindBalloonNeverTakesVisibleDockBackgroundClickEvenWhenObstacleFilterIsOff() {
        let bar = NSRect(x: 300, y: 0, width: 700, height: 80)
        let f = flags(hit: .behind, world: outsideWindow, windows: [],
                      point: NSPoint(x: 700, y: 50), dockRegions: [bar])
        XCTAssertEqual(f[.normal], true)
        XCTAssertEqual(f[.front], true)
    }

    func testHiddenDockTriggerEdgeStillPassesThrough() {
        let f = flags(hit: .behind, world: outsideWindow, windows: [],
                      point: NSPoint(x: 700, y: 5))
        XCTAssertEqual(f[.normal], true)
        XCTAssertEqual(f[.front], true)
        let outside = flags(hit: .behind, world: outsideWindow, windows: [],
                            point: NSPoint(x: 700, y: 13))
        XCTAssertEqual(outside[.normal], false)
    }

    func testLeftAndRightDockTriggerEdges() {
        let left = flags(hit: .behind, world: outsideWindow, windows: [],
                         point: NSPoint(x: 5, y: 500), dockEdge: .left)
        let right = flags(hit: .behind, world: outsideWindow, windows: [],
                          point: NSPoint(x: 1507, y: 500), dockEdge: .right)
        XCTAssertEqual(left[.normal], true)
        XCTAssertEqual(right[.front], true)
    }

    func testDockProtectionRetainsAnAlreadyStartedGesture() {
        let bar = NSRect(x: 300, y: 0, width: 700, height: 80)
        for point in [NSPoint(x: 700, y: 50), NSPoint(x: 700, y: 5)] {
            let f = flags(hit: .behind, world: outsideWindow, windows: [], forced: true,
                          point: point, dockRegions: [bar])
            XCTAssertEqual(f[.normal], false)
            XCTAssertEqual(f[.front], false)
        }
    }

    func testDockProtectionOnSecondaryScreenWithNegativeOrigin() {
        let secondary = NSRect(x: -1600, y: -900, width: 1600, height: 900)
        let probes = surfaces() + BalloonLayer.allCases.map {
            SurfaceProbe(displayID: 2, layer: $0, screenFrame: secondary, ignoresMouseEvents: true)
        }
        let points: [(DockGeometry.Edge, NSPoint)] = [
            (.bottom, NSPoint(x: -800, y: -895)),
            (.left, NSPoint(x: -1595, y: -400)),
            (.right, NSPoint(x: -5, y: -400))
        ]
        for (edge, point) in points {
            let out = LayerManager.clickThroughFlags(surfaces: probes, screenPoint: point,
                                                     worldPoint: outsideWindow, hitLayer: .behind, windows: [],
                                                     capturesRegardlessOfHit: false, dockEdge: edge)
            XCTAssertTrue(out.allSatisfy { $0 })
        }
        let bar = NSRect(x: -1200, y: -900, width: 800, height: 80)
        let out = LayerManager.clickThroughFlags(surfaces: probes, screenPoint: NSPoint(x: -800, y: -850),
                                                 worldPoint: outsideWindow, hitLayer: .behind, windows: [],
                                                 capturesRegardlessOfHit: false, dockRegions: [bar])
        XCTAssertTrue(out.allSatisfy { $0 })
    }

    func testAllBalloonLayersYieldNewClicksToVisibleAndHiddenDock() {
        let bar = NSRect(x: 300, y: 0, width: 700, height: 80)
        for layer in BalloonLayer.allCases {
            for point in [NSPoint(x: 700, y: 50), NSPoint(x: 700, y: 5)] {
                let f = flags(hit: layer, world: outsideWindow, windows: [], point: point, dockRegions: [bar])
                XCTAssertEqual(f[.normal], true)
                XCTAssertEqual(f[.front], true)
                let ongoing = flags(hit: layer, world: outsideWindow, windows: [], forced: true,
                                    point: point, dockRegions: [bar])
                XCTAssertEqual(ongoing[.normal], false)
                XCTAssertEqual(ongoing[.front], false)
            }
            for (edge, point) in [(DockGeometry.Edge.left, NSPoint(x: 5, y: 500)),
                                  (DockGeometry.Edge.right, NSPoint(x: 1507, y: 500))] {
                let f = flags(hit: layer, world: outsideWindow, windows: [], point: point, dockEdge: edge)
                XCTAssertEqual(f[.normal], true)
                XCTAssertEqual(f[.front], true)
            }
            let outside = flags(hit: layer, world: outsideWindow, windows: [],
                                point: NSPoint(x: 700, y: 81), dockRegions: [bar])
            let expectedNormal: [BalloonLayer: Bool] = [.behind: false, .normal: false, .front: true]
            let expectedFront: [BalloonLayer: Bool] = [.behind: true, .normal: true, .front: false]
            XCTAssertEqual(outside[.normal], expectedNormal[layer])
            XCTAssertEqual(outside[.front], expectedFront[layer])
        }
    }

    /// 只有**普通层**窗口挡得住后方层的球。`WindowObstacle.layer`是「这个窗口阻挡哪一层」，
    /// 不是普通层的窗口不在此列。
    func testNonNormalLayerWindowDoesNotBlockCapture() {
        let f = flags(hit: .behind, world: insideWindow, windows: [window(covering, layer: .behind)])
        XCTAssertEqual(f[.normal], false, "非普通层的窗口不该参与这条判据")
    }

    // MARK: - 不受影响的那几条

    /// 前层与普通层的球不受影响：它们画在窗口之上，点它们天经地义。
    func testFrontAndNormalLayerBalloonsAreUnaffectedByWindows() {
        let cases: [(BalloonLayer, Bool, Bool)] = [(.front, true, false), (.normal, false, true)]
        for (layer, normalIgnores, frontIgnores) in cases {
            let f = flags(hit: layer, world: insideWindow, windows: [window(covering)])
            XCTAssertEqual(f[.normal], normalIgnores)
            XCTAssertEqual(f[.front], frontIgnores)
            XCTAssertEqual(f[.behind], true)
        }
    }

    /// 「同一点前层有球以球为准」：命中口径由`BalloonHitTest.topmost`给（层序前 → 普通 → 后），
    /// 这里把它端到端走一遍，确认同一个点上前层的球会盖过后层的球、从而照常收事件。
    func testTopmostPrefersFrontLayerAtTheSamePoint() {
        let p = SIMD2<Float>(Float(insideWindow.x), Float(insideWindow.y))
        let behind = ClickThroughLayerTests.square(id: 1, center: insideWindow, half: 0.2, layer: .behind)
        let front = ClickThroughLayerTests.square(id: 2, center: insideWindow, half: 0.2, layer: .front)
        let hit = BalloonHitTest.topmost(in: [behind, front], point: p)
        XCTAssertEqual(hit, 2, "同一点上前层的球该先被命中")
        let layer = [behind, front].first { $0.id == hit }?.layer
        XCTAssertEqual(layer, .front)
        let f = flags(hit: layer, world: insideWindow, windows: [window(covering)])
        XCTAssertEqual(f[.front], false, "以球为准，命中的前层表面要收事件")
        XCTAssertEqual(f[.normal], true, "无需同时开启另一张表面")
    }

    /// 手势进行中／「连接」拾取模式一律照收：一个已经开始的拖动不能在球跑到
    /// 窗口后面的那一刻丢掉后续事件（`capturesRegardlessOfHit`那条理由不受分层判据否决）。
    /// 右键菜单开着时不再算进`capturesRegardlessOfHit`（见`InputRouterTests.testOpenMenuCapturesOnlyByHitAndCloseNotifies`）。
    func testGestureInProgressStillCapturesEvenBehindAWindow() {
        let f = flags(hit: .behind, world: insideWindow, windows: [window(covering)], forced: true)
        XCTAssertEqual(f[.normal], false, "手势进行中必须继续收事件，否则球永远粘在光标上")
        XCTAssertEqual(f[.front], false)
    }

    /// 光标下什么都没有时三张表面全穿透（既有行为，一并钉住）。
    func testNoBalloonUnderCursorKeepsEverythingTransparent() {
        let f = flags(hit: nil, world: outsideWindow, windows: [])
        XCTAssertEqual(f[.behind], true)
        XCTAssertEqual(f[.normal], true)
        XCTAssertEqual(f[.front], true)
    }

    /// 光标不在这张表面的屏幕矩形里时，不管命中什么都保持穿透（多屏时另一块屏的表面不受牵连）。
    func testSurfaceOnAnotherScreenStaysTransparent() {
        let other = SurfaceProbe(displayID: 2, layer: .normal,
                                 screenFrame: NSRect(x: 1512, y: 0, width: 1512, height: 982),
                                 ignoresMouseEvents: true)
        let out = LayerManager.clickThroughFlags(surfaces: [other], screenPoint: cursor,
                                                 worldPoint: outsideWindow, hitLayer: .normal,
                                                 windows: [], capturesRegardlessOfHit: false)
        XCTAssertEqual(out, [true], "光标不在这块屏上，它的表面不该被打开")
    }

    /// Dock矩形尚未识别时，也不能用空前层截获普通/后层气球上方的系统Dock。
    func testNormalAndBehindHitsNeverEnableEmptyFrontSurfaceWithoutDockGeometry() {
        for layer in [BalloonLayer.normal, .behind] {
            let f = flags(hit: layer, world: outsideWindow, windows: [],
                          point: NSPoint(x: 700, y: 50), dockRegions: [])
            XCTAssertEqual(f[.normal], false)
            XCTAssertEqual(f[.front], true)
            XCTAssertEqual(f[.behind], true)
        }
        let normalLevel = LayerManager.windowLevel(for: .normal).rawValue
        let dockLevel = Int(CGWindowLevelForKey(.dockWindow))
        XCTAssertLessThan(normalLevel, dockLevel, "代理表面必须位于系统Dock级别之下；这不是实际点击投递证明")
    }

    func testHeldContinuationKeepsBothSurfacesEvenWithoutCurrentHit() {
        let f = flags(hit: nil, world: outsideWindow, windows: [], forced: true)
        XCTAssertEqual(f[.normal], false)
        XCTAssertEqual(f[.front], false)
        XCTAssertEqual(f[.behind], true)
    }

    // MARK: - 夹具

    /// 一只轴对齐正方形的气球快照（命中测试只看`vertices`与`loopSizes`）。
    private static func square(id: BalloonID, center: Vector2, half: Double,
                               layer: BalloonLayer) -> BalloonSnapshot {
        let v: [SIMD2<Float>] = [
            SIMD2(Float(center.x - half), Float(center.y - half)),
            SIMD2(Float(center.x + half), Float(center.y - half)),
            SIMD2(Float(center.x + half), Float(center.y + half)),
            SIMD2(Float(center.x - half), Float(center.y + half))
        ]
        let c = SIMD2(Float(center.x), Float(center.y))
        return BalloonSnapshot(id: id, shape: .round, color: .ice, layer: layer, vertices: v,
                               loopSizes: [v.count], lambdaPerVertex: Array(repeating: 1, count: v.count),
                               regionShape: [0],
                               nozzle: NozzleSnapshot(base: c, axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
                               contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
                               isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
                               dominantSpecies: .air, centroid: c)
    }

    func testPendingPointerMappingKeepsEverySurfaceTransparent() {
        let probes = surfaces()
        for hit in [BalloonLayer.behind, .normal, .front] {
            for forced in [false, true] {
                let flags = LayerManager.clickThroughFlags(surfaces: probes, screenPoint: cursor,
                    worldPoint: insideWindow, hitLayer: hit, windows: [],
                    capturesRegardlessOfHit: forced, pointerMappingReady: false)
                XCTAssertEqual(flags, probes.map { _ in true })
            }
        }
    }

    func testPendingPointerMappingVetoesNewPressUntilReady() {
        XCTAssertFalse(LayerManager.newPressAllowed(surfaces: surfaces(), screenPoint: cursor,
            dockRegions: [], dockEdge: .bottom, pointerMappingReady: false))
        XCTAssertTrue(LayerManager.newPressAllowed(surfaces: surfaces(), screenPoint: cursor,
            dockRegions: [], dockEdge: .bottom, pointerMappingReady: true))
    }
}
