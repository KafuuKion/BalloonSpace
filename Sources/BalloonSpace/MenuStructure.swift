import AppKit
import BalloonCore

/// 右键菜单与菜单栏共用的文案、结构与控件（需求方2026-09-18「四项菜单变更」，第12条追加改回原生）。
///
/// **为什么单独一个文件**：这四项里有三项要求「两处菜单长一样」，而这两处菜单本来是互不相识的
/// 两套代码——`ContextMenuController`发`WorldCommand`、`AppDelegate`用`@objc`选择器改设置。
/// 共用的是**结构与文案**，不是行为：同一个`layerMoveItem`在右键那边作用于选中的球、在菜单栏那边
/// 作用于全部球，两边各自把闭包接到自己的目标上。文案也集中在这里，改一处两处一起改，
/// 「颜色列表不一致」那类分头维护出来的偏差不会再发生。
///
/// **「父项可点」已弃用（需求方2026-09-18第12条定案）**：决策207 曾给「新增气球」「移动到前／后方」
/// 等父项装自绘`view`（`ClickableMenuItemView`，已删除），让点父项本身等价于二级第一项，
/// 图的是「不用展开二级也能直接触发」。需求方实机验收后认为**观感与原生差太多**（高亮区、右侧箭头
/// 都不一样），且做不到与原生像素级一致，**弃用整条自绘路线**：所有带二级菜单的父项一律回到
/// `submenuParent`——原生`NSMenuItem`挂`submenu`、不设`action`，点它只展开二级，
/// 等价动作固定放在二级菜单第一项（「随机气球」「随机颜色」「仅移动一次」）。
/// 这也顺带让决策213 那条「父项`isEnabled = false`会连坐二级菜单」的 AppKit 事实不再是问题：
/// 父项不再需要「灰但二级仍可用」这种自绘态，`isEnabled`只看有没有目标气球，与`canMoveOnce`无关。
enum MenuStructure {

    /// 2.0.0的气球内容物菜单暂不提供液体水；自定义气体仍随注册表显示。
    static var contentGasSpecies: [GasSpecies] { GasSpecies.selectable.filter { $0 != .liquidWater } }
    /// The verified future first-water path uses setNextGas + ordinary inflate.
    /// Replacing all existing contents via setGas is a different operation.
    static var nextContentSpecies: [GasSpecies] {
        return GasSpecies.selectable
    }


    static func gasMenuEntries(nextContents: Bool) -> [(species: GasSpecies, title: String)] {
        (nextContents ? nextContentSpecies : contentGasSpecies).map { ($0, L($0.displayName)) }
    }

    // MARK: - 批量项的逐球准入

    /// 菜单栏「气球操作」的批量项（全部充气一次、全部极限充气、全部启用自动充气）逐球用右键菜单的同一准入判断
    /// （`R141OwnedAppRuntime.productMenuReads(gating:)`）。运行时只拒被拒的那几只（液态水、共享水检查未通过），
    /// 其余照做，所以还有球可做时项保持可用、提示里写明跳过几只；一只都做不了时置灰并给理由。
    /// `permits`为空（没有气球）或全部准入时不改动该项。
    static func gateBulk(_ item: NSMenuItem, permits: [Bool], refusedTip: String) {
        let refused = permits.filter { !$0 }.count
        guard refused > 0 else { return }
        if refused == permits.count {
            item.isEnabled = false
            item.toolTip = refusedTip
        } else {
            item.toolTip = String(format: L("%d 只气球（液态水或共享水检查未通过）不支持此操作，将跳过"), refused)
        }
    }

    // MARK: - 文案

    /// 「移动到所有窗口后面／前面」的父项标题。菜单栏那边作用于全部气球，按`气球操作`子菜单
    /// 一贯的「全部…」措辞另起一条（同一子菜单里`全部充气一次`等都是这个口径）。
    /// 四条各自成键、不做字符串拼接：英日的语序与中文不同，拼出来的句子会是错的。
    static func moveTitle(_ layer: BalloonLayer, all: Bool) -> String {
        switch (layer, all) {
        case (.front, false): return L("移动到所有窗口前面")
        case (.front, true): return L("全部移动到所有窗口前面")
        case (_, false): return L("移动到所有窗口后面")
        case (_, true): return L("全部移动到所有窗口后面")
        }
    }
    /// 二级第一项：仅挪这一次，之后退避与返回逻辑照常（`WorldCommand.setLayer(sticky: false)`）。
    static var moveOnceTitle: String { L("仅移动一次") }
    /// 二级第二项：显式锁定在那一层（`sticky: true`，IF-6 原有语义）。
    static func keepTitle(_ layer: BalloonLayer) -> String {
        layer == .front ? L("保持在前方") : L("保持在后方")
    }
    /// 逐球（右键）或全局（菜单栏）的「禁用退避」勾选项。
    static var retreatDisabledTitle: String { L("禁用退避") }
    /// 菜单栏一级：进入节能`released`档（决策200 `teardownWorldForRelease`）。
    static var releaseAllResourcesTitle: String { L("释放所有资源") }
    /// 菜单栏一级：从`released`恢复（决策200 `reconfigureWorldAfterRelease`），仅已释放时可用。
    static var startRenderingTitle: String { L("启动渲染") }

    // MARK: - 「移动到所有窗口前面／后面」两级（需求第2、3项；2026-09-18第12条改回原生父项）

    /// 两级结构，**原生带二级菜单的普通项**（需求方2026-09-18第12条：自绘父项弃用，见文件顶注）。
    /// 二级第一项「仅移动一次」（`sticky: false`），第二项「保持在前／后方」＝显式锁定
    /// （`sticky: true`，勾选项）——已经在那一层时勾上，再点一次回普通层，
    /// 这是 IF-6（决策165）定下来的「既能看出当前在哪一层，也有路回去」，这里挪深了一级。
    ///
    /// `canMoveOnce`＝「这一下移过去能不能留住」（需求方2026-09-18定案，见`canMoveOnce(balloons:windows:)`）。
    /// 留不住时**只灰二级「仅移动一次」，父项与二级「保持在前／后方」都照常可用**——
    /// 决策213 那条「父项`isEnabled = false`会连坐二级菜单」的 AppKit 事实，在弃用自绘父项之后
    /// **不再是问题**：父项的`isEnabled`只看`enabled`（有没有目标气球），与`canMoveOnce`无关，
    /// 不需要再为了「父项灰、二级『保持』仍可用」这两条同时成立而发明自绘视图。
    static func layerMoveItem(layer: BalloonLayer, all: Bool, enabled: Bool, isCurrentLayer: Bool,
                              canMoveOnce: Bool = true,
                              once: @escaping () -> Void,
                              keep: @escaping (BalloonLayer) -> Void) -> NSMenuItem {
        let sub = NSMenu()
        sub.autoenablesItems = false
        sub.addItem(actionItem(moveOnceTitle, enabled: enabled && canMoveOnce, action: once))
        sub.addItem(actionItem(keepTitle(layer), enabled: enabled, checked: isCurrentLayer) {
            // 已经在那一层就回普通层，与 IF-6 原来的单级勾选同一套切换语义
            keep(isCurrentLayer ? .normal : layer)
        })
        return submenuParent(moveTitle(layer, all: all), submenu: sub, enabled: enabled)
    }

    /// 「仅移动一次」这一下能不能留住（需求方2026-09-18定案的置灰判据）。
    ///
    /// 父项直接点＝`setLayer(sticky: false)`，世界把它登记成`forceRetreat(manualOnce:)`，
    /// 返回判据是`RetreatStateMachine.observeManualMoveRelease`：**身上没有普通层窗口盖住**
    /// 就在同一帧归还，屏幕上看起来像点了没反应。于是这里提前问同一句话，答案是「留不住」就置灰。
    ///
    /// **判据本身不在这里**：调的是`RetreatStateMachine.canHoldManualMove`，
    /// 与`observeManualMoveRelease`是同一份代码、同一个门限（`PhysicsWorld.crushReleaseMaxOverlap`，
    /// 世界侧那个调用点传的就是它）。这里只负责两件本地的事：从快照顶点取包围盒、多选时怎么合成一个答案。
    ///
    /// **多选／全部：只要有一只留得住就可点**（需求方原文「所有选中／全部气球都没有窗口」才置灰）。
    /// 一条命令作用于整个选区，其中一只身上有窗口，这条命令对那一只就是有意义的。
    ///
    /// 包围盒由快照顶点算（`Float`），世界侧用的是`SoftBalloon.boundingBox`（同一批顶点的`Double`）；
    /// 差的是`Float`的舍入，比门限附近所需的分辨率小若干个数量级，不影响判断。
    static func canMoveOnce(balloons: [BalloonSnapshot], windows: [WindowObstacle],
                            maxOverlap: Double = PhysicsWorld.crushReleaseMaxOverlap) -> Bool {
        balloons.contains { b in
            guard let box = boundingBox(of: b) else { return false }
            return RetreatStateMachine.canHoldManualMove(windows: windows, boundingBox: box,
                                                         maxOverlap: maxOverlap)
        }
    }

    /// 快照顶点的轴对齐包围盒（与`SoftBalloon.boundingBox`同一个定义）。没有顶点时返回nil。
    static func boundingBox(of b: BalloonSnapshot) -> BoardRect? {
        guard let first = b.vertices.first else { return nil }
        var minX = Double(first.x), maxX = Double(first.x)
        var minY = Double(first.y), maxY = Double(first.y)
        for p in b.vertices.dropFirst() {
            minX = min(minX, Double(p.x)); maxX = max(maxX, Double(p.x))
            minY = min(minY, Double(p.y)); maxY = max(maxY, Double(p.y))
        }
        return BoardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    // MARK: - 菜单栏顶层的三项运行时开关（需求第4项）

    /// 「暂停／解除暂停」「释放所有资源」「启动渲染」。
    ///
    /// 结构与启用条件放在这里而不是`AppDelegate`里，是为了能在单元测试里按同一套条件核对，
    /// 不必去造一个会起线程、开表面的`AppDelegate`。
    /// - `released`＝世界已经被`teardownWorldForRelease()`丢弃。此时「释放所有资源」禁用并勾上
    ///   （让「现在是释放状态」在菜单上看得见），「启动渲染」才可用——需求原文「仅已释放时可用」；
    ///   暂停项不可用（没有运行时可暂停）。
    static func topLevelRuntimeItems(paused: Bool, released: Bool,
                                     togglePause: @escaping () -> Void,
                                     release: @escaping () -> Void,
                                     startRendering: @escaping () -> Void) -> [NSMenuItem] {
        [
            // 已释放时没有运行时，暂停没有作用对象：点了也不会生效，恢复后世界按存档里的暂停状态运行。
            actionItem(paused ? L("解除暂停") : L("暂停"), enabled: !released, action: togglePause),
            actionItem(releaseAllResourcesTitle, enabled: !released, checked: released, action: release),
            actionItem(startRenderingTitle, enabled: released, action: startRendering),
        ]
    }

    // MARK: - 小工具

    /// 把闭包包成菜单项能认的target/action。`representedObject`那一份是为了保住引用——
    /// `NSMenuItem.target`是弱引用，不另存一份的话闭包会在菜单还开着的时候就被释放。
    final class ActionBox: NSObject {
        private let body: () -> Void
        init(_ body: @escaping () -> Void) { self.body = body }
        @objc func fire(_ sender: Any?) { body() }
    }

    /// 普通的叶子项。
    static func actionItem(_ title: String, enabled: Bool, checked: Bool = false,
                           action: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(ActionBox.fire(_:)), keyEquivalent: "")
        let box = ActionBox(action)
        item.target = box
        item.representedObject = box
        item.state = checked ? .on : .off
        item.isEnabled = enabled
        return item
    }

    /// 带二级菜单的**原生**父项（需求第1、2、3项都要它；2026-09-18第12条改回原生，见文件顶注）。
    ///
    /// AppKit 的规矩：`NSMenuItem`一旦挂了`submenu`，它的`action`就不再被派发——点父项只会展开
    /// 二级菜单，高亮区与二级小三角完全是系统画的。父项本身**不带动作**：需要「点这一类等价于
    /// 随机/仅一次」的地方，把等价动作放在二级菜单第一项（`ContextMenuController`的
    /// 「随机气球」「随机颜色」、这里`layerMoveItem`的「仅移动一次」），而不是让父项本身可点。
    static func submenuParent(_ title: String, submenu: NSMenu, enabled: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = enabled
        item.submenu = submenu
        return item
    }
}
