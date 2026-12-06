import AppKit
import BalloonCore

/// 右键菜单（P4，需求4.1.3逐项）。菜单只发`WorldCommand`，不直接改世界状态。
/// 启用状态按快照判断（是否已贴住、是否在自动充气、有无连接、是否暂停、气嘴是否打结）。
final class ContextMenuController: NSObject {
    /// 发命令给世界。
    var send: ([WorldCommand]) -> Void = { _ in }
    /// A utility must retain a settings entry when its system menu bar item is unavailable.
    var openSettings: (() -> Void)?
    /// 最新快照。
    var snapshot: () -> WorldSnapshot? = { nil }
    /// Defaults preserve the ordinary product; candidates can consult their actual command route.
    var permitsCommand: (WorldCommand) -> Bool = { _ in true }
    var pauseState: (() -> Bool)?
    var readSubmittedAutoInflate: (BalloonID) -> Bool? = { _ in nil }
    var readSubmittedSizeMultiplier: (BalloonID) -> Double? = { _ in nil }
    var setPaused: ((Bool) -> Void)?
    /// 当前设置（颜色预设、最大气球数、可用形状）。
    var colors: () -> [BalloonColor] = { BalloonColor.presets }
    var gasEntries: (Bool) -> [(species: GasSpecies, title: String)] = {
        MenuStructure.gasMenuEntries(nextContents: $0)
    }
    var shapes: () -> [BalloonShape] = { [] }
    var shapeName: (BalloonShape) -> String = { $0.displayName }
    var maxBalloonCount: () -> Int = { 20 }
    /// 打开取色器为气球换色。
    var pickCustomColor: (BalloonID) -> Void = { _ in }
    /// 出生解析（图案批次5，接到`performAdd`）：按这一类气球的图案配置解析出叠加位与颜色选择，
    /// 没配置时退回`.none`，与`AppDelegate.resolveOverlayDecor`同一份`OverlayResolver`调用，
    /// 只是经由闭包传进来——本类本身不持有设置或应用层的随机源。
    var resolveDecor: (BalloonShape) -> BalloonDecor = { _ in .none }
    /// 已有气球「图案」子菜单用（图案批次6）：这一类气球的图案配置，据此列出叠加位与勾选状态。
    /// 与`resolveDecor`一样经闭包注入，本类不持有`AppSettings`。
    var overlayConfig: (BalloonShape) -> ShapeOverlayConfig? = { _ in nil }
    var readSubmittedDecor: (BalloonID) -> BalloonDecor? = { _ in nil }
    var readSubmittedRetreatDisabled: ([BalloonID]) -> Bool? = { _ in nil }
    /// 已有气球「更换图案」（IF-8）：把这一类气球的配置换成给定的`selection`后解析一次——
    /// 右键菜单里勾选/取消某一位时传`.fixed(ids)`，「随机换一组」传配置本身的`selection`。
    /// 与`resolveDecor`分开是因为出生解析用配置自带的选择策略，这里要按用户当场的操作临时覆盖它；
    /// 两者最终都调同一份`OverlayResolver.resolve`与应用层随机源（`AppDelegate.resolveOverlayDecor(shape:selection:)`）。
    var resolveDecorForSelection: (BalloonShape, OverlaySelection) -> BalloonDecor = { _, _ in .none }
    /// 最新的窗口表（`WindowTracker`采到的那一份，`AppDelegate.latestObstacles.windows`）。
    /// 「仅移动一次」的置灰判据要用它（见`MenuStructure.canMoveOnce`）。与`snapshot`一样经闭包注入：
    /// 本类不持有`WindowTracker`，也不该自己去采窗口——菜单只消费别人采好的那一份。
    var windows: () -> [WindowObstacle] = { [] }
    /// Runtime owner of connection IDs; never persisted or fed into physics determinism.
    var connectionScope: () -> AnyObject? = { nil }
    /// Production supplies a single locked read; standalone callers may retain the older separate readers.
    var connectionState: (() -> ConnectionInteractionState)?
    var sendScopedConnectionCommand: ((WorldCommand, AnyObject) -> Void)?
    /// Install only when the backend supports validated atomic replacement, never disconnect followed by connect.
    var reconnectConnection: ((ConnectionReconnectRequest) -> Void)?

    /// The World owner's admitted state, read once when a menu is built.
    struct MenuReads {
        var paused: Bool
        var maxBalloonCount: Int
        var permits: (WorldCommand) -> Bool?
        var autoInflate: (BalloonID) -> Bool?
        var sizeMultiplier: (BalloonID) -> Double?
        var decor: (BalloonID) -> BalloonDecor?
        var retreatDisabled: ([BalloonID]) -> Bool?
    }
    /// Optional single read for every gate and value `build` needs; nil keeps the separate readers.
    var readMenuState: (([WorldCommand]) -> MenuReads?)?
    private var buildReads: MenuReads?
    private var builtMaxBalloonCount: Int?
    // Build-time values: the menu's single read when present, otherwise the separate readers.
    private func builtAutoInflate(_ id: BalloonID) -> Bool? { buildReads.map { $0.autoInflate(id) } ?? readSubmittedAutoInflate(id) }
    private func builtSizeMultiplier(_ id: BalloonID) -> Double? { buildReads.map { $0.sizeMultiplier(id) } ?? readSubmittedSizeMultiplier(id) }
    private func builtDecor(_ id: BalloonID) -> BalloonDecor? { buildReads.map { $0.decor(id) } ?? readSubmittedDecor(id) }
    private func builtRetreatDisabled(_ ids: [BalloonID]) -> Bool? { buildReads.map { $0.retreatDisabled(ids) } ?? readSubmittedRetreatDisabled(ids) }

    /// 「新增气球」二级菜单里暂存的数量与颜色勾选（点形状那一行才真正新增，需求4.1.3）。
    private var addCount = 1
    private var addCountLimit: Int { max(1, builtMaxBalloonCount ?? maxBalloonCount()) }

    /// `clickWorldPoint`: where the user right-clicked on balloon `id`, in world metres; nil when the
    /// menu was not opened on that balloon (box selection, scripted menu).
    func show(for id: BalloonID?, selection: [BalloonID], at screenPoint: NSPoint, clickWorldPoint: Vector2? = nil,
              onClose: @escaping () -> Void) {
        present(build(for: id, selection: selection, clickWorldPoint: clickWorldPoint), at: screenPoint, onClose: onClose)
    }

    /// Where Pin holds the balloon (Q23: at the touch point, rotation free). The clicked point is
    /// carried with the body from the pose the menu was built on (`built`) to its pose when Pin is
    /// chosen (`current`): physics keeps running while the menu is open (decision 182), and the stale
    /// world point would pick membrane the user did not click. Without a click point it is the area
    /// centroid; never the vertex mean, which a densely sampled neck pulls down to the knot.
    static func pinPoint(click: Vector2?, built: BalloonSnapshot, current: BalloonSnapshot) -> Vector2 {
        func v(_ p: SIMD2<Float>) -> Vector2 { Vector2(x: Double(p.x), y: Double(p.y)) }
        guard let click else { return v(current.areaCentroid) }
        let a = built.vertices, b = current.vertices
        guard a.count == b.count, !a.isEmpty else {
            return click + (v(current.areaCentroid) - v(built.areaCentroid))
        }
        // Best rigid fit of the outline (2-D Kabsch); the vertex means are only fit references here.
        var ma = Vector2.zero, mb = Vector2.zero
        for i in a.indices { ma += v(a[i]); mb += v(b[i]) }
        ma = ma * (1.0 / Double(a.count)); mb = mb * (1.0 / Double(b.count))
        var dot = 0.0, cross = 0.0
        for i in a.indices {
            let p = v(a[i]) - ma, q = v(b[i]) - mb
            dot += p.x * q.x + p.y * q.y; cross += p.x * q.y - p.y * q.x
        }
        let angle = (dot == 0 && cross == 0) ? 0 : atan2(cross, dot)
        let r = click - ma, c = cos(angle), s = sin(angle)
        return mb + Vector2(x: c * r.x - s * r.y, y: s * r.x + c * r.y)
    }

    private var trackingMenus: [NSMenu] = []

    func endTrackingForWorldReplacement() {
        // A replacement may reuse numeric balloon IDs. Do not leave a menu
        // built for the previous World tracking in AppKit's nested event loop.
        for menu in trackingMenus.reversed() { menu.cancelTracking() }
    }

    private func present(_ menu: NSMenu, at screenPoint: NSPoint, onClose: @escaping () -> Void) {
        // popUp returns when this menu stops tracking. Keep its own callback even
        // if tracking reenters and another menu is presented before it returns.
        trackingMenus.append(menu)
        menu.popUp(positioning: nil, at: screenPoint, in: nil)
        trackingMenus.removeAll { $0 === menu }
        DispatchQueue.main.async { onClose() }
    }

    // MARK: - 构建

    func showConnection(_ connection: ConnectionSnapshot, scope: AnyObject?, at screenPoint: NSPoint,
                        worldPoint: Vector2? = nil, endpointTolerance: Double? = nil,
                        onClose: @escaping () -> Void) {
        let menu = buildConnection(for: connection, scope: scope, worldPoint: worldPoint, endpointTolerance: endpointTolerance)
        present(menu, at: screenPoint, onClose: onClose)
    }

    func buildConnection(for connection: ConnectionSnapshot, scope: AnyObject?, worldPoint: Vector2? = nil,
                         endpointTolerance: Double? = nil) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func stillExists(_ controller: ContextMenuController) -> Bool {
            let state = controller.connectionState?() ?? ConnectionInteractionState(
                snapshot: controller.snapshot(), scope: controller.connectionScope())
            guard let scope, let currentScope = state.scope, scope === currentScope,
                  let id = connection.id else { return false }
            return state.snapshot?.connections.contains {
                $0.id == id && $0.kind == connection.kind && $0.balloonA == connection.balloonA
                    && $0.balloonB == connection.balloonB && $0.windowID == connection.windowID && $0.isActive
            } ?? false
        }
        add(menu, L("断开连接"), enabled: stillExists(self)) { [weak self] in
            guard let self, stillExists(self), let id = connection.id, let scope else { return }
            let command = WorldCommand.disconnectConnection(id: id)
            if let scopedSend = self.sendScopedConnectionCommand { scopedSend(command, scope) }
            else { self.send([command]) }
        }
        if let worldPoint, let endpointTolerance,
           ConnectionInteractionRequest.isWindowEndpoint(connection, point: worldPoint, tolerance: endpointTolerance) {
            func target(_ controller: ContextMenuController) -> (Int, WindowEdgeAnchor)? {
                let state = controller.connectionState?() ?? .init(snapshot: controller.snapshot(), scope: controller.connectionScope())
                guard let snapshot = state.snapshot,
                      let balloon = snapshot.balloons.first(where: { $0.id == connection.balloonA }) else { return nil }
                return Self.frontmostWindowEdge(for: balloon, windows: controller.windows(),
                                                committedWindowIDs: snapshot.connectionWindowIDs)
            }
            add(menu, L("重新连接到最上层窗口"), enabled: stillExists(self) && reconnectConnection != nil && target(self) != nil) { [weak self] in
                guard let self, stillExists(self), let scope, let reconnect = self.reconnectConnection,
                      let (windowID, anchor) = target(self) else { return }
                reconnect(.init(connection: connection, scope: scope, windowID: windowID, anchor: anchor))
            }
            if target(self) == nil { menu.items.last?.toolTip = L("没有可连接的窗口") }
        }
        return menu
    }

    private static func frontmostWindowEdge(for balloon: BalloonSnapshot, windows: [WindowObstacle],
                                            committedWindowIDs: [Int]?) -> (Int, WindowEdgeAnchor)? {
        let nozzle = Vector2(x: Double(balloon.nozzle.base.x), y: Double(balloon.nozzle.base.y))
        let committed = committedWindowIDs.map { Set($0) }
        for window in windows where !window.blocksAllBalloonLayers && committed?.contains(window.id) != false {
            if let anchor = WindowEdgeAnchor.nearest(to: nozzle, in: window.frame) {
                return (window.id, anchor)
            }
        }
        return nil
    }

    func build(for id: BalloonID?, selection: [BalloonID]? = nil, clickWorldPoint: Vector2? = nil) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let snap = snapshot()
        let b = snap?.balloons.first { $0.id == id }
        let hasBalloon = b != nil
        // The router supplies the selection from this gesture before the asynchronous world command completes.
        // Direct callers retain the same right-click rule: an unselected target replaces the previous selection.
        let snapshotSelection = snap?.balloons.filter { $0.isSelected }.map { $0.id } ?? []
        let requested = selection ?? (id.map { snapshotSelection.contains($0) ? snapshotSelection : [$0] } ?? [])
        let validIDs = Set(snap?.balloons.map { $0.id } ?? [])
        var seen: Set<BalloonID> = []
        let selectedIDs = requested.filter { validIDs.contains($0) && seen.insert($0).inserted }
        let trackedWindows = windows()

        // Every gated command of this menu, so its owner can answer them all in one read.
        let pinCommand = b.map { WorldCommand.pin(id: $0.id, worldPoint: Self.pinPoint(click: clickWorldPoint, built: $0, current: $0)) }
        // WindowTracker preserves the filtered system front-to-back order. The Dock is not a connection target.
        let windowConnection = selectedIDs.count == 1 ? snap?.balloons.first { $0.id == selectedIDs[0] }.flatMap {
            Self.frontmostWindowEdge(for: $0, windows: trackedWindows, committedWindowIDs: snap?.connectionWindowIDs)
        } : nil
        let windowConnectionCommand = windowConnection.map {
            WorldCommand.connectToWindowEdge(id: selectedIDs[0], windowID: $0.0, anchor: $0.1)
        }
        let pairCommand = selectedIDs.count == 2 ? ConnectionInteractionRequest.connectPair(selectedIDs, in: snap) : nil
        // 多选时覆盖选区内**所有**气球的**所有**连接（需求方2026-09-16「解除全部连接」）；
        // 未多选时退回右键点中的那一只。目标在建菜单时定下，保证「能点」与「点了解除谁」一致
        let targets = Set(selectedIDs.isEmpty ? (b.map { [$0.id] } ?? []) : selectedIDs).sorted()
        let gated: [WorldCommand?] = [pinCommand, windowConnectionCommand, pairCommand,
            .bindForever(ids: selectedIDs), .disconnect(ids: targets, kinds: .all),
            b.map { .inflate(id: $0.id, mode: .toMax, cursor: nil) },
            b.map { .inflate(id: $0.id, mode: .once, cursor: nil) },
            b.map { .inflate(id: $0.id, mode: .toStandard, cursor: nil) },
            b.map { .autoInflate(id: $0.id, on: true) },
            b.map { .unpin(id: $0.id) },
            b.map { .setNeckSoftnessOverride(id: $0.id, value: nil) },
            b.map { .setSizeMultiplier(id: $0.id, value: $0.sizeMultiplier) }]
        buildReads = readMenuState?(gated.compactMap { $0 })
        builtMaxBalloonCount = buildReads?.maxBalloonCount
        defer { buildReads = nil }

        if let pinned = b, pinned.isPinned {
            add(menu, L("取消贴住"), enabled: true, requires: .unpin(id: pinned.id)) { [weak self] in
                self?.send([.unpin(id: pinned.id)])
            }
        } else {
        add(menu, L("贴住"), enabled: hasBalloon, requires: pinCommand) { [weak self] in
            guard let built = b, let self else { return }
            let current = self.snapshot()?.balloons.first { $0.id == built.id } ?? built
            self.send([.pin(id: built.id, worldPoint: Self.pinPoint(click: clickWorldPoint, built: built, current: current))])
        }
        }
        switch selectedIDs.count {
        case 1:
            let connection = windowConnection
            add(menu, L("连接到最上层窗口"), enabled: connection != nil, requires: windowConnectionCommand) { [weak self] in
                guard let self, let current = self.snapshot(),
                      let source = current.balloons.first(where: { $0.id == selectedIDs[0] }),
                      let (windowID, anchor) = Self.frontmostWindowEdge(for: source, windows: self.windows(),
                                                                     committedWindowIDs: current.connectionWindowIDs) else { return }
                self.send([.connectToWindowEdge(id: source.id, windowID: windowID, anchor: anchor)])
            }
            if connection == nil { menu.items.last?.toolTip = L("没有可连接的窗口") }
        case 2:
            let command = pairCommand
            add(menu, L("连接已选2只气球"), enabled: command != nil, requires: command) { [weak self] in
                guard let self, let command = ConnectionInteractionRequest.connectPair(selectedIDs, in: self.snapshot()) else { return }
                self.send([command])
            }
        case 3...:
            add(menu, L("气球之间仅支持两两连接"), enabled: false) {}
        default:
            add(menu, L("连接到最上层窗口"), enabled: false) {}
        }
        add(menu, L("你们永远在一起吧"), enabled: selectedIDs.count > 1, requires: .bindForever(ids: selectedIDs)) { [weak self] in
            self?.send([.bindForever(ids: selectedIDs)])
        }
        let touched = Set(targets)
        let connected = snap?.connections.contains { c in
            touched.contains(c.balloonA) || (c.balloonB.map { touched.contains($0) } ?? false)
        } ?? false
        let shared = snap?.sharedNozzleNodes.contains { $0.members.contains { touched.contains($0) } } ?? false
        add(menu, L("解除全部连接"), enabled: connected || shared, requires: .disconnect(ids: targets, kinds: .all)) { [weak self] in
            guard !targets.isEmpty else { return }
            self?.send([.disconnect(ids: targets, kinds: .all)])
        }
        menu.addItem(.separator())

        // Multi-selection toggles all selected balloons; an owned paused World
        // may still have an admitted change waiting for its next step.
        let retreatTargets = selectedIDs
        let allRetreatDisabled = builtRetreatDisabled(retreatTargets) ??
            (!retreatTargets.isEmpty && retreatTargets.allSatisfy { id in
                snap?.balloons.first { $0.id == id }?.retreatDisabled == true
            })
        add(menu, MenuStructure.retreatDisabledTitle, enabled: hasBalloon, checked: allRetreatDisabled) { [weak self] in
            self?.send(retreatTargets.map { .setRetreatDisabled(id: $0, disabled: !allRetreatDisabled) })
        }

        // 手动摆放层级（IF-6，需求方2026-09-17；2026-09-18改成两级，同日第12条改回原生父项）。
        // 父项回到原生带二级菜单的普通项；二级第一项「仅移动一次」（挪一次，之后退避与返回逻辑照常）；
        // 二级第二项「保持在前／后方」＝显式锁定，也就是 IF-6 原来那个勾选项——
        // 全部显式锁定在那一层时才勾上，再点一次回普通层。
        //
        // 选中的球身上都没有窗口时**二级「仅移动一次」置灰**（需求方2026-09-18定案）：那一下会被
        // 同一帧归还，点了看起来像没反应。判据与世界侧的返回判据同源，见`MenuStructure.canMoveOnce`。
        // 与层级无关（前后两条问的是同一句「身上有没有普通层窗口」），所以只算一次。
        // 父项本身不受这条置灰影响（`enabled`只看有没有目标气球），决策213 那条 AppKit 连坐
        // 因此不再需要绕：父项`isEnabled`与二级「仅移动一次」的`isEnabled`各自独立设置即可。
        let moveTargets = selectedIDs.compactMap { id in snap?.balloons.first { $0.id == id } }
        let canMoveOnce = MenuStructure.canMoveOnce(balloons: moveTargets, windows: trackedWindows)
        for layer in [BalloonLayer.behind, .front] {
            let ids = selectedIDs
            let allKept = !moveTargets.isEmpty && moveTargets.allSatisfy {
                $0.layer == layer && $0.layerIsExplicit
            }
            menu.addItem(MenuStructure.layerMoveItem(
                layer: layer, all: false, enabled: hasBalloon, isCurrentLayer: allKept,
                canMoveOnce: canMoveOnce,
                once: { [weak self] in self?.send([.setLayer(ids: ids, layer: layer, sticky: false)]) },
                keep: { [weak self] target in self?.send([.setLayer(ids: ids, layer: target, sticky: true)]) }))
        }
        menu.addItem(.separator())

        add(menu, L("充气"), enabled: hasBalloon,
            requires: b.map { .inflate(id: $0.id, mode: .once, cursor: nil) }, refusedTip: Self.waterRefusedTip) { [weak self] in
            guard let id = b?.id else { return }
            self?.send([.inflate(id: id, mode: .once, cursor: nil)])
        }
        add(menu, L("极限充气"), enabled: hasBalloon,
            requires: b.map { .inflate(id: $0.id, mode: .toMax, cursor: nil) },
            refusedTip: Self.toMaxRefusedTip) { [weak self] in
            guard let id = b?.id else { return }
            self?.send([.inflate(id: id, mode: .toMax, cursor: nil)])
        }
        add(menu, L("标准充气"), enabled: hasBalloon,
            requires: b.map { .inflate(id: $0.id, mode: .toStandard, cursor: nil) }, refusedTip: Self.waterRefusedTip) { [weak self] in
            guard let id = b?.id else { return }
            self?.send([.inflate(id: id, mode: .toStandard, cursor: nil)])
        }
        add(menu, L("放气"), enabled: hasBalloon) { [weak self] in
            guard let id = b?.id else { return }
            self?.send([.inflate(id: id, mode: .deflateOnce, cursor: nil)])
        }
        // Both labels follow admitted pump edits, including while the World is paused.
        let auto = b.map { builtAutoInflate($0.id) ?? $0.isAutoInflating } ?? false
        add(menu, L("完全放气"), enabled: hasBalloon && !auto) { [weak self] in
            guard let id = b?.id else { return }
            self?.send([.inflate(id: id, mode: .toEmpty, cursor: nil)])
        }
        menu.addItem(.separator())

        let tied = b?.nozzle.isTied ?? true
        add(menu, tied ? L("解开气嘴") : L("气嘴打结"), enabled: hasBalloon) { [weak self] in
            guard let id = b?.id else { return }
            self?.send([tied ? .openNozzle(id: id) : .tieNozzle(id: id)])
        }
        menu.addItem(gasMenu(title: L("更换气体"), enabled: hasBalloon) { [weak self] species in
            guard let id = b?.id else { return }
            self?.send([.setGas(id: id, species: species)])
        })
        menu.addItem(gasMenu(title: L("更换充气气体"), enabled: true, nextContents: true) { [weak self] species in
            self?.send([.setNextGas(species: species)])
        })
        add(menu, auto ? L("禁用自动充气") : L("启用自动充气"), enabled: hasBalloon,
            requires: auto ? nil : b.map { .autoInflate(id: $0.id, on: true) }, refusedTip: Self.waterRefusedTip) { [weak self] in
            guard let id = b?.id else { return }
            self?.send([.autoInflate(id: id, on: !auto)])
        }
        menu.addItem(colorMenu(for: b))
        menu.addItem(patternMenu(for: b))
        menu.addItem(admitting(neckSoftnessMenu(for: b), command: b.map { .setNeckSoftnessOverride(id: $0.id, value: nil) }))
        menu.addItem(admitting(sizeMenu(for: b), command: b.map { .setSizeMultiplier(id: $0.id, value: $0.sizeMultiplier) }))
        menu.addItem(.separator())

        menu.addItem(addBalloonMenu())
        let removeTargets = selectedIDs.isEmpty ? (b.map { [$0.id] } ?? []) : selectedIDs
        let removeTitle = L(removeTargets.count > 1 ? "移除所选气球" : "移除气球")
        add(menu, removeTitle, enabled: !removeTargets.isEmpty) { [weak self] in
            self?.send(removeTargets.map { .removeBalloon(id: $0) })
        }
        menu.addItem(.separator())
        let paused = buildReads?.paused ?? pauseState?() ?? snap?.isPaused ?? false
        add(menu, paused ? L("解除暂停") : L("暂停"), enabled: true) { [weak self] in
            guard let self else { return }
            if let setPaused = self.setPaused { setPaused(!paused) }
            else { self.send([paused ? .resume : .pause]) }
        }
        add(menu, L("设置…"), enabled: openSettings != nil) { [weak self] in
            self?.openSettings?()
        }
        return menu
    }

    private func gasMenu(title: String, enabled: Bool, nextContents: Bool = false, action: @escaping (GasSpecies) -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = enabled
        let sub = NSMenu()
        for entry in gasEntries(nextContents) {
            add(sub, entry.title, enabled: enabled) { action(entry.species) }
        }
        item.submenu = sub
        return item
    }

    private func colorMenu(for b: BalloonSnapshot?) -> NSMenuItem {
        let item = NSMenuItem(title: L("更换颜色"), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for color in colors() {
            add(sub, L(color.key), enabled: b != nil) { [weak self] in
                guard let id = b?.id else { return }
                self?.send([.setColor(id: id, color: color)])
            }
        }
        sub.addItem(.separator())
        add(sub, L("自定颜色…"), enabled: b != nil) { [weak self] in
            guard let id = b?.id else { return }
            self?.pickCustomColor(id)
        }
        item.submenu = sub
        item.isEnabled = b != nil
        return item
    }

    /// R14：操作当前右键的这一只，不改变其他选中球的局部材料。
    private func neckSoftnessMenu(for b: BalloonSnapshot?) -> NSMenuItem {
        let materialAvailable = NC7OrdinaryAppCandidate.selected || ProcessInfo.processInfo.arguments.contains(World2BackendCandidate.legacyWorld1LaunchArgument)
        let sub = NSMenu()
        sub.autoenablesItems = false
        let row = NSMenuItem(title: L("颈部柔软度"), action: nil, keyEquivalent: "")
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 270, height: 32))
        let label = NSTextField(labelWithString: L("颈部柔软度"))
        label.frame = NSRect(x: 12, y: 7, width: 84, height: 18)
        let slider = NSSlider(frame: NSRect(x: 96, y: 5, width: 112, height: 22))
        slider.minValue = 0
        slider.maxValue = 100
        slider.doubleValue = b?.neckSoftnessOverride ?? b?.neckSoftnessDefault ?? 50
        slider.isContinuous = false
        slider.isEnabled = materialAvailable && OrdinaryMaterialControlPolicy.permitsNeckEditing(b)
        slider.tag = b?.id ?? 0
        slider.target = self
        slider.action = #selector(neckSoftnessSliderChanged(_:))
        let field = NSTextField(frame: NSRect(x: 215, y: 5, width: 43, height: 22))
        field.alignment = .right
        field.stringValue = String(Int(slider.doubleValue.rounded()))
        field.isEnabled = materialAvailable && OrdinaryMaterialControlPolicy.permitsNeckEditing(b)
        field.tag = b?.id ?? 0
        field.target = self
        field.action = #selector(neckSoftnessFieldChanged(_:))
        container.addSubview(label)
        container.addSubview(slider)
        container.addSubview(field)
        row.view = container
        sub.addItem(row)
        add(sub, L("使用默认值"), enabled: materialAvailable && OrdinaryMaterialControlPolicy.permitsNeckOverride(b, value: nil)) { [weak self] in
            guard let self, let id = b?.id,
                  OrdinaryMaterialControlPolicy.permitsNeckOverride(self.snapshot()?.balloons.first { $0.id == id }, value: nil) else { return }
            self.send([.setNeckSoftnessOverride(id: id, value: nil)])
        }
        if b?.ordinaryMaterialArchive != nil && !OrdinaryMaterialControlPolicy.permitsNeckEditing(b) {
            add(sub, L("材料候选支持的颈部柔软度：50"), enabled: false) {}
        }
        return MenuStructure.submenuParent(L("颈部柔软度"), submenu: sub, enabled: b != nil)
    }

    @objc private func neckSoftnessSliderChanged(_ sender: NSSlider) {
        guard sender.tag > 0 else { return }
        let value = sender.doubleValue.rounded()
        guard OrdinaryMaterialControlPolicy.permitsNeckOverride(snapshot()?.balloons.first { $0.id == sender.tag }, value: value) else { return }
        if let field = sender.superview?.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.isEditable }) {
            field.stringValue = String(Int(value))
        }
        send([.setNeckSoftnessOverride(id: sender.tag, value: value)])
    }

    @objc private func neckSoftnessFieldChanged(_ sender: NSTextField) {
        guard sender.tag > 0 else { return }
        guard let value = SettingsInput.integer(sender.stringValue, in: 0...100) else {
            if let slider = sender.superview?.subviews.compactMap({ $0 as? NSSlider }).first {
                sender.stringValue = String(Int(slider.doubleValue.rounded()))
            }
            return
        }
        guard OrdinaryMaterialControlPolicy.permitsNeckOverride(snapshot()?.balloons.first { $0.id == sender.tag }, value: Double(value)) else { return }
        sender.integerValue = value
        if let slider = sender.superview?.subviews.compactMap({ $0 as? NSSlider }).first { slider.integerValue = value }
        send([.setNeckSoftnessOverride(id: sender.tag, value: Double(value))])
    }

    /// Q73：单球倍率乘在这只球出生时的全局与形状倍率之上，调整后立即重建物理网格。
    private func sizeMenu(for b: BalloonSnapshot?) -> NSMenuItem {
        let sub = NSMenu()
        sub.autoenablesItems = false
        let row = NSMenuItem(title: L("尺寸倍率"), action: nil, keyEquivalent: "")
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 270, height: 32))
        let label = NSTextField(labelWithString: L("尺寸倍率"))
        label.frame = NSRect(x: 12, y: 7, width: 84, height: 18)
        let slider = NSSlider(frame: NSRect(x: 96, y: 5, width: 112, height: 22))
        slider.minValue = 0.25
        slider.maxValue = 4
        let sizeMultiplier = b.map { builtSizeMultiplier($0.id) ?? $0.sizeMultiplier } ?? 1
        slider.doubleValue = sizeMultiplier
        slider.isContinuous = false
        slider.isEnabled = b != nil
        slider.tag = b?.id ?? 0
        slider.target = self
        slider.action = #selector(sizeSliderChanged(_:))
        let field = NSTextField(frame: NSRect(x: 215, y: 5, width: 43, height: 22))
        field.alignment = .right
        field.stringValue = SettingsInput.formatNumber(slider.doubleValue)
        field.isEnabled = b != nil
        field.tag = b?.id ?? 0
        field.target = self
        field.action = #selector(sizeFieldChanged(_:))
        container.addSubview(label)
        container.addSubview(slider)
        container.addSubview(field)
        row.view = container
        sub.addItem(row)
        add(sub, L("恢复原尺寸"), enabled: b != nil && abs(sizeMultiplier - 1) > 1e-9) { [weak self] in
            guard let id = b?.id else { return }
            self?.send([.setSizeMultiplier(id: id, value: 1)])
        }
        return MenuStructure.submenuParent(L("尺寸倍率"), submenu: sub, enabled: b != nil)
    }

    @objc private func sizeSliderChanged(_ sender: NSSlider) {
        guard sender.tag > 0 else { return }
        let value = (sender.doubleValue * 100).rounded() / 100
        sender.doubleValue = value
        if let field = sender.superview?.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.isEditable }) {
            field.stringValue = SettingsInput.formatNumber(value)
        }
        send([.setSizeMultiplier(id: sender.tag, value: value)])
    }

    @objc private func sizeFieldChanged(_ sender: NSTextField) {
        guard sender.tag > 0,
              let slider = sender.superview?.subviews.compactMap({ $0 as? NSSlider }).first else { return }
        let displayedSize = SettingsInput.formatNumber(slider.doubleValue)
        // Display rounding must not resize the balloon on an untouched or repeated commit.
        guard sender.stringValue != displayedSize else { return }
        guard let value = SettingsInput.number(sender.stringValue, in: 0.25...4) else {
            sender.stringValue = displayedSize
            return
        }
        sender.stringValue = SettingsInput.formatNumber(value)
        slider.doubleValue = value
        send([.setSizeMultiplier(id: sender.tag, value: value)])
    }

    /// 已有气球的「图案」子菜单（图案批次6，方案§9批次6、Q49第二档「已有气球…按类型配置／无／逐叠加位」）。
    /// 列出这一类气球配置里的叠加位（勾选＝当前`decor`含它，点击即切换）、「随机换一组」（按配置本身的
    /// 选择策略重新解析一次）、「无图案」（清空）。**与`colorMenu`同一层级**——都是「顶层条目→一层子菜单
    /// →叶子项」，不比现有最深的子菜单更深（Q49：编排者定案「与颜色子菜单同级」，深度不因本批次增加）。
    private func patternMenu(for b: BalloonSnapshot?) -> NSMenuItem {
        let item = NSMenuItem(title: L("图案"), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        sub.autoenablesItems = false
        // Printed overlays do not change the manufactured latex pattern.
        func keepingLatexPattern(_ printed: BalloonDecor, on balloon: BalloonSnapshot,
                                 previous: BalloonDecor) -> BalloonDecor {
            var updated = printed
            if previous != .none {
                updated.seed = previous.seed
            } else if !updated.slots.isEmpty, let legacySeed = UInt32(exactly: balloon.id) {
                // The renderer hashes the raw ID for a legacy undecorated balloon.
                // Keep that same input when the first print starts using a saved seed.
                updated.seed = legacySeed
            } else if updated.slots.isEmpty {
                updated.seed = 0
            }
            return updated
        }
        let config = b.flatMap { overlayConfig($0.shape) }
        if let b, let config, !config.slots.isEmpty {
            // 勾选状态按`decor.slots`（下标）反查`config.slots`（同一次构建里取到的顺序）对应的`id`，
            // 越界的下标（配置在别处已经改过、还没轮到这只球被修正）当作「不在」处理，不崩。
            func enabledSlots(_ decor: BalloonDecor) -> Set<UUID> {
                Set(decor.slots.compactMap { raw -> UUID? in
                    let i = Int(raw)
                    return config.slots.indices.contains(i) ? config.slots[i].id : nil
                })
            }
            let onIDs = enabledSlots(builtDecor(b.id) ?? b.decor)
            for slot in config.slots {
                let title = slot.name.isEmpty ? L("图案") : slot.name
                let isOn = onIDs.contains(slot.id)
                add(sub, title, enabled: true, checked: isOn) { [weak self] in
                    guard let self else { return }
                    let previous = self.readSubmittedDecor(b.id) ?? b.decor
                    var next = enabledSlots(previous)
                    if isOn { next.remove(slot.id) } else { next.insert(slot.id) }
                    // 按`config.slots`本来的顺序过滤出「打勾的那些」，与`OverlayResolver.resolve`
                    // 的`.fixed(ids)`分支同一口径（chosen顺序跟`ids`走，这里`ids`就是配置顺序）
                    let ids = config.slots.map { $0.id }.filter { next.contains($0) }
                    var printed = ids.isEmpty ? BalloonDecor.none
                        : self.resolveDecorForSelection(b.shape, .fixed(ids))
                    // Toggling one print is not a request to reroll the others.
                    for (offset, slotIndex) in printed.slots.enumerated() {
                        if let tintIndex = previous.slots.firstIndex(of: slotIndex),
                           previous.tints.indices.contains(tintIndex) {
                            printed.tints[offset] = previous.tints[tintIndex]
                        }
                    }
                    self.send([.setDecor(id: b.id, decor: keepingLatexPattern(printed, on: b, previous: previous))])
                }
            }
            sub.addItem(.separator())
        }
        add(sub, L("随机换一组"), enabled: b != nil) { [weak self] in
            guard let b, let self else { return }
            let printed = self.resolveDecorForSelection(b.shape, config?.selection ?? .all)
            let previous = self.readSubmittedDecor(b.id) ?? b.decor
            self.send([.setDecor(id: b.id, decor: keepingLatexPattern(printed, on: b, previous: previous))])
        }
        add(sub, L("无图案"), enabled: b != nil) { [weak self] in
            guard let b, let self else { return }
            let previous = self.readSubmittedDecor(b.id) ?? b.decor
            self.send([.setDecor(id: b.id, decor: keepingLatexPattern(.none, on: b, previous: previous))])
        }
        item.submenu = sub
        item.isEnabled = b != nil
        return item
    }

    /// 「新增气球」：数量只是暂存，点形状那一行才真正新增（需求4.1.3）；
    /// 父项回到原生带二级菜单的普通项（需求方2026-09-18第12条，弃用自绘父项），
    /// 「随机气球」＝随机类型随机颜色（图案按该类型配置解析），固定放二级菜单第一位。
    private func addBalloonMenu() -> NSMenuItem {
        let limit = addCountLimit
        addCount = min(addCount, limit)
        let sub = NSMenu()
        sub.autoenablesItems = false

        // 需求4.1.3：第一行是「数量」输入框与数量滑块，范围1到设置里的最大气球数量
        let countItem = NSMenuItem(title: L("数量"), action: nil, keyEquivalent: "")
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 30))
        let label = NSTextField(labelWithString: L("数量"))
        label.frame = NSRect(x: 14, y: 6, width: 44, height: 18)
        let field = NSTextField(frame: NSRect(x: 60, y: 4, width: 52, height: 22))
        let slider = NSSlider(frame: NSRect(x: 120, y: 4, width: 126, height: 22))
        field.alignment = .right
        field.integerValue = addCount
        field.target = self
        field.action = #selector(countFieldChanged(_:))
        slider.minValue = 1
        slider.maxValue = Double(limit)
        slider.integerValue = addCount
        slider.numberOfTickMarks = 0
        slider.allowsTickMarkValuesOnly = false
        slider.target = self
        slider.action = #selector(countSliderChanged(_:))
        slider.tag = 1
        field.tag = 2
        container.addSubview(label)
        container.addSubview(field)
        container.addSubview(slider)
        countItem.view = container
        sub.addItem(countItem)

        sub.addItem(.separator())

        // 与菜单栏统一成「形状 → 颜色 → 花纹」（决策167，需求方2026-09-17
        // 「右键菜单中可选的颜色和菜单栏中的不一样，需要统一成菜单栏的样子」）。
        // 原来这里是「颜色多选 + 形状一级」，与菜单栏的「形状 → 颜色」对不上，
        // 而且「从选中的几个颜色里随机」这个语义在菜单栏那边根本不存在。
        add(sub, L("随机气球"), enabled: true) { [weak self] in self?.performAdd(shape: nil, color: nil, pattern: nil) }
        for shape in shapes() {
            sub.addItem(colorAndPatternMenu(title: shapeName(shape), shape: shape))
        }
        return MenuStructure.submenuParent(L("新增气球"), submenu: sub, enabled: true)
    }

    @objc private func countFieldChanged(_ sender: NSTextField) {
        // 输入校验与设置界面同一口径：全角转半角，非法输入还原为已设定值（需求4.1.4）
        let limit = addCountLimit
        addCount = SettingsInput.integer(sender.stringValue, in: 1...limit) ?? min(addCount, limit)
        sender.integerValue = addCount
        if let slider = sender.superview?.subviews.first(where: { $0.tag == 1 }) as? NSSlider {
            slider.maxValue = Double(limit)
            slider.integerValue = addCount
        }
    }

    @objc private func countSliderChanged(_ sender: NSSlider) {
        let limit = addCountLimit
        addCount = min(max(1, sender.integerValue), limit)
        sender.maxValue = Double(limit)
        sender.integerValue = addCount
        if let field = sender.superview?.subviews.first(where: { $0.tag == 2 }) as? NSTextField { field.integerValue = addCount }
    }


    /// 一个形状下的「颜色 → 花纹」两级子菜单（决策167）。
    /// 颜色那层第一项是「随机颜色」，花纹那层第一项是「按颜色配置」（用该颜色预设里存着的花纹）。
    /// 形状这一行是原生带二级菜单的普通项（需求方2026-09-18第12条，弃用自绘父项）；
    /// 「随机颜色」固定放二级第一位。
    func colorAndPatternMenu(title: String, shape: BalloonShape?) -> NSMenuItem {
        let menu = NSMenu()
        menu.autoenablesItems = false
        add(menu, L("随机颜色"), enabled: true) { [weak self] in
            self?.performAdd(shape: shape, color: nil, pattern: nil)
        }
        menu.addItem(.separator())
        for color in colors() {
            let ci = NSMenuItem(title: color.key, action: nil, keyEquivalent: "")
            let patterns = NSMenu()
            patterns.autoenablesItems = false
            add(patterns, L("按颜色配置"), enabled: true) { [weak self] in
                self?.performAdd(shape: shape, color: color, pattern: nil)
            }
            patterns.addItem(.separator())
            for (key, name) in ContextMenuController.patternChoices {
                add(patterns, name, enabled: true) { [weak self] in
                    self?.performAdd(shape: shape, color: color, pattern: key)
                }
            }
            ci.submenu = patterns
            ci.isEnabled = true
            menu.addItem(ci)
        }
        return MenuStructure.submenuParent(title, submenu: menu, enabled: true)
    }

    /// 花纹可选项。用字符串是因为`BalloonColor.pattern`本身就是字符串（内核不认识App层的枚举）。
    static let patternChoices: [(String, String)] = [
        ("none", L("无花纹")), ("agate", L("玛瑙")), ("cloud", L("彩云")),
    ]

    private func performAdd(shape: BalloonShape?, color: BalloonColor?, pattern: String?) {
        addCount = min(addCount, addCountLimit)
        let available = shapes()
        let pool = colors()
        var commands: [WorldCommand] = []
        for _ in 0..<addCount {
            let s = shape ?? (available.isEmpty ? .round : available[Int.random(in: 0..<available.count)])
            var c = color ?? (pool.isEmpty ? BalloonColor.ice : pool[Int.random(in: 0..<pool.count)])
            if let pattern { c.pattern = pattern }
            commands.append(.addBalloon(shape: s, color: c, decor: resolveDecor(s), count: 1))
        }
        send(commands)
    }

    // MARK: - 小工具

    static var waterRefusedTip: String { L("液态水的自动充气、共享水检查未通过的充水暂不支持；换成气体后可用") }
    static var toMaxRefusedTip: String { L("极限充气需要先开启「启用过充」（设置里的过充开关）；水的填充另有限制") }

    private func admitting(_ item: NSMenuItem, command: WorldCommand?, refusedTip: String? = nil) -> NSMenuItem {
        if let command, !(buildReads?.permits(command) ?? permitsCommand(command)) {
            item.isEnabled = false
            item.toolTip = refusedTip ?? L("当前运行路径暂不支持此操作；设置与入口保留")
        }
        return item
    }
    private func add(_ menu: NSMenu, _ title: String, enabled: Bool, checked: Bool = false,
                     requires command: WorldCommand? = nil, refusedTip: String? = nil, action: @escaping () -> Void) {
        let item = MenuStructure.actionItem(title, enabled: enabled, checked: checked, action: action)
        menu.addItem(admitting(item, command: command, refusedTip: refusedTip))
    }
}
