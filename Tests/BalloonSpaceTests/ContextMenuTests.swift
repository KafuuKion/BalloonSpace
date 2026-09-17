import XCTest
import AppKit
import BalloonCore
@testable import BalloonSpace

/// 右键菜单逐项核对需求4.1.3（名称、顺序、启用状态与二级菜单）。
final class ContextMenuTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Localization.current = .zh
    }

    fileprivate func snapshot(autoInflating: Bool = false, tied: Bool = true, paused: Bool = false,
                              selected: Int = 1, connected: Bool = false,
                              layer: BalloonLayer = .normal) -> WorldSnapshot {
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
                dominantSpecies: .air, centroid: p))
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

    fileprivate func controller(_ snap: WorldSnapshot) -> ContextMenuController {
        let c = ContextMenuController()
        c.snapshot = { snap }
        c.shapes = { [.round, .heart] }
        c.colors = { ColorPreset.defaults.map { $0.balloonColor } }
        c.maxBalloonCount = { 20 }
        return c
    }

    /// 需求4.1.3的全部条目，顺序一致。
    func testMenuItemsMatchRequirement() {
        let menu = controller(snapshot()).build(for: 1)
        let titles = menu.items.map { $0.isSeparatorItem ? "—" : $0.title }
        XCTAssertEqual(titles, [
            "贴住", "连接", "你们永远在一起吧", "解除全部连接", "—",
            // 手动摆放层级自成一组（IF-6，决策165）
            "移动到所有窗口后面", "移动到所有窗口前面", "—",
            "充气", "极限充气", "标准充气", "放气", "完全放气", "—",
            "解开气嘴", "更换气体", "更换充气气体", "启用自动充气", "更换颜色", "—",
            "新增气球", "移除气球", "—", "暂停"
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

    /// 决策150：多选时「连接」直接把右键点中的那一只连向其余选中的球，不进拾取模式；
    /// 未多选时仍走原来的「点下一个目标」拾取流程。
    func testConnectFansOutToTheWholeSelection() throws {
        var sent: [WorldCommand] = []
        var picked: [BalloonID] = []
        let multi = controller(snapshot(selected: 3))
        multi.send = { sent.append(contentsOf: $0) }
        multi.beginConnectPicking = { picked.append($0) }
        let item = try XCTUnwrap(multi.build(for: 1).items.first { $0.title == "连接" })
        _ = item.target?.perform(item.action, with: item)
        XCTAssertTrue(picked.isEmpty, "多选时不该进拾取模式")
        let pairs: [(BalloonID, BalloonID)] = sent.compactMap {
            if case let .connect(a, b) = $0 { return (a, b) } else { return nil }
        }
        XCTAssertEqual(pairs.count, 2)
        XCTAssertTrue(pairs.allSatisfy { $0.0 == 1 }, "都从右键点中的那一只发出")
        XCTAssertEqual(Set(pairs.map { $0.1 }), [2, 3])

        sent.removeAll()
        let single = controller(snapshot(selected: 1))
        single.send = { sent.append(contentsOf: $0) }
        single.beginConnectPicking = { picked.append($0) }
        let one = try XCTUnwrap(single.build(for: 1).items.first { $0.title == "连接" })
        _ = one.target?.perform(one.action, with: one)
        XCTAssertEqual(picked, [1], "未多选时进拾取模式")
        XCTAssertTrue(sent.isEmpty)
    }

    /// 二级菜单：气体五项、颜色为配置里的全部加自定颜色、新增气球为数量加颜色加形状。
    func testSubmenus() {
        let menu = controller(snapshot()).build(for: 1)
        let gas = menu.items.first { $0.title == "更换气体" }?.submenu
        XCTAssertEqual(gas?.items.count, GasSpecies.selectable.count)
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

// MARK: - 手动摆放层级（IF-6，决策165）

extension ContextMenuTests {
    /// 做成勾选项：显示当前在哪一层，再点一次已勾选的那项就回到普通层。
    func testLayerItemsAreCheckableAndToggleBackToNormal() {
        var sent: [WorldCommand] = []
        var snap = snapshot()
        let c = controller(snap)
        c.send = { sent.append(contentsOf: $0) }

        // 普通层：两项都不勾选
        var menu = c.build(for: 1)
        func item(_ title: String, _ m: NSMenu) -> NSMenuItem? { m.items.first { $0.title == title } }
        XCTAssertEqual(item("移动到所有窗口后面", menu)?.state, .off)
        XCTAssertEqual(item("移动到所有窗口前面", menu)?.state, .off)

        item("移动到所有窗口后面", menu)?.target?.perform(item("移动到所有窗口后面", menu)?.action,
                                                          with: item("移动到所有窗口后面", menu))
        guard case let .setLayer(ids, layer)? = sent.last else { return XCTFail("没发出setLayer") }
        XCTAssertEqual(ids, [1])
        XCTAssertEqual(layer, .behind)

        // 已经在后方层：那一项勾上，再点一次应当回到普通层
        snap = snapshot(layer: .behind)
        let c2 = controller(snap)
        sent.removeAll()
        c2.send = { sent.append(contentsOf: $0) }
        menu = c2.build(for: 1)
        XCTAssertEqual(item("移动到所有窗口后面", menu)?.state, .on, "当前在后方层，该项要勾上")
        XCTAssertEqual(item("移动到所有窗口前面", menu)?.state, .off)
        item("移动到所有窗口后面", menu)?.target?.perform(item("移动到所有窗口后面", menu)?.action,
                                                          with: item("移动到所有窗口后面", menu))
        guard case let .setLayer(_, back)? = sent.last else { return XCTFail("没发出setLayer") }
        XCTAssertEqual(back, .normal, "再点一次已勾选的那项要回到普通层")
    }

    /// 决策182：右键不再发`grabBegin`把已退避的球提到`.front`，所以菜单读到的快照层级
    /// 就是真实层级——已退避（`.behind`）的球，菜单里「后面」勾上、「前面」不勾。
    /// 在决策182之前，`InputRouter`的右键分支会先发`grabBegin`把它提到`.front`，
    /// 于是这里会错误地看到「前面」勾上——这正是需求方被误导的那一条。
    func testRetreatedBalloonMenuReflectsTrueLayerAfterDecision182() {
        let snap = snapshot(layer: .behind)
        let c = controller(snap)
        let menu = c.build(for: 1)
        func item(_ title: String) -> NSMenuItem? { menu.items.first { $0.title == title } }
        XCTAssertEqual(item("移动到所有窗口后面")?.state, .on, "真实层级是.behind，该项要勾上")
        XCTAssertEqual(item("移动到所有窗口前面")?.state, .off, "不该被误显示为在前面")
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
