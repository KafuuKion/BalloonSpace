import XCTest
import AppKit
import BalloonCore
import BalloonWorld2
@testable import BalloonSpace

/// 右键菜单逐项核对需求4.1.3（名称、顺序、启用状态与二级菜单）。
final class ContextMenuTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Localization.current = .zh
    }

    fileprivate func snapshot(autoInflating: Bool = false, tied: Bool = true, paused: Bool = false,
                              selected: Int = 1, connected: Bool = false,
                              layer: BalloonLayer = .normal,
                              retreatDisabled: Bool = false,
                              neckSoftnessOverride: Double? = nil,
                              neckSoftnessDefault: Double = 50,
                              sizeMultiplier: Double = 1) -> WorldSnapshot {
        var balloons: [BalloonSnapshot] = []
        for k in 0..<max(selected, 1) {
            let p = SIMD2<Float>(Float(k) * 0.3, 0)
            balloons.append(BalloonSnapshot(
                id: k + 1, shape: .round, color: .ice, layer: layer,
                vertices: [p, p + SIMD2(0.1, 0), p + SIMD2(0, 0.1)], loopSizes: [3],
                lambdaPerVertex: [1, 1, 1], regionShape: [0],
                nozzle: NozzleSnapshot(base: p, axis: SIMD2(0, -1), isTied: tied, lipWidth: 0.01),
                contactNormals: [], isSelected: selected > 1, isGrabbed: false, isPinned: false,
                isAutoInflating: autoInflating, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
                dominantSpecies: .air, centroid: p, retreatDisabled: retreatDisabled,
                neckSoftnessOverride: neckSoftnessOverride,
                neckSoftnessDefault: neckSoftnessDefault,
                sizeMultiplier: sizeMultiplier))
        }
        var connections: [ConnectionSnapshot] = []
        if connected {
            connections.append(ConnectionSnapshot(kind: .rubberBandBalloon, balloonA: 1, balloonB: 2,
                                                  windowID: nil, endpointA: .zero, endpointB: .zero,
                                                  isActive: true))
        }
        return WorldSnapshot(tick: 0, simTime: 0, balloons: balloons, connections: connections,
                             sharedNozzleNodes: [], isPaused: paused, effectiveTimeScale: 1, stepDuration: 0)
    }

    /// 盖住全部测试气球的普通层窗口。**既有用例默认带上它**：没有窗口时「仅移动一次」
    /// 现在是置灰的（需求方2026-09-18定案），而那些用例问的是「点了发什么命令」，
    /// 要的是可点的那一档。测置灰的用例自己传空窗口表。
    fileprivate static let coveringWindow = WindowObstacle(id: 1, frame: BoardRect(x: -1, y: -1, width: 3, height: 3))

    fileprivate func controller(_ snap: WorldSnapshot,
                                windows: [WindowObstacle] = [ContextMenuTests.coveringWindow]) -> ContextMenuController {
        let c = ContextMenuController()
        c.snapshot = { snap }
        c.windows = { windows }
        c.shapes = { [.round, .heart] }
        c.colors = { ColorPreset.defaults.map { $0.balloonColor } }
        c.maxBalloonCount = { 20 }
        return c
    }

    func testSettingsEntryWorksWithoutBalloonAndDoesNotEmitWorldCommands() throws {
        let c = ContextMenuController()
        var opens = 0
        var sent: [WorldCommand] = []
        c.openSettings = { opens += 1 }
        c.send = { sent += $0 }
        let menu = c.build(for: nil)
        menu.update()
        let item = try XCTUnwrap(menu.items.first { $0.title == L("设置…") })
        XCTAssertTrue(item.isEnabled)
        let target = try XCTUnwrap(item.target as? NSObject)
        let action = try XCTUnwrap(item.action)
        target.perform(action, with: item)
        XCTAssertEqual(opens, 1)
        XCTAssertTrue(sent.isEmpty)
    }

    func testSettingsEntryStaysDisabledWhenNoSettingsPresenterIsWired() throws {
        let menu = ContextMenuController().build(for: nil)
        menu.update()
        XCTAssertFalse(try XCTUnwrap(menu.items.first { $0.title == L("设置…") }).isEnabled)
    }

    /// 需求4.1.3的全部条目，顺序一致。
    func testMenuItemsMatchRequirement() {
        let menu = controller(snapshot()).build(for: 1)
        let titles = menu.items.map { $0.isSeparatorItem ? "—" : $0.title }
        XCTAssertEqual(titles, [
            "贴住", "连接到最上层窗口", "你们永远在一起吧", "解除全部连接", "—",
            // 逐球「禁用退避」与手动摆放层级自成一组（IF-6 决策165；IF-9 需求方2026-09-18）
            "禁用退避", "移动到所有窗口后面", "移动到所有窗口前面", "—",
            "充气", "极限充气", "标准充气", "放气", "完全放气", "—",
            "解开气嘴", "更换气体", "更换充气气体", "启用自动充气", "更换颜色", "图案", "颈部柔软度", "尺寸倍率", "—",
            "新增气球", "移除气球", "—", "暂停", "设置…"
        ])
    }

    /// 没有点在气球上时，只有与整体有关的项可用。
    func testItemsDisabledWithoutBalloon() {
        let menu = controller(snapshot()).build(for: nil)
        func item(_ title: String) -> NSMenuItem? { menu.items.first { $0.title == title } }
        XCTAssertEqual(item("贴住")?.isEnabled, false)
        XCTAssertEqual(item("充气")?.isEnabled, false)
        XCTAssertEqual(item("移除气球")?.isEnabled, false)
        XCTAssertEqual(item("暂停")?.isEnabled, true, "暂停与选中无关")
        XCTAssertEqual(item("更换充气气体")?.isEnabled, true, "改的是下次充气的气体，与选中无关")
        XCTAssertEqual(item("颈部柔软度")?.isEnabled, false)
    }

    /// 自动充气开启时改名，并禁用「完全放气」（需求原文）。
    func testAutoInflateRenamesAndDisablesFullDeflate() {
        let menu = controller(snapshot(autoInflating: true)).build(for: 1)
        XCTAssertTrue(menu.items.contains { $0.title == "禁用自动充气" })
        XCTAssertEqual(menu.items.first { $0.title == "完全放气" }?.isEnabled, false)
    }

    /// 气嘴打结与解开互换名称。
    func testNozzleItemFlips() {
        XCTAssertTrue(controller(snapshot(tied: true)).build(for: 1).items.contains { $0.title == "解开气嘴" })
        XCTAssertTrue(controller(snapshot(tied: false)).build(for: 1).items.contains { $0.title == "气嘴打结" })
    }

    /// 暂停状态下改名为「解除暂停」。
    func testPauseItemFlips() {
        XCTAssertTrue(controller(snapshot(paused: true)).build(for: 1).items.contains { $0.title == "解除暂停" })
    }

    /// 「你们永远在一起吧」只在多选时可用；「解除全部连接」只在有连接时可用。
    func testMultiSelectAndConnectionGating() {
        let single = controller(snapshot(selected: 1)).build(for: 1)
        XCTAssertEqual(single.items.first { $0.title == "你们永远在一起吧" }?.isEnabled, false)
        XCTAssertEqual(single.items.first { $0.title == "解除全部连接" }?.isEnabled, false)
        let multi = controller(snapshot(selected: 3, connected: true)).build(for: 1)
        XCTAssertEqual(multi.items.first { $0.title == "你们永远在一起吧" }?.isEnabled, true)
        XCTAssertEqual(multi.items.first { $0.title == "解除全部连接" }?.isEnabled, true)
    }

    /// 需求方2026-09-16「解除全部连接」：多选时要把选区内**所有**气球的连接一并解除；
    /// 未多选时只解除右键点中的那一只（决策146）。
    func testDisconnectAllCoversWholeSelection() throws {
        /// 点一下「解除全部连接」，把它发出的命令收回来。
        func fire(_ c: ContextMenuController, target: BalloonID) throws -> [WorldCommand] {
            var sent: [WorldCommand] = []
            c.send = { sent.append(contentsOf: $0) }
            let item = try XCTUnwrap(c.build(for: target).items.first { $0.title == "解除全部连接" })
            XCTAssertTrue(item.isEnabled)
            _ = item.target?.perform(item.action, with: item)
            return sent
        }

        // 多选：覆盖选区内所有气球
        let multi = try fire(controller(snapshot(selected: 3, connected: true)), target: 1)
        XCTAssertEqual(multi.count, 1)
        if case let .disconnect(ids, kinds) = try XCTUnwrap(multi.first) {
            XCTAssertEqual(ids, [1, 2, 3], "多选范围内所有气球")
            XCTAssertEqual(kinds, .all, "橡皮筋与「永远在一起」两类都覆盖")
        } else {
            XCTFail("应当发出disconnect命令，实际为\(multi)")
        }

        // 未多选：只解除右键点中的那一只
        let single = try fire(controller(snapshot(selected: 1, connected: true)), target: 1)
        if case let .disconnect(ids, _) = try XCTUnwrap(single.first) {
            XCTAssertEqual(ids, [1])
        } else {
            XCTFail("应当发出disconnect命令，实际为\(single)")
        }
    }

    /// September 19 replaced the old star connection/picking menu with explicit 1/2/3+ rules.
    func testTwoSelectedBalloonsSendExactlyOneConnection() throws {
        var sent: [WorldCommand] = []
        let multi = controller(snapshot(selected: 2))
        multi.send = { sent.append(contentsOf: $0) }
        let item = try XCTUnwrap(multi.build(for: 1).items.first { $0.title == "连接已选2只气球" })
        XCTAssertTrue(item.isEnabled)
        _ = item.target?.perform(item.action, with: item)
        XCTAssertEqual(sent.count, 1)
        guard case let .connect(a, b) = try XCTUnwrap(sent.first) else { return XCTFail("Expected one balloon connection") }
        XCTAssertEqual([a, b], [1, 2])
    }

    func testThreeSelectedDisableOrdinaryConnectionButKeepForeverBinding() throws {
        var sent: [WorldCommand] = []
        let c = controller(snapshot(selected: 3))
        c.send = { sent.append(contentsOf: $0) }
        let menu = c.build(for: 1)
        XCTAssertFalse(menu.autoenablesItems)
        menu.update()
        XCTAssertEqual(menu.items.first { $0.title == "气球之间仅支持两两连接" }?.isEnabled, false)
        let forever = try XCTUnwrap(menu.items.first { $0.title == "你们永远在一起吧" })
        XCTAssertTrue(forever.isEnabled)
        _ = forever.target?.perform(forever.action, with: forever)
        guard case let .bindForever(ids) = try XCTUnwrap(sent.first) else { return XCTFail("Expected independent forever binding") }
        XCTAssertEqual(ids, [1, 2, 3])
        XCTAssertEqual(sent.count, 1)
    }

    func testSingleBalloonConnectsDirectlyToFrontmostTrackedWindowEdge() throws {
        var sent: [WorldCommand] = []
        let front = WindowObstacle(id: 90, frame: BoardRect(x: 2, y: -2, width: 1, height: 4))
        let back = WindowObstacle(id: 1, frame: BoardRect(x: -1, y: -1, width: 2, height: 2))
        let c = controller(snapshot(), windows: [front, back])
        c.send = { sent.append(contentsOf: $0) }
        let item = try XCTUnwrap(c.build(for: 1).items.first { $0.title == "连接到最上层窗口" })
        XCTAssertTrue(item.isEnabled)
        _ = item.target?.perform(item.action, with: item)
        guard case let .connectToWindowEdge(id, windowID, anchor) = try XCTUnwrap(sent.first) else { return XCTFail("Expected direct edge connection") }
        XCTAssertEqual(id, 1)
        XCTAssertEqual(windowID, 90, "Use front-to-back tracking order, not smallest ID or nearest window")
        XCTAssertEqual(anchor.edge, .left)
        XCTAssertEqual(anchor.t, 0.5, accuracy: 1e-12)
        XCTAssertEqual(sent.count, 1)
    }

    func testDockAndInvalidGeometryAreNotWindowConnectionTargets() throws {
        var sent: [WorldCommand] = []
        let dock = WindowObstacle(id: 3, frame: Self.coveringWindow.frame, blocksAllBalloonLayers: true)
        let invalid = WindowObstacle(id: 4, frame: BoardRect(x: 0, y: 0, width: 0, height: 2))
        let c = controller(snapshot(), windows: [dock, invalid, Self.coveringWindow])
        c.send = { sent.append(contentsOf: $0) }
        let item = try XCTUnwrap(c.build(for: 1).items.first { $0.title == "连接到最上层窗口" })
        _ = item.target?.perform(item.action, with: item)
        guard case let .connectToWindowEdge(_, windowID, _) = try XCTUnwrap(sent.first) else { return XCTFail("Expected tracked application window") }
        XCTAssertEqual(windowID, Self.coveringWindow.id)
        let none = controller(snapshot(), windows: [dock, invalid]).build(for: 1)
        let disabled = try XCTUnwrap(none.items.first { $0.title == "连接到最上层窗口" })
        XCTAssertFalse(disabled.isEnabled)
        XCTAssertEqual(disabled.toolTip, "没有可连接的窗口")
    }

    func testExplicitGestureSelectionOverridesStaleWorldSelectionAndIsFrozenForActions() throws {
        var sent: [WorldCommand] = []
        let c = controller(snapshot(selected: 3))
        c.send = { sent.append(contentsOf: $0) }
        let menu = c.build(for: 2, selection: [2, 3, 2, 999])
        let connect = try XCTUnwrap(menu.items.first { $0.title == "连接已选2只气球" })
        // Building another menu must not change an already created action's selection.
        _ = c.build(for: 1, selection: [1])
        _ = connect.target?.perform(connect.action, with: connect)
        guard case let .connect(a, b) = try XCTUnwrap(sent.first) else { return XCTFail("Expected gesture selection") }
        XCTAssertEqual([a, b], [2, 3])
        let direct = c.build(for: 1, selection: [1])
        XCTAssertTrue(direct.items.contains { $0.title == "连接到最上层窗口" })
    }

    func testSingleWithoutConnectableWindowIsDisabledAndExplained() throws {
        let menu = controller(snapshot(), windows: []).build(for: 1)
        XCTAssertFalse(menu.autoenablesItems)
        menu.update()
        let item = try XCTUnwrap(menu.items.first { $0.title == "连接到最上层窗口" })
        XCTAssertFalse(item.isEnabled)
        XCTAssertEqual(item.toolTip, "没有可连接的窗口")
    }

    func testMenuDoesNotOfferTrackedWindowBeforeWorldHasCommittedIt() throws {
        var current = snapshot()
        current.connectionWindowIDs = []
        let c = controller(current)
        c.snapshot = { current }
        let before = try XCTUnwrap(c.build(for: 1).items.first { $0.title == "连接到最上层窗口" })
        XCTAssertFalse(before.isEnabled)
        current.connectionWindowIDs = [Self.coveringWindow.id]
        let after = try XCTUnwrap(c.build(for: 1).items.first { $0.title == "连接到最上层窗口" })
        XCTAssertTrue(after.isEnabled)
    }

    func testWindowClosedWhileMenuIsOpenDoesNotSendStaleConnection() throws {
        var current = snapshot()
        current.connectionWindowIDs = [Self.coveringWindow.id]
        var tracked = [Self.coveringWindow]
        let c = controller(current)
        c.snapshot = { current }
        c.windows = { tracked }
        var commands: [WorldCommand] = []
        c.send = { commands.append(contentsOf: $0) }
        let item = try XCTUnwrap(c.build(for: 1).items.first { $0.title == "连接到最上层窗口" })
        current.connectionWindowIDs = []
        tracked = []
        _ = item.target?.perform(item.action, with: item)
        XCTAssertTrue(commands.isEmpty)
    }

    func testMenuConnectionPassesThroughAppBackendAndArchivesItsRatio() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
        var settings = PhysicsSettings()
        settings.gravity = 0
        let candidate = World2BackendCandidate(assets: [asset], settings: settings,
                                               connectionTuning: World2BackendCandidate.defaultConnectionTuning)
        let window = WindowObstacle(id: 73, frame: BoardRect(x: 2, y: -1, width: 0.5, height: 2))
        let obstacles = ObstacleSnapshot(windows: [window])
        guard case let .frame(_, notYetCommitted) = candidate.step(realElapsed: 0, maxSubsteps: 4,
            commands: [.addBalloon(shape: .round, color: .ice, count: 1)], obstacles: obstacles, discontinuity: false),
              let createdID = notYetCommitted.balloons.first?.id else { return XCTFail("Backend did not publish the initial balloon") }
        XCTAssertEqual(notYetCommitted.connectionWindowIDs, [])
        let disabled = controller(notYetCommitted, windows: [window]).build(for: createdID, selection: [createdID])
        XCTAssertEqual(disabled.items.first { $0.title == "连接到最上层窗口" }?.isEnabled, false)
        guard case let .frame(_, initial) = candidate.step(realElapsed: 1.0 / 240.0, maxSubsteps: 4,
            commands: [], obstacles: obstacles, discontinuity: false),
              let id = initial.balloons.first?.id else { return XCTFail("Backend did not publish the initial balloon") }
        let c = controller(initial, windows: [window])
        var commands: [WorldCommand] = []
        c.send = { commands.append(contentsOf: $0) }
        let menu = c.build(for: id, selection: [id])
        let item = try XCTUnwrap(menu.items.first { $0.title == "连接到最上层窗口" })
        _ = item.target?.perform(item.action, with: item)
        guard case let .connectToWindowEdge(_, _, anchor) = try XCTUnwrap(commands.first) else { return XCTFail("Menu did not emit an edge connection") }
        guard case let .frame(_, connected) = candidate.step(realElapsed: 0, maxSubsteps: 4,
            commands: commands, obstacles: obstacles, discontinuity: false) else { return XCTFail(candidate.fallbackReason ?? "Backend did not accept the menu command") }
        XCTAssertEqual(connected.connections.count, 1)
        XCTAssertEqual(connected.connections.first?.windowEdgeAnchor, anchor)
        XCTAssertEqual(connected.balloons, initial.balloons, "Creating a connection must not teleport or reset the balloon")
        let saved = try candidate.archive()
        XCTAssertEqual(saved.connections.first?.windowEdge, anchor.edge)
        XCTAssertEqual(saved.connections.first?.windowEdgeT, anchor.t)
        let resized = WindowObstacle(id: 73, frame: BoardRect(x: 3, y: 1, width: 1, height: 0.8))
        let restored = try WorldPersistence.restoredWorld2Scene(from: saved, assets: [asset], settings: settings,
            obstacles: ObstacleSnapshot(windows: [resized]), connectionTuning: World2BackendCandidate.defaultConnectionTuning)
        let link = try XCTUnwrap(restored.renderSnapshotConnections().connections.first)
        let expected = try XCTUnwrap(anchor.point(in: resized.frame))
        XCTAssertEqual(link.windowID, resized.id)
        XCTAssertEqual(link.windowEdgeAnchor, anchor)
        XCTAssertEqual(Double(link.endpointB.x), expected.x, accuracy: 1e-6)
        XCTAssertEqual(Double(link.endpointB.y), expected.y, accuracy: 1e-6)
    }

    /// 二级菜单：2.0.0暂不展示液体水，颜色为配置里的全部加自定颜色，新增气球为数量加颜色加形状。
    func testSubmenus() {
        let menu = controller(snapshot()).build(for: 1)
        let expectedGases = MenuStructure.contentGasSpecies.map { L($0.displayName) }
        XCTAssertFalse(MenuStructure.contentGasSpecies.contains(.liquidWater))
        for title in ["更换气体", "更换充气气体"] {
            let gas = menu.items.first { $0.title == title }?.submenu
            XCTAssertEqual(gas?.items.map(\.title), expectedGases)
        }
        let colors = menu.items.first { $0.title == "更换颜色" }?.submenu
        XCTAssertEqual(colors?.items.count, ColorPreset.defaults.count + 2, "预设 + 分隔线 + 自定颜色")
        XCTAssertEqual(colors?.items.last?.title, "自定颜色…")
        let add = menu.items.first { $0.title == "新增气球" }?.submenu
        let addTitles = add?.items.map { $0.isSeparatorItem ? "—" : $0.title } ?? []
        // 与菜单栏统一成「形状 → 颜色 → 花纹」（决策167）：原来是「颜色多选 + 形状一级」
        XCTAssertEqual(addTitles, ["数量", "—", "随机气球", "圆形", "心形"])
        XCTAssertNotNil(add?.items.first?.view, "「数量」这一行是输入框加滑块的自定义视图（需求4.1.3）")
        let countRow = add?.items.first?.view
        XCTAssertTrue(countRow?.subviews.contains { $0 is NSSlider } ?? false, "需求要求数量滑块")
        XCTAssertTrue(countRow?.subviews.contains { $0 is NSTextField } ?? false, "需求要求数量输入框")
    }

    /// 「新增气球 → 形状 → 颜色 → 花纹」三级（决策167，需求方2026-09-17）。
    func testAddBalloonHasShapeThenColourThenPattern() {
        let menu = controller(snapshot()).build(for: 1)
        let add = try! XCTUnwrap(menu.items.first { $0.title == "新增气球" }?.submenu)
        let round = try! XCTUnwrap(add.items.first { $0.title == "圆形" }?.submenu)
        // 颜色那层：随机颜色 + 分隔线 + 每个预设
        let colourTitles = round.items.map { $0.isSeparatorItem ? "—" : $0.title }
        XCTAssertEqual(colourTitles.first, "随机颜色")
        XCTAssertEqual(colourTitles[1], "—")
        XCTAssertEqual(colourTitles.count, ColorPreset.defaults.count + 2)
        // 花纹那层：按颜色配置 + 分隔线 + 三种花纹
        let firstColour = try! XCTUnwrap(round.items.last?.submenu)
        let patternTitles = firstColour.items.map { $0.isSeparatorItem ? "—" : $0.title }
        XCTAssertEqual(patternTitles, ["按颜色配置", "—", "无花纹", "玛瑙", "彩云"])
    }

    /// 选了花纹就要覆盖预设里存着的那个；选「按颜色配置」则不覆盖。
    func testPatternChoiceOverridesThePresetPattern() {
        var sent: [WorldCommand] = []
        let c = controller(snapshot())
        c.send = { sent.append(contentsOf: $0) }
        let add = try! XCTUnwrap(c.build(for: 1).items.first { $0.title == "新增气球" }?.submenu)
        let round = try! XCTUnwrap(add.items.first { $0.title == "圆形" }?.submenu)
        let colour = try! XCTUnwrap(round.items.last?.submenu)
        func fire(_ title: String) {
            let it = try! XCTUnwrap(colour.items.first { $0.title == title })
            it.target?.perform(it.action, with: it)
        }
        fire("玛瑙")
        // 图案批次4给`.addBalloon`加了`decor`（第三个关联值，默认`.none`，IF-7）：
        // 这里的下划线数要跟着关联值总数走，与菜单逻辑本身无关，纯粹是枚举关联值的个数变了。
        guard case let .addBalloon(_, agate, _, _)? = sent.last else { return XCTFail("没发出addBalloon") }
        XCTAssertEqual(agate.pattern, "agate")
        sent.removeAll()
        fire("按颜色配置")
        guard case let .addBalloon(_, asIs, _, _)? = sent.last else { return XCTFail("没发出addBalloon") }
        XCTAssertEqual(asIs.pattern, ColorPreset.defaults.last!.pattern.rawValue,
                       "「按颜色配置」不该覆盖预设里存着的花纹")
    }
}

extension ContextMenuTests {
    func testSizeMultiplierEditsOnlyRightClickedBalloon() throws {
        var sent: [WorldCommand] = []
        let c = controller(snapshot(selected: 3, sizeMultiplier: 1.5))
        c.send = { sent.append(contentsOf: $0) }
        let sub = try XCTUnwrap(c.build(for: 2).items.first { $0.title == "尺寸倍率" }?.submenu)
        let view = try XCTUnwrap(sub.items[0].view)
        let slider = try XCTUnwrap(view.subviews.compactMap { $0 as? NSSlider }.first)
        XCTAssertEqual(slider.minValue, 0.25)
        XCTAssertEqual(slider.maxValue, 4)
        XCTAssertEqual(slider.doubleValue, 1.5)
        slider.doubleValue = 2
        _ = slider.target?.perform(try XCTUnwrap(slider.action), with: slider)
        guard case let .setSizeMultiplier(id, value)? = sent.last else { return XCTFail("应发单球尺寸命令") }
        XCTAssertEqual(id, 2)
        XCTAssertEqual(value, 2)
        let reset = try XCTUnwrap(sub.items.first { $0.title == "恢复原尺寸" })
        _ = reset.target?.perform(try XCTUnwrap(reset.action), with: reset)
        guard case let .setSizeMultiplier(resetID, resetValue)? = sent.last else {
            return XCTFail("应发尺寸复原命令")
        }
        XCTAssertEqual(resetID, 2)
        XCTAssertEqual(resetValue, 1)
    }

    func testNeckSoftnessEditsOnlyRightClickedBalloonAndCanReset() throws {
        var sent: [WorldCommand] = []
        let c = controller(snapshot(selected: 3, neckSoftnessOverride: 67))
        c.send = { sent.append(contentsOf: $0) }
        let menu = c.build(for: 2)
        let sub = try XCTUnwrap(menu.items.first { $0.title == "颈部柔软度" }?.submenu)
        let view = try XCTUnwrap(sub.items[0].view)
        let slider = try XCTUnwrap(view.subviews.compactMap { $0 as? NSSlider }.first)
        XCTAssertEqual(slider.doubleValue, 67)
        slider.doubleValue = 32
        slider.target?.perform(try XCTUnwrap(slider.action), with: slider)
        guard case let .setNeckSoftnessOverride(id, value)? = sent.last else {
            return XCTFail("应发逐球颈部柔软度命令")
        }
        XCTAssertEqual(id, 2, "多选时也只修改右键点中的气球")
        XCTAssertEqual(value, 32)
        let reset = try XCTUnwrap(sub.items.first { $0.title == "使用默认值" })
        reset.target?.perform(try XCTUnwrap(reset.action), with: reset)
        guard case let .setNeckSoftnessOverride(resetID, resetValue)? = sent.last else {
            return XCTFail("应发恢复默认命令")
        }
        XCTAssertEqual(resetID, 2)
        XCTAssertNil(resetValue)

        let inherited = controller(snapshot(neckSoftnessDefault: 73))
        let inheritedSub = try XCTUnwrap(inherited.build(for: 1).items.first { $0.title == "颈部柔软度" }?.submenu)
        let inheritedView = try XCTUnwrap(inheritedSub.items[0].view)
        XCTAssertEqual(inheritedView.subviews.compactMap { $0 as? NSSlider }.first?.doubleValue, 73)
        XCTAssertFalse(try XCTUnwrap(inheritedSub.items.first { $0.title == "使用默认值" }).isEnabled)
    }
}

// MARK: - 手动摆放层级（IF-6 决策165；两级结构为需求方2026-09-18菜单变更第2项）

extension ContextMenuTests {
    /// 点某一项（顶层或子菜单里的）并把它发出的命令收回来。
    fileprivate func fire(_ item: NSMenuItem?) {
        guard let item, let action = item.action else { return XCTFail("菜单项没有动作") }
        _ = item.target?.perform(action, with: item)
    }

    /// 两级结构：父项回到原生（需求方2026-09-18第12条，不再自己带动作），
    /// 二级第一项「仅移动一次」（`sticky: false`），二级「保持在后方」＝显式锁定（`sticky: true`）。
    func testLayerMoveIsTwoLevelAndSendsBothKindsOfCommand() throws {
        var sent: [WorldCommand] = []
        let c = controller(snapshot())
        c.send = { sent.append(contentsOf: $0) }
        let menu = c.build(for: 1)
        let parent = try XCTUnwrap(menu.items.first { $0.title == "移动到所有窗口后面" })
        XCTAssertNil(parent.view, "父项回到原生二级菜单，不再自绘")
        let sub = try XCTUnwrap(parent.submenu)
        XCTAssertEqual(sub.items.map { $0.title }, ["仅移动一次", "保持在后方"])

        // 二级第一项：仅单次移动（承接原来父项可点的动作）
        fire(sub.items.first)
        guard case let .setLayer(ids, onceLayer, onceSticky)? = sent.last else { return XCTFail("没发出setLayer") }
        XCTAssertEqual(ids, [1])
        XCTAssertEqual(onceLayer, .behind)
        XCTAssertFalse(onceSticky, "「仅移动一次」不锁定")

        // 二级「保持在后方」：显式锁定
        sent.removeAll()
        fire(sub.items.last)
        guard case let .setLayer(_, keepLayer, keepSticky)? = sent.last else { return XCTFail("没发出setLayer") }
        XCTAssertEqual(keepLayer, .behind)
        XCTAssertTrue(keepSticky, "「保持在后方」＝IF-6 原来的显式锁定")
    }

    /// 勾选与「再点一次回普通层」搬到二级之后仍然成立（IF-6 决策165 的语义不变）。
    func testKeepItemIsCheckableAndTogglesBackToNormal() throws {
        var sent: [WorldCommand] = []
        let c = controller(snapshot(layer: .behind))
        c.send = { sent.append(contentsOf: $0) }
        let menu = c.build(for: 1)
        func keepItem(_ parentTitle: String) throws -> NSMenuItem {
            let parent = try XCTUnwrap(menu.items.first { $0.title == parentTitle })
            return try XCTUnwrap(parent.submenu?.items.last)
        }
        XCTAssertEqual(try keepItem("移动到所有窗口后面").state, .on, "当前在后方层，该项要勾上")
        XCTAssertEqual(try keepItem("移动到所有窗口前面").state, .off)
        fire(try keepItem("移动到所有窗口后面"))
        guard case let .setLayer(_, back, sticky)? = sent.last else { return XCTFail("没发出setLayer") }
        XCTAssertEqual(back, .normal, "再点一次已勾选的那项要回到普通层")
        XCTAssertTrue(sticky, "回普通层同样是显式摆放")
    }

    /// 决策182：右键不再发`grabBegin`把已退避的球提到`.front`，所以菜单读到的快照层级
    /// 就是真实层级——已退避（`.behind`）的球，「保持在后方」勾上、「保持在前方」不勾。
    /// 在决策182之前，`InputRouter`的右键分支会先发`grabBegin`把它提到`.front`，
    /// 于是这里会错误地看到「前面」勾上——这正是需求方被误导的那一条。
    func testRetreatedBalloonMenuReflectsTrueLayerAfterDecision182() throws {
        let menu = controller(snapshot(layer: .behind)).build(for: 1)
        func keep(_ parentTitle: String) throws -> NSMenuItem {
            try XCTUnwrap(XCTUnwrap(menu.items.first { $0.title == parentTitle }).submenu?.items.last)
        }
        XCTAssertEqual(try keep("移动到所有窗口后面").state, .on, "真实层级是.behind，该项要勾上")
        XCTAssertEqual(try keep("移动到所有窗口前面").state, .off, "不该被误显示为在前面")
    }
}

// MARK: - 「仅移动一次」无窗口时置灰（需求方2026-09-18对决策207 的定案；第12条改回原生父项）

/// 二级第一项「仅移动一次」直接点＝`setLayer(sticky: false)`，世界登记成`forceRetreat(manualOnce:)`，
/// 返回判据看包围盒安全区被普通层窗口盖住的面积比——身上没有窗口时同一帧就被归还，
/// 屏幕上像是点了没反应。定案：这种情况**直接置灰**，二级「保持在前／后方」与父项照常可用。
extension ContextMenuTests {
    /// 取两条「移动到所有窗口…」父项与它们的二级项。
    private func moveItems(_ menu: NSMenu, _ title: String) throws -> (parent: NSMenuItem, once: NSMenuItem, keep: NSMenuItem) {
        let parent = try XCTUnwrap(menu.items.first { $0.title == title })
        let sub = try XCTUnwrap(parent.submenu)
        return (parent, try XCTUnwrap(sub.items.first), try XCTUnwrap(sub.items.last))
    }

    /// 「仅移动一次」这一下可不可点，就是二级第一项的`isEnabled`（父项回到原生之后不再另有一份状态）。
    private func moveOnceIsClickable(_ menu: NSMenu, _ title: String) throws -> Bool {
        try moveItems(menu, title).once.isEnabled
    }

    /// 身上没有窗口：二级「仅移动一次」置灰，二级「保持在前／后方」与父项本身照常可用。
    ///
    /// **父项回到原生之后，`isEnabled`只看有没有目标气球，不再受`canMoveOnce`牵连**
    /// （决策213 那条「父项`isEnabled = false`会连坐二级菜单」的 AppKit 事实因此不再是问题：
    /// 不需要再靠自绘视图把「父项灰」与「二级『保持』仍可用」这两条同时做到）。
    func testMoveOnceLeafIsDisabledWhenNoWindowCoversTheBalloon() throws {
        let menu = controller(snapshot(), windows: []).build(for: 1)
        for title in ["移动到所有窗口后面", "移动到所有窗口前面"] {
            let items = try moveItems(menu, title)
            XCTAssertFalse(items.once.isEnabled, "\(title)：没有窗口压着，这一下留不住，二级「仅移动一次」要置灰")
            XCTAssertTrue(items.keep.isEnabled, "二级「保持在前／后方」照常可用（需求方原文）")
            XCTAssertTrue(items.parent.isEnabled, "父项本身不受这次置灰牵连（有气球即可用）")
        }
    }

    /// 有窗口盖在身上：父项与二级两项都可点，与本次定案之前一样。
    func testMoveOnceParentIsEnabledWhenAWindowCoversTheBalloon() throws {
        let menu = controller(snapshot()).build(for: 1)
        for title in ["移动到所有窗口后面", "移动到所有窗口前面"] {
            let items = try moveItems(menu, title)
            XCTAssertTrue(items.parent.isEnabled)
            XCTAssertTrue(items.once.isEnabled)
            XCTAssertTrue(items.keep.isEnabled)
        }
    }

    /// 只有前层／后层窗口（不阻挡普通层的那些）不算：判据问的是**普通层**窗口，
    /// 与`observeManualMoveRelease`的`include: { $0.layer == .normal }`同一句。
    func testOnlyNormalLayerWindowsCount() throws {
        let front = WindowObstacle(id: 2, frame: BoardRect(x: -1, y: -1, width: 3, height: 3), layer: .front)
        let menu = controller(snapshot(), windows: [front]).build(for: 1)
        XCTAssertFalse(try moveOnceIsClickable(menu, "移动到所有窗口后面"),
                       "前层窗口不阻挡普通层，归还判据不看它")
    }

    /// 多选：**只要有一只留得住就可点**（需求方原文「所有选中／全部气球都没有窗口」才置灰）。
    /// 三只球分别在x=0／0.3／0.6，窗口只盖住第三只。
    func testMultiSelectEnabledWhenAnyBalloonIsCovered() throws {
        let onlyThird = WindowObstacle(id: 3, frame: BoardRect(x: 0.5, y: -0.1, width: 0.4, height: 0.4))
        let menu = controller(snapshot(selected: 3), windows: [onlyThird]).build(for: 1)
        XCTAssertTrue(try moveOnceIsClickable(menu, "移动到所有窗口前面"),
                      "选区里还有一只留得住，这条命令对它就是有意义的")

        let faraway = WindowObstacle(id: 4, frame: BoardRect(x: 9, y: 9, width: 1, height: 1))
        let none = controller(snapshot(selected: 3), windows: [faraway]).build(for: 1)
        XCTAssertFalse(try moveOnceIsClickable(none, "移动到所有窗口前面"),
                       "全都没有窗口压着才置灰")
    }

    /// **置灰条件与世界侧的归还判据同源**：同一份包围盒与窗口表喂给两边，
    /// 「菜单说可点」必须恒等于「`observeManualMoveRelease`说不归还」。
    /// 两处一旦各写一遍算式，就会出现「能点但当帧归还」或「置灰但其实能留住」。
    /// 逐档扫窗口宽度，跨过门限两侧。
    func testGatingAgreesWithObserveManualMoveReleaseAcrossTheThreshold() throws {
        let snap = snapshot()
        let balloon = try XCTUnwrap(snap.balloons.first)
        let box = try XCTUnwrap(MenuStructure.boundingBox(of: balloon))
        // 包围盒是(0,0)到(0.1,0.1)，安全区外扩18 mm；窗口从左边切进来，宽度逐档加大
        for width in stride(from: 0.0, through: 0.14, by: 0.005) {
            let windows = width <= 0 ? [] : [WindowObstacle(id: 7, frame: BoardRect(x: -0.018, y: -0.018,
                                                                                    width: width, height: 0.136))]
            let menuSaysClickable = MenuStructure.canMoveOnce(balloons: [balloon], windows: windows)

            var machine = RetreatStateMachine()
            machine.forceRetreat(blockers: [], crowded: false, manualOnce: true, speedLimitSeconds: 0)
            let worldGivesItBack = machine.observeManualMoveRelease(windows: windows, boundingBox: box,
                                                                   maxOverlap: PhysicsWorld.crushReleaseMaxOverlap)
            XCTAssertEqual(menuSaysClickable, !worldGivesItBack,
                           "窗口宽度\(width)：菜单可点＝世界不归还，两边必须逐档一致")
        }
    }

    /// 同源到门限本身：把`crushReleaseMaxOverlap`调高到1以上，任何窗口都留不住，父项随之置灰。
    /// （菜单不自带门限，用的就是世界侧那个静态量。）
    func testGatingFollowsTheWorldThreshold() throws {
        let saved = PhysicsWorld.crushReleaseMaxOverlap
        defer { PhysicsWorld.crushReleaseMaxOverlap = saved }
        PhysicsWorld.crushReleaseMaxOverlap = 1.5
        let menu = controller(snapshot()).build(for: 1)
        XCTAssertFalse(try moveOnceIsClickable(menu, "移动到所有窗口后面"),
                       "门限抬到重叠比不可能达到的高度，等于「怎么移都留不住」")
    }
}

// MARK: - 逐球「禁用退避」（IF-9，需求方2026-09-18菜单变更第2项）

extension ContextMenuTests {
    /// 勾选状态直接反映快照里的`retreatDisabled`（菜单只认快照，指引10.1）；
    /// 点一下发出取反后的`setRetreatDisabled`。
    func testRetreatDisabledReflectsSnapshotAndToggles() throws {
        var sent: [WorldCommand] = []
        let off = controller(snapshot())
        off.send = { sent.append(contentsOf: $0) }
        let offItem = try XCTUnwrap(off.build(for: 1).items.first { $0.title == "禁用退避" })
        XCTAssertEqual(offItem.state, .off)
        XCTAssertTrue(offItem.isEnabled)
        fire(offItem)
        guard case let .setRetreatDisabled(id, disabled)? = sent.last else {
            return XCTFail("应当发出setRetreatDisabled，实际为\(sent)")
        }
        XCTAssertEqual(id, 1)
        XCTAssertTrue(disabled)

        sent.removeAll()
        let on = controller(snapshot(retreatDisabled: true))
        on.send = { sent.append(contentsOf: $0) }
        let onItem = try XCTUnwrap(on.build(for: 1).items.first { $0.title == "禁用退避" })
        XCTAssertEqual(onItem.state, .on, "快照里已经禁用，菜单要勾上")
        fire(onItem)
        guard case let .setRetreatDisabled(_, undo)? = sent.last else { return XCTFail("没发出setRetreatDisabled") }
        XCTAssertFalse(undo, "再点一次是取消禁用")
    }

    /// 多选时一只一条（`setRetreatDisabled`一次一只，与`setColor`同口径）；
    /// 没点在气球上时禁用。
    func testRetreatDisabledCoversWholeSelectionAndIsDisabledWithoutBalloon() throws {
        var sent: [WorldCommand] = []
        let c = controller(snapshot(selected: 3))
        c.send = { sent.append(contentsOf: $0) }
        fire(try XCTUnwrap(c.build(for: 1).items.first { $0.title == "禁用退避" }))
        let ids: [BalloonID] = sent.compactMap {
            if case let .setRetreatDisabled(id, on) = $0 { return on ? id : nil } else { return nil }
        }
        XCTAssertEqual(ids, [1, 2, 3])

        let none = controller(snapshot()).build(for: nil)
        XCTAssertEqual(none.items.first { $0.title == "禁用退避" }?.isEnabled, false)
    }
}

// MARK: - 父项回到原生、二级第一项承接原来的「随机」（需求方2026-09-18第12条）

extension ContextMenuTests {
    /// 「新增气球」与「新增气球→圆形」父项都回到原生带二级菜单的普通项（不再挂自绘`view`、
    /// 不再有自己的`action`）；「随机」固定放各自二级菜单第一位，点它们与原来点父项等价。
    func testAddBalloonParentsAreNativeAndRandomIsFirstInSubmenu() throws {
        var sent: [WorldCommand] = []
        let c = controller(snapshot())
        c.send = { sent.append(contentsOf: $0) }
        let add = try XCTUnwrap(c.build(for: 1).items.first { $0.title == "新增气球" })
        XCTAssertNil(add.view, "父项回到原生二级菜单，不再自绘")
        let sub = try XCTUnwrap(add.submenu)
        // 跳过「数量」那一行（自定义视图）与分隔线，二级第一个真正的叶子项应当是「随机气球」
        let firstLeafTitle = try XCTUnwrap(sub.items.first { !$0.isSeparatorItem && $0.title != "数量" }).title
        XCTAssertEqual(firstLeafTitle, "随机气球", "「随机」要放二级菜单第一位（需求方2026-09-18第12条）")
        let randomBalloon = try XCTUnwrap(sub.items.first { $0.title == "随机气球" })
        randomBalloon.target?.perform(try XCTUnwrap(randomBalloon.action), with: randomBalloon)
        guard case let .addBalloon(shape, _, _, count)? = sent.last else { return XCTFail("点二级第一项应当新增气球") }
        XCTAssertTrue([.round, .heart].contains(shape), "随机类型只能从可用类型里出")
        XCTAssertEqual(count, 1)

        sent.removeAll()
        let round = try XCTUnwrap(sub.items.first { $0.title == "圆形" })
        XCTAssertNil(round.view, "形状父项同样回到原生")
        let roundSub = try XCTUnwrap(round.submenu)
        let randomColour = try XCTUnwrap(roundSub.items.first)
        XCTAssertEqual(randomColour.title, "随机颜色", "形状二级第一项是随机颜色")
        randomColour.target?.perform(try XCTUnwrap(randomColour.action), with: randomColour)
        guard case let .addBalloon(fixed, _, _, _)? = sent.last else { return XCTFail("点形状二级第一项应当新增该类型") }
        XCTAssertEqual(fixed, .round)
    }

    /// 颜色随机、**图案不额外随机**：按该类型的图案配置解析（`resolveDecor`）。
    func testClickingShapeSubmenuFirstItemUsesResolvedDecorForThatShape() throws {
        let expected = BalloonDecor(slots: [1], tints: [0], seed: 7)
        var resolvedFor: [BalloonShape] = []
        var sent: [WorldCommand] = []
        let c = controller(snapshot())
        c.send = { sent.append(contentsOf: $0) }
        c.resolveDecor = { shape in resolvedFor.append(shape); return expected }
        let add = try XCTUnwrap(c.build(for: 1).items.first { $0.title == "新增气球" })
        let heart = try XCTUnwrap(add.submenu?.items.first { $0.title == "心形" })
        let randomColour = try XCTUnwrap(heart.submenu?.items.first { $0.title == "随机颜色" })
        randomColour.target?.perform(try XCTUnwrap(randomColour.action), with: randomColour)
        XCTAssertEqual(resolvedFor, [.heart])
        guard case let .addBalloon(_, _, decor, _)? = sent.last else { return XCTFail("没发出addBalloon") }
        XCTAssertEqual(decor, expected)
    }

    /// 颜色列表统一到注入的那一份（需求方2026-09-18「补齐到与菜单栏一致」）：
    /// 「更换颜色」与「新增气球→形状」两处颜色层用的都是`colors()`，而`AppDelegate`把它接到
    /// `settingsStore.balloonColors`——也就是菜单栏用的同一份。这里用一份**非默认**的颜色表验证
    /// 两处都跟着走，把「右键那边写死三色」那种分叉挡在回归测试里。
    func testBothColourListsFollowTheInjectedColours() throws {
        let custom = [BalloonColor(key: "甲", red: 1, green: 0, blue: 0, alpha: 1),
                      BalloonColor(key: "乙", red: 0, green: 1, blue: 0, alpha: 1),
                      BalloonColor(key: "丙", red: 0, green: 0, blue: 1, alpha: 1),
                      BalloonColor(key: "丁", red: 1, green: 1, blue: 0, alpha: 1)]
        let c = controller(snapshot())
        c.colors = { custom }
        let menu = c.build(for: 1)
        let change = try XCTUnwrap(menu.items.first { $0.title == "更换颜色" }?.submenu)
        XCTAssertEqual(change.items.prefix(custom.count).map { $0.title }, custom.map { $0.key })
        let add = try XCTUnwrap(menu.items.first { $0.title == "新增气球" }?.submenu)
        let round = try XCTUnwrap(add.items.first { $0.title == "圆形" }?.submenu)
        // 随机颜色 + 分隔线 + 每个预设
        XCTAssertEqual(round.items.dropFirst(2).map { $0.title }, custom.map { $0.key })
    }
}

// MARK: - 菜单栏共用结构（需求方2026-09-18菜单变更第3、4项）

/// 菜单栏那一侧的结构住在`MenuStructure`里（`AppDelegate`只负责把动作接上去），
/// 所以这里核对的是那一份，不需要造一个会起线程、开表面的`AppDelegate`。
final class MenuStructureTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Localization.current = .zh
    }

    /// 顶层三项：暂停随快照改名；「释放所有资源」在已释放时禁用并勾上；
    /// 「启动渲染」**仅已释放时可用**（需求原文）。
    func testTopLevelRuntimeItems() {
        let running = MenuStructure.topLevelRuntimeItems(paused: false, released: false,
                                                         togglePause: {}, release: {}, startRendering: {})
        XCTAssertEqual(running.map { $0.title }, ["暂停", "释放所有资源", "启动渲染"])
        XCTAssertEqual(running[1].isEnabled, true)
        XCTAssertEqual(running[2].isEnabled, false, "没释放时「启动渲染」不可用")

        let released = MenuStructure.topLevelRuntimeItems(paused: true, released: true,
                                                          togglePause: {}, release: {}, startRendering: {})
        XCTAssertEqual(released.map { $0.title }, ["解除暂停", "释放所有资源", "启动渲染"])
        XCTAssertEqual(released[1].isEnabled, false)
        XCTAssertEqual(released[1].state, .on, "已释放时勾上，让状态在菜单上看得见")
        XCTAssertEqual(released[2].isEnabled, true)
    }

    /// 顶层三项各自接到自己的动作上。
    func testTopLevelRuntimeItemsFireTheirActions() throws {
        var fired: [String] = []
        let items = MenuStructure.topLevelRuntimeItems(paused: false, released: true,
                                                       togglePause: { fired.append("pause") },
                                                       release: { fired.append("release") },
                                                       startRendering: { fired.append("start") })
        for item in items {
            let action = try XCTUnwrap(item.action)
            _ = item.target?.perform(action, with: item)
        }
        XCTAssertEqual(fired, ["pause", "release", "start"])
    }

    /// 菜单栏那一侧的「全部移动到所有窗口前面／后面」与右键那一侧是同一个构造函数，
    /// 只是标题加「全部」、作用范围是全部气球。两级与两种命令的语义在这里再钉一次。
    func testMenuBarLayerMoveSharesTheSameTwoLevelStructure() throws {
        var once = 0
        var kept: [BalloonLayer] = []
        let item = MenuStructure.layerMoveItem(layer: .front, all: true, enabled: true, isCurrentLayer: false,
                                               once: { once += 1 }, keep: { kept.append($0) })
        XCTAssertEqual(item.title, "全部移动到所有窗口前面")
        XCTAssertNil(item.view, "父项回到原生二级菜单，不再自绘（需求方2026-09-18第12条）")
        let sub = try XCTUnwrap(item.submenu)
        XCTAssertEqual(sub.items.map { $0.title }, ["仅移动一次", "保持在前方"])
        let onceItem = try XCTUnwrap(sub.items.first)
        _ = onceItem.target?.perform(try XCTUnwrap(onceItem.action), with: onceItem)
        XCTAssertEqual(once, 1, "二级第一项「仅移动一次」承接原来父项可点的动作")
        let keep = try XCTUnwrap(sub.items.last)
        _ = keep.target?.perform(try XCTUnwrap(keep.action), with: keep)
        XCTAssertEqual(kept, [.front])
    }

    /// 已经在那一层时二级项勾上，点它是回普通层（与右键那一侧同一套切换语义）。
    func testMenuBarKeepItemTogglesBackToNormal() throws {
        var kept: [BalloonLayer] = []
        let item = MenuStructure.layerMoveItem(layer: .behind, all: true, enabled: true, isCurrentLayer: true,
                                               once: {}, keep: { kept.append($0) })
        let keep = try XCTUnwrap(item.submenu?.items.last)
        XCTAssertEqual(keep.state, .on)
        _ = keep.target?.perform(try XCTUnwrap(keep.action), with: keep)
        XCTAssertEqual(kept, [.normal])
    }

    /// 没有气球（`enabled: false`）时父项与二级两项一起原生禁用——这时是真的什么都不能对它做，
    /// 与「仅移动一次」单独置灰（下一条）是两件不同的事，互不冲突。
    func testDisabledParentDisablesSubmenuItemsNatively() throws {
        let item = MenuStructure.layerMoveItem(layer: .front, all: false, enabled: false, isCurrentLayer: false,
                                               once: {}, keep: { _ in })
        XCTAssertFalse(item.isEnabled, "没有气球，父项本身禁用")
        XCTAssertNil(item.view, "父项回到原生二级菜单，不再自绘")
        XCTAssertTrue(item.submenu?.items.allSatisfy { !$0.isEnabled } ?? false, "二级两项跟着禁用")
    }

    /// 菜单栏那一份的置灰（需求方2026-09-18定案）：全部气球都没有窗口压着时**二级「仅移动一次」**灰，
    /// 「保持在前／后方」与父项本身照常可用。判据与右键那一侧是同一个`MenuStructure.canMoveOnce`，
    /// 这里核对的是结构这一层怎么用它。
    func testMenuBarMoveOnceGreysOutWhenNothingCanHold() throws {
        var fired = 0
        var kept: [BalloonLayer] = []
        let item = MenuStructure.layerMoveItem(layer: .behind, all: true, enabled: true, isCurrentLayer: false,
                                               canMoveOnce: false, once: { fired += 1 }, keep: { kept.append($0) })
        XCTAssertTrue(item.isEnabled, "父项isEnabled只看有没有气球，不受canMoveOnce影响")
        let sub = try XCTUnwrap(item.submenu)
        let onceItem = try XCTUnwrap(sub.items.first)
        XCTAssertFalse(onceItem.isEnabled, "全部气球都没有窗口：二级「仅移动一次」置灰")
        XCTAssertTrue(try XCTUnwrap(sub.items.last).isEnabled, "「保持在后方」照常可用")
        XCTAssertEqual(fired, 0, "没有手动点「仅移动一次」，不该触发")
        let keep = try XCTUnwrap(sub.items.last)
        _ = keep.target?.perform(try XCTUnwrap(keep.action), with: keep)
        XCTAssertEqual(kept, [.behind], "「保持在后方」不受这次置灰牵连")
    }

    /// 没有气球时`canMoveOnce`为false（空选区没有任何东西留得住），
    /// 与`enabled: false`那一条叠加不会互相抵消。
    func testCanMoveOnceIsFalseForAnEmptySelection() {
        XCTAssertFalse(MenuStructure.canMoveOnce(balloons: [], windows: [ContextMenuTests.coveringWindow]))
    }
}

// MARK: - 出生解析接到右键菜单「新增气球」（图案批次5，`ContextMenuController.resolveDecor`）

extension ContextMenuTests {
    /// 配置非空（`resolveDecor`闭包返回非`.none`）时，从右键菜单新增的气球要带上解析出的`decor`。
    /// 批次4只接了`randomBalloonCommand()`一处，右键菜单这条路径当时仍是`decor: .none`；
    /// 批次5补上`ContextMenuController.resolveDecor`这道口子（`AppDelegate`用它注入`resolveOverlayDecor`）。
    func testAddBalloonFromContextMenuUsesResolvedDecor() {
        let expectedDecor = BalloonDecor(slots: [0, 1], tints: [0, 2], seed: 99)
        var sent: [WorldCommand] = []
        let c = controller(snapshot())
        c.send = { sent.append(contentsOf: $0) }
        c.resolveDecor = { _ in expectedDecor }
        let add = try! XCTUnwrap(c.build(for: 1).items.first { $0.title == "新增气球" }?.submenu)
        let randomBalloon = try! XCTUnwrap(add.items.first { $0.title == "随机气球" })
        randomBalloon.target?.perform(randomBalloon.action, with: randomBalloon)
        guard case let .addBalloon(_, _, decor, _)? = sent.last else { return XCTFail("没发出addBalloon") }
        XCTAssertEqual(decor, expectedDecor)
    }

    /// 具体到某个形状那一档（「圆形→随机颜色」）同样要走`resolveDecor`，按点的那个形状取值。
    func testAddBalloonForSpecificShapeUsesResolvedDecorForThatShape() {
        var resolvedFor: [BalloonShape] = []
        var sent: [WorldCommand] = []
        let c = controller(snapshot())
        c.send = { sent.append(contentsOf: $0) }
        c.resolveDecor = { shape in
            resolvedFor.append(shape)
            return BalloonDecor(slots: [0], tints: [0], seed: 1)
        }
        let add = try! XCTUnwrap(c.build(for: 1).items.first { $0.title == "新增气球" }?.submenu)
        let round = try! XCTUnwrap(add.items.first { $0.title == "圆形" }?.submenu)
        let randomColour = try! XCTUnwrap(round.items.first { $0.title == "随机颜色" })
        randomColour.target?.perform(randomColour.action, with: randomColour)
        XCTAssertEqual(resolvedFor, [.round])
        guard case let .addBalloon(shape, _, decor, _)? = sent.last else { return XCTFail("没发出addBalloon") }
        XCTAssertEqual(shape, .round)
        XCTAssertNotEqual(decor, .none)
    }

    /// 默认闭包（未接线时）退回`.none`：不该无中生有地叠加图案。
    func testAddBalloonDefaultsToNoDecorWithoutResolveDecorWired() {
        var sent: [WorldCommand] = []
        let c = controller(snapshot())
        c.send = { sent.append(contentsOf: $0) }
        let add = try! XCTUnwrap(c.build(for: 1).items.first { $0.title == "新增气球" }?.submenu)
        let randomBalloon = try! XCTUnwrap(add.items.first { $0.title == "随机气球" })
        randomBalloon.target?.perform(randomBalloon.action, with: randomBalloon)
        guard case let .addBalloon(_, _, decor, _)? = sent.last else { return XCTFail("没发出addBalloon") }
        XCTAssertEqual(decor, .none)
    }
}

// MARK: - 已有气球「图案」子菜单（图案批次6，IF-8，方案§9批次6、Q49第二档）

extension ContextMenuTests {
    private func makePatternConfig() -> ShapeOverlayConfig {
        ShapeOverlayConfig(enabled: true, slots: [
            OverlaySlot(name: "胸前", imageID: UUID()),
            OverlaySlot(name: "背后", imageID: UUID()),
        ], selection: .randomSubset(lower: 1, upper: 2))
    }

    /// 「图案」子菜单存在，且与「更换颜色」同级（本身就是本测试的一部分，
    /// `testMenuItemsMatchRequirement`已经把它钉进逐项顺序）；没有点在气球上时禁用。
    /// 没有配置这一类型的图案时，不列出叠加位，但「随机换一组」「无图案」两个通用项仍在。
    func testPatternMenuExistsAndDisabledWithoutBalloon() {
        let menu = controller(snapshot()).build(for: nil)
        let pattern = try! XCTUnwrap(menu.items.first { $0.title == "图案" })
        XCTAssertEqual(pattern.isEnabled, false)
        let titles = pattern.submenu?.items.map { $0.isSeparatorItem ? "—" : $0.title } ?? []
        XCTAssertEqual(titles, ["随机换一组", "无图案"], "没有配置时不列出叠加位，但两个通用项仍在")
    }

    /// 勾选状态反映当前`decor.slots`；点击某一位后，按`.fixed(ids)`（顺序与配置里的叠加位顺序一致）
    /// 经`resolveDecorForSelection`解析，再发`setDecor`——这是「用OverlayResolver按选择解析」的落点。
    func testPatternMenuListsSlotsAndTogglingSendsSetDecor() {
        let config = makePatternConfig()
        var snap = snapshot()
        snap.balloons[0].decor = BalloonDecor(slots: [0], tints: [0], seed: 1)
        let c = controller(snap)
        c.overlayConfig = { _ in config }
        var sent: [WorldCommand] = []
        c.send = { sent.append(contentsOf: $0) }
        var capturedShape: BalloonShape?
        var capturedSelection: OverlaySelection?
        c.resolveDecorForSelection = { shape, selection in
            capturedShape = shape
            capturedSelection = selection
            return BalloonDecor(slots: [0, 1], tints: [0, 0], seed: 99)
        }

        let menu = c.build(for: 1)
        let sub = try! XCTUnwrap(menu.items.first { $0.title == "图案" }?.submenu)
        let front = try! XCTUnwrap(sub.items.first { $0.title == "胸前" })
        let back = try! XCTUnwrap(sub.items.first { $0.title == "背后" })
        XCTAssertEqual(front.state, .on, "decor里已有下标0，对应「胸前」")
        XCTAssertEqual(back.state, .off)

        back.target?.perform(back.action, with: back)
        guard case let .setDecor(id, decor)? = sent.last else { return XCTFail("应当发出setDecor，实际为\(sent)") }
        XCTAssertEqual(id, 1)
        XCTAssertEqual(capturedShape, .round)
        XCTAssertEqual(decor, BalloonDecor(slots: [0, 1], tints: [0, 0], seed: 1))
        XCTAssertEqual(capturedSelection, .fixed([config.slots[0].id, config.slots[1].id]),
                       "勾上「背后」之后两位都在，顺序跟配置里的叠加位顺序走")
    }

    /// 「随机换一组」按配置本身的`selection`重新解析，但不改变乳胶花纹；「无图案」不经解析器。
    func testPatternMenuRandomReshuffleAndNoPatternActions() {
        let config = makePatternConfig()
        let c = controller(snapshot())
        c.overlayConfig = { _ in config }
        var sent: [WorldCommand] = []
        c.send = { sent.append(contentsOf: $0) }
        var capturedSelection: OverlaySelection?
        let rerolled = BalloonDecor(slots: [1], tints: [0], seed: 42)
        c.resolveDecorForSelection = { _, selection in
            capturedSelection = selection
            return rerolled
        }

        let menu = c.build(for: 1)
        let sub = try! XCTUnwrap(menu.items.first { $0.title == "图案" }?.submenu)
        let random = try! XCTUnwrap(sub.items.first { $0.title == "随机换一组" })
        random.target?.perform(random.action, with: random)
        XCTAssertEqual(capturedSelection, config.selection, "「随机换一组」应沿用配置本身的生成策略")
        guard case let .setDecor(_, decor)? = sent.last else { return XCTFail("应当发出setDecor，实际为\(sent)") }
        XCTAssertEqual(decor, BalloonDecor(slots: rerolled.slots, tints: rerolled.tints, seed: 1))

        sent.removeAll()
        let none = try! XCTUnwrap(sub.items.first { $0.title == "无图案" })
        none.target?.perform(none.action, with: none)
        guard case let .setDecor(_, decor2)? = sent.last else { return XCTFail("应当发出setDecor，实际为\(sent)") }
        XCTAssertEqual(decor2, .none)
    }

    /// 菜单深度不超过现有层级（Q49，编排者定案「与颜色子菜单同级」）：与「更换颜色」一样，
    /// 子菜单里的叶子项不再挂下一级子菜单。
    func testPatternMenuDepthMatchesColorMenu() {
        let config = makePatternConfig()
        let c = controller(snapshot())
        c.overlayConfig = { _ in config }
        let menu = c.build(for: 1)
        let colorLeaves = try! XCTUnwrap(menu.items.first { $0.title == "更换颜色" }?.submenu).items
        XCTAssertTrue(colorLeaves.allSatisfy { $0.submenu == nil }, "颜色子菜单本身没有更深一级")
        let patternLeaves = try! XCTUnwrap(menu.items.first { $0.title == "图案" }?.submenu).items
        XCTAssertTrue(patternLeaves.allSatisfy { $0.submenu == nil }, "图案子菜单同样不该有更深一级")
    }
}

// MARK: - 释放所有资源期间的暂停项（P2 交付说明第 75 到 79 行）

extension MenuStructureTests {
    /// 已释放时没有运行时，暂停项不可用；没释放时照常可用。
    func testPauseItemIsUnavailableWhileResourcesAreReleased() {
        let running = MenuStructure.topLevelRuntimeItems(paused: false, released: false,
                                                         togglePause: {}, release: {}, startRendering: {})
        XCTAssertTrue(running[0].isEnabled)
        let released = MenuStructure.topLevelRuntimeItems(paused: false, released: true,
                                                          togglePause: {}, release: {}, startRendering: {})
        XCTAssertFalse(released[0].isEnabled, "释放期间点暂停不会生效")
    }
}
