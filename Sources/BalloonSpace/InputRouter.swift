import AppKit
import BalloonCore

/// 交互分发（P4，需求4.1.1）：把覆盖窗口上的鼠标事件翻译成`WorldCommand`。
///
/// 点击穿透的做法：覆盖窗口平时`ignoresMouseEvents = true`（完全穿透，系统原生动作不受影响），
/// 用全局鼠标移动监视器做命中测试，光标落在气球上时才把该表面的穿透关掉，于是只有「在气球上」的点击会进到我们这里，
/// 「不在气球上」的拖动仍然由系统处理（需求4.1.1最后一条）。
///
/// 手势（需求4.1.1，修饰键部分按需求方2026-09-15的两次澄清调整）：
/// - 左键按下：一律以光标位置为锚点抓住气球，按下即生效；拖动时锚点跟随光标（需求把「按住」与「拖动」都写成
///   「以光标位置为中心点」，因此是同一个抓取手势，不另外走整体平移；决策84）。
/// - option + 左键：抓住的同时充气一次；shift + option + 左键：放气一次（决策86，避免与抓取冲突）。
/// - 右键按下：不抓取（决策182），只记手势；松开且未怎么移动才打开右键菜单，菜单关闭后手势才结束。
///   按下那一刻若这只球还没被选中，就把选择换成仅它一只（需求方2026-09-18，见`selectForContextMenu`）。
/// - 右键拖动：绘制矩形选框多选（框选只做UI，选中结果经`selectionChanged`告诉世界）。
/// - 修饰键按`InteractionBindings`（决策76）：按command按压球皮，shift+command拉扯，再加option加力。
final class InputRouter {
    struct Gesture {
        enum Kind { case grab, surfaceForce, marquee, connectionMenu, connectionDrag }
        var kind: Kind
        var balloonID: BalloonID?
        var startWorld: Vector2
        var startTime: TimeInterval
        var moved: Bool
        /// 球皮外力手势当前的方向与加力（中途改修饰键时更新）。
        var mode: SurfaceForceMode?
        var boosted: Bool = false
        var surfaceModifierTimestamp: TimeInterval?
        /// 按住持续充放气中（需求方2026-09-16：option系列改成按住持续，不再步进）。nil表示不在充放气。
        var puffDeflate: Bool?
        /// 在气球上按下右键但还没决定是弹菜单还是框选（决策126）。
        var pendingMenu: Bool = false
        /// Selection determined by this press, independent of asynchronous world snapshot updates.
        var contextMenuSelectionIDs: [BalloonID] = []
        /// 按下时的屏幕坐标，用来判定「移动超过阈值」。
        var startScreen: NSPoint = .zero
        /// 这个手势是右键发起的（框选结束后要弹菜单）。
        var fromRightButton: Bool = false
        var connection: ConnectionSnapshot?
        var connectionScope: AnyObject?
    }

    /// 右键按下后移动超过这么多点就判定为框选、不弹菜单（决策126）。
    static let menuDragThresholdPoints: CGFloat = 5

    /// 发命令给世界。
    var send: ([WorldCommand]) -> Void = { _ in }
    /// 取最新快照（命中测试用）。
    var snapshot: () -> WorldSnapshot? = { nil }
    /// The input owner may have accepted a newer selection than the rendered frame.
    var selectedIDsForInput: (() -> [BalloonID]?)?
    /// 屏幕点与世界坐标互换。
    var toWorld: (NSPoint) -> Vector2 = { _ in .zero }
    /// 打开右键菜单（返回菜单关闭的回调时机由调用方负责）。
    var openContextMenu: (BalloonID?, [BalloonID], NSPoint, @escaping () -> Void) -> Void = { _, _, _, done in done() }
    var openConnectionMenu: (ConnectionSnapshot, AnyObject?, NSPoint, @escaping () -> Void) -> Void = { _, _, _, done in done() }
    var connectionScope: () -> AnyObject? = { nil }
    var connectionState: (() -> ConnectionInteractionState)?
    var visibleScopedConnectionAt: ((NSPoint) -> (ConnectionSnapshot, AnyObject?)?)?
    /// Install as a set only after the backend can apply a force to the captured rope material position.
    var beginConnectionDrag: ((ConnectionDragRequest) -> Bool)?
    var moveConnectionDrag: ((Vector2, AnyObject) -> Void)?
    var endConnectionDrag: ((AnyObject, Bool) -> Void)?
    /// LayerManager supplies surface clipping, window occlusion and Dock protection for actual visible ropes.
    var visibleConnectionAt: (NSPoint) -> ConnectionSnapshot? = { _ in nil }
    var isBalloonVisibleAt: (NSPoint, BalloonSnapshot) -> Bool = { _, _ in true }
    var allowsNewPress: (NSPoint) -> Bool = { _ in true }
    var allowsNewPointerHold: () -> Bool = { true }
    /// 框选矩形变化（UI绘制用；nil表示结束）。
    var onMarquee: (BoardRect?) -> Void = { _ in }
    /// 当前修饰键绑定（P5设置项）。
    var bindings = InteractionBindings()
    /// 先于普通手势处理这次点击（「连接」拾取模式用）。返回true表示已消费。
    var interceptClick: (NSPoint) -> Bool = { _ in false }
    /// 空白处点击回调（用于唤醒静止节能）。
    var onBackgroundClick: (() -> Void)?
    /// 拾取模式：这段时间里所有点击都要吃掉（要能点到窗口上）。
    var captureEverything = false

    // Isolated pressure observations. No ordinary command dispatch or activation.
    var pressureGestureChanged: ((PressureRouterObservation<BalloonID>) -> Void)?
    private(set) var pressureGestureIdentity: PressureRouterGestureID?

    // A view of the one existing ordinary gesture, never a pressure-owned copy.
    var currentPressureHold: PressureRouterHold<BalloonID>? {
        guard let identity=pressureGestureIdentity,let g=gesture,
              (g.kind == .grab || g.kind == .surfaceForce),
              !g.fromRightButton,!g.pendingMenu,let target=g.balloonID else {return nil}
        return PressureRouterHold(identity:identity,target:target,
            generation:UInt64(truncatingIfNeeded:gestureGeneration))
    }
    private var gesture: Gesture?
    private var menuOpen = false
    /// 框选过程中上一次发出的选中集合，避免每帧重复发命令。
    private var lastMarqueeSelection: [BalloonID] = []
    /// 手势代号（决策161）：每开一个手势加一。右键菜单关闭的回调只清「当时那一个」手势，
    /// 否则菜单还没关就又按下右键时，回调会把**新**手势清掉，新手势的`mouseUp`于是提前返回、
    /// 框选矩形再也没人收起（需求方2026-09-17「选框在右键松开后有概率不消失」）。
    private var gestureGeneration = 0
    /// 当前应当显示的框选矩形，nil表示不显示。`onMarquee`每次变化时发一次，
    /// 另由`reconcileMarquee()`每帧兜底一次（决策161）。
    private(set) var activeMarquee: BoardRect?

    /// 开一个新手势。任何残留的框选先收起，免得旧手势的矩形留在屏幕上。
    private func begin(_ g: Gesture, pressureDispatch: PressureRouterDispatchID? = nil) {
        let previousPressureIdentity = pressureGestureIdentity
        if activeMarquee != nil { setMarquee(nil) }
        gestureGeneration &+= 1
        menuOpen = false
        gesture = g
        let identity = PressureRouterGestureID()
        pressureGestureIdentity = identity
        let pressureTarget: BalloonID?
        switch g.kind {
        case .grab, .surfaceForce:
            pressureTarget = !g.fromRightButton && !g.pendingMenu ? g.balloonID : nil
        default: pressureTarget = nil
        }
        pressureGestureChanged?(.began(identity: identity, replacing: previousPressureIdentity,
            dispatch: pressureDispatch, generation: UInt64(truncatingIfNeeded: gestureGeneration),
            target: pressureTarget))
    }

    /// 结束当前手势。
    private func endGesture() {
        let endedPressureIdentity = pressureGestureIdentity
        pressureGestureIdentity = nil
        gesture = nil
        if activeMarquee != nil { setMarquee(nil) }
        // Publish only after ordinary state is settled. No mutation after this callback:
        // a synchronous demand sink may create a replacement ordinary gesture.
        if let endedPressureIdentity { pressureGestureChanged?(.ended(endedPressureIdentity)) }
    }

    /// A hidden or replaced surface cannot deliver the matching mouse-up.
    /// End only world lifetimes this router actually began, then invalidate old menu callbacks.
    func cancelCurrentInteraction() {
        if let g = gesture {
            switch g.kind {
            case .connectionDrag:
                if let scope = g.connectionScope { endConnectionDrag?(scope, true) }
            case .grab where !g.pendingMenu:
                send(g.puffDeflate != nil ? [.inflateHoldEnd, .grabEnd] : [.grabEnd])
            case .surfaceForce:
                send([.surfaceForceEnd, .grabEnd])
            default: break
            }
        }
        gestureGeneration &+= 1
        menuOpen = false
        lastMarqueeSelection = []
        endGesture()
    }

    /// The owned queue has already ended this hold. Ignore a late notification for a replaced gesture.
    func retirePointerHold(_ identity: PressureRouterGestureID) {
        guard currentPressureHold?.identity == identity else { return }
        endGesture()
    }

    // BEGIN refusal recovery (Workflow 5)
    /// Core ended this ball's hold during a recovered refused frame. Drop the matching gesture so later mouse-moves do not
    /// re-issue the grab (A1 D.3). The commands only close hold lifetimes that Core already cleared, so they are idempotent.
    func abandonHold(_ id: BalloonID) {
        guard let g = gesture, g.balloonID == id else { return }
        switch g.kind {
        case .grab where !g.pendingMenu:
            send(g.puffDeflate != nil ? [.inflateHoldEnd, .grabEnd] : [.grabEnd])
        case .surfaceForce:
            send([.surfaceForceEnd, .grabEnd])
        default: return
        }
        gestureGeneration &+= 1
        menuOpen = false
        endGesture()
    }
    // END refusal recovery

    private func setMarquee(_ rect: BoardRect?) {
        activeMarquee = rect
        onMarquee(rect)
    }

    /// 只给测试用：把手势丢掉但**故意**不收矩形，模拟「一次性回调丢了」这种状态。
    func forceEndGestureKeepingMarqueeForTesting() {
        let endedPressureIdentity = pressureGestureIdentity
        pressureGestureIdentity = nil
        gesture = nil
        if let endedPressureIdentity { pressureGestureChanged?(.ended(endedPressureIdentity)) }
    }

    /// 每帧兜底（决策161）：把矩形的显示状态与手势状态对齐。
    /// 一次性回调会因为嵌套的菜单事件循环、表面重建、异步派发而丢掉，这里保证下一帧一定纠正回来。
    func reconcileMarquee() {
        let want: BoardRect? = (gesture?.kind == .marquee) ? activeMarquee : nil
        if want == nil && activeMarquee != nil { setMarquee(nil) }
    }

    private func hitBalloon(at screenPoint: NSPoint) -> BalloonSnapshot? {
        guard let snap = snapshot() else { return nil }
        let w = toWorld(screenPoint)
        let visible = snap.balloons.filter { isBalloonVisibleAt(screenPoint, $0) }
        guard let id = BalloonHitTest.topmost(in: visible, point: SIMD2(Float(w.x), Float(w.y))) else { return nil }
        return visible.first { $0.id == id }
    }

    /// 光标下的可见气球（覆盖窗口据此开关穿透）。
    func balloon(at screenPoint: NSPoint) -> BalloonID? {
        hitBalloon(at: screenPoint)?.id
    }

    /// 点击穿透与按下事件共用同一次快照的命中和层级。
    func balloonLayer(at screenPoint: NSPoint) -> BalloonLayer? {
        hitBalloon(at: screenPoint)?.layer
    }

    /// 与光标下有没有球无关、必须收事件的那几种状态：拾取模式、手势进行中、右键菜单开着。
    /// 单独拆出来是因为分层判据只能否决「因为光标下有球」这一条理由——
    /// 手势一旦开始就必须收到它的`mouseDragged`/`mouseUp`，否则球会永远粘在光标上。
    var capturesRegardlessOfHit: Bool {
        captureEverything || gesture != nil || menuOpen
    }

    /// 是否应该吃掉这次点击（光标在气球上，或正在进行一个手势）。
    ///
    /// **不分层级**，因此不能单独用来开关覆盖窗口的穿透：后方层的球被窗口挡着也算命中，
    /// 拿它去开普通层/前层表面就会抢走本该给窗口的点击（需求方2026-09-18 第6条）。
    /// 覆盖窗口那一侧走`LayerManager.clickThroughFlags`。
    func shouldCapture(at screenPoint: NSPoint) -> Bool {
        capturesRegardlessOfHit || (allowsNewPress(screenPoint)
            && (balloon(at: screenPoint) != nil || visibleConnectionAt(screenPoint) != nil))
    }

    private func inputSelectionIDs() -> [BalloonID] {
        if let selected = selectedIDsForInput?() { return selected }
        return snapshot()?.balloons.filter { $0.isSelected }.map { $0.id } ?? []
    }

    /// 点到选中范围之外就解除选择（需求方2026-09-16「左键点到被选气球之外即解除选择」，决策148）。
    /// 返回要**先于**本次手势发出的命令。点在已选中的球上时什么都不做，否则多选拖动会在按下瞬间掉选。
    /// 右键不走这里：菜单要对当前选中集合生效（「你们永远在一起吧」「解除全部连接」），清了就废了。
    private func clearSelectionIfOutside(_ id: BalloonID?) -> [WorldCommand] {
        let selected = inputSelectionIDs()
        if selected.isEmpty { return [] }
        if let id, selected.contains(id) { return [] }
        return [.selectionChanged(ids: [])]
    }

    /// 右键按在气球上时的选中（需求方2026-09-18：「右键弹菜单时立刻给涉及的气球加选中高亮」）。
    /// 返回要在开手势那一刻发出的命令，没有要改的就是空数组。
    ///
    /// **按 macOS 惯例分两种**：这只球不在当前选中集合里＝选择**换成**仅它一只（用户指的是它，
    /// 不是之前选的那些）；它已经在集合里＝集合原样不动（多选之后右键要能对整个选区动作）。
    /// 集合不变时**一条命令都不发**：`selectionChanged`会进命令队列、触发世界写与快照变化，
    /// 每次右键都灌一条等值命令没有意义。
    ///
    /// 不用`clearSelectionIfOutside`那条：它只会把选择清空，清空之后菜单就没有作用对象了
    /// （`ContextMenuController.selectedIDs`在选中不足两只时退回右键点中的那一只，但描边不会出现）。
    private func contextMenuSelection(for id: BalloonID) -> (ids: [BalloonID], commands: [WorldCommand]) {
        let selected = inputSelectionIDs()
        if selected.contains(id) { return (selected, []) }
        return ([id], [.selectionChanged(ids: [id])])
    }

    func backgroundClick(for event: NSEvent) {
        let point = event.locationInWindow
        backgroundClick(at: event.window?.convertPoint(toScreen: point) ?? point)
    }

    /// 点在气球之外的桌面上（由`AppDelegate`的全局监视器转来）。
    ///
    /// 不能走`mouseDown`：光标不在气球上时覆盖窗口是穿透的（`shouldCapture`为false），
    /// 事件根本到不了`InteractiveView`。全局监视器是被动旁观、不吞事件，系统原生动作照旧。
    /// 它需要辅助功能授权，没授权时静默失效——退路是「点到另一只未选中的气球」与「空框选」，两条都不依赖授权。
    func backgroundClick(at screenPoint: NSPoint) {
        guard !captureEverything, gesture == nil, !menuOpen else { return }
        guard balloon(at: screenPoint) == nil else { return }
        let commands = clearSelectionIfOutside(nil)
        if !commands.isEmpty { send(commands) }
        onBackgroundClick?()
    }

    // MARK: - 事件

    func mouseDown(at screenPoint: NSPoint, modifiers: NSEvent.ModifierFlags, rightButton: Bool,
                   timestamp: TimeInterval? = nil, pressureDispatch: PressureRouterDispatchID? = nil) {
        // New presses must pass Dock protection even while an earlier gesture continues.
        guard allowsNewPress(screenPoint) else { return }
        if interceptClick(screenPoint) { return }
        // A new press replaces the UI gesture. End its world-side hold before replacing ownership.
        if let previous = gesture {
            switch previous.kind {
            case .connectionDrag:
                if let scope = previous.connectionScope { endConnectionDrag?(scope, true) }
                endGesture()
            case .grab where !previous.pendingMenu && !menuOpen:
                send(previous.puffDeflate != nil ? [.inflateHoldEnd, .grabEnd] : [.grabEnd])
                endGesture()
            case .surfaceForce:
                send([.surfaceForceEnd, .grabEnd])
                endGesture()
            default: break
            }
        }
        let world = toWorld(screenPoint)
        guard let id = balloon(at: screenPoint) else {
            let hit: (ConnectionSnapshot, AnyObject?)?
            if let scopedHit = visibleScopedConnectionAt { hit = scopedHit(screenPoint) }
            else { hit = visibleConnectionAt(screenPoint).map { ($0, connectionScope()) } }
            if rightButton, let (connection, scope) = hit, connection.id != nil {
                begin(Gesture(kind: .connectionMenu, balloonID: nil, startWorld: world,
                              startTime: Date.timeIntervalSinceReferenceDate, moved: false,
                              startScreen: screenPoint, fromRightButton: true,
                              connection: connection, connectionScope: scope), pressureDispatch: pressureDispatch)
                return
            }
            if !rightButton, let (connection, optionalScope) = hit, let scope = optionalScope,
               let beginConnectionDrag, moveConnectionDrag != nil, endConnectionDrag != nil,
               let request = ConnectionInteractionRequest.drag(connection, scope: scope, point: world),
               beginConnectionDrag(request) {
                begin(Gesture(kind: .connectionDrag, balloonID: nil, startWorld: world,
                              startTime: Date.timeIntervalSinceReferenceDate, moved: false,
                              startScreen: screenPoint, connection: connection, connectionScope: scope), pressureDispatch: pressureDispatch)
                return
            }
            if rightButton {
                // 不在气球上的右键拖动：框选（需求4.1.1「在气球上右键拖动」是框选，空白处右键拖动同样给框选更实用；决策84）
                begin(Gesture(kind: .marquee, balloonID: nil, startWorld: world,
                              startTime: Date.timeIntervalSinceReferenceDate, moved: false, fromRightButton: true), pressureDispatch: pressureDispatch)
            } else {
                endGesture()
                onBackgroundClick?()
            }
            return
        }
        guard rightButton || allowsNewPointerHold() else { return }
        let m = InteractionModifiers(nsFlags: modifiers)
        let mode = bindings.surfaceForceMode(modifiers: m)
        if !rightButton, let mode {
            let boosted = bindings.isBoosted(modifiers: InteractionModifiers(nsFlags: modifiers))
            begin(Gesture(kind: .surfaceForce, balloonID: id, startWorld: world,
                          startTime: Date.timeIntervalSinceReferenceDate, moved: false,
                          mode: mode, boosted: boosted, surfaceModifierTimestamp: timestamp), pressureDispatch: pressureDispatch)
            // 按住期间同时视为抓住：移动鼠标就拖动气球（需求方2026-09-15澄清）
            send(clearSelectionIfOutside(id)
                 + [.grabBegin(id: id, worldPoint: world),
                    .surfaceForceBegin(id: id, worldPoint: world, mode: mode, boosted: boosted)])
            return
        }
        if rightButton {
            let contextSelection = contextMenuSelection(for: id)
            // 右键按在气球上：**先不弹菜单**（决策126）。按下即弹会把右键拖拽整个吞掉，
            // 用户没法框选多只气球、也就没法测连接与捆绑（需求方2026-09-16）。
            // 松开时若没怎么移动就弹菜单，移动超过阈值则转成框选。
            //
            // 决策182：这条分支**不发** `.grabBegin`，手势只在路由器这边记`balloonID`与`pendingMenu`。
            // 为什么：`grabBegin`会把已退避的球提到`.front`（`PhysicsWorld.swift:303`），
            // 于是菜单打开之前层级就已经变了——`ContextMenuController`读的是打开时的快照，
            // 「移动到所有窗口前面」因此总是打勾，误导用户以为有机制强制前移。
            // 需求方2026-09-17已定案接受代价「菜单打开期间球不再被握住」（不发grabBegin就没有可放的抓取）。
            // 「右键拖拽转框选」（决策126的存在理由）不受影响：那一步在`mouseDragged`里只看
            // 屏幕位移是否过阈值，不依赖世界侧有没有抓取。
            begin(Gesture(kind: .grab, balloonID: id, startWorld: world,
                          startTime: Date.timeIntervalSinceReferenceDate, moved: false,
                          pendingMenu: true, contextMenuSelectionIDs: contextSelection.ids,
                          startScreen: screenPoint, fromRightButton: true), pressureDispatch: pressureDispatch)
            // 按下这一刻就把菜单要作用的球标成选中（需求方2026-09-18定案）。
            // 在此之前右键只记`pendingMenu`、选中集合原封不动（决策182起连`grabBegin`也不发），
            // 于是右键一只没选中的球时描边不出现，看不出菜单待会儿作用在谁身上。
            // **macOS 惯例**：右键点在未选中项上＝选择**换成**仅该项；右键点在已选中集合里的一项上＝
            // 集合保持不变（多选后右键要能对整个选区动作，「你们永远在一起吧」「解除全部连接」靠它）。
            // 这也是`clearSelectionIfOutside`「右键绝不清空」那条注释的正确读法：不清空**别人的**
            // 选择去换成空集，而是换成这一只——菜单作用范围与屏幕上的描边始终一致。
            // 拖过阈值转框选（决策126）照旧：`mouseDragged`那条路径会用框住的集合再发一次。
            let commands = contextSelection.commands
            if !commands.isEmpty { send(commands) }
            return
        }
        // 左键：一律抓住，按下即生效；带修饰键时同时按住持续充放气（决策86，速率见需求方2026-09-16）
        let puff = bindings.puffAction(modifiers: m)
        let deflate = puff.map { $0 == .deflateOnce }
        begin(Gesture(kind: .grab, balloonID: id, startWorld: world,
                      startTime: Date.timeIntervalSinceReferenceDate, moved: false,
                      puffDeflate: deflate), pressureDispatch: pressureDispatch)
        var commands: [WorldCommand] = clearSelectionIfOutside(id)
        commands.append(.grabBegin(id: id, worldPoint: world))
        if let deflate {
            commands.append(.inflateHoldBegin(id: id, deflate: deflate, cursor: world))
        }
        send(commands)
    }

    func mouseDragged(to screenPoint: NSPoint, modifiers: NSEvent.ModifierFlags, rightButton: Bool? = nil,
                      timestamp: TimeInterval? = nil) {
        guard var g = gesture, (rightButton ?? g.fromRightButton) == g.fromRightButton else { return }
        let world = toWorld(screenPoint)
        if world.distance(to: g.startWorld) > 0 { g.moved = true }
        if g.kind == .connectionMenu {
            let dx = screenPoint.x - g.startScreen.x, dy = screenPoint.y - g.startScreen.y
            if (dx * dx + dy * dy).squareRoot() <= InputRouter.menuDragThresholdPoints { return }
            g.kind = .marquee
            g.connection = nil
            g.connectionScope = nil
        }
        // 右键按在气球上、又拖开了：转成框选（决策126）；决策182起这条路径本就没抓取可放
        if g.pendingMenu {
            let dx = screenPoint.x - g.startScreen.x, dy = screenPoint.y - g.startScreen.y
            if (dx * dx + dy * dy).squareRoot() > InputRouter.menuDragThresholdPoints {
                // 转框选：不发`.grabEnd`（决策182起这条手势从没发过`.grabBegin`，发了反而是孤儿）。
                g.pendingMenu = false
                g.kind = .marquee
                g.balloonID = nil
                g.fromRightButton = true
                gesture = g
                setMarquee(BoardRect(x: min(g.startWorld.x, world.x), y: min(g.startWorld.y, world.y),
                                     width: abs(world.x - g.startWorld.x), height: abs(world.y - g.startWorld.y)))
                return
            }
            // Decision 182: a pending right menu never began a world grab, including tiny mouse movement.
            return
        }
        gesture = g
        switch g.kind {
        case .connectionDrag:
            guard let scope = g.connectionScope else { endGesture(); return }
            guard connectionDragIsCurrent(g) else {
                endConnectionDrag?(scope, true)
                endGesture()
                return
            }
            moveConnectionDrag?(world, scope)
        case .connectionMenu:
            break
        case .grab:
            if !menuOpen {
                // The drag may carry newer flags than the last flagsChanged event.
                if g.puffDeflate != nil,
                   let puff = bindings.puffAction(modifiers: InteractionModifiers(nsFlags: modifiers)) {
                    g.puffDeflate = puff == .deflateOnce
                    gesture = g
                }
                send(g.puffDeflate != nil
                     ? [.grabMove(worldPoint: world), .inflateHoldBegin(id: g.balloonID ?? -1, deflate: g.puffDeflate!, cursor: world)]
                     : [.grabMove(worldPoint: world)])
            }
        case .surfaceForce:
            // A drag carries the current modifiers even if no flagsChanged event arrived.
            var commands: [WorldCommand] = []
            if let change = surfaceForceChange(&g, modifiers: modifiers, timestamp: timestamp) {
                commands.append(change)
            }
            gesture = g
            commands.append(.grabMove(worldPoint: world))
            commands.append(.surfaceForceMove(worldPoint: world))
            send(commands)
        case .marquee:
            let rect = BoardRect(x: min(g.startWorld.x, world.x), y: min(g.startWorld.y, world.y),
                                 width: abs(world.x - g.startWorld.x), height: abs(world.y - g.startWorld.y))
            setMarquee(rect)
            // 实时更新选中集合（决策135）：拖框过程中就让被框住的气球描边，
            // 否则要松手之后才知道选中了谁（需求方2026-09-16）。
            if let snap = snapshot() {
                let ids = BalloonHitTest.selection(in: snap.balloons, rect: rect)
                if ids != lastMarqueeSelection {
                    lastMarqueeSelection = ids
                    send([.selectionChanged(ids: ids)])
                }
            }
        }
    }

    func mouseUp(at screenPoint: NSPoint, modifiers: NSEvent.ModifierFlags, rightButton: Bool? = nil) {
        guard let g = gesture, (rightButton ?? g.fromRightButton) == g.fromRightButton else { return }
        let world = toWorld(screenPoint)
        switch g.kind {
        case .connectionDrag:
            if let scope = g.connectionScope {
                let current = connectionDragIsCurrent(g)
                if current { moveConnectionDrag?(world, scope) }
                endConnectionDrag?(scope, !current)
            }
        case .connectionMenu:
            guard !menuOpen, let connection = g.connection else { return }
            menuOpen = true
            let generation = gestureGeneration
            openConnectionMenu(connection, g.connectionScope, screenPoint) { [weak self] in
                guard let self else { return }
                guard self.gestureGeneration == generation else { return }
                self.menuOpen = false
                self.endGesture()
            }
            return
        case .grab:
            if menuOpen { return }  // 右键：等菜单关闭
            if g.pendingMenu, let id = g.balloonID {
                // 没怎么移动，按右键的本意弹菜单；决策182起没有抓取要保持，球在菜单开着期间照常受物理影响
                menuOpen = true
                let generation = gestureGeneration
                openContextMenu(id, g.contextMenuSelectionIDs, screenPoint) { [weak self] in
                    guard let self else { return }
                    // 只清「开菜单时的那一个」手势：菜单还开着时又按下鼠标会开出新手势，
                    // 无条件清会把新手势连同它的框选矩形一起丢掉（决策161）
                    guard self.gestureGeneration == generation else { return }
                    self.menuOpen = false
                    // 不发`.grabEnd`：这条手势（决策182起）从没发过`.grabBegin`，没有可放的抓取。
                    self.endGesture()
                }
                return
            }
            send(g.puffDeflate != nil ? [.inflateHoldEnd, .grabEnd] : [.grabEnd])
        case .surfaceForce:
            send([.surfaceForceEnd, .grabEnd])
        case .marquee:
            let rect = BoardRect(x: min(g.startWorld.x, world.x), y: min(g.startWorld.y, world.y),
                                 width: abs(world.x - g.startWorld.x), height: abs(world.y - g.startWorld.y))
            setMarquee(nil)
            var selected: [BalloonID] = []
            if let snap = snapshot() {
                selected = BalloonHitTest.selection(in: snap.balloons, rect: rect)
                send([.selectionChanged(ids: selected)])
            }
            lastMarqueeSelection = []
            // 松开右键立刻弹菜单（需求方2026-09-16）：框选完还要再点一次才有菜单太绕。
            // 菜单作用于当前选中集合，传第一只作为代表（`ContextMenuController`按选中集合构建）。
            if g.fromRightButton, !selected.isEmpty {
                menuOpen = true
                let generation = gestureGeneration
                openContextMenu(selected[0], selected, screenPoint) { [weak self] in
                    guard let self else { return }
                    guard self.gestureGeneration == generation else { return }
                    self.menuOpen = false
                    self.endGesture()
                }
                return
            }
        }
        endGesture()
    }

    /// 修饰键在手势进行中变化（需求方2026-09-15）：option改力度、shift改按压与拉扯，都即时生效且不重开手势
    /// （不重置斜坡与受力面）。只作用于已经在进行的球皮外力手势；普通抓取不会因为中途按下command变成按压。
    func flagsChanged(_ modifiers: NSEvent.ModifierFlags, timestamp: TimeInterval? = nil) {
        // 按住持续充放气时，shift的按下与松开即时切换方向（需求方2026-09-16）
        if var g = gesture, g.puffDeflate != nil {
            let m = InteractionModifiers(nsFlags: modifiers)
            let deflate = bindings.puffAction(modifiers: m).map { $0 == .deflateOnce } ?? g.puffDeflate!
            if deflate != g.puffDeflate {
                g.puffDeflate = deflate
                gesture = g
                send([.inflateHoldSet(deflate: deflate)])
            }
            return
        }
        guard var g = gesture, g.kind == .surfaceForce else { return }
        let change = surfaceForceChange(&g, modifiers: modifiers, timestamp: timestamp)
        gesture = g
        if let change { send([change]) }
    }

    private func surfaceForceChange(_ g: inout Gesture, modifiers: NSEvent.ModifierFlags,
                                    timestamp: TimeInterval?) -> WorldCommand? {
        // The global flags monitor can deliver a snapshot after a newer local drag.
        if let timestamp {
            guard timestamp.isFinite, timestamp >= (g.surfaceModifierTimestamp ?? timestamp) else { return nil }
            g.surfaceModifierTimestamp = timestamp
        }
        let m = InteractionModifiers(nsFlags: modifiers)
        // 修饰键全松开时也保持当前动作，直到松开左键（需求方：松开左键才算结束）
        let mode = bindings.surfaceForceMode(modifiers: m) ?? g.mode
        let boosted = bindings.isBoosted(modifiers: m)
        guard mode != g.mode || boosted != g.boosted, let mode else { return nil }
        g.mode = mode
        g.boosted = boosted
        return .surfaceForceSet(mode: mode, boosted: boosted)
    }

    /// 屏幕点到米的换算（点击判定用）。由App注入。
    var pointsToMeters: Double = 1

    /// 正在进行的手势（供UI判断是否要继续吃事件）。
    var isActive: Bool { gesture != nil || menuOpen }

    private func connectionDragIsCurrent(_ gesture: Gesture) -> Bool {
        let state = connectionState?() ?? .init(snapshot: snapshot(), scope: connectionScope())
        guard let capturedScope = gesture.connectionScope, let currentScope = state.scope,
              capturedScope === currentScope, let connection = gesture.connection, let id = connection.id else { return false }
        return state.snapshot?.connections.contains {
            $0.id == id && $0.isActive && $0.kind == connection.kind && $0.balloonA == connection.balloonA
                && $0.balloonB == connection.balloonB && $0.windowID == connection.windowID
        } ?? false
    }
}

/// 与AppKit解耦的修饰键集合（`InteractionBindings`在`BalloonCore`里，不引AppKit）。
extension InteractionModifiers {
    init(nsFlags: NSEvent.ModifierFlags) {
        self.init(command: nsFlags.contains(.command), shift: nsFlags.contains(.shift),
                  option: nsFlags.contains(.option), control: nsFlags.contains(.control))
    }
}
