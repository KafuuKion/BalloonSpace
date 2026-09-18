import AppKit
import BalloonCore

/// 右键菜单与菜单栏共用的文案、结构与控件（需求方2026-09-18「四项菜单变更」）。
///
/// **为什么单独一个文件**：这四项里有三项要求「两处菜单长一样」，而这两处菜单本来是互不相识的
/// 两套代码——`ContextMenuController`发`WorldCommand`、`AppDelegate`用`@objc`选择器改设置。
/// 共用的是**结构与文案**，不是行为：同一个`layerMoveItem`在右键那边作用于选中的球、在菜单栏那边
/// 作用于全部球，两边各自把闭包接到自己的目标上。文案也集中在这里，改一处两处一起改，
/// 「颜色列表不一致」那类分头维护出来的偏差不会再发生。
enum MenuStructure {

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

    // MARK: - 「移动到所有窗口前面／后面」两级（需求第2、3项）

    /// 两级结构：**父项可点＝仅单次移动**（`sticky: false`），二级「保持在前／后方」＝显式锁定
    /// （`sticky: true`）。二级那一项是勾选项——已经在那一层时勾上，再点一次回普通层，
    /// 这是 IF-6（决策165）定下来的「既能看出当前在哪一层，也有路回去」，本次只是把它挪深了一级。
    ///
    /// 二级第一项「仅移动一次」与父项是同一个动作。**故意重复**：父项可点是自绘视图撑起来的
    /// （见`ClickableMenuItemView`），万一在某台机器上的观感或命中不如预期，这一项是原生的退路。
    ///
    /// `canMoveOnce`＝「这一下移过去能不能留住」（需求方2026-09-18定案，见`canMoveOnce(balloons:windows:)`）。
    /// 留不住时**父项这一行与二级「仅移动一次」一起置灰，二级「保持在前／后方」照常可用**。
    /// 两项一起灰是因为它们是同一个动作：只灰父项、留着「原生退路」那一项，用户从那里点下去
    /// 照样当帧被归还，「看起来像没反应」这个缺陷就没修掉。
    ///
    /// **父项的`isEnabled`必须留在`true`**（实测，AppKit 行为，非本项目选择）：
    /// `NSMenuItem.isEnabled`的**读取**会连坐——父项为false时，它二级菜单里的项无论构造时设成什么，
    /// 读回来一律是false，二级菜单本身也打不开。于是「父项`isEnabled = false`」与
    /// 「二级『保持在前／后方』照常可用」这两条**在 AppKit 里不可能同时成立**。
    /// 需求方两条都提了，这里保住的是**能力**那一条：父项这一行由`ClickableMenuItemView`自绘，
    /// 传`actionEnabled: false`就已经是灰字、点了不派发（观感与真置灰一致），
    /// 而「保持在前／后方」——它与窗口有没有压着无关，是 IF-6 的显式摆放，本来就该一直能用——不受牵连。
    /// 若需求方坚持`isEnabled = false`那一条字面，代价是没有窗口时**够不到**「保持在前／后方」。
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
        return clickableParent(moveTitle(layer, all: all), submenu: sub, enabled: enabled,
                               actionEnabled: canMoveOnce, action: once)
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
    ///   （让「现在是释放状态」在菜单上看得见），「启动渲染」才可用——需求原文「仅已释放时可用」。
    static func topLevelRuntimeItems(paused: Bool, released: Bool,
                                     togglePause: @escaping () -> Void,
                                     release: @escaping () -> Void,
                                     startRendering: @escaping () -> Void) -> [NSMenuItem] {
        [
            actionItem(paused ? L("解除暂停") : L("暂停"), enabled: true, action: togglePause),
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

    /// **父项可点**的带二级菜单项（需求第1、2、3项都要它）。
    ///
    /// AppKit 的规矩：`NSMenuItem`一旦挂了`submenu`，它的`action`就不再被派发——点父项只会展开
    /// 二级菜单。要做出「点父项也生效」的原生观感，只能把这一行的绘制与命中整个接管过来：
    /// 给它一个自定义`view`，在`mouseUp`里先`cancelTracking()`收菜单、再派发`action`
    /// （见`ClickableMenuItemView`）。`view`会把系统画的那一行连同小三角一起替换掉，
    /// 所以三角与高亮都要自己画。
    ///
    /// `target`/`action`仍然照常设上：AppKit不会用它，但自绘视图与单元测试都经由它派发，
    /// 于是「点父项」在测试里与点任何一个普通项写法完全一样。
    ///
    /// **两个开关是两件事，不能合并**（实测，见`layerMoveItem`）：
    /// - `enabled`＝这一行整体可不可用，写进`item.isEnabled`。**它会连坐二级菜单**：
    ///   AppKit 的`NSMenuItem.isEnabled`读取时会看父项，父项为false时二级项无论怎么设都读回false，
    ///   二级菜单也打不开。
    /// - `actionEnabled`＝父项**这个动作**可不可用，只作用于自绘视图（灰字、点了不派发）。
    ///   要「父项看着灰、二级仍然能用」时传它。默认跟随`enabled`。
    static func clickableParent(_ title: String, submenu: NSMenu, enabled: Bool,
                                actionEnabled: Bool? = nil,
                                action: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(ActionBox.fire(_:)), keyEquivalent: "")
        let box = ActionBox(action)
        item.target = box
        item.representedObject = box
        item.isEnabled = enabled
        item.submenu = submenu
        item.view = ClickableMenuItemView(title: title, enabled: enabled && (actionEnabled ?? enabled))
        return item
    }
}

/// 「父项可点」那一行的自绘视图（见`MenuStructure.clickableParent`的注释）。
///
/// 只画三样东西：高亮底、标题、二级菜单的小三角。字体用`NSFont.menuFont`、左边距用系统菜单
/// 有勾选列时的21 pt、高亮用`selectedContentBackgroundColor`画圆角条——这几个值就是「原生观感」
/// 的全部，与 macOS 11 起菜单项高亮的画法一致。**没有实机截图验证**（本轨不开窗口）。
final class ClickableMenuItemView: NSView {
    /// 文字左边距：系统在有勾选列的菜单里就是这个缩进，与同一菜单里的普通项对齐。
    static let titleInset: CGFloat = 21
    /// 右侧留给二级菜单小三角的宽度。
    static let arrowInset: CGFloat = 18
    static let rowHeight: CGFloat = 22

    private let titleText: String
    /// 这一行的**动作**可不可用。与`NSMenuItem.isEnabled`分开（见`MenuStructure.clickableParent`）：
    /// 父项的`isEnabled`会连坐二级菜单，所以「父项置灰、二级仍可用」只能靠这一个标志。
    /// 灰字与「点了不派发」都看它；置灰的核对也看它（`isEnabled`那边读不出父项自己的状态）。
    let isActionEnabled: Bool
    /// 鼠标是否在这一行上。view-based 菜单项的高亮不会自动重绘，靠追踪区自己记。
    private var hovered = false

    init(title: String, enabled: Bool) {
        titleText = title
        isActionEnabled = enabled
        let width = ClickableMenuItemView.titleInset + title.size(withAttributes: [.font: ClickableMenuItemView.font]).width
            + ClickableMenuItemView.arrowInset + 8
        super.init(frame: NSRect(x: 0, y: 0, width: ceil(width), height: ClickableMenuItemView.rowHeight))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:)未使用") }

    private static var font: NSFont { NSFont.menuFont(ofSize: 0) }

    override var intrinsicContentSize: NSSize { frame.size }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
    }

    /// 菜单弹出时这一行要能直接接第一下点击（菜单本身不是key窗口）。
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseUp(with event: NSEvent) {
        guard isActionEnabled else { return }
        fire()
    }

    /// 派发父项自己的动作。单元测试也走这一条（没有真实鼠标事件）。
    ///
    /// **先收菜单再派发**：`cancelTracking()`之后AppKit不会再去展开这一项的二级菜单，
    /// 观感与点一个普通菜单项一样；顺序反过来的话世界命令会在菜单还开着的时候生效，
    /// 而右键菜单关闭时才放开抓取（需求4.1.1），中间那一段状态是不该被看见的。
    ///
    /// 灰掉的那一行在这里也挡一道：这是父项动作的**唯一**派发点（AppKit 不会自己派发挂了
    /// 二级菜单的项），挡在这里就不会有「看着灰、点了却有反应」的路径漏出去。
    func fire() {
        guard isActionEnabled else { return }
        guard let item = enclosingMenuItem else { return }
        item.menu?.cancelTracking()
        guard let action = item.action else { return }
        _ = item.target?.perform(action, with: item)
    }

    override func draw(_ dirtyRect: NSRect) {
        let highlighted = isActionEnabled && (hovered || enclosingMenuItem?.isHighlighted == true)
        if highlighted {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 1), xRadius: 4, yRadius: 4).fill()
        }
        let color: NSColor = !isActionEnabled ? .disabledControlTextColor
            : (highlighted ? .selectedMenuItemTextColor : .labelColor)
        let attrs: [NSAttributedString.Key: Any] = [.font: ClickableMenuItemView.font, .foregroundColor: color]
        let size = titleText.size(withAttributes: attrs)
        titleText.draw(at: NSPoint(x: ClickableMenuItemView.titleInset,
                                   y: (bounds.height - size.height) / 2), withAttributes: attrs)
        drawSubmenuArrow(color: color)
    }

    /// 二级菜单的小三角。系统那一个是模板图，尺寸随字号走；这里按同样的观感手画一个等腰三角。
    private func drawSubmenuArrow(color: NSColor) {
        let x = bounds.maxX - 13
        let midY = bounds.midY
        let half: CGFloat = 4
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x, y: midY - half))
        path.line(to: NSPoint(x: x + 4.5, y: midY))
        path.line(to: NSPoint(x: x, y: midY + half))
        path.close()
        color.setFill()
        path.fill()
    }
}
