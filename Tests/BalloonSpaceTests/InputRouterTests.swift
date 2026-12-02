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
        router.openContextMenu = { id, _, _, done in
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
        // 需求方2026-09-18起这条路径会发一条`selectionChanged`（把选择换成被右键的那一只，
        // 让描边立刻出现）。**层级不受影响**才是这个用例要钉的事：`selectionChanged`只改选中，
        // 不像`grabBegin`那样把已退避的球提到`.front`。
        XCTAssertEqual(commands.count, 1, "除了立刻选中之外不该发别的，实际为\(commands)")
        guard case let .selectionChanged(ids) = commands[0] else {
            return XCTFail("唯一那条命令应当是selectionChanged，实际为\(commands)")
        }
        XCTAssertEqual(ids, [7])
        XCTAssertFalse(commands.contains { if case .grabBegin = $0 { return true } else { return false } },
                       "决策182：不该发grabBegin（它会把退避球提到.front）")
        XCTAssertFalse(commands.contains { if case .grabEnd = $0 { return true } else { return false } },
                       "没发过grabBegin，就不该发孤儿grabEnd")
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
        let commandsAfterPress = commands.count
        router.mouseDragged(to: NSPoint(x: 102, y: 101), modifiers: [])
        XCTAssertEqual(commands.count, commandsAfterPress, "待弹菜单的微动不发送世界命令")
        let far = NSPoint(x: 100 + InputRouter.menuDragThresholdPoints + 20, y: 140)
        router.mouseDragged(to: far, modifiers: [])
        XCTAssertFalse(commands.contains { if case .grabBegin = $0 { return true } else { return false } },
                       "决策182：右键这条路径从没发过grabBegin")
        XCTAssertFalse(commands.contains { if case .grabEnd = $0 { return true } else { return false } },
                       "没有grabBegin就不需要配对的grabEnd")
        XCTAssertFalse(commands.contains { if case .grabMove = $0 { return true } else { return false } })
        XCTAssertFalse(marquees.isEmpty, "应该开始画框选矩形")
        router.mouseUp(at: far, modifiers: [])
        XCTAssertTrue(opened.isEmpty, "拖开之后不该再弹菜单")
    }

    /// 阈值以内的抖动仍然算点击。
    func testTinyJitterStillOpensMenu() {
        var opened: [BalloonID?] = []
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { opened.append($0) }, marquee: { _ in })
        let start = NSPoint(x: 100, y: 100)
        router.mouseDown(at: start, modifiers: [], rightButton: true)
        let commandsAfterPress = commands.count
        router.mouseDragged(to: NSPoint(x: 102, y: 101), modifiers: [])
        router.mouseDragged(to: NSPoint(x: 100 + InputRouter.menuDragThresholdPoints, y: 100), modifiers: [])
        XCTAssertEqual(commands.count, commandsAfterPress, "阈值以内及恰好等于阈值的移动不发送抓取命令")
        router.mouseUp(at: NSPoint(x: 102, y: 101), modifiers: [])
        XCTAssertEqual(opened.count, 1)
        XCTAssertEqual(commands.count, commandsAfterPress, "右菜单松开不发送孤儿grabEnd")
    }

    func testNewRightPressEndsPreviousLeftWorldHoldBeforeOpeningMenu() {
        for modifiers in [NSEvent.ModifierFlags(), [.option], [.command]] {
            var commands: [WorldCommand] = []
            var opened: [BalloonID?] = []
            let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { opened.append($0) }, marquee: { _ in })
            let point = NSPoint(x: 100, y: 100)
            router.mouseDown(at: point, modifiers: modifiers, rightButton: false)
            XCTAssertTrue(router.isActive)
            router.mouseDown(at: point, modifiers: [], rightButton: true)
            let afterReplacement = commands.count
            router.mouseDragged(to: NSPoint(x: 102, y: 101), modifiers: [])
            router.mouseUp(at: point, modifiers: [])
            XCTAssertEqual(commands.count, afterReplacement)
            XCTAssertEqual(opened, [7])
            XCTAssertFalse(router.isActive)
            let tags = commands.compactMap { command -> String? in
                switch command {
                case .grabBegin: return "grabBegin"
                case .grabMove: return "grabMove"
                case .grabEnd: return "grabEnd"
                case .inflateHoldBegin: return "inflateHoldBegin"
                case .inflateHoldEnd: return "inflateHoldEnd"
                case .surfaceForceBegin: return "surfaceForceBegin"
                case .surfaceForceEnd: return "surfaceForceEnd"
                default: return nil
                }
            }
            if modifiers.contains(.command) {
                XCTAssertEqual(tags, ["grabBegin", "surfaceForceBegin", "surfaceForceEnd", "grabEnd"])
            } else if modifiers.contains(.option) {
                XCTAssertEqual(tags, ["grabBegin", "inflateHoldBegin", "inflateHoldEnd", "grabEnd"])
            } else {
                XCTAssertEqual(tags, ["grabBegin", "grabEnd"])
            }
        }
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

    /// 右键绝不**清空**：菜单要有作用对象。点在未选中的球上时换成仅它一只（见下一组用例），
    /// 但无论如何不会发出空集合。
    func testRightClickNeverClearsSelection() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in },
                                marquee: { _ in }, selected: [7])
        router.mouseDown(at: NSPoint(x: 2500, y: 500), modifiers: [], rightButton: true)
        XCTAssertEqual(cleared(commands), 0)
    }
}

// MARK: - 右键弹菜单时立刻加选中高亮（需求方2026-09-18对决策207 的定案）

/// 在此之前右键只记`pendingMenu`、选中集合原封不动（决策182起连`grabBegin`也不发），
/// 于是右键一只没选中的球时描边不出现，看不出菜单待会儿作用在谁身上。
/// 定案：按下那一刻就把选择摆好——未选中的换成仅该项，已在集合里的保持集合（macOS 惯例）。
extension InputRouterTests {
    func testMenuUsesPressedSelectionWhileSnapshotStillHasOldSelection() {
        let router = makeRouter(sent: { _ in }, menuOpened: { _ in }, marquee: { _ in }, selected: [7])
        var selection: [BalloonID] = []
        router.openContextMenu = { _, ids, _, done in selection = ids; done() }
        let point = NSPoint(x: 2500, y: 500)
        router.mouseDown(at: point, modifiers: [], rightButton: true)
        router.mouseUp(at: point, modifiers: [])
        XCTAssertEqual(selection, [8], "Pending selection commands must not leave the menu using the old snapshot selection")
    }

    func testMenuPreservesPressedMultiselectionWhileSnapshotChangesBeforeRelease() {
        let router = makeRouter(sent: { _ in }, menuOpened: { _ in }, marquee: { _ in }, selected: [7, 8])
        let original = router.snapshot()
        var selection: [BalloonID] = []
        router.openContextMenu = { _, ids, _, done in selection = ids; done() }
        let point = NSPoint(x: 100, y: 100)
        router.mouseDown(at: point, modifiers: [], rightButton: true)
        router.snapshot = { original.map { snap in
            var value = snap
            value.balloons = value.balloons.map { b in var next = b; next.isSelected = false; return next }
            return value
        } }
        router.mouseUp(at: point, modifiers: [])
        XCTAssertEqual(selection, [7, 8])
    }

    func testMarqueeMenuUsesNewSelectionBeforeWorldSnapshotUpdates() {
        let router = makeRouter(sent: { _ in }, menuOpened: { _ in }, marquee: { _ in })
        var selection: [BalloonID] = []
        router.openContextMenu = { _, ids, _, done in selection = ids; done() }
        router.mouseDown(at: NSPoint(x: -100, y: -100), modifiers: [], rightButton: true)
        router.mouseDragged(to: NSPoint(x: 3100, y: 1100), modifiers: [])
        router.mouseUp(at: NSPoint(x: 3100, y: 1100), modifiers: [])
        XCTAssertEqual(selection, [7, 8])
    }

    /// 只挑出`selectionChanged`，按顺序。
    private func selections(_ commands: [WorldCommand]) -> [[BalloonID]] {
        commands.compactMap { if case let .selectionChanged(ids) = $0 { return ids } else { return nil } }
    }

    /// 右键点**未选中**的球：按下那一刻就发`selectionChanged([该球])`，不等松开、不等菜单打开。
    func testRightPressOnUnselectedBalloonSelectsItImmediately() {
        var commands: [WorldCommand] = []
        var opened: [BalloonID?] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) },
                                menuOpened: { opened.append($0) }, marquee: { _ in }, selected: [7])
        router.mouseDown(at: NSPoint(x: 2500, y: 500), modifiers: [], rightButton: true)
        XCTAssertEqual(selections(commands), [[8]], "选择换成仅被右键的那一只（macOS 惯例）")
        XCTAssertTrue(opened.isEmpty, "选中要在按下那一刻就发出，不能等到菜单打开（决策126：按下不弹）")
        router.mouseUp(at: NSPoint(x: 2500, y: 500), modifiers: [])
        XCTAssertEqual(opened.first ?? nil, 8, "松开才弹菜单，作用于刚摆好的选中集合")
        XCTAssertEqual(selections(commands), [[8]], "松开不再重复发一次")
    }

    /// 右键点**已在选中集合里**的球：集合原样不动，一条命令都不发
    /// （多选之后右键要能对整个选区动作：「你们永远在一起吧」「解除全部连接」）。
    func testRightPressOnSelectedBalloonKeepsTheWholeSelection() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in },
                                marquee: { _ in }, selected: [7, 8])
        router.mouseDown(at: NSPoint(x: 100, y: 100), modifiers: [], rightButton: true)
        XCTAssertTrue(selections(commands).isEmpty, "集合不变就别往队列里灌等值命令，实际为\(commands)")
        router.mouseUp(at: NSPoint(x: 100, y: 100), modifiers: [])
        XCTAssertTrue(selections(commands).isEmpty)
    }

    /// 本来什么都没选：同样立刻选中被右键的那一只。
    func testRightPressWithNothingSelectedStillSelects() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in },
                                marquee: { _ in })
        router.mouseDown(at: NSPoint(x: 100, y: 100), modifiers: [], rightButton: true)
        XCTAssertEqual(selections(commands), [[7]])
    }

    /// 拖框出现的第一条事件就更新选择（决策135），不等第二次移动或松手。
    func testRightDragSelectsOnTheFirstMarqueeFrame() {
        var commands: [WorldCommand] = []
        var opened: [BalloonID?] = []
        var marquees: [BoardRect?] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) },
                                menuOpened: { opened.append($0) }, marquee: { marquees.append($0) })
        let start = NSPoint(x: 100, y: 100)
        let end = NSPoint(x: 3100, y: 1100)
        router.mouseDown(at: start, modifiers: [], rightButton: true)
        XCTAssertEqual(selections(commands), [[7]], "按下先把它选上")
        router.mouseDragged(to: end, modifiers: [], rightButton: true)
        XCTAssertFalse(marquees.isEmpty, "拖过阈值转框选")
        XCTAssertEqual(selections(commands), [[7], [7, 8]], "框出现时已选中两只，无需再动鼠标")
        XCTAssertTrue(opened.isEmpty, "右键仍按着，不弹菜单")
        XCTAssertFalse(commands.contains { if case .grabBegin = $0 { return true } else { return false } })
        XCTAssertFalse(commands.contains { if case .grabEnd = $0 { return true } else { return false } })
        router.mouseUp(at: end, modifiers: [], rightButton: true)
        XCTAssertEqual(selections(commands).last, [7, 8])
        XCTAssertEqual(opened.first ?? nil, 7, "松手菜单作用于刚框中的集合")
        XCTAssertNil(marquees.last ?? nil, "矩形要收起")
    }

    func testBlankMarqueeClearsAcceptedSelectionWhileStillDragging() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands += $0 }, menuOpened: { _ in }, marquee: { _ in })
        // The accepted selection is newer than the rendered frame.
        router.selectedIDsForInput = { [7] }
        let start = NSPoint(x: 1_200, y: 200)
        router.mouseDown(at: start, modifiers: [], rightButton: true)
        XCTAssertTrue(selections(commands).isEmpty)

        router.mouseDragged(to: NSPoint(x: 1_600, y: 300), modifiers: [], rightButton: true)
        XCTAssertNotNil(router.activeMarquee)
        XCTAssertEqual(selections(commands), [[]])

        router.mouseDragged(to: NSPoint(x: 1_800, y: 350), modifiers: [], rightButton: true)
        XCTAssertEqual(selections(commands), [[]], "The same empty box must not submit again")

        router.mouseDragged(to: NSPoint(x: 3_100, y: 1_100), modifiers: [], rightButton: true)
        XCTAssertEqual(selections(commands), [[], [8]])
    }

    func testFinalRightReleaseCanTurnPendingBalloonMenuIntoGroupSelection() {
        var commands: [WorldCommand] = []
        var menuSelection: [BalloonID] = []
        let router = makeRouter(sent: { commands += $0 }, menuOpened: { _ in }, marquee: { _ in })
        router.openContextMenu = { _, ids, _, done in
            menuSelection = ids
            done()
        }
        let start = NSPoint(x: 100, y: 100)
        router.mouseDown(at: start, modifiers: [], rightButton: true)
        router.mouseDragged(to: NSPoint(x: 102, y: 101), modifiers: [], rightButton: true)
        router.mouseUp(at: NSPoint(x: 3100, y: 1100), modifiers: [], rightButton: true)

        XCTAssertEqual(selections(commands), [[7], [7, 8]])
        XCTAssertEqual(menuSelection, [7, 8])
        XCTAssertNil(router.activeMarquee)
    }

    func testHeldPuffKeepsTheNewestModifiersInBothDeliveryOrders() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands += $0 }, menuOpened: { _ in }, marquee: { _ in })
        let start = NSPoint(x: 100, y: 100)
        let drag = NSPoint(x: 150, y: 150)
        router.mouseDown(at: start, modifiers: [.option], rightButton: false, timestamp: 10)
        router.mouseDragged(to: drag, modifiers: [.shift, .option], rightButton: false, timestamp: 12)
        let afterDrag = commands.count
        router.flagsChanged([.option], timestamp: 11)    // Late global event cannot undo newer drag flags.
        XCTAssertEqual(commands.count, afterDrag)
        router.flagsChanged([.option], timestamp: 13)    // Real Shift release can change direction immediately.
        XCTAssertEqual(commands.last, .inflateHoldSet(deflate: false))
        router.mouseDragged(to: drag, modifiers: [.shift, .option], rightButton: false, timestamp: 12.5)
        router.mouseUp(at: drag, modifiers: [], rightButton: false)

        let puff = commands.compactMap { command -> String? in
            switch command {
            case let .inflateHoldBegin(_, deflate, _): return deflate ? "drag-deflate" : "drag-inflate"
            case let .inflateHoldSet(deflate): return deflate ? "shift-deflate" : "shift-inflate"
            case .inflateHoldEnd: return "end"
            default: return nil
            }
        }
        XCTAssertEqual(puff, ["drag-inflate", "drag-deflate", "shift-inflate", "drag-inflate", "end"])
        XCTAssertEqual(Array(commands.suffix(2)), [.inflateHoldEnd, .grabEnd])
    }

    /// 左键路径一个字没改：点未选中的球仍然是「先清空、再抓住」（决策148）。
    func testLeftClickPathIsUnchanged() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in },
                                marquee: { _ in }, selected: [7])
        router.mouseDown(at: NSPoint(x: 2500, y: 500), modifiers: [], rightButton: false)
        XCTAssertEqual(selections(commands), [[]], "左键是清空，不是「换成这一只」")
        XCTAssertTrue(commands.contains { if case let .grabBegin(id, _) = $0 { return id == 8 } else { return false } })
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
        router.openContextMenu = { _, _, _, done in hold(done) }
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

    func testProtectedRightPressPreservesHeldLeftGesture() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands += $0 }, menuOpened: { _ in }, marquee: { _ in })
        let p = NSPoint(x: 100, y: 100)
        router.mouseDown(at: p, modifiers: [], rightButton: false)
        let hold = router.currentPressureHold
        XCTAssertNotNil(hold)
        let count = commands.count
        router.allowsNewPress = { _ in false }
        router.mouseDown(at: p, modifiers: [], rightButton: true)
        XCTAssertEqual(router.currentPressureHold, hold)
        XCTAssertEqual(commands.count, count)
        router.mouseUp(at: p, modifiers: [], rightButton: true)
        XCTAssertEqual(router.currentPressureHold, hold)
        router.mouseDragged(to: NSPoint(x: 110, y: 110), modifiers: [], rightButton: false)
        guard case .grabMove = commands.last else { return XCTFail("original left drag must continue") }
        router.mouseUp(at: p, modifiers: [], rightButton: false)
        XCTAssertNil(router.currentPressureHold)
        XCTAssertFalse(router.isActive)
        XCTAssertEqual(commands.filter { if case .grabEnd = $0 { return true }; return false }.count, 1)
    }

    func testProtectedRepeatedLeftPressDoesNotRestartHold() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands += $0 }, menuOpened: { _ in }, marquee: { _ in })
        let p = NSPoint(x: 100, y: 100)
        router.mouseDown(at: p, modifiers: [], rightButton: false)
        let hold = router.currentPressureHold
        let count = commands.count
        router.allowsNewPress = { _ in false }
        router.mouseDown(at: p, modifiers: [], rightButton: false)
        XCTAssertEqual(router.currentPressureHold, hold)
        XCTAssertEqual(commands.count, count)
        router.mouseUp(at: p, modifiers: [], rightButton: false)
        XCTAssertFalse(router.isActive)
        XCTAssertEqual(commands.filter { if case .grabBegin = $0 { return true }; return false }.count, 1)
        XCTAssertEqual(commands.filter { if case .grabEnd = $0 { return true }; return false }.count, 1)
    }

    func testProtectedPressDoesNotReachConnectionPickup() {
        let router = makeRouter(sent: { _ in XCTFail("pickup must consume allowed press") },
                                menuOpened: { _ in }, marquee: { _ in })
        var interceptions = 0
        router.captureEverything = true
        router.interceptClick = { _ in interceptions += 1; return true }
        router.allowsNewPress = { _ in false }
        router.mouseDown(at: NSPoint(x: 100, y: 100), modifiers: [], rightButton: false)
        XCTAssertEqual(interceptions, 0)
        XCTAssertNil(router.pressureGestureIdentity)
        router.allowsNewPress = { _ in true }
        router.mouseDown(at: NSPoint(x: 100, y: 100), modifiers: [], rightButton: false)
        XCTAssertEqual(interceptions, 1)
        XCTAssertNil(router.pressureGestureIdentity)
    }

    func testProtectedPressPreservesOpenContextMenu() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands += $0 }, menuOpened: { _ in }, marquee: { _ in })
        var close: (() -> Void)?
        router.openContextMenu = { _, _, _, done in close = done }
        let p = NSPoint(x: 100, y: 100)
        router.mouseDown(at: p, modifiers: [], rightButton: true)
        router.mouseUp(at: p, modifiers: [], rightButton: true)
        XCTAssertNotNil(close)
        let identity = router.pressureGestureIdentity
        let count = commands.count
        router.allowsNewPress = { _ in false }
        router.mouseDown(at: p, modifiers: [], rightButton: false)
        XCTAssertEqual(router.pressureGestureIdentity, identity)
        XCTAssertEqual(commands.count, count)
        close?()
        XCTAssertFalse(router.isActive)
        XCTAssertNil(router.pressureGestureIdentity)
        XCTAssertEqual(commands.count, count)
    }

    func testProtectedPressPreservesSurfaceForceContinuation() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands += $0 }, menuOpened: { _ in }, marquee: { _ in })
        let p = NSPoint(x: 100, y: 100)
        router.mouseDown(at: p, modifiers: [.command], rightButton: false)
        let hold = router.currentPressureHold
        XCTAssertNotNil(hold)
        XCTAssertTrue(commands.contains { if case .surfaceForceBegin = $0 { return true }; return false })
        let count = commands.count
        router.allowsNewPress = { _ in false }
        router.mouseDown(at: p, modifiers: [], rightButton: true)
        XCTAssertEqual(router.currentPressureHold, hold)
        XCTAssertEqual(commands.count, count)
        router.mouseDragged(to: NSPoint(x: 110, y: 110), modifiers: [.command], rightButton: false)
        XCTAssertTrue(commands.contains { if case .surfaceForceMove = $0 { return true }; return false })
        router.mouseUp(at: p, modifiers: [], rightButton: false)
        XCTAssertFalse(router.isActive)
        XCTAssertEqual(commands.filter { if case .surfaceForceEnd = $0 { return true }; return false }.count, 1)
        XCTAssertEqual(commands.filter { if case .grabEnd = $0 { return true }; return false }.count, 1)
        guard commands.count >= 2, case .surfaceForceEnd = commands[commands.count - 2],
              case .grabEnd = commands.last else { return XCTFail("surface force and grab must end in order") }
    }

    func testProtectedIdlePressHasNoEffects() {
        let router = makeRouter(sent: { _ in XCTFail("protected press emitted a command") },
                                menuOpened: { _ in XCTFail("protected press opened menu") }, marquee: { _ in })
        router.allowsNewPress = { _ in false }
        router.interceptClick = { _ in XCTFail("protected press reached interception"); return true }
        router.mouseDown(at: NSPoint(x: 100, y: 100), modifiers: [], rightButton: false)
        router.mouseDown(at: NSPoint(x: 100, y: 100), modifiers: [], rightButton: true)
        XCTAssertFalse(router.isActive)
        XCTAssertNil(router.pressureGestureIdentity)
    }

}

// MARK: - P1 输入修复（2026-11-29 前台测试）

extension InputRouterTests {
    /// I2：暂停或系统挂起时左键点到选区外的球，仍按点空白处理、解除选择（决策148），抓持照旧不允许。
    /// 世界侧在暂停期间不步进，命令要等恢复才生效，那一段由 `R141OwnedAppRuntime` 负责，不在路由器里。
    func testPausedLeftClickOutsideSelectionClearsSelectionWithoutHold() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in },
                                marquee: { _ in }, selected: [7])
        router.allowsNewPointerHold = { false }
        router.mouseDown(at: NSPoint(x: 2500, y: 500), modifiers: [], rightButton: false)
        router.mouseUp(at: NSPoint(x: 2500, y: 500), modifiers: [], rightButton: false)
        XCTAssertEqual(commands, [.selectionChanged(ids: [])])
        XCTAssertFalse(router.isActive)
    }

    /// I3：框选被左键按下打断后，下一次框住同一只球时拖动中仍发实时选中。
    func testInterruptedMarqueeDoesNotHideTheNextLiveSelection() {
        var commands: [WorldCommand] = []
        let router = makeRouter(sent: { commands.append(contentsOf: $0) }, menuOpened: { _ in }, marquee: { _ in })
        let start = NSPoint(x: -200, y: -200), around7 = NSPoint(x: 1200, y: 1200)
        router.mouseDown(at: start, modifiers: [], rightButton: true)
        router.mouseDragged(to: around7, modifiers: [], rightButton: true)
        XCTAssertTrue(commands.contains(.selectionChanged(ids: [7])))
        router.mouseDown(at: NSPoint(x: 2500, y: 500), modifiers: [], rightButton: false)   // 打断框选
        router.mouseUp(at: NSPoint(x: 2500, y: 500), modifiers: [], rightButton: false)
        router.mouseUp(at: around7, modifiers: [], rightButton: true)                       // 旧右键松开被忽略
        commands.removeAll()
        router.mouseDown(at: start, modifiers: [], rightButton: true)
        router.mouseDragged(to: around7, modifiers: [], rightButton: true)
        XCTAssertEqual(commands, [.selectionChanged(ids: [7])], "第二次框选在拖动中就要发实时选中")
    }

    /// I1 与菜单期间的穿透：菜单开着时只按命中收事件，菜单外点到别的 App 不被本 App 的整屏表面接住；
    /// 菜单关闭的收尾调用 `onMenuClosed`，由可见 UI 立即重算穿透。
    func testOpenMenuCapturesOnlyByHitAndCloseNotifies() {
        let router = makeRouter(sent: { _ in }, menuOpened: { _ in }, marquee: { _ in })
        var close: (() -> Void)?
        var closed = 0
        router.openContextMenu = { _, _, _, done in close = done }
        router.onMenuClosed = { closed += 1 }
        let ball = NSPoint(x: 500, y: 500), elsewhere = NSPoint(x: 1500, y: 500)
        router.mouseDown(at: ball, modifiers: [], rightButton: true)
        XCTAssertTrue(router.capturesRegardlessOfHit, "右键按住期间要收到它的松开")
        router.mouseUp(at: ball, modifiers: [], rightButton: true)
        XCTAssertNotNil(close, "原地松开应弹菜单")
        XCTAssertTrue(router.isActive)
        XCTAssertFalse(router.capturesRegardlessOfHit, "菜单开着时不再无条件收事件")
        XCTAssertFalse(router.shouldCapture(at: elsewhere), "菜单外的空白处应穿透给别的 App")
        XCTAssertTrue(router.shouldCapture(at: ball), "气球上照常收事件")
        close?()
        XCTAssertEqual(closed, 1)
        XCTAssertFalse(router.isActive)
    }
}
