import XCTest
import AppKit
import BalloonCore
@testable import BalloonSpace

/// 右键在气球上的行为（决策126）：按下不弹菜单，松开时才决定弹菜单还是框选。
/// 在此之前按下即弹，右键拖拽被整个吞掉，用户没法框选多只气球去测连接与捆绑（需求方2026-09-16）。
///
/// 决策182：右键这条路径**不发** `.grabBegin`/`.grabEnd`。原因见`InputRouter.swift`里
/// 该分支的注释——`grabBegin`会把已退避的球提到`.front`，导致右键菜单打开前层级就变了，
/// 「移动到所有窗口前面」因此总是打勾、误导用户。
final class InputRouterTests: XCTestCase {
    private func makeRouter(sent: @escaping ([WorldCommand]) -> Void,
                            menuOpened: @escaping (BalloonID?) -> Void,
                            marquee: @escaping (BoardRect?) -> Void,
                            selected: Set<BalloonID> = [],
                            layers: [BalloonID: BalloonLayer] = [:]) -> InputRouter {
        let router = InputRouter()
        router.send = sent
        router.onMarquee = marquee
        router.openContextMenu = { id, _, done in
            menuOpened(id)
            done()
        }
        // 1 pt = 1 mm，方便按点数推算世界坐标
        router.toWorld = { Vector2(x: Double($0.x) / 1000.0, y: Double($0.y) / 1000.0) }
        // 两只方形气球：7号覆盖(0,0)到(1,1)，8号覆盖(2,0)到(3,1)（远到不影响既有用例的命中测试）
        func square(id: BalloonID, x: Float) -> BalloonSnapshot {
            let q: [SIMD2<Float>] = [SIMD2(x, 0), SIMD2(x + 1, 0), SIMD2(x + 1, 1), SIMD2(x, 1)]
            return BalloonSnapshot(
                id: id, shape: .round, color: .ice, layer: layers[id] ?? .normal,
                vertices: q, loopSizes: [4], lambdaPerVertex: [1, 1, 1, 1], regionShape: [0],
                nozzle: NozzleSnapshot(base: SIMD2(x + 0.5, 0), axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
                contactNormals: [], isSelected: selected.contains(id), isGrabbed: false, isPinned: false,
                isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
                dominantSpecies: .air, centroid: SIMD2(x + 0.5, 0.5))
        }
        let snap = WorldSnapshot(tick: 0, simTime: 0, balloons: [square(id: 7, x: 0), square(id: 8, x: 2)],
                                 connections: [], sharedNozzleNodes: [], isPaused: false,
                                 effectiveTimeScale: 1, stepDuration: 0)
        router.snapshot = { snap }
        return router
    }

    /// 在气球上右键按下、原地松开：弹菜单，且命令序列里没有`.grabBegin`（决策182）。
    func testRightClickWithoutDragOpensMenu() {
        var commands: [WorldCommand] = []
        var opened: [BalloonID?] = []
        var marquees: [BoardRect?] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) },
                                menuOpened: { opened.append($0) },
                                marquee: { marquees.append($0) })
        let p = NSPoint(x: 100, y: 100)
        router.mouseDown(at: p, modifiers: [], rightButton: true)
        XCTAssertTrue(opened.isEmpty, "按下时不应该弹菜单")
        XCTAssertFalse(commands.contains { if case .grabBegin = $0 { return true } else { return false } },
                       "决策182：右键按下不该发grabBegin")
        router.mouseUp(at: p, modifiers: [])
        XCTAssertEqual(opened.count, 1)
        XCTAssertEqual(opened.first ?? nil, 7)
        XCTAssertTrue(marquees.isEmpty, "没移动就不该有框选")
        XCTAssertFalse(commands.contains { if case .grabBegin = $0 { return true } else { return false } },
                       "决策182：整个手势（含菜单关闭）都不该发grabBegin")
        XCTAssertFalse(commands.contains { if case .grabEnd = $0 { return true } else { return false } },
                       "没发过grabBegin，就不该发孤儿grabEnd")
    }

    /// 右键点在**已退避**（`.behind`）的气球上：同样不发`.grabBegin`，
    /// 因此不会把它提到`.front`——这正是决策182要修的「菜单勾选项显示错层级」的根源。
    func testRightClickOnRetreatedBalloonDoesNotSendGrabBegin() {
        var commands: [WorldCommand] = []
        var opened: [BalloonID?] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) },
                                menuOpened: { opened.append($0) },
                                marquee: { _ in }, layers: [7: .behind])
        let p = NSPoint(x: 100, y: 100)
        router.mouseDown(at: p, modifiers: [], rightButton: true)
        router.mouseUp(at: p, modifiers: [])
        XCTAssertEqual(opened.first ?? nil, 7)
        XCTAssertTrue(commands.isEmpty, "右键点退避球开菜单：不该发出任何WorldCommand（无grabBegin也无grabEnd）")
    }

    /// 在气球上右键按下、拖开超过阈值：转成框选，不弹菜单，且始终没有`.grabBegin`/`.grabEnd`
    /// （决策182：这条手势从没抓取过，没有可放的东西）。
    func testRightDragFromBalloonBecomesMarquee() {
        var commands: [WorldCommand] = []
        var opened: [BalloonID?] = []
        var marquees: [BoardRect?] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) },
                                menuOpened: { opened.append($0) },
                                marquee: { marquees.append($0) })
        let start = NSPoint(x: 100, y: 100)
        router.mouseDown(at: start, modifiers: [], rightButton: true)
        let far = NSPoint(x: 100 + InputRouter.menuDragThresholdPoints + 20, y: 140)
        router.mouseDragged(to: far, modifiers: [])
        XCTAssertFalse(commands.contains { if case .grabBegin = $0 { return true } else { return false } },
                       "决策182：右键这条路径从没发过grabBegin")
        XCTAssertFalse(commands.contains { if case .grabEnd = $0 { return true } else { return false } },
                       "没有grabBegin就不需要配对的grabEnd")
        XCTAssertFalse(marquees.isEmpty, "应该开始画框选矩形")
        router.mouseUp(at: far, modifiers: [])
        XCTAssertTrue(opened.isEmpty, "拖开之后不该再弹菜单")
    }

    /// 阈值以内的抖动仍然算点击。
    func testTinyJitterStillOpensMenu() {
        var opened: [BalloonID?] = []
        let router = makeRouter(sent: { _ in }, menuOpened: { opened.append($0) }, marquee: { _ in })
        let start = NSPoint(x: 100, y: 100)
        router.mouseDown(at: start, modifiers: [], rightButton: true)
        router.mouseDragged(to: NSPoint(x: 102, y: 101), modifiers: [])
        router.mouseUp(at: NSPoint(x: 102, y: 101), modifiers: [])
        XCTAssertEqual(opened.count, 1)
    }

    // MARK: - 点到外部解除选择（决策148）

    /// 只看有没有发出「清空选择」。
    private func cleared(_ commands: [WorldCommand]) -> Int {
        commands.filter { if case let .selectionChanged(ids) = $0 { return ids.isEmpty } else { return false } }.count
    }

    /// 桌面空白处的左键（由全局监视器转来）：有选中就清掉。
    func testBackgroundClickClearsSelection() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in },
                                marquee: { _ in }, selected: [7, 8])
        router.backgroundClick(at: NSPoint(x: 5000, y: 5000))
        XCTAssertEqual(cleared(commands), 1)
        XCTAssertEqual(commands.count, 1, "除了清空不该发别的")
    }

    /// 本来就没有选中：一条命令都不发，免得每次点桌面都往队列里灌。
    func testBackgroundClickWithoutSelectionSendsNothing() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in }, marquee: { _ in })
        router.backgroundClick(at: NSPoint(x: 5000, y: 5000))
        XCTAssertTrue(commands.isEmpty)
    }

    /// 点在气球上时不走这条路（那是`mouseDown`的事），拾取模式与手势进行中也不清。
    func testBackgroundClickIgnoredOnBalloonOrDuringGesture() {
        var commands: [WorldCommand] = []
        let onBalloon = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in },
                                   marquee: { _ in }, selected: [7])
        onBalloon.backgroundClick(at: NSPoint(x: 100, y: 100))
        XCTAssertTrue(commands.isEmpty, "点在气球上不该走桌面分支")

        commands.removeAll()
        let picking = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in },
                                 marquee: { _ in }, selected: [7])
        picking.captureEverything = true
        picking.backgroundClick(at: NSPoint(x: 5000, y: 5000))
        XCTAssertTrue(commands.isEmpty, "「连接」拾取模式下不该清选择")

        commands.removeAll()
        let busy = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in },
                              marquee: { _ in }, selected: [7])
        busy.mouseDown(at: NSPoint(x: 100, y: 100), modifiers: [], rightButton: true)
        commands.removeAll()
        busy.backgroundClick(at: NSPoint(x: 5000, y: 5000))
        XCTAssertTrue(commands.isEmpty, "手势进行中不该清选择")
    }

    /// 左键点到**未选中**的气球：先清空旧选择，再抓住它。
    func testLeftClickOnUnselectedBalloonClearsSelection() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in },
                                marquee: { _ in }, selected: [7])
        router.mouseDown(at: NSPoint(x: 2500, y: 500), modifiers: [], rightButton: false)
        XCTAssertEqual(cleared(commands), 1)
        guard case .selectionChanged = commands.first else {
            return XCTFail("清空要排在抓取之前，实际为\(commands)")
        }
        XCTAssertTrue(commands.contains { if case let .grabBegin(id, _) = $0 { return id == 8 } else { return false } })
    }

    /// 左键点到**已选中**的气球：选择保持（否则多选拖动会在按下瞬间掉选）。
    func testLeftClickOnSelectedBalloonKeepsSelection() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in },
                                marquee: { _ in }, selected: [7, 8])
        router.mouseDown(at: NSPoint(x: 100, y: 100), modifiers: [], rightButton: false)
        XCTAssertEqual(cleared(commands), 0)
    }

    /// 右键绝不清空：菜单要对当前选中集合生效（「你们永远在一起吧」「解除全部连接」）。
    func testRightClickNeverClearsSelection() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in },
                                marquee: { _ in }, selected: [7])
        router.mouseDown(at: NSPoint(x: 2500, y: 500), modifiers: [], rightButton: true)
        XCTAssertEqual(cleared(commands), 0)
    }
}

// MARK: - 框选矩形的收起（决策161）

/// 需求方2026-09-17：「多选的选框在右键松开后**有概率**不消失，需要重新尝试多选。」
/// 两条可证的路径，各一个用例；外加一条每帧兜底。
extension InputRouterTests {
    /// 造一个「菜单不会自己关」的路由器：`openContextMenu`把`done`存下来，由用例决定何时调用。
    private func makeDeferredMenuRouter(marquee: @escaping (BoardRect?) -> Void,
                                        hold: @escaping (@escaping () -> Void) -> Void) -> InputRouter {
        let router = makeRouter(sent: { _ in }, menuOpened: { _ in }, marquee: marquee)
        router.openContextMenu = { _, _, done in hold(done) }
        return router
    }

    /// 路径一：右键框选还没松手，中途来了一次左键按下。
    /// 原来`mouseDown`直接覆盖`gesture`，框选矩形再也没人收起。
    func testLeftClickDuringMarqueeStillHidesTheRect() {
        var marquees: [BoardRect?] = []
        let router = makeRouter(sent: { _ in }, menuOpened: { _ in }, marquee: { marquees.append($0) })
        router.mouseDown(at: NSPoint(x: 500, y: 500), modifiers: [], rightButton: true)
        router.mouseDragged(to: NSPoint(x: 2100, y: 1100), modifiers: [])
        XCTAssertNotNil(marquees.last ?? nil, "拖开之后应当有矩形")
        XCTAssertNotNil(router.activeMarquee)
        // 还按着右键，又按下左键
        router.mouseDown(at: NSPoint(x: 500, y: 500), modifiers: [], rightButton: false)
        XCTAssertNil(router.activeMarquee, "开新手势前必须把残留的框选收起")
        XCTAssertNil(marquees.last ?? nil)
    }

    /// 路径二：框选松手弹出菜单，菜单还没关就又开了一次框选，
    /// 旧菜单的关闭回调原来无条件`gesture = nil`，把**新**手势清掉，
    /// 新手势的`mouseUp`于是提前返回、矩形留在屏幕上。
    func testStaleMenuCloseDoesNotKillTheNextMarquee() {
        var marquees: [BoardRect?] = []
        var pendingDone: (() -> Void)?
        let router = makeDeferredMenuRouter(marquee: { marquees.append($0) },
                                            hold: { pendingDone = $0 })
        // 第一次框选：从7号球上右键拖到8号球，松手弹菜单（菜单先不关）
        router.mouseDown(at: NSPoint(x: 500, y: 500), modifiers: [], rightButton: true)
        router.mouseDragged(to: NSPoint(x: 2100, y: 1100), modifiers: [])
        router.mouseUp(at: NSPoint(x: 2100, y: 1100), modifiers: [])
        XCTAssertNotNil(pendingDone, "应当弹出了菜单")
        XCTAssertNil(router.activeMarquee, "第一次框选的矩形已经收起")
        // 菜单还开着，用户又按下右键并拖出第二个框
        router.mouseDown(at: NSPoint(x: 500, y: 500), modifiers: [], rightButton: true)
        router.mouseDragged(to: NSPoint(x: 2100, y: 1100), modifiers: [])
        XCTAssertNotNil(router.activeMarquee, "第二次框选的矩形应当在")
        // 这时第一个菜单才关闭：它不该动第二个手势
        pendingDone?()
        XCTAssertNotNil(router.activeMarquee, "过期的菜单回调不得清掉新手势")
        // 第二次正常松手，矩形收起
        router.mouseUp(at: NSPoint(x: 2100, y: 1100), modifiers: [])
        XCTAssertNil(router.activeMarquee)
    }

    /// 兜底：不管矩形是怎么留下的，只要手势已经不是框选，下一帧一定收起。
    func testReconcileHidesAnOrphanedRect() {
        var marquees: [BoardRect?] = []
        let router = makeRouter(sent: { _ in }, menuOpened: { _ in }, marquee: { marquees.append($0) })
        router.mouseDown(at: NSPoint(x: 500, y: 500), modifiers: [], rightButton: true)
        router.mouseDragged(to: NSPoint(x: 2100, y: 1100), modifiers: [])
        XCTAssertNotNil(router.activeMarquee)
        // 手势进行中，兜底不该动它
        router.reconcileMarquee()
        XCTAssertNotNil(router.activeMarquee, "框选手势还在进行时不能收起")
        // 模拟「收起回调丢了」：手势结束但矩形还挂着
        router.forceEndGestureKeepingMarqueeForTesting()
        XCTAssertNotNil(router.activeMarquee)
        router.reconcileMarquee()
        XCTAssertNil(router.activeMarquee, "下一帧必须纠正回来")
        XCTAssertNil(marquees.last ?? nil)
    }
}
